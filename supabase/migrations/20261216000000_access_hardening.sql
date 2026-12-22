-- =============================================================================
-- Splitsa — Access hardening (v1.3)
-- Migration: 20261216000000_access_hardening
--
-- Closes three holes where a signed-in user could go beyond what the app
-- lets them do by calling the API directly:
--
--   1. room_members: the "update self" policy only checked user_id, so a
--      user could point their membership row at ANY room (joining it without
--      an invite) or clear deleted_at to rejoin a room they had left.
--      → Clients may now change only deleted_at, and only to leave.
--
--   2. expense_splits: any room member could add split rows to an expense
--      someone else logged, making a third person owe money, and splits were
--      never checked against the expense total.
--      → Only the person who logged the expense (or the payer) may add or
--        change its splits; each split must name a room member; splits may
--        never add up to more than the expense.
--
--   3. expenses: paid_by could be any profile, even someone outside the room.
--      → paid_by must be a member of the room. A new created_by column
--        (set by the server, never trusted from the client) records who
--        logged it, and that person may edit/delete it as well as the payer.
--
-- Server-side code (Edge Functions with the service role, SECURITY DEFINER
-- RPCs such as redeem_room_invite) is not restricted by these checks.
-- =============================================================================

-- ---------------------------------------------------------------------------
-- Helpers
-- ---------------------------------------------------------------------------

-- TRUE when the current request comes from an app user (anon/authenticated
-- JWT) rather than the service role or a direct database session.
CREATE OR REPLACE FUNCTION public.is_client_request()
RETURNS BOOLEAN
LANGUAGE sql
STABLE
AS $$
  SELECT COALESCE(
    NULLIF(current_setting('request.jwt.claims', true), '')::jsonb ->> 'role',
    ''
  ) IN ('anon', 'authenticated');
$$;

-- Is p_user_id an active member of p_room_id? Answers only for rooms the
-- caller is in, so it can't be used to probe other people's memberships.
CREATE OR REPLACE FUNCTION public.is_member_of_my_room(p_room_id UUID, p_user_id UUID)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT public.is_room_member(p_room_id) AND EXISTS (
    SELECT 1 FROM public.room_members rm
    WHERE rm.room_id = p_room_id
      AND rm.user_id = p_user_id
      AND rm.deleted_at IS NULL
  );
$$;

-- ---------------------------------------------------------------------------
-- 1. room_members: leave-only updates from clients
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.guard_room_member_update()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
  IF NOT public.is_client_request() THEN
    RETURN NEW;
  END IF;
  IF NEW.room_id IS DISTINCT FROM OLD.room_id
     OR NEW.user_id IS DISTINCT FROM OLD.user_id
     OR NEW.joined_at IS DISTINCT FROM OLD.joined_at THEN
    RAISE EXCEPTION 'membership_immutable'
      USING ERRCODE = '42501',
            HINT = 'Only leaving a room can be changed from the app.';
  END IF;
  IF OLD.deleted_at IS NOT NULL AND NEW.deleted_at IS NULL THEN
    RAISE EXCEPTION 'rejoin_requires_invite'
      USING ERRCODE = '42501',
            HINT = 'Use an invite code to rejoin a room.';
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS room_members_guard_update ON public.room_members;
CREATE TRIGGER room_members_guard_update
  BEFORE UPDATE ON public.room_members
  FOR EACH ROW EXECUTE FUNCTION public.guard_room_member_update();

-- Re-state the policy with an explicit WITH CHECK (same rule, now visible).
DROP POLICY IF EXISTS "room_members_update_self" ON public.room_members;
CREATE POLICY "room_members_update_self" ON public.room_members FOR UPDATE
  USING (user_id = (SELECT auth.uid()))
  WITH CHECK (user_id = (SELECT auth.uid()));

-- ---------------------------------------------------------------------------
-- 3. expenses: who logged it, and a payer who is actually in the room
-- ---------------------------------------------------------------------------
ALTER TABLE public.expenses
  ADD COLUMN IF NOT EXISTS created_by UUID REFERENCES public.profiles(id);

-- Existing rows: the payer is the best available guess (and was the only
-- person who could edit them until now, so nobody gains access).
UPDATE public.expenses SET created_by = paid_by WHERE created_by IS NULL;

CREATE INDEX IF NOT EXISTS expenses_created_by_idx ON public.expenses(created_by);

CREATE OR REPLACE FUNCTION public.guard_expense_write()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_split_total BIGINT;
BEGIN
  IF NOT public.is_client_request() THEN
    IF TG_OP = 'INSERT' AND NEW.created_by IS NULL THEN
      NEW.created_by := NEW.paid_by;
    END IF;
    RETURN NEW;
  END IF;

  IF TG_OP = 'INSERT' THEN
    -- Never trust the client's value.
    NEW.created_by := auth.uid();
    RETURN NEW;
  END IF;

  -- UPDATE: an expense can't change room or author.
  IF NEW.room_id IS DISTINCT FROM OLD.room_id
     OR NEW.created_by IS DISTINCT FROM OLD.created_by THEN
    RAISE EXCEPTION 'expense_immutable_fields' USING ERRCODE = '42501';
  END IF;

  -- Lowering the amount below its live splits would break the ledger.
  IF NEW.amount_paise < OLD.amount_paise THEN
    SELECT COALESCE(SUM(amount_paise), 0) INTO v_split_total
    FROM public.expense_splits
    WHERE expense_id = NEW.id AND deleted_at IS NULL;
    IF v_split_total > NEW.amount_paise THEN
      RAISE EXCEPTION 'splits_exceed_amount' USING ERRCODE = '23514';
    END IF;
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS expenses_guard_write ON public.expenses;
CREATE TRIGGER expenses_guard_write
  BEFORE INSERT OR UPDATE ON public.expenses
  FOR EACH ROW EXECUTE FUNCTION public.guard_expense_write();

DROP POLICY IF EXISTS "expenses_insert_members" ON public.expenses;
CREATE POLICY "expenses_insert_members" ON public.expenses FOR INSERT
  WITH CHECK (
    public.is_room_member(room_id)
    AND public.is_member_of_my_room(room_id, paid_by)
  );

DROP POLICY IF EXISTS "expenses_update_payer" ON public.expenses;
CREATE POLICY "expenses_update_payer_or_author" ON public.expenses FOR UPDATE
  USING (
    (paid_by = (SELECT auth.uid()) OR created_by = (SELECT auth.uid()))
    AND public.is_room_member(room_id)
  )
  WITH CHECK (
    (paid_by = (SELECT auth.uid()) OR created_by = (SELECT auth.uid()))
    -- Deleting stays possible even if the payer has since left the room.
    AND (deleted_at IS NOT NULL OR public.is_member_of_my_room(room_id, paid_by))
  );

-- ---------------------------------------------------------------------------
-- 2. expense_splits: only the expense's author/payer, members only, and
--    never more than the expense total
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.can_edit_expense(p_expense_id UUID)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.expenses e
    WHERE e.id = p_expense_id
      AND e.deleted_at IS NULL
      AND (e.created_by = (SELECT auth.uid()) OR e.paid_by = (SELECT auth.uid()))
      AND public.is_room_member(e.room_id)
  );
$$;

CREATE OR REPLACE FUNCTION public.split_user_in_expense_room(p_expense_id UUID, p_user_id UUID)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.expenses e
    WHERE e.id = p_expense_id
      AND public.is_member_of_my_room(e.room_id, p_user_id)
  );
$$;

CREATE OR REPLACE FUNCTION public.guard_split_write()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_amount BIGINT;
  v_others BIGINT;
BEGIN
  IF NOT public.is_client_request() THEN
    RETURN NEW;
  END IF;

  IF TG_OP = 'UPDATE' AND (
       NEW.expense_id IS DISTINCT FROM OLD.expense_id
       OR NEW.user_id IS DISTINCT FROM OLD.user_id) THEN
    RAISE EXCEPTION 'split_immutable_fields' USING ERRCODE = '42501';
  END IF;

  IF NEW.deleted_at IS NULL THEN
    -- Lock the expense so concurrent split inserts are checked one by one.
    SELECT amount_paise INTO v_amount
    FROM public.expenses WHERE id = NEW.expense_id FOR UPDATE;

    SELECT COALESCE(SUM(amount_paise), 0) INTO v_others
    FROM public.expense_splits
    WHERE expense_id = NEW.expense_id
      AND deleted_at IS NULL
      AND id <> NEW.id;

    IF v_others + NEW.amount_paise > v_amount THEN
      RAISE EXCEPTION 'splits_exceed_amount' USING ERRCODE = '23514';
    END IF;
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS expense_splits_guard_write ON public.expense_splits;
CREATE TRIGGER expense_splits_guard_write
  BEFORE INSERT OR UPDATE ON public.expense_splits
  FOR EACH ROW EXECUTE FUNCTION public.guard_split_write();

DROP POLICY IF EXISTS "expense_splits_insert_members" ON public.expense_splits;
CREATE POLICY "expense_splits_insert_author" ON public.expense_splits FOR INSERT
  WITH CHECK (
    public.can_edit_expense(expense_id)
    AND public.split_user_in_expense_room(expense_id, user_id)
  );

DROP POLICY IF EXISTS "expense_splits_update_payer" ON public.expense_splits;
CREATE POLICY "expense_splits_update_author" ON public.expense_splits FOR UPDATE
  USING (public.can_edit_expense(expense_id))
  WITH CHECK (public.can_edit_expense(expense_id));

-- Trigger functions are not meant to be called directly.
REVOKE ALL ON FUNCTION public.guard_room_member_update() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.guard_expense_write()      FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.guard_split_write()        FROM PUBLIC, anon, authenticated;
