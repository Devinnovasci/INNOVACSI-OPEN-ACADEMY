-- H: provider adapters behind their Launch Gate (CF22, S12) and the jobs of the group (Pack S7).

insert into engage.providers (name, channel, launch_gate, enabled, config)
values
  ('postmark', 'email', 'L8a', true, '{"stream": "transactional"}'),
  ('termii', 'sms', 'L8b', true, '{"sender": "InnovaSci"}'),
  ('in_portal', 'in_portal', 'none', true, '{}')
on conflict (name) do nothing;

insert into ops.jobs (name, owner_group, schedule, description)
values
  ('engage_message_dispatch', 'H', 'every 5 minutes',
   'Send queued email, SMS and in-portal messages; fall back to email and the portal where SMS is unsupported (D65).'),
  ('engage_campaign_send', 'H', 'daily 08:00 UTC',
   'Send a scheduled newsletter campaign to its audience segment (D42).'),
  ('engage_alumni_activation', 'H', 'daily 06:00 UTC',
   'Make every graduate an alumnus when the certificate is issued (D51).'),
  ('engage_referral_verify', 'H', 'daily 09:00 UTC',
   'Verify a referral after enrolment, payment and the refund window, and hand it to F for the credit (D77).'),
  ('engage_outcomes_surveys', 'H', 'daily 07:00 UTC',
   'Schedule and send the 6-month and 12-month graduate outcomes surveys (CF11).'),
  ('engage_share_removal', 'H', 'daily 02:00 UTC',
   'Remove a revoked portfolio share from employer views and minimise its view log (CF11, CF6).'),
  ('engage_risk_review', 'H', 'quarterly, first Monday 06:00 UTC',
   'Raise the quarterly review of the risk register with each risk owner (CF14).')
on conflict (name) do nothing;
