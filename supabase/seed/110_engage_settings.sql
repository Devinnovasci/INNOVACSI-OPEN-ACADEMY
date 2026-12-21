-- H: every figure of Sub-Master H is a setting with an owner role (Pack S8, "nothing hardcoded").

insert into core.settings (key, value, value_type, owner_role, default_value, validation, description)
values
  ('engage.sms_quiet_from', '"20:00"', 'string', 'AlumniCommsOfficer', '"20:00"', null,
   'SMS is not sent after this local time (D65).'),
  ('engage.sms_quiet_to', '"07:00"', 'string', 'AlumniCommsOfficer', '"07:00"', null,
   'SMS waits for this local time when quiet hours are on (D65).'),
  ('engage.unsubscribe_base_url', '"https://www.innovasci.academy/unsubscribe"', 'string',
   'AlumniCommsOfficer', '"https://www.innovasci.academy/unsubscribe"', null,
   'Every marketing message carries this unsubscribe link (D42).'),
  ('engage.referral_window_days', '60', 'days', 'AlumniCommsOfficer', '60', '{"min": 7, "max": 365}',
   'The attribution window from the first click to the application (D77).'),
  ('engage.referral_limit_per_intake', '5', 'integer', 'AlumniCommsOfficer', '5', '{"min": 1, "max": 20}',
   'How many referral credits one referrer earns in an intake (D77).'),
  ('engage.mentorship_weeks', '12', 'integer', 'CareerServicesOfficer', '12', '{"min": 4, "max": 52}',
   'A mentorship runs for this many weeks (CF18).'),
  ('engage.mentor_capacity', '3', 'integer', 'CareerServicesOfficer', '3', '{"min": 1, "max": 3}',
   'A mentor takes at most this many students at once (CF18).'),
  ('engage.opportunity_review_days', '3', 'days', 'CareerServicesOfficer', '3', '{"min": 1, "max": 14}',
   'A posting is reviewed within this many working days (CF11).'),
  ('engage.outcomes_first_months', '6', 'integer', 'CareerServicesOfficer', '6', '{"min": 3, "max": 24}',
   'The first graduate outcomes survey goes this many months after the certificate (CF11).'),
  ('engage.outcomes_second_months', '12', 'integer', 'CareerServicesOfficer', '12', '{"min": 6, "max": 36}',
   'The second graduate outcomes survey goes this many months after the certificate (CF11).'),
  ('engage.kpi_completion_pct', '70', 'percent', 'AcademicDirector', '70', '{"min": 0, "max": 100}',
   'The launch KPI for completion of enrolled students (CF14).'),
  ('engage.kpi_evaluation_avg', '4.0', 'number', 'AcademicDirector', '4.0', '{"min": 0, "max": 5}',
   'The launch KPI for the average evaluation score out of 5 (CF14).'),
  ('engage.risk_review_months', '3', 'integer', 'AcademicDirector', '3', '{"min": 1, "max": 12}',
   'The risk register is reviewed this often (CF14).'),
  ('engage.campaign_window_days', '7', 'days', 'AlumniCommsOfficer', '7', '{"min": 1, "max": 60}',
   'A newsletter may be scheduled at most this far ahead without re-approval (D42).')
on conflict (key) do nothing;
