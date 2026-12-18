-- Seed 0003: SM-C admissions settings and public webinars.
-- Run after seed.sql and 0002_catalogue.sql. The synthetic founder is created
-- here when seed.sql has not run yet, because platform.settings.set_by
-- references auth.users and must point at an existing row.
INSERT INTO auth.users (
  id,
  instance_id,
  aud,
  role,
  email,
  email_confirmed_at,
  raw_app_meta_data,
  raw_user_meta_data,
  created_at,
  updated_at
)
VALUES (
  '00000000-0000-0000-0000-000000000001',
  '00000000-0000-0000-0000-000000000000',
  'authenticated',
  'authenticated',
  platform.settings_get('super_admin.email') #>> '{}',
  now(),
  '{"provider": "email", "providers": ["email"]}',
  jsonb_build_object('legal_name', platform.settings_get('super_admin.legal_name') #>> '{}', 'is_staff', true),
  now(),
  now()
)
ON CONFLICT (id) DO NOTHING;

SELECT set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-000000000001', FALSE),
       set_config('request.jwt.claim.role', 'authenticated', FALSE);

INSERT INTO platform.settings (key, value, scope_type, scope_id, effective_from, set_by, reason)
SELECT v.key, v.value, NULL, NULL, now(),
       '00000000-0000-0000-0000-000000000001'::uuid, 'SM-C defaults'
FROM (VALUES
  ('admissions.min_age', '18'::jsonb),
  ('admissions.document.allowed_mimes', '["application/pdf","image/jpeg","image/png"]'::jsonb),
  ('admissions.document.max_size_mb', '10'::jsonb),
  ('admissions.document.max_count', '5'::jsonb),
  ('admissions.document.required_groups', '[["enrolment_proof","degree_certificate","direct_entry_evidence"],["government_id"],["passport_photo"]]'::jsonb),
  ('admissions.reminder.first_days', '3'::jsonb),
  ('admissions.reminder.second_days', '10'::jsonb),
  ('admissions.offer.expiry_days', '7'::jsonb),
  ('admissions.offer.terms_version', '"v1"'::jsonb),
  ('admissions.offer.readiness_link', '"/admission/readiness"'::jsonb),
  ('admissions.offer.postponement_terms', '"A start can be postponed if the content is not ready. A new Beginner run can be consolidated into the nearest running family if fewer than 10 students commit."'::jsonb),
  ('admissions.offer.consolidation_terms', '"If a family-intake is consolidated, you may accept the move to the receiving family, defer to the next intake with the fee held, or take a full refund. Nobody is moved without your recorded choice."'::jsonb),
  ('admissions.application.window_close_days', '7'::jsonb),
  ('admissions.readiness.min_speed_mbps', '2'::jsonb),
  ('admissions.readiness.min_memory_mb', '2048'::jsonb),
  ('admissions.readiness.min_screen_width', '1024'::jsonb),
  ('admissions.readiness.min_screen_height', '600'::jsonb),
  ('admissions.readiness.browsers', '["chrome","firefox","safari","edge"]'::jsonb),
  ('admissions.readiness.oses', '["windows","macos","linux","android","ios"]'::jsonb),
  ('admissions.sponsor.nomination_expiry_days', '14'::jsonb),
  ('admissions.leave.max_runs', '2'::jsonb),
  ('admissions.leave.void_before_week', '8'::jsonb),
  ('admissions.leave.decision_days', '5'::jsonb),
  ('admissions.leave.price_lock_months', '12'::jsonb),
  ('admissions.readmission.credit_months', '24'::jsonb),
  ('student.id.prefix', '"ISOA"'::jsonb),
  ('student.id.digits', '9'::jsonb)
) AS v(key, value)
WHERE NOT EXISTS (
  SELECT 1 FROM platform.settings s WHERE s.key = v.key
);

-- Public information sessions, one per Domain.
INSERT INTO admissions.webinars (domain_id, title, starts_at, ends_at, status)
SELECT d.id,
       'Meet ' || d.name || ' at InnovaSci Open Academy',
       (DATE '2027-04-15' + (row_number() OVER (ORDER BY d.code) - 1) * INTERVAL '1 day')::timestamptz,
       (DATE '2027-04-15' + (row_number() OVER (ORDER BY d.code) - 1) * INTERVAL '1 day' + INTERVAL '1 hour')::timestamptz,
       'scheduled'
FROM org.domains d
WHERE NOT EXISTS (
  SELECT 1 FROM admissions.webinars w
  WHERE w.domain_id = d.id AND w.title = 'Meet ' || d.name || ' at InnovaSci Open Academy'
);
