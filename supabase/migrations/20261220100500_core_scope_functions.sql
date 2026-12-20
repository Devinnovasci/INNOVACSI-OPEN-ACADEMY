-- A1: the scope-resolving functions every Row Level Security policy calls (Pack S3).

create or replace function core.unit_within(p_ancestor uuid, p_descendant uuid)
returns boolean
language sql
stable
as $$
  with recursive walk as (
    select id, parent_id from core.org_units where id = p_descendant
    union all
    select u.id, u.parent_id
    from core.org_units u join walk w on u.id = w.parent_id
  )
  select exists (select 1 from walk where id = p_ancestor)
$$;

comment on function core.unit_within(uuid, uuid) is
  'True when p_descendant is p_ancestor or sits beneath it. The Academy root is therefore inside every scope.';

create or replace function core.jwt_claim(p_key text)
returns text
language plpgsql
stable
as $$
declare
  claims jsonb;
begin
  begin
    claims := nullif(current_setting('request.jwt.claims', true), '')::jsonb;
  exception when others then
    return null;
  end;
  return claims ->> p_key;
end;
$$;

create or replace function core.current_aal()
returns text
language sql
stable
as $$
  select coalesce(core.jwt_claim('aal'), 'aal1')
$$;

comment on function core.current_aal() is
  'The authenticator assurance level of the request (Pack S4). Privileged actions need aal2.';


-- Inside a SECURITY DEFINER function current_user is the owner, so the privileged bypass
-- must read the request role, not current_user.
create or replace function core.is_privileged_context()
returns boolean
language sql
stable
as $$
  select coalesce(core.jwt_claim('role'), '') = 'service_role'
      or (core.jwt_claim('role') is null and session_user in ('postgres', 'supabase_admin'))
$$;

comment on function core.is_privileged_context() is
  'True for the service role and for migration or job sessions. Never true for a signed-in person.';

create or replace function core.is_staff(p_user uuid default core.current_actor())
returns boolean
language sql
stable
security definer
set search_path = core, pg_temp
as $$
  select exists (
    select 1 from core.profiles p
    where p.user_id = p_user and p.account_kind = 'staff' and p.status in ('active', 'invited')
  )
$$;

create or replace function core.has_role(
  p_role_type core.role_type,
  p_org_unit_type core.org_unit_type default null,
  p_org_unit_id uuid default null,
  p_user uuid default core.current_actor()
)
returns boolean
language sql
stable
security definer
set search_path = core, pg_temp
as $$
  select exists (
    select 1
    from core.role_assignments ra
    where ra.user_id = p_user
      and ra.role_type = p_role_type
      and ra.status in ('active', 'acting')
      and ra.scope_start_date <= current_date
      and (ra.scope_end_date is null or ra.scope_end_date >= current_date)
      and (p_org_unit_id is null or core.unit_within(ra.org_unit_id, p_org_unit_id))
  )
$$;

comment on function core.has_role(core.role_type, core.org_unit_type, uuid, uuid) is
  'True when the user holds the role, inside the requested unit when one is given. Every RLS policy calls this.';

create or replace function core.has_any_role(
  p_roles core.role_type[],
  p_org_unit_type core.org_unit_type default null,
  p_org_unit_id uuid default null,
  p_user uuid default core.current_actor()
)
returns boolean
language sql
stable
security definer
set search_path = core, pg_temp
as $$
  select exists (
    select 1
    from core.role_assignments ra
    where ra.user_id = p_user
      and ra.role_type = any (p_roles)
      and ra.status in ('active', 'acting')
      and ra.scope_start_date <= current_date
      and (ra.scope_end_date is null or ra.scope_end_date >= current_date)
      and (p_org_unit_id is null or core.unit_within(ra.org_unit_id, p_org_unit_id))
  )
$$;

create or replace function core.is_acting(
  p_user uuid,
  p_role_type core.role_type default null
)
returns boolean
language sql
stable
security definer
set search_path = core, pg_temp
as $$
  select exists (
    select 1 from core.role_assignments ra
    where ra.user_id = p_user
      and ra.status = 'acting'
      and (p_role_type is null or ra.role_type = p_role_type)
      and ra.scope_start_date <= current_date
      and (ra.scope_end_date is null or ra.scope_end_date >= current_date)
  )
$$;

comment on function core.is_acting(uuid, core.role_type) is
  'True while a time-boxed acting assignment is in force (D101).';

-- Resolve any group's record to its org unit, then check the caller's scope covers it.
create or replace function core.in_scope(
  p_user uuid,
  p_entity_type text,
  p_entity_id uuid
)
returns boolean
language sql
stable
security definer
set search_path = core, pg_temp
as $$
  with resolved as (
    select case
             when p_entity_type = 'org_unit' then p_entity_id
             else (select es.org_unit_id from core.entity_scopes es
                    where es.entity_type = p_entity_type and es.entity_id = p_entity_id)
           end as org_unit_id
  )
  select exists (
    select 1
    from core.role_assignments ra, resolved r
    where ra.user_id = p_user
      and r.org_unit_id is not null
      and ra.status in ('active', 'acting')
      and ra.scope_start_date <= current_date
      and (ra.scope_end_date is null or ra.scope_end_date >= current_date)
      and core.unit_within(ra.org_unit_id, r.org_unit_id)
  )
$$;

comment on function core.in_scope(uuid, text, uuid) is
  'True when the user holds any assignment covering the entity. Groups register records in core.entity_scopes.';

-- A Programme Lead sees the families inside the assignment, never the whole Academy (D69).
create or replace function core.programme_lead_scope(p_user uuid)
returns setof uuid
language sql
stable
security definer
set search_path = core, pg_temp
as $$
  with recursive roots as (
    select ra.org_unit_id
    from core.role_assignments ra
    where ra.user_id = p_user
      and ra.role_type = 'ProgrammeLead'
      and ra.status in ('active', 'acting')
      and ra.scope_start_date <= current_date
      and (ra.scope_end_date is null or ra.scope_end_date >= current_date)
  ),
  tree as (
    select u.id, u.unit_type
    from core.org_units u join roots r on r.org_unit_id = u.id
    union all
    select c.id, c.unit_type
    from core.org_units c join tree t on c.parent_id = t.id
  )
  select id from tree where unit_type = 'ProgrammeFamily'
$$;

comment on function core.programme_lead_scope(uuid) is
  'The programme families inside a Programme Lead''s assignment (D69). Empty for every other role.';

create or replace function core.is_recused(p_user uuid, p_case_ref text)
returns boolean
language plpgsql
stable
security definer
set search_path = core, pg_temp
as $$
begin
  return exists (
    select 1 from core.recusals r
    where r.user_id = p_user and r.case_ref = p_case_ref
  );
end;
$$;

comment on function core.is_recused(uuid, text) is
  'Blocks anyone who taught, marked, moderated, investigated, recommended or declared an interest in a case from its panel (D79).';

-- Student factor state (D103, CF4). Groups C and F call this before payment and data access.
create or replace function core.student_factor_enrolled(p_user uuid)
returns boolean
language plpgsql
stable
security definer
set search_path = core, pg_temp
as $$
begin
  return exists (
    select 1 from core.student_security s
    where s.user_id = p_user and s.second_factor_enrolled_at is not null
  );
end;
$$;

comment on function core.student_factor_enrolled(uuid) is
  'True once the student has enrolled a second factor. Group C and F read this before payment or student-data access (D103).';

create or replace function core.second_factor_satisfied(p_user uuid default core.current_actor())
returns boolean
language plpgsql
stable
security definer
set search_path = core, pg_temp
as $$
declare
  email_ttl_minutes integer := coalesce(core.get_setting_int('security.email_code_ttl_minutes'), 10);
  auth_time bigint;
begin
  if p_user is null then
    return false;
  end if;

  if core.current_aal() = 'aal2' then
    return true;
  end if;

  -- Email-code fallback (Pack S4): a short-lived, audited claim minted by the Edge Function.
  if core.jwt_claim('second_step') = 'email_code' then
    auth_time := coalesce(nullif(core.jwt_claim('auth_time'), '')::bigint, 0);
    if auth_time > extract(epoch from now())::bigint - (email_ttl_minutes * 60) then
      return true;
    end if;
  end if;

  return core.student_factor_enrolled(p_user);
end;
$$;

comment on function core.second_factor_satisfied(uuid) is
  'Session-level second-step check: aal2, a fresh audited email-code claim, or an enrolled factor (Pack S4).';

create or replace function core.require_aal2()
returns void
language plpgsql
stable
as $$
begin
  if core.current_aal() <> 'aal2' then
    raise exception 'This action needs a second factor (aal2)' using errcode = '42501';
  end if;
end;
$$;

comment on function core.require_aal2() is
  'Refuses a privileged write without a completed second factor (D18, Pack S4).';

-- D90 control 2: switching to Super Admin or System Admin needs a fresh factor.
create or replace function core.require_fresh_factor()
returns void
language plpgsql
stable
as $$
declare
  window_minutes integer := coalesce(core.get_setting_int('security.step_up_window_minutes'), 5);
  auth_time bigint;
begin
  perform core.require_aal2();
  auth_time := coalesce(nullif(core.jwt_claim('auth_time'), '')::bigint, 0);
  if auth_time <= extract(epoch from now())::bigint - (window_minutes * 60) then
    raise exception 'This action needs a factor verified in the last % minutes', window_minutes
      using errcode = '42501';
  end if;
end;
$$;

comment on function core.require_fresh_factor() is
  'D90 control 2 and the Pack S4 fallback: a step-up within the configured window.';

create or replace function core.requires_phishing_resistant_factor(p_role_type core.role_type)
returns boolean
language sql
stable
as $$
  select coalesce((select requires_phishing_resistant_factor from core.role_types where code = p_role_type), false)
$$;

create or replace function core.is_privileged_role_holder(p_user uuid default core.current_actor())
returns boolean
language sql
stable
security definer
set search_path = core, pg_temp
as $$
  select exists (
    select 1
    from core.role_assignments ra
    join core.role_types rt on rt.code = ra.role_type
    where ra.user_id = p_user
      and rt.requires_phishing_resistant_factor
      and ra.status in ('active', 'acting')
      and ra.scope_start_date <= current_date
      and (ra.scope_end_date is null or ra.scope_end_date >= current_date)
  )
$$;

create or replace function core.current_roles(p_user uuid default core.current_actor())
returns table (role_type core.role_type, org_unit_type core.org_unit_type, org_unit_id uuid,
               org_unit_name text, status core.role_status, scope_end_date date)
language sql
stable
security definer
set search_path = core, pg_temp
as $$
  select ra.role_type, ra.org_unit_type, ra.org_unit_id, ou.name, ra.status, ra.scope_end_date
  from core.role_assignments ra
  join core.org_units ou on ou.id = ra.org_unit_id
  where ra.user_id = p_user
    and ra.status in ('active', 'acting')
    and ra.scope_start_date <= current_date
    and (ra.scope_end_date is null or ra.scope_end_date >= current_date)
  order by ra.role_type
$$;

comment on function core.current_roles(uuid) is 'The caller''s roles in force today, for the app header and audit.';
