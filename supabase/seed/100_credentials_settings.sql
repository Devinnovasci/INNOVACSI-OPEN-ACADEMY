-- G: every figure of Sub-Master G is a setting with an owner role (Pack S8, "nothing hardcoded").

insert into core.settings (key, value, value_type, owner_role, default_value, validation, description)
values
  ('credentials.verification_base_url', '"https://verify.innovasci.academy"', 'string', 'Registrar',
   '"https://verify.innovasci.academy"', null,
   'The public verification page every document QR points at (D99).'),
  ('credentials.request_limit_month', '3', 'integer', 'Registrar', '3', '{"min": 1, "max": 20}',
   'How many proofs of enrolment and certified copies a student may request a month (CF16).'),
  ('credentials.proof_sla_days', '2', 'days', 'Registrar', '2', '{"min": 1, "max": 10}',
   'A proof of enrolment is issued within this many working days (CF16).'),
  ('credentials.clearance_escalate_days', '30', 'days', 'Registrar', '30', '{"min": 1, "max": 120}',
   'A clearance block unresolved for this long is escalated to the Registrar (CF17).'),
  ('credentials.signing_renewal_days', '60', 'days', 'Registrar', '60', '{"min": 1, "max": 180}',
   'A renewal alert comes this many days before a signing certificate expires (D99).'),
  ('credentials.consent_removal_days', '30', 'days', 'Registrar', '30', '{"min": 1, "max": 90}',
   'A withdrawn portfolio item leaves public and employer views within this many days (CF6).'),
  ('credentials.portfolio_retention_years', '7', 'integer', 'Registrar', '7', '{"min": 1, "max": 20}',
   'Student work is kept for the retention period after it is registered (D60, CF6).'),
  ('credentials.id_card_qr_minutes', '15', 'integer', 'Registrar', '15', '{"min": 1, "max": 120}',
   'The student ID card carries a QR token valid for this many minutes (D99).'),
  ('credentials.specimen_allowed', 'false', 'boolean', 'SuperAdmin', 'false', '{}',
   'SPECIMEN is allowed only where the Academy runs test documents, never in production (D99).'),
  ('credentials.document_format', '"A4"', 'string', 'Registrar', '"A4"', null,
   'Every document is A4 PDF with embedded fonts; Lora on certificates (D99).'),
  ('credentials.body_font', '"Inter"', 'string', 'SuperAdmin', '"Inter"', null,
   'The body font, read from brand data rather than code (D86).'),
  ('credentials.certificate_font', '"Lora"', 'string', 'SuperAdmin', '"Lora"', null,
   'The font for names and titles on a certificate (D86, D99).')
on conflict (key) do nothing;
