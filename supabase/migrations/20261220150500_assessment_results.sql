-- E5: results, the result window, remarking, supplementary work and provisional progression (D43, D49, D54, D73).

create table if not exists assessment.results (
  id uuid primary key default gen_random_uuid(),
  student_id uuid not null references core.profiles(user_id) on delete cascade,
  level_run_id uuid not null references catalogue.level_runs(id) on delete cascade,
  programme_id uuid not null references catalogue.programmes(id) on delete cascade,
  level catalogue.level_code not null,
  tests numeric(5, 2) not null default 0,
  project numeric(5, 2) not null default 0,
  exam numeric(5, 2) not null default 0,
  total numeric(5, 2) not null default 0,
  band assessment.grade_band not null default 'fail',
  status assessment.result_status not null default 'draft',
  provisional boolean not null default false,
  published_at timestamptz,
  final_on date,
  finalised_at timestamptz,
  unique (student_id, level_run_id)
);

comment on table assessment.results is
  'One result per student per level run. Provisional until the result window closes (D73).';

create table if not exists assessment.remarks (
  id uuid primary key default gen_random_uuid(),
  result_id uuid not null references assessment.results(id) on delete cascade,
  student_id uuid not null references core.profiles(user_id) on delete cascade,
  component assessment.component not null,
  requested_at timestamptz not null default now(),
  second_marker uuid references core.profiles(user_id),
  status assessment.remark_status not null default 'requested',
  original_value numeric(5, 2),
  value numeric(5, 2),
  outcome text,
  decided_at timestamptz,
  unique (result_id, component)
);

comment on table assessment.remarks is
  'D49: a request within 5 working days of publication; the second marker marks blind and the agreement rule is data.';

create table if not exists assessment.supplementary (
  id uuid primary key default gen_random_uuid(),
  result_id uuid not null references assessment.results(id) on delete cascade,
  student_id uuid not null references core.profiles(user_id) on delete cascade,
  level_run_id uuid not null references catalogue.level_runs(id) on delete cascade,
  requested_at timestamptz not null default now(),
  project_id uuid references assessment.projects(id) on delete set null,
  score numeric(5, 2),
  outcome text,
  status assessment.supplementary_status not null default 'requested',
  closed_at timestamptz,
  unique (result_id)
);

comment on table assessment.supplementary is
  'D54: overall at least 50% and only the project failed; one resubmission, capped at 50 in the total, never a new attempt.';

-- Compile (the Examination Officer) -------------------------------------------------

create or replace function assessment.result_of(p_run uuid, p_student uuid)
returns uuid
language sql
stable
security definer
set search_path = assessment, pg_temp
as $$ select id from assessment.results where level_run_id = p_run and student_id = p_student $$;

create or replace function assessment.compile_results(p_run uuid)
returns integer
language plpgsql
security definer
set search_path = core, assessment, catalogue, audit, pg_temp
as $$
declare
  v_student record;
  v_tests numeric;
  v_project numeric;
  v_exam numeric;
  v_total numeric;
  v_count integer := 0;
  v_signed boolean;
  v_run catalogue.level_runs;
begin
  if not core.has_any_role(array['ExaminationOfficer', 'SuperAdmin']::core.role_type[]) then
    raise exception 'Only the Examination Officer compiles the results (D70)' using errcode = '42501';
  end if;

  select * into v_run from catalogue.level_runs where id = p_run;
  if v_run.id is null then
    raise exception 'Unknown level run %', p_run using errcode = '23503';
  end if;

  select exists (select 1 from assessment.moderation_signoffs where level_run_id = p_run) into v_signed;
  if not v_signed and exists (select 1 from assessment.projects where level_run_id = p_run) then
    raise exception 'The Programme Lead signs off the moderated mark list before compilation (D106)' using errcode = '23514';
  end if;

  for v_student in
    select p.student_id, p.programme_id, p.level
      from catalogue.student_level_progress p
     where p.level_run_id = p_run
  loop
    select coalesce(avg(value), 0) into v_tests
      from assessment.marks
     where level_run_id = p_run and student_id = v_student.student_id
       and component in ('monthly_test_1', 'monthly_test_2');

    select coalesce(max(value), 0) into v_project
      from assessment.marks
     where level_run_id = p_run and student_id = v_student.student_id and component = 'project';

    select coalesce(max(value), 0) into v_exam
      from assessment.marks
     where level_run_id = p_run and student_id = v_student.student_id and component = 'final_exam';

    v_total := assessment.level_total(v_tests, v_project, v_exam);

    insert into assessment.results
      (student_id, level_run_id, programme_id, level, tests, project, exam, total, band, status)
    values (v_student.student_id, p_run, v_student.programme_id, v_student.level,
            round(v_tests, 2), v_project, v_exam, v_total, assessment.band_for(v_total), 'compiled')
    on conflict (student_id, level_run_id) do update
      set tests = excluded.tests, project = excluded.project, exam = excluded.exam,
          total = excluded.total, band = excluded.band,
          status = case when assessment.results.status = 'draft' then 'compiled'::assessment.result_status
                        else assessment.results.status end;

    v_count := v_count + 1;
  end loop;

  perform core.emit_event('result.compiled', 1, 'level_run', p_run, jsonb_build_object('students', v_count));
  perform audit.log('results.compiled', 'level_run', p_run::text, null, jsonb_build_object('students', v_count));
  return v_count;
end;
$$;

-- Publish (the Registrar) -----------------------------------------------------------

create or replace function assessment.publish_results(p_run uuid)
returns integer
language plpgsql
security definer
set search_path = core, assessment, catalogue, audit, pg_temp
as $$
declare
  v_result record;
  v_progress uuid;
  v_count integer := 0;
begin
  if not core.has_any_role(array['Registrar', 'SuperAdmin']::core.role_type[]) then
    raise exception 'Only the Registrar publishes results (D70, D73)' using errcode = '42501';
  end if;

  for v_result in select * from assessment.results where level_run_id = p_run and status = 'compiled' loop
    update assessment.results
       set status = 'published', published_at = now(),
           provisional = true,
           final_on = (now() + make_interval(days => core.get_setting_int('assessment.final_window_days')))::date
     where id = v_result.id;

    -- The student enters the next level as provisional with full access (D73).
    select id into v_progress from catalogue.student_level_progress
     where student_id = v_result.student_id and level_run_id = p_run;
    if v_progress is not null then
      perform catalogue.record_level_result(v_progress, 'provisional');
    end if;

    v_count := v_count + 1;
  end loop;

  perform core.emit_event('result.published', 1, 'level_run', p_run, jsonb_build_object('students', v_count));
  perform audit.log('results.published', 'level_run', p_run::text, null, jsonb_build_object('students', v_count));
  return v_count;
end;
$$;

-- Remarking (D49) -------------------------------------------------------------------

create or replace function assessment.request_remark(p_result uuid, p_component assessment.component)
returns uuid
language plpgsql
security definer
set search_path = core, assessment, audit, pg_temp
as $$
declare
  v assessment.results;
  v_id uuid;
begin
  select * into v from assessment.results where id = p_result;
  if v.id is null then
    raise exception 'Unknown result %', p_result using errcode = '23503';
  end if;
  if v.student_id <> core.current_actor() then
    raise exception 'A remarking request comes from the student' using errcode = '42501';
  end if;
  if v.published_at is null then
    raise exception 'Results are not published yet, so nothing can be remarked' using errcode = '23514';
  end if;
  if now() > v.published_at + make_interval(days => core.get_setting_int('assessment.remark_window_days')) then
    raise exception 'A remarking request is made within % working days of publication (D49)',
      core.get_setting_int('assessment.remark_window_days') using errcode = '23514';
  end if;

  insert into assessment.remarks (result_id, student_id, component, original_value)
  values (p_result, v.student_id, p_component,
          case p_component when 'project' then v.project when 'final_exam' then v.exam else v.tests end)
  returning id into v_id;

  perform core.emit_event('remark.requested', 1, 'result', p_result,
    jsonb_build_object('student_id', v.student_id, 'component', p_component));
  perform audit.log('remark.requested', 'result', p_result::text, null,
                    jsonb_build_object('component', p_component));
  return v_id;
end;
$$;

create or replace function assessment.assign_second_marker(p_remark uuid, p_marker uuid)
returns void
language plpgsql
security definer
set search_path = core, assessment, audit, pg_temp
as $$
declare
  v assessment.remarks;
begin
  if not assessment.is_programme_lead() then
    raise exception 'The Programme Lead assigns the second marker (D49)' using errcode = '42501';
  end if;

  select * into v from assessment.remarks where id = p_remark for update;
  if v.id is null then
    raise exception 'Unknown remark %', p_remark using errcode = '23503';
  end if;
  if v.status <> 'requested' then
    raise exception 'This remark is already %', v.status using errcode = '23514';
  end if;

  update assessment.remarks set second_marker = p_marker, status = 'assigned' where id = p_remark;
  perform audit.log('remark.assigned', 'remark', p_remark::text, null, jsonb_build_object('marker', p_marker));
end;
$$;

create or replace function assessment.complete_remark(p_remark uuid, p_value numeric, p_outcome text default null)
returns numeric
language plpgsql
security definer
set search_path = core, assessment, audit, pg_temp
as $$
declare
  v assessment.remarks;
  v_result assessment.results;
begin
  select * into v from assessment.remarks where id = p_remark for update;
  if v.id is null then
    raise exception 'Unknown remark %', p_remark using errcode = '23503';
  end if;
  if v.status <> 'assigned' then
    raise exception 'Only an assigned remark is completed; this one is %', v.status using errcode = '23514';
  end if;
  if v.second_marker <> core.current_actor() and not core.has_role('SuperAdmin') then
    raise exception 'Only the assigned second marker completes the remark (D49)' using errcode = '42501';
  end if;

  update assessment.remarks
     set value = p_value,
         outcome = coalesce(p_outcome, case when p_value = v.original_value then 'upheld' else 'changed' end),
         status = 'completed', decided_at = now()
   where id = p_remark;

  select * into v_result from assessment.results where id = v.result_id;

  update assessment.results
     set project = case when v.component = 'project' then p_value else project end,
         exam = case when v.component = 'final_exam' then p_value else exam end,
         tests = case when v.component in ('monthly_test_1', 'monthly_test_2') then p_value else tests end
   where id = v.result_id;

  perform assessment.recalculate_result(v.result_id);
  perform audit.log('remark.completed', 'remark', p_remark::text,
                    jsonb_build_object('original', v.original_value),
                    jsonb_build_object('value', p_value, 'result', v.result_id));
  return p_value;
end;
$$;

create or replace function assessment.recalculate_result(p_result uuid)
returns numeric
language plpgsql
security definer
set search_path = assessment, pg_temp
as $$
declare
  v assessment.results;
  v_total numeric;
begin
  select * into v from assessment.results where id = p_result;
  v_total := assessment.level_total(v.tests, v.project, v.exam);

  update assessment.results
     set total = v_total, band = assessment.band_for(v_total)
   where id = p_result;

  return v_total;
end;
$$;

-- Supplementary (D54) ---------------------------------------------------------------

create or replace function assessment.request_supplementary(p_result uuid)
returns uuid
language plpgsql
security definer
set search_path = core, assessment, audit, pg_temp
as $$
declare
  v assessment.results;
  v_project uuid;
  v_id uuid;
begin
  select * into v from assessment.results where id = p_result;
  if v.id is null then
    raise exception 'Unknown result %', p_result using errcode = '23503';
  end if;
  if v.student_id <> core.current_actor() then
    raise exception 'A supplementary request comes from the student' using errcode = '42501';
  end if;
  if v.published_at is null
     or now() > v.published_at + make_interval(days => core.get_setting_int('assessment.supplementary_window_days')) then
    raise exception 'A supplementary resubmission is requested within % days of publication (D54)',
      core.get_setting_int('assessment.supplementary_window_days') using errcode = '23514';
  end if;
  if v.total < core.get_setting_numeric('assessment.pass_mark') then
    raise exception 'Supplementary work is for a student at or above % overall whose project failed only (D54)',
      core.get_setting_numeric('assessment.pass_mark') using errcode = '23514';
  end if;
  if v.project >= core.get_setting_numeric('assessment.project_pass_mark') then
    raise exception 'The project passed; supplementary work is not available (D54)' using errcode = '23514';
  end if;
  if exists (select 1 from assessment.cases c where c.student_id = v.student_id and c.status <> 'closed') then
    raise exception 'A resubmission is not available in a malpractice case (D54)' using errcode = '23514';
  end if;

  select id into v_project from assessment.projects
   where student_id = v.student_id and level_run_id = v.level_run_id
   order by created_at desc limit 1;

  insert into assessment.supplementary (result_id, student_id, level_run_id, project_id)
  values (p_result, v.student_id, v.level_run_id, v_project)
  returning id into v_id;

  perform core.emit_event('supplementary.requested', 1, 'result', p_result,
    jsonb_build_object('student_id', v.student_id));
  perform audit.log('supplementary.requested', 'result', p_result::text, null, jsonb_build_object('student', v.student_id));
  return v_id;
end;
$$;

create or replace function assessment.mark_supplementary(p_supplementary uuid, p_score numeric)
returns numeric
language plpgsql
security definer
set search_path = core, assessment, audit, pg_temp
as $$
declare
  v assessment.supplementary;
  v_cap numeric := core.get_setting_numeric('assessment.project_pass_mark');
  v_capped numeric;
  v_total numeric;
begin
  if not assessment.is_teaching_staff() then
    raise exception 'Only a marker marks a supplementary resubmission (D54)' using errcode = '42501';
  end if;

  select * into v from assessment.supplementary where id = p_supplementary for update;
  if v.id is null then
    raise exception 'Unknown supplementary record %', p_supplementary using errcode = '23503';
  end if;
  if v.status = 'closed' then
    raise exception 'This resubmission is already closed' using errcode = '23514';
  end if;

  v_capped := least(p_score, v_cap);

  update assessment.supplementary
     set score = p_score, status = 'closed', closed_at = now(),
         outcome = case when p_score >= v_cap then 'passed' else 'failed' end
   where id = p_supplementary;

  update assessment.results
     set project = case when p_score >= v_cap then v_cap else project end
   where id = v.result_id;

  v_total := assessment.recalculate_result(v.result_id);

  perform audit.log('supplementary.marked', 'supplementary', p_supplementary::text, null,
                    jsonb_build_object('score', p_score, 'capped', v_capped, 'total', v_total));
  return v_capped;
end;
$$;

comment on function assessment.mark_supplementary(uuid, numeric) is
  'D54: a score of 50 or more passes and counts as 50 in the total; below 50 fails the level. Never a new attempt.';

-- Finalise (the Registrar) ----------------------------------------------------------

create or replace function assessment.finalise_result(p_result uuid)
returns assessment.result_status
language plpgsql
security definer
set search_path = core, assessment, catalogue, audit, pg_temp
as $$
declare
  v assessment.results;
  v_progress uuid;
  v_passed boolean;
  v_open integer;
begin
  if not core.has_any_role(array['Registrar', 'SuperAdmin']::core.role_type[]) then
    raise exception 'Only the Registrar finalises a result (D73)' using errcode = '42501';
  end if;

  select * into v from assessment.results where id = p_result for update;
  if v.id is null then
    raise exception 'Unknown result %', p_result using errcode = '23503';
  end if;
  if v.status <> 'published' then
    raise exception 'Only a published result is finalised; this one is %', v.status using errcode = '23514';
  end if;

  select count(*) into v_open from assessment.remarks
   where result_id = p_result and status <> 'completed';
  if v_open > 0 then
    raise exception 'A remark on this result is still open (D73)' using errcode = '23514';
  end if;

  v_passed := v.total >= core.get_setting_numeric('assessment.pass_mark')
              and v.project >= core.get_setting_numeric('assessment.project_pass_mark');

  update assessment.results
     set status = 'final', provisional = false, finalised_at = now()
   where id = p_result;

  select id into v_progress from catalogue.student_level_progress
   where student_id = v.student_id and level_run_id = v.level_run_id;

  if v_progress is not null then
    if v_passed then
      perform catalogue.record_level_result(v_progress, 'passed');
    else
      -- A confirmed fail pauses access; the repeat route is B's (D73).
      perform catalogue.record_level_result(v_progress, 'failed');
      perform catalogue.set_progress_access(v_progress, 'restricted');
    end if;
  end if;

  perform core.emit_event('result.final', 1, 'result', p_result,
    jsonb_build_object('student_id', v.student_id, 'level_run_id', v.level_run_id,
                       'passed', v_passed, 'total', v.total, 'band', v.band));
  perform audit.log('result.finalised', 'result', p_result::text,
                    jsonb_build_object('status', v.status, 'provisional', v.provisional),
                    jsonb_build_object('status', 'final', 'passed', v_passed, 'total', v.total));
  return 'final';
end;
$$;

comment on function assessment.finalise_result(uuid) is
  'D73: a confirmed pass clears provisional status; a confirmed fail pauses access and B owns the repeat route.';

-- A provisional student cannot sit Monthly Test 1 until the result is final (D73).
create or replace function assessment.can_sit_test_one(p_student uuid, p_run uuid)
returns boolean
language plpgsql
stable
security definer
set search_path = assessment, catalogue, pg_temp
as $$
declare
  v_level catalogue.level_code;
begin
  -- A provisional result from an earlier level blocks Monthly Test 1 of the next level.
  select l.level into v_level from catalogue.level_runs l where l.id = p_run;
  if v_level is null then
    return true;
  end if;

  return not exists (
    select 1 from assessment.results r
      join catalogue.level_runs l2 on l2.id = r.level_run_id
     where r.student_id = p_student
       and r.provisional
       and r.status <> 'final'
       and catalogue.level_ordinal(l2.level) < catalogue.level_ordinal(v_level));
end;
$$;
