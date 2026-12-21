-- G4: the certificate, the transcript and the level statements (D11, D16, D30, D46).

create or replace function credentials.programme_of(p_student uuid)
returns uuid
language sql
stable
security definer
set search_path = catalogue, pg_temp
as $$
  select p.programme_id
    from catalogue.student_level_progress p
   where p.student_id = p_student
   order by p.created_at desc
   limit 1;
$$;

comment on function credentials.programme_of is
  'The programme a student is enrolled in, read from the progress record group B owns.';

create or replace function credentials.transcript_data(p_student uuid, p_programme uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = core, catalogue, assessment, admissions, credentials, pg_temp
as $$
declare
  v_programme jsonb;
  v_levels jsonb;
  v_result jsonb;
  v_notes jsonb;
begin
  select jsonb_build_object('code', f.code, 'name', p.name) into v_programme
    from catalogue.programmes p
    join catalogue.programme_families f on f.id = p.family_id
   where p.id = p_programme;

  select coalesce(jsonb_agg(jsonb_build_object(
           'level', l.level,
           'exempt', l.result = 'exempt',
           'result', l.result,
           'run', r.starts_on,
           'total', res.total,
           'band', res.band,
           'courses', coalesce((
             select jsonb_agg(jsonb_build_object(
                      'code', c.code,
                      'title', c.title,
                      'total', round(m.total, 2),
                      'grade', m.band) order by c.code)
               from (
                 select am.course_id,
                        avg(am.value) filter (where am.status = 'final') as total,
                        assessment.band_for(avg(am.value) filter (where am.status = 'final')) as band
                   from assessment.marks am
                  where am.student_id = p_student
                    and am.level_run_id = l.level_run_id
                    and am.status = 'final'
                  group by am.course_id) m
               join catalogue.courses c on c.id = m.course_id
             ), '[]'::jsonb))
         order by catalogue.level_ordinal(l.level)), '[]'::jsonb)
    into v_levels
    from credentials.levels_taken(p_student, p_programme) l
    left join catalogue.level_runs r on r.id = l.level_run_id
    left join assessment.results res
      on res.student_id = p_student and res.level_run_id = l.level_run_id;

  v_result := credentials.programme_result(p_student, p_programme);

  select coalesce(jsonb_agg(n order by n ->> 'on'), '[]'::jsonb) into v_notes
    from (
      select jsonb_build_object('kind', 'leave', 'on', l.created_at::date,
                                'note', 'Leave recorded: ' || l.reason) as n
        from admissions.leave_records l where l.student = p_student
      union all
      select jsonb_build_object('kind', 'family_change', 'on', f.created_at::date,
                                'note', 'Change of family recorded: ' || f.kind)
        from admissions.family_change_requests f where f.student = p_student
    ) x;

  return jsonb_build_object(
    'programme', v_programme,
    'levels', v_levels,
    'average', v_result -> 'average',
    'band', v_result -> 'band',
    'advanced_standing', v_result -> 'advanced_standing',
    'notes', v_notes);
end;
$$;

comment on function credentials.transcript_data is
  'D11: every level, every course with its grade, the exempt levels and the programme result; no cumulative GPA.';

create or replace function credentials.issue_certificate(p_student uuid, p_programme uuid default null)
returns uuid
language plpgsql
security definer
set search_path = core, catalogue, assessment, credentials, audit, pg_temp
as $$
declare
  v_programme uuid := coalesce(p_programme, credentials.programme_of(p_student));
  v_result jsonb;
  v_advanced catalogue.progress_result;
  v_cohort text;
  v_id uuid;
begin
  if not core.has_any_role(array['Registrar', 'SuperAdmin']::core.role_type[]) then
    raise exception 'Only the Registrar issues a certificate (D30)' using errcode = '42501';
  end if;
  if v_programme is null then
    raise exception 'A certificate needs a programme (D30)' using errcode = '23514';
  end if;

  select p.result into v_advanced
    from catalogue.student_level_progress p
   where p.student_id = p_student and p.programme_id = v_programme and p.level = 'advanced';

  if v_advanced is distinct from 'passed' then
    raise exception 'A certificate is issued on completing Advanced (D30)' using errcode = '23514';
  end if;

  if not credentials.is_cleared(p_student, v_programme) then
    raise exception 'A certificate is not issued while any clearance check fails (CF17)'
      using errcode = '23514';
  end if;

  v_result := credentials.programme_result(p_student, v_programme);

  select format('%s intake %s', f.code, ch.start_date) into v_cohort
    from catalogue.student_level_progress p
    join catalogue.level_runs r on r.id = p.level_run_id
    join catalogue.cohorts ch on ch.id = r.cohort_id
    join catalogue.programmes pr on pr.id = p.programme_id
    join catalogue.programme_families f on f.id = pr.family_id
   where p.student_id = p_student and p.programme_id = v_programme
   order by catalogue.level_ordinal(p.level) desc
   limit 1;

  v_id := credentials.record_document(
    'certificate', p_student,
    jsonb_build_object(
      'programme', (select name from catalogue.programmes where id = v_programme),
      'programme_code', (select f.code from catalogue.programmes p
                          join catalogue.programme_families f on f.id = p.family_id
                         where p.id = v_programme),
      'cohort', v_cohort,
      'overall_result', v_result -> 'average',
      'band', v_result -> 'band',
      'levels', v_result -> 'levels',
      'advanced_standing', (v_result ->> 'advanced_standing')::boolean,
      'statement', 'This is a professional-programme certificate of InnovaSci Open Academy. It is not a degree.'),
    v_programme);

  perform credentials.issue_badge(v_id);
  return v_id;
end;
$$;

comment on function credentials.issue_certificate is
  'D30, D16, D46: the certificate names the programme, cohort, result and band, states advanced standing, and never calls itself a degree.';

create or replace function credentials.issue_transcript(p_student uuid, p_programme uuid default null)
returns uuid
language plpgsql
security definer
set search_path = core, catalogue, credentials, audit, pg_temp
as $$
declare
  v_programme uuid := coalesce(p_programme, credentials.programme_of(p_student));
  v_unpaid integer;
  v_id uuid;
begin
  if not core.has_any_role(array['Registrar', 'SuperAdmin']::core.role_type[]) then
    raise exception 'Only the Registrar issues a transcript (D11)' using errcode = '42501';
  end if;
  if v_programme is null then
    raise exception 'A transcript needs a programme (D11)' using errcode = '23514';
  end if;

  select count(*) into v_unpaid from credentials.unpaid_invoices(p_student, v_programme);
  if v_unpaid > 0 then
    raise exception 'An unpaid balance blocks an official transcript (CF16)' using errcode = '23514';
  end if;

  v_id := credentials.record_document('transcript', p_student,
    credentials.transcript_data(p_student, v_programme), v_programme);

  perform audit.log('credentials.transcript_issued', 'document', v_id::text, null,
                    jsonb_build_object('student', p_student, 'programme', v_programme));
  return v_id;
end;
$$;

comment on function credentials.issue_transcript is
  'D11, CF16: all three levels with grades and exempt levels; an unpaid balance blocks it.';

create or replace function credentials.issue_level_statement(p_student uuid, p_level_run uuid)
returns uuid
language plpgsql
security definer
set search_path = core, catalogue, assessment, credentials, pg_temp
as $$
declare
  v_progress catalogue.student_level_progress;
  v_result assessment.results;
  v_id uuid;
begin
  if not core.has_any_role(array['Registrar', 'SuperAdmin']::core.role_type[]) then
    raise exception 'Only the Registrar issues a level statement (D30)' using errcode = '42501';
  end if;

  select * into v_progress from catalogue.student_level_progress
   where student_id = p_student and level_run_id = p_level_run;
  if v_progress.id is null then
    raise exception 'The student is not on that level run (D30)' using errcode = '23503';
  end if;
  if v_progress.result <> 'passed' then
    raise exception 'A level statement follows a passed level (D30)' using errcode = '23514';
  end if;

  select * into v_result from assessment.results
   where student_id = p_student and level_run_id = p_level_run;

  v_id := credentials.record_document('level_statement', p_student,
    jsonb_build_object(
      'level', v_progress.level,
      'programme', (select name from catalogue.programmes where id = v_progress.programme_id),
      'result', v_progress.result,
      'total', v_result.total,
      'band', v_result.band,
      'statement', 'This statement records the completion of one level. It is not a certificate.'),
    v_progress.programme_id, p_level_run, v_progress.level);

  perform credentials.issue_badge(v_id);
  return v_id;
end;
$$;

comment on function credentials.issue_level_statement is
  'D30: a short statement after a passed level; it may carry a level badge and is never a certificate.';

create or replace function credentials.issue_provisional_statement(p_student uuid, p_programme uuid default null)
returns uuid
language plpgsql
security definer
set search_path = core, catalogue, assessment, credentials, pg_temp
as $$
declare
  v_programme uuid := coalesce(p_programme, credentials.programme_of(p_student));
  v_open integer;
begin
  if not core.has_any_role(array['Registrar', 'SuperAdmin']::core.role_type[]) then
    raise exception 'Only the Registrar issues a provisional statement (D73)' using errcode = '42501';
  end if;

  select count(*) into v_open
    from assessment.results r
    join catalogue.student_level_progress p
      on p.student_id = r.student_id and p.level_run_id = r.level_run_id
   where r.student_id = p_student and p.programme_id = v_programme
     and r.status <> 'final';

  if v_open = 0 then
    raise exception 'A provisional statement is issued only while a result is inside its window (D73)'
      using errcode = '23514';
  end if;

  return credentials.record_document('provisional_statement', p_student,
    credentials.transcript_data(p_student, v_programme)
      || jsonb_build_object('provisional', true,
                            'statement', 'Provisional results; the 21-day result window has not closed.'),
    v_programme);
end;
$$;

comment on function credentials.issue_provisional_statement is
  'D73, CF16: the PROVISIONAL stamp during the result window; an unpaid balance never blocks it.';
