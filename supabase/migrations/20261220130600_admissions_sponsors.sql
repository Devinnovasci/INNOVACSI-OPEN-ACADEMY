-- C: sponsors, group registration and the group discount rule (CF10, CF26).

create or replace function admissions.group_discount_pct(p_seats integer)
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

comment on function admissions.group_discount_pct(integer) is
  'CF10: 5 to 9 seats take 5% off and 10 or more take 10%, held as data for the Finance Officer.';

create or replace function admissions.create_sponsor_account(
  p_name text,
  p_type admissions.sponsor_type,
  p_contact_email text,
  p_contact_user uuid default null
)
returns uuid
language plpgsql
security definer
set search_path = admissions, core, pg_temp
as $$
declare
  v_id uuid;
begin
  if not admissions.staff_can_decide() then
    raise exception 'Only the Admission Officer opens a sponsor account (CF26)' using errcode = '42501';
  end if;

  insert into admissions.sponsor_accounts (name, type, contact_email, contact_user)
  values (p_name, p_type, lower(trim(p_contact_email)), p_contact_user)
  returning id into v_id;

  perform audit.log('sponsor.created', 'sponsor_account', v_id::text, null,
                    jsonb_build_object('name', p_name, 'type', p_type));
  return v_id;
end;
$$;

create or replace function admissions.buy_seats(
  p_sponsor uuid,
  p_family uuid,
  p_intake uuid,
  p_seats integer,
  p_invoice_ref text default null
)
returns uuid
language plpgsql
security definer
set search_path = admissions, catalogue, core, pg_temp
as $$
declare
  v_id uuid;
  v_pct numeric;
begin
  if not admissions.staff_can_decide() and not core.has_role('FinanceOfficer') then
    raise exception 'Only the Admission Officer or the Finance Officer records sponsor seats' using errcode = '42501';
  end if;

  if not exists (select 1 from admissions.sponsor_accounts where id = p_sponsor and status = 'active') then
    raise exception 'The sponsor account is closed or unknown (CF26)' using errcode = '23514';
  end if;

  v_pct := admissions.group_discount_pct(p_seats);

  insert into admissions.sponsor_seats (sponsor_id, family_id, intake_id, seats, invoice_ref, discount_pct)
  values (p_sponsor, p_family, p_intake, p_seats, p_invoice_ref, v_pct)
  returning id into v_id;

  perform core.emit_event('sponsor.seats_bought', 1, 'sponsor_seat', v_id,
                          jsonb_build_object('seats', p_seats, 'discount_pct', v_pct,
                                             'invoice', p_invoice_ref));
  return v_id;
end;
$$;

comment on function admissions.buy_seats(uuid, uuid, uuid, integer, text) is
  'CF10: seats are bought by family and intake, on one invoice, and stay subject to the cap and to D94.';

create or replace function admissions.nominate(
  p_seat uuid,
  p_email text
)
returns uuid
language plpgsql
security definer
set search_path = admissions, core, pg_temp
as $$
declare
  v_seat admissions.sponsor_seats;
  v_taken integer;
  v_id uuid;
begin
  select * into v_seat from admissions.sponsor_seats where id = p_seat;
  if v_seat.id is null then
    raise exception 'Unknown sponsor seat %', p_seat using errcode = '23503';
  end if;

  if not admissions.staff_can_decide()
     and core.current_actor() is distinct from (
       select contact_user from admissions.sponsor_accounts where id = v_seat.sponsor_id
     ) then
    raise exception 'Only the sponsor or the Admission Officer nominates a person' using errcode = '42501';
  end if;

  select count(*) into v_taken
  from admissions.sponsor_nominations
  where seat_id = p_seat and status <> 'declined';

  if v_taken >= v_seat.seats then
    raise exception 'This sponsor bought % seats and has nominated them all', v_seat.seats
      using errcode = '23514';
  end if;

  insert into admissions.sponsor_nominations (sponsor_id, seat_id, email)
  values (v_seat.sponsor_id, p_seat, lower(trim(p_email)))
  returning id into v_id;

  return v_id;
end;
$$;

create or replace function admissions.sponsor_nominations_of(p_sponsor uuid)
returns table (email text, status admissions.nomination_status, programme text, admission_number text)
language plpgsql
stable
security definer
set search_path = admissions, catalogue, core, pg_temp
as $$
begin
  if not admissions.staff_can_decide()
     and core.current_actor() is distinct from (
       select contact_user from admissions.sponsor_accounts where id = p_sponsor
     ) then
    raise exception 'A sponsor sees only the people it nominated (CF26)' using errcode = '42501';
  end if;

  return query
  select n.email,
         n.status,
         f.name,
         e.admission_number
  from admissions.sponsor_nominations n
  left join admissions.applications a on a.id = n.application_id
  left join catalogue.programmes pr on pr.id = a.programme_id
  left join catalogue.programme_families f on f.id = pr.family_id
  left join admissions.enrolments e on e.application_id = a.id
  where n.sponsor_id = p_sponsor;
end;
$$;

comment on function admissions.sponsor_nominations_of(uuid) is
  'CF26: a sponsor sees only its own nominees; results stay behind each student''s consent (J builds the portal).';
