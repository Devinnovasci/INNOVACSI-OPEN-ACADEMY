-- E6: extenuating circumstances, make-ups and platform failure (CF1).

create table if not exists assessment.extenuating_claims (
  id uuid primary key default gen_random_uuid(),
  student_id uuid not null references core.profiles(user_id) on delete cascade,
  level_run_id uuid not null references catalogue.level_runs(id) on delete cascade,
  item text not null,
  component assessment.component,
  item_on date not null,
  filed_at timestamptz not null default now(),
  evidence_ref text not null,
  status assessment.claim_status not null default 'filed',
  accepted boolean,
  decided_by uuid references core.profiles(user_id),
  decided_at timestamptz,
  note text
);

comment on table assessment.extenuating_claims is
  'CF1: filed within 5 working days of the missed item with evidence; the Examination Officer decides within 3 working days.';

create table if not exists assessment.incidents (
  id uuid primary key default gen_random_uuid(),
  kind assessment.incident_kind not null,
  started_at timestamptz not null,
  ended_at timestamptz not null,
  declared_by uuid[] not null,
  affected jsonb not null default '[]'::jsonb,
  minutes integer not null,
  created_at timestamptz not null default now(),
  constraint incident_ordered check (ended_at > started_at)
);

comment on table assessment.incidents is
  'CF1: an outage of more than 15 minutes inside an exam window gives every affected student a re-sit or an equal extension.';

create table if not exists assessment.incident_remedies (
  id uuid primary key default gen_random_uuid(),
  incident_id uuid not null references assessment.incidents(id) on delete cascade,
  student_id uuid not null references core.profiles(user_id) on delete cascade,
  remedy text not null,
  granted_at timestamptz not null default now(),
  unique (incident_id, student_id)
);

create or replace function assessment.file_claim(
  p_run uuid,
  p_item text,
  p_item_on date,
  p_evidence text,
  p_component assessment.component default null
)
returns uuid
language plpgsql
security definer
set search_path = core, assessment, audit, pg_temp
as $$
declare
  v_id uuid;
  v_accepted integer;
begin
  if not exists (select 1 from catalogue.student_level_progress
                  where student_id = core.current_actor() and level_run_id = p_run) then
    raise exception 'A claim is filed by a student on that run' using errcode = '42501';
  end if;

  if now() > (p_item_on + core.get_setting_int('assessment.claim_window_days'))::timestamptz then
    raise exception 'A claim is filed within % days of the missed item (CF1)',
      core.get_setting_int('assessment.claim_window_days') using errcode = '23514';
  end if;

  select count(*) into v_accepted from assessment.extenuating_claims
   where student_id = core.current_actor() and level_run_id = p_run and status = 'accepted';
  if v_accepted >= core.get_setting_int('assessment.claims_per_level') then
    raise exception 'At most % accepted claims are allowed per level; beyond that, leave applies (CF1, CF2)',
      core.get_setting_int('assessment.claims_per_level') using errcode = '23514';
  end if;

  insert into assessment.extenuating_claims (student_id, level_run_id, item, component, item_on, evidence_ref)
  values (core.current_actor(), p_run, p_item, p_component, p_item_on, p_evidence)
  returning id into v_id;

  perform audit.log('claim.filed', 'extenuating_claim', v_id::text, null,
                    jsonb_build_object('run', p_run, 'item', p_item));
  return v_id;
end;
$$;

create or replace function assessment.decide_claim(p_claim uuid, p_accepted boolean, p_note text default null)
returns void
language plpgsql
security definer
set search_path = core, assessment, audit, pg_temp
as $$
declare
  v assessment.extenuating_claims;
begin
  if not core.has_any_role(array['ExaminationOfficer', 'SuperAdmin']::core.role_type[]) then
    raise exception 'The Examination Officer decides an extenuating claim (CF1)' using errcode = '42501';
  end if;

  select * into v from assessment.extenuating_claims where id = p_claim for update;
  if v.id is null then
    raise exception 'Unknown claim %', p_claim using errcode = '23503';
  end if;
  if v.status <> 'filed' then
    raise exception 'This claim is already %', v.status using errcode = '23514';
  end if;

  update assessment.extenuating_claims
     set accepted = p_accepted,
         status = case when p_accepted then 'accepted' else 'refused' end::assessment.claim_status,
         decided_by = core.current_actor(), decided_at = now(), note = p_note
   where id = p_claim;

  perform audit.log('claim.decided', 'extenuating_claim', p_claim::text,
                    jsonb_build_object('status', v.status),
                    jsonb_build_object('accepted', p_accepted, 'note', p_note));
end;
$$;

comment on function assessment.decide_claim(uuid, boolean, text) is
  'CF1: accepted means a make-up with no penalty and no cap; refused scores the component 0 and the Appeals Panel is open.';

-- A make-up draws unseen items on a fresh instance and counts as the first sitting (CF1, D105).
create or replace function assessment.make_up_instance(p_claim uuid)
returns uuid
language plpgsql
security definer
set search_path = core, assessment, audit, pg_temp
as $$
declare
  v_claim assessment.extenuating_claims;
  v_assessment assessment.assessments;
  v_seed text;
  v_exclude uuid[];
  v_items uuid[];
  v_order integer[];
  v_options jsonb := '{}'::jsonb;
  v_keys text[];
  v_item uuid;
  v_id uuid;
begin
  if not core.has_any_role(array['ExaminationOfficer', 'SuperAdmin']::core.role_type[]) then
    raise exception 'Only the Examination Officer opens a make-up (CF1)' using errcode = '42501';
  end if;

  select * into v_claim from assessment.extenuating_claims where id = p_claim;
  if v_claim.id is null then
    raise exception 'Unknown claim %', p_claim using errcode = '23503';
  end if;
  if v_claim.status <> 'accepted' then
    raise exception 'A make-up follows an accepted claim (CF1)' using errcode = '23514';
  end if;

  select * into v_assessment from assessment.assessments
   where level_run_id = v_claim.level_run_id
     and (v_claim.component is null or kind::text = v_claim.component::text)
   order by window_start limit 1;

  if v_assessment.id is null then
    raise exception 'No assessment on this run matches the claim' using errcode = '23503';
  end if;

  perform assessment.assert_bank_depth(v_assessment.course_id,
    (select draw_count from assessment.blueprints where id = v_assessment.blueprint_id));

  select coalesce(array_agg(distinct qi), array[]::uuid[]) into v_exclude
    from assessment.exam_instances i
    join assessment.assessments a on a.id = i.assessment_id
    cross join lateral unnest(i.question_ids) as qi
   where a.level_run_id = v_claim.level_run_id and i.student_id = v_claim.student_id;

  v_items := assessment.draw_items(v_assessment.course_id, v_assessment.kind, v_exclude);
  v_seed := assessment.instance_seed(v_assessment.id, v_claim.student_id);

  select array_agg(g.idx order by md5(v_seed || ':' || g.idx::text)) into v_order
    from generate_subscripts(v_items, 1) as g(idx);

  foreach v_item in array v_items loop
    select array_agg(o ->> 'key' order by md5(v_seed || ':' || v_item::text || ':' || (o ->> 'key')))
      into v_keys
      from jsonb_array_elements((select options from assessment.question_items where id = v_item)) as o;
    v_options := v_options || jsonb_build_object(v_item::text, to_jsonb(v_keys));
  end loop;

  insert into assessment.exam_instances
    (assessment_id, student_id, question_ids, question_order, option_order, seed, sitting_type, ciphertext, events)
  values (v_assessment.id, v_claim.student_id, v_items, v_order, v_options, v_seed, 'automated',
          extensions.pgp_sym_encrypt(jsonb_build_object(
            'question_ids', v_items, 'question_order', v_order, 'option_order', v_options,
            'seed', v_seed, 'answers', '{}'::jsonb, 'make_up_for', p_claim)::text,
            assessment.instance_key(v_assessment.id)),
          jsonb_build_array(jsonb_build_object('kind', 'make_up', 'claim', p_claim, 'penalty', 0)))
  returning id into v_id;

  perform assessment.note_item_use(v_items);
  perform audit.log('instance.make_up', 'exam_instance', v_id::text, null,
                    jsonb_build_object('claim', p_claim, 'student', v_claim.student_id,
                                       'items', array_length(v_items, 1)));
  return v_id;
end;
$$;

-- Platform failure (CF1): the System Admin and the Examination Officer declare it jointly.
create or replace function assessment.declare_incident(
  p_kind assessment.incident_kind,
  p_started timestamptz,
  p_ended timestamptz,
  p_affected uuid[] default array[]::uuid[]
)
returns uuid
language plpgsql
security definer
set search_path = core, assessment, audit, pg_temp
as $$
declare
  v_id uuid;
  v_minutes integer;
  v_threshold integer := core.get_setting_int('assessment.incident_threshold_min');
  v_student uuid;
  v_declarers uuid[];
begin
  if not core.has_any_role(array['SystemAdmin', 'ExaminationOfficer', 'SuperAdmin']::core.role_type[]) then
    raise exception 'The System Admin and the Examination Officer declare an incident jointly (CF1)' using errcode = '42501';
  end if;

  if p_ended <= p_started then
    raise exception 'An incident needs an end after its start (CF1)' using errcode = '23514';
  end if;

  v_minutes := floor(extract(epoch from (p_ended - p_started)) / 60)::integer;

  select coalesce(array_agg(distinct r.user_id), array[]::uuid[]) into v_declarers
    from core.role_assignments r
   where r.role_type in ('SystemAdmin', 'ExaminationOfficer')
     and r.status = 'active';

  insert into assessment.incidents (kind, started_at, ended_at, declared_by, affected, minutes)
  values (p_kind, p_started, p_ended, v_declarers, to_jsonb(p_affected), v_minutes)
  returning id into v_id;

  if v_minutes > v_threshold then
    foreach v_student in array p_affected loop
      insert into assessment.incident_remedies (incident_id, student_id, remedy)
      values (v_id, v_student, 're-sit slot or an equal time extension')
      on conflict (incident_id, student_id) do nothing;
    end loop;
  end if;

  perform core.emit_event('incident.declared', 1, 'incident', v_id,
    jsonb_build_object('kind', p_kind, 'minutes', v_minutes, 'affected', to_jsonb(p_affected),
                       'remedy', v_minutes > v_threshold));
  perform audit.log('incident.declared', 'incident', v_id::text, null,
                    jsonb_build_object('kind', p_kind, 'minutes', v_minutes,
                                       'affected', array_length(p_affected, 1)));
  return v_id;
end;
$$;

comment on function assessment.declare_incident(assessment.incident_kind, timestamptz, timestamptz, uuid[]) is
  'CF1: an outage of more than 15 minutes inside an exam window gives every affected student a re-sit or an equal extension.';
