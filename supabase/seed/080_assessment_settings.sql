-- E: every figure of Sub-Master E is a setting with an owner role (Pack S8, "nothing hardcoded").

insert into core.settings (key, value, value_type, owner_role, default_value, validation, description)
values
  -- Assessment design (§3, D1, D2, D4)
  ('assessment.weight_tests', '20', 'percent', 'AcademicDirector', '20', '{"min": 0, "max": 100}',
   'The weight of the two monthly tests in a level total (D1).'),
  ('assessment.weight_project', '40', 'percent', 'AcademicDirector', '40', '{"min": 0, "max": 100}',
   'The weight of the level project in a level total (D1).'),
  ('assessment.weight_exam', '40', 'percent', 'AcademicDirector', '40', '{"min": 0, "max": 100}',
   'The weight of the final CBT exam in a level total (D1).'),
  ('assessment.pass_mark', '50', 'number', 'AcademicDirector', '50', '{"min": 0, "max": 100}',
   'A level is passed at this overall mark (D2).'),
  ('assessment.project_pass_mark', '50', 'number', 'AcademicDirector', '50', '{"min": 0, "max": 100}',
   'The project must reach this score for the level to pass (D2).'),
  ('assessment.band_distinction', '70', 'number', 'AcademicDirector', '70', '{"min": 0, "max": 100}',
   'The lower bound of the Distinction band (D4).'),
  ('assessment.band_merit', '60', 'number', 'AcademicDirector', '60', '{"min": 0, "max": 100}',
   'The lower bound of the Merit band (D4).'),
  ('assessment.band_pass', '50', 'number', 'AcademicDirector', '50', '{"min": 0, "max": 100}',
   'The lower bound of the Pass band (D4).'),

  -- The bank (D56, D105)
  ('assessment.bank_depth_multiple', '3', 'number', 'ExaminationOfficer', '3', '{"min": 1, "max": 10}',
   'The bank holds at least this many times the items the largest assessment draws, which leaves 2 make-up sets (D105).'),
  ('assessment.item_rest_pct', '40', 'percent', 'ExaminationOfficer', '40', '{"min": 1, "max": 100}',
   'An item drawn in more than this share of the sittings in a window is rested (D105).'),

  -- The project (D102, D62)
  ('assessment.project_file_max_mb', '500', 'integer', 'ExaminationOfficer', '500', '{"min": 1, "max": 5000}',
   'The largest single file in a project bundle; a larger file takes the link route (D102).'),
  ('assessment.project_deadline_day', '76', 'integer', 'ExaminationOfficer', '76', '{"min": 60, "max": 90}',
   'The day of the run on which the project submission locks, in week 11 (D5, D102).'),
  ('assessment.similarity_review_pct', '30', 'percent', 'ExaminationOfficer', '30', '{"min": 1, "max": 100}',
   'A similarity score at or above this opens an Instructor review, never a sanction (D62).'),

  -- Marking and moderation (D70, D106)
  ('assessment.marking_days', '7', 'days', 'ExaminationOfficer', '7', '{"min": 1, "max": 21}',
   'The Instructor marks within this many days of submission, in week 12 (D106).'),
  ('assessment.marker_section_load', '30', 'integer', 'ExaminationOfficer', '30', '{"min": 1, "max": 60}',
   'One marker marks at most this many projects in one section per run (D89, D106).'),
  ('assessment.moderation_sample_pct', '10', 'percent', 'ExaminationOfficer', '10', '{"min": 0, "max": 100}',
   'The random share of the non-flagged projects that is also re-marked (D106).'),
  ('assessment.borderline_low', '45', 'number', 'ExaminationOfficer', '45', '{"min": 0, "max": 100}',
   'The lower bound of the borderline band that is always re-marked (D106).'),
  ('assessment.borderline_high', '55', 'number', 'ExaminationOfficer', '55', '{"min": 0, "max": 100}',
   'The upper bound of the borderline band that is always re-marked (D106).'),
  ('assessment.tolerance_marks', '5', 'number', 'ExaminationOfficer', '5', '{"min": 1, "max": 30}',
   'A re-mark further than this from the Instructor re-marks the whole section (D106).'),
  ('assessment.tolerance_ratio', '0.2', 'number', 'ExaminationOfficer', '0.2', '{"min": 0.05, "max": 1}',
   'The share of sampled projects that must differ by more than the tolerance before the section is re-marked (D106).'),
  ('assessment.tolerance_min_sample', '10', 'integer', 'ExaminationOfficer', '10', '{"min": 1, "max": 50}',
   'The first this many sampled re-marks of a section are compared as soon as they exist (D106).'),
  ('assessment.moderator_capacity', '25', 'integer', 'ExaminationOfficer', '25', '{"min": 1, "max": 100}',
   'The most one moderator may take in a window; it divides the demand sheet (D106).'),
  ('assessment.demand_sheet_lead_days', '7', 'days', 'ExaminationOfficer', '7', '{"min": 1, "max": 30}',
   'The moderator demand sheet exists this many days before week 12 starts (D106).'),

  -- The result window (D49, D54, D73)
  ('assessment.remark_window_days', '5', 'days', 'Registrar', '5', '{"min": 1, "max": 15}',
   'A remarking request is made within this many working days of publication (D49).'),
  ('assessment.supplementary_window_days', '14', 'days', 'Registrar', '14', '{"min": 1, "max": 30}',
   'A supplementary resubmission is requested within this many days of publication (D54).'),
  ('assessment.final_window_days', '21', 'days', 'Registrar', '21', '{"min": 7, "max": 60}',
   'Every remark and supplementary outcome is final within this many days of publication (D73).'),
  ('assessment.staff_access_buffer_days', '7', 'days', 'AcademicDirector', '7', '{"min": 0, "max": 30}',
   'Staff, mentor and moderator access ends no earlier than the final result date plus this many days (D25).'),

  -- Claims and incidents (CF1)
  ('assessment.claim_window_days', '5', 'days', 'ExaminationOfficer', '5', '{"min": 1, "max": 15}',
   'An extenuating claim is filed within this many days of the missed item (CF1).'),
  ('assessment.claim_decide_days', '3', 'days', 'ExaminationOfficer', '3', '{"min": 1, "max": 10}',
   'The Examination Officer decides a claim within this many working days (CF1).'),
  ('assessment.claims_per_level', '2', 'integer', 'ExaminationOfficer', '2', '{"min": 0, "max": 5}',
   'At most this many accepted claims per level; beyond that, leave applies (CF1, CF2).'),
  ('assessment.incident_threshold_min', '15', 'minutes', 'ExaminationOfficer', '15', '{"min": 1, "max": 120}',
   'An outage longer than this inside an exam window gives every affected student a re-sit or extension (CF1).'),

  -- Accommodations and sittings (D57, CF24)
  ('assessment.accommodation_decide_days', '3', 'days', 'ExaminationOfficer', '3', '{"min": 1, "max": 10}',
   'The Examination Officer decides an accommodation within this many working days (CF24).'),
  ('assessment.room_capacity', '8', 'integer', 'ExaminationOfficer', '8', '{"min": 1, "max": 40}',
   'The most students in one human-proctored room (CF24).'),
  ('assessment.oral_check_minutes', '10', 'minutes', 'ExaminationOfficer', '10', '{"min": 5, "max": 60}',
   'The length of an oral check held where an integrity concern remains (CF5).'),

  -- Proctoring (D7, D71, CF9)
  ('assessment.practice_test_hours', '24', 'integer', 'ExaminationOfficer', '24', '{"min": 1, "max": 72}',
   'A practice test is offered this many hours before each proctored assessment (CF9).'),
  ('assessment.system_check_minutes', '15', 'minutes', 'ExaminationOfficer', '15', '{"min": 5, "max": 60}',
   'A system check is offered this many minutes before each proctored assessment (CF9).'),
  ('assessment.face_check_minutes', '10', 'minutes', 'ExaminationOfficer', '10', '{"min": 1, "max": 60}',
   'Face checks are periodic still images at this interval, not continuous video (D7).'),

  -- Retention (D60, S18)
  ('assessment.retention_months', '24', 'integer', 'DataProtectionOfficer', '24', '{"min": 12, "max": 84}',
   'An exam instance is kept this many months as the evidence for marking and appeals (D60, D72).'),
  ('assessment.recording_retention_months', '6', 'integer', 'DataProtectionOfficer', '6', '{"min": 1, "max": 24}',
   'An exam recording is kept this many months (D60).')
on conflict (key) do nothing;
