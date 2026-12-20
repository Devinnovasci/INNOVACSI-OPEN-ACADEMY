# Sub-Master Prompt A — Foundation: implementation record

Scope: the shared foundation every later group builds on. This record maps each A workstream to
the files that implement it and to the pgTAP assertion that proves it. The governing documents are
`00-Master-Prompt-v2_0.docx`, `00-Architecture-Pack-v1_0.docx` and
`Sub-Master-Prompt-A-Foundation.docx`; where they disagree, the Architecture Pack standards win.

## 1. What is in this change

| Workstream | Where | Proof |
| --- | --- | --- |
| A1 core schemas, enums, settings registry, audit log, outbox | `supabase/migrations/20261220100000…101100`, `supabase/seed/010_settings.sql` | `04_audit_settings_capacity_rls_test.sql` |
| A2 role registry, org-unit tree, profiles, RoleAssignment, scope functions | `…100100…`, `…100200…`, `…100500…` | `01_schema_scope_test.sql` |
| A3 staff second factor | `…100600…`, `packages/auth/src/factors.ts`, `apps/staff/app/enrol-factor` | `02_identity_factors_test.sql` |
| A4 student second factor, sessions, trusted devices, factor resets | `…100600…`, `apps/staff/app/recovery` | `02_identity_factors_test.sql` |
| A5 panels, recusal, delegation | `…100800…`, `apps/staff/app/governance` | `03_governance_test.sql` |
| A6 backups, acting cover, on-call, capacity triggers, jobs | `…100900…`, `…101000…`, `apps/staff/app/backups`, `apps/staff/app/capacity` | `03_governance_test.sql`, `04_audit_settings_capacity_rls_test.sql` |
| A7 staff panel shell | `apps/staff` | `pnpm --filter @innovasci/staff build` |
| A8 first Super Admin bootstrap | `packages/scripts-bootstrap-first-admin` | manual, see §4 |
| A9 audit log | `…100300…`, `apps/staff/app/audit` | `04_audit_settings_capacity_rls_test.sql` |
| A10 packages | `packages/schema-types`, `packages/config`, `packages/auth` | `typecheck` in CI |

## 2. Decisions the documents left open, and what was chosen

1. **One schema per bounded context.** `core`, `audit` and `ops` now, with `finance`, `learning`,
   `assessment`, `admissions`, `documents` and `comms` declared as future owners. Each later group
   gets its own schema and does not write into `core`.
2. **Scope is a tree walk.** `core.unit_within(ancestor, descendant)` walks `parent_id` upward and
   is `stable`, so it can back RLS policies. Every permission question is answered by
   `core.has_role(role, unit_type, unit_id, user)`; no code compares role names in the browser.
3. **Time-boxing is a check constraint, not a habit.** An Instructor, Mentor, Associate Moderator or
   Invigilator assignment without an end date is refused by the database (D25, D100). An active
   assignment cannot end in the past, except from a privileged migration or job session.
4. **Separation of duties is enforced on write.** Examination Officer, Finance Officer and Registrar
   cannot be held together, and the Data Protection Officer cannot hold any other role (D83, D90).
5. **Acting cover is a RoleAssignment row with `status = 'acting'` and `acting_for` set.** It may sit
   beside the holder's own active row, so the unique index applies to `status = 'active'` only. The
   assignment keeps `acting_for` when it expires, which is the record of whose role was covered.
6. **The privileged bypass reads the request role.** Inside a `SECURITY DEFINER` function
   `current_user` is the owner, so `core.is_privileged_context()` checks the JWT role instead. This
   bug was found by a test: before the fix, any signed-in person could call `assign_role`.
7. **Settings own their validation.** `core.settings.validation` holds `{min, max}` and
   `core.set_setting` refuses a value outside it, writes `core.settings_history`, emits
   `setting.changed` and writes the audit entry, all in one transaction.
8. **Audit partitions are created ahead of time.** A month that already holds rows in the default
   partition cannot be split off, so migrations create this month and the next two, and the job only
   creates future months.
9. **GoTrue owns `auth.mfa_factors` and `auth.sessions`.** They exist on a hosted project but not in
   the bare Postgres image, so every reference is guarded and the triggers are installed by
   `core.install_auth_factor_triggers()` once the table is present.
10. **The service role key lives in one place.** Only `supabase/functions/staff-invite` and the
    bootstrap command use it. The staff app calls the function; it never holds the key (S3).

## 3. What the database refuses, with the error it returns

| Situation | Error |
| --- | --- |
| Active staff account without a verified factor | `23514` (D18) |
| Student at `fee_cleared` or `full` without a factor | `23514` (D103) |
| Removing an active staff account's last factor | `23514` (D18) |
| Second active exam session | `23505` (CF4) |
| Instructor assignment without an end date | `23514` (D25) |
| Two of Examination Officer, Finance Officer, Registrar | `23514` (D90) |
| DPO holding another role | `23514` (D83) |
| Panel member recused from the case | `23514` (D79) |
| Expulsion decided by anyone but the Academic Director | `42501` (D79) |
| Delegating expulsion or programme approval | `23514` (D79) |
| Trusted device longer than 30 days | `23514` / `22023` (CF4) |
| Update or delete on `audit.log_table` | `42501` |
| Setting changed by a role that does not own it | `42501` |
| Setting outside its allowed range | `22023` |

## 4. Running it

```bash
pnpm install
npx supabase start            # local stack
npx supabase db reset         # migrations + seed
npx supabase test db          # 106 pgTAP assertions

# first administrator, once, with the service role key in the environment
SUPABASE_URL=... SUPABASE_SERVICE_ROLE_KEY=... BOOTSTRAP_EMAIL=you@example.com \
  pnpm bootstrap:first-admin

pnpm --filter @innovasci/staff dev   # staff panel on :3001
```

The bootstrap command refuses to run when a Super Admin assignment already exists, so it cannot be
used to mint a second one (D90 control 5). The account stays `invited` until a verified TOTP factor
exists; the database enforces that too.

## 5. Deliberately left to later groups

- The staff and student portals beyond the Foundation screens (J), and the runner that schedules
  `core.run_job` (K). The job registry, the runner function and the run log are here.
- Every capacity measure's *source*: A stores the trigger and evaluates it, but B to K supply the
  numbers through `core.run_job('capacity_snapshots', …)` or `core.evaluate_capacity`.
- Finance, learning, assessment, admissions, documents and comms schemas: declared, not created.
- Email delivery of invitations: the function returns the action link; K owns outbound email.
- `governance.scholarship_award_threshold_ngn` is seeded as `0`, meaning every award needs the
  Academic Director until the figure is confirmed. It is a setting, so confirming it needs no
  deployment.
