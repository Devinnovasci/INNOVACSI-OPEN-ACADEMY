-- B7: engagement tracking and at-risk alerts (§8, CF3, D41).
-- Attendance never changes a mark; a student who watches every recording is never flagged.

create table if not exists catalogue.engagement_weeks (
  student_id uuid not null references core.profiles(user_id) on delete cascade,
  level_run_id uuid not null references catalogue.level_runs(id) on delete cascade,
  week_no smallint not null check (week_no between 1 and 13),
  live_minutes integer not null default 0 check (live_minutes >= 0),
  recording_pct numeric(5,2) not null default 0 check (recording_pct between 0 and 100),
  milestone_submitted boolean not null default false,
  engaged boolean not null default false,
  recorded_at timestamptz not null default now(),
  primary key (student_id, level_run_id, week_no)
);

comment on table catalogue.engagement_weeks is
  'Per student per week: live minutes, recording watched, milestone submitted. The student can see their own row (D41).';

create table if not exists catalogue.at_risk_alerts (
  id uuid primary key default gen_random_uuid(),
  student_id uuid not null references core.profiles(user_id) on delete cascade,
  level_run_id uuid not null references catalogue.level_runs(id) on delete cascade,
  reason catalogue.alert_reason not null,
  raised_at timestamptz not null default now(),
  contacted_at timestamptz,
  contacted_by uuid,
  resolved_at timestamptz,
  note text
);

comment on table catalogue.at_risk_alerts is
  'Escalation of §8: one week not engaged shows behind; two consecutive weeks alert the mentor; four weeks in a level need a written recovery plan.';

create unique index if not exists at_risk_alerts_open_once
  on catalogue.at_risk_alerts (student_id, level_run_id, reason)
  where resolved_at is null;

-- Engaged = attended live, or watched 80% of the recordings, or submitted the milestone due (§8).
create or replace function catalogue.record_engagement(
  p_student uuid,
  p_run uuid,
  p_week integer,
  p_live_minutes integer default 0,
  p_recording_pct numeric default 0,
  p_milestone boolean default false
)
returns boolean
language plpgsql
security definer
set search_path = core, catalogue, pg_temp
as $$
declare
  v_threshold numeric := coalesce(core.get_setting_numeric('catalogue.engagement_recording_pct'), 80);
  v_engaged boolean;
begin
  if not (core.current_actor() = p_student
          or core.has_any_role(array['Instructor', 'MentorTA', 'Registrar', 'ProgrammeLead', 'Support', 'SuperAdmin']::core.role_type[])) then
    raise exception 'Only the student, their mentor or staff may record engagement' using errcode = '42501';
  end if;

  v_engaged := (p_live_minutes > 0) or (p_recording_pct >= v_threshold) or p_milestone;

  insert into catalogue.engagement_weeks (
    student_id, level_run_id, week_no, live_minutes, recording_pct, milestone_submitted, engaged, recorded_at
  )
  values (p_student, p_run, p_week, p_live_minutes, p_recording_pct, p_milestone, v_engaged, now())
  on conflict (student_id, level_run_id, week_no) do update
    set live_minutes = excluded.live_minutes,
        recording_pct = excluded.recording_pct,
        milestone_submitted = excluded.milestone_submitted,
        engaged = excluded.engaged,
        recorded_at = now();

  return v_engaged;
end;
$$;

create or replace function catalogue.raise_alert(
  p_student uuid,
  p_run uuid,
  p_reason catalogue.alert_reason,
  p_note text default null
)
returns uuid
language plpgsql
security definer
set search_path = core, catalogue, ops, pg_temp
as $$
declare
  v_id uuid;
begin
  insert into catalogue.at_risk_alerts (student_id, level_run_id, reason, note)
  values (p_student, p_run, p_reason, p_note)
  on conflict (student_id, level_run_id, reason) where resolved_at is null do nothing
  returning id into v_id;

  if v_id is not null and p_reason = 'two_consecutive_weeks' then
    perform core.create_task(
      'Contact an at-risk student within 3 days',
      'ProgrammeLead',
      'Two consecutive weeks with no engagement (D41).',
      now() + (coalesce(core.get_setting_int('catalogue.engagement_contact_days'), 3) || ' days')::interval,
      'engagement'
    );
  end if;

  return v_id;
end;
$$;

-- Evaluates one week of one run and raises the alerts of §8.
create or replace function catalogue.evaluate_engagement(p_run uuid, p_week integer)
returns integer
language plpgsql
security definer
set search_path = core, catalogue, pg_temp
as $$
declare
  v_alert_days integer := coalesce(core.get_setting_int('catalogue.engagement_alert_days'), 7);
  v_student record;
  v_current boolean;
  v_previous boolean;
  v_recent boolean;
  v_milestone_due boolean;
  v_raised integer := 0;
begin
  if not core.has_any_role(array['Registrar', 'ProgrammeLead', 'Support', 'SuperAdmin']::core.role_type[]) then
    raise exception 'Only the Registrar, a Programme Lead or Support evaluates engagement' using errcode = '42501';
  end if;

  select (milestone is not null) into v_milestone_due
  from catalogue.level_plan_weeks
  where level_run_id = p_run and week_no = p_week;

  for v_student in
    select distinct p.student_id
    from catalogue.student_level_progress p
    where p.level_run_id = p_run and p.status = 'active'
  loop
    select engaged into v_current
    from catalogue.engagement_weeks
    where student_id = v_student.student_id and level_run_id = p_run and week_no = p_week;

    continue when coalesce(v_current, false);

    select engaged into v_previous
    from catalogue.engagement_weeks
    where student_id = v_student.student_id and level_run_id = p_run and week_no = p_week - 1;

    select exists (
      select 1 from catalogue.engagement_weeks
      where student_id = v_student.student_id
        and level_run_id = p_run
        and engaged
        and recorded_at >= now() - (v_alert_days || ' days')::interval
    ) into v_recent;

    if not v_recent then
      if catalogue.raise_alert(v_student.student_id, p_run, 'no_contact_7_days',
                               'No live attendance and no recording viewed within 7 days') is not null then
        v_raised := v_raised + 1;
      end if;
    end if;

    if v_previous is not null and coalesce(v_previous, false) = false then
      if catalogue.raise_alert(v_student.student_id, p_run, 'two_consecutive_weeks',
                               'Two consecutive weeks without engagement') is not null then
        v_raised := v_raised + 1;
      end if;
    end if;

    if coalesce(v_milestone_due, false) then
      if not exists (
        select 1 from catalogue.engagement_weeks
        where student_id = v_student.student_id and level_run_id = p_run
          and week_no = p_week and milestone_submitted
      ) then
        if catalogue.raise_alert(v_student.student_id, p_run, 'missed_milestone',
                                 'A project milestone due this week was not submitted') is not null then
          v_raised := v_raised + 1;
        end if;
      end if;
    end if;

    -- Four weeks not engaged inside one level need a written recovery plan (D41).
    if p_week >= 4 and not exists (
      select 1 from catalogue.engagement_weeks
      where student_id = v_student.student_id and level_run_id = p_run
        and week_no > p_week - 4 and week_no <= p_week and engaged
    ) then
      if catalogue.raise_alert(v_student.student_id, p_run, 'four_weeks_not_engaged',
                               'Four weeks without engagement; agree a written recovery plan') is not null then
        v_raised := v_raised + 1;
      end if;
    end if;
  end loop;

  return v_raised;
end;
$$;

create or replace function catalogue.mark_alert_contacted(p_alert uuid, p_note text default null)
returns void
language plpgsql
security definer
set search_path = core, catalogue, pg_temp
as $$
begin
  if not core.has_any_role(array['MentorTA', 'Instructor', 'ProgrammeLead', 'Support', 'Registrar', 'SuperAdmin']::core.role_type[]) then
    raise exception 'Only staff may record contact with a student' using errcode = '42501';
  end if;

  update catalogue.at_risk_alerts
     set contacted_at = now(), contacted_by = core.current_actor(), note = coalesce(p_note, note)
   where id = p_alert;
end;
$$;

-- The daily job: every active run, the week that has just closed.
create or replace function catalogue.job_engagement()
returns integer
language plpgsql
security definer
set search_path = core, catalogue, pg_temp
as $$
declare
  v_run record;
  v_week smallint;
  v_total integer := 0;
begin
  for v_run in
    select r.id, r.starts_on
    from catalogue.level_runs r
    where r.run_status in ('activated', 'started')
  loop
    v_week := least(greatest(((current_date - v_run.starts_on) / 7)::smallint, 1), 13);
    v_total := v_total + catalogue.evaluate_engagement(v_run.id, v_week);
  end loop;

  return v_total;
end;
$$;
