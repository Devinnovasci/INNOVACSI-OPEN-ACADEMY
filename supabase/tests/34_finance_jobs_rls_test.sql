-- F acceptance: the scheduled jobs are idempotent and every finance table is default deny (Pack S3, S7).
begin;

select plan(23);

select tests.mk_staff('f5-ad@example.com', 'AcademicDirector') as ad,
       tests.mk_staff('f5-fin@example.com', 'FinanceOfficer') as fin,
       tests.mk_staff('f5-reg@example.com', 'Registrar') as reg
\gset

select p.id as programme
  from catalogue.programmes p
  join catalogue.programme_families f on f.id = p.family_id
 where f.code = 'CLS-04'
\gset

select tests.mk_run(:'ad', :'reg', :'programme', tests.monday_after(70)) as run \gset
select tests.mk_student('f5-s1@example.com', :'run') as s1 \gset
select tests.mk_student('f5-s2@example.com', :'run') as s2 \gset
select tests.mk_instructor('f5-ins@example.com') as ins \gset

insert into admissions.persons (student_id, user_id, full_name, country_code)
values ('ISO-F5-1', :'s1', 'Job One', 'NG'), ('ISO-F5-2', :'s2', 'Job Two', 'NG');
insert into admissions.applications (person_id, user_id, programme_id, level_run_id, status)
values ('ISO-F5-2', :'s2', :'programme', :'run', 'submitted');

-- Pack S7: every job is registered with its group and schedule.
select is((select count(*)::int from ops.jobs where owner_group = 'F'), 10,
          'F-AC: the ten finance jobs are registered (Pack S7)');

select tests.login(:'fin');

select finance.issue_credit(:'s1', 'gift', 5000, 'Gift') as credit \gset
select tests.logout();
update finance.credits set expires_at = now() - interval '1 day' where id = :'credit';
select tests.login(:'fin');
select is(finance.job_credit_expiry(), 1, 'F-AC: an expired credit is expired by the job (D77)');
select is(finance.job_credit_expiry(), 0, 'F-AC: the job is idempotent (Pack S7)');

select finance.create_invoice(:'s1', :'run', 'beginner', 'NGN') as inv1 \gset
select tests.logout();
update finance.invoices set due_on = current_date + 7 where id = :'inv1';
select tests.login(:'fin');
select is(finance.job_invoice_reminders(), 1, 'F-AC: the reminder job finds the invoice due in 7 days (D12)');
select ok(exists (select 1 from ops.tasks where source = 'finance_invoice_reminders'),
          'F-AC: a reminder is raised as a task (D12)');

select tests.logout();
update finance.invoices set due_on = current_date - 10 where id = :'inv1';
select tests.login(:'fin');
select is(finance.job_access_restriction(), 1,
          'F-AC: the job reports an invoice 3 days past due (D12)');

select finance.create_payable(:'ins', 'marking', :'run', null, 4, current_date) as payable \gset
select is(finance.job_payables_due(), 1, 'F-AC: the job reports a payable due today (D13)');
select is(finance.job_margin_report(), 1, 'F-AC: the margin job refreshes each run (D74)');

select finance.record_payment(:'inv1', 'paystack', 'f5-ref-1', 50000, 'NGN') as pay1 \gset
select finance.create_invoice(:'s2', :'run', 'beginner', 'NGN') as inv2 \gset
select finance.record_payment(:'inv2', 'paystack', 'f5-ref-2', 50000, 'NGN') as pay2 \gset
select tests.logout();
update finance.payments set paid_at = now() - interval '30 days' where id in (:'pay1', :'pay2');
select tests.login(:'fin');

select tests.login(:'s1');
select finance.register_referral(:'s1', :'s2', 'FRIEND') as referral \gset
select tests.login(:'fin');
select is(finance.job_referral_release(), 1,
          'F-AC: the referral credit is released after the refund window (D77)');
select is((select source from finance.credits where id =
            (select credit_id from finance.referrals where id = :'referral')),
          'referral'::finance.credit_source,
          'F-AC: the released credit is a referral credit (D77)');

select finance.record_settlement('paystack', current_date - 1, 1);
select is(finance.job_reconcile_daily(), 1, 'F-AC: the daily reconciliation finds the mismatch (CF7)');

select finance.record_payment(:'inv1', 'paystack', 'f5-ref-pending', 50000, 'NGN', 'manual_transfer', false) as pending \gset
select tests.logout();
update finance.payments set created_at = now() - interval '30 minutes' where id = :'pending';
select tests.login(:'fin');
select is(finance.job_gateway_poll(), 1, 'F-AC: an unconfirmed payment is found by the polling job (CF7)');
select ok(exists (select 1 from ops.tasks where source = 'finance_gateway_poll'),
          'F-AC: the polling job raises a task (CF7)');

select ok(finance.job_accounting_export() > 0, 'F-AC: the monthly export runs (CF22)');
select is(finance.job_scholarship_budget(), 0, 'F-AC: the scholarship job runs with no award (D36)');

-- Pack S3: a student sees only their own money, and nobody writes without a function.
select tests.login(:'s1');
select is((select count(*)::int from finance.invoices), 1,
          'F-AC: a student sees only their own invoice (Pack S3)');
select is((select count(*)::int from finance.invoices where id = :'inv2'), 0,
          'F-AC: another student''s invoice is invisible (Pack S3)');
select is((select count(*)::int from finance.payments), 2,
          'F-AC: a student sees only their own payments (Pack S3)');
select throws_ok('insert into finance.invoices (student_id, level, currency, total) values (gen_random_uuid(), ''beginner'', ''NGN'', 1)',
                 '42501', null, 'F-AC: a student cannot write an invoice (Pack S3)');

select is((select count(*)::int from finance.gateway_events), 0,
          'F-AC: the gateway log is closed to a student (Pack S3)');

select tests.login(:'fin');
select is((select count(*)::int from finance.invoices), 2,
          'F-AC: Finance sees every invoice (Pack S3)');

select tests.logout();
select set_config('role', 'anon', true);
select ok((select count(*) from finance.fee_lines) >= 3,
          'F-AC: the fee schedule is readable before signing in (D82)');
select throws_ok('select count(*) from finance.invoices', '42501', null,
                 'F-AC: an anonymous visitor has no access to invoices (Pack S3)');
reset role;

select * from finish();
rollback;
