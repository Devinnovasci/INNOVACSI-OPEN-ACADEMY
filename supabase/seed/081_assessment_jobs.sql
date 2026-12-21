-- Jobs registered by group E (Pack S7). Group K owns the runner and the schedule.

insert into ops.jobs (name, owner_group, schedule, description)
values
  ('assessment_bank_depth', 'E', 'daily 07:00 UTC', 'Report every course whose item bank is below the required depth (D105).'),
  ('assessment_moderation_demand', 'E', 'daily 07:15 UTC', 'Build the moderator demand sheet for runs in weeks 10 to 12 and report a shortfall (D106).'),
  ('assessment_moderation_tolerance', 'E', 'hourly', 'Compare the first sampled re-marks of each section and re-mark a section that breaches tolerance (D106).'),
  ('assessment_result_window', 'E', 'daily 07:30 UTC', 'Remind the Registrar to finalise a result whose 21-day window has closed (D73).'),
  ('assessment_claim_deadlines', 'E', 'daily 07:45 UTC', 'Report an extenuating claim undecided after 3 working days (CF1).'),
  ('assessment_accommodation_deadlines', 'E', 'daily 08:00 UTC', 'Report an accommodation undecided after 3 working days (CF24).'),
  ('assessment_sitting_coverage', 'E', 'daily 08:15 UTC', 'Report a human-proctored sitting inside 48 hours with no Invigilator (CF24).'),
  ('assessment_item_rest', 'E', 'monthly 08:30 UTC', 'Rest an item drawn in more than 40% of the sittings in the window (D105).'),
  ('assessment_retention_report', 'E', 'monthly 09:00 UTC', 'Report exam instances past the retention period for the two-person erasure step (D60).')
on conflict (name) do nothing;
