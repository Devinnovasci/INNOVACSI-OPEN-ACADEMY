-- B2 acceptance: intake dates as data, the 13-week run, level order, direct entry and progress.
begin;

select plan(24);

select tests.mk_profile('b2-ad@example.com') as ad,
       tests.mk_profile('b2-reg@example.com') as reg,
       tests.mk_profile('b2-cql@example.com') as cql,
       tests.mk_profile('b2-student@example.com', 'student', 'active') as student,
       tests.mk_profile('b2-other@example.com', 'student', 'active') as other,
       tests.unit('Academy', 'ISOA') as academy
\gset

select tests.mk_role(:'ad', 'AcademicDirector', 'Academy', :'academy');
select tests.mk_role(:'reg', 'Registrar', 'Academy', :'academy');
select tests.mk_role(:'cql', 'CurriculumQualityLead', 'Academy', :'academy');

select p.id as p01 from catalogue.programmes p
  join catalogue.programme_families f on f.id = p.family_id where f.code = 'CLS-01' \gset
select p.id as p03 from catalogue.programmes p
  join catalogue.programme_families f on f.id = p.family_id where f.code = 'CLS-03' \gset

select tests.login(:'ad');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'ad', 'role', 'authenticated', 'aal', 'aal2')::text, true);

select throws_ok(
  format('select catalogue.create_intake(2027, %L, %L)', 'regular', '2027-01-12'),
  '23514', null,
  'B-AC-01: an intake starts on a Monday');

select throws_ok(
  format('select catalogue.create_intake(2027, %L, %L)', 'direct_entry', '2027-07-12'),
  '23514', null,
  'B-AC-10: a direct-entry intake outside April is refused (D10)');

select catalogue.create_intake(2027, 'regular', date '2027-01-11') as intake \gset

select is((select applications_open from catalogue.intake_derived_dates(:'intake')), date '2026-09-07',
  'B-AC-15: applications open 18 weeks before the start, from data');
select is((select consolidation_decision from catalogue.intake_derived_dates(:'intake')), date '2026-12-21',
  'B-AC-15: the consolidation decision falls 21 days before the start');
select is((select admission_close from catalogue.intake_derived_dates(:'intake')), date '2027-01-04',
  'B-AC-15: admission closes 7 days before the start');

select tests.login(:'reg');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'reg', 'role', 'authenticated', 'aal', 'aal2')::text, true);

select catalogue.create_cohort(:'p01', :'intake') as cohort \gset

select throws_ok(
  format('select catalogue.create_cohort(%L, %L)', :'p01', :'intake'),
  '23505', null,
  'D19: one cohort per programme per intake');

select catalogue.create_level_run(:'cohort', 'beginner', date '2027-01-13') as run \gset

select is((select starts_on from catalogue.level_runs where id = :'run'), date '2027-01-18',
  'B-AC-15: a run moves to the next Monday when given another weekday');
select is((select ends_on from catalogue.level_runs where id = :'run'), date '2027-04-18',
  'B-AC-15: a level run lasts 13 weeks');
select is((select results_on from catalogue.level_runs where id = :'run'), date '2027-04-16',
  'B-AC-15: results fall on the Friday that ends week 13');
select is((select publish_by from catalogue.level_runs where id = :'run'), date '2026-12-07',
  'D75: content is published 6 weeks before the run starts');

-- Level order (D20) and attempts (D31).
select lives_ok(
  format('select catalogue.enrol_student(%L, %L)', :'student', :'run'),
  'B-AC-08: a student starts Beginner normally');

select catalogue.create_level_run(:'cohort', 'intermediate', date '2027-04-19') as run_int \gset
select catalogue.create_level_run(:'cohort', 'advanced', date '2027-07-19') as run_adv \gset

select throws_ok(
  format('select catalogue.enrol_student(%L, %L)', :'other', :'run_int'),
  '23514', null,
  'B-AC-08: a student cannot start Intermediate before passing Beginner');

select throws_ok(
  format('select catalogue.enrol_student(%L, %L)', :'other', :'run_adv'),
  '23514', null,
  'B-AC-08: a student cannot start Advanced before passing Intermediate');

select tests.logout();

select tests.login(:'student');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'student', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select is((select count(*) from catalogue.cohorts), 0::bigint,
  'B-AC-01: a draft cohort is invisible to a student');
select is((select count(*) from catalogue.student_level_progress), 1::bigint,
  'a student sees only their own progress record');

select tests.login(:'reg');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'reg', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select is((select count(*) from catalogue.cohorts), 1::bigint,
  'the Registrar sees the draft cohort');

-- A failed level pauses the student and the repeat uses the next run (D3, D31).
select id as progress from catalogue.student_level_progress where student_id = :'student' \gset
select catalogue.record_level_result(:'progress', 'failed');

select is((select status from catalogue.student_level_progress where id = :'progress'), 'waiting_for_next_run',
  'B-AC-09: a failed level pauses access until the next run');
select is((select result from catalogue.student_level_progress where id = :'progress'), 'failed',
  'B-AC-09: the failure is recorded');

select tests.login(:'ad');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'ad', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select catalogue.create_intake(2027, 'regular', date '2027-07-12') as intake2 \gset

select tests.login(:'reg');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'reg', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select catalogue.create_cohort(:'p01', :'intake2') as cohort2 \gset
select catalogue.create_level_run(:'cohort2', 'beginner', date '2027-07-12') as repeat_run \gset

select lives_ok(
  format('select catalogue.enrol_student(%L, %L)', :'student', :'repeat_run'),
  'B-AC-09: a repeater joins the next cohort''s run of that level');

select is((select attempt_number from catalogue.student_level_progress
           where student_id = :'student' and level_run_id = :'repeat_run'), 2::smallint,
  'D31: the repeat is attempt two');

-- Two failures end the programme.
select id as repeat_progress from catalogue.student_level_progress
  where student_id = :'student' and level_run_id = :'repeat_run' \gset
select catalogue.record_level_result(:'repeat_progress', 'failed');

select tests.login(:'ad');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'ad', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select catalogue.create_intake(2028, 'regular', date '2028-01-10') as intake3 \gset

select tests.login(:'reg');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'reg', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select catalogue.create_cohort(:'p01', :'intake3') as cohort3 \gset
select catalogue.create_level_run(:'cohort3', 'beginner', date '2028-01-10') as third_run \gset

select throws_ok(
  format('select catalogue.enrol_student(%L, %L)', :'student', :'third_run'),
  '23514', null,
  'D31: a third attempt is refused; a second failure ends the programme');

-- April direct entry: Intermediate only, Beginner stored as exempt (D10, D46).
select tests.login(:'cql');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'cql', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select catalogue.upsert_course('CLS03-B1', 'Genomics Foundations', 33, 'published');
select catalogue.upsert_course('CLS03-B2', 'Genomics Practice', 33, 'published');
select catalogue.attach_course((select id from catalogue.courses where code = 'CLS03-B1'),
  (select id from catalogue.levels where programme_id = :'p03' and level = 'intermediate'));
select catalogue.attach_course((select id from catalogue.courses where code = 'CLS03-B2'),
  (select id from catalogue.levels where programme_id = :'p03' and level = 'intermediate'));

select tests.login(:'ad');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'ad', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select catalogue.create_intake(2027, 'direct_entry', date '2027-04-12') as de_intake \gset

select tests.login(:'reg');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'reg', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select catalogue.create_cohort(:'p03', :'de_intake', 'intermediate') as de_cohort \gset
select catalogue.create_level_run(:'de_cohort', 'intermediate', date '2027-04-12', 'direct_entry') as de_run \gset

select lives_ok(
  format('select catalogue.enrol_student(%L, %L, null, %L)', :'other', :'de_run', 'direct_entry'),
  'B-AC-10: a direct entrant joins the April Intermediate run');

select is((select result from catalogue.student_level_progress
           where student_id = :'other' and level = 'beginner'), 'exempt',
  'D46: the direct entrant''s Beginner level is stored as exempt');

select throws_ok(
  format('select catalogue.enrol_student(%L, %L, null, %L)', :'other', :'run', 'direct_entry'),
  '23514', null,
  'B-AC-10: direct entry is never Beginner');

select * from finish();
rollback;
