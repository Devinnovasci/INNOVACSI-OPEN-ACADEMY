-- D8: content operations (CF13) and the scheduled jobs D owns (Pack S7).
-- Versions, annual review, the link checker, take-downs, commission warnings and the bench.

create or replace function learning.register_link_check(p_version uuid, p_url text, p_ok boolean)
returns void
language plpgsql
security definer
set search_path = core, learning, audit, pg_temp
as $$
begin
  if not core.has_any_role(array['SystemAdmin', 'CurriculumQualityLead', 'SuperAdmin']::core.role_type[]) then
    raise exception 'Only the link checker records a result (CF13)' using errcode = '42501';
  end if;

  insert into learning.link_checks (version_id, url, status, checked_at, fixed_at)
  values (p_version, p_url, case when p_ok then 'ok' else 'broken' end, now(),
          case when p_ok then now() end)
  on conflict (version_id, url) do update
    set status = excluded.status,
        checked_at = excluded.checked_at,
        fixed_at = case when p_ok then now() else learning.link_checks.fixed_at end;
end;
$$;

-- A broken link is fixed within 7 days (data).
create or replace function learning.job_link_checks()
returns integer
language plpgsql
security definer
set search_path = core, learning, ops, pg_temp
as $$
declare
  r record;
  v_days integer := coalesce(core.get_setting_int('learning.link_fix_days'), 7);
  v_count integer := 0;
begin
  for r in
    select lc.id, lc.url, lc.checked_at
    from learning.link_checks lc
    where lc.status = 'broken'
      and lc.fixed_at is null
      and lc.checked_at < now() - make_interval(days => v_days)
  loop
    if not exists (
      select 1 from ops.tasks t
      where t.source = 'link_check' and t.status = 'open' and t.detail like '%' || r.id::text || '%'
    ) then
      perform core.create_task('A course link is still broken after ' || v_days || ' days',
        'CurriculumQualityLead', 'Link ' || r.id::text || ' (' || r.url || ') was broken on ' || r.checked_at::date || ' (CF13).',
        now() + interval '1 day', 'link_check');
      v_count := v_count + 1;
    end if;
  end loop;
  return v_count;
end;
$$;

-- A course is reviewed once a year, or after two runs if that is sooner (CF13).
create or replace function learning.review_due(p_course uuid)
returns boolean
language plpgsql
stable
security definer
set search_path = core, catalogue, learning, pg_temp
as $$
declare
  v_version learning.course_versions;
  v_months integer := coalesce(core.get_setting_int('learning.annual_review_months'), 12);
  v_runs integer := coalesce(core.get_setting_int('learning.review_after_runs'), 2);
begin
  select * into v_version from learning.course_versions
   where course_id = p_course and state = 'published';

  if v_version.id is null then
    return false;
  end if;

  if v_version.published_at < now() - make_interval(months => v_months) then
    return true;
  end if;

  return (
    select count(*) >= v_runs
    from catalogue.course_levels cl
    join catalogue.levels l on l.id = cl.level_id
    join catalogue.cohorts co on co.programme_id = l.programme_id
    join catalogue.level_runs r on r.cohort_id = co.id
    where cl.course_id = p_course
      and r.run_status = 'completed'
      and r.ends_on >= v_version.published_at::date
  );
end;
$$;

create or replace function learning.job_annual_reviews()
returns integer
language plpgsql
security definer
set search_path = core, catalogue, learning, ops, pg_temp
as $$
declare
  r record;
  v_count integer := 0;
begin
  for r in
    select v.id as version_id, c.code, c.title
    from learning.course_versions v
    join catalogue.courses c on c.id = v.course_id
    where v.state = 'published' and learning.review_due(v.course_id)
  loop
    if not exists (
      select 1 from ops.tasks t
      where t.source = 'annual_review' and t.status = 'open'
        and t.detail like '%' || r.version_id::text || '%'
    ) then
      perform core.create_task('Annual review: ' || r.code || ' ' || r.title,
        'Instructor', 'Version ' || r.version_id::text || ' is due for its annual review: currency, software versions, links and evaluations (CF13).',
        now() + interval '14 days', 'annual_review');
      v_count := v_count + 1;
    end if;
  end loop;
  return v_count;
end;
$$;

-- Take-down: acknowledged within 2 working days, material removed pending review, outcome logged.
create or replace function learning.open_takedown(
  p_complainant text,
  p_material_ref text,
  p_version uuid default null
)
returns uuid
language plpgsql
security definer
set search_path = core, learning, audit, pg_temp
as $$
declare
  v_id uuid;
begin
  if not core.has_any_role(array['CurriculumQualityLead', 'Support', 'AcademicDirector', 'SuperAdmin']::core.role_type[]) then
    raise exception 'A take-down is recorded by the Curriculum and Quality Lead or Support (CF13)' using errcode = '42501';
  end if;

  insert into learning.takedowns (complainant, material_ref, version_id)
  values (p_complainant, p_material_ref, p_version)
  returning id into v_id;

  perform audit.log('takedown.opened', 'takedown', v_id::text, null,
    jsonb_build_object('complainant', p_complainant, 'material', p_material_ref));
  return v_id;
end;
$$;

create or replace function learning.acknowledge_takedown(p_takedown uuid)
returns void
language plpgsql
security definer
set search_path = core, learning, audit, pg_temp
as $$
declare
  v learning.takedowns;
begin
  if not core.has_any_role(array['CurriculumQualityLead', 'Support', 'AcademicDirector', 'SuperAdmin']::core.role_type[]) then
    raise exception 'Only the Curriculum and Quality Lead acknowledges a take-down (CF13)' using errcode = '42501';
  end if;

  select * into v from learning.takedowns where id = p_takedown for update;
  if v.id is null then
    raise exception 'Take-down % does not exist', p_takedown using errcode = '23503';
  end if;

  update learning.takedowns
     set acked_at = now(), removed_at = now(), status = 'removed'
   where id = p_takedown;

  perform audit.log('takedown.acknowledged', 'takedown', p_takedown::text,
    jsonb_build_object('status', v.status),
    jsonb_build_object('status', 'removed', 'material_removed', v.material_ref));
end;
$$;

create or replace function learning.resolve_takedown(p_takedown uuid, p_outcome text, p_rejected boolean default false)
returns void
language plpgsql
security definer
set search_path = core, learning, audit, pg_temp
as $$
begin
  if not core.has_any_role(array['CurriculumQualityLead', 'AcademicDirector', 'SuperAdmin']::core.role_type[]) then
    raise exception 'Only the Curriculum and Quality Lead resolves a take-down (CF13)' using errcode = '42501';
  end if;

  update learning.takedowns
     set status = case when p_rejected then 'rejected' else 'resolved' end,
         outcome = p_outcome
   where id = p_takedown;

  if not found then
    raise exception 'Take-down % does not exist', p_takedown using errcode = '23503';
  end if;

  perform audit.log('takedown.resolved', 'takedown', p_takedown::text, null,
    jsonb_build_object('outcome', p_outcome, 'rejected', p_rejected));
end;
$$;

create or replace function learning.takedown_ack_overdue(p_takedown uuid)
returns boolean
language sql
stable
security definer
set search_path = core, learning, pg_temp
as $$
  select t.acked_at is null
     and now() > t.received_at + make_interval(days => coalesce(core.get_setting_int('learning.takedown_ack_days'), 2))
  from learning.takedowns t where t.id = p_takedown;
$$;

-- The Programme Lead is alerted at 12, 8 and 6 weeks before a build's publish-by date (D104, D75).
create or replace function learning.job_commission_alerts()
returns integer
language plpgsql
security definer
set search_path = core, catalogue, learning, ops, pg_temp
as $$
declare
  r record;
  v_marks integer[];
  v_mark integer;
  v_count integer := 0;
begin
  select array_agg((w)::text::integer * 7) into v_marks
  from jsonb_array_elements_text(coalesce(core.get_setting('learning.commission_alert_weeks'), '[12, 8, 6]'::jsonb)) w;
  for r in
    select cm.id, cm.due_publish_by, c.code, c.title,
           exists (select 1 from learning.course_versions v
                    where v.course_id = cm.course_id and v.state = 'published') as published
    from learning.commissions cm
    join catalogue.courses c on c.id = cm.course_id
    where cm.status <> 'paid'
  loop
    if r.published then
      continue;
    end if;

    foreach v_mark in array v_marks loop
      if r.due_publish_by - current_date <= v_mark and r.due_publish_by - current_date > v_mark - 7 then
        if not exists (
          select 1 from ops.tasks t
          where t.source = 'commission_alert_' || v_mark
            and t.status = 'open'
            and t.detail like '%' || r.id::text || '%'
        ) then
          perform core.create_task(
            format('%s weeks to publish %s %s', v_mark / 7, r.code, r.title),
            'ProgrammeLead',
            format('Commission %s is due to publish by %s (D104).', r.id, r.due_publish_by),
            r.due_publish_by::timestamptz, 'commission_alert_' || v_mark);
          v_count := v_count + 1;
        end if;
      end if;
    end loop;
  end loop;
  return v_count;
end;
$$;

create or replace function learning.job_pool_reapproval()
returns integer
language plpgsql
security definer
set search_path = core, learning, ops, pg_temp
as $$
declare
  r record;
  v_count integer := 0;
begin
  for r in
    select id, approved_until from learning.pool_members
    where status in ('listed', 'probation')
      and (approved_until is null or approved_until < current_date + 30)
  loop
    if not exists (
      select 1 from ops.tasks t
      where t.source = 'pool_reapproval' and t.status = 'open' and t.detail like '%' || r.id::text || '%'
    ) then
      perform core.create_task('Re-approve a pool member for the coming year',
        'ProgrammeLead', 'Pool member ' || r.id::text || ' is due for annual re-approval (CF8).',
        now() + interval '14 days', 'pool_reapproval');
      v_count := v_count + 1;
    end if;
  end loop;
  return v_count;
end;
$$;

-- A run holds at least one live session a week (one every second week in light mode).
create or replace function learning.job_session_coverage()
returns integer
language plpgsql
security definer
set search_path = core, catalogue, learning, ops, pg_temp
as $$
declare
  r record;
  v_week integer;
  v_interval integer;
  v_count integer := 0;
  v_weeks integer;
begin
  for r in
    select lr.id, lr.starts_on, lr.ends_on
    from catalogue.level_runs lr
    where lr.run_status in ('activated', 'started')
      and current_date >= lr.starts_on
  loop
    v_weeks := least(((current_date - r.starts_on) / 7) + 1, 13);
    v_interval := learning.session_interval_weeks(r.id);

    v_week := 1;
    while v_week <= v_weeks loop
      if not exists (
        select 1 from learning.live_sessions s
        where s.level_run_id = r.id
          and s.status <> 'failed'
          and s.starts_at::date between r.starts_on + ((v_week - 1) * 7) and r.starts_on + ((v_week - 1) * 7) + 6
      ) then
        if not exists (
          select 1 from ops.tasks t
          where t.source = 'session_coverage' and t.status = 'open'
            and t.detail like '%' || r.id::text || ' week ' || v_week || '%'
        ) then
          perform core.create_task('No live session in week ' || v_week,
            'ProgrammeLead',
            'Run ' || r.id::text || ' week ' || v_week || ' has no live session; the run needs one every '
              || v_interval || ' week(s) (D9).',
            now() + interval '2 days', 'session_coverage');
          v_count := v_count + 1;
        end if;
      end if;
      v_week := v_week + v_interval;
    end loop;
  end loop;
  return v_count;
end;
$$;

-- The staff view of a course: what is published, what the test said, what is broken.
create or replace view learning.v_course_status as
select
  c.id as course_id,
  c.code,
  c.title,
  c.status as catalogue_status,
  v.id as version_id,
  v.version_no,
  v.state,
  v.course_hours,
  g.software_env,
  g.hosted_alternative,
  g.weak_computer_test,
  (select count(*) from learning.licences l where l.version_id = v.id and l.item_type = 'reading') as readings,
  (select count(*) from learning.licences l where l.version_id = v.id and l.item_type = 'reading' and not l.open_access) as paywalled_readings,
  (select count(*) from learning.link_checks lc where lc.version_id = v.id and lc.status = 'broken' and lc.fixed_at is null) as broken_links,
  (select count(*) from learning.modules m where m.course_version_id = v.id) as modules,
  (select count(*) from learning.lessons ls
     join learning.modules m on m.id = ls.module_id
    where m.course_version_id = v.id) as lessons,
  (select cm.instructor_id from learning.commissions cm where cm.course_id = c.id) as build_instructor,
  (select cm.status from learning.commissions cm where cm.course_id = c.id) as commission_status
from catalogue.courses c
left join learning.course_versions v on v.course_id = c.id and v.state = 'published'
left join learning.course_guides g on g.version_id = v.id;

comment on view learning.v_course_status is
  'The Curriculum and Quality Lead''s queue: published state, weak-computer test, paywalled readings and broken links.';

-- The review queue: a submitted course waits no longer than the review time (D104).
create or replace function learning.job_review_queue()
returns integer
language plpgsql
security definer
set search_path = core, catalogue, learning, ops, pg_temp
as $$
declare
  r record;
  v_days integer := coalesce(core.get_setting_int('learning.publish_review_days'), 5);
  v_count integer := 0;
begin
  for r in
    select v.id, c.code
    from learning.course_versions v
    join catalogue.courses c on c.id = v.course_id
    where v.state = 'submitted'
      and v.submitted_at < now() - make_interval(days => v_days)
  loop
    if not exists (
      select 1 from ops.tasks t
      where t.source = 'review_queue' and t.status = 'open'
        and t.detail like '%' || r.id::text || '%'
    ) then
      perform core.create_task('Quality review overdue: ' || r.code,
        'CurriculumQualityLead',
        'Version ' || r.id::text || ' has waited longer than ' || v_days || ' working days for review (D104).',
        now() + interval '1 day', 'review_queue');
      v_count := v_count + 1;
    end if;
  end loop;
  return v_count;
end;
$$;

create or replace function learning.interim_overdue(p_report uuid)
returns boolean
language sql
stable
security definer
set search_path = core, learning, pg_temp
as $$
  select r.interim_at is null
     and now() > r.created_at + make_interval(days => coalesce(core.get_setting_int('learning.interim_measure_days'), 1))
  from learning.abuse_reports r where r.id = p_report;
$$;
