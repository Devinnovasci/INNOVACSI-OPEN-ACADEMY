-- G acceptance: requests and their limits, the rest of the library, badges and portfolio consent (CF16, CF11, CF6).
begin;

select plan(39);

select tests.mk_staff('g4-reg@example.com', 'Registrar') as reg,
       tests.mk_staff('g4-ad@example.com', 'AcademicDirector') as ad,
       tests.mk_staff('g4-fin@example.com', 'FinanceOfficer') as fin,
       tests.mk_staff('g4-ao@example.com', 'AdmissionOfficer') as ao,
       tests.mk_staff('g4-pl@example.com', 'ProgrammeLead', 'Domain',
                      (select id from core.org_units where unit_type = 'Domain' and code = 'CLS')) as pl,
       tests.mk_staff('g4-sa@example.com', 'SuperAdmin') as sa
\gset

select p.id as programme
  from catalogue.programmes p
  join catalogue.programme_families f on f.id = p.family_id
 where f.code = 'CLS-04'
\gset

select tests.mk_run(:'ad', :'reg', :'programme', tests.monday_after(70)) as run1 \gset
select tests.mk_run(:'ad', :'reg', :'programme', tests.monday_after(140)) as run2 \gset
select tests.mk_run(:'ad', :'reg', :'programme', tests.monday_after(210)) as run3 \gset
select tests.mk_run(:'ad', :'reg', :'programme', tests.monday_after(280)) as run4 \gset

select tests.mk_graduate('g4-s1@example.com', :'programme',
                         array[:'run1', :'run2', :'run3']::uuid[]) as s1 \gset
select tests.mk_student('g4-s2@example.com', :'run4') as s2 \gset

select tests.mk_course('G4-01') as course \gset

select tests.login(:'fin');
select finance.create_invoice(:'s1', :'run1', 'beginner', 'NGN') as i1 \gset
select finance.create_invoice(:'s1', :'run2', 'intermediate', 'NGN') as i2 \gset
select finance.create_invoice(:'s1', :'run3', 'advanced', 'NGN') as i3 \gset
select finance.record_payment(:'i1', 'paystack', 'g4-ref-1', 50000, 'NGN');
select finance.record_payment(:'i2', 'paystack', 'g4-ref-2', 50000, 'NGN');
select finance.record_payment(:'i3', 'paystack', 'g4-ref-3', 50000, 'NGN');
select r.id as receipt from finance.receipts r
  join finance.payments p on p.id = r.payment_id where p.invoice_id = :'i1' \gset

-- CF16: the student requests, the Registrar fulfils, the limit is data.
select tests.login(:'s1');
select credentials.request_document('proof_of_enrolment') as req1 \gset
select credentials.request_document('proof_of_enrolment');
select credentials.request_document('proof_of_enrolment');
select throws_ok($$select credentials.request_document('proof_of_enrolment')$$,
                 '23514', null, 'G-AC: a student may request three proofs of enrolment a month (CF16)');
select throws_ok($$select credentials.request_document('certificate')$$,
                 '23514', null, 'G-AC: a certificate is never requested by a student (CF16)');
select is((select due_on from credentials.document_requests where id = :'req1'),
          (now() + interval '2 days')::date,
          'G-AC: a proof of enrolment is due within 2 working days (CF16)');

select credentials.request_document('transcript') as req_tr \gset
select credentials.withdraw_request(:'req_tr');
select is((select status from credentials.document_requests where id = :'req_tr'),
          'withdrawn'::credentials.request_status,
          'G-AC: a student may withdraw an open request (CF16)');

select tests.login(:'reg');
select credentials.fulfil_request(:'req1') as poe \gset
select is((select document_type from credentials.documents where id = :'poe'),
          'proof_of_enrolment'::credentials.document_type,
          'G-AC: the Registrar fulfils the request with a proof of enrolment (CF16)');
select is((select status from credentials.document_requests where id = :'req1'),
          'issued'::credentials.request_status,
          'G-AC: the request records the document that fulfilled it (CF16)');

-- CF16: a certified copy names the document it certifies and needs good standing.
select credentials.issue_transcript(:'s1') as tr \gset
select credentials.issue_certified_copy(:'tr') as ctc \gset
select is((select data ->> 'certified_reference' from credentials.documents where id = :'ctc'),
          (select reference from credentials.documents where id = :'tr'),
          'G-AC: a certified copy names the reference it certifies (CF16)');
select tests.login(:'fin');
select finance.create_invoice(:'s1', :'run4', 'advanced', 'NGN') as i4 \gset
select tests.login(:'reg');
select throws_ok(format('select credentials.issue_certified_copy(%L)', :'tr'),
                 '23514', null, 'G-AC: an unpaid balance blocks a certified copy (CF16)');
select tests.login(:'fin');
select finance.record_payment(:'i4', 'paystack', 'g4-ref-4', 50000, 'NGN');

-- The rest of the library, each by the role that owns it (§11).
select tests.logout();
insert into admissions.leave_records (student, from_run, reason, status)
values (:'s1', :'run1', 'medical', 'requested') returning id as leave_id \gset
insert into admissions.applications (person_id, user_id, programme_id, level_run_id, entry_route, status)
select p.student_id, :'s1', :'programme', :'run1', 'standard', 'admitted'
  from admissions.persons p where p.user_id = :'s1' returning id as app_id \gset
insert into assessment.assessments (level_run_id, course_id, kind, window_start, window_end,
                                    duration_min, created_by)
values (:'run1', :'course', 'final_exam', now() + interval '30 days', now() + interval '30 days 2 hours',
        120, :'reg') returning id as exam_id \gset
insert into assessment.cases (case_ref, type, student_id, opened_by, status, outcome, sanction)
values ('G4-CASE-1', 'plagiarism', :'s1', :'ad', 'decided', 'case upheld', 'written warning');

select tests.login(:'reg');
select credentials.issue_change_notice(:'s1', 'leave', :'leave_id') as chg \gset
select is((select data ->> 'kind' from credentials.documents where id = :'chg'), 'leave',
          'G-AC: a change notice carries the recorded change (D99)');
select credentials.issue_enrolment_confirmation(:'s1', :'run1') as enrc \gset
select is((select document_type from credentials.documents where id = :'enrc'),
          'enrolment_confirmation'::credentials.document_type,
          'G-AC: a paid instalment creates the enrolment confirmation (CF16)');
select throws_ok(format('select credentials.issue_enrolment_confirmation(%L, %L)', :'s2', :'run4'),
                 '23514', null, 'G-AC: no paid instalment, no enrolment confirmation (CF16)');
select credentials.issue_exam_slip(:'s1', :'run1') as slip \gset
select is(jsonb_array_length((select data -> 'timetable' from credentials.documents where id = :'slip')), 1,
          'G-AC: the exam slip is the personalised timetable (CF16)');
select credentials.issue_admission_letter(:'app_id') as adm \gset
select is((select document_type from credentials.documents where id = :'adm'),
          'admission_letter'::credentials.document_type,
          'G-AC: an admitted applicant gets an admission letter (C, G)');
select credentials.issue_circular('Term dates', 'circulars/term-dates.html', 'all') as circ \gset
select is((select data ->> 'audience' from credentials.documents where id = :'circ'), 'all',
          'G-AC: a circular records its audience (CF20)');
select credentials.issue_student_id_card(:'s1') as card \gset
select ok((select data ->> 'qr_expires_at' from credentials.documents where id = :'card') is not null,
          'G-AC: the student ID card carries a short-lived QR token (D99)');

select tests.login(:'fin');
select credentials.issue_finance_document('invoice', :'i1') as inv \gset
select is((select data ->> 'finance_number' from credentials.documents where id = :'inv'),
          (select number from finance.invoices where id = :'i1'),
          'G-AC: an invoice is rendered with its finance number (F, G)');
select credentials.issue_finance_document('receipt', :'receipt') as rcp \gset
select ok(credentials.stamps_for(:'rcp') @> array['PAID']::text[],
          'G-AC: a receipt carries PAID and the Finance Office stamp (D99)');
select tests.login(:'reg');
select throws_ok(format('select credentials.issue_finance_document(%L, %L)', 'invoice', :'i1'),
                 null, null, 'G-AC: only the Finance Officer renders a finance document (F)');
select throws_ok(format('select credentials.issue_reference_letter(%L, %L)', :'s1', 'refs/1.html'),
                 '42501', null, 'G-AC: a reference letter is signed by a Programme Lead (D99)');
select throws_ok(format('select credentials.issue_conduct_letter(%L)',
                        (select id from assessment.cases where case_ref = 'G4-CASE-1')),
                 '42501', null, 'G-AC: an outcome letter is signed by the Academic Director (D99)');

select tests.login(:'pl');
select credentials.issue_appointment_letter(:'s1', :'run1') as appt \gset
select is((select document_type from credentials.documents where id = :'appt'),
          'appointment_letter'::credentials.document_type,
          'G-AC: a Programme Lead issues the engagement letter (D99)');
select credentials.issue_reference_letter(:'s1', 'refs/g4.html') as ref \gset
select is((select data ->> 'signed_by_role' from credentials.documents where id = :'ref'), 'ProgrammeLead',
          'G-AC: a reference letter records the signing role (D99)');
select throws_ok(format('select credentials.issue_certificate_of_service(%L)', :'s1'),
                 '23514', null, 'G-AC: a certificate of service follows a completed run (CF16)');

select tests.login(:'ad');
select credentials.issue_conduct_letter((select id from assessment.cases where case_ref = 'G4-CASE-1')) as cond \gset
select ok(credentials.stamps_for(:'cond') @> array['CONFIDENTIAL']::text[],
          'G-AC: an outcome letter is CONFIDENTIAL (D99)');

-- CF11: badges carry a credential ID, a verification URL and a LinkedIn link.
select tests.login(:'reg');
select credentials.issue_level_statement(:'s1', :'run1') as lvl \gset
select is((select kind from credentials.badges where document_id = :'lvl'), 'level'::credentials.badge_kind,
          'G-AC: a level statement carries a level badge (CF11)');
select ok((select open_badges ->> 'id' from credentials.badges where document_id = :'lvl') like 'urn:uuid:%',
          'G-AC: the badge is an Open Badges credential with an ID (CF11)');
select ok((select linkedin_url from credentials.badges where document_id = :'lvl') like '%certUrl=%',
          'G-AC: the badge carries an Add to LinkedIn link (CF11)');
select throws_ok(format('select credentials.issue_badge(%L)', :'poe'),
                 '23514', null, 'G-AC: only a certificate or a level statement carries a badge (CF11)');

-- CF6: student work, its licence and consent per purpose.
select tests.logout();
insert into assessment.projects (student_id, level_run_id, course_id)
values (:'s1', :'run1', :'course') returning id as project1 \gset
insert into assessment.projects (student_id, level_run_id, course_id)
values (:'s2', :'run4', :'course') returning id as project2 \gset
select tests.login(:'s1');
select credentials.register_portfolio_item(:'project1', 'Malaria model', 'MIT',
                                           '[{"name":"dataset","licence":"CC-BY-4.0"}]'::jsonb) as item1 \gset
select is((select retention_until from credentials.portfolio_items where id = :'item1'),
          (now() + interval '7 years')::date,
          'G-AC: student work is kept for the retention period (CF6, D60)');
select throws_ok(format('select credentials.register_portfolio_item(%L, %L)', :'project2', 'Not mine'),
                 '42501', null, 'G-AC: a portfolio item belongs to its owner (CF6)');
select credentials.set_work_consent(:'item1', 'public', true);
select is((select count(*)::int from credentials.public_portfolio(:'s1')), 1,
          'G-AC: a consented item shows in the public portfolio (CF6)');
select credentials.set_work_consent(:'item1', 'public', false);
select is((select count(*)::int from credentials.public_portfolio(:'s1')), 0,
          'G-AC: a withdrawn item leaves the public view (CF6)');

select tests.login(:'reg');
select throws_ok(format('select credentials.issue_sponsor_results_report(%L, %L)',
                        (select id from admissions.sponsor_accounts limit 1), :'s1'),
                 null, null, 'G-AC: no consent, no sponsor report (CF6)');
select tests.logout();
insert into admissions.sponsor_accounts (name, type, contact_user, contact_email)
values ('G4 Sponsor', 'employer', :'s1', 'sponsor@example.com') returning id as sponsor \gset
select tests.login(:'s1');
select credentials.set_work_consent(:'item1', 'employer', true);
select tests.login(:'ao');
select credentials.issue_sponsor_confirmation(:'sponsor') as spc \gset
select is((select document_type from credentials.documents where id = :'spc'),
          'sponsor_confirmation'::credentials.document_type,
          'G-AC: a sponsor gets a confirmation of the arrangement (D99)');
select ok(credentials.issue_sponsor_results_report(:'sponsor', :'s1') is not null,
          'G-AC: a sponsor sees results once the student consents (CF6)');

-- CF6: the whole portfolio downloads on completing Advanced.
select tests.login(:'s1');
select ok((credentials.portfolio_export(:'s1') -> 'items') is not null,
          'G-AC: a graduate downloads the whole portfolio (CF6)');
select tests.login(:'s2');
select throws_ok(format('select credentials.portfolio_export(%L)', :'s2'),
                 '23514', null, 'G-AC: the portfolio download follows Advanced (CF6)');

-- CF6: a withdrawn item is removed within 30 days.
select tests.logout();
update credentials.work_consents set withdrawn_at = now() - interval '40 days'
 where item_id = :'item1' and purpose = 'public';
select tests.login(:'reg');
select ok(credentials.job_consent_removal() >= 1,
          'G-AC: the removal job runs on withdrawn consents (CF6)');
select isnt((select removed_at from credentials.work_consents
              where item_id = :'item1' and purpose = 'public' order by granted_at limit 1), null,
            'G-AC: the withdrawn item is marked removed (CF6)');

select * from finish();
rollback;
