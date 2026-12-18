-- Staff management and first-login onboarding.
-- Extends the existing core.create_staff_account path; no core table or RLS change.

-- 1. Keep core.create_staff_account as the single creation path, and add the
--    profile row that the disabled auth.users trigger used to create.
CREATE OR REPLACE FUNCTION core.create_staff_account(
  p_email citext,
  p_legal_name text,
  p_display_name text,
  p_role_type core.role_type,
  p_org_unit_type core.org_unit_type,
  p_org_unit_id uuid,
  p_scope_start_date date DEFAULT CURRENT_DATE,
  p_scope_end_date date DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_user_id uuid;
  v_temp_password text;
BEGIN
  IF NOT core.has_role('SuperAdmin') THEN
    RAISE EXCEPTION 'Only SuperAdmin can create staff accounts';
  END IF;

  PERFORM core.check_forbidden_role_pairs(
    p_user_id => NULL,
    p_new_role => p_role_type,
    p_new_scope_type => p_org_unit_type,
    p_new_scope_id => p_org_unit_id
  );

  v_temp_password := encode(extensions.gen_random_bytes(32), 'base64');

  INSERT INTO auth.users (
    instance_id,
    aud,
    role,
    email,
    encrypted_password,
    email_confirmed_at,
    raw_user_meta_data,
    created_at,
    updated_at
  ) VALUES (
    '00000000-0000-0000-0000-000000000000',
    'authenticated',
    'authenticated',
    p_email,
    extensions.crypt(v_temp_password, extensions.gen_salt('bf')),
    now(),
    jsonb_build_object('legal_name', p_legal_name, 'display_name', p_display_name, 'is_staff', true),
    now(),
    now()
  )
  RETURNING id INTO v_user_id;

  INSERT INTO core.profiles (user_id, legal_name, display_name, email_verified_at, kind, status)
  VALUES (v_user_id, p_legal_name, p_display_name, now(), 'staff', 'active')
  ON CONFLICT (user_id) DO NOTHING;

  INSERT INTO core.staff_accounts (user_id, status)
  VALUES (v_user_id, 'pending');

  INSERT INTO core.role_assignments (
    user_id, role_type, org_unit_type, org_unit_id,
    scope_start_date, scope_end_date, assigned_by, status
  ) VALUES (
    v_user_id, p_role_type, p_org_unit_type, p_org_unit_id,
    p_scope_start_date, p_scope_end_date, auth.uid(), 'active'
  );

  PERFORM core.audit(
    'STAFF_ACCOUNT_CREATE',
    'core.staff_accounts',
    v_user_id,
    NULL,
    jsonb_build_object('email', p_email, 'role', p_role_type, 'scope_type', p_org_unit_type, 'scope_id', p_org_unit_id),
    inet_client_addr(),
    gen_random_uuid()
  );

  INSERT INTO platform.outbox (event_type, payload, created_at)
  VALUES ('staff_account_created', jsonb_build_object('user_id', v_user_id, 'email', p_email, 'temp_password', v_temp_password), now());

  RETURN v_user_id;
END;
$$;

-- 2. api wrapper: the caller's JWT is preserved, so core.has_role() sees the admin.
CREATE OR REPLACE FUNCTION api.create_staff_account(
  p_email text,
  p_legal_name text,
  p_display_name text,
  p_role_type text,
  p_org_unit_type text,
  p_org_unit_id uuid,
  p_scope_start_date date DEFAULT CURRENT_DATE,
  p_scope_end_date date DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  RETURN core.create_staff_account(
    p_email::public.citext,
    p_legal_name,
    p_display_name,
    p_role_type::core.role_type,
    NULLIF(p_org_unit_type, '')::core.org_unit_type,
    p_org_unit_id,
    p_scope_start_date,
    p_scope_end_date
  );
END;
$$;

REVOKE ALL ON FUNCTION api.create_staff_account(text, text, text, text, text, uuid, date, date) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION api.create_staff_account(text, text, text, text, text, uuid, date, date) TO authenticated;

-- 3. api wrapper for role revocation (same actor-preserving pattern).
CREATE OR REPLACE FUNCTION api.revoke_role(
  p_assignment_id uuid,
  p_reason text
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  PERFORM core.revoke_role(p_assignment_id, p_reason);
END;
$$;

REVOKE ALL ON FUNCTION api.revoke_role(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION api.revoke_role(uuid, text) TO authenticated;

-- 4. First-login activation: the user must have verified TOTP and WebAuthn.
CREATE OR REPLACE FUNCTION api.complete_staff_onboarding()
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_totp boolean;
  v_webauthn boolean;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Not authenticated';
  END IF;

  SELECT EXISTS (
    SELECT 1 FROM auth.mfa_factors
    WHERE user_id = v_uid AND factor_type = 'totp' AND status = 'verified'
  ) INTO v_totp;

  SELECT EXISTS (
    SELECT 1 FROM auth.mfa_factors
    WHERE user_id = v_uid AND factor_type = 'webauthn' AND status = 'verified'
  ) INTO v_webauthn;

  IF NOT v_totp OR NOT v_webauthn THEN
    RAISE EXCEPTION 'TOTP and WebAuthn must be enrolled before activation';
  END IF;

  UPDATE core.staff_accounts
  SET status = 'active',
      mfa_enrolled_at = COALESCE(mfa_enrolled_at, now()),
      webauthn_enrolled_at = COALESCE(webauthn_enrolled_at, now())
  WHERE user_id = v_uid AND status = 'pending';

  IF NOT FOUND THEN
    RAISE EXCEPTION 'No pending staff account for this user';
  END IF;

  PERFORM core.audit(
    'STAFF_ONBOARDING_COMPLETE',
    'core.staff_accounts',
    v_uid,
    NULL,
    jsonb_build_object('totp', true, 'webauthn', true),
    NULL,
    gen_random_uuid()
  );
END;
$$;

REVOKE ALL ON FUNCTION api.complete_staff_onboarding() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION api.complete_staff_onboarding() TO authenticated;

-- 5. Invite template for the existing platform.outbox dispatch.
INSERT INTO comms.templates
  (code, class, locale, version, subject, body, merge_schema, status, approved_at)
VALUES
  ('staff_account_created', 'transactional', 'en', 1,
   'Your InnovaSci staff account',
   'Hello, your staff account {{email}} has been created. Sign in at the staff portal with this temporary password: {{temp_password}}. You will be asked to set a new password and enrol an authenticator and passkey.',
   '{"required":["email","temp_password"]}'::jsonb, 'approved', now())
ON CONFLICT (code, locale, version) DO NOTHING;
