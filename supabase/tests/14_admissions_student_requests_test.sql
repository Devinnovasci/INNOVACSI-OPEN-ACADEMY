-- C acceptance: change of family, leave and return, readmission, appeals and proof of enrolment (CF2, D29, CF16).
begin;

select plan(21);

select tests.mk_staff('c4-ad@example.com', 'AcademicDirector') as ad,
       tests.mk_staff('c4-reg@example.com', 'Registrar') as reg,
       tests.mk_staff('c4-ao@example.com', 'AdmissionOfficer') as ao,
       tests.mk_profile('c4-student@example.com', 'student', 'active') as student,
       tests.mk_profile('c4-left@example.com', 'student', 'active') as left_student,
       tests.mk_profile('c4-late@example.com', 'student', 'active') as late_student
\gset

select tests.mk_staff('c4-pl03@example.com', 'ProgrammeLead', 'ProgrammeFamily',
                      (select org_unit_id from catalogue.programme_families where code = 'CLS-03')) as pl03
\gset
select tests.mk_staff('c4-pl04@example.com', 'ProgrammeLead', 'ProgrammeFamily',
                      (select org_unit_id from catalogue.programme_families where code = 'CLS-04')) as pl04
\gset

insert into core.student_security (user_id, second_factor_enrolled_at, factor_type)
values (:'student', now(), 'totp'), (:'left_student', now(), 'totp'), (:'late_student', now(), 'totp');

select p.id as p03 from catalogue.programmes p
  join catalogue.programme_families f on f.id = p.family_id where f.code = 'CLS-03' \gset
select p.id as p04 from catalogue.programmes p
  join catalogue.programme_families f on f.id = p.family_id where f.code = 'CLS-04' \gset

-- Runs: one current, one for leave, one next for the return.
select tests.mk_run(:'ad', :'reg', :'p03', tests.monday_after(70)) as run \gset
select tests.mk_run(:'ad', :'reg', :'p03', tests.monday_after(-21)) as early_run \gset
select tests.mk_run(:'ad', :'reg', :'p03', tests.monday_after(-70)) as late_run \gset
select tests.mk_run(:'ad', :'reg', :'p03', tests.monday_after(140)) as next_run \gset
select tests.mk_run(:'ad', :'reg', :'p04', tests.monday_after(77)) as p04_run \gset

-- The student's application and enrolment ------------------------------------------
select tests.login(:'student');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'student', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select admissions.create_person('Moving Student', (current_date - interval '25 years')::date, 'NG', :'student') as person \gset
select admissions.start_application(:'p03', :'run', 'standard', :'person') as app \gset
select admissions.add_document(:'app', 'government_id', 'gov-move') as doc \gset
select admissions.submit_application(:'app');

select tests.login(:'ao');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'ao', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select admissions.record_verification(:'doc', 'manual_ok', null);
select admissions.decide_application(:'app', 'admitted', null);
select admissions.send_offer(:'app') as offer \gset

select tests.login(:'student');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'student', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select admissions.accept_offer(:'offer');

select tests.login(:'ao');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'ao', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select admissions.record_installment_paid(:'app', 'beginner', 'PAY-MOVE', 50000);
select admissions.finalise_admission(:'app') as enrolment \gset

-- Change of family before the start: once, free, through the Admission Officer ------
select tests.login(:'student');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'student', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select admissions.request_family_change(:'student', :'app', :'p04', 'before_start', 'CLS-04 suits me') as change \gset

select tests.login(:'ao');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'ao', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select lives_ok(
  format('select admissions.decide_family_change(%L, true)', :'change'),
  'C-AC-18: the Admission Officer applies a change before the start at no cost (CF2)');
select is((select programme_id from admissions.applications where id = :'app'), :'p04'::uuid,
  'C-AC-18: the application now belongs to the receiving family');

select tests.login(:'student');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'student', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select throws_ok(
  format('select admissions.request_family_change(%L, %L, %L, %L)', :'student', :'app', :'p03', 'before_start'),
  '23514', null,
  'C-AC-18: a student changes family once before the start, and not twice (CF2)');

-- A change after the start needs the receiving Programme Lead in writing -------------
select admissions.request_family_change(:'student', :'app', :'p03', 'after_start', 'moving back') as later_change \gset

select tests.login(:'ao');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'ao', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select throws_ok(
  format('select admissions.decide_family_change(%L, true)', :'later_change'),
  '23514', null,
  'C-AC-19: a change after the start is refused until the receiving Lead confirms equivalence (CF2)');

select tests.login(:'pl03');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'pl03', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select lives_ok(
  format('select admissions.confirm_equivalence(%L, %L)', :'later_change', 'Beginner outcomes are equivalent'),
  'C-AC-19: the receiving Programme Lead confirms equivalence in writing');

select tests.login(:'ao');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'ao', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select lives_ok(
  format('select admissions.decide_family_change(%L, true)', :'later_change'),
  'C-AC-19: with the confirmation the change is applied');
select is((select programme_id from admissions.applications where id = :'app'), :'p03'::uuid,
  'C-AC-19: the student is back in the original family with its levels credited');

-- Leave before week 8 voids the attempt; later leave does not (CF2) ------------------
select tests.logout();
select catalogue.enrol_student(:'left_student', :'early_run', null, 'standard') as early_progress \gset
select catalogue.enrol_student(:'late_student', :'late_run', null, 'standard') as late_progress \gset

select tests.login(:'left_student');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'left_student', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select admissions.create_person('Leaving Student', (current_date - interval '28 years')::date, 'NG', :'left_student') as left_person \gset
select admissions.request_leave(:'left_student', :'early_run', 'medical', 'letter-1') as early_leave \gset

select tests.login(:'reg');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'reg', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select admissions.decide_leave(:'early_leave', true, 'approved with evidence');
select is((select voided_attempt from admissions.leave_records where id = :'early_leave'), true,
  'C-AC-20: leave before week 8 voids the attempt (CF2)');
select is((select count(*) from catalogue.student_level_progress where id = :'early_progress'), 0::bigint,
  'C-AC-20: a voided attempt is not an attempt and not a failure');

select tests.login(:'late_student');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'late_student', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select admissions.create_person('Late Leaver', (current_date - interval '31 years')::date, 'NG', :'late_student') as late_person \gset
select admissions.request_leave(:'late_student', :'late_run', 'medical', 'letter-2') as late_leave \gset

select tests.login(:'reg');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'reg', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select admissions.decide_leave(:'late_leave', true, 'approved with evidence');
select is((select voided_attempt from admissions.leave_records where id = :'late_leave'), false,
  'C-AC-20: leave after week 8 goes through the interruption process instead of voiding (CF1)');

select admissions.request_leave(:'late_student', :'next_run', 'medical', 'letter-3') as second_leave \gset
select admissions.decide_leave(:'second_leave', true, 'second run of leave');
select throws_ok(
  format('select admissions.request_leave(%L, %L, %L, %L)', :'late_student', :'next_run', 'medical', 'letter-4'),
  '23514', null,
  'C-AC-21: leave is limited to two consecutive runs (CF2)');

select lives_ok(
  format('select admissions.return_from_leave(%L, %L)', :'early_leave', :'next_run'),
  'C-AC-21: an approved leave returns the student to the next run');
select is((select status from admissions.leave_records where id = :'early_leave'), 'returned'::admissions.leave_status,
  'C-AC-21: the leave record shows the return');

-- Readmission credits only levels passed in the last 24 months (CF2, D46) ------------
select tests.logout();
update catalogue.student_level_progress
   set result = 'passed', status = 'completed', updated_at = now() - interval '2 months'
 where student_id = :'student' and level = 'beginner';
insert into catalogue.student_level_progress
  (student_id, programme_id, level, attempt_number, result, status, access, entry_route, updated_at)
values (:'student', :'p03', 'intermediate', 1, 'passed', 'completed', 'restricted', 'standard',
        now() - interval '30 months');

select tests.login(:'ao');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'ao', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select admissions.apply_readmission(:'person', :'p03', :'enrolment') as readmission \gset
select is((select credited_levels from admissions.readmissions where id = :'readmission'),
  array['beginner']::catalogue.level_code[],
  'C-AC-22: only levels passed in the last 24 months are credited on readmission');

-- An expelled person is not readmitted without the Appeals Panel and the Director ---
select tests.logout();
insert into core.panels (panel_type, case_ref, chair, status, outcome, decided_at)
values ('malpractice_conduct', 'CASE-EXP-1', :'ad', 'decided', 'expelled', now())
returning id as panel \gset
insert into core.panel_members (panel_id, user_id, role_in_panel)
values (:'panel', :'student', 'member');

select tests.login(:'ao');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'ao', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select throws_ok(
  format('select admissions.apply_readmission(%L, %L)', :'person', :'p03'),
  '42501', null,
  'C-AC-22: an expelled person is not readmitted on the Admission Officer''s word (CF2)');

select tests.login(:'ad');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'ad', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select lives_ok(
  format('select admissions.apply_readmission(%L, %L, null, true, %L)', :'person', :'p03', 'appeal allowed'),
  'C-AC-22: the Academic Director readmits only with the Appeals Panel recommendation');

-- Appeals and proof of enrolment (D29, CF16) ----------------------------------------
select tests.login(:'student');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'student', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select admissions.open_appeal(:'app', 'documents were judged unfairly') as appeal \gset
select is((select panel_id from admissions.appeals where id = :'appeal') is not null, true,
  'C-AC-23: an appeal goes to the Appeals Panel, not to the officer who decided');

select tests.login(:'ad');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'ad', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select lives_ok(
  format('select admissions.decide_appeal(%L, %L)', :'appeal', 'upheld'),
  'C-AC-23: the Appeals Panel chair decides the appeal');

select tests.login(:'student');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'student', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select admissions.request_proof(:'student') as proof1 \gset
select admissions.request_proof(:'student');
select admissions.request_proof(:'student');
select throws_ok(
  format('select admissions.request_proof(%L)', :'student'),
  '23514', null,
  'C-AC-24: proof of enrolment is capped at three a month (CF16)');

select tests.login(:'reg');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'reg', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select lives_ok(
  format('select admissions.issue_proof(%L, %L)', :'proof1', 'ISOA/POE/1'),
  'C-AC-24: the Registrar issues the proof, and an unpaid balance never blocks it (CF16)');
select is((select status from admissions.proof_requests where id = :'proof1'), 'issued'::admissions.proof_status,
  'C-AC-24: the request is marked issued with its reference');

select * from finish();
rollback;
