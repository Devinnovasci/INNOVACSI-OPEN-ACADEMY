-- F: the jobs, each idempotent and safe to run twice (Pack S7, CF7).

-- A payment the gateway has not confirmed inside the polling window (CF7).
create or replace function finance.job_gateway_poll()
returns integer
language plpgsql
security definer
set search_path = core, finance, pg_temp
as $$
declare
  v_count integer;
begin
  select count(*) into v_count
    from finance.payments
   where status = 'pending'
     and created_at < now() - interval '15 minutes';

  if v_count > 0 then
    perform core.create_task(
      'Poll the gateway for ' || v_count || ' unconfirmed payment(s)',
      'FinanceOfficer',
      'A missed gateway event is recovered by the 15-minute polling check (CF7).',
      now() + interval '1 hour',
      'finance_gateway_poll');
  end if;

  return v_count;
end;
$$;

create or replace function finance.job_reconcile_daily()
returns integer
language plpgsql
security definer
set search_path = core, finance, pg_temp
as $$
begin
  return finance.reconcile_day(current_date - 1);
end;
$$;

-- Reminders 7, 3 and 1 days before the due date (D12).
create or replace function finance.job_invoice_reminders()
returns integer
language plpgsql
security definer
set search_path = core, finance, pg_temp
as $$
declare
  v_days integer;
  v_count integer;
  v_total integer := 0;
begin
  foreach v_days in array array[7, 3, 1]
  loop
    select count(*) into v_count
      from finance.invoices
     where status = 'open' and due_on - current_date = v_days;

    if v_count > 0 then
      perform core.create_task(
        'Send ' || v_count || ' invoice reminder(s) at ' || v_days || ' day(s)',
        'FinanceOfficer',
        'Reminders go by email and SMS before the due date (D12).',
        now(),
        'finance_invoice_reminders');
      v_total := v_total + v_count;
    end if;
  end loop;
  return v_total;
end;
$$;

-- Access is restricted only after the grace period, and never while a payment is awaiting confirmation.
create or replace function finance.overdue_invoices()
returns table (invoice_id uuid, student_id uuid, level_run_id uuid, days_overdue integer)
language sql
stable
security definer
set search_path = core, finance, pg_temp
as $$
  select i.id, i.student_id, i.level_run_id, current_date - i.due_on
  from finance.invoices i
  where i.status = 'open'
    and i.student_id is not null
    and i.due_on + coalesce(core.get_setting_int('finance.access_restrict_days'), 3) < current_date
    and not exists (select 1 from finance.payments p
                     where p.invoice_id = i.id and p.status = 'pending');
$$;

create or replace function finance.restrict_for_nonpayment(p_invoice uuid)
returns void
language plpgsql
security definer
set search_path = core, catalogue, finance, audit, pg_temp
as $$
declare
  v_inv finance.invoices;
  v_progress uuid;
begin
  if not core.has_any_role(array['FinanceOfficer', 'Registrar', 'SuperAdmin']::core.role_type[]) then
    raise exception 'Only Finance or the Registrar restricts access for non-payment (D12)' using errcode = '42501';
  end if;

  select * into v_inv from finance.invoices where id = p_invoice;
  if v_inv.id is null then
    raise exception 'Unknown invoice %', p_invoice using errcode = '23503';
  end if;
  if exists (select 1 from finance.payments where invoice_id = p_invoice and status = 'pending') then
    raise exception 'Access is unchanged while a payment awaits confirmation (D12)' using errcode = '23514';
  end if;

  v_progress := finance.progress_for(v_inv.student_id, v_inv.level_run_id);
  if v_progress is not null then
    perform catalogue.set_progress_access(v_progress, 'restricted');
  end if;

  perform audit.log('finance.access_restricted', 'invoice', p_invoice::text, null,
                    jsonb_build_object('student', v_inv.student_id, 'due_on', v_inv.due_on));
  perform core.emit_event('access.restricted', 1, 'invoice', p_invoice,
    jsonb_build_object('student', v_inv.student_id, 'reason', 'non_payment'));
end;
$$;

create or replace function finance.job_access_restriction()
returns integer
language plpgsql
security definer
set search_path = core, finance, pg_temp
as $$
declare
  v_count integer;
begin
  select count(*) into v_count from finance.overdue_invoices();

  if v_count > 0 then
    perform core.create_task(
      'Restrict access on ' || v_count || ' overdue invoice(s)',
      'FinanceOfficer',
      'Access becomes restricted 3 days after the due date unless a payment awaits confirmation (D12).',
      now(),
      'finance_access_restriction');
  end if;
  return v_count;
end;
$$;

create or replace function finance.job_credit_expiry()
returns integer
language plpgsql
security definer
set search_path = finance, pg_temp
as $$
declare
  v_count integer;
begin
  update finance.credits
     set status = 'expired'
   where status = 'open' and expires_at is not null and expires_at < now();
  get diagnostics v_count = row_count;
  return v_count;
end;
$$;

create or replace function finance.job_referral_release()
returns integer
language plpgsql
security definer
set search_path = finance, pg_temp
as $$
declare
  v_row record;
  v_count integer := 0;
begin
  for v_row in select id from finance.referrals where status in ('registered', 'enrolled', 'paid')
  loop
    begin
      perform finance.release_referral_credit(v_row.id);
      v_count := v_count + 1;
    exception when others then
      -- Not yet eligible: the next run tries again.
      null;
    end;
  end loop;
  return v_count;
end;
$$;

create or replace function finance.job_scholarship_budget()
returns integer
language plpgsql
security definer
set search_path = catalogue, finance, pg_temp
as $$
declare
  v_row record;
  v_count integer := 0;
begin
  for v_row in
    select distinct s.intake_id
      from finance.scholarships s
     where s.status = 'decided' and s.intake_id is not null
  loop
    if (finance.scholarship_budget(v_row.intake_id) ->> 'awards')::numeric
       > (finance.scholarship_budget(v_row.intake_id) ->> 'allowed')::numeric then
      perform core.create_task(
        'Scholarship awards exceed the intake budget',
        'AcademicDirector',
        'The 10% cap holds unless the Academic Director raises it (D36). Intake ' || v_row.intake_id,
        now(),
        'finance_scholarship_budget');
      v_count := v_count + 1;
    end if;
  end loop;
  return v_count;
end;
$$;

-- Teaching pay is due after the final result date; a build fee is overdue at 12 months (D88).
create or replace function finance.job_payables_due()
returns integer
language plpgsql
security definer
set search_path = catalogue, finance, pg_temp
as $$
declare
  v_count integer;
  v_late integer;
begin
  select count(*) into v_count
    from finance.payables
   where status = 'due' and due_after <= current_date;

  if v_count > 0 then
    perform core.create_task(
      v_count || ' payable(s) due for a payout batch',
      'FinanceOfficer',
      'Teaching, marking and moderation pay falls due after the final result date (D13).',
      now(),
      'finance_payables_due');
  end if;

  select count(*) into v_late
    from catalogue.courses c
   where c.published_at is not null
     and c.published_at < now() - make_interval(months => coalesce(core.get_setting_int('finance.build_fee_overdue_months'), 12))
     and not exists (select 1 from finance.payables p where p.course_id = c.id and p.kind = 'build_fee');

  if v_late > 0 then
    perform core.create_task(
      v_late || ' build fee(s) overdue',
      'FinanceOfficer',
      'A build fee is paid within 12 months of the course being confirmed (D88).',
      now(),
      'finance_payables_due');
  end if;

  return v_count + v_late;
end;
$$;

create or replace function finance.job_margin_report()
returns integer
language plpgsql
security definer
set search_path = finance, pg_temp
as $$
declare
  v_row record;
  v_count integer := 0;
begin
  for v_row in select distinct level_run_id from finance.invoices
  loop
    perform finance.refresh_run_cost(v_row.level_run_id, null, false);
    v_count := v_count + 1;
  end loop;
  return v_count;
end;
$$;

create or replace function finance.job_accounting_export()
returns integer
language plpgsql
security definer
set search_path = core, finance, pg_temp
as $$
declare
  v_rows integer;
begin
  select count(*) into v_rows
    from finance.accounting_export((date_trunc('month', current_date) - interval '1 month')::date);
  return v_rows;
end;
$$;
