-- Migration 0008: Assessment, results and integrity (SM-E)
-- InnovaSci Open Academy
-- Depends on 0001-0007. Creates the private assessment schema.

CREATE SCHEMA IF NOT EXISTS assessment;

-- ============================================================
-- ENUMS
-- ============================================================
DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE assessment.question_type AS ENUM ('mcq', 'short', 'long');
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;
DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE assessment.question_status AS ENUM ('draft', 'reviewed', 'live', 'retired');
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;
DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE assessment.assessment_kind AS ENUM ('monthly_1', 'monthly_2', 'final');
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;
DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE assessment.assessment_status AS ENUM ('draft', 'scheduled', 'open', 'closed');
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;
DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE assessment.slot_status AS ENUM ('scheduled', 'open', 'closed', 'full');
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;
DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE assessment.instance_status AS ENUM ('active', 'submitted', 'expired', 'ended');
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;
DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE assessment.attempt_kind AS ENUM ('first', 'makeup', 'resit');
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;
DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE assessment.proctor_event_type AS ENUM (
        'focus_loss', 'fullscreen_exit', 'copy_attempt', 'ip_change',
        'second_session', 'face_missing', 'disconnect'
      );
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;
DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE assessment.identity_method AS ENUM ('human_review', 'auto_match');
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;
DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE assessment.identity_outcome AS ENUM ('pending', 'matched', 'mismatch', 'alternative');
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;
DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE assessment.accommodation_kind AS ENUM ('extra_time', 'assistive_tool', 'alt_to_face_check');
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;
DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE assessment.milestone_kind AS ENUM ('brief_read', 'proposal', 'checkpoint', 'submission');
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;
DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE assessment.component_kind AS ENUM ('monthly_1', 'monthly_2', 'project', 'final', 'project_resubmission');
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;
DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE assessment.result_band AS ENUM ('distinction', 'merit', 'pass', 'fail');
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;
DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE assessment.level_result_status AS ENUM ('passed', 'failed', 'provisional');
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;
DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE assessment.mark_list_status AS ENUM ('marking', 'moderated', 'signed_off', 'compiled', 'published', 'final');
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;
DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE assessment.moderation_reason AS ENUM ('distinction', 'borderline', 'fail', 'random');
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;
DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE assessment.remark_status AS ENUM ('requested', 'assigned', 'decided', 'rejected');
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;
DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE assessment.supplementary_status AS ENUM ('requested', 'submitted', 'decided', 'rejected');
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;
DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE assessment.extenuating_status AS ENUM ('filed', 'accepted', 'refused');
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;
DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE assessment.conduct_kind AS ENUM (
        'plagiarism', 'ai_misuse', 'collusion', 'impersonation',
        'exam_violation', 'false_claim', 'referral_abuse', 'harassment'
      );
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;
DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE assessment.conduct_status AS ENUM ('open', 'pl_opinion', 'panel', 'decided', 'appealed');
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;
DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE assessment.incident_kind AS ENUM ('platform_failure');
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;

-- ============================================================
-- QUESTION BANK AND ASSESSMENTS
-- ============================================================
CREATE TABLE IF NOT EXISTS assessment.questions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  course_id uuid NOT NULL REFERENCES delivery.courses (id) ON DELETE CASCADE,
  type assessment.question_type NOT NULL,
  body_enc bytea NOT NULL,
  options_enc bytea,
  answer_enc bytea NOT NULL,
  difficulty_tag text,
  status assessment.question_status NOT NULL DEFAULT 'draft',
  author_id uuid NOT NULL REFERENCES auth.users (id),
  reviewed_by uuid REFERENCES auth.users (id),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_questions_course ON assessment.questions (course_id, status, difficulty_tag);

CREATE TABLE IF NOT EXISTS assessment.assessments (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  level_run_id uuid NOT NULL REFERENCES academic.level_runs (id) ON DELETE CASCADE,
  course_id uuid REFERENCES delivery.courses (id) ON DELETE SET NULL,
  kind assessment.assessment_kind NOT NULL,
  weight numeric NOT NULL DEFAULT 0 CHECK (weight >= 0 AND weight <= 100),
  proctor_profile jsonb NOT NULL DEFAULT '{}'::jsonb,
  window_slots jsonb NOT NULL DEFAULT '[]'::jsonb,
  duration_min int NOT NULL DEFAULT 90 CHECK (duration_min > 0),
  status assessment.assessment_status NOT NULL DEFAULT 'draft',
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (level_run_id, kind, course_id)
);

CREATE TABLE IF NOT EXISTS assessment.blueprints (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  assessment_id uuid NOT NULL REFERENCES assessment.assessments (id) ON DELETE CASCADE,
  rules jsonb NOT NULL DEFAULT '{}'::jsonb,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS assessment.assessment_slots (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  assessment_id uuid NOT NULL REFERENCES assessment.assessments (id) ON DELETE CASCADE,
  starts_at timestamptz NOT NULL,
  ends_at timestamptz NOT NULL,
  capacity int NOT NULL DEFAULT 30 CHECK (capacity > 0),
  status assessment.slot_status NOT NULL DEFAULT 'scheduled',
  created_at timestamptz NOT NULL DEFAULT now(),
  CHECK (ends_at > starts_at)
);

CREATE INDEX IF NOT EXISTS idx_assessment_slots_assessment ON assessment.assessment_slots (assessment_id, starts_at);

-- ============================================================
-- EXAM INSTANCES AND PROCTORING
-- ============================================================
CREATE TABLE IF NOT EXISTS assessment.exam_instances (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  assessment_id uuid NOT NULL REFERENCES assessment.assessments (id) ON DELETE CASCADE,
  student_id uuid NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  slot_id uuid NOT NULL REFERENCES assessment.assessment_slots (id) ON DELETE CASCADE,
  seed bigint NOT NULL,
  question_ids uuid[] NOT NULL DEFAULT '{}',
  question_order int[] NOT NULL DEFAULT '{}',
  option_orders jsonb NOT NULL DEFAULT '{}'::jsonb,
  started_at timestamptz NOT NULL DEFAULT now(),
  ends_at timestamptz NOT NULL,
  submitted_at timestamptz,
  status assessment.instance_status NOT NULL DEFAULT 'active',
  attempt_kind assessment.attempt_kind NOT NULL DEFAULT 'first',
  session_id text NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE UNIQUE INDEX IF NOT EXISTS uq_exam_instance_active
  ON assessment.exam_instances (student_id, assessment_id)
  WHERE status = 'active';
CREATE UNIQUE INDEX IF NOT EXISTS uq_exam_instance_session
  ON assessment.exam_instances (student_id, assessment_id, attempt_kind, session_id);

CREATE TABLE IF NOT EXISTS assessment.exam_answers (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  instance_id uuid NOT NULL REFERENCES assessment.exam_instances (id) ON DELETE CASCADE,
  question_id uuid NOT NULL REFERENCES assessment.questions (id) ON DELETE CASCADE,
  answer_enc bytea NOT NULL,
  saved_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (instance_id, question_id)
);

CREATE INDEX IF NOT EXISTS idx_exam_answers_instance ON assessment.exam_answers (instance_id);

CREATE TABLE IF NOT EXISTS assessment.proctor_events (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  instance_id uuid NOT NULL REFERENCES assessment.exam_instances (id) ON DELETE CASCADE,
  event_type assessment.proctor_event_type NOT NULL,
  at timestamptz NOT NULL DEFAULT now(),
  detail jsonb NOT NULL DEFAULT '{}'::jsonb,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_proctor_events_instance ON assessment.proctor_events (instance_id, at);

CREATE TABLE IF NOT EXISTS assessment.proctor_evidence (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  instance_id uuid NOT NULL REFERENCES assessment.exam_instances (id) ON DELETE CASCADE,
  kind text NOT NULL CHECK (kind IN ('screen_segment', 'face_still')),
  storage_path text NOT NULL,
  at timestamptz NOT NULL DEFAULT now(),
  delete_after timestamptz,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS assessment.exam_recordings (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  instance_id uuid NOT NULL REFERENCES assessment.exam_instances (id) ON DELETE CASCADE,
  storage_path text NOT NULL,
  kind text NOT NULL DEFAULT 'screen_segment',
  delete_after timestamptz,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_exam_recordings_instance ON assessment.exam_recordings (instance_id, created_at);

CREATE TABLE IF NOT EXISTS assessment.identity_checks (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  student_id uuid NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  instance_id uuid REFERENCES assessment.exam_instances (id) ON DELETE CASCADE,
  passport_photo_ref text,
  capture_ref text,
  method assessment.identity_method NOT NULL DEFAULT 'human_review',
  outcome assessment.identity_outcome NOT NULL DEFAULT 'pending',
  reviewed_by uuid REFERENCES auth.users (id),
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS assessment.consent_checks (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  student_id uuid NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  instance_id uuid REFERENCES assessment.exam_instances (id) ON DELETE CASCADE,
  consent_id uuid REFERENCES platform.consents (id),
  alternative_used boolean NOT NULL DEFAULT false,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS assessment.accommodations (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  student_id uuid NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  kind assessment.accommodation_kind NOT NULL,
  value jsonb NOT NULL DEFAULT '{}'::jsonb,
  approved_by uuid REFERENCES auth.users (id),
  valid_from date NOT NULL DEFAULT CURRENT_DATE,
  valid_to date,
  created_at timestamptz NOT NULL DEFAULT now(),
  CHECK (valid_to IS NULL OR valid_to >= valid_from)
);

CREATE INDEX IF NOT EXISTS idx_accommodations_student ON assessment.accommodations (student_id, valid_from, valid_to);

CREATE TABLE IF NOT EXISTS assessment.bank_access_log (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  question_id uuid REFERENCES assessment.questions (id) ON DELETE SET NULL,
  accessed_by uuid REFERENCES auth.users (id),
  purpose text NOT NULL,
  accessed_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS assessment.instance_access_log (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  instance_id uuid NOT NULL REFERENCES assessment.exam_instances (id) ON DELETE CASCADE,
  accessed_by uuid REFERENCES auth.users (id),
  purpose text NOT NULL,
  accessed_at timestamptz NOT NULL DEFAULT now()
);

-- ============================================================
-- PROJECTS, MILESTONES, SIMILARITY
-- ============================================================
CREATE TABLE IF NOT EXISTS assessment.projects (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  level_run_id uuid NOT NULL REFERENCES academic.level_runs (id) ON DELETE CASCADE,
  section_id uuid REFERENCES academic.sections (id) ON DELETE SET NULL,
  brief_ref text,
  rubric_ref text,
  status text NOT NULL DEFAULT 'draft' CHECK (status IN ('draft', 'open', 'closed')),
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS assessment.milestone_submissions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  student_id uuid NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  project_id uuid NOT NULL REFERENCES assessment.projects (id) ON DELETE CASCADE,
  milestone assessment.milestone_kind NOT NULL,
  submitted_at timestamptz NOT NULL DEFAULT now(),
  file_path text,
  extension_used boolean NOT NULL DEFAULT false,
  ai_declaration jsonb,
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (student_id, project_id, milestone)
);

CREATE TABLE IF NOT EXISTS assessment.similarity_reports (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  submission_id uuid NOT NULL REFERENCES assessment.milestone_submissions (id) ON DELETE CASCADE,
  provider text NOT NULL DEFAULT 'internal',
  score numeric NOT NULL CHECK (score >= 0 AND score <= 100),
  matches jsonb NOT NULL DEFAULT '[]'::jsonb,
  reviewed_by uuid REFERENCES auth.users (id),
  outcome text,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS assessment.ai_detection_scores (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  submission_id uuid NOT NULL REFERENCES assessment.milestone_submissions (id) ON DELETE CASCADE,
  provider text NOT NULL,
  score numeric NOT NULL CHECK (score >= 0 AND score <= 1),
  created_at timestamptz NOT NULL DEFAULT now()
);

-- ============================================================
-- MARKS, MODERATION, RESULTS
-- ============================================================
CREATE TABLE IF NOT EXISTS assessment.marks (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  student_id uuid NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  level_run_id uuid NOT NULL REFERENCES academic.level_runs (id) ON DELETE CASCADE,
  course_id uuid NOT NULL REFERENCES delivery.courses (id) ON DELETE CASCADE,
  section_id uuid REFERENCES academic.sections (id) ON DELETE SET NULL,
  component assessment.component_kind NOT NULL,
  score numeric NOT NULL CHECK (score >= 0 AND score <= 100),
  marker_id uuid NOT NULL REFERENCES auth.users (id),
  marked_at timestamptz NOT NULL DEFAULT now(),
  rubric jsonb NOT NULL DEFAULT '{}'::jsonb,
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (student_id, level_run_id, course_id, component)
);

CREATE INDEX IF NOT EXISTS idx_marks_run ON assessment.marks (level_run_id, section_id, component);

CREATE TABLE IF NOT EXISTS assessment.moderation_samples (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  level_run_id uuid NOT NULL REFERENCES academic.level_runs (id) ON DELETE CASCADE,
  section_id uuid REFERENCES academic.sections (id) ON DELETE SET NULL,
  submission_id uuid REFERENCES assessment.milestone_submissions (id) ON DELETE SET NULL,
  reason assessment.moderation_reason NOT NULL,
  moderator_id uuid REFERENCES auth.users (id),
  remark numeric CHECK (remark IS NULL OR (remark >= 0 AND remark <= 100)),
  delta numeric,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_moderation_samples_run ON assessment.moderation_samples (level_run_id, section_id);

CREATE TABLE IF NOT EXISTS assessment.mark_lists (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  level_run_id uuid NOT NULL UNIQUE REFERENCES academic.level_runs (id) ON DELETE CASCADE,
  status assessment.mark_list_status NOT NULL DEFAULT 'marking',
  signed_off_by uuid REFERENCES auth.users (id),
  compiled_by uuid REFERENCES auth.users (id),
  published_by uuid REFERENCES auth.users (id),
  full_remark_required boolean NOT NULL DEFAULT false,
  full_remark_by uuid REFERENCES auth.users (id),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS assessment.gradebook_entries (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  student_id uuid NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  level_run_id uuid NOT NULL REFERENCES academic.level_runs (id) ON DELETE CASCADE,
  course_id uuid NOT NULL REFERENCES delivery.courses (id) ON DELETE CASCADE,
  family_id uuid REFERENCES org.programme_families (id),
  component assessment.component_kind NOT NULL,
  score numeric NOT NULL CHECK (score >= 0 AND score <= 100),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (student_id, level_run_id, course_id, component)
);

CREATE TABLE IF NOT EXISTS assessment.level_results (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  student_id uuid NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  level_run_id uuid NOT NULL REFERENCES academic.level_runs (id) ON DELETE CASCADE,
  tests_pct numeric CHECK (tests_pct IS NULL OR (tests_pct >= 0 AND tests_pct <= 100)),
  project numeric CHECK (project IS NULL OR (project >= 0 AND project <= 100)),
  exam numeric CHECK (exam IS NULL OR (exam >= 0 AND exam <= 100)),
  total numeric CHECK (total IS NULL OR (total >= 0 AND total <= 100)),
  band assessment.result_band,
  result assessment.level_result_status,
  published_at timestamptz,
  final_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (student_id, level_run_id)
);

CREATE INDEX IF NOT EXISTS idx_level_results_run ON assessment.level_results (level_run_id, result);

CREATE TABLE IF NOT EXISTS assessment.remark_requests (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  level_result_id uuid NOT NULL REFERENCES assessment.level_results (id) ON DELETE CASCADE,
  student_id uuid NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  requested_at timestamptz NOT NULL DEFAULT now(),
  reason text,
  status assessment.remark_status NOT NULL DEFAULT 'requested',
  second_marker_id uuid REFERENCES auth.users (id),
  second_mark numeric CHECK (second_mark IS NULL OR (second_mark >= 0 AND second_mark <= 100)),
  agreed boolean,
  decided_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS assessment.supplementary_cases (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  level_result_id uuid NOT NULL REFERENCES assessment.level_results (id) ON DELETE CASCADE,
  student_id uuid NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  requested_at timestamptz NOT NULL DEFAULT now(),
  status assessment.supplementary_status NOT NULL DEFAULT 'requested',
  resubmission_score numeric CHECK (resubmission_score IS NULL OR (resubmission_score >= 0 AND resubmission_score <= 100)),
  capped_score numeric CHECK (capped_score IS NULL OR (capped_score >= 0 AND capped_score <= 100)),
  decided_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (level_result_id)
);

CREATE TABLE IF NOT EXISTS assessment.extenuating_claims (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  student_id uuid NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  assessment_id uuid REFERENCES assessment.assessments (id) ON DELETE SET NULL,
  milestone_submission_id uuid REFERENCES assessment.milestone_submissions (id) ON DELETE SET NULL,
  reason text NOT NULL,
  evidence_path text,
  filed_at timestamptz NOT NULL DEFAULT now(),
  decided_by uuid REFERENCES auth.users (id),
  decision assessment.extenuating_status NOT NULL DEFAULT 'filed',
  makeup_instance_id uuid REFERENCES assessment.exam_instances (id) ON DELETE SET NULL,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS assessment.incidents (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  kind assessment.incident_kind NOT NULL DEFAULT 'platform_failure',
  declared_by_sys uuid REFERENCES auth.users (id),
  declared_by_eo uuid REFERENCES auth.users (id),
  starts_at timestamptz NOT NULL,
  ends_at timestamptz NOT NULL,
  affected_slot_ids uuid[] NOT NULL DEFAULT '{}',
  remedy text,
  created_at timestamptz NOT NULL DEFAULT now(),
  CHECK (ends_at > starts_at)
);

CREATE TABLE IF NOT EXISTS assessment.conduct_cases (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  subject_id uuid NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  kind assessment.conduct_kind NOT NULL,
  opened_by uuid NOT NULL REFERENCES auth.users (id),
  evidence_file text,
  pl_opinion_by uuid REFERENCES auth.users (id),
  pl_opinion text,
  panel_id uuid REFERENCES core.panels (id),
  sanction text,
  decided_at timestamptz,
  status assessment.conduct_status NOT NULL DEFAULT 'open',
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS assessment.item_analysis (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  assessment_id uuid NOT NULL REFERENCES assessment.assessments (id) ON DELETE CASCADE,
  question_id uuid NOT NULL REFERENCES assessment.questions (id) ON DELETE CASCADE,
  difficulty numeric CHECK (difficulty IS NULL OR (difficulty >= 0 AND difficulty <= 1)),
  discrimination numeric CHECK (discrimination IS NULL OR (discrimination >= -1 AND discrimination <= 1)),
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (assessment_id, question_id)
);

-- ============================================================
-- MODERATOR ASSIGNMENTS AND SAMPLE LINKS
-- ============================================================
CREATE TABLE IF NOT EXISTS assessment.moderator_assignments (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  level_run_id uuid NOT NULL REFERENCES academic.level_runs (id) ON DELETE CASCADE,
  section_id uuid REFERENCES academic.sections (id) ON DELETE CASCADE,
  moderator_id uuid NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  assigned_by uuid REFERENCES auth.users (id),
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (level_run_id, section_id, moderator_id)
);

ALTER TABLE assessment.moderation_samples
  ADD COLUMN IF NOT EXISTS mark_id uuid REFERENCES assessment.marks (id) ON DELETE CASCADE;

-- ============================================================
-- SETTING HELPERS
-- ============================================================
CREATE OR REPLACE FUNCTION assessment.setting_int(p_key text, p_default int)
RETURNS int
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT COALESCE(NULLIF(platform.settings_get(p_key) #>> '{}', 'null'), p_default::text)::int;
$$;

CREATE OR REPLACE FUNCTION assessment.setting_numeric(p_key text, p_default numeric)
RETURNS numeric
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT COALESCE(NULLIF(platform.settings_get(p_key) #>> '{}', 'null'), p_default::text)::numeric;
$$;

CREATE OR REPLACE FUNCTION assessment.setting_bool(p_key text, p_default boolean)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT COALESCE(NULLIF(platform.settings_get(p_key) #>> '{}', 'null'), p_default::text)::boolean;
$$;

CREATE OR REPLACE FUNCTION assessment.bank_key()
RETURNS text
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT COALESCE(platform.settings_get('assessment.bank.key') #>> '{}', 'local-dev-bank-key');
$$;

-- ============================================================
-- ACCESS HELPERS
-- ============================================================
CREATE OR REPLACE FUNCTION assessment.user_has_role(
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
    SELECT 1 FROM core.role_assignments ra
    WHERE ra.user_id = p_user_id
      AND ra.role_type = p_role
      AND ra.status = 'active'
      AND ra.scope_start_date <= CURRENT_DATE
      AND (ra.scope_end_date IS NULL OR ra.scope_end_date >= CURRENT_DATE)
      AND (
        (p_unit_type IS NULL AND p_unit_id IS NULL)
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

CREATE OR REPLACE FUNCTION assessment.run_level_value(p_level_run_id uuid)
RETURNS academic.level
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT level FROM academic.level_runs WHERE id = p_level_run_id;
$$;

CREATE OR REPLACE FUNCTION assessment.student_has_assessment_access(p_student_id uuid, p_assessment_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT EXISTS (
    SELECT 1
    FROM assessment.assessments a
    JOIN academic.student_level_progress p
      ON p.level_run_id = a.level_run_id
     AND p.student_id = p_student_id
    WHERE a.id = p_assessment_id
      AND p.access IN ('fee_cleared', 'full')
      AND p.status IN ('active', 'completed')
  );
$$;

CREATE OR REPLACE FUNCTION assessment.is_assigned_marker(
  p_user_id uuid,
  p_level_run_id uuid,
  p_course_id uuid,
  p_section_id uuid
)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT EXISTS (
    SELECT 1 FROM delivery.assignments a
    WHERE a.user_id = p_user_id
      AND a.role = 'marker'
      AND a.level_run_id = p_level_run_id
      AND a.course_id = p_course_id
      AND COALESCE(a.section_id, '00000000-0000-0000-0000-000000000000'::uuid)
          = COALESCE(p_section_id, '00000000-0000-0000-0000-000000000000'::uuid)
      AND a.status IN ('accepted', 'confirmed')
  );
$$;

CREATE OR REPLACE FUNCTION assessment.has_open_case(p_student_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT EXISTS (
    SELECT 1 FROM assessment.conduct_cases c
    WHERE c.subject_id = p_student_id
      AND c.status IN ('open', 'pl_opinion', 'panel')
  );
$$;

CREATE OR REPLACE FUNCTION assessment.accepted_extenuating_count(p_student_id uuid, p_level_run_id uuid)
RETURNS int
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT COUNT(*)::int
  FROM assessment.extenuating_claims c
  JOIN assessment.assessments a ON a.id = c.assessment_id
  WHERE c.student_id = p_student_id
    AND c.decision = 'accepted'
    AND a.level_run_id = p_level_run_id;
$$;

CREATE OR REPLACE FUNCTION assessment.has_face_alternative(p_student_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT EXISTS (
    SELECT 1 FROM assessment.accommodations a
    WHERE a.student_id = p_student_id
      AND a.kind = 'alt_to_face_check'
      AND a.approved_by IS NOT NULL
      AND a.valid_from <= CURRENT_DATE
      AND (a.valid_to IS NULL OR a.valid_to >= CURRENT_DATE)
  );
$$;

CREATE OR REPLACE FUNCTION assessment.accommodation_extra_minutes(p_student_id uuid)
RETURNS int
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT COALESCE(SUM(COALESCE((a.value ->> 'extra_minutes')::int, 0)), 0)::int
  FROM assessment.accommodations a
  WHERE a.student_id = p_student_id
    AND a.kind = 'extra_time'
    AND a.valid_from <= CURRENT_DATE
    AND (a.valid_to IS NULL OR a.valid_to >= CURRENT_DATE);
$$;

CREATE OR REPLACE FUNCTION assessment.can_sit_monthly_1(p_student_id uuid, p_assessment_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT NOT EXISTS (
    SELECT 1
    FROM assessment.level_results r
    JOIN assessment.assessments a ON a.id = p_assessment_id
    WHERE r.student_id = p_student_id
      AND r.level_run_id <> a.level_run_id
      AND r.result = 'provisional'
      AND r.final_at IS NOT NULL
      AND r.final_at > now()
  );
$$;

-- ============================================================
-- QUESTION BANK AND EXAM INSTANCE ENGINE (D56, D7, D72)
-- ============================================================
CREATE OR REPLACE FUNCTION assessment.put_question(
  p_course_id uuid,
  p_type assessment.question_type,
  p_body text,
  p_answer text,
  p_options jsonb DEFAULT NULL,
  p_difficulty text DEFAULT 'medium',
  p_status assessment.question_status DEFAULT 'live'
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_user uuid := auth.uid();
  v_id uuid;
  v_key text := assessment.bank_key();
BEGIN
  IF v_user IS NOT NULL
     AND NOT (assessment.user_has_role(v_user, 'Instructor')
              OR assessment.user_has_role(v_user, 'ExaminationOfficer')
              OR assessment.user_has_role(v_user, 'CurriculumQualityLead')
              OR assessment.user_has_role(v_user, 'AcademicDirector')) THEN
    RAISE EXCEPTION 'Not allowed to write to the question bank'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  INSERT INTO assessment.questions (
    course_id, type, body_enc, options_enc, answer_enc, difficulty_tag, status, author_id
  ) VALUES (
    p_course_id, p_type,
    extensions.pgp_sym_encrypt(p_body, v_key),
    CASE WHEN p_options IS NULL THEN NULL ELSE extensions.pgp_sym_encrypt(p_options::text, v_key) END,
    extensions.pgp_sym_encrypt(p_answer, v_key),
    p_difficulty, p_status, COALESCE(v_user, p_course_id)
  ) RETURNING id INTO v_id;

  INSERT INTO assessment.bank_access_log (question_id, accessed_by, purpose)
  VALUES (v_id, v_user, 'author');

  RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION assessment.exam_start(
  p_assessment_id uuid,
  p_slot_id uuid,
  p_session_id text DEFAULT gen_random_uuid()::text
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_student uuid := auth.uid();
  v_assessment assessment.assessments;
  v_slot assessment.assessment_slots;
  v_existing assessment.exam_instances;
  v_instance_id uuid;
  v_seed bigint;
  v_question_ids uuid[];
  v_count int;
  v_extra int;
  v_ends timestamptz;
  v_consent_id uuid;
  v_active_count int;
BEGIN
  IF v_student IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = 'insufficient_privilege';
  END IF;

  SELECT * INTO v_assessment FROM assessment.assessments WHERE id = p_assessment_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Assessment % not found', p_assessment_id USING ERRCODE = 'no_data_found';
  END IF;

  SELECT * INTO v_slot FROM assessment.assessment_slots
  WHERE id = p_slot_id AND assessment_id = p_assessment_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'A valid slot is required to start the assessment'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_slot';
  END IF;
  IF v_slot.status NOT IN ('scheduled', 'open') OR now() < v_slot.starts_at OR now() > v_slot.ends_at THEN
    RAISE EXCEPTION 'The assessment slot is not open'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_slot_window';
  END IF;

  SELECT COUNT(*) INTO v_active_count
  FROM assessment.exam_instances
  WHERE slot_id = p_slot_id AND status = 'active';
  IF v_active_count >= v_slot.capacity THEN
    RAISE EXCEPTION 'The assessment slot is full'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_slot_capacity';
  END IF;

  IF NOT core.current_mfa_verified() THEN
    RAISE EXCEPTION 'A completed second step is required before a proctored assessment'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_step_up';
  END IF;

  IF assessment.proctoring_enabled()
     AND NOT platform.has_consent(v_student, 'exam_face_check')
     AND NOT assessment.has_face_alternative(v_student) THEN
    RAISE EXCEPTION 'Recorded consent or an approved no-penalty alternative is required'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_consent';
  END IF;

  IF NOT assessment.student_has_assessment_access(v_student, p_assessment_id) THEN
    RAISE EXCEPTION 'The student does not have access to this assessment'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  IF v_assessment.kind = 'monthly_1' AND NOT assessment.can_sit_monthly_1(v_student, p_assessment_id) THEN
    RAISE EXCEPTION 'A provisional student cannot sit Monthly Test 1 before the final result date'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_provisional_monthly_1';
  END IF;

  SELECT * INTO v_existing
  FROM assessment.exam_instances
  WHERE student_id = v_student AND assessment_id = p_assessment_id AND status = 'active'
  FOR UPDATE;

  IF FOUND THEN
    IF v_existing.session_id = p_session_id THEN
      INSERT INTO assessment.instance_access_log (instance_id, accessed_by, purpose)
      VALUES (v_existing.id, v_student, 'resume');
      RETURN v_existing.id;
    END IF;

    UPDATE assessment.exam_instances
    SET status = 'ended', submitted_at = now()
    WHERE id = v_existing.id;

    INSERT INTO assessment.proctor_events (instance_id, event_type, detail)
    VALUES (v_existing.id, 'second_session', jsonb_build_object(
      'old_session', v_existing.session_id, 'new_session', p_session_id
    ));
  END IF;

  v_count := COALESCE(
    (SELECT (rules ->> 'count')::int FROM assessment.blueprints WHERE assessment_id = p_assessment_id LIMIT 1),
    assessment.setting_int('assessment.exam.question_count', 10)
  );
  v_seed := floor(random() * 1000000000)::bigint;

  SELECT array_agg(id ORDER BY md5(id::text || v_seed::text))
  INTO v_question_ids
  FROM (
    SELECT id FROM assessment.questions
    WHERE course_id = v_assessment.course_id AND status = 'live'
    ORDER BY md5(id::text || v_seed::text)
    LIMIT v_count
  ) q;

  IF v_question_ids IS NULL OR array_length(v_question_ids, 1) = 0 THEN
    RAISE EXCEPTION 'The question bank has no live questions for this assessment'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_question_bank';
  END IF;

  v_extra := assessment.accommodation_extra_minutes(v_student);
  v_ends := now() + make_interval(mins => v_assessment.duration_min + v_extra);

  INSERT INTO assessment.exam_instances (
    assessment_id, student_id, slot_id, seed, question_ids, question_order,
    option_orders, started_at, ends_at, status, attempt_kind, session_id
  ) VALUES (
    p_assessment_id, v_student, p_slot_id, v_seed, v_question_ids,
    (SELECT array_agg(i) FROM generate_series(1, array_length(v_question_ids, 1)) i),
    (SELECT jsonb_object_agg(qid::text,
       (SELECT jsonb_agg(opt ORDER BY md5(qid::text || v_seed::text || opt::text))
        FROM generate_series(0, 3) opt))
     FROM unnest(v_question_ids) qid),
    now(), v_ends, 'active', 'first', p_session_id
  ) RETURNING id INTO v_instance_id;

  SELECT id INTO v_consent_id
  FROM platform.consents
  WHERE user_id = v_student AND purpose_code = 'exam_face_check' AND withdrawn_at IS NULL
  ORDER BY granted_at DESC LIMIT 1;

  INSERT INTO assessment.consent_checks (student_id, instance_id, consent_id, alternative_used)
  VALUES (v_student, v_instance_id, v_consent_id, v_consent_id IS NULL);

  INSERT INTO assessment.bank_access_log (question_id, accessed_by, purpose)
  SELECT unnest(v_question_ids), v_student, 'exam_start';

  INSERT INTO assessment.instance_access_log (instance_id, accessed_by, purpose)
  VALUES (v_instance_id, v_student, 'exam_start');

  PERFORM core.audit('EXAM_STARTED', 'assessment.exam_instances', v_instance_id, NULL,
    jsonb_build_object('assessment_id', p_assessment_id, 'slot_id', p_slot_id, 'student_id', v_student));

  RETURN v_instance_id;
END;
$$;

CREATE OR REPLACE FUNCTION assessment.exam_resume(
  p_instance_id uuid,
  p_session_id text DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_student uuid := auth.uid();
  v_instance assessment.exam_instances;
BEGIN
  IF v_student IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = 'insufficient_privilege';
  END IF;

  SELECT * INTO v_instance FROM assessment.exam_instances WHERE id = p_instance_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Exam instance % not found', p_instance_id USING ERRCODE = 'no_data_found';
  END IF;
  IF v_instance.student_id <> v_student THEN
    RAISE EXCEPTION 'This exam instance belongs to another student'
      USING ERRCODE = 'insufficient_privilege';
  END IF;
  IF v_instance.status <> 'active' THEN
    RAISE EXCEPTION 'The exam instance is no longer active'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_instance_active';
  END IF;
  IF now() > v_instance.ends_at THEN
    UPDATE assessment.exam_instances SET status = 'expired' WHERE id = p_instance_id;
    RAISE EXCEPTION 'The exam instance has expired'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_instance_expired';
  END IF;
  IF p_session_id IS NOT NULL AND v_instance.session_id <> p_session_id THEN
    RAISE EXCEPTION 'A different session cannot resume this exam instance'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_session_match';
  END IF;

  INSERT INTO assessment.instance_access_log (instance_id, accessed_by, purpose)
  VALUES (p_instance_id, v_student, 'resume');

  RETURN p_instance_id;
END;
$$;

CREATE OR REPLACE FUNCTION assessment.save_answer(
  p_instance_id uuid,
  p_question_id uuid,
  p_answer text
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_student uuid := auth.uid();
  v_instance assessment.exam_instances;
BEGIN
  IF v_student IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = 'insufficient_privilege';
  END IF;

  SELECT * INTO v_instance FROM assessment.exam_instances WHERE id = p_instance_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Exam instance % not found', p_instance_id USING ERRCODE = 'no_data_found';
  END IF;
  IF v_instance.student_id <> v_student THEN
    RAISE EXCEPTION 'This exam instance belongs to another student'
      USING ERRCODE = 'insufficient_privilege';
  END IF;
  IF v_instance.status <> 'active' THEN
    RAISE EXCEPTION 'The exam instance is no longer active'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_instance_active';
  END IF;
  IF now() > v_instance.ends_at THEN
    RAISE EXCEPTION 'The server-authoritative timer has ended'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_instance_expired';
  END IF;
  IF NOT p_question_id = ANY (v_instance.question_ids) THEN
    RAISE EXCEPTION 'The question is not part of this instance'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_question_instance';
  END IF;

  INSERT INTO assessment.exam_answers (instance_id, question_id, answer_enc, saved_at)
  VALUES (p_instance_id, p_question_id, extensions.pgp_sym_encrypt(p_answer, assessment.bank_key()), now())
  ON CONFLICT (instance_id, question_id) DO UPDATE
    SET answer_enc = EXCLUDED.answer_enc, saved_at = now();
END;
$$;

CREATE OR REPLACE FUNCTION assessment.exam_submit(p_instance_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_student uuid := auth.uid();
  v_instance assessment.exam_instances;
BEGIN
  IF v_student IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = 'insufficient_privilege';
  END IF;

  SELECT * INTO v_instance FROM assessment.exam_instances WHERE id = p_instance_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Exam instance % not found', p_instance_id USING ERRCODE = 'no_data_found';
  END IF;
  IF v_instance.student_id <> v_student THEN
    RAISE EXCEPTION 'This exam instance belongs to another student'
      USING ERRCODE = 'insufficient_privilege';
  END IF;
  IF v_instance.status <> 'active' THEN
    RAISE EXCEPTION 'The exam instance is no longer active'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_instance_active';
  END IF;

  UPDATE assessment.exam_instances
  SET submitted_at = now(), status = 'submitted'
  WHERE id = p_instance_id;

  PERFORM core.audit('EXAM_SUBMITTED', 'assessment.exam_instances', p_instance_id, NULL,
    jsonb_build_object('student_id', v_student));
END;
$$;

CREATE OR REPLACE FUNCTION assessment.log_event(
  p_instance_id uuid,
  p_event_type assessment.proctor_event_type,
  p_detail jsonb DEFAULT '{}'::jsonb
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_student uuid := auth.uid();
BEGIN
  IF v_student IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = 'insufficient_privilege';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM assessment.exam_instances
    WHERE id = p_instance_id AND student_id = v_student
  ) AND NOT assessment.user_has_role(v_student, 'ExaminationOfficer') THEN
    RAISE EXCEPTION 'Not allowed to log an event for this instance'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  INSERT INTO assessment.proctor_events (instance_id, event_type, detail)
  VALUES (p_instance_id, p_event_type, p_detail);
END;
$$;

-- ============================================================
-- RESULTS, REMARKING AND SUPPLEMENTARY (D2, D73, D54)
-- ============================================================
CREATE OR REPLACE FUNCTION assessment.compile_results(p_level_run_id uuid)
RETURNS int
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_student uuid;
  v_tests numeric;
  v_project numeric;
  v_exam numeric;
  v_total numeric;
  v_band assessment.result_band;
  v_result assessment.level_result_status;
  v_count int := 0;
BEGIN
  IF auth.uid() IS NOT NULL
     AND NOT (core.has_role('ExaminationOfficer') OR core.has_role('AcademicDirector')) THEN
    RAISE EXCEPTION 'Only the Examination Officer or Academic Director can compile results'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  FOR v_student IN
    SELECT DISTINCT student_id FROM assessment.marks
    WHERE level_run_id = p_level_run_id
  LOOP
    SELECT AVG(score) INTO v_tests FROM assessment.marks
    WHERE student_id = v_student AND level_run_id = p_level_run_id
      AND component IN ('monthly_1', 'monthly_2');

    SELECT score INTO v_project FROM assessment.marks
    WHERE student_id = v_student AND level_run_id = p_level_run_id
      AND component = 'project';

    SELECT score INTO v_exam FROM assessment.marks
    WHERE student_id = v_student AND level_run_id = p_level_run_id
      AND component = 'final';

    v_tests := COALESCE(v_tests, 0);
    v_project := COALESCE(v_project, 0);
    v_exam := COALESCE(v_exam, 0);
    v_total := 0.20 * v_tests + 0.40 * v_project + 0.40 * v_exam;

    v_band := CASE
      WHEN v_total >= assessment.setting_numeric('assessment.band.distinction', 70) THEN 'distinction'
      WHEN v_total >= assessment.setting_numeric('assessment.band.merit', 60) THEN 'merit'
      WHEN v_total >= assessment.setting_numeric('assessment.band.pass', 50) THEN 'pass'
      ELSE 'fail'
    END;

    v_result := CASE
      WHEN v_total >= assessment.setting_numeric('assessment.pass.overall', 50)
       AND v_project >= assessment.setting_numeric('assessment.pass.project', 50)
      THEN 'passed' ELSE 'failed'
    END;

    INSERT INTO assessment.level_results (
      student_id, level_run_id, tests_pct, project, exam, total, band, result
    ) VALUES (
      v_student, p_level_run_id, v_tests, v_project, v_exam, v_total, v_band, v_result
    )
    ON CONFLICT (student_id, level_run_id) DO UPDATE
      SET tests_pct = EXCLUDED.tests_pct,
          project = EXCLUDED.project,
          exam = EXCLUDED.exam,
          total = EXCLUDED.total,
          band = EXCLUDED.band,
          result = EXCLUDED.result,
          updated_at = now();

    UPDATE academic.student_level_progress
    SET result = v_result::text::academic.progress_result,
        access = CASE WHEN v_result = 'passed' THEN 'full'::academic.access_state ELSE access END,
        updated_at = now()
    WHERE student_id = v_student AND level_run_id = p_level_run_id AND attempt_number = 1;

    v_count := v_count + 1;
  END LOOP;

  INSERT INTO assessment.mark_lists (level_run_id, status, compiled_by)
  VALUES (p_level_run_id, 'compiled', auth.uid())
  ON CONFLICT (level_run_id) DO UPDATE
    SET status = 'compiled', compiled_by = auth.uid(), updated_at = now();

  PERFORM core.audit('RESULTS_COMPILED', 'assessment.level_results', NULL, NULL,
    jsonb_build_object('level_run_id', p_level_run_id, 'students', v_count));

  RETURN v_count;
END;
$$;

CREATE OR REPLACE FUNCTION assessment.publish_results(p_level_run_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_row assessment.level_results;
  v_pending boolean;
BEGIN
  IF auth.uid() IS NOT NULL
     AND NOT (core.has_role('Registrar') OR core.has_role('AcademicDirector')) THEN
    RAISE EXCEPTION 'Only the Registrar or Academic Director can publish results'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  FOR v_row IN SELECT * FROM assessment.level_results WHERE level_run_id = p_level_run_id LOOP
    SELECT EXISTS (
      SELECT 1 FROM assessment.remark_requests r
      WHERE r.level_result_id = v_row.id AND r.status IN ('requested', 'assigned')
    ) OR EXISTS (
      SELECT 1 FROM assessment.supplementary_cases s
      WHERE s.level_result_id = v_row.id AND s.status IN ('requested', 'submitted')
    ) OR assessment.has_open_case(v_row.student_id) INTO v_pending;

    UPDATE assessment.level_results
    SET result = CASE WHEN v_pending THEN 'provisional' ELSE result END,
        published_at = now(),
        final_at = CASE WHEN v_pending THEN now() + interval '21 days' ELSE now() END,
        updated_at = now()
    WHERE id = v_row.id;

    INSERT INTO platform.outbox (event_type, payload)
    VALUES ('assessment.results.published', jsonb_build_object(
      'level_result_id', v_row.id, 'student_id', v_row.student_id,
      'level_run_id', p_level_run_id, 'result', CASE WHEN v_pending THEN 'provisional' ELSE v_row.result::text END
    ));

    IF v_pending THEN
      INSERT INTO platform.outbox (event_type, payload)
      VALUES ('finance.instalment_due', jsonb_build_object(
        'student_id', v_row.student_id, 'level_run_id', p_level_run_id,
        'due_date', (now() + interval '21 days')::date,
        'reason', 'provisional_final_result_date'
      ));
    END IF;
  END LOOP;

  INSERT INTO assessment.mark_lists (level_run_id, status, published_by)
  VALUES (p_level_run_id, 'published', auth.uid())
  ON CONFLICT (level_run_id) DO UPDATE
    SET status = 'published', published_by = auth.uid(), updated_at = now();

  PERFORM core.audit('RESULTS_PUBLISHED', 'assessment.level_results', NULL, NULL,
    jsonb_build_object('level_run_id', p_level_run_id));
END;
$$;

CREATE OR REPLACE FUNCTION assessment.finalise_results(p_level_run_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_row assessment.level_results;
  v_result assessment.level_result_status;
BEGIN
  IF auth.uid() IS NOT NULL
     AND NOT (core.has_role('Registrar') OR core.has_role('AcademicDirector')) THEN
    RAISE EXCEPTION 'Only the Registrar or Academic Director can finalise results'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  FOR v_row IN SELECT * FROM assessment.level_results WHERE level_run_id = p_level_run_id LOOP
    IF assessment.has_open_case(v_row.student_id) THEN
      UPDATE assessment.level_results
      SET result = 'provisional', final_at = now() + interval '21 days', updated_at = now()
      WHERE id = v_row.id;
      CONTINUE;
    END IF;

    v_result := CASE
      WHEN v_row.total >= assessment.setting_numeric('assessment.pass.overall', 50)
       AND v_row.project >= assessment.setting_numeric('assessment.pass.project', 50)
      THEN 'passed' ELSE 'failed'
    END;

    UPDATE assessment.level_results
    SET result = v_result, final_at = now(), updated_at = now()
    WHERE id = v_row.id;

    UPDATE academic.student_level_progress
    SET result = v_result::text::academic.progress_result,
        access = CASE WHEN v_result = 'passed' THEN 'full'::academic.access_state ELSE access END,
        updated_at = now()
    WHERE student_id = v_row.student_id AND level_run_id = p_level_run_id AND attempt_number = 1;

    INSERT INTO platform.outbox (event_type, payload)
    VALUES ('assessment.results.final', jsonb_build_object(
      'level_result_id', v_row.id, 'student_id', v_row.student_id,
      'level_run_id', p_level_run_id, 'result', v_result::text
    ));

    IF v_result = 'failed' THEN
      INSERT INTO platform.outbox (event_type, payload)
      VALUES ('academic.repeat_required', jsonb_build_object(
        'student_id', v_row.student_id, 'level_run_id', p_level_run_id
      ));
      INSERT INTO platform.outbox (event_type, payload)
      VALUES ('finance.credit_repeat', jsonb_build_object(
        'student_id', v_row.student_id, 'level_run_id', p_level_run_id
      ));
    END IF;
  END LOOP;

  INSERT INTO assessment.mark_lists (level_run_id, status)
  VALUES (p_level_run_id, 'final')
  ON CONFLICT (level_run_id) DO UPDATE SET status = 'final', updated_at = now();

  PERFORM core.audit('RESULTS_FINALISED', 'assessment.level_results', NULL, NULL,
    jsonb_build_object('level_run_id', p_level_run_id));
END;
$$;

CREATE OR REPLACE FUNCTION assessment.request_remark(
  p_level_result_id uuid,
  p_reason text DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_result assessment.level_results;
  v_id uuid;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = 'insufficient_privilege';
  END IF;

  SELECT * INTO v_result FROM assessment.level_results WHERE id = p_level_result_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Level result % not found', p_level_result_id USING ERRCODE = 'no_data_found';
  END IF;
  IF v_result.student_id <> auth.uid() THEN
    RAISE EXCEPTION 'Only the student can request a remark' USING ERRCODE = 'insufficient_privilege';
  END IF;
  IF v_result.published_at IS NULL
     OR now() > v_result.published_at + make_interval(days => assessment.setting_int('assessment.remark.window_days', 5)) THEN
    RAISE EXCEPTION 'The remarking window has closed'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_remark_window';
  END IF;

  INSERT INTO assessment.remark_requests (level_result_id, student_id, reason)
  VALUES (p_level_result_id, auth.uid(), p_reason)
  RETURNING id INTO v_id;

  PERFORM core.audit('REMARK_REQUESTED', 'assessment.remark_requests', v_id, NULL,
    jsonb_build_object('level_result_id', p_level_result_id));

  RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION assessment.submit_remark(
  p_remark_id uuid,
  p_second_mark numeric
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_remark assessment.remark_requests;
  v_result assessment.level_results;
  v_agreed boolean;
BEGIN
  IF auth.uid() IS NOT NULL
     AND NOT (core.has_role('ProgrammeLead') OR core.has_role('AcademicDirector')) THEN
    RAISE EXCEPTION 'Only the Programme Lead or Academic Director can assign a second mark'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  SELECT * INTO v_remark FROM assessment.remark_requests WHERE id = p_remark_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Remark request % not found', p_remark_id USING ERRCODE = 'no_data_found';
  END IF;
  SELECT * INTO v_result FROM assessment.level_results WHERE id = v_remark.level_result_id;

  v_agreed := ABS(p_second_mark - COALESCE(v_result.project, 0))
              <= assessment.setting_numeric('assessment.moderation.tolerance', 5);

  UPDATE assessment.remark_requests
  SET second_marker_id = auth.uid(),
      second_mark = p_second_mark,
      agreed = v_agreed,
      status = 'decided',
      decided_at = now()
  WHERE id = p_remark_id;

  PERFORM core.audit('REMARK_DECIDED', 'assessment.remark_requests', p_remark_id, NULL,
    jsonb_build_object('second_mark', p_second_mark, 'agreed', v_agreed));
END;
$$;

CREATE OR REPLACE FUNCTION assessment.request_supplementary(p_level_result_id uuid)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_result assessment.level_results;
  v_id uuid;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = 'insufficient_privilege';
  END IF;

  SELECT * INTO v_result FROM assessment.level_results WHERE id = p_level_result_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Level result % not found', p_level_result_id USING ERRCODE = 'no_data_found';
  END IF;
  IF v_result.student_id <> auth.uid() THEN
    RAISE EXCEPTION 'Only the student can request supplementary assessment'
      USING ERRCODE = 'insufficient_privilege';
  END IF;
  IF v_result.result <> 'failed' OR COALESCE(v_result.total, 0) < 50
     OR COALESCE(v_result.project, 0) >= 50
     OR COALESCE(v_result.tests_pct, 0) < 50
     OR COALESCE(v_result.exam, 0) < 50 THEN
    RAISE EXCEPTION 'Supplementary assessment is only available when the project is the only failure'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_supplementary_eligibility';
  END IF;
  IF assessment.has_open_case(v_result.student_id) THEN
    RAISE EXCEPTION 'Supplementary assessment is not available while a malpractice case is open'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_supplementary_case';
  END IF;

  INSERT INTO assessment.supplementary_cases (level_result_id, student_id)
  VALUES (p_level_result_id, auth.uid())
  RETURNING id INTO v_id;

  PERFORM core.audit('SUPPLEMENTARY_REQUESTED', 'assessment.supplementary_cases', v_id, NULL,
    jsonb_build_object('level_result_id', p_level_result_id));

  RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION assessment.submit_supplementary(
  p_case_id uuid,
  p_score numeric
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_case assessment.supplementary_cases;
  v_result assessment.level_results;
  v_capped numeric;
  v_total numeric;
  v_band assessment.result_band;
  v_result_status assessment.level_result_status;
BEGIN
  IF auth.uid() IS NOT NULL
     AND NOT (core.has_role('Instructor') OR core.has_role('ProgrammeLead')
              OR core.has_role('ExaminationOfficer') OR core.has_role('AcademicDirector')) THEN
    RAISE EXCEPTION 'Not allowed to mark a supplementary resubmission'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  SELECT * INTO v_case FROM assessment.supplementary_cases WHERE id = p_case_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Supplementary case % not found', p_case_id USING ERRCODE = 'no_data_found';
  END IF;
  SELECT * INTO v_result FROM assessment.level_results WHERE id = v_case.level_result_id;

  v_capped := CASE WHEN p_score >= assessment.setting_numeric('assessment.pass.project', 50) THEN 50 ELSE p_score END;
  v_total := 0.20 * COALESCE(v_result.tests_pct, 0) + 0.40 * v_capped + 0.40 * COALESCE(v_result.exam, 0);
  v_result_status := CASE
    WHEN p_score >= assessment.setting_numeric('assessment.pass.project', 50)
     AND v_total >= assessment.setting_numeric('assessment.pass.overall', 50)
    THEN 'passed' ELSE 'failed'
  END;
  v_band := CASE
    WHEN v_total >= assessment.setting_numeric('assessment.band.distinction', 70) THEN 'distinction'
    WHEN v_total >= assessment.setting_numeric('assessment.band.merit', 60) THEN 'merit'
    WHEN v_total >= assessment.setting_numeric('assessment.band.pass', 50) THEN 'pass'
    ELSE 'fail'
  END;

  UPDATE assessment.supplementary_cases
  SET status = 'decided', resubmission_score = p_score, capped_score = v_capped, decided_at = now()
  WHERE id = p_case_id;

  UPDATE assessment.level_results
  SET project = v_capped, total = v_total, band = v_band, result = v_result_status,
      final_at = now(), updated_at = now()
  WHERE id = v_case.level_result_id;

  UPDATE academic.student_level_progress
  SET result = v_result_status::text::academic.progress_result,
      access = CASE WHEN v_result_status = 'passed' THEN 'full'::academic.access_state ELSE access END,
      updated_at = now()
  WHERE student_id = v_case.student_id AND level_run_id = v_result.level_run_id AND attempt_number = 1;

  PERFORM core.audit('SUPPLEMENTARY_DECIDED', 'assessment.supplementary_cases', p_case_id, NULL,
    jsonb_build_object('score', p_score, 'capped', v_capped, 'total', v_total, 'result', v_result_status));
END;
$$;

CREATE OR REPLACE FUNCTION assessment.record_load_test(
  p_simulated_sessions int,
  p_p95_ms numeric,
  p_error_rate numeric,
  p_evidence text DEFAULT NULL
)
RETURNS uuid
LANGUAGE sql
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT platform.record_load_test(p_simulated_sessions, p_p95_ms, p_error_rate, p_evidence);
$$;

-- ============================================================
-- PROJECTS AND INTEGRITY (D40, D62, CF5)
-- ============================================================
CREATE OR REPLACE FUNCTION assessment.submit_milestone(
  p_project_id uuid,
  p_milestone assessment.milestone_kind,
  p_file_path text,
  p_ai_declaration jsonb DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_student uuid := auth.uid();
  v_project assessment.projects;
  v_id uuid;
BEGIN
  IF v_student IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = 'insufficient_privilege';
  END IF;

  SELECT * INTO v_project FROM assessment.projects WHERE id = p_project_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Project % not found', p_project_id USING ERRCODE = 'no_data_found';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM academic.student_level_progress p
    WHERE p.student_id = v_student AND p.level_run_id = v_project.level_run_id
      AND p.access IN ('fee_cleared', 'full')
  ) THEN
    RAISE EXCEPTION 'The student is not on this project run'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  IF v_project.deadline_at IS NOT NULL
     AND now() > v_project.deadline_at
     AND NOT EXISTS (
       SELECT 1 FROM assessment.milestone_extensions e
       WHERE e.student_id = v_student AND e.project_id = p_project_id
         AND e.milestone = p_milestone AND e.extended_to >= now()
     ) THEN
    RAISE EXCEPTION 'The project milestone deadline has passed'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_milestone_deadline';
  END IF;

  IF p_milestone = 'submission'
     AND (p_ai_declaration IS NULL
          OR NOT (p_ai_declaration ? 'tool')
          OR NOT (p_ai_declaration ? 'purpose')
          OR NOT (p_ai_declaration ? 'how_checked')) THEN
    RAISE EXCEPTION 'A submission needs an AI-use declaration with tool, purpose and how it was checked'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_ai_declaration';
  END IF;

  INSERT INTO assessment.milestone_submissions (
    student_id, project_id, milestone, file_path, ai_declaration
  ) VALUES (
    v_student, p_project_id, p_milestone, p_file_path, p_ai_declaration
  )
  ON CONFLICT (student_id, project_id, milestone) DO UPDATE
    SET submitted_at = now(), file_path = EXCLUDED.file_path, ai_declaration = EXCLUDED.ai_declaration
  RETURNING id INTO v_id;

  PERFORM core.audit('MILESTONE_SUBMITTED', 'assessment.milestone_submissions', v_id, NULL,
    jsonb_build_object('project_id', p_project_id, 'milestone', p_milestone));

  RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION assessment.record_ai_declaration(
  p_submission_id uuid,
  p_declaration jsonb
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF auth.uid() IS NOT NULL
     AND NOT EXISTS (
       SELECT 1 FROM assessment.milestone_submissions s
       WHERE s.id = p_submission_id AND s.student_id = auth.uid()
     )
     AND NOT (core.has_role('Instructor') OR core.has_role('ExaminationOfficer') OR core.has_role('AcademicDirector')) THEN
    RAISE EXCEPTION 'Not allowed to change this declaration' USING ERRCODE = 'insufficient_privilege';
  END IF;

  UPDATE assessment.milestone_submissions
  SET ai_declaration = p_declaration
  WHERE id = p_submission_id;
END;
$$;

CREATE OR REPLACE FUNCTION assessment.record_similarity_report(
  p_submission_id uuid,
  p_provider text,
  p_score numeric,
  p_matches jsonb DEFAULT '[]'::jsonb
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_id uuid;
BEGIN
  INSERT INTO assessment.similarity_reports (submission_id, provider, score, matches)
  VALUES (p_submission_id, p_provider, p_score, p_matches)
  RETURNING id INTO v_id;

  PERFORM core.audit('SIMILARITY_REPORT_RECORDED', 'assessment.similarity_reports', v_id, NULL,
    jsonb_build_object('submission_id', p_submission_id, 'score', p_score, 'provider', p_provider));

  RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION assessment.record_ai_detection(
  p_submission_id uuid,
  p_provider text,
  p_score numeric
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_id uuid;
BEGIN
  INSERT INTO assessment.ai_detection_scores (submission_id, provider, score)
  VALUES (p_submission_id, p_provider, p_score)
  RETURNING id INTO v_id;
  RETURN v_id;
END;
$$;

-- ============================================================
-- EXTENUATING CIRCUMSTANCES (CF1)
-- ============================================================
CREATE OR REPLACE FUNCTION assessment.file_extenuating_claim(
  p_assessment_id uuid,
  p_reason text,
  p_evidence_path text DEFAULT NULL,
  p_milestone_submission_id uuid DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_student uuid := auth.uid();
  v_id uuid;
BEGIN
  IF v_student IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = 'insufficient_privilege';
  END IF;
  IF p_assessment_id IS NOT NULL AND NOT assessment.student_has_assessment_access(v_student, p_assessment_id) THEN
    RAISE EXCEPTION 'The student does not have access to this assessment'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  INSERT INTO assessment.extenuating_claims (
    student_id, assessment_id, milestone_submission_id, reason, evidence_path
  ) VALUES (
    v_student, p_assessment_id, p_milestone_submission_id, p_reason, p_evidence_path
  ) RETURNING id INTO v_id;

  PERFORM core.audit('EXTENUATING_CLAIM_FILED', 'assessment.extenuating_claims', v_id, NULL,
    jsonb_build_object('assessment_id', p_assessment_id, 'reason', p_reason));

  RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION assessment.create_makeup_instance(
  p_assessment_id uuid,
  p_student_id uuid,
  p_slot_id uuid DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_assessment assessment.assessments;
  v_slot assessment.assessment_slots;
  v_seed bigint;
  v_question_ids uuid[];
  v_count int;
  v_instance_id uuid;
  v_consent_id uuid;
BEGIN
  IF auth.uid() IS NOT NULL
     AND NOT (core.has_role('ExaminationOfficer') OR core.has_role('AcademicDirector')) THEN
    RAISE EXCEPTION 'Only the Examination Officer can create a make-up instance'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  SELECT * INTO v_assessment FROM assessment.assessments WHERE id = p_assessment_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Assessment % not found', p_assessment_id USING ERRCODE = 'no_data_found';
  END IF;

  IF p_slot_id IS NOT NULL THEN
    SELECT * INTO v_slot FROM assessment.assessment_slots
    WHERE id = p_slot_id AND assessment_id = p_assessment_id;
  ELSE
    SELECT * INTO v_slot FROM assessment.assessment_slots
    WHERE assessment_id = p_assessment_id
    ORDER BY starts_at DESC LIMIT 1;
  END IF;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'A slot is required for a make-up instance'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_makeup_slot';
  END IF;

  v_count := COALESCE(
    (SELECT (rules ->> 'count')::int FROM assessment.blueprints WHERE assessment_id = p_assessment_id LIMIT 1),
    assessment.setting_int('assessment.exam.question_count', 10)
  );
  v_seed := floor(random() * 1000000000)::bigint;

  SELECT array_agg(id ORDER BY md5(id::text || v_seed::text))
  INTO v_question_ids
  FROM (
    SELECT id FROM assessment.questions
    WHERE course_id = v_assessment.course_id AND status = 'live'
    ORDER BY md5(id::text || v_seed::text)
    LIMIT v_count
  ) q;

  IF v_question_ids IS NULL OR array_length(v_question_ids, 1) = 0 THEN
    RAISE EXCEPTION 'The question bank has no live questions for this assessment'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_question_bank';
  END IF;

  INSERT INTO assessment.exam_instances (
    assessment_id, student_id, slot_id, seed, question_ids, question_order,
    option_orders, started_at, ends_at, status, attempt_kind, session_id
  ) VALUES (
    p_assessment_id, p_student_id, v_slot.id, v_seed, v_question_ids,
    (SELECT array_agg(i) FROM generate_series(1, array_length(v_question_ids, 1)) i),
    (SELECT jsonb_object_agg(qid::text,
       (SELECT jsonb_agg(opt ORDER BY md5(qid::text || v_seed::text || opt::text))
        FROM generate_series(0, 3) opt))
     FROM unnest(v_question_ids) qid),
    now(), now() + make_interval(mins => v_assessment.duration_min),
    'active', 'makeup', gen_random_uuid()::text
  ) RETURNING id INTO v_instance_id;

  SELECT id INTO v_consent_id
  FROM platform.consents
  WHERE user_id = p_student_id AND purpose_code = 'exam_face_check' AND withdrawn_at IS NULL
  ORDER BY granted_at DESC LIMIT 1;

  INSERT INTO assessment.consent_checks (student_id, instance_id, consent_id, alternative_used)
  VALUES (p_student_id, v_instance_id, v_consent_id, v_consent_id IS NULL);

  INSERT INTO assessment.bank_access_log (question_id, accessed_by, purpose)
  SELECT unnest(v_question_ids), auth.uid(), 'makeup';

  INSERT INTO assessment.instance_access_log (instance_id, accessed_by, purpose)
  VALUES (v_instance_id, auth.uid(), 'makeup');

  RETURN v_instance_id;
END;
$$;

CREATE OR REPLACE FUNCTION assessment.decide_extenuating_claim(
  p_claim_id uuid,
  p_decision assessment.extenuating_status,
  p_makeup_slot_id uuid DEFAULT NULL
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_claim assessment.extenuating_claims;
  v_level_run uuid;
  v_accepted int;
  v_instance uuid;
BEGIN
  IF auth.uid() IS NOT NULL
     AND NOT (core.has_role('ExaminationOfficer') OR core.has_role('AcademicDirector')) THEN
    RAISE EXCEPTION 'Only the Examination Officer can decide an extenuating claim'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  SELECT * INTO v_claim FROM assessment.extenuating_claims WHERE id = p_claim_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Claim % not found', p_claim_id USING ERRCODE = 'no_data_found';
  END IF;

  IF p_decision = 'accepted' THEN
    SELECT level_run_id INTO v_level_run FROM assessment.assessments WHERE id = v_claim.assessment_id;
    v_accepted := assessment.accepted_extenuating_count(v_claim.student_id, v_level_run);
    IF v_accepted >= assessment.setting_int('assessment.extenuating.max_per_level', 2) THEN
      RAISE EXCEPTION 'A third accepted extenuating claim in a level is refused'
        USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_extenuating_limit';
    END IF;

    IF v_claim.assessment_id IS NOT NULL THEN
      v_instance := assessment.create_makeup_instance(
        v_claim.assessment_id, v_claim.student_id, p_makeup_slot_id
      );
    END IF;

    UPDATE assessment.extenuating_claims
    SET decision = 'accepted', decided_by = auth.uid(), makeup_instance_id = v_instance
    WHERE id = p_claim_id;
  ELSE
    UPDATE assessment.extenuating_claims
    SET decision = 'refused', decided_by = auth.uid()
    WHERE id = p_claim_id;
  END IF;

  INSERT INTO platform.outbox (event_type, payload)
  VALUES ('assessment.extenuating.' || p_decision::text, jsonb_build_object(
    'claim_id', p_claim_id, 'student_id', v_claim.student_id,
    'makeup_instance_id', v_instance
  ));

  PERFORM core.audit('EXTENUATING_CLAIM_DECIDED', 'assessment.extenuating_claims', p_claim_id, NULL,
    jsonb_build_object('decision', p_decision, 'makeup_instance_id', v_instance));
END;
$$;

CREATE OR REPLACE FUNCTION assessment.declare_incident(
  p_starts_at timestamptz,
  p_ends_at timestamptz,
  p_affected_slot_ids uuid[],
  p_declared_by_sys uuid,
  p_declared_by_eo uuid,
  p_remedy text DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_id uuid;
  v_minutes numeric;
  v_instance record;
BEGIN
  IF auth.uid() IS NOT NULL
     AND NOT (core.has_role('SystemAdmin') OR core.has_role('ExaminationOfficer') OR core.has_role('AcademicDirector')) THEN
    RAISE EXCEPTION 'Not allowed to declare an incident' USING ERRCODE = 'insufficient_privilege';
  END IF;
  IF NOT assessment.user_has_role(p_declared_by_sys, 'SystemAdmin') THEN
    RAISE EXCEPTION 'The System Admin must declare the incident'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_incident_sys';
  END IF;
  IF NOT assessment.user_has_role(p_declared_by_eo, 'ExaminationOfficer') THEN
    RAISE EXCEPTION 'The Examination Officer must declare the incident'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_incident_eo';
  END IF;

  v_minutes := EXTRACT(EPOCH FROM (p_ends_at - p_starts_at)) / 60;
  IF v_minutes <= assessment.setting_numeric('assessment.incident.threshold_min', 15) THEN
    RAISE EXCEPTION 'A platform failure must exceed % minutes', assessment.setting_numeric('assessment.incident.threshold_min', 15)
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_incident_duration';
  END IF;

  INSERT INTO assessment.incidents (
    kind, declared_by_sys, declared_by_eo, starts_at, ends_at, affected_slot_ids, remedy
  ) VALUES (
    'platform_failure', p_declared_by_sys, p_declared_by_eo, p_starts_at, p_ends_at, p_affected_slot_ids, p_remedy
  ) RETURNING id INTO v_id;

  FOR v_instance IN
    SELECT * FROM assessment.exam_instances
    WHERE slot_id = ANY (p_affected_slot_ids) AND status = 'active'
  LOOP
    UPDATE assessment.exam_instances
    SET ends_at = ends_at + (p_ends_at - p_starts_at)
    WHERE id = v_instance.id;

    INSERT INTO platform.outbox (event_type, payload)
    VALUES ('assessment.incident.extension', jsonb_build_object(
      'incident_id', v_id, 'instance_id', v_instance.id, 'student_id', v_instance.student_id,
      'extension_minutes', v_minutes
    ));
  END LOOP;

  INSERT INTO platform.outbox (event_type, payload)
  VALUES ('assessment.incident.declared', jsonb_build_object(
    'incident_id', v_id, 'affected_slot_ids', p_affected_slot_ids, 'remedy', p_remedy
  ));

  PERFORM core.audit('EXAM_INCIDENT_DECLARED', 'assessment.incidents', v_id, NULL,
    jsonb_build_object('affected_slot_ids', p_affected_slot_ids, 'minutes', v_minutes));

  RETURN v_id;
END;
$$;

-- ============================================================
-- CONDUCT AND MALPRACTICE (D79, D62)
-- ============================================================
CREATE OR REPLACE FUNCTION assessment.open_conduct_case(
  p_subject_id uuid,
  p_kind assessment.conduct_kind,
  p_evidence_file text DEFAULT NULL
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
     AND NOT (core.has_role('ExaminationOfficer') OR core.has_role('ProgrammeLead') OR core.has_role('AcademicDirector')) THEN
    RAISE EXCEPTION 'Not allowed to open a conduct case' USING ERRCODE = 'insufficient_privilege';
  END IF;

  INSERT INTO assessment.conduct_cases (subject_id, kind, opened_by, evidence_file)
  VALUES (p_subject_id, p_kind, auth.uid(), p_evidence_file)
  RETURNING id INTO v_id;

  PERFORM core.audit('CONDUCT_CASE_OPENED', 'assessment.conduct_cases', v_id, NULL,
    jsonb_build_object('subject_id', p_subject_id, 'kind', p_kind));

  RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION assessment.record_pl_opinion(
  p_case_id uuid,
  p_opinion text
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_case assessment.conduct_cases;
BEGIN
  IF auth.uid() IS NOT NULL AND NOT core.has_role('ProgrammeLead') THEN
    RAISE EXCEPTION 'Only a Programme Lead can give an academic opinion'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  SELECT * INTO v_case FROM assessment.conduct_cases WHERE id = p_case_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Conduct case % not found', p_case_id USING ERRCODE = 'no_data_found';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM assessment.moderation_samples s
    JOIN assessment.milestone_submissions sub ON sub.id = s.submission_id
    WHERE s.moderator_id = auth.uid() AND sub.student_id = v_case.subject_id
  ) THEN
    RAISE EXCEPTION 'The Programme Lead cannot give an opinion on work they moderated'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_pl_opinion_recusal';
  END IF;

  UPDATE assessment.conduct_cases
  SET pl_opinion_by = auth.uid(), pl_opinion = p_opinion, status = 'pl_opinion'
  WHERE id = p_case_id;

  PERFORM core.audit('CONDUCT_PL_OPINION', 'assessment.conduct_cases', p_case_id, NULL,
    jsonb_build_object('opinion', p_opinion));
END;
$$;

CREATE OR REPLACE FUNCTION assessment.decide_conduct_case(
  p_case_id uuid,
  p_sanction text,
  p_decided_by uuid DEFAULT NULL
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_case assessment.conduct_cases;
BEGIN
  SELECT * INTO v_case FROM assessment.conduct_cases WHERE id = p_case_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Conduct case % not found', p_case_id USING ERRCODE = 'no_data_found';
  END IF;

  IF p_sanction = 'expulsion' THEN
    IF p_decided_by IS DISTINCT FROM auth.uid()
       OR NOT assessment.user_has_role(auth.uid(), 'AcademicDirector') THEN
      RAISE EXCEPTION 'Expulsion requires the Academic Director personal decision'
        USING ERRCODE = 'insufficient_privilege';
    END IF;
  ELSE
    IF auth.uid() IS NOT NULL
       AND NOT (core.is_panel_member(v_case.panel_id) OR core.has_role('AcademicDirector')) THEN
      RAISE EXCEPTION 'Only the panel or Academic Director can decide this case'
        USING ERRCODE = 'insufficient_privilege';
    END IF;
  END IF;

  UPDATE assessment.conduct_cases
  SET sanction = p_sanction, decided_at = now(), status = 'decided'
  WHERE id = p_case_id;

  PERFORM core.audit('CONDUCT_CASE_DECIDED', 'assessment.conduct_cases', p_case_id, NULL,
    jsonb_build_object('sanction', p_sanction));
END;
$$;

-- ============================================================
-- TRIGGERS
-- ============================================================
CREATE OR REPLACE FUNCTION assessment.touch_updated_at()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  NEW.updated_at := now();
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS touch_assessment_questions ON assessment.questions;
CREATE TRIGGER touch_assessment_questions
  BEFORE UPDATE ON assessment.questions
  FOR EACH ROW EXECUTE FUNCTION assessment.touch_updated_at();
DROP TRIGGER IF EXISTS touch_assessment_assessments ON assessment.assessments;
CREATE TRIGGER touch_assessment_assessments
  BEFORE UPDATE ON assessment.assessments
  FOR EACH ROW EXECUTE FUNCTION assessment.touch_updated_at();
DROP TRIGGER IF EXISTS touch_assessment_mark_lists ON assessment.mark_lists;
CREATE TRIGGER touch_assessment_mark_lists
  BEFORE UPDATE ON assessment.mark_lists
  FOR EACH ROW EXECUTE FUNCTION assessment.touch_updated_at();
DROP TRIGGER IF EXISTS touch_assessment_level_results ON assessment.level_results;
CREATE TRIGGER touch_assessment_level_results
  BEFORE UPDATE ON assessment.level_results
  FOR EACH ROW EXECUTE FUNCTION assessment.touch_updated_at();
DROP TRIGGER IF EXISTS touch_assessment_gradebook_entries ON assessment.gradebook_entries;
CREATE TRIGGER touch_assessment_gradebook_entries
  BEFORE UPDATE ON assessment.gradebook_entries
  FOR EACH ROW EXECUTE FUNCTION assessment.touch_updated_at();

DROP TRIGGER IF EXISTS audit_assessment_questions ON assessment.questions;
CREATE TRIGGER audit_assessment_questions
  AFTER INSERT OR UPDATE OR DELETE ON assessment.questions
  FOR EACH ROW EXECUTE FUNCTION core.audit_trigger();
DROP TRIGGER IF EXISTS audit_assessment_assessments ON assessment.assessments;
CREATE TRIGGER audit_assessment_assessments
  AFTER INSERT OR UPDATE OR DELETE ON assessment.assessments
  FOR EACH ROW EXECUTE FUNCTION core.audit_trigger();
DROP TRIGGER IF EXISTS audit_assessment_marks ON assessment.marks;
CREATE TRIGGER audit_assessment_marks
  AFTER INSERT OR UPDATE OR DELETE ON assessment.marks
  FOR EACH ROW EXECUTE FUNCTION core.audit_trigger();
DROP TRIGGER IF EXISTS audit_assessment_mark_lists ON assessment.mark_lists;
CREATE TRIGGER audit_assessment_mark_lists
  AFTER INSERT OR UPDATE OR DELETE ON assessment.mark_lists
  FOR EACH ROW EXECUTE FUNCTION core.audit_trigger();
DROP TRIGGER IF EXISTS audit_assessment_level_results ON assessment.level_results;
CREATE TRIGGER audit_assessment_level_results
  AFTER INSERT OR UPDATE OR DELETE ON assessment.level_results
  FOR EACH ROW EXECUTE FUNCTION core.audit_trigger();
DROP TRIGGER IF EXISTS audit_assessment_conduct_cases ON assessment.conduct_cases;
CREATE TRIGGER audit_assessment_conduct_cases
  AFTER INSERT OR UPDATE OR DELETE ON assessment.conduct_cases
  FOR EACH ROW EXECUTE FUNCTION core.audit_trigger();
DROP TRIGGER IF EXISTS audit_assessment_extenuating_claims ON assessment.extenuating_claims;
CREATE TRIGGER audit_assessment_extenuating_claims
  AFTER INSERT OR UPDATE OR DELETE ON assessment.extenuating_claims
  FOR EACH ROW EXECUTE FUNCTION core.audit_trigger();
DROP TRIGGER IF EXISTS audit_assessment_incidents ON assessment.incidents;
CREATE TRIGGER audit_assessment_incidents
  AFTER INSERT OR UPDATE OR DELETE ON assessment.incidents
  FOR EACH ROW EXECUTE FUNCTION core.audit_trigger();
DROP TRIGGER IF EXISTS audit_assessment_accommodations ON assessment.accommodations;
CREATE TRIGGER audit_assessment_accommodations
  AFTER INSERT OR UPDATE OR DELETE ON assessment.accommodations
  FOR EACH ROW EXECUTE FUNCTION core.audit_trigger();

-- ============================================================
-- ROW LEVEL SECURITY
-- ============================================================
ALTER TABLE assessment.questions ENABLE ROW LEVEL SECURITY;
ALTER TABLE assessment.assessments ENABLE ROW LEVEL SECURITY;
ALTER TABLE assessment.blueprints ENABLE ROW LEVEL SECURITY;
ALTER TABLE assessment.assessment_slots ENABLE ROW LEVEL SECURITY;
ALTER TABLE assessment.exam_instances ENABLE ROW LEVEL SECURITY;
ALTER TABLE assessment.exam_answers ENABLE ROW LEVEL SECURITY;
ALTER TABLE assessment.proctor_events ENABLE ROW LEVEL SECURITY;
ALTER TABLE assessment.proctor_evidence ENABLE ROW LEVEL SECURITY;
ALTER TABLE assessment.exam_recordings ENABLE ROW LEVEL SECURITY;
ALTER TABLE assessment.identity_checks ENABLE ROW LEVEL SECURITY;
ALTER TABLE assessment.consent_checks ENABLE ROW LEVEL SECURITY;
ALTER TABLE assessment.accommodations ENABLE ROW LEVEL SECURITY;
ALTER TABLE assessment.bank_access_log ENABLE ROW LEVEL SECURITY;
ALTER TABLE assessment.instance_access_log ENABLE ROW LEVEL SECURITY;
ALTER TABLE assessment.projects ENABLE ROW LEVEL SECURITY;
ALTER TABLE assessment.milestone_submissions ENABLE ROW LEVEL SECURITY;
ALTER TABLE assessment.similarity_reports ENABLE ROW LEVEL SECURITY;
ALTER TABLE assessment.ai_detection_scores ENABLE ROW LEVEL SECURITY;
ALTER TABLE assessment.marks ENABLE ROW LEVEL SECURITY;
ALTER TABLE assessment.moderation_samples ENABLE ROW LEVEL SECURITY;
ALTER TABLE assessment.moderator_assignments ENABLE ROW LEVEL SECURITY;
ALTER TABLE assessment.mark_lists ENABLE ROW LEVEL SECURITY;
ALTER TABLE assessment.gradebook_entries ENABLE ROW LEVEL SECURITY;
ALTER TABLE assessment.level_results ENABLE ROW LEVEL SECURITY;
ALTER TABLE assessment.remark_requests ENABLE ROW LEVEL SECURITY;
ALTER TABLE assessment.supplementary_cases ENABLE ROW LEVEL SECURITY;
ALTER TABLE assessment.extenuating_claims ENABLE ROW LEVEL SECURITY;
ALTER TABLE assessment.incidents ENABLE ROW LEVEL SECURITY;
ALTER TABLE assessment.conduct_cases ENABLE ROW LEVEL SECURITY;
ALTER TABLE assessment.item_analysis ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS questions_eo_read ON assessment.questions;
CREATE POLICY questions_eo_read ON assessment.questions
  FOR SELECT TO authenticated
  USING (core.has_role('ExaminationOfficer') OR core.has_role('AcademicDirector')
         OR core.has_role('CurriculumQualityLead'));
DROP POLICY IF EXISTS questions_eo_write ON assessment.questions;
CREATE POLICY questions_eo_write ON assessment.questions
  FOR ALL TO authenticated
  USING (core.has_role('ExaminationOfficer') OR core.has_role('AcademicDirector')
         OR core.has_role('CurriculumQualityLead'))
  WITH CHECK (core.has_role('ExaminationOfficer') OR core.has_role('AcademicDirector')
         OR core.has_role('CurriculumQualityLead'));

DROP POLICY IF EXISTS assessments_staff_read ON assessment.assessments;
CREATE POLICY assessments_staff_read ON assessment.assessments
  FOR SELECT TO authenticated
  USING (core.has_role('ExaminationOfficer') OR core.has_role('AcademicDirector')
         OR core.has_role('ProgrammeLead') OR core.has_role('CurriculumQualityLead'));
DROP POLICY IF EXISTS assessments_eo_write ON assessment.assessments;
CREATE POLICY assessments_eo_write ON assessment.assessments
  FOR ALL TO authenticated
  USING (core.has_role('ExaminationOfficer') OR core.has_role('AcademicDirector'))
  WITH CHECK (core.has_role('ExaminationOfficer') OR core.has_role('AcademicDirector'));

DROP POLICY IF EXISTS blueprints_staff_read ON assessment.blueprints;
CREATE POLICY blueprints_staff_read ON assessment.blueprints
  FOR SELECT TO authenticated
  USING (core.has_role('ExaminationOfficer') OR core.has_role('AcademicDirector')
         OR core.has_role('CurriculumQualityLead'));
DROP POLICY IF EXISTS blueprints_eo_write ON assessment.blueprints;
CREATE POLICY blueprints_eo_write ON assessment.blueprints
  FOR ALL TO authenticated
  USING (core.has_role('ExaminationOfficer') OR core.has_role('AcademicDirector'))
  WITH CHECK (core.has_role('ExaminationOfficer') OR core.has_role('AcademicDirector'));

DROP POLICY IF EXISTS assessment_slots_student_read ON assessment.assessment_slots;
CREATE POLICY assessment_slots_student_read ON assessment.assessment_slots
  FOR SELECT TO authenticated
  USING (assessment.student_has_assessment_access(auth.uid(), assessment_id));
DROP POLICY IF EXISTS assessment_slots_staff_read ON assessment.assessment_slots;
CREATE POLICY assessment_slots_staff_read ON assessment.assessment_slots
  FOR SELECT TO authenticated
  USING (core.has_role('ExaminationOfficer') OR core.has_role('AcademicDirector')
         OR core.has_role('ProgrammeLead') OR core.has_role('Registrar'));
DROP POLICY IF EXISTS assessment_slots_eo_write ON assessment.assessment_slots;
CREATE POLICY assessment_slots_eo_write ON assessment.assessment_slots
  FOR ALL TO authenticated
  USING (core.has_role('ExaminationOfficer') OR core.has_role('AcademicDirector'))
  WITH CHECK (core.has_role('ExaminationOfficer') OR core.has_role('AcademicDirector'));

DROP POLICY IF EXISTS exam_instances_eo_read ON assessment.exam_instances;
CREATE POLICY exam_instances_eo_read ON assessment.exam_instances
  FOR SELECT TO authenticated
  USING (core.has_role('ExaminationOfficer') OR core.has_role('AcademicDirector'));
DROP POLICY IF EXISTS exam_instances_eo_write ON assessment.exam_instances;
CREATE POLICY exam_instances_eo_write ON assessment.exam_instances
  FOR ALL TO authenticated
  USING (core.has_role('ExaminationOfficer') OR core.has_role('AcademicDirector'))
  WITH CHECK (core.has_role('ExaminationOfficer') OR core.has_role('AcademicDirector'));

DROP POLICY IF EXISTS exam_answers_eo_read ON assessment.exam_answers;
CREATE POLICY exam_answers_eo_read ON assessment.exam_answers
  FOR SELECT TO authenticated
  USING (core.has_role('ExaminationOfficer') OR core.has_role('AcademicDirector'));
DROP POLICY IF EXISTS exam_answers_eo_write ON assessment.exam_answers;
CREATE POLICY exam_answers_eo_write ON assessment.exam_answers
  FOR ALL TO authenticated
  USING (core.has_role('ExaminationOfficer') OR core.has_role('AcademicDirector'))
  WITH CHECK (core.has_role('ExaminationOfficer') OR core.has_role('AcademicDirector'));

DROP POLICY IF EXISTS proctor_events_eo_read ON assessment.proctor_events;
CREATE POLICY proctor_events_eo_read ON assessment.proctor_events
  FOR SELECT TO authenticated
  USING (core.has_role('ExaminationOfficer') OR core.has_role('AcademicDirector'));
DROP POLICY IF EXISTS proctor_evidence_eo_read ON assessment.proctor_evidence;
CREATE POLICY proctor_evidence_eo_read ON assessment.proctor_evidence
  FOR SELECT TO authenticated
  USING (core.has_role('ExaminationOfficer') OR core.has_role('AcademicDirector'));
DROP POLICY IF EXISTS exam_recordings_eo_read ON assessment.exam_recordings;
CREATE POLICY exam_recordings_eo_read ON assessment.exam_recordings
  FOR SELECT TO authenticated
  USING (core.has_role('ExaminationOfficer') OR core.has_role('AcademicDirector'));

DROP POLICY IF EXISTS identity_checks_eo_read ON assessment.identity_checks;
CREATE POLICY identity_checks_eo_read ON assessment.identity_checks
  FOR SELECT TO authenticated
  USING (core.has_role('ExaminationOfficer') OR core.has_role('AcademicDirector'));
DROP POLICY IF EXISTS consent_checks_eo_read ON assessment.consent_checks;
CREATE POLICY consent_checks_eo_read ON assessment.consent_checks
  FOR SELECT TO authenticated
  USING (core.has_role('ExaminationOfficer') OR core.has_role('AcademicDirector'));
DROP POLICY IF EXISTS bank_access_log_staff_read ON assessment.bank_access_log;
CREATE POLICY bank_access_log_staff_read ON assessment.bank_access_log
  FOR SELECT TO authenticated
  USING (core.has_role('ExaminationOfficer') OR core.has_role('AcademicDirector')
         OR core.has_role('DataProtectionOfficer'));
DROP POLICY IF EXISTS instance_access_log_staff_read ON assessment.instance_access_log;
CREATE POLICY instance_access_log_staff_read ON assessment.instance_access_log
  FOR SELECT TO authenticated
  USING (core.has_role('ExaminationOfficer') OR core.has_role('AcademicDirector')
         OR core.has_role('DataProtectionOfficer'));

DROP POLICY IF EXISTS accommodations_self_read ON assessment.accommodations;
CREATE POLICY accommodations_self_read ON assessment.accommodations
  FOR SELECT TO authenticated USING (student_id = auth.uid());
DROP POLICY IF EXISTS accommodations_staff_read ON assessment.accommodations;
CREATE POLICY accommodations_staff_read ON assessment.accommodations
  FOR SELECT TO authenticated
  USING (core.has_role('ExaminationOfficer') OR core.has_role('AcademicDirector') OR core.has_role('ProgrammeLead'));
DROP POLICY IF EXISTS accommodations_staff_write ON assessment.accommodations;
CREATE POLICY accommodations_staff_write ON assessment.accommodations
  FOR ALL TO authenticated
  USING (core.has_role('ExaminationOfficer') OR core.has_role('AcademicDirector'))
  WITH CHECK (core.has_role('ExaminationOfficer') OR core.has_role('AcademicDirector'));

DROP POLICY IF EXISTS projects_student_read ON assessment.projects;
CREATE POLICY projects_student_read ON assessment.projects
  FOR SELECT TO authenticated
  USING (delivery.student_has_run_access(auth.uid(), level_run_id));
DROP POLICY IF EXISTS projects_staff_read ON assessment.projects;
CREATE POLICY projects_staff_read ON assessment.projects
  FOR SELECT TO authenticated
  USING (delivery.can_read_run(auth.uid(), level_run_id));
DROP POLICY IF EXISTS projects_staff_write ON assessment.projects;
CREATE POLICY projects_staff_write ON assessment.projects
  FOR ALL TO authenticated
  USING (core.has_role('ProgrammeLead') OR core.has_role('AcademicDirector')
         OR delivery.assigned_to_run(auth.uid(), level_run_id))
  WITH CHECK (core.has_role('ProgrammeLead') OR core.has_role('AcademicDirector')
         OR delivery.assigned_to_run(auth.uid(), level_run_id));

DROP POLICY IF EXISTS milestone_submissions_self ON assessment.milestone_submissions;
CREATE POLICY milestone_submissions_self ON assessment.milestone_submissions
  FOR ALL TO authenticated
  USING (student_id = auth.uid())
  WITH CHECK (student_id = auth.uid());
DROP POLICY IF EXISTS milestone_submissions_staff_read ON assessment.milestone_submissions;
CREATE POLICY milestone_submissions_staff_read ON assessment.milestone_submissions
  FOR SELECT TO authenticated
  USING (EXISTS (
    SELECT 1 FROM assessment.projects p
    WHERE p.id = project_id
      AND (delivery.can_read_run(auth.uid(), p.level_run_id)
           OR core.has_role('ProgrammeLead') OR core.has_role('AcademicDirector'))
  ));

DROP POLICY IF EXISTS similarity_reports_staff_read ON assessment.similarity_reports;
CREATE POLICY similarity_reports_staff_read ON assessment.similarity_reports
  FOR SELECT TO authenticated
  USING (core.has_role('Instructor') OR core.has_role('ExaminationOfficer')
         OR core.has_role('ProgrammeLead') OR core.has_role('AcademicDirector'));
DROP POLICY IF EXISTS ai_detection_staff_read ON assessment.ai_detection_scores;
CREATE POLICY ai_detection_staff_read ON assessment.ai_detection_scores
  FOR SELECT TO authenticated
  USING (core.has_role('Instructor') OR core.has_role('ExaminationOfficer')
         OR core.has_role('ProgrammeLead') OR core.has_role('AcademicDirector'));

DROP POLICY IF EXISTS marks_self_read ON assessment.marks;
CREATE POLICY marks_self_read ON assessment.marks
  FOR SELECT TO authenticated USING (student_id = auth.uid());
DROP POLICY IF EXISTS marks_staff_read ON assessment.marks;
CREATE POLICY marks_staff_read ON assessment.marks
  FOR SELECT TO authenticated
  USING (core.has_role('ProgrammeLead') OR core.has_role('ExaminationOfficer')
         OR core.has_role('AcademicDirector') OR core.has_role('Registrar')
         OR assessment.is_assigned_marker(auth.uid(), level_run_id, course_id, section_id));

DROP POLICY IF EXISTS moderation_samples_staff_read ON assessment.moderation_samples;
CREATE POLICY moderation_samples_staff_read ON assessment.moderation_samples
  FOR SELECT TO authenticated
  USING (core.has_role('ProgrammeLead') OR core.has_role('ExaminationOfficer')
         OR core.has_role('AcademicDirector')
         OR EXISTS (
           SELECT 1 FROM assessment.moderator_assignments ma
           WHERE ma.level_run_id = moderation_samples.level_run_id
             AND COALESCE(ma.section_id, '00000000-0000-0000-0000-000000000000'::uuid)
                 = COALESCE(moderation_samples.section_id, '00000000-0000-0000-0000-000000000000'::uuid)
             AND ma.moderator_id = auth.uid()
         ));
DROP POLICY IF EXISTS moderator_assignments_self_read ON assessment.moderator_assignments;
CREATE POLICY moderator_assignments_self_read ON assessment.moderator_assignments
  FOR SELECT TO authenticated USING (moderator_id = auth.uid());
DROP POLICY IF EXISTS moderator_assignments_staff_read ON assessment.moderator_assignments;
CREATE POLICY moderator_assignments_staff_read ON assessment.moderator_assignments
  FOR SELECT TO authenticated
  USING (core.has_role('ProgrammeLead') OR core.has_role('AcademicDirector'));

DROP POLICY IF EXISTS mark_lists_staff_read ON assessment.mark_lists;
CREATE POLICY mark_lists_staff_read ON assessment.mark_lists
  FOR SELECT TO authenticated
  USING (core.has_role('ProgrammeLead') OR core.has_role('ExaminationOfficer')
         OR core.has_role('Registrar') OR core.has_role('AcademicDirector'));

DROP POLICY IF EXISTS gradebook_self_read ON assessment.gradebook_entries;
CREATE POLICY gradebook_self_read ON assessment.gradebook_entries
  FOR SELECT TO authenticated USING (student_id = auth.uid());
DROP POLICY IF EXISTS gradebook_staff_read ON assessment.gradebook_entries;
CREATE POLICY gradebook_staff_read ON assessment.gradebook_entries
  FOR SELECT TO authenticated
  USING (core.has_role('ProgrammeLead') OR core.has_role('ExaminationOfficer')
         OR core.has_role('Registrar') OR core.has_role('AcademicDirector')
         OR assessment.is_assigned_marker(auth.uid(), level_run_id, course_id, NULL));

DROP POLICY IF EXISTS level_results_self_read ON assessment.level_results;
CREATE POLICY level_results_self_read ON assessment.level_results
  FOR SELECT TO authenticated USING (student_id = auth.uid());
DROP POLICY IF EXISTS level_results_staff_read ON assessment.level_results;
CREATE POLICY level_results_staff_read ON assessment.level_results
  FOR SELECT TO authenticated
  USING (core.has_role('ProgrammeLead') OR core.has_role('ExaminationOfficer')
         OR core.has_role('Registrar') OR core.has_role('AcademicDirector'));

DROP POLICY IF EXISTS remark_requests_self_read ON assessment.remark_requests;
CREATE POLICY remark_requests_self_read ON assessment.remark_requests
  FOR SELECT TO authenticated USING (student_id = auth.uid());
DROP POLICY IF EXISTS remark_requests_staff_read ON assessment.remark_requests;
CREATE POLICY remark_requests_staff_read ON assessment.remark_requests
  FOR SELECT TO authenticated
  USING (core.has_role('ProgrammeLead') OR core.has_role('ExaminationOfficer')
         OR core.has_role('AcademicDirector'));

DROP POLICY IF EXISTS supplementary_cases_self_read ON assessment.supplementary_cases;
CREATE POLICY supplementary_cases_self_read ON assessment.supplementary_cases
  FOR SELECT TO authenticated USING (student_id = auth.uid());
DROP POLICY IF EXISTS supplementary_cases_staff_read ON assessment.supplementary_cases;
CREATE POLICY supplementary_cases_staff_read ON assessment.supplementary_cases
  FOR SELECT TO authenticated
  USING (core.has_role('ProgrammeLead') OR core.has_role('ExaminationOfficer')
         OR core.has_role('AcademicDirector'));

DROP POLICY IF EXISTS extenuating_claims_self_read ON assessment.extenuating_claims;
CREATE POLICY extenuating_claims_self_read ON assessment.extenuating_claims
  FOR SELECT TO authenticated USING (student_id = auth.uid());
DROP POLICY IF EXISTS extenuating_claims_staff_read ON assessment.extenuating_claims;
CREATE POLICY extenuating_claims_staff_read ON assessment.extenuating_claims
  FOR SELECT TO authenticated
  USING (core.has_role('ExaminationOfficer') OR core.has_role('AcademicDirector')
         OR core.has_role('Support') OR core.has_role('ProgrammeLead'));

DROP POLICY IF EXISTS incidents_staff_read ON assessment.incidents;
CREATE POLICY incidents_staff_read ON assessment.incidents
  FOR SELECT TO authenticated
  USING (core.has_role('ExaminationOfficer') OR core.has_role('AcademicDirector')
         OR core.has_role('SystemAdmin'));

DROP POLICY IF EXISTS conduct_cases_subject_read ON assessment.conduct_cases;
CREATE POLICY conduct_cases_subject_read ON assessment.conduct_cases
  FOR SELECT TO authenticated USING (subject_id = auth.uid());
DROP POLICY IF EXISTS conduct_cases_staff_read ON assessment.conduct_cases;
CREATE POLICY conduct_cases_staff_read ON assessment.conduct_cases
  FOR SELECT TO authenticated
  USING (core.has_role('ExaminationOfficer') OR core.has_role('ProgrammeLead')
         OR core.has_role('AcademicDirector') OR core.is_panel_member(panel_id));

DROP POLICY IF EXISTS item_analysis_staff_read ON assessment.item_analysis;
CREATE POLICY item_analysis_staff_read ON assessment.item_analysis
  FOR SELECT TO authenticated
  USING (core.has_role('ExaminationOfficer') OR core.has_role('AcademicDirector')
         OR core.has_role('CurriculumQualityLead'));

-- ============================================================
-- GRANTS
-- ============================================================
GRANT USAGE ON SCHEMA assessment TO authenticated, service_role;
GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA assessment TO authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA assessment TO service_role;
GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA assessment TO authenticated, service_role;

-- ============================================================
-- EXPORT REGISTRY (D84 / K)
-- ============================================================
INSERT INTO platform.export_registry (table_schema, table_name, person_column, category) VALUES
  ('assessment', 'questions', 'author_id', 'staff'),
  ('assessment', 'exam_instances', 'student_id', 'student'),
  ('assessment', 'identity_checks', 'student_id', 'student'),
  ('assessment', 'consent_checks', 'student_id', 'student'),
  ('assessment', 'accommodations', 'student_id', 'student'),
  ('assessment', 'bank_access_log', 'accessed_by', 'staff'),
  ('assessment', 'instance_access_log', 'accessed_by', 'staff'),
  ('assessment', 'milestone_submissions', 'student_id', 'student'),
  ('assessment', 'marks', 'student_id', 'student'),
  ('assessment', 'moderator_assignments', 'moderator_id', 'staff'),
  ('assessment', 'gradebook_entries', 'student_id', 'student'),
  ('assessment', 'level_results', 'student_id', 'student'),
  ('assessment', 'remark_requests', 'student_id', 'student'),
  ('assessment', 'supplementary_cases', 'student_id', 'student'),
  ('assessment', 'extenuating_claims', 'student_id', 'student'),
  ('assessment', 'conduct_cases', 'subject_id', 'student')
ON CONFLICT (table_schema, table_name) DO NOTHING;

-- ============================================================
-- RETENTION REGISTRY (D60 / K)
-- ============================================================
INSERT INTO platform.retention_schedule (table_schema, table_name, date_column, period_days, review_date) VALUES
  ('assessment', 'exam_answers', 'saved_at', 730, '2027-11-27'),
  ('assessment', 'proctor_events', 'created_at', 730, '2027-11-27'),
  ('assessment', 'proctor_evidence', 'created_at', 180, '2027-11-27'),
  ('assessment', 'identity_checks', 'created_at', 730, '2027-11-27'),
  ('assessment', 'milestone_submissions', 'created_at', 730, '2027-11-27'),
  ('assessment', 'similarity_reports', 'created_at', 730, '2027-11-27'),
  ('assessment', 'marks', 'created_at', 2190, '2027-11-27'),
  ('assessment', 'gradebook_entries', 'created_at', 2190, '2027-11-27'),
  ('assessment', 'level_results', 'created_at', 2190, '2027-11-27'),
  ('assessment', 'remark_requests', 'created_at', 2190, '2027-11-27'),
  ('assessment', 'supplementary_cases', 'created_at', 2190, '2027-11-27'),
  ('assessment', 'extenuating_claims', 'created_at', 730, '2027-11-27'),
  ('assessment', 'incidents', 'created_at', 730, '2027-11-27'),
  ('assessment', 'bank_access_log', 'accessed_at', 730, '2027-11-27'),
  ('assessment', 'instance_access_log', 'accessed_at', 730, '2027-11-27'),
  ('assessment', 'conduct_cases', 'created_at', 2190, '2027-11-27')
ON CONFLICT (table_schema, table_name) DO NOTHING;

-- ============================================================
-- API VIEWS (the only browser-facing surface)
-- ============================================================
CREATE OR REPLACE VIEW api.my_results WITH (security_invoker = true) AS
SELECT id, level_run_id, tests_pct, project, exam, total, band, result,
       published_at, final_at
FROM assessment.level_results
WHERE student_id = auth.uid();

CREATE OR REPLACE VIEW api.my_marks WITH (security_invoker = true) AS
SELECT id, level_run_id, course_id, component, score, marked_at
FROM assessment.marks
WHERE student_id = auth.uid();

CREATE OR REPLACE VIEW api.my_accommodations WITH (security_invoker = true) AS
SELECT id, kind, value, valid_from, valid_to
FROM assessment.accommodations
WHERE student_id = auth.uid();

CREATE OR REPLACE VIEW api.my_milestone_submissions WITH (security_invoker = true) AS
SELECT id, project_id, milestone, submitted_at, file_path, extension_used, ai_declaration
FROM assessment.milestone_submissions
WHERE student_id = auth.uid();

CREATE OR REPLACE VIEW api.my_extenuating_claims WITH (security_invoker = true) AS
SELECT id, assessment_id, reason, filed_at, decision, makeup_instance_id
FROM assessment.extenuating_claims
WHERE student_id = auth.uid();

CREATE OR REPLACE VIEW api.my_conduct_cases WITH (security_invoker = true) AS
SELECT id, kind, status, sanction, decided_at, created_at
FROM assessment.conduct_cases
WHERE subject_id = auth.uid();

CREATE OR REPLACE VIEW api.my_remark_requests WITH (security_invoker = true) AS
SELECT id, level_result_id, requested_at, status, second_mark, agreed, decided_at
FROM assessment.remark_requests
WHERE student_id = auth.uid();

CREATE OR REPLACE VIEW api.my_supplementary_cases WITH (security_invoker = true) AS
SELECT id, level_result_id, requested_at, status, resubmission_score, capped_score, decided_at
FROM assessment.supplementary_cases
WHERE student_id = auth.uid();

CREATE OR REPLACE VIEW api.exam_schedule WITH (security_invoker = true) AS
SELECT a.id AS assessment_id, a.kind, a.course_id, a.duration_min,
       s.id AS slot_id, s.starts_at, s.ends_at, s.capacity, s.status AS slot_status
FROM assessment.assessments a
JOIN assessment.assessment_slots s ON s.assessment_id = a.id
WHERE delivery.student_has_run_access(auth.uid(), a.level_run_id)
  AND a.status IN ('scheduled', 'open');

GRANT SELECT ON api.my_results TO authenticated;
GRANT SELECT ON api.my_marks TO authenticated;
GRANT SELECT ON api.my_accommodations TO authenticated;
GRANT SELECT ON api.my_milestone_submissions TO authenticated;
GRANT SELECT ON api.my_extenuating_claims TO authenticated;
GRANT SELECT ON api.my_conduct_cases TO authenticated;
GRANT SELECT ON api.my_remark_requests TO authenticated;
GRANT SELECT ON api.my_supplementary_cases TO authenticated;
GRANT SELECT ON api.exam_schedule TO authenticated;


-- Proctoring is a flag-gated capability; when off no webcam or face capture is requested.
CREATE OR REPLACE FUNCTION assessment.proctoring_enabled()
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT COALESCE((
    SELECT enabled FROM platform.feature_flags
    WHERE key = 'proctoring.enabled'
      AND environment = COALESCE(current_setting('app.environment', true), 'local')
  ), false);
$$;

-- ============================================================
-- MARKING AND MODERATION (D70, D22)
-- ============================================================
CREATE OR REPLACE FUNCTION assessment.assign_marker(
  p_level_run_id uuid,
  p_course_id uuid,
  p_section_id uuid,
  p_marker_id uuid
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
     AND NOT (core.has_role('ProgrammeLead') OR core.has_role('AcademicDirector')) THEN
    RAISE EXCEPTION 'Only the Programme Lead or Academic Director can assign a marker'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM delivery.qualifications q
    WHERE q.user_id = p_marker_id AND q.course_id = p_course_id
      AND q.approved_by_pl IS NOT NULL AND q.approved_by_cql IS NOT NULL
  ) THEN
    RAISE EXCEPTION 'The marker is not qualified for this course'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_marker_qualification';
  END IF;

  IF core.is_recused(p_marker_id, 'section:' || p_section_id::text) THEN
    RAISE EXCEPTION 'A recusal fact blocks this marker'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_marker_recusal';
  END IF;

  SELECT id INTO v_id FROM delivery.assignments
  WHERE user_id = p_marker_id AND role = 'marker'
    AND level_run_id = p_level_run_id AND course_id = p_course_id
    AND COALESCE(section_id, '00000000-0000-0000-0000-000000000000'::uuid)
        = COALESCE(p_section_id, '00000000-0000-0000-0000-000000000000'::uuid)
  LIMIT 1;

  IF v_id IS NULL THEN
    INSERT INTO delivery.assignments (
      user_id, role, level_run_id, course_id, section_id, status,
      proposed_by, finance_approved_by, finance_approved_at
    ) VALUES (
      p_marker_id, 'marker', p_level_run_id, p_course_id, p_section_id, 'confirmed',
      auth.uid(), auth.uid(), now()
    ) RETURNING id INTO v_id;
  ELSE
    UPDATE delivery.assignments
    SET status = 'confirmed', finance_approved_by = COALESCE(finance_approved_by, auth.uid()),
        finance_approved_at = COALESCE(finance_approved_at, now()), updated_at = now()
    WHERE id = v_id;
  END IF;

  PERFORM core.audit('MARKER_ASSIGNED', 'delivery.assignments', v_id, NULL,
    jsonb_build_object('marker_id', p_marker_id, 'level_run_id', p_level_run_id, 'section_id', p_section_id));

  RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION assessment.assign_moderator(
  p_level_run_id uuid,
  p_section_id uuid,
  p_moderator_id uuid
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
     AND NOT (core.has_role('ProgrammeLead') OR core.has_role('AcademicDirector')) THEN
    RAISE EXCEPTION 'Only the Programme Lead or Academic Director can assign a moderator'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  IF NOT assessment.user_has_role(p_moderator_id, 'AssociateModerator') THEN
    RAISE EXCEPTION 'The moderator does not hold the Associate Moderator role'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_moderator_role';
  END IF;

  IF EXISTS (
    SELECT 1 FROM delivery.assignments a
    WHERE a.user_id = p_moderator_id
      AND a.level_run_id = p_level_run_id
      AND COALESCE(a.section_id, '00000000-0000-0000-0000-000000000000'::uuid)
          = COALESCE(p_section_id, '00000000-0000-0000-0000-000000000000'::uuid)
      AND a.role IN ('instructor', 'mentor')
      AND a.status IN ('accepted', 'confirmed')
  ) THEN
    RAISE EXCEPTION 'An Associate Moderator cannot moderate a cohort they taught or mentored'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_moderator_taught';
  END IF;

  IF EXISTS (
    SELECT 1 FROM assessment.marks m
    WHERE m.marker_id = p_moderator_id
      AND m.level_run_id = p_level_run_id
      AND COALESCE(m.section_id, '00000000-0000-0000-0000-000000000000'::uuid)
          = COALESCE(p_section_id, '00000000-0000-0000-0000-000000000000'::uuid)
  ) THEN
    RAISE EXCEPTION 'The same person cannot mark and moderate a section'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_mark_moderate_split';
  END IF;

  IF core.is_recused(p_moderator_id, 'section:' || p_section_id::text) THEN
    RAISE EXCEPTION 'A recusal fact blocks this moderator'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_moderator_recusal';
  END IF;

  INSERT INTO assessment.moderator_assignments (level_run_id, section_id, moderator_id, assigned_by)
  VALUES (p_level_run_id, p_section_id, p_moderator_id, auth.uid())
  ON CONFLICT (level_run_id, section_id, moderator_id) DO UPDATE
    SET assigned_by = EXCLUDED.assigned_by
  RETURNING id INTO v_id;

  PERFORM core.audit('MODERATOR_ASSIGNED', 'assessment.moderator_assignments', v_id, NULL,
    jsonb_build_object('moderator_id', p_moderator_id, 'section_id', p_section_id));

  RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION assessment.submit_marks(
  p_level_run_id uuid,
  p_course_id uuid,
  p_section_id uuid,
  p_marks jsonb
)
RETURNS int
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_mark jsonb;
  v_student uuid;
  v_component assessment.component_kind;
  v_score numeric;
  v_count int := 0;
  v_family uuid;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = 'insufficient_privilege';
  END IF;

  IF NOT assessment.is_assigned_marker(auth.uid(), p_level_run_id, p_course_id, p_section_id) THEN
    RAISE EXCEPTION 'Marks only come from an assigned marker'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  IF core.is_recused(auth.uid(), 'section:' || p_section_id::text) THEN
    RAISE EXCEPTION 'A recused marker cannot submit marks'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_marker_recusal';
  END IF;

  IF EXISTS (
    SELECT 1 FROM assessment.mark_lists
    WHERE level_run_id = p_level_run_id
      AND status IN ('signed_off', 'compiled', 'published', 'final')
  ) THEN
    RAISE EXCEPTION 'Marking is closed; use a recorded addendum'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_marking_closed';
  END IF;

  IF EXISTS (
    SELECT 1 FROM assessment.moderator_assignments
    WHERE level_run_id = p_level_run_id
      AND COALESCE(section_id, '00000000-0000-0000-0000-000000000000'::uuid)
          = COALESCE(p_section_id, '00000000-0000-0000-0000-000000000000'::uuid)
      AND moderator_id = auth.uid()
  ) OR EXISTS (
    SELECT 1 FROM assessment.moderation_samples
    WHERE level_run_id = p_level_run_id
      AND COALESCE(section_id, '00000000-0000-0000-0000-000000000000'::uuid)
          = COALESCE(p_section_id, '00000000-0000-0000-0000-000000000000'::uuid)
      AND moderator_id = auth.uid()
  ) THEN
    RAISE EXCEPTION 'The same person cannot mark and moderate a section'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_mark_moderate_split';
  END IF;

  SELECT family_id INTO v_family FROM academic.level_runs WHERE id = p_level_run_id;

  FOR v_mark IN SELECT * FROM jsonb_array_elements(p_marks) LOOP
    v_student := (v_mark ->> 'student_id')::uuid;
    v_component := (v_mark ->> 'component')::assessment.component_kind;
    v_score := (v_mark ->> 'score')::numeric;

    IF NOT EXISTS (
      SELECT 1 FROM academic.student_level_progress p
      WHERE p.student_id = v_student AND p.level_run_id = p_level_run_id
        AND p.access IN ('fee_cleared', 'full')
    ) THEN
      RAISE EXCEPTION 'Student % is not on this run', v_student
        USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_mark_student';
    END IF;

    INSERT INTO assessment.marks (
      student_id, level_run_id, course_id, section_id, component, score, marker_id, rubric
    ) VALUES (
      v_student, p_level_run_id, p_course_id, p_section_id, v_component, v_score,
      auth.uid(), COALESCE(v_mark -> 'rubric', '{}'::jsonb)
    )
    ON CONFLICT (student_id, level_run_id, course_id, component) DO UPDATE
      SET score = EXCLUDED.score,
          marker_id = EXCLUDED.marker_id,
          marked_at = now(),
          rubric = EXCLUDED.rubric;

    INSERT INTO assessment.gradebook_entries (
      student_id, level_run_id, course_id, family_id, component, score
    ) VALUES (
      v_student, p_level_run_id, p_course_id, v_family, v_component, v_score
    )
    ON CONFLICT (student_id, level_run_id, course_id, component) DO UPDATE
      SET score = EXCLUDED.score, updated_at = now();

    v_count := v_count + 1;
  END LOOP;

  PERFORM core.audit('MARKS_SUBMITTED', 'assessment.marks', NULL, NULL,
    jsonb_build_object('level_run_id', p_level_run_id, 'section_id', p_section_id,
      'course_id', p_course_id, 'count', v_count));

  RETURN v_count;
END;
$$;

CREATE OR REPLACE FUNCTION assessment.build_moderation_sample(
  p_level_run_id uuid,
  p_section_id uuid
)
RETURNS int
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_total int;
  v_rest int;
  v_random int;
  v_inserted int := 0;
BEGIN
  IF auth.uid() IS NOT NULL
     AND NOT (core.has_role('ProgrammeLead') OR core.has_role('ExaminationOfficer') OR core.has_role('AcademicDirector')) THEN
    RAISE EXCEPTION 'Not allowed to build a moderation sample'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  SELECT COUNT(*) INTO v_total
  FROM assessment.marks
  WHERE level_run_id = p_level_run_id
    AND COALESCE(section_id, '00000000-0000-0000-0000-000000000000'::uuid)
        = COALESCE(p_section_id, '00000000-0000-0000-0000-000000000000'::uuid)
    AND component = 'project';

  IF v_total = 0 THEN
    RAISE EXCEPTION 'No project marks exist for this section' USING ERRCODE = 'no_data_found';
  END IF;

  -- approved: rebuilding a moderation sample replaces its generated rows.
  DELETE FROM assessment.moderation_samples
  WHERE level_run_id = p_level_run_id
    AND COALESCE(section_id, '00000000-0000-0000-0000-000000000000'::uuid)
        = COALESCE(p_section_id, '00000000-0000-0000-0000-000000000000'::uuid)
    AND moderator_id IS NULL
    AND remark IS NULL;

  INSERT INTO assessment.moderation_samples (level_run_id, section_id, mark_id, reason)
  SELECT p_level_run_id, p_section_id, m.id, 'distinction'
  FROM assessment.marks m
  WHERE m.level_run_id = p_level_run_id
    AND COALESCE(m.section_id, '00000000-0000-0000-0000-000000000000'::uuid)
        = COALESCE(p_section_id, '00000000-0000-0000-0000-000000000000'::uuid)
    AND m.component = 'project'
    AND m.score >= assessment.setting_numeric('assessment.band.distinction', 70)
    AND NOT EXISTS (SELECT 1 FROM assessment.moderation_samples s WHERE s.mark_id = m.id);

  INSERT INTO assessment.moderation_samples (level_run_id, section_id, mark_id, reason)
  SELECT p_level_run_id, p_section_id, m.id, 'borderline'
  FROM assessment.marks m
  WHERE m.level_run_id = p_level_run_id
    AND COALESCE(m.section_id, '00000000-0000-0000-0000-000000000000'::uuid)
        = COALESCE(p_section_id, '00000000-0000-0000-0000-000000000000'::uuid)
    AND m.component = 'project'
    AND m.score BETWEEN assessment.setting_numeric('assessment.moderation.borderline_min', 45)
                    AND assessment.setting_numeric('assessment.moderation.borderline_max', 55)
    AND NOT EXISTS (SELECT 1 FROM assessment.moderation_samples s WHERE s.mark_id = m.id);

  INSERT INTO assessment.moderation_samples (level_run_id, section_id, mark_id, reason)
  SELECT p_level_run_id, p_section_id, m.id, 'fail'
  FROM assessment.marks m
  WHERE m.level_run_id = p_level_run_id
    AND COALESCE(m.section_id, '00000000-0000-0000-0000-000000000000'::uuid)
        = COALESCE(p_section_id, '00000000-0000-0000-0000-000000000000'::uuid)
    AND m.component = 'project'
    AND m.score < assessment.setting_numeric('assessment.pass.project', 50)
    AND NOT EXISTS (SELECT 1 FROM assessment.moderation_samples s WHERE s.mark_id = m.id);

  SELECT COUNT(*) INTO v_rest
  FROM assessment.marks m
  WHERE m.level_run_id = p_level_run_id
    AND COALESCE(m.section_id, '00000000-0000-0000-0000-000000000000'::uuid)
        = COALESCE(p_section_id, '00000000-0000-0000-0000-000000000000'::uuid)
    AND m.component = 'project'
    AND NOT EXISTS (SELECT 1 FROM assessment.moderation_samples s WHERE s.mark_id = m.id);

  v_random := GREATEST(
    assessment.setting_int('assessment.moderation.min_sample', 5),
    CEIL(v_rest * assessment.setting_numeric('assessment.moderation.random_pct', 10) / 100)::int
  );

  INSERT INTO assessment.moderation_samples (level_run_id, section_id, mark_id, reason)
  SELECT p_level_run_id, p_section_id, m.id, 'random'
  FROM assessment.marks m
  WHERE m.level_run_id = p_level_run_id
    AND COALESCE(m.section_id, '00000000-0000-0000-0000-000000000000'::uuid)
        = COALESCE(p_section_id, '00000000-0000-0000-0000-000000000000'::uuid)
    AND m.component = 'project'
    AND NOT EXISTS (SELECT 1 FROM assessment.moderation_samples s WHERE s.mark_id = m.id)
  ORDER BY random()
  LIMIT v_random;

  SELECT COUNT(*) INTO v_inserted
  FROM assessment.moderation_samples
  WHERE level_run_id = p_level_run_id
    AND COALESCE(section_id, '00000000-0000-0000-0000-000000000000'::uuid)
        = COALESCE(p_section_id, '00000000-0000-0000-0000-000000000000'::uuid);

  RETURN v_inserted;
END;
$$;

CREATE OR REPLACE FUNCTION assessment.record_moderation(
  p_sample_id uuid,
  p_remark numeric
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_sample assessment.moderation_samples;
  v_mark assessment.marks;
BEGIN
  SELECT * INTO v_sample FROM assessment.moderation_samples WHERE id = p_sample_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Moderation sample % not found', p_sample_id USING ERRCODE = 'no_data_found';
  END IF;
  SELECT * INTO v_mark FROM assessment.marks WHERE id = v_sample.mark_id;

  IF auth.uid() IS NOT NULL
     AND NOT (core.has_role('ProgrammeLead') OR core.has_role('AcademicDirector')
              OR EXISTS (
                SELECT 1 FROM assessment.moderator_assignments ma
                WHERE ma.level_run_id = v_sample.level_run_id
                  AND COALESCE(ma.section_id, '00000000-0000-0000-0000-000000000000'::uuid)
                      = COALESCE(v_sample.section_id, '00000000-0000-0000-0000-000000000000'::uuid)
                  AND ma.moderator_id = auth.uid()
              )) THEN
    RAISE EXCEPTION 'Not allowed to record this moderation'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  UPDATE assessment.moderation_samples
  SET remark = p_remark,
      delta = p_remark - COALESCE(v_mark.score, 0),
      moderator_id = COALESCE(moderator_id, auth.uid())
  WHERE id = p_sample_id;

  PERFORM core.audit('MODERATION_RECORDED', 'assessment.moderation_samples', p_sample_id, NULL,
    jsonb_build_object('remark', p_remark, 'delta', p_remark - COALESCE(v_mark.score, 0)));
END;
$$;

CREATE OR REPLACE FUNCTION assessment.moderation_tolerance_failed(
  p_level_run_id uuid,
  p_section_id uuid
)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT COUNT(*) FILTER (
           WHERE ABS(COALESCE(delta, 0)) > assessment.setting_numeric('assessment.moderation.tolerance', 5)
         ) > COUNT(*) * assessment.setting_numeric('assessment.moderation.tolerance_ratio', 0.2)
  FROM assessment.moderation_samples
  WHERE level_run_id = p_level_run_id
    AND COALESCE(section_id, '00000000-0000-0000-0000-000000000000'::uuid)
        = COALESCE(p_section_id, '00000000-0000-0000-0000-000000000000'::uuid)
    AND delta IS NOT NULL;
$$;

CREATE OR REPLACE FUNCTION assessment.force_full_remark(
  p_level_run_id uuid,
  p_section_id uuid,
  p_marker_id uuid
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_original uuid;
BEGIN
  IF auth.uid() IS NOT NULL
     AND NOT (core.has_role('ProgrammeLead') OR core.has_role('AcademicDirector')) THEN
    RAISE EXCEPTION 'Only the Programme Lead or Academic Director can force a full re-mark'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  SELECT marker_id INTO v_original
  FROM assessment.marks
  WHERE level_run_id = p_level_run_id
    AND COALESCE(section_id, '00000000-0000-0000-0000-000000000000'::uuid)
        = COALESCE(p_section_id, '00000000-0000-0000-0000-000000000000'::uuid)
    AND component = 'project'
  LIMIT 1;

  IF p_marker_id = v_original THEN
    RAISE EXCEPTION 'A full re-mark must be done by another marker'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_remark_other_marker';
  END IF;

  INSERT INTO assessment.mark_lists (level_run_id, status, full_remark_required, full_remark_by)
  VALUES (p_level_run_id, 'marking', true, p_marker_id)
  ON CONFLICT (level_run_id) DO UPDATE
    SET status = 'marking', full_remark_required = true, full_remark_by = p_marker_id, updated_at = now();

  PERFORM core.audit('FULL_REMARK_FORCED', 'assessment.mark_lists', NULL, NULL,
    jsonb_build_object('level_run_id', p_level_run_id, 'section_id', p_section_id, 'marker_id', p_marker_id));
END;
$$;

CREATE OR REPLACE FUNCTION assessment.signoff_list(p_level_run_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF auth.uid() IS NOT NULL
     AND NOT (core.has_role('ProgrammeLead') OR core.has_role('AcademicDirector')) THEN
    RAISE EXCEPTION 'Only the Programme Lead or Academic Director can sign off a mark list'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  INSERT INTO assessment.mark_lists (level_run_id, status, signed_off_by)
  VALUES (p_level_run_id, 'signed_off', auth.uid())
  ON CONFLICT (level_run_id) DO UPDATE
    SET status = 'signed_off', signed_off_by = auth.uid(), updated_at = now();

  PERFORM core.audit('MARK_LIST_SIGNED_OFF', 'assessment.mark_lists', NULL, NULL,
    jsonb_build_object('level_run_id', p_level_run_id));
END;
$$;

-- ============================================================
-- DEADLINES, EXTENSIONS AND MARK ADDENDA
-- ============================================================
ALTER TABLE assessment.projects ADD COLUMN IF NOT EXISTS deadline_at timestamptz;

CREATE TABLE IF NOT EXISTS assessment.milestone_extensions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  student_id uuid NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  project_id uuid NOT NULL REFERENCES assessment.projects (id) ON DELETE CASCADE,
  milestone assessment.milestone_kind NOT NULL,
  extended_to timestamptz NOT NULL,
  approved_by uuid REFERENCES auth.users (id),
  reason text,
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (student_id, project_id, milestone)
);

CREATE TABLE IF NOT EXISTS assessment.mark_addenda (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  mark_id uuid NOT NULL REFERENCES assessment.marks (id) ON DELETE CASCADE,
  old_score numeric NOT NULL,
  new_score numeric NOT NULL CHECK (new_score >= 0 AND new_score <= 100),
  reason text NOT NULL,
  corrected_by uuid NOT NULL REFERENCES auth.users (id),
  created_at timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE assessment.milestone_extensions ENABLE ROW LEVEL SECURITY;
ALTER TABLE assessment.mark_addenda ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS milestone_extensions_self_read ON assessment.milestone_extensions;
CREATE POLICY milestone_extensions_self_read ON assessment.milestone_extensions
  FOR SELECT TO authenticated USING (student_id = auth.uid());
DROP POLICY IF EXISTS milestone_extensions_staff_read ON assessment.milestone_extensions;
CREATE POLICY milestone_extensions_staff_read ON assessment.milestone_extensions
  FOR SELECT TO authenticated
  USING (core.has_role('ProgrammeLead') OR core.has_role('AcademicDirector'));
DROP POLICY IF EXISTS mark_addenda_staff_read ON assessment.mark_addenda;
CREATE POLICY mark_addenda_staff_read ON assessment.mark_addenda
  FOR SELECT TO authenticated
  USING (core.has_role('ProgrammeLead') OR core.has_role('ExaminationOfficer')
         OR core.has_role('AcademicDirector') OR core.has_role('Registrar'));

CREATE OR REPLACE FUNCTION assessment.approve_milestone_extension(
  p_student_id uuid,
  p_project_id uuid,
  p_milestone assessment.milestone_kind,
  p_extended_to timestamptz,
  p_reason text DEFAULT NULL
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
     AND NOT (core.has_role('ProgrammeLead') OR core.has_role('AcademicDirector')) THEN
    RAISE EXCEPTION 'Only the Programme Lead or Academic Director can approve an extension'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  INSERT INTO assessment.milestone_extensions (
    student_id, project_id, milestone, extended_to, approved_by, reason
  ) VALUES (
    p_student_id, p_project_id, p_milestone, p_extended_to, auth.uid(), p_reason
  )
  ON CONFLICT (student_id, project_id, milestone) DO UPDATE
    SET extended_to = EXCLUDED.extended_to, approved_by = EXCLUDED.approved_by,
        reason = EXCLUDED.reason
  RETURNING id INTO v_id;

  PERFORM core.audit('MILESTONE_EXTENSION_APPROVED', 'assessment.milestone_extensions', v_id, NULL,
    jsonb_build_object('student_id', p_student_id, 'project_id', p_project_id, 'extended_to', p_extended_to));

  RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION assessment.record_identity_check(
  p_student_id uuid,
  p_instance_id uuid,
  p_passport_photo_ref text,
  p_capture_ref text,
  p_method assessment.identity_method DEFAULT 'human_review'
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
     AND NOT (core.has_role('ExaminationOfficer') OR core.has_role('AcademicDirector')) THEN
    RAISE EXCEPTION 'Only the Examination Officer can record an identity check'
      USING ERRCODE = 'insufficient_privilege';
  END IF;
  IF p_method = 'auto_match' AND NOT assessment.setting_bool('assessment.identity.face_match_enabled', false) THEN
    RAISE EXCEPTION 'Automatic face matching is disabled until the gate passes'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_face_match_gate';
  END IF;

  INSERT INTO assessment.identity_checks (
    student_id, instance_id, passport_photo_ref, capture_ref, method, reviewed_by
  ) VALUES (
    p_student_id, p_instance_id, p_passport_photo_ref, p_capture_ref, p_method, auth.uid()
  ) RETURNING id INTO v_id;

  PERFORM core.audit('IDENTITY_CHECK_RECORDED', 'assessment.identity_checks', v_id, NULL,
    jsonb_build_object('student_id', p_student_id, 'method', p_method));

  RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION assessment.correct_mark(
  p_mark_id uuid,
  p_new_score numeric,
  p_reason text
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_mark assessment.marks;
BEGIN
  IF auth.uid() IS NOT NULL
     AND NOT (core.has_role('ProgrammeLead') OR core.has_role('ExaminationOfficer')
              OR core.has_role('AcademicDirector')) THEN
    RAISE EXCEPTION 'Only the Programme Lead, Examination Officer or Academic Director can correct a mark'
      USING ERRCODE = 'insufficient_privilege';
  END IF;
  IF COALESCE(trim(p_reason), '') = '' THEN
    RAISE EXCEPTION 'A mark correction needs a recorded reason'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_addendum_reason';
  END IF;

  SELECT * INTO v_mark FROM assessment.marks WHERE id = p_mark_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Mark % not found', p_mark_id USING ERRCODE = 'no_data_found';
  END IF;

  INSERT INTO assessment.mark_addenda (mark_id, old_score, new_score, reason, corrected_by)
  VALUES (p_mark_id, v_mark.score, p_new_score, p_reason, auth.uid());

  UPDATE assessment.marks SET score = p_new_score, marked_at = now() WHERE id = p_mark_id;
  UPDATE assessment.gradebook_entries
  SET score = p_new_score, updated_at = now()
  WHERE student_id = v_mark.student_id AND level_run_id = v_mark.level_run_id
    AND course_id = v_mark.course_id AND component = v_mark.component;

  PERFORM core.audit('MARK_CORRECTED', 'assessment.marks', p_mark_id, NULL,
    jsonb_build_object('old_score', v_mark.score, 'new_score', p_new_score, 'reason', p_reason));
END;
$$;

GRANT SELECT, INSERT, UPDATE, DELETE ON assessment.milestone_extensions TO authenticated, service_role;
GRANT SELECT, INSERT, UPDATE, DELETE ON assessment.mark_addenda TO authenticated, service_role;

INSERT INTO platform.export_registry (table_schema, table_name, person_column, category) VALUES
  ('assessment', 'milestone_extensions', 'student_id', 'student'),
  ('assessment', 'mark_addenda', 'corrected_by', 'staff')
ON CONFLICT (table_schema, table_name) DO NOTHING;
