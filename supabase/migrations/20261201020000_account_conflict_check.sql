/* A yes/no "is this email or phone already registered?" for the signup
   pages, so they no longer need to read user_profiles before sign-in.

   Why: user_profiles was readable by anyone (see
   20261201030000_private_user_profiles.sql). Signup and the change-phone
   step read it anonymously only to ask "does this exist?". This answers
   exactly that and nothing else — which field clashed, never the row.

   Phones are compared on their last 10 digits (normalise_phone), so
   +91 98765 43210 and 9876543210 count as the same number.

   Ships before the read rule is tightened, so the app can switch to it
   first and the live site never sees a gap. */

CREATE OR REPLACE FUNCTION public.account_conflict(p_email text, p_phone text)
RETURNS text
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT CASE
    WHEN nullif(trim(p_email), '') IS NOT NULL
         AND EXISTS (SELECT 1 FROM user_profiles
                     WHERE lower(email) = lower(trim(p_email)))
      THEN 'email'
    WHEN length(normalise_phone(p_phone)) = 10
         AND EXISTS (SELECT 1 FROM user_profiles
                     WHERE normalise_phone(phone) = normalise_phone(p_phone))
      THEN 'phone'
  END;
$$;

REVOKE ALL ON FUNCTION public.account_conflict(text, text) FROM public;
GRANT EXECUTE ON FUNCTION public.account_conflict(text, text) TO anon, authenticated;
