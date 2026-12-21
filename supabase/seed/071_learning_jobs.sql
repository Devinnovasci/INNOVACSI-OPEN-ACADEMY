-- Jobs registered by group D (Pack S7). Group K owns the runner and the schedule.

insert into ops.jobs (name, owner_group, schedule, description)
values
  ('learning_link_checks', 'D', 'monthly 02:00 UTC', 'Run the link checker over every published reading and raise a task after 7 days (CF13).'),
  ('learning_annual_reviews', 'D', 'daily 02:30 UTC', 'Raise the annual review of each course once a year or after two runs (CF13).'),
  ('learning_review_queue', 'D', 'daily 03:00 UTC', 'Report a submitted course that has waited longer than the review time (D104).'),
  ('learning_commission_alerts', 'D', 'daily 03:15 UTC', 'Alert the Programme Lead 12, 8 and 6 weeks before a build publish-by date (D75, D104).'),
  ('learning_build_fees', 'D', 'daily 03:30 UTC', 'Emit commission.payable after the first successful run or within 12 months (D104).'),
  ('learning_pool_reapproval', 'D', 'daily 04:00 UTC', 'Ask the Programme Lead to re-approve bench members for the coming year (CF8).'),
  ('learning_session_coverage', 'D', 'weekly Monday 05:00 UTC', 'Report a week of a live run with no live session (D9).'),
  ('learning_session_replacements', 'D', 'daily 05:30 UTC', 'Report a lost live session not replaced within 7 days (CF1).'),
  ('learning_recording_ingest', 'D', 'hourly', 'Pull each held session recording into Stream and schedule the provider copy deletion (CF22, D60).'),
  ('learning_feedback_meetings', 'D', 'weekly Monday 06:00 UTC', 'Remind the Programme Lead of the class feedback meeting before week 8 (CF12).')
on conflict (name) do nothing;
