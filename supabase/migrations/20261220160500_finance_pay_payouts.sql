-- F7: the rate card, contracts, payables and payout batches under the two-person rule
-- (D13, D87, D88, CF7).

create table if not exists finance.rate_cards (
  id uuid primary key default gen_random_uuid(),
  item text not null,
  base numeric(12, 2) not null default 0 check (base >= 0),
  per_student numeric(12, 2) not null default 0 check (per_student >= 0),
  effective_from date not null default current_date,
  updated_by uuid references core.profiles(user_id),
  created_at timestamptz not null default now(),
  unique (item, effective_from)
);

comment on table finance.rate_cards is
  'D13: the teaching rate card, owned by the Finance Officer and stored as data.';

create table if not exists finance.retainers (
  id uuid primary key default gen_random_uuid(),
  role_type core.role_type not null,
  amount numeric(12, 2) not null check (amount >= 0),
  tier text not null default 'A',
  effective_from date not null default current_date,
  unique (role_type, effective_from)
);

comment on table finance.retainers is
  'D87: monthly retainers by role, anchored to Nigerian salary data and reviewed each intake.';

create table if not exists finance.contracts (
  id uuid primary key default gen_random_uuid(),
  person_id uuid not null references core.profiles(user_id) on delete cascade,
  role_type core.role_type not null,
  kind finance.contract_kind not null default 'to_be_confirmed',
  version text not null,
  signed_at timestamptz,
  licence_terms_ref text,
  recorded_by uuid references core.profiles(user_id),
  created_at timestamptz not null default now(),
  unique (person_id, role_type, version)
);

comment on table finance.contracts is
  'D13, §19A: the Finance Officer records each contract; legal text comes from group K.';

create table if not exists finance.payout_batches (
  id uuid primary key default gen_random_uuid(),
  prepared_by uuid not null references core.profiles(user_id),
  approved_by uuid references core.profiles(user_id),
  status finance.batch_status not null default 'prepared',
  total numeric(14, 2) not null default 0,
  statements jsonb not null default '[]'::jsonb,
  created_at timestamptz not null default now(),
  approved_at timestamptz,
  paid_at timestamptz
);

comment on table finance.payout_batches is
  'CF7: the Finance Officer prepares and the Academic Director approves; nobody does both.';

create table if not exists finance.payables (
  id uuid primary key default gen_random_uuid(),
  person_id uuid not null references core.profiles(user_id) on delete cascade,
  kind finance.payable_kind not null,
  level_run_id uuid references catalogue.level_runs(id) on delete set null,
  course_id uuid references catalogue.courses(id) on delete set null,
  amount numeric(12, 2) not null check (amount >= 0),
  basis jsonb not null default '{}'::jsonb,
  due_after date,
  status finance.payable_status not null default 'due',
  batch_id uuid references finance.payout_batches(id) on delete set null,
  created_at timestamptz not null default now()
);

comment on table finance.payables is
  'D13, D88: teaching pay follows the rate card and is due after the final result date.';

create unique index if not exists payables_build_fee_once_idx on finance.payables (person_id, course_id)
  where kind = 'build_fee';

create index if not exists payables_due_idx on finance.payables (status, due_after);

create or replace function finance.rate_value(p_item text, p_on date default current_date)
returns finance.rate_cards
language sql
stable
security definer
set search_path = finance, pg_temp
as $$
  select * from finance.rate_cards
   where item = p_item and effective_from <= p_on
   order by effective_from desc
   limit 1;
$$;

-- "Enrolled" means admitted and fee-cleared when the run was activated (D13).
create or replace function finance.enrolled_count(p_run uuid)
returns integer
language sql
stable
security definer
set search_path = catalogue, pg_temp
as $$
  select count(*)::integer
    from catalogue.student_level_progress
   where level_run_id = p_run
     and access in ('fee_cleared', 'full')
     and status in ('active', 'completed');
$$;

create or replace function finance.final_result_date(p_run uuid)
returns date
language sql
stable
security definer
set search_path = catalogue, assessment, pg_temp
as $$
  select greatest(
    coalesce((select max(r.final_on) from assessment.results r where r.level_run_id = p_run),
             (select results_on from catalogue.level_runs where id = p_run)),
    (select results_on from catalogue.level_runs where id = p_run)
  );
$$;

comment on function finance.final_result_date(uuid) is
  'D13: teaching pay is due after the final result date, so remarking is done first.';

-- The rate card in one call, including light mode under the threshold (D74).
create or replace function finance.payable_amount(
  p_kind finance.payable_kind,
  p_run uuid default null,
  p_count integer default 0
)
returns numeric
language plpgsql
stable
security definer
set search_path = core, finance, pg_temp
as $$
declare
  v_light integer := coalesce(core.get_setting_int('finance.light_mode_students'), 8);
  v_enrolled integer := case when p_run is null then 0 else finance.enrolled_count(p_run) end;
  v_card finance.rate_cards;
begin
  if p_kind = 'teaching' then
    if v_enrolled < v_light then
      v_card := finance.rate_value('instructor_light');
      return coalesce(v_card.base, 0);
    end if;
    v_card := finance.rate_value('instructor');
    return coalesce(v_card.base, 0) + coalesce(v_card.per_student, 0) * v_enrolled;
  elsif p_kind = 'mentor' then
    v_card := finance.rate_value('mentor');
    return coalesce(v_card.base, 0) + coalesce(v_card.per_student, 0) * v_enrolled;
  elsif p_kind = 'marking' then
    v_card := finance.rate_value('marking');
    return coalesce(v_card.base, 0) * p_count;
  elsif p_kind = 'moderation' then
    v_card := finance.rate_value('moderation');
    return coalesce(v_card.base, 0) * p_count;
  elsif p_kind = 'invigilation' then
    v_card := finance.rate_value('invigilation');
    return coalesce(v_card.base, 0) * p_count;
  elsif p_kind = 'build_fee' then
    v_card := finance.rate_value('build_fee');
    return coalesce(v_card.base, 0);
  end if;
  return 0;
end;
$$;

comment on function finance.payable_amount(finance.payable_kind, uuid, integer) is
  'D13: an instructor in a run under 8 students earns the flat light-mode fee.';

create or replace function finance.create_payable(
  p_person uuid,
  p_kind finance.payable_kind,
  p_run uuid default null,
  p_course uuid default null,
  p_count integer default 0,
  p_due_after date default null
)
returns uuid
language plpgsql
security definer
set search_path = core, catalogue, finance, audit, pg_temp
as $$
declare
  v_amount numeric(12, 2);
  v_due date;
  v_id uuid;
begin
  if not core.has_any_role(array['FinanceOfficer', 'SuperAdmin']::core.role_type[]) then
    raise exception 'Only the Finance Officer records a payable (D13)' using errcode = '42501';
  end if;

  v_amount := finance.payable_amount(p_kind, p_run, p_count);
  if v_amount <= 0 then
    raise exception 'The rate card gives no amount for % (D13)', p_kind using errcode = '23514';
  end if;

  v_due := coalesce(p_due_after,
                    case when p_run is null then current_date else finance.final_result_date(p_run) end);

  insert into finance.payables (person_id, kind, level_run_id, course_id, amount, due_after, basis)
  values (p_person, p_kind, p_run, p_course, v_amount, v_due,
          jsonb_build_object('count', p_count, 'enrolled', finance.enrolled_count(p_run)))
  returning id into v_id;

  perform audit.log('finance.payable_created', 'payable', v_id::text, null,
                    jsonb_build_object('person', p_person, 'kind', p_kind, 'amount', v_amount,
                                       'due_after', v_due));
  perform core.emit_event('payable.created', 1, 'payable', v_id,
    jsonb_build_object('person', p_person, 'kind', p_kind, 'amount', v_amount));
  return v_id;
end;
$$;

create or replace function finance.record_contract(
  p_person uuid,
  p_role core.role_type,
  p_kind finance.contract_kind,
  p_version text,
  p_licence_ref text default null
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
    raise exception 'Only the Finance Officer records a contract (D13)' using errcode = '42501';
  end if;
  if not coalesce(core.get_setting_bool('finance.contract_gate_open'), false) then
    raise exception 'No contract is signed until the accountant advises on withholding tax and status (Gate L4)'
      using errcode = '23514';
  end if;

  insert into finance.contracts (person_id, role_type, kind, version, signed_at, licence_terms_ref, recorded_by)
  values (p_person, p_role, p_kind, p_version, now(), p_licence_ref, core.current_actor())
  on conflict (person_id, role_type, version) do update set signed_at = now()
  returning id into v_id;

  perform audit.log('finance.contract_recorded', 'contract', v_id::text, null,
                    jsonb_build_object('person', p_person, 'role', p_role, 'version', p_version));
  return v_id;
end;
$$;

create or replace function finance.prepare_payout_batch(p_payables uuid[])
returns uuid
language plpgsql
security definer
set search_path = core, finance, audit, pg_temp
as $$
declare
  v_id uuid;
  v_total numeric(14, 2);
begin
  if not core.has_any_role(array['FinanceOfficer', 'SuperAdmin']::core.role_type[]) then
    raise exception 'Only the Finance Officer prepares a payout batch (CF7)' using errcode = '42501';
  end if;

  if exists (select 1 from finance.payables where id = any(p_payables) and status <> 'due') then
    raise exception 'A payable is batched once' using errcode = '23514';
  end if;

  select coalesce(sum(amount), 0) into v_total from finance.payables where id = any(p_payables);

  insert into finance.payout_batches (prepared_by, total, statements)
  select core.current_actor(), v_total,
         coalesce(jsonb_agg(jsonb_build_object('person', person_id, 'kind', kind, 'amount', amount)), '[]'::jsonb)
    from finance.payables where id = any(p_payables)
  returning id into v_id;

  update finance.payables set status = 'in_batch', batch_id = v_id where id = any(p_payables);

  perform audit.log('finance.batch_prepared', 'payout_batch', v_id::text, null,
                    jsonb_build_object('total', v_total, 'count', cardinality(p_payables)));
  return v_id;
end;
$$;

-- CF7: two people per batch; the approver is never the preparer.
create or replace function finance.approve_payout_batch(p_batch uuid)
returns void
language plpgsql
security definer
set search_path = core, finance, audit, pg_temp
as $$
declare
  v_batch finance.payout_batches;
begin
  if not core.has_role('AcademicDirector') then
    raise exception 'The Academic Director approves a payout batch (CF7)' using errcode = '42501';
  end if;

  select * into v_batch from finance.payout_batches where id = p_batch for update;
  if v_batch.id is null then
    raise exception 'Unknown payout batch %', p_batch using errcode = '23503';
  end if;
  if v_batch.prepared_by = core.current_actor() then
    raise exception 'Nobody prepares and approves the same batch (CF7)' using errcode = '23514';
  end if;
  if v_batch.status <> 'prepared' then
    raise exception 'Only a prepared batch is approved' using errcode = '23514';
  end if;

  update finance.payout_batches
     set status = 'approved', approved_by = core.current_actor(), approved_at = now()
   where id = p_batch;

  perform audit.log('finance.batch_approved', 'payout_batch', p_batch::text, null,
                    jsonb_build_object('total', v_batch.total));
  perform core.emit_event('payout.approved', 1, 'payout_batch', p_batch,
    jsonb_build_object('total', v_batch.total));
end;
$$;

-- Gate L8d: no payout is made before the rail passes.
create or replace function finance.pay_payout_batch(p_batch uuid)
returns void
language plpgsql
security definer
set search_path = core, finance, audit, pg_temp
as $$
declare
  v_batch finance.payout_batches;
begin
  if not core.has_any_role(array['FinanceOfficer', 'SuperAdmin']::core.role_type[]) then
    raise exception 'Only the Finance Officer pays a batch (CF7)' using errcode = '42501';
  end if;

  select * into v_batch from finance.payout_batches where id = p_batch for update;
  if v_batch.id is null then
    raise exception 'Unknown payout batch %', p_batch using errcode = '23503';
  end if;
  if v_batch.status <> 'approved' then
    raise exception 'Only an approved batch is paid (CF7)' using errcode = '23514';
  end if;
  if not coalesce(core.get_setting_bool('finance.payout_gate_open'), false) then
    raise exception 'No payout is made until the payout rail passes Gate L8d (CF7)' using errcode = '23514';
  end if;

  update finance.payout_batches set status = 'paid', paid_at = now() where id = p_batch;
  update finance.payables set status = 'paid' where batch_id = p_batch;

  perform audit.log('finance.batch_paid', 'payout_batch', p_batch::text, null,
                    jsonb_build_object('total', v_batch.total));
  perform core.emit_event('payout.paid', 1, 'payout_batch', p_batch,
    jsonb_build_object('total', v_batch.total));
end;
$$;

create or replace function finance.monthly_payroll(p_on date default current_date)
returns numeric
language sql
stable
security definer
set search_path = finance, pg_temp
as $$
  select coalesce(sum(amount), 0)
  from (select distinct on (role_type) amount
          from finance.retainers
         where effective_from <= p_on
         order by role_type, effective_from desc) latest;
$$;

comment on function finance.monthly_payroll(date) is
  'D87: the fixed monthly cost, read from the retainers table, never from code.';
