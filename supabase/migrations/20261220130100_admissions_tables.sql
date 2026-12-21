-- C: the people and the path from a lead to an enrolled student (§3 data model, §8).

create sequence if not exists admissions.student_id_seq start 100000;

create table if not exists admissions.persons (
  student_id text primary key,
  user_id uuid unique references auth.users(id) on delete set null,
  full_name text,
  date_of_birth date,
  country_code char(2),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

comment on table admissions.persons is
  'A lifetime Student ID per person (D50); the account is linked when one exists, and survives it.';

create table if not exists admissions.leads (
  id uuid primary key default gen_random_uuid(),
  contact text not null,
  phone text,
  consent jsonb not null default '{}'::jsonb,
  stage admissions.lead_stage not null default 'lead',
  source_campaign text,
  source_partner text,
  referral_code text,
  utm jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists leads_contact_idx on admissions.leads (lower(contact));

create table if not exists admissions.lead_events (
  id uuid primary key default gen_random_uuid(),
  lead_id uuid not null references admissions.leads(id) on delete cascade,
  event admissions.lead_event_type not null,
  detail jsonb not null default '{}'::jsonb,
  at timestamptz not null default now()
);

create table if not exists admissions.webinars (
  id uuid primary key default gen_random_uuid(),
  domain_id uuid not null references core.org_units(id),
  starts_at timestamptz not null,
  recording_ref text,
  consent_notice_version text,
  created_at timestamptz not null default now()
);

create table if not exists admissions.interest_list (
  id uuid primary key default gen_random_uuid(),
  contact text not null,
  reason admissions.interest_reason not null,
  programme_id uuid references catalogue.programmes(id),
  notified_at timestamptz,
  created_at timestamptz not null default now()
);

create table if not exists admissions.readiness_results (
  id uuid primary key default gen_random_uuid(),
  lead_id uuid references admissions.leads(id) on delete cascade,
  application_id uuid,
  browser text,
  os text,
  memory_mb integer,
  mbps numeric(6, 2),
  screen text,
  camera boolean,
  microphone boolean,
  outcome text not null,
  consent boolean not null default false,
  created_at timestamptz not null default now()
);

create table if not exists admissions.applications (
  id uuid primary key default gen_random_uuid(),
  person_id text not null references admissions.persons(student_id),
  user_id uuid references auth.users(id) on delete set null,
  lead_id uuid references admissions.leads(id),
  programme_id uuid not null references catalogue.programmes(id),
  level_run_id uuid not null references catalogue.level_runs(id),
  entry_route catalogue.entry_route not null default 'standard',
  status admissions.application_status not null default 'draft',
  submitted_at timestamptz,
  decided_at timestamptz,
  decided_by uuid references auth.users(id),
  decision_reason text,
  source_campaign text,
  source_partner text,
  referral_code text,
  utm jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists applications_queue_idx on admissions.applications (status, submitted_at);
create index if not exists applications_person_idx on admissions.applications (person_id);

create table if not exists admissions.application_documents (
  id uuid primary key default gen_random_uuid(),
  application_id uuid not null references admissions.applications(id) on delete cascade,
  doc_type admissions.document_type not null,
  file_ref text not null,
  verification_status admissions.verification_status not null default 'pending',
  verified_by uuid references auth.users(id),
  verified_at timestamptz,
  created_at timestamptz not null default now()
);

create index if not exists documents_pending_idx on admissions.application_documents (verification_status);

create table if not exists admissions.verification_results (
  id uuid primary key default gen_random_uuid(),
  document_id uuid not null references admissions.application_documents(id) on delete cascade,
  provider text not null,
  outcome text not null,
  score numeric(5, 2),
  raw_ref text,
  created_at timestamptz not null default now()
);

comment on table admissions.verification_results is
  'Adapter output only (CF22). The provider never decides: the Admission Officer records the decision.';

create table if not exists admissions.direct_entry_signoffs (
  application_id uuid primary key references admissions.applications(id) on delete cascade,
  programme_lead uuid not null references auth.users(id),
  decision admissions.signoff_decision not null,
  note text,
  at timestamptz not null default now()
);

create table if not exists admissions.offers (
  id uuid primary key default gen_random_uuid(),
  application_id uuid not null unique references admissions.applications(id) on delete cascade,
  sent_at timestamptz not null default now(),
  expires_at timestamptz not null,
  accepted_at timestamptz,
  answer admissions.offer_answer not null default 'pending',
  channel_email boolean not null default true,
  channel_sms boolean not null default true
);

create table if not exists admissions.level_payments (
  id uuid primary key default gen_random_uuid(),
  application_id uuid not null references admissions.applications(id) on delete cascade,
  level catalogue.level_code not null,
  reference text not null unique,
  amount_ngn numeric(12, 2),
  paid_at timestamptz not null default now(),
  recorded_by uuid references auth.users(id)
);

comment on table admissions.level_payments is
  'C records that F reported a paid installment. The money itself belongs to group F.';

create table if not exists admissions.number_sequences (
  intake_year integer not null,
  programme_code text not null,
  last_value integer not null default 0,
  primary key (intake_year, programme_code)
);

create table if not exists admissions.enrolments (
  id uuid primary key default gen_random_uuid(),
  person_id text not null references admissions.persons(student_id),
  application_id uuid references admissions.applications(id),
  programme_id uuid not null references catalogue.programmes(id),
  admission_number text not null unique,
  intake_year integer not null,
  issued_at timestamptz not null default now(),
  superseded_by uuid references admissions.enrolments(id),
  entry_route catalogue.entry_route not null default 'standard',
  level_run_id uuid references catalogue.level_runs(id),
  fee_cap_ngn numeric(12, 2),
  created_at timestamptz not null default now()
);

create index if not exists enrolments_person_idx on admissions.enrolments (person_id);

create table if not exists admissions.waitlist (
  id uuid primary key default gen_random_uuid(),
  level_run_id uuid not null references catalogue.level_runs(id) on delete cascade,
  application_id uuid not null unique references admissions.applications(id) on delete cascade,
  position integer not null,
  since timestamptz not null default now()
);

create table if not exists admissions.country_controls (
  country_code char(2) primary key,
  blocked boolean not null default true,
  reason text not null,
  decided_by uuid references auth.users(id),
  decided_at timestamptz not null default now()
);

comment on table admissions.country_controls is
  'D78: paid enrolment is open everywhere except a country the gateway or the law blocks. Empty at launch.';

create table if not exists admissions.sponsor_accounts (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  type admissions.sponsor_type not null,
  contact_user uuid references auth.users(id),
  contact_email text not null,
  status admissions.sponsor_status not null default 'active',
  created_at timestamptz not null default now()
);

create table if not exists admissions.sponsor_seats (
  id uuid primary key default gen_random_uuid(),
  sponsor_id uuid not null references admissions.sponsor_accounts(id) on delete cascade,
  family_id uuid not null references catalogue.programme_families(id),
  intake_id uuid not null references catalogue.intakes(id),
  seats integer not null check (seats > 0),
  invoice_ref text,
  discount_pct numeric(5, 2) not null default 0,
  created_at timestamptz not null default now()
);

create table if not exists admissions.sponsor_nominations (
  id uuid primary key default gen_random_uuid(),
  sponsor_id uuid not null references admissions.sponsor_accounts(id) on delete cascade,
  seat_id uuid references admissions.sponsor_seats(id) on delete set null,
  email text not null,
  application_id uuid references admissions.applications(id),
  status admissions.nomination_status not null default 'invited',
  created_at timestamptz not null default now()
);

create table if not exists admissions.family_change_requests (
  id uuid primary key default gen_random_uuid(),
  student uuid not null references auth.users(id),
  application_id uuid references admissions.applications(id),
  from_programme uuid not null references catalogue.programmes(id),
  to_programme uuid not null references catalogue.programmes(id),
  kind admissions.change_kind not null,
  receiving_pl_confirmation uuid references auth.users(id),
  equivalence_note text,
  status admissions.change_status not null default 'requested',
  decided_by uuid references auth.users(id),
  decided_at timestamptz,
  note text,
  created_at timestamptz not null default now()
);

create table if not exists admissions.leave_records (
  id uuid primary key default gen_random_uuid(),
  student uuid not null references auth.users(id),
  from_run uuid not null references catalogue.level_runs(id),
  to_run uuid references catalogue.level_runs(id),
  reason text not null,
  evidence_ref text,
  status admissions.leave_status not null default 'requested',
  held_credit_ngn numeric(12, 2),
  voided_attempt boolean not null default false,
  decided_by uuid references auth.users(id),
  decided_at timestamptz,
  note text,
  created_at timestamptz not null default now()
);

create table if not exists admissions.readmissions (
  id uuid primary key default gen_random_uuid(),
  person_id text not null references admissions.persons(student_id),
  prior_enrolment uuid references admissions.enrolments(id),
  programme_id uuid not null references catalogue.programmes(id),
  credited_levels catalogue.level_code[] not null default '{}',
  decision admissions.readmission_decision not null,
  decided_by uuid references auth.users(id),
  decided_at timestamptz,
  note text,
  created_at timestamptz not null default now()
);

create table if not exists admissions.appeals (
  id uuid primary key default gen_random_uuid(),
  application_id uuid not null references admissions.applications(id) on delete cascade,
  panel_id uuid references core.panels(id),
  status admissions.appeal_status not null default 'open',
  ground text,
  decided_at timestamptz,
  created_at timestamptz not null default now()
);

create table if not exists admissions.proof_requests (
  id uuid primary key default gen_random_uuid(),
  student uuid not null references auth.users(id),
  requested_at timestamptz not null default now(),
  due_on date not null,
  issued_at timestamptz,
  reference text,
  status admissions.proof_status not null default 'requested'
);

create index if not exists proof_requests_student_idx on admissions.proof_requests (student, requested_at);

-- One row per reminder, so a job that runs twice still reminds once (CF10).
create table if not exists admissions.reminders (
  id uuid primary key default gen_random_uuid(),
  application_id uuid not null references admissions.applications(id) on delete cascade,
  day integer not null,
  sent_at timestamptz not null default now(),
  unique (application_id, day)
);

comment on table admissions.reminders is
  'CF10: the 3-day and 10-day draft reminders, recorded once per draft and mark.';
