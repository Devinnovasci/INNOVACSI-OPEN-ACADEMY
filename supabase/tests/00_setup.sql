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
drop function if exists tests.mk_staff(text, core.role_type, core.org_unit_type, uuid);
create or replace function tests.mk_staff(
  p_email text,
  p_role core.role_type,
  p_unit_type core.org_unit_type default 'Academy',
  p_unit_id uuid default null,
  p_end date default null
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
    (user_id, role_type, org_unit_type, org_unit_id, scope_start_date, scope_end_date, status)
  values (uid, p_role, p_unit_type, unit, current_date - 1, p_end, 'active');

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

-- E: a course record for the assessment tests.
drop function if exists tests.mk_student(text, uuid);
create or replace function tests.mk_course(p_code text)
returns uuid
language plpgsql
as $$
declare
  v_id uuid;
begin
  insert into catalogue.courses (code, title, course_hours, status)
  values (p_code, p_code || ' Course', 20, 'published')
  on conflict (code) do update set title = excluded.title
  returning id into v_id;
  return v_id;
end;
$$;

-- E: a student on a run, with a verified second factor and full access.
create or replace function tests.mk_student(p_email text, p_run uuid, p_factor boolean default true)
returns uuid
language plpgsql
as $$
declare
  uid uuid := tests.mk_profile(p_email, 'student', 'active');
  v_run catalogue.level_runs;
  v_programme uuid;
  v_section uuid;
begin
  select * into v_run from catalogue.level_runs where id = p_run;
  select programme_id into v_programme from catalogue.cohorts where id = v_run.cohort_id;

  select id into v_section from catalogue.sections where level_run_id = p_run order by label limit 1;
  if v_section is null then
    insert into catalogue.sections (level_run_id, label, cap, status)
    values (p_run, 'A', 30, 'open')
    returning id into v_section;
  end if;

  if p_factor then
    insert into core.student_security (user_id, second_factor_enrolled_at)
    values (uid, now())
    on conflict (user_id) do update set second_factor_enrolled_at = now();
  end if;

  insert into catalogue.student_level_progress
    (student_id, programme_id, level, level_run_id, section_id, result, status, access, orientation_completed_at)
  values (uid, v_programme, v_run.level, p_run, v_section, 'in_progress', 'active', 'full', now());

  return uid;
end;
$$;

-- E: an active item in a course bank, inserted directly so a test can size the bank.
create or replace function tests.mk_item(p_course uuid, p_topic text, p_n integer, p_author uuid)
returns void
language plpgsql
as $$
begin
  for i in 1..p_n loop
    insert into assessment.question_items
      (course_id, author, status, stem, options, item_key, difficulty, topic)
    values (p_course, p_author, 'active',
            p_topic || ' question ' || i,
            jsonb_build_array(jsonb_build_object('key', 'A', 'text', 'Yes'),
                              jsonb_build_object('key', 'B', 'text', 'No'),
                              jsonb_build_object('key', 'C', 'text', 'Maybe')),
            'A', 'medium', p_topic);
  end loop;
end;
$$;

-- E: a delivery record, so an instructor may mark the course on that run.
create or replace function tests.mk_delivery(
  p_run uuid,
  p_course uuid,
  p_instructor uuid,
  p_backup uuid,
  p_section uuid default null
)
returns void
language plpgsql
as $$
begin
  insert into learning.deliveries
    (level_run_id, course_id, section_id, instructor_id, backup_instructor_id, status)
  values (p_run, p_course, p_section, p_instructor, p_backup, 'confirmed')
  on conflict do nothing;
end;
$$;

-- The helpers are called while the session is switched to `authenticated`.
grant usage on schema tests to authenticated, anon;
grant execute on all functions in schema tests to authenticated, anon;

-- This file prepares the suite rather than asserting anything, so it reports one passing line.
select plan(1);
select pass('Foundation test helpers installed');
select * from finish();

-- D: the full authoring pass, so a published course exists with a passing weak-computer test.
create or replace function tests.mk_published_course(
  p_instructor uuid,
  p_cql uuid,
  p_pl uuid,
  p_ad uuid,
  p_course uuid,
  p_hours numeric default 20
)
returns uuid
language plpgsql
as $$
declare
  v_claims text := current_setting('request.jwt.claims', true);
  v_version uuid;
  v_module uuid;
  v_video uuid;
  v_reading uuid;
  v_code text;
  v_title text;
begin
  select code, title into v_code, v_title from catalogue.courses where id = p_course;

  perform set_config('request.jwt.claims',
    jsonb_build_object('sub', p_instructor, 'role', 'authenticated', 'aal', 'aal2')::text, true);
  v_version := learning.create_version(p_course, p_hours);
  perform learning.set_guide(v_version, 'RDKit 2024.03', 'Google Colab free tier',
                             '{"cores": 4, "memory_gb": 8, "disk_gb": 30}'::jsonb, 'pack-1', false);
  v_module := learning.add_module(v_version, 1, 'Foundations');
  v_video := learning.add_lesson(v_module, 1, 'Welcome', 'video', p_hours / 2, 'stream-1');
  v_reading := learning.add_lesson(v_module, 2, 'Open paper', 'reading', p_hours / 2);
  perform learning.add_lesson_media(v_video, 'stream-1', 'captions-1', 'transcript-1');
  perform learning.add_licence(v_version, 'reading', 'https://example.org/open-paper', 'CC-BY-4.0', true);
  perform learning.add_licence(v_version, 'dataset', 'pack-1', 'CC0-1.0', true);

  perform set_config('request.jwt.claims',
    jsonb_build_object('sub', p_cql, 'role', 'authenticated', 'aal', 'aal2')::text, true);
  perform learning.record_weak_computer_test(v_version, 'pass', 'Runs in 4 cores and 8 GB on the reduced pack');

  perform set_config('request.jwt.claims',
    jsonb_build_object('sub', p_instructor, 'role', 'authenticated', 'aal', 'aal2')::text, true);
  perform learning.submit_version(v_version);

  perform set_config('request.jwt.claims',
    jsonb_build_object('sub', p_cql, 'role', 'authenticated', 'aal', 'aal2')::text, true);
  perform learning.record_quality_review(v_version, '{"structure": true}'::jsonb, 'passed');

  perform set_config('request.jwt.claims',
    jsonb_build_object('sub', p_pl, 'role', 'authenticated', 'aal', 'aal2')::text, true);
  perform learning.approve_version(v_version);

  perform set_config('request.jwt.claims',
    jsonb_build_object('sub', p_ad, 'role', 'authenticated', 'aal', 'aal2')::text, true);
  perform learning.approve_as_director(v_version);

  perform set_config('request.jwt.claims',
    jsonb_build_object('sub', p_cql, 'role', 'authenticated', 'aal', 'aal2')::text, true);
  perform learning.publish_version(v_version);

  perform set_config('request.jwt.claims', coalesce(v_claims, ''), true);
  return v_version;
end;
$$;

-- D: an instructor who has applied, been vetted, onboarded and qualified for one course.
drop function if exists tests.mk_onboarded_instructor(text, uuid, uuid, uuid, uuid, uuid);
create or replace function tests.mk_onboarded_instructor(
  p_user uuid,
  p_domain uuid,
  p_course uuid,
  p_ao uuid,
  p_pl uuid,
  p_cql uuid
)
returns uuid
language plpgsql
as $$
declare
  v_claims text := current_setting('request.jwt.claims', true);
  v_user uuid := p_user;
  v_application uuid;
  v_member uuid;
begin
  perform set_config('request.jwt.claims',
    jsonb_build_object('sub', v_user, 'role', 'authenticated', 'aal', 'aal2')::text, true);
  v_application := learning.apply_to_pool(p_domain, 'instructor', 'cv-1', 'certs-1', 'refs-1',
                                          'sample-1', true, 'MSc', 6, true);

  perform set_config('request.jwt.claims',
    jsonb_build_object('sub', p_ao, 'role', 'authenticated', 'aal', 'aal2')::text, true);
  perform learning.check_pool_identity(v_application);

  select id into v_member from learning.pool_applications where id = v_application;

  perform set_config('request.jwt.claims',
    jsonb_build_object('sub', p_pl, 'role', 'authenticated', 'aal', 'aal2')::text, true);
  perform learning.decide_pool_application(v_application, 'approved', array[p_course]);

  perform set_config('request.jwt.claims',
    jsonb_build_object('sub', p_cql, 'role', 'authenticated', 'aal', 'aal2')::text, true);
  perform learning.approve_qualification(v_user, p_course);

  perform set_config('request.jwt.claims',
    jsonb_build_object('sub', p_pl, 'role', 'authenticated', 'aal', 'aal2')::text, true);
  perform learning.onboard_pool_member(
    (select pool_member_id from learning.pool_applications where id = v_application),
    'contract-1', 4);

  perform set_config('request.jwt.claims', coalesce(v_claims, ''), true);
  return v_user;
end;
$$;

-- D: an instructor account, time-boxed to a cohort (D25), with a verified factor.
create or replace function tests.mk_instructor(p_email text)
returns uuid
language plpgsql
as $$
declare
  uid uuid := tests.mk_profile(p_email, 'staff', 'invited');
begin
  insert into auth.mfa_factors (id, user_id, factor_type, status, created_at, updated_at)
  values (gen_random_uuid(), uid, 'totp', 'verified', now(), now());
  update core.profiles set status = 'active' where user_id = uid;

  insert into core.role_assignments
    (user_id, role_type, org_unit_type, org_unit_id, scope_start_date, scope_end_date, status)
  values (uid, 'Instructor', 'Cohort',
          (select id from core.org_units where unit_type = 'Cohort' and code = 'CLS-01-2027-01'),
          current_date - 1, current_date + 120, 'active');
  return uid;
end;
$$;

-- D: a mentor account, time-boxed to a cohort (D25), with a verified factor.
create or replace function tests.mk_mentor(p_email text)
returns uuid
language plpgsql
as $$
declare
  uid uuid := tests.mk_profile(p_email, 'staff', 'invited');
begin
  insert into auth.mfa_factors (id, user_id, factor_type, status, created_at, updated_at)
  values (gen_random_uuid(), uid, 'totp', 'verified', now(), now());
  update core.profiles set status = 'active' where user_id = uid;

  insert into core.role_assignments
    (user_id, role_type, org_unit_type, org_unit_id, scope_start_date, scope_end_date, status)
  values (uid, 'MentorTA', 'Cohort',
          (select id from core.org_units where unit_type = 'Cohort' and code = 'CLS-01-2027-01'),
          current_date - 1, current_date + 120, 'active');
  return uid;
end;
$$;

-- D: a mentor who has applied, been vetted and onboarded (CF8).
create or replace function tests.mk_onboarded_mentor(
  p_user uuid,
  p_domain uuid,
  p_ao uuid,
  p_pl uuid
)
returns uuid
language plpgsql
as $$
declare
  v_claims text := current_setting('request.jwt.claims', true);
  v_application uuid;
begin
  perform set_config('request.jwt.claims',
    jsonb_build_object('sub', p_user, 'role', 'authenticated', 'aal', 'aal2')::text, true);
  v_application := learning.apply_to_pool(p_domain, 'mentor', 'cv-m', 'certs-m', 'refs-m',
                                          'sample-m', true, 'BSc', 3, true);

  perform set_config('request.jwt.claims',
    jsonb_build_object('sub', p_ao, 'role', 'authenticated', 'aal', 'aal2')::text, true);
  perform learning.check_pool_identity(v_application);

  perform set_config('request.jwt.claims',
    jsonb_build_object('sub', p_pl, 'role', 'authenticated', 'aal', 'aal2')::text, true);
  perform learning.decide_pool_application(v_application, 'approved', array[]::uuid[]);
  perform learning.onboard_pool_member(
    (select pool_member_id from learning.pool_applications where id = v_application),
    'contract-m', 4);

  perform set_config('request.jwt.claims', coalesce(v_claims, ''), true);
  return p_user;
end;
$$;

-- G: a student who finished the programme, with final results and a complete identity record.
create or replace function tests.mk_graduate(
  p_email text,
  p_programme uuid,
  p_runs uuid[],
  p_direct boolean default false
)
returns uuid
language plpgsql
as $$
declare
  v_levels catalogue.level_code[] := array['beginner', 'intermediate', 'advanced']::catalogue.level_code[];
  uid uuid := tests.mk_student(p_email, p_runs[1]);
  v_i integer;
begin
  for v_i in 1..3 loop
    if v_i = 1 then
      update catalogue.student_level_progress
         set result = (case when p_direct then 'exempt' else 'passed' end)::catalogue.progress_result,
             status = 'completed'::catalogue.progress_status
       where student_id = uid and level_run_id = p_runs[1];
    else
      insert into catalogue.student_level_progress
        (student_id, programme_id, level, level_run_id, result, status, access, orientation_completed_at)
      values (uid, p_programme, v_levels[v_i], p_runs[v_i], 'passed', 'completed', 'full', now());
    end if;
  end loop;

  for v_i in 1..3 loop
    if not (p_direct and v_i = 1) then
      insert into assessment.results
        (student_id, level_run_id, programme_id, level, tests, project, exam, total, band,
         status, provisional, published_at, final_on, finalised_at)
      values (uid, p_runs[v_i], p_programme, v_levels[v_i], 70, 70, 70, 70, 'merit',
              'final', false, now(), current_date, now())
      on conflict (student_id, level_run_id) do nothing;
    end if;
  end loop;

  insert into admissions.persons (student_id, user_id, full_name, date_of_birth, country_code)
  values ('ISO-' || upper(substr(md5(p_email), 1, 8)), uid, 'Graduate ' || p_email,
          '1995-01-01', 'NG')
  on conflict (student_id) do nothing;

  return uid;
end;
$$;

comment on function tests.mk_graduate is
  'G: three level results and a person record, so clearance and the certificate can be exercised.';
