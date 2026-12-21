-- D5: staffing on demand (D96) and the load rules (D89).
-- Staff are assigned only to an approved run, only as the demand sheet requires and only inside the limits.

create table if not exists learning.evaluations (
  id uuid primary key default gen_random_uuid(),
  instructor_id uuid not null references core.profiles(user_id) on delete cascade,
  course_id uuid references catalogue.courses(id) on delete set null,
  level_run_id uuid references catalogue.level_runs(id) on delete set null,
  avg numeric(3, 2) not null check (avg between 0 and 5),
  responses integer not null default 0,
  at timestamptz not null default now()
);

comment on table learning.evaluations is
  'D55 results reach D as an average per course and run; E owns the survey and D uses the average for the load limits.';

create table if not exists learning.conduct_outcomes (
  id uuid primary key default gen_random_uuid(),
  instructor_id uuid not null references core.profiles(user_id) on delete cascade,
  upheld boolean not null,
  decided_at timestamptz not null default now(),
  note text
);

comment on table learning.conduct_outcomes is
  'CF12: an upheld complaint removes the person from the pool until cleared, and blocks the fourth delivery (D89).';

create table if not exists learning.deliveries (
  id uuid primary key default gen_random_uuid(),
  level_run_id uuid not null references catalogue.level_runs(id) on delete cascade,
  course_id uuid not null references catalogue.courses(id) on delete restrict,
  section_id uuid references catalogue.sections(id) on delete set null,
  instructor_id uuid not null references core.profiles(user_id),
  backup_instructor_id uuid not null references core.profiles(user_id),
  status learning.delivery_status not null default 'proposed',
  hours_per_week numeric(4, 1) not null default 4 check (hours_per_week > 0),
  exception_note text,
  proposed_at timestamptz not null default now(),
  responded_at timestamptz,
  confirmed_at timestamptz,
  constraint deliveries_two_people check (instructor_id <> backup_instructor_id),
  unique (level_run_id, course_id, section_id)
);

comment on table learning.deliveries is
  'One course delivery to one section, with a named backup from the qualification list (D89). A shared or consolidated group gets one instructor.';

create table if not exists learning.mentor_assignments (
  id uuid primary key default gen_random_uuid(),
  section_id uuid not null references catalogue.sections(id) on delete cascade,
  mentor_id uuid not null references core.profiles(user_id),
  status learning.delivery_status not null default 'proposed',
  proposed_at timestamptz not null default now(),
  confirmed_at timestamptz,
  unique (section_id, mentor_id)
);

comment on table learning.mentor_assignments is
  'One mentor per section; one mentor may serve two small sections whose combined enrolment is 30 or fewer (D89).';

-- Averages used by the limits -------------------------------------------------------

create or replace function learning.record_evaluation(
  p_instructor uuid,
  p_course uuid,
  p_run uuid,
  p_avg numeric,
  p_responses integer default 0
)
returns uuid
language plpgsql
security definer
set search_path = core, learning, audit, pg_temp
as $$
declare
  v_id uuid;
begin
  if not core.has_any_role(array['CurriculumQualityLead', 'ProgrammeLead', 'SuperAdmin']::core.role_type[]) then
    raise exception 'Evaluation averages arrive from E through a lead' using errcode = '42501';
  end if;

  insert into learning.evaluations (instructor_id, course_id, level_run_id, avg, responses)
  values (p_instructor, p_course, p_run, p_avg, coalesce(p_responses, 0))
  returning id into v_id;

  update learning.pool_members
     set eval_avg = p_avg, updated_at = now()
   where person_id = p_instructor and role = 'instructor';

  perform audit.log('evaluation.recorded', 'instructor', p_instructor::text, null,
    jsonb_build_object('avg', p_avg, 'run', p_run));
  return v_id;
end;
$$;

create or replace function learning.instructor_eval(p_instructor uuid)
returns numeric
language sql
stable
security definer
set search_path = learning, pg_temp
as $$
  select coalesce(
    (select round(avg(avg), 2) from (
       select avg from learning.evaluations
       where instructor_id = p_instructor
       order by at desc limit 5
     ) recent),
    (select eval_avg from learning.pool_members
      where person_id = p_instructor and role = 'instructor'),
    0
  );
$$;

create or replace function learning.instructor_runs_completed(p_instructor uuid)
returns integer
language sql
stable
security definer
set search_path = catalogue, learning, pg_temp
as $$
  select count(distinct d.level_run_id)::integer
  from learning.deliveries d
  join catalogue.level_runs r on r.id = d.level_run_id
  where d.instructor_id = p_instructor
    and d.status = 'confirmed'
    and r.run_status = 'completed';
$$;

create or replace function learning.instructor_upheld_complaint(p_instructor uuid)
returns boolean
language sql
stable
security definer
set search_path = learning, pg_temp
as $$
  select exists (select 1 from learning.conduct_outcomes
                  where instructor_id = p_instructor and upheld);
$$;

create or replace function learning.record_conduct_outcome(
  p_instructor uuid,
  p_upheld boolean,
  p_note text default null
)
returns uuid
language plpgsql
security definer
set search_path = core, learning, audit, pg_temp
as $$
declare
  v_id uuid;
begin
  if not core.has_any_role(array['AcademicDirector', 'ProgrammeLead', 'CurriculumQualityLead', 'SuperAdmin']::core.role_type[]) then
    raise exception 'A conduct outcome is recorded by a lead or the panel chair (CF12)' using errcode = '42501';
  end if;

  insert into learning.conduct_outcomes (instructor_id, upheld, note)
  values (p_instructor, p_upheld, p_note)
  returning id into v_id;

  if p_upheld and exists (select 1 from learning.pool_members
                           where person_id = p_instructor and role = 'instructor') then
    perform learning.remove_from_pool(
      (select id from learning.pool_members where person_id = p_instructor and role = 'instructor'),
      'upheld complaint');
  end if;
  return v_id;
end;
$$;

-- The load model -------------------------------------------------------------------

create or replace function learning.delivery_hours(p_course uuid)
returns numeric
language sql
stable
security definer
set search_path = core, pg_temp
as $$
  select coalesce(core.get_setting_numeric('learning.workload_hours_per_delivery'), 4);
$$;

create or replace function learning.active_delivery_count(p_instructor uuid)
returns integer
language sql
stable
security definer
set search_path = catalogue, learning, pg_temp
as $$
  select count(*)::integer
  from learning.deliveries d
  join catalogue.level_runs r on r.id = d.level_run_id
  where d.instructor_id = p_instructor
    and d.status <> 'declined'
    and r.run_status not in ('completed', 'postponed', 'consolidated');
$$;

create or replace function learning.weekly_load(p_instructor uuid)
returns numeric
language sql
stable
security definer
set search_path = catalogue, learning, pg_temp
as $$
  select coalesce(sum(d.hours_per_week), 0)
  from learning.deliveries d
  join catalogue.level_runs r on r.id = d.level_run_id
  where d.instructor_id = p_instructor
    and d.status <> 'declined'
    and r.run_status not in ('completed', 'postponed', 'consolidated');
$$;

comment on function learning.weekly_load(uuid) is
  'D89: at most 12 working hours a week across all deliveries, counted with the workload model held as data.';

create or replace function learning.delivery_limit(p_instructor uuid)
returns integer
language plpgsql
stable
security definer
set search_path = core, learning, pg_temp
as $$
declare
  v_base integer := coalesce(core.get_setting_int('learning.delivery_limit'), 3);
  v_fourth integer := coalesce(core.get_setting_int('learning.delivery_limit_experienced'), 4);
  v_tight integer := coalesce(core.get_setting_int('learning.delivery_limit_low_eval'), 2);
  v_eval numeric := learning.instructor_eval(p_instructor);
  v_floor numeric := coalesce(core.get_setting_numeric('learning.pool_eval_floor'), 3.5);
  v_high numeric := coalesce(core.get_setting_numeric('learning.delivery_limit_high_eval'), 4.0);
begin
  if v_eval < v_floor then
    return v_tight;
  end if;

  if learning.instructor_runs_completed(p_instructor) >= coalesce(core.get_setting_int('learning.delivery_limit_runs'), 2)
     and v_eval >= v_high
     and not learning.instructor_upheld_complaint(p_instructor) then
    return v_fourth;
  end if;

  return v_base;
end;
$$;

comment on function learning.delivery_limit(uuid) is
  'D89: 3 deliveries, 4 for someone with 2 runs and a 4.0 average and no upheld complaint, 2 below 3.5.';

-- One Domain, except the shared foundation courses.
create or replace function learning.is_shared_foundation(p_course uuid)
returns boolean
language sql
stable
security definer
set search_path = core, catalogue, pg_temp
as $$
  select exists (
    select 1
    from jsonb_array_elements_text(coalesce(core.get_setting('learning.shared_foundation_codes'), '[]'::jsonb)) code
    where code = (select c.code from catalogue.courses c where c.id = p_course)
  );
$$;

create or replace function learning.course_domain(p_course uuid)
returns uuid
language sql
stable
security definer
set search_path = catalogue, pg_temp
as $$
  select d.id
  from catalogue.course_levels cl
  join catalogue.levels l on l.id = cl.level_id
  join catalogue.programmes p on p.id = l.programme_id
  join catalogue.programme_families f on f.id = p.family_id
  join catalogue.domains d on d.id = f.domain_id
  where cl.course_id = p_course
  limit 1;
$$;

-- The demand sheet (D96) ------------------------------------------------------------

create or replace function learning.generate_demand_sheet(p_intake uuid)
returns uuid
language plpgsql
security definer
set search_path = core, catalogue, learning, audit, pg_temp
as $$
declare
  v_rows jsonb := '[]'::jsonb;
  v_id uuid;
  r record;
  v_sections integer;
  v_courses integer;
  v_cap integer := coalesce(core.get_setting_int('catalogue.run_cap'), 30);
  v_sample_pct numeric := coalesce(core.get_setting_numeric('learning.moderation_sample_pct'), 10);
  v_per_moderator integer := coalesce(core.get_setting_int('learning.moderator_window_load'), 25);
  v_students integer;
  v_projects integer;
  v_sample integer;
begin
  if not core.has_any_role(array['ProgrammeLead', 'SuperAdmin']::core.role_type[]) then
    raise exception 'The Programme Lead prepares the demand sheet (D96)' using errcode = '42501';
  end if;

  for r in
    select lr.id as run_id,
           catalogue.committed_count(lr.id) as committed,
           lr.level,
           co.programme_id
    from catalogue.level_runs lr
    join catalogue.cohorts co on co.id = lr.cohort_id
    where co.intake_id = p_intake
      and lr.run_status in ('approved', 'content_confirmed', 'finance_cleared')
  loop
    v_students := greatest(r.committed, 1);
    v_sections := greatest(ceil(v_students::numeric / v_cap)::integer, 1);
    select count(*) into v_courses
    from catalogue.course_levels cl
    join catalogue.levels l on l.id = cl.level_id
    join catalogue.courses c on c.id = cl.course_id
    where l.programme_id = r.programme_id and l.level = r.level and c.status = 'published';

    v_projects := v_students;
    v_sample := greatest(ceil(v_projects * v_sample_pct / 100), 5);

    v_rows := v_rows || jsonb_build_object(
      'run_id', r.run_id,
      'level', r.level,
      'students', v_students,
      'sections', v_sections,
      'deliveries', v_courses * v_sections,
      'mentors', v_sections,
      'projects', v_projects,
      'moderation_sample', v_sample,
      'moderators', greatest(ceil(v_sample::numeric / v_per_moderator)::integer, 1)
    );
  end loop;

  insert into learning.demand_sheets (intake_id, rows, generated_at, updated_at)
  values (p_intake, v_rows, now(), now())
  on conflict (intake_id) do update
    set rows = excluded.rows, generated_at = now(), updated_at = now(),
        status = case when learning.demand_sheets.status = 'staffed'
                      then 'staffed'::learning.demand_status else 'draft'::learning.demand_status end
  returning id into v_id;

  perform audit.log('demand_sheet.generated', 'intake', p_intake::text, null, v_rows);
  return v_id;
end;
$$;

create or replace function learning.demand_for_run(p_run uuid)
returns jsonb
language sql
stable
security definer
set search_path = catalogue, learning, pg_temp
as $$
  select coalesce(
    (select row
     from learning.demand_sheets ds,
          jsonb_array_elements(ds.rows) row
     where row ->> 'run_id' = p_run::text
     limit 1),
    '{}'::jsonb);
$$;

create or replace function learning.approve_demand_cost(p_sheet uuid, p_cost numeric)
returns void
language plpgsql
security definer
set search_path = core, learning, audit, pg_temp
as $$
begin
  if not core.has_any_role(array['FinanceOfficer', 'SuperAdmin']::core.role_type[]) then
    raise exception 'The Finance Officer approves the cost of the sheet against the rate card (D96)'
      using errcode = '42501';
  end if;

  update learning.demand_sheets
     set approved_cost_by = core.current_actor(), approved_cost = p_cost,
         status = 'cost_approved', updated_at = now()
   where id = p_sheet;

  if not found then
    raise exception 'Demand sheet % does not exist', p_sheet using errcode = '23503';
  end if;

  perform audit.log('demand_sheet.cost_approved', 'demand_sheet', p_sheet::text, null,
    jsonb_build_object('cost', p_cost));
end;
$$;

-- Assignment -----------------------------------------------------------------------

create or replace function learning.assign_delivery(
  p_run uuid,
  p_course uuid,
  p_section uuid,
  p_instructor uuid,
  p_backup uuid,
  p_exception_note text default null
)
returns uuid
language plpgsql
security definer
set search_path = core, catalogue, learning, audit, pg_temp
as $$
declare
  v_run catalogue.level_runs;
  v_id uuid;
  v_limit integer;
  v_load numeric;
  v_hours numeric := learning.delivery_hours(p_course);
  v_hours_cap numeric := coalesce(core.get_setting_numeric('learning.weekly_hour_cap'), 12);
  v_violations text[] := array[]::text[];
  v_domain uuid;
  v_existing_domain uuid;
  v_demand jsonb;
  v_assigned integer;
  v_required integer;
  v_exception boolean := false;
begin
  if not core.has_any_role(array['ProgrammeLead', 'SuperAdmin']::core.role_type[]) then
    raise exception 'The Programme Lead proposes staffing (D96)' using errcode = '42501';
  end if;

  select * into v_run from catalogue.level_runs where id = p_run;
  if v_run.id is null then
    raise exception 'Run % does not exist', p_run using errcode = '23503';
  end if;

  -- D-AC-04: only an approved run, and only what the demand sheet asks for.
  if v_run.run_status not in ('approved', 'content_confirmed', 'finance_cleared', 'activated', 'started') then
    raise exception 'Staff are assigned only after the run is approved (D96); this run is %', v_run.run_status
      using errcode = '23514';
  end if;

  if not exists (
    select 1 from catalogue.course_levels cl
    join catalogue.levels l on l.id = cl.level_id
    join catalogue.cohorts co on co.programme_id = l.programme_id
    where cl.course_id = p_course and l.level = v_run.level and co.id = v_run.cohort_id
  ) then
    raise exception 'Course % is not on this run''s level', p_course using errcode = '23514';
  end if;

  if not exists (select 1 from catalogue.courses where id = p_course and status = 'published') then
    raise exception 'A course is published before it is staffed (D75)' using errcode = '23514';
  end if;

  v_demand := learning.demand_for_run(p_run);
  if v_demand = '{}'::jsonb then
    raise exception 'This run has no demand sheet; staff are assigned only as demand requires (D96)'
      using errcode = '23514';
  end if;

  select count(*) into v_assigned from learning.deliveries
   where level_run_id = p_run and status <> 'declined';
  v_required := coalesce((v_demand ->> 'deliveries')::integer, 0);
  if v_assigned >= v_required then
    raise exception 'The demand sheet asks for % deliveries and % are already assigned (D96)', v_required, v_assigned
      using errcode = '23514';
  end if;

  -- D-AC-03/D-AC-04: the qualification list.
  if not learning.is_qualified(p_instructor, p_course) then
    raise exception 'The instructor is not qualified for this course (D89)' using errcode = '23514';
  end if;
  if not learning.is_qualified(p_backup, p_course) then
    raise exception 'The backup must come from the qualification list too (D89)' using errcode = '23514';
  end if;

  -- D-AC-05: nobody is assigned before onboarding is complete.
  if not learning.pool_member_onboarded(p_instructor, 'instructor') then
    raise exception 'Onboarding and a signed contract come before the first assignment (CF8)' using errcode = '23514';
  end if;

  -- One marker marks at most one section's projects per run (D89).
  if exists (
    select 1 from learning.deliveries d
    where d.level_run_id = p_run and d.instructor_id = p_instructor
      and d.status <> 'declined'
      and coalesce(d.section_id, '00000000-0000-0000-0000-000000000000'::uuid)
          <> coalesce(p_section, '00000000-0000-0000-0000-000000000000'::uuid)
  ) then
    v_violations := v_violations || 'one marker marks one section per run (D89)'::text;
  end if;

  -- One Domain, except shared foundation courses.
  if not learning.is_shared_foundation(p_course) then
    v_domain := learning.course_domain(p_course);
    select learning.course_domain(d.course_id) into v_existing_domain
    from learning.deliveries d
    join catalogue.level_runs r on r.id = d.level_run_id
    where d.instructor_id = p_instructor
      and d.status <> 'declined'
      and r.run_status not in ('completed', 'postponed', 'consolidated')
      and not learning.is_shared_foundation(d.course_id)
    limit 1;

    if v_existing_domain is not null and v_existing_domain <> v_domain then
      v_violations := v_violations || 'the deliveries sit inside one Domain (D89)'::text;
    end if;
  end if;

  -- The load limit and the weekly hour cap.
  v_limit := learning.delivery_limit(p_instructor);
  if learning.active_delivery_count(p_instructor) >= v_limit then
    v_violations := v_violations || format('the load limit of %s deliveries is reached (D89)', v_limit)::text;
  end if;

  v_load := learning.weekly_load(p_instructor);
  if v_load + v_hours > v_hours_cap then
    v_violations := v_violations || format('this would take the week to %s hours; the cap is %s (D89)',
                                           v_load + v_hours, v_hours_cap)::text;
  end if;

  if cardinality(v_violations) > 0 then
    if coalesce(trim(p_exception_note), '') <> ''
       and core.has_role('AcademicDirector') then
      v_exception := true;
    else
      raise exception 'This assignment breaks the rules: %', array_to_string(v_violations, '; ')
        using errcode = '23514';
    end if;
  end if;

  insert into learning.deliveries
    (level_run_id, course_id, section_id, instructor_id, backup_instructor_id, hours_per_week, exception_note)
  values (p_run, p_course, p_section, p_instructor, p_backup, v_hours,
          case when v_exception then p_exception_note end)
  returning id into v_id;

  perform audit.log('delivery.proposed', 'delivery', v_id::text, null,
    jsonb_build_object('run', p_run, 'course', p_course, 'instructor', p_instructor,
                       'backup', p_backup, 'exception', p_exception_note));
  perform core.emit_event('delivery.proposed', 1, 'delivery', v_id,
    jsonb_build_object('run', p_run, 'course', p_course, 'instructor', p_instructor));
  return v_id;
end;
$$;

comment on function learning.assign_delivery(uuid, uuid, uuid, uuid, uuid, text) is
  'D96: an approved run, the demand sheet, the qualification list, onboarding, the load limits and a named backup. The Academic Director may log one exception in writing.';

create or replace function learning.respond_delivery(p_delivery uuid, p_accept boolean, p_note text default null)
returns void
language plpgsql
security definer
set search_path = core, catalogue, learning, audit, pg_temp
as $$
declare
  v learning.deliveries;
  v_days integer := coalesce(core.get_setting_int('learning.respond_days'), 3);
begin
  select * into v from learning.deliveries where id = p_delivery for update;
  if v.id is null then
    raise exception 'Delivery % does not exist', p_delivery using errcode = '23503';
  end if;
  if v.status <> 'proposed' then
    raise exception 'This delivery is already %', v.status using errcode = '23514';
  end if;
  if core.current_actor() <> v.instructor_id and not core.has_role('SuperAdmin') then
    raise exception 'The person accepts or declines their own assignment (D96)' using errcode = '42501';
  end if;
  if v.proposed_at + make_interval(days => v_days) < now() then
    raise exception 'The answer was due within % days of the proposal (D96)', v_days using errcode = '23514';
  end if;

  update learning.deliveries
     set status = case when p_accept then 'accepted'::learning.delivery_status
                       else 'declined'::learning.delivery_status end,
         responded_at = now()
   where id = p_delivery;

  perform audit.log('delivery.answered', 'delivery', p_delivery::text,
    jsonb_build_object('status', v.status),
    jsonb_build_object('status', case when p_accept then 'accepted' else 'declined' end, 'note', p_note));
end;
$$;

create or replace function learning.confirm_delivery(p_delivery uuid)
returns void
language plpgsql
security definer
set search_path = core, catalogue, learning, audit, pg_temp
as $$
declare
  v learning.deliveries;
  v_run catalogue.level_runs;
  v_days integer := coalesce(core.get_setting_int('learning.confirm_before_start_days'), 7);
begin
  if not core.has_any_role(array['ProgrammeLead', 'Registrar', 'SuperAdmin']::core.role_type[]) then
    raise exception 'The Programme Lead confirms staffing (D96)' using errcode = '42501';
  end if;

  select * into v from learning.deliveries where id = p_delivery for update;
  if v.id is null then
    raise exception 'Delivery % does not exist', p_delivery using errcode = '23503';
  end if;
  if v.status <> 'accepted' then
    raise exception 'Only an accepted delivery is confirmed (this one is %)', v.status using errcode = '23514';
  end if;

  select * into v_run from catalogue.level_runs where id = v.level_run_id;
  if current_date < v_run.starts_on - v_days then
    raise exception 'Assignments are confirmed % days before the run starts (D96)', v_days using errcode = '23514';
  end if;

  update learning.deliveries set status = 'confirmed', confirmed_at = now() where id = p_delivery;

  perform audit.log('delivery.confirmed', 'delivery', p_delivery::text,
    jsonb_build_object('status', v.status), jsonb_build_object('status', 'confirmed'));
  perform core.emit_event('delivery.confirmed', 1, 'delivery', p_delivery,
    jsonb_build_object('run', v.level_run_id, 'course', v.course_id, 'instructor', v.instructor_id));

  perform learning.refresh_staffing_signal(v.level_run_id);
end;
$$;

create or replace function learning.assign_mentor(p_section uuid, p_mentor uuid)
returns uuid
language plpgsql
security definer
set search_path = core, catalogue, learning, audit, pg_temp
as $$
declare
  v_run uuid;
  v_id uuid;
  v_combined integer;
  v_cap integer := coalesce(core.get_setting_int('learning.mentor_two_sections_cap'), 30);
  v_other integer;
begin
  if not core.has_any_role(array['ProgrammeLead', 'SuperAdmin']::core.role_type[]) then
    raise exception 'The Programme Lead assigns a mentor (D96)' using errcode = '42501';
  end if;

  select level_run_id into v_run from catalogue.sections where id = p_section;
  if v_run is null then
    raise exception 'Section % does not exist', p_section using errcode = '23503';
  end if;

  if not learning.pool_member_onboarded(p_mentor, 'mentor') then
    raise exception 'Onboarding and a signed contract come before the first assignment (CF8)' using errcode = '23514';
  end if;

  if exists (select 1 from learning.mentor_assignments
              where section_id = p_section and status <> 'declined') then
    raise exception 'This section already has a mentor' using errcode = '23505';
  end if;

  -- One mentor may serve two small sections when their combined enrolment is 30 or fewer (D89).
  select count(*) into v_other
  from learning.mentor_assignments ma
  join catalogue.sections s on s.id = ma.section_id
  where ma.mentor_id = p_mentor and ma.status <> 'declined';

  if v_other >= 2 then
    raise exception 'A mentor serves at most two sections (D89)' using errcode = '23514';
  end if;

  if v_other = 1 then
    select coalesce(sum(catalogue.committed_count(s.level_run_id)), 0) + catalogue.committed_count(v_run)
      into v_combined
    from learning.mentor_assignments ma
    join catalogue.sections s on s.id = ma.section_id
    where ma.mentor_id = p_mentor and ma.status <> 'declined';

    if v_combined > v_cap then
      raise exception 'A mentor may serve two sections only when their combined enrolment is % or fewer (D89)',
        v_cap using errcode = '23514';
    end if;
  end if;

  insert into learning.mentor_assignments (section_id, mentor_id, status, confirmed_at)
  values (p_section, p_mentor, 'confirmed', now())
  returning id into v_id;

  perform audit.log('mentor.assigned', 'section', p_section::text, null,
    jsonb_build_object('mentor', p_mentor));
  perform learning.refresh_staffing_signal(v_run);
  return v_id;
end;
$$;

-- Staffing is complete when every published course of the level has a confirmed delivery with a backup
-- and every section has a mentor. B's run list then sees staff_ok (D95).
create or replace function learning.staffing_ready(p_run uuid)
returns boolean
language sql
stable
security definer
set search_path = catalogue, learning, pg_temp
as $$
  select not exists (
    select 1
    from catalogue.course_levels cl
    join catalogue.levels l on l.id = cl.level_id
    join catalogue.cohorts co on co.programme_id = l.programme_id
    join catalogue.level_runs r on r.cohort_id = co.id
    join catalogue.courses c on c.id = cl.course_id
    where r.id = p_run
      and l.level = r.level
      and c.status = 'published'
      and not exists (
        select 1 from learning.deliveries d
        where d.level_run_id = p_run and d.course_id = c.id
          and d.status = 'confirmed' and d.backup_instructor_id is not null
      )
  )
  and not exists (
    select 1 from catalogue.sections s
    where s.level_run_id = p_run
      and not exists (select 1 from learning.mentor_assignments ma
                       where ma.section_id = s.id and ma.status <> 'declined')
  );
$$;

create or replace function learning.refresh_staffing_signal(p_run uuid)
returns boolean
language plpgsql
security definer
set search_path = core, catalogue, learning, pg_temp
as $$
declare
  v_ready boolean := learning.staffing_ready(p_run);
begin
  perform catalogue.set_run_signals(p_run, null, null, null, v_ready, null);
  perform catalogue.record_run_check(p_run, null, v_ready, null);
  return v_ready;
end;
$$;

-- The gap between demand and the people available, for recruitment (CF8) and the dashboard.
create or replace function learning.recruitment_needed(p_intake uuid)
returns boolean
language plpgsql
stable
security definer
set search_path = core, catalogue, learning, pg_temp
as $$
declare
  v_demand integer := 0;
  v_capacity integer;
  v_threshold numeric := coalesce(core.get_setting_numeric('learning.recruitment_headroom_pct'), 10);
  v_limit integer := coalesce(core.get_setting_int('learning.delivery_limit'), 3);
begin
  select coalesce(sum((row ->> 'deliveries')::integer), 0) into v_demand
  from learning.demand_sheets ds, jsonb_array_elements(ds.rows) row
  where ds.intake_id = p_intake;

  select count(*) into v_capacity
  from learning.pool_members
  where role = 'instructor' and status in ('listed', 'probation');

  if v_capacity = 0 then
    return v_demand > 0;
  end if;

  return v_demand > v_capacity * v_limit * (1 + v_threshold / 100);
end;
$$;

comment on function learning.recruitment_needed(uuid) is
  'CF8: the call opens only when demand exceeds the pool''s capacity under the D89 limits by more than 10%.';
