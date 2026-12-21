-- E acceptance: compile, publish, the result window, remarking, supplementary work, claims and incidents (D73, CF1).
begin;

select plan(26);

select tests.mk_staff('e3-ad@example.com', 'AcademicDirector') as ad,
       tests.mk_staff('e3-reg@example.com', 'Registrar') as reg,
       tests.mk_staff('e3-eo@example.com', 'ExaminationOfficer') as eo,
       tests.mk_staff('e3-pl@example.com', 'ProgrammeLead', 'Domain',
                      (select id from core.org_units where unit_type = 'Domain' and code = 'CLS')) as pl,
       tests.mk_instructor('e3-ins@example.com') as ins,
       tests.mk_instructor('e3-mod@example.com') as mod
\gset

select p.id as programme from catalogue.programmes p
  join catalogue.programme_families f on f.id = p.family_id where f.code = 'CLS-05' \gset

select tests.mk_run(:'ad', :'reg', :'programme', tests.monday_after(70)) as run \gset
insert into catalogue.level_runs
  (cohort_id, level, starts_on, ends_on, results_on, publish_by, run_status, kind)
select cohort_id, 'intermediate', starts_on + 91, starts_on + 181, starts_on + 179, starts_on + 49,
       'approved', 'new'
  from catalogue.level_runs where id = :'run'
returning id as next_run \gset
select tests.mk_course('E-RE-01') as course \gset
select tests.mk_item(:'course', 't1', 9, :'ins');

select tests.mk_student('e3-s1@example.com', :'run') as s1 \gset
select tests.mk_student('e3-s2@example.com', :'run') as s2 \gset

-- Marks for both students: s1 passes overall but fails the project; s2 fails outright.
insert into assessment.marks (student_id, level_run_id, course_id, component, marker_id, value)
values (:'s1', :'run', :'course', 'monthly_test_1', :'ins', 70),
       (:'s1', :'run', :'course', 'monthly_test_2', :'ins', 60),
       (:'s1', :'run', :'course', 'project', :'ins', 40),
       (:'s1', :'run', :'course', 'final_exam', :'ins', 60),
       (:'s2', :'run', :'course', 'monthly_test_1', :'ins', 40),
       (:'s2', :'run', :'course', 'monthly_test_2', :'ins', 30),
       (:'s2', :'run', :'course', 'project', :'ins', 30),
       (:'s2', :'run', :'course', 'final_exam', :'ins', 40);

select tests.login(:'eo');
select assessment.set_blueprint(:'course', 'monthly_test_1', '{"topics":{"t1":3}}', 3);
select is(assessment.compile_results(:'run'), 2,
  'E-AC: the Examination Officer compiles a result for every student on the run (D70)');
select is((select total from assessment.results where student_id = :'s1' and level_run_id = :'run'), 53.00::numeric,
  'E-AC: the level total is 0.20 tests + 0.40 project + 0.40 exam (D1)');

select tests.login(:'s1');
select throws_ok(format('select assessment.request_remark(%L, %L)',
                        assessment.result_of(:'run', :'s1'), 'final_exam'),
  '23514', null, 'E-AC: a remark is requested only after publication (D49)');

select tests.login(:'reg');
select is(assessment.publish_results(:'run'), 2,
  'E-AC: the Registrar publishes the results at the end of week 13 (D73)');
select is((select status || '/' || provisional::text from assessment.results
            where student_id = :'s1' and level_run_id = :'run'), 'published/true',
  'E-AC: a published result is provisional inside the window (D73)');
select is((select result from catalogue.student_level_progress
            where student_id = :'s1' and level_run_id = :'run'), 'provisional',
  'E-AC: the student enters the next level as provisional (D73)');

select tests.login(:'s1');
select assessment.request_remark(assessment.result_of(:'run', :'s1'), 'final_exam') as rem \gset
select ok(:'rem' is not null, 'E-AC: a student requests a remark within 5 working days (D49)');

select tests.login(:'s2');
select throws_ok(format('select assessment.request_remark(%L, %L)',
                        assessment.result_of(:'run', :'s1'), 'project'),
  '42501', null, 'E-AC: only the student requests a remark on their own result');

select tests.login(:'reg');
select throws_ok(format('select assessment.finalise_result(%L)', assessment.result_of(:'run', :'s1')),
  '23514', null, 'E-AC: a result is not final while a remark is open (D73)');

select tests.login(:'pl');
select lives_ok(format('select assessment.assign_second_marker(%L, %L)', :'rem', :'mod'),
  'E-AC: the Programme Lead assigns a second marker who marks blind (D49)');

select tests.login(:'mod');
select is(assessment.complete_remark(:'rem', 80), 80.00::numeric,
  'E-AC: the second marker completes the remark (D49)');
select tests.login(:'reg');
select is((select total from assessment.results where student_id = :'s1' and level_run_id = :'run'), 61.00::numeric,
  'E-AC: the result is recalculated from the remarked component (D49)');
select tests.login(:'s1');

select tests.login(:'s1');
select assessment.request_supplementary(assessment.result_of(:'run', :'s1')) as supp \gset
select ok(:'supp' is not null,
  'E-AC: a student at 50% or more who failed only the project may resubmit once (D54)');

select tests.login(:'ins');
select is(assessment.mark_supplementary(:'supp', 70), 50.00::numeric,
  'E-AC: the resubmission counts as 50 in the level total, capped (D54)');
select tests.login(:'reg');
select is((select total from assessment.results where student_id = :'s1' and level_run_id = :'run'), 65.00::numeric,
  'E-AC: the level total is recalculated after the resubmission (D54)');

select is(assessment.can_sit_test_one(:'s1', :'next_run'), false,
  'E-AC: a provisional student cannot sit Monthly Test 1 until the result is final (D73)');

select tests.login(:'reg');
select is(assessment.finalise_result(assessment.result_of(:'run', :'s1')), 'final',
  'E-AC: the Registrar publishes the final result inside 21 days (D73)');
select is((select result from catalogue.student_level_progress
            where student_id = :'s1' and level_run_id = :'run'), 'passed',
  'E-AC: a confirmed pass clears provisional status (D73)');
select is(assessment.can_sit_test_one(:'s1', :'next_run'), true,
  'E-AC: the student may sit Monthly Test 1 once the result is final (D73)');

select lives_ok(format('select assessment.finalise_result(%L)', assessment.result_of(:'run', :'s2')),
  'E-AC: the Registrar finalises the second result');
select is((select result || '/' || access::text from catalogue.student_level_progress
            where student_id = :'s2' and level_run_id = :'run'), 'failed/restricted',
  'E-AC: a confirmed fail pauses access and the repeat route is B''s (D73)');

-- CF1: extenuating circumstances and a make-up on a fresh instance.
select tests.login(:'s1');
select assessment.file_claim(:'run', 'Monthly test 1', current_date, 'med-1', 'monthly_test_1') as c1 \gset
select ok(:'c1' is not null, 'E-AC: a student files an extenuating claim with evidence (CF1)');
select assessment.file_claim(:'run', 'Monthly test 2', current_date, 'med-2', 'monthly_test_2') as c2 \gset
select ok(:'c2' is not null, 'E-AC: a second claim inside the limit is accepted for decision (CF1)');

select tests.login(:'eo');
select assessment.decide_claim(:'c1', true, 'Evidence accepted');
select assessment.decide_claim(:'c2', true, 'Evidence accepted');

select tests.login(:'s1');
select throws_ok(format('select assessment.file_claim(%L, %L, current_date, %L, %L)',
                        :'run', 'Final exam', 'med-3', 'final_exam'),
  '23514', null, 'E-AC: at most 2 accepted claims are allowed per level (CF1)');

select tests.login(:'eo');
select assessment.schedule(:'run', :'course', 'monthly_test_1', now(), now() + interval '1 hour', 30) as mt1 \gset
select assessment.make_up_instance(:'c1') as makeup \gset
select is((select events -> 0 ->> 'penalty' from assessment.exam_instances where id = :'makeup'), '0',
  'E-AC: an accepted claim produces a make-up on a new instance with no penalty (CF1)');

-- CF1: an outage of more than 15 minutes gives every affected student a remedy.
select assessment.declare_incident('platform', now() - interval '30 minutes', now(),
                                   array[:'s1']::uuid[]) as inc \gset
select is((select count(*) from assessment.incident_remedies where incident_id = :'inc'), 1::bigint,
  'E-AC: an outage over 15 minutes gives every affected student a re-sit or extension (CF1)');

select * from finish();
rollback;
