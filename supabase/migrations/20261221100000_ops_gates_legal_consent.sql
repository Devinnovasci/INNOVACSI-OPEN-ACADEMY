-- Group K, part 1: launch gates, versioned legal pages with an acceptance log, and the consent
-- service (K §6, §12; Master §19, §22, D71). Everything here is data with an owner and a date.
do $idem$ begin
  create type ops.consent_purpose as enum (
    'marketing', 'alumni_directory', 'voice_or_video', 'face_check', 'portfolio_sharing',
    'grade_display', 'sponsor_result_sharing', 'at_risk_analytics', 'employer_contact', 'outcomes_report');
exception when duplicate_object then null; end $idem$;

-- ---------------------------------------------------------------- launch gates (K §6, §22)
create table if not exists ops.gates (
  code text primary key,
  name text not null,
  step text not null,
  owner text not null,
  due_on date,
  interim_rule text not null,
  sort_order integer not null default 100,
  requested_at timestamptz,
  requested_by uuid,
  evidence_ref text,
  passed_at timestamptz,
  passed_by uuid,
  note text
);

comment on table ops.gates is
  'L1, L3-L9 and W1-W2 as data. A gate passes only when one of the Academic Director or the Founder asks and the other confirms (K §6).';

alter table ops.gates enable row level security;
drop policy if exists gates_read on ops.gates;
create policy gates_read on ops.gates for select to authenticated using (true);

create or replace function ops.gate_passed(p_code text)
returns boolean
language sql
stable
security definer
set search_path = ops, pg_temp
as $$
  select coalesce((select passed_at is not null from ops.gates where code = p_code), false);
$$;

create or replace function ops.request_gate(p_code text, p_evidence text)
returns void
language plpgsql
security definer
set search_path = ops, core, audit, pg_temp
as $$
declare
  v_actor uuid := core.current_actor();
begin
  if v_actor is null or not (core.has_role('AcademicDirector') or core.has_role('SuperAdmin')) then
    raise exception 'A gate is asked for by the Academic Director or the Founder (K §6)'
      using errcode = '42501';
  end if;
  if not exists (select 1 from ops.gates where code = p_code) then
    raise exception 'Unknown gate %', p_code using errcode = '23503';
  end if;

  update ops.gates
     set requested_at = now(), requested_by = v_actor, evidence_ref = p_evidence
   where code = p_code;

  perform audit.log('gate.requested', 'gate', p_code, null,
                    jsonb_build_object('evidence', p_evidence));
end;
$$;

create or replace function ops.approve_gate(p_code text, p_evidence text default null)
returns void
language plpgsql
security definer
set search_path = ops, core, audit, pg_temp
as $$
declare
  v_actor uuid := core.current_actor();
  v_requested_by uuid;
begin
  select requested_by into v_requested_by from ops.gates where code = p_code;
  if not found then
    raise exception 'Unknown gate %', p_code using errcode = '23503';
  end if;
  if v_requested_by is null then
    raise exception 'Gate % has not been asked for (K §6)', p_code using errcode = '23514';
  end if;
  if v_actor = v_requested_by then
    raise exception 'The person who asks for a gate cannot confirm it (K §6)' using errcode = '42501';
  end if;
  if not (core.has_role('AcademicDirector') or core.has_role('SuperAdmin')) then
    raise exception 'A gate is confirmed by the Academic Director or the Founder (K §6)'
      using errcode = '42501';
  end if;

  update ops.gates
     set passed_at = now(), passed_by = v_actor, evidence_ref = coalesce(p_evidence, evidence_ref)
   where code = p_code;

  perform audit.log('gate.passed', 'gate', p_code, null, jsonb_build_object('evidence', p_evidence));
end;
$$;

create or replace function ops.gate_status()
returns table (code text, name text, passed boolean, due_on date, interim_rule text)
language sql
stable
security definer
set search_path = ops, pg_temp
as $$
  select g.code, g.name, g.passed_at is not null, g.due_on, g.interim_rule
    from ops.gates g
   order by g.sort_order;
$$;

-- The opening rule of §22, read by every surface that could let a person through.
create or replace function ops.gates_open(p_codes text[])
returns boolean
language sql
stable
security definer
set search_path = ops, pg_temp
as $$
  select not exists (
    select 1 from unnest(p_codes) as wanted (code)
     where not exists (
       select 1 from ops.gates g where g.code = wanted.code and g.passed_at is not null));
$$;

create or replace function ops.applications_open()
returns boolean
language sql stable security definer set search_path = ops, pg_temp
as $$ select ops.gates_open(array['L1', 'L3', 'L5', 'L6', 'L7', 'L8a', 'L9', 'W1']); $$;

create or replace function ops.offers_open()
returns boolean
language sql stable security definer set search_path = ops, pg_temp
as $$ select ops.applications_open() and ops.gate_passed('L8c'); $$;

create or replace function ops.real_data_allowed()
returns boolean
language sql stable security definer set search_path = ops, pg_temp
as $$ select ops.gate_passed('L3'); $$;

create or replace function ops.proctoring_allowed()
returns boolean
language sql stable security definer set search_path = ops, pg_temp
as $$ select ops.gate_passed('L3') and ops.gate_passed('L8b'); $$;

create or replace function ops.payouts_allowed()
returns boolean
language sql stable security definer set search_path = ops, pg_temp
as $$ select ops.gate_passed('L4'); $$;

create or replace function ops.foreign_payment_allowed()
returns boolean
language sql stable security definer set search_path = ops, pg_temp
as $$ select ops.gate_passed('L7'); $$;

create or replace function ops.ai_video_allowed()
returns boolean
language sql stable security definer set search_path = ops, pg_temp
as $$ select ops.gate_passed('L3') and ops.gate_passed('L8e'); $$;

create or replace function ops.registration_number_visible()
returns boolean
language sql stable security definer set search_path = ops, pg_temp
as $$ select ops.gate_passed('L1'); $$;

create or replace function ops.assert_applications_open()
returns void
language plpgsql stable security definer set search_path = ops, pg_temp
as $$
begin
  if not ops.applications_open() then
    raise exception 'Applications are closed until the launch gates pass (§22)' using errcode = '42501';
  end if;
end;
$$;

-- ---------------------------------------------------------------- legal pages (K §12)
create table if not exists ops.legal_documents (
  code text primary key,
  title text not null,
  owner_role core.role_type not null,
  requires_acceptance boolean not null default true,
  sort_order integer not null default 100
);

create table if not exists ops.legal_versions (
  id uuid primary key default gen_random_uuid(),
  document_code text not null references ops.legal_documents (code) on delete cascade,
  version integer not null,
  summary text not null,
  body_md text not null,
  published_at timestamptz not null default now(),
  published_by uuid,
  unique (document_code, version)
);

create table if not exists ops.legal_acceptances (
  id uuid primary key default gen_random_uuid(),
  person uuid not null,
  document_code text not null references ops.legal_documents (code) on delete cascade,
  version integer not null,
  accepted_at timestamptz not null default now(),
  channel text not null default 'portal',
  unique (person, document_code, version)
);

alter table ops.legal_documents enable row level security;
alter table ops.legal_versions enable row level security;
alter table ops.legal_acceptances enable row level security;

drop policy if exists legal_documents_read on ops.legal_documents;
create policy legal_documents_read on ops.legal_documents for select to anon, authenticated using (true);
drop policy if exists legal_versions_read on ops.legal_versions;
create policy legal_versions_read on ops.legal_versions for select to anon, authenticated using (true);
drop policy if exists legal_acceptances_read on ops.legal_acceptances;
create policy legal_acceptances_read on ops.legal_acceptances for select to authenticated
  using (person = core.current_actor()
         or core.has_any_role(array['DataProtectionOfficer', 'SuperAdmin']::core.role_type[]));

create or replace function ops.current_legal_version(p_code text)
returns integer
language sql
stable
security definer
set search_path = ops, pg_temp
as $$
  select max(version) from ops.legal_versions where document_code = p_code;
$$;

-- The pages a person still has to accept, so no surface can let them past a changed page.
create or replace function ops.pending_legal(p_person uuid default core.current_actor())
returns table (code text, title text, version integer)
language sql
stable
security definer
set search_path = ops, pg_temp
as $$
  select d.code, d.title, v.version
    from ops.legal_documents d
    join ops.legal_versions v
      on v.document_code = d.code
     and v.version = (select max(version) from ops.legal_versions where document_code = d.code)
   where d.requires_acceptance
     and not exists (
       select 1 from ops.legal_acceptances a
        where a.person = p_person and a.document_code = d.code and a.version = v.version)
   order by d.sort_order;
$$;

create or replace function ops.accept_legal_version(p_code text, p_channel text default 'portal')
returns void
language plpgsql
security definer
set search_path = ops, core, audit, pg_temp
as $$
declare
  v_actor uuid := core.current_actor();
  v_version integer;
begin
  if v_actor is null then
    raise exception 'Sign in before accepting a legal page' using errcode = '42501';
  end if;

  v_version := ops.current_legal_version(p_code);
  if v_version is null then
    raise exception 'Unknown legal page %', p_code using errcode = '23503';
  end if;

  insert into ops.legal_acceptances (person, document_code, version, channel)
  values (v_actor, p_code, v_version, p_channel)
  on conflict (person, document_code, version) do nothing;

  perform audit.log('legal.accepted', 'legal_document', p_code, null,
                    jsonb_build_object('version', v_version, 'channel', p_channel));
end;
$$;

create or replace function ops.publish_legal_version(p_code text, p_body_md text, p_summary text)
returns integer
language plpgsql
security definer
set search_path = ops, core, audit, pg_temp
as $$
declare
  v_owner core.role_type;
  v_next integer;
begin
  select owner_role into v_owner from ops.legal_documents where code = p_code;
  if not found then
    raise exception 'Unknown legal page %', p_code using errcode = '23503';
  end if;
  if not (core.has_role(v_owner) or core.has_role('SuperAdmin')) then
    raise exception 'Only the % or the Super Admin publishes this page (K §12)', v_owner
      using errcode = '42501';
  end if;

  select coalesce(max(version), 0) + 1 into v_next from ops.legal_versions where document_code = p_code;

  insert into ops.legal_versions (document_code, version, summary, body_md, published_by)
  values (p_code, v_next, p_summary, p_body_md, core.current_actor());

  perform audit.log('legal.published', 'legal_document', p_code, null,
                    jsonb_build_object('version', v_next));

  return v_next;
end;
$$;

create or replace function ops.assert_legal_current()
returns void
language plpgsql stable security definer set search_path = ops, pg_temp
as $$
begin
  if core.current_actor() is null then
    return;
  end if;
  if exists (select 1 from ops.pending_legal(core.current_actor())) then
    raise exception 'A changed legal page must be accepted before you continue (K §12)'
      using errcode = '42501';
  end if;
end;
$$;

-- ---------------------------------------------------------------- consent service (K §12, D71)
create table if not exists ops.consent_wording (
  purpose ops.consent_purpose not null,
  version integer not null,
  text text not null,
  effective_from timestamptz not null default now(),
  published_by uuid,
  primary key (purpose, version)
);

create table if not exists ops.consent_events (
  id bigserial primary key,
  person uuid not null,
  purpose ops.consent_purpose not null,
  wording_version integer not null,
  granted boolean not null,
  channel text not null default 'portal',
  at timestamptz not null default now(),
  note text
);

alter table ops.consent_wording enable row level security;
alter table ops.consent_events enable row level security;

drop policy if exists consent_wording_read on ops.consent_wording;
create policy consent_wording_read on ops.consent_wording for select to anon, authenticated using (true);
drop policy if exists consent_events_read on ops.consent_events;
create policy consent_events_read on ops.consent_events for select to authenticated
  using (person = core.current_actor()
         or core.has_any_role(array['DataProtectionOfficer', 'SuperAdmin']::core.role_type[]));

create or replace function ops.current_consent_wording(p_purpose ops.consent_purpose)
returns integer
language sql
stable
security definer
set search_path = ops, pg_temp
as $$
  select max(version) from ops.consent_wording where purpose = p_purpose;
$$;

create or replace function ops.record_consent(
  p_purpose ops.consent_purpose,
  p_granted boolean,
  p_channel text default 'portal',
  p_note text default null
)
returns void
language plpgsql
security definer
set search_path = ops, core, audit, pg_temp
as $$
declare
  v_actor uuid := core.current_actor();
  v_version integer;
begin
  if v_actor is null then
    raise exception 'Sign in before recording a consent' using errcode = '42501';
  end if;

  v_version := ops.current_consent_wording(p_purpose);
  if v_version is null then
    raise exception 'No wording is published for % (K §12)', p_purpose using errcode = '23514';
  end if;

  insert into ops.consent_events (person, purpose, wording_version, granted, channel, note)
  values (v_actor, p_purpose, v_version, p_granted, p_channel, p_note);

  perform audit.log(case when p_granted then 'consent.given' else 'consent.withdrawn' end,
                    'consent', p_purpose::text, null,
                    jsonb_build_object('version', v_version, 'channel', p_channel));
end;
$$;

create or replace function ops.withdraw_consent(p_purpose ops.consent_purpose, p_channel text default 'portal')
returns void
language plpgsql security definer set search_path = ops, pg_temp
as $$
begin
  perform ops.record_consent(p_purpose, false, p_channel, 'Withdrawn by the person');
end;
$$;

-- The latest event wins, so withdrawal applies from that moment forward.
create or replace function ops.has_consent(p_person uuid, p_purpose ops.consent_purpose)
returns boolean
language sql
stable
security definer
set search_path = ops, pg_temp
as $$
  select coalesce((
    select granted from ops.consent_events
     where person = p_person and purpose = p_purpose
     order by at desc, id desc
     limit 1), false);
$$;

create or replace function ops.consent_state()
returns table (purpose ops.consent_purpose, granted boolean, wording_version integer, at timestamptz)
language sql
stable
security definer
set search_path = ops, pg_temp
as $$
  select p.purpose,
         coalesce((select e.granted from ops.consent_events e
                    where e.person = core.current_actor() and e.purpose = p.purpose
                    order by e.at desc, e.id desc limit 1), false),
         (select e.wording_version from ops.consent_events e
           where e.person = core.current_actor() and e.purpose = p.purpose
           order by e.at desc, e.id desc limit 1),
         (select e.at from ops.consent_events e
           where e.person = core.current_actor() and e.purpose = p.purpose
           order by e.at desc, e.id desc limit 1)
    from (select unnest(enum_range(null::ops.consent_purpose)) as purpose) p
   order by p.purpose;
$$;

create or replace function ops.assert_consent(p_purpose ops.consent_purpose)
returns void
language plpgsql stable security definer set search_path = ops, pg_temp
as $$
begin
  if not ops.has_consent(core.current_actor(), p_purpose) then
    raise exception 'No % consent is recorded for this person (K §12, D71)', p_purpose
      using errcode = '42501';
  end if;
end;
$$;

grant usage on schema ops to authenticated;
grant select on ops.gates, ops.legal_documents, ops.legal_versions, ops.consent_wording to anon, authenticated;
grant select on ops.legal_acceptances, ops.consent_events to authenticated;

revoke all on function ops.request_gate(text, text) from public;
revoke all on function ops.approve_gate(text, text) from public;
revoke all on function ops.publish_legal_version(text, text, text) from public;
revoke all on function ops.record_consent(ops.consent_purpose, boolean, text, text) from public;
revoke all on function ops.withdraw_consent(ops.consent_purpose, text) from public;
revoke all on function ops.accept_legal_version(text, text) from public;

grant execute on function ops.gate_status() to authenticated;
grant execute on function ops.request_gate(text, text) to authenticated;
grant execute on function ops.approve_gate(text, text) to authenticated;
grant execute on function ops.gate_passed(text) to authenticated;
grant execute on function ops.applications_open() to anon, authenticated;
grant execute on function ops.offers_open() to anon, authenticated;
grant execute on function ops.real_data_allowed() to authenticated;
grant execute on function ops.proctoring_allowed() to authenticated;
grant execute on function ops.payouts_allowed() to authenticated;
grant execute on function ops.foreign_payment_allowed() to authenticated;
grant execute on function ops.ai_video_allowed() to authenticated;
grant execute on function ops.registration_number_visible() to authenticated;
grant execute on function ops.assert_applications_open() to authenticated;
grant execute on function ops.current_legal_version(text) to authenticated;
grant execute on function ops.pending_legal(uuid) to authenticated;
grant execute on function ops.accept_legal_version(text, text) to authenticated;
grant execute on function ops.publish_legal_version(text, text, text) to authenticated;
grant execute on function ops.assert_legal_current() to authenticated;
grant execute on function ops.current_consent_wording(ops.consent_purpose) to authenticated;
grant execute on function ops.record_consent(ops.consent_purpose, boolean, text, text) to authenticated;
grant execute on function ops.withdraw_consent(ops.consent_purpose, text) to authenticated;
grant execute on function ops.has_consent(uuid, ops.consent_purpose) to authenticated;
grant execute on function ops.consent_state() to authenticated;
grant execute on function ops.assert_consent(ops.consent_purpose) to authenticated;
