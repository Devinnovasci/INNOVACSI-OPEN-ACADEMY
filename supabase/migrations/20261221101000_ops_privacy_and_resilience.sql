-- Group K, part 2: rights cases, the three registers, retention and export registries, the breach
-- log, incidents, alerts, cost reports and backup records (K §7, §8, §10, §12; D84, D109, CF15).
do $idem$ begin
  create type ops.rights_kind as enum (
    'access', 'rectification', 'erasure', 'portability', 'objection', 'restriction',
    'withdrawal', 'complaint');
exception when duplicate_object then null; end $idem$;

do $idem$ begin
  create type ops.rights_status as enum (
    'open', 'identity_pending', 'in_progress', 'awaiting_person', 'closed', 'refused');
exception when duplicate_object then null; end $idem$;

do $idem$ begin
  create type ops.severity as enum ('P1', 'P2', 'P3', 'P4');
exception when duplicate_object then null; end $idem$;

-- ---------------------------------------------------------------- rights cases (K §12, D84)
create table if not exists ops.rights_cases (
  id uuid primary key default gen_random_uuid(),
  person uuid not null,
  kind ops.rights_kind not null,
  status ops.rights_status not null default 'open',
  received_at timestamptz not null default now(),
  due_on timestamptz not null default now() + interval '30 days',
  identity_checked_at timestamptz,
  identity_check text,
  outcome text,
  note text,
  opened_by uuid,
  owner_role core.role_type not null default 'DataProtectionOfficer',
  closed_at timestamptz
);

alter table ops.rights_cases enable row level security;
drop policy if exists rights_cases_read on ops.rights_cases;
create policy rights_cases_read on ops.rights_cases for select to authenticated
  using (person = core.current_actor()
         or core.has_any_role(array['DataProtectionOfficer', 'SuperAdmin']::core.role_type[]));

create or replace function ops.open_rights_case(p_kind ops.rights_kind, p_note text default null)
returns uuid
language plpgsql
security definer
set search_path = ops, core, audit, pg_temp
as $$
declare
  v_actor uuid := core.current_actor();
  v_id uuid;
begin
  if v_actor is null then
    raise exception 'Sign in before opening a rights case' using errcode = '42501';
  end if;

  insert into ops.rights_cases (person, kind, note, opened_by)
  values (v_actor, p_kind, p_note, v_actor)
  returning id into v_id;

  perform audit.log('rights.opened', 'rights_case', v_id::text, null,
                    jsonb_build_object('kind', p_kind));
  return v_id;
end;
$$;

create or replace function ops.rights_case_step(
  p_case uuid, p_status ops.rights_status, p_outcome text default null)
returns void
language plpgsql
security definer
set search_path = ops, core, audit, pg_temp
as $$
declare
  v_person uuid;
begin
  if not core.has_role('DataProtectionOfficer') then
    raise exception 'Only the Data Protection Officer moves a rights case (D83)' using errcode = '42501';
  end if;

  select person into v_person from ops.rights_cases where id = p_case;
  if not found then
    raise exception 'Unknown rights case %', p_case using errcode = '23503';
  end if;

  update ops.rights_cases
     set status = p_status,
         outcome = coalesce(p_outcome, outcome),
         identity_checked_at = case when p_status = 'in_progress'
                                    then coalesce(identity_checked_at, now())
                                    else identity_checked_at end,
         closed_at = case when p_status in ('closed', 'refused') then now() else closed_at end
   where id = p_case;

  perform audit.log('rights.step', 'rights_case', p_case::text, null,
                    jsonb_build_object('status', p_status, 'person', v_person));
end;
$$;

create or replace view ops.v_rights_due as
  select id, kind, status, received_at, due_on,
         (now() > due_on) as overdue,
         (due_on - now()) as time_left
    from ops.rights_cases
   where status not in ('closed', 'refused');

-- ---------------------------------------------------------------- registers (K §12)
create table if not exists ops.processing_register (
  id uuid primary key default gen_random_uuid(),
  name text not null unique,
  purpose text not null,
  lawful_basis text not null,
  categories text not null,
  recipients text not null,
  retention text not null,
  owner_role core.role_type not null,
  review_on date not null,
  status text not null default 'active' check (status in ('draft', 'active', 'retired')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists ops.transfer_register (
  id uuid primary key default gen_random_uuid(),
  processor text not null unique,
  country text not null,
  transfer_route text not null,
  safeguards text not null,
  owner_role core.role_type not null,
  review_on date not null,
  status text not null default 'active' check (status in ('draft', 'active', 'retired')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists ops.dpia_register (
  id uuid primary key default gen_random_uuid(),
  name text not null unique,
  feature text not null,
  status text not null default 'not_started'
    check (status in ('not_started', 'draft', 'signed', 'retired')),
  owner_role core.role_type not null,
  signed_on date,
  review_on date,
  feature_gate text,
  note text
);

alter table ops.processing_register enable row level security;
alter table ops.transfer_register enable row level security;
alter table ops.dpia_register enable row level security;

drop policy if exists processing_register_read on ops.processing_register;
create policy processing_register_read on ops.processing_register for select to authenticated
  using (core.has_any_role(array['DataProtectionOfficer', 'SuperAdmin', 'SystemAdmin']::core.role_type[]));
drop policy if exists transfer_register_read on ops.transfer_register;
create policy transfer_register_read on ops.transfer_register for select to authenticated
  using (core.has_any_role(array['DataProtectionOfficer', 'SuperAdmin', 'SystemAdmin']::core.role_type[]));
drop policy if exists dpia_register_read on ops.dpia_register;
create policy dpia_register_read on ops.dpia_register for select to authenticated
  using (core.has_any_role(array['DataProtectionOfficer', 'SuperAdmin', 'SystemAdmin']::core.role_type[]));

-- A new processor, country or DPIA is a data change with an owner and a review date, never code.
create or replace function ops.upsert_processing(
  p_name text, p_purpose text, p_lawful_basis text, p_categories text, p_recipients text,
  p_retention text, p_owner core.role_type, p_review_on date)
returns void
language plpgsql security definer set search_path = ops, core, audit, pg_temp
as $$
begin
  if not core.has_any_role(array['DataProtectionOfficer', 'SuperAdmin']::core.role_type[]) then
    raise exception 'The processing register belongs to the Data Protection Officer (K §12)'
      using errcode = '42501';
  end if;

  insert into ops.processing_register (name, purpose, lawful_basis, categories, recipients,
                                       retention, owner_role, review_on)
  values (p_name, p_purpose, p_lawful_basis, p_categories, p_recipients, p_retention, p_owner, p_review_on)
  on conflict (name) do update
     set purpose = excluded.purpose,
         lawful_basis = excluded.lawful_basis,
         categories = excluded.categories,
         recipients = excluded.recipients,
         retention = excluded.retention,
         owner_role = excluded.owner_role,
         review_on = excluded.review_on,
         updated_at = now();

  perform audit.log('register.processing_set', 'processing_register', p_name, null, '{}'::jsonb);
end;
$$;

create or replace function ops.upsert_transfer(
  p_processor text, p_country text, p_route text, p_safeguards text,
  p_owner core.role_type, p_review_on date)
returns void
language plpgsql security definer set search_path = ops, core, audit, pg_temp
as $$
begin
  if not core.has_any_role(array['DataProtectionOfficer', 'SuperAdmin']::core.role_type[]) then
    raise exception 'The transfer register belongs to the Data Protection Officer (K §12)'
      using errcode = '42501';
  end if;

  insert into ops.transfer_register (processor, country, transfer_route, safeguards, owner_role, review_on)
  values (p_processor, p_country, p_route, p_safeguards, p_owner, p_review_on)
  on conflict (processor) do update
     set country = excluded.country,
         transfer_route = excluded.transfer_route,
         safeguards = excluded.safeguards,
         owner_role = excluded.owner_role,
         review_on = excluded.review_on,
         updated_at = now();

  perform audit.log('register.transfer_set', 'transfer_register', p_processor, null, '{}'::jsonb);
end;
$$;

create or replace view ops.v_registers_due as
  select 'processing'::text as register, name, review_on, owner_role from ops.processing_register
   where review_on <= current_date + 30 and status = 'active'
  union all
  select 'transfer'::text, processor, review_on, owner_role from ops.transfer_register
   where review_on <= current_date + 30 and status = 'active'
  union all
  select 'dpia'::text, name, coalesce(review_on, current_date), owner_role from ops.dpia_register
   where status <> 'retired' and coalesce(review_on, current_date) <= current_date + 30;

-- ---------------------------------------------------------------- retention and export (K §12)
create table if not exists ops.retention_rules (
  id uuid primary key default gen_random_uuid(),
  data_class text not null,
  schema_name text not null,
  table_name text not null,
  date_column text not null,
  person_column text,
  period_months integer not null check (period_months > 0),
  action text not null default 'delete' check (action in ('delete', 'anonymise')),
  basis text not null,
  owner_role core.role_type not null,
  holds_supported boolean not null default true,
  unique (schema_name, table_name, data_class)
);

create table if not exists ops.legal_holds (
  id uuid primary key default gen_random_uuid(),
  subject_table text not null,
  subject_id text,
  person uuid,
  case_ref text not null,
  reason text not null,
  opened_at timestamptz not null default now(),
  opened_by uuid,
  closed_at timestamptz
);

create table if not exists ops.deletion_log (
  id bigserial primary key,
  run_at timestamptz not null default now(),
  data_class text not null,
  schema_name text not null,
  table_name text not null,
  rows_deleted integer not null,
  dry_run boolean not null default false
);

create table if not exists ops.export_registry (
  schema_name text not null,
  table_name text not null,
  person_column text not null,
  include_in_export boolean not null default true,
  note text,
  registered_at timestamptz not null default now(),
  primary key (schema_name, table_name)
);

alter table ops.retention_rules enable row level security;
alter table ops.legal_holds enable row level security;
alter table ops.deletion_log enable row level security;
alter table ops.export_registry enable row level security;

drop policy if exists retention_rules_read on ops.retention_rules;
create policy retention_rules_read on ops.retention_rules for select to authenticated
  using (core.has_any_role(array['DataProtectionOfficer', 'SuperAdmin', 'SystemAdmin']::core.role_type[]));
drop policy if exists legal_holds_read on ops.legal_holds;
create policy legal_holds_read on ops.legal_holds for select to authenticated
  using (core.has_any_role(array['DataProtectionOfficer', 'SuperAdmin', 'SystemAdmin']::core.role_type[]));
drop policy if exists deletion_log_read on ops.deletion_log;
create policy deletion_log_read on ops.deletion_log for select to authenticated
  using (core.has_any_role(array['DataProtectionOfficer', 'SuperAdmin', 'SystemAdmin']::core.role_type[]));
drop policy if exists export_registry_read on ops.export_registry;
create policy export_registry_read on ops.export_registry for select to authenticated
  using (core.has_any_role(array['DataProtectionOfficer', 'SuperAdmin', 'SystemAdmin']::core.role_type[]));

create or replace function ops.place_hold(
  p_table text, p_subject_id text, p_person uuid, p_case_ref text, p_reason text)
returns uuid
language plpgsql security definer set search_path = ops, core, audit, pg_temp
as $$
declare
  v_id uuid;
begin
  if not core.has_any_role(array['DataProtectionOfficer', 'SuperAdmin']::core.role_type[]) then
    raise exception 'A legal hold is placed by the Data Protection Officer (K §12)' using errcode = '42501';
  end if;

  insert into ops.legal_holds (subject_table, subject_id, person, case_ref, reason, opened_by)
  values (p_table, p_subject_id, p_person, p_case_ref, p_reason, core.current_actor())
  returning id into v_id;

  perform audit.log('retention.hold', 'legal_hold', v_id::text, null,
                    jsonb_build_object('table', p_table, 'case', p_case_ref));
  return v_id;
end;
$$;

create or replace function ops.release_hold(p_hold uuid)
returns void
language plpgsql security definer set search_path = ops, core, audit, pg_temp
as $$
begin
  if not core.has_any_role(array['DataProtectionOfficer', 'SuperAdmin']::core.role_type[]) then
    raise exception 'A legal hold is released by the Data Protection Officer (K §12)' using errcode = '42501';
  end if;

  update ops.legal_holds set closed_at = now() where id = p_hold and closed_at is null;
  perform audit.log('retention.hold_released', 'legal_hold', p_hold::text, null, '{}'::jsonb);
end;
$$;

-- Deletes on schedule, honours a hold, and writes counts only to the deletion log.
create or replace function ops.retention_sweep(p_dry_run boolean default false)
returns integer
language plpgsql
security definer
set search_path = ops, core, audit, pg_temp
as $$
declare
  r ops.retention_rules;
  v_cutoff timestamptz;
  v_count integer;
  v_total integer := 0;
begin
  if not core.has_any_role(array['SystemAdmin', 'SuperAdmin']::core.role_type[]) then
    raise exception 'The retention sweep runs as an approved job (D109)' using errcode = '42501';
  end if;

  for r in select * from ops.retention_rules loop
    v_cutoff := now() - make_interval(months => r.period_months);

    if p_dry_run then
      execute format('select count(*) from %I.%I t where t.%I < $1',
                     r.schema_name, r.table_name, r.date_column)
        into v_count using v_cutoff;
    elsif r.holds_supported then
      execute format(
        'with gone as (
           delete from %I.%I t where t.%I < $1
             and not exists (
               select 1 from ops.legal_holds h
                where h.closed_at is null
                  and h.subject_table = $2
                  and (h.subject_id is null or h.subject_id = t.id::text)
                  and (h.person is null or h.person::text = t.%I::text))
           returning 1)
         select count(*) from gone',
        r.schema_name, r.table_name, r.date_column, coalesce(r.person_column, 'id'))
        into v_count using v_cutoff, r.schema_name || '.' || r.table_name;
    else
      execute format('with gone as (delete from %I.%I t where t.%I < $1 returning 1) select count(*) from gone',
                     r.schema_name, r.table_name, r.date_column)
        into v_count using v_cutoff;
    end if;

    insert into ops.deletion_log (data_class, schema_name, table_name, rows_deleted, dry_run)
    values (r.data_class, r.schema_name, r.table_name, coalesce(v_count, 0), p_dry_run);

    v_total := v_total + coalesce(v_count, 0);
  end loop;

  perform audit.log('retention.swept', 'retention', 'sweep', null,
                    jsonb_build_object('rows', v_total, 'dry_run', p_dry_run));
  return v_total;
end;
$$;

-- ---------------------------------------------------------------- breaches and incidents (K §8, §12)
create table if not exists ops.breaches (
  id uuid primary key default gen_random_uuid(),
  reference text not null unique,
  discovered_at timestamptz not null default now(),
  contained_at timestamptz,
  assessed_at timestamptz,
  severity ops.severity not null,
  affected_count integer,
  ndpc_notified_at timestamptz,
  individuals_notified_at timestamptz,
  summary text not null,
  status text not null default 'open' check (status in ('open', 'contained', 'notified', 'closed')),
  owner_role core.role_type not null default 'DataProtectionOfficer'
);

create table if not exists ops.incidents (
  id uuid primary key default gen_random_uuid(),
  reference text not null unique,
  severity ops.severity not null,
  summary text not null,
  opened_at timestamptz not null default now(),
  acknowledged_at timestamptz,
  resolved_at timestamptz,
  postmortem_due_on date,
  postmortem_ref text,
  status text not null default 'open' check (status in ('open', 'mitigating', 'resolved', 'closed')),
  owner_role core.role_type not null default 'SystemAdmin'
);

alter table ops.breaches enable row level security;
alter table ops.incidents enable row level security;

drop policy if exists breaches_read on ops.breaches;
create policy breaches_read on ops.breaches for select to authenticated
  using (core.has_any_role(array['DataProtectionOfficer', 'SuperAdmin', 'SystemAdmin']::core.role_type[]));
drop policy if exists incidents_read on ops.incidents;
create policy incidents_read on ops.incidents for select to authenticated using (true);

create or replace function ops.log_breach(
  p_summary text, p_severity ops.severity, p_affected integer default null)
returns text
language plpgsql
security definer
set search_path = ops, core, audit, pg_temp
as $$
declare
  v_ref text;
begin
  if not core.has_any_role(array['DataProtectionOfficer', 'SuperAdmin', 'SystemAdmin']::core.role_type[]) then
    raise exception 'A breach is logged by the Data Protection Officer or the System Admin (K §12)'
      using errcode = '42501';
  end if;

  v_ref := 'BR-' || to_char(now(), 'YYYYMMDD') || '-' || lpad((floor(random() * 10000))::int::text, 4, '0');

  insert into ops.breaches (reference, summary, severity, affected_count)
  values (v_ref, p_summary, p_severity, p_affected);

  perform audit.log('breach.logged', 'breach', v_ref, null,
                    jsonb_build_object('severity', p_severity));
  return v_ref;
end;
$$;

create or replace function ops.breach_notified(p_reference text, p_who text)
returns void
language plpgsql security definer set search_path = ops, core, audit, pg_temp
as $$
begin
  if not core.has_any_role(array['DataProtectionOfficer', 'SuperAdmin']::core.role_type[]) then
    raise exception 'A notification is recorded by the Data Protection Officer (K §12)' using errcode = '42501';
  end if;

  if p_who = 'ndpc' then
    update ops.breaches set ndpc_notified_at = now(), status = 'notified' where reference = p_reference;
  elsif p_who = 'individuals' then
    update ops.breaches set individuals_notified_at = now(), status = 'notified' where reference = p_reference;
  else
    raise exception 'A breach notice goes to ndpc or individuals' using errcode = '22023';
  end if;

  perform audit.log('breach.notified', 'breach', p_reference, null, jsonb_build_object('who', p_who));
end;
$$;

create or replace view ops.v_breaches_due as
  select reference, severity, discovered_at,
         (discovered_at + interval '72 hours') as ndpc_due,
         (now() > discovered_at + interval '72 hours' and ndpc_notified_at is null) as overdue
    from ops.breaches
   where status <> 'closed';

create or replace function ops.open_incident(p_severity ops.severity, p_summary text)
returns text
language plpgsql security definer set search_path = ops, core, audit, pg_temp
as $$
declare
  v_ref text;
begin
  if not core.has_any_role(array['SystemAdmin', 'SuperAdmin']::core.role_type[]) then
    raise exception 'An incident is opened by the System Admin or the Founder (K §8)' using errcode = '42501';
  end if;

  v_ref := 'INC-' || to_char(now(), 'YYYYMMDD') || '-' || lpad((floor(random() * 10000))::int::text, 4, '0');

  insert into ops.incidents (reference, severity, summary)
  values (v_ref, p_severity, p_summary);

  perform audit.log('incident.opened', 'incident', v_ref, null, jsonb_build_object('severity', p_severity));
  return v_ref;
end;
$$;

create or replace function ops.acknowledge_incident(p_reference text)
returns void
language plpgsql security definer set search_path = ops, core, audit, pg_temp
as $$
begin
  if not core.has_any_role(array['SystemAdmin', 'SuperAdmin']::core.role_type[]) then
    raise exception 'An incident is acknowledged by the System Admin or the Founder (K §8)' using errcode = '42501';
  end if;

  update ops.incidents
     set acknowledged_at = coalesce(acknowledged_at, now()), status = 'mitigating'
   where reference = p_reference;

  perform audit.log('incident.acknowledged', 'incident', p_reference, null, '{}'::jsonb);
end;
$$;

create or replace function ops.resolve_incident(p_reference text, p_postmortem_ref text default null)
returns void
language plpgsql security definer set search_path = ops, core, audit, pg_temp
as $$
begin
  if not core.has_any_role(array['SystemAdmin', 'SuperAdmin']::core.role_type[]) then
    raise exception 'An incident is resolved by the System Admin or the Founder (K §8)' using errcode = '42501';
  end if;

  update ops.incidents
     set resolved_at = coalesce(resolved_at, now()),
         status = case when p_postmortem_ref is null then 'resolved' else 'closed' end,
         postmortem_ref = coalesce(p_postmortem_ref, postmortem_ref),
         postmortem_due_on = coalesce(postmortem_due_on, (now() + interval '7 days')::date)
   where reference = p_reference;

  perform audit.log('incident.resolved', 'incident', p_reference, null, '{}'::jsonb);
end;
$$;

create or replace view ops.v_incidents_due as
  select reference, severity, opened_at, acknowledged_at, postmortem_due_on, status,
         (severity = 'P1' and acknowledged_at is null
          and now() > opened_at + interval '15 minutes') as p1_ack_late,
         (postmortem_due_on is not null and postmortem_ref is null and now() > postmortem_due_on) as postmortem_late
    from ops.incidents
   where status <> 'closed';

-- ---------------------------------------------------------------- alerts, cost, backups (K §8, §10)
create table if not exists ops.alert_rules (
  code text primary key,
  metric text not null,
  threshold text not null,
  severity ops.severity not null,
  owner_role core.role_type not null,
  channel text not null default 'email',
  enabled boolean not null default true
);

create table if not exists ops.cost_reports (
  id uuid primary key default gen_random_uuid(),
  period_start date not null,
  period_end date not null,
  provider text not null,
  amount numeric(14, 2) not null,
  currency text not null default 'USD',
  notes text,
  sent_to_finance_at timestamptz,
  unique (period_start, period_end, provider)
);

create table if not exists ops.backup_runs (
  id uuid primary key default gen_random_uuid(),
  kind text not null check (kind in ('pitr_check', 'logical_dump', 'bucket_sync', 'video_copy', 'restore_drill')),
  started_at timestamptz not null default now(),
  finished_at timestamptz,
  status text not null default 'running' check (status in ('running', 'ok', 'failed')),
  target text,
  bytes bigint,
  evidence_ref text
);

create table if not exists ops.restore_drills (
  id uuid primary key default gen_random_uuid(),
  ran_at timestamptz not null default now(),
  rto_minutes integer not null,
  rpo_minutes integer not null,
  passed boolean not null,
  evidence_ref text,
  scratch_deleted_at timestamptz,
  note text
);

create table if not exists ops.job_heartbeats (
  id bigserial primary key,
  job_code text not null,
  at timestamptz not null default now(),
  status text not null check (status in ('ok', 'failed')),
  detail text
);

alter table ops.alert_rules enable row level security;
alter table ops.cost_reports enable row level security;
alter table ops.backup_runs enable row level security;
alter table ops.restore_drills enable row level security;
alter table ops.job_heartbeats enable row level security;

drop policy if exists alert_rules_read on ops.alert_rules;
create policy alert_rules_read on ops.alert_rules for select to authenticated
  using (core.has_any_role(array['SystemAdmin', 'SuperAdmin']::core.role_type[]));
drop policy if exists cost_reports_read on ops.cost_reports;
create policy cost_reports_read on ops.cost_reports for select to authenticated
  using (core.has_any_role(array['FinanceOfficer', 'SuperAdmin']::core.role_type[]));
drop policy if exists backup_runs_read on ops.backup_runs;
create policy backup_runs_read on ops.backup_runs for select to authenticated
  using (core.has_any_role(array['SystemAdmin', 'SuperAdmin', 'DataProtectionOfficer']::core.role_type[]));
drop policy if exists restore_drills_read on ops.restore_drills;
create policy restore_drills_read on ops.restore_drills for select to authenticated
  using (core.has_any_role(array['SystemAdmin', 'SuperAdmin', 'DataProtectionOfficer']::core.role_type[]));
drop policy if exists job_heartbeats_read on ops.job_heartbeats;
create policy job_heartbeats_read on ops.job_heartbeats for select to authenticated
  using (core.has_any_role(array['SystemAdmin', 'SuperAdmin']::core.role_type[]));

-- 4 hours to recover, 1 hour of data at most (K §7). A drill records both against the target.
create or replace function ops.record_restore_drill(
  p_rto_minutes integer, p_rpo_minutes integer, p_evidence text, p_note text default null)
returns uuid
language plpgsql security definer set search_path = ops, core, audit, pg_temp
as $$
declare
  v_id uuid;
begin
  if not core.has_any_role(array['SystemAdmin', 'SuperAdmin']::core.role_type[]) then
    raise exception 'A restore drill is recorded by the System Admin (K §7)' using errcode = '42501';
  end if;

  insert into ops.restore_drills (rto_minutes, rpo_minutes, passed, evidence_ref, note, scratch_deleted_at)
  values (p_rto_minutes, p_rpo_minutes, p_rto_minutes <= 240 and p_rpo_minutes <= 60,
          p_evidence, p_note, now())
  returning id into v_id;

  perform audit.log('backup.restore_drill', 'restore_drill', v_id::text, null,
                    jsonb_build_object('rto', p_rto_minutes, 'rpo', p_rpo_minutes));
  return v_id;
end;
$$;

create or replace function ops.record_backup(
  p_kind text, p_status text, p_target text default null, p_bytes bigint default null,
  p_evidence text default null)
returns void
language plpgsql security definer set search_path = ops, core, audit, pg_temp
as $$
begin
  insert into ops.backup_runs (kind, finished_at, status, target, bytes, evidence_ref)
  values (p_kind, now(), p_status, p_target, p_bytes, p_evidence);

  perform audit.log('backup.recorded', 'backup_run', p_kind, null,
                    jsonb_build_object('status', p_status, 'target', p_target));
end;
$$;

create or replace function ops.job_heartbeat(p_job text, p_status text, p_detail text default null)
returns void
language plpgsql security definer set search_path = ops, pg_temp
as $$
begin
  insert into ops.job_heartbeats (job_code, status, detail) values (p_job, p_status, p_detail);
end;
$$;

grant select on ops.rights_cases, ops.processing_register, ops.transfer_register, ops.dpia_register,
                ops.retention_rules, ops.legal_holds, ops.deletion_log, ops.export_registry,
                ops.breaches, ops.incidents, ops.alert_rules, ops.cost_reports, ops.backup_runs,
                ops.restore_drills, ops.job_heartbeats,
                ops.v_rights_due, ops.v_breaches_due, ops.v_incidents_due, ops.v_registers_due
  to authenticated;

revoke all on function ops.retention_sweep(boolean) from public;
revoke all on function ops.log_breach(text, ops.severity, integer) from public;
revoke all on function ops.place_hold(text, text, uuid, text, text) from public;
revoke all on function ops.release_hold(uuid) from public;
revoke all on function ops.open_rights_case(ops.rights_kind, text) from public;
revoke all on function ops.rights_case_step(uuid, ops.rights_status, text) from public;
revoke all on function ops.open_incident(ops.severity, text) from public;
revoke all on function ops.acknowledge_incident(text) from public;
revoke all on function ops.resolve_incident(text, text) from public;
revoke all on function ops.record_restore_drill(integer, integer, text, text) from public;
revoke all on function ops.record_backup(text, text, text, bigint, text) from public;
revoke all on function ops.upsert_processing(text, text, text, text, text, text, core.role_type, date) from public;
revoke all on function ops.upsert_transfer(text, text, text, text, core.role_type, date) from public;
revoke all on function ops.breach_notified(text, text) from public;
revoke all on function ops.job_heartbeat(text, text, text) from public;

grant execute on function ops.open_rights_case(ops.rights_kind, text) to authenticated;
grant execute on function ops.rights_case_step(uuid, ops.rights_status, text) to authenticated;
grant execute on function ops.upsert_processing(text, text, text, text, text, text, core.role_type, date) to authenticated;
grant execute on function ops.upsert_transfer(text, text, text, text, core.role_type, date) to authenticated;
grant execute on function ops.place_hold(text, text, uuid, text, text) to authenticated;
grant execute on function ops.release_hold(uuid) to authenticated;
grant execute on function ops.retention_sweep(boolean) to authenticated;
grant execute on function ops.log_breach(text, ops.severity, integer) to authenticated;
grant execute on function ops.breach_notified(text, text) to authenticated;
grant execute on function ops.open_incident(ops.severity, text) to authenticated;
grant execute on function ops.acknowledge_incident(text) to authenticated;
grant execute on function ops.resolve_incident(text, text) to authenticated;
grant execute on function ops.record_restore_drill(integer, integer, text, text) to authenticated;
grant execute on function ops.record_backup(text, text, text, bigint, text) to authenticated;
grant execute on function ops.job_heartbeat(text, text, text) to authenticated;
