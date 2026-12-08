-- Migration 0014: staff notice administration surface
-- The staff portal needs a real read model and role capabilities for the
-- notice workflow. The browser still reads only the api schema; every write
-- goes through the existing notice functions, which enforce the role gate.

-- settings_get returns JSON null when a key is absent. Treat that as an empty
-- list so the component guard works before the seed has run.
CREATE OR REPLACE FUNCTION notice.component_allowed(p_code text, p_name text DEFAULT NULL)
RETURNS boolean
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_forbidden jsonb := COALESCE(
    NULLIF(platform.settings_get('notice.components.forbidden'), 'null'::jsonb),
    '[]'::jsonb
  );
  v_code text := lower(COALESCE(p_code, ''));
  v_name text := lower(COALESCE(p_name, ''));
BEGIN
  IF v_code = ANY (SELECT jsonb_array_elements_text(v_forbidden)) THEN
    RETURN false;
  END IF;
  IF v_name IN ('virtual library', 'virtual labs', 'virtual lab') THEN
    RETURN false;
  END IF;
  RETURN true;
END;
$$;

-- The staff portal is a service component in its own right.
INSERT INTO notice.components (code, name, description, owner_role, is_external)
VALUES ('staff_portal', 'Staff portal', 'The staff portal and notice administration', 'SystemAdmin', false)
ON CONFLICT (code) DO NOTHING;

-- A path map row for the staff routes. Fresh databases get this from seed 0009;
-- an existing project needs the new row, and settings history is kept.
DO $$
DECLARE
  v_user uuid;
  v_page_map jsonb;
BEGIN
  SELECT id INTO v_user FROM auth.users ORDER BY created_at LIMIT 1;
  IF v_user IS NULL THEN
    RETURN;
  END IF;
  SELECT value INTO v_page_map
  FROM platform.settings
  WHERE key = 'notice.page_map' AND scope_type IS NULL AND scope_id IS NULL
  ORDER BY effective_from DESC
  LIMIT 1;
  IF v_page_map IS NOT NULL THEN
    -- The settings audit trigger reads auth.uid(); migrations run outside a
    -- request, so act as the account that owns the row for this transaction.
    PERFORM set_config('request.jwt.claim.sub', v_user::text, true);
    PERFORM set_config('request.jwt.claim.role', 'authenticated', true);
    INSERT INTO platform.settings (key, value, scope_type, scope_id, effective_from, set_by, reason)
    VALUES (
      'notice.page_map',
      jsonb_set(v_page_map, '{staff}', '{"/":"staff_portal","/notices":"staff_portal","/signin":"signin"}'::jsonb),
      NULL, NULL, now(), v_user, 'Staff notice administration routes'
    );
  END IF;
END;
$$;

CREATE OR REPLACE FUNCTION notice.require_admin_reader()
RETURNS uuid
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_user uuid := auth.uid();
BEGIN
  IF v_user IS NULL THEN
    PERFORM notice.fail('authentication_required');
  END IF;
  IF NOT (
    core.has_role('SystemAdmin')
    OR core.has_role('AcademicDirector')
    OR core.has_role('Registrar')
    OR core.has_role('FinanceOfficer')
    OR core.has_role('AdmissionOfficer')
    OR core.has_role('ExaminationOfficer')
    OR core.has_role('AlumniCommsOfficer')
    OR core.has_role('Support')
    OR core.has_role('DataProtectionOfficer')
  ) THEN
    RAISE EXCEPTION 'not authorised to read the notice administration list'
      USING ERRCODE = 'insufficient_privilege';
  END IF;
  RETURN v_user;
END;
$$;

CREATE OR REPLACE FUNCTION api.notice_admin_context()
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_user uuid := notice.require_admin_reader();
  v_approvers jsonb := COALESCE(
    NULLIF(platform.settings_get('notice.approvers'), 'null'::jsonb),
    '["AcademicDirector","Registrar","FinanceOfficer","AdmissionOfficer"]'::jsonb
  );
  v_is_approver boolean := false;
  v_role text;
BEGIN
  FOR v_role IN SELECT jsonb_array_elements_text(v_approvers) LOOP
    IF core.has_role(v_role::core.role_type) THEN
      v_is_approver := true;
    END IF;
  END LOOP;

  RETURN jsonb_build_object(
    'capabilities', jsonb_build_object(
      'manage', core.has_role('SystemAdmin'),
      'approve', v_is_approver,
      'publish', core.has_role('SystemAdmin'),
      'breach_clear', core.has_role('DataProtectionOfficer'),
      'breach_approve', core.has_role('AcademicDirector')
    ),
    'components', COALESCE((
      SELECT jsonb_agg(jsonb_build_object(
        'code', c.code,
        'name', c.name,
        'description', c.description,
        'owner_role', c.owner_role,
        'is_external', c.is_external
      ) ORDER BY c.name)
      FROM notice.components c
      WHERE c.status = 'active'
    ), '[]'::jsonb),
    'templates', COALESCE((
      SELECT jsonb_agg(jsonb_build_object(
        'code', t.code,
        'kind', t.kind,
        'label', t.label,
        'strip_text', t.strip_text,
        'detail_text', t.detail_text
      ) ORDER BY t.label, t.code)
      FROM notice.templates t
      WHERE t.status = 'approved'
    ), '[]'::jsonb),
    'windows', COALESCE((
      SELECT jsonb_agg(jsonb_build_object(
        'id', w.id,
        'starts_at', w.starts_at,
        'ends_at', w.ends_at,
        'impact', w.impact,
        'reason', w.reason,
        'status', w.status,
        'components', COALESCE((
          SELECT jsonb_agg(wc.component_code ORDER BY wc.component_code)
          FROM notice.window_components wc
          WHERE wc.window_id = w.id
        ), '[]'::jsonb)
      ) ORDER BY w.starts_at)
      FROM notice.windows w
      WHERE w.status IN ('draft', 'approved')
    ), '[]'::jsonb),
    'settings', jsonb_build_object(
      'labels', COALESCE(NULLIF(platform.settings_get('notice.labels'), 'null'::jsonb), '{}'::jsonb),
      'lead_time_hours_planned_maintenance', platform.setting_int('notice.lead_time_hours.planned_maintenance', 72),
      'disruption_update_minutes', platform.setting_int('notice.disruption_update_minutes', 30),
      'approvers', v_approvers,
      'max_visible', platform.setting_int('notice.max_visible', 1),
      'admin_list_max', platform.setting_int('notice.admin_list_max', 100),
      'finished_display_minutes', platform.setting_int('notice.finished_display_minutes', 60)
    )
  );
END;
$$;

CREATE OR REPLACE FUNCTION api.notice_admin_list(p_limit int DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_user uuid := notice.require_admin_reader();
  v_cap int := GREATEST(platform.setting_int('notice.admin_list_max', 100), 1);
  v_limit int := LEAST(GREATEST(COALESCE(p_limit, v_cap), 1), v_cap);
BEGIN
  RETURN COALESCE((
    SELECT jsonb_agg(jsonb_build_object(
      'id', n.id,
      'kind', n.kind,
      'status', n.status,
      'label', n.label,
      'strip_text', n.strip_text,
      'detail_text', n.detail_text,
      'starts_at', n.starts_at,
      'ends_at', n.ends_at,
      'next_update_at', n.next_update_at,
      'window_id', n.window_id,
      'revision', n.revision,
      'dismissible', n.dismissible,
      'notify', n.notify,
      'emergency', n.emergency,
      'emergency_reason', n.emergency_reason,
      'breach_wording', n.breach_wording,
      'breach_cleared_at', n.breach_cleared_at,
      'breach_approved_at', n.breach_approved_at,
      'external_service_note', n.external_service_note,
      'resolved_text', n.resolved_text,
      'created_by', n.created_by,
      'approved_by', n.approved_by,
      'approved_at', n.approved_at,
      'published_at', n.published_at,
      'created_at', n.created_at,
      'updated_at', n.updated_at,
      'components', COALESCE((
        SELECT jsonb_agg(nc.component_code ORDER BY nc.component_code)
        FROM notice.notice_components nc
        WHERE nc.notice_id = n.id
      ), '[]'::jsonb),
      'portals', COALESCE((
        SELECT jsonb_agg(portal_value ORDER BY portal_value)
        FROM (
          SELECT DISTINCT a.portal::text AS portal_value
          FROM notice.audiences a
          WHERE a.notice_id = n.id AND a.portal IS NOT NULL
        ) p
      ), '[]'::jsonb),
      'roles', COALESCE((
        SELECT jsonb_agg(role_value ORDER BY role_value)
        FROM (
          SELECT DISTINCT a.role_type::text AS role_value
          FROM notice.audiences a
          WHERE a.notice_id = n.id AND a.role_type IS NOT NULL
        ) r
      ), '[]'::jsonb),
      'window_status', w.status,
      'window_starts_at', w.starts_at,
      'window_ends_at', w.ends_at,
      'approval_status', a.status,
      'updates', COALESCE((
        SELECT jsonb_agg(jsonb_build_object(
          'id', u.id,
          'at', u.at,
          'text', u.text,
          'new_phase', u.new_phase,
          'revision', u.revision
        ) ORDER BY u.at DESC)
        FROM notice.updates u
        WHERE u.notice_id = n.id
      ), '[]'::jsonb)
    ) ORDER BY
      CASE n.status
        WHEN 'active' THEN 0
        WHEN 'pending_approval' THEN 1
        WHEN 'scheduled' THEN 2
        WHEN 'draft' THEN 3
        WHEN 'resolved' THEN 4
        WHEN 'expired' THEN 5
        ELSE 6
      END,
      n.starts_at DESC)
    FROM (
      SELECT *
      FROM notice.notices
      ORDER BY updated_at DESC
      LIMIT v_limit
    ) n
    LEFT JOIN notice.windows w ON w.id = n.window_id
    LEFT JOIN core.approvals a ON a.id = n.approval_id
  ), '[]'::jsonb);
END;
$$;

CREATE OR REPLACE FUNCTION api.notice_admin_audience_preview(p_notice_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  PERFORM notice.require_admin_reader();
  RETURN notice.audience_preview(p_notice_id);
END;
$$;

CREATE OR REPLACE FUNCTION api.notice_clear_breach_wording(p_notice_id uuid)
RETURNS void
LANGUAGE sql
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT notice.clear_breach_wording(p_notice_id);
$$;

CREATE OR REPLACE FUNCTION api.notice_approve_breach_wording(p_notice_id uuid)
RETURNS void
LANGUAGE sql
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT notice.approve_breach_wording(p_notice_id);
$$;

-- The job list is for the approver. Keep the role gate on the API wrapper.
CREATE OR REPLACE FUNCTION api.notice_jobs(p_window_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  PERFORM notice.require_admin_reader();
  RETURN (
    SELECT COALESCE(jsonb_agg(to_jsonb(x)), '[]'::jsonb)
    FROM notice.jobs_in_window(p_window_id) x
  );
END;
$$;

REVOKE ALL ON FUNCTION api.notice_admin_context() FROM PUBLIC;
REVOKE ALL ON FUNCTION api.notice_admin_list(int) FROM PUBLIC;
REVOKE ALL ON FUNCTION api.notice_admin_audience_preview(uuid) FROM PUBLIC;
REVOKE ALL ON FUNCTION api.notice_clear_breach_wording(uuid) FROM PUBLIC;
REVOKE ALL ON FUNCTION api.notice_approve_breach_wording(uuid) FROM PUBLIC;
REVOKE ALL ON FUNCTION api.notice_jobs(uuid) FROM PUBLIC;

GRANT EXECUTE ON FUNCTION api.notice_admin_context() TO authenticated;
GRANT EXECUTE ON FUNCTION api.notice_admin_list(int) TO authenticated;
GRANT EXECUTE ON FUNCTION api.notice_admin_audience_preview(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION api.notice_clear_breach_wording(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION api.notice_approve_breach_wording(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION api.notice_jobs(uuid) TO authenticated;
