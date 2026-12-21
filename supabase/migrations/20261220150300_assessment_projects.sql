-- E3: the project submission standard, versions, the AI-use declaration and similarity (D102, CF5, D62).

create table if not exists assessment.projects (
  id uuid primary key default gen_random_uuid(),
  student_id uuid not null references core.profiles(user_id) on delete cascade,
  level_run_id uuid not null references catalogue.level_runs(id) on delete cascade,
  course_id uuid not null references catalogue.courses(id) on delete cascade,
  status assessment.project_status not null default 'open',
  final_version_id uuid,
  submitted_at timestamptz,
  created_at timestamptz not null default now(),
  unique (student_id, level_run_id, course_id)
);

comment on table assessment.projects is
  'One project per student per course per level run (D5, D102). The final bundle hash is shown on the student''s receipt.';

create table if not exists assessment.project_versions (
  id uuid primary key default gen_random_uuid(),
  project_id uuid not null references assessment.projects(id) on delete cascade,
  stage assessment.project_stage not null,
  saved_at timestamptz not null default now(),
  files jsonb not null default '[]'::jsonb,
  repo_ref text,
  commit_id text,
  bundle_hash text not null,
  largest_file_mb numeric not null default 0,
  locked boolean not null default false,
  ai_declared boolean not null default false
);

comment on table assessment.project_versions is
  'Every save of the proposal, the checkpoint and the final is a timestamped version, kept for the retention period (D102).';

create index if not exists project_versions_project_idx on assessment.project_versions (project_id, saved_at desc);

create table if not exists assessment.ai_declarations (
  id uuid primary key default gen_random_uuid(),
  project_version_id uuid not null references assessment.project_versions(id) on delete cascade,
  tool text not null,
  purpose text not null,
  check_note text not null,
  declared_at timestamptz not null default now()
);

comment on table assessment.ai_declarations is
  'CF5: AI tools are allowed for project drafting when declared; use without a declaration is an integrity breach.';

create table if not exists assessment.similarity_reports (
  id uuid primary key default gen_random_uuid(),
  project_version_id uuid not null references assessment.project_versions(id) on delete cascade,
  provider text not null,
  score numeric(5, 2) not null check (score between 0 and 100),
  report_ref text,
  reviewed_by uuid references core.profiles(user_id),
  review_note text,
  reviewed_at timestamptz,
  created_at timestamptz not null default now()
);

comment on table assessment.similarity_reports is
  'D62: a high score opens an Instructor review, never an automatic sanction. A detector score is never enough evidence alone.';

create or replace function assessment.project_deadline(p_run uuid)
returns timestamptz
language sql
stable
security definer
set search_path = core, catalogue, pg_temp
as $$
  select (r.starts_on + core.get_setting_int('assessment.project_deadline_day'))::timestamptz
    from catalogue.level_runs r where r.id = p_run;
$$;

comment on function assessment.project_deadline(uuid) is
  'The project is submitted in week 11; the day is data (D5, D102).';

create or replace function assessment.open_project(
  p_run uuid,
  p_course uuid,
  p_student uuid default core.current_actor()
)
returns uuid
language plpgsql
security definer
set search_path = core, assessment, catalogue, audit, pg_temp
as $$
declare
  v_id uuid;
begin
  if not exists (select 1 from catalogue.student_level_progress
                  where student_id = p_student and level_run_id = p_run) then
    raise exception 'A project is opened only for a student on that run (D5)' using errcode = '23514';
  end if;

  insert into assessment.projects (student_id, level_run_id, course_id)
  values (p_student, p_run, p_course)
  on conflict (student_id, level_run_id, course_id) do nothing;

  select id into v_id from assessment.projects
   where student_id = p_student and level_run_id = p_run and course_id = p_course;

  perform audit.log('project.opened', 'project', v_id::text, null,
                    jsonb_build_object('run', p_run, 'course', p_course, 'student', p_student));
  return v_id;
end;
$$;

create or replace function assessment.save_version(
  p_project uuid,
  p_stage assessment.project_stage,
  p_files jsonb default '[]'::jsonb,
  p_repo_ref text default null,
  p_commit_id text default null,
  p_largest_file_mb numeric default 0
)
returns uuid
language plpgsql
security definer
set search_path = core, assessment, audit, pg_temp
as $$
declare
  v_project assessment.projects;
  v_limit numeric := core.get_setting_numeric('assessment.project_file_max_mb');
  v_hash text;
  v_id uuid;
begin
  select * into v_project from assessment.projects where id = p_project for update;
  if v_project.id is null then
    raise exception 'Unknown project %', p_project using errcode = '23503';
  end if;
  if v_project.student_id <> core.current_actor() then
    raise exception 'Only the student who owns the project saves a version' using errcode = '42501';
  end if;
  if v_project.status <> 'open' then
    raise exception 'The submission has locked; no version may be added (D102)' using errcode = '23514';
  end if;
  if now() > assessment.project_deadline(v_project.level_run_id) then
    raise exception 'The submission locks at the deadline (D102)' using errcode = '23514';
  end if;

  -- D102: a file over the limit is refused with the link route offered.
  if p_largest_file_mb > v_limit and p_repo_ref is null then
    raise exception 'A file over % MB is refused; submit a public repository link with the commit instead (D102)', v_limit
      using errcode = '23514';
  end if;

  v_hash := encode(extensions.digest(
    coalesce(p_files::text, '[]') || '|' || coalesce(p_repo_ref, '') || '|' || coalesce(p_commit_id, ''),
    'sha256'), 'hex');

  insert into assessment.project_versions
    (project_id, stage, files, repo_ref, commit_id, bundle_hash, largest_file_mb)
  values (p_project, p_stage, p_files, p_repo_ref, p_commit_id, v_hash, p_largest_file_mb)
  returning id into v_id;

  perform audit.log('project.version_saved', 'project_version', v_id::text, null,
                    jsonb_build_object('project', p_project, 'stage', p_stage, 'hash', v_hash));
  return v_id;
end;
$$;

create or replace function assessment.declare_ai(
  p_version uuid,
  p_tool text,
  p_purpose text,
  p_check_note text
)
returns uuid
language plpgsql
security definer
set search_path = core, assessment, audit, pg_temp
as $$
declare
  v assessment.project_versions;
  v_project assessment.projects;
  v_id uuid;
begin
  select * into v from assessment.project_versions where id = p_version;
  if v.id is null then
    raise exception 'Unknown project version %', p_version using errcode = '23503';
  end if;

  select * into v_project from assessment.projects where id = v.project_id;
  if v_project.student_id <> core.current_actor() then
    raise exception 'Only the student declares their own AI use' using errcode = '42501';
  end if;

  insert into assessment.ai_declarations (project_version_id, tool, purpose, check_note)
  values (p_version, p_tool, p_purpose, p_check_note)
  returning id into v_id;

  update assessment.project_versions set ai_declared = true where id = p_version;

  perform audit.log('project.ai_declared', 'project_version', p_version::text, null,
                    jsonb_build_object('tool', p_tool, 'purpose', p_purpose));
  return v_id;
end;
$$;

create or replace function assessment.submit_project(p_project uuid)
returns text
language plpgsql
security definer
set search_path = core, assessment, audit, pg_temp
as $$
declare
  v_project assessment.projects;
  v_final assessment.project_versions;
begin
  select * into v_project from assessment.projects where id = p_project for update;
  if v_project.id is null then
    raise exception 'Unknown project %', p_project using errcode = '23503';
  end if;
  if v_project.student_id <> core.current_actor() then
    raise exception 'Only the student submits the project' using errcode = '42501';
  end if;
  if v_project.status <> 'open' then
    raise exception 'This project is already %', v_project.status using errcode = '23514';
  end if;

  select * into v_final from assessment.project_versions
   where project_id = p_project and stage = 'final'
   order by saved_at desc limit 1;

  if v_final.id is null then
    raise exception 'A final bundle is required before submission (D102)' using errcode = '23514';
  end if;

  -- CF5: every submission carries an AI-use declaration.
  if not v_final.ai_declared then
    raise exception 'The submission needs an AI-use declaration: tool, purpose and how the output was checked (CF5)'
      using errcode = '23514';
  end if;

  update assessment.project_versions set locked = true where project_id = p_project;

  update assessment.projects
     set status = 'submitted', final_version_id = v_final.id, submitted_at = now()
   where id = p_project;

  perform core.emit_event('project.submitted', 1, 'project', p_project,
    jsonb_build_object('student_id', v_project.student_id, 'run', v_project.level_run_id,
                       'course', v_project.course_id, 'bundle_hash', v_final.bundle_hash));
  perform audit.log('project.submitted', 'project', p_project::text,
                    jsonb_build_object('status', v_project.status),
                    jsonb_build_object('status', 'submitted', 'hash', v_final.bundle_hash));

  return v_final.bundle_hash;
end;
$$;

comment on function assessment.submit_project(uuid) is
  'Locks the versions, stores the final bundle hash and returns it for the receipt (D102).';

-- D62: a high score opens an Instructor review, never a sanction.
create or replace function assessment.record_similarity(
  p_version uuid,
  p_provider text,
  p_score numeric,
  p_report_ref text default null
)
returns uuid
language plpgsql
security definer
set search_path = core, assessment, audit, pg_temp
as $$
declare
  v_id uuid;
  v_project uuid;
begin
  select project_id into v_project from assessment.project_versions where id = p_version;
  if v_project is null then
    raise exception 'Unknown project version %', p_version using errcode = '23503';
  end if;

  insert into assessment.similarity_reports (project_version_id, provider, score, report_ref)
  values (p_version, p_provider, p_score, p_report_ref)
  returning id into v_id;

  if p_score >= core.get_setting_numeric('assessment.similarity_review_pct') then
    perform core.create_task('Review a similarity flag on a project', 'Instructor',
      'Project ' || v_project || ' scored ' || p_score || '% with ' || p_provider
      || '. Compare the proposal, the checkpoint and the final before any case (D62).',
      now(), 'similarity');
  end if;

  perform audit.log('project.similarity', 'project_version', p_version::text, null,
                    jsonb_build_object('provider', p_provider, 'score', p_score));
  return v_id;
end;
$$;

create or replace function assessment.review_similarity(p_report uuid, p_note text, p_escalate boolean default false)
returns void
language plpgsql
security definer
set search_path = core, assessment, audit, pg_temp
as $$
declare
  v assessment.similarity_reports;
begin
  if not core.has_any_role(array['Instructor', 'ProgrammeLead', 'ExaminationOfficer', 'SuperAdmin']::core.role_type[]) then
    raise exception 'Only an Instructor reviews a similarity flag (D62)' using errcode = '42501';
  end if;

  select * into v from assessment.similarity_reports where id = p_report for update;
  if v.id is null then
    raise exception 'Unknown similarity report %', p_report using errcode = '23503';
  end if;

  update assessment.similarity_reports
     set reviewed_by = core.current_actor(), review_note = p_note, reviewed_at = now()
   where id = p_report;

  perform audit.log('project.similarity_reviewed', 'similarity_report', p_report::text, null,
                    jsonb_build_object('escalate', p_escalate, 'note', p_note));
end;
$$;
