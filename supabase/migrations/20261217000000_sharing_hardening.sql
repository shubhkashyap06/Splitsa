-- =============================================================================
-- Splitsa — Sharing hardening (v1.4)
-- Migration: 20261217000000_sharing_hardening
--
-- Closes the medium-severity gaps from the December security review:
--
--   1. Pots: the owner could move a pot into any room, and a member could
--      create a group pot in someone else's name. Contributions could be
--      moved to any pot.
--      → A pot's owner_type / user_id / room_id and a contribution's
--        pot_id / user_id / amount_paise can't change from the app. Group
--        pots are created in the creator's own name.
--
--   2. Invites: members could insert or edit invite rows directly, skipping
--      the room-invite Edge Function's rate limit, random code generation and
--      max_uses / expiry limits.
--      → Direct insert/update policies removed. The Edge Function (service
--        role) is now the only way to create or change an invite.
--
--   3. Email: every room co-member could read your email address from
--      profiles. The app never needs anyone else's email (and reads your own
--      from the login session).
--      → profiles.email is cleared and kept empty.
--
--   4. Settlements: "I paid you" was recorded with no way for the person
--      being paid to say it never arrived.
--      → The payee can mark a settlement as not received within 30 days.
--        That removes it from balances, and the action is audit-logged.
--
-- Server-side code (service role, SECURITY DEFINER RPCs) is not restricted.
-- Depends on is_client_request() from 20261216000000_access_hardening.
-- =============================================================================

-- ---------------------------------------------------------------------------
-- 1a. Pots: ownership and room can't change from the app
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.guard_pot_update()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
  IF NOT public.is_client_request() THEN
    RETURN NEW;
  END IF;
  IF NEW.owner_type IS DISTINCT FROM OLD.owner_type
     OR NEW.user_id IS DISTINCT FROM OLD.user_id
     OR NEW.room_id IS DISTINCT FROM OLD.room_id THEN
    RAISE EXCEPTION 'pot_owner_immutable'
      USING ERRCODE = '42501',
            HINT = 'A pot can''t be moved to another person or room.';
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS pots_guard_update ON public.pots;
CREATE TRIGGER pots_guard_update
  BEFORE UPDATE ON public.pots
  FOR EACH ROW EXECUTE FUNCTION public.guard_pot_update();

-- Group pots must be created in the creator's own name.
DROP POLICY IF EXISTS "pots_insert_group_members" ON public.pots;
CREATE POLICY "pots_insert_group_members" ON public.pots FOR INSERT
  WITH CHECK (
    owner_type = 'group'
    AND user_id = (SELECT auth.uid())
    AND public.is_room_member(room_id)
  );

-- Owner edits; a group pot's owner must still be in its room.
DROP POLICY IF EXISTS "pots_update_owner" ON public.pots;
CREATE POLICY "pots_update_owner" ON public.pots FOR UPDATE
  USING (
    user_id = (SELECT auth.uid())
    AND (owner_type = 'personal' OR public.is_room_member(room_id))
  )
  WITH CHECK (
    user_id = (SELECT auth.uid())
    AND (owner_type = 'personal' OR public.is_room_member(room_id))
  );

-- ---------------------------------------------------------------------------
-- 1b. Contributions: undo only — never moved or re-valued
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.guard_pot_contribution_update()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
  IF NOT public.is_client_request() THEN
    RETURN NEW;
  END IF;
  IF NEW.pot_id IS DISTINCT FROM OLD.pot_id
     OR NEW.user_id IS DISTINCT FROM OLD.user_id
     OR NEW.amount_paise IS DISTINCT FROM OLD.amount_paise THEN
    RAISE EXCEPTION 'contribution_immutable'
      USING ERRCODE = '42501',
            HINT = 'Undo the contribution and add a new one instead.';
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS pot_contributions_guard_update ON public.pot_contributions;
CREATE TRIGGER pot_contributions_guard_update
  BEFORE UPDATE ON public.pot_contributions
  FOR EACH ROW EXECUTE FUNCTION public.guard_pot_contribution_update();

-- Re-state the policy with an explicit WITH CHECK (same rule, now visible).
DROP POLICY IF EXISTS "pot_contributions_update_owner" ON public.pot_contributions;
CREATE POLICY "pot_contributions_update_owner" ON public.pot_contributions FOR UPDATE
  USING (user_id = (SELECT auth.uid()))
  WITH CHECK (user_id = (SELECT auth.uid()));

-- ---------------------------------------------------------------------------
-- 2. Invites: Edge Function only
-- ---------------------------------------------------------------------------
DROP POLICY IF EXISTS "room_invites_insert_members" ON public.room_invites;
DROP POLICY IF EXISTS "room_invites_update_members" ON public.room_invites;

-- ---------------------------------------------------------------------------
-- 3. Email: never stored on the shared profile
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.strip_profile_email()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
  NEW.email := NULL;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS profiles_strip_email ON public.profiles;
CREATE TRIGGER profiles_strip_email
  BEFORE INSERT OR UPDATE OF email ON public.profiles
  FOR EACH ROW EXECUTE FUNCTION public.strip_profile_email();

-- Nothing is lost: the address stays in auth.users. updated_at moves with
-- this, so phones re-sync the row and drop their cached copy too.
UPDATE public.profiles SET email = NULL WHERE email IS NOT NULL;

COMMENT ON COLUMN public.profiles.email IS
  'Always NULL: room co-members can read profiles, so email is not kept here. Use auth.users.';

-- ---------------------------------------------------------------------------
-- 4. Settlements: the payee can mark one as not received
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.guard_settlement_update()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
  IF NOT public.is_client_request() THEN
    RETURN NEW;
  END IF;
  -- The only change allowed from the app: deleted_at from empty to set.
  IF NEW.id IS DISTINCT FROM OLD.id
     OR NEW.room_id IS DISTINCT FROM OLD.room_id
     OR NEW.payer_id IS DISTINCT FROM OLD.payer_id
     OR NEW.payee_id IS DISTINCT FROM OLD.payee_id
     OR NEW.amount_paise IS DISTINCT FROM OLD.amount_paise
     OR NEW.created_at IS DISTINCT FROM OLD.created_at
     OR OLD.deleted_at IS NOT NULL
     OR NEW.deleted_at IS NULL THEN
    RAISE EXCEPTION 'settlement_immutable'
      USING ERRCODE = '42501',
            HINT = 'A payment can only be marked as not received.';
  END IF;
  NEW.deleted_at := NOW();
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS settlements_guard_update ON public.settlements;
CREATE TRIGGER settlements_guard_update
  BEFORE UPDATE ON public.settlements
  FOR EACH ROW EXECUTE FUNCTION public.guard_settlement_update();

-- Audit every rejection made from the app.
CREATE OR REPLACE FUNCTION public.log_settlement_rejected()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  IF public.is_client_request()
     AND OLD.deleted_at IS NULL AND NEW.deleted_at IS NOT NULL THEN
    INSERT INTO public.audit_log (actor_id, action, table_name, row_id, payload_json)
    VALUES (
      auth.uid(), 'settle.reject', 'settlements', NEW.id,
      jsonb_build_object(
        'room_id', NEW.room_id,
        'payer_id', NEW.payer_id,
        'payee_id', NEW.payee_id,
        'amount_paise', NEW.amount_paise
      )
    );
  END IF;
  RETURN NULL;
END;
$$;

DROP TRIGGER IF EXISTS settlements_log_rejected ON public.settlements;
CREATE TRIGGER settlements_log_rejected
  AFTER UPDATE ON public.settlements
  FOR EACH ROW EXECUTE FUNCTION public.log_settlement_rejected();

DROP POLICY IF EXISTS "settlements_reject_payee" ON public.settlements;
CREATE POLICY "settlements_reject_payee" ON public.settlements FOR UPDATE
  USING (
    payee_id = (SELECT auth.uid())
    AND deleted_at IS NULL
    AND created_at > NOW() - INTERVAL '30 days'
    AND public.is_room_member(room_id)
  )
  WITH CHECK (
    payee_id = (SELECT auth.uid())
    AND public.is_room_member(room_id)
  );

-- ---------------------------------------------------------------------------
-- Trigger functions are not callable as RPCs.
-- ---------------------------------------------------------------------------
REVOKE ALL ON FUNCTION public.guard_pot_update()              FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.guard_pot_contribution_update() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.strip_profile_email()           FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.guard_settlement_update()       FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.log_settlement_rejected()       FROM PUBLIC, anon, authenticated;
