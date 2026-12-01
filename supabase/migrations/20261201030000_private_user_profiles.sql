/* Customer profiles stop being public.

   The read rule on user_profiles was "Enable read access for all users" —
   true, for public — created in the dashboard, never in a migration. Anyone
   with the site's public key could list every customer's name, phone, email
   and address (156 rows on 2026-12-01), and until
   20261201010000_contain_user_profiles.sql, their passwords too.

   Now a profile is readable by its owner and by admin/superadmin (every
   admin screen — Users, Customers, the customer lookup, referrals, reports —
   runs as one of those). The anonymous reads the app used to make (signup
   duplicate check, a pre-login existence check, phone sign-in) were removed
   from the app or replaced by account_conflict() before this shipped.

   season_is_admin() is SECURITY DEFINER and reads user_profiles as its
   owner, so using it inside a user_profiles policy does not recurse. */

DROP POLICY IF EXISTS "Enable read access for all users" ON public.user_profiles;

DROP POLICY IF EXISTS "Users read their own profile" ON public.user_profiles;
CREATE POLICY "Users read their own profile" ON public.user_profiles
  FOR SELECT TO authenticated
  USING (user_id = (SELECT auth.uid()));

DROP POLICY IF EXISTS "Admins read all profiles" ON public.user_profiles;
CREATE POLICY "Admins read all profiles" ON public.user_profiles
  FOR SELECT TO authenticated
  USING ((SELECT public.season_is_admin()));

-- Nothing about a profile is for visitors who are not signed in.
REVOKE ALL ON TABLE public.user_profiles FROM anon;
