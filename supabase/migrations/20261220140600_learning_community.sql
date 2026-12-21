-- D7: the forum, announcements, reports and moderation tools (CF12, §7).
-- Every run has a forum moderated by its mentor; a report is acknowledged within 2 working days.

create table if not exists learning.forum_threads (
  id uuid primary key default gen_random_uuid(),
  level_run_id uuid not null references catalogue.level_runs(id) on delete cascade,
  course_id uuid references catalogue.courses(id) on delete set null,
  title text not null,
  author uuid not null references core.profiles(user_id),
  locked boolean not null default false,
  created_at timestamptz not null default now()
);

create table if not exists learning.forum_posts (
  id uuid primary key default gen_random_uuid(),
  thread_id uuid not null references learning.forum_threads(id) on delete cascade,
  author uuid not null references core.profiles(user_id),
  body text not null,
  hidden boolean not null default false,
  created_at timestamptz not null default now()
);

comment on table learning.forum_posts is
  'A hidden post is kept for the record and shown to no student; a report never deletes evidence.';

create table if not exists learning.announcements (
  id uuid primary key default gen_random_uuid(),
  scope learning.announcement_scope not null,
  org_unit_id uuid references core.org_units(id),
  level_run_id uuid references catalogue.level_runs(id) on delete cascade,
  severity learning.announcement_severity not null default 'info',
  body text not null,
  author uuid not null references core.profiles(user_id),
  starts_at timestamptz not null default now(),
  ends_at timestamptz,
  created_at timestamptz not null default now()
);

create table if not exists learning.abuse_reports (
  id uuid primary key default gen_random_uuid(),
  post_id uuid references learning.forum_posts(id) on delete set null,
  reporter uuid references core.profiles(user_id),
  confidential boolean not null default false,
  detail text,
  status learning.report_status not null default 'open',
  support_ack_at timestamptz,
  acknowledged_by uuid references core.profiles(user_id),
  investigator uuid references core.profiles(user_id),
  accused uuid references core.profiles(user_id),
  panel_case_ref text,
  interim_measure text,
  interim_at timestamptz,
  decided_at timestamptz,
  outcome text,
  created_at timestamptz not null default now()
);

comment on table learning.abuse_reports is
  'CF12: a serious report goes to the Malpractice and Conduct Panel with recusal; an accused staff member has no access to the file.';

create table if not exists learning.class_representatives (
  level_run_id uuid primary key references catalogue.level_runs(id) on delete cascade,
  student_id uuid not null references core.profiles(user_id) on delete cascade,
  chosen_at timestamptz not null default now(),
  feedback_meeting_at timestamptz
);

comment on table learning.class_representatives is
  'CF12: one representative per run, chosen by the class, who attends a feedback meeting before week 8.';

-- Forum -----------------------------------------------------------------------------

create or replace function learning.in_run(p_run uuid, p_user uuid default core.current_actor())
returns boolean
language sql
stable
security definer
set search_path = core, catalogue, pg_temp
as $$
  select exists (
    select 1 from catalogue.student_level_progress p
    where p.student_id = p_user and p.level_run_id = p_run
  )
  or core.has_any_role(array['Instructor', 'MentorTA', 'ProgrammeLead', 'CurriculumQualityLead',
                              'Registrar', 'AcademicDirector', 'SuperAdmin']::core.role_type[], null, null, p_user);
$$;

create or replace function learning.start_thread(p_run uuid, p_course uuid, p_title text)
returns uuid
language plpgsql
security definer
set search_path = core, learning, audit, pg_temp
as $$
declare
  v_id uuid;
begin
  if not learning.in_run(p_run) then
    raise exception 'Only the class and its staff use this forum' using errcode = '42501';
  end if;

  insert into learning.forum_threads (level_run_id, course_id, title, author)
  values (p_run, p_course, p_title, core.current_actor())
  returning id into v_id;

  perform audit.log('forum.thread', 'forum_thread', v_id::text, null, jsonb_build_object('title', p_title));
  return v_id;
end;
$$;

create or replace function learning.post_to_forum(p_thread uuid, p_body text)
returns uuid
language plpgsql
security definer
set search_path = core, learning, audit, pg_temp
as $$
declare
  v_thread learning.forum_threads;
  v_id uuid;
begin
  select * into v_thread from learning.forum_threads where id = p_thread;
  if v_thread.id is null then
    raise exception 'Thread % does not exist', p_thread using errcode = '23503';
  end if;
  if v_thread.locked then
    raise exception 'This thread is locked' using errcode = '23514';
  end if;
  if not learning.in_run(v_thread.level_run_id) then
    raise exception 'Only the class and its staff use this forum' using errcode = '42501';
  end if;

  insert into learning.forum_posts (thread_id, author, body)
  values (p_thread, core.current_actor(), p_body)
  returning id into v_id;

  perform core.emit_event('forum.posted', 1, 'forum_post', v_id,
    jsonb_build_object('thread', p_thread, 'run', v_thread.level_run_id));
  return v_id;
end;
$$;

create or replace function learning.lock_thread(p_thread uuid, p_locked boolean default true)
returns void
language plpgsql
security definer
set search_path = core, learning, pg_temp
as $$
begin
  if not core.has_any_role(array['MentorTA', 'Instructor', 'ProgrammeLead', 'CurriculumQualityLead', 'SuperAdmin']::core.role_type[]) then
    raise exception 'The mentor moderates the forum (CF12)' using errcode = '42501';
  end if;

  update learning.forum_threads set locked = p_locked where id = p_thread;
  if not found then
    raise exception 'Thread % does not exist', p_thread using errcode = '23503';
  end if;
end;
$$;

create or replace function learning.hide_post(p_post uuid, p_hidden boolean default true)
returns void
language plpgsql
security definer
set search_path = core, learning, audit, pg_temp
as $$
begin
  if not core.has_any_role(array['MentorTA', 'Instructor', 'ProgrammeLead', 'Support', 'AcademicDirector', 'SuperAdmin']::core.role_type[]) then
    raise exception 'A moderator hides a post (CF12)' using errcode = '42501';
  end if;

  update learning.forum_posts set hidden = p_hidden where id = p_post;
  if not found then
    raise exception 'Post % does not exist', p_post using errcode = '23503';
  end if;

  perform audit.log('forum.post_hidden', 'forum_post', p_post::text, null,
    jsonb_build_object('hidden', p_hidden));
end;
$$;

-- Reports ---------------------------------------------------------------------------

create or replace function learning.report_post(
  p_post uuid,
  p_detail text,
  p_confidential boolean default false
)
returns uuid
language plpgsql
security definer
set search_path = core, learning, audit, pg_temp
as $$
declare
  v_id uuid;
  v_accused uuid;
begin
  select author into v_accused from learning.forum_posts where id = p_post;
  if v_accused is null then
    raise exception 'Post % does not exist', p_post using errcode = '23503';
  end if;

  insert into learning.abuse_reports (post_id, reporter, confidential, detail, accused)
  values (p_post, core.current_actor(), p_confidential, p_detail, v_accused)
  returning id into v_id;

  perform audit.log('report.opened', 'abuse_report', v_id::text, null,
    jsonb_build_object('confidential', p_confidential));
  perform core.emit_event('report.opened', 1, 'abuse_report', v_id,
    jsonb_build_object('confidential', p_confidential));
  return v_id;
end;
$$;

create or replace function learning.report_ack_due(p_report uuid)
returns timestamptz
language sql
stable
security definer
set search_path = core, learning, pg_temp
as $$
  select r.created_at + make_interval(days => coalesce(core.get_setting_int('learning.report_ack_days'), 2))
  from learning.abuse_reports r where r.id = p_report;
$$;

create or replace function learning.report_ack_overdue(p_report uuid)
returns boolean
language sql
stable
security definer
set search_path = core, learning, pg_temp
as $$
  select r.support_ack_at is null and now() > learning.report_ack_due(r.id)
  from learning.abuse_reports r where r.id = p_report;
$$;

create or replace function learning.acknowledge_report(p_report uuid)
returns void
language plpgsql
security definer
set search_path = core, learning, audit, pg_temp
as $$
begin
  if not core.has_any_role(array['Support', 'AcademicDirector', 'SuperAdmin']::core.role_type[]) then
    raise exception 'Support acknowledges a report within 2 working days (CF12)' using errcode = '42501';
  end if;

  update learning.abuse_reports
     set support_ack_at = now(), acknowledged_by = core.current_actor(), status = 'acknowledged'
   where id = p_report;

  if not found then
    raise exception 'Report % does not exist', p_report using errcode = '23503';
  end if;

  perform audit.log('report.acknowledged', 'abuse_report', p_report::text, null, jsonb_build_object('ack', true));
end;
$$;

create or replace function learning.staff_domain(p_user uuid)
returns uuid
language sql
stable
security definer
set search_path = core, pg_temp
as $$
  select ra.org_unit_id
  from core.role_assignments ra
  where ra.user_id = p_user
    and ra.org_unit_type = 'Domain'
    and ra.status in ('active', 'acting')
  order by ra.scope_start_date desc
  limit 1;
$$;

-- CF12: a staff member accused of harassment is investigated by a Programme Lead from another Domain.
create or replace function learning.assign_investigator(p_report uuid, p_investigator uuid)
returns void
language plpgsql
security definer
set search_path = core, learning, audit, pg_temp
as $$
declare
  v learning.abuse_reports;
  v_accused_is_staff boolean;
  v_accused_domain uuid;
  v_investigator_domain uuid;
begin
  if not core.has_any_role(array['Support', 'AcademicDirector', 'SuperAdmin']::core.role_type[]) then
    raise exception 'Support assigns the investigator (CF12)' using errcode = '42501';
  end if;

  select * into v from learning.abuse_reports where id = p_report for update;
  if v.id is null then
    raise exception 'Report % does not exist', p_report using errcode = '23503';
  end if;
  if v.accused = p_investigator then
    raise exception 'The accused cannot investigate their own case (CF12)' using errcode = '42501';
  end if;

  select exists (select 1 from core.profiles where user_id = v.accused and account_kind = 'staff')
    into v_accused_is_staff;

  if v_accused_is_staff then
    if not core.has_role('ProgrammeLead', null, null, p_investigator) then
      raise exception 'A staff member''s case is investigated by a Programme Lead from another Domain (CF12)'
        using errcode = '23514';
    end if;
    v_accused_domain := learning.staff_domain(v.accused);
    v_investigator_domain := learning.staff_domain(p_investigator);
    if v_accused_domain is not null and v_accused_domain = v_investigator_domain then
      raise exception 'The investigator must come from another Domain than the accused (CF12)'
        using errcode = '23514';
    end if;
  end if;

  update learning.abuse_reports
     set investigator = p_investigator, status = 'investigating'
   where id = p_report;

  perform audit.log('report.assigned', 'abuse_report', p_report::text, null,
    jsonb_build_object('investigator', p_investigator));
end;
$$;

create or replace function learning.record_interim_measure(p_report uuid, p_measure text)
returns void
language plpgsql
security definer
set search_path = core, learning, audit, pg_temp
as $$
begin
  if not core.has_any_role(array['Support', 'AcademicDirector', 'ProgrammeLead', 'SuperAdmin']::core.role_type[]) then
    raise exception 'Interim measures are taken by Support or a lead (CF12)' using errcode = '42501';
  end if;

  update learning.abuse_reports
     set interim_measure = p_measure, interim_at = now()
   where id = p_report;

  if not found then
    raise exception 'Report % does not exist', p_report using errcode = '23503';
  end if;

  perform audit.log('report.interim', 'abuse_report', p_report::text, null,
    jsonb_build_object('measure', p_measure));
end;
$$;

create or replace function learning.decide_report(p_report uuid, p_upheld boolean, p_outcome text)
returns void
language plpgsql
security definer
set search_path = core, learning, audit, pg_temp
as $$
declare
  v learning.abuse_reports;
begin
  if not core.has_any_role(array['AcademicDirector', 'SuperAdmin']::core.role_type[]) then
    raise exception 'The Malpractice and Conduct Panel decides, chaired by the Academic Director (D79)'
      using errcode = '42501';
  end if;

  select * into v from learning.abuse_reports where id = p_report for update;
  if v.id is null then
    raise exception 'Report % does not exist', p_report using errcode = '23503';
  end if;

  update learning.abuse_reports
     set status = 'decided', decided_at = now(), outcome = p_outcome
   where id = p_report;

  if p_upheld and v.accused is not null then
    perform learning.record_conduct_outcome(v.accused, true, p_outcome);
  end if;

  perform audit.log('report.decided', 'abuse_report', p_report::text, null,
    jsonb_build_object('upheld', p_upheld, 'outcome', p_outcome));
end;
$$;

-- Announcements and student voice ---------------------------------------------------

create or replace function learning.raise_announcement(
  p_scope learning.announcement_scope,
  p_severity learning.announcement_severity,
  p_body text,
  p_run uuid default null,
  p_org_unit uuid default null,
  p_ends_at timestamptz default null
)
returns uuid
language plpgsql
security definer
set search_path = core, learning, audit, pg_temp
as $$
declare
  v_id uuid;
begin
  if not core.has_any_role(array['Instructor', 'MentorTA', 'ProgrammeLead', 'CurriculumQualityLead',
                                 'Registrar', 'Support', 'AcademicDirector', 'SuperAdmin']::core.role_type[]) then
    raise exception 'Only staff raise an announcement' using errcode = '42501';
  end if;
  if p_scope = 'run' and p_run is null then
    raise exception 'A run announcement names its run' using errcode = '23514';
  end if;

  insert into learning.announcements (scope, org_unit_id, level_run_id, severity, body, author, ends_at)
  values (p_scope, p_org_unit, p_run, p_severity, p_body, core.current_actor(), p_ends_at)
  returning id into v_id;

  perform core.emit_event('announcement.raised', 1, 'announcement', v_id,
    jsonb_build_object('scope', p_scope, 'severity', p_severity));
  return v_id;
end;
$$;

create or replace function learning.choose_representative(p_run uuid, p_student uuid)
returns void
language plpgsql
security definer
set search_path = core, catalogue, learning, audit, pg_temp
as $$
begin
  if not core.has_any_role(array['MentorTA', 'Instructor', 'ProgrammeLead', 'Registrar', 'SuperAdmin']::core.role_type[]) then
    raise exception 'The class chooses its representative with the mentor (CF12)' using errcode = '42501';
  end if;

  if not exists (select 1 from catalogue.student_level_progress where student_id = p_student and level_run_id = p_run) then
    raise exception 'The representative is a student of the run' using errcode = '23514';
  end if;

  insert into learning.class_representatives (level_run_id, student_id)
  values (p_run, p_student)
  on conflict (level_run_id) do update set student_id = excluded.student_id, chosen_at = now();

  perform audit.log('representative.chosen', 'level_run', p_run::text, null,
    jsonb_build_object('student', p_student));
end;
$$;

create or replace function learning.record_feedback_meeting(p_run uuid, p_at timestamptz default now())
returns void
language plpgsql
security definer
set search_path = core, catalogue, learning, pg_temp
as $$
declare
  v_run catalogue.level_runs;
  v_week integer;
begin
  select * into v_run from catalogue.level_runs where id = p_run;
  if v_run.id is null then
    raise exception 'Run % does not exist', p_run using errcode = '23503';
  end if;

  v_week := ((p_at::date - v_run.starts_on) / 7) + 1;
  if v_week > coalesce(core.get_setting_int('learning.feedback_meeting_week'), 8) then
    raise exception 'The feedback meeting is held before week % (CF12)',
      core.get_setting_int('learning.feedback_meeting_week') using errcode = '23514';
  end if;

  update learning.class_representatives set feedback_meeting_at = p_at where level_run_id = p_run;
  if not found then
    raise exception 'Run % has no representative yet', p_run using errcode = '23514';
  end if;
end;
$$;

create or replace function learning.job_feedback_meetings()
returns integer
language plpgsql
security definer
set search_path = core, catalogue, learning, ops, pg_temp
as $$
declare
  r record;
  v_count integer := 0;
  v_week integer := coalesce(core.get_setting_int('learning.feedback_meeting_week'), 8);
begin
  for r in
    select lr.id
    from catalogue.level_runs lr
    left join learning.class_representatives cr on cr.level_run_id = lr.id
    where lr.run_status in ('activated', 'started')
      and current_date >= lr.starts_on + ((v_week - 2) * 7)
      and current_date < lr.starts_on + (v_week * 7)
      and (cr.feedback_meeting_at is null)
  loop
    if not exists (
      select 1 from ops.tasks t
      where t.source = 'feedback_meeting' and t.status = 'open' and t.detail like '%' || r.id::text || '%'
    ) then
      perform core.create_task('Hold the class feedback meeting before week ' || v_week,
        'ProgrammeLead', 'Run ' || r.id::text || ' has no recorded feedback meeting (CF12).',
        now() + interval '2 days', 'feedback_meeting');
      v_count := v_count + 1;
    end if;
  end loop;
  return v_count;
end;
$$;
