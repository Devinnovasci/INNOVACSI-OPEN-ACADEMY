#!/usr/bin/env node
// Addendum 1 guard: the notice banner is data-driven, row-gated and outage-proof.
import { readFileSync, existsSync } from 'node:fs';

const migrationPath = 'supabase/migrations/0012_notice_banner.sql';
const adminMigrationPath = 'supabase/migrations/0014_staff_notice_admin.sql';
const seedPath = 'supabase/seed/0009_notices.sql';
const uiPath = 'packages/ui/src/components/notice/NoticeStrip.tsx';
const utilsPath = 'packages/ui/src/components/notice/noticeUtils.ts';

if (
  !existsSync(migrationPath) ||
  !existsSync(adminMigrationPath) ||
  !existsSync(seedPath) ||
  !existsSync(uiPath) ||
  !existsSync(utilsPath)
) {
  console.error('Addendum 1 notice guard failed: migration, seed or UI component is missing.');
  process.exit(1);
}

const migration = readFileSync(migrationPath, 'utf8');
const adminMigration = readFileSync(adminMigrationPath, 'utf8');
const seed = readFileSync(seedPath, 'utf8');
const ui = readFileSync(uiPath, 'utf8');
const utils = readFileSync(utilsPath, 'utf8');
const problems = [];

const requiredFunctions = [
  'notice.create_window',
  'notice.guard_window',
  'notice.window_conflicts',
  'notice.create_notice',
  'notice.submit_notice',
  'notice.approve_notice',
  'notice.reject_notice',
  'notice.publish_notice',
  'notice.resolve_notice',
  'notice.dismiss',
  'notice.my_notices',
  'notice.public_feed',
  'notice.publish_snapshot',
  'notice.verify_snapshot',
  'notice.apply_phase_transitions',
  'notice.jobs_in_window',
  'notice.complete_window',
  'notice.raise_deadline_tasks',
  'notice.create_from_alert',
  'notice.override_rule',
  'notice.audience_user_ids',
  'notice.audience_preview',
  'notice.enqueue_reminders',
  'notice.link_incident',
  'notice.component_for_path',
  'notice.purge_notices',
];
for (const fn of requiredFunctions) {
  if (!migration.includes(`FUNCTION ${fn}(`)) problems.push(`missing function ${fn}`);
}

const tables = [
  'components',
  'protected_period_rules',
  'windows',
  'window_components',
  'notices',
  'audiences',
  'notice_components',
  'notice_slots',
  'updates',
  'overrides',
  'dismissals',
  'templates',
  'scheduled_jobs',
  'window_jobs',
  'deadline_impacts',
  'snapshots',
];
for (const table of tables) {
  if (!new RegExp(`CREATE TABLE (?:IF NOT EXISTS )?notice\\.${table}\\s*\\(`).test(migration)) {
    problems.push(`missing table notice.${table}`);
  } else if (!migration.includes(`ALTER TABLE notice.${table} ENABLE ROW LEVEL SECURITY;`)) {
    problems.push(`notice.${table} does not enable row level security`);
  }
}

// NF4: the guard reads through the owning group's interface, never its tables.
const guard = migration.match(/CREATE OR REPLACE FUNCTION notice\.window_conflicts[\s\S]*?\n\$\$;/)?.[0] ?? '';
if (!guard) problems.push('notice.window_conflicts is missing');
for (const fn of [
  'delivery.protected_sessions',
  'assessment.protected_slots',
  'finance.protected_invoice_days',
  'admissions.protected_offers',
  'academic.protected_run_dates',
  'platform.release_allowed',
]) {
  if (!guard.includes(fn)) problems.push(`the guard does not call ${fn}`);
}
for (const raw of [
  'delivery.live_sessions',
  'assessment.assessment_slots',
  'finance.invoices',
  'admissions.offers',
  'academic.level_runs',
]) {
  if (guard.includes(raw)) problems.push(`the guard reads ${raw} directly instead of its interface`);
}
if (!/unavailable_sources/.test(guard)) problems.push('the guard does not fail closed on an unknown source');

// NF3: the component list is data, and Virtual Library / Labs are not components.
const components = [
  'public_site',
  'applicant_portal',
  'student_portal',
  'live_sessions',
  'tests_and_exams',
  'course_content_video',
  'payments',
  'documents_verification',
  'staff_portal',
  'email_sms',
  'payment_gateway',
  'video_stream',
  'conferencing',
];
for (const code of components) {
  if (!seed.includes(`('${code}',`)) problems.push(`component ${code} is not seeded`);
}
if (/virtual_library|virtual_labs/.test(seed.split('INSERT INTO notice.components')[1]?.split('ON CONFLICT')[0] ?? '')) {
  problems.push('Virtual Library or Virtual Labs is offered as a component');
}
if (!/notice\.enabled[\s\S]{0,120}'production', false/.test(seed)) {
  problems.push('the notice feature flag must be off in production');
}
if (!/notice\.page_map/.test(seed)) problems.push('the page-to-component map is not seeded');
if (!/notice\.lead_time_hours\.planned_maintenance/.test(seed)) {
  problems.push('the planned lead time is not seeded');
}
if ((seed.match(/'[a-z_]+', '(block|require_approval)',/g) || []).length < 12) {
  problems.push('the protected-period rules are not seeded as data');
}
for (const code of ['planned_maintenance', 'disruption', 'service_change', 'resolved', 'assessment_incident']) {
  if (!seed.includes(`('${code}',`)) problems.push(`wording template ${code} is not seeded`);
}

// NF2 / NF6.6: service_notice exists and the template is approved.
if (!/ADD VALUE IF NOT EXISTS 'service_notice'/.test(migration)) problems.push('the service_notice message class is missing');
if (!/'service_notice'/.test(seed)) problems.push('the service_notice template is not seeded');

// NF6: public surface is api only, the snapshot is readable, the table is not.
if (!/GRANT SELECT ON api\.public_notice_feed TO anon/.test(migration)) problems.push('the public feed is not granted to anon');
if (/GRANT[^;]*ON notice\.notices[^;]*TO anon/i.test(migration)) problems.push('notice.notices is granted to anon');
if (!/CREATE OR REPLACE VIEW api\.public_notice_feed/.test(migration)) problems.push('api.public_notice_feed is missing');
if (!/CREATE OR REPLACE FUNCTION api\.my_notices/.test(migration)) problems.push('api.my_notices is missing');
if (!/CREATE OR REPLACE VIEW api\.notice_snapshots/.test(migration)) problems.push('api.notice_snapshots is missing');
if (!/platform\.export_registry[\s\S]{0,200}'notice', 'dismissals', 'user_id'/.test(migration)) {
  problems.push('notice.dismissals is not in platform.export_registry');
}

// NF6.7 / NF6.8: the feed is capped, text only, and checked in the browser.
if (!/LIMIT platform\.setting_int\('notice\.feed_max'/.test(migration)) problems.push('the public feed is not capped');
if (!/octet_length\(v_notices::text\) > 10240/.test(migration)) problems.push('the feed does not enforce the 10 KB limit');
if (/image_url|image_data|base64/.test(migration)) problems.push('the feed may carry image data');
if (!/verifyFeed/.test(ui)) problems.push('the browser does not verify the feed checksum');
if (!/sha256Hex/.test(utils)) problems.push('the checksum helper is missing');
if (!/aria-live/.test(ui)) problems.push('the strip is not announced with aria-live');
if (/role="alert"/.test(ui)) problems.push('the strip must not use role="alert"');
if (/role="dialog"|aria-modal/.test(ui)) problems.push('the strip must not be a modal');
if (!/signedIn \? LOCAL_DISMISS_KEY : SESSION_DISMISS_KEY/.test(ui)) {
  problems.push('anonymous dismissal must use session storage');
}

// Every portal layout carries the strip with its component.
for (const [app, component] of [
  ['www', 'public_site'],
  ['apply', 'applicant_portal'],
  ['learn', 'student_portal'],
  ['staff', 'staff_portal'],
  ['verify', 'documents_verification'],
]) {
  const layout = readFileSync(`apps/${app}/src/app/layout.tsx`, 'utf8');
  if (!new RegExp(`<NoticeStrip portal="${app}" component="${component}"`).test(layout)) {
    problems.push(`the ${app} layout does not render the strip for ${component}`);
  }
}
if (!existsSync('apps/www/public/maintenance.html')) problems.push('the static maintenance page is missing');
if (!existsSync('apps/www/src/app/signin/page.tsx')) problems.push('the sign-in page is missing');

// The staff notice desk reads only api functions and never the tables.
for (const path of [
  'apps/staff/src/app/notices/page.tsx',
  'apps/staff/src/app/notices/NoticeAdminClient.tsx',
  'apps/staff/src/app/signin/page.tsx',
  'apps/staff/src/lib/noticeAdmin.ts',
]) {
  if (!existsSync(path)) problems.push(`the staff notice desk file is missing: ${path}`);
}
const staffDesk = existsSync('apps/staff/src/app/notices/NoticeAdminClient.tsx')
  ? readFileSync('apps/staff/src/app/notices/NoticeAdminClient.tsx', 'utf8')
  : '';
for (const fn of [
  'notice_admin_context',
  'notice_admin_list',
  'notice_create_window',
  'notice_create_notice',
  'notice_submit',
  'notice_approve',
  'notice_reject',
  'notice_publish',
  'notice_add_update',
  'notice_resolve',
  'notice_cancel',
  'notice_mark_emergency',
  'notice_admin_audience_preview',
  'notice_clear_breach_wording',
  'notice_approve_breach_wording',
]) {
  if (!staffDesk.includes(`'${fn}'`)) problems.push(`the staff notice desk does not call ${fn}`);
}
if (/from\('notice\./.test(staffDesk) || /service_role/i.test(staffDesk)) {
  problems.push('the staff notice desk reads notice tables or holds a service key');
}
for (const fn of [
  'notice.require_admin_reader',
  'api.notice_admin_context',
  'api.notice_admin_list',
  'api.notice_admin_audience_preview',
  'api.notice_clear_breach_wording',
  'api.notice_approve_breach_wording',
]) {
  if (!adminMigration.includes(`FUNCTION ${fn}`)) {
    problems.push(`the staff admin migration is missing ${fn}`);
  }
}
if (!adminMigration.includes("'staff_portal'")) problems.push('the staff portal component is not seeded');
if (!seed.includes('notice.admin_list_max')) problems.push('the notice admin list cap is not in settings');

// The browser must never read the notice tables directly.
if (/rest\/v1\/notice\./.test(ui) || /from\('notice\./.test(ui)) problems.push('the browser reads notice tables directly');

if (problems.length) {
  console.error('Addendum 1 notice guard failed:');
  for (const problem of problems) console.error(' - ' + problem);
  process.exit(1);
}
console.log('Addendum 1 notice guard passed.');
