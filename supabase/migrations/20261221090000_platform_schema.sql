-- Group J — portals and user experience: the apps, the institution profile and navigation
-- as data (Sub-Master J §3, §8, §18A; Master §18).
create schema if not exists platform;

comment on schema platform is
  'Group J. Portals and user experience: the app registry, the institution profile and '
  'navigation as data. It owns no business rule; every rule comes from the owning group.';

grant usage on schema platform to anon, authenticated, service_role;

-- The five apps on their confirmed subdomains (J §3). A session on one is not a session on
-- another, so each app carries its own cookie scope.
create table if not exists platform.apps (
  code text primary key check (code in ('www', 'apply', 'learn', 'staff', 'verify')),
  label text not null,
  subdomain text not null unique,
  description text not null,
  status text not null default 'live' check (status in ('live', 'coming_soon')),
  created_at timestamptz not null default now()
);

insert into platform.apps (code, label, subdomain, description) values
  ('www', 'Public site', 'www', 'Catalogue, dates, fees, admission, scholarships, alumni, about, support.'),
  ('apply', 'Apply', 'apply', 'Account, readiness check, application, offer, payment and registration.'),
  ('learn', 'Student Portal', 'learn', 'Student Portal, alumni view, exam client, sponsor and employer views.'),
  ('staff', 'Staff Portal', 'staff', 'One platform, one dashboard per role, rendered from the role''s scope.'),
  ('verify', 'Verify a Certificate', 'verify', 'Public verification of a certificate or statement.')
on conflict do nothing;

-- The InstitutionProfile is the single home of the name, the tagline and the domain (J §4).
-- The tagline is read from here and is never shortened or typed into a page.
create table if not exists platform.institution_profile (
  id boolean primary key default true check (id),
  name text not null,
  legal_name text not null,
  tagline text not null,
  domain text not null,
  powered_by text not null,
  primary_locale text not null default 'en-GB',
  time_zone text not null default 'Africa/Lagos',
  language_of_instruction text not null default 'English',
  updated_at timestamptz not null default now(),
  updated_by uuid
);

insert into platform.institution_profile (name, legal_name, tagline, domain, powered_by)
values ('InnovaSci Open Academy', 'InnovaSci Open Academy Ltd',
        'Learn without limits. Lead without fear.',
        'innovasciopenacademy.com.ng', 'InnovaSci')
on conflict do nothing;

-- Navigation is data (J §8): a page is a row, never a role check in code. A route guard reads
-- this table, so a new page is a seed row, not a deployment.
create table if not exists platform.nav_items (
  id uuid primary key default gen_random_uuid(),
  app text not null references platform.apps (code) on delete cascade,
  parent_id uuid references platform.nav_items (id) on delete cascade,
  label text not null,
  route text not null,
  roles core.role_type[] not null default '{}',
  scope_kind core.org_unit_type,
  feature_flag text,
  is_public boolean not null default false,
  is_duty boolean not null default true,
  sort_order integer not null default 100,
  visible boolean not null default true,
  note text,
  updated_at timestamptz not null default now(),
  updated_by uuid,
  unique (app, route, label)
);

create index if not exists nav_items_app_idx on platform.nav_items (app, sort_order);
create index if not exists nav_items_parent_idx on platform.nav_items (parent_id);

comment on column platform.nav_items.roles is
  'Roles that may see the page. Empty with is_public means everyone, signed in or not.';
comment on column platform.nav_items.is_duty is
  'True for a page that discharges a duty of §3, §4 or §21A (CF27).';

-- Every app reads its own navigation; the anon key sees only public pages.
alter table platform.apps enable row level security;
alter table platform.institution_profile enable row level security;
alter table platform.nav_items enable row level security;

drop policy if exists apps_read on platform.apps;
create policy apps_read on platform.apps for select to anon, authenticated using (true);
drop policy if exists profile_read on platform.institution_profile;
create policy profile_read on platform.institution_profile for select to anon, authenticated using (true);
drop policy if exists nav_read_public on platform.nav_items;
create policy nav_read_public on platform.nav_items
  for select to anon using (is_public and visible);
drop policy if exists nav_read_signed_in on platform.nav_items;
create policy nav_read_signed_in on platform.nav_items
  for select to authenticated using (visible);

grant select on platform.apps, platform.institution_profile, platform.nav_items
  to anon, authenticated;

-- The navigation for one app, filtered by the roles the caller actually holds (J §8). The role
-- list is never taken from the client, so a page cannot be borrowed by asking for it.
create or replace function platform.nav_for(p_app text)
returns table (id uuid, parent_id uuid, label text, route text, sort_order integer, is_public boolean)
language sql
stable
security definer
set search_path = platform, core
as $$
  select n.id, n.parent_id, n.label, n.route, n.sort_order, n.is_public
    from platform.nav_items n
   where n.app = p_app
     and n.visible
     and (
       n.is_public
       or n.roles = '{}'
       or n.roles && coalesce((select array_agg(r.role_type) from core.current_roles() r),
                              '{}'::core.role_type[])
     )
   order by n.sort_order, n.label;
$$;

comment on function platform.nav_for(text) is
  'The pages of an app for the roles in force (J §8). Public pages come back for an anonymous visitor.';

-- The same filter for a role set resolved on the server (a scheduled digest, a test).
create or replace function platform.nav_for_roles(p_app text, p_roles core.role_type[])
returns table (id uuid, parent_id uuid, label text, route text, sort_order integer, is_public boolean)
language sql
stable
security definer
set search_path = platform, core
as $$
  select n.id, n.parent_id, n.label, n.route, n.sort_order, n.is_public
    from platform.nav_items n
   where n.app = p_app
     and n.visible
     and (n.is_public or n.roles = '{}' or n.roles && coalesce(p_roles, '{}'::core.role_type[]))
   order by n.sort_order, n.label;
$$;

revoke all on function platform.nav_for_roles(text, core.role_type[]) from public, anon, authenticated;

-- A role that has no page at all is a defect, not a design choice (CF27).
create or replace view platform.v_role_pages as
  select r.role_type,
         count(n.id) filter (where n.app = 'staff') as staff_pages,
         count(n.id) filter (where n.app = 'learn') as learn_pages
    from unnest(enum_range(null::core.role_type)) as r (role_type)
    left join platform.nav_items n
      on r.role_type = any (n.roles) and n.visible
   group by r.role_type;

comment on view platform.v_role_pages is
  'Pages per role, so the duty-to-page rule of CF27 has a query behind it.';

grant select on platform.v_role_pages to authenticated;

-- Super Admin edits navigation (J §8); nobody else writes it.
create or replace function platform.set_nav_item(
  p_app text,
  p_label text,
  p_route text,
  p_roles core.role_type[] default '{}',
  p_is_public boolean default false,
  p_scope_kind core.org_unit_type default null,
  p_feature_flag text default null,
  p_sort_order integer default 100,
  p_note text default null
)
returns uuid
language plpgsql
security definer
set search_path = platform, core, audit
as $$
declare
  v_actor uuid := core.current_actor();
  v_id uuid;
begin
  if v_actor is null or not core.has_role('SuperAdmin') then
    raise exception 'Only the Super Admin edits navigation (J §8)' using errcode = '42501';
  end if;

  insert into platform.nav_items (app, label, route, roles, is_public, scope_kind, feature_flag,
                                  sort_order, note, updated_by)
  values (p_app, p_label, p_route, coalesce(p_roles, '{}'), p_is_public, p_scope_kind,
          p_feature_flag, p_sort_order, p_note, v_actor)
  on conflict (app, route, label) do update
     set roles = excluded.roles,
         is_public = excluded.is_public,
         scope_kind = excluded.scope_kind,
         feature_flag = excluded.feature_flag,
         sort_order = excluded.sort_order,
         note = excluded.note,
         updated_at = now(),
         updated_by = v_actor
  returning id into v_id;

  perform audit.log('platform.nav_item_set', 'nav_item', v_id::text, null,
                    jsonb_build_object('app', p_app, 'route', p_route, 'label', p_label));
  return v_id;
end;
$$;

create or replace function platform.hide_nav_item(p_id uuid, p_hidden boolean default true)
returns void
language plpgsql
security definer
set search_path = platform, core, audit
as $$
declare
  v_actor uuid := core.current_actor();
begin
  if v_actor is null or not core.has_role('SuperAdmin') then
    raise exception 'Only the Super Admin edits navigation (J §8)' using errcode = '42501';
  end if;

  update platform.nav_items
     set visible = not p_hidden, updated_at = now(), updated_by = v_actor
   where id = p_id;

  perform audit.log('platform.nav_item_hidden', 'nav_item', p_id::text, null,
                    jsonb_build_object('hidden', p_hidden));
end;
$$;

-- The profile is data too: the tagline is changed by the Super Admin, not by a deploy.
create or replace function platform.set_tagline(p_tagline text)
returns void
language plpgsql
security definer
set search_path = platform, core, audit
as $$
declare
  v_actor uuid := core.current_actor();
begin
  if v_actor is null or not core.has_role('SuperAdmin') then
    raise exception 'Only the Super Admin edits the institution profile (J §4)' using errcode = '42501';
  end if;
  if p_tagline is null or length(trim(p_tagline)) < 10 then
    raise exception 'The tagline is the full sentence of §18A (J §4)' using errcode = '23514';
  end if;

  update platform.institution_profile
     set tagline = p_tagline, updated_at = now(), updated_by = v_actor;

  perform audit.log('platform.tagline_set', 'institution_profile', 'true', null,
                    jsonb_build_object('tagline', p_tagline));
end;
$$;

revoke all on function platform.set_nav_item(text, text, text, core.role_type[], boolean,
                                             core.org_unit_type, text, integer, text) from public;
revoke all on function platform.hide_nav_item(uuid, boolean) from public;
revoke all on function platform.set_tagline(text) from public;
grant execute on function platform.set_nav_item(text, text, text, core.role_type[], boolean,
                                                core.org_unit_type, text, integer, text) to authenticated;
grant execute on function platform.hide_nav_item(uuid, boolean) to authenticated;
grant execute on function platform.set_tagline(text) to authenticated;
grant execute on function platform.nav_for(text) to anon, authenticated;
