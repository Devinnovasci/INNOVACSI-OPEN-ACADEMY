-- A1/A9 acceptance: audit log, settings registry, capacity triggers, jobs and RLS.
begin;

select plan(29);

select tests.unit('Academy', 'ISOA') as academy
\gset

select tests.mk_profile('ad@example.com') as ad,
       tests.mk_profile('sa@example.com') as sa,
       tests.mk_profile('sys@example.com') as sys,
       tests.mk_profile('finance@example.com') as finance,
       tests.mk_profile('support@example.com') as support,
       tests.mk_profile('student-a@example.com', 'student') as student_a,
       tests.mk_profile('student-b@example.com', 'student') as student_b
\gset

select tests.mk_role(:'ad', 'AcademicDirector', 'Academy', :'academy');
select tests.mk_role(:'sa', 'SuperAdmin', 'Academy', :'academy');
select tests.mk_role(:'sys', 'SystemAdmin', 'Academy', :'academy');
select tests.mk_role(:'finance', 'FinanceOfficer', 'Academy', :'academy');
select tests.mk_role(:'support', 'Support', 'Academy', :'academy');

-- Audit log -------------------------------------------------------------------------
select tests.login(:'ad', 'aal2');
select audit.log('programme.approved', 'programme', 'prog-1', null, '{"status":"approved"}'::jsonb);
select tests.logout();

select is((select acting_role from audit.log_table where action = 'programme.approved'), 'AcademicDirector'::core.role_type,
  'A-AC-78: the audit entry records the acting role (D90 control 1)');

select throws_ok('update audit.log_table set action = ''tampered''', '42501', null,
  'A-AC-79: the audit log refuses updates');
select throws_ok('delete from audit.log_table', '42501', null,
  'A-AC-80: the audit log refuses deletes');

select tests.login(:'support', 'aal2');
select is((select count(*) from audit.log_table), 0::bigint,
  'A-AC-81: Support cannot read the audit log');
select tests.logout();

select tests.login(:'finance', 'aal2');
select is((select count(*) >= 1 from audit.log_table where action = 'programme.approved'), true,
  'A-AC-82: the Finance Officer reads the audit log');
select tests.logout();

select tests.login(:'student_a', 'aal2');
select is((select count(*) from audit.log_table), 0::bigint,
  'A-AC-83: a student cannot read the audit log');
select tests.logout();

select is((select count(*) >= 1 from audit.monthly_extract(current_date)), true,
  'A-AC-84: the monthly extract returns this month''s entries');

-- Settings registry -----------------------------------------------------------------
select is(core.get_setting_int('security.trusted_device_days'), 30,
  'A-AC-85: a setting is read through one accessor');

select tests.login(:'support', 'aal2');
select throws_ok(
  format('select core.set_setting(%L, %L)', 'security.staff_session_hours', '10'::jsonb),
  '42501', null,
  'A-AC-86: only the owner role changes a setting');
select tests.logout();

select tests.login(:'sys', 'aal2');
select lives_ok(
  format('select core.set_setting(%L, %L, %L)', 'security.staff_session_hours', '10'::jsonb, 'longer shifts'),
  'A-AC-87: the owner role changes the setting without a deployment');
select tests.logout();

select is(core.get_setting_int('security.staff_session_hours'), 10,
  'A-AC-88: the new value is in force');
select is((select count(*) from core.settings_history where key = 'security.staff_session_hours'), 1::bigint,
  'A-AC-89: the change is written to the history');
select is((select count(*) from core.outbox where event_name = 'setting.changed'
            and payload ->> 'key' = 'security.staff_session_hours'), 1::bigint,
  'A-AC-90: setting.changed is emitted for the cache');

select throws_ok(
  format('select core.set_setting(%L, %L)', 'security.trusted_device_days', '45'::jsonb),
  '22023', null,
  'A-AC-91: a value outside the allowed range is refused');

select tests.login(:'support', 'aal2');
select throws_ok(
  format('select core.register_setting(%L, %L, %L, %L, %L)',
         'x.test', '1'::jsonb, 'integer', 'Support', 'test'),
  '42501', null,
  'A-AC-92: only a migration registers a new setting');
select tests.logout();

-- Capacity triggers -----------------------------------------------------------------
select is(core.evaluate_capacity('Support', 'capacity.support_students_per_officer', 250), false,
  'A-AC-93: a measure below its trigger records no alert');
select is(core.evaluate_capacity('Support', 'capacity.support_students_per_officer', 350), true,
  'A-AC-94: a measure above its trigger is met (D108)');
select is((select count(*) from ops.tasks where source = 'capacity_trigger'), 2::bigint,
  'A-AC-95: a met trigger raises a task for the Academic Director and the Finance Officer');
select is((select count(*) from core.capacity_snapshots where measure_key = 'capacity.support_students_per_officer'), 2::bigint,
  'A-AC-96: each evaluation is snapshotted');

select is(core.run_job('capacity_snapshots',
  '{"measures":[{"role_type":"ProgrammeLead","measure_key":"capacity.programme_lead_families","value":13}]}'::jsonb),
  'succeeded'::core.job_run_status,
  'A-AC-97: the capacity job runs the measures groups B to K supply');
select is((select count(*) from ops.job_runs where job_name = 'capacity_snapshots' and status = 'succeeded'), 1::bigint,
  'A-AC-98: every job run is logged');

-- A privileged session may record history, so the expiry job can be exercised.
insert into core.role_assignments
  (user_id, role_type, org_unit_type, org_unit_id, scope_start_date, scope_end_date, status)
values (:'support', 'Invigilator', 'Section', tests.unit('Section', 'CLS-01-2027-01-A'),
        current_date - 20, current_date - 5, 'active');

select is(core.run_job('scope_expiry'), 'succeeded'::core.job_run_status,
  'A-AC-99: the scope expiry job runs');
select is((select status from core.role_assignments
            where user_id = :'support' and role_type = 'Invigilator'), 'expired'::core.role_status,
  'A-AC-100: an elapsed scope is marked expired');
select is(core.run_job('audit_partitions'), 'succeeded'::core.job_run_status,
  'A-AC-101: the audit partition job runs');

-- Row Level Security ----------------------------------------------------------------
select tests.login(:'student_a', 'aal2');
select is((select count(*) from core.profiles), 1::bigint,
  'A-AC-102: a person sees only their own profile');
select is((select count(*) from core.settings) > 20, true,
  'A-AC-103: every signed-in user reads the settings they need');
select tests.logout();

select tests.login(:'support', 'aal2');
select is((select count(*) from core.profiles) >= 7, true,
  'A-AC-104: Support sees the accounts it must help');
select tests.logout();

select tests.login(:'student_b', 'aal2');
select is((select count(*) from core.role_assignments where user_id = :'ad'), 0::bigint,
  'A-AC-105: role assignments are invisible to another person');
select throws_ok('insert into core.profiles (user_id, account_kind, display_name, email) values (gen_random_uuid(), ''staff'', ''X'', ''x@example.com'')',
  '42501', null,
  'A-AC-106: no one writes a profile straight from the browser');
select tests.logout();

select * from finish();
rollback;
