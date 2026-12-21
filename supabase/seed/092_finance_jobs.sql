-- Jobs registered by group F (Pack S7). Group K owns the runner and the schedule.

insert into ops.jobs (name, owner_group, schedule, description)
values
  ('finance_gateway_poll', 'F', 'every 15 minutes', 'Recover a missed gateway event by polling the provider (CF7).'),
  ('finance_reconcile_daily', 'F', 'daily 01:00 UTC', 'Reconcile the ledger against the settlement report and open a case for each mismatch (CF7).'),
  ('finance_invoice_reminders', 'F', 'daily 06:00 UTC', 'Send invoice reminders 7, 3 and 1 days before the due date (D12).'),
  ('finance_access_restriction', 'F', 'daily 06:15 UTC', 'Report invoices 3 days past due with no payment awaiting confirmation (D12).'),
  ('finance_credit_expiry', 'F', 'daily 02:00 UTC', 'Expire credits past their issue window (D77).'),
  ('finance_referral_release', 'F', 'daily 02:15 UTC', 'Release a referral credit once enrolment, payment and the refund window are done (D77).'),
  ('finance_scholarship_budget', 'F', 'daily 07:00 UTC', 'Report an intake whose scholarship awards exceed the budget cap (D36).'),
  ('finance_payables_due', 'F', 'daily 07:15 UTC', 'Report payables due after the final result date and build fees overdue at 12 months (D13, D88).'),
  ('finance_margin_report', 'F', 'daily 07:30 UTC', 'Refresh the per-run revenue, direct cost and margin (D74).'),
  ('finance_accounting_export', 'F', 'monthly 03:00 UTC', 'Export the previous month of the ledger for the accounting system (CF22).')
on conflict (name) do nothing;
