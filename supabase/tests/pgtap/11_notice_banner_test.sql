-- pgTAP tests for Addendum 1: the In-App Notice Banner (SM-K notice module).
-- Covers NF1-NF6 acceptance tests: lead time, phases, reminders, dismissal,
-- wording, audience, components, guard, two-person approval, audit, feed,
-- snapshot checksum, jobs, local time and RLS.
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

SELECT pg_temp.as_user('00000000-0000-0000-0000-000000000001');

-- ============================================================
-- FIXTURES
-- ============================================================
INSERT INTO auth.users (id, instance_id, aud, role, email, email_confirmed_at, raw_app_meta_data, raw_user_meta_data)
VALUES
  ('cccccccc-cccc-cccc-cccc-cccccccccccc','00000000-0000-0000-0000-000000000000','authenticated','authenticated','sys@notice.test',now(),'{}','{}'),
  ('55555555-5555-5555-5555-555555555555','00000000-0000-0000-0000-000000000000','authenticated','authenticated','ad@notice.test',now(),'{}','{}'),
  ('88888888-8888-8888-8888-888888888888','00000000-0000-0000-0000-000000000000','authenticated','authenticated','fin@notice.test',now(),'{}','{}'),
  ('66666666-6666-6666-6666-666666666666','00000000-0000-0000-0000-000000000000','authenticated','authenticated','eo@notice.test',now(),'{}','{}'),
  ('77777777-7777-7777-7777-777777777777','00000000-0000-0000-0000-000000000000','authenticated','authenticated','reg@notice.test',now(),'{}','{}'),
  ('dddddddd-dddd-dddd-dddd-dddddddddddd','00000000-0000-0000-0000-000000000000','authenticated','authenticated','adm@notice.test',now(),'{}','{}'),
  ('ffffffff-ffff-ffff-ffff-ffffffffffff','00000000-0000-0000-0000-000000000000','authenticated','authenticated','dpo@notice.test',now(),'{}','{}'),
  ('11111111-1111-1111-1111-111111111111','00000000-0000-0000-0000-000000000000','authenticated','authenticated','s1@notice.test',now(),'{}','{}'),
  ('11111111-1111-1111-1111-111111111112','00000000-0000-0000-0000-000000000000','authenticated','authenticated','s2@notice.test',now(),'{}','{}')
ON CONFLICT (id) DO NOTHING;

INSERT INTO core.profiles (user_id, legal_name, display_name, kind, status, time_zone, phone, country_code)
VALUES
  ('cccccccc-cccc-cccc-cccc-cccccccccccc','System Admin','System Admin','staff','active','Africa/Lagos',NULL,NULL),
  ('55555555-5555-5555-5555-555555555555','Academic Director','Academic Director','staff','active','Africa/Lagos',NULL,NULL),
  ('88888888-8888-8888-8888-888888888888','Finance Officer','Finance Officer','staff','active','Africa/Lagos',NULL,NULL),
  ('66666666-6666-6666-6666-666666666666','Examination Officer','Examination Officer','staff','active','Africa/Lagos',NULL,NULL),
  ('77777777-7777-7777-7777-777777777777','Registrar','Registrar','staff','active','Africa/Lagos',NULL,NULL),
  ('dddddddd-dddd-dddd-dddd-dddddddddddd','Admission Officer','Admission Officer','staff','active','Africa/Lagos',NULL,NULL),
  ('ffffffff-ffff-ffff-ffff-ffffffffffff','Data Protection Officer','Data Protection Officer','staff','active','Africa/Lagos',NULL,NULL),
  ('11111111-1111-1111-1111-111111111111','Student One','Student One','student','active','Europe/London','+447700900001','GB'),
  ('11111111-1111-1111-1111-111111111112','Student Two','Student Two','student','active','Africa/Lagos','+2348012345678','NG')
ON CONFLICT (user_id) DO NOTHING;

INSERT INTO core.role_assignments (user_id, role_type, org_unit_type, org_unit_id, scope_start_date, scope_end_date, assigned_by)
VALUES
  ('cccccccc-cccc-cccc-cccc-cccccccccccc','SystemAdmin',NULL,NULL,CURRENT_DATE,NULL,'00000000-0000-0000-0000-000000000001'),
  ('55555555-5555-5555-5555-555555555555','AcademicDirector',NULL,NULL,CURRENT_DATE,NULL,'00000000-0000-0000-0000-000000000001'),
  ('88888888-8888-8888-8888-888888888888','FinanceOfficer',NULL,NULL,CURRENT_DATE,NULL,'00000000-0000-0000-0000-000000000001'),
  ('66666666-6666-6666-6666-666666666666','ExaminationOfficer',NULL,NULL,CURRENT_DATE,NULL,'00000000-0000-0000-0000-000000000001'),
  ('77777777-7777-7777-7777-777777777777','Registrar',NULL,NULL,CURRENT_DATE,NULL,'00000000-0000-0000-0000-000000000001'),
  ('dddddddd-dddd-dddd-dddd-dddddddddddd','AdmissionOfficer',NULL,NULL,CURRENT_DATE,NULL,'00000000-0000-0000-0000-000000000001'),
  ('ffffffff-ffff-ffff-ffff-ffffffffffff','DataProtectionOfficer',NULL,NULL,CURRENT_DATE,NULL,'00000000-0000-0000-0000-000000000001')
ON CONFLICT DO NOTHING;

CREATE TEMP TABLE t_family AS
SELECT f.id AS family_id, p.id AS programme_id
FROM org.programme_families f
JOIN org.programmes p ON p.family_id = f.id
WHERE f.code = 'CLS-01';

CREATE TEMP TABLE t_family_b AS
SELECT f.id AS family_id, p.id AS programme_id
FROM org.programme_families f
JOIN org.programmes p ON p.family_id = f.id
WHERE f.code = 'CLS-02';

CREATE TEMP TABLE t_intake AS
WITH ins AS (
  INSERT INTO academic.intakes (label, starts_on, applications_open_on, status)
  VALUES ('Notice Test Intake', CURRENT_DATE + 30, CURRENT_DATE - 10, 'open')
  RETURNING id
) SELECT id FROM ins;

CREATE TEMP TABLE t_cohort_a AS
WITH ins AS (
  INSERT INTO academic.cohorts (programme_id, intake_id, status)
  SELECT (SELECT programme_id FROM t_family), (SELECT id FROM t_intake), 'active'
  RETURNING id
) SELECT id FROM ins;

CREATE TEMP TABLE t_cohort_b AS
WITH ins AS (
  INSERT INTO academic.cohorts (programme_id, intake_id, status)
  SELECT (SELECT programme_id FROM t_family_b), (SELECT id FROM t_intake), 'active'
  RETURNING id
) SELECT id FROM ins;

CREATE TEMP TABLE t_run_a AS
WITH ins AS (
  INSERT INTO academic.level_runs (cohort_id, family_id, intake_id, level, starts_on, ends_on, admission_closes_on, decision_on, kind)
  SELECT (SELECT id FROM t_cohort_a), (SELECT family_id FROM t_family), (SELECT id FROM t_intake),
         'beginner', CURRENT_DATE + 90, CURRENT_DATE + 180, CURRENT_DATE + 83, CURRENT_DATE + 80, 'new_beginner'
  RETURNING id
) SELECT id FROM ins;

CREATE TEMP TABLE t_run_b AS
WITH ins AS (
  INSERT INTO academic.level_runs (cohort_id, family_id, intake_id, level, starts_on, ends_on, admission_closes_on, decision_on, kind)
  SELECT (SELECT id FROM t_cohort_b), (SELECT family_id FROM t_family_b), (SELECT id FROM t_intake),
         'beginner', CURRENT_DATE + 90, CURRENT_DATE + 180, CURRENT_DATE + 83, CURRENT_DATE + 80, 'new_beginner'
  RETURNING id
) SELECT id FROM ins;

CREATE TEMP TABLE t_section_a AS
WITH ins AS (
  INSERT INTO academic.sections (level_run_id, label, cap)
  SELECT (SELECT id FROM t_run_a), 'A', 30
  RETURNING id
) SELECT id FROM ins;

CREATE TEMP TABLE t_section_b AS
WITH ins AS (
  INSERT INTO academic.sections (level_run_id, label, cap)
  SELECT (SELECT id FROM t_run_b), 'A', 30
  RETURNING id
) SELECT id FROM ins;

INSERT INTO academic.seat_allocations (level_run_id, student_id, section_id, priority)
VALUES
  ((SELECT id FROM t_run_a), '11111111-1111-1111-1111-111111111111', (SELECT id FROM t_section_a), 1),
  ((SELECT id FROM t_run_b), '11111111-1111-1111-1111-111111111112', (SELECT id FROM t_section_b), 1);

CREATE TEMP TABLE t_app_a AS
WITH ins AS (
  INSERT INTO admissions.applications (applicant_id, family_id, level_run_id, entry_level, status, submitted_at)
  SELECT '11111111-1111-1111-1111-111111111111', (SELECT family_id FROM t_family),
         (SELECT id FROM t_run_a), 'beginner', 'admitted', now()
  RETURNING id
) SELECT id FROM ins;

CREATE TEMP TABLE t_app_b AS
WITH ins AS (
  INSERT INTO admissions.applications (applicant_id, family_id, level_run_id, entry_level, status, submitted_at)
  SELECT '11111111-1111-1111-1111-111111111112', (SELECT family_id FROM t_family_b),
         (SELECT id FROM t_run_b), 'beginner', 'admitted', now()
  RETURNING id
) SELECT id FROM ins;

CREATE TEMP TABLE t_offer_a AS
WITH ins AS (
  INSERT INTO admissions.offers (application_id, applicant_id, expires_at, terms_version, weekly_effort_hours)
  SELECT (SELECT id FROM t_app_a), '11111111-1111-1111-1111-111111111111',
         now() + interval '7 days', 'v1', 10
  RETURNING id
) SELECT id FROM ins;

CREATE TEMP TABLE t_offer_b AS
WITH ins AS (
  INSERT INTO admissions.offers (application_id, applicant_id, expires_at, terms_version, weekly_effort_hours)
  SELECT (SELECT id FROM t_app_b), '11111111-1111-1111-1111-111111111112',
         now() + interval '7 days', 'v1', 10
  RETURNING id
) SELECT id FROM ins;

INSERT INTO admissions.enrolments
  (student_id, application_id, offer_id, programme_id, family_id, level_run_id, status, first_installment_paid_at)
VALUES
  ('11111111-1111-1111-1111-111111111111', (SELECT id FROM t_app_a), (SELECT id FROM t_offer_a),
   (SELECT programme_id FROM t_family), (SELECT family_id FROM t_family), (SELECT id FROM t_run_a),
   'active', now()),
  ('11111111-1111-1111-1111-111111111112', (SELECT id FROM t_app_b), (SELECT id FROM t_offer_b),
   (SELECT programme_id FROM t_family_b), (SELECT family_id FROM t_family_b), (SELECT id FROM t_run_b),
   'active', now());

CREATE TEMP TABLE t_assessment AS
WITH ins AS (
  INSERT INTO assessment.assessments (level_run_id, kind, weight, duration_min, status)
  SELECT (SELECT id FROM t_run_a), 'final', 50, 120, 'scheduled'
  RETURNING id
) SELECT id FROM ins;

CREATE TEMP TABLE t_slot AS
WITH ins AS (
  INSERT INTO assessment.assessment_slots (assessment_id, starts_at, ends_at, capacity)
  SELECT (SELECT id FROM t_assessment),
         (CURRENT_DATE + 2)::timestamptz + interval '10 hours',
         (CURRENT_DATE + 2)::timestamptz + interval '12 hours', 30
  RETURNING id
) SELECT id FROM ins;

INSERT INTO assessment.exam_instances
  (assessment_id, student_id, slot_id, seed, started_at, ends_at, session_id)
VALUES
  ((SELECT id FROM t_assessment), '11111111-1111-1111-1111-111111111111',
   (SELECT id FROM t_slot), 1, now(), now() + interval '2 hours', 'sess-notice-1');

INSERT INTO finance.invoices
  (enrolment_id, level, instalment_no, status, due_on, number, fiscal_year, currency, total_minor)
SELECT (SELECT e.id FROM admissions.enrolments e WHERE e.student_id = '11111111-1111-1111-1111-111111111111'),
       'beginner', 1, 'issued', '2027-01-06', 'INV-NOTICE-1', 2027, 'NGN', 100000
ON CONFLICT (number) DO NOTHING;

INSERT INTO finance.invoices
  (enrolment_id, level, instalment_no, status, due_on, number, fiscal_year, currency, total_minor)
SELECT (SELECT e.id FROM admissions.enrolments e WHERE e.student_id = '11111111-1111-1111-1111-111111111112'),
       'beginner', 1, 'issued', '2027-01-06', 'INV-NOTICE-2', 2027, 'NGN', 100000
ON CONFLICT (number) DO NOTHING;

INSERT INTO platform.release_freeze_windows (starts_at, ends_at, reason, created_by)
VALUES (now() + interval '20 days', now() + interval '20 days 2 hours', 'Notice test freeze',
        '00000000-0000-0000-0000-000000000001');

CREATE TEMP TABLE t_incident AS
WITH ins AS (
  INSERT INTO platform.incidents (severity, status, ack_due_at, description, owner)
  VALUES ('P2', 'open', now() + interval '15 minutes', 'Paystack is refusing card charges',
          'cccccccc-cccc-cccc-cccc-cccccccccccc')
  RETURNING id
) SELECT id FROM ins;

-- ============================================================
-- NF3: COMPONENTS ARE DATA AND EXCLUDE VIRTUAL LIBRARY / LABS
-- ============================================================
SELECT is((SELECT count(*) FROM notice.components WHERE status = 'active'), 13::bigint,
  'the component list is seeded as data');
SELECT ok(NOT EXISTS (SELECT 1 FROM notice.components
                      WHERE code IN ('virtual_library', 'virtual_labs')),
  'there is no Virtual Library or Virtual Labs component (D93)');
SELECT throws_ok($$ INSERT INTO notice.components (code, name)
                    VALUES ('virtual_library', 'Virtual Library') $$,
  '23514', NULL, 'a Virtual Library component is refused');
SELECT is((SELECT count(*) FROM notice.protected_period_rules WHERE status = 'active'), 12::bigint,
  'the protected-period rules are seeded as data');
SELECT is((SELECT count(*) FROM notice.templates WHERE status = 'approved'), 5::bigint,
  'the wording templates are seeded and approved');

-- ============================================================
-- NF1.1 / NF4: WINDOW, GUARD AND THE BLOCK RULE
-- ============================================================
SELECT pg_temp.as_user('cccccccc-cccc-cccc-cccc-cccccccccccc');
CREATE TEMP TABLE t_win AS
SELECT notice.create_window(now() + interval '9 days', now() + interval '9 days 2 hours',
  'full_outage', 'Database upgrade', NULL, ARRAY['public_site', 'student_portal']) AS id;
SELECT ok((notice.guard_window((SELECT id FROM t_win))->>'ok')::boolean,
  'a quiet window passes the guard');
SELECT is((SELECT count(*) FROM notice.window_components WHERE window_id = (SELECT id FROM t_win)),
  2::bigint, 'the window records its components');
SELECT ok(EXISTS (SELECT 1 FROM core.audit_log
                  WHERE action = 'NOTICE_WINDOW_CREATED'
                    AND object_id = (SELECT id FROM t_win)),
  'creating a window writes an audit row');

CREATE TEMP TABLE t_win_blocked AS
SELECT notice.create_window((CURRENT_DATE + 2)::timestamptz + interval '9 hours',
  (CURRENT_DATE + 2)::timestamptz + interval '13 hours',
  'full_outage', 'Upgrade during a test', NULL, ARRAY['tests_and_exams']) AS id;
SELECT ok((notice.guard_window((SELECT id FROM t_win_blocked))->>'blocked')::boolean,
  'a window over an assessment slot is blocked');
SELECT ok(EXISTS (
  SELECT 1 FROM jsonb_array_elements(notice.guard_window((SELECT id FROM t_win_blocked))->'conflicts') c
  WHERE c->>'source' = 'assessment_slots' AND (c->>'affected_people')::int >= 1),
  'the guard names the assessment slot and the people affected');

CREATE TEMP TABLE t_notice_blocked AS
SELECT notice.create_notice('planned_maintenance'::notice.kind,
  'Tests paused while we upgrade.', 'Save your work.',
  (CURRENT_DATE + 2)::timestamptz + interval '9 hours',
  (CURRENT_DATE + 2)::timestamptz + interval '13 hours',
  (SELECT id FROM t_win_blocked), 'Planned maintenance',
  ARRAY['tests_and_exams'], ARRAY['learn'], NULL::core.role_type[],
  NULL::core.org_unit_type, NULL::uuid, TRUE, FALSE) AS id;
SELECT throws_ok(format('SELECT notice.submit_notice(%L)', (SELECT id FROM t_notice_blocked)),
  'P0001', 'lead_time_violation',
  'planned maintenance inside the lead time is refused');
SELECT notice.mark_emergency((SELECT id FROM t_notice_blocked), 'Exam vendor outage');
SELECT throws_ok(format('SELECT notice.submit_notice(%L)', (SELECT id FROM t_notice_blocked)),
  'P0001', 'protected_period_conflict',
  'an emergency still cannot be submitted over a Block rule');

-- AT-NF4-1: the named approver records an override with a reason.
SELECT pg_temp.as_user('55555555-5555-5555-5555-555555555555');
SELECT notice.override_rule((SELECT id FROM t_win_blocked),
  (SELECT id FROM notice.protected_period_rules WHERE source = 'assessment_slots'),
  'Examination Officer confirmed the slot moves to the next day');
SELECT is((SELECT count(*) FROM notice.overrides WHERE window_id = (SELECT id FROM t_win_blocked)),
  1::bigint, 'the Academic Director records a NoticeOverride row');
SELECT ok(EXISTS (SELECT 1 FROM core.audit_log
                  WHERE action = 'NOTICE_OVERRIDE_GRANTED'
                    AND object_id = (SELECT id FROM t_win_blocked)),
  'the override is audited');
SELECT ok((notice.guard_window((SELECT id FROM t_win_blocked))->>'ok')::boolean,
  'the override clears the block');

SELECT pg_temp.as_user('cccccccc-cccc-cccc-cccc-cccccccccccc');
SELECT lives_ok(format('SELECT notice.submit_notice(%L)', (SELECT id FROM t_notice_blocked)),
  'the overridden window can be submitted');
SELECT throws_ok(format('SELECT notice.approve_notice(%L)', (SELECT id FROM t_notice_blocked)),
  'P0001', 'same_approver', 'the requester cannot approve their own notice');

SELECT pg_temp.as_user('55555555-5555-5555-5555-555555555555');
SELECT lives_ok(format('SELECT notice.approve_notice(%L)', (SELECT id FROM t_notice_blocked)),
  'a different authorised person approves the notice');
SELECT is((SELECT status::text FROM notice.notices WHERE id = (SELECT id FROM t_notice_blocked)),
  'scheduled', 'approval schedules the notice');
SELECT is((SELECT status FROM core.approvals
           WHERE id = (SELECT approval_id FROM notice.notices WHERE id = (SELECT id FROM t_notice_blocked))),
  'approved', 'the approval record is approved');
SELECT ok(EXISTS (SELECT 1 FROM core.audit_log
                  WHERE action = 'NOTICE_APPROVED'
                    AND object_id = (SELECT id FROM t_notice_blocked)),
  'approval is audited');
SELECT ok(EXISTS (SELECT 1 FROM core.audit_log
                  WHERE action = 'NOTICE_APPROVED'
                    AND object_id = (SELECT id FROM t_notice_blocked)
                    AND after IS NOT NULL),
  'the approval audit row carries the after state');

-- AT-NF5-2: a refused action leaves no partial change.
SELECT is((SELECT count(*) FROM notice.overrides WHERE window_id = (SELECT id FROM t_win)),
  0::bigint, 'a refused approval writes no override');

-- ============================================================
-- NF1.1 / NF1.2: LEAD TIME, EMERGENCY AND PHASES
-- ============================================================
SELECT pg_temp.as_user('cccccccc-cccc-cccc-cccc-cccccccccccc');
CREATE TEMP TABLE t_win_soon AS
SELECT notice.create_window(now() + interval '1 day', now() + interval '1 day 2 hours',
  'degraded', 'Short-notice upgrade', NULL, ARRAY['public_site']) AS id;
CREATE TEMP TABLE t_notice_soon AS
SELECT notice.create_notice('planned_maintenance'::notice.kind,
  'Planned maintenance tomorrow.', 'Save your work.',
  now() + interval '1 day', now() + interval '1 day 2 hours',
  (SELECT id FROM t_win_soon), 'Planned maintenance', ARRAY['public_site'],
  ARRAY['www'], NULL::core.role_type[], NULL::core.org_unit_type, NULL::uuid, TRUE, TRUE) AS id;
SELECT throws_ok(format('SELECT notice.submit_notice(%L)', (SELECT id FROM t_notice_soon)),
  'P0001', 'lead_time_violation',
  'AT-NF1-1: planned maintenance inside 72 hours is refused');
SELECT notice.mark_emergency((SELECT id FROM t_notice_soon), 'Security patch for a live vulnerability');
SELECT lives_ok(format('SELECT notice.submit_notice(%L)', (SELECT id FROM t_notice_soon)),
  'AT-NF1-1: an emergency with a reason can be submitted');
SELECT pg_temp.as_user('55555555-5555-5555-5555-555555555555');
SELECT lives_ok(format('SELECT notice.approve_notice(%L)', (SELECT id FROM t_notice_soon)),
  'AT-NF1-1: the emergency needs a second person to approve');

SELECT pg_temp.as_user('cccccccc-cccc-cccc-cccc-cccccccccccc');
CREATE TEMP TABLE t_win_phase AS
SELECT notice.create_window(now() + interval '10 days', now() + interval '10 days 2 hours',
  'full_outage', 'Phase test upgrade', NULL, ARRAY['public_site']) AS id;
CREATE TEMP TABLE t_notice_phase AS
SELECT notice.create_notice('planned_maintenance'::notice.kind,
  'Phase test maintenance.', 'Detail.',
  now() + interval '10 days', now() + interval '10 days 2 hours',
  (SELECT id FROM t_win_phase), 'Planned maintenance', ARRAY['public_site'],
  ARRAY['www'], NULL::core.role_type[], NULL::core.org_unit_type, NULL::uuid, TRUE, FALSE) AS id;
SELECT notice.submit_notice((SELECT id FROM t_notice_phase));
SELECT pg_temp.as_user('55555555-5555-5555-5555-555555555555');
SELECT notice.approve_notice((SELECT id FROM t_notice_phase));

SELECT pg_temp.as_user('cccccccc-cccc-cccc-cccc-cccccccccccc');
UPDATE notice.notices SET starts_at = now() + interval '1 hour', ends_at = now() + interval '3 hours'
WHERE id = (SELECT id FROM t_notice_phase);
CREATE TEMP TABLE t_published AS
SELECT (notice.apply_phase_transitions()->>'published')::int AS published;
SELECT is((SELECT published FROM t_published), 1,
  'AT-NF1.2: the scheduler publishes the notice at its lead time');
SELECT is((SELECT status::text FROM notice.notices WHERE id = (SELECT id FROM t_notice_phase)),
  'active', 'the notice becomes active automatically');
SELECT is(notice.phase('planned_maintenance'::notice.kind, 'active'::notice.status,
           now() + interval '1 hour', now() + interval '3 hours'),
  'upcoming', 'AT-NF1.2: the upcoming phase is derived from the times');
SELECT is(notice.phase('planned_maintenance'::notice.kind, 'active'::notice.status,
           now() - interval '1 hour', now() + interval '1 hour'),
  'in_progress', 'AT-NF1.2: the in-progress phase is derived from the times');
SELECT is(notice.phase('planned_maintenance'::notice.kind, 'active'::notice.status,
           now() - interval '2 hours', now() - interval '1 hour'),
  'finished', 'AT-NF1.2: the finished phase is derived from the times');

UPDATE notice.notices SET starts_at = now() - interval '1 hour', ends_at = now() + interval '1 hour'
WHERE id = (SELECT id FROM t_notice_phase);
CREATE TEMP TABLE t_phase_changes AS
SELECT (notice.apply_phase_transitions()->>'phase_changes')::int AS changes;
SELECT is((SELECT changes FROM t_phase_changes), 1,
  'the scheduler records the upcoming to in-progress phase change');
SELECT is(notice.phase(n.kind, n.status, n.starts_at, n.ends_at, n.next_update_at, n.resolved_at, n.cancelled_at),
  'in_progress', 'the published notice is now in progress')
FROM notice.notices n WHERE n.id = (SELECT id FROM t_notice_phase);

-- ============================================================
-- NF1.3: DISMISSAL AND THE PHASE ADVANCE
-- ============================================================
SELECT pg_temp.as_user('cccccccc-cccc-cccc-cccc-cccccccccccc');
CREATE TEMP TABLE t_notice_dismiss AS
SELECT notice.create_notice('service_change'::notice.kind,
  'New: a faster fees page.', 'The fees page loads faster.',
  now() + interval '1 hour', NULL, NULL, 'Update', ARRAY['payments'],
  ARRAY['learn'], NULL::core.role_type[], NULL::core.org_unit_type, NULL::uuid, TRUE, FALSE) AS id;
SELECT notice.publish_notice((SELECT id FROM t_notice_dismiss));

SELECT pg_temp.as_user('11111111-1111-1111-1111-111111111111', false, false);
SELECT is((SELECT count(*) FROM notice.my_notices('learn', NULL)
           WHERE notice_id = (SELECT id FROM t_notice_dismiss)), 1::bigint,
  'AT-NF3-2: a targeted notice is visible to the student');
SELECT lives_ok(format('SELECT notice.dismiss(%L)', (SELECT id FROM t_notice_dismiss)),
  'AT-NF1.3: an upcoming notice can be dismissed');
SELECT is((SELECT count(*) FROM notice.my_notices('learn', NULL)
           WHERE notice_id = (SELECT id FROM t_notice_dismiss)), 0::bigint,
  'the dismissed upcoming notice is hidden');
SELECT ok(EXISTS (SELECT 1 FROM notice.dismissals
                  WHERE user_id = '11111111-1111-1111-1111-111111111111'
                    AND notice_id = (SELECT id FROM t_notice_dismiss)),
  'the dismissal is recorded for that person');

SELECT pg_temp.as_user('cccccccc-cccc-cccc-cccc-cccccccccccc');
UPDATE notice.notices SET starts_at = now() - interval '1 hour' WHERE id = (SELECT id FROM t_notice_dismiss);
SELECT notice.apply_phase_transitions();
SELECT pg_temp.as_user('11111111-1111-1111-1111-111111111111', false, false);
SELECT is((SELECT count(*) FROM notice.my_notices('learn', NULL)
           WHERE notice_id = (SELECT id FROM t_notice_dismiss)), 1::bigint,
  'AT-NF1.3: the dismissed notice reappears when its phase advances');
SELECT throws_ok(format('SELECT notice.dismiss(%L)', (SELECT id FROM t_notice_dismiss)),
  'P0001', 'not_dismissible',
  'AT-NF1.3: an in-progress notice cannot be dismissed');

-- ============================================================
-- NF1.6: LOCAL TIME
-- ============================================================
SELECT is((SELECT local_start FROM notice.local_day_bounds('2027-01-06'::date, 'Europe/London')),
  '2027-01-06 00:00:00+00'::timestamptz, 'AT-NF1-6: London day bounds are UTC in January');
SELECT is((SELECT local_start FROM notice.local_day_bounds('2027-01-06'::date, 'Africa/Lagos')),
  '2027-01-05 23:00:00+00'::timestamptz, 'AT-NF1-6: Lagos day bounds are UTC+1');

-- ============================================================
-- NF2: DISRUPTION, SNAPSHOT, SERVICE_NOTICE AND WORDING
-- ============================================================
SELECT pg_temp.as_user('cccccccc-cccc-cccc-cccc-cccccccccccc');
CREATE TEMP TABLE t_notice_disruption AS
SELECT notice.create_notice(
  p_kind => 'disruption'::notice.kind,
  p_strip_text => 'Tests are unavailable. We are working on it.',
  p_detail_text => 'Saved answers are kept. A re-sit will follow if needed.',
  p_starts_at => now() - interval '5 minutes',
  p_next_update_at => now() + interval '30 minutes',
  p_label => 'Service disruption',
  p_components => ARRAY['tests_and_exams'],
  p_portals => ARRAY['learn'],
  p_notify => TRUE,
  p_template_code => 'assessment_incident') AS id;
SELECT is(notice.publish_notice((SELECT id FROM t_notice_disruption)), 1,
  'AT-NF2-1: a disruption can be published at once');
SELECT is((SELECT status::text FROM notice.notices WHERE id = (SELECT id FROM t_notice_disruption)),
  'active', 'the disruption is active');
SELECT ok(notice.public_feed()::text LIKE '%' || (SELECT id::text FROM t_notice_disruption) || '%',
  'AT-NF2-1: the disruption is in the public feed');
SELECT ok((SELECT count(*) FROM notice.snapshots) >= 1,
  'AT-NF6-1: publishing writes a snapshot at once');
SELECT ok(notice.verify_snapshot((SELECT max(version) FROM notice.snapshots)),
  'AT-NF6-4: the snapshot checksum verifies');
SELECT is((SELECT notice.payload_checksum(notice.public_feed() - 'checksum')),
          (notice.public_feed()->>'checksum'),
  'AT-NF6-4: the feed checksum matches its notices');
SELECT ok(EXISTS (SELECT 1 FROM platform.outbox
                  WHERE class = 'service_notice'
                    AND payload->>'notice_id' = (SELECT id::text FROM t_notice_disruption)),
  'AT-NF2-1: notify queues a service_notice message');
SELECT ok(EXISTS (SELECT 1 FROM platform.outbox
                  WHERE class = 'service_notice'
                    AND (payload->>'critical')::boolean
                    AND payload->>'notice_id' = (SELECT id::text FROM t_notice_disruption)),
  'AT-NF2-1: a test-affecting notice is marked critical for SMS');
SELECT is((SELECT count(*) FROM notice.updates
           WHERE notice_id = (SELECT id FROM t_notice_disruption)), 0::bigint,
  'publishing does not invent an update row');

-- AT-NF2-3: breach wording needs the DPO and the Academic Director.
CREATE TEMP TABLE t_notice_breach AS
SELECT notice.create_notice(
  p_kind => 'disruption'::notice.kind,
  p_strip_text => 'A data incident affects some accounts.',
  p_detail_text => 'We are investigating.',
  p_breach_wording => TRUE) AS id;
SELECT throws_ok(format('SELECT notice.publish_notice(%L)', (SELECT id FROM t_notice_breach)),
  'P0001', 'breach_wording_pending',
  'AT-NF2-3: breach wording cannot be published without clearance');
SELECT pg_temp.as_user('ffffffff-ffff-ffff-ffff-ffffffffffff');
SELECT lives_ok(format('SELECT notice.clear_breach_wording(%L)', (SELECT id FROM t_notice_breach)),
  'the DPO clears the wording');
SELECT pg_temp.as_user('cccccccc-cccc-cccc-cccc-cccccccccccc');
SELECT throws_ok(format('SELECT notice.publish_notice(%L)', (SELECT id FROM t_notice_breach)),
  'P0001', 'breach_wording_pending',
  'the DPO alone is not enough');
SELECT pg_temp.as_user('55555555-5555-5555-5555-555555555555');
SELECT lives_ok(format('SELECT notice.approve_breach_wording(%L)', (SELECT id FROM t_notice_breach)),
  'the Academic Director approves the wording');
SELECT pg_temp.as_user('cccccccc-cccc-cccc-cccc-cccccccccccc');
SELECT lives_ok(format('SELECT notice.publish_notice(%L)', (SELECT id FROM t_notice_breach)),
  'AT-NF2-3: publishing succeeds after both approvals');

-- AT-NF2-7: an external provider is named plainly.
SELECT throws_ok($$ SELECT notice.create_notice(
    p_kind => 'disruption'::notice.kind,
    p_strip_text => 'Card payments are failing.',
    p_components => ARRAY['payment_gateway']) $$,
  'P0001', 'external_service_note_required',
  'AT-NF2-7: an external-service notice must say so');
CREATE TEMP TABLE t_notice_external AS
SELECT notice.create_notice(
  p_kind => 'disruption'::notice.kind,
  p_strip_text => 'Paystack card payments are failing.',
  p_components => ARRAY['payment_gateway'],
  p_portals => ARRAY['apply'],
  p_external_service_note => 'Paystack, our payment provider, is not accepting cards. The Academy is not down.',
  p_notify => FALSE) AS id;
SELECT notice.publish_notice((SELECT id FROM t_notice_external));
SELECT ok(EXISTS (
  SELECT 1 FROM jsonb_array_elements(notice.public_feed()->'notices') n
  WHERE n->>'id' = (SELECT id::text FROM t_notice_external)
    AND (n->>'external')::boolean
    AND n->>'external_service_note' LIKE 'Paystack%'),
  'AT-NF2-7: the feed says the external provider is the cause');

-- AT-NF2-5: a monitoring alert can only create a draft.
SELECT pg_temp.as_user('cccccccc-cccc-cccc-cccc-cccccccccccc');
CREATE TEMP TABLE t_alert_notice AS
SELECT notice.create_from_alert((SELECT id FROM t_incident), 'payment_gateway') AS id;
SELECT is((SELECT status::text FROM notice.notices WHERE id = (SELECT id FROM t_alert_notice)),
  'draft', 'AT-NF2-5: an alert creates a draft, never a published notice');
SELECT ok(NOT EXISTS (
  SELECT 1 FROM jsonb_array_elements(notice.public_feed()->'notices') n
  WHERE n->>'id' = (SELECT id::text FROM t_alert_notice)),
  'AT-NF2-5: the alert draft is not in the feed');

-- AT-NF2-2: a missed update raises a reminder.
UPDATE notice.notices SET next_update_at = now() - interval '10 minutes'
WHERE id = (SELECT id FROM t_notice_disruption);
SELECT ok((notice.apply_phase_transitions()->>'reminders')::int >= 1,
  'AT-NF2-2: a missed disruption update raises a reminder');
SELECT ok(EXISTS (SELECT 1 FROM platform.outbox
                  WHERE event_type = 'notice_update_missed'
                    AND payload->>'notice_id' = (SELECT id::text FROM t_notice_disruption)),
  'AT-NF2-2: the reminder is queued for the System Admin');
SELECT ok(EXISTS (SELECT 1 FROM notice.updates
                  WHERE notice_id = (SELECT id FROM t_notice_disruption)) = FALSE,
  'AT-NF2-2: a reminder does not fake an update');

-- ============================================================
-- NF3: SCOPE, COMPONENTS, SLOTS AND AUDIENCE PREVIEW
-- ============================================================
SELECT pg_temp.as_user('cccccccc-cccc-cccc-cccc-cccccccccccc');
CREATE TEMP TABLE t_notice_section AS
SELECT notice.create_notice(
  p_kind => 'service_change'::notice.kind,
  p_strip_text => 'Section A has a new timetable.',
  p_detail_text => 'Check the timetable page.',
  p_portals => ARRAY['learn'],
  p_scope_type => 'Section'::core.org_unit_type,
  p_scope_id => (SELECT id FROM t_section_a),
  p_dismissible => TRUE) AS id;
SELECT notice.publish_notice((SELECT id FROM t_notice_section));
SELECT is((SELECT (notice.audience_preview((SELECT id FROM t_notice_section)))->>'total_people')::int,
  1, 'AT-NF3-4: the audience preview counts the one student in the section');
SELECT is((SELECT (notice.audience_preview((SELECT id FROM t_notice_section)))->>'students')::int,
  1, 'AT-NF3-4: the preview separates students from staff');

SELECT pg_temp.as_user('11111111-1111-1111-1111-111111111111', false, false);
SELECT is((SELECT count(*) FROM notice.my_notices('learn', NULL)
           WHERE notice_id = (SELECT id FROM t_notice_section)), 1::bigint,
  'AT-NF3-1: the run A student sees the Section A notice');
SELECT pg_temp.as_user('11111111-1111-1111-1111-111111111112', false, false);
SELECT is((SELECT count(*) FROM notice.my_notices('learn', NULL)
           WHERE notice_id = (SELECT id FROM t_notice_section)), 0::bigint,
  'AT-NF3-1: the run B student does not see it');
SELECT ok(NOT EXISTS (
  SELECT 1 FROM jsonb_array_elements(notice.public_feed()->'notices') n
  WHERE n->>'id' = (SELECT id::text FROM t_notice_section)),
  'AT-NF3-1: a scoped notice is not in the public feed');

-- AT-NF3-2: component targeting.
SELECT pg_temp.as_user('cccccccc-cccc-cccc-cccc-cccccccccccc');
CREATE TEMP TABLE t_notice_component AS
SELECT notice.create_notice(
  p_kind => 'service_change'::notice.kind,
  p_strip_text => 'Fees now show a receipt link.',
  p_components => ARRAY['payments'],
  p_portals => ARRAY['learn']) AS id;
SELECT notice.publish_notice((SELECT id FROM t_notice_component));
SELECT pg_temp.as_user('11111111-1111-1111-1111-111111111111', false, false);
SELECT is((SELECT count(*) FROM notice.my_notices('learn', 'payments')
           WHERE notice_id = (SELECT id FROM t_notice_component)), 1::bigint,
  'AT-NF3-2: the payments notice shows on the payments page');
SELECT is((SELECT count(*) FROM notice.my_notices('learn', 'tests_and_exams')
           WHERE notice_id = (SELECT id FROM t_notice_component)), 0::bigint,
  'AT-NF3-2: the payments notice does not show on a test page');

-- AT-NF2-6 / NF3.6: only students booked in the affected slot.
SELECT pg_temp.as_user('cccccccc-cccc-cccc-cccc-cccccccccccc');
CREATE TEMP TABLE t_notice_slot AS
SELECT notice.create_notice(
  p_kind => 'disruption'::notice.kind,
  p_strip_text => 'Your test slot was interrupted.',
  p_components => ARRAY['tests_and_exams'],
  p_portals => ARRAY['learn'],
  p_slot_ids => ARRAY[(SELECT id FROM t_slot)]) AS id;
SELECT notice.publish_notice((SELECT id FROM t_notice_slot));
SELECT pg_temp.as_user('11111111-1111-1111-1111-111111111111', false, false);
SELECT is((SELECT count(*) FROM notice.my_notices('learn', NULL)
           WHERE notice_id = (SELECT id FROM t_notice_slot)), 1::bigint,
  'AT-NF2-6: the booked student sees the slot notice');
SELECT pg_temp.as_user('11111111-1111-1111-1111-111111111112', false, false);
SELECT is((SELECT count(*) FROM notice.my_notices('learn', NULL)
           WHERE notice_id = (SELECT id FROM t_notice_slot)), 0::bigint,
  'AT-NF2-6: a student not booked in the slot does not see it');
SELECT ok(NOT EXISTS (
  SELECT 1 FROM jsonb_array_elements(notice.public_feed()->'notices') n
  WHERE n->>'id' = (SELECT id::text FROM t_notice_slot)),
  'AT-NF2-6: a slot notice is not public');

-- ============================================================
-- NF4.2 / NF4.3: LOCAL TIME, SOURCE UNAVAILABLE AND RECHECK
-- ============================================================
SELECT is((SELECT local_start FROM finance.protected_invoice_days('2027-01-06', '2027-01-06')
           WHERE student_id = '11111111-1111-1111-1111-111111111111'),
  '2027-01-06 00:00:00+00'::timestamptz,
  'AT-NF4-2: the London student''s due day starts at 00:00 UTC');
SELECT is((SELECT local_start FROM finance.protected_invoice_days('2027-01-06', '2027-01-06')
           WHERE student_id = '11111111-1111-1111-1111-111111111112'),
  '2027-01-05 23:00:00+00'::timestamptz,
  'AT-NF4-2: the Lagos student''s due day starts at 23:00 UTC the day before');
SELECT ok(EXISTS (
  SELECT 1 FROM jsonb_array_elements(
    notice.window_conflicts('2027-01-05 23:30:00+00'::timestamptz, '2027-01-05 23:45:00+00'::timestamptz)->'conflicts') c
  WHERE c->>'source' = 'invoice_due' AND (c->>'affected_people')::int = 1),
  'AT-NF4-2: only the student whose local due day has started is affected');
SELECT ok(NOT EXISTS (
  SELECT 1 FROM jsonb_array_elements(
    notice.window_conflicts('2027-01-05 22:00:00+00'::timestamptz, '2027-01-05 22:15:00+00'::timestamptz)->'conflicts') c
  WHERE c->>'source' = 'invoice_due'),
  'AT-NF4-2: the London student is not affected before midnight local time');

SELECT pg_temp.as_user('cccccccc-cccc-cccc-cccc-cccccccccccc');

-- AT-NF4-3: an unknown source fails closed.
INSERT INTO notice.protected_period_rules (name, source, action, approver_role)
VALUES ('Notice test unknown source', 'mystery_source', 'block', 'SystemAdmin');
CREATE TEMP TABLE t_win_unknown AS
SELECT notice.create_window(now() + interval '5 days', now() + interval '5 days 1 hour',
  'degraded', 'Unknown source test', NULL, ARRAY['public_site']) AS id;
SELECT ok((notice.guard_window((SELECT id FROM t_win_unknown))->'unavailable_sources') ? 'mystery_source',
  'AT-NF4-3: the guard names the source it could not check');
SELECT ok((notice.guard_window((SELECT id FROM t_win_unknown))->>'blocked')::boolean,
  'AT-NF4-3: an unavailable source blocks the window');
CREATE TEMP TABLE t_notice_unknown AS
SELECT notice.create_notice(
  p_kind => 'planned_maintenance'::notice.kind,
  p_strip_text => 'Unknown source maintenance.',
  p_starts_at => now() + interval '5 days',
  p_ends_at => now() + interval '5 days 1 hour',
  p_window_id => (SELECT id FROM t_win_unknown)) AS id;
SELECT throws_ok(format('SELECT notice.submit_notice(%L)', (SELECT id FROM t_notice_unknown)),
  'P0001', 'source_unavailable',
  'AT-NF4-3: submission is refused when a source cannot be checked');
DELETE FROM notice.protected_period_rules WHERE source = 'mystery_source';

-- AT-NF4-4: a source change after approval is flagged again.
INSERT INTO finance.invoices
  (enrolment_id, level, instalment_no, status, due_on, number, fiscal_year, currency, total_minor)
SELECT (SELECT e.id FROM admissions.enrolments e
        WHERE e.student_id = '11111111-1111-1111-1111-111111111111'),
       'beginner', 2, 'issued', (now() + interval '10 days')::date,
       'INV-RECHECK-1', 2027, 'NGN', 50000
ON CONFLICT (number) DO NOTHING;
SELECT ok(notice.recheck_windows() >= 1,
  'AT-NF4-4: a new protected date after approval is flagged again');
SELECT ok(EXISTS (SELECT 1 FROM platform.outbox WHERE event_type = 'notice_window_conflict'),
  'AT-NF4-4: the recheck queues a conflict alert');

-- ============================================================
-- NF1.8 / NF4.7: JOBS INSIDE THE WINDOW
-- ============================================================
CREATE TEMP TABLE t_win_jobs AS
SELECT notice.create_window((now() + interval '12 days')::date::timestamptz,
  (now() + interval '13 days')::date::timestamptz,
  'full_outage', 'Full-day job test', NULL, ARRAY['public_site']) AS id;
SELECT ok((SELECT count(*) FROM notice.jobs_in_window((SELECT id FROM t_win_jobs))) >= 7,
  'AT-NF1-8: the approver sees every scheduled job inside the window');
UPDATE notice.window_jobs SET status = 'ran'
WHERE window_id = (SELECT id FROM t_win_jobs)
  AND job_code = 'backups';
SELECT ok(notice.complete_window((SELECT id FROM t_win_jobs)) >= 1,
  'AT-NF4-7: unconfirmed jobs are recorded as missed');
SELECT is((SELECT status::text FROM notice.windows WHERE id = (SELECT id FROM t_win_jobs)),
  'completed', 'AT-NF4-7: the window closes after jobs are checked');
SELECT ok(EXISTS (SELECT 1 FROM platform.outbox WHERE event_type = 'notice_job_missed'),
  'AT-NF4-7: the missed job is visible to the job monitor');
SELECT ok(EXISTS (SELECT 1 FROM notice.window_jobs
                  WHERE window_id = (SELECT id FROM t_win_jobs)
                    AND job_code = 'backups' AND status = 'ran'),
  'AT-NF4-7: a confirmed job keeps its ran status');

-- AT-NF4.4: deadline tasks are raised, never changed.
CREATE TEMP TABLE t_notice_deadline AS
SELECT notice.create_notice(
  p_kind => 'service_change'::notice.kind,
  p_strip_text => 'Fees page maintenance during the due day.',
  p_starts_at => (now() + interval '10 days')::date::timestamptz + interval '30 minutes',
  p_ends_at => (now() + interval '10 days')::date::timestamptz + interval '2 hours',
  p_components => ARRAY['payments'],
  p_portals => ARRAY['learn']) AS id;
SELECT ok(notice.raise_deadline_tasks((SELECT id FROM t_notice_deadline)) >= 1,
  'AT-NF4-4: an overlapping deadline raises a task to the owning role');
SELECT ok(EXISTS (SELECT 1 FROM notice.deadline_impacts
                  WHERE notice_id = (SELECT id FROM t_notice_deadline)
                    AND source = 'invoice_due' AND task_created),
  'AT-NF4-4: the task is recorded against the notice');
SELECT is((SELECT due_on FROM finance.invoices WHERE number = 'INV-RECHECK-1'),
  (now() + interval '10 days')::date,
  'AT-NF4-4: the deadline itself is not changed');

-- ============================================================
-- NF5.3 / NF5.4: UPDATES, REVISIONS AND HISTORY
-- ============================================================
SELECT pg_temp.as_user('cccccccc-cccc-cccc-cccc-cccccccccccc');
SELECT is(notice.add_update((SELECT id FROM t_notice_section), 'The timetable moved to Friday.', 'in_progress'), 2,
  'AT-NF5-3: an update bumps the revision');
SELECT ok(EXISTS (SELECT 1 FROM notice.updates
                  WHERE notice_id = (SELECT id FROM t_notice_section)
                    AND revision = 2),
  'AT-NF5-3: the update text is stored with its revision');
SELECT is((SELECT revision FROM notice.notices WHERE id = (SELECT id FROM t_notice_section)), 2,
  'AT-NF5-4: the notice revision grows');
SELECT notice.resolve_notice((SELECT id FROM t_notice_section), 'The timetable change is complete.');
SELECT pg_temp.as_user('11111111-1111-1111-1111-111111111111', false, false);
SELECT ok(api.my_notice_history(90)::text LIKE '%' || (SELECT id::text FROM t_notice_section) || '%',
  'AT-NF6-5: the signed-in student can read the closed notice');

-- ============================================================
-- B7 / NF1.5 / NF3.3 / NF2.6 / NF5.3: REMAINING MUSTS
-- ============================================================
SELECT pg_temp.as_user('cccccccc-cccc-cccc-cccc-cccccccccccc');
CREATE TEMP TABLE t_win_overlap_a AS
SELECT notice.create_window(now() + interval '15 days', now() + interval '15 days 1 hour',
  'full_outage', 'First full outage', NULL, ARRAY['public_site']) AS id;
CREATE TEMP TABLE t_win_overlap_b AS
SELECT notice.create_window(now() + interval '15 days', now() + interval '15 days 1 hour',
  'full_outage', 'Second full outage', NULL, ARRAY['public_site']) AS id;
SELECT ok((notice.guard_window((SELECT id FROM t_win_overlap_b))->>'blocked')::boolean,
  'two overlapping full-outage windows on one component are refused');
SELECT ok(EXISTS (
  SELECT 1 FROM jsonb_array_elements(notice.guard_window((SELECT id FROM t_win_overlap_b))->'conflicts') c
  WHERE c->>'source' = 'overlapping_windows'),
  'the overlap is named in the conflicts');
SELECT pg_temp.as_user('55555555-5555-5555-5555-555555555555');
SELECT notice.override_rule((SELECT id FROM t_win_overlap_b),
  (SELECT id FROM notice.protected_period_rules WHERE source = 'overlapping_windows'),
  'The first window moved to the next night');
SELECT pg_temp.as_user('cccccccc-cccc-cccc-cccc-cccccccccccc');
SELECT ok((notice.guard_window((SELECT id FROM t_win_overlap_b))->>'ok')::boolean,
  'the Academic Director can override the overlap');

SELECT ok(EXISTS (SELECT 1 FROM platform.outbox
                  WHERE idempotency_key LIKE 'notice_reminder:%'
                    AND event_type = 'service_notice'),
  'AT-NF1-3: the scheduler queues reminders at the configured offsets');
SELECT is(notice.component_for_path('learn', '/learn/fees'), 'payments',
  'AT-NF3-2: the page-to-component map is data');
SELECT is(notice.component_for_path('learn', '/learn/tests/123'), 'tests_and_exams',
  'AT-NF3-2: the longest mapped prefix wins');
SELECT ok(notice.component_for_path('www', '/not-mapped') IS NULL,
  'an unmapped page has no component');

CREATE TEMP TABLE t_assessment_incident AS
SELECT assessment.declare_incident(
  now() - interval '2 hours', now() - interval '30 minutes',
  ARRAY[(SELECT id FROM t_slot)],
  'cccccccc-cccc-cccc-cccc-cccccccccccc'::uuid,
  '66666666-6666-6666-6666-666666666666'::uuid,
  'A re-sit is offered to the booked students.') AS id;
SELECT notice.link_incident((SELECT id FROM t_notice_slot), (SELECT id FROM t_assessment_incident),
  'https://learn.innovasciopenacademy.com.ng/resit/notice-test');
SELECT pg_temp.as_user('11111111-1111-1111-1111-111111111111');
SELECT ok(EXISTS (
  SELECT 1 FROM notice.my_notices() n
  WHERE n.notice_id = (SELECT id FROM t_notice_slot)
    AND n.notice_resit_url LIKE 'https://learn.innovasciopenacademy.com.ng/%'),
  'AT-NF2-6: the assessment notice links to the re-sit process');
SELECT pg_temp.as_user('cccccccc-cccc-cccc-cccc-cccccccccccc');
SELECT throws_ok(format('SELECT notice.link_incident(%L, %L, %L)',
    (SELECT id FROM t_notice_slot), (SELECT id FROM t_assessment_incident), 'https://evil.example.com/resit'),
  '23514', NULL, 'a re-sit link off the Academy domain is refused');

CREATE TEMP TABLE t_notice_inject AS
SELECT notice.create_notice(
  p_kind => 'service_change'::notice.kind,
  p_strip_text => '<script>alert(1)</script>Receipts are live.') AS id;
SELECT ok(position('<' IN (SELECT strip_text FROM notice.notices WHERE id = (SELECT id FROM t_notice_inject))) = 0,
  'B8: markup is stripped from notice text');
SELECT throws_ok($$ SELECT notice.create_notice(
    p_kind => 'service_change'::notice.kind,
    p_strip_text => 'Read more at https://evil.example.com/phish') $$,
  '23514', NULL, 'B8: a link off the Academy domain is refused');

CREATE TEMP TABLE t_win_extend AS
SELECT notice.create_window(now() + interval '8 days', now() + interval '8 days 1 hour',
  'full_outage', 'Extendable maintenance window', NULL, ARRAY['public_site']) AS id;
CREATE TEMP TABLE t_notice_extend AS
SELECT notice.create_notice(
  p_kind => 'planned_maintenance'::notice.kind,
  p_strip_text => 'Extendable maintenance.',
  p_starts_at => now() + interval '8 days',
  p_ends_at => now() + interval '8 days 1 hour',
  p_window_id => (SELECT id FROM t_win_extend)) AS id;
SELECT notice.submit_notice((SELECT id FROM t_notice_extend));
SELECT pg_temp.as_user('55555555-5555-5555-5555-555555555555');
SELECT notice.approve_notice((SELECT id FROM t_notice_extend));
SELECT pg_temp.as_user('cccccccc-cccc-cccc-cccc-cccccccccccc');
SELECT is(notice.extend_notice((SELECT id FROM t_notice_extend), now() + interval '8 days 2 hours',
  'The upgrade needs another hour.'), 2, 'AT-NF1-2: an extension creates a new revision');
SELECT ok(EXISTS (SELECT 1 FROM notice.updates
                  WHERE notice_id = (SELECT id FROM t_notice_extend)),
  'AT-NF1-2: the extension is a NoticeUpdate');
SELECT lives_ok(format('SELECT notice.cancel_notice(%L, %L)',
    (SELECT id FROM t_notice_extend), 'The vendor moved the change'),
  'AT-NF1-2: a window can be cancelled with a reason');
SELECT is((SELECT status::text FROM notice.notices WHERE id = (SELECT id FROM t_notice_extend)),
  'cancelled', 'the cancelled notice keeps its record');
SELECT is(jsonb_typeof(notice.suggest_windows(interval '1 hour', 3)), 'array',
  'NF4.6: the guard can suggest conflict-free windows');

CREATE TEMP TABLE t_notice_purge AS
SELECT notice.create_notice(
  p_kind => 'service_change'::notice.kind,
  p_strip_text => 'A notice older than retention.') AS id;
UPDATE notice.notices
SET status = 'expired', starts_at = now() - interval '30 months',
    ends_at = now() - interval '30 months' + interval '1 hour'
WHERE id = (SELECT id FROM t_notice_purge);
SELECT ok(notice.purge_notices() >= 1, 'NF5.3: retention removes expired notices');
SELECT ok(NOT EXISTS (SELECT 1 FROM notice.notices WHERE id = (SELECT id FROM t_notice_purge)),
  'NF5.3: the expired notice is gone');

-- ============================================================
-- NF6.6: SERVICE_NOTICE CHANNELS
-- ============================================================
SELECT pg_temp.as_user('cccccccc-cccc-cccc-cccc-cccccccccccc');
SELECT comms.dispatch_outbox(500);
SELECT is((SELECT array_agg(m.channel::text ORDER BY m.channel::text)
           FROM comms.messages m
           JOIN platform.outbox o ON o.id = m.outbox_id
           WHERE o.payload->>'notice_id' = (SELECT id::text FROM t_notice_disruption)
             AND m.recipient_id = '11111111-1111-1111-1111-111111111111'),
  ARRAY['email','in_portal'],
  'AT-NF2-1: SMS is unsupported in the UK, so email and in-portal are used');
SELECT is((SELECT array_agg(m.channel::text ORDER BY m.channel::text)
           FROM comms.messages m
           JOIN platform.outbox o ON o.id = m.outbox_id
           WHERE o.payload->>'notice_id' = (SELECT id::text FROM t_notice_disruption)
             AND m.recipient_id = '11111111-1111-1111-1111-111111111112'),
  ARRAY['email','sms'],
  'AT-NF2-1: a critical test notice uses email and SMS in Nigeria');
SELECT ok(EXISTS (SELECT 1 FROM comms.messages m
                  JOIN platform.outbox o ON o.id = m.outbox_id
                  WHERE o.payload->>'notice_id' = (SELECT id::text FROM t_notice_disruption)
                    AND m.class = 'service_notice'),
  'AT-NF2-1: the message is in the service_notice class');

-- ============================================================
-- NF5.1 / NF6.7 / NF6.8: RLS, TAMPER AND FEED SIZE
-- ============================================================
SELECT ok((octet_length(notice.public_feed()::text) < 10240),
  'AT-NF6-8: the feed stays under 10 KB of text');
SELECT ok(NOT (notice.public_feed()::text ~* '(<img|image_url|base64)'),
  'AT-NF6-8: the feed carries no image payload');

CREATE TEMP TABLE t_snapshot_version AS
SELECT max(version) AS version FROM notice.snapshots;
UPDATE notice.snapshots
SET payload = jsonb_set(payload, '{notices,0,strip_text}', '"tampered"')
WHERE version = (SELECT version FROM t_snapshot_version);
SELECT ok(NOT notice.verify_snapshot((SELECT version FROM t_snapshot_version)),
  'AT-NF6-4: a tampered snapshot fails its checksum');

SET LOCAL ROLE authenticated;
SELECT pg_temp.as_user('11111111-1111-1111-1111-111111111111', false, false);
SELECT is((SELECT count(*) FROM notice.notices), 0::bigint,
  'AT-NF5-1: a student cannot read the notice tables directly');
SELECT throws_ok($$ INSERT INTO notice.notices (kind, strip_text, starts_at, created_by)
                  VALUES ('disruption', 'forged', now(), '11111111-1111-1111-1111-111111111111') $$,
  '42501', NULL, 'AT-NF5-1: a student cannot write a notice');
SELECT is((SELECT count(*) FROM notice.dismissals), 1::bigint,
  'AT-NF5-1: a student reads only their own dismissals');
RESET ROLE;

SET LOCAL ROLE anon;
SELECT ok((SELECT count(*) FROM notice.snapshots) >= 1,
  'AT-NF6-7: the public snapshot is readable without a session');
SELECT is((SELECT count(*) FROM notice.notices), 0::bigint,
  'AT-NF6-7: the notice table itself is not public');
RESET ROLE;

-- AT-NF5.2: audit and state change are one transaction.
SELECT pg_temp.as_user('cccccccc-cccc-cccc-cccc-cccccccccccc');
SELECT is((SELECT count(*) FROM core.audit_log WHERE action = 'NOTICE_PUBLISHED'),
  (SELECT count(*) FROM notice.notices
   WHERE published_at IS NOT NULL AND kind <> 'planned_maintenance'),
  'every direct publish is audited once');
SELECT is((SELECT count(*) FROM notice.notices WHERE status = 'draft' AND label = 'not published'), 0::bigint,
  'no half-written notice is left behind');

SELECT * FROM finish();
ROLLBACK;
