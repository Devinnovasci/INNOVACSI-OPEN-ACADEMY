-- Group J: the public pages that are prose rather than data (J §5, §14). Catalogue, dates and
-- fees never live here: they render from their owning group's data.
create table if not exists platform.public_pages (
  slug text primary key,
  app text not null default 'www' references platform.apps (code),
  title text not null,
  summary text not null,
  body jsonb not null default '[]'::jsonb,
  status text not null default 'published' check (status in ('draft', 'published')),
  sort_order integer not null default 100,
  updated_at timestamptz not null default now(),
  updated_by uuid
);

comment on column platform.public_pages.body is
  'An array of {heading, paragraphs[]} blocks. Numbers, fees and dates are never typed here.';

alter table platform.public_pages enable row level security;

drop policy if exists public_pages_read on platform.public_pages;
create policy public_pages_read on platform.public_pages
  for select to anon, authenticated using (status = 'published');

grant select on platform.public_pages to anon, authenticated;

-- The Alumni and Communications Officer owns public-site content (Master §18); the Super Admin
-- can also edit it.
create or replace function platform.set_public_page(
  p_slug text,
  p_title text,
  p_summary text,
  p_body jsonb,
  p_status text default 'published'
)
returns void
language plpgsql
security definer
set search_path = platform, core, audit
as $$
declare
  v_actor uuid := core.current_actor();
begin
  if v_actor is null or not (core.has_role('AlumniCommsOfficer') or core.has_role('SuperAdmin')) then
    raise exception 'Public-site content belongs to the Alumni and Communications Officer (J §5)'
      using errcode = '42501';
  end if;

  insert into platform.public_pages (slug, title, summary, body, status, updated_by)
  values (p_slug, p_title, p_summary, p_body, p_status, v_actor)
  on conflict (slug) do update
     set title = excluded.title,
         summary = excluded.summary,
         body = excluded.body,
         status = excluded.status,
         updated_at = now(),
         updated_by = v_actor;

  perform audit.log('platform.public_page_set', 'public_page', p_slug, null,
                    jsonb_build_object('status', p_status));
end;
$$;

revoke all on function platform.set_public_page(text, text, text, jsonb, text) from public;
grant execute on function platform.set_public_page(text, text, text, jsonb, text) to authenticated;
