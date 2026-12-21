-- F acceptance: refunds, credits, deferment, the repeat fee, scholarships and promotions
-- (D53, D81, D36, CF10, D77).
begin;

select plan(39);

select tests.mk_staff('f3-ad@example.com', 'AcademicDirector') as ad,
       tests.mk_staff('f3-fin@example.com', 'FinanceOfficer') as fin,
       tests.mk_staff('f3-ao@example.com', 'AdmissionOfficer') as ao,
       tests.mk_staff('f3-pl@example.com', 'ProgrammeLead', 'Domain',
                      (select id from core.org_units where unit_type = 'Domain' and code = 'CLS')) as pl,
       tests.mk_staff('f3-reg@example.com', 'Registrar') as reg
\gset

-- D90: one person may hold several roles; the Scholarship Committee needs Finance, a Lead and Admissions.
insert into core.role_assignments (user_id, role_type, org_unit_type, org_unit_id, scope_start_date, status)
values (:'ao', 'FinanceOfficer', 'Academy', tests.academy_id(), current_date - 1, 'active');

select p.id as programme
  from catalogue.programmes p
  join catalogue.programme_families f on f.id = p.family_id
 where f.code = 'CLS-04'
\gset

select tests.mk_run(:'ad', :'reg', :'programme', tests.monday_after(70)) as run \gset
select c.intake_id as intake from catalogue.level_runs r
  join catalogue.cohorts c on c.id = r.cohort_id where r.id = :'run' \gset

select tests.mk_student('f3-s1@example.com', :'run') as s1 \gset
select tests.mk_student('f3-s2@example.com', :'run') as s2 \gset
select tests.mk_profile('f3-s3@example.com', 'student', 'active') as s3 \gset

insert into admissions.persons (student_id, user_id, full_name, country_code)
values ('ISO-F3-1', :'s1', 'Refund One', 'NG'), ('ISO-F3-2', :'s2', 'Refund Two', 'NG');

insert into admissions.enrolments (person_id, programme_id, admission_number, intake_year, entry_route, level_run_id)
values ('ISO-F3-1', :'programme', 'ISO-F3-A-0001', extract(year from current_date)::int, 'standard', :'run')
returning id as enrolment \gset

select tests.login(:'fin');
select finance.create_invoice(:'s1', :'run', 'beginner', 'NGN', :'enrolment', null, null, 'GB') as inv1 \gset
select finance.record_payment(:'inv1', 'paystack', 'f3-ref-1', 50000, 'NGN') as pay1 \gset

-- D53: the bands, measured from the level start.
select is(finance.refund_percent(:'pay1'), 100::numeric,
          'F-AC: a refund before the level starts is 100 percent (D53)');
select is(finance.refund_percent(:'pay1',
            (select starts_on + 3 from catalogue.level_runs where id = :'run')), 50::numeric,
          'F-AC: a refund in the first two weeks is 50 percent (D53)');
select is(finance.refund_percent(:'pay1',
            (select starts_on + 30 from catalogue.level_runs where id = :'run')), 0::numeric,
          'F-AC: after two weeks there is no refund (D53)');

-- D78: the longer of the Academy band and the buyer country's legal minimum.
select finance.set_country_rule('GB', true, 0, 365, 'Cooling-off one year');
select is(finance.refund_percent(:'pay1',
            (select starts_on + 30 from catalogue.level_runs where id = :'run')), 100::numeric,
          'F-AC: the buyer country cooling-off period wins when it is longer (D78)');

select finance.approve_refund(:'pay1', 'Cooling off') as refund \gset
select is((select band from finance.refunds where id = :'refund'), 'full'::finance.refund_band,
          'F-AC: the approved refund carries its band (D53)');
select finance.pay_refund(:'refund') as refund_ref \gset
select ok(:'refund_ref' like 'REF-%', 'F-AC: a paid refund carries a refund receipt (D53)');

-- The credit ledger (D81, D77).
select tests.login(:'fin');
select finance.issue_credit(:'s1', 'duplicate_payment', 10000, 'Duplicate card payment') as c1 \gset
select ok(:'c1' is not null, 'F-AC: a duplicate payment is credited (CF7)');

select finance.create_invoice(:'s1', :'run', 'intermediate', 'NGN') as inv2 \gset
select is(finance.apply_credit(:'inv2', :'c1'), 10000::numeric,
          'F-AC: a credit reduces the next invoice (D77)');
select is((select total from finance.invoices where id = :'inv2'), 40000::numeric,
          'F-AC: the invoice total falls by the credit (D77)');
select throws_ok(format('select finance.apply_credit(%L, %L)', :'inv2', :'c1'),
                 '23514', null, 'F-AC: a credit is applied once (D77)');

select finance.issue_credit(:'s2', 'gift', 5000, 'Gift credit') as c2 \gset
select throws_ok(format('select finance.apply_credit(%L, %L)', :'inv2', :'c2'),
                 '42501', null, 'F-AC: a credit is not transferable (D77)');

-- CF10: a promotion above 20 percent needs the Academic Director.
select throws_ok(
  format('select finance.create_promotion(%L, %L, %s, %L)', 'OPEN30', 'percent', 30, 'academy'),
  '42501', null, 'F-AC: a promotion above 20 percent needs the Academic Director (CF10)');

select tests.login(:'ad');
select finance.create_promotion('OPEN30', 'percent', 30, 'academy') as promo \gset
select ok(:'promo' is not null, 'F-AC: the Academic Director approves the promotion (CF10)');

select tests.login(:'fin');
select is(finance.redeem_promotion(:'inv2', 'OPEN30'), 15000::numeric,
          'F-AC: a promotion reduces what the student pays (CF10)');
select is((select total from finance.invoices where id = :'inv2'), 25000::numeric,
          'F-AC: the promotion never changes the fee line, only the total (CF10)');

select finance.issue_credit(:'s1', 'referral', 5000, 'Referral') as c3 \gset
select throws_ok(format('select finance.apply_credit(%L, %L)', :'inv2', :'c3'),
                 '23514', null, 'F-AC: a referral credit does not stack with a promotion (D77)');

-- D53: one deferment per programme, between levels only.
select tests.logout();
update catalogue.student_level_progress set result = 'passed', status = 'completed'
 where student_id = :'s2' and level_run_id = :'run';
select tests.login(:'fin');
select ok(finance.request_deferment(:'s2', :'programme', :'intake', :'run') is not null,
          'F-AC: a student defers once to the next intake (D53)');
select throws_ok(format('select finance.request_deferment(%L, %L, %L, %L)',
                        :'s2', :'programme', :'intake', :'run'),
                 '23505', null, 'F-AC: one deferment per programme (D53)');
select throws_ok(format('select finance.request_deferment(%L, %L, %L, %L)',
                        :'s1', :'programme', :'intake', :'run'),
                 '23514', null, 'F-AC: a deferment happens between levels, not inside one (D53)');
select is(finance.request_deferment(:'s1', :'programme', :'intake', null, true), null::uuid,
          'F-AC: a consolidation deferral does not use the one deferment (D94)');

-- D81: half the level fee, with a paid next-level installment carried as a credit.
select finance.create_invoice(:'s2', :'run', 'intermediate', 'NGN') as inv3 \gset
select finance.record_payment(:'inv3', 'paystack', 'f3-ref-3', 50000, 'NGN') as pay3 \gset
select finance.charge_repeat_fee(:'s2', :'run', :'inv3') as repeat \gset
select is((select amount from finance.repeat_fees where id = :'repeat'), 25000::numeric,
          'F-AC: the repeat fee is half the level fee (D81)');
select is((select source from finance.credits where id =
            (select credited_from from finance.repeat_fees where id = :'repeat')),
          'provisional_fail'::finance.credit_source,
          'F-AC: a paid next-level installment is carried as a credit (D81)');

select finance.hold_as_leave_credit(:'inv1') as leave_credit \gset
select is((select source from finance.credits where id = :'leave_credit'), 'leave'::finance.credit_source,
          'F-AC: on leave the paid installment is held as credit (C)');

-- D36: the four-step scholarship chain and the threshold.
select tests.login(:'s1');
select finance.apply_scholarship(:'s1', 'need', 80000) as sch \gset
select ok(:'sch' is not null, 'F-AC: a student applies for a need-based scholarship (D36)');

select throws_ok(format('select finance.review_scholarship(%L, %L, %L)', :'sch', 'finance', 'approved'),
                 '23514', null, 'F-AC: the chain runs in order, admission first (D36)');

select tests.login(:'ao');
select finance.review_scholarship(:'sch', 'admission', 'approved', 'Documents complete');
select ok(true, 'F-AC: the Admission Officer receives the application (D36)');

select tests.login(:'fin');
select finance.review_scholarship(:'sch', 'finance', 'approved', 'Within budget');
select ok(true, 'F-AC: the Finance Officer reviews feasibility (D36)');

select throws_ok(format('select finance.review_scholarship(%L, %L, %L)', :'sch', 'committee', 'approved'),
                 '42501', null, 'F-AC: only the Scholarship Committee decides (D79)');

select tests.login(:'ad');
select finance.convene_scholarship_panel(:'sch', array[:'pl', :'ao']::uuid[]) as panel \gset
select ok(:'panel' is not null, 'F-AC: the Academic Director convenes the Scholarship Committee (D79)');

select tests.login(:'pl');
select finance.review_scholarship(:'sch', 'committee', 'approved', 'Merit and need');
select ok(true, 'F-AC: the Committee decides the award (D36)');

select tests.login(:'ad');
select finance.review_scholarship(:'sch', 'director', 'approved', 'Ratified');
select is((select status from finance.scholarships where id = :'sch'), 'decided'::finance.scholarship_status,
          'F-AC: the Academic Director ratifies the award (D36)');
select is((select personal_approval from finance.scholarships where id = :'sch'), true,
          'F-AC: an award above 75,000 carries personal approval (D36)');

select tests.login(:'fin');
select is(finance.scholarship_for(:'s1', :'intake'), 80000::numeric,
          'F-AC: the approved award is available to the invoice (D36)');
select finance.create_invoice(:'s1', :'run', 'advanced', 'NGN') as inv4 \gset
select is((select total from finance.invoices where id = :'inv4'), 0::numeric,
          'F-AC: the award reduces the invoice automatically and never below zero (D36)');

select tests.login(:'ad');
select throws_ok(format('select finance.ratify_scholarships(%L)', :'intake'),
                 '23514', null, 'F-AC: awards above 10 percent of fee revenue need a raised budget (D36)');
select is(finance.ratify_scholarships(:'intake', true), 1,
          'F-AC: the Academic Director may raise the budget and ratify the batch (D36)');

select tests.logout();
insert into assessment.results (student_id, level_run_id, programme_id, level, band, status)
values (:'s1', :'run', :'programme', 'beginner', 'fail', 'published');
select throws_ok(format('select finance.renew_scholarship(%L)', :'sch'),
                 '23514', null, 'F-AC: a scholarship stops when the previous level is failed (D36)');

select is(finance.group_rate(5), 5::numeric, 'F-AC: 5 to 9 seats take 5 percent off (CF10)');
select is(finance.group_rate(10), 10::numeric, 'F-AC: 10 or more seats take 10 percent off (CF10)');

select * from finish();
rollback;
