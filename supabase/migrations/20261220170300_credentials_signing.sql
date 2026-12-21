-- G3: PKI certificates, the signing path and revocation (D99, CF22, Gate L8c).
-- The key never enters the database: only the certificate metadata and the signature record do.

create table if not exists credentials.signing_certificates (
  id uuid primary key default gen_random_uuid(),
  holder uuid not null references core.profiles (user_id),
  role core.role_type not null,
  serial text not null unique,
  issuer text not null,
  ca_ref text,
  valid_from date not null,
  valid_to date not null,
  status credentials.certificate_status not null default 'active',
  renewed_from uuid references credentials.signing_certificates (id),
  registered_by uuid references core.profiles (user_id),
  registered_at timestamptz not null default now(),
  revoked_at timestamptz,
  revoked_reason text,
  check (valid_to > valid_from)
);

create index if not exists signing_certificates_holder_idx on credentials.signing_certificates (holder, status);

comment on table credentials.signing_certificates is
  'X.509 certificate metadata per signatory. There is no key column: the private key never leaves the key service (D99, K).';

create table if not exists credentials.signatures (
  id uuid primary key default gen_random_uuid(),
  document_id uuid not null references credentials.documents (id) on delete cascade,
  certificate_id uuid not null references credentials.signing_certificates (id),
  signer uuid not null references core.profiles (user_id),
  signer_role core.role_type not null,
  digest text not null,
  signed_at timestamptz not null default now(),
  requested_by uuid references core.profiles (user_id),
  unique (document_id, certificate_id)
);

comment on table credentials.signatures is
  'One cryptographic signature per signatory per document; a stamp never replaces it (D99).';

create or replace function credentials.register_certificate(
  p_holder uuid,
  p_role core.role_type,
  p_serial text,
  p_issuer text,
  p_valid_from date,
  p_valid_to date,
  p_ca_ref text default null
)
returns uuid
language plpgsql
security definer
set search_path = core, credentials, audit, pg_temp
as $$
declare
  v_id uuid;
begin
  if not core.has_any_role(array['SuperAdmin', 'SystemAdmin']::core.role_type[]) then
    raise exception 'Only the Super Admin registers a signing certificate (D99)' using errcode = '42501';
  end if;
  if p_role not in ('Registrar', 'AcademicDirector', 'ProgrammeLead') then
    raise exception 'Only the Registrar, the Academic Director and a Programme Lead sign documents (D99)'
      using errcode = '23514';
  end if;
  if p_valid_to <= current_date then
    raise exception 'A signing certificate must still be valid (D99)' using errcode = '23514';
  end if;

  insert into credentials.signing_certificates
    (holder, role, serial, issuer, ca_ref, valid_from, valid_to, registered_by)
  values (p_holder, p_role, p_serial, p_issuer, p_ca_ref, p_valid_from, p_valid_to, core.current_actor())
  returning id into v_id;

  perform audit.log('credentials.certificate_registered', 'signing_certificate', v_id::text, null,
                    jsonb_build_object('holder', p_holder, 'role', p_role, 'serial', p_serial,
                                       'valid_to', p_valid_to));
  return v_id;
end;
$$;

comment on function credentials.register_certificate is
  'D99: a certificate comes from the recognised CA at Gate L8c; a backup signatory has their own, never a shared one.';

create or replace function credentials.active_certificate(p_holder uuid, p_role core.role_type default null)
returns credentials.signing_certificates
language sql
stable
security definer
set search_path = credentials, pg_temp
as $$
  select c.*
    from credentials.signing_certificates c
   where c.holder = p_holder
     and (p_role is null or c.role = p_role)
     and c.status = 'active'
     and c.valid_from <= current_date
     and c.valid_to >= current_date
   order by c.valid_to desc
   limit 1;
$$;

create or replace function credentials.certificate_usable(p_certificate uuid)
returns boolean
language sql
stable
security definer
set search_path = credentials, pg_temp
as $$
  select exists (
    select 1 from credentials.signing_certificates c
     where c.id = p_certificate
       and c.status = 'active'
       and c.valid_from <= current_date
       and c.valid_to >= current_date);
$$;

comment on function credentials.certificate_usable is
  'D99: a revoked or expired certificate never signs; the signing job refuses it.';

create or replace function credentials.sign_document(p_document uuid, p_certificate uuid)
returns uuid
language plpgsql
security definer
set search_path = core, credentials, audit, pg_temp
as $$
declare
  v_doc credentials.documents;
  v_cert credentials.signing_certificates;
  v_rule credentials.signature_rule;
  v_id uuid;
begin
  select * into v_doc from credentials.documents where id = p_document;
  if v_doc.id is null then
    raise exception 'Unknown document %', p_document using errcode = '23503';
  end if;
  if v_doc.status <> 'issued' then
    raise exception 'Only an issued document is signed (D99)' using errcode = '23514';
  end if;

  select * into v_cert from credentials.signing_certificates where id = p_certificate;
  if v_cert.id is null then
    raise exception 'Unknown signing certificate %', p_certificate using errcode = '23503';
  end if;
  if not credentials.certificate_usable(p_certificate) then
    raise exception 'A revoked or expired certificate never signs (D99)' using errcode = '23514';
  end if;
  if v_cert.holder <> core.current_actor() and not core.is_privileged_context() then
    raise exception 'A signature is made by the certificate holder (D99)' using errcode = '42501';
  end if;

  select signature_rule into v_rule from credentials.document_marks where document_type = v_doc.document_type;
  if v_rule in ('none', 'system') then
    raise exception '% carries no PKI signature (D99)', v_doc.document_type using errcode = '23514';
  end if;

  insert into credentials.signatures (document_id, certificate_id, signer, signer_role, digest, requested_by)
  values (p_document, p_certificate, v_cert.holder, v_cert.role,
          encode(sha256((v_doc.reference || '|' || v_doc.data::text)::bytea), 'hex'),
          core.current_actor())
  on conflict (document_id, certificate_id) do nothing
  returning id into v_id;

  if v_id is null then
    select id into v_id from credentials.signatures
     where document_id = p_document and certificate_id = p_certificate;
  else
    perform audit.log('credentials.document_signed', 'document', p_document::text, null,
                      jsonb_build_object('signer', v_cert.holder, 'role', v_cert.role,
                                         'serial', v_cert.serial));
    perform core.emit_event('document.signed', 1, 'document', p_document,
      jsonb_build_object('reference', v_doc.reference, 'role', v_cert.role));
  end if;
  return v_id;
end;
$$;

comment on function credentials.sign_document is
  'D99: a signature records the holder, the certificate, the digest and who requested it; the key is never exposed.';

create or replace function credentials.signature_satisfied(
  p_type credentials.document_type,
  p_signed core.role_type[]
)
returns boolean
language plpgsql
stable
security definer
set search_path = credentials, pg_temp
as $$
declare
  v_rule credentials.signature_rule;
begin
  select signature_rule into v_rule from credentials.document_marks where document_type = p_type;
  return case v_rule
    when 'registrar_and_director' then
      array['Registrar', 'AcademicDirector']::core.role_type[] <@ p_signed
    when 'registrar_or_director' then
      p_signed && array['Registrar', 'AcademicDirector']::core.role_type[]
    when 'director_or_programme_lead' then
      p_signed && array['AcademicDirector', 'ProgrammeLead']::core.role_type[]
    when 'registrar' then 'Registrar'::core.role_type = any (p_signed)
    when 'director' then 'AcademicDirector'::core.role_type = any (p_signed)
    when 'none' then true
    when 'system' then true
    else true
  end;
end;
$$;

comment on function credentials.signature_satisfied is
  'D99: the signature rule of the type decides whether the signatures collected are enough (and/or rules as data).';

create or replace function credentials.signature_state(p_document uuid)
returns text
language plpgsql
stable
security definer
set search_path = core, credentials, pg_temp
as $$
declare
  v_type credentials.document_type;
  v_rule credentials.signature_rule;
  v_signed core.role_type[];
begin
  select document_type into v_type from credentials.documents where id = p_document;
  if v_type is null then
    raise exception 'Unknown document %', p_document using errcode = '23503';
  end if;

  select signature_rule into v_rule from credentials.document_marks where document_type = v_type;
  if v_rule in ('none', 'system') then
    return 'not_required';
  end if;

  select coalesce(array_agg(distinct s.signer_role), '{}') into v_signed
    from credentials.signatures s where s.document_id = p_document;

  if credentials.signature_satisfied(v_type, v_signed) then
    return 'signed';
  elsif coalesce(array_length(v_signed, 1), 0) = 0 then
    return 'unsigned';
  end if;
  return 'partial';
end;
$$;

comment on function credentials.signature_state is
  'D99: unsigned, partial or signed against the required signatories of the document type.';

create or replace function credentials.assert_signed(p_document uuid)
returns void
language plpgsql
stable
security definer
set search_path = credentials, pg_temp
as $$
begin
  if credentials.signature_state(p_document) not in ('signed', 'not_required') then
    raise exception 'The document is not fully signed (D99)' using errcode = '23514';
  end if;
end;
$$;

create or replace function credentials.revoke_certificate(p_certificate uuid, p_reason text)
returns void
language plpgsql
security definer
set search_path = core, credentials, audit, pg_temp
as $$
declare
  v_cert credentials.signing_certificates;
begin
  if not core.has_any_role(array['SuperAdmin', 'SystemAdmin', 'Registrar']::core.role_type[]) then
    raise exception 'Only the Registrar or the Super Admin revokes a signing certificate (D99)'
      using errcode = '42501';
  end if;

  select * into v_cert from credentials.signing_certificates where id = p_certificate for update;
  if v_cert.id is null then
    raise exception 'Unknown signing certificate %', p_certificate using errcode = '23503';
  end if;
  if v_cert.status = 'revoked' then
    return;
  end if;

  update credentials.signing_certificates
     set status = 'revoked', revoked_at = now(), revoked_reason = p_reason
   where id = p_certificate;

  perform audit.log('credentials.certificate_revoked', 'signing_certificate', p_certificate::text, null,
                    jsonb_build_object('holder', v_cert.holder, 'serial', v_cert.serial, 'reason', p_reason));
  perform core.emit_event('certificate.revoked', 1, 'signing_certificate', p_certificate,
    jsonb_build_object('serial', v_cert.serial, 'reason', p_reason));
end;
$$;

comment on function credentials.revoke_certificate is
  'D99: a certificate is revoked at once when the holder''s role ends; documents already signed stay time-stamped.';

create or replace function credentials.certificates_expiring(p_days integer default null)
returns table (certificate_id uuid, holder uuid, role core.role_type, serial text, valid_to date, days_left integer)
language sql
stable
security definer
set search_path = core, credentials, pg_temp
as $$
  select c.id, c.holder, c.role, c.serial, c.valid_to, (c.valid_to - current_date)::int
    from credentials.signing_certificates c
   where c.status = 'active'
     and c.valid_to - current_date
         <= coalesce(p_days, coalesce(core.get_setting_int('credentials.signing_renewal_days'), 60))
   order by c.valid_to;
$$;

comment on function credentials.certificates_expiring is
  'D99: the renewal alert lists every active certificate inside the alert window (60 days as data).';
