-- E9: the end-of-level evaluation, anonymous and aggregated (D55).

create table if not exists assessment.evaluations (
  id uuid primary key default gen_random_uuid(),
  level_run_id uuid not null references catalogue.level_runs(id) on delete cascade,
  course_id uuid not null references catalogue.courses(id) on delete cascade,
  instructor_id uuid not null references core.profiles(user_id) on delete cascade,
  target assessment.evaluation_target not null,
  student_hash text not null,
  ratings jsonb not null,
  submitted_at timestamptz not null default now(),
  published_at timestamptz,
  unique (level_run_id, course_id, instructor_id, target, student_hash)
);

comment on table assessment.evaluations is
  'D55: anonymous. The student is kept only as a hash, so an instructor sees aggregated results and never a name.';

create index if not exists evaluations_run_idx on assessment.evaluations (level_run_id, course_id);

create or replace function assessment.submit_evaluation(
  p_run uuid,
  p_course uuid,
  p_instructor uuid,
  p_ratings jsonb
)
returns uuid
language plpgsql
security definer
set search_path = core, assessment, audit, pg_temp
as $$
declare
  v_hash text;
  v_id uuid;
begin
  if not exists (select 1 from catalogue.student_level_progress
                  where student_id = core.current_actor() and level_run_id = p_run) then
    raise exception 'An evaluation comes from a student on that run (D55)' using errcode = '42501';
  end if;

  if (p_ratings ->> 'overall') is null then
    raise exception 'An evaluation carries an overall rating (D55)' using errcode = '23514';
  end if;

  v_hash := md5(core.current_actor()::text || ':' || p_run::text || ':' || p_course::text || ':' || p_instructor::text);

  insert into assessment.evaluations (level_run_id, course_id, instructor_id, target, student_hash, ratings)
  values (p_run, p_course, p_instructor, 'instructor', v_hash, p_ratings)
  on conflict (level_run_id, course_id, instructor_id, target, student_hash) do nothing
  returning id into v_id;

  perform audit.log('evaluation.submitted', 'level_run', p_run::text, null,
                    jsonb_build_object('course', p_course, 'instructor', p_instructor));
  return v_id;
end;
$$;

-- The Curriculum and Quality Lead or the Programme Lead publishes the averages; D uses them (D55).
create or replace function assessment.publish_evaluations(p_run uuid)
returns integer
language plpgsql
security definer
set search_path = core, assessment, learning, audit, pg_temp
as $$
declare
  v_row record;
  v_avg numeric;
  v_count integer := 0;
begin
  if not core.has_any_role(array['CurriculumQualityLead', 'ProgrammeLead', 'SuperAdmin']::core.role_type[]) then
    raise exception 'Evaluations are published by the Curriculum and Quality Lead or the Programme Lead (D55)' using errcode = '42501';
  end if;

  for v_row in
    select course_id, instructor_id,
           round(avg((ratings ->> 'overall')::numeric), 2) as avg_rating,
           count(*) as responses
      from assessment.evaluations
     where level_run_id = p_run and published_at is null
     group by course_id, instructor_id
  loop
    v_avg := v_row.avg_rating;
    perform learning.record_evaluation(v_row.instructor_id, v_row.course_id, p_run, v_avg, v_row.responses::integer);
    v_count := v_count + 1;
  end loop;

  update assessment.evaluations set published_at = now() where level_run_id = p_run and published_at is null;

  perform audit.log('evaluations.published', 'level_run', p_run::text, null, jsonb_build_object('groups', v_count));
  return v_count;
end;
$$;

comment on function assessment.publish_evaluations(uuid) is
  'D55: the averages reach D, where they feed the load limits (4.0 for a fourth delivery; below 3.5 tightens).';

create or replace function assessment.instructor_rating(p_instructor uuid)
returns numeric
language plpgsql
stable
security definer
set search_path = core, assessment, pg_temp
as $$
declare
  v_avg numeric;
begin
  if p_instructor <> core.current_actor()
     and not core.has_any_role(array['CurriculumQualityLead', 'ProgrammeLead', 'AcademicDirector', 'SuperAdmin']::core.role_type[]) then
    raise exception 'An instructor sees only aggregated results of their own courses (D55)' using errcode = '42501';
  end if;

  select round(avg((ratings ->> 'overall')::numeric), 2) into v_avg
    from assessment.evaluations
   where instructor_id = p_instructor and published_at is not null;

  return coalesce(v_avg, 0);
end;
$$;

-- The reserve holds 0.5 hour for the survey (D55).
create or replace function assessment.evaluation_open(p_run uuid)
returns boolean
language sql
stable
security definer
set search_path = catalogue, assessment, pg_temp
as $$
  select exists (select 1 from catalogue.level_runs where id = p_run and current_date >= starts_on + 84);
$$;
