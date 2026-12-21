# Sub-Master Prompt C — Admissions: implementation record

Scope: the applicant and the application, the documents and their verification, the decision and
the waitlist, the offer and the two-line fee that settles it, the seat that follows, direct entry,
the funnel, sponsors, and the requests a student makes of admissions afterwards. It builds on the
Foundation (`core`, `audit`, `ops`) and on the Catalogue (`catalogue`), and adds one schema,
`admissions`, which owns every table C introduces. The governing documents are
`00-Master-Prompt-v2_0.docx`, `00-Architecture-Pack-v1_0.docx` and
`Sub-Master-Prompt-C-Admissions.docx`; where they disagree, the Architecture Pack standards win.

## 1. What is in this change

| Workstream | Where | Proof |
| --- | --- | --- |
| C1 Person, application, documents, decisions, offers | `supabase/migrations/20261220130000…130200` | `11_admissions_flow_test.sql` |
| C2 Verification, decision, waitlist, offer, payment, admission number, seat | `…130200`, `…130300` | `11_admissions_flow_test.sql` |
| C3 Direct entry in April, Beginner as advanced standing, the stand-alone run | `…130400` | `12_admissions_direct_entry_test.sql` |
| C4 The funnel, reminders, readiness, interest list | `…130500` | `13_admissions_funnel_sponsors_test.sql` |
| C5 Sponsor accounts, seat blocks, nominations, group discount | `…130600` | `13_admissions_funnel_sponsors_test.sql` |
| C6 Change of family, leave and return, readmission, appeals, proof of enrolment | `…130700` | `14_admissions_student_requests_test.sql` |
| C7 Row level security over every admissions table | `…130800` | all four admissions test files |
| Figures as data | `supabase/seed/060_admissions_settings.sql` | `core.settings` rows, read by `core.get_setting_int` |
| Staff screens | `apps/staff/app/admissions`, `apps/staff/app/admissions/[id]` | `tsc --noEmit`, `eslint` |

## 2. Decisions the documents left open, and what was chosen

1. **One schema, `admissions`.** C owns every table it introduces and does not write into `core`,
   `audit`, `ops` or `catalogue`. Where it needs B's facts it calls B: `catalogue.assign_seat`,
   `catalogue.enrol_student`, `catalogue.create_level_run`, `catalogue.open_direct_entry_run`,
   `catalogue.set_run_signals`, `catalogue.set_progress_access`.
2. **The person is not the account.** `admissions.persons` holds the name, date of birth and country
   of an applicant who may have no account yet; `student_id` links the account when there is one.
   The lifetime Student ID is the account, so a person without one cannot be enrolled (D50).
3. **One open application per person per programme.** A partial unique index refuses a second open
   application, so a duplicate submission is a database error rather than a queue of twins.
4. **Documents are required before submission** (D23), and a document is verified by a person or by a
   rule, never by the applicant. `record_verification` is the only writer of the verification state.
5. **The decision is a function, not a status edit.** `decide_application` reads the run's cap and the
   students already committed to it, and returns `waitlisted` when the run is full. A refusal is
   `rejected`; the waitlist is not a rejection, and the applicant keeps their place in the order they
   were decided.
6. **The cap counts what C has committed, not what B has seated.** `admissions.run_committed` counts
   applications in `admitted`, `offer_accepted` and `enrolled`. `finalise_admission` writes that number
   back into B's `catalogue.run_signals`, so B's dashboard and C's gate never disagree.
7. **The fee is two lines, and the second line waits for the first exam** (D46). `record_installment_paid`
   refuses the Intermediate line before the Beginner result exists, refuses a Beginner line for a direct
   entrant, and refuses both in a blocked country.
8. **The admission number is issued once and never edited** (D50). `ISOA/<year>/<family code>/<sequence>`,
   allocated under a row lock on the counter. A move reissues a number in the receiving family and marks
   the old one `superseded_by`; nothing is deleted.
9. **A seat is held by B, and its class is C's fact.** `finalise_admission` asks B for a seat with the
   class the route deserves: `direct_entry` for April entrants, `standard` otherwise, `consolidated`
   for a moved student.
10. **Direct entry is April only, Intermediate only, and needs the family's Programme Lead in writing**
    (D10). The officer cannot admit a direct entrant alone; the sign-off is a row, not a conversation.
11. **The Beginner level is stored as exempt** for a direct entrant (D46), written by B's
    `enrol_student`, so no report special-cases them.
12. **A stand-alone April run needs the Academic Director to plan the intake and the Registrar to open
    the run.** B's `open_direct_entry_run` called `create_intake`, which only the Director may run, so
    it could never succeed; C redefines it to read the planned intake and to say so when the plan is
    missing.
13. **A blocked country joins the interest list, and no fee is taken** (D78). The control is a row with
    a reason and a decision date, and `record_installment_paid` reads it.
14. **The funnel is events, and every stage is reportable** (CF10). `leads`, `lead_events` and
    `v_funnel` give leads, applicants, admitted and enrolled by campaign and by partner; the partner is
    judged on enrolments, not clicks.
15. **The reminder job is idempotent.** `admissions.reminders` records each mark once per draft, so a job
    that runs twice still reminds once; the days come from `admissions.reminder_days`.
16. **Readiness advises and never blocks** (CF9). `record_readiness` returns `ok`, `advice` or
    `alternative`; a slow connection gets advice, and the application is submitted regardless.
17. **A sponsor buys seats, not places.** A seat block is tied to a family and an intake, the discount is
    a step (0% under five, 5% from five, 10% from ten), and nominations never exceed the seats bought. A
    sponsor sees only its own nominees (CF26).
18. **Leave before week 8 voids the attempt; leave after it does not** (CF2). A voided attempt is not an
    attempt and not a failure, so the student returns to the same level. Leave is capped at two
    consecutive runs; the return opens the next run.
19. **Readmission credits only levels passed in the last 24 months**, and an expelled person needs the
    Appeals Panel and the Academic Director (CF2).
20. **An appeal goes to a panel chaired by the Academic Director**, not to the officer who decided, and
    the panel's decision is recorded on the appeal (D29).
21. **Proof of enrolment is capped at three a month and never blocked by a balance** (CF16); the
    Registrar issues it with a reference.

## 3. What the database refuses, with the error it returns

| Situation | Error |
| --- | --- |
| An application submitted without the required documents | `23514` |
| An applicant under 18 at the run start | `23514` |
| An application outside the run's window | `23514` |
| A second open application for the same person and programme | `23505` |
| Direct entry at Beginner, or outside April | `23514` |
| A direct-entry admission without the Programme Lead's sign-off | `23514` |
| A sign-off by a Programme Lead of another family | `42501` |
| A direct entrant paying the Beginner line | `23514` |
| The Intermediate line before the Beginner result | `23514` |
| Payment in a blocked country | `42501` |
| A decision by anyone but the Admission Officer or the Registrar | `42501` |
| A finalised admission before the fee is settled | `23514` |
| A change of family by anyone but the Admission Officer | `42501` |
| A change after the start without the receiving Lead's confirmation | `23514` |
| A second change of family before the start | `23514` |
| A third consecutive leave | `23514` |
| Readmission of an expelled person without the Director | `42501` |
| A fourth proof request in a month | `23514` |
| A nomination beyond the seats bought | `23514` |
| One sponsor reading another sponsor's nominees | `42501` |

## 4. Running it

```bash
npx supabase start
npx supabase db reset         # migrations + the six seed files
npx supabase test db          # 295 pgTAP assertions across 15 files

NEXT_PUBLIC_SUPABASE_URL=http://127.0.0.1:54321 \
NEXT_PUBLIC_SUPABASE_ANON_KEY=... \
  node_modules/.bin/next build   # in apps/staff
```

The admissions seed is registered in `supabase/config.toml` under `[db.seed] sql_paths`; a new seed
file that is not listed there is silently skipped, so add it there when it is created.

## 5. Deliberately left to later groups

- The applicant portal and its forms (G). C exposes the functions the portal calls and the staff
  screens the officer uses; the applicant-facing pages belong with the portal.
- The money behind the two lines: invoices, receipts and the ledger (F). C records that a line was
  paid, with a reference and an amount, and asks F nothing.
- Results and moderation (E). C reads the Beginner result to decide when the Intermediate line may be
  paid; E owns the result itself.
- The document store and its virus scanning (G). C records the document, its kind and its reference.
- Communications: the offer letter, the reminders and the relationship note (H). C emits
  `application.reminder`, `offer.sent` and the other events for H to carry.
- Programme transfer fees (F) and the continuity rules behind a change of family (B). C applies the
  change and credits the levels; the fee and the run belong to B and F.
