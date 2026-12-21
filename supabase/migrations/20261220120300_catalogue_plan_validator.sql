-- B3: the 13-week level plan and the content-hours validator (§7, D38, D39, D40, D45).
-- The template is data; the validator is the gate a level must pass before publication.

create table if not exists catalogue.plan_templates (
  id uuid primary key default gen_random_uuid(),
  version integer not null unique,
  active boolean not null default false,
  weekly_cap_hours numeric(4,1) not null,
  course_hours numeric(5,1) not null,
  project_hours numeric(5,1) not null,
  assessment_hours numeric(5,1) not null,
  reserve_hours numeric(4,1) not null,
  unused_hours numeric(4,1) not null default 0,
  created_at timestamptz not null default now()
);

comment on table catalogue.plan_templates is
  'The 13-week plan of §7 as data: 66 course, 25 project, 21.5 assessment, 7 reserve, 0.5 unused, 120 cap.';

create unique index if not exists plan_templates_one_active on catalogue.plan_templates (active) where active;

create table if not exists catalogue.plan_template_weeks (
  template_id uuid not null references catalogue.plan_templates(id) on delete cascade,
  week_no smallint not null check (week_no between 1 and 13),
  course_hours numeric(4,1) not null,
  project_hours numeric(4,1) not null,
  assessment_hours numeric(4,1) not null,
  milestone text,
  primary key (template_id, week_no)
);

create table if not exists catalogue.level_plan_weeks (
  level_run_id uuid not null references catalogue.level_runs(id) on delete cascade,
  week_no smallint not null check (week_no between 1 and 13),
  week_start date not null,
  week_end date not null,
  course_hours numeric(4,1) not null,
  project_hours numeric(4,1) not null,
  assessment_hours numeric(4,1) not null,
  total_hours numeric(4,1) not null,
  milestone text,
  primary key (level_run_id, week_no)
);

comment on table catalogue.level_plan_weeks is
  'The generated plan for one run: 13 weeks from the start Monday, shifted by breaks (D64).';

create or replace function catalogue.active_template()
returns catalogue.plan_templates
language sql
stable
security definer
set search_path = catalogue, pg_temp
as $$
  select * from catalogue.plan_templates where active limit 1;
$$;

create or replace function catalogue.generate_plan(p_run uuid)
returns integer
language plpgsql
security definer
set search_path = core, catalogue, pg_temp
as $$
declare
  v_run catalogue.level_runs;
  v_template catalogue.plan_templates;
  v_weeks integer;
begin
  if not core.has_any_role(array['Registrar', 'SuperAdmin', 'CurriculumQualityLead']::core.role_type[]) then
    raise exception 'Only the Registrar or the Curriculum and Quality Lead generates a plan' using errcode = '42501';
  end if;

  select * into v_run from catalogue.level_runs where id = p_run;
  if v_run.id is null then
    raise exception 'Unknown level run %', p_run using errcode = '23503';
  end if;

  v_template := catalogue.active_template();
  if v_template.id is null then
    raise exception 'No active plan template; seed one first' using errcode = '23514';
  end if;

  delete from catalogue.level_plan_weeks where level_run_id = p_run;

  insert into catalogue.level_plan_weeks (
    level_run_id, week_no, week_start, week_end, course_hours, project_hours,
    assessment_hours, total_hours, milestone
  )
  select p_run,
         w.week_no,
         v_run.starts_on + ((w.week_no - 1) * 7),
         v_run.starts_on + ((w.week_no - 1) * 7) + 6,
         w.course_hours,
         w.project_hours,
         w.assessment_hours,
         w.course_hours + w.project_hours + w.assessment_hours,
         w.milestone
  from catalogue.plan_template_weeks w
  where w.template_id = v_template.id
  order by w.week_no;

  select count(*) into v_weeks from catalogue.level_plan_weeks where level_run_id = p_run;

  perform audit.log('run.plan_generated', 'level_run', p_run::text, null,
                    jsonb_build_object('weeks', v_weeks, 'template_version', v_template.version));
  return v_weeks;
end;
$$;

create or replace function catalogue.level_hours(p_level uuid)
returns table (
  course_hours numeric,
  project_hours numeric,
  assessment_hours numeric,
  reserve_hours numeric,
  unused_hours numeric,
  total_hours numeric,
  course_count integer
)
language sql
stable
security definer
set search_path = catalogue, pg_temp
as $$
  with t as (select * from catalogue.active_template()),
  c as (
    select coalesce(sum(courses.course_hours), 0) as hours, count(*)::integer as n
    from catalogue.course_levels cl
    join catalogue.courses courses on courses.id = cl.course_id
    where cl.level_id = p_level
  )
  select c.hours,
         t.project_hours,
         t.assessment_hours,
         t.reserve_hours,
         t.unused_hours,
         c.hours + t.project_hours + t.assessment_hours + t.reserve_hours + t.unused_hours,
         c.n
  from c, t;
$$;

-- The validator of §7. One row per rule so a page can show what failed and why.
create or replace function catalogue.validate_level_hours(p_level uuid)
returns table (rule text, ok boolean, detail text)
language plpgsql
stable
security definer
set search_path = core, catalogue, pg_temp
as $$
declare
  h record;
  v_cap numeric;
  v_course_cap numeric;
  v_project_cap numeric;
  v_assessment_cap numeric;
  v_reserve_cap numeric;
  v_min_courses integer;
begin
  select * into h from catalogue.level_hours(p_level);

  v_cap := coalesce(core.get_setting_numeric('catalogue.level_hours'), 120);
  v_course_cap := coalesce(core.get_setting_numeric('catalogue.course_bucket_hours'), 66);
  v_project_cap := coalesce(core.get_setting_numeric('catalogue.project_bucket_hours'), 25);
  v_assessment_cap := coalesce(core.get_setting_numeric('catalogue.assessment_bucket_hours'), 22);
  v_reserve_cap := coalesce(core.get_setting_numeric('catalogue.reserve_bucket_hours'), 7);
  v_min_courses := coalesce(core.get_setting_int('catalogue.min_courses_per_level'), 2);

  return query select 'total_at_most_level_hours'::text, h.total_hours <= v_cap,
    format('%s of %s hours', h.total_hours, v_cap);

  return query select 'course_bucket'::text, h.course_hours <= v_course_cap,
    format('%s of %s course hours', h.course_hours, v_course_cap);

  return query select 'project_bucket'::text, h.project_hours <= v_project_cap,
    format('%s of %s project hours', h.project_hours, v_project_cap);

  return query select 'assessment_bucket'::text, h.assessment_hours <= v_assessment_cap,
    format('%s of %s assessment hours', h.assessment_hours, v_assessment_cap);

  return query select 'reserve_bucket'::text, h.reserve_hours <= v_reserve_cap,
    format('%s of %s reserve hours', h.reserve_hours, v_reserve_cap);

  return query select 'at_least_two_courses'::text, h.course_count >= v_min_courses,
    format('%s course(s)', h.course_count);

  return query select 'each_course_at_most_course_max'::text,
    not exists (
      select 1 from catalogue.course_levels cl
      join catalogue.courses c on c.id = cl.course_id
      where cl.level_id = p_level
        and c.course_hours > coalesce(core.get_setting_numeric('catalogue.course_max_hours'), 50)
    ),
    'every attached course is within its own cap'::text;
end;
$$;

create or replace function catalogue.assert_level_hours(p_level uuid)
returns void
language plpgsql
stable
security definer
set search_path = catalogue, pg_temp
as $$
declare
  v_failed record;
begin
  select * into v_failed from catalogue.validate_level_hours(p_level) where not ok limit 1;
  if v_failed.rule is not null then
    raise exception 'Level hours invalid: % (%)', v_failed.rule, v_failed.detail using errcode = '23514';
  end if;
end;
$$;

-- No week in a generated plan may exceed the weekly cap.
create or replace function catalogue.validate_run_plan(p_run uuid)
returns table (rule text, ok boolean, detail text)
language plpgsql
stable
security definer
set search_path = core, catalogue, pg_temp
as $$
declare
  v_cap numeric;
  v_weeks integer;
  v_worst numeric;
  v_week integer;
begin
  v_cap := coalesce(core.get_setting_numeric('catalogue.weekly_cap_hours'), 10);

  select count(*) into v_weeks from catalogue.level_plan_weeks where level_run_id = p_run;
  select max(total_hours) into v_worst from catalogue.level_plan_weeks where level_run_id = p_run;
  select week_no into v_week from catalogue.level_plan_weeks where level_run_id = p_run
   order by total_hours desc limit 1;

  return query select 'plan_has_thirteen_weeks'::text, v_weeks = 13, format('%s week(s)', v_weeks);
  return query select 'no_week_above_weekly_cap'::text, coalesce(v_worst, 0) <= v_cap,
    format('week %s is the heaviest at %s hours', coalesce(v_week, 0), coalesce(v_worst, 0));
end;
$$;

-- Publication gate: the Curriculum and Quality Lead cannot publish a level that fails the validator.
create or replace function catalogue.publish_level(p_level uuid)
returns void
language plpgsql
security definer
set search_path = core, catalogue, pg_temp
as $$
begin
  if not core.has_any_role(array['CurriculumQualityLead', 'SuperAdmin']::core.role_type[]) then
    raise exception 'Only the Curriculum and Quality Lead publishes a level' using errcode = '42501';
  end if;

  perform catalogue.assert_level_hours(p_level);

  update catalogue.levels set published_at = now(), updated_at = now() where id = p_level;

  perform audit.log('level.published', 'level', p_level::text, null, jsonb_build_object('validated', true));
end;
$$;
