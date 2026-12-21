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


-- C: a staff account with a verified factor and a role in one call (D18).
create or replace function tests.mk_staff(
  p_email text,
  p_role core.role_type,
  p_unit_type core.org_unit_type default 'Academy',
  p_unit_id uuid default null
)
returns uuid
language plpgsql
as $$
declare
  uid uuid := tests.mk_profile(p_email, 'staff', 'invited');
  unit uuid := coalesce(p_unit_id, tests.academy_id());
begin
  insert into auth.mfa_factors (id, user_id, factor_type, status, created_at, updated_at)
  values (gen_random_uuid(), uid, 'totp', 'verified', now(), now());

  insert into core.role_assignments
    (user_id, role_type, org_unit_type, org_unit_id, scope_start_date, status)
  values (uid, p_role, p_unit_type, unit, current_date - 1, 'active');

  return uid;
end;
$$;

-- C: the Monday on or after today plus p_days, so a run window stays inside the calendar.
create or replace function tests.monday_after(p_days integer)
returns date
language sql
immutable
as $$
  select d + ((8 - extract(isodow from d)::int) % 7)
  from (select current_date + p_days as d) x;
$$;

-- C: an intake, a cohort and a level run, built by the roles that own each step.
create or replace function tests.mk_run(
  p_ad uuid,
  p_reg uuid,
  p_programme uuid,
  p_starts date,
  p_level catalogue.level_code default 'beginner',
  p_intake_kind catalogue.intake_kind default 'regular'
)
returns uuid
language plpgsql
as $$
declare
  v_claims text := current_setting('request.jwt.claims', true);
  v_intake uuid;
  v_cohort uuid;
  v_run uuid;
begin
  perform set_config('request.jwt.claims',
    jsonb_build_object('sub', p_ad, 'role', 'authenticated', 'aal', 'aal2')::text, true);
  v_intake := catalogue.create_intake(extract(year from p_starts)::int, p_intake_kind, p_starts);

  perform set_config('request.jwt.claims',
    jsonb_build_object('sub', p_reg, 'role', 'authenticated', 'aal', 'aal2')::text, true);
  v_cohort := catalogue.create_cohort(p_programme, v_intake, p_level);
  v_run := catalogue.create_level_run(
    v_cohort, p_level, p_starts,
    (case when p_intake_kind = 'direct_entry' then 'direct_entry' else 'new' end)::catalogue.run_kind);

  perform set_config('request.jwt.claims', coalesce(v_claims, ''), true);
  return v_run;
end;
$$;

-- C: two published courses on a level, so direct entry and publishing are possible.
create or replace function tests.mk_content(
  p_cql uuid,
  p_programme uuid,
  p_level catalogue.level_code,
  p_prefix text
)
returns void
language plpgsql
as $$
declare
  v_claims text := current_setting('request.jwt.claims', true);
  v_level uuid;
begin
  perform set_config('request.jwt.claims',
    jsonb_build_object('sub', p_cql, 'role', 'authenticated', 'aal', 'aal2')::text, true);

  select id into v_level from catalogue.levels where programme_id = p_programme and level = p_level;

  perform catalogue.upsert_course(p_prefix || '-A', p_prefix || ' Foundations', 33, 'published');
  perform catalogue.upsert_course(p_prefix || '-B', p_prefix || ' Practice', 33, 'published');

  perform catalogue.attach_course((select id from catalogue.courses where code = p_prefix || '-A'), v_level);
  perform catalogue.attach_course((select id from catalogue.courses where code = p_prefix || '-B'), v_level);

  perform set_config('request.jwt.claims', coalesce(v_claims, ''), true);
end;
$$;

-- The helpers are called while the session is switched to `authenticated`.
grant usage on schema tests to authenticated, anon;
grant execute on all functions in schema tests to authenticated, anon;

-- This file prepares the suite rather than asserting anything, so it reports one passing line.
select plan(1);
select pass('Foundation test helpers installed');
select * from finish();
