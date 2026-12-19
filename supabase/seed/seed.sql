-- Seed data for InnovaSci Open Academy
-- Only synthetic people - no real personal data
-- Run after migrations: supabase db seed
-- ============================================================
-- SUPER ADMIN BOOTSTRAP — edit v_email and v_legal_name before seeding.
-- They are stored as platform.settings so 0003_admissions.sql,
-- 0006_credentials.sql and 0008_finance.sql can read the same values.
-- ============================================================
DO $$
DECLARE
  v_email citext := 'abdulmalikmusba@gmail.com';
  v_legal_name text := 'Academy Super Admin';
BEGIN
  INSERT INTO
    auth.users (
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
  VALUES
    (
      '00000000-0000-0000-0000-000000000001',
      '00000000-0000-0000-0000-000000000000',
      'authenticated',
      'authenticated',
      v_email,
      NOW (),
      '{"provider": "email", "providers": ["email"]}',
      jsonb_build_object('legal_name', v_legal_name, 'is_staff', true),
      NOW (),
      NOW ()
    )
  ON CONFLICT (id) DO NOTHING;

  -- Audit triggers read auth.uid(); seed as the founder so the
  -- core.audit_log.actor_user_id NOT NULL constraint is satisfied.
  PERFORM set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-000000000001', FALSE);
  PERFORM set_config('request.jwt.claim.role', 'authenticated', FALSE);

  INSERT INTO platform.settings (key, value, scope_type, scope_id, effective_from, set_by, reason)
  VALUES
    ('super_admin.email', to_jsonb(v_email::text), NULL, NULL, now(), '00000000-0000-0000-0000-000000000001', 'SuperAdmin bootstrap'),
    ('super_admin.legal_name', to_jsonb(v_legal_name), NULL, NULL, now(), '00000000-0000-0000-0000-000000000001', 'SuperAdmin bootstrap')
  ON CONFLICT DO NOTHING;
END $$;

-- ============================================================
-- ORG UNITS (Academy structure)
-- ============================================================
-- Academy
INSERT INTO
  org.units (
    id,
    unit_type,
    code,
    name,
    parent_type,
    parent_id,
    status
  )
VALUES
  (
    '00000000-0000-0000-0000-000000000001',
    'Academy',
    'ACA',
    'InnovaSci Open Academy',
    NULL,
    NULL,
    'active'
  )
ON CONFLICT (id) DO NOTHING;

-- Domains
INSERT INTO
  org.units (
    id,
    unit_type,
    code,
    name,
    parent_type,
    parent_id,
    status
  )
VALUES
  (
    '10000000-0000-0000-0000-000000000001',
    'Domain',
    'CLS',
    'Computational Life Sciences',
    'Academy',
    '00000000-0000-0000-0000-000000000001',
    'active'
  ),
  (
    '10000000-0000-0000-0000-000000000002',
    'Domain',
    'CMS',
    'Computational Molecular Sciences',
    'Academy',
    '00000000-0000-0000-0000-000000000001',
    'active'
  ),
  (
    '10000000-0000-0000-0000-000000000003',
    'Domain',
    'DAS',
    'Digital Agriculture',
    'Academy',
    '00000000-0000-0000-0000-000000000001',
    'active'
  )
ON CONFLICT (id) DO NOTHING;

-- Programme Families (33 total - abbreviated for seed)
INSERT INTO
  org.units (
    id,
    unit_type,
    code,
    name,
    parent_type,
    parent_id,
    status
  )
VALUES
  -- CLS Domain (11 families)
  (
    '20000000-0000-0000-0000-000000000001',
    'ProgrammeFamily',
    'CLS-01',
    'Bioinformatics',
    'Domain',
    '10000000-0000-0000-0000-000000000001',
    'active'
  ),
  (
    '20000000-0000-0000-0000-000000000002',
    'ProgrammeFamily',
    'CLS-02',
    'Computational Biology',
    'Domain',
    '10000000-0000-0000-0000-000000000001',
    'active'
  ),
  (
    '20000000-0000-0000-0000-000000000003',
    'ProgrammeFamily',
    'CLS-03',
    'Computational Genomics & Omics',
    'Domain',
    '10000000-0000-0000-0000-000000000001',
    'active'
  ),
  (
    '20000000-0000-0000-0000-000000000004',
    'ProgrammeFamily',
    'CLS-04',
    'Structural Bioinformatics & Computational Biophysics',
    'Domain',
    '10000000-0000-0000-0000-000000000001',
    'active'
  ),
  (
    '20000000-0000-0000-0000-000000000005',
    'ProgrammeFamily',
    'CLS-05',
    'Systems Biology & Network Biology',
    'Domain',
    '10000000-0000-0000-0000-000000000001',
    'active'
  ),
  -- CMS Domain (10 families)
  (
    '20000000-0000-0000-0000-000000000011',
    'ProgrammeFamily',
    'CMS-01',
    'Quantum Chemistry',
    'Domain',
    '10000000-0000-0000-0000-000000000002',
    'active'
  ),
  (
    '20000000-0000-0000-0000-000000000012',
    'ProgrammeFamily',
    'CMS-02',
    'Molecular Modeling',
    'Domain',
    '10000000-0000-0000-0000-000000000002',
    'active'
  ),
  (
    '20000000-0000-0000-0000-000000000013',
    'ProgrammeFamily',
    'CMS-03',
    'Molecular Simulation & Dynamics',
    'Domain',
    '10000000-0000-0000-0000-000000000002',
    'active'
  ),
  (
    '20000000-0000-0000-0000-000000000014',
    'ProgrammeFamily',
    'CMS-04',
    'Computational Materials Science',
    'Domain',
    '10000000-0000-0000-0000-000000000002',
    'active'
  ),
  (
    '20000000-0000-0000-0000-000000000015',
    'ProgrammeFamily',
    'CMS-05',
    'Biomolecular Simulation',
    'Domain',
    '10000000-0000-0000-0000-000000000002',
    'active'
  ),
  -- DAS Domain (12 families)
  (
    '20000000-0000-0000-0000-000000000021',
    'ProgrammeFamily',
    'DAS-01',
    'Computational Crop Science',
    'Domain',
    '10000000-0000-0000-0000-000000000003',
    'active'
  ),
  (
    '20000000-0000-0000-0000-000000000022',
    'ProgrammeFamily',
    'DAS-02',
    'Computational Soil Science',
    'Domain',
    '10000000-0000-0000-0000-000000000003',
    'active'
  ),
  (
    '20000000-0000-0000-0000-000000000023',
    'ProgrammeFamily',
    'DAS-03',
    'Computational Plant Breeding & Agricultural Genomics',
    'Domain',
    '10000000-0000-0000-0000-000000000003',
    'active'
  ),
  (
    '20000000-0000-0000-0000-000000000024',
    'ProgrammeFamily',
    'DAS-04',
    'Precision Agriculture & Digital Farming',
    'Domain',
    '10000000-0000-0000-0000-000000000003',
    'active'
  ),
  (
    '20000000-0000-0000-0000-000000000025',
    'ProgrammeFamily',
    'DAS-05',
    'Agricultural Remote Sensing & Geospatial Intelligence',
    'Domain',
    '10000000-0000-0000-0000-000000000003',
    'active'
  )
ON CONFLICT (id) DO NOTHING;

-- Refresh unit closure. The function returns void, so report the resulting
-- row count instead of a blank result.
DO $seed_closure$
BEGIN
  PERFORM org.refresh_unit_closure ();
END
$seed_closure$;

SELECT
  count(*) AS unit_closure_rows,
  (SELECT count(*) FROM org.units) AS org_units,
  'seed.sql stage: run 0002_catalogue.sql for the full catalogue' AS stage
FROM
  org.unit_closure;

-- ============================================================
-- PLATFORM SETTINGS (defaults)
-- ============================================================
-- Insert the defaults only once so re-running the seed is safe.
DO $seed_settings$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM platform.settings
    WHERE key = 'academy.name' AND scope_type IS NULL AND scope_id IS NULL
  ) THEN
INSERT INTO
  platform.settings (
    key,
    VALUE,
    scope_type,
    scope_id,
    effective_from,
    set_by,
    reason
  )
VALUES
  -- Academy-wide settings
  (
    'academy.name',
    '"InnovaSci Open Academy"',
    NULL,
    NULL,
    NOW (),
    '00000000-0000-0000-0000-000000000001',
    'Initial setup'
  ),
  (
    'academy.tagline',
    '"Learn without limits. Lead without fear."',
    NULL,
    NULL,
    NOW (),
    '00000000-0000-0000-0000-000000000001',
    'Initial setup'
  ),
  (
    'academy.domain',
    '"innovasciopenacademy.com.ng"',
    NULL,
    NULL,
    NOW (),
    '00000000-0000-0000-0000-000000000001',
    'Initial setup'
  ),
  (
    'fee.level.beginner',
    '50000',
    NULL,
    NULL,
    NOW (),
    '00000000-0000-0000-0000-000000000001',
    'Initial fee'
  ),
  (
    'fee.level.intermediate',
    '50000',
    NULL,
    NULL,
    NOW (),
    '00000000-0000-0000-0000-000000000001',
    'Initial fee'
  ),
  (
    'fee.level.advanced',
    '50000',
    NULL,
    NULL,
    NOW (),
    '00000000-0000-0000-0000-000000000001',
    'Initial fee'
  ),
  (
    'fee.currency',
    '"NGN"',
    NULL,
    NULL,
    NOW (),
    '00000000-0000-0000-0000-000000000001',
    'Base currency'
  ),
  (
    'cap.hard_per_programme',
    '30',
    NULL,
    NULL,
    NOW (),
    '00000000-0000-0000-0000-000000000001',
    'Hard cap'
  ),
  (
    'cap.min_beginner',
    '10',
    NULL,
    NULL,
    NOW (),
    '00000000-0000-0000-0000-000000000001',
    'Min for new Beginner run'
  ),
  (
    'consolidation.decision_days_before',
    '21',
    NULL,
    NULL,
    NOW (),
    '00000000-0000-0000-0000-000000000001',
    'Consolidation decision date'
  ),
  (
    'consolidation.response_days',
    '5',
    NULL,
    NULL,
    NOW (),
    '00000000-0000-0000-0000-000000000001',
    'Student response window'
  ),
  (
    'panel.service_level.days',
    '10',
    NULL,
    NULL,
    NOW (),
    '00000000-0000-0000-0000-000000000001',
    'Panel decision SLA'
  ),
  (
    'appeal.service_level.days',
    '15',
    NULL,
    NULL,
    NOW (),
    '00000000-0000-0000-0000-000000000001',
    'Appeal decision SLA'
  ),
  (
    'auth.passkeys_enabled',
    'false',
    NULL,
    NULL,
    NOW (),
    '00000000-0000-0000-0000-000000000001',
    'Passkeys feature flag'
  ),
  (
    'weekly_hours_cap',
    '10',
    NULL,
    NULL,
    NOW (),
    '00000000-0000-0000-0000-000000000001',
    'Weekly hours cap'
  ),
  (
    'level_hours_total',
    '120',
    NULL,
    NULL,
    NOW (),
    '00000000-0000-0000-0000-000000000001',
    'Level hours total'
  ),
  (
    'repeat_fee_percentage',
    '50',
    NULL,
    NULL,
    NOW (),
    '00000000-0000-0000-0000-000000000001',
    'Repeat fee %'
  ),
  (
    'scholarship.max_percentage_intake',
    '10',
    NULL,
    NULL,
    NOW (),
    '00000000-0000-0000-0000-000000000001',
    'Max scholarship % of intake revenue'
  ),
  (
    'scholarship.director_threshold',
    '75000',
    NULL,
    NULL,
    NOW (),
    '00000000-0000-0000-0000-000000000001',
    'Academic Director personal approval threshold'
  ),
  (
    'referral.credit_amount',
    '5000',
    NULL,
    NULL,
    NOW (),
    '00000000-0000-0000-0000-000000000001',
    'Referral credit'
  ),
  (
    'referral.max_per_intake',
    '5',
    NULL,
    NULL,
    NOW (),
    '00000000-0000-0000-0000-000000000001',
    'Max referral credits per intake'
  ),
  (
    'referral.attribution_days',
    '60',
    NULL,
    NULL,
    NOW (),
    '00000000-0000-0000-0000-000000000001',
    'Attribution window'
  ),
  (
    'refund.band.100_days_before',
    '0',
    NULL,
    NULL,
    NOW (),
    '00000000-0000-0000-0000-000000000001',
    '100% refund before start'
  ),
  (
    'refund.band.50_first_two_weeks',
    '14',
    NULL,
    NULL,
    NOW (),
    '00000000-0000-0000-0000-000000000001',
    '50% refund first two weeks'
  ),
  (
    'teaching.rate.instructor_fixed',
    '50000',
    NULL,
    NULL,
    NOW (),
    '00000000-0000-0000-0000-000000000001',
    'Instructor fixed fee per course'
  ),
  (
    'teaching.rate.instructor_per_student',
    '1000',
    NULL,
    NULL,
    NOW (),
    '00000000-0000-0000-0000-000000000001',
    'Instructor per-student fee'
  ),
  (
    'teaching.rate.instructor_light_mode',
    '30000',
    NULL,
    NULL,
    NOW (),
    '00000000-0000-0000-0000-000000000001',
    'Instructor light mode fee'
  ),
  (
    'teaching.rate.mentor_fixed',
    '35000',
    NULL,
    NULL,
    NOW (),
    '00000000-0000-0000-0000-000000000001',
    'Mentor fixed fee per section'
  ),
  (
    'teaching.rate.mentor_per_student',
    '1000',
    NULL,
    NULL,
    NOW (),
    '00000000-0000-0000-0000-000000000001',
    'Mentor per-student fee'
  ),
  (
    'teaching.rate.project_marking',
    '2500',
    NULL,
    NULL,
    NOW (),
    '00000000-0000-0000-0000-000000000001',
    'Project marking fee'
  ),
  (
    'teaching.rate.moderator_per_remark',
    '2000',
    NULL,
    NULL,
    NOW (),
    '00000000-0000-0000-0000-000000000001',
    'Moderator per re-mark fee'
  ),
  (
    'teaching.rate.course_build_fee',
    '50000',
    NULL,
    NULL,
    NOW (),
    '00000000-0000-0000-0000-000000000001',
    'Course build fee'
  ),
  (
    'staff.retainer.academic_director',
    '150000',
    NULL,
    NULL,
    NOW (),
    '00000000-0000-0000-0000-000000000001',
    'Academic Director retainer'
  ),
  (
    'staff.retainer.programme_lead',
    '180000',
    NULL,
    NULL,
    NOW (),
    '00000000-0000-0000-0000-000000000001',
    'Programme Lead retainer'
  ),
  (
    'staff.retainer.examination_officer',
    '150000',
    NULL,
    NULL,
    NOW (),
    '00000000-0000-0000-0000-000000000001',
    'Examination Officer retainer'
  ),
  (
    'staff.retainer.registrar',
    '150000',
    NULL,
    NULL,
    NOW (),
    '00000000-0000-0000-0000-000000000001',
    'Registrar retainer'
  ),
  (
    'staff.retainer.admission_officer',
    '120000',
    NULL,
    NULL,
    NOW (),
    '00000000-0000-0000-0000-000000000001',
    'Admission Officer retainer'
  ),
  (
    'staff.retainer.finance_officer',
    '120000',
    NULL,
    NULL,
    NOW (),
    '00000000-0000-0000-0000-000000000001',
    'Finance Officer retainer'
  ),
  (
    'staff.retainer.curriculum_quality_lead',
    '150000',
    NULL,
    NULL,
    NOW (),
    '00000000-0000-0000-0000-000000000001',
    'Curriculum Quality Lead retainer'
  ),
  (
    'staff.retainer.system_admin',
    '250000',
    NULL,
    NULL,
    NOW (),
    '00000000-0000-0000-0000-000000000001',
    'System Admin retainer'
  ),
  (
    'staff.retainer.support',
    '60000',
    NULL,
    NULL,
    NOW (),
    '00000000-0000-0000-0000-000000000001',
    'Support retainer'
  ),
  (
    'staff.retainer.career_services',
    '80000',
    NULL,
    NULL,
    NOW (),
    '00000000-0000-0000-0000-000000000001',
    'Career Services retainer'
  ),
  (
    'staff.retainer.alumni_comms',
    '80000',
    NULL,
    NULL,
    NOW (),
    '00000000-0000-0000-0000-000000000001',
    'Alumni Comms retainer'
  );
  END IF;
END
$seed_settings$;

-- ============================================================
-- NEAREST FAMILY MAP (for consolidation)
-- ============================================================
-- This would be a separate table in Group B, but we add sample data here
-- CREATE TABLE IF NOT EXISTS org.nearest_family_map (...)
-- For now, just note the structure in settings
DO $seed_map$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM platform.settings
    WHERE key = 'consolidation.nearest_family_map' AND scope_type IS NULL AND scope_id IS NULL
  ) THEN
INSERT INTO
  platform.settings (
    key,
    VALUE,
    scope_type,
    scope_id,
    effective_from,
    set_by,
    reason
  )
VALUES
  (
    'consolidation.nearest_family_map',
    '{"CLS-01": ["CLS-02", "CLS-03"], "CLS-02": ["CLS-01", "CLS-05"], "CMS-01": ["CMS-02", "CMS-03"], "DAS-01": ["DAS-02", "DAS-04"]}',
    NULL,
    NULL,
    NOW (),
    '00000000-0000-0000-0000-000000000001',
    'Initial nearest family map'
  );
  END IF;
END
$seed_map$;
