-- G8: digital badges, student work, portfolio and consent (CF11, CF6, D71).

create table if not exists credentials.badges (
  id uuid primary key default gen_random_uuid(),
  document_id uuid not null unique references credentials.documents (id) on delete cascade,
  student uuid not null references core.profiles (user_id) on delete cascade,
  kind credentials.badge_kind not null,
  credential_id uuid not null default gen_random_uuid() unique,
  open_badges jsonb not null default '{}'::jsonb,
  verification_url text not null,
  linkedin_url text not null,
  issued_at timestamptz not null default now(),
  revoked_at timestamptz
);

comment on table credentials.badges is
  'CF11: each certificate carries an Open Badges-compatible credential and an Add to LinkedIn link; a level statement carries a level badge.';

create table if not exists credentials.portfolio_items (
  id uuid primary key default gen_random_uuid(),
  student uuid not null references core.profiles (user_id) on delete cascade,
  project_id uuid references assessment.projects (id) on delete set null,
  title text not null,
  repo_licence text,
  dataset_licences jsonb not null default '[]'::jsonb,
  licence_granted_at timestamptz not null default now(),
  retention_until date,
  created_at timestamptz not null default now()
);

create index if not exists portfolio_items_student_idx on credentials.portfolio_items (student);

comment on table credentials.portfolio_items is
  'CF6: a student owns the item and grants the Academy a limited licence; the dataset licences stay on the record.';

create table if not exists credentials.work_consents (
  id uuid primary key default gen_random_uuid(),
  item_id uuid not null references credentials.portfolio_items (id) on delete cascade,
  student uuid not null references core.profiles (user_id) on delete cascade,
  purpose credentials.consent_purpose not null,
  granted boolean not null,
  granted_at timestamptz not null default now(),
  withdrawn_at timestamptz,
  removed_at timestamptz,
  note text
);

create index if not exists work_consents_item_idx on credentials.work_consents (item_id, purpose);

comment on table credentials.work_consents is
  'CF6: consent is recorded per item and per purpose, and can be withdrawn for future use.';

create or replace function credentials.issue_badge(p_document uuid)
returns uuid
language plpgsql
security definer
set search_path = core, credentials, pg_temp
as $$
declare
  v_doc credentials.documents;
  v_kind credentials.badge_kind;
  v_base text := coalesce(core.get_setting_text('credentials.verification_base_url'),
                          'https://verify.innovasci.academy');
  v_credential uuid := gen_random_uuid();
  v_id uuid;
begin
  select * into v_doc from credentials.documents where id = p_document;
  if v_doc.id is null then
    raise exception 'Unknown document %', p_document using errcode = '23503';
  end if;

  v_kind := case v_doc.document_type
    when 'certificate' then 'certificate'
    when 'level_statement' then 'level'
    else null end;
  if v_kind is null then
    raise exception 'Only a certificate or a level statement carries a badge (CF11)' using errcode = '23514';
  end if;

  insert into credentials.badges (document_id, student, kind, credential_id, open_badges,
                                  verification_url, linkedin_url)
  values (p_document, v_doc.person_id, v_kind, v_credential,
          jsonb_build_object(
            'id', 'urn:uuid:' || v_credential,
            'type', 'OpenBadgeCredential',
            'name', case v_kind when 'certificate' then 'InnovaSci Open Academy Certificate'
                                else 'InnovaSci Open Academy Level Statement' end,
            'reference', v_doc.reference,
            'criteria', case v_kind when 'certificate' then 'Completion of the Advanced level'
                                    else 'Completion of one level' end,
            'issuer', 'InnovaSci Open Academy'),
          format('%s/%s', v_base, v_doc.reference),
          format('https://www.linkedin.com/profile/add?startTask=CERTIFICATION_NAME&name=%s&certUrl=%s&certId=%s',
                 v_doc.document_type, v_base || '/' || v_doc.reference, v_credential))
  on conflict (document_id) do nothing
  returning id into v_id;

  if v_id is null then
    select id into v_id from credentials.badges where document_id = p_document;
  end if;
  return v_id;
end;
$$;

comment on function credentials.issue_badge is
  'CF11: the badge carries the credential ID, the verification URL and the Add to LinkedIn link.';

create or replace function credentials.register_portfolio_item(
  p_project uuid,
  p_title text,
  p_repo_licence text default null,
  p_dataset_licences jsonb default '[]'::jsonb
)
returns uuid
language plpgsql
security definer
set search_path = core, assessment, credentials, audit, pg_temp
as $$
declare
  v_project assessment.projects;
  v_years integer := coalesce(core.get_setting_int('credentials.portfolio_retention_years'), 7);
  v_id uuid;
begin
  select * into v_project from assessment.projects where id = p_project;
  if v_project.id is null then
    raise exception 'Unknown project %', p_project using errcode = '23503';
  end if;
  if v_project.student_id <> core.current_actor() and not core.is_privileged_context() then
    raise exception 'A portfolio item is registered by its owner (CF6)' using errcode = '42501';
  end if;

  insert into credentials.portfolio_items
    (student, project_id, title, repo_licence, dataset_licences, retention_until)
  values (v_project.student_id, p_project, p_title, p_repo_licence, p_dataset_licences,
          (now() + make_interval(years => v_years))::date)
  returning id into v_id;

  perform audit.log('credentials.portfolio_item_registered', 'portfolio_item', v_id::text, null,
                    jsonb_build_object('student', v_project.student_id, 'project', p_project,
                                       'repo_licence', p_repo_licence));
  return v_id;
end;
$$;

comment on function credentials.register_portfolio_item is
  'CF6: the student keeps ownership and chooses the licence of their own repository and datasets.';

create or replace function credentials.set_work_consent(
  p_item uuid,
  p_purpose credentials.consent_purpose,
  p_granted boolean,
  p_note text default null
)
returns uuid
language plpgsql
security definer
set search_path = core, credentials, audit, pg_temp
as $$
declare
  v_item credentials.portfolio_items;
  v_id uuid;
begin
  select * into v_item from credentials.portfolio_items where id = p_item;
  if v_item.id is null then
    raise exception 'Unknown portfolio item %', p_item using errcode = '23503';
  end if;
  if v_item.student <> core.current_actor() and not core.is_privileged_context() then
    raise exception 'Only the student gives or withdraws consent (CF6)' using errcode = '42501';
  end if;

  if not p_granted then
    update credentials.work_consents
       set granted = false, withdrawn_at = now()
     where item_id = p_item and purpose = p_purpose and granted and withdrawn_at is null;
  end if;

  insert into credentials.work_consents (item_id, student, purpose, granted, note)
  values (p_item, v_item.student, p_purpose, p_granted, p_note)
  returning id into v_id;

  perform audit.log('credentials.work_consent_set', 'portfolio_item', p_item::text, null,
                    jsonb_build_object('purpose', p_purpose, 'granted', p_granted));
  return v_id;
end;
$$;

comment on function credentials.set_work_consent is
  'CF6: consent is separate for each item and purpose; withdrawing it stops future use.';

create or replace function credentials.has_work_consent(p_item uuid, p_purpose credentials.consent_purpose)
returns boolean
language sql
stable
security definer
set search_path = credentials, pg_temp
as $$
  select exists (
    select 1 from credentials.work_consents c
     where c.item_id = p_item and c.purpose = p_purpose
       and c.granted and c.withdrawn_at is null);
$$;

comment on function credentials.has_work_consent is
  'CF6: an item shows publicly, in marketing or to an employer only with a live consent for that purpose.';

create or replace function credentials.public_portfolio(p_student uuid)
returns table (item_id uuid, title text, repo_licence text, purposes credentials.consent_purpose[])
language sql
stable
security definer
set search_path = credentials, pg_temp
as $$
  select i.id, i.title, i.repo_licence,
         array(select c.purpose from credentials.work_consents c
                where c.item_id = i.id and c.granted and c.withdrawn_at is null) as purposes
    from credentials.portfolio_items i
   where i.student = p_student
     and exists (select 1 from credentials.work_consents c
                  where c.item_id = i.id and c.granted and c.withdrawn_at is null)
   order by i.created_at;
$$;

comment on function credentials.public_portfolio is
  'CF6: the public view lists only the items with a live consent and never the student''s contact details.';

create or replace function credentials.portfolio_export(p_student uuid)
returns jsonb
language plpgsql
security definer
set search_path = core, catalogue, assessment, credentials, pg_temp
as $$
declare
  v_advanced catalogue.progress_result;
  v_items jsonb;
begin
  if p_student <> core.current_actor() and not core.is_privileged_context() then
    raise exception 'A student downloads their own portfolio (CF6)' using errcode = '42501';
  end if;

  select p.result into v_advanced
    from catalogue.student_level_progress p
   where p.student_id = p_student and p.level = 'advanced'
   order by p.created_at desc limit 1;

  if v_advanced is distinct from 'passed' then
    raise exception 'The whole portfolio is downloadable on completing Advanced (CF6)' using errcode = '23514';
  end if;

  select coalesce(jsonb_agg(jsonb_build_object(
           'title', i.title,
           'licence', i.repo_licence,
           'datasets', i.dataset_licences,
           'retention_until', i.retention_until,
           'shared', coalesce((select jsonb_agg(c.purpose) from credentials.work_consents c
                                where c.item_id = i.id and c.granted and c.withdrawn_at is null), '[]'::jsonb))
         order by i.created_at), '[]'::jsonb)
    into v_items
    from credentials.portfolio_items i
   where i.student = p_student;

  return jsonb_build_object('student', p_student, 'items', v_items, 'exported_at', now());
end;
$$;

comment on function credentials.portfolio_export is
  'CF6: on completing Advanced the student downloads the whole portfolio with each licence and consent.';

create or replace function credentials.consents_to_remove(p_days integer default null)
returns table (consent_id uuid, item_id uuid, student uuid, withdrawn_at timestamptz)
language sql
stable
security definer
set search_path = core, credentials, pg_temp
as $$
  select c.id, c.item_id, c.student, c.withdrawn_at
    from credentials.work_consents c
   where c.granted = false
     and c.withdrawn_at is not null
     and c.removed_at is null
     and c.withdrawn_at <= now() - make_interval(days =>
           coalesce(p_days, coalesce(core.get_setting_int('credentials.consent_removal_days'), 30)))
   order by c.withdrawn_at;
$$;

comment on function credentials.consents_to_remove is
  'CF6: a withdrawn item leaves public and employer views within 30 days (data).';
