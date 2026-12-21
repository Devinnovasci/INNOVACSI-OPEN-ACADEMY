-- E acceptance: the project standard, marking, rolling moderation and the demand sheet (D102, D106).
begin;

select plan(21);

select tests.mk_staff('e2-ad@example.com', 'AcademicDirector') as ad,
       tests.mk_staff('e2-reg@example.com', 'Registrar') as reg,
       tests.mk_staff('e2-eo@example.com', 'ExaminationOfficer') as eo,
       tests.mk_staff('e2-pl@example.com', 'ProgrammeLead', 'Domain',
                      (select id from core.org_units where unit_type = 'Domain' and code = 'CLS')) as pl,
       tests.mk_instructor('e2-ins1@example.com') as ins1,
       tests.mk_instructor('e2-ins2@example.com') as ins2,
       tests.mk_staff('e2-mod@example.com', 'AssociateModerator', 'Cohort',
                      (select id from core.org_units where unit_type = 'Cohort' and code = 'CLS-01-2027-01'),
                      current_date + 120) as mod
\gset

select p.id as programme from catalogue.programmes p
  join catalogue.programme_families f on f.id = p.family_id where f.code = 'CLS-04' \gset

select tests.mk_run(:'ad', :'reg', :'programme', tests.monday_after(70)) as run \gset
select tests.mk_course('E-PR-01') as course \gset
select tests.mk_item(:'course', 't1', 9, :'ins1');

select tests.mk_student('e2-s1@example.com', :'run') as s1 \gset
select tests.mk_student('e2-s2@example.com', :'run') as s2 \gset
select tests.mk_student('e2-s3@example.com', :'run') as s3 \gset
select tests.mk_student('e2-s4@example.com', :'run') as s4 \gset

select id as section from catalogue.sections where level_run_id = :'run' order by label limit 1 \gset
select tests.mk_delivery(:'run', :'course', :'ins1', :'ins2', :'section');

-- The demand sheet and tolerance are data; a test may tighten them.
update core.settings set value = '2' where key = 'assessment.tolerance_min_sample';
update core.settings set value = '1' where key = 'assessment.moderator_capacity';

select tests.login(:'s1');
select assessment.open_project(:'run', :'course') as p1 \gset
select ok(:'p1' is not null, 'E-AC: a student opens the level project (D102)');

select assessment.save_version(:'p1', 'proposal',
  '[{"name":"proposal.pdf","mb":2}]'::jsonb) as v_prop \gset
select ok(:'v_prop' is not null, 'E-AC: every save is a timestamped version (D102)');

select throws_ok(
  format('select assessment.save_version(%L, %L, %L, null, null, 600)', :'p1', 'final',
         '[{"name":"data.csv","mb":600}]'),
  '23514', null, 'E-AC: a file over the limit is refused with the link route offered (D102)');

select assessment.save_version(:'p1', 'final', '[{"name":"report.pdf","mb":4}]'::jsonb,
  'https://github.com/example/project', 'abc123', 4) as v_final \gset
select ok(:'v_final' is not null, 'E-AC: a public repository link with the commit is accepted (D102)');

select throws_ok(format('select assessment.submit_project(%L)', :'p1'),
  '23514', null, 'E-AC: a submission without an AI-use declaration is refused (CF5)');

select assessment.declare_ai(:'v_final', 'ChatGPT', 'Drafting the report',
  'Checked every figure against the notebook') as decl \gset
select ok(:'decl' is not null, 'E-AC: the AI-use declaration is recorded (CF5)');

select assessment.submit_project(:'p1') as hash \gset
select is(length(:'hash'), 64, 'E-AC: the final bundle hash is stored and returned for the receipt (D102)');

select throws_ok(
  format('select assessment.save_version(%L, %L, %L)', :'p1', 'final', '[]'),
  '23514', null, 'E-AC: the submission locks at the deadline (D102)');

select is((select count(*) from assessment.project_versions where project_id = :'p1'), 2::bigint,
  'E-AC: every save of the project is kept as a version (D102)');

-- A second and third project, so a section can breach the tolerance.
select tests.login(:'s2');
select assessment.open_project(:'run', :'course') as p2 \gset
select assessment.save_version(:'p2', 'final', '[{"name":"report.pdf","mb":3}]'::jsonb) as v2 \gset
select assessment.declare_ai(:'v2', 'Copilot', 'Code completion', 'Reviewed every suggestion');
select assessment.submit_project(:'p2');

select tests.login(:'s3');
select assessment.open_project(:'run', :'course') as p3 \gset
select assessment.save_version(:'p3', 'final', '[{"name":"report.pdf","mb":3}]'::jsonb) as v3 \gset
select assessment.declare_ai(:'v3', 'None', 'No AI used', 'Written without AI');
select assessment.submit_project(:'p3');

select tests.login(:'s4');
select assessment.open_project(:'run', :'course') as p4 \gset
select assessment.save_version(:'p4', 'final', '[{"name":"report.pdf","mb":3}]'::jsonb) as v4 \gset
select assessment.declare_ai(:'v4', 'None', 'No AI used', 'Written without AI');
select assessment.submit_project(:'p4');

select tests.login(:'ins1');
select assessment.mark_project(:'p1', 82) as m1 \gset
select ok(:'m1' is not null, 'E-AC: the instructor marks the project 0 to 100 (D5)');
select is((select reason from assessment.moderation_queue where project_id = :'p1'), 'distinction',
  'E-AC: every Distinction project enters the moderation queue at once (D106)');

select assessment.mark_project(:'p2', 80) as m2 \gset
select assessment.mark_project(:'p3', 65) as m3 \gset

select tests.login(:'ins2');
select throws_ok(format('select assessment.mark_project(%L, 70)', :'p4'),
  '42501', null, 'E-AC: only the instructor who delivered the course marks it (D70)');

select tests.login(:'s1');
select throws_ok(format('select assessment.mark_project(%L, 70)', :'p4'),
  '42501', null, 'E-AC: a student never marks a project');

select tests.login(:'mod');
select is(assessment.remark((select id from assessment.moderation_queue where project_id = :'p1'), 60), -22.00::numeric,
  'E-AC: the moderator re-marks blind and the difference is recorded (D106)');
select assessment.remark((select id from assessment.moderation_queue where project_id = :'p2'), 55);

select tests.login(:'pl');
select ok(assessment.check_tolerance(:'run') >= 1,
  'E-AC: a section outside tolerance is queued for a whole re-mark (D106)');
select ok(exists (select 1 from assessment.moderation_queue
                   where level_run_id = :'run' and reason = 'tolerance'),
  'E-AC: the unsampled project joins the section re-mark (D106)');

select throws_ok(format('select assessment.sign_off_moderation(%L)', :'run'),
  '23514', null, 'E-AC: sign-off waits until moderation finishes (D106)');

select ok(assessment.demand_sheet(:'run') >= 3,
  'E-AC: the demand sheet divides the sample by the moderator capacity (D106)');
select ok(exists (select 1 from ops.tasks where source = 'moderation_demand' and owner_role = 'ProgrammeLead'),
  'E-AC: a moderator shortfall is reported to the Programme Lead (D106)');

select throws_ok(format('select assessment.assign_moderator(%L, %L, current_date + 30)', :'run', :'ins1'),
  '42501', null, 'E-AC: nobody who taught the work moderates it (D106)');
select lives_ok(format('select assessment.assign_moderator(%L, %L, current_date + 30)', :'run', :'mod'),
  'E-AC: the Programme Lead assigns an independent moderator (D106)');

select * from finish();
rollback;
