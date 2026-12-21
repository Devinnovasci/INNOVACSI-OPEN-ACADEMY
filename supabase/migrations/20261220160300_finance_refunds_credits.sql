-- F4: refunds, deferment, the repeat fee, the credit ledger and the leave/consolidation hooks
-- (D53, D81, D94, D37).

create table if not exists finance.refunds (
  id uuid primary key default gen_random_uuid(),
  payment_id uuid not null references finance.payments(id) on delete restrict,
  band finance.refund_band not null,
  amount numeric(12, 2) not null check (amount >= 0),
  currency char(3) not null,
  status finance.refund_status not null default 'approved',
  reason text not null,
  approved_by uuid references core.profiles(user_id),
  approved_at timestamptz not null default now(),
  paid_at timestamptz,
  receipt_ref text
);

comment on table finance.refunds is
  'D53: refunds return to the original payment method at the stored exchange rate, with a refund receipt.';

create table if not exists finance.credits (
  id uuid primary key default gen_random_uuid(),
  student_id uuid not null references core.profiles(user_id) on delete cascade,
  source finance.credit_source not null,
  amount numeric(12, 2) not null check (amount > 0),
  currency char(3) not null default 'NGN',
  issued_at timestamptz not null default now(),
  expires_at timestamptz,
  applied_to_invoice uuid references finance.invoices(id) on delete set null,
  status finance.credit_status not null default 'open',
  note text
);

comment on table finance.credits is
  'D37, D81, D94: a credit is not cash, is non-transferable and expires.';

create index if not exists credits_student_idx on finance.credits (student_id, status);

create table if not exists finance.deferments (
  id uuid primary key default gen_random_uuid(),
  student_id uuid not null references core.profiles(user_id) on delete cascade,
  programme_id uuid not null references catalogue.programmes(id) on delete cascade,
  from_run uuid references catalogue.level_runs(id) on delete set null,
  to_intake uuid references catalogue.intakes(id) on delete set null,
  created_at timestamptz not null default now(),
  unique (student_id, programme_id)
);

comment on table finance.deferments is
  'D53: one deferment per programme, between levels only; the paid fee is held.';

create table if not exists finance.repeat_fees (
  id uuid primary key default gen_random_uuid(),
  student_id uuid not null references core.profiles(user_id) on delete cascade,
  level_run_id uuid not null references catalogue.level_runs(id) on delete cascade,
  level catalogue.level_code not null,
  amount numeric(12, 2) not null check (amount >= 0),
  credited_from uuid references finance.credits(id),
  created_at timestamptz not null default now(),
  unique (student_id, level_run_id)
);

comment on table finance.repeat_fees is
  'D81: a repeater pays half the level fee; a next-level installment already paid becomes a credit.';

create or replace function finance.refund_percent(p_payment uuid, p_on date default current_date)
returns numeric
language plpgsql
stable
security definer
set search_path = catalogue, finance, pg_temp
as $$
declare
  v_pay finance.payments;
  v_inv finance.invoices;
  v_run catalogue.level_runs;
  v_half_days integer := coalesce(core.get_setting_int('finance.refund_half_weeks'), 2) * 7;
  v_legal_days integer := 0;
  v_cooling_days integer := 0;
  v_pct numeric := 0;
begin
  select * into v_pay from finance.payments where id = p_payment;
  if v_pay.id is null then
    raise exception 'Unknown payment %', p_payment using errcode = '23503';
  end if;
  select * into v_inv from finance.invoices where id = v_pay.invoice_id;
  select * into v_run from catalogue.level_runs where id = v_inv.level_run_id;

  -- The Academy band, measured from the level start (a direct entrant from the April start).
  if p_on < v_run.starts_on then
    v_pct := 100;
  elsif p_on <= v_run.starts_on + v_half_days then
    v_pct := 50;
  else
    v_pct := 0;
  end if;

  if v_inv.buyer_country is not null then
    select r.consumer_min_refund_days, r.cooling_off_days
      into v_legal_days, v_cooling_days
      from finance.country_rules r where r.country = v_inv.buyer_country;
  end if;

  -- The longer of the Academy band and the buyer country's legal minimum (D78).
  if coalesce(v_cooling_days, 0) > 0 and p_on <= v_pay.paid_at::date + v_cooling_days then
    v_pct := 100;
  elsif coalesce(v_legal_days, 0) > 0 and p_on <= v_run.starts_on + v_legal_days then
    v_pct := greatest(v_pct, 50);
  end if;

  return v_pct;
end;
$$;

comment on function finance.refund_percent(uuid, date) is
  'D53, D78: 100% before the level starts, 50% in its first two weeks, 0% after, and the longer legal minimum.';

create or replace function finance.approve_refund(p_payment uuid, p_reason text)
returns uuid
language plpgsql
security definer
set search_path = core, finance, audit, pg_temp
as $$
declare
  v_pay finance.payments;
  v_pct numeric;
  v_band finance.refund_band;
  v_amount numeric(12, 2);
  v_id uuid;
begin
  if not core.has_any_role(array['FinanceOfficer', 'SuperAdmin']::core.role_type[]) then
    raise exception 'Only the Finance Officer approves a refund (D53)' using errcode = '42501';
  end if;

  select * into v_pay from finance.payments where id = p_payment;
  if v_pay.id is null then
    raise exception 'Unknown payment %', p_payment using errcode = '23503';
  end if;

  v_pct := finance.refund_percent(p_payment);
  v_band := case when v_pct >= 100 then 'full' when v_pct > 0 then 'half' else 'none' end;

  if v_pct = 0 then
    raise exception 'This payment is outside the refund bands (D53)' using errcode = '23514';
  end if;

  v_amount := round(v_pay.amount * v_pct / 100, 2);

  insert into finance.refunds (payment_id, band, amount, currency, reason, approved_by)
  values (p_payment, v_band, v_amount, v_pay.currency, p_reason, core.current_actor())
  returning id into v_id;

  perform audit.log('finance.refund_approved', 'refund', v_id::text, null,
                    jsonb_build_object('payment', p_payment, 'band', v_band, 'amount', v_amount));
  perform core.emit_event('refund.approved', 1, 'refund', v_id,
    jsonb_build_object('payment', p_payment, 'amount', v_amount, 'band', v_band));
  return v_id;
end;
$$;

create or replace function finance.pay_refund(p_refund uuid)
returns text
language plpgsql
security definer
set search_path = core, finance, audit, pg_temp
as $$
declare
  v_refund finance.refunds;
  v_ref text;
begin
  if not core.has_any_role(array['FinanceOfficer', 'SuperAdmin']::core.role_type[]) then
    raise exception 'Only the Finance Officer pays a refund (D53)' using errcode = '42501';
  end if;

  select * into v_refund from finance.refunds where id = p_refund;
  if v_refund.id is null then
    raise exception 'Unknown refund %', p_refund using errcode = '23503';
  end if;
  if v_refund.status <> 'approved' then
    raise exception 'Only an approved refund is paid' using errcode = '23514';
  end if;

  v_ref := finance.next_number('refund', finance.fiscal_year());

  update finance.refunds
     set status = 'paid', paid_at = now(), receipt_ref = v_ref
   where id = p_refund;

  if v_refund.band = 'full' then
    update finance.payments set status = 'refunded' where id = v_refund.payment_id;
  end if;

  perform audit.log('finance.refund_paid', 'refund', p_refund::text, null,
                    jsonb_build_object('receipt', v_ref, 'amount', v_refund.amount));
  perform core.emit_event('refund.paid', 1, 'refund', p_refund,
    jsonb_build_object('receipt', v_ref, 'amount', v_refund.amount));
  return v_ref;
end;
$$;

create or replace function finance.issue_credit(
  p_student uuid,
  p_source finance.credit_source,
  p_amount numeric,
  p_note text default null,
  p_expires_on date default null
)
returns uuid
language plpgsql
security definer
set search_path = core, finance, audit, pg_temp
as $$
declare
  v_id uuid;
  v_months integer := coalesce(core.get_setting_int('finance.credit_expiry_months'), 12);
begin
  if p_amount is null or p_amount <= 0 then
    raise exception 'A credit is greater than zero' using errcode = '23514';
  end if;

  insert into finance.credits (student_id, source, amount, expires_at, note)
  values (p_student, p_source, p_amount,
          coalesce(p_expires_on::timestamptz, now() + make_interval(months => v_months)), p_note)
  returning id into v_id;

  perform audit.log('finance.credit_issued', 'credit', v_id::text, null,
                    jsonb_build_object('student', p_student, 'source', p_source, 'amount', p_amount));
  perform core.emit_event('credit.issued', 1, 'credit', v_id,
    jsonb_build_object('student', p_student, 'source', p_source, 'amount', p_amount));
  return v_id;
end;
$$;

-- D37: a referral credit never stacks with a promotion on the same invoice.
create or replace function finance.apply_credit(p_invoice uuid, p_credit uuid)
returns numeric
language plpgsql
security definer
set search_path = core, finance, audit, pg_temp
as $$
declare
  v_inv finance.invoices;
  v_credit finance.credits;
  v_apply numeric(12, 2);
begin
  select * into v_inv from finance.invoices where id = p_invoice for update;
  if v_inv.id is null then
    raise exception 'Unknown invoice %', p_invoice using errcode = '23503';
  end if;
  if v_inv.status <> 'open' then
    raise exception 'A credit applies to an open invoice only' using errcode = '23514';
  end if;

  select * into v_credit from finance.credits where id = p_credit for update;
  if v_credit.id is null then
    raise exception 'Unknown credit %', p_credit using errcode = '23503';
  end if;
  if v_credit.status <> 'open' then
    raise exception 'This credit is already applied or expired' using errcode = '23514';
  end if;
  if v_credit.expires_at is not null and v_credit.expires_at < now() then
    raise exception 'This credit has expired' using errcode = '23514';
  end if;
  if v_credit.student_id <> v_inv.student_id then
    raise exception 'A credit belongs to one student and is not transferable (D77)' using errcode = '42501';
  end if;

  if v_credit.source = 'referral' and exists (
    select 1 from finance.promotion_uses u where u.invoice_id = p_invoice
  ) then
    raise exception 'A referral credit does not stack with a promotion (D77)' using errcode = '23514';
  end if;

  v_apply := least(v_credit.amount, v_inv.total);

  update finance.invoices
     set credit_total = credit_total + v_apply,
         total = greatest(total - v_apply, 0)
   where id = p_invoice;

  if v_apply >= v_credit.amount then
    update finance.credits set status = 'applied', applied_to_invoice = p_invoice where id = p_credit;
  else
    update finance.credits set amount = amount - v_apply, applied_to_invoice = p_invoice where id = p_credit;
  end if;

  perform audit.log('finance.credit_applied', 'invoice', p_invoice::text, null,
                    jsonb_build_object('credit', p_credit, 'amount', v_apply));
  return v_apply;
end;
$$;

-- D53: one deferment per programme, between levels only.
create or replace function finance.request_deferment(
  p_student uuid,
  p_programme uuid,
  p_to_intake uuid,
  p_from_run uuid default null,
  p_consolidation boolean default false
)
returns uuid
language plpgsql
security definer
set search_path = catalogue, finance, audit, pg_temp
as $$
declare
  v_id uuid;
begin
  if core.current_actor() <> p_student
     and not core.has_any_role(array['Registrar', 'FinanceOfficer', 'SuperAdmin']::core.role_type[]) then
    raise exception 'Only the student or the Registrar defers a place (D53)' using errcode = '42501';
  end if;

  if p_consolidation then
    -- A deferral under D94 does not use the one deferment (D53, D94).
    perform audit.log('finance.deferment_consolidation', 'student', p_student::text, null,
                      jsonb_build_object('to_intake', p_to_intake));
    return null;
  end if;

  if p_from_run is not null and exists (
    select 1 from catalogue.student_level_progress pr
     where pr.student_id = p_student and pr.level_run_id = p_from_run
       and pr.result = 'in_progress'
  ) then
    raise exception 'A deferment happens between levels, not inside one (D53)' using errcode = '23514';
  end if;

  insert into finance.deferments (student_id, programme_id, from_run, to_intake)
  values (p_student, p_programme, p_from_run, p_to_intake)
  returning id into v_id;

  perform audit.log('finance.deferment', 'student', p_student::text, null,
                    jsonb_build_object('programme', p_programme, 'to_intake', p_to_intake));
  perform core.emit_event('student.deferred', 1, 'student', p_student,
    jsonb_build_object('programme', p_programme, 'to_intake', p_to_intake));
  return v_id;
end;
$$;

-- D81: half the level fee, and a paid next-level installment becomes a credit.
create or replace function finance.charge_repeat_fee(
  p_student uuid,
  p_level_run uuid,
  p_next_level_invoice uuid default null
)
returns uuid
language plpgsql
security definer
set search_path = core, catalogue, finance, audit, pg_temp
as $$
declare
  v_run catalogue.level_runs;
  v_cohort catalogue.cohorts;
  v_pct numeric := coalesce(core.get_setting_numeric('finance.repeat_fee_pct'), 50);
  v_fee numeric(12, 2);
  v_credit uuid;
  v_id uuid;
begin
  if not core.has_any_role(array['FinanceOfficer', 'SuperAdmin']::core.role_type[]) then
    raise exception 'Only the Finance Officer records a repeat fee (D81)' using errcode = '42501';
  end if;

  select * into v_run from catalogue.level_runs where id = p_level_run;
  if v_run.id is null then
    raise exception 'Unknown level run %', p_level_run using errcode = '23503';
  end if;
  select * into v_cohort from catalogue.cohorts where id = v_run.cohort_id;

  v_fee := round(finance.level_fee(v_cohort.programme_id, v_run.level, v_cohort.intake_id) * v_pct / 100, 2);

  if p_next_level_invoice is not null then
    v_credit := finance.issue_credit(p_student, 'provisional_fail',
      coalesce((select total from finance.invoices where id = p_next_level_invoice), 0),
      'Next-level installment carried against the repeat fee (D81)');
  end if;

  insert into finance.repeat_fees (student_id, level_run_id, level, amount, credited_from)
  values (p_student, p_level_run, v_run.level, v_fee, v_credit)
  on conflict (student_id, level_run_id) do update set amount = excluded.amount
  returning id into v_id;

  perform audit.log('finance.repeat_fee', 'student', p_student::text, null,
                    jsonb_build_object('run', p_level_run, 'amount', v_fee, 'credit', v_credit));
  return v_id;
end;
$$;

-- C: a leave holds the paid installment as credit and the price lock holds for 12 months.
create or replace function finance.hold_as_leave_credit(p_invoice uuid)
returns uuid
language plpgsql
security definer
set search_path = core, finance, audit, pg_temp
as $$
declare
  v_inv finance.invoices;
  v_id uuid;
  v_months integer := coalesce(core.get_setting_int('finance.leave_price_lock_months'), 12);
begin
  if not core.has_any_role(array['FinanceOfficer', 'SuperAdmin']::core.role_type[]) then
    raise exception 'Only the Finance Officer holds an installment as credit (C)' using errcode = '42501';
  end if;

  select * into v_inv from finance.invoices where id = p_invoice;
  if v_inv.id is null then
    raise exception 'Unknown invoice %', p_invoice using errcode = '23503';
  end if;
  if v_inv.status <> 'paid' then
    raise exception 'Only a paid installment is held as credit' using errcode = '23514';
  end if;

  v_id := finance.issue_credit(v_inv.student_id, 'leave', v_inv.total,
                               'Leave: the paid installment is held (C)',
                               (now() + make_interval(months => v_months))::date);

  perform audit.log('finance.leave_credit', 'invoice', p_invoice::text, null,
                    jsonb_build_object('credit', v_id, 'months', v_months));
  return v_id;
end;
$$;
