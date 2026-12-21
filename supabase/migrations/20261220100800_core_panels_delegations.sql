-- A5: panels, delegation and recusal (D79, Master Prompt §4).

create table if not exists core.decision_types (
  code text primary key,
  label text not null,
  delegable boolean not null default true,
  requires_academic_director boolean not null default false,
  description text not null
);

comment on table core.decision_types is
  'Decision types the Academic Director may delegate, as data (D79). Expulsion and programme approval are never delegated.';

insert into core.decision_types (code, label, delegable, requires_academic_director, description)
values
  ('admission_appeal', 'Admission appeal', true, false, 'Appeals Panel decision on an admission appeal (D29).'),
  ('conduct_sanction', 'Conduct sanction below expulsion', true, false, 'Malpractice and Conduct Panel sanction below expulsion.'),
  ('scholarship_award', 'Scholarship award', true, false, 'Scholarship Committee award; ratification stays with the Academic Director.'),
  ('expulsion', 'Expulsion or termination', false, true, 'Taken by the Academic Director personally (D79).'),
  ('programme_approval', 'Programme approval', false, true, 'Approved by the Academic Director; launch batches sampled by the Quality Lead.'),
  ('panel_chair', 'Chair a panel', false, true, 'The Academic Director chairs, or the named acting Academic Director.')
on conflict do nothing;

create table if not exists core.delegations (
  id uuid primary key default gen_random_uuid(),
  decision_type text not null references core.decision_types(code),
  from_user uuid not null references core.profiles(user_id),
  to_user uuid not null references core.profiles(user_id),
  starts_on date not null,
  ends_on date not null,
  reason text not null,
  status core.delegation_status not null default 'active',
  created_at timestamptz not null default now(),
  constraint delegations_dates check (ends_on >= starts_on),
  constraint delegations_two_people check (from_user <> to_user)
);

comment on table core.delegations is
  'A decision type delegated to a named Programme Lead from a different Domain for a set period (D79).';

create index if not exists delegations_active_idx on core.delegations (decision_type, ends_on)
  where status = 'active';

create table if not exists core.panels (
  id uuid primary key default gen_random_uuid(),
  panel_type core.panel_type not null,
  case_ref text not null,
  chair uuid not null references core.profiles(user_id),
  status core.panel_status not null default 'open',
  outcome text,
  notes text,
  created_by uuid references core.profiles(user_id),
  created_at timestamptz not null default now(),
  decided_at timestamptz,
  unique (panel_type, case_ref)
);

comment on table core.panels is
  'Malpractice and Conduct, Appeals and Scholarship panels (D79). One panel per case.';

create table if not exists core.panel_members (
  panel_id uuid not null references core.panels(id) on delete cascade,
  user_id uuid not null references core.profiles(user_id),
  role_in_panel core.panel_role not null,
  added_at timestamptz not null default now(),
  primary key (panel_id, user_id)
);

create or replace function core.is_panel_member(
  p_panel_id uuid,
  p_user uuid default core.current_actor()
)
returns boolean
language sql
stable
security definer
set search_path = core, pg_temp
as $$
  select exists (
    select 1 from core.panel_members m
    where m.panel_id = p_panel_id and m.user_id = p_user
  )
$$;

comment on function core.is_panel_member(uuid, uuid) is
  'Panel membership check used by RLS. SECURITY DEFINER so the policy cannot recurse.';

create table if not exists core.recusals (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references core.profiles(user_id),
  case_ref text not null,
  reason core.recusal_reason not null,
  declared_by uuid references core.profiles(user_id),
  at timestamptz not null default now(),
  unique (user_id, case_ref)
);

comment on table core.recusals is
  'A person who taught, marked, moderated, investigated, recommended or declared an interest in a case cannot sit on its panel (D79).';

create or replace function core.declare_recusal(
  p_case_ref text,
  p_reason core.recusal_reason,
  p_user uuid default core.current_actor()
)
returns uuid
language plpgsql
security definer
set search_path = core, audit, pg_temp
as $$
declare
  new_id uuid;
begin
  if p_user is null then
    raise exception 'Sign in first' using errcode = '42501';
  end if;

  if p_user <> core.current_actor()
     and not (core.has_role('AcademicDirector') or core.has_role('SuperAdmin')) then
    raise exception 'Only the person, the Academic Director or the Super Admin declares a recusal'
      using errcode = '42501';
  end if;

  insert into core.recusals (user_id, case_ref, reason, declared_by)
  values (p_user, p_case_ref, p_reason, core.current_actor())
  on conflict (user_id, case_ref) do update set reason = excluded.reason
  returning id into new_id;

  perform audit.log('recusal.declared', 'case', p_case_ref, null,
    jsonb_build_object('user_id', p_user, 'reason', p_reason));

  return new_id;
end;
$$;

create or replace function core.can_sit_on_panel(p_user uuid, p_case_ref text)
returns boolean
language sql
stable
security definer
set search_path = core, pg_temp
as $$
  select not core.is_recused(p_user, p_case_ref)
$$;

comment on function core.can_sit_on_panel(uuid, text) is
  'False when the person is recused from the case. Panel creation and membership refuse a false answer.';

create or replace function core.create_panel(
  p_panel_type core.panel_type,
  p_case_ref text,
  p_chair uuid,
  p_members uuid[] default array[]::uuid[]
)
returns uuid
language plpgsql
security definer
set search_path = core, audit, pg_temp
as $$
declare
  actor uuid := core.current_actor();
  member uuid;
  new_id uuid;
  member_count integer := coalesce(array_length(p_members, 1), 0);
begin
  if not (core.has_role('AcademicDirector') or core.has_role('SuperAdmin')) then
    raise exception 'Only the Academic Director creates a panel (D79)' using errcode = '42501';
  end if;

  if not core.has_role('AcademicDirector', null, null, p_chair)
     and not core.has_role('SuperAdmin', null, null, p_chair) then
    raise exception 'The chair must be the Academic Director or the acting Academic Director'
      using errcode = '23514';
  end if;

  if not core.can_sit_on_panel(p_chair, p_case_ref) then
    raise exception 'The chair is recused from case %', p_case_ref using errcode = '23514';
  end if;

  if p_panel_type = 'scholarship' then
    if member_count <> 2 then
      raise exception 'The Scholarship Committee has the Finance Officer, a Programme Lead and the Admission Officer (non-voting)'
        using errcode = '23514';
    end if;
    if not exists (select 1 from unnest(p_members) m
                   where core.has_role('FinanceOfficer', null, null, m))
       or not exists (select 1 from unnest(p_members) m
                      where core.has_role('ProgrammeLead', null, null, m))
       or not exists (select 1 from unnest(p_members) m
                      where core.has_role('AdmissionOfficer', null, null, m)) then
      raise exception 'The Scholarship Committee needs the Finance Officer, a Programme Lead and the Admission Officer (D79)'
        using errcode = '23514';
    end if;
  elsif p_panel_type = 'malpractice_conduct' then
    if member_count <> 2 then
      raise exception 'A panel has the chair plus two members (D79)' using errcode = '23514';
    end if;
    foreach member in array p_members loop
      if not core.has_any_role(
               array['Registrar', 'CurriculumQualityLead', 'ProgrammeLead']::core.role_type[],
               null, null, member) then
        raise exception 'A Malpractice and Conduct panel member must be the Registrar, the Quality Lead or a Programme Lead (D79)'
          using errcode = '23514';
      end if;
    end loop;
  elsif member_count <> 2 then
    raise exception 'A panel has the chair plus two members (D79)' using errcode = '23514';
  end if;

  insert into core.panels (panel_type, case_ref, chair, created_by)
  values (p_panel_type, p_case_ref, p_chair, actor)
  returning id into new_id;

  insert into core.panel_members (panel_id, user_id, role_in_panel)
  values (new_id, p_chair, 'chair');

  foreach member in array p_members loop
    if member = p_chair then
      raise exception 'The chair cannot also be a member' using errcode = '23514';
    end if;
    if not core.can_sit_on_panel(member, p_case_ref) then
      raise exception 'Member % is recused from case %', member, p_case_ref using errcode = '23514';
    end if;

    insert into core.panel_members (panel_id, user_id, role_in_panel)
    values (new_id, member,
            case when p_panel_type = 'scholarship'
                   and core.has_role('AdmissionOfficer', null, null, member)
                 then 'non_voting'::core.panel_role
                 else 'member'::core.panel_role end);
  end loop;

  perform audit.log('panel.created', 'panel', new_id::text, null,
    jsonb_build_object('panel_type', p_panel_type, 'case_ref', p_case_ref, 'chair', p_chair,
                       'members', p_members));

  perform core.emit_event('panel.created', 1, 'panel', new_id,
    jsonb_build_object('panel_type', p_panel_type, 'case_ref', p_case_ref, 'chair', p_chair));

  return new_id;
end;
$$;

comment on function core.create_panel(core.panel_type, text, uuid, uuid[]) is
  'Creates a panel with its chair and members, refusing anyone recused from the case (D79).';

create or replace function core.add_panel_member(
  p_panel_id uuid,
  p_user uuid,
  p_role_in_panel core.panel_role default 'member'
)
returns void
language plpgsql
security definer
set search_path = core, audit, pg_temp
as $$
declare
  p core.panels;
begin
  if not (core.has_role('AcademicDirector') or core.has_role('SuperAdmin')) then
    raise exception 'Only the Academic Director appoints a panel member' using errcode = '42501';
  end if;

  select * into p from core.panels where id = p_panel_id;
  if p.id is null then
    raise exception 'Panel % does not exist', p_panel_id using errcode = '23503';
  end if;

  if p.status <> 'open' then
    raise exception 'Panel % is %', p_panel_id, p.status using errcode = '23514';
  end if;

  if not core.can_sit_on_panel(p_user, p.case_ref) then
    raise exception 'Member % is recused from case %', p_user, p.case_ref using errcode = '23514';
  end if;

  insert into core.panel_members (panel_id, user_id, role_in_panel)
  values (p_panel_id, p_user, p_role_in_panel)
  on conflict (panel_id, user_id) do update set role_in_panel = excluded.role_in_panel;

  perform audit.log('panel.member_added', 'panel', p_panel_id::text, null,
    jsonb_build_object('user_id', p_user, 'role_in_panel', p_role_in_panel));
end;
$$;

create or replace function core.decide_panel(
  p_panel_id uuid,
  p_outcome text,
  p_notes text default null
)
returns void
language plpgsql
security definer
set search_path = core, audit, pg_temp
as $$
declare
  p core.panels;
  actor uuid := core.current_actor();
  acting_days integer;
  acting_limit integer := coalesce(core.get_setting_int('governance.acting_academic_director_limit_days'), 14);
begin
  select * into p from core.panels where id = p_panel_id for update;
  if p.id is null then
    raise exception 'Panel % does not exist', p_panel_id using errcode = '23503';
  end if;
  if p.status <> 'open' then
    raise exception 'Panel % is already %', p_panel_id, p.status using errcode = '23514';
  end if;

  if not exists (select 1 from core.panel_members m
                 where m.panel_id = p_panel_id and m.user_id = actor
                   and m.role_in_panel in ('chair', 'member')) then
    raise exception 'Only a voting member of the panel decides' using errcode = '42501';
  end if;

  if not core.can_sit_on_panel(actor, p.case_ref) then
    raise exception 'A recused member cannot decide case %', p.case_ref using errcode = '42501';
  end if;

  if lower(p_outcome) = 'expulsion' then
    if not core.has_role('AcademicDirector') then
      raise exception 'Expulsion needs the Academic Director''s personal decision (D79)'
        using errcode = '42501';
    end if;

    if core.is_acting(actor, 'AcademicDirector') then
      select coalesce(max(current_date - ra.scope_start_date), 0) into acting_days
      from core.role_assignments ra
      where ra.user_id = actor and ra.role_type = 'AcademicDirector' and ra.status = 'acting';

      if acting_days < acting_limit then
        raise exception 'An acting Academic Director may decide an expulsion only after % days of absence',
          acting_limit using errcode = '42501';
      end if;
    end if;
  end if;

  update core.panels
     set status = 'decided', outcome = p_outcome, notes = p_notes, decided_at = now()
   where id = p_panel_id;

  perform audit.log('panel.decided', 'panel', p_panel_id::text,
    jsonb_build_object('status', p.status),
    jsonb_build_object('status', 'decided', 'outcome', p_outcome));

  perform core.emit_event('panel.decided', 1, 'panel', p_panel_id,
    jsonb_build_object('panel_type', p.panel_type, 'case_ref', p.case_ref, 'outcome', p_outcome));
end;
$$;

comment on function core.decide_panel(uuid, text, text) is
  'Records a panel decision. Expulsion needs the Academic Director personally, or an acting holder after the absence limit (D79).';

create or replace function core.create_delegation(
  p_decision_type text,
  p_to_user uuid,
  p_starts_on date,
  p_ends_on date,
  p_reason text
)
returns uuid
language plpgsql
security definer
set search_path = core, audit, pg_temp
as $$
declare
  actor uuid := core.current_actor();
  dt core.decision_types;
  new_id uuid;
begin
  if not core.has_role('AcademicDirector') then
    raise exception 'Only the Academic Director delegates a decision (D79)' using errcode = '42501';
  end if;

  select * into dt from core.decision_types where code = p_decision_type;
  if dt.code is null then
    raise exception 'Unknown decision type %', p_decision_type using errcode = '23503';
  end if;
  if not dt.delegable then
    raise exception '% cannot be delegated (D79)', dt.label using errcode = '23514';
  end if;
  if not core.has_role('ProgrammeLead', null, null, p_to_user) then
    raise exception 'A decision is delegated to a named Programme Lead (D79)' using errcode = '23514';
  end if;
  if p_to_user = actor then
    raise exception 'A decision cannot be delegated to yourself' using errcode = '23514';
  end if;

  insert into core.delegations (decision_type, from_user, to_user, starts_on, ends_on, reason)
  values (p_decision_type, actor, p_to_user, p_starts_on, p_ends_on, p_reason)
  returning id into new_id;

  perform audit.log('delegation.started', 'delegation', new_id::text, null,
    jsonb_build_object('decision_type', p_decision_type, 'to_user', p_to_user,
                       'starts_on', p_starts_on, 'ends_on', p_ends_on, 'reason', p_reason));

  perform core.emit_event('delegation.started', 1, 'delegation', new_id,
    jsonb_build_object('decision_type', p_decision_type, 'to_user', p_to_user,
                       'starts_on', p_starts_on, 'ends_on', p_ends_on));

  return new_id;
end;
$$;

create or replace function core.end_delegation(p_delegation_id uuid, p_reason text)
returns void
language plpgsql
security definer
set search_path = core, audit, pg_temp
as $$
declare
  d core.delegations;
begin
  if not (core.has_role('AcademicDirector') or core.has_role('SuperAdmin')) then
    raise exception 'Only the Academic Director ends a delegation' using errcode = '42501';
  end if;

  select * into d from core.delegations where id = p_delegation_id for update;
  if d.id is null then
    raise exception 'Delegation % does not exist', p_delegation_id using errcode = '23503';
  end if;

  update core.delegations set status = 'ended' where id = p_delegation_id;

  perform audit.log('delegation.ended', 'delegation', p_delegation_id::text,
    jsonb_build_object('status', d.status),
    jsonb_build_object('status', 'ended', 'reason', p_reason));

  perform core.emit_event('delegation.ended', 1, 'delegation', p_delegation_id,
    jsonb_build_object('decision_type', d.decision_type, 'reason', p_reason));
end;
$$;

create or replace function core.has_delegation(p_decision_type text, p_user uuid default core.current_actor())
returns boolean
language sql
stable
security definer
set search_path = core, pg_temp
as $$
  select exists (
    select 1 from core.delegations d
    where d.decision_type = p_decision_type
      and d.to_user = p_user
      and d.status = 'active'
      and current_date between d.starts_on and d.ends_on
  )
$$;

comment on function core.has_delegation(text, uuid) is
  'True while a decision type is delegated to the user. Every delegated decision calls this.';

create or replace view core.v_panels as
select p.id, p.panel_type, p.case_ref, p.status, p.outcome, p.created_at, p.decided_at,
       chair.display_name as chair_name,
       (select count(*) from core.panel_members m where m.panel_id = p.id) as member_count
from core.panels p
join core.profiles chair on chair.user_id = p.chair;

create or replace view core.v_delegations as
select d.id, d.decision_type, dt.label as decision_label, d.starts_on, d.ends_on, d.status,
       f.display_name as from_name, t.display_name as to_name, d.reason
from core.delegations d
join core.decision_types dt on dt.code = d.decision_type
join core.profiles f on f.user_id = d.from_user
join core.profiles t on t.user_id = d.to_user;
