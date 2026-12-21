-- D acceptance: the job registry calls every D job, and RLS keeps the default deny (Pack S3, S7).
begin;

select plan(15);

select tests.mk_staff('h-ad@example.com', 'AcademicDirector') as ad,
       tests.mk_staff('h-cql@example.com', 'CurriculumQualityLead') as cql,
       tests.mk_instructor('h-ins@example.com') as ins,
       tests.mk_profile('h-s1@example.com', 'student', 'active') as s1
\gset

select tests.login(:'cql');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'cql', 'role', 'authenticated', 'aal', 'aal2')::text, true);

select is(learning.job_link_checks() >= 0, true,
  'S7: the link-check job runs and reports its count (CF13)');
select is(learning.job_annual_reviews() >= 0, true,
  'S7: the annual-review job runs and reports its count (CF13)');
select is(learning.job_review_queue() >= 0, true,
  'S7: the review-queue job runs and reports its count (D104)');
select is(learning.job_commission_alerts() >= 0, true,
  'S7: the commission-alert job runs and reports its count (D75)');
select is(learning.job_build_fees() >= 0, true,
  'S7: the build-fee job runs and reports its count (D104)');
select is(learning.job_pool_reapproval() >= 0, true,
  'S7: the pool re-approval job runs and reports its count (CF8)');
select is(learning.job_session_coverage() >= 0, true,
  'S7: the session-coverage job runs and reports its count (D9)');
select is(learning.job_session_replacements() >= 0, true,
  'S7: the session-replacement job runs and reports its count (CF1)');
select is(learning.job_recording_ingest() >= 0, true,
  'S7: the recording-ingest job runs and reports its count (CF22)');
select is(learning.job_feedback_meetings() >= 0, true,
  'S7: the feedback-meeting job runs and reports its count (CF12)');

-- Every D job is registered for the runner (Pack S7).
select tests.logout();
select is(
  (select count(*) from ops.jobs where owner_group = 'D' and name like 'learning_%'),
  10::bigint,
  'S7: all ten D jobs are in the registry');

-- Default deny (Pack S3) -----------------------------------------------------------
select tests.login(:'s1');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'s1', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select is((select count(*) from learning.abuse_reports), 0::bigint,
  'S3: a student reads no conduct file');
select is((select count(*) from learning.commissions), 0::bigint,
  'S3: a student reads no build commission');
select is((select count(*) from learning.pool_members), 0::bigint,
  'S3: a student reads no bench record');

select tests.login(:'ins');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'ins', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select is((select count(*) from learning.pool_members where person_id = :'ins'), 0::bigint,
  'S3: a person with no bench record reads none');

select * from finish();
rollback;
