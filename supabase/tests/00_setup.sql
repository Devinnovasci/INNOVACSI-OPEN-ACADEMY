-- pgTAP setup shared by the Foundation suite. Committed once, before the test files run.

create extension if not exists pgtap;

create schema if not exists tests;

-- GoTrue creates auth.mfa_factors on a hosted project; the bare image does not have it.
-- The suite installs a faithful stand-in so the A3 enforcement can be exercised.
do $$
begin
  if to_regclass('auth.mfa_factors') is null then
    create table auth.mfa_factors (
      id uuid primary key default gen_random_uuid(),
      user_id uuid not null references auth.users(id) on delete cascade,
      friendly_name text,
      factor_type text not null,
      status text not null,
      created_at timestamptz not null default now(),
      updated_at timestamptz not null default now()
    );
  end if;
end;
$$;

select core.install_auth_factor_triggers();

create or replace function tests.mk_user(p_email text)
returns uuid
language plpgsql
as $$
declare
  uid uuid := gen_random_uuid();
begin
  insert into auth.users
    (id, instance_id, aud, role, email, encrypted_password, created_at, updated_at,
     raw_app_meta_data, raw_user_meta_data)
  values
    (uid, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated',
     p_email, 'x', now(), now(), '{}'::jsonb, '{}'::jsonb);
  return uid;
end;
$$;

create or replace function tests.mk_profile(
  p_email text,
  p_kind core.account_kind default 'staff',
  p_status core.account_status default 'invited'
)
returns uuid
language plpgsql
as $$
declare
  uid uuid := tests.mk_user(p_email);
begin
  insert into core.profiles (user_id, account_kind, student_id, display_name, email, status)
  values (uid, p_kind,
          case when p_kind = 'student' then 'ISOA-' || lpad((random() * 100000)::int::text, 6, '0') end,
          split_part(p_email, '@', 1), p_email, p_status);
  return uid;
end;
$$;

create or replace function tests.academy_id()
returns uuid
language sql
stable
as $$ select id from core.org_units where unit_type = 'Academy' $$;

create or replace function tests.unit(p_type core.org_unit_type, p_code text)
returns uuid
language sql
stable
as $$ select id from core.org_units where unit_type = p_type and code = p_code $$;

create or replace function tests.mk_role(
  p_user uuid,
  p_role core.role_type,
  p_unit_type core.org_unit_type,
  p_unit_id uuid,
  p_end date default null,
  p_status core.role_status default 'active'
)
returns uuid
language plpgsql
as $$
declare
  new_id uuid;
begin
  insert into core.role_assignments
    (user_id, role_type, org_unit_type, org_unit_id, scope_start_date, scope_end_date, status)
  values (p_user, p_role, p_unit_type, p_unit_id, current_date - 1, p_end, p_status)
  returning id into new_id;
  return new_id;
end;
$$;

create or replace function tests.login(p_user uuid, p_aal text default 'aal2')
returns void
language plpgsql
as $$
begin
  perform set_config('request.jwt.claims',
    jsonb_build_object('sub', p_user, 'role', 'authenticated', 'aal', p_aal,
                       'auth_time', extract(epoch from now())::bigint)::text, true);
  perform set_config('role', 'authenticated', true);
end;
$$;

create or replace function tests.logout()
returns void
language plpgsql
as $$
begin
  perform set_config('request.jwt.claims', '', true);
  execute 'reset role';
end;
$$;

-- A small scope tree: two Domains, two families, a programme, a cohort and a section.
insert into core.org_units (unit_type, parent_id, code, name)
values ('Domain', tests.academy_id(), 'CLS', 'Computational Life Sciences')
on conflict (unit_type, code) do nothing;

insert into core.org_units (unit_type, parent_id, code, name)
values ('Domain', tests.academy_id(), 'CMS', 'Computational Molecular Sciences')
on conflict (unit_type, code) do nothing;

insert into core.org_units (unit_type, parent_id, code, name)
select 'ProgrammeFamily', id, 'CLS-01', 'Bioinformatics'
from core.org_units where unit_type = 'Domain' and code = 'CLS'
on conflict (unit_type, code) do nothing;

insert into core.org_units (unit_type, parent_id, code, name)
select 'ProgrammeFamily', id, 'CMS-01', 'Quantum Chemistry'
from core.org_units where unit_type = 'Domain' and code = 'CMS'
on conflict (unit_type, code) do nothing;

insert into core.org_units (unit_type, parent_id, code, name)
select 'Programme', id, 'CLS-01-BEG', 'Bioinformatics Beginner'
from core.org_units where unit_type = 'ProgrammeFamily' and code = 'CLS-01'
on conflict (unit_type, code) do nothing;

insert into core.org_units (unit_type, parent_id, code, name)
select 'Cohort', id, 'CLS-01-2027-01', 'Bioinformatics January 2027'
from core.org_units where unit_type = 'Programme' and code = 'CLS-01-BEG'
on conflict (unit_type, code) do nothing;

insert into core.org_units (unit_type, parent_id, code, name)
select 'Section', id, 'CLS-01-2027-01-A', 'Section A'
from core.org_units where unit_type = 'Cohort' and code = 'CLS-01-2027-01'
on conflict (unit_type, code) do nothing;

-- The helpers are called while the session is switched to `authenticated`.
grant usage on schema tests to authenticated, anon;
grant execute on all functions in schema tests to authenticated, anon;

-- This file prepares the suite rather than asserting anything, so it reports one passing line.
select plan(1);
select pass('Foundation test helpers installed');
select * from finish();
