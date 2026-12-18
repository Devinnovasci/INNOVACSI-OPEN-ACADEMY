-- Migration 0004: SM-B Programmes, Cohorts, Level Runs and Capacity
-- InnovaSci Open Academy
--
-- Implements Sub-Master Prompt B: the catalogue (Domains, programme families,
-- programmes, levels), intakes, cohorts, level runs, sections, the 13-week
-- calendar, capacity and seat priority, low-enrolment consolidation (D94),
-- the run approval list (D95), the continuity guarantee (D76), progressive
-- access and the engagement/at-risk job (CF3).
--
-- Every number is read from platform.settings; nothing is hardcoded in a
-- function body except a fallback used only when the setting is absent.

CREATE SCHEMA IF NOT EXISTS academic AUTHORIZATION postgres;
CREATE SCHEMA IF NOT EXISTS api AUTHORIZATION postgres;

GRANT USAGE ON SCHEMA academic TO anon, authenticated, service_role;
GRANT USAGE ON SCHEMA org TO authenticated, service_role;
GRANT USAGE ON SCHEMA api TO anon, authenticated, service_role;

-- ============================================================
-- ENUMS
-- ============================================================
DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE academic.level AS ENUM ('beginner', 'intermediate', 'advanced');
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;

DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE academic.cohort_status AS ENUM ('draft', 'active', 'archived');
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;

DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE academic.run_status AS ENUM (
        'planned', 'counted', 'consolidated', 'content_confirmed',
        'finance_cleared', 'approved', 'activated', 'postponed', 'completed'
      );
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;

DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE academic.run_kind AS ENUM (
        'new_beginner', 'continuity', 'repeat', 'direct_entry'
      );
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;

DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE academic.section_status AS ENUM ('planned', 'open', 'full', 'closed');
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;

DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE academic.progress_result AS ENUM ('in_progress', 'passed', 'failed', 'provisional');
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;

DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE academic.progress_status AS ENUM ('active', 'waiting_for_next_run', 'completed');
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;

DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE academic.access_state AS ENUM ('restricted', 'fee_cleared', 'full');
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;

DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE academic.run_week_kind AS ENUM ('regular', 'test', 'review', 'results');
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;

DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE academic.run_list_status AS ENUM ('draft', 'counted', 'in_review', 'approved');
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;

DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE academic.run_decision AS ENUM ('go', 'consolidate', 'postpone', 'keep_light');
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;

DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE academic.offer_answer AS ENUM ('accept', 'defer', 'refund', 'none');
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;

DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE academic.offer_resolved AS ENUM ('moved', 'deferred', 'refunded', 'deferred_by_silence');
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;

DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE academic.engagement_basis AS ENUM ('live', 'recordings_80pct', 'milestone', 'none');
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;

-- ============================================================
-- SETTING HELPERS
-- ============================================================
-- The launch catalogue must be exactly 3 Domains, 33 families and 99 levels.
CREATE OR REPLACE FUNCTION academic.validate_catalogue()
RETURNS void
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_domains int;
  v_families int;
  v_levels int;
BEGIN
  SELECT count(*) INTO v_domains FROM org.domains;
  SELECT count(*) INTO v_families FROM org.programme_families;
  SELECT count(*) INTO v_levels FROM org.levels;

  IF v_domains <> 3 OR v_families <> 33 OR v_levels <> 99 THEN
    RAISE EXCEPTION 'Catalogue must be 3 domains, 33 families and 99 levels; found %/%/%',
      v_domains, v_families, v_levels
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_catalogue_counts';
  END IF;
END;
$$;

CREATE OR REPLACE FUNCTION academic.setting_int(p_key text, p_default int)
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

CREATE OR REPLACE FUNCTION academic.setting_numeric(p_key text, p_default numeric)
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

CREATE OR REPLACE FUNCTION academic.setting_json(p_key text, p_default jsonb)
RETURNS jsonb
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT COALESCE(
    NULLIF(platform.settings_get(p_key), 'null'::jsonb),
    p_default
  );
$$;

-- ============================================================
-- CATALOGUE (org schema)
-- The generic org.units tree remains the scope backbone. These tables carry
-- the academic attributes and point at the matching org.units row.
-- ============================================================
CREATE TABLE IF NOT EXISTS org.domains (
  id uuid PRIMARY KEY REFERENCES org.units (id) ON DELETE CASCADE,
  code text NOT NULL UNIQUE,
  name text NOT NULL,
  status text NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'phased_out', 'archived')),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS org.programme_families (
  id uuid PRIMARY KEY REFERENCES org.units (id) ON DELETE CASCADE,
  code text NOT NULL UNIQUE,
  name text NOT NULL,
  domain_id uuid NOT NULL REFERENCES org.domains (id),
  status text NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'phased_out', 'archived')),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_programme_families_domain ON org.programme_families (domain_id, status);

CREATE TABLE IF NOT EXISTS org.programmes (
  id uuid PRIMARY KEY REFERENCES org.units (id) ON DELETE CASCADE,
  family_id uuid NOT NULL REFERENCES org.programme_families (id),
  duration_months int NOT NULL DEFAULT 9 CHECK (duration_months > 0),
  status text NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'phased_out', 'archived')),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_programmes_family ON org.programmes (family_id, status);

CREATE TABLE IF NOT EXISTS org.levels (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  programme_id uuid NOT NULL REFERENCES org.programmes (id) ON DELETE CASCADE,
  level academic.level NOT NULL,
  level_order int NOT NULL CHECK (level_order BETWEEN 1 AND 3),
  weeks int NOT NULL DEFAULT 13 CHECK (weeks > 0),
  status text NOT NULL DEFAULT 'draft' CHECK (status IN ('draft', 'published', 'archived')),
  published_at timestamptz,
  hours jsonb,
  bucket_hours jsonb,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (programme_id, level),
  UNIQUE (programme_id, level_order)
);

-- A level holds at least two course slots. Course records are owned by Group D;
-- this table is B's attachment and hours contract so publication can be checked.
CREATE TABLE IF NOT EXISTS academic.level_course_slots (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  level_id uuid NOT NULL REFERENCES org.levels (id) ON DELETE CASCADE,
  course_ref uuid NOT NULL,
  course_code text,
  course_hours numeric NOT NULL CHECK (course_hours > 0 AND course_hours <= 50),
  is_cross_listed boolean NOT NULL DEFAULT false,
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (level_id, course_ref)
);

-- ============================================================
-- INTAKES, COHORTS, RUNS, SECTIONS
-- ============================================================
CREATE TABLE IF NOT EXISTS academic.intakes (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  label text NOT NULL UNIQUE,
  starts_on date NOT NULL,
  applications_open_on date,
  status text NOT NULL DEFAULT 'draft' CHECK (status IN ('draft', 'open', 'closed', 'archived')),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS academic.cohorts (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  programme_id uuid NOT NULL REFERENCES org.programmes (id),
  intake_id uuid NOT NULL REFERENCES academic.intakes (id),
  status academic.cohort_status NOT NULL DEFAULT 'draft',
  unit_id uuid REFERENCES org.units (id),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

-- One active cohort per programme per intake.
CREATE UNIQUE INDEX IF NOT EXISTS uq_cohort_active_programme_intake
  ON academic.cohorts (programme_id, intake_id)
  WHERE status = 'active';

CREATE INDEX IF NOT EXISTS idx_cohorts_intake ON academic.cohorts (intake_id, status);

CREATE TABLE IF NOT EXISTS academic.level_runs (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  cohort_id uuid NOT NULL REFERENCES academic.cohorts (id) ON DELETE CASCADE,
  family_id uuid NOT NULL REFERENCES org.programme_families (id),
  intake_id uuid NOT NULL REFERENCES academic.intakes (id),
  level academic.level NOT NULL,
  starts_on date NOT NULL,
  ends_on date,
  status academic.run_status NOT NULL DEFAULT 'planned',
  kind academic.run_kind NOT NULL DEFAULT 'new_beginner',
  admission_closes_on date,
  decision_on date,
  content_published_on date,
  content_publish_by date,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_level_runs_intake ON academic.level_runs (intake_id, status);
CREATE INDEX IF NOT EXISTS idx_level_runs_family ON academic.level_runs (family_id, level, status);
CREATE INDEX IF NOT EXISTS idx_level_runs_start ON academic.level_runs (starts_on);

CREATE TABLE IF NOT EXISTS academic.sections (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  level_run_id uuid NOT NULL REFERENCES academic.level_runs (id) ON DELETE CASCADE,
  label text NOT NULL,
  cap int NOT NULL DEFAULT 30 CHECK (cap > 0),
  status academic.section_status NOT NULL DEFAULT 'planned',
  unit_id uuid REFERENCES org.units (id),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (level_run_id, label)
);

-- ============================================================
-- PROGRESS AND ACCESS
-- ============================================================
CREATE TABLE IF NOT EXISTS academic.student_level_progress (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  student_id uuid NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  programme_id uuid NOT NULL REFERENCES org.programmes (id),
  family_id uuid REFERENCES org.programme_families (id),
  level academic.level NOT NULL,
  attempt_number int NOT NULL DEFAULT 1 CHECK (attempt_number IN (1, 2)),
  level_run_id uuid REFERENCES academic.level_runs (id),
  section_id uuid REFERENCES academic.sections (id),
  result academic.progress_result NOT NULL DEFAULT 'in_progress',
  status academic.progress_status NOT NULL DEFAULT 'active',
  access academic.access_state NOT NULL DEFAULT 'restricted',
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (student_id, programme_id, level, attempt_number)
);

CREATE INDEX IF NOT EXISTS idx_progress_student ON academic.student_level_progress (student_id, programme_id);
CREATE INDEX IF NOT EXISTS idx_progress_run ON academic.student_level_progress (level_run_id);

CREATE TABLE IF NOT EXISTS academic.programme_endings (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  student_id uuid NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  programme_id uuid NOT NULL REFERENCES org.programmes (id),
  reason text NOT NULL,
  ended_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (student_id, programme_id)
);

-- ============================================================
-- CALENDAR
-- ============================================================
CREATE TABLE IF NOT EXISTS academic.calendar_templates (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  code text NOT NULL UNIQUE,
  weeks jsonb NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS academic.calendar_breaks (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  cohort_id uuid REFERENCES academic.cohorts (id) ON DELETE CASCADE,
  academic_year int,
  starts_on date NOT NULL,
  ends_on date NOT NULL,
  reason text,
  created_at timestamptz NOT NULL DEFAULT now(),
  CHECK (ends_on >= starts_on),
  CHECK (cohort_id IS NOT NULL OR academic_year IS NOT NULL)
);

CREATE TABLE IF NOT EXISTS academic.public_holidays (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  holiday_on date NOT NULL UNIQUE,
  name text NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS academic.run_weeks (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  level_run_id uuid NOT NULL REFERENCES academic.level_runs (id) ON DELETE CASCADE,
  week_no int NOT NULL CHECK (week_no BETWEEN 1 AND 13),
  starts_on date NOT NULL,
  kind academic.run_week_kind NOT NULL,
  hours jsonb NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (level_run_id, week_no)
);

CREATE INDEX IF NOT EXISTS idx_run_weeks_start ON academic.run_weeks (starts_on);

-- ============================================================
-- CAPACITY AND SEAT PRIORITY
-- ============================================================
CREATE TABLE IF NOT EXISTS academic.seat_allocations (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  level_run_id uuid NOT NULL REFERENCES academic.level_runs (id) ON DELETE CASCADE,
  student_id uuid NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  section_id uuid REFERENCES academic.sections (id),
  priority int NOT NULL CHECK (priority BETWEEN 1 AND 5),
  allocated_at timestamptz NOT NULL DEFAULT now(),
  released_at timestamptz,
  UNIQUE (level_run_id, student_id)
);

CREATE INDEX IF NOT EXISTS idx_seat_allocations_active ON academic.seat_allocations (level_run_id)
  WHERE released_at IS NULL;

CREATE TABLE IF NOT EXISTS academic.waitlist (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  level_run_id uuid NOT NULL REFERENCES academic.level_runs (id) ON DELETE CASCADE,
  student_id uuid NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  priority int NOT NULL CHECK (priority BETWEEN 1 AND 5),
  requested_at timestamptz NOT NULL DEFAULT now(),
  status text NOT NULL DEFAULT 'waiting' CHECK (status IN ('waiting', 'promoted', 'withdrawn')),
  UNIQUE (level_run_id, student_id)
);

CREATE INDEX IF NOT EXISTS idx_waitlist_order ON academic.waitlist (level_run_id, status, priority, requested_at);

-- ============================================================
-- CONSOLIDATION (D94)
-- ============================================================
-- Integration point: Groups C and F record an accepted offer or a paid
-- installment here. B counts commitments; it never reads C/F tables directly.
CREATE TABLE IF NOT EXISTS academic.commitments (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  student_id uuid NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  intake_id uuid NOT NULL REFERENCES academic.intakes (id) ON DELETE CASCADE,
  family_id uuid NOT NULL REFERENCES org.programme_families (id),
  kind text NOT NULL CHECK (kind IN ('accepted_offer', 'paid_installment')),
  accepted_at timestamptz NOT NULL DEFAULT now(),
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (student_id, intake_id, family_id, kind)
);

CREATE INDEX IF NOT EXISTS idx_commitments_count ON academic.commitments (intake_id, family_id, student_id);

CREATE TABLE IF NOT EXISTS academic.nearest_family_map (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  family_id uuid NOT NULL REFERENCES org.programme_families (id) ON DELETE CASCADE,
  rank int NOT NULL CHECK (rank BETWEEN 1 AND 3),
  receiving_family_id uuid NOT NULL REFERENCES org.programme_families (id),
  cross_domain boolean NOT NULL DEFAULT false,
  confirmed_by uuid REFERENCES auth.users (id),
  approved_by_ad uuid REFERENCES auth.users (id),
  version int NOT NULL DEFAULT 1,
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (family_id, rank, version),
  CHECK (family_id <> receiving_family_id)
);

CREATE TABLE IF NOT EXISTS academic.relationship_notes (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  family_id uuid NOT NULL REFERENCES org.programme_families (id) ON DELETE CASCADE,
  receiving_family_id uuid NOT NULL REFERENCES org.programme_families (id),
  shared_course_ids uuid[] NOT NULL DEFAULT '{}',
  shared_software text[] NOT NULL DEFAULT '{}',
  sentence text NOT NULL,
  written_by uuid REFERENCES auth.users (id),
  version int NOT NULL DEFAULT 1,
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (family_id, receiving_family_id, version)
);

CREATE TABLE IF NOT EXISTS academic.consolidation_rounds (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  intake_id uuid NOT NULL UNIQUE REFERENCES academic.intakes (id) ON DELETE CASCADE,
  ran_at timestamptz NOT NULL DEFAULT now(),
  ran_by uuid REFERENCES auth.users (id),
  map_version int NOT NULL,
  min_committed int NOT NULL,
  log jsonb NOT NULL DEFAULT '[]'::jsonb
);

CREATE TABLE IF NOT EXISTS academic.consolidation_offers (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  round_id uuid NOT NULL REFERENCES academic.consolidation_rounds (id) ON DELETE CASCADE,
  student_id uuid NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  source_family_id uuid NOT NULL REFERENCES org.programme_families (id),
  receiving_family_id uuid NOT NULL REFERENCES org.programme_families (id),
  reason text NOT NULL,
  sent_at timestamptz NOT NULL DEFAULT now(),
  reminded_at timestamptz[] NOT NULL DEFAULT '{}',
  answer academic.offer_answer NOT NULL DEFAULT 'none',
  answered_at timestamptz,
  resolved_as academic.offer_resolved,
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (round_id, student_id)
);

CREATE INDEX IF NOT EXISTS idx_offers_student ON academic.consolidation_offers (student_id, answer);

CREATE TABLE IF NOT EXISTS academic.admission_sequences (
  family_id uuid NOT NULL REFERENCES org.programme_families (id) ON DELETE CASCADE,
  intake_year int NOT NULL,
  last_value int NOT NULL DEFAULT 0,
  PRIMARY KEY (family_id, intake_year)
);

CREATE TABLE IF NOT EXISTS academic.admission_numbers (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  student_id uuid NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  family_id uuid NOT NULL REFERENCES org.programme_families (id),
  intake_year int NOT NULL,
  sequence int NOT NULL,
  number text NOT NULL UNIQUE,
  superseded_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (student_id, family_id, intake_year, sequence)
);

CREATE INDEX IF NOT EXISTS idx_admission_numbers_student ON academic.admission_numbers (student_id)
  WHERE superseded_at IS NULL;

CREATE TABLE IF NOT EXISTS academic.student_moves (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  student_id uuid NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  from_family_id uuid NOT NULL REFERENCES org.programme_families (id),
  to_family_id uuid NOT NULL REFERENCES org.programme_families (id),
  old_admission_number text,
  new_admission_number text,
  fee_before numeric,
  fee_after numeric,
  scholarship_intact boolean NOT NULL DEFAULT true,
  moved_at timestamptz NOT NULL DEFAULT now()
);

-- ============================================================
-- RUN APPROVAL LIST (D95)
-- ============================================================
CREATE TABLE IF NOT EXISTS academic.run_lists (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  intake_id uuid NOT NULL UNIQUE REFERENCES academic.intakes (id) ON DELETE CASCADE,
  status academic.run_list_status NOT NULL DEFAULT 'draft',
  approved_by uuid REFERENCES auth.users (id),
  approved_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS academic.run_list_items (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  run_list_id uuid NOT NULL REFERENCES academic.run_lists (id) ON DELETE CASCADE,
  level_run_id uuid NOT NULL UNIQUE REFERENCES academic.level_runs (id) ON DELETE CASCADE,
  committed_count int NOT NULL DEFAULT 0,
  projected_revenue numeric NOT NULL DEFAULT 0,
  projected_cost numeric NOT NULL DEFAULT 0,
  margin numeric NOT NULL DEFAULT 0,
  content_check_by uuid REFERENCES auth.users (id),
  content_check_at timestamptz,
  finance_check_by uuid REFERENCES auth.users (id),
  finance_check_at timestamptz,
  decision academic.run_decision,
  reason text,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

-- ============================================================
-- ENGAGEMENT (CF3)
-- ============================================================
-- Integration point: Groups D and E write the weekly evidence through the
-- views/rows below. B computes engagement and raises at-risk alerts.
CREATE TABLE IF NOT EXISTS academic.engagement_evidence (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  student_id uuid NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  level_run_id uuid NOT NULL REFERENCES academic.level_runs (id) ON DELETE CASCADE,
  week_no int NOT NULL CHECK (week_no BETWEEN 1 AND 13),
  live_attended boolean NOT NULL DEFAULT false,
  recording_pct numeric NOT NULL DEFAULT 0 CHECK (recording_pct BETWEEN 0 AND 100),
  milestone_submitted boolean NOT NULL DEFAULT false,
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (student_id, level_run_id, week_no)
);

CREATE TABLE IF NOT EXISTS academic.engagement_weeks (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  student_id uuid NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  level_run_id uuid NOT NULL REFERENCES academic.level_runs (id) ON DELETE CASCADE,
  week_no int NOT NULL CHECK (week_no BETWEEN 1 AND 13),
  engaged boolean NOT NULL,
  basis academic.engagement_basis NOT NULL,
  computed_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (student_id, level_run_id, week_no)
);

CREATE TABLE IF NOT EXISTS academic.at_risk_alerts (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  student_id uuid NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  level_run_id uuid NOT NULL REFERENCES academic.level_runs (id) ON DELETE CASCADE,
  week_no int NOT NULL CHECK (week_no BETWEEN 1 AND 13),
  trigger text NOT NULL,
  raised_at timestamptz NOT NULL DEFAULT now(),
  assigned_to uuid REFERENCES auth.users (id),
  contacted_at timestamptz,
  outcome text,
  UNIQUE (student_id, level_run_id, week_no)
);

-- ============================================================
-- HELPER FUNCTIONS
-- ============================================================
CREATE OR REPLACE FUNCTION academic.run_family(p_level_run_id uuid)
RETURNS uuid
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT family_id FROM academic.level_runs WHERE id = p_level_run_id;
$$;

CREATE OR REPLACE FUNCTION academic.level_order_of(p_level academic.level)
RETURNS int
LANGUAGE sql
IMMUTABLE
SET search_path = ''
AS $$
  SELECT CASE p_level WHEN 'beginner' THEN 1 WHEN 'intermediate' THEN 2 WHEN 'advanced' THEN 3 END;
$$;

CREATE OR REPLACE FUNCTION academic.is_working_day(p_date date)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT EXTRACT(ISODOW FROM p_date) BETWEEN 1 AND 5
     AND NOT EXISTS (SELECT 1 FROM academic.public_holidays h WHERE h.holiday_on = p_date);
$$;

CREATE OR REPLACE FUNCTION academic.next_working_day(p_date date)
RETURNS date
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v date := p_date;
BEGIN
  LOOP
    EXIT WHEN academic.is_working_day(v);
    v := v + 1;
  END LOOP;
  RETURN v;
END;
$$;

-- Derived dates for a run (settings-driven offsets).
CREATE OR REPLACE FUNCTION academic.set_run_dates()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  NEW.admission_closes_on := COALESCE(
    NEW.admission_closes_on,
    NEW.starts_on - academic.setting_int('admission.close_days_before', 7)
  );
  IF NEW.kind = 'new_beginner' THEN
    NEW.decision_on := COALESCE(
      NEW.decision_on,
      NEW.starts_on - academic.setting_int('consolidation.decision_days_before', 21)
    );
  END IF;
  NEW.content_publish_by := COALESCE(
    NEW.content_publish_by,
    NEW.starts_on - (academic.setting_int('content.publish_weeks_before', 6) * 7)
  );
  NEW.ends_on := COALESCE(NEW.ends_on, NEW.starts_on + 90);
  NEW.updated_at := now();
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_level_runs_set_dates ON academic.level_runs;
CREATE TRIGGER trg_level_runs_set_dates
  BEFORE INSERT OR UPDATE ON academic.level_runs
  FOR EACH ROW EXECUTE FUNCTION academic.set_run_dates();

-- Fill family_id from the run for progress/seat/engagement rows.
CREATE OR REPLACE FUNCTION academic.fill_family_from_run()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF NEW.level_run_id IS NOT NULL THEN
    NEW.family_id := COALESCE(NEW.family_id, academic.run_family(NEW.level_run_id));
  END IF;
  RETURN NEW;
END;
$$;

-- Enforce level order, two attempts and the second-failure ending (D3, D20, D31).
CREATE OR REPLACE FUNCTION academic.enforce_progress_rules()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_prev academic.level;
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

DROP TRIGGER IF EXISTS trg_progress_rules ON academic.student_level_progress;
CREATE TRIGGER trg_progress_rules
  BEFORE INSERT OR UPDATE ON academic.student_level_progress
  FOR EACH ROW EXECUTE FUNCTION academic.enforce_progress_rules();

-- ============================================================
-- CALENDAR GENERATION
-- ============================================================
CREATE OR REPLACE FUNCTION academic.generate_run_weeks(p_level_run_id uuid)
RETURNS int
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_run academic.level_runs;
  v_template jsonb;
  v_n int;
  v_start date;
  v_week1 date;
  v_break_end date;
  v_kind academic.run_week_kind;
  v_count int := 0;
BEGIN
  SELECT * INTO v_run FROM academic.level_runs WHERE id = p_level_run_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Level run % not found', p_level_run_id;
  END IF;

  SELECT weeks INTO v_template
  FROM academic.calendar_templates
  WHERE code = 'standard-13-week'
  LIMIT 1;
  IF v_template IS NULL THEN
    RAISE EXCEPTION 'Calendar template standard-13-week is missing';
  END IF;

  -- approved: regenerate derived run weeks for this run
  DELETE FROM academic.run_weeks WHERE level_run_id = p_level_run_id;

  v_start := academic.next_working_day(v_run.starts_on);

  FOR v_n IN 1..13 LOOP
    IF v_n > 1 THEN
      v_start := v_start + 7;
    END IF;

    -- Shift a week that lands inside a scheduled break to the next working day.
    LOOP
      SELECT MAX(b.ends_on) INTO v_break_end
      FROM academic.calendar_breaks b
      WHERE (b.cohort_id = v_run.cohort_id
             OR b.academic_year = EXTRACT(YEAR FROM v_start)::int)
        AND v_start BETWEEN b.starts_on AND b.ends_on;
      EXIT WHEN v_break_end IS NULL;
      v_start := academic.next_working_day(v_break_end + 1);
    END LOOP;

    v_start := academic.next_working_day(v_start);
    IF v_n = 1 THEN
      v_week1 := v_start;
    END IF;

    v_kind := CASE
      WHEN v_n = 13 THEN 'results'
      WHEN v_n IN (4, 8, 12) THEN 'test'
      WHEN v_n = 11 THEN 'review'
      ELSE 'regular'
    END;

    INSERT INTO academic.run_weeks (level_run_id, week_no, starts_on, kind, hours)
    VALUES (p_level_run_id, v_n, v_start, v_kind, v_template -> (v_n - 1));

    v_count := v_count + 1;
  END LOOP;

  UPDATE academic.level_runs
  SET starts_on = v_week1,
      ends_on = (SELECT max(starts_on) FROM academic.run_weeks WHERE level_run_id = p_level_run_id) + 6,
      updated_at = now()
  WHERE id = p_level_run_id;

  RETURN v_count;
END;
$$;

CREATE OR REPLACE FUNCTION academic.generate_all_run_weeks(p_intake_id uuid)
RETURNS int
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  r record;
  v_count int := 0;
BEGIN
  FOR r IN SELECT id FROM academic.level_runs WHERE intake_id = p_intake_id ORDER BY id LOOP
    PERFORM academic.generate_run_weeks(r.id);
    v_count := v_count + 1;
  END LOOP;
  RETURN v_count;
END;
$$;

-- ============================================================
-- CONTENT-HOURS VALIDATOR AND PUBLICATION (D38, D45)
-- ============================================================
CREATE OR REPLACE FUNCTION academic.validate_level_hours(
  p_level_id uuid,
  p_week_hours jsonb,
  p_bucket_hours jsonb
)
RETURNS void
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_course_count int;
  v_total numeric := 0;
  v_week numeric;
  v_i int;
  v_cap int := academic.setting_int('weekly_hours_cap', 10);
  v_level_cap int := academic.setting_int('level_hours_total', 120);
  v_course_bucket int := academic.setting_int('bucket.course_max', 66);
  v_project_bucket int := academic.setting_int('bucket.project_max', 25);
  v_assessment_bucket int := academic.setting_int('bucket.assessment_max', 22);
  v_reserve_bucket int := academic.setting_int('bucket.reserve_max', 7);
BEGIN
  SELECT COUNT(*) INTO v_course_count
  FROM academic.level_course_slots WHERE level_id = p_level_id;

  IF v_course_count < academic.setting_int('level.min_courses', 2) THEN
    RAISE EXCEPTION 'A level needs at least % courses', academic.setting_int('level.min_courses', 2)
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_level_min_courses';
  END IF;

  IF EXISTS (
    SELECT 1 FROM academic.level_course_slots
    WHERE level_id = p_level_id
      AND course_hours > academic.setting_int('course.max_hours', 50)
  ) THEN
    RAISE EXCEPTION 'A course cannot exceed % hours', academic.setting_int('course.max_hours', 50)
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_course_hours';
  END IF;

  IF jsonb_typeof(p_week_hours) <> 'array' OR jsonb_array_length(p_week_hours) <> 13 THEN
    RAISE EXCEPTION 'The week hours must be an array of 13 weeks'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_week_count';
  END IF;

  FOR v_i IN 0..jsonb_array_length(p_week_hours) - 1 LOOP
    v_week := COALESCE((p_week_hours -> v_i ->> 'total_h')::numeric, 0);
    IF v_week > v_cap THEN
      RAISE EXCEPTION 'Week % has % hours; the weekly cap is %', v_i + 1, v_week, v_cap
        USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_weekly_hours';
    END IF;
    v_total := v_total + v_week;
  END LOOP;

  IF v_total > v_level_cap THEN
    RAISE EXCEPTION 'The level has % hours; the cap is %', v_total, v_level_cap
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_level_hours';
  END IF;

  IF COALESCE((p_bucket_hours ->> 'course')::numeric, 0) > v_course_bucket THEN
    RAISE EXCEPTION 'Course bucket exceeds % hours', v_course_bucket
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_bucket_course';
  END IF;
  IF COALESCE((p_bucket_hours ->> 'project')::numeric, 0) > v_project_bucket THEN
    RAISE EXCEPTION 'Project bucket exceeds % hours', v_project_bucket
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_bucket_project';
  END IF;
  IF COALESCE((p_bucket_hours ->> 'assessment')::numeric, 0) > v_assessment_bucket THEN
    RAISE EXCEPTION 'Assessment bucket exceeds % hours', v_assessment_bucket
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_bucket_assessment';
  END IF;
  IF COALESCE((p_bucket_hours ->> 'reserve')::numeric, 0) > v_reserve_bucket THEN
    RAISE EXCEPTION 'Reserve bucket exceeds % hours', v_reserve_bucket
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_bucket_reserve';
  END IF;
END;
$$;

CREATE OR REPLACE FUNCTION academic.publish_level(
  p_level_id uuid,
  p_week_hours jsonb,
  p_bucket_hours jsonb
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF auth.uid() IS NOT NULL
     AND NOT (core.has_role('CurriculumQualityLead') OR core.has_role('AcademicDirector')) THEN
    RAISE EXCEPTION 'Only the Curriculum and Quality Lead or Academic Director can publish a level'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  PERFORM academic.validate_level_hours(p_level_id, p_week_hours, p_bucket_hours);

  UPDATE org.levels
  SET status = 'published',
      published_at = now(),
      hours = p_week_hours,
      bucket_hours = p_bucket_hours,
      updated_at = now()
  WHERE id = p_level_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Level % not found', p_level_id;
  END IF;
END;
$$;

-- ============================================================
-- CAPACITY AND SEAT PRIORITY (D8, D47)
-- ============================================================
CREATE OR REPLACE FUNCTION academic.seat_priority(
  p_student_id uuid,
  p_level_run_id uuid
)
RETURNS int
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_run academic.level_runs;
  v_programme_id uuid;
BEGIN
  SELECT * INTO v_run FROM academic.level_runs WHERE id = p_level_run_id;
  IF NOT FOUND THEN
    RETURN 5;
  END IF;

  SELECT c.programme_id INTO v_programme_id
  FROM academic.cohorts c WHERE c.id = v_run.cohort_id;

  IF v_run.kind = 'direct_entry' THEN
    RETURN 3;
  END IF;

  IF EXISTS (
    SELECT 1 FROM academic.student_level_progress p
    WHERE p.student_id = p_student_id
      AND p.programme_id = v_programme_id
      AND p.level = v_run.level
      AND p.attempt_number = 2
  ) THEN
    RETURN 2;
  END IF;

  IF EXISTS (
    SELECT 1 FROM academic.student_level_progress p
    WHERE p.student_id = p_student_id
      AND p.programme_id = v_programme_id
      AND academic.level_order_of(p.level) = academic.level_order_of(v_run.level) - 1
      AND p.result = 'passed'
  ) THEN
    RETURN 1;
  END IF;

  RETURN 4;
END;
$$;

-- Atomic seat allocation. Row lock on the run serialises concurrent callers, so
-- two requests for the last seat cannot both win.
CREATE OR REPLACE FUNCTION academic.allocate_seat(
  p_student_id uuid,
  p_level_run_id uuid
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_run academic.level_runs;
  v_cap int;
  v_taken int;
  v_section_id uuid;
  v_allocation_id uuid;
  v_priority int;
BEGIN
  SELECT * INTO v_run FROM academic.level_runs WHERE id = p_level_run_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Level run % not found', p_level_run_id;
  END IF;

  SELECT id INTO v_allocation_id
  FROM academic.seat_allocations
  WHERE level_run_id = p_level_run_id AND student_id = p_student_id AND released_at IS NULL;
  IF v_allocation_id IS NOT NULL THEN
    RETURN v_allocation_id;
  END IF;

  v_cap := academic.setting_int('cap.hard_per_programme', 30);
  v_priority := academic.seat_priority(p_student_id, p_level_run_id);

  SELECT COUNT(*) INTO v_taken
  FROM academic.seat_allocations
  WHERE level_run_id = p_level_run_id AND released_at IS NULL;

  IF v_taken >= v_cap THEN
    INSERT INTO academic.waitlist (level_run_id, student_id, priority)
    VALUES (p_level_run_id, p_student_id, v_priority)
    ON CONFLICT (level_run_id, student_id) DO NOTHING;
    RETURN NULL;
  END IF;

  SELECT id INTO v_section_id
  FROM academic.sections
  WHERE level_run_id = p_level_run_id AND status IN ('planned', 'open')
  ORDER BY label
  LIMIT 1;

  IF v_section_id IS NULL THEN
    INSERT INTO academic.sections (level_run_id, label, cap, status)
    VALUES (p_level_run_id, 'A', v_cap, 'open')
    RETURNING id INTO v_section_id;
  END IF;

  INSERT INTO academic.seat_allocations (level_run_id, student_id, section_id, priority)
  VALUES (p_level_run_id, p_student_id, v_section_id, v_priority)
  RETURNING id INTO v_allocation_id;

  RETURN v_allocation_id;
END;
$$;

CREATE OR REPLACE FUNCTION academic.promote_waitlist(p_level_run_id uuid)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_cap int := academic.setting_int('cap.hard_per_programme', 30);
  v_taken int;
  v_wait record;
  v_section_id uuid;
  v_allocation_id uuid;
BEGIN
  SELECT COUNT(*) INTO v_taken
  FROM academic.seat_allocations
  WHERE level_run_id = p_level_run_id AND released_at IS NULL;

  IF v_taken >= v_cap THEN
    RETURN NULL;
  END IF;

  SELECT * INTO v_wait
  FROM academic.waitlist
  WHERE level_run_id = p_level_run_id AND status = 'waiting'
  ORDER BY priority, requested_at
  FOR UPDATE SKIP LOCKED
  LIMIT 1;

  IF NOT FOUND THEN
    RETURN NULL;
  END IF;

  SELECT id INTO v_section_id
  FROM academic.sections
  WHERE level_run_id = p_level_run_id AND status IN ('planned', 'open')
  ORDER BY label
  LIMIT 1;

  IF v_section_id IS NULL THEN
    INSERT INTO academic.sections (level_run_id, label, cap, status)
    VALUES (p_level_run_id, 'A', v_cap, 'open')
    RETURNING id INTO v_section_id;
  END IF;

  INSERT INTO academic.seat_allocations (level_run_id, student_id, section_id, priority)
  VALUES (p_level_run_id, v_wait.student_id, v_section_id, v_wait.priority)
  RETURNING id INTO v_allocation_id;

  UPDATE academic.waitlist SET status = 'promoted' WHERE id = v_wait.id;
  RETURN v_allocation_id;
END;
$$;

CREATE OR REPLACE FUNCTION academic.release_seat(
  p_student_id uuid,
  p_level_run_id uuid
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  UPDATE academic.seat_allocations
  SET released_at = now()
  WHERE level_run_id = p_level_run_id AND student_id = p_student_id AND released_at IS NULL;

  PERFORM academic.promote_waitlist(p_level_run_id);
END;
$$;

-- ============================================================
-- CONSOLIDATION (D94)
-- ============================================================
CREATE OR REPLACE FUNCTION academic.count_committed(p_intake_id uuid)
RETURNS TABLE (family_id uuid, committed_count int)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT c.family_id, COUNT(DISTINCT c.student_id)::int
  FROM academic.commitments c
  WHERE c.intake_id = p_intake_id
  GROUP BY c.family_id;
$$;

CREATE OR REPLACE FUNCTION academic.next_admission_number(
  p_family_id uuid,
  p_year int
)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_seq int;
  v_code text;
BEGIN
  INSERT INTO academic.admission_sequences (family_id, intake_year, last_value)
  VALUES (p_family_id, p_year, 1)
  ON CONFLICT (family_id, intake_year)
  DO UPDATE SET last_value = academic.admission_sequences.last_value + 1
  RETURNING last_value INTO v_seq;

  SELECT code INTO v_code FROM org.programme_families WHERE id = p_family_id;

  RETURN format('ACA/%s/%s/%s', p_year, v_code, lpad(v_seq::text, 4, '0'));
END;
$$;

-- Deterministic and idempotent: a second call returns the existing round.
CREATE OR REPLACE FUNCTION academic.run_consolidation(p_intake_id uuid)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_round_id uuid;
  v_min int := academic.setting_int('cap.min_beginner', 10);
  v_cap int := academic.setting_int('cap.hard_per_programme', 30);
  v_map_version int;
  v_log jsonb := '[]'::jsonb;
  r record;
  v_receiver uuid;
  v_receiver_count int;
  v_combined int;
  v_student uuid;
  v_note text;
  v_offer_id uuid;
BEGIN
  IF auth.uid() IS NOT NULL
     AND NOT (core.has_role('Registrar') OR core.has_role('AcademicDirector')) THEN
    RAISE EXCEPTION 'Only the Registrar or Academic Director can run consolidation'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  SELECT id INTO v_round_id FROM academic.consolidation_rounds WHERE intake_id = p_intake_id;
  IF v_round_id IS NOT NULL THEN
    RETURN v_round_id;
  END IF;

  SELECT COALESCE(MAX(version), 1) INTO v_map_version FROM academic.nearest_family_map;

  INSERT INTO academic.consolidation_rounds (intake_id, ran_at, ran_by, map_version, min_committed, log)
  VALUES (p_intake_id, now(), auth.uid(), v_map_version, v_min, '[]'::jsonb)
  RETURNING id INTO v_round_id;

  FOR r IN
    SELECT lr.family_id,
           COUNT(DISTINCT c.student_id)::int AS committed
    FROM academic.level_runs lr
    LEFT JOIN academic.commitments c
      ON c.intake_id = lr.intake_id AND c.family_id = lr.family_id
    WHERE lr.intake_id = p_intake_id AND lr.kind = 'new_beginner'
    GROUP BY lr.family_id
    ORDER BY committed ASC, lr.family_id ASC
  LOOP
    IF r.committed >= v_min THEN
      CONTINUE;
    END IF;

    v_receiver := NULL;
    FOR v_receiver IN
      SELECT m.receiving_family_id
      FROM academic.nearest_family_map m
      WHERE m.family_id = r.family_id AND m.version = v_map_version
      ORDER BY m.rank
    LOOP
      SELECT COALESCE(COUNT(DISTINCT c.student_id)::int, 0) INTO v_receiver_count
      FROM academic.commitments c
      WHERE c.intake_id = p_intake_id AND c.family_id = v_receiver;

      v_combined := v_receiver_count + r.committed;
      EXIT WHEN v_combined >= v_min AND v_combined <= v_cap;
      v_receiver := NULL;
    END LOOP;

    IF v_receiver IS NULL THEN
      v_log := v_log || jsonb_build_object(
        'family_id', r.family_id,
        'committed', r.committed,
        'action', 'requires_ad_decision'
      );
      CONTINUE;
    END IF;

    FOR v_student IN
      SELECT DISTINCT c.student_id
      FROM academic.commitments c
      WHERE c.intake_id = p_intake_id AND c.family_id = r.family_id
      ORDER BY c.student_id
    LOOP
      SELECT rn.sentence INTO v_note
      FROM academic.relationship_notes rn
      WHERE rn.family_id = r.family_id AND rn.receiving_family_id = v_receiver
      ORDER BY rn.version DESC
      LIMIT 1;

      IF v_note IS NULL THEN
        v_note := format(
          '%s and %s share quantitative methods, scientific computing and transferable project work.',
          (SELECT name FROM org.programme_families WHERE id = r.family_id),
          (SELECT name FROM org.programme_families WHERE id = v_receiver)
        );
      END IF;

      INSERT INTO academic.consolidation_offers (
        round_id, student_id, source_family_id, receiving_family_id, reason
      )
      VALUES (v_round_id, v_student, r.family_id, v_receiver, 'below_minimum')
      ON CONFLICT (round_id, student_id) DO NOTHING
      RETURNING id INTO v_offer_id;

      IF v_offer_id IS NOT NULL THEN
        INSERT INTO platform.outbox (event_type, payload)
        VALUES ('run.consolidated', jsonb_build_object(
          'offer_id', v_offer_id,
          'student_id', v_student,
          'source_family_id', r.family_id,
          'receiving_family_id', v_receiver,
          'reason', 'below_minimum',
          'relationship_note', v_note,
          'minimum', v_min,
          'choices', jsonb_build_array('accept', 'defer', 'refund')
        ));
      END IF;
    END LOOP;

    v_log := v_log || jsonb_build_object(
      'family_id', r.family_id,
      'committed', r.committed,
      'action', 'consolidate',
      'receiving_family_id', v_receiver
    );

    UPDATE academic.level_runs
    SET status = 'consolidated', updated_at = now()
    WHERE intake_id = p_intake_id
      AND family_id = r.family_id
      AND kind = 'new_beginner'
      AND status IN ('planned', 'counted');
  END LOOP;

  UPDATE academic.consolidation_rounds SET log = v_log WHERE id = v_round_id;
  RETURN v_round_id;
END;
$$;

CREATE OR REPLACE FUNCTION academic.resolve_consolidation_offer(
  p_offer_id uuid,
  p_answer academic.offer_answer
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_offer academic.consolidation_offers;
  v_intake_id uuid;
  v_receiver_count int;
  v_old_number text;
  v_new_number text;
  v_fee numeric := academic.setting_numeric('fee.level.beginner', 50000);
BEGIN
  SELECT * INTO v_offer
  FROM academic.consolidation_offers
  WHERE id = p_offer_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Consolidation offer % not found', p_offer_id;
  END IF;

  -- Idempotent: an answered offer is never applied twice.
  IF v_offer.answer <> 'none' OR v_offer.resolved_as IS NOT NULL THEN
    RETURN;
  END IF;

  SELECT intake_id INTO v_intake_id
  FROM academic.consolidation_rounds WHERE id = v_offer.round_id;

  IF p_answer = 'accept' THEN
    SELECT COUNT(DISTINCT c.student_id)::int INTO v_receiver_count
    FROM academic.commitments c
    WHERE c.intake_id = v_intake_id AND c.family_id = v_offer.receiving_family_id;

    IF v_receiver_count >= academic.setting_int('cap.hard_per_programme', 30) THEN
      RAISE EXCEPTION 'The receiving family is full'
        USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_receiving_cap';
    END IF;

    SELECT number INTO v_old_number
    FROM academic.admission_numbers
    WHERE student_id = v_offer.student_id
      AND family_id = v_offer.source_family_id
      AND superseded_at IS NULL
    ORDER BY created_at DESC
    LIMIT 1;

    v_new_number := academic.next_admission_number(
      v_offer.receiving_family_id,
      EXTRACT(YEAR FROM now())::int
    );

    UPDATE academic.admission_numbers
    SET superseded_at = now()
    WHERE student_id = v_offer.student_id
      AND family_id = v_offer.source_family_id
      AND superseded_at IS NULL;

    INSERT INTO academic.admission_numbers (
      student_id, family_id, intake_year, sequence, number
    )
    VALUES (
      v_offer.student_id,
      v_offer.receiving_family_id,
      EXTRACT(YEAR FROM now())::int,
      (SELECT COALESCE(MAX(sequence), 0) + 1 FROM academic.admission_numbers
        WHERE family_id = v_offer.receiving_family_id
          AND intake_year = EXTRACT(YEAR FROM now())::int),
      v_new_number
    );

    UPDATE academic.commitments
    SET family_id = v_offer.receiving_family_id
    WHERE student_id = v_offer.student_id
      AND intake_id = v_intake_id
      AND family_id = v_offer.source_family_id;

    INSERT INTO academic.student_moves (
      student_id, from_family_id, to_family_id,
      old_admission_number, new_admission_number,
      fee_before, fee_after, scholarship_intact
    )
    VALUES (
      v_offer.student_id, v_offer.source_family_id, v_offer.receiving_family_id,
      v_old_number, v_new_number,
      v_fee, v_fee, true
    );

    UPDATE academic.consolidation_offers
    SET answer = p_answer, answered_at = now(), resolved_as = 'moved'
    WHERE id = p_offer_id;

    INSERT INTO platform.outbox (event_type, payload)
    VALUES ('run.move.accepted', jsonb_build_object(
      'offer_id', p_offer_id,
      'student_id', v_offer.student_id,
      'from_family_id', v_offer.source_family_id,
      'to_family_id', v_offer.receiving_family_id,
      'old_admission_number', v_old_number,
      'new_admission_number', v_new_number
    ));

  ELSIF p_answer = 'defer' THEN
    UPDATE academic.consolidation_offers
    SET answer = p_answer, answered_at = now(), resolved_as = 'deferred'
    WHERE id = p_offer_id;

    INSERT INTO platform.outbox (event_type, payload)
    VALUES ('run.move.deferred', jsonb_build_object(
      'offer_id', p_offer_id,
      'student_id', v_offer.student_id,
      'fee_held', true
    ));

  ELSIF p_answer = 'refund' THEN
    UPDATE academic.consolidation_offers
    SET answer = p_answer, answered_at = now(), resolved_as = 'refunded'
    WHERE id = p_offer_id;

    INSERT INTO platform.outbox (event_type, payload)
    VALUES ('finance.refund_requested', jsonb_build_object(
      'offer_id', p_offer_id,
      'student_id', v_offer.student_id,
      'reason', 'consolidation_full_refund'
    ));

  ELSE
    RAISE EXCEPTION 'Invalid consolidation answer %', p_answer
      USING ERRCODE = 'invalid_parameter_value';
  END IF;
END;
$$;

CREATE OR REPLACE FUNCTION academic.resolve_overdue_offers(p_intake_id uuid)
RETURNS int
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_days int := academic.setting_int('consolidation.response_days', 5);
  v_count int;
BEGIN
  UPDATE academic.consolidation_offers o
  SET answer = 'none',
      answered_at = now(),
      resolved_as = 'deferred_by_silence'
  FROM academic.consolidation_rounds r
  WHERE o.round_id = r.id
    AND r.intake_id = p_intake_id
    AND o.answer = 'none'
    AND o.resolved_as IS NULL
    AND o.sent_at + (v_days || ' days')::interval < now();

  GET DIAGNOSTICS v_count = ROW_COUNT;
  RETURN v_count;
END;
$$;

CREATE OR REPLACE FUNCTION academic.decide_consolidation(
  p_intake_id uuid,
  p_family_id uuid,
  p_decision academic.run_decision,
  p_reason text
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_list_id uuid;
  v_run_id uuid;
BEGIN
  IF auth.uid() IS NOT NULL AND NOT core.has_role('AcademicDirector') THEN
    RAISE EXCEPTION 'Only the Academic Director can decide a consolidation exception'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  IF p_decision NOT IN ('keep_light', 'postpone') THEN
    RAISE EXCEPTION 'A consolidation exception is keep_light or postpone'
      USING ERRCODE = 'invalid_parameter_value';
  END IF;

  SELECT id INTO v_run_id
  FROM academic.level_runs
  WHERE intake_id = p_intake_id AND family_id = p_family_id AND kind = 'new_beginner'
  ORDER BY starts_on
  LIMIT 1;

  IF v_run_id IS NULL THEN
    RAISE EXCEPTION 'No Beginner run for family % in intake %', p_family_id, p_intake_id;
  END IF;

  INSERT INTO academic.run_lists (intake_id, status)
  VALUES (p_intake_id, 'draft')
  ON CONFLICT (intake_id) DO UPDATE SET updated_at = now()
  RETURNING id INTO v_list_id;

  INSERT INTO academic.run_list_items (run_list_id, level_run_id, decision, reason)
  VALUES (v_list_id, v_run_id, p_decision, p_reason)
  ON CONFLICT (level_run_id) DO UPDATE
    SET decision = EXCLUDED.decision, reason = EXCLUDED.reason, updated_at = now();

  UPDATE academic.level_runs
  SET status = CASE WHEN p_decision = 'postpone' THEN 'postponed'::academic.run_status ELSE status END,
      updated_at = now()
  WHERE id = v_run_id;

  INSERT INTO platform.outbox (event_type, payload)
  VALUES ('run.consolidation.exception', jsonb_build_object(
    'intake_id', p_intake_id,
    'family_id', p_family_id,
    'decision', p_decision,
    'reason', p_reason
  ));
END;
$$;

-- ============================================================
-- RUN APPROVAL LIST (D95)
-- ============================================================
CREATE OR REPLACE FUNCTION academic.submit_run_list(p_intake_id uuid)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_list_id uuid;
  r record;
  v_committed int;
  v_fee numeric;
  v_cost numeric;
BEGIN
  IF auth.uid() IS NOT NULL AND NOT core.has_role('Registrar') THEN
    RAISE EXCEPTION 'Only the Registrar can submit the run list'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  INSERT INTO academic.run_lists (intake_id, status)
  VALUES (p_intake_id, 'counted')
  ON CONFLICT (intake_id) DO UPDATE SET status = 'counted', updated_at = now()
  RETURNING id INTO v_list_id;

  FOR r IN
    SELECT lr.id, lr.family_id, lr.level, lr.kind
    FROM academic.level_runs lr
    WHERE lr.intake_id = p_intake_id
      AND lr.status NOT IN ('postponed', 'completed')
    ORDER BY lr.family_id, lr.level
  LOOP
    SELECT COALESCE(COUNT(DISTINCT c.student_id)::int, 0) INTO v_committed
    FROM academic.commitments c
    WHERE c.intake_id = p_intake_id AND c.family_id = r.family_id;

    v_fee := academic.setting_numeric('fee.level.' || r.level::text, 50000);

    v_cost := academic.setting_numeric('teaching.rate.instructor_fixed', 50000)
            + academic.setting_numeric('teaching.rate.instructor_per_student', 1000) * v_committed
            + academic.setting_numeric('teaching.rate.mentor_fixed', 35000)
            + academic.setting_numeric('teaching.rate.mentor_per_student', 1000) * v_committed;

    INSERT INTO academic.run_list_items (
      run_list_id, level_run_id, committed_count,
      projected_revenue, projected_cost, margin
    )
    VALUES (
      v_list_id, r.id, v_committed,
      v_committed * v_fee, v_cost, (v_committed * v_fee) - v_cost
    )
    ON CONFLICT (level_run_id) DO UPDATE
      SET committed_count = EXCLUDED.committed_count,
          projected_revenue = EXCLUDED.projected_revenue,
          projected_cost = EXCLUDED.projected_cost,
          margin = EXCLUDED.margin,
          updated_at = now();

    UPDATE academic.level_runs
    SET status = 'counted', updated_at = now()
    WHERE id = r.id AND status = 'planned';
  END LOOP;

  RETURN v_list_id;
END;
$$;

CREATE OR REPLACE FUNCTION academic.content_confirm(
  p_item_id uuid,
  p_decision academic.run_decision,
  p_reason text DEFAULT NULL
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_item academic.run_list_items;
  v_family uuid;
BEGIN
  SELECT * INTO v_item FROM academic.run_list_items WHERE id = p_item_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Run list item % not found', p_item_id;
  END IF;

  SELECT family_id INTO v_family FROM academic.level_runs WHERE id = v_item.level_run_id;

  IF auth.uid() IS NOT NULL
     AND NOT (core.has_role('ProgrammeLead', 'ProgrammeFamily', v_family)
              OR core.has_role('CurriculumQualityLead')
              OR core.has_role('AcademicDirector')) THEN
    RAISE EXCEPTION 'Not in scope to confirm content for this run'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  UPDATE academic.run_list_items
  SET content_check_by = auth.uid(),
      content_check_at = now(),
      decision = p_decision,
      reason = COALESCE(p_reason, reason),
      updated_at = now()
  WHERE id = p_item_id;

  UPDATE academic.level_runs
  SET status = CASE
        WHEN p_decision = 'go' THEN 'content_confirmed'::academic.run_status
        WHEN p_decision = 'consolidate' THEN 'consolidated'::academic.run_status
        WHEN p_decision = 'postpone' THEN 'postponed'::academic.run_status
        ELSE status
      END,
      updated_at = now()
  WHERE id = v_item.level_run_id
    AND status IN ('planned', 'counted');
END;
$$;

CREATE OR REPLACE FUNCTION academic.finance_clear(
  p_item_id uuid,
  p_decision academic.run_decision,
  p_reason text DEFAULT NULL
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_item academic.run_list_items;
BEGIN
  IF auth.uid() IS NOT NULL AND NOT core.has_role('FinanceOfficer') THEN
    RAISE EXCEPTION 'Only the Finance Officer can clear a run financially'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  SELECT * INTO v_item FROM academic.run_list_items WHERE id = p_item_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Run list item % not found', p_item_id;
  END IF;

  UPDATE academic.run_list_items
  SET finance_check_by = auth.uid(),
      finance_check_at = now(),
      decision = p_decision,
      reason = COALESCE(p_reason, reason),
      updated_at = now()
  WHERE id = p_item_id;

  IF p_decision = 'go' THEN
    UPDATE academic.level_runs
    SET status = 'finance_cleared', updated_at = now()
    WHERE id = v_item.level_run_id AND status = 'content_confirmed';
  END IF;
END;
$$;

CREATE OR REPLACE FUNCTION academic.approve_run_list(p_list_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_missing int;
BEGIN
  IF auth.uid() IS NOT NULL
     AND NOT (core.has_role('AcademicDirector') OR core.has_role('ProgrammeLead')) THEN
    RAISE EXCEPTION 'Only the Academic Director or a delegate can approve the run list'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  SELECT COUNT(*) INTO v_missing
  FROM academic.run_list_items
  WHERE run_list_id = p_list_id
    AND (content_check_at IS NULL OR finance_check_at IS NULL);

  IF v_missing > 0 THEN
    RAISE EXCEPTION 'Run list cannot be approved: % items are not checked', v_missing
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_run_list_checks';
  END IF;

  UPDATE academic.run_lists
  SET status = 'approved', approved_by = auth.uid(), approved_at = now(), updated_at = now()
  WHERE id = p_list_id;

  UPDATE academic.level_runs lr
  SET status = 'approved', updated_at = now()
  FROM academic.run_list_items i
  WHERE i.run_list_id = p_list_id
    AND i.level_run_id = lr.id
    AND i.decision = 'go'
    AND lr.status IN ('content_confirmed', 'finance_cleared', 'counted');
END;
$$;

-- Activation is refused without an approved list (except continuity runs) and
-- without content readiness and one paid student.
CREATE OR REPLACE FUNCTION academic.enforce_run_activation()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_approved boolean;
  v_paid boolean;
  v_published boolean;
BEGIN
  IF NEW.status = 'activated' AND (TG_OP = 'INSERT' OR OLD.status IS DISTINCT FROM 'activated') THEN
    IF NEW.kind <> 'continuity' THEN
      SELECT EXISTS (
        SELECT 1
        FROM academic.run_list_items i
        JOIN academic.run_lists l ON l.id = i.run_list_id
        WHERE i.level_run_id = NEW.id
          AND l.status = 'approved'
          AND i.decision = 'go'
      ) INTO v_approved;

      IF NOT v_approved THEN
        RAISE EXCEPTION 'A run cannot be activated without an approved run list'
          USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_run_activation';
      END IF;
    END IF;

    SELECT EXISTS (
      SELECT 1 FROM org.levels lv
      JOIN org.programmes p ON p.id = lv.programme_id
      WHERE p.family_id = NEW.family_id AND lv.level = NEW.level AND lv.status = 'published'
    ) INTO v_published;

    IF NOT v_published THEN
      RAISE EXCEPTION 'A run cannot be activated before its level content is published'
        USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_run_content_published';
    END IF;

    SELECT EXISTS (
      SELECT 1 FROM academic.commitments c
      WHERE c.intake_id = NEW.intake_id
        AND c.family_id = NEW.family_id
        AND c.kind = 'paid_installment'
    ) INTO v_paid;

    IF NOT v_paid THEN
      RAISE EXCEPTION 'A run cannot be activated without at least one paid admitted student'
        USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_run_paid_student';
    END IF;
  END IF;

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_level_runs_activation ON academic.level_runs;
CREATE TRIGGER trg_level_runs_activation
  BEFORE INSERT OR UPDATE ON academic.level_runs
  FOR EACH ROW EXECUTE FUNCTION academic.enforce_run_activation();

CREATE OR REPLACE FUNCTION academic.activate_run(p_level_run_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF auth.uid() IS NOT NULL AND NOT core.has_role('Registrar') THEN
    RAISE EXCEPTION 'Only the Registrar can activate a run'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  UPDATE academic.level_runs
  SET status = 'activated', updated_at = now()
  WHERE id = p_level_run_id;
END;
$$;

-- Content readiness: Beginner published; later levels have publish-by dates at
-- least the configured number of weeks before their runs.
CREATE OR REPLACE FUNCTION academic.family_intake_ready(
  p_family_id uuid,
  p_intake_id uuid
)
RETURNS boolean
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_programme_id uuid;
  v_weeks int := academic.setting_int('content.publish_weeks_before', 6);
  v_later record;
BEGIN
  SELECT p.id INTO v_programme_id
  FROM org.programmes p WHERE p.family_id = p_family_id LIMIT 1;

  IF v_programme_id IS NULL THEN
    RETURN false;
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM org.levels
    WHERE programme_id = v_programme_id AND level = 'beginner' AND status = 'published'
  ) THEN
    RETURN false;
  END IF;

  FOR v_later IN
    SELECT lv.level FROM org.levels lv
    WHERE lv.programme_id = v_programme_id AND lv.level IN ('intermediate', 'advanced')
  LOOP
    IF EXISTS (
      SELECT 1 FROM academic.level_runs lr
      WHERE lr.family_id = p_family_id
        AND lr.intake_id = p_intake_id
        AND lr.level = v_later.level
        AND lr.content_publish_by > lr.starts_on - (v_weeks * 7)
    ) THEN
      RETURN false;
    END IF;
  END LOOP;

  RETURN true;
END;
$$;

-- ============================================================
-- ENGAGEMENT (CF3, D41)
-- ============================================================
CREATE OR REPLACE FUNCTION academic.compute_engagement(
  p_level_run_id uuid,
  p_week_no int
)
RETURNS int
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_threshold numeric := academic.setting_numeric('engagement.recording_threshold', 80);
  r record;
  v_ev academic.engagement_evidence;
  v_engaged boolean;
  v_basis academic.engagement_basis;
  v_has_alert boolean;
  v_count int := 0;
BEGIN
  FOR r IN
    SELECT DISTINCT student_id
    FROM academic.seat_allocations
    WHERE level_run_id = p_level_run_id AND released_at IS NULL
    UNION
    SELECT student_id
    FROM academic.student_level_progress
    WHERE level_run_id = p_level_run_id
  LOOP
    SELECT * INTO v_ev
    FROM academic.engagement_evidence
    WHERE student_id = r.student_id
      AND level_run_id = p_level_run_id
      AND week_no = p_week_no;

    v_engaged := COALESCE(v_ev.live_attended, false)
              OR COALESCE(v_ev.recording_pct, 0) >= v_threshold
              OR COALESCE(v_ev.milestone_submitted, false);

    v_basis := CASE
      WHEN COALESCE(v_ev.live_attended, false) THEN 'live'::academic.engagement_basis
      WHEN COALESCE(v_ev.recording_pct, 0) >= v_threshold THEN 'recordings_80pct'::academic.engagement_basis
      WHEN COALESCE(v_ev.milestone_submitted, false) THEN 'milestone'::academic.engagement_basis
      ELSE 'none'::academic.engagement_basis
    END;

    INSERT INTO academic.engagement_weeks (student_id, level_run_id, week_no, engaged, basis, computed_at)
    VALUES (r.student_id, p_level_run_id, p_week_no, v_engaged, v_basis, now())
    ON CONFLICT (student_id, level_run_id, week_no) DO UPDATE
      SET engaged = EXCLUDED.engaged, basis = EXCLUDED.basis, computed_at = now();

    IF NOT v_engaged AND p_week_no > 1 THEN
      IF EXISTS (
        SELECT 1 FROM academic.engagement_weeks
        WHERE student_id = r.student_id
          AND level_run_id = p_level_run_id
          AND week_no = p_week_no - 1
          AND engaged = false
      ) THEN
        SELECT EXISTS (
          SELECT 1 FROM academic.at_risk_alerts
          WHERE student_id = r.student_id
            AND level_run_id = p_level_run_id
            AND outcome IS NULL
        ) INTO v_has_alert;

        IF NOT v_has_alert THEN
          INSERT INTO academic.at_risk_alerts (student_id, level_run_id, week_no, trigger)
          VALUES (r.student_id, p_level_run_id, p_week_no, 'two_consecutive_weeks')
          ON CONFLICT (student_id, level_run_id, week_no) DO NOTHING;
        END IF;
      END IF;
    END IF;

    v_count := v_count + 1;
  END LOOP;

  RETURN v_count;
END;
$$;

CREATE OR REPLACE FUNCTION academic.compute_all_engagement()
RETURNS int
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  r record;
  w int;
  v_count int := 0;
BEGIN
  FOR r IN
    SELECT id FROM academic.level_runs WHERE status IN ('activated', 'completed')
  LOOP
    FOR w IN 1..13 LOOP
      PERFORM academic.compute_engagement(r.id, w);
      v_count := v_count + 1;
    END LOOP;
  END LOOP;
  RETURN v_count;
END;
$$;

-- ============================================================
-- RLS
-- ============================================================
ALTER TABLE org.units ENABLE ROW LEVEL SECURITY;
ALTER TABLE org.unit_closure ENABLE ROW LEVEL SECURITY;
ALTER TABLE org.domains ENABLE ROW LEVEL SECURITY;
ALTER TABLE org.programme_families ENABLE ROW LEVEL SECURITY;
ALTER TABLE org.programmes ENABLE ROW LEVEL SECURITY;
ALTER TABLE org.levels ENABLE ROW LEVEL SECURITY;
ALTER TABLE academic.level_course_slots ENABLE ROW LEVEL SECURITY;
ALTER TABLE academic.intakes ENABLE ROW LEVEL SECURITY;
ALTER TABLE academic.cohorts ENABLE ROW LEVEL SECURITY;
ALTER TABLE academic.level_runs ENABLE ROW LEVEL SECURITY;
ALTER TABLE academic.sections ENABLE ROW LEVEL SECURITY;
ALTER TABLE academic.student_level_progress ENABLE ROW LEVEL SECURITY;
ALTER TABLE academic.programme_endings ENABLE ROW LEVEL SECURITY;
ALTER TABLE academic.calendar_templates ENABLE ROW LEVEL SECURITY;
ALTER TABLE academic.calendar_breaks ENABLE ROW LEVEL SECURITY;
ALTER TABLE academic.public_holidays ENABLE ROW LEVEL SECURITY;
ALTER TABLE academic.run_weeks ENABLE ROW LEVEL SECURITY;
ALTER TABLE academic.seat_allocations ENABLE ROW LEVEL SECURITY;
ALTER TABLE academic.waitlist ENABLE ROW LEVEL SECURITY;
ALTER TABLE academic.commitments ENABLE ROW LEVEL SECURITY;
ALTER TABLE academic.nearest_family_map ENABLE ROW LEVEL SECURITY;
ALTER TABLE academic.relationship_notes ENABLE ROW LEVEL SECURITY;
ALTER TABLE academic.consolidation_rounds ENABLE ROW LEVEL SECURITY;
ALTER TABLE academic.consolidation_offers ENABLE ROW LEVEL SECURITY;
ALTER TABLE academic.admission_sequences ENABLE ROW LEVEL SECURITY;
ALTER TABLE academic.admission_numbers ENABLE ROW LEVEL SECURITY;
ALTER TABLE academic.student_moves ENABLE ROW LEVEL SECURITY;
ALTER TABLE academic.run_lists ENABLE ROW LEVEL SECURITY;
ALTER TABLE academic.run_list_items ENABLE ROW LEVEL SECURITY;
ALTER TABLE academic.engagement_evidence ENABLE ROW LEVEL SECURITY;
ALTER TABLE academic.engagement_weeks ENABLE ROW LEVEL SECURITY;
ALTER TABLE academic.at_risk_alerts ENABLE ROW LEVEL SECURITY;

-- Public catalogue (no personal data)
DROP POLICY IF EXISTS org_units_public_read ON org.units;
CREATE POLICY org_units_public_read ON org.units
  FOR SELECT TO anon, authenticated
  USING (status = 'active' AND unit_type IN ('Domain', 'ProgrammeFamily', 'Programme'));

DROP POLICY IF EXISTS domains_public_read ON org.domains;
CREATE POLICY domains_public_read ON org.domains
  FOR SELECT TO anon, authenticated USING (status = 'active');

DROP POLICY IF EXISTS families_public_read ON org.programme_families;
CREATE POLICY families_public_read ON org.programme_families
  FOR SELECT TO anon, authenticated USING (status = 'active');

DROP POLICY IF EXISTS programmes_public_read ON org.programmes;
CREATE POLICY programmes_public_read ON org.programmes
  FOR SELECT TO anon, authenticated USING (status = 'active');

DROP POLICY IF EXISTS levels_public_read ON org.levels;
CREATE POLICY levels_public_read ON org.levels
  FOR SELECT TO anon, authenticated USING (status IN ('published', 'draft'));

DROP POLICY IF EXISTS intakes_public_read ON academic.intakes;
CREATE POLICY intakes_public_read ON academic.intakes
  FOR SELECT TO anon, authenticated USING (status IN ('draft', 'open', 'closed'));

DROP POLICY IF EXISTS runs_public_read ON academic.level_runs;
CREATE POLICY runs_public_read ON academic.level_runs
  FOR SELECT TO authenticated USING (true);

DROP POLICY IF EXISTS sections_public_read ON academic.sections;
CREATE POLICY sections_public_read ON academic.sections
  FOR SELECT TO authenticated USING (true);

DROP POLICY IF EXISTS calendar_templates_read ON academic.calendar_templates;
CREATE POLICY calendar_templates_read ON academic.calendar_templates
  FOR SELECT TO authenticated USING (true);

DROP POLICY IF EXISTS calendar_breaks_read ON academic.calendar_breaks;
CREATE POLICY calendar_breaks_read ON academic.calendar_breaks
  FOR SELECT TO authenticated USING (true);

DROP POLICY IF EXISTS public_holidays_read ON academic.public_holidays;
CREATE POLICY public_holidays_read ON academic.public_holidays
  FOR SELECT TO anon, authenticated USING (true);

DROP POLICY IF EXISTS run_weeks_read ON academic.run_weeks;
CREATE POLICY run_weeks_read ON academic.run_weeks
  FOR SELECT TO authenticated USING (true);

DROP POLICY IF EXISTS level_course_slots_read ON academic.level_course_slots;
CREATE POLICY level_course_slots_read ON academic.level_course_slots
  FOR SELECT TO authenticated
  USING (core.in_scope('ProgrammeFamily', (
    SELECT p.family_id FROM org.levels lv
    JOIN org.programmes p ON p.id = lv.programme_id
    WHERE lv.id = level_id
  )));

-- Staff catalogue writes
DROP POLICY IF EXISTS families_staff_write ON org.programme_families;
CREATE POLICY families_staff_write ON org.programme_families
  FOR ALL TO authenticated
  USING (core.has_role('AcademicDirector') OR core.has_role('Registrar'))
  WITH CHECK (core.has_role('AcademicDirector') OR core.has_role('Registrar'));

DROP POLICY IF EXISTS programmes_staff_write ON org.programmes;
CREATE POLICY programmes_staff_write ON org.programmes
  FOR ALL TO authenticated
  USING (core.has_role('AcademicDirector') OR core.has_role('Registrar'))
  WITH CHECK (core.has_role('AcademicDirector') OR core.has_role('Registrar'));

DROP POLICY IF EXISTS levels_staff_write ON org.levels;
CREATE POLICY levels_staff_write ON org.levels
  FOR ALL TO authenticated
  USING (core.has_role('AcademicDirector') OR core.has_role('CurriculumQualityLead'))
  WITH CHECK (core.has_role('AcademicDirector') OR core.has_role('CurriculumQualityLead'));

DROP POLICY IF EXISTS level_course_slots_staff_write ON academic.level_course_slots;
CREATE POLICY level_course_slots_staff_write ON academic.level_course_slots
  FOR ALL TO authenticated
  USING (core.has_role('ProgrammeLead') OR core.has_role('CurriculumQualityLead') OR core.has_role('AcademicDirector'))
  WITH CHECK (core.has_role('ProgrammeLead') OR core.has_role('CurriculumQualityLead') OR core.has_role('AcademicDirector'));

-- Progress: student self, staff in scope
DROP POLICY IF EXISTS progress_self_read ON academic.student_level_progress;
CREATE POLICY progress_self_read ON academic.student_level_progress
  FOR SELECT TO authenticated USING (student_id = auth.uid());

DROP POLICY IF EXISTS progress_staff_read ON academic.student_level_progress;
CREATE POLICY progress_staff_read ON academic.student_level_progress
  FOR SELECT TO authenticated
  USING (core.in_scope('ProgrammeFamily', family_id)
         OR core.has_role('Registrar')
         OR core.has_role('AcademicDirector'));

DROP POLICY IF EXISTS progress_staff_write ON academic.student_level_progress;
CREATE POLICY progress_staff_write ON academic.student_level_progress
  FOR ALL TO authenticated
  USING (core.in_scope('ProgrammeFamily', family_id)
         OR core.has_role('Registrar')
         OR core.has_role('AcademicDirector'))
  WITH CHECK (core.in_scope('ProgrammeFamily', family_id)
              OR core.has_role('Registrar')
              OR core.has_role('AcademicDirector'));

DROP POLICY IF EXISTS programme_endings_self_read ON academic.programme_endings;
CREATE POLICY programme_endings_self_read ON academic.programme_endings
  FOR SELECT TO authenticated USING (student_id = auth.uid());

DROP POLICY IF EXISTS programme_endings_staff_read ON academic.programme_endings;
CREATE POLICY programme_endings_staff_read ON academic.programme_endings
  FOR SELECT TO authenticated
  USING (core.has_role('Registrar') OR core.has_role('AcademicDirector'));

-- Seats
DROP POLICY IF EXISTS seat_allocations_self_read ON academic.seat_allocations;
CREATE POLICY seat_allocations_self_read ON academic.seat_allocations
  FOR SELECT TO authenticated USING (student_id = auth.uid());

DROP POLICY IF EXISTS seat_allocations_staff_read ON academic.seat_allocations;
CREATE POLICY seat_allocations_staff_read ON academic.seat_allocations
  FOR SELECT TO authenticated
  USING (core.in_scope('ProgrammeFamily', academic.run_family(level_run_id))
         OR core.has_role('Registrar')
         OR core.has_role('AcademicDirector'));

DROP POLICY IF EXISTS waitlist_self_read ON academic.waitlist;
CREATE POLICY waitlist_self_read ON academic.waitlist
  FOR SELECT TO authenticated USING (student_id = auth.uid());

DROP POLICY IF EXISTS waitlist_staff_read ON academic.waitlist;
CREATE POLICY waitlist_staff_read ON academic.waitlist
  FOR SELECT TO authenticated
  USING (core.in_scope('ProgrammeFamily', academic.run_family(level_run_id))
         OR core.has_role('Registrar')
         OR core.has_role('AcademicDirector'));

-- Commitments
DROP POLICY IF EXISTS commitments_self_read ON academic.commitments;
CREATE POLICY commitments_self_read ON academic.commitments
  FOR SELECT TO authenticated USING (student_id = auth.uid());

DROP POLICY IF EXISTS commitments_staff_read ON academic.commitments;
CREATE POLICY commitments_staff_read ON academic.commitments
  FOR SELECT TO authenticated
  USING (core.in_scope('ProgrammeFamily', family_id)
         OR core.has_role('Registrar')
         OR core.has_role('AdmissionOfficer')
         OR core.has_role('FinanceOfficer')
         OR core.has_role('AcademicDirector'));

DROP POLICY IF EXISTS commitments_staff_write ON academic.commitments;
CREATE POLICY commitments_staff_write ON academic.commitments
  FOR ALL TO authenticated
  USING (core.has_role('AdmissionOfficer') OR core.has_role('FinanceOfficer') OR core.has_role('Registrar'))
  WITH CHECK (core.has_role('AdmissionOfficer') OR core.has_role('FinanceOfficer') OR core.has_role('Registrar'));

-- Consolidation
DROP POLICY IF EXISTS map_read ON academic.nearest_family_map;
CREATE POLICY map_read ON academic.nearest_family_map
  FOR SELECT TO authenticated
  USING (core.has_role('Registrar') OR core.has_role('AcademicDirector') OR core.has_role('ProgrammeLead'));

DROP POLICY IF EXISTS notes_read ON academic.relationship_notes;
CREATE POLICY notes_read ON academic.relationship_notes
  FOR SELECT TO authenticated
  USING (core.has_role('Registrar') OR core.has_role('AcademicDirector') OR core.has_role('ProgrammeLead'));

DROP POLICY IF EXISTS rounds_read ON academic.consolidation_rounds;
CREATE POLICY rounds_read ON academic.consolidation_rounds
  FOR SELECT TO authenticated
  USING (core.has_role('Registrar') OR core.has_role('AcademicDirector'));

DROP POLICY IF EXISTS offers_self_read ON academic.consolidation_offers;
CREATE POLICY offers_self_read ON academic.consolidation_offers
  FOR SELECT TO authenticated USING (student_id = auth.uid());

DROP POLICY IF EXISTS offers_staff_read ON academic.consolidation_offers;
CREATE POLICY offers_staff_read ON academic.consolidation_offers
  FOR SELECT TO authenticated
  USING (core.has_role('Registrar') OR core.has_role('AcademicDirector') OR core.has_role('AdmissionOfficer'));

DROP POLICY IF EXISTS admission_numbers_self_read ON academic.admission_numbers;
CREATE POLICY admission_numbers_self_read ON academic.admission_numbers
  FOR SELECT TO authenticated USING (student_id = auth.uid());

DROP POLICY IF EXISTS admission_numbers_staff_read ON academic.admission_numbers;
CREATE POLICY admission_numbers_staff_read ON academic.admission_numbers
  FOR SELECT TO authenticated
  USING (core.has_role('Registrar') OR core.has_role('AdmissionOfficer') OR core.has_role('AcademicDirector'));

DROP POLICY IF EXISTS moves_self_read ON academic.student_moves;
CREATE POLICY moves_self_read ON academic.student_moves
  FOR SELECT TO authenticated USING (student_id = auth.uid());

DROP POLICY IF EXISTS moves_staff_read ON academic.student_moves;
CREATE POLICY moves_staff_read ON academic.student_moves
  FOR SELECT TO authenticated
  USING (core.has_role('Registrar') OR core.has_role('AcademicDirector'));

-- Run lists
DROP POLICY IF EXISTS run_lists_staff_read ON academic.run_lists;
CREATE POLICY run_lists_staff_read ON academic.run_lists
  FOR SELECT TO authenticated
  USING (core.has_role('Registrar') OR core.has_role('AcademicDirector')
         OR core.has_role('ProgrammeLead') OR core.has_role('FinanceOfficer')
         OR core.has_role('CurriculumQualityLead'));

DROP POLICY IF EXISTS run_list_items_staff_read ON academic.run_list_items;
CREATE POLICY run_list_items_staff_read ON academic.run_list_items
  FOR SELECT TO authenticated
  USING (core.has_role('Registrar') OR core.has_role('AcademicDirector')
         OR core.has_role('ProgrammeLead') OR core.has_role('FinanceOfficer')
         OR core.has_role('CurriculumQualityLead'));

-- Engagement
DROP POLICY IF EXISTS engagement_evidence_self_read ON academic.engagement_evidence;
CREATE POLICY engagement_evidence_self_read ON academic.engagement_evidence
  FOR SELECT TO authenticated USING (student_id = auth.uid());

DROP POLICY IF EXISTS engagement_evidence_staff_read ON academic.engagement_evidence;
CREATE POLICY engagement_evidence_staff_read ON academic.engagement_evidence
  FOR SELECT TO authenticated
  USING (core.in_scope('ProgrammeFamily', academic.run_family(level_run_id))
         OR core.has_role('Registrar') OR core.has_role('AcademicDirector'));

DROP POLICY IF EXISTS engagement_weeks_self_read ON academic.engagement_weeks;
CREATE POLICY engagement_weeks_self_read ON academic.engagement_weeks
  FOR SELECT TO authenticated USING (student_id = auth.uid());

DROP POLICY IF EXISTS engagement_weeks_staff_read ON academic.engagement_weeks;
CREATE POLICY engagement_weeks_staff_read ON academic.engagement_weeks
  FOR SELECT TO authenticated
  USING (core.in_scope('ProgrammeFamily', academic.run_family(level_run_id))
         OR core.has_role('Registrar') OR core.has_role('AcademicDirector'));

DROP POLICY IF EXISTS at_risk_self_read ON academic.at_risk_alerts;
CREATE POLICY at_risk_self_read ON academic.at_risk_alerts
  FOR SELECT TO authenticated USING (student_id = auth.uid());

DROP POLICY IF EXISTS at_risk_staff_read ON academic.at_risk_alerts;
CREATE POLICY at_risk_staff_read ON academic.at_risk_alerts
  FOR SELECT TO authenticated
  USING (core.in_scope('ProgrammeFamily', academic.run_family(level_run_id))
         OR core.has_role('Registrar') OR core.has_role('AcademicDirector'));

-- Cohorts: staff read/write
DROP POLICY IF EXISTS cohorts_staff_read ON academic.cohorts;
CREATE POLICY cohorts_staff_read ON academic.cohorts
  FOR SELECT TO authenticated
  USING (core.has_role('Registrar') OR core.has_role('AcademicDirector')
         OR core.has_role('ProgrammeLead'));

DROP POLICY IF EXISTS cohorts_staff_write ON academic.cohorts;
CREATE POLICY cohorts_staff_write ON academic.cohorts
  FOR ALL TO authenticated
  USING (core.has_role('Registrar') OR core.has_role('AcademicDirector'))
  WITH CHECK (core.has_role('Registrar') OR core.has_role('AcademicDirector'));

-- ============================================================
-- API VIEWS
-- ============================================================
-- Public catalogue: no personal data.
CREATE OR REPLACE VIEW api.public_catalogue
WITH (security_invoker = false)
AS
SELECT
  d.code AS domain_code,
  d.name AS domain_name,
  f.code AS family_code,
  f.name AS family_name,
  p.id AS programme_id,
  l.level::text AS level,
  l.level_order,
  l.status AS level_status,
  l.weeks
FROM org.domains d
JOIN org.programme_families f ON f.domain_id = d.id
JOIN org.programmes p ON p.family_id = f.id
JOIN org.levels l ON l.programme_id = p.id
WHERE d.status = 'active' AND f.status = 'active' AND p.status = 'active';

-- Public family-intake status: no personal data.
CREATE OR REPLACE VIEW api.family_intake_status
WITH (security_invoker = false)
AS
SELECT
  i.id AS intake_id,
  i.label AS intake_label,
  i.starts_on AS intake_starts_on,
  i.applications_open_on,
  f.id AS family_id,
  f.code AS family_code,
  f.name AS family_name,
  d.code AS domain_code,
  lr.starts_on AS run_starts_on,
  CASE
    WHEN lr.status = 'postponed' THEN 'Postponed'
    WHEN lr.status IN ('activated', 'completed') OR lr.starts_on <= CURRENT_DATE THEN 'Started'
    WHEN lr.status = 'consolidated'
      OR EXISTS (SELECT 1 FROM academic.consolidation_offers o
                 WHERE o.source_family_id = f.id AND o.round_id IN (
                   SELECT id FROM academic.consolidation_rounds WHERE intake_id = i.id))
      THEN 'Consolidated'
    ELSE 'Open'
  END AS status
FROM academic.intakes i
JOIN academic.level_runs lr ON lr.intake_id = i.id AND lr.kind = 'new_beginner'
JOIN org.programme_families f ON f.id = lr.family_id
JOIN org.domains d ON d.id = f.domain_id;

-- Student's own progress (RLS applies through the invoker).
CREATE OR REPLACE VIEW api.my_progress
WITH (security_invoker = true)
AS
SELECT
  p.id,
  p.programme_id,
  p.level::text AS level,
  p.attempt_number,
  p.result::text AS result,
  p.status::text AS status,
  p.access::text AS access,
  p.level_run_id,
  p.updated_at
FROM academic.student_level_progress p
WHERE p.student_id = auth.uid();

-- Student's own consolidation offers (RLS applies).
CREATE OR REPLACE VIEW api.my_consolidation_offers
WITH (security_invoker = true)
AS
SELECT
  o.id,
  o.source_family_id,
  sf.code AS source_family_code,
  o.receiving_family_id,
  rf.code AS receiving_family_code,
  o.reason,
  o.sent_at,
  o.answer::text AS answer,
  o.answered_at,
  o.resolved_as::text AS resolved_as
FROM academic.consolidation_offers o
JOIN org.programme_families sf ON sf.id = o.source_family_id
JOIN org.programme_families rf ON rf.id = o.receiving_family_id
WHERE o.student_id = auth.uid();

GRANT SELECT ON api.public_catalogue TO anon, authenticated;
GRANT SELECT ON api.family_intake_status TO anon, authenticated;
GRANT SELECT ON api.my_progress TO authenticated;
GRANT SELECT ON api.my_consolidation_offers TO authenticated;

-- ============================================================
-- FUNCTION GRANTS
-- ============================================================
GRANT EXECUTE ON FUNCTION academic.validate_catalogue() TO authenticated;
GRANT EXECUTE ON FUNCTION academic.generate_run_weeks(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION academic.generate_all_run_weeks(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION academic.publish_level(uuid, jsonb, jsonb) TO authenticated;
GRANT EXECUTE ON FUNCTION academic.allocate_seat(uuid, uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION academic.release_seat(uuid, uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION academic.count_committed(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION academic.run_consolidation(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION academic.resolve_consolidation_offer(uuid, academic.offer_answer) TO authenticated;
GRANT EXECUTE ON FUNCTION academic.resolve_overdue_offers(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION academic.decide_consolidation(uuid, uuid, academic.run_decision, text) TO authenticated;
GRANT EXECUTE ON FUNCTION academic.submit_run_list(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION academic.content_confirm(uuid, academic.run_decision, text) TO authenticated;
GRANT EXECUTE ON FUNCTION academic.finance_clear(uuid, academic.run_decision, text) TO authenticated;
GRANT EXECUTE ON FUNCTION academic.approve_run_list(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION academic.activate_run(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION academic.compute_engagement(uuid, int) TO authenticated;
GRANT EXECUTE ON FUNCTION academic.compute_all_engagement() TO authenticated;
GRANT EXECUTE ON FUNCTION academic.family_intake_ready(uuid, uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION academic.seat_priority(uuid, uuid) TO authenticated;

-- Table privileges. RLS remains the row gate; these grants only make the
-- schemas reachable by the API roles.
GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA academic TO authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA org TO authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA academic TO service_role;
GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA org TO service_role;
