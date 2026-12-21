-- Group K: the confirmed retention periods (D60) and the alerts of K §8, both as data.
insert into ops.retention_rules (data_class, schema_name, table_name, date_column, person_column, period_months, action, basis, owner_role) values
  ('live_session_record', 'learning', 'live_sessions', 'starts_at', null, 12, 'delete',
   'Confirmed 16 November 2026: the live-session record is kept 12 months', 'DataProtectionOfficer'),
  ('exam_recording', 'assessment', 'evidence_files', 'added_at', null, 6, 'delete',
   'Confirmed: exam recordings are deleted after 6 months', 'DataProtectionOfficer'),
  ('exam_instance', 'assessment', 'exam_instances', 'started_at', 'student_id', 24, 'delete',
   'Confirmed: an exam instance is kept 24 months', 'DataProtectionOfficer'),
  ('proctoring_events', 'assessment', 'proctoring_events', 'at', null, 24, 'delete',
   'Proctoring events follow their instance', 'DataProtectionOfficer'),
  ('instance_access_log', 'assessment', 'instance_access_log', 'at', null, 24, 'delete',
   'Every read of an instance is kept with the instance', 'DataProtectionOfficer')
on conflict (schema_name, table_name, data_class) do nothing;

insert into ops.alert_rules (code, metric, threshold, severity, owner_role, channel) values
  ('db_cpu', 'database_cpu_percent', 'above 80 for 5 minutes', 'P2', 'SystemAdmin', 'email'),
  ('db_connections', 'database_connection_saturation', 'above 90 percent of the pooler', 'P1', 'SystemAdmin', 'email'),
  ('slow_queries', 'slow_query_count', 'more than 20 above 1 second in 5 minutes', 'P3', 'SystemAdmin', 'email'),
  ('edge_errors', 'edge_function_error_rate', 'above 1 percent in 5 minutes', 'P2', 'SystemAdmin', 'email'),
  ('queue_depth', 'queue_depth', 'above 500 jobs', 'P2', 'SystemAdmin', 'email'),
  ('queue_age', 'queue_age_minutes', 'oldest job above 15 minutes', 'P2', 'SystemAdmin', 'email'),
  ('failed_webhooks', 'failed_webhooks', 'any failed webhook', 'P2', 'SystemAdmin', 'email'),
  ('sms_failure', 'sms_failure_rate', 'above 5 percent in 15 minutes', 'P3', 'SystemAdmin', 'email'),
  ('email_failure', 'email_failure_rate', 'above 2 percent in 15 minutes', 'P3', 'SystemAdmin', 'email'),
  ('stream_errors', 'stream_error_rate', 'above 1 percent in 15 minutes', 'P3', 'SystemAdmin', 'email'),
  ('certificate_expiry', 'signing_certificate_days_left', 'below 60 days', 'P2', 'Registrar', 'email'),
  ('audit_chain_break', 'audit_chain_break', 'any break', 'P1', 'SuperAdmin', 'email'),
  ('backup_failure', 'backup_run_status', 'any failed nightly backup or bucket sync', 'P1', 'SystemAdmin', 'email'),
  ('gateway_mismatch', 'gateway_reconciliation_mismatch', 'any unmatched settlement', 'P2', 'FinanceOfficer', 'email')
on conflict (code) do nothing;
