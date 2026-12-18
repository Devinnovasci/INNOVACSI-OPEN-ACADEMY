-- Migration 0009: Documents, credentials, badges and student work
-- InnovaSci Open Academy - SM-G
-- Document engine, Institutional Asset Vault, PKI signatures, verification,
-- Open Badges 3.0, portfolio consent and certificate clearance.

CREATE SCHEMA IF NOT EXISTS credentials;

-- ============================================================
-- ENUMS
-- ============================================================
DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE credentials.document_type AS ENUM (
        'certificate',
        'transcript',
        'level_statement',
        'admission_letter',
        'scholarship_letter',
        'letterhead',
        'invoice',
        'receipt',
        'exam_slip',
        'enrolment_confirmation',
        'proof_of_enrolment',
        'certified_true_copy',
        'provisional_statement',
        'change_notice',
        'appointment_letter',
        'certificate_of_service',
        'reference_letter',
        'circular',
        'conduct_outcome_letter',
        'appeal_outcome_letter',
        'sponsor_confirmation',
        'sponsor_results_report',
        'credit_note',
        'refund_note',
        'id_card'
      );
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;

DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE credentials.document_status AS ENUM ('draft', 'issued', 'superseded', 'revoked');
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;

DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE credentials.vault_kind AS ENUM (
        'logo', 'watermark', 'seal', 'letterhead',
        'stamp_officer', 'stamp_domain_lead', 'stamp_functional',
        'signatory_certificate'
      );
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;

DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE credentials.template_status AS ENUM ('draft', 'approved', 'retired');
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;

DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE credentials.signature_method AS ENUM ('pades', 'unsigned');
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;

DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE credentials.signatory_status AS ENUM ('active', 'expired', 'revoked');
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;

DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE credentials.badge_status AS ENUM ('active', 'revoked');
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;

DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE credentials.portfolio_visibility AS ENUM ('private', 'employers', 'public');
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;

DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE credentials.clearance_check AS ENUM (
        'result_final', 'fees_clear', 'no_open_case', 'identity_complete', 'good_standing'
      );
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;

DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE credentials.stamp_kind AS ENUM ('officer', 'domain_lead', 'functional');
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;

DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE credentials.verification_result AS ENUM ('valid', 'superseded', 'revoked', 'not_found');
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;

-- ============================================================
-- REFERENCE, STAMP AND MARK DATA
-- ============================================================
CREATE TABLE IF NOT EXISTS credentials.stamp_codes (
  code text PRIMARY KEY,
  kind credentials.stamp_kind NOT NULL,
  label text NOT NULL,
  colour text NOT NULL DEFAULT 'navy' CHECK (colour IN ('navy', 'purple')),
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS credentials.document_marks (
  document_type credentials.document_type PRIMARY KEY,
  mark text NOT NULL CHECK (mark IN ('seal', 'emblem', 'lockup', 'small_mark')),
  watermark_strength text NOT NULL CHECK (watermark_strength IN ('none', 'light', 'medium', 'strong')),
  signature_rule text NOT NULL CHECK (signature_rule IN ('none', 'single', 'dual')),
  stamp_code text REFERENCES credentials.stamp_codes (code),
  effective_from date NOT NULL DEFAULT CURRENT_DATE,
  updated_by uuid REFERENCES auth.users (id),
  updated_at timestamptz NOT NULL DEFAULT now()
);

-- ============================================================
-- TEMPLATES, VAULT, SIGNATORIES
-- ============================================================
CREATE TABLE IF NOT EXISTS credentials.templates (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid (),
  type credentials.document_type NOT NULL,
  version int NOT NULL CHECK (version > 0),
  locale text NOT NULL DEFAULT 'en',
  layout text NOT NULL,
  field_schema jsonb NOT NULL DEFAULT '{}'::jsonb,
  status credentials.template_status NOT NULL DEFAULT 'draft',
  approved_by uuid REFERENCES auth.users (id),
  approved_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now (),
  updated_at timestamptz NOT NULL DEFAULT now (),
  UNIQUE (type, version, locale)
);

CREATE INDEX IF NOT EXISTS idx_templates_type_status ON credentials.templates (type, status);

CREATE TABLE IF NOT EXISTS credentials.vault_assets (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid (),
  kind credentials.vault_kind NOT NULL,
  storage_path text NOT NULL,
  version int NOT NULL CHECK (version > 0),
  sha256 text,
  notes text,
  uploaded_by uuid NOT NULL REFERENCES auth.users (id),
  uploaded_at timestamptz NOT NULL DEFAULT now (),
  active boolean NOT NULL DEFAULT true,
  UNIQUE (storage_path, version)
);

CREATE INDEX IF NOT EXISTS idx_vault_assets_kind ON credentials.vault_assets (kind, active);

CREATE TABLE IF NOT EXISTS credentials.signatories (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid (),
  user_id uuid NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  role core.role_type NOT NULL CHECK (role IN ('Registrar', 'AcademicDirector')),
  certificate_ref text NOT NULL,
  valid_from timestamptz NOT NULL,
  valid_to timestamptz NOT NULL,
  status credentials.signatory_status NOT NULL DEFAULT 'active',
  created_at timestamptz NOT NULL DEFAULT now (),
  UNIQUE (user_id, role),
  CHECK (valid_to > valid_from)
);

-- ============================================================
-- DOCUMENTS, SIGNATURES, AUTHORISATIONS
-- ============================================================
CREATE TABLE IF NOT EXISTS credentials.documents (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid (),
  reference_no text NOT NULL UNIQUE,
  type credentials.document_type NOT NULL,
  holder_id uuid REFERENCES auth.users (id) ON DELETE SET NULL,
  enrolment_id uuid REFERENCES admissions.enrolments (id) ON DELETE SET NULL,
  programme_id uuid REFERENCES org.programmes (id),
  level academic.level,
  template_id uuid NOT NULL REFERENCES credentials.templates (id),
  data_snapshot jsonb NOT NULL,
  sha256 text NOT NULL,
  storage_path text,
  status credentials.document_status NOT NULL DEFAULT 'draft',
  is_test boolean NOT NULL DEFAULT false,
  supersedes_id uuid REFERENCES credentials.documents (id),
  revoked_reason text,
  batch_ref text,
  issued_by uuid REFERENCES auth.users (id),
  issued_at timestamptz,
  erased_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now (),
  updated_at timestamptz NOT NULL DEFAULT now (),
  CONSTRAINT chk_revoked_reason CHECK (status <> 'revoked' OR revoked_reason IS NOT NULL)
);

CREATE INDEX IF NOT EXISTS idx_documents_holder ON credentials.documents (holder_id, type);
CREATE INDEX IF NOT EXISTS idx_documents_status ON credentials.documents (status, type);
CREATE INDEX IF NOT EXISTS idx_documents_programme ON credentials.documents (programme_id, type);

CREATE TABLE IF NOT EXISTS credentials.document_signatures (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid (),
  document_id uuid NOT NULL REFERENCES credentials.documents (id) ON DELETE CASCADE,
  signatory_id uuid NOT NULL REFERENCES credentials.signatories (id),
  signed_by uuid NOT NULL REFERENCES auth.users (id),
  signed_at timestamptz NOT NULL DEFAULT now (),
  method credentials.signature_method NOT NULL DEFAULT 'pades',
  timestamp_token text,
  signature_order int NOT NULL DEFAULT 1,
  UNIQUE (document_id, signatory_id)
);

CREATE TABLE IF NOT EXISTS credentials.signing_authorisations (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid (),
  signatory_id uuid NOT NULL REFERENCES credentials.signatories (id) ON DELETE CASCADE,
  signatory_user_id uuid NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  batch_ref text NOT NULL,
  max_documents int NOT NULL CHECK (max_documents > 0),
  used_documents int NOT NULL DEFAULT 0 CHECK (used_documents >= 0),
  expires_at timestamptz NOT NULL,
  webauthn_verified_at timestamptz NOT NULL,
  revoked_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now (),
  UNIQUE (signatory_id, batch_ref),
  CHECK (used_documents <= max_documents)
);

CREATE INDEX IF NOT EXISTS idx_signing_auth_active ON credentials.signing_authorisations (signatory_user_id, expires_at)
WHERE revoked_at IS NULL;

-- ============================================================
-- VERIFICATION, SHARING AND BADGES
-- ============================================================
CREATE TABLE IF NOT EXISTS credentials.verification_log (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid (),
  reference_no text NOT NULL,
  at timestamptz NOT NULL DEFAULT now (),
  country char(2),
  result credentials.verification_result NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_verification_log_at ON credentials.verification_log (at DESC);

CREATE TABLE IF NOT EXISTS credentials.share_consents (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid (),
  document_id uuid NOT NULL UNIQUE REFERENCES credentials.documents (id) ON DELETE CASCADE,
  show_name boolean NOT NULL DEFAULT false,
  show_grades boolean NOT NULL DEFAULT false,
  consent_id uuid REFERENCES platform.consents (id),
  withdrawn_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now ()
);

CREATE TABLE IF NOT EXISTS credentials.badges (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid (),
  document_id uuid NOT NULL UNIQUE REFERENCES credentials.documents (id) ON DELETE CASCADE,
  assertion_json jsonb NOT NULL,
  status credentials.badge_status NOT NULL DEFAULT 'active',
  issued_at timestamptz NOT NULL DEFAULT now (),
  revoked_at timestamptz,
  revoked_reason text
);

CREATE TABLE IF NOT EXISTS credentials.id_cards (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid (),
  holder_id uuid NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  enrolment_id uuid REFERENCES admissions.enrolments (id) ON DELETE SET NULL,
  status text NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'paused', 'graduated')),
  token_secret_ref text NOT NULL,
  issued_at timestamptz NOT NULL DEFAULT now (),
  UNIQUE (holder_id, enrolment_id)
);

CREATE TABLE IF NOT EXISTS credentials.id_card_tokens (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid (),
  id_card_id uuid NOT NULL REFERENCES credentials.id_cards (id) ON DELETE CASCADE,
  token_hash text NOT NULL UNIQUE,
  expires_at timestamptz NOT NULL,
  used_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now ()
);

CREATE INDEX IF NOT EXISTS idx_id_card_tokens_expiry ON credentials.id_card_tokens (expires_at);

-- ============================================================
-- CLEARANCE AND FEE GATE
-- ============================================================
CREATE TABLE IF NOT EXISTS credentials.clearances (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid (),
  student_id uuid NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  programme_id uuid NOT NULL REFERENCES org.programmes (id) ON DELETE CASCADE,
  check_code credentials.clearance_check NOT NULL,
  passed boolean NOT NULL,
  cleared_by uuid REFERENCES auth.users (id),
  cleared_at timestamptz NOT NULL DEFAULT now (),
  detail text,
  created_at timestamptz NOT NULL DEFAULT now (),
  UNIQUE (student_id, programme_id, check_code)
);

CREATE INDEX IF NOT EXISTS idx_clearances_programme ON credentials.clearances (programme_id, check_code, passed);

-- Fee status is supplied by SM-F. G only reads the projection, so a missing
-- finance module can never be mistaken for a cleared balance.
CREATE TABLE IF NOT EXISTS credentials.fee_clearances (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid (),
  student_id uuid NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  programme_id uuid NOT NULL REFERENCES org.programmes (id) ON DELETE CASCADE,
  cleared boolean NOT NULL DEFAULT false,
  outstanding_minor bigint NOT NULL DEFAULT 0 CHECK (outstanding_minor >= 0),
  currency char(3) NOT NULL DEFAULT 'NGN',
  source text NOT NULL DEFAULT 'finance',
  detail jsonb NOT NULL DEFAULT '{}'::jsonb,
  recorded_by uuid REFERENCES auth.users (id),
  recorded_at timestamptz NOT NULL DEFAULT now (),
  UNIQUE (student_id, programme_id)
);

CREATE TABLE IF NOT EXISTS credentials.document_requests (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid (),
  student_id uuid NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  document_type credentials.document_type NOT NULL,
  document_id uuid REFERENCES credentials.documents (id) ON DELETE SET NULL,
  requested_at timestamptz NOT NULL DEFAULT now ()
);

CREATE INDEX IF NOT EXISTS idx_document_requests_month ON credentials.document_requests (student_id, document_type, requested_at DESC);

-- ============================================================
-- STUDENT WORK AND PORTFOLIO (CF6)
-- ============================================================
CREATE TABLE IF NOT EXISTS credentials.portfolio_items (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid (),
  student_id uuid NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  source_submission_id uuid REFERENCES assessment.milestone_submissions (id) ON DELETE SET NULL,
  title text NOT NULL,
  description text,
  file_path text,
  visibility credentials.portfolio_visibility NOT NULL DEFAULT 'private',
  consent_id uuid REFERENCES platform.consents (id),
  declarations jsonb NOT NULL DEFAULT '{}'::jsonb,
  withdrawn_at timestamptz,
  public_hidden_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now (),
  updated_at timestamptz NOT NULL DEFAULT now (),
  CONSTRAINT chk_portfolio_consent CHECK (
    visibility = 'private'
    OR (consent_id IS NOT NULL AND withdrawn_at IS NULL)
  )
);

CREATE INDEX IF NOT EXISTS idx_portfolio_items_student ON credentials.portfolio_items (student_id, visibility);

CREATE TABLE IF NOT EXISTS credentials.portfolio_exports (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid (),
  student_id uuid NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  requested_at timestamptz NOT NULL DEFAULT now (),
  storage_path text,
  status text NOT NULL DEFAULT 'queued' CHECK (status IN ('queued', 'ready', 'failed')),
  completed_at timestamptz
);

CREATE TABLE IF NOT EXISTS credentials.erasure_records (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid (),
  person_id uuid NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  requested_at timestamptz NOT NULL DEFAULT now (),
  completed_at timestamptz,
  kept_documents int NOT NULL DEFAULT 0,
  deleted_portfolio_items int NOT NULL DEFAULT 0,
  details jsonb NOT NULL DEFAULT '{}'::jsonb
);

-- ============================================================
-- SETTINGS HELPERS
-- ============================================================
CREATE OR REPLACE FUNCTION credentials.setting_int(p_key text, p_default int)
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

CREATE OR REPLACE FUNCTION credentials.setting_bool(p_key text, p_default boolean)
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


-- A JWT may carry amr as an array or a Postgres array string; accept both.
CREATE OR REPLACE FUNCTION credentials.has_webauthn_factor()
RETURNS boolean
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_amr jsonb;
  v_text text;
BEGIN
  v_amr := current_setting('request.jwt.claims', true)::jsonb -> 'amr';
  IF v_amr IS NULL THEN
    RETURN false;
  END IF;
  IF jsonb_typeof(v_amr) = 'array' THEN
    RETURN EXISTS (
      SELECT 1 FROM jsonb_array_elements(v_amr) e
      WHERE e #>> '{}' IN ('webauthn', 'passkey')
    );
  END IF;
  v_text := COALESCE(v_amr #>> '{}', '');
  RETURN v_text LIKE '%webauthn%' OR v_text LIKE '%passkey%';
END;
$$;

-- ============================================================
-- REFERENCE NUMBERS
-- ============================================================
CREATE OR REPLACE FUNCTION credentials.type_code(p_type credentials.document_type)
RETURNS text
LANGUAGE sql
IMMUTABLE
SET search_path = ''
AS $$
  SELECT CASE p_type
    WHEN 'certificate' THEN 'CERT'
    WHEN 'transcript' THEN 'TRNS'
    WHEN 'level_statement' THEN 'LVLST'
    WHEN 'admission_letter' THEN 'ADML'
    WHEN 'scholarship_letter' THEN 'SCHL'
    WHEN 'letterhead' THEN 'LTRH'
    WHEN 'invoice' THEN 'INV'
    WHEN 'receipt' THEN 'RCPT'
    WHEN 'exam_slip' THEN 'EXSLP'
    WHEN 'enrolment_confirmation' THEN 'ENRC'
    WHEN 'proof_of_enrolment' THEN 'PROOF'
    WHEN 'certified_true_copy' THEN 'CTC'
    WHEN 'provisional_statement' THEN 'PROV'
    WHEN 'change_notice' THEN 'CHG'
    WHEN 'appointment_letter' THEN 'APPT'
    WHEN 'certificate_of_service' THEN 'COS'
    WHEN 'reference_letter' THEN 'REF'
    WHEN 'circular' THEN 'CIRC'
    WHEN 'conduct_outcome_letter' THEN 'COND'
    WHEN 'appeal_outcome_letter' THEN 'APPEAL'
    WHEN 'sponsor_confirmation' THEN 'SPONC'
    WHEN 'sponsor_results_report' THEN 'SPONR'
    WHEN 'credit_note' THEN 'CRN'
    WHEN 'refund_note' THEN 'RFN'
    WHEN 'id_card' THEN 'IDC'
  END;
$$;

CREATE OR REPLACE FUNCTION credentials.check_char(p_payload text)
RETURNS text
LANGUAGE plpgsql
IMMUTABLE
SET search_path = ''
AS $$
DECLARE
  v_chars constant text := '0123456789ABCDEFGHJKMNPQRSTVWXYZ';
  v_sum int := 0;
  i int;
BEGIN
  FOR i IN 1..length(p_payload) LOOP
    v_sum := v_sum + ascii(substr(p_payload, i, 1));
  END LOOP;
  RETURN substr(v_chars, (v_sum % 32) + 1, 1);
END;
$$;

CREATE OR REPLACE FUNCTION credentials.new_reference(p_type credentials.document_type, p_year int DEFAULT extract(year FROM now())::int)
RETURNS text
LANGUAGE plpgsql
VOLATILE
SET search_path = ''
AS $$
DECLARE
  v_chars constant text := '0123456789ABCDEFGHJKMNPQRSTVWXYZ';
  v_body text := '';
  v_idx int;
  i int;
  v_prefix text;
BEGIN
  FOR i IN 1..8 LOOP
    v_idx := (get_byte(extensions.gen_random_bytes(1), 0) % 32) + 1;
    v_body := v_body || substr(v_chars, v_idx, 1);
  END LOOP;
  v_prefix := 'IOA-' || credentials.type_code(p_type) || '-' || p_year::text || '-' || v_body;
  RETURN v_prefix || credentials.check_char(v_prefix);
END;
$$;

-- ============================================================
-- DETERMINISTIC SNAPSHOT HASH
-- ============================================================
CREATE OR REPLACE FUNCTION credentials.snapshot_hash(p_template_version int, p_snapshot jsonb)
RETURNS text
LANGUAGE sql
IMMUTABLE
SET search_path = ''
AS $$
  SELECT encode(
    extensions.digest(
      COALESCE(p_template_version::text, '') || '|' || COALESCE(p_snapshot::text, ''),
      'sha256'
    ),
    'hex'
  );
$$;

-- ============================================================
-- WORDING GUARD: A CERTIFICATE IS NEVER A DEGREE (D16)
-- ============================================================
CREATE OR REPLACE FUNCTION credentials.assert_no_degree(p_value jsonb)
RETURNS void
LANGUAGE plpgsql
IMMUTABLE
SET search_path = ''
AS $$
DECLARE
  v_item jsonb;
  v_key text;
BEGIN
  IF p_value IS NULL THEN
    RETURN;
  END IF;

  CASE jsonb_typeof(p_value)
    WHEN 'string' THEN
      IF lower(p_value #>> '{}') ~ '\mdegree\M' THEN
        RAISE EXCEPTION 'A document may never describe itself as a degree'
          USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_no_degree';
      END IF;
    WHEN 'array' THEN
      FOR v_item IN SELECT * FROM jsonb_array_elements(p_value) LOOP
        PERFORM credentials.assert_no_degree(v_item);
      END LOOP;
    WHEN 'object' THEN
      FOR v_key, v_item IN SELECT * FROM jsonb_each(p_value) LOOP
        PERFORM credentials.assert_no_degree(v_item);
      END LOOP;
    ELSE
      RETURN;
  END CASE;
END;
$$;

CREATE OR REPLACE FUNCTION credentials.band_for(p_score numeric)
RETURNS assessment.result_band
LANGUAGE plpgsql
STABLE
SET search_path = ''
AS $$
BEGIN
  IF p_score IS NULL THEN
    RETURN NULL;
  ELSIF p_score >= credentials.setting_int('assessment.band.distinction', 70) THEN
    RETURN 'distinction';
  ELSIF p_score >= credentials.setting_int('assessment.band.merit', 60) THEN
    RETURN 'merit';
  ELSIF p_score >= credentials.setting_int('assessment.band.pass', 50) THEN
    RETURN 'pass';
  ELSE
    RETURN 'fail';
  END IF;
END;
$$;

-- ============================================================
-- MARKS AND STATUS STAMPS
-- ============================================================
CREATE OR REPLACE FUNCTION credentials.assert_marks_complete()
RETURNS SETOF text
LANGUAGE sql
STABLE
SET search_path = ''
AS $$
  SELECT t::text
  FROM unnest(enum_range(NULL::credentials.document_type)) AS t
  WHERE NOT EXISTS (
    SELECT 1 FROM credentials.document_marks m WHERE m.document_type = t
  );
$$;

CREATE OR REPLACE FUNCTION credentials.status_stamp(p_status credentials.document_status, p_is_test boolean)
RETURNS text
LANGUAGE sql
IMMUTABLE
SET search_path = ''
AS $$
  SELECT CASE
    WHEN p_is_test THEN 'SPECIMEN'
    WHEN p_status = 'issued' THEN 'ISSUED'
    WHEN p_status = 'superseded' THEN 'SUPERSEDED'
    WHEN p_status = 'revoked' THEN 'REVOKED'
    ELSE 'DRAFT'
  END;
$$;

CREATE OR REPLACE FUNCTION credentials.document_status_stamp(p_document_id uuid)
RETURNS text
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT credentials.status_stamp(d.status, d.is_test)
  FROM credentials.documents d
  WHERE d.id = p_document_id;
$$;

-- ============================================================
-- INSTITUTIONAL ASSET VAULT
-- ============================================================
CREATE OR REPLACE FUNCTION credentials.current_asset_versions()
RETURNS jsonb
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT COALESCE(jsonb_object_agg(kind, version), '{}'::jsonb)
  FROM (
    SELECT DISTINCT ON (kind) kind::text AS kind, version
    FROM credentials.vault_assets
    WHERE active
    ORDER BY kind, version DESC
  ) latest;
$$;

CREATE OR REPLACE FUNCTION credentials.record_asset(
  p_kind credentials.vault_kind,
  p_storage_path text,
  p_sha256 text DEFAULT NULL,
  p_notes text DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_user uuid := auth.uid();
  v_version int;
  v_id uuid;
BEGIN
  IF v_user IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = 'insufficient_privilege';
  END IF;
  IF NOT core.has_role('SuperAdmin') THEN
    RAISE EXCEPTION 'Only the Super Admin may write to the Asset Vault'
      USING ERRCODE = 'insufficient_privilege';
  END IF;
  IF core.current_aal() <> 'aal2' OR NOT credentials.has_webauthn_factor() THEN
    RAISE EXCEPTION 'A fresh phishing-resistant factor is required'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  SELECT COALESCE(max(version), 0) + 1 INTO v_version
  FROM credentials.vault_assets WHERE storage_path = p_storage_path;

  INSERT INTO credentials.vault_assets (kind, storage_path, version, sha256, notes, uploaded_by)
  VALUES (p_kind, p_storage_path, v_version, p_sha256, p_notes, v_user)
  RETURNING id INTO v_id;

  PERFORM core.audit('VAULT_ASSET_RECORDED', 'credentials.vault_assets', v_id, NULL,
    jsonb_build_object('kind', p_kind, 'path', p_storage_path, 'version', v_version));

  RETURN v_id;
END;
$$;

-- ============================================================
-- FEE GATE AND CLEARANCE (CF17)
-- ============================================================
CREATE OR REPLACE FUNCTION credentials.fees_clear(p_student_id uuid, p_programme_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT COALESCE((
    SELECT f.cleared FROM credentials.fee_clearances f
    WHERE f.student_id = p_student_id AND f.programme_id = p_programme_id
  ), false);
$$;

CREATE OR REPLACE FUNCTION credentials.record_fee_clearance(
  p_student_id uuid,
  p_programme_id uuid,
  p_cleared boolean,
  p_outstanding_minor bigint DEFAULT 0,
  p_currency char(3) DEFAULT 'NGN',
  p_detail jsonb DEFAULT '{}'::jsonb
)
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
  IF NOT (core.has_role('FinanceOfficer') OR core.has_role('SystemAdmin')) THEN
    RAISE EXCEPTION 'Only the Finance Officer may record a fee clearance'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  INSERT INTO credentials.fee_clearances
    (student_id, programme_id, cleared, outstanding_minor, currency, detail, recorded_by, recorded_at)
  VALUES
    (p_student_id, p_programme_id, p_cleared, p_outstanding_minor, p_currency, p_detail, v_user, now())
  ON CONFLICT (student_id, programme_id) DO UPDATE
    SET cleared = EXCLUDED.cleared,
        outstanding_minor = EXCLUDED.outstanding_minor,
        currency = EXCLUDED.currency,
        detail = EXCLUDED.detail,
        recorded_by = EXCLUDED.recorded_by,
        recorded_at = EXCLUDED.recorded_at;

  PERFORM core.audit('FEE_CLEARANCE_RECORDED', 'credentials.fee_clearances', NULL, NULL,
    jsonb_build_object('student_id', p_student_id, 'programme_id', p_programme_id,
                       'cleared', p_cleared, 'outstanding_minor', p_outstanding_minor));
END;
$$;

CREATE OR REPLACE FUNCTION credentials.level_result_final(
  p_student_id uuid,
  p_programme_id uuid,
  p_level academic.level
)
RETURNS assessment.level_results
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT lr.*
  FROM assessment.level_results lr
  JOIN academic.level_runs run ON run.id = lr.level_run_id
  JOIN org.programmes p ON p.family_id = run.family_id
  WHERE lr.student_id = p_student_id
    AND p.id = p_programme_id
    AND run.level = p_level
    AND lr.final_at IS NOT NULL
  ORDER BY lr.final_at DESC
  LIMIT 1;
$$;

CREATE OR REPLACE FUNCTION credentials.is_exempt(
  p_student_id uuid,
  p_programme_id uuid,
  p_level academic.level
)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT EXISTS (
    SELECT 1 FROM admissions.advanced_standing a
    WHERE a.student_id = p_student_id
      AND a.programme_id = p_programme_id
      AND a.level = p_level
  );
$$;

CREATE OR REPLACE FUNCTION credentials.run_clearance(p_student_id uuid, p_programme_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_actor uuid := auth.uid();
  v_adv assessment.level_results;
  v_result_final boolean := false;
  v_fees boolean := false;
  v_no_case boolean := false;
  v_identity boolean := false;
  v_standing boolean := false;
  v_window int := credentials.setting_int('assessment.final.window_days', 21);
  v_rows jsonb;
BEGIN
  IF v_actor IS NOT NULL
     AND NOT (core.has_role('Registrar') OR core.has_role('SystemAdmin')
              OR core.has_role('FinanceOfficer') OR core.has_role('AcademicDirector')) THEN
    RAISE EXCEPTION 'Not authorised to run certificate clearance'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  v_adv := credentials.level_result_final(p_student_id, p_programme_id, 'advanced');
  v_result_final := v_adv.id IS NOT NULL
    AND v_adv.result = 'passed'
    AND v_adv.final_at <= now() - make_interval(days => v_window);

  v_fees := credentials.fees_clear(p_student_id, p_programme_id);

  v_no_case := NOT EXISTS (
      SELECT 1 FROM assessment.conduct_cases c
      WHERE c.subject_id = p_student_id
        AND c.status IN ('open', 'pl_opinion', 'panel', 'appealed')
    )
    AND NOT EXISTS (
      SELECT 1 FROM assessment.remark_requests r
      WHERE r.student_id = p_student_id AND r.status IN ('requested', 'assigned')
    )
    AND NOT EXISTS (
      SELECT 1 FROM assessment.supplementary_cases s
      WHERE s.student_id = p_student_id AND s.status IN ('requested', 'submitted')
    );

  v_identity := EXISTS (
      SELECT 1 FROM core.profiles p
      WHERE p.user_id = p_student_id
        AND p.legal_name IS NOT NULL
        AND p.country_code IS NOT NULL
    )
    AND EXISTS (SELECT 1 FROM admissions.student_ids s WHERE s.person_id = p_student_id);

  v_standing := EXISTS (
    SELECT 1 FROM core.profiles p
    WHERE p.user_id = p_student_id AND p.status = 'active'
  );

  INSERT INTO credentials.clearances (student_id, programme_id, check_code, passed, cleared_by, detail)
  VALUES
    (p_student_id, p_programme_id, 'result_final', v_result_final, v_actor,
     CASE WHEN v_result_final THEN NULL ELSE 'Advanced result is not final or not a pass' END),
    (p_student_id, p_programme_id, 'fees_clear', v_fees, v_actor,
     CASE WHEN v_fees THEN NULL ELSE 'An instalment is unpaid or unverified' END),
    (p_student_id, p_programme_id, 'no_open_case', v_no_case, v_actor,
     CASE WHEN v_no_case THEN NULL ELSE 'A conduct case, appeal or remarking is open' END),
    (p_student_id, p_programme_id, 'identity_complete', v_identity, v_actor,
     CASE WHEN v_identity THEN NULL ELSE 'The identity record is incomplete' END),
    (p_student_id, p_programme_id, 'good_standing', v_standing, v_actor,
     CASE WHEN v_standing THEN NULL ELSE 'The account is not in good standing' END)
  ON CONFLICT (student_id, programme_id, check_code) DO UPDATE
    SET passed = EXCLUDED.passed,
        cleared_by = EXCLUDED.cleared_by,
        cleared_at = now(),
        detail = EXCLUDED.detail;

  SELECT jsonb_object_agg(check_code, passed) INTO v_rows
  FROM credentials.clearances
  WHERE student_id = p_student_id AND programme_id = p_programme_id;

  RETURN v_rows;
END;
$$;

CREATE OR REPLACE FUNCTION credentials.clearance_passed(p_student_id uuid, p_programme_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT count(*) = 5 AND bool_and(passed)
  FROM credentials.clearances
  WHERE student_id = p_student_id AND programme_id = p_programme_id;
$$;

CREATE OR REPLACE FUNCTION credentials.refresh_clearances()
RETURNS int
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  r record;
  v_count int := 0;
BEGIN
  FOR r IN
    SELECT DISTINCT lr.student_id, p.id AS programme_id
    FROM assessment.level_results lr
    JOIN academic.level_runs run ON run.id = lr.level_run_id
    JOIN org.programmes p ON p.family_id = run.family_id
    WHERE run.level = 'advanced' AND lr.result = 'passed' AND lr.final_at IS NOT NULL
  LOOP
    PERFORM credentials.run_clearance(r.student_id, r.programme_id);
    v_count := v_count + 1;
  END LOOP;
  RETURN v_count;
END;
$$;

-- ============================================================
-- TRANSCRIPT AND CERTIFICATE BUILDERS
-- ============================================================
CREATE OR REPLACE FUNCTION credentials.programme_result(p_student_id uuid, p_programme_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  r record;
  v_lr assessment.level_results;
  v_family_code text;
  v_levels jsonb := '[]'::jsonb;
  v_courses jsonb;
  v_total numeric := 0;
  v_count int := 0;
  v_average numeric;
  v_passed boolean := true;
  v_any boolean := false;
BEGIN
  SELECT f.code INTO v_family_code
  FROM org.programmes p JOIN org.programme_families f ON f.id = p.family_id
  WHERE p.id = p_programme_id;

  FOR r IN
    SELECT level, level_order FROM org.levels
    WHERE programme_id = p_programme_id ORDER BY level_order
  LOOP
    IF credentials.is_exempt(p_student_id, p_programme_id, r.level) THEN
      v_levels := v_levels || jsonb_build_object(
        'level', r.level, 'status', 'exempt', 'result', 'exempt',
        'band', NULL, 'total', NULL, 'courses', '[]'::jsonb
      );
      CONTINUE;
    END IF;

    v_lr := credentials.level_result_final(p_student_id, p_programme_id, r.level);
    IF v_lr.id IS NULL THEN
      CONTINUE;
    END IF;

    SELECT COALESCE(jsonb_agg(jsonb_build_object(
             'code', g.code, 'title', g.title, 'grade', g.grade,
             'listed_under', v_family_code) ORDER BY g.code), '[]'::jsonb)
    INTO v_courses
    FROM (
      SELECT c.code, c.title, round(avg(ge.score), 1) AS grade
      FROM assessment.gradebook_entries ge
      JOIN delivery.courses c ON c.id = ge.course_id
      WHERE ge.student_id = p_student_id
        AND ge.level_run_id = v_lr.level_run_id
      GROUP BY c.code, c.title
    ) g;

    v_levels := v_levels || jsonb_build_object(
      'level', r.level,
      'status', v_lr.result,
      'result', v_lr.result,
      'band', v_lr.band,
      'total', v_lr.total,
      'completed_on', to_char(v_lr.final_at, 'YYYY-MM-DD'),
      'courses', v_courses
    );

    v_total := v_total + COALESCE(v_lr.total, 0);
    v_count := v_count + 1;
    v_any := true;
    IF v_lr.result <> 'passed' THEN
      v_passed := false;
    END IF;
  END LOOP;

  v_average := CASE WHEN v_count > 0 THEN round(v_total / v_count, 2) ELSE NULL END;

  RETURN jsonb_build_object(
    'levels', v_levels,
    'average', v_average,
    'band', credentials.band_for(v_average),
    'passed', (v_passed AND v_any),
    'taken_count', v_count,
    'family_code', v_family_code
  );
END;
$$;

CREATE OR REPLACE FUNCTION credentials.programme_notes(p_student_id uuid)
RETURNS jsonb
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT COALESCE(jsonb_agg(n ORDER BY n->>'kind', n->>'from'), '[]'::jsonb)
  FROM (
    SELECT jsonb_build_object(
      'kind', 'leave',
      'from', to_char(l.starts_on, 'YYYY-MM-DD'),
      'to', to_char(COALESCE(l.returned_on, l.starts_on + (l.runs_requested * 91)), 'YYYY-MM-DD')
    ) AS n
    FROM admissions.leave_cases l
    WHERE l.student_id = p_student_id AND l.status IN ('approved', 'returned')
    UNION ALL
    SELECT jsonb_build_object(
      'kind', 'family_change',
      'from', to_char(fc.created_at, 'YYYY-MM-DD'),
      'to', to_char(COALESCE(fc.decided_at, fc.created_at), 'YYYY-MM-DD')
    ) AS n
    FROM admissions.family_changes fc
    WHERE fc.student_id = p_student_id AND fc.status IN ('approved', 'applied')
  ) notes;
$$;

CREATE OR REPLACE FUNCTION credentials.build_transcript(p_student_id uuid, p_programme_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_pr jsonb;
  v_exempt jsonb;
BEGIN
  v_pr := credentials.programme_result(p_student_id, p_programme_id);

  SELECT COALESCE(jsonb_agg(l->>'level'), '[]'::jsonb) INTO v_exempt
  FROM jsonb_array_elements(v_pr->'levels') l
  WHERE l->>'status' = 'exempt';

  RETURN jsonb_build_object(
    'programme', (SELECT jsonb_build_object('code', f.code, 'name', f.name)
                  FROM org.programmes p JOIN org.programme_families f ON f.id = p.family_id
                  WHERE p.id = p_programme_id),
    'levels', v_pr->'levels',
    'programme_result', v_pr->'average',
    'band', v_pr->'band',
    'passed', v_pr->'passed',
    'exempt_levels', v_exempt,
    'no_cumulative_gpa', true,
    'notes', credentials.programme_notes(p_student_id)
  );
END;
$$;

CREATE OR REPLACE FUNCTION credentials.build_certificate(p_student_id uuid, p_programme_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_pr jsonb;
  v_adv jsonb;
  v_adv_standing boolean;
BEGIN
  v_pr := credentials.programme_result(p_student_id, p_programme_id);

  SELECT l INTO v_adv
  FROM jsonb_array_elements(v_pr->'levels') l
  WHERE l->>'level' = 'advanced'
  LIMIT 1;

  IF v_adv IS NULL OR v_adv->>'status' <> 'passed' THEN
    RAISE EXCEPTION 'A certificate requires a final pass in Advanced'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_advanced_pass_required';
  END IF;
  IF NOT (v_pr->>'passed')::boolean THEN
    RAISE EXCEPTION 'A certificate requires every level taken to be passed'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_programme_pass_required';
  END IF;

  v_adv_standing := credentials.is_exempt(p_student_id, p_programme_id, 'beginner')
                 OR credentials.is_exempt(p_student_id, p_programme_id, 'intermediate');

  RETURN jsonb_build_object(
    'programme', (SELECT jsonb_build_object('code', f.code, 'name', f.name)
                  FROM org.programmes p JOIN org.programme_families f ON f.id = p.family_id
                  WHERE p.id = p_programme_id),
    'overall_result', v_pr->'average',
    'band', v_pr->'band',
    'advanced_standing', v_adv_standing,
    'completion_date', v_adv->>'completed_on',
    'levels', v_pr->'levels'
  );
END;
$$;

CREATE OR REPLACE FUNCTION credentials.build_level_statement(
  p_student_id uuid, p_programme_id uuid, p_level academic.level
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_lr assessment.level_results;
BEGIN
  v_lr := credentials.level_result_final(p_student_id, p_programme_id, p_level);
  IF v_lr.id IS NULL OR v_lr.result <> 'passed' THEN
    RAISE EXCEPTION 'A level statement requires a final pass in that level'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_level_pass_required';
  END IF;

  RETURN jsonb_build_object(
    'level', p_level,
    'level_result', v_lr.total,
    'band', v_lr.band,
    'completed_on', to_char(v_lr.final_at, 'YYYY-MM-DD'),
    'statement_not_certificate', true
  );
END;
$$;


-- ============================================================
-- DOCUMENT ISSUING
-- ============================================================
CREATE OR REPLACE FUNCTION credentials.issue_document(
  p_type credentials.document_type,
  p_subject_id uuid,
  p_payload jsonb DEFAULT '{}'::jsonb,
  p_enrolment_id uuid DEFAULT NULL,
  p_is_test boolean DEFAULT false
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_user uuid := auth.uid();
  v_template credentials.templates;
  v_programme_id uuid;
  v_level academic.level;
  v_built jsonb := '{}'::jsonb;
  v_snapshot jsonb;
  v_hash text;
  v_reference text;
  v_id uuid;
  v_signature_rule text;
  v_holder jsonb := '{}'::jsonb;
  v_enrolment admissions.enrolments;
  v_clear jsonb;
  v_failed text;
  v_cap int := credentials.setting_int('credentials.proofs.monthly_cap', 3);
  v_count int;
  v_source uuid;
  v_source_doc credentials.documents;
  v_attempt int := 0;
  v_pr jsonb;
BEGIN
  IF v_user IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = 'insufficient_privilege';
  END IF;
  IF NOT (core.has_role('Registrar') OR core.has_role('SystemAdmin')) THEN
    RAISE EXCEPTION 'Only the Registrar may issue a document'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  IF p_enrolment_id IS NOT NULL THEN
    SELECT * INTO v_enrolment FROM admissions.enrolments WHERE id = p_enrolment_id;
    IF FOUND THEN
      v_programme_id := v_enrolment.programme_id;
    END IF;
  END IF;

  IF v_programme_id IS NULL AND p_payload ? 'programme_id' THEN
    v_programme_id := (p_payload->>'programme_id')::uuid;
  END IF;

  IF v_programme_id IS NULL AND p_subject_id IS NOT NULL THEN
    SELECT programme_id INTO v_programme_id
    FROM admissions.enrolments
    WHERE student_id = p_subject_id AND status = 'active'
    ORDER BY finalised_at DESC
    LIMIT 1;
  END IF;

  SELECT * INTO v_template
  FROM credentials.templates
  WHERE type = p_type AND status = 'approved'
  ORDER BY version DESC
  LIMIT 1;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'No approved template for %', p_type
      USING ERRCODE = 'no_data_found', CONSTRAINT = 'chk_template_approved';
  END IF;

  SELECT signature_rule INTO v_signature_rule
  FROM credentials.document_marks WHERE document_type = p_type;

  CASE p_type
    WHEN 'certificate' THEN
      IF p_subject_id IS NULL OR v_programme_id IS NULL THEN
        RAISE EXCEPTION 'A certificate needs a student and a programme'
          USING ERRCODE = 'invalid_parameter_value';
      END IF;
      v_clear := credentials.run_clearance(p_subject_id, v_programme_id);
      IF NOT credentials.clearance_passed(p_subject_id, v_programme_id) THEN
        SELECT string_agg(check_code::text, ', ' ORDER BY check_code) INTO v_failed
        FROM credentials.clearances
        WHERE student_id = p_subject_id AND programme_id = v_programme_id AND NOT passed;
        RAISE EXCEPTION 'Certificate clearance failed: %', v_failed
          USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_certificate_clearance';
      END IF;
      v_built := credentials.build_certificate(p_subject_id, v_programme_id);

    WHEN 'transcript' THEN
      IF p_subject_id IS NULL OR v_programme_id IS NULL THEN
        RAISE EXCEPTION 'A transcript needs a student and a programme'
          USING ERRCODE = 'invalid_parameter_value';
      END IF;
      v_pr := credentials.programme_result(p_subject_id, v_programme_id);
      IF COALESCE((v_pr->>'taken_count')::int, 0) < 1 THEN
        RAISE EXCEPTION 'A transcript is available after the first level'
          USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_first_level_required';
      END IF;
      IF NOT credentials.fees_clear(p_subject_id, v_programme_id) THEN
        RAISE EXCEPTION 'An unpaid balance blocks an official transcript'
          USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_unpaid_balance';
      END IF;
      v_built := credentials.build_transcript(p_subject_id, v_programme_id);

    WHEN 'provisional_statement' THEN
      IF p_subject_id IS NULL OR v_programme_id IS NULL THEN
        RAISE EXCEPTION 'A provisional statement needs a student and a programme'
          USING ERRCODE = 'invalid_parameter_value';
      END IF;
      v_built := credentials.build_transcript(p_subject_id, v_programme_id)
                 || jsonb_build_object('provisional', true);

    WHEN 'level_statement' THEN
      IF p_subject_id IS NULL OR v_programme_id IS NULL OR NOT (p_payload ? 'level') THEN
        RAISE EXCEPTION 'A level statement needs a student, a programme and a level'
          USING ERRCODE = 'invalid_parameter_value';
      END IF;
      v_level := (p_payload->>'level')::academic.level;
      v_built := credentials.build_level_statement(p_subject_id, v_programme_id, v_level);

    WHEN 'proof_of_enrolment' THEN
      IF p_subject_id IS NULL THEN
        RAISE EXCEPTION 'A proof of enrolment needs a student'
          USING ERRCODE = 'invalid_parameter_value';
      END IF;
      IF NOT EXISTS (
        SELECT 1 FROM admissions.enrolments e
        WHERE e.student_id = p_subject_id AND e.status = 'active'
      ) AND NOT EXISTS (
        SELECT 1 FROM academic.student_level_progress p
        WHERE p.student_id = p_subject_id AND p.status = 'active'
      ) THEN
        RAISE EXCEPTION 'The student is not enrolled'
          USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_enrolment_required';
      END IF;
      SELECT count(*) INTO v_count FROM credentials.document_requests
      WHERE student_id = p_subject_id
        AND document_type = p_type
        AND requested_at >= date_trunc('month', now());
      IF v_count >= v_cap THEN
        RAISE EXCEPTION 'The monthly proof limit of % has been reached', v_cap
          USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_proof_monthly_cap';
      END IF;

    WHEN 'certified_true_copy' THEN
      IF p_subject_id IS NULL OR NOT (p_payload ? 'source_document_id') THEN
        RAISE EXCEPTION 'A certified true copy needs a student and a source document'
          USING ERRCODE = 'invalid_parameter_value';
      END IF;
      v_source := (p_payload->>'source_document_id')::uuid;
      SELECT * INTO v_source_doc FROM credentials.documents
      WHERE id = v_source AND holder_id = p_subject_id
        AND status = 'issued' AND type IN ('certificate', 'transcript');
      IF NOT FOUND THEN
        RAISE EXCEPTION 'The source document is not an issued certificate or transcript'
          USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_source_document';
      END IF;
      IF NOT credentials.fees_clear(p_subject_id, v_source_doc.programme_id) THEN
        RAISE EXCEPTION 'An unpaid balance blocks a certified true copy'
          USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_unpaid_balance';
      END IF;
      SELECT count(*) INTO v_count FROM credentials.document_requests
      WHERE student_id = p_subject_id
        AND document_type = p_type
        AND requested_at >= date_trunc('month', now());
      IF v_count >= v_cap THEN
        RAISE EXCEPTION 'The monthly certified copy limit of % has been reached', v_cap
          USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_proof_monthly_cap';
      END IF;

    ELSE
      NULL;
  END CASE;

  IF p_subject_id IS NOT NULL THEN
    SELECT jsonb_build_object(
      'name', p.legal_name,
      'student_number', (SELECT s.student_number FROM admissions.student_ids s WHERE s.person_id = p_subject_id)
    ) INTO v_holder
    FROM core.profiles p WHERE p.user_id = p_subject_id;
    v_holder := COALESCE(v_holder, '{}'::jsonb);
  END IF;

  v_snapshot := COALESCE(p_payload, '{}'::jsonb) || v_built || jsonb_build_object(
    'document_type', p_type,
    'holder', v_holder,
    'programme_id', v_programme_id,
    'asset_versions', credentials.current_asset_versions(),
    'issued_on', to_char(now(), 'YYYY-MM-DD'),
    'is_test', p_is_test
  );

  PERFORM credentials.assert_no_degree(v_snapshot);
  v_hash := credentials.snapshot_hash(v_template.version, v_snapshot);

  LOOP
    v_reference := credentials.new_reference(p_type);
    BEGIN
      INSERT INTO credentials.documents
        (reference_no, type, holder_id, enrolment_id, programme_id, level, template_id,
         data_snapshot, sha256, is_test, status)
      VALUES
        (v_reference, p_type, p_subject_id, p_enrolment_id, v_programme_id, v_level,
         v_template.id, v_snapshot, v_hash, p_is_test,
         CASE WHEN v_signature_rule = 'none' THEN 'issued'::credentials.document_status
              ELSE 'draft'::credentials.document_status END)
      RETURNING id INTO v_id;
      EXIT;
    EXCEPTION WHEN unique_violation THEN
      v_attempt := v_attempt + 1;
      IF v_attempt >= 5 THEN
        RAISE;
      END IF;
    END;
  END LOOP;

  IF v_signature_rule = 'none' THEN
    UPDATE credentials.documents
    SET issued_by = v_user, issued_at = now(), updated_at = now()
    WHERE id = v_id;
  END IF;

  IF p_type IN ('proof_of_enrolment', 'certified_true_copy') THEN
    INSERT INTO credentials.document_requests (student_id, document_type, document_id)
    VALUES (p_subject_id, p_type, v_id);
  END IF;

  INSERT INTO platform.outbox (event_type, payload)
  VALUES ('credentials.document.queued', jsonb_build_object(
    'document_id', v_id, 'reference', v_reference, 'type', p_type,
    'holder_id', p_subject_id, 'is_test', p_is_test
  ));

  PERFORM core.audit('DOCUMENT_ISSUED', 'credentials.documents', v_id, NULL,
    jsonb_build_object('reference', v_reference, 'type', p_type, 'is_test', p_is_test));

  RETURN v_id;
END;
$$;

-- ============================================================
-- PKI SIGNING (PAdES)
-- ============================================================
CREATE OR REPLACE FUNCTION credentials.required_signers(p_type credentials.document_type)
RETURNS text[]
LANGUAGE sql
STABLE
SET search_path = ''
AS $$
  SELECT CASE m.signature_rule
    WHEN 'dual' THEN ARRAY['Registrar', 'AcademicDirector']
    WHEN 'single' THEN ARRAY['Registrar']
    ELSE ARRAY[]::text[]
  END
  FROM credentials.document_marks m
  WHERE m.document_type = p_type;
$$;

CREATE OR REPLACE FUNCTION credentials.start_signing_authorisation(
  p_batch_ref text,
  p_max_documents int DEFAULT 50
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_user uuid := auth.uid();
  v_sig credentials.signatories;
  v_minutes int := credentials.setting_int('credentials.signing.authorisation_minutes', 15);
  v_id uuid;
BEGIN
  IF v_user IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = 'insufficient_privilege';
  END IF;
  IF core.current_aal() <> 'aal2' OR NOT credentials.has_webauthn_factor() THEN
    RAISE EXCEPTION 'A fresh phishing-resistant factor is required'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  SELECT * INTO v_sig FROM credentials.signatories
  WHERE user_id = v_user AND status = 'active'
    AND valid_from <= now() AND valid_to >= now()
  LIMIT 1;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'The signer has no available document-signing certificate'
      USING ERRCODE = 'insufficient_privilege', CONSTRAINT = 'chk_signer_certificate';
  END IF;

  INSERT INTO credentials.signing_authorisations
    (signatory_id, signatory_user_id, batch_ref, max_documents, expires_at, webauthn_verified_at)
  VALUES
    (v_sig.id, v_user, p_batch_ref, p_max_documents,
     now() + make_interval(mins => v_minutes), now())
  RETURNING id INTO v_id;

  PERFORM core.audit('SIGNING_AUTHORISATION_STARTED', 'credentials.signing_authorisations', v_id, NULL,
    jsonb_build_object('batch_ref', p_batch_ref, 'max_documents', p_max_documents));
  RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION credentials.sign_document(
  p_document_id uuid,
  p_authorisation_id uuid,
  p_timestamp_token text DEFAULT 'tsa:local-test'
)
RETURNS credentials.document_status
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_user uuid := auth.uid();
  v_doc credentials.documents;
  v_sig credentials.signatories;
  v_auth credentials.signing_authorisations;
  v_required text[];
  v_missing int;
  v_invalid int;
  v_status credentials.document_status;
BEGIN
  IF v_user IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = 'insufficient_privilege';
  END IF;

  SELECT * INTO v_doc FROM credentials.documents WHERE id = p_document_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Document not found' USING ERRCODE = 'no_data_found';
  END IF;
  IF v_doc.status <> 'draft' THEN
    RAISE EXCEPTION 'Only a draft document can be signed (status %)', v_doc.status
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_document_draft';
  END IF;

  v_required := credentials.required_signers(v_doc.type);
  IF cardinality(v_required) = 0 THEN
    RAISE EXCEPTION 'This document type is not PKI-signed'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_document_signable';
  END IF;

  SELECT * INTO v_sig FROM credentials.signatories
  WHERE user_id = v_user AND status = 'active'
    AND valid_from <= now() AND valid_to >= now()
    AND role::text = ANY (v_required)
  LIMIT 1;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'The signer has no available document-signing certificate'
      USING ERRCODE = 'insufficient_privilege', CONSTRAINT = 'chk_signer_certificate';
  END IF;

  SELECT * INTO v_auth FROM credentials.signing_authorisations
  WHERE id = p_authorisation_id AND signatory_id = v_sig.id AND revoked_at IS NULL;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'A fresh signing authorisation is required'
      USING ERRCODE = 'insufficient_privilege', CONSTRAINT = 'chk_signing_authorisation';
  END IF;
  IF v_auth.expires_at < now() THEN
    RAISE EXCEPTION 'The signing authorisation has expired'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_authorisation_expired';
  END IF;
  IF v_auth.webauthn_verified_at < now() - make_interval(mins => credentials.setting_int('credentials.signing.authorisation_minutes', 15)) THEN
    RAISE EXCEPTION 'The signing authorisation is stale'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_authorisation_stale';
  END IF;
  IF v_auth.used_documents >= v_auth.max_documents THEN
    RAISE EXCEPTION 'The signing authorisation batch is full'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_authorisation_batch_full';
  END IF;
  IF core.current_aal() <> 'aal2' OR NOT credentials.has_webauthn_factor() THEN
    RAISE EXCEPTION 'A fresh phishing-resistant factor is required'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  IF v_doc.batch_ref IS NULL THEN
    UPDATE credentials.documents SET batch_ref = v_auth.batch_ref WHERE id = p_document_id;
  ELSIF v_doc.batch_ref <> v_auth.batch_ref THEN
    RAISE EXCEPTION 'The document belongs to a different signing batch'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_signing_batch';
  END IF;

  BEGIN
    INSERT INTO credentials.document_signatures
      (document_id, signatory_id, signed_by, method, timestamp_token, signature_order)
    VALUES
      (p_document_id, v_sig.id, v_user, 'pades', p_timestamp_token,
       array_position(v_required, v_sig.role::text));
  EXCEPTION WHEN unique_violation THEN
    RAISE EXCEPTION 'This signatory has already signed the document'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_one_signature_per_signer';
  END;

  UPDATE credentials.signing_authorisations
  SET used_documents = used_documents + 1
  WHERE id = p_authorisation_id;

  SELECT count(*) INTO v_missing
  FROM unnest(v_required) req
  WHERE NOT EXISTS (
    SELECT 1 FROM credentials.document_signatures ds
    JOIN credentials.signatories s ON s.id = ds.signatory_id
    WHERE ds.document_id = p_document_id AND s.role::text = req
  );

  SELECT count(*) INTO v_invalid
  FROM credentials.document_signatures ds
  JOIN credentials.signatories s ON s.id = ds.signatory_id
  WHERE ds.document_id = p_document_id
    AND (s.status <> 'active' OR s.valid_from > now() OR s.valid_to < now());

  IF v_missing = 0 AND v_invalid = 0 THEN
    UPDATE credentials.documents
    SET status = 'issued', issued_by = v_user, issued_at = now(), updated_at = now()
    WHERE id = p_document_id
    RETURNING status INTO v_status;

    INSERT INTO platform.outbox (event_type, payload)
    VALUES ('credentials.document.issued', jsonb_build_object(
      'document_id', p_document_id, 'reference', v_doc.reference_no, 'type', v_doc.type,
      'holder_id', v_doc.holder_id,
      'holder_name', (SELECT legal_name FROM core.profiles WHERE user_id = v_doc.holder_id),
      'verify_url', 'https://verify.innovasciopenacademy.com.ng/' || v_doc.reference_no
    ));
  ELSE
    v_status := 'draft';
  END IF;

  PERFORM core.audit('DOCUMENT_SIGNED', 'credentials.documents', p_document_id, NULL,
    jsonb_build_object('signatory_role', v_sig.role, 'status', v_status,
                       'timestamp_token', p_timestamp_token));

  RETURN v_status;
END;
$$;

CREATE OR REPLACE FUNCTION credentials.reissue_document(p_document_id uuid, p_reason text)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_user uuid := auth.uid();
  v_old credentials.documents;
  v_new uuid;
  v_reference text;
  v_attempt int := 0;
BEGIN
  IF v_user IS NULL OR NOT (core.has_role('Registrar') OR core.has_role('SystemAdmin')) THEN
    RAISE EXCEPTION 'Only the Registrar may reissue a document'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  SELECT * INTO v_old FROM credentials.documents WHERE id = p_document_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Document not found' USING ERRCODE = 'no_data_found';
  END IF;
  IF v_old.status = 'revoked' THEN
    RAISE EXCEPTION 'A revoked document cannot be reissued'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_revoked_reissue';
  END IF;

  UPDATE credentials.documents
  SET status = 'superseded', updated_at = now()
  WHERE id = p_document_id;

  LOOP
    v_reference := credentials.new_reference(v_old.type);
    BEGIN
      INSERT INTO credentials.documents
        (reference_no, type, holder_id, enrolment_id, programme_id, level, template_id,
         data_snapshot, sha256, is_test, supersedes_id, status)
      VALUES
        (v_reference, v_old.type, v_old.holder_id, v_old.enrolment_id, v_old.programme_id,
         v_old.level, v_old.template_id, v_old.data_snapshot, v_old.sha256, v_old.is_test,
         v_old.id, 'draft')
      RETURNING id INTO v_new;
      EXIT;
    EXCEPTION WHEN unique_violation THEN
      v_attempt := v_attempt + 1;
      IF v_attempt >= 5 THEN RAISE; END IF;
    END;
  END LOOP;

  PERFORM core.audit('DOCUMENT_REISSUED', 'credentials.documents', v_new, NULL,
    jsonb_build_object('supersedes', p_document_id, 'reason', p_reason, 'reference', v_reference));
  RETURN v_new;
END;
$$;

CREATE OR REPLACE FUNCTION credentials.revoke_document(p_document_id uuid, p_reason text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_doc credentials.documents;
BEGIN
  IF auth.uid() IS NULL OR NOT core.has_role('AcademicDirector') THEN
    RAISE EXCEPTION 'Only the Academic Director may revoke a document'
      USING ERRCODE = 'insufficient_privilege';
  END IF;
  IF p_reason IS NULL OR length(trim(p_reason)) = 0 THEN
    RAISE EXCEPTION 'A revocation reason is required'
      USING ERRCODE = 'invalid_parameter_value';
  END IF;

  UPDATE credentials.documents
  SET status = 'revoked', revoked_reason = p_reason, updated_at = now()
  WHERE id = p_document_id
  RETURNING * INTO v_doc;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Document not found' USING ERRCODE = 'no_data_found';
  END IF;

  UPDATE credentials.badges
  SET status = 'revoked', revoked_at = now(), revoked_reason = p_reason,
      assertion_json = jsonb_set(assertion_json, '{credentialStatus,status}', '"revoked"'::jsonb)
  WHERE document_id = p_document_id;

  PERFORM core.audit('DOCUMENT_REVOKED', 'credentials.documents', p_document_id, NULL,
    jsonb_build_object('reason', p_reason, 'reference', v_doc.reference_no));

  INSERT INTO platform.outbox (event_type, payload)
  VALUES ('credentials.document.revoked', jsonb_build_object(
    'document_id', p_document_id, 'reference', v_doc.reference_no, 'reason', p_reason));
END;
$$;

-- ============================================================
-- OPEN BADGES 3.0 (CF11)
-- ============================================================
CREATE OR REPLACE FUNCTION credentials.badge_valid(p_assertion jsonb)
RETURNS boolean
LANGUAGE plpgsql
IMMUTABLE
SET search_path = ''
AS $$
DECLARE
  v_context text;
  v_types text[];
  v_achievement jsonb;
BEGIN
  IF p_assertion IS NULL THEN
    RETURN false;
  END IF;

  v_context := p_assertion->>'@context';
  IF v_context IS NULL AND jsonb_typeof(p_assertion->'@context') = 'array' THEN
    SELECT string_agg(value #>> '{}', ' ') INTO v_context
    FROM jsonb_array_elements(p_assertion->'@context');
  END IF;
  IF v_context IS NULL
     OR (v_context NOT LIKE '%w3.org/ns/credentials/v2%'
         AND v_context NOT LIKE '%openbadges.org%'
         AND v_context NOT LIKE '%imsglobal.org%') THEN
    RETURN false;
  END IF;

  IF jsonb_typeof(p_assertion->'type') = 'array' THEN
    SELECT array_agg(value #>> '{}') INTO v_types FROM jsonb_array_elements(p_assertion->'type');
  ELSE
    v_types := ARRAY[p_assertion->>'type'];
  END IF;
  IF NOT ('VerifiableCredential' = ANY (v_types)) THEN
    RETURN false;
  END IF;
  IF NOT ('OpenBadgeCredential' = ANY (v_types) OR 'AchievementCredential' = ANY (v_types)) THEN
    RETURN false;
  END IF;

  IF p_assertion->'issuer'->>'id' IS NULL THEN
    RETURN false;
  END IF;

  v_achievement := p_assertion->'credentialSubject'->'achievement';
  IF v_achievement IS NULL THEN
    v_achievement := p_assertion->'achievement';
  END IF;
  IF v_achievement IS NULL OR v_achievement->>'id' IS NULL THEN
    RETURN false;
  END IF;

  IF p_assertion->'credentialSubject'->>'id' IS NULL THEN
    RETURN false;
  END IF;
  IF p_assertion->'evidence' IS NULL THEN
    RETURN false;
  END IF;
  IF p_assertion->'credentialStatus'->>'type' IS NULL THEN
    RETURN false;
  END IF;
  IF p_assertion->'credentialStatus'->>'status' IS DISTINCT FROM 'active' THEN
    RETURN false;
  END IF;

  RETURN true;
END;
$$;

CREATE OR REPLACE FUNCTION credentials.issue_badge(p_document_id uuid)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_doc credentials.documents;
  v_id uuid;
  v_assertion jsonb;
  v_verify_base text := COALESCE(
    (SELECT platform.settings_get('credentials.verify.base_url') #>> '{}'),
    'https://verify.innovasciopenacademy.com.ng');
  v_key_ref text := COALESCE(
    (SELECT platform.settings_get('credentials.badge.key_ref') #>> '{}'),
    'vault:badge-ed25519');
  v_achievement_name text;
BEGIN
  IF auth.uid() IS NULL
     OR NOT (core.has_role('Registrar') OR core.has_role('AcademicDirector')
             OR core.has_role('SystemAdmin')) THEN
    RAISE EXCEPTION 'Only the Registrar may issue a badge'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  SELECT * INTO v_doc FROM credentials.documents WHERE id = p_document_id;
  IF NOT FOUND OR v_doc.status <> 'issued' THEN
    RAISE EXCEPTION 'A badge needs an issued document'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_badge_document_issued';
  END IF;
  IF v_doc.type NOT IN ('certificate', 'level_statement') THEN
    RAISE EXCEPTION 'Only a certificate or level statement carries a badge'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_badge_document_type';
  END IF;
  IF EXISTS (SELECT 1 FROM credentials.badges WHERE document_id = p_document_id) THEN
    RAISE EXCEPTION 'A badge already exists for this document'
      USING ERRCODE = 'unique_violation';
  END IF;

  v_achievement_name := CASE v_doc.type
    WHEN 'certificate' THEN 'InnovaSci Open Academy Programme Certificate'
    ELSE 'InnovaSci Open Academy Level Completion Statement'
  END;

  v_assertion := jsonb_build_object(
    '@context', jsonb_build_array(
      'https://www.w3.org/ns/credentials/v2',
      'https://purl.imsglobal.org/spec/ob/v3p0/context-3.0.3.json'
    ),
    'id', v_verify_base || '/badges/' || v_doc.reference_no || '.json',
    'type', jsonb_build_array('VerifiableCredential', 'OpenBadgeCredential'),
    'issuer', jsonb_build_object(
      'id', 'https://innovasciopenacademy.com.ng',
      'type', 'Profile',
      'name', 'InnovaSci Open Academy'
    ),
    'issuanceDate', to_char(COALESCE(v_doc.issued_at, now()), 'YYYY-MM-DD"T"HH24:MI:SSOF'),
    'name', v_achievement_name,
    'credentialSubject', jsonb_build_object(
      'id', 'urn:uuid:' || COALESCE(v_doc.holder_id::text, v_doc.reference_no),
      'type', jsonb_build_array('AchievementSubject'),
      'achievement', jsonb_build_object(
        'id', 'https://innovasciopenacademy.com.ng/achievements/' || v_doc.type::text,
        'type', jsonb_build_array('Achievement'),
        'name', v_achievement_name,
        'description', 'Professional programme credential issued by InnovaSci Open Academy. Not a degree.'
      )
    ),
    'evidence', jsonb_build_array(jsonb_build_object(
      'id', v_verify_base || '/' || v_doc.reference_no,
      'type', jsonb_build_array('Evidence')
    )),
    'credentialStatus', jsonb_build_object(
      'id', v_verify_base || '/status/' || v_doc.reference_no,
      'type', 'StatusList2021Entry',
      'status', 'active'
    ),
    'proof', jsonb_build_object(
      'type', 'Ed25519Signature2020',
      'verificationMethod', v_key_ref,
      'proofPurpose', 'assertionMethod'
    )
  );

  INSERT INTO credentials.badges (document_id, assertion_json)
  VALUES (p_document_id, v_assertion)
  RETURNING id INTO v_id;

  PERFORM core.audit('BADGE_ISSUED', 'credentials.badges', v_id, NULL,
    jsonb_build_object('document_id', p_document_id, 'reference', v_doc.reference_no));
  RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION credentials.revoke_badge(p_document_id uuid, p_reason text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF auth.uid() IS NULL
     OR NOT (core.has_role('Registrar') OR core.has_role('AcademicDirector')) THEN
    RAISE EXCEPTION 'Only the Registrar may revoke a badge'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  UPDATE credentials.badges
  SET status = 'revoked', revoked_at = now(), revoked_reason = p_reason,
      assertion_json = jsonb_set(assertion_json, '{credentialStatus,status}', '"revoked"'::jsonb)
  WHERE document_id = p_document_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Badge not found' USING ERRCODE = 'no_data_found';
  END IF;

  PERFORM core.audit('BADGE_REVOKED', 'credentials.badges', NULL, NULL,
    jsonb_build_object('document_id', p_document_id, 'reason', p_reason));
END;
$$;

-- ============================================================
-- PUBLIC VERIFICATION (read-only, rate-limited, no name search)
-- ============================================================
CREATE OR REPLACE FUNCTION credentials.verification_lookup(
  p_reference text,
  p_country char(2) DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_doc credentials.documents;
  v_share credentials.share_consents;
  v_limit int := credentials.setting_int('credentials.verification.per_minute', 60);
  v_result credentials.verification_result;
  v_out jsonb;
BEGIN
  IF p_reference IS NULL OR length(trim(p_reference)) = 0 THEN
    RETURN jsonb_build_object('result', 'not_found');
  END IF;

  IF (SELECT count(*) FROM credentials.verification_log WHERE at > now() - interval '1 minute') >= v_limit THEN
    RAISE EXCEPTION 'Verification lookups are rate-limited; try again shortly'
      USING ERRCODE = 'too_many_connections', CONSTRAINT = 'chk_verification_rate_limit';
  END IF;

  SELECT * INTO v_doc FROM credentials.documents WHERE reference_no = p_reference;
  IF NOT FOUND THEN
    INSERT INTO credentials.verification_log (reference_no, country, result)
    VALUES (p_reference, p_country, 'not_found');
    RETURN jsonb_build_object('result', 'not_found');
  END IF;

  v_result := CASE v_doc.status
    WHEN 'issued' THEN 'valid'::credentials.verification_result
    WHEN 'superseded' THEN 'superseded'::credentials.verification_result
    WHEN 'revoked' THEN 'revoked'::credentials.verification_result
    ELSE 'not_found'::credentials.verification_result
  END;

  INSERT INTO credentials.verification_log (reference_no, country, result)
  VALUES (p_reference, p_country, v_result);

  v_out := jsonb_build_object(
    'result', v_result,
    'type', v_doc.type,
    'reference', v_doc.reference_no,
    'issued_at', v_doc.issued_at,
    'status', v_doc.status,
    'status_stamp', credentials.status_stamp(v_doc.status, v_doc.is_test)
  );

  IF v_doc.type IN ('certificate', 'transcript', 'level_statement') THEN
    SELECT * INTO v_share FROM credentials.share_consents
    WHERE document_id = v_doc.id AND withdrawn_at IS NULL;
    IF FOUND THEN
      v_out := v_out || jsonb_build_object(
        'programme', COALESCE(v_doc.data_snapshot->'programme'->>'name',
                              v_doc.data_snapshot->>'programme'),
        'completion_date', v_doc.data_snapshot->>'completion_date'
      );
      IF v_share.show_name THEN
        v_out := v_out || jsonb_build_object(
          'holder_name', v_doc.data_snapshot->'holder'->>'name');
      END IF;
      IF v_share.show_grades THEN
        v_out := v_out || jsonb_build_object(
          'overall_result', v_doc.data_snapshot->>'overall_result',
          'band', v_doc.data_snapshot->>'band');
      END IF;
    END IF;
  END IF;

  RETURN v_out;
END;
$$;

CREATE OR REPLACE FUNCTION api.verify_document(p_reference text, p_country char(2) DEFAULT NULL)
RETURNS jsonb
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT credentials.verification_lookup(p_reference, p_country);
$$;

CREATE OR REPLACE FUNCTION api.badge_json(p_reference text)
RETURNS jsonb
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT b.assertion_json
  FROM credentials.badges b
  JOIN credentials.documents d ON d.id = b.document_id
  WHERE d.reference_no = p_reference;
$$;

GRANT EXECUTE ON FUNCTION api.verify_document(text, char) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION api.badge_json(text) TO anon, authenticated;

-- ============================================================
-- DIGITAL STUDENT ID CARD
-- ============================================================
CREATE OR REPLACE FUNCTION credentials.issue_id_card(p_holder_id uuid, p_enrolment_id uuid DEFAULT NULL)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_id uuid;
  v_ref text := COALESCE(
    (SELECT platform.settings_get('credentials.id_card.token_ref') #>> '{}'),
    'vault:id-card-token');
BEGIN
  IF auth.uid() IS NULL
     OR NOT (core.has_role('Registrar') OR core.has_role('SystemAdmin')) THEN
    RAISE EXCEPTION 'Only the Registrar may issue a student ID card'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  INSERT INTO credentials.id_cards (holder_id, enrolment_id, status, token_secret_ref)
  VALUES (p_holder_id, p_enrolment_id, 'active', v_ref)
  ON CONFLICT (holder_id, enrolment_id) DO UPDATE
    SET status = 'active', issued_at = now(), token_secret_ref = EXCLUDED.token_secret_ref
  RETURNING id INTO v_id;

  PERFORM core.audit('ID_CARD_ISSUED', 'credentials.id_cards', v_id, NULL,
    jsonb_build_object('holder_id', p_holder_id, 'enrolment_id', p_enrolment_id));
  RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION credentials.new_id_card_token(p_id_card_id uuid)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_token text;
  v_ttl int := credentials.setting_int('credentials.id_card.token_ttl_s', 300);
BEGIN
  IF auth.uid() IS NULL
     OR NOT (core.has_role('Registrar') OR core.has_role('SystemAdmin')
             OR core.has_role('Support')) THEN
    RAISE EXCEPTION 'Not authorised to issue an ID card token'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  v_token := encode(extensions.gen_random_bytes(24), 'hex');
  INSERT INTO credentials.id_card_tokens (id_card_id, token_hash, expires_at)
  VALUES (p_id_card_id, encode(extensions.digest(v_token, 'sha256'), 'hex'),
          now() + make_interval(secs => v_ttl));
  RETURN v_token;
END;
$$;

CREATE OR REPLACE FUNCTION api.id_card_lookup(p_token text)
RETURNS jsonb
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT jsonb_build_object(
    'holder_name', p.legal_name,
    'programme', f.name,
    'status', ic.status,
    'photo_allowed', platform.has_consent(ic.holder_id, 'id_card_photo'),
    'photo_path', NULL
  )
  FROM credentials.id_card_tokens t
  JOIN credentials.id_cards ic ON ic.id = t.id_card_id
  JOIN core.profiles p ON p.user_id = ic.holder_id
  LEFT JOIN admissions.enrolments e ON e.id = ic.enrolment_id
  LEFT JOIN org.programme_families f ON f.id = e.family_id
  WHERE t.token_hash = encode(extensions.digest(p_token, 'sha256'), 'hex')
    AND t.expires_at > now()
  LIMIT 1;
$$;

GRANT EXECUTE ON FUNCTION api.id_card_lookup(text) TO anon, authenticated;

-- ============================================================
-- STUDENT WORK AND PORTFOLIO (CF6)
-- ============================================================
CREATE OR REPLACE FUNCTION credentials.set_portfolio_visibility(
  p_item_id uuid,
  p_visibility credentials.portfolio_visibility,
  p_consent_id uuid DEFAULT NULL
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_user uuid := auth.uid();
  v_item credentials.portfolio_items;
BEGIN
  IF v_user IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = 'insufficient_privilege';
  END IF;

  SELECT * INTO v_item FROM credentials.portfolio_items WHERE id = p_item_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Portfolio item not found' USING ERRCODE = 'no_data_found';
  END IF;
  IF v_item.student_id <> v_user THEN
    RAISE EXCEPTION 'A student controls only their own portfolio'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  IF p_visibility <> 'private' THEN
    IF p_consent_id IS NULL OR NOT EXISTS (
      SELECT 1 FROM platform.consents c
      WHERE c.id = p_consent_id
        AND c.user_id = v_user
        AND c.purpose_code = 'portfolio_sharing'
        AND c.withdrawn_at IS NULL
    ) THEN
      RAISE EXCEPTION 'A recorded consent is required for each shared item'
        USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_portfolio_consent';
    END IF;
  END IF;

  UPDATE credentials.portfolio_items
  SET visibility = p_visibility,
      consent_id = CASE WHEN p_visibility = 'private' THEN NULL ELSE p_consent_id END,
      withdrawn_at = NULL,
      public_hidden_at = NULL,
      updated_at = now()
  WHERE id = p_item_id;
END;
$$;

CREATE OR REPLACE FUNCTION credentials.withdraw_portfolio_item(p_item_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_user uuid := auth.uid();
  v_item credentials.portfolio_items;
BEGIN
  IF v_user IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = 'insufficient_privilege';
  END IF;
  SELECT * INTO v_item FROM credentials.portfolio_items WHERE id = p_item_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Portfolio item not found' USING ERRCODE = 'no_data_found';
  END IF;
  IF v_item.student_id <> v_user
     AND NOT (core.has_role('DataProtectionOfficer') OR core.has_role('SystemAdmin')) THEN
    RAISE EXCEPTION 'Not authorised to withdraw this item'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  UPDATE credentials.portfolio_items
  SET visibility = 'private', withdrawn_at = COALESCE(withdrawn_at, now()), updated_at = now()
  WHERE id = p_item_id;

  PERFORM core.audit('PORTFOLIO_WITHDRAWN', 'credentials.portfolio_items', p_item_id, NULL, NULL);
END;
$$;

CREATE OR REPLACE FUNCTION credentials.portfolio_withdrawal_sweep()
RETURNS int
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_count int;
BEGIN
  UPDATE credentials.portfolio_items
  SET public_hidden_at = now(), updated_at = now()
  WHERE withdrawn_at IS NOT NULL AND public_hidden_at IS NULL;
  GET DIAGNOSTICS v_count = ROW_COUNT;

  UPDATE credentials.portfolio_items
  SET visibility = 'private', withdrawn_at = COALESCE(withdrawn_at, now()), updated_at = now()
  WHERE visibility <> 'private'
    AND consent_id IS NOT NULL
    AND NOT EXISTS (
      SELECT 1 FROM platform.consents c
      WHERE c.id = consent_id AND c.withdrawn_at IS NULL
    );
  RETURN v_count;
END;
$$;

CREATE OR REPLACE FUNCTION credentials.request_portfolio_export(p_student_id uuid DEFAULT NULL)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_student uuid := COALESCE(p_student_id, auth.uid());
  v_programme uuid;
  v_adv assessment.level_results;
  v_id uuid;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = 'insufficient_privilege';
  END IF;
  IF v_student <> auth.uid()
     AND NOT (core.has_role('CareerServicesOfficer') OR core.has_role('SystemAdmin')) THEN
    RAISE EXCEPTION 'Not authorised to export this portfolio'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  SELECT programme_id INTO v_programme
  FROM admissions.enrolments
  WHERE student_id = v_student AND status IN ('active', 'completed')
  ORDER BY finalised_at DESC LIMIT 1;

  IF v_programme IS NULL THEN
    RAISE EXCEPTION 'No programme enrolment found' USING ERRCODE = 'no_data_found';
  END IF;

  v_adv := credentials.level_result_final(v_student, v_programme, 'advanced');
  IF v_adv.id IS NULL OR v_adv.result <> 'passed' THEN
    RAISE EXCEPTION 'The whole portfolio is downloadable after Advanced'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_advanced_required';
  END IF;

  INSERT INTO credentials.portfolio_exports (student_id, status)
  VALUES (v_student, 'queued')
  RETURNING id INTO v_id;

  INSERT INTO platform.outbox (event_type, payload)
  VALUES ('credentials.portfolio.export', jsonb_build_object(
    'export_id', v_id, 'student_id', v_student));

  PERFORM core.audit('PORTFOLIO_EXPORT_REQUESTED', 'credentials.portfolio_exports', v_id, NULL,
    jsonb_build_object('student_id', v_student));
  RETURN v_id;
END;
$$;

-- ============================================================
-- ERASURE: MINIMAL VERIFICATION RECORD SURVIVES (D84)
-- ============================================================
CREATE OR REPLACE FUNCTION credentials.erase_person_data(
  p_person_id uuid,
  p_keep_name boolean DEFAULT false
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_deleted_items int := 0;
  v_docs int := 0;
  v_record uuid;
BEGIN
  IF auth.uid() IS NULL
     OR NOT (core.has_role('DataProtectionOfficer') OR core.has_role('SystemAdmin')) THEN
    RAISE EXCEPTION 'Only the DPO may erase personal data'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  -- approved: a recorded erasure request under D60 removes the holder's portfolio items
  DELETE FROM credentials.portfolio_items WHERE student_id = p_person_id;
  GET DIAGNOSTICS v_deleted_items = ROW_COUNT;

  UPDATE credentials.documents
  SET data_snapshot = jsonb_build_object(
        'reference_no', reference_no,
        'type', type,
        'status', status,
        'issued_at', issued_at,
        'programme_id', programme_id,
        'sha256', sha256,
        'erased', true
      ),
      storage_path = NULL,
      holder_id = CASE WHEN p_keep_name THEN holder_id ELSE NULL END,
      erased_at = now(),
      updated_at = now()
  WHERE holder_id = p_person_id OR (p_keep_name AND holder_id = p_person_id);
  GET DIAGNOSTICS v_docs = ROW_COUNT;

  INSERT INTO credentials.erasure_records
    (person_id, completed_at, kept_documents, deleted_portfolio_items, details)
  VALUES
    (p_person_id, now(), v_docs, v_deleted_items,
     jsonb_build_object('keep_name', p_keep_name))
  RETURNING id INTO v_record;

  PERFORM core.audit('PERSONAL_DATA_ERASED', 'credentials.erasure_records', v_record, NULL,
    jsonb_build_object('person_id', p_person_id, 'documents', v_docs,
                       'portfolio_items', v_deleted_items, 'keep_name', p_keep_name));

  RETURN jsonb_build_object(
    'documents_kept', v_docs,
    'portfolio_items_deleted', v_deleted_items,
    'record_id', v_record
  );
END;
$$;

-- ============================================================
-- UPDATED_AT TRIGGER
-- ============================================================
CREATE OR REPLACE FUNCTION credentials.touch_updated_at()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  NEW.updated_at := now();
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_documents_updated ON credentials.documents;
CREATE TRIGGER trg_documents_updated BEFORE UPDATE ON credentials.documents
FOR EACH ROW EXECUTE FUNCTION credentials.touch_updated_at();

DROP TRIGGER IF EXISTS trg_templates_updated ON credentials.templates;
CREATE TRIGGER trg_templates_updated BEFORE UPDATE ON credentials.templates
FOR EACH ROW EXECUTE FUNCTION credentials.touch_updated_at();

DROP TRIGGER IF EXISTS trg_portfolio_items_updated ON credentials.portfolio_items;
CREATE TRIGGER trg_portfolio_items_updated BEFORE UPDATE ON credentials.portfolio_items
FOR EACH ROW EXECUTE FUNCTION credentials.touch_updated_at();

-- ============================================================
-- ROW LEVEL SECURITY
-- ============================================================
ALTER TABLE credentials.stamp_codes ENABLE ROW LEVEL SECURITY;
ALTER TABLE credentials.document_marks ENABLE ROW LEVEL SECURITY;
ALTER TABLE credentials.templates ENABLE ROW LEVEL SECURITY;
ALTER TABLE credentials.vault_assets ENABLE ROW LEVEL SECURITY;
ALTER TABLE credentials.signatories ENABLE ROW LEVEL SECURITY;
ALTER TABLE credentials.documents ENABLE ROW LEVEL SECURITY;
ALTER TABLE credentials.document_signatures ENABLE ROW LEVEL SECURITY;
ALTER TABLE credentials.signing_authorisations ENABLE ROW LEVEL SECURITY;
ALTER TABLE credentials.verification_log ENABLE ROW LEVEL SECURITY;
ALTER TABLE credentials.share_consents ENABLE ROW LEVEL SECURITY;
ALTER TABLE credentials.badges ENABLE ROW LEVEL SECURITY;
ALTER TABLE credentials.id_cards ENABLE ROW LEVEL SECURITY;
ALTER TABLE credentials.id_card_tokens ENABLE ROW LEVEL SECURITY;
ALTER TABLE credentials.clearances ENABLE ROW LEVEL SECURITY;
ALTER TABLE credentials.fee_clearances ENABLE ROW LEVEL SECURITY;
ALTER TABLE credentials.document_requests ENABLE ROW LEVEL SECURITY;
ALTER TABLE credentials.portfolio_items ENABLE ROW LEVEL SECURITY;
ALTER TABLE credentials.portfolio_exports ENABLE ROW LEVEL SECURITY;
ALTER TABLE credentials.erasure_records ENABLE ROW LEVEL SECURITY;

-- Stamp and mark data is readable by staff; only the Super Admin changes it.
DROP POLICY IF EXISTS stamp_codes_staff_read ON credentials.stamp_codes;
CREATE POLICY stamp_codes_staff_read ON credentials.stamp_codes
  FOR SELECT TO authenticated
  USING (core.current_is_staff());

DROP POLICY IF EXISTS stamp_codes_superadmin_write ON credentials.stamp_codes;
CREATE POLICY stamp_codes_superadmin_write ON credentials.stamp_codes
  FOR ALL TO authenticated
  USING (core.has_role('SuperAdmin'))
  WITH CHECK (core.has_role('SuperAdmin'));

DROP POLICY IF EXISTS document_marks_staff_read ON credentials.document_marks;
CREATE POLICY document_marks_staff_read ON credentials.document_marks
  FOR SELECT TO authenticated
  USING (core.current_is_staff());

DROP POLICY IF EXISTS document_marks_superadmin_write ON credentials.document_marks;
CREATE POLICY document_marks_superadmin_write ON credentials.document_marks
  FOR ALL TO authenticated
  USING (core.has_role('SuperAdmin'))
  WITH CHECK (core.has_role('SuperAdmin'));

DROP POLICY IF EXISTS templates_staff_read ON credentials.templates;
CREATE POLICY templates_staff_read ON credentials.templates
  FOR SELECT TO authenticated
  USING (core.has_role('Registrar') OR core.has_role('AcademicDirector')
         OR core.has_role('CurriculumQualityLead') OR core.has_role('SuperAdmin')
         OR core.has_role('SystemAdmin'));

DROP POLICY IF EXISTS templates_registrar_write ON credentials.templates;
CREATE POLICY templates_registrar_write ON credentials.templates
  FOR ALL TO authenticated
  USING (core.has_role('Registrar') OR core.has_role('AcademicDirector'))
  WITH CHECK (core.has_role('Registrar') OR core.has_role('AcademicDirector'));

-- The Asset Vault has no read policy for browser roles: rendering and signing
-- functions read it with the service role. Writes need a fresh WebAuthn step.
DROP POLICY IF EXISTS vault_assets_superadmin_write ON credentials.vault_assets;
CREATE POLICY vault_assets_superadmin_write ON credentials.vault_assets
  FOR ALL TO authenticated
  USING (
    core.has_role('SuperAdmin')
    AND core.current_aal() = 'aal2'
    AND credentials.has_webauthn_factor()
  )
  WITH CHECK (
    core.has_role('SuperAdmin')
    AND core.current_aal() = 'aal2'
    AND credentials.has_webauthn_factor()
  );

DROP POLICY IF EXISTS signatories_staff_read ON credentials.signatories;
CREATE POLICY signatories_staff_read ON credentials.signatories
  FOR SELECT TO authenticated
  USING (core.has_role('Registrar') OR core.has_role('AcademicDirector')
         OR core.has_role('SuperAdmin') OR core.has_role('SystemAdmin'));

DROP POLICY IF EXISTS signatories_superadmin_write ON credentials.signatories;
CREATE POLICY signatories_superadmin_write ON credentials.signatories
  FOR ALL TO authenticated
  USING (core.has_role('SuperAdmin'))
  WITH CHECK (core.has_role('SuperAdmin'));

DROP POLICY IF EXISTS documents_self_read ON credentials.documents;
CREATE POLICY documents_self_read ON credentials.documents
  FOR SELECT TO authenticated
  USING (holder_id = auth.uid());

DROP POLICY IF EXISTS documents_staff_read ON credentials.documents;
CREATE POLICY documents_staff_read ON credentials.documents
  FOR SELECT TO authenticated
  USING (core.has_role('Registrar') OR core.has_role('AcademicDirector')
         OR core.has_role('Support') OR core.has_role('SystemAdmin'));

DROP POLICY IF EXISTS document_signatures_self_read ON credentials.document_signatures;
CREATE POLICY document_signatures_self_read ON credentials.document_signatures
  FOR SELECT TO authenticated
  USING (signed_by = auth.uid());

DROP POLICY IF EXISTS document_signatures_staff_read ON credentials.document_signatures;
CREATE POLICY document_signatures_staff_read ON credentials.document_signatures
  FOR SELECT TO authenticated
  USING (core.has_role('Registrar') OR core.has_role('AcademicDirector')
         OR core.has_role('SystemAdmin'));

DROP POLICY IF EXISTS signing_authorisations_self_read ON credentials.signing_authorisations;
CREATE POLICY signing_authorisations_self_read ON credentials.signing_authorisations
  FOR SELECT TO authenticated
  USING (signatory_user_id = auth.uid());

DROP POLICY IF EXISTS verification_log_admin_read ON credentials.verification_log;
CREATE POLICY verification_log_admin_read ON credentials.verification_log
  FOR SELECT TO authenticated
  USING (core.has_role('SystemAdmin') OR core.has_role('DataProtectionOfficer'));

DROP POLICY IF EXISTS share_consents_self_read ON credentials.share_consents;
CREATE POLICY share_consents_self_read ON credentials.share_consents
  FOR SELECT TO authenticated
  USING (EXISTS (
    SELECT 1 FROM credentials.documents d
    WHERE d.id = document_id AND d.holder_id = auth.uid()
  ));

DROP POLICY IF EXISTS share_consents_self_write ON credentials.share_consents;
CREATE POLICY share_consents_self_write ON credentials.share_consents
  FOR ALL TO authenticated
  USING (EXISTS (
    SELECT 1 FROM credentials.documents d
    WHERE d.id = document_id AND d.holder_id = auth.uid()
  ))
  WITH CHECK (EXISTS (
    SELECT 1 FROM credentials.documents d
    WHERE d.id = document_id AND d.holder_id = auth.uid()
  ));

DROP POLICY IF EXISTS share_consents_staff_read ON credentials.share_consents;
CREATE POLICY share_consents_staff_read ON credentials.share_consents
  FOR SELECT TO authenticated
  USING (core.has_role('Registrar') OR core.has_role('AcademicDirector'));

DROP POLICY IF EXISTS badges_self_read ON credentials.badges;
CREATE POLICY badges_self_read ON credentials.badges
  FOR SELECT TO authenticated
  USING (EXISTS (
    SELECT 1 FROM credentials.documents d
    WHERE d.id = document_id AND d.holder_id = auth.uid()
  ));

DROP POLICY IF EXISTS badges_staff_read ON credentials.badges;
CREATE POLICY badges_staff_read ON credentials.badges
  FOR SELECT TO authenticated
  USING (core.has_role('Registrar') OR core.has_role('AcademicDirector'));

DROP POLICY IF EXISTS id_cards_self_read ON credentials.id_cards;
CREATE POLICY id_cards_self_read ON credentials.id_cards
  FOR SELECT TO authenticated
  USING (holder_id = auth.uid());

DROP POLICY IF EXISTS id_cards_staff_read ON credentials.id_cards;
CREATE POLICY id_cards_staff_read ON credentials.id_cards
  FOR SELECT TO authenticated
  USING (core.has_role('Registrar') OR core.has_role('AcademicDirector')
         OR core.has_role('Support') OR core.has_role('SystemAdmin'));

DROP POLICY IF EXISTS clearances_self_read ON credentials.clearances;
CREATE POLICY clearances_self_read ON credentials.clearances
  FOR SELECT TO authenticated
  USING (student_id = auth.uid());

DROP POLICY IF EXISTS clearances_staff_read ON credentials.clearances;
CREATE POLICY clearances_staff_read ON credentials.clearances
  FOR SELECT TO authenticated
  USING (core.has_role('Registrar') OR core.has_role('AcademicDirector')
         OR core.has_role('FinanceOfficer') OR core.has_role('SystemAdmin'));

DROP POLICY IF EXISTS fee_clearances_self_read ON credentials.fee_clearances;
CREATE POLICY fee_clearances_self_read ON credentials.fee_clearances
  FOR SELECT TO authenticated
  USING (student_id = auth.uid());

DROP POLICY IF EXISTS fee_clearances_staff_read ON credentials.fee_clearances;
CREATE POLICY fee_clearances_staff_read ON credentials.fee_clearances
  FOR SELECT TO authenticated
  USING (core.has_role('FinanceOfficer') OR core.has_role('Registrar')
         OR core.has_role('AcademicDirector') OR core.has_role('SystemAdmin'));

DROP POLICY IF EXISTS document_requests_self_read ON credentials.document_requests;
CREATE POLICY document_requests_self_read ON credentials.document_requests
  FOR SELECT TO authenticated
  USING (student_id = auth.uid());

DROP POLICY IF EXISTS document_requests_staff_read ON credentials.document_requests;
CREATE POLICY document_requests_staff_read ON credentials.document_requests
  FOR SELECT TO authenticated
  USING (core.has_role('Registrar') OR core.has_role('SystemAdmin'));

DROP POLICY IF EXISTS portfolio_items_self_all ON credentials.portfolio_items;
CREATE POLICY portfolio_items_self_all ON credentials.portfolio_items
  FOR ALL TO authenticated
  USING (student_id = auth.uid())
  WITH CHECK (student_id = auth.uid());

DROP POLICY IF EXISTS portfolio_items_staff_read ON credentials.portfolio_items;
CREATE POLICY portfolio_items_staff_read ON credentials.portfolio_items
  FOR SELECT TO authenticated
  USING (core.has_role('CareerServicesOfficer') OR core.has_role('AcademicDirector')
         OR core.has_role('SystemAdmin'));

DROP POLICY IF EXISTS portfolio_exports_self_read ON credentials.portfolio_exports;
CREATE POLICY portfolio_exports_self_read ON credentials.portfolio_exports
  FOR SELECT TO authenticated
  USING (student_id = auth.uid());

DROP POLICY IF EXISTS portfolio_exports_staff_read ON credentials.portfolio_exports;
CREATE POLICY portfolio_exports_staff_read ON credentials.portfolio_exports
  FOR SELECT TO authenticated
  USING (core.has_role('CareerServicesOfficer') OR core.has_role('SystemAdmin'));

DROP POLICY IF EXISTS erasure_records_dpo_read ON credentials.erasure_records;
CREATE POLICY erasure_records_dpo_read ON credentials.erasure_records
  FOR SELECT TO authenticated
  USING (core.has_role('DataProtectionOfficer') OR core.has_role('SystemAdmin'));

-- ============================================================
-- GRANTS
-- ============================================================
GRANT USAGE ON SCHEMA credentials TO authenticated, service_role;
GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA credentials TO authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA credentials TO service_role;
GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA credentials TO authenticated, service_role;

-- ============================================================
-- EXPORT REGISTRY (D84 / K)
-- ============================================================
INSERT INTO platform.export_registry (table_schema, table_name, person_column, category) VALUES
  ('credentials', 'portfolio_items', 'student_id', 'student'),
  ('credentials', 'portfolio_exports', 'student_id', 'student'),
  ('credentials', 'clearances', 'student_id', 'student'),
  ('credentials', 'fee_clearances', 'student_id', 'student'),
  ('credentials', 'document_requests', 'student_id', 'student'),
  ('credentials', 'documents', 'holder_id', 'student'),
  ('credentials', 'id_cards', 'holder_id', 'student'),
  ('credentials', 'signatories', 'user_id', 'staff')
ON CONFLICT (table_schema, table_name) DO NOTHING;

-- ============================================================
-- RETENTION REGISTRY (D60 / K)
-- ============================================================
INSERT INTO platform.retention_schedule (table_schema, table_name, date_column, period_days, review_date) VALUES
  ('credentials', 'documents', 'issued_at', 3650, '2027-11-27'),
  ('credentials', 'portfolio_items', 'created_at', 730, '2027-11-27'),
  ('credentials', 'portfolio_exports', 'requested_at', 730, '2027-11-27'),
  ('credentials', 'verification_log', 'at', 730, '2027-11-27'),
  ('credentials', 'signing_authorisations', 'created_at', 730, '2027-11-27'),
  ('credentials', 'badges', 'issued_at', 3650, '2027-11-27'),
  ('credentials', 'clearances', 'created_at', 3650, '2027-11-27'),
  ('credentials', 'fee_clearances', 'recorded_at', 2190, '2027-11-27'),
  ('credentials', 'id_cards', 'issued_at', 730, '2027-11-27'),
  ('credentials', 'id_card_tokens', 'created_at', 730, '2027-11-27'),
  ('credentials', 'erasure_records', 'completed_at', 3650, '2027-11-27'),
  ('credentials', 'document_requests', 'requested_at', 730, '2027-11-27')
ON CONFLICT (table_schema, table_name) DO NOTHING;

-- ============================================================
-- API VIEWS (the only browser-facing surface)
-- ============================================================
CREATE OR REPLACE VIEW api.my_issued_documents WITH (security_invoker = true) AS
SELECT d.id, d.reference_no, d.type, d.status,
       credentials.status_stamp(d.status, d.is_test) AS status_stamp,
       d.issued_at, d.programme_id, d.level, d.is_test, d.sha256, d.created_at
FROM credentials.documents d
WHERE d.holder_id = auth.uid();

CREATE OR REPLACE VIEW api.my_portfolio_items WITH (security_invoker = true) AS
SELECT id, title, description, file_path, visibility, consent_id, withdrawn_at, created_at
FROM credentials.portfolio_items
WHERE student_id = auth.uid();

CREATE OR REPLACE VIEW api.my_badges WITH (security_invoker = true) AS
SELECT b.id, d.reference_no, b.status, b.issued_at, b.assertion_json
FROM credentials.badges b
JOIN credentials.documents d ON d.id = b.document_id
WHERE d.holder_id = auth.uid();

CREATE OR REPLACE VIEW api.my_id_cards WITH (security_invoker = true) AS
SELECT id, enrolment_id, status, issued_at
FROM credentials.id_cards
WHERE holder_id = auth.uid();

CREATE OR REPLACE VIEW api.my_clearances WITH (security_invoker = true) AS
SELECT programme_id, check_code, passed, detail, cleared_at
FROM credentials.clearances
WHERE student_id = auth.uid();

CREATE OR REPLACE VIEW api.my_portfolio_exports WITH (security_invoker = true) AS
SELECT id, requested_at, status, completed_at
FROM credentials.portfolio_exports
WHERE student_id = auth.uid();

GRANT SELECT ON api.my_issued_documents TO authenticated;
GRANT SELECT ON api.my_portfolio_items TO authenticated;
GRANT SELECT ON api.my_badges TO authenticated;
GRANT SELECT ON api.my_id_cards TO authenticated;
GRANT SELECT ON api.my_clearances TO authenticated;
GRANT SELECT ON api.my_portfolio_exports TO authenticated;
