-- B4: capacity, seat order, waitlist, repeater projection and delivery modes (§6.5, D8, D47, D74, D81).
-- B owns the seat rule; C, D and F feed counts through one function.

create table if not exists catalogue.run_signals (
  level_run_id uuid primary key references catalogue.level_runs(id) on delete cascade,
  committed_count integer not null default 0 check (committed_count >= 0),
  paid_count integer not null default 0 check (paid_count >= 0),
  content_ok boolean not null default false,
  staff_ok boolean not null default false,
  margin_ok boolean not null default false,
  updated_at timestamptz not null default now()
);

comment on table catalogue.run_signals is
  'Counts and checks B reads: committed students from C, paid installments from F, content and staffing from D. Written only through set_run_signals().';

create table if not exists catalogue.seats (
  id uuid primary key default gen_random_uuid(),
  level_run_id uuid not null references catalogue.level_runs(id) on delete cascade,
  student_id uuid not null references core.profiles(user_id) on delete cascade,
  seat_class catalogue.seat_class not null,
  position integer not null,
  status catalogue.seat_status not null default 'seated',
  accepted_at timestamptz not null default now(),
  created_at timestamptz not null default now(),
  unique (level_run_id, student_id)
);

comment on table catalogue.seats is
  'Seat order of §6.5: progressors, repeaters, direct entrants, new applicants, consolidated students, then the waitlist.';

create index if not exists seats_run_idx on catalogue.seats (level_run_id, status);

create or replace function catalogue.seat_rank(p_class catalogue.seat_class)
returns integer
language sql
immutable
as $$
  select case p_class
    when 'progressor' then 1
    when 'repeater' then 2
    when 'direct_entry' then 3
    when 'new_applicant' then 4
    when 'consolidated' then 5
    else 6
  end;
$$;

create or replace function catalogue.run_cap(p_run uuid)
returns integer
language sql
stable
security definer
set search_path = core, catalogue, pg_temp
as $$
  select coalesce(
    (select cap from catalogue.sections where level_run_id = p_run order by label limit 1),
    core.get_setting_int('catalogue.run_cap'),
    30
  );
$$;

create or replace function catalogue.committed_count(p_run uuid)
returns integer
language sql
stable
security definer
set search_path = catalogue, pg_temp
as $$
  select coalesce((select committed_count from catalogue.run_signals where level_run_id = p_run), 0);
$$;

-- C (committed), F (paid, margin) and D (content, staffing) each update their own fields.
create or replace function catalogue.set_run_signals(
  p_run uuid,
  p_committed integer default null,
  p_paid integer default null,
  p_content_ok boolean default null,
  p_staff_ok boolean default null,
  p_margin_ok boolean default null
)
returns void
language plpgsql
security definer
set search_path = core, catalogue, pg_temp
as $$
declare
  v_roles core.role_type[] := array['Registrar', 'AdmissionOfficer', 'FinanceOfficer', 'ProgrammeLead',
                                     'CurriculumQualityLead', 'SuperAdmin']::core.role_type[];
begin
  if not core.has_any_role(v_roles) then
    raise exception 'Only the owning roles set run signals' using errcode = '42501';
  end if;

  insert into catalogue.run_signals as s (
    level_run_id, committed_count, paid_count, content_ok, staff_ok, margin_ok, updated_at
  )
  values (
    p_run, coalesce(p_committed, 0), coalesce(p_paid, 0),
    coalesce(p_content_ok, false), coalesce(p_staff_ok, false), coalesce(p_margin_ok, false), now()
  )
  on conflict (level_run_id) do update
    set committed_count = coalesce(p_committed, s.committed_count),
        paid_count = coalesce(p_paid, s.paid_count),
        content_ok = coalesce(p_content_ok, s.content_ok),
        staff_ok = coalesce(p_staff_ok, s.staff_ok),
        margin_ok = coalesce(p_margin_ok, s.margin_ok),
        updated_at = now();
end;
$$;

create or replace function catalogue.resequence_seats(p_run uuid)
returns void
language sql
security definer
set search_path = catalogue, pg_temp
as $$
  with ordered as (
    select id, row_number() over (order by catalogue.seat_rank(seat_class), accepted_at, created_at) as pos
    from catalogue.seats
    where level_run_id = p_run and status <> 'withdrawn'
  )
  update catalogue.seats s
     set position = ordered.pos
    from ordered
   where s.id = ordered.id;
$$;

create or replace function catalogue.assign_seat(
  p_run uuid,
  p_student uuid,
  p_class catalogue.seat_class,
  p_accepted_at timestamptz default now()
)
returns catalogue.seat_status
language plpgsql
security definer
set search_path = core, catalogue, pg_temp
as $$
declare
  v_cap integer;
  v_rank integer;
  v_ahead integer;
  v_position integer;
  v_status catalogue.seat_status;
  v_run catalogue.level_runs;
begin
  if not core.has_any_role(array['Registrar', 'AdmissionOfficer', 'SuperAdmin']::core.role_type[]) then
    raise exception 'Only the Registrar or the Admission Officer assigns a seat' using errcode = '42501';
  end if;

  select * into v_run from catalogue.level_runs where id = p_run;
  if v_run.id is null then
    raise exception 'Unknown level run %', p_run using errcode = '23503';
  end if;

  v_cap := catalogue.run_cap(p_run);
  v_rank := catalogue.seat_rank(p_class);

  select count(*) into v_ahead
  from catalogue.seats s
  where s.level_run_id = p_run
    and s.status = 'seated'
    and (catalogue.seat_rank(s.seat_class) < v_rank
         or (catalogue.seat_rank(s.seat_class) = v_rank and s.accepted_at <= p_accepted_at));

  v_position := v_ahead + 1;
  v_status := case when v_position <= v_cap then 'seated'::catalogue.seat_status
                   else 'waitlisted'::catalogue.seat_status end;

  insert into catalogue.seats (level_run_id, student_id, seat_class, position, status, accepted_at)
  values (p_run, p_student, p_class, v_position, v_status, p_accepted_at)
  on conflict (level_run_id, student_id) do update
    set seat_class = excluded.seat_class,
        status = excluded.status,
        accepted_at = excluded.accepted_at;

  perform catalogue.resequence_seats(p_run);
  perform audit.log('seat.assigned', 'level_run', p_run::text, null,
                    jsonb_build_object('student', p_student, 'class', p_class, 'status', v_status));
  return v_status;
end;
$$;

-- A place that opens is filled automatically from the waitlist (§6.5).
create or replace function catalogue.promote_waitlist(p_run uuid)
returns integer
language plpgsql
security definer
set search_path = core, catalogue, pg_temp
as $$
declare
  v_cap integer;
  v_seated integer;
  v_next uuid;
  v_promoted integer := 0;
begin
  v_cap := catalogue.run_cap(p_run);

  loop
    select count(*) into v_seated from catalogue.seats where level_run_id = p_run and status = 'seated';
    exit when v_seated >= v_cap;

    select id into v_next
    from catalogue.seats
    where level_run_id = p_run and status = 'waitlisted'
    order by catalogue.seat_rank(seat_class), accepted_at
    limit 1;

    exit when v_next is null;

    update catalogue.seats set status = 'seated' where id = v_next;
    v_promoted := v_promoted + 1;
  end loop;

  if v_promoted > 0 then
    perform catalogue.resequence_seats(p_run);
    perform audit.log('waitlist.promoted', 'level_run', p_run::text, null,
                      jsonb_build_object('promoted', v_promoted));
  end if;

  return v_promoted;
end;
$$;

create or replace function catalogue.withdraw_seat(p_run uuid, p_student uuid)
returns void
language plpgsql
security definer
set search_path = core, catalogue, pg_temp
as $$
begin
  if not core.has_any_role(array['Registrar', 'AdmissionOfficer', 'SuperAdmin']::core.role_type[]) then
    raise exception 'Only the Registrar or the Admission Officer withdraws a seat' using errcode = '42501';
  end if;

  update catalogue.seats
     set status = 'withdrawn'
   where level_run_id = p_run and student_id = p_student;

  perform catalogue.promote_waitlist(p_run);
end;
$$;

-- Repeater projection: previous cohort size at that level times the repeat rate (D81).
create or replace function catalogue.repeater_projection(p_previous_size integer)
returns integer
language sql
stable
security definer
set search_path = core, pg_temp
as $$
  select ceil(coalesce(p_previous_size, 0) * coalesce(core.get_setting_numeric('catalogue.repeat_rate'), 0.15))::integer;
$$;

-- A repeater seat earns half a new seat, so it consumes half a new applicant's place (D81).
create or replace function catalogue.new_beginner_places(p_previous_size integer)
returns integer
language sql
stable
security definer
set search_path = core, pg_temp
as $$
  select greatest(
    coalesce(core.get_setting_int('catalogue.run_cap'), 30)
      - ceil(catalogue.repeater_projection(p_previous_size) / 2.0)::integer,
    0
  );
$$;

-- Light mode under 8 students; reduced mode for a small run that carries admitted students (D74, D76).
create or replace function catalogue.apply_delivery_mode(p_run uuid)
returns catalogue.delivery_mode
language plpgsql
security definer
set search_path = core, catalogue, pg_temp
as $$
declare
  v_seated integer;
  v_threshold integer;
  v_run catalogue.level_runs;
  v_mode catalogue.delivery_mode;
begin
  select * into v_run from catalogue.level_runs where id = p_run;
  if v_run.id is null then
    raise exception 'Unknown level run %', p_run using errcode = '23503';
  end if;

  select count(*) into v_seated from catalogue.seats where level_run_id = p_run and status = 'seated';
  v_threshold := coalesce(core.get_setting_int('catalogue.light_mode_threshold'), 8);

  v_mode := case
    when v_seated >= v_threshold then 'standard'::catalogue.delivery_mode
    when v_run.kind in ('continuity', 'repeat', 'direct_entry') then 'reduced'::catalogue.delivery_mode
    else 'light'::catalogue.delivery_mode
  end;

  update catalogue.level_runs set delivery_mode = v_mode, updated_at = now() where id = p_run;
  return v_mode;
end;
$$;
