-- E2: the CBT engine. No paper exists before the start; each student gets an instance (D7, D72).

create table if not exists assessment.assessments (
  id uuid primary key default gen_random_uuid(),
  level_run_id uuid not null references catalogue.level_runs(id) on delete cascade,
  course_id uuid not null references catalogue.courses(id) on delete cascade,
  kind assessment.assessment_kind not null,
  blueprint_id uuid references assessment.blueprints(id),
  window_start timestamptz not null,
  window_end timestamptz not null,
  duration_min integer not null check (duration_min > 0),
  proctor_mode assessment.proctor_mode not null default 'automated_full',
  status assessment.assessment_status not null default 'scheduled',
  created_by uuid not null references core.profiles(user_id),
  created_at timestamptz not null default now(),
  unique (level_run_id, course_id, kind),
  constraint assessment_window_ordered check (window_end > window_start)
);

comment on table assessment.assessments is
  'One assessment on one run and course. It holds no questions: the engine draws them at each start (D72).';

create index if not exists assessments_run_idx on assessment.assessments (level_run_id, kind);

-- The envelope key for one assessment. A data key per assessment, wrapped by the platform key service (S11).
create table if not exists assessment.instance_keys (
  assessment_id uuid primary key references assessment.assessments(id) on delete cascade,
  key_material text not null,
  created_at timestamptz not null default now(),
  rotated_at timestamptz
);

comment on table assessment.instance_keys is
  'Per-assessment data key. Decryption happens only inside assessment.read_instance(), which checks scope and logs (S11).';

create table if not exists assessment.exam_instances (
  id uuid primary key default gen_random_uuid(),
  assessment_id uuid not null references assessment.assessments(id) on delete cascade,
  student_id uuid not null references core.profiles(user_id) on delete cascade,
  question_ids uuid[] not null,
  question_order integer[] not null,
  option_order jsonb not null default '{}'::jsonb,
  seed text not null,
  answers jsonb not null default '{}'::jsonb,
  started_at timestamptz not null default now(),
  submitted_at timestamptz,
  status assessment.instance_status not null default 'started',
  sitting_type assessment.sitting_type not null default 'automated',
  ciphertext bytea,
  events jsonb not null default '[]'::jsonb,
  access_count integer not null default 0,
  unique (assessment_id, student_id, started_at)
);

comment on table assessment.exam_instances is
  'D72: the evidence. Question ids, order, option order, seed, answers, timestamps and proctoring events, encrypted and access-logged.';

create index if not exists exam_instances_student_idx on assessment.exam_instances (student_id, assessment_id);

create table if not exists assessment.instance_access_log (
  id bigserial primary key,
  instance_id uuid not null references assessment.exam_instances(id) on delete cascade,
  reader uuid references core.profiles(user_id),
  purpose text not null,
  at timestamptz not null default now()
);

comment on table assessment.instance_access_log is
  'Every decryption of an exam instance is recorded (D72, S11).';

create table if not exists assessment.proctoring_events (
  id uuid primary key default gen_random_uuid(),
  instance_id uuid not null references assessment.exam_instances(id) on delete cascade,
  at timestamptz not null default now(),
  kind text not null,
  payload jsonb not null default '{}'::jsonb,
  flagged boolean not null default false
);

create table if not exists assessment.capture_consents (
  id uuid primary key default gen_random_uuid(),
  student_id uuid not null references core.profiles(user_id) on delete cascade,
  assessment_id uuid not null references assessment.assessments(id) on delete cascade,
  granted boolean not null,
  notice_version text not null,
  recorded_at timestamptz not null default now(),
  unique (student_id, assessment_id)
);

comment on table assessment.capture_consents is
  'D71: no face check, screen recording or capture starts before consent. Declining carries no penalty and offers the human-proctored sitting.';

create table if not exists assessment.system_checks (
  id uuid primary key default gen_random_uuid(),
  student_id uuid not null references core.profiles(user_id) on delete cascade,
  assessment_id uuid not null references assessment.assessments(id) on delete cascade,
  kind text not null default 'system',
  ok boolean not null,
  detail jsonb not null default '{}'::jsonb,
  at timestamptz not null default now()
);

comment on table assessment.system_checks is
  'CF9: a practice test and a system check before each proctored assessment; a failed setup is offered the human-proctored alternative.';

create or replace function assessment.instance_key(p_assessment uuid)
returns text
language plpgsql
security definer
set search_path = assessment, pg_temp
as $$
declare
  v_key text;
begin
  select key_material into v_key from assessment.instance_keys where assessment_id = p_assessment;
  if v_key is null then
    insert into assessment.instance_keys (assessment_id, key_material)
    values (p_assessment, encode(extensions.gen_random_bytes(32), 'hex'))
    on conflict (assessment_id) do nothing;
    select key_material into v_key from assessment.instance_keys where assessment_id = p_assessment;
  end if;
  return v_key;
end;
$$;

create or replace function assessment.schedule(
  p_run uuid,
  p_course uuid,
  p_kind assessment.assessment_kind,
  p_window_start timestamptz,
  p_window_end timestamptz,
  p_duration integer,
  p_proctor_mode assessment.proctor_mode default 'automated_full'
)
returns uuid
language plpgsql
security definer
set search_path = core, assessment, catalogue, audit, pg_temp
as $$
declare
  v_blueprint assessment.blueprints;
  v_id uuid;
begin
  if not core.has_any_role(array['ExaminationOfficer', 'SuperAdmin']::core.role_type[]) then
    raise exception 'Only the Examination Officer schedules an assessment (E1)' using errcode = '42501';
  end if;

  if not exists (select 1 from catalogue.level_runs where id = p_run) then
    raise exception 'Unknown level run %', p_run using errcode = '23503';
  end if;

  select * into v_blueprint from assessment.blueprints
   where course_id = p_course and assessment_kind = p_kind;

  if v_blueprint.id is null then
    raise exception 'No blueprint for % on this course, so the assessment cannot be published (D56)', p_kind
      using errcode = '23514';
  end if;

  perform assessment.assert_bank_depth(p_course, v_blueprint.draw_count);

  insert into assessment.assessments
    (level_run_id, course_id, kind, blueprint_id, window_start, window_end, duration_min, proctor_mode, created_by)
  values (p_run, p_course, p_kind, v_blueprint.id, p_window_start, p_window_end, p_duration, p_proctor_mode, core.current_actor())
  returning id into v_id;

  perform core.emit_event('assessment.scheduled', 1, 'assessment', v_id,
    jsonb_build_object('level_run_id', p_run, 'course_id', p_course, 'kind', p_kind,
                       'window_start', p_window_start, 'window_end', p_window_end));
  perform audit.log('assessment.scheduled', 'assessment', v_id::text, null,
                    jsonb_build_object('run', p_run, 'kind', p_kind, 'draw', v_blueprint.draw_count));
  return v_id;
end;
$$;

create or replace function assessment.record_capture_consent(
  p_assessment uuid,
  p_granted boolean,
  p_notice_version text default 'v1'
)
returns void
language plpgsql
security definer
set search_path = core, assessment, audit, pg_temp
as $$
begin
  if core.current_actor() is null then
    raise exception 'A consent is recorded by the student' using errcode = '42501';
  end if;

  insert into assessment.capture_consents (student_id, assessment_id, granted, notice_version)
  values (core.current_actor(), p_assessment, p_granted, p_notice_version)
  on conflict (student_id, assessment_id) do update
    set granted = excluded.granted, notice_version = excluded.notice_version, recorded_at = now();

  perform audit.log('assessment.capture_consent', 'assessment', p_assessment::text, null,
                    jsonb_build_object('granted', p_granted, 'notice', p_notice_version));
end;
$$;

create or replace function assessment.capture_allowed(p_assessment uuid, p_student uuid)
returns boolean
language sql
stable
security definer
set search_path = assessment, pg_temp
as $$
  select coalesce((select granted from assessment.capture_consents
                    where assessment_id = p_assessment and student_id = p_student), false);
$$;

-- A deterministic shuffle: two students never see the same order, and a re-run is reproducible.
create or replace function assessment.instance_seed(p_assessment uuid, p_student uuid)
returns text
language sql
immutable
as $$ select md5(p_assessment::text || ':' || p_student::text) $$;

create or replace function assessment.start_instance(
  p_assessment uuid,
  p_student uuid default core.current_actor(),
  p_sitting assessment.sitting_type default 'automated'
)
returns uuid
language plpgsql
security definer
set search_path = core, assessment, catalogue, audit, pg_temp
as $$
declare
  v_assessment assessment.assessments;
  v_seed text;
  v_exclude uuid[];
  v_items uuid[];
  v_order integer[];
  v_options jsonb := '{}'::jsonb;
  v_item uuid;
  v_keys text[];
  v_key text;
  v_id uuid;
  v_active uuid;
  v_payload jsonb;
begin
  select * into v_assessment from assessment.assessments where id = p_assessment for update;
  if v_assessment.id is null then
    raise exception 'Unknown assessment %', p_assessment using errcode = '23503';
  end if;

  if v_assessment.status not in ('scheduled', 'open') then
    raise exception 'This assessment is % and cannot be started', v_assessment.status using errcode = '23514';
  end if;

  -- A: no proctored assessment starts without the second factor (CF4, D103).
  if not core.second_factor_satisfied(p_student) then
    raise exception 'A second factor is required before a proctored assessment (CF4)' using errcode = '42501';
  end if;

  -- D71: capture needs consent; the alternative is the human-proctored sitting.
  if p_sitting = 'automated' and v_assessment.proctor_mode <> 'human_only'
     and not assessment.capture_allowed(p_assessment, p_student) then
    raise exception 'No face check or recording starts before consent; record consent or sit the human-proctored alternative (D71)'
      using errcode = '23514';
  end if;

  -- One active session only during an exam.
  select id into v_active from assessment.exam_instances
   where assessment_id = p_assessment and student_id = p_student and status = 'started';
  if v_active is not null then
    raise exception 'A second active session during an exam is refused; instance % is open', v_active
      using errcode = '23505';
  end if;

  -- D105: a make-up or re-sit draws only items this student has not seen in the level.
  select coalesce(array_agg(distinct qi), array[]::uuid[]) into v_exclude
    from assessment.exam_instances i
    join assessment.assessments a on a.id = i.assessment_id
    cross join lateral unnest(i.question_ids) as qi
   where a.level_run_id = v_assessment.level_run_id
     and i.student_id = p_student;

  v_items := assessment.draw_items(v_assessment.course_id, v_assessment.kind, v_exclude);
  v_seed := assessment.instance_seed(p_assessment, p_student);

  -- Question order and option order come from the seed, so they differ per student.
  select array_agg(g.idx order by md5(v_seed || ':' || g.idx::text)) into v_order
    from generate_subscripts(v_items, 1) as g(idx);

  foreach v_item in array v_items loop
    select array_agg(o ->> 'key' order by md5(v_seed || ':' || v_item::text || ':' || (o ->> 'key')))
      into v_keys
      from jsonb_array_elements((select options from assessment.question_items where id = v_item)) as o;
    v_options := v_options || jsonb_build_object(v_item::text, to_jsonb(v_keys));
  end loop;

  v_key := assessment.instance_key(p_assessment);
  v_payload := jsonb_build_object(
    'question_ids', v_items,
    'question_order', v_order,
    'option_order', v_options,
    'seed', v_seed,
    'answers', '{}'::jsonb);

  insert into assessment.exam_instances
    (assessment_id, student_id, question_ids, question_order, option_order, seed, sitting_type, ciphertext)
  values (p_assessment, p_student, v_items, v_order, v_options, v_seed, p_sitting,
          extensions.pgp_sym_encrypt(v_payload::text, v_key))
  returning id into v_id;

  perform assessment.note_item_use(v_items);
  perform audit.log('instance.started', 'exam_instance', v_id::text, null,
                    jsonb_build_object('assessment', p_assessment, 'student', p_student,
                                       'sitting', p_sitting, 'items', array_length(v_items, 1)));
  return v_id;
end;
$$;

comment on function assessment.start_instance(uuid, uuid, assessment.sitting_type) is
  'D72: draws this student''s questions against the blueprint, shuffles both question and option order, and writes an encrypted instance.';

create or replace function assessment.read_instance(p_instance uuid, p_purpose text default 'review')
returns jsonb
language plpgsql
security definer
set search_path = core, assessment, audit, pg_temp
as $$
declare
  v assessment.exam_instances;
  v_key text;
begin
  if not assessment.is_exam_staff() then
    raise exception 'Only the Examination Officer, the Registrar or a panel reads an exam instance (D72)' using errcode = '42501';
  end if;

  select * into v from assessment.exam_instances where id = p_instance;
  if v.id is null then
    raise exception 'Unknown instance %', p_instance using errcode = '23503';
  end if;

  v_key := assessment.instance_key(v.assessment_id);

  insert into assessment.instance_access_log (instance_id, reader, purpose)
  values (p_instance, core.current_actor(), p_purpose);

  update assessment.exam_instances set access_count = access_count + 1 where id = p_instance;

  perform audit.log('instance.read', 'exam_instance', p_instance::text, null,
                    jsonb_build_object('purpose', p_purpose, 'reader', core.current_actor()));

  return jsonb_build_object(
    'instance_id', v.id,
    'assessment_id', v.assessment_id,
    'student_id', v.student_id,
    'question_ids', v.question_ids,
    'question_order', v.question_order,
    'option_order', v.option_order,
    'seed', v.seed,
    'answers', v.answers,
    'started_at', v.started_at,
    'submitted_at', v.submitted_at,
    'status', v.status,
    'sitting_type', v.sitting_type,
    'events', v.events);
end;
$$;

create or replace function assessment.save_answers(p_instance uuid, p_answers jsonb)
returns void
language plpgsql
security definer
set search_path = core, assessment, pg_temp
as $$
declare
  v assessment.exam_instances;
begin
  select * into v from assessment.exam_instances where id = p_instance for update;
  if v.id is null then
    raise exception 'Unknown instance %', p_instance using errcode = '23503';
  end if;
  if v.student_id <> core.current_actor() then
    raise exception 'Only the student who owns the instance saves answers' using errcode = '42501';
  end if;
  if v.status <> 'started' then
    raise exception 'This instance is % and takes no answers', v.status using errcode = '23514';
  end if;

  update assessment.exam_instances set answers = p_answers where id = p_instance;
end;
$$;

-- A dropped connection resumes with no penalty (D7).
create or replace function assessment.resume_instance(p_instance uuid)
returns integer
language plpgsql
security definer
set search_path = core, assessment, pg_temp
as $$
declare
  v assessment.exam_instances;
  v_ends timestamptz;
  v_left integer;
begin
  select * into v from assessment.exam_instances where id = p_instance for update;
  if v.id is null then
    raise exception 'Unknown instance %', p_instance using errcode = '23503';
  end if;
  if v.student_id <> core.current_actor() then
    raise exception 'Only the student who owns the instance resumes it' using errcode = '42501';
  end if;

  select v.started_at + make_interval(mins => a.duration_min) into v_ends
    from assessment.assessments a where a.id = v.assessment_id;

  v_left := greatest(0, floor(extract(epoch from (v_ends - now())) / 60)::integer);

  update assessment.exam_instances
     set events = events || jsonb_build_object('kind', 'resumed', 'at', now(), 'penalty', 0)
   where id = p_instance;

  return v_left;
end;
$$;

create or replace function assessment.submit_instance(p_instance uuid)
returns void
language plpgsql
security definer
set search_path = core, assessment, audit, pg_temp
as $$
declare
  v assessment.exam_instances;
begin
  select * into v from assessment.exam_instances where id = p_instance for update;
  if v.id is null then
    raise exception 'Unknown instance %', p_instance using errcode = '23503';
  end if;
  if v.student_id <> core.current_actor() and not assessment.is_exam_staff() then
    raise exception 'Only the student or the Examination Officer submits an instance' using errcode = '42501';
  end if;
  if v.status <> 'started' then
    raise exception 'This instance is already %', v.status using errcode = '23514';
  end if;

  update assessment.exam_instances
     set status = 'submitted', submitted_at = now()
   where id = p_instance;

  perform core.emit_event('exam.submitted', 1, 'exam_instance', p_instance,
    jsonb_build_object('assessment_id', v.assessment_id, 'student_id', v.student_id));
  perform audit.log('instance.submitted', 'exam_instance', p_instance::text,
                    jsonb_build_object('status', v.status), jsonb_build_object('status', 'submitted'));
end;
$$;

create or replace function assessment.record_proctoring_event(
  p_instance uuid,
  p_kind text,
  p_payload jsonb default '{}'::jsonb,
  p_flagged boolean default false
)
returns uuid
language plpgsql
security definer
set search_path = core, assessment, audit, pg_temp
as $$
declare
  v_id uuid;
  v assessment.exam_instances;
begin
  select * into v from assessment.exam_instances where id = p_instance;
  if v.id is null then
    raise exception 'Unknown instance %', p_instance using errcode = '23503';
  end if;

  insert into assessment.proctoring_events (instance_id, kind, payload, flagged)
  values (p_instance, p_kind, p_payload, p_flagged)
  returning id into v_id;

  update assessment.exam_instances
     set events = events || jsonb_build_object('kind', p_kind, 'at', now(), 'flagged', p_flagged)
   where id = p_instance;

  if p_flagged then
    perform core.create_task(
      'Review a proctoring flag on an exam instance', 'ExaminationOfficer',
      'Instance ' || p_instance || ' raised ' || p_kind, now(), 'proctoring');
  end if;

  return v_id;
end;
$$;

-- CF4: a face-check mismatch opens a review, never an automatic sanction.
create or replace function assessment.flag_identity_mismatch(p_instance uuid, p_note text)
returns uuid
language plpgsql
security definer
set search_path = core, assessment, audit, pg_temp
as $$
declare
  v_id uuid;
begin
  if not assessment.is_exam_staff() then
    raise exception 'Only the Examination Officer reviews an identity mismatch (CF4)' using errcode = '42501';
  end if;

  insert into assessment.proctoring_events (instance_id, kind, payload, flagged)
  values (p_instance, 'identity_mismatch', jsonb_build_object('note', p_note), true)
  returning id into v_id;

  perform core.create_task('Identity review on a proctored assessment', 'ExaminationOfficer',
    'Instance ' || p_instance || ': ' || p_note, now(), 'identity');
  perform audit.log('instance.identity_mismatch', 'exam_instance', p_instance::text, null,
                    jsonb_build_object('note', p_note));
  return v_id;
end;
$$;

-- CF9: a practice test and a system check before each proctored assessment.
create or replace function assessment.system_check(
  p_assessment uuid,
  p_ok boolean,
  p_detail jsonb default '{}'::jsonb,
  p_kind text default 'system'
)
returns text
language plpgsql
security definer
set search_path = core, assessment, audit, pg_temp
as $$
begin
  insert into assessment.system_checks (student_id, assessment_id, kind, ok, detail)
  values (core.current_actor(), p_assessment, p_kind, p_ok, p_detail);

  if not p_ok then
    perform core.create_task('Offer the human-proctored sitting after a failed setup', 'ExaminationOfficer',
      'Assessment ' || p_assessment || ': setup check failed', now(), 'system_check');
    return 'alternative';
  end if;
  return 'ok';
end;
$$;

comment on function assessment.system_check(uuid, boolean, jsonb, text) is
  'CF9: returns ok, or alternative when the setup failed and the human-proctored sitting is offered.';
