-- F acceptance: the fee schedule, its versions, scope precedence, the price lock, USD and country rules
-- (D12, D82, D91, D78).
begin;

select plan(27);

select tests.mk_staff('f1-ad@example.com', 'AcademicDirector') as ad,
       tests.mk_staff('f1-fin@example.com', 'FinanceOfficer') as fin,
       tests.mk_staff('f1-reg@example.com', 'Registrar') as reg
\gset

select p.id as programme, p.family_id as family, f.domain_id as domain
  from catalogue.programmes p
  join catalogue.programme_families f on f.id = p.family_id
 where f.code = 'CLS-04'
\gset

select tests.mk_run(:'ad', :'reg', :'programme', tests.monday_after(70)) as run \gset
select c.intake_id as intake from catalogue.level_runs r
  join catalogue.cohorts c on c.id = r.cohort_id where r.id = :'run' \gset

select tests.mk_profile('f1-s1@example.com', 'student', 'active') as s1 \gset
select tests.mk_profile('f1-s2@example.com', 'student', 'active') as s2 \gset

insert into admissions.persons (student_id, user_id, full_name, country_code)
values ('ISO-F1-1', :'s1', 'Fee Test One', 'NG'), ('ISO-F1-2', :'s2', 'Fee Test Two', 'NG');

insert into admissions.enrolments (person_id, programme_id, admission_number, intake_year, entry_route, level_run_id)
values ('ISO-F1-1', :'programme', 'ISO-F1-A-0001', extract(year from current_date)::int, 'standard', :'run')
returning id as enrolment \gset

insert into admissions.enrolments (person_id, programme_id, admission_number, intake_year, entry_route, level_run_id)
values ('ISO-F1-2', :'programme', 'ISO-F1-A-0002', extract(year from current_date)::int, 'direct_entry', :'run')
returning id as direct_enrolment \gset

-- The launch schedule: three level lines of 50,000 naira, and 60 dollars for a student abroad.
select is((select count(*)::int from finance.fee_schedule(:'programme', :'intake')), 3,
          'F-AC: the programme fee is three level lines (D12)');
select is((select sum(amount) from finance.fee_schedule(:'programme', :'intake')), 150000::numeric,
          'F-AC: three levels at 50,000 make 150,000 per programme (D82)');
select is(finance.level_fee(:'programme', 'beginner', :'intake'), 50000::numeric,
          'F-AC: the naira fee is 50,000 per level (D12)');
select is(finance.level_fee(:'programme', 'advanced', :'intake', 'USD'), 60::numeric,
          'F-AC: a fixed USD price is charged in dollars (D91)');

-- The price lock is taken before any change (D82).
select finance.lock_price(:'enrolment') as lock \gset
select is((:'lock'::jsonb ->> 'beginner')::numeric, 50000::numeric,
          'F-AC: admission locks the three level fees (D82)');
select is((select count(*)::int from finance.price_locks where enrolment_id = :'enrolment'), 3,
          'F-AC: three levels are locked for a standard entrant (D82)');

select finance.lock_price(:'direct_enrolment') as dlock \gset
select is((select count(*)::int from finance.price_locks where enrolment_id = :'direct_enrolment'), 2,
          'F-AC: a direct entrant locks two levels and pays no Beginner line (D10)');

select tests.login(:'fin');

select finance.set_fee_line('family', :'family', 'beginner', null, 'NGN', 45000, current_date,
                            'Family rate at launch') as fam_line \gset
select ok(:'fam_line' is not null, 'F-AC: a fee change adds a new line (D82)');
select is(finance.level_fee(:'programme', 'beginner', :'intake'), 45000::numeric,
          'F-AC: the most specific rule wins over the Academy line (D82)');
select is((select max(version_no) from finance.fee_lines
            where scope_type = 'family' and scope_id = :'family' and currency = 'NGN'),
          1, 'F-AC: a new scope starts at version 1 (D82)');
select is(finance.locked_fee(:'enrolment', 'beginner'), 50000::numeric,
          'F-AC: the price lock holds for an admitted student (D82)');

select throws_ok(
  format('select finance.set_fee_line(%L, %L, %L, null, %L, %s, current_date, %L)',
         'family', :'family', 'beginner', 'NGN', 60000, 'A big rise'),
  '42501', null,
  'F-AC: a change above 20 percent needs the Academic Director (D82)');

select tests.login(:'ad');
select finance.set_fee_line('family', :'family', 'beginner', null, 'NGN', 60000, current_date,
                            'Approved family rate') as ad_line \gset
select ok(:'ad_line' is not null, 'F-AC: the Academic Director approves a change above the threshold (D82)');
select is(finance.level_fee(:'programme', 'beginner', :'intake'), 60000::numeric,
          'F-AC: the approved change is in force (D82)');
select is((select max(version_no) from finance.fee_lines
            where scope_type = 'family' and scope_id = :'family' and currency = 'NGN'),
          2, 'F-AC: the second change is version 2 (D82)');
select is((select count(*)::int from finance.fee_lines
            where scope_type = 'family' and scope_id = :'family' and currency = 'NGN'),
          2, 'F-AC: old versions are kept (D82)');

select tests.login(:'fin');
select finance.set_fee_line('level', null, 'beginner', null, 'NGN', 55000, current_date,
                            'Academy-wide level rate') as lvl_line \gset
select is(finance.level_fee(:'programme', 'beginner', :'intake'), 55000::numeric,
          'F-AC: a level line beats a family line (D82)');

select finance.set_fee_line('intake', :'intake', 'beginner', :'intake', 'NGN', 48000, current_date,
                            'Intake rate') as int_line \gset
select is(finance.level_fee(:'programme', 'beginner', :'intake'), 48000::numeric,
          'F-AC: an intake line beats a level line (D82)');

select finance.set_fee_line('intake', :'intake', 'beginner', :'intake', 'NGN', 52000,
                            current_date + 30, 'Next intake rate') as future_line \gset
select is(finance.level_fee(:'programme', 'beginner', :'intake'), 48000::numeric,
          'F-AC: a change applies from its effective date, not before (D82)');
select is(finance.level_fee(:'programme', 'beginner', :'intake', 'NGN', current_date + 30), 52000::numeric,
          'F-AC: the change is in force on its effective date (D82)');

select is(finance.level_fee(:'programme', 'beginner', :'intake', 'USD'), 60::numeric,
          'F-AC: a naira change never moves the fixed USD price (D91)');

select finance.set_exchange_rate('EUR', 1600, current_date) as rate \gset
select ok(:'rate' is not null, 'F-AC: the Finance Officer sets an exchange rate (D82)');
select is(finance.level_fee(:'programme', 'beginner', :'intake', 'EUR'), 30::numeric,
          'F-AC: a currency without a fixed price is the naira conversion (D82)');

select is(finance.country_allowed('NG'), true, 'F-AC: paid enrolment is open everywhere by default (D78)');
select finance.set_country_rule('NG', false, 14, 7, 'Legal advice') as closed;
select is(finance.country_allowed('NG'), false,
          'F-AC: the Finance Officer may close a country after legal advice (D78)');

select tests.login(:'s1');
select finance.accept_terms('refund', '2026-12-20') as terms \gset
select ok(:'terms' is not null, 'F-AC: the refund terms are accepted before payment (D78)');
select finance.accept_terms('refund', '2026-12-20');
select is((select count(*)::int from finance.terms_acceptances
            where user_id = :'s1' and kind = 'refund'), 1,
          'F-AC: accepting the same terms twice records one acceptance (D78)');

select * from finish();
rollback;
