-- G6: document requests, their limits, and the rest of the library (CF16).

create or replace function credentials.is_issuer(p_user uuid default core.current_actor())
returns boolean
language sql
stable
security definer
set search_path = core, pg_temp
as $$
  select core.has_any_role(array['Registrar', 'SuperAdmin']::core.role_type[], null, null, p_user);
$$;

comment on function credentials.is_issuer is
  'G §11: the Registrar issues documents; the Super Admin may act everywhere in the group.';

create table if not exists credentials.document_requests (
  id uuid primary key default gen_random_uuid(),
  student uuid not null references core.profiles (user_id) on delete cascade,
  document_type credentials.document_type not null,
  status credentials.request_status not null default 'requested',
  requested_at timestamptz not null default now(),
  due_on date,
  issued_document_id uuid references credentials.documents (id),
  issued_at timestamptz,
  note text,
  handled_by uuid references core.profiles (user_id)
);

create index if not exists document_requests_student_idx on credentials.document_requests (student, document_type, requested_at);

comment on table credentials.document_requests is
  'CF16: a student asks for a proof of enrolment or a certified copy; the Registrar fulfils it inside the SLA.';

create or replace function credentials.requests_this_month(p_student uuid, p_type credentials.document_type)
returns integer
language sql
stable
security definer
set search_path = credentials, pg_temp
as $$
  select count(*)::int
    from credentials.document_requests r
   where r.student = p_student
     and r.document_type = p_type
     and r.requested_at >= date_trunc('month', now())
     and r.status <> 'withdrawn';
$$;

create or replace function credentials.request_document(
  p_type credentials.document_type,
  p_note text default null
)
returns uuid
language plpgsql
security definer
set search_path = core, credentials, audit, pg_temp
as $$
declare
  v_student uuid := core.current_actor();
  v_limit integer := coalesce(core.get_setting_int('credentials.request_limit_month'), 3);
  v_count integer;
  v_due integer := coalesce(core.get_setting_int('credentials.proof_sla_days'), 2);
  v_id uuid;
begin
  if v_student is null then
    raise exception 'A document is requested by a signed-in student (CF16)' using errcode = '42501';
  end if;
  if p_type not in ('proof_of_enrolment', 'certified_copy', 'transcript', 'level_statement') then
    raise exception '% is not requested by a student (CF16)', p_type using errcode = '23514';
  end if;

  if p_type in ('proof_of_enrolment', 'certified_copy') then
    v_count := credentials.requests_this_month(v_student, p_type);
    if v_count >= v_limit then
      raise exception 'A student may request up to % % a month (CF16)', v_limit, p_type
        using errcode = '23514';
    end if;
  end if;

  insert into credentials.document_requests (student, document_type, status, due_on, note)
  values (v_student, p_type, 'requested',
          case when p_type = 'proof_of_enrolment' then (now() + make_interval(days => v_due))::date end,
          p_note)
  returning id into v_id;

  perform audit.log('credentials.document_requested', 'document_request', v_id::text, null,
                    jsonb_build_object('student', v_student, 'type', p_type));
  perform core.emit_event('document.requested', 1, 'document_request', v_id,
    jsonb_build_object('student', v_student, 'type', p_type));
  return v_id;
end;
$$;

comment on function credentials.request_document is
  'CF16: proofs of enrolment and certified copies are free and limited to 3 a month from settings.';

create or replace function credentials.withdraw_request(p_request uuid)
returns void
language plpgsql
security definer
set search_path = core, credentials, pg_temp
as $$
declare
  v_request credentials.document_requests;
begin
  select * into v_request from credentials.document_requests where id = p_request for update;
  if v_request.id is null then
    raise exception 'Unknown request %', p_request using errcode = '23503';
  end if;
  if v_request.student <> core.current_actor() and not credentials.is_issuer() then
    raise exception 'Only the student or the Registrar withdraws a request (CF16)' using errcode = '42501';
  end if;
  if v_request.status <> 'requested' then
    raise exception 'Only an open request is withdrawn (CF16)' using errcode = '23514';
  end if;

  update credentials.document_requests set status = 'withdrawn' where id = p_request;
end;
$$;

-- CF16: an unpaid balance blocks an official transcript and a certified copy, never a proof or a provisional statement.
create or replace function credentials.assert_good_standing(p_student uuid)
returns void
language plpgsql
stable
security definer
set search_path = credentials, pg_temp
as $$
declare
  v_unpaid integer;
begin
  select count(*) into v_unpaid from credentials.unpaid_invoices(p_student);
  if v_unpaid > 0 then
    raise exception 'An unpaid balance blocks an official transcript or a certified copy (CF16)'
      using errcode = '23514';
  end if;
end;
$$;

create or replace function credentials.issue_proof_of_enrolment(p_student uuid, p_request uuid default null)
returns uuid
language plpgsql
security definer
set search_path = core, catalogue, admissions, credentials, pg_temp
as $$
declare
  v_programme uuid := credentials.programme_of(p_student);
  v_enrolment admissions.enrolments;
  v_id uuid;
begin
  if not credentials.is_issuer() then
    raise exception 'Only the Registrar issues a proof of enrolment (CF16)' using errcode = '42501';
  end if;

  select e.* into v_enrolment
    from admissions.enrolments e
    join admissions.persons p on p.student_id = e.person_id
   where p.user_id = p_student
   order by e.issued_at desc
   limit 1;

  v_id := credentials.record_document('proof_of_enrolment', p_student,
    jsonb_build_object(
      'programme', (select name from catalogue.programmes where id = v_programme),
      'admission_number', v_enrolment.admission_number,
      'entry_route', v_enrolment.entry_route,
      'intake_year', v_enrolment.intake_year,
      'statement', 'This confirms enrolment only. It is not a certificate or a statement of results.'),
    v_programme);

  if p_request is not null then
    update credentials.document_requests
       set status = 'issued', issued_document_id = v_id, issued_at = now(),
           handled_by = core.current_actor()
     where id = p_request and student = p_student;
  end if;
  return v_id;
end;
$$;

comment on function credentials.issue_proof_of_enrolment is
  'CF16: free, issued within 2 working days, and never blocked by an unpaid balance.';

create or replace function credentials.issue_certified_copy(p_document uuid, p_request uuid default null)
returns uuid
language plpgsql
security definer
set search_path = core, credentials, pg_temp
as $$
declare
  v_source credentials.documents;
  v_id uuid;
begin
  if not credentials.is_issuer() then
    raise exception 'Only the Registrar certifies a true copy (CF16)' using errcode = '42501';
  end if;

  select * into v_source from credentials.documents where id = p_document;
  if v_source.id is null then
    raise exception 'Unknown document %', p_document using errcode = '23503';
  end if;
  if v_source.document_type not in ('certificate', 'transcript') then
    raise exception 'Only a certificate or a transcript is certified true (CF16)' using errcode = '23514';
  end if;

  perform credentials.assert_good_standing(v_source.person_id);

  v_id := credentials.record_document('certified_copy', v_source.person_id,
    jsonb_build_object(
      'certified_reference', v_source.reference,
      'certified_type', v_source.document_type,
      'statement', 'Certified true copy of ' || v_source.reference || '.'),
    v_source.programme_id, v_source.level_run_id, v_source.level,
    'credentials.documents', v_source.id);

  if p_request is not null then
    update credentials.document_requests
       set status = 'issued', issued_document_id = v_id, issued_at = now(),
           handled_by = core.current_actor()
     where id = p_request and student = v_source.person_id;
  end if;
  return v_id;
end;
$$;

create or replace function credentials.fulfil_request(p_request uuid)
returns uuid
language plpgsql
security definer
set search_path = core, credentials, pg_temp
as $$
declare
  v_request credentials.document_requests;
begin
  select * into v_request from credentials.document_requests where id = p_request for update;
  if v_request.id is null then
    raise exception 'Unknown request %', p_request using errcode = '23503';
  end if;
  if v_request.status <> 'requested' then
    raise exception 'Only an open request is fulfilled (CF16)' using errcode = '23514';
  end if;

  if v_request.document_type = 'proof_of_enrolment' then
    return credentials.issue_proof_of_enrolment(v_request.student, p_request);
  elsif v_request.document_type = 'certified_copy' then
    raise exception 'A certified copy names the document it certifies; use issue_certified_copy (CF16)'
      using errcode = '23514';
  elsif v_request.document_type = 'transcript' then
    return credentials.issue_transcript(v_request.student);
  end if;
  return credentials.issue_level_statement(
    v_request.student,
    (select p.level_run_id from catalogue.student_level_progress p
      where p.student_id = v_request.student
      order by p.created_at desc limit 1));
end;
$$;

-- The remaining library documents (Master §13), each triggered by the group that owns its data.
create or replace function credentials.issue_change_notice(p_student uuid, p_kind text, p_source_id uuid)
returns uuid
language plpgsql
security definer
set search_path = core, catalogue, admissions, credentials, pg_temp
as $$
declare
  v_programme uuid := credentials.programme_of(p_student);
  v_note text;
begin
  if not credentials.is_issuer() then
    raise exception 'Only the Registrar issues a change notice (D99)' using errcode = '42501';
  end if;
  if p_kind not in ('leave', 'deferment', 'withdrawal', 'family_change') then
    raise exception 'A change notice covers leave, deferment, withdrawal or a family change (D99)'
      using errcode = '23514';
  end if;

  v_note := case p_kind
    when 'leave' then (select 'Leave: ' || reason from admissions.leave_records where id = p_source_id)
    when 'family_change' then (select 'Family change: ' || kind from admissions.family_change_requests where id = p_source_id)
    else 'Recorded by the Registrar' end;

  return credentials.record_document('change_notice', p_student,
    jsonb_build_object('kind', p_kind, 'detail', v_note), v_programme,
    null, null, case p_kind when 'leave' then 'admissions.leave_records'
                            when 'family_change' then 'admissions.family_change_requests' end, p_source_id);
end;
$$;

create or replace function credentials.issue_enrolment_confirmation(p_student uuid, p_level_run uuid)
returns uuid
language plpgsql
security definer
set search_path = core, catalogue, finance, credentials, pg_temp
as $$
declare
  v_progress catalogue.student_level_progress;
  v_paid integer;
begin
  select * into v_progress from catalogue.student_level_progress
   where student_id = p_student and level_run_id = p_level_run;
  if v_progress.id is null then
    raise exception 'The student is not on that level run (CF16)' using errcode = '23503';
  end if;

  select count(*) into v_paid
    from finance.invoices i
   where i.student_id = p_student and i.level_run_id = p_level_run
     and i.status in ('paid', 'credited');
  if v_paid = 0 then
    raise exception 'An enrolment confirmation follows the paid instalment (CF16)' using errcode = '23514';
  end if;

  return credentials.record_document('enrolment_confirmation', p_student,
    jsonb_build_object('level', v_progress.level, 'run', p_level_run),
    v_progress.programme_id, p_level_run, v_progress.level, 'finance.invoices',
    (select i.id from finance.invoices i
      where i.student_id = p_student and i.level_run_id = p_level_run
        and i.status in ('paid', 'credited')
      order by i.created_at desc limit 1));
end;
$$;

comment on function credentials.issue_enrolment_confirmation is
  'CF16: created when the level instalment is paid; it carries the reference and QR, no signature.';

create or replace function credentials.issue_exam_slip(p_student uuid, p_level_run uuid)
returns uuid
language plpgsql
security definer
set search_path = core, catalogue, assessment, credentials, pg_temp
as $$
declare
  v_progress catalogue.student_level_progress;
  v_slip jsonb;
begin
  select * into v_progress from catalogue.student_level_progress
   where student_id = p_student and level_run_id = p_level_run;
  if v_progress.id is null then
    raise exception 'The student is not on that level run (CF16)' using errcode = '23503';
  end if;

  select coalesce(jsonb_agg(jsonb_build_object(
           'course', c.code,
           'kind', a.kind,
           'window_start', a.window_start,
           'duration_min', a.duration_min,
           'proctor_mode', a.proctor_mode) order by a.window_start), '[]'::jsonb)
    into v_slip
    from assessment.assessments a
    join catalogue.courses c on c.id = a.course_id
   where a.level_run_id = p_level_run and a.kind = 'final_exam';

  if v_slip = '[]'::jsonb then
    raise exception 'No exam is scheduled for that run (CF16)' using errcode = '23514';
  end if;

  return credentials.record_document('exam_slip', p_student,
    jsonb_build_object('level', v_progress.level, 'timetable', v_slip),
    v_progress.programme_id, p_level_run, v_progress.level, 'assessment.assessments',
    (select a.id from assessment.assessments a
      where a.level_run_id = p_level_run order by a.window_start limit 1));
end;
$$;

create or replace function credentials.issue_admission_letter(p_application uuid)
returns uuid
language plpgsql
security definer
set search_path = core, catalogue, admissions, credentials, pg_temp
as $$
declare
  v_app admissions.applications;
  v_student uuid;
begin
  if not core.has_any_role(array['Registrar', 'AdmissionOfficer', 'SuperAdmin']::core.role_type[]) then
    raise exception 'Only the Registrar or the Admission Officer issues an admission letter (D99)'
      using errcode = '42501';
  end if;

  select * into v_app from admissions.applications where id = p_application;
  if v_app.id is null then
    raise exception 'Unknown application %', p_application using errcode = '23503';
  end if;
  if v_app.status <> 'admitted' then
    raise exception 'An admission letter follows an admitted application (C)' using errcode = '23514';
  end if;

  select p.user_id into v_student from admissions.persons p where p.student_id = v_app.person_id;
  if v_student is null then
    raise exception 'The admitted person has no account yet (C)' using errcode = '23514';
  end if;

  return credentials.record_document('admission_letter', v_student,
    jsonb_build_object('programme', (select name from catalogue.programmes where id = v_app.programme_id),
                       'entry_route', v_app.entry_route),
    v_app.programme_id, v_app.level_run_id, null, 'admissions.applications', p_application);
end;
$$;

create or replace function credentials.issue_scholarship_letter(p_scholarship uuid)
returns uuid
language plpgsql
security definer
set search_path = core, finance, credentials, pg_temp
as $$
declare
  v_scholarship finance.scholarships;
begin
  if not core.has_any_role(array['Registrar', 'AcademicDirector', 'SuperAdmin']::core.role_type[]) then
    raise exception 'Only the Registrar or the Academic Director issues a scholarship award letter (D99)'
      using errcode = '42501';
  end if;

  select * into v_scholarship from finance.scholarships where id = p_scholarship;
  if v_scholarship.id is null then
    raise exception 'Unknown scholarship %', p_scholarship using errcode = '23503';
  end if;
  if v_scholarship.status not in ('decided', 'ratified') then
    raise exception 'The award letter follows a decided scholarship (D36)' using errcode = '23514';
  end if;

  return credentials.record_document('scholarship_letter', v_scholarship.student_id,
    jsonb_build_object('type', v_scholarship.type, 'amount', v_scholarship.amount,
                       'funding_source', v_scholarship.funding_source),
    null, null, null, 'finance.scholarships', p_scholarship);
end;
$$;

create or replace function credentials.issue_finance_document(p_kind credentials.document_type, p_id uuid)
returns uuid
language plpgsql
security definer
set search_path = core, finance, credentials, pg_temp
as $$
declare
  v_student uuid;
  v_number text;
  v_data jsonb;
begin
  if not core.has_any_role(array['FinanceOfficer', 'SuperAdmin']::core.role_type[]) then
    raise exception 'Only the Finance Officer renders an invoice, a receipt, a credit note or a refund note (F, G)'
      using errcode = '42501';
  end if;
  if p_kind not in ('invoice', 'receipt', 'credit_note', 'refund_note') then
    raise exception '% is not a finance document (F)', p_kind using errcode = '23514';
  end if;

  if p_kind = 'invoice' then
    select student_id, number into v_student, v_number from finance.invoices where id = p_id;
    select jsonb_build_object('number', number, 'total', total, 'currency', currency, 'due_on', due_on)
      into v_data from finance.invoices where id = p_id;
  elsif p_kind = 'receipt' then
    select i.student_id, r.number into v_student, v_number
      from finance.receipts r join finance.payments p on p.id = r.payment_id
      join finance.invoices i on i.id = p.invoice_id
     where r.id = p_id;
    select jsonb_build_object('number', number, 'issued_at', issued_at)
      into v_data from finance.receipts where id = p_id;
  elsif p_kind = 'credit_note' then
    select i.student_id, n.number into v_student, v_number
      from finance.credit_notes n join finance.invoices i on i.id = n.invoice_id
     where n.id = p_id;
    select jsonb_build_object('number', number, 'amount', amount, 'reason', reason)
      into v_data from finance.credit_notes where id = p_id;
  else
    select i.student_id, p.gateway_ref into v_student, v_number
      from finance.refunds rf join finance.payments p on p.id = rf.payment_id
      join finance.invoices i on i.id = p.invoice_id
     where rf.id = p_id;
    select jsonb_build_object('amount', amount, 'band', band, 'paid_at', paid_at)
      into v_data from finance.refunds where id = p_id;
  end if;

  if v_number is null then
    raise exception 'Unknown % % (F)', p_kind, p_id using errcode = '23503';
  end if;
  if v_student is null then
    raise exception 'A finance document names its student (F)' using errcode = '23514';
  end if;

  return credentials.record_document(p_kind, v_student,
    v_data || jsonb_build_object('finance_number', v_number),
    null, null, null,
    case p_kind when 'invoice' then 'finance.invoices'
                when 'receipt' then 'finance.receipts'
                when 'credit_note' then 'finance.credit_notes'
                else 'finance.refunds' end,
    p_id);
end;
$$;

create or replace function credentials.issue_sponsor_confirmation(p_sponsor uuid)
returns uuid
language plpgsql
security definer
set search_path = core, admissions, credentials, pg_temp
as $$
declare
  v_contact uuid;
begin
  if not core.has_any_role(array['Registrar', 'AdmissionOfficer', 'SuperAdmin']::core.role_type[]) then
    raise exception 'Only the Registrar or the Admission Officer issues a sponsor confirmation (D99)'
      using errcode = '42501';
  end if;

  select contact_user into v_contact from admissions.sponsor_accounts where id = p_sponsor;
  if v_contact is null then
    raise exception 'Unknown sponsor account %', p_sponsor using errcode = '23503';
  end if;

  return credentials.record_document('sponsor_confirmation', v_contact,
    jsonb_build_object('sponsor', p_sponsor), null, null, null, 'admissions.sponsor_accounts', p_sponsor);
end;
$$;

create or replace function credentials.issue_sponsor_results_report(p_sponsor uuid, p_student uuid)
returns uuid
language plpgsql
security definer
set search_path = core, catalogue, credentials, pg_temp
as $$
declare
  v_consent boolean;
  v_programme uuid := credentials.programme_of(p_student);
begin
  if not core.has_any_role(array['Registrar', 'AdmissionOfficer', 'SuperAdmin']::core.role_type[]) then
    raise exception 'Only the Registrar or the Admission Officer issues a sponsor report (D99)'
      using errcode = '42501';
  end if;

  select coalesce(bool_or(c.granted and c.withdrawn_at is null), false) into v_consent
    from credentials.work_consents c
   where c.student = p_student and c.purpose = 'employer';

  if not v_consent then
    raise exception 'A sponsor sees results only with the student''s recorded consent (CF6)' using errcode = '42501';
  end if;

  return credentials.record_document('sponsor_results_report', p_student,
    credentials.transcript_data(p_student, v_programme) || jsonb_build_object('sponsor', p_sponsor),
    v_programme);
end;
$$;

create or replace function credentials.issue_appointment_letter(p_person uuid, p_run uuid default null)
returns uuid
language plpgsql
security definer
set search_path = core, catalogue, learning, credentials, pg_temp
as $$
begin
  if not core.has_any_role(array['Registrar', 'ProgrammeLead', 'SuperAdmin']::core.role_type[]) then
    raise exception 'Only the Registrar or a Programme Lead issues an appointment letter (D99)'
      using errcode = '42501';
  end if;

  return credentials.record_document('appointment_letter', p_person,
    jsonb_build_object('run', p_run), null, p_run);
end;
$$;

create or replace function credentials.issue_certificate_of_service(p_person uuid)
returns uuid
language plpgsql
security definer
set search_path = core, learning, credentials, pg_temp
as $$
declare
  v_completed integer;
begin
  if not core.has_any_role(array['Registrar', 'ProgrammeLead', 'SuperAdmin']::core.role_type[]) then
    raise exception 'Only the Registrar or a Programme Lead issues a certificate of service (D99)'
      using errcode = '42501';
  end if;

  select count(*) into v_completed
    from learning.deliveries d
   where (d.instructor_id = p_person or d.backup_instructor_id = p_person)
     and d.status = 'confirmed';
  if v_completed = 0 then
    raise exception 'A certificate of service follows a first completed run (CF16)' using errcode = '23514';
  end if;

  return credentials.record_document('certificate_of_service', p_person,
    jsonb_build_object('completed_deliveries', v_completed));
end;
$$;

create or replace function credentials.issue_reference_letter(p_person uuid, p_body_ref text)
returns uuid
language plpgsql
security definer
set search_path = core, credentials, pg_temp
as $$
begin
  if not core.has_any_role(array['ProgrammeLead', 'CareerServicesOfficer', 'SuperAdmin']::core.role_type[]) then
    raise exception 'A reference letter is signed by a Programme Lead through Career Services (D99)'
      using errcode = '42501';
  end if;

  return credentials.record_document('reference_letter', p_person,
    jsonb_build_object('body_ref', p_body_ref, 'signed_by_role', 'ProgrammeLead'));
end;
$$;

create or replace function credentials.issue_conduct_letter(p_case uuid)
returns uuid
language plpgsql
security definer
set search_path = core, assessment, credentials, pg_temp
as $$
declare
  v_case assessment.cases;
begin
  if not core.has_role('AcademicDirector') then
    raise exception 'A conduct or appeal outcome letter is signed by the Academic Director (D99)'
      using errcode = '42501';
  end if;

  select * into v_case from assessment.cases where id = p_case;
  if v_case.id is null then
    raise exception 'Unknown case %', p_case using errcode = '23503';
  end if;
  if v_case.status not in ('decided', 'closed') then
    raise exception 'An outcome letter follows a decided case (E)' using errcode = '23514';
  end if;

  return credentials.record_document('conduct_letter', v_case.student_id,
    jsonb_build_object('case_ref', v_case.case_ref, 'outcome', v_case.outcome,
                       'sanction', v_case.sanction),
    null, v_case.level_run_id, null, 'assessment.cases', p_case);
end;
$$;

create or replace function credentials.issue_circular(p_title text, p_body_ref text, p_audience text default 'all')
returns uuid
language plpgsql
security definer
set search_path = core, credentials, pg_temp
as $$
declare
  v_issuer uuid := core.current_actor();
begin
  if not core.has_any_role(array['Registrar', 'AcademicDirector', 'SuperAdmin']::core.role_type[]) then
    raise exception 'A circular is issued by the Registrar or the Academic Director (CF20)' using errcode = '42501';
  end if;

  return credentials.record_document('circular', v_issuer,
    jsonb_build_object('title', p_title, 'body_ref', p_body_ref, 'audience', p_audience));
end;
$$;

create or replace function credentials.issue_student_id_card(p_student uuid)
returns uuid
language plpgsql
security definer
set search_path = core, catalogue, credentials, pg_temp
as $$
declare
  v_programme uuid := credentials.programme_of(p_student);
  v_minutes integer := coalesce(core.get_setting_int('credentials.id_card_qr_minutes'), 15);
begin
  if not core.has_any_role(array['Registrar', 'SuperAdmin']::core.role_type[]) then
    raise exception 'Only the Registrar issues a student ID card (D99)' using errcode = '42501';
  end if;

  return credentials.record_document('student_id_card', p_student,
    jsonb_build_object('programme', (select name from catalogue.programmes where id = v_programme),
                       'qr_expires_at', now() + make_interval(mins => v_minutes)),
    v_programme);
end;
$$;

comment on function credentials.issue_student_id_card is
  'D99: the card carries a short-lived QR token, never a permanent public reference.';

create or replace function credentials.request_sla_overdue()
returns table (request_id uuid, student uuid, document_type credentials.document_type, due_on date)
language sql
stable
security definer
set search_path = credentials, pg_temp
as $$
  select r.id, r.student, r.document_type, r.due_on
    from credentials.document_requests r
   where r.status = 'requested'
     and r.due_on is not null
     and r.due_on < current_date
   order by r.due_on;
$$;

comment on function credentials.request_sla_overdue is
  'CF16: a proof of enrolment is issued within 2 working days; the job reports the ones past the date.';
