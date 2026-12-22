-- =============================================================================
-- Splitsa — Private settings (owner-only)
-- Migration: 20261215000000_private_settings
--
-- profiles rows are readable by every co-member of your rooms
-- (policy "profiles_select_room_members"), so profiles.monthly_budget_paise
-- leaked each user's budget to their flatmates. The budget now lives in
-- public.private_settings, readable and writable only by its owner.
--
--   1. New table private_settings (id = the user's id), owner-only RLS,
--      server-authoritative updated_at like every other synced table.
--   2. One row per existing profile, seeded with their current budget; the
--      profile column is then cleared (which also bumps profiles.updated_at,
--      so clients pull the cleared value and drop their cached copies).
--   3. Every new profile gets its row automatically, so clients only ever
--      UPDATE it (no insert race between devices).
--   4. Back-compat: app versions released before this one still send
--      monthly_budget_paise on profile updates. A trigger moves that value
--      into private_settings and blanks it on profiles, so old clients keep
--      working and the value is never exposed.
--   5. Account deletion removes the row.
--   6. Monthly salary lives here too (monthly_salary_paise). Older app
--      versions kept it only on the phone; new ones copy it up once.
-- =============================================================================

-- ---------------------------------------------------------------------------
-- 1. Table + RLS
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.private_settings (
  id                   UUID        PRIMARY KEY REFERENCES public.profiles(id) ON DELETE CASCADE,
  monthly_budget_paise BIGINT      CHECK (monthly_budget_paise IS NULL OR monthly_budget_paise >= 0),
  monthly_salary_paise BIGINT      CHECK (monthly_salary_paise IS NULL OR monthly_salary_paise >= 0),
  created_at           TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at           TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  deleted_at           TIMESTAMPTZ
);

-- In case an earlier draft of this table was already applied somewhere.
ALTER TABLE public.private_settings
  ADD COLUMN IF NOT EXISTS monthly_salary_paise BIGINT
  CHECK (monthly_salary_paise IS NULL OR monthly_salary_paise >= 0);

ALTER TABLE public.private_settings ENABLE ROW LEVEL SECURITY;

-- Owner only. No policy grants any other user (room members included) access.
CREATE POLICY "private_settings_select_own" ON public.private_settings
  FOR SELECT USING (id = (SELECT auth.uid()));
CREATE POLICY "private_settings_insert_own" ON public.private_settings
  FOR INSERT WITH CHECK (id = (SELECT auth.uid()));
CREATE POLICY "private_settings_update_own" ON public.private_settings
  FOR UPDATE USING (id = (SELECT auth.uid()))
  WITH CHECK (id = (SELECT auth.uid()));

DROP TRIGGER IF EXISTS private_settings_set_updated_at ON public.private_settings;
CREATE TRIGGER private_settings_set_updated_at
  BEFORE INSERT OR UPDATE ON public.private_settings
  FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();
CREATE INDEX IF NOT EXISTS private_settings_updated_at_idx
  ON public.private_settings(updated_at);

-- ---------------------------------------------------------------------------
-- 2. Backfill from profiles, then clear the shared column
-- ---------------------------------------------------------------------------
INSERT INTO public.private_settings (id, monthly_budget_paise)
SELECT id, monthly_budget_paise FROM public.profiles
ON CONFLICT (id) DO NOTHING;

UPDATE public.profiles
   SET monthly_budget_paise = NULL
 WHERE monthly_budget_paise IS NOT NULL;

-- ---------------------------------------------------------------------------
-- 3 + 4. Triggers on profiles
-- ---------------------------------------------------------------------------
-- Every profile gets its private row.
CREATE OR REPLACE FUNCTION public.create_private_settings()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  INSERT INTO public.private_settings (id) VALUES (NEW.id)
  ON CONFLICT (id) DO NOTHING;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS profiles_create_private_settings ON public.profiles;
CREATE TRIGGER profiles_create_private_settings
  AFTER INSERT ON public.profiles
  FOR EACH ROW EXECUTE FUNCTION public.create_private_settings();

-- Old clients: redirect a budget written to profiles into private_settings.
-- Runs BEFORE the row is stored, so the value never lands on profiles.
CREATE OR REPLACE FUNCTION public.redirect_profile_budget()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  IF NEW.monthly_budget_paise IS NOT NULL THEN
    IF TG_OP = 'UPDATE' THEN
      -- Row already exists (created by profiles_create_private_settings).
      INSERT INTO public.private_settings (id, monthly_budget_paise)
      VALUES (NEW.id, NEW.monthly_budget_paise)
      ON CONFLICT (id) DO UPDATE
        SET monthly_budget_paise = EXCLUDED.monthly_budget_paise;
    END IF;
    -- On INSERT the profile row doesn't exist yet (FK), and a brand-new
    -- profile has no budget worth keeping — just drop it.
    NEW.monthly_budget_paise := NULL;
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS profiles_redirect_budget ON public.profiles;
CREATE TRIGGER profiles_redirect_budget
  BEFORE INSERT OR UPDATE ON public.profiles
  FOR EACH ROW EXECUTE FUNCTION public.redirect_profile_budget();

-- Trigger functions are not for direct calls.
REVOKE ALL ON FUNCTION public.create_private_settings() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.redirect_profile_budget() FROM PUBLIC, anon, authenticated;

-- ---------------------------------------------------------------------------
-- 5. Account deletion also removes private settings
--    (same body as 20261120000000, plus the private_settings DELETE).
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.anonymize_and_delete_user_data(p_user_id UUID)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  -- Purely personal data → hard delete.
  DELETE FROM public.personal_expenses WHERE user_id = p_user_id;
  DELETE FROM public.device_tokens     WHERE user_id = p_user_id;
  DELETE FROM public.private_settings  WHERE id = p_user_id;
  DELETE FROM public.pot_contributions
    WHERE pot_id IN (SELECT id FROM public.pots WHERE owner_type = 'personal' AND user_id = p_user_id);
  DELETE FROM public.pots WHERE owner_type = 'personal' AND user_id = p_user_id;

  -- Leave every room (soft) so they lose read access; shared rows stay.
  UPDATE public.room_members SET deleted_at = NOW()
    WHERE user_id = p_user_id AND deleted_at IS NULL;

  -- Invalidate invites they created.
  UPDATE public.room_invites SET deleted_at = NOW()
    WHERE created_by = p_user_id AND deleted_at IS NULL;

  -- Anonymize the profile other members still see on shared expenses.
  UPDATE public.profiles SET
    display_name         = 'Deleted user',
    email                = NULL,
    upi_id               = NULL,
    avatar_url           = NULL,
    monthly_budget_paise = NULL,
    deleted_at           = NOW()
  WHERE id = p_user_id;

  -- Audit trail retained, actor anonymized.
  UPDATE public.audit_log SET actor_id = NULL WHERE actor_id = p_user_id;
END;
$$;
