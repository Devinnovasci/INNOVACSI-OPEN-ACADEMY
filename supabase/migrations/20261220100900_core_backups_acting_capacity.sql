-- A6: backup holders, acting assignments, the on-call rota and capacity triggers
-- (D101, D108, CF23).

create table if not exists core.role_backups (
  id uuid primary key default gen_random_uuid(),
  role_type core.role_type not null references core.role_types(code),
  org_unit_type core.org_unit_type not null,
  org_unit_id uuid not null references core.org_units(id),
  primary_user uuid not null references core.profiles(user_id),
  backup_user uuid not null references core.profiles(user_id),
  reviewed_by uuid references core.profiles(user_id),
  reviewed_at timestamptz,
  created_at timestamptz not null default now(),
  unique (role_type, org_unit_type, org_unit_id),
  constraint role_backups_two_people check (primary_user <> backup_user)
);

comment on table core.role_backups is
  'Every staff role has a named backup holder, reviewed by the Academic Director at each intake (D101).';

create table if not exists core.on_call_rota (
  id uuid primary key default gen_random_uuid(),
  starts_at timestamptz not null,
  ends_at timestamptz not null,
  primary_user uuid not null references core.profiles(user_id),
  backup_user uuid not null references core.profiles(user_id),
  created_by uuid references core.profiles(user_id),
  created_at timestamptz not null default now(),
  constraint on_call_rota_dates check (ends_at > starts_at),
  constraint on_call_rota_two_people check (primary_user <> backup_user)
);

comment on table core.on_call_rota is
  'The on-call rota always names at least two people: the System Admin and a backup engineer (D101, Launch Gate L9).';

create table if not exists core.capacity_triggers (
  role_type core.role_type not null references core.role_types(code),
  measure_key text not null,
  trigger_value numeric not null,
  comparison text not null default 'greater_than' check (comparison in ('greater_than', 'greater_or_equal')),
  action text not null,
  updated_by uuid references core.profiles(user_id),
  updated_at timestamptz not null default now(),
  primary key (role_type, measure_key)
);

comment on table core.capacity_triggers is
  'Each role has a measure and a trigger, held as data and reviewed at each intake (D108).';

create table if not exists core.capacity_snapshots (
  id uuid primary key default gen_random_uuid(),
  taken_at timestamptz not null default now(),
  role_type core.role_type not null references core.role_types(code),
  measure_key text not null,
  value numeric not null,
  trigger_value numeric,
  trigger_met boolean not null default false,
  intake_ref text,
  notes text
);

comment on table core.capacity_snapshots is
  'A snapshot at each intake and monthly; a met trigger creates a task (D108).';

create index if not exists capacity_snapshots_recent_idx on core.capacity_snapshots (taken_at desc, role_type);

-- Backups ------------------------------------------------------------------------

create or replace function core.set_role_backup(
  p_role_type core.role_type,
  p_org_unit_type core.org_unit_type,
  p_org_unit_id uuid,
  p_primary_user uuid,
  p_backup_user uuid
)
returns uuid
language plpgsql
security definer
set search_path = core, audit, pg_temp
as $$
declare
  new_id uuid;
begin
  if not core.has_role('SuperAdmin') then
    raise exception 'Only the Super Admin records a backup holder (D101)' using errcode = '42501';
  end if;

  if p_primary_user = p_backup_user then
    raise exception 'A person cannot back up themselves' using errcode = '23514';
  end if;

  if not core.has_role(p_role_type, p_org_unit_type, p_org_unit_id, p_backup_user) then
    raise exception 'The backup must hold the role in the same scope' using errcode = '23514';
  end if;

  insert into core.role_backups
    (role_type, org_unit_type, org_unit_id, primary_user, backup_user, reviewed_by, reviewed_at)
  values (p_role_type, p_org_unit_type, p_org_unit_id, p_primary_user, p_backup_user,
          core.current_actor(), now())
  on conflict (role_type, org_unit_type, org_unit_id) do update
    set primary_user = excluded.primary_user,
        backup_user = excluded.backup_user,
        reviewed_by = excluded.reviewed_by,
        reviewed_at = now()
  returning id into new_id;

  perform audit.log('role_backup.set', 'role_backup', new_id::text, null,
    jsonb_build_object('role_type', p_role_type, 'primary_user', p_primary_user,
                       'backup_user', p_backup_user));

  return new_id;
end;
$$;

-- Acting assignments ---------------------------------------------------------------

create or replace function core.start_acting(
  p_backup_user uuid,
  p_role_type core.role_type,
  p_org_unit_type core.org_unit_type,
  p_org_unit_id uuid,
  p_starts_on date,
  p_ends_on date,
  p_reason text,
  p_approval_ref text default null
)
returns uuid
language plpgsql
security definer
set search_path = core, audit, pg_temp
as $$
declare
  actor uuid := core.current_actor();
  holder uuid;
  named_backup uuid;
  new_id uuid;
begin
  -- The Super Admin issues an acting assignment; for its own role the System Admin acts
  -- on the Academic Director's written approval (D101).
  if p_role_type = 'SuperAdmin' then
    if not core.has_role('SystemAdmin') then
      raise exception 'For the Super Admin role the System Admin issues the acting assignment (D101)'
        using errcode = '42501';
    end if;
    if p_approval_ref is null or length(trim(p_approval_ref)) = 0 then
      raise exception 'The Academic Director''s written approval reference is required (D101)'
        using errcode = '23514';
    end if;
  elsif not core.has_role('SuperAdmin') then
    raise exception 'Only the Super Admin issues an acting assignment (D101)' using errcode = '42501';
  end if;

  if p_ends_on < p_starts_on then
    raise exception 'The acting period ends before it starts' using errcode = '23514';
  end if;

  if p_ends_on - p_starts_on > 180 then
    raise exception 'An acting assignment is time-boxed; 180 days is the maximum' using errcode = '23514';
  end if;

  select primary_user, backup_user into holder, named_backup
  from core.role_backups
  where role_type = p_role_type and org_unit_type = p_org_unit_type and org_unit_id = p_org_unit_id;

  if holder is null then
    raise exception 'Record the role''s backup holder before issuing acting cover (D101)'
      using errcode = '23514';
  end if;

  if named_backup <> p_backup_user then
    raise exception 'Acting cover goes to the named backup holder (%)', named_backup
      using errcode = '23514';
  end if;

  insert into core.role_assignments
    (user_id, role_type, org_unit_type, org_unit_id, scope_start_date, scope_end_date,
     assigned_by, status, acting_for, reason)
  values
    (p_backup_user, p_role_type, p_org_unit_type, p_org_unit_id, p_starts_on, p_ends_on,
     actor, 'acting', holder, p_reason)
  returning id into new_id;

  perform audit.log('role.acting_started', 'role_assignment', new_id::text, null,
    jsonb_build_object('role_type', p_role_type, 'acting_for', holder,
                       'backup_user', p_backup_user, 'starts_on', p_starts_on,
                       'ends_on', p_ends_on, 'reason', p_reason,
                       'approval_ref', p_approval_ref));

  perform core.emit_event('role.acting_started', 1, 'role_assignment', new_id,
    jsonb_build_object('role_type', p_role_type, 'acting_for', holder,
                       'backup_user', p_backup_user, 'ends_on', p_ends_on));

  return new_id;
end;
$$;

comment on function core.start_acting(uuid, core.role_type, core.org_unit_type, uuid, date, date, text, text) is
  'Issues a time-boxed acting RoleAssignment to the named backup holder, logged with start, end and reason (D101).';

create or replace function core.end_acting(p_assignment_id uuid, p_reason text)
returns void
language plpgsql
security definer
set search_path = core, audit, pg_temp
as $$
declare
  a core.role_assignments;
begin
  if not (core.has_role('SuperAdmin') or core.has_role('SystemAdmin')) then
    raise exception 'Only the Super Admin or the System Admin ends acting cover' using errcode = '42501';
  end if;

  select * into a from core.role_assignments where id = p_assignment_id for update;
  if a.id is null then
    raise exception 'Role assignment % does not exist', p_assignment_id using errcode = '23503';
  end if;
  if a.status <> 'acting' then
    raise exception 'Assignment % is not acting cover', p_assignment_id using errcode = '23514';
  end if;

  update core.role_assignments
     set status = 'expired', reason = coalesce(p_reason, reason)
   where id = p_assignment_id;

  perform audit.log('role.acting_ended', 'role_assignment', p_assignment_id::text,
    jsonb_build_object('status', a.status),
    jsonb_build_object('status', 'expired', 'reason', p_reason));

  perform core.emit_event('role.acting_ended', 1, 'role_assignment', p_assignment_id,
    jsonb_build_object('role_type', a.role_type, 'user_id', a.user_id, 'reason', p_reason));
end;
$$;

-- On-call rota ----------------------------------------------------------------------

create or replace function core.set_on_call(
  p_starts_at timestamptz,
  p_ends_at timestamptz,
  p_primary_user uuid,
  p_backup_user uuid
)
returns uuid
language plpgsql
security definer
set search_path = core, audit, pg_temp
as $$
declare
  new_id uuid;
begin
  if not (core.has_role('SystemAdmin') or core.has_role('SuperAdmin')) then
    raise exception 'The System Admin keeps the on-call rota (D101)' using errcode = '42501';
  end if;

  if not core.has_role('SystemAdmin', null, null, p_primary_user)
     or not core.has_role('SystemAdmin', null, null, p_backup_user) then
    raise exception 'Both on-call people must hold System Admin (D101)' using errcode = '23514';
  end if;

  insert into core.on_call_rota (starts_at, ends_at, primary_user, backup_user, created_by)
  values (p_starts_at, p_ends_at, p_primary_user, p_backup_user, core.current_actor())
  returning id into new_id;

  perform audit.log('on_call.set', 'on_call_rota', new_id::text, null,
    jsonb_build_object('starts_at', p_starts_at, 'ends_at', p_ends_at,
                       'primary_user', p_primary_user, 'backup_user', p_backup_user));

  return new_id;
end;
$$;

create or replace function core.on_call_alert()
returns boolean
language sql
stable
security definer
set search_path = core, pg_temp
as $$
  select count(distinct u) < coalesce(core.get_setting_int('governance.on_call_minimum_people'), 2)
  from (
    select primary_user as u from core.on_call_rota where now() between starts_at and ends_at
    union
    select backup_user as u from core.on_call_rota where now() between starts_at and ends_at
  ) people
$$;

comment on function core.on_call_alert() is
  'True when fewer than the minimum named people are on call now: a red alert on the Super Admin and System Admin dashboards (D101).';

-- Capacity --------------------------------------------------------------------------

create or replace function core.evaluate_capacity(
  p_role_type core.role_type,
  p_measure_key text,
  p_value numeric,
  p_intake_ref text default null,
  p_notes text default null
)
returns boolean
language plpgsql
security definer
set search_path = core, ops, audit, pg_temp
as $$
declare
  t core.capacity_triggers;
  met boolean := false;
  decision_days integer := coalesce(core.get_setting_int('governance.capacity_decision_working_days'), 5);
begin
  select * into t from core.capacity_triggers
  where role_type = p_role_type and measure_key = p_measure_key;

  if t.measure_key is null then
    raise exception 'No capacity trigger for % / %', p_role_type, p_measure_key using errcode = '23503';
  end if;

  met := case t.comparison
           when 'greater_than' then p_value > t.trigger_value
           else p_value >= t.trigger_value
         end;

  insert into core.capacity_snapshots
    (role_type, measure_key, value, trigger_value, trigger_met, intake_ref, notes)
  values (p_role_type, p_measure_key, p_value, t.trigger_value, met, p_intake_ref, p_notes);

  if met then
    perform core.create_task(
      format('Capacity trigger met: %s (%s)', t.role_type, t.measure_key),
      'AcademicDirector',
      format('Measure %s is %s against a trigger of %s. %s',
             t.measure_key, p_value, t.trigger_value, t.action),
      now() + make_interval(days => decision_days),
      'capacity_trigger');

    perform core.create_task(
      format('Capacity cost approval: %s (%s)', t.role_type, t.measure_key),
      'FinanceOfficer',
      format('Approve a second holder or a hire within %s days. %s', decision_days, t.action),
      now() + make_interval(days => decision_days),
      'capacity_trigger');

    perform audit.log('capacity.trigger_met', 'capacity_trigger', p_measure_key, null,
      jsonb_build_object('role_type', p_role_type, 'value', p_value,
                         'trigger_value', t.trigger_value, 'action', t.action));

    perform core.emit_event('capacity.trigger_met', 1, 'capacity_trigger', null,
      jsonb_build_object('role_type', p_role_type, 'measure_key', p_measure_key,
                         'value', p_value, 'trigger_value', t.trigger_value));
  end if;

  return met;
end;
$$;

comment on function core.evaluate_capacity(core.role_type, text, numeric, text, text) is
  'Records a snapshot and, when the trigger is met, raises the tasks for the Academic Director and the Finance Officer (D108).';

create or replace view core.v_capacity_status as
select t.role_type,
       t.measure_key,
       t.trigger_value,
       t.comparison,
       t.action,
       s.value as latest_value,
       s.trigger_met as latest_trigger_met,
       s.taken_at as latest_taken_at
from core.capacity_triggers t
left join lateral (
  select cs.value, cs.trigger_met, cs.taken_at
  from core.capacity_snapshots cs
  where cs.role_type = t.role_type and cs.measure_key = t.measure_key
  order by cs.taken_at desc
  limit 1
) s on true;

comment on view core.v_capacity_status is 'Capacity triggers page (A7): each measure, its trigger and the latest snapshot.';

create or replace view core.v_on_call_status as
select r.id, r.starts_at, r.ends_at,
       p.display_name as primary_name, b.display_name as backup_name,
       core.on_call_alert() as alert
from core.on_call_rota r
join core.profiles p on p.user_id = r.primary_user
join core.profiles b on b.user_id = r.backup_user
where now() between r.starts_at and r.ends_at;

create or replace view core.v_role_backups as
select rb.id, rb.role_type, rt.label as role_label, rb.org_unit_type, rb.org_unit_id,
       ou.name as org_unit_name,
       pr.display_name as primary_name, bk.display_name as backup_name,
       rb.reviewed_at
from core.role_backups rb
join core.role_types rt on rt.code = rb.role_type
join core.org_units ou on ou.id = rb.org_unit_id
join core.profiles pr on pr.user_id = rb.primary_user
join core.profiles bk on bk.user_id = rb.backup_user;
