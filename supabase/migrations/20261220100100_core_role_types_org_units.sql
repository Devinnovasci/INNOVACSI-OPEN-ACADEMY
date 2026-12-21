-- A1/A2: role type registry (data) and the scope tree every RoleAssignment binds to.

create table if not exists core.role_types (
  code core.role_type primary key,
  label text not null,
  pay_tier text not null check (pay_tier in ('A', 'B', 'C', 'D', 'E')),
  scope_unit_types core.org_unit_type[] not null,
  requires_scope_end boolean not null default false,
  requires_phishing_resistant_factor boolean not null default false,
  description text not null,
  created_at timestamptz not null default now()
);

comment on table core.role_types is
  'The 17 role types as data (Master Prompt §4, D87 tiers, D18 factors, D25/D100 time-boxing). Changed only by migration.';

insert into core.role_types
  (code, label, pay_tier, scope_unit_types, requires_scope_end, requires_phishing_resistant_factor, description)
values
  ('AcademicDirector', 'Academic Director', 'A', '{Academy}', false, false,
   'Approves programmes and standards, chairs panels, decides expulsion and programme approval, approves each intake run list.'),
  ('ProgrammeLead', 'Programme Lead', 'A', '{Domain,ProgrammeFamily}', false, false,
   'One Domain or one programme family (D69): curriculum, instructors, mentors, moderation, staffing proposals.'),
  ('Instructor', 'Instructor', 'C', '{Course,Cohort,Section}', true, false,
   'Builds and teaches assigned courses; marks own section; time-boxed to the final result date plus 7 days (D25).'),
  ('MentorTA', 'Mentor / Teaching Assistant', 'C', '{Course,Cohort,Section}', true, false,
   'Supports students through orientation and office hours; never awards marks (D35).'),
  ('AssociateModerator', 'Associate Moderator', 'C', '{Course,Cohort,Section}', true, false,
   'Samples projects and second-marks; never moderates work they taught or marked (D70, D106).'),
  ('Invigilator', 'Invigilator', 'C', '{Cohort,Section}', true, false,
   'Watches one human-proctored sitting; scope ends 7 days after the sitting (D100).'),
  ('AdmissionOfficer', 'Admission Officer', 'A', '{Academy}', false, false,
   'Applications, document checks, decisions, scholarship intake, leads and sponsor registration.'),
  ('ExaminationOfficer', 'Examination Officer', 'A', '{Academy}', false, false,
   'Question banks, tests, exams, proctoring, remarking, malpractice evidence files, accommodations.'),
  ('Registrar', 'Registrar', 'A', '{Academy}', false, true,
   'Cohorts, level runs, records, results publication, documents, run list, certificate clearance.'),
  ('FinanceOfficer', 'Finance Officer', 'A', '{Academy}', false, true,
   'Fees, payments, refunds, contracts, run costs, scholarships feasibility, payout batches.'),
  ('CurriculumQualityLead', 'Curriculum and Quality Lead', 'A', '{Academy}', false, false,
   'Course quality review, content-hours validator, annual course review, batch sampling.'),
  ('CareerServicesOfficer', 'Career Services Officer', 'B', '{Academy}', false, false,
   'Portfolio reviews, career guidance, employer partners and credential sharing.'),
  ('AlumniCommsOfficer', 'Alumni and Communications Officer', 'B', '{Academy}', false, false,
   'Alumni portal, referral programme, newsletters, public-site content.'),
  ('Support', 'Support', 'A', '{Academy}', false, false,
   'Helpdesk, at-risk follow-up, conduct report intake, identity-checked account recovery.'),
  ('SuperAdmin', 'Super Admin', 'D', '{Academy}', false, true,
   'Creates every staff account and assigns roles; owns the Asset Vault. Platform only.'),
  ('SystemAdmin', 'System Admin', 'A', '{Academy}', false, true,
   'Deployments, backups, secrets, integrations, job monitor, on-call rota.'),
  ('DataProtectionOfficer', 'Data Protection Officer', 'E', '{Academy}', false, false,
   'Read-only privacy role (D83): registers, rights and breach cases; cannot hold any other role.')
on conflict do nothing;

create table if not exists core.org_units (
  id uuid primary key default gen_random_uuid(),
  unit_type core.org_unit_type not null,
  parent_id uuid references core.org_units(id) on delete restrict,
  code text not null,
  name text not null,
  status text not null default 'active' check (status in ('active', 'phased_out', 'archived')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (unit_type, code)
);

comment on table core.org_units is
  'The scope tree a RoleAssignment binds to (Academy > Domain > ProgrammeFamily > Programme > Cohort > Section, with Course cross-listed). Owned by A; groups B to H attach their records through core.entity_scopes.';

create index if not exists org_units_parent_idx on core.org_units (parent_id);

drop trigger if exists org_units_set_updated_at on core.org_units;
create trigger org_units_set_updated_at
  before update on core.org_units
  for each row execute function core.set_updated_at();

-- The single Academy root. Everything else hangs beneath it.
insert into core.org_units (unit_type, parent_id, code, name)
values ('Academy', null, 'ISOA', 'InnovaSci Open Academy')
on conflict do nothing;

create or replace function core.enforce_org_unit_hierarchy()
returns trigger
language plpgsql
as $$
declare
  parent_type core.org_unit_type;
begin
  if new.unit_type = 'Academy' then
    if new.parent_id is not null then
      raise exception 'An Academy unit cannot have a parent' using errcode = '23514';
    end if;
    return new;
  end if;

  if new.parent_id is null then
    raise exception 'A % unit needs a parent', new.unit_type using errcode = '23514';
  end if;

  select unit_type into parent_type from core.org_units where id = new.parent_id;

  if not (
       (new.unit_type = 'Domain' and parent_type = 'Academy')
    or (new.unit_type = 'ProgrammeFamily' and parent_type = 'Domain')
    or (new.unit_type = 'Programme' and parent_type = 'ProgrammeFamily')
    or (new.unit_type = 'Cohort' and parent_type = 'Programme')
    or (new.unit_type = 'Section' and parent_type = 'Cohort')
    or (new.unit_type = 'Course' and parent_type in ('ProgrammeFamily', 'Programme', 'Domain'))
  ) then
    raise exception 'A % unit cannot sit under a % unit', new.unit_type, parent_type
      using errcode = '23514';
  end if;

  return new;
end;
$$;

drop trigger if exists org_units_hierarchy on core.org_units;
create trigger org_units_hierarchy
  before insert or update of unit_type, parent_id on core.org_units
  for each row execute function core.enforce_org_unit_hierarchy();

-- Registers any group's record against an org unit so in_scope() can resolve it.
create table if not exists core.entity_scopes (
  entity_type text not null,
  entity_id uuid not null,
  org_unit_id uuid not null references core.org_units(id) on delete cascade,
  registered_by uuid,
  registered_at timestamptz not null default now(),
  primary key (entity_type, entity_id)
);

comment on table core.entity_scopes is
  'Entity to scope mapping for in_scope(). Groups B to H register their records here (Architecture Pack S3).';

create index if not exists entity_scopes_org_unit_idx on core.entity_scopes (org_unit_id);
