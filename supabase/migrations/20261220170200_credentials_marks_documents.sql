-- G2: documents, gap-free references, the one engine and the public verification page (D99, CF16).

create table if not exists credentials.documents (
  id uuid primary key default gen_random_uuid(),
  document_type credentials.document_type not null,
  person_id uuid references core.profiles (user_id) on delete set null,
  holder_name text not null,
  reference text not null unique,
  fiscal_year integer not null,
  status credentials.document_status not null default 'issued',
  specimen boolean not null default false,
  programme_id uuid references catalogue.programmes (id) on delete set null,
  level_run_id uuid references catalogue.level_runs (id) on delete set null,
  level catalogue.level_code,
  source_table text,
  source_id uuid,
  data jsonb not null default '{}'::jsonb,
  marks jsonb not null default '{}'::jsonb,
  qr_token uuid not null default gen_random_uuid(),
  issued_at timestamptz not null default now(),
  issued_by uuid references core.profiles (user_id),
  supersedes_id uuid references credentials.documents (id),
  superseded_by uuid references credentials.documents (id),
  revoked_at timestamptz,
  revoked_by uuid references core.profiles (user_id),
  revoked_reason text,
  batch_id uuid,
  created_at timestamptz not null default now()
);

create index if not exists documents_person_idx on credentials.documents (person_id, document_type, status);
create index if not exists documents_source_idx on credentials.documents (source_table, source_id);

comment on table credentials.documents is
  'One row per rendered document. The data and marks are snapshotted at issue so verification survives erasure (D99, K).';
comment on column credentials.documents.holder_name is
  'The name printed on the document, kept on the row so the verification page works after other data is erased (D99).';

create table if not exists credentials.verification_lookups (
  id bigserial primary key,
  reference text not null,
  found boolean not null,
  looked_up_at timestamptz not null default now()
);

comment on table credentials.verification_lookups is
  'A count of public verifications per reference; no visitor data is stored (D99).';

create or replace function credentials.next_reference(p_type credentials.document_type)
returns text
language plpgsql
security definer
set search_path = credentials, pg_temp
as $$
declare
  v_year integer := extract(year from now())::int;
  v_no integer;
  v_prefix text;
begin
  select prefix into v_prefix from credentials.document_marks where document_type = p_type;
  if v_prefix is null then
    raise exception 'No reference prefix is set for % (D99)', p_type using errcode = '23514';
  end if;

  insert into credentials.number_sequences (document_type, year, last_no)
  values (p_type, v_year, 1)
  on conflict (document_type, year) do update
    set last_no = credentials.number_sequences.last_no + 1
  returning last_no into v_no;

  return format('ISOA-%s-%s-%s', v_prefix, v_year, lpad(v_no::text, 6, '0'));
end;
$$;

comment on function credentials.next_reference is
  'D99: ISOA-CERT-2027-000001. The sequence lives in the same transaction, so a failure leaves no gap.';

-- The engine: every issue function calls this, so no document escapes its marks (D99, CF16).
create or replace function credentials.record_document(
  p_type credentials.document_type,
  p_person uuid,
  p_data jsonb,
  p_programme uuid default null,
  p_level_run uuid default null,
  p_level catalogue.level_code default null,
  p_source_table text default null,
  p_source_id uuid default null,
  p_specimen boolean default false,
  p_issued_by uuid default null
)
returns uuid
language plpgsql
security definer
set search_path = core, credentials, audit, pg_temp
as $$
declare
  v_id uuid;
  v_reference text;
  v_marks jsonb;
  v_name text;
begin
  if p_specimen and not coalesce(core.get_setting_bool('credentials.specimen_allowed'), false) then
    raise exception 'SPECIMEN is allowed only on a test document (D99)' using errcode = '23514';
  end if;

  select pr.display_name into v_name from core.profiles pr where pr.user_id = p_person;
  if v_name is null then
    raise exception 'A document names its holder (D99)' using errcode = '23514';
  end if;

  v_reference := credentials.next_reference(p_type);
  v_marks := credentials.marks_for(p_type);

  insert into credentials.documents
    (document_type, person_id, holder_name, reference, fiscal_year, status, specimen,
     programme_id, level_run_id, level, source_table, source_id, data, marks, issued_by)
  values
    (p_type, p_person, v_name, v_reference, extract(year from now())::int, 'issued', p_specimen,
     p_programme, p_level_run, p_level, p_source_table, p_source_id, p_data, v_marks,
     coalesce(p_issued_by, core.current_actor()))
  returning id into v_id;

  perform audit.log('credentials.document_issued', 'document', v_id::text, null,
                    jsonb_build_object('type', p_type, 'reference', v_reference, 'person', p_person,
                                       'specimen', p_specimen));
  perform core.emit_event('document.issued', 1, 'document', v_id,
    jsonb_build_object('type', p_type, 'reference', v_reference, 'person', p_person));
  return v_id;
end;
$$;

comment on function credentials.record_document is
  'D99: the single render path. It assigns the reference, snapshots the marks and records the issuer.';

-- D99: a status stamp always equals the database status.
create or replace function credentials.stamps_for(p_document uuid)
returns text[]
language plpgsql
stable
security definer
set search_path = credentials, pg_temp
as $$
declare
  v_doc credentials.documents;
  v_base text[];
  v_status text;
begin
  select * into v_doc from credentials.documents where id = p_document;
  if v_doc.id is null then
    raise exception 'Unknown document %', p_document using errcode = '23503';
  end if;

  v_base := coalesce((select array_agg(value) from jsonb_array_elements_text(v_doc.marks -> 'stamps')), '{}');
  v_status := credentials.status_stamp(v_doc.document_type, v_doc.status);

  if v_doc.specimen then
    return v_base || array['SPECIMEN']::text[];
  end if;
  if v_status is null or v_status = any (v_base) then
    return v_base;
  end if;
  return v_base || array[v_status]::text[];
end;
$$;

comment on function credentials.stamps_for is
  'D99: the base stamps of the type plus the status stamp of the record, and SPECIMEN only on a test document.';

create or replace function credentials.document_view(p_document uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = core, credentials, pg_temp
as $$
declare
  v_doc credentials.documents;
  v_template credentials.templates;
begin
  select * into v_doc from credentials.documents where id = p_document;
  if v_doc.id is null then
    raise exception 'Unknown document %', p_document using errcode = '23503';
  end if;
  select * into v_template from credentials.template_for(v_doc.document_type);

  return jsonb_build_object(
    'reference', v_doc.reference,
    'type', v_doc.document_type,
    'status', v_doc.status,
    'holder', v_doc.holder_name,
    'issued_at', v_doc.issued_at,
    'qr', v_doc.qr_token,
    'verification_url', format('%s/%s',
      coalesce(core.get_setting_text('credentials.verification_base_url'), 'https://verify.innovasci.academy'),
      v_doc.reference),
    'mark', v_doc.marks -> 'mark',
    'watermark', v_doc.marks -> 'watermark',
    'signature_rule', v_doc.marks -> 'signature_rule',
    'template', coalesce(v_template.body_ref, v_doc.marks ->> 'template'),
    'template_version', coalesce(v_template.version, (v_doc.marks ->> 'template_version')::int),
    'stamps', to_jsonb(credentials.stamps_for(p_document)),
    'data', v_doc.data,
    'superseded_by', (select d.reference from credentials.documents d where d.id = v_doc.superseded_by),
    'revoked_reason', v_doc.revoked_reason);
end;
$$;

comment on function credentials.document_view is
  'D99: the render payload a PDF template consumes, with the marks, stamps and verification URL from data.';

-- D99: the public verification page. It works for anon and shows only the minimal fields.
create or replace function credentials.verify(p_reference text)
returns table (
  reference text,
  document_type credentials.document_type,
  status credentials.document_status,
  valid boolean,
  holder text,
  programme text,
  level catalogue.level_code,
  issued_on date,
  superseded_by text,
  revoked_reason text
)
language plpgsql
security definer
set search_path = core, credentials, catalogue, pg_temp
as $$
begin
  insert into credentials.verification_lookups (reference, found)
  select p_reference, exists (select 1 from credentials.documents d where d.reference = p_reference);

  return query
    select d.reference, d.document_type, d.status,
           d.status = 'issued' as valid,
           d.holder_name,
           p.name,
           d.level,
           d.issued_at::date,
           (select s.reference from credentials.documents s where s.id = d.superseded_by),
           d.revoked_reason
      from credentials.documents d
      left join catalogue.programmes p on p.id = d.programme_id
     where d.reference = p_reference;
end;
$$;

comment on function credentials.verify is
  'D99: the public verification page reads one reference and returns validity, status and the minimal fields.';

create or replace function credentials.reissue(p_document uuid, p_reason text)
returns uuid
language plpgsql
security definer
set search_path = core, credentials, audit, pg_temp
as $$
declare
  v_old credentials.documents;
  v_new uuid;
begin
  if not core.has_any_role(array['Registrar', 'SuperAdmin']::core.role_type[]) then
    raise exception 'Only the Registrar re-issues a document (D99)' using errcode = '42501';
  end if;

  select * into v_old from credentials.documents where id = p_document for update;
  if v_old.id is null then
    raise exception 'Unknown document %', p_document using errcode = '23503';
  end if;
  if v_old.status <> 'issued' then
    raise exception 'Only an issued document is re-issued (D99)' using errcode = '23514';
  end if;

  v_new := credentials.record_document(v_old.document_type, v_old.person_id, v_old.data,
                                       v_old.programme_id, v_old.level_run_id, v_old.level,
                                       v_old.source_table, v_old.source_id, v_old.specimen);

  update credentials.documents
     set supersedes_id = v_old.id, data = v_old.data || jsonb_build_object('reissue_reason', p_reason)
   where id = v_new;
  update credentials.documents
     set status = 'superseded', superseded_by = v_new
   where id = v_old.id;

  perform audit.log('credentials.document_reissued', 'document', v_new::text,
                    jsonb_build_object('replaces', v_old.reference, 'reason', p_reason));
  return v_new;
end;
$$;

comment on function credentials.reissue is
  'D99: a re-issue keeps the old record and marks it superseded, so the original always verifies.';

create or replace function credentials.revoke(p_document uuid, p_reason text)
returns void
language plpgsql
security definer
set search_path = core, credentials, audit, pg_temp
as $$
declare
  v_doc credentials.documents;
begin
  if not core.has_any_role(array['Registrar', 'SuperAdmin']::core.role_type[]) then
    raise exception 'Only the Registrar revokes a document (D99)' using errcode = '42501';
  end if;

  select * into v_doc from credentials.documents where id = p_document for update;
  if v_doc.id is null then
    raise exception 'Unknown document %', p_document using errcode = '23503';
  end if;
  if v_doc.status = 'revoked' then
    return;
  end if;

  update credentials.documents
     set status = 'revoked', revoked_at = now(), revoked_by = core.current_actor(),
         revoked_reason = p_reason
   where id = p_document;

  perform audit.log('credentials.document_revoked', 'document', p_document::text, null,
                    jsonb_build_object('reference', v_doc.reference, 'reason', p_reason));
  perform core.emit_event('document.revoked', 1, 'document', p_document,
    jsonb_build_object('reference', v_doc.reference, 'reason', p_reason));
end;
$$;

create or replace function credentials.owns_document(p_document uuid, p_user uuid default core.current_actor())
returns boolean
language sql
stable
security definer
set search_path = credentials, pg_temp
as $$
  select exists (select 1 from credentials.documents d where d.id = p_document and d.person_id = p_user);
$$;
