-- E7: the accommodations register, human-proctored sittings and the Invigilator roster (D57, CF24).

create table if not exists assessment.accommodations (
  id uuid primary key default gen_random_uuid(),
  student_id uuid not null references core.profiles(user_id) on delete cascade,
  kind assessment.accommodation_kind not null,
  requested_at timestamptz not null default now(),
  status assessment.accommodation_status not null default 'requested',
  decision text,
  decided_by uuid references core.profiles(user_id),
  decided_at timestamptz,
  review_on date,
  notes_ref text,
  constraint accommodation_decided_has_decision check (status <> 'granted' or decision is not null)
);

comment on table assessment.accommodations is
  'CF24: read only by the Examination Officer, the panels and, inside an open rights case, the DPO. Nothing here appears on a transcript.';

create table if not exists assessment.sittings (
  id uuid primary key default gen_random_uuid(),
  assessment_id uuid not null references assessment.assessments(id) on delete cascade,
  type assessment.sitting_type not null default 'human_proctored',
  slot_start timestamptz not null,
  room_ref text not null,
  invigilator_id uuid references core.profiles(user_id),
  capacity integer not null default 8 check (capacity > 0),
  status text not null default 'scheduled'
);

comment on table assessment.sittings is
  'CF24: a human-proctored slot needs an Invigilator before it starts; rooms hold up to 8 students (data).';

create table if not exists assessment.sitting_roster (
  id uuid primary key default gen_random_uuid(),
  sitting_id uuid not null references assessment.sittings(id) on delete cascade,
  student_id uuid not null references core.profiles(user_id) on delete cascade,
  unique (sitting_id, student_id)
);

create table if not exists assessment.sitting_events (
  id uuid primary key default gen_random_uuid(),
  sitting_id uuid not null references assessment.sittings(id) on delete cascade,
  student_id uuid references core.profiles(user_id) on delete set null,
  kind text not null,
  note text,
  at timestamptz not null default now()
);

comment on table assessment.sitting_events is
  'The Invigilator logs the room: identity check, camera on, screen shared, an incident. It cannot decide a case.';

create or replace function assessment.request_accommodation(
  p_student uuid,
  p_kind assessment.accommodation_kind,
  p_notes_ref text default null
)
returns uuid
language plpgsql
security definer
set search_path = core, assessment, audit, pg_temp
as $$
declare
  v_id uuid;
begin
  if core.current_actor() <> p_student
     and not core.has_any_role(array['Support', 'ExaminationOfficer', 'SuperAdmin']::core.role_type[]) then
    raise exception 'Support takes the request and helps the student file it (CF24)' using errcode = '42501';
  end if;

  insert into assessment.accommodations (student_id, kind, notes_ref)
  values (p_student, p_kind, p_notes_ref)
  returning id into v_id;

  perform audit.log('accommodation.requested', 'accommodation', v_id::text, null,
                    jsonb_build_object('student', p_student, 'kind', p_kind));
  return v_id;
end;
$$;

create or replace function assessment.decide_accommodation(
  p_accommodation uuid,
  p_granted boolean,
  p_decision text,
  p_review_on date default null
)
returns void
language plpgsql
security definer
set search_path = core, assessment, audit, pg_temp
as $$
declare
  v assessment.accommodations;
begin
  if not core.has_any_role(array['ExaminationOfficer', 'SuperAdmin']::core.role_type[]) then
    raise exception 'The Examination Officer decides an accommodation within 3 working days (CF24)' using errcode = '42501';
  end if;

  select * into v from assessment.accommodations where id = p_accommodation for update;
  if v.id is null then
    raise exception 'Unknown accommodation %', p_accommodation using errcode = '23503';
  end if;
  if v.status <> 'requested' then
    raise exception 'This request is already %', v.status using errcode = '23514';
  end if;

  update assessment.accommodations
     set status = case when p_granted then 'granted' else 'refused' end::assessment.accommodation_status,
         decision = p_decision,
         decided_by = core.current_actor(),
         decided_at = now(),
         review_on = p_review_on
   where id = p_accommodation;

  perform audit.log('accommodation.decided', 'accommodation', p_accommodation::text,
                    jsonb_build_object('status', v.status),
                    jsonb_build_object('granted', p_granted, 'decision', p_decision));
end;
$$;

create or replace function assessment.schedule_sitting(
  p_assessment uuid,
  p_slot_start timestamptz,
  p_room_ref text,
  p_invigilator uuid default null,
  p_capacity integer default null
)
returns uuid
language plpgsql
security definer
set search_path = core, assessment, audit, pg_temp
as $$
declare
  v_id uuid;
  v_capacity integer := coalesce(p_capacity, core.get_setting_int('assessment.room_capacity'));
begin
  if not core.has_any_role(array['ExaminationOfficer', 'SuperAdmin']::core.role_type[]) then
    raise exception 'The Examination Officer schedules the human-proctored slots (CF24)' using errcode = '42501';
  end if;

  if p_invigilator is not null and not core.has_role('Invigilator', null, null, p_invigilator) then
    raise exception 'A sitting is invigilated by a holder of the Invigilator role (CF24, D100)' using errcode = '42501';
  end if;

  insert into assessment.sittings (assessment_id, type, slot_start, room_ref, invigilator_id, capacity)
  values (p_assessment, 'human_proctored', p_slot_start, p_room_ref, p_invigilator, v_capacity)
  returning id into v_id;

  perform audit.log('sitting.scheduled', 'sitting', v_id::text, null,
                    jsonb_build_object('assessment', p_assessment, 'room', p_room_ref,
                                       'invigilator', p_invigilator, 'capacity', v_capacity));
  return v_id;
end;
$$;

create or replace function assessment.roster_student(p_sitting uuid, p_student uuid)
returns void
language plpgsql
security definer
set search_path = core, assessment, audit, pg_temp
as $$
declare
  v assessment.sittings;
  v_count integer;
begin
  if not core.has_any_role(array['ExaminationOfficer', 'SuperAdmin']::core.role_type[]) then
    raise exception 'The Examination Officer rosters a sitting (CF24)' using errcode = '42501';
  end if;

  select * into v from assessment.sittings where id = p_sitting for update;
  if v.id is null then
    raise exception 'Unknown sitting %', p_sitting using errcode = '23503';
  end if;

  select count(*) into v_count from assessment.sitting_roster where sitting_id = p_sitting;
  if v_count >= v.capacity then
    raise exception 'A room holds up to % students (CF24, data)', v.capacity using errcode = '23514';
  end if;

  insert into assessment.sitting_roster (sitting_id, student_id)
  values (p_sitting, p_student)
  on conflict (sitting_id, student_id) do nothing;

  perform audit.log('sitting.rostered', 'sitting', p_sitting::text, null, jsonb_build_object('student', p_student));
end;
$$;

-- A human-proctored sitting cannot start without an Invigilator (CF24).
create or replace function assessment.start_sitting(p_sitting uuid)
returns void
language plpgsql
security definer
set search_path = core, assessment, audit, pg_temp
as $$
declare
  v assessment.sittings;
begin
  select * into v from assessment.sittings where id = p_sitting for update;
  if v.id is null then
    raise exception 'Unknown sitting %', p_sitting using errcode = '23503';
  end if;
  if v.invigilator_id is null then
    raise exception 'A human-proctored sitting cannot start without an Invigilator (CF24)' using errcode = '23514';
  end if;
  if v.invigilator_id <> core.current_actor() and not assessment.is_exam_staff() then
    raise exception 'Only the Invigilator of this sitting or the Examination Officer starts it (CF24)' using errcode = '42501';
  end if;

  update assessment.sittings set status = 'live' where id = p_sitting;

  perform audit.log('sitting.started', 'sitting', p_sitting::text,
                    jsonb_build_object('status', v.status), jsonb_build_object('status', 'live'));
end;
$$;

-- The Invigilator sees only its own sitting, and raises incidents rather than deciding them.
create or replace function assessment.record_sitting_event(
  p_sitting uuid,
  p_student uuid,
  p_kind text,
  p_note text default null
)
returns uuid
language plpgsql
security definer
set search_path = core, assessment, audit, pg_temp
as $$
declare
  v assessment.sittings;
  v_id uuid;
begin
  select * into v from assessment.sittings where id = p_sitting;
  if v.id is null then
    raise exception 'Unknown sitting %', p_sitting using errcode = '23503';
  end if;
  if v.invigilator_id <> core.current_actor() and not assessment.is_exam_staff() then
    raise exception 'Only the Invigilator of this sitting logs an event (CF24)' using errcode = '42501';
  end if;
  if not exists (select 1 from assessment.sitting_roster where sitting_id = p_sitting and student_id = p_student) then
    raise exception 'That student is not on this sitting''s roster (CF24)' using errcode = '23514';
  end if;

  insert into assessment.sitting_events (sitting_id, student_id, kind, note)
  values (p_sitting, p_student, p_kind, p_note)
  returning id into v_id;

  if p_kind = 'incident' then
    perform core.create_task('Incident raised in a human-proctored sitting', 'ExaminationOfficer',
      'Sitting ' || p_sitting || ': ' || coalesce(p_note, 'no note'), now(), 'sitting');
  end if;

  perform audit.log('sitting.event', 'sitting', p_sitting::text, null,
                    jsonb_build_object('student', p_student, 'kind', p_kind));
  return v_id;
end;
$$;

comment on function assessment.record_sitting_event(uuid, uuid, text, text) is
  'CF24: the room is not recorded unless the Invigilator raises an incident, and the Invigilator never decides a case.';
