-- H: message templates are data (D42). One row per class, never a string in code.

insert into engage.message_templates (key, class, channel, subject, body, description)
values
  ('run_status', 'run_status', 'email', 'Update on {{run}}',
   'Hello {{name}},' || chr(10) || chr(10) ||
   'There is an update on your level run {{run}}: {{kind}}.' || chr(10) ||
   '{{note}}' || chr(10) || chr(10) ||
   'This notice is about your studies and is never marketing. InnovaSci Open Academy.',
   'Run started, postponed, provisional result and consolidation notices (D42).'),
  ('fee_deadline', 'transactional', 'email', 'Your fee is due on {{due_on}}',
   'Hello {{name}},' || chr(10) || chr(10) ||
   'The installment for {{level}} is due on {{due_on}}.' || chr(10) ||
   'Access to the level needs that installment paid.' || chr(10) || chr(10) ||
   'InnovaSci Open Academy.',
   'A critical deadline: it goes by email and SMS (D65).'),
  ('receipt_ready', 'transactional', 'email', 'Receipt {{number}}',
   'Hello {{name}},' || chr(10) || chr(10) ||
   'We have received {{amount}} {{currency}} and your receipt is {{number}}.' || chr(10) || chr(10) ||
   'InnovaSci Open Academy.',
   'A confirmed payment produces a receipt (F, D42).'),
  ('breach_notice', 'breach', 'email', 'Notice about your account',
   'Hello {{name}},' || chr(10) || chr(10) ||
   '{{body}}' || chr(10) || chr(10) ||
   'This notice is required and is never blocked by marketing preferences (D42).',
   'A breach notice to affected people (D42).'),
  ('consent_confirmation', 'consent', 'email', 'Your consent choice is recorded',
   'Hello {{name}},' || chr(10) || chr(10) ||
   'You chose: {{purpose}} = {{granted}}. You can change this at any time.',
   'A consent confirmation (D42, §19).'),
  ('welcome_ceremony', 'transactional', 'email', 'Welcome ceremony on {{starts_at}}',
   'Hello {{name}},' || chr(10) || chr(10) ||
   'The welcome ceremony for your intake is on {{starts_at}}. Please acknowledge the ' ||
   'Community Code and the academic integrity statement before you attend.',
   'The welcome ceremony invitation (CF19).'),
  ('graduation_invite', 'transactional', 'email', 'Graduation ceremony on {{starts_at}}',
   'Hello {{name}},' || chr(10) || chr(10) ||
   'Your graduation ceremony is on {{starts_at}}. Your name is read only if you consented.',
   'The graduation ceremony invitation (CF19).'),
  ('outcomes_survey', 'transactional', 'email', 'Your {{window}} graduate survey',
   'Hello {{name}},' || chr(10) || chr(10) ||
   'Please tell us what you are doing {{window}} after your certificate. The survey is optional ' ||
   'and never affects your certificate.',
   'The graduate outcomes survey (CF11).'),
  ('circular_notice', 'transactional', 'email', 'Circular {{number}}: {{title}}',
   'Hello {{name}},' || chr(10) || chr(10) || '{{title}}' || chr(10) || chr(10) || '{{body}}',
   'A numbered notice from the Registrar or the Academic Director (CF20).'),
  ('reference_ready', 'transactional', 'email', 'Your reference letter is ready',
   'Hello {{name}},' || chr(10) || chr(10) ||
   'Your reference letter is ready. Download it from Documents in your portal.',
   'A reference letter issued by a Programme Lead (CF11, G).'),
  ('newsletter', 'marketing', 'email', '{{subject}}',
   '{{body}}' || chr(10) || chr(10) || 'InnovaSci Open Academy.',
   'A newsletter campaign; it always carries the unsubscribe link (D42).'),
  ('employer_interest', 'transactional', 'email', 'Your opportunity was received',
   'Hello {{name}},' || chr(10) || chr(10) ||
   'Your posting "{{title}}" was received and is with Career Services for review.',
   'An acknowledgement to an employer (CF11).')
on conflict (key) do nothing;
