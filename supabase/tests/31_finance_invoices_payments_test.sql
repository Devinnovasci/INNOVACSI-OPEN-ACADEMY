-- F acceptance: invoices, receipts, the gateway, manual proofs, disputes and reconciliation (D12, D85, CF7).
begin;

select plan(29);

select tests.mk_staff('f2-ad@example.com', 'AcademicDirector') as ad,
       tests.mk_staff('f2-fin@example.com', 'FinanceOfficer') as fin,
       tests.mk_staff('f2-reg@example.com', 'Registrar') as reg
\gset

select p.id as programme
  from catalogue.programmes p
  join catalogue.programme_families f on f.id = p.family_id
 where f.code = 'CLS-04'
\gset

select tests.mk_run(:'ad', :'reg', :'programme', tests.monday_after(70)) as run \gset

select tests.mk_student('f2-s1@example.com', :'run') as s1 \gset
select tests.mk_student('f2-s2@example.com', :'run') as s2 \gset
select tests.mk_profile('f2-s3@example.com', 'student', 'active') as s3 \gset

insert into admissions.persons (student_id, user_id, full_name, country_code)
values ('ISO-F2-1', :'s1', 'Invoice One', 'NG'), ('ISO-F2-2', :'s2', 'Invoice Two', 'NG');

insert into admissions.enrolments (person_id, programme_id, admission_number, intake_year, entry_route, level_run_id)
values ('ISO-F2-1', :'programme', 'ISO-F2-A-0001', extract(year from current_date)::int, 'standard', :'run')
returning id as enrolment \gset

insert into admissions.enrolments (person_id, programme_id, admission_number, intake_year, entry_route, level_run_id)
values ('ISO-F2-2', :'programme', 'ISO-F2-A-0002', extract(year from current_date)::int, 'direct_entry', :'run')
returning id as direct_enrolment \gset

-- A restricted student becomes fee-cleared when the installment is confirmed (D12).
update catalogue.student_level_progress set access = 'restricted'
 where student_id = :'s1' and level_run_id = :'run';

select tests.login(:'fin');

select finance.create_invoice(:'s1', :'run', 'beginner', 'NGN', :'enrolment') as inv1 \gset
select ok(:'inv1' is not null, 'F-AC: the Finance Officer issues a level invoice (D12)');
select is((select number from finance.invoices where id = :'inv1'),
          'INV-' || finance.fiscal_year()::text || '-000001',
          'F-AC: the invoice number is gap-free from 000001 (CF7)');
select is((select total from finance.invoices where id = :'inv1'), 50000::numeric,
          'F-AC: the invoice snapshots the fee line at 50,000 (D82)');
select is((select count(*)::int from finance.invoice_lines where invoice_id = :'inv1'), 1,
          'F-AC: the invoice carries its fee line (D12)');

select finance.create_invoice(:'s2', :'run', 'intermediate', 'NGN', :'direct_enrolment') as inv2 \gset
select is((select number from finance.invoices where id = :'inv2'),
          'INV-' || finance.fiscal_year()::text || '-000002',
          'F-AC: the next invoice takes the next number (CF7)');

select throws_ok(
  format('select finance.create_invoice(%L, %L, %L, %L, %L)', :'s2', :'run', 'beginner', 'NGN',
         :'direct_enrolment'),
  '23514', null, 'F-AC: a direct entrant has no Beginner line (D10)');

select throws_ok(
  format('select finance.create_invoice(%L, %L, %L)', :'s3', :'run', 'beginner'),
  '42501', null, 'F-AC: no invoice without an enrolled second factor (D103)');

select finance.record_payment(:'inv1', 'paystack', 'f2-ref-1', 50000, 'NGN') as pay1 \gset
select ok(:'pay1' is not null, 'F-AC: a confirmed gateway payment is recorded (D85)');
select is((select status from finance.invoices where id = :'inv1'), 'paid'::finance.invoice_status,
          'F-AC: a paid invoice closes (D12)');
select is((select number from finance.receipts where payment_id = :'pay1'),
          'RCP-' || finance.fiscal_year()::text || '-000001',
          'F-AC: every confirmed payment produces a receipt (CF7)');
select tests.login(:'s1');
select is((select access from catalogue.student_level_progress
            where student_id = :'s1' and level_run_id = :'run'),
          'fee_cleared'::catalogue.access_state,
          'F-AC: the payment sets fee_cleared in group B (D12)');
select tests.login(:'fin');

select throws_ok(
  format('select finance.record_payment(%L, %L, %L, %s, %L)', :'inv2', 'paystack', 'f2-ref-under',
         40000, 'NGN'),
  '23514', null, 'F-AC: a payment below the invoice total is refused (CF7)');

select is(finance.record_payment(:'inv1', 'paystack', 'f2-ref-1', 50000, 'NGN'), :'pay1'::uuid,
          'F-AC: a repeated gateway reference is the same payment (CF7)');
select is((select count(*)::int from finance.payments where gateway_ref = 'f2-ref-1'), 1,
          'F-AC: a duplicate event never creates a second payment (CF7)');

select throws_ok(
  format('select finance.ingest_gateway_event(%L, %L, false, %L)', 'paystack', 'f2-evt-bad',
         '{"type":"charge.success"}'),
  '42501', null, 'F-AC: an event without a valid signature is refused (CF7)');

select finance.record_payment(:'inv2', 'paystack', 'f2-ref-2', 50000, 'NGN', 'card', false) as pay2 \gset
select finance.ingest_gateway_event('paystack', 'f2-evt-1', true,
  jsonb_build_object('type', 'charge.success', 'reference', 'f2-ref-2')) as evt \gset
select ok(:'evt' is not null, 'F-AC: a signed event is processed once (CF7)');
select is(finance.ingest_gateway_event('paystack', 'f2-evt-1', true,
          jsonb_build_object('type', 'charge.success', 'reference', 'f2-ref-2')), null::uuid,
          'F-AC: the same event is never processed twice (CF7)');

select finance.submit_manual_proof(:'pay2', 'proof.pdf') as proof \gset
select ok(:'proof' is not null, 'F-AC: a manual transfer proof is uploaded (CF7)');
select finance.verify_manual_proof(:'pay2', true);
select is((select status from finance.payments where id = :'pay2'), 'confirmed'::finance.payment_status,
          'F-AC: a verified proof confirms the payment (CF7)');

select finance.issue_credit_note(:'inv2', 50000, 'Goodwill') as cn \gset
select is((select number from finance.credit_notes where id = :'cn'),
          'CRN-' || finance.fiscal_year()::text || '-000001',
          'F-AC: a credit note is a separate document (CF7)');
select is((select status from finance.invoices where id = :'inv2'), 'credited'::finance.invoice_status,
          'F-AC: a full credit note credits the invoice (CF7)');

-- D53: the refund band, the refund receipt and the original method.
select is(finance.refund_percent(:'pay1'), 100::numeric,
          'F-AC: a refund before the level starts is 100 percent (D53)');
select finance.approve_refund(:'pay1', 'Student withdrew before the start') as refund \gset
select is((select amount from finance.refunds where id = :'refund'), 50000::numeric,
          'F-AC: the refund returns the amount paid (D53)');
select finance.pay_refund(:'refund') as refund_receipt \gset
select ok(:'refund_receipt' like 'REF-%', 'F-AC: a paid refund carries a refund receipt (D53)');
select is((select status from finance.payments where id = :'pay1'), 'refunded'::finance.payment_status,
          'F-AC: a full refund marks the payment refunded (D53)');

select finance.open_dispute(:'pay2') as dispute \gset
select is((select status from finance.payments where id = :'pay2'), 'disputed'::finance.payment_status,
          'F-AC: a chargeback opens a dispute case (CF7)');
select finance.resolve_dispute(:'dispute', 'lost');
select tests.login(:'s2');
select is((select access from catalogue.student_level_progress
            where student_id = :'s2' and level_run_id = :'run'),
          'restricted'::catalogue.access_state,
          'F-AC: a lost dispute restricts the unpaid level (CF7)');
select tests.login(:'fin');

select finance.record_settlement('paystack', current_date, 1);
select is(finance.reconcile_day(current_date), 1,
          'F-AC: a settlement mismatch opens a reconciliation case (CF7)');

select throws_ok(format('select finance.void_invoice(%L, %L)', :'inv1', 'Too late'),
                 '23514', null, 'F-AC: a paid invoice is credited, never voided (CF7)');

select * from finish();
rollback;
