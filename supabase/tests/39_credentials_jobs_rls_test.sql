-- G acceptance: the scheduled jobs and Row Level Security on every credentials table (Pack S7, S3).
begin;

select plan(40);

select tests.mk_staff('g5-reg@example.com', 'Registrar') as reg,
       tests.mk_staff('g5-ad@example.com', 'AcademicDirector') as ad,
       tests.mk_staff('g5-fin@example.com', 'FinanceOfficer') as fin,
       tests.mk_staff('g5-ao@example.com', 'AdmissionOfficer') as ao,
       tests.mk_staff('g5-cs@example.com', 'CareerServicesOfficer') as cs,
       tests.mk_staff('g5-pl@example.com', 'ProgrammeLead', 'Domain',
                      (select id from core.org_units where unit_type = 'Domain' and code = 'CLS')) as pl,
       tests.mk_staff('g5-sa@example.com', 'SuperAdmin') as sa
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

select tests.mk_graduate('g5-s1@example.com', :'programme',
                         array[:'run1', :'run2', :'run3']::uuid[]) as s1 \gset
select tests.mk_student('g5-s2@example.com', :'run4') as s2 \gset

select tests.login(:'fin');
select finance.create_invoice(:'s1', :'run1', 'beginner', 'NGN') as i1 \gset
select finance.create_invoice(:'s1', :'run2', 'intermediate', 'NGN') as i2 \gset
select finance.create_invoice(:'s1', :'run3', 'advanced', 'NGN') as i3 \gset
select finance.record_payment(:'i1', 'paystack', 'g5-ref-1', 50000, 'NGN');
select finance.record_payment(:'i2', 'paystack', 'g5-ref-2', 50000, 'NGN');
select finance.record_payment(:'i3', 'paystack', 'g5-ref-3', 50000, 'NGN');

-- S7: the jobs of the group are registered for the runner.
select tests.login(:'sa');
select is((select count(*)::int from ops.jobs where owner_group = 'G'), 5,
          'G-AC: five jobs are registered for the runner (Pack S7)');

-- CF17: the clearance job picks up every finished student, once.
select tests.login(:'reg');
select ok(credentials.job_clearance() >= 1, 'G-AC: the clearance job runs on a finished student (CF17)');
select is((select count(*)::int from credentials.clearances where student = :'s1'), 1,
          'G-AC: the clearance job keeps one record per student and programme (CF17)');
select credentials.job_clearance();
select is((select count(*)::int from credentials.clearances where student = :'s1'), 1,
          'G-AC: running the clearance job again changes nothing (CF17)');

-- D99: the renewal job reports a certificate inside the window.
select tests.login(:'sa');
select credentials.register_certificate(:'reg', 'Registrar', 'SER-G5-1', 'Test CA',
                                        current_date - 30, current_date + 30) as cert_short \gset
select is(credentials.job_signing_renewal(), 1,
          'G-AC: the renewal job reports the one certificate inside the window (D99)');
select tests.logout();
update credentials.signing_certificates set valid_to = current_date + 300 where id = :'cert_short';
select tests.login(:'sa');
select is(credentials.job_signing_renewal(), 0,
          'G-AC: a certificate outside the window is not reported (D99)');
select is(credentials.job_certificate_revocation(), 0,
          'G-AC: an active holder keeps the certificate (D99)');

-- CF16: an overdue request becomes a task for the Registrar.
select tests.logout();
insert into credentials.document_requests (student, document_type, status, requested_at, due_on)
values (:'s1', 'proof_of_enrolment', 'requested', now() - interval '5 days', current_date - 3);
select tests.login(:'reg');
select is(credentials.job_request_sla(), 1, 'G-AC: an overdue request is reported (CF16)');
select ok(exists (select 1 from ops.tasks where title = 'Document request past its date'),
          'G-AC: the overdue request is a task for the Registrar (CF16)');
select is(credentials.job_consent_removal(), 0,
          'G-AC: nothing is removed when no consent is withdrawn (CF6)');

-- Now the documents, one per office, for the RLS checks.
select credentials.run_clearance(:'s1', :'programme');
select credentials.issue_certificate(:'s1') as cert \gset
select credentials.issue_transcript(:'s1') as tr \gset
select credentials.issue_proof_of_enrolment(:'s1') as poe \gset
select credentials.issue_level_statement(:'s1', :'run1') as lvl \gset

select tests.login(:'fin');
select credentials.issue_finance_document('invoice', :'i1') as inv \gset
select tests.login(:'pl');
select credentials.issue_appointment_letter(:'s1', :'run1') as appt \gset
select tests.logout();
insert into admissions.applications (person_id, user_id, programme_id, level_run_id, entry_route, status)
select p.student_id, :'s1', :'programme', :'run1', 'standard', 'admitted'
  from admissions.persons p where p.user_id = :'s1' returning id as app_id \gset
select tests.login(:'ao');
select credentials.issue_admission_letter(:'app_id') as adm \gset

-- S3: a student reads their own documents and nothing else.
select tests.login(:'s1');
select is((select count(*)::int from credentials.documents where id = :'cert'), 1,
          'G-AC: a student reads their own certificate (S3)');
select is((select count(*)::int from credentials.documents where person_id <> :'s1'), 0,
          'G-AC: a student reads no other document (S3)');
select is((select count(*)::int from credentials.documents), 7,
          'G-AC: the student sees exactly the seven documents issued to them (S3)');
select is((select count(*)::int from credentials.badges where student = :'s1'), 2,
          'G-AC: a student sees the badges of their certificate and level statement (CF11)');
select is((select count(*)::int from credentials.signatures), 0,
          'G-AC: an unsigned certificate has no signature to read (D99)');
select is((select count(*)::int from credentials.verification_lookups), 0,
          'G-AC: verification lookups are not readable by any API role (D99)');
select is((select count(*)::int from credentials.number_sequences), 0,
          'G-AC: the reference sequences are registry-only (D99)');
select is((select count(*)::int from credentials.templates), 0,
          'G-AC: a student does not read the template registry (D99)');
select is((select count(*)::int from credentials.signing_certificates), 0,
          'G-AC: a student does not read signing certificates (D99)');
select is((select count(*)::int from credentials.release_batches), 0,
          'G-AC: a student does not read release batches (CF17)');
select is((select count(*)::int from credentials.vault_assets), 0,
          'G-AC: a student does not read the Asset Vault (D98)');
select is((select count(*)::int from credentials.stamps), 29,
          'G-AC: the stamps are readable as brand data (D99)');
select is((select count(*)::int from credentials.document_requests where student = :'s1'), 1,
          'G-AC: a student reads their own requests (CF16)');

-- S3: another student sees none of it.
select tests.login(:'s2');
select is((select count(*)::int from credentials.documents), 0,
          'G-AC: another student sees no document of this student (S3)');
select is((select count(*)::int from credentials.badges), 0,
          'G-AC: another student sees no badge (CF11)');
select is((select count(*)::int from credentials.document_requests), 0,
          'G-AC: another student sees no request (CF16)');

-- S3: each office reads the documents it issues, and no more.
select tests.login(:'reg');
select is((select count(*)::int from credentials.documents), 7,
          'G-AC: the Registrar reads every document (S3)');
select is((select count(*)::int from credentials.clearances), 1,
          'G-AC: the Registrar reads the clearance record (CF17)');
select is((select count(*)::int from credentials.number_sequences), 7,
          'G-AC: the Registrar reads the reference sequences (D99)');

select tests.login(:'fin');
select is((select count(*)::int from credentials.documents where document_type = 'invoice'), 1,
          'G-AC: the Finance Officer reads the invoice they rendered (F, S3)');
select is((select count(*)::int from credentials.documents where document_type = 'certificate'), 0,
          'G-AC: the Finance Officer does not read a certificate (S3)');

select tests.login(:'pl');
select is((select count(*)::int from credentials.documents where document_type = 'appointment_letter'), 1,
          'G-AC: a Programme Lead reads the engagement letter they signed (S3)');
select is((select count(*)::int from credentials.documents where document_type = 'transcript'), 0,
          'G-AC: a Programme Lead does not read a transcript (S3)');

select tests.login(:'ao');
select is((select count(*)::int from credentials.documents where document_type = 'admission_letter'), 1,
          'G-AC: the Admission Officer reads the admission letter (S3)');
select is((select count(*)::int from credentials.documents where document_type = 'certificate'), 0,
          'G-AC: the Admission Officer does not read a certificate (S3)');

-- S3: the public sees the verification page and nothing else.
select tests.logout();
select set_config('role', 'anon', true);
select throws_ok('select count(*) from credentials.documents', '42501', null,
                 'G-AC: an anonymous visitor cannot read a document row (S3)');
select is((select count(*)::int from credentials.brand_tokens), 11,
          'G-AC: an anonymous visitor reads the brand tokens (D98)');
reset role;

-- CF11, CF6: badges and portfolio are owner and Career Services data.
select tests.logout();
select tests.mk_course('G5-01') as course \gset
insert into assessment.projects (student_id, level_run_id, course_id)
values (:'s1', :'run1', :'course') returning id as project1 \gset
select tests.login(:'s1');
select credentials.register_portfolio_item(:'project1', 'G5 work', 'MIT') as item \gset
select is((select count(*)::int from credentials.portfolio_items where student = :'s1'), 1,
          'G-AC: a student reads their own portfolio (CF6)');
select tests.login(:'cs');
select is((select count(*)::int from credentials.portfolio_items where student = :'s1'), 1,
          'G-AC: Career Services reads the portfolio for employment (CF6)');
select tests.login(:'s2');
select is((select count(*)::int from credentials.portfolio_items), 0,
          'G-AC: another student does not read the portfolio (CF6)');

select * from finish();
rollback;
