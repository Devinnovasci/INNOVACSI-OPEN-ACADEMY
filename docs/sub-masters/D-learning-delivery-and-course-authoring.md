# Sub-Master Prompt D — Learning delivery and course authoring: implementation record

Scope: the course and its single published version, the authoring workflow, the weak-computer test and
the open-access reading rule, errata, the build commission and its fee, the pool, staffing on demand,
live delivery with consent and the lost-session rule, the class community, and content operations.
It builds on the Foundation (`core`, `audit`, `ops`) and on the Catalogue (`catalogue`), and adds one
schema, `learning`, which owns every table D introduces. The governing documents are
`00-Master-Prompt-v2_0.docx`, `00-Architecture-Pack-v1_0.docx` and
`Sub-Master-Prompt-D-Learning-Delivery.docx`; where they disagree, the Architecture Pack standards win.

## 1. What is in this change

| Workstream                                                                  | Where                                                                   | Proof                                                |
| --------------------------------------------------------------------------- | ----------------------------------------------------------------------- | ---------------------------------------------------- |
| D1 The schema and its enumerations                                          | `supabase/migrations/20261220140000_learning_schema_enums.sql`          | `15_learning_authoring_test.sql`                     |
| D2 Authoring: versions, guides, modules, lessons, media, licences, errata   | `…140100_learning_authoring.sql`                                        | `15_learning_authoring_test.sql`                     |
| D3 The workflow, the publish gate, the weak-computer test, the review queue | `…140200_learning_workflow.sql`                                         | `15_learning_authoring_test.sql`                     |
| D4 Build commissions, the fee and the pool                                  | `…140300_learning_commissions_pool.sql`                                 | `16_learning_commissions_pool_test.sql`              |
| D5 Staffing on demand, the load and hour rules                              | `…140400_learning_staffing.sql`                                         | `17_learning_staffing_delivery_test.sql`             |
| D6 Live delivery, consent, the lost-session rule, offline packages          | `…140500_learning_delivery.sql`                                         | `18_learning_delivery_community_test.sql`            |
| D7 The class community and conduct                                          | `…140600_learning_community.sql`                                        | `18_learning_delivery_community_test.sql`            |
| D8 Content operations: link checks, take-downs, errata queue                | `…140700_learning_content_ops.sql`                                      | `15`, `18`                                           |
| D9 Row level security over every learning table                             | `…140800_learning_rls.sql`                                              | all four learning test files                         |
| Figures as data                                                             | `supabase/seed/070_learning_settings.sql`                               | `core.settings` rows, read by `core.get_setting_int` |
| Jobs in the registry                                                        | `supabase/seed/071_learning_jobs.sql`, `ops.jobs`                       | `learning.job_*` functions                           |
| Staff screens                                                               | `apps/staff/app/{courses,commissions,pool,staffing,delivery,community}` | `tsc --noEmit`, `eslint`, `next build`               |

## 2. Decisions the documents left open, and what was chosen

1. **One schema, `learning`.** D owns every table it introduces and writes into no other schema. Where it
   needs another group's facts it calls that group: `catalogue.upsert_course`, `catalogue.attach_course`,
   `catalogue.level_hours`, `catalogue.validate_level_hours`, `catalogue.set_run_signals`,
   `catalogue.create_section`, `catalogue.run_signals`, `core.has_role`, `core.get_setting_int`,
   `audit.log`, `ops.jobs`.
2. **A course is a catalogue row; its content lives in `learning`.** `catalogue.courses` keeps the code,
   the title and the level attachment that B already owns; D adds versions, guides, modules, lessons and
   licences beside it. Nothing in D edits a catalogue course's status.
3. **One version is published at a time** (D59). A partial unique index on `(course_id)` where
   `state = 'published'` makes a second published version impossible; publishing retires the previous one
   in the same transaction.
4. **The publish gate is a function that returns every reason at once.** `validate_version` collects the
   failures into a text array and `publish_version` raises them together, so an author fixes one list
   rather than discovering them one at a time.
5. **Three approvals, in order** (D59): the Curriculum and Quality Lead's review, the Programme Lead, and
   the Academic Director. Each writes its own column; the state machine refuses a skipped step with
   `23514` rather than trusting the caller.
6. **The weak-computer test is a row, not a tick** (D107). `record_weak_computer_test` records the
   result and its note, and the gate reads the latest `pass`. A `fail` blocks publication and is named
   in the error.
7. **A required reading must be open access** (D107). `add_licence` records `open_access`, and the gate
   refuses a paywalled reading; the staff queue shows the count of paywalled readings per course.
8. **Errata are appended and never edit a published version** (D87). An erratum that changes the
   assessment is refused outright; one that does not is announced to the class through
   `learning.announce_erratum` and the event.
9. **A build is commissioned from the pool, in the order of first runs** (D104). `commission_build`
   refuses a course whose first run starts after another uncommissioned course's first run, so the
   earlier run is built first. A published course needs no commission.
10. **The fee is 50,000, held as data** (D88). `learning.build_fee` is a setting; `approve_build_budget`
    writes the approved amount, and `start_build` refuses to start without both a budget and a contract.
11. **The fee is due on the first successful run and stands if the run is postponed** (D104).
    `commission_fee_due` reads the course's first completed run and the twelve-month window;
    `job_build_fees` emits `commission.payable` once, guarded by `fee_event_at`.
12. **The scarcity premium is capped at 50% and approved by Finance** (§9). The cap is a check
    constraint and a function guard; approval is a column, so the invoice can be audited later.
13. **Onboarding and a contract come before the first assignment** (CF8). `pool_member_onboarded` is the
    only gate `assign_delivery` and `assign_mentor` consult, for staff and pool instructors alike; an
    instructor with the role but no onboarding is refused.
14. **An evaluation below 3.5 takes a person off the bench** (CF8, D89). `record_probation` sets `left`
    with a reason, and `reapprove_pool` is the way back.
15. **The demand sheet is calculated, not typed** (D96). `generate_demand_sheet` counts the approved runs,
    their published courses and the sections the committed students need, and `assign_delivery` refuses an
    assignment beyond it.
16. **Nobody is assigned to a run that is not approved** (D96). The run must be at least `approved`;
    `assign_delivery` says so.
17. **One marker marks one section per run** (D89). A second delivery in the same run for the same person
    in another section is refused, and a shared or consolidated group is one section with one instructor.
18. **The load limit is three deliveries, or four with two runs and a 4.0 average** (D89), and the weekly
    hour cap is 12. Both numbers are settings; both are checked before a delivery is written.
19. **Every delivery carries a named backup from the qualification list** (D89). The backup is a
    different person, must be qualified for the course, and is confirmed with the delivery.
20. **Acceptance, then confirmation seven days before the run** (D96). `respond_delivery` records the
    answer within three days; `confirm_delivery` refuses earlier than seven days before the start.
21. **Staffing feeds B's run list.** `refresh_staffing_signal` writes `staff_ok` through
    `catalogue.set_run_signals` and `catalogue.record_run_check`, so the Registrar's run list and D's
    staffing never disagree.
22. **A light-mode run holds one live session every second week** (D9, D74). `is_light_mode` counts the
    committed students against `learning.light_mode_threshold`, and `schedule_live_session` refuses a
    second session inside seven days.
23. **A recording may not capture a student who has not consented** (D71). `session_capture_plan` decides
    what may be recorded from the consents on the session, and `mark_session_held` refuses a capture that
    the plan forbids. Attending with the camera off is recorded as a chat attendance with no penalty.
24. **A lost session is replaced within seven days** (CF1). `schedule_replacement` refuses a later date
    and `session_replacement_overdue` drives the alert; the days are a setting.
25. **Support acknowledges a report within two working days, and the accused has no access** (CF12).
    `report_ack_overdue` counts working days; the RLS policy on `abuse_reports` hides the file from the
    accused and from everyone outside Support, the panel and the investigator.
26. **A staff case is investigated by a Programme Lead of another Domain** (CF12). `assign_investigator`
    refuses the accused and refuses a Lead whose Domain is the accused's.
27. **An upheld report reaches the pool.** `decide_report` calls `record_conduct_outcome`, which removes
    an instructor from the bench when a complaint is upheld, and `instructor_upheld_complaint` is the
    single question staffing and commissioning ask.
28. **A broken link is a job, and a take-down has two working days** (CF13). `job_link_checks` raises a
    task for a link still broken after seven days; `open_takedown` and `acknowledge_takedown` record the
    complaint, the removal and the outcome.

## 3. What the database refuses, with the error it returns

| Situation                                                             | Error             |
| --------------------------------------------------------------------- | ----------------- |
| A version submitted with no module, or a module with no lesson        | `23514`           |
| A recorded lesson without captions and a transcript (CF13)            | `23514`           |
| A required reading that is paywalled (D107)                           | `23514`           |
| Publication without the three approvals                               | `23514`           |
| Publication with a failing weak-computer test (D107)                  | `23514`           |
| A module or lesson added to a published version (D59)                 | `23514`           |
| An erratum that changes the assessment (D87)                          | `23514`           |
| Publishing a version whose level has fewer hours than the version     | `23514`           |
| A cross-listed course that depends on one family (D80)                | `23514`           |
| A build commissioned for an unqualified instructor (D89)              | `42501`           |
| A build commissioned out of run order (D104)                          | `23514`           |
| Work started without a budget, or without a contract                  | `23514`           |
| A scarcity premium above 50% (§9)                                     | `23514`           |
| An applicant below the pool's minimum standard (CF8)                  | `23514`           |
| An assignment to a run that is not approved (D96)                     | `23514`           |
| An assignment beyond the demand sheet (D96)                           | `23514`           |
| An assignment before onboarding (CF8)                                 | `23514`           |
| A backup who is not qualified for the course (D89)                    | `23514`           |
| One marker in two sections of one run (D89)                           | `23514`           |
| A fifth delivery, or a week over 12 hours (D89)                       | `23514`           |
| A confirmation more than 7 days before the run (D96)                  | `23514`           |
| A second live session inside seven days in light mode (D9)            | `23514`           |
| Overlapping live sessions for one instructor (D89)                    | `23514`           |
| Capturing a student without consent (D71)                             | `23514`           |
| A replacement session later than seven days (CF1)                     | `23514`           |
| A second mentor on one section                                        | `23514`           |
| A take-down acknowledgement without the role (CF13)                   | `42501`           |
| An investigator who is the accused, or of the accused's Domain (CF12) | `42501` / `23514` |

## 4. Running it

```bash
npx supabase start
npx supabase db reset         # migrations + the eight seed files
npx supabase test db          # 377 pgTAP assertions across 20 files

NEXT_PUBLIC_SUPABASE_URL=http://127.0.0.1:54321 \
NEXT_PUBLIC_SUPABASE_ANON_KEY=... \
  node_modules/.bin/next build   # in apps/staff
```

The learning seeds are registered in `supabase/config.toml` under `[db.seed] sql_paths`; a new seed
file that is not listed there is silently skipped, so add it there when it is created.

`supabase/tests/00_setup.sql` carries the fixtures D's tests need: `tests.mk_instructor` (a time-boxed
Instructor), `tests.mk_mentor`, `tests.mk_onboarded_instructor` (apply, vet, onboard and qualify) and
`tests.mk_onboarded_mentor`.

## 5. Deliberately left to later groups

- The student portal and its classroom pages (G). D exposes the functions the classroom calls and the
  staff screens the Academy uses; the student-facing pages belong with the portal.
- The money behind a build fee and the scarcity premium: invoices, receipts and the ledger (F). D emits
  `commission.payable` and records the approved amount.
- Results, marks and moderation (E). D reads nothing from E; a course's success is E's fact.
- The video pipeline, the transcript service and the recording store (G). D records the references and
  the consent, and holds the provider's delete date.
- Communications: the erratum notice, the announcement and the report letters (H). D emits the events
  and stores the announcement; H carries it.
