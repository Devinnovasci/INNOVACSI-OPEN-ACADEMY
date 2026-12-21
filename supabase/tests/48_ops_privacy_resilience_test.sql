-- K acceptance: rights cases keep a 30-day service level, the retention sweep honours a legal
-- hold and logs counts only, and the breach and incident logs carry their deadlines (K §7, §8, §12).
begin;

select plan(32);

select tests.mk_staff('k-ad2@example.com', 'AcademicDirector') as ad,
       tests.mk_staff('k-reg2@example.com', 'Registrar') as reg,
       tests.mk_staff('k-dpo2@example.com', 'DataProtectionOfficer') as dpo,
       tests.mk_staff('k-sys2@example.com', 'SystemAdmin') as sys
\gset

select p.id as programme from catalogue.programmes p
  join catalogue.programme_families f on f.id = p.family_id where f.code = 'CLS-03' \gset
select tests.mk_run(:'ad', :'reg', :'programme', tests.monday_after(90)) as run \gset
select tests.mk_student('k-s2@example.com', :'run') as s2 \gset
select tests.mk_student('k-s3@example.com', :'run') as other \gset

-- ---------------------------------------------------------------- rights cases (§12, D84)
select tests.login(:'s2');
select ops.open_rights_case('access', 'Please send me everything you hold') as case_id \gset
select is((select due_on - received_at from ops.rights_cases where id = :'case_id'),
  interval '30 days', 'K-RIGHTS: the case carries a 30-day service level');
select throws_ok(format('select ops.rights_case_step(%L, %L)', :'case_id', 'closed'),
  '42501', null, 'K-RIGHTS: only the Data Protection Officer moves a case');
select is((select count(*) from ops.rights_cases where person = :'s2'), 1::bigint,
  'K-RIGHTS: the person sees their own case');

select tests.login(:'dpo');
select lives_ok(format('select ops.rights_case_step(%L, %L, %L)', :'case_id', 'in_progress', 'Identity checked'),
  'K-RIGHTS: the Data Protection Officer takes the case');
select isnt((select identity_checked_at from ops.rights_cases where id = :'case_id'), null,
  'K-RIGHTS: the identity check is recorded');
select lives_ok(format('select ops.rights_case_step(%L, %L, %L)', :'case_id', 'closed', 'Export delivered'),
  'K-RIGHTS: the case is closed with an outcome');
select is((select closed_at is not null from ops.rights_cases where id = :'case_id'), true,
  'K-RIGHTS: closing stamps the time');
select is((select count(*) from ops.v_rights_due where id = :'case_id'), 0::bigint,
  'K-RIGHTS: a closed case leaves the due list');

-- ---------------------------------------------------------------- retention (§12, D60, D109)
select tests.logout();

create table ops.test_retention (
  id uuid primary key default gen_random_uuid(),
  person uuid,
  at timestamptz not null
);

insert into ops.retention_rules (data_class, schema_name, table_name, date_column, person_column,
                                 period_months, action, basis, owner_role)
values ('test_class', 'ops', 'test_retention', 'at', 'person', 12, 'delete', 'Test rule', 'DataProtectionOfficer');

insert into ops.test_retention (person, at) values
  (:'s2', now() - interval '13 months'),
  (:'s2', now() - interval '2 months');

select tests.login(:'dpo');
select throws_ok($$ select ops.retention_sweep() $$,
  '42501', null, 'K-RETENTION: only the System Admin runs the sweep (D109)');

select tests.login(:'sys');
select is(ops.retention_sweep(), 1, 'K-RETENTION: the sweep deletes only the row past its period');
select tests.logout();
select is((select count(*) from ops.test_retention), 1::bigint, 'K-RETENTION: the recent row stays');
select tests.login(:'sys');
select is((select rows_deleted from ops.deletion_log
            where table_name = 'test_retention' order by id desc limit 1), 1,
  'K-RETENTION: the deletion log records the count');

select tests.logout();
insert into ops.test_retention (person, at) values (:'s2', now() - interval '14 months');

select tests.login(:'dpo');
select ops.place_hold('ops.test_retention', null, :'s2', 'RC-1', 'Open rights case') as hold \gset
select tests.login(:'sys');
select is(ops.retention_sweep(), 0, 'K-RETENTION: a legal hold keeps the row');
select tests.logout();
select is((select count(*) from ops.test_retention), 2::bigint, 'K-RETENTION: nothing is deleted under a hold');

select tests.login(:'dpo');
select lives_ok(format('select ops.release_hold(%L)', :'hold'), 'K-RETENTION: the hold is released');
select tests.login(:'sys');
select is(ops.retention_sweep(), 1, 'K-RETENTION: the sweep resumes after the hold closes');

-- ---------------------------------------------------------------- breaches and incidents (§8, §12)
select tests.login(:'dpo');
select ops.log_breach('A laptop with a downloaded roster was lost', 'P2', 30) as breach \gset
select is((select status from ops.breaches where reference = :'breach'), 'open',
  'K-BREACH: a logged breach starts open');
select lives_ok(format('select ops.breach_notified(%L, %L)', :'breach', 'ndpc'),
  'K-BREACH: the NDPC notification is recorded');
select is((select ndpc_notified_at is not null from ops.breaches where reference = :'breach'), true,
  'K-BREACH: the notification time is kept');

select tests.login(:'sys');
select ops.open_incident('P1', 'Exams unavailable') as incident \gset
select lives_ok(format('select ops.acknowledge_incident(%L)', :'incident'),
  'K-INCIDENT: a P1 is acknowledged');
select is((select p1_ack_late from ops.v_incidents_due where reference = :'incident'), false,
  'K-INCIDENT: an acknowledgement inside 15 minutes is not late');
select lives_ok(format('select ops.resolve_incident(%L)', :'incident'),
  'K-INCIDENT: the incident is resolved');
select isnt((select postmortem_due_on from ops.incidents where reference = :'incident'), null,
  'K-INCIDENT: resolving sets the post-incident review date');

-- ---------------------------------------------------------------- backups and the api (§7, §11)
select ops.record_restore_drill(200, 45, 'drill-1') as drill1 \gset
select is((select passed from ops.restore_drills where id = :'drill1'),
  true, 'K-BACKUP: a drill inside 4 hours and 1 hour passes');
select ops.record_restore_drill(300, 45, 'drill-2') as drill2 \gset
select is((select passed from ops.restore_drills where id = :'drill2'),
  false, 'K-BACKUP: a drill past 4 hours fails');
select is(api.v1_status() ? 'applications_open', true,
  'K-API: the status function reports the opening rule');
select is(api.v1_verify('not-a-certificate'), '{}'::jsonb,
  'K-API: an unknown certificate returns nothing');

-- ---------------------------------------------------------------- release freeze (K §15)
select tests.login(:'sys');
select is(ops.release_allowed(now()), true, 'K-RELEASE: a release is allowed when no freeze is in force');
select ops.set_release_window(now() - interval '1 hour', now() + interval '1 hour', 'Exam window') as freeze \gset
select throws_ok($$ select ops.assert_release_allowed() $$,
  '42501', null, 'K-RELEASE: a release is refused inside an exam window');
select is(ops.release_allowed(now() + interval '3 hours'), true, 'K-RELEASE: the freeze ends with the window');

-- ---------------------------------------------------------------- export (K §10, D84)
select tests.login(:'s2');
select ok((select count(*) from jsonb_object_keys(api.export_person(:'s2') -> 'tables')) > 0,
  'K-EXPORT: a person exports their own copy, table by table');
select throws_ok(format('select api.export_person(%L)', :'other'),
  '42501', null, 'K-EXPORT: a person cannot export someone else');

select * from finish();
rollback;
