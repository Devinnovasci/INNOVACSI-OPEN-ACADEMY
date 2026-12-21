-- E8: the integrity workflow. A flag opens a case; a panel decides; the Academic Director alone expels (D62, D79, CF5).

create sequence if not exists assessment.case_seq;

create table if not exists assessment.cases (
  id uuid primary key default gen_random_uuid(),
  case_ref text not null unique,
  type assessment.case_type not null,
  student_id uuid not null references core.profiles(user_id) on delete cascade,
  level_run_id uuid references catalogue.level_runs(id) on delete set null,
  opened_by uuid not null references core.profiles(user_id),
  opened_at timestamptz not null default now(),
  status assessment.case_status not null default 'open',
  panel_id uuid references core.panels(id),
  academic_opinion_by uuid references core.profiles(user_id),
  academic_opinion text,
  decided_at timestamptz,
  outcome text,
  sanction text,
  expulsion boolean not null default false
);

comment on table assessment.cases is
  'CF5, D79: a flagged violation only opens a case. The Examination Officer compiles the evidence, a Programme Lead gives an academic opinion, the panel decides, the Academic Director alone expels.';

create table if not exists assessment.evidence_files (
  id uuid primary key default gen_random_uuid(),
  case_id uuid not null references assessment.cases(id) on delete cascade,
  kind text not null,
  ref text not null,
  hash text,
  added_by uuid not null references core.profiles(user_id),
  added_at timestamptz not null default now()
);

create table if not exists assessment.oral_checks (
  id uuid primary key default gen_random_uuid(),
  case_id uuid not null references assessment.cases(id) on delete cascade,
  held_at timestamptz not null default now(),
  minutes integer not null default 10,
  notes text not null,
  held_by uuid not null references core.profiles(user_id)
);

comment on table assessment.oral_checks is
  'CF5: an oral check of about 10 minutes (data) is evidence, never a sanction on its own.';

create or replace function assessment.open_case(
  p_type assessment.case_type,
  p_student uuid,
  p_detail text,
  p_run uuid default null
)
returns uuid
language plpgsql
security definer
set search_path = core, assessment, audit, pg_temp
as $$
declare
  v_id uuid;
  v_ref text;
begin
  if not core.has_any_role(array['ExaminationOfficer', 'ProgrammeLead', 'CurriculumQualityLead',
                                 'AcademicDirector', 'SuperAdmin']::core.role_type[]) then
    raise exception 'The Examination Officer opens a case from a flag (D62)' using errcode = '42501';
  end if;

  v_ref := 'CASE-' || to_char(now(), 'YYYY') || '-' || lpad((nextval('assessment.case_seq'))::text, 4, '0');

  insert into assessment.cases (case_ref, type, student_id, level_run_id, opened_by)
  values (v_ref, p_type, p_student, p_run, core.current_actor())
  returning id into v_id;

  insert into assessment.evidence_files (case_id, kind, ref, added_by)
  values (v_id, 'flag', p_detail, core.current_actor());

  perform audit.log('case.opened', 'case', v_id::text, null,
                    jsonb_build_object('type', p_type, 'student', p_student, 'ref', v_ref));
  return v_id;
end;
$$;

create or replace function assessment.add_evidence(
  p_case uuid,
  p_kind text,
  p_ref text,
  p_hash text default null
)
returns uuid
language plpgsql
security definer
set search_path = core, assessment, audit, pg_temp
as $$
declare
  v_id uuid;
begin
  if not core.has_any_role(array['ExaminationOfficer', 'SuperAdmin']::core.role_type[]) then
    raise exception 'The Examination Officer compiles the evidence file (D79)' using errcode = '42501';
  end if;

  insert into assessment.evidence_files (case_id, kind, ref, hash, added_by)
  values (p_case, p_kind, p_ref, p_hash, core.current_actor())
  returning id into v_id;

  update assessment.cases set status = 'evidence' where id = p_case and status = 'open';

  perform audit.log('case.evidence', 'case', p_case::text, null,
                    jsonb_build_object('kind', p_kind, 'ref', p_ref));
  return v_id;
end;
$$;

-- A Programme Lead who did not moderate the work gives an academic opinion on the evidence only.
create or replace function assessment.academic_opinion(p_case uuid, p_opinion text)
returns void
language plpgsql
security definer
set search_path = core, assessment, audit, pg_temp
as $$
declare
  v assessment.cases;
begin
  if not assessment.is_programme_lead() then
    raise exception 'A Programme Lead gives the academic opinion (D79)' using errcode = '42501';
  end if;

  select * into v from assessment.cases where id = p_case for update;
  if v.id is null then
    raise exception 'Unknown case %', p_case using errcode = '23503';
  end if;

  if v.level_run_id is not null and exists (
    select 1 from assessment.moderation_queue q
     where q.level_run_id = v.level_run_id and q.moderator_id = core.current_actor()) then
    raise exception 'The Programme Lead who moderated the work gives no academic opinion (D79)' using errcode = '42501';
  end if;

  update assessment.cases
     set academic_opinion_by = core.current_actor(), academic_opinion = p_opinion, status = 'opinion'
   where id = p_case;

  perform audit.log('case.opinion', 'case', p_case::text, null, jsonb_build_object('opinion', p_opinion));
end;
$$;

create or replace function assessment.hold_oral_check(
  p_case uuid,
  p_minutes integer,
  p_notes text,
  p_held_at timestamptz default now()
)
returns uuid
language plpgsql
security definer
set search_path = core, assessment, audit, pg_temp
as $$
declare
  v_id uuid;
begin
  if not core.has_any_role(array['ExaminationOfficer', 'Instructor', 'ProgrammeLead', 'SuperAdmin']::core.role_type[]) then
    raise exception 'An oral check is held by the Examination Officer or the Instructor (CF5)' using errcode = '42501';
  end if;

  insert into assessment.oral_checks (case_id, held_at, minutes, notes, held_by)
  values (p_case, p_held_at, p_minutes, p_notes, core.current_actor())
  returning id into v_id;

  perform audit.log('case.oral_check', 'case', p_case::text, null,
                    jsonb_build_object('minutes', p_minutes, 'notes', p_notes));
  return v_id;
end;
$$;

create or replace function assessment.convene_panel(p_case uuid, p_members uuid[])
returns uuid
language plpgsql
security definer
set search_path = core, assessment, learning, audit, pg_temp
as $$
declare
  v assessment.cases;
  v_chair uuid;
  v_panel uuid;
  v_instructor uuid;
begin
  if not core.has_any_role(array['AcademicDirector', 'SuperAdmin']::core.role_type[]) then
    raise exception 'Only the Academic Director convenes the Malpractice and Conduct Panel (D79)' using errcode = '42501';
  end if;

  select * into v from assessment.cases where id = p_case for update;
  if v.id is null then
    raise exception 'Unknown case %', p_case using errcode = '23503';
  end if;
  if v.status not in ('evidence', 'opinion') then
    raise exception 'A panel convenes after the evidence file is compiled; this case is %', v.status using errcode = '23514';
  end if;

  -- Anyone who taught, marked or moderated the work is recused from the panel (D79, D106).
  if v.level_run_id is not null then
    for v_instructor in
      select person from (
        select instructor_id as person from learning.deliveries where level_run_id = v.level_run_id
        union
        select marker_id from assessment.marks
         where level_run_id = v.level_run_id and marker_id is not null
        union
        select moderator_id from assessment.moderation_queue
         where level_run_id = v.level_run_id and moderator_id is not null
      ) people
    loop
      perform core.declare_recusal(v.case_ref, 'taught', v_instructor);
    end loop;
  end if;

  v_chair := core.current_actor();
  v_panel := core.create_panel('malpractice_conduct', v.case_ref, v_chair, p_members);

  update assessment.cases set panel_id = v_panel where id = p_case;

  perform audit.log('case.panel', 'case', p_case::text, null, jsonb_build_object('panel', v_panel));
  return v_panel;
end;
$$;

comment on function assessment.convene_panel(uuid, uuid[]) is
  'D79: the chair is the Academic Director, a panel is the chair plus two members, and a recused person cannot sit.';

create or replace function assessment.decide_case(
  p_case uuid,
  p_outcome text,
  p_sanction text default null,
  p_expulsion boolean default false
)
returns void
language plpgsql
security definer
set search_path = core, assessment, learning, audit, pg_temp
as $$
declare
  v assessment.cases;
  v_instructor uuid;
begin
  if not core.has_any_role(array['AcademicDirector', 'SuperAdmin']::core.role_type[]) then
    raise exception 'The panel decides a case, chaired by the Academic Director (D79)' using errcode = '42501';
  end if;

  select * into v from assessment.cases where id = p_case for update;
  if v.id is null then
    raise exception 'Unknown case %', p_case using errcode = '23503';
  end if;
  if v.panel_id is null then
    raise exception 'A case is decided by its panel (D79)' using errcode = '23514';
  end if;

  -- Expulsion is the Academic Director's personal decision, never a delegate's (D79).
  if p_expulsion and not core.has_role('AcademicDirector') then
    raise exception 'Expulsion is the Academic Director''s personal decision (D79)' using errcode = '42501';
  end if;

  perform core.decide_panel(v.panel_id, p_outcome, p_sanction);

  update assessment.cases
     set status = 'decided', decided_at = now(), outcome = p_outcome,
         sanction = p_sanction, expulsion = p_expulsion
   where id = p_case;

  -- CF12: an upheld complaint about an instructor reaches the pool through D.
  if v.type = 'conduct' and v.level_run_id is not null then
    for v_instructor in
      select distinct instructor_id from learning.deliveries where level_run_id = v.level_run_id
    loop
      perform learning.record_conduct_outcome(v_instructor, true, 'Upheld case ' || v.case_ref);
    end loop;
  end if;

  perform audit.log('case.decided', 'case', p_case::text, jsonb_build_object('status', v.status),
                    jsonb_build_object('outcome', p_outcome, 'sanction', p_sanction, 'expulsion', p_expulsion));
end;
$$;

comment on function assessment.decide_case(uuid, text, text, boolean) is
  'D79: every decision is logged; expulsion is the Academic Director''s personal decision.';
