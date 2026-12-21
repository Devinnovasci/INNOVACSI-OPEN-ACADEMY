-- K §10, D84: the person's own copy of everything, assembled from the export registry.
-- The registry decides what is exportable, so a new table joins the export by registering
-- itself; the invariant test fails when a table that holds a person is not registered.
create or replace function api.export_person(p_person uuid)
returns jsonb
language plpgsql
security definer
set search_path = api, ops, core, audit, pg_temp
as $$
declare
  v_actor uuid := core.current_actor();
  v_privileged boolean := core.has_any_role(
    array['DataProtectionOfficer', 'SuperAdmin', 'SystemAdmin']::core.role_type[]);
  v_out jsonb := '{}'::jsonb;
  v_rows jsonb;
  r record;
begin
  if v_actor is null or (v_actor <> p_person and not v_privileged) then
    raise exception 'An export is your own, or the Data Protection Officer''s (K §10)'
      using errcode = '42501';
  end if;

  for r in
    select schema_name, table_name, person_column
      from ops.export_registry
     where include_in_export
     order by schema_name, table_name
  loop
    begin
      execute format(
        'select coalesce(jsonb_agg(to_jsonb(t) order by to_jsonb(t)::text), ''[]''::jsonb)
           from %I.%I t where t.%I::text = $1::text',
        r.schema_name, r.table_name, r.person_column)
        into v_rows
        using p_person;
    exception
      when undefined_column or undefined_table then
        v_rows := null;
    end;

    v_out := v_out || jsonb_build_object(
      r.schema_name || '.' || r.table_name,
      coalesce(v_rows, '"unavailable"'::jsonb));
  end loop;

  perform audit.log(
    'export.person',
    'person',
    p_person::text,
    null,
    jsonb_build_object('tables', (select count(*) from ops.export_registry where include_in_export)));

  return jsonb_build_object(
    'person', p_person,
    'produced_at', now(),
    'tables', v_out);
end;
$$;

revoke all on function api.export_person(uuid) from public;
grant execute on function api.export_person(uuid) to authenticated;
