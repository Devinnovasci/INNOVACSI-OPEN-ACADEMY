-- 0020: API wrappers and read models for the applicant, admissions and finance screens.
-- Additive: no existing table, function, route or policy is changed.

CREATE OR REPLACE VIEW api.public_level_runs WITH (security_invoker = true) AS
SELECT
  lr.id AS level_run_id,
  lr.family_id,
  f.name AS family_name,
  f.domain_id,
  d.name AS domain_name,
  lr.intake_id,
  i.label AS intake_label,
  lr.level,
  lr.kind,
  lr.starts_on,
  lr.ends_on,
  lr.admission_closes_on,
  lr.status
FROM academic.level_runs lr
JOIN org.programme_families f ON f.id = lr.family_id
JOIN org.domains d ON d.id = f.domain_id
JOIN academic.intakes i ON i.id = lr.intake_id
WHERE lr.status IN ('planned', 'open') AND i.status = 'open';

GRANT SELECT ON api.public_level_runs TO anon, authenticated;

CREATE OR REPLACE FUNCTION api.start_application(
  p_family_id uuid,
  p_level_run_id uuid,
  p_entry_level academic.level DEFAULT 'beginner',
  p_date_of_birth date DEFAULT NULL,
  p_country_code char(2) DEFAULT NULL,
  p_source text DEFAULT NULL,
  p_utm jsonb DEFAULT NULL,
  p_promo_code text DEFAULT NULL,
  p_referral_code text DEFAULT NULL,
  p_sponsor_seat_id uuid DEFAULT NULL,
  p_lead_id uuid DEFAULT NULL
)
RETURNS uuid
LANGUAGE sql
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT admissions.start_application(
    p_family_id, p_level_run_id, p_entry_level, p_date_of_birth, p_country_code,
    p_source, p_utm, p_promo_code, p_referral_code, p_sponsor_seat_id, p_lead_id
  );
$$;

GRANT EXECUTE ON FUNCTION api.start_application(
  uuid, uuid, academic.level, date, character, text, jsonb, text, text, uuid, uuid
) TO authenticated;

CREATE OR REPLACE VIEW api.admission_queue WITH (security_invoker = true) AS
SELECT
  a.id AS application_id,
  a.applicant_id,
  a.family_id,
  f.name AS family_name,
  a.level_run_id,
  lr.level,
  lr.kind,
  lr.intake_id,
  i.label AS intake_label,
  a.entry_level,
  a.status,
  a.submitted_at,
  a.created_at,
  p.legal_name,
  p.display_name,
  p.country_code
FROM admissions.applications a
JOIN academic.level_runs lr ON lr.id = a.level_run_id
JOIN org.programme_families f ON f.id = a.family_id
JOIN academic.intakes i ON i.id = lr.intake_id
JOIN core.profiles p ON p.user_id = a.applicant_id;

GRANT SELECT ON api.admission_queue TO authenticated;

CREATE OR REPLACE FUNCTION api.decide_application(
  p_application_id uuid,
  p_decision admissions.decision_type,
  p_reason text DEFAULT NULL,
  p_programme_lead_signoff_by uuid DEFAULT NULL
)
RETURNS void
LANGUAGE sql
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT admissions.decide_application(
    p_application_id, p_decision, p_reason,
    COALESCE(p_programme_lead_signoff_by, auth.uid())
  );
$$;

GRANT EXECUTE ON FUNCTION api.decide_application(
  uuid, admissions.decision_type, text, uuid
) TO authenticated;

CREATE OR REPLACE VIEW api.finance_fee_lines WITH (security_invoker = true) AS
SELECT
  id, scope_type, scope_id, level, currency, amount_minor, effective_from, version,
  created_by, approved_by, reason, created_at
FROM finance.fee_lines
ORDER BY effective_from DESC;

GRANT SELECT ON api.finance_fee_lines TO authenticated;

CREATE OR REPLACE FUNCTION api.create_fee_line(
  p_scope_type finance.fee_scope,
  p_scope_id uuid,
  p_level academic.level,
  p_currency char(3),
  p_amount_minor bigint,
  p_effective_from timestamptz DEFAULT now(),
  p_reason text DEFAULT NULL,
  p_approved_by uuid DEFAULT NULL
)
RETURNS uuid
LANGUAGE sql
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT finance.create_fee_line(
    p_scope_type, p_scope_id, p_level, p_currency, p_amount_minor,
    p_effective_from, p_reason, p_approved_by
  );
$$;

GRANT EXECUTE ON FUNCTION api.create_fee_line(
  finance.fee_scope, uuid, academic.level, character, bigint, timestamptz, text, uuid
) TO authenticated;

CREATE OR REPLACE VIEW api.finance_retainers WITH (security_invoker = true) AS
SELECT
  r.id, r.user_id, p.legal_name, p.display_name, r.role, r.monthly_minor,
  r.currency, r.valid_from, r.reviewed_at, r.created_by, r.created_at
FROM finance.retainers r
JOIN core.profiles p ON p.user_id = r.user_id
ORDER BY r.valid_from DESC;

GRANT SELECT ON api.finance_retainers TO authenticated;

CREATE OR REPLACE FUNCTION api.set_retainer(
  p_user_id uuid,
  p_role core.role_type,
  p_monthly_minor bigint,
  p_currency char(3) DEFAULT 'NGN',
  p_valid_from timestamptz DEFAULT now()
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_id uuid;
BEGIN
  IF auth.uid() IS NOT NULL AND NOT finance.is_finance_officer() THEN
    RAISE EXCEPTION 'Only the Finance Officer changes a retainer'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  INSERT INTO finance.retainers (user_id, role, monthly_minor, currency, valid_from, created_by)
  VALUES (p_user_id, p_role, p_monthly_minor, upper(p_currency), p_valid_from, auth.uid())
  RETURNING id INTO v_id;

  PERFORM core.audit('RETAINER_SET', 'finance.retainers', v_id, NULL,
    jsonb_build_object(
      'user_id', p_user_id, 'role', p_role, 'monthly_minor', p_monthly_minor,
      'currency', upper(p_currency)
    ));

  RETURN v_id;
END;
$$;

GRANT EXECUTE ON FUNCTION api.set_retainer(
  uuid, core.role_type, bigint, character, timestamptz
) TO authenticated;

CREATE OR REPLACE VIEW api.finance_rate_card WITH (security_invoker = true) AS
SELECT
  id, item, role, amount_minor, unit, valid_from, created_by, approved_by, created_at
FROM finance.rate_card
ORDER BY valid_from DESC;

GRANT SELECT ON api.finance_rate_card TO authenticated;

CREATE OR REPLACE FUNCTION api.set_rate_card(
  p_item text,
  p_role text,
  p_amount_minor bigint,
  p_unit text DEFAULT 'per_item',
  p_valid_from timestamptz DEFAULT now()
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_id uuid;
BEGIN
  IF auth.uid() IS NOT NULL AND NOT finance.is_finance_officer() THEN
    RAISE EXCEPTION 'Only the Finance Officer changes the rate card'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  INSERT INTO finance.rate_card (item, role, amount_minor, unit, valid_from, created_by)
  VALUES (p_item, p_role, p_amount_minor, p_unit, p_valid_from, auth.uid())
  RETURNING id INTO v_id;

  PERFORM core.audit('RATE_CARD_SET', 'finance.rate_card', v_id, NULL,
    jsonb_build_object(
      'item', p_item, 'role', p_role, 'amount_minor', p_amount_minor, 'unit', p_unit
    ));

  RETURN v_id;
END;
$$;

GRANT EXECUTE ON FUNCTION api.set_rate_card(
  text, text, bigint, text, timestamptz
) TO authenticated;
