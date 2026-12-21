-- F: Row Level Security on every finance table, default deny (Pack S3).
-- Money is read by Finance, the Academic Director and the Registrar; a student sees only their own.

create or replace function finance.is_money_staff(p_user uuid default core.current_actor())
returns boolean
language sql
stable
security definer
set search_path = core, pg_temp
as $$
  select core.has_any_role(array['FinanceOfficer', 'SuperAdmin']::core.role_type[], null, null, p_user);
$$;

create or replace function finance.is_money_reader(p_user uuid default core.current_actor())
returns boolean
language sql
stable
security definer
set search_path = core, pg_temp
as $$
  select core.has_any_role(array['FinanceOfficer', 'AcademicDirector', 'Registrar', 'AdmissionOfficer',
                                 'SuperAdmin']::core.role_type[], null, null, p_user);
$$;

create or replace function finance.owns_invoice(p_invoice uuid, p_user uuid default core.current_actor())
returns boolean
language sql
stable
security definer
set search_path = finance, pg_temp
as $$
  select exists (select 1 from finance.invoices i where i.id = p_invoice and i.student_id = p_user);
$$;

create or replace function finance.is_sponsor_contact(p_sponsor uuid, p_user uuid default core.current_actor())
returns boolean
language sql
stable
security definer
set search_path = admissions, pg_temp
as $$
  select exists (select 1 from admissions.sponsor_accounts s
                  where s.id = p_sponsor and s.contact_user = p_user);
$$;

alter table finance.exchange_rates enable row level security;
alter table finance.country_rules enable row level security;
alter table finance.fee_lines enable row level security;
alter table finance.price_locks enable row level security;
alter table finance.terms_acceptances enable row level security;
alter table finance.invoices enable row level security;
alter table finance.invoice_lines enable row level security;
alter table finance.receipts enable row level security;
alter table finance.credit_notes enable row level security;
alter table finance.payments enable row level security;
alter table finance.gateway_events enable row level security;
alter table finance.manual_proofs enable row level security;
alter table finance.disputes enable row level security;
alter table finance.gateway_settlements enable row level security;
alter table finance.reconciliation_cases enable row level security;
alter table finance.number_sequences enable row level security;
alter table finance.refunds enable row level security;
alter table finance.credits enable row level security;
alter table finance.deferments enable row level security;
alter table finance.repeat_fees enable row level security;
alter table finance.scholarships enable row level security;
alter table finance.scholarship_reviews enable row level security;
alter table finance.promotions enable row level security;
alter table finance.promotion_uses enable row level security;
alter table finance.sponsor_funds enable row level security;
alter table finance.referrals enable row level security;
alter table finance.rate_cards enable row level security;
alter table finance.retainers enable row level security;
alter table finance.contracts enable row level security;
alter table finance.payables enable row level security;
alter table finance.payout_batches enable row level security;
alter table finance.cost_register enable row level security;
alter table finance.run_costs enable row level security;
alter table finance.accounting_exports enable row level security;

-- The public schedule and the country rules are readable by anyone (D78, D82).
drop policy if exists fee_lines_public on finance.fee_lines;
create policy fee_lines_public on finance.fee_lines for select to anon, authenticated
  using (effective_from <= current_date);

drop policy if exists country_rules_public on finance.country_rules;
create policy country_rules_public on finance.country_rules for select to anon, authenticated
  using (true);

drop policy if exists fee_lines_staff on finance.fee_lines;
create policy fee_lines_staff on finance.fee_lines for all to authenticated
  using (finance.is_money_reader()) with check (finance.is_money_staff());

drop policy if exists exchange_rates_staff on finance.exchange_rates;
create policy exchange_rates_staff on finance.exchange_rates for all to authenticated
  using (finance.is_money_reader()) with check (finance.is_money_staff());

drop policy if exists price_locks_staff on finance.price_locks;
create policy price_locks_staff on finance.price_locks for select to authenticated
  using (finance.is_money_reader());

drop policy if exists terms_self on finance.terms_acceptances;
create policy terms_self on finance.terms_acceptances for select to authenticated
  using (user_id = core.current_actor() or finance.is_money_reader());

drop policy if exists terms_insert_self on finance.terms_acceptances;
create policy terms_insert_self on finance.terms_acceptances for insert to authenticated
  with check (user_id = core.current_actor());

drop policy if exists invoices_reader on finance.invoices;
create policy invoices_reader on finance.invoices for select to authenticated
  using (finance.is_money_reader() or student_id = core.current_actor()
         or (sponsor_id is not null and finance.is_sponsor_contact(sponsor_id)));

drop policy if exists invoices_write on finance.invoices;
create policy invoices_write on finance.invoices for all to authenticated
  using (finance.is_money_staff()) with check (finance.is_money_staff());

drop policy if exists invoice_lines_reader on finance.invoice_lines;
create policy invoice_lines_reader on finance.invoice_lines for select to authenticated
  using (finance.is_money_reader() or finance.owns_invoice(invoice_id));

drop policy if exists invoice_lines_write on finance.invoice_lines;
create policy invoice_lines_write on finance.invoice_lines for all to authenticated
  using (finance.is_money_staff()) with check (finance.is_money_staff());

drop policy if exists receipts_reader on finance.receipts;
create policy receipts_reader on finance.receipts for select to authenticated
  using (finance.is_money_reader() or exists (
    select 1 from finance.payments p where p.id = finance.receipts.payment_id
      and finance.owns_invoice(p.invoice_id)));

drop policy if exists credit_notes_reader on finance.credit_notes;
create policy credit_notes_reader on finance.credit_notes for select to authenticated
  using (finance.is_money_reader() or finance.owns_invoice(invoice_id));

drop policy if exists payments_reader on finance.payments;
create policy payments_reader on finance.payments for select to authenticated
  using (finance.is_money_reader() or finance.owns_invoice(invoice_id));

drop policy if exists payments_write on finance.payments;
create policy payments_write on finance.payments for all to authenticated
  using (finance.is_money_staff()) with check (finance.is_money_staff());

drop policy if exists proofs_reader on finance.manual_proofs;
create policy proofs_reader on finance.manual_proofs for select to authenticated
  using (finance.is_money_reader() or exists (
    select 1 from finance.payments p where p.id = finance.manual_proofs.payment_id
      and finance.owns_invoice(p.invoice_id)));

drop policy if exists proofs_insert on finance.manual_proofs;
create policy proofs_insert on finance.manual_proofs for insert to authenticated
  with check (exists (select 1 from finance.payments p where p.id = payment_id
                       and finance.owns_invoice(p.invoice_id)));

drop policy if exists proofs_write on finance.manual_proofs;
create policy proofs_write on finance.manual_proofs for all to authenticated
  using (finance.is_money_staff()) with check (finance.is_money_staff());

drop policy if exists disputes_reader on finance.disputes;
create policy disputes_reader on finance.disputes for select to authenticated
  using (finance.is_money_reader());

drop policy if exists disputes_write on finance.disputes;
create policy disputes_write on finance.disputes for all to authenticated
  using (finance.is_money_staff()) with check (finance.is_money_staff());

drop policy if exists gateway_events_staff on finance.gateway_events;
create policy gateway_events_staff on finance.gateway_events for select to authenticated
  using (finance.is_money_staff());

drop policy if exists settlements_staff on finance.gateway_settlements;
create policy settlements_staff on finance.gateway_settlements for all to authenticated
  using (finance.is_money_staff()) with check (finance.is_money_staff());

drop policy if exists reconciliation_staff on finance.reconciliation_cases;
create policy reconciliation_staff on finance.reconciliation_cases for all to authenticated
  using (finance.is_money_reader()) with check (finance.is_money_staff());

drop policy if exists refunds_reader on finance.refunds;
create policy refunds_reader on finance.refunds for select to authenticated
  using (finance.is_money_reader() or exists (
    select 1 from finance.payments p where p.id = finance.refunds.payment_id
      and finance.owns_invoice(p.invoice_id)));

drop policy if exists refunds_write on finance.refunds;
create policy refunds_write on finance.refunds for all to authenticated
  using (finance.is_money_staff()) with check (finance.is_money_staff());

drop policy if exists credits_self on finance.credits;
create policy credits_self on finance.credits for select to authenticated
  using (student_id = core.current_actor() or finance.is_money_reader());

drop policy if exists credits_write on finance.credits;
create policy credits_write on finance.credits for all to authenticated
  using (finance.is_money_staff()) with check (finance.is_money_staff());

drop policy if exists deferments_self on finance.deferments;
create policy deferments_self on finance.deferments for select to authenticated
  using (student_id = core.current_actor() or finance.is_money_reader());

drop policy if exists repeat_fees_self on finance.repeat_fees;
create policy repeat_fees_self on finance.repeat_fees for select to authenticated
  using (student_id = core.current_actor() or finance.is_money_reader());

drop policy if exists scholarships_self on finance.scholarships;
create policy scholarships_self on finance.scholarships for select to authenticated
  using (student_id = core.current_actor() or finance.is_money_reader()
         or core.has_any_role(array['AdmissionOfficer', 'AcademicDirector']::core.role_type[])
         or (panel_id is not null and core.is_panel_member(panel_id)));

drop policy if exists scholarships_write on finance.scholarships;
create policy scholarships_write on finance.scholarships for all to authenticated
  using (finance.is_money_staff()) with check (finance.is_money_staff());

drop policy if exists scholarship_reviews_reader on finance.scholarship_reviews;
create policy scholarship_reviews_reader on finance.scholarship_reviews for select to authenticated
  using (finance.is_money_reader()
         or exists (select 1 from finance.scholarships s
                     where s.id = scholarship_id and s.student_id = core.current_actor()));

drop policy if exists scholarship_reviews_write on finance.scholarship_reviews;
create policy scholarship_reviews_write on finance.scholarship_reviews for all to authenticated
  using (finance.is_money_staff()) with check (finance.is_money_staff());

drop policy if exists promotions_staff on finance.promotions;
create policy promotions_staff on finance.promotions for all to authenticated
  using (finance.is_money_reader()) with check (finance.is_money_staff());

drop policy if exists promotion_uses_staff on finance.promotion_uses;
create policy promotion_uses_staff on finance.promotion_uses for select to authenticated
  using (finance.is_money_reader());

drop policy if exists sponsor_funds_staff on finance.sponsor_funds;
create policy sponsor_funds_staff on finance.sponsor_funds for all to authenticated
  using (finance.is_money_reader()) with check (finance.is_money_staff());

drop policy if exists referrals_self on finance.referrals;
create policy referrals_self on finance.referrals for select to authenticated
  using (referrer = core.current_actor() or referred = core.current_actor()
         or finance.is_money_reader());

drop policy if exists referrals_write on finance.referrals;
create policy referrals_write on finance.referrals for all to authenticated
  using (finance.is_money_staff()) with check (finance.is_money_staff());

drop policy if exists rate_cards_staff on finance.rate_cards;
create policy rate_cards_staff on finance.rate_cards for select to authenticated
  using (finance.is_money_reader());

drop policy if exists rate_cards_write on finance.rate_cards;
create policy rate_cards_write on finance.rate_cards for all to authenticated
  using (finance.is_money_staff()) with check (finance.is_money_staff());

drop policy if exists retainers_staff on finance.retainers;
create policy retainers_staff on finance.retainers for select to authenticated
  using (finance.is_money_reader());

drop policy if exists retainers_write on finance.retainers;
create policy retainers_write on finance.retainers for all to authenticated
  using (finance.is_money_staff()) with check (finance.is_money_staff());

drop policy if exists contracts_self on finance.contracts;
create policy contracts_self on finance.contracts for select to authenticated
  using (person_id = core.current_actor() or finance.is_money_reader());

drop policy if exists contracts_write on finance.contracts;
create policy contracts_write on finance.contracts for all to authenticated
  using (finance.is_money_staff()) with check (finance.is_money_staff());

drop policy if exists payables_self on finance.payables;
create policy payables_self on finance.payables for select to authenticated
  using (person_id = core.current_actor() or finance.is_money_reader());

drop policy if exists payables_write on finance.payables;
create policy payables_write on finance.payables for all to authenticated
  using (finance.is_money_staff()) with check (finance.is_money_staff());

drop policy if exists payout_batches_reader on finance.payout_batches;
create policy payout_batches_reader on finance.payout_batches for select to authenticated
  using (finance.is_money_reader() or prepared_by = core.current_actor()
         or approved_by = core.current_actor());

drop policy if exists payout_batches_write on finance.payout_batches;
create policy payout_batches_write on finance.payout_batches for all to authenticated
  using (finance.is_money_staff()) with check (finance.is_money_staff());

drop policy if exists cost_register_reader on finance.cost_register;
create policy cost_register_reader on finance.cost_register for select to authenticated
  using (finance.is_money_reader());

drop policy if exists cost_register_write on finance.cost_register;
create policy cost_register_write on finance.cost_register for all to authenticated
  using (finance.is_money_staff()) with check (finance.is_money_staff());

drop policy if exists run_costs_reader on finance.run_costs;
create policy run_costs_reader on finance.run_costs for select to authenticated
  using (finance.is_money_reader());

drop policy if exists run_costs_write on finance.run_costs;
create policy run_costs_write on finance.run_costs for all to authenticated
  using (finance.is_money_staff()) with check (finance.is_money_staff());

drop policy if exists accounting_exports_staff on finance.accounting_exports;
create policy accounting_exports_staff on finance.accounting_exports for select to authenticated
  using (finance.is_money_reader());

drop policy if exists accounting_exports_write on finance.accounting_exports;
create policy accounting_exports_write on finance.accounting_exports for all to authenticated
  using (finance.is_money_staff()) with check (finance.is_money_staff());

-- Functions are the only way in: the API roles need execute, never a role name in the browser.
grant usage on schema finance to authenticated, anon;

-- RLS is the gate: the API roles may read the tables they have a policy for.
grant select on all tables in schema finance to authenticated;
grant insert on finance.terms_acceptances, finance.manual_proofs to authenticated;

-- The public schedule and the country rules are readable without signing in (D78, D82).
grant select on finance.fee_lines, finance.country_rules to anon;

grant execute on all functions in schema finance to authenticated;
