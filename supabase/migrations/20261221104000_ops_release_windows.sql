-- Group K: the release freeze (K §15). A release is refused inside an exam window or in the 24
-- hours before a level run starts, and the windows themselves are data.
create table if not exists ops.release_windows (
  id uuid primary key default gen_random_uuid(),
  starts_at timestamptz not null,
  ends_at timestamptz not null,
  reason text not null,
  created_by uuid,
  created_at timestamptz not null default now(),
  check (ends_at > starts_at)
);

alter table ops.release_windows enable row level security;
drop policy if exists release_windows_read on ops.release_windows;
create policy release_windows_read on ops.release_windows for select to authenticated
  using (core.has_any_role(array['SystemAdmin', 'SuperAdmin', 'ExaminationOfficer']::core.role_type[]));

create or replace function ops.release_freeze_reason(p_at timestamptz default now())
returns text
language sql
stable
security definer
set search_path = ops, catalogue, pg_temp
as $$
  select reason
    from (
      select w.reason, 1 as priority
        from ops.release_windows w
       where p_at between w.starts_at and w.ends_at
      union all
      select 'A level run starts within 24 hours', 2
        from catalogue.level_runs r
       where r.starts_on between p_at::date and (p_at + interval '24 hours')::date
       limit 1
    ) as frozen
   order by priority
   limit 1;
$$;

create or replace function ops.release_allowed(p_at timestamptz default now())
returns boolean
language sql
stable
security definer
set search_path = ops, pg_temp
as $$
  select ops.release_freeze_reason(p_at) is null;
$$;

create or replace function ops.assert_release_allowed(p_at timestamptz default now())
returns void
language plpgsql
stable
security definer
set search_path = ops, pg_temp
as $$
declare
  v_reason text := ops.release_freeze_reason(p_at);
begin
  if v_reason is not null then
    raise exception 'A release is refused: % (K §15)', v_reason using errcode = '42501';
  end if;
end;
$$;

create or replace function ops.set_release_window(
  p_starts timestamptz, p_ends timestamptz, p_reason text)
returns uuid
language plpgsql
security definer
set search_path = ops, core, audit, pg_temp
as $$
declare
  v_id uuid;
begin
  if not core.has_any_role(array['SystemAdmin', 'SuperAdmin', 'ExaminationOfficer']::core.role_type[]) then
    raise exception 'A release window is set by the System Admin or the Examination Officer (K §15)'
      using errcode = '42501';
  end if;

  insert into ops.release_windows (starts_at, ends_at, reason, created_by)
  values (p_starts, p_ends, p_reason, core.current_actor())
  returning id into v_id;

  perform audit.log('release.window_set', 'release_window', v_id::text, null,
                    jsonb_build_object('reason', p_reason));
  return v_id;
end;
$$;

grant select on ops.release_windows to authenticated;
revoke all on function ops.set_release_window(timestamptz, timestamptz, text) from public;
grant execute on function ops.set_release_window(timestamptz, timestamptz, text) to authenticated;
grant execute on function ops.release_allowed(timestamptz) to authenticated;
grant execute on function ops.release_freeze_reason(timestamptz) to authenticated;
grant execute on function ops.assert_release_allowed(timestamptz) to authenticated;
