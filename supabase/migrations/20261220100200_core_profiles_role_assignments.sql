-- A2: accounts, profiles and RoleAssignment, with the D90/D101 separation rules.

create table if not exists core.profiles (
  user_id uuid primary key references auth.users(id) on delete cascade,
  account_kind core.account_kind not null,
  student_id text unique,
  display_name text not null,
  email text not null,
  phone text,
  time_zone text not null default 'Africa/Lagos',
  locale text not null default 'en',
  status core.account_status not null default 'invited',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint profiles_email_lowercase check (email = lower(email)),
  constraint profiles_student_id_required check (account_kind <> 'student' or student_id is not null)
);

comment on table core.profiles is
  'One row per auth user (Master Prompt §4). Staff accounts are created only by the Super Admin; a student has one lifetime Student ID (D50, D51).';

create unique index if not exists profiles_email_key on core.profiles (lower(email));
create index if not exists profiles_account_kind_idx on core.profiles (account_kind);

drop trigger if exists profiles_set_updated_at on core.profiles;
create trigger profiles_set_updated_at
  before update on core.profiles
  for each row execute function core.set_updated_at();

create table if not exists core.role_assignments (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references core.profiles(user_id) on delete cascade,
  role_type core.role_type not null references core.role_types(code),
  org_unit_type core.org_unit_type not null,
  org_unit_id uuid not null references core.org_units(id) on delete restrict,
  scope_start_date date not null default current_date,
  scope_end_date date,
  assigned_by uuid references core.profiles(user_id),
  status core.role_status not null default 'active',
  acting_for uuid references core.profiles(user_id),
  reason text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  -- acting_for is set for acting cover and kept on the expired row as the record of
  -- whose role was covered (D101).
  constraint role_assignments_acting_consistent check (
    (status = 'acting' and acting_for is not null and acting_for <> user_id)
    or (status = 'expired' and (acting_for is null or acting_for <> user_id))
    or (status in ('active', 'revoked') and acting_for is null)
  ),
  constraint role_assignments_dates_ordered check (
    scope_end_date is null or scope_end_date >= scope_start_date
  )
);

comment on table core.role_assignments is
  'A role means nothing without a scope bound to a record (Master Prompt §4). One person may hold several roles (D90); acting rows carry acting_for (D101).';

create index if not exists role_assignments_user_idx on core.role_assignments (user_id);
create index if not exists role_assignments_unit_idx on core.role_assignments (org_unit_type, org_unit_id);
create index if not exists role_assignments_role_idx on core.role_assignments (role_type);

-- One active assignment per person, role and scope. An acting row may sit beside the
-- holder's own active row: the backup acts for someone else in the same scope (D101).
create unique index if not exists role_assignments_one_active_per_scope
  on core.role_assignments (user_id, role_type, org_unit_id)
  where status = 'active';

drop trigger if exists role_assignments_set_updated_at on core.role_assignments;
create trigger role_assignments_set_updated_at
  before update on core.role_assignments
  for each row execute function core.set_updated_at();

-- Which roles may not be held together (D90 controls 3 and 4, D83, D101 separation).
create or replace function core.separation_rule()
returns trigger
language plpgsql
as $$
declare
  separated constant core.role_type[] :=
    array['ExaminationOfficer', 'FinanceOfficer', 'Registrar']::core.role_type[];
  other_roles core.role_type[];
  held core.role_type;
begin
  if new.status not in ('active', 'acting') then
    return new;
  end if;

  select array_agg(ra.role_type) into other_roles
  from core.role_assignments ra
  where ra.user_id = new.user_id
    and ra.status in ('active', 'acting')
    and ra.id <> coalesce(new.id, gen_random_uuid());

  other_roles := coalesce(other_roles, array[]::core.role_type[]);

  -- D83: the DPO is external, read-only and holds no other role at all.
  if new.role_type = 'DataProtectionOfficer' and array_length(other_roles, 1) > 0 then
    raise exception 'The Data Protection Officer cannot hold any other role (D83)'
      using errcode = '23514';
  end if;

  if 'DataProtectionOfficer' = any(other_roles) then
    raise exception 'A person holding the Data Protection Officer role cannot hold another role (D83)'
      using errcode = '23514';
  end if;

  -- D90: never two of Examination Officer, Finance Officer, Registrar, and never one of them
  -- alongside another of the three.
  if new.role_type = any(separated) then
    foreach held in array separated loop
      if held <> new.role_type and held = any(other_roles) then
        raise exception 'A person cannot hold % and % together (D90)', new.role_type, held
          using errcode = '23514';
      end if;
    end loop;
  end if;

  return new;
end;
$$;

drop trigger if exists role_assignments_separation on core.role_assignments;
create trigger role_assignments_separation
  before insert or update of role_type, status, user_id on core.role_assignments
  for each row execute function core.separation_rule();

-- Scope validity: the unit must exist, match its declared type, sit inside the role's
-- allowed unit types, and carry an end date when the role is time-boxed (D25, D100).
create or replace function core.enforce_role_assignment_scope()
returns trigger
language plpgsql
as $$
declare
  actual_type core.org_unit_type;
  allowed core.org_unit_type[];
  needs_end boolean;
begin
  select unit_type into actual_type from core.org_units where id = new.org_unit_id;
  if actual_type is null then
    raise exception 'Org unit % does not exist', new.org_unit_id using errcode = '23503';
  end if;

  if actual_type <> new.org_unit_type then
    raise exception 'Org unit % is a %, not a %', new.org_unit_id, actual_type, new.org_unit_type
      using errcode = '23514';
  end if;

  select scope_unit_types, requires_scope_end into allowed, needs_end
  from core.role_types where code = new.role_type;

  if not (new.org_unit_type = any(allowed)) then
    raise exception 'A % cannot be scoped to a % (allowed: %)',
      new.role_type, new.org_unit_type, array_to_string(allowed, ', ')
      using errcode = '23514';
  end if;

  if needs_end and new.scope_end_date is null then
    raise exception 'A % assignment needs an end date (D25, D100)', new.role_type
      using errcode = '23514';
  end if;

  if new.scope_end_date is not null and new.scope_end_date < current_date
     and new.status in ('active', 'acting')
     and not core.is_privileged_context() then
    raise exception 'An active assignment cannot end in the past' using errcode = '23514';
  end if;

  return new;
end;
$$;

drop trigger if exists role_assignments_scope on core.role_assignments;
create trigger role_assignments_scope
  before insert or update of role_type, org_unit_type, org_unit_id, scope_end_date, status
  on core.role_assignments
  for each row execute function core.enforce_role_assignment_scope();

-- D25/D100: outside staff access cannot end before the final result date plus 7 days,
-- or the sitting date plus 7 days for an Invigilator. Group E calls this when it fixes a date.
create or replace function core.scope_end_floor(
  p_role_type core.role_type,
  p_reference_date date
)
returns date
language sql
immutable
as $$
  select p_reference_date + 7
$$;

comment on function core.scope_end_floor is
  'Minimum permitted scope_end_date: final result date + 7 days (D25), sitting date + 7 days for an Invigilator (D100).';

create or replace function core.enforce_scope_end_floor(
  p_assignment_id uuid,
  p_reference_date date
)
returns void
language plpgsql
security definer
set search_path = core, pg_temp
as $$
declare
  a core.role_assignments;
  floor_date date;
begin
  select * into a from core.role_assignments where id = p_assignment_id;
  if a.id is null then
    raise exception 'Role assignment % does not exist', p_assignment_id using errcode = '23503';
  end if;

  if a.role_type not in ('Instructor', 'MentorTA', 'AssociateModerator', 'Invigilator') then
    raise exception 'Scope-end floor applies only to time-boxed outside roles, not %', a.role_type
      using errcode = '23514';
  end if;

  floor_date := core.scope_end_floor(a.role_type, p_reference_date);

  if a.scope_end_date is null or a.scope_end_date < floor_date then
    raise exception 'A % assignment cannot end before % (the reference date plus 7 days)',
      a.role_type, floor_date using errcode = '23514';
  end if;
end;
$$;

-- The Super Admin's one way to grant a role (used by the staff app and the bootstrap).
create or replace function core.assign_role(
  p_user_id uuid,
  p_role_type core.role_type,
  p_org_unit_type core.org_unit_type,
  p_org_unit_id uuid,
  p_scope_start_date date default current_date,
  p_scope_end_date date default null,
  p_reason text default null
)
returns uuid
language plpgsql
security definer
set search_path = core, audit, pg_temp
as $$
declare
  new_id uuid;
  actor uuid := core.current_actor();
  is_privileged boolean := core.is_privileged_context();
begin
  if not is_privileged and not core.has_role('SuperAdmin') then
    raise exception 'Only the Super Admin assigns roles' using errcode = '42501';
  end if;

  if not exists (select 1 from core.profiles where user_id = p_user_id) then
    raise exception 'Profile % does not exist', p_user_id using errcode = '23503';
  end if;

  insert into core.role_assignments
    (user_id, role_type, org_unit_type, org_unit_id, scope_start_date, scope_end_date,
     assigned_by, status, reason)
  values
    (p_user_id, p_role_type, p_org_unit_type, p_org_unit_id, p_scope_start_date,
     p_scope_end_date, actor, 'active', p_reason)
  returning id into new_id;

  perform audit.log('role.assigned', 'role_assignment', new_id::text, null,
    jsonb_build_object('user_id', p_user_id, 'role_type', p_role_type,
                       'org_unit_type', p_org_unit_type, 'org_unit_id', p_org_unit_id,
                       'scope_end_date', p_scope_end_date, 'reason', p_reason));

  perform core.emit_event('role.assigned', 1, 'role_assignment', new_id,
    jsonb_build_object('user_id', p_user_id, 'role_type', p_role_type,
                       'org_unit_type', p_org_unit_type, 'org_unit_id', p_org_unit_id,
                       'scope_end_date', p_scope_end_date));

  return new_id;
end;
$$;

create or replace function core.revoke_role(p_assignment_id uuid, p_reason text)
returns void
language plpgsql
security definer
set search_path = core, audit, pg_temp
as $$
declare
  a core.role_assignments;
  actor uuid := core.current_actor();
  is_privileged boolean := core.is_privileged_context();
begin
  if not is_privileged and not core.has_role('SuperAdmin') then
    raise exception 'Only the Super Admin revokes roles' using errcode = '42501';
  end if;

  select * into a from core.role_assignments where id = p_assignment_id for update;
  if a.id is null then
    raise exception 'Role assignment % does not exist', p_assignment_id using errcode = '23503';
  end if;

  update core.role_assignments
     set status = 'revoked', reason = coalesce(p_reason, reason)
   where id = p_assignment_id;

  perform audit.log('role.revoked', 'role_assignment', p_assignment_id::text,
    jsonb_build_object('status', a.status), jsonb_build_object('status', 'revoked', 'reason', p_reason));

  perform core.emit_event('role.revoked', 1, 'role_assignment', p_assignment_id,
    jsonb_build_object('user_id', a.user_id, 'role_type', a.role_type, 'reason', p_reason));
end;
$$;

create or replace view core.v_active_assignments as
select ra.id,
       ra.user_id,
       p.display_name,
       p.account_kind,
       ra.role_type,
       rt.label as role_label,
       rt.pay_tier,
       ra.org_unit_type,
       ra.org_unit_id,
       u.name as org_unit_name,
       u.code as org_unit_code,
       ra.scope_start_date,
       ra.scope_end_date,
       ra.status,
       ra.acting_for,
       ra.reason
from core.role_assignments ra
join core.profiles p on p.user_id = ra.user_id
join core.role_types rt on rt.code = ra.role_type
join core.org_units u on u.id = ra.org_unit_id
where ra.status in ('active', 'acting')
  and ra.scope_start_date <= current_date
  and (ra.scope_end_date is null or ra.scope_end_date >= current_date);

comment on view core.v_active_assignments is 'Assignments in force today, for dashboards and the staff app.';
