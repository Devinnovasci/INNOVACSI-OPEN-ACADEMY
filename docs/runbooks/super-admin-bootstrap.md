# SuperAdmin bootstrap

The first SuperAdmin is created by the seed. After that, a SuperAdmin creates every other staff member from the Team page (`/staff/team`).

## 1. Set the email and legal name (new environment)

Edit the two values in the bootstrap block at the top of `supabase/seed/seed.sql`:

```sql
DO $$
DECLARE
  v_email citext := 'abdulmalikmusba@gmail.com';
  v_legal_name text := 'Your Full Name';
BEGIN
  ...
END $$;
```

Then reset and seed:

```bash
npx supabase db reset
```

The seed creates the founder user `00000000-0000-0000-0000-000000000001` with that email and legal name, an active `core.staff_accounts` row, the `SuperAdmin` role and a `core.profiles` row. The two values are stored as `platform.settings` keys `super_admin.email` and `super_admin.legal_name`; `0003_admissions.sql`, `0006_credentials.sql` and `0008_finance.sql` read them with `platform.settings_get`.

## 2. Set the first password

The seed does not know a real password. In the Supabase dashboard, open **Authentication → Users**, find the email, and use **Reset password** or send a magic link. The email must be real and deliverable.

## 3. Sign in

- Staff portal: `https://<deployment>/staff/signin`.
- The first SuperAdmin is already active.
- The **Team** link appears in the notice desk header for SuperAdmins.
- If the session asks for MFA, enrol TOTP/passkey in the Supabase Auth MFA settings or the staff onboarding page.

## 4. Create the rest of the team

1. Open `/staff/team`.
2. Enter the work email, legal name, role and scope; submit.
3. The invite is queued in `platform.outbox`; the existing `comms.dispatch_outbox()` sends the `staff_account_created` email with the temporary password.
4. The new staff member signs in, then `/staff/onboarding` enrols TOTP + passkey and sets a new password. `api.complete_staff_onboarding` activates the account only after both factors are verified.

## 5. Change the founder on an existing database

If the seed already ran and you only need to change the founder's email/legal name, run this in the SQL editor as the database owner:

```sql
SELECT set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-000000000001', true);
SELECT set_config(
  'request.jwt.claims',
  jsonb_build_object(
    'sub', '00000000-0000-0000-0000-000000000001',
    'staff', true,
    'mfa_verified', true,
    'aal', 'aal2'
  )::text,
  true
);

UPDATE auth.users
SET email = 'abdulmalikmusba@gmail.com', email_confirmed_at = now(), updated_at = now()
WHERE id = '00000000-0000-0000-0000-000000000001';

UPDATE core.profiles
SET legal_name = 'Your Full Name', display_name = 'Your Full Name', updated_at = now()
WHERE user_id = '00000000-0000-0000-0000-000000000001';
```

Then use **Reset password** in Supabase Auth for the new email. If the founder's `core.staff_accounts` or `SuperAdmin` role is missing, re-run the `0006_credentials.sql` block or insert the active rows.

## Notes

- The seed helper files read `super_admin.email`/`super_admin.legal_name` from `platform.settings` in their founder rows; the audit actor is the founder id, not the email.
- The first SuperAdmin is the only account created outside the Team page.
- Never commit a real password; use the Supabase Auth reset/magic link.
