-- C acceptance: direct entry in April only, Beginner as advanced standing, and what a consolidation move does.
begin;

select plan(16);

select tests.mk_staff('c2-ad@example.com', 'AcademicDirector') as ad,
       tests.mk_staff('c2-reg@example.com', 'Registrar') as reg,
       tests.mk_staff('c2-ao@example.com', 'AdmissionOfficer') as ao,
       tests.mk_staff('c2-cql@example.com', 'CurriculumQualityLead') as cql,
       tests.mk_profile('c2-student@example.com', 'student', 'active') as student
\gset

select tests.mk_staff('c2-pl@example.com', 'ProgrammeLead', 'ProgrammeFamily',
                      (select org_unit_id from catalogue.programme_families where code = 'CLS-03')) as pl
\gset
select tests.mk_staff('c2-pl-other@example.com', 'ProgrammeLead', 'ProgrammeFamily',
                      (select org_unit_id from catalogue.programme_families where code = 'CLS-04')) as pl_other
\gset

insert into core.student_security (user_id, second_factor_enrolled_at, factor_type)
values (:'student', now(), 'totp');

select p.id as p03 from catalogue.programmes p
  join catalogue.programme_families f on f.id = p.family_id where f.code = 'CLS-03' \gset
select p.id as p04 from catalogue.programmes p
  join catalogue.programme_families f on f.id = p.family_id where f.code = 'CLS-04' \gset
select id as f03, org_unit_id as f03_unit from catalogue.programme_families where code = 'CLS-03' \gset

-- The Intermediate level of CLS-03 needs published content before a direct-entry run can exist.
select tests.mk_content(:'cql', :'p03', 'intermediate', 'C3I');

-- The April window, and an open window whatever the calendar says today.
select tests.logout();
update core.settings set value = '60' where key = 'admissions.application_open_weeks';

select make_date(extract(year from current_date)::int, 4, 1) as apr \gset
select (case when :'apr'::date > current_date then :'apr'::date
             else make_date(extract(year from current_date)::int + 1, 4, 1) end) as apr_base \gset
select (:'apr_base'::date + ((8 - extract(isodow from :'apr_base'::date)::int) % 7)) as april_monday \gset

select tests.mk_run(:'ad', :'reg', :'p03', tests.monday_after(70), 'beginner') as beginner_run \gset
select tests.mk_run(:'ad', :'reg', :'p03', :'april_monday', 'intermediate', 'direct_entry') as april_run \gset

-- A July Monday, for the "April only" rule.
select make_date(extract(year from current_date)::int, 7, 1) as jul \gset
select (:'jul'::date + ((8 - extract(isodow from :'jul'::date)::int) % 7)) as july_monday \gset

select tests.login(:'student');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'student', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select admissions.create_person('Direct Entrant', (current_date - interval '26 years')::date, 'NG', :'student') as person \gset

-- April, Intermediate, with evidence ------------------------------------------------
select admissions.start_application(:'p03', :'april_run', 'direct_entry', :'person') as app \gset
select admissions.add_document(:'app', 'direct_entry_evidence', 'evidence-1') as doc \gset
select admissions.submit_application(:'app');

select tests.login(:'ao');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'ao', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select admissions.record_verification(:'doc', 'manual_ok', null);

select throws_ok(
  format('select admissions.decide_application(%L, %L)', :'app', 'admitted'),
  '23514', null,
  'C-AC-08: the Admission Officer never admits a direct entrant alone (D10)');

select tests.login(:'pl_other');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'pl_other', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select throws_ok(
  format('select admissions.sign_off_direct_entry(%L, %L)', :'app', 'approved'),
  '42501', null,
  'C-AC-08: a Programme Lead of another family cannot sign off (D10)');

select tests.login(:'pl');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'pl', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select lives_ok(
  format('select admissions.sign_off_direct_entry(%L, %L, %L)', :'app', 'approved', 'BSc plus industry work'),
  'C-AC-08: the Programme Lead of the family signs off the evidence');

select tests.login(:'ao');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'ao', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select is(admissions.decide_application(:'app', 'admitted', 'signed off'),
  'admitted'::admissions.application_status,
  'C-AC-08: with the sign-off recorded the direct entrant is admitted');

select admissions.send_offer(:'app') as offer \gset
select tests.login(:'student');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'student', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select admissions.accept_offer(:'offer');

select tests.login(:'ao');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'ao', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select throws_ok(
  format('select admissions.record_installment_paid(%L, %L, %L)', :'app', 'beginner', 'PAY-B'),
  '23514', null,
  'C-AC-08: a direct entrant does not pay the Beginner line (D46)');

select lives_ok(
  format('select admissions.record_installment_paid(%L, %L, %L)', :'app', 'intermediate', 'PAY-I'),
  'C-AC-08: the Intermediate installment is paid');

select admissions.finalise_admission(:'app') as enrolment \gset

select tests.login(:'reg');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'reg', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select is((select result from catalogue.student_level_progress
           where student_id = :'student' and level = 'beginner'), 'exempt'::catalogue.progress_result,
  'D46: the admitted direct entrant carries Beginner as exempt advanced standing');
select is((select seat_class from catalogue.seats
           where level_run_id = :'april_run' and student_id = :'student'), 'direct_entry'::catalogue.seat_class,
  'C-AC-08: the direct entrant holds a direct-entry seat, after every progressor and repeater (D94)');

-- A July direct entry is refused, and so is a Beginner one ---------------------------
select tests.login(:'reg');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'reg', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select throws_ok(
  format('select admissions.open_direct_entry(%L, %L)', :'f03', :'july_monday'),
  '23514', null,
  'C-AC-08: direct entry outside April is refused (D10, D48)');

select tests.login(:'student');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'student', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select admissions.start_application(:'p03', :'beginner_run', 'direct_entry', :'person') as beginner_app \gset
select admissions.add_document(:'beginner_app', 'direct_entry_evidence', 'evidence-3');
select throws_ok(
  format('select admissions.submit_application(%L)', :'beginner_app'),
  '23514', null,
  'C-AC-08: direct entry is Intermediate only (D10)');

-- No January Beginner cohort, so the April Intermediate run is opened on its own ------
select tests.login(:'ad');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'ad', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select catalogue.create_intake(extract(year from :'april_monday'::date)::int, 'direct_entry',
                               (:'april_monday'::date + 7)) as stand_alone_intake \gset

select tests.login(:'reg');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'reg', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select admissions.open_direct_entry(:'f03', (:'april_monday'::date + 7)) as stand_alone \gset
select is((select r.kind from catalogue.level_runs r where r.id = :'stand_alone'), 'direct_entry'::catalogue.run_kind,
  'C-AC-09: a stand-alone April run is a direct-entry run, with no January Beginner cohort (D10)');

-- A consolidation move: the Student ID stays, the admission number follows the family --
select tests.mk_content(:'cql', :'p04', 'intermediate', 'C4I');
select tests.mk_run(:'ad', :'reg', :'p04', (:'april_monday'::date + 14), 'intermediate', 'direct_entry') as receiving_run \gset

select tests.logout();
insert into catalogue.move_offers (student_id, source_run_id, receiving_run_id, reason, relationship_note, due_on, answer, answered_at)
values (:'student', :'april_run', :'receiving_run', 'consolidation', 'same map family', current_date + 3, 'accept', now())
returning id as move \gset

select tests.login(:'reg');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'reg', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select admissions.apply_consolidation_move(:'move') as moved \gset
select matches((select admission_number from admissions.enrolments where id = :'moved'),
  '^ACA/[0-9]{4}/CLS-04/[0-9]{4}$',
  'C-AC-10: the moved student''s number carries the receiving family''s code');
select is((select superseded_by from admissions.enrolments where id = :'enrolment'), :'moved'::uuid,
  'C-AC-10: the old admission number is marked superseded, never deleted');
select is((select person_id from admissions.enrolments where id = :'moved'),
          (select person_id from admissions.enrolments where id = :'enrolment'),
  'C-AC-10: the lifetime Student ID survives the move (D50)');
select is((select seat_class from catalogue.seats
           where level_run_id = :'receiving_run' and student_id = :'student'), 'consolidated'::catalogue.seat_class,
  'C-AC-10: the student sits after progressors, repeaters and direct entrants (D94)');
select throws_ok(
  format('select admissions.apply_consolidation_move(%L)', :'move'),
  '23514', null,
  'C-AC-10: the same move is never applied twice');

select * from finish();
rollback;
