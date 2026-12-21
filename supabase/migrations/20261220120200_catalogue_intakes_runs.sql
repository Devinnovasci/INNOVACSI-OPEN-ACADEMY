-- B2: intakes, cohorts, level runs, sections and student progress (§4, §6).
-- Dates are data (D21): every other date is derived from an intake's start Monday.

create table if not exists catalogue.intakes (
  id uuid primary key default gen_random_uuid(),
  year integer not null check (year between 2026 and 2100),
  kind catalogue.intake_kind not null default 'regular',
  start_monday date not null,
  status catalogue.intake_status not null default 'planned',
  planned_by uuid,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (start_monday),
  constraint intakes_start_is_monday check (extract(isodow from start_monday) = 1),
  constraint intakes_direct_entry_in_april check (
    kind <> 'direct_entry' or extract(month from start_monday) = 4
  )
);

comment on table catalogue.intakes is
  'Two regular intakes a year, six months apart, plus the April direct-entry intake (D10, D21). The start Monday is the only date anyone sets.';

create table if not exists catalogue.calendar_breaks (
  id uuid primary key default gen_random_uuid(),
  scope catalogue.break_scope not null default 'academy',
  domain_id uuid references catalogue.domains(id) on delete cascade,
  family_id uuid references catalogue.programme_families(id) on delete cascade,
  starts_on date not null,
  ends_on date not null,
  reason text not null,
  created_at timestamptz not null default now(),
  constraint calendar_breaks_range check (ends_on >= starts_on),
  constraint calendar_breaks_scope check (
    (scope = 'academy' and domain_id is null and family_id is null)
    or (scope = 'domain' and domain_id is not null and family_id is null)
    or (scope = 'family' and family_id is not null)
  )
);

comment on table catalogue.calendar_breaks is
  'Public holidays and scheduled breaks as data; the 13-week template shifts around them (D64).';

create table if not exists catalogue.cohorts (
  id uuid primary key default gen_random_uuid(),
  programme_id uuid not null references catalogue.programmes(id) on delete restrict,
  intake_id uuid not null references catalogue.intakes(id) on delete restrict,
  start_date date not null,
  status catalogue.cohort_status not null default 'draft',
  entry_level catalogue.level_code not null default 'beginner',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (programme_id, intake_id)
);

comment on table catalogue.cohorts is
  'A draft cohort is invisible to every portal (D19). One cohort per programme per intake.';

create unique index if not exists cohorts_one_active_per_intake
  on catalogue.cohorts (programme_id, intake_id)
  where status = 'active';

create index if not exists cohorts_intake_idx on catalogue.cohorts (intake_id);

create table if not exists catalogue.level_runs (
  id uuid primary key default gen_random_uuid(),
  cohort_id uuid not null references catalogue.cohorts(id) on delete cascade,
  level catalogue.level_code not null,
  starts_on date not null,
  ends_on date not null,
  results_on date not null,
  publish_by date not null,
  run_status catalogue.run_status not null default 'counted',
  kind catalogue.run_kind not null default 'new',
  delivery_mode catalogue.delivery_mode not null default 'standard',
  continuity boolean not null default false,
  is_direct_entry boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (cohort_id, level),
  constraint level_runs_start_is_monday check (extract(isodow from starts_on) = 1),
  constraint level_runs_thirteen_weeks check (ends_on = starts_on + 90),
  constraint level_runs_results_friday check (results_on = starts_on + 88),
  constraint level_runs_publish_by check (publish_by = starts_on - 42),
  constraint level_runs_direct_entry_shape check (
    is_direct_entry = false
    or (level = 'intermediate' and extract(month from starts_on) = 4)
  )
);

comment on table catalogue.level_runs is
  'A level run: 13 weeks, Monday to Sunday, results on the Friday of week 13 (§5). Carries the run-list workflow state of §9.';

create index if not exists level_runs_cohort_idx on catalogue.level_runs (cohort_id);
create index if not exists level_runs_start_idx on catalogue.level_runs (starts_on);

create table if not exists catalogue.sections (
  id uuid primary key default gen_random_uuid(),
  level_run_id uuid not null references catalogue.level_runs(id) on delete cascade,
  label text not null,
  cap integer not null,
  status catalogue.section_status not null default 'planned',
  approved_by_programme_lead uuid,
  approved_by_finance uuid,
  approved_at timestamptz,
  created_at timestamptz not null default now(),
  unique (level_run_id, label)
);

comment on table catalogue.sections is
  'One section per run at launch; a second section needs the Programme Lead and the Finance Officer (D74).';

create table if not exists catalogue.student_level_progress (
  id uuid primary key default gen_random_uuid(),
  student_id uuid not null references core.profiles(user_id) on delete cascade,
  programme_id uuid not null references catalogue.programmes(id) on delete restrict,
  level catalogue.level_code not null,
  attempt_number smallint not null default 1,
  level_run_id uuid references catalogue.level_runs(id) on delete set null,
  section_id uuid references catalogue.sections(id) on delete set null,
  result catalogue.progress_result not null default 'in_progress',
  status catalogue.progress_status not null default 'active',
  access catalogue.access_state not null default 'restricted',
  entry_route catalogue.entry_route not null default 'standard',
  orientation_completed_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (student_id, programme_id, level, attempt_number),
  constraint progress_attempt_range check (attempt_number in (1, 2)),
  constraint progress_completed_has_result check (
    status <> 'completed' or result in ('passed', 'exempt')
  ),
  constraint progress_waiting_has_failure check (
    status <> 'waiting_for_next_run' or result = 'failed'
  ),
  constraint progress_full_needs_orientation check (
    access <> 'full' or orientation_completed_at is not null
  )
);

comment on table catalogue.student_level_progress is
  'One row per student, programme, level and attempt. B owns progress and access states; F sets fee_cleared and D reports orientation (ownership table).';

create index if not exists progress_student_idx on catalogue.student_level_progress (student_id);
create index if not exists progress_run_idx on catalogue.student_level_progress (level_run_id);

-- Derived dates (§5): every published date comes from the start Monday.
create or replace function catalogue.intake_derived_dates(p_intake uuid)
returns table (
  applications_open date,
  consolidation_decision date,
  admission_close date,
  first_level_start date
)
language sql
stable
security definer
set search_path = catalogue, core, pg_temp
as $$
  select i.start_monday - (coalesce(core.get_setting_int('catalogue.applications_open_weeks'), 18) * 7),
         i.start_monday - coalesce(core.get_setting_int('catalogue.consolidation_lead_days'), 21),
         i.start_monday - coalesce(core.get_setting_int('catalogue.admission_close_days'), 7),
         i.start_monday
  from catalogue.intakes i
  where i.id = p_intake;
$$;

create or replace function catalogue.is_working_day(p_date date, p_family uuid default null)
returns boolean
language sql
stable
security definer
set search_path = catalogue, pg_temp
as $$
  select extract(isodow from p_date) < 6
     and not exists (
       select 1
       from catalogue.calendar_breaks b
       where p_date between b.starts_on and b.ends_on
         and (b.scope = 'academy'
              or (b.scope = 'domain' and b.domain_id = (select domain_id from catalogue.programme_families where id = p_family))
              or (b.scope = 'family' and b.family_id = p_family))
     );
$$;

create or replace function catalogue.next_working_day(p_date date, p_family uuid default null)
returns date
language plpgsql
stable
security definer
set search_path = catalogue, pg_temp
as $$
declare
  v_date date := p_date;
  v_guard integer := 0;
begin
  while not catalogue.is_working_day(v_date, p_family) loop
    v_date := v_date + 1;
    v_guard := v_guard + 1;
    if v_guard > 60 then
      raise exception 'No working day within 60 days of %', p_date using errcode = '23514';
    end if;
  end loop;
  return v_date;
end;
$$;

create or replace function catalogue.create_intake(
  p_year integer,
  p_kind catalogue.intake_kind,
  p_start_monday date
)
returns uuid
language plpgsql
security definer
set search_path = core, catalogue, pg_temp
as $$
declare
  v_id uuid;
begin
  if not core.has_role('AcademicDirector') and not core.has_role('SuperAdmin') then
    raise exception 'Only the Academic Director plans an intake' using errcode = '42501';
  end if;

  if extract(isodow from p_start_monday) <> 1 then
    raise exception 'An intake starts on a Monday; % is not', p_start_monday using errcode = '23514';
  end if;

  if p_kind = 'direct_entry' and extract(month from p_start_monday) <> 4 then
    raise exception 'Direct entry is offered only in the April intake (D10)' using errcode = '23514';
  end if;

  insert into catalogue.intakes (year, kind, start_monday, planned_by)
  values (p_year, p_kind, p_start_monday, core.current_actor())
  returning id into v_id;

  perform audit.log('intake.created', 'intake', v_id::text, null,
                    jsonb_build_object('year', p_year, 'kind', p_kind, 'start', p_start_monday));
  return v_id;
end;
$$;

create or replace function catalogue.create_cohort(
  p_programme uuid,
  p_intake uuid,
  p_entry_level catalogue.level_code default 'beginner'
)
returns uuid
language plpgsql
security definer
set search_path = core, catalogue, pg_temp
as $$
declare
  v_intake catalogue.intakes;
  v_family uuid;
  v_id uuid;
begin
  if not core.has_role('Registrar') and not core.has_role('SuperAdmin') then
    raise exception 'Only the Registrar creates a cohort' using errcode = '42501';
  end if;

  select * into v_intake from catalogue.intakes where id = p_intake;
  if v_intake.id is null then
    raise exception 'Unknown intake %', p_intake using errcode = '23503';
  end if;

  v_family := catalogue.family_of_programme(p_programme);

  if p_entry_level <> 'beginner' then
    if v_intake.kind <> 'direct_entry' then
      raise exception 'Only the April direct-entry intake may start above Beginner (D10)' using errcode = '23514';
    end if;
    if p_entry_level <> 'intermediate' then
      raise exception 'Direct entry is Intermediate only (D10, D48)' using errcode = '23514';
    end if;
    if not catalogue.level_content_ready(
         (select id from catalogue.levels where programme_id = p_programme and level = 'intermediate')
       ) then
      raise exception 'The family''s Intermediate content is not published; no direct entry this year (D75)'
        using errcode = '23514';
    end if;
  end if;

  insert into catalogue.cohorts (programme_id, intake_id, start_date, entry_level, status)
  values (p_programme, p_intake, v_intake.start_monday, p_entry_level, 'draft')
  returning id into v_id;

  perform audit.log('cohort.created', 'cohort', v_id::text, null,
                    jsonb_build_object('programme', p_programme, 'entry_level', p_entry_level, 'family', v_family));
  return v_id;
end;
$$;

create or replace function catalogue.create_level_run(
  p_cohort uuid,
  p_level catalogue.level_code,
  p_starts_on date,
  p_kind catalogue.run_kind default 'new'
)
returns uuid
language plpgsql
security definer
set search_path = core, catalogue, pg_temp
as $$
declare
  v_cohort catalogue.cohorts;
  v_family uuid;
  v_start date;
  v_id uuid;
begin
  if not core.has_role('Registrar') and not core.has_role('SuperAdmin') then
    raise exception 'Only the Registrar creates a level run' using errcode = '42501';
  end if;

  select * into v_cohort from catalogue.cohorts where id = p_cohort;
  if v_cohort.id is null then
    raise exception 'Unknown cohort %', p_cohort using errcode = '23503';
  end if;

  v_family := catalogue.family_of_programme(v_cohort.programme_id);

  -- Every level starts on a Monday, and moves to the next working day when that Monday is a break (D64).
  v_start := p_starts_on;
  while extract(isodow from v_start) <> 1 or not catalogue.is_working_day(v_start, v_family) loop
    v_start := v_start + 1;
  end loop;

  insert into catalogue.level_runs (
    cohort_id, level, starts_on, ends_on, results_on, publish_by, kind, is_direct_entry,
    continuity, run_status
  )
  values (
    p_cohort, p_level, v_start, v_start + 90, v_start + 88,
    v_start - (coalesce(core.get_setting_int('catalogue.content_publish_weeks'), 6) * 7),
    p_kind,
    (p_kind = 'direct_entry'),
    (p_kind = 'continuity'),
    'counted'
  )
  returning id into v_id;

  perform catalogue.register_scope('level_run', v_id, catalogue.family_org_unit(v_family));
  perform audit.log('run.created', 'level_run', v_id::text, null,
                    jsonb_build_object('level', p_level, 'starts_on', v_start, 'kind', p_kind));
  return v_id;
end;
$$;

create or replace function catalogue.create_section(
  p_run uuid,
  p_label text,
  p_cap integer default null,
  p_approved_by_programme_lead uuid default null,
  p_approved_by_finance uuid default null
)
returns uuid
language plpgsql
security definer
set search_path = core, catalogue, pg_temp
as $$
declare
  v_cap integer;
  v_existing integer;
  v_max integer;
  v_id uuid;
begin
  if not core.has_role('Registrar') and not core.has_role('SuperAdmin') then
    raise exception 'Only the Registrar creates a section' using errcode = '42501';
  end if;

  v_cap := coalesce(p_cap, core.get_setting_int('catalogue.run_cap'), 30);
  v_max := coalesce(core.get_setting_int('catalogue.max_sections'), 1);

  select count(*) into v_existing from catalogue.sections where level_run_id = p_run;

  if v_existing >= v_max
     and (p_approved_by_programme_lead is null or p_approved_by_finance is null) then
    raise exception 'A second section needs the Programme Lead''s and the Finance Officer''s approval (D74)'
      using errcode = '42501';
  end if;

  insert into catalogue.sections (
    level_run_id, label, cap, status, approved_by_programme_lead, approved_by_finance, approved_at
  )
  values (
    p_run, p_label, v_cap, 'planned', p_approved_by_programme_lead, p_approved_by_finance,
    case when p_approved_by_programme_lead is not null then now() else null end
  )
  returning id into v_id;

  perform audit.log('section.created', 'section', v_id::text, null,
                    jsonb_build_object('run', p_run, 'label', p_label, 'cap', v_cap));
  return v_id;
end;
$$;

-- Level order: Beginner, then Intermediate, then Advanced (D20). Direct entry is the one exception (D46).
create or replace function catalogue.assert_level_allowed(
  p_student uuid,
  p_programme uuid,
  p_level catalogue.level_code,
  p_entry_route catalogue.entry_route default 'standard'
)
returns smallint
language plpgsql
stable
security definer
set search_path = core, catalogue, pg_temp
as $$
declare
  v_attempt smallint;
  v_prior catalogue.progress_result;
begin
  -- A repeat of any level, Beginner included, is the next attempt (D3, D31).
  select (coalesce(max(attempt_number), 0) + 1)::smallint into v_attempt
  from catalogue.student_level_progress
  where student_id = p_student and programme_id = p_programme and level = p_level;

  if v_attempt > coalesce(core.get_setting_int('catalogue.max_attempts'), 2) then
    raise exception 'Maximum two attempts per level; a second failure ends the programme (D31)'
      using errcode = '23514';
  end if;

  if v_attempt > 1 then
    select result into v_prior
    from catalogue.student_level_progress
    where student_id = p_student and programme_id = p_programme and level = p_level
      and attempt_number = v_attempt - 1;

    if v_prior is distinct from 'failed' then
      raise exception 'Attempt % needs a failed previous attempt', v_attempt using errcode = '23514';
    end if;
  end if;

  -- A direct entrant's Beginner level is exempt, so the level below needs no pass (D46).
  if p_level <> 'beginner' and not (p_entry_route = 'direct_entry' and p_level = 'intermediate') then
    select result into v_prior
    from catalogue.student_level_progress
    where student_id = p_student and programme_id = p_programme
      and level = case p_level when 'intermediate' then 'beginner'::catalogue.level_code
                               else 'intermediate'::catalogue.level_code end
    order by attempt_number desc
    limit 1;

    if v_prior is null or v_prior not in ('passed', 'exempt') then
      raise exception 'A student cannot start % before passing the level below it (D20)', p_level
        using errcode = '23514';
    end if;
  end if;

  if p_entry_route = 'direct_entry' and p_level <> 'intermediate' then
    raise exception 'A direct entrant starts at Intermediate (D10)' using errcode = '23514';
  end if;

  return v_attempt;
end;
$$;

create or replace function catalogue.enrol_student(
  p_student uuid,
  p_run uuid,
  p_section uuid default null,
  p_entry_route catalogue.entry_route default 'standard'
)
returns uuid
language plpgsql
security definer
set search_path = core, catalogue, pg_temp
as $$
declare
  v_run catalogue.level_runs;
  v_cohort catalogue.cohorts;
  v_attempt smallint;
  v_id uuid;
begin
  select * into v_run from catalogue.level_runs where id = p_run;
  if v_run.id is null then
    raise exception 'Unknown level run %', p_run using errcode = '23503';
  end if;

  select * into v_cohort from catalogue.cohorts where id = v_run.cohort_id;

  v_attempt := catalogue.assert_level_allowed(p_student, v_cohort.programme_id, v_run.level, p_entry_route);

  -- A direct entrant's Beginner level is stored as exempt (D46).
  if p_entry_route = 'direct_entry' and v_run.level = 'intermediate' then
    insert into catalogue.student_level_progress (
      student_id, programme_id, level, attempt_number, result, status, access, entry_route
    )
    values (p_student, v_cohort.programme_id, 'beginner', 1, 'exempt', 'completed', 'restricted', 'direct_entry')
    on conflict (student_id, programme_id, level, attempt_number) do nothing;
  end if;

  insert into catalogue.student_level_progress (
    student_id, programme_id, level, attempt_number, level_run_id, section_id, entry_route
  )
  values (p_student, v_cohort.programme_id, v_run.level, v_attempt, p_run, p_section, p_entry_route)
  returning id into v_id;

  perform audit.log('progress.opened', 'student_level_progress', v_id::text, null,
                    jsonb_build_object('student', p_student, 'run', p_run, 'level', v_run.level,
                                       'attempt', v_attempt, 'route', p_entry_route));
  return v_id;
end;
$$;

-- F sets fee_cleared; D reports orientation, which sets full (ownership table).
create or replace function catalogue.set_progress_access(
  p_progress uuid,
  p_access catalogue.access_state,
  p_orientation_completed boolean default null
)
returns void
language plpgsql
security definer
set search_path = core, catalogue, pg_temp
as $$
declare
  v_progress catalogue.student_level_progress;
begin
  if not core.has_any_role(array['FinanceOfficer', 'Registrar', 'ProgrammeLead', 'SuperAdmin']::core.role_type[]) then
    raise exception 'Only Finance, the Registrar or the Programme Lead changes access' using errcode = '42501';
  end if;

  select * into v_progress from catalogue.student_level_progress where id = p_progress;
  if v_progress.id is null then
    raise exception 'Unknown progress record %', p_progress using errcode = '23503';
  end if;

  if p_access = 'full'
     and coalesce(p_orientation_completed, v_progress.orientation_completed_at is not null) = false then
    raise exception 'Full access needs a completed orientation (D28)' using errcode = '23514';
  end if;

  update catalogue.student_level_progress
     set access = p_access,
         orientation_completed_at = case
           when p_orientation_completed is true then coalesce(orientation_completed_at, now())
           else orientation_completed_at
         end,
         updated_at = now()
   where id = p_progress;

  perform audit.log('progress.access_changed', 'student_level_progress', p_progress::text,
                    jsonb_build_object('from', v_progress.access), jsonb_build_object('to', p_access));
end;
$$;

-- E sets the result; B applies it to progress and access (ownership table).
create or replace function catalogue.record_level_result(
  p_progress uuid,
  p_result catalogue.progress_result
)
returns void
language plpgsql
security definer
set search_path = core, catalogue, pg_temp
as $$
declare
  v_progress catalogue.student_level_progress;
  v_status catalogue.progress_status;
begin
  if not core.has_any_role(array['ExaminationOfficer', 'Registrar', 'SuperAdmin']::core.role_type[]) then
    raise exception 'Only the Examination Officer or the Registrar records a result' using errcode = '42501';
  end if;

  select * into v_progress from catalogue.student_level_progress where id = p_progress;
  if v_progress.id is null then
    raise exception 'Unknown progress record %', p_progress using errcode = '23503';
  end if;

  v_status := case
    when p_result = 'passed' then 'completed'::catalogue.progress_status
    when p_result = 'failed' then 'waiting_for_next_run'::catalogue.progress_status
    else 'active'::catalogue.progress_status
  end;

  update catalogue.student_level_progress
     set result = p_result, status = v_status, updated_at = now()
   where id = p_progress;

  perform audit.log('progress.result_recorded', 'student_level_progress', p_progress::text,
                    jsonb_build_object('from', v_progress.result),
                    jsonb_build_object('to', p_result, 'status', v_status));
end;
$$;
