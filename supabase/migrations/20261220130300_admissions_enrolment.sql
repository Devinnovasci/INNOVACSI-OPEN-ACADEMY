-- C: the second factor gate, the first installment, the admission number and the enrolment (D17, D50, D103).

create or replace function admissions.record_installment_paid(
  p_application uuid,
  p_level catalogue.level_code,
  p_reference text,
  p_amount_ngn numeric default null
)
returns uuid
language plpgsql
security definer
set search_path = admissions, core, pg_temp
as $$
declare
  v_app admissions.applications;
  v_person admissions.persons;
  v_id uuid;
begin
  if not admissions.staff_can_decide() and not core.has_role('FinanceOfficer') then
    raise exception 'Only the Admission Officer or the Finance Officer records a payment' using errcode = '42501';
  end if;

  select * into v_app from admissions.applications where id = p_application;
  if v_app.id is null then
    raise exception 'Unknown application %', p_application using errcode = '23503';
  end if;

  if v_app.status not in ('offer_accepted', 'enrolled') then
    raise exception 'The offer must be accepted before the first installment (D17)' using errcode = '23514';
  end if;

  if v_app.entry_route = 'direct_entry' and p_level = 'beginner' then
    raise exception 'A direct entrant pays the Intermediate and Advanced lines only (D10, D46)'
      using errcode = '23514';
  end if;

  if v_app.user_id is null or not core.student_factor_enrolled(v_app.user_id) then
    raise exception 'A student cannot pay without an enrolled second factor (D103)' using errcode = '42501';
  end if;

  select * into v_person from admissions.persons where student_id = v_app.person_id;
  if not admissions.country_allowed(v_person.country_code) then
    raise exception 'Paid enrolment is not open in %; join the interest list instead (D78)',
      coalesce(v_person.country_code, 'this country') using errcode = '42501';
  end if;

  insert into admissions.level_payments (application_id, level, reference, amount_ngn, recorded_by)
  values (p_application, p_level, p_reference, p_amount_ngn, core.current_actor())
  returning id into v_id;

  perform core.emit_event('installment.paid', 1, 'application', p_application,
                          jsonb_build_object('level', p_level, 'reference', p_reference));
  return v_id;
end;
$$;

comment on function admissions.record_installment_paid(uuid, catalogue.level_code, text, numeric) is
  'D103 and D78: no payment without an enrolled factor, and none from a blocked country. F owns the money.';

create or replace function admissions.next_admission_number(p_programme uuid, p_year integer)
returns text
language plpgsql
security definer
set search_path = admissions, catalogue, pg_temp
as $$
declare
  v_code text;
  v_seq integer;
begin
  select f.code into v_code
  from catalogue.programmes p
  join catalogue.programme_families f on f.id = p.family_id
  where p.id = p_programme;

  if v_code is null then
    raise exception 'Unknown programme %', p_programme using errcode = '23503';
  end if;

  insert into admissions.number_sequences (intake_year, programme_code, last_value)
  values (p_year, v_code, 1)
  on conflict (intake_year, programme_code)
    do update set last_value = admissions.number_sequences.last_value + 1
  returning last_value into v_seq;

  return format('ACA/%s/%s/%s', p_year, v_code, lpad(v_seq::text, 4, '0'));
end;
$$;

comment on function admissions.next_admission_number(uuid, integer) is
  'D17: ACA/{intake_year}/{programme_code}/{sequence}; the sequence is per year and programme and is never reused.';

create or replace function admissions.finalise_admission(p_application uuid)
returns uuid
language plpgsql
security definer
set search_path = admissions, catalogue, core, pg_temp
as $$
declare
  v_app admissions.applications;
  v_run catalogue.level_runs;
  v_year integer;
  v_number text;
  v_enrolment uuid;
begin
  if not admissions.staff_can_decide() then
    raise exception 'Only the Admission Officer finalises an admission' using errcode = '42501';
  end if;

  select * into v_app from admissions.applications where id = p_application for update;
  if v_app.id is null then
    raise exception 'Unknown application %', p_application using errcode = '23503';
  end if;

  if v_app.status <> 'offer_accepted' then
    raise exception 'The offer must be accepted before an admission number exists (D17)'
      using errcode = '23514';
  end if;

  if v_app.user_id is null then
    raise exception 'The applicant has no account to enrol' using errcode = '23514';
  end if;

  if not core.student_factor_enrolled(v_app.user_id) then
    raise exception 'A student cannot be admitted without an enrolled second factor (D103)'
      using errcode = '42501';
  end if;

  select * into v_run from catalogue.level_runs where id = v_app.level_run_id;

  if not exists (
    select 1 from admissions.level_payments
    where application_id = p_application and level = v_run.level
  ) then
    raise exception 'An admission number is issued only after the first installment is paid (D17)'
      using errcode = '23514';
  end if;

  if exists (select 1 from admissions.enrolments where application_id = p_application) then
    raise exception 'This application already has an admission number' using errcode = '23505';
  end if;

  v_year := extract(year from v_run.starts_on);
  v_number := admissions.next_admission_number(v_app.programme_id, v_year);

  insert into admissions.enrolments (
    person_id, application_id, programme_id, admission_number, intake_year, entry_route, level_run_id
  )
  values (v_app.person_id, p_application, v_app.programme_id, v_number, v_year, v_app.entry_route, v_app.level_run_id)
  returning id into v_enrolment;

  perform catalogue.enrol_student(v_app.user_id, v_app.level_run_id, null, v_app.entry_route);
  perform catalogue.assign_seat(
    v_app.level_run_id,
    v_app.user_id,
    (case when v_app.entry_route = 'direct_entry' then 'direct_entry' else 'new_applicant' end)::catalogue.seat_class
  );

  update admissions.applications set status = 'enrolled', updated_at = now() where id = p_application;

  -- B reads the count of committed students from its own signal row, so C writes it there.
  perform catalogue.set_run_signals(v_app.level_run_id, admissions.run_committed(v_app.level_run_id));

  if v_app.lead_id is not null then
    update admissions.leads set stage = 'enrolled', updated_at = now() where id = v_app.lead_id;
    perform admissions.record_lead_event(v_app.lead_id, 'enrolled', jsonb_build_object('application', p_application));
  end if;

  perform core.emit_event('student.enrolled', 1, 'enrolment', v_enrolment,
                          jsonb_build_object('admission_number', v_number, 'application', p_application));
  perform audit.log('admission.finalised', 'enrolment', v_enrolment::text, null,
                    jsonb_build_object('admission_number', v_number, 'application', p_application));
  return v_enrolment;
end;
$$;

comment on function admissions.finalise_admission(uuid) is
  'D17: an admission number exists only after the offer is accepted and the first installment is paid.';

create or replace function admissions.reissue_admission_number(
  p_enrolment uuid,
  p_programme uuid,
  p_year integer default null
)
returns uuid
language plpgsql
security definer
set search_path = admissions, catalogue, pg_temp
as $$
declare
  v_old admissions.enrolments;
  v_year integer;
  v_new uuid;
begin
  select * into v_old from admissions.enrolments where id = p_enrolment;
  if v_old.id is null then
    raise exception 'Unknown enrolment %', p_enrolment using errcode = '23503';
  end if;

  v_year := coalesce(p_year, v_old.intake_year);

  insert into admissions.enrolments (
    person_id, application_id, programme_id, admission_number, intake_year, entry_route, level_run_id, fee_cap_ngn
  )
  values (v_old.person_id, v_old.application_id, p_programme,
          admissions.next_admission_number(p_programme, v_year), v_year,
          v_old.entry_route, v_old.level_run_id, v_old.fee_cap_ngn)
  returning id into v_new;

  update admissions.enrolments set superseded_by = v_new where id = p_enrolment;

  perform audit.log('admission.number_reissued', 'enrolment', v_new::text, null,
                    jsonb_build_object('superseded', p_enrolment, 'programme', p_programme));
  return v_new;
end;
$$;

comment on function admissions.reissue_admission_number(uuid, uuid, integer) is
  'A moved student keeps the Student ID and gets the receiving family''s code; the old number is marked superseded.';

create or replace function admissions.admission_steps(p_application uuid)
returns table (step text, done boolean, blocked_reason text)
language plpgsql
stable
security definer
set search_path = admissions, core, pg_temp
as $$
declare
  v_app admissions.applications;
  v_factor boolean;
  v_paid boolean;
begin
  select * into v_app from admissions.applications where id = p_application;
  if v_app.id is null then
    raise exception 'Unknown application %', p_application using errcode = '23503';
  end if;

  v_factor := v_app.user_id is not null and core.student_factor_enrolled(v_app.user_id);
  v_paid := exists (select 1 from admissions.level_payments where application_id = p_application);

  return query
  select 'submitted', v_app.submitted_at is not null, null::text
  union all
  select 'documents_verified',
         not exists (select 1 from admissions.application_documents
                     where application_id = p_application
                       and verification_status in ('pending', 'provider_flag')),
         'Documents are still pending'
  union all
  select 'decided', v_app.decided_at is not null, 'The Admission Officer has not decided yet'
  union all
  select 'offer_sent',
         exists (select 1 from admissions.offers where application_id = p_application),
         'No offer has been sent'
  union all
  select 'offer_accepted',
         exists (select 1 from admissions.offers where application_id = p_application and answer = 'accepted'),
         'The offer is not accepted yet'
  union all
  select 'second_factor', v_factor, 'Enrol a second factor before paying (D103)'
  union all
  select 'first_installment', v_paid, 'The first installment is unpaid'
  union all
  select 'admission_number',
         exists (select 1 from admissions.enrolments where application_id = p_application),
         'The admission number is issued when the offer is accepted and the installment paid'
  ;
end;
$$;

comment on function admissions.admission_steps(uuid) is
  'The step list the applicant sees; the payment step carries the second factor before it (D103).';
