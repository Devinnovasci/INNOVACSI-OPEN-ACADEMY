-- Migration 0001: Core Foundation Schema
-- InnovaSci Open Academy - SM-A Foundation
-- Creates core schema with users, roles, audit, panels, delegation, recusal, student security, settings
-- Enable required extensions
-- pgcrypto lives in its own schema (as on Supabase) so that functions declared
-- with SET search_path = '' can call it as extensions.digest() etc.
CREATE SCHEMA IF NOT EXISTS extensions;

CREATE EXTENSION IF NOT EXISTS "pgcrypto" WITH SCHEMA extensions;

CREATE EXTENSION IF NOT EXISTS "uuid-ossp";

CREATE EXTENSION IF NOT EXISTS "citext";

-- Create core schema
CREATE SCHEMA IF NOT EXISTS core AUTHORIZATION postgres;

CREATE SCHEMA IF NOT EXISTS platform AUTHORIZATION postgres;

-- ============================================================
-- ENUMS
-- ============================================================
DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE core.profile_kind AS ENUM ('student', 'applicant', 'staff', 'partner');
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;

DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE core.profile_status AS ENUM ('active', 'suspended', 'closed');
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;

DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE core.role_type AS ENUM (
        'AcademicDirector',
        'ProgrammeLead',
        'Instructor',
        'MentorTA',
        'AssociateModerator',
        'AdmissionOfficer',
        'ExaminationOfficer',
        'Registrar',
        'FinanceOfficer',
        'CurriculumQualityLead',
        'CareerServicesOfficer',
        'AlumniCommsOfficer',
        'Support',
        'SuperAdmin',
        'SystemAdmin',
        'DataProtectionOfficer'
      );
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;

DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE core.org_unit_type AS ENUM (
        'Academy',
        'Domain',
        'ProgrammeFamily',
        'Programme',
        'Course',
        'Cohort',
        'Section'
      );
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;

DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE core.assignment_status AS ENUM ('active', 'revoked', 'expired');
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;

DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE core.panel_type AS ENUM ('conduct', 'appeals', 'scholarship');
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;

DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE core.panel_status AS ENUM ('pending', 'active', 'decided', 'closed');
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;

DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE core.delegation_status AS ENUM ('active', 'expired', 'revoked');
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;

DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE core.factor_reset_status AS ENUM ('pending', 'approved', 'rejected', 'completed');
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;

DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE core.security_event_type AS ENUM (
        'concurrent_login',
        'device_change',
        'mfa_reset',
        'lockout',
        'impersonation_flag'
      );
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;

DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE core.stepup_purpose AS ENUM (
        'exam',
        'payment_change',
        'email_change',
        'phone_change',
        'profile_change'
      );
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;

DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE core.staff_account_status AS ENUM ('pending', 'active', 'suspended', 'closed');
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;

-- ============================================================
-- CORE TABLES
-- ============================================================
-- core.profiles
-- Created by trigger on auth.users
CREATE TABLE IF NOT EXISTS core.profiles (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid (),
  user_id uuid NOT NULL UNIQUE REFERENCES auth.users (id) ON DELETE CASCADE,
  legal_name text NOT NULL,
  display_name text,
  email_verified_at timestamptz,
  phone citext,
  country_code char(2),
  time_zone text NOT NULL DEFAULT 'Africa/Lagos',
  locale text NOT NULL DEFAULT 'en',
  kind core.profile_kind NOT NULL DEFAULT 'applicant',
  status core.profile_status NOT NULL DEFAULT 'active',
  created_at timestamptz NOT NULL DEFAULT now (),
  updated_at timestamptz NOT NULL DEFAULT now ()
);

CREATE INDEX IF NOT EXISTS idx_profiles_user_id ON core.profiles (user_id);

CREATE INDEX IF NOT EXISTS idx_profiles_kind_status ON core.profiles (kind, status);

-- core.role_assignments
CREATE TABLE IF NOT EXISTS core.role_assignments (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid (),
  user_id uuid NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  role_type core.role_type NOT NULL,
  org_unit_type core.org_unit_type,
  org_unit_id uuid,
  scope_start_date date NOT NULL DEFAULT CURRENT_DATE,
  scope_end_date date,
  assigned_by uuid NOT NULL REFERENCES auth.users (id),
  status core.assignment_status NOT NULL DEFAULT 'active',
  revoked_by uuid REFERENCES auth.users (id),
  revoked_reason text,
  created_at timestamptz NOT NULL DEFAULT now (),
  updated_at timestamptz NOT NULL DEFAULT now (),
  -- Constraint: Outside instructors, mentors, and associate moderators MUST have scope dates
  CONSTRAINT chk_scope_dates_required CHECK (
    role_type NOT IN ('Instructor', 'MentorTA', 'AssociateModerator')
    OR (
      scope_start_date IS NOT NULL
      AND scope_end_date IS NOT NULL
    )
  ),
  -- Constraint: Platform roles (SuperAdmin, SystemAdmin) have null scope
  CONSTRAINT chk_platform_role_scope CHECK (
    role_type NOT IN ('SuperAdmin', 'SystemAdmin')
    OR (
      org_unit_type IS NULL
      AND org_unit_id IS NULL
    )
  )
);

CREATE INDEX IF NOT EXISTS idx_role_assignments_user_active ON core.role_assignments (user_id, status)
WHERE
  status = 'active';

CREATE INDEX IF NOT EXISTS idx_role_assignments_scope ON core.role_assignments (org_unit_type, org_unit_id, status)
WHERE
  status = 'active';

CREATE INDEX IF NOT EXISTS idx_role_assignments_dates ON core.role_assignments (scope_start_date, scope_end_date);

-- Partial unique index to prevent duplicate active assignments
CREATE UNIQUE INDEX IF NOT EXISTS uq_role_assignments_active_unique ON core.role_assignments (user_id, role_type, org_unit_type, org_unit_id)
WHERE
  status = 'active';

-- core.has_active_d18_role
-- D18 roles require WebAuthn enrolment. A CHECK constraint cannot read another
-- table, so the predicate lives here and is called from the triggers that
-- enforce chk_d18_requires_webauthn on both sides of the relationship.
CREATE OR REPLACE FUNCTION core.has_active_d18_role(p_user_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT EXISTS (
    SELECT
      1
    FROM
      core.role_assignments ra
    WHERE
      ra.user_id = p_user_id
      AND ra.status = 'active'
      AND ra.role_type IN (
        'SuperAdmin',
        'SystemAdmin',
        'FinanceOfficer',
        'Registrar'
      )
      AND ra.scope_start_date <= CURRENT_DATE
      AND (
        ra.scope_end_date IS NULL
        OR ra.scope_end_date >= CURRENT_DATE
      )
  );
$$;

-- core.staff_accounts
CREATE TABLE IF NOT EXISTS core.staff_accounts (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid (),
  user_id uuid NOT NULL UNIQUE REFERENCES auth.users (id) ON DELETE CASCADE,
  status core.staff_account_status NOT NULL DEFAULT 'pending',
  mfa_enrolled_at timestamptz,
  webauthn_enrolled_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now (),
  updated_at timestamptz NOT NULL DEFAULT now (),
  -- CHECK: Active staff must have MFA enrolled
  CONSTRAINT chk_active_requires_mfa CHECK (
    status != 'active'
    OR mfa_enrolled_at IS NOT NULL
  )
);

CREATE INDEX IF NOT EXISTS idx_staff_accounts_user_id ON core.staff_accounts (user_id);

CREATE INDEX IF NOT EXISTS idx_staff_accounts_status ON core.staff_accounts (status);

-- core.enforce_staff_d18_webauthn
-- chk_d18_requires_webauthn: an active staff account whose user holds a current
-- D18 role must have WebAuthn enrolled.
CREATE OR REPLACE FUNCTION core.enforce_staff_d18_webauthn()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF NEW.status = 'active'
  AND NEW.webauthn_enrolled_at IS NULL
  AND core.has_active_d18_role(NEW.user_id) THEN
    RAISE EXCEPTION 'User % holds a D18 role and cannot have an active staff account without WebAuthn enrolment', NEW.user_id
      USING ERRCODE = 'check_violation',
            CONSTRAINT = 'chk_d18_requires_webauthn',
            HINT = 'Enrol a WebAuthn factor or revoke the D18 role assignment first.';
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_staff_accounts_d18_webauthn ON core.staff_accounts;
CREATE TRIGGER trg_staff_accounts_d18_webauthn
  BEFORE INSERT OR UPDATE ON core.staff_accounts
  FOR EACH ROW
  EXECUTE FUNCTION core.enforce_staff_d18_webauthn();

-- core.enforce_role_d18_webauthn
-- chk_d18_requires_webauthn, other direction: a D18 role cannot become effective
-- for a user whose staff account is already active without WebAuthn.
CREATE OR REPLACE FUNCTION core.enforce_role_d18_webauthn()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF NEW.status = 'active'
  AND NEW.role_type IN (
    'SuperAdmin',
    'SystemAdmin',
    'FinanceOfficer',
    'Registrar'
  )
  AND NEW.scope_start_date <= CURRENT_DATE
  AND (
    NEW.scope_end_date IS NULL
    OR NEW.scope_end_date >= CURRENT_DATE
  )
  AND EXISTS (
    SELECT
      1
    FROM
      core.staff_accounts sa
    WHERE
      sa.user_id = NEW.user_id
      AND sa.status = 'active'
      AND sa.webauthn_enrolled_at IS NULL
  ) THEN
    RAISE EXCEPTION 'D18 role % cannot be assigned to user %: the active staff account has no WebAuthn enrolment', NEW.role_type, NEW.user_id
      USING ERRCODE = 'check_violation',
            CONSTRAINT = 'chk_d18_requires_webauthn',
            HINT = 'Enrol a WebAuthn factor for the user before assigning the role.';
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_role_assignments_d18_webauthn ON core.role_assignments;
CREATE TRIGGER trg_role_assignments_d18_webauthn
  BEFORE INSERT OR UPDATE ON core.role_assignments
  FOR EACH ROW
  EXECUTE FUNCTION core.enforce_role_d18_webauthn();

-- core.panels
CREATE TABLE IF NOT EXISTS core.panels (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid (),
  panel_type core.panel_type NOT NULL,
  case_ref text NOT NULL,
  chair_user_id uuid NOT NULL REFERENCES auth.users (id),
  status core.panel_status NOT NULL DEFAULT 'pending',
  created_at timestamptz NOT NULL DEFAULT now (),
  updated_at timestamptz NOT NULL DEFAULT now (),
  decided_at timestamptz,
  decided_by uuid REFERENCES auth.users (id)
);

CREATE UNIQUE INDEX IF NOT EXISTS uq_panels_case_ref ON core.panels (case_ref);

CREATE INDEX IF NOT EXISTS idx_panels_chair ON core.panels (chair_user_id);

CREATE INDEX IF NOT EXISTS idx_panels_status ON core.panels (status);

-- core.panel_members
CREATE TABLE IF NOT EXISTS core.panel_members (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid (),
  panel_id uuid NOT NULL REFERENCES core.panels (id) ON DELETE CASCADE,
  user_id uuid NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  role_in_panel text NOT NULL, -- 'chair', 'member', 'non_voting'
  recusal_checked_at timestamptz NOT NULL DEFAULT now (),
  created_at timestamptz NOT NULL DEFAULT now (),
  UNIQUE (panel_id, user_id)
);

CREATE INDEX IF NOT EXISTS idx_panel_members_panel ON core.panel_members (panel_id);

CREATE INDEX IF NOT EXISTS idx_panel_members_user ON core.panel_members (user_id);

-- core.recusal_facts
CREATE TABLE IF NOT EXISTS core.recusal_facts (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid (),
  user_id uuid NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  case_ref text NOT NULL,
  fact_type text NOT NULL CHECK (
    fact_type IN (
      'taught',
      'marked',
      'moderated',
      'investigated',
      'recommended',
      'declared_interest'
    )
  ),
  source_table text NOT NULL,
  source_id uuid NOT NULL,
  acting_role core.role_type, -- The role under which this fact was created
  created_at timestamptz NOT NULL DEFAULT now (),
  UNIQUE (
    user_id,
    case_ref,
    fact_type,
    source_table,
    source_id
  )
);

CREATE INDEX IF NOT EXISTS idx_recusal_facts_user_case ON core.recusal_facts (user_id, case_ref);

CREATE INDEX IF NOT EXISTS idx_recusal_facts_case ON core.recusal_facts (case_ref);

-- core.delegations
CREATE TABLE IF NOT EXISTS core.delegations (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid (),
  decision_type text NOT NULL,
  from_user_id uuid NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  to_user_id uuid NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  starts_at timestamptz NOT NULL,
  ends_at timestamptz NOT NULL,
  created_by uuid NOT NULL REFERENCES auth.users (id),
  status core.delegation_status NOT NULL DEFAULT 'active',
  created_at timestamptz NOT NULL DEFAULT now (),
  updated_at timestamptz NOT NULL DEFAULT now (),
  CONSTRAINT chk_delegation_dates CHECK (starts_at < ends_at),
  CONSTRAINT chk_delegation_not_self CHECK (from_user_id != to_user_id)
);

CREATE INDEX IF NOT EXISTS idx_delegations_from_user ON core.delegations (from_user_id, status);

CREATE INDEX IF NOT EXISTS idx_delegations_to_user ON core.delegations (to_user_id, status);

CREATE INDEX IF NOT EXISTS idx_delegations_dates ON core.delegations (starts_at, ends_at);

-- core.factor_reset_requests
CREATE TABLE IF NOT EXISTS core.factor_reset_requests (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid (),
  user_id uuid NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  requested_by uuid NOT NULL REFERENCES auth.users (id),
  approver_1 uuid NOT NULL REFERENCES auth.users (id),
  approver_2 uuid NOT NULL REFERENCES auth.users (id),
  status core.factor_reset_status NOT NULL DEFAULT 'pending',
  created_at timestamptz NOT NULL DEFAULT now (),
  updated_at timestamptz NOT NULL DEFAULT now (),
  completed_at timestamptz,
  CONSTRAINT chk_different_approvers CHECK (approver_1 != approver_2),
  CONSTRAINT chk_approvers_not_subject CHECK (
    approver_1 != user_id
    AND approver_2 != user_id
  ),
  CONSTRAINT chk_requester_not_subject CHECK (requested_by != user_id)
);

CREATE INDEX IF NOT EXISTS idx_factor_reset_user ON core.factor_reset_requests (user_id, status);

CREATE INDEX IF NOT EXISTS idx_factor_reset_approvers ON core.factor_reset_requests (approver_1, approver_2, status);

-- core.audit_log
CREATE TABLE IF NOT EXISTS core.audit_log (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid (),
  occurred_at timestamptz NOT NULL DEFAULT now (),
  actor_user_id uuid NOT NULL REFERENCES auth.users (id),
  acting_role core.role_type,
  action text NOT NULL,
  object_type text NOT NULL,
  object_id uuid,
  before jsonb,
  after jsonb,
  ip inet,
  request_id uuid,
  prev_hash bytea NOT NULL,
  row_hash bytea NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now ()
);

CREATE INDEX IF NOT EXISTS idx_audit_log_actor ON core.audit_log (actor_user_id, occurred_at DESC);

CREATE INDEX IF NOT EXISTS idx_audit_log_object ON core.audit_log (object_type, object_id, occurred_at DESC);

CREATE INDEX IF NOT EXISTS idx_audit_log_acting_role ON core.audit_log (acting_role, occurred_at DESC);

CREATE INDEX IF NOT EXISTS idx_audit_log_request ON core.audit_log (request_id);

-- platform.settings
CREATE TABLE IF NOT EXISTS platform.settings (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid (),
  key text NOT NULL,
  VALUE jsonb NOT NULL,
  scope_type core.org_unit_type,
  scope_id uuid,
  effective_from timestamptz NOT NULL DEFAULT now (),
  set_by uuid NOT NULL REFERENCES auth.users (id),
  reason text,
  created_at timestamptz NOT NULL DEFAULT now (),
  UNIQUE (key, scope_type, scope_id, effective_from)
);

CREATE INDEX IF NOT EXISTS idx_settings_key_scope ON platform.settings (key, scope_type, scope_id);

CREATE INDEX IF NOT EXISTS idx_settings_effective ON platform.settings (effective_from DESC);

-- core.student_devices (CF4 session list)
CREATE TABLE IF NOT EXISTS core.student_devices (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid (),
  user_id uuid NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  device_label text NOT NULL,
  first_seen timestamptz NOT NULL DEFAULT now (),
  last_seen timestamptz NOT NULL DEFAULT now (),
  last_ip_country char(2),
  ended_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now (),
  updated_at timestamptz NOT NULL DEFAULT now (),
  UNIQUE (user_id, device_label)
);

CREATE INDEX IF NOT EXISTS idx_student_devices_user_active ON core.student_devices (user_id, ended_at)
WHERE
  ended_at IS NULL;

-- core.security_events (CF4 review triggers)
CREATE TABLE IF NOT EXISTS core.security_events (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid (),
  user_id uuid NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  event_type core.security_event_type NOT NULL,
  detail jsonb NOT NULL DEFAULT '{}',
  reviewed_by uuid REFERENCES auth.users (id),
  outcome text CHECK (
    outcome IN (
      'benign',
      'confirmed_sharing',
      'false_positive',
      'escalated'
    )
  ),
  created_at timestamptz NOT NULL DEFAULT now (),
  reviewed_at timestamptz
);

CREATE INDEX IF NOT EXISTS idx_security_events_user ON core.security_events (user_id, created_at DESC);

CREATE INDEX IF NOT EXISTS idx_security_events_type ON core.security_events (event_type, outcome);

CREATE INDEX IF NOT EXISTS idx_security_events_unreviewed ON core.security_events (user_id)
WHERE
  outcome IS NULL;

-- core.stepup_challenges (Email step-up gate for students without authenticator)
CREATE TABLE IF NOT EXISTS core.stepup_challenges (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid (),
  user_id uuid NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  purpose core.stepup_purpose NOT NULL,
  code_hash text NOT NULL, -- bcrypt hash of the 6-digit code
  expires_at timestamptz NOT NULL,
  consumed_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now ()
);

CREATE INDEX IF NOT EXISTS idx_stepup_challenges_user_purpose ON core.stepup_challenges (user_id, purpose, expires_at)
WHERE
  consumed_at IS NULL;

-- core.stepup_grants (Valid step-up grant for 30 minutes)
CREATE TABLE IF NOT EXISTS core.stepup_grants (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid (),
  user_id uuid NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  purpose core.stepup_purpose NOT NULL,
  granted_at timestamptz NOT NULL DEFAULT now (),
  expires_at timestamptz NOT NULL,
  consumed_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now ()
);

CREATE INDEX IF NOT EXISTS idx_stepup_grants_user_active ON core.stepup_grants (user_id, purpose, expires_at)
WHERE
  consumed_at IS NULL;

-- core.approvals (Two-person approval for privileged actions when WebAuthn fallback is active)
CREATE TABLE IF NOT EXISTS core.approvals (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid (),
  action text NOT NULL,
  requester_id uuid NOT NULL REFERENCES auth.users (id),
  approver_1_id uuid REFERENCES auth.users (id),
  approver_2_id uuid REFERENCES auth.users (id),
  status text NOT NULL DEFAULT 'pending' CHECK (
    status IN ('pending', 'approved', 'rejected', 'expired')
  ),
  expires_at timestamptz NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now (),
  decided_at timestamptz,
  CONSTRAINT chk_different_approvers_approval CHECK (
    approver_1_id IS NULL
    OR approver_2_id IS NULL
    OR approver_1_id != approver_2_id
  ),
  CONSTRAINT chk_approvers_not_requester CHECK (
    approver_1_id != requester_id
    AND approver_2_id != requester_id
  )
);

CREATE INDEX IF NOT EXISTS idx_approvals_requester ON core.approvals (requester_id, status);

CREATE INDEX IF NOT EXISTS idx_approvals_approvers ON core.approvals (approver_1_id, approver_2_id, status);
