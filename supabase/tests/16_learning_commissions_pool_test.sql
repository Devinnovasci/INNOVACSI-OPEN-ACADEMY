-- D acceptance: build commissioning (D104) and the pool (CF8).
begin;

select plan(17);

select tests.mk_staff('e-ad@example.com', 'AcademicDirector') as ad,
       tests.mk_staff('e-pl@example.com', 'ProgrammeLead', 'Domain',
                      (select id from core.org_units where unit_type = 'Domain' and code = 'CLS')) as pl,
       tests.mk_staff('e-cql@example.com', 'CurriculumQualityLead') as cql,
       tests.mk_staff('e-ao@example.com', 'AdmissionOfficer') as ao,
       tests.mk_staff('e-fin@example.com', 'FinanceOfficer') as fin,
       tests.mk_staff('e-reg@example.com', 'Registrar') as reg,
       tests.mk_instructor('e-ins1@example.com') as ins1,
       tests.mk_instructor('e-ins2@example.com') as ins2
\gset

select p.id as programme from catalogue.programmes p
  join catalogue.programme_families f on f.id = p.family_id where f.code = 'CLS-02' \gset
select p.id as other_programme from catalogue.programmes p
  join catalogue.programme_families f on f.id = p.family_id where f.code = 'CMS-01' \gset
select id as beginner from catalogue.levels where programme_id = :'programme' and level = 'beginner' \gset
select id as other_beginner from catalogue.levels where programme_id = :'other_programme' and level = 'beginner' \gset

-- An earlier run for one family and a later run for another fix the order of builds (D104).
select tests.mk_run(:'ad', :'reg', :'programme', tests.monday_after(70), 'beginner') as early_run \gset
select tests.mk_run(:'ad', :'reg', :'other_programme', tests.monday_after(280), 'beginner') as late_run \gset

select tests.login(:'cql');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'cql', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select catalogue.upsert_course('CLS-02-E1', 'Foundations of Biology', 20, 'draft') as e1 \gset
select catalogue.upsert_course('CMS-01-E2', 'Quantum Foundations', 20, 'draft') as e2 \gset
select catalogue.attach_course(:'e1', :'beginner');
select catalogue.attach_course(:'e2', :'other_beginner');

-- ins1 is vetted, onboarded and qualified for the first course through the pool (CF8).
select tests.mk_onboarded_instructor(:'ins1',
         (select id from core.org_units where unit_type = 'Domain' and code = 'CLS'),
         :'e1', :'ao', :'pl', :'cql') as ins1_pool \gset

-- The pool ------------------------------------------------------------------------
select tests.login(:'ins2');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'ins2', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select learning.apply_to_pool((select id from core.org_units where unit_type = 'Domain' and code = 'CLS'),
                              'instructor', 'cv-2', 'certs-2', 'refs-2', 'sample-2', true,
                              'BSc', 1, false) as thin_app \gset

select tests.login(:'ao');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'ao', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select learning.check_pool_identity(:'thin_app');

select tests.login(:'pl');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'pl', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select throws_ok(
  format('select learning.decide_pool_application(%L, %L, array[%L]::uuid[])', :'thin_app', 'approved', :'e1'),
  '23514', null,
  'D-AC-05: an applicant below the minimum standard is refused (CF8)');

-- Qualification for the second course ---------------------------------------------
select tests.login(:'pl');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'pl', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select learning.approve_qualification(:'ins1', :'e2');
select tests.login(:'cql');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'cql', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select learning.approve_qualification(:'ins1', :'e2');

-- Commissioning -------------------------------------------------------------------
select tests.login(:'pl');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'pl', 'role', 'authenticated', 'aal', 'aal2')::text, true);

select throws_ok(
  format('select learning.commission_build(%L, %L, %L)', :'e2', :'ins2', current_date + 90),
  '42501', null,
  'D-AC-03: a build is commissioned only for a course on the person''s qualified list (D89)');

select throws_ok(
  format('select learning.commission_build(%L, %L, %L)', :'e2', :'ins1', current_date + 90),
  '23514', null,
  'D-AC-02: builds are commissioned in the order of their first run (D104)');

select learning.commission_build(:'e1', :'ins1', current_date + 60) as comm1 \gset
select learning.commission_build(:'e2', :'ins1', current_date + 150) as comm2 \gset
select is((select status from learning.commissions where id = :'comm1'), 'commissioned'::learning.commission_status,
  'D-AC-02: a commission needs no run approval and creates no teaching duty (D104)');

select throws_ok(
  format('select learning.start_build(%L, %L)', :'comm1', 'contract-1'),
  '23514', null,
  'D-AC-02: work does not start before the Finance Officer approves the budget (D104)');

select tests.login(:'fin');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'fin', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select learning.approve_build_budget(:'comm1');
select is((select budget_amount from learning.commissions where id = :'comm1'), 50000::numeric,
  'D-AC-02: the budget is the 50,000 build fee held as data (D88)');

select tests.login(:'pl');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'pl', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select throws_ok(
  format('select learning.start_build(%L, %L)', :'comm1', '  '),
  '23514', null,
  'D-AC-02: the contract is signed before work starts (§19A)');
select learning.start_build(:'comm1', 'contract-1');
select is((select status from learning.commissions where id = :'comm1'), 'building'::learning.commission_status,
  'D-AC-02: with budget and contract the build is under way');

-- The fee -------------------------------------------------------------------------
select is(learning.commission_fee_due(:'comm1'), false,
  'D-AC-02: the fee is not due before the course''s first successful run (D88)');
select tests.logout();
update catalogue.level_runs set run_status = 'completed' where id = :'early_run';
select tests.login(:'pl');
select is(learning.commission_fee_due(:'comm1'), true,
  'D-AC-02: the fee is due after the first successful run (D104)');
select is(learning.job_build_fees(), 1,
  'D-AC-02: the job emits commission.payable once for F to pay (D104)');
select is(learning.job_build_fees(), 0,
  'D-AC-02: the job is idempotent and does not pay twice (Pack S7)');

-- A postponed run leaves the build and its fee standing (D104, D94).
select tests.logout();
update catalogue.level_runs set run_status = 'postponed' where id = :'late_run';
select tests.login(:'pl');
select is((select count(*) from learning.commissions where id = :'comm2'), 1::bigint,
  'D-AC-02: a postponed run leaves the build and its fee standing (D104)');

-- The scarcity premium ------------------------------------------------------------
select throws_ok(
  format('select learning.request_scarcity_premium(%L, 60)', :'e1'),
  '23514', null,
  'D-AC-03: the scarcity premium may add at most 50% (§9)');
select learning.request_scarcity_premium(:'e1', 25);
select tests.login(:'fin');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'fin', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select learning.approve_scarcity_premium(:'e1');
select is((select scarcity_approved_by is not null from learning.commissions where course_id = :'e1'), true,
  'D-AC-03: the Finance Officer approves the premium and it is logged (§9)');

-- The bench -----------------------------------------------------------------------
select tests.login(:'pl');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'pl', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select learning.record_probation(
  (select id from learning.pool_members where person_id = :'ins1' and role = 'instructor'), 3.2, true);
select is((select status from learning.pool_members where person_id = :'ins1' and role = 'instructor'),
          'left'::learning.pool_status,
  'D-AC-05: an evaluation below 3.5 takes a person off the bench until cleared (CF8, D89)');

select is(learning.instructor_upheld_complaint(:'ins1'), false,
  'CF12: no upheld complaint is recorded for this instructor');

select * from finish();
rollback;
