-- B: every figure of Sub-Master B is a setting with an owner role (Pack S8, "nothing hardcoded").

insert into core.settings (key, value, value_type, owner_role, default_value, validation, description)
values
  -- The 13-week plan and the content-hours validator (§7, D38 to D40)
  ('catalogue.weekly_cap_hours', '10', 'number', 'CurriculumQualityLead', '10',
   '{"min": 1, "max": 40}', 'Most hours a single week of a level may carry (§7).'),
  ('catalogue.level_hours', '120', 'number', 'CurriculumQualityLead', '120',
   '{"min": 60, "max": 200}', 'Total hours a level may declare, all buckets included (§7).'),
  ('catalogue.course_bucket_hours', '66', 'number', 'CurriculumQualityLead', '66',
   '{"min": 10, "max": 120}', 'Cap on course hours in a level (§7).'),
  ('catalogue.project_bucket_hours', '25', 'number', 'CurriculumQualityLead', '25',
   '{"min": 0, "max": 60}', 'Cap on project hours in a level (§7).'),
  ('catalogue.assessment_bucket_hours', '22', 'number', 'CurriculumQualityLead', '22',
   '{"min": 0, "max": 60}', 'Cap on tests, exam and revision hours in a level (§7).'),
  ('catalogue.reserve_bucket_hours', '7', 'number', 'CurriculumQualityLead', '7',
   '{"min": 0, "max": 20}', 'Reserve hours kept for orientation, evaluation and catch-up (§7).'),
  ('catalogue.course_max_hours', '50', 'number', 'CurriculumQualityLead', '50',
   '{"min": 5, "max": 120}', 'Most hours a single course may declare (§7).'),
  ('catalogue.min_courses_per_level', '2', 'integer', 'CurriculumQualityLead', '2',
   '{"min": 1, "max": 10}', 'Fewest courses a level may hold (§7, §5A).'),
  ('catalogue.plan_weeks', '13', 'integer', 'CurriculumQualityLead', '13',
   '{"min": 13, "max": 13}', 'Weeks in a level run: 12 teaching and assessment weeks plus 1 results week (§5).'),
  ('catalogue.teaching_weeks', '12', 'integer', 'CurriculumQualityLead', '12',
   '{"min": 12, "max": 12}', 'Teaching and assessment weeks before the results week (§5).'),
  ('catalogue.extension_days', '3', 'days', 'AcademicDirector', '3',
   '{"min": 0, "max": 14}', 'One extension per level on the proposal or the checkpoint (§7).'),

  -- Capacity, seats and modes (§6.5, D8, D47, D74, D81)
  ('catalogue.run_cap', '30', 'integer', 'Registrar', '30',
   '{"min": 1, "max": 200}', 'Hard cap of students per programme per level run (D8).'),
  ('catalogue.new_beginner_minimum', '10', 'integer', 'Registrar', '10',
   '{"min": 1, "max": 100}', 'Committed students a new Beginner run needs 21 days before it starts (D94).'),
  ('catalogue.repeat_rate', '0.15', 'number', 'Registrar', '0.15',
   '{"min": 0, "max": 1}', 'Share of a cohort expected to repeat a level, used for the repeater projection (D81).'),
  ('catalogue.max_sections', '1', 'integer', 'Registrar', '1',
   '{"min": 1, "max": 10}', 'Sections a run may have before the Programme Lead and Finance approve another (D74).'),
  ('catalogue.light_mode_threshold', '8', 'integer', 'Registrar', '8',
   '{"min": 1, "max": 30}', 'Below this many students a run may use light or reduced mode (D74).'),
  ('catalogue.max_attempts', '2', 'integer', 'AcademicDirector', '2',
   '{"min": 1, "max": 3}', 'Attempts allowed per level before the programme ends (D31).'),
  ('catalogue.continuity_months_ahead', '18', 'integer', 'Registrar', '18',
   '{"min": 6, "max": 36}', 'How far ahead level runs are scheduled for admitted students (D76).'),

  -- Dates derived from the intake start Monday (§5, D21)
  ('catalogue.applications_open_weeks', '18', 'integer', 'Registrar', '18',
   '{"min": 1, "max": 52}', 'Weeks before a start that applications open (D21).'),
  ('catalogue.admission_close_days', '7', 'days', 'Registrar', '7',
   '{"min": 1, "max": 30}', 'Days before a run start that admission and payment close (D74).'),
  ('catalogue.consolidation_lead_days', '21', 'days', 'Registrar', '21',
   '{"min": 7, "max": 60}', 'Days before a start that the consolidation decision is taken (D94).'),
  ('catalogue.content_publish_weeks', '6', 'integer', 'CurriculumQualityLead', '6',
   '{"min": 4, "max": 26}', 'Weeks before a level start that its content must be published (D75).'),
  ('catalogue.move_response_days', '5', 'days', 'Registrar', '5',
   '{"min": 1, "max": 30}', 'Working days a student has to answer a consolidation offer (D94).'),
  ('catalogue.move_reminder_days', '2', 'days', 'Registrar', '2',
   '{"min": 1, "max": 10}', 'Days between reminders while a move offer is unanswered (D94).'),

  -- Engagement and at-risk alerts (§8, CF3, D41)
  ('catalogue.engagement_recording_pct', '80', 'percent', 'ProgrammeLead', '80',
   '{"min": 50, "max": 100}', 'Share of a week''s recordings that counts as engagement (§8).'),
  ('catalogue.engagement_alert_days', '7', 'days', 'ProgrammeLead', '7',
   '{"min": 1, "max": 30}', 'Days without live attendance or recording before an at-risk alert (§8).'),
  ('catalogue.engagement_contact_days', '3', 'days', 'ProgrammeLead', '3',
   '{"min": 1, "max": 14}', 'Days a mentor has to contact a student after two unengaged weeks (§8).'),

  -- Locale (Pack S17)
  ('academy.time_zone', '"Africa/Lagos"', 'string', 'SystemAdmin', '"Africa/Lagos"',
   null, 'IANA zone used for labels on the public calendar; times are stored in UTC (Pack S17).')
on conflict (key) do nothing;

-- Jobs of group B (Pack S7). Group K owns the runner and the schedule.
insert into ops.jobs (name, owner_group, schedule, description)
values
  ('catalogue_engagement', 'B', 'daily 05:00 UTC',
   'Evaluate the closing week of every active run and raise at-risk alerts (D41).'),
  ('catalogue_continuity', 'B', 'weekly Monday 04:00 UTC',
   'Schedule continuity runs 18 months ahead for admitted students (D76).'),
  ('catalogue_consolidation', 'B', 'per intake, 21 days before the start',
   'Run the consolidation round for new Beginner runs (D94).'),
  ('catalogue_run_checks', 'B', 'per intake, 21 to 14 days before the start',
   'Remind the Programme Lead, the Curriculum and Quality Lead and Finance of their run-list checks (D95).')
on conflict (name) do nothing;
