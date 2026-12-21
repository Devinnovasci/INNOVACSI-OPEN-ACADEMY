-- G acceptance: certificate, transcript, statements, verification, re-issue and revocation (D11, D30, D46, D99).
begin;

select plan(32);

select tests.mk_staff('g2-reg@example.com', 'Registrar') as reg,
       tests.mk_staff('g2-ad@example.com', 'AcademicDirector') as ad,
       tests.mk_staff('g2-fin@example.com', 'FinanceOfficer') as fin,
       tests.mk_staff('g2-sa@example.com', 'SuperAdmin') as sa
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

select tests.mk_graduate('g2-s1@example.com', :'programme',
                         array[:'run1', :'run2', :'run3']::uuid[]) as s1 \gset
select tests.mk_student('g2-s2@example.com', :'run4') as s2 \gset

-- F: every level of the graduate is paid, so clearance can pass.
select tests.login(:'fin');
select finance.create_invoice(:'s1', :'run1', 'beginner', 'NGN') as i1 \gset
select finance.create_invoice(:'s1', :'run2', 'intermediate', 'NGN') as i2 \gset
select finance.create_invoice(:'s1', :'run3', 'advanced', 'NGN') as i3 \gset
select finance.record_payment(:'i1', 'paystack', 'g2-ref-1', 50000, 'NGN');
select finance.record_payment(:'i2', 'paystack', 'g2-ref-2', 50000, 'NGN');
select finance.record_payment(:'i3', 'paystack', 'g2-ref-3', 50000, 'NGN');

-- Signing certificates for the two signatories (Gate L8c data).
select tests.login(:'sa');
select credentials.register_certificate(:'reg', 'Registrar', 'SER-REG-1', 'Test CA',
                                        current_date - 30, current_date + 365) as cert_reg \gset
select credentials.register_certificate(:'ad', 'AcademicDirector', 'SER-AD-1', 'Test CA',
                                        current_date - 30, current_date + 365) as cert_ad \gset

-- CF17: clearance passes, so the certificate can issue.
select tests.login(:'reg');
select credentials.run_clearance(:'s1', :'programme');
select is((select status from credentials.clearances where student = :'s1'),
          'cleared'::credentials.clearance_status,
          'G-AC: a finished, paid, complete student is cleared (CF17)');

select credentials.issue_certificate(:'s1') as cert \gset
select is((select document_type from credentials.documents where id = :'cert'),
          'certificate'::credentials.document_type,
          'G-AC: the Registrar issues the certificate on completing Advanced (D30)');
select is((select data ->> 'band' from credentials.documents where id = :'cert'),
          assessment.band_for(70)::text,
          'G-AC: the certificate shows the overall result and band (D30)');
select is((select data ->> 'advanced_standing' from credentials.documents where id = :'cert'), 'false',
          'G-AC: a standard entrant has no advanced standing (D46)');
select ok((select data ->> 'statement' from credentials.documents where id = :'cert') like '%not a degree%',
          'G-AC: the certificate says it is not a degree (D16)');
select is(credentials.stamps_for(:'cert'), array['ISSUED']::text[],
          'G-AC: an issued certificate carries ISSUED (D99)');

select is(credentials.signature_state(:'cert'), 'unsigned',
          'G-AC: a fresh certificate is unsigned (D99)');
select credentials.sign_document(:'cert', :'cert_reg');
select is(credentials.signature_state(:'cert'), 'partial',
          'G-AC: the Registrar''s signature is not enough on a certificate (D99)');
select throws_ok(format('select credentials.release_batch(array[%L]::uuid[])', :'cert'),
                 '23514', null, 'G-AC: a certificate is released only when both have signed (CF17)');

select tests.login(:'ad');
select credentials.sign_document(:'cert', :'cert_ad');
select is(credentials.signature_state(:'cert'), 'signed',
          'G-AC: the Academic Director countersigns the certificate (D99)');

select tests.login(:'reg');
select credentials.release_batch(array[:'cert']::uuid[]) as batch \gset
select is((select batch_id from credentials.documents where id = :'cert'), :'batch'::uuid,
          'G-AC: cleared certificates are released in a batch (CF17)');
select is((select count(*)::int from credentials.badges where document_id = :'cert'), 1,
          'G-AC: the certificate carries a digital badge (CF11)');

-- D99: the public verification page works for an anonymous visitor.
select reference as cert_ref from credentials.documents where id = :'cert' \gset
select tests.logout();
select set_config('role', 'anon', true);
select is((select valid from credentials.verify(:'cert_ref')), true,
          'G-AC: the public verification page confirms an issued certificate (D99)');
select is((select holder from credentials.verify(:'cert_ref')), 'g2-s1',
          'G-AC: verification shows the minimal fields, including the holder (D99)');
reset role;

-- D99: a re-issue keeps the original record, marked superseded.
select tests.login(:'reg');
select credentials.reissue(:'cert', 'Name corrected') as cert2 \gset
select is((select status from credentials.documents where id = :'cert'),
          'superseded'::credentials.document_status,
          'G-AC: a re-issue marks the original superseded (D99)');
select is((select superseded_by from credentials.documents where id = :'cert'), :'cert2'::uuid,
          'G-AC: the original points at its replacement (D99)');
select ok(credentials.stamps_for(:'cert') @> array['SUPERSEDED']::text[],
          'G-AC: SUPERSEDED appears on every re-download of the old record (D99)');
select is((select valid from credentials.verify(:'cert_ref')), false,
          'G-AC: a superseded document no longer verifies as valid (D99)');

select credentials.revoke(:'cert2', 'Issued in error');
select is((select status from credentials.documents where id = :'cert2'),
          'revoked'::credentials.document_status,
          'G-AC: a revoked document keeps its record (D99)');
select reference as cert2_ref from credentials.documents where id = :'cert2' \gset
select is((select revoked_reason from credentials.verify(:'cert2_ref')), 'Issued in error',
          'G-AC: REVOKED shows at lookup with its reason (D99)');

-- D11: the transcript shows every level, and an unpaid balance blocks it.
select credentials.issue_transcript(:'s1') as tr \gset
select is(jsonb_array_length((select data -> 'levels' from credentials.documents where id = :'tr')), 3,
          'G-AC: the transcript lists all three levels (D11)');
select is((select data ->> 'band' from credentials.documents where id = :'tr'),
          assessment.band_for(70)::text,
          'G-AC: the transcript shows the programme result and band (D11)');

select tests.login(:'fin');
select finance.create_invoice(:'s1', :'run4', 'advanced', 'NGN') as i4 \gset
select tests.login(:'reg');
select throws_ok(format('select credentials.issue_transcript(%L)', :'s1'),
                 '23514', null, 'G-AC: an unpaid balance blocks an official transcript (CF16)');
select ok(credentials.issue_proof_of_enrolment(:'s1') is not null,
          'G-AC: an unpaid balance never blocks a proof of enrolment (CF16)');

-- D30: a level statement follows a passed level only.
select credentials.issue_level_statement(:'s1', :'run1') as lvl \gset
select is((select data ->> 'statement' from credentials.documents where id = :'lvl'),
          'This statement records the completion of one level. It is not a certificate.',
          'G-AC: a level statement is never a certificate (D30)');
select throws_ok(format('select credentials.issue_level_statement(%L, %L)', :'s2', :'run4'),
                 '23514', null, 'G-AC: a level statement follows a passed level (D30)');

-- D73: a provisional statement inside the result window.
select tests.logout();
insert into assessment.results (student_id, level_run_id, programme_id, level, total, band,
                                status, provisional, published_at, final_on)
values (:'s2', :'run4', :'programme', 'beginner', 66, 'merit', 'published', true, now(),
        current_date + 10);
select tests.login(:'reg');
select credentials.issue_provisional_statement(:'s2') as prov \gset
select ok(credentials.stamps_for(:'prov') @> array['PROVISIONAL']::text[],
          'G-AC: the provisional statement carries the PROVISIONAL stamp (D73)');
select throws_ok(format('select credentials.issue_provisional_statement(%L)', :'s1'),
                 '23514', null, 'G-AC: a provisional statement needs an open result window (D73)');

-- D46: a direct entrant shows Beginner as exempt and states the advanced standing.
select tests.logout();
select tests.mk_graduate('g2-s3@example.com', :'programme',
                         array[:'run1', :'run2', :'run3']::uuid[], true) as s3 \gset
select tests.login(:'fin');
select finance.create_invoice(:'s3', :'run2', 'intermediate', 'NGN') as i5 \gset
select finance.create_invoice(:'s3', :'run3', 'advanced', 'NGN') as i6 \gset
select finance.record_payment(:'i5', 'paystack', 'g2-ref-5', 50000, 'NGN');
select finance.record_payment(:'i6', 'paystack', 'g2-ref-6', 50000, 'NGN');
select tests.login(:'reg');
select credentials.run_clearance(:'s3', :'programme');
select is((select status from credentials.clearances where student = :'s3'),
          'cleared'::credentials.clearance_status,
          'G-AC: an exempt level does not block clearance (D46)');
select credentials.issue_transcript(:'s3') as tr3 \gset
select is((select data -> 'levels' -> 0 ->> 'exempt' from credentials.documents where id = :'tr3'),
          'true', 'G-AC: a direct entrant''s transcript shows Beginner as exempt (D46)');
select credentials.issue_certificate(:'s3') as cert3 \gset
select is((select data ->> 'advanced_standing' from credentials.documents where id = :'cert3'),
          'true', 'G-AC: the certificate states the advanced standing (D46)');

-- §11: the student does not issue documents.
select tests.login(:'s2');
select throws_ok(format('select credentials.issue_transcript(%L)', :'s2'),
                 '42501', null, 'G-AC: only the Registrar issues a document (G §11)');

select * from finish();
rollback;
