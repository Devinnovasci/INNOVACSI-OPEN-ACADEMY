-- H2: employers, the directory, opportunities and the portfolios a student chose to
-- share, item by item (CF11, §17). Every employer view is logged and visible to the student.

create table if not exists engage.employers (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  type engage.employer_type not null,
  website text,
  country_code text,
  contact_name text not null,
  contact_email text not null,
  user_id uuid references core.profiles(user_id) on delete set null,
  status engage.employer_status not null default 'registered',
  terms_accepted_at timestamptz,
  verified_by uuid references core.profiles(user_id),
  verified_at timestamptz,
  notes text,
  created_at timestamptz not null default now()
);
create unique index if not exists employers_contact_key on engage.employers (lower(contact_email));

create table if not exists engage.opportunities (
  id uuid primary key default gen_random_uuid(),
  employer uuid not null references engage.employers(id) on delete cascade,
  kind engage.opportunity_kind not null,
  title text not null,
  description text not null,
  location text,
  remote boolean not null default false,
  closes_on date,
  status engage.opportunity_status not null default 'submitted',
  reviewed_by uuid references core.profiles(user_id),
  reviewed_at timestamptz,
  review_note text,
  published_at timestamptz,
  created_by uuid references core.profiles(user_id),
  created_at timestamptz not null default now()
);

create table if not exists engage.opportunity_applications (
  id uuid primary key default gen_random_uuid(),
  opportunity uuid not null references engage.opportunities(id) on delete cascade,
  student uuid not null references core.profiles(user_id) on delete cascade,
  status engage.opportunity_application_status not null default 'applied',
  note text,
  applied_at timestamptz not null default now(),
  unique (opportunity, student)
);

-- The employer-level grant; the items themselves come from the student's own
-- per-item consent in G (CF6).
create table if not exists engage.portfolio_shares (
  id uuid primary key default gen_random_uuid(),
  student uuid not null references core.profiles(user_id) on delete cascade,
  employer uuid not null references engage.employers(id) on delete cascade,
  contact_allowed boolean not null default false,
  granted_at timestamptz not null default now(),
  revoked_at timestamptz,
  purged_at timestamptz,
  unique (student, employer)
);

create table if not exists engage.portfolio_views (
  id uuid primary key default gen_random_uuid(),
  employer uuid not null references engage.employers(id) on delete cascade,
  student uuid not null references core.profiles(user_id) on delete cascade,
  item_id uuid,
  viewed_at timestamptz not null default now()
);

create table if not exists engage.portfolio_reviews (
  id uuid primary key default gen_random_uuid(),
  project uuid not null references assessment.projects(id) on delete cascade,
  student uuid not null references core.profiles(user_id) on delete cascade,
  officer uuid references core.profiles(user_id),
  state engage.review_state not null default 'queued',
  feedback text,
  reviewed_at timestamptz,
  created_at timestamptz not null default now(),
  unique (project)
);

create table if not exists engage.guest_sessions (
  id uuid primary key default gen_random_uuid(),
  employer uuid references engage.employers(id) on delete set null,
  alumnus uuid references core.profiles(user_id) on delete set null,
  title text not null,
  description text,
  starts_at timestamptz not null,
  ends_at timestamptz,
  level_run_id uuid references catalogue.level_runs(id) on delete set null,
  delivery_id uuid references learning.deliveries(id) on delete set null,
  live_session_id uuid references learning.live_sessions(id) on delete set null,
  status engage.guest_session_status not null default 'scheduled',
  created_by uuid references core.profiles(user_id),
  created_at timestamptz not null default now()
);

create table if not exists engage.reference_requests (
  id uuid primary key default gen_random_uuid(),
  student uuid not null references core.profiles(user_id) on delete cascade,
  purpose text not null,
  status engage.reference_status not null default 'requested',
  assigned_to uuid references core.profiles(user_id),
  document_id uuid references credentials.documents(id) on delete set null,
  note text,
  requested_at timestamptz not null default now(),
  decided_at timestamptz
);

create or replace function engage.is_employer_of(p_employer uuid)
returns boolean
language sql
stable
security definer
set search_path = engage, core, pg_temp
as $$
  select exists (select 1 from engage.employers e
                  where e.id = p_employer and e.user_id = core.current_actor());
$$;

create or replace function engage.register_employer(
  p_name text,
  p_type engage.employer_type,
  p_contact_name text,
  p_contact_email text,
  p_website text default null,
  p_country_code text default null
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
  insert into engage.employers (name, type, contact_name, contact_email, website, country_code,
                                user_id, terms_accepted_at)
  values (p_name, p_type, p_contact_name, lower(p_contact_email), p_website, p_country_code,
          coalesce(v_actor, (select p.user_id from core.profiles p
                              where lower(p.email) = lower(p_contact_email))),
          now())
  returning id into v_id;

  perform audit.log('engage.employer_registered', 'employer', v_id::text, null,
                    jsonb_build_object('name', p_name, 'type', p_type));
  return v_id;
end;
$$;

create or replace function engage.verify_employer(p_employer uuid, p_approve boolean, p_note text default null)
returns void
language plpgsql
security definer
set search_path = engage, core, audit, pg_temp
as $$
declare
  v_row engage.employers;
begin
  if not engage.is_career_staff() then
    raise exception 'Only the Career Services Officer verifies an employer (CF11)' using errcode = '42501';
  end if;
  select * into v_row from engage.employers where id = p_employer for update;
  if v_row.id is null then
    raise exception 'Unknown employer % (CF11)', p_employer using errcode = '23503';
  end if;

  update engage.employers
     set status = case when p_approve then 'verified'::engage.employer_status
                       else 'suspended'::engage.employer_status end,
         verified_by = core.current_actor(),
         verified_at = now(),
         notes = coalesce(p_note, notes)
   where id = p_employer;

  perform audit.log('engage.employer_verified', 'employer', p_employer::text, null,
                    jsonb_build_object('approved', p_approve));
  perform core.emit_event('engage.employer_verified', 1, 'employer', p_employer,
    jsonb_build_object('approved', p_approve));
end;
$$;

create or replace function engage.post_opportunity(
  p_employer uuid,
  p_kind engage.opportunity_kind,
  p_title text,
  p_description text,
  p_location text default null,
  p_remote boolean default false,
  p_closes_on date default null
)
returns uuid
language plpgsql
security definer
set search_path = engage, core, audit, pg_temp
as $$
declare
  v_id uuid;
begin
  if not (engage.is_employer_of(p_employer) or engage.is_career_staff()) then
    raise exception 'Only a verified employer posts an opportunity (CF11)' using errcode = '42501';
  end if;
  if not exists (select 1 from engage.employers e where e.id = p_employer and e.status = 'verified') then
    raise exception 'The employer is not verified yet (CF11)' using errcode = '23514';
  end if;

  insert into engage.opportunities (employer, kind, title, description, location, remote,
                                    closes_on, created_by)
  values (p_employer, p_kind, p_title, p_description, p_location, p_remote, p_closes_on,
          core.current_actor())
  returning id into v_id;

  perform audit.log('engage.opportunity_posted', 'opportunity', v_id::text, null,
                    jsonb_build_object('employer', p_employer, 'kind', p_kind));
  return v_id;
end;
$$;

-- A posting shows only after the Career Services Officer has reviewed it (CF11).
create or replace function engage.review_opportunity(p_opportunity uuid, p_approve boolean,
                                                     p_note text default null)
returns void
language plpgsql
security definer
set search_path = engage, core, audit, pg_temp
as $$
declare
  v_row engage.opportunities;
begin
  if not engage.is_career_staff() then
    raise exception 'Only the Career Services Officer reviews a posting (CF11)' using errcode = '42501';
  end if;
  select * into v_row from engage.opportunities where id = p_opportunity for update;
  if v_row.id is null then
    raise exception 'Unknown opportunity % (CF11)', p_opportunity using errcode = '23503';
  end if;
  if v_row.status = 'closed' then
    raise exception 'A closed posting cannot be reviewed (CF11)' using errcode = '23514';
  end if;

  update engage.opportunities
     set status = case when p_approve then 'approved'::engage.opportunity_status
                       else 'rejected'::engage.opportunity_status end,
         reviewed_by = core.current_actor(),
         reviewed_at = now(),
         review_note = p_note,
         published_at = case when p_approve then now() else null end
   where id = p_opportunity;

  perform audit.log('engage.opportunity_reviewed', 'opportunity', p_opportunity::text, null,
                    jsonb_build_object('approved', p_approve));
  perform core.emit_event('engage.opportunity_reviewed', 1, 'opportunity', p_opportunity,
    jsonb_build_object('approved', p_approve));
end;
$$;

create or replace function engage.close_opportunity(p_opportunity uuid)
returns void
language plpgsql
security definer
set search_path = engage, core, audit, pg_temp
as $$
declare
  v_row engage.opportunities;
begin
  select * into v_row from engage.opportunities where id = p_opportunity for update;
  if v_row.id is null then
    raise exception 'Unknown opportunity % (CF11)', p_opportunity using errcode = '23503';
  end if;
  if not (engage.is_employer_of(v_row.employer) or engage.is_career_staff()) then
    raise exception 'Only the employer or Career Services closes a posting (CF11)' using errcode = '42501';
  end if;
  update engage.opportunities set status = 'closed' where id = p_opportunity;
  perform audit.log('engage.opportunity_closed', 'opportunity', p_opportunity::text, null, null);
end;
$$;

create or replace function engage.apply_to_opportunity(p_opportunity uuid, p_note text default null)
returns uuid
language plpgsql
security definer
set search_path = engage, core, audit, pg_temp
as $$
declare
  v_actor uuid := core.current_actor();
  v_row engage.opportunities;
  v_id uuid;
begin
  if v_actor is null then
    raise exception 'Only a student applies to an opportunity (CF11)' using errcode = '42501';
  end if;
  select * into v_row from engage.opportunities where id = p_opportunity;
  if v_row.id is null then
    raise exception 'Unknown opportunity % (CF11)', p_opportunity using errcode = '23503';
  end if;
  if v_row.status <> 'approved' then
    raise exception 'A posting opens for applications after its review (CF11)' using errcode = '23514';
  end if;
  if v_row.closes_on is not null and v_row.closes_on < current_date then
    raise exception 'This posting has closed (CF11)' using errcode = '23514';
  end if;

  insert into engage.opportunity_applications (opportunity, student, note)
  values (p_opportunity, v_actor, p_note)
  on conflict (opportunity, student) do update set note = excluded.note
  returning id into v_id;

  perform audit.log('engage.opportunity_applied', 'opportunity_application', v_id::text, null,
                    jsonb_build_object('opportunity', p_opportunity));
  return v_id;
end;
$$;

create or replace function engage.share_portfolio(p_employer uuid, p_contact_allowed boolean default false)
returns uuid
language plpgsql
security definer
set search_path = engage, core, audit, pg_temp
as $$
declare
  v_actor uuid := core.current_actor();
  v_id uuid;
begin
  if v_actor is null then
    raise exception 'Only the student shares their portfolio (CF6, CF11)' using errcode = '42501';
  end if;
  if not exists (select 1 from engage.employers e where e.id = p_employer and e.status = 'verified') then
    raise exception 'Only a verified employer receives a shared portfolio (CF11)' using errcode = '23514';
  end if;

  insert into engage.portfolio_shares (student, employer, contact_allowed)
  values (v_actor, p_employer, p_contact_allowed)
  on conflict (student, employer) do update
    set revoked_at = null, purged_at = null, contact_allowed = excluded.contact_allowed,
        granted_at = now()
  returning id into v_id;

  perform audit.log('engage.portfolio_shared', 'employer', p_employer::text, null,
                    jsonb_build_object('share', v_id, 'contact_allowed', p_contact_allowed));
  return v_id;
end;
$$;

create or replace function engage.revoke_portfolio_share(p_share uuid)
returns void
language plpgsql
security definer
set search_path = engage, core, audit, pg_temp
as $$
declare
  v_row engage.portfolio_shares;
begin
  select * into v_row from engage.portfolio_shares where id = p_share for update;
  if v_row.id is null then
    raise exception 'Unknown share % (CF6)', p_share using errcode = '23503';
  end if;
  if v_row.student <> core.current_actor() then
    raise exception 'Only the student revokes their own share (CF6)' using errcode = '42501';
  end if;
  update engage.portfolio_shares set revoked_at = now() where id = p_share;
  perform audit.log('engage.portfolio_revoked', 'share', p_share::text, null, null);
  perform core.emit_event('engage.portfolio_revoked', 1, 'share', p_share,
    jsonb_build_object('employer', v_row.employer));
end;
$$;

-- What an employer may see: only items the student shared for the employer purpose,
-- and contact details only where the student allowed them. Every item view is logged.
create or replace function engage.employer_portfolio(p_employer uuid, p_student uuid)
returns jsonb
language plpgsql
security definer
set search_path = engage, credentials, core, pg_temp
as $$
declare
  v_share engage.portfolio_shares;
  v_items jsonb;
  v_contact jsonb;
begin
  if not (engage.is_employer_of(p_employer) or engage.is_career_staff()) then
    raise exception 'Only the employer or Career Services reads a shared portfolio (CF11)'
      using errcode = '42501';
  end if;

  select * into v_share from engage.portfolio_shares
   where employer = p_employer and student = p_student and revoked_at is null;
  if v_share.id is null then
    raise exception 'The student has not shared a portfolio with this employer (CF11)'
      using errcode = '23514';
  end if;

  select coalesce(jsonb_agg(jsonb_build_object('item', i.item_id, 'title', i.title,
                                               'licence', i.repo_licence)), '[]'::jsonb)
    into v_items
    from credentials.public_portfolio(p_student) i
   where 'employer' = any (i.purposes);

  insert into engage.portfolio_views (employer, student, item_id)
  select p_employer, p_student, (x ->> 'item')::uuid
    from jsonb_array_elements(v_items) x;

  if v_share.contact_allowed then
    select jsonb_build_object('name', p.display_name, 'email', p.email)
      into v_contact from core.profiles p where p.user_id = p_student;
  else
    v_contact := 'null'::jsonb;
  end if;

  return jsonb_build_object('student', p_student, 'items', v_items, 'contact', v_contact);
end;
$$;

create or replace function engage.review_portfolio(p_project uuid, p_state engage.review_state,
                                                   p_feedback text default null)
returns uuid
language plpgsql
security definer
set search_path = engage, assessment, core, audit, pg_temp
as $$
declare
  v_student uuid;
  v_id uuid;
begin
  if not engage.is_career_staff() then
    raise exception 'Only the Career Services Officer reviews a portfolio (CF11, D24)'
      using errcode = '42501';
  end if;
  select pr.student_id into v_student from assessment.projects pr where pr.id = p_project;
  if v_student is null then
    raise exception 'Unknown project % (CF11)', p_project using errcode = '23503';
  end if;

  insert into engage.portfolio_reviews (project, student, officer, state, feedback, reviewed_at)
  values (p_project, v_student, core.current_actor(), p_state, p_feedback,
          case when p_state = 'reviewed' then now() end)
  on conflict (project) do update
    set state = excluded.state, feedback = excluded.feedback,
        officer = excluded.officer, reviewed_at = excluded.reviewed_at
  returning id into v_id;

  perform audit.log('engage.portfolio_reviewed', 'project', p_project::text, null,
                    jsonb_build_object('state', p_state));
  perform core.emit_event('engage.portfolio_reviewed', 1, 'project', p_project,
    jsonb_build_object('state', p_state));
  return v_id;
end;
$$;

create or replace function engage.schedule_guest_session(
  p_title text,
  p_starts_at timestamptz,
  p_minutes integer default 60,
  p_employer uuid default null,
  p_alumnus uuid default null,
  p_level_run uuid default null,
  p_delivery uuid default null,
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
  if not engage.is_career_staff() then
    raise exception 'Only the Career Services Officer schedules a guest session (CF11)'
      using errcode = '42501';
  end if;
  if p_employer is null and p_alumnus is null then
    raise exception 'A guest session names its speaker (CF11)' using errcode = '23514';
  end if;

  insert into engage.guest_sessions (employer, alumnus, title, description, starts_at, ends_at,
                                     level_run_id, delivery_id, created_by)
  values (p_employer, p_alumnus, p_title, p_description, p_starts_at,
          p_starts_at + make_interval(mins => p_minutes), p_level_run, p_delivery,
          core.current_actor())
  returning id into v_id;

  perform audit.log('engage.guest_session_scheduled', 'guest_session', v_id::text, null,
                    jsonb_build_object('employer', p_employer, 'alumnus', p_alumnus));
  return v_id;
end;
$$;

-- Reference letters are requested through Career Services and signed by a
-- Programme Lead in G (CF11, §13).
create or replace function engage.request_reference(p_purpose text)
returns uuid
language plpgsql
security definer
set search_path = engage, core, audit, pg_temp
as $$
declare
  v_actor uuid := core.current_actor();
  v_id uuid;
begin
  if v_actor is null then
    raise exception 'Only a signed-in student requests a reference (CF11)' using errcode = '42501';
  end if;
  insert into engage.reference_requests (student, purpose)
  values (v_actor, p_purpose)
  returning id into v_id;

  perform audit.log('engage.reference_requested', 'reference', v_id::text, null,
                    jsonb_build_object('purpose', p_purpose));
  return v_id;
end;
$$;

create or replace function engage.assign_reference(p_request uuid, p_lead uuid)
returns void
language plpgsql
security definer
set search_path = engage, core, audit, pg_temp
as $$
declare
  v_row engage.reference_requests;
begin
  if not engage.is_career_staff() then
    raise exception 'Only Career Services assigns a reference request (CF11)' using errcode = '42501';
  end if;
  select * into v_row from engage.reference_requests where id = p_request for update;
  if v_row.id is null then
    raise exception 'Unknown reference request % (CF11)', p_request using errcode = '23503';
  end if;
  if v_row.status <> 'requested' then
    raise exception 'This request is already decided (CF11)' using errcode = '23514';
  end if;
  update engage.reference_requests
     set status = 'assigned', assigned_to = p_lead
   where id = p_request;
  perform audit.log('engage.reference_assigned', 'reference', p_request::text, null,
                    jsonb_build_object('lead', p_lead));
end;
$$;

create or replace function engage.complete_reference(p_request uuid, p_document uuid)
returns void
language plpgsql
security definer
set search_path = engage, credentials, core, audit, pg_temp
as $$
declare
  v_row engage.reference_requests;
  v_doc credentials.documents;
begin
  select * into v_row from engage.reference_requests where id = p_request for update;
  if v_row.id is null then
    raise exception 'Unknown reference request % (CF11)', p_request using errcode = '23503';
  end if;
  select * into v_doc from credentials.documents where id = p_document;
  if v_doc.id is null or v_doc.document_type <> 'reference_letter'
     or v_doc.person_id <> v_row.student then
    raise exception 'A reference request is completed by the student''s reference letter (CF11)'
      using errcode = '23514';
  end if;
  update engage.reference_requests
     set status = 'issued', document_id = p_document, decided_at = now()
   where id = p_request;
  perform audit.log('engage.reference_issued', 'reference', p_request::text, null,
                    jsonb_build_object('document', p_document));
end;
$$;
