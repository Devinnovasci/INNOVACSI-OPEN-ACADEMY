-- F1: the fee schedule with versions, scope precedence, the price lock, exchange rates and country rules
-- (D12, D82, D91, D78).

create table if not exists finance.exchange_rates (
  id uuid primary key default gen_random_uuid(),
  currency char(3) not null,
  rate numeric(14, 4) not null check (rate > 0),
  set_by uuid not null references core.profiles(user_id),
  effective_from date not null,
  created_at timestamptz not null default now(),
  unique (currency, effective_from)
);

comment on table finance.exchange_rates is
  'The naira value of one unit of a currency, set by the Finance Officer and stored on every payment (D82).';

create table if not exists finance.country_rules (
  country char(2) primary key,
  paid_enrolment_allowed boolean not null default true,
  consumer_min_refund_days integer not null default 0 check (consumer_min_refund_days >= 0),
  cooling_off_days integer not null default 0 check (cooling_off_days >= 0),
  notes text,
  decided_by uuid references core.profiles(user_id),
  decided_at timestamptz not null default now()
);

comment on table finance.country_rules is
  'D78: paid enrolment is open everywhere except a country the gateway or the law blocks. Empty means allowed.';

create table if not exists finance.fee_lines (
  id uuid primary key default gen_random_uuid(),
  scope_type finance.fee_scope not null,
  scope_id uuid,
  level catalogue.level_code,
  intake_id uuid references catalogue.intakes(id) on delete restrict,
  currency char(3) not null,
  amount numeric(12, 2) not null check (amount >= 0),
  tax_category finance.tax_category not null default 'to_be_confirmed',
  tax_rate numeric(5, 2) not null default 0 check (tax_rate >= 0 and tax_rate <= 100),
  tax_inclusive boolean not null default false,
  jurisdiction text not null default 'NG',
  effective_from date not null,
  version_no integer not null,
  superseded_by uuid references finance.fee_lines(id),
  created_by uuid references core.profiles(user_id),
  reason text not null,
  created_at timestamptz not null default now(),
  constraint fee_lines_scope_shape check (
    (scope_type = 'academy' and scope_id is null)
    or (scope_type = 'domain' and scope_id is not null)
    or (scope_type = 'family' and scope_id is not null)
    or (scope_type = 'level' and scope_id is null and level is not null)
    or (scope_type = 'intake' and scope_id is not null and level is not null)
  )
);

comment on table finance.fee_lines is
  'One row per fee version. Old versions are kept and the most specific rule wins (D82). The seeded launch schedule has no author.';

create unique index if not exists fee_lines_key_version_idx
  on finance.fee_lines (scope_type, coalesce(scope_id, '00000000-0000-0000-0000-000000000000'::uuid),
                        coalesce(level, 'beginner'), coalesce(intake_id, '00000000-0000-0000-0000-000000000000'::uuid),
                        currency, version_no);

create index if not exists fee_lines_lookup_idx on finance.fee_lines (currency, effective_from desc);

create table if not exists finance.price_locks (
  id uuid primary key default gen_random_uuid(),
  enrolment_id uuid not null references admissions.enrolments(id) on delete cascade,
  level catalogue.level_code not null,
  fee_line_id uuid not null references finance.fee_lines(id),
  amount numeric(12, 2) not null,
  currency char(3) not null,
  locked_at timestamptz not null default now(),
  unique (enrolment_id, level, currency)
);

comment on table finance.price_locks is
  'D82: an admitted student keeps the level fees in force when admission was finalised.';

create table if not exists finance.terms_acceptances (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references core.profiles(user_id) on delete cascade,
  kind finance.terms_kind not null,
  version text not null,
  accepted_at timestamptz not null default now(),
  unique (user_id, kind, version)
);

comment on table finance.terms_acceptances is
  'D78: the refund, deferment and postponement terms are accepted before payment.';

-- The exchange rate in force on a date, in naira per unit of the currency.
create or replace function finance.exchange_rate(p_currency char(3), p_on date default current_date)
returns numeric
language sql
stable
security definer
set search_path = finance, pg_temp
as $$
  select r.rate
  from finance.exchange_rates r
  where r.currency = p_currency and r.effective_from <= p_on
  order by r.effective_from desc
  limit 1;
$$;

comment on function finance.exchange_rate(char, date) is
  'D82: the stored rate is the naira value of one unit of the currency.';

create or replace function finance.set_exchange_rate(
  p_currency char(3),
  p_rate numeric,
  p_effective_from date default current_date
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
    raise exception 'Only the Finance Officer sets an exchange rate (D82)' using errcode = '42501';
  end if;
  if p_rate is null or p_rate <= 0 then
    raise exception 'An exchange rate is greater than zero' using errcode = '23514';
  end if;

  insert into finance.exchange_rates (currency, rate, set_by, effective_from)
  values (upper(p_currency), p_rate, core.current_actor(), p_effective_from)
  returning id into v_id;

  perform audit.log('finance.exchange_rate', 'exchange_rate', v_id::text, null,
                    jsonb_build_object('currency', upper(p_currency), 'rate', p_rate,
                                       'effective_from', p_effective_from));
  return v_id;
end;
$$;

-- A fee line is never edited: a change adds a version with an effective date (D82).
create or replace function finance.set_fee_line(
  p_scope_type finance.fee_scope,
  p_scope_id uuid,
  p_level catalogue.level_code,
  p_intake_id uuid,
  p_currency char(3),
  p_amount numeric,
  p_effective_from date,
  p_reason text,
  p_tax_category finance.tax_category default 'to_be_confirmed',
  p_tax_rate numeric default 0,
  p_tax_inclusive boolean default false,
  p_jurisdiction text default 'NG'
)
returns uuid
language plpgsql
security definer
set search_path = core, finance, audit, pg_temp
as $$
declare
  v_actor uuid := core.current_actor();
  v_prev finance.fee_lines;
  v_version integer;
  v_pct numeric;
  v_threshold numeric := coalesce(core.get_setting_numeric('finance.fee_change_approval_pct'), 20);
  v_id uuid;
begin
  if not core.has_any_role(array['FinanceOfficer', 'AcademicDirector', 'SuperAdmin']::core.role_type[]) then
    raise exception 'Only the Finance Officer changes a fee, with the Academic Director above the threshold (D82)'
      using errcode = '42501';
  end if;
  if p_amount is null or p_amount < 0 then
    raise exception 'A fee amount is zero or more' using errcode = '23514';
  end if;
  if p_effective_from < current_date then
    raise exception 'A fee change applies from today or a future date (D82)' using errcode = '23514';
  end if;
  if coalesce(btrim(p_reason), '') = '' then
    raise exception 'A fee change carries a reason (D82)' using errcode = '23514';
  end if;

  select * into v_prev
  from finance.fee_lines
  where scope_type = p_scope_type
    and coalesce(scope_id, '00000000-0000-0000-0000-000000000000'::uuid)
        = coalesce(p_scope_id, '00000000-0000-0000-0000-000000000000'::uuid)
    and coalesce(level, 'beginner') = coalesce(p_level, 'beginner')
    and coalesce(intake_id, '00000000-0000-0000-0000-000000000000'::uuid)
        = coalesce(p_intake_id, '00000000-0000-0000-0000-000000000000'::uuid)
    and currency = upper(p_currency)
  order by version_no desc
  limit 1;

  if v_prev.id is not null and v_prev.amount > 0 then
    v_pct := abs(p_amount - v_prev.amount) / v_prev.amount * 100;
    if v_pct > v_threshold and not core.has_role('AcademicDirector') then
      raise exception 'A fee change of more than % percent needs the Academic Director (D82)', v_threshold
        using errcode = '42501';
    end if;
  end if;

  v_version := coalesce(v_prev.version_no, 0) + 1;

  insert into finance.fee_lines (scope_type, scope_id, level, intake_id, currency, amount, tax_category,
                                 tax_rate, tax_inclusive, jurisdiction, effective_from, version_no,
                                 created_by, reason)
  values (p_scope_type, p_scope_id, p_level, p_intake_id, upper(p_currency), p_amount, p_tax_category,
          p_tax_rate, p_tax_inclusive, p_jurisdiction, p_effective_from, v_version, v_actor, p_reason)
  returning id into v_id;

  if v_prev.id is not null then
    update finance.fee_lines set superseded_by = v_id where id = v_prev.id;
  end if;

  perform audit.log('finance.fee_changed', 'fee_line', v_id::text,
                    case when v_prev.id is null then null
                         else jsonb_build_object('amount', v_prev.amount, 'version', v_prev.version_no) end,
                    jsonb_build_object('amount', p_amount, 'currency', upper(p_currency),
                                       'version', v_version, 'effective_from', p_effective_from,
                                       'reason', p_reason));
  perform core.emit_event('fee.changed', 1, 'fee_line', v_id,
    jsonb_build_object('scope_type', p_scope_type, 'level', p_level, 'currency', upper(p_currency),
                       'amount', p_amount, 'version', v_version, 'effective_from', p_effective_from));
  return v_id;
end;
$$;

comment on function finance.set_fee_line(finance.fee_scope, uuid, catalogue.level_code, uuid, char, numeric,
                                         date, text, finance.tax_category, numeric, boolean, text) is
  'D82: a new fee version with an effective date; a change above the threshold needs the Academic Director.';

-- The most specific line in force on a date: intake, then level, then family, then domain, then Academy.
create or replace function finance.fee_line_for(
  p_programme uuid,
  p_level catalogue.level_code,
  p_intake uuid,
  p_currency char(3),
  p_on date default current_date
)
returns finance.fee_lines
language sql
stable
security definer
set search_path = catalogue, finance, pg_temp
as $$
  select fl.*
  from finance.fee_lines fl
  join catalogue.programmes p on p.id = p_programme
  join catalogue.programme_families f on f.id = p.family_id
  where fl.currency = upper(p_currency)
    and fl.effective_from <= p_on
    and (fl.level is null or fl.level = p_level)
    and (
      fl.scope_type = 'academy'
      or (fl.scope_type = 'domain' and fl.scope_id = f.domain_id)
      or (fl.scope_type = 'family' and fl.scope_id = p.family_id)
      or (fl.scope_type = 'level' and fl.scope_id is null)
      or (fl.scope_type = 'intake' and fl.scope_id = p_intake)
    )
  order by case fl.scope_type when 'intake' then 5 when 'level' then 4 when 'family' then 3
                              when 'domain' then 2 else 1 end desc,
           (fl.level is not null) desc,
           fl.version_no desc
  limit 1;
$$;

comment on function finance.fee_line_for(uuid, catalogue.level_code, uuid, char, date) is
  'D82: the most specific fee line in force; an intake line beats a level line, which beats family, domain, Academy.';

-- The amount in the requested currency: a fixed price where set, otherwise the naira conversion (D91).
create or replace function finance.level_fee(
  p_programme uuid,
  p_level catalogue.level_code,
  p_intake uuid,
  p_currency char(3) default 'NGN',
  p_on date default current_date
)
returns numeric
language plpgsql
stable
security definer
set search_path = finance, pg_temp
as $$
declare
  v_line finance.fee_lines;
  v_ngn finance.fee_lines;
  v_rate numeric;
begin
  v_line := finance.fee_line_for(p_programme, p_level, p_intake, p_currency, p_on);
  if v_line.id is not null then
    return v_line.amount;
  end if;

  if upper(p_currency) = 'NGN' then
    raise exception 'No fee line is in force for this level (D82)' using errcode = '23503';
  end if;

  v_ngn := finance.fee_line_for(p_programme, p_level, p_intake, 'NGN', p_on);
  if v_ngn.id is null then
    raise exception 'No naira fee line is in force for this level (D82)' using errcode = '23503';
  end if;

  v_rate := finance.exchange_rate(upper(p_currency), p_on);
  if v_rate is null then
    raise exception 'No exchange rate is set for % (D82)', upper(p_currency) using errcode = '23503';
  end if;

  return round(v_ngn.amount / v_rate, 2);
end;
$$;

comment on function finance.level_fee(uuid, catalogue.level_code, uuid, char, date) is
  'D91: a fixed price in the currency wins; otherwise the naira fee is converted at the stored rate.';

-- The three level lines a programme charges, for the public schedule and the invoice.
create or replace function finance.fee_schedule(p_programme uuid, p_intake uuid, p_currency char(3) default 'NGN')
returns table (level catalogue.level_code, amount numeric, currency char(3), tax_category finance.tax_category,
               tax_rate numeric, tax_inclusive boolean)
language sql
stable
security definer
set search_path = finance, pg_temp
as $$
  select l.level,
         finance.level_fee(p_programme, l.level, p_intake, p_currency),
         upper(p_currency),
         coalesce(fl.tax_category, 'to_be_confirmed'::finance.tax_category),
         coalesce(fl.tax_rate, 0),
         coalesce(fl.tax_inclusive, false)
  from (values ('beginner'::catalogue.level_code), ('intermediate'::catalogue.level_code),
               ('advanced'::catalogue.level_code)) l(level)
  left join lateral (
    select * from finance.fee_line_for(p_programme, l.level, p_intake, p_currency)
  ) fl on true;
$$;

comment on function finance.fee_schedule(uuid, uuid, char) is
  'D12: the programme fee is three level lines so installments align.';

-- D82 price lock: the amounts in force when admission was finalised, kept in F.
create or replace function finance.lock_price(p_enrolment uuid)
returns jsonb
language plpgsql
security definer
set search_path = catalogue, admissions, finance, pg_temp
as $$
declare
  v_enr admissions.enrolments;
  v_run catalogue.level_runs;
  v_intake uuid;
  v_level catalogue.level_code;
  v_line finance.fee_lines;
  v_out jsonb := '{}'::jsonb;
begin
  select * into v_enr from admissions.enrolments where id = p_enrolment;
  if v_enr.id is null then
    raise exception 'Unknown enrolment %', p_enrolment using errcode = '23503';
  end if;

  select * into v_run from catalogue.level_runs where id = v_enr.level_run_id;
  select intake_id into v_intake from catalogue.cohorts where id = v_run.cohort_id;

  for v_level in
    select unnest(case when v_enr.entry_route = 'direct_entry'
                       then array['intermediate', 'advanced']::catalogue.level_code[]
                       else array['beginner', 'intermediate', 'advanced']::catalogue.level_code[] end)
  loop
    v_line := finance.fee_line_for(v_enr.programme_id, v_level, v_intake, 'NGN');

    if v_line.id is null then
      raise exception 'No naira fee line is in force for level % (D82)', v_level using errcode = '23503';
    end if;

    insert into finance.price_locks (enrolment_id, level, fee_line_id, amount, currency)
    values (p_enrolment, v_level, v_line.id, v_line.amount, 'NGN')
    on conflict (enrolment_id, level, currency) do nothing;

    v_out := v_out || jsonb_build_object(v_level, v_line.amount);
  end loop;

  perform audit.log('finance.price_locked', 'enrolment', p_enrolment::text, null, v_out);
  return v_out;
end;
$$;

comment on function finance.lock_price(uuid) is
  'D82: a direct entrant locks two levels and pays no Beginner line (D10).';

create or replace function finance.locked_fee(p_enrolment uuid, p_level catalogue.level_code)
returns numeric
language sql
stable
security definer
set search_path = finance, pg_temp
as $$
  select pl.amount from finance.price_locks pl
   where pl.enrolment_id = p_enrolment and pl.level = p_level and pl.currency = 'NGN';
$$;

comment on function finance.locked_fee(uuid, catalogue.level_code) is
  'D82: the price lock answers before the live schedule does.';

-- D78: country allow-list and consumer minimums.
create or replace function finance.country_allowed(p_country char(2))
returns boolean
language sql
stable
security definer
set search_path = finance, pg_temp
as $$
  select coalesce((select r.paid_enrolment_allowed from finance.country_rules r
                    where r.country = upper(p_country)), true);
$$;

create or replace function finance.set_country_rule(
  p_country char(2),
  p_allowed boolean,
  p_min_refund_days integer default 0,
  p_cooling_off_days integer default 0,
  p_notes text default null
)
returns void
language plpgsql
security definer
set search_path = core, finance, audit, pg_temp
as $$
begin
  if not core.has_any_role(array['FinanceOfficer', 'SuperAdmin']::core.role_type[]) then
    raise exception 'Only the Finance Officer closes a country after legal or accounting advice (D78)'
      using errcode = '42501';
  end if;

  insert into finance.country_rules (country, paid_enrolment_allowed, consumer_min_refund_days,
                                     cooling_off_days, notes, decided_by)
  values (upper(p_country), p_allowed, p_min_refund_days, p_cooling_off_days, p_notes, core.current_actor())
  on conflict (country) do update
    set paid_enrolment_allowed = excluded.paid_enrolment_allowed,
        consumer_min_refund_days = excluded.consumer_min_refund_days,
        cooling_off_days = excluded.cooling_off_days,
        notes = excluded.notes,
        decided_by = excluded.decided_by,
        decided_at = now();

  perform audit.log('finance.country_rule', 'country', upper(p_country), null,
                    jsonb_build_object('allowed', p_allowed, 'min_refund_days', p_min_refund_days));
end;
$$;

-- D78: terms are versioned and accepted before payment.
create or replace function finance.accept_terms(
  p_kind finance.terms_kind,
  p_version text
)
returns uuid
language plpgsql
security definer
set search_path = core, finance, audit, pg_temp
as $$
declare
  v_id uuid;
begin
  if core.current_actor() is null then
    raise exception 'Sign in before accepting the terms' using errcode = '42501';
  end if;

  insert into finance.terms_acceptances (user_id, kind, version)
  values (core.current_actor(), p_kind, p_version)
  on conflict (user_id, kind, version) do nothing
  returning id into v_id;

  if v_id is not null then
    perform audit.log('finance.terms_accepted', 'terms', v_id::text, null,
                      jsonb_build_object('kind', p_kind, 'version', p_version));
  end if;
  return v_id;
end;
$$;

create or replace function finance.has_accepted_terms(p_kind finance.terms_kind, p_version text)
returns boolean
language sql
stable
security definer
set search_path = core, finance, pg_temp
as $$
  select exists (select 1 from finance.terms_acceptances t
                  where t.user_id = core.current_actor() and t.kind = p_kind and t.version = p_version);
$$;
