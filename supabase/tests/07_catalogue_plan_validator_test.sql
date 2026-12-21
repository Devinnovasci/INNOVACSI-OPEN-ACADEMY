-- B3 acceptance: the 13-week plan generator and the content-hours validator (§7).
begin;

select plan(17);

select tests.mk_profile('b3-cql@example.com') as cql,
       tests.mk_profile('b3-reg@example.com') as reg,
       tests.mk_profile('b3-ad@example.com') as ad,
       tests.mk_profile('b3-student@example.com', 'student', 'active') as student,
       tests.unit('Academy', 'ISOA') as academy
\gset

select tests.mk_role(:'cql', 'CurriculumQualityLead', 'Academy', :'academy');
select tests.mk_role(:'reg', 'Registrar', 'Academy', :'academy');
select tests.mk_role(:'ad', 'AcademicDirector', 'Academy', :'academy');

select p.id as p05, l.id as level_beg, l2.id as level_int
from catalogue.programmes p
join catalogue.programme_families f on f.id = p.family_id
join catalogue.levels l on l.programme_id = p.id and l.level = 'beginner'
join catalogue.levels l2 on l2.programme_id = p.id and l2.level = 'intermediate'
where f.code = 'CLS-05' \gset

select tests.login(:'ad');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'ad', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select catalogue.create_intake(2027, 'regular', date '2027-01-11') as intake \gset

select tests.login(:'reg');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'reg', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select catalogue.create_cohort(:'p05', :'intake') as cohort \gset
select catalogue.create_level_run(:'cohort', 'beginner', date '2027-01-11') as run \gset

select tests.login(:'cql');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'cql', 'role', 'authenticated', 'aal', 'aal2')::text, true);

select is(catalogue.generate_plan(:'run'), 13,
  'B-AC-12: the generator produces thirteen weeks from the start Monday');
select is((select week_start from catalogue.level_plan_weeks where level_run_id = :'run' and week_no = 1),
  date '2027-01-11', 'B-AC-12: week 1 begins on the run start');
select is((select week_end from catalogue.level_plan_weeks where level_run_id = :'run' and week_no = 13),
  date '2027-04-11', 'B-AC-12: week 13 ends on the run end');
select is((select total_hours from catalogue.level_plan_weeks where level_run_id = :'run' and week_no = 4),
  10.0::numeric, '§7: a test week carries ten hours');
select is((select total_hours from catalogue.level_plan_weeks where level_run_id = :'run' and week_no = 13),
  0.0::numeric, '§7: the results week carries no teaching hours');
select ok((select bool_and(ok) from catalogue.validate_run_plan(:'run')),
  'B-AC-12: no generated week exceeds the weekly cap');

select is((select sum(course_hours) from catalogue.level_plan_weeks where level_run_id = :'run'), 66.0::numeric,
  '§7: the template declares 66 course hours');
select is((select sum(project_hours) from catalogue.level_plan_weeks where level_run_id = :'run'), 25.0::numeric,
  '§7: the template declares 25 project hours');
select is((select sum(assessment_hours) from catalogue.level_plan_weeks where level_run_id = :'run'), 21.5::numeric,
  '§7: the template declares 21.5 assessment hours');

-- A valid level: two courses of 33 hours.
select catalogue.upsert_course('CLS05-B1', 'Systems Foundations', 33, 'published') as c1 \gset
select catalogue.upsert_course('CLS05-B2', 'Network Practice', 33, 'published') as c2 \gset
select catalogue.attach_course(:'c1', :'level_beg');
select catalogue.attach_course(:'c2', :'level_beg');

select ok((select bool_and(ok) from catalogue.validate_level_hours(:'level_beg')),
  'B-AC-11: a level at 66 course hours passes every rule');
select is((select total_hours from catalogue.level_hours(:'level_beg')), 120.0::numeric,
  '§7: the declared buckets total the 120-hour level');

select lives_ok(format('select catalogue.publish_level(%L)', :'level_beg'),
  'B-AC-11: a valid level can be published');

-- One hour over the course cap fails the bucket rule.
select catalogue.upsert_course('CLS05-B3', 'Overrun', 34, 'published') as c3 \gset
select catalogue.attach_course(:'c3', :'level_beg');

select is((select ok from catalogue.validate_level_hours(:'level_beg') where rule = 'course_bucket'), false,
  'B-AC-11: 67 course hours fail the course bucket');
select throws_ok(format('select catalogue.publish_level(%L)', :'level_beg'),
  '23514', null,
  'B-AC-11: a level that fails the validator cannot be published');

-- A level with a single course fails, and a course over 50 hours is refused outright.
select catalogue.attach_course(:'c1', :'level_int');
select is((select ok from catalogue.validate_level_hours(:'level_int') where rule = 'at_least_two_courses'), false,
  'B-AC-11: a level must hold at least two courses');
select throws_ok(
  format('select catalogue.upsert_course(%L, %L, %L, %L)', 'CLS05-B4', 'Too long', 51, 'draft'),
  '23514', null,
  '§7: a course may not declare more than fifty hours');

select tests.login(:'student');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'student', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select throws_ok(format('select catalogue.generate_plan(%L)', :'run'),
  '42501', null,
  'only the Registrar or the Curriculum and Quality Lead generates a plan');

select * from finish();
rollback;
