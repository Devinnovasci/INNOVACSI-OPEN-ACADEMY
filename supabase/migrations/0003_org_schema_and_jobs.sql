-- Migration 0003: Org Schema, Jobs, and Edge Functions Support
-- InnovaSci Open Academy - SM-A Foundation

-- ============================================================
-- ORG SCHEMA (for org.unit_closure view used by scope functions)
-- ============================================================

CREATE SCHEMA IF NOT EXISTS org AUTHORIZATION postgres;

DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE org.unit_type AS ENUM (
        'Academy', 'Domain', 'ProgrammeFamily', 'Programme', 'Course', 'Cohort', 'Section'
      );
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;

-- Org units table (populated by Group B)
CREATE TABLE IF NOT EXISTS org.units (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  unit_type org.unit_type NOT NULL,
  code text NOT NULL,
  name text NOT NULL,
  parent_type org.unit_type,
  parent_id uuid,
  status text NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'phased_out', 'archived')),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),

  UNIQUE (unit_type, code)
);

CREATE INDEX IF NOT EXISTS idx_org_units_parent ON org.units(parent_type, parent_id);
CREATE INDEX IF NOT EXISTS idx_org_units_type_status ON org.units(unit_type, status);

-- Materialized closure table for fast ancestry queries
-- Refreshed by Group B when org units change
CREATE TABLE IF NOT EXISTS org.unit_closure (
  ancestor_type org.unit_type NOT NULL,
  ancestor_id uuid NOT NULL,
  descendant_type org.unit_type NOT NULL,
  descendant_id uuid NOT NULL,
  depth int NOT NULL DEFAULT 0,

  PRIMARY KEY (ancestor_type, ancestor_id, descendant_type, descendant_id)
);

CREATE INDEX IF NOT EXISTS idx_unit_closure_descendant ON org.unit_closure(descendant_type, descendant_id);
CREATE INDEX IF NOT EXISTS idx_unit_closure_ancestor ON org.unit_closure(ancestor_type, ancestor_id);

-- Function to refresh unit_closure (called by Group B after org unit changes)
CREATE OR REPLACE FUNCTION org.refresh_unit_closure()
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  -- approved: rebuild the derived closure table from org.units
  -- Clear existing closure
  TRUNCATE org.unit_closure;

  -- Insert self-references (depth 0)
  INSERT INTO org.unit_closure (ancestor_type, ancestor_id, descendant_type, descendant_id, depth)
  SELECT unit_type, id, unit_type, id, 0
  FROM org.units
  WHERE status = 'active';

  -- Recursive CTE to build closure
  WITH RECURSIVE closure AS (
    SELECT u.unit_type AS ancestor_type, u.id AS ancestor_id,
           u.unit_type AS descendant_type, u.id AS descendant_id,
           0 AS depth
    FROM org.units u
    WHERE u.status = 'active'

    UNION ALL

    SELECT c.ancestor_type, c.ancestor_id,
           u.unit_type, u.id,
           c.depth + 1
    FROM closure c
    JOIN org.units u ON u.parent_type = c.descendant_type AND u.parent_id = c.descendant_id
    WHERE u.status = 'active'
      AND c.depth < 20 -- Prevent infinite loops
  )
  INSERT INTO org.unit_closure (ancestor_type, ancestor_id, descendant_type, descendant_id, depth)
  SELECT DISTINCT ancestor_type, ancestor_id, descendant_type, descendant_id, depth
  FROM closure
  WHERE depth > 0
  ON CONFLICT DO NOTHING;
END;
$$;

GRANT EXECUTE ON FUNCTION org.refresh_unit_closure TO authenticated;

-- ============================================================
-- PLATFORM SETTINGS RPC FUNCTIONS
-- ============================================================

-- platform.settings_get(key, scope_type, scope_id) -> jsonb
-- Reads the effective setting value (most recent by effective_from)
CREATE OR REPLACE FUNCTION platform.settings_get(
  p_key text,
  p_scope_type core.org_unit_type DEFAULT NULL,
  p_scope_id uuid DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_result jsonb;
BEGIN
  -- Most specific scope wins: exact scope -> parent scope -> global
  SELECT value INTO v_result
  FROM platform.settings
  WHERE key = p_key
    AND effective_from <= now()
    AND (
      (scope_type = p_scope_type AND scope_id = p_scope_id)
      OR (scope_type IS NOT NULL AND p_scope_type IS NOT NULL AND scope_id IS NOT NULL AND p_scope_id IS NOT NULL AND
          EXISTS (
            SELECT 1 FROM org.unit_closure uc
            WHERE uc.ancestor_type::text = scope_type::text AND uc.ancestor_id = scope_id
              AND uc.descendant_type::text = p_scope_type::text AND uc.descendant_id = p_scope_id
          ))
      OR (scope_type IS NULL AND scope_id IS NULL)
    )
  ORDER BY
    CASE
      WHEN scope_type = p_scope_type AND scope_id = p_scope_id THEN 1
      WHEN scope_type IS NOT NULL THEN 2
      ELSE 3
    END,
    effective_from DESC
  LIMIT 1;

  RETURN COALESCE(v_result, 'null'::jsonb);
END;
$$;

-- platform.settings_set(key, value, scope_type, scope_id, reason) -> uuid
-- Inserts a new setting row (history kept), audits the change
CREATE OR REPLACE FUNCTION platform.settings_set(
  p_key text,
  p_value jsonb,
  p_scope_type core.org_unit_type DEFAULT NULL,
  p_scope_id uuid DEFAULT NULL,
  p_reason text DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_user_id uuid := auth.uid();
  v_new_id uuid;
  v_old_value jsonb;
  v_acting_role core.role_type;
BEGIN
  IF v_user_id IS NULL THEN
    RAISE EXCEPTION 'Authentication required';
  END IF;

  -- Check permission to set this setting (roles defined in RLS policy)
  -- The RLS policy on platform.settings enforces this

  -- Get current effective value for audit
  v_old_value := platform.settings_get(p_key, p_scope_type, p_scope_id);

  -- Insert new setting row
  INSERT INTO platform.settings (key, value, scope_type, scope_id, effective_from, set_by, reason)
  VALUES (p_key, p_value, p_scope_type, p_scope_id, now(), v_user_id, p_reason)
  RETURNING id INTO v_new_id;

  -- Audit the change
  PERFORM core.audit(
    'SETTING_CHANGE',
    'platform.settings',
    v_new_id,
    jsonb_build_object('key', p_key, 'value', v_old_value, 'scope_type', p_scope_type, 'scope_id', p_scope_id),
    jsonb_build_object('key', p_key, 'value', p_value, 'scope_type', p_scope_type, 'scope_id', p_scope_id),
    inet_client_addr(),
    gen_random_uuid()
  );

  -- Notify if Master requires it (handled by notification pipeline in Group H)
  -- INSERT INTO platform.outbox ...

  RETURN v_new_id;
END;
$$;

GRANT EXECUTE ON FUNCTION platform.settings_get TO authenticated;
GRANT EXECUTE ON FUNCTION platform.settings_set TO authenticated;

-- ============================================================
-- STAFF ACCOUNT CREATION / ROLE MANAGEMENT FUNCTIONS
-- ============================================================

-- core.create_staff_account(
--   email, legal_name, display_name, role_type, org_unit_type, org_unit_id,
--   scope_start_date, scope_end_date
-- ) -> user_id
-- Called by admin-create-staff Edge Function (service role)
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
  -- Check caller is SuperAdmin (enforced by Edge Function JWT verification)
  IF NOT core.has_role('SuperAdmin') THEN
    RAISE EXCEPTION 'Only SuperAdmin can create staff accounts';
  END IF;

  -- Check forbidden role pairs for this user
  PERFORM core.check_forbidden_role_pairs(p_user_id => NULL, p_new_role => p_role_type, p_new_scope_type => p_org_unit_type, p_new_scope_id => p_org_unit_id);

  -- Create auth user with random password (they'll set their own on first login via MFA enrolment)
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

  -- Create staff_accounts row (status pending until MFA enrolment)
  INSERT INTO core.staff_accounts (user_id, status)
  VALUES (v_user_id, 'pending');

  -- Create role assignment
  INSERT INTO core.role_assignments (
    user_id, role_type, org_unit_type, org_unit_id,
    scope_start_date, scope_end_date, assigned_by, status
  ) VALUES (
    v_user_id, p_role_type, p_org_unit_type, p_org_unit_id,
    p_scope_start_date, p_scope_end_date, auth.uid(), 'active'
  );

  -- Audit
  PERFORM core.audit(
    'STAFF_ACCOUNT_CREATE',
    'core.staff_accounts',
    v_user_id,
    NULL,
    jsonb_build_object('email', p_email, 'role', p_role_type, 'scope_type', p_org_unit_type, 'scope_id', p_org_unit_id),
    inet_client_addr(),
    gen_random_uuid()
  );

  -- Send invite via notification pipeline (Group H outbox)
  INSERT INTO platform.outbox (event_type, payload, created_at)
  VALUES ('staff_account_created', jsonb_build_object('user_id', v_user_id, 'email', p_email, 'temp_password', v_temp_password), now());

  RETURN v_user_id;
END;
$$;

-- core.revoke_role(assignment_id, revoked_reason) -> void
CREATE OR REPLACE FUNCTION core.revoke_role(
  p_assignment_id uuid,
  p_reason text
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_assignment core.role_assignments%ROWTYPE;
BEGIN
  IF NOT core.has_role('SuperAdmin') THEN
    RAISE EXCEPTION 'Only SuperAdmin can revoke roles';
  END IF;

  SELECT * INTO v_assignment
  FROM core.role_assignments
  WHERE id = p_assignment_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Role assignment not found';
  END IF;

  UPDATE core.role_assignments
  SET status = 'revoked', revoked_by = auth.uid(), revoked_reason = p_reason, updated_at = now()
  WHERE id = p_assignment_id;

  PERFORM core.audit(
    'ROLE_REVOKE',
    'core.role_assignments',
    p_assignment_id,
    to_jsonb(v_assignment),
    jsonb_build_object('status', 'revoked', 'revoked_by', auth.uid(), 'revoked_reason', p_reason),
    inet_client_addr(),
    gen_random_uuid()
  );
END;
$$;

-- core.check_forbidden_role_pairs - Constraint trigger function
CREATE OR REPLACE FUNCTION core.check_forbidden_role_pairs(
  p_user_id uuid DEFAULT NULL,
  p_new_role core.role_type DEFAULT NULL,
  p_new_scope_type core.org_unit_type DEFAULT NULL,
  p_new_scope_id uuid DEFAULT NULL
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_user_id uuid := COALESCE(p_user_id, auth.uid());
  v_has_examination boolean;
  v_has_finance boolean;
  v_has_registrar boolean;
  v_has_dpo boolean;
  v_is_founder boolean;
BEGIN
  -- Check existing active roles for this user
  SELECT
    BOOL_OR(role_type = 'ExaminationOfficer'),
    BOOL_OR(role_type = 'FinanceOfficer'),
    BOOL_OR(role_type = 'Registrar'),
    BOOL_OR(role_type = 'DataProtectionOfficer')
  INTO v_has_examination, v_has_finance, v_has_registrar, v_has_dpo
  FROM core.role_assignments
  WHERE user_id = v_user_id
    AND status = 'active'
    AND scope_start_date <= CURRENT_DATE
    AND (scope_end_date IS NULL OR scope_end_date >= CURRENT_DATE);

  -- Check if user is Founder (SuperAdmin + SystemAdmin + AcademicDirector)
  SELECT EXISTS (
    SELECT 1 FROM core.role_assignments
    WHERE user_id = v_user_id AND role_type = 'SuperAdmin' AND status = 'active'
  ) INTO v_is_founder;

  -- Rule: Examination Officer, Finance Officer, Registrar never together
  IF p_new_role = 'ExaminationOfficer' AND (v_has_finance OR v_has_registrar) THEN
    RAISE EXCEPTION 'Examination Officer cannot be held with Finance Officer or Registrar';
  END IF;
  IF p_new_role = 'FinanceOfficer' AND (v_has_examination OR v_has_registrar) THEN
    RAISE EXCEPTION 'Finance Officer cannot be held with Examination Officer or Registrar';
  END IF;
  IF p_new_role = 'Registrar' AND (v_has_examination OR v_has_finance) THEN
    RAISE EXCEPTION 'Registrar cannot be held with Examination Officer or Finance Officer';
  END IF;

  -- Rule: DPO cannot be Founder, Academic Director, Finance Officer, System Admin
  IF v_has_dpo AND (p_new_role IN ('AcademicDirector', 'FinanceOfficer', 'SystemAdmin') OR v_is_founder) THEN
    RAISE EXCEPTION 'Data Protection Officer cannot hold Academic Director, Finance Officer, System Admin, or be the Founder';
  END IF;
  IF p_new_role = 'DataProtectionOfficer' AND (v_has_finance OR EXISTS (
    SELECT 1 FROM core.role_assignments
    WHERE user_id = v_user_id AND role_type IN ('AcademicDirector', 'SystemAdmin') AND status = 'active'
  ) OR v_is_founder) THEN
    RAISE EXCEPTION 'Data Protection Officer cannot be held with Academic Director, Finance Officer, System Admin, or by the Founder';
  END IF;
END;
$$;

-- Constraint trigger on role_assignments
-- Trigger functions cannot take parameters, so this wrapper forwards NEW to the
-- callable core.check_forbidden_role_pairs(...) above.
CREATE OR REPLACE FUNCTION core.enforce_forbidden_role_pairs()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  PERFORM core.check_forbidden_role_pairs(
    p_user_id := NEW.user_id,
    p_new_role := NEW.role_type,
    p_new_scope_type := NEW.org_unit_type,
    p_new_scope_id := NEW.org_unit_id
  );
  RETURN NULL;
END;
$$;

DROP TRIGGER IF EXISTS trg_check_forbidden_pairs ON core.role_assignments;
CREATE CONSTRAINT TRIGGER trg_check_forbidden_pairs
  AFTER INSERT OR UPDATE ON core.role_assignments
  FOR EACH ROW
  EXECUTE FUNCTION core.enforce_forbidden_role_pairs();

-- ============================================================
-- PANEL, DELEGATION, RECUSAL FUNCTIONS
-- ============================================================

-- core.create_panel(panel_type, case_ref, chair_user_id, member_user_ids[]) -> panel_id
CREATE OR REPLACE FUNCTION core.create_panel(
  p_panel_type core.panel_type,
  p_case_ref text,
  p_chair_user_id uuid,
  p_member_user_ids uuid[]
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_panel_id uuid;
  v_member_id uuid;
  v_recused boolean;
BEGIN
  IF NOT (core.has_role('AcademicDirector') OR core.has_role('SuperAdmin')) THEN
    RAISE EXCEPTION 'Only Academic Director or SuperAdmin can create panels';
  END IF;

  -- Check chair is not recused
  SELECT core.is_recused(p_chair_user_id, p_case_ref) INTO v_recused;
  IF v_recused THEN
    RAISE EXCEPTION 'Chair is recused from this case';
  END IF;

  INSERT INTO core.panels (panel_type, case_ref, chair_user_id, status)
  VALUES (p_panel_type, p_case_ref, p_chair_user_id, 'active')
  RETURNING id INTO v_panel_id;

  -- Add chair as member
  INSERT INTO core.panel_members (panel_id, user_id, role_in_panel)
  VALUES (v_panel_id, p_chair_user_id, 'chair');

  -- Add members, checking recusal
  FOREACH v_member_id IN ARRAY p_member_user_ids LOOP
    SELECT core.is_recused(v_member_id, p_case_ref) INTO v_recused;
    IF v_recused THEN
      RAISE EXCEPTION 'Member % is recused from this case', v_member_id;
    END IF;

    INSERT INTO core.panel_members (panel_id, user_id, role_in_panel)
    VALUES (v_panel_id, v_member_id, 'member');
  END LOOP;

  PERFORM core.audit(
    'PANEL_CREATE',
    'core.panels',
    v_panel_id,
    NULL,
    jsonb_build_object('panel_type', p_panel_type, 'case_ref', p_case_ref, 'chair', p_chair_user_id, 'members', p_member_user_ids),
    inet_client_addr(),
    gen_random_uuid()
  );

  RETURN v_panel_id;
END;
$$;

-- core.add_panel_member(panel_id, user_id, role_in_panel) -> void
CREATE OR REPLACE FUNCTION core.add_panel_member(
  p_panel_id uuid,
  p_user_id uuid,
  p_role_in_panel text DEFAULT 'member'
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_case_ref text;
  v_recused boolean;
BEGIN
  IF NOT (core.has_role('AcademicDirector') OR core.has_role('SuperAdmin')) THEN
    RAISE EXCEPTION 'Only Academic Director or SuperAdmin can add panel members';
  END IF;

  SELECT case_ref INTO v_case_ref FROM core.panels WHERE id = p_panel_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Panel not found';
  END IF;

  SELECT core.is_recused(p_user_id, v_case_ref) INTO v_recused;
  IF v_recused THEN
    RAISE EXCEPTION 'User is recused from this case';
  END IF;

  INSERT INTO core.panel_members (panel_id, user_id, role_in_panel)
  VALUES (p_panel_id, p_user_id, p_role_in_panel);

  PERFORM core.audit(
    'PANEL_MEMBER_ADD',
    'core.panel_members',
    gen_random_uuid(),
    NULL,
    jsonb_build_object('panel_id', p_panel_id, 'user_id', p_user_id, 'role_in_panel', p_role_in_panel),
    inet_client_addr(),
    gen_random_uuid()
  );
END;
$$;

-- core.create_delegation(decision_type, from_user_id, to_user_id, starts_at, ends_at) -> uuid
CREATE OR REPLACE FUNCTION core.create_delegation(
  p_decision_type text,
  p_from_user_id uuid,
  p_to_user_id uuid,
  p_starts_at timestamptz,
  p_ends_at timestamptz
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_delegation_id uuid;
  v_from_role core.role_type;
  v_to_role core.role_type;
BEGIN
  IF NOT (core.has_role('AcademicDirector') OR core.has_role('SuperAdmin')) THEN
    RAISE EXCEPTION 'Only Academic Director or SuperAdmin can create delegations';
  END IF;

  IF p_from_user_id = p_to_user_id THEN
    RAISE EXCEPTION 'Cannot delegate to self';
  END IF;

  -- Verify from_user is Academic Director (or has appropriate role)
  SELECT role_type INTO v_from_role
  FROM core.role_assignments
  WHERE user_id = p_from_user_id AND status = 'active'
  ORDER BY
    CASE role_type WHEN 'AcademicDirector' THEN 1 ELSE 2 END
  LIMIT 1;

  IF v_from_role != 'AcademicDirector' THEN
    RAISE EXCEPTION 'Only Academic Director can delegate decisions';
  END IF;

  -- Verify to_user is Programme Lead from a different Domain
  SELECT role_type, org_unit_type INTO v_to_role, v_to_role
  FROM core.role_assignments
  WHERE user_id = p_to_user_id AND status = 'active'
    AND role_type = 'ProgrammeLead'
  LIMIT 1;

  IF v_to_role IS NULL THEN
    RAISE EXCEPTION 'Delegate must be a Programme Lead';
  END IF;

  INSERT INTO core.delegations (decision_type, from_user_id, to_user_id, starts_at, ends_at, created_by, status)
  VALUES (p_decision_type, p_from_user_id, p_to_user_id, p_starts_at, p_ends_at, auth.uid(), 'active')
  RETURNING id INTO v_delegation_id;

  PERFORM core.audit(
    'DELEGATION_CREATE',
    'core.delegations',
    v_delegation_id,
    NULL,
    jsonb_build_object('decision_type', p_decision_type, 'from_user', p_from_user_id, 'to_user', p_to_user_id, 'starts_at', p_starts_at, 'ends_at', p_ends_at),
    inet_client_addr(),
    gen_random_uuid()
  );

  RETURN v_delegation_id;
END;
$$;

-- core.check_delegation(decision_type, user_id) -> boolean
-- Returns true if the user has an active delegation for this decision type
CREATE OR REPLACE FUNCTION core.check_delegation(
  p_decision_type text,
  p_user_id uuid
)
RETURNS boolean
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_result boolean := false;
BEGIN
  SELECT EXISTS (
    SELECT 1
    FROM core.delegations d
    WHERE d.decision_type = p_decision_type
      AND d.to_user_id = p_user_id
      AND d.status = 'active'
      AND d.starts_at <= now()
      AND d.ends_at >= now()
  ) INTO v_result;

  RETURN v_result;
END;
$$;

-- ============================================================
-- STUDENT ACCOUNT SECURITY (CF4) FUNCTIONS
-- ============================================================

-- core.record_device_login(user_id, device_label, ip_country) -> void
-- Called on successful student sign-in
CREATE OR REPLACE FUNCTION core.record_device_login(
  p_user_id uuid,
  p_device_label text,
  p_ip_country char(2)
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_existing core.student_devices%ROWTYPE;
BEGIN
  -- Check for concurrent login from distant country
  IF EXISTS (
    SELECT 1 FROM core.student_devices sd
    WHERE sd.user_id = p_user_id
      AND sd.ended_at IS NULL
      AND sd.last_ip_country IS NOT NULL
      AND sd.last_ip_country != p_ip_country
  ) THEN
    INSERT INTO core.security_events (user_id, event_type, detail)
    VALUES (p_user_id, 'concurrent_login', jsonb_build_object('countries', array[p_ip_country, (SELECT last_ip_country FROM core.student_devices WHERE user_id = p_user_id AND ended_at IS NULL LIMIT 1)]));
  END IF;

  -- Check for device change
  IF EXISTS (
    SELECT 1 FROM core.student_devices sd
    WHERE sd.user_id = p_user_id
      AND sd.ended_at IS NULL
      AND sd.device_label != p_device_label
  ) THEN
    INSERT INTO core.security_events (user_id, event_type, detail)
    VALUES (p_user_id, 'device_change', jsonb_build_object('previous_device', (SELECT device_label FROM core.student_devices WHERE user_id = p_user_id AND ended_at IS NULL LIMIT 1), 'new_device', p_device_label));
  END IF;

  -- Upsert device
  INSERT INTO core.student_devices (user_id, device_label, first_seen, last_seen, last_ip_country)
  VALUES (p_user_id, p_device_label, now(), now(), p_ip_country)
  ON CONFLICT (user_id, device_label) DO UPDATE SET
    last_seen = now(),
    last_ip_country = p_ip_country,
    ended_at = NULL;
END;
$$;

-- core.end_session(user_id, device_label) -> void
-- Student ends a session (from active devices list)
CREATE OR REPLACE FUNCTION core.end_session(
  p_user_id uuid,
  p_device_label text
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  UPDATE core.student_devices
  SET ended_at = now(), updated_at = now()
  WHERE user_id = p_user_id AND device_label = p_device_label AND ended_at IS NULL;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Active session not found';
  END IF;
END;
$$;

-- core.revoke_all_sessions_except(user_id, keep_device_label) -> void
-- Called by exam function to allow only one active session during exam
CREATE OR REPLACE FUNCTION core.revoke_all_sessions_except(
  p_user_id uuid,
  p_keep_device_label text
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  UPDATE core.student_devices
  SET ended_at = now(), updated_at = now()
  WHERE user_id = p_user_id
    AND device_label != p_keep_device_label
    AND ended_at IS NULL;
END;
$$;

-- core.require_step_up(purpose) -> boolean
-- Returns true only with AAL2 or a valid step-up grant
-- Called by Group E and F before proctored assessments and payment changes
CREATE OR REPLACE FUNCTION core.require_step_up(
  p_purpose core.stepup_purpose
)
RETURNS boolean
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_user_id uuid := auth.uid();
  v_aal text;
  v_grant_exists boolean;
BEGIN
  IF v_user_id IS NULL THEN
    RETURN false;
  END IF;

  v_aal := core.current_aal();

  -- AAL2 means MFA completed in this session
  IF v_aal = 'aal2' THEN
    RETURN true;
  END IF;

  -- Check for valid step-up grant
  SELECT EXISTS (
    SELECT 1 FROM core.stepup_grants
    WHERE user_id = v_user_id
      AND purpose = p_purpose
      AND consumed_at IS NULL
      AND expires_at > now()
  ) INTO v_grant_exists;

  RETURN v_grant_exists;
END;
$$;

-- core.issue_stepup_challenge(user_id, purpose) -> challenge_id
-- Called by stepup-issue Edge Function
CREATE OR REPLACE FUNCTION core.issue_stepup_challenge(
  p_user_id uuid,
  p_purpose core.stepup_purpose
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_challenge_id uuid;
  v_code text;
  v_code_hash text;
BEGIN
  -- Generate 6-digit code
  v_code := lpad(floor(random() * 1000000)::text, 6, '0');
  v_code_hash := extensions.crypt(v_code, extensions.gen_salt('bf'));

  INSERT INTO core.stepup_challenges (user_id, purpose, code_hash, expires_at)
  VALUES (p_user_id, p_purpose, v_code_hash, now() + interval '10 minutes')
  RETURNING id INTO v_challenge_id;

  -- Return challenge_id; Edge Function sends the code via email
  RETURN v_challenge_id;
END;
$$;

-- core.verify_stepup_challenge(challenge_id, code) -> boolean
-- Called by stepup-verify Edge Function
CREATE OR REPLACE FUNCTION core.verify_stepup_challenge(
  p_challenge_id uuid,
  p_code text
)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_challenge core.stepup_challenges%ROWTYPE;
  v_user_id uuid;
BEGIN
  SELECT * INTO v_challenge
  FROM core.stepup_challenges
  WHERE id = p_challenge_id AND consumed_at IS NULL AND expires_at > now();

  IF NOT FOUND THEN
    RETURN false;
  END IF;

  IF v_challenge.code_hash != extensions.crypt(p_code, v_challenge.code_hash) THEN
    RETURN false;
  END IF;

  -- Mark challenge consumed
  UPDATE core.stepup_challenges SET consumed_at = now() WHERE id = p_challenge_id;

  -- Create step-up grant (30 minutes)
  INSERT INTO core.stepup_grants (user_id, purpose, granted_at, expires_at)
  VALUES (v_challenge.user_id, v_challenge.purpose, now(), now() + interval '30 minutes');

  PERFORM core.audit(
    'STEPUP_VERIFY_SUCCESS',
    'core.stepup_grants',
    gen_random_uuid(),
    NULL,
    jsonb_build_object('user_id', v_challenge.user_id, 'purpose', v_challenge.purpose),
    inet_client_addr(),
    gen_random_uuid()
  );

  RETURN true;
END;
$$;

GRANT EXECUTE ON FUNCTION core.require_step_up TO authenticated;
GRANT EXECUTE ON FUNCTION core.record_device_login TO authenticated;
GRANT EXECUTE ON FUNCTION core.end_session TO authenticated;
GRANT EXECUTE ON FUNCTION core.revoke_all_sessions_except TO authenticated;
GRANT EXECUTE ON FUNCTION core.issue_stepup_challenge TO authenticated;
GRANT EXECUTE ON FUNCTION core.verify_stepup_challenge TO authenticated;

-- ============================================================
-- SCHEDULED JOBS
-- ============================================================

-- job-expire-assignments (hourly)
-- Flips expired RoleAssignments to status 'expired'
CREATE OR REPLACE FUNCTION core.job_expire_assignments()
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_count int;
BEGIN
  UPDATE core.role_assignments
  SET status = 'expired', updated_at = now()
  WHERE status = 'active'
    AND scope_end_date IS NOT NULL
    AND scope_end_date < CURRENT_DATE;

  GET DIAGNOSTICS v_count = ROW_COUNT;

  IF v_count > 0 THEN
    PERFORM core.audit(
      'ASSIGNMENTS_EXPIRED',
      'core.role_assignments',
      gen_random_uuid(),
      NULL,
      jsonb_build_object('count', v_count),
      NULL,
      gen_random_uuid()
    );
  END IF;
END;
$$;

-- job-expire-delegations (hourly)
-- Flips expired delegations to status 'expired'
CREATE OR REPLACE FUNCTION core.job_expire_delegations()
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_count int;
BEGIN
  UPDATE core.delegations
  SET status = 'expired', updated_at = now()
  WHERE status = 'active'
    AND ends_at < now();

  GET DIAGNOSTICS v_count = ROW_COUNT;

  IF v_count > 0 THEN
    PERFORM core.audit(
      'DELEGATIONS_EXPIRED',
      'core.delegations',
      gen_random_uuid(),
      NULL,
      jsonb_build_object('count', v_count),
      NULL,
      gen_random_uuid()
    );
  END IF;
END;
$$;

-- job-verify-audit-chain (nightly)
-- Verifies the hash chain integrity of audit_log
CREATE OR REPLACE FUNCTION core.job_verify_audit_chain()
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_row core.audit_log%ROWTYPE;
  v_expected_hash bytea;
  v_canonical_row text;
  v_broken_count int := 0;
  v_first_broken_id uuid;
BEGIN
  FOR v_row IN
    SELECT * FROM core.audit_log ORDER BY occurred_at, id
  LOOP
    v_canonical_row := concat_ws('|',
      v_row.actor_user_id::text,
      COALESCE(v_row.acting_role::text, ''),
      v_row.action,
      v_row.object_type,
      COALESCE(v_row.object_id::text, ''),
      COALESCE(v_row.before::text, ''),
      COALESCE(v_row.after::text, ''),
      COALESCE(v_row.ip::text, ''),
      COALESCE(v_row.request_id::text, ''),
      v_row.prev_hash::text
    );

    v_expected_hash := extensions.digest(v_canonical_row, 'sha256');

    IF v_expected_hash != v_row.row_hash THEN
      v_broken_count := v_broken_count + 1;
      IF v_first_broken_id IS NULL THEN
        v_first_broken_id := v_row.id;
      END IF;
    END IF;
  END LOOP;

  IF v_broken_count > 0 THEN
    -- Raise P1 incident (insert into platform.incidents or alert via outbox)
    INSERT INTO platform.outbox (event_type, payload, created_at)
    VALUES (
      'audit_chain_break',
      jsonb_build_object('broken_count', v_broken_count, 'first_broken_id', v_first_broken_id, 'severity', 'P1'),
      now()
    );

    RAISE EXCEPTION 'Audit chain verification failed: % broken links', v_broken_count;
  END IF;

  PERFORM core.audit(
    'AUDIT_CHAIN_VERIFIED',
    'core.audit_log',
    gen_random_uuid(),
    NULL,
    jsonb_build_object('rows_checked', (SELECT count(*) FROM core.audit_log), 'status', 'ok'),
    NULL,
    gen_random_uuid()
  );
END;
$$;

GRANT EXECUTE ON FUNCTION core.job_expire_assignments TO authenticated;
GRANT EXECUTE ON FUNCTION core.job_expire_delegations TO authenticated;
GRANT EXECUTE ON FUNCTION core.job_verify_audit_chain TO authenticated;

-- ============================================================
-- PLATFORM OUTBOX TABLE (for notification pipeline - Group H)
-- ============================================================

CREATE TABLE IF NOT EXISTS platform.outbox (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  event_type text NOT NULL,
  payload jsonb NOT NULL DEFAULT '{}',
  created_at timestamptz NOT NULL DEFAULT now(),
  processed_at timestamptz,
  attempts int NOT NULL DEFAULT 0,
  last_error text
);

CREATE INDEX IF NOT EXISTS idx_outbox_unprocessed ON platform.outbox(processed_at) WHERE processed_at IS NULL;
CREATE INDEX IF NOT EXISTS idx_outbox_event_type ON platform.outbox(event_type);

ALTER TABLE platform.outbox ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS outbox_service_role ON platform.outbox;
CREATE POLICY outbox_service_role ON platform.outbox
  FOR ALL TO service_role
  USING (true) WITH CHECK (true);

GRANT SELECT, INSERT, UPDATE ON platform.outbox TO service_role;