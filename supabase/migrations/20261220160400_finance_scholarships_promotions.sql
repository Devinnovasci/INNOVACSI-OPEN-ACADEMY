-- F6: scholarships with the four-step chain, promotions, group rates, sponsor funds and referral credits
-- (D36, CF10, D37, D77, CF18).

create sequence if not exists finance.scholarship_seq;

create table if not exists finance.scholarships (
  id uuid primary key default gen_random_uuid(),
  application_id uuid references admissions.applications(id) on delete set null,
  student_id uuid not null references core.profiles(user_id) on delete cascade,
  intake_id uuid references catalogue.intakes(id) on delete set null,
  type finance.scholarship_type not null,
  funding_source finance.funding_source not null default 'institutional',
  amount numeric(12, 2) not null check (amount > 0),
  currency char(3) not null default 'NGN',
  status finance.scholarship_status not null default 'submitted',
  panel_id uuid references core.panels(id) on delete set null,
  personal_approval boolean not null default false,
  created_at timestamptz not null default now(),
  decided_at timestamptz,
  ratified_at timestamptz,
  reference text not null default ('SCH-' || to_char(now(), 'YYYYMMDD') || '-' ||
                                    lpad((nextval('finance.scholarship_seq'))::text, 4, '0')),
  unique (reference)
);

comment on table finance.scholarships is
  'D36: need, merit and sponsor-funded awards; a public catalogue lists the open ones.';

create table if not exists finance.scholarship_reviews (
  id uuid primary key default gen_random_uuid(),
  scholarship_id uuid not null references finance.scholarships(id) on delete cascade,
  step finance.review_step not null,
  decision finance.review_decision not null,
  decided_by uuid not null references core.profiles(user_id),
  decided_at timestamptz not null default now(),
  notes text,
  unique (scholarship_id, step)
);

comment on table finance.scholarship_reviews is
  'D36: Admission Officer receives, Finance Officer reviews, the Scholarship Committee decides, the Academic Director ratifies.';

create table if not exists finance.promotions (
  id uuid primary key default gen_random_uuid(),
  code text not null unique,
  kind finance.promotion_kind not null,
  value numeric(12, 2) not null check (value > 0),
  scope_type finance.fee_scope not null default 'academy',
  scope_id uuid,
  expires_on date,
  use_limit integer,
  uses integer not null default 0,
  approved_by_ad boolean not null default false,
  created_by uuid not null references core.profiles(user_id),
  created_at timestamptz not null default now(),
  constraint promotions_percent_range check (kind <> 'percent' or value <= 100)
);

create table if not exists finance.promotion_uses (
  id uuid primary key default gen_random_uuid(),
  promotion_id uuid not null references finance.promotions(id) on delete cascade,
  invoice_id uuid not null references finance.invoices(id) on delete cascade,
  used_at timestamptz not null default now(),
  unique (promotion_id, invoice_id)
);

create table if not exists finance.sponsor_funds (
  id uuid primary key default gen_random_uuid(),
  source finance.funding_source not null,
  name text not null,
  balance numeric(14, 2) not null default 0,
  created_at timestamptz not null default now()
);

comment on table finance.sponsor_funds is
  'CF18: gifts are receipted separately from fees and enter here as a funding source.';

create table if not exists finance.referrals (
  id uuid primary key default gen_random_uuid(),
  referrer uuid not null references core.profiles(user_id) on delete cascade,
  referred uuid references core.profiles(user_id) on delete set null,
  code text not null,
  status text not null default 'registered' check (status in ('registered', 'enrolled', 'paid', 'released', 'void')),
  created_at timestamptz not null default now(),
  released_at timestamptz,
  credit_id uuid references finance.credits(id) on delete set null,
  constraint referrals_no_self check (referred is null or referred <> referrer)
);

comment on table finance.referrals is
  'D77: new people only, no self-referral, released after the refund window, with caps and clawback.';

-- D36: the award that reduces an invoice, never the fee line.
create or replace function finance.scholarship_for(p_student uuid, p_intake uuid)
returns numeric
language sql
stable
security definer
set search_path = finance, pg_temp
as $$
  select coalesce(sum(s.amount), 0)
  from finance.scholarships s
  where s.student_id = p_student
    and (p_intake is null or s.intake_id is null or s.intake_id = p_intake)
    and s.status in ('decided', 'ratified');
$$;

create or replace function finance.apply_scholarship(
  p_student uuid,
  p_type finance.scholarship_type,
  p_amount numeric,
  p_application uuid default null,
  p_funding_source finance.funding_source default 'institutional',
  p_notes text default null
)
returns uuid
language plpgsql
security definer
set search_path = core, catalogue, admissions, finance, audit, pg_temp
as $$
declare
  v_id uuid;
  v_intake uuid;
begin
  if core.current_actor() <> p_student
     and not core.has_any_role(array['AdmissionOfficer', 'FinanceOfficer', 'SuperAdmin']::core.role_type[]) then
    raise exception 'A scholarship is applied for by the student or received by the Admission Officer (D36)'
      using errcode = '42501';
  end if;

  if p_amount is null or p_amount <= 0 then
    raise exception 'A scholarship amount is greater than zero (D36)' using errcode = '23514';
  end if;

  if p_application is not null then
    select c.intake_id into v_intake
      from admissions.applications a
      join catalogue.level_runs r on r.id = a.level_run_id
      join catalogue.cohorts c on c.id = r.cohort_id
     where a.id = p_application;
  end if;

  if v_intake is null then
    select c.intake_id into v_intake
      from catalogue.student_level_progress p
      join catalogue.level_runs r on r.id = p.level_run_id
      join catalogue.cohorts c on c.id = r.cohort_id
     where p.student_id = p_student
     order by p.updated_at desc
     limit 1;
  end if;

  insert into finance.scholarships (application_id, student_id, intake_id, type, funding_source, amount)
  values (p_application, p_student, v_intake, p_type, p_funding_source, p_amount)
  returning id into v_id;

  perform audit.log('finance.scholarship_applied', 'scholarship', v_id::text, null,
                    jsonb_build_object('student', p_student, 'type', p_type, 'amount', p_amount));
  perform core.emit_event('scholarship.applied', 1, 'scholarship', v_id,
    jsonb_build_object('student', p_student, 'type', p_type, 'amount', p_amount));
  return v_id;
end;
$$;

-- D79: the Scholarship Committee is a panel; its members decide, nobody else.
create or replace function finance.convene_scholarship_panel(p_scholarship uuid, p_members uuid[])
returns uuid
language plpgsql
security definer
set search_path = core, finance, audit, pg_temp
as $$
declare
  v_sch finance.scholarships;
  v_panel uuid;
begin
  if not core.has_role('AcademicDirector') then
    raise exception 'The Academic Director convenes the Scholarship Committee (D79)' using errcode = '42501';
  end if;

  select * into v_sch from finance.scholarships where id = p_scholarship;
  if v_sch.id is null then
    raise exception 'Unknown scholarship %', p_scholarship using errcode = '23503';
  end if;

  v_panel := core.create_panel('scholarship', v_sch.reference, core.current_actor(), p_members);
  update finance.scholarships set panel_id = v_panel where id = p_scholarship;
  return v_panel;
end;
$$;

create or replace function finance.review_scholarship(
  p_scholarship uuid,
  p_step finance.review_step,
  p_decision finance.review_decision,
  p_notes text default null
)
returns void
language plpgsql
security definer
set search_path = core, finance, audit, pg_temp
as $$
declare
  v_sch finance.scholarships;
  v_threshold numeric := coalesce(core.get_setting_numeric('finance.scholarship_ad_threshold_ngn'), 75000);
  v_prev_ok boolean;
begin
  select * into v_sch from finance.scholarships where id = p_scholarship for update;
  if v_sch.id is null then
    raise exception 'Unknown scholarship %', p_scholarship using errcode = '23503';
  end if;
  if v_sch.status in ('refused', 'withdrawn', 'ratified') then
    raise exception 'This scholarship is closed (D36)' using errcode = '23514';
  end if;

  -- The chain runs in order: admission, finance, committee, director (D36).
  v_prev_ok := case p_step
    when 'admission' then true
    when 'finance' then exists (select 1 from finance.scholarship_reviews
                                 where scholarship_id = p_scholarship and step = 'admission'
                                   and decision = 'approved')
    when 'committee' then exists (select 1 from finance.scholarship_reviews
                                   where scholarship_id = p_scholarship and step = 'finance'
                                     and decision = 'approved')
    else exists (select 1 from finance.scholarship_reviews
                  where scholarship_id = p_scholarship and step = 'committee'
                    and decision = 'approved')
  end;
  if not v_prev_ok then
    raise exception 'The scholarship chain runs in order: admission, finance, committee, director (D36)'
      using errcode = '23514';
  end if;

  if p_step = 'admission'
     and not core.has_any_role(array['AdmissionOfficer', 'SuperAdmin']::core.role_type[]) then
    raise exception 'The Admission Officer receives the application (D36)' using errcode = '42501';
  elsif p_step = 'finance'
     and not core.has_any_role(array['FinanceOfficer', 'SuperAdmin']::core.role_type[]) then
    raise exception 'The Finance Officer reviews feasibility (D36)' using errcode = '42501';
  elsif p_step = 'committee'
     and not (v_sch.panel_id is not null and core.is_panel_member(v_sch.panel_id)) then
    raise exception 'The Scholarship Committee panel decides the award (D79)' using errcode = '42501';
  elsif p_step = 'director'
     and not core.has_role('AcademicDirector') then
    raise exception 'The Academic Director ratifies the award (D36)' using errcode = '42501';
  end if;

  insert into finance.scholarship_reviews (scholarship_id, step, decision, decided_by, notes)
  values (p_scholarship, p_step, p_decision, core.current_actor(), p_notes)
  on conflict (scholarship_id, step) do update
    set decision = excluded.decision, decided_by = excluded.decided_by, decided_at = now(),
        notes = excluded.notes;

  if p_decision = 'refused' then
    update finance.scholarships set status = 'refused', decided_at = now() where id = p_scholarship;
  elsif p_step = 'director' then
    update finance.scholarships
       set status = 'decided', decided_at = now(),
           personal_approval = (v_sch.amount > v_threshold)
     where id = p_scholarship;
  else
    update finance.scholarships set status = 'reviewed' where id = p_scholarship;
  end if;

  perform audit.log('finance.scholarship_review', 'scholarship', p_scholarship::text, null,
                    jsonb_build_object('step', p_step, 'decision', p_decision));
  perform core.emit_event('scholarship.reviewed', 1, 'scholarship', p_scholarship,
    jsonb_build_object('step', p_step, 'decision', p_decision));
end;
$$;

comment on function finance.review_scholarship(uuid, finance.review_step, finance.review_decision, text) is
  'D36: an award above the threshold carries the Academic Director''s personal approval.';

create or replace function finance.scholarship_budget(p_intake uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = catalogue, finance, pg_temp
as $$
declare
  v_awards numeric(14, 2);
  v_revenue numeric(14, 2);
  v_pct numeric := coalesce(core.get_setting_numeric('finance.scholarship_budget_pct'), 10);
begin
  select coalesce(sum(s.amount), 0) into v_awards
    from finance.scholarships s
   where s.intake_id = p_intake and s.status in ('decided', 'ratified');

  select coalesce(sum(i.total), 0) into v_revenue
    from finance.invoices i
    join catalogue.level_runs r on r.id = i.level_run_id
    join catalogue.cohorts c on c.id = r.cohort_id
   where c.intake_id = p_intake and i.status = 'paid';

  return jsonb_build_object('awards', v_awards, 'revenue', v_revenue,
                            'allowed', round(v_revenue * v_pct / 100, 2), 'pct', v_pct);
end;
$$;

-- D36: total awards in an intake stay within the budget unless the Academic Director raises it.
create or replace function finance.ratify_scholarships(p_intake uuid, p_raise_budget boolean default false)
returns integer
language plpgsql
security definer
set search_path = core, finance, audit, pg_temp
as $$
declare
  v_budget jsonb;
  v_count integer;
begin
  if not core.has_role('AcademicDirector') then
    raise exception 'The Academic Director ratifies monthly batches (D36)' using errcode = '42501';
  end if;

  v_budget := finance.scholarship_budget(p_intake);
  if (v_budget ->> 'awards')::numeric > (v_budget ->> 'allowed')::numeric and not p_raise_budget then
    raise exception 'Total awards exceed % percent of the intake fee revenue; the Academic Director may raise it (D36)',
      v_budget ->> 'pct' using errcode = '23514';
  end if;

  update finance.scholarships
     set status = 'ratified', ratified_at = now()
   where intake_id = p_intake and status = 'decided';
  get diagnostics v_count = row_count;

  perform audit.log('finance.scholarships_ratified', 'intake', p_intake::text, null,
                    jsonb_build_object('count', v_count, 'raised', p_raise_budget, 'budget', v_budget));
  perform core.emit_event('scholarship.ratified', 1, 'intake', p_intake,
    jsonb_build_object('count', v_count));
  return v_count;
end;
$$;

-- D36: a scholarship continues only if the previous level is passed.
create or replace function finance.renew_scholarship(p_scholarship uuid)
returns boolean
language plpgsql
security definer
set search_path = core, assessment, finance, audit, pg_temp
as $$
declare
  v_sch finance.scholarships;
  v_result assessment.results;
begin
  select * into v_sch from finance.scholarships where id = p_scholarship;
  if v_sch.id is null then
    raise exception 'Unknown scholarship %', p_scholarship using errcode = '23503';
  end if;

  select * into v_result from assessment.results
   where student_id = v_sch.student_id
   order by coalesce(finalised_at, published_at) desc nulls last
   limit 1;

  if v_result.id is null then
    raise exception 'A scholarship renews only after the previous level is passed (D36)' using errcode = '23514';
  end if;
  if v_result.band = 'fail' then
    raise exception 'The previous level was failed, so the scholarship does not continue (D36)'
      using errcode = '23514';
  end if;

  perform audit.log('finance.scholarship_renewed', 'scholarship', p_scholarship::text, null,
                    jsonb_build_object('result', v_result.id));
  return true;
end;
$$;

-- CF10: promotions never change the fee line; above the threshold needs the Academic Director.
create or replace function finance.create_promotion(
  p_code text,
  p_kind finance.promotion_kind,
  p_value numeric,
  p_scope_type finance.fee_scope default 'academy',
  p_scope_id uuid default null,
  p_expires_on date default null,
  p_use_limit integer default null
)
returns uuid
language plpgsql
security definer
set search_path = core, finance, audit, pg_temp
as $$
declare
  v_threshold numeric := coalesce(core.get_setting_numeric('finance.promotion_ad_threshold_pct'), 20);
  v_ad boolean := core.has_role('AcademicDirector');
  v_id uuid;
begin
  if not core.has_any_role(array['FinanceOfficer', 'AcademicDirector', 'SuperAdmin']::core.role_type[]) then
    raise exception 'Only the Finance Officer creates a promotion, with the Academic Director above the threshold (CF10)'
      using errcode = '42501';
  end if;
  if p_kind = 'percent' and p_value > v_threshold and not v_ad then
    raise exception 'A promotion above % percent needs the Academic Director (CF10)', v_threshold
      using errcode = '42501';
  end if;

  insert into finance.promotions (code, kind, value, scope_type, scope_id, expires_on, use_limit,
                                  approved_by_ad, created_by)
  values (upper(p_code), p_kind, p_value, p_scope_type, p_scope_id, p_expires_on, p_use_limit, v_ad,
          core.current_actor())
  returning id into v_id;

  perform audit.log('finance.promotion_created', 'promotion', v_id::text, null,
                    jsonb_build_object('code', upper(p_code), 'kind', p_kind, 'value', p_value,
                                       'approved_by_ad', v_ad));
  return v_id;
end;
$$;

-- CF10: promotions and scholarships never exceed 100% of the fee.
create or replace function finance.redeem_promotion(p_invoice uuid, p_code text)
returns numeric
language plpgsql
security definer
set search_path = core, catalogue, finance, audit, pg_temp
as $$
declare
  v_inv finance.invoices;
  v_promo finance.promotions;
  v_run catalogue.level_runs;
  v_cohort catalogue.cohorts;
  v_amount numeric(12, 2);
  v_discount numeric(12, 2);
begin
  select * into v_inv from finance.invoices where id = p_invoice for update;
  if v_inv.id is null then
    raise exception 'Unknown invoice %', p_invoice using errcode = '23503';
  end if;
  if v_inv.status <> 'open' then
    raise exception 'A promotion applies to an open invoice only' using errcode = '23514';
  end if;

  select * into v_promo from finance.promotions where code = upper(p_code);
  if v_promo.id is null then
    raise exception 'Unknown promotion code %', p_code using errcode = '23503';
  end if;
  if v_promo.expires_on is not null and v_promo.expires_on < current_date then
    raise exception 'This promotion has expired' using errcode = '23514';
  end if;
  if v_promo.use_limit is not null and v_promo.uses >= v_promo.use_limit then
    raise exception 'This promotion has reached its use limit' using errcode = '23514';
  end if;

  select * into v_run from catalogue.level_runs where id = v_inv.level_run_id;
  select * into v_cohort from catalogue.cohorts where id = v_run.cohort_id;

  if v_promo.scope_type = 'family'
     and v_promo.scope_id <> (select p.family_id from catalogue.programmes p where p.id = v_cohort.programme_id) then
    raise exception 'This promotion does not cover this programme' using errcode = '23514';
  end if;

  if exists (select 1 from finance.credits c
              where c.applied_to_invoice = p_invoice and c.source = 'referral') then
    raise exception 'A referral credit does not stack with a promotion (D77)' using errcode = '23514';
  end if;

  v_amount := v_inv.subtotal + v_inv.tax_total;
  v_discount := case when v_promo.kind = 'percent'
                     then round(v_amount * v_promo.value / 100, 2)
                     else least(v_promo.value, v_amount) end;

  -- The fee is never more than fully discounted (CF10).
  v_discount := least(v_discount, greatest(v_amount - v_inv.discount_total, 0));

  update finance.invoices
     set discount_total = discount_total + v_discount,
         total = greatest(total - v_discount, 0)
   where id = p_invoice;

  insert into finance.promotion_uses (promotion_id, invoice_id) values (v_promo.id, p_invoice);
  update finance.promotions set uses = uses + 1 where id = v_promo.id;

  perform audit.log('finance.promotion_redeemed', 'invoice', p_invoice::text, null,
                    jsonb_build_object('code', v_promo.code, 'discount', v_discount));
  return v_discount;
end;
$$;

-- CF10: 5 to 9 seats take 5% off and 10 or more take 10%, held as one data row for C and F.
create or replace function finance.group_rate(p_seats integer)
returns numeric
language plpgsql
stable
security definer
set search_path = core, pg_temp
as $$
declare
  v_tiers jsonb := coalesce(core.get_setting('admissions.group_discount_tiers')::jsonb,
                            '[{"min": 10, "pct": 10}, {"min": 5, "pct": 5}]'::jsonb);
  v_row jsonb;
  v_best numeric := 0;
begin
  for v_row in select * from jsonb_array_elements(v_tiers)
  loop
    if p_seats >= (v_row ->> 'min')::integer and (v_row ->> 'pct')::numeric > v_best then
      v_best := (v_row ->> 'pct')::numeric;
    end if;
  end loop;
  return v_best;
end;
$$;

create or replace function finance.add_sponsor_fund(
  p_source finance.funding_source,
  p_name text,
  p_amount numeric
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
    raise exception 'Only the Finance Officer records a gift or fund (CF18)' using errcode = '42501';
  end if;
  if p_amount <= 0 then
    raise exception 'A fund movement is greater than zero' using errcode = '23514';
  end if;

  insert into finance.sponsor_funds (source, name, balance)
  values (p_source, p_name, p_amount)
  returning id into v_id;

  perform audit.log('finance.fund_added', 'fund', v_id::text, null,
                    jsonb_build_object('source', p_source, 'amount', p_amount));
  return v_id;
end;
$$;

create or replace function finance.register_referral(
  p_referrer uuid,
  p_referred uuid,
  p_code text
)
returns uuid
language plpgsql
security definer
set search_path = core, finance, audit, pg_temp
as $$
declare
  v_id uuid;
begin
  if core.current_actor() <> p_referrer
     and not core.has_any_role(array['AdmissionOfficer', 'SuperAdmin']::core.role_type[]) then
    raise exception 'Only the referrer registers a referral (D77)' using errcode = '42501';
  end if;
  if p_referred = p_referrer then
    raise exception 'A person cannot refer themselves (D77)' using errcode = '23514';
  end if;

  insert into finance.referrals (referrer, referred, code)
  values (p_referrer, p_referred, upper(p_code))
  returning id into v_id;

  perform audit.log('finance.referral_registered', 'referral', v_id::text, null,
                    jsonb_build_object('referrer', p_referrer, 'referred', p_referred));
  return v_id;
end;
$$;

-- D37, D77: released only after enrolment, payment and the refund window; capped per intake.
create or replace function finance.release_referral_credit(p_referral uuid)
returns uuid
language plpgsql
security definer
set search_path = core, catalogue, admissions, finance, audit, pg_temp
as $$
declare
  v_ref finance.referrals;
  v_pay finance.payments;
  v_run uuid;
  v_intake uuid;
  v_released integer;
  v_limit integer := coalesce(core.get_setting_int('finance.referral_credit_limit_per_intake'), 5);
  v_amount numeric := coalesce(core.get_setting_numeric('finance.referral_credit_ngn'), 5000);
  v_credit uuid;
begin
  select * into v_ref from finance.referrals where id = p_referral for update;
  if v_ref.id is null then
    raise exception 'Unknown referral %', p_referral using errcode = '23503';
  end if;
  if v_ref.status = 'released' then
    return v_ref.credit_id;
  end if;

  if not exists (select 1 from admissions.applications a where a.user_id = v_ref.referred) then
    raise exception 'The referred person has not enrolled (D77)' using errcode = '23514';
  end if;

  select p.* into v_pay
    from finance.payments p
    join finance.invoices i on i.id = p.invoice_id
   where i.student_id = v_ref.referred and p.status = 'confirmed'
   order by p.paid_at asc
   limit 1;

  if v_pay.id is null then
    raise exception 'The referred person has not paid (D77)' using errcode = '23514';
  end if;
  if now() < v_pay.paid_at + make_interval(days => coalesce(core.get_setting_int('finance.refund_half_weeks'), 2) * 7) then
    raise exception 'The referral credit is released only after the refund window closes (D77)'
      using errcode = '23514';
  end if;

  select r.cohort_id into v_run from finance.invoices i
    join catalogue.level_runs r on r.id = i.level_run_id
   where i.student_id = v_ref.referred order by i.created_at desc limit 1;
  select intake_id into v_intake from catalogue.cohorts where id = v_run;

  select count(*) into v_released
    from finance.referrals r
   where r.referrer = v_ref.referrer and r.status = 'released'
     and exists (select 1 from admissions.applications a
                  join catalogue.level_runs lr on lr.id = a.level_run_id
                  join catalogue.cohorts c on c.id = lr.cohort_id
                 where a.user_id = r.referred and c.intake_id = v_intake);

  if v_released >= v_limit then
    raise exception 'A referrer earns at most % credits per intake (D77)', v_limit using errcode = '23514';
  end if;

  v_credit := finance.issue_credit(v_ref.referrer, 'referral', v_amount,
                                   'Referral credit for ' || v_ref.code);

  update finance.referrals
     set status = 'released', released_at = now(), credit_id = v_credit
   where id = p_referral;

  perform audit.log('finance.referral_released', 'referral', p_referral::text, null,
                    jsonb_build_object('credit', v_credit, 'amount', v_amount));
  perform core.emit_event('referral.released', 1, 'referral', p_referral,
    jsonb_build_object('credit', v_credit, 'amount', v_amount));
  return v_credit;
end;
$$;
