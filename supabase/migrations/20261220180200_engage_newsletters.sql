-- H3: newsletters and campaigns (D42). Segments are data, every message carries an
-- unsubscribe link, and the subscriber list holds people with no account.

create table if not exists engage.campaigns (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  segment text not null,
  subject text not null,
  template_key text references engage.message_templates(key),
  body text not null,
  status engage.campaign_status not null default 'draft',
  scheduled_at timestamptz,
  created_by uuid not null references core.profiles(user_id),
  sent_at timestamptz,
  recipients integer not null default 0,
  suppressed integer not null default 0,
  created_at timestamptz not null default now()
);

create table if not exists engage.campaign_recipients (
  id uuid primary key default gen_random_uuid(),
  campaign uuid not null references engage.campaigns(id) on delete cascade,
  email text not null,
  user_id uuid references core.profiles(user_id) on delete set null,
  message uuid references engage.messages(id) on delete set null,
  status engage.message_status not null default 'queued',
  created_at timestamptz not null default now(),
  unique (campaign, email)
);

-- The four segments of D42. Alumni come from H's own alumni table, applicants from
-- the applications of C, students from the accounts of A.
create or replace function engage.segment_members(p_segment text)
returns table (user_id uuid, email text, name text)
language plpgsql
stable
security definer
set search_path = engage, core, admissions, pg_temp
as $$
begin
  if p_segment = 'students' then
    return query
      select p.user_id, p.email, p.display_name
        from core.profiles p
       where p.account_kind = 'student'
         and p.status in ('active', 'fee_cleared', 'full');
  elsif p_segment = 'applicants' then
    return query
      select distinct p.user_id, p.email, p.display_name
        from core.profiles p
        join admissions.applications a on a.user_id = p.user_id;
  elsif p_segment = 'alumni' then
    return query
      select p.user_id, p.email, p.display_name
        from engage.alumni al
        join core.profiles p on p.user_id = al.student;
  elsif p_segment = 'public' then
    return query
      select s.user_id, s.email, coalesce(s.name, split_part(s.email, '@', 1))
        from engage.subscribers s
       where s.segment = 'public' and s.unsubscribed_at is null;
  else
    raise exception 'Unknown audience segment % (D42)', p_segment using errcode = '23514';
  end if;
end;
$$;

create or replace function engage.subscribe(p_email text, p_name text default null)
returns text
language plpgsql
security definer
set search_path = engage, core, audit, pg_temp
as $$
declare
  v_actor uuid := core.current_actor();
  v_token text;
begin
  if p_email is null or position('@' in p_email) = 0 then
    raise exception 'A subscriber gives an email address (D42)' using errcode = '23514';
  end if;

  insert into engage.subscribers (email, name, user_id, segment, source, consent_at)
  values (lower(p_email), p_name, v_actor, 'public',
          case when v_actor is null then 'public-form' else 'account' end, now())
  on conflict (lower(email)) do update
    set name = coalesce(excluded.name, engage.subscribers.name),
        user_id = coalesce(excluded.user_id, engage.subscribers.user_id),
        consent_at = coalesce(engage.subscribers.consent_at, now()),
        unsubscribed_at = null
  returning token into v_token;

  perform audit.log('engage.subscribed', 'subscriber', lower(p_email), null,
                    jsonb_build_object('source', case when v_actor is null then 'public' else 'account' end));
  return v_token;
end;
$$;

create or replace function engage.schedule_campaign(
  p_name text,
  p_segment text,
  p_subject text,
  p_body text,
  p_scheduled_at timestamptz,
  p_template_key text default null
)
returns uuid
language plpgsql
security definer
set search_path = engage, core, audit, pg_temp
as $$
declare
  v_actor uuid := core.current_actor();
  v_id uuid;
begin
  if not engage.is_comms_staff() then
    raise exception 'Only the Alumni and Communications Officer runs a campaign (D42, D32)'
      using errcode = '42501';
  end if;
  if p_segment not in ('applicants', 'students', 'alumni', 'public') then
    raise exception 'Unknown audience segment % (D42)', p_segment using errcode = '23514';
  end if;
  if p_scheduled_at is null then
    raise exception 'A campaign has a send time (D42)' using errcode = '23514';
  end if;

  insert into engage.campaigns (name, segment, subject, template_key, body, status,
                                scheduled_at, created_by)
  values (p_name, p_segment, p_subject, p_template_key, p_body, 'scheduled', p_scheduled_at, v_actor)
  returning id into v_id;

  perform audit.log('engage.campaign_scheduled', 'campaign', v_id::text, null,
                    jsonb_build_object('segment', p_segment, 'at', p_scheduled_at));
  return v_id;
end;
$$;

create or replace function engage.cancel_campaign(p_campaign uuid)
returns void
language plpgsql
security definer
set search_path = engage, core, audit, pg_temp
as $$
declare
  v_row engage.campaigns;
begin
  if not engage.is_comms_staff() then
    raise exception 'Only the Alumni and Communications Officer cancels a campaign (D42)'
      using errcode = '42501';
  end if;
  select * into v_row from engage.campaigns where id = p_campaign for update;
  if v_row.id is null then
    raise exception 'Unknown campaign % (D42)', p_campaign using errcode = '23503';
  end if;
  if v_row.status = 'sent' then
    raise exception 'A sent campaign cannot be cancelled (D42)' using errcode = '23514';
  end if;
  update engage.campaigns set status = 'cancelled' where id = p_campaign;
  perform audit.log('engage.campaign_cancelled', 'campaign', p_campaign::text, null, null);
end;
$$;

create or replace function engage.job_campaign_send()
returns integer
language plpgsql
security definer
set search_path = engage, core, audit, pg_temp
as $$
declare
  v_campaign engage.campaigns;
  v_member record;
  v_message uuid;
  v_sent integer;
  v_suppressed integer;
  v_count integer := 0;
begin
  for v_campaign in
    select * from engage.campaigns
     where status = 'scheduled' and scheduled_at <= now()
     order by scheduled_at
     for update skip locked
  loop
    update engage.campaigns set status = 'sending' where id = v_campaign.id;
    v_sent := 0;
    v_suppressed := 0;

    for v_member in select * from engage.segment_members(v_campaign.segment)
    loop
      v_message := engage.send_message('marketing', 'email', v_member.user_id, v_member.email,
        v_campaign.template_key,
        jsonb_build_object('name', v_member.name, 'campaign', v_campaign.name,
                           'subject', v_campaign.subject, 'body', v_campaign.body),
        v_campaign.subject, v_campaign.body, null, 'campaign:' || v_campaign.id::text,
        'campaign:' || v_campaign.id::text || ':' || lower(v_member.email));
      insert into engage.campaign_recipients (campaign, email, user_id, message, status)
      select v_campaign.id, lower(v_member.email), v_member.user_id, v_message, m.status
        from engage.messages m where m.id = v_message
      on conflict (campaign, email) do nothing;
      if exists (select 1 from engage.messages m where m.id = v_message and m.status = 'suppressed') then
        v_suppressed := v_suppressed + 1;
      else
        v_sent := v_sent + 1;
      end if;
    end loop;

    update engage.campaigns
       set status = 'sent', sent_at = now(), recipients = v_sent, suppressed = v_suppressed
     where id = v_campaign.id;

    perform audit.log('engage.campaign_sent', 'campaign', v_campaign.id::text, null,
                      jsonb_build_object('recipients', v_sent, 'suppressed', v_suppressed));
    perform core.emit_event('engage.campaign_sent', 1, 'campaign', v_campaign.id,
      jsonb_build_object('segment', v_campaign.segment, 'recipients', v_sent));
    v_count := v_count + 1;
  end loop;
  return v_count;
end;
$$;
