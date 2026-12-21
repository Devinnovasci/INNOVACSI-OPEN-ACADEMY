-- B5: the run approval list and low-enrolment consolidation (§9, D94, D95; Annex A).
-- Students are never moved silently: every move is an offer with three answers and a deadline.

create table if not exists catalogue.nearest_family_map (
  id uuid primary key default gen_random_uuid(),
  source_family_id uuid not null references catalogue.programme_families(id) on delete cascade,
  rank smallint not null check (rank between 1 and 3),
  receiving_family_id uuid not null references catalogue.programme_families(id) on delete cascade,
  relationship_note text,
  cross_domain boolean not null default false,
  confirmed_by_both_leads boolean not null default false,
  version integer not null default 1,
  approved_by uuid,
  approved_at timestamptz,
  created_at timestamptz not null default now(),
  unique (source_family_id, rank, version),
  constraint map_no_self check (source_family_id <> receiving_family_id)
);

comment on table catalogue.nearest_family_map is
  'Annex A as versioned data: up to three ranked receiving families per family, with a relationship note (D94).';

create index if not exists map_source_idx on catalogue.nearest_family_map (source_family_id, version);

create table if not exists catalogue.run_lists (
  id uuid primary key default gen_random_uuid(),
  intake_id uuid not null unique references catalogue.intakes(id) on delete cascade,
  status catalogue.run_list_status not null default 'draft',
  approved_by uuid,
  approved_at timestamptz,
  notes text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

comment on table catalogue.run_lists is
  'The Academic Director approves one list per intake; no run is activated without it (D95).';

create table if not exists catalogue.run_list_items (
  id uuid primary key default gen_random_uuid(),
  run_list_id uuid not null references catalogue.run_lists(id) on delete cascade,
  level_run_id uuid not null unique references catalogue.level_runs(id) on delete cascade,
  committed_count integer not null default 0,
  content_ok boolean not null default false,
  staff_ok boolean not null default false,
  margin_ok boolean not null default false,
  decision catalogue.run_list_decision not null default 'pending',
  decided_by uuid,
  reason text,
  updated_at timestamptz not null default now()
);

create table if not exists catalogue.consolidation_rounds (
  id uuid primary key default gen_random_uuid(),
  intake_id uuid not null references catalogue.intakes(id) on delete cascade,
  decided_on date not null,
  map_version integer not null,
  log jsonb not null default '{}'::jsonb,
  created_by uuid,
  created_at timestamptz not null default now()
);

comment on table catalogue.consolidation_rounds is
  'Every consolidation round is logged with counts, the map version, the offers sent and each answer (D94).';

create table if not exists catalogue.move_offers (
  id uuid primary key default gen_random_uuid(),
  student_id uuid not null references core.profiles(user_id) on delete cascade,
  source_run_id uuid not null references catalogue.level_runs(id) on delete cascade,
  receiving_run_id uuid references catalogue.level_runs(id) on delete set null,
  reason text not null,
  relationship_note text not null,
  offered_at timestamptz not null default now(),
  due_on date not null,
  answer catalogue.move_answer not null default 'pending',
  answered_at timestamptz,
  applied boolean not null default false,
  unique (student_id, source_run_id)
);

comment on table catalogue.move_offers is
  'The three choices of D94: accept the move, defer with the fee held, or take a full refund. Silence means deferral, never a move.';

create index if not exists move_offers_source_idx on catalogue.move_offers (source_run_id, answer);

create or replace function catalogue.map_version()
returns integer
language sql
stable
security definer
set search_path = catalogue, pg_temp
as $$
  select coalesce(max(version), 1) from catalogue.nearest_family_map;
$$;

create or replace function catalogue.nearest_families(p_family uuid)
returns table (rank smallint, receiving_family_id uuid, code text, name text, relationship_note text, cross_domain boolean)
language sql
stable
security definer
set search_path = catalogue, pg_temp
as $$
  select m.rank, f.id, f.code, f.name,
         coalesce(m.relationship_note, 'Shared courses and software; the fields are close enough to continue in this family.'),
         m.cross_domain
  from catalogue.nearest_family_map m
  join catalogue.programme_families f on f.id = m.receiving_family_id
  where m.source_family_id = p_family
    and m.version = catalogue.map_version()
  order by m.rank;
$$;

-- A run that carries admitted students is never removed for being small (D76).
create or replace function catalogue.run_carries_admitted(p_run uuid)
returns boolean
language sql
stable
security definer
set search_path = catalogue, pg_temp
as $$
  select exists (
    select 1 from catalogue.student_level_progress p
    where p.level_run_id = p_run
      and (p.result = 'in_progress' or p.status = 'active')
  );
$$;

create or replace function catalogue.open_run_list(p_intake uuid)
returns uuid
language plpgsql
security definer
set search_path = core, catalogue, pg_temp
as $$
declare
  v_id uuid;
begin
  if not core.has_role('Registrar') and not core.has_role('SuperAdmin') then
    raise exception 'Only the Registrar opens the run list' using errcode = '42501';
  end if;

  insert into catalogue.run_lists (intake_id, status)
  values (p_intake, 'draft')
  on conflict (intake_id) do update set updated_at = now()
  returning id into v_id;

  insert into catalogue.run_list_items (run_list_id, level_run_id, committed_count)
  select v_id, r.id, catalogue.committed_count(r.id)
  from catalogue.level_runs r
  join catalogue.cohorts c on c.id = r.cohort_id
  where c.intake_id = p_intake
  on conflict (level_run_id) do update set committed_count = excluded.committed_count;

  perform audit.log('runlist.opened', 'intake', p_intake::text, null, jsonb_build_object('list', v_id));
  return v_id;
end;
$$;

create or replace function catalogue.record_run_check(
  p_run uuid,
  p_content_ok boolean default null,
  p_staff_ok boolean default null,
  p_margin_ok boolean default null
)
returns void
language plpgsql
security definer
set search_path = core, catalogue, pg_temp
as $$
begin
  if not core.has_any_role(array['ProgrammeLead', 'CurriculumQualityLead', 'FinanceOfficer', 'Registrar', 'SuperAdmin']::core.role_type[]) then
    raise exception 'Only the checking roles record a run check' using errcode = '42501';
  end if;

  perform catalogue.set_run_signals(p_run, null, null, p_content_ok, p_staff_ok, p_margin_ok);

  update catalogue.run_list_items i
     set content_ok = coalesce(p_content_ok, i.content_ok),
         staff_ok = coalesce(p_staff_ok, i.staff_ok),
         margin_ok = coalesce(p_margin_ok, i.margin_ok),
         committed_count = catalogue.committed_count(p_run),
         updated_at = now()
   where i.level_run_id = p_run;

  update catalogue.level_runs r
     set run_status = case
           when (select content_ok and staff_ok from catalogue.run_signals where level_run_id = p_run)
             then 'content_confirmed'::catalogue.run_status
           else r.run_status
         end
   where r.id = p_run
     and r.run_status in ('counted');
end;
$$;

create or replace function catalogue.approve_run_list(p_list uuid, p_notes text default null)
returns integer
language plpgsql
security definer
set search_path = core, catalogue, pg_temp
as $$
declare
  v_approved integer := 0;
  v_intake uuid;
begin
  if not core.has_role('AcademicDirector') and not core.has_role('SuperAdmin') then
    raise exception 'Only the Academic Director approves the run list (D95)' using errcode = '42501';
  end if;

  select intake_id into v_intake from catalogue.run_lists where id = p_list;
  if v_intake is null then
    raise exception 'Unknown run list %', p_list using errcode = '23503';
  end if;

  update catalogue.run_lists
     set status = 'approved', approved_by = core.current_actor(), approved_at = now(), notes = p_notes,
         updated_at = now()
   where id = p_list;

  update catalogue.run_list_items
     set decision = 'approve', decided_by = core.current_actor(), updated_at = now()
   where run_list_id = p_list
     and decision = 'pending'
     and content_ok and staff_ok and margin_ok;

  update catalogue.level_runs r
     set run_status = 'approved', updated_at = now()
    from catalogue.run_list_items i
   where i.level_run_id = r.id
     and i.run_list_id = p_list
     and i.decision = 'approve'
     and r.run_status in ('counted', 'content_confirmed', 'finance_cleared');

  select count(*) into v_approved
  from catalogue.run_list_items
  where run_list_id = p_list and decision = 'approve';

  perform core.emit_event('runlist.approved', 1, 'run_list', p_list,
                          jsonb_build_object('intake', v_intake, 'approved_runs', v_approved));
  perform audit.log('runlist.approved', 'run_list', p_list::text, null,
                    jsonb_build_object('runs', v_approved, 'notes', p_notes));
  return v_approved;
end;
$$;

create or replace function catalogue.remove_run_from_list(p_item uuid, p_reason text)
returns void
language plpgsql
security definer
set search_path = core, catalogue, pg_temp
as $$
declare
  v_item catalogue.run_list_items;
begin
  if not core.has_role('AcademicDirector') and not core.has_role('SuperAdmin') then
    raise exception 'Only the Academic Director removes a run from the list' using errcode = '42501';
  end if;

  if p_reason is null or length(trim(p_reason)) = 0 then
    raise exception 'A removal needs a recorded reason (D95)' using errcode = '23514';
  end if;

  select * into v_item from catalogue.run_list_items where id = p_item;
  if v_item.id is null then
    raise exception 'Unknown run list item %', p_item using errcode = '23503';
  end if;

  if catalogue.run_carries_admitted(v_item.level_run_id) then
    raise exception 'A run that carries admitted students is never removed for being small (D76)'
      using errcode = '23514';
  end if;

  update catalogue.run_list_items
     set decision = 'remove', decided_by = core.current_actor(), reason = p_reason, updated_at = now()
   where id = p_item;

  update catalogue.level_runs set run_status = 'postponed', updated_at = now()
   where id = v_item.level_run_id and run_status <> 'activated';

  perform audit.log('runlist.run_removed', 'level_run', v_item.level_run_id::text, null,
                    jsonb_build_object('reason', p_reason));
end;
$$;

-- The consolidation round of D94: smallest first, ranked receiving families, never a silent move.
create or replace function catalogue.start_consolidation_round(p_intake uuid)
returns uuid
language plpgsql
security definer
set search_path = core, catalogue, pg_temp
as $$
declare
  v_min integer := coalesce(core.get_setting_int('catalogue.new_beginner_minimum'), 10);
  v_cap integer := coalesce(core.get_setting_int('catalogue.run_cap'), 30);
  v_lead integer := coalesce(core.get_setting_int('catalogue.consolidation_lead_days'), 21);
  v_response integer := coalesce(core.get_setting_int('catalogue.move_response_days'), 5);
  v_decided date;
  v_version integer;
  v_round uuid;
  v_run record;
  v_recv record;
  v_offers integer;
  v_log jsonb := '[]'::jsonb;
begin
  if not core.has_role('Registrar') and not core.has_role('SuperAdmin') then
    raise exception 'Only the Registrar runs the consolidation round (D94)' using errcode = '42501';
  end if;

  select min(r.starts_on) into v_decided
  from catalogue.level_runs r
  join catalogue.cohorts c on c.id = r.cohort_id
  where c.intake_id = p_intake;

  if v_decided is null then
    raise exception 'Intake % has no level run to consolidate', p_intake using errcode = '23514';
  end if;

  v_decided := v_decided - v_lead;
  v_version := catalogue.map_version();

  insert into catalogue.consolidation_rounds (intake_id, decided_on, map_version, created_by)
  values (p_intake, v_decided, v_version, core.current_actor())
  returning id into v_round;

  for v_run in
    select r.id,
           c.programme_id,
           catalogue.family_of_programme(c.programme_id) as family,
           catalogue.committed_count(r.id) as committed
    from catalogue.level_runs r
    join catalogue.cohorts c on c.id = r.cohort_id
    where c.intake_id = p_intake
      and r.level = 'beginner'
      and r.kind = 'new'
      and r.run_status not in ('activated', 'started', 'completed')
    order by catalogue.committed_count(r.id) asc, r.starts_on
  loop
    if v_run.committed >= v_min then
      update catalogue.run_list_items
         set decision = 'approve', committed_count = v_run.committed, updated_at = now()
       where level_run_id = v_run.id and decision = 'pending';
      v_log := v_log || jsonb_build_object('run', v_run.id, 'family', v_run.family,
                                           'committed', v_run.committed, 'outcome', 'counted');
      continue;
    end if;

    v_recv := null;
    select r.id,
           r.starts_on,
           f.code as code,
           f.id as family,
           coalesce(m.relationship_note,
                    'Shared courses and software; the fields are close enough to continue in this family.') as note,
           catalogue.committed_count(r.id) as committed
      into v_recv
    from catalogue.nearest_family_map m
    join catalogue.programme_families f on f.id = m.receiving_family_id
    join catalogue.programmes p on p.family_id = f.id
    join catalogue.cohorts c on c.programme_id = p.id and c.intake_id = p_intake
    join catalogue.level_runs r on r.cohort_id = c.id and r.level = 'beginner'
    where m.source_family_id = v_run.family
      and m.version = v_version
      and (not m.cross_domain or m.confirmed_by_both_leads)
      and r.id <> v_run.id
      and catalogue.committed_count(r.id) + v_run.committed between v_min and v_cap
      and r.run_status not in ('consolidated', 'postponed')
    order by m.rank, catalogue.committed_count(r.id) desc
    limit 1;

    if v_recv.id is null then
      update catalogue.level_runs set run_status = 'postponed', updated_at = now() where id = v_run.id;
      update catalogue.run_list_items
         set reason = 'No receiving family qualified; the Academic Director chooses light mode or postponement',
             updated_at = now()
       where level_run_id = v_run.id;
      v_log := v_log || jsonb_build_object('run', v_run.id, 'family', v_run.family,
                                           'committed', v_run.committed, 'outcome', 'no_receiving_family');
      continue;
    end if;

    update catalogue.level_runs set run_status = 'consolidated', updated_at = now() where id = v_run.id;
    update catalogue.run_list_items
       set decision = 'remove', reason = 'Consolidated into ' || v_recv.code, updated_at = now()
     where level_run_id = v_run.id;

    insert into catalogue.move_offers (
      student_id, source_run_id, receiving_run_id, reason, relationship_note, due_on
    )
    select s.student_id,
           v_run.id,
           v_recv.id,
           'Too few students committed to this family''s Beginner run (D94)',
           v_recv.note,
           current_date + v_response
    from catalogue.seats s
    where s.level_run_id = v_run.id and s.status = 'seated'
    on conflict (student_id, source_run_id) do nothing;

    get diagnostics v_offers = row_count;

    perform core.emit_event('consolidation.decided', 1, 'level_run', v_run.id,
                            jsonb_build_object('receiving_run', v_recv.id, 'receiving_family', v_recv.family,
                                               'committed', v_run.committed, 'offers', v_offers));

    v_log := v_log || jsonb_build_object('run', v_run.id, 'family', v_run.family,
                                         'committed', v_run.committed, 'outcome', 'consolidated',
                                         'receiving_run', v_recv.id, 'offers', v_offers);
  end loop;

  update catalogue.consolidation_rounds
     set log = jsonb_build_object('decided_on', v_decided, 'map_version', v_version,
                                  'minimum', v_min, 'cap', v_cap, 'runs', v_log)
   where id = v_round;

  perform audit.log('consolidation.round', 'intake', p_intake::text, null,
                    jsonb_build_object('round', v_round, 'runs', jsonb_array_length(v_log)));
  return v_round;
end;
$$;

create or replace function catalogue.answer_move_offer(
  p_offer uuid,
  p_answer catalogue.move_answer,
  p_note text default null
)
returns void
language plpgsql
security definer
set search_path = core, catalogue, pg_temp
as $$
declare
  v_offer catalogue.move_offers;
  v_is_student boolean;
begin
  select * into v_offer from catalogue.move_offers where id = p_offer;
  if v_offer.id is null then
    raise exception 'Unknown move offer %', p_offer using errcode = '23503';
  end if;

  v_is_student := v_offer.student_id = core.current_actor();

  if not v_is_student and not core.has_any_role(
       array['Registrar', 'AdmissionOfficer', 'SuperAdmin']::core.role_type[]) then
    raise exception 'Only the student or the Registrar answers a move offer' using errcode = '42501';
  end if;

  if p_answer = 'pending' then
    raise exception 'An answer must be accept, defer or refund' using errcode = '23514';
  end if;

  update catalogue.move_offers
     set answer = p_answer, answered_at = now()
   where id = p_offer;

  perform core.emit_event('student.move_answered', 1, 'move_offer', p_offer,
                          jsonb_build_object('student', v_offer.student_id, 'answer', p_answer,
                                             'source_run', v_offer.source_run_id,
                                             'receiving_run', v_offer.receiving_run_id, 'note', p_note));
  perform audit.log('move.answered', 'move_offer', p_offer::text,
                    jsonb_build_object('answer', v_offer.answer),
                    jsonb_build_object('answer', p_answer));
end;
$$;

-- Silence is a deferral with the fee held; it never moves anyone (D94).
create or replace function catalogue.resolve_move_offers(p_round uuid)
returns integer
language plpgsql
security definer
set search_path = core, catalogue, pg_temp
as $$
declare
  v_count integer := 0;
  v_offer record;
begin
  for v_offer in
    select o.id, o.student_id, o.source_run_id, o.receiving_run_id
    from catalogue.move_offers o
    join catalogue.level_runs r on r.id = o.source_run_id
    join catalogue.cohorts c on c.id = r.cohort_id
    join catalogue.consolidation_rounds cr on cr.intake_id = c.intake_id
    where cr.id = p_round
      and o.answer = 'pending'
      and o.due_on < current_date
  loop
    update catalogue.move_offers
       set answer = 'defer', answered_at = now()
     where id = v_offer.id;
    perform core.emit_event('student.move_answered', 1, 'move_offer', v_offer.id,
                            jsonb_build_object('student', v_offer.student_id, 'answer', 'defer',
                                               'source_run', v_offer.source_run_id,
                                               'receiving_run', v_offer.receiving_run_id,
                                               'note', 'No answer within the window; deferred with the fee held'));
    v_count := v_count + 1;
  end loop;

  if v_count > 0 then
    perform audit.log('move.offers_deferred', 'consolidation_round', p_round::text, null,
                      jsonb_build_object('deferred', v_count));
  end if;

  return v_count;
end;
$$;

-- The public status chip per family-intake: Open, Consolidated, Started or Postponed (§6.5).
create or replace function catalogue.family_status_for_intake(p_family uuid, p_intake uuid)
returns text
language plpgsql
stable
security definer
set search_path = catalogue, pg_temp
as $$
declare
  v_status catalogue.run_status;
begin
  select r.run_status into v_status
  from catalogue.level_runs r
  join catalogue.cohorts c on c.id = r.cohort_id
  join catalogue.programmes p on p.id = c.programme_id
  where p.family_id = p_family
    and c.intake_id = p_intake
  order by r.starts_on
  limit 1;

  return case
    when v_status is null then 'Open'
    when v_status = 'consolidated' then 'Consolidated'
    when v_status = 'postponed' then 'Postponed'
    when v_status in ('activated', 'started', 'completed') then 'Started'
    else 'Open'
  end;
end;
$$;
