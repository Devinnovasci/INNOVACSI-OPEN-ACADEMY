-- F8: the cost register, run costs, the viability dashboard and the accounting export
-- (D74, CF22).

create table if not exists finance.cost_register (
  id uuid primary key default gen_random_uuid(),
  item text not null,
  amount numeric(14, 2) not null check (amount >= 0),
  period text not null default 'month',
  tier text,
  recorded_by uuid references core.profiles(user_id),
  created_at timestamptz not null default now()
);

comment on table finance.cost_register is
  'D74: the Finance Officer records the rate card, the retainers and each run''s costs; they never block a run.';

create table if not exists finance.run_costs (
  level_run_id uuid primary key references catalogue.level_runs(id) on delete cascade,
  direct_cost numeric(14, 2) not null default 0,
  revenue numeric(14, 2) not null default 0,
  margin numeric(14, 2) not null default 0,
  light_mode boolean not null default false,
  continuity boolean not null default false,
  updated_at timestamptz not null default now()
);

comment on table finance.run_costs is
  'D74: the margin dashboard is information; the run decision stays with group B.';

create table if not exists finance.accounting_exports (
  id uuid primary key default gen_random_uuid(),
  month date not null,
  format text not null default 'csv',
  rows integer not null default 0,
  generated_by uuid references core.profiles(user_id),
  generated_at timestamptz not null default now(),
  unique (month, format)
);

comment on table finance.accounting_exports is
  'CF22: a monthly ledger export for the accounting system; the Academy ledger stays the source.';

create or replace function finance.record_cost(
  p_item text,
  p_amount numeric,
  p_period text default 'month',
  p_tier text default null
)
returns uuid
language plpgsql
security definer
set search_path = core, finance, audit, pg_temp
as $$
declare
  v_id uuid;
begin
  if not core.has_any_role(array['FinanceOfficer', 'SuperAdmin']::core.role_type[]) then
    raise exception 'Only the Finance Officer records a cost (D74)' using errcode = '42501';
  end if;

  insert into finance.cost_register (item, amount, period, tier, recorded_by)
  values (p_item, p_amount, p_period, p_tier, core.current_actor())
  returning id into v_id;

  perform audit.log('finance.cost_recorded', 'cost', v_id::text, null,
                    jsonb_build_object('item', p_item, 'amount', p_amount, 'period', p_period));
  return v_id;
end;
$$;

create or replace function finance.refresh_run_cost(
  p_run uuid,
  p_direct_cost numeric default null,
  p_continuity boolean default false
)
returns finance.run_costs
language plpgsql
security definer
set search_path = core, catalogue, finance, audit, pg_temp
as $$
declare
  v_revenue numeric(14, 2);
  v_cost numeric(14, 2);
  v_row finance.run_costs;
begin
  if not core.has_any_role(array['FinanceOfficer', 'AcademicDirector', 'SuperAdmin']::core.role_type[])
     and not core.is_privileged_context() then
    raise exception 'Only Finance and the Academic Director see the margin dashboard (D74)' using errcode = '42501';
  end if;

  select coalesce(sum(total), 0) into v_revenue
    from finance.invoices where level_run_id = p_run and status = 'paid';

  v_cost := coalesce(p_direct_cost,
                     (select coalesce(sum(amount), 0) from finance.payables where level_run_id = p_run));

  insert into finance.run_costs (level_run_id, direct_cost, revenue, margin, light_mode, continuity, updated_at)
  values (p_run, v_cost, v_revenue, v_revenue - v_cost,
          finance.enrolled_count(p_run) < coalesce(core.get_setting_int('finance.light_mode_students'), 8),
          p_continuity, now())
  on conflict (level_run_id) do update
    set direct_cost = excluded.direct_cost, revenue = excluded.revenue, margin = excluded.margin,
        light_mode = excluded.light_mode, continuity = excluded.continuity, updated_at = now()
  returning * into v_row;

  return v_row;
end;
$$;

create or replace function finance.viability()
returns table (level_run_id uuid, programme text, level catalogue.level_code, paid_enrolments integer,
               revenue numeric, direct_cost numeric, margin numeric, light_mode boolean, continuity boolean)
language sql
stable
security definer
set search_path = catalogue, finance, pg_temp
as $$
  select c.level_run_id, p.name, r.level, finance.enrolled_count(c.level_run_id),
         c.revenue, c.direct_cost, c.margin, c.light_mode, c.continuity
  from finance.run_costs c
  join catalogue.level_runs r on r.id = c.level_run_id
  join catalogue.cohorts ch on ch.id = r.cohort_id
  join catalogue.programmes p on p.id = ch.programme_id;
$$;

-- CF22: the monthly ledger export, one row per movement.
create or replace function finance.accounting_export(p_month date)
returns table (kind text, reference text, on_date date, amount numeric, currency char(3), direction text)
language plpgsql
security definer
set search_path = core, finance, audit, pg_temp
as $$
declare
  v_start date := date_trunc('month', p_month)::date;
  v_end date := (date_trunc('month', p_month) + interval '1 month - 1 day')::date;
  v_rows integer;
begin
  if not core.has_any_role(array['FinanceOfficer', 'SuperAdmin']::core.role_type[])
     and not core.is_privileged_context() then
    raise exception 'Only the Finance Officer runs the accounting export (CF22)' using errcode = '42501';
  end if;

  return query
    select 'invoice'::text, i.number, i.created_at::date, i.total, i.currency, 'debit'::text
      from finance.invoices i
     where i.created_at::date between v_start and v_end and i.status <> 'void'
    union all
    select 'payment', p.gateway_ref, p.paid_at::date, p.amount, p.currency, 'credit'
      from finance.payments p
     where p.paid_at::date between v_start and v_end and p.status = 'confirmed'
    union all
    select 'refund', coalesce(rf.receipt_ref, rf.id::text), rf.paid_at::date, rf.amount, rf.currency, 'debit'
      from finance.refunds rf
     where rf.paid_at::date between v_start and v_end and rf.status = 'paid'
    union all
    select 'credit_note', cn.number, cn.issued_at::date, cn.amount, 'NGN', 'debit'
      from finance.credit_notes cn
     where cn.issued_at::date between v_start and v_end
    union all
    select 'payable', pb.id::text, pb.due_after, pb.amount, 'NGN', 'debit'
      from finance.payables pb
     where pb.status = 'paid' and pb.due_after between v_start and v_end;

  get diagnostics v_rows = row_count;

  insert into finance.accounting_exports (month, rows, generated_by)
  values (v_start, v_rows, core.current_actor())
  on conflict (month, format) do update set rows = excluded.rows, generated_at = now();

  perform audit.log('finance.accounting_export', 'month', v_start::text, null,
                    jsonb_build_object('rows', v_rows));
  perform core.emit_event('accounting.exported', 1, 'month', gen_random_uuid(),
    jsonb_build_object('month', v_start, 'rows', v_rows));
end;
$$;
