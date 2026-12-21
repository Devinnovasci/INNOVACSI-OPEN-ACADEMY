-- E acceptance: the jobs, idempotency and the RLS boundary (Pack S3, S7).
begin;

select plan(20);

select tests.mk_staff('e5-ad@example.com', 'AcademicDirector') as ad,
       tests.mk_staff('e5-reg@example.com', 'Registrar') as reg,
       tests.mk_staff('e5-eo@example.com', 'ExaminationOfficer') as eo,
       tests.mk_staff('e5-pl@example.com', 'ProgrammeLead', 'Domain',
                      (select id from core.org_units where unit_type = 'Domain' and code = 'CLS')) as pl,
       tests.mk_staff('e5-cql@example.com', 'CurriculumQualityLead') as cql,
       tests.mk_instructor('e5-ins@example.com') as ins,
       tests.mk_staff('e5-mod@example.com', 'AssociateModerator', 'Cohort',
                      (select id from core.org_units where unit_type = 'Cohort' and code = 'CLS-01-2027-01'),
                      current_date + 120) as mod
\gset

select p.id as programme from catalogue.programmes p
  join catalogue.programme_families f on f.id = p.family_id where f.code = 'CLS-07' \gset

select tests.mk_run(:'ad', :'reg', :'programme', tests.monday_after(70)) as run \gset

-- The moderation demand sheet covers weeks 10 to 12, so the run is moved back to week 10.
update catalogue.level_runs
   set starts_on = date_trunc('week', current_date)::date - 70,
       ends_on = date_trunc('week', current_date)::date + 20,
       results_on = date_trunc('week', current_date)::date + 18,
       publish_by = date_trunc('week', current_date)::date - 112
 where id = :'run';
select tests.mk_course('E-JB-01') as course \gset
select tests.mk_course('E-JB-02') as thin \gset
select tests.mk_item(:'course', 't1', 9, :'ins');
select tests.mk_item(:'thin', 't1', 1, :'ins');

select tests.mk_student('e5-s1@example.com', :'run') as s1 \gset
select tests.mk_student('e5-s2@example.com', :'run') as s2 \gset

select is((select count(*) from ops.jobs where owner_group = 'E'), 9::bigint,
  'E-AC: every E job is registered with its owner group (S7)');

-- Setup that needs no role: a published result, a stale claim, a stale request, an exam and a sitting.
insert into assessment.results
  (student_id, level_run_id, programme_id, level, tests, project, exam, total, band, status,
   provisional, published_at, final_on)
select :'s1', :'run', p.id, 'beginner', 60, 60, 60, 60, 'merit', 'published',
       true, now() - interval '25 days', current_date - 1
  from catalogue.cohorts c join catalogue.programmes p on p.id = c.programme_id
 where c.id = (select cohort_id from catalogue.level_runs where id = :'run');

insert into assessment.extenuating_claims
  (student_id, level_run_id, item, item_on, filed_at, evidence_ref, status)
values (:'s2', :'run', 'Monthly test 1', current_date - 6, now() - interval '5 days', 'med-9', 'filed');

insert into assessment.accommodations (student_id, kind, requested_at, status)
values (:'s2', 'extra_time', now() - interval '5 days', 'requested');

insert into assessment.assessments
  (level_run_id, course_id, kind, window_start, window_end, duration_min, created_by)
values (:'run', :'course', 'final_exam', now(), now() + interval '2 hours', 60, :'eo')
returning id as exam \gset

insert into assessment.sittings (assessment_id, type, slot_start, room_ref)
values (:'exam', 'human_proctored', now() + interval '1 day', 'Room 9');

select tests.login(:'eo');
select assessment.set_blueprint(:'thin', 'final_exam', '{"topics":{"t1":3}}', 3);
select assessment.set_blueprint(:'course', 'final_exam', '{"topics":{"t1":3}}', 3);

select ok(assessment.job_bank_depth() >= 1,
  'E-AC: the bank-depth job reports a course below the required depth (D105)');

select tests.login(:'cql');
select is((select count(*) from ops.tasks where source = 'assessment_bank'), 1::bigint,
  'E-AC: the job raises one task for the shallow bank (D105)');

select tests.login(:'eo');
select assessment.job_bank_depth();
select tests.login(:'cql');
select is((select count(*) from ops.tasks where source = 'assessment_bank'), 1::bigint,
  'E-AC: a job that runs twice raises one task, not two (S7)');

select tests.login(:'eo');
select is(assessment.job_item_rest(), 0,
  'E-AC: no item is rested before a window of sittings exists (D105)');
select is(assessment.job_retention_report(), 0,
  'E-AC: nothing is past the retention period in a fresh database (D60)');
select is(assessment.job_result_window(), 1,
  'E-AC: the result-window job reports a result whose 21 days have closed (D73)');
select is(assessment.job_claim_deadlines(), 1,
  'E-AC: the claim job reports a claim undecided after 3 days (CF1)');
select is(assessment.job_accommodation_deadlines(), 1,
  'E-AC: the accommodation job reports a request undecided after 3 days (CF24)');
select is(assessment.job_sitting_coverage(), 1,
  'E-AC: the sitting job reports a human-proctored room with no Invigilator (CF24)');
select is(assessment.job_moderation_demand(), 1,
  'E-AC: the demand-sheet job runs for a run inside the moderation window (D106)');

-- Instances for both students, so the RLS boundary can be checked.
select tests.login(:'s1');
select assessment.record_capture_consent(:'exam', true);
select assessment.start_instance(:'exam') as i1 \gset
select tests.login(:'s2');
select assessment.record_capture_consent(:'exam', true);
select assessment.start_instance(:'exam') as i2 \gset

select tests.login(:'s1');
select is((select count(*) from assessment.question_items), 0::bigint,
  'E-AC: a student never reads the question bank (D72)');
select is((select count(*) from assessment.blueprints), 0::bigint,
  'E-AC: a student never reads a blueprint (D56)');
select is((select count(*) from assessment.exam_instances), 1::bigint,
  'E-AC: a student reads only their own exam instance (D72)');
select is((select count(*) from assessment.results), 1::bigint,
  'E-AC: a student reads only their own result (D73)');
select is((select count(*) from assessment.accommodations), 0::bigint,
  'E-AC: a student never reads another student''s accommodation (CF24)');

select tests.login(:'ins');
select is((select count(*) from assessment.evidence_files), 0::bigint,
  'E-AC: an Instructor reads no evidence file (D79)');

select tests.login(:'mod');
select is((select count(*) from assessment.results), 0::bigint,
  'E-AC: an Associate Moderator reads no result list (D106)');

select tests.login(:'eo');
select is((select count(*) from assessment.exam_instances), 2::bigint,
  'E-AC: the Examination Officer reads every instance (D72)');
select is((select count(*) from assessment.results), 1::bigint,
  'E-AC: the Examination Officer reads the compiled result (D70)');

select * from finish();
rollback;
