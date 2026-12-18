-- Migration 0007: Learning delivery, course authoring and staffing (SM-D)
-- InnovaSci Open Academy
-- Depends on 0001-0006 (A/B/C). Creates the private delivery schema.

CREATE SCHEMA IF NOT EXISTS delivery;

-- ============================================================
-- ENUMS
-- ============================================================
DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE delivery.course_version_status AS ENUM (
        'draft', 'submitted', 'in_quality_review', 'approved', 'published', 'retired'
      );
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;
DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE delivery.lesson_kind AS ENUM ('recorded', 'reading_links', 'live_ref');
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;
DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE delivery.caption_status AS ENUM ('missing', 'uploaded', 'reviewed');
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;
DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE delivery.review_step AS ENUM ('quality_review', 'pl_approval', 'ad_approval');
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;
DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE delivery.review_decision AS ENUM ('approved', 'rejected');
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;
DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE delivery.pool_role AS ENUM ('instructor', 'mentor', 'associate_moderator');
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;
DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE delivery.pool_status AS ENUM ('applicant', 'vetted', 'onboarding', 'probation', 'listed', 'suspended');
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;
DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE delivery.assignment_role AS ENUM ('instructor', 'mentor', 'marker', 'backup');
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;
DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE delivery.assignment_status AS ENUM ('proposed', 'accepted', 'declined', 'confirmed', 'released');
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;
DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE delivery.session_kind AS ENUM ('weekly', 'review', 'makeup', 'replacement');
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;
DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE delivery.session_status AS ENUM ('scheduled', 'live', 'completed', 'cancelled', 'lost');
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;
DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE delivery.report_status AS ENUM ('open', 'acknowledged', 'closed');
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;
DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE delivery.evaluation_status AS ENUM ('draft', 'open', 'closed');
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;
DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE delivery.demand_status AS ENUM ('draft', 'built', 'approved');
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;

-- ============================================================
-- COURSES, VERSIONS, MODULES, LESSONS
-- ============================================================
CREATE TABLE IF NOT EXISTS delivery.courses (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  code text NOT NULL UNIQUE,
  title text NOT NULL,
  hours numeric NOT NULL CHECK (hours > 0),
  software_env jsonb NOT NULL DEFAULT '{}'::jsonb,
  hosted_alternative text,
  language text NOT NULL DEFAULT 'en',
  status text NOT NULL DEFAULT 'draft' CHECK (status IN ('draft', 'active', 'retired')),
  owner_id uuid NOT NULL REFERENCES auth.users (id),
  domain_id uuid NOT NULL REFERENCES org.domains (id),
  cross_listed boolean NOT NULL DEFAULT false,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_courses_domain ON delivery.courses (domain_id, status);
CREATE INDEX IF NOT EXISTS idx_courses_owner ON delivery.courses (owner_id);

CREATE TABLE IF NOT EXISTS delivery.course_versions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  course_id uuid NOT NULL REFERENCES delivery.courses (id) ON DELETE CASCADE,
  version_no int NOT NULL CHECK (version_no > 0),
  status delivery.course_version_status NOT NULL DEFAULT 'draft',
  guide_ref text,
  published_at timestamptz,
  retired_at timestamptz,
  errata_of uuid REFERENCES delivery.course_versions (id),
  errata_reason text,
  does_not_change_assessed_content boolean NOT NULL DEFAULT true,
  created_by uuid NOT NULL REFERENCES auth.users (id),
  quality_reviewed_by uuid REFERENCES auth.users (id),
  quality_reviewed_at timestamptz,
  pl_approved_by uuid REFERENCES auth.users (id),
  pl_approved_at timestamptz,
  ad_approved_by uuid REFERENCES auth.users (id),
  ad_approved_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (course_id, version_no)
);

CREATE INDEX IF NOT EXISTS idx_course_versions_course ON delivery.course_versions (course_id, status);

CREATE TABLE IF NOT EXISTS delivery.modules (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  course_version_id uuid NOT NULL REFERENCES delivery.course_versions (id) ON DELETE CASCADE,
  title text NOT NULL,
  position int NOT NULL CHECK (position > 0),
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (course_version_id, position)
);

CREATE TABLE IF NOT EXISTS delivery.lessons (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  module_id uuid NOT NULL REFERENCES delivery.modules (id) ON DELETE CASCADE,
  title text NOT NULL,
  kind delivery.lesson_kind NOT NULL,
  position int NOT NULL CHECK (position > 0),
  week_hint int CHECK (week_hint BETWEEN 1 AND 13),
  content jsonb NOT NULL DEFAULT '{}'::jsonb,
  published_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (module_id, position)
);

CREATE INDEX IF NOT EXISTS idx_lessons_module ON delivery.lessons (module_id, position);

CREATE TABLE IF NOT EXISTS delivery.lesson_assets (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  lesson_id uuid NOT NULL REFERENCES delivery.lessons (id) ON DELETE CASCADE,
  stream_uid text,
  duration_s int CHECK (duration_s >= 0),
  caption_status delivery.caption_status NOT NULL DEFAULT 'missing',
  transcript_ref text,
  reviewed_by uuid REFERENCES auth.users (id),
  reviewed_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_lesson_assets_lesson ON delivery.lesson_assets (lesson_id);

CREATE TABLE IF NOT EXISTS delivery.course_licences (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  course_version_id uuid NOT NULL REFERENCES delivery.course_versions (id) ON DELETE CASCADE,
  item_ref text NOT NULL,
  licence text NOT NULL,
  url text,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS delivery.course_links (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  course_version_id uuid NOT NULL REFERENCES delivery.course_versions (id) ON DELETE CASCADE,
  url text NOT NULL,
  last_checked timestamptz,
  status text NOT NULL DEFAULT 'ok' CHECK (status IN ('ok', 'broken')),
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS delivery.course_reviews (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  course_version_id uuid NOT NULL REFERENCES delivery.course_versions (id) ON DELETE CASCADE,
  step delivery.review_step NOT NULL,
  decision delivery.review_decision NOT NULL,
  checklist jsonb NOT NULL DEFAULT '{}'::jsonb,
  content_hours jsonb NOT NULL DEFAULT '{}'::jsonb,
  reviewer_id uuid NOT NULL REFERENCES auth.users (id),
  reviewed_at timestamptz NOT NULL DEFAULT now(),
  notes text
);

CREATE INDEX IF NOT EXISTS idx_course_reviews_version ON delivery.course_reviews (course_version_id, step);

CREATE TABLE IF NOT EXISTS delivery.takedown_cases (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  complaint_ref text NOT NULL,
  material_ref text NOT NULL,
  acknowledged_at timestamptz,
  acknowledged_by uuid REFERENCES auth.users (id),
  removed_at timestamptz,
  removed_by uuid REFERENCES auth.users (id),
  outcome text,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS delivery.annual_reviews (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  course_id uuid NOT NULL REFERENCES delivery.courses (id) ON DELETE CASCADE,
  due_on date NOT NULL,
  done_on date,
  reviewed_by uuid REFERENCES auth.users (id),
  findings text,
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (course_id, due_on)
);

-- ============================================================
-- QUALIFICATIONS, POOL AND ONBOARDING
-- ============================================================
CREATE TABLE IF NOT EXISTS delivery.qualifications (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  course_id uuid NOT NULL REFERENCES delivery.courses (id) ON DELETE CASCADE,
  domain_id uuid REFERENCES org.domains (id),
  approved_by_pl uuid REFERENCES auth.users (id),
  approved_by_cql uuid REFERENCES auth.users (id),
  approved_at timestamptz,
  expires_on date,
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (user_id, course_id)
);

CREATE TABLE IF NOT EXISTS delivery.pool_members (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  role_type delivery.pool_role NOT NULL,
  domain_id uuid REFERENCES org.domains (id),
  status delivery.pool_status NOT NULL DEFAULT 'applicant',
  eval_avg numeric CHECK (eval_avg IS NULL OR (eval_avg >= 0 AND eval_avg <= 5)),
  reapproved_on date,
  upheld_complaints int NOT NULL DEFAULT 0 CHECK (upheld_complaints >= 0),
  cleared_at timestamptz,
  cleared_by uuid REFERENCES auth.users (id),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (user_id, role_type, domain_id)
);

CREATE INDEX IF NOT EXISTS idx_pool_members_status ON delivery.pool_members (role_type, status);

CREATE TABLE IF NOT EXISTS delivery.pool_applications (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  role_type delivery.pool_role NOT NULL,
  domain_id uuid REFERENCES org.domains (id),
  cv_path text,
  references_json jsonb NOT NULL DEFAULT '[]'::jsonb,
  teaching_sample_url text,
  coi_declared boolean NOT NULL DEFAULT false,
  vetting_checks jsonb NOT NULL DEFAULT '{}'::jsonb,
  panel_decision text CHECK (panel_decision IS NULL OR panel_decision IN ('approved', 'rejected', 'deferred')),
  decided_by uuid REFERENCES auth.users (id),
  decided_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS delivery.onboarding_completions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  module text NOT NULL,
  completed_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (user_id, module)
);

-- ============================================================
-- DEMAND SHEETS AND ASSIGNMENTS (D96)
-- ============================================================
CREATE TABLE IF NOT EXISTS delivery.demand_sheets (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  intake_id uuid NOT NULL REFERENCES academic.intakes (id) ON DELETE CASCADE,
  run_list_id uuid NOT NULL REFERENCES academic.run_lists (id) ON DELETE CASCADE,
  status delivery.demand_status NOT NULL DEFAULT 'draft',
  total_cost_estimate numeric NOT NULL DEFAULT 0 CHECK (total_cost_estimate >= 0),
  created_by uuid REFERENCES auth.users (id),
  approved_by uuid REFERENCES auth.users (id),
  approved_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (intake_id, run_list_id)
);

CREATE TABLE IF NOT EXISTS delivery.demand_lines (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  sheet_id uuid NOT NULL REFERENCES delivery.demand_sheets (id) ON DELETE CASCADE,
  level_run_id uuid NOT NULL REFERENCES academic.level_runs (id) ON DELETE CASCADE,
  course_id uuid NOT NULL REFERENCES delivery.courses (id) ON DELETE CASCADE,
  sections int NOT NULL DEFAULT 1 CHECK (sections > 0),
  deliveries int NOT NULL DEFAULT 1 CHECK (deliveries > 0),
  mentors int NOT NULL DEFAULT 1 CHECK (mentors > 0),
  markers int NOT NULL DEFAULT 1 CHECK (markers > 0),
  moderation_sample int NOT NULL DEFAULT 0 CHECK (moderation_sample >= 0),
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (sheet_id, level_run_id, course_id)
);

CREATE INDEX IF NOT EXISTS idx_demand_lines_sheet ON delivery.demand_lines (sheet_id);

CREATE TABLE IF NOT EXISTS delivery.assignments (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  role delivery.assignment_role NOT NULL,
  level_run_id uuid NOT NULL REFERENCES academic.level_runs (id) ON DELETE CASCADE,
  course_id uuid NOT NULL REFERENCES delivery.courses (id) ON DELETE CASCADE,
  section_id uuid REFERENCES academic.sections (id) ON DELETE SET NULL,
  status delivery.assignment_status NOT NULL DEFAULT 'proposed',
  proposed_by uuid NOT NULL REFERENCES auth.users (id),
  finance_approved_by uuid REFERENCES auth.users (id),
  finance_approved_at timestamptz,
  rate_snapshot jsonb NOT NULL DEFAULT '{}'::jsonb,
  weekly_hours numeric NOT NULL DEFAULT 0 CHECK (weekly_hours >= 0),
  premium_pct numeric NOT NULL DEFAULT 0 CHECK (premium_pct >= 0),
  accepted_at timestamptz,
  confirmed_at timestamptz,
  released_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_assignments_user ON delivery.assignments (user_id, status);
CREATE INDEX IF NOT EXISTS idx_assignments_run ON delivery.assignments (level_run_id, course_id, section_id);

CREATE TABLE IF NOT EXISTS delivery.premium_log (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  assignment_id uuid NOT NULL REFERENCES delivery.assignments (id) ON DELETE CASCADE,
  premium_pct numeric NOT NULL CHECK (premium_pct > 0),
  reason text NOT NULL,
  proposed_by uuid NOT NULL REFERENCES auth.users (id),
  finance_approved_by uuid REFERENCES auth.users (id),
  approved_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now()
);

-- ============================================================
-- LIVE SESSIONS, ATTENDANCE, WATCH PROGRESS
-- ============================================================
CREATE TABLE IF NOT EXISTS delivery.live_sessions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  level_run_id uuid NOT NULL REFERENCES academic.level_runs (id) ON DELETE CASCADE,
  course_id uuid NOT NULL REFERENCES delivery.courses (id) ON DELETE CASCADE,
  section_id uuid REFERENCES academic.sections (id) ON DELETE SET NULL,
  instructor_id uuid NOT NULL REFERENCES auth.users (id),
  starts_at timestamptz NOT NULL,
  ends_at timestamptz NOT NULL,
  adapter text NOT NULL DEFAULT 'zoom',
  external_id text,
  join_url text,
  status delivery.session_status NOT NULL DEFAULT 'scheduled',
  recording_ref text,
  kind delivery.session_kind NOT NULL DEFAULT 'weekly',
  replaces_session_id uuid REFERENCES delivery.live_sessions (id),
  lost_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  CHECK (ends_at > starts_at)
);

CREATE INDEX IF NOT EXISTS idx_live_sessions_run ON delivery.live_sessions (level_run_id, starts_at);
CREATE INDEX IF NOT EXISTS idx_live_sessions_instructor ON delivery.live_sessions (instructor_id, starts_at, ends_at);

CREATE TABLE IF NOT EXISTS delivery.attendance_events (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  session_id uuid NOT NULL REFERENCES delivery.live_sessions (id) ON DELETE CASCADE,
  user_id uuid NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  joined_at timestamptz NOT NULL DEFAULT now(),
  left_at timestamptz,
  minutes int CHECK (minutes IS NULL OR minutes >= 0),
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (session_id, user_id, joined_at)
);

CREATE INDEX IF NOT EXISTS idx_attendance_user ON delivery.attendance_events (user_id, created_at);

CREATE TABLE IF NOT EXISTS delivery.watch_progress (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  lesson_id uuid NOT NULL REFERENCES delivery.lessons (id) ON DELETE CASCADE,
  seconds_watched int NOT NULL DEFAULT 0 CHECK (seconds_watched >= 0),
  last_position_s int NOT NULL DEFAULT 0 CHECK (last_position_s >= 0),
  completed boolean NOT NULL DEFAULT false,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (user_id, lesson_id)
);

CREATE INDEX IF NOT EXISTS idx_watch_progress_user ON delivery.watch_progress (user_id, updated_at);

CREATE TABLE IF NOT EXISTS delivery.session_recordings (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  session_id uuid NOT NULL REFERENCES delivery.live_sessions (id) ON DELETE CASCADE,
  storage_path text NOT NULL,
  duration_s int CHECK (duration_s IS NULL OR duration_s >= 0),
  consent_captured boolean NOT NULL DEFAULT false,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS delivery.playback_tokens (
  token uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  lesson_id uuid NOT NULL REFERENCES delivery.lessons (id) ON DELETE CASCADE,
  expires_at timestamptz NOT NULL,
  used_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_playback_tokens_user ON delivery.playback_tokens (user_id, expires_at);

-- ============================================================
-- FORUM, COMMUNITY, ANNOUNCEMENTS, EVALUATION
-- ============================================================
CREATE TABLE IF NOT EXISTS delivery.forum_threads (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  level_run_id uuid NOT NULL REFERENCES academic.level_runs (id) ON DELETE CASCADE,
  course_id uuid NOT NULL REFERENCES delivery.courses (id) ON DELETE CASCADE,
  section_id uuid REFERENCES academic.sections (id) ON DELETE SET NULL,
  title text NOT NULL,
  created_by uuid NOT NULL REFERENCES auth.users (id),
  locked boolean NOT NULL DEFAULT false,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS delivery.forum_posts (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  thread_id uuid NOT NULL REFERENCES delivery.forum_threads (id) ON DELETE CASCADE,
  author_id uuid NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  body text NOT NULL,
  parent_post_id uuid REFERENCES delivery.forum_posts (id) ON DELETE SET NULL,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_forum_posts_thread ON delivery.forum_posts (thread_id, created_at);

CREATE TABLE IF NOT EXISTS delivery.announcements (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  level_run_id uuid NOT NULL REFERENCES academic.level_runs (id) ON DELETE CASCADE,
  course_id uuid REFERENCES delivery.courses (id) ON DELETE CASCADE,
  title text NOT NULL,
  body text NOT NULL,
  created_by uuid NOT NULL REFERENCES auth.users (id),
  published_at timestamptz NOT NULL DEFAULT now(),
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS delivery.community_spaces (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  level_run_id uuid NOT NULL UNIQUE REFERENCES academic.level_runs (id) ON DELETE CASCADE,
  mentor_id uuid REFERENCES auth.users (id),
  code_accepted_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS delivery.community_reports (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  space_id uuid NOT NULL REFERENCES delivery.community_spaces (id) ON DELETE CASCADE,
  post_id uuid REFERENCES delivery.forum_posts (id) ON DELETE SET NULL,
  reporter_id uuid NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  accused_user_id uuid REFERENCES auth.users (id),
  reason text NOT NULL,
  confidential boolean NOT NULL DEFAULT false,
  status delivery.report_status NOT NULL DEFAULT 'open',
  acknowledged_at timestamptz,
  acknowledged_by uuid REFERENCES auth.users (id),
  sla_met boolean,
  outcome text,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_community_reports_status ON delivery.community_reports (status, created_at);

CREATE TABLE IF NOT EXISTS delivery.evaluation_forms (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  level_run_id uuid NOT NULL REFERENCES academic.level_runs (id) ON DELETE CASCADE,
  course_id uuid NOT NULL REFERENCES delivery.courses (id) ON DELETE CASCADE,
  instructor_id uuid REFERENCES auth.users (id),
  opens_at timestamptz NOT NULL,
  closes_at timestamptz NOT NULL,
  status delivery.evaluation_status NOT NULL DEFAULT 'draft',
  created_at timestamptz NOT NULL DEFAULT now(),
  CHECK (closes_at > opens_at)
);

CREATE TABLE IF NOT EXISTS delivery.evaluation_submissions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  form_id uuid NOT NULL REFERENCES delivery.evaluation_forms (id) ON DELETE CASCADE,
  user_id uuid NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  submitted_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (form_id, user_id)
);

CREATE TABLE IF NOT EXISTS delivery.evaluation_responses (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  form_id uuid NOT NULL REFERENCES delivery.evaluation_forms (id) ON DELETE CASCADE,
  course_id uuid NOT NULL REFERENCES delivery.courses (id) ON DELETE CASCADE,
  instructor_id uuid REFERENCES auth.users (id),
  score int NOT NULL CHECK (score BETWEEN 1 AND 5),
  comments text,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_evaluation_responses_course ON delivery.evaluation_responses (course_id, instructor_id);

CREATE TABLE IF NOT EXISTS delivery.offline_packages (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  level_run_id uuid NOT NULL REFERENCES academic.level_runs (id) ON DELETE CASCADE,
  course_id uuid NOT NULL REFERENCES delivery.courses (id) ON DELETE CASCADE,
  built_at timestamptz NOT NULL DEFAULT now(),
  storage_path text NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (level_run_id, course_id)
);

-- ============================================================
-- SETTING HELPERS
-- ============================================================
CREATE OR REPLACE FUNCTION delivery.setting_int(p_key text, p_default int)
RETURNS int
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT COALESCE(NULLIF(platform.settings_get(p_key) #>> '{}', 'null'), p_default::text)::int;
$$;

CREATE OR REPLACE FUNCTION delivery.setting_numeric(p_key text, p_default numeric)
RETURNS numeric
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT COALESCE(NULLIF(platform.settings_get(p_key) #>> '{}', 'null'), p_default::text)::numeric;
$$;

CREATE OR REPLACE FUNCTION delivery.setting_bool(p_key text, p_default boolean)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT COALESCE(NULLIF(platform.settings_get(p_key) #>> '{}', 'null'), p_default::text)::boolean;
$$;

CREATE OR REPLACE FUNCTION delivery.setting_text(p_key text, p_default text)
RETURNS text
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT COALESCE(NULLIF(platform.settings_get(p_key) #>> '{}', 'null'), p_default);
$$;

CREATE OR REPLACE FUNCTION delivery.touch_updated_at()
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

-- ============================================================
-- ACCESS AND SCOPE HELPERS
-- ============================================================
CREATE OR REPLACE FUNCTION delivery.course_domain(p_course_id uuid)
RETURNS uuid
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT domain_id FROM delivery.courses WHERE id = p_course_id;
$$;

CREATE OR REPLACE FUNCTION delivery.run_level_id(p_level_run_id uuid)
RETURNS uuid
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT l.id
  FROM academic.level_runs lr
  JOIN org.programmes p ON p.family_id = lr.family_id
  JOIN org.levels l ON l.programme_id = p.id AND l.level = lr.level
  WHERE lr.id = p_level_run_id;
$$;

CREATE OR REPLACE FUNCTION delivery.course_level_ids(p_course_id uuid)
RETURNS SETOF uuid
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT DISTINCT s.level_id
  FROM academic.level_course_slots s
  WHERE s.course_ref = p_course_id;
$$;

CREATE OR REPLACE FUNCTION delivery.student_has_course_access(p_user_id uuid, p_course_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT EXISTS (
    SELECT 1
    FROM academic.student_level_progress p
    JOIN org.levels l ON l.programme_id = p.programme_id AND l.level = p.level
    JOIN academic.level_course_slots s ON s.level_id = l.id AND s.course_ref = p_course_id
    WHERE p.student_id = p_user_id
      AND p.access IN ('fee_cleared', 'full')
      AND p.status = 'active'
      AND p.level_run_id IS NOT NULL
  );
$$;

CREATE OR REPLACE FUNCTION delivery.student_has_lesson_access(p_user_id uuid, p_lesson_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT EXISTS (
    SELECT 1
    FROM delivery.lessons le
    JOIN delivery.modules m ON m.id = le.module_id
    JOIN delivery.course_versions cv ON cv.id = m.course_version_id
    WHERE le.id = p_lesson_id
      AND cv.status = 'published'
      AND delivery.student_has_course_access(p_user_id, cv.course_id)
  );
$$;

CREATE OR REPLACE FUNCTION delivery.assigned_to_run(p_user_id uuid, p_level_run_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT EXISTS (
    SELECT 1 FROM delivery.assignments a
    WHERE a.user_id = p_user_id
      AND a.level_run_id = p_level_run_id
      AND a.status IN ('accepted', 'confirmed')
  );
$$;

CREATE OR REPLACE FUNCTION delivery.assigned_to_course(p_user_id uuid, p_course_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT EXISTS (
    SELECT 1 FROM delivery.qualifications q
    WHERE q.user_id = p_user_id AND q.course_id = p_course_id
  ) OR EXISTS (
    SELECT 1 FROM delivery.assignments a
    WHERE a.user_id = p_user_id AND a.course_id = p_course_id
      AND a.status IN ('accepted', 'confirmed')
  );
$$;

CREATE OR REPLACE FUNCTION delivery.run_is_approved(p_level_run_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT EXISTS (
    SELECT 1 FROM academic.level_runs lr
    WHERE lr.id = p_level_run_id AND lr.status IN ('approved', 'activated')
  ) OR EXISTS (
    SELECT 1
    FROM academic.run_list_items i
    JOIN academic.run_lists rl ON rl.id = i.run_list_id
    WHERE i.level_run_id = p_level_run_id
      AND rl.status = 'approved'
      AND i.decision = 'go'
  );
$$;

CREATE OR REPLACE FUNCTION delivery.pl_can_approve(p_course_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT core.has_role('ProgrammeLead') AND (
    core.in_scope('Domain', (SELECT domain_id FROM delivery.courses WHERE id = p_course_id))
    OR EXISTS (
      SELECT 1
      FROM academic.level_course_slots s
      JOIN org.levels l ON l.id = s.level_id
      JOIN org.programmes p ON p.id = l.programme_id
      WHERE s.course_ref = p_course_id
        AND core.in_scope('ProgrammeFamily', p.family_id)
    )
  );
$$;

CREATE OR REPLACE FUNCTION delivery.instructor_proven(p_user_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT EXISTS (
    SELECT 1 FROM delivery.pool_members pm
    WHERE pm.user_id = p_user_id
      AND pm.role_type = 'instructor'
      AND COALESCE(pm.eval_avg, 0) >= delivery.setting_numeric('delivery.assignment.proven_eval', 4.0)
      AND pm.upheld_complaints = 0
  ) AND (
    SELECT COUNT(*) FROM delivery.assignments a
    WHERE a.user_id = p_user_id
      AND a.role = 'instructor'
      AND a.status = 'released'
  ) >= delivery.setting_int('delivery.assignment.proven_runs', 2);
$$;

CREATE OR REPLACE FUNCTION delivery.assignment_limit(p_user_id uuid)
RETURNS int
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT CASE
    WHEN EXISTS (
      SELECT 1 FROM delivery.pool_members pm
      WHERE pm.user_id = p_user_id
        AND pm.role_type = 'instructor'
        AND pm.eval_avg IS NOT NULL
        AND pm.eval_avg < delivery.setting_numeric('delivery.pool.min_eval', 3.5)
        AND pm.cleared_at IS NULL
    ) THEN 2
    WHEN delivery.instructor_proven(p_user_id) THEN
      delivery.setting_int('delivery.assignment.max_deliveries_proven', 4)
    ELSE delivery.setting_int('delivery.assignment.max_deliveries', 3)
  END;
$$;

CREATE OR REPLACE FUNCTION delivery.pool_pay_count(p_user_id uuid)
RETURNS int
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT COUNT(*)::int
  FROM delivery.assignments a
  WHERE a.user_id = p_user_id
    AND a.status IN ('confirmed', 'released')
    AND a.rate_snapshot <> '{}'::jsonb;
$$;

CREATE OR REPLACE FUNCTION delivery.recruitment_needed(p_intake_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  WITH demand AS (
    SELECT COALESCE(SUM(dl.deliveries), 0) AS deliveries
    FROM delivery.demand_sheets ds
    JOIN delivery.demand_lines dl ON dl.sheet_id = ds.id
    WHERE ds.intake_id = p_intake_id
  ), capacity AS (
    SELECT COUNT(*) * delivery.setting_int('delivery.assignment.max_deliveries', 3) AS deliveries
    FROM delivery.pool_members pm
    WHERE pm.role_type = 'instructor' AND pm.status = 'listed'
  )
  SELECT demand.deliveries > capacity.deliveries * (1 + delivery.setting_numeric('delivery.pool.recruitment_threshold_pct', 10) / 100)
  FROM demand, capacity;
$$;

CREATE OR REPLACE FUNCTION delivery.overlapping_session(
  p_instructor_id uuid,
  p_starts_at timestamptz,
  p_ends_at timestamptz,
  p_exclude uuid DEFAULT NULL
)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT EXISTS (
    SELECT 1 FROM delivery.live_sessions s
    WHERE s.instructor_id = p_instructor_id
      AND s.status IN ('scheduled', 'live')
      AND s.starts_at < p_ends_at
      AND s.ends_at > p_starts_at
      AND (p_exclude IS NULL OR s.id <> p_exclude)
  );
$$;

CREATE OR REPLACE FUNCTION delivery.lesson_has_quiz(p_content jsonb)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT COALESCE(p_content::text ~* '"(quiz|question|exercise|mini_project)"', false);
$$;

CREATE OR REPLACE FUNCTION delivery.course_active_run(p_course_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT EXISTS (
    SELECT 1
    FROM academic.level_course_slots s
    JOIN academic.level_runs lr ON delivery.run_level_id(lr.id) = s.level_id
    WHERE s.course_ref = p_course_id
      AND lr.starts_on <= CURRENT_DATE
      AND COALESCE(lr.ends_on, lr.starts_on + 120) >= CURRENT_DATE
      AND lr.status IN ('approved', 'activated')
  );
$$;

-- ============================================================
-- COURSE AUTHORING WORKFLOW (D88, CF13)
-- ============================================================
CREATE OR REPLACE FUNCTION delivery.submit_course_version(p_version_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_user uuid := auth.uid();
  v_version delivery.course_versions;
  v_course delivery.courses;
  v_level uuid;
  v_count int;
  v_sum numeric;
  v_week_hours jsonb;
  v_bucket_hours jsonb;
BEGIN
  SELECT * INTO v_version FROM delivery.course_versions WHERE id = p_version_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Course version % not found', p_version_id USING ERRCODE = 'no_data_found';
  END IF;

  SELECT * INTO v_course FROM delivery.courses WHERE id = v_version.course_id;
  IF v_user IS NOT NULL AND NOT (v_course.owner_id = v_user OR core.has_role('AcademicDirector')) THEN
    RAISE EXCEPTION 'Only the course instructor or Academic Director can submit this course'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  IF v_version.status <> 'draft' THEN
    RAISE EXCEPTION 'Only a draft version can be submitted'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_version_status';
  END IF;

  IF v_course.hours > delivery.setting_numeric('course.max_hours', 50) THEN
    RAISE EXCEPTION 'A course cannot exceed % hours', delivery.setting_numeric('course.max_hours', 50)
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_course_hours';
  END IF;

  IF v_course.software_env IS NULL
     OR NOT (v_course.software_env ? 'name')
     OR COALESCE(trim(v_course.hosted_alternative), '') = '' THEN
    RAISE EXCEPTION 'A guide must declare its software environment and a free hosted alternative'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_software_env';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM delivery.lessons le
    JOIN delivery.modules m ON m.id = le.module_id
    WHERE m.course_version_id = p_version_id
      AND delivery.lesson_has_quiz(le.content)
  ) THEN
    RAISE EXCEPTION 'Course guides are quiz-free; questions belong to the assessment bank'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_quiz_free';
  END IF;

  IF NOT EXISTS (SELECT 1 FROM delivery.course_level_ids(v_course.id)) THEN
    RAISE EXCEPTION 'A course must be attached to at least one level before submission'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_course_level';
  END IF;

  FOR v_level IN SELECT * FROM delivery.course_level_ids(v_course.id) LOOP
    SELECT COUNT(*), COALESCE(SUM(course_hours), 0)
    INTO v_count, v_sum
    FROM academic.level_course_slots
    WHERE level_id = v_level;

    IF v_count < delivery.setting_int('level.min_courses', 2) THEN
      RAISE EXCEPTION 'A level needs at least % courses', delivery.setting_int('level.min_courses', 2)
        USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_level_min_courses';
    END IF;

    IF EXISTS (
      SELECT 1 FROM academic.level_course_slots
      WHERE level_id = v_level
        AND course_hours > delivery.setting_numeric('course.max_hours', 50)
    ) THEN
      RAISE EXCEPTION 'A course cannot exceed % hours', delivery.setting_numeric('course.max_hours', 50)
        USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_course_hours';
    END IF;

    IF v_sum > delivery.setting_numeric('bucket.course_max', 66) THEN
      RAISE EXCEPTION 'The level course bucket has % hours; the cap is %', v_sum, delivery.setting_numeric('bucket.course_max', 66)
        USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_bucket_course';
    END IF;

    SELECT hours, bucket_hours INTO v_week_hours, v_bucket_hours
    FROM org.levels WHERE id = v_level;

    IF v_week_hours IS NOT NULL AND v_bucket_hours IS NOT NULL THEN
      PERFORM academic.validate_level_hours(v_level, v_week_hours, v_bucket_hours);
    END IF;
  END LOOP;

  UPDATE delivery.course_versions
  SET status = 'submitted', updated_at = now()
  WHERE id = p_version_id;

  PERFORM core.audit('COURSE_SUBMITTED', 'delivery.course_versions', p_version_id, NULL,
    jsonb_build_object('course_id', v_course.id, 'version_no', v_version.version_no));
END;
$$;

CREATE OR REPLACE FUNCTION delivery.review_course_version(
  p_version_id uuid,
  p_checklist jsonb DEFAULT '{}'::jsonb,
  p_content_hours jsonb DEFAULT '{}'::jsonb
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_version delivery.course_versions;
BEGIN
  IF auth.uid() IS NOT NULL AND NOT core.has_role('CurriculumQualityLead') THEN
    RAISE EXCEPTION 'Only the Curriculum and Quality Lead can review a course'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  SELECT * INTO v_version FROM delivery.course_versions WHERE id = p_version_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Course version % not found', p_version_id USING ERRCODE = 'no_data_found';
  END IF;
  IF v_version.status <> 'submitted' THEN
    RAISE EXCEPTION 'Only a submitted version can enter quality review'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_version_status';
  END IF;

  INSERT INTO delivery.course_reviews (course_version_id, step, decision, checklist, content_hours, reviewer_id)
  VALUES (p_version_id, 'quality_review', 'approved', p_checklist, p_content_hours, auth.uid());

  UPDATE delivery.course_versions
  SET status = 'in_quality_review',
      quality_reviewed_by = auth.uid(),
      quality_reviewed_at = now(),
      updated_at = now()
  WHERE id = p_version_id;

  PERFORM core.audit('COURSE_QUALITY_REVIEWED', 'delivery.course_versions', p_version_id, NULL,
    jsonb_build_object('checklist', p_checklist, 'content_hours', p_content_hours));
END;
$$;

CREATE OR REPLACE FUNCTION delivery.approve_course_version(p_version_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_version delivery.course_versions;
BEGIN
  SELECT * INTO v_version FROM delivery.course_versions WHERE id = p_version_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Course version % not found', p_version_id USING ERRCODE = 'no_data_found';
  END IF;

  IF auth.uid() IS NOT NULL AND NOT delivery.pl_can_approve(v_version.course_id) THEN
    RAISE EXCEPTION 'Only the Programme Lead for this course can approve it'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  IF v_version.status <> 'in_quality_review' THEN
    RAISE EXCEPTION 'Quality review must be completed before Programme Lead approval'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_version_status';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM delivery.course_reviews
    WHERE course_version_id = p_version_id AND step = 'quality_review' AND decision = 'approved'
  ) THEN
    RAISE EXCEPTION 'Quality review approval is missing'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_quality_review';
  END IF;

  INSERT INTO delivery.course_reviews (course_version_id, step, decision, reviewer_id)
  VALUES (p_version_id, 'pl_approval', 'approved', auth.uid());

  UPDATE delivery.course_versions
  SET status = 'approved',
      pl_approved_by = auth.uid(),
      pl_approved_at = now(),
      updated_at = now()
  WHERE id = p_version_id;

  PERFORM core.audit('COURSE_PL_APPROVED', 'delivery.course_versions', p_version_id, NULL, NULL);
END;
$$;

CREATE OR REPLACE FUNCTION delivery.publish_course_version(p_version_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_version delivery.course_versions;
  v_course delivery.courses;
BEGIN
  IF auth.uid() IS NOT NULL AND NOT core.has_role('AcademicDirector') THEN
    RAISE EXCEPTION 'Only the Academic Director can publish a course'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  SELECT * INTO v_version FROM delivery.course_versions WHERE id = p_version_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Course version % not found', p_version_id USING ERRCODE = 'no_data_found';
  END IF;
  SELECT * INTO v_course FROM delivery.courses WHERE id = v_version.course_id;

  IF v_version.status <> 'approved' THEN
    RAISE EXCEPTION 'Programme Lead approval must be completed before publication'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_version_status';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM delivery.course_reviews
    WHERE course_version_id = p_version_id AND step = 'quality_review' AND decision = 'approved'
  ) OR NOT EXISTS (
    SELECT 1 FROM delivery.course_reviews
    WHERE course_version_id = p_version_id AND step = 'pl_approval' AND decision = 'approved'
  ) THEN
    RAISE EXCEPTION 'Quality review and Programme Lead approval are both required'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_course_approvals';
  END IF;

  IF v_course.software_env IS NULL
     OR NOT (v_course.software_env ? 'name')
     OR COALESCE(trim(v_course.hosted_alternative), '') = '' THEN
    RAISE EXCEPTION 'A guide must declare its software environment and a free hosted alternative'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_software_env';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM delivery.lessons le
    JOIN delivery.modules m ON m.id = le.module_id
    WHERE m.course_version_id = p_version_id
      AND le.kind = 'recorded'
      AND NOT EXISTS (
        SELECT 1 FROM delivery.lesson_assets la
        WHERE la.lesson_id = le.id
          AND la.caption_status = 'reviewed'
          AND COALESCE(trim(la.transcript_ref), '') <> ''
      )
  ) THEN
    RAISE EXCEPTION 'A recorded lesson needs reviewed captions and a transcript before publication'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_captions';
  END IF;

  INSERT INTO delivery.course_reviews (course_version_id, step, decision, reviewer_id)
  VALUES (p_version_id, 'ad_approval', 'approved', auth.uid());

  UPDATE delivery.course_versions
  SET status = 'published',
      published_at = now(),
      ad_approved_by = auth.uid(),
      ad_approved_at = now(),
      updated_at = now()
  WHERE id = p_version_id;

  UPDATE delivery.courses
  SET status = 'active', updated_at = now()
  WHERE id = v_course.id;

  PERFORM core.audit('COURSE_PUBLISHED', 'delivery.course_versions', p_version_id, NULL,
    jsonb_build_object('course_id', v_course.id, 'version_no', v_version.version_no));

  INSERT INTO platform.outbox (event_type, payload)
  VALUES ('delivery.course.published', jsonb_build_object(
    'course_id', v_course.id, 'version_id', p_version_id, 'version_no', v_version.version_no
  ));
END;
$$;

CREATE OR REPLACE FUNCTION delivery.publish_lesson(p_lesson_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_lesson delivery.lessons;
  v_version delivery.course_versions;
  v_course delivery.courses;
BEGIN
  SELECT * INTO v_lesson FROM delivery.lessons WHERE id = p_lesson_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Lesson % not found', p_lesson_id USING ERRCODE = 'no_data_found';
  END IF;
  SELECT cv.* INTO v_version
  FROM delivery.modules m
  JOIN delivery.course_versions cv ON cv.id = m.course_version_id
  WHERE m.id = v_lesson.module_id;
  SELECT * INTO v_course FROM delivery.courses WHERE id = v_version.course_id;

  IF auth.uid() IS NOT NULL
     AND NOT (v_course.owner_id = auth.uid() OR core.has_role('AcademicDirector') OR core.has_role('CurriculumQualityLead')) THEN
    RAISE EXCEPTION 'Not allowed to publish this lesson' USING ERRCODE = 'insufficient_privilege';
  END IF;

  IF v_lesson.kind = 'recorded' AND NOT EXISTS (
    SELECT 1 FROM delivery.lesson_assets la
    WHERE la.lesson_id = p_lesson_id
      AND la.caption_status = 'reviewed'
      AND COALESCE(trim(la.transcript_ref), '') <> ''
  ) THEN
    RAISE EXCEPTION 'A recorded lesson needs reviewed captions and a transcript before publication'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_captions';
  END IF;

  UPDATE delivery.lessons
  SET published_at = now()
  WHERE id = p_lesson_id;

  PERFORM core.audit('LESSON_PUBLISHED', 'delivery.lessons', p_lesson_id, NULL,
    jsonb_build_object('kind', v_lesson.kind));
END;
$$;

CREATE OR REPLACE FUNCTION delivery.create_errata(
  p_course_id uuid,
  p_base_version_id uuid,
  p_does_not_change_assessed_content boolean,
  p_reason text
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_base delivery.course_versions;
  v_new_id uuid;
  v_next int;
BEGIN
  IF auth.uid() IS NOT NULL
     AND NOT (core.has_role('CurriculumQualityLead') OR core.has_role('AcademicDirector')) THEN
    RAISE EXCEPTION 'Only the Curriculum and Quality Lead can approve errata'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  SELECT * INTO v_base FROM delivery.course_versions
  WHERE id = p_base_version_id AND course_id = p_course_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Published base version not found' USING ERRCODE = 'no_data_found';
  END IF;
  IF v_base.status <> 'published' THEN
    RAISE EXCEPTION 'Errata can only be based on a published version'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_errata_base';
  END IF;

  IF delivery.course_active_run(p_course_id) AND NOT p_does_not_change_assessed_content THEN
    RAISE EXCEPTION 'During a run only errata that do not alter assessed content are allowed'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_errata_assessed_content';
  END IF;

  SELECT COALESCE(MAX(version_no), 0) + 1 INTO v_next
  FROM delivery.course_versions WHERE course_id = p_course_id;

  INSERT INTO delivery.course_versions (
    course_id, version_no, status, errata_of, errata_reason,
    does_not_change_assessed_content, created_by,
    quality_reviewed_by, quality_reviewed_at, pl_approved_by, pl_approved_at
  ) VALUES (
    p_course_id, v_next, 'approved', p_base_version_id, p_reason,
    p_does_not_change_assessed_content, auth.uid(),
    auth.uid(), now(), auth.uid(), now()
  ) RETURNING id INTO v_new_id;

  INSERT INTO delivery.course_reviews (course_version_id, step, decision, reviewer_id, notes)
  VALUES (v_new_id, 'quality_review', 'approved', auth.uid(), p_reason);

  INSERT INTO platform.outbox (event_type, payload)
  VALUES ('delivery.errata.approved', jsonb_build_object(
    'course_id', p_course_id, 'base_version_id', p_base_version_id,
    'errata_version_id', v_new_id, 'reason', p_reason
  ));

  PERFORM core.audit('COURSE_ERRATA_APPROVED', 'delivery.course_versions', v_new_id, NULL,
    jsonb_build_object('base_version_id', p_base_version_id, 'reason', p_reason));

  RETURN v_new_id;
END;
$$;

CREATE OR REPLACE FUNCTION delivery.retire_course_version(p_version_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF auth.uid() IS NOT NULL
     AND NOT (core.has_role('CurriculumQualityLead') OR core.has_role('AcademicDirector')) THEN
    RAISE EXCEPTION 'Only the Curriculum and Quality Lead or Academic Director can retire a version'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  UPDATE delivery.course_versions
  SET status = 'retired', retired_at = now(), updated_at = now()
  WHERE id = p_version_id AND status = 'published';

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Only a published version can be retired'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_version_status';
  END IF;

  PERFORM core.audit('COURSE_VERSION_RETIRED', 'delivery.course_versions', p_version_id, NULL, NULL);
END;
$$;

-- ============================================================
-- STREAM TOKENS, WATCH PROGRESS, ATTENDANCE
-- ============================================================
CREATE OR REPLACE FUNCTION delivery.issue_stream_token(
  p_lesson_id uuid,
  p_ttl_seconds int DEFAULT 300
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_user uuid := auth.uid();
  v_expires timestamptz;
  v_token uuid := gen_random_uuid();
  v_ttl int;
BEGIN
  IF v_user IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = 'insufficient_privilege';
  END IF;
  IF NOT delivery.student_has_lesson_access(v_user, p_lesson_id) THEN
    RAISE EXCEPTION 'The student does not have playback access to this lesson'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  v_ttl := LEAST(GREATEST(p_ttl_seconds, 30), delivery.setting_int('delivery.stream.token_ttl_s', 300));
  v_expires := now() + make_interval(secs => v_ttl);

  INSERT INTO delivery.playback_tokens (token, user_id, lesson_id, expires_at)
  VALUES (v_token, v_user, p_lesson_id, v_expires);

  RETURN jsonb_build_object(
    'token', v_token,
    'lesson_id', p_lesson_id,
    'user_id', v_user,
    'expires_at', v_expires
  );
END;
$$;

CREATE OR REPLACE FUNCTION delivery.consume_stream_token(p_token uuid)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_user uuid := auth.uid();
  v_row delivery.playback_tokens;
BEGIN
  IF v_user IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = 'insufficient_privilege';
  END IF;

  SELECT * INTO v_row FROM delivery.playback_tokens WHERE token = p_token FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Playback token not found' USING ERRCODE = 'no_data_found';
  END IF;
  IF v_row.user_id <> v_user THEN
    RAISE EXCEPTION 'Playback token belongs to another user' USING ERRCODE = 'insufficient_privilege';
  END IF;
  IF v_row.used_at IS NOT NULL THEN
    RAISE EXCEPTION 'Playback token has already been used' USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_token_used';
  END IF;
  IF v_row.expires_at <= now() THEN
    RAISE EXCEPTION 'Playback token has expired' USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_token_expired';
  END IF;

  UPDATE delivery.playback_tokens SET used_at = now() WHERE token = p_token;
  RETURN v_row.lesson_id;
END;
$$;

CREATE OR REPLACE FUNCTION delivery.record_watch_progress(
  p_lesson_id uuid,
  p_seconds_watched int,
  p_last_position_s int
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_user uuid := auth.uid();
  v_duration int;
BEGIN
  IF v_user IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = 'insufficient_privilege';
  END IF;
  IF NOT delivery.student_has_lesson_access(v_user, p_lesson_id) THEN
    RAISE EXCEPTION 'The student does not have access to this lesson'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  SELECT COALESCE(MAX(duration_s), 0) INTO v_duration
  FROM delivery.lesson_assets WHERE lesson_id = p_lesson_id;

  INSERT INTO delivery.watch_progress (user_id, lesson_id, seconds_watched, last_position_s, completed)
  VALUES (
    v_user, p_lesson_id, GREATEST(p_seconds_watched, 0), GREATEST(p_last_position_s, 0),
    v_duration > 0 AND p_seconds_watched >= v_duration
  )
  ON CONFLICT (user_id, lesson_id) DO UPDATE
    SET seconds_watched = GREATEST(delivery.watch_progress.seconds_watched, EXCLUDED.seconds_watched),
        last_position_s = EXCLUDED.last_position_s,
        completed = delivery.watch_progress.completed OR EXCLUDED.completed,
        updated_at = now();
END;
$$;

CREATE OR REPLACE FUNCTION delivery.record_attendance(
  p_session_id uuid,
  p_user_id uuid,
  p_joined_at timestamptz,
  p_left_at timestamptz DEFAULT NULL,
  p_minutes int DEFAULT NULL
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_session delivery.live_sessions;
BEGIN
  SELECT * INTO v_session FROM delivery.live_sessions WHERE id = p_session_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Live session % not found', p_session_id USING ERRCODE = 'no_data_found';
  END IF;

  IF auth.uid() IS NOT NULL
     AND NOT (core.has_role('ExaminationOfficer') OR core.has_role('ProgrammeLead')
              OR delivery.assigned_to_run(auth.uid(), v_session.level_run_id)) THEN
    RAISE EXCEPTION 'Not allowed to record attendance for this session'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  INSERT INTO delivery.attendance_events (session_id, user_id, joined_at, left_at, minutes)
  VALUES (p_session_id, p_user_id, p_joined_at, p_left_at, p_minutes)
  ON CONFLICT (session_id, user_id, joined_at) DO NOTHING;
END;
$$;

-- ============================================================
-- LIVE SESSIONS (D9, CF1)
-- ============================================================
CREATE OR REPLACE FUNCTION delivery.schedule_live_session(
  p_level_run_id uuid,
  p_course_id uuid,
  p_instructor_id uuid,
  p_starts_at timestamptz,
  p_ends_at timestamptz,
  p_section_id uuid DEFAULT NULL,
  p_adapter text DEFAULT 'zoom',
  p_kind delivery.session_kind DEFAULT 'weekly'
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_id uuid;
BEGIN
  IF p_ends_at <= p_starts_at THEN
    RAISE EXCEPTION 'A live session must end after it starts'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_session_times';
  END IF;

  IF auth.uid() IS NOT NULL
     AND NOT (core.has_role('ProgrammeLead') OR core.has_role('AcademicDirector')
              OR (auth.uid() = p_instructor_id AND delivery.assigned_to_run(p_instructor_id, p_level_run_id))) THEN
    RAISE EXCEPTION 'Not allowed to schedule this live session'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  IF delivery.overlapping_session(p_instructor_id, p_starts_at, p_ends_at) THEN
    RAISE EXCEPTION 'The instructor already has an overlapping live session'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_session_overlap';
  END IF;

  INSERT INTO delivery.live_sessions (
    level_run_id, course_id, section_id, instructor_id, starts_at, ends_at, adapter, kind
  ) VALUES (
    p_level_run_id, p_course_id, p_section_id, p_instructor_id, p_starts_at, p_ends_at, p_adapter, p_kind
  ) RETURNING id INTO v_id;

  PERFORM core.audit('LIVE_SESSION_SCHEDULED', 'delivery.live_sessions', v_id, NULL,
    jsonb_build_object('level_run_id', p_level_run_id, 'instructor_id', p_instructor_id));

  RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION delivery.mark_session_lost(p_session_id uuid, p_reason text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_session delivery.live_sessions;
BEGIN
  SELECT * INTO v_session FROM delivery.live_sessions WHERE id = p_session_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Live session % not found', p_session_id USING ERRCODE = 'no_data_found';
  END IF;

  IF auth.uid() IS NOT NULL
     AND NOT (core.has_role('ProgrammeLead') OR core.has_role('AcademicDirector')
              OR auth.uid() = v_session.instructor_id) THEN
    RAISE EXCEPTION 'Not allowed to mark this session lost' USING ERRCODE = 'insufficient_privilege';
  END IF;

  UPDATE delivery.live_sessions
  SET status = 'lost', lost_at = now()
  WHERE id = p_session_id;

  INSERT INTO platform.outbox (event_type, payload)
  VALUES ('delivery.live_session.lost', jsonb_build_object(
    'session_id', p_session_id, 'reason', p_reason, 'level_run_id', v_session.level_run_id
  ));

  PERFORM core.audit('LIVE_SESSION_LOST', 'delivery.live_sessions', p_session_id, NULL,
    jsonb_build_object('reason', p_reason));
END;
$$;

CREATE OR REPLACE FUNCTION delivery.schedule_replacement(
  p_lost_session_id uuid,
  p_starts_at timestamptz,
  p_ends_at timestamptz DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_lost delivery.live_sessions;
  v_id uuid;
  v_ends timestamptz;
BEGIN
  SELECT * INTO v_lost FROM delivery.live_sessions WHERE id = p_lost_session_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Lost session % not found', p_lost_session_id USING ERRCODE = 'no_data_found';
  END IF;
  IF v_lost.status <> 'lost' OR v_lost.lost_at IS NULL THEN
    RAISE EXCEPTION 'Only a lost session can be replaced'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_session_lost';
  END IF;
  IF p_starts_at > v_lost.lost_at + make_interval(days => delivery.setting_int('delivery.session.replacement_days', 7)) THEN
    RAISE EXCEPTION 'A replacement must be held within % days of the lost session',
      delivery.setting_int('delivery.session.replacement_days', 7)
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_replacement_window';
  END IF;

  v_ends := COALESCE(p_ends_at, p_starts_at + (v_lost.ends_at - v_lost.starts_at));

  IF delivery.overlapping_session(v_lost.instructor_id, p_starts_at, v_ends) THEN
    RAISE EXCEPTION 'The instructor already has an overlapping live session'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_session_overlap';
  END IF;

  INSERT INTO delivery.live_sessions (
    level_run_id, course_id, section_id, instructor_id, starts_at, ends_at,
    adapter, kind, replaces_session_id, status
  ) VALUES (
    v_lost.level_run_id, v_lost.course_id, v_lost.section_id, v_lost.instructor_id,
    p_starts_at, v_ends, v_lost.adapter, 'replacement', p_lost_session_id, 'scheduled'
  ) RETURNING id INTO v_id;

  INSERT INTO platform.outbox (event_type, payload)
  VALUES ('delivery.live_session.replacement', jsonb_build_object(
    'lost_session_id', p_lost_session_id, 'replacement_session_id', v_id,
    'starts_at', p_starts_at
  ));

  PERFORM core.audit('LIVE_SESSION_REPLACED', 'delivery.live_sessions', v_id, NULL,
    jsonb_build_object('replaces_session_id', p_lost_session_id, 'starts_at', p_starts_at));

  RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION delivery.session_counts_delivered(p_session_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT EXISTS (
    SELECT 1 FROM delivery.live_sessions s
    WHERE s.id = p_session_id AND s.status = 'completed'
  ) OR EXISTS (
    SELECT 1 FROM delivery.live_sessions s
    JOIN delivery.live_sessions lost ON lost.id = s.replaces_session_id
    WHERE s.replaces_session_id = p_session_id
      AND lost.status = 'lost'
      AND lost.lost_at IS NOT NULL
      AND s.starts_at <= lost.lost_at + make_interval(days => delivery.setting_int('delivery.session.replacement_days', 7))
      AND s.status IN ('scheduled', 'live', 'completed')
  );
$$;

-- ============================================================
-- DEMAND SHEET AND ASSIGNMENT ENGINE (D96, D89)
-- ============================================================
CREATE OR REPLACE FUNCTION delivery.build_demand_sheet(p_run_list_id uuid)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_list academic.run_lists;
  v_sheet_id uuid;
  v_item record;
  v_slot record;
  v_sections int;
  v_committed int;
  v_deliveries int;
  v_mentors int;
  v_sample int;
BEGIN
  IF auth.uid() IS NOT NULL
     AND NOT (core.has_role('ProgrammeLead') OR core.has_role('AcademicDirector') OR core.has_role('Registrar')) THEN
    RAISE EXCEPTION 'Only the Programme Lead, Registrar or Academic Director can build a demand sheet'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  SELECT * INTO v_list FROM academic.run_lists WHERE id = p_run_list_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Run list % not found', p_run_list_id USING ERRCODE = 'no_data_found';
  END IF;

  INSERT INTO delivery.demand_sheets (intake_id, run_list_id, status, created_by)
  VALUES (v_list.intake_id, p_run_list_id, 'built', auth.uid())
  ON CONFLICT (intake_id, run_list_id) DO UPDATE
    SET status = 'built', created_by = COALESCE(delivery.demand_sheets.created_by, EXCLUDED.created_by),
        updated_at = now()
  RETURNING id INTO v_sheet_id;

  -- approved: rebuilding a demand sheet replaces its generated lines.
  DELETE FROM delivery.demand_lines WHERE sheet_id = v_sheet_id;

  FOR v_item IN
    SELECT i.level_run_id, i.committed_count
    FROM academic.run_list_items i
    WHERE i.run_list_id = p_run_list_id AND i.decision = 'go'
  LOOP
    v_committed := COALESCE(v_item.committed_count, 0);
    v_sections := GREATEST(1, CEIL(v_committed::numeric / delivery.setting_int('section.cap', 30)));
    v_mentors := CASE WHEN v_sections <= 2 AND v_committed <= 30 THEN 1 ELSE v_sections END;
    v_sample := v_sections * delivery.setting_int('assessment.moderation.min_sample', 5);

    FOR v_slot IN
      SELECT s.course_ref, s.is_cross_listed
      FROM academic.level_course_slots s
      WHERE s.level_id = delivery.run_level_id(v_item.level_run_id)
    LOOP
      v_deliveries := CASE WHEN v_slot.is_cross_listed THEN 1 ELSE v_sections END;
      INSERT INTO delivery.demand_lines (
        sheet_id, level_run_id, course_id, sections, deliveries, mentors, markers, moderation_sample
      ) VALUES (
        v_sheet_id, v_item.level_run_id, v_slot.course_ref, v_sections, v_deliveries,
        v_mentors, v_sections, v_sample
      )
      ON CONFLICT (sheet_id, level_run_id, course_id) DO UPDATE
        SET sections = EXCLUDED.sections,
            deliveries = EXCLUDED.deliveries,
            mentors = EXCLUDED.mentors,
            markers = EXCLUDED.markers,
            moderation_sample = EXCLUDED.moderation_sample;
    END LOOP;
  END LOOP;

  PERFORM core.audit('DEMAND_SHEET_BUILT', 'delivery.demand_sheets', v_sheet_id, NULL,
    jsonb_build_object('run_list_id', p_run_list_id));

  RETURN v_sheet_id;
END;
$$;

CREATE OR REPLACE FUNCTION delivery.propose_assignment(
  p_user_id uuid,
  p_role delivery.assignment_role,
  p_level_run_id uuid,
  p_course_id uuid,
  p_section_id uuid DEFAULT NULL,
  p_weekly_hours numeric DEFAULT 0,
  p_premium_pct numeric DEFAULT 0,
  p_premium_reason text DEFAULT NULL,
  p_rate_snapshot jsonb DEFAULT '{}'::jsonb
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_id uuid;
  v_active int;
  v_hours numeric;
  v_limit int;
  v_template text;
  v_onboarding int;
BEGIN
  IF auth.uid() IS NOT NULL
     AND NOT (core.has_role('ProgrammeLead') OR core.has_role('AcademicDirector')) THEN
    RAISE EXCEPTION 'Only the Programme Lead or Academic Director can propose an assignment'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  IF NOT delivery.run_is_approved(p_level_run_id) THEN
    RAISE EXCEPTION 'No assignment exists for a run that is not approved'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_run_approved';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM academic.level_course_slots s
    WHERE s.level_id = delivery.run_level_id(p_level_run_id)
      AND s.course_ref = p_course_id
  ) THEN
    RAISE EXCEPTION 'The course is not attached to this run level'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_course_run';
  END IF;

  IF p_role IN ('instructor', 'marker', 'backup') THEN
    IF NOT EXISTS (
      SELECT 1 FROM delivery.qualifications q
      WHERE q.user_id = p_user_id AND q.course_id = p_course_id
        AND q.approved_by_pl IS NOT NULL AND q.approved_by_cql IS NOT NULL
    ) THEN
      RAISE EXCEPTION 'The person is not qualified for this course'
        USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_qualification';
    END IF;
  ELSE
    IF NOT EXISTS (
      SELECT 1 FROM delivery.pool_members pm
      WHERE pm.user_id = p_user_id AND pm.role_type = 'mentor'
        AND pm.status IN ('listed', 'probation', 'onboarding')
    ) THEN
      RAISE EXCEPTION 'The mentor is not in the pool'
        USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_pool_member';
    END IF;
  END IF;

  SELECT COUNT(DISTINCT module) INTO v_onboarding
  FROM delivery.onboarding_completions WHERE user_id = p_user_id;
  IF v_onboarding < delivery.setting_int('delivery.onboarding.modules', 5) THEN
    RAISE EXCEPTION 'The person has not completed onboarding'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_onboarding';
  END IF;

  v_template := CASE WHEN p_role = 'mentor' THEN 'mentor' ELSE 'instructor' END;
  IF NOT EXISTS (
    SELECT 1 FROM platform.agreement_acceptances a
    WHERE a.user_id = p_user_id AND a.template_code = v_template
  ) THEN
    RAISE EXCEPTION 'The person has no accepted contract'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_contract';
  END IF;

  IF core.is_recused(p_user_id, 'course:' || p_course_id::text)
     OR core.is_recused(p_user_id, 'run:' || p_level_run_id::text) THEN
    RAISE EXCEPTION 'A recusal fact blocks this assignment'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_recusal';
  END IF;

  IF p_role = 'instructor' THEN
    SELECT COUNT(*) INTO v_active
    FROM delivery.assignments a
    WHERE a.user_id = p_user_id AND a.role = 'instructor'
      AND a.status IN ('proposed', 'accepted', 'confirmed');

    v_limit := delivery.assignment_limit(p_user_id);
    IF v_active >= v_limit THEN
      RAISE EXCEPTION 'The instructor already has % simultaneous deliveries; the limit is %', v_active, v_limit
        USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_delivery_limit';
    END IF;

    SELECT COALESCE(SUM(a.weekly_hours), 0) INTO v_hours
    FROM delivery.assignments a
    WHERE a.user_id = p_user_id
      AND a.status IN ('proposed', 'accepted', 'confirmed');

    IF v_hours + p_weekly_hours > delivery.setting_numeric('delivery.assignment.weekly_hours', 12) THEN
      RAISE EXCEPTION 'The assignment would exceed the weekly hour cap'
        USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_weekly_hours';
    END IF;
  END IF;

  IF p_role = 'mentor' THEN
    SELECT COUNT(*) INTO v_active
    FROM delivery.assignments a
    WHERE a.user_id = p_user_id AND a.role = 'mentor'
      AND a.status IN ('proposed', 'accepted', 'confirmed');

    v_limit := delivery.setting_int('delivery.mentor.groups', 5);
    IF v_active >= v_limit
       AND NOT EXISTS (
         SELECT 1 FROM delivery.pool_members pm
         WHERE pm.user_id = p_user_id AND pm.role_type = 'mentor' AND pm.cleared_at IS NOT NULL
       ) THEN
      RAISE EXCEPTION 'The mentor already has % groups; the limit is %', v_active, v_limit
        USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_mentor_limit';
    END IF;
  END IF;

  IF p_premium_pct > delivery.setting_numeric('delivery.premium.max_pct', 50) THEN
    RAISE EXCEPTION 'A scarcity premium above % percent is refused', delivery.setting_numeric('delivery.premium.max_pct', 50)
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_premium_max';
  END IF;
  IF p_premium_pct > 0 AND COALESCE(trim(p_premium_reason), '') = '' THEN
    RAISE EXCEPTION 'A scarcity premium needs a reason'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_premium_reason';
  END IF;

  INSERT INTO delivery.assignments (
    user_id, role, level_run_id, course_id, section_id, status, proposed_by,
    rate_snapshot, weekly_hours, premium_pct
  ) VALUES (
    p_user_id, p_role, p_level_run_id, p_course_id, p_section_id, 'proposed', auth.uid(),
    p_rate_snapshot, p_weekly_hours, p_premium_pct
  ) RETURNING id INTO v_id;

  IF p_premium_pct > 0 THEN
    INSERT INTO delivery.premium_log (assignment_id, premium_pct, reason, proposed_by)
    VALUES (v_id, p_premium_pct, p_premium_reason, auth.uid());
  END IF;

  INSERT INTO platform.outbox (event_type, payload)
  VALUES ('delivery.assignment.proposed', jsonb_build_object(
    'assignment_id', v_id, 'user_id', p_user_id, 'role', p_role,
    'level_run_id', p_level_run_id, 'course_id', p_course_id
  ));

  PERFORM core.audit('ASSIGNMENT_PROPOSED', 'delivery.assignments', v_id, NULL,
    jsonb_build_object('user_id', p_user_id, 'role', p_role, 'premium_pct', p_premium_pct));

  RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION delivery.respond_assignment(p_assignment_id uuid, p_accept boolean)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_assignment delivery.assignments;
BEGIN
  SELECT * INTO v_assignment FROM delivery.assignments WHERE id = p_assignment_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Assignment % not found', p_assignment_id USING ERRCODE = 'no_data_found';
  END IF;
  IF auth.uid() IS NOT NULL AND auth.uid() <> v_assignment.user_id THEN
    RAISE EXCEPTION 'Only the named person can respond to this assignment'
      USING ERRCODE = 'insufficient_privilege';
  END IF;
  IF v_assignment.status <> 'proposed' THEN
    RAISE EXCEPTION 'Only a proposed assignment can be answered'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_assignment_status';
  END IF;

  UPDATE delivery.assignments
  SET status = CASE WHEN p_accept THEN 'accepted' ELSE 'declined' END,
      accepted_at = CASE WHEN p_accept THEN now() ELSE NULL END,
      updated_at = now()
  WHERE id = p_assignment_id;

  INSERT INTO platform.outbox (event_type, payload)
  VALUES (CASE WHEN p_accept THEN 'delivery.assignment.accepted' ELSE 'delivery.assignment.declined' END,
    jsonb_build_object('assignment_id', p_assignment_id, 'user_id', v_assignment.user_id));

  PERFORM core.audit('ASSIGNMENT_RESPONDED', 'delivery.assignments', p_assignment_id, NULL,
    jsonb_build_object('accepted', p_accept));
END;
$$;

CREATE OR REPLACE FUNCTION delivery.approve_assignment_cost(p_assignment_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF auth.uid() IS NOT NULL AND NOT core.has_role('FinanceOfficer') THEN
    RAISE EXCEPTION 'Only the Finance Officer can approve an assignment cost'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  UPDATE delivery.assignments
  SET finance_approved_by = auth.uid(), finance_approved_at = now(), updated_at = now()
  WHERE id = p_assignment_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Assignment % not found', p_assignment_id USING ERRCODE = 'no_data_found';
  END IF;

  UPDATE delivery.premium_log
  SET finance_approved_by = auth.uid(), approved_at = now()
  WHERE assignment_id = p_assignment_id AND finance_approved_by IS NULL;

  PERFORM core.audit('ASSIGNMENT_COST_APPROVED', 'delivery.assignments', p_assignment_id, NULL, NULL);
END;
$$;

CREATE OR REPLACE FUNCTION delivery.confirm_assignments(p_level_run_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_missing int;
  v_backup_missing int;
BEGIN
  IF auth.uid() IS NOT NULL
     AND NOT (core.has_role('ProgrammeLead') OR core.has_role('AcademicDirector')) THEN
    RAISE EXCEPTION 'Only the Programme Lead or Academic Director can confirm assignments'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  SELECT COUNT(*) INTO v_missing
  FROM delivery.assignments
  WHERE level_run_id = p_level_run_id
    AND status IN ('proposed', 'accepted')
    AND (finance_approved_by IS NULL OR status <> 'accepted');

  IF v_missing > 0 THEN
    RAISE EXCEPTION 'Every assignment must be accepted and cost-approved before confirmation'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_assignment_ready';
  END IF;

  SELECT COUNT(*) INTO v_backup_missing
  FROM delivery.assignments i
  WHERE i.level_run_id = p_level_run_id
    AND i.role = 'instructor'
    AND i.status = 'accepted'
    AND NOT EXISTS (
      SELECT 1 FROM delivery.assignments b
      WHERE b.level_run_id = i.level_run_id
        AND b.course_id = i.course_id
        AND COALESCE(b.section_id, '00000000-0000-0000-0000-000000000000'::uuid)
            = COALESCE(i.section_id, '00000000-0000-0000-0000-000000000000'::uuid)
        AND b.role = 'backup'
    );

  IF v_backup_missing > 0 THEN
    RAISE EXCEPTION 'Every delivery needs a named backup'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_assignment_backup';
  END IF;

  UPDATE delivery.assignments
  SET status = 'confirmed', confirmed_at = now(), updated_at = now()
  WHERE level_run_id = p_level_run_id AND status = 'accepted';

  INSERT INTO platform.outbox (event_type, payload)
  VALUES ('delivery.assignments.confirmed', jsonb_build_object('level_run_id', p_level_run_id));

  PERFORM core.audit('ASSIGNMENTS_CONFIRMED', 'delivery.assignments', NULL, NULL,
    jsonb_build_object('level_run_id', p_level_run_id));
END;
$$;

CREATE OR REPLACE FUNCTION delivery.clear_instructor_limit(p_user_id uuid, p_reason text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF auth.uid() IS NOT NULL
     AND NOT (core.has_role('ProgrammeLead') OR core.has_role('AcademicDirector')) THEN
    RAISE EXCEPTION 'Only the Programme Lead or Academic Director can clear a limit'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  UPDATE delivery.pool_members
  SET cleared_at = now(), cleared_by = auth.uid(), updated_at = now()
  WHERE user_id = p_user_id AND role_type = 'instructor';

  PERFORM core.audit('INSTRUCTOR_LIMIT_CLEARED', 'delivery.pool_members', NULL, NULL,
    jsonb_build_object('user_id', p_user_id, 'reason', p_reason));
END;
$$;

CREATE OR REPLACE FUNCTION delivery.clear_mentor_limit(p_user_id uuid, p_reason text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF auth.uid() IS NOT NULL
     AND NOT (core.has_role('ProgrammeLead') OR core.has_role('AcademicDirector')) THEN
    RAISE EXCEPTION 'Only the Programme Lead or Academic Director can clear a limit'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  UPDATE delivery.pool_members
  SET cleared_at = now(), cleared_by = auth.uid(), updated_at = now()
  WHERE user_id = p_user_id AND role_type = 'mentor';

  PERFORM core.audit('MENTOR_LIMIT_CLEARED', 'delivery.pool_members', NULL, NULL,
    jsonb_build_object('user_id', p_user_id, 'reason', p_reason));
END;
$$;

-- ============================================================
-- COMMUNITY REPORTS (CF12)
-- ============================================================
CREATE OR REPLACE FUNCTION delivery.report_post(
  p_post_id uuid,
  p_reason text,
  p_confidential boolean DEFAULT false,
  p_accused_user_id uuid DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_thread delivery.forum_threads;
  v_space_id uuid;
  v_id uuid;
BEGIN
  SELECT t.* INTO v_thread
  FROM delivery.forum_posts p
  JOIN delivery.forum_threads t ON t.id = p.thread_id
  WHERE p.id = p_post_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Forum post % not found', p_post_id USING ERRCODE = 'no_data_found';
  END IF;

  IF auth.uid() IS NOT NULL
     AND NOT (delivery.student_has_course_access(auth.uid(), v_thread.course_id)
              OR delivery.assigned_to_run(auth.uid(), v_thread.level_run_id)
              OR core.has_role('Support') OR core.has_role('ProgrammeLead')
              OR core.has_role('AcademicDirector')) THEN
    RAISE EXCEPTION 'Not allowed to report this post' USING ERRCODE = 'insufficient_privilege';
  END IF;

  SELECT id INTO v_space_id FROM delivery.community_spaces WHERE level_run_id = v_thread.level_run_id;
  IF v_space_id IS NULL THEN
    INSERT INTO delivery.community_spaces (level_run_id) VALUES (v_thread.level_run_id)
    RETURNING id INTO v_space_id;
  END IF;

  INSERT INTO delivery.community_reports (
    space_id, post_id, reporter_id, accused_user_id, reason, confidential
  ) VALUES (
    v_space_id, p_post_id, COALESCE(auth.uid(), p_accused_user_id), p_accused_user_id, p_reason, p_confidential
  ) RETURNING id INTO v_id;

  INSERT INTO platform.outbox (event_type, payload)
  VALUES ('delivery.community.report', jsonb_build_object(
    'report_id', v_id, 'post_id', p_post_id, 'space_id', v_space_id,
    'confidential', p_confidential, 'target', 'Support'
  ));

  PERFORM core.audit('COMMUNITY_REPORT_OPENED', 'delivery.community_reports', v_id, NULL,
    jsonb_build_object('post_id', p_post_id, 'confidential', p_confidential));

  RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION delivery.acknowledge_report(p_report_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_report delivery.community_reports;
BEGIN
  IF auth.uid() IS NOT NULL
     AND NOT (core.has_role('Support') OR core.has_role('ProgrammeLead') OR core.has_role('AcademicDirector')) THEN
    RAISE EXCEPTION 'Only Support, a Programme Lead or the Academic Director can acknowledge a report'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  SELECT * INTO v_report FROM delivery.community_reports WHERE id = p_report_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Report % not found', p_report_id USING ERRCODE = 'no_data_found';
  END IF;

  UPDATE delivery.community_reports
  SET status = 'acknowledged',
      acknowledged_at = now(),
      acknowledged_by = auth.uid(),
      sla_met = now() <= created_at + make_interval(days => delivery.setting_int('delivery.community.report_ack_days', 2))
  WHERE id = p_report_id;

  PERFORM core.audit('COMMUNITY_REPORT_ACKNOWLEDGED', 'delivery.community_reports', p_report_id, NULL, NULL);
END;
$$;

CREATE OR REPLACE FUNCTION delivery.report_ack_within_sla(p_report_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT COALESCE((SELECT sla_met FROM delivery.community_reports WHERE id = p_report_id), false);
$$;

-- ============================================================
-- COURSE EVALUATION (D55)
-- ============================================================
CREATE OR REPLACE FUNCTION delivery.open_evaluation(
  p_level_run_id uuid,
  p_course_id uuid,
  p_opens_at timestamptz DEFAULT now(),
  p_closes_at timestamptz DEFAULT now() + interval '14 days'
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
     AND NOT (core.has_role('CurriculumQualityLead') OR core.has_role('ProgrammeLead')
              OR core.has_role('AcademicDirector')) THEN
    RAISE EXCEPTION 'Not allowed to open this evaluation' USING ERRCODE = 'insufficient_privilege';
  END IF;

  INSERT INTO delivery.evaluation_forms (level_run_id, course_id, opens_at, closes_at, status)
  VALUES (p_level_run_id, p_course_id, p_opens_at, p_closes_at, 'open')
  RETURNING id INTO v_id;

  PERFORM core.audit('EVALUATION_OPENED', 'delivery.evaluation_forms', v_id, NULL,
    jsonb_build_object('level_run_id', p_level_run_id, 'course_id', p_course_id));

  RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION delivery.submit_evaluation(
  p_form_id uuid,
  p_score int,
  p_comments text DEFAULT NULL
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_form delivery.evaluation_forms;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = 'insufficient_privilege';
  END IF;

  SELECT * INTO v_form FROM delivery.evaluation_forms WHERE id = p_form_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Evaluation form % not found', p_form_id USING ERRCODE = 'no_data_found';
  END IF;
  IF v_form.status <> 'open' OR now() < v_form.opens_at OR now() > v_form.closes_at THEN
    RAISE EXCEPTION 'The evaluation window is not open'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_evaluation_window';
  END IF;
  IF NOT delivery.student_has_course_access(auth.uid(), v_form.course_id) THEN
    RAISE EXCEPTION 'The student does not have access to this course'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  INSERT INTO delivery.evaluation_submissions (form_id, user_id) VALUES (p_form_id, auth.uid());

  INSERT INTO delivery.evaluation_responses (form_id, course_id, instructor_id, score, comments)
  VALUES (p_form_id, v_form.course_id, v_form.instructor_id, p_score, p_comments);
END;
$$;

CREATE OR REPLACE FUNCTION delivery.evaluation_aggregate(
  p_course_id uuid,
  p_instructor_id uuid DEFAULT NULL
)
RETURNS TABLE (course_id uuid, instructor_id uuid, response_count bigint, avg_score numeric)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_user uuid := auth.uid();
  v_count bigint;
  v_threshold int := delivery.setting_int('delivery.evaluation.response_threshold', 5);
BEGIN
  IF v_user IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = 'insufficient_privilege';
  END IF;

  IF core.has_role('CurriculumQualityLead') OR core.has_role('ProgrammeLead') OR core.has_role('AcademicDirector') THEN
    RETURN QUERY
    SELECT r.course_id, r.instructor_id, COUNT(*), ROUND(AVG(r.score), 2)
    FROM delivery.evaluation_responses r
    WHERE r.course_id = p_course_id
      AND (p_instructor_id IS NULL OR r.instructor_id = p_instructor_id)
    GROUP BY r.course_id, r.instructor_id;
    RETURN;
  END IF;

  IF core.has_role('Instructor') THEN
    IF NOT delivery.assigned_to_course(v_user, p_course_id) THEN
      RAISE EXCEPTION 'An instructor can only read aggregates for their own courses'
        USING ERRCODE = 'insufficient_privilege';
    END IF;

    SELECT COUNT(*) INTO v_count
    FROM delivery.evaluation_responses r
    WHERE r.course_id = p_course_id
      AND (p_instructor_id IS NULL OR r.instructor_id = p_instructor_id);

    IF v_count < v_threshold THEN
      RETURN;
    END IF;

    RETURN QUERY
    SELECT r.course_id, r.instructor_id, COUNT(*), ROUND(AVG(r.score), 2)
    FROM delivery.evaluation_responses r
    WHERE r.course_id = p_course_id
      AND (p_instructor_id IS NULL OR r.instructor_id = p_instructor_id)
    GROUP BY r.course_id, r.instructor_id;
    RETURN;
  END IF;

  RAISE EXCEPTION 'Not allowed to read evaluation aggregates' USING ERRCODE = 'insufficient_privilege';
END;
$$;

-- ============================================================
-- RLS HELPERS
-- ============================================================
CREATE OR REPLACE FUNCTION delivery.student_has_run_access(p_user_id uuid, p_level_run_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT EXISTS (
    SELECT 1 FROM academic.student_level_progress p
    WHERE p.student_id = p_user_id
      AND p.level_run_id = p_level_run_id
      AND p.access IN ('fee_cleared', 'full')
      AND p.status = 'active'
  );
$$;

CREATE OR REPLACE FUNCTION delivery.can_read_course(p_user_id uuid, p_course_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT core.has_role('AcademicDirector')
      OR core.has_role('CurriculumQualityLead')
      OR (core.has_role('ProgrammeLead') AND core.in_scope('Domain', (SELECT domain_id FROM delivery.courses WHERE id = p_course_id)))
      OR EXISTS (SELECT 1 FROM delivery.courses c WHERE c.id = p_course_id AND c.owner_id = p_user_id)
      OR delivery.assigned_to_course(p_user_id, p_course_id)
      OR delivery.student_has_course_access(p_user_id, p_course_id);
$$;

CREATE OR REPLACE FUNCTION delivery.can_manage_course(p_user_id uuid, p_course_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT core.has_role('AcademicDirector')
      OR core.has_role('CurriculumQualityLead')
      OR EXISTS (SELECT 1 FROM delivery.courses c WHERE c.id = p_course_id AND c.owner_id = p_user_id);
$$;

CREATE OR REPLACE FUNCTION delivery.can_read_run(p_user_id uuid, p_level_run_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT core.has_role('AcademicDirector')
      OR core.has_role('Registrar')
      OR core.has_role('ExaminationOfficer')
      OR core.has_role('Support')
      OR (core.has_role('ProgrammeLead') AND core.in_scope('ProgrammeFamily', (SELECT family_id FROM academic.level_runs WHERE id = p_level_run_id)))
      OR delivery.assigned_to_run(p_user_id, p_level_run_id)
      OR delivery.student_has_run_access(p_user_id, p_level_run_id);
$$;

CREATE OR REPLACE FUNCTION delivery.can_read_section(p_user_id uuid, p_section_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT delivery.can_read_run(p_user_id, (SELECT level_run_id FROM academic.sections WHERE id = p_section_id));
$$;

-- ============================================================
-- TRIGGERS
-- ============================================================
DROP TRIGGER IF EXISTS touch_delivery_courses ON delivery.courses;
CREATE TRIGGER touch_delivery_courses
  BEFORE UPDATE ON delivery.courses
  FOR EACH ROW EXECUTE FUNCTION delivery.touch_updated_at();
DROP TRIGGER IF EXISTS touch_delivery_course_versions ON delivery.course_versions;
CREATE TRIGGER touch_delivery_course_versions
  BEFORE UPDATE ON delivery.course_versions
  FOR EACH ROW EXECUTE FUNCTION delivery.touch_updated_at();
DROP TRIGGER IF EXISTS touch_delivery_pool_members ON delivery.pool_members;
CREATE TRIGGER touch_delivery_pool_members
  BEFORE UPDATE ON delivery.pool_members
  FOR EACH ROW EXECUTE FUNCTION delivery.touch_updated_at();
DROP TRIGGER IF EXISTS touch_delivery_assignments ON delivery.assignments;
CREATE TRIGGER touch_delivery_assignments
  BEFORE UPDATE ON delivery.assignments
  FOR EACH ROW EXECUTE FUNCTION delivery.touch_updated_at();
DROP TRIGGER IF EXISTS touch_delivery_demand_sheets ON delivery.demand_sheets;
CREATE TRIGGER touch_delivery_demand_sheets
  BEFORE UPDATE ON delivery.demand_sheets
  FOR EACH ROW EXECUTE FUNCTION delivery.touch_updated_at();

DROP TRIGGER IF EXISTS audit_delivery_courses ON delivery.courses;
CREATE TRIGGER audit_delivery_courses
  AFTER INSERT OR UPDATE OR DELETE ON delivery.courses
  FOR EACH ROW EXECUTE FUNCTION core.audit_trigger();
DROP TRIGGER IF EXISTS audit_delivery_course_versions ON delivery.course_versions;
CREATE TRIGGER audit_delivery_course_versions
  AFTER INSERT OR UPDATE OR DELETE ON delivery.course_versions
  FOR EACH ROW EXECUTE FUNCTION core.audit_trigger();
DROP TRIGGER IF EXISTS audit_delivery_course_reviews ON delivery.course_reviews;
CREATE TRIGGER audit_delivery_course_reviews
  AFTER INSERT OR UPDATE OR DELETE ON delivery.course_reviews
  FOR EACH ROW EXECUTE FUNCTION core.audit_trigger();
DROP TRIGGER IF EXISTS audit_delivery_qualifications ON delivery.qualifications;
CREATE TRIGGER audit_delivery_qualifications
  AFTER INSERT OR UPDATE OR DELETE ON delivery.qualifications
  FOR EACH ROW EXECUTE FUNCTION core.audit_trigger();
DROP TRIGGER IF EXISTS audit_delivery_pool_members ON delivery.pool_members;
CREATE TRIGGER audit_delivery_pool_members
  AFTER INSERT OR UPDATE OR DELETE ON delivery.pool_members
  FOR EACH ROW EXECUTE FUNCTION core.audit_trigger();
DROP TRIGGER IF EXISTS audit_delivery_assignments ON delivery.assignments;
CREATE TRIGGER audit_delivery_assignments
  AFTER INSERT OR UPDATE OR DELETE ON delivery.assignments
  FOR EACH ROW EXECUTE FUNCTION core.audit_trigger();
DROP TRIGGER IF EXISTS audit_delivery_demand_sheets ON delivery.demand_sheets;
CREATE TRIGGER audit_delivery_demand_sheets
  AFTER INSERT OR UPDATE OR DELETE ON delivery.demand_sheets
  FOR EACH ROW EXECUTE FUNCTION core.audit_trigger();
DROP TRIGGER IF EXISTS audit_delivery_live_sessions ON delivery.live_sessions;
CREATE TRIGGER audit_delivery_live_sessions
  AFTER INSERT OR UPDATE OR DELETE ON delivery.live_sessions
  FOR EACH ROW EXECUTE FUNCTION core.audit_trigger();
DROP TRIGGER IF EXISTS audit_delivery_community_reports ON delivery.community_reports;
CREATE TRIGGER audit_delivery_community_reports
  AFTER INSERT OR UPDATE OR DELETE ON delivery.community_reports
  FOR EACH ROW EXECUTE FUNCTION core.audit_trigger();
DROP TRIGGER IF EXISTS audit_delivery_evaluation_forms ON delivery.evaluation_forms;
CREATE TRIGGER audit_delivery_evaluation_forms
  AFTER INSERT OR UPDATE OR DELETE ON delivery.evaluation_forms
  FOR EACH ROW EXECUTE FUNCTION core.audit_trigger();

CREATE OR REPLACE FUNCTION delivery.can_read_course_version(p_user_id uuid, p_version_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT EXISTS (
    SELECT 1
    FROM delivery.course_versions cv
    WHERE cv.id = p_version_id
      AND (
        core.has_role('AcademicDirector')
        OR core.has_role('CurriculumQualityLead')
        OR core.has_role('ProgrammeLead')
        OR delivery.assigned_to_course(p_user_id, cv.course_id)
        OR EXISTS (SELECT 1 FROM delivery.courses c WHERE c.id = cv.course_id AND c.owner_id = p_user_id)
        OR (cv.status = 'published' AND delivery.student_has_course_access(p_user_id, cv.course_id))
      )
  );
$$;

CREATE OR REPLACE FUNCTION delivery.can_manage_course_version(p_user_id uuid, p_version_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT EXISTS (
    SELECT 1 FROM delivery.course_versions cv
    WHERE cv.id = p_version_id
      AND delivery.can_manage_course(p_user_id, cv.course_id)
  );
$$;

-- ============================================================
-- ROW LEVEL SECURITY
-- ============================================================
ALTER TABLE delivery.courses ENABLE ROW LEVEL SECURITY;
ALTER TABLE delivery.course_versions ENABLE ROW LEVEL SECURITY;
ALTER TABLE delivery.modules ENABLE ROW LEVEL SECURITY;
ALTER TABLE delivery.lessons ENABLE ROW LEVEL SECURITY;
ALTER TABLE delivery.lesson_assets ENABLE ROW LEVEL SECURITY;
ALTER TABLE delivery.course_licences ENABLE ROW LEVEL SECURITY;
ALTER TABLE delivery.course_links ENABLE ROW LEVEL SECURITY;
ALTER TABLE delivery.course_reviews ENABLE ROW LEVEL SECURITY;
ALTER TABLE delivery.takedown_cases ENABLE ROW LEVEL SECURITY;
ALTER TABLE delivery.annual_reviews ENABLE ROW LEVEL SECURITY;
ALTER TABLE delivery.qualifications ENABLE ROW LEVEL SECURITY;
ALTER TABLE delivery.pool_members ENABLE ROW LEVEL SECURITY;
ALTER TABLE delivery.pool_applications ENABLE ROW LEVEL SECURITY;
ALTER TABLE delivery.onboarding_completions ENABLE ROW LEVEL SECURITY;
ALTER TABLE delivery.demand_sheets ENABLE ROW LEVEL SECURITY;
ALTER TABLE delivery.demand_lines ENABLE ROW LEVEL SECURITY;
ALTER TABLE delivery.assignments ENABLE ROW LEVEL SECURITY;
ALTER TABLE delivery.premium_log ENABLE ROW LEVEL SECURITY;
ALTER TABLE delivery.live_sessions ENABLE ROW LEVEL SECURITY;
ALTER TABLE delivery.attendance_events ENABLE ROW LEVEL SECURITY;
ALTER TABLE delivery.watch_progress ENABLE ROW LEVEL SECURITY;
ALTER TABLE delivery.session_recordings ENABLE ROW LEVEL SECURITY;
ALTER TABLE delivery.playback_tokens ENABLE ROW LEVEL SECURITY;
ALTER TABLE delivery.forum_threads ENABLE ROW LEVEL SECURITY;
ALTER TABLE delivery.forum_posts ENABLE ROW LEVEL SECURITY;
ALTER TABLE delivery.announcements ENABLE ROW LEVEL SECURITY;
ALTER TABLE delivery.community_spaces ENABLE ROW LEVEL SECURITY;
ALTER TABLE delivery.community_reports ENABLE ROW LEVEL SECURITY;
ALTER TABLE delivery.evaluation_forms ENABLE ROW LEVEL SECURITY;
ALTER TABLE delivery.evaluation_submissions ENABLE ROW LEVEL SECURITY;
ALTER TABLE delivery.evaluation_responses ENABLE ROW LEVEL SECURITY;
ALTER TABLE delivery.offline_packages ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS courses_read ON delivery.courses;
CREATE POLICY courses_read ON delivery.courses
  FOR SELECT TO authenticated USING (delivery.can_read_course(auth.uid(), id));
DROP POLICY IF EXISTS courses_manage ON delivery.courses;
CREATE POLICY courses_manage ON delivery.courses
  FOR ALL TO authenticated
  USING (delivery.can_manage_course(auth.uid(), id))
  WITH CHECK (delivery.can_manage_course(auth.uid(), id));

DROP POLICY IF EXISTS course_versions_read ON delivery.course_versions;
CREATE POLICY course_versions_read ON delivery.course_versions
  FOR SELECT TO authenticated USING (delivery.can_read_course_version(auth.uid(), id));
DROP POLICY IF EXISTS course_versions_manage ON delivery.course_versions;
CREATE POLICY course_versions_manage ON delivery.course_versions
  FOR ALL TO authenticated
  USING (delivery.can_manage_course_version(auth.uid(), id))
  WITH CHECK (delivery.can_manage_course_version(auth.uid(), id));

DROP POLICY IF EXISTS modules_read ON delivery.modules;
CREATE POLICY modules_read ON delivery.modules
  FOR SELECT TO authenticated USING (delivery.can_read_course_version(auth.uid(), course_version_id));
DROP POLICY IF EXISTS modules_manage ON delivery.modules;
CREATE POLICY modules_manage ON delivery.modules
  FOR ALL TO authenticated
  USING (delivery.can_manage_course_version(auth.uid(), course_version_id))
  WITH CHECK (delivery.can_manage_course_version(auth.uid(), course_version_id));

DROP POLICY IF EXISTS lessons_read ON delivery.lessons;
CREATE POLICY lessons_read ON delivery.lessons
  FOR SELECT TO authenticated
  USING (EXISTS (
    SELECT 1 FROM delivery.modules m
    WHERE m.id = module_id AND delivery.can_read_course_version(auth.uid(), m.course_version_id)
  ));
DROP POLICY IF EXISTS lessons_manage ON delivery.lessons;
CREATE POLICY lessons_manage ON delivery.lessons
  FOR ALL TO authenticated
  USING (EXISTS (
    SELECT 1 FROM delivery.modules m
    WHERE m.id = module_id AND delivery.can_manage_course_version(auth.uid(), m.course_version_id)
  ))
  WITH CHECK (EXISTS (
    SELECT 1 FROM delivery.modules m
    WHERE m.id = module_id AND delivery.can_manage_course_version(auth.uid(), m.course_version_id)
  ));

DROP POLICY IF EXISTS lesson_assets_staff ON delivery.lesson_assets;
CREATE POLICY lesson_assets_staff ON delivery.lesson_assets
  FOR ALL TO authenticated
  USING (EXISTS (
    SELECT 1 FROM delivery.lessons le
    JOIN delivery.modules m ON m.id = le.module_id
    WHERE le.id = lesson_id AND delivery.can_manage_course_version(auth.uid(), m.course_version_id)
  ))
  WITH CHECK (EXISTS (
    SELECT 1 FROM delivery.lessons le
    JOIN delivery.modules m ON m.id = le.module_id
    WHERE le.id = lesson_id AND delivery.can_manage_course_version(auth.uid(), m.course_version_id)
  ));
DROP POLICY IF EXISTS lesson_assets_read ON delivery.lesson_assets;
CREATE POLICY lesson_assets_read ON delivery.lesson_assets
  FOR SELECT TO authenticated
  USING (EXISTS (
    SELECT 1 FROM delivery.lessons le
    JOIN delivery.modules m ON m.id = le.module_id
    WHERE le.id = lesson_id AND delivery.can_read_course_version(auth.uid(), m.course_version_id)
  ));

DROP POLICY IF EXISTS course_licences_read ON delivery.course_licences;
CREATE POLICY course_licences_read ON delivery.course_licences
  FOR SELECT TO authenticated USING (delivery.can_read_course_version(auth.uid(), course_version_id));
DROP POLICY IF EXISTS course_licences_manage ON delivery.course_licences;
CREATE POLICY course_licences_manage ON delivery.course_licences
  FOR ALL TO authenticated
  USING (core.has_role('CurriculumQualityLead') OR core.has_role('AcademicDirector'))
  WITH CHECK (core.has_role('CurriculumQualityLead') OR core.has_role('AcademicDirector'));

DROP POLICY IF EXISTS course_links_read ON delivery.course_links;
CREATE POLICY course_links_read ON delivery.course_links
  FOR SELECT TO authenticated USING (delivery.can_read_course_version(auth.uid(), course_version_id));
DROP POLICY IF EXISTS course_links_manage ON delivery.course_links;
CREATE POLICY course_links_manage ON delivery.course_links
  FOR ALL TO authenticated
  USING (core.has_role('CurriculumQualityLead') OR core.has_role('AcademicDirector'))
  WITH CHECK (core.has_role('CurriculumQualityLead') OR core.has_role('AcademicDirector'));

DROP POLICY IF EXISTS course_reviews_read ON delivery.course_reviews;
CREATE POLICY course_reviews_read ON delivery.course_reviews
  FOR SELECT TO authenticated USING (delivery.can_read_course_version(auth.uid(), course_version_id));
DROP POLICY IF EXISTS course_reviews_manage ON delivery.course_reviews;
CREATE POLICY course_reviews_manage ON delivery.course_reviews
  FOR ALL TO authenticated
  USING (core.has_role('CurriculumQualityLead') OR core.has_role('ProgrammeLead') OR core.has_role('AcademicDirector'))
  WITH CHECK (core.has_role('CurriculumQualityLead') OR core.has_role('ProgrammeLead') OR core.has_role('AcademicDirector'));

DROP POLICY IF EXISTS takedown_cases_staff ON delivery.takedown_cases;
CREATE POLICY takedown_cases_staff ON delivery.takedown_cases
  FOR ALL TO authenticated
  USING (core.has_role('CurriculumQualityLead') OR core.has_role('AcademicDirector') OR core.has_role('ProgrammeLead'))
  WITH CHECK (core.has_role('CurriculumQualityLead') OR core.has_role('AcademicDirector') OR core.has_role('ProgrammeLead'));

DROP POLICY IF EXISTS annual_reviews_staff ON delivery.annual_reviews;
CREATE POLICY annual_reviews_staff ON delivery.annual_reviews
  FOR ALL TO authenticated
  USING (core.has_role('CurriculumQualityLead') OR core.has_role('AcademicDirector') OR core.has_role('ProgrammeLead'))
  WITH CHECK (core.has_role('CurriculumQualityLead') OR core.has_role('AcademicDirector') OR core.has_role('ProgrammeLead'));

DROP POLICY IF EXISTS qualifications_self_read ON delivery.qualifications;
CREATE POLICY qualifications_self_read ON delivery.qualifications
  FOR SELECT TO authenticated USING (user_id = auth.uid());
DROP POLICY IF EXISTS qualifications_staff_read ON delivery.qualifications;
CREATE POLICY qualifications_staff_read ON delivery.qualifications
  FOR SELECT TO authenticated
  USING (core.has_role('ProgrammeLead') OR core.has_role('CurriculumQualityLead')
         OR core.has_role('AcademicDirector') OR core.has_role('AdmissionOfficer'));
DROP POLICY IF EXISTS qualifications_staff_write ON delivery.qualifications;
CREATE POLICY qualifications_staff_write ON delivery.qualifications
  FOR ALL TO authenticated
  USING (core.has_role('ProgrammeLead') OR core.has_role('CurriculumQualityLead') OR core.has_role('AcademicDirector'))
  WITH CHECK (core.has_role('ProgrammeLead') OR core.has_role('CurriculumQualityLead') OR core.has_role('AcademicDirector'));

DROP POLICY IF EXISTS pool_members_self_read ON delivery.pool_members;
CREATE POLICY pool_members_self_read ON delivery.pool_members
  FOR SELECT TO authenticated USING (user_id = auth.uid());
DROP POLICY IF EXISTS pool_members_staff ON delivery.pool_members;
CREATE POLICY pool_members_staff ON delivery.pool_members
  FOR ALL TO authenticated
  USING (core.has_role('ProgrammeLead') OR core.has_role('CurriculumQualityLead')
         OR core.has_role('AcademicDirector') OR core.has_role('AdmissionOfficer'))
  WITH CHECK (core.has_role('ProgrammeLead') OR core.has_role('CurriculumQualityLead')
         OR core.has_role('AcademicDirector') OR core.has_role('AdmissionOfficer'));

DROP POLICY IF EXISTS pool_applications_self_read ON delivery.pool_applications;
CREATE POLICY pool_applications_self_read ON delivery.pool_applications
  FOR SELECT TO authenticated USING (user_id = auth.uid());
DROP POLICY IF EXISTS pool_applications_staff ON delivery.pool_applications;
CREATE POLICY pool_applications_staff ON delivery.pool_applications
  FOR ALL TO authenticated
  USING (core.has_role('ProgrammeLead') OR core.has_role('CurriculumQualityLead')
         OR core.has_role('AcademicDirector') OR core.has_role('AdmissionOfficer'))
  WITH CHECK (core.has_role('ProgrammeLead') OR core.has_role('CurriculumQualityLead')
         OR core.has_role('AcademicDirector') OR core.has_role('AdmissionOfficer'));

DROP POLICY IF EXISTS onboarding_self_read ON delivery.onboarding_completions;
CREATE POLICY onboarding_self_read ON delivery.onboarding_completions
  FOR SELECT TO authenticated USING (user_id = auth.uid());
DROP POLICY IF EXISTS onboarding_staff ON delivery.onboarding_completions;
CREATE POLICY onboarding_staff ON delivery.onboarding_completions
  FOR ALL TO authenticated
  USING (core.has_role('ProgrammeLead') OR core.has_role('CurriculumQualityLead')
         OR core.has_role('AcademicDirector') OR core.has_role('AdmissionOfficer'))
  WITH CHECK (core.has_role('ProgrammeLead') OR core.has_role('CurriculumQualityLead')
         OR core.has_role('AcademicDirector') OR core.has_role('AdmissionOfficer'));

DROP POLICY IF EXISTS demand_sheets_staff ON delivery.demand_sheets;
CREATE POLICY demand_sheets_staff ON delivery.demand_sheets
  FOR ALL TO authenticated
  USING (core.has_role('ProgrammeLead') OR core.has_role('AcademicDirector')
         OR core.has_role('Registrar') OR core.has_role('FinanceOfficer'))
  WITH CHECK (core.has_role('ProgrammeLead') OR core.has_role('AcademicDirector'));

DROP POLICY IF EXISTS demand_lines_staff ON delivery.demand_lines;
CREATE POLICY demand_lines_staff ON delivery.demand_lines
  FOR ALL TO authenticated
  USING (EXISTS (
    SELECT 1 FROM delivery.demand_sheets ds
    WHERE ds.id = sheet_id
      AND (core.has_role('ProgrammeLead') OR core.has_role('AcademicDirector')
           OR core.has_role('Registrar') OR core.has_role('FinanceOfficer'))
  ))
  WITH CHECK (EXISTS (
    SELECT 1 FROM delivery.demand_sheets ds
    WHERE ds.id = sheet_id
      AND (core.has_role('ProgrammeLead') OR core.has_role('AcademicDirector'))
  ));

DROP POLICY IF EXISTS assignments_self_read ON delivery.assignments;
CREATE POLICY assignments_self_read ON delivery.assignments
  FOR SELECT TO authenticated USING (user_id = auth.uid());
DROP POLICY IF EXISTS assignments_staff ON delivery.assignments;
CREATE POLICY assignments_staff ON delivery.assignments
  FOR ALL TO authenticated
  USING (core.has_role('ProgrammeLead') OR core.has_role('AcademicDirector')
         OR core.has_role('Registrar') OR core.has_role('FinanceOfficer'))
  WITH CHECK (core.has_role('ProgrammeLead') OR core.has_role('AcademicDirector'));

DROP POLICY IF EXISTS premium_log_read ON delivery.premium_log;
CREATE POLICY premium_log_read ON delivery.premium_log
  FOR SELECT TO authenticated
  USING (core.has_role('ProgrammeLead') OR core.has_role('AcademicDirector') OR core.has_role('FinanceOfficer'));

DROP POLICY IF EXISTS live_sessions_read ON delivery.live_sessions;
CREATE POLICY live_sessions_read ON delivery.live_sessions
  FOR SELECT TO authenticated USING (delivery.can_read_run(auth.uid(), level_run_id));
DROP POLICY IF EXISTS live_sessions_write ON delivery.live_sessions;
CREATE POLICY live_sessions_write ON delivery.live_sessions
  FOR ALL TO authenticated
  USING (core.has_role('ProgrammeLead') OR core.has_role('AcademicDirector')
         OR delivery.assigned_to_run(auth.uid(), level_run_id))
  WITH CHECK (core.has_role('ProgrammeLead') OR core.has_role('AcademicDirector')
         OR delivery.assigned_to_run(auth.uid(), level_run_id));

DROP POLICY IF EXISTS attendance_self_read ON delivery.attendance_events;
CREATE POLICY attendance_self_read ON delivery.attendance_events
  FOR SELECT TO authenticated USING (user_id = auth.uid());
DROP POLICY IF EXISTS attendance_staff_read ON delivery.attendance_events;
CREATE POLICY attendance_staff_read ON delivery.attendance_events
  FOR SELECT TO authenticated
  USING (EXISTS (
    SELECT 1 FROM delivery.live_sessions s
    WHERE s.id = session_id AND delivery.can_read_run(auth.uid(), s.level_run_id)
  ));
DROP POLICY IF EXISTS attendance_staff_write ON delivery.attendance_events;
CREATE POLICY attendance_staff_write ON delivery.attendance_events
  FOR ALL TO authenticated
  USING (core.has_role('ExaminationOfficer') OR core.has_role('ProgrammeLead') OR core.has_role('AcademicDirector')
         OR EXISTS (
           SELECT 1 FROM delivery.live_sessions s
           WHERE s.id = session_id AND delivery.assigned_to_run(auth.uid(), s.level_run_id)
         ))
  WITH CHECK (core.has_role('ExaminationOfficer') OR core.has_role('ProgrammeLead') OR core.has_role('AcademicDirector')
         OR EXISTS (
           SELECT 1 FROM delivery.live_sessions s
           WHERE s.id = session_id AND delivery.assigned_to_run(auth.uid(), s.level_run_id)
         ));

DROP POLICY IF EXISTS watch_progress_self ON delivery.watch_progress;
CREATE POLICY watch_progress_self ON delivery.watch_progress
  FOR ALL TO authenticated
  USING (user_id = auth.uid())
  WITH CHECK (user_id = auth.uid());
DROP POLICY IF EXISTS watch_progress_staff_read ON delivery.watch_progress;
CREATE POLICY watch_progress_staff_read ON delivery.watch_progress
  FOR SELECT TO authenticated
  USING (EXISTS (
    SELECT 1
    FROM delivery.lessons le
    JOIN delivery.modules m ON m.id = le.module_id
    JOIN delivery.course_versions cv ON cv.id = m.course_version_id
    WHERE le.id = lesson_id
      AND (core.has_role('ProgrammeLead') OR core.has_role('AcademicDirector')
           OR delivery.assigned_to_course(auth.uid(), cv.course_id))
  ));

DROP POLICY IF EXISTS session_recordings_staff_read ON delivery.session_recordings;
CREATE POLICY session_recordings_staff_read ON delivery.session_recordings
  FOR SELECT TO authenticated
  USING (EXISTS (
    SELECT 1 FROM delivery.live_sessions s
    WHERE s.id = session_id AND delivery.can_read_run(auth.uid(), s.level_run_id)
  ));
DROP POLICY IF EXISTS session_recordings_write ON delivery.session_recordings;
CREATE POLICY session_recordings_write ON delivery.session_recordings
  FOR ALL TO authenticated
  USING (core.has_role('ProgrammeLead') OR core.has_role('AcademicDirector')
         OR EXISTS (
           SELECT 1 FROM delivery.live_sessions s
           WHERE s.id = session_id AND delivery.assigned_to_run(auth.uid(), s.level_run_id)
         ))
  WITH CHECK (core.has_role('ProgrammeLead') OR core.has_role('AcademicDirector')
         OR EXISTS (
           SELECT 1 FROM delivery.live_sessions s
           WHERE s.id = session_id AND delivery.assigned_to_run(auth.uid(), s.level_run_id)
         ));

DROP POLICY IF EXISTS forum_threads_read ON delivery.forum_threads;
CREATE POLICY forum_threads_read ON delivery.forum_threads
  FOR SELECT TO authenticated USING (delivery.can_read_run(auth.uid(), level_run_id));
DROP POLICY IF EXISTS forum_threads_insert ON delivery.forum_threads;
CREATE POLICY forum_threads_insert ON delivery.forum_threads
  FOR INSERT TO authenticated
  WITH CHECK (delivery.student_has_course_access(auth.uid(), course_id)
              OR delivery.assigned_to_run(auth.uid(), level_run_id)
              OR core.has_role('ProgrammeLead') OR core.has_role('AcademicDirector'));
DROP POLICY IF EXISTS forum_threads_manage ON delivery.forum_threads;
CREATE POLICY forum_threads_manage ON delivery.forum_threads
  FOR UPDATE TO authenticated
  USING (created_by = auth.uid() OR core.has_role('ProgrammeLead') OR core.has_role('AcademicDirector')
         OR delivery.assigned_to_run(auth.uid(), level_run_id))
  WITH CHECK (created_by = auth.uid() OR core.has_role('ProgrammeLead') OR core.has_role('AcademicDirector')
         OR delivery.assigned_to_run(auth.uid(), level_run_id));

DROP POLICY IF EXISTS forum_posts_read ON delivery.forum_posts;
CREATE POLICY forum_posts_read ON delivery.forum_posts
  FOR SELECT TO authenticated
  USING (EXISTS (
    SELECT 1 FROM delivery.forum_threads t
    WHERE t.id = thread_id AND delivery.can_read_run(auth.uid(), t.level_run_id)
  ));
DROP POLICY IF EXISTS forum_posts_insert ON delivery.forum_posts;
CREATE POLICY forum_posts_insert ON delivery.forum_posts
  FOR INSERT TO authenticated
  WITH CHECK (EXISTS (
    SELECT 1 FROM delivery.forum_threads t
    WHERE t.id = thread_id
      AND (delivery.student_has_course_access(auth.uid(), t.course_id)
           OR delivery.assigned_to_run(auth.uid(), t.level_run_id)
           OR core.has_role('ProgrammeLead') OR core.has_role('AcademicDirector'))
  ));
DROP POLICY IF EXISTS forum_posts_manage ON delivery.forum_posts;
CREATE POLICY forum_posts_manage ON delivery.forum_posts
  FOR UPDATE TO authenticated
  USING (author_id = auth.uid() OR core.has_role('ProgrammeLead') OR core.has_role('AcademicDirector')
         OR EXISTS (
           SELECT 1 FROM delivery.forum_threads t
           WHERE t.id = thread_id AND delivery.assigned_to_run(auth.uid(), t.level_run_id)
         ))
  WITH CHECK (author_id = auth.uid() OR core.has_role('ProgrammeLead') OR core.has_role('AcademicDirector')
         OR EXISTS (
           SELECT 1 FROM delivery.forum_threads t
           WHERE t.id = thread_id AND delivery.assigned_to_run(auth.uid(), t.level_run_id)
         ));

DROP POLICY IF EXISTS announcements_read ON delivery.announcements;
CREATE POLICY announcements_read ON delivery.announcements
  FOR SELECT TO authenticated USING (delivery.can_read_run(auth.uid(), level_run_id));
DROP POLICY IF EXISTS announcements_write ON delivery.announcements;
CREATE POLICY announcements_write ON delivery.announcements
  FOR ALL TO authenticated
  USING (core.has_role('ProgrammeLead') OR core.has_role('AcademicDirector')
         OR delivery.assigned_to_run(auth.uid(), level_run_id))
  WITH CHECK (core.has_role('ProgrammeLead') OR core.has_role('AcademicDirector')
         OR delivery.assigned_to_run(auth.uid(), level_run_id));

DROP POLICY IF EXISTS community_spaces_read ON delivery.community_spaces;
CREATE POLICY community_spaces_read ON delivery.community_spaces
  FOR SELECT TO authenticated USING (delivery.can_read_run(auth.uid(), level_run_id));
DROP POLICY IF EXISTS community_spaces_write ON delivery.community_spaces;
CREATE POLICY community_spaces_write ON delivery.community_spaces
  FOR ALL TO authenticated
  USING (core.has_role('ProgrammeLead') OR core.has_role('AcademicDirector'))
  WITH CHECK (core.has_role('ProgrammeLead') OR core.has_role('AcademicDirector'));

DROP POLICY IF EXISTS community_reports_reporter_read ON delivery.community_reports;
CREATE POLICY community_reports_reporter_read ON delivery.community_reports
  FOR SELECT TO authenticated USING (reporter_id = auth.uid());
DROP POLICY IF EXISTS community_reports_staff_read ON delivery.community_reports;
CREATE POLICY community_reports_staff_read ON delivery.community_reports
  FOR SELECT TO authenticated
  USING ((core.has_role('Support') OR core.has_role('ProgrammeLead') OR core.has_role('AcademicDirector'))
         AND accused_user_id IS DISTINCT FROM auth.uid()
         AND NOT core.is_recused(auth.uid(), 'report:' || id::text));
DROP POLICY IF EXISTS community_reports_insert ON delivery.community_reports;
CREATE POLICY community_reports_insert ON delivery.community_reports
  FOR INSERT TO authenticated
  WITH CHECK (reporter_id = auth.uid()
              OR core.has_role('Support') OR core.has_role('ProgrammeLead') OR core.has_role('AcademicDirector'));
DROP POLICY IF EXISTS community_reports_staff_update ON delivery.community_reports;
CREATE POLICY community_reports_staff_update ON delivery.community_reports
  FOR UPDATE TO authenticated
  USING ((core.has_role('Support') OR core.has_role('ProgrammeLead') OR core.has_role('AcademicDirector'))
         AND accused_user_id IS DISTINCT FROM auth.uid())
  WITH CHECK ((core.has_role('Support') OR core.has_role('ProgrammeLead') OR core.has_role('AcademicDirector'))
         AND accused_user_id IS DISTINCT FROM auth.uid());

DROP POLICY IF EXISTS evaluation_forms_read ON delivery.evaluation_forms;
CREATE POLICY evaluation_forms_read ON delivery.evaluation_forms
  FOR SELECT TO authenticated
  USING ((status = 'open' AND delivery.student_has_course_access(auth.uid(), course_id))
         OR core.has_role('CurriculumQualityLead') OR core.has_role('ProgrammeLead')
         OR core.has_role('AcademicDirector') OR delivery.assigned_to_course(auth.uid(), course_id));
DROP POLICY IF EXISTS evaluation_forms_write ON delivery.evaluation_forms;
CREATE POLICY evaluation_forms_write ON delivery.evaluation_forms
  FOR ALL TO authenticated
  USING (core.has_role('CurriculumQualityLead') OR core.has_role('ProgrammeLead') OR core.has_role('AcademicDirector'))
  WITH CHECK (core.has_role('CurriculumQualityLead') OR core.has_role('ProgrammeLead') OR core.has_role('AcademicDirector'));

DROP POLICY IF EXISTS evaluation_submissions_self ON delivery.evaluation_submissions;
CREATE POLICY evaluation_submissions_self ON delivery.evaluation_submissions
  FOR ALL TO authenticated
  USING (user_id = auth.uid())
  WITH CHECK (user_id = auth.uid());

DROP POLICY IF EXISTS offline_packages_read ON delivery.offline_packages;
CREATE POLICY offline_packages_read ON delivery.offline_packages
  FOR SELECT TO authenticated USING (delivery.can_read_run(auth.uid(), level_run_id));
DROP POLICY IF EXISTS offline_packages_write ON delivery.offline_packages;
CREATE POLICY offline_packages_write ON delivery.offline_packages
  FOR ALL TO authenticated
  USING (core.has_role('ProgrammeLead') OR core.has_role('AcademicDirector')
         OR delivery.assigned_to_run(auth.uid(), level_run_id))
  WITH CHECK (core.has_role('ProgrammeLead') OR core.has_role('AcademicDirector')
         OR delivery.assigned_to_run(auth.uid(), level_run_id));

-- ============================================================
-- GRANTS
-- ============================================================
GRANT USAGE ON SCHEMA delivery TO authenticated, service_role;
GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA delivery TO authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA delivery TO service_role;
GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA delivery TO authenticated, service_role;

-- ============================================================
-- EXPORT REGISTRY (D84 / K)
-- ============================================================
INSERT INTO platform.export_registry (table_schema, table_name, person_column, category) VALUES
  ('delivery', 'courses', 'owner_id', 'staff'),
  ('delivery', 'course_versions', 'created_by', 'staff'),
  ('delivery', 'lesson_assets', 'reviewed_by', 'staff'),
  ('delivery', 'course_reviews', 'reviewer_id', 'staff'),
  ('delivery', 'takedown_cases', 'acknowledged_by', 'staff'),
  ('delivery', 'annual_reviews', 'reviewed_by', 'staff'),
  ('delivery', 'qualifications', 'user_id', 'staff'),
  ('delivery', 'pool_members', 'user_id', 'staff'),
  ('delivery', 'pool_applications', 'user_id', 'staff'),
  ('delivery', 'onboarding_completions', 'user_id', 'staff'),
  ('delivery', 'demand_sheets', 'created_by', 'staff'),
  ('delivery', 'assignments', 'user_id', 'staff'),
  ('delivery', 'premium_log', 'proposed_by', 'staff'),
  ('delivery', 'live_sessions', 'instructor_id', 'staff'),
  ('delivery', 'attendance_events', 'user_id', 'student'),
  ('delivery', 'watch_progress', 'user_id', 'student'),
  ('delivery', 'playback_tokens', 'user_id', 'student'),
  ('delivery', 'forum_threads', 'created_by', 'student'),
  ('delivery', 'forum_posts', 'author_id', 'student'),
  ('delivery', 'announcements', 'created_by', 'staff'),
  ('delivery', 'community_spaces', 'mentor_id', 'staff'),
  ('delivery', 'community_reports', 'reporter_id', 'student'),
  ('delivery', 'evaluation_forms', 'instructor_id', 'staff'),
  ('delivery', 'evaluation_submissions', 'user_id', 'student')
ON CONFLICT (table_schema, table_name) DO NOTHING;

-- ============================================================
-- RETENTION REGISTRY (D60 / K)
-- ============================================================
INSERT INTO platform.retention_schedule (table_schema, table_name, date_column, period_days, review_date) VALUES
  ('delivery', 'attendance_events', 'created_at', 365, '2027-11-27'),
  ('delivery', 'watch_progress', 'created_at', 365, '2027-11-27'),
  ('delivery', 'forum_posts', 'created_at', 365, '2027-11-27'),
  ('delivery', 'community_reports', 'created_at', 730, '2027-11-27'),
  ('delivery', 'evaluation_responses', 'created_at', 730, '2027-11-27'),
  ('delivery', 'playback_tokens', 'created_at', 30, '2027-11-27')
ON CONFLICT (table_schema, table_name) DO NOTHING;

-- ============================================================
-- API VIEWS (the only browser-facing surface)
-- ============================================================
CREATE OR REPLACE VIEW api.public_courses AS
SELECT id, code, title, hours, language, software_env, hosted_alternative
FROM delivery.courses
WHERE status = 'active';

CREATE OR REPLACE VIEW api.my_courses WITH (security_invoker = true) AS
SELECT c.id, c.code, c.title, c.hours, c.language, c.software_env, c.hosted_alternative, c.status
FROM delivery.courses c
WHERE delivery.student_has_course_access(auth.uid(), c.id);

CREATE OR REPLACE VIEW api.my_lessons WITH (security_invoker = true) AS
SELECT le.id, cv.course_id, m.title AS module_title, m.position AS module_position,
       le.title, le.kind, le.position, le.week_hint, le.content, le.published_at
FROM delivery.lessons le
JOIN delivery.modules m ON m.id = le.module_id
JOIN delivery.course_versions cv ON cv.id = m.course_version_id
WHERE cv.status = 'published'
  AND delivery.student_has_course_access(auth.uid(), cv.course_id)
ORDER BY m.position, le.position;

CREATE OR REPLACE VIEW api.my_watch_progress WITH (security_invoker = true) AS
SELECT id, lesson_id, seconds_watched, last_position_s, completed, updated_at
FROM delivery.watch_progress
WHERE user_id = auth.uid();

CREATE OR REPLACE VIEW api.my_attendance WITH (security_invoker = true) AS
SELECT id, session_id, joined_at, left_at, minutes
FROM delivery.attendance_events
WHERE user_id = auth.uid();

CREATE OR REPLACE VIEW api.my_live_sessions WITH (security_invoker = true) AS
SELECT s.id, s.level_run_id, s.course_id, s.section_id, s.starts_at, s.ends_at,
       s.adapter, s.join_url, s.status, s.kind
FROM delivery.live_sessions s
WHERE delivery.student_has_run_access(auth.uid(), s.level_run_id);

CREATE OR REPLACE VIEW api.my_assignments WITH (security_invoker = true) AS
SELECT id, role, level_run_id, course_id, section_id, status, weekly_hours,
       premium_pct, accepted_at, confirmed_at
FROM delivery.assignments
WHERE user_id = auth.uid();

CREATE OR REPLACE VIEW api.my_evaluation_forms WITH (security_invoker = true) AS
SELECT id, level_run_id, course_id, opens_at, closes_at, status
FROM delivery.evaluation_forms
WHERE status = 'open'
  AND delivery.student_has_course_access(auth.uid(), course_id);

CREATE OR REPLACE VIEW api.my_pool_membership WITH (security_invoker = true) AS
SELECT pm.id, pm.role_type, pm.domain_id, pm.status, pm.eval_avg, pm.reapproved_on,
       delivery.pool_pay_count(pm.user_id) AS pay_record_count
FROM delivery.pool_members pm
WHERE pm.user_id = auth.uid();

CREATE OR REPLACE FUNCTION api.course_evaluation_aggregate(
  p_course_id uuid,
  p_instructor_id uuid DEFAULT NULL
)
RETURNS TABLE (course_id uuid, instructor_id uuid, response_count bigint, avg_score numeric)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT * FROM delivery.evaluation_aggregate(p_course_id, p_instructor_id);
$$;

GRANT SELECT ON api.public_courses TO anon, authenticated;
GRANT SELECT ON api.my_courses TO authenticated;
GRANT SELECT ON api.my_lessons TO authenticated;
GRANT SELECT ON api.my_watch_progress TO authenticated;
GRANT SELECT ON api.my_attendance TO authenticated;
GRANT SELECT ON api.my_live_sessions TO authenticated;
GRANT SELECT ON api.my_assignments TO authenticated;
GRANT SELECT ON api.my_evaluation_forms TO authenticated;
GRANT SELECT ON api.my_pool_membership TO authenticated;
GRANT EXECUTE ON FUNCTION api.course_evaluation_aggregate(uuid, uuid) TO authenticated;
