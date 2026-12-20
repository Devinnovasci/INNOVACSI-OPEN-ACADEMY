-- Jobs registered by group A (Pack S7). Group K owns the runner and the schedule.

insert into ops.jobs (name, owner_group, schedule, description)
values
  ('scope_expiry', 'A', 'daily 00:20 UTC', 'Mark role assignments whose scope end date has passed as expired.'),
  ('scope_expiry_warnings', 'A', 'daily 06:00 UTC', 'Warn the Programme Lead before a time-boxed scope expires.'),
  ('capacity_snapshots', 'A', 'monthly and each intake', 'Evaluate capacity measures supplied by groups B to K.'),
  ('delegation_expiry', 'A', 'daily 00:30 UTC', 'End delegations whose period has elapsed.'),
  ('trusted_device_expiry', 'A', 'daily 01:00 UTC', 'Remove trusted devices past their 30-day limit.'),
  ('intake_role_review', 'A', 'each intake', 'Raise the D90 control 6 review of the Founder''s roles.'),
  ('audit_partitions', 'A', 'monthly 00:05 UTC', 'Create the audit log partition for this month and the next.')
on conflict (name) do nothing;
