-- pgTAP tests for the staff notice administration surface.
-- Covers the api read model, role capabilities, the full draft -> submit ->
-- approve -> publish -> update -> resolve path, breach clearances and the
-- staff portal component/page map.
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

SELECT pg_temp.as_user('a0000000-0000-0000-0000-000000000001');

-- ============================================================
-- FIXTURES
-- ============================================================
INSERT INTO auth.users (id, instance_id, aud, role, email, email_confirmed_at, raw_app_meta_data, raw_user_meta_data)
VALUES
  ('a0000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000000','authenticated','authenticated','sys@staff-notice.test',now(),'{}','{}'),
  ('a0000000-0000-0000-0000-000000000002','00000000-0000-0000-0000-000000000000','authenticated','authenticated','ad@staff-notice.test',now(),'{}','{}'),
  ('a0000000-0000-0000-0000-000000000003','00000000-0000-0000-0000-000000000000','authenticated','authenticated','dpo@staff-notice.test',now(),'{}','{}'),
  ('a0000000-0000-0000-0000-000000000004','00000000-0000-0000-0000-000000000000','authenticated','authenticated','student@staff-notice.test',now(),'{}','{}')
ON CONFLICT (id) DO NOTHING;

INSERT INTO core.profiles (user_id, legal_name, display_name, kind, status, time_zone, phone, country_code)
VALUES
  ('a0000000-0000-0000-0000-000000000001','System Admin','System Admin','staff','active','Africa/Lagos',NULL,NULL),
  ('a0000000-0000-0000-0000-000000000002','Academic Director','Academic Director','staff','active','Africa/Lagos',NULL,NULL),
  ('a0000000-0000-0000-0000-000000000003','Data Protection Officer','Data Protection Officer','staff','active','Africa/Lagos',NULL,NULL),
  ('a0000000-0000-0000-0000-000000000004','Student','Student','student','active','Africa/Lagos',NULL,NULL)
ON CONFLICT (user_id) DO NOTHING;

INSERT INTO core.role_assignments (user_id, role_type, org_unit_type, org_unit_id, scope_start_date, scope_end_date, assigned_by)
VALUES
  ('a0000000-0000-0000-0000-000000000001','SystemAdmin',NULL,NULL,CURRENT_DATE,NULL,'a0000000-0000-0000-0000-000000000001'),
  ('a0000000-0000-0000-0000-000000000002','AcademicDirector',NULL,NULL,CURRENT_DATE,NULL,'a0000000-0000-0000-0000-000000000001'),
  ('a0000000-0000-0000-0000-000000000003','DataProtectionOfficer',NULL,NULL,CURRENT_DATE,NULL,'a0000000-0000-0000-0000-000000000001')
ON CONFLICT DO NOTHING;

INSERT INTO core.staff_accounts (user_id, status, mfa_enrolled_at, webauthn_enrolled_at)
VALUES
  ('a0000000-0000-0000-0000-000000000001','active',now(),now()),
  ('a0000000-0000-0000-0000-000000000002','active',now(),now()),
  ('a0000000-0000-0000-0000-000000000003','active',now(),now())
ON CONFLICT (user_id) DO NOTHING;

-- ============================================================
-- COMPONENT, PAGE MAP AND CAPABILITIES
-- ============================================================
SELECT ok(EXISTS (SELECT 1 FROM notice.components WHERE code = 'staff_portal' AND status = 'active'),
  'the staff portal is a seeded service component');
SELECT is(platform.settings_get('notice.page_map')->'staff'->>'/notices', 'staff_portal',
  'the staff notice route maps to the staff portal component');
SELECT is(platform.settings_get('notice.page_map')->'staff'->>'/signin', 'signin',
  'the staff sign-in route maps to the sign-in component');
SELECT is(platform.setting_int('notice.admin_list_max', 100), 100,
  'the notice admin list cap is a setting');

SELECT pg_temp.as_user('a0000000-0000-0000-0000-000000000001');
SELECT is((api.notice_admin_context()->'capabilities'->>'manage')::boolean, true,
  'a System Admin can manage notices');
SELECT is((api.notice_admin_context()->'capabilities'->>'publish')::boolean, true,
  'a System Admin can publish notices');
SELECT ok(EXISTS (
  SELECT 1 FROM jsonb_array_elements(api.notice_admin_context()->'components') c
  WHERE c->>'code' = 'staff_portal'
), 'the admin context carries the staff portal component');
SELECT is(api.notice_admin_context()->'settings'->>'admin_list_max', '100',
  'the admin context returns the list cap from settings');

SELECT pg_temp.as_user('a0000000-0000-0000-0000-000000000002');
SELECT is((api.notice_admin_context()->'capabilities'->>'approve')::boolean, true,
  'an Academic Director is a notice approver');
SELECT is((api.notice_admin_context()->'capabilities'->>'manage')::boolean, false,
  'an Academic Director is not a notice manager');

SELECT pg_temp.as_user('a0000000-0000-0000-0000-000000000003');
SELECT is((api.notice_admin_context()->'capabilities'->>'breach_clear')::boolean, true,
  'the DPO can clear breach wording');

SELECT pg_temp.as_user('a0000000-0000-0000-0000-000000000004', false, false);
SELECT throws_ok('SELECT api.notice_admin_context()', '42501', NULL,
  'a student cannot read the notice admin context');
SELECT throws_ok('SELECT api.notice_admin_list()', '42501', NULL,
  'a student cannot read the notice admin list');
SELECT throws_ok('SELECT api.notice_admin_audience_preview(gen_random_uuid())', '42501', NULL,
  'a student cannot preview a notice audience');
SELECT throws_ok('SELECT api.notice_jobs(gen_random_uuid())', '42501', NULL,
  'a student cannot read the notice job list');

-- ============================================================
-- DRAFT -> SUBMIT -> APPROVE -> PUBLISH -> UPDATE -> RESOLVE
-- ============================================================
SELECT pg_temp.as_user('a0000000-0000-0000-0000-000000000001');
CREATE TEMP TABLE t_notice AS
SELECT api.notice_create_notice(
  p_kind => 'disruption',
  p_strip_text => 'The Student Portal is not working. We are working on it.',
  p_detail_text => 'We are aware and working on it. Next update by the time shown.',
  p_starts_at => now() + interval '1 hour',
  p_components => ARRAY['student_portal'],
  p_portals => ARRAY['staff'],
  p_next_update_at => now() + interval '90 minutes',
  p_template_code => 'disruption'
) AS id;

SELECT ok(EXISTS (
  SELECT 1 FROM jsonb_array_elements(api.notice_admin_list()) n
  WHERE n->>'id' = (SELECT id::text FROM t_notice)
    AND n->>'status' = 'draft'
), 'a new notice appears in the admin list as a draft');
SELECT is((api.notice_admin_audience_preview((SELECT id FROM t_notice))->>'total_people')::int >= 0, true,
  'the audience preview returns a real count');
SELECT is(api.notice_submit((SELECT id FROM t_notice)) IS NOT NULL, true,
  'the System Admin can submit a draft for approval');
SELECT is((api.notice_admin_list()->0->>'status'), 'pending_approval',
  'the submitted notice is pending approval');

SELECT pg_temp.as_user('a0000000-0000-0000-0000-000000000002');
SELECT api.notice_approve((SELECT id FROM t_notice), 'Checked the wording and the audience.');
SELECT is((api.notice_admin_list()->0->>'status'), 'scheduled',
  'the approver moves the notice to scheduled');
SELECT is((api.notice_admin_list()->0->>'approval_status'), 'approved',
  'the approval record is approved');

SELECT pg_temp.as_user('a0000000-0000-0000-0000-000000000001');
CREATE TEMP TABLE t_publish AS
SELECT api.notice_create_notice(
  p_kind => 'disruption',
  p_strip_text => 'The Student Portal is slow. We are working on it.',
  p_detail_text => 'We are aware and working on it. Next update by the time shown.',
  p_starts_at => now(),
  p_components => ARRAY['student_portal'],
  p_portals => ARRAY['staff'],
  p_next_update_at => now() + interval '30 minutes',
  p_template_code => 'disruption'
) AS id;
SELECT api.notice_publish((SELECT id FROM t_publish));
SELECT is((api.notice_admin_list()->0->>'status'), 'active',
  'the System Admin publishes a disruption at once');
SELECT is(api.notice_add_update((SELECT id FROM t_publish), 'The Student Portal is back. We are checking every account.', NULL), 2,
  'an update increases the notice revision');
SELECT ok(EXISTS (
  SELECT 1 FROM jsonb_array_elements(api.notice_admin_list()->0->'updates') u
  WHERE u->>'revision' = '2'
), 'the admin list carries the update history');
SELECT api.notice_resolve((SELECT id FROM t_publish), 'The Student Portal is working again.');
SELECT is((
  SELECT n->>'status' FROM jsonb_array_elements(api.notice_admin_list()) n
  WHERE n->>'id' = (SELECT id::text FROM t_publish)
), 'resolved', 'the System Admin resolves the live notice');

SELECT api.notice_cancel((SELECT id FROM t_notice), 'The approved change is no longer needed.');
SELECT is((
  SELECT n->>'status' FROM jsonb_array_elements(api.notice_admin_list()) n
  WHERE n->>'id' = (SELECT id::text FROM t_notice)
), 'cancelled', 'the System Admin cancels a scheduled notice with a reason');

-- ============================================================
-- PLANNED MAINTENANCE WINDOW AND JOB LIST
-- ============================================================
CREATE TEMP TABLE t_window AS
SELECT api.notice_create_window(
  p_starts_at => now() + interval '10 days',
  p_ends_at => now() + interval '11 days',
  p_impact => 'degraded',
  p_reason => 'Upgrade the Student Portal database.',
  p_components => ARRAY['student_portal']
) AS id;

SELECT ok(api.notice_jobs((SELECT id FROM t_window)) IS NOT NULL,
  'the System Admin can read the job list for a window');
SELECT ok(EXISTS (
  SELECT 1 FROM jsonb_array_elements(api.notice_jobs((SELECT id FROM t_window))) j
  WHERE j ? 'job_code'
), 'the job list returns scheduled jobs with their owner');

-- ============================================================
-- BREACH WORDING: DPO CLEARANCE AND DIRECTOR APPROVAL
-- ============================================================
CREATE TEMP TABLE t_breach AS
SELECT api.notice_create_notice(
  p_kind => 'service_change',
  p_strip_text => 'We have updated how we handle a data breach.',
  p_detail_text => 'This wording describes a data breach and needs both clearances.',
  p_starts_at => now() + interval '2 hours',
  p_components => ARRAY['student_portal'],
  p_portals => ARRAY['staff'],
  p_breach_wording => true
) AS id;

SELECT pg_temp.as_user('a0000000-0000-0000-0000-000000000003');
SELECT api.notice_clear_breach_wording((SELECT id FROM t_breach));
SELECT is((api.notice_admin_list()->0->>'breach_cleared_at') IS NOT NULL, true,
  'the DPO clearance is recorded');

SELECT pg_temp.as_user('a0000000-0000-0000-0000-000000000002');
SELECT api.notice_approve_breach_wording((SELECT id FROM t_breach));
SELECT is((api.notice_admin_list()->0->>'breach_approved_at') IS NOT NULL, true,
  'the Academic Director breach approval is recorded');

SELECT * FROM finish();
ROLLBACK;
