-- Seed data for Addendum 1: notice settings, components, protected-period
-- rules, wording templates, scheduled jobs and feature flags. Synthetic data only.

SELECT set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-000000000001', false),
       set_config('request.jwt.claim.role', 'authenticated', false),
       set_config('request.jwt.claims',
         '{"sub":"00000000-0000-0000-0000-000000000001","staff":true,"mfa_verified":true,"aal":"aal2","amr":["webauthn"]}',
         false);

INSERT INTO platform.settings (key, value, scope_type, scope_id, effective_from, set_by, reason)
SELECT v.key, v.value, NULL, NULL, now(), '00000000-0000-0000-0000-000000000001',
       'Addendum 1 seed default'
FROM (VALUES
  ('notice.lead_time_hours.planned_maintenance', '72'::jsonb),
  ('notice.lead_time_hours.emergency', '0'::jsonb),
  ('notice.reminder_offsets', '[24,1]'::jsonb),
  ('notice.finished_display_minutes', '60'::jsonb),
  ('notice.disruption_update_minutes', '30'::jsonb),
  ('notice.poll_seconds', '60'::jsonb),
  ('notice.feed_max', '20'::jsonb),
  ('notice.max_visible', '1'::jsonb),
  ('notice.history_days', '90'::jsonb),
  ('notice.admin_list_max', '100'::jsonb),
  ('notice.retention_months', '24'::jsonb),
  ('notice.dismissal_days', '90'::jsonb),
  ('notice.approval_expiry_days', '7'::jsonb),
  ('notice.components.forbidden', '["virtual_library","virtual_labs"]'::jsonb),
  ('notice.labels', '{"planned_maintenance":"Planned maintenance","disruption":"Service disruption","service_change":"Update"}'::jsonb),
  ('notice.approvers', '["AcademicDirector","Registrar","FinanceOfficer","AdmissionOfficer"]'::jsonb),
  ('notice.page_map', '{"www":{"/":"public_site","/programmes":"public_site"},"apply":{"/apply":"applicant_portal"},"learn":{"/learn":"student_portal","/learn/fees":"payments","/learn/tests":"tests_and_exams","/learn/live":"live_sessions","/learn/results":"results","/learn/documents":"documents_verification"},"staff":{"/":"staff_portal","/notices":"staff_portal","/signin":"signin"},"verify":{"/verify":"documents_verification"},"signin":{"/signin":"signin"}}'::jsonb)
) AS v(key, value)
WHERE NOT EXISTS (
  SELECT 1 FROM platform.settings s
  WHERE s.key = v.key AND s.scope_type IS NULL AND s.scope_id IS NULL
);

INSERT INTO notice.components (code, name, description, owner_role, is_external)
VALUES
  ('public_site', 'Public site', 'The public website and programme pages', 'AlumniCommsOfficer', false),
  ('applicant_portal', 'Applicant portal', 'Applications, offers and applicant status', 'AdmissionOfficer', false),
  ('student_portal', 'Student portal', 'The Student Portal and alumni view', 'Registrar', false),
  ('live_sessions', 'Live sessions', 'Scheduled live sessions and recordings', 'ProgrammeLead', false),
  ('tests_and_exams', 'Tests and exams', 'Assessment slots and the exam client', 'ExaminationOfficer', false),
  ('course_content_video', 'Course content and video', 'Lessons, video and downloads', 'CurriculumQualityLead', false),
  ('payments', 'Payments', 'Fees, invoices, receipts and refunds', 'FinanceOfficer', false),
  ('documents_verification', 'Documents and verification', 'Certificates, transcripts and the verify page', 'Registrar', false),
  ('email_sms', 'Email and SMS', 'Notification delivery', 'AlumniCommsOfficer', false),
  ('payment_gateway', 'Paystack payment gateway', 'The external payment gateway', 'FinanceOfficer', true),
  ('video_stream', 'Cloudflare Stream', 'The external video streaming provider', 'CurriculumQualityLead', true),
  ('conferencing', 'Conferencing provider', 'The external live-session provider', 'ProgrammeLead', true),
  ('staff_portal', 'Staff portal', 'The staff portal and notice administration', 'SystemAdmin', false)
ON CONFLICT (code) DO NOTHING;

INSERT INTO notice.protected_period_rules
  (name, source, action, approver_role, approver_role_2, buffer_before, buffer_after)
VALUES
  ('Assessment slots and exam instances in progress', 'assessment_slots', 'block',
   'ExaminationOfficer', 'AcademicDirector', interval '0', interval '0'),
  ('Live sessions, from one hour before to the end', 'live_sessions', 'block',
   'AcademicDirector', NULL, interval '1 hour', interval '0'),
  ('Result window and provisional to final', 'results', 'require_approval',
   'Registrar', NULL, interval '0', interval '0'),
  ('Invoice due date in the student local day', 'invoice_due', 'require_approval',
   'FinanceOfficer', NULL, interval '0', interval '0'),
  ('Payout batch approval and reconciliation', 'payout_batch', 'require_approval',
   'FinanceOfficer', NULL, interval '0', interval '0'),
  ('Offer validity and waitlist hold', 'offers', 'require_approval',
   'AdmissionOfficer', NULL, interval '0', interval '0'),
  ('Consolidation decision date', 'consolidation', 'block',
   'Registrar', NULL, interval '0', interval '0'),
  ('Admission close', 'admission_close', 'require_approval',
   'AcademicDirector', NULL, interval '0', interval '0'),
  ('First day of a level run', 'run_start', 'require_approval',
   'AcademicDirector', NULL, interval '0', interval '0'),
  ('Run approval list steps', 'run_lists', 'require_approval',
   'AcademicDirector', NULL, interval '0', interval '0'),
  ('Release freeze: exam, payment deadline and 24 hours before a run', 'release_freeze', 'block',
   'AcademicDirector', NULL, interval '0', interval '0'),
  ('Two full-outage windows on the same component', 'overlapping_windows', 'block',
   'AcademicDirector', NULL, interval '0', interval '0')
ON CONFLICT (name) DO NOTHING;

INSERT INTO notice.templates (code, kind, label, strip_text, detail_text, status)
VALUES
  ('planned_maintenance', 'planned_maintenance', 'Planned maintenance',
   'Planned maintenance on {{when}}. {{impact}} Save your work first.',
   'We are working on the platform. {{detail}}', 'approved'),
  ('disruption', 'disruption', 'Service disruption',
   '{{component}} is not working. We are working on it. Next update by {{next_update}}.',
   'We are aware and working on it. Next update by {{next_update}}.', 'approved'),
  ('service_change', 'service_change', 'Update',
   'New: {{change}}.',
   '{{detail}}', 'approved'),
  ('resolved', 'disruption', 'Resolved',
   'Resolved: {{component}} is working again. Thank you for your patience.',
   'The service is working again. Thank you for your patience.', 'approved'),
  ('assessment_incident', 'disruption', 'Service disruption',
   'Your test was interrupted. Your saved answers are kept. Re-sit details follow.',
   'We are checking every affected attempt and will contact you with the re-sit or extension.',
   'approved')
ON CONFLICT (code) DO NOTHING;

INSERT INTO notice.scheduled_jobs (code, name, owner_role, cadence, at_time)
VALUES
  ('payment_reminders', 'Payment reminders', 'FinanceOfficer', 'daily', '07:00'),
  ('consolidation_reminders', 'Consolidation reminders', 'Registrar', 'daily', '08:00'),
  ('deadline_restrictions', 'Deadline access restrictions', 'FinanceOfficer', 'daily', '03:00'),
  ('reconciliation', 'Daily reconciliation', 'FinanceOfficer', 'daily', '02:00'),
  ('engagement', 'Engagement and at-risk job', 'AcademicDirector', 'weekly', '02:00'),
  ('audit_chain_check', 'Audit chain check', 'SystemAdmin', 'daily', '01:00'),
  ('backups', 'Backups and bucket sync', 'SystemAdmin', 'daily', '00:30')
ON CONFLICT (code) DO NOTHING;

INSERT INTO platform.releases (version, environment, status, notes, approved_by, approved_at, created_by)
VALUES ('2027.01', 'production', 'approved', 'Seed release record for maintenance windows',
        '00000000-0000-0000-0000-000000000001', now(), '00000000-0000-0000-0000-000000000001')
ON CONFLICT (version) DO NOTHING;

INSERT INTO platform.feature_flags (key, environment, enabled, owner, expires)
VALUES
  ('notice.enabled', 'local', true, '00000000-0000-0000-0000-000000000001', NULL),
  ('notice.enabled', 'staging', true, '00000000-0000-0000-0000-000000000001', NULL),
  ('notice.enabled', 'production', false, '00000000-0000-0000-0000-000000000001', '2027-07-02'),
  ('notice.notify.enabled', 'local', true, '00000000-0000-0000-0000-000000000001', NULL),
  ('notice.notify.enabled', 'staging', true, '00000000-0000-0000-0000-000000000001', NULL),
  ('notice.notify.enabled', 'production', false, '00000000-0000-0000-0000-000000000001', '2027-07-02')
ON CONFLICT (key, environment) DO NOTHING;

INSERT INTO comms.templates
  (code, class, locale, version, subject, body, merge_schema, status, approved_by, approved_at)
VALUES
  ('service_notice', 'service_notice', 'en', 1,
   '{{label}}: InnovaSci Open Academy',
   '{{strip_text}} {{detail_text}}',
   '{"required":["label","strip_text"]}', 'approved',
   '00000000-0000-0000-0000-000000000001', now())
ON CONFLICT (code, locale, version) DO NOTHING;
