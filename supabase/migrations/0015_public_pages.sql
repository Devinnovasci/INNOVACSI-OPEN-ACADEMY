-- Public website pages: every value on a public page comes from an approved
-- content.data_keys row or from the legal registry. Editorial blocks are
-- refused on data-rendered pages by content.enforce_data_page().

-- ============================================================
-- APPROVED DATA KEYS
-- ============================================================
INSERT INTO content.data_keys (key, description, source_table) VALUES
  ('scholarships', 'Public scholarship catalogue from SM-F', 'finance.scholarship_catalogue'),
  ('legal', 'Current legal documents from SM-K', 'platform.legal_documents'),
  ('contact', 'Public contact details from platform settings', 'platform.settings')
ON CONFLICT (key) DO NOTHING;

UPDATE content.data_keys
SET source_table = 'admissions.entry_requirements',
    description = 'Entry requirements from SM-C'
WHERE key = 'entry_requirements';

-- ============================================================
-- ENTRY REQUIREMENTS
-- The entry_requirements data key already names this table.
-- ============================================================
CREATE TABLE IF NOT EXISTS admissions.entry_requirements (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid (),
  level academic.level NOT NULL,
  position int NOT NULL CHECK (position > 0),
  requirement text NOT NULL CHECK (length(btrim(requirement)) > 0),
  active boolean NOT NULL DEFAULT true,
  created_at timestamptz NOT NULL DEFAULT now (),
  UNIQUE (level, position)
);

ALTER TABLE admissions.entry_requirements ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS entry_requirements_public_read ON admissions.entry_requirements;
CREATE POLICY entry_requirements_public_read ON admissions.entry_requirements
  FOR SELECT TO anon, authenticated
  USING (active);

DROP POLICY IF EXISTS entry_requirements_staff_write ON admissions.entry_requirements;
CREATE POLICY entry_requirements_staff_write ON admissions.entry_requirements
  FOR ALL TO authenticated
  USING (core.has_role('AdmissionOfficer') OR core.has_role('AcademicDirector'))
  WITH CHECK (core.has_role('AdmissionOfficer') OR core.has_role('AcademicDirector'));

-- The browser reads entry requirements only through api.public_entry_requirements.

-- ============================================================
-- PUBLIC READ MODELS
-- ============================================================
CREATE OR REPLACE VIEW api.public_entry_requirements AS
SELECT level::text AS level, position, requirement
FROM admissions.entry_requirements
WHERE active
ORDER BY level, position;

CREATE OR REPLACE VIEW api.public_scholarships AS
SELECT code, name, type::text AS type, description, eligibility,
       opens_on, closes_on, fund_source
FROM finance.scholarship_catalogue
WHERE active
ORDER BY name;

CREATE OR REPLACE VIEW api.public_intakes AS
SELECT id AS intake_id,
       label AS intake_label,
       starts_on AS intake_starts_on,
       applications_open_on
FROM academic.intakes
WHERE status = 'open'
ORDER BY starts_on;

CREATE OR REPLACE VIEW api.public_timetable AS
SELECT ls.id,
       f.code AS family_code,
       f.name AS family_name,
       i.label AS intake_label,
       c.code AS course_code,
       c.title AS course_title,
       ls.kind::text AS kind,
       ls.starts_at,
       ls.ends_at,
       ls.status::text AS status
FROM delivery.live_sessions ls
JOIN academic.level_runs lr ON lr.id = ls.level_run_id
JOIN org.programme_families f ON f.id = lr.family_id
JOIN academic.intakes i ON i.id = lr.intake_id
JOIN delivery.courses c ON c.id = ls.course_id
WHERE lr.status IN ('activated', 'completed')
  AND ls.status IN ('scheduled', 'live')
ORDER BY ls.starts_at;

CREATE OR REPLACE VIEW api.public_contact AS
SELECT DISTINCT ON (key) key, value
FROM platform.settings
WHERE scope_type IS NULL
  AND scope_id IS NULL
  AND key LIKE 'academy.contact.%'
  AND effective_from <= now ()
ORDER BY key, effective_from DESC, created_at DESC;

-- is_data_rendered is appended so CREATE OR REPLACE can keep the view.
CREATE OR REPLACE VIEW api.public_pages AS
SELECT id, slug, title, published_at, is_data_rendered
FROM content.pages
WHERE status = 'published';

GRANT SELECT ON api.public_entry_requirements TO anon, authenticated;
GRANT SELECT ON api.public_scholarships TO anon, authenticated;
GRANT SELECT ON api.public_intakes TO anon, authenticated;
GRANT SELECT ON api.public_timetable TO anon, authenticated;
GRANT SELECT ON api.public_contact TO anon, authenticated;

-- ============================================================
-- NOTICE LINK ALLOWLIST
-- The custom domain is allowed only for documents and notices issued before
-- the zone is delegated to Vercel. New deployments use *.vercel.app.
-- ============================================================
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
    IF v_url !~ '^https://(([a-z0-9-]+\.)*innovasciopenacademy\.com\.ng|innovasci[a-z0-9-]*\.vercel\.app)(/[^[:space:]]*)?$' THEN
      RAISE EXCEPTION 'notice links must stay on an approved Academy host: %', v_url
        USING ERRCODE = 'check_violation';
    END IF;
    IF v_url ~* '/(login|signin|sign-in|auth)([/?#]|$)' THEN
      RAISE EXCEPTION 'notices never carry a sign-in link'
        USING ERRCODE = 'check_violation';
    END IF;
  END LOOP;
END;
$$;
