-- F2 and F3: invoices, receipts, credit notes, the gateway, manual proofs, disputes and reconciliation
-- (D12, D85, CF7).

create table if not exists finance.number_sequences (
  kind text not null,
  fiscal_year integer not null,
  last_value integer not null default 0,
  primary key (kind, fiscal_year)
);

comment on table finance.number_sequences is
  'CF7: invoices and receipts use gap-free sequences for each fiscal year; credit notes are separate.';

create table if not exists finance.invoices (
  id uuid primary key default gen_random_uuid(),
  student_id uuid references core.profiles(user_id) on delete cascade,
  sponsor_id uuid references admissions.sponsor_accounts(id) on delete set null,
  enrolment_id uuid references admissions.enrolments(id) on delete set null,
  level_run_id uuid not null references catalogue.level_runs(id) on delete restrict,
  programme_id uuid not null references catalogue.programmes(id) on delete restrict,
  level catalogue.level_code not null,
  number text not null unique,
  fiscal_year integer not null,
  status finance.invoice_status not null default 'open',
  currency char(3) not null,
  exchange_rate_used numeric(14, 4),
  subtotal numeric(12, 2) not null default 0,
  tax_total numeric(12, 2) not null default 0,
  discount_total numeric(12, 2) not null default 0,
  credit_total numeric(12, 2) not null default 0,
  total numeric(12, 2) not null default 0,
  lines jsonb not null default '[]'::jsonb,
  tax jsonb not null default '[]'::jsonb,
  due_on date not null,
  terms_version text,
  buyer_country char(2),
  created_by uuid references core.profiles(user_id),
  created_at timestamptz not null default now(),
  paid_at timestamptz,
  constraint invoices_payer check (student_id is not null or sponsor_id is not null),
  constraint invoices_total_not_negative check (total >= 0)
);

comment on table finance.invoices is
  'D12: an invoice snapshots the fee line it was made from, so a later fee change never moves it.';

create index if not exists invoices_student_idx on finance.invoices (student_id, status);
create index if not exists invoices_run_idx on finance.invoices (level_run_id, level);

create table if not exists finance.invoice_lines (
  id uuid primary key default gen_random_uuid(),
  invoice_id uuid not null references finance.invoices(id) on delete cascade,
  fee_line_id uuid references finance.fee_lines(id),
  description text not null,
  amount numeric(12, 2) not null,
  tax_category finance.tax_category not null default 'to_be_confirmed',
  tax_rate numeric(5, 2) not null default 0,
  tax_inclusive boolean not null default false,
  tax_amount numeric(12, 2) not null default 0,
  discount numeric(12, 2) not null default 0
);

create table if not exists finance.receipts (
  id uuid primary key default gen_random_uuid(),
  payment_id uuid not null unique,
  number text not null unique,
  fiscal_year integer not null,
  issued_at timestamptz not null default now()
);

comment on table finance.receipts is
  'CF7: every confirmed payment produces a receipt with its own gap-free number.';

create table if not exists finance.credit_notes (
  id uuid primary key default gen_random_uuid(),
  invoice_id uuid not null references finance.invoices(id) on delete cascade,
  number text not null unique,
  fiscal_year integer not null,
  reason text not null,
  amount numeric(12, 2) not null check (amount > 0),
  issued_by uuid references core.profiles(user_id),
  issued_at timestamptz not null default now()
);

create table if not exists finance.payments (
  id uuid primary key default gen_random_uuid(),
  invoice_id uuid not null references finance.invoices(id) on delete restrict,
  gateway finance.gateway not null,
  gateway_ref text not null unique,
  amount numeric(12, 2) not null check (amount > 0),
  currency char(3) not null,
  exchange_rate numeric(14, 4),
  status finance.payment_status not null default 'pending',
  method finance.payment_method not null default 'card',
  paid_at timestamptz,
  created_at timestamptz not null default now(),
  recorded_by uuid references core.profiles(user_id),
  raw jsonb not null default '{}'::jsonb
);

comment on table finance.payments is
  'D85: card numbers never reach this table; the gateway reference is the only link to the provider.';

create index if not exists payments_invoice_idx on finance.payments (invoice_id, status);

create table if not exists finance.gateway_events (
  id uuid primary key default gen_random_uuid(),
  gateway finance.gateway not null,
  event_id text not null,
  signature_ok boolean not null,
  payload jsonb not null,
  processed_at timestamptz,
  received_at timestamptz not null default now(),
  unique (gateway, event_id)
);

comment on table finance.gateway_events is
  'CF7: each gateway event is verified by signature and processed once by its idempotency key.';

create table if not exists finance.manual_proofs (
  id uuid primary key default gen_random_uuid(),
  payment_id uuid not null unique references finance.payments(id) on delete cascade,
  file_ref text not null,
  submitted_at timestamptz not null default now(),
  status finance.proof_status not null default 'pending',
  verified_by uuid references core.profiles(user_id),
  verified_at timestamptz
);

create table if not exists finance.disputes (
  id uuid primary key default gen_random_uuid(),
  payment_id uuid not null references finance.payments(id) on delete cascade,
  opened_at timestamptz not null default now(),
  deadline date,
  evidence_ref text,
  evidence_sent_at timestamptz,
  outcome text,
  status finance.dispute_status not null default 'open'
);

create table if not exists finance.gateway_settlements (
  id uuid primary key default gen_random_uuid(),
  gateway finance.gateway not null,
  day date not null,
  amount numeric(14, 2) not null,
  lines jsonb not null default '[]'::jsonb,
  received_at timestamptz not null default now(),
  unique (gateway, day)
);

create table if not exists finance.reconciliation_cases (
  id uuid primary key default gen_random_uuid(),
  day date not null,
  gateway finance.gateway not null,
  gateway_total numeric(14, 2) not null,
  ledger_total numeric(14, 2) not null,
  difference numeric(14, 2) not null,
  status finance.reconciliation_status not null default 'open',
  owner uuid references core.profiles(user_id),
  opened_at timestamptz not null default now(),
  resolved_at timestamptz,
  unique (day, gateway)
);

comment on table finance.reconciliation_cases is
  'CF7: every mismatch becomes a case with an owner and an age on the Finance dashboard.';

create or replace function finance.fiscal_year(p_on date default current_date)
returns integer
language sql
stable
as $$
  select case
    when extract(month from p_on)::int >= coalesce(core.get_setting_int('finance.fiscal_year_start_month'), 1)
      then extract(year from p_on)::int
    else extract(year from p_on)::int - 1
  end;
$$;

-- Gap-free numbering: the row lock serialises callers, so no number is skipped.
create or replace function finance.next_number(p_kind text, p_fiscal_year integer)
returns text
language plpgsql
security definer
set search_path = finance, pg_temp
as $$
declare
  v_value integer;
  v_prefix text := case p_kind when 'invoice' then 'INV' when 'receipt' then 'RCP'
                               when 'credit_note' then 'CRN' when 'refund' then 'REF'
                               else upper(p_kind) end;
begin
  insert into finance.number_sequences (kind, fiscal_year) values (p_kind, p_fiscal_year)
  on conflict (kind, fiscal_year) do nothing;

  update finance.number_sequences
     set last_value = last_value + 1
   where kind = p_kind and fiscal_year = p_fiscal_year
  returning last_value into v_value;

  return v_prefix || '-' || p_fiscal_year::text || '-' || lpad(v_value::text, 6, '0');
end;
$$;

comment on function finance.next_number(text, integer) is
  'CF7: gap-free per fiscal year; a failed transaction rolls the number back with it.';

create or replace function finance.progress_for(p_student uuid, p_run uuid)
returns uuid
language sql
stable
security definer
set search_path = catalogue, pg_temp
as $$
  select id from catalogue.student_level_progress
   where student_id = p_student and level_run_id = p_run
   order by attempt_number desc
   limit 1;
$$;

-- D12, D82: an invoice for one level, with the fee version, tax lines and any scholarship.
create or replace function finance.create_invoice(
  p_student uuid,
  p_level_run uuid,
  p_level catalogue.level_code,
  p_currency char(3) default 'NGN',
  p_enrolment uuid default null,
  p_sponsor uuid default null,
  p_terms_version text default null,
  p_buyer_country char(2) default null
)
returns uuid
language plpgsql
security definer
set search_path = core, catalogue, admissions, finance, audit, pg_temp
as $$
declare
  v_actor uuid := core.current_actor();
  v_run catalogue.level_runs;
  v_cohort catalogue.cohorts;
  v_enr admissions.enrolments;
  v_line finance.fee_lines;
  v_amount numeric(12, 2);
  v_locked numeric;
  v_rate numeric;
  v_subtotal numeric(12, 2);
  v_tax numeric(12, 2);
  v_scholarship numeric(12, 2) := 0;
  v_discount numeric(12, 2);
  v_total numeric(12, 2);
  v_due date;
  v_year integer := finance.fiscal_year();
  v_number text;
  v_id uuid;
  v_terms text := coalesce(p_terms_version, core.get_setting_text('finance.terms_version'));
begin
  if not core.has_any_role(array['FinanceOfficer', 'SuperAdmin']::core.role_type[]) then
    raise exception 'Only the Finance Officer issues an invoice (D12)' using errcode = '42501';
  end if;

  select * into v_run from catalogue.level_runs where id = p_level_run;
  if v_run.id is null then
    raise exception 'Unknown level run %', p_level_run using errcode = '23503';
  end if;
  select * into v_cohort from catalogue.cohorts where id = v_run.cohort_id;

  if p_student is not null and not core.student_factor_enrolled(p_student) then
    raise exception 'A student needs an enrolled second factor before the first payment (D103)'
      using errcode = '42501';
  end if;

  if p_enrolment is not null then
    select * into v_enr from admissions.enrolments where id = p_enrolment;
    if v_enr.entry_route = 'direct_entry' and p_level = 'beginner' then
      raise exception 'A direct entrant pays no Beginner line (D10)' using errcode = '23514';
    end if;
  end if;

  -- The price lock answers first; otherwise the live schedule does (D82).
  v_locked := case when p_enrolment is null then null
                   else finance.locked_fee(p_enrolment, p_level) end;

  if v_locked is not null and upper(p_currency) = 'NGN' then
    v_amount := v_locked;
    v_line := finance.fee_line_for(v_cohort.programme_id, p_level, v_cohort.intake_id, 'NGN');
  else
    v_amount := finance.level_fee(v_cohort.programme_id, p_level, v_cohort.intake_id, p_currency);
    v_line := finance.fee_line_for(v_cohort.programme_id, p_level, v_cohort.intake_id, p_currency);
    if v_line.id is null then
      v_line := finance.fee_line_for(v_cohort.programme_id, p_level, v_cohort.intake_id, 'NGN');
    end if;
  end if;

  if upper(p_currency) <> 'NGN' then
    v_rate := finance.exchange_rate(upper(p_currency));
  end if;

  if v_line.id is null then
    raise exception 'No fee line is in force for this level (D82)' using errcode = '23503';
  end if;

  -- Tax lines follow the fee line (D78).
  if v_line.tax_rate > 0 and v_line.tax_inclusive then
    v_tax := round(v_amount - (v_amount / (1 + v_line.tax_rate / 100)), 2);
    v_subtotal := v_amount - v_tax;
  elsif v_line.tax_rate > 0 then
    v_tax := round(v_amount * v_line.tax_rate / 100, 2);
    v_subtotal := v_amount;
  else
    v_tax := 0;
    v_subtotal := v_amount;
  end if;

  -- A scholarship reduces what the student pays and never the fee line (D36).
  if p_student is not null then
    v_scholarship := coalesce(finance.scholarship_for(p_student, v_cohort.intake_id), 0);
  end if;
  v_discount := least(v_scholarship, v_subtotal + v_tax);
  v_total := greatest(v_subtotal + v_tax - v_discount, 0);

  v_due := greatest(v_run.starts_on - coalesce(core.get_setting_int('finance.installment_lead_days'), 7),
                    current_date);
  v_number := finance.next_number('invoice', v_year);

  insert into finance.invoices (student_id, sponsor_id, enrolment_id, level_run_id, programme_id, level,
                                number, fiscal_year, currency, exchange_rate_used, subtotal, tax_total,
                                discount_total, total, lines, tax, due_on, terms_version, buyer_country,
                                created_by)
  values (p_student, p_sponsor, p_enrolment, p_level_run, v_cohort.programme_id, p_level, v_number, v_year,
          upper(p_currency), v_rate, v_subtotal, v_tax, v_discount, v_total,
          jsonb_build_array(jsonb_build_object('fee_line_id', v_line.id, 'description',
                                               'Level fee: ' || p_level::text,
                                               'amount', v_amount, 'version', v_line.version_no,
                                               'effective_from', v_line.effective_from)),
          jsonb_build_array(jsonb_build_object('category', v_line.tax_category, 'rate', v_line.tax_rate,
                                               'inclusive', v_line.tax_inclusive, 'amount', v_tax,
                                               'jurisdiction', v_line.jurisdiction)),
          v_due, v_terms, p_buyer_country, v_actor)
  returning id into v_id;

  insert into finance.invoice_lines (invoice_id, fee_line_id, description, amount, tax_category, tax_rate,
                                     tax_inclusive, tax_amount, discount)
  values (v_id, v_line.id, 'Level fee: ' || p_level::text, v_amount, v_line.tax_category, v_line.tax_rate,
          v_line.tax_inclusive, v_tax, v_discount);

  perform audit.log('finance.invoice_created', 'invoice', v_id::text, null,
                    jsonb_build_object('number', v_number, 'total', v_total, 'level', p_level,
                                       'fee_version', v_line.version_no));
  perform core.emit_event('invoice.created', 1, 'invoice', v_id,
    jsonb_build_object('number', v_number, 'student', p_student, 'total', v_total,
                       'currency', upper(p_currency), 'due_on', v_due));
  return v_id;
end;
$$;

comment on function finance.create_invoice(uuid, uuid, catalogue.level_code, char, uuid, uuid, text, char) is
  'D12: one level per invoice, tax lines from the fee line, scholarship applied automatically.';

create or replace function finance.issue_receipt(p_payment uuid)
returns uuid
language plpgsql
security definer
set search_path = finance, pg_temp
as $$
declare
  v_id uuid;
begin
  insert into finance.receipts (payment_id, number, fiscal_year)
  values (p_payment, finance.next_number('receipt', finance.fiscal_year()), finance.fiscal_year())
  on conflict (payment_id) do nothing
  returning id into v_id;
  return v_id;
end;
$$;

-- A confirmed payment clears the level, issues a receipt and updates B's access (D12).
create or replace function finance.confirm_payment(p_payment uuid)
returns uuid
language plpgsql
security definer
set search_path = core, catalogue, finance, audit, pg_temp
as $$
declare
  v_pay finance.payments;
  v_inv finance.invoices;
  v_paid numeric(12, 2);
  v_progress uuid;
  v_access catalogue.access_state;
begin
  select * into v_pay from finance.payments where id = p_payment for update;
  if v_pay.id is null then
    raise exception 'Unknown payment %', p_payment using errcode = '23503';
  end if;
  if v_pay.status = 'confirmed' then
    return v_pay.id;
  end if;

  update finance.payments set status = 'confirmed', paid_at = coalesce(paid_at, now()) where id = p_payment;

  select * into v_inv from finance.invoices where id = v_pay.invoice_id;
  select coalesce(sum(amount), 0) into v_paid
    from finance.payments where invoice_id = v_inv.id and status = 'confirmed';

  if v_paid >= v_inv.total then
    update finance.invoices set status = 'paid', paid_at = now() where id = v_inv.id and status <> 'void';
  end if;

  perform finance.issue_receipt(p_payment);

  if v_inv.student_id is not null then
    v_progress := finance.progress_for(v_inv.student_id, v_inv.level_run_id);
    if v_progress is not null then
      select access into v_access from catalogue.student_level_progress where id = v_progress;
      if v_access = 'restricted' then
        perform catalogue.set_progress_access(v_progress, 'fee_cleared');
      end if;
    end if;
    perform core.emit_event('fee.cleared', 1, 'invoice', v_inv.id,
      jsonb_build_object('student', v_inv.student_id, 'run', v_inv.level_run_id, 'level', v_inv.level));
  end if;

  perform audit.log('finance.payment_confirmed', 'payment', p_payment::text, null,
                    jsonb_build_object('invoice', v_inv.number, 'amount', v_pay.amount,
                                       'currency', v_pay.currency));
  perform core.emit_event('payment.confirmed', 1, 'payment', p_payment,
    jsonb_build_object('invoice', v_inv.id, 'amount', v_pay.amount, 'currency', v_pay.currency,
                       'gateway', v_pay.gateway));
  return p_payment;
end;
$$;

-- CF7: the checkout amount equals the amount charged, and a duplicate reference is processed once.
create or replace function finance.record_payment(
  p_invoice uuid,
  p_gateway finance.gateway,
  p_gateway_ref text,
  p_amount numeric,
  p_currency char(3),
  p_method finance.payment_method default 'card',
  p_confirm boolean default true
)
returns uuid
language plpgsql
security definer
set search_path = core, finance, audit, pg_temp
as $$
declare
  v_actor uuid := core.current_actor();
  v_inv finance.invoices;
  v_existing finance.payments;
  v_rate numeric;
  v_in_invoice numeric(12, 2);
  v_id uuid;
begin
  if not core.has_any_role(array['FinanceOfficer', 'SystemAdmin', 'SuperAdmin']::core.role_type[]) then
    raise exception 'Only Finance records a payment (CF7)' using errcode = '42501';
  end if;

  select * into v_existing from finance.payments where gateway_ref = p_gateway_ref;
  if v_existing.id is not null then
    return v_existing.id;
  end if;

  select * into v_inv from finance.invoices where id = p_invoice;
  if v_inv.id is null then
    raise exception 'Unknown invoice %', p_invoice using errcode = '23503';
  end if;
  if v_inv.status = 'void' then
    raise exception 'A void invoice takes no payment' using errcode = '23514';
  end if;

  v_rate := case when upper(p_currency) = v_inv.currency then null
                 else finance.exchange_rate(upper(p_currency)) end;
  if upper(p_currency) <> v_inv.currency and v_rate is null then
    raise exception 'No exchange rate is set for % (D82)', upper(p_currency) using errcode = '23503';
  end if;
  v_in_invoice := case when v_rate is null then p_amount
                       else round(p_amount * v_rate, 2) end;

  if v_in_invoice < v_inv.total then
    raise exception 'The amount charged (%) is less than the invoice total (%) (CF7)', v_in_invoice, v_inv.total
      using errcode = '23514';
  end if;

  insert into finance.payments (invoice_id, gateway, gateway_ref, amount, currency, exchange_rate, status,
                                method, recorded_by)
  values (p_invoice, p_gateway, p_gateway_ref, p_amount, upper(p_currency), v_rate, 'pending', p_method, v_actor)
  returning id into v_id;

  if p_confirm then
    perform finance.confirm_payment(v_id);
  end if;

  return v_id;
end;
$$;

create or replace function finance.ingest_gateway_event(
  p_gateway finance.gateway,
  p_event_id text,
  p_signature_ok boolean,
  p_payload jsonb
)
returns uuid
language plpgsql
security definer
set search_path = core, finance, audit, pg_temp
as $$
declare
  v_id uuid;
  v_ref text := p_payload ->> 'reference';
  v_payment uuid;
begin
  if not p_signature_ok then
    raise exception 'A gateway event without a valid signature is refused (CF7)' using errcode = '42501';
  end if;

  insert into finance.gateway_events (gateway, event_id, signature_ok, payload, processed_at)
  values (p_gateway, p_event_id, true, p_payload, now())
  on conflict (gateway, event_id) do nothing
  returning id into v_id;

  if v_id is null then
    return null;
  end if;

  if p_payload ->> 'type' = 'charge.success' and v_ref is not null then
    select id into v_payment from finance.payments where gateway_ref = v_ref;
    if v_payment is not null then
      perform finance.confirm_payment(v_payment);
    end if;
  elsif p_payload ->> 'type' = 'charge.dispute.created' and v_ref is not null then
    select id into v_payment from finance.payments where gateway_ref = v_ref;
    if v_payment is not null then
      perform finance.open_dispute(v_payment, null);
    end if;
  end if;

  perform audit.log('finance.gateway_event', 'gateway_event', v_id::text, null,
                    jsonb_build_object('gateway', p_gateway, 'event', p_event_id,
                                       'type', p_payload ->> 'type'));
  return v_id;
end;
$$;

create or replace function finance.submit_manual_proof(p_payment uuid, p_file_ref text)
returns uuid
language plpgsql
security definer
set search_path = core, finance, audit, pg_temp
as $$
declare
  v_id uuid;
begin
  insert into finance.manual_proofs (payment_id, file_ref)
  values (p_payment, p_file_ref)
  on conflict (payment_id) do update set file_ref = excluded.file_ref
  returning id into v_id;

  perform audit.log('finance.proof_submitted', 'payment', p_payment::text, null,
                    jsonb_build_object('file', p_file_ref));
  return v_id;
end;
$$;

create or replace function finance.verify_manual_proof(p_payment uuid, p_verified boolean)
returns void
language plpgsql
security definer
set search_path = core, finance, audit, pg_temp
as $$
declare
  v_proof finance.manual_proofs;
begin
  if not core.has_any_role(array['FinanceOfficer', 'SuperAdmin']::core.role_type[]) then
    raise exception 'Only the Finance Officer verifies a manual transfer (CF7)' using errcode = '42501';
  end if;

  select * into v_proof from finance.manual_proofs where payment_id = p_payment;
  if v_proof.id is null then
    raise exception 'No proof is on file for this payment' using errcode = '23503';
  end if;

  update finance.manual_proofs
     set status = case when p_verified then 'verified'::finance.proof_status
                       else 'rejected'::finance.proof_status end,
         verified_by = core.current_actor(), verified_at = now()
   where payment_id = p_payment;

  if p_verified then
    perform finance.confirm_payment(p_payment);
  end if;

  perform audit.log('finance.proof_verified', 'payment', p_payment::text, null,
                    jsonb_build_object('verified', p_verified));
end;
$$;

create or replace function finance.open_dispute(p_payment uuid, p_deadline date default null)
returns uuid
language plpgsql
security definer
set search_path = core, finance, audit, pg_temp
as $$
declare
  v_id uuid;
begin
  insert into finance.disputes (payment_id, deadline)
  values (p_payment, coalesce(p_deadline, current_date + 7))
  returning id into v_id;

  update finance.payments set status = 'disputed' where id = p_payment;

  perform audit.log('finance.dispute_opened', 'payment', p_payment::text, null,
                    jsonb_build_object('deadline', coalesce(p_deadline, current_date + 7)));
  perform core.emit_event('payment.disputed', 1, 'payment', p_payment, jsonb_build_object('dispute', v_id));
  return v_id;
end;
$$;

create or replace function finance.send_dispute_evidence(p_dispute uuid, p_evidence_ref text)
returns void
language plpgsql
security definer
set search_path = core, finance, audit, pg_temp
as $$
begin
  if not core.has_any_role(array['FinanceOfficer', 'SuperAdmin']::core.role_type[]) then
    raise exception 'Only the Finance Officer sends dispute evidence (CF7)' using errcode = '42501';
  end if;

  update finance.disputes
     set evidence_ref = p_evidence_ref, evidence_sent_at = now(), status = 'evidence_sent'
   where id = p_dispute and status = 'open';

  perform audit.log('finance.dispute_evidence', 'dispute', p_dispute::text, null,
                    jsonb_build_object('evidence', p_evidence_ref));
end;
$$;

-- CF7: access is unchanged while a dispute is open; a lost dispute restricts the unpaid level.
create or replace function finance.resolve_dispute(p_dispute uuid, p_outcome text)
returns void
language plpgsql
security definer
set search_path = catalogue, finance, audit, pg_temp
as $$
declare
  v_dispute finance.disputes;
  v_pay finance.payments;
  v_inv finance.invoices;
  v_progress uuid;
begin
  if not core.has_any_role(array['FinanceOfficer', 'SuperAdmin']::core.role_type[]) then
    raise exception 'Only the Finance Officer closes a dispute (CF7)' using errcode = '42501';
  end if;

  select * into v_dispute from finance.disputes where id = p_dispute;
  if v_dispute.id is null then
    raise exception 'Unknown dispute %', p_dispute using errcode = '23503';
  end if;

  update finance.disputes
     set outcome = p_outcome,
         status = case when p_outcome = 'won' then 'won'::finance.dispute_status
                       else 'lost'::finance.dispute_status end
   where id = p_dispute;

  select * into v_pay from finance.payments where id = v_dispute.payment_id;
  select * into v_inv from finance.invoices where id = v_pay.invoice_id;

  if p_outcome <> 'won' then
    update finance.payments set status = 'refunded' where id = v_pay.id;
    if v_inv.student_id is not null then
      v_progress := finance.progress_for(v_inv.student_id, v_inv.level_run_id);
      if v_progress is not null then
        perform catalogue.set_progress_access(v_progress, 'restricted');
      end if;
    end if;
  else
    update finance.payments set status = 'confirmed' where id = v_pay.id;
  end if;

  perform audit.log('finance.dispute_resolved', 'dispute', p_dispute::text, null,
                    jsonb_build_object('outcome', p_outcome));
end;
$$;

create or replace function finance.record_settlement(p_gateway finance.gateway, p_day date, p_amount numeric)
returns uuid
language plpgsql
security definer
set search_path = core, finance, audit, pg_temp
as $$
declare
  v_id uuid;
begin
  if not core.has_any_role(array['FinanceOfficer', 'SystemAdmin', 'SuperAdmin']::core.role_type[]) then
    raise exception 'Only Finance records a settlement report (CF7)' using errcode = '42501';
  end if;

  insert into finance.gateway_settlements (gateway, day, amount)
  values (p_gateway, p_day, p_amount)
  on conflict (gateway, day) do update set amount = excluded.amount, received_at = now()
  returning id into v_id;
  return v_id;
end;
$$;

-- CF7: the daily reconciliation; each mismatch is a case with an owner.
create or replace function finance.reconcile_day(p_day date default current_date - 1)
returns integer
language plpgsql
security definer
set search_path = core, finance, audit, pg_temp
as $$
declare
  v_row record;
  v_cases integer := 0;
  v_ledger numeric(14, 2);
begin
  if not core.has_any_role(array['FinanceOfficer', 'SystemAdmin', 'SuperAdmin']::core.role_type[])
     and not core.is_privileged_context() then
    raise exception 'Only Finance reconciles the ledger (CF7)' using errcode = '42501';
  end if;

  for v_row in
    select s.gateway, s.amount as gateway_total,
           coalesce((select sum(p.amount) from finance.payments p
                      where p.gateway = s.gateway and p.status = 'confirmed'
                        and p.paid_at::date = p_day), 0) as ledger_total
      from finance.gateway_settlements s
     where s.day = p_day
  loop
    if v_row.gateway_total <> v_row.ledger_total then
      insert into finance.reconciliation_cases (day, gateway, gateway_total, ledger_total, difference, owner)
      values (p_day, v_row.gateway, v_row.gateway_total, v_row.ledger_total,
              v_row.gateway_total - v_row.ledger_total, core.current_actor())
      on conflict (day, gateway) do update
        set gateway_total = excluded.gateway_total,
            ledger_total = excluded.ledger_total,
            difference = excluded.difference
      where finance.reconciliation_cases.status = 'open';
      v_cases := v_cases + 1;
    else
      update finance.reconciliation_cases
         set status = 'resolved', resolved_at = now()
       where day = p_day and gateway = v_row.gateway and status = 'open';
    end if;
  end loop;

  perform audit.log('finance.reconciled', 'ledger', p_day::text, null,
                    jsonb_build_object('cases', v_cases));
  return v_cases;
end;
$$;

comment on function finance.reconcile_day(date) is
  'CF7: the ledger is reconciled against the settlement report every day.';

-- CF7: a credit note is a separate document with its own gap-free number.
create or replace function finance.issue_credit_note(p_invoice uuid, p_amount numeric, p_reason text)
returns uuid
language plpgsql
security definer
set search_path = core, finance, audit, pg_temp
as $$
declare
  v_inv finance.invoices;
  v_id uuid;
begin
  if not core.has_any_role(array['FinanceOfficer', 'SuperAdmin']::core.role_type[]) then
    raise exception 'Only the Finance Officer issues a credit note (CF7)' using errcode = '42501';
  end if;

  select * into v_inv from finance.invoices where id = p_invoice;
  if v_inv.id is null then
    raise exception 'Unknown invoice %', p_invoice using errcode = '23503';
  end if;
  if p_amount <= 0 or p_amount > v_inv.total then
    raise exception 'A credit note is greater than zero and no more than the invoice total' using errcode = '23514';
  end if;

  insert into finance.credit_notes (invoice_id, number, fiscal_year, reason, amount, issued_by)
  values (p_invoice, finance.next_number('credit_note', finance.fiscal_year()),
          finance.fiscal_year(), p_reason, p_amount, core.current_actor())
  returning id into v_id;

  if p_amount >= v_inv.total then
    update finance.invoices set status = 'credited' where id = p_invoice;
  end if;

  perform audit.log('finance.credit_note', 'invoice', p_invoice::text, null,
                    jsonb_build_object('amount', p_amount, 'reason', p_reason));
  return v_id;
end;
$$;

create or replace function finance.void_invoice(p_invoice uuid, p_reason text)
returns void
language plpgsql
security definer
set search_path = core, finance, audit, pg_temp
as $$
declare
  v_inv finance.invoices;
begin
  if not core.has_any_role(array['FinanceOfficer', 'SuperAdmin']::core.role_type[]) then
    raise exception 'Only the Finance Officer voids an invoice (CF7)' using errcode = '42501';
  end if;

  select * into v_inv from finance.invoices where id = p_invoice;
  if v_inv.id is null then
    raise exception 'Unknown invoice %', p_invoice using errcode = '23503';
  end if;
  if v_inv.status = 'paid' then
    raise exception 'A paid invoice is credited, never voided' using errcode = '23514';
  end if;

  update finance.invoices set status = 'void' where id = p_invoice;
  perform audit.log('finance.invoice_void', 'invoice', p_invoice::text, null,
                    jsonb_build_object('reason', p_reason));
end;
$$;
