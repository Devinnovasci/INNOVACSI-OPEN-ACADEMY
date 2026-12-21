-- E4: marking, the rolling moderation queue, the sample, the tolerance and the demand sheet (D70, D106).

create table if not exists assessment.marks (
  id uuid primary key default gen_random_uuid(),
  student_id uuid not null references core.profiles(user_id) on delete cascade,
  level_run_id uuid not null references catalogue.level_runs(id) on delete cascade,
  course_id uuid not null references catalogue.courses(id) on delete cascade,
  component assessment.component not null,
  project_id uuid references assessment.projects(id) on delete cascade,
  instance_id uuid references assessment.exam_instances(id) on delete set null,
  marker_id uuid references core.profiles(user_id),
  value numeric(5, 2) not null check (value between 0 and 100),
  rubric jsonb not null default '{}'::jsonb,
  status assessment.mark_status not null default 'submitted',
  late boolean not null default false,
  marked_at timestamptz not null default now()
);

comment on table assessment.marks is
  'Every mark is by a named person; no mark is automatic (CF5). One marker marks at most one section per run (D89, D106).';

create unique index if not exists marks_project_idx on assessment.marks (project_id) where project_id is not null;
create unique index if not exists marks_instance_idx on assessment.marks (instance_id) where instance_id is not null;
create index if not exists marks_run_component_idx on assessment.marks (level_run_id, component);

create table if not exists assessment.moderation_queue (
  id uuid primary key default gen_random_uuid(),
  level_run_id uuid not null references catalogue.level_runs(id) on delete cascade,
  project_id uuid not null references assessment.projects(id) on delete cascade,
  mark_id uuid not null references assessment.marks(id) on delete cascade,
  section_id uuid references catalogue.sections(id) on delete set null,
  reason assessment.moderation_reason not null,
  moderator_id uuid references core.profiles(user_id),
  status assessment.moderation_status not null default 'queued',
  original_value numeric(5, 2) not null,
  remark_value numeric(5, 2),
  difference numeric(6, 2),
  assigned_at timestamptz,
  remarked_at timestamptz,
  unique (project_id, reason)
);

comment on table assessment.moderation_queue is
  'D106: each marked project enters the queue at once. Moderators work from day 1 of week 12 to day 3 of week 13.';

create table if not exists assessment.moderator_assignments (
  id uuid primary key default gen_random_uuid(),
  level_run_id uuid not null references catalogue.level_runs(id) on delete cascade,
  moderator_id uuid not null references core.profiles(user_id) on delete cascade,
  assigned_by uuid not null references core.profiles(user_id),
  assigned_at timestamptz not null default now(),
  window_end date not null,
  unique (level_run_id, moderator_id)
);

create table if not exists assessment.moderation_demand (
  id uuid primary key default gen_random_uuid(),
  level_run_id uuid not null references catalogue.level_runs(id) on delete cascade,
  projects integer not null,
  sample_required integer not null,
  moderators_needed integer not null,
  moderators_assigned integer not null default 0,
  due_on date not null,
  reported_at timestamptz,
  unique (level_run_id)
);

create table if not exists assessment.moderation_signoffs (
  id uuid primary key default gen_random_uuid(),
  level_run_id uuid not null references catalogue.level_runs(id) on delete cascade,
  signed_by uuid not null references core.profiles(user_id),
  signed_at timestamptz not null default now(),
  note text,
  unique (level_run_id)
);

comment on table assessment.moderation_signoffs is
  'The Programme Lead signs off the moderated mark list and settles disputes (D106).';

create or replace function assessment.section_of(p_run uuid, p_student uuid)
returns uuid
language sql
stable
security definer
set search_path = catalogue, pg_temp
as $$
  select coalesce(
    (select section_id from catalogue.student_level_progress
      where level_run_id = p_run and student_id = p_student),
    (select id from catalogue.sections where level_run_id = p_run order by label limit 1));
$$;

-- The sample (D106): every Distinction, every borderline, every fail, plus a random 10%.
create or replace function assessment.sample_reason(p_value numeric, p_project uuid)
returns assessment.moderation_reason
language plpgsql
stable
security definer
set search_path = core, assessment, pg_temp
as $$
declare
  v_low numeric := core.get_setting_numeric('assessment.borderline_low');
  v_high numeric := core.get_setting_numeric('assessment.borderline_high');
  v_pct numeric := core.get_setting_numeric('assessment.moderation_sample_pct');
begin
  if p_value >= core.get_setting_numeric('assessment.band_distinction') then
    return 'distinction';
  end if;
  if p_value between v_low and v_high then
    return 'borderline';
  end if;
  if p_value < core.get_setting_numeric('assessment.pass_mark') then
    return 'fail';
  end if;

  -- A stable 10% draw, so the same project is sampled on every run of the job.
  if abs((('x' || substr(md5(p_project::text), 1, 8))::bit(32)::bigint)) % 100 < v_pct then
    return 'random';
  end if;
  return null;
end;
$$;

comment on function assessment.sample_reason(numeric, uuid) is
  'D106: Distinction, borderline and fail are always sampled; the rest at random 10%, decided by a stable hash.';

create or replace function assessment.mark_project(
  p_project uuid,
  p_value numeric,
  p_rubric jsonb default '{}'::jsonb
)
returns uuid
language plpgsql
security definer
set search_path = core, assessment, learning, audit, pg_temp
as $$
declare
  v_project assessment.projects;
  v_marker uuid := core.current_actor();
  v_section uuid;
  v_id uuid;
  v_reason assessment.moderation_reason;
  v_marked integer;
  v_load integer := core.get_setting_int('assessment.marker_section_load');
begin
  select * into v_project from assessment.projects where id = p_project for update;
  if v_project.id is null then
    raise exception 'Unknown project %', p_project using errcode = '23503';
  end if;
  if v_project.status <> 'submitted' then
    raise exception 'A project is marked after it is submitted; this one is %', v_project.status using errcode = '23514';
  end if;
  if p_value < 0 or p_value > 100 then
    raise exception 'A project is marked 0 to 100 (D5)' using errcode = '23514';
  end if;

  -- Only the instructor who delivered the course marks it; a mentor gives feedback and never marks (D35).
  if not assessment.is_exam_staff() then
    if not exists (
      select 1 from learning.deliveries d
       where d.level_run_id = v_project.level_run_id
         and d.course_id = v_project.course_id
         and d.instructor_id = v_marker) then
      raise exception 'Only the instructor of the course marks its projects (D70)' using errcode = '42501';
    end if;
  end if;

  v_section := assessment.section_of(v_project.level_run_id, v_project.student_id);

  -- One marker marks at most one section, up to 30 projects, per level run (D89).
  select count(*) into v_marked from assessment.marks m
   where m.level_run_id = v_project.level_run_id and m.marker_id = v_marker;
  if v_marked >= v_load then
    raise exception 'One marker marks at most % projects in a run; a larger load needs a second marker (D89)', v_load
      using errcode = '23514';
  end if;

  insert into assessment.marks
    (student_id, level_run_id, course_id, component, project_id, marker_id, value, rubric, late)
  values (v_project.student_id, v_project.level_run_id, v_project.course_id, 'project', p_project,
          v_marker, p_value, p_rubric,
          now() > (v_project.submitted_at + make_interval(days => core.get_setting_int('assessment.marking_days'))))
  returning id into v_id;

  update assessment.projects set status = 'marked' where id = p_project;

  -- Rolling moderation: the project enters the queue at once (D106).
  v_reason := assessment.sample_reason(p_value, p_project);
  if v_reason is not null then
    insert into assessment.moderation_queue
      (level_run_id, project_id, mark_id, section_id, reason, original_value)
    values (v_project.level_run_id, p_project, v_id, v_section, v_reason, p_value)
    on conflict (project_id, reason) do nothing;
  end if;

  perform audit.log('project.marked', 'mark', v_id::text, null,
                    jsonb_build_object('project', p_project, 'value', p_value, 'sampled', v_reason));
  return v_id;
end;
$$;

create or replace function assessment.record_test_score(p_instance uuid)
returns numeric
language plpgsql
security definer
set search_path = core, assessment, audit, pg_temp
as $$
declare
  v assessment.exam_instances;
  v_a assessment.assessments;
  v_total integer;
  v_correct integer;
  v_score numeric;
  v_id uuid;
begin
  select * into v from assessment.exam_instances where id = p_instance;
  if v.id is null then
    raise exception 'Unknown instance %', p_instance using errcode = '23503';
  end if;
  if v.status <> 'submitted' then
    raise exception 'A test score is recorded after submission; this instance is %', v.status using errcode = '23514';
  end if;

  select * into v_a from assessment.assessments where id = v.assessment_id;

  v_total := coalesce(array_length(v.question_ids, 1), 0);
  if v_total = 0 then
    raise exception 'The instance holds no questions' using errcode = '23514';
  end if;

  select count(*) into v_correct
    from unnest(v.question_ids) q
   where (v.answers ->> q::text) = (select item_key from assessment.question_items where id = q);

  v_score := round(v_correct::numeric * 100 / v_total, 2);

  insert into assessment.marks
    (student_id, level_run_id, course_id, component, instance_id, marker_id, value, status)
  values (v.student_id, v_a.level_run_id, v_a.course_id, v_a.kind::text::assessment.component,
          p_instance, core.current_actor(), v_score, 'final')
  on conflict (instance_id) do nothing;

  perform audit.log('test.scored', 'exam_instance', p_instance::text, null,
                    jsonb_build_object('score', v_score, 'correct', v_correct, 'of', v_total));
  return v_score;
end;
$$;

create or replace function assessment.assign_moderator(
  p_run uuid,
  p_moderator uuid,
  p_window_end date
)
returns uuid
language plpgsql
security definer
set search_path = core, assessment, learning, catalogue, audit, pg_temp
as $$
declare
  v_id uuid;
begin
  if not assessment.is_programme_lead() then
    raise exception 'Only the Programme Lead assigns a moderator (D106)' using errcode = '42501';
  end if;

  if not core.has_any_role(array['AssociateModerator', 'Instructor']::core.role_type[], null, null, p_moderator) then
    raise exception 'A moderator is an Associate Moderator or another Instructor (D106)' using errcode = '42501';
  end if;

  -- Independence: nobody who taught, marked or mentored the work moderates it (D106).
  if exists (select 1 from learning.deliveries d
              where d.level_run_id = p_run and d.instructor_id = p_moderator) then
    raise exception 'An Associate Moderator never moderates a cohort they taught (D106)' using errcode = '42501';
  end if;
  if exists (select 1 from assessment.marks m
              where m.level_run_id = p_run and m.marker_id = p_moderator) then
    raise exception 'Nobody who marked the work moderates it (D106)' using errcode = '42501';
  end if;
  if exists (select 1 from learning.mentor_assignments ma
             join catalogue.sections s on s.id = ma.section_id
              where s.level_run_id = p_run and ma.mentor_id = p_moderator) then
    raise exception 'Nobody who mentored the work moderates it (D106)' using errcode = '42501';
  end if;

  insert into assessment.moderator_assignments (level_run_id, moderator_id, assigned_by, window_end)
  values (p_run, p_moderator, core.current_actor(), p_window_end)
  on conflict (level_run_id, moderator_id) do nothing
  returning id into v_id;

  update assessment.moderation_demand d
     set moderators_assigned = (select count(*) from assessment.moderator_assignments a where a.level_run_id = p_run)
   where d.level_run_id = p_run;

  perform audit.log('moderator.assigned', 'level_run', p_run::text, null,
                    jsonb_build_object('moderator', p_moderator, 'window_end', p_window_end));
  return v_id;
end;
$$;

-- The demand sheet: sampled projects divided by the most one moderator may take (D106).
create or replace function assessment.demand_sheet(p_run uuid)
returns integer
language plpgsql
security definer
set search_path = core, assessment, catalogue, audit, pg_temp
as $$
declare
  v_projects integer;
  v_sample integer;
  v_capacity integer := core.get_setting_int('assessment.moderator_capacity');
  v_needed integer;
  v_assigned integer;
  v_due date;
  v_start date;
begin
  select starts_on into v_start from catalogue.level_runs where id = p_run;
  if v_start is null then
    raise exception 'Unknown level run %', p_run using errcode = '23503';
  end if;

  select count(*) into v_projects from assessment.projects where level_run_id = p_run;
  select count(*) into v_sample from assessment.moderation_queue where level_run_id = p_run;

  v_needed := greatest(1, ceil(v_sample::numeric / v_capacity)::integer);
  v_assigned := (select count(*) from assessment.moderator_assignments where level_run_id = p_run);
  v_due := v_start + 77 - core.get_setting_int('assessment.demand_sheet_lead_days');

  insert into assessment.moderation_demand
    (level_run_id, projects, sample_required, moderators_needed, moderators_assigned, due_on)
  values (p_run, v_projects, v_sample, v_needed, v_assigned, v_due)
  on conflict (level_run_id) do update
    set projects = excluded.projects, sample_required = excluded.sample_required,
        moderators_needed = excluded.moderators_needed,
        moderators_assigned = excluded.moderators_assigned, due_on = excluded.due_on;

  if v_assigned < v_needed then
    perform core.create_task('Moderator shortfall on a run', 'ProgrammeLead',
      'Run ' || p_run || ' needs ' || v_needed || ' moderators and has ' || v_assigned
      || '; assign by ' || v_due || ' (D106)', v_due::timestamptz, 'moderation_demand');
    perform core.create_task('Moderator shortfall on a run', 'AcademicDirector',
      'Run ' || p_run || ' needs ' || v_needed || ' moderators and has ' || v_assigned || ' (D106)',
      v_due::timestamptz, 'moderation_demand');
    update assessment.moderation_demand set reported_at = now() where level_run_id = p_run;
  end if;

  perform audit.log('moderation.demand_sheet', 'level_run', p_run::text, null,
                    jsonb_build_object('projects', v_projects, 'sample', v_sample,
                                       'needed', v_needed, 'assigned', v_assigned, 'due', v_due));
  return v_needed;
end;
$$;

-- Blind re-mark: the moderator never sees the Instructor's value first.
create or replace function assessment.remark(p_queue uuid, p_value numeric, p_moderator uuid default core.current_actor())
returns numeric
language plpgsql
security definer
set search_path = core, assessment, audit, pg_temp
as $$
declare
  v assessment.moderation_queue;
  v_diff numeric;
  v_tolerance numeric := core.get_setting_numeric('assessment.tolerance_marks');
begin
  if not core.has_any_role(array['AssociateModerator', 'Instructor', 'ProgrammeLead', 'SuperAdmin']::core.role_type[]) then
    raise exception 'Only an assigned moderator re-marks a project (D106)' using errcode = '42501';
  end if;

  select * into v from assessment.moderation_queue where id = p_queue for update;
  if v.id is null then
    raise exception 'Unknown moderation entry %', p_queue using errcode = '23503';
  end if;
  if v.status in ('remarked', 'agreed') then
    raise exception 'This project has already been re-marked' using errcode = '23514';
  end if;
  if p_moderator = (select marker_id from assessment.marks where id = v.mark_id) then
    raise exception 'A moderator cannot re-mark their own mark (D106)' using errcode = '42501';
  end if;

  v_diff := p_value - v.original_value;

  update assessment.moderation_queue
     set moderator_id = p_moderator,
         status = 'remarked',
         remark_value = p_value,
         difference = v_diff,
         assigned_at = coalesce(assigned_at, now()),
         remarked_at = now()
   where id = p_queue;

  update assessment.marks set status = 'moderated' where id = v.mark_id;

  perform audit.log('project.remarked', 'moderation_queue', p_queue::text,
                    jsonb_build_object('original', v.original_value),
                    jsonb_build_object('remark', p_value, 'difference', v_diff,
                                       'outside_tolerance', abs(v_diff) > v_tolerance));
  return v_diff;
end;
$$;

-- Tolerance: more than 1 in 5 sampled projects outside 5 marks re-marks the whole section (D106).
create or replace function assessment.check_tolerance(p_run uuid)
returns integer
language plpgsql
security definer
set search_path = core, assessment, catalogue, audit, pg_temp
as $$
declare
  v_section record;
  v_checked integer;
  v_outside integer;
  v_tolerance numeric := core.get_setting_numeric('assessment.tolerance_marks');
  v_ratio numeric := core.get_setting_numeric('assessment.tolerance_ratio');
  v_escalated integer := 0;
  v_project record;
begin
  if not core.has_any_role(array['ProgrammeLead', 'ExaminationOfficer', 'SuperAdmin']::core.role_type[]) then
    raise exception 'Only the Programme Lead or the Examination Officer checks tolerance (D106)' using errcode = '42501';
  end if;

  for v_section in
    select distinct q.section_id
      from assessment.moderation_queue q
     where q.level_run_id = p_run and q.status = 'remarked'
  loop
    select count(*), count(*) filter (where abs(q.difference) > v_tolerance)
      into v_checked, v_outside
      from assessment.moderation_queue q
     where q.level_run_id = p_run and q.section_id = v_section.section_id and q.status = 'remarked';

    if v_checked >= core.get_setting_int('assessment.tolerance_min_sample')
       and v_outside::numeric / v_checked > v_ratio then
      -- Re-mark the whole section with a different marker: queue the unsampled projects too.
      for v_project in
        select m.project_id, m.id as mark_id, m.value, m.student_id
          from assessment.marks m
         where m.level_run_id = p_run
           and m.component = 'project'
           and m.id not in (select mark_id from assessment.moderation_queue
                             where level_run_id = p_run and reason = 'tolerance')
           and m.project_id in (select p.id from assessment.projects p
                                 where p.level_run_id = p_run
                                   and assessment.section_of(p_run, p.student_id) = v_section.section_id)
      loop
        insert into assessment.moderation_queue
          (level_run_id, project_id, mark_id, section_id, reason, original_value, status)
        values (p_run, v_project.project_id, v_project.mark_id, v_section.section_id,
                'tolerance', v_project.value, 'queued')
        on conflict (project_id, reason) do nothing;
        v_escalated := v_escalated + 1;
      end loop;

      update assessment.moderation_queue
         set status = 'escalated'
       where level_run_id = p_run and section_id = v_section.section_id and status = 'remarked';

      perform core.create_task('Section re-mark after tolerance breach', 'ProgrammeLead',
        'Run ' || p_run || ', section ' || v_section.section_id || ': '
        || v_outside || ' of ' || v_checked || ' sampled projects differ by more than ' || v_tolerance
        || ' marks (D106)', now(), 'tolerance');
    end if;
  end loop;

  if v_escalated > 0 then
    perform audit.log('moderation.tolerance_breach', 'level_run', p_run::text, null,
                      jsonb_build_object('queued', v_escalated));
  end if;
  return v_escalated;
end;
$$;

create or replace function assessment.sign_off_moderation(p_run uuid, p_note text default null)
returns uuid
language plpgsql
security definer
set search_path = core, assessment, audit, pg_temp
as $$
declare
  v_open integer;
  v_id uuid;
begin
  if not assessment.is_programme_lead() then
    raise exception 'Only the Programme Lead signs off the moderated mark list (D106)' using errcode = '42501';
  end if;

  select count(*) into v_open from assessment.moderation_queue
   where level_run_id = p_run and status in ('queued', 'assigned', 'escalated');
  if v_open > 0 then
    raise exception '% sampled projects are still open; moderation finishes by day 3 of week 13 (D106)', v_open
      using errcode = '23514';
  end if;

  insert into assessment.moderation_signoffs (level_run_id, signed_by, note)
  values (p_run, core.current_actor(), p_note)
  on conflict (level_run_id) do update
    set signed_by = excluded.signed_by, signed_at = now(), note = excluded.note
  returning id into v_id;

  update assessment.marks set status = 'final'
   where level_run_id = p_run and component = 'project';

  perform audit.log('moderation.signed_off', 'level_run', p_run::text, null,
                    jsonb_build_object('note', p_note));
  return v_id;
end;
$$;
