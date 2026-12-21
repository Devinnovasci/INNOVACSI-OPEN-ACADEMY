-- C acceptance: the application flow, verification, the second factor gate, the admission number and the waitlist.
begin;

select plan(24);

select tests.mk_staff('c-ad@example.com', 'AcademicDirector') as ad,
       tests.mk_staff('c-reg@example.com', 'Registrar') as reg,
       tests.mk_staff('c-ao@example.com', 'AdmissionOfficer') as ao,
       tests.mk_staff('c-cql@example.com', 'CurriculumQualityLead') as cql,
       tests.mk_profile('c-s1@example.com', 'student', 'active') as s1,
       tests.mk_profile('c-s2@example.com', 'student', 'active') as s2,
       tests.mk_profile('c-s3@example.com', 'student', 'active') as s3,
       tests.mk_profile('c-s4@example.com', 'student', 'active') as s4
\gset

-- Two of the four have an enrolled factor; the other two do not (D103).
insert into core.student_security (user_id, second_factor_enrolled_at, factor_type)
values (:'s1', now(), 'totp'), (:'s2', now(), 'totp'), (:'s3', now(), 'totp');

select p.id as programme from catalogue.programmes p
  join catalogue.programme_families f on f.id = p.family_id where f.code = 'CLS-02' \gset

select tests.mk_run(:'ad', :'reg', :'programme', tests.monday_after(70)) as run \gset
select tests.mk_run(:'ad', :'reg', :'programme', tests.monday_after(140)) as later_run \gset

-- The window is data: the run's own dates follow from the start and the settings.
select is((select closes_on from admissions.run_window(:'run')),
          (select starts_on - 7 from catalogue.level_runs where id = :'run'),
          'C-AC-07: admission closes 7 days before the run starts (D48)');
select is((select decision_by from admissions.run_window(:'run')),
          (select starts_on - 21 from catalogue.level_runs where id = :'run'),
          'C-AC-07: the decision date falls 21 days before the start, so a 28-day application is decided in time');

-- A lead, a draft and its documents ------------------------------------------------
select tests.login(:'s1');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'s1', 'role', 'authenticated', 'aal', 'aal2')::text, true);

select admissions.create_lead('c-s1@example.com', null, '{"admissions": true}'::jsonb,
                              'open-day', 'partner-a', 'REF-1', '{"utm_source": "newsletter"}'::jsonb) as lead \gset
select admissions.create_person('Student One', (current_date - interval '22 years')::date, 'NG', :'s1') as person \gset
select admissions.start_application(:'programme', :'run', 'standard', :'person') as app \gset


select throws_ok(
  format('select admissions.submit_application(%L)', :'app'),
  '23514', null,
  'C-AC-06: an application with no documents cannot be submitted (D23)');

select admissions.add_document(:'app', 'government_id', 'gov-1') as doc1 \gset
select admissions.add_document(:'app', 'passport_photo', 'photo-1') as doc2 \gset

select admissions.submit_application(:'app');
select is((select status from admissions.applications where id = :'app'), 'submitted'::admissions.application_status,
  'C-AC-01: a complete draft is submitted and enters the queue');

-- The provider never decides (CF22) ------------------------------------------------
select tests.login(:'ao');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'ao', 'role', 'authenticated', 'aal', 'aal2')::text, true);

select admissions.request_verification(:'doc1') as provider_pass \gset
select is((select provider from admissions.verification_results where id = :'provider_pass'), 'manual_route',
  'C-AC-11: until Launch Gate L8a the adapter records the manual route, not a provider verdict');

select throws_ok(
  format('select admissions.record_verification(%L, %L)', :'doc1', 'provider_ok'),
  '23514', null,
  'C-AC-11: the Admission Officer cannot record a provider verdict as the decision');

select lives_ok(
  format('select admissions.record_verification(%L, %L, %L)', :'doc1', 'manual_ok', 'checked'),
  'C-AC-11: the manual route decides a document');

select throws_ok(
  format('select admissions.decide_application(%L, %L)', :'app', 'admitted'),
  '23514', null,
  'C-AC-11: an application with a pending document cannot be admitted');

select admissions.record_verification(:'doc2', 'manual_ok', 'checked');
select is((select status from admissions.applications where id = :'app'), 'verifying'::admissions.application_status,
  'C-AC-01: verifying is recorded once documents are being checked');

select is(admissions.decide_application(:'app', 'admitted', 'meets the criteria'), 'admitted'::admissions.application_status,
  'C-AC-01: the Admission Officer admits the application');

-- The offer, the acceptance and the two gates ---------------------------------------
select admissions.send_offer(:'app') as offer \gset
select throws_ok(
  format('select admissions.finalise_admission(%L)', :'app'),
  '23514', null,
  'C-AC-01: no admission number before the offer is accepted (D17)');

select tests.login(:'s1');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'s1', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select admissions.accept_offer(:'offer');
select is((select status from admissions.applications where id = :'app'), 'offer_accepted'::admissions.application_status,
  'C-AC-01: the applicant accepts the offer');

select tests.login(:'ao');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'ao', 'role', 'authenticated', 'aal', 'aal2')::text, true);

select throws_ok(
  format('select admissions.finalise_admission(%L)', :'app'),
  '23514', null,
  'C-AC-01: no admission number before the first installment is paid (D17)');

select is((select done from admissions.admission_steps(:'app') where step = 'second_factor'), true,
  'C-AC-02: the flow shows the second factor step before payment (D103)');
select is((select done from admissions.admission_steps(:'app') where step = 'first_installment'), false,
  'C-AC-02: the payment step is not reached until the factor is enrolled');

select admissions.record_installment_paid(:'app', 'beginner', 'PAY-C1', 50000);
select admissions.finalise_admission(:'app') as enrolment \gset
select matches((select admission_number from admissions.enrolments where id = :'enrolment'),
  '^ACA/[0-9]{4}/CLS-02/[0-9]{4}$',
  'C-AC-01: the admission number follows ACA/{year}/{programme code}/{sequence} (D17)');

-- A second student, the same programme: the sequence moves, it is never reused.
select tests.login(:'s2');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'s2', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select admissions.create_person('Student Two', (current_date - interval '30 years')::date, 'NG', :'s2') as person2 \gset
select admissions.start_application(:'programme', :'run', 'standard', :'person2') as app2 \gset
select admissions.add_document(:'app2', 'degree_certificate', 'deg-2') as doc3 \gset
select admissions.submit_application(:'app2');

select tests.login(:'ao');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'ao', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select admissions.record_verification(:'doc3', 'manual_ok', null);
select admissions.decide_application(:'app2', 'admitted', null);
select admissions.send_offer(:'app2') as offer2 \gset

select tests.login(:'s2');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'s2', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select admissions.accept_offer(:'offer2');

select tests.login(:'ao');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'ao', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select admissions.record_installment_paid(:'app2', 'beginner', 'PAY-C2', 50000);
select admissions.finalise_admission(:'app2') as enrolment2 \gset

select isnt((select admission_number from admissions.enrolments where id = :'enrolment2'),
            (select admission_number from admissions.enrolments where id = :'enrolment'),
  'C-AC-01: two admissions never share a number');

-- The second factor gate on payment (D103) -----------------------------------------
select tests.login(:'s4');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'s4', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select admissions.create_person('Student Four', (current_date - interval '19 years')::date, 'NG', :'s4') as person4 \gset
select admissions.start_application(:'programme', :'run', 'standard', :'person4') as app4 \gset
select admissions.add_document(:'app4', 'government_id', 'gov-4') as doc4 \gset
select admissions.submit_application(:'app4');

select tests.login(:'ao');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'ao', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select admissions.record_verification(:'doc4', 'manual_ok', null);
select admissions.decide_application(:'app4', 'admitted', null);
select admissions.send_offer(:'app4') as offer4 \gset

select tests.login(:'s4');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'s4', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select admissions.accept_offer(:'offer4');

select tests.login(:'ao');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'ao', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select throws_ok(
  format('select admissions.record_installment_paid(%L, %L, %L)', :'app4', 'beginner', 'PAY-C4'),
  '42501', null,
  'C-AC-02: a student cannot pay without an enrolled second factor (D103)');

-- The waitlist and its promotion ---------------------------------------------------
-- A run built with a cap of one, so the second admission has nowhere to sit.
select tests.logout();
update core.settings set value = '1' where key = 'catalogue.run_cap';
select tests.mk_run(:'ad', :'reg', :'programme', tests.monday_after(84)) as small_run \gset

select tests.login(:'s1');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'s1', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select admissions.start_application(:'programme', :'small_run', 'standard', :'person') as app_s1 \gset
select admissions.add_document(:'app_s1', 'government_id', 'gov-s1') as doc_s1 \gset
select admissions.submit_application(:'app_s1');

select tests.login(:'ao');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'ao', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select admissions.record_verification(:'doc_s1', 'manual_ok', null);
select is(admissions.decide_application(:'app_s1', 'admitted', null), 'admitted'::admissions.application_status,
  'C-AC-12: the last place in the run goes to the first applicant decided');

select tests.login(:'s3');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'s3', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select admissions.create_person('Student Three', (current_date - interval '27 years')::date, 'NG', :'s3') as person3 \gset
select admissions.start_application(:'programme', :'small_run', 'standard', :'person3') as app3 \gset
select admissions.add_document(:'app3', 'government_id', 'gov-3') as doc5 \gset
select admissions.submit_application(:'app3');

select tests.login(:'ao');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'ao', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select admissions.record_verification(:'doc5', 'manual_ok', null);
select is(admissions.decide_application(:'app3', 'admitted', null), 'waitlisted'::admissions.application_status,
  'C-AC-12: a full run waitlists the applicant instead of refusing them');

select tests.logout();
update core.settings set value = '30' where key = 'catalogue.run_cap';
select tests.login(:'reg');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'reg', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select is(admissions.promote_waitlist(:'small_run'), :'app3'::uuid,
  'C-AC-12: a place that opens goes to the first applicant on the waitlist');
select is((select status from admissions.applications where id = :'app3'), 'admitted'::admissions.application_status,
  'C-AC-12: the promoted applicant is admitted and can be offered a place');

-- Under 18 is refused (D61) ---------------------------------------------------------
select tests.logout();
select tests.mk_profile('c-s5@example.com', 'student', 'active') as s5 \gset
insert into core.student_security (user_id, second_factor_enrolled_at, factor_type)
values (:'s5', now(), 'totp');

select tests.login(:'s5');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'s5', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select admissions.create_person('Young Applicant', (current_date - interval '16 years')::date, 'NG', :'s5') as person5 \gset
select admissions.start_application(:'programme', :'run', 'standard', :'person5') as app5 \gset
select admissions.add_document(:'app5', 'government_id', 'gov-5');
select throws_ok(
  format('select admissions.submit_application(%L)', :'app5'),
  '23514', null,
  'C-AC-06: an applicant under 18 is refused (D61)');

-- A closed window refuses the application -------------------------------------------
select tests.logout();
update core.settings set value = '4' where key = 'admissions.application_open_weeks';
select tests.login(:'s5');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'s5', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select admissions.start_application(:'programme', :'run', 'standard', :'person5') as app6 \gset
select admissions.add_document(:'app6', 'government_id', 'gov-6');
select throws_ok(
  format('select admissions.submit_application(%L)', :'app6'),
  '23514', null,
  'C-AC-07: an application outside the run''s window is refused (D48)');

select * from finish();
rollback;
