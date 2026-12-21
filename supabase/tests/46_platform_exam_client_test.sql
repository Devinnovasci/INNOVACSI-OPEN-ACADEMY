-- J acceptance: the exam client is minimal and safe (J §7, CF10). It never receives an answer
-- key, never sees another student's instance, and a submitted instance takes no further answer.
begin;

select plan(9);

select tests.mk_staff('j-ad@example.com', 'AcademicDirector') as ad,
       tests.mk_staff('j-reg@example.com', 'Registrar') as reg,
       tests.mk_staff('j-eo@example.com', 'ExaminationOfficer') as eo,
       tests.mk_staff('j-cql@example.com', 'CurriculumQualityLead') as cql,
       tests.mk_instructor('j-ins@example.com') as ins
\gset

select p.id as programme from catalogue.programmes p
  join catalogue.programme_families f on f.id = p.family_id where f.code = 'CLS-03' \gset

select tests.mk_run(:'ad', :'reg', :'programme', tests.monday_after(80)) as run \gset
select tests.mk_course('J-EX-01') as course \gset
select tests.mk_student('j-s1@example.com', :'run') as s1 \gset
select tests.mk_student('j-s2@example.com', :'run') as s2 \gset

select tests.mk_item(:'course', 't1', 9, :'ins');

select tests.login(:'ins');
select assessment.add_item(:'course', 'Which number is prime?',
  '[{"key":"A","text":"4"},{"key":"B","text":"7"}]', 'B', 'easy', 't2') as item \gset
select tests.login(:'cql');
select assessment.review_item(:'item', 'reviewed');
select tests.login(:'eo');
select assessment.activate_item(:'item');
select assessment.set_blueprint(:'course', 'final_exam', '{"topics":{"t1":3}}', 3);
select assessment.schedule(:'run', :'course', 'final_exam', now(), now() + interval '2 hours', 60) as exam \gset

select tests.login(:'s1');
select assessment.record_capture_consent(:'exam', true);
select assessment.start_instance(:'exam') as i1 \gset

select ok((assessment.instance_paper(:'i1') ? 'questions'),
  'J-EX: a student reads their own paper');

select ok(not exists (
         select 1 from jsonb_array_elements(assessment.instance_paper(:'i1')->'questions') q
          where q ? 'item_key'),
  'J-EX: the paper carries no answer key (J §7)');

select lives_ok(format('select assessment.save_my_answers(%L, %L)', :'i1', '{"q1":"B"}'),
  'J-EX: a student saves an answer');
select is((select answers from assessment.exam_instances where id = :'i1'), '{"q1":"B"}'::jsonb,
  'J-EX: the saved answer is stored on the instance');

select tests.login(:'s2');
select throws_ok(format('select assessment.instance_paper(%L)', :'i1'),
  '42501', null, 'J-EX: another student cannot read the paper (J §7)');
select throws_ok(format('select assessment.save_my_answers(%L, %L)', :'i1', '{"q1":"A"}'),
  '42501', null, 'J-EX: another student cannot write an answer (J §7)');

select tests.login(:'s1');
select lives_ok(format('select assessment.submit_my_instance(%L)', :'i1'),
  'J-EX: a student submits the instance');
select is((select status from assessment.exam_instances where id = :'i1'), 'submitted',
  'J-EX: the submitted instance is marked submitted');
select throws_ok(format('select assessment.save_my_answers(%L, %L)', :'i1', '{"q1":"A"}'),
  '23514', null, 'J-EX: a submitted instance takes no further answer');

select * from finish();
rollback;
