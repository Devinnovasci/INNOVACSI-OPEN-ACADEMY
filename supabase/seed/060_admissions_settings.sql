-- C: every figure of Sub-Master C is a setting with an owner role (Pack S8, "nothing hardcoded").

insert into core.settings (key, value, value_type, owner_role, default_value, validation, description)
values
  -- The window and the queue (§8, D48)
  ('admissions.applications_open', 'true', 'boolean', 'AcademicDirector', 'true', '{}',
   'Whether applications are accepted at all. The Academic Director closes it if a Launch Gate fails (§22).'),
  ('admissions.application_open_weeks', '18', 'integer', 'AcademicDirector', '18', '{"min": 4, "max": 52}',
   'Weeks before a run starts that applications open (D48).'),
  ('admissions.offer_window_days', '14', 'integer', 'AdmissionOfficer', '14', '{"min": 1, "max": 60}',
   'Days an offer stays open before it lapses (data).'),
  ('admissions.decision_lead_days', '28', 'integer', 'AdmissionOfficer', '28', '{"min": 1, "max": 120}',
   'An application submitted this many days before the start is decided by the consolidation date (§8).'),
  ('admissions.minimum_age', '18', 'integer', 'AcademicDirector', '18', '{"min": 16, "max": 30}',
   'Minimum age at application; guardian consent is not supported (D61).'),

  -- Verification (CF22, Launch Gate L8a)
  ('admissions.provider_verification_enabled', 'false', 'boolean', 'SystemAdmin', 'false', '{}',
   'Whether the identity and document provider runs a first pass. Off until Launch Gate L8a passes (CF22).'),

  -- The funnel (CF10)
  ('admissions.reminder_days', '[3, 10]', 'json', 'AdmissionOfficer', '[3, 10]', '{}',
   'Days after a saved draft that the applicant is reminded (CF10).'),

  -- The readiness check (CF9)
  ('admissions.readiness_min_mbps', '2', 'number', 'SystemAdmin', '2', '{"min": 0.5, "max": 50}',
   'Connection speed streaming needs before the check advises a hosted alternative (CF9).'),

  -- Sponsors and groups (CF10, CF26)
  ('admissions.group_discount_tiers', '[{"min": 5, "pct": 5}, {"min": 10, "pct": 10}]', 'json', 'FinanceOfficer',
   '[{"min": 5, "pct": 5}, {"min": 10, "pct": 10}]', '{}',
   'Seats to discount: 5 to 9 seats take 5% off and 10 or more take 10% (CF10).'),

  -- Leave, return and readmission (CF2)
  ('admissions.leave_max_runs', '2', 'integer', 'Registrar', '2', '{"min": 1, "max": 4}',
   'Consecutive runs of leave allowed per programme, about 6 months (CF2).'),
  ('admissions.leave_void_week', '8', 'integer', 'Registrar', '8', '{"min": 1, "max": 13}',
   'Leave before this week voids the attempt without counting it as an attempt or a failure (CF2).'),
  ('admissions.leave_decide_days', '5', 'integer', 'Registrar', '5', '{"min": 1, "max": 20}',
   'Working days the Registrar has to decide leave, with the Programme Lead (CF2).'),
  ('admissions.price_lock_months', '12', 'integer', 'FinanceOfficer', '12', '{"min": 1, "max": 36}',
   'How long the fee price lock holds while a student is on leave (CF2, D82).'),
  ('admissions.readmission_credit_months', '24', 'integer', 'Registrar', '24', '{"min": 6, "max": 60}',
   'Only levels passed within this window are credited as advanced standing on readmission (CF2, D46).'),

  -- Proof of enrolment (CF16)
  ('admissions.proof_max_per_month', '3', 'integer', 'Registrar', '3', '{"min": 1, "max": 10}',
   'Proof of enrolment requests allowed per student per month (CF16).'),
  ('admissions.proof_issue_days', '2', 'integer', 'Registrar', '2', '{"min": 1, "max": 10}',
   'Working days the Registrar has to issue proof of enrolment (CF16).')
on conflict (key) do nothing;

insert into ops.jobs (name, owner_group, schedule, description)
values
  ('admissions_reminders', 'C', 'daily 07:00 UTC',
   'Remind an applicant whose draft is 3 and 10 days old, once per mark (CF10).')
on conflict (name) do nothing;
