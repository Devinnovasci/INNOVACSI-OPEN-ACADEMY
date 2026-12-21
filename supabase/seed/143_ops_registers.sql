-- Group K: the processing, transfer and DPIA registers as data, each row with an owner and a
-- review date (K §12). No processor or country is used without a row here.
insert into ops.processing_register (name, purpose, lawful_basis, categories, recipients, retention, owner_role, review_on) values
  ('Applications', 'Assess an application and reach a decision', 'Contract and legitimate interest',
   'Identity, contact, education, documents', 'Admission Officer, Programme Lead', 'Retention schedule', 'DataProtectionOfficer', '2027-02-28'),
  ('Enrolment and delivery', 'Deliver the programme and support the student', 'Contract',
   'Identity, contact, engagement, submissions', 'Instructor, Mentor, Programme Lead', 'Retention schedule', 'DataProtectionOfficer', '2027-02-28'),
  ('Assessment and results', 'Assess, moderate and publish results', 'Contract and legal obligation',
   'Submissions, marks, exam evidence', 'Examination Officer, Moderator, Registrar', 'Exam recordings 6 months; instances 24 months', 'DataProtectionOfficer', '2027-02-28'),
  ('Payments and scholarships', 'Take payment and award scholarships', 'Contract and legal obligation',
   'Billing, payment references, scholarship evidence', 'Finance Officer, gateway', 'Retention schedule', 'DataProtectionOfficer', '2027-02-28'),
  ('Documents and credentials', 'Issue and verify certificates and statements', 'Contract and legal obligation',
   'Name, programme, level, result, signature', 'Registrar, verifier', 'Permanent verification record', 'DataProtectionOfficer', '2027-02-28'),
  ('Communications', 'Send notices the student needs and messages they asked for', 'Contract and consent',
   'Contact, message history, consent', 'Alumni and Communications Officer', 'Retention schedule', 'DataProtectionOfficer', '2027-02-28'),
  ('Support and complaints', 'Answer tickets and resolve complaints', 'Contract and legitimate interest',
   'Contact, ticket content, outcome', 'Support, Academic Director', 'Retention schedule', 'DataProtectionOfficer', '2027-02-28'),
  ('Staff administration', 'Employ, pay and manage staff', 'Contract and legal obligation',
   'Identity, contract, payroll', 'Super Admin, Finance Officer', 'Retention schedule', 'DataProtectionOfficer', '2027-02-28')
on conflict (name) do nothing;

insert into ops.transfer_register (processor, country, transfer_route, safeguards, owner_role, review_on) values
  ('Supabase', 'Germany (eu-central-1)', 'Standard contractual clauses with the processor; lawyer confirms the route (Gate L3)',
   'Encryption in transit and at rest; RLS on every table', 'DataProtectionOfficer', '2027-02-28'),
  ('Vercel', 'United States and European Union', 'Standard contractual clauses',
   'No database credentials in the browser; environment secrets', 'DataProtectionOfficer', '2027-02-28'),
  ('Cloudflare', 'Global edge, United States contract', 'Standard contractual clauses',
   'Stream and R2 hold video and backups, not the database', 'DataProtectionOfficer', '2027-02-28'),
  ('Postmark', 'United States', 'Standard contractual clauses', 'Transactional email only', 'DataProtectionOfficer', '2027-02-28'),
  ('Paystack', 'Nigeria', 'Processor contract; international payments only after Gate L7',
   'Card data never reaches the Academy', 'FinanceOfficer', '2027-02-28'),
  ('SMS provider', 'To be chosen at Gate L8', 'Standard contractual clauses', 'Fallback to email if it fails', 'SystemAdmin', '2027-02-28'),
  ('Conferencing provider', 'To be chosen at Gate L8', 'Standard contractual clauses',
   'A second provider or a recorded session is the fallback', 'SystemAdmin', '2027-02-28'),
  ('Sentry', 'United States', 'Standard contractual clauses', 'Error reports carry no personal data', 'SystemAdmin', '2027-02-28')
on conflict (processor) do nothing;

insert into ops.dpia_register (name, feature, status, owner_role, signed_on, review_on, feature_gate, note) values
  ('Proctoring and face checks', 'Periodic still-image face checks, screen recording and event timeline', 'not_started',
   'DataProtectionOfficer', null, null, 'L8b', 'A proctored assessment is not scheduled until this is signed'),
  ('At-risk analytics', 'Engagement signals shown to a mentor', 'not_started',
   'DataProtectionOfficer', null, null, null, 'Watching every recording never flags a student'),
  ('AI-generated video lessons', 'AI video made from course text, slides and recordings', 'not_started',
   'DataProtectionOfficer', null, null, 'L8e', 'No AI video lesson is made until this is signed'),
  ('Accommodation and scholarship data', 'Health-related accommodation evidence and scholarship need', 'not_started',
   'DataProtectionOfficer', null, null, null, 'Special-category data, restricted to the deciding panel')
on conflict (name) do nothing;
