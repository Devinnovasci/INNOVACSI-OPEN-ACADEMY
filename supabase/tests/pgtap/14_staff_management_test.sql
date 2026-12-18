-- pgTAP tests for staff creation, invitation and first-login activation.
BEGIN;
SELECT no_plan();

CREATE OR REPLACE FUNCTION pg_temp.as_user(p_user uuid, p_staff boolean DEFAULT true, p_mfa boolean DEFAULT true)
RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  PERFORM set_config('request.jwt.claim.sub', p_user::text, true);
  PERFORM set_config('request.jwt.claims', jsonb_build_object(
    'sub', p_user, 'staff', p_staff, 'mfa_verified', p_mfa,
    'aal', CASE WHEN p_mfa THEN 'aal2' ELSE 'aal1' END,
    'amr', CASE WHEN p_mfa THEN '{"webauthn"}'::text[] ELSE '{}'::text[] END
  )::text, true);
END;
$$;

SELECT pg_temp.as_user('b0000000-0000-0000-0000-000000000001');

-- A SuperAdmin actor.
INSERT INTO auth.users (id, instance_id, aud, role, email, email_confirmed_at, raw_app_meta_data, raw_user_meta_data)
VALUES
  ('b0000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000000','authenticated','authenticated','super@staff-mgmt.test',now(),'{}','{}')
ON CONFLICT (id) DO NOTHING;

INSERT INTO core.profiles (user_id, legal_name, display_name, kind, status, time_zone)
VALUES
  ('b0000000-0000-0000-0000-000000000001','Super Admin','Super Admin','staff','active','Africa/Lagos')
ON CONFLICT (user_id) DO NOTHING;

INSERT INTO core.staff_accounts (user_id, status, mfa_enrolled_at, webauthn_enrolled_at)
VALUES
  ('b0000000-0000-0000-0000-000000000001','active',now(),now())
ON CONFLICT (user_id) DO NOTHING;

INSERT INTO core.role_assignments (user_id, role_type, org_unit_type, org_unit_id, scope_start_date, scope_end_date, assigned_by)
VALUES
  ('b0000000-0000-0000-0000-000000000001','SuperAdmin',NULL,NULL,CURRENT_DATE,NULL,'b0000000-0000-0000-0000-000000000001')
ON CONFLICT DO NOTHING;

-- ============================================================
-- CREATE AND INVITE
-- ============================================================
CREATE TEMP TABLE created_staff AS
SELECT api.create_staff_account(
  'invited@staff-mgmt.test',
  'Invited Staff',
  'Invited Staff',
  'Instructor',
  'Academy',
  'b0000000-0000-0000-0000-000000000002'::uuid,
  CURRENT_DATE,
  CURRENT_DATE + 90
) AS user_id;

SELECT isnt((SELECT user_id FROM created_staff), NULL,
  'api.create_staff_account creates a staff user');
SELECT ok(EXISTS (
  SELECT 1 FROM core.profiles p JOIN created_staff c ON p.user_id = c.user_id
  WHERE p.kind = 'staff' AND p.status = 'active'
), 'the staff profile is created');
SELECT ok(EXISTS (
  SELECT 1 FROM core.staff_accounts s JOIN created_staff c ON s.user_id = c.user_id
  WHERE s.status = 'pending'
), 'the staff account starts pending');
SELECT ok(EXISTS (
  SELECT 1 FROM core.role_assignments r JOIN created_staff c ON r.user_id = c.user_id
  WHERE r.role_type = 'Instructor' AND r.status = 'active'
), 'the Instructor role is assigned');
SELECT ok(EXISTS (
  SELECT 1 FROM platform.outbox o JOIN created_staff c
    ON o.payload->>'user_id' = c.user_id::text
  WHERE o.event_type = 'staff_account_created'
), 'the invitation is queued in the outbox');
SELECT ok(EXISTS (
  SELECT 1 FROM comms.templates t
  WHERE t.code = 'staff_account_created' AND t.status = 'approved'
), 'the invitation template is approved');

-- ============================================================
-- ACTIVATION
-- ============================================================
INSERT INTO auth.mfa_factors (id, user_id, factor_type, status, friendly_name, created_at, updated_at)
SELECT gen_random_uuid(), c.user_id, 'totp', 'verified', 'Test authenticator', now(), now() FROM created_staff c;
INSERT INTO auth.mfa_factors (id, user_id, factor_type, status, friendly_name, created_at, updated_at)
SELECT gen_random_uuid(), c.user_id, 'webauthn', 'verified', 'Test passkey', now(), now() FROM created_staff c;

SELECT pg_temp.as_user((SELECT user_id FROM created_staff));
SELECT lives_ok('SELECT api.complete_staff_onboarding()',
  'a staff member with TOTP and WebAuthn can activate');
SELECT ok(EXISTS (
  SELECT 1 FROM core.staff_accounts s JOIN created_staff c ON s.user_id = c.user_id
  WHERE s.status = 'active' AND s.mfa_enrolled_at IS NOT NULL AND s.webauthn_enrolled_at IS NOT NULL
), 'the staff account becomes active with both enrolment timestamps');

-- A second staff member without factors cannot activate.
SELECT pg_temp.as_user('b0000000-0000-0000-0000-000000000001');
CREATE TEMP TABLE created_staff_2 AS
SELECT api.create_staff_account(
  'invited2@staff-mgmt.test',
  'Second Staff',
  'Second Staff',
  'Instructor',
  'Academy',
  'b0000000-0000-0000-0000-000000000002'::uuid,
  CURRENT_DATE,
  CURRENT_DATE + 90
) AS user_id;

SELECT pg_temp.as_user((SELECT user_id FROM created_staff_2));
SELECT throws_ok('SELECT api.complete_staff_onboarding()', 'P0001',
  'TOTP and WebAuthn must be enrolled before activation',
  'activation refuses a user without both factors');

SELECT * FROM finish();
ROLLBACK;
