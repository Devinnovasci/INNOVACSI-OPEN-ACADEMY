-- Ready-to-run SuperAdmin bootstrap for the Supabase SQL Editor.
-- Edit v_email and v_legal_name, then run the whole script.
-- It is idempotent: safe to run again after changing either value.
DO $$
DECLARE
  v_founder uuid := '00000000-0000-0000-0000-000000000001';
  v_email citext := 'abdulmalikmusba@gmail.com';
  v_legal_name text := 'Academy Super Admin';
BEGIN
  PERFORM set_config('request.jwt.claim.sub', v_founder::text, true);
  PERFORM set_config('request.jwt.claim.role', 'authenticated', true);
  PERFORM set_config(
    'request.jwt.claims',
    jsonb_build_object(
      'sub', v_founder,
      'role', 'authenticated',
      'email', v_email,
      'staff', true,
      'mfa_verified', true,
      'aal', 'aal2'
    )::text,
    true
  );

  INSERT INTO auth.users (
    id, instance_id, aud, role, email, email_confirmed_at,
    raw_app_meta_data, raw_user_meta_data, created_at, updated_at
  )
  VALUES (
    v_founder,
    '00000000-0000-0000-0000-000000000000',
    'authenticated',
    'authenticated',
    v_email,
    now(),
    '{"provider":"email","providers":["email"]}'::jsonb,
    jsonb_build_object('legal_name', v_legal_name, 'is_staff', true),
    now(),
    now()
  )
  ON CONFLICT (id) DO UPDATE SET
    email = excluded.email,
    email_confirmed_at = COALESCE(auth.users.email_confirmed_at, excluded.email_confirmed_at),
    raw_user_meta_data = excluded.raw_user_meta_data,
    updated_at = now();

  INSERT INTO auth.identities (
    id, user_id, identity_data, provider, provider_id,
    last_sign_in_at, created_at, updated_at
  )
  VALUES (
    gen_random_uuid(),
    v_founder,
    jsonb_build_object('sub', v_founder, 'email', v_email, 'email_verified', true),
    'email',
    v_founder::text,
    NULL,
    now(),
    now()
  )
  ON CONFLICT (provider_id, provider) DO UPDATE SET
    identity_data = excluded.identity_data,
    updated_at = now();

  INSERT INTO core.profiles (
    user_id, legal_name, display_name, kind, status, country_code, email_verified_at
  )
  VALUES (
    v_founder, v_legal_name, v_legal_name, 'staff', 'active', 'NG', now()
  )
  ON CONFLICT (user_id) DO UPDATE SET
    legal_name = excluded.legal_name,
    display_name = excluded.display_name,
    status = 'active',
    email_verified_at = COALESCE(core.profiles.email_verified_at, excluded.email_verified_at),
    updated_at = now();

  INSERT INTO core.staff_accounts (user_id, status, mfa_enrolled_at, webauthn_enrolled_at)
  VALUES (v_founder, 'active', now(), now())
  ON CONFLICT (user_id) DO UPDATE SET
    status = 'active',
    mfa_enrolled_at = COALESCE(core.staff_accounts.mfa_enrolled_at, now()),
    webauthn_enrolled_at = COALESCE(core.staff_accounts.webauthn_enrolled_at, now()),
    updated_at = now();

  INSERT INTO core.role_assignments (
    user_id, role_type, org_unit_type, org_unit_id,
    scope_start_date, scope_end_date, assigned_by, status
  )
  SELECT v_founder, 'SuperAdmin', NULL, NULL, CURRENT_DATE, NULL, v_founder, 'active'
  WHERE NOT EXISTS (
    SELECT 1 FROM core.role_assignments
    WHERE user_id = v_founder AND role_type = 'SuperAdmin' AND status = 'active'
  );

  INSERT INTO platform.settings (key, value, scope_type, scope_id, effective_from, set_by, reason)
  VALUES
    ('super_admin.email', to_jsonb(v_email::text), NULL, NULL, now(), v_founder, 'SuperAdmin bootstrap'),
    ('super_admin.legal_name', to_jsonb(v_legal_name), NULL, NULL, now(), v_founder, 'SuperAdmin bootstrap')
  ON CONFLICT DO NOTHING;
END $$;

SELECT
  u.email,
  p.legal_name,
  s.status AS staff_status,
  r.role_type,
  platform.settings_get('super_admin.email') #>> '{}' AS setting_email,
  platform.settings_get('super_admin.legal_name') #>> '{}' AS setting_legal_name
FROM auth.users u
JOIN core.profiles p ON p.user_id = u.id
LEFT JOIN core.staff_accounts s ON s.user_id = u.id
LEFT JOIN core.role_assignments r
  ON r.user_id = u.id AND r.role_type = 'SuperAdmin' AND r.status = 'active'
WHERE u.id = '00000000-0000-0000-0000-000000000001';
