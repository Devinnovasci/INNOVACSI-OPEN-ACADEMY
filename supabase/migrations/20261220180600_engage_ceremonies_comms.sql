-- H6: ceremonies, circulars, announcements, news, public pages and the Media and
-- Brand Kit (CF19, CF20). Neither ceremony is a condition of a certificate.

create table if not exists engage.ceremonies (
  id uuid primary key default gen_random_uuid(),
  kind engage.ceremony_kind not null,
  intake_id uuid references catalogue.intakes(id) on delete set null,
  level_run_id uuid references catalogue.level_runs(id) on delete set null,
  starts_at timestamptz not null,
  status engage.ceremony_status not null default 'planned',
  held_at timestamptz,
  booklet_document uuid references credentials.documents(id) on delete set null,
  notes text,
  created_by uuid references core.profiles(user_id),
  created_at timestamptz not null default now()
);

-- The welcome ceremony records the Community Code and integrity acknowledgement (CF19).
create table if not exists engage.ceremony_attendance (
  id uuid primary key default gen_random_uuid(),
  ceremony uuid not null references engage.ceremonies(id) on delete cascade,
  person uuid not null references core.profiles(user_id) on delete cascade,
  code_accepted_at timestamptz,
  integrity_accepted_at timestamptz,
  attended boolean not null default false,
  recording_consent boolean not null default false,
  created_at timestamptz not null default now(),
  unique (ceremony, person)
);

create table if not exists engage.circulars (
  id uuid primary key default gen_random_uuid(),
  number text not null unique,
  title text not null,
  body text not null,
  audience engage.circular_audience not null default 'all',
  segment jsonb not null default '{}'::jsonb,
  issued_by uuid references core.profiles(user_id),
  issued_at timestamptz not null default now(),
  document_id uuid references credentials.documents(id) on delete set null,
  requires_ack boolean not null default false,
  archived boolean not null default false,
  created_at timestamptz not null default now()
);

create table if not exists engage.circular_acknowledgements (
  id uuid primary key default gen_random_uuid(),
  circular uuid not null references engage.circulars(id) on delete cascade,
  person uuid not null references core.profiles(user_id) on delete cascade,
  acknowledged_at timestamptz not null default now(),
  unique (circular, person)
);

create table if not exists engage.banners (
  id uuid primary key default gen_random_uuid(),
  title text not null,
  body text not null,
  severity engage.banner_severity not null default 'info',
  audience engage.banner_audience not null default 'all',
  starts_at timestamptz not null default now(),
  ends_at timestamptz,
  created_by uuid references core.profiles(user_id),
  active boolean not null default true,
  created_at timestamptz not null default now()
);

create table if not exists engage.news (
  id uuid primary key default gen_random_uuid(),
  kind engage.news_kind not null default 'news',
  title text not null,
  summary text,
  body text,
  url text,
  status engage.publication_status not null default 'draft',
  author uuid references core.profiles(user_id),
  reviewed_by uuid references core.profiles(user_id),
  reviewed_at timestamptz,
  published_at timestamptz,
  created_at timestamptz not null default now()
);

create table if not exists engage.public_pages (
  slug text primary key,
  title text not null,
  body text not null,
  status engage.publication_status not null default 'draft',
  updated_by uuid references core.profiles(user_id),
  updated_at timestamptz not null default now(),
  reviewed_by uuid references core.profiles(user_id),
  reviewed_at timestamptz
);

create table if not exists engage.public_people (
  id uuid primary key default gen_random_uuid(),
  person uuid references core.profiles(user_id) on delete set null,
  name text not null,
  role_title text not null,
  biography text,
  published boolean not null default false,
  created_by uuid references core.profiles(user_id),
  created_at timestamptz not null default now()
);

create table if not exists engage.testimonials (
  id uuid primary key default gen_random_uuid(),
  person uuid references core.profiles(user_id) on delete set null,
  name text,
  quote text not null,
  approved boolean not null default false,
  published_at timestamptz,
  created_by uuid references core.profiles(user_id),
  created_at timestamptz not null default now()
);

-- Support keeps the signposting page; the Academy offers no counselling (CF12).
create table if not exists engage.signposting (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  kind engage.signpost_kind not null default 'support',
  contact text,
  url text,
  country_code text,
  reviewed_at timestamptz,
  reviewed_by uuid references core.profiles(user_id),
  created_at timestamptz not null default now()
);

create or replace function engage.create_ceremony(
  p_kind engage.ceremony_kind,
  p_starts_at timestamptz,
  p_intake uuid default null,
  p_level_run uuid default null,
  p_notes text default null
)
returns uuid
language plpgsql
security definer
set search_path = engage, core, audit, pg_temp
as $$
declare
  v_id uuid;
begin
  if not core.has_any_role(array['AcademicDirector', 'Registrar', 'SuperAdmin']::core.role_type[]) then
    raise exception 'Only the Academic Director or the Registrar plans a ceremony (CF19)'
      using errcode = '42501';
  end if;
  insert into engage.ceremonies (kind, starts_at, intake_id, level_run_id, notes, created_by)
  values (p_kind, p_starts_at, p_intake, p_level_run, p_notes, core.current_actor())
  returning id into v_id;
  perform audit.log('engage.ceremony_created', 'ceremony', v_id::text, null,
                    jsonb_build_object('kind', p_kind));
  return v_id;
end;
$$;

-- The welcome ceremony acknowledgement is recorded, and it is not a condition of
-- any certificate (CF19).
create or replace function engage.acknowledge_ceremony(p_ceremony uuid, p_code_accepted boolean,
                                                       p_integrity_accepted boolean,
                                                       p_recording_consent boolean default false)
returns void
language plpgsql
security definer
set search_path = engage, core, audit, pg_temp
as $$
declare
  v_actor uuid := core.current_actor();
  v_kind engage.ceremony_kind;
begin
  if v_actor is null then
    raise exception 'Only a signed-in person acknowledges a ceremony (CF19)' using errcode = '42501';
  end if;
  select kind into v_kind from engage.ceremonies where id = p_ceremony;
  if v_kind is null then
    raise exception 'Unknown ceremony % (CF19)', p_ceremony using errcode = '23503';
  end if;
  if v_kind = 'welcome' and not (p_code_accepted and p_integrity_accepted) then
    raise exception 'The welcome ceremony needs the Community Code and integrity acknowledgement (CF19)'
      using errcode = '23514';
  end if;

  insert into engage.ceremony_attendance (ceremony, person, code_accepted_at, integrity_accepted_at,
                                          recording_consent)
  values (p_ceremony, v_actor,
          case when p_code_accepted then now() end,
          case when p_integrity_accepted then now() end,
          p_recording_consent)
  on conflict (ceremony, person) do update
    set code_accepted_at = excluded.code_accepted_at,
        integrity_accepted_at = excluded.integrity_accepted_at,
        recording_consent = excluded.recording_consent;

  perform audit.log('engage.ceremony_acknowledged', 'ceremony', p_ceremony::text, null,
                    jsonb_build_object('code', p_code_accepted, 'integrity', p_integrity_accepted));
end;
$$;

create or replace function engage.record_ceremony_attendance(p_ceremony uuid, p_person uuid,
                                                             p_attended boolean default true)
returns void
language plpgsql
security definer
set search_path = engage, core, audit, pg_temp
as $$
begin
  if not core.has_any_role(array['AcademicDirector', 'Registrar', 'SuperAdmin']::core.role_type[]) then
    raise exception 'Only the Registrar records ceremony attendance (CF19)' using errcode = '42501';
  end if;
  insert into engage.ceremony_attendance (ceremony, person, attended)
  values (p_ceremony, p_person, p_attended)
  on conflict (ceremony, person) do update set attended = excluded.attended;
  perform audit.log('engage.ceremony_attendance', 'ceremony', p_ceremony::text, null,
                    jsonb_build_object('person', p_person, 'attended', p_attended));
end;
$$;

create or replace function engage.hold_ceremony(p_ceremony uuid, p_booklet uuid default null)
returns void
language plpgsql
security definer
set search_path = engage, core, audit, pg_temp
as $$
begin
  if not core.has_any_role(array['AcademicDirector', 'Registrar', 'SuperAdmin']::core.role_type[]) then
    raise exception 'Only the Registrar holds a ceremony (CF19)' using errcode = '42501';
  end if;
  update engage.ceremonies
     set status = 'held', held_at = now(), booklet_document = coalesce(p_booklet, booklet_document)
   where id = p_ceremony;
  if not found then
    raise exception 'Unknown ceremony % (CF19)', p_ceremony using errcode = '23503';
  end if;
  perform audit.log('engage.ceremony_held', 'ceremony', p_ceremony::text, null,
                    jsonb_build_object('booklet', p_booklet));
  perform core.emit_event('engage.ceremony_held', 1, 'ceremony', p_ceremony, '{}'::jsonb);
end;
$$;

-- Numbered notices from the Registrar or the Academic Director, on letterhead (G).
create or replace function engage.issue_circular(
  p_title text,
  p_body text,
  p_audience engage.circular_audience default 'all',
  p_segment jsonb default '{}'::jsonb,
  p_requires_ack boolean default false
)
returns uuid
language plpgsql
security definer
set search_path = engage, credentials, core, audit, pg_temp
as $$
declare
  v_actor uuid := core.current_actor();
  v_year integer := extract(year from now())::int;
  v_next integer;
  v_number text;
  v_doc uuid;
  v_id uuid;
begin
  if not core.has_any_role(array['Registrar', 'AcademicDirector', 'SuperAdmin']::core.role_type[]) then
    raise exception 'Only the Registrar or the Academic Director issues a circular (CF20)'
      using errcode = '42501';
  end if;

  select coalesce(max((regexp_match(number, '([0-9]+)$'))[1]::int), 0) + 1 into v_next
    from engage.circulars where number like 'CIRC-' || v_year || '-%';
  v_number := 'CIRC-' || v_year || '-' || lpad(v_next::text, 3, '0');

  v_doc := credentials.issue_circular(p_title, p_body, p_audience::text);

  insert into engage.circulars (number, title, body, audience, segment, issued_by, document_id,
                                requires_ack)
  values (v_number, p_title, p_body, p_audience, coalesce(p_segment, '{}'::jsonb), v_actor,
          v_doc, p_requires_ack)
  returning id into v_id;

  perform audit.log('engage.circular_issued', 'circular', v_id::text, null,
                    jsonb_build_object('number', v_number, 'audience', p_audience));
  perform core.emit_event('engage.circular_issued', 1, 'circular', v_id,
    jsonb_build_object('number', v_number, 'audience', p_audience,
                       'requires_ack', p_requires_ack));
  return v_id;
end;
$$;

create or replace function engage.acknowledge_circular(p_circular uuid)
returns void
language plpgsql
security definer
set search_path = engage, core, audit, pg_temp
as $$
declare
  v_actor uuid := core.current_actor();
begin
  if v_actor is null then
    raise exception 'Only a signed-in person acknowledges a circular (CF20)' using errcode = '42501';
  end if;
  insert into engage.circular_acknowledgements (circular, person)
  values (p_circular, v_actor)
  on conflict (circular, person) do nothing;
  perform audit.log('engage.circular_acknowledged', 'circular', p_circular::text, null, null);
end;
$$;

create or replace function engage.publish_banner(
  p_title text,
  p_body text,
  p_severity engage.banner_severity default 'info',
  p_audience engage.banner_audience default 'all',
  p_starts_at timestamptz default null,
  p_ends_at timestamptz default null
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
    raise exception 'Only the Alumni and Communications Officer publishes an announcement (CF20)'
      using errcode = '42501';
  end if;
  insert into engage.banners (title, body, severity, audience, starts_at, ends_at, created_by)
  values (p_title, p_body, p_severity, p_audience, coalesce(p_starts_at, now()), p_ends_at,
          core.current_actor())
  returning id into v_id;
  perform audit.log('engage.banner_published', 'banner', v_id::text, null,
                    jsonb_build_object('severity', p_severity, 'audience', p_audience));
  return v_id;
end;
$$;

create or replace function engage.active_banners()
returns table (id uuid, title text, body text, severity engage.banner_severity)
language sql
stable
security definer
set search_path = engage, core, pg_temp
as $$
  select b.id, b.title, b.body, b.severity
    from engage.banners b
   where b.active and b.starts_at <= now() and (b.ends_at is null or b.ends_at > now())
     and (b.audience = 'all'
          or (b.audience = 'staff' and core.is_staff())
          or (b.audience = 'students' and exists (select 1 from core.profiles p
                                                    where p.user_id = core.current_actor()
                                                      and p.account_kind = 'student'))
          or (b.audience = 'alumni' and exists (select 1 from engage.alumni a
                                                 where a.student = core.current_actor()))
          or (b.audience = 'applicants' and exists (select 1 from admissions.applications a
                                                     where a.user_id = core.current_actor())));
$$;

create or replace function engage.submit_news(
  p_kind engage.news_kind,
  p_title text,
  p_summary text default null,
  p_body text default null,
  p_url text default null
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
    raise exception 'Only the Alumni and Communications Officer writes news (CF20)'
      using errcode = '42501';
  end if;
  insert into engage.news (kind, title, summary, body, url, author, status)
  values (p_kind, p_title, p_summary, p_body, p_url, core.current_actor(), 'in_review')
  returning id into v_id;
  perform audit.log('engage.news_submitted', 'news', v_id::text, null,
                    jsonb_build_object('kind', p_kind));
  return v_id;
end;
$$;

-- Every item is reviewed before it is published (CF20).
create or replace function engage.review_news(p_news uuid, p_publish boolean)
returns void
language plpgsql
security definer
set search_path = engage, core, audit, pg_temp
as $$
begin
  if not engage.is_comms_staff() then
    raise exception 'Only the Alumni and Communications Officer reviews news (CF20)'
      using errcode = '42501';
  end if;
  update engage.news
     set status = case when p_publish then 'published'::engage.publication_status
                       else 'archived'::engage.publication_status end,
         reviewed_by = core.current_actor(),
         reviewed_at = now(),
         published_at = case when p_publish then now() else null end
   where id = p_news;
  if not found then
    raise exception 'Unknown news item % (CF20)', p_news using errcode = '23503';
  end if;
  perform audit.log('engage.news_reviewed', 'news', p_news::text, null,
                    jsonb_build_object('published', p_publish));
end;
$$;

create or replace function engage.publish_page(p_slug text, p_title text, p_body text)
returns void
language plpgsql
security definer
set search_path = engage, core, audit, pg_temp
as $$
begin
  if not engage.is_comms_staff() then
    raise exception 'Only the Alumni and Communications Officer edits the public site (CF20)'
      using errcode = '42501';
  end if;
  insert into engage.public_pages (slug, title, body, status, updated_by)
  values (p_slug, p_title, p_body, 'published', core.current_actor())
  on conflict (slug) do update
    set title = excluded.title, body = excluded.body, status = 'published',
        updated_by = excluded.updated_by, updated_at = now();
  perform audit.log('engage.page_published', 'page', p_slug, null, null);
end;
$$;

-- A testimonial is published only with the person's consent for that item (CF20).
create or replace function engage.add_testimonial(p_quote text, p_name text default null)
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
    raise exception 'Only the person gives a testimonial (CF20)' using errcode = '42501';
  end if;
  perform engage.set_consent('testimonial', true, 'testimonial consent');
  insert into engage.testimonials (person, name, quote, created_by)
  values (v_actor, p_name, p_quote, v_actor)
  returning id into v_id;
  perform audit.log('engage.testimonial_added', 'testimonial', v_id::text, null, null);
  return v_id;
end;
$$;

create or replace function engage.publish_testimonial(p_testimonial uuid)
returns void
language plpgsql
security definer
set search_path = engage, core, audit, pg_temp
as $$
declare
  v_row engage.testimonials;
begin
  if not engage.is_comms_staff() then
    raise exception 'Only the Alumni and Communications Officer publishes a testimonial (CF20)'
      using errcode = '42501';
  end if;
  select * into v_row from engage.testimonials where id = p_testimonial;
  if v_row.id is null then
    raise exception 'Unknown testimonial % (CF20)', p_testimonial using errcode = '23503';
  end if;
  if v_row.person is not null and not engage.has_consent(v_row.person, 'testimonial') then
    raise exception 'A testimonial is published only with consent (CF20)' using errcode = '23514';
  end if;
  update engage.testimonials set approved = true, published_at = now() where id = p_testimonial;
  perform audit.log('engage.testimonial_published', 'testimonial', p_testimonial::text, null, null);
end;
$$;

create or replace function engage.add_public_person(p_name text, p_role_title text,
                                                    p_biography text default null,
                                                    p_person uuid default null)
returns uuid
language plpgsql
security definer
set search_path = engage, core, audit, pg_temp
as $$
declare
  v_id uuid;
begin
  if not engage.is_comms_staff() then
    raise exception 'Only the Alumni and Communications Officer edits the public site (CF20)'
      using errcode = '42501';
  end if;
  insert into engage.public_people (person, name, role_title, biography, created_by)
  values (p_person, p_name, p_role_title, p_biography, core.current_actor())
  returning id into v_id;
  perform audit.log('engage.public_person_added', 'person', v_id::text, null, null);
  return v_id;
end;
$$;

create or replace function engage.add_signposting(p_name text, p_kind engage.signpost_kind,
                                                  p_contact text default null, p_url text default null,
                                                  p_country_code text default null)
returns uuid
language plpgsql
security definer
set search_path = engage, core, audit, pg_temp
as $$
declare
  v_id uuid;
begin
  if not engage.is_support() then
    raise exception 'Only Support keeps the signposting page (CF12)' using errcode = '42501';
  end if;
  insert into engage.signposting (name, kind, contact, url, country_code, reviewed_at, reviewed_by)
  values (p_name, p_kind, p_contact, p_url, p_country_code, now(), core.current_actor())
  returning id into v_id;
  perform audit.log('engage.signposting_added', 'signpost', v_id::text, null, null);
  return v_id;
end;
$$;

-- The Media and Brand Kit is public and read-only; the Asset Vault stays closed (CF20).
create or replace function engage.brand_kit()
returns jsonb
language plpgsql
stable
security definer
set search_path = engage, credentials, core, pg_temp
as $$
declare
  v_tokens jsonb;
  v_assets jsonb;
  v_usage jsonb;
begin
  select coalesce(jsonb_agg(jsonb_build_object('key', t.token_key, 'value', t.value, 'kind', t.kind)), '[]'::jsonb)
    into v_tokens from credentials.brand_tokens t;
  select coalesce(jsonb_agg(jsonb_build_object('name', a.name, 'kind', a.kind, 'ref', a.file_ref)), '[]'::jsonb)
    into v_assets from credentials.vault_assets a where a.is_public_copy;
  select jsonb_build_object('title', p.title, 'body', p.body) into v_usage
    from engage.public_pages p where p.slug = 'media-brand-kit';
  return jsonb_build_object('colours_and_type', v_tokens, 'downloads', v_assets,
                            'usage', coalesce(v_usage, '{}'::jsonb));
end;
$$;
