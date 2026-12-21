-- G: Row Level Security on every credentials table, default deny (Pack S3).
-- Documents are read by their holder and by the registry; the public sees only credentials.verify (D99).

create or replace function credentials.is_registry_staff(p_user uuid default core.current_actor())
returns boolean
language sql
stable
security definer
set search_path = core, pg_temp
as $$
  select core.has_any_role(array['Registrar', 'AcademicDirector', 'SuperAdmin']::core.role_type[], null, null, p_user);
$$;

create or replace function credentials.is_career_services(p_user uuid default core.current_actor())
returns boolean
language sql
stable
security definer
set search_path = core, pg_temp
as $$
  select core.has_any_role(array['CareerServicesOfficer', 'SuperAdmin']::core.role_type[], null, null, p_user);
$$;

comment on function credentials.is_registry_staff is
  'G §11: the Registrar issues and reads documents, the Academic Director countersigns, the Super Admin acts everywhere.';

alter table credentials.vault_assets enable row level security;
alter table credentials.brand_tokens enable row level security;
alter table credentials.stamps enable row level security;
alter table credentials.templates enable row level security;
alter table credentials.document_marks enable row level security;
alter table credentials.number_sequences enable row level security;
alter table credentials.documents enable row level security;
alter table credentials.verification_lookups enable row level security;
alter table credentials.signing_certificates enable row level security;
alter table credentials.signatures enable row level security;
alter table credentials.clearances enable row level security;
alter table credentials.release_batches enable row level security;
alter table credentials.document_requests enable row level security;
alter table credentials.badges enable row level security;
alter table credentials.portfolio_items enable row level security;
alter table credentials.work_consents enable row level security;

-- The Vault: closed to everyone but the Super Admin, with a read-only public copy (CF20).
drop policy if exists vault_assets_staff on credentials.vault_assets;
create policy vault_assets_staff on credentials.vault_assets
  for select to authenticated
  using (credentials.is_registry_staff() or core.has_role('SystemAdmin'));

drop policy if exists vault_assets_public on credentials.vault_assets;
create policy vault_assets_public on credentials.vault_assets
  for select to anon, authenticated
  using (is_public_copy);

-- Brand tokens and stamps feed the public brand kit (D98).
drop policy if exists brand_tokens_read on credentials.brand_tokens;
create policy brand_tokens_read on credentials.brand_tokens
  for select to anon, authenticated using (true);

drop policy if exists stamps_read on credentials.stamps;
create policy stamps_read on credentials.stamps
  for select to anon, authenticated using (true);

drop policy if exists templates_read on credentials.templates;
create policy templates_read on credentials.templates
  for select to authenticated using (credentials.is_registry_staff());

drop policy if exists document_marks_read on credentials.document_marks;
create policy document_marks_read on credentials.document_marks
  for select to authenticated using (true);

drop policy if exists number_sequences_read on credentials.number_sequences;
create policy number_sequences_read on credentials.number_sequences
  for select to authenticated using (credentials.is_registry_staff());

-- A document is read by its holder and by the registry (D99).
drop policy if exists documents_self on credentials.documents;
create policy documents_self on credentials.documents
  for select to authenticated
  using (person_id = core.current_actor() or credentials.is_registry_staff());

-- §11: the office that renders a document reads it back.
drop policy if exists documents_finance on credentials.documents;
create policy documents_finance on credentials.documents
  for select to authenticated
  using (core.has_any_role(array['FinanceOfficer', 'SuperAdmin']::core.role_type[])
         and document_type in ('invoice', 'receipt', 'credit_note', 'refund_note'));

drop policy if exists documents_admissions on credentials.documents;
create policy documents_admissions on credentials.documents
  for select to authenticated
  using (core.has_any_role(array['AdmissionOfficer', 'SuperAdmin']::core.role_type[])
         and document_type in ('admission_letter', 'scholarship_letter', 'sponsor_confirmation',
                               'sponsor_results_report'));

drop policy if exists documents_programme on credentials.documents;
create policy documents_programme on credentials.documents
  for select to authenticated
  using (core.has_any_role(array['ProgrammeLead', 'SuperAdmin']::core.role_type[])
         and document_type in ('appointment_letter', 'certificate_of_service', 'reference_letter'));

drop policy if exists documents_career on credentials.documents;
create policy documents_career on credentials.documents
  for select to authenticated
  using (core.has_any_role(array['CareerServicesOfficer', 'SuperAdmin']::core.role_type[])
         and document_type = 'reference_letter');

drop policy if exists signing_certificates_read on credentials.signing_certificates;
create policy signing_certificates_read on credentials.signing_certificates
  for select to authenticated
  using (holder = core.current_actor() or credentials.is_registry_staff());

drop policy if exists signatures_read on credentials.signatures;
create policy signatures_read on credentials.signatures
  for select to authenticated
  using (credentials.owns_document(document_id) or credentials.is_registry_staff());

drop policy if exists clearances_self on credentials.clearances;
create policy clearances_self on credentials.clearances
  for select to authenticated
  using (student = core.current_actor() or credentials.is_registry_staff());

drop policy if exists release_batches_read on credentials.release_batches;
create policy release_batches_read on credentials.release_batches
  for select to authenticated
  using (credentials.is_registry_staff());

drop policy if exists document_requests_self on credentials.document_requests;
create policy document_requests_self on credentials.document_requests
  for select to authenticated
  using (student = core.current_actor() or credentials.is_registry_staff());

drop policy if exists badges_self on credentials.badges;
create policy badges_self on credentials.badges
  for select to authenticated
  using (student = core.current_actor() or credentials.is_registry_staff()
         or credentials.is_career_services());

drop policy if exists portfolio_items_self on credentials.portfolio_items;
create policy portfolio_items_self on credentials.portfolio_items
  for select to authenticated
  using (student = core.current_actor() or credentials.is_registry_staff()
         or credentials.is_career_services());

drop policy if exists work_consents_self on credentials.work_consents;
create policy work_consents_self on credentials.work_consents
  for select to authenticated
  using (student = core.current_actor() or credentials.is_registry_staff()
         or credentials.is_career_services());

-- API roles read; every write goes through a scoped function (Pack S3).
grant usage on schema credentials to anon, authenticated;
grant select on all tables in schema credentials to authenticated;
grant select on credentials.vault_assets, credentials.brand_tokens, credentials.stamps to anon;

grant execute on function credentials.verify(text) to anon, authenticated;
grant execute on function credentials.brand_token(text) to anon, authenticated;
grant execute on function credentials.current_asset(credentials.asset_kind, text) to authenticated;

-- The engine itself is internal: only the definer wrappers call it (D99).
revoke all on function credentials.record_document(
  credentials.document_type, uuid, jsonb, uuid, uuid, catalogue.level_code, text, uuid, boolean, uuid
) from public, anon, authenticated;
revoke all on function credentials.next_reference(credentials.document_type) from public, anon, authenticated;
