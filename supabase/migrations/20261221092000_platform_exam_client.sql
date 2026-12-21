-- Group J: the student side of the exam client (J §7). The client never receives an answer key,
-- another student's data or the whole paper before the sitting starts. These three functions are
-- the only door the client uses; E keeps ownership of the exam records themselves.
create or replace function assessment.instance_paper(p_instance uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = assessment, core, audit, pg_temp
as $$
declare
  v assessment.exam_instances;
  v_exam assessment.assessments;
  v_questions jsonb;
begin
  select * into v from assessment.exam_instances where id = p_instance;
  if v.id is null then
    raise exception 'Unknown instance' using errcode = '23503';
  end if;
  if v.student_id is distinct from core.current_actor() then
    raise exception 'This instance belongs to another student (J §7)' using errcode = '42501';
  end if;

  select * into v_exam from assessment.assessments where id = v.assessment_id;

  -- question_order holds the draw position of each item in question_ids, so the paper is the
  -- items in that order and never the bank order.
  select coalesce(jsonb_agg(jsonb_build_object('id', q.id, 'stem', q.stem, 'options', q.options)
                            order by ord.position), '[]'::jsonb)
    into v_questions
    from unnest(v.question_ids, v.question_order) as pair (item_id, position)
    join assessment.question_items q on q.id = pair.item_id
    cross join lateral (select pair.position) as ord (position);

  return jsonb_build_object(
    'instance_id', v.id,
    'assessment_id', v.assessment_id,
    'status', v.status,
    'started_at', v.started_at,
    'window_end', v_exam.window_end,
    'duration_min', v_exam.duration_min,
    'sitting_type', v.sitting_type,
    'answers', coalesce(v.answers, '{}'::jsonb),
    'questions', v_questions);
end;
$$;

create or replace function assessment.save_my_answers(p_instance uuid, p_answers jsonb)
returns void
language plpgsql
security definer
set search_path = assessment, core, audit, pg_temp
as $$
declare
  v assessment.exam_instances;
begin
  select * into v from assessment.exam_instances where id = p_instance;
  if v.id is null then
    raise exception 'Unknown instance' using errcode = '23503';
  end if;
  if v.student_id is distinct from core.current_actor() then
    raise exception 'This instance belongs to another student (J §7)' using errcode = '42501';
  end if;
  if v.submitted_at is not null then
    raise exception 'The instance is already submitted (J §7)' using errcode = '23514';
  end if;

  update assessment.exam_instances
     set answers = coalesce(p_answers, '{}'::jsonb)
   where id = p_instance;

  perform audit.log('instance.answer_saved', 'exam_instance', p_instance::text, null, '{}'::jsonb);
end;
$$;

create or replace function assessment.submit_my_instance(p_instance uuid)
returns void
language plpgsql
security definer
set search_path = assessment, core, audit, pg_temp
as $$
declare
  v assessment.exam_instances;
begin
  select * into v from assessment.exam_instances where id = p_instance;
  if v.id is null then
    raise exception 'Unknown instance' using errcode = '23503';
  end if;
  if v.student_id is distinct from core.current_actor() then
    raise exception 'This instance belongs to another student (J §7)' using errcode = '42501';
  end if;

  update assessment.exam_instances
     set submitted_at = coalesce(submitted_at, now()), status = 'submitted'
   where id = p_instance;

  perform audit.log('instance.submitted', 'exam_instance', p_instance::text, null, '{}'::jsonb);
end;
$$;

revoke all on function assessment.instance_paper(uuid) from public;
revoke all on function assessment.save_my_answers(uuid, jsonb) from public;
revoke all on function assessment.submit_my_instance(uuid) from public;
grant execute on function assessment.instance_paper(uuid) to authenticated;
grant execute on function assessment.save_my_answers(uuid, jsonb) to authenticated;
grant execute on function assessment.submit_my_instance(uuid) to authenticated;
