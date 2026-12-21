-- H4: referral tracking and abuse review (D37, D77). H tracks the events and verifies
-- them; F owns the credit ledger and issues the credit.

create table if not exists engage.referral_codes (
  code text primary key,
  owner uuid not null unique references core.profiles(user_id) on delete cascade,
  active boolean not null default true,
  created_at timestamptz not null default now()
);

create table if not exists engage.referral_events (
  id uuid primary key default gen_random_uuid(),
  code text not null references engage.referral_codes(code) on delete cascade,
  event engage.referral_event not null,
  person uuid references core.profiles(user_id) on delete set null,
  email text,
  at timestamptz not null default now(),
  meta jsonb not null default '{}'::jsonb
);
create index if not exists referral_events_code_idx on engage.referral_events (code, at);

create table if not exists engage.referral_attributions (
  id uuid primary key default gen_random_uuid(),
  code text not null references engage.referral_codes(code) on delete cascade,
  referrer uuid not null references core.profiles(user_id) on delete cascade,
  referred uuid references core.profiles(user_id) on delete set null,
  referred_email text not null,
  application uuid references admissions.applications(id) on delete set null,
  finance_referral uuid references finance.referrals(id) on delete set null,
  first_click_at timestamptz,
  applied_at timestamptz,
  admitted_at timestamptz,
  enrolled_at timestamptz,
  paid_at timestamptz,
  refund_window_ends_on date,
  status engage.referral_status not null default 'tracked',
  block_reason text,
  credit uuid references finance.credits(id) on delete set null,
  reviewed_by uuid references core.profiles(user_id),
  reviewed_at timestamptz,
  created_at timestamptz not null default now(),
  unique (code, referred_email)
);

create table if not exists engage.referral_reviews (
  id uuid primary key default gen_random_uuid(),
  attribution uuid not null references engage.referral_attributions(id) on delete cascade,
  reason text not null,
  flagged_by uuid references core.profiles(user_id),
  decision text,
  decided_by uuid references core.profiles(user_id),
  decided_at timestamptz,
  note text,
  created_at timestamptz not null default now()
);

create or replace function engage.referral_code(p_owner uuid default null)
returns text
language plpgsql
security definer
set search_path = engage, core, audit, pg_temp
as $$
declare
  v_actor uuid := core.current_actor();
  v_owner uuid := coalesce(p_owner, v_actor);
  v_code text;
begin
  if v_owner is null then
    raise exception 'A referral code belongs to a person (D37)' using errcode = '42501';
  end if;
  if v_owner <> v_actor and not engage.is_comms_staff() then
    raise exception 'Only the owner or the Alumni and Communications Officer reads a referral code (D37)'
      using errcode = '42501';
  end if;
  select code into v_code from engage.referral_codes where owner = v_owner;
  if v_code is null then
    v_code := 'ISOA-' || upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 8));
    insert into engage.referral_codes (code, owner) values (v_code, v_owner);
    perform audit.log('engage.referral_code_issued', 'referral_code', v_code, null,
                      jsonb_build_object('owner', v_owner));
  end if;
  return v_code;
end;
$$;

-- Clicked and applied are public events: the link works before the person has an account.
create or replace function engage.track_referral(p_code text, p_event engage.referral_event,
                                                 p_email text default null)
returns uuid
language plpgsql
security definer
set search_path = engage, core, pg_temp
as $$
declare
  v_code engage.referral_codes;
  v_actor uuid := core.current_actor();
  v_attr engage.referral_attributions;
  v_id uuid;
begin
  select * into v_code from engage.referral_codes where code = upper(p_code) and active;
  if v_code.code is null then
    raise exception 'Unknown referral code (D37)' using errcode = '23503';
  end if;

  insert into engage.referral_events (code, event, person, email)
  values (v_code.code, p_event, v_actor, lower(p_email))
  returning id into v_id;

  if p_event = 'clicked' and p_email is not null then
    insert into engage.referral_attributions (code, referrer, referred, referred_email, first_click_at)
    values (v_code.code, v_code.owner, v_actor, lower(p_email), now())
    on conflict (code, referred_email) do nothing;
  elsif p_event = 'applied' and p_email is not null then
    select * into v_attr from engage.referral_attributions
     where code = v_code.code and referred_email = lower(p_email);
    if v_attr.id is not null then
      update engage.referral_attributions
         set applied_at = coalesce(applied_at, now()),
             referred = coalesce(referred, v_actor)
       where id = v_attr.id;
    end if;
  end if;
  return v_id;
end;
$$;

-- The referrer registers the referral when the person they referred applies. Every
-- anti-abuse rule of D77 is checked here, before any credit exists.
create or replace function engage.register_referral(p_code text, p_referred uuid)
returns uuid
language plpgsql
security definer
set search_path = engage, catalogue, admissions, finance, core, audit, pg_temp
as $$
declare
  v_actor uuid := core.current_actor();
  v_code engage.referral_codes;
  v_referred core.profiles;
  v_referrer core.profiles;
  v_window integer := coalesce(core.get_setting_int('engage.referral_window_days'), 60);
  v_limit integer := coalesce(core.get_setting_int('finance.referral_credit_limit_per_intake'), 5);
  v_click timestamptz;
  v_reason text;
  v_attr uuid;
  v_finance uuid;
  v_count integer;
begin
  if v_actor is null then
    raise exception 'Only the referrer registers a referral (D77)' using errcode = '42501';
  end if;
  select * into v_code from engage.referral_codes where code = upper(p_code) and active;
  if v_code.code is null then
    raise exception 'Unknown referral code (D37)' using errcode = '23503';
  end if;
  if v_code.owner <> v_actor then
    raise exception 'Only the referrer registers their own referral (D77)' using errcode = '42501';
  end if;
  select * into v_referred from core.profiles where user_id = p_referred;
  if v_referred.user_id is null then
    raise exception 'Unknown person % (D77)', p_referred using errcode = '23503';
  end if;
  select * into v_referrer from core.profiles where user_id = v_actor;

  select first_click_at into v_click
    from engage.referral_attributions
   where code = v_code.code and (referred = p_referred or referred_email = lower(v_referred.email))
   order by created_at limit 1;

  -- (2) No self-referral, and the referrer is never the payer of the referred fees.
  if p_referred = v_actor then
    v_reason := 'self-referral';
  elsif lower(v_referred.email) = lower(v_referrer.email) then
    v_reason := 'same email as the referrer';
  elsif exists (
    select 1 from finance.payments pay
      join finance.invoices i on i.id = pay.invoice_id
     where i.student_id = p_referred and pay.recorded_by = v_actor
  ) then
    v_reason := 'the referrer paid the referred fees';
  -- (1) New people only: no application, no enrolment, no progress record.
  elsif exists (select 1 from admissions.applications a where a.user_id = p_referred)
     or exists (select 1 from catalogue.student_level_progress s where s.student_id = p_referred) then
    v_reason := 'the referred person already holds a Student ID, application or enrolment';
  -- Attribution window: 60 days from the first click to the application.
  elsif v_click is not null and now() > v_click + make_interval(days => v_window) then
    v_reason := 'the attribution window has closed';
  end if;

  if v_reason is not null then
    insert into engage.referral_attributions (code, referrer, referred, referred_email,
                                              first_click_at, status, block_reason, reviewed_at)
    values (v_code.code, v_actor, p_referred, lower(v_referred.email), v_click,
            'blocked', v_reason, null)
    on conflict (code, referred_email) do update
      set status = 'blocked', block_reason = excluded.block_reason
    returning id into v_attr;
    insert into engage.referral_reviews (attribution, reason, flagged_by)
    values (v_attr, v_reason, v_actor);
    perform core.create_task('Referral blocked: ' || v_reason, 'AlumniCommsOfficer',
      'Referral ' || v_code.code || ' to ' || v_referred.email || ' was blocked and needs review (D77).',
      null, 'engage.referral:' || v_attr::text);
    perform audit.log('engage.referral_blocked', 'referral', v_attr::text, null,
                      jsonb_build_object('reason', v_reason));
    return v_attr;
  end if;

  -- (4) Limits: the cap is checked again when the credit is released.
  select count(*)::int into v_count
    from engage.referral_attributions
   where referrer = v_actor and status in ('verified');
  if v_count >= v_limit then
    raise exception 'A referrer earns at most % credits per intake (D77)', v_limit using errcode = '23514';
  end if;

  insert into engage.referral_attributions (code, referrer, referred, referred_email, first_click_at,
                                            applied_at, status)
  values (v_code.code, v_actor, p_referred, lower(v_referred.email), coalesce(v_click, now()),
          now(), 'tracked')
  on conflict (code, referred_email) do update
    set referred = excluded.referred, status = 'tracked', block_reason = null
  returning id into v_attr;

  v_finance := finance.register_referral(v_actor, p_referred, v_code.code);
  update engage.referral_attributions set finance_referral = v_finance where id = v_attr;

  perform audit.log('engage.referral_registered', 'referral', v_attr::text, null,
                    jsonb_build_object('code', v_code.code, 'referred', p_referred));
  perform core.emit_event('engage.referral_registered', 1, 'referral', v_attr,
    jsonb_build_object('referrer', v_actor, 'referred', p_referred));
  return v_attr;
end;
$$;

-- Verified means: the referred person enrolled and paid, the refund window closed,
-- no refund was taken and no abuse was found. F then releases the credit.
create or replace function engage.verify_referral(p_attribution uuid)
returns engage.referral_status
language plpgsql
security definer
set search_path = engage, catalogue, admissions, finance, core, audit, pg_temp
as $$
declare
  v_row engage.referral_attributions;
  v_pay finance.payments;
  v_weeks integer := coalesce(core.get_setting_int('finance.refund_half_weeks'), 2);
  v_status engage.referral_status;
begin
  if not (engage.is_comms_staff() or core.is_privileged_context()) then
    raise exception 'Only the Alumni and Communications Officer verifies a referral (D77)'
      using errcode = '42501';
  end if;
  select * into v_row from engage.referral_attributions where id = p_attribution for update;
  if v_row.id is null then
    raise exception 'Unknown referral % (D77)', p_attribution using errcode = '23503';
  end if;
  if v_row.status in ('verified', 'voided') then
    return v_row.status;
  end if;

  if v_row.referred is null then
    raise exception 'The referred person has no account yet (D77)' using errcode = '23514';
  end if;
  if not exists (select 1 from catalogue.student_level_progress s where s.student_id = v_row.referred) then
    raise exception 'The referred person has not enrolled (D77)' using errcode = '23514';
  end if;

  select p.* into v_pay
    from finance.payments p
    join finance.invoices i on i.id = p.invoice_id
   where i.student_id = v_row.referred and p.status = 'confirmed'
   order by p.paid_at limit 1;
  if v_pay.id is null then
    raise exception 'The referred person has not paid (D77)' using errcode = '23514';
  end if;
  if now() < v_pay.paid_at + make_interval(days => v_weeks * 7) then
    raise exception 'The credit is released only after the refund window closes (D77)'
      using errcode = '23514';
  end if;
  if exists (select 1 from finance.refunds r where r.payment_id = v_pay.id
              and r.status in ('approved', 'paid')) then
    update engage.referral_attributions
       set status = 'voided', block_reason = 'refund inside the refund window', reviewed_at = now(),
           reviewed_by = core.current_actor()
     where id = p_attribution;
    insert into engage.referral_reviews (attribution, reason, flagged_by, decision, decided_by, decided_at)
    values (p_attribution, 'refund inside the refund window', core.current_actor(),
            'voided', core.current_actor(), now());
    perform audit.log('engage.referral_voided', 'referral', p_attribution::text, null,
                      jsonb_build_object('reason', 'refund'));
    return 'voided';
  end if;

  update engage.referral_attributions
     set status = 'verified', paid_at = v_pay.paid_at,
         refund_window_ends_on = (v_pay.paid_at + make_interval(days => v_weeks * 7))::date,
         reviewed_by = core.current_actor(), reviewed_at = now()
   where id = p_attribution
  returning status into v_status;

  perform audit.log('engage.referral_verified', 'referral', p_attribution::text, null,
                    jsonb_build_object('referrer', v_row.referrer, 'referred', v_row.referred));
  perform core.emit_event('referral.verified', 1, 'referral', p_attribution,
    jsonb_build_object('referrer', v_row.referrer, 'referred', v_row.referred,
                       'code', v_row.code));
  return v_status;
end;
$$;

create or replace function engage.void_referral(p_attribution uuid, p_reason text)
returns void
language plpgsql
security definer
set search_path = engage, core, audit, pg_temp
as $$
declare
  v_row engage.referral_attributions;
begin
  if not engage.is_comms_staff() then
    raise exception 'Only the Alumni and Communications Officer voids a referral (D77)'
      using errcode = '42501';
  end if;
  select * into v_row from engage.referral_attributions where id = p_attribution for update;
  if v_row.id is null then
    raise exception 'Unknown referral % (D77)', p_attribution using errcode = '23503';
  end if;

  update engage.referral_attributions
     set status = 'voided', block_reason = p_reason,
         reviewed_by = core.current_actor(), reviewed_at = now()
   where id = p_attribution;
  insert into engage.referral_reviews (attribution, reason, flagged_by, decision, decided_by, decided_at)
  values (p_attribution, p_reason, core.current_actor(), 'voided', core.current_actor(), now());

  if v_row.credit is not null then
    perform core.create_task('Reverse referral credit', 'FinanceOfficer',
      'Referral ' || v_row.id::text || ' was voided: ' || p_reason || '. Reverse the credit (D77).',
      null, 'engage.referral:' || v_row.id::text);
  end if;

  perform audit.log('engage.referral_voided', 'referral', p_attribution::text, null,
                    jsonb_build_object('reason', p_reason));
  perform core.emit_event('engage.referral_voided', 1, 'referral', p_attribution,
    jsonb_build_object('reason', p_reason));
end;
$$;

create or replace function engage.job_referral_verify()
returns integer
language plpgsql
security definer
set search_path = engage, core, pg_temp
as $$
declare
  v_row record;
  v_count integer := 0;
begin
  for v_row in
    select id from engage.referral_attributions where status = 'tracked' and referred is not null
  loop
    begin
      if engage.verify_referral(v_row.id) = 'verified' then
        v_count := v_count + 1;
      end if;
    exception when others then
      -- Not eligible yet: the next run tries again.
      null;
    end;
  end loop;
  return v_count;
end;
$$;
