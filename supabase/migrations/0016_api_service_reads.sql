-- Service-role read models for Edge Functions.
-- The browser surface stays api; every object here is granted to service_role only.

CREATE OR REPLACE VIEW api.staff_account_by_user
WITH (security_invoker = true)
AS
SELECT user_id, status, mfa_enrolled_at, webauthn_enrolled_at
FROM core.staff_accounts;

REVOKE ALL ON api.staff_account_by_user FROM PUBLIC, anon, authenticated;
GRANT SELECT ON api.staff_account_by_user TO service_role;

CREATE OR REPLACE VIEW api.role_assignments_by_user
WITH (security_invoker = true)
AS
SELECT user_id, role_type, status, scope_start_date, scope_end_date
FROM core.role_assignments;

REVOKE ALL ON api.role_assignments_by_user FROM PUBLIC, anon, authenticated;
GRANT SELECT ON api.role_assignments_by_user TO service_role;
