-- H7: graduate outcomes, reports and quality governance (§10A, D63, CF11, CF14).
-- KPIs are data; the risk register is reviewed each quarter; the Programme Lead writes
-- the annual review and the Academic Director signs it.

create table if not exists engage.outcomes_surveys (
  id uuid primary key default gen_random_uuid(),
  graduate uuid not null references core.profiles(user_id) on delete cascade,
  certificate_id uuid references credentials.documents(id) on delete set null,
  survey_window engage.survey_window not null,
  due_on date not null,
  status engage.survey_status not null default 'pending',
  sent_at timestamptz,
  completed_at timestamptz,
  created_at timestamptz not null default now(),
  unique (graduate, certificate_id, survey_window)
);

create table if not exists engage.outcome_responses (
  survey uuid primary key references engage.outcomes_surveys(id) on delete cascade,
  work engage.outcome_work not null,
  relevance integer not null check (relevance between 1 and 5),
  employer_feedback text,
  employer_consent boolean not null default false,
  notes text,
  submitted_at timestamptz not null default now()
);

create table if not exists engage.programme_reviews (
  id uuid primary key default gen_random_uuid(),
  family_id uuid not null references catalogue.programme_families(id) on delete cascade,
  year integer not null,
  status engage.review_status not null default 'draft',
  written_by uuid references core.profiles(user_id),
  signed_by uuid references core.profiles(user_id),
  signed_at timestamptz,
  payload jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  unique (family_id, year)
);

create table if not exists engage.review_actions (
  id uuid primary key default gen_random_uuid(),
  review uuid not null references engage.programme_reviews(id) on delete cascade,
  action text not null,
  owner_role core.role_type not null,
  due_on date,
  status core.task_status not null default 'open',
  closed_at timestamptz,
  created_at timestamptz not null default now()
);

create table if not exists engage.risks (
  id uuid primary key default gen_random_uuid(),
  title text not null,
  category text not null,
  owner_role core.role_type not null,
  rating engage.risk_rating not null default 'medium',
  mitigation text not null,
  status engage.risk_status not null default 'open',
  reviewed_at timestamptz,
  reviewed_by uuid references core.profiles(user_id),
  created_at timestamptz not null default now()
);

create table if not exists engage.management_reviews (
  id uuid primary key default gen_random_uuid(),
  quarter text not null unique,
  held_on date not null,
  attendees jsonb not null default '[]'::jsonb,
  minutes text not null,
  decisions jsonb not null default '[]'::jsonb,
  created_by uuid references core.profiles(user_id),
  signed_by uuid references core.profiles(user_id),
  signed_at timestamptz,
  created_at timestamptz not null default now()
);

-- CF11: the survey goes at 6 and 12 months, is optional and never affects a certificate.
create or replace function engage.job_outcomes_surveys()
returns integer
language plpgsql
security definer
set search_path = engage, credentials, core, audit, pg_temp
as $$
declare
  v_months integer[] := array[coalesce(core.get_setting_int('engage.outcomes_first_months'), 6),
                               coalesce(core.get_setting_int('engage.outcomes_second_months'), 12)];
  v_row record;
  v_window engage.survey_window;
  v_count integer := 0;
  v_survey uuid;
begin
  for v_row in
    select d.id as certificate_id, d.person_id, d.issued_at
      from credentials.documents d
     where d.document_type = 'certificate' and d.status = 'issued'
  loop
    foreach v_window in array array['six_months', 'twelve_months']::engage.survey_window[]
    loop
      if now() >= v_row.issued_at + make_interval(months => case v_window
                                                            when 'six_months' then v_months[1]
                                                            else v_months[2] end) then
        insert into engage.outcomes_surveys (graduate, certificate_id, survey_window, due_on)
        values (v_row.person_id, v_row.certificate_id, v_window,
                (v_row.issued_at + make_interval(months => case v_window
                                                            when 'six_months' then v_months[1]
                                                            else v_months[2] end))::date)
        on conflict (graduate, certificate_id, survey_window) do nothing;
      end if;
    end loop;
  end loop;

  for v_row in
    select * from engage.outcomes_surveys where status = 'pending' and due_on <= current_date
  loop
    perform engage.send_message('transactional', 'email', v_row.graduate, null, 'outcomes_survey',
      jsonb_build_object('window', replace(v_row.survey_window::text, '_', ' ')),
      null, null, null, 'outcomes:' || v_row.id::text,
      'outcomes:' || v_row.id::text || ':email');
    perform engage.send_message('transactional', 'in_portal', v_row.graduate, null, 'outcomes_survey',
      jsonb_build_object('window', replace(v_row.survey_window::text, '_', ' ')),
      null, null, null, 'outcomes:' || v_row.id::text,
      'outcomes:' || v_row.id::text || ':portal');
    update engage.outcomes_surveys set status = 'sent', sent_at = now() where id = v_row.id;
    v_count := v_count + 1;
  end loop;
  return v_count;
end;
$$;

create or replace function engage.submit_outcomes(
  p_survey uuid,
  p_work engage.outcome_work,
  p_relevance integer,
  p_employer_feedback text default null,
  p_employer_consent boolean default false,
  p_notes text default null
)
returns void
language plpgsql
security definer
set search_path = engage, core, audit, pg_temp
as $$
declare
  v_actor uuid := core.current_actor();
  v_row engage.outcomes_surveys;
begin
  select * into v_row from engage.outcomes_surveys where id = p_survey for update;
  if v_row.id is null then
    raise exception 'Unknown survey % (CF11)', p_survey using errcode = '23503';
  end if;
  if v_row.graduate <> v_actor then
    raise exception 'Only the graduate answers the outcomes survey (CF11)' using errcode = '42501';
  end if;

  insert into engage.outcome_responses (survey, work, relevance, employer_feedback,
                                        employer_consent, notes)
  values (p_survey, p_work, p_relevance, p_employer_feedback, p_employer_consent, p_notes)
  on conflict (survey) do update
    set work = excluded.work, relevance = excluded.relevance,
        employer_feedback = excluded.employer_feedback,
        employer_consent = excluded.employer_consent, notes = excluded.notes,
        submitted_at = now();

  update engage.outcomes_surveys set status = 'completed', completed_at = now() where id = p_survey;
  if p_employer_consent then
    perform engage.set_consent('outcomes_report', true, 'employer feedback may be reported');
  end if;
  perform audit.log('engage.outcomes_submitted', 'survey', p_survey::text, null,
                    jsonb_build_object('work', p_work, 'relevance', p_relevance));
end;
$$;

create or replace function engage.outcomes_by_family()
returns table (family text, survey_window engage.survey_window, responses integer, work_pct numeric,
               relevance_avg numeric)
language sql
stable
security definer
set search_path = engage, catalogue, credentials, core, pg_temp
as $$
  select f.code, s.survey_window,
         count(r.survey)::int,
         round(100.0 * count(*) filter (where r.work in ('work', 'both', 'further_study'))
               / greatest(count(r.survey), 1), 1),
         round(avg(r.relevance), 2)
    from engage.outcomes_surveys s
    join engage.outcome_responses r on r.survey = s.id
    join credentials.documents d on d.id = s.certificate_id
    join catalogue.level_runs lr on lr.id = d.level_run_id
    join catalogue.cohorts ch on ch.id = lr.cohort_id
    join catalogue.programmes p on p.id = ch.programme_id
    join catalogue.programme_families f on f.id = p.family_id
   group by f.code, s.survey_window
   order by f.code, s.survey_window;
$$;

-- §10A: the measures the Academic Director, a Programme Lead and the Finance Officer see.
create or replace function engage.report_completion()
returns table (family text, level catalogue.level_code, enrolled integer, passed integer,
               completion_pct numeric)
language sql
stable
security definer
set search_path = engage, catalogue, core, pg_temp
as $$
  select f.code, p.level,
         count(*)::int,
         count(*) filter (where p.result = 'passed')::int,
         round(100.0 * count(*) filter (where p.result = 'passed') / greatest(count(*), 1), 1)
    from catalogue.student_level_progress p
    join catalogue.programmes pr on pr.id = p.programme_id
    join catalogue.programme_families f on f.id = pr.family_id
   group by f.code, p.level
   order by f.code, p.level;
$$;

-- The week students drop off, from B's engagement record (§10A).
create or replace function engage.report_dropoff()
returns table (family text, week_no smallint, students integer)
language sql
stable
security definer
set search_path = engage, catalogue, core, pg_temp
as $$
  select f.code, e.week_no, count(*)::int
    from catalogue.engagement_weeks e
    join catalogue.level_runs lr on lr.id = e.level_run_id
    join catalogue.cohorts ch on ch.id = lr.cohort_id
    join catalogue.programmes pr on pr.id = ch.programme_id
    join catalogue.programme_families f on f.id = pr.family_id
   where e.engaged = false
   group by f.code, e.week_no
   order by f.code, e.week_no;
$$;

create or replace function engage.report_revenue()
returns table (intake text, currency character(3), collected numeric)
language sql
stable
security definer
set search_path = engage, finance, catalogue, core, pg_temp
as $$
  select 'Intake ' || i.year::text, pay.currency, sum(pay.amount)
    from finance.payments pay
    join finance.invoices inv on inv.id = pay.invoice_id
    join catalogue.level_runs lr on lr.id = inv.level_run_id
    join catalogue.cohorts ch on ch.id = lr.cohort_id
    join catalogue.intakes i on i.id = ch.intake_id
   where pay.status = 'confirmed'
   group by i.year, pay.currency
   order by i.year;
$$;

create or replace function engage.report_referrals()
returns table (status engage.referral_status, referrals integer)
language sql
stable
security definer
set search_path = engage, pg_temp
as $$
  select a.status, count(*)::int from engage.referral_attributions a group by a.status;
$$;

create or replace function engage.report_scholarships()
returns table (status finance.scholarship_status, awards integer, total numeric)
language sql
stable
security definer
set search_path = engage, finance, pg_temp
as $$
  select s.status, count(*)::int, coalesce(sum(s.amount), 0)
    from finance.scholarships s group by s.status;
$$;

-- CF14: the launch KPIs are settings, so the Academic Director can change them.
create or replace function engage.report_kpis()
returns table (kpi text, target numeric, actual numeric, met boolean)
language plpgsql
stable
security definer
set search_path = engage, catalogue, assessment, core, pg_temp
as $$
declare
  v_completion_target numeric := coalesce(core.get_setting_numeric('engage.kpi_completion_pct'), 70);
  v_eval_target numeric := coalesce(core.get_setting_numeric('engage.kpi_evaluation_avg'), 4.0);
  v_completion numeric;
  v_eval numeric;
begin
  select coalesce(round(100.0 * count(*) filter (where p.result = 'passed')
                        / greatest(count(*), 1), 1), 0)
    into v_completion
    from catalogue.student_level_progress p;
  select coalesce(round(avg((e.ratings ->> 'overall')::numeric), 2), 0)
    into v_eval
    from assessment.evaluations e where e.ratings ? 'overall';

  return query
    select 'completion_pct'::text, v_completion_target, v_completion, v_completion >= v_completion_target
    union all
    select 'evaluation_avg'::text, v_eval_target, v_eval, v_eval >= v_eval_target;
end;
$$;

-- CF14: the Programme Lead writes the review, the Academic Director signs it.
create or replace function engage.write_programme_review(p_family uuid, p_year integer,
                                                         p_payload jsonb)
returns uuid
language plpgsql
security definer
set search_path = engage, catalogue, core, audit, pg_temp
as $$
declare
  v_actor uuid := core.current_actor();
  v_id uuid;
begin
  if not (core.has_role('ProgrammeLead') or core.has_role('AcademicDirector')
          or core.has_role('SuperAdmin')) then
    raise exception 'Only a Programme Lead writes an annual review (CF14)' using errcode = '42501';
  end if;
  if core.has_role('ProgrammeLead')
     and not core.has_any_role(array['AcademicDirector', 'SuperAdmin']::core.role_type[])
     and not exists (select 1 from catalogue.programme_families f
                      where f.id = p_family
                        and f.org_unit_id in (select s from core.programme_lead_scope(v_actor) s)) then
    raise exception 'A Programme Lead writes the review of their own family (CF14)' using errcode = '42501';
  end if;

  insert into engage.programme_reviews (family_id, year, payload, written_by)
  values (p_family, p_year, coalesce(p_payload, '{}'::jsonb), v_actor)
  on conflict (family_id, year) do update
    set payload = excluded.payload, written_by = excluded.written_by, status = 'draft'
  returning id into v_id;

  perform audit.log('engage.review_written', 'programme_review', v_id::text, null,
                    jsonb_build_object('family', p_family, 'year', p_year));
  return v_id;
end;
$$;

create or replace function engage.sign_programme_review(p_review uuid)
returns void
language plpgsql
security definer
set search_path = engage, core, audit, pg_temp
as $$
begin
  if not core.has_any_role(array['AcademicDirector', 'SuperAdmin']::core.role_type[]) then
    raise exception 'Only the Academic Director signs an annual review (CF14)' using errcode = '42501';
  end if;
  update engage.programme_reviews
     set status = 'signed', signed_by = core.current_actor(), signed_at = now()
   where id = p_review;
  if not found then
    raise exception 'Unknown review % (CF14)', p_review using errcode = '23503';
  end if;
  perform audit.log('engage.review_signed', 'programme_review', p_review::text, null, null);
  perform core.emit_event('engage.review_signed', 1, 'programme_review', p_review, '{}'::jsonb);
end;
$$;

create or replace function engage.add_review_action(p_review uuid, p_action text,
                                                    p_owner_role core.role_type,
                                                    p_due_on date default null)
returns uuid
language plpgsql
security definer
set search_path = engage, core, audit, pg_temp
as $$
declare
  v_id uuid;
begin
  if not (core.has_any_role(array['AcademicDirector', 'ProgrammeLead', 'SuperAdmin']::core.role_type[])) then
    raise exception 'Only the review owner adds an action (CF14)' using errcode = '42501';
  end if;
  insert into engage.review_actions (review, action, owner_role, due_on)
  values (p_review, p_action, p_owner_role, p_due_on)
  returning id into v_id;
  perform audit.log('engage.review_action_added', 'review_action', v_id::text, null,
                    jsonb_build_object('owner_role', p_owner_role));
  return v_id;
end;
$$;

create or replace function engage.close_review_action(p_action uuid)
returns void
language plpgsql
security definer
set search_path = engage, core, audit, pg_temp
as $$
begin
  update engage.review_actions set status = 'done', closed_at = now() where id = p_action;
  if not found then
    raise exception 'Unknown action % (CF14)', p_action using errcode = '23503';
  end if;
  perform audit.log('engage.review_action_closed', 'review_action', p_action::text, null, null);
end;
$$;

create or replace function engage.upsert_risk(
  p_title text,
  p_category text,
  p_rating engage.risk_rating,
  p_mitigation text,
  p_owner_role core.role_type default 'AcademicDirector'
)
returns uuid
language plpgsql
security definer
set search_path = engage, core, audit, pg_temp
as $$
declare
  v_id uuid;
begin
  if not core.has_any_role(array['AcademicDirector', 'FinanceOfficer', 'SuperAdmin']::core.role_type[]) then
    raise exception 'Only the Academic Director or the Finance Officer keeps the risk register (CF14)'
      using errcode = '42501';
  end if;
  insert into engage.risks (title, category, rating, mitigation, owner_role, reviewed_at, reviewed_by)
  values (p_title, p_category, p_rating, p_mitigation, p_owner_role, now(), core.current_actor())
  returning id into v_id;
  perform audit.log('engage.risk_added', 'risk', v_id::text, null,
                    jsonb_build_object('rating', p_rating));
  return v_id;
end;
$$;

-- The register is reviewed each quarter (CF14).
create or replace function engage.job_risk_review()
returns integer
language plpgsql
security definer
set search_path = engage, core, audit, pg_temp
as $$
declare
  v_row record;
  v_count integer := 0;
begin
  for v_row in
    select * from engage.risks
     where status = 'open'
       and (reviewed_at is null or reviewed_at < now() - interval '90 days')
  loop
    perform core.create_task('Review risk: ' || v_row.title, v_row.owner_role,
      'The quarterly review of the risk register is due (CF14). Rating: ' || v_row.rating || '.',
      (current_date + 14)::timestamptz, 'engage.risk:' || v_row.id::text);
    v_count := v_count + 1;
  end loop;
  return v_count;
end;
$$;

create or replace function engage.record_management_review(
  p_quarter text,
  p_held_on date,
  p_attendees jsonb,
  p_minutes text,
  p_decisions jsonb default '[]'::jsonb
)
returns uuid
language plpgsql
security definer
set search_path = engage, core, audit, pg_temp
as $$
declare
  v_id uuid;
begin
  if not core.has_any_role(array['AcademicDirector', 'SuperAdmin']::core.role_type[]) then
    raise exception 'Only the Academic Director records the management review (CF14)'
      using errcode = '42501';
  end if;
  insert into engage.management_reviews (quarter, held_on, attendees, minutes, decisions, created_by)
  values (p_quarter, p_held_on, coalesce(p_attendees, '[]'::jsonb), p_minutes,
          coalesce(p_decisions, '[]'::jsonb), core.current_actor())
  on conflict (quarter) do update
    set held_on = excluded.held_on, attendees = excluded.attendees,
        minutes = excluded.minutes, decisions = excluded.decisions
  returning id into v_id;
  perform audit.log('engage.management_review_recorded', 'management_review', v_id::text, null,
                    jsonb_build_object('quarter', p_quarter));
  return v_id;
end;
$$;

create or replace function engage.sign_management_review(p_review uuid)
returns void
language plpgsql
security definer
set search_path = engage, core, audit, pg_temp
as $$
begin
  if not core.has_any_role(array['AcademicDirector', 'SuperAdmin']::core.role_type[]) then
    raise exception 'Only the Academic Director signs the minutes (CF14)' using errcode = '42501';
  end if;
  update engage.management_reviews
     set signed_by = core.current_actor(), signed_at = now()
   where id = p_review;
  if not found then
    raise exception 'Unknown management review % (CF14)', p_review using errcode = '23503';
  end if;
  perform audit.log('engage.management_review_signed', 'management_review', p_review::text, null, null);
end;
$$;
