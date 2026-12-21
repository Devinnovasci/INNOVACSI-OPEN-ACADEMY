-- C acceptance: the funnel, reminders, readiness, country controls, interest list and sponsors.
begin;

select plan(17);

select tests.mk_staff('c3-ad@example.com', 'AcademicDirector') as ad,
       tests.mk_staff('c3-reg@example.com', 'Registrar') as reg,
       tests.mk_staff('c3-ao@example.com', 'AdmissionOfficer') as ao,
       tests.mk_staff('c3-comms@example.com', 'AlumniCommsOfficer') as comms,
       tests.mk_profile('c3-student@example.com', 'student', 'active') as student,
       tests.mk_profile('c3-sponsor@example.com', 'staff', 'invited') as sponsor_user,
       tests.mk_profile('c3-sponsor2@example.com', 'staff', 'invited') as sponsor_user2
\gset

insert into core.student_security (user_id, second_factor_enrolled_at, factor_type)
values (:'student', now(), 'totp');

select p.id as programme from catalogue.programmes p
  join catalogue.programme_families f on f.id = p.family_id where f.code = 'CLS-06' \gset
select id as family06 from catalogue.programme_families where code = 'CLS-06' \gset

select tests.mk_run(:'ad', :'reg', :'programme', tests.monday_after(70)) as run \gset

-- The funnel: a lead keeps its consent, campaign and partner (CF10) -------------------
select tests.login(:'comms');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'comms', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select admissions.create_lead('lead@example.com', '+234000', '{"admissions": true, "partner": true}'::jsonb,
                              'webinar-march', 'school-42', 'REF-9', '{"utm_source": "email"}'::jsonb) as lead \gset
select is((select source_partner from admissions.leads where id = :'lead'), 'school-42',
  'C-AC-13: the lead keeps its partner attribution, so a channel is judged on enrolments');
select is((select consent ->> 'partner' from admissions.leads where id = :'lead'), 'true',
  'C-AC-13: consent is recorded per purpose, so a partner never receives a lead who refused');

select admissions.record_lead_event(:'lead', 'webinar', '{"webinar": "march"}'::jsonb);
select is((select count(*) from admissions.lead_events where lead_id = :'lead'), 2::bigint,
  'C-AC-13: every funnel step is an event on the lead');

select is((select leads from admissions.v_funnel where source_partner = 'school-42'), 1::bigint,
  'C-AC-13: the funnel reports leads by source');

-- The draft is reminded at 3 and 10 days, once per mark (CF10) -----------------------
select tests.login(:'student');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'student', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select admissions.create_person('Funnel Student', (current_date - interval '24 years')::date, 'NG', :'student') as person \gset
select admissions.start_application(:'programme', :'run', 'standard', :'person', null, null, null) as app \gset

select tests.logout();
update admissions.applications set created_at = now() - interval '3 days' where id = :'app';
select tests.login(:'ao');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'ao', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select is(admissions.job_application_reminders(), 1,
  'C-AC-13: a draft saved three days ago is reminded once');
select is(admissions.job_application_reminders(), 0,
  'C-AC-13: running the job again does not remind the same draft twice');

select tests.logout();
update admissions.applications set created_at = now() - interval '10 days' where id = :'app';
select tests.login(:'ao');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'ao', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select is(admissions.job_application_reminders(), 1,
  'C-AC-13: the second reminder goes at ten days');

-- The readiness check advises and never blocks (CF9) --------------------------------
select tests.login(:'student');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'student', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select is(admissions.record_readiness(null, :'app', 'chrome', 'linux', 2048, 0.4, '1366x768', true, true, true),
  'advice',
  'C-AC-14: a slow connection gets advice on a hosted alternative, not a refusal');
select admissions.add_document(:'app', 'government_id', 'gov-funnel');
select lives_ok(
  format('select admissions.submit_application(%L)', :'app'),
  'C-AC-14: the application is submitted whatever the readiness result says');

-- Sponsors and the group discount (CF10, CF26) --------------------------------------
select tests.login(:'ao');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'ao', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select is(admissions.group_discount_pct(4), 0::numeric,
  'C-AC-15: fewer than five seats carry no group discount');
select is(admissions.group_discount_pct(5), 5::numeric,
  'C-AC-15: five to nine seats take five per cent');
select is(admissions.group_discount_pct(10), 10::numeric,
  'C-AC-15: ten or more seats take ten per cent');

select admissions.create_sponsor_account('Lagos Academy Trust', 'university', 'trust@example.com', :'sponsor_user') as sponsor \gset
select admissions.create_sponsor_account('Second Trust', 'employer', 'second@example.com', :'sponsor_user2') as sponsor2 \gset

select tests.login(:'ad');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'ad', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select catalogue.create_intake(extract(year from tests.monday_after(77))::int, 'regular', tests.monday_after(77)) as intake \gset

select tests.login(:'ao');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'ao', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select admissions.buy_seats(:'sponsor', :'family06', :'intake', 2, 'INV-1') as seat \gset
select admissions.nominate(:'seat', 'one@example.com') as nomination \gset
select admissions.nominate(:'seat', 'two@example.com');
select throws_ok(
  format('select admissions.nominate(%L, %L)', :'seat', 'three@example.com'),
  '23514', null,
  'C-AC-15: a sponsor nominates no more people than the seats it bought');

select tests.login(:'sponsor_user2');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'sponsor_user2', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select throws_ok(
  format('select * from admissions.sponsor_nominations_of(%L)', :'sponsor'),
  '42501', null,
  'C-AC-16: one sponsor never sees another sponsor''s nominees (CF26)');

select tests.login(:'sponsor_user');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'sponsor_user', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select is((select count(*) from admissions.sponsor_nominations_of(:'sponsor')), 2::bigint,
  'C-AC-16: a sponsor sees the people it nominated');

-- A blocked country joins the interest list instead of paying (D78) ------------------
select tests.logout();
insert into admissions.country_controls (country_code, blocked, reason)
values ('XX', true, 'payment rails unavailable');

select tests.mk_profile('c3-abroad@example.com', 'student', 'active') as abroad \gset
insert into core.student_security (user_id, second_factor_enrolled_at, factor_type)
values (:'abroad', now(), 'totp');

select tests.login(:'abroad');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'abroad', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select admissions.create_person('Abroad Student', (current_date - interval '23 years')::date, 'XX', :'abroad') as person_abroad \gset
select admissions.start_application(:'programme', :'run', 'standard', :'person_abroad') as app_abroad \gset
select admissions.add_document(:'app_abroad', 'government_id', 'gov-abroad') as doc_abroad \gset
select admissions.submit_application(:'app_abroad');

select tests.login(:'ao');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'ao', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select admissions.record_verification(:'doc_abroad', 'manual_ok', null);
select admissions.decide_application(:'app_abroad', 'admitted', null);
select admissions.send_offer(:'app_abroad') as offer_abroad \gset

select tests.login(:'abroad');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'abroad', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select admissions.accept_offer(:'offer_abroad');
select admissions.join_interest_list('abroad@example.com', 'country', :'programme') as interest \gset

select tests.login(:'ao');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'ao', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select is((select reason from admissions.interest_list where id = :'interest'), 'country'::admissions.interest_reason,
  'C-AC-17: an applicant in a blocked country joins the interest list (D78)');
select throws_ok(
  format('select admissions.record_installment_paid(%L, %L, %L)', :'app_abroad', 'beginner', 'PAY-XX'),
  '42501', null,
  'C-AC-17: paid enrolment is closed in a blocked country, and the fee is never taken (D78)');

select * from finish();
rollback;
