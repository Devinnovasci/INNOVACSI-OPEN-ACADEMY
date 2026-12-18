-- Migration 0005: SM-K Infrastructure, Security, Compliance and Resilience
-- InnovaSci Open Academy
--
-- Implements Sub-Master Prompt K: launch gates in code, feature flags, the
-- consent model, versioned legal pages and acceptance log, rights requests,
-- breach log, processing and transfer registers, retention schedule and
-- deletion jobs, export registry and student export, scoped API keys,
-- incidents, restore/load/penetration records, cost control and drift findings.
--
-- Every threshold is a setting. Secrets are never stored here.

-- ============================================================
-- ENUMS
-- ============================================================
DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE platform.consent_channel AS ENUM ('portal', 'email', 'sms', 'paper', 'api');
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;

DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE platform.rights_request_type AS ENUM (
        'access', 'rectification', 'erasure', 'portability',
        'objection', 'restriction', 'withdrawal', 'complaint'
      );
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;

DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE platform.rights_case_status AS ENUM (
        'open', 'identity_checked', 'in_progress', 'answered', 'closed', 'rejected'
      );
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;

DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE platform.incident_severity AS ENUM ('P1', 'P2', 'P3', 'P4');
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;

DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE platform.incident_status AS ENUM ('open', 'acknowledged', 'mitigated', 'resolved', 'closed');
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;

DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE platform.breach_status AS ENUM ('open', 'contained', 'assessed', 'notified', 'closed');
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;

-- ============================================================
-- SETTING HELPERS
-- ============================================================
CREATE OR REPLACE FUNCTION platform.setting_int(p_key text, p_default int)
RETURNS int
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT COALESCE(
    NULLIF(platform.settings_get(p_key) #>> '{}', 'null'),
    p_default::text
  )::int;
$$;

CREATE OR REPLACE FUNCTION platform.setting_numeric(p_key text, p_default numeric)
RETURNS numeric
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT COALESCE(
    NULLIF(platform.settings_get(p_key) #>> '{}', 'null'),
    p_default::text
  )::numeric;
$$;

CREATE OR REPLACE FUNCTION platform.setting_bool(p_key text, p_default boolean)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT COALESCE(
    NULLIF(platform.settings_get(p_key) #>> '{}', 'null'),
    p_default::text
  )::boolean;
$$;

-- ============================================================
-- LAUNCH GATES (Master §22)
-- ============================================================
CREATE TABLE IF NOT EXISTS platform.gates (
  gate text PRIMARY KEY CHECK (gate IN ('L1', 'L2', 'L3', 'L4', 'L5', 'L6', 'L7', 'W1', 'W2')),
  title text NOT NULL,
  owner text,
  due_on date,
  interim_rule text,
  passed_at timestamptz,
  passed_by uuid REFERENCES auth.users (id),
  evidence_ref text,
  notes text,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

INSERT INTO platform.gates (gate, title, owner, interim_rule) VALUES
  ('L1', 'Register INNOVASCI LIMITED with the CAC and add the RC number', 'Abdulmalik', 'Pages show the brand name only; no registration number until issued'),
  ('L2', 'Appoint a lawyer and an accountant', 'Abdulmalik', 'No contract, price or legal page is published'),
  ('L3', 'Lawyer review: compliance pack, NDPC, hosting route, GDPR, proctoring, terms', 'Lawyer', 'No real personal data in production; applications closed; proctoring off'),
  ('L4', 'Accountant review: VAT, income tax, withholding, retainers, invoice retention', 'Accountant', 'No retainer or contract signed; fee lines carry "to be confirmed"'),
  ('L5', 'Appoint the Data Protection Officer and agree the fee', 'Abdulmalik', 'No student personal data collected'),
  ('L6', 'NDPC registration and annual audit return, if the Academy qualifies', 'DPO', 'Applications open only after the lawyer classification'),
  ('L7', 'Paystack compliance checks and international payments request', 'Finance Officer', 'Applicants outside Nigeria see the interest list only'),
  ('W1', 'Review course titles and relationship notes by Domain', 'Programme Leads', 'Catalogue published from the Master tables'),
  ('W2', 'Vector master of the seal and emblem', 'Super Admin', 'Existing brand assets used')
ON CONFLICT (gate) DO NOTHING;

CREATE OR REPLACE FUNCTION platform.gate_status(p_gate text)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT COALESCE((SELECT passed_at IS NOT NULL FROM platform.gates WHERE gate = p_gate), false);
$$;

CREATE OR REPLACE FUNCTION platform.require_gates(p_gates text[])
RETURNS void
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_missing text;
BEGIN
  SELECT string_agg(g, ', ') INTO v_missing
  FROM unnest(p_gates) g
  WHERE NOT platform.gate_status(g);

  IF v_missing IS NOT NULL THEN
    RAISE EXCEPTION 'Launch gates not passed: %', v_missing
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_launch_gates';
  END IF;
END;
$$;

CREATE OR REPLACE FUNCTION platform.record_gate(
  p_gate text,
  p_evidence text,
  p_notes text DEFAULT NULL
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF auth.uid() IS NOT NULL
     AND NOT (core.has_role('AcademicDirector') OR core.has_role('SuperAdmin')) THEN
    RAISE EXCEPTION 'Only the Academic Director or Founder can record a gate'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  UPDATE platform.gates
  SET passed_at = now(), passed_by = auth.uid(), evidence_ref = p_evidence,
      notes = COALESCE(p_notes, notes), updated_at = now()
  WHERE gate = p_gate;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Unknown gate %', p_gate;
  END IF;

  PERFORM core.audit('GATE_PASSED', 'platform.gates', NULL, NULL,
    jsonb_build_object('gate', p_gate, 'evidence', p_evidence));
END;
$$;

CREATE OR REPLACE FUNCTION platform.applications_open(p_intake_id uuid DEFAULT NULL)
RETURNS boolean
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_open_on date;
BEGIN
  IF NOT (platform.gate_status('L1') AND platform.gate_status('L3')
          AND platform.gate_status('L5') AND platform.gate_status('L7')) THEN
    RETURN false;
  END IF;

  IF p_intake_id IS NOT NULL THEN
    SELECT applications_open_on INTO v_open_on
    FROM academic.intakes WHERE id = p_intake_id AND status IN ('open', 'draft');
    RETURN v_open_on IS NOT NULL AND v_open_on <= CURRENT_DATE;
  END IF;

  RETURN true;
END;
$$;

CREATE OR REPLACE FUNCTION platform.payout_allowed()
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT platform.gate_status('L4') AND platform.gate_status('L2');
$$;

CREATE OR REPLACE FUNCTION platform.foreign_paid_enrolment_allowed()
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT platform.gate_status('L7');
$$;

CREATE OR REPLACE FUNCTION platform.registration_number_visible()
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT platform.gate_status('L1');
$$;

-- ============================================================
-- FEATURE FLAGS
-- ============================================================
CREATE TABLE IF NOT EXISTS platform.feature_flags (
  key text NOT NULL,
  environment text NOT NULL CHECK (environment IN ('local', 'staging', 'production')),
  enabled boolean NOT NULL DEFAULT false,
  owner uuid REFERENCES auth.users (id),
  expires timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (key, environment)
);

INSERT INTO platform.feature_flags (key, environment, enabled) VALUES
  ('auth.passkeys_enabled', 'local', false),
  ('auth.passkeys_enabled', 'staging', false),
  ('auth.passkeys_enabled', 'production', false),
  ('proctoring.enabled', 'local', false),
  ('proctoring.enabled', 'staging', false),
  ('proctoring.enabled', 'production', false),
  ('payments.live', 'local', false),
  ('payments.live', 'staging', false),
  ('payments.live', 'production', false)
ON CONFLICT (key, environment) DO NOTHING;

CREATE OR REPLACE FUNCTION platform.feature_enabled(p_key text, p_environment text DEFAULT 'production')
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT COALESCE((
    SELECT enabled AND (expires IS NULL OR expires > now())
    FROM platform.feature_flags
    WHERE key = p_key AND environment = p_environment
  ), false);
$$;

-- ============================================================
-- CONSENT MODEL (D71, D84)
-- ============================================================
CREATE TABLE IF NOT EXISTS platform.consent_purposes (
  code text PRIMARY KEY,
  label text NOT NULL,
  wording_version text NOT NULL,
  requires_explicit boolean NOT NULL DEFAULT true,
  retention_days int,
  is_optional boolean NOT NULL DEFAULT true,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

INSERT INTO platform.consent_purposes (code, label, wording_version, requires_explicit, retention_days) VALUES
  ('marketing', 'Marketing emails and newsletters', '2026-11-27', true, 730),
  ('alumni_directory', 'Alumni directory listing', '2026-11-27', true, NULL),
  ('session_voice_video', 'Student voice or video in session recordings', '2026-11-27', true, 365),
  ('exam_face_check', 'Exam face checks and screen recording', '2026-11-27', true, 180),
  ('portfolio_sharing', 'Portfolio sharing with employers', '2026-11-27', true, NULL),
  ('grade_display', 'Displaying grades in the student portal', '2026-11-27', false, NULL),
  ('sponsor_result_sharing', 'Sharing results with a sponsor', '2026-11-27', true, NULL)
ON CONFLICT (code) DO NOTHING;

CREATE TABLE IF NOT EXISTS platform.consents (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  purpose_code text NOT NULL REFERENCES platform.consent_purposes (code),
  wording_version text NOT NULL,
  granted_at timestamptz NOT NULL DEFAULT now(),
  channel platform.consent_channel NOT NULL DEFAULT 'portal',
  withdrawn_at timestamptz,
  evidence jsonb NOT NULL DEFAULT '{}'::jsonb,
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (user_id, purpose_code, wording_version, granted_at)
);

CREATE INDEX IF NOT EXISTS idx_consents_user_purpose ON platform.consents (user_id, purpose_code, granted_at DESC);

CREATE OR REPLACE FUNCTION platform.record_consent(
  p_purpose_code text,
  p_channel platform.consent_channel DEFAULT 'portal',
  p_evidence jsonb DEFAULT '{}'::jsonb
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_user uuid := auth.uid();
  v_version text;
  v_id uuid;
BEGIN
  IF v_user IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = 'insufficient_privilege';
  END IF;

  SELECT wording_version INTO v_version
  FROM platform.consent_purposes WHERE code = p_purpose_code;
  IF v_version IS NULL THEN
    RAISE EXCEPTION 'Unknown consent purpose %', p_purpose_code
      USING ERRCODE = 'invalid_parameter_value';
  END IF;

  INSERT INTO platform.consents (user_id, purpose_code, wording_version, granted_at, channel, evidence)
  VALUES (v_user, p_purpose_code, v_version, clock_timestamp(), p_channel, p_evidence)
  RETURNING id INTO v_id;

  PERFORM core.audit('CONSENT_GRANTED', 'platform.consents', v_id, NULL,
    jsonb_build_object('purpose', p_purpose_code, 'version', v_version, 'channel', p_channel));

  RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION platform.withdraw_consent(p_purpose_code text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_user uuid := auth.uid();
BEGIN
  IF v_user IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = 'insufficient_privilege';
  END IF;

  UPDATE platform.consents
  SET withdrawn_at = now()
  WHERE user_id = v_user
    AND purpose_code = p_purpose_code
    AND withdrawn_at IS NULL;

  PERFORM core.audit('CONSENT_WITHDRAWN', 'platform.consents', NULL, NULL,
    jsonb_build_object('purpose', p_purpose_code));
END;
$$;

CREATE OR REPLACE FUNCTION platform.has_consent(p_user_id uuid, p_purpose_code text)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT EXISTS (
    SELECT 1 FROM platform.consents c
    WHERE c.user_id = p_user_id
      AND c.purpose_code = p_purpose_code
      AND c.withdrawn_at IS NULL
      AND c.granted_at = (
        SELECT max(c2.granted_at) FROM platform.consents c2
        WHERE c2.user_id = c.user_id AND c2.purpose_code = c.purpose_code
      )
  );
$$;

CREATE OR REPLACE FUNCTION platform.require_consent(p_purpose_code text)
RETURNS void
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF NOT platform.has_consent(auth.uid(), p_purpose_code) THEN
    RAISE EXCEPTION 'Consent is required for %', p_purpose_code
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_consent_required';
  END IF;
END;
$$;

-- ============================================================
-- LEGAL PAGES AND ACCEPTANCE LOG (CF21)
-- ============================================================
CREATE TABLE IF NOT EXISTS platform.legal_documents (
  code text NOT NULL,
  version text NOT NULL,
  title text NOT NULL,
  url text,
  effective_from timestamptz NOT NULL DEFAULT now(),
  requires_acceptance boolean NOT NULL DEFAULT true,
  created_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (code, version)
);

INSERT INTO platform.legal_documents (code, version, title, url, effective_from, requires_acceptance) VALUES
  ('terms', '1.0', 'Terms of Service', '/legal/terms', '2026-11-27', true),
  ('privacy', '1.0', 'Privacy Notice', '/legal/privacy', '2026-11-27', true),
  ('cookies', '1.0', 'Cookie Notice', '/legal/cookies', '2026-11-27', true),
  ('ai_use', '1.0', 'AI Use Policy', '/legal/ai-use', '2026-11-27', true),
  ('code_of_conduct', '1.0', 'Community Code of Conduct', '/legal/code-of-conduct', '2026-11-27', true),
  ('refund_deferment', '1.0', 'Refund, Deferment and Postponement Terms', '/legal/refund-deferment', '2026-11-27', true),
  ('instructor_agreement', '1.0', 'Instructor Agreement', '/legal/instructor-agreement', '2026-11-27', true),
  ('academy_regulations', '1.0', 'Academy Regulations', '/legal/regulations', '2026-11-27', true)
ON CONFLICT (code, version) DO NOTHING;

CREATE TABLE IF NOT EXISTS platform.legal_acceptances (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  document_code text NOT NULL,
  version text NOT NULL,
  accepted_at timestamptz NOT NULL DEFAULT now(),
  ip inet,
  user_agent text,
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (user_id, document_code, version),
  FOREIGN KEY (document_code, version) REFERENCES platform.legal_documents (code, version)
);

CREATE INDEX IF NOT EXISTS idx_legal_acceptances_user ON platform.legal_acceptances (user_id, document_code);

CREATE OR REPLACE FUNCTION platform.current_legal_version(p_document_code text)
RETURNS text
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT version
  FROM platform.legal_documents
  WHERE code = p_document_code AND effective_from <= now()
  ORDER BY effective_from DESC, version DESC
  LIMIT 1;
$$;

CREATE OR REPLACE FUNCTION platform.accept_legal_version(
  p_document_code text,
  p_version text DEFAULT NULL,
  p_ip inet DEFAULT NULL,
  p_user_agent text DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_user uuid := auth.uid();
  v_version text := p_version;
  v_id uuid;
BEGIN
  IF v_user IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = 'insufficient_privilege';
  END IF;

  IF v_version IS NULL THEN
    v_version := platform.current_legal_version(p_document_code);
  END IF;

  IF v_version IS NULL THEN
    RAISE EXCEPTION 'Unknown legal document %', p_document_code
      USING ERRCODE = 'invalid_parameter_value';
  END IF;

  INSERT INTO platform.legal_acceptances (user_id, document_code, version, ip, user_agent)
  VALUES (v_user, p_document_code, v_version, p_ip, p_user_agent)
  ON CONFLICT (user_id, document_code, version) DO NOTHING
  RETURNING id INTO v_id;

  PERFORM core.audit('LEGAL_ACCEPTED', 'platform.legal_acceptances', v_id, NULL,
    jsonb_build_object('document', p_document_code, 'version', v_version));

  RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION platform.user_has_accepted_current(p_document_code text)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT EXISTS (
    SELECT 1
    FROM platform.legal_acceptances a
    WHERE a.user_id = auth.uid()
      AND a.document_code = p_document_code
      AND a.version = platform.current_legal_version(p_document_code)
  );
$$;

CREATE OR REPLACE FUNCTION platform.require_legal_acceptance(p_document_code text)
RETURNS void
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF NOT platform.user_has_accepted_current(p_document_code) THEN
    RAISE EXCEPTION 'The current % must be accepted first', p_document_code
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_legal_acceptance';
  END IF;
END;
$$;

-- ============================================================
-- RIGHTS REQUESTS (D84)
-- ============================================================
CREATE TABLE IF NOT EXISTS platform.rights_cases (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  request_type platform.rights_request_type NOT NULL,
  status platform.rights_case_status NOT NULL DEFAULT 'open',
  opened_at timestamptz NOT NULL DEFAULT now(),
  due_at timestamptz NOT NULL,
  identity_checked_at timestamptz,
  assigned_to uuid REFERENCES auth.users (id),
  closed_at timestamptz,
  resolution text,
  evidence jsonb NOT NULL DEFAULT '{}'::jsonb,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_rights_cases_user ON platform.rights_cases (user_id, opened_at DESC);
CREATE INDEX IF NOT EXISTS idx_rights_cases_open ON platform.rights_cases (due_at) WHERE closed_at IS NULL;

CREATE OR REPLACE FUNCTION platform.open_rights_case(
  p_request_type platform.rights_request_type,
  p_details jsonb DEFAULT '{}'::jsonb
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_user uuid := auth.uid();
  v_id uuid;
  v_days int := platform.setting_int('rights.service_level_days', 30);
BEGIN
  IF v_user IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = 'insufficient_privilege';
  END IF;

  INSERT INTO platform.rights_cases (user_id, request_type, due_at, evidence)
  VALUES (v_user, p_request_type, now() + (v_days || ' days')::interval, p_details)
  RETURNING id INTO v_id;

  INSERT INTO platform.outbox (event_type, payload)
  VALUES ('compliance.rights_request', jsonb_build_object(
    'case_id', v_id, 'user_id', v_user, 'type', p_request_type, 'due_days', v_days
  ));

  PERFORM core.audit('RIGHTS_CASE_OPENED', 'platform.rights_cases', v_id, NULL,
    jsonb_build_object('type', p_request_type));

  RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION platform.close_rights_case(
  p_case_id uuid,
  p_resolution text,
  p_evidence jsonb DEFAULT '{}'::jsonb
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF auth.uid() IS NOT NULL
     AND NOT (core.has_role('DataProtectionOfficer') OR core.has_role('SystemAdmin')) THEN
    RAISE EXCEPTION 'Only the DPO or System Admin can close a rights case'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  UPDATE platform.rights_cases
  SET status = 'closed', closed_at = now(), resolution = p_resolution,
      evidence = evidence || p_evidence, updated_at = now()
  WHERE id = p_case_id;

  PERFORM core.audit('RIGHTS_CASE_CLOSED', 'platform.rights_cases', p_case_id, NULL,
    jsonb_build_object('resolution', p_resolution));
END;
$$;

-- ============================================================
-- BREACH LOG (D84)
-- ============================================================
CREATE TABLE IF NOT EXISTS platform.breaches (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  detected_at timestamptz NOT NULL DEFAULT now(),
  awareness_at timestamptz NOT NULL DEFAULT now(),
  severity platform.incident_severity NOT NULL DEFAULT 'P2',
  description text NOT NULL,
  affected_count int,
  status platform.breach_status NOT NULL DEFAULT 'open',
  ndpc_notified_at timestamptz,
  subjects_notified_at timestamptz,
  log jsonb NOT NULL DEFAULT '[]'::jsonb,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE OR REPLACE FUNCTION platform.log_breach(
  p_description text,
  p_severity platform.incident_severity DEFAULT 'P2',
  p_affected_count int DEFAULT NULL,
  p_awareness_at timestamptz DEFAULT now()
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_id uuid;
BEGIN
  IF auth.uid() IS NOT NULL
     AND NOT (core.has_role('DataProtectionOfficer') OR core.has_role('SystemAdmin')) THEN
    RAISE EXCEPTION 'Only the DPO or System Admin can log a breach'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  INSERT INTO platform.breaches (awareness_at, severity, description, affected_count)
  VALUES (p_awareness_at, p_severity, p_description, p_affected_count)
  RETURNING id INTO v_id;

  INSERT INTO platform.outbox (event_type, payload)
  VALUES ('compliance.breach_logged', jsonb_build_object('breach_id', v_id, 'severity', p_severity));

  PERFORM core.audit('BREACH_LOGGED', 'platform.breaches', v_id, NULL,
    jsonb_build_object('severity', p_severity, 'affected_count', p_affected_count));

  RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION platform.notify_breach(
  p_breach_id uuid,
  p_ndpc boolean DEFAULT true,
  p_subjects boolean DEFAULT false,
  p_evidence text DEFAULT NULL
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF auth.uid() IS NOT NULL
     AND NOT (core.has_role('DataProtectionOfficer') OR core.has_role('SystemAdmin')) THEN
    RAISE EXCEPTION 'Only the DPO or System Admin can notify a breach'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  UPDATE platform.breaches
  SET ndpc_notified_at = CASE WHEN p_ndpc THEN now() ELSE ndpc_notified_at END,
      subjects_notified_at = CASE WHEN p_subjects THEN now() ELSE subjects_notified_at END,
      status = 'notified',
      log = log || jsonb_build_array(jsonb_build_object(
        'at', now(), 'ndpc', p_ndpc, 'subjects', p_subjects, 'evidence', p_evidence)),
      updated_at = now()
  WHERE id = p_breach_id;

  PERFORM core.audit('BREACH_NOTIFIED', 'platform.breaches', p_breach_id, NULL,
    jsonb_build_object('ndpc', p_ndpc, 'subjects', p_subjects));
END;
$$;

-- ============================================================
-- REGISTERS, RETENTION AND DELETION
-- ============================================================
CREATE TABLE IF NOT EXISTS platform.processing_register (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  activity text NOT NULL,
  purpose text NOT NULL,
  lawful_basis text NOT NULL,
  data_categories text[] NOT NULL DEFAULT '{}',
  processors text[] NOT NULL DEFAULT '{}',
  owner uuid REFERENCES auth.users (id),
  review_date date,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS platform.transfer_register (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  processor text NOT NULL,
  country text NOT NULL,
  transfer_route text,
  safeguards text,
  owner uuid REFERENCES auth.users (id),
  review_date date,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

INSERT INTO platform.processing_register (activity, purpose, lawful_basis, data_categories, processors, review_date) VALUES
  ('Hosting and database', 'Store student, staff and academic records', 'Contract and legitimate interest', ARRAY['identity','contact','academic','financial'], ARRAY['Supabase'], '2027-11-27'),
  ('Recorded video delivery', 'Deliver recorded lessons', 'Contract', ARRAY['identity','usage'], ARRAY['Cloudflare Stream'], '2027-11-27'),
  ('Frontend delivery', 'Serve the portals', 'Contract', ARRAY['identity','usage','device'], ARRAY['Vercel'], '2027-11-27'),
  ('Transactional email', 'Send account, application and academic notices', 'Contract', ARRAY['identity','contact'], ARRAY['Postmark'], '2027-11-27'),
  ('SMS notices', 'Send notices where the student opts in', 'Consent and contract', ARRAY['identity','contact'], ARRAY['Termii'], '2027-11-27'),
  ('Payments', 'Collect fees and payouts', 'Contract and legal obligation', ARRAY['identity','financial'], ARRAY['Paystack'], '2027-11-27')
ON CONFLICT DO NOTHING;

INSERT INTO platform.transfer_register (processor, country, transfer_route, safeguards, review_date) VALUES
  ('Supabase', 'Germany (Frankfurt, eu-central-1)', 'EU adequacy / SCCs per DPA', 'DPA and encryption in transit and at rest', '2027-11-27'),
  ('Cloudflare', 'Global edge; United States contract', 'SCCs', 'DPA and encryption', '2027-11-27'),
  ('Vercel', 'United States', 'SCCs', 'DPA and encryption', '2027-11-27'),
  ('Postmark', 'United States', 'SCCs', 'DPA and encryption', '2027-11-27'),
  ('Termii', 'Nigeria', 'Local processor', 'DPA', '2027-11-27'),
  ('Paystack', 'Nigeria', 'Local processor', 'DPA and PCI DSS', '2027-11-27')
ON CONFLICT DO NOTHING;

CREATE TABLE IF NOT EXISTS platform.retention_schedule (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  table_schema text NOT NULL,
  table_name text NOT NULL,
  date_column text NOT NULL,
  period_days int NOT NULL CHECK (period_days > 0),
  legal_hold boolean NOT NULL DEFAULT false,
  owner uuid REFERENCES auth.users (id),
  review_date date,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (table_schema, table_name)
);

INSERT INTO platform.retention_schedule (table_schema, table_name, date_column, period_days, review_date) VALUES
  ('delivery', 'session_recordings', 'created_at', 365, '2027-11-27'),
  ('assessment', 'exam_recordings', 'created_at', 180, '2027-11-27'),
  ('assessment', 'exam_instances', 'created_at', 730, '2027-11-27'),
  ('finance', 'invoices', 'created_at', 2190, '2027-11-27'),
  ('core', 'security_events', 'created_at', 365, '2027-11-27'),
  ('platform', 'api_call_audit', 'called_at', 365, '2027-11-27')
ON CONFLICT (table_schema, table_name) DO NOTHING;

CREATE TABLE IF NOT EXISTS platform.deletion_log (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  table_schema text NOT NULL,
  table_name text NOT NULL,
  deleted_count int NOT NULL,
  run_at timestamptz NOT NULL DEFAULT now(),
  details jsonb NOT NULL DEFAULT '{}'::jsonb
);

CREATE OR REPLACE FUNCTION platform.retention_sweep()
RETURNS int
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  r record;
  v_deleted int;
  v_total int := 0;
BEGIN
  IF auth.uid() IS NOT NULL
     AND NOT (core.has_role('SystemAdmin') OR core.has_role('DataProtectionOfficer')) THEN
    RAISE EXCEPTION 'Only the System Admin or DPO can run retention'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  FOR r IN SELECT * FROM platform.retention_schedule WHERE NOT legal_hold LOOP
    IF to_regclass(format('%I.%I', r.table_schema, r.table_name)) IS NULL THEN
      INSERT INTO platform.deletion_log (table_schema, table_name, deleted_count, details)
      VALUES (r.table_schema, r.table_name, 0, jsonb_build_object('skipped', 'table_missing'));
      CONTINUE;
    END IF;

    IF NOT EXISTS (
      SELECT 1 FROM information_schema.columns
      WHERE table_schema = r.table_schema AND table_name = r.table_name
        AND column_name = r.date_column
    ) THEN
      INSERT INTO platform.deletion_log (table_schema, table_name, deleted_count, details)
      VALUES (r.table_schema, r.table_name, 0, jsonb_build_object('skipped', 'date_column_missing'));
      CONTINUE;
    END IF;

    EXECUTE format(
      'DELETE FROM %I.%I WHERE %I < now() - interval ''%s days''',
      r.table_schema, r.table_name, r.date_column, r.period_days
    );
    GET DIAGNOSTICS v_deleted = ROW_COUNT;
    v_total := v_total + v_deleted;

    INSERT INTO platform.deletion_log (table_schema, table_name, deleted_count, details)
    VALUES (r.table_schema, r.table_name, v_deleted,
      jsonb_build_object('period_days', r.period_days, 'date_column', r.date_column));
  END LOOP;

  RETURN v_total;
END;
$$;

-- ============================================================
-- EXPORT REGISTRY AND STUDENT EXPORT (D84, CF15)
-- ============================================================
CREATE TABLE IF NOT EXISTS platform.export_registry (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  table_schema text NOT NULL,
  table_name text NOT NULL,
  person_column text NOT NULL,
  category text NOT NULL DEFAULT 'student',
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (table_schema, table_name)
);

INSERT INTO platform.export_registry (table_schema, table_name, person_column, category) VALUES
  ('core', 'profiles', 'user_id', 'student'),
  ('core', 'role_assignments', 'user_id', 'staff'),
  ('core', 'staff_accounts', 'user_id', 'staff'),
  ('core', 'student_devices', 'user_id', 'student'),
  ('core', 'security_events', 'user_id', 'student'),
  ('core', 'audit_log', 'actor_user_id', 'staff'),
  ('core', 'stepup_challenges', 'user_id', 'student'),
  ('core', 'stepup_grants', 'user_id', 'student'),
  ('core', 'approvals', 'requester_id', 'staff'),
  ('core', 'panel_members', 'user_id', 'staff'),
  ('core', 'recusal_facts', 'user_id', 'staff'),
  ('core', 'factor_reset_requests', 'user_id', 'staff'),
  ('core', 'delegations', 'from_user_id', 'staff'),
  ('academic', 'student_level_progress', 'student_id', 'student'),
  ('academic', 'student_moves', 'student_id', 'student'),
  ('academic', 'admission_numbers', 'student_id', 'student'),
  ('academic', 'consolidation_offers', 'student_id', 'student'),
  ('academic', 'seat_allocations', 'student_id', 'student'),
  ('academic', 'waitlist', 'student_id', 'student'),
  ('academic', 'engagement_evidence', 'student_id', 'student'),
  ('academic', 'engagement_weeks', 'student_id', 'student'),
  ('academic', 'at_risk_alerts', 'student_id', 'student'),
  ('academic', 'commitments', 'student_id', 'student'),
  ('academic', 'programme_endings', 'student_id', 'student'),
  ('platform', 'consents', 'user_id', 'student'),
  ('platform', 'legal_acceptances', 'user_id', 'student'),
  ('platform', 'rights_cases', 'user_id', 'student'),
  ('platform', 'data_subject_exports', 'user_id', 'student'),
  ('platform', 'agreement_acceptances', 'user_id', 'staff')
ON CONFLICT (table_schema, table_name) DO NOTHING;

CREATE OR REPLACE FUNCTION platform.register_export_table(
  p_schema text,
  p_table text,
  p_person_column text,
  p_category text DEFAULT 'student'
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  INSERT INTO platform.export_registry (table_schema, table_name, person_column, category)
  VALUES (p_schema, p_table, p_person_column, p_category)
  ON CONFLICT (table_schema, table_name) DO UPDATE
    SET person_column = EXCLUDED.person_column, category = EXCLUDED.category;
END;
$$;

-- Returns personal-data tables that have no export registry entry.
CREATE OR REPLACE FUNCTION platform.export_registry_missing()
RETURNS TABLE (table_schema text, table_name text)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT c.table_schema, c.table_name
  FROM information_schema.columns c
  JOIN information_schema.tables t
    ON t.table_schema = c.table_schema AND t.table_name = c.table_name
   AND t.table_type = 'BASE TABLE'
  WHERE c.column_name IN ('user_id', 'student_id', 'actor_user_id')
    AND c.table_schema NOT IN (
      'pg_catalog', 'information_schema', 'auth', 'storage', 'extensions',
      'api', 'realtime', 'vault', 'supabase_migrations', 'graphql',
      'graphql_public', 'pgsodium', 'pgsodium_masks', 'net', 'cron'
    )
    AND NOT EXISTS (
      SELECT 1 FROM platform.export_registry r
      WHERE r.table_schema = c.table_schema AND r.table_name = c.table_name
    )
  GROUP BY c.table_schema, c.table_name;
$$;

CREATE TABLE IF NOT EXISTS platform.data_subject_exports (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  requested_at timestamptz NOT NULL DEFAULT now(),
  built_at timestamptz,
  expires_at timestamptz,
  signed_url text,
  status text NOT NULL DEFAULT 'requested' CHECK (status IN ('requested', 'built', 'delivered', 'expired', 'failed')),
  format text NOT NULL DEFAULT 'zip' CHECK (format IN ('zip', 'json', 'csv')),
  evidence jsonb NOT NULL DEFAULT '{}'::jsonb
);

CREATE OR REPLACE FUNCTION platform.request_student_export()
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_user uuid := auth.uid();
  v_id uuid;
  v_hours int := platform.setting_int('export.link_hours', 24);
BEGIN
  IF v_user IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = 'insufficient_privilege';
  END IF;

  INSERT INTO platform.data_subject_exports (user_id, status, format)
  VALUES (v_user, 'requested', 'zip')
  RETURNING id INTO v_id;

  INSERT INTO platform.outbox (event_type, payload)
  VALUES ('compliance.export_requested', jsonb_build_object(
    'export_id', v_id, 'user_id', v_user, 'link_hours', v_hours
  ));

  RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION platform.student_export(p_user_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  r record;
  v_rows jsonb;
  v_result jsonb := '{}'::jsonb;
BEGIN
  IF auth.uid() IS NOT NULL
     AND auth.uid() <> p_user_id
     AND NOT (core.has_role('DataProtectionOfficer') OR core.has_role('SystemAdmin')) THEN
    RAISE EXCEPTION 'Not allowed to export another person''s data'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  FOR r IN SELECT * FROM platform.export_registry ORDER BY table_schema, table_name LOOP
    IF to_regclass(format('%I.%I', r.table_schema, r.table_name)) IS NULL THEN
      CONTINUE;
    END IF;
    IF NOT EXISTS (
      SELECT 1 FROM information_schema.columns
      WHERE table_schema = r.table_schema AND table_name = r.table_name
        AND column_name = r.person_column
    ) THEN
      CONTINUE;
    END IF;

    EXECUTE format(
      'SELECT COALESCE(jsonb_agg(to_jsonb(t)), ''[]''::jsonb) FROM %I.%I t WHERE t.%I = $1',
      r.table_schema, r.table_name, r.person_column
    ) INTO v_rows USING p_user_id;

    v_result := v_result || jsonb_build_object(r.table_schema || '.' || r.table_name, v_rows);
  END LOOP;

  RETURN v_result;
END;
$$;

-- ============================================================
-- SCOPED API KEYS (CF15)
-- ============================================================
CREATE TABLE IF NOT EXISTS platform.api_keys (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  prefix text NOT NULL UNIQUE,
  key_hash text NOT NULL,
  scopes text[] NOT NULL DEFAULT '{}',
  rate_limit int NOT NULL DEFAULT 60,
  created_by uuid REFERENCES auth.users (id),
  approved_by uuid REFERENCES auth.users (id),
  created_at timestamptz NOT NULL DEFAULT now(),
  expires_at timestamptz,
  revoked_at timestamptz
);

CREATE TABLE IF NOT EXISTS platform.api_call_audit (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  api_key_id uuid REFERENCES platform.api_keys (id),
  called_at timestamptz NOT NULL DEFAULT now(),
  method text,
  path text,
  status_code int,
  lawful_basis text,
  object_type text,
  object_id uuid,
  ip inet
);

CREATE OR REPLACE FUNCTION platform.create_api_key(
  p_scopes text[],
  p_rate_limit int DEFAULT NULL,
  p_approved_by uuid DEFAULT NULL,
  p_expires_at timestamptz DEFAULT NULL
)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_prefix text := 'isoa_' || encode(extensions.gen_random_bytes(6), 'hex');
  v_raw text;
  v_hash text;
BEGIN
  IF auth.uid() IS NOT NULL AND NOT core.has_role('SystemAdmin') THEN
    RAISE EXCEPTION 'Only the System Admin can issue API keys'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  v_raw := v_prefix || '_' || encode(extensions.gen_random_bytes(24), 'hex');
  v_hash := encode(extensions.digest(v_raw, 'sha256'), 'hex');

  INSERT INTO platform.api_keys (prefix, key_hash, scopes, rate_limit, created_by, approved_by, expires_at)
  VALUES (
    v_prefix, v_hash, p_scopes,
    COALESCE(p_rate_limit, platform.setting_int('api.rate_limit', 60)),
    auth.uid(), p_approved_by, p_expires_at
  );

  PERFORM core.audit('API_KEY_CREATED', 'platform.api_keys', NULL, NULL,
    jsonb_build_object('prefix', v_prefix, 'scopes', p_scopes));

  RETURN v_raw;
END;
$$;

CREATE OR REPLACE FUNCTION platform.revoke_api_key(p_prefix text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF auth.uid() IS NOT NULL AND NOT core.has_role('SystemAdmin') THEN
    RAISE EXCEPTION 'Only the System Admin can revoke API keys'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  UPDATE platform.api_keys SET revoked_at = now() WHERE prefix = p_prefix;

  PERFORM core.audit('API_KEY_REVOKED', 'platform.api_keys', NULL, NULL,
    jsonb_build_object('prefix', p_prefix));
END;
$$;

CREATE OR REPLACE FUNCTION platform.verify_api_key(p_key text)
RETURNS uuid
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT id FROM platform.api_keys
  WHERE key_hash = encode(extensions.digest(p_key, 'sha256'), 'hex')
    AND revoked_at IS NULL
    AND (expires_at IS NULL OR expires_at > now())
  LIMIT 1;
$$;

CREATE OR REPLACE FUNCTION platform.log_api_call(
  p_key_id uuid,
  p_method text,
  p_path text,
  p_status_code int,
  p_lawful_basis text DEFAULT NULL,
  p_object_type text DEFAULT NULL,
  p_object_id uuid DEFAULT NULL,
  p_ip inet DEFAULT NULL
)
RETURNS void
LANGUAGE sql
SECURITY DEFINER
SET search_path = ''
AS $$
  INSERT INTO platform.api_call_audit (
    api_key_id, method, path, status_code, lawful_basis, object_type, object_id, ip
  ) VALUES (
    p_key_id, p_method, p_path, p_status_code, p_lawful_basis, p_object_type, p_object_id, p_ip
  );
$$;

-- ============================================================
-- INCIDENTS, RESILIENCE DRILLS, COST AND DRIFT
-- ============================================================
CREATE TABLE IF NOT EXISTS platform.incidents (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  severity platform.incident_severity NOT NULL,
  status platform.incident_status NOT NULL DEFAULT 'open',
  opened_at timestamptz NOT NULL DEFAULT now(),
  acknowledged_at timestamptz,
  ack_due_at timestamptz NOT NULL,
  mitigated_at timestamptz,
  resolved_at timestamptz,
  pir_due_at timestamptz,
  pir_at timestamptz,
  description text NOT NULL,
  owner uuid REFERENCES auth.users (id),
  log jsonb NOT NULL DEFAULT '[]'::jsonb
);

CREATE OR REPLACE FUNCTION platform.open_incident(
  p_severity platform.incident_severity,
  p_description text
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_id uuid;
  v_ack_minutes int := platform.setting_int('incident.p1_ack_minutes', 15);
BEGIN
  INSERT INTO platform.incidents (severity, description, ack_due_at)
  VALUES (p_severity, p_description, now() + (v_ack_minutes || ' minutes')::interval)
  RETURNING id INTO v_id;

  INSERT INTO platform.outbox (event_type, payload)
  VALUES ('ops.incident_opened', jsonb_build_object('incident_id', v_id, 'severity', p_severity));

  PERFORM core.audit('INCIDENT_OPENED', 'platform.incidents', v_id, NULL,
    jsonb_build_object('severity', p_severity));

  RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION platform.ack_incident(p_incident_id uuid)
RETURNS void
LANGUAGE sql
SECURITY DEFINER
SET search_path = ''
AS $$
  UPDATE platform.incidents
  SET acknowledged_at = COALESCE(acknowledged_at, now()),
      status = CASE WHEN status = 'open' THEN 'acknowledged' ELSE status END
  WHERE id = p_incident_id;
$$;

CREATE OR REPLACE FUNCTION platform.close_incident(
  p_incident_id uuid,
  p_post_incident_review text
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_days int := platform.setting_int('incident.pir_working_days', 5);
  v_resolved timestamptz := now();
BEGIN
  UPDATE platform.incidents
  SET resolved_at = v_resolved,
      pir_at = v_resolved,
      pir_due_at = v_resolved + (v_days || ' days')::interval,
      status = 'closed',
      log = log || jsonb_build_array(jsonb_build_object(
        'at', v_resolved, 'post_incident_review', p_post_incident_review))
  WHERE id = p_incident_id;
END;
$$;

CREATE TABLE IF NOT EXISTS platform.restore_drills (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  drilled_at timestamptz NOT NULL DEFAULT now(),
  restore_hours numeric NOT NULL,
  data_loss_minutes int NOT NULL,
  passed boolean NOT NULL,
  evidence text,
  notes text
);

CREATE OR REPLACE FUNCTION platform.record_restore_drill(
  p_restore_hours numeric,
  p_data_loss_minutes int,
  p_evidence text
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_id uuid;
BEGIN
  INSERT INTO platform.restore_drills (restore_hours, data_loss_minutes, passed, evidence)
  VALUES (
    p_restore_hours, p_data_loss_minutes,
    p_restore_hours <= 4 AND p_data_loss_minutes <= 60,
    p_evidence
  )
  RETURNING id INTO v_id;

  PERFORM core.audit('RESTORE_DRILL', 'platform.restore_drills', v_id, NULL,
    jsonb_build_object('restore_hours', p_restore_hours, 'data_loss_minutes', p_data_loss_minutes));

  RETURN v_id;
END;
$$;

CREATE TABLE IF NOT EXISTS platform.load_tests (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  tested_at timestamptz NOT NULL DEFAULT now(),
  simulated_sessions int NOT NULL,
  p95_ms numeric NOT NULL,
  error_rate numeric NOT NULL,
  passed boolean NOT NULL,
  evidence text
);

CREATE OR REPLACE FUNCTION platform.record_load_test(
  p_simulated_sessions int,
  p_p95_ms numeric,
  p_error_rate numeric,
  p_evidence text
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_id uuid;
  v_target int := platform.setting_int('load.simulated_sessions', 1485);
  v_p95 numeric := platform.setting_numeric('load.p95_ms', 800);
  v_err numeric := platform.setting_numeric('load.error_rate', 0.5);
BEGIN
  INSERT INTO platform.load_tests (simulated_sessions, p95_ms, error_rate, passed, evidence)
  VALUES (
    p_simulated_sessions, p_p95_ms, p_error_rate,
    p_simulated_sessions >= v_target AND p_p95_ms <= v_p95 AND p_error_rate <= v_err,
    p_evidence
  )
  RETURNING id INTO v_id;

  RETURN v_id;
END;
$$;

CREATE TABLE IF NOT EXISTS platform.pen_tests (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  tested_at timestamptz NOT NULL DEFAULT now(),
  firm text,
  critical_findings int NOT NULL DEFAULT 0,
  high_findings int NOT NULL DEFAULT 0,
  critical_closed_days int,
  high_closed_days int,
  passed boolean NOT NULL,
  evidence text
);

CREATE OR REPLACE FUNCTION platform.record_pen_test(
  p_firm text,
  p_critical_findings int,
  p_high_findings int,
  p_critical_closed_days int,
  p_high_closed_days int,
  p_evidence text
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_id uuid;
  v_critical_days int := platform.setting_int('pen.critical_fix_days', 7);
  v_high_days int := platform.setting_int('pen.high_fix_days', 30);
BEGIN
  INSERT INTO platform.pen_tests (
    firm, critical_findings, high_findings, critical_closed_days, high_closed_days, passed, evidence
  ) VALUES (
    p_firm, p_critical_findings, p_high_findings, p_critical_closed_days, p_high_closed_days,
    (p_critical_findings = 0 OR p_critical_closed_days <= v_critical_days)
      AND (p_high_findings = 0 OR p_high_closed_days <= v_high_days),
    p_evidence
  )
  RETURNING id INTO v_id;

  RETURN v_id;
END;
$$;

CREATE TABLE IF NOT EXISTS platform.cost_reports (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  period_start date NOT NULL,
  period_end date NOT NULL,
  provider text NOT NULL,
  amount numeric NOT NULL,
  currency text NOT NULL DEFAULT 'USD',
  sent_to_finance_at timestamptz,
  anomalies text,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS platform.spend_alerts (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  provider text NOT NULL,
  threshold numeric NOT NULL,
  currency text NOT NULL DEFAULT 'USD',
  enabled boolean NOT NULL DEFAULT true,
  owner uuid REFERENCES auth.users (id),
  created_at timestamptz NOT NULL DEFAULT now()
);

INSERT INTO platform.spend_alerts (provider, threshold) VALUES
  ('supabase', 500),
  ('vercel', 200),
  ('cloudflare', 500),
  ('postmark', 100),
  ('termii', 100),
  ('paystack', 0)
ON CONFLICT DO NOTHING;

CREATE TABLE IF NOT EXISTS platform.alert_rules (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  name text NOT NULL UNIQUE,
  metric text NOT NULL,
  threshold numeric,
  severity platform.incident_severity NOT NULL DEFAULT 'P3',
  enabled boolean NOT NULL DEFAULT true,
  owner uuid REFERENCES auth.users (id),
  created_at timestamptz NOT NULL DEFAULT now()
);

INSERT INTO platform.alert_rules (name, metric, threshold, severity) VALUES
  ('database_cpu', 'db_cpu_pct', 70, 'P2'),
  ('database_connections', 'db_connection_pct', 80, 'P2'),
  ('slow_queries', 'slow_query_ms', 800, 'P3'),
  ('edge_error_rate', 'edge_error_rate_pct', 1, 'P2'),
  ('queue_depth', 'queue_depth', 1000, 'P2'),
  ('queue_age', 'queue_age_minutes', 15, 'P2'),
  ('failed_webhooks', 'failed_webhooks', 1, 'P2'),
  ('sms_failure_rate', 'sms_failure_rate_pct', 5, 'P3'),
  ('email_failure_rate', 'email_failure_rate_pct', 5, 'P3'),
  ('stream_errors', 'stream_error_count', 1, 'P3'),
  ('certificate_expiry', 'certificate_days_left', 30, 'P2'),
  ('audit_chain_break', 'audit_chain_break', 1, 'P1'),
  ('backup_failure', 'backup_failure', 1, 'P1'),
  ('gateway_reconciliation', 'gateway_reconciliation_mismatch', 1, 'P2')
ON CONFLICT (name) DO NOTHING;

CREATE TABLE IF NOT EXISTS platform.drift_findings (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  detected_at timestamptz NOT NULL DEFAULT now(),
  object_type text NOT NULL,
  object_name text NOT NULL,
  expected text,
  actual text,
  ticket_ref text,
  resolved_at timestamptz
);

CREATE TABLE IF NOT EXISTS platform.release_freeze_windows (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  starts_at timestamptz NOT NULL,
  ends_at timestamptz NOT NULL,
  reason text NOT NULL,
  created_by uuid REFERENCES auth.users (id),
  created_at timestamptz NOT NULL DEFAULT now(),
  CHECK (ends_at > starts_at)
);

CREATE OR REPLACE FUNCTION platform.release_allowed(p_at timestamptz DEFAULT now())
RETURNS boolean
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_hours int := platform.setting_int('freeze.hours_before_run', 24);
BEGIN
  IF EXISTS (
    SELECT 1 FROM platform.release_freeze_windows
    WHERE p_at BETWEEN starts_at AND ends_at
  ) THEN
    RETURN false;
  END IF;

  IF EXISTS (
    SELECT 1 FROM academic.level_runs lr
    WHERE p_at >= (lr.starts_on::timestamptz - (v_hours || ' hours')::interval)
      AND p_at < lr.starts_on::timestamptz
  ) THEN
    RETURN false;
  END IF;

  RETURN true;
END;
$$;

CREATE TABLE IF NOT EXISTS platform.dpia_records (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  subject text NOT NULL UNIQUE,
  status text NOT NULL DEFAULT 'draft' CHECK (status IN ('draft', 'in_review', 'signed', 'rejected')),
  signed_at timestamptz,
  owner uuid REFERENCES auth.users (id),
  review_date date,
  evidence text
);

INSERT INTO platform.dpia_records (subject, status, review_date) VALUES
  ('proctoring', 'draft', '2027-11-27'),
  ('at_risk_analytics', 'draft', '2027-11-27'),
  ('ai_generated_video', 'draft', '2027-11-27'),
  ('accommodation_and_scholarship', 'draft', '2027-11-27')
ON CONFLICT (subject) DO NOTHING;

CREATE TABLE IF NOT EXISTS platform.agreement_templates (
  code text NOT NULL,
  version text NOT NULL,
  title text NOT NULL,
  body_ref text,
  requires_acceptance boolean NOT NULL DEFAULT true,
  created_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (code, version)
);

INSERT INTO platform.agreement_templates (code, version, title, body_ref) VALUES
  ('instructor', '1.0', 'Outside Instructor Agreement', '/legal/instructor-agreement'),
  ('mentor', '1.0', 'Mentor Agreement', '/legal/mentor-agreement'),
  ('associate_moderator', '1.0', 'Associate Moderator Agreement', '/legal/associate-moderator-agreement')
ON CONFLICT (code, version) DO NOTHING;

CREATE TABLE IF NOT EXISTS platform.agreement_acceptances (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  template_code text NOT NULL,
  version text NOT NULL,
  accepted_at timestamptz NOT NULL DEFAULT now(),
  evidence text,
  UNIQUE (user_id, template_code, version)
);

CREATE OR REPLACE FUNCTION platform.accept_agreement(
  p_template_code text,
  p_version text,
  p_evidence text DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_id uuid;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = 'insufficient_privilege';
  END IF;

  INSERT INTO platform.agreement_acceptances (user_id, template_code, version, evidence)
  VALUES (auth.uid(), p_template_code, p_version, p_evidence)
  ON CONFLICT (user_id, template_code, version) DO NOTHING
  RETURNING id INTO v_id;

  RETURN v_id;
END;
$$;


-- ============================================================
-- ENVIRONMENT SEPARATION, BACKUPS, WINDOW GATE, CAPTURE CONSENT, COST
-- ============================================================
CREATE TABLE IF NOT EXISTS platform.environments (
  environment text PRIMARY KEY CHECK (environment IN ('local', 'staging', 'production')),
  project_ref text,
  region text NOT NULL DEFAULT 'eu-central-1',
  data_classification text NOT NULL CHECK (data_classification IN ('synthetic', 'real')),
  gate_required text REFERENCES platform.gates (gate),
  notes text,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

INSERT INTO platform.environments (environment, project_ref, data_classification, gate_required, notes) VALUES
  ('local', NULL, 'synthetic', NULL, 'Supabase CLI; synthetic data only'),
  ('staging', NULL, 'synthetic', NULL, 'Separate hosted project; synthetic data only'),
  ('production', NULL, 'real', 'L3', 'Real personal data only after the lawyer review')
ON CONFLICT (environment) DO NOTHING;

CREATE OR REPLACE FUNCTION platform.environment_ready(p_environment text)
RETURNS boolean
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v platform.environments;
BEGIN
  SELECT * INTO v FROM platform.environments WHERE environment = p_environment;
  IF NOT FOUND THEN
    RETURN false;
  END IF;

  IF v.data_classification = 'real' THEN
    RETURN v.gate_required IS NULL OR platform.gate_status(v.gate_required);
  END IF;

  RETURN true;
END;
$$;

CREATE OR REPLACE FUNCTION platform.assert_environment_ready(p_environment text)
RETURNS void
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF NOT platform.environment_ready(p_environment) THEN
    RAISE EXCEPTION 'Environment % is not ready for its data classification', p_environment
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_environment_ready';
  END IF;
END;
$$;

CREATE TABLE IF NOT EXISTS platform.backup_runs (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  ran_at timestamptz NOT NULL DEFAULT now(),
  kind text NOT NULL CHECK (kind IN ('nightly_dump', 'bucket_sync', 'pitr_verify')),
  status text NOT NULL CHECK (status IN ('ok', 'failed', 'partial')),
  evidence text,
  details jsonb NOT NULL DEFAULT '{}'::jsonb
);

CREATE OR REPLACE FUNCTION platform.record_backup(
  p_kind text,
  p_status text,
  p_evidence text,
  p_details jsonb DEFAULT '{}'::jsonb
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_id uuid;
BEGIN
  IF auth.uid() IS NOT NULL
     AND NOT (core.has_role('SystemAdmin') OR core.has_role('AcademicDirector')) THEN
    RAISE EXCEPTION 'Only the System Admin can record a backup'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  INSERT INTO platform.backup_runs (kind, status, evidence, details)
  VALUES (p_kind, p_status, p_evidence, p_details)
  RETURNING id INTO v_id;

  IF p_status <> 'ok' THEN
    INSERT INTO platform.outbox (event_type, payload)
    VALUES ('ops.backup_failed', jsonb_build_object('backup_id', v_id, 'kind', p_kind, 'status', p_status));
  END IF;

  RETURN v_id;
END;
$$;

-- A teaching/exam window may open only when a recent load test passed.
CREATE OR REPLACE FUNCTION platform.window_open_allowed(p_window_start timestamptz)
RETURNS boolean
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_days int := platform.setting_int('load.test_valid_days', 30);
BEGIN
  IF NOT platform.release_allowed(p_window_start) THEN
    RETURN false;
  END IF;

  RETURN EXISTS (
    SELECT 1 FROM platform.load_tests
    WHERE passed = true
      AND tested_at > p_window_start - (v_days || ' days')::interval
  );
END;
$$;

-- Capture is allowed only with the matching recorded consent.
CREATE OR REPLACE FUNCTION platform.can_capture(p_user_id uuid, p_purpose text)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT p_purpose IN ('session_voice_video', 'exam_face_check')
     AND platform.has_consent(p_user_id, p_purpose);
$$;

CREATE OR REPLACE FUNCTION platform.require_capture_consent(p_purpose text)
RETURNS void
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF NOT platform.can_capture(auth.uid(), p_purpose) THEN
    RAISE EXCEPTION 'Recorded consent is required before capture for %', p_purpose
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_capture_consent';
  END IF;
END;
$$;

CREATE TABLE IF NOT EXISTS platform.spend_alert_events (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  provider text NOT NULL,
  amount numeric NOT NULL,
  threshold numeric NOT NULL,
  currency text NOT NULL DEFAULT 'USD',
  fired_at timestamptz NOT NULL DEFAULT now(),
  notified_to uuid REFERENCES auth.users (id),
  details jsonb NOT NULL DEFAULT '{}'::jsonb
);

CREATE OR REPLACE FUNCTION platform.check_spend(p_provider text, p_amount numeric)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_alert platform.spend_alerts;
BEGIN
  SELECT * INTO v_alert
  FROM platform.spend_alerts
  WHERE provider = p_provider AND enabled = true
  LIMIT 1;

  IF NOT FOUND OR p_amount <= v_alert.threshold THEN
    RETURN false;
  END IF;

  INSERT INTO platform.spend_alert_events (provider, amount, threshold, currency, details)
  VALUES (p_provider, p_amount, v_alert.threshold, v_alert.currency,
    jsonb_build_object('alert_id', v_alert.id));

  INSERT INTO platform.outbox (event_type, payload)
  VALUES ('finance.spend_alert', jsonb_build_object(
    'provider', p_provider, 'amount', p_amount, 'threshold', v_alert.threshold,
    'currency', v_alert.currency));

  RETURN true;
END;
$$;

CREATE OR REPLACE FUNCTION platform.record_cost_report(
  p_period_start date,
  p_period_end date,
  p_provider text,
  p_amount numeric,
  p_currency text DEFAULT 'USD'
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_id uuid;
BEGIN
  IF auth.uid() IS NOT NULL
     AND NOT (core.has_role('FinanceOfficer') OR core.has_role('SystemAdmin')) THEN
    RAISE EXCEPTION 'Only the Finance Officer or System Admin can record a cost report'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  INSERT INTO platform.cost_reports (period_start, period_end, provider, amount, currency, sent_to_finance_at)
  VALUES (p_period_start, p_period_end, p_provider, p_amount, p_currency, now())
  RETURNING id INTO v_id;

  INSERT INTO platform.outbox (event_type, payload)
  VALUES ('finance.cost_report', jsonb_build_object(
    'report_id', v_id, 'period_start', p_period_start, 'period_end', p_period_end,
    'provider', p_provider, 'amount', p_amount, 'currency', p_currency));

  RETURN v_id;
END;
$$;

-- ============================================================
-- RLS
-- ============================================================
ALTER TABLE platform.gates ENABLE ROW LEVEL SECURITY;
ALTER TABLE platform.feature_flags ENABLE ROW LEVEL SECURITY;
ALTER TABLE platform.consent_purposes ENABLE ROW LEVEL SECURITY;
ALTER TABLE platform.consents ENABLE ROW LEVEL SECURITY;
ALTER TABLE platform.legal_documents ENABLE ROW LEVEL SECURITY;
ALTER TABLE platform.legal_acceptances ENABLE ROW LEVEL SECURITY;
ALTER TABLE platform.rights_cases ENABLE ROW LEVEL SECURITY;
ALTER TABLE platform.breaches ENABLE ROW LEVEL SECURITY;
ALTER TABLE platform.processing_register ENABLE ROW LEVEL SECURITY;
ALTER TABLE platform.transfer_register ENABLE ROW LEVEL SECURITY;
ALTER TABLE platform.retention_schedule ENABLE ROW LEVEL SECURITY;
ALTER TABLE platform.deletion_log ENABLE ROW LEVEL SECURITY;
ALTER TABLE platform.export_registry ENABLE ROW LEVEL SECURITY;
ALTER TABLE platform.data_subject_exports ENABLE ROW LEVEL SECURITY;
ALTER TABLE platform.api_keys ENABLE ROW LEVEL SECURITY;
ALTER TABLE platform.api_call_audit ENABLE ROW LEVEL SECURITY;
ALTER TABLE platform.incidents ENABLE ROW LEVEL SECURITY;
ALTER TABLE platform.restore_drills ENABLE ROW LEVEL SECURITY;
ALTER TABLE platform.load_tests ENABLE ROW LEVEL SECURITY;
ALTER TABLE platform.pen_tests ENABLE ROW LEVEL SECURITY;
ALTER TABLE platform.cost_reports ENABLE ROW LEVEL SECURITY;
ALTER TABLE platform.spend_alerts ENABLE ROW LEVEL SECURITY;
ALTER TABLE platform.alert_rules ENABLE ROW LEVEL SECURITY;
ALTER TABLE platform.drift_findings ENABLE ROW LEVEL SECURITY;
ALTER TABLE platform.release_freeze_windows ENABLE ROW LEVEL SECURITY;
ALTER TABLE platform.dpia_records ENABLE ROW LEVEL SECURITY;
ALTER TABLE platform.agreement_templates ENABLE ROW LEVEL SECURITY;
ALTER TABLE platform.agreement_acceptances ENABLE ROW LEVEL SECURITY;
ALTER TABLE platform.environments ENABLE ROW LEVEL SECURITY;
ALTER TABLE platform.backup_runs ENABLE ROW LEVEL SECURITY;
ALTER TABLE platform.spend_alert_events ENABLE ROW LEVEL SECURITY;

-- Public reference data
DROP POLICY IF EXISTS gates_read ON platform.gates;
CREATE POLICY gates_read ON platform.gates
  FOR SELECT TO authenticated USING (true);

DROP POLICY IF EXISTS feature_flags_read ON platform.feature_flags;
CREATE POLICY feature_flags_read ON platform.feature_flags
  FOR SELECT TO authenticated USING (true);

DROP POLICY IF EXISTS consent_purposes_read ON platform.consent_purposes;
CREATE POLICY consent_purposes_read ON platform.consent_purposes
  FOR SELECT TO anon, authenticated USING (true);

DROP POLICY IF EXISTS legal_documents_read ON platform.legal_documents;
CREATE POLICY legal_documents_read ON platform.legal_documents
  FOR SELECT TO anon, authenticated USING (true);

DROP POLICY IF EXISTS freeze_windows_read ON platform.release_freeze_windows;
CREATE POLICY freeze_windows_read ON platform.release_freeze_windows
  FOR SELECT TO authenticated USING (true);

-- Student-owned records
DROP POLICY IF EXISTS consents_self ON platform.consents;
CREATE POLICY consents_self ON platform.consents
  FOR SELECT TO authenticated USING (user_id = auth.uid());

DROP POLICY IF EXISTS legal_acceptances_self ON platform.legal_acceptances;
CREATE POLICY legal_acceptances_self ON platform.legal_acceptances
  FOR SELECT TO authenticated USING (user_id = auth.uid());

DROP POLICY IF EXISTS rights_cases_self ON platform.rights_cases;
CREATE POLICY rights_cases_self ON platform.rights_cases
  FOR SELECT TO authenticated USING (user_id = auth.uid());

DROP POLICY IF EXISTS exports_self ON platform.data_subject_exports;
CREATE POLICY exports_self ON platform.data_subject_exports
  FOR SELECT TO authenticated USING (user_id = auth.uid());

DROP POLICY IF EXISTS agreement_acceptances_self ON platform.agreement_acceptances;
CREATE POLICY agreement_acceptances_self ON platform.agreement_acceptances
  FOR SELECT TO authenticated USING (user_id = auth.uid());

-- Staff access
DROP POLICY IF EXISTS consents_staff_read ON platform.consents;
CREATE POLICY consents_staff_read ON platform.consents
  FOR SELECT TO authenticated
  USING (core.has_role('DataProtectionOfficer') OR core.has_role('SystemAdmin') OR core.has_role('AcademicDirector'));

DROP POLICY IF EXISTS legal_acceptances_staff_read ON platform.legal_acceptances;
CREATE POLICY legal_acceptances_staff_read ON platform.legal_acceptances
  FOR SELECT TO authenticated
  USING (core.has_role('DataProtectionOfficer') OR core.has_role('SystemAdmin'));

DROP POLICY IF EXISTS rights_cases_staff_read ON platform.rights_cases;
CREATE POLICY rights_cases_staff_read ON platform.rights_cases
  FOR SELECT TO authenticated
  USING (core.has_role('DataProtectionOfficer') OR core.has_role('SystemAdmin'));

DROP POLICY IF EXISTS breaches_staff_read ON platform.breaches;
CREATE POLICY breaches_staff_read ON platform.breaches
  FOR SELECT TO authenticated
  USING (core.has_role('DataProtectionOfficer') OR core.has_role('SystemAdmin') OR core.has_role('AcademicDirector'));

DROP POLICY IF EXISTS processing_register_read ON platform.processing_register;
CREATE POLICY processing_register_read ON platform.processing_register
  FOR SELECT TO authenticated
  USING (core.has_role('DataProtectionOfficer') OR core.has_role('SystemAdmin') OR core.has_role('AcademicDirector'));

DROP POLICY IF EXISTS transfer_register_read ON platform.transfer_register;
CREATE POLICY transfer_register_read ON platform.transfer_register
  FOR SELECT TO authenticated
  USING (core.has_role('DataProtectionOfficer') OR core.has_role('SystemAdmin') OR core.has_role('AcademicDirector'));

DROP POLICY IF EXISTS retention_schedule_read ON platform.retention_schedule;
CREATE POLICY retention_schedule_read ON platform.retention_schedule
  FOR SELECT TO authenticated
  USING (core.has_role('DataProtectionOfficer') OR core.has_role('SystemAdmin'));

DROP POLICY IF EXISTS deletion_log_read ON platform.deletion_log;
CREATE POLICY deletion_log_read ON platform.deletion_log
  FOR SELECT TO authenticated
  USING (core.has_role('DataProtectionOfficer') OR core.has_role('SystemAdmin'));

DROP POLICY IF EXISTS export_registry_read ON platform.export_registry;
CREATE POLICY export_registry_read ON platform.export_registry
  FOR SELECT TO authenticated
  USING (core.has_role('DataProtectionOfficer') OR core.has_role('SystemAdmin'));

DROP POLICY IF EXISTS exports_staff_read ON platform.data_subject_exports;
CREATE POLICY exports_staff_read ON platform.data_subject_exports
  FOR SELECT TO authenticated
  USING (core.has_role('DataProtectionOfficer') OR core.has_role('SystemAdmin'));

DROP POLICY IF EXISTS api_keys_admin ON platform.api_keys;
CREATE POLICY api_keys_admin ON platform.api_keys
  FOR ALL TO authenticated
  USING (core.has_role('SystemAdmin'))
  WITH CHECK (core.has_role('SystemAdmin'));

DROP POLICY IF EXISTS api_call_audit_read ON platform.api_call_audit;
CREATE POLICY api_call_audit_read ON platform.api_call_audit
  FOR SELECT TO authenticated
  USING (core.has_role('SystemAdmin') OR core.has_role('DataProtectionOfficer'));

DROP POLICY IF EXISTS incidents_read ON platform.incidents;
CREATE POLICY incidents_read ON platform.incidents
  FOR SELECT TO authenticated
  USING (core.has_role('SystemAdmin') OR core.has_role('AcademicDirector') OR core.has_role('DataProtectionOfficer'));

DROP POLICY IF EXISTS drills_read ON platform.restore_drills;
CREATE POLICY drills_read ON platform.restore_drills
  FOR SELECT TO authenticated
  USING (core.has_role('SystemAdmin') OR core.has_role('AcademicDirector'));

DROP POLICY IF EXISTS load_tests_read ON platform.load_tests;
CREATE POLICY load_tests_read ON platform.load_tests
  FOR SELECT TO authenticated
  USING (core.has_role('SystemAdmin') OR core.has_role('AcademicDirector'));

DROP POLICY IF EXISTS pen_tests_read ON platform.pen_tests;
CREATE POLICY pen_tests_read ON platform.pen_tests
  FOR SELECT TO authenticated
  USING (core.has_role('SystemAdmin') OR core.has_role('AcademicDirector'));

DROP POLICY IF EXISTS cost_reports_read ON platform.cost_reports;
CREATE POLICY cost_reports_read ON platform.cost_reports
  FOR SELECT TO authenticated
  USING (core.has_role('FinanceOfficer') OR core.has_role('SystemAdmin') OR core.has_role('AcademicDirector'));

DROP POLICY IF EXISTS spend_alerts_read ON platform.spend_alerts;
CREATE POLICY spend_alerts_read ON platform.spend_alerts
  FOR SELECT TO authenticated
  USING (core.has_role('FinanceOfficer') OR core.has_role('SystemAdmin'));

DROP POLICY IF EXISTS alert_rules_read ON platform.alert_rules;
CREATE POLICY alert_rules_read ON platform.alert_rules
  FOR SELECT TO authenticated
  USING (core.has_role('SystemAdmin') OR core.has_role('AcademicDirector'));

DROP POLICY IF EXISTS drift_findings_read ON platform.drift_findings;
CREATE POLICY drift_findings_read ON platform.drift_findings
  FOR SELECT TO authenticated USING (core.has_role('SystemAdmin'));

DROP POLICY IF EXISTS dpia_read ON platform.dpia_records;
CREATE POLICY dpia_read ON platform.dpia_records
  FOR SELECT TO authenticated
  USING (core.has_role('DataProtectionOfficer') OR core.has_role('SystemAdmin') OR core.has_role('AcademicDirector'));

DROP POLICY IF EXISTS agreement_templates_read ON platform.agreement_templates;
CREATE POLICY agreement_templates_read ON platform.agreement_templates
  FOR SELECT TO authenticated USING (true);

DROP POLICY IF EXISTS agreement_acceptances_staff_read ON platform.agreement_acceptances;
CREATE POLICY agreement_acceptances_staff_read ON platform.agreement_acceptances
  FOR SELECT TO authenticated
  USING (core.has_role('FinanceOfficer') OR core.has_role('DataProtectionOfficer') OR core.has_role('SystemAdmin'));

DROP POLICY IF EXISTS environments_read ON platform.environments;
CREATE POLICY environments_read ON platform.environments
  FOR SELECT TO authenticated
  USING (core.has_role('SystemAdmin') OR core.has_role('AcademicDirector') OR core.has_role('DataProtectionOfficer'));

DROP POLICY IF EXISTS backup_runs_read ON platform.backup_runs;
CREATE POLICY backup_runs_read ON platform.backup_runs
  FOR SELECT TO authenticated
  USING (core.has_role('SystemAdmin') OR core.has_role('AcademicDirector'));

DROP POLICY IF EXISTS spend_alert_events_read ON platform.spend_alert_events;
CREATE POLICY spend_alert_events_read ON platform.spend_alert_events
  FOR SELECT TO authenticated
  USING (core.has_role('FinanceOfficer') OR core.has_role('SystemAdmin'));

-- ============================================================
-- API VIEWS
-- ============================================================
CREATE OR REPLACE VIEW api.gate_status
WITH (security_invoker = false)
AS
SELECT gate, title, (passed_at IS NOT NULL) AS passed, passed_at
FROM platform.gates;

CREATE OR REPLACE VIEW api.legal_current
WITH (security_invoker = false)
AS
SELECT DISTINCT ON (code)
  code, version, title, url, effective_from, requires_acceptance
FROM platform.legal_documents
WHERE effective_from <= now()
ORDER BY code, effective_from DESC, version DESC;

CREATE OR REPLACE VIEW api.my_consents
WITH (security_invoker = true)
AS
SELECT
  c.id,
  c.purpose_code,
  p.label,
  c.wording_version,
  c.granted_at,
  c.channel::text AS channel,
  c.withdrawn_at
FROM platform.consents c
JOIN platform.consent_purposes p ON p.code = c.purpose_code
WHERE c.user_id = auth.uid();

CREATE OR REPLACE VIEW api.my_rights_cases
WITH (security_invoker = true)
AS
SELECT
  id, request_type::text AS request_type, status::text AS status,
  opened_at, due_at, closed_at, resolution
FROM platform.rights_cases
WHERE user_id = auth.uid();

CREATE OR REPLACE VIEW api.my_legal_acceptances
WITH (security_invoker = true)
AS
SELECT document_code, version, accepted_at
FROM platform.legal_acceptances
WHERE user_id = auth.uid();

-- The existing auth package reads these three records. They are exposed only
-- through the api schema, with RLS and a self filter.
CREATE OR REPLACE VIEW api.my_profile
WITH (security_invoker = true)
AS
SELECT * FROM core.profiles WHERE user_id = auth.uid();

CREATE OR REPLACE VIEW api.my_role_assignments
WITH (security_invoker = true)
AS
SELECT * FROM core.role_assignments WHERE user_id = auth.uid();

CREATE OR REPLACE VIEW api.my_staff_account
WITH (security_invoker = true)
AS
SELECT * FROM core.staff_accounts WHERE user_id = auth.uid();

GRANT SELECT ON api.gate_status TO anon, authenticated;
GRANT SELECT ON api.legal_current TO anon, authenticated;
GRANT SELECT ON api.my_consents TO authenticated;
GRANT SELECT ON api.my_rights_cases TO authenticated;
GRANT SELECT ON api.my_legal_acceptances TO authenticated;
GRANT SELECT ON api.my_profile TO authenticated, service_role;
GRANT SELECT ON api.my_role_assignments TO authenticated, service_role;
GRANT SELECT ON api.my_staff_account TO authenticated, service_role;

-- ============================================================
-- FUNCTION GRANTS
-- ============================================================
GRANT EXECUTE ON FUNCTION platform.gate_status(text) TO authenticated, anon;
GRANT EXECUTE ON FUNCTION platform.require_gates(text[]) TO authenticated;
GRANT EXECUTE ON FUNCTION platform.record_gate(text, text, text) TO authenticated;
GRANT EXECUTE ON FUNCTION platform.applications_open(uuid) TO authenticated, anon;
GRANT EXECUTE ON FUNCTION platform.payout_allowed() TO authenticated;
GRANT EXECUTE ON FUNCTION platform.foreign_paid_enrolment_allowed() TO authenticated, anon;
GRANT EXECUTE ON FUNCTION platform.registration_number_visible() TO anon, authenticated;
GRANT EXECUTE ON FUNCTION platform.feature_enabled(text, text) TO authenticated, anon;
GRANT EXECUTE ON FUNCTION platform.record_consent(text, platform.consent_channel, jsonb) TO authenticated;
GRANT EXECUTE ON FUNCTION platform.withdraw_consent(text) TO authenticated;
GRANT EXECUTE ON FUNCTION platform.has_consent(uuid, text) TO authenticated;
GRANT EXECUTE ON FUNCTION platform.require_consent(text) TO authenticated;
GRANT EXECUTE ON FUNCTION platform.current_legal_version(text) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION platform.accept_legal_version(text, text, inet, text) TO authenticated;
GRANT EXECUTE ON FUNCTION platform.user_has_accepted_current(text) TO authenticated;
GRANT EXECUTE ON FUNCTION platform.require_legal_acceptance(text) TO authenticated;
GRANT EXECUTE ON FUNCTION platform.open_rights_case(platform.rights_request_type, jsonb) TO authenticated;
GRANT EXECUTE ON FUNCTION platform.close_rights_case(uuid, text, jsonb) TO authenticated;
GRANT EXECUTE ON FUNCTION platform.log_breach(text, platform.incident_severity, int, timestamptz) TO authenticated;
GRANT EXECUTE ON FUNCTION platform.notify_breach(uuid, boolean, boolean, text) TO authenticated;
GRANT EXECUTE ON FUNCTION platform.retention_sweep() TO authenticated;
GRANT EXECUTE ON FUNCTION platform.register_export_table(text, text, text, text) TO authenticated;
GRANT EXECUTE ON FUNCTION platform.export_registry_missing() TO authenticated;
GRANT EXECUTE ON FUNCTION platform.request_student_export() TO authenticated;
GRANT EXECUTE ON FUNCTION platform.student_export(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION platform.create_api_key(text[], int, uuid, timestamptz) TO authenticated;
GRANT EXECUTE ON FUNCTION platform.revoke_api_key(text) TO authenticated;
GRANT EXECUTE ON FUNCTION platform.verify_api_key(text) TO authenticated;
GRANT EXECUTE ON FUNCTION platform.log_api_call(uuid, text, text, int, text, text, uuid, inet) TO authenticated;
GRANT EXECUTE ON FUNCTION platform.open_incident(platform.incident_severity, text) TO authenticated;
GRANT EXECUTE ON FUNCTION platform.ack_incident(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION platform.close_incident(uuid, text) TO authenticated;
GRANT EXECUTE ON FUNCTION platform.record_restore_drill(numeric, int, text) TO authenticated;
GRANT EXECUTE ON FUNCTION platform.record_load_test(int, numeric, numeric, text) TO authenticated;
GRANT EXECUTE ON FUNCTION platform.record_pen_test(text, int, int, int, int, text) TO authenticated;
GRANT EXECUTE ON FUNCTION platform.release_allowed(timestamptz) TO authenticated, anon;
GRANT EXECUTE ON FUNCTION platform.accept_agreement(text, text, text) TO authenticated;
GRANT EXECUTE ON FUNCTION platform.environment_ready(text) TO authenticated;
GRANT EXECUTE ON FUNCTION platform.assert_environment_ready(text) TO authenticated;
GRANT EXECUTE ON FUNCTION platform.record_backup(text, text, text, jsonb) TO authenticated;
GRANT EXECUTE ON FUNCTION platform.window_open_allowed(timestamptz) TO authenticated, anon;
GRANT EXECUTE ON FUNCTION platform.can_capture(uuid, text) TO authenticated;
GRANT EXECUTE ON FUNCTION platform.require_capture_consent(text) TO authenticated;
GRANT EXECUTE ON FUNCTION platform.check_spend(text, numeric) TO authenticated;
GRANT EXECUTE ON FUNCTION platform.record_cost_report(date, date, text, numeric, text) TO authenticated;

-- Table privileges. RLS remains the row gate; these grants only make the
-- schema reachable by the API roles.
GRANT USAGE ON SCHEMA platform TO service_role;
GRANT USAGE ON SCHEMA core TO service_role;
GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA core TO service_role;
GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA platform TO authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA platform TO service_role;
