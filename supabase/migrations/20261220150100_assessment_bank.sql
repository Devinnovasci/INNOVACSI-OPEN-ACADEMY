-- E1: the question bank, the blueprint and bank health (D56, D105).

create table if not exists assessment.question_items (
  id uuid primary key default gen_random_uuid(),
  course_id uuid not null references catalogue.courses(id) on delete cascade,
  author uuid not null references core.profiles(user_id),
  status assessment.item_status not null default 'draft',
  stem text not null,
  options jsonb not null,
  item_key text not null,
  difficulty assessment.item_difficulty not null default 'medium',
  topic text not null,
  use_count integer not null default 0 check (use_count >= 0),
  window_use_pct numeric(5, 2) not null default 0 check (window_use_pct between 0 and 100),
  reviewed_by uuid references core.profiles(user_id),
  reviewed_at timestamptz,
  rested_reason text,
  created_at timestamptz not null default now(),
  constraint item_has_options check (jsonb_array_length(options) >= 2),
  constraint item_key_is_an_option check (item_key <> '')
);

comment on table assessment.question_items is
  'One question. A paper is never assembled in advance: the engine draws from this bank at exam start (D72).';

create index if not exists question_items_course_idx on assessment.question_items (course_id, status, topic);

create table if not exists assessment.blueprints (
  id uuid primary key default gen_random_uuid(),
  assessment_kind assessment.assessment_kind not null,
  course_id uuid not null references catalogue.courses(id) on delete cascade,
  rules jsonb not null,
  draw_count integer not null check (draw_count > 0),
  created_by uuid not null references core.profiles(user_id),
  created_at timestamptz not null default now(),
  unique (assessment_kind, course_id),
  constraint blueprint_has_topics check (rules ? 'topics')
);

comment on table assessment.blueprints is
  'Counts per topic and difficulty for one assessment kind on one course (D56). The engine draws against it.';

create table if not exists assessment.item_analysis (
  id uuid primary key default gen_random_uuid(),
  item_id uuid not null references assessment.question_items(id) on delete cascade,
  assessment_id uuid not null,
  p_value numeric(4, 3) not null check (p_value between 0 and 1),
  discrimination numeric(4, 3) not null,
  flagged boolean not null default false,
  note text,
  analysed_at timestamptz not null default now(),
  unique (item_id, assessment_id)
);

comment on table assessment.item_analysis is
  'Item analysis after each exam; a flagged item is rested, never deleted (D105).';

-- Authoring -------------------------------------------------------------------------

create or replace function assessment.add_item(
  p_course uuid,
  p_stem text,
  p_options jsonb,
  p_key text,
  p_difficulty assessment.item_difficulty,
  p_topic text
)
returns uuid
language plpgsql
security definer
set search_path = core, assessment, audit, pg_temp
as $$
declare
  v_id uuid;
begin
  if not core.has_any_role(array['Instructor', 'CurriculumQualityLead', 'ExaminationOfficer', 'SuperAdmin']::core.role_type[]) then
    raise exception 'Only an Instructor writes a question, and the Examination Officer manages the bank (D56)' using errcode = '42501';
  end if;

  if not exists (select 1 from catalogue.courses where id = p_course) then
    raise exception 'Unknown course %', p_course using errcode = '23503';
  end if;

  if p_options is null or jsonb_array_length(p_options) < 2 then
    raise exception 'A question needs at least two options' using errcode = '23514';
  end if;

  insert into assessment.question_items (course_id, author, stem, options, item_key, difficulty, topic)
  values (p_course, core.current_actor(), p_stem, p_options, p_key, p_difficulty, p_topic)
  returning id into v_id;

  perform audit.log('item.added', 'question_item', v_id::text, null,
                    jsonb_build_object('course', p_course, 'topic', p_topic, 'difficulty', p_difficulty));
  return v_id;
end;
$$;

create or replace function assessment.review_item(p_item uuid, p_outcome text)
returns void
language plpgsql
security definer
set search_path = core, assessment, audit, pg_temp
as $$
declare
  v assessment.question_items;
begin
  if not core.has_any_role(array['CurriculumQualityLead', 'ExaminationOfficer', 'SuperAdmin']::core.role_type[]) then
    raise exception 'Only the Curriculum and Quality Lead reviews a question (D56)' using errcode = '42501';
  end if;

  if p_outcome not in ('reviewed', 'retired') then
    raise exception 'An item review is reviewed or retired, not %', p_outcome using errcode = '23514';
  end if;

  select * into v from assessment.question_items where id = p_item for update;
  if v.id is null then
    raise exception 'Unknown item %', p_item using errcode = '23503';
  end if;

  update assessment.question_items
     set status = p_outcome::assessment.item_status,
         reviewed_by = core.current_actor(),
         reviewed_at = now()
   where id = p_item;

  perform audit.log('item.' || p_outcome, 'question_item', p_item::text,
                    jsonb_build_object('status', v.status), jsonb_build_object('status', p_outcome));
end;
$$;

create or replace function assessment.activate_item(p_item uuid)
returns void
language plpgsql
security definer
set search_path = core, assessment, audit, pg_temp
as $$
declare
  v assessment.question_items;
begin
  if not core.has_any_role(array['ExaminationOfficer', 'SuperAdmin']::core.role_type[]) then
    raise exception 'Only the Examination Officer puts a question into the bank (D56)' using errcode = '42501';
  end if;

  select * into v from assessment.question_items where id = p_item for update;
  if v.id is null then
    raise exception 'Unknown item %', p_item using errcode = '23503';
  end if;
  if v.status <> 'reviewed' then
    raise exception 'An item is activated only after the Curriculum and Quality Lead has reviewed it' using errcode = '23514';
  end if;

  update assessment.question_items set status = 'active' where id = p_item;
  perform audit.log('item.activated', 'question_item', p_item::text,
                    jsonb_build_object('status', v.status), jsonb_build_object('status', 'active'));
end;
$$;

create or replace function assessment.rest_item(p_item uuid, p_reason text)
returns void
language plpgsql
security definer
set search_path = core, assessment, audit, pg_temp
as $$
declare
  v assessment.question_items;
begin
  if not core.has_any_role(array['CurriculumQualityLead', 'ExaminationOfficer', 'SuperAdmin']::core.role_type[]) then
    raise exception 'Only the Examination Officer or the Curriculum and Quality Lead rests an item (D105)' using errcode = '42501';
  end if;

  select * into v from assessment.question_items where id = p_item for update;
  if v.id is null then
    raise exception 'Unknown item %', p_item using errcode = '23503';
  end if;

  update assessment.question_items
     set status = 'rested', rested_reason = p_reason
   where id = p_item;

  perform audit.log('item.rested', 'question_item', p_item::text,
                    jsonb_build_object('status', v.status),
                    jsonb_build_object('status', 'rested', 'reason', p_reason));
end;
$$;

-- Bank health (D105) -----------------------------------------------------------------

create or replace function assessment.bank_size(p_course uuid)
returns integer
language sql
stable
security definer
set search_path = assessment, pg_temp
as $$
  select count(*)::integer from assessment.question_items
   where course_id = p_course and status = 'active';
$$;

comment on function assessment.bank_size(uuid) is
  'The active items in one course''s bank; a rested or retired item is not counted (D105).';

create or replace function assessment.bank_depth(p_course uuid, p_draw integer)
returns numeric
language sql
stable
security definer
set search_path = core, assessment, pg_temp
as $$
  select case when p_draw <= 0 then 0
              else round(assessment.bank_size(p_course)::numeric / p_draw, 2) end;
$$;

create or replace function assessment.bank_ok(p_course uuid, p_draw integer)
returns boolean
language sql
stable
security definer
set search_path = core, assessment, pg_temp
as $$
  select assessment.bank_depth(p_course, p_draw) >= core.get_setting_numeric('assessment.bank_depth_multiple');
$$;

comment on function assessment.bank_ok(uuid, integer) is
  'D105: the bank holds at least 3 times the items the largest assessment draws, so a make-up has 2 equivalent sets.';

create or replace function assessment.assert_bank_depth(p_course uuid, p_draw integer)
returns void
language plpgsql
stable
security definer
set search_path = core, assessment, pg_temp
as $$
begin
  if not assessment.bank_ok(p_course, p_draw) then
    raise exception 'The bank for this course holds % active items and the assessment draws %; at least % times the draw is required (D105)',
      assessment.bank_size(p_course), p_draw,
      core.get_setting_numeric('assessment.bank_depth_multiple')
      using errcode = '23514';
  end if;
end;
$$;

create or replace function assessment.set_blueprint(
  p_course uuid,
  p_kind assessment.assessment_kind,
  p_rules jsonb,
  p_draw integer
)
returns uuid
language plpgsql
security definer
set search_path = core, assessment, audit, pg_temp
as $$
declare
  v_id uuid;
begin
  if not core.has_any_role(array['ExaminationOfficer', 'CurriculumQualityLead', 'SuperAdmin']::core.role_type[]) then
    raise exception 'Only the Examination Officer sets a blueprint (D56)' using errcode = '42501';
  end if;

  insert into assessment.blueprints (assessment_kind, course_id, rules, draw_count, created_by)
  values (p_kind, p_course, p_rules, p_draw, core.current_actor())
  on conflict (assessment_kind, course_id) do update
    set rules = excluded.rules, draw_count = excluded.draw_count
  returning id into v_id;

  perform audit.log('blueprint.set', 'blueprint', v_id::text, null,
                    jsonb_build_object('course', p_course, 'kind', p_kind, 'draw', p_draw));
  return v_id;
end;
$$;

-- The draw. Never a pre-assembled paper: each instance takes its own items (D72).
create or replace function assessment.draw_items(
  p_course uuid,
  p_kind assessment.assessment_kind,
  p_exclude uuid[] default array[]::uuid[]
)
returns uuid[]
language plpgsql
security definer
set search_path = core, assessment, pg_temp
as $$
declare
  v_rules jsonb;
  v_topic record;
  v_item uuid;
  v_out uuid[] := array[]::uuid[];
  v_want integer;
begin
  select rules into v_rules from assessment.blueprints
   where course_id = p_course and assessment_kind = p_kind;

  if v_rules is null then
    raise exception 'No blueprint for % on this course, so no paper can be drawn (D56)', p_kind using errcode = '23514';
  end if;

  for v_topic in select key, value::integer as want from jsonb_each_text(v_rules -> 'topics') loop
    v_want := v_topic.want;
    for i in 1..v_want loop
      select id into v_item
        from assessment.question_items
       where course_id = p_course
         and topic = v_topic.key
         and status = 'active'
         and id <> all(p_exclude)
         and id <> all(v_out)
       order by use_count, random()
       limit 1;

      if v_item is null then
        raise exception 'The bank cannot draw % items on topic %; the bank is short (D105)', v_want, v_topic.key
          using errcode = '23514';
      end if;

      v_out := v_out || v_item;
    end loop;
  end loop;

  return v_out;
end;
$$;

create or replace function assessment.note_item_use(p_items uuid[])
returns void
language plpgsql
security definer
set search_path = assessment, pg_temp
as $$
begin
  update assessment.question_items
     set use_count = use_count + 1
   where id = any(p_items);
end;
$$;

-- D105: an item drawn in more than 40% of the sittings in a window is rested.
create or replace function assessment.rest_overused(p_course uuid, p_window_start timestamptz, p_window_end timestamptz)
returns integer
language plpgsql
security definer
set search_path = core, assessment, audit, pg_temp
as $$
declare
  v_sittings integer;
  v_pct numeric := core.get_setting_numeric('assessment.item_rest_pct');
  v_item record;
  v_count integer := 0;
begin
  if not core.has_any_role(array['ExaminationOfficer', 'CurriculumQualityLead', 'SuperAdmin']::core.role_type[]) then
    raise exception 'Only the Examination Officer or the Curriculum and Quality Lead rests an item (D105)' using errcode = '42501';
  end if;

  select count(*) into v_sittings
    from assessment.exam_instances i
    join assessment.assessments a on a.id = i.assessment_id
   where a.course_id = p_course
     and i.started_at between p_window_start and p_window_end;

  if v_sittings = 0 then
    return 0;
  end if;

  for v_item in
    select qi.id, count(*)::numeric * 100 / v_sittings as pct
      from assessment.exam_instances i
      join assessment.assessments a on a.id = i.assessment_id
      join assessment.question_items qi on qi.id = any(i.question_ids)
     where a.course_id = p_course
       and i.started_at between p_window_start and p_window_end
     group by qi.id
  loop
    update assessment.question_items
       set window_use_pct = round(v_item.pct, 2)
     where id = v_item.id;

    if v_item.pct > v_pct then
      update assessment.question_items
         set status = 'rested', rested_reason = 'Drawn in ' || round(v_item.pct, 1) || '% of the sittings in the window (D105)'
       where id = v_item.id and status = 'active';
      v_count := v_count + 1;
    end if;
  end loop;

  if v_count > 0 then
    perform audit.log('item.rested_overused', 'course', p_course::text, null,
                      jsonb_build_object('items', v_count, 'sittings', v_sittings));
  end if;
  return v_count;
end;
$$;

-- Item analysis after each exam (D56, D105). A flagged item is rested, never deleted.
create or replace function assessment.analyse_items(p_assessment uuid)
returns integer
language plpgsql
security definer
set search_path = core, assessment, audit, pg_temp
as $$
declare
  v_total integer;
  v_item uuid;
  v_correct integer;
  v_top numeric;
  v_bottom numeric;
  v_p numeric;
  v_d numeric;
  v_flagged boolean;
  v_count integer := 0;
begin
  if not core.has_any_role(array['ExaminationOfficer', 'CurriculumQualityLead', 'SuperAdmin']::core.role_type[]) then
    raise exception 'Only the Examination Officer or the Curriculum and Quality Lead runs item analysis (D56)' using errcode = '42501';
  end if;

  select count(*) into v_total from assessment.exam_instances
   where assessment_id = p_assessment and status = 'submitted';

  if v_total = 0 then
    return 0;
  end if;

  for v_item in select unnest(question_ids) from assessment.exam_instances where assessment_id = p_assessment limit 1 loop
    select count(*) into v_correct
      from assessment.exam_instances i
     where i.assessment_id = p_assessment
       and i.status = 'submitted'
       and (i.answers ->> v_item::text) = (select item_key from assessment.question_items where id = v_item);

    v_p := round(v_correct::numeric / v_total, 3);

    -- Discrimination: the share correct among the top half by score minus the bottom half.
    with scored as (
      select i.id,
             (select count(*) from jsonb_object_keys(i.answers) k
               where i.answers ->> k = (select item_key from assessment.question_items q where q.id = k::uuid)) as score
        from assessment.exam_instances i
       where i.assessment_id = p_assessment and i.status = 'submitted'
    ), halves as (
      select id, score, ntile(2) over (order by score desc) as half from scored
    )
    select coalesce(avg(case when (i.answers ->> v_item::text) = (select item_key from assessment.question_items where id = v_item) then 1 else 0 end) filter (where h.half = 1), 0),
           coalesce(avg(case when (i.answers ->> v_item::text) = (select item_key from assessment.question_items where id = v_item) then 1 else 0 end) filter (where h.half = 2), 0)
      into v_top, v_bottom
      from halves h join assessment.exam_instances i on i.id = h.id;

    v_d := round(v_top - v_bottom, 3);
    v_flagged := v_p < 0.2 or v_d < 0;

    insert into assessment.item_analysis (item_id, assessment_id, p_value, discrimination, flagged, note)
    values (v_item, p_assessment, v_p, v_d, v_flagged,
            case when v_flagged then 'p-value or discrimination outside the band' end)
    on conflict (item_id, assessment_id) do update
      set p_value = excluded.p_value, discrimination = excluded.discrimination,
          flagged = excluded.flagged, note = excluded.note, analysed_at = now();

    if v_flagged then
      update assessment.question_items
         set status = 'rested', rested_reason = 'Flagged by item analysis (D105)'
       where id = v_item and status = 'active';
      v_count := v_count + 1;
    end if;
  end loop;

  perform audit.log('items.analysed', 'assessment', p_assessment::text, null,
                    jsonb_build_object('sittings', v_total, 'flagged', v_count));
  return v_count;
end;
$$;
