-- A1: schemas, enums and shared helpers.
-- Sub-Master A sections 4 and 9; Architecture Pack S2 (one schema per group).

create schema if not exists core;
create schema if not exists audit;
create schema if not exists ops;

create extension if not exists pgcrypto with schema extensions;

comment on schema core is 'Group A (Foundation): identity, roles, scope, settings, audit, panels, capacity.';
comment on schema audit is 'Append-only audit log (A9/S9). No other group writes here; every group calls audit.log().';
comment on schema ops is 'Operational records: job runs, tasks. Group K owns the runner; A registers the jobs it ships.';

-- Account kinds and states. The Master Prompt lists active|suspended|closed; `invited` is
-- the pre-factor state required by D18 (an active staff account cannot exist without a factor).
do $idem$ begin
  create type core.account_kind as enum ('staff', 'student', 'sponsor', 'employer');
exception when duplicate_object then null; end $idem$;
do $idem$ begin
  create type core.account_status as enum ('invited', 'active', 'suspended', 'closed', 'fee_cleared', 'full');
exception when duplicate_object then null; end $idem$;

-- The 17 role types (Master Prompt §4, D100 adds Invigilator).
do $idem$ begin
  create type core.role_type as enum (
    'AcademicDirector', 'ProgrammeLead', 'Instructor', 'MentorTA', 'AssociateModerator',
    'AdmissionOfficer', 'ExaminationOfficer', 'Registrar', 'FinanceOfficer',
    'CurriculumQualityLead', 'CareerServicesOfficer', 'AlumniCommsOfficer', 'Support',
    'SuperAdmin', 'SystemAdmin', 'DataProtectionOfficer', 'Invigilator'
  );
exception when duplicate_object then null; end $idem$;

do $idem$ begin
  create type core.org_unit_type as enum (
    'Academy', 'Domain', 'ProgrammeFamily', 'Programme', 'Course', 'Cohort', 'Section'
  );
exception when duplicate_object then null; end $idem$;

do $idem$ begin
  create type core.role_status as enum ('active', 'acting', 'revoked', 'expired');
exception when duplicate_object then null; end $idem$;

do $idem$ begin
  create type core.factor_type as enum ('totp', 'passkey', 'email_code');
exception when duplicate_object then null; end $idem$;

do $idem$ begin
  create type core.identity_check_kind as enum ('video', 'selfie_vs_passport_photo', 'not_applicable');
exception when duplicate_object then null; end $idem$;

do $idem$ begin
  create type core.factor_reset_status as enum ('pending', 'approved', 'refused');
exception when duplicate_object then null; end $idem$;

do $idem$ begin
  create type core.panel_type as enum ('malpractice_conduct', 'appeals', 'scholarship');
exception when duplicate_object then null; end $idem$;
do $idem$ begin
  create type core.panel_status as enum ('open', 'decided', 'cancelled');
exception when duplicate_object then null; end $idem$;
do $idem$ begin
  create type core.panel_role as enum ('chair', 'member', 'non_voting');
exception when duplicate_object then null; end $idem$;

do $idem$ begin
  create type core.recusal_reason as enum (
    'taught', 'marked', 'moderated', 'investigated', 'recommended', 'personal_interest',
    'handled_under_other_role'
  );
exception when duplicate_object then null; end $idem$;

do $idem$ begin
  create type core.delegation_status as enum ('active', 'ended', 'revoked');
exception when duplicate_object then null; end $idem$;

do $idem$ begin
  create type core.setting_value_type as enum (
    'integer', 'number', 'boolean', 'string', 'json', 'days', 'minutes', 'percent', 'money_ngn'
  );
exception when duplicate_object then null; end $idem$;

do $idem$ begin
  create type core.session_context as enum ('general', 'exam', 'privileged');
exception when duplicate_object then null; end $idem$;

do $idem$ begin
  create type core.job_run_status as enum ('running', 'succeeded', 'failed');
exception when duplicate_object then null; end $idem$;

do $idem$ begin
  create type core.task_status as enum ('open', 'in_progress', 'done', 'cancelled');
exception when duplicate_object then null; end $idem$;

do $idem$ begin
  create type core.notification_channel as enum ('email', 'sms', 'in_app');
exception when duplicate_object then null; end $idem$;

-- Housekeeping -----------------------------------------------------------------

create or replace function core.set_updated_at()
returns trigger
language plpgsql
as $$
begin
  new.updated_at := now();
  return new;
end;
$$;

comment on function core.set_updated_at() is 'BEFORE UPDATE trigger helper.';

create or replace function core.current_actor()
returns uuid
language sql
stable
as $$
  select (nullif(current_setting('request.jwt.claims', true), '')::jsonb ->> 'sub')::uuid
$$;

comment on function core.current_actor() is 'The authenticated user id from the request JWT, or null for jobs and service calls.';
