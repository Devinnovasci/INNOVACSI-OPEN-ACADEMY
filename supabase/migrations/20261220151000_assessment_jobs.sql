-- E jobs (Pack S7). Group K owns the runner and the schedule; every job here is idempotent.

create or replace function assessment.raise_once(
  p_title text,
  p_role core.role_type,
  p_detail text,
  p_source text,
  p_due timestamptz default null
)
returns uuid
language plpgsql
security definer
set search_path = core, ops, pg_temp
as $$
declare
  v_id uuid;
begin
  select id into v_id from ops.tasks
   where source = p_source and status = 'open' and detail = p_detail
   limit 1;

  if v_id is not null then
    return v_id;
  end if;

  return core.create_task(p_title, p_role, p_detail, p_due, p_source);
end;
$$;

comment on function assessment.raise_once(text, core.role_type, text, text, timestamptz) is
  'Idempotent task raising: a job that runs twice raises one task, not two (S7).';

-- D105: the Curriculum and Quality Lead's queue shows the depth of every course's bank.
create or replace function assessment.job_bank_depth()
returns integer
language plpgsql
security definer
set search_path = core, assessment, pg_temp
as $$
declare
  v_row record;
  v_count integer := 0;
begin
  for v_row in
    select b.course_id, b.draw_count, assessment.bank_size(b.course_id) as size,
           assessment.bank_depth(b.course_id, b.draw_count) as depth
      from assessment.blueprints b
  loop
    if v_row.depth < core.get_setting_numeric('assessment.bank_depth_multiple') then
      perform assessment.raise_once(
        'Item bank below the required depth', 'CurriculumQualityLead',
        'Course ' || v_row.course_id || ' draws ' || v_row.draw_count || ' items and holds ' || v_row.size
        || ' (' || v_row.depth || ' times the draw; D105 requires '
        || core.get_setting_numeric('assessment.bank_depth_multiple') || ')',
        'assessment_bank');
      v_count := v_count + 1;
    end if;
  end loop;
  return v_count;
end;
$$;

-- D106: the moderator demand sheet exists 7 days before week 12 starts.
create or replace function assessment.job_moderation_demand()
returns integer
language plpgsql
security definer
set search_path = core, assessment, catalogue, pg_temp
as $$
declare
  v_run record;
  v_count integer := 0;
begin
  for v_run in
    select id from catalogue.level_runs
     where run_status not in ('postponed', 'completed')
       and current_date between starts_on + 63 and starts_on + 84
  loop
    perform assessment.demand_sheet(v_run.id);
    v_count := v_count + 1;
  end loop;
  return v_count;
end;
$$;

-- D106: the first sampled re-marks of each section are compared as soon as they exist.
create or replace function assessment.job_moderation_tolerance()
returns integer
language plpgsql
security definer
set search_path = core, assessment, catalogue, pg_temp
as $$
declare
  v_run record;
  v_total integer := 0;
begin
  for v_run in
    select distinct q.level_run_id
      from assessment.moderation_queue q
     where q.status = 'remarked'
  loop
    v_total := v_total + assessment.check_tolerance(v_run.level_run_id);
  end loop;
  return v_total;
end;
$$;

-- D73: the final result date is 21 days after publication.
create or replace function assessment.job_result_window()
returns integer
language plpgsql
security definer
set search_path = core, assessment, pg_temp
as $$
declare
  v_row record;
  v_count integer := 0;
begin
  for v_row in
    select id, student_id, final_on
      from assessment.results
     where status = 'published' and final_on <= current_date
  loop
    perform assessment.raise_once(
      'Finalise a result whose window has closed', 'Registrar',
      'Result ' || v_row.id || ' for student ' || v_row.student_id
      || ' was due final on ' || v_row.final_on || ' (D73)',
      'assessment_result_window', v_row.final_on::timestamptz);
    v_count := v_count + 1;
  end loop;
  return v_count;
end;
$$;

-- CF1: the Examination Officer decides a claim within 3 working days.
create or replace function assessment.job_claim_deadlines()
returns integer
language plpgsql
security definer
set search_path = core, assessment, pg_temp
as $$
declare
  v_row record;
  v_count integer := 0;
begin
  for v_row in
    select id, student_id, filed_at
      from assessment.extenuating_claims
     where status = 'filed'
       and filed_at < now() - make_interval(days => core.get_setting_int('assessment.claim_decide_days'))
  loop
    perform assessment.raise_once(
      'Extenuating claim awaiting a decision', 'ExaminationOfficer',
      'Claim ' || v_row.id || ' for student ' || v_row.student_id || ' has waited more than '
      || core.get_setting_int('assessment.claim_decide_days') || ' days (CF1)',
      'assessment_claim');
    v_count := v_count + 1;
  end loop;
  return v_count;
end;
$$;

-- CF24: the Examination Officer decides an accommodation within 3 working days.
create or replace function assessment.job_accommodation_deadlines()
returns integer
language plpgsql
security definer
set search_path = core, assessment, pg_temp
as $$
declare
  v_row record;
  v_count integer := 0;
begin
  for v_row in
    select id, student_id, requested_at
      from assessment.accommodations
     where status = 'requested'
       and requested_at < now() - make_interval(days => core.get_setting_int('assessment.accommodation_decide_days'))
  loop
    perform assessment.raise_once(
      'Accommodation request awaiting a decision', 'ExaminationOfficer',
      'Request ' || v_row.id || ' for student ' || v_row.student_id || ' has waited more than '
      || core.get_setting_int('assessment.accommodation_decide_days') || ' days (CF24)',
      'assessment_accommodation');
    v_count := v_count + 1;
  end loop;
  return v_count;
end;
$$;

-- CF24: a human-proctored sitting cannot start without an Invigilator.
create or replace function assessment.job_sitting_coverage()
returns integer
language plpgsql
security definer
set search_path = core, assessment, pg_temp
as $$
declare
  v_row record;
  v_count integer := 0;
begin
  for v_row in
    select id, slot_start, room_ref
      from assessment.sittings
     where invigilator_id is null
       and slot_start between now() and now() + interval '48 hours'
  loop
    perform assessment.raise_once(
      'A human-proctored sitting has no Invigilator', 'ExaminationOfficer',
      'Sitting ' || v_row.id || ' in room ' || v_row.room_ref || ' starts at ' || v_row.slot_start
      || ' and no Invigilator is rostered (CF24)',
      'assessment_sitting', v_row.slot_start);
    v_count := v_count + 1;
  end loop;
  return v_count;
end;
$$;

-- D105: an item drawn in more than 40% of the sittings in the window is rested.
create or replace function assessment.job_item_rest()
returns integer
language plpgsql
security definer
set search_path = core, assessment, pg_temp
as $$
declare
  v_course record;
  v_total integer := 0;
begin
  for v_course in select distinct course_id from assessment.assessments loop
    v_total := v_total + assessment.rest_overused(
      v_course.course_id, now() - interval '90 days', now());
  end loop;
  return v_total;
end;
$$;

-- The retention period is 24 months for instances and 6 for recordings; K owns the erasure (D60, K).
create or replace function assessment.job_retention_report()
returns integer
language plpgsql
security definer
set search_path = core, assessment, pg_temp
as $$
declare
  v_months integer := core.get_setting_int('assessment.retention_months');
  v_count integer;
begin
  select count(*) into v_count from assessment.exam_instances
   where started_at < now() - make_interval(months => v_months);

  if v_count > 0 then
    perform assessment.raise_once(
      'Exam instances past the retention period', 'SystemAdmin',
      v_count || ' exam instances are older than ' || v_months
      || ' months and are ready for the two-person erasure step (D60, K)',
      'assessment_retention');
  end if;
  return v_count;
end;
$$;
