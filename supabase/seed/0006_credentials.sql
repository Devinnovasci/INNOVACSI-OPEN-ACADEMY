-- Seed data for SM-G: document engine, marks, stamps and signatories.
-- Synthetic people only. Signing certificates are local test references.

SELECT set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-000000000001', false),
       set_config('request.jwt.claim.role', 'authenticated', false);

-- ============================================================
-- SYNTHETIC SIGNATORY AND SUPER ADMIN ACCOUNTS
-- ============================================================
INSERT INTO auth.users (id, instance_id, aud, role, email, email_confirmed_at, raw_app_meta_data, raw_user_meta_data)
VALUES
  ('00000000-0000-0000-0000-0000000000c1','00000000-0000-0000-0000-000000000000','authenticated','authenticated','registrar@seed.innovasci.test',now(),'{"provider":"email","providers":["email"]}','{"legal_name":"Seed Registrar","is_staff":true}'),
  ('00000000-0000-0000-0000-0000000000c2','00000000-0000-0000-0000-000000000000','authenticated','authenticated','academic.director@seed.innovasci.test',now(),'{"provider":"email","providers":["email"]}','{"legal_name":"Seed Academic Director","is_staff":true}')
ON CONFLICT (id) DO NOTHING;

INSERT INTO core.profiles (user_id, legal_name, display_name, kind, status, country_code)
VALUES
  ('00000000-0000-0000-0000-000000000001', platform.settings_get('super_admin.legal_name') #>> '{}', platform.settings_get('super_admin.legal_name') #>> '{}', 'staff', 'active', 'NG'),
  ('00000000-0000-0000-0000-0000000000c1','Seed Registrar','Seed Registrar','staff','active','NG'),
  ('00000000-0000-0000-0000-0000000000c2','Seed Academic Director','Seed Academic Director','staff','active','NG')
ON CONFLICT (user_id) DO NOTHING;

INSERT INTO core.staff_accounts (user_id, status, mfa_enrolled_at, webauthn_enrolled_at)
VALUES
  ('00000000-0000-0000-0000-000000000001','active',now(),now()),
  ('00000000-0000-0000-0000-0000000000c1','active',now(),now()),
  ('00000000-0000-0000-0000-0000000000c2','active',now(),now())
ON CONFLICT (user_id) DO NOTHING;

INSERT INTO core.role_assignments (user_id, role_type, org_unit_type, org_unit_id, scope_start_date, assigned_by)
SELECT v.user_id, v.role_type, NULL, NULL, CURRENT_DATE, '00000000-0000-0000-0000-000000000001'::uuid
FROM (VALUES
  ('00000000-0000-0000-0000-000000000001'::uuid, 'SuperAdmin'::core.role_type),
  ('00000000-0000-0000-0000-0000000000c1'::uuid, 'Registrar'::core.role_type),
  ('00000000-0000-0000-0000-0000000000c2'::uuid, 'AcademicDirector'::core.role_type)
) AS v(user_id, role_type)
WHERE NOT EXISTS (
  SELECT 1 FROM core.role_assignments ra
  WHERE ra.user_id = v.user_id
    AND ra.role_type = v.role_type
    AND ra.org_unit_type IS NULL
    AND ra.org_unit_id IS NULL
    AND ra.status = 'active'
);

-- ============================================================
-- SETTINGS
-- ============================================================
INSERT INTO platform.settings (key, value, scope_type, scope_id, effective_from, set_by, reason)
SELECT v.key, v.value, NULL, NULL, now(), '00000000-0000-0000-0000-000000000001',
       'SM-G seed default'
FROM (VALUES
  ('credentials.signing.authorisation_minutes', '15'::jsonb),
  ('credentials.signing.cert_expiry_warning_days', '60'::jsonb),
  ('credentials.proofs.monthly_cap', '3'::jsonb),
  ('credentials.proofs.issue_days', '2'::jsonb),
  ('credentials.portfolio.withdrawal_days', '30'::jsonb),
  ('credentials.verification.per_minute', '60'::jsonb),
  ('credentials.fees_gate.default_cleared', 'false'::jsonb),
  ('credentials.verify.base_url', '"https://verify.innovasciopenacademy.com.ng"'::jsonb),
  ('credentials.badge.key_ref', '"vault:badge-ed25519"'::jsonb),
  ('credentials.id_card.token_ref', '"vault:id-card-token"'::jsonb),
  ('credentials.id_card.token_ttl_s', '300'::jsonb),
  ('credentials.assets.brand_status', '"raster-draft"'::jsonb)
) AS v(key, value)
WHERE NOT EXISTS (
  SELECT 1 FROM platform.settings s
  WHERE s.key = v.key AND s.scope_type IS NULL AND s.scope_id IS NULL
);

INSERT INTO platform.consent_purposes (code, label, wording_version, requires_explicit, retention_days)
VALUES ('id_card_photo', 'Displaying a photo on the digital student ID card', '2026-11-27', true, NULL)
ON CONFLICT (code) DO NOTHING;

-- ============================================================
-- STAMP SET: 11 OFFICER, 3 DOMAIN LEAD, 15 FUNCTIONAL
-- ============================================================
INSERT INTO credentials.stamp_codes (code, kind, label, colour) VALUES
  ('ACADEMIC_DIRECTOR','officer','Academic Director','navy'),
  ('REGISTRAR','officer','Registrar','navy'),
  ('ADMISSIONS_OFFICE','officer','Admissions Office','navy'),
  ('EXAMINATIONS_OFFICE','officer','Examinations Office','navy'),
  ('FINANCE_OFFICE','officer','Finance Office','navy'),
  ('STUDENT_SUPPORT','officer','Student Support','navy'),
  ('CAREER_SERVICES','officer','Career Services','navy'),
  ('ALUMNI_COMMS','officer','Alumni and Communications','navy'),
  ('CURRICULUM_QUALITY','officer','Curriculum and Quality','navy'),
  ('DATA_PROTECTION','officer','Data Protection Office','navy'),
  ('PROGRAMME_LEAD','officer','Programme Lead','navy'),
  ('PL_CLS','domain_lead','Programme Lead, Computational Life Sciences','navy'),
  ('PL_CMS','domain_lead','Programme Lead, Computational Molecular Sciences','navy'),
  ('PL_DAS','domain_lead','Programme Lead, Digital Agriculture','navy'),
  ('OFFICIAL','functional','OFFICIAL','navy'),
  ('CERTIFIED TRUE COPY','functional','CERTIFIED TRUE COPY','navy'),
  ('ISSUED','functional','ISSUED','navy'),
  ('VERIFIED','functional','VERIFIED','navy'),
  ('PAID','functional','PAID','navy'),
  ('RECEIVED','functional','RECEIVED','navy'),
  ('APPROVED','functional','APPROVED','navy'),
  ('PROVISIONAL','functional','PROVISIONAL','purple'),
  ('SUPERSEDED','functional','SUPERSEDED','purple'),
  ('REVOKED','functional','REVOKED','navy'),
  ('VOID','functional','VOID','navy'),
  ('SPECIMEN','functional','SPECIMEN','purple'),
  ('CONFIDENTIAL','functional','CONFIDENTIAL','navy'),
  ('EXEMPT','functional','EXEMPT','navy'),
  ('DRAFT','functional','DRAFT','purple')
ON CONFLICT (code) DO NOTHING;

-- ============================================================
-- DOCUMENT MARKS: ONE ROW FOR EVERY DOCUMENT TYPE (Master §13)
-- ============================================================
INSERT INTO credentials.document_marks
  (document_type, mark, watermark_strength, signature_rule, stamp_code, updated_by)
VALUES
  ('certificate','seal','strong','dual','OFFICIAL','00000000-0000-0000-0000-000000000001'),
  ('transcript','seal','strong','dual','OFFICIAL','00000000-0000-0000-0000-000000000001'),
  ('level_statement','seal','medium','single','ISSUED','00000000-0000-0000-0000-000000000001'),
  ('admission_letter','lockup','light','single','OFFICIAL','00000000-0000-0000-0000-000000000001'),
  ('scholarship_letter','lockup','light','single','OFFICIAL','00000000-0000-0000-0000-000000000001'),
  ('letterhead','lockup','none','none',NULL,'00000000-0000-0000-0000-000000000001'),
  ('invoice','lockup','light','none','ISSUED','00000000-0000-0000-0000-000000000001'),
  ('receipt','lockup','light','none','PAID','00000000-0000-0000-0000-000000000001'),
  ('exam_slip','emblem','light','none','ISSUED','00000000-0000-0000-0000-000000000001'),
  ('enrolment_confirmation','lockup','light','single','ISSUED','00000000-0000-0000-0000-000000000001'),
  ('proof_of_enrolment','lockup','light','single','ISSUED','00000000-0000-0000-0000-000000000001'),
  ('certified_true_copy','seal','medium','single','CERTIFIED TRUE COPY','00000000-0000-0000-0000-000000000001'),
  ('provisional_statement','seal','medium','single','PROVISIONAL','00000000-0000-0000-0000-000000000001'),
  ('change_notice','lockup','light','single','OFFICIAL','00000000-0000-0000-0000-000000000001'),
  ('appointment_letter','lockup','light','single','OFFICIAL','00000000-0000-0000-0000-000000000001'),
  ('certificate_of_service','seal','medium','single','OFFICIAL','00000000-0000-0000-0000-000000000001'),
  ('reference_letter','lockup','light','single','OFFICIAL','00000000-0000-0000-0000-000000000001'),
  ('circular','lockup','light','single','OFFICIAL','00000000-0000-0000-0000-000000000001'),
  ('conduct_outcome_letter','lockup','light','single','OFFICIAL','00000000-0000-0000-0000-000000000001'),
  ('appeal_outcome_letter','lockup','light','single','OFFICIAL','00000000-0000-0000-0000-000000000001'),
  ('sponsor_confirmation','lockup','light','single','OFFICIAL','00000000-0000-0000-0000-000000000001'),
  ('sponsor_results_report','lockup','light','single','CONFIDENTIAL','00000000-0000-0000-0000-000000000001'),
  ('credit_note','lockup','light','none','OFFICIAL','00000000-0000-0000-0000-000000000001'),
  ('refund_note','lockup','light','none','OFFICIAL','00000000-0000-0000-0000-000000000001'),
  ('id_card','small_mark','light','none','ISSUED','00000000-0000-0000-0000-000000000001')
ON CONFLICT (document_type) DO NOTHING;

-- ============================================================
-- TEMPLATES: THE 18-TEMPLATE LIBRARY PLUS FINANCE AND CREDENTIAL TYPES
-- ============================================================
INSERT INTO credentials.templates (type, version, locale, layout, field_schema, status, approved_by, approved_at)
SELECT t.type, 1, 'en',
       'pack/3-document-templates/' || t.type::text || '.html',
       '{"required":["document_type","holder"]}'::jsonb,
       'approved',
       '00000000-0000-0000-0000-0000000000c1', now()
FROM unnest(enum_range(NULL::credentials.document_type)) AS t(type)
WHERE NOT EXISTS (
  SELECT 1 FROM credentials.templates x WHERE x.type = t.type AND x.version = 1 AND x.locale = 'en'
);

-- ============================================================
-- SIGNATORIES (SYNTHETIC CERTIFICATE REFERENCES)
-- ============================================================
INSERT INTO credentials.signatories (user_id, role, certificate_ref, valid_from, valid_to, status)
VALUES
  ('00000000-0000-0000-0000-0000000000c1','Registrar','vault:signatory/registrar-test-2027', '2027-01-01', '2029-12-31', 'active'),
  ('00000000-0000-0000-0000-0000000000c2','AcademicDirector','vault:signatory/academic-director-test-2027', '2027-01-01', '2029-12-31', 'active')
ON CONFLICT (user_id, role) DO NOTHING;

-- ============================================================
-- ASSET VAULT: THE BRAND MASTERS USED BY THE ENGINE
-- ============================================================
SELECT set_config('request.jwt.claims',
  '{"sub":"00000000-0000-0000-0000-000000000001","staff":true,"mfa_verified":true,"aal":"aal2","amr":["webauthn"]}',
  false);

-- Guarded so re-running the seed does not add a new asset version each time.
DO $seed_assets$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM credentials.vault_assets
    WHERE storage_path = 'brand/academy-seal-colour.png'
  ) THEN
    PERFORM credentials.record_asset('seal', 'brand/academy-seal-colour.png', NULL, 'Seal master, raster supplied');
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM credentials.vault_assets
    WHERE storage_path = 'brand/innovasci-emblem-colour.svg'
  ) THEN
    PERFORM credentials.record_asset('logo', 'brand/innovasci-emblem-colour.svg', NULL, 'Powered by InnovaSci emblem');
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM credentials.vault_assets
    WHERE storage_path = 'brand/academy-seal-watermark.png'
  ) THEN
    PERFORM credentials.record_asset('watermark', 'brand/academy-seal-watermark.png', NULL, 'Document watermark');
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM credentials.vault_assets
    WHERE storage_path = 'brand/letterhead.html'
  ) THEN
    PERFORM credentials.record_asset('letterhead', 'brand/letterhead.html', NULL, 'Blank letterhead template');
  END IF;
END
$seed_assets$;

SELECT set_config('request.jwt.claims', '', false);
