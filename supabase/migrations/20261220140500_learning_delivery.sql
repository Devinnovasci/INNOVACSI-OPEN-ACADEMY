-- D6: live sessions through the conferencing adapter, the recording pipeline, watch progress,
-- orientation and the low-bandwidth preferences (§9, D60, D71, CF9, CF13).

create table if not exists learning.live_sessions (
  id uuid primary key default gen_random_uuid(),
  delivery_id uuid references learning.deliveries(id) on delete set null,
  level_run_id uuid not null references catalogue.level_runs(id) on delete cascade,
  course_id uuid not null references catalogue.courses(id) on delete restrict,
  starts_at timestamptz not null,
  ends_at timestamptz not null,
  adapter learning.session_adapter not null default 'jitsi',
  join_url text,
  status learning.session_status not null default 'scheduled',
  record_ref text,
  recording_stream_id text,
  consent_notice_version text not null,
  provider_copy_delete_due date,
  failure_reason text,
  replacement_session_id uuid references learning.live_sessions(id) on delete set null,
  created_at timestamptz not null default now(),
  constraint live_sessions_order check (ends_at > starts_at)
);

comment on table learning.live_sessions is
  'D9: at least one live session a week, one every second week in light mode. The adapter is pluggable (Zoom, Meet, Teams, Jitsi).';

create index if not exists live_sessions_run_idx on learning.live_sessions (level_run_id, starts_at);
create index if not exists live_sessions_delivery_idx on learning.live_sessions (delivery_id, starts_at);

create table if not exists learning.session_consents (
  session_id uuid not null references learning.live_sessions(id) on delete cascade,
  student_id uuid not null references core.profiles(user_id) on delete cascade,
  voice_video boolean not null default false,
  notice_version text not null,
  at timestamptz not null default now(),
  primary key (session_id, student_id)
);

comment on table learning.session_consents is
  'D71: student voice and video are captured only with an explicit opt-in, recorded against the notice version shown.';

create table if not exists learning.session_attendance (
  session_id uuid not null references learning.live_sessions(id) on delete cascade,
  student_id uuid not null references core.profiles(user_id) on delete cascade,
  mode text not null default 'live' check (mode in ('live', 'chat', 'replay')),
  joined_at timestamptz not null default now(),
  primary key (session_id, student_id)
);

comment on table learning.session_attendance is
  'A student who declines capture attends with camera off and asks in chat; the mode records that and carries no penalty (D71).';

create or replace function learning.is_light_mode(p_run uuid)
returns boolean
language sql
stable
security definer
set search_path = core, catalogue, pg_temp
as $$
  select r.delivery_mode = 'light'
      or catalogue.committed_count(r.id) < coalesce(core.get_setting_int('catalogue.light_mode_below'), 8)
  from catalogue.level_runs r where r.id = p_run;
$$;

create or replace function learning.session_interval_weeks(p_run uuid)
returns integer
language sql
stable
security definer
set search_path = learning, pg_temp
as $$
  select case when learning.is_light_mode(p_run) then 2 else 1 end;
$$;

comment on function learning.session_interval_weeks(uuid) is
  'D9: one live session a week, or one every second week in a run of fewer than 8 students.';

create or replace function learning.schedule_live_session(
  p_delivery uuid,
  p_starts_at timestamptz,
  p_minutes integer,
  p_adapter learning.session_adapter,
  p_join_url text,
  p_consent_notice_version text
)
returns uuid
language plpgsql
security definer
set search_path = core, catalogue, learning, audit, pg_temp
as $$
declare
  v_delivery learning.deliveries;
  v_run catalogue.level_runs;
  v_id uuid;
  v_interval integer;
begin
  select * into v_delivery from learning.deliveries where id = p_delivery;
  if v_delivery.id is null then
    raise exception 'Delivery % does not exist', p_delivery using errcode = '23503';
  end if;
  if v_delivery.status not in ('accepted', 'confirmed') then
    raise exception 'Only an accepted delivery sets its session calendar (D96)' using errcode = '23514';
  end if;
  if core.current_actor() <> v_delivery.instructor_id
     and not core.has_any_role(array['ProgrammeLead', 'Registrar', 'SuperAdmin']::core.role_type[]) then
    raise exception 'The instructor sets the live-session calendar (§9)' using errcode = '42501';
  end if;

  if coalesce(trim(p_consent_notice_version), '') = '' then
    raise exception 'A session carries the consent notice version shown to students (D71)' using errcode = '23514';
  end if;

  select * into v_run from catalogue.level_runs where id = v_delivery.level_run_id;
  if p_starts_at::date < v_run.starts_on or p_starts_at::date > v_run.ends_on then
    raise exception 'A live session sits inside the run''s thirteen weeks (% to %)', v_run.starts_on, v_run.ends_on
      using errcode = '23514';
  end if;

  -- D-AC-03: overlapping live sessions are blocked for the same instructor.
  if exists (
    select 1 from learning.live_sessions s
    join learning.deliveries d on d.id = s.delivery_id
    where d.instructor_id = v_delivery.instructor_id
      and s.status <> 'failed'
      and tstzrange(s.starts_at, s.ends_at, '[)') && tstzrange(p_starts_at, p_starts_at + make_interval(mins => p_minutes), '[)')
  ) then
    raise exception 'This instructor already teaches a session that overlaps (D89)' using errcode = '23514';
  end if;

  if exists (
    select 1 from learning.live_sessions s
    where s.level_run_id = v_delivery.level_run_id
      and s.course_id = v_delivery.course_id
      and s.status <> 'failed'
      and tstzrange(s.starts_at, s.ends_at, '[)') && tstzrange(p_starts_at, p_starts_at + make_interval(mins => p_minutes), '[)')
  ) then
    raise exception 'This class already has a session at that time' using errcode = '23514';
  end if;

  -- A light-mode run holds one session every second week (D9).
  v_interval := learning.session_interval_weeks(v_delivery.level_run_id);
  if v_interval > 1 and exists (
    select 1 from learning.live_sessions s
    where s.level_run_id = v_delivery.level_run_id
      and s.course_id = v_delivery.course_id
      and s.status <> 'failed'
      and abs(extract(epoch from (s.starts_at - p_starts_at)) / 86400) < 7
  ) then
    raise exception 'A run in light mode holds one live session every second week (D9)' using errcode = '23514';
  end if;

  insert into learning.live_sessions
    (delivery_id, level_run_id, course_id, starts_at, ends_at, adapter, join_url, consent_notice_version)
  values (p_delivery, v_delivery.level_run_id, v_delivery.course_id, p_starts_at,
          p_starts_at + make_interval(mins => p_minutes), p_adapter, p_join_url, p_consent_notice_version)
  returning id into v_id;

  perform audit.log('session.scheduled', 'live_session', v_id::text, null,
    jsonb_build_object('run', v_delivery.level_run_id, 'starts_at', p_starts_at, 'adapter', p_adapter));
  return v_id;
end;
$$;

create or replace function learning.set_session_consent(p_session uuid, p_voice_video boolean)
returns void
language plpgsql
security definer
set search_path = core, learning, audit, pg_temp
as $$
declare
  v_notice text;
begin
  select consent_notice_version into v_notice from learning.live_sessions where id = p_session;
  if v_notice is null then
    raise exception 'Session % does not exist', p_session using errcode = '23503';
  end if;

  insert into learning.session_consents (session_id, student_id, voice_video, notice_version)
  values (p_session, core.current_actor(), p_voice_video, v_notice)
  on conflict (session_id, student_id) do update
    set voice_video = excluded.voice_video, notice_version = excluded.notice_version, at = now();

  perform audit.log('session.consent', 'live_session', p_session::text, null,
    jsonb_build_object('voice_video', p_voice_video, 'notice', v_notice));
end;
$$;

-- What the recording may capture: the instructor and the shared screen always; a student only with consent.
create or replace function learning.session_capture_plan(p_session uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = learning, pg_temp
as $$
declare
  v_attending integer;
  v_consented integer;
begin
  select count(*) into v_attending from learning.session_attendance where session_id = p_session;
  select count(*) into v_consented
  from learning.session_attendance a
  join learning.session_consents c on c.session_id = a.session_id and c.student_id = a.student_id
  where a.session_id = p_session and c.voice_video;

  return jsonb_build_object(
    'instructor', true,
    'shared_screen', true,
    'slides', true,
    'chat', true,
    'student_voice_video', v_attending > 0 and v_attending = v_consented,
    'students_without_consent', v_attending - v_consented
  );
end;
$$;

comment on function learning.session_capture_plan(uuid) is
  'D-AC-08: no student voice or video is captured before consent, so one student who declines keeps the whole class off camera.';

create or replace function learning.record_attendance(p_session uuid, p_mode text default 'live')
returns void
language plpgsql
security definer
set search_path = core, learning, pg_temp
as $$
begin
  insert into learning.session_attendance (session_id, student_id, mode)
  values (p_session, core.current_actor(), p_mode)
  on conflict (session_id, student_id) do update set mode = excluded.mode;
end;
$$;

create or replace function learning.mark_session_held(
  p_session uuid,
  p_record_ref text,
  p_capture_students boolean default false
)
returns void
language plpgsql
security definer
set search_path = core, catalogue, learning, audit, pg_temp
as $$
declare
  v learning.live_sessions;
  v_plan jsonb;
begin
  select * into v from learning.live_sessions where id = p_session for update;
  if v.id is null then
    raise exception 'Session % does not exist', p_session using errcode = '23503';
  end if;

  v_plan := learning.session_capture_plan(p_session);
  if p_capture_students and not (v_plan ->> 'student_voice_video')::boolean then
    raise exception 'Student voice or video may not be captured without every attending student''s consent (D71)'
      using errcode = '23514';
  end if;

  update learning.live_sessions
     set status = 'held', record_ref = p_record_ref
   where id = p_session;

  perform audit.log('session.held', 'live_session', p_session::text,
    jsonb_build_object('status', v.status), jsonb_build_object('status', 'held', 'capture', v_plan));
end;
$$;

create or replace function learning.mark_session_failed(p_session uuid, p_reason text)
returns void
language plpgsql
security definer
set search_path = core, learning, audit, pg_temp
as $$
declare
  v learning.live_sessions;
begin
  select * into v from learning.live_sessions where id = p_session for update;
  if v.id is null then
    raise exception 'Session % does not exist', p_session using errcode = '23503';
  end if;

  update learning.live_sessions set status = 'failed', failure_reason = p_reason where id = p_session;

  perform audit.log('session.failed', 'live_session', p_session::text,
    jsonb_build_object('status', v.status), jsonb_build_object('status', 'failed', 'reason', p_reason));
end;
$$;

-- CF1: a lost session is re-held or replaced within 7 days, and the instructor's pay is unaffected.
create or replace function learning.schedule_replacement(p_session uuid, p_starts_at timestamptz, p_minutes integer default 90)
returns uuid
language plpgsql
security definer
set search_path = core, catalogue, learning, audit, pg_temp
as $$
declare
  v learning.live_sessions;
  v_days integer := coalesce(core.get_setting_int('learning.session_replacement_days'), 7);
  v_id uuid;
begin
  select * into v from learning.live_sessions where id = p_session;
  if v.id is null then
    raise exception 'Session % does not exist', p_session using errcode = '23503';
  end if;
  if v.status <> 'failed' then
    raise exception 'Only a failed session is replaced (this one is %)', v.status using errcode = '23514';
  end if;
  if p_starts_at > v.starts_at + make_interval(days => v_days) then
    raise exception 'The replacement is held within % days of the lost session (CF1)', v_days using errcode = '23514';
  end if;

  insert into learning.live_sessions
    (delivery_id, level_run_id, course_id, starts_at, ends_at, adapter, join_url,
     consent_notice_version, replacement_session_id)
  values (v.delivery_id, v.level_run_id, v.course_id, p_starts_at,
          p_starts_at + make_interval(mins => p_minutes), v.adapter, v.join_url,
          v.consent_notice_version, v.id)
  returning id into v_id;

  perform audit.log('session.replaced', 'live_session', v_id::text, null,
    jsonb_build_object('replaces', p_session, 'starts_at', p_starts_at));
  return v_id;
end;
$$;

create or replace function learning.session_replacement_overdue(p_session uuid)
returns boolean
language sql
stable
security definer
set search_path = core, learning, pg_temp
as $$
  select s.status = 'failed'
     and not exists (select 1 from learning.live_sessions r where r.replacement_session_id = s.id)
     and now() > s.starts_at + make_interval(days => coalesce(core.get_setting_int('learning.session_replacement_days'), 7))
  from learning.live_sessions s where s.id = p_session;
$$;

create or replace function learning.job_session_replacements()
returns integer
language plpgsql
security definer
set search_path = core, learning, ops, pg_temp
as $$
declare
  r record;
  v_count integer := 0;
begin
  for r in select s.id, s.level_run_id from learning.live_sessions s
            where learning.session_replacement_overdue(s.id)
  loop
    if not exists (
      select 1 from ops.tasks t
      where t.source = 'session_replacement'
        and t.status = 'open'
        and t.detail like '%' || r.id::text || '%'
    ) then
      perform core.create_task('A lost live session needs a replacement',
        'ProgrammeLead', 'Session ' || r.id::text || ' was lost and not replaced within 7 days (CF1).',
        now() + interval '1 day', 'session_replacement');
      v_count := v_count + 1;
    end if;
  end loop;
  return v_count;
end;
$$;

-- The recording pipeline: a held session is pulled into Stream and the provider copy is scheduled for deletion.
create or replace function learning.pull_recording(p_session uuid, p_stream_id text)
returns void
language plpgsql
security definer
set search_path = core, learning, audit, pg_temp
as $$
declare
  v learning.live_sessions;
  v_months integer := coalesce(core.get_setting_int('learning.session_record_retention_months'), 12);
begin
  if not core.has_any_role(array['SystemAdmin', 'CurriculumQualityLead', 'SuperAdmin']::core.role_type[]) then
    raise exception 'Only the recording pipeline pulls a recording (CF22)' using errcode = '42501';
  end if;

  select * into v from learning.live_sessions where id = p_session for update;
  if v.id is null then
    raise exception 'Session % does not exist', p_session using errcode = '23503';
  end if;
  if v.status not in ('held', 'recorded') then
    raise exception 'Only a held session has a recording to pull (this one is %)', v.status using errcode = '23514';
  end if;

  update learning.live_sessions
     set status = 'recorded',
         recording_stream_id = p_stream_id,
         provider_copy_delete_due = (current_date + make_interval(months => v_months))::date
   where id = p_session;

  perform audit.log('session.recorded', 'live_session', p_session::text, null,
    jsonb_build_object('stream_id', p_stream_id, 'delete_due', v_months));
  perform core.emit_event('session.recorded', 1, 'live_session', p_session,
    jsonb_build_object('stream_id', p_stream_id, 'run', v.level_run_id));
end;
$$;

create or replace function learning.job_recording_ingest()
returns integer
language plpgsql
security definer
set search_path = core, learning, pg_temp
as $$
declare
  r record;
  v_count integer := 0;
begin
  for r in select id, record_ref from learning.live_sessions
            where status = 'held' and record_ref is not null and recording_stream_id is null
  loop
    perform core.emit_event('session.recorded', 1, 'live_session', r.id,
      jsonb_build_object('record_ref', r.record_ref));
    v_count := v_count + 1;
  end loop;
  return v_count;
end;
$$;

-- Watch progress feeds B's engagement (CF3): watching 80% of the recordings is engagement.
create or replace function learning.record_watch(p_lesson uuid, p_pct numeric)
returns boolean
language plpgsql
security definer
set search_path = core, catalogue, learning, pg_temp
as $$
declare
  v_course uuid;
  v_progress catalogue.student_level_progress;
  v_week integer;
begin
  select cv.course_id into v_course
  from learning.lessons l
  join learning.modules m on m.id = l.module_id
  join learning.course_versions cv on cv.id = m.course_version_id
  where l.id = p_lesson;

  if v_course is null then
    raise exception 'Lesson % does not exist', p_lesson using errcode = '23503';
  end if;

  insert into learning.watch_progress (student_id, lesson_id, pct, updated_at)
  values (core.current_actor(), p_lesson, p_pct, now())
  on conflict (student_id, lesson_id) do update set pct = excluded.pct, updated_at = now();

  select p.* into v_progress
  from catalogue.student_level_progress p
  join catalogue.levels l on l.programme_id = p.programme_id
  join catalogue.course_levels cl on cl.level_id = l.id
  where p.student_id = core.current_actor()
    and cl.course_id = v_course
    and p.level_run_id is not null
  order by p.created_at desc
  limit 1;

  if v_progress.id is null then
    return false;
  end if;

  select least(greatest(((current_date - r.starts_on) / 7) + 1, 1), 13) into v_week
  from catalogue.level_runs r where r.id = v_progress.level_run_id;

  return catalogue.record_engagement(core.current_actor(), v_progress.level_run_id, v_week,
                                     null, p_pct, false);
end;
$$;

-- Orientation content and completion are D's; B stores the access change (Pack section 6).
create or replace function learning.complete_orientation(p_run uuid)
returns void
language plpgsql
security definer
set search_path = core, catalogue, learning, audit, pg_temp
as $$
begin
  if core.current_actor() is null then
    raise exception 'Orientation is completed by the student' using errcode = '42501';
  end if;

  insert into learning.orientation_completions (student_id, level_run_id)
  values (core.current_actor(), p_run)
  on conflict (student_id, level_run_id) do nothing;

  perform audit.log('orientation.completed', 'level_run', p_run::text, null,
    jsonb_build_object('student', core.current_actor()));
  perform core.emit_event('orientation.completed', 1, 'level_run', p_run,
    jsonb_build_object('student', core.current_actor()));
end;
$$;

create or replace function learning.apply_orientation(p_progress uuid)
returns void
language plpgsql
security definer
set search_path = core, catalogue, learning, pg_temp
as $$
declare
  v catalogue.student_level_progress;
begin
  select * into v from catalogue.student_level_progress where id = p_progress;
  if v.id is null then
    raise exception 'Progress % does not exist', p_progress using errcode = '23503';
  end if;
  if not exists (
    select 1 from learning.orientation_completions
    where student_id = v.student_id and level_run_id = v.level_run_id
  ) then
    raise exception 'The student has not completed orientation' using errcode = '23514';
  end if;

  perform catalogue.set_progress_access(p_progress, 'full', true);
end;
$$;

comment on function learning.apply_orientation(uuid) is
  'The Registrar or Programme Lead applies D''s orientation completion as full access in B (D28).';

create or replace function learning.set_viewer_preference(p_data_saver boolean, p_audio_only boolean default false)
returns void
language plpgsql
security definer
set search_path = core, learning, pg_temp
as $$
begin
  insert into learning.viewer_preferences (student_id, data_saver, audio_only, updated_at)
  values (core.current_actor(), p_data_saver, p_audio_only, now())
  on conflict (student_id) do update
    set data_saver = excluded.data_saver, audio_only = excluded.audio_only, updated_at = now();
end;
$$;

create or replace function learning.add_offline_package(
  p_version uuid,
  p_ref text,
  p_size_mb numeric,
  p_licence text
)
returns uuid
language plpgsql
security definer
set search_path = core, learning, pg_temp
as $$
declare
  v_id uuid;
begin
  if not learning.can_author() then
    raise exception 'Only an instructor or a lead publishes an offline package' using errcode = '42501';
  end if;


  insert into learning.offline_packages (version_id, ref, size_mb, licence)
  values (p_version, p_ref, p_size_mb, p_licence)
  returning id into v_id;
  return v_id;
end;
$$;
