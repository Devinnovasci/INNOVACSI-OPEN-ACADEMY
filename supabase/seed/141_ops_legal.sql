-- Group K: the legal pages, versioned (K §12). A changed page must be accepted again before the
-- person can continue, and every acceptance is kept with its version and time.
insert into ops.legal_documents (code, title, owner_role, requires_acceptance, sort_order) values
  ('terms', 'Terms of Service', 'SuperAdmin', true, 10),
  ('privacy', 'Privacy Notice', 'DataProtectionOfficer', true, 20),
  ('cookies', 'Cookie Notice', 'DataProtectionOfficer', false, 30),
  ('ai-use', 'AI Use Policy', 'AcademicDirector', true, 40),
  ('community-code', 'Community Code of Conduct', 'AcademicDirector', true, 50),
  ('refunds', 'Refund, Deferment and Postponement Terms', 'FinanceOfficer', true, 60),
  ('instructor-agreement', 'Instructor and Mentor Agreement', 'FinanceOfficer', true, 70)
on conflict (code) do nothing;

insert into ops.legal_versions (document_code, version, summary, body_md) values
  ('terms', 1, 'First published version.',
   '# Terms of Service

## The Academy
InnovaSci Open Academy teaches online in English. It is not a university and awards no degree.

## Your account
You hold one account and one Student ID for life. Your account needs a second step before it can reach student data.

## Fees and refunds
Fees are per level and are shown from the live fee schedule. Refund bands and postponement terms are in their own page.

## Conduct
Work you submit is your own. A concern about plagiarism or AI use is reviewed by a person before any decision.

## Changes
We publish a new version of these terms when they change. You accept the new version before you continue.'),
  ('privacy', 1, 'First published version.',
   '# Privacy Notice

## Who we are
InnovaSci Open Academy, powered by InnovaSci.

## What we hold
Your application, your enrolment, your work, your results, your payments and the records the law requires.

## Why we hold it
To run your programme, to assess you, to issue your documents and to meet our legal duties.

## Optional uses
Each optional use has its own consent screen, and you can withdraw any consent from your portal. Withdrawal applies from that moment.

## Your rights
Access, correction, erasure, portability, objection or restriction, withdrawal and complaint. We answer within 30 days.

## Where your data goes
Our processors are listed in the transfer register, with the country and the safeguard for each.'),
  ('cookies', 1, 'First published version.',
   '# Cookie Notice

We use the cookies needed to sign you in and to keep your session safe. We use no advertising cookie.'),
  ('ai-use', 1, 'First published version.',
   '# AI Use Policy

## Your work
You may use AI tools for your project, and you declare that use in the project bundle. Undeclared use is a conduct matter.

## Marking
No detector score sanctions you on its own. Every mark has a named human marker.

## The Academy''s use
We use AI only where the DPIA is signed and the provider is listed in the processing register. AI-generated lessons are labelled.'),
  ('community-code', 1, 'First published version.',
   '# Community Code of Conduct

Be civil in every forum and live session. Harassment is a conduct matter and can be reported confidentially. The person accused never sees the report file.'),
  ('refunds', 1, 'First published version.',
   '# Refund, Deferment and Postponement Terms

## Refund bands
Refund bands are shown on the Fees page and are read from the live fee schedule.

## Postponement
If a run is postponed you may defer, transfer or take a full refund. You are never left without a choice.

## Consolidation
If a new Beginner run is consolidated you are told the reason, shown the receiving family and the relationship note, and given three equal choices.'),
  ('instructor-agreement', 1, 'First published version.',
   '# Instructor and Mentor Agreement

## Licence
You give InnovaSci a licence to your course and to its use in AI-generated video lessons made from the course text, slides and recordings.

## Teach-out
The licence stays for materials already produced and for every admitted cohort until it completes.

## Withdrawal
You may withdraw the licence for future runs and future AI generation on 90 days'' written notice.

## Voice and likeness
Your voice and likeness are never cloned without a separate, explicit written consent.

## Duties
Confidentiality and data protection for student data; remarking and supplementary duties for the run.')
on conflict (document_code, version) do nothing;
