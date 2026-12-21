-- B6: activation, continuity, the April direct-entry run, and the academic calendar feed (§5, §6.2, §6.4, §6.6, CF21).

create table if not exists catalogue.calendar_publications (
  id uuid primary key default gen_random_uuid(),
  intake_id uuid not null references catalogue.intakes(id) on delete cascade,
  version integer not null,
  reference text not null unique,
  published_by uuid,
  published_at timestamptz not null default now(),
  unique (intake_id, version)
);

comment on table catalogue.calendar_publications is
  'Each published academic calendar carries a reference and a version (CF21).';

-- Activation of §6.2: admission closed, run on the approved list, one paid student, content published.
create or replace function catalogue.activate_level_run(p_run uuid)
returns void
language plpgsql
security definer
set search_path = core, catalogue, pg_temp
as $$
declare
  v_run catalogue.level_runs;
  v_cohort catalogue.cohorts;
  v_list_status catalogue.run_list_status;
  v_decision catalogue.run_list_decision;
  v_close_days integer := coalesce(core.get_setting_int('catalogue.admission_close_days'), 7);
  v_paid integer;
  v_level uuid;
  v_other uuid;
begin
  if not core.has_role('Registrar') and not core.has_role('SuperAdmin') then
    raise exception 'Only the Registrar activates a run (D19)' using errcode = '42501';
  end if;

  select * into v_run from catalogue.level_runs where id = p_run;
  if v_run.id is null then
    raise exception 'Unknown level run %', p_run using errcode = '23503';
  end if;

  if v_run.run_status in ('activated', 'started', 'completed') then
    raise exception 'Run % is already %', p_run, v_run.run_status using errcode = '23514';
  end if;

  select * into v_cohort from catalogue.cohorts where id = v_run.cohort_id;

  -- Admission and payment for the run have closed.
  if current_date < v_run.starts_on - v_close_days then
    raise exception 'Admission for this run closes % days before % (D74)', v_close_days, v_run.starts_on
      using errcode = '23514';
  end if;

  -- The run is on the Academic Director's approved list (D95).
  select l.status, i.decision into v_list_status, v_decision
  from catalogue.run_lists l
  join catalogue.run_list_items i on i.run_list_id = l.id
  where l.intake_id = v_cohort.intake_id and i.level_run_id = p_run;

  if v_list_status is distinct from 'approved' then
    raise exception 'No run is activated until the Academic Director approves the intake run list (D95)'
      using errcode = '23514';
  end if;

  if v_decision is null or v_decision not in ('approve', 'keep_light_mode', 'exception') then
    raise exception 'This run is not approved on the run list (D95)' using errcode = '23514';
  end if;

  -- At least one admitted student has paid this level's installment.
  v_paid := coalesce((select paid_count from catalogue.run_signals where level_run_id = p_run), 0);
  if v_paid < 1 then
    raise exception 'At least one admitted student must have paid before activation (D74)' using errcode = '23514';
  end if;

  -- The content of the first level to run is published (D75).
  select l.id into v_level
  from catalogue.levels l
  join catalogue.programmes pr on pr.id = l.programme_id
  where pr.id = v_cohort.programme_id and l.level = v_run.level;

  if not catalogue.level_content_ready(v_level) then
    raise exception 'The content of % is not published; the run cannot start (D75)', v_run.level
      using errcode = '23514';
  end if;

  -- One active cohort per programme per intake.
  select id into v_other
  from catalogue.cohorts
  where programme_id = v_cohort.programme_id
    and intake_id = v_cohort.intake_id
    and status = 'active'
    and id <> v_cohort.id;

  if v_other is not null then
    raise exception 'Programme % already has an active cohort in this intake (D19)', v_cohort.programme_id
      using errcode = '23514';
  end if;

  update catalogue.cohorts set status = 'active', updated_at = now() where id = v_cohort.id;
  update catalogue.level_runs set run_status = 'activated', updated_at = now() where id = p_run;

  perform core.emit_event('run.activated', 1, 'level_run', p_run,
                          jsonb_build_object('cohort', v_cohort.id, 'level', v_run.level,
                                             'starts_on', v_run.starts_on, 'paid', v_paid));
  perform audit.log('run.activated', 'level_run', p_run::text,
                    jsonb_build_object('status', v_run.run_status),
                    jsonb_build_object('status', 'activated', 'paid', v_paid));
end;
$$;

-- Continuity guarantee (D76): the next levels for admitted students are scheduled 18 months ahead.
create or replace function catalogue.schedule_continuity(p_programme uuid)
returns integer
language plpgsql
security definer
set search_path = core, catalogue, pg_temp
as $$
declare
  v_months integer := coalesce(core.get_setting_int('catalogue.continuity_months_ahead'), 18);
  v_horizon date := current_date + (v_months || ' months')::interval;
  v_created integer := 0;
  v_row record;
  v_next catalogue.level_code;
  v_exists uuid;
  v_run uuid;
begin
  if not core.has_any_role(array['Registrar', 'SuperAdmin']::core.role_type[]) then
    raise exception 'Only the Registrar schedules continuity runs (D76)' using errcode = '42501';
  end if;

  for v_row in
    select c.id as cohort_id,
           c.programme_id,
           max(p.level) as level,
           max(r.starts_on) as last_start
    from catalogue.cohorts c
    join catalogue.level_runs r on r.cohort_id = c.id
    join catalogue.student_level_progress p on p.level_run_id = r.id
    where c.programme_id = p_programme
      and c.status = 'active'
      and p.status <> 'completed'
    group by c.id, c.programme_id
  loop
    v_next := catalogue.next_level(v_row.level);
    continue when v_next is null;

    select r.id into v_exists
    from catalogue.level_runs r
    join catalogue.cohorts c2 on c2.id = r.cohort_id
    where c2.programme_id = v_row.programme_id and r.level = v_next
    limit 1;

    continue when v_exists is not null;

    if v_row.last_start + 91 <= v_horizon then
      v_run := catalogue.create_level_run(v_row.cohort_id, v_next, v_row.last_start + 91, 'continuity');
      v_created := v_created + 1;
    end if;
  end loop;

  return v_created;
end;
$$;

-- A stand-alone April direct-entry run exists only when at least one entrant is admitted and has paid (§6.6).
create or replace function catalogue.open_direct_entry_run(p_family uuid, p_starts_on date)
returns uuid
language plpgsql
security definer
set search_path = core, catalogue, pg_temp
as $$
declare
  v_intake uuid;
  v_programme uuid;
  v_cohort uuid;
  v_run uuid;
begin
  if not core.has_role('Registrar') and not core.has_role('SuperAdmin') then
    raise exception 'Only the Registrar opens the April direct-entry run' using errcode = '42501';
  end if;

  if extract(month from p_starts_on) <> 4 then
    raise exception 'Direct entry is offered once a year, in the April intake (D10)' using errcode = '23514';
  end if;

  select id into v_programme from catalogue.programmes where family_id = p_family;

  if not catalogue.level_content_ready(
       (select id from catalogue.levels where programme_id = v_programme and level = 'intermediate')) then
    raise exception 'Intermediate content is not published; this family offers no direct entry this year (D75)'
      using errcode = '23514';
  end if;

  select id into v_intake from catalogue.intakes
  where kind = 'direct_entry' and start_monday = p_starts_on;

  if v_intake is null then
    v_intake := catalogue.create_intake(extract(year from p_starts_on)::integer, 'direct_entry', p_starts_on);
  end if;

  insert into catalogue.cohorts (programme_id, intake_id, start_date, status, entry_level)
  values (v_programme, v_intake, p_starts_on, 'draft', 'intermediate')
  on conflict (programme_id, intake_id) do update set updated_at = now()
  returning id into v_cohort;

  v_run := catalogue.create_level_run(v_cohort, 'intermediate', p_starts_on, 'direct_entry');

  perform core.emit_event('direct_entry.opened', 1, 'level_run', v_run,
                          jsonb_build_object('family', p_family, 'intake', v_intake));
  perform audit.log('direct_entry.opened', 'level_run', v_run::text, null,
                    jsonb_build_object('family', p_family, 'starts_on', p_starts_on));
  return v_run;
end;
$$;

-- Every date the Academy publishes for an intake, derived from the start Monday (§5, CF21).
create or replace function catalogue.calendar_events(p_intake uuid)
returns table (day date, ends_on date, kind text, label text, time_zone text)
language sql
stable
security definer
set search_path = catalogue, core, pg_temp
as $$
  with intake as (select * from catalogue.intakes where id = p_intake),
  d as (select * from catalogue.intake_derived_dates(p_intake)),
  zone as (select coalesce(core.get_setting_text('academy.time_zone'), 'Africa/Lagos') as tz)
  select d.applications_open, null::date, 'applications_open',
         'Applications open for the ' || i.year || ' intake', z.tz
  from intake i, d, zone z
  union all
  select d.consolidation_decision, null::date, 'consolidation_decision',
         'Consolidation decision for new Beginner runs', z.tz
  from intake i, d, zone z
  union all
  select d.admission_close, null::date, 'admission_close',
         'Admission and payment close', z.tz
  from intake i, d, zone z
  union all
  select r.publish_by, null::date, 'content_publish_by',
         'Content for ' || r.level || ' must be published', z.tz
  from catalogue.level_runs r
  join catalogue.cohorts c on c.id = r.cohort_id
  cross join zone z
  where c.intake_id = p_intake
  union all
  select r.starts_on, r.ends_on, 'level_run',
         initcap(r.level::text) || ' level runs for 13 weeks', z.tz
  from catalogue.level_runs r
  join catalogue.cohorts c on c.id = r.cohort_id
  cross join zone z
  where c.intake_id = p_intake
  union all
  select r.results_on, null::date, 'results',
         initcap(r.level::text) || ' results published', z.tz
  from catalogue.level_runs r
  join catalogue.cohorts c on c.id = r.cohort_id
  cross join zone z
  where c.intake_id = p_intake
  union all
  select b.starts_on, b.ends_on, 'break', b.reason, z.tz
  from catalogue.calendar_breaks b
  cross join zone z
  where b.scope = 'academy'
  order by 1;
$$;

create or replace function catalogue.ics_feed(p_intake uuid)
returns text
language plpgsql
stable
security definer
set search_path = catalogue, core, pg_temp
as $$
declare
  v_lines text[] := array[
    'BEGIN:VCALENDAR',
    'VERSION:2.0',
    'PRODID:-//InnovaSci Open Academy//Academic Calendar//EN',
    'CALSCALE:GREGORIAN',
    'METHOD:PUBLISH'
  ];
  v_row record;
  v_seq integer := 0;
  v_zone text;
begin
  select coalesce(core.get_setting_text('academy.time_zone'), 'Africa/Lagos') into v_zone;
  v_lines := v_lines || ('X-WR-TIMEZONE:' || v_zone);

  for v_row in select * from catalogue.calendar_events(p_intake) loop
    v_seq := v_seq + 1;
    v_lines := v_lines || array[
      'BEGIN:VEVENT',
      'UID:' || p_intake::text || '-' || v_seq || '@innovasci.open.academy',
      'DTSTAMP:' || to_char(now() at time zone 'UTC', 'YYYYMMDD"T"HH24MISS"Z"'),
      'DTSTART;VALUE=DATE:' || to_char(v_row.day, 'YYYYMMDD'),
      case when v_row.ends_on is null then null
           else 'DTEND;VALUE=DATE:' || to_char(v_row.ends_on + 1, 'YYYYMMDD') end,
      'SUMMARY:' || replace(v_row.label, ',', '\,'),
      'CATEGORIES:' || v_row.kind,
      'END:VEVENT'
    ];
  end loop;

  v_lines := array_append(v_lines, 'END:VCALENDAR');

  return array_to_string(array_remove(v_lines, null), E'\r\n');
end;
$$;

-- A publication carries a reference and a version; the public page and the ICS share it (CF21).
create or replace function catalogue.publish_calendar(p_intake uuid)
returns text
language plpgsql
security definer
set search_path = core, catalogue, pg_temp
as $$
declare
  v_version integer;
  v_reference text;
begin
  if not core.has_any_role(array['Registrar', 'AcademicDirector', 'SuperAdmin']::core.role_type[]) then
    raise exception 'Only the Registrar or the Academic Director publishes the calendar' using errcode = '42501';
  end if;

  select coalesce(max(version), 0) + 1 into v_version
  from catalogue.calendar_publications where intake_id = p_intake;

  v_reference := 'ISOA-CAL-' || to_char(current_date, 'YYYY') || '-'
                 || substr(p_intake::text, 1, 8) || '-v' || v_version;

  insert into catalogue.calendar_publications (intake_id, version, reference, published_by)
  values (p_intake, v_version, v_reference, core.current_actor());

  perform audit.log('calendar.published', 'intake', p_intake::text, null,
                    jsonb_build_object('reference', v_reference, 'version', v_version));
  return v_reference;
end;
$$;
