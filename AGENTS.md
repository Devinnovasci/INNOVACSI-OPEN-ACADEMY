# InnovaSci Open Academy — Agent Notes

## Stack

- pnpm monorepo: Next.js apps under `apps/`, shared packages under `packages/`.
- Supabase (Postgres 17, Auth, Edge Functions) + Vercel.
- Database schemas: `core`, `org`, `academic`, `platform`, `delivery`, `assessment`. The exposed API schema is `api` only.

## Database

- Migrations: `supabase/migrations/0001_core_foundation.sql` through `0019_intermediate_direct_entry.sql`. SM-D lives in `0007_learning_delivery.sql`; SM-E lives in `0008_assessment.sql`; SM-G lives in `0009_credentials_documents.sql`; SM-H lives in `0010_communications_alumni.sql`; SM-F lives in `0011_finance.sql` and `0013_finance_completion.sql`; Addendum 1 (notice banner) lives in `0012_notice_banner.sql`; the staff notice desk read model lives in `0014_staff_notice_admin.sql`; the public website read model and approved data keys live in `0015_public_pages.sql`; the service-role read views live in `0016_api_service_reads.sql`; staff management and first-login onboarding live in `0017_staff_management.sql` and `0018_staff_management_fix.sql`; the opt-in direct-entry level lock lives in `0019_intermediate_direct_entry.sql`.
- Seed: `supabase/seed/seed.sql` (synthetic founder and settings), then `supabase/seed/0002_catalogue.sql` (3 domains, 33 families, 99 levels, intakes, 13-week calendar, nearest-family map), `supabase/seed/0003_admissions.sql` (admissions thresholds and public webinars), `supabase/seed/0004_delivery.sql` (delivery settings and the load-test record), `supabase/seed/0005_assessment.sql` (assessment settings), `supabase/seed/0006_credentials.sql` (signatories, stamps, templates), `supabase/seed/0007_comms.sql` (notification templates, comms settings, KPI targets, data keys, wellbeing resources), `supabase/seed/0008_finance.sql` (fee schedule, FX, rate card, gateway and scholarship catalogue), `supabase/seed/0009_notices.sql` (notice components, protected periods, wording templates, page map and feature flags), and `supabase/seed/0010_public_pages.sql` (the nine public pages, their approved data blocks, entry requirements and contact settings). The founder email and legal name are set by `v_email`/`v_legal_name` in the `seed.sql` bootstrap block and stored as `platform.settings` keys `super_admin.email`/`super_admin.legal_name`; the bootstrap guide is `docs/runbooks/super-admin-bootstrap.md`.
- `supabase/config.toml` sets `[db.seed].sql_paths`; `npx supabase db reset` applies all ten seed files.
- Audit triggers call `core.audit()` with `auth.uid()`. Seed scripts that insert audited rows must set `request.jwt.claim.sub` and `request.jwt.claim.role` transaction-locally.
- pgTAP suites live in `supabase/tests/pgtap/`; run with `npx supabase db test` or `psql -f` against a seeded database. `06_delivery_test.sql` covers SM-D, `07_assessment_test.sql` covers SM-E, `08_credentials_test.sql` covers SM-G, `09_communications_test.sql` covers SM-H, and `10_finance_test.sql` covers SM-F, `11_notice_banner_test.sql` covers Addendum 1, and `12_staff_notice_admin_test.sql` covers the staff notice desk, and `13_public_pages_test.sql` covers the public website read model, and `14_staff_management_test.sql` covers staff creation, invite, outbox and activation, and `15_intermediate_direct_entry_test.sql` covers the opt-in direct-entry level lock.

## Guards

- `node scripts/check-secrets.mjs` — secret scan.
- `node scripts/check-rls.mjs` — every table has RLS; every function has `SET search_path`.
- `node scripts/check-migration-safety.mjs` — destructive migrations need `-- approved: reason`.
- `node scripts/check-export-registry.mjs` — personal-data tables are in `platform.export_registry`.
- `node scripts/check-consent-purposes.mjs`, `check-retention-registry.mjs`, `check-freeze.mjs`.
- `node scripts/check-admissions.mjs` — SM-C tables are row-gated, the browser surface is `api` only, and admissions thresholds are seeded.
- `node scripts/check-credentials.mjs` — SM-G documents verify by reference only, never by name, and no private key is stored.
- `node scripts/check-comms.mjs` — every email and SMS goes through `platform.outbox`; no group sends directly.
- `node scripts/check-notices.mjs` — Addendum 1 notices are data-driven, row-gated, audited, capped, text-only and read only through `api`; the staff notice desk calls only `api.notice_admin_*` and never reads notice tables.
- `node scripts/check-finance.mjs` — SM-F fees are data, payments are Finance-only, card data is never stored, sponsor links and transfer proofs are capability-checked, refunds and payouts are gated, repeat fees and build fees are present, and the SM-H finance reports exist.
- `node scripts/check-finance-concurrency.mjs` — 16 concurrent database sessions get unique, gap-free finance numbers.
- `node scripts/check-public-pages.mjs` — every public link resolves and every public page renders only approved `content.data_keys` values.
- `node scripts/check-domains.mjs` — deployable source does not depend on the retired custom domain.
- After changing migrations: `node scripts/check-drift.mjs --update`.
- Migrations and seeds must stay re-runnable: `CREATE TYPE` is guarded with an `EXCEPTION WHEN duplicate_object` block, tables/indexes/columns use `IF NOT EXISTS`, triggers and policies are dropped before they are created, and seed inserts use `ON CONFLICT` or a `WHERE NOT EXISTS` guard. Run the full migration set and then the seed set twice before shipping a change.

## Rules that shape the code

- Every threshold, fee, cap and date offset is a `platform.settings` value.
- The direct-entry level lock is opt-in per `academic.level_runs.enforce_entry_level`; when true, applications and decisions must be `kind = 'direct_entry'` and `entry_level = level_runs.level`. Existing runs default false and keep their behaviour.
- The first SuperAdmin is seeded from the `v_email`/`v_legal_name` values in the `seed.sql` bootstrap block (stored as `platform.settings` keys `super_admin.email`/`super_admin.legal_name`); the Team page (`/staff/team`) is for subsequent staff. Staff creation goes through `api.create_staff_account` → `core.create_staff_account`, and the invite is queued in `platform.outbox`; onboarding activates the account only after TOTP and WebAuthn are verified.
- Staff authorisation goes through `core.has_role()` and `core.in_scope()`; RLS is the row gate.
- No student is moved without a recorded answer; silence defers with the fee held.
- A run is activated only from the approved run list, with published content and at least one paid student.
- Student and staff exports read only `platform.export_registry` tables.
- Every email and SMS is queued in `platform.outbox` and dispatched once by `comms.dispatch_outbox()`; critical alerts use email plus SMS, or email plus in-portal when SMS is unavailable.
- Marketing needs a marketing consent and an unsubscribe link; legal and run-status messages ignore a marketing unsubscribe but never a hard bounce.
- A referral credit is released only after the first payment clears the refund window, with a cap and a twelve-month expiry.
- Public pages that render fees, dates or catalogue data refuse editorial blocks; those values come only from the approved `content.data_keys` list.
- Every fee is a versioned `finance.fee_lines` row; a change over 20% needs the Academic Director, and no change alters an existing invoice or price lock.
- A quote freezes the fee, FX rate and discounts for 24 hours; the charge is in NGN or USD only, and the amount charged equals the amount quoted.
- Paystack is the gateway adapter: the browser never sees the secret key, card data is never stored, and every webhook is signature-checked, idempotent and followed by a 15-minute poll.
- Refunds pay the longer of the Academy band and the buyer-country minimum; postponement, consolidation, duplicate and dispute refunds pay 100% within ten working days.
- A student who moves to a cheaper family never pays more; the difference becomes a credit.
- Payouts need final results, Gate L4, a separate preparer and approver, and a statement for every line.
- Notices are data: components, lead times, protected periods, wording, the page map and the poll interval are rows. The public feed is capped, text-only, checksummed and served through `api`; the strip is a labelled non-modal region and never blocks a page.
- A notice goes through two-person approval, writes `core.audit()` in the same transaction, and queues `service_notice` in `platform.outbox`; it never sends on its own.
- An app with a `basePath` redirects `/` to that basePath, so standalone deployments do not 404 at the domain root.
- Every public page is data-rendered: the nine www routes read `api.public_page_blocks`, and each block names an approved `content.data_keys` value. A page that shows fees, dates or catalogue data refuses editorial copy.
- The deployment origin comes from `getSiteUrl()`: `NEXT_PUBLIC_APP_URL`, then `VERCEL_PROJECT_PRODUCTION_URL`, then `VERCEL_URL`. No custom domain is hard-coded; DNS delegation follows `docs/runbooks/deployment-domains.md`.
- In the combined Vercel project, every service needs both `/app` and `/app/(.*)` rewrites; the `(.*)` form alone does not match the bare base path, so the app root 404s.
- The staff notice desk signs in with Supabase Auth, requires AAL2 and an active staff account, and shows creation only to a System Admin. Approval needs a different person; publishing and every state change are rechecked by the database.
- A repeat of a failed level pays `finance.repeat.fee_pct` of the level fee; a `provisional_prepay` credit is applied to the repeat invoice.
- The course build fee is paid once, to the course owner, on the first completed run of a course.
- Paystack sends `charge.success` with a nested `data` object; the adapter must read it, reject amount or currency mismatches, and store only sanitised fields.
- SM-H reads finance through the `api.report_finance_*` views. The views are `security_invoker`, so RLS remains the row gate.
- The SM-F architecture and acceptance traceability live in `docs/architecture/sm-f-finance.md`; operations follow `docs/runbooks/finance.md`.
