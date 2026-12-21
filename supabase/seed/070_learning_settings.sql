-- D: every figure of Sub-Master D is a setting with an owner role (Pack S8, "nothing hardcoded").

insert into core.settings (key, value, value_type, owner_role, default_value, validation, description)
values
  -- Authoring (§9, D107)
  ('learning.course_max_hours', '50', 'integer', 'CurriculumQualityLead', '50', '{"min": 10, "max": 50}',
   'A course is at most 50 hours (§9).'),
  ('learning.hardware_profile', '{"cores": 4, "memory_gb": 8, "disk_gb": 30}', 'json', 'CurriculumQualityLead',
   '{"cores": 4, "memory_gb": 8, "disk_gb": 30}', '{}',
   'The minimum hardware profile the weak-computer test runs against (D107).'),
  ('learning.low_bandwidth_min_height', '240', 'integer', 'SystemAdmin', '240', '{"min": 144, "max": 720}',
   'The lowest rung of the data-saver video ladder, in pixels (CF9).'),

  -- Build commissioning (D104)
  ('learning.build_fee', '50000', 'money_ngn', 'FinanceOfficer', '50000', '{"min": 0, "max": 1000000}',
   'The one-time build fee for a new course, paid after its first successful run (D88, D104).'),
  ('learning.build_fee_max_months', '12', 'integer', 'FinanceOfficer', '12', '{"min": 1, "max": 36}',
   'The build fee is paid in any case within this many months of confirmation (D104).'),
  ('learning.scarcity_premium_max_pct', '50', 'percent', 'FinanceOfficer', '50', '{"min": 0, "max": 50}',
   'The most a scarcity premium may add to one course fee (§9).'),
  ('learning.publish_review_days', '5', 'days', 'CurriculumQualityLead', '5', '{"min": 1, "max": 20}',
   'Working days the Curriculum and Quality Lead has to review a submitted course (D104).'),
  ('learning.commission_alert_weeks', '[12, 8, 6]', 'json', 'ProgrammeLead', '[12, 8, 6]', '{}',
   'Weeks before the publish-by date at which the Programme Lead is alerted (D75, D104).'),

  -- The pool (CF8)
  ('learning.instructor_practice_years', '5', 'number', 'ProgrammeLead', '5', '{"min": 0, "max": 30}',
   'Years of relevant practice that stand in for an MSc or a PhD (CF8).'),
  ('learning.onboarding_hours', '4', 'number', 'ProgrammeLead', '4', '{"min": 1, "max": 20}',
   'The onboarding course a pool member completes before the first assignment (CF8).'),
  ('learning.pool_eval_floor', '3.5', 'number', 'ProgrammeLead', '3.5', '{"min": 0, "max": 5}',
   'An evaluation below this removes a person from the pool until cleared (CF8, D89).'),
  ('learning.recruitment_headroom_pct', '10', 'percent', 'ProgrammeLead', '10', '{"min": 0, "max": 50}',
   'The call opens only when demand exceeds the pool capacity by more than this (CF8).'),

  -- Staffing (D89, D96)
  ('learning.workload_hours_per_delivery', '4', 'number', 'ProgrammeLead', '4', '{"min": 1, "max": 12}',
   'The workload model: working hours a week one course delivery consumes (D89).'),
  ('learning.weekly_hour_cap', '12', 'number', 'ProgrammeLead', '12', '{"min": 1, "max": 40}',
   'At most 12 working hours a week across all deliveries (D89).'),
  ('learning.delivery_limit', '3', 'integer', 'ProgrammeLead', '3', '{"min": 1, "max": 6}',
   'Course deliveries an instructor holds at once (D89).'),
  ('learning.delivery_limit_experienced', '4', 'integer', 'ProgrammeLead', '4', '{"min": 1, "max": 6}',
   'The fourth delivery, for an instructor with two runs and a 4.0 average and no upheld complaint (D89).'),
  ('learning.delivery_limit_low_eval', '2', 'integer', 'ProgrammeLead', '2', '{"min": 1, "max": 6}',
   'The limit that applies below the evaluation floor until the Programme Lead clears it (D89).'),
  ('learning.delivery_limit_high_eval', '4.0', 'number', 'ProgrammeLead', '4.0', '{"min": 0, "max": 5}',
   'The average evaluation that unlocks the fourth delivery (D89).'),
  ('learning.delivery_limit_runs', '2', 'integer', 'ProgrammeLead', '2', '{"min": 1, "max": 10}',
   'The runs an instructor must have taught to unlock the fourth delivery (D89).'),
  ('learning.shared_foundation_codes', '["LIN-101", "PY-101", "STAT-101", "ML-101", "RR-101"]', 'json', 'CurriculumQualityLead',
   '["LIN-101", "PY-101", "STAT-101", "ML-101", "RR-101"]', '{}',
   'The shared foundation courses any qualified instructor may teach across Domains (D89).'),
  ('learning.mentor_two_sections_cap', '30', 'integer', 'ProgrammeLead', '30', '{"min": 1, "max": 60}',
   'One mentor may serve two sections when their combined enrolment is this or fewer (D89).'),
  ('learning.respond_days', '3', 'days', 'ProgrammeLead', '3', '{"min": 1, "max": 10}',
   'Working days a person has to accept or decline an assignment (D96).'),
  ('learning.confirm_before_start_days', '7', 'days', 'ProgrammeLead', '7', '{"min": 1, "max": 30}',
   'All assignments are confirmed this many days before the run starts (D96).'),
  ('learning.moderation_sample_pct', '10', 'percent', 'ExaminationOfficer', '10', '{"min": 5, "max": 50}',
   'The random share of projects re-marked, on top of the bands (D106).'),
  ('learning.moderator_window_load', '25', 'integer', 'ExaminationOfficer', '25', '{"min": 1, "max": 100}',
   'Re-marks one moderator may take in a window (D106).'),

  -- Delivery (D9, CF1, D60)
  ('learning.session_replacement_days', '7', 'days', 'ProgrammeLead', '7', '{"min": 1, "max": 14}',
   'A live session lost to failure is re-held or replaced within this many days (CF1).'),
  ('learning.session_record_retention_months', '12', 'integer', 'DataProtectionOfficer', '12', '{"min": 1, "max": 60}',
   'How long a session record is kept before the provider copy is deleted (D60).'),
  ('learning.feedback_meeting_week', '8', 'integer', 'ProgrammeLead', '8', '{"min": 2, "max": 12}',
   'The class feedback meeting is held before this week (CF12).'),

  -- Community (CF12)
  ('learning.report_ack_days', '2', 'days', 'Support', '2', '{"min": 1, "max": 10}',
   'Working days Support has to acknowledge a report (CF12).'),
  ('learning.interim_measure_days', '1', 'days', 'Support', '1', '{"min": 1, "max": 5}',
   'Working days to take an interim measure on a serious report (CF12).'),

  -- Content operations (CF13)
  ('learning.link_fix_days', '7', 'days', 'CurriculumQualityLead', '7', '{"min": 1, "max": 30}',
   'A broken link is fixed within this many days (CF13).'),
  ('learning.annual_review_months', '12', 'integer', 'CurriculumQualityLead', '12', '{"min": 6, "max": 36}',
   'Each course is reviewed once a year (CF13).'),
  ('learning.review_after_runs', '2', 'integer', 'CurriculumQualityLead', '2', '{"min": 1, "max": 6}',
   'Or after this many runs, if that is sooner (CF13).'),
  ('learning.takedown_ack_days', '2', 'days', 'CurriculumQualityLead', '2', '{"min": 1, "max": 10}',
   'A rights-holder complaint is acknowledged within this many working days (CF13).')
on conflict (key) do nothing;
