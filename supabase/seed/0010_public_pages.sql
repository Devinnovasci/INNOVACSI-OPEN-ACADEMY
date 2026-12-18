-- Public website pages. Every page is data-rendered: each block names one of
-- the approved content.data_keys, so no fee, date or catalogue value is typed
-- into a page. Synthetic data only.

SELECT set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-000000000001', false),
       set_config('request.jwt.claim.role', 'authenticated', false),
       set_config('request.jwt.claims',
         '{"sub":"00000000-0000-0000-0000-000000000001","staff":true,"mfa_verified":true,"aal":"aal2","amr":["webauthn"]}',
         false);

-- ============================================================
-- PUBLIC PAGES
-- ============================================================
INSERT INTO content.pages (slug, title, status, is_data_rendered, published_at, created_by, updated_by)
VALUES
  ('programmes', 'Programmes', 'published', true, now(),
   '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000001'),
  ('fees', 'Fees', 'published', true, now(),
   '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000001'),
  ('intakes', 'Intakes and dates', 'published', true, now(),
   '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000001'),
  ('scholarships', 'Scholarships', 'published', true, now(),
   '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000001'),
  ('admission', 'Admission', 'published', true, now(),
   '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000001'),
  ('contact', 'Contact', 'published', true, now(),
   '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000001'),
  ('terms', 'Terms of Service', 'published', true, now(),
   '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000001'),
  ('privacy', 'Privacy Policy', 'published', true, now(),
   '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000001'),
  ('cookies', 'Cookie Policy', 'published', true, now(),
   '00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000001')
ON CONFLICT (slug) DO NOTHING;

-- ============================================================
-- PAGE BLOCKS
-- The page data is composed from approved keys only.
-- ============================================================
INSERT INTO content.blocks (page_id, position, kind, source, data_key, body, status)
SELECT p.id, v.position, 'data', 'data', v.data_key, NULL::text, 'published'
FROM (VALUES
  ('programmes', 0, 'catalogue'),
  ('fees', 0, 'fees'),
  ('intakes', 0, 'dates'),
  ('intakes', 1, 'timetable'),
  ('scholarships', 0, 'scholarships'),
  ('admission', 0, 'entry_requirements'),
  ('admission', 1, 'dates'),
  ('contact', 0, 'contact'),
  ('terms', 0, 'legal'),
  ('privacy', 0, 'legal'),
  ('cookies', 0, 'legal')
) AS v(slug, position, data_key)
JOIN content.pages p ON p.slug = v.slug
ON CONFLICT (page_id, position, version) DO NOTHING;

-- ============================================================
-- ENTRY REQUIREMENTS
-- ============================================================
INSERT INTO admissions.entry_requirements (level, position, requirement)
VALUES
  ('beginner', 1, 'Be at least 18 years old on the first day of the level.'),
  ('beginner', 2, 'Be an undergraduate, graduate, or postgraduate student, or a graduate of a recognised institution.'),
  ('beginner', 3, 'Provide a government-issued photo identity document.'),
  ('beginner', 4, 'Provide proof of enrolment or a degree certificate.'),
  ('intermediate', 1, 'Meet every beginner entry requirement.'),
  ('intermediate', 2, 'Hold a beginner level certificate in the same programme family, or evidence of equivalent prior learning.'),
  ('intermediate', 3, 'Provide a transcript or result statement for the equivalent prior learning.'),
  ('advanced', 1, 'Meet every intermediate entry requirement.'),
  ('advanced', 2, 'Hold an intermediate level certificate in the same programme family, or evidence of equivalent professional experience.'),
  ('advanced', 3, 'Provide a curriculum vitae and a portfolio of relevant work for direct entry review.')
ON CONFLICT (level, position) DO NOTHING;

-- ============================================================
-- PUBLIC CONTACT DETAILS
-- ============================================================
INSERT INTO platform.settings (key, value, scope_type, scope_id, effective_from, set_by, reason)
SELECT v.key, v.value, NULL, NULL, now(), '00000000-0000-0000-0000-000000000001',
       'Public contact page seed'
FROM (VALUES
  ('academy.contact.email', '"hello@innovasciopenacademy.com.ng"'::jsonb),
  ('academy.contact.hours', '"Monday to Friday, 09:00-17:00 WAT"'::jsonb)
) AS v(key, value)
WHERE NOT EXISTS (
  SELECT 1 FROM platform.settings s
  WHERE s.key = v.key AND s.scope_type IS NULL AND s.scope_id IS NULL
);

-- The custom website domain is removed until the zone is delegated to Vercel.
INSERT INTO platform.settings (key, value, scope_type, scope_id, effective_from, set_by, reason)
SELECT 'academy.domain', '""'::jsonb, NULL, NULL, now(),
       '00000000-0000-0000-0000-000000000001',
       'Custom domain removed; Vercel assigns the deployment URL'
WHERE NOT EXISTS (
  SELECT 1 FROM platform.settings s
  WHERE s.key = 'academy.domain' AND s.scope_type IS NULL AND s.scope_id IS NULL
    AND s.value = '""'::jsonb
);

SELECT set_config('request.jwt.claims', '', false);
