-- A1: the settings registry every group uses (Master Prompt "Nothing hardcoded", Pack S8).

create table if not exists core.settings (
  key text primary key,
  value jsonb not null,
  value_type core.setting_value_type not null,
  owner_role core.role_type not null references core.role_types(code),
  default_value jsonb not null,
  validation jsonb,
  description text not null,
  changed_by uuid references core.profiles(user_id),
  changed_at timestamptz not null default now(),
  created_at timestamptz not null default now()
);

comment on table core.settings is
  'Every value the Master Prompt marks (data): typed value, validation, owner role, default, description and history (Pack S8). Editable by the owner role without a deployment.';

create index if not exists settings_owner_idx on core.settings (owner_role);

create table if not exists core.settings_history (
  id bigserial primary key,
  key text not null,
  old_value jsonb,
  new_value jsonb,
  changed_by uuid,
  changed_at timestamptz not null default now(),
  reason text
);

comment on table core.settings_history is 'Change log for every settings row (Pack S8).';

create index if not exists settings_history_key_idx on core.settings_history (key, changed_at desc);

create or replace function core.validate_setting_value(
  p_value jsonb,
  p_type core.setting_value_type,
  p_validation jsonb
)
returns void
language plpgsql
immutable
as $$
declare
  n numeric;
begin
  if p_type in ('integer', 'number', 'days', 'minutes', 'percent', 'money_ngn') then
    if jsonb_typeof(p_value) <> 'number' then
      raise exception 'Expected a number, got %', jsonb_typeof(p_value) using errcode = '22023';
    end if;
    n := (p_value)::text::numeric;
    if p_type = 'integer' and n <> trunc(n) then
      raise exception 'Expected a whole number, got %', n using errcode = '22023';
    end if;
    if p_validation ? 'min' and n < (p_validation ->> 'min')::numeric then
      raise exception 'Value % is below the minimum %', n, p_validation ->> 'min' using errcode = '22023';
    end if;
    if p_validation ? 'max' and n > (p_validation ->> 'max')::numeric then
      raise exception 'Value % is above the maximum %', n, p_validation ->> 'max' using errcode = '22023';
    end if;
  elsif p_type = 'boolean' then
    if jsonb_typeof(p_value) <> 'boolean' then
      raise exception 'Expected true or false, got %', jsonb_typeof(p_value) using errcode = '22023';
    end if;
  elsif p_type = 'string' then
    if jsonb_typeof(p_value) <> 'string' then
      raise exception 'Expected text, got %', jsonb_typeof(p_value) using errcode = '22023';
    end if;
    if p_validation ? 'enum' and not (p_value #>> '{}' = any (select jsonb_array_elements_text(p_validation -> 'enum'))) then
      raise exception 'Value % is not one of the allowed values', p_value #>> '{}' using errcode = '22023';
    end if;
  end if;

  if p_validation ? 'not_null' and jsonb_typeof(p_value) = 'null' then
    raise exception 'A value is required' using errcode = '22023';
  end if;
end;
$$;

comment on function core.validate_setting_value(jsonb, core.setting_value_type, jsonb) is
  'Type and range check for a settings value, driven by the row''s validation JSON.';

create or replace function core.get_setting(p_key text)
returns jsonb
language sql
stable
security definer
set search_path = core, pg_temp
as $$
  select value from core.settings where key = p_key
$$;

create or replace function core.get_setting_int(p_key text)
returns integer
language sql
stable
security definer
set search_path = core, pg_temp
as $$
  select (value)::text::integer from core.settings where key = p_key
$$;

create or replace function core.get_setting_numeric(p_key text)
returns numeric
language sql
stable
security definer
set search_path = core, pg_temp
as $$
  select (value)::text::numeric from core.settings where key = p_key
$$;

create or replace function core.get_setting_bool(p_key text)
returns boolean
language sql
stable
security definer
set search_path = core, pg_temp
as $$
  select (value)::text::boolean from core.settings where key = p_key
$$;

create or replace function core.get_setting_text(p_key text)
returns text
language sql
stable
security definer
set search_path = core, pg_temp
as $$
  select value #>> '{}' from core.settings where key = p_key
$$;

create or replace function core.set_setting(p_key text, p_value jsonb, p_reason text default null)
returns void
language plpgsql
security definer
set search_path = core, audit, pg_temp
as $$
declare
  s core.settings;
  actor uuid := core.current_actor();
  is_privileged boolean := core.is_privileged_context();
begin
  select * into s from core.settings where key = p_key for update;
  if s.key is null then
    raise exception 'Setting % does not exist', p_key using errcode = '23503';
  end if;

  if not is_privileged and not core.has_role(s.owner_role) then
    raise exception 'Only % may change %', s.owner_role, p_key using errcode = '42501';
  end if;

  perform core.validate_setting_value(p_value, s.value_type, s.validation);

  update core.settings
     set value = p_value, changed_by = actor, changed_at = now()
   where key = p_key;

  insert into core.settings_history (key, old_value, new_value, changed_by, reason)
  values (p_key, s.value, p_value, actor, p_reason);

  perform audit.log('setting.changed', 'setting', p_key, s.value, p_value, s.owner_role);

  perform core.emit_event('setting.changed', 1, 'setting', null,
    jsonb_build_object('key', p_key, 'value', p_value, 'owner_role', s.owner_role));
end;
$$;

comment on function core.set_setting(text, jsonb, text) is
  'The only write path for a setting: owner-role check, validation, history, audit and setting.changed.';

-- A setting registered by another group, so every group can add keys without touching A's code.
create or replace function core.register_setting(
  p_key text,
  p_value jsonb,
  p_value_type core.setting_value_type,
  p_owner_role core.role_type,
  p_description text,
  p_validation jsonb default null
)
returns void
language plpgsql
security definer
set search_path = core, audit, pg_temp
as $$
begin
  if session_user not in ('postgres', 'supabase_admin') or core.jwt_claim('role') is not null then
    raise exception 'Only a migration registers a setting' using errcode = '42501';
  end if;

  insert into core.settings (key, value, value_type, owner_role, default_value, validation, description)
  values (p_key, p_value, p_value_type, p_owner_role, p_value, p_validation, p_description)
  on conflict (key) do nothing;
end;
$$;

create or replace view core.v_settings as
select key, value, value_type, owner_role, default_value, validation, description,
       changed_by, changed_at,
       (value is distinct from default_value) as changed_from_default
from core.settings
order by key;

comment on view core.v_settings is 'Settings registry page (A7), read by every group.';
