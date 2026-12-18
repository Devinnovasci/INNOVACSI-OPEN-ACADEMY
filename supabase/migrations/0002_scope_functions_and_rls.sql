-- Migration 0002: Scope Functions, Audit, RLS, and Triggers
-- InnovaSci Open Academy - SM-A Foundation

-- ============================================================
-- HELPER FUNCTIONS
-- ============================================================

-- Get the current user's ID from auth.uid()
CREATE OR REPLACE FUNCTION core.current_user_id()
RETURNS uuid
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT auth.uid();
$$;

-- Get the current user's mfa_verified claim from JWT
CREATE OR REPLACE FUNCTION core.current_mfa_verified()
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT COALESCE((current_setting('request.jwt.claims', true)::jsonb ->> 'mfa_verified')::boolean, false);
$$;

-- Get the current user's staff claim from JWT
CREATE OR REPLACE FUNCTION core.current_is_staff()
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT COALESCE((current_setting('request.jwt.claims', true)::jsonb ->> 'staff')::boolean, false);
$$;

-- Get the current user's AAL (Authenticator Assurance Level)
CREATE OR REPLACE FUNCTION core.current_aal()
RETURNS text
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT COALESCE(current_setting('request.jwt.claims', true)::jsonb ->> 'aal', 'aal1');
$$;

-- Get the current user's AMR (Authentication Methods References)
CREATE OR REPLACE FUNCTION core.current_amr()
RETURNS text[]
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT COALESCE((current_setting('request.jwt.claims', true)::jsonb ->> 'amr')::text[], '{}'::text[]);
$$;

-- ============================================================
-- SCOPE FUNCTIONS (The one authorisation path)
-- ============================================================

-- core.has_role(role, unit_type, unit_id)
-- Returns true if the current user has an active assignment for the given role
-- that covers the specified org unit (through the org-unit tree)
CREATE OR REPLACE FUNCTION core.has_role(
  p_role core.role_type,
  p_unit_type core.org_unit_type DEFAULT NULL,
  p_unit_id uuid DEFAULT NULL
)
RETURNS boolean
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_user_id uuid := auth.uid();
  v_result boolean := false;
  v_mfa_verified boolean;
  v_is_staff boolean;
BEGIN
  -- Anonymous users have no roles
  IF v_user_id IS NULL THEN
    RETURN false;
  END IF;

  -- Check MFA verified for staff roles
  v_mfa_verified := core.current_mfa_verified();
  v_is_staff := core.current_is_staff();

  -- If user is staff, they must have mfa_verified = true
  IF v_is_staff AND NOT v_mfa_verified THEN
    RETURN false;
  END IF;

  -- Check for active role assignment
  SELECT EXISTS (
    SELECT 1
    FROM core.role_assignments ra
    WHERE ra.user_id = v_user_id
      AND ra.role_type = p_role
      AND ra.status = 'active'
      AND ra.scope_start_date <= CURRENT_DATE
      AND (ra.scope_end_date IS NULL OR ra.scope_end_date >= CURRENT_DATE)
      AND (
        -- If no unit specified, any assignment with this role qualifies
        (p_unit_type IS NULL AND p_unit_id IS NULL)
        OR
        -- Platform roles (null scope) match when no unit is specified
        (ra.org_unit_type IS NULL AND ra.org_unit_id IS NULL AND p_unit_type IS NULL AND p_unit_id IS NULL)
        OR
        -- Check if the assigned unit covers the requested unit via org.unit_closure
        (p_unit_type IS NOT NULL AND p_unit_id IS NOT NULL AND
         EXISTS (
           SELECT 1
           FROM org.unit_closure uc
           WHERE uc.ancestor_type::text = ra.org_unit_type::text
             AND uc.ancestor_id = ra.org_unit_id
             AND uc.descendant_type::text = p_unit_type::text
             AND uc.descendant_id = p_unit_id
         ))
      )
  ) INTO v_result;

  RETURN v_result;
END;
$$;

-- core.in_scope(unit_type, unit_id)
-- Returns true when any active assignment of the caller covers the unit
CREATE OR REPLACE FUNCTION core.in_scope(
  p_unit_type core.org_unit_type,
  p_unit_id uuid
)
RETURNS boolean
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_user_id uuid := auth.uid();
  v_result boolean := false;
  v_mfa_verified boolean;
  v_is_staff boolean;
BEGIN
  IF v_user_id IS NULL THEN
    RETURN false;
  END IF;

  v_mfa_verified := core.current_mfa_verified();
  v_is_staff := core.current_is_staff();

  IF v_is_staff AND NOT v_mfa_verified THEN
    RETURN false;
  END IF;

  SELECT EXISTS (
    SELECT 1
    FROM core.role_assignments ra
    WHERE ra.user_id = v_user_id
      AND ra.status = 'active'
      AND ra.scope_start_date <= CURRENT_DATE
      AND (ra.scope_end_date IS NULL OR ra.scope_end_date >= CURRENT_DATE)
      AND (
        -- Platform roles cover everything
        (ra.org_unit_type IS NULL AND ra.org_unit_id IS NULL)
        OR
        -- Check org unit closure
        EXISTS (
          SELECT 1
          FROM org.unit_closure uc
          WHERE uc.ancestor_type::text = ra.org_unit_type::text
            AND uc.ancestor_id = ra.org_unit_id
            AND uc.descendant_type::text = p_unit_type::text
            AND uc.descendant_id = p_unit_id
        )
      )
  ) INTO v_result;

  RETURN v_result;
END;
$$;

-- core.is_panel_member(panel)
-- Returns true if the current user is an active member of the panel
CREATE OR REPLACE FUNCTION core.is_panel_member(p_panel uuid)
RETURNS boolean
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_user_id uuid := auth.uid();
  v_result boolean := false;
BEGIN
  IF v_user_id IS NULL THEN
    RETURN false;
  END IF;

  SELECT EXISTS (
    SELECT 1
    FROM core.panel_members pm
    JOIN core.panels p ON p.id = pm.panel_id
    WHERE pm.panel_id = p_panel
      AND pm.user_id = v_user_id
      AND p.status IN ('active', 'decided')
  ) INTO v_result;

  RETURN v_result;
END;
$$;

-- core.is_recused(user, case_ref)
-- Returns true if the user is recused from the case
CREATE OR REPLACE FUNCTION core.is_recused(p_user_id uuid, p_case_ref text)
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
    FROM core.recusal_facts rf
    WHERE rf.user_id = p_user_id
      AND rf.case_ref = p_case_ref
  ) INTO v_result;

  RETURN v_result;
END;
$$;

-- core.current_role_for(action)
-- Returns the role the caller is acting under for a given action
-- This is written into the audit row
CREATE OR REPLACE FUNCTION core.current_role_for(p_action text)
RETURNS core.role_type
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_user_id uuid := auth.uid();
  v_role core.role_type;
BEGIN
  IF v_user_id IS NULL THEN
    RETURN NULL;
  END IF;

  -- Get the highest priority active role for the user
  -- Priority order based on role hierarchy
  SELECT ra.role_type INTO v_role
  FROM core.role_assignments ra
  WHERE ra.user_id = v_user_id
    AND ra.status = 'active'
    AND ra.scope_start_date <= CURRENT_DATE
    AND (ra.scope_end_date IS NULL OR ra.scope_end_date >= CURRENT_DATE)
  ORDER BY
    CASE ra.role_type
      WHEN 'SuperAdmin' THEN 1
      WHEN 'SystemAdmin' THEN 2
      WHEN 'AcademicDirector' THEN 3
      WHEN 'FinanceOfficer' THEN 4
      WHEN 'Registrar' THEN 5
      WHEN 'ExaminationOfficer' THEN 6
      WHEN 'ProgrammeLead' THEN 7
      WHEN 'CurriculumQualityLead' THEN 8
      WHEN 'AdmissionOfficer' THEN 9
      WHEN 'CareerServicesOfficer' THEN 10
      WHEN 'AlumniCommsOfficer' THEN 11
      WHEN 'Support' THEN 12
      WHEN 'Instructor' THEN 13
      WHEN 'AssociateModerator' THEN 14
      WHEN 'MentorTA' THEN 15
      WHEN 'DataProtectionOfficer' THEN 16
      ELSE 100
    END
  LIMIT 1;

  RETURN v_role;
END;
$$;

-- ============================================================
-- AUDIT LOG FUNCTION
-- ============================================================

-- core.audit() - Called from triggers and privileged functions
-- Appends an immutable row to the audit log with hash chain
CREATE OR REPLACE FUNCTION core.audit(
  p_action text,
  p_object_type text,
  p_object_id uuid DEFAULT NULL,
  p_before jsonb DEFAULT NULL,
  p_after jsonb DEFAULT NULL,
  p_ip inet DEFAULT NULL,
  p_request_id uuid DEFAULT NULL
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_actor_id uuid := auth.uid();
  v_acting_role core.role_type := core.current_role_for(p_action);
  v_prev_hash bytea;
  v_row_hash bytea;
  v_canonical_row text;
BEGIN
  -- Get the previous row's hash for the chain
  SELECT row_hash INTO v_prev_hash
  FROM core.audit_log
  ORDER BY occurred_at DESC, id DESC
  LIMIT 1;

  IF v_prev_hash IS NULL THEN
    v_prev_hash := decode('0000000000000000000000000000000000000000000000000000000000000000', 'hex');
  END IF;

  -- Build canonical row for hashing
  v_canonical_row := concat_ws('|',
    v_actor_id::text,
    COALESCE(v_acting_role::text, ''),
    p_action,
    p_object_type,
    COALESCE(p_object_id::text, ''),
    COALESCE(p_before::text, ''),
    COALESCE(p_after::text, ''),
    COALESCE(p_ip::text, ''),
    COALESCE(p_request_id::text, ''),
    v_prev_hash::text
  );

  v_row_hash := extensions.digest(v_canonical_row, 'sha256');

  INSERT INTO core.audit_log (
    actor_user_id,
    acting_role,
    action,
    object_type,
    object_id,
    before,
    after,
    ip,
    request_id,
    prev_hash,
    row_hash
  ) VALUES (
    v_actor_id,
    v_acting_role,
    p_action,
    p_object_type,
    p_object_id,
    p_before,
    p_after,
    p_ip,
    p_request_id,
    v_prev_hash,
    v_row_hash
  );
END;
$$;

-- ============================================================
-- TRIGGERS
-- ============================================================

-- Trigger function for audit logging on core tables
CREATE OR REPLACE FUNCTION core.audit_trigger()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_action text;
  v_before jsonb;
  v_after jsonb;
BEGIN
  v_action := TG_OP || '_' || TG_TABLE_NAME;

  IF TG_OP = 'INSERT' THEN
    v_before := NULL;
    v_after := to_jsonb(NEW);
  ELSIF TG_OP = 'UPDATE' THEN
    v_before := to_jsonb(OLD);
    v_after := to_jsonb(NEW);
  ELSIF TG_OP = 'DELETE' THEN
    v_before := to_jsonb(OLD);
    v_after := NULL;
  END IF;

  PERFORM core.audit(
    v_action,
    TG_TABLE_SCHEMA || '.' || TG_TABLE_NAME,
    COALESCE(NEW.id, OLD.id),
    v_before,
    v_after,
    inet_client_addr(),
    gen_random_uuid()
  );

  RETURN NULL; -- AFTER trigger
END;
$$;

-- Apply audit triggers to core tables
DROP TRIGGER IF EXISTS audit_role_assignments ON core.role_assignments;
CREATE TRIGGER audit_role_assignments
  AFTER INSERT OR UPDATE OR DELETE ON core.role_assignments
  FOR EACH ROW EXECUTE FUNCTION core.audit_trigger();

DROP TRIGGER IF EXISTS audit_staff_accounts ON core.staff_accounts;
CREATE TRIGGER audit_staff_accounts
  AFTER INSERT OR UPDATE OR DELETE ON core.staff_accounts
  FOR EACH ROW EXECUTE FUNCTION core.audit_trigger();

DROP TRIGGER IF EXISTS audit_panels ON core.panels;
CREATE TRIGGER audit_panels
  AFTER INSERT OR UPDATE OR DELETE ON core.panels
  FOR EACH ROW EXECUTE FUNCTION core.audit_trigger();

DROP TRIGGER IF EXISTS audit_panel_members ON core.panel_members;
CREATE TRIGGER audit_panel_members
  AFTER INSERT OR UPDATE OR DELETE ON core.panel_members
  FOR EACH ROW EXECUTE FUNCTION core.audit_trigger();

DROP TRIGGER IF EXISTS audit_recusal_facts ON core.recusal_facts;
CREATE TRIGGER audit_recusal_facts
  AFTER INSERT OR UPDATE OR DELETE ON core.recusal_facts
  FOR EACH ROW EXECUTE FUNCTION core.audit_trigger();

DROP TRIGGER IF EXISTS audit_delegations ON core.delegations;
CREATE TRIGGER audit_delegations
  AFTER INSERT OR UPDATE OR DELETE ON core.delegations
  FOR EACH ROW EXECUTE FUNCTION core.audit_trigger();

DROP TRIGGER IF EXISTS audit_factor_reset_requests ON core.factor_reset_requests;
CREATE TRIGGER audit_factor_reset_requests
  AFTER INSERT OR UPDATE OR DELETE ON core.factor_reset_requests
  FOR EACH ROW EXECUTE FUNCTION core.audit_trigger();

DROP TRIGGER IF EXISTS audit_settings ON platform.settings;
CREATE TRIGGER audit_settings
  AFTER INSERT OR UPDATE OR DELETE ON platform.settings
  FOR EACH ROW EXECUTE FUNCTION core.audit_trigger();

-- Prevent updates/deletes on audit_log
CREATE OR REPLACE FUNCTION core.prevent_audit_mutation()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  RAISE EXCEPTION 'Audit log is append-only. Updates and deletes are forbidden.';
END;
$$;

DROP TRIGGER IF EXISTS prevent_audit_update_delete ON core.audit_log;
CREATE TRIGGER prevent_audit_update_delete
  BEFORE UPDATE OR DELETE ON core.audit_log
  FOR EACH ROW EXECUTE FUNCTION core.prevent_audit_mutation();

-- REVOKE UPDATE, DELETE, TRUNCATE on audit_log from all roles
REVOKE UPDATE, DELETE, TRUNCATE ON core.audit_log FROM PUBLIC;
REVOKE UPDATE, DELETE, TRUNCATE ON core.audit_log FROM authenticated;
REVOKE UPDATE, DELETE, TRUNCATE ON core.audit_log FROM anon;
REVOKE UPDATE, DELETE, TRUNCATE ON core.audit_log FROM service_role;

-- ============================================================
-- PROFILE TRIGGER (created on auth.users)
-- ============================================================

CREATE OR REPLACE FUNCTION core.handle_new_user()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  INSERT INTO core.profiles (user_id, legal_name, display_name, email_verified_at, kind)
  VALUES (
    NEW.id,
    COALESCE(NEW.raw_user_meta_data->>'legal_name', NEW.email),
    NEW.raw_user_meta_data->>'display_name',
    NEW.email_confirmed_at,
    CASE
      WHEN NEW.raw_user_meta_data->>'is_staff' = 'true' THEN 'staff'::core.profile_kind
      ELSE 'applicant'::core.profile_kind
    END
  )
  ON CONFLICT (user_id) DO NOTHING;

  RETURN NEW;
END;
$$;

-- This trigger is created in Supabase Auth dashboard or via admin API
-- CREATE TRIGGER on_auth_user_created
--   AFTER INSERT ON auth.users
--   FOR EACH ROW EXECUTE FUNCTION core.handle_new_user();

-- ============================================================
-- RLS POLICIES
-- ============================================================

-- Enable RLS on all core tables
ALTER TABLE core.profiles ENABLE ROW LEVEL SECURITY;
ALTER TABLE core.role_assignments ENABLE ROW LEVEL SECURITY;
ALTER TABLE core.staff_accounts ENABLE ROW LEVEL SECURITY;
ALTER TABLE core.panels ENABLE ROW LEVEL SECURITY;
ALTER TABLE core.panel_members ENABLE ROW LEVEL SECURITY;
ALTER TABLE core.recusal_facts ENABLE ROW LEVEL SECURITY;
ALTER TABLE core.delegations ENABLE ROW LEVEL SECURITY;
ALTER TABLE core.factor_reset_requests ENABLE ROW LEVEL SECURITY;
ALTER TABLE core.audit_log ENABLE ROW LEVEL SECURITY;
ALTER TABLE platform.settings ENABLE ROW LEVEL SECURITY;
ALTER TABLE core.student_devices ENABLE ROW LEVEL SECURITY;
ALTER TABLE core.security_events ENABLE ROW LEVEL SECURITY;
ALTER TABLE core.stepup_challenges ENABLE ROW LEVEL SECURITY;
ALTER TABLE core.stepup_grants ENABLE ROW LEVEL SECURITY;
ALTER TABLE core.approvals ENABLE ROW LEVEL SECURITY;

-- core.profiles: Users read own profile; staff with scope read others
DROP POLICY IF EXISTS profiles_self_read ON core.profiles;
CREATE POLICY profiles_self_read ON core.profiles
  FOR SELECT TO authenticated
  USING (user_id = auth.uid());

DROP POLICY IF EXISTS profiles_staff_read ON core.profiles;
CREATE POLICY profiles_staff_read ON core.profiles
  FOR SELECT TO authenticated
  USING (
    core.has_role('Support')
    OR core.has_role('AdmissionOfficer')
    OR core.has_role('Registrar')
    OR core.has_role('SuperAdmin')
    OR core.has_role('SystemAdmin')
    OR core.has_role('DataProtectionOfficer')
  );

-- core.role_assignments: Staff with appropriate roles can read
DROP POLICY IF EXISTS role_assignments_read ON core.role_assignments;
CREATE POLICY role_assignments_read ON core.role_assignments
  FOR SELECT TO authenticated
  USING (
    core.has_role('SuperAdmin')
    OR core.has_role('SystemAdmin')
    OR core.has_role('AcademicDirector')
    OR core.has_role('Registrar')
    OR core.has_role('AdmissionOfficer')
    OR core.has_role('DataProtectionOfficer')
    OR user_id = auth.uid() -- Users can see their own assignments
  );

-- Only SuperAdmin can modify role assignments
DROP POLICY IF EXISTS role_assignments_modify ON core.role_assignments;
CREATE POLICY role_assignments_modify ON core.role_assignments
  FOR ALL TO authenticated
  USING (core.has_role('SuperAdmin'))
  WITH CHECK (core.has_role('SuperAdmin'));

-- core.staff_accounts: Only SuperAdmin and SystemAdmin can read/modify
DROP POLICY IF EXISTS staff_accounts_read ON core.staff_accounts;
CREATE POLICY staff_accounts_read ON core.staff_accounts
  FOR SELECT TO authenticated
  USING (core.has_role('SuperAdmin') OR core.has_role('SystemAdmin'));

DROP POLICY IF EXISTS staff_accounts_modify ON core.staff_accounts;
CREATE POLICY staff_accounts_modify ON core.staff_accounts
  FOR ALL TO authenticated
  USING (core.has_role('SuperAdmin'))
  WITH CHECK (core.has_role('SuperAdmin'));

-- core.panels: Panel members and DPO/Academic Director can read
DROP POLICY IF EXISTS panels_read ON core.panels;
CREATE POLICY panels_read ON core.panels
  FOR SELECT TO authenticated
  USING (
    core.is_panel_member(id)
    OR core.has_role('AcademicDirector')
    OR core.has_role('DataProtectionOfficer')
    OR core.has_role('SuperAdmin')
    OR core.has_role('SystemAdmin')
  );

DROP POLICY IF EXISTS panels_modify ON core.panels;
CREATE POLICY panels_modify ON core.panels
  FOR ALL TO authenticated
  USING (core.has_role('AcademicDirector') OR core.has_role('SuperAdmin'))
  WITH CHECK (core.has_role('AcademicDirector') OR core.has_role('SuperAdmin'));

-- core.panel_members: Panel members and Academic Director can read
DROP POLICY IF EXISTS panel_members_read ON core.panel_members;
CREATE POLICY panel_members_read ON core.panel_members
  FOR SELECT TO authenticated
  USING (
    core.is_panel_member(panel_id)
    OR core.has_role('AcademicDirector')
    OR core.has_role('SuperAdmin')
    OR core.has_role('SystemAdmin')
  );

DROP POLICY IF EXISTS panel_members_modify ON core.panel_members;
CREATE POLICY panel_members_modify ON core.panel_members
  FOR ALL TO authenticated
  USING (core.has_role('AcademicDirector') OR core.has_role('SuperAdmin'))
  WITH CHECK (core.has_role('AcademicDirector') OR core.has_role('SuperAdmin'));

-- core.recusal_facts: Users see their own; panel chairs and DPO see all
DROP POLICY IF EXISTS recusal_facts_read ON core.recusal_facts;
CREATE POLICY recusal_facts_read ON core.recusal_facts
  FOR SELECT TO authenticated
  USING (
    user_id = auth.uid()
    OR core.has_role('AcademicDirector')
    OR core.has_role('DataProtectionOfficer')
    OR core.has_role('SuperAdmin')
    OR core.has_role('SystemAdmin')
    OR EXISTS (
      SELECT 1 FROM core.panel_members pm
      JOIN core.panels p ON p.id = pm.panel_id
      WHERE pm.user_id = auth.uid()
        AND p.case_ref = recusal_facts.case_ref
        AND pm.role_in_panel = 'chair'
    )
  );

DROP POLICY IF EXISTS recusal_facts_insert ON core.recusal_facts;
CREATE POLICY recusal_facts_insert ON core.recusal_facts
  FOR INSERT TO authenticated
  WITH CHECK (
    -- Other groups insert recusal facts when they create links
    core.has_role('Instructor')
    OR core.has_role('MentorTA')
    OR core.has_role('AssociateModerator')
    OR core.has_role('ExaminationOfficer')
    OR core.has_role('ProgrammeLead')
    OR core.has_role('SuperAdmin')
  );

-- core.delegations: From/to users and Academic Director can read
DROP POLICY IF EXISTS delegations_read ON core.delegations;
CREATE POLICY delegations_read ON core.delegations
  FOR SELECT TO authenticated
  USING (
    from_user_id = auth.uid()
    OR to_user_id = auth.uid()
    OR core.has_role('AcademicDirector')
    OR core.has_role('SuperAdmin')
    OR core.has_role('SystemAdmin')
  );

DROP POLICY IF EXISTS delegations_modify ON core.delegations;
CREATE POLICY delegations_modify ON core.delegations
  FOR ALL TO authenticated
  USING (core.has_role('AcademicDirector') OR core.has_role('SuperAdmin'))
  WITH CHECK (core.has_role('AcademicDirector') OR core.has_role('SuperAdmin'));

-- core.factor_reset_requests: Subject, requester, and approvers can read
DROP POLICY IF EXISTS factor_reset_read ON core.factor_reset_requests;
CREATE POLICY factor_reset_read ON core.factor_reset_requests
  FOR SELECT TO authenticated
  USING (
    user_id = auth.uid()
    OR requested_by = auth.uid()
    OR approver_1 = auth.uid()
    OR approver_2 = auth.uid()
    OR core.has_role('SuperAdmin')
    OR core.has_role('SystemAdmin')
  );

DROP POLICY IF EXISTS factor_reset_modify ON core.factor_reset_requests;
CREATE POLICY factor_reset_modify ON core.factor_reset_requests
  FOR ALL TO authenticated
  USING (
    (requested_by = auth.uid() AND status = 'pending')
    OR (approver_1 = auth.uid() AND status = 'pending')
    OR (approver_2 = auth.uid() AND status = 'pending')
    OR core.has_role('SuperAdmin')
  )
  WITH CHECK (
    (requested_by = auth.uid() AND status = 'pending')
    OR (approver_1 = auth.uid() AND status = 'pending')
    OR (approver_2 = auth.uid() AND status = 'pending')
    OR core.has_role('SuperAdmin')
  );

-- core.audit_log: Read access for DPO, Academic Director, Finance Officer (monthly review)
DROP POLICY IF EXISTS audit_log_read ON core.audit_log;
CREATE POLICY audit_log_read ON core.audit_log
  FOR SELECT TO authenticated
  USING (
    core.has_role('DataProtectionOfficer')
    OR core.has_role('AcademicDirector')
    OR core.has_role('FinanceOfficer')
    OR core.has_role('SuperAdmin')
    OR core.has_role('SystemAdmin')
  );

-- No INSERT/UPDATE/DELETE policies for audit_log (append-only via core.audit())

-- platform.settings: Read for all authenticated; write for specific roles
DROP POLICY IF EXISTS settings_read ON platform.settings;
CREATE POLICY settings_read ON platform.settings
  FOR SELECT TO authenticated
  USING (true);

DROP POLICY IF EXISTS settings_write ON platform.settings;
CREATE POLICY settings_write ON platform.settings
  FOR INSERT TO authenticated
  WITH CHECK (
    core.has_role('SuperAdmin')
    OR core.has_role('SystemAdmin')
    OR core.has_role('AcademicDirector')
    OR core.has_role('FinanceOfficer')
    OR core.has_role('Registrar')
    OR core.has_role('AdmissionOfficer')
    OR core.has_role('ExaminationOfficer')
    OR core.has_role('CurriculumQualityLead')
  );

-- core.student_devices: Users see their own devices
DROP POLICY IF EXISTS student_devices_self ON core.student_devices;
CREATE POLICY student_devices_self ON core.student_devices
  FOR ALL TO authenticated
  USING (user_id = auth.uid())
  WITH CHECK (user_id = auth.uid());

DROP POLICY IF EXISTS student_devices_support ON core.student_devices;
CREATE POLICY student_devices_support ON core.student_devices
  FOR SELECT TO authenticated
  USING (core.has_role('Support') OR core.has_role('SuperAdmin') OR core.has_role('SystemAdmin'));

-- core.security_events: Users see their own; Support and DPO see all
DROP POLICY IF EXISTS security_events_self ON core.security_events;
CREATE POLICY security_events_self ON core.security_events
  FOR SELECT TO authenticated
  USING (user_id = auth.uid());

DROP POLICY IF EXISTS security_events_staff ON core.security_events;
CREATE POLICY security_events_staff ON core.security_events
  FOR ALL TO authenticated
  USING (core.has_role('Support') OR core.has_role('DataProtectionOfficer') OR core.has_role('SuperAdmin') OR core.has_role('SystemAdmin'))
  WITH CHECK (core.has_role('Support') OR core.has_role('SuperAdmin') OR core.has_role('SystemAdmin'));

-- core.stepup_challenges: Users see their own unconsumed challenges
DROP POLICY IF EXISTS stepup_challenges_self ON core.stepup_challenges;
CREATE POLICY stepup_challenges_self ON core.stepup_challenges
  FOR SELECT TO authenticated
  USING (user_id = auth.uid() AND consumed_at IS NULL);

DROP POLICY IF EXISTS stepup_challenges_insert ON core.stepup_challenges;
CREATE POLICY stepup_challenges_insert ON core.stepup_challenges
  FOR INSERT TO authenticated
  WITH CHECK (user_id = auth.uid());

-- core.stepup_grants: Users see their own active grants
DROP POLICY IF EXISTS stepup_grants_self ON core.stepup_grants;
CREATE POLICY stepup_grants_self ON core.stepup_grants
  FOR SELECT TO authenticated
  USING (user_id = auth.uid() AND consumed_at IS NULL AND expires_at > now());

-- core.approvals: Requester and approvers can read
DROP POLICY IF EXISTS approvals_read ON core.approvals;
CREATE POLICY approvals_read ON core.approvals
  FOR SELECT TO authenticated
  USING (
    requester_id = auth.uid()
    OR approver_1_id = auth.uid()
    OR approver_2_id = auth.uid()
    OR core.has_role('SuperAdmin')
    OR core.has_role('SystemAdmin')
  );

DROP POLICY IF EXISTS approvals_modify ON core.approvals;
CREATE POLICY approvals_modify ON core.approvals
  FOR ALL TO authenticated
  USING (
    (requester_id = auth.uid() AND status = 'pending')
    OR (approver_1_id = auth.uid() AND status = 'pending')
    OR (approver_2_id = auth.uid() AND status = 'pending')
    OR core.has_role('SuperAdmin')
  )
  WITH CHECK (
    (requester_id = auth.uid() AND status = 'pending')
    OR (approver_1_id = auth.uid() AND status = 'pending')
    OR (approver_2_id = auth.uid() AND status = 'pending')
    OR core.has_role('SuperAdmin')
  );

-- ============================================================
-- GRANTS
-- ============================================================

GRANT USAGE ON SCHEMA core TO authenticated;
GRANT USAGE ON SCHEMA platform TO authenticated;

GRANT SELECT ON core.profiles TO authenticated;
GRANT SELECT ON core.role_assignments TO authenticated;
GRANT SELECT ON core.staff_accounts TO authenticated;
GRANT SELECT ON core.panels TO authenticated;
GRANT SELECT ON core.panel_members TO authenticated;
GRANT SELECT ON core.recusal_facts TO authenticated;
GRANT SELECT ON core.delegations TO authenticated;
GRANT SELECT ON core.factor_reset_requests TO authenticated;
GRANT SELECT ON core.audit_log TO authenticated;
GRANT SELECT ON platform.settings TO authenticated;
GRANT SELECT ON core.student_devices TO authenticated;
GRANT SELECT ON core.security_events TO authenticated;
GRANT SELECT ON core.stepup_challenges TO authenticated;
GRANT SELECT ON core.stepup_grants TO authenticated;
GRANT SELECT ON core.approvals TO authenticated;

GRANT EXECUTE ON FUNCTION core.has_role TO authenticated;
GRANT EXECUTE ON FUNCTION core.in_scope TO authenticated;
GRANT EXECUTE ON FUNCTION core.is_panel_member TO authenticated;
GRANT EXECUTE ON FUNCTION core.is_recused TO authenticated;
GRANT EXECUTE ON FUNCTION core.current_role_for TO authenticated;
GRANT EXECUTE ON FUNCTION core.audit TO authenticated;
GRANT EXECUTE ON FUNCTION core.current_user_id TO authenticated;
GRANT EXECUTE ON FUNCTION core.current_mfa_verified TO authenticated;
GRANT EXECUTE ON FUNCTION core.current_is_staff TO authenticated;
GRANT EXECUTE ON FUNCTION core.current_aal TO authenticated;
GRANT EXECUTE ON FUNCTION core.current_amr TO authenticated;