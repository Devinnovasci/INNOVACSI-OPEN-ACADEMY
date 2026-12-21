-- F acceptance: the rate card, payables, two-signature payouts, contracts, costs and the margin (D13, D74, D87, CF7).
begin;

select plan(25);

select tests.mk_staff('f4-ad@example.com', 'AcademicDirector') as ad,
       tests.mk_staff('f4-fin@example.com', 'FinanceOfficer') as fin,
       tests.mk_staff('f4-reg@example.com', 'Registrar') as reg
\gset

select p.id as programme
  from catalogue.programmes p
  join catalogue.programme_families f on f.id = p.family_id
 where f.code = 'CLS-04'
\gset

select tests.mk_run(:'ad', :'reg', :'programme', tests.monday_after(70)) as run1 \gset
select tests.mk_run(:'ad', :'reg', :'programme', tests.monday_after(140)) as run2 \gset

select tests.mk_instructor('f4-ins@example.com') as ins \gset
select tests.mk_course('F4-101') as course \gset

select tests.mk_student('f4-a1@example.com', :'run1') as s1 \gset
select tests.mk_student('f4-a2@example.com', :'run1');
select tests.mk_student('f4-a3@example.com', :'run1');
select tests.mk_student('f4-a4@example.com', :'run1');
select tests.mk_student('f4-a5@example.com', :'run1');
select tests.mk_student('f4-a6@example.com', :'run1');
select tests.mk_student('f4-a7@example.com', :'run1');
select tests.mk_student('f4-a8@example.com', :'run1');
select tests.mk_student('f4-a9@example.com', :'run1');
select tests.mk_student('f4-a10@example.com', :'run1');

select tests.mk_student('f4-b1@example.com', :'run2');
select tests.mk_student('f4-b2@example.com', :'run2');
select tests.mk_student('f4-b3@example.com', :'run2');
select tests.mk_student('f4-b4@example.com', :'run2');
select tests.mk_student('f4-b5@example.com', :'run2');

-- D13: the rate card is data, and the light mode applies below 8 students.
select is((select base from finance.rate_cards where item = 'instructor'
            order by effective_from desc limit 1), 50000::numeric,
          'F-AC: the instructor base fee is 50,000 (D13)');
select is((select per_student from finance.rate_cards where item = 'instructor'
            order by effective_from desc limit 1), 1000::numeric,
          'F-AC: the instructor earns 1,000 per student (D13)');
select is(finance.payable_amount('teaching', :'run1'), 60000::numeric,
          'F-AC: ten students pay 50,000 plus 1,000 each (D13)');
select is(finance.payable_amount('teaching', :'run2'), 30000::numeric,
          'F-AC: a run under 8 students pays the flat light-mode fee (D74)');
select is(finance.payable_amount('mentor', :'run1'), 45000::numeric,
          'F-AC: a mentor earns 35,000 plus 1,000 per student (D13)');
select is(finance.payable_amount('marking', null, 10), 25000::numeric,
          'F-AC: marking pays 2,500 an item (D13)');
select is(finance.payable_amount('moderation', null, 10), 20000::numeric,
          'F-AC: moderation pays 2,000 a script (D13)');
select is(finance.payable_amount('invigilation', null, 10), 50000::numeric,
          'F-AC: invigilation pays 5,000 a sitting (D13)');
select is(finance.payable_amount('build_fee'), 50000::numeric,
          'F-AC: a course build fee is 50,000 (D88)');
select is(finance.monthly_payroll(), 1490000::numeric,
          'F-AC: the retainers are data and sum to the seeded month (D87)');

select tests.login(:'fin');
select finance.create_payable(:'ins', 'teaching', :'run1') as p1 \gset
select finance.create_payable(:'ins', 'marking', :'run1', :'course', 10) as p2 \gset
select finance.prepare_payout_batch(array[:'p1', :'p2']::uuid[]) as batch \gset
select is((select total from finance.payout_batches where id = :'batch'), 85000::numeric,
          'F-AC: the batch totals its payables (CF7)');

select throws_ok(format('select finance.approve_payout_batch(%L)', :'batch'),
                 '42501', null, 'F-AC: only the Academic Director approves a batch (CF7)');

select tests.login(:'ad');
select finance.approve_payout_batch(:'batch');
select is((select status from finance.payout_batches where id = :'batch'), 'approved'::finance.batch_status,
          'F-AC: the Academic Director approves the batch (CF7)');

select tests.login(:'fin');
select throws_ok(format('select finance.pay_payout_batch(%L)', :'batch'),
                 '23514', null, 'F-AC: no payout before the rail passes Gate L8d (CF7)');

select tests.logout();
update core.settings set value = 'true' where key = 'finance.payout_gate_open';
select tests.login(:'fin');
select finance.pay_payout_batch(:'batch');
select is((select count(*)::int from finance.payables where batch_id = :'batch' and status = 'paid'), 2,
          'F-AC: paying the batch pays every payable in it (CF7)');

select throws_ok(
  format('select finance.record_contract(%L, %L, %L, %L)', :'ins', 'Instructor', 'services', 'v1'),
  '23514', null, 'F-AC: no contract is signed before the accountant advises (Gate L4)');

select tests.logout();
update core.settings set value = 'true' where key = 'finance.contract_gate_open';
select tests.login(:'fin');
select ok(finance.record_contract(:'ins', 'Instructor', 'services', 'v1') is not null,
          'F-AC: the contract is recorded once the gate is open (D13)');

select finance.create_payable(:'ins', 'build_fee', null, :'course') as build \gset
select ok(:'build' is not null, 'F-AC: a course build fee is recorded (D88)');
select throws_ok(format('select finance.create_payable(%L, %L, null, %L)', :'ins', 'build_fee', :'course'),
                 '23505', null, 'F-AC: a course build fee is paid once (D88)');

-- D74: the margin dashboard reads the ledger, never a stored guess.
select finance.refresh_run_cost(:'run1');
select is((select direct_cost from finance.run_costs where level_run_id = :'run1'), 85000::numeric,
          'F-AC: the run direct cost sums its payables (D74)');
select is((select light_mode from finance.run_costs where level_run_id = :'run1'), false,
          'F-AC: a run of ten students is not light mode (D74)');
select finance.refresh_run_cost(:'run1', 100000);
select is((select margin from finance.run_costs where level_run_id = :'run1'), -100000::numeric,
          'F-AC: margin is revenue minus direct cost (D74)');
select is((select count(*)::int from finance.viability() where level_run_id = :'run1'), 1,
          'F-AC: the viability table lists the run (D74)');
select finance.create_invoice(:'s1', :'run1', 'beginner', 'NGN') as inv \gset
select finance.record_payment(:'inv', 'paystack', 'f4-ref-1', 50000, 'NGN');
select ok((select count(*) from finance.accounting_export(current_date)) > 0,
          'F-AC: the accounting export returns the month movements (CF22)');

select tests.login(:'ad');
select throws_ok(format('select * from finance.accounting_export(%L)', current_date),
                 '42501', null, 'F-AC: only Finance runs the accounting export (CF22)');

select * from finish();
rollback;
