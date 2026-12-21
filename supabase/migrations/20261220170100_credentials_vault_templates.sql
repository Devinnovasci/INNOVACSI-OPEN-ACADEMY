-- G1: the Institutional Asset Vault, the brand tokens read from data, and the template registry (D98, D99).

create table if not exists credentials.vault_assets (
  id uuid primary key default gen_random_uuid(),
  kind credentials.asset_kind not null,
  code text not null,
  name text not null,
  file_ref text not null,
  version integer not null default 1,
  sha256 text,
  is_public_copy boolean not null default false,
  created_by uuid references core.profiles (user_id),
  created_at timestamptz not null default now(),
  unique (kind, code, version)
);

comment on table credentials.vault_assets is
  'The Institutional Asset Vault: logos, seal, watermark, letterhead, stamps and signatory metadata. Only the Super Admin writes it (D98).';
comment on column credentials.vault_assets.is_public_copy is
  'A read-only copy the public Media and Brand Kit may serve; the Vault itself stays closed (CF20).';

create table if not exists credentials.brand_tokens (
  token_key text primary key,
  value text not null,
  kind text not null,
  updated_by uuid references core.profiles (user_id),
  updated_at timestamptz not null default now(),
  check (kind in ('colour', 'type', 'size', 'space'))
);

comment on table credentials.brand_tokens is
  'Brand tokens (seven colours, Inter/Inter Display/Lora, sizes) come from data, never code constants (D86, D98).';

create table if not exists credentials.stamps (
  code text primary key,
  kind credentials.stamp_kind not null,
  label text not null,
  domain_code text,
  asset_id uuid references credentials.vault_assets (id),
  created_at timestamptz not null default now()
);

comment on table credentials.stamps is
  'The 29 stamps: 11 officer and office, 3 Programme Lead by Domain, 15 functional (D99).';

create table if not exists credentials.templates (
  id uuid primary key default gen_random_uuid(),
  code text not null,
  document_type credentials.document_type not null,
  version integer not null default 1,
  body_ref text not null,
  merge_fields jsonb not null default '[]'::jsonb,
  status text not null default 'draft',
  published_at timestamptz,
  published_by uuid references core.profiles (user_id),
  created_at timestamptz not null default now(),
  unique (code, version),
  check (status in ('draft', 'published', 'retired'))
);

comment on table credentials.templates is
  'One engine, one template per document type; the merge fields are data (D99, CF16).';

create table if not exists credentials.document_marks (
  document_type credentials.document_type primary key,
  label text not null,
  prefix text not null unique,
  mark credentials.mark_kind not null,
  watermark credentials.watermark_strength not null,
  signature_rule credentials.signature_rule not null,
  stamps text[] not null default '{}',
  updated_by uuid references core.profiles (user_id),
  updated_at timestamptz not null default now()
);

comment on table credentials.document_marks is
  'The mapping of Master §13 as data: changing a row changes the output without a deployment (D99).';
comment on column credentials.document_marks.prefix is
  'The reference prefix for this document type, e.g. CERT gives ISOA-CERT-2027-000001.';

create table if not exists credentials.number_sequences (
  document_type credentials.document_type not null,
  year integer not null,
  last_no integer not null default 0,
  primary key (document_type, year)
);

comment on table credentials.number_sequences is
  'Gap-free references per document type and year; a rolled-back issue rolls the number back (D99).';

-- D98: the Vault is writable only by the Super Admin.
create or replace function credentials.store_asset(
  p_kind credentials.asset_kind,
  p_code text,
  p_name text,
  p_file_ref text,
  p_version integer default 1,
  p_sha256 text default null,
  p_public_copy boolean default false
)
returns uuid
language plpgsql
security definer
set search_path = core, credentials, audit, pg_temp
as $$
declare
  v_id uuid;
begin
  if not core.has_role('SuperAdmin') then
    raise exception 'Only the Super Admin writes the Asset Vault (D98)' using errcode = '42501';
  end if;
  if p_file_ref is null or length(trim(p_file_ref)) = 0 then
    raise exception 'A Vault asset has a file reference (D98)' using errcode = '23514';
  end if;

  insert into credentials.vault_assets (kind, code, name, file_ref, version, sha256, is_public_copy, created_by)
  values (p_kind, upper(p_code), p_name, p_file_ref, p_version, p_sha256, p_public_copy, core.current_actor())
  returning id into v_id;

  perform audit.log('credentials.asset_stored', 'vault_asset', v_id::text, null,
                    jsonb_build_object('kind', p_kind, 'code', p_code, 'version', p_version,
                                       'public', p_public_copy));
  return v_id;
end;
$$;

comment on function credentials.store_asset is
  'D98: the Super Admin adds a Vault file; the public copy flag feeds the Media and Brand Kit.';

create or replace function credentials.current_asset(p_kind credentials.asset_kind, p_code text)
returns credentials.vault_assets
language sql
stable
security definer
set search_path = credentials, pg_temp
as $$
  select a.*
    from credentials.vault_assets a
   where a.kind = p_kind and a.code = upper(p_code)
   order by a.version desc
   limit 1;
$$;

create or replace function credentials.brand_token(p_key text)
returns text
language sql
stable
security definer
set search_path = credentials, pg_temp
as $$
  select t.value from credentials.brand_tokens t where t.token_key = p_key;
$$;

create or replace function credentials.set_brand_token(p_key text, p_value text, p_kind text default 'colour')
returns void
language plpgsql
security definer
set search_path = core, credentials, audit, pg_temp
as $$
begin
  if not core.has_role('SuperAdmin') then
    raise exception 'Only the Super Admin changes a brand token (D98)' using errcode = '42501';
  end if;

  insert into credentials.brand_tokens (token_key, value, kind, updated_by, updated_at)
  values (p_key, p_value, p_kind, core.current_actor(), now())
  on conflict (token_key) do update
    set value = excluded.value, kind = excluded.kind,
        updated_by = excluded.updated_by, updated_at = now();

  perform audit.log('credentials.brand_token_set', 'brand_token', p_key, null,
                    jsonb_build_object('value', p_value, 'kind', p_kind));
end;
$$;

create or replace function credentials.publish_template(
  p_code text,
  p_document_type credentials.document_type,
  p_body_ref text,
  p_merge_fields jsonb default '[]'::jsonb
)
returns uuid
language plpgsql
security definer
set search_path = core, credentials, audit, pg_temp
as $$
declare
  v_version integer;
  v_id uuid;
begin
  if not core.has_any_role(array['Registrar', 'SuperAdmin']::core.role_type[]) then
    raise exception 'Only the Registrar or the Super Admin publishes a template (D99)' using errcode = '42501';
  end if;

  select coalesce(max(t.version), 0) + 1 into v_version
    from credentials.templates t where t.code = upper(p_code);

  update credentials.templates set status = 'retired'
   where code = upper(p_code) and status = 'published';

  insert into credentials.templates (code, document_type, version, body_ref, merge_fields,
                                     status, published_at, published_by)
  values (upper(p_code), p_document_type, v_version, p_body_ref, p_merge_fields,
          'published', now(), core.current_actor())
  returning id into v_id;

  perform audit.log('credentials.template_published', 'template', v_id::text, null,
                    jsonb_build_object('code', p_code, 'version', v_version, 'type', p_document_type));
  return v_id;
end;
$$;

create or replace function credentials.template_for(p_type credentials.document_type)
returns credentials.templates
language sql
stable
security definer
set search_path = credentials, pg_temp
as $$
  select t.* from credentials.templates t
   where t.document_type = p_type and t.status = 'published'
   order by t.version desc
   limit 1;
$$;

create or replace function credentials.marks_for(p_type credentials.document_type)
returns jsonb
language plpgsql
stable
security definer
set search_path = credentials, pg_temp
as $$
declare
  v_marks credentials.document_marks;
  v_template credentials.templates;
begin
  select * into v_marks from credentials.document_marks where document_type = p_type;
  if v_marks.document_type is null then
    raise exception 'No marks are set for % (D99)', p_type using errcode = '23514';
  end if;
  select * into v_template from credentials.template_for(p_type);

  return jsonb_build_object(
    'mark', v_marks.mark,
    'watermark', v_marks.watermark,
    'signature_rule', v_marks.signature_rule,
    'stamps', to_jsonb(v_marks.stamps),
    'prefix', v_marks.prefix,
    'template', coalesce(v_template.code, v_marks.document_type::text),
    'template_version', v_template.version);
end;
$$;

comment on function credentials.marks_for is
  'The engine reads the marks and the published template as data for each document type (D99).';

-- A stamp is chosen from the document status, never typed (D99).
create or replace function credentials.status_stamp(p_type credentials.document_type, p_status credentials.document_status)
returns text
language sql
immutable
as $$
  select case
    when p_status = 'revoked' then 'REVOKED'
    when p_status = 'superseded' then 'SUPERSEDED'
    when p_status = 'issued' and p_type = 'certificate' then 'ISSUED'
    when p_status = 'draft' then 'DRAFT'
    else null
  end;
$$;
