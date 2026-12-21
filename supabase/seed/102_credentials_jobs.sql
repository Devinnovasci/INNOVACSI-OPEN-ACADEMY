-- G: the jobs of the group (Pack S7). Group K owns the runner and the schedule.

insert into ops.jobs (name, owner_group, schedule, description)
values
  ('credentials_clearance', 'G', 'daily 06:30 UTC',
   'Run the five certificate clearance checks for each finished student and escalate a 30-day block (CF17).'),
  ('credentials_signing_renewal', 'G', 'daily 07:45 UTC',
   'Alert the Registrar 60 days before a signing certificate expires (D99).'),
  ('credentials_certificate_revocation', 'G', 'daily 07:50 UTC',
   'Revoke a signing certificate when its holder no longer holds the role, and expire the past ones (D99).'),
  ('credentials_request_sla', 'G', 'daily 08:00 UTC',
   'Report a proof of enrolment still open past its 2-working-day date (CF16).'),
  ('credentials_consent_removal', 'G', 'daily 02:30 UTC',
   'Remove a withdrawn portfolio item from public and employer views within 30 days (CF6).')
on conflict (name) do nothing;
