#!/usr/bin/env node
// SM-F guard: fees are data, payments are private, and money rules are enforced.
import { readFileSync } from 'node:fs';

const migration = [
  readFileSync('supabase/migrations/0011_finance.sql', 'utf8'),
  readFileSync('supabase/migrations/0013_finance_completion.sql', 'utf8'),
].join('\n');
const seed = readFileSync('supabase/seed/0008_finance.sql', 'utf8');

const requiredFunctions = [
  /CREATE OR REPLACE FUNCTION finance\.quote/,
  /CREATE OR REPLACE FUNCTION finance\.checkout/,
  /CREATE OR REPLACE FUNCTION finance\.process_payment_event/,
  /CREATE OR REPLACE FUNCTION finance\.paystack_poll/,
  /CREATE OR REPLACE FUNCTION finance\.create_fee_line/,
  /CREATE OR REPLACE FUNCTION finance\.execute_refund/,
  /CREATE OR REPLACE FUNCTION finance\.hold_fee/,
  /CREATE OR REPLACE FUNCTION finance\.build_payout_batch/,
  /CREATE OR REPLACE FUNCTION finance\.approve_payout_batch/,
  /CREATE OR REPLACE FUNCTION finance\.group_rate_pct/,
  /CREATE OR REPLACE FUNCTION finance\.create_sponsor_invoice/,
  /CREATE OR REPLACE FUNCTION finance\.create_payment_link/,
  /CREATE OR REPLACE FUNCTION finance\.checkout_payment_link/,
  /CREATE OR REPLACE FUNCTION finance\.submit_transfer_proof/,
  /CREATE OR REPLACE FUNCTION finance\.verify_transfer_proof/,
  /CREATE OR REPLACE FUNCTION finance\.safe_event_payload/,
  /CREATE OR REPLACE FUNCTION finance\.dpo_read_payment/,
  /CREATE OR REPLACE FUNCTION finance\.issue_repeat_invoice/,
];
const missingFunctions = requiredFunctions.filter((re) => !re.test(migration));

const requiredViews = [
  'api.report_finance_revenue_by_intake',
  'api.report_finance_repeat_revenue',
  'api.report_finance_refunds_by_basis',
  'api.report_finance_credits_outstanding',
  'api.report_finance_reconciliation_ageing',
  'api.report_finance_dispute_outcomes',
  'api.report_finance_scholarship_spend',
  'api.report_finance_run_cost',
  'api.report_finance_run_margin',
  'api.report_finance_payout_totals',
];
const missingViews = requiredViews.filter(
  (view) => !new RegExp(`CREATE OR REPLACE VIEW ${view.replaceAll('.', '\\.')}\\b`).test(migration)
);

const requiredTables = [
  'fee_lines', 'fx_rates', 'quotes', 'price_locks', 'invoices', 'payments',
  'payment_events', 'receipts', 'credit_notes', 'refunds', 'credits',
  'transfer_proofs', 'promo_codes', 'sponsor_invoices', 'payment_links',
  'scholarship_applications', 'awards',
  'rate_card', 'run_costs', 'payout_batches', 'payout_lines',
  'payout_statements', 'reconciliation_items',
];
const missingTables = requiredTables.filter((t) => !new RegExp(`CREATE TABLE (?:IF NOT EXISTS )?finance\\.${t}\\b`).test(migration));

const requiredSettings = [
  'finance.currency.base',
  'finance.currency.allowed',
  'finance.quote.expiry_hours',
  'finance.fee.change.approval_pct',
  'finance.refund.band.full_before_start_pct',
  'finance.refund.band.first_two_weeks_pct',
  'finance.refund.first_two_weeks_days',
  'finance.refund.execute_working_days',
  'finance.deadline.reminder_days',
  'finance.deadline.restrict_after_days',
  'finance.dispute.access_days',
  'finance.credit.expiry_months',
  'finance.repeat.fee_pct',
  'finance.scholarship.award_approval_minor',
  'finance.scholarship.intake_cap_pct',
  'finance.promotion.approval_pct',
  'finance.group.rate_5_min',
  'finance.group.rate_10_min',
  'finance.group.rate_5_9_pct',
  'finance.group.rate_10_plus_pct',
  'finance.light_mode_max_students',
  'finance.scarcity_premium_cap_pct',
  'finance.payout.require_final_results',
];
const missingSettings = requiredSettings.filter((key) => !seed.includes(`'${key}'`));

const problems = [];
if (missingFunctions.length) problems.push(...missingFunctions.map((re) => `missing ${re}`));
if (missingViews.length) problems.push(...missingViews.map((view) => `missing view ${view}`));
if (missingTables.length) problems.push(...missingTables.map((t) => `missing table finance.${t}`));
if (missingSettings.length) problems.push(...missingSettings.map((key) => `missing setting ${key}`));

if (!/ENABLE ROW LEVEL SECURITY/.test(migration)) problems.push('finance tables must enable RLS');
for (const table of requiredTables) {
  const pattern = new RegExp(`ALTER TABLE finance\\.${table} ENABLE ROW LEVEL SECURITY;`);
  if (!pattern.test(migration)) problems.push(`RLS is not enabled on finance.${table}`);
}

if (!/CREATE POLICY payments_finance_all/.test(migration)) problems.push('payments need a Finance-only policy');
if (!/CREATE POLICY payments_self_read/.test(migration)) problems.push('payments need a payer-only policy');
if (!/CREATE POLICY fee_lines_public_read/.test(migration)) problems.push('public fees need an anonymous read policy');
if (!/Only the gateway or the Finance Officer processes a payment event/.test(migration)) problems.push('payment events are not restricted to the gateway or Finance');
if (!/Only the Finance Officer confirms a payment/.test(migration)) problems.push('payment confirmation is not restricted to Finance');
if (!/Only the Finance Officer sets the exchange rate/.test(migration)) problems.push('a student can choose the exchange rate');
if (!/A sponsor seat covers only its accepted nominee/.test(migration)) problems.push('a sponsor seat can be used without a nomination');
if (!/A checkout is created only for your own quote/.test(migration)) problems.push('a checkout is not tied to the quote owner');
if (!/Only the Finance Officer verifies a transfer proof/.test(migration)) problems.push('transfer proof verification is not restricted to Finance');
if (!/due_by date NOT NULL/.test(migration)) problems.push('transfer proofs have no two-working-day deadline');
if (!/CREATE OR REPLACE FUNCTION finance\._issue_credit/.test(migration)) problems.push('the internal credit issuer is missing');
if (!/CREATE OR REPLACE FUNCTION finance\._on_invoice_paid/.test(migration)) problems.push('the internal paid-invoice handler is missing');
if (!/DISTINCT ON \(level, currency\)/.test(migration)) problems.push('public fees must show the latest version only');
if (!/CREATE OR REPLACE FUNCTION finance\.dpo_read_payment/.test(migration)) problems.push('the DPO logged read is missing');
if (!/DPO_READ_PAYMENT/.test(migration)) problems.push('the DPO read must be audited');
if (!/safe_event_payload\(p_payload\)/.test(migration)) problems.push('the raw gateway payload must be sanitised before storage');
if (/VALUES \(p_gateway, p_event_id, p_signature_ok, p_payload, now\(\)\)/.test(migration)) problems.push('raw gateway payload reaches payment_events');
if (!/amount_mismatch/.test(migration)) problems.push('a webhook amount mismatch is not rejected');
if (!/v_data := COALESCE\(p_payload -> 'data', p_payload\)/.test(migration)) problems.push('Paystack nested data payloads are not read');
if (!/v_fixed_usd/.test(migration)) problems.push('a fixed USD quote does not record its fixed-price flag');
if (!/finance\.repeat\.fee_pct/.test(migration)) problems.push('the repeat fee percentage is not applied');
if (!/'build_fee'/.test(migration)) problems.push('the course build fee is not in run costs');
if (!/CREATE OR REPLACE VIEW reporting\.finance_revenue_by_intake/.test(migration)) problems.push('the reporting finance views are missing');
if (!/GRANT SELECT ON api\.report_finance_revenue_by_intake TO authenticated/.test(migration)) problems.push('finance reports are not granted to staff');
if (!/The same person cannot prepare and approve a payout batch/.test(migration)) problems.push('payout maker-checker is missing');
if (!/platform\.gate_status\('L4'\)/.test(migration)) problems.push('payouts must be blocked before Gate L4');
if (!/A fee change over/.test(migration)) problems.push('fee change approval is missing');
if (!/v_applied := GREATEST\(v_band, v_country_min\)/.test(migration)) problems.push('refund band rules are missing');
if (!/p_basis IN \('postponement', 'consolidation', 'duplicate', 'dispute'\)/.test(migration)) problems.push('full refunds outside the band are missing');
if (!/IF v_scholarship \+ v_promo > v_base THEN/.test(migration)) problems.push('the combined discount cap is missing');
if (!/CREATE OR REPLACE VIEW api\.my_payments/.test(migration)) problems.push('the student payment view is missing');
if (!/CREATE OR REPLACE VIEW api\.public_fees/.test(migration)) problems.push('the public fee view is missing');
if (!/CREATE OR REPLACE VIEW api\.sponsor_results/.test(migration)) problems.push('the consent-gated sponsor result view is missing');
if (!/results_consent/.test(migration)) problems.push('sponsor results must be consent-gated');
if (!/price_difference/.test(migration)) problems.push('the student-move price difference credit is missing');
if (!/finance', 'payments', 'payer_id'/.test(migration)) problems.push('payments are not in the export registry');
if (!/finance', 'payout_statements', 'generated_at'/.test(migration)) problems.push('payout statements are not in the retention registry');

if (problems.length) {
  console.error('SM-F finance guard failed:');
  for (const p of problems) console.error(' - ' + p);
  process.exit(1);
}
console.log(`SM-F finance guard passed (${requiredTables.length} tables, ${requiredFunctions.length} functions, ${requiredViews.length} report views, ${requiredSettings.length} settings).`);
