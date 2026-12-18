-- SM-C: Admissions, leads and student changes.
-- Private schema. Only api.* views/functions are exposed to browsers.
CREATE SCHEMA IF NOT EXISTS admissions;

DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE admissions.lead_stage AS ENUM ('lead', 'applicant', 'admitted', 'enrolled');
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;
DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE admissions.interest_reason AS ENUM ('country_not_allowed', 'family_consolidated', 'next_intake');
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;
DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE admissions.application_status AS ENUM (
        'draft', 'submitted', 'in_verification', 'admitted', 'waitlisted', 'rejected', 'withdrawn'
      );
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;
DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE admissions.document_kind AS ENUM (
        'enrolment_proof', 'degree_certificate', 'government_id', 'passport_photo', 'direct_entry_evidence'
      );
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;
DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE admissions.document_status AS ENUM ('pending', 'verified', 'rejected', 'expired');
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;
DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE admissions.decision_type AS ENUM ('admitted', 'waitlisted', 'rejected');
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;
DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE admissions.enrolment_status AS ENUM ('active', 'completed', 'withdrawn', 'deferred', 'moved', 'ended');
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;
DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE admissions.sponsor_kind AS ENUM ('employer', 'ngo', 'university', 'agency');
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;
DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE admissions.nomination_status AS ENUM ('invited', 'accepted', 'declined', 'expired');
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;
DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE admissions.family_change_kind AS ENUM ('before_start', 'between_levels');
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;
DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE admissions.family_change_status AS ENUM ('requested', 'approved', 'refused', 'applied');
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;
DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE admissions.leave_status AS ENUM ('requested', 'approved', 'refused', 'returned', 'withdrawn');
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;
DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE admissions.readmission_basis AS ENUM ('withdrew', 'failed_twice', 'expelled');
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;
DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE admissions.readmission_status AS ENUM ('requested', 'approved', 'rejected');
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;

-- ============================================================
-- LEADS AND FUNNEL (CF10)
-- ============================================================
CREATE TABLE IF NOT EXISTS admissions.leads (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  email citext NOT NULL UNIQUE,
  name text,
  country_code char(2),
  source text,
  utm jsonb NOT NULL DEFAULT '{}'::jsonb,
  stage admissions.lead_stage NOT NULL DEFAULT 'lead',
  interest_family_id uuid REFERENCES org.programme_families (id),
  consents jsonb NOT NULL DEFAULT '{}'::jsonb,
  auth_user_id uuid REFERENCES auth.users (id) ON DELETE SET NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_leads_stage ON admissions.leads (stage, created_at);
CREATE INDEX IF NOT EXISTS idx_leads_user ON admissions.leads (auth_user_id);

CREATE TABLE IF NOT EXISTS admissions.lead_reminders (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  lead_id uuid NOT NULL REFERENCES admissions.leads (id) ON DELETE CASCADE,
  kind text NOT NULL DEFAULT 'saved_draft' CHECK (kind = 'saved_draft'),
  reminder_no int NOT NULL CHECK (reminder_no IN (1, 2)),
  sent_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (lead_id, kind, reminder_no)
);

CREATE TABLE IF NOT EXISTS admissions.webinars (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  domain_id uuid NOT NULL REFERENCES org.domains (id),
  title text NOT NULL,
  starts_at timestamptz NOT NULL,
  ends_at timestamptz,
  registration_open boolean NOT NULL DEFAULT true,
  recording_path text,
  recording_consent_purpose text NOT NULL DEFAULT 'webinar_recording',
  status text NOT NULL DEFAULT 'scheduled' CHECK (status IN ('scheduled', 'live', 'completed', 'cancelled')),
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS admissions.webinar_registrations (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  webinar_id uuid NOT NULL REFERENCES admissions.webinars (id) ON DELETE CASCADE,
  lead_id uuid REFERENCES admissions.leads (id) ON DELETE SET NULL,
  email citext NOT NULL,
  consent_recording boolean NOT NULL DEFAULT false,
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (webinar_id, email)
);

CREATE TABLE IF NOT EXISTS admissions.interest_list (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  lead_id uuid REFERENCES admissions.leads (id) ON DELETE SET NULL,
  user_id uuid REFERENCES auth.users (id) ON DELETE SET NULL,
  email citext,
  family_id uuid NOT NULL REFERENCES org.programme_families (id),
  reason admissions.interest_reason NOT NULL,
  notified_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  CHECK (lead_id IS NOT NULL OR user_id IS NOT NULL OR email IS NOT NULL)
);

CREATE INDEX IF NOT EXISTS idx_interest_family ON admissions.interest_list (family_id, reason);

-- ============================================================
-- SPONSORS AND GROUP REGISTRATION (CF10)
-- ============================================================
CREATE TABLE IF NOT EXISTS admissions.sponsors (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  name text NOT NULL,
  kind admissions.sponsor_kind NOT NULL,
  contact_email citext NOT NULL,
  user_id uuid REFERENCES auth.users (id) ON DELETE SET NULL,
  status text NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'suspended', 'closed')),
  created_by uuid REFERENCES auth.users (id),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS admissions.sponsor_seats (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  sponsor_id uuid NOT NULL REFERENCES admissions.sponsors (id) ON DELETE CASCADE,
  family_id uuid NOT NULL REFERENCES org.programme_families (id),
  intake_id uuid NOT NULL REFERENCES academic.intakes (id),
  seats int NOT NULL CHECK (seats > 0),
  invoice_ref text,
  status text NOT NULL DEFAULT 'open' CHECK (status IN ('open', 'paid', 'closed')),
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (sponsor_id, family_id, intake_id)
);

CREATE TABLE IF NOT EXISTS admissions.sponsor_nominations (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  sponsor_seat_id uuid NOT NULL REFERENCES admissions.sponsor_seats (id) ON DELETE CASCADE,
  email citext NOT NULL,
  nominee_user_id uuid REFERENCES auth.users (id) ON DELETE SET NULL,
  status admissions.nomination_status NOT NULL DEFAULT 'invited',
  results_consent boolean NOT NULL DEFAULT false,
  invited_at timestamptz NOT NULL DEFAULT now(),
  accepted_at timestamptz,
  expires_on date NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (sponsor_seat_id, email)
);

CREATE INDEX IF NOT EXISTS idx_nominations_status ON admissions.sponsor_nominations (status, expires_on);

-- ============================================================
-- APPLICATIONS AND DOCUMENTS
-- ============================================================
CREATE TABLE IF NOT EXISTS admissions.applications (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  applicant_id uuid NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  lead_id uuid REFERENCES admissions.leads (id) ON DELETE SET NULL,
  family_id uuid NOT NULL REFERENCES org.programme_families (id),
  level_run_id uuid NOT NULL REFERENCES academic.level_runs (id),
  entry_level academic.level NOT NULL DEFAULT 'beginner',
  status admissions.application_status NOT NULL DEFAULT 'draft',
  date_of_birth date,
  date_of_birth_verified_at timestamptz,
  country_code char(2),
  source text,
  utm jsonb NOT NULL DEFAULT '{}'::jsonb,
  promo_code text,
  referral_code text,
  sponsor_seat_id uuid REFERENCES admissions.sponsor_seats (id),
  submitted_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (applicant_id, level_run_id)
);

CREATE INDEX IF NOT EXISTS idx_applications_applicant ON admissions.applications (applicant_id, status);
CREATE INDEX IF NOT EXISTS idx_applications_family ON admissions.applications (family_id, status);
CREATE INDEX IF NOT EXISTS idx_applications_run ON admissions.applications (level_run_id);

CREATE TABLE IF NOT EXISTS admissions.application_documents (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  application_id uuid NOT NULL REFERENCES admissions.applications (id) ON DELETE CASCADE,
  applicant_id uuid NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  kind admissions.document_kind NOT NULL,
  storage_path text NOT NULL,
  original_filename text NOT NULL,
  mime_type text NOT NULL,
  size_bytes bigint NOT NULL CHECK (size_bytes > 0),
  status admissions.document_status NOT NULL DEFAULT 'pending',
  verified_by uuid REFERENCES auth.users (id),
  verified_at timestamptz,
  reason text,
  created_at timestamptz NOT NULL DEFAULT now(),
  CHECK (status <> 'rejected' OR reason IS NOT NULL)
);

CREATE INDEX IF NOT EXISTS idx_documents_application ON admissions.application_documents (application_id, kind);
CREATE INDEX IF NOT EXISTS idx_documents_applicant ON admissions.application_documents (applicant_id);

CREATE TABLE IF NOT EXISTS admissions.decisions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  application_id uuid NOT NULL UNIQUE REFERENCES admissions.applications (id) ON DELETE CASCADE,
  applicant_id uuid NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  decision admissions.decision_type NOT NULL,
  decided_by uuid NOT NULL REFERENCES auth.users (id),
  reason text,
  programme_lead_signoff_by uuid REFERENCES auth.users (id),
  decided_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS admissions.offers (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  application_id uuid NOT NULL UNIQUE REFERENCES admissions.applications (id) ON DELETE CASCADE,
  applicant_id uuid NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  sent_at timestamptz,
  expires_at timestamptz NOT NULL,
  accepted_at timestamptz,
  declined_at timestamptz,
  terms_version text NOT NULL,
  weekly_effort_hours numeric NOT NULL,
  milestone_dates jsonb NOT NULL DEFAULT '{}'::jsonb,
  refund_bands jsonb NOT NULL DEFAULT '{}'::jsonb,
  postponement_terms text,
  consolidation_terms text,
  readiness_link text,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_offers_applicant ON admissions.offers (applicant_id, accepted_at);

-- ============================================================
-- STUDENT IDS, ENROLMENTS AND ADVANCED STANDING
-- ============================================================
CREATE TABLE IF NOT EXISTS admissions.student_ids (
  person_id uuid PRIMARY KEY REFERENCES auth.users (id) ON DELETE CASCADE,
  student_number text NOT NULL UNIQUE,
  issued_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS admissions.enrolments (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  student_id uuid NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  application_id uuid NOT NULL UNIQUE REFERENCES admissions.applications (id),
  offer_id uuid NOT NULL REFERENCES admissions.offers (id),
  programme_id uuid NOT NULL REFERENCES org.programmes (id),
  family_id uuid NOT NULL REFERENCES org.programme_families (id),
  level_run_id uuid NOT NULL REFERENCES academic.level_runs (id),
  admission_number_id uuid REFERENCES academic.admission_numbers (id),
  admission_number text UNIQUE,
  status admissions.enrolment_status NOT NULL DEFAULT 'active',
  first_installment_paid_at timestamptz NOT NULL,
  payment_ref text,
  quote_id uuid,
  finalised_at timestamptz NOT NULL DEFAULT now(),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE UNIQUE INDEX IF NOT EXISTS uq_enrolment_active_programme
  ON admissions.enrolments (student_id)
  WHERE status = 'active';

CREATE INDEX IF NOT EXISTS idx_enrolments_family ON admissions.enrolments (family_id, status);
CREATE INDEX IF NOT EXISTS idx_enrolments_programme ON admissions.enrolments (programme_id, status);

CREATE TABLE IF NOT EXISTS admissions.advanced_standing (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  enrolment_id uuid NOT NULL REFERENCES admissions.enrolments (id) ON DELETE CASCADE,
  student_id uuid NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  programme_id uuid NOT NULL REFERENCES org.programmes (id),
  level academic.level NOT NULL,
  basis text NOT NULL CHECK (basis IN ('direct_entry_evidence', 'readmission_credit', 'equivalent_family')),
  approved_by uuid NOT NULL REFERENCES auth.users (id),
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (enrolment_id, level)
);

CREATE INDEX IF NOT EXISTS idx_advanced_standing_student ON admissions.advanced_standing (student_id, programme_id);

-- ============================================================
-- COUNTRY ALLOW-LIST (D78)
-- ============================================================
CREATE TABLE IF NOT EXISTS admissions.country_rules (
  country_code char(2) PRIMARY KEY,
  paid_sales_allowed boolean NOT NULL DEFAULT true,
  reason text,
  effective_from timestamptz NOT NULL DEFAULT now(),
  updated_by uuid REFERENCES auth.users (id),
  updated_at timestamptz NOT NULL DEFAULT now()
);

-- ============================================================
-- READINESS (CF9)
-- ============================================================
CREATE TABLE IF NOT EXISTS admissions.readiness_results (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  person_ref text,
  user_id uuid REFERENCES auth.users (id) ON DELETE SET NULL,
  checks jsonb NOT NULL,
  passed boolean NOT NULL,
  consent_to_store boolean NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  CHECK (consent_to_store)
);

CREATE INDEX IF NOT EXISTS idx_readiness_user ON admissions.readiness_results (user_id, created_at);

-- ============================================================
-- CF2: FAMILY CHANGE, LEAVE, READMISSION
-- ============================================================
CREATE TABLE IF NOT EXISTS admissions.family_changes (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  enrolment_id uuid NOT NULL REFERENCES admissions.enrolments (id) ON DELETE CASCADE,
  student_id uuid NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  kind admissions.family_change_kind NOT NULL,
  from_family_id uuid NOT NULL REFERENCES org.programme_families (id),
  to_family_id uuid NOT NULL REFERENCES org.programme_families (id),
  equivalence_confirmed_by uuid REFERENCES auth.users (id),
  no_cost boolean NOT NULL DEFAULT true,
  fee_settlement_required boolean NOT NULL DEFAULT false,
  status admissions.family_change_status NOT NULL DEFAULT 'requested',
  requested_by uuid REFERENCES auth.users (id),
  decided_by uuid REFERENCES auth.users (id),
  decided_at timestamptz,
  reason text,
  created_at timestamptz NOT NULL DEFAULT now(),
  CHECK (from_family_id <> to_family_id)
);

CREATE INDEX IF NOT EXISTS idx_family_changes_enrolment ON admissions.family_changes (enrolment_id, kind, status);

CREATE TABLE IF NOT EXISTS admissions.leave_cases (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  enrolment_id uuid NOT NULL REFERENCES admissions.enrolments (id) ON DELETE CASCADE,
  student_id uuid NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  reason text NOT NULL,
  evidence_path text,
  programme_lead_id uuid REFERENCES auth.users (id),
  decided_by uuid REFERENCES auth.users (id),
  starts_on date NOT NULL,
  runs_requested int NOT NULL DEFAULT 1 CHECK (runs_requested BETWEEN 1 AND 2),
  max_runs int NOT NULL DEFAULT 2,
  voided_level_attempt boolean NOT NULL DEFAULT false,
  requires_cf1 boolean NOT NULL DEFAULT false,
  credit_held_until date,
  status admissions.leave_status NOT NULL DEFAULT 'requested',
  decided_at timestamptz,
  returned_on date,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_leave_enrolment ON admissions.leave_cases (enrolment_id, status);

CREATE TABLE IF NOT EXISTS admissions.readmission_cases (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  person_id uuid NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  previous_enrolment_id uuid REFERENCES admissions.enrolments (id) ON DELETE SET NULL,
  new_family_id uuid NOT NULL REFERENCES org.programme_families (id),
  basis admissions.readmission_basis NOT NULL,
  credited_levels academic.level[] NOT NULL DEFAULT '{}',
  panel_recommendation_id uuid REFERENCES core.panels (id),
  academic_director_decision_by uuid REFERENCES auth.users (id),
  decided_by uuid REFERENCES auth.users (id),
  status admissions.readmission_status NOT NULL DEFAULT 'requested',
  reason text,
  created_at timestamptz NOT NULL DEFAULT now(),
  decided_at timestamptz
);

CREATE INDEX IF NOT EXISTS idx_readmission_person ON admissions.readmission_cases (person_id, status);

CREATE TABLE IF NOT EXISTS admissions.document_access_log (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  document_id uuid NOT NULL REFERENCES admissions.application_documents (id) ON DELETE CASCADE,
  subject_user_id uuid NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  accessed_by uuid NOT NULL REFERENCES auth.users (id),
  reason text NOT NULL,
  accessed_at timestamptz NOT NULL DEFAULT now()
);

-- ============================================================
-- EXPORT REGISTRY (D84 / K)
-- ============================================================
INSERT INTO platform.export_registry (table_schema, table_name, person_column, category) VALUES
  ('admissions', 'leads', 'auth_user_id', 'applicant'),
  ('admissions', 'interest_list', 'user_id', 'applicant'),
  ('admissions', 'applications', 'applicant_id', 'applicant'),
  ('admissions', 'application_documents', 'applicant_id', 'applicant'),
  ('admissions', 'decisions', 'applicant_id', 'applicant'),
  ('admissions', 'offers', 'applicant_id', 'applicant'),
  ('admissions', 'enrolments', 'student_id', 'student'),
  ('admissions', 'student_ids', 'person_id', 'student'),
  ('admissions', 'advanced_standing', 'student_id', 'student'),
  ('admissions', 'sponsors', 'user_id', 'partner'),
  ('admissions', 'sponsor_nominations', 'nominee_user_id', 'applicant'),
  ('admissions', 'readiness_results', 'user_id', 'applicant'),
  ('admissions', 'family_changes', 'student_id', 'student'),
  ('admissions', 'leave_cases', 'student_id', 'student'),
  ('admissions', 'readmission_cases', 'person_id', 'student'),
  ('admissions', 'document_access_log', 'subject_user_id', 'student')
ON CONFLICT (table_schema, table_name) DO NOTHING;

-- ============================================================
-- SETTINGS HELPERS
-- ============================================================
CREATE OR REPLACE FUNCTION admissions.setting_int(p_key text, p_default int)
RETURNS int
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT COALESCE((platform.settings_get(p_key) #>> '{}')::int, p_default);
$$;

CREATE OR REPLACE FUNCTION admissions.setting_numeric(p_key text, p_default numeric)
RETURNS numeric
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT COALESCE((platform.settings_get(p_key) #>> '{}')::numeric, p_default);
$$;

CREATE OR REPLACE FUNCTION admissions.setting_bool(p_key text, p_default boolean)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT COALESCE((platform.settings_get(p_key) #>> '{}')::boolean, p_default);
$$;

CREATE OR REPLACE FUNCTION admissions.setting_json(p_key text, p_default jsonb)
RETURNS jsonb
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT COALESCE(platform.settings_get(p_key), p_default);
$$;

-- True when the given user holds the role at the given unit, or at a unit
-- that covers it. Used for sign-offs made by a named person.
CREATE OR REPLACE FUNCTION admissions.user_has_role(
  p_user_id uuid,
  p_role core.role_type,
  p_unit_type core.org_unit_type DEFAULT NULL,
  p_unit_id uuid DEFAULT NULL
)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT EXISTS (
    SELECT 1
    FROM core.role_assignments ra
    WHERE ra.user_id = p_user_id
      AND ra.role_type = p_role
      AND ra.status = 'active'
      AND ra.scope_start_date <= CURRENT_DATE
      AND (ra.scope_end_date IS NULL OR ra.scope_end_date >= CURRENT_DATE)
      AND (
        (ra.org_unit_type IS NULL AND ra.org_unit_id IS NULL AND p_unit_type IS NULL AND p_unit_id IS NULL)
        OR (ra.org_unit_type IS NULL AND ra.org_unit_id IS NULL)
        OR (p_unit_type IS NOT NULL AND p_unit_id IS NOT NULL AND EXISTS (
          SELECT 1 FROM org.unit_closure uc
          WHERE uc.ancestor_type::text = ra.org_unit_type::text
            AND uc.ancestor_id = ra.org_unit_id
            AND uc.descendant_type::text = p_unit_type::text
            AND uc.descendant_id = p_unit_id
        ))
      )
  );
$$;

-- DPO access to identity documents only inside an open rights or breach case.
CREATE OR REPLACE FUNCTION admissions.dpo_case_access(p_user_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT core.has_role('DataProtectionOfficer')
    AND (
      EXISTS (
        SELECT 1 FROM platform.rights_cases rc
        WHERE rc.user_id = p_user_id AND rc.status = 'open'
      )
      OR EXISTS (
        SELECT 1 FROM platform.breaches b WHERE b.status = 'open'
      )
    );
$$;

CREATE OR REPLACE FUNCTION admissions.country_allowed(p_country_code char(2))
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT COALESCE(
    (SELECT cr.paid_sales_allowed
     FROM admissions.country_rules cr
     WHERE cr.country_code = p_country_code
     ORDER BY cr.effective_from DESC
     LIMIT 1),
    true
  );
$$;

CREATE OR REPLACE FUNCTION admissions.student_age(p_dob date)
RETURNS int
LANGUAGE sql
STABLE
SET search_path = ''
AS $$
  SELECT DATE_PART('year', AGE(CURRENT_DATE, p_dob))::int;
$$;

CREATE OR REPLACE FUNCTION admissions.luhn_check_digit(p_number text)
RETURNS int
LANGUAGE plpgsql
IMMUTABLE
SET search_path = ''
AS $$
DECLARE
  v_sum int := 0;
  v_alt boolean := true;
  v_digit int;
  i int;
BEGIN
  FOR i IN REVERSE length(p_number)..1 LOOP
    v_digit := substr(p_number, i, 1)::int;
    IF v_alt THEN
      v_digit := v_digit * 2;
      IF v_digit > 9 THEN
        v_digit := v_digit - 9;
      END IF;
    END IF;
    v_sum := v_sum + v_digit;
    v_alt := NOT v_alt;
  END LOOP;
  RETURN (10 - (v_sum % 10)) % 10;
END;
$$;

-- Lifetime Student ID: random, non-sequential, with a check digit.
CREATE OR REPLACE FUNCTION admissions.issue_student_id(p_person_id uuid)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_existing text;
  v_prefix text := COALESCE(platform.settings_get('student.id.prefix') #>> '{}', 'ISOA');
  v_digits int := GREATEST(6, admissions.setting_int('student.id.digits', 9));
  v_number text;
  v_id text;
  i int;
  j int;
BEGIN
  SELECT student_number INTO v_existing
  FROM admissions.student_ids
  WHERE person_id = p_person_id;

  IF v_existing IS NOT NULL THEN
    RETURN v_existing;
  END IF;

  FOR i IN 1..20 LOOP
    v_number := '';
    FOR j IN 1..v_digits LOOP
      v_number := v_number || (get_byte(extensions.gen_random_bytes(1), 0) % 10)::text;
    END LOOP;
    v_id := v_prefix || '-' || v_number || '-' || admissions.luhn_check_digit(v_number)::text;
    BEGIN
      INSERT INTO admissions.student_ids (person_id, student_number)
      VALUES (p_person_id, v_id);
      RETURN v_id;
    EXCEPTION WHEN unique_violation THEN
      -- A collision is very unlikely; try another number.
    END;
  END LOOP;

  RAISE EXCEPTION 'Could not issue a unique Student ID';
END;
$$;

CREATE OR REPLACE FUNCTION admissions.issue_admission_number(p_enrolment_id uuid)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_enrol admissions.enrolments;
  v_year int;
  v_number text;
  v_sequence int;
  v_number_id uuid;
BEGIN
  SELECT * INTO v_enrol
  FROM admissions.enrolments
  WHERE id = p_enrolment_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Enrolment % not found', p_enrolment_id;
  END IF;

  IF v_enrol.admission_number IS NOT NULL THEN
    RETURN v_enrol.admission_number;
  END IF;

  IF v_enrol.first_installment_paid_at IS NULL THEN
    RAISE EXCEPTION 'The first instalment is not paid'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_first_installment';
  END IF;

  v_year := EXTRACT(YEAR FROM v_enrol.finalised_at)::int;
  v_number := academic.next_admission_number(v_enrol.family_id, v_year);
  v_sequence := split_part(v_number, '/', 4)::int;

  INSERT INTO academic.admission_numbers (student_id, family_id, intake_year, sequence, number)
  VALUES (v_enrol.student_id, v_enrol.family_id, v_year, v_sequence, v_number)
  RETURNING id INTO v_number_id;

  UPDATE admissions.enrolments
  SET admission_number_id = v_number_id, admission_number = v_number, updated_at = now()
  WHERE id = p_enrolment_id;

  RETURN v_number;
END;
$$;

CREATE OR REPLACE FUNCTION admissions.supersede_admission_number(
  p_student_id uuid,
  p_new_family_id uuid,
  p_year int
)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_new_number text;
  v_sequence int;
  v_number_id uuid;
BEGIN
  UPDATE academic.admission_numbers
  SET superseded_at = now()
  WHERE student_id = p_student_id AND superseded_at IS NULL;

  v_new_number := academic.next_admission_number(p_new_family_id, p_year);
  v_sequence := split_part(v_new_number, '/', 4)::int;

  INSERT INTO academic.admission_numbers (student_id, family_id, intake_year, sequence, number)
  VALUES (p_student_id, p_new_family_id, p_year, v_sequence, v_new_number)
  RETURNING id INTO v_number_id;

  UPDATE admissions.enrolments
  SET admission_number_id = v_number_id,
      admission_number = v_new_number,
      family_id = p_new_family_id,
      updated_at = now()
  WHERE student_id = p_student_id AND status = 'active';

  RETURN v_new_number;
END;
$$;

-- Keeps C's enrolment number in step when B's consolidation reissues it.
CREATE OR REPLACE FUNCTION admissions.sync_admission_number()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  UPDATE admissions.enrolments
  SET admission_number_id = NEW.id,
      admission_number = NEW.number,
      family_id = NEW.family_id,
      programme_id = (SELECT p.id FROM org.programmes p WHERE p.family_id = NEW.family_id LIMIT 1),
      updated_at = now()
  WHERE student_id = NEW.student_id AND status = 'active';
  RETURN NULL;
END;
$$;

-- ============================================================
-- DOCUMENT ADAPTER (D23)
-- ============================================================
CREATE OR REPLACE FUNCTION admissions.scan_file(
  p_filename text,
  p_declared_mime text,
  p_detected_mime text,
  p_size_bytes bigint
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_allowed jsonb := COALESCE(
    platform.settings_get('admissions.document.allowed_mimes'),
    '["application/pdf","image/jpeg","image/png"]'::jsonb
  );
  v_max bigint := admissions.setting_int('admissions.document.max_size_mb', 10)::bigint * 1024 * 1024;
  v_ext text := lower(split_part(COALESCE(p_filename, ''), '.', -1));
  v_expected text;
BEGIN
  IF p_size_bytes IS NULL OR p_size_bytes <= 0 OR p_size_bytes > v_max THEN
    RETURN jsonb_build_object('accepted', false, 'reason', 'size');
  END IF;

  IF p_detected_mime IS NULL OR NOT (v_allowed ? p_detected_mime) THEN
    RETURN jsonb_build_object('accepted', false, 'reason', 'type');
  END IF;

  IF p_declared_mime IS DISTINCT FROM p_detected_mime THEN
    RETURN jsonb_build_object('accepted', false, 'reason', 'mismatch');
  END IF;

  v_expected := CASE v_ext
    WHEN 'pdf' THEN 'application/pdf'
    WHEN 'jpg' THEN 'image/jpeg'
    WHEN 'jpeg' THEN 'image/jpeg'
    WHEN 'png' THEN 'image/png'
    ELSE NULL
  END;

  IF v_expected IS NULL OR v_expected <> p_detected_mime THEN
    RETURN jsonb_build_object('accepted', false, 'reason', 'extension');
  END IF;

  RETURN jsonb_build_object('accepted', true, 'mime_type', p_detected_mime);
END;
$$;

CREATE OR REPLACE FUNCTION admissions.add_document(
  p_application_id uuid,
  p_kind admissions.document_kind,
  p_storage_path text,
  p_filename text,
  p_declared_mime text,
  p_detected_mime text,
  p_size_bytes bigint
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_app admissions.applications;
  v_scan jsonb;
  v_count int;
  v_id uuid;
BEGIN
  SELECT * INTO v_app FROM admissions.applications WHERE id = p_application_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Application % not found', p_application_id;
  END IF;

  IF auth.uid() IS NOT NULL AND v_app.applicant_id <> auth.uid() THEN
    RAISE EXCEPTION 'An applicant may only add documents to their own application'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  v_scan := admissions.scan_file(p_filename, p_declared_mime, p_detected_mime, p_size_bytes);
  IF NOT COALESCE((v_scan ->> 'accepted')::boolean, false) THEN
    RAISE EXCEPTION 'Document refused: %', COALESCE(v_scan ->> 'reason', 'invalid')
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_document';
  END IF;

  SELECT COUNT(*) INTO v_count
  FROM admissions.application_documents
  WHERE application_id = p_application_id;

  IF v_count >= admissions.setting_int('admissions.document.max_count', 5) THEN
    RAISE EXCEPTION 'Too many documents for this application'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_document_count';
  END IF;

  INSERT INTO admissions.application_documents (
    application_id, applicant_id, kind, storage_path, original_filename, mime_type, size_bytes
  ) VALUES (
    p_application_id, v_app.applicant_id, p_kind, p_storage_path, p_filename,
    v_scan ->> 'mime_type', p_size_bytes
  ) RETURNING id INTO v_id;

  INSERT INTO platform.outbox (event_type, payload)
  VALUES ('admission.document.uploaded', jsonb_build_object(
    'document_id', v_id, 'application_id', p_application_id, 'kind', p_kind
  ));

  RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION admissions.verify_document(
  p_document_id uuid,
  p_status admissions.document_status,
  p_reason text DEFAULT NULL
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_doc admissions.application_documents;
BEGIN
  IF auth.uid() IS NOT NULL AND NOT (core.has_role('AdmissionOfficer') OR core.has_role('AcademicDirector')) THEN
    RAISE EXCEPTION 'Only the Admission Officer can verify documents'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  IF p_status = 'rejected' AND p_reason IS NULL THEN
    RAISE EXCEPTION 'A rejected document needs a reason'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_document_reason';
  END IF;

  UPDATE admissions.application_documents
  SET status = p_status, verified_by = auth.uid(), verified_at = now(), reason = p_reason
  WHERE id = p_document_id
  RETURNING * INTO v_doc;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Document % not found', p_document_id;
  END IF;

  IF p_status = 'verified' AND v_doc.kind = 'government_id' THEN
    UPDATE admissions.applications
    SET date_of_birth_verified_at = now(), updated_at = now()
    WHERE id = v_doc.application_id;
  END IF;

  PERFORM core.audit('DOCUMENT_VERIFIED', 'admissions.application_documents', p_document_id, NULL,
    jsonb_build_object('status', p_status, 'reason', p_reason));
END;
$$;

-- ============================================================
-- LEADS AND INTEREST LIST
-- ============================================================
CREATE OR REPLACE FUNCTION admissions.capture_lead(
  p_email text,
  p_name text DEFAULT NULL,
  p_country_code char(2) DEFAULT NULL,
  p_source text DEFAULT NULL,
  p_utm jsonb DEFAULT '{}'::jsonb,
  p_interest_family_id uuid DEFAULT NULL,
  p_consents jsonb DEFAULT '{}'::jsonb,
  p_auth_user_id uuid DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_id uuid;
BEGIN
  IF p_email IS NULL OR position('@' in p_email) = 0 THEN
    RAISE EXCEPTION 'A valid email is required';
  END IF;

  INSERT INTO admissions.leads (
    email, name, country_code, source, utm, interest_family_id, consents, auth_user_id
  ) VALUES (
    lower(p_email), p_name, p_country_code, p_source, COALESCE(p_utm, '{}'::jsonb),
    p_interest_family_id, COALESCE(p_consents, '{}'::jsonb), p_auth_user_id
  )
  ON CONFLICT (email) DO UPDATE
  SET name = COALESCE(EXCLUDED.name, admissions.leads.name),
      country_code = COALESCE(EXCLUDED.country_code, admissions.leads.country_code),
      source = COALESCE(EXCLUDED.source, admissions.leads.source),
      utm = admissions.leads.utm || EXCLUDED.utm,
      interest_family_id = COALESCE(EXCLUDED.interest_family_id, admissions.leads.interest_family_id),
      consents = admissions.leads.consents || EXCLUDED.consents,
      auth_user_id = COALESCE(EXCLUDED.auth_user_id, admissions.leads.auth_user_id),
      updated_at = now()
  RETURNING id INTO v_id;

  INSERT INTO platform.outbox (event_type, payload)
  VALUES ('lead.captured', jsonb_build_object('lead_id', v_id, 'source', p_source));

  RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION admissions.record_lead_consent(
  p_lead_id uuid,
  p_purpose text,
  p_granted boolean,
  p_wording_version text
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  UPDATE admissions.leads
  SET consents = consents || jsonb_build_object(
        p_purpose,
        jsonb_build_object(
          'granted', p_granted,
          'at', now(),
          'wording_version', p_wording_version
        )
      ),
      updated_at = now()
  WHERE id = p_lead_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Lead % not found', p_lead_id;
  END IF;

  INSERT INTO platform.outbox (event_type, payload)
  VALUES ('lead.consent.updated', jsonb_build_object(
    'lead_id', p_lead_id, 'purpose', p_purpose, 'granted', p_granted,
    'wording_version', p_wording_version
  ));
END;
$$;

CREATE OR REPLACE FUNCTION admissions.unsubscribe_lead(p_lead_id uuid, p_purpose text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  PERFORM admissions.record_lead_consent(p_lead_id, p_purpose, false, 'unsubscribe');
END;
$$;

CREATE OR REPLACE FUNCTION admissions.lead_can_receive(p_lead_id uuid, p_purpose text)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT COALESCE((
    SELECT (consents -> p_purpose ->> 'granted')::boolean
    FROM admissions.leads
    WHERE id = p_lead_id
  ), false);
$$;

CREATE OR REPLACE FUNCTION admissions.join_interest_list(
  p_family_id uuid,
  p_reason admissions.interest_reason,
  p_email text DEFAULT NULL,
  p_lead_id uuid DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_id uuid;
BEGIN
  IF p_lead_id IS NULL AND auth.uid() IS NULL AND p_email IS NULL THEN
    RAISE EXCEPTION 'An email, lead or signed-in person is required';
  END IF;

  INSERT INTO admissions.interest_list (lead_id, user_id, email, family_id, reason)
  VALUES (p_lead_id, auth.uid(), lower(p_email), p_family_id, p_reason)
  RETURNING id INTO v_id;

  INSERT INTO platform.outbox (event_type, payload)
  VALUES ('interest.joined', jsonb_build_object(
    'interest_id', v_id, 'family_id', p_family_id, 'reason', p_reason
  ));

  RETURN v_id;
END;
$$;

-- ============================================================
-- APPLICATION PIPELINE
-- ============================================================
CREATE OR REPLACE FUNCTION admissions.start_application(
  p_family_id uuid,
  p_level_run_id uuid,
  p_entry_level academic.level DEFAULT 'beginner',
  p_date_of_birth date DEFAULT NULL,
  p_country_code char(2) DEFAULT NULL,
  p_source text DEFAULT NULL,
  p_utm jsonb DEFAULT NULL,
  p_promo_code text DEFAULT NULL,
  p_referral_code text DEFAULT NULL,
  p_sponsor_seat_id uuid DEFAULT NULL,
  p_lead_id uuid DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_user uuid := auth.uid();
  v_run academic.level_runs;
  v_existing uuid;
  v_email text;
  v_name text;
  v_profile_country char(2);
  v_lead_id uuid := p_lead_id;
  v_lead_source text;
  v_lead_utm jsonb;
  v_lead_country char(2);
  v_source text;
  v_utm jsonb;
  v_country char(2);
  v_id uuid;
BEGIN
  IF v_user IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = 'insufficient_privilege';
  END IF;

  SELECT * INTO v_run
  FROM academic.level_runs
  WHERE id = p_level_run_id AND family_id = p_family_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'The level run does not belong to this family';
  END IF;

  IF NOT platform.applications_open(v_run.intake_id) THEN
    RAISE EXCEPTION 'Applications are not open for this intake'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_applications_closed';
  END IF;

  IF v_run.admission_closes_on IS NOT NULL AND v_run.admission_closes_on < CURRENT_DATE THEN
    RAISE EXCEPTION 'Admission for this run has closed'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_admission_closed';
  END IF;

  IF p_entry_level <> v_run.level THEN
    RAISE EXCEPTION 'The entry level must match the level of the run'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_entry_level';
  END IF;

  IF admissions.has_active_enrolment(v_user) THEN
    RAISE EXCEPTION 'A student may take only one programme at a time'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_one_programme';
  END IF;

  SELECT id INTO v_existing
  FROM admissions.applications
  WHERE applicant_id = v_user AND level_run_id = p_level_run_id;

  IF v_existing IS NOT NULL THEN
    RETURN v_existing;
  END IF;

  SELECT email, raw_user_meta_data ->> 'legal_name'
  INTO v_email, v_name
  FROM auth.users WHERE id = v_user;

  SELECT country_code INTO v_profile_country FROM core.profiles WHERE user_id = v_user;

  IF v_lead_id IS NOT NULL THEN
    SELECT source, utm, country_code
    INTO v_lead_source, v_lead_utm, v_lead_country
    FROM admissions.leads WHERE id = v_lead_id;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'Lead % not found', v_lead_id;
    END IF;
  ELSE
    v_lead_id := admissions.capture_lead(
      p_email := v_email,
      p_name := v_name,
      p_country_code := COALESCE(p_country_code, v_profile_country),
      p_source := p_source,
      p_utm := p_utm,
      p_interest_family_id := p_family_id,
      p_auth_user_id := v_user
    );
    SELECT source, utm, country_code
    INTO v_lead_source, v_lead_utm, v_lead_country
    FROM admissions.leads WHERE id = v_lead_id;
  END IF;

  v_source := COALESCE(p_source, v_lead_source);
  v_utm := COALESCE(p_utm, v_lead_utm, '{}'::jsonb);
  v_country := COALESCE(p_country_code, v_lead_country, v_profile_country);

  INSERT INTO admissions.applications (
    applicant_id, lead_id, family_id, level_run_id, entry_level, status,
    date_of_birth, country_code, source, utm, promo_code, referral_code, sponsor_seat_id
  ) VALUES (
    v_user, v_lead_id, p_family_id, p_level_run_id, p_entry_level, 'draft',
    p_date_of_birth, v_country, v_source, v_utm, p_promo_code, p_referral_code, p_sponsor_seat_id
  ) RETURNING id INTO v_id;

  UPDATE admissions.leads
  SET stage = 'applicant', updated_at = now()
  WHERE id = v_lead_id AND stage = 'lead';

  INSERT INTO platform.outbox (event_type, payload)
  VALUES ('admission.application.started', jsonb_build_object(
    'application_id', v_id, 'applicant_id', v_user, 'family_id', p_family_id
  ));

  RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION admissions.submit_application(p_application_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_app admissions.applications;
  v_required jsonb := COALESCE(
    platform.settings_get('admissions.document.required_groups'),
    '[["enrolment_proof","degree_certificate","direct_entry_evidence"],["government_id"],["passport_photo"]]'::jsonb
  );
  v_group jsonb;
  v_count int;
BEGIN
  SELECT * INTO v_app
  FROM admissions.applications
  WHERE id = p_application_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Application % not found', p_application_id;
  END IF;

  IF auth.uid() IS NOT NULL AND v_app.applicant_id <> auth.uid() THEN
    RAISE EXCEPTION 'An applicant may only submit their own application'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  IF v_app.status <> 'draft' THEN
    RAISE EXCEPTION 'Only a draft application can be submitted'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_not_draft';
  END IF;

  IF v_app.date_of_birth IS NULL THEN
    RAISE EXCEPTION 'A date of birth is required'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_dob_required';
  END IF;

  IF admissions.student_age(v_app.date_of_birth) < admissions.setting_int('admissions.min_age', 18) THEN
    RAISE EXCEPTION 'An applicant under % cannot submit', admissions.setting_int('admissions.min_age', 18)
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_min_age';
  END IF;

  FOR v_group IN SELECT value FROM jsonb_array_elements(v_required) AS g(value) LOOP
    SELECT COUNT(*) INTO v_count
    FROM admissions.application_documents d
    WHERE d.application_id = p_application_id
      AND d.status <> 'rejected'
      AND d.kind::text IN (SELECT jsonb_array_elements_text(v_group));
    IF v_count = 0 THEN
      RAISE EXCEPTION 'A required document group is missing'
        USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_required_documents';
    END IF;
  END LOOP;

  UPDATE admissions.applications
  SET status = 'submitted', submitted_at = now(), updated_at = now()
  WHERE id = p_application_id;

  UPDATE admissions.leads
  SET stage = 'applicant', updated_at = now()
  WHERE id = v_app.lead_id AND stage = 'lead';

  INSERT INTO platform.outbox (event_type, payload)
  VALUES ('admission.application.submitted', jsonb_build_object(
    'application_id', p_application_id, 'applicant_id', v_app.applicant_id
  ));

  PERFORM core.audit('APPLICATION_SUBMITTED', 'admissions.applications', p_application_id, NULL, NULL);
END;
$$;

CREATE OR REPLACE FUNCTION admissions.decide_application(
  p_application_id uuid,
  p_decision admissions.decision_type,
  p_reason text DEFAULT NULL,
  p_programme_lead_signoff_by uuid DEFAULT NULL
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_app admissions.applications;
  v_run academic.level_runs;
  v_final admissions.decision_type := p_decision;
  v_seat uuid;
  v_milestones jsonb;
  v_offer_id uuid;
  v_terms text;
  v_weekly numeric;
  v_expires timestamptz;
  v_refund jsonb;
BEGIN
  IF auth.uid() IS NOT NULL AND NOT (core.has_role('AdmissionOfficer') OR core.has_role('AcademicDirector')) THEN
    RAISE EXCEPTION 'Only the Admission Officer can decide applications'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  SELECT * INTO v_app
  FROM admissions.applications
  WHERE id = p_application_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Application % not found', p_application_id;
  END IF;

  IF v_app.status NOT IN ('submitted', 'in_verification') THEN
    RAISE EXCEPTION 'The application is not awaiting a decision'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_application_status';
  END IF;

  IF EXISTS (SELECT 1 FROM admissions.decisions WHERE application_id = p_application_id) THEN
    RAISE EXCEPTION 'The application has already been decided'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_already_decided';
  END IF;

  IF p_decision = 'admitted' AND v_app.entry_level <> 'beginner' THEN
    IF p_programme_lead_signoff_by IS NULL THEN
      RAISE EXCEPTION 'A direct entry needs the Programme Lead sign-off'
        USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_direct_entry_signoff';
    END IF;
    IF NOT admissions.user_has_role(p_programme_lead_signoff_by, 'ProgrammeLead', 'ProgrammeFamily', v_app.family_id) THEN
      RAISE EXCEPTION 'The sign-off must come from a Programme Lead for this family'
        USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_direct_entry_role';
    END IF;
  END IF;

  IF p_decision = 'admitted' THEN
    v_seat := academic.allocate_seat(v_app.applicant_id, v_app.level_run_id);
    IF v_seat IS NULL THEN
      v_final := 'waitlisted';
    END IF;
  ELSIF p_decision = 'waitlisted' THEN
    INSERT INTO academic.waitlist (level_run_id, student_id, priority)
    VALUES (v_app.level_run_id, v_app.applicant_id,
      academic.seat_priority(v_app.applicant_id, v_app.level_run_id))
    ON CONFLICT (level_run_id, student_id) DO NOTHING;
  END IF;

  INSERT INTO admissions.decisions (
    application_id, applicant_id, decision, decided_by, reason, programme_lead_signoff_by
  ) VALUES (
    p_application_id, v_app.applicant_id, v_final, auth.uid(), p_reason, p_programme_lead_signoff_by
  );

  UPDATE admissions.applications
  SET status = CASE v_final
        WHEN 'admitted' THEN 'admitted'::admissions.application_status
        WHEN 'waitlisted' THEN 'waitlisted'::admissions.application_status
        ELSE 'rejected'::admissions.application_status
      END,
      updated_at = now()
  WHERE id = p_application_id;

  IF v_final = 'admitted' THEN
    SELECT * INTO v_run FROM academic.level_runs WHERE id = v_app.level_run_id;

    SELECT COALESCE(jsonb_object_agg(week_no::text, starts_on), '{}'::jsonb)
    INTO v_milestones
    FROM academic.run_weeks
    WHERE level_run_id = v_app.level_run_id;

    v_terms := COALESCE(platform.settings_get('admissions.offer.terms_version') #>> '{}', 'v1');
    v_weekly := admissions.setting_numeric('weekly_hours_cap', 10);
    v_expires := now() + (admissions.setting_int('admissions.offer.expiry_days', 7) || ' days')::interval;
    v_refund := jsonb_build_object(
      'before_start', platform.settings_get('refund.band.100_days_before'),
      'first_two_weeks', platform.settings_get('refund.band.50_first_two_weeks'),
      'after', 0
    );

    INSERT INTO admissions.offers (
      application_id, applicant_id, sent_at, expires_at, terms_version,
      weekly_effort_hours, milestone_dates, refund_bands,
      postponement_terms, consolidation_terms, readiness_link
    ) VALUES (
      p_application_id, v_app.applicant_id, now(), v_expires, v_terms,
      v_weekly, v_milestones, v_refund,
      COALESCE(platform.settings_get('admissions.offer.postponement_terms') #>> '{}', ''),
      COALESCE(platform.settings_get('admissions.offer.consolidation_terms') #>> '{}', ''),
      COALESCE(platform.settings_get('admissions.offer.readiness_link') #>> '{}', '/admission/readiness')
    ) RETURNING id INTO v_offer_id;

    INSERT INTO platform.outbox (event_type, payload)
    VALUES ('admission.offer.sent', jsonb_build_object(
      'offer_id', v_offer_id, 'application_id', p_application_id, 'applicant_id', v_app.applicant_id
    ));
  END IF;

  INSERT INTO platform.outbox (event_type, payload)
  VALUES ('admission.decision.made', jsonb_build_object(
    'application_id', p_application_id, 'decision', v_final, 'decided_by', auth.uid()
  ));

  PERFORM core.audit('APPLICATION_DECIDED', 'admissions.decisions', p_application_id, NULL,
    jsonb_build_object('decision', v_final, 'reason', p_reason));
END;
$$;

CREATE OR REPLACE FUNCTION admissions.accept_offer(p_offer_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_offer admissions.offers;
  v_app admissions.applications;
  v_run academic.level_runs;
BEGIN
  SELECT * INTO v_offer
  FROM admissions.offers
  WHERE id = p_offer_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Offer % not found', p_offer_id;
  END IF;

  SELECT * INTO v_app FROM admissions.applications WHERE id = v_offer.application_id;

  IF auth.uid() IS NOT NULL AND v_app.applicant_id <> auth.uid() THEN
    RAISE EXCEPTION 'An applicant may only accept their own offer'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  IF v_offer.accepted_at IS NOT NULL THEN
    RETURN;
  END IF;

  IF v_offer.expires_at < now() THEN
    RAISE EXCEPTION 'The offer has expired'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_offer_expired';
  END IF;

  SELECT * INTO v_run FROM academic.level_runs WHERE id = v_app.level_run_id;

  UPDATE admissions.offers SET accepted_at = now() WHERE id = p_offer_id;

  INSERT INTO academic.commitments (student_id, intake_id, family_id, kind)
  VALUES (v_app.applicant_id, v_run.intake_id, v_app.family_id, 'accepted_offer')
  ON CONFLICT (student_id, intake_id, family_id, kind) DO NOTHING;

  INSERT INTO platform.outbox (event_type, payload)
  VALUES ('admission.offer.accepted', jsonb_build_object(
    'offer_id', p_offer_id, 'applicant_id', v_app.applicant_id
  ));
END;
$$;

CREATE OR REPLACE FUNCTION admissions.has_active_enrolment(p_student_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT EXISTS (
    SELECT 1 FROM admissions.enrolments
    WHERE student_id = p_student_id AND status = 'active'
  );
$$;

CREATE OR REPLACE FUNCTION admissions.finalise_enrolment(
  p_application_id uuid,
  p_first_installment_paid_at timestamptz,
  p_payment_ref text DEFAULT NULL,
  p_quote_id uuid DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_app admissions.applications;
  v_offer admissions.offers;
  v_dec admissions.decisions;
  v_run academic.level_runs;
  v_programme_id uuid;
  v_enrol_id uuid;
  v_number text;
  v_seat uuid;
  v_readmit admissions.readmission_cases;
  v_level academic.level;
BEGIN
  IF auth.uid() IS NOT NULL
     AND NOT (core.has_role('FinanceOfficer') OR core.has_role('AdmissionOfficer') OR core.has_role('SystemAdmin')) THEN
    RAISE EXCEPTION 'Only Finance or Admissions can finalise an enrolment'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  SELECT id INTO v_enrol_id FROM admissions.enrolments WHERE application_id = p_application_id;
  IF v_enrol_id IS NOT NULL THEN
    RETURN v_enrol_id;
  END IF;

  SELECT * INTO v_app
  FROM admissions.applications
  WHERE id = p_application_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Application % not found', p_application_id;
  END IF;

  SELECT * INTO v_offer
  FROM admissions.offers
  WHERE application_id = p_application_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'The application has no offer';
  END IF;

  IF v_app.status <> 'admitted' THEN
    RAISE EXCEPTION 'The application is not admitted'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_not_admitted';
  END IF;

  IF v_offer.accepted_at IS NULL THEN
    RAISE EXCEPTION 'The offer has not been accepted'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_offer_not_accepted';
  END IF;

  IF p_first_installment_paid_at IS NULL THEN
    RAISE EXCEPTION 'The first instalment is not paid'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_first_installment';
  END IF;

  IF v_app.country_code IS NULL OR NOT admissions.country_allowed(v_app.country_code) THEN
    RAISE EXCEPTION 'Paid enrolment is not open in this country'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_country_blocked';
  END IF;

  IF admissions.has_active_enrolment(v_app.applicant_id) THEN
    RAISE EXCEPTION 'The student already has an active programme'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_one_programme';
  END IF;

  SELECT * INTO v_run FROM academic.level_runs WHERE id = v_app.level_run_id;
  SELECT programme_id INTO v_programme_id FROM academic.cohorts WHERE id = v_run.cohort_id;

  PERFORM admissions.issue_student_id(v_app.applicant_id);

  INSERT INTO admissions.enrolments (
    student_id, application_id, offer_id, programme_id, family_id, level_run_id,
    status, first_installment_paid_at, payment_ref, quote_id
  ) VALUES (
    v_app.applicant_id, p_application_id, v_offer.id, v_programme_id, v_app.family_id,
    v_app.level_run_id, 'active', p_first_installment_paid_at, p_payment_ref, p_quote_id
  ) RETURNING id INTO v_enrol_id;

  SELECT * INTO v_dec FROM admissions.decisions WHERE application_id = p_application_id;

  IF v_app.entry_level <> 'beginner' THEN
    INSERT INTO admissions.advanced_standing (
      enrolment_id, student_id, programme_id, level, basis, approved_by
    )
    SELECT v_enrol_id, v_app.applicant_id, v_programme_id, l.level,
           'direct_entry_evidence', COALESCE(v_dec.programme_lead_signoff_by, auth.uid())
    FROM (VALUES ('beginner'::academic.level), ('intermediate'::academic.level), ('advanced'::academic.level)) AS l(level)
    WHERE academic.level_order_of(l.level) < academic.level_order_of(v_app.entry_level)
    ON CONFLICT (enrolment_id, level) DO NOTHING;
  END IF;

  SELECT * INTO v_readmit
  FROM admissions.readmission_cases
  WHERE person_id = v_app.applicant_id AND status = 'approved'
  ORDER BY decided_at DESC NULLS LAST
  LIMIT 1;

  IF FOUND THEN
    FOREACH v_level IN ARRAY v_readmit.credited_levels LOOP
      INSERT INTO admissions.advanced_standing (
        enrolment_id, student_id, programme_id, level, basis, approved_by
      ) VALUES (
        v_enrol_id, v_app.applicant_id, v_programme_id, v_level,
        'readmission_credit', COALESCE(v_readmit.decided_by, auth.uid())
      )
      ON CONFLICT (enrolment_id, level) DO NOTHING;
    END LOOP;
  END IF;

  v_number := admissions.issue_admission_number(v_enrol_id);

  INSERT INTO academic.commitments (student_id, intake_id, family_id, kind)
  VALUES (v_app.applicant_id, v_run.intake_id, v_app.family_id, 'paid_installment')
  ON CONFLICT (student_id, intake_id, family_id, kind) DO NOTHING;

  INSERT INTO academic.student_level_progress (
    student_id, programme_id, family_id, level, attempt_number, level_run_id, status, access
  ) VALUES (
    v_app.applicant_id, v_programme_id, v_app.family_id, v_app.entry_level, 1,
    v_app.level_run_id, 'active', 'fee_cleared'
  )
  ON CONFLICT (student_id, programme_id, level, attempt_number) DO UPDATE
    SET level_run_id = EXCLUDED.level_run_id,
        status = 'active',
        access = 'fee_cleared',
        updated_at = now();

  v_seat := academic.allocate_seat(v_app.applicant_id, v_app.level_run_id);
  IF v_seat IS NULL THEN
    RAISE EXCEPTION 'The run is full'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_run_full';
  END IF;

  UPDATE academic.student_level_progress
  SET section_id = (SELECT section_id FROM academic.seat_allocations WHERE id = v_seat),
      updated_at = now()
  WHERE student_id = v_app.applicant_id
    AND programme_id = v_programme_id
    AND level = v_app.entry_level
    AND attempt_number = 1;

  UPDATE admissions.leads
  SET stage = 'enrolled', updated_at = now()
  WHERE id = v_app.lead_id;

  INSERT INTO platform.outbox (event_type, payload)
  VALUES ('admission.enrolment.finalised', jsonb_build_object(
    'enrolment_id', v_enrol_id, 'student_id', v_app.applicant_id, 'admission_number', v_number
  ));
  INSERT INTO platform.outbox (event_type, payload)
  VALUES ('finance.price_lock', jsonb_build_object(
    'enrolment_id', v_enrol_id, 'student_id', v_app.applicant_id
  ));

  PERFORM core.audit('ENROLMENT_FINALISED', 'admissions.enrolments', v_enrol_id, NULL,
    jsonb_build_object('admission_number', v_number));

  RETURN v_enrol_id;
END;
$$;


-- ============================================================
-- CF2: CHANGE OF FAMILY
-- ============================================================
CREATE OR REPLACE FUNCTION admissions.request_family_change(
  p_enrolment_id uuid,
  p_to_family_id uuid,
  p_equivalence_confirmed_by uuid DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_enrol admissions.enrolments;
  v_run academic.level_runs;
  v_new_run academic.level_runs;
  v_seat uuid;
  v_change_id uuid;
  v_programme_id uuid;
BEGIN
  SELECT * INTO v_enrol
  FROM admissions.enrolments
  WHERE id = p_enrolment_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Enrolment % not found', p_enrolment_id;
  END IF;

  IF auth.uid() IS NOT NULL
     AND v_enrol.student_id <> auth.uid()
     AND NOT (core.has_role('Registrar') OR core.has_role('AdmissionOfficer') OR core.has_role('AcademicDirector')) THEN
    RAISE EXCEPTION 'Not allowed to request a family change for this enrolment'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  IF v_enrol.status <> 'active' THEN
    RAISE EXCEPTION 'The enrolment is not active'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_enrolment_active';
  END IF;

  SELECT * INTO v_run FROM academic.level_runs WHERE id = v_enrol.level_run_id;

  IF CURRENT_DATE < v_run.starts_on THEN
    IF EXISTS (
      SELECT 1 FROM admissions.family_changes
      WHERE enrolment_id = p_enrolment_id
        AND kind = 'before_start'
        AND status IN ('requested', 'approved', 'applied')
    ) THEN
      RAISE EXCEPTION 'A before-start family change has already been used'
        USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_family_change_once';
    END IF;

    SELECT * INTO v_new_run
    FROM academic.level_runs
    WHERE family_id = p_to_family_id
      AND level = v_run.level
      AND starts_on >= CURRENT_DATE
      AND status NOT IN ('consolidated', 'postponed', 'completed')
    ORDER BY starts_on
    LIMIT 1;

    IF NOT FOUND THEN
      RAISE EXCEPTION 'The receiving family has no open run at this level'
        USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_receiving_run';
    END IF;

    v_seat := academic.allocate_seat(v_enrol.student_id, v_new_run.id);
    IF v_seat IS NULL THEN
      RAISE EXCEPTION 'The receiving run is full'
        USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_receiving_full';
    END IF;

    SELECT programme_id INTO v_programme_id FROM academic.cohorts WHERE id = v_new_run.cohort_id;

    INSERT INTO admissions.family_changes (
      enrolment_id, student_id, kind, from_family_id, to_family_id,
      no_cost, fee_settlement_required, status, requested_by, decided_by, decided_at
    ) VALUES (
      p_enrolment_id, v_enrol.student_id, 'before_start', v_enrol.family_id, p_to_family_id,
      true, false, 'approved', auth.uid(), auth.uid(), now()
    ) RETURNING id INTO v_change_id;

    PERFORM academic.release_seat(v_enrol.student_id, v_enrol.level_run_id);

    UPDATE admissions.enrolments
    SET family_id = p_to_family_id,
        level_run_id = v_new_run.id,
        programme_id = v_programme_id,
        updated_at = now()
    WHERE id = p_enrolment_id;

    UPDATE academic.student_level_progress
    SET family_id = p_to_family_id,
        level_run_id = v_new_run.id,
        section_id = (SELECT section_id FROM academic.seat_allocations WHERE id = v_seat),
        updated_at = now()
    WHERE student_id = v_enrol.student_id
      AND programme_id = v_enrol.programme_id
      AND level = v_run.level
      AND attempt_number = 1;

    IF v_enrol.admission_number IS NOT NULL THEN
      PERFORM admissions.supersede_admission_number(
        v_enrol.student_id, p_to_family_id, EXTRACT(YEAR FROM v_enrol.finalised_at)::int
      );
    END IF;

    INSERT INTO platform.outbox (event_type, payload)
    VALUES ('admission.family_change.approved', jsonb_build_object(
      'change_id', v_change_id, 'enrolment_id', p_enrolment_id,
      'kind', 'before_start', 'to_family_id', p_to_family_id, 'no_cost', true
    ));
  ELSE
    IF p_equivalence_confirmed_by IS NULL THEN
      RAISE EXCEPTION 'The receiving Programme Lead must confirm equivalence'
        USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_equivalence';
    END IF;

    IF NOT admissions.user_has_role(
      p_equivalence_confirmed_by, 'ProgrammeLead', 'ProgrammeFamily', p_to_family_id
    ) THEN
      RAISE EXCEPTION 'The confirmation must come from the receiving Programme Lead'
        USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_equivalence_role';
    END IF;

    IF v_run.ends_on IS NULL OR v_run.ends_on >= CURRENT_DATE THEN
      RAISE EXCEPTION 'A family change after the start is only allowed between levels'
        USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_between_levels';
    END IF;

    IF EXISTS (
      SELECT 1 FROM admissions.family_changes
      WHERE enrolment_id = p_enrolment_id
        AND kind = 'between_levels'
        AND status IN ('requested', 'approved', 'applied')
    ) THEN
      RAISE EXCEPTION 'A between-levels family change has already been used'
        USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_family_change_once';
    END IF;

    INSERT INTO admissions.family_changes (
      enrolment_id, student_id, kind, from_family_id, to_family_id,
      equivalence_confirmed_by, no_cost, fee_settlement_required, status,
      requested_by, decided_by, decided_at
    ) VALUES (
      p_enrolment_id, v_enrol.student_id, 'between_levels', v_enrol.family_id, p_to_family_id,
      p_equivalence_confirmed_by, false, true, 'approved',
      auth.uid(), auth.uid(), now()
    ) RETURNING id INTO v_change_id;

    INSERT INTO platform.outbox (event_type, payload)
    VALUES ('admission.family_change.approved', jsonb_build_object(
      'change_id', v_change_id, 'enrolment_id', p_enrolment_id,
      'kind', 'between_levels', 'to_family_id', p_to_family_id
    ));
  END IF;

  PERFORM core.audit('FAMILY_CHANGE', 'admissions.family_changes', v_change_id, NULL,
    jsonb_build_object('enrolment_id', p_enrolment_id, 'to_family_id', p_to_family_id));

  RETURN v_change_id;
END;
$$;

-- ============================================================
-- CF2: LEAVE
-- ============================================================
CREATE OR REPLACE FUNCTION admissions.request_leave(
  p_enrolment_id uuid,
  p_reason text,
  p_evidence_path text DEFAULT NULL,
  p_starts_on date DEFAULT CURRENT_DATE
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_enrol admissions.enrolments;
  v_run academic.level_runs;
  v_week int;
  v_used int := 0;
  v_max int;
  v_voided boolean;
  v_credit_until date;
  v_id uuid;
BEGIN
  SELECT * INTO v_enrol
  FROM admissions.enrolments
  WHERE id = p_enrolment_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Enrolment % not found', p_enrolment_id;
  END IF;

  IF auth.uid() IS NOT NULL
     AND v_enrol.student_id <> auth.uid()
     AND NOT (core.has_role('Registrar') OR core.has_role('AcademicDirector')) THEN
    RAISE EXCEPTION 'Not allowed to request leave for this enrolment'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  IF v_enrol.status <> 'active' THEN
    RAISE EXCEPTION 'The enrolment is not active'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_enrolment_active';
  END IF;

  SELECT * INTO v_run FROM academic.level_runs WHERE id = v_enrol.level_run_id;
  v_week := GREATEST(1, FLOOR((p_starts_on - v_run.starts_on) / 7.0)::int + 1);
  v_max := admissions.setting_int('admissions.leave.max_runs', 2);

  SELECT COALESCE(SUM(lc.runs_requested), 0) INTO v_used
  FROM admissions.leave_cases lc
  JOIN admissions.enrolments e ON e.id = lc.enrolment_id
  WHERE e.student_id = v_enrol.student_id
    AND e.programme_id = v_enrol.programme_id
    AND lc.status IN ('requested', 'approved', 'returned');

  IF v_used + 1 > v_max THEN
    RAISE EXCEPTION 'The leave limit for this programme has been reached'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_leave_limit';
  END IF;

  v_voided := v_week < admissions.setting_int('admissions.leave.void_before_week', 8);
  v_credit_until := (p_starts_on + (admissions.setting_int('admissions.leave.price_lock_months', 12) || ' months')::interval)::date;

  INSERT INTO admissions.leave_cases (
    enrolment_id, student_id, reason, evidence_path, starts_on,
    runs_requested, max_runs, voided_level_attempt, requires_cf1,
    credit_held_until, status
  ) VALUES (
    p_enrolment_id, v_enrol.student_id, p_reason, p_evidence_path, p_starts_on,
    1, v_max, v_voided, NOT v_voided,
    v_credit_until, 'requested'
  ) RETURNING id INTO v_id;

  INSERT INTO platform.outbox (event_type, payload)
  VALUES ('admission.leave.requested', jsonb_build_object(
    'case_id', v_id, 'enrolment_id', p_enrolment_id, 'voided_attempt', v_voided
  ));
  INSERT INTO platform.outbox (event_type, payload)
  VALUES ('finance.leave_hold', jsonb_build_object(
    'case_id', v_id, 'enrolment_id', p_enrolment_id, 'until', v_credit_until
  ));

  RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION admissions.decide_leave(
  p_case_id uuid,
  p_decision text,
  p_programme_lead_id uuid,
  p_reason text DEFAULT NULL
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_case admissions.leave_cases;
  v_family uuid;
  v_run uuid;
BEGIN
  IF auth.uid() IS NOT NULL AND NOT (core.has_role('Registrar') OR core.has_role('AcademicDirector')) THEN
    RAISE EXCEPTION 'Only the Registrar can decide leave'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  SELECT * INTO v_case FROM admissions.leave_cases WHERE id = p_case_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Leave case % not found', p_case_id;
  END IF;

  IF v_case.status <> 'requested' THEN
    RAISE EXCEPTION 'The leave case has already been decided'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_leave_decided';
  END IF;

  IF p_decision NOT IN ('approved', 'refused', 'withdrawn') THEN
    RAISE EXCEPTION 'Invalid leave decision';
  END IF;

  SELECT family_id, level_run_id INTO v_family, v_run
  FROM admissions.enrolments WHERE id = v_case.enrolment_id;

  IF p_decision = 'approved' AND (
    p_programme_lead_id IS NULL
    OR NOT admissions.user_has_role(p_programme_lead_id, 'ProgrammeLead', 'ProgrammeFamily', v_family)
  ) THEN
    RAISE EXCEPTION 'The Programme Lead for this family must decide with the Registrar'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_leave_programme_lead';
  END IF;

  UPDATE admissions.leave_cases
  SET status = p_decision::admissions.leave_status,
      decided_by = auth.uid(),
      programme_lead_id = p_programme_lead_id,
      decided_at = now(),
      reason = COALESCE(p_reason, reason)
  WHERE id = p_case_id;

  IF p_decision = 'approved' AND v_case.voided_level_attempt THEN
    UPDATE academic.student_level_progress
    SET status = 'waiting_for_next_run', updated_at = now()
    WHERE student_id = v_case.student_id
      AND level_run_id = v_run
      AND attempt_number = 1;
  END IF;

  INSERT INTO platform.outbox (event_type, payload)
  VALUES ('admission.leave.' || p_decision, jsonb_build_object(
    'case_id', p_case_id, 'enrolment_id', v_case.enrolment_id
  ));

  PERFORM core.audit('LEAVE_DECIDED', 'admissions.leave_cases', p_case_id, NULL,
    jsonb_build_object('decision', p_decision));
END;
$$;

CREATE OR REPLACE FUNCTION admissions.return_from_leave(
  p_case_id uuid,
  p_return_run_id uuid DEFAULT NULL
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_case admissions.leave_cases;
  v_old_run uuid;
BEGIN
  IF auth.uid() IS NOT NULL
     AND NOT (core.has_role('Registrar') OR core.has_role('AcademicDirector'))
     AND NOT EXISTS (
       SELECT 1 FROM admissions.leave_cases lc
       WHERE lc.id = p_case_id AND lc.student_id = auth.uid()
     ) THEN
    RAISE EXCEPTION 'Not allowed to return this leave case'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  SELECT * INTO v_case FROM admissions.leave_cases WHERE id = p_case_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Leave case % not found', p_case_id;
  END IF;

  IF v_case.status <> 'approved' THEN
    RAISE EXCEPTION 'Only an approved leave can be returned from'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_leave_status';
  END IF;

  SELECT level_run_id INTO v_old_run
  FROM admissions.enrolments WHERE id = v_case.enrolment_id;

  UPDATE admissions.leave_cases
  SET status = 'returned', returned_on = CURRENT_DATE
  WHERE id = p_case_id;

  IF p_return_run_id IS NOT NULL THEN
    UPDATE admissions.enrolments
    SET level_run_id = p_return_run_id, updated_at = now()
    WHERE id = v_case.enrolment_id;

    UPDATE academic.student_level_progress
    SET level_run_id = p_return_run_id, status = 'active', access = 'restricted', updated_at = now()
    WHERE student_id = v_case.student_id
      AND level_run_id = v_old_run
      AND attempt_number = 1;
  END IF;

  INSERT INTO platform.outbox (event_type, payload)
  VALUES ('admission.leave.returned', jsonb_build_object(
    'case_id', p_case_id, 'enrolment_id', v_case.enrolment_id
  ));
  INSERT INTO platform.outbox (event_type, payload)
  VALUES ('finance.instalment_required', jsonb_build_object(
    'case_id', p_case_id, 'enrolment_id', v_case.enrolment_id
  ));
END;
$$;

-- ============================================================
-- CF2: READMISSION
-- ============================================================
CREATE OR REPLACE FUNCTION admissions.request_readmission(
  p_person_id uuid,
  p_new_family_id uuid,
  p_basis admissions.readmission_basis,
  p_previous_enrolment_id uuid DEFAULT NULL,
  p_panel_recommendation_id uuid DEFAULT NULL,
  p_academic_director_decision_by uuid DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_prev admissions.enrolments;
  v_credited academic.level[] := '{}'::academic.level[];
  v_id uuid;
BEGIN
  IF auth.uid() IS NOT NULL
     AND p_person_id <> auth.uid()
     AND NOT (core.has_role('AdmissionOfficer') OR core.has_role('Registrar') OR core.has_role('AcademicDirector')) THEN
    RAISE EXCEPTION 'Not allowed to request readmission for this person'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  IF p_previous_enrolment_id IS NOT NULL THEN
    SELECT * INTO v_prev FROM admissions.enrolments WHERE id = p_previous_enrolment_id;
  END IF;

  IF v_prev.id IS NULL THEN
    SELECT * INTO v_prev
    FROM admissions.enrolments
    WHERE student_id = p_person_id
    ORDER BY finalised_at DESC
    LIMIT 1;
  END IF;

  IF p_basis = 'expelled'::admissions.readmission_basis THEN
    IF p_panel_recommendation_id IS NULL OR p_academic_director_decision_by IS NULL THEN
      RAISE EXCEPTION 'An expelled person needs an Appeals Panel recommendation and the Academic Director''s decision'
        USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_expelled_readmission';
    END IF;

    IF NOT EXISTS (
      SELECT 1 FROM core.panels
      WHERE id = p_panel_recommendation_id
        AND panel_type = 'appeals'
        AND status = 'decided'
    ) THEN
      RAISE EXCEPTION 'The Appeals Panel recommendation is not decided'
        USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_panel_decision';
    END IF;

    IF NOT EXISTS (
      SELECT 1 FROM core.role_assignments
      WHERE user_id = p_academic_director_decision_by
        AND role_type = 'AcademicDirector'
        AND status = 'active'
    ) THEN
      RAISE EXCEPTION 'The Academic Director must decide an expelled readmission'
        USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_ad_decision';
    END IF;
  END IF;

  IF v_prev.id IS NOT NULL THEN
    SELECT COALESCE(array_agg(DISTINCT p.level), '{}'::academic.level[])
    INTO v_credited
    FROM academic.student_level_progress p
    WHERE p.student_id = p_person_id
      AND p.result = 'passed'
      AND p.updated_at >= now() - (admissions.setting_int('admissions.readmission.credit_months', 24) || ' months')::interval
      AND (
        p.family_id = v_prev.family_id
        OR EXISTS (
          SELECT 1 FROM academic.nearest_family_map m
          WHERE (m.family_id = v_prev.family_id AND m.receiving_family_id = p_new_family_id)
             OR (m.family_id = p_new_family_id AND m.receiving_family_id = v_prev.family_id)
        )
      );
  END IF;

  INSERT INTO admissions.readmission_cases (
    person_id, previous_enrolment_id, new_family_id, basis, credited_levels,
    panel_recommendation_id, academic_director_decision_by, status
  ) VALUES (
    p_person_id, v_prev.id, p_new_family_id, p_basis, v_credited,
    p_panel_recommendation_id, p_academic_director_decision_by, 'requested'
  ) RETURNING id INTO v_id;

  INSERT INTO platform.outbox (event_type, payload)
  VALUES ('admission.readmission.requested', jsonb_build_object(
    'case_id', v_id, 'person_id', p_person_id, 'credited_levels', v_credited
  ));

  RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION admissions.decide_readmission(
  p_case_id uuid,
  p_decision text,
  p_reason text DEFAULT NULL
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF auth.uid() IS NOT NULL
     AND NOT (core.has_role('AdmissionOfficer') OR core.has_role('Registrar') OR core.has_role('AcademicDirector')) THEN
    RAISE EXCEPTION 'Only Admissions or the Registrar can decide readmission'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  IF p_decision NOT IN ('approved', 'rejected') THEN
    RAISE EXCEPTION 'Invalid readmission decision';
  END IF;

  UPDATE admissions.readmission_cases
  SET status = p_decision::admissions.readmission_status,
      decided_by = auth.uid(),
      decided_at = now(),
      reason = p_reason
  WHERE id = p_case_id AND status = 'requested';

  IF NOT FOUND THEN
    RAISE EXCEPTION 'The readmission case is not awaiting a decision'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_readmission_status';
  END IF;

  INSERT INTO platform.outbox (event_type, payload)
  VALUES ('admission.readmission.' || p_decision, jsonb_build_object('case_id', p_case_id));

  PERFORM core.audit('READMISSION_DECIDED', 'admissions.readmission_cases', p_case_id, NULL,
    jsonb_build_object('decision', p_decision));
END;
$$;

-- ============================================================
-- READINESS (CF9)
-- ============================================================
CREATE OR REPLACE FUNCTION admissions.readiness_check(p_checks jsonb)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_browser text := lower(COALESCE(p_checks ->> 'browser', ''));
  v_os text := lower(COALESCE(p_checks ->> 'os', ''));
  v_memory numeric := COALESCE((p_checks ->> 'memory_mb')::numeric, 0);
  v_speed numeric := COALESCE((p_checks ->> 'speed_mbps')::numeric, 0);
  v_width int := COALESCE((p_checks ->> 'screen_width')::int, 0);
  v_height int := COALESCE((p_checks ->> 'screen_height')::int, 0);
  v_camera boolean := COALESCE((p_checks ->> 'camera')::boolean, false);
  v_microphone boolean := COALESCE((p_checks ->> 'microphone')::boolean, false);
  v_browsers jsonb := COALESCE(platform.settings_get('admissions.readiness.browsers'), '[]'::jsonb);
  v_oses jsonb := COALESCE(platform.settings_get('admissions.readiness.oses'), '[]'::jsonb);
  v_advice text[] := '{}'::text[];
  v_passed boolean := true;
BEGIN
  IF NOT (v_browsers ? v_browser) THEN
    v_passed := false;
    v_advice := array_append(v_advice, 'Use a supported browser.');
  END IF;

  IF NOT (v_oses ? v_os) THEN
    v_passed := false;
    v_advice := array_append(v_advice, 'Use a supported operating system.');
  END IF;

  IF v_memory < admissions.setting_int('admissions.readiness.min_memory_mb', 2048) THEN
    v_passed := false;
    v_advice := array_append(v_advice, 'At least 2 GB of memory is recommended.');
  END IF;

  IF v_speed < admissions.setting_numeric('admissions.readiness.min_speed_mbps', 2) THEN
    v_passed := false;
    v_advice := array_append(v_advice, 'A connection of at least 2 Mbps is recommended.');
  END IF;

  IF v_width < admissions.setting_int('admissions.readiness.min_screen_width', 1024)
     OR v_height < admissions.setting_int('admissions.readiness.min_screen_height', 600) THEN
    v_passed := false;
    v_advice := array_append(v_advice, 'Use a larger screen.');
  END IF;

  IF NOT v_camera THEN
    v_passed := false;
    v_advice := array_append(v_advice, 'A camera is needed for proctored assessments.');
  END IF;

  IF NOT v_microphone THEN
    v_passed := false;
    v_advice := array_append(v_advice, 'A microphone is needed for proctored assessments.');
  END IF;

  RETURN jsonb_build_object('passed', v_passed, 'advice', to_jsonb(v_advice), 'checks', p_checks);
END;
$$;

CREATE OR REPLACE FUNCTION admissions.store_readiness(
  p_person_ref text,
  p_user_id uuid,
  p_checks jsonb,
  p_consent boolean
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_result jsonb;
  v_id uuid;
BEGIN
  IF NOT p_consent THEN
    RETURN NULL;
  END IF;

  v_result := admissions.readiness_check(p_checks);

  INSERT INTO admissions.readiness_results (
    person_ref, user_id, checks, passed, consent_to_store
  ) VALUES (
    p_person_ref, p_user_id, p_checks, (v_result ->> 'passed')::boolean, true
  ) RETURNING id INTO v_id;

  RETURN v_id;
END;
$$;

-- ============================================================
-- SPONSORS (CF10)
-- ============================================================
CREATE OR REPLACE FUNCTION admissions.create_sponsor(
  p_name text,
  p_kind admissions.sponsor_kind,
  p_contact_email text,
  p_user_id uuid DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_id uuid;
BEGIN
  IF auth.uid() IS NOT NULL AND NOT (core.has_role('AdmissionOfficer') OR core.has_role('AcademicDirector')) THEN
    RAISE EXCEPTION 'Only the Admission Officer can create a sponsor'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  INSERT INTO admissions.sponsors (name, kind, contact_email, user_id, created_by)
  VALUES (p_name, p_kind, lower(p_contact_email), p_user_id, auth.uid())
  RETURNING id INTO v_id;

  INSERT INTO platform.outbox (event_type, payload)
  VALUES ('sponsor.created', jsonb_build_object('sponsor_id', v_id, 'name', p_name));

  RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION admissions.create_sponsor_seats(
  p_sponsor_id uuid,
  p_family_id uuid,
  p_intake_id uuid,
  p_seats int
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_committed int := 0;
  v_existing int := 0;
  v_cap int;
  v_id uuid;
BEGIN
  IF auth.uid() IS NOT NULL
     AND NOT (core.has_role('AdmissionOfficer') OR core.has_role('AcademicDirector') OR core.has_role('FinanceOfficer')) THEN
    RAISE EXCEPTION 'Only Admissions or Finance can create sponsor seats'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  IF p_seats IS NULL OR p_seats <= 0 THEN
    RAISE EXCEPTION 'A sponsor seat block needs at least one seat';
  END IF;

  v_cap := admissions.setting_int('cap.hard_per_programme', 30);
  v_committed := COALESCE((
    SELECT committed_count FROM academic.count_committed(p_intake_id) WHERE family_id = p_family_id
  ), 0);
  v_existing := COALESCE((
    SELECT SUM(seats) FROM admissions.sponsor_seats
    WHERE family_id = p_family_id AND intake_id = p_intake_id AND status IN ('open', 'paid')
  ), 0);

  IF v_committed + v_existing + p_seats > v_cap THEN
    RAISE EXCEPTION 'The sponsor seats exceed the run cap'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_sponsor_cap';
  END IF;

  INSERT INTO admissions.sponsor_seats (sponsor_id, family_id, intake_id, seats, status)
  VALUES (p_sponsor_id, p_family_id, p_intake_id, p_seats, 'open')
  RETURNING id INTO v_id;

  INSERT INTO platform.outbox (event_type, payload)
  VALUES ('finance.sponsor_invoice.requested', jsonb_build_object(
    'sponsor_seat_id', v_id, 'seats', p_seats,
    'family_id', p_family_id, 'intake_id', p_intake_id
  ));

  RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION admissions.nominate_sponsor(
  p_sponsor_seat_id uuid,
  p_email text,
  p_expires_on date DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_seat admissions.sponsor_seats;
  v_count int;
  v_expires date;
  v_id uuid;
BEGIN
  IF auth.uid() IS NOT NULL AND NOT (core.has_role('AdmissionOfficer') OR core.has_role('AcademicDirector')) THEN
    RAISE EXCEPTION 'Only the Admission Officer can nominate a sponsor seat'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  SELECT * INTO v_seat FROM admissions.sponsor_seats WHERE id = p_sponsor_seat_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Sponsor seat block % not found', p_sponsor_seat_id;
  END IF;

  IF v_seat.status NOT IN ('open', 'paid') THEN
    RAISE EXCEPTION 'The sponsor seat block is closed';
  END IF;

  SELECT COUNT(*) INTO v_count
  FROM admissions.sponsor_nominations
  WHERE sponsor_seat_id = p_sponsor_seat_id AND status IN ('invited', 'accepted');

  IF v_count >= v_seat.seats THEN
    RAISE EXCEPTION 'The sponsor seat block is full'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_sponsor_full';
  END IF;

  v_expires := COALESCE(
    p_expires_on,
    CURRENT_DATE + admissions.setting_int('admissions.sponsor.nomination_expiry_days', 14)
  );

  INSERT INTO admissions.sponsor_nominations (sponsor_seat_id, email, expires_on, status)
  VALUES (p_sponsor_seat_id, lower(p_email), v_expires, 'invited')
  RETURNING id INTO v_id;

  INSERT INTO platform.outbox (event_type, payload)
  VALUES ('sponsor.invite', jsonb_build_object(
    'nomination_id', v_id, 'email', p_email, 'expires_on', v_expires
  ));

  RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION admissions.accept_sponsor_nomination(p_nomination_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_nom admissions.sponsor_nominations;
  v_seat admissions.sponsor_seats;
  v_email text;
BEGIN
  SELECT * INTO v_nom FROM admissions.sponsor_nominations WHERE id = p_nomination_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Nomination % not found', p_nomination_id;
  END IF;

  SELECT * INTO v_seat FROM admissions.sponsor_seats WHERE id = v_nom.sponsor_seat_id;
  SELECT email INTO v_email FROM auth.users WHERE id = auth.uid();

  IF auth.uid() IS NOT NULL AND (v_email IS NULL OR lower(v_email) <> lower(v_nom.email::text)) THEN
    RAISE EXCEPTION 'Only the nominated person can accept this seat'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  IF v_nom.status <> 'invited' THEN
    RAISE EXCEPTION 'The nomination is not open'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_nomination_status';
  END IF;

  IF v_nom.expires_on < CURRENT_DATE THEN
    RAISE EXCEPTION 'The nomination has expired'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_nomination_expired';
  END IF;

  UPDATE admissions.sponsor_nominations
  SET status = 'accepted', nominee_user_id = auth.uid(), accepted_at = now()
  WHERE id = p_nomination_id;

  INSERT INTO academic.commitments (student_id, intake_id, family_id, kind)
  VALUES (auth.uid(), v_seat.intake_id, v_seat.family_id, 'accepted_offer')
  ON CONFLICT (student_id, intake_id, family_id, kind) DO NOTHING;

  INSERT INTO platform.outbox (event_type, payload)
  VALUES ('sponsor.nomination.accepted', jsonb_build_object(
    'nomination_id', p_nomination_id, 'student_id', auth.uid()
  ));
END;
$$;

CREATE OR REPLACE FUNCTION admissions.job_expire_sponsor_nominations()
RETURNS int
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_count int;
BEGIN
  WITH expired AS (
    UPDATE admissions.sponsor_nominations
    SET status = 'expired'
    WHERE status = 'invited' AND expires_on < CURRENT_DATE
    RETURNING id, sponsor_seat_id, email
  )
  INSERT INTO platform.outbox (event_type, payload)
  SELECT 'sponsor.seat.released', jsonb_build_object(
    'nomination_id', id, 'sponsor_seat_id', sponsor_seat_id, 'email', email
  )
  FROM expired;

  GET DIAGNOSTICS v_count = ROW_COUNT;
  RETURN v_count;
END;
$$;

-- ============================================================
-- JOBS
-- ============================================================
CREATE OR REPLACE FUNCTION admissions.job_lead_reminders()
RETURNS int
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_count int := 0;
BEGIN
  WITH due AS (
    SELECT DISTINCT l.id AS lead_id
    FROM admissions.leads l
    JOIN admissions.applications a ON a.applicant_id = l.auth_user_id AND a.status = 'draft'
    WHERE a.created_at <= now() - (admissions.setting_int('admissions.reminder.first_days', 3) || ' days')::interval
      AND NOT EXISTS (
        SELECT 1 FROM admissions.lead_reminders r
        WHERE r.lead_id = l.id AND r.kind = 'saved_draft' AND r.reminder_no = 1
      )
  ), ins AS (
    INSERT INTO admissions.lead_reminders (lead_id, kind, reminder_no)
    SELECT lead_id, 'saved_draft', 1 FROM due
    RETURNING lead_id, reminder_no
  )
  INSERT INTO platform.outbox (event_type, payload)
  SELECT 'lead.reminder', jsonb_build_object('lead_id', lead_id, 'reminder_no', reminder_no)
  FROM ins;

  GET DIAGNOSTICS v_count = ROW_COUNT;

  WITH due AS (
    SELECT DISTINCT l.id AS lead_id
    FROM admissions.leads l
    JOIN admissions.applications a ON a.applicant_id = l.auth_user_id AND a.status = 'draft'
    WHERE a.created_at <= now() - (admissions.setting_int('admissions.reminder.second_days', 10) || ' days')::interval
      AND NOT EXISTS (
        SELECT 1 FROM admissions.lead_reminders r
        WHERE r.lead_id = l.id AND r.kind = 'saved_draft' AND r.reminder_no = 2
      )
  ), ins AS (
    INSERT INTO admissions.lead_reminders (lead_id, kind, reminder_no)
    SELECT lead_id, 'saved_draft', 2 FROM due
    RETURNING lead_id, reminder_no
  )
  INSERT INTO platform.outbox (event_type, payload)
  SELECT 'lead.reminder', jsonb_build_object('lead_id', lead_id, 'reminder_no', reminder_no)
  FROM ins;

  RETURN v_count;
END;
$$;

-- ============================================================
-- COUNTRY RULES (D78)
-- ============================================================
CREATE OR REPLACE FUNCTION admissions.set_country_rule(
  p_country_code char(2),
  p_paid_sales_allowed boolean,
  p_reason text
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF auth.uid() IS NOT NULL AND NOT (core.has_role('FinanceOfficer') OR core.has_role('SystemAdmin')) THEN
    RAISE EXCEPTION 'Only the Finance Officer can change the country allow-list'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  INSERT INTO admissions.country_rules (country_code, paid_sales_allowed, reason, effective_from, updated_by)
  VALUES (upper(p_country_code), p_paid_sales_allowed, p_reason, now(), auth.uid())
  ON CONFLICT (country_code) DO UPDATE
    SET paid_sales_allowed = EXCLUDED.paid_sales_allowed,
        reason = EXCLUDED.reason,
        effective_from = EXCLUDED.effective_from,
        updated_by = EXCLUDED.updated_by,
        updated_at = now();

  PERFORM core.audit('COUNTRY_RULE_CHANGED', 'admissions.country_rules', NULL, NULL,
    jsonb_build_object('country_code', upper(p_country_code),
                       'paid_sales_allowed', p_paid_sales_allowed, 'reason', p_reason));

  INSERT INTO platform.outbox (event_type, payload)
  VALUES ('admissions.country_rule.changed', jsonb_build_object(
    'country_code', upper(p_country_code), 'paid_sales_allowed', p_paid_sales_allowed
  ));
END;
$$;

-- Exempt levels are recorded in advanced_standing; counted levels are the rest.
CREATE OR REPLACE FUNCTION admissions.programme_levels(p_student_id uuid, p_programme_id uuid)
RETURNS TABLE (level academic.level, exempt boolean, counted boolean)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT l.level,
    EXISTS (
      SELECT 1 FROM admissions.advanced_standing a
      WHERE a.student_id = p_student_id
        AND a.programme_id = p_programme_id
        AND a.level = l.level
    ) AS exempt,
    NOT EXISTS (
      SELECT 1 FROM admissions.advanced_standing a
      WHERE a.student_id = p_student_id
        AND a.programme_id = p_programme_id
        AND a.level = l.level
    ) AS counted
  FROM (VALUES
    ('beginner'::academic.level),
    ('intermediate'::academic.level),
    ('advanced'::academic.level)
  ) AS l(level);
$$;



-- Direct entrants and readmitted students have advanced standing for the
-- levels they skip, so B's level-order check must accept that evidence.
CREATE OR REPLACE FUNCTION academic.enforce_progress_rules()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_passed boolean;
BEGIN
  IF NEW.level = 'intermediate' THEN
    SELECT EXISTS (
      SELECT 1 FROM academic.student_level_progress p
      WHERE p.student_id = NEW.student_id
        AND p.programme_id = NEW.programme_id
        AND p.level = 'beginner'
        AND p.result = 'passed'
    ) INTO v_passed;

    IF NOT v_passed THEN
      SELECT EXISTS (
        SELECT 1 FROM admissions.advanced_standing a
        WHERE a.student_id = NEW.student_id
          AND a.programme_id = NEW.programme_id
          AND a.level = 'beginner'
      ) INTO v_passed;
    END IF;

    IF NOT v_passed THEN
      RAISE EXCEPTION 'Cannot start Intermediate before passing Beginner'
        USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_level_order';
    END IF;
  ELSIF NEW.level = 'advanced' THEN
    SELECT EXISTS (
      SELECT 1 FROM academic.student_level_progress p
      WHERE p.student_id = NEW.student_id
        AND p.programme_id = NEW.programme_id
        AND p.level = 'intermediate'
        AND p.result = 'passed'
    ) INTO v_passed;

    IF NOT v_passed THEN
      SELECT EXISTS (
        SELECT 1 FROM admissions.advanced_standing a
        WHERE a.student_id = NEW.student_id
          AND a.programme_id = NEW.programme_id
          AND a.level = 'intermediate'
      ) INTO v_passed;
    END IF;

    IF NOT v_passed THEN
      RAISE EXCEPTION 'Cannot start Advanced before passing Intermediate'
        USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_level_order';
    END IF;
  END IF;

  IF NEW.attempt_number = 2 THEN
    SELECT EXISTS (
      SELECT 1 FROM academic.student_level_progress p
      WHERE p.student_id = NEW.student_id
        AND p.programme_id = NEW.programme_id
        AND p.level = NEW.level
        AND p.attempt_number = 1
        AND p.result = 'failed'
    ) INTO v_passed;

    IF NOT v_passed THEN
      RAISE EXCEPTION 'A second attempt requires a failed first attempt'
        USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_attempt_order';
    END IF;
  END IF;

  IF NEW.result = 'failed' THEN
    IF NEW.attempt_number = 1 THEN
      NEW.status := 'waiting_for_next_run';
      NEW.access := 'restricted';
    ELSE
      NEW.status := 'completed';
      NEW.access := 'restricted';
      INSERT INTO academic.programme_endings (student_id, programme_id, reason)
      VALUES (NEW.student_id, NEW.programme_id, 'second_failure')
      ON CONFLICT (student_id, programme_id) DO NOTHING;
    END IF;
  ELSIF NEW.result = 'passed' THEN
    NEW.status := 'active';
  END IF;

  NEW.updated_at := now();
  RETURN NEW;
END;
$$;

-- ============================================================
-- VALIDATION TRIGGERS
-- ============================================================
CREATE OR REPLACE FUNCTION admissions.check_document_file()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_scan jsonb;
BEGIN
  v_scan := admissions.scan_file(NEW.original_filename, NEW.mime_type, NEW.mime_type, NEW.size_bytes);
  IF NOT COALESCE((v_scan ->> 'accepted')::boolean, false) THEN
    RAISE EXCEPTION 'Document refused: %', COALESCE(v_scan ->> 'reason', 'invalid')
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_document';
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_document_file ON admissions.application_documents;
CREATE TRIGGER trg_document_file
  BEFORE INSERT ON admissions.application_documents
  FOR EACH ROW EXECUTE FUNCTION admissions.check_document_file();

CREATE OR REPLACE FUNCTION admissions.check_application_submit()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_required jsonb;
  v_group jsonb;
  v_count int;
BEGIN
  IF NEW.status = 'submitted' AND OLD.status = 'draft' THEN
    IF NEW.date_of_birth IS NULL
       OR admissions.student_age(NEW.date_of_birth) < admissions.setting_int('admissions.min_age', 18) THEN
      RAISE EXCEPTION 'An applicant under % cannot submit', admissions.setting_int('admissions.min_age', 18)
        USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_min_age';
    END IF;

    v_required := COALESCE(
      platform.settings_get('admissions.document.required_groups'),
      '[["enrolment_proof","degree_certificate","direct_entry_evidence"],["government_id"],["passport_photo"]]'::jsonb
    );

    FOR v_group IN SELECT value FROM jsonb_array_elements(v_required) AS g(value) LOOP
      SELECT COUNT(*) INTO v_count
      FROM admissions.application_documents d
      WHERE d.application_id = NEW.id
        AND d.status <> 'rejected'
        AND d.kind::text IN (SELECT jsonb_array_elements_text(v_group));
      IF v_count = 0 THEN
        RAISE EXCEPTION 'A required document group is missing'
          USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_required_documents';
      END IF;
    END LOOP;
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_application_submit ON admissions.applications;
CREATE TRIGGER trg_application_submit
  BEFORE UPDATE ON admissions.applications
  FOR EACH ROW EXECUTE FUNCTION admissions.check_application_submit();

CREATE OR REPLACE FUNCTION admissions.check_direct_entry_signoff()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_entry academic.level;
BEGIN
  IF NEW.decision = 'admitted' THEN
    SELECT entry_level INTO v_entry FROM admissions.applications WHERE id = NEW.application_id;
    IF v_entry IS NOT NULL AND v_entry <> 'beginner' AND NEW.programme_lead_signoff_by IS NULL THEN
      RAISE EXCEPTION 'A direct entry needs the Programme Lead sign-off'
        USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_direct_entry_signoff';
    END IF;
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_direct_entry_signoff ON admissions.decisions;
CREATE TRIGGER trg_direct_entry_signoff
  BEFORE INSERT ON admissions.decisions
  FOR EACH ROW EXECUTE FUNCTION admissions.check_direct_entry_signoff();

CREATE OR REPLACE FUNCTION admissions.touch_updated_at()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  NEW.updated_at := now();
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_leads_touch ON admissions.leads;
CREATE TRIGGER trg_leads_touch BEFORE UPDATE ON admissions.leads
  FOR EACH ROW EXECUTE FUNCTION admissions.touch_updated_at();
DROP TRIGGER IF EXISTS trg_applications_touch ON admissions.applications;
CREATE TRIGGER trg_applications_touch BEFORE UPDATE ON admissions.applications
  FOR EACH ROW EXECUTE FUNCTION admissions.touch_updated_at();
DROP TRIGGER IF EXISTS trg_enrolments_touch ON admissions.enrolments;
CREATE TRIGGER trg_enrolments_touch BEFORE UPDATE ON admissions.enrolments
  FOR EACH ROW EXECUTE FUNCTION admissions.touch_updated_at();
DROP TRIGGER IF EXISTS trg_sponsors_touch ON admissions.sponsors;
CREATE TRIGGER trg_sponsors_touch BEFORE UPDATE ON admissions.sponsors
  FOR EACH ROW EXECUTE FUNCTION admissions.touch_updated_at();

DROP TRIGGER IF EXISTS trg_sync_admission_number ON academic.admission_numbers;
CREATE TRIGGER trg_sync_admission_number
  AFTER INSERT ON academic.admission_numbers
  FOR EACH ROW EXECUTE FUNCTION admissions.sync_admission_number();

-- ============================================================
-- AUDIT TRIGGERS
-- ============================================================
DROP TRIGGER IF EXISTS audit_admissions_applications ON admissions.applications;
CREATE TRIGGER audit_admissions_applications
  AFTER INSERT OR UPDATE OR DELETE ON admissions.applications
  FOR EACH ROW EXECUTE FUNCTION core.audit_trigger();
DROP TRIGGER IF EXISTS audit_admissions_documents ON admissions.application_documents;
CREATE TRIGGER audit_admissions_documents
  AFTER INSERT OR UPDATE OR DELETE ON admissions.application_documents
  FOR EACH ROW EXECUTE FUNCTION core.audit_trigger();
DROP TRIGGER IF EXISTS audit_admissions_decisions ON admissions.decisions;
CREATE TRIGGER audit_admissions_decisions
  AFTER INSERT OR UPDATE OR DELETE ON admissions.decisions
  FOR EACH ROW EXECUTE FUNCTION core.audit_trigger();
DROP TRIGGER IF EXISTS audit_admissions_offers ON admissions.offers;
CREATE TRIGGER audit_admissions_offers
  AFTER INSERT OR UPDATE OR DELETE ON admissions.offers
  FOR EACH ROW EXECUTE FUNCTION core.audit_trigger();
DROP TRIGGER IF EXISTS audit_admissions_enrolments ON admissions.enrolments;
CREATE TRIGGER audit_admissions_enrolments
  AFTER INSERT OR UPDATE OR DELETE ON admissions.enrolments
  FOR EACH ROW EXECUTE FUNCTION core.audit_trigger();
DROP TRIGGER IF EXISTS audit_admissions_advanced_standing ON admissions.advanced_standing;
CREATE TRIGGER audit_admissions_advanced_standing
  AFTER INSERT OR UPDATE OR DELETE ON admissions.advanced_standing
  FOR EACH ROW EXECUTE FUNCTION core.audit_trigger();
DROP TRIGGER IF EXISTS audit_admissions_family_changes ON admissions.family_changes;
CREATE TRIGGER audit_admissions_family_changes
  AFTER INSERT OR UPDATE OR DELETE ON admissions.family_changes
  FOR EACH ROW EXECUTE FUNCTION core.audit_trigger();
DROP TRIGGER IF EXISTS audit_admissions_leave ON admissions.leave_cases;
CREATE TRIGGER audit_admissions_leave
  AFTER INSERT OR UPDATE OR DELETE ON admissions.leave_cases
  FOR EACH ROW EXECUTE FUNCTION core.audit_trigger();
DROP TRIGGER IF EXISTS audit_admissions_readmission ON admissions.readmission_cases;
CREATE TRIGGER audit_admissions_readmission
  AFTER INSERT OR UPDATE OR DELETE ON admissions.readmission_cases
  FOR EACH ROW EXECUTE FUNCTION core.audit_trigger();
DROP TRIGGER IF EXISTS audit_admissions_sponsor_seats ON admissions.sponsor_seats;
CREATE TRIGGER audit_admissions_sponsor_seats
  AFTER INSERT OR UPDATE OR DELETE ON admissions.sponsor_seats
  FOR EACH ROW EXECUTE FUNCTION core.audit_trigger();
DROP TRIGGER IF EXISTS audit_admissions_nominations ON admissions.sponsor_nominations;
CREATE TRIGGER audit_admissions_nominations
  AFTER INSERT OR UPDATE OR DELETE ON admissions.sponsor_nominations
  FOR EACH ROW EXECUTE FUNCTION core.audit_trigger();

-- ============================================================
-- RLS HELPERS
-- ============================================================
CREATE OR REPLACE FUNCTION admissions.is_own_enrolment(p_enrolment_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT EXISTS (
    SELECT 1 FROM admissions.enrolments
    WHERE id = p_enrolment_id AND student_id = auth.uid()
  );
$$;

CREATE OR REPLACE FUNCTION admissions.enrolment_family_id(p_enrolment_id uuid)
RETURNS uuid
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT family_id FROM admissions.enrolments WHERE id = p_enrolment_id;
$$;

CREATE OR REPLACE FUNCTION admissions.sponsor_owns_seat(p_sponsor_seat_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT EXISTS (
    SELECT 1
    FROM admissions.sponsor_seats ss
    JOIN admissions.sponsors s ON s.id = ss.sponsor_id
    WHERE ss.id = p_sponsor_seat_id AND s.user_id = auth.uid()
  );
$$;

CREATE OR REPLACE FUNCTION admissions.nominee_is_self(p_nomination_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT EXISTS (
    SELECT 1
    FROM admissions.sponsor_nominations n
    WHERE n.id = p_nomination_id
      AND (
        n.nominee_user_id = auth.uid()
        OR lower(n.email::text) = lower(COALESCE((SELECT u.email FROM auth.users u WHERE u.id = auth.uid()), ''))
      )
  );
$$;

-- ============================================================
-- ROW LEVEL SECURITY
-- ============================================================
ALTER TABLE admissions.leads ENABLE ROW LEVEL SECURITY;
ALTER TABLE admissions.lead_reminders ENABLE ROW LEVEL SECURITY;
ALTER TABLE admissions.webinars ENABLE ROW LEVEL SECURITY;
ALTER TABLE admissions.webinar_registrations ENABLE ROW LEVEL SECURITY;
ALTER TABLE admissions.interest_list ENABLE ROW LEVEL SECURITY;
ALTER TABLE admissions.sponsors ENABLE ROW LEVEL SECURITY;
ALTER TABLE admissions.sponsor_seats ENABLE ROW LEVEL SECURITY;
ALTER TABLE admissions.sponsor_nominations ENABLE ROW LEVEL SECURITY;
ALTER TABLE admissions.applications ENABLE ROW LEVEL SECURITY;
ALTER TABLE admissions.application_documents ENABLE ROW LEVEL SECURITY;
ALTER TABLE admissions.decisions ENABLE ROW LEVEL SECURITY;
ALTER TABLE admissions.offers ENABLE ROW LEVEL SECURITY;
ALTER TABLE admissions.student_ids ENABLE ROW LEVEL SECURITY;
ALTER TABLE admissions.enrolments ENABLE ROW LEVEL SECURITY;
ALTER TABLE admissions.advanced_standing ENABLE ROW LEVEL SECURITY;
ALTER TABLE admissions.country_rules ENABLE ROW LEVEL SECURITY;
ALTER TABLE admissions.readiness_results ENABLE ROW LEVEL SECURITY;
ALTER TABLE admissions.family_changes ENABLE ROW LEVEL SECURITY;
ALTER TABLE admissions.leave_cases ENABLE ROW LEVEL SECURITY;
ALTER TABLE admissions.readmission_cases ENABLE ROW LEVEL SECURITY;
ALTER TABLE admissions.document_access_log ENABLE ROW LEVEL SECURITY;

-- Leads: the person and the admissions/support team.
DROP POLICY IF EXISTS leads_self_read ON admissions.leads;
CREATE POLICY leads_self_read ON admissions.leads
  FOR SELECT TO authenticated USING (auth_user_id = auth.uid());
DROP POLICY IF EXISTS leads_staff_read ON admissions.leads;
CREATE POLICY leads_staff_read ON admissions.leads
  FOR SELECT TO authenticated
  USING (core.has_role('AdmissionOfficer') OR core.has_role('AcademicDirector')
         OR core.has_role('Support') OR core.has_role('Registrar'));
DROP POLICY IF EXISTS leads_staff_write ON admissions.leads;
CREATE POLICY leads_staff_write ON admissions.leads
  FOR ALL TO authenticated
  USING (core.has_role('AdmissionOfficer') OR core.has_role('AcademicDirector') OR core.has_role('Support'))
  WITH CHECK (core.has_role('AdmissionOfficer') OR core.has_role('AcademicDirector') OR core.has_role('Support'));

DROP POLICY IF EXISTS lead_reminders_staff ON admissions.lead_reminders;
CREATE POLICY lead_reminders_staff ON admissions.lead_reminders
  FOR ALL TO authenticated
  USING (core.has_role('AdmissionOfficer') OR core.has_role('AcademicDirector') OR core.has_role('Support'))
  WITH CHECK (core.has_role('AdmissionOfficer') OR core.has_role('AcademicDirector') OR core.has_role('Support'));

-- Webinars are public information sessions.
DROP POLICY IF EXISTS webinars_public_read ON admissions.webinars;
CREATE POLICY webinars_public_read ON admissions.webinars
  FOR SELECT TO anon, authenticated USING (status IN ('scheduled', 'live', 'completed'));
DROP POLICY IF EXISTS webinars_staff_write ON admissions.webinars;
CREATE POLICY webinars_staff_write ON admissions.webinars
  FOR ALL TO authenticated
  USING (core.has_role('AdmissionOfficer') OR core.has_role('AcademicDirector'))
  WITH CHECK (core.has_role('AdmissionOfficer') OR core.has_role('AcademicDirector'));

DROP POLICY IF EXISTS webinar_regs_self_read ON admissions.webinar_registrations;
CREATE POLICY webinar_regs_self_read ON admissions.webinar_registrations
  FOR SELECT TO authenticated
  USING (EXISTS (
    SELECT 1 FROM admissions.leads l
    WHERE l.id = lead_id AND l.auth_user_id = auth.uid()
  ));
DROP POLICY IF EXISTS webinar_regs_staff ON admissions.webinar_registrations;
CREATE POLICY webinar_regs_staff ON admissions.webinar_registrations
  FOR ALL TO authenticated
  USING (core.has_role('AdmissionOfficer') OR core.has_role('AcademicDirector') OR core.has_role('Support'))
  WITH CHECK (core.has_role('AdmissionOfficer') OR core.has_role('AcademicDirector') OR core.has_role('Support'));

DROP POLICY IF EXISTS interest_self_read ON admissions.interest_list;
CREATE POLICY interest_self_read ON admissions.interest_list
  FOR SELECT TO authenticated USING (user_id = auth.uid());
DROP POLICY IF EXISTS interest_staff ON admissions.interest_list;
CREATE POLICY interest_staff ON admissions.interest_list
  FOR ALL TO authenticated
  USING (core.has_role('AdmissionOfficer') OR core.has_role('AcademicDirector') OR core.has_role('Support'))
  WITH CHECK (core.has_role('AdmissionOfficer') OR core.has_role('AcademicDirector') OR core.has_role('Support'));

-- Sponsors: the partner account, admissions and finance.
DROP POLICY IF EXISTS sponsors_self_read ON admissions.sponsors;
CREATE POLICY sponsors_self_read ON admissions.sponsors
  FOR SELECT TO authenticated USING (user_id = auth.uid());
DROP POLICY IF EXISTS sponsors_staff_read ON admissions.sponsors;
CREATE POLICY sponsors_staff_read ON admissions.sponsors
  FOR SELECT TO authenticated
  USING (core.has_role('AdmissionOfficer') OR core.has_role('AcademicDirector') OR core.has_role('FinanceOfficer'));
DROP POLICY IF EXISTS sponsors_staff_write ON admissions.sponsors;
CREATE POLICY sponsors_staff_write ON admissions.sponsors
  FOR ALL TO authenticated
  USING (core.has_role('AdmissionOfficer') OR core.has_role('AcademicDirector'))
  WITH CHECK (core.has_role('AdmissionOfficer') OR core.has_role('AcademicDirector'));

DROP POLICY IF EXISTS sponsor_seats_self_read ON admissions.sponsor_seats;
CREATE POLICY sponsor_seats_self_read ON admissions.sponsor_seats
  FOR SELECT TO authenticated
  USING (EXISTS (
    SELECT 1 FROM admissions.sponsors s
    WHERE s.id = sponsor_id AND s.user_id = auth.uid()
  ));
DROP POLICY IF EXISTS sponsor_seats_staff ON admissions.sponsor_seats;
CREATE POLICY sponsor_seats_staff ON admissions.sponsor_seats
  FOR ALL TO authenticated
  USING (core.has_role('AdmissionOfficer') OR core.has_role('AcademicDirector') OR core.has_role('FinanceOfficer'))
  WITH CHECK (core.has_role('AdmissionOfficer') OR core.has_role('AcademicDirector') OR core.has_role('FinanceOfficer'));

DROP POLICY IF EXISTS nominations_self_read ON admissions.sponsor_nominations;
CREATE POLICY nominations_self_read ON admissions.sponsor_nominations
  FOR SELECT TO authenticated USING (admissions.nominee_is_self(id));
DROP POLICY IF EXISTS nominations_sponsor_read ON admissions.sponsor_nominations;
CREATE POLICY nominations_sponsor_read ON admissions.sponsor_nominations
  FOR SELECT TO authenticated USING (admissions.sponsor_owns_seat(sponsor_seat_id));
DROP POLICY IF EXISTS nominations_staff ON admissions.sponsor_nominations;
CREATE POLICY nominations_staff ON admissions.sponsor_nominations
  FOR ALL TO authenticated
  USING (core.has_role('AdmissionOfficer') OR core.has_role('AcademicDirector') OR core.has_role('FinanceOfficer'))
  WITH CHECK (core.has_role('AdmissionOfficer') OR core.has_role('AcademicDirector') OR core.has_role('FinanceOfficer'));

-- Applications: own, admissions, registrar, support, and the family's Programme Lead.
DROP POLICY IF EXISTS applications_self_read ON admissions.applications;
CREATE POLICY applications_self_read ON admissions.applications
  FOR SELECT TO authenticated USING (applicant_id = auth.uid());
DROP POLICY IF EXISTS applications_staff_read ON admissions.applications;
CREATE POLICY applications_staff_read ON admissions.applications
  FOR SELECT TO authenticated
  USING (core.has_role('AdmissionOfficer') OR core.has_role('AcademicDirector')
         OR core.has_role('Registrar') OR core.has_role('Support')
         OR core.in_scope('ProgrammeFamily', family_id));
DROP POLICY IF EXISTS applications_staff_write ON admissions.applications;
CREATE POLICY applications_staff_write ON admissions.applications
  FOR ALL TO authenticated
  USING (core.has_role('AdmissionOfficer') OR core.has_role('AcademicDirector'))
  WITH CHECK (core.has_role('AdmissionOfficer') OR core.has_role('AcademicDirector'));

-- Identity documents: only the applicant, Admissions and the DPO in a case.
DROP POLICY IF EXISTS documents_self_read ON admissions.application_documents;
CREATE POLICY documents_self_read ON admissions.application_documents
  FOR SELECT TO authenticated USING (applicant_id = auth.uid());
DROP POLICY IF EXISTS documents_admissions ON admissions.application_documents;
CREATE POLICY documents_admissions ON admissions.application_documents
  FOR ALL TO authenticated
  USING (core.has_role('AdmissionOfficer') OR core.has_role('AcademicDirector'))
  WITH CHECK (core.has_role('AdmissionOfficer') OR core.has_role('AcademicDirector'));
DROP POLICY IF EXISTS documents_dpo_read ON admissions.application_documents;
CREATE POLICY documents_dpo_read ON admissions.application_documents
  FOR SELECT TO authenticated USING (admissions.dpo_case_access(applicant_id));

DROP POLICY IF EXISTS decisions_self_read ON admissions.decisions;
CREATE POLICY decisions_self_read ON admissions.decisions
  FOR SELECT TO authenticated USING (applicant_id = auth.uid());
DROP POLICY IF EXISTS decisions_staff ON admissions.decisions;
CREATE POLICY decisions_staff ON admissions.decisions
  FOR ALL TO authenticated
  USING (core.has_role('AdmissionOfficer') OR core.has_role('AcademicDirector')
         OR core.in_scope('ProgrammeFamily', (SELECT family_id FROM admissions.applications WHERE id = application_id)))
  WITH CHECK (core.has_role('AdmissionOfficer') OR core.has_role('AcademicDirector'));

DROP POLICY IF EXISTS offers_self_read ON admissions.offers;
CREATE POLICY offers_self_read ON admissions.offers
  FOR SELECT TO authenticated USING (applicant_id = auth.uid());
DROP POLICY IF EXISTS offers_staff ON admissions.offers;
CREATE POLICY offers_staff ON admissions.offers
  FOR ALL TO authenticated
  USING (core.has_role('AdmissionOfficer') OR core.has_role('AcademicDirector')
         OR core.in_scope('ProgrammeFamily', (SELECT family_id FROM admissions.applications WHERE id = application_id)))
  WITH CHECK (core.has_role('AdmissionOfficer') OR core.has_role('AcademicDirector'));

DROP POLICY IF EXISTS student_ids_self_read ON admissions.student_ids;
CREATE POLICY student_ids_self_read ON admissions.student_ids
  FOR SELECT TO authenticated USING (person_id = auth.uid());
DROP POLICY IF EXISTS student_ids_staff_read ON admissions.student_ids;
CREATE POLICY student_ids_staff_read ON admissions.student_ids
  FOR SELECT TO authenticated
  USING (core.has_role('AdmissionOfficer') OR core.has_role('AcademicDirector')
         OR core.has_role('Registrar') OR admissions.dpo_case_access(person_id));

DROP POLICY IF EXISTS enrolments_self_read ON admissions.enrolments;
CREATE POLICY enrolments_self_read ON admissions.enrolments
  FOR SELECT TO authenticated USING (student_id = auth.uid());
DROP POLICY IF EXISTS enrolments_staff_read ON admissions.enrolments;
CREATE POLICY enrolments_staff_read ON admissions.enrolments
  FOR SELECT TO authenticated
  USING (core.has_role('AdmissionOfficer') OR core.has_role('AcademicDirector')
         OR core.has_role('Registrar') OR core.has_role('FinanceOfficer')
         OR core.in_scope('ProgrammeFamily', family_id)
         OR admissions.dpo_case_access(student_id));
DROP POLICY IF EXISTS enrolments_staff_write ON admissions.enrolments;
CREATE POLICY enrolments_staff_write ON admissions.enrolments
  FOR ALL TO authenticated
  USING (core.has_role('AdmissionOfficer') OR core.has_role('AcademicDirector') OR core.has_role('FinanceOfficer'))
  WITH CHECK (core.has_role('AdmissionOfficer') OR core.has_role('AcademicDirector') OR core.has_role('FinanceOfficer'));

DROP POLICY IF EXISTS advanced_self_read ON admissions.advanced_standing;
CREATE POLICY advanced_self_read ON admissions.advanced_standing
  FOR SELECT TO authenticated
  USING (EXISTS (
    SELECT 1 FROM admissions.enrolments e
    WHERE e.id = enrolment_id AND e.student_id = auth.uid()
  ));
DROP POLICY IF EXISTS advanced_staff ON admissions.advanced_standing;
CREATE POLICY advanced_staff ON admissions.advanced_standing
  FOR ALL TO authenticated
  USING (core.has_role('AdmissionOfficer') OR core.has_role('AcademicDirector')
         OR core.in_scope('ProgrammeFamily', (SELECT family_id FROM admissions.enrolments WHERE id = enrolment_id)))
  WITH CHECK (core.has_role('AdmissionOfficer') OR core.has_role('AcademicDirector'));

DROP POLICY IF EXISTS country_rules_public_read ON admissions.country_rules;
CREATE POLICY country_rules_public_read ON admissions.country_rules
  FOR SELECT TO anon, authenticated USING (true);
DROP POLICY IF EXISTS country_rules_finance_write ON admissions.country_rules;
CREATE POLICY country_rules_finance_write ON admissions.country_rules
  FOR ALL TO authenticated
  USING (core.has_role('FinanceOfficer') OR core.has_role('SystemAdmin'))
  WITH CHECK (core.has_role('FinanceOfficer') OR core.has_role('SystemAdmin'));

DROP POLICY IF EXISTS readiness_self_read ON admissions.readiness_results;
CREATE POLICY readiness_self_read ON admissions.readiness_results
  FOR SELECT TO authenticated USING (user_id = auth.uid());
DROP POLICY IF EXISTS readiness_staff_read ON admissions.readiness_results;
CREATE POLICY readiness_staff_read ON admissions.readiness_results
  FOR SELECT TO authenticated
  USING (core.has_role('Support') OR core.has_role('AdmissionOfficer') OR core.has_role('AcademicDirector'));

DROP POLICY IF EXISTS family_changes_self_read ON admissions.family_changes;
CREATE POLICY family_changes_self_read ON admissions.family_changes
  FOR SELECT TO authenticated USING (admissions.is_own_enrolment(enrolment_id));
DROP POLICY IF EXISTS family_changes_staff ON admissions.family_changes;
CREATE POLICY family_changes_staff ON admissions.family_changes
  FOR ALL TO authenticated
  USING (core.has_role('Registrar') OR core.has_role('AdmissionOfficer') OR core.has_role('AcademicDirector')
         OR core.in_scope('ProgrammeFamily', from_family_id)
         OR core.in_scope('ProgrammeFamily', to_family_id))
  WITH CHECK (core.has_role('Registrar') OR core.has_role('AdmissionOfficer') OR core.has_role('AcademicDirector'));

DROP POLICY IF EXISTS leave_self_read ON admissions.leave_cases;
CREATE POLICY leave_self_read ON admissions.leave_cases
  FOR SELECT TO authenticated USING (admissions.is_own_enrolment(enrolment_id));
DROP POLICY IF EXISTS leave_staff ON admissions.leave_cases;
CREATE POLICY leave_staff ON admissions.leave_cases
  FOR ALL TO authenticated
  USING (core.has_role('Registrar') OR core.has_role('AcademicDirector')
         OR core.in_scope('ProgrammeFamily', admissions.enrolment_family_id(enrolment_id)))
  WITH CHECK (core.has_role('Registrar') OR core.has_role('AcademicDirector'));

DROP POLICY IF EXISTS readmission_self_read ON admissions.readmission_cases;
CREATE POLICY readmission_self_read ON admissions.readmission_cases
  FOR SELECT TO authenticated USING (person_id = auth.uid());
DROP POLICY IF EXISTS readmission_staff ON admissions.readmission_cases;
CREATE POLICY readmission_staff ON admissions.readmission_cases
  FOR ALL TO authenticated
  USING (core.has_role('AdmissionOfficer') OR core.has_role('Registrar') OR core.has_role('AcademicDirector'))
  WITH CHECK (core.has_role('AdmissionOfficer') OR core.has_role('Registrar') OR core.has_role('AcademicDirector'));

DROP POLICY IF EXISTS document_access_log_staff ON admissions.document_access_log;
CREATE POLICY document_access_log_staff ON admissions.document_access_log
  FOR SELECT TO authenticated
  USING (core.has_role('DataProtectionOfficer') OR core.has_role('AdmissionOfficer') OR core.has_role('AcademicDirector'));

-- ============================================================
-- GRANTS
-- ============================================================
GRANT USAGE ON SCHEMA admissions TO authenticated, service_role;
GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA admissions TO authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA admissions TO service_role;
GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA admissions TO authenticated, service_role;

-- Internal helpers stay callable by the owning functions and service_role.
REVOKE EXECUTE ON FUNCTION admissions.issue_student_id(uuid) FROM authenticated, PUBLIC;
REVOKE EXECUTE ON FUNCTION admissions.issue_admission_number(uuid) FROM authenticated, PUBLIC;
REVOKE EXECUTE ON FUNCTION admissions.supersede_admission_number(uuid, uuid, int) FROM authenticated, PUBLIC;
REVOKE EXECUTE ON FUNCTION admissions.sync_admission_number() FROM authenticated, PUBLIC;
REVOKE EXECUTE ON FUNCTION admissions.scan_file(text, text, text, bigint) FROM authenticated, PUBLIC;
REVOKE EXECUTE ON FUNCTION admissions.touch_updated_at() FROM authenticated, PUBLIC;
REVOKE EXECUTE ON FUNCTION admissions.check_document_file() FROM authenticated, PUBLIC;
REVOKE EXECUTE ON FUNCTION admissions.check_application_submit() FROM authenticated, PUBLIC;
REVOKE EXECUTE ON FUNCTION admissions.check_direct_entry_signoff() FROM authenticated, PUBLIC;
REVOKE EXECUTE ON FUNCTION admissions.job_lead_reminders() FROM authenticated, PUBLIC;
REVOKE EXECUTE ON FUNCTION admissions.job_expire_sponsor_nominations() FROM authenticated, PUBLIC;

DO $$
DECLARE
  r record;
BEGIN
  FOR r IN
    SELECT p.oid::regprocedure AS sig
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'admissions'
      AND p.proname IN (
        'capture_lead', 'record_lead_consent', 'unsubscribe_lead', 'lead_can_receive',
        'join_interest_list', 'readiness_check', 'store_readiness'
      )
  LOOP
    EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO anon', r.sig);
  END LOOP;
END;
$$;

-- ============================================================
-- API VIEWS (the only browser-facing surface)
-- ============================================================
CREATE OR REPLACE VIEW api.public_webinars AS
SELECT w.id, d.code AS domain_code, d.name AS domain_name,
       w.title, w.starts_at, w.ends_at, w.status
FROM admissions.webinars w
JOIN org.domains d ON d.id = w.domain_id
WHERE w.status IN ('scheduled', 'live');

CREATE OR REPLACE VIEW api.public_country_rules AS
SELECT country_code, paid_sales_allowed, reason, effective_from
FROM admissions.country_rules;

CREATE OR REPLACE VIEW api.my_applications WITH (security_invoker = true) AS
SELECT id, family_id, level_run_id, entry_level, status, date_of_birth,
       country_code, source, promo_code, referral_code, submitted_at, created_at
FROM admissions.applications
WHERE applicant_id = auth.uid();

CREATE OR REPLACE VIEW api.my_documents WITH (security_invoker = true) AS
SELECT id, application_id, kind, original_filename, mime_type, size_bytes,
       status, verified_at, reason, created_at
FROM admissions.application_documents
WHERE applicant_id = auth.uid();

CREATE OR REPLACE VIEW api.my_offers WITH (security_invoker = true) AS
SELECT id, application_id, sent_at, expires_at, accepted_at, terms_version,
       weekly_effort_hours, milestone_dates, refund_bands,
       postponement_terms, consolidation_terms, readiness_link
FROM admissions.offers
WHERE applicant_id = auth.uid();

CREATE OR REPLACE VIEW api.my_enrolment WITH (security_invoker = true) AS
SELECT e.id, e.student_id, s.student_number AS student_id_number,
       e.programme_id, e.family_id, e.level_run_id, e.admission_number,
       e.status, e.finalised_at
FROM admissions.enrolments e
LEFT JOIN admissions.student_ids s ON s.person_id = e.student_id
WHERE e.student_id = auth.uid();

CREATE OR REPLACE VIEW api.my_student_id WITH (security_invoker = true) AS
SELECT student_number AS student_id, issued_at
FROM admissions.student_ids
WHERE person_id = auth.uid();

CREATE OR REPLACE VIEW api.sponsor_nominee_results AS
SELECT n.id AS nomination_id, n.email, n.status,
       e.id AS enrolment_id, e.status AS enrolment_status,
       p.level, p.result
FROM admissions.sponsors s
JOIN admissions.sponsor_seats ss ON ss.sponsor_id = s.id
JOIN admissions.sponsor_nominations n ON n.sponsor_seat_id = ss.id
LEFT JOIN admissions.enrolments e ON e.student_id = n.nominee_user_id
LEFT JOIN academic.student_level_progress p ON p.student_id = n.nominee_user_id
WHERE s.user_id = auth.uid()
  AND n.status = 'accepted'
  AND n.results_consent = true;

CREATE OR REPLACE VIEW api.admission_source_report AS
SELECT a.source, COUNT(DISTINCT e.student_id)::int AS enrolled_students
FROM admissions.applications a
JOIN admissions.enrolments e ON e.application_id = a.id
WHERE core.has_role('AdmissionOfficer') OR core.has_role('AcademicDirector')
GROUP BY a.source;

GRANT SELECT ON api.public_webinars TO anon, authenticated;
GRANT SELECT ON api.public_country_rules TO anon, authenticated;
GRANT SELECT ON api.my_applications TO authenticated;
GRANT SELECT ON api.my_documents TO authenticated;
GRANT SELECT ON api.my_offers TO authenticated;
GRANT SELECT ON api.my_enrolment TO authenticated;
GRANT SELECT ON api.my_student_id TO authenticated;
GRANT SELECT ON api.sponsor_nominee_results TO authenticated;
GRANT SELECT ON api.admission_source_report TO authenticated;

