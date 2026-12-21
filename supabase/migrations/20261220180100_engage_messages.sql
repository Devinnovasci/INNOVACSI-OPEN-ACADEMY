-- H1: one shared notification pipeline for the whole platform (D42, D65, CF22).
-- Email, SMS and in-portal alerts; classes kept apart; SMS is notices only and never a login factor.

create table if not exists engage.message_templates (
  key text primary key,
  class engage.message_class not null,
  channel engage.message_channel not null,
  subject text,
  body text not null,
  description text,
  active boolean not null default true,
  created_at timestamptz not null default now()
);

-- Provider adapters sit behind a Launch Gate (CF22, S12); an adapter that has not
-- passed its gate stays switched off and the pipeline falls back.
create table if not exists engage.providers (
  name text primary key,
  channel engage.message_channel not null,
  launch_gate text not null,
  enabled boolean not null default false,
  config jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);

create table if not exists engage.preferences (
  user_id uuid primary key references core.profiles(user_id) on delete cascade,
  marketing_opt_out boolean not null default false,
  sms_opt_out boolean not null default false,
  quiet_from time not null default '20:00',
  quiet_to time not null default '07:00',
  updated_at timestamptz not null default now()
);

-- The subscriber list carries people with no account, so it holds its own token.
create table if not exists engage.subscribers (
  id uuid primary key default gen_random_uuid(),
  email text not null,
  name text,
  user_id uuid references core.profiles(user_id) on delete set null,
  segment text not null default 'public',
  source text,
  consent_at timestamptz,
  unsubscribed_at timestamptz,
  token text not null unique default replace(gen_random_uuid()::text, '-', ''),
  created_at timestamptz not null default now()
);
create unique index if not exists subscribers_email_key on engage.subscribers (lower(email));

create table if not exists engage.messages (
  id uuid primary key default gen_random_uuid(),
  class engage.message_class not null,
  channel engage.message_channel not null,
  template_key text references engage.message_templates(key),
  recipient uuid references core.profiles(user_id) on delete set null,
  to_address text,
  subject text,
  body text not null,
  status engage.message_status not null default 'queued',
  scheduled_at timestamptz not null default now(),
  sent_at timestamptz,
  failed_at timestamptz,
  error text,
  provider text,
  provider_ref text,
  fallback_of uuid references engage.messages(id) on delete set null,
  unsubscribe_token text,
  source text,
  dedupe_key text unique,
  created_at timestamptz not null default now()
);
create index if not exists messages_queue_idx on engage.messages (status, scheduled_at);
create index if not exists messages_recipient_idx on engage.messages (recipient, created_at desc);

-- §11: the three H offices, each on its own line.
create or replace function engage.is_comms_staff()
returns boolean
language sql
stable
security definer
set search_path = core, pg_temp
as $$
  select core.has_any_role(array['AlumniCommsOfficer', 'SuperAdmin']::core.role_type[]);
$$;

create or replace function engage.is_career_staff()
returns boolean
language sql
stable
security definer
set search_path = core, pg_temp
as $$
  select core.has_any_role(array['CareerServicesOfficer', 'SuperAdmin']::core.role_type[]);
$$;

create or replace function engage.is_support()
returns boolean
language sql
stable
security definer
set search_path = core, pg_temp
as $$
  select core.has_any_role(array['Support', 'SuperAdmin']::core.role_type[]);
$$;

create or replace function engage.prefs(p_user uuid)
returns engage.preferences
language plpgsql
security definer
set search_path = engage, core, pg_temp
as $$
declare
  v_row engage.preferences;
begin
  insert into engage.preferences (user_id) values (p_user)
  on conflict (user_id) do nothing;
  select * into v_row from engage.preferences where user_id = p_user;
  return v_row;
end;
$$;

create or replace function engage.set_preferences(
  p_marketing_opt_out boolean default null,
  p_sms_opt_out boolean default null,
  p_quiet_from time default null,
  p_quiet_to time default null
)
returns engage.preferences
language plpgsql
security definer
set search_path = engage, core, audit, pg_temp
as $$
declare
  v_actor uuid := core.current_actor();
  v_row engage.preferences;
begin
  if v_actor is null then
    raise exception 'Only a signed-in person sets notification preferences' using errcode = '42501';
  end if;
  perform engage.prefs(v_actor);

  update engage.preferences
     set marketing_opt_out = coalesce(p_marketing_opt_out, marketing_opt_out),
         sms_opt_out = coalesce(p_sms_opt_out, sms_opt_out),
         quiet_from = coalesce(p_quiet_from, quiet_from),
         quiet_to = coalesce(p_quiet_to, quiet_to),
         updated_at = now()
   where user_id = v_actor
  returning * into v_row;

  perform audit.log('engage.preferences_set', 'preferences', v_actor::text, null,
                    to_jsonb(v_row) - 'user_id');
  return v_row;
end;
$$;

-- {{key}} placeholders keep the templates data, never code.
create or replace function engage.render(p_template text, p_data jsonb default '{}'::jsonb)
returns text
language plpgsql
immutable
as $$
declare
  v_text text := p_template;
  v_key text;
begin
  for v_key in select jsonb_object_keys(coalesce(p_data, '{}'::jsonb))
  loop
    v_text := replace(v_text, '{{' || v_key || '}}', coalesce(p_data ->> v_key, ''));
  end loop;
  return v_text;
end;
$$;

create or replace function engage.unsubscribe(p_token text)
returns boolean
language plpgsql
security definer
set search_path = engage, audit, pg_temp
as $$
declare
  v_row engage.subscribers;
begin
  select * into v_row from engage.subscribers where token = p_token for update;
  if v_row.id is null then
    return false;
  end if;
  if v_row.unsubscribed_at is null then
    update engage.subscribers set unsubscribed_at = now() where id = v_row.id;
    if v_row.user_id is not null then
      perform engage.prefs(v_row.user_id);
      update engage.preferences set marketing_opt_out = true, updated_at = now()
       where user_id = v_row.user_id;
    end if;
    perform audit.log('engage.unsubscribed', 'subscriber', v_row.id::text, null,
                      jsonb_build_object('email', v_row.email));
  end if;
  return true;
end;
$$;

-- The one write path of the pipeline. Marketing needs a consenting recipient and
-- always carries an unsubscribe link; run-status, breach and consent messages are
-- never suppressed by a marketing opt-out (D42, D65).
create or replace function engage.send_message(
  p_class engage.message_class,
  p_channel engage.message_channel,
  p_recipient uuid default null,
  p_to text default null,
  p_template_key text default null,
  p_data jsonb default '{}'::jsonb,
  p_subject text default null,
  p_body text default null,
  p_scheduled_at timestamptz default null,
  p_source text default null,
  p_dedupe_key text default null
)
returns uuid
language plpgsql
security definer
set search_path = engage, core, audit, pg_temp
as $$
declare
  v_tpl engage.message_templates;
  v_subject text;
  v_body text;
  v_to text := p_to;
  v_status engage.message_status := 'queued';
  v_prefs engage.preferences;
  v_token text;
  v_id uuid;
  v_when timestamptz := coalesce(p_scheduled_at, now());
begin
  if p_template_key is not null then
    select * into v_tpl from engage.message_templates where key = p_template_key;
    if v_tpl.key is null then
      raise exception 'Unknown message template % (D42)', p_template_key using errcode = '23503';
    end if;
    if v_tpl.class <> p_class then
      raise exception 'Template % is a % message, not a % (D42)', p_template_key, v_tpl.class, p_class
        using errcode = '23514';
    end if;
    v_subject := coalesce(p_subject, v_tpl.subject);
    v_body := engage.render(v_tpl.body, p_data);
  else
    v_subject := p_subject;
    v_body := p_body;
  end if;
  if v_body is null then
    raise exception 'A message carries a body (D42)' using errcode = '23514';
  end if;

  if p_recipient is not null and v_to is null then
    select p.email into v_to from core.profiles p where p.user_id = p_recipient;
  end if;
  if v_to is null and p_channel <> 'in_portal' then
    raise exception 'A % message needs a destination (D42)', p_channel using errcode = '23514';
  end if;

  if p_recipient is not null then
    v_prefs := engage.prefs(p_recipient);
  end if;

  if p_class = 'marketing' then
    if v_prefs.marketing_opt_out then
      v_status := 'suppressed';
    elsif p_recipient is null and exists (
      select 1 from engage.subscribers s
       where lower(s.email) = lower(v_to) and s.unsubscribed_at is not null
    ) then
      v_status := 'suppressed';
    end if;
    select s.token into v_token from engage.subscribers s where lower(s.email) = lower(v_to);
    if v_token is null and v_to is not null then
      insert into engage.subscribers (email, name, user_id, segment, source, consent_at)
      values (lower(v_to),
              (select p.display_name from core.profiles p where p.user_id = p_recipient),
              p_recipient, 'public', 'marketing', now())
      on conflict (lower(email)) do update set user_id = coalesce(excluded.user_id, engage.subscribers.user_id)
      returning token into v_token;
    end if;
    v_body := v_body || E'\n\nUnsubscribe: ' ||
      coalesce(core.get_setting_text('engage.unsubscribe_base_url'),
               'https://www.innovasci.academy/unsubscribe') || '?token=' || v_token;
  elsif p_channel = 'sms' and v_prefs.sms_opt_out then
    v_status := 'suppressed';
  end if;

  -- Quiet hours are respected for SMS only; a notice waits for the window to open.
  if p_channel = 'sms' and v_status = 'queued' then
    if v_prefs.quiet_from is not null and v_prefs.quiet_to is not null
       and (now() at time zone 'Africa/Lagos')::time >= v_prefs.quiet_from
       and (now() at time zone 'Africa/Lagos')::time < v_prefs.quiet_to then
      v_when := greatest(v_when,
        ((now() at time zone 'Africa/Lagos')::date + v_prefs.quiet_to) at time zone 'Africa/Lagos');
    end if;
  end if;

  insert into engage.messages (class, channel, template_key, recipient, to_address, subject, body,
                               status, scheduled_at, unsubscribe_token, source, dedupe_key)
  values (p_class, p_channel, p_template_key, p_recipient, v_to, v_subject, v_body,
          v_status, v_when, v_token, p_source, p_dedupe_key)
  on conflict (dedupe_key) do nothing
  returning id into v_id;

  if v_id is null then
    select id into v_id from engage.messages where dedupe_key = p_dedupe_key;
    return v_id;
  end if;

  perform audit.log('engage.message_queued', 'message', v_id::text, null,
                    jsonb_build_object('class', p_class, 'channel', p_channel, 'status', v_status));
  return v_id;
end;
$$;

-- A critical deadline goes by email and SMS; the in-portal alert is always kept (D65).
create or replace function engage.notify(
  p_class engage.message_class,
  p_recipient uuid,
  p_template_key text,
  p_data jsonb default '{}'::jsonb,
  p_critical boolean default false,
  p_source text default null,
  p_dedupe_key text default null
)
returns uuid
language plpgsql
security definer
set search_path = engage, core, pg_temp
as $$
declare
  v_email uuid;
begin
  v_email := engage.send_message(p_class, 'email', p_recipient, null, p_template_key, p_data,
                                 null, null, null, p_source,
                                 case when p_dedupe_key is null then null else p_dedupe_key || ':email' end);
  perform engage.send_message(p_class, 'in_portal', p_recipient, null, p_template_key, p_data,
                              null, null, null, p_source,
                              case when p_dedupe_key is null then null else p_dedupe_key || ':portal' end);
  if p_critical then
    perform engage.send_message(p_class, 'sms', p_recipient, null, p_template_key, p_data,
                                 null, null, null, p_source,
                                 case when p_dedupe_key is null then null else p_dedupe_key || ':sms' end);
  end if;
  return v_email;
end;
$$;

-- Run-status messages never carry marketing and are never blocked by an opt-out (D42).
create or replace function engage.notify_run_status(
  p_run uuid,
  p_kind text,
  p_note text default null
)
returns integer
language plpgsql
security definer
set search_path = engage, catalogue, core, audit, pg_temp
as $$
declare
  v_row record;
  v_count integer := 0;
  v_code text;
begin
  if not core.has_any_role(array['Registrar', 'AcademicDirector', 'ProgrammeLead',
                                 'SuperAdmin']::core.role_type[]) then
    raise exception 'Only the Registry or a Programme Lead sends a run-status message (D42)'
      using errcode = '42501';
  end if;
  select f.code into v_code
    from catalogue.level_runs r
    join catalogue.cohorts ch on ch.id = r.cohort_id
    join catalogue.programmes p on p.id = ch.programme_id
    join catalogue.programme_families f on f.id = p.family_id
   where r.id = p_run;
  if v_code is null then
    raise exception 'Unknown level run % (D42)', p_run using errcode = '23503';
  end if;

  for v_row in select p.student_id from catalogue.student_level_progress p
                where p.level_run_id = p_run
  loop
    perform engage.send_message('run_status', 'email', v_row.student_id, null, 'run_status',
      jsonb_build_object('run', v_code, 'kind', p_kind, 'note', coalesce(p_note, '')),
      null, null, null, 'run:' || p_run::text,
      'run:' || p_run::text || ':' || p_kind || ':' || to_char(now(), 'YYYY-MM-DD') || ':email');
    perform engage.send_message('run_status', 'in_portal', v_row.student_id, null, 'run_status',
      jsonb_build_object('run', v_code, 'kind', p_kind, 'note', coalesce(p_note, '')),
      null, null, null, 'run:' || p_run::text,
      'run:' || p_run::text || ':' || p_kind || ':' || to_char(now(), 'YYYY-MM-DD') || ':portal');
    v_count := v_count + 1;
  end loop;

  perform audit.log('engage.run_status_sent', 'level_run', p_run::text, null,
                    jsonb_build_object('kind', p_kind, 'students', v_count));
  perform core.emit_event('engage.run_status_sent', 1, 'level_run', p_run,
    jsonb_build_object('kind', p_kind, 'students', v_count));
  return v_count;
end;
$$;

create or replace function engage.job_message_dispatch()
returns integer
language plpgsql
security definer
set search_path = engage, core, audit, pg_temp
as $$
declare
  v_row engage.messages;
  v_provider text;
  v_count integer := 0;
begin
  for v_row in
    select * from engage.messages
     where status = 'queued' and scheduled_at <= now()
     order by scheduled_at
     limit 500
     for update skip locked
  loop
    if v_row.channel = 'in_portal' then
      update engage.messages set status = 'sent', sent_at = now(), provider = 'portal'
       where id = v_row.id;
      v_count := v_count + 1;
      continue;
    end if;

    select p.name into v_provider
      from engage.providers p
     where p.channel = v_row.channel and p.enabled
     order by p.name
     limit 1;

    if v_provider is null then
      update engage.messages
         set status = 'failed', failed_at = now(),
             error = 'No enabled ' || v_row.channel || ' provider (CF22)'
       where id = v_row.id;
      -- SMS is never the only path: fall back to email and the in-portal alert (D65).
      if v_row.channel = 'sms' then
        perform engage.send_message(v_row.class, 'email', v_row.recipient, null, null,
                                   '{}'::jsonb, v_row.subject, v_row.body, null, v_row.source,
                                   v_row.dedupe_key || ':fallback-email');
        perform engage.send_message(v_row.class, 'in_portal', v_row.recipient, null, null,
                                   '{}'::jsonb, v_row.subject, v_row.body, null, v_row.source,
                                   v_row.dedupe_key || ':fallback-portal');
      end if;
      continue;
    end if;

    update engage.messages
       set status = 'sent', sent_at = now(), provider = v_provider,
           provider_ref = v_provider || ':' || left(md5(random()::text), 12)
     where id = v_row.id;
    v_count := v_count + 1;
  end loop;
  return v_count;
end;
$$;

create or replace view engage.v_inbox
with (security_invoker = true) as
  select m.id, m.class, m.subject, m.body, m.sent_at, m.created_at
    from engage.messages m
   where m.channel = 'in_portal'
     and m.recipient = core.current_actor()
     and m.status = 'sent'
   order by m.created_at desc;
