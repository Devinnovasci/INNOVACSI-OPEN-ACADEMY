-- Seed data for SM-H: notification templates, KPI targets, data keys and
-- wellbeing resources. Synthetic data only.

SELECT set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-000000000001', false),
       set_config('request.jwt.claim.role', 'authenticated', false),
       set_config('request.jwt.claims',
         '{"sub":"00000000-0000-0000-0000-000000000001","staff":true,"mfa_verified":true,"aal":"aal2","amr":["webauthn"]}',
         false);

INSERT INTO platform.settings (key, value, scope_type, scope_id, effective_from, set_by, reason)
SELECT v.key, v.value, NULL, NULL, now(), '00000000-0000-0000-0000-000000000001',
       'SM-H seed default'
FROM (VALUES
  ('comms.retry.max', '5'::jsonb),
  ('comms.sms.daily_cap', '500'::jsonb),
  ('comms.sms.supported_countries', '["NG","GH","KE","ZA"]'::jsonb),
  ('comms.marketing.unsubscribe_base_url', '"https://innovasciopenacademy.com.ng/unsubscribe"'::jsonb),
  ('comms.email.from', '"InnovaSci Open Academy <hello@innovasciopenacademy.com.ng>"'::jsonb),
  ('comms.critical.sms_fallback', 'true'::jsonb),
  ('alumni.referral.attribution_days', '60'::jsonb),
  ('alumni.referral.credit_minor', '5000'::jsonb),
  ('alumni.referral.currency', '"NGN"'::jsonb),
  ('alumni.referral.cap', '5'::jsonb),
  ('alumni.referral.expiry_months', '12'::jsonb),
  ('alumni.referral.refund_window_days', '14'::jsonb),
  ('alumni.referral.review_sla_days', '2'::jsonb),
  ('support.sla.conduct_days', '2'::jsonb),
  ('support.sla.wellbeing_days', '2'::jsonb),
  ('reporting.min_cell', '5'::jsonb),
  ('reporting.refresh_hour', '2'::jsonb),
  ('careers.terms.version', '"2026-11-27"'::jsonb),
  ('governance.policy.reminder_days', '30'::jsonb),
  ('content.data_render', 'true'::jsonb)
) AS v(key, value)
WHERE NOT EXISTS (
  SELECT 1 FROM platform.settings s
  WHERE s.key = v.key AND s.scope_type IS NULL AND s.scope_id IS NULL
);

INSERT INTO platform.consent_purposes (code, label, wording_version, requires_explicit, retention_days)
VALUES
  ('alumni_directory', 'Including me in the alumni directory', '2026-11-27', true, NULL),
  ('marketing', 'Sending me news, events and marketing messages', '2026-11-27', false, 730)
ON CONFLICT (code) DO NOTHING;

INSERT INTO comms.templates
  (code, class, locale, version, subject, body, merge_schema, status, approved_by, approved_at)
VALUES
  ('credentials.document.issued','transactional','en',1,
   'Your InnovaSci {{type}} is ready',
   'Hello {{holder_name}}, your {{type}} is ready. Reference {{reference}}. Verify it at {{verify_url}}.',
   '{"required":["type","reference"]}','approved','00000000-0000-0000-0000-000000000001',now()),
  ('credentials.document.revoked','legal','en',1,
   'A document has been revoked',
   'Document {{reference}} has been revoked. Reason: {{reason}}.',
   '{"required":["reference","reason"]}','approved','00000000-0000-0000-0000-000000000001',now()),
  ('credentials.document.queued','transactional','en',1,
   'Your document is being prepared',
   'We are preparing document {{reference}}.',
   '{"required":["reference"]}','approved','00000000-0000-0000-0000-000000000001',now()),
  ('credentials.portfolio.export','transactional','en',1,
   'Your portfolio export is ready',
   'Export {{export_id}} is ready in your student account.',
   '{"required":["export_id"]}','approved','00000000-0000-0000-0000-000000000001',now()),
  ('credentials.id_card.issued','transactional','en',1,
   'Your digital student ID is ready',
   'Your digital student ID is ready. Open it from your student account.',
   '{"required":[]}','approved','00000000-0000-0000-0000-000000000001',now()),
  ('admissions.offer.sent','transactional','en',1,
   'Your offer from InnovaSci Open Academy',
   'Hello {{holder_name}}, your offer {{reference}} is ready. It expires on {{expires_on}}.',
   '{"required":["reference"]}','approved','00000000-0000-0000-0000-000000000001',now()),
  ('admissions.application.received','transactional','en',1,
   'We received your application',
   'Your application {{reference}} has been received.',
   '{"required":["reference"]}','approved','00000000-0000-0000-0000-000000000001',now()),
  ('assessment.result.published','run_status','en',1,
   'Your result has been published',
   'Result {{reference}} is published in your student account.',
   '{"required":["reference"]}','approved','00000000-0000-0000-0000-000000000001',now()),
  ('assessment.conduct.opened','legal','en',1,
   'A conduct case has been opened',
   'A conduct case {{reference}} has been opened. You will receive the process documents.',
   '{"required":["reference"]}','approved','00000000-0000-0000-0000-000000000001',now()),
  ('finance.payment.received','transactional','en',1,
   'Payment received',
   'We received payment {{reference}}.',
   '{"required":["reference"]}','approved','00000000-0000-0000-0000-000000000001',now()),
  ('platform.incident.critical','critical','en',1,
   'InnovaSci service alert',
   'A critical service incident {{incident}} is affecting the platform. We are working on it.',
   '{"required":["incident"]}','approved','00000000-0000-0000-0000-000000000001',now()),
  ('alumni.referral.credit_issued','transactional','en',1,
   'Your referral credit has been issued',
   'Credit {{credit_id}} for {{amount_minor}} {{currency}} has been issued. It expires on {{expires_on}}.',
   '{"required":["credit_id","amount_minor","currency","expires_on"]}','approved','00000000-0000-0000-0000-000000000001',now()),
  ('alumni.referral.blocked','legal','en',1,
   'A referral needs review',
   'Referral review {{review_id}} is open. A member of the alumni team will contact you.',
   '{"required":["review_id"]}','approved','00000000-0000-0000-0000-000000000001',now()),
  ('alumni.referral.credit_voided','legal','en',1,
   'A referral credit has been voided',
   'Credit {{credit_id}} has been voided. Reason: {{reason}}.',
   '{"required":["credit_id","reason"]}','approved','00000000-0000-0000-0000-000000000001',now()),
  ('support.ticket.opened','transactional','en',1,
   'We received your support request',
   'Ticket {{ticket_id}} has been opened. Category: {{category}}.',
   '{"required":["ticket_id"]}','approved','00000000-0000-0000-0000-000000000001',now()),
  ('support.ticket.acknowledged','transactional','en',1,
   'Your support request has been acknowledged',
   'Ticket {{ticket_id}} has been acknowledged by the support team.',
   '{"required":["ticket_id"]}','approved','00000000-0000-0000-0000-000000000001',now()),
  ('careers.opportunity.approved','transactional','en',1,
   'A career opportunity has been approved',
   'Opportunity {{opportunity_id}} is now visible to students.',
   '{"required":["opportunity_id"]}','approved','00000000-0000-0000-0000-000000000001',now()),
  ('comms.marketing.newsletter','marketing','en',1,
   'InnovaSci news for {{name}}',
   'Hello {{name}}, here is the latest from InnovaSci Open Academy.',
   '{"required":["name"]}','approved','00000000-0000-0000-0000-000000000001',now()),
  ('alumni.reunion.invite','marketing','en',1,
   'You are invited, {{name}}',
   'Join the InnovaSci alumni reunion, {{name}}.',
   '{"required":["name"]}','approved','00000000-0000-0000-0000-000000000001',now()),
  ('governance.policy.review_due','legal','en',1,
   'Policy review due: {{policy}}',
   'The policy {{policy}} is due for review on {{next_review_on}}.',
   '{"required":["policy"]}','approved','00000000-0000-0000-0000-000000000001',now()),
  ('content.page.published','transactional','en',1,
   'A public page was published',
   'Page {{slug}} is now published.',
   '{"required":["slug"]}','approved','00000000-0000-0000-0000-000000000001',now()),
  ('comms.campaign.generic','marketing','en',1,
   'News from InnovaSci Open Academy',
   'Hello {{name}}, news from InnovaSci Open Academy.',
   '{"required":["name"]}','approved','00000000-0000-0000-0000-000000000001',now())
ON CONFLICT (code, locale, version) DO NOTHING;

INSERT INTO governance.kpis (code, name, target, unit, updated_by) VALUES
  ('completion_rate','Programme completion rate',70,'percent','00000000-0000-0000-0000-000000000001'),
  ('repeat_rate','Level repeat rate',10,'percent','00000000-0000-0000-0000-000000000001'),
  ('time_to_completion_days','Average time to completion',540,'days','00000000-0000-0000-0000-000000000001'),
  ('engagement_rate','Weekly engagement rate',75,'percent','00000000-0000-0000-0000-000000000001'),
  ('application_conversion','Application to enrolment conversion',25,'percent','00000000-0000-0000-0000-000000000001'),
  ('evaluation_average','Average evaluation score',4.0,'score','00000000-0000-0000-0000-000000000001'),
  ('ticket_ack_hours','Support acknowledgement time',48,'hours','00000000-0000-0000-0000-000000000001'),
  ('graduate_outcome_rate','Graduate positive outcome rate',60,'percent','00000000-0000-0000-0000-000000000001')
ON CONFLICT (code) DO NOTHING;

INSERT INTO content.data_keys (key, description, source_table) VALUES
  ('fees','Published fee schedule from SM-F','platform.settings'),
  ('dates','Intake and run dates from SM-B','academic.intakes'),
  ('catalogue','Programme catalogue from SM-B','org.programme_families'),
  ('verification','Document verification entry point from SM-G','credentials.documents'),
  ('timetable','Published timetable from SM-D','delivery.live_sessions'),
  ('entry_requirements','Entry requirements from SM-C','admissions.application_requirements')
ON CONFLICT (key) DO NOTHING;

INSERT INTO comms.segments (code, definition, created_by) VALUES
  ('applicants','{"kind":"applicants"}','00000000-0000-0000-0000-000000000001'),
  ('current_students','{"kind":"students"}','00000000-0000-0000-0000-000000000001'),
  ('alumni','{"kind":"alumni"}','00000000-0000-0000-0000-000000000001'),
  ('subscribers','{"kind":"subscribers"}','00000000-0000-0000-0000-000000000001')
ON CONFLICT (code) DO NOTHING;

INSERT INTO support.wellbeing_resources (name, description, url, country, kind, reviewed_at, review_due, active)
SELECT v.name, v.description, v.url, v.country, v.kind, v.reviewed_at, v.review_due, v.active
FROM (VALUES
  ('Student counselling service','Free confidential counselling for enrolled students','https://innovasciopenacademy.com.ng/wellbeing/counselling','NG'::char(2),'service',DATE '2026-09-01',DATE '2027-09-01',true),
  ('Emergency contacts','Local emergency numbers and academy security','https://innovasciopenacademy.com.ng/wellbeing/emergency','NG'::char(2),'emergency',DATE '2026-09-01',DATE '2027-09-01',true),
  ('Mental health guide','Self-help guide and referral pathways','https://innovasciopenacademy.com.ng/wellbeing/guide',NULL::char(2),'guide',DATE '2026-09-01',DATE '2027-09-01',true),
  ('Disability support','Adjustments and accessibility support','https://innovasciopenacademy.com.ng/wellbeing/accessibility',NULL::char(2),'service',DATE '2026-09-01',DATE '2027-09-01',true)
) AS v(name, description, url, country, kind, reviewed_at, review_due, active)
WHERE NOT EXISTS (
  SELECT 1 FROM support.wellbeing_resources w WHERE w.name = v.name
);

INSERT INTO governance.policy_cycle (policy, last_reviewed_on, next_review_on, owner) VALUES
  ('Safeguarding policy','2025-10-01',CURRENT_DATE + 10,'00000000-0000-0000-0000-000000000001'),
  ('Assessment and moderation policy','2025-11-01',CURRENT_DATE + 200,'00000000-0000-0000-0000-000000000001'),
  ('Data protection policy','2025-09-01',CURRENT_DATE + 300,'00000000-0000-0000-0000-000000000001'),
  ('Refund and transfer policy','2025-12-01',CURRENT_DATE + 400,'00000000-0000-0000-0000-000000000001')
ON CONFLICT (policy) DO NOTHING;

SELECT set_config('request.jwt.claims', '', false);
