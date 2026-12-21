-- A1: the transactional outbox (Pack S6) and the task queue used by capacity triggers,
-- repeated factor resets and the intake role review (D90 control 6, D108).

create table if not exists core.outbox (
  id uuid primary key default gen_random_uuid(),
  event_name text not null,
  version integer not null default 1,
  aggregate_type text not null,
  aggregate_id uuid,
  payload jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  published_at timestamptz,
  attempts integer not null default 0,
  last_error text
);

comment on table core.outbox is
  'Events written in the same transaction as the change that caused them (Pack S6). The event id is the idempotency key for consumers.';

create index if not exists outbox_unpublished_idx on core.outbox (created_at) where published_at is null;
create index if not exists outbox_name_idx on core.outbox (event_name, created_at desc);

create table if not exists core.dead_letters (
  id uuid primary key default gen_random_uuid(),
  outbox_id uuid,
  event_name text not null,
  payload jsonb,
  error text,
  failed_at timestamptz not null default now(),
  replayed_at timestamptz
);

comment on table core.dead_letters is 'Failed event deliveries with a replay tool (Pack S6).';

create or replace function core.emit_event(
  p_event_name text,
  p_version integer,
  p_aggregate_type text,
  p_aggregate_id uuid,
  p_payload jsonb default '{}'::jsonb
)
returns uuid
language plpgsql
security definer
set search_path = core, pg_temp
as $$
declare
  new_id uuid;
begin
  insert into core.outbox (event_name, version, aggregate_type, aggregate_id, payload)
  values (p_event_name, p_version, p_aggregate_type, p_aggregate_id, p_payload)
  returning id into new_id;
  return new_id;
end;
$$;

comment on function core.emit_event(text, integer, text, uuid, jsonb) is
  'Writes one event to the outbox. Producers ship a stub emitter first (Pack section 5).';

create table if not exists ops.tasks (
  id uuid primary key default gen_random_uuid(),
  title text not null,
  owner_role core.role_type not null references core.role_types(code),
  detail text,
  due_at timestamptz,
  status core.task_status not null default 'open',
  source text,
  created_at timestamptz not null default now(),
  closed_at timestamptz
);

comment on table ops.tasks is
  'Tasks raised for a role: capacity triggers, repeated factor resets, the intake role review (D90, D108, CF4).';

create index if not exists tasks_owner_idx on ops.tasks (owner_role, status, due_at);

create or replace function core.create_task(
  p_title text,
  p_owner_role core.role_type,
  p_detail text default null,
  p_due_at timestamptz default null,
  p_source text default null
)
returns uuid
language plpgsql
security definer
set search_path = core, ops, pg_temp
as $$
declare
  new_id uuid;
begin
  insert into ops.tasks (title, owner_role, detail, due_at, source)
  values (p_title, p_owner_role, p_detail, p_due_at, p_source)
  returning id into new_id;

  perform core.emit_event('task.created', 1, 'task', new_id,
    jsonb_build_object('title', p_title, 'owner_role', p_owner_role, 'source', p_source));

  return new_id;
end;
$$;

create or replace function core.close_task(p_task_id uuid)
returns void
language plpgsql
security definer
set search_path = core, ops, audit, pg_temp
as $$
declare
  t ops.tasks;
begin
  select * into t from ops.tasks where id = p_task_id;
  if t.id is null then
    raise exception 'Task % does not exist', p_task_id using errcode = '23503';
  end if;

  if not (core.has_role(t.owner_role) or core.has_role('SuperAdmin')) then
    raise exception 'Only % or the Super Admin closes this task', t.owner_role using errcode = '42501';
  end if;

  update ops.tasks set status = 'done', closed_at = now() where id = p_task_id;
  perform audit.log('task.closed', 'task', p_task_id::text, jsonb_build_object('status', t.status),
    jsonb_build_object('status', 'done'));
end;
$$;
