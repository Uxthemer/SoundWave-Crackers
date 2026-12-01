/* Containment for three holes found while dumping the schema (2026-12-01).
   This is the part that needs no app change, so it can go live on its own;
   the read rule on user_profiles is tightened in a follow-up that ships with
   the app changes it needs.

   1. Any signed-in customer could make themselves superadmin.
      The update rule on user_profiles is "your own row", with no limit on
      which columns — and role_id is a column of your own row. Everything
      admin-only (season_is_admin(), the RLS on orders, costs, customers)
      trusts that column. The insert rule was "true", so a new account could
      also simply be created with the superadmin role, or a profile written
      for somebody else's user_id.
      → A trigger now refuses, for website callers (anon / authenticated), any
        insert that is not the caller's own row with the customer role, and
        any update that changes role_id or user_id. Roles are only ever set
        from the dashboard / SQL (the app has no role-changing screen), which
        runs as postgres or service_role and is not affected.

   2. Every stored password was readable by anyone on the internet.
      user_profiles.pwd holds each password base64-encoded (encoding, not
      encryption) so phone sign-in can replay it, and the table's read rule is
      "Enable read access for all users" — true, for public. So anyone with
      the site's public key could download every customer's email and
      password.
      → The stored values are erased and the column can no longer be written
        from the website. Phone sign-in already handles an empty value: it
        tells the customer to use email or Forgot Password. A proper phone
        sign-in (OTP verified on the server, no stored password) replaces it.

   3. phone_auth and otp_verifications were open to anonymous read/write.
      Nothing in the app uses either table.
      → Website roles lose all access to them. */

-- 1 + 2: the guard ------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.user_profiles_guard()
RETURNS trigger
LANGUAGE plpgsql
-- Deliberately NOT security definer: inside a definer function current_user
-- is the owner (postgres), and the check below would wave everyone through.
-- It only reads roles, which every role may read.
SET search_path = public
AS $$
DECLARE
  v_customer_role uuid;
BEGIN
  -- Never keep a recoverable password, whoever writes the row.
  NEW.pwd := NULL;

  -- The dashboard, SQL editor, migrations and edge functions using the
  -- service key are trusted; only the website's roles are checked.
  IF current_user NOT IN ('anon', 'authenticated') THEN
    RETURN NEW;
  END IF;

  IF TG_OP = 'INSERT' THEN
    SELECT id INTO v_customer_role FROM public.roles WHERE name = 'customer';
    IF auth.uid() IS NULL OR NEW.user_id IS DISTINCT FROM auth.uid() THEN
      RAISE EXCEPTION 'A profile can only be created for your own account'
        USING ERRCODE = '42501';
    END IF;
    IF NEW.role_id IS DISTINCT FROM v_customer_role THEN
      RAISE EXCEPTION 'New accounts are customers; roles are assigned by an administrator'
        USING ERRCODE = '42501';
    END IF;
  ELSE
    IF NEW.role_id IS DISTINCT FROM OLD.role_id OR NEW.user_id IS DISTINCT FROM OLD.user_id THEN
      RAISE EXCEPTION 'Roles and account links cannot be changed from the website'
        USING ERRCODE = '42501';
    END IF;
  END IF;

  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION public.user_profiles_guard() FROM public, anon, authenticated;

DROP TRIGGER IF EXISTS user_profiles_guard ON public.user_profiles;
CREATE TRIGGER user_profiles_guard
  BEFORE INSERT OR UPDATE ON public.user_profiles
  FOR EACH ROW EXECUTE FUNCTION public.user_profiles_guard();

-- The insert rule also checks ownership, so the table's own rules say what
-- the trigger enforces.
DROP POLICY IF EXISTS "Authenticated users can insert user profiles" ON public.user_profiles;
DROP POLICY IF EXISTS "Users create their own profile" ON public.user_profiles;
CREATE POLICY "Users create their own profile" ON public.user_profiles
  FOR INSERT TO authenticated
  WITH CHECK (user_id = (SELECT auth.uid()));

-- Erase what was already exposed. (The trigger nulls pwd on any update.)
UPDATE public.user_profiles SET pwd = NULL WHERE pwd IS NOT NULL;

-- 3: unused, open tables --------------------------------------------------------

REVOKE ALL ON TABLE public.phone_auth FROM anon, authenticated;
REVOKE ALL ON TABLE public.otp_verifications FROM anon, authenticated;
