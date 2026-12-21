-- H3/H5: the alumni view, the directory, mentorship, chapters, events and giving
-- (D51, D32, CF18). A graduate becomes an alumnus when the certificate is issued.

create table if not exists engage.alumni (
  student uuid primary key references core.profiles(user_id) on delete cascade,
  certificate_id uuid references credentials.documents(id) on delete set null,
  programme_id uuid references catalogue.programmes(id) on delete set null,
  activated_at timestamptz not null default now(),
  directory_opt_in boolean not null default false,
  mentor_opt_in boolean not null default false,
  chapter_id uuid,
  updated_at timestamptz not null default now()
);

create table if not exists engage.consents (
  id uuid primary key default gen_random_uuid(),
  seq bigint generated always as identity,
  person uuid not null references core.profiles(user_id) on delete cascade,
  purpose engage.consent_purpose not null,
  granted boolean not null,
  granted_at timestamptz not null default now(),
  withdrawn_at timestamptz,
  note text
);
create index if not exists consents_person_idx on engage.consents (person, purpose, granted_at desc);

create table if not exists engage.chapters (
  id uuid primary key default gen_random_uuid(),
  kind engage.chapter_kind not null,
  name text not null,
  country_code text,
  state text,
  coordinator uuid references core.profiles(user_id),
  status engage.chapter_status not null default 'pending',
  approved_by uuid references core.profiles(user_id),
  approved_at timestamptz,
  created_at timestamptz not null default now()
);

create table if not exists engage.chapter_members (
  id uuid primary key default gen_random_uuid(),
  chapter uuid not null references engage.chapters(id) on delete cascade,
  alumnus uuid not null references core.profiles(user_id) on delete cascade,
  joined_at timestamptz not null default now(),
  unique (chapter, alumnus)
);

create table if not exists engage.mentor_offers (
  alumnus uuid primary key references core.profiles(user_id) on delete cascade,
  domain_id uuid references core.org_units(id) on delete set null,
  capacity integer not null default 3,
  active boolean not null default true,
  conduct_accepted_at timestamptz not null default now()
);

create table if not exists engage.mentorships (
  id uuid primary key default gen_random_uuid(),
  mentor uuid not null references core.profiles(user_id) on delete cascade,
  student uuid not null references core.profiles(user_id) on delete cascade,
  starts_on date not null default current_date,
  ends_on date not null,
  status engage.mentorship_status not null default 'active',
  matched_by uuid references core.profiles(user_id),
  ended_at timestamptz,
  note text,
  created_at timestamptz not null default now(),
  unique (mentor, student)
);

create table if not exists engage.alumni_events (
  id uuid primary key default gen_random_uuid(),
  kind engage.event_kind not null,
  title text not null,
  description text,
  chapter_id uuid references engage.chapters(id) on delete set null,
  starts_at timestamptz not null,
  ends_at timestamptz,
  live_session_id uuid references learning.live_sessions(id) on delete set null,
  rsvp_required boolean not null default true,
  created_by uuid references core.profiles(user_id),
  created_at timestamptz not null default now()
);

create table if not exists engage.event_rsvps (
  id uuid primary key default gen_random_uuid(),
  event uuid not null references engage.alumni_events(id) on delete cascade,
  person uuid not null references core.profiles(user_id) on delete cascade,
  status engage.rsvp_status not null default 'going',
  created_at timestamptz not null default now(),
  unique (event, person)
);

-- Gifts are separate from fees and enter F's sponsor_funds (CF18).
create table if not exists engage.gifts (
  id uuid primary key default gen_random_uuid(),
  fund_id uuid references finance.sponsor_funds(id) on delete set null,
  donor uuid references core.profiles(user_id) on delete set null,
  donor_name text,
  donor_email text,
  amount numeric(12,2) not null check (amount > 0),
  currency character(3) not null default 'NGN',
  gateway text not null default 'paystack',
  gateway_ref text not null unique,
  status engage.gift_status not null default 'pending',
  anonymous boolean not null default false,
  report_consent boolean not null default false,
  receipt_document uuid references credentials.documents(id) on delete set null,
  created_at timestamptz not null default now(),
  confirmed_at timestamptz
);

create or replace function engage.activate_alumni(p_student uuid, p_certificate uuid)
returns void
language plpgsql
security definer
set search_path = engage, credentials, catalogue, core, audit, pg_temp
as $$
declare
  v_doc credentials.documents;
  v_programme uuid;
begin
  select * into v_doc from credentials.documents where id = p_certificate;
  if v_doc.id is null or v_doc.document_type <> 'certificate' or v_doc.status <> 'issued' then
    raise exception 'Only an issued certificate activates the alumni view (D51)' using errcode = '23514';
  end if;
  if v_doc.person_id <> p_student then
    raise exception 'The certificate belongs to its holder (D51)' using errcode = '42501';
  end if;

  select c.programme_id into v_programme
    from catalogue.cohorts c
    join catalogue.level_runs r on r.cohort_id = c.id
   where r.id = v_doc.level_run_id;

  insert into engage.alumni (student, certificate_id, programme_id)
  values (p_student, p_certificate, v_programme)
  on conflict (student) do update
    set certificate_id = coalesce(excluded.certificate_id, engage.alumni.certificate_id),
        programme_id = coalesce(excluded.programme_id, engage.alumni.programme_id),
        updated_at = now();

  perform audit.log('engage.alumni_activated', 'alumni', p_student::text, null,
                    jsonb_build_object('certificate', p_certificate));
  perform core.emit_event('engage.alumni_activated', 1, 'alumni', p_student,
    jsonb_build_object('certificate', p_certificate));
end;
$$;

-- A graduate becomes an alumnus automatically; the job makes that true for every
-- certificate issued before H existed (D51).
create or replace function engage.job_alumni_activation()
returns integer
language plpgsql
security definer
set search_path = engage, credentials, core, pg_temp
as $$
declare
  v_row record;
  v_count integer := 0;
begin
  for v_row in
    select d.person_id, d.id
      from credentials.documents d
     where d.document_type = 'certificate' and d.status = 'issued'
       and not exists (select 1 from engage.alumni a where a.student = d.person_id)
  loop
    perform engage.activate_alumni(v_row.person_id, v_row.id);
    v_count := v_count + 1;
  end loop;
  return v_count;
end;
$$;

create or replace function engage.alumni_of(p_person uuid)
returns engage.alumni
language plpgsql
security definer
set search_path = engage, pg_temp
as $$
declare
  v_row engage.alumni;
begin
  select * into v_row from engage.alumni where student = p_person;
  return v_row;
end;
$$;

create or replace function engage.set_consent(p_purpose engage.consent_purpose, p_granted boolean,
                                              p_note text default null)
returns void
language plpgsql
security definer
set search_path = engage, core, audit, pg_temp
as $$
declare
  v_actor uuid := core.current_actor();
begin
  if v_actor is null then
    raise exception 'Only the person records their own consent (CF6, D32)' using errcode = '42501';
  end if;

  insert into engage.consents (person, purpose, granted, withdrawn_at, note)
  values (v_actor, p_purpose, p_granted,
          case when p_granted then null else now() end, p_note);

  if p_purpose = 'directory' then
    update engage.alumni set directory_opt_in = p_granted, updated_at = now()
     where student = v_actor;
  elsif p_purpose = 'mentorship' then
    update engage.alumni set mentor_opt_in = p_granted, updated_at = now()
     where student = v_actor;
  end if;

  perform audit.log('engage.consent_recorded', 'consent', v_actor::text, null,
                    jsonb_build_object('purpose', p_purpose, 'granted', p_granted));
end;
$$;

create or replace function engage.has_consent(p_person uuid, p_purpose engage.consent_purpose)
returns boolean
language sql
stable
security definer
set search_path = engage, pg_temp
as $$
  select coalesce((select c.granted from engage.consents c
                    where c.person = p_person and c.purpose = p_purpose
                    order by c.seq desc limit 1), false);
$$;

create or replace function engage.alumni_view()
returns jsonb
language plpgsql
security definer
set search_path = engage, credentials, core, pg_temp
as $$
declare
  v_actor uuid := core.current_actor();
  v_alumni engage.alumni;
  v_docs jsonb;
  v_badges integer;
  v_code text;
  v_survey text;
begin
  if v_actor is null then
    raise exception 'Only a signed-in alumnus opens the alumni view (D51)' using errcode = '42501';
  end if;
  v_alumni := engage.alumni_of(v_actor);
  if v_alumni.student is null then
    raise exception 'This account is not an alumnus yet (D51)' using errcode = '23514';
  end if;

  select coalesce(jsonb_agg(jsonb_build_object('type', d.document_type, 'reference', d.reference,
                                               'status', d.status)), '[]'::jsonb)
    into v_docs
    from credentials.documents d
   where d.person_id = v_actor and d.document_type in ('certificate', 'transcript', 'level_statement');
  select count(*)::int into v_badges from credentials.badges b where b.student = v_actor;
  select code into v_code from engage.referral_codes where owner = v_actor;
  select s.survey_window::text into v_survey from engage.outcomes_surveys s
   where s.graduate = v_actor and s.status in ('pending', 'sent') order by s.due_on limit 1;

  return jsonb_build_object(
    'profile', (select jsonb_build_object('name', p.display_name, 'email', p.email)
                  from core.profiles p where p.user_id = v_actor),
    'programme', v_alumni.programme_id,
    'documents', v_docs,
    'badges', v_badges,
    'referral_code', v_code,
    'directory_opt_in', v_alumni.directory_opt_in,
    'mentor_opt_in', v_alumni.mentor_opt_in,
    'chapter', v_alumni.chapter_id,
    'outcomes_survey_due', v_survey);
end;
$$;

create or replace function engage.directory(p_country text default null)
returns table (name text, programme uuid, country text, chapter text)
language plpgsql
stable
security definer
set search_path = engage, core, pg_temp
as $$
begin
  if core.current_actor() is null then
    raise exception 'The alumni directory is for signed-in alumni (D32)' using errcode = '42501';
  end if;
  return query
    select p.display_name, a.programme_id, ch.country_code, ch.name
      from engage.alumni a
      join core.profiles p on p.user_id = a.student
      join engage.chapters ch on ch.id = a.chapter_id
     where engage.has_consent(a.student, 'directory')
       and (p_country is null or ch.country_code = p_country);
end;
$$;

create or replace function engage.create_chapter(p_kind engage.chapter_kind, p_name text,
                                                 p_country_code text default null,
                                                 p_state text default null)
returns uuid
language plpgsql
security definer
set search_path = engage, core, audit, pg_temp
as $$
declare
  v_id uuid;
begin
  if not (engage.is_comms_staff() or core.has_role('AdmissionOfficer')) then
    raise exception 'Only the Alumni and Communications Officer creates a chapter (CF18)'
      using errcode = '42501';
  end if;
  insert into engage.chapters (kind, name, country_code, state)
  values (p_kind, p_name, p_country_code, p_state)
  returning id into v_id;
  perform audit.log('engage.chapter_created', 'chapter', v_id::text, null,
                    jsonb_build_object('name', p_name));
  return v_id;
end;
$$;

create or replace function engage.approve_chapter(p_chapter uuid, p_coordinator uuid)
returns void
language plpgsql
security definer
set search_path = engage, core, audit, pg_temp
as $$
begin
  if not engage.is_comms_staff() then
    raise exception 'Only the Alumni and Communications Officer approves a chapter (CF18)'
      using errcode = '42501';
  end if;
  update engage.chapters
     set status = 'approved', coordinator = p_coordinator,
         approved_by = core.current_actor(), approved_at = now()
   where id = p_chapter;
  if not found then
    raise exception 'Unknown chapter % (CF18)', p_chapter using errcode = '23503';
  end if;
  perform audit.log('engage.chapter_approved', 'chapter', p_chapter::text, null,
                    jsonb_build_object('coordinator', p_coordinator));
end;
$$;

create or replace function engage.join_chapter(p_chapter uuid)
returns void
language plpgsql
security definer
set search_path = engage, core, audit, pg_temp
as $$
declare
  v_actor uuid := core.current_actor();
  v_status engage.chapter_status;
begin
  if v_actor is null then
    raise exception 'Only an alumnus joins a chapter (CF18)' using errcode = '42501';
  end if;
  select status into v_status from engage.chapters where id = p_chapter;
  if v_status is null then
    raise exception 'Unknown chapter % (CF18)', p_chapter using errcode = '23503';
  end if;
  if v_status <> 'approved' then
    raise exception 'A chapter opens after the Alumni and Communications Officer approves it (CF18)'
      using errcode = '23514';
  end if;
  insert into engage.chapter_members (chapter, alumnus) values (p_chapter, v_actor)
  on conflict (chapter, alumnus) do nothing;
  update engage.alumni set chapter_id = p_chapter, updated_at = now() where student = v_actor;
  perform audit.log('engage.chapter_joined', 'chapter', p_chapter::text, null, null);
end;
$$;

create or replace function engage.mentor_opt_in(p_domain uuid default null, p_capacity integer default 3)
returns void
language plpgsql
security definer
set search_path = engage, core, audit, pg_temp
as $$
declare
  v_actor uuid := core.current_actor();
  v_alumni engage.alumni;
begin
  if v_actor is not null then
    v_alumni := engage.alumni_of(v_actor);
  end if;
  if v_alumni.student is null then
    raise exception 'Only an alumnus mentors (CF18)' using errcode = '42501';
  end if;
  if p_capacity < 1 or p_capacity > 3 then
    raise exception 'A mentor takes at most 3 students (CF18)' using errcode = '23514';
  end if;
  insert into engage.mentor_offers (alumnus, domain_id, capacity)
  values (v_actor, p_domain, p_capacity)
  on conflict (alumnus) do update
    set domain_id = excluded.domain_id, capacity = excluded.capacity, active = true;
  update engage.alumni set mentor_opt_in = true, updated_at = now() where student = v_actor;
  perform engage.set_consent('mentorship', true, 'mentor opt-in');
  perform audit.log('engage.mentor_opted_in', 'alumni', v_actor::text, null,
                    jsonb_build_object('capacity', p_capacity));
end;
$$;

-- Mentors are unpaid and never mark; the Career Services Officer matches them (CF18).
create or replace function engage.match_mentor(p_student uuid, p_mentor uuid)
returns uuid
language plpgsql
security definer
set search_path = engage, core, audit, pg_temp
as $$
declare
  v_active integer;
  v_cap integer;
  v_weeks integer := coalesce(core.get_setting_int('engage.mentorship_weeks'), 12);
  v_id uuid;
begin
  if not engage.is_career_staff() then
    raise exception 'Only the Career Services Officer matches a mentor (CF18)' using errcode = '42501';
  end if;
  if not exists (select 1 from engage.mentor_offers m where m.alumnus = p_mentor and m.active) then
    raise exception 'The alumnus has not opted in to mentor (CF18)' using errcode = '23514';
  end if;
  select capacity into v_cap from engage.mentor_offers where alumnus = p_mentor;
  select count(*)::int into v_active from engage.mentorships
   where mentor = p_mentor and status = 'active';
  if v_active >= v_cap then
    raise exception 'A mentor takes at most % students (CF18)', v_cap using errcode = '23514';
  end if;
  if exists (select 1 from engage.mentorships where student = p_student and status = 'active') then
    raise exception 'A student has one mentor at a time (CF18)' using errcode = '23514';
  end if;

  insert into engage.mentorships (mentor, student, starts_on, ends_on, matched_by)
  values (p_mentor, p_student, current_date, current_date + (v_weeks * 7), core.current_actor())
  returning id into v_id;

  perform audit.log('engage.mentorship_matched', 'mentorship', v_id::text, null,
                    jsonb_build_object('mentor', p_mentor, 'student', p_student));
  perform core.emit_event('engage.mentorship_matched', 1, 'mentorship', v_id,
    jsonb_build_object('mentor', p_mentor, 'student', p_student));
  return v_id;
end;
$$;

create or replace function engage.end_mentorship(p_mentorship uuid, p_status engage.mentorship_status default 'completed')
returns void
language plpgsql
security definer
set search_path = engage, core, audit, pg_temp
as $$
declare
  v_row engage.mentorships;
begin
  select * into v_row from engage.mentorships where id = p_mentorship for update;
  if v_row.id is null then
    raise exception 'Unknown mentorship % (CF18)', p_mentorship using errcode = '23503';
  end if;
  if not (engage.is_career_staff() or core.current_actor() in (v_row.mentor, v_row.student)) then
    raise exception 'Only the pair or Career Services ends a mentorship (CF18)' using errcode = '42501';
  end if;
  update engage.mentorships
     set status = p_status, ended_at = now()
   where id = p_mentorship;
  perform audit.log('engage.mentorship_ended', 'mentorship', p_mentorship::text, null,
                    jsonb_build_object('status', p_status));
end;
$$;

create or replace function engage.create_alumni_event(
  p_kind engage.event_kind,
  p_title text,
  p_starts_at timestamptz,
  p_minutes integer default 60,
  p_chapter uuid default null,
  p_description text default null
)
returns uuid
language plpgsql
security definer
set search_path = engage, core, audit, pg_temp
as $$
declare
  v_id uuid;
begin
  if not engage.is_comms_staff() then
    raise exception 'Only the Alumni and Communications Officer creates an event (CF18)'
      using errcode = '42501';
  end if;
  insert into engage.alumni_events (kind, title, description, chapter_id, starts_at, ends_at, created_by)
  values (p_kind, p_title, p_description, p_chapter, p_starts_at,
          p_starts_at + make_interval(mins => p_minutes), core.current_actor())
  returning id into v_id;
  perform audit.log('engage.event_created', 'event', v_id::text, null,
                    jsonb_build_object('kind', p_kind));
  return v_id;
end;
$$;

create or replace function engage.rsvp_event(p_event uuid, p_status engage.rsvp_status default 'going')
returns void
language plpgsql
security definer
set search_path = engage, core, audit, pg_temp
as $$
declare
  v_actor uuid := core.current_actor();
begin
  if v_actor is null then
    raise exception 'Only a signed-in person answers an invitation (CF18)' using errcode = '42501';
  end if;
  insert into engage.event_rsvps (event, person, status)
  values (p_event, v_actor, p_status)
  on conflict (event, person) do update set status = excluded.status;
  perform audit.log('engage.rsvp', 'event', p_event::text, null, jsonb_build_object('status', p_status));
end;
$$;

create or replace function engage.record_gift(
  p_amount numeric,
  p_gateway_ref text,
  p_fund uuid default null,
  p_donor_email text default null,
  p_donor_name text default null,
  p_anonymous boolean default false,
  p_report_consent boolean default false
)
returns uuid
language plpgsql
security definer
set search_path = engage, core, audit, pg_temp
as $$
declare
  v_actor uuid := core.current_actor();
  v_id uuid;
begin
  insert into engage.gifts (fund_id, donor, donor_name, donor_email, amount, gateway_ref,
                            anonymous, report_consent)
  values (p_fund, v_actor, p_donor_name, p_donor_email, p_amount, p_gateway_ref,
          p_anonymous, p_report_consent)
  returning id into v_id;
  perform audit.log('engage.gift_recorded', 'gift', v_id::text, null,
                    jsonb_build_object('amount', p_amount, 'fund', p_fund));
  return v_id;
end;
$$;

-- A confirmed gift enters F's sponsor_funds as a funding source; it never touches fees.
create or replace function engage.confirm_gift(p_gift uuid, p_fund_name text default 'Alumni scholarship fund')
returns uuid
language plpgsql
security definer
set search_path = engage, finance, core, audit, pg_temp
as $$
declare
  v_row engage.gifts;
  v_fund uuid;
begin
  if not (engage.is_comms_staff() or core.has_any_role(array['FinanceOfficer', 'SuperAdmin']::core.role_type[])) then
    raise exception 'Only the Alumni and Communications Officer or Finance confirms a gift (CF18)'
      using errcode = '42501';
  end if;
  select * into v_row from engage.gifts where id = p_gift for update;
  if v_row.id is null then
    raise exception 'Unknown gift % (CF18)', p_gift using errcode = '23503';
  end if;
  if v_row.status = 'confirmed' then
    return v_row.fund_id;
  end if;

  v_fund := finance.add_sponsor_fund('gift', coalesce(p_fund_name, 'Alumni scholarship fund'), v_row.amount);
  update engage.gifts set status = 'confirmed', confirmed_at = now(), fund_id = v_fund
   where id = p_gift;

  perform audit.log('engage.gift_confirmed', 'gift', p_gift::text, null,
                    jsonb_build_object('fund', v_fund, 'amount', v_row.amount));
  perform core.emit_event('engage.gift_confirmed', 1, 'gift', p_gift,
    jsonb_build_object('fund', v_fund, 'amount', v_row.amount));
  return v_fund;
end;
$$;

-- A donor sees results only where each student consented (CF18).
create or replace function engage.donor_report(p_fund uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = engage, finance, assessment, core, pg_temp
as $$
declare
  v_recipients jsonb;
begin
  if not (engage.is_comms_staff() or core.has_any_role(array['FinanceOfficer', 'SuperAdmin']::core.role_type[])) then
    raise exception 'Only the Alumni and Communications Officer or Finance reads a donor report (CF18)'
      using errcode = '42501';
  end if;
  select coalesce(jsonb_agg(jsonb_build_object('name', p.display_name, 'result', r.result)), '[]'::jsonb)
    into v_recipients
    from assessment.results r
    join core.profiles p on p.user_id = r.student_id
   where engage.has_consent(r.student_id, 'donor_report');
  return jsonb_build_object('fund', p_fund, 'recipients', v_recipients);
end;
$$;

do $idem$ begin
  alter table engage.alumni
    add constraint alumni_chapter_fkey foreign key (chapter_id)
    references engage.chapters(id) on delete set null;
exception when duplicate_object then null; end $idem$;
