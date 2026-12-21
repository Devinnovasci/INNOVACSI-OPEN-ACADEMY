-- E acceptance: the bank, the blueprint, the encrypted instance and the proctoring gate (D7, D72, D105).
begin;

select plan(25);

select tests.mk_staff('e-ad@example.com', 'AcademicDirector') as ad,
       tests.mk_staff('e-reg@example.com', 'Registrar') as reg,
       tests.mk_staff('e-eo@example.com', 'ExaminationOfficer') as eo,
       tests.mk_staff('e-cql@example.com', 'CurriculumQualityLead') as cql,
       tests.mk_instructor('e-ins@example.com') as ins
\gset

select p.id as programme from catalogue.programmes p
  join catalogue.programme_families f on f.id = p.family_id where f.code = 'CLS-03' \gset

select tests.mk_run(:'ad', :'reg', :'programme', tests.monday_after(70)) as run \gset
select tests.mk_course('E-AC-01') as course \gset
select tests.mk_course('E-AC-02') as thin \gset
select tests.mk_student('e-s1@example.com', :'run') as s1 \gset
select tests.mk_student('e-s0@example.com', :'run', false) as s0 \gset
select tests.mk_student('e-s2@example.com', :'run') as s2 \gset

-- The bank: 9 active items, three times the draw of 3 (D105).
select tests.mk_item(:'course', 't1', 9, :'ins');
select tests.mk_item(:'thin', 't1', 3, :'ins');

select tests.login(:'ins');
select assessment.add_item(:'course', 'What is a p-value?',
  '[{"key":"A","text":"A probability"},{"key":"B","text":"A mean"}]', 'A', 'easy', 't2') as item \gset

select is((select status from assessment.question_items where id = :'item'), 'draft',
  'E-AC: an Instructor writes a question and it starts as a draft (D56)');

select throws_ok(
  format('select assessment.review_item(%L, %L)', :'item', 'reviewed'),
  '42501', null,
  'E-AC: an Instructor cannot review a question (D56)');

select tests.login(:'cql');
select lives_ok(format('select assessment.review_item(%L, %L)', :'item', 'reviewed'),
  'E-AC: the Curriculum and Quality Lead reviews the question (D56)');

select tests.login(:'eo');
select lives_ok(format('select assessment.activate_item(%L)', :'item'),
  'E-AC: the Examination Officer puts a reviewed question into the bank (D56)');
select is((select status from assessment.question_items where id = :'item'), 'active',
  'E-AC: the reviewed item is now active');

select lives_ok(
  format('select assessment.set_blueprint(%L, %L, %L, 3)', :'course', 'final_exam', '{"topics":{"t1":3}}'),
  'E-AC: the Examination Officer sets a blueprint (D56)');

select ok(assessment.bank_depth(:'course', 3) >= 3,
  'E-AC: the bank holds at least three times the draw (D105)');

select throws_ok(
  format('select assessment.schedule(%L, %L, %L, now(), now() + interval ''2 hours'', 60)',
         :'run', :'thin', 'final_exam'),
  '23514', null,
  'E-AC: an assessment is not published unless its bank holds the required depth (D105)');

select assessment.schedule(:'run', :'course', 'final_exam', now(), now() + interval '2 hours', 60) as exam \gset
select ok(:'exam' is not null, 'E-AC: the assessment is scheduled once the bank is deep enough');

-- A: no proctored assessment starts without the second factor.
select tests.login(:'s0', 'aal1');
select throws_ok(format('select assessment.start_instance(%L)', :'exam'),
  '42501', null, 'E-AC: no proctored assessment starts without the second factor (CF4)');

-- D71: capture needs consent, and declining carries no penalty.
select tests.login(:'s1');
select throws_ok(format('select assessment.start_instance(%L)', :'exam'),
  '23514', null, 'E-AC: no face check or recording starts before consent (D71)');

select lives_ok(format('select assessment.record_capture_consent(%L, true)', :'exam'),
  'E-AC: the student records consent');
select assessment.start_instance(:'exam') as i1 \gset

select ok((select ciphertext is not null from assessment.exam_instances where id = :'i1'),
  'E-AC: the exam instance is stored encrypted (D72)');
select ok((select position('question_ids' in encode(ciphertext, 'escape')) = 0
             from assessment.exam_instances where id = :'i1'),
  'E-AC: the stored instance carries no readable question text (D72)');

select tests.login(:'s2');
select assessment.record_capture_consent(:'exam', true);
select assessment.start_instance(:'exam') as i2 \gset

select isnt((select question_ids from assessment.exam_instances where id = :'i1'),
            (select question_ids from assessment.exam_instances where id = :'i2'),
  'E-AC: two students sitting the same test get different questions (D72)');

select isnt((select option_order from assessment.exam_instances where id = :'i1'),
            (select option_order from assessment.exam_instances where id = :'i2'),
  'E-AC: option order is shuffled per student (D7)');

select throws_ok(format('select assessment.start_instance(%L)', :'exam'),
  '23505', null, 'E-AC: a second active session during an exam is refused');

select throws_ok(format('select assessment.read_instance(%L)', :'i1'),
  '42501', null, 'E-AC: a student cannot read an exam instance (D72)');

select tests.login(:'eo');
select is((select jsonb_array_length(assessment.read_instance(:'i1') -> 'question_ids')), 3,
  'E-AC: the Examination Officer reads the instance through the audited function (D72)');
select is((select count(*) from assessment.instance_access_log where instance_id = :'i1'), 1::bigint,
  'E-AC: every read of an instance is access-logged (S11)');

select tests.login(:'s1');
select ok(assessment.resume_instance(:'i1') >= 0,
  'E-AC: a dropped connection resumes with no penalty (D7)');
select is((select events -> -1 ->> 'penalty' from assessment.exam_instances where id = :'i1'), '0',
  'E-AC: the resume event records no penalty');

select assessment.save_answers(:'i1', jsonb_build_object((select question_ids[1]::text from assessment.exam_instances where id = :'i1'), 'A'));
select lives_ok(format('select assessment.submit_instance(%L)', :'i1'),
  'E-AC: the student submits the instance');
select is((select status from assessment.exam_instances where id = :'i1'), 'submitted',
  'E-AC: the instance records its submission');

select is(assessment.system_check(:'exam', false, '{"camera": false}'::jsonb), 'alternative',
  'E-AC: a failed setup is offered the human-proctored alternative (CF9)');

select * from finish();
rollback;
