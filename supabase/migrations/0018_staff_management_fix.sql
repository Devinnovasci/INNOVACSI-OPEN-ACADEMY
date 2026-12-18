-- 0018: fix staff user creation.
-- auth.users.id has no default, so core.create_staff_account must supply it.
-- The api wrapper is SECURITY DEFINER so the authenticated caller does not need
-- EXECUTE on the core function; core.has_role() still reads the caller's JWT.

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
    id,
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
    gen_random_uuid(),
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
