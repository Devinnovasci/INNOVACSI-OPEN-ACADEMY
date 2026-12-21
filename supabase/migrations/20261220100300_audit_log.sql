-- A1/A9: the append-only audit log (Architecture Pack S9).

create table if not exists audit.log_table (
  id uuid not null default gen_random_uuid(),
  at timestamptz not null default now(),
  actor_user_id uuid,
  acting_role core.role_type,
  acting_scope jsonb,
  action text not null,
  entity_type text not null,
  entity_id text,
  before jsonb,
  after jsonb,
  ip inet,
  request_id text,
  primary key (id, at)
) partition by range (at);

comment on table audit.log_table is
  'Append-only audit log (Master Prompt §4 5.9, Pack S9). No update or delete for any role, including the service role through application code. Partitioned by month.';

create table if not exists audit.log_table_default partition of audit.log_table default;

create index if not exists audit_log_actor_idx on audit.log_table (actor_user_id, at desc);
create index if not exists audit_log_action_idx on audit.log_table (action, at desc);
create index if not exists audit_log_entity_idx on audit.log_table (entity_type, entity_id, at desc);
create index if not exists audit_log_role_idx on audit.log_table (acting_role, at desc);

-- Monthly partitions are created ahead of time; the default partition catches anything else.
create or replace function audit.ensure_partition(p_month date)
returns void
language plpgsql
as $$
declare
  start_date date := date_trunc('month', p_month)::date;
  end_date date := (date_trunc('month', p_month) + interval '1 month')::date;
  part_name text := 'log_' || to_char(start_date, 'YYYY_MM');
begin
  if exists (select 1 from pg_class c join pg_namespace n on n.oid = c.relnamespace
             where n.nspname = 'audit' and c.relname = part_name) then
    return;
  end if;

  -- A month that already holds rows in the default partition cannot be split off.
  if exists (select 1 from audit.log_table_default
             where at >= start_date and at < end_date) then
    return;
  end if;

  execute format(
    'create table audit.%I partition of audit.log_table for values from (%L) to (%L)',
    part_name, start_date, end_date);
end;
$$;

create or replace function audit.block_mutation()
returns trigger
language plpgsql
as $$
begin
  raise exception 'audit.log_table is append-only: % is refused for every role', tg_op
    using errcode = '42501';
end;
$$;

drop trigger if exists audit_log_no_update_delete on audit.log_table;
create trigger audit_log_no_update_delete
  before update or delete on audit.log_table
  for each row execute function audit.block_mutation();

drop trigger if exists audit_log_no_truncate on audit.log_table;
create trigger audit_log_no_truncate
  before truncate on audit.log_table
  for each statement execute function audit.block_mutation();

-- Defence in depth: no role gets the privilege in the first place.
revoke all on audit.log_table from anon, authenticated, service_role;
grant select on audit.log_table to authenticated, service_role;

create or replace function core.org_unit_depth(p_unit_id uuid)
returns integer
language sql
stable
as $$
  with recursive walk as (
    select id, parent_id, 0 as depth from core.org_units where id = p_unit_id
    union all
    select u.id, u.parent_id, w.depth + 1
    from core.org_units u join walk w on u.id = w.parent_id
  )
  select max(depth) from walk
$$;

comment on function core.org_unit_depth is 'Distance from the Academy root; used to pick the most specific acting role for the audit entry.';

-- audit.log(): the one function every group calls (Pack S9). Records the acting role and scope.
create or replace function audit.log(
  p_action text,
  p_entity_type text,
  p_entity_id text default null,
  p_before jsonb default null,
  p_after jsonb default null,
  p_acting_role core.role_type default null,
  p_acting_scope jsonb default null
)
returns uuid
language plpgsql
security definer
set search_path = core, audit, pg_temp
as $$
declare
  v_actor uuid := core.current_actor();
  v_role core.role_type := p_acting_role;
  v_scope jsonb := p_acting_scope;
  v_assignment_role core.role_type;
  v_assignment_scope jsonb;
  v_headers jsonb;
  v_ip inet;
  v_request_id text;
  v_id uuid;
begin
  if v_role is null and v_actor is not null then
    select ra.role_type,
           jsonb_build_object('org_unit_type', ra.org_unit_type,
                              'org_unit_id', ra.org_unit_id,
                              'org_unit_code', ou.code)
      into v_assignment_role, v_assignment_scope
    from core.role_assignments ra
    join core.org_units ou on ou.id = ra.org_unit_id
    where ra.user_id = v_actor
      and ra.status in ('active', 'acting')
      and ra.scope_start_date <= current_date
      and (ra.scope_end_date is null or ra.scope_end_date >= current_date)
    order by core.org_unit_depth(ra.org_unit_id) desc, ra.created_at desc
    limit 1;

    if v_assignment_role is not null then
      v_role := v_assignment_role;
      v_scope := coalesce(v_scope, v_assignment_scope);
    end if;
  end if;

  begin
    v_headers := nullif(current_setting('request.headers', true), '')::jsonb;
  exception when others then
    v_headers := null;
  end;

  if v_headers is not null then
    begin
      v_ip := nullif(split_part(coalesce(v_headers ->> 'x-forwarded-for', ''), ',', 1), '')::inet;
    exception when others then
      v_ip := null;
    end;
    v_request_id := v_headers ->> 'x-request-id';
  end if;

  insert into audit.log_table
    (actor_user_id, acting_role, acting_scope, action, entity_type, entity_id,
     before, after, ip, request_id)
  values
    (v_actor, v_role, v_scope, p_action, p_entity_type, p_entity_id,
     p_before, p_after, v_ip, v_request_id)
  returning id into v_id;

  return v_id;
end;
$$;

comment on function audit.log(text, text, text, jsonb, jsonb, core.role_type, jsonb) is
  'Appends one audit entry with the actor, the acting role and scope. Every consequential write calls this.';

-- DPO and Finance Officer read view (5.9), plus a monthly extract for the Finance Officer.
create or replace view audit.v_recent as
select id, at, actor_user_id, acting_role, acting_scope, action, entity_type, entity_id,
       before, after, ip, request_id
from audit.log_table
order by at desc;

comment on view audit.v_recent is 'Read view for the Super Admin, the Finance Officer and the DPO (Master Prompt 5.9).';

create or replace function audit.monthly_extract(p_month date)
returns table (
  at timestamptz,
  actor_user_id uuid,
  acting_role core.role_type,
  action text,
  entity_type text,
  entity_id text
)
language sql
stable
security definer
set search_path = audit, pg_temp
as $$
  select l.at, l.actor_user_id, l.acting_role, l.action, l.entity_type, l.entity_id
  from audit.log_table l
  where l.at >= date_trunc('month', p_month)
    and l.at < date_trunc('month', p_month) + interval '1 month'
  order by l.at
$$;

comment on function audit.monthly_extract(date) is
  'The monthly platform audit extract the Finance Officer and the DPO read (D90 control 4).';

-- Partitions for this month and the next two, created while the log is still empty.
select audit.ensure_partition(current_date);
select audit.ensure_partition((current_date + interval '1 month')::date);
select audit.ensure_partition((current_date + interval '2 months')::date);
