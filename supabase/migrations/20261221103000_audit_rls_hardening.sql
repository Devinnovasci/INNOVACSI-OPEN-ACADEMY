-- Group K: RLS on every audit partition (K §4). The parent table carries the read policy, but a
-- direct read of a partition bypasses it, so each partition gets the same policy.
do $$
declare
  r record;
begin
  for r in
    select c.relname
      from pg_class c
      join pg_namespace n on n.oid = c.relnamespace
     where n.nspname = 'audit' and c.relkind = 'r'
  loop
    execute format('alter table audit.%I enable row level security', r.relname);

    if not exists (
      select 1 from pg_policy p
        join pg_class c on c.oid = p.polrelid
        join pg_namespace n on n.oid = c.relnamespace
       where n.nspname = 'audit' and c.relname = r.relname and p.polname = 'audit_read'
    ) then
      execute format(
        'create policy audit_read on audit.%I for select to authenticated using (
           core.has_any_role(array[''SuperAdmin'', ''FinanceOfficer'', ''DataProtectionOfficer'']::core.role_type[]))',
        r.relname);
    end if;
  end loop;
end;
$$;

-- A's installer function is security definer like the rest, so it carries a fixed search path too.
do $$
declare
  r record;
begin
  for r in
    select p.oid::regprocedure as sig
      from pg_proc p
      join pg_namespace n on n.oid = p.pronamespace
     where n.nspname = 'core' and p.prosecdef
       and not exists (select 1 from unnest(coalesce(p.proconfig, array[]::text[])) c
                        where c like 'search_path=%')
  loop
    execute format('alter function %s set search_path = core, pg_temp', r.sig);
  end loop;
end;
$$;
