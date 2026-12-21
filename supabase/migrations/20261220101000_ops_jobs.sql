-- A1/A6: the job registry and runner (Pack S7). Every job is idempotent and logs its run.

create table if not exists ops.jobs (
  name text primary key,
  owner_group text not null,
  schedule text not null,
  description text not null,
  enabled boolean not null default true
);

comment on table ops.jobs is
  'Every scheduled job, its owner group and its schedule (Pack S7). Group K owns the runner; A registers the jobs it ships.';

create table if not exists ops.job_runs (
  id uuid primary key default gen_random_uuid(),
  job_name text not null references ops.jobs(name),
  started_at timestamptz not null default now(),
  finished_at timestamptz,
  status core.job_run_status not null default 'running',
  detail jsonb
);

comment on table ops.job_runs is 'One row per job run, so a missed or failed run is visible (Pack S7).';

create index if not exists job_runs_recent_idx on ops.job_runs (job_name, started_at desc);

-- Scope expiry: an assignment whose end date has passed becomes expired (Sub-Master A 5.2).
create or replace function core.job_expire_role_scopes()
returns integer
language plpgsql
security definer
set search_path = core, audit, pg_temp
as $$
declare
  r record;
  affected integer := 0;
begin
  for r in
    select id, user_id, role_type from core.role_assignments
    where status in ('active', 'acting')
      and scope_end_date is not null
      and scope_end_date < current_date
  loop
    update core.role_assignments set status = 'expired' where id = r.id;
    affected := affected + 1;

    perform audit.log('role.expired', 'role_assignment', r.id::text,
      jsonb_build_object('status', 'active'), jsonb_build_object('status', 'expired'),
      r.role_type);
    perform core.emit_event('role.revoked', 1, 'role_assignment', r.id,
      jsonb_build_object('user_id', r.user_id, 'role_type', r.role_type, 'reason', 'expired'));
  end loop;

  return affected;
end;
$$;

-- Scope expiry warnings to the Programme Lead (Sub-Master A 5.2, setting scope.expiry_warning_days).
create or replace function core.job_scope_expiry_warnings()
returns integer
language plpgsql
security definer
set search_path = core, ops, audit, pg_temp
as $$
declare
  warning_days integer := coalesce(core.get_setting_int('scope.expiry_warning_days'), 14);
  r record;
  created integer := 0;
begin
  for r in
    select ra.id, ra.user_id, ra.role_type, ra.scope_end_date
    from core.role_assignments ra
    where ra.status in ('active', 'acting')
      and ra.scope_end_date is not null
      and ra.scope_end_date between current_date and current_date + warning_days
  loop
    if not exists (
      select 1 from ops.tasks t
      where t.source = 'scope_expiry'
        and t.status = 'open'
        and t.detail like '%' || r.id::text || '%'
    ) then
      perform core.create_task(
        format('Scope expiring: %s', r.role_type),
        'ProgrammeLead',
        format('Assignment %s ends on %s. Extend it with a logged action, or let it expire.',
               r.id, r.scope_end_date),
        r.scope_end_date::timestamptz,
        'scope_expiry');
      created := created + 1;
    end if;
  end loop;

  return created;
end;
$$;

-- Capacity snapshots. Groups B to K pass their measures in; A evaluates and raises tasks.
create or replace function core.job_capacity_snapshots(p_measures jsonb default '[]'::jsonb)
returns integer
language plpgsql
security definer
set search_path = core, pg_temp
as $$
declare
  m jsonb;
  evaluated integer := 0;
begin
  if jsonb_typeof(p_measures) <> 'array' then
    raise exception 'Capacity measures must be a JSON array' using errcode = '22023';
  end if;

  for m in select * from jsonb_array_elements(p_measures) loop
    perform core.evaluate_capacity(
      (m ->> 'role_type')::core.role_type,
      m ->> 'measure_key',
      (m ->> 'value')::numeric,
      m ->> 'intake_ref',
      m ->> 'notes');
    evaluated := evaluated + 1;
  end loop;

  return evaluated;
end;
$$;

create or replace function core.job_expire_delegations()
returns integer
language plpgsql
security definer
set search_path = core, audit, pg_temp
as $$
declare
  d record;
  affected integer := 0;
begin
  for d in select id, decision_type from core.delegations
           where status = 'active' and ends_on < current_date loop
    update core.delegations set status = 'ended' where id = d.id;
    affected := affected + 1;
    perform audit.log('delegation.ended', 'delegation', d.id::text,
      jsonb_build_object('status', 'active'),
      jsonb_build_object('status', 'ended', 'reason', 'period_elapsed'));
    perform core.emit_event('delegation.ended', 1, 'delegation', d.id,
      jsonb_build_object('decision_type', d.decision_type, 'reason', 'period_elapsed'));
  end loop;
  return affected;
end;
$$;

create or replace function core.job_expire_trusted_devices()
returns integer
language plpgsql
security definer
set search_path = core, pg_temp
as $$
declare
  affected integer;
begin
  delete from core.trusted_devices where trusted_until <= now();
  get diagnostics affected = row_count;
  return affected;
end;
$$;

-- D90 control 6: at each intake the Academic Director reviews whether a role should move to a paid hire.
create or replace function core.job_intake_role_review(p_intake_ref text)
returns uuid
language plpgsql
security definer
set search_path = core, ops, pg_temp
as $$
begin
  if not coalesce(core.get_setting_bool('governance.intake_role_review'), true) then
    return null;
  end if;

  if exists (select 1 from ops.tasks
             where source = 'intake_role_review' and status = 'open'
               and detail like '%' || p_intake_ref || '%') then
    return null;
  end if;

  return core.create_task(
    'Intake review: should a Founder role move to a paid hire?',
    'AcademicDirector',
    format('Intake %s: review each role the Founder holds and decide whether to hire (D90 control 6).', p_intake_ref),
    now() + interval '7 days',
    'intake_role_review');
end;
$$;

create or replace function core.job_audit_partitions()
returns integer
language plpgsql
security definer
set search_path = audit, pg_temp
as $$
begin
  -- Only future months: a month that already holds rows cannot be split from the default.
  perform audit.ensure_partition((current_date + interval '1 month')::date);
  perform audit.ensure_partition((current_date + interval '2 months')::date);
  return 2;
end;
$$;

-- The runner. Group K schedules it; every job is idempotent and logs each run.
create or replace function core.run_job(p_job_name text, p_payload jsonb default '{}'::jsonb)
returns core.job_run_status
language plpgsql
security definer
set search_path = core, ops, pg_temp
as $$
declare
  j ops.jobs;
  run_id uuid;
  result jsonb := '{}'::jsonb;
  affected integer;
begin
  select * into j from ops.jobs where name = p_job_name;
  if j.name is null then
    raise exception 'Unknown job %', p_job_name using errcode = '23503';
  end if;
  if not j.enabled then
    raise exception 'Job % is disabled', p_job_name using errcode = '23514';
  end if;

  insert into ops.job_runs (job_name, status) values (p_job_name, 'running')
  returning id into run_id;

  begin
    case p_job_name
      when 'scope_expiry' then
        affected := core.job_expire_role_scopes();
        result := jsonb_build_object('expired', affected);
      when 'scope_expiry_warnings' then
        affected := core.job_scope_expiry_warnings();
        result := jsonb_build_object('warnings', affected);
      when 'capacity_snapshots' then
        affected := core.job_capacity_snapshots(coalesce(p_payload -> 'measures', '[]'::jsonb));
        result := jsonb_build_object('evaluated', affected);
      when 'delegation_expiry' then
        affected := core.job_expire_delegations();
        result := jsonb_build_object('ended', affected);
      when 'trusted_device_expiry' then
        affected := core.job_expire_trusted_devices();
        result := jsonb_build_object('removed', affected);
      when 'intake_role_review' then
        result := jsonb_build_object('task', core.job_intake_role_review(coalesce(p_payload ->> 'intake_ref', 'current')));
      when 'audit_partitions' then
        affected := core.job_audit_partitions();
        result := jsonb_build_object('partitions', affected);
      else
        raise exception 'Job % has no implementation', p_job_name using errcode = '23514';
    end case;

    update ops.job_runs
       set status = 'succeeded', finished_at = now(), detail = result
     where id = run_id;

    return 'succeeded';
  exception when others then
    update ops.job_runs
       set status = 'failed', finished_at = now(),
           detail = jsonb_build_object('error', sqlerrm, 'state', sqlstate)
     where id = run_id;
    raise;
  end;
end;
$$;

comment on function core.run_job(text, jsonb) is
  'Runs one registered job, records the run and re-raises a failure (Pack S7). Idempotent by design.';
