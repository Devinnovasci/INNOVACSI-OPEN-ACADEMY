-- C: direct entry (April, Intermediate only) and the effects of a consolidation move on a student.

create or replace function admissions.sign_off_direct_entry(
  p_application uuid,
  p_decision admissions.signoff_decision,
  p_note text default null
)
returns void
language plpgsql
security definer
set search_path = admissions, catalogue, core, pg_temp
as $$
declare
  v_app admissions.applications;
  v_family uuid;
begin
  select * into v_app from admissions.applications where id = p_application;
  if v_app.id is null then
    raise exception 'Unknown application %', p_application using errcode = '23503';
  end if;

  if v_app.entry_route <> 'direct_entry' then
    raise exception 'Only a direct-entry application needs a sign-off (D10)' using errcode = '23514';
  end if;

  v_family := catalogue.family_org_unit(catalogue.family_of_programme(v_app.programme_id));

  if not core.has_role('ProgrammeLead', 'ProgrammeFamily', v_family)
     and not core.has_role('SuperAdmin') then
    raise exception 'The Programme Lead of the family signs off direct entry (D10)' using errcode = '42501';
  end if;

  insert into admissions.direct_entry_signoffs (application_id, programme_lead, decision, note)
  values (p_application, core.current_actor(), p_decision, p_note)
  on conflict (application_id) do update
    set programme_lead = excluded.programme_lead,
        decision = excluded.decision,
        note = excluded.note,
        at = now();

  perform audit.log('direct_entry.signed_off', 'application', p_application::text, null,
                    jsonb_build_object('decision', p_decision, 'family', v_family));
end;
$$;

comment on function admissions.sign_off_direct_entry(uuid, admissions.signoff_decision, text) is
  'D10: the Admission Officer decides, and never alone: the Programme Lead signs off in scope.';

-- B's opener is Registrar-only and calls create_intake, which only the Academic Director may run, so it can
-- never succeed for anyone but a Super Admin. The Director now plans the April intake and the Registrar opens
-- the run from it; C asks for the run only, and says so plainly when the plan is missing.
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
    raise exception 'The Academic Director must plan the April direct-entry intake first (D10)'
      using errcode = '23514';
  end if;

  insert into catalogue.cohorts (programme_id, intake_id, start_date, status, entry_level)
  values (v_programme, v_intake, p_starts_on, 'draft', 'intermediate')
  on conflict (programme_id, intake_id) do update set updated_at = now()
  returning id into v_cohort;

  v_run := catalogue.create_level_run(v_cohort, 'intermediate', p_starts_on, 'direct_entry');

  perform core.emit_event('direct_entry.opened', 1, 'level_run', v_run,
                          jsonb_build_object('family', p_family, 'intake', v_intake));
  perform audit.log('direct_entry.opened', 'level_run', v_run::text, null,
                    jsonb_build_object('starts_on', p_starts_on));
  return v_run;
end;
$$;

create or replace function admissions.open_direct_entry(
  p_family uuid,
  p_starts_on date
)
returns uuid
language plpgsql
security definer
set search_path = admissions, catalogue, core, pg_temp
as $$
declare
  v_run uuid;
begin
  -- B owns the run, so the Registrar opens it; C only asks on the Admission Officer's behalf (D10).
  if not core.has_role('Registrar') and not core.has_role('SuperAdmin') then
    raise exception 'Only the Registrar opens the April direct-entry run, once the Director has planned it (D10)'
      using errcode = '42501';
  end if;

  -- B owns the cohort and the run; C only asks for it when no January Beginner cohort exists (D10).
  v_run := catalogue.open_direct_entry_run(p_family, p_starts_on);

  perform core.emit_event('direct_entry.available', 1, 'level_run', v_run,
                          jsonb_build_object('family', p_family, 'starts_on', p_starts_on));
  return v_run;
end;
$$;

comment on function admissions.open_direct_entry(uuid, date) is
  'D10: a stand-alone April Intermediate run exists when no January Beginner cohort does.';

create or replace function admissions.apply_consolidation_move(p_offer uuid)
returns uuid
language plpgsql
security definer
set search_path = admissions, catalogue, core, pg_temp
as $$
declare
  v_offer catalogue.move_offers;
  v_source catalogue.level_runs;
  v_receiving catalogue.level_runs;
  v_source_programme uuid;
  v_receiving_programme uuid;
  v_app admissions.applications;
  v_enrolment admissions.enrolments;
  v_new_enrolment uuid;
begin
  select * into v_offer from catalogue.move_offers where id = p_offer;
  if v_offer.id is null then
    raise exception 'Unknown move offer %', p_offer using errcode = '23503';
  end if;

  if v_offer.answer <> 'accept' then
    raise exception 'Nobody is moved without a recorded acceptance (D94)' using errcode = '23514';
  end if;

  if v_offer.applied then
    raise exception 'This move has already been applied' using errcode = '23514';
  end if;

  select * into v_source from catalogue.level_runs where id = v_offer.source_run_id;
  select * into v_receiving from catalogue.level_runs where id = v_offer.receiving_run_id;

  select c.programme_id into v_source_programme from catalogue.cohorts c where c.id = v_source.cohort_id;
  select c.programme_id into v_receiving_programme from catalogue.cohorts c where c.id = v_receiving.cohort_id;

  select * into v_app from admissions.applications
  where user_id = v_offer.student_id
  order by created_at desc
  limit 1;

  if v_app.id is not null then
    update admissions.applications
       set programme_id = v_receiving_programme,
           level_run_id = v_receiving.id,
           entry_route = 'consolidated',
           updated_at = now()
     where id = v_app.id;
  end if;

  select * into v_enrolment from admissions.enrolments
  where person_id = (select person_id from admissions.persons where user_id = v_offer.student_id)
    and superseded_by is null
  order by issued_at desc
  limit 1;

  if v_enrolment.id is not null then
    v_new_enrolment := admissions.reissue_admission_number(v_enrolment.id, v_receiving_programme);
  end if;

  perform catalogue.assign_seat(v_receiving.id, v_offer.student_id, 'consolidated');

  update catalogue.move_offers set applied = true where id = p_offer;

  perform core.emit_event('student.move_applied', 1, 'move_offer', p_offer,
                          jsonb_build_object('from_programme', v_source_programme,
                                             'to_programme', v_receiving_programme,
                                             'fee_cap', 'the lower of the two fees (D82)'));
  perform audit.log('move.applied', 'move_offer', p_offer::text, null,
                    jsonb_build_object('student', v_offer.student_id, 'receiving_run', v_receiving.id));
  return v_new_enrolment;
end;
$$;

comment on function admissions.apply_consolidation_move(uuid) is
  'D94: the Student ID is kept, the admission number is reissued with the receiving code, and F applies the lower fee.';

create or replace function admissions.beginner_exempt_for(p_person text)
returns boolean
language sql
stable
security definer
set search_path = admissions, catalogue, pg_temp
as $$
  select exists (
    select 1
    from catalogue.student_level_progress p
    join admissions.persons pe on pe.user_id = p.student_id
    where pe.student_id = p_person
      and p.level = 'beginner'
      and p.result = 'exempt'
  );
$$;

comment on function admissions.beginner_exempt_for(text) is
  'D46: an admitted direct entrant carries Beginner as exempt advanced standing.';
