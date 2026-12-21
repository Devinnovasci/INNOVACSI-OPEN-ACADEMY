-- C: the application flow (§8): lead, draft, documents, verification, decision, offer and acceptance.

create or replace function admissions.staff_can_decide()
returns boolean
language sql
stable
security definer
set search_path = core, pg_temp
as $$
  select core.has_any_role(array['AdmissionOfficer', 'Registrar', 'SuperAdmin']::core.role_type[]);
$$;

comment on function admissions.staff_can_decide() is
  'The Admission Officer decides; the Registrar and Super Admin may act in their absence.';

create or replace function admissions.run_window(p_run uuid)
returns table (opens_on date, closes_on date, decision_by date)
language sql
stable
security definer
set search_path = core, catalogue, pg_temp
as $$
  select r.starts_on - (coalesce(core.get_setting_int('admissions.application_open_weeks'), 18) * 7),
         r.starts_on - coalesce(core.get_setting_int('catalogue.admission_close_days'), 7),
         r.starts_on - coalesce(core.get_setting_int('catalogue.consolidation_lead_days'), 21)
  from catalogue.level_runs r
  where r.id = p_run;
$$;

comment on function admissions.run_window(uuid) is
  'D48: the window belongs to the level run, so the April window is the Intermediate run''s own.';

create or replace function admissions.run_committed(p_run uuid)
returns integer
language sql
stable
security definer
set search_path = admissions, pg_temp
as $$
  select count(*)::integer
  from admissions.applications
  where level_run_id = p_run
    and status in ('admitted', 'offer_accepted', 'enrolled');
$$;

comment on function admissions.run_committed(uuid) is
  'C''s committed students: a place promised or taken in the run, which is what the cap of 30 counts.';

create or replace function admissions.country_allowed(p_country text)
returns boolean
language sql
stable
security definer
set search_path = admissions, pg_temp
as $$
  select not exists (
    select 1 from admissions.country_controls c
    where c.country_code = upper(coalesce(p_country, '')) and c.blocked
  );
$$;

comment on function admissions.country_allowed(text) is
  'D78: paid enrolment is open in every country that no control row blocks.';

create or replace function admissions.create_lead(
  p_contact text,
  p_phone text default null,
  p_consent jsonb default '{}'::jsonb,
  p_source_campaign text default null,
  p_source_partner text default null,
  p_referral_code text default null,
  p_utm jsonb default '{}'::jsonb
)
returns uuid
language plpgsql
security definer
set search_path = admissions, core, pg_temp
as $$
declare
  v_id uuid;
begin
  insert into admissions.leads (contact, phone, consent, source_campaign, source_partner, referral_code, utm)
  values (lower(trim(p_contact)), p_phone, coalesce(p_consent, '{}'::jsonb),
          p_source_campaign, p_source_partner, p_referral_code, coalesce(p_utm, '{}'::jsonb))
  returning id into v_id;

  insert into admissions.lead_events (lead_id, event) values (v_id, 'enquiry');
  return v_id;
end;
$$;

create or replace function admissions.record_lead_event(
  p_lead uuid,
  p_event admissions.lead_event_type,
  p_detail jsonb default '{}'::jsonb
)
returns uuid
language plpgsql
security definer
set search_path = admissions, pg_temp
as $$
declare
  v_id uuid;
begin
  insert into admissions.lead_events (lead_id, event, detail)
  values (p_lead, p_event, coalesce(p_detail, '{}'::jsonb))
  returning id into v_id;
  return v_id;
end;
$$;

create or replace function admissions.register_webinar(
  p_domain uuid,
  p_starts_at timestamptz,
  p_consent_notice_version text
)
returns uuid
language plpgsql
security definer
set search_path = admissions, core, pg_temp
as $$
declare
  v_id uuid;
begin
  if not core.has_any_role(array['AdmissionOfficer', 'AlumniCommsOfficer', 'SuperAdmin']::core.role_type[]) then
    raise exception 'Only the Admission Officer or the Alumni and Communications Officer registers a webinar'
      using errcode = '42501';
  end if;

  insert into admissions.webinars (domain_id, starts_at, consent_notice_version)
  values (p_domain, p_starts_at, p_consent_notice_version)
  returning id into v_id;

  perform audit.log('webinar.registered', 'webinar', v_id::text, null,
                    jsonb_build_object('domain', p_domain, 'starts_at', p_starts_at));
  return v_id;
end;
$$;

create or replace function admissions.join_interest_list(
  p_contact text,
  p_reason admissions.interest_reason,
  p_programme uuid default null
)
returns uuid
language plpgsql
security definer
set search_path = admissions, pg_temp
as $$
declare
  v_id uuid;
begin
  insert into admissions.interest_list (contact, reason, programme_id)
  values (lower(trim(p_contact)), p_reason, p_programme)
  returning id into v_id;
  return v_id;
end;
$$;

comment on function admissions.join_interest_list(text, admissions.interest_reason, uuid) is
  'D78, CF10: an applicant in a blocked country or a consolidated family joins the list instead of paying.';

create or replace function admissions.record_readiness(
  p_lead uuid,
  p_application uuid,
  p_browser text,
  p_os text,
  p_memory_mb integer,
  p_mbps numeric,
  p_screen text,
  p_camera boolean,
  p_microphone boolean,
  p_consent boolean
)
returns text
language plpgsql
security definer
set search_path = admissions, core, pg_temp
as $$
declare
  v_min_mbps numeric := coalesce(core.get_setting_int('admissions.readiness_min_mbps'), 2);
  v_outcome text;
begin
  v_outcome := case
    when coalesce(p_mbps, 0) >= v_min_mbps and coalesce(p_camera, false) and coalesce(p_microphone, false)
      then 'pass'
    else 'advice'
  end;

  insert into admissions.readiness_results (
    lead_id, application_id, browser, os, memory_mb, mbps, screen, camera, microphone, outcome, consent
  )
  values (p_lead, p_application, p_browser, p_os, p_memory_mb, p_mbps, p_screen,
          p_camera, p_microphone, v_outcome, coalesce(p_consent, false));

  return v_outcome;
end;
$$;

comment on function admissions.record_readiness(uuid, uuid, text, text, integer, numeric, text, boolean, boolean, boolean) is
  'CF9: the readiness check advises and never blocks an application.';

create or replace function admissions.create_person(
  p_full_name text,
  p_date_of_birth date default null,
  p_country_code text default null,
  p_user uuid default null
)
returns text
language plpgsql
security definer
set search_path = admissions, core, pg_temp
as $$
declare
  v_student_id text;
begin
  v_student_id := 'ISOA-' || lpad(nextval('admissions.student_id_seq')::text, 6, '0');

  insert into admissions.persons (student_id, user_id, full_name, date_of_birth, country_code)
  values (v_student_id, p_user, p_full_name, p_date_of_birth, upper(p_country_code));

  return v_student_id;
end;
$$;

comment on function admissions.create_person(text, date, text, uuid) is
  'D50: the lifetime Student ID is minted once per person and outlives every account.';

create or replace function admissions.start_application(
  p_programme uuid,
  p_run uuid,
  p_entry_route catalogue.entry_route default 'standard',
  p_person text default null,
  p_full_name text default null,
  p_date_of_birth date default null,
  p_country_code text default null
)
returns uuid
language plpgsql
security definer
set search_path = admissions, catalogue, core, pg_temp
as $$
declare
  v_actor uuid := core.current_actor();
  v_person text := p_person;
  v_id uuid;
  v_run catalogue.level_runs;
begin
  select * into v_run from catalogue.level_runs where id = p_run;
  if v_run.id is null then
    raise exception 'Unknown level run %', p_run using errcode = '23503';
  end if;

  if exists (select 1 from catalogue.cohorts where id = v_run.cohort_id and programme_id <> p_programme) then
    raise exception 'The run belongs to another programme' using errcode = '23514';
  end if;

  if v_person is null then
    if v_actor is null then
      raise exception 'A person or a signed-in applicant is required' using errcode = '42501';
    end if;
    select student_id into v_person from admissions.persons where user_id = v_actor;
    if v_person is null then
      v_person := admissions.create_person(p_full_name, p_date_of_birth, p_country_code, v_actor);
    end if;
  end if;

  insert into admissions.applications (person_id, user_id, programme_id, level_run_id, entry_route)
  values (v_person, v_actor, p_programme, p_run, p_entry_route)
  returning id into v_id;

  perform audit.log('application.started', 'application', v_id::text, null,
                    jsonb_build_object('person', v_person, 'run', p_run, 'route', p_entry_route));
  return v_id;
end;
$$;

create or replace function admissions.add_document(
  p_application uuid,
  p_doc_type admissions.document_type,
  p_file_ref text
)
returns uuid
language plpgsql
security definer
set search_path = admissions, core, pg_temp
as $$
declare
  v_app admissions.applications;
  v_id uuid;
begin
  select * into v_app from admissions.applications where id = p_application;
  if v_app.id is null then
    raise exception 'Unknown application %', p_application using errcode = '23503';
  end if;

  if v_app.status not in ('draft', 'submitted', 'verifying')
     and not admissions.staff_can_decide() then
    raise exception 'Documents are added before the decision only' using errcode = '23514';
  end if;

  if core.current_actor() is not null
     and v_app.user_id is distinct from core.current_actor()
     and not admissions.staff_can_decide() then
    raise exception 'Only the applicant or the Admission Officer adds a document' using errcode = '42501';
  end if;

  insert into admissions.application_documents (application_id, doc_type, file_ref)
  values (p_application, p_doc_type, p_file_ref)
  returning id into v_id;
  return v_id;
end;
$$;

create or replace function admissions.request_verification(p_document uuid)
returns uuid
language plpgsql
security definer
set search_path = admissions, core, pg_temp
as $$
declare
  v_id uuid;
  v_enabled boolean := coalesce(core.get_setting('admissions.provider_verification_enabled')::text::boolean, false);
begin
  -- CF22: the provider is a first pass only. Until Launch Gate L8a passes, only the manual route runs.
  insert into admissions.verification_results (document_id, provider, outcome, score, raw_ref)
  values (p_document,
          case when v_enabled then 'provider' else 'manual_route' end,
          case when v_enabled then 'provider_requested' else 'manual_required' end,
          null,
          null)
  returning id into v_id;
  return v_id;
end;
$$;

comment on function admissions.request_verification(uuid) is
  'CF22 adapter seam: the provider returns evidence, never a decision. Disabled until Launch Gate L8a.';

create or replace function admissions.record_verification(
  p_document uuid,
  p_status admissions.verification_status,
  p_note text default null
)
returns void
language plpgsql
security definer
set search_path = admissions, core, pg_temp
as $$
declare
  v_doc admissions.application_documents;
begin
  if not admissions.staff_can_decide() then
    raise exception 'Only the Admission Officer decides a document' using errcode = '42501';
  end if;

  if p_status not in ('manual_ok', 'rejected') then
    raise exception 'A manual decision is manual_ok or rejected; the provider never decides (CF22)'
      using errcode = '23514';
  end if;

  select * into v_doc from admissions.application_documents where id = p_document;
  if v_doc.id is null then
    raise exception 'Unknown document %', p_document using errcode = '23503';
  end if;

  update admissions.application_documents
     set verification_status = p_status,
         verified_by = core.current_actor(),
         verified_at = now()
   where id = p_document;

  insert into admissions.verification_results (document_id, provider, outcome, raw_ref)
  values (p_document, 'admission_officer', p_status::text, p_note);

  update admissions.applications a
     set status = 'verifying', updated_at = now()
   where a.id = v_doc.application_id
     and a.status = 'submitted';

  perform audit.log('document.verified', 'application_document', p_document::text, null,
                    jsonb_build_object('status', p_status, 'application', v_doc.application_id));
end;
$$;

create or replace function admissions.submit_application(p_application uuid)
returns void
language plpgsql
security definer
set search_path = admissions, catalogue, core, pg_temp
as $$
declare
  v_app admissions.applications;
  v_person admissions.persons;
  v_run catalogue.level_runs;
  v_window record;
  v_age integer;
  v_min_age integer := coalesce(core.get_setting_int('admissions.minimum_age'), 18);
begin
  select * into v_app from admissions.applications where id = p_application for update;
  if v_app.id is null then
    raise exception 'Unknown application %', p_application using errcode = '23503';
  end if;

  if v_app.status <> 'draft' then
    raise exception 'Only a draft can be submitted (this one is %)', v_app.status using errcode = '23514';
  end if;

  if not coalesce(core.get_setting('admissions.applications_open')::text::boolean, false) then
    raise exception 'Applications are not open yet (§22 Launch Gates)' using errcode = '42501';
  end if;

  select * into v_person from admissions.persons where student_id = v_app.person_id;
  select * into v_run from catalogue.level_runs where id = v_app.level_run_id;
  select * into v_window from admissions.run_window(v_app.level_run_id);

  if current_date < v_window.opens_on then
    raise exception 'The window for this run opens on %', v_window.opens_on using errcode = '23514';
  end if;
  if current_date > v_window.closes_on then
    raise exception 'Admission for this run closed on %', v_window.closes_on using errcode = '23514';
  end if;

  if v_person.date_of_birth is null then
    raise exception 'A date of birth is required; the minimum age is %', v_min_age using errcode = '23514';
  end if;

  v_age := extract(year from age(current_date, v_person.date_of_birth));
  if v_age < v_min_age then
    raise exception 'Applicants must be % or older (D61); this one is %', v_min_age, v_age using errcode = '23514';
  end if;

  if not exists (select 1 from admissions.application_documents where application_id = p_application) then
    raise exception 'Documents are required before submission (D23)' using errcode = '23514';
  end if;

  if v_app.entry_route = 'direct_entry' then
    if extract(month from v_run.starts_on) <> 4 then
      raise exception 'Direct entry is open in the April window only (D10, D48)' using errcode = '23514';
    end if;
    if v_run.level <> 'intermediate' then
      raise exception 'Direct entry is Intermediate only (D10)' using errcode = '23514';
    end if;
    if not exists (
      select 1 from admissions.application_documents
      where application_id = p_application and doc_type = 'direct_entry_evidence'
    ) then
      raise exception 'Direct entry needs approved evidence of Beginner-level learning (D10)'
        using errcode = '23514';
    end if;
  elsif v_run.level <> 'beginner' then
    raise exception 'A standard application enters at Beginner (D20)' using errcode = '23514';
  end if;

  update admissions.applications
     set status = 'submitted', submitted_at = now(), updated_at = now()
   where id = p_application;

  if v_app.lead_id is not null then
    update admissions.leads set stage = 'applicant', updated_at = now() where id = v_app.lead_id;
    perform admissions.record_lead_event(v_app.lead_id, 'submitted', jsonb_build_object('application', p_application));
  end if;

  perform core.emit_event('application.submitted', 1, 'application', p_application,
                          jsonb_build_object('programme', v_app.programme_id, 'route', v_app.entry_route));
  perform audit.log('application.submitted', 'application', p_application::text, null,
                    jsonb_build_object('person', v_app.person_id, 'run', v_app.level_run_id));
end;
$$;

create or replace function admissions.decide_application(
  p_application uuid,
  p_decision admissions.decision_kind,
  p_reason text default null
)
returns admissions.application_status
language plpgsql
security definer
set search_path = admissions, catalogue, core, pg_temp
as $$
declare
  v_app admissions.applications;
  v_status admissions.application_status;
  v_run catalogue.level_runs;
begin
  if not admissions.staff_can_decide() then
    raise exception 'Only the Admission Officer decides an application' using errcode = '42501';
  end if;

  select * into v_app from admissions.applications where id = p_application for update;
  if v_app.id is null then
    raise exception 'Unknown application %', p_application using errcode = '23503';
  end if;

  if v_app.status not in ('submitted', 'verifying') then
    raise exception 'This application is % and cannot be decided', v_app.status using errcode = '23514';
  end if;

  if p_decision = 'admitted' then
    if exists (
      select 1 from admissions.application_documents
      where application_id = p_application and verification_status = 'pending'
    ) then
      raise exception 'Every document must be decided first (D23, CF22)' using errcode = '23514';
    end if;

    if exists (
      select 1 from admissions.application_documents
      where application_id = p_application and verification_status = 'rejected'
    ) then
      raise exception 'A rejected document blocks admission; reject the application instead' using errcode = '23514';
    end if;

    if v_app.entry_route = 'direct_entry'
       and not exists (
         select 1 from admissions.direct_entry_signoffs
         where application_id = p_application and decision = 'approved'
       ) then
      raise exception 'Direct entry cannot be admitted without the Programme Lead''s sign-off (D10)'
        using errcode = '23514';
    end if;

    select * into v_run from catalogue.level_runs where id = v_app.level_run_id;

    if admissions.run_committed(v_run.id) >= catalogue.run_cap(v_run.id) then
      v_status := 'waitlisted';
    else
      v_status := 'admitted';
    end if;
  else
    v_status := p_decision::text::admissions.application_status;
  end if;

  update admissions.applications
     set status = v_status,
         decided_at = now(),
         decided_by = core.current_actor(),
         decision_reason = p_reason,
         updated_at = now()
   where id = p_application;

  if v_status = 'waitlisted' then
    insert into admissions.waitlist (level_run_id, application_id, position)
    values (v_app.level_run_id, p_application,
            coalesce((select max(position) from admissions.waitlist where level_run_id = v_app.level_run_id), 0) + 1)
    on conflict (application_id) do nothing;
  end if;

  if v_app.lead_id is not null and v_status = 'admitted' then
    update admissions.leads set stage = 'admitted', updated_at = now() where id = v_app.lead_id;
  end if;

  perform core.emit_event('application.decided', 1, 'application', p_application,
                          jsonb_build_object('decision', v_status, 'reason', p_reason));
  perform audit.log('application.decided', 'application', p_application::text, null,
                    jsonb_build_object('decision', v_status, 'reason', p_reason));
  return v_status;
end;
$$;

create or replace function admissions.promote_waitlist(p_run uuid)
returns uuid
language plpgsql
security definer
set search_path = admissions, catalogue, core, pg_temp
as $$
declare
  v_next admissions.waitlist;
begin
  if admissions.run_committed(p_run) >= catalogue.run_cap(p_run) then
    return null;
  end if;

  select * into v_next from admissions.waitlist
  where level_run_id = p_run
  order by position
  limit 1;

  if v_next.id is null then
    return null;
  end if;

  update admissions.applications set status = 'admitted', updated_at = now() where id = v_next.application_id;
  delete from admissions.waitlist where id = v_next.id;

  perform core.emit_event('application.promoted', 1, 'application', v_next.application_id,
                          jsonb_build_object('run', p_run));
  return v_next.application_id;
end;
$$;

comment on function admissions.promote_waitlist(uuid) is
  'A place that opens goes to the first applicant in the queue; the seat order itself is B''s.';

create or replace function admissions.send_offer(p_application uuid, p_days integer default null)
returns uuid
language plpgsql
security definer
set search_path = admissions, core, pg_temp
as $$
declare
  v_app admissions.applications;
  v_days integer := coalesce(p_days, core.get_setting_int('admissions.offer_window_days'), 14);
  v_id uuid;
begin
  if not admissions.staff_can_decide() then
    raise exception 'Only the Admission Officer sends an offer' using errcode = '42501';
  end if;

  select * into v_app from admissions.applications where id = p_application;
  if v_app.status <> 'admitted' then
    raise exception 'Only an admitted application can receive an offer (this one is %)', v_app.status
      using errcode = '23514';
  end if;

  insert into admissions.offers (application_id, expires_at)
  values (p_application, now() + make_interval(days => v_days))
  on conflict (application_id) do update
    set sent_at = now(), expires_at = excluded.expires_at
  returning id into v_id;

  if v_app.lead_id is not null then
    perform admissions.record_lead_event(v_app.lead_id, 'offer_sent', jsonb_build_object('offer', v_id));
  end if;

  perform core.emit_event('offer.sent', 1, 'application', p_application,
                          jsonb_build_object('expires_in_days', v_days));
  return v_id;
end;
$$;

create or replace function admissions.accept_offer(p_offer uuid)
returns void
language plpgsql
security definer
set search_path = admissions, core, pg_temp
as $$
declare
  v_offer admissions.offers;
  v_app admissions.applications;
begin
  select * into v_offer from admissions.offers where id = p_offer for update;
  if v_offer.id is null then
    raise exception 'Unknown offer %', p_offer using errcode = '23503';
  end if;

  select * into v_app from admissions.applications where id = v_offer.application_id;

  if core.current_actor() is distinct from v_app.user_id and not admissions.staff_can_decide() then
    raise exception 'Only the applicant accepts an offer' using errcode = '42501';
  end if;

  if v_offer.answer = 'accepted' then
    return;
  end if;

  if now() > v_offer.expires_at then
    raise exception 'This offer expired on %', v_offer.expires_at using errcode = '23514';
  end if;

  update admissions.offers set answer = 'accepted', accepted_at = now() where id = p_offer;
  update admissions.applications set status = 'offer_accepted', updated_at = now() where id = v_app.id;

  -- D103: from this moment the account needs a second factor before it can pay or see student data.
  perform core.emit_event('offer.accepted', 1, 'application', v_app.id,
                          jsonb_build_object('student', v_app.user_id, 'factor_required', true));
  perform audit.log('offer.accepted', 'application', v_app.id::text, null,
                    jsonb_build_object('offer', p_offer));
end;
$$;
