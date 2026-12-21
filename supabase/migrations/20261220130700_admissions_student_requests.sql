-- C: change of family, leave, return, readmission, appeals and proof of enrolment (CF2, D29, CF16).
-- The student's level record lives in B, so C asks B to void an attempt or to record advanced standing.

create or replace function catalogue.void_attempt(p_progress uuid)
returns boolean
language plpgsql
security definer
set search_path = catalogue, core, pg_temp
as $$
declare
  v_progress catalogue.student_level_progress;
begin
  select * into v_progress from catalogue.student_level_progress where id = p_progress;
  if v_progress.id is null then
    return false;
  end if;

  if v_progress.result <> 'in_progress' then
    raise exception 'Only an attempt still in progress can be voided' using errcode = '23514';
  end if;

  -- A voided attempt is not an attempt and not a failure (CF2), so the row goes and C keeps the leave record.
  delete from catalogue.student_level_progress where id = p_progress;

  perform audit.log('progress.attempt_voided', 'student_level_progress', p_progress::text, null,
                    jsonb_build_object('student', v_progress.student_id, 'run', v_progress.level_run_id));
  return true;
end;
$$;

comment on function catalogue.void_attempt(uuid) is
  'CF2: leave before week 8 voids the attempt without counting it as an attempt or a failure. Added by group C.';

create or replace function catalogue.record_advanced_standing(
  p_student uuid,
  p_programme uuid,
  p_level catalogue.level_code,
  p_note text default null
)
returns uuid
language plpgsql
security definer
set search_path = catalogue, core, pg_temp
as $$
declare
  v_id uuid;
begin
  insert into catalogue.student_level_progress (
    student_id, programme_id, level, attempt_number, result, status, access, entry_route
  )
  values (p_student, p_programme, p_level, 1, 'exempt', 'completed', 'restricted', 'standard')
  on conflict (student_id, programme_id, level, attempt_number) do update
    set result = 'exempt', status = 'completed'
  returning id into v_id;

  perform audit.log('progress.advanced_standing', 'student_level_progress', v_id::text, null,
                    jsonb_build_object('student', p_student, 'level', p_level, 'note', p_note));
  return v_id;
end;
$$;

comment on function catalogue.record_advanced_standing(uuid, uuid, catalogue.level_code, text) is
  'D46: a passed level credited on readmission is stored as exempt advanced standing. Added by group C.';

create or replace function admissions.request_family_change(
  p_student uuid,
  p_application uuid,
  p_to_programme uuid,
  p_kind admissions.change_kind,
  p_note text default null
)
returns uuid
language plpgsql
security definer
set search_path = admissions, catalogue, core, pg_temp
as $$
declare
  v_app admissions.applications;
  v_id uuid;
begin
  select * into v_app from admissions.applications where id = p_application;
  if v_app.id is null then
    raise exception 'Unknown application %', p_application using errcode = '23503';
  end if;

  if core.current_actor() is distinct from p_student
     and not admissions.staff_can_decide()
     and not core.has_role('Registrar') then
    raise exception 'Only the student, the Admission Officer or the Registrar asks for a change' using errcode = '42501';
  end if;

  if v_app.programme_id = p_to_programme then
    raise exception 'The student is already in that family' using errcode = '23514';
  end if;

  if p_kind = 'before_start' then
    if exists (
      select 1 from admissions.family_change_requests
      where student = p_student and kind = 'before_start' and status in ('approved', 'applied')
    ) then
      raise exception 'A student may change family once before the start, at no cost (CF2)' using errcode = '23514';
    end if;
  else
    if exists (
      select 1 from admissions.family_change_requests
      where student = p_student and kind = 'after_start' and status in ('approved', 'applied')
    ) then
      raise exception 'A change after the start is allowed once per programme (CF2)' using errcode = '23514';
    end if;
  end if;

  insert into admissions.family_change_requests (
    student, application_id, from_programme, to_programme, kind, note
  )
  values (p_student, p_application, v_app.programme_id, p_to_programme, p_kind, p_note)
  returning id into v_id;

  perform core.emit_event('family_change.requested', 1, 'family_change', v_id,
                          jsonb_build_object('student', p_student, 'kind', p_kind));
  return v_id;
end;
$$;

create or replace function admissions.confirm_equivalence(
  p_change uuid,
  p_note text
)
returns void
language plpgsql
security definer
set search_path = admissions, catalogue, core, pg_temp
as $$
declare
  v_change admissions.family_change_requests;
  v_family uuid;
begin
  select * into v_change from admissions.family_change_requests where id = p_change;
  if v_change.id is null then
    raise exception 'Unknown change request %', p_change using errcode = '23503';
  end if;

  if v_change.kind <> 'after_start' then
    raise exception 'Equivalence is only asked for a change after the start (CF2)' using errcode = '23514';
  end if;

  v_family := catalogue.family_org_unit(catalogue.family_of_programme(v_change.to_programme));

  if not core.has_role('ProgrammeLead', 'ProgrammeFamily', v_family)
     and not core.has_role('SuperAdmin') then
    raise exception 'The receiving Programme Lead confirms equivalence in writing (CF2)' using errcode = '42501';
  end if;

  update admissions.family_change_requests
     set receiving_pl_confirmation = core.current_actor(),
         equivalence_note = p_note,
         status = 'approved',
         decided_by = core.current_actor(),
         decided_at = now()
   where id = p_change;

  perform audit.log('family_change.equivalence', 'family_change', p_change::text, null,
                    jsonb_build_object('note', p_note));
end;
$$;

comment on function admissions.confirm_equivalence(uuid, text) is
  'CF2: a change after the start needs the receiving Programme Lead''s written confirmation that levels count.';

create or replace function admissions.decide_family_change(
  p_change uuid,
  p_approve boolean,
  p_note text default null
)
returns void
language plpgsql
security definer
set search_path = admissions, catalogue, core, pg_temp
as $$
declare
  v_change admissions.family_change_requests;
  v_app admissions.applications;
  v_run uuid;
  v_enrolment admissions.enrolments;
begin
  if not admissions.staff_can_decide() then
    raise exception 'Only the Admission Officer or the Registrar decides a change of family' using errcode = '42501';
  end if;

  select * into v_change from admissions.family_change_requests where id = p_change for update;
  if v_change.id is null then
    raise exception 'Unknown change request %', p_change using errcode = '23503';
  end if;

  if v_change.status not in ('requested', 'approved') then
    raise exception 'This request is already %', v_change.status using errcode = '23514';
  end if;

  if not p_approve then
    update admissions.family_change_requests
       set status = 'refused', decided_by = core.current_actor(), decided_at = now(), note = p_note
     where id = p_change;
    return;
  end if;

  if v_change.kind = 'after_start' and v_change.receiving_pl_confirmation is null then
    raise exception 'The receiving Programme Lead must confirm equivalence first (CF2)' using errcode = '23514';
  end if;

  select * into v_app from admissions.applications where id = v_change.application_id;

  select r.id into v_run
  from catalogue.level_runs r
  join catalogue.cohorts c on c.id = r.cohort_id
  where c.programme_id = v_change.to_programme
    and r.run_status not in ('consolidated', 'postponed', 'completed')
    and r.starts_on >= current_date
  order by r.starts_on
  limit 1;

  if v_run is null then
    raise exception 'The receiving family has no run to join; the student may apply again later (CF2)'
      using errcode = '23514';
  end if;

  update admissions.applications
     set programme_id = v_change.to_programme, level_run_id = v_run, entry_route = 'family_change', updated_at = now()
   where id = v_change.application_id;

  select * into v_enrolment from admissions.enrolments
  where application_id = v_change.application_id and superseded_by is null;

  if v_enrolment.id is not null then
    perform admissions.reissue_admission_number(v_enrolment.id, v_change.to_programme);
  end if;

  update admissions.family_change_requests
     set status = 'applied', decided_by = core.current_actor(), decided_at = now(), note = coalesce(p_note, note)
   where id = p_change;

  perform core.emit_event('family_change.applied', 1, 'family_change', p_change,
                          jsonb_build_object('student', v_change.student, 'run', v_run));
end;
$$;

create or replace function admissions.request_leave(
  p_student uuid,
  p_from_run uuid,
  p_reason text,
  p_evidence_ref text
)
returns uuid
language plpgsql
security definer
set search_path = admissions, catalogue, core, pg_temp
as $$
declare
  v_id uuid;
  v_max integer := coalesce(core.get_setting_int('admissions.leave_max_runs'), 2);
  v_taken integer;
begin
  if core.current_actor() is distinct from p_student
     and not core.has_role('Registrar')
     and not admissions.staff_can_decide() then
    raise exception 'Only the student, the Registrar or the Admission Officer asks for leave' using errcode = '42501';
  end if;

  if p_evidence_ref is null then
    raise exception 'Leave needs evidence of the medical or serious personal reason (CF2)' using errcode = '23514';
  end if;

  select count(*) into v_taken
  from admissions.leave_records
  where student = p_student and status in ('requested', 'approved');

  if v_taken >= v_max then
    raise exception 'Leave is limited to % consecutive runs per programme (CF2)', v_max using errcode = '23514';
  end if;

  insert into admissions.leave_records (student, from_run, reason, evidence_ref)
  values (p_student, p_from_run, p_reason, p_evidence_ref)
  returning id into v_id;

  perform core.emit_event('leave.requested', 1, 'leave', v_id, jsonb_build_object('student', p_student));
  return v_id;
end;
$$;

create or replace function admissions.decide_leave(
  p_leave uuid,
  p_approve boolean,
  p_note text default null
)
returns void
language plpgsql
security definer
set search_path = admissions, catalogue, core, pg_temp
as $$
declare
  v_leave admissions.leave_records;
  v_run catalogue.level_runs;
  v_week integer;
  v_void_week integer := coalesce(core.get_setting_int('admissions.leave_void_week'), 8);
  v_progress uuid;
begin
  if not core.has_role('Registrar') and not core.has_role('SuperAdmin') then
    raise exception 'The Registrar decides leave, with the Programme Lead (CF2)' using errcode = '42501';
  end if;

  select * into v_leave from admissions.leave_records where id = p_leave for update;
  if v_leave.id is null then
    raise exception 'Unknown leave record %', p_leave using errcode = '23503';
  end if;

  if v_leave.status <> 'requested' then
    raise exception 'This leave is already %', v_leave.status using errcode = '23514';
  end if;

  if not p_approve then
    update admissions.leave_records
       set status = 'refused', decided_by = core.current_actor(), decided_at = now(), note = p_note
     where id = p_leave;
    return;
  end if;

  select * into v_run from catalogue.level_runs where id = v_leave.from_run;
  v_week := greatest(((current_date - v_run.starts_on) / 7) + 1, 1);

  if v_week < v_void_week then
    select id into v_progress
    from catalogue.student_level_progress
    where student_id = v_leave.student
      and level_run_id = v_leave.from_run
      and result = 'in_progress'
    limit 1;

    if v_progress is not null then
      perform catalogue.void_attempt(v_progress);
      update admissions.leave_records set voided_attempt = true where id = p_leave;
    end if;
  end if;

  update admissions.leave_records
     set status = 'approved', decided_by = core.current_actor(), decided_at = now(), note = p_note
   where id = p_leave;

  perform core.emit_event('leave.approved', 1, 'leave', p_leave,
                          jsonb_build_object('week', v_week, 'voided', v_week < v_void_week));
end;
$$;

comment on function admissions.decide_leave(uuid, boolean, text) is
  'CF2: leave before week 8 voids the attempt; later leave goes through CF1 in group E.';

create or replace function admissions.return_from_leave(
  p_leave uuid,
  p_to_run uuid
)
returns uuid
language plpgsql
security definer
set search_path = admissions, catalogue, core, pg_temp
as $$
declare
  v_leave admissions.leave_records;
  v_progress uuid;
begin
  if not core.has_role('Registrar') and not core.has_role('SuperAdmin') then
    raise exception 'The Registrar records the return (CF2)' using errcode = '42501';
  end if;

  select * into v_leave from admissions.leave_records where id = p_leave for update;
  if v_leave.status <> 'approved' then
    raise exception 'Only an approved leave can be returned from (this one is %)', v_leave.status
      using errcode = '23514';
  end if;

  v_progress := catalogue.enrol_student(v_leave.student, p_to_run, null, 'standard');

  update admissions.leave_records
     set status = 'returned', to_run = p_to_run
   where id = p_leave;

  perform core.emit_event('leave.returned', 1, 'leave', p_leave,
                          jsonb_build_object('run', p_to_run, 'progress', v_progress));
  return v_progress;
end;
$$;

create or replace function admissions.apply_readmission(
  p_person text,
  p_programme uuid,
  p_prior_enrolment uuid default null,
  p_expelled_override boolean default false,
  p_note text default null
)
returns uuid
language plpgsql
security definer
set search_path = admissions, catalogue, core, pg_temp
as $$
declare
  v_user uuid;
  v_family uuid;
  v_months integer := coalesce(core.get_setting_int('admissions.readmission_credit_months'), 24);
  v_levels catalogue.level_code[] := '{}';
  v_level catalogue.level_code;
  v_decision admissions.readmission_decision;
  v_id uuid;
begin
  select user_id into v_user from admissions.persons where student_id = p_person;

  if exists (
    select 1 from core.panels pn
    join core.panel_members pm on pm.panel_id = pn.id
    where pm.user_id = v_user
      and pn.status = 'decided'
      and pn.outcome = 'expelled'
  ) then
    if not (p_expelled_override and core.has_role('AcademicDirector')) then
      raise exception 'An expelled person is not readmitted without the Appeals Panel and the Academic Director (CF2)'
        using errcode = '42501';
    end if;
  end if;

  v_family := catalogue.family_of_programme(p_programme);

  -- Levels passed within the window, in this family or one the map calls equivalent (CF2, D46).
  for v_level in
    select distinct p.level
    from catalogue.student_level_progress p
    join catalogue.programmes pr on pr.id = p.programme_id
    where p.student_id = v_user
      and p.result = 'passed'
      and p.updated_at >= now() - make_interval(months => v_months)
      and (
        pr.family_id = v_family
        or pr.family_id in (select receiving_family_id from catalogue.nearest_family_map where family_id = v_family)
      )
  loop
    v_levels := array_append(v_levels, v_level);
    perform catalogue.record_advanced_standing(v_user, p_programme, v_level, 'readmission credit');
  end loop;

  v_decision := case
    when coalesce(array_length(v_levels, 1), 0) > 0 then 'credited'
    else 'beginner'
  end::admissions.readmission_decision;

  insert into admissions.readmissions (
    person_id, prior_enrolment, programme_id, credited_levels, decision, decided_by, decided_at, note
  )
  values (p_person, p_prior_enrolment, p_programme, v_levels, v_decision, core.current_actor(), now(), p_note)
  returning id into v_id;

  perform core.emit_event('readmission.decided', 1, 'readmission', v_id,
                          jsonb_build_object('decision', v_decision, 'credited', v_levels));
  return v_id;
end;
$$;

comment on function admissions.apply_readmission(text, uuid, uuid, boolean, text) is
  'CF2: only levels passed in the last 24 months (data) are credited, and never for an expelled person without the panel.';

create or replace function admissions.open_appeal(
  p_application uuid,
  p_ground text
)
returns uuid
language plpgsql
security definer
set search_path = admissions, core, pg_temp
as $$
declare
  v_app admissions.applications;
  v_panel uuid;
  v_chair uuid;
  v_id uuid;
begin
  select * into v_app from admissions.applications where id = p_application;
  if v_app.id is null then
    raise exception 'Unknown application %', p_application using errcode = '23503';
  end if;

  if core.current_actor() is distinct from v_app.user_id and not admissions.staff_can_decide() then
    raise exception 'Only the applicant appeals' using errcode = '42501';
  end if;

  select user_id into v_chair
  from core.role_assignments
  where role_type = 'AcademicDirector' and status = 'active'
  limit 1;

  if v_chair is null then
    raise exception 'No Academic Director is in post to chair the Appeals Panel (D29)' using errcode = '23514';
  end if;

  insert into core.panels (panel_type, case_ref, chair, status, notes)
  values ('appeals', 'APPEAL-' || left(p_application::text, 8), v_chair, 'open', p_ground)
  returning id into v_panel;

  insert into admissions.appeals (application_id, panel_id, ground)
  values (p_application, v_panel, p_ground)
  returning id into v_id;

  perform core.emit_event('appeal.opened', 1, 'appeal', v_id, jsonb_build_object('panel', v_panel));
  perform audit.log('appeal.opened', 'appeal', v_id::text, null, jsonb_build_object('application', p_application));
  return v_id;
end;
$$;

comment on function admissions.open_appeal(uuid, text) is
  'D29, D79: an admission appeal goes to the Appeals Panel and every step is logged.';

create or replace function admissions.decide_appeal(
  p_appeal uuid,
  p_outcome text
)
returns void
language plpgsql
security definer
set search_path = admissions, core, pg_temp
as $$
declare
  v_appeal admissions.appeals;
begin
  if not core.has_role('AcademicDirector') and not core.has_role('SuperAdmin') then
    raise exception 'The Appeals Panel chair decides an appeal (D29)' using errcode = '42501';
  end if;

  select * into v_appeal from admissions.appeals where id = p_appeal;
  if v_appeal.id is null then
    raise exception 'Unknown appeal %', p_appeal using errcode = '23503';
  end if;

  update admissions.appeals set status = 'decided', decided_at = now() where id = p_appeal;
  update core.panels set status = 'decided', outcome = p_outcome, decided_at = now() where id = v_appeal.panel_id;

  perform audit.log('appeal.decided', 'appeal', p_appeal::text, null, jsonb_build_object('outcome', p_outcome));
end;
$$;

create or replace function admissions.request_proof(p_student uuid)
returns uuid
language plpgsql
security definer
set search_path = admissions, core, pg_temp
as $$
declare
  v_cap integer := coalesce(core.get_setting_int('admissions.proof_max_per_month'), 3);
  v_used integer;
  v_id uuid;
begin
  if core.current_actor() is distinct from p_student and not core.has_role('Registrar') then
    raise exception 'Only the student asks for proof of enrolment' using errcode = '42501';
  end if;

  select count(*) into v_used
  from admissions.proof_requests
  where student = p_student and requested_at >= date_trunc('month', now());

  if v_used >= v_cap then
    raise exception 'A student may request % proofs of enrolment a month (CF16)', v_cap using errcode = '23514';
  end if;

  insert into admissions.proof_requests (student, due_on)
  values (p_student, current_date + 2)
  returning id into v_id;

  perform core.emit_event('proof.requested', 1, 'proof_request', v_id, jsonb_build_object('student', p_student));
  return v_id;
end;
$$;

create or replace function admissions.issue_proof(p_request uuid, p_reference text)
returns void
language plpgsql
security definer
set search_path = admissions, core, pg_temp
as $$
begin
  if not core.has_role('Registrar') and not core.has_role('SuperAdmin') then
    raise exception 'The Registrar issues proof of enrolment (CF16)' using errcode = '42501';
  end if;

  -- CF16: an unpaid balance never blocks proof of enrolment, so there is deliberately no balance check here.
  update admissions.proof_requests
     set status = 'issued', issued_at = now(), reference = p_reference
   where id = p_request;

  perform audit.log('proof.issued', 'proof_request', p_request::text, null, jsonb_build_object('reference', p_reference));
end;
$$;

comment on function admissions.issue_proof(uuid, text) is
  'CF16: issued within 2 working days and never blocked by an unpaid balance.';
