-- E acceptance: the accommodations register, human-proctored sittings, integrity cases and evaluations (CF24, D79, D55).
begin;

select plan(27);

select tests.mk_staff('e4-ad@example.com', 'AcademicDirector') as ad,
       tests.mk_staff('e4-reg@example.com', 'Registrar') as reg,
       tests.mk_staff('e4-eo@example.com', 'ExaminationOfficer') as eo,
       tests.mk_staff('e4-pl@example.com', 'ProgrammeLead', 'Domain',
                      (select id from core.org_units where unit_type = 'Domain' and code = 'CLS')) as pl,
       tests.mk_staff('e4-pl2@example.com', 'ProgrammeLead', 'Domain',
                      (select id from core.org_units where unit_type = 'Domain' and code = 'CLS')) as pl2,
       tests.mk_staff('e4-cql@example.com', 'CurriculumQualityLead') as cql,
       tests.mk_staff('e4-sup@example.com', 'Support') as support,
       tests.mk_staff('e4-dpo@example.com', 'DataProtectionOfficer') as dpo,
       tests.mk_staff('e4-inv@example.com', 'Invigilator', 'Cohort',
                      (select id from core.org_units where unit_type = 'Cohort' and code = 'CLS-01-2027-01'),
                      current_date + 120) as inv,
       tests.mk_instructor('e4-ins@example.com') as ins
\gset

select p.id as programme from catalogue.programmes p
  join catalogue.programme_families f on f.id = p.family_id where f.code = 'CLS-06' \gset

select tests.mk_run(:'ad', :'reg', :'programme', tests.monday_after(70)) as run \gset
select tests.mk_course('E-SI-01') as course \gset
select tests.mk_item(:'course', 't1', 9, :'ins');

select tests.mk_student('e4-s1@example.com', :'run') as s1 \gset
select tests.mk_student('e4-s2@example.com', :'run') as s2 \gset
select id as section from catalogue.sections where level_run_id = :'run' order by label limit 1 \gset
select tests.mk_delivery(:'run', :'course', :'ins', :'pl2', :'section');

-- The accommodations register (CF24).
select tests.login(:'support');
select assessment.request_accommodation(:'s1', 'extra_time', 'support-note-1') as acc \gset
select ok(:'acc' is not null, 'E-AC: Support takes the accommodation request (CF24)');

select tests.login(:'ins');
select throws_ok(format('select assessment.decide_accommodation(%L, true, %L)', :'acc', '25% extra time'),
  '42501', null, 'E-AC: only the Examination Officer decides an accommodation (CF24)');
select is((select count(*) from assessment.accommodations), 0::bigint,
  'E-AC: the accommodations register is not readable by an Instructor (CF24)');

select tests.login(:'eo');
select lives_ok(format('select assessment.decide_accommodation(%L, true, %L, current_date + 90)',
                       :'acc', '25% extra time'),
  'E-AC: the Examination Officer records the decision and a review date (CF24)');
select is((select status from assessment.accommodations where id = :'acc'), 'granted',
  'E-AC: the accommodation is granted in the register (CF24)');

select tests.login(:'s1');
select is((select count(*) from assessment.accommodations where student_id = :'s1'), 1::bigint,
  'E-AC: the student reads their own accommodation (CF24)');

select tests.login(:'dpo');
select is((select count(*) from assessment.accommodations), 1::bigint,
  'E-AC: the Data Protection Officer reads the register inside a rights case (CF24)');

-- The human-proctored sitting (CF24).
select tests.login(:'eo');
select assessment.set_blueprint(:'course', 'final_exam', '{"topics":{"t1":3}}', 3);
select assessment.schedule(:'run', :'course', 'final_exam', now(), now() + interval '2 hours', 60) as exam \gset
select assessment.schedule_sitting(:'exam', now() + interval '1 hour', 'Room 1') as sitting \gset
select ok(:'sitting' is not null, 'E-AC: the Examination Officer schedules a human-proctored slot (CF24)');

select throws_ok(format('select assessment.start_sitting(%L)', :'sitting'),
  '23514', null, 'E-AC: a human-proctored sitting cannot start without an Invigilator (CF24)');

select assessment.schedule_sitting(:'exam', now() + interval '2 hours', 'Room 2', :'inv', 1) as small \gset
select lives_ok(format('select assessment.roster_student(%L, %L)', :'small', :'s1'),
  'E-AC: the Examination Officer rosters a student into a room (CF24)');
select throws_ok(format('select assessment.roster_student(%L, %L)', :'small', :'s2'),
  '23514', null, 'E-AC: a room holds up to 8 students, from data (CF24)');

select tests.login(:'inv');
select is((select count(*) from assessment.sittings), 1::bigint,
  'E-AC: an Invigilator sees only its own sitting (CF24)');
select lives_ok(format('select assessment.record_sitting_event(%L, %L, %L, %L)',
                       :'small', :'s1', 'identity_checked', 'Passport matched'),
  'E-AC: the Invigilator logs the identity check in its own room (CF24)');
select throws_ok(format('select assessment.record_sitting_event(%L, %L, %L, %L)',
                        :'small', :'s2', 'incident', 'Unknown student'),
  '23514', null, 'E-AC: the Invigilator acts only on its roster (CF24)');

select tests.login(:'ins');
select is((select count(*) from assessment.sittings), 0::bigint,
  'E-AC: an Instructor sees no sitting roster (CF24)');

-- The integrity workflow (D62, D79).
select tests.login(:'eo');
select assessment.open_case('plagiarism', :'s1', 'Similarity report at 62%', :'run') as case \gset
select ok(:'case' is not null, 'E-AC: a flagged violation opens a case, never a sanction (D62)');
select lives_ok(format('select assessment.add_evidence(%L, %L, %L, %L)',
                       :'case', 'similarity', 'report-1', 'hash-1'),
  'E-AC: the Examination Officer compiles the evidence file (D79)');
select lives_ok(format('select assessment.hold_oral_check(%L, 10, %L)', :'case', 'Version history compared'),
  'E-AC: an oral check of about 10 minutes is held where a concern remains (CF5)');

select tests.login(:'pl');
select lives_ok(format('select assessment.academic_opinion(%L, %L)', :'case', 'The final bundle diverges'),
  'E-AC: a Programme Lead who did not moderate the work gives the academic opinion (D79)');

select tests.login(:'ad');
select throws_ok(format('select assessment.convene_panel(%L, array[%L, %L]::uuid[])', :'case', :'ins', :'cql'),
  '23514', null, 'E-AC: a person who taught the work cannot sit on its panel (D79)');
select ok(assessment.convene_panel(:'case', array[:'pl', :'cql']::uuid[]) is not null,
  'E-AC: the Academic Director convenes the panel with the chair plus two members (D79)');

select tests.login(:'pl');
select throws_ok(format('select assessment.decide_case(%L, %L)', :'case', 'upheld'),
  '42501', null, 'E-AC: only the Academic Director chairs the panel decision (D79)');

select tests.login(:'ad');
select lives_ok(format('select assessment.decide_case(%L, %L, %L)', :'case', 'upheld', 'Written warning'),
  'E-AC: the panel decides and every decision is logged (D79)');
select is((select status from assessment.cases where id = :'case'), 'decided',
  'E-AC: the case records its decision (D79)');

-- Evaluations (D55).
select tests.login(:'s1');
select lives_ok(format('select assessment.submit_evaluation(%L, %L, %L, %L)',
                       :'run', :'course', :'ins', '{"overall": 5}'),
  'E-AC: a student completes the anonymous evaluation (D55)');
select tests.login(:'s2');
select assessment.submit_evaluation(:'run', :'course', :'ins', '{"overall": 4}');

select tests.login(:'cql');
select is(assessment.publish_evaluations(:'run'), 1,
  'E-AC: the averages are published to D for the load limits (D55)');
select tests.login(:'ins');
select is(assessment.instructor_rating(:'ins'), 4.50::numeric,
  'E-AC: an Instructor sees only the aggregated result of their own courses (D55)');

select * from finish();
rollback;
