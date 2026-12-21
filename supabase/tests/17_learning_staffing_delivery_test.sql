-- D acceptance: staffing on demand (D96) and the load rules (D89).
begin;

select plan(16);

select tests.mk_staff('f-ad@example.com', 'AcademicDirector') as ad,
       tests.mk_staff('f-pl@example.com', 'ProgrammeLead', 'Domain',
                      (select id from core.org_units where unit_type = 'Domain' and code = 'CLS')) as pl,
       tests.mk_staff('f-cql@example.com', 'CurriculumQualityLead') as cql,
       tests.mk_staff('f-ao@example.com', 'AdmissionOfficer') as ao,
       tests.mk_staff('f-reg@example.com', 'Registrar') as reg,
       tests.mk_staff('f-fin@example.com', 'FinanceOfficer') as fin,
       tests.mk_instructor('f-ins1@example.com') as ins1,
       tests.mk_instructor('f-ins2@example.com') as ins2,
       tests.mk_instructor('f-ins3@example.com') as ins3,
       tests.mk_mentor('f-men@example.com') as men
\gset

select p.id as programme from catalogue.programmes p
  join catalogue.programme_families f on f.id = p.family_id where f.code = 'CLS-02' \gset
select id as level from catalogue.levels where programme_id = :'programme' and level = 'beginner' \gset
select id as domain from core.org_units where unit_type = 'Domain' and code = 'CLS' \gset

select tests.mk_run(:'ad', :'reg', :'programme', tests.monday_after(70)) as run \gset
select tests.mk_run(:'ad', :'reg', :'programme', tests.monday_after(140)) as run2 \gset
select tests.mk_run(:'ad', :'reg', :'programme', tests.monday_after(0)) as soon \gset
select tests.mk_run(:'ad', :'reg', :'programme', tests.monday_after(210)) as run3 \gset
select tests.mk_run(:'ad', :'reg', :'programme', tests.monday_after(280)) as run4 \gset
select tests.mk_run(:'ad', :'reg', :'programme', tests.monday_after(350)) as run7 \gset

select tests.login(:'cql');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'cql', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select catalogue.upsert_course('CLS-02-F1', 'Cell Biology', 20, 'draft') as e1 \gset
select catalogue.upsert_course('CLS-02-F2', 'Genetics', 20, 'draft') as e2 \gset
select catalogue.attach_course(:'e1', :'level');
select catalogue.attach_course(:'e2', :'level');

select tests.mk_published_course(:'ins1', :'cql', :'pl', :'ad', :'e1', 20) as v1 \gset
select tests.mk_published_course(:'ins3', :'cql', :'pl', :'ad', :'e2', 20) as v2 \gset

-- ins1 and ins3 are onboarded; ins2 is qualified but has not been onboarded.
select tests.mk_onboarded_instructor(:'ins1', :'domain', :'e1', :'ao', :'pl', :'cql') as pool1 \gset
select tests.mk_onboarded_instructor(:'ins3', :'domain', :'e1', :'ao', :'pl', :'cql') as pool3 \gset
select tests.mk_onboarded_mentor(:'men', :'domain', :'ao', :'pl') as men_pool \gset

select tests.login(:'pl');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'pl', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select learning.approve_qualification(:'ins1', :'e2');
select learning.approve_qualification(:'ins2', :'e1');
select learning.approve_qualification(:'ins2', :'e2');
select learning.approve_qualification(:'ins3', :'e2');
select tests.login(:'cql');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'cql', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select learning.approve_qualification(:'ins1', :'e2');
select learning.approve_qualification(:'ins2', :'e1');
select learning.approve_qualification(:'ins2', :'e2');
select learning.approve_qualification(:'ins3', :'e2');

-- The runs are approved and each has its sections (D95, D96).
select tests.logout();
update catalogue.level_runs set run_status = 'approved'
 where id in (:'run', :'run2', :'soon', :'run3', :'run4', :'run7');
select tests.login(:'reg');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'reg', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select catalogue.create_section(:'run', 'A') as s1 \gset
select catalogue.create_section(:'run', 'B', 30, :'pl', :'fin') as s2 \gset
select catalogue.create_section(:'run2', 'A') as s3 \gset
select catalogue.create_section(:'run2', 'B', 30, :'pl', :'fin') as s4 \gset
select catalogue.create_section(:'soon', 'A') as s5 \gset
select catalogue.create_section(:'run4', 'A') as s6 \gset
select catalogue.create_section(:'run7', 'A') as s7 \gset

select tests.login(:'pl');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'pl', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select learning.generate_demand_sheet(intake_id)
from catalogue.cohorts where id in
  (select cohort_id from catalogue.level_runs
    where id in (:'run', :'run2', :'soon', :'run3', :'run4', :'run7'));
select ds.id as sheet
from learning.demand_sheets ds
where ds.intake_id = (select co.intake_id from catalogue.cohorts co
                       join catalogue.level_runs lr on lr.cohort_id = co.id
                      where lr.id = :'run') \gset

select is((learning.demand_for_run(:'run') ->> 'deliveries')::integer, 2,
  'D-AC-04: the demand sheet counts courses times sections (D96)');

-- D-AC-04: only an approved run ---------------------------------------------------
select tests.logout();
update catalogue.level_runs set run_status = 'counted' where id = :'run2';
select tests.login(:'pl');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'pl', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select throws_ok(
  format('select learning.assign_delivery(%L, %L, %L, %L, %L)', :'run2', :'e1', :'s3', :'ins1', :'ins3'),
  '23514', null,
  'D-AC-04: nobody is assigned to a run that is not approved (D96)');
select tests.logout();
update catalogue.level_runs set run_status = 'approved' where id = :'run2';
select tests.login(:'pl');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'pl', 'role', 'authenticated', 'aal', 'aal2')::text, true);

-- D-AC-05: nobody is assigned before onboarding -----------------------------------
select throws_ok(
  format('select learning.assign_delivery(%L, %L, %L, %L, %L)', :'run', :'e1', :'s2', :'ins2', :'ins3'),
  '23514', null,
  'D-AC-05: an instructor who has not completed onboarding is refused (CF8)');

-- D-AC-03: a backup from the qualification list -----------------------------------
select throws_ok(
  format('select learning.assign_delivery(%L, %L, %L, %L, %L)', :'run', :'e1', :'s1', :'ins1', :'men'),
  '23514', null,
  'D-AC-03: the named backup must be qualified for the course too (D89)');

select learning.assign_delivery(:'run', :'e1', :'s1', :'ins1', :'ins3') as d1 \gset
select is((select status from learning.deliveries where id = :'d1'), 'proposed'::learning.delivery_status,
  'D-AC-04: a qualified, onboarded instructor is proposed within the demand sheet (D96)');

-- One marker marks one section per run (D89).
select throws_ok(
  format('select learning.assign_delivery(%L, %L, %L, %L, %L)', :'run', :'e2', :'s2', :'ins1', :'ins3'),
  '23514', null,
  'D-AC-03: one marker marks one section per level run (D89)');

-- Nobody is assigned beyond the demand sheet (D96).
select tests.logout();
update learning.demand_sheets
   set rows = (select jsonb_agg(case when r ->> 'run_id' = :'run' then jsonb_set(r, '{deliveries}', '1'::jsonb) else r end)
               from jsonb_array_elements(rows) r)
 where id = :'sheet';
select tests.login(:'pl');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'pl', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select throws_ok(
  format('select learning.assign_delivery(%L, %L, %L, %L, %L)', :'run', :'e2', :'s1', :'ins3', :'ins1'),
  '23514', null,
  'D-AC-04: nobody is assigned beyond the demand sheet (D96)');

-- The load limit and the hour cap are data (D89) ----------------------------------
select tests.logout();
update core.settings set value = '2' where key = 'learning.workload_hours_per_delivery';
insert into learning.deliveries
  (level_run_id, course_id, section_id, instructor_id, backup_instructor_id, status, hours_per_week)
values (:'run2', :'e1', :'s3', :'ins1', :'ins3', 'accepted', 2),
       (:'run3', :'e1', :'s1', :'ins1', :'ins3', 'confirmed', 2),
       (:'run4', :'e1', :'s6', :'ins1', :'ins3', 'confirmed', 2);
update catalogue.level_runs set run_status = 'completed' where id in (:'run3', :'run4');
select tests.login(:'pl');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'pl', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select is(learning.active_delivery_count(:'ins1'), 2,
  'D-AC-03: two deliveries are active for this instructor (D89)');
select is(learning.delivery_limit(:'ins1'), 2,
  'D-AC-03: without an evaluation the tight limit of two applies (D89)');

select tests.logout();
insert into learning.evaluations (instructor_id, avg, responses) values (:'ins1', 4.5, 12);
select tests.login(:'pl');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'pl', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select is(learning.delivery_limit(:'ins1'), 4,
  'D-AC-03: two runs with a 4.5 average unlock the fourth delivery (D89)');

-- Acceptance and confirmation (D96) ----------------------------------------------
select tests.login(:'ins1');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'ins1', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select learning.respond_delivery(:'d1', true);
select is((select status from learning.deliveries where id = :'d1'), 'accepted'::learning.delivery_status,
  'D-AC-04: the person accepts their assignment within three days (D96)');

select tests.login(:'pl');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'pl', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select throws_ok(
  format('select learning.confirm_delivery(%L)', :'d1'),
  '23514', null,
  'D-AC-04: assignments are confirmed 7 days before the run starts, not earlier (D96)');

select tests.logout();
insert into learning.deliveries
  (level_run_id, course_id, section_id, instructor_id, backup_instructor_id, status, hours_per_week)
values (:'run', :'e2', :'s2', :'ins1', :'ins3', 'accepted', 2),
       (:'soon', :'e1', :'s5', :'ins1', :'ins3', 'accepted', 2);
select tests.login(:'pl');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'pl', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select throws_ok(
  format('select learning.assign_delivery(%L, %L, %L, %L, %L)', :'run7', :'e1', :'s7', :'ins1', :'ins3'),
  '23514', null,
  'D-AC-03: a fifth delivery is refused at the load limit (D89)');

select tests.logout();
update core.settings set value = '6' where key = 'learning.delivery_limit';
update core.settings set value = '6' where key = 'learning.weekly_hour_cap';
select tests.login(:'pl');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'pl', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select throws_ok(
  format('select learning.assign_delivery(%L, %L, %L, %L, %L)', :'run7', :'e1', :'s7', :'ins1', :'ins3'),
  '23514', null,
  'D-AC-03: an assignment that would break the weekly hour cap is blocked (D89)');
select tests.logout();
update core.settings set value = '3' where key = 'learning.delivery_limit';
update core.settings set value = '12' where key = 'learning.weekly_hour_cap';

-- ins2 completes onboarding before taking a delivery (CF8).
select tests.mk_onboarded_instructor(:'ins2', :'domain', :'e2', :'ao', :'pl', :'cql') as pool2 \gset

-- A run that starts within the week is confirmed, and staffing turns complete.
select tests.login(:'pl');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'pl', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select learning.assign_delivery(:'soon', :'e2', :'s5', :'ins2', :'ins3') as d5 \gset
select tests.login(:'ins2');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'ins2', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select learning.respond_delivery(:'d5', true);
select tests.login(:'pl');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'pl', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select learning.confirm_delivery(:'d5');
select learning.assign_mentor(:'s5', :'men');

select tests.logout();
update learning.deliveries set status = 'confirmed', confirmed_at = now() where level_run_id = :'soon';
select tests.login(:'pl');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'pl', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select learning.refresh_staffing_signal(:'soon');
select is(learning.staffing_ready(:'soon'), true,
  'D-AC-04: a run with every course confirmed and a mentor is staffed (D96)');
select is((select staff_ok from catalogue.run_signals where level_run_id = :'soon'), true,
  'D-AC-04: B''s run list sees staff_ok from D''s staffing (D95)');

select * from finish();
rollback;
