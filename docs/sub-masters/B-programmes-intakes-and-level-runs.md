# Sub-Master Prompt B — Programmes, intakes and level runs: implementation record

Scope: the catalogue, the intake calendar, the thirteen-week level run, the run approval list, the
consolidation round and the engagement signals. It builds on the Foundation (`core`, `audit`, `ops`)
and adds one schema, `catalogue`, which owns every table B introduces. The governing documents are
`00-Master-Prompt-v2_0.docx`, `00-Architecture-Pack-v1_0.docx` and
`Sub-Master-Prompt-B-Programmes-Intakes-and-Level-Runs.docx`; where they disagree, the Architecture
Pack standards win.

## 1. What is in this change

| Workstream | Where | Proof |
| --- | --- | --- |
| B1 Domains, families, programmes, levels, courses and their links | `supabase/migrations/20261220120000…120100`, `supabase/seed/040_catalogue.sql` | `05_catalogue_structure_test.sql` |
| B2 Intakes, cohorts, level runs, sections, student progress | `…120200`, `…120400` | `06_catalogue_intakes_runs_test.sql` |
| B3 The 13-week plan generator and the content-hours validator | `…120300` | `07_catalogue_plan_validator_test.sql` |
| B4 The cap of 30, seat order, the waitlist, repeater projection, delivery modes | `…120400` | `08_catalogue_capacity_test.sql` |
| B5 Run approval list, consolidation round, the nearest-family map, move offers | `…120500`, `supabase/seed/040_catalogue.sql` | `09_catalogue_consolidation_test.sql` |
| B6 Activation, continuity, the intake calendar and the ICS feed | `…120600` | `10_catalogue_activation_calendar_test.sql` |
| B7 Engagement weeks and at-risk alerts | `…120700` | `10_catalogue_activation_calendar_test.sql` |
| B8 Row level security over every catalogue table | `…120800` | all six catalogue test files |
| Figures as data | `supabase/seed/050_catalogue_settings.sql` | `core.settings` rows, read by `core.get_setting_int` |
| Staff screens | `apps/staff/app/programmes`, `apps/staff/app/intakes`, `apps/staff/app/run-list` | `next build` |

The catalogue seed holds the architect's scheme: 3 Domains, 33 programme families, 99 levels (three
per family), the Annex A map (three ranked receiving families per family, with a relationship note)
and the plan template that sums to the 120-hour level.

## 2. Decisions the documents left open, and what was chosen

1. **One schema, `catalogue`.** B owns every table it introduces and does not write into `core`,
   `audit` or `ops`. It calls `audit.log`, `core.emit_event`, `core.create_task` and
   `core.get_setting_int`; it never duplicates them.
2. **A course is one record, attached to many levels.** A shared course is cross-listed by
   `catalogue.course_levels` (D80), so the hours and the version live in one place. The version
   increments only when the title or the hours change.
3. **Levels are a code, not a number.** `beginner`, `intermediate`, `advanced` is an enum, and
   `level_ordinal` fixes the order, so "Advanced is the third level" (D20) cannot drift.
4. **Dates are derived, never stored twice.** `intake_derived_dates` computes applications open,
   the consolidation decision and admission close from `start_monday` and three settings. A run's
   `ends_on`, `results_on` and `publish_by` are computed the same way (13 weeks, results on the
   Friday of week 13, content published six weeks before the start).
5. **A run starts on a Monday, and a level run is thirteen weeks.** `create_level_run` moves a
   given date to the next working day and then to the Monday, so a run can never straddle a weekend.
6. **Attempts are counted, not assumed.** `assert_level_allowed` reads the student's own history:
   attempt two needs a failed attempt one, and a second failure ends the programme (D31). A repeat
   of Beginner is attempt two, not a fresh start.
7. **Direct entry is April only, Intermediate only, and the Beginner level is stored as exempt**
   (D10, D46). The exemption row is written by `enrol_student`, so no report has to special-case a
   direct entrant.
8. **The cap is 30, and the seat order is data.** `seat_rank` orders progressors, repeaters, direct
   entrants, new applicants and consolidated students (D47). A withdrawn place promotes the first
   waitlisted student inside the same statement.
9. **A repeater earns half a place.** `new_beginner_places` subtracts half of the projected repeaters
   from the cap (D81), so a family plans its next intake without over-recruiting.
10. **Consolidation reads the map, and the map carries a note.** `nearest_family_map` holds three
    ranked families per family; `start_consolidation_round` moves a small new Beginner run only to a
    family whose own run leaves it between ten and thirty committed students. An offer is never sent
    without a relationship note (D94).
11. **Silence is a deferral.** `resolve_move_offers` answers an expired offer with `defer`: the fee is
    held and the student is not moved. A move is never assumed.
12. **A run that carries admitted students is never removed for being small** (D76). Small continuity
    runs are delivered in reduced mode; the only forbidden outcome is cancellation.
13. **Activation needs three facts at once**: an approved run list, at least one paid student and a
    published first level (D74, D75, D95). None of them is a checkbox a role can override.
14. **The calendar is generated from the intake**, not typed by hand, and every publication carries a
    new version and a reference (`ISOA-CAL-…-v2`).
15. **Engagement is a rule, not an opinion.** Watching 80% of the recordings is engagement; two
    unengaged weeks raise the mentor alert and a task; the alert is raised once, not weekly (§8, D41).

## 3. What the database refuses, with the error it returns

| Situation | Error |
| --- | --- |
| An intake that does not start on a Monday | `23514` |
| A direct-entry intake outside April | `23514` |
| A second cohort for the same programme in the same intake | `23505` |
| A level run starting on another weekday (it is moved instead) | none, it moves |
| Intermediate before Beginner, or Advanced before Intermediate | `23514` |
| A third attempt at one level | `23514` |
| Direct entry at Beginner | `23514` |
| A family with an open cohort phased out | `23514` |
| A family status changed by anyone but the Super Admin or the Programme Lead | `42501` |
| A course over 50 hours | `23514` |
| A level published with hours that fail the validator | `23514` |
| A second section without both approvals | `42501` |
| A run activated before the list is approved | `23514` |
| A run activated with no paid student | `23514` |
| A run activated with an unpublished first level | `23514` |
| A run that carries admitted students removed from the list for being small | `23514` |
| A move offer answered by anyone but the student or the Registrar | `42501` |
| A plan generated by a role that does not own it | `42501` |

## 4. Running it

```bash
npx supabase start
npx supabase db reset         # migrations + the five seed files
npx supabase test db          # 217 pgTAP assertions across 11 files

NEXT_PUBLIC_SUPABASE_URL=http://127.0.0.1:54321 \
NEXT_PUBLIC_SUPABASE_ANON_KEY=... \
  node_modules/.bin/next build   # in apps/staff
```

The catalogue seed is registered in `supabase/config.toml` under `[db.seed] sql_paths`; a new seed
file that is not listed there is silently skipped, so add it there when it is created.

## 5. Deliberately left to later groups

- Course authoring, lessons and the material itself (D). B records the course, its hours and its
  version, and gates a run on the level being published.
- Applications, offers and admissions decisions (C). B records the seat and its class; C decides who
  is admitted and tells B through `catalogue.assign_seat`.
- Results, moderation and transcripts (E). B stores the progress row and the result; E owns the
  assessment record behind it.
- Fees and the money behind a move offer (F). B holds the answer and the deadline; the fee stays with
  F.
- The documents the calendar points to (G) and the communications that carry the relationship note
  (H). B emits `student.move_answered` for them to apply.
