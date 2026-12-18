#!/usr/bin/env node
// SM-H guard: one outbox pipeline, no bypass, and the required data settings.
import { readFileSync } from 'node:fs';

const migration = readFileSync('supabase/migrations/0010_communications_alumni.sql', 'utf8');
const seed = readFileSync('supabase/seed/0007_comms.sql', 'utf8');

const requiredFunctions = [
  /CREATE OR REPLACE FUNCTION comms\.dispatch_outbox/,
  /CREATE OR REPLACE FUNCTION comms\.resolve_recipient/,
  /CREATE OR REPLACE FUNCTION comms\.is_suppressed/,
  /CREATE OR REPLACE FUNCTION comms\.has_marketing_consent/,
  /CREATE OR REPLACE FUNCTION comms\.record_bounce/,
  /CREATE OR REPLACE FUNCTION comms\.unsubscribe/,
  /CREATE OR REPLACE FUNCTION alumni\.release_referral_credit/,
  /CREATE OR REPLACE FUNCTION support\.open_ticket/,
  /CREATE OR REPLACE FUNCTION support\.lookup_student/,
];
const missingFunctions = requiredFunctions.filter((re) => !re.test(migration));

const requiredSettings = [
  'comms.retry.max',
  'comms.sms.daily_cap',
  'comms.sms.supported_countries',
  'comms.marketing.unsubscribe_base_url',
  'alumni.referral.attribution_days',
  'alumni.referral.credit_minor',
  'alumni.referral.cap',
  'alumni.referral.expiry_months',
  'alumni.referral.refund_window_days',
  'support.sla.conduct_days',
  'support.sla.wellbeing_days',
  'reporting.min_cell',
];
const missingSettings = requiredSettings.filter((key) => !seed.includes(`'${key}'`));

const problems = [];
if (missingFunctions.length) problems.push(...missingFunctions.map((re) => `missing ${re}`));
if (missingSettings.length) problems.push(...missingSettings.map((key) => `missing setting ${key}`));
if (!/UNIQUE \(outbox_id, channel\)/.test(migration)) problems.push('messages must be unique per outbox event and channel');
if (!/CREATE TABLE (?:IF NOT EXISTS )?comms\.deliveries/.test(migration)) problems.push('delivery table is missing');
if (!/CREATE TABLE (?:IF NOT EXISTS )?comms\.dead_letters/.test(migration)) problems.push('dead-letter table is missing');
if (!/platform\.outbox/.test(migration) || !/idempotency_key/.test(migration)) problems.push('outbox idempotency is missing');
if (/CREATE OR REPLACE FUNCTION comms\.(send_email|send_sms)/.test(migration)) problems.push('a direct send function bypasses the outbox');
if (/net\.http_post/i.test(migration)) problems.push('the database must not call a mail or SMS provider directly');
if (!/CREATE OR REPLACE VIEW api\.my_notifications/.test(migration)) problems.push('the notification API view is missing');
if (!/CREATE OR REPLACE VIEW api\.public_pages/.test(migration)) problems.push('the public page API view is missing');
if (!/CREATE POLICY portfolio_items_partner_read/.test(migration)) problems.push('employer portfolio access is not row-gated');

if (problems.length) {
  console.error('SM-H communications guard failed:');
  for (const p of problems) console.error(' - ' + p);
  process.exit(1);
}
console.log('SM-H communications guard passed.');
