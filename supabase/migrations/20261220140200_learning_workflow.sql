-- D2: the authoring workflow and the rules a course must meet (§9, D88).
-- draft -> submitted -> quality review -> Programme Lead -> Academic Director -> published.

create or replace function learning.can_author()
returns boolean
language sql
stable
security definer
set search_path = core, pg_temp
as $$
  select core.has_any_role(array['Instructor', 'ProgrammeLead', 'CurriculumQualityLead', 'SuperAdmin']::core.role_type[]);
$$;

comment on function learning.can_author() is
  'The instructor builds the courses they teach (D88); the leads and the Super Admin may act for them.';

create or replace function learning.family_count(p_course uuid)
returns integer
language sql
stable
security definer
set search_path = catalogue, pg_temp
as $$
  select count(distinct l.programme_id)
  from catalogue.course_levels cl
  join catalogue.levels l on l.id = cl.level_id
  where cl.course_id = p_course;
$$;

create or replace function learning.create_version(
  p_course uuid,
  p_hours numeric,
  p_guide jsonb default '{}'::jsonb
)
returns uuid
language plpgsql
security definer
set search_path = core, catalogue, learning, audit, pg_temp
as $$
declare
  v_no integer;
  v_id uuid;
begin
  if not learning.can_author() then
    raise exception 'Only an instructor or a lead starts a course version' using errcode = '42501';
  end if;

  if not exists (select 1 from catalogue.courses where id = p_course) then
    raise exception 'Course % does not exist', p_course using errcode = '23503';
  end if;

  select coalesce(max(version_no), 0) + 1 into v_no
  from learning.course_versions where course_id = p_course;

  insert into learning.course_versions (course_id, version_no, course_hours, guide, authored_by)
  values (p_course, v_no, p_hours, coalesce(p_guide, '{}'::jsonb), core.current_actor())
  returning id into v_id;

  insert into learning.approvals (version_id) values (v_id);

  perform audit.log('course.version_started', 'course_version', v_id::text, null,
    jsonb_build_object('course_id', p_course, 'version_no', v_no, 'hours', p_hours));
  return v_id;
end;
$$;

create or replace function learning.add_module(p_version uuid, p_ordinal integer, p_title text)
returns uuid
language plpgsql
security definer
set search_path = core, learning, pg_temp
as $$
declare
  v_id uuid;
  v_state learning.version_state;
begin
  if not learning.can_author() then
    raise exception 'Only an instructor or a lead edits a version' using errcode = '42501';
  end if;

  select state into v_state from learning.course_versions where id = p_version;
  if v_state is null then
    raise exception 'Version % does not exist', p_version using errcode = '23503';
  end if;
  if v_state not in ('draft', 'submitted') then
    raise exception 'A version in % is frozen; start a new version instead (CF13)', v_state using errcode = '23514';
  end if;

  insert into learning.modules (course_version_id, ordinal, title)
  values (p_version, p_ordinal, p_title)
  returning id into v_id;
  return v_id;
end;
$$;

create or replace function learning.add_lesson(
  p_module uuid,
  p_ordinal integer,
  p_title text,
  p_kind learning.lesson_kind,
  p_hours numeric,
  p_stream text default null
)
returns uuid
language plpgsql
security definer
set search_path = core, learning, pg_temp
as $$
declare
  v_id uuid;
  v_state learning.version_state;
begin
  if not learning.can_author() then
    raise exception 'Only an instructor or a lead edits a version' using errcode = '42501';
  end if;

  select v.state into v_state
  from learning.modules m join learning.course_versions v on v.id = m.course_version_id
  where m.id = p_module;
  if v_state is null then
    raise exception 'Module % does not exist', p_module using errcode = '23503';
  end if;
  if v_state not in ('draft', 'submitted') then
    raise exception 'A version in % is frozen; start a new version instead (CF13)', v_state using errcode = '23514';
  end if;

  insert into learning.lessons (module_id, ordinal, title, kind, hours, stream_id)
  values (p_module, p_ordinal, p_title, p_kind, p_hours, p_stream)
  returning id into v_id;
  return v_id;
end;
$$;

create or replace function learning.set_guide(
  p_version uuid,
  p_software_env text,
  p_hosted_alternative text,
  p_hardware_profile jsonb default '{}'::jsonb,
  p_compute_pack_ref text default null,
  p_family_specific boolean default false
)
returns void
language plpgsql
security definer
set search_path = core, learning, pg_temp
as $$
begin
  if not learning.can_author() then
    raise exception 'Only an instructor or a lead sets the guide' using errcode = '42501';
  end if;

  insert into learning.course_guides
    (version_id, software_env, hosted_alternative, hardware_profile, compute_pack_ref, family_specific)
  values (p_version, p_software_env, p_hosted_alternative,
          coalesce(p_hardware_profile, '{}'::jsonb), p_compute_pack_ref, p_family_specific)
  on conflict (version_id) do update
    set software_env = excluded.software_env,
        hosted_alternative = excluded.hosted_alternative,
        hardware_profile = excluded.hardware_profile,
        compute_pack_ref = excluded.compute_pack_ref,
        family_specific = excluded.family_specific,
        updated_at = now();
end;
$$;

create or replace function learning.record_weak_computer_test(
  p_version uuid,
  p_result learning.test_result,
  p_notes text default null
)
returns void
language plpgsql
security definer
set search_path = core, learning, audit, pg_temp
as $$
begin
  if not core.has_any_role(array['CurriculumQualityLead', 'SuperAdmin']::core.role_type[]) then
    raise exception 'Only the Curriculum and Quality Lead records the weak-computer test (D107)'
      using errcode = '42501';
  end if;

  update learning.course_guides
     set weak_computer_test = p_result, test_notes = p_notes, updated_at = now()
   where version_id = p_version;

  if not found then
    raise exception 'Version % has no guide to test', p_version using errcode = '23503';
  end if;

  perform audit.log('course.weak_computer_test', 'course_version', p_version::text, null,
    jsonb_build_object('result', p_result, 'notes', p_notes));
end;
$$;

create or replace function learning.add_licence(
  p_version uuid,
  p_item_type learning.licence_item,
  p_item_ref text,
  p_licence text,
  p_open_access boolean default false
)
returns uuid
language plpgsql
security definer
set search_path = core, learning, pg_temp
as $$
declare
  v_id uuid;
begin
  if not learning.can_author() then
    raise exception 'Only an instructor or a lead records a licence' using errcode = '42501';
  end if;

  insert into learning.licences (version_id, item_type, item_ref, licence, open_access)
  values (p_version, p_item_type, p_item_ref, p_licence, p_open_access)
  returning id into v_id;
  return v_id;
end;
$$;

create or replace function learning.add_lesson_media(
  p_lesson uuid,
  p_stream text,
  p_captions_ref text,
  p_transcript_ref text
)
returns void
language plpgsql
security definer
set search_path = core, learning, pg_temp
as $$
begin
  if not learning.can_author() then
    raise exception 'Only an instructor or a lead records lesson media' using errcode = '42501';
  end if;

  insert into learning.lesson_media
    (lesson_id, stream_id, captions_ref, transcript_ref, reviewed_by, reviewed_at)
  values (p_lesson, p_stream, p_captions_ref, p_transcript_ref, core.current_actor(), now())
  on conflict (lesson_id) do update
    set stream_id = excluded.stream_id,
        captions_ref = excluded.captions_ref,
        transcript_ref = excluded.transcript_ref,
        reviewed_by = excluded.reviewed_by,
        reviewed_at = excluded.reviewed_at;
end;
$$;

-- The rule set of §9, evaluated in one place so the submit, review and publish gates agree.
create or replace function learning.validate_version(p_version uuid, p_for_publish boolean default false)
returns jsonb
language plpgsql
stable
security definer
set search_path = core, catalogue, learning, pg_temp
as $$
declare
  v record;
  v_failures text[] := array[]::text[];
  v_lesson_hours numeric;
  v_max_hours integer := coalesce(core.get_setting_int('learning.course_max_hours'), 50);
  v_guide learning.course_guides;
  v_video_without_media integer;
  v_paywalled integer;
begin
  select cv.*, c.code as course_code from learning.course_versions cv
    join catalogue.courses c on c.id = cv.course_id
   where cv.id = p_version
   into v;

  if v.id is null then
    raise exception 'Version % does not exist', p_version using errcode = '23503';
  end if;

  if not exists (select 1 from learning.modules where course_version_id = p_version) then
    v_failures := v_failures || 'a version needs at least one module'::text;
  end if;

  if exists (
    select 1 from learning.modules m
    where m.course_version_id = p_version
      and not exists (select 1 from learning.lessons l where l.module_id = m.id)
  ) then
    v_failures := v_failures || 'every module needs at least one lesson'::text;
  end if;

  select coalesce(sum(l.hours), 0) into v_lesson_hours
  from learning.modules m join learning.lessons l on l.module_id = m.id
  where m.course_version_id = p_version;

  if v_lesson_hours = 0 then
    v_failures := v_failures || 'a version needs lessons with hours'::text;
  elsif abs(v_lesson_hours - v.course_hours) > 0.01 then
    v_failures := v_failures || format('the lessons total %s hours but the version declares %s',
                                       v_lesson_hours, v.course_hours);
  end if;

  if v.course_hours > v_max_hours then
    v_failures := v_failures || format('a course is at most %s hours (§9)', v_max_hours);
  end if;

  select * into v_guide from learning.course_guides where version_id = p_version;
  if v_guide.version_id is null then
    v_failures := v_failures || 'the guide must declare a software environment and a free hosted alternative (D14)'::text;
  else
    if coalesce(trim(v_guide.software_env), '') = '' or coalesce(trim(v_guide.hosted_alternative), '') = '' then
      v_failures := v_failures || 'the guide must declare a software environment and a free hosted alternative (D14)'::text;
    end if;
    if v_guide.family_specific and learning.family_count(v.course_id) > 1 then
      v_failures := v_failures || 'a cross-listed course may not depend on one family (D80)'::text;
    end if;
    if p_for_publish and v_guide.weak_computer_test <> 'pass' then
      v_failures := v_failures || 'the weak-computer test must pass before publication (D107)'::text;
    elsif v_guide.weak_computer_test = 'fail' then
      v_failures := v_failures || 'the weak-computer test has failed (D107)'::text;
    end if;
  end if;

  select count(*) into v_paywalled
  from learning.licences
  where version_id = p_version and item_type = 'reading' and not open_access;
  if v_paywalled > 0 then
    v_failures := v_failures || 'a required reading must be open access (D107)'::text;
  end if;

  select count(*) into v_video_without_media
  from learning.lessons l
  join learning.modules m on m.id = l.module_id
  where m.course_version_id = p_version
    and l.kind = 'video'
    and not exists (
      select 1 from learning.lesson_media lm
      where lm.lesson_id = l.id
        and coalesce(trim(lm.captions_ref), '') <> ''
        and coalesce(trim(lm.transcript_ref), '') <> ''
        and lm.reviewed_at is not null
    );
  if v_video_without_media > 0 then
    v_failures := v_failures || 'every recorded lesson needs captions and a transcript reviewed by its instructor (CF13)'::text;
  end if;

  return jsonb_build_object(
    'ok', cardinality(v_failures) = 0,
    'course', v.course_code,
    'lesson_hours', v_lesson_hours,
    'declared_hours', v.course_hours,
    'for_publish', p_for_publish,
    'failures', to_jsonb(v_failures)
  );
end;
$$;

comment on function learning.validate_version(uuid, boolean) is
  'The course rules of §9 and D107 in one place: structure, hours, guide, licences, captions, weak-computer test.';

create or replace function learning.submit_version(p_version uuid)
returns jsonb
language plpgsql
security definer
set search_path = core, learning, audit, pg_temp
as $$
declare
  v learning.course_versions;
  v_result jsonb;
begin
  select * into v from learning.course_versions where id = p_version for update;
  if v.id is null then
    raise exception 'Version % does not exist', p_version using errcode = '23503';
  end if;
  if v.state <> 'draft' then
    raise exception 'Only a draft is submitted; this version is %', v.state using errcode = '23514';
  end if;

  v_result := learning.validate_version(p_version, false);
  if not (v_result ->> 'ok')::boolean then
    raise exception 'The course does not pass the rules of §9: %', v_result -> 'failures'
      using errcode = '23514';
  end if;

  update learning.course_versions
     set state = 'submitted', submitted_at = now(), updated_at = now()
   where id = p_version;

  perform audit.log('course.submitted', 'course_version', p_version::text,
    jsonb_build_object('state', v.state), jsonb_build_object('state', 'submitted'));
  perform core.emit_event('course.submitted', 1, 'course_version', p_version, v_result);
  return v_result;
end;
$$;

create or replace function learning.record_quality_review(
  p_version uuid,
  p_checklist jsonb,
  p_outcome learning.review_outcome,
  p_note text default null
)
returns jsonb
language plpgsql
security definer
set search_path = core, learning, audit, pg_temp
as $$
declare
  v learning.course_versions;
  v_result jsonb;
begin
  if not core.has_any_role(array['CurriculumQualityLead', 'SuperAdmin']::core.role_type[]) then
    raise exception 'Only the Curriculum and Quality Lead reviews a course' using errcode = '42501';
  end if;

  select * into v from learning.course_versions where id = p_version for update;
  if v.id is null then
    raise exception 'Version % does not exist', p_version using errcode = '23503';
  end if;
  if v.state not in ('submitted', 'in_review') then
    raise exception 'A course in % is not under review', v.state using errcode = '23514';
  end if;

  v_result := learning.validate_version(p_version, false);

  insert into learning.quality_reviews (version_id, checklist, validator_result, reviewer, outcome, note)
  values (p_version, coalesce(p_checklist, '{}'::jsonb), v_result, core.current_actor(), p_outcome, p_note);

  if p_outcome = 'passed' and (v_result ->> 'ok')::boolean then
    update learning.course_versions set state = 'in_review', updated_at = now() where id = p_version;
    update learning.approvals
       set quality_lead_at = now(), quality_lead_by = core.current_actor(), updated_at = now()
     where version_id = p_version;
  else
    update learning.course_versions set state = 'draft', updated_at = now() where id = p_version;
    update learning.approvals
       set quality_lead_at = null, quality_lead_by = null, updated_at = now()
     where version_id = p_version;
  end if;

  perform audit.log('course.reviewed', 'course_version', p_version::text,
    jsonb_build_object('state', v.state),
    jsonb_build_object('outcome', p_outcome, 'validator', v_result));
  return v_result;
end;
$$;

create or replace function learning.approve_version(p_version uuid)
returns void
language plpgsql
security definer
set search_path = core, learning, audit, pg_temp
as $$
declare
  v learning.course_versions;
  v_approval learning.approvals;
begin
  if not core.has_any_role(array['ProgrammeLead', 'SuperAdmin']::core.role_type[]) then
    raise exception 'Only the Programme Lead approves a course (D88)' using errcode = '42501';
  end if;

  select * into v from learning.course_versions where id = p_version for update;
  if v.id is null then
    raise exception 'Version % does not exist', p_version using errcode = '23503';
  end if;

  select * into v_approval from learning.approvals where version_id = p_version;
  if v_approval.quality_lead_at is null then
    raise exception 'The Curriculum and Quality Lead must pass the quality review first (D88)' using errcode = '23514';
  end if;

  update learning.approvals
     set programme_lead_at = now(), programme_lead_by = core.current_actor(), updated_at = now()
   where version_id = p_version;
  update learning.course_versions set state = 'approved', updated_at = now() where id = p_version;

  perform audit.log('course.approved', 'course_version', p_version::text,
    jsonb_build_object('state', v.state), jsonb_build_object('state', 'approved'));
end;
$$;

create or replace function learning.approve_as_director(p_version uuid)
returns void
language plpgsql
security definer
set search_path = core, learning, audit, pg_temp
as $$
begin
  if not core.has_any_role(array['AcademicDirector', 'SuperAdmin']::core.role_type[]) then
    raise exception 'Only the Academic Director gives the final approval (D88)' using errcode = '42501';
  end if;

  if not exists (select 1 from learning.course_versions where id = p_version) then
    raise exception 'Version % does not exist', p_version using errcode = '23503';
  end if;

  update learning.approvals
     set academic_director_at = now(), academic_director_by = core.current_actor(), updated_at = now()
   where version_id = p_version;

  perform audit.log('course.director_approved', 'course_version', p_version::text, null,
    jsonb_build_object('approved', true));
end;
$$;

create or replace function learning.publish_version(p_version uuid)
returns void
language plpgsql
security definer
set search_path = core, catalogue, learning, audit, pg_temp
as $$
declare
  v learning.course_versions;
  v_course catalogue.courses;
  v_approval learning.approvals;
  v_result jsonb;
  v_previous uuid;
begin
  if not core.has_any_role(array['CurriculumQualityLead', 'SuperAdmin']::core.role_type[]) then
    raise exception 'Only the Curriculum and Quality Lead publishes a course' using errcode = '42501';
  end if;

  select * into v from learning.course_versions where id = p_version for update;
  if v.id is null then
    raise exception 'Version % does not exist', p_version using errcode = '23503';
  end if;
  if v.state not in ('approved', 'in_review') then
    raise exception 'A version in % cannot be published', v.state using errcode = '23514';
  end if;

  select * into v_approval from learning.approvals where version_id = p_version;
  if v_approval.programme_lead_at is null
     or v_approval.quality_lead_at is null
     or v_approval.academic_director_at is null then
    raise exception 'Publication needs the Programme Lead, the Curriculum and Quality Lead and the Academic Director (D88)'
      using errcode = '42501';
  end if;

  v_result := learning.validate_version(p_version, true);
  if not (v_result ->> 'ok')::boolean then
    raise exception 'The course does not pass the publish gate: %', v_result -> 'failures' using errcode = '23514';
  end if;

  select * into v_course from catalogue.courses where id = v.course_id;

  select id into v_previous from learning.course_versions
   where course_id = v.course_id and state = 'published' and id <> p_version;

  if v_previous is not null then
    update learning.course_versions
       set state = 'retired', archived_at = now(), updated_at = now()
     where id = v_previous;
  end if;

  update learning.course_versions
     set state = 'published', published_at = now(), updated_at = now()
   where id = p_version;

  -- B records the published facts it needs; D never writes B's table directly (Pack S2).
  perform catalogue.upsert_course(v_course.code, v_course.title, v.course_hours, 'published');

  insert into learning.link_checks (version_id, url)
  select p_version, l.item_ref
  from learning.licences l
  where l.version_id = p_version and l.item_type = 'reading'
  on conflict do nothing;

  perform audit.log('course.published', 'course_version', p_version::text,
    jsonb_build_object('state', v.state), v_result);
  perform core.emit_event('course.published', 1, 'course_version', p_version,
    jsonb_build_object('course_id', v.course_id, 'code', v_course.code, 'hours', v.course_hours));

  perform learning.refresh_content_signal_for_course(v.course_id);
end;
$$;

-- B's content readiness is computed from published courses; D tells B when it changes (D95).
create or replace function learning.refresh_content_signal(p_level uuid)
returns integer
language plpgsql
security definer
set search_path = core, catalogue, learning, pg_temp
as $$
declare
  v_ready boolean;
  r record;
  v_touched integer := 0;
begin
  v_ready := catalogue.level_content_ready(p_level);

  for r in select id from catalogue.level_runs
            where cohort_id in (select id from catalogue.cohorts where programme_id =
                                 (select programme_id from catalogue.levels where id = p_level))
              and run_status in ('counted', 'content_confirmed')
  loop
    perform catalogue.record_run_check(r.id, v_ready, null, null);
    v_touched := v_touched + 1;
  end loop;

  return v_touched;
end;
$$;

create or replace function learning.refresh_content_signal_for_course(p_course uuid)
returns integer
language plpgsql
security definer
set search_path = catalogue, learning, pg_temp
as $$
declare
  r record;
  v_touched integer := 0;
begin
  for r in select level_id from catalogue.course_levels where course_id = p_course
  loop
    v_touched := v_touched + learning.refresh_content_signal(r.level_id);
  end loop;
  return v_touched;
end;
$$;

create or replace function learning.retire_version(p_version uuid, p_reason text)
returns void
language plpgsql
security definer
set search_path = core, catalogue, learning, audit, pg_temp
as $$
declare
  v learning.course_versions;
  v_course catalogue.courses;
begin
  if not core.has_any_role(array['CurriculumQualityLead', 'ProgrammeLead', 'SuperAdmin']::core.role_type[]) then
    raise exception 'Only a lead retires a course version' using errcode = '42501';
  end if;

  select * into v from learning.course_versions where id = p_version for update;
  if v.id is null then
    raise exception 'Version % does not exist', p_version using errcode = '23503';
  end if;

  update learning.course_versions
     set state = 'retired', archived_at = now(), updated_at = now()
   where id = p_version;

  if v.state = 'published' then
    select * into v_course from catalogue.courses where id = v.course_id;
    perform catalogue.upsert_course(v_course.code, v_course.title, v.course_hours, 'retired');
    perform learning.refresh_content_signal_for_course(v.course_id);
  end if;

  perform audit.log('course.retired', 'course_version', p_version::text,
    jsonb_build_object('state', v.state), jsonb_build_object('state', 'retired', 'reason', p_reason));
end;
$$;

-- CF13: between runs a course changes through the workflow; during a run only a non-assessed erratum.
create or replace function learning.add_erratum(
  p_version uuid,
  p_description text,
  p_assessed_change boolean default false
)
returns uuid
language plpgsql
security definer
set search_path = core, catalogue, learning, audit, pg_temp
as $$
declare
  v_id uuid;
  v_course uuid;
  v_in_run boolean;
begin
  if not core.has_any_role(array['CurriculumQualityLead', 'SuperAdmin']::core.role_type[]) then
    raise exception 'Only the Curriculum and Quality Lead approves an erratum (CF13)' using errcode = '42501';
  end if;

  select course_id into v_course from learning.course_versions where id = p_version;
  if v_course is null then
    raise exception 'Version % does not exist', p_version using errcode = '23503';
  end if;

  select exists (
    select 1
    from catalogue.level_runs r
    join catalogue.cohorts co on co.id = r.cohort_id
    join catalogue.levels lv on lv.programme_id = co.programme_id
    join catalogue.course_levels cl on cl.level_id = lv.id
    where cl.course_id = v_course
      and r.run_status in ('activated', 'started')
  ) into v_in_run;

  if v_in_run and p_assessed_change then
    raise exception 'An erratum that alters assessed content may not be published during a run (CF13)'
      using errcode = '23514';
  end if;

  insert into learning.errata (version_id, description, assessed_change, approved_by, announced_at)
  values (p_version, p_description, p_assessed_change, core.current_actor(), now())
  returning id into v_id;

  perform audit.log('course.erratum', 'course_version', p_version::text, null,
    jsonb_build_object('description', p_description, 'assessed_change', p_assessed_change));
  return v_id;
end;
$$;

-- Acceptance D-AC-06: a level cannot be published unless its weak-computer test has passed (D107).
create or replace function catalogue.publish_level(p_level uuid)
returns void
language plpgsql
security definer
set search_path = core, catalogue, learning, audit, pg_temp
as $$
declare
  v_unpassed integer;
begin
  if not core.has_any_role(array['CurriculumQualityLead', 'SuperAdmin']::core.role_type[]) then
    raise exception 'Only the Curriculum and Quality Lead publishes a level' using errcode = '42501';
  end if;

  perform catalogue.assert_level_hours(p_level);

  -- A course authored through D carries a version and must have passed the test; a course
  -- recorded straight in the catalogue before D existed has no version to test.
  select count(*) into v_unpassed
  from catalogue.course_levels cl
  join catalogue.courses c on c.id = cl.course_id
  join learning.course_versions v on v.course_id = c.id and v.state = 'published'
  join learning.course_guides g on g.version_id = v.id
  where cl.level_id = p_level
    and g.weak_computer_test <> 'pass';

  if v_unpassed > 0 then
    raise exception 'A level cannot be published unless every course passes the weak-computer test (D107)'
      using errcode = '23514';
  end if;

  update catalogue.levels set published_at = now(), updated_at = now() where id = p_level;

  perform audit.log('level.published', 'level', p_level::text, null, jsonb_build_object('validated', true));
end;
$$;

comment on function catalogue.publish_level(uuid) is
  'B publishes the level; D adds the weak-computer gate of D107 (acceptance D-AC-06).';
