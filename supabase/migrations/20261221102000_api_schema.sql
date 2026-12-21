-- Group K, part 3: the public api schema (K §11, CF15, D84). Only functions live here, and none
-- of them returns personal data beyond a certificate the holder chose to make verifiable.
create schema if not exists api;

create or replace function api.v1_status()
returns jsonb
language sql
stable
security definer
set search_path = api, ops, pg_temp
as $$
  select jsonb_build_object(
    'service', 'innova-sci-open-academy',
    'api_version', 'v1',
    'applications_open', ops.applications_open(),
    'offers_open', ops.offers_open(),
    'generated_at', now());
$$;

create or replace function api.v1_gates()
returns jsonb
language sql
stable
security definer
set search_path = api, ops, pg_temp
as $$
  select coalesce(jsonb_agg(jsonb_build_object(
           'code', code, 'name', name, 'passed', passed, 'due_on', due_on)
         order by code), '[]'::jsonb)
    from ops.gate_status();
$$;

create or replace function api.v1_catalogue()
returns jsonb
language sql
stable
security definer
set search_path = api, catalogue, pg_temp
as $$
  select coalesce(jsonb_agg(jsonb_build_object(
           'domain', d.name,
           'family', f.name,
           'family_id', f.id)), '[]'::jsonb)
    from catalogue.programme_families f
    join catalogue.domains d on d.id = f.domain_id;
$$;

create or replace function api.v1_verify(p_reference text)
returns jsonb
language sql
stable
security definer
set search_path = api, credentials, pg_temp
as $$
  select coalesce((select to_jsonb(v) from credentials.verify(p_reference) v), '{}'::jsonb);
$$;

revoke all on function api.v1_status() from public;
revoke all on function api.v1_gates() from public;
revoke all on function api.v1_catalogue() from public;
revoke all on function api.v1_verify(text) from public;

grant usage on schema api to anon, authenticated;
grant execute on function api.v1_status() to anon, authenticated;
grant execute on function api.v1_gates() to anon, authenticated;
grant execute on function api.v1_catalogue() to anon, authenticated;
grant execute on function api.v1_verify(text) to anon, authenticated;

comment on schema api is
  'The only schema meant for public exposure. Group schemas stay internal; every public read is a
   function here (K §4, K §11).';
