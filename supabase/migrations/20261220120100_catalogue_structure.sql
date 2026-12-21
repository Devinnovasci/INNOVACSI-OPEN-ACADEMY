-- B1: catalogue structure — Domains, programme families, programmes, levels, courses (§5, §5A).
-- Nothing academic is hardcoded: the 33 families and 99 levels arrive through the seed.

create table if not exists catalogue.domains (
  id uuid primary key default gen_random_uuid(),
  code text not null unique,
  name text not null,
  org_unit_id uuid not null references core.org_units(id) on delete restrict,
  status catalogue.domain_status not null default 'active',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint domains_code_format check (code ~ '^[A-Z]{3}$')
);

comment on table catalogue.domains is
  'The three Domains of §5A. A Domain separates programmes and owns a catalogue page and Programme Lead assignment; it adds no academic rule (D68).';

create table if not exists catalogue.programme_families (
  id uuid primary key default gen_random_uuid(),
  domain_id uuid not null references catalogue.domains(id) on delete restrict,
  code text not null unique,
  name text not null,
  org_unit_id uuid not null references core.org_units(id) on delete restrict,
  status catalogue.family_status not null default 'active',
  phased_out_at date,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint families_code_format check (code ~ '^(CLS|CMS|DAS)-[0-9]{2}$')
);

comment on table catalogue.programme_families is
  'The 33 programme families of §5A. Never hard-deleted: active, phased_out, archived (D26, D76).';

create index if not exists programme_families_domain_idx on catalogue.programme_families (domain_id);

-- One programme per family: one admission, nine months (§5).
create table if not exists catalogue.programmes (
  id uuid primary key default gen_random_uuid(),
  family_id uuid not null unique references catalogue.programme_families(id) on delete restrict,
  name text not null,
  duration_months integer not null default 9,
  org_unit_id uuid not null references core.org_units(id) on delete restrict,
  status catalogue.programme_status not null default 'active',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint programmes_duration check (duration_months = 9)
);

comment on table catalogue.programmes is
  'One programme per family, nine months, three levels (D20).';

create table if not exists catalogue.levels (
  id uuid primary key default gen_random_uuid(),
  programme_id uuid not null references catalogue.programmes(id) on delete cascade,
  level catalogue.level_code not null,
  ordinal smallint not null,
  published_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (programme_id, level),
  unique (programme_id, ordinal),
  constraint levels_ordinal_matches check (
    (level = 'beginner' and ordinal = 1)
    or (level = 'intermediate' and ordinal = 2)
    or (level = 'advanced' and ordinal = 3)
  )
);

comment on table catalogue.levels is
  'Beginner, Intermediate, Advanced inside one programme. The order is enforced (D20).';

create table if not exists catalogue.courses (
  id uuid primary key default gen_random_uuid(),
  code text not null unique,
  title text not null,
  course_hours numeric(5,1) not null check (course_hours > 0),
  status catalogue.course_status not null default 'draft',
  current_version integer not null default 1,
  owner_group text not null default 'D',
  published_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

comment on table catalogue.courses is
  'A course is its own record and may be cross-listed into several families (D80). Group D owns authoring; B stores hours and publication state (D75).';

create index if not exists courses_status_idx on catalogue.courses (status);

create table if not exists catalogue.course_levels (
  course_id uuid not null references catalogue.courses(id) on delete cascade,
  level_id uuid not null references catalogue.levels(id) on delete cascade,
  primary key (course_id, level_id)
);

comment on table catalogue.course_levels is
  'Cross-listing (D80). A course may sit at the same level in several families and in more than one Domain, and creates no academic rule linking them.';

create index if not exists course_levels_level_idx on catalogue.course_levels (level_id);

-- Every catalogue record is registered against its scope unit so A's in_scope() resolves it.
create or replace function catalogue.register_scope(
  p_entity_type text,
  p_entity_id uuid,
  p_org_unit_id uuid
)
returns void
language sql
security definer
set search_path = core, catalogue, pg_temp
as $$
  insert into core.entity_scopes (entity_type, entity_id, org_unit_id, registered_by)
  values (p_entity_type, p_entity_id, p_org_unit_id, core.current_actor())
  on conflict (entity_type, entity_id)
  do update set org_unit_id = excluded.org_unit_id;
$$;

create or replace function catalogue.create_domain(p_code text, p_name text)
returns uuid
language plpgsql
security definer
set search_path = core, catalogue, pg_temp
as $$
declare
  v_academy uuid;
  v_unit uuid;
  v_id uuid;
begin
  if not core.has_any_role(array['SuperAdmin', 'AcademicDirector']::core.role_type[]) then
    raise exception 'Only the Super Admin or the Academic Director creates a Domain' using errcode = '42501';
  end if;

  select id into v_academy from core.org_units where unit_type = 'Academy' limit 1;

  insert into core.org_units (unit_type, parent_id, code, name)
  values ('Domain', v_academy, p_code, p_name)
  returning id into v_unit;

  insert into catalogue.domains (code, name, org_unit_id)
  values (p_code, p_name, v_unit)
  returning id into v_id;

  perform catalogue.register_scope('domain', v_id, v_unit);
  perform audit.log('domain.created', 'domain', v_id::text, null, jsonb_build_object('code', p_code));
  return v_id;
end;
$$;

create or replace function catalogue.create_family(
  p_domain_id uuid,
  p_code text,
  p_name text
)
returns uuid
language plpgsql
security definer
set search_path = core, catalogue, pg_temp
as $$
declare
  v_domain catalogue.domains;
  v_unit uuid;
  v_family uuid;
  v_programme uuid;
begin
  if not core.has_any_role(array['SuperAdmin', 'AcademicDirector', 'ProgrammeLead']::core.role_type[]) then
    raise exception 'Only the Super Admin, Academic Director or a Programme Lead creates a family'
      using errcode = '42501';
  end if;

  select * into v_domain from catalogue.domains where id = p_domain_id;
  if v_domain.id is null then
    raise exception 'Unknown Domain %', p_domain_id using errcode = '23503';
  end if;
  if v_domain.status <> 'active' then
    raise exception 'Domain % is %', v_domain.code, v_domain.status using errcode = '23514';
  end if;

  insert into core.org_units (unit_type, parent_id, code, name)
  values ('ProgrammeFamily', v_domain.org_unit_id, p_code, p_name)
  returning id into v_unit;

  insert into catalogue.programme_families (domain_id, code, name, org_unit_id)
  values (p_domain_id, p_code, p_name, v_unit)
  returning id into v_family;

  insert into core.org_units (unit_type, parent_id, code, name)
  values ('Programme', v_unit, p_code || '/P', p_name || ' Programme')
  returning id into v_unit;

  insert into catalogue.programmes (family_id, name, org_unit_id)
  values (v_family, p_name || ' Programme', v_unit)
  returning id into v_programme;

  insert into catalogue.levels (programme_id, level, ordinal)
  values (v_programme, 'beginner', 1),
         (v_programme, 'intermediate', 2),
         (v_programme, 'advanced', 3);

  perform catalogue.register_scope('family', v_family, (select org_unit_id from catalogue.programme_families where id = v_family));
  perform catalogue.register_scope('programme', v_programme, v_unit);
  perform audit.log('family.created', 'family', v_family::text, null, jsonb_build_object('code', p_code));
  return v_family;
end;
$$;

-- Lifecycle: only the Super Admin changes it, and phased_out needs every cohort through Advanced (D76).
create or replace function catalogue.set_family_status(
  p_family uuid,
  p_status catalogue.family_status,
  p_reason text default null
)
returns void
language plpgsql
security definer
set search_path = core, catalogue, pg_temp
as $$
declare
  v_family catalogue.programme_families;
  v_open integer;
begin
  if not core.has_role('SuperAdmin') then
    raise exception 'Only the Super Admin changes a family lifecycle' using errcode = '42501';
  end if;

  select * into v_family from catalogue.programme_families where id = p_family;
  if v_family.id is null then
    raise exception 'Unknown family %', p_family using errcode = '23503';
  end if;

  if p_status = 'phased_out' then
    select count(*) into v_open
    from catalogue.cohorts c
    join catalogue.programmes p on p.id = c.programme_id
    where p.family_id = p_family
      and c.status in ('draft', 'active');

    if v_open > 0 then
      raise exception 'Family % still has % open cohort(s); it cannot be phased out (D76)', v_family.code, v_open
        using errcode = '23514';
    end if;
  end if;

  update catalogue.programme_families
     set status = p_status,
         phased_out_at = case when p_status = 'phased_out' then coalesce(phased_out_at, current_date) else phased_out_at end
   where id = p_family;

  update catalogue.programmes set status = p_status::text::catalogue.programme_status where family_id = p_family;

  perform audit.log('family.status_changed', 'family', p_family::text,
                    jsonb_build_object('from', v_family.status), jsonb_build_object('to', p_status, 'reason', p_reason));
end;
$$;

create or replace function catalogue.family_of_level(p_level uuid)
returns uuid
language sql
stable
security definer
set search_path = catalogue, pg_temp
as $$
  select p.family_id
  from catalogue.levels l
  join catalogue.programmes p on p.id = l.programme_id
  where l.id = p_level;
$$;

create or replace function catalogue.family_of_programme(p_programme uuid)
returns uuid
language sql
stable
security definer
set search_path = catalogue, pg_temp
as $$
  select family_id from catalogue.programmes where id = p_programme;
$$;

create or replace function catalogue.family_org_unit(p_family uuid)
returns uuid
language sql
stable
security definer
set search_path = catalogue, pg_temp
as $$
  select org_unit_id from catalogue.programme_families where id = p_family;
$$;

create or replace function catalogue.level_ordinal(p_level catalogue.level_code)
returns smallint
language sql
immutable
as $$
  select case p_level when 'beginner' then 1::smallint when 'intermediate' then 2::smallint else 3::smallint end;
$$;

create or replace function catalogue.next_level(p_level catalogue.level_code)
returns catalogue.level_code
language sql
immutable
as $$
  select case p_level when 'beginner' then 'intermediate'::catalogue.level_code
                      when 'intermediate' then 'advanced'::catalogue.level_code
                      else null end;
$$;

-- A level is ready for publication only when every course attached to it is published (D75).
create or replace function catalogue.level_content_ready(p_level uuid)
returns boolean
language sql
stable
security definer
set search_path = catalogue, pg_temp
as $$
  select exists (select 1 from catalogue.course_levels cl where cl.level_id = p_level)
     and not exists (
       select 1
       from catalogue.course_levels cl
       join catalogue.courses c on c.id = cl.course_id
       where cl.level_id = p_level
         and c.status <> 'published'
     );
$$;

create or replace function catalogue.courses_of_level(p_level uuid)
returns table (course_id uuid, code text, title text, course_hours numeric, status catalogue.course_status)
language sql
stable
security definer
set search_path = catalogue, pg_temp
as $$
  select c.id, c.code, c.title, c.course_hours, c.status
  from catalogue.course_levels cl
  join catalogue.courses c on c.id = cl.course_id
  where cl.level_id = p_level
  order by c.code;
$$;

create or replace function catalogue.attach_course(p_course uuid, p_level uuid)
returns void
language plpgsql
security definer
set search_path = core, catalogue, pg_temp
as $$
begin
  if not core.has_any_role(array['SuperAdmin', 'ProgrammeLead', 'CurriculumQualityLead']::core.role_type[]) then
    raise exception 'Only a Programme Lead or the Curriculum and Quality Lead cross-lists a course'
      using errcode = '42501';
  end if;

  insert into catalogue.course_levels (course_id, level_id) values (p_course, p_level)
  on conflict do nothing;

  perform audit.log('course.attached', 'level', p_level::text, null, jsonb_build_object('course_id', p_course));
end;
$$;

-- A course cannot exceed the per-course cap (§7: at most 50 hours).
create or replace function catalogue.enforce_course_hours()
returns trigger
language plpgsql
security definer
set search_path = core, catalogue, pg_temp
as $$
declare
  v_cap integer;
begin
  v_cap := coalesce(core.get_setting_int('catalogue.course_max_hours'), 50);
  if new.course_hours > v_cap then
    raise exception 'Course % declares % hours; the cap is % (D38, §7)', new.code, new.course_hours, v_cap
      using errcode = '23514';
  end if;
  return new;
end;
$$;

drop trigger if exists courses_enforce_hours on catalogue.courses;
create trigger courses_enforce_hours
  before insert or update of course_hours on catalogue.courses
  for each row execute function catalogue.enforce_course_hours();

-- D owns authoring; B records the course it publishes, with its hours and version (D75, D80).
create or replace function catalogue.upsert_course(
  p_code text,
  p_title text,
  p_course_hours numeric,
  p_status catalogue.course_status default 'draft'
)
returns uuid
language plpgsql
security definer
set search_path = core, catalogue, pg_temp
as $$
declare
  v_id uuid;
  v_before catalogue.courses;
begin
  if not core.has_any_role(array['ProgrammeLead', 'CurriculumQualityLead', 'SuperAdmin']::core.role_type[]) then
    raise exception 'Only a Programme Lead or the Curriculum and Quality Lead records a course'
      using errcode = '42501';
  end if;

  select * into v_before from catalogue.courses where code = p_code;

  insert into catalogue.courses (code, title, course_hours, status, published_at)
  values (p_code, p_title, p_course_hours, p_status,
          case when p_status = 'published' then now() else null end)
  on conflict (code) do update
    set title = excluded.title,
        course_hours = excluded.course_hours,
        status = excluded.status,
        current_version = case
          when v_before.title is distinct from excluded.title
            or v_before.course_hours is distinct from excluded.course_hours
          then v_before.current_version + 1
          else v_before.current_version
        end,
        published_at = case
          when excluded.status = 'published' then coalesce(v_before.published_at, now())
          else v_before.published_at
        end,
        updated_at = now()
  returning id into v_id;

  perform audit.log('course.recorded', 'course', v_id::text,
                    case when v_before.id is null then null else to_jsonb(v_before) end,
                    jsonb_build_object('code', p_code, 'hours', p_course_hours, 'status', p_status));
  return v_id;
end;
$$;
