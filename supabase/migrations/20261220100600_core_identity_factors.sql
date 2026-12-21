-- A3/A4: staff and student second factors, sessions, trusted devices, factor resets
-- (D18, D103, CF4, Pack S4).

create table if not exists core.student_security (
  user_id uuid primary key references core.profiles(user_id) on delete cascade,
  second_factor_enrolled_at timestamptz,
  factor_type core.factor_type,
  reduced_assurance boolean not null default false,
  recovery_codes_issued_at timestamptz,
  updated_at timestamptz not null default now()
);

comment on table core.student_security is
  'Student factor state (D103, CF4). Reduced assurance marks the audited email-code fallback and is reviewed by Support each intake.';

drop trigger if exists student_security_set_updated_at on core.student_security;
create trigger student_security_set_updated_at
  before update on core.student_security
  for each row execute function core.set_updated_at();

create table if not exists core.trusted_devices (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references core.profiles(user_id) on delete cascade,
  device_hash text not null,
  label text,
  trusted_until timestamptz not null,
  created_at timestamptz not null default now(),
  unique (user_id, device_hash)
);

comment on table core.trusted_devices is
  'A private device may be trusted for up to 30 days (data). Never trusted for proctored assessments, contact or payment changes, or certificate download (CF4).';

create table if not exists core.active_sessions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references core.profiles(user_id) on delete cascade,
  session_ref text not null,
  device_hash text,
  context core.session_context not null default 'general',
  started_at timestamptz not null default now(),
  ended_at timestamptz
);

comment on table core.active_sessions is
  'Sessions the student can see and end (CF4). During an exam only one active session is allowed.';

create unique index if not exists active_sessions_one_exam_session
  on core.active_sessions (user_id)
  where context = 'exam' and ended_at is null;

create table if not exists core.factor_resets (
  id uuid primary key default gen_random_uuid(),
  subject_user uuid not null references core.profiles(user_id) on delete cascade,
  subject_kind core.account_kind not null check (subject_kind in ('staff', 'student')),
  requested_by uuid not null references core.profiles(user_id),
  identity_check core.identity_check_kind not null,
  approver_1 uuid references core.profiles(user_id),
  approver_2 uuid references core.profiles(user_id),
  status core.factor_reset_status not null default 'pending',
  note text,
  created_at timestamptz not null default now(),
  decided_at timestamptz,
  constraint factor_resets_two_distinct_approvers check (
    approver_2 is null or (approver_1 is not null and approver_1 <> approver_2)
  )
);

comment on table core.factor_resets is
  'A lost factor needs an identity check and a second approver (D103, 5.3). Every reset is audit-logged and counted.';

create index if not exists factor_resets_subject_idx on core.factor_resets (subject_user, created_at desc);
create index if not exists factor_resets_status_idx on core.factor_resets (status);

-- GoTrue owns auth.mfa_factors and auth.sessions. They exist on a hosted project but not in
-- the bare Postgres image, so every reference is guarded and the triggers are installed
-- only when the table is present.
create or replace function core.auth_factor_verified(p_user uuid)
returns boolean
language plpgsql
stable
security definer
set search_path = core, pg_temp
as $$
begin
  if to_regclass('auth.mfa_factors') is null then
    return false;
  end if;
  return exists (
    select 1 from auth.mfa_factors f
    where f.user_id = p_user and f.status = 'verified'
  );
end;
$$;

create or replace function core.auth_factor_count(p_user uuid, p_exclude uuid default null)
returns integer
language plpgsql
stable
security definer
set search_path = core, pg_temp
as $$
declare
  n integer;
begin
  if to_regclass('auth.mfa_factors') is null then
    return 0;
  end if;
  select count(*) into n
  from auth.mfa_factors f
  where f.user_id = p_user
    and f.status = 'verified'
    and (p_exclude is null or f.id <> p_exclude);
  return n;
end;
$$;

create or replace function core.revoke_auth_sessions(p_user uuid)
returns void
language plpgsql
security definer
set search_path = core, pg_temp
as $$
begin
  if to_regclass('auth.sessions') is not null then
    delete from auth.sessions where user_id = p_user;
  end if;
end;
$$;

-- A staff account cannot be active without a verified factor; a student cannot reach
-- fee_cleared or full without an enrolled factor (D18, D103).
create or replace function core.enforce_profile_factor()
returns trigger
language plpgsql
security definer
set search_path = core, pg_temp
as $$
declare
  has_auth_factor boolean;
  has_student_factor boolean;
begin
  if new.account_kind = 'staff' and new.status = 'active' then
    has_auth_factor := core.auth_factor_verified(new.user_id);

    if not has_auth_factor then
      raise exception 'An active staff account cannot exist without an enrolled second factor (D18)'
        using errcode = '23514';
    end if;
  end if;

  if new.account_kind = 'student' and new.status in ('fee_cleared', 'full') then
    select exists (
      select 1 from core.student_security s
      where s.user_id = new.user_id and s.second_factor_enrolled_at is not null
    ) into has_student_factor;

    if not has_student_factor then
      raise exception 'A student cannot reach % without an enrolled second factor (D103)', new.status
        using errcode = '23514';
    end if;
  end if;

  return new;
end;
$$;

drop trigger if exists profiles_require_factor on core.profiles;
create trigger profiles_require_factor
  before insert or update of status, account_kind on core.profiles
  for each row execute function core.enforce_profile_factor();

-- Enrolling a factor moves an invited staff account to active and records the student state.
create or replace function core.on_factor_enrolled()
returns trigger
language plpgsql
security definer
set search_path = core, audit, pg_temp
as $$
declare
  kind core.account_kind;
  mapped core.factor_type;
begin
  if new.status <> 'verified' then
    return new;
  end if;

  mapped := case new.factor_type::text
              when 'totp' then 'totp'::core.factor_type
              when 'webauthn' then 'passkey'::core.factor_type
              else 'email_code'::core.factor_type
            end;

  select account_kind into kind from core.profiles where user_id = new.user_id;

  if kind = 'staff' then
    update core.profiles
       set status = 'active'
     where user_id = new.user_id and status = 'invited';
  end if;

  if kind = 'student' then
    insert into core.student_security (user_id, second_factor_enrolled_at, factor_type)
    values (new.user_id, now(), mapped)
    on conflict (user_id) do update
      set second_factor_enrolled_at = coalesce(core.student_security.second_factor_enrolled_at, now()),
          factor_type = excluded.factor_type,
          reduced_assurance = (excluded.factor_type = 'email_code'),
          updated_at = now();

    perform audit.log('student.factor_enrolled', 'profile', new.user_id::text, null,
      jsonb_build_object('factor_type', mapped));
    perform core.emit_event('student.factor_enrolled', 1, 'profile', new.user_id,
      jsonb_build_object('factor_type', mapped));
  end if;

  return new;
end;
$$;

create or replace function core.install_auth_factor_triggers()
returns void
language plpgsql
security definer
as $$
begin
  if to_regclass('auth.mfa_factors') is null then
    return;
  end if;

  if not exists (select 1 from pg_trigger where tgname = 'mfa_factors_on_enrolled') then
    create trigger mfa_factors_on_enrolled
      after insert or update of status on auth.mfa_factors
      for each row execute function core.on_factor_enrolled();
  end if;

  if not exists (select 1 from pg_trigger where tgname = 'mfa_factors_prevent_last_removal') then
    create trigger mfa_factors_prevent_last_removal
      before delete on auth.mfa_factors
      for each row execute function core.prevent_last_factor_removal();
  end if;
end;
$$;


-- An active staff account may not lose its last verified factor.
create or replace function core.prevent_last_factor_removal()
returns trigger
language plpgsql
security definer
set search_path = core, pg_temp
as $$
declare
  kind core.account_kind;
  st core.account_status;
  remaining integer;
begin
  select account_kind, status into kind, st from core.profiles where user_id = old.user_id;

  if kind = 'staff' and st = 'active' and old.status = 'verified' then
    remaining := core.auth_factor_count(old.user_id, old.id);

    if remaining = 0 then
      raise exception 'An active staff account cannot lose its last second factor (D18)'
        using errcode = '23514';
    end if;
  end if;

  return old;
end;
$$;



-- Trusted devices -----------------------------------------------------------------

create or replace function core.trust_device(p_device_hash text, p_label text default null)
returns timestamptz
language plpgsql
security definer
set search_path = core, audit, pg_temp
as $$
declare
  actor uuid := core.current_actor();
  days integer := coalesce(core.get_setting_int('security.trusted_device_days'), 30);
  until_ts timestamptz;
begin
  if actor is null then
    raise exception 'Sign in first' using errcode = '42501';
  end if;

  if days > 30 then
    raise exception 'A trusted device may not exceed 30 days (CF4)' using errcode = '23514';
  end if;

  until_ts := now() + make_interval(days => days);

  insert into core.trusted_devices (user_id, device_hash, label, trusted_until)
  values (actor, p_device_hash, p_label, until_ts)
  on conflict (user_id, device_hash) do update
    set trusted_until = excluded.trusted_until,
        label = coalesce(excluded.label, core.trusted_devices.label);

  perform audit.log('device.trusted', 'profile', actor::text, null,
    jsonb_build_object('device_hash', p_device_hash, 'trusted_until', until_ts));

  return until_ts;
end;
$$;

create or replace function core.device_trusted(p_device_hash text)
returns boolean
language sql
stable
security definer
set search_path = core, pg_temp
as $$
  select exists (
    select 1 from core.trusted_devices d
    where d.user_id = core.current_actor()
      and d.device_hash = p_device_hash
      and d.trusted_until > now()
  )
$$;

-- Trusted devices never excuse these actions (CF4).
create or replace function core.requires_fresh_factor(p_context core.session_context)
returns boolean
language sql
immutable
as $$
  select p_context in ('exam', 'privileged')
$$;

-- Sessions ------------------------------------------------------------------------

create or replace function core.register_session(
  p_session_ref text,
  p_device_hash text default null,
  p_context core.session_context default 'general'
)
returns uuid
language plpgsql
security definer
set search_path = core, audit, pg_temp
as $$
declare
  actor uuid := core.current_actor();
  new_id uuid;
begin
  if actor is null then
    raise exception 'Sign in first' using errcode = '42501';
  end if;

  if p_context = 'exam' then
    if exists (select 1 from core.active_sessions s
               where s.user_id = actor and s.context = 'exam' and s.ended_at is null) then
      perform audit.log('session.exam_refused', 'profile', actor::text, null,
        jsonb_build_object('session_ref', p_session_ref));
      raise exception 'Only one active session is allowed during an exam (CF4)'
        using errcode = '23505';
    end if;
  end if;

  insert into core.active_sessions (user_id, session_ref, device_hash, context)
  values (actor, p_session_ref, p_device_hash, p_context)
  returning id into new_id;

  return new_id;
end;
$$;

create or replace function core.end_session(p_session_id uuid)
returns void
language plpgsql
security definer
set search_path = core, audit, pg_temp
as $$
declare
  actor uuid := core.current_actor();
  s core.active_sessions;
begin
  select * into s from core.active_sessions where id = p_session_id;
  if s.id is null then
    raise exception 'Session % does not exist', p_session_id using errcode = '23503';
  end if;

  if s.user_id <> actor and not core.has_role('SuperAdmin') and not core.has_role('Support') then
    raise exception 'Not your session' using errcode = '42501';
  end if;

  update core.active_sessions set ended_at = now() where id = p_session_id;
  perform audit.log('session.ended', 'profile', s.user_id::text, null,
    jsonb_build_object('session_id', p_session_id));
end;
$$;

create or replace function core.end_all_sessions(p_user uuid)
returns integer
language plpgsql
security definer
set search_path = core, audit, pg_temp
as $$
declare
  is_privileged boolean := core.is_privileged_context();
  closed integer;
begin
  if not is_privileged and p_user <> core.current_actor()
     and not core.has_role('SuperAdmin') and not core.has_role('Support') then
    raise exception 'Not allowed to end another person''s sessions' using errcode = '42501';
  end if;

  update core.active_sessions set ended_at = now()
   where user_id = p_user and ended_at is null;
  get diagnostics closed = row_count;

  perform core.revoke_auth_sessions(p_user);

  perform audit.log('sessions.revoked', 'profile', p_user::text, null,
    jsonb_build_object('count', closed));
  return closed;
end;
$$;

comment on function core.end_all_sessions(uuid) is
  'Revokes every session, used by a factor reset and by the student Security page (CF4).';

-- Factor resets -------------------------------------------------------------------

create or replace function core.request_factor_reset(
  p_subject_user uuid,
  p_identity_check core.identity_check_kind,
  p_note text default null
)
returns uuid
language plpgsql
security definer
set search_path = core, audit, pg_temp
as $$
declare
  actor uuid := core.current_actor();
  kind core.account_kind;
  new_id uuid;
begin
  if not (core.has_role('Support') or core.has_role('SuperAdmin')) then
    raise exception 'Only Support performs the identity check for a factor reset' using errcode = '42501';
  end if;

  select account_kind into kind from core.profiles where user_id = p_subject_user;
  if kind is null then
    raise exception 'Profile % does not exist', p_subject_user using errcode = '23503';
  end if;

  insert into core.factor_resets (subject_user, subject_kind, requested_by, identity_check, note)
  values (p_subject_user, kind, actor, p_identity_check, p_note)
  returning id into new_id;

  perform audit.log('factor_reset.requested', 'factor_reset', new_id::text, null,
    jsonb_build_object('subject_user', p_subject_user, 'identity_check', p_identity_check));

  return new_id;
end;
$$;

create or replace function core.approve_factor_reset(p_reset_id uuid, p_note text default null)
returns core.factor_reset_status
language plpgsql
security definer
set search_path = core, audit, pg_temp
as $$
declare
  actor uuid := core.current_actor();
  r core.factor_resets;
  is_staff_reset boolean;
  resets_recent integer;
  review_threshold integer := coalesce(core.get_setting_int('security.repeated_factor_reset_review_after'), 3);
begin
  select * into r from core.factor_resets where id = p_reset_id for update;
  if r.id is null then
    raise exception 'Factor reset % does not exist', p_reset_id using errcode = '23503';
  end if;
  if r.status <> 'pending' then
    raise exception 'Factor reset % is already %', p_reset_id, r.status using errcode = '23514';
  end if;

  is_staff_reset := r.subject_kind = 'staff';

  if is_staff_reset then
    if not (core.has_role('SuperAdmin') or core.has_role('SystemAdmin')) then
      raise exception 'A staff factor reset needs the Super Admin or the System Admin' using errcode = '42501';
    end if;
  else
    if not core.has_role('Support') then
      raise exception 'A student factor reset needs a Support officer' using errcode = '42501';
    end if;
  end if;

  if r.approver_1 is null then
    update core.factor_resets set approver_1 = actor where id = p_reset_id;
    perform audit.log('factor_reset.first_approval', 'factor_reset', p_reset_id::text, null,
      jsonb_build_object('approver', actor));
    return 'pending';
  end if;

  if r.approver_1 = actor then
    raise exception 'A second, different officer must approve the reset (D103)' using errcode = '23514';
  end if;

  update core.factor_resets
     set approver_2 = actor,
         status = 'approved',
         decided_at = now(),
         note = coalesce(p_note, note)
   where id = p_reset_id;

  -- Every session is revoked and the student re-enrols a factor at next sign-in.
  perform core.end_all_sessions(r.subject_user);

  update core.student_security
     set second_factor_enrolled_at = null, recovery_codes_issued_at = null, updated_at = now()
   where user_id = r.subject_user;

  perform audit.log('factor_reset.approved', 'factor_reset', p_reset_id::text,
    jsonb_build_object('status', 'pending'),
    jsonb_build_object('status', 'approved', 'approver_1', r.approver_1, 'approver_2', actor));

  perform core.emit_event('factor_reset.approved', 1, 'factor_reset', p_reset_id,
    jsonb_build_object('subject_user', r.subject_user, 'subject_kind', r.subject_kind));

  -- Repeated resets on one account go to the Examination Officer's identity review (CF4).
  select count(*) into resets_recent
  from core.factor_resets fr
  where fr.subject_user = r.subject_user
    and fr.status = 'approved'
    and fr.decided_at > now() - interval '90 days';

  if resets_recent >= review_threshold then
    perform core.create_task(
      'Identity review: repeated factor resets',
      'ExaminationOfficer',
      format('%s factor resets in 90 days for %s', resets_recent, r.subject_user),
      now() + interval '5 days',
      'factor_reset_review');
  end if;

  return 'approved';
end;
$$;

create or replace function core.refuse_factor_reset(p_reset_id uuid, p_note text)
returns void
language plpgsql
security definer
set search_path = core, audit, pg_temp
as $$
begin
  if not (core.has_role('Support') or core.has_role('SuperAdmin')) then
    raise exception 'Only Support refuses a factor reset' using errcode = '42501';
  end if;

  update core.factor_resets
     set status = 'refused', decided_at = now(), note = p_note
   where id = p_reset_id and status = 'pending';

  if not found then
    raise exception 'Factor reset % is not pending', p_reset_id using errcode = '23514';
  end if;

  perform audit.log('factor_reset.refused', 'factor_reset', p_reset_id::text, null,
    jsonb_build_object('note', p_note));
end;
$$;

create or replace view core.v_student_security as
select p.user_id,
       p.display_name,
       p.email,
       p.status,
       s.second_factor_enrolled_at,
       s.factor_type,
       s.reduced_assurance,
       s.recovery_codes_issued_at
from core.profiles p
left join core.student_security s on s.user_id = p.user_id
where p.account_kind = 'student';

comment on view core.v_student_security is 'Support and the student Security page read this (A7).';

-- GoTrue owns the factor table; install the triggers once it is present.
select core.install_auth_factor_triggers();
