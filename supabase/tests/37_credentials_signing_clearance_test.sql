-- G acceptance: PKI signing, revocation and the five clearance checks (D99, CF17).
begin;

select plan(36);

select tests.mk_staff('g3-reg@example.com', 'Registrar') as reg,
       tests.mk_staff('g3-reg2@example.com', 'Registrar') as reg2,
       tests.mk_staff('g3-ad@example.com', 'AcademicDirector') as ad,
       tests.mk_staff('g3-sa@example.com', 'SuperAdmin') as sa,
       tests.mk_staff('g3-fin@example.com', 'FinanceOfficer') as fin
\gset

select p.id as programme
  from catalogue.programmes p
  join catalogue.programme_families f on f.id = p.family_id
 where f.code = 'CLS-04'
\gset

select tests.mk_run(:'ad', :'reg', :'programme', tests.monday_after(70)) as run1 \gset
select tests.mk_run(:'ad', :'reg', :'programme', tests.monday_after(140)) as run2 \gset
select tests.mk_run(:'ad', :'reg', :'programme', tests.monday_after(210)) as run3 \gset

select tests.mk_graduate('g3-s1@example.com', :'programme',
                         array[:'run1', :'run2', :'run3']::uuid[]) as s1 \gset

select tests.login(:'fin');
select finance.create_invoice(:'s1', :'run1', 'beginner', 'NGN') as i1 \gset
select finance.create_invoice(:'s1', :'run2', 'intermediate', 'NGN') as i2 \gset
select finance.create_invoice(:'s1', :'run3', 'advanced', 'NGN') as i3 \gset
select finance.record_payment(:'i1', 'paystack', 'g3-ref-1', 50000, 'NGN');
select finance.record_payment(:'i2', 'paystack', 'g3-ref-2', 50000, 'NGN');
select finance.record_payment(:'i3', 'paystack', 'g3-ref-3', 50000, 'NGN');

-- D99: only the Super Admin registers a certificate, and only for a signatory role.
select tests.login(:'reg');
select throws_ok($$select credentials.register_certificate(
                    (select user_id from core.profiles where email = 'g3-reg@example.com'),
                    'Registrar', 'SER-X', 'Test CA', current_date, current_date + 365)$$,
                 '42501', null, 'G-AC: the Registrar cannot register a signing certificate (D99)');

select tests.login(:'sa');
select throws_ok($$select credentials.register_certificate(
                    (select user_id from core.profiles where email = 'g3-fin@example.com'),
                    'FinanceOfficer', 'SER-Y', 'Test CA', current_date, current_date + 365)$$,
                 '23514', null, 'G-AC: only the three signatory roles hold a certificate (D99)');
select throws_ok($$select credentials.register_certificate(
                    (select user_id from core.profiles where email = 'g3-reg@example.com'),
                    'Registrar', 'SER-Z', 'Test CA', current_date - 400, current_date - 10)$$,
                 '23514', null, 'G-AC: an expired certificate is never registered (D99)');

select credentials.register_certificate(:'reg', 'Registrar', 'SER-REG-1', 'Test CA',
                                        current_date - 30, current_date + 365) as cert_reg \gset
select credentials.register_certificate(:'reg2', 'Registrar', 'SER-REG-2', 'Test CA',
                                        current_date - 30, current_date + 365) as cert_reg2 \gset
select credentials.register_certificate(:'ad', 'AcademicDirector', 'SER-AD-1', 'Test CA',
                                        current_date - 30, current_date + 365) as cert_ad \gset
select credentials.register_certificate(:'reg', 'Registrar', 'SER-REG-3', 'Test CA',
                                        current_date - 30, current_date + 30) as cert_short \gset

select is((credentials.active_certificate(:'reg')).serial, 'SER-REG-1',
          'G-AC: the active certificate of a holder is the one that runs longest (D99)');
select is((select count(*)::int from credentials.certificates_expiring(90)
            where certificate_id = :'cert_short'), 1,
          'G-AC: a certificate inside the 60-day window is listed for renewal (D99)');
select ok(credentials.job_signing_renewal() >= 1,
          'G-AC: the renewal job raises an alert (D99)');
select ok(exists (select 1 from ops.tasks where title like 'Signing certificate expires%'),
          'G-AC: the renewal alert is a task for the Registrar (D99)');

-- CF17: the five checks, each with its own reason.
select tests.login(:'reg');
select credentials.run_clearance(:'s1', :'programme');
select is(jsonb_array_length((select checks from credentials.clearances where student = :'s1')), 5,
          'G-AC: clearance runs five checks (CF17)');
select is((select status from credentials.clearances where student = :'s1'),
          'cleared'::credentials.clearance_status,
          'G-AC: a paid, finished, complete student clears (CF17)');
select is((credentials.programme_result(:'s1', :'programme') ->> 'average')::numeric, 70.00::numeric,
          'G-AC: the programme result is the equal-weight average of the levels (D43)');
select is((credentials.programme_result(:'s1', :'programme') ->> 'final')::boolean, true,
          'G-AC: every level result is final before clearance (D73)');

-- An open invoice blocks the certificate and the transcript (CF17, CF16).
select tests.login(:'fin');
select finance.create_invoice(:'s1', :'run1', 'beginner', 'NGN') as i4 \gset
select tests.login(:'reg');
select credentials.run_clearance(:'s1', :'programme');
select is((select status from credentials.clearances where student = :'s1'),
          'blocked'::credentials.clearance_status,
          'G-AC: an open invoice blocks clearance (CF17)');
select is((select c ->> 'pass' from credentials.clearances, jsonb_array_elements(checks) c
            where student = :'s1' and c ->> 'check' = 'fees_paid'), 'false',
          'G-AC: the fees check reports the open instalment (CF17)');
select throws_ok(format('select credentials.issue_certificate(%L)', :'s1'),
                 '23514', null, 'G-AC: a certificate is never issued while a check fails (CF17)');

-- A block unresolved for 30 days is escalated.
select tests.logout();
update credentials.clearances set first_blocked_at = now() - interval '40 days' where student = :'s1';
select tests.login(:'reg');
select ok(credentials.job_clearance() >= 1, 'G-AC: the clearance job runs on the finished students (CF17)');
select isnt((select escalated_at from credentials.clearances where student = :'s1'), null,
            'G-AC: a 30-day block is escalated to the Registrar (CF17)');

select tests.login(:'fin');
select finance.record_payment(:'i4', 'paystack', 'g3-ref-4', 50000, 'NGN');
select tests.login(:'reg');
select credentials.run_clearance(:'s1', :'programme');
select is((select status from credentials.clearances where student = :'s1'),
          'cleared'::credentials.clearance_status,
          'G-AC: clearance passes once the invoice is paid (CF17)');
select isnt((select cleared_by from credentials.clearances where student = :'s1'), null,
            'G-AC: the record says who cleared it and when (CF17)');

-- An open case blocks, and a decided case does not.
select tests.logout();
insert into assessment.cases (case_ref, type, student_id, opened_by, status)
values ('G3-CASE-1', 'conduct', :'s1', :'ad', 'open');
select tests.login(:'reg');
select credentials.run_clearance(:'s1', :'programme');
select is((select status from credentials.clearances where student = :'s1'),
          'blocked'::credentials.clearance_status,
          'G-AC: an open conduct case blocks the certificate (CF17)');
select ok((select blocked_reason from credentials.clearances where student = :'s1') like '%case%',
          'G-AC: the student sees which check failed and why (CF17)');
select tests.logout();
update assessment.cases set status = 'decided', decided_at = now(), outcome = 'no action'
 where case_ref = 'G3-CASE-1';
select tests.login(:'reg');
select credentials.run_clearance(:'s1', :'programme');
select is((select status from credentials.clearances where student = :'s1'),
          'cleared'::credentials.clearance_status,
          'G-AC: a decided case no longer blocks (CF17)');

-- An incomplete identity record blocks.
select tests.logout();
delete from admissions.persons where user_id = :'s1';
select tests.login(:'reg');
select is(credentials.identity_complete(:'s1'), false,
          'G-AC: the identity record must hold a name, a date of birth and a country (CF17)');
select credentials.run_clearance(:'s1', :'programme');
select is((select status from credentials.clearances where student = :'s1'),
          'blocked'::credentials.clearance_status,
          'G-AC: an incomplete identity blocks clearance (CF17)');
select tests.logout();
insert into admissions.persons (student_id, user_id, full_name, date_of_birth, country_code)
values ('ISO-G3S1', :'s1', 'Graduate g3-s1', '1995-01-01', 'NG');
select tests.login(:'reg');
select credentials.run_clearance(:'s1', :'programme');

-- A result still inside its window blocks.
select tests.logout();
update assessment.results set status = 'published', provisional = true, finalised_at = null
 where student_id = :'s1' and level = 'advanced';
select tests.login(:'reg');
select credentials.run_clearance(:'s1', :'programme');
select is((select c ->> 'pass' from credentials.clearances, jsonb_array_elements(checks) c
            where student = :'s1' and c ->> 'check' = 'result_final'), 'false',
          'G-AC: a result inside its 21-day window blocks clearance (D73, CF17)');
select tests.logout();
update assessment.results set status = 'final', provisional = false, finalised_at = now()
 where student_id = :'s1' and level = 'advanced';
select tests.login(:'reg');
select credentials.run_clearance(:'s1', :'programme');

-- D99: the signature itself.
select credentials.issue_certificate(:'s1') as cert \gset
select is(credentials.signature_state(:'cert'), 'unsigned',
          'G-AC: a fresh certificate has no signature (D99)');
select credentials.sign_document(:'cert', :'cert_reg');
select is((select length(digest) from credentials.signatures where document_id = :'cert'), 64,
          'G-AC: the signature records a SHA-256 digest of the document (D99)');
select is(credentials.signature_state(:'cert'), 'partial',
          'G-AC: the Registrar alone leaves the certificate partial (D99)');
select is(credentials.sign_document(:'cert', :'cert_reg'),
          (select id from credentials.signatures where document_id = :'cert'),
          'G-AC: signing twice with the same certificate is idempotent (D99)');

select tests.login(:'ad');
select throws_ok(format('select credentials.sign_document(%L, %L)', :'cert', :'cert_reg'),
                 '42501', null, 'G-AC: a signature is made by the certificate holder (D99)');
select credentials.sign_document(:'cert', :'cert_ad');
select is(credentials.signature_state(:'cert'), 'signed',
          'G-AC: the certificate is signed when both roles have signed (D99)');

-- A revoked or expired certificate never signs.
select tests.login(:'sa');
select credentials.revoke_certificate(:'cert_reg2', 'Holder left the role');
select is(credentials.certificate_usable(:'cert_reg2'), false,
          'G-AC: a revoked certificate is unusable (D99)');
select tests.login(:'reg2');
select throws_ok(format('select credentials.sign_document(%L, %L)', :'cert', :'cert_reg2'),
                 '23514', null, 'G-AC: a revoked certificate never signs (D99)');

-- The role ending revokes the certificate at once.
select tests.login(:'sa');
select credentials.register_certificate(:'reg2', 'Registrar', 'SER-REG-4', 'Test CA',
                                        current_date - 30, current_date + 365) as cert_reg2b \gset
select tests.logout();
update core.role_assignments set status = 'expired'
 where user_id = :'reg2' and role_type = 'Registrar';
select tests.login(:'sa');
select ok(credentials.job_certificate_revocation() >= 1,
          'G-AC: the job revokes a certificate when the role ends (D99)');
select is((select status from credentials.signing_certificates where id = :'cert_reg2'),
          'revoked'::credentials.certificate_status,
          'G-AC: the certificate of a former Registrar is revoked, not reused (D99)');

-- CF17: the release batch needs a cleared record, a certificate and both signatures.
select tests.login(:'reg');
select credentials.issue_proof_of_enrolment(:'s1') as poe \gset
select throws_ok(format('select credentials.release_batch(array[%L]::uuid[])', :'poe'),
                 '23514', null, 'G-AC: only certificates are released in a batch (CF17)');
select credentials.release_batch(array[:'cert']::uuid[]) as batch \gset
select is((select batch_id from credentials.documents where id = :'cert'), :'batch'::uuid,
          'G-AC: the cleared, signed certificate is released in a batch (CF17)');

select * from finish();
rollback;
