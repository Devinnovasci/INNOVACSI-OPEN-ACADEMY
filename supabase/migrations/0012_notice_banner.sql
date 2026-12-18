-- Migration 0012: Addendum 1 - In-App Notice Banner (maintenance and service notices)
-- InnovaSci Open Academy
--
-- Implements the Notice Banner: notice kinds, phases, the maintenance window,
-- audience and component targeting, the protected-period guard, two-person
-- approval, the audit trail, dismissals, the outage-proof feed snapshot and the
-- service_notice message class.
--
-- Every number, component, rule, approver and template is data (platform.settings
-- or a notice table); nothing in a function body is a business constant.

CREATE SCHEMA IF NOT EXISTS notice AUTHORIZATION postgres;

GRANT USAGE ON SCHEMA notice TO anon, authenticated, service_role;

-- ============================================================
-- ENUMS
-- ============================================================
DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE notice.kind AS ENUM ('planned_maintenance', 'disruption', 'service_change');
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;

DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE notice.status AS ENUM (
        'draft', 'pending_approval', 'scheduled', 'active', 'resolved', 'expired', 'cancelled'
      );
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;

DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE notice.impact AS ENUM ('full_outage', 'degraded', 'read_only');
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;

DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE notice.rule_action AS ENUM ('block', 'require_approval');
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;

DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE notice.portal AS ENUM ('www', 'apply', 'learn', 'staff', 'verify', 'alumni', 'signin');
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;

DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE notice.job_status AS ENUM ('pending', 'ran', 'rerun', 'visible_in_monitor', 'missed');
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;

-- ============================================================
-- RELEASE RECORD (referenced by a maintenance window; NF1.1)
-- ============================================================
CREATE TABLE IF NOT EXISTS platform.releases (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  version text NOT NULL UNIQUE,
  environment text NOT NULL DEFAULT 'production'
    CHECK (environment IN ('local', 'staging', 'production')),
  status text NOT NULL DEFAULT 'draft'
    CHECK (status IN ('draft', 'approved', 'deployed', 'rolled_back')),
  notes text,
  approved_by uuid REFERENCES auth.users (id),
  approved_at timestamptz,
  created_by uuid REFERENCES auth.users (id),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE platform.releases ENABLE ROW LEVEL SECURITY;

-- ============================================================
-- SERVICE COMPONENTS (NF3.1, NF3.5)
-- ============================================================
CREATE TABLE IF NOT EXISTS notice.components (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  code text NOT NULL UNIQUE CHECK (code ~ '^[a-z][a-z0-9_]{1,40}$'),
  name text NOT NULL,
  description text,
  owner_role core.role_type,
  is_external boolean NOT NULL DEFAULT false,
  status text NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'retired')),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE notice.components ENABLE ROW LEVEL SECURITY;

-- A forbidden component code (Virtual Library, Virtual Labs) is data, not code.
CREATE OR REPLACE FUNCTION notice.component_allowed(p_code text, p_name text DEFAULT NULL)
RETURNS boolean
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_forbidden jsonb := COALESCE(platform.settings_get('notice.components.forbidden'), '[]'::jsonb);
  v_code text := lower(COALESCE(p_code, ''));
  v_name text := lower(COALESCE(p_name, ''));
BEGIN
  IF v_code = ANY (SELECT jsonb_array_elements_text(v_forbidden)) THEN
    RETURN false;
  END IF;
  IF v_name IN ('virtual library', 'virtual labs', 'virtual lab') THEN
    RETURN false;
  END IF;
  RETURN true;
END;
$$;

CREATE OR REPLACE FUNCTION notice.enforce_component_allowed()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF NOT notice.component_allowed(NEW.code, NEW.name) THEN
    RAISE EXCEPTION 'component % is not permitted (D93: no Virtual Library or Virtual Labs)', NEW.code
      USING ERRCODE = 'check_violation',
            CONSTRAINT = 'chk_component_allowed';
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_notice_component_allowed ON notice.components;
CREATE TRIGGER trg_notice_component_allowed
  BEFORE INSERT OR UPDATE ON notice.components
  FOR EACH ROW
  EXECUTE FUNCTION notice.enforce_component_allowed();

-- ============================================================
-- PROTECTED PERIOD RULES (NB5, NF4.8 - one source for the guard and the freeze)
-- ============================================================
CREATE TABLE IF NOT EXISTS notice.protected_period_rules (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  name text NOT NULL UNIQUE,
  source text NOT NULL,
  action notice.rule_action NOT NULL,
  approver_role core.role_type,
  approver_role_2 core.role_type,
  buffer_before interval NOT NULL DEFAULT interval '0',
  buffer_after interval NOT NULL DEFAULT interval '0',
  status text NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'retired')),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE notice.protected_period_rules ENABLE ROW LEVEL SECURITY;

-- ============================================================
-- MAINTENANCE WINDOWS (NF1.1)
-- ============================================================
CREATE TABLE IF NOT EXISTS notice.windows (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  starts_at timestamptz NOT NULL,
  ends_at timestamptz NOT NULL,
  impact notice.impact NOT NULL DEFAULT 'degraded',
  reason text NOT NULL,
  release_id uuid REFERENCES platform.releases (id) ON DELETE SET NULL,
  status text NOT NULL DEFAULT 'draft' CHECK (status IN ('draft', 'approved', 'completed', 'cancelled')),
  created_by uuid NOT NULL REFERENCES auth.users (id),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT chk_window_order CHECK (ends_at > starts_at),
  CONSTRAINT chk_window_minutes CHECK (ends_at - starts_at >= interval '5 minutes')
);

CREATE INDEX IF NOT EXISTS idx_notice_windows_dates ON notice.windows (starts_at, ends_at);
CREATE INDEX IF NOT EXISTS idx_notice_windows_status ON notice.windows (status, starts_at);

ALTER TABLE notice.windows ENABLE ROW LEVEL SECURITY;

CREATE TABLE IF NOT EXISTS notice.window_components (
  window_id uuid NOT NULL REFERENCES notice.windows (id) ON DELETE CASCADE,
  component_code text NOT NULL REFERENCES notice.components (code),
  PRIMARY KEY (window_id, component_code)
);

ALTER TABLE notice.window_components ENABLE ROW LEVEL SECURITY;

-- ============================================================
-- NOTICES (PlatformNotice) AND THEIR PARTS
-- ============================================================
CREATE TABLE IF NOT EXISTS notice.notices (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  kind notice.kind NOT NULL,
  status notice.status NOT NULL DEFAULT 'draft',
  label text NOT NULL DEFAULT '',
  strip_text text NOT NULL,
  detail_text text NOT NULL DEFAULT '',
  starts_at timestamptz NOT NULL,
  ends_at timestamptz,
  next_update_at timestamptz,
  window_id uuid REFERENCES notice.windows (id) ON DELETE SET NULL,
  supersedes uuid REFERENCES notice.notices (id) ON DELETE SET NULL,
  template_code text,
  revision int NOT NULL DEFAULT 1 CHECK (revision > 0),
  dismissible boolean NOT NULL DEFAULT true,
  notify boolean NOT NULL DEFAULT false,
  emergency boolean NOT NULL DEFAULT false,
  emergency_reason text,
  breach_wording boolean NOT NULL DEFAULT false,
  breach_cleared_by uuid REFERENCES auth.users (id),
  breach_cleared_at timestamptz,
  external_service_note text,
  published_at timestamptz,
  approved_by uuid REFERENCES auth.users (id),
  approved_at timestamptz,
  resolved_at timestamptz,
  cancelled_at timestamptz,
  resolved_text text,
  review text,
  cancelled_reason text,
  created_by uuid NOT NULL REFERENCES auth.users (id),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT chk_notice_text_length CHECK (char_length(strip_text) <= 240 AND char_length(detail_text) <= 2000),
  CONSTRAINT chk_notice_text_plain CHECK (strip_text !~ '[<>]' AND detail_text !~ '[<>]'),
  CONSTRAINT chk_notice_times CHECK (ends_at IS NULL OR ends_at > starts_at),
  CONSTRAINT chk_notice_planned_has_end CHECK (kind <> 'planned_maintenance' OR ends_at IS NOT NULL),
  CONSTRAINT chk_notice_emergency_reason CHECK (NOT emergency OR emergency_reason IS NOT NULL),
  CONSTRAINT chk_notice_disruption_next_update CHECK (kind <> 'disruption' OR next_update_at IS NOT NULL),
  CONSTRAINT chk_notice_external_note CHECK (external_service_note IS NULL OR char_length(external_service_note) <= 240)
);

CREATE INDEX IF NOT EXISTS idx_notice_notices_status_dates ON notice.notices (status, starts_at);
CREATE INDEX IF NOT EXISTS idx_notice_notices_kind_status ON notice.notices (kind, status);
CREATE INDEX IF NOT EXISTS idx_notice_notices_window ON notice.notices (window_id);

ALTER TABLE notice.notices ENABLE ROW LEVEL SECURITY;

CREATE TABLE IF NOT EXISTS notice.audiences (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  notice_id uuid NOT NULL REFERENCES notice.notices (id) ON DELETE CASCADE,
  portal notice.portal,
  role_type core.role_type,
  scope_type core.org_unit_type,
  scope_id uuid,
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (notice_id, portal, role_type, scope_type, scope_id)
);

CREATE INDEX IF NOT EXISTS idx_notice_audiences_notice ON notice.audiences (notice_id);

ALTER TABLE notice.audiences ENABLE ROW LEVEL SECURITY;

CREATE TABLE IF NOT EXISTS notice.notice_components (
  notice_id uuid NOT NULL REFERENCES notice.notices (id) ON DELETE CASCADE,
  component_code text NOT NULL REFERENCES notice.components (code),
  PRIMARY KEY (notice_id, component_code)
);

ALTER TABLE notice.notice_components ENABLE ROW LEVEL SECURITY;

-- Students booked in assessment slots (NF2.6, NF3.6)
CREATE TABLE IF NOT EXISTS notice.notice_slots (
  notice_id uuid NOT NULL REFERENCES notice.notices (id) ON DELETE CASCADE,
  slot_id uuid NOT NULL REFERENCES assessment.assessment_slots (id) ON DELETE CASCADE,
  PRIMARY KEY (notice_id, slot_id)
);

ALTER TABLE notice.notice_slots ENABLE ROW LEVEL SECURITY;

CREATE TABLE IF NOT EXISTS notice.updates (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  notice_id uuid NOT NULL REFERENCES notice.notices (id) ON DELETE CASCADE,
  at timestamptz NOT NULL DEFAULT now(),
  author_user_id uuid NOT NULL REFERENCES auth.users (id),
  text text NOT NULL,
  new_phase text,
  revision int NOT NULL,
  CONSTRAINT chk_update_text_length CHECK (char_length(text) <= 2000),
  CONSTRAINT chk_update_text_plain CHECK (text !~ '[<>]')
);

CREATE INDEX IF NOT EXISTS idx_notice_updates_notice ON notice.updates (notice_id, at DESC);

ALTER TABLE notice.updates ENABLE ROW LEVEL SECURITY;

CREATE TABLE IF NOT EXISTS notice.overrides (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  window_id uuid NOT NULL REFERENCES notice.windows (id) ON DELETE CASCADE,
  rule_id uuid NOT NULL REFERENCES notice.protected_period_rules (id) ON DELETE CASCADE,
  reason text NOT NULL,
  approved_by uuid NOT NULL REFERENCES auth.users (id),
  at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (window_id, rule_id)
);

ALTER TABLE notice.overrides ENABLE ROW LEVEL SECURITY;

CREATE TABLE IF NOT EXISTS notice.dismissals (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  notice_id uuid NOT NULL REFERENCES notice.notices (id) ON DELETE CASCADE,
  revision int NOT NULL,
  dismissed_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (user_id, notice_id, revision)
);

CREATE INDEX IF NOT EXISTS idx_notice_dismissals_user ON notice.dismissals (user_id, notice_id);

ALTER TABLE notice.dismissals ENABLE ROW LEVEL SECURITY;

CREATE TABLE IF NOT EXISTS notice.templates (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  code text NOT NULL UNIQUE,
  kind notice.kind NOT NULL,
  label text NOT NULL,
  strip_text text NOT NULL,
  detail_text text NOT NULL DEFAULT '',
  status text NOT NULL DEFAULT 'draft' CHECK (status IN ('draft', 'approved', 'retired')),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT chk_template_text_length CHECK (char_length(strip_text) <= 240 AND char_length(detail_text) <= 2000),
  CONSTRAINT chk_template_text_plain CHECK (strip_text !~ '[<>]' AND detail_text !~ '[<>]')
);

ALTER TABLE notice.templates ENABLE ROW LEVEL SECURITY;

-- ============================================================
-- SCHEDULED JOBS AND DEADLINE IMPACT (NF1.8, NF4.4, NF4.7)
-- ============================================================
CREATE TABLE IF NOT EXISTS notice.scheduled_jobs (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  code text NOT NULL UNIQUE,
  name text NOT NULL,
  owner_role core.role_type,
  cadence text NOT NULL DEFAULT 'daily' CHECK (cadence IN ('hourly', 'daily', 'weekly')),
  at_time time NOT NULL DEFAULT '02:00',
  active boolean NOT NULL DEFAULT true,
  created_at timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE notice.scheduled_jobs ENABLE ROW LEVEL SECURITY;

CREATE TABLE IF NOT EXISTS notice.window_jobs (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  window_id uuid NOT NULL REFERENCES notice.windows (id) ON DELETE CASCADE,
  job_code text NOT NULL REFERENCES notice.scheduled_jobs (code),
  scheduled_at timestamptz NOT NULL,
  status notice.job_status NOT NULL DEFAULT 'pending',
  updated_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (window_id, job_code, scheduled_at)
);

ALTER TABLE notice.window_jobs ENABLE ROW LEVEL SECURITY;

CREATE TABLE IF NOT EXISTS notice.deadline_impacts (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  notice_id uuid REFERENCES notice.notices (id) ON DELETE CASCADE,
  window_id uuid REFERENCES notice.windows (id) ON DELETE CASCADE,
  source text NOT NULL,
  source_id uuid,
  owner_role core.role_type,
  due_at timestamptz,
  task_created boolean NOT NULL DEFAULT false,
  created_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT chk_deadline_owner CHECK (notice_id IS NOT NULL OR window_id IS NOT NULL)
);

ALTER TABLE notice.deadline_impacts ENABLE ROW LEVEL SECURITY;

-- ============================================================
-- FEED SNAPSHOT (NF6.1, NF6.7)
-- ============================================================
CREATE TABLE IF NOT EXISTS notice.snapshots (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  version int NOT NULL UNIQUE CHECK (version > 0),
  generated_at timestamptz NOT NULL DEFAULT now(),
  etag text NOT NULL,
  payload jsonb NOT NULL,
  checksum text NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE notice.snapshots ENABLE ROW LEVEL SECURITY;

-- ============================================================
-- THE SERVICE_NOTICE MESSAGE CLASS (NB-D5)
-- ============================================================
ALTER TYPE comms.message_class ADD VALUE IF NOT EXISTS 'service_notice';

ALTER TABLE platform.outbox DROP CONSTRAINT IF EXISTS outbox_class_check;
ALTER TABLE platform.outbox ADD CONSTRAINT outbox_class_check CHECK (
  class IS NULL OR class IN (
    'critical', 'run_status', 'legal', 'transactional', 'marketing', 'service_notice'
  )
);

-- ============================================================
-- READ INTERFACES (the guard never reads another group's table directly)
-- ============================================================
CREATE OR REPLACE FUNCTION delivery.protected_sessions(p_from timestamptz, p_to timestamptz)
RETURNS TABLE (session_id uuid, level_run_id uuid, starts_at timestamptz, ends_at timestamptz)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT s.id, s.level_run_id, s.starts_at, s.ends_at
  FROM delivery.live_sessions s
  WHERE s.starts_at < p_to
    AND s.ends_at > p_from
    AND s.status::text <> 'cancelled';
$$;

CREATE OR REPLACE FUNCTION assessment.protected_slots(p_from timestamptz, p_to timestamptz)
RETURNS TABLE (slot_id uuid, level_run_id uuid, starts_at timestamptz, ends_at timestamptz, booked_students int)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT sl.id, a.level_run_id, sl.starts_at, sl.ends_at,
         (SELECT count(DISTINCT ei.student_id)::int
            FROM assessment.exam_instances ei
           WHERE ei.slot_id = sl.id) AS booked_students
  FROM assessment.assessment_slots sl
  JOIN assessment.assessments a ON a.id = sl.assessment_id
  WHERE sl.starts_at < p_to
    AND sl.ends_at > p_from;
$$;

CREATE OR REPLACE FUNCTION assessment.protected_results(p_from timestamptz, p_to timestamptz)
RETURNS TABLE (result_id uuid, student_id uuid, level_run_id uuid, at timestamptz)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT r.id, r.student_id, r.level_run_id, COALESCE(r.published_at, r.created_at)
  FROM assessment.level_results r
  WHERE r.result::text = 'provisional'
    AND r.final_at IS NULL
    AND COALESCE(r.published_at, r.created_at) BETWEEN p_from AND p_to;
$$;

CREATE OR REPLACE FUNCTION finance.protected_invoice_days(p_from date, p_to date)
RETURNS TABLE (invoice_id uuid, student_id uuid, due_on date, time_zone text, local_start timestamptz, local_end timestamptz)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT i.id,
         COALESCE(e.student_id, a.applicant_id) AS student_id,
         i.due_on,
         p.time_zone,
         (i.due_on::timestamp AT TIME ZONE p.time_zone) AS local_start,
         ((i.due_on + 1)::timestamp AT TIME ZONE p.time_zone) AS local_end
  FROM finance.invoices i
  LEFT JOIN admissions.enrolments e ON e.id = i.enrolment_id
  LEFT JOIN admissions.applications a ON a.id = i.application_id
  JOIN core.profiles p ON p.user_id = COALESCE(e.student_id, a.applicant_id)
  WHERE i.status::text NOT IN ('paid', 'void')
    AND i.due_on BETWEEN p_from AND p_to;
$$;

CREATE OR REPLACE FUNCTION finance.protected_payouts(p_from timestamptz, p_to timestamptz)
RETURNS TABLE (batch_id uuid, level_run_id uuid, at timestamptz)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT b.id, b.level_run_id, COALESCE(b.approved_at, b.prepared_at)
  FROM finance.payout_batches b
  WHERE b.status::text NOT IN ('paid', 'void')
    AND COALESCE(b.approved_at, b.prepared_at) BETWEEN p_from AND p_to;
$$;

CREATE OR REPLACE FUNCTION admissions.protected_offers(p_from timestamptz, p_to timestamptz)
RETURNS TABLE (offer_id uuid, applicant_id uuid, expires_at timestamptz)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT o.id, o.applicant_id, o.expires_at
  FROM admissions.offers o
  WHERE o.accepted_at IS NULL
    AND o.declined_at IS NULL
    AND o.expires_at BETWEEN p_from AND p_to;
$$;

CREATE OR REPLACE FUNCTION academic.protected_run_dates(p_from date, p_to date)
RETURNS TABLE (run_id uuid, starts_on date, admission_closes_on date, decision_on date)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT lr.id, lr.starts_on, lr.admission_closes_on, lr.decision_on
  FROM academic.level_runs lr
  WHERE lr.starts_on BETWEEN p_from AND p_to
     OR lr.admission_closes_on BETWEEN p_from AND p_to
     OR lr.decision_on BETWEEN p_from AND p_to;
$$;

CREATE OR REPLACE FUNCTION academic.protected_run_lists(p_from timestamptz, p_to timestamptz)
RETURNS TABLE (run_list_id uuid, intake_id uuid, status academic.run_list_status)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT rl.id, rl.intake_id, rl.status
  FROM academic.run_lists rl
  WHERE rl.status::text <> 'approved'
    AND EXISTS (
      SELECT 1 FROM academic.level_runs lr
      WHERE lr.intake_id = rl.intake_id
        AND lr.starts_on::timestamptz BETWEEN p_from AND p_to
    );
$$;

-- ============================================================
-- TEXT, TIME AND FEED HELPERS
-- ============================================================
-- Plain text only: strip markup at write time; the CHECK constraints then
-- refuse any remaining angle bracket. Links are restricted to the Academy
-- domain and never point at a sign-in page (B8, phishing rule).
CREATE OR REPLACE FUNCTION notice.clean_text(p_text text)
RETURNS text
LANGUAGE sql
IMMUTABLE
SET search_path = ''
AS $$
  SELECT btrim(regexp_replace(COALESCE(p_text, ''), '<[^>]*>', '', 'g'));
$$;

CREATE OR REPLACE FUNCTION notice.assert_safe_text(p_text text)
RETURNS void
LANGUAGE plpgsql
IMMUTABLE
SET search_path = ''
AS $$
DECLARE
  v_url text;
BEGIN
  IF p_text ~ '[<>]' THEN
    RAISE EXCEPTION 'notice text must be plain text with no markup'
      USING ERRCODE = 'check_violation';
  END IF;
  FOR v_url IN SELECT unnest(regexp_matches(p_text, 'https?://[^[:space:]]+', 'g')) LOOP
    IF v_url !~ '^https://([a-z0-9-]+\.)*innovasciopenacademy\.com\.ng(/[^[:space:]]*)?$' THEN
      RAISE EXCEPTION 'notice links must stay on innovasciopenacademy.com.ng: %', v_url
        USING ERRCODE = 'check_violation';
    END IF;
    IF v_url ~* '/(login|signin|sign-in|auth)([/?#]|$)' THEN
      RAISE EXCEPTION 'notices never carry a sign-in link'
        USING ERRCODE = 'check_violation';
    END IF;
  END LOOP;
END;
$$;

-- The client derives the phase from the times too (NF6.3), so a stalled
-- scheduler cannot freeze the display.
CREATE OR REPLACE FUNCTION notice.phase(
  p_kind notice.kind,
  p_status notice.status,
  p_starts_at timestamptz,
  p_ends_at timestamptz,
  p_next_update_at timestamptz DEFAULT NULL,
  p_resolved_at timestamptz DEFAULT NULL,
  p_cancelled_at timestamptz DEFAULT NULL
)
RETURNS text
LANGUAGE plpgsql
STABLE
SET search_path = ''
AS $$
BEGIN
  IF p_status = 'active' THEN
    IF p_kind = 'disruption' THEN
      IF p_ends_at IS NOT NULL AND now() >= p_ends_at THEN
        RETURN 'resolved';
      END IF;
      IF p_next_update_at IS NOT NULL AND now() >= p_next_update_at THEN
        RETURN 'update';
      END IF;
      RETURN 'open';
    END IF;
    IF now() < p_starts_at THEN
      RETURN 'upcoming';
    END IF;
    IF p_ends_at IS NOT NULL AND now() >= p_ends_at THEN
      RETURN 'finished';
    END IF;
    RETURN 'in_progress';
  END IF;
  IF p_status = 'scheduled' THEN
    RETURN 'upcoming';
  END IF;
  RETURN p_status::text;
END;
$$;

CREATE OR REPLACE FUNCTION notice.is_visible(
  p_status notice.status,
  p_resolved_at timestamptz DEFAULT NULL,
  p_cancelled_at timestamptz DEFAULT NULL
)
RETURNS boolean
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_minutes int := platform.setting_int('notice.finished_display_minutes', 60);
BEGIN
  IF p_status = 'active' THEN
    RETURN true;
  END IF;
  IF p_status = 'resolved' AND p_resolved_at IS NOT NULL THEN
    RETURN now() <= p_resolved_at + make_interval(mins => v_minutes);
  END IF;
  IF p_status = 'cancelled' AND p_cancelled_at IS NOT NULL THEN
    RETURN now() <= p_cancelled_at + make_interval(mins => v_minutes);
  END IF;
  RETURN false;
END;
$$;

-- A stable fingerprint the browser can recompute with Web Crypto (NF6.7).
CREATE OR REPLACE FUNCTION notice.fingerprint(
  p_id uuid,
  p_revision int,
  p_kind text,
  p_phase text,
  p_strip_text text,
  p_detail_text text,
  p_starts_at timestamptz,
  p_ends_at timestamptz
)
RETURNS text
LANGUAGE sql
IMMUTABLE
SET search_path = ''
AS $$
  SELECT concat_ws('|',
    p_id::text,
    p_revision::text,
    p_kind,
    p_phase,
    COALESCE(p_strip_text, ''),
    COALESCE(p_detail_text, ''),
    to_char(p_starts_at AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
    CASE WHEN p_ends_at IS NULL THEN ''
         ELSE to_char(p_ends_at AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"') END
  );
$$;

CREATE OR REPLACE FUNCTION notice.payload_checksum(p_payload jsonb)
RETURNS text
LANGUAGE plpgsql
STABLE
SET search_path = ''
AS $$
DECLARE
  v_lines text;
  v_item jsonb;
BEGIN
  SELECT string_agg(
           notice.fingerprint(
             (e->>'id')::uuid,
             (e->>'revision')::int,
             e->>'kind',
             e->>'phase',
             e->>'strip_text',
             e->>'detail_text',
             (e->>'starts_at')::timestamptz,
             NULLIF(e->>'ends_at', '')::timestamptz
           ), E'\n' ORDER BY e->>'id')
    INTO v_lines
  FROM jsonb_array_elements(COALESCE(p_payload->'notices', '[]'::jsonb)) AS e;
  RETURN encode(extensions.digest(COALESCE(v_lines, ''), 'sha256'), 'hex');
END;
$$;

CREATE OR REPLACE FUNCTION notice.local_day_bounds(p_day date, p_time_zone text)
RETURNS TABLE (local_start timestamptz, local_end timestamptz)
LANGUAGE sql
STABLE
SET search_path = ''
AS $$
  SELECT (p_day::timestamp AT TIME ZONE p_time_zone),
         ((p_day + 1)::timestamp AT TIME ZONE p_time_zone);
$$;

-- ============================================================
-- PROTECTED-PERIOD GUARD (NF4)
-- ============================================================
-- Returns every rule the window touches, the people and runs affected, the
-- approver each rule names, and any source that could not be checked.
CREATE OR REPLACE FUNCTION notice.window_conflicts(
  p_starts_at timestamptz,
  p_ends_at timestamptz,
  p_window_id uuid DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  r record;
  v_conflicts jsonb := '[]'::jsonb;
  v_approvers text[] := '{}';
  v_unavailable text[] := '{}';
  v_blocked boolean := false;
  v_found boolean := false;
  v_people int := 0;
  v_runs int := 0;
  v_detail text := '';
  v_overridden boolean := false;
  v_from timestamptz;
  v_to timestamptz;
  v_hour timestamptz;
  v_window notice.windows;
  v_overlap record;
BEGIN
  IF p_ends_at <= p_starts_at THEN
    RAISE EXCEPTION 'a window must end after it starts' USING ERRCODE = 'check_violation';
  END IF;

  FOR r IN
    SELECT * FROM notice.protected_period_rules
    WHERE status = 'active'
    ORDER BY name
  LOOP
    v_found := false;
    v_people := 0;
    v_runs := 0;
    v_detail := '';
    v_from := p_starts_at - r.buffer_before;
    v_to := p_ends_at + r.buffer_after;

    IF r.source = 'assessment_slots' THEN
      SELECT EXISTS (SELECT 1 FROM assessment.protected_slots(v_from, v_to))
        INTO v_found;
      IF v_found THEN
        SELECT COALESCE(sum(booked_students), 0)::int, count(DISTINCT level_run_id)::int
          INTO v_people, v_runs
        FROM assessment.protected_slots(v_from, v_to);
        v_detail := 'assessment slot in progress';
      END IF;

    ELSIF r.source = 'live_sessions' THEN
      SELECT EXISTS (SELECT 1 FROM delivery.protected_sessions(v_from, v_to))
        INTO v_found;
      IF v_found THEN
        SELECT count(DISTINCT sa.student_id)::int, count(DISTINCT s.level_run_id)::int
          INTO v_people, v_runs
        FROM delivery.protected_sessions(v_from, v_to) s
        LEFT JOIN academic.seat_allocations sa ON sa.level_run_id = s.level_run_id;
        v_detail := 'live session scheduled';
      END IF;

    ELSIF r.source = 'results' THEN
      SELECT EXISTS (SELECT 1 FROM assessment.protected_results(v_from, v_to))
        INTO v_found;
      IF v_found THEN
        SELECT count(DISTINCT student_id)::int, count(DISTINCT level_run_id)::int
          INTO v_people, v_runs
        FROM assessment.protected_results(v_from, v_to);
        v_detail := 'provisional result window';
      END IF;

    ELSIF r.source = 'invoice_due' THEN
      SELECT EXISTS (
        SELECT 1 FROM finance.protected_invoice_days(v_from::date - 1, v_to::date + 1) d
        WHERE d.local_start < p_ends_at AND d.local_end > p_starts_at
      ) INTO v_found;
      IF v_found THEN
        SELECT count(DISTINCT student_id)::int
          INTO v_people
        FROM finance.protected_invoice_days(v_from::date - 1, v_to::date + 1) d
        WHERE d.local_start < p_ends_at AND d.local_end > p_starts_at;
        v_detail := 'invoice due in the student''s local day';
      END IF;

    ELSIF r.source = 'payout_batch' THEN
      SELECT EXISTS (SELECT 1 FROM finance.protected_payouts(v_from, v_to))
        INTO v_found;
      IF v_found THEN
        SELECT count(DISTINCT level_run_id)::int
          INTO v_runs
        FROM finance.protected_payouts(v_from, v_to);
        v_detail := 'payout batch approval or reconciliation';
      END IF;

    ELSIF r.source = 'offers' THEN
      SELECT EXISTS (SELECT 1 FROM admissions.protected_offers(v_from, v_to))
        INTO v_found;
      IF v_found THEN
        SELECT count(*)::int INTO v_people
        FROM admissions.protected_offers(v_from, v_to);
        v_detail := 'offer or waitlist hold expires';
      END IF;

    ELSIF r.source = 'consolidation' THEN
      SELECT EXISTS (
        SELECT 1 FROM academic.protected_run_dates(v_from::date, v_to::date)
        WHERE decision_on BETWEEN v_from::date AND v_to::date
      ) INTO v_found;
      IF v_found THEN
        SELECT count(DISTINCT run_id)::int INTO v_runs
        FROM academic.protected_run_dates(v_from::date, v_to::date)
        WHERE decision_on BETWEEN v_from::date AND v_to::date;
        v_detail := 'consolidation decision date';
      END IF;

    ELSIF r.source = 'admission_close' THEN
      SELECT EXISTS (
        SELECT 1 FROM academic.protected_run_dates(v_from::date, v_to::date)
        WHERE admission_closes_on BETWEEN v_from::date AND v_to::date
      ) INTO v_found;
      IF v_found THEN
        SELECT count(DISTINCT run_id)::int INTO v_runs
        FROM academic.protected_run_dates(v_from::date, v_to::date)
        WHERE admission_closes_on BETWEEN v_from::date AND v_to::date;
        v_detail := 'admission close';
      END IF;

    ELSIF r.source = 'run_start' THEN
      SELECT EXISTS (
        SELECT 1 FROM academic.protected_run_dates(v_from::date, v_to::date)
        WHERE starts_on BETWEEN v_from::date AND v_to::date
      ) INTO v_found;
      IF v_found THEN
        SELECT count(DISTINCT run_id)::int INTO v_runs
        FROM academic.protected_run_dates(v_from::date, v_to::date)
        WHERE starts_on BETWEEN v_from::date AND v_to::date;
        v_detail := 'level run starts';
      END IF;

    ELSIF r.source = 'run_lists' THEN
      SELECT EXISTS (SELECT 1 FROM academic.protected_run_lists(v_from, v_to))
        INTO v_found;
      IF v_found THEN
        v_detail := 'run approval list step open';
      END IF;

    ELSIF r.source = 'release_freeze' THEN
      v_hour := date_trunc('hour', p_starts_at);
      WHILE v_hour < p_ends_at LOOP
        IF NOT platform.release_allowed(v_hour) THEN
          v_found := true;
        END IF;
        v_hour := v_hour + interval '1 hour';
      END LOOP;
      IF NOT platform.release_allowed(p_ends_at - interval '1 second') THEN
        v_found := true;
      END IF;
      v_detail := 'release freeze window';
    ELSIF r.source = 'overlapping_windows' THEN
      v_found := false;
    ELSE
      v_unavailable := array_append(v_unavailable, r.source);
      CONTINUE;
    END IF;

    IF v_found THEN
      v_overridden := p_window_id IS NOT NULL AND EXISTS (
        SELECT 1 FROM notice.overrides o
        WHERE o.window_id = p_window_id AND o.rule_id = r.id
      );
      v_conflicts := v_conflicts || jsonb_build_object(
        'rule_id', r.id,
        'rule', r.name,
        'source', r.source,
        'action', r.action,
        'approver_role', r.approver_role,
        'approver_role_2', r.approver_role_2,
        'affected_people', v_people,
        'affected_runs', v_runs,
        'overridden', v_overridden,
        'detail', v_detail
      );
      IF r.action = 'block' AND NOT v_overridden THEN
        v_blocked := true;
      END IF;
      IF r.action = 'require_approval' AND NOT v_overridden THEN
        IF r.approver_role IS NOT NULL THEN
          v_approvers := array_append(v_approvers, r.approver_role::text);
        END IF;
        IF r.approver_role_2 IS NOT NULL THEN
          v_approvers := array_append(v_approvers, r.approver_role_2::text);
        END IF;
      END IF;
    END IF;
  END LOOP;

  IF p_window_id IS NOT NULL THEN
    SELECT * INTO v_window FROM notice.windows WHERE id = p_window_id;
    IF FOUND AND v_window.impact = 'full_outage' THEN
      FOR v_overlap IN
        SELECT w.id, w.starts_at, w.ends_at
        FROM notice.windows w
        WHERE w.id <> p_window_id
          AND w.status IN ('draft', 'approved')
          AND w.impact = 'full_outage'
          AND w.starts_at < p_ends_at
          AND w.ends_at > p_starts_at
          AND EXISTS (
            SELECT 1
            FROM notice.window_components a
            JOIN notice.window_components b ON b.component_code = a.component_code
            WHERE a.window_id = p_window_id AND b.window_id = w.id)
      LOOP
        v_overridden := EXISTS (
          SELECT 1 FROM notice.overrides o
          WHERE o.window_id = p_window_id
            AND o.rule_id = (SELECT id FROM notice.protected_period_rules
                             WHERE source = 'overlapping_windows' LIMIT 1));
        v_conflicts := v_conflicts || jsonb_build_object(
          'rule', 'Two full-outage windows on the same component',
          'rule_id', (SELECT id FROM notice.protected_period_rules
                      WHERE source = 'overlapping_windows' LIMIT 1),
          'source', 'overlapping_windows',
          'action', 'block',
          'approver_role', 'AcademicDirector',
          'approver_role_2', NULL,
          'affected_people', 0,
          'affected_runs', 0,
          'overridden', v_overridden,
          'detail', format('overlaps window %s', v_overlap.id));
        IF NOT v_overridden THEN
          v_blocked := true;
        END IF;
      END LOOP;
    END IF;
  END IF;

  RETURN jsonb_build_object(
    'conflicts', v_conflicts,
    'blocked', v_blocked OR cardinality(v_unavailable) > 0,
    'required_approvers', to_jsonb(v_approvers),
    'unavailable_sources', to_jsonb(v_unavailable)
  );
END;
$$;

CREATE OR REPLACE FUNCTION notice.window_has_conflict(p_starts_at timestamptz, p_ends_at timestamptz)
RETURNS boolean
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v jsonb := notice.window_conflicts(p_starts_at, p_ends_at, NULL);
BEGIN
  RETURN jsonb_array_length(v->'conflicts') > 0
      OR jsonb_array_length(v->'unavailable_sources') > 0;
END;
$$;

-- Up to three conflict-free windows in the next 14 days (NF4.6).
CREATE OR REPLACE FUNCTION notice.suggest_windows(p_duration interval, p_count int DEFAULT 3)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_lead int := platform.setting_int('notice.lead_time_hours.planned_maintenance', 72);
  v_cursor timestamptz := date_trunc('hour', now()) + make_interval(hours => v_lead);
  v_limit timestamptz := now() + interval '14 days';
  v_found int := 0;
  v_result jsonb := '[]'::jsonb;
BEGIN
  IF p_duration < interval '5 minutes' THEN
    RETURN v_result;
  END IF;
  WHILE v_cursor + p_duration <= v_limit AND v_found < p_count LOOP
    IF NOT notice.window_has_conflict(v_cursor, v_cursor + p_duration) THEN
      v_result := v_result || jsonb_build_object('starts_at', v_cursor, 'ends_at', v_cursor + p_duration);
      v_found := v_found + 1;
      v_cursor := v_cursor + p_duration + interval '1 hour';
    ELSE
      v_cursor := v_cursor + interval '30 minutes';
    END IF;
  END LOOP;
  RETURN v_result;
END;
$$;

CREATE OR REPLACE FUNCTION notice.guard_window(p_window_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  w notice.windows;
  v jsonb;
BEGIN
  SELECT * INTO w FROM notice.windows WHERE id = p_window_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'window % not found', p_window_id USING ERRCODE = 'no_data_found';
  END IF;
  v := notice.window_conflicts(w.starts_at, w.ends_at, w.id);
  RETURN v || jsonb_build_object(
    'window_id', w.id,
    'starts_at', w.starts_at,
    'ends_at', w.ends_at,
    'impact', w.impact,
    'ok', NOT (v->>'blocked')::boolean,
    'suggestions', CASE
      WHEN jsonb_array_length(v->'conflicts') > 0
        THEN notice.suggest_windows(w.ends_at - w.starts_at, 3)
      ELSE '[]'::jsonb
    END
  );
END;
$$;

-- ============================================================
-- NOTICE API: DRAFT, APPROVE, PUBLISH, UPDATE, RESOLVE, DISMISS
-- ============================================================
ALTER TABLE notice.notices
  ADD COLUMN IF NOT EXISTS incident_id uuid REFERENCES assessment.incidents (id) ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS resit_url text,
  ADD COLUMN IF NOT EXISTS approval_id uuid REFERENCES core.approvals (id),
  ADD COLUMN IF NOT EXISTS breach_approved_by uuid REFERENCES auth.users (id),
  ADD COLUMN IF NOT EXISTS breach_approved_at timestamptz,
  ADD COLUMN IF NOT EXISTS phase_marker text;

CREATE OR REPLACE FUNCTION notice.fail(p_code text, p_detail text DEFAULT NULL)
RETURNS void
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  RAISE EXCEPTION '%', p_code USING ERRCODE = 'P0001', DETAIL = p_detail;
END;
$$;

CREATE OR REPLACE FUNCTION notice.require_system_admin()
RETURNS uuid
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_user uuid := auth.uid();
BEGIN
  IF v_user IS NULL THEN
    PERFORM notice.fail('authentication_required');
  END IF;
  IF NOT core.has_role('SystemAdmin') THEN
    RAISE EXCEPTION 'not authorised to manage notices'
      USING ERRCODE = 'insufficient_privilege';
  END IF;
  RETURN v_user;
END;
$$;

CREATE OR REPLACE FUNCTION notice.label_for(p_kind notice.kind)
RETURNS text
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT COALESCE(
    platform.settings_get('notice.labels') ->> p_kind::text,
    replace(p_kind::text, '_', ' ')
  );
$$;

CREATE OR REPLACE FUNCTION notice.create_window(
  p_starts_at timestamptz,
  p_ends_at timestamptz,
  p_impact notice.impact,
  p_reason text,
  p_release_id uuid DEFAULT NULL,
  p_components text[] DEFAULT '{}'
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_user uuid := notice.require_system_admin();
  v_id uuid;
  v_code text;
BEGIN
  IF p_ends_at <= p_starts_at THEN
    PERFORM notice.fail('invalid_window', 'ends_at must be after starts_at');
  END IF;
  IF p_ends_at - p_starts_at < interval '5 minutes' THEN
    PERFORM notice.fail('invalid_window', 'a window is at least five minutes long');
  END IF;
  IF p_release_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM platform.releases WHERE id = p_release_id) THEN
    PERFORM notice.fail('invalid_release', 'release record not found');
  END IF;
  FOREACH v_code IN ARRAY COALESCE(p_components, '{}') LOOP
    IF NOT EXISTS (SELECT 1 FROM notice.components WHERE code = v_code AND status = 'active') THEN
      PERFORM notice.fail('unknown_component', v_code);
    END IF;
  END LOOP;

  INSERT INTO notice.windows (starts_at, ends_at, impact, reason, release_id, created_by)
  VALUES (p_starts_at, p_ends_at, p_impact, p_reason, p_release_id, v_user)
  RETURNING id INTO v_id;

  INSERT INTO notice.window_components (window_id, component_code)
  SELECT v_id, unnest(COALESCE(p_components, '{}'))
  ON CONFLICT DO NOTHING;

  PERFORM core.audit('NOTICE_WINDOW_CREATED', 'notice.windows', v_id, NULL,
    jsonb_build_object('starts_at', p_starts_at, 'ends_at', p_ends_at,
                       'impact', p_impact, 'components', p_components));
  RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION notice.update_window(
  p_window_id uuid,
  p_starts_at timestamptz,
  p_ends_at timestamptz,
  p_impact notice.impact,
  p_reason text,
  p_release_id uuid DEFAULT NULL,
  p_components text[] DEFAULT NULL
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_user uuid := notice.require_system_admin();
  w notice.windows;
  v_before jsonb;
  v_code text;
BEGIN
  SELECT * INTO w FROM notice.windows WHERE id = p_window_id;
  IF NOT FOUND THEN
    PERFORM notice.fail('not_found', 'window');
  END IF;
  IF w.status <> 'draft' THEN
    PERFORM notice.fail('window_not_draft', 'only a draft window can change');
  END IF;
  IF p_ends_at <= p_starts_at OR p_ends_at - p_starts_at < interval '5 minutes' THEN
    PERFORM notice.fail('invalid_window', 'a window is at least five minutes long');
  END IF;
  v_before := to_jsonb(w);

  UPDATE notice.windows
  SET starts_at = p_starts_at, ends_at = p_ends_at, impact = p_impact,
      reason = p_reason, release_id = p_release_id, updated_at = now()
  WHERE id = p_window_id;

  IF p_components IS NOT NULL THEN
    FOREACH v_code IN ARRAY p_components LOOP
      IF NOT EXISTS (SELECT 1 FROM notice.components WHERE code = v_code AND status = 'active') THEN
        PERFORM notice.fail('unknown_component', v_code);
      END IF;
    END LOOP;
    -- approved: a window edit replaces its own component links
    DELETE FROM notice.window_components WHERE window_id = p_window_id;
    INSERT INTO notice.window_components (window_id, component_code)
    SELECT p_window_id, unnest(p_components)
    ON CONFLICT DO NOTHING;
  END IF;

  PERFORM core.audit('NOTICE_WINDOW_UPDATED', 'notice.windows', p_window_id, v_before,
    (SELECT to_jsonb(x) FROM notice.windows x WHERE x.id = p_window_id));
END;
$$;

CREATE OR REPLACE FUNCTION notice.create_notice(
  p_kind notice.kind,
  p_strip_text text,
  p_detail_text text DEFAULT '',
  p_starts_at timestamptz DEFAULT now(),
  p_ends_at timestamptz DEFAULT NULL,
  p_window_id uuid DEFAULT NULL,
  p_label text DEFAULT NULL,
  p_components text[] DEFAULT '{}',
  p_portals text[] DEFAULT NULL,
  p_roles core.role_type[] DEFAULT NULL,
  p_scope_type core.org_unit_type DEFAULT NULL,
  p_scope_id uuid DEFAULT NULL,
  p_dismissible boolean DEFAULT TRUE,
  p_notify boolean DEFAULT FALSE,
  p_next_update_at timestamptz DEFAULT NULL,
  p_template_code text DEFAULT NULL,
  p_breach_wording boolean DEFAULT FALSE,
  p_slot_ids uuid[] DEFAULT '{}',
  p_external_service_note text DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_user uuid := notice.require_system_admin();
  v_id uuid;
  v_strip text := notice.clean_text(p_strip_text);
  v_detail text := notice.clean_text(p_detail_text);
  v_portal text;
  v_role core.role_type;
  v_code text;
  v_has_external boolean := false;
  v_next_update timestamptz := p_next_update_at;
BEGIN
  PERFORM notice.assert_safe_text(v_strip);
  PERFORM notice.assert_safe_text(v_detail);
  IF v_strip = '' THEN
    PERFORM notice.fail('invalid_text', 'strip_text is required');
  END IF;
  IF char_length(v_strip) > 240 OR char_length(v_detail) > 2000 THEN
    PERFORM notice.fail('invalid_text', 'strip_text is at most 240 and detail_text at most 2000 characters');
  END IF;

  IF p_kind = 'planned_maintenance' THEN
    IF p_window_id IS NULL OR p_ends_at IS NULL THEN
      PERFORM notice.fail('invalid_window', 'planned maintenance needs a window and an end time');
    END IF;
    IF NOT EXISTS (SELECT 1 FROM notice.windows WHERE id = p_window_id) THEN
      PERFORM notice.fail('not_found', 'window');
    END IF;
  END IF;

  IF p_kind = 'disruption' AND v_next_update IS NULL THEN
    v_next_update := now() + make_interval(mins => platform.setting_int('notice.disruption_update_minutes', 30));
  END IF;

  FOREACH v_code IN ARRAY COALESCE(p_components, '{}') LOOP
    IF NOT EXISTS (SELECT 1 FROM notice.components WHERE code = v_code AND status = 'active') THEN
      PERFORM notice.fail('unknown_component', v_code);
    END IF;
    IF EXISTS (SELECT 1 FROM notice.components WHERE code = v_code AND is_external) THEN
      v_has_external := true;
    END IF;
  END LOOP;

  IF v_has_external AND COALESCE(btrim(p_external_service_note), '') = '' THEN
    PERFORM notice.fail('external_service_note_required',
      'a notice about an external service must say so plainly (NF2.7)');
  END IF;

  IF p_template_code IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM notice.templates WHERE code = p_template_code AND status = 'approved'
  ) THEN
    PERFORM notice.fail('unknown_template', p_template_code);
  END IF;

  INSERT INTO notice.notices (
    kind, label, strip_text, detail_text, starts_at, ends_at, next_update_at,
    window_id, template_code, dismissible, notify, breach_wording,
    external_service_note, created_by
  ) VALUES (
    p_kind, COALESCE(p_label, notice.label_for(p_kind)), v_strip, v_detail,
    p_starts_at, p_ends_at, v_next_update, p_window_id, p_template_code,
    p_dismissible, p_notify, p_breach_wording,
    NULLIF(btrim(COALESCE(p_external_service_note, '')), ''), v_user
  )
  RETURNING id INTO v_id;

  IF p_portals IS NULL OR cardinality(p_portals) = 0 THEN
    IF p_roles IS NULL OR cardinality(p_roles) = 0 THEN
      INSERT INTO notice.audiences (notice_id, portal, role_type, scope_type, scope_id)
      VALUES (v_id, NULL, NULL, p_scope_type, p_scope_id);
    ELSE
      FOREACH v_role IN ARRAY p_roles LOOP
        INSERT INTO notice.audiences (notice_id, portal, role_type, scope_type, scope_id)
        VALUES (v_id, NULL, v_role, p_scope_type, p_scope_id);
      END LOOP;
    END IF;
  ELSE
    FOREACH v_portal IN ARRAY p_portals LOOP
      IF p_roles IS NULL OR cardinality(p_roles) = 0 THEN
        INSERT INTO notice.audiences (notice_id, portal, role_type, scope_type, scope_id)
        VALUES (v_id, v_portal::notice.portal, NULL, p_scope_type, p_scope_id);
      ELSE
        FOREACH v_role IN ARRAY p_roles LOOP
          INSERT INTO notice.audiences (notice_id, portal, role_type, scope_type, scope_id)
          VALUES (v_id, v_portal::notice.portal, v_role, p_scope_type, p_scope_id);
        END LOOP;
      END IF;
    END LOOP;
  END IF;

  INSERT INTO notice.notice_components (notice_id, component_code)
  SELECT v_id, unnest(COALESCE(p_components, '{}'))
  ON CONFLICT DO NOTHING;

  IF p_slot_ids IS NOT NULL AND cardinality(p_slot_ids) > 0 THEN
    IF EXISTS (
      SELECT 1 FROM unnest(p_slot_ids) s
      WHERE NOT EXISTS (SELECT 1 FROM assessment.assessment_slots sl WHERE sl.id = s)
    ) THEN
      PERFORM notice.fail('unknown_slot', 'assessment slot not found');
    END IF;
    INSERT INTO notice.notice_slots (notice_id, slot_id)
    SELECT v_id, unnest(p_slot_ids)
    ON CONFLICT DO NOTHING;
  END IF;

  PERFORM core.audit('NOTICE_CREATED', 'notice.notices', v_id, NULL,
    jsonb_build_object('kind', p_kind, 'strip_text', v_strip, 'revision', 1));
  RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION notice.submit_notice(p_notice_id uuid)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_user uuid := notice.require_system_admin();
  n notice.notices;
  v_guard jsonb;
  v_lead_hours numeric;
  v_required int;
  v_approval uuid;
  v_expiry_days int := platform.setting_int('notice.approval_expiry_days', 7);
BEGIN
  SELECT * INTO n FROM notice.notices WHERE id = p_notice_id;
  IF NOT FOUND THEN
    PERFORM notice.fail('not_found', 'notice');
  END IF;
  IF n.status <> 'draft' THEN
    PERFORM notice.fail('notice_not_draft', n.status::text);
  END IF;

  IF n.kind = 'planned_maintenance' THEN
    v_lead_hours := EXTRACT(EPOCH FROM (n.starts_at - now())) / 3600.0;
    v_required := platform.setting_int('notice.lead_time_hours.planned_maintenance', 72);
    IF v_lead_hours < v_required AND NOT n.emergency THEN
      PERFORM notice.fail('lead_time_violation',
        format('planned maintenance needs %s hours notice; mark it emergency with a reason and a second approver', v_required));
    END IF;
    v_guard := notice.window_conflicts(n.starts_at, n.ends_at, n.window_id);
    IF jsonb_array_length(v_guard->'unavailable_sources') > 0 THEN
      PERFORM notice.fail('source_unavailable', v_guard->>'unavailable_sources');
    END IF;
    IF (v_guard->>'blocked')::boolean THEN
      PERFORM notice.fail('protected_period_conflict', v_guard->>'conflicts');
    END IF;
  END IF;

  INSERT INTO core.approvals (action, requester_id, status, expires_at)
  VALUES ('notice.publish', v_user, 'pending', now() + make_interval(days => v_expiry_days))
  RETURNING id INTO v_approval;

  UPDATE notice.notices
  SET status = 'pending_approval', approval_id = v_approval, updated_at = now()
  WHERE id = p_notice_id;

  PERFORM core.audit('NOTICE_SUBMITTED', 'notice.notices', p_notice_id,
    jsonb_build_object('status', n.status),
    jsonb_build_object('status', 'pending_approval', 'approval_id', v_approval));

  RETURN v_approval;
END;
$$;

CREATE OR REPLACE FUNCTION notice.approve_notice(p_notice_id uuid, p_reason text DEFAULT NULL)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_user uuid := auth.uid();
  n notice.notices;
  a core.approvals;
  v_guard jsonb;
  v_conflict jsonb;
  v_allowed jsonb := COALESCE(platform.settings_get('notice.approvers'),
                              '["AcademicDirector","Registrar","FinanceOfficer","AdmissionOfficer"]'::jsonb);
  v_is_approver boolean := false;
  v_role text;
BEGIN
  IF v_user IS NULL THEN
    PERFORM notice.fail('authentication_required');
  END IF;
  SELECT * INTO n FROM notice.notices WHERE id = p_notice_id;
  IF NOT FOUND THEN
    PERFORM notice.fail('not_found', 'notice');
  END IF;
  IF n.status <> 'pending_approval' THEN
    PERFORM notice.fail('notice_not_pending', n.status::text);
  END IF;
  SELECT * INTO a FROM core.approvals WHERE id = n.approval_id;
  IF NOT FOUND OR a.status <> 'pending' THEN
    PERFORM notice.fail('approval_not_pending');
  END IF;
  IF a.requester_id = v_user THEN
    PERFORM notice.fail('same_approver', 'the approver must not be the requester');
  END IF;
  FOR v_role IN SELECT jsonb_array_elements_text(v_allowed) LOOP
    IF core.has_role(v_role::core.role_type) THEN
      v_is_approver := true;
    END IF;
  END LOOP;
  IF NOT v_is_approver THEN
    RAISE EXCEPTION 'not an approver for a notice' USING ERRCODE = 'insufficient_privilege';
  END IF;
  IF n.breach_wording AND (n.breach_cleared_by IS NULL OR n.breach_approved_by IS NULL) THEN
    PERFORM notice.fail('breach_wording_pending',
      'the DPO must clear the wording and the Academic Director must approve it');
  END IF;

  IF n.window_id IS NOT NULL THEN
    v_guard := notice.window_conflicts(n.starts_at, n.ends_at, n.window_id);
    IF jsonb_array_length(v_guard->'unavailable_sources') > 0 THEN
      PERFORM notice.fail('source_unavailable', v_guard->>'unavailable_sources');
    END IF;
    IF (v_guard->>'blocked')::boolean THEN
      PERFORM notice.fail('protected_period_conflict', v_guard->>'conflicts');
    END IF;
    FOR v_conflict IN SELECT jsonb_array_elements(v_guard->'conflicts') LOOP
      IF (v_conflict->>'action') = 'require_approval' AND NOT (v_conflict->>'overridden')::boolean THEN
        IF NOT (core.has_role((v_conflict->>'approver_role')::core.role_type)
                OR (v_conflict->>'approver_role_2' IS NOT NULL
                    AND core.has_role((v_conflict->>'approver_role_2')::core.role_type))) THEN
          PERFORM notice.fail('protected_period_conflict',
            format('rule %s needs %s to approve', v_conflict->>'rule', v_conflict->>'approver_role'));
        END IF;
        INSERT INTO notice.overrides (window_id, rule_id, reason, approved_by)
        VALUES (n.window_id, (v_conflict->>'rule_id')::uuid,
                COALESCE(NULLIF(btrim(COALESCE(p_reason, '')), ''), 'approved with the notice'),
                v_user)
        ON CONFLICT (window_id, rule_id) DO UPDATE
          SET reason = EXCLUDED.reason, approved_by = EXCLUDED.approved_by, at = now();
        PERFORM core.audit('NOTICE_OVERRIDE_GRANTED', 'notice.overrides', NULL, NULL,
          jsonb_build_object('window_id', n.window_id, 'rule_id', v_conflict->>'rule_id',
                             'reason', p_reason));
      END IF;
    END LOOP;
  END IF;

  UPDATE core.approvals
  SET status = 'approved', approver_1_id = v_user, decided_at = now()
  WHERE id = a.id;

  UPDATE notice.notices
  SET status = 'scheduled', approved_by = v_user, approved_at = now(), updated_at = now()
  WHERE id = p_notice_id;

  IF n.window_id IS NOT NULL THEN
    UPDATE notice.windows SET status = 'approved', updated_at = now() WHERE id = n.window_id;
  END IF;

  PERFORM core.audit('NOTICE_APPROVED', 'notice.notices', p_notice_id,
    jsonb_build_object('status', 'pending_approval'),
    jsonb_build_object('status', 'scheduled', 'approved_by', v_user));
END;
$$;

CREATE OR REPLACE FUNCTION notice.reject_notice(p_notice_id uuid, p_reason text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_user uuid := auth.uid();
  n notice.notices;
BEGIN
  IF v_user IS NULL THEN
    PERFORM notice.fail('authentication_required');
  END IF;
  SELECT * INTO n FROM notice.notices WHERE id = p_notice_id;
  IF NOT FOUND THEN
    PERFORM notice.fail('not_found', 'notice');
  END IF;
  IF n.status <> 'pending_approval' THEN
    PERFORM notice.fail('notice_not_pending', n.status::text);
  END IF;
  IF n.created_by = v_user THEN
    PERFORM notice.fail('same_approver', 'the approver must not be the requester');
  END IF;
  IF COALESCE(btrim(p_reason), '') = '' THEN
    PERFORM notice.fail('reason_required');
  END IF;

  UPDATE core.approvals
  SET status = 'rejected', approver_1_id = v_user, decided_at = now()
  WHERE id = n.approval_id;

  UPDATE notice.notices SET status = 'draft', updated_at = now() WHERE id = p_notice_id;

  PERFORM core.audit('NOTICE_REJECTED', 'notice.notices', p_notice_id,
    jsonb_build_object('status', 'pending_approval'),
    jsonb_build_object('status', 'draft', 'reason', p_reason));
END;
$$;

CREATE OR REPLACE FUNCTION notice.clear_breach_wording(p_notice_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_user uuid := auth.uid();
BEGIN
  IF v_user IS NULL OR NOT core.has_role('DataProtectionOfficer') THEN
    RAISE EXCEPTION 'only the Data Protection Officer may clear breach wording'
      USING ERRCODE = 'insufficient_privilege';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM notice.notices WHERE id = p_notice_id AND breach_wording) THEN
    PERFORM notice.fail('not_found', 'breach-wording notice');
  END IF;
  UPDATE notice.notices
  SET breach_cleared_by = v_user, breach_cleared_at = now(), updated_at = now()
  WHERE id = p_notice_id;
  PERFORM core.audit('NOTICE_BREACH_WORDING_CLEARED', 'notice.notices', p_notice_id, NULL,
    jsonb_build_object('cleared_by', v_user));
END;
$$;

CREATE OR REPLACE FUNCTION notice.approve_breach_wording(p_notice_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_user uuid := auth.uid();
  n notice.notices;
BEGIN
  IF v_user IS NULL OR NOT core.has_role('AcademicDirector') THEN
    RAISE EXCEPTION 'only the Academic Director may approve breach wording'
      USING ERRCODE = 'insufficient_privilege';
  END IF;
  SELECT * INTO n FROM notice.notices WHERE id = p_notice_id;
  IF NOT FOUND THEN
    PERFORM notice.fail('not_found', 'notice');
  END IF;
  IF n.breach_cleared_by IS NULL THEN
    PERFORM notice.fail('breach_wording_pending', 'the DPO must clear the wording first');
  END IF;
  UPDATE notice.notices
  SET breach_approved_by = v_user, breach_approved_at = now(), updated_at = now()
  WHERE id = p_notice_id;
  PERFORM core.audit('NOTICE_BREACH_WORDING_APPROVED', 'notice.notices', p_notice_id, NULL,
    jsonb_build_object('approved_by', v_user));
END;
$$;

CREATE OR REPLACE FUNCTION notice.publish_notice(p_notice_id uuid)
RETURNS int
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_user uuid := notice.require_system_admin();
  n notice.notices;
  v_revision int;
BEGIN
  SELECT * INTO n FROM notice.notices WHERE id = p_notice_id;
  IF NOT FOUND THEN
    PERFORM notice.fail('not_found', 'notice');
  END IF;
  IF n.status <> 'draft' THEN
    PERFORM notice.fail('notice_not_draft', n.status::text);
  END IF;
  IF n.kind = 'planned_maintenance' THEN
    PERFORM notice.fail('approval_required', 'planned maintenance is published by the scheduler after approval');
  END IF;
  IF n.breach_wording AND (n.breach_cleared_by IS NULL OR n.breach_approved_by IS NULL) THEN
    PERFORM notice.fail('breach_wording_pending',
      'the DPO must clear the wording and the Academic Director must approve it');
  END IF;

  UPDATE notice.notices
  SET status = 'active',
      published_at = now(),
      starts_at = CASE WHEN kind = 'disruption' THEN LEAST(starts_at, now()) ELSE starts_at END,
      next_update_at = CASE WHEN kind = 'disruption'
                            THEN COALESCE(next_update_at,
                              now() + make_interval(mins => platform.setting_int('notice.disruption_update_minutes', 30)))
                            ELSE next_update_at END,
      phase_marker = notice.phase(kind, 'active',
                                  CASE WHEN kind = 'disruption' THEN LEAST(starts_at, now()) ELSE starts_at END,
                                  ends_at, next_update_at, NULL, NULL),
      updated_at = now()
  WHERE id = p_notice_id
  RETURNING revision INTO v_revision;

  PERFORM notice.publish_snapshot();
  IF n.notify THEN
    PERFORM notice.enqueue_service_notices(p_notice_id);
  END IF;

  PERFORM core.audit('NOTICE_PUBLISHED', 'notice.notices', p_notice_id,
    jsonb_build_object('status', 'draft'),
    jsonb_build_object('status', 'active', 'published_at', now()));
  RETURN v_revision;
END;
$$;

CREATE OR REPLACE FUNCTION notice.add_update(
  p_notice_id uuid,
  p_text text,
  p_new_phase text DEFAULT NULL
)
RETURNS int
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_user uuid := notice.require_system_admin();
  n notice.notices;
  v_text text := notice.clean_text(p_text);
  v_revision int;
BEGIN
  IF p_new_phase = 'resolved' THEN
    PERFORM notice.resolve_notice(p_notice_id, v_text);
    SELECT revision INTO v_revision FROM notice.notices WHERE id = p_notice_id;
    RETURN v_revision;
  END IF;

  SELECT * INTO n FROM notice.notices WHERE id = p_notice_id;
  IF NOT FOUND THEN
    PERFORM notice.fail('not_found', 'notice');
  END IF;
  IF n.status <> 'active' THEN
    PERFORM notice.fail('notice_not_active', n.status::text);
  END IF;
  PERFORM notice.assert_safe_text(v_text);
  IF v_text = '' THEN
    PERFORM notice.fail('invalid_text', 'update text is required');
  END IF;

  UPDATE notice.notices
  SET revision = revision + 1,
      next_update_at = CASE WHEN kind = 'disruption'
                            THEN now() + make_interval(mins => platform.setting_int('notice.disruption_update_minutes', 30))
                            ELSE next_update_at END,
      phase_marker = notice.phase(kind, 'active', starts_at, ends_at,
                                  CASE WHEN kind = 'disruption'
                                       THEN now() + make_interval(mins => platform.setting_int('notice.disruption_update_minutes', 30))
                                       ELSE next_update_at END,
                                  resolved_at, cancelled_at),
      updated_at = now()
  WHERE id = p_notice_id
  RETURNING revision INTO v_revision;

  INSERT INTO notice.updates (notice_id, author_user_id, text, new_phase, revision)
  VALUES (p_notice_id, v_user, v_text, p_new_phase, v_revision);

  PERFORM notice.publish_snapshot();
  IF n.notify THEN
    PERFORM notice.enqueue_service_notices(p_notice_id);
  END IF;

  PERFORM core.audit('NOTICE_UPDATED', 'notice.notices', p_notice_id,
    jsonb_build_object('revision', n.revision),
    jsonb_build_object('revision', v_revision, 'text', v_text, 'new_phase', p_new_phase));
  RETURN v_revision;
END;
$$;

CREATE OR REPLACE FUNCTION notice.resolve_notice(p_notice_id uuid, p_text text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_user uuid := notice.require_system_admin();
  n notice.notices;
  v_text text := notice.clean_text(p_text);
  v_revision int;
BEGIN
  SELECT * INTO n FROM notice.notices WHERE id = p_notice_id;
  IF NOT FOUND THEN
    PERFORM notice.fail('not_found', 'notice');
  END IF;
  IF n.status <> 'active' THEN
    PERFORM notice.fail('notice_not_active', n.status::text);
  END IF;
  PERFORM notice.assert_safe_text(v_text);
  IF v_text = '' THEN
    PERFORM notice.fail('invalid_text', 'resolved text is required');
  END IF;

  UPDATE notice.notices
  SET status = 'resolved', resolved_at = now(), resolved_text = v_text,
      revision = revision + 1, phase_marker = 'resolved', updated_at = now()
  WHERE id = p_notice_id
  RETURNING revision INTO v_revision;

  INSERT INTO notice.updates (notice_id, author_user_id, text, new_phase, revision)
  VALUES (p_notice_id, v_user, v_text, 'resolved', v_revision);

  PERFORM notice.publish_snapshot();
  PERFORM core.audit('NOTICE_RESOLVED', 'notice.notices', p_notice_id,
    jsonb_build_object('status', n.status),
    jsonb_build_object('status', 'resolved', 'text', v_text));
END;
$$;

CREATE OR REPLACE FUNCTION notice.extend_notice(
  p_notice_id uuid,
  p_new_ends_at timestamptz,
  p_text text
)
RETURNS int
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_user uuid := notice.require_system_admin();
  n notice.notices;
  v_text text := notice.clean_text(p_text);
  v_guard jsonb;
  v_revision int;
BEGIN
  SELECT * INTO n FROM notice.notices WHERE id = p_notice_id;
  IF NOT FOUND THEN
    PERFORM notice.fail('not_found', 'notice');
  END IF;
  IF n.status NOT IN ('scheduled', 'active') THEN
    PERFORM notice.fail('notice_not_live', n.status::text);
  END IF;
  IF p_new_ends_at <= n.starts_at THEN
    PERFORM notice.fail('invalid_window', 'the new end must be after the start');
  END IF;
  PERFORM notice.assert_safe_text(v_text);

  IF n.window_id IS NOT NULL THEN
    v_guard := notice.window_conflicts(n.starts_at, p_new_ends_at, n.window_id);
    IF (v_guard->>'blocked')::boolean THEN
      PERFORM notice.fail('protected_period_conflict', v_guard->>'conflicts');
    END IF;
    UPDATE notice.windows SET ends_at = p_new_ends_at, updated_at = now() WHERE id = n.window_id;
  END IF;

  UPDATE notice.notices
  SET ends_at = p_new_ends_at, revision = revision + 1, updated_at = now()
  WHERE id = p_notice_id
  RETURNING revision INTO v_revision;

  INSERT INTO notice.updates (notice_id, author_user_id, text, new_phase, revision)
  VALUES (p_notice_id, v_user, COALESCE(NULLIF(v_text, ''), 'The end time has changed.'), NULL, v_revision);

  PERFORM notice.publish_snapshot();
  IF n.notify THEN
    PERFORM notice.enqueue_service_notices(p_notice_id);
  END IF;
  PERFORM core.audit('NOTICE_EXTENDED', 'notice.notices', p_notice_id,
    jsonb_build_object('ends_at', n.ends_at),
    jsonb_build_object('ends_at', p_new_ends_at, 'text', v_text));
  RETURN v_revision;
END;
$$;

CREATE OR REPLACE FUNCTION notice.cancel_notice(p_notice_id uuid, p_reason text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_user uuid := notice.require_system_admin();
  n notice.notices;
BEGIN
  SELECT * INTO n FROM notice.notices WHERE id = p_notice_id;
  IF NOT FOUND THEN
    PERFORM notice.fail('not_found', 'notice');
  END IF;
  IF n.status NOT IN ('draft', 'pending_approval', 'scheduled', 'active') THEN
    PERFORM notice.fail('notice_cannot_cancel', n.status::text);
  END IF;
  IF COALESCE(btrim(p_reason), '') = '' THEN
    PERFORM notice.fail('reason_required');
  END IF;

  UPDATE notice.notices
  SET status = 'cancelled', cancelled_at = now(), cancelled_reason = p_reason,
      revision = revision + 1, phase_marker = 'cancelled', updated_at = now()
  WHERE id = p_notice_id;

  IF n.window_id IS NOT NULL THEN
    UPDATE notice.windows SET status = 'cancelled', updated_at = now() WHERE id = n.window_id;
  END IF;

  PERFORM notice.publish_snapshot();
  PERFORM core.audit('NOTICE_CANCELLED', 'notice.notices', p_notice_id,
    jsonb_build_object('status', n.status),
    jsonb_build_object('status', 'cancelled', 'reason', p_reason));
END;
$$;

CREATE OR REPLACE FUNCTION notice.dismiss(p_notice_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_user uuid := auth.uid();
  n notice.notices;
  v_phase text;
BEGIN
  IF v_user IS NULL THEN
    PERFORM notice.fail('authentication_required');
  END IF;
  SELECT * INTO n FROM notice.notices WHERE id = p_notice_id;
  IF NOT FOUND THEN
    PERFORM notice.fail('not_found', 'notice');
  END IF;
  IF NOT notice.is_visible(n.status, n.resolved_at, n.cancelled_at) THEN
    PERFORM notice.fail('not_visible');
  END IF;
  v_phase := notice.phase(n.kind, n.status, n.starts_at, n.ends_at, n.next_update_at,
                          n.resolved_at, n.cancelled_at);
  IF NOT n.dismissible THEN
    PERFORM notice.fail('not_dismissible', 'this notice can only be collapsed');
  END IF;
  IF v_phase IN ('in_progress', 'open', 'update') THEN
    PERFORM notice.fail('not_dismissible', 'in-progress maintenance and disruptions cannot be dismissed');
  END IF;

  INSERT INTO notice.dismissals (user_id, notice_id, revision)
  VALUES (v_user, p_notice_id, n.revision)
  ON CONFLICT (user_id, notice_id, revision) DO NOTHING;

  PERFORM core.audit('NOTICE_DISMISSED', 'notice.dismissals', p_notice_id, NULL,
    jsonb_build_object('revision', n.revision));
END;
$$;

-- ============================================================
-- AUDIENCE: WHO SEES A NOTICE (NF3, server-side scope)
-- ============================================================
CREATE OR REPLACE FUNCTION notice.audience_user_ids(p_notice_id uuid)
RETURNS SETOF uuid
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT DISTINCT p.user_id
  FROM core.profiles p
  WHERE p.status = 'active'
    AND EXISTS (
      SELECT 1
      FROM notice.audiences a
      WHERE a.notice_id = p_notice_id
        AND (
          a.role_type IS NULL
          OR EXISTS (
            SELECT 1 FROM core.role_assignments ra
            WHERE ra.user_id = p.user_id
              AND ra.role_type = a.role_type
              AND ra.status = 'active'
              AND ra.scope_start_date <= CURRENT_DATE
              AND (ra.scope_end_date IS NULL OR ra.scope_end_date >= CURRENT_DATE)
          )
        )
        AND (
          a.scope_type IS NULL
          OR (a.scope_type = 'Section' AND EXISTS (
            SELECT 1 FROM academic.seat_allocations sa
            WHERE sa.student_id = p.user_id AND sa.section_id = a.scope_id))
          OR EXISTS (
            SELECT 1 FROM admissions.enrolments e
            WHERE e.student_id = p.user_id
              AND e.status::text = 'active'
              AND (
                (a.scope_type = 'Cohort' AND e.level_run_id IN (
                  SELECT lr.id FROM academic.level_runs lr WHERE lr.cohort_id = a.scope_id))
                OR (a.scope_type = 'ProgrammeFamily' AND e.family_id = a.scope_id)
                OR (a.scope_type = 'Programme' AND e.programme_id = a.scope_id)
              )
          )
          OR EXISTS (
            SELECT 1 FROM core.role_assignments ra2
            WHERE ra2.user_id = p.user_id
              AND ra2.status = 'active'
              AND ra2.org_unit_type = a.scope_type
              AND ra2.org_unit_id = a.scope_id
          )
        )
    );
$$;

CREATE OR REPLACE FUNCTION notice.audience_preview(p_notice_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_total int;
  v_students int;
  v_staff int;
  v_roles jsonb;
  v_portals jsonb;
BEGIN
  IF NOT EXISTS (SELECT 1 FROM notice.notices WHERE id = p_notice_id) THEN
    PERFORM notice.fail('not_found', 'notice');
  END IF;
  SELECT count(*)::int INTO v_total FROM notice.audience_user_ids(p_notice_id);
  SELECT count(*)::int INTO v_students
  FROM notice.audience_user_ids(p_notice_id) u
  JOIN core.profiles p ON p.user_id = u
  WHERE p.kind IN ('student', 'applicant');
  SELECT count(*)::int INTO v_staff
  FROM notice.audience_user_ids(p_notice_id) u
  JOIN core.profiles p ON p.user_id = u
  WHERE p.kind = 'staff';

  SELECT COALESCE(jsonb_object_agg(role_type, cnt), '{}'::jsonb) INTO v_roles
  FROM (
    SELECT ra.role_type::text AS role_type, count(DISTINCT ra.user_id)::int AS cnt
    FROM notice.audience_user_ids(p_notice_id) u
    JOIN core.role_assignments ra ON ra.user_id = u AND ra.status = 'active'
    GROUP BY ra.role_type
  ) r;

  SELECT COALESCE(jsonb_agg(DISTINCT a.portal::text), '[]'::jsonb) INTO v_portals
  FROM notice.audiences a
  WHERE a.notice_id = p_notice_id AND a.portal IS NOT NULL;

  RETURN jsonb_build_object(
    'total_people', v_total,
    'students', v_students,
    'staff', v_staff,
    'by_role', v_roles,
    'by_portal', v_portals
  );
END;
$$;

CREATE OR REPLACE FUNCTION notice.my_notices(
  p_portal text DEFAULT NULL,
  p_component text DEFAULT NULL
)
RETURNS TABLE (
  notice_id uuid,
  notice_revision int,
  notice_kind notice.kind,
  notice_phase text,
  notice_label text,
  notice_strip_text text,
  notice_detail_text text,
  notice_starts_at timestamptz,
  notice_ends_at timestamptz,
  notice_next_update_at timestamptz,
  notice_components text[],
  notice_portals text[],
  notice_dismissible boolean,
  notice_external_note text,
  notice_resolved_text text,
  notice_updated_at timestamptz,
  notice_dismissed boolean,
  notice_resit_url text
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_user uuid := auth.uid();
  v_roles core.role_type[];
  v_run uuid;
  v_section uuid;
  v_cohort uuid;
  v_family uuid;
  v_programme uuid;
  v_is_staff boolean := false;
BEGIN
  IF v_user IS NOT NULL THEN
    SELECT array_agg(DISTINCT ra.role_type) INTO v_roles
    FROM core.role_assignments ra
    WHERE ra.user_id = v_user AND ra.status = 'active'
      AND ra.scope_start_date <= CURRENT_DATE
      AND (ra.scope_end_date IS NULL OR ra.scope_end_date >= CURRENT_DATE);

    SELECT EXISTS (SELECT 1 FROM core.profiles p WHERE p.user_id = v_user AND p.kind = 'staff')
      INTO v_is_staff;

    SELECT e.level_run_id, e.family_id, e.programme_id
      INTO v_run, v_family, v_programme
    FROM admissions.enrolments e
    WHERE e.student_id = v_user AND e.status::text = 'active'
    ORDER BY e.created_at DESC
    LIMIT 1;

    IF v_run IS NULL THEN
      SELECT sa.level_run_id INTO v_run
      FROM academic.seat_allocations sa
      WHERE sa.student_id = v_user
      ORDER BY sa.created_at DESC
      LIMIT 1;
    END IF;

    IF v_run IS NOT NULL THEN
      SELECT lr.cohort_id, lr.family_id INTO v_cohort, v_family
      FROM academic.level_runs lr WHERE lr.id = v_run;
      SELECT c.programme_id INTO v_programme
      FROM academic.cohorts c WHERE c.id = v_cohort;
      SELECT sa.section_id INTO v_section
      FROM academic.seat_allocations sa
      WHERE sa.student_id = v_user AND sa.level_run_id = v_run
      LIMIT 1;
    END IF;
  END IF;

  RETURN QUERY
  SELECT s.id, s.revision, s.kind, s.phase, s.label, s.strip_text, s.detail_text,
         s.starts_at, s.ends_at, s.next_update_at,
         COALESCE((SELECT array_agg(nc.component_code ORDER BY nc.component_code)
                   FROM notice.notice_components nc WHERE nc.notice_id = s.id), '{}'::text[]),
         COALESCE((SELECT array_agg(DISTINCT a.portal::text)
                   FROM notice.audiences a
                   WHERE a.notice_id = s.id AND a.portal IS NOT NULL), '{}'::text[]),
         s.dismissible, s.external_service_note, s.resolved_text, s.updated_at,
         EXISTS (SELECT 1 FROM notice.dismissals d
                 WHERE d.user_id = v_user AND d.notice_id = s.id AND d.revision = s.revision),
         s.resit_url
  FROM (
    SELECT n.*,
           notice.phase(n.kind, n.status, n.starts_at, n.ends_at, n.next_update_at,
                        n.resolved_at, n.cancelled_at) AS phase
    FROM notice.notices n
    WHERE notice.is_visible(n.status, n.resolved_at, n.cancelled_at)
      AND EXISTS (
        SELECT 1 FROM notice.audiences a
        WHERE a.notice_id = n.id
          AND (a.portal IS NULL OR p_portal IS NULL OR a.portal::text = p_portal)
          AND (a.role_type IS NULL OR a.role_type = ANY (v_roles))
          AND (
            a.scope_type IS NULL
            OR (v_section IS NOT NULL AND a.scope_type = 'Section' AND a.scope_id = v_section)
            OR (v_cohort IS NOT NULL AND a.scope_type = 'Cohort' AND a.scope_id = v_cohort)
            OR (v_family IS NOT NULL AND a.scope_type = 'ProgrammeFamily' AND a.scope_id = v_family)
            OR (v_programme IS NOT NULL AND a.scope_type = 'Programme' AND a.scope_id = v_programme)
            OR (v_is_staff AND core.in_scope(a.scope_type, a.scope_id))
          )
      )
      AND (
        p_component IS NULL
        OR NOT EXISTS (SELECT 1 FROM notice.notice_components nc WHERE nc.notice_id = n.id)
        OR EXISTS (SELECT 1 FROM notice.notice_components nc
                   WHERE nc.notice_id = n.id AND nc.component_code = p_component)
      )
      AND (
        NOT EXISTS (SELECT 1 FROM notice.notice_slots ns WHERE ns.notice_id = n.id)
        OR v_is_staff
        OR EXISTS (
          SELECT 1 FROM notice.notice_slots ns
          JOIN assessment.exam_instances ei ON ei.slot_id = ns.slot_id
          WHERE ns.notice_id = n.id AND ei.student_id = v_user
        )
      )
      AND NOT EXISTS (
        SELECT 1 FROM notice.dismissals d
        WHERE d.user_id = v_user AND d.notice_id = n.id AND d.revision = n.revision
      )
  ) s
  WHERE s.phase <> 'expired'
  ORDER BY
    CASE s.kind WHEN 'disruption' THEN 0 ELSE 1 END,
    CASE s.phase
      WHEN 'open' THEN 0 WHEN 'update' THEN 1 WHEN 'in_progress' THEN 2
      WHEN 'upcoming' THEN 3 WHEN 'finished' THEN 4 WHEN 'resolved' THEN 5 ELSE 6 END,
    s.starts_at;
END;
$$;

-- ============================================================
-- OUTAGE-PROOF FEED AND SNAPSHOT (NF6)
-- ============================================================
CREATE OR REPLACE FUNCTION notice.public_feed()
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_notices jsonb;
  v_payload jsonb;
  v_checksum text;
BEGIN
  SELECT COALESCE(jsonb_agg(jsonb_build_object(
           'id', s.id,
           'revision', s.revision,
           'kind', s.kind,
           'phase', s.phase,
           'label', s.label,
           'strip_text', s.strip_text,
           'detail_text', s.detail_text,
           'starts_at', to_char(s.starts_at AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
           'ends_at', CASE WHEN s.ends_at IS NULL THEN NULL
                           ELSE to_char(s.ends_at AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"') END,
           'next_update_at', CASE WHEN s.next_update_at IS NULL THEN NULL
                                  ELSE to_char(s.next_update_at AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"') END,
           'components', COALESCE((SELECT array_agg(nc.component_code ORDER BY nc.component_code)
                                   FROM notice.notice_components nc WHERE nc.notice_id = s.id), '{}'::text[]),
           'portals', COALESCE((SELECT array_agg(DISTINCT a.portal::text)
                                FROM notice.audiences a
                                WHERE a.notice_id = s.id AND a.portal IS NOT NULL), '{}'::text[]),
           'dismissible', s.dismissible,
           'external', s.external_service_note IS NOT NULL,
           'external_service_note', s.external_service_note,
           'resolved_text', s.resolved_text,
           'incident_id', s.incident_id,
           'resit_url', s.resit_url
         ) ORDER BY s.kind, s.starts_at), '[]'::jsonb)
    INTO v_notices
  FROM (
    SELECT n.*,
           notice.phase(n.kind, n.status, n.starts_at, n.ends_at, n.next_update_at,
                        n.resolved_at, n.cancelled_at) AS phase
    FROM notice.notices n
    WHERE notice.is_visible(n.status, n.resolved_at, n.cancelled_at)
      AND EXISTS (
        SELECT 1 FROM notice.audiences a
        WHERE a.notice_id = n.id
          AND a.role_type IS NULL
          AND a.scope_type IS NULL
          AND a.scope_id IS NULL
      )
      AND NOT EXISTS (SELECT 1 FROM notice.notice_slots ns WHERE ns.notice_id = n.id)
    ORDER BY n.starts_at
    LIMIT platform.setting_int('notice.feed_max', 20)
  ) s;

  WHILE octet_length(v_notices::text) > 10240 AND jsonb_array_length(v_notices) > 1 LOOP
    v_notices := v_notices - (jsonb_array_length(v_notices) - 1);
  END LOOP;

  v_payload := jsonb_build_object(
    'version', 1,
    'generated_at', to_char(now() AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
    'ttl_seconds', platform.setting_int('notice.poll_seconds', 60),
    'notices', v_notices
  );
  v_checksum := notice.payload_checksum(v_payload);
  RETURN v_payload || jsonb_build_object('checksum', v_checksum);
END;
$$;

CREATE OR REPLACE FUNCTION notice.publish_snapshot()
RETURNS int
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_payload jsonb;
  v_checksum text;
  v_version int;
  v_id uuid;
BEGIN
  IF auth.uid() IS NOT NULL AND NOT core.has_role('SystemAdmin') THEN
    RAISE EXCEPTION 'only the publisher may write the notice snapshot'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  v_payload := notice.public_feed();
  v_checksum := v_payload->>'checksum';
  v_version := COALESCE((SELECT max(version) FROM notice.snapshots), 0) + 1;

  INSERT INTO notice.snapshots (version, etag, payload, checksum)
  VALUES (v_version, v_checksum, v_payload, v_checksum)
  RETURNING id INTO v_id;

  PERFORM core.audit('NOTICE_SNAPSHOT_PUBLISHED', 'notice.snapshots', v_id, NULL,
    jsonb_build_object('version', v_version, 'checksum', v_checksum));
  RETURN v_version;
END;
$$;

CREATE OR REPLACE FUNCTION notice.verify_snapshot(p_version int)
RETURNS boolean
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_payload jsonb;
  v_checksum text;
BEGIN
  SELECT payload, checksum INTO v_payload, v_checksum
  FROM notice.snapshots WHERE version = p_version;
  IF NOT FOUND THEN
    RETURN false;
  END IF;
  RETURN notice.payload_checksum(v_payload) = v_checksum;
END;
$$;

CREATE OR REPLACE FUNCTION notice.notify_recipients(p_notice_id uuid)
RETURNS int
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT count(*)::int FROM notice.audience_user_ids(p_notice_id);
$$;

CREATE OR REPLACE FUNCTION notice.enqueue_service_notices(p_notice_id uuid)
RETURNS int
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_user uuid := notice.require_system_admin();
  n notice.notices;
  v_critical boolean := false;
  v_count int := 0;
BEGIN
  SELECT * INTO n FROM notice.notices WHERE id = p_notice_id;
  IF NOT FOUND THEN
    PERFORM notice.fail('not_found', 'notice');
  END IF;

  v_critical := EXISTS (
    SELECT 1 FROM notice.notice_components nc
    WHERE nc.notice_id = p_notice_id
      AND nc.component_code IN ('tests_and_exams', 'payments')
  ) OR (
    EXISTS (SELECT 1 FROM notice.notice_components nc
            WHERE nc.notice_id = p_notice_id AND nc.component_code = 'live_sessions')
    AND n.starts_at <= now() + interval '24 hours'
  );

  INSERT INTO platform.outbox (event_type, payload, class, recipient_ref, template_code, idempotency_key)
  SELECT 'service_notice',
         jsonb_build_object(
           'notice_id', p_notice_id,
           'label', n.label,
           'strip_text', n.strip_text,
           'detail_text', n.detail_text,
           'starts_at', n.starts_at,
           'ends_at', n.ends_at,
           'critical', v_critical
         ),
         'service_notice',
         u::text,
         'service_notice',
         'notice:' || p_notice_id::text || ':rev:' || n.revision::text || ':user:' || u::text
  FROM notice.audience_user_ids(p_notice_id) u
  ON CONFLICT (idempotency_key) WHERE idempotency_key IS NOT NULL DO NOTHING;

  GET DIAGNOSTICS v_count = ROW_COUNT;

  PERFORM core.audit('NOTICE_NOTIFIED', 'notice.notices', p_notice_id, NULL,
    jsonb_build_object('recipients', v_count, 'critical', v_critical));
  RETURN v_count;
END;
$$;

-- ============================================================
-- MONITOR ADAPTER, JOBS, DEADLINE TASKS AND SCHEDULER
-- ============================================================
CREATE OR REPLACE FUNCTION notice.create_from_alert(
  p_alert_id uuid,
  p_component text,
  p_strip_text text DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_user uuid := auth.uid();
  v_alert platform.incidents;
  v_component_name text;
  v_id uuid;
BEGIN
  IF v_user IS NOT NULL AND NOT core.has_role('SystemAdmin') THEN
    RAISE EXCEPTION 'not authorised to draft a notice from an alert'
      USING ERRCODE = 'insufficient_privilege';
  END IF;
  SELECT * INTO v_alert FROM platform.incidents WHERE id = p_alert_id;
  IF NOT FOUND THEN
    PERFORM notice.fail('not_found', 'alert');
  END IF;
  SELECT name INTO v_component_name FROM notice.components WHERE code = p_component;
  IF v_component_name IS NULL THEN
    PERFORM notice.fail('unknown_component', p_component);
  END IF;

  INSERT INTO notice.notices (
    kind, label, strip_text, detail_text, starts_at, next_update_at, created_by
  ) VALUES (
    'disruption',
    notice.label_for('disruption'),
    notice.clean_text(COALESCE(p_strip_text,
      v_component_name || ' is not working. We are working on it.')),
    notice.clean_text('An alert opened an incident. A person must review and publish this draft.'),
    LEAST(v_alert.opened_at, now()),
    now() + make_interval(mins => platform.setting_int('notice.disruption_update_minutes', 30)),
    COALESCE(v_user, (SELECT owner FROM platform.incidents WHERE id = p_alert_id),
             '00000000-0000-0000-0000-000000000001')
  )
  RETURNING id INTO v_id;

  INSERT INTO notice.audiences (notice_id, portal, role_type, scope_type, scope_id)
  VALUES (v_id, NULL, NULL, NULL, NULL);

  INSERT INTO notice.notice_components (notice_id, component_code)
  VALUES (v_id, p_component)
  ON CONFLICT DO NOTHING;

  PERFORM core.audit('NOTICE_DRAFTED_FROM_ALERT', 'notice.notices', v_id, NULL,
    jsonb_build_object('alert_id', p_alert_id, 'component', p_component));
  RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION notice.jobs_in_window(p_window_id uuid)
RETURNS TABLE (
  job_code text,
  name text,
  scheduled_at timestamptz,
  status notice.job_status,
  owner_role core.role_type
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  w notice.windows;
BEGIN
  SELECT * INTO w FROM notice.windows WHERE id = p_window_id;
  IF NOT FOUND THEN
    PERFORM notice.fail('not_found', 'window');
  END IF;

  INSERT INTO notice.window_jobs (window_id, job_code, scheduled_at)
  SELECT p_window_id, j.code, g
  FROM notice.scheduled_jobs j
  CROSS JOIN LATERAL generate_series(
    date_trunc('day', w.starts_at) + j.at_time,
    w.ends_at,
    CASE j.cadence
      WHEN 'hourly' THEN interval '1 hour'
      WHEN 'weekly' THEN interval '7 days'
      ELSE interval '1 day'
    END
  ) AS g
  WHERE j.active
    AND g >= w.starts_at
    AND g <= w.ends_at
  ON CONFLICT ON CONSTRAINT window_jobs_window_id_job_code_scheduled_at_key DO NOTHING;

  RETURN QUERY
  SELECT wj.job_code, j.name, wj.scheduled_at, wj.status, j.owner_role
  FROM notice.window_jobs wj
  JOIN notice.scheduled_jobs j ON j.code = wj.job_code
  WHERE wj.window_id = p_window_id
  ORDER BY wj.scheduled_at, wj.job_code;
END;
$$;

CREATE OR REPLACE FUNCTION notice.record_job_outcome(
  p_window_id uuid,
  p_job_code text,
  p_scheduled_at timestamptz,
  p_status notice.job_status
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_user uuid := notice.require_system_admin();
BEGIN
  UPDATE notice.window_jobs
  SET status = p_status, updated_at = now()
  WHERE window_id = p_window_id AND job_code = p_job_code AND scheduled_at = p_scheduled_at;
  IF NOT FOUND THEN
    PERFORM notice.fail('not_found', 'window job');
  END IF;
  PERFORM core.audit('NOTICE_JOB_OUTCOME', 'notice.window_jobs', p_window_id, NULL,
    jsonb_build_object('job_code', p_job_code, 'scheduled_at', p_scheduled_at, 'status', p_status));
END;
$$;

CREATE OR REPLACE FUNCTION notice.complete_window(p_window_id uuid)
RETURNS int
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_user uuid := notice.require_system_admin();
  v_missed int := 0;
  r record;
BEGIN
  PERFORM notice.jobs_in_window(p_window_id);

  UPDATE notice.window_jobs
  SET status = 'missed', updated_at = now()
  WHERE window_id = p_window_id AND status = 'pending';
  GET DIAGNOSTICS v_missed = ROW_COUNT;

  FOR r IN
    SELECT job_code, scheduled_at FROM notice.window_jobs
    WHERE window_id = p_window_id AND status = 'missed'
  LOOP
    INSERT INTO platform.outbox (event_type, payload, class, idempotency_key)
    VALUES ('notice_job_missed',
            jsonb_build_object('window_id', p_window_id, 'job_code', r.job_code,
                               'scheduled_at', r.scheduled_at),
            'run_status',
            'notice_job_missed:' || p_window_id::text || ':' || r.job_code || ':' || r.scheduled_at::text)
    ON CONFLICT (idempotency_key) WHERE idempotency_key IS NOT NULL DO NOTHING;
  END LOOP;

  UPDATE notice.windows SET status = 'completed', updated_at = now() WHERE id = p_window_id;

  PERFORM core.audit('NOTICE_WINDOW_COMPLETED', 'notice.windows', p_window_id, NULL,
    jsonb_build_object('missed_jobs', v_missed));
  RETURN v_missed;
END;
$$;

CREATE OR REPLACE FUNCTION notice.require_publisher()
RETURNS uuid
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF auth.uid() IS NOT NULL AND NOT core.has_role('SystemAdmin') THEN
    RAISE EXCEPTION 'not authorised to publish notices' USING ERRCODE = 'insufficient_privilege';
  END IF;
  RETURN auth.uid();
END;
$$;

CREATE OR REPLACE FUNCTION notice.complete_window(p_window_id uuid)
RETURNS int
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_user uuid := notice.require_publisher();
  v_missed int := 0;
  r record;
BEGIN
  PERFORM notice.jobs_in_window(p_window_id);
  UPDATE notice.window_jobs
  SET status = 'missed', updated_at = now()
  WHERE window_id = p_window_id AND status = 'pending';
  GET DIAGNOSTICS v_missed = ROW_COUNT;
  FOR r IN
    SELECT job_code, scheduled_at FROM notice.window_jobs
    WHERE window_id = p_window_id AND status = 'missed'
  LOOP
    INSERT INTO platform.outbox (event_type, payload, class, idempotency_key)
    VALUES ('notice_job_missed',
            jsonb_build_object('window_id', p_window_id, 'job_code', r.job_code,
                               'scheduled_at', r.scheduled_at),
            'run_status',
            'notice_job_missed:' || p_window_id::text || ':' || r.job_code || ':' || r.scheduled_at::text)
    ON CONFLICT (idempotency_key) WHERE idempotency_key IS NOT NULL DO NOTHING;
  END LOOP;
  UPDATE notice.windows SET status = 'completed', updated_at = now() WHERE id = p_window_id;
  PERFORM core.audit('NOTICE_WINDOW_COMPLETED', 'notice.windows', p_window_id, NULL,
    jsonb_build_object('missed_jobs', v_missed));
  RETURN v_missed;
END;
$$;

CREATE OR REPLACE FUNCTION notice.raise_deadline_tasks(p_notice_id uuid)
RETURNS int
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_user uuid := notice.require_publisher();
  n notice.notices;
  v_guard jsonb;
  v_conflict jsonb;
  v_count int := 0;
BEGIN
  SELECT * INTO n FROM notice.notices WHERE id = p_notice_id;
  IF NOT FOUND THEN
    PERFORM notice.fail('not_found', 'notice');
  END IF;
  v_guard := notice.window_conflicts(n.starts_at, COALESCE(n.ends_at, n.starts_at + interval '1 hour'), n.window_id);

  FOR v_conflict IN SELECT jsonb_array_elements(v_guard->'conflicts') LOOP
    IF (v_conflict->>'source') IN ('invoice_due', 'offers', 'assessment_slots', 'results',
                                   'consolidation', 'admission_close', 'run_start') THEN
      INSERT INTO notice.deadline_impacts (notice_id, window_id, source, owner_role, due_at, task_created)
      SELECT p_notice_id, n.window_id, v_conflict->>'source',
             (v_conflict->>'approver_role')::core.role_type, n.starts_at, true
      WHERE NOT EXISTS (
        SELECT 1 FROM notice.deadline_impacts d
        WHERE d.notice_id = p_notice_id AND d.source = v_conflict->>'source'
      );
      IF FOUND THEN
        v_count := v_count + 1;
      END IF;
    END IF;
  END LOOP;

  PERFORM core.audit('NOTICE_DEADLINE_TASKS', 'notice.notices', p_notice_id, NULL,
    jsonb_build_object('tasks', v_count));
  RETURN v_count;
END;
$$;

CREATE OR REPLACE FUNCTION notice.recheck_windows()
RETURNS int
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_user uuid := notice.require_publisher();
  r record;
  v_guard jsonb;
  v_conflict jsonb;
  v_count int := 0;
BEGIN
  FOR r IN
    SELECT w.id, n.id AS notice_id
    FROM notice.windows w
    JOIN notice.notices n ON n.window_id = w.id
    WHERE w.status = 'approved'
      AND n.status IN ('scheduled', 'active')
      AND w.ends_at > now()
  LOOP
    v_guard := notice.window_conflicts(
      (SELECT starts_at FROM notice.windows WHERE id = r.id),
      (SELECT ends_at FROM notice.windows WHERE id = r.id), r.id);
    FOR v_conflict IN SELECT jsonb_array_elements(v_guard->'conflicts') LOOP
      IF NOT (v_conflict->>'overridden')::boolean THEN
        INSERT INTO platform.outbox (event_type, payload, class, idempotency_key)
        VALUES ('notice_window_conflict',
                jsonb_build_object('window_id', r.id, 'notice_id', r.notice_id,
                                   'rule', v_conflict->>'rule', 'detail', v_conflict->>'detail'),
                'run_status',
                'notice_window_conflict:' || r.id::text || ':' || (v_conflict->>'rule_id'))
        ON CONFLICT (idempotency_key) WHERE idempotency_key IS NOT NULL DO NOTHING;
        v_count := v_count + 1;
      END IF;
    END LOOP;
  END LOOP;
  PERFORM core.audit('NOTICE_WINDOWS_RECHECKED', 'notice.windows', NULL, NULL,
    jsonb_build_object('conflicts', v_count));
  RETURN v_count;
END;
$$;

CREATE OR REPLACE FUNCTION notice.apply_phase_transitions()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_user uuid := notice.require_publisher();
  v_lead int := platform.setting_int('notice.lead_time_hours.planned_maintenance', 72);
  v_minutes int := platform.setting_int('notice.finished_display_minutes', 60);
  v_published int := 0;
  v_phase int := 0;
  v_expired int := 0;
  v_reminders int := 0;
  v_reminders_sent int := 0;
  v_windows int := 0;
  r record;
BEGIN
  UPDATE notice.notices
  SET status = 'active', published_at = now(), revision = revision + 1,
      phase_marker = notice.phase(kind, 'active', starts_at, ends_at, next_update_at, NULL, NULL),
      updated_at = now()
  WHERE status = 'scheduled'
    AND now() >= starts_at - make_interval(hours => CASE WHEN emergency THEN 0 ELSE v_lead END);
  GET DIAGNOSTICS v_published = ROW_COUNT;

  UPDATE notice.notices n
  SET phase_marker = x.p, revision = n.revision + 1, updated_at = now()
  FROM (
    SELECT id,
           notice.phase(kind, status, starts_at, ends_at, next_update_at, resolved_at, cancelled_at) AS p
    FROM notice.notices
    WHERE status = 'active'
  ) x
  WHERE n.id = x.id
    AND n.status = 'active'
    AND n.phase_marker IS DISTINCT FROM x.p;
  GET DIAGNOSTICS v_phase = ROW_COUNT;

  UPDATE notice.notices
  SET status = 'expired', updated_at = now()
  WHERE status IN ('active', 'resolved', 'cancelled')
    AND COALESCE(resolved_at, cancelled_at, ends_at) IS NOT NULL
    AND now() > COALESCE(resolved_at, cancelled_at, ends_at) + make_interval(mins => v_minutes);
  GET DIAGNOSTICS v_expired = ROW_COUNT;

  INSERT INTO platform.outbox (event_type, payload, class, idempotency_key)
  SELECT 'notice_update_missed',
         jsonb_build_object('notice_id', id, 'next_update_at', next_update_at),
         'run_status',
         'notice_update_missed:' || id::text || ':' || to_char(next_update_at, 'YYYYMMDDHH24MI')
  FROM notice.notices
  WHERE status = 'active'
    AND kind = 'disruption'
    AND next_update_at IS NOT NULL
    AND next_update_at < now()
  ON CONFLICT (idempotency_key) WHERE idempotency_key IS NOT NULL DO NOTHING;
  GET DIAGNOSTICS v_reminders = ROW_COUNT;

  v_reminders_sent := notice.enqueue_reminders();

  FOR r IN SELECT id FROM notice.windows WHERE status = 'approved' AND ends_at < now() LOOP
    PERFORM notice.complete_window(r.id);
    v_windows := v_windows + 1;
  END LOOP;

  IF v_published + v_phase + v_expired > 0 THEN
    PERFORM notice.publish_snapshot();
  END IF;

  PERFORM core.audit('NOTICE_PHASES_APPLIED', 'notice.notices', NULL, NULL,
    jsonb_build_object('published', v_published, 'phase_changes', v_phase,
                       'expired', v_expired, 'reminders', v_reminders,
                       'reminders_sent', v_reminders_sent, 'windows', v_windows));

  RETURN jsonb_build_object(
    'published', v_published,
    'phase_changes', v_phase,
    'expired', v_expired,
    'reminders', v_reminders,
    'reminders_sent', v_reminders_sent,
    'windows_completed', v_windows
  );
END;
$$;

CREATE OR REPLACE FUNCTION notice.purge_dismissals()
RETURNS int
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_days int := platform.setting_int('notice.dismissal_days', 90);
  v_count int := 0;
BEGIN
  -- approved: only dismissals past the retention setting are removed
  DELETE FROM notice.dismissals d
  USING notice.notices n
  WHERE d.notice_id = n.id
    AND COALESCE(n.resolved_at, n.cancelled_at, n.ends_at, n.starts_at)
        < now() - make_interval(days => v_days);
  GET DIAGNOSTICS v_count = ROW_COUNT;
  RETURN v_count;
END;
$$;

-- ============================================================
-- RLS (staff read by role, System Admin writes, self dismissals)
-- ============================================================
DROP POLICY IF EXISTS releases_staff_read ON platform.releases;
CREATE POLICY releases_staff_read ON platform.releases
  FOR SELECT TO authenticated
  USING (core.has_role('SystemAdmin') OR core.has_role('SuperAdmin')
         OR core.has_role('AcademicDirector') OR core.has_role('DataProtectionOfficer'));

DROP POLICY IF EXISTS releases_admin_write ON platform.releases;
CREATE POLICY releases_admin_write ON platform.releases
  FOR ALL TO authenticated
  USING (core.has_role('SystemAdmin') OR core.has_role('SuperAdmin'))
  WITH CHECK (core.has_role('SystemAdmin') OR core.has_role('SuperAdmin'));

DROP POLICY IF EXISTS components_public_read ON notice.components;
CREATE POLICY components_public_read ON notice.components
  FOR SELECT TO anon USING (status = 'active');

DROP POLICY IF EXISTS components_read ON notice.components;
CREATE POLICY components_read ON notice.components
  FOR SELECT TO authenticated
  USING (status = 'active' OR core.has_role('SystemAdmin'));

DROP POLICY IF EXISTS components_admin_write ON notice.components;
CREATE POLICY components_admin_write ON notice.components
  FOR ALL TO authenticated
  USING (core.has_role('SystemAdmin'))
  WITH CHECK (core.has_role('SystemAdmin'));

DROP POLICY IF EXISTS rules_staff_read ON notice.protected_period_rules;
CREATE POLICY rules_staff_read ON notice.protected_period_rules
  FOR SELECT TO authenticated
  USING (core.has_role('SystemAdmin') OR core.has_role('AcademicDirector')
         OR core.has_role('Registrar') OR core.has_role('FinanceOfficer')
         OR core.has_role('AdmissionOfficer'));

DROP POLICY IF EXISTS rules_admin_write ON notice.protected_period_rules;
CREATE POLICY rules_admin_write ON notice.protected_period_rules
  FOR ALL TO authenticated
  USING (core.has_role('SystemAdmin'))
  WITH CHECK (core.has_role('SystemAdmin'));

DROP POLICY IF EXISTS windows_staff_read ON notice.windows;
CREATE POLICY windows_staff_read ON notice.windows
  FOR SELECT TO authenticated
  USING (core.has_role('SystemAdmin') OR core.has_role('AcademicDirector')
         OR core.has_role('Registrar') OR core.has_role('FinanceOfficer')
         OR core.has_role('AdmissionOfficer') OR core.has_role('ExaminationOfficer')
         OR core.has_role('DataProtectionOfficer'));

DROP POLICY IF EXISTS windows_admin_write ON notice.windows;
CREATE POLICY windows_admin_write ON notice.windows
  FOR ALL TO authenticated
  USING (core.has_role('SystemAdmin'))
  WITH CHECK (core.has_role('SystemAdmin'));

DROP POLICY IF EXISTS window_components_staff_read ON notice.window_components;
CREATE POLICY window_components_staff_read ON notice.window_components
  FOR SELECT TO authenticated
  USING (core.has_role('SystemAdmin') OR core.has_role('AcademicDirector')
         OR core.has_role('Registrar') OR core.has_role('FinanceOfficer')
         OR core.has_role('AdmissionOfficer'));

DROP POLICY IF EXISTS window_components_admin_write ON notice.window_components;
CREATE POLICY window_components_admin_write ON notice.window_components
  FOR ALL TO authenticated
  USING (core.has_role('SystemAdmin'))
  WITH CHECK (core.has_role('SystemAdmin'));

DROP POLICY IF EXISTS notices_staff_read ON notice.notices;
CREATE POLICY notices_staff_read ON notice.notices
  FOR SELECT TO authenticated
  USING (core.has_role('SystemAdmin') OR core.has_role('AcademicDirector')
         OR core.has_role('Registrar') OR core.has_role('FinanceOfficer')
         OR core.has_role('AdmissionOfficer') OR core.has_role('ExaminationOfficer')
         OR core.has_role('AlumniCommsOfficer') OR core.has_role('Support')
         OR core.has_role('DataProtectionOfficer'));

DROP POLICY IF EXISTS notices_admin_write ON notice.notices;
CREATE POLICY notices_admin_write ON notice.notices
  FOR ALL TO authenticated
  USING (core.has_role('SystemAdmin'))
  WITH CHECK (core.has_role('SystemAdmin'));

DROP POLICY IF EXISTS audiences_staff_read ON notice.audiences;
CREATE POLICY audiences_staff_read ON notice.audiences
  FOR SELECT TO authenticated
  USING (core.has_role('SystemAdmin') OR core.has_role('AcademicDirector')
         OR core.has_role('Registrar') OR core.has_role('FinanceOfficer')
         OR core.has_role('AdmissionOfficer') OR core.has_role('ExaminationOfficer')
         OR core.has_role('AlumniCommsOfficer'));

DROP POLICY IF EXISTS audiences_admin_write ON notice.audiences;
CREATE POLICY audiences_admin_write ON notice.audiences
  FOR ALL TO authenticated
  USING (core.has_role('SystemAdmin'))
  WITH CHECK (core.has_role('SystemAdmin'));

DROP POLICY IF EXISTS notice_components_staff_read ON notice.notice_components;
CREATE POLICY notice_components_staff_read ON notice.notice_components
  FOR SELECT TO authenticated
  USING (core.has_role('SystemAdmin') OR core.has_role('AcademicDirector')
         OR core.has_role('Registrar') OR core.has_role('FinanceOfficer')
         OR core.has_role('AdmissionOfficer') OR core.has_role('ExaminationOfficer'));

DROP POLICY IF EXISTS notice_components_admin_write ON notice.notice_components;
CREATE POLICY notice_components_admin_write ON notice.notice_components
  FOR ALL TO authenticated
  USING (core.has_role('SystemAdmin'))
  WITH CHECK (core.has_role('SystemAdmin'));

DROP POLICY IF EXISTS notice_slots_staff_read ON notice.notice_slots;
CREATE POLICY notice_slots_staff_read ON notice.notice_slots
  FOR SELECT TO authenticated
  USING (core.has_role('SystemAdmin') OR core.has_role('AcademicDirector')
         OR core.has_role('ExaminationOfficer'));

DROP POLICY IF EXISTS notice_slots_admin_write ON notice.notice_slots;
CREATE POLICY notice_slots_admin_write ON notice.notice_slots
  FOR ALL TO authenticated
  USING (core.has_role('SystemAdmin'))
  WITH CHECK (core.has_role('SystemAdmin'));

DROP POLICY IF EXISTS updates_staff_read ON notice.updates;
CREATE POLICY updates_staff_read ON notice.updates
  FOR SELECT TO authenticated
  USING (core.has_role('SystemAdmin') OR core.has_role('AcademicDirector')
         OR core.has_role('Registrar') OR core.has_role('FinanceOfficer')
         OR core.has_role('AdmissionOfficer') OR core.has_role('ExaminationOfficer')
         OR core.has_role('AlumniCommsOfficer'));

DROP POLICY IF EXISTS updates_admin_write ON notice.updates;
CREATE POLICY updates_admin_write ON notice.updates
  FOR ALL TO authenticated
  USING (core.has_role('SystemAdmin'))
  WITH CHECK (core.has_role('SystemAdmin'));

DROP POLICY IF EXISTS overrides_staff_read ON notice.overrides;
CREATE POLICY overrides_staff_read ON notice.overrides
  FOR SELECT TO authenticated
  USING (core.has_role('SystemAdmin') OR core.has_role('AcademicDirector')
         OR core.has_role('Registrar') OR core.has_role('FinanceOfficer')
         OR core.has_role('AdmissionOfficer'));

DROP POLICY IF EXISTS overrides_admin_write ON notice.overrides;
CREATE POLICY overrides_admin_write ON notice.overrides
  FOR ALL TO authenticated
  USING (core.has_role('SystemAdmin'))
  WITH CHECK (core.has_role('SystemAdmin'));

DROP POLICY IF EXISTS dismissals_self ON notice.dismissals;
CREATE POLICY dismissals_self ON notice.dismissals
  FOR ALL TO authenticated
  USING (user_id = auth.uid())
  WITH CHECK (user_id = auth.uid());

DROP POLICY IF EXISTS dismissals_admin_read ON notice.dismissals;
CREATE POLICY dismissals_admin_read ON notice.dismissals
  FOR SELECT TO authenticated
  USING (core.has_role('SystemAdmin'));

DROP POLICY IF EXISTS templates_staff_read ON notice.templates;
CREATE POLICY templates_staff_read ON notice.templates
  FOR SELECT TO authenticated
  USING (core.has_role('SystemAdmin') OR core.has_role('AcademicDirector')
         OR core.has_role('AlumniCommsOfficer'));

DROP POLICY IF EXISTS templates_comms_write ON notice.templates;
CREATE POLICY templates_comms_write ON notice.templates
  FOR ALL TO authenticated
  USING (core.has_role('SystemAdmin') OR core.has_role('AlumniCommsOfficer'))
  WITH CHECK (core.has_role('SystemAdmin') OR core.has_role('AlumniCommsOfficer'));

DROP POLICY IF EXISTS jobs_staff_read ON notice.scheduled_jobs;
CREATE POLICY jobs_staff_read ON notice.scheduled_jobs
  FOR SELECT TO authenticated
  USING (core.has_role('SystemAdmin') OR core.has_role('AcademicDirector'));

DROP POLICY IF EXISTS jobs_admin_write ON notice.scheduled_jobs;
CREATE POLICY jobs_admin_write ON notice.scheduled_jobs
  FOR ALL TO authenticated
  USING (core.has_role('SystemAdmin'))
  WITH CHECK (core.has_role('SystemAdmin'));

DROP POLICY IF EXISTS window_jobs_staff_read ON notice.window_jobs;
CREATE POLICY window_jobs_staff_read ON notice.window_jobs
  FOR SELECT TO authenticated
  USING (core.has_role('SystemAdmin') OR core.has_role('AcademicDirector')
         OR core.has_role('Registrar') OR core.has_role('FinanceOfficer'));

DROP POLICY IF EXISTS window_jobs_admin_write ON notice.window_jobs;
CREATE POLICY window_jobs_admin_write ON notice.window_jobs
  FOR ALL TO authenticated
  USING (core.has_role('SystemAdmin'))
  WITH CHECK (core.has_role('SystemAdmin'));

DROP POLICY IF EXISTS deadline_impacts_staff_read ON notice.deadline_impacts;
CREATE POLICY deadline_impacts_staff_read ON notice.deadline_impacts
  FOR SELECT TO authenticated
  USING (core.has_role('SystemAdmin') OR core.has_role('AcademicDirector')
         OR core.has_role('Registrar') OR core.has_role('FinanceOfficer')
         OR core.has_role('AdmissionOfficer'));

DROP POLICY IF EXISTS deadline_impacts_admin_write ON notice.deadline_impacts;
CREATE POLICY deadline_impacts_admin_write ON notice.deadline_impacts
  FOR ALL TO authenticated
  USING (core.has_role('SystemAdmin'))
  WITH CHECK (core.has_role('SystemAdmin'));

DROP POLICY IF EXISTS snapshots_public_read ON notice.snapshots;
CREATE POLICY snapshots_public_read ON notice.snapshots
  FOR SELECT TO anon, authenticated USING (true);

-- ============================================================
-- PUBLIC API SURFACE (the browser reads api only)
-- ============================================================
CREATE OR REPLACE VIEW api.notice_snapshots AS
SELECT version, generated_at, payload, checksum
FROM notice.snapshots
ORDER BY version DESC;

CREATE OR REPLACE VIEW api.public_notice_feed AS
  SELECT notice.public_feed() AS feed;

CREATE OR REPLACE FUNCTION api.my_notices(p_portal text DEFAULT NULL, p_component text DEFAULT NULL)
RETURNS jsonb
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT COALESCE(jsonb_agg(to_jsonb(x) ORDER BY x.notice_phase, x.notice_starts_at), '[]'::jsonb)
  FROM notice.my_notices(p_portal, p_component) x;
$$;

CREATE OR REPLACE FUNCTION api.my_notice_history(p_days int DEFAULT NULL)
RETURNS jsonb
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT COALESCE(jsonb_agg(jsonb_build_object(
           'id', n.id,
           'revision', n.revision,
           'kind', n.kind,
           'phase', notice.phase(n.kind, n.status, n.starts_at, n.ends_at,
                                 n.next_update_at, n.resolved_at, n.cancelled_at),
           'label', n.label,
           'strip_text', n.strip_text,
           'detail_text', n.detail_text,
           'starts_at', n.starts_at,
           'ends_at', n.ends_at,
           'resolved_text', n.resolved_text,
           'updated_at', n.updated_at
         ) ORDER BY n.updated_at DESC), '[]'::jsonb)
  FROM notice.notices n
  WHERE EXISTS (SELECT 1 FROM notice.audience_user_ids(n.id) u WHERE u = auth.uid())
    AND n.status IN ('resolved', 'expired', 'cancelled')
    AND n.updated_at >= now() - make_interval(
      days => COALESCE(p_days, platform.setting_int('notice.history_days', 90)));
$$;

CREATE OR REPLACE FUNCTION api.dismiss_notice(p_notice_id uuid)
RETURNS void
LANGUAGE sql
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT notice.dismiss(p_notice_id);
$$;

CREATE OR REPLACE FUNCTION api.notice_create_window(
  p_starts_at timestamptz,
  p_ends_at timestamptz,
  p_impact text,
  p_reason text,
  p_release_id uuid DEFAULT NULL,
  p_components text[] DEFAULT '{}'
)
RETURNS uuid
LANGUAGE sql
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT notice.create_window(p_starts_at, p_ends_at, p_impact::notice.impact,
                              p_reason, p_release_id, p_components);
$$;

CREATE OR REPLACE FUNCTION api.notice_check_window(p_window_id uuid)
RETURNS jsonb
LANGUAGE sql
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT notice.guard_window(p_window_id);
$$;

CREATE OR REPLACE FUNCTION api.notice_create_notice(
  p_kind text,
  p_strip_text text,
  p_detail_text text DEFAULT '',
  p_starts_at timestamptz DEFAULT now(),
  p_ends_at timestamptz DEFAULT NULL,
  p_window_id uuid DEFAULT NULL,
  p_label text DEFAULT NULL,
  p_components text[] DEFAULT '{}',
  p_portals text[] DEFAULT NULL,
  p_roles text[] DEFAULT NULL,
  p_scope_type text DEFAULT NULL,
  p_scope_id uuid DEFAULT NULL,
  p_dismissible boolean DEFAULT TRUE,
  p_notify boolean DEFAULT FALSE,
  p_next_update_at timestamptz DEFAULT NULL,
  p_template_code text DEFAULT NULL,
  p_breach_wording boolean DEFAULT FALSE,
  p_slot_ids uuid[] DEFAULT '{}',
  p_external_service_note text DEFAULT NULL
)
RETURNS uuid
LANGUAGE sql
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT notice.create_notice(
    p_kind::notice.kind, p_strip_text, p_detail_text, p_starts_at, p_ends_at,
    p_window_id, p_label, p_components, p_portals, p_roles::core.role_type[],
    p_scope_type::core.org_unit_type, p_scope_id, p_dismissible, p_notify,
    p_next_update_at, p_template_code, p_breach_wording, p_slot_ids,
    p_external_service_note);
$$;

CREATE OR REPLACE FUNCTION api.notice_submit(p_notice_id uuid)
RETURNS uuid
LANGUAGE sql
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT notice.submit_notice(p_notice_id);
$$;

CREATE OR REPLACE FUNCTION api.notice_approve(p_notice_id uuid, p_reason text DEFAULT NULL)
RETURNS void
LANGUAGE sql
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT notice.approve_notice(p_notice_id, p_reason);
$$;

CREATE OR REPLACE FUNCTION api.notice_reject(p_notice_id uuid, p_reason text)
RETURNS void
LANGUAGE sql
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT notice.reject_notice(p_notice_id, p_reason);
$$;

CREATE OR REPLACE FUNCTION api.notice_publish(p_notice_id uuid)
RETURNS int
LANGUAGE sql
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT notice.publish_notice(p_notice_id);
$$;

CREATE OR REPLACE FUNCTION api.notice_add_update(
  p_notice_id uuid,
  p_text text,
  p_new_phase text DEFAULT NULL
)
RETURNS int
LANGUAGE sql
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT notice.add_update(p_notice_id, p_text, p_new_phase);
$$;

CREATE OR REPLACE FUNCTION api.notice_resolve(p_notice_id uuid, p_text text)
RETURNS void
LANGUAGE sql
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT notice.resolve_notice(p_notice_id, p_text);
$$;

CREATE OR REPLACE FUNCTION api.notice_cancel(p_notice_id uuid, p_reason text)
RETURNS void
LANGUAGE sql
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT notice.cancel_notice(p_notice_id, p_reason);
$$;

CREATE OR REPLACE FUNCTION api.notice_audience_preview(p_notice_id uuid)
RETURNS jsonb
LANGUAGE sql
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT notice.audience_preview(p_notice_id);
$$;

CREATE OR REPLACE FUNCTION api.notice_publish_snapshot()
RETURNS int
LANGUAGE sql
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT notice.publish_snapshot();
$$;

CREATE OR REPLACE FUNCTION api.notice_jobs(p_window_id uuid)
RETURNS jsonb
LANGUAGE sql
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT COALESCE(jsonb_agg(to_jsonb(x)), '[]'::jsonb) FROM notice.jobs_in_window(p_window_id) x;
$$;

CREATE OR REPLACE FUNCTION api.notice_complete_window(p_window_id uuid)
RETURNS int
LANGUAGE sql
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT notice.complete_window(p_window_id);
$$;

CREATE OR REPLACE FUNCTION api.notice_apply_phases()
RETURNS jsonb
LANGUAGE sql
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT notice.apply_phase_transitions();
$$;

CREATE OR REPLACE FUNCTION api.notice_recheck_windows()
RETURNS int
LANGUAGE sql
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT notice.recheck_windows();
$$;

CREATE OR REPLACE FUNCTION api.notice_create_from_alert(
  p_alert_id uuid,
  p_component text,
  p_strip_text text DEFAULT NULL
)
RETURNS uuid
LANGUAGE sql
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT notice.create_from_alert(p_alert_id, p_component, p_strip_text);
$$;

-- ============================================================
-- GRANTS (only the api schema is exposed; mutations need a session)
-- ============================================================
REVOKE ALL ON ALL FUNCTIONS IN SCHEMA notice FROM PUBLIC;
REVOKE ALL ON ALL FUNCTIONS IN SCHEMA api FROM PUBLIC;

GRANT EXECUTE ON FUNCTION notice.public_feed() TO anon, authenticated;
GRANT EXECUTE ON FUNCTION notice.my_notices(text, text) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION notice.audience_user_ids(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION notice.dismiss(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION notice.verify_snapshot(int) TO anon, authenticated;

GRANT EXECUTE ON FUNCTION api.my_notices(text, text) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION api.my_notice_history(int) TO authenticated;
GRANT EXECUTE ON FUNCTION api.dismiss_notice(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION api.notice_create_window(timestamptz, timestamptz, text, text, uuid, text[]) TO authenticated;
GRANT EXECUTE ON FUNCTION api.notice_check_window(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION api.notice_create_notice(text, text, text, timestamptz, timestamptz, uuid, text, text[], text[], text[], text, uuid, boolean, boolean, timestamptz, text, boolean, uuid[], text) TO authenticated;
GRANT EXECUTE ON FUNCTION api.notice_submit(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION api.notice_approve(uuid, text) TO authenticated;
GRANT EXECUTE ON FUNCTION api.notice_reject(uuid, text) TO authenticated;
GRANT EXECUTE ON FUNCTION api.notice_publish(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION api.notice_add_update(uuid, text, text) TO authenticated;
GRANT EXECUTE ON FUNCTION api.notice_resolve(uuid, text) TO authenticated;
GRANT EXECUTE ON FUNCTION api.notice_cancel(uuid, text) TO authenticated;
GRANT EXECUTE ON FUNCTION api.notice_audience_preview(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION api.notice_publish_snapshot() TO authenticated;
GRANT EXECUTE ON FUNCTION api.notice_jobs(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION api.notice_complete_window(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION api.notice_apply_phases() TO authenticated;
GRANT EXECUTE ON FUNCTION api.notice_recheck_windows() TO authenticated;
GRANT EXECUTE ON FUNCTION api.notice_create_from_alert(uuid, text, text) TO authenticated;

GRANT SELECT ON api.public_notice_feed TO anon, authenticated;
GRANT SELECT ON api.notice_snapshots TO anon, authenticated;

GRANT EXECUTE ON FUNCTION notice.apply_phase_transitions() TO service_role;
GRANT EXECUTE ON FUNCTION notice.recheck_windows() TO service_role;
GRANT EXECUTE ON FUNCTION notice.publish_snapshot() TO service_role;
GRANT EXECUTE ON FUNCTION notice.complete_window(uuid) TO service_role;
GRANT EXECUTE ON FUNCTION notice.purge_dismissals() TO service_role;

-- ============================================================
-- PRIVACY REGISTRIES (the dismissal row is the only personal data added)
-- ============================================================
INSERT INTO platform.export_registry (table_schema, table_name, person_column, category)
VALUES ('notice', 'dismissals', 'user_id', 'student')
ON CONFLICT (table_schema, table_name) DO NOTHING;

INSERT INTO platform.retention_schedule (table_schema, table_name, date_column, period_days, review_date)
VALUES
  ('notice', 'notices', 'created_at', 730, '2027-11-27'),
  ('notice', 'updates', 'created_at', 730, '2027-11-27'),
  ('notice', 'dismissals', 'dismissed_at', 730, '2027-11-27')
ON CONFLICT (table_schema, table_name) DO NOTHING;


-- ============================================================
-- SERVICE_NOTICE DISPATCH (email+SMS when critical, email+portal otherwise)
-- ============================================================
CREATE OR REPLACE FUNCTION comms.dispatch_outbox(p_limit int DEFAULT 100)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  r record;
  v_class comms.message_class;
  v_template comms.templates;
  v_ref text;
  v_rcpt record;
  v_missing text;
  v_channels comms.channel[];
  v_ch comms.channel;
  v_address text;
  v_status comms.delivery_status;
  v_stream text;
  v_body text;
  v_subject text;
  v_token text;
  v_message uuid;
  v_processed int := 0;
  v_messages int := 0;
  v_suppressed int := 0;
  v_dead int := 0;
  v_max_retries int := comms.setting_int('comms.retry.max', 5);
  v_attempts int;
BEGIN
  IF auth.uid() IS NOT NULL
     AND NOT (core.has_role('SystemAdmin') OR core.has_role('SuperAdmin')
              OR core.has_role('AlumniCommsOfficer')) THEN
    RAISE EXCEPTION 'Not authorised to dispatch the outbox'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  FOR r IN
    SELECT * FROM platform.outbox
    WHERE processed_at IS NULL
      AND dead_lettered_at IS NULL
      AND (next_attempt_at IS NULL OR next_attempt_at <= now())
    ORDER BY created_at
    LIMIT p_limit
    FOR UPDATE SKIP LOCKED
  LOOP
    BEGIN
      v_class := COALESCE(r.class, comms.infer_class(r.event_type)::text)::comms.message_class;

      SELECT * INTO v_template
      FROM comms.templates
      WHERE code = COALESCE(r.template_code, r.event_type)
        AND status = 'approved'
      ORDER BY version DESC
      LIMIT 1;
      IF NOT FOUND THEN
        INSERT INTO comms.dead_letters (outbox_id, event_type, payload, error, attempts)
        VALUES (r.id, r.event_type, r.payload,
                'no approved template for ' || COALESCE(r.template_code, r.event_type),
                r.attempts + 1);
        UPDATE platform.outbox
        SET processed_at = now(), dead_lettered_at = now(), attempts = attempts + 1,
            last_error = 'no approved template'
        WHERE id = r.id;
        v_dead := v_dead + 1;
        v_processed := v_processed + 1;
        CONTINUE;
      END IF;

      v_missing := comms.template_missing(v_template.id, r.payload);
      IF v_missing IS NOT NULL THEN
        INSERT INTO comms.dead_letters (outbox_id, event_type, payload, error, attempts)
        VALUES (r.id, r.event_type, r.payload,
                'unresolved merge field: ' || v_missing, r.attempts + 1);
        UPDATE platform.outbox
        SET processed_at = now(), dead_lettered_at = now(), attempts = attempts + 1,
            last_error = 'unresolved merge field: ' || v_missing
        WHERE id = r.id;
        v_dead := v_dead + 1;
        v_processed := v_processed + 1;
        CONTINUE;
      END IF;

      v_ref := COALESCE(r.recipient_ref, r.payload->>'recipient_id',
                        r.payload->>'user_id', r.payload->>'holder_id',
                        r.payload->>'student_id', r.payload->>'email');
      SELECT * INTO v_rcpt FROM comms.resolve_recipient(v_ref);
      IF NOT FOUND OR (v_rcpt.user_id IS NULL AND v_rcpt.email IS NULL) THEN
        INSERT INTO comms.dead_letters (outbox_id, event_type, payload, error, attempts)
        VALUES (r.id, r.event_type, r.payload, 'recipient could not be resolved', r.attempts + 1);
        UPDATE platform.outbox
        SET processed_at = now(), dead_lettered_at = now(), attempts = attempts + 1,
            last_error = 'recipient could not be resolved'
        WHERE id = r.id;
        v_dead := v_dead + 1;
        v_processed := v_processed + 1;
        CONTINUE;
      END IF;

      IF v_class = 'critical'
         OR (v_class = 'service_notice'
             AND COALESCE((r.payload->>'critical')::boolean, false)) THEN
        IF v_rcpt.phone IS NOT NULL
           AND comms.sms_supported(v_rcpt.country)
           AND NOT comms.sms_cap_reached() THEN
          v_channels := ARRAY['email','sms']::comms.channel[];
        ELSE
          v_channels := ARRAY['email','in_portal']::comms.channel[];
        END IF;
      ELSIF v_class = 'marketing' THEN
        v_channels := ARRAY['email']::comms.channel[];
      ELSE
        v_channels := ARRAY['email','in_portal']::comms.channel[];
      END IF;

      FOREACH v_ch IN ARRAY v_channels LOOP
        IF EXISTS (
          SELECT 1 FROM comms.messages m
          WHERE m.outbox_id = r.id AND m.channel = v_ch
        ) THEN
          CONTINUE;
        END IF;

        v_address := CASE
          WHEN v_ch = 'email' THEN v_rcpt.email::text
          WHEN v_ch = 'sms' THEN v_rcpt.phone::text
          ELSE NULL
        END;
        v_status := 'queued';

        IF v_class = 'marketing' THEN
          IF v_rcpt.user_id IS NOT NULL THEN
            IF NOT comms.has_marketing_consent(v_rcpt.user_id) THEN
              v_status := 'suppressed';
            END IF;
          ELSIF v_rcpt.subscriber_id IS NOT NULL THEN
            IF NOT EXISTS (
              SELECT 1 FROM comms.subscribers s
              WHERE s.id = v_rcpt.subscriber_id AND s.unsubscribed_at IS NULL
            ) THEN
              v_status := 'suppressed';
            END IF;
          END IF;
        END IF;

        IF v_ch <> 'in_portal' AND v_status = 'queued'
           AND v_address IS NOT NULL
           AND comms.is_suppressed(v_ch, v_address, v_class) THEN
          v_status := 'suppressed';
        END IF;

        v_token := NULL;
        IF v_class = 'marketing' AND v_status = 'queued' THEN
          v_token := comms.new_unsubscribe_token(v_rcpt.user_id, v_rcpt.email);
        END IF;

        v_stream := CASE
          WHEN v_class = 'marketing' THEN 'broadcast'
          WHEN v_ch = 'in_portal' THEN 'internal'
          ELSE 'transactional'
        END;
        v_body := comms.render(v_template.body, r.payload, v_token);
        v_subject := comms.render(v_template.subject, r.payload, NULL);

        INSERT INTO comms.messages
          (outbox_id, event_type, class, channel, stream, recipient_id, recipient_ref,
           template_id, subject, body, payload, unsubscribe_token)
        VALUES
          (r.id, r.event_type, v_class, v_ch, v_stream, v_rcpt.user_id, v_ref,
           v_template.id, v_subject, v_body, r.payload, v_token)
        RETURNING id INTO v_message;

        INSERT INTO comms.deliveries (message_id, channel, provider, provider_stream, status)
        VALUES (
          v_message, v_ch,
          CASE v_ch WHEN 'email' THEN 'postmark' WHEN 'sms' THEN 'termii' ELSE 'in_portal' END,
          v_stream, v_status
        );

        IF v_status = 'suppressed' THEN
          v_suppressed := v_suppressed + 1;
        END IF;

        IF v_ch = 'in_portal' AND v_status = 'queued' AND v_rcpt.user_id IS NOT NULL THEN
          INSERT INTO comms.notifications (user_id, message_id, title, body)
          VALUES (v_rcpt.user_id, v_message, v_subject, v_body);
        END IF;

        v_messages := v_messages + 1;
      END LOOP;

      UPDATE platform.outbox
      SET processed_at = now(), attempts = attempts + 1, last_error = NULL
      WHERE id = r.id;
      v_processed := v_processed + 1;

    EXCEPTION WHEN OTHERS THEN
      v_attempts := r.attempts + 1;
      UPDATE platform.outbox
      SET attempts = v_attempts,
          last_error = SQLERRM,
          next_attempt_at = now() + make_interval(mins => 5 * v_attempts)
      WHERE id = r.id;

      IF v_attempts >= v_max_retries THEN
        UPDATE platform.outbox SET dead_lettered_at = now() WHERE id = r.id;
        INSERT INTO comms.dead_letters (outbox_id, event_type, payload, error, attempts)
        VALUES (r.id, r.event_type, r.payload, SQLERRM, v_attempts);
        v_dead := v_dead + 1;
      END IF;
    END;
  END LOOP;

  RETURN jsonb_build_object(
    'processed', v_processed,
    'messages', v_messages,
    'suppressed', v_suppressed,
    'dead_letters', v_dead
  );
END;
$$;

CREATE OR REPLACE FUNCTION comms.infer_class(p_event_type text)
RETURNS comms.message_class
LANGUAGE plpgsql
IMMUTABLE
SET search_path = ''
AS $$
BEGIN
  RETURN CASE
    WHEN p_event_type LIKE 'service_notice%' THEN 'service_notice'::comms.message_class
    WHEN p_event_type LIKE '%incident%' OR p_event_type LIKE '%critical%' THEN 'critical'::comms.message_class
    WHEN p_event_type LIKE '%conduct%' OR p_event_type LIKE '%revoked%'
      OR p_event_type LIKE '%legal%' OR p_event_type LIKE '%blocked%' THEN 'legal'::comms.message_class
    WHEN p_event_type LIKE '%result%' OR p_event_type LIKE '%run%' THEN 'run_status'::comms.message_class
    WHEN p_event_type LIKE '%marketing%' OR p_event_type LIKE '%newsletter%'
      OR p_event_type LIKE '%reunion%' OR p_event_type LIKE '%campaign%' THEN 'marketing'::comms.message_class
    ELSE 'transactional'::comms.message_class
  END;
END;
$$;

-- ============================================================
-- PROTECTED-PERIOD OVERRIDE (AT-NF4-1)
-- ============================================================
CREATE OR REPLACE FUNCTION notice.override_rule(
  p_window_id uuid,
  p_rule_id uuid,
  p_reason text
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_user uuid := auth.uid();
  r notice.protected_period_rules;
BEGIN
  IF v_user IS NULL THEN
    PERFORM notice.fail('authentication_required');
  END IF;
  IF COALESCE(btrim(p_reason), '') = '' THEN
    PERFORM notice.fail('reason_required', 'an override needs a recorded reason');
  END IF;
  SELECT * INTO r FROM notice.protected_period_rules WHERE id = p_rule_id AND status = 'active';
  IF NOT FOUND THEN
    PERFORM notice.fail('not_found', 'protected period rule');
  END IF;
  IF NOT EXISTS (SELECT 1 FROM notice.windows WHERE id = p_window_id) THEN
    PERFORM notice.fail('not_found', 'window');
  END IF;
  IF NOT (
    (r.approver_role IS NOT NULL AND core.has_role(r.approver_role))
    OR (r.approver_role_2 IS NOT NULL AND core.has_role(r.approver_role_2))
    OR core.has_role('AcademicDirector')
  ) THEN
    RAISE EXCEPTION 'only the named approver may override this rule'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  INSERT INTO notice.overrides (window_id, rule_id, reason, approved_by)
  VALUES (p_window_id, p_rule_id, p_reason, v_user)
  ON CONFLICT (window_id, rule_id) DO UPDATE
    SET reason = EXCLUDED.reason, approved_by = EXCLUDED.approved_by, at = now();

  PERFORM core.audit('NOTICE_OVERRIDE_GRANTED', 'notice.overrides', p_window_id, NULL,
    jsonb_build_object('rule_id', p_rule_id, 'reason', p_reason, 'approved_by', v_user));
END;
$$;

CREATE OR REPLACE FUNCTION api.notice_override_rule(
  p_window_id uuid,
  p_rule_id uuid,
  p_reason text
)
RETURNS void
LANGUAGE sql
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT notice.override_rule(p_window_id, p_rule_id, p_reason);
$$;

GRANT EXECUTE ON FUNCTION api.notice_override_rule(uuid, uuid, text) TO authenticated;

CREATE OR REPLACE FUNCTION notice.mark_emergency(p_notice_id uuid, p_reason text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_user uuid := notice.require_system_admin();
  n notice.notices;
BEGIN
  SELECT * INTO n FROM notice.notices WHERE id = p_notice_id;
  IF NOT FOUND THEN
    PERFORM notice.fail('not_found', 'notice');
  END IF;
  IF n.status <> 'draft' THEN
    PERFORM notice.fail('notice_not_draft', n.status::text);
  END IF;
  IF COALESCE(btrim(p_reason), '') = '' THEN
    PERFORM notice.fail('reason_required', 'an emergency needs a reason');
  END IF;
  UPDATE notice.notices
  SET emergency = true, emergency_reason = p_reason, updated_at = now()
  WHERE id = p_notice_id;
  PERFORM core.audit('NOTICE_MARKED_EMERGENCY', 'notice.notices', p_notice_id,
    jsonb_build_object('emergency', false),
    jsonb_build_object('emergency', true, 'reason', p_reason));
END;
$$;

CREATE OR REPLACE FUNCTION api.notice_mark_emergency(p_notice_id uuid, p_reason text)
RETURNS void
LANGUAGE sql
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT notice.mark_emergency(p_notice_id, p_reason);
$$;

GRANT EXECUTE ON FUNCTION api.notice_mark_emergency(uuid, text) TO authenticated;

GRANT SELECT ON ALL TABLES IN SCHEMA notice TO anon, authenticated;
GRANT INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA notice TO authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA notice TO service_role;

-- ============================================================
-- REMINDERS AT THE CONFIGURED OFFSETS (NF1.3)
-- ============================================================
CREATE OR REPLACE FUNCTION notice.enqueue_reminders()
RETURNS int
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_offsets jsonb := COALESCE(platform.settings_get('notice.reminder_offsets'), '[24,1]'::jsonb);
  n notice.notices;
  v_offset int;
  v_batch int;
  v_total int := 0;
  v_critical boolean;
BEGIN
  FOR n IN
    SELECT * FROM notice.notices
    WHERE notify
      AND status IN ('scheduled', 'active')
      AND starts_at > now()
  LOOP
    v_critical := EXISTS (
      SELECT 1 FROM notice.notice_components nc
      WHERE nc.notice_id = n.id AND nc.component_code IN ('tests_and_exams', 'payments')
    ) OR (
      EXISTS (SELECT 1 FROM notice.notice_components nc
              WHERE nc.notice_id = n.id AND nc.component_code = 'live_sessions')
      AND n.starts_at <= now() + interval '24 hours'
    );
    FOR v_offset IN SELECT (jsonb_array_elements_text(v_offsets))::int LOOP
      IF now() >= n.starts_at - make_interval(hours => v_offset) THEN
        INSERT INTO platform.outbox
          (event_type, payload, class, recipient_ref, template_code, idempotency_key)
        SELECT 'service_notice',
               jsonb_build_object(
                 'notice_id', n.id,
                 'label', n.label,
                 'strip_text', 'Reminder: ' || n.strip_text,
                 'detail_text', n.detail_text,
                 'starts_at', n.starts_at,
                 'ends_at', n.ends_at,
                 'critical', v_critical),
               'service_notice',
               u::text,
               'service_notice',
               'notice_reminder:' || n.id::text || ':' || v_offset::text || ':user:' || u::text
        FROM notice.audience_user_ids(n.id) u
        ON CONFLICT (idempotency_key) WHERE idempotency_key IS NOT NULL DO NOTHING;
        GET DIAGNOSTICS v_batch = ROW_COUNT;
        v_total := v_total + v_batch;
      END IF;
    END LOOP;
  END LOOP;
  RETURN v_total;
END;
$$;

-- ============================================================
-- ASSESSMENT INCIDENT LINK (NF2.6)
-- ============================================================
CREATE OR REPLACE FUNCTION notice.link_incident(
  p_notice_id uuid,
  p_incident_id uuid,
  p_resit_url text DEFAULT NULL
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_user uuid := notice.require_system_admin();
  n notice.notices;
BEGIN
  SELECT * INTO n FROM notice.notices WHERE id = p_notice_id;
  IF NOT FOUND THEN
    PERFORM notice.fail('not_found', 'notice');
  END IF;
  IF NOT EXISTS (SELECT 1 FROM assessment.incidents WHERE id = p_incident_id) THEN
    PERFORM notice.fail('not_found', 'incident');
  END IF;
  IF p_resit_url IS NOT NULL AND btrim(p_resit_url) <> '' THEN
    PERFORM notice.assert_safe_text(p_resit_url);
  END IF;
  UPDATE notice.notices
  SET incident_id = p_incident_id,
      resit_url = NULLIF(btrim(COALESCE(p_resit_url, '')), ''),
      updated_at = now()
  WHERE id = p_notice_id;
  IF n.status = 'active' THEN
    PERFORM notice.publish_snapshot();
  END IF;
  PERFORM core.audit('NOTICE_INCIDENT_LINKED', 'notice.notices', p_notice_id, NULL,
    jsonb_build_object('incident_id', p_incident_id, 'resit_url', p_resit_url));
END;
$$;

CREATE OR REPLACE FUNCTION api.notice_link_incident(
  p_notice_id uuid,
  p_incident_id uuid,
  p_resit_url text DEFAULT NULL
)
RETURNS void
LANGUAGE sql
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT notice.link_incident(p_notice_id, p_incident_id, p_resit_url);
$$;

GRANT EXECUTE ON FUNCTION api.notice_link_incident(uuid, uuid, text) TO authenticated;

-- ============================================================
-- PAGE-TO-COMPONENT MAP, STORED AS DATA (NF3.3)
-- ============================================================
CREATE OR REPLACE FUNCTION notice.component_for_path(p_app text, p_path text)
RETURNS text
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_map jsonb := COALESCE(platform.settings_get('notice.page_map'), '{}'::jsonb) -> p_app;
  v_key text;
  v_best text;
BEGIN
  IF v_map IS NULL OR jsonb_typeof(v_map) <> 'object' THEN
    RETURN NULL;
  END IF;
  FOR v_key IN SELECT jsonb_object_keys(v_map) LOOP
    IF ((v_key = '/' AND p_path = '/') OR (v_key <> '/' AND p_path LIKE v_key || '%'))
       AND (v_best IS NULL OR char_length(v_key) > char_length(v_best)) THEN
      v_best := v_key;
    END IF;
  END LOOP;
  RETURN CASE WHEN v_best IS NULL THEN NULL ELSE v_map ->> v_best END;
END;
$$;

CREATE OR REPLACE FUNCTION api.notice_component_for_path(p_app text, p_path text)
RETURNS text
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT notice.component_for_path(p_app, p_path);
$$;

GRANT EXECUTE ON FUNCTION api.notice_component_for_path(text, text) TO anon, authenticated;

-- ============================================================
-- RETENTION (NF5.3)
-- ============================================================
CREATE OR REPLACE FUNCTION notice.purge_notices()
RETURNS int
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_user uuid := notice.require_publisher();
  v_months int := platform.setting_int('notice.retention_months', 24);
  v_count int := 0;
BEGIN
  -- approved: expired notices past the retention setting are removed
  DELETE FROM notice.notices
  WHERE status = 'expired'
    AND COALESCE(resolved_at, cancelled_at, ends_at) < now() - make_interval(months => v_months);
  GET DIAGNOSTICS v_count = ROW_COUNT;
  PERFORM core.audit('NOTICE_RETENTION_APPLIED', 'notice.notices', NULL, NULL,
    jsonb_build_object('removed', v_count, 'months', v_months));
  RETURN v_count;
END;
$$;

CREATE OR REPLACE FUNCTION api.notice_purge()
RETURNS int
LANGUAGE sql
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT notice.purge_notices();
$$;

GRANT EXECUTE ON FUNCTION api.notice_purge() TO authenticated;
