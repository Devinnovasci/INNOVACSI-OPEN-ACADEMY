-- D3: build commissioning (D104), qualifications and the instructor and mentor pool (CF8, D89).

create table if not exists learning.qualifications (
  id uuid primary key default gen_random_uuid(),
  instructor_id uuid not null references core.profiles(user_id) on delete cascade,
  course_id uuid not null references catalogue.courses(id) on delete cascade,
  approved_by_pl uuid references core.profiles(user_id),
  approved_by_quality uuid references core.profiles(user_id),
  at timestamptz not null default now(),
  unique (instructor_id, course_id)
);

comment on table learning.qualifications is
  'D89: the courses a person may teach, approved by the Programme Lead and the Curriculum and Quality Lead. An assignment off this list is refused.';

create table if not exists learning.commissions (
  id uuid primary key default gen_random_uuid(),
  course_id uuid not null unique references catalogue.courses(id) on delete cascade,
  instructor_id uuid not null references core.profiles(user_id),
  budget_approved_by uuid references core.profiles(user_id),
  budget_amount numeric(12, 2),
  contract_ref text,
  status learning.commission_status not null default 'commissioned',
  due_publish_by date not null,
  scarcity_pct numeric(5, 2) not null default 0 check (scarcity_pct between 0 and 50),
  scarcity_approved_by uuid references core.profiles(user_id),
  fee_event_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

comment on table learning.commissions is
  'D104: a build is commissioned from the pool, needs the Finance Officer''s budget and a signed contract, and needs no run approval. The fee stands if the first run is postponed.';

create table if not exists learning.pool_members (
  id uuid primary key default gen_random_uuid(),
  person_id uuid not null references core.profiles(user_id) on delete cascade,
  domain_id uuid not null references core.org_units(id),
  role learning.pool_role not null,
  status learning.pool_status not null default 'applied',
  eval_avg numeric(3, 2) check (eval_avg between 0 and 5),
  notes text,
  onboarding_hours numeric(4, 1),
  contract_ref text,
  onboarded_at timestamptz,
  approved_until date,
  left_reason text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (person_id, role)
);

comment on table learning.pool_members is
  'CF8: applied, vetted, onboarded, listed, probation, left. A member is unpaid until assigned (D96).';

create table if not exists learning.pool_applications (
  id uuid primary key default gen_random_uuid(),
  pool_member_id uuid not null references learning.pool_members(id) on delete cascade,
  cv_ref text not null,
  certificates_ref text,
  references_ref text,
  teaching_sample_ref text,
  conflict_declaration boolean not null default false,
  highest_degree text,
  years_practice numeric(4, 1) not null default 0,
  teaching_experience boolean not null default false,
  identity_checked_by uuid references core.profiles(user_id),
  identity_checked_at timestamptz,
  panel_outcome learning.pool_outcome,
  panel_at timestamptz,
  panel_by uuid references core.profiles(user_id),
  note text,
  created_at timestamptz not null default now()
);

create table if not exists learning.demand_sheets (
  id uuid primary key default gen_random_uuid(),
  intake_id uuid not null unique references catalogue.intakes(id) on delete cascade,
  rows jsonb not null default '[]'::jsonb,
  approved_cost_by uuid references core.profiles(user_id),
  approved_cost numeric(12, 2),
  status learning.demand_status not null default 'draft',
  generated_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

comment on table learning.demand_sheets is
  'D96: per intake, the sections, course deliveries, mentors, projects, moderation sample and moderators the approved runs need. Nobody is assigned beyond it.';

-- Qualification ---------------------------------------------------------------------

create or replace function learning.is_qualified(p_instructor uuid, p_course uuid)
returns boolean
language sql
stable
security definer
set search_path = learning, pg_temp
as $$
  select exists (
    select 1 from learning.qualifications q
    where q.instructor_id = p_instructor
      and q.course_id = p_course
      and q.approved_by_pl is not null
      and q.approved_by_quality is not null
  );
$$;

comment on function learning.is_qualified(uuid, uuid) is
  'D89: both the Programme Lead and the Curriculum and Quality Lead approve a course on a person''s list.';

create or replace function learning.approve_qualification(p_instructor uuid, p_course uuid)
returns void
language plpgsql
security definer
set search_path = core, learning, audit, pg_temp
as $$
declare
  v_is_pl boolean := core.has_role('ProgrammeLead');
  v_is_quality boolean := core.has_role('CurriculumQualityLead');
begin
  if not (v_is_pl or v_is_quality or core.has_role('SuperAdmin')) then
    raise exception 'Only the Programme Lead and the Curriculum and Quality Lead approve a qualification (D89)'
      using errcode = '42501';
  end if;

  insert into learning.qualifications (instructor_id, course_id)
  values (p_instructor, p_course)
  on conflict (instructor_id, course_id) do nothing;

  if v_is_pl then
    update learning.qualifications set approved_by_pl = core.current_actor(), at = now()
     where instructor_id = p_instructor and course_id = p_course;
  end if;
  if v_is_quality then
    update learning.qualifications set approved_by_quality = core.current_actor(), at = now()
     where instructor_id = p_instructor and course_id = p_course;
  end if;
  if core.has_role('SuperAdmin') then
    update learning.qualifications
       set approved_by_pl = coalesce(approved_by_pl, core.current_actor()),
           approved_by_quality = coalesce(approved_by_quality, core.current_actor()),
           at = now()
     where instructor_id = p_instructor and course_id = p_course;
  end if;

  perform audit.log('qualification.approved', 'course', p_course::text, null,
    jsonb_build_object('instructor_id', p_instructor));
end;
$$;

create or replace function learning.revoke_qualification(p_instructor uuid, p_course uuid, p_reason text)
returns void
language plpgsql
security definer
set search_path = core, learning, audit, pg_temp
as $$
begin
  if not core.has_any_role(array['ProgrammeLead', 'CurriculumQualityLead', 'SuperAdmin']::core.role_type[]) then
    raise exception 'Only a lead revokes a qualification' using errcode = '42501';
  end if;

  delete from learning.qualifications
   where instructor_id = p_instructor and course_id = p_course;

  perform audit.log('qualification.revoked', 'course', p_course::text,
    jsonb_build_object('instructor_id', p_instructor), jsonb_build_object('reason', p_reason));
end;
$$;

-- Commissions (D104) ----------------------------------------------------------------

-- The first run of a course decides the order in which builds are commissioned.
create or replace function learning.first_run_of_course(p_course uuid)
returns date
language sql
stable
security definer
set search_path = catalogue, pg_temp
as $$
  select min(r.starts_on)
  from catalogue.course_levels cl
  join catalogue.levels l on l.id = cl.level_id
  join catalogue.cohorts co on co.programme_id = l.programme_id
  join catalogue.level_runs r on r.cohort_id = co.id
  where cl.course_id = p_course
    and r.run_status not in ('postponed', 'consolidated');
$$;

comment on function learning.first_run_of_course(uuid) is
  'D104: the order of commissions follows the order of first runs, so the April Intermediate build comes before Beginner.';

create or replace function learning.assert_commission_order(p_course uuid)
returns void
language plpgsql
stable
security definer
set search_path = catalogue, learning, pg_temp
as $$
declare
  v_first date := learning.first_run_of_course(p_course);
  v_earlier text;
begin
  if v_first is null then
    return;
  end if;

  select c.code into v_earlier
  from catalogue.courses c
  join catalogue.course_levels cl on cl.course_id = c.id
  where c.id <> p_course
    and c.status <> 'published'
    and learning.first_run_of_course(c.id) is not null
    and learning.first_run_of_course(c.id) < v_first
    and not exists (select 1 from learning.commissions cm where cm.course_id = c.id)
  order by learning.first_run_of_course(c.id)
  limit 1;

  if v_earlier is not null then
    raise exception 'Commission % first: its first run starts before this course''s (D104)', v_earlier
      using errcode = '23514';
  end if;
end;
$$;

create or replace function learning.commission_build(
  p_course uuid,
  p_instructor uuid,
  p_due_publish_by date
)
returns uuid
language plpgsql
security definer
set search_path = core, catalogue, learning, audit, pg_temp
as $$
declare
  v_id uuid;
begin
  if not core.has_any_role(array['ProgrammeLead', 'SuperAdmin']::core.role_type[]) then
    raise exception 'Only the Programme Lead commissions a build (D104)' using errcode = '42501';
  end if;

  if not learning.is_qualified(p_instructor, p_course) then
    raise exception 'The instructor is not qualified for this course (D89)' using errcode = '42501';
  end if;

  if exists (select 1 from learning.commissions where course_id = p_course) then
    raise exception 'This course is already commissioned' using errcode = '23505';
  end if;

  perform learning.assert_commission_order(p_course);

  insert into learning.commissions (course_id, instructor_id, due_publish_by)
  values (p_course, p_instructor, p_due_publish_by)
  returning id into v_id;

  perform audit.log('commission.created', 'commission', v_id::text, null,
    jsonb_build_object('course_id', p_course, 'instructor_id', p_instructor, 'due', p_due_publish_by));
  return v_id;
end;
$$;

create or replace function learning.approve_build_budget(p_commission uuid, p_amount numeric default null)
returns void
language plpgsql
security definer
set search_path = core, learning, audit, pg_temp
as $$
declare
  v_amount numeric := coalesce(p_amount, core.get_setting_numeric('learning.build_fee'), 50000);
begin
  if not core.has_any_role(array['FinanceOfficer', 'SuperAdmin']::core.role_type[]) then
    raise exception 'Only the Finance Officer approves a build budget (D104)' using errcode = '42501';
  end if;

  update learning.commissions
     set budget_approved_by = core.current_actor(), budget_amount = v_amount, updated_at = now()
   where id = p_commission;

  if not found then
    raise exception 'Commission % does not exist', p_commission using errcode = '23503';
  end if;

  perform audit.log('commission.budget_approved', 'commission', p_commission::text, null,
    jsonb_build_object('amount', v_amount));
end;
$$;

create or replace function learning.start_build(p_commission uuid, p_contract_ref text)
returns void
language plpgsql
security definer
set search_path = core, learning, audit, pg_temp
as $$
declare
  v learning.commissions;
begin
  select * into v from learning.commissions where id = p_commission for update;
  if v.id is null then
    raise exception 'Commission % does not exist', p_commission using errcode = '23503';
  end if;
  if v.budget_approved_by is null then
    raise exception 'The Finance Officer approves the build budget before work starts (D104)' using errcode = '23514';
  end if;
  if coalesce(trim(p_contract_ref), '') = '' then
    raise exception 'The build contract is signed before work starts (§19A)' using errcode = '23514';
  end if;

  update learning.commissions
     set status = 'building', contract_ref = p_contract_ref, updated_at = now()
   where id = p_commission;

  perform audit.log('commission.building', 'commission', p_commission::text,
    jsonb_build_object('status', v.status), jsonb_build_object('status', 'building', 'contract', p_contract_ref));
end;
$$;

create or replace function learning.mark_build_submitted(p_commission uuid)
returns void
language plpgsql
security definer
set search_path = core, learning, pg_temp
as $$
declare
  v learning.commissions;
begin
  select * into v from learning.commissions where id = p_commission for update;
  if v.id is null then
    raise exception 'Commission % does not exist', p_commission using errcode = '23503';
  end if;
  if v.status <> 'building' then
    raise exception 'Only a build in progress is submitted (this one is %)', v.status using errcode = '23514';
  end if;

  update learning.commissions set status = 'submitted', updated_at = now() where id = p_commission;
end;
$$;

create or replace function learning.mark_build_approved(p_commission uuid)
returns void
language plpgsql
security definer
set search_path = core, learning, pg_temp
as $$
declare
  v learning.commissions;
begin
  if not core.has_any_role(array['ProgrammeLead', 'CurriculumQualityLead', 'SuperAdmin']::core.role_type[]) then
    raise exception 'Only a lead approves a submitted build' using errcode = '42501';
  end if;

  select * into v from learning.commissions where id = p_commission for update;
  if v.id is null then
    raise exception 'Commission % does not exist', p_commission using errcode = '23503';
  end if;
  if v.status <> 'submitted' then
    raise exception 'Only a submitted build is approved (this one is %)', v.status using errcode = '23514';
  end if;

  update learning.commissions set status = 'approved', updated_at = now() where id = p_commission;
end;
$$;

-- The fee is due after the course's first successful run, and in any case within 12 months.
create or replace function learning.commission_fee_due(p_commission uuid)
returns boolean
language plpgsql
stable
security definer
set search_path = core, catalogue, learning, pg_temp
as $$
declare
  v learning.commissions;
  v_months integer := coalesce(core.get_setting_int('learning.build_fee_max_months'), 12);
begin
  select * into v from learning.commissions where id = p_commission;
  if v.id is null then
    return false;
  end if;

  if v.status = 'paid' then
    return false;
  end if;

  if now() > v.created_at + make_interval(months => v_months) then
    return true;
  end if;

  return exists (
    select 1
    from catalogue.course_levels cl
    join catalogue.levels l on l.id = cl.level_id
    join catalogue.cohorts co on co.programme_id = l.programme_id
    join catalogue.level_runs r on r.cohort_id = co.id
    where cl.course_id = v.course_id and r.run_status = 'completed'
  );
end;
$$;

create or replace function learning.job_build_fees()
returns integer
language plpgsql
security definer
set search_path = core, learning, ops, pg_temp
as $$
declare
  r record;
  v_count integer := 0;
begin
  for r in select id, course_id, instructor_id, scarcity_pct from learning.commissions
            where fee_event_at is null and status <> 'paid'
  loop
    if learning.commission_fee_due(r.id) then
      update learning.commissions set fee_event_at = now(), updated_at = now() where id = r.id;
      perform core.emit_event('commission.payable', 1, 'commission', r.id,
        jsonb_build_object('course_id', r.course_id, 'instructor_id', r.instructor_id,
                           'scarcity_pct', r.scarcity_pct));
      v_count := v_count + 1;
    end if;
  end loop;
  return v_count;
end;
$$;

comment on function learning.job_build_fees() is
  'D104: emits commission.payable once, after the first successful run or within 12 months. F pays.';

-- Scarcity premium: up to 50% on one course's fee, logged and approved by Finance.
create or replace function learning.request_scarcity_premium(p_course uuid, p_pct numeric)
returns void
language plpgsql
security definer
set search_path = core, learning, audit, pg_temp
as $$
declare
  v_cap numeric := coalesce(core.get_setting_numeric('learning.scarcity_premium_max_pct'), 50);
begin
  if not core.has_any_role(array['ProgrammeLead', 'SuperAdmin']::core.role_type[]) then
    raise exception 'Only the Programme Lead asks for a scarcity premium (§9)' using errcode = '42501';
  end if;
  if p_pct < 0 or p_pct > v_cap then
    raise exception 'The scarcity premium may add at most % percent', v_cap using errcode = '23514';
  end if;

  update learning.commissions set scarcity_pct = p_pct, updated_at = now() where course_id = p_course;
  if not found then
    raise exception 'Course % has no commission to lift', p_course using errcode = '23503';
  end if;

  perform audit.log('commission.scarcity_requested', 'course', p_course::text, null,
    jsonb_build_object('pct', p_pct));
end;
$$;

create or replace function learning.approve_scarcity_premium(p_course uuid)
returns void
language plpgsql
security definer
set search_path = core, learning, audit, pg_temp
as $$
begin
  if not core.has_any_role(array['FinanceOfficer', 'SuperAdmin']::core.role_type[]) then
    raise exception 'Only the Finance Officer approves the scarcity premium (§9)' using errcode = '42501';
  end if;

  update learning.commissions
     set scarcity_approved_by = core.current_actor(), updated_at = now()
   where course_id = p_course;

  if not found then
    raise exception 'Course % has no commission to lift', p_course using errcode = '23503';
  end if;

  perform audit.log('commission.scarcity_approved', 'course', p_course::text, null,
    jsonb_build_object('approved', true));
end;
$$;

-- The pool (CF8) ---------------------------------------------------------------------

create or replace function learning.apply_to_pool(
  p_domain uuid,
  p_role learning.pool_role,
  p_cv_ref text,
  p_certificates_ref text default null,
  p_references_ref text default null,
  p_teaching_sample_ref text default null,
  p_conflict_declaration boolean default false,
  p_highest_degree text default null,
  p_years_practice numeric default 0,
  p_teaching_experience boolean default false
)
returns uuid
language plpgsql
security definer
set search_path = core, learning, audit, pg_temp
as $$
declare
  v_member uuid;
  v_id uuid;
begin
  if core.current_actor() is null then
    raise exception 'A pool application needs a signed-in person' using errcode = '42501';
  end if;

  insert into learning.pool_members (person_id, domain_id, role, status)
  values (core.current_actor(), p_domain, p_role, 'applied')
  on conflict (person_id, role) do update set domain_id = excluded.domain_id, updated_at = now()
  returning id into v_member;

  insert into learning.pool_applications
    (pool_member_id, cv_ref, certificates_ref, references_ref, teaching_sample_ref,
     conflict_declaration, highest_degree, years_practice, teaching_experience)
  values (v_member, p_cv_ref, p_certificates_ref, p_references_ref, p_teaching_sample_ref,
          p_conflict_declaration, p_highest_degree, coalesce(p_years_practice, 0), p_teaching_experience)
  returning id into v_id;

  perform audit.log('pool.applied', 'pool_application', v_id::text, null,
    jsonb_build_object('role', p_role, 'domain_id', p_domain));
  return v_id;
end;
$$;

create or replace function learning.check_pool_identity(p_application uuid)
returns void
language plpgsql
security definer
set search_path = core, learning, audit, pg_temp
as $$
begin
  if not core.has_any_role(array['AdmissionOfficer', 'SuperAdmin']::core.role_type[]) then
    raise exception 'The Admission Officer checks identity and qualifications (CF8)' using errcode = '42501';
  end if;

  update learning.pool_applications
     set identity_checked_by = core.current_actor(), identity_checked_at = now()
   where id = p_application;

  if not found then
    raise exception 'Pool application % does not exist', p_application using errcode = '23503';
  end if;
end;
$$;

-- The minimum standard is data (CF8): an instructor holds an MSc or a PhD, or a first degree with 5 years.
create or replace function learning.meets_minimum_standard(p_application uuid)
returns boolean
language plpgsql
stable
security definer
set search_path = core, learning, pg_temp
as $$
declare
  v learning.pool_applications;
  v_member learning.pool_members;
  v_years numeric := coalesce(core.get_setting_numeric('learning.instructor_practice_years'), 5);
begin
  select * into v from learning.pool_applications where id = p_application;
  if v.id is null then
    return false;
  end if;
  select * into v_member from learning.pool_members where id = v.pool_member_id;

  if v_member.role = 'instructor' then
    return (lower(coalesce(v.highest_degree, '')) in ('msc', 'm.sc', 'phd', 'doctorate')
            or (v.highest_degree is not null and v.years_practice >= v_years))
       and v.teaching_experience;
  elsif v_member.role = 'mentor' then
    return v.highest_degree is not null;
  end if;
  return true;
end;
$$;

create or replace function learning.decide_pool_application(
  p_application uuid,
  p_outcome learning.pool_outcome,
  p_courses uuid[] default array[]::uuid[],
  p_note text default null
)
returns void
language plpgsql
security definer
set search_path = core, learning, audit, pg_temp
as $$
declare
  v learning.pool_applications;
  v_member learning.pool_members;
  c uuid;
begin
  if not core.has_any_role(array['ProgrammeLead', 'CurriculumQualityLead', 'SuperAdmin']::core.role_type[]) then
    raise exception 'A panel of the Programme Lead and the Curriculum and Quality Lead decides (CF8)'
      using errcode = '42501';
  end if;

  select * into v from learning.pool_applications where id = p_application for update;
  if v.id is null then
    raise exception 'Pool application % does not exist', p_application using errcode = '23503';
  end if;
  if v.identity_checked_at is null then
    raise exception 'The Admission Officer checks identity before the panel decides (CF8)' using errcode = '23514';
  end if;
  if p_outcome = 'approved' and not learning.meets_minimum_standard(p_application) then
    raise exception 'The applicant does not meet the minimum standard for this role (CF8)' using errcode = '23514';
  end if;

  select * into v_member from learning.pool_members where id = v.pool_member_id;

  update learning.pool_applications
     set panel_outcome = p_outcome, panel_at = now(), panel_by = core.current_actor(), note = p_note
   where id = p_application;

  update learning.pool_members
     set status = case when p_outcome = 'approved' then 'vetted' else status end, updated_at = now()
   where id = v.pool_member_id;

  if p_outcome = 'approved' then
    foreach c in array p_courses loop
      perform learning.approve_qualification(v_member.person_id, c);
    end loop;
  end if;

  perform audit.log('pool.decided', 'pool_application', p_application::text, null,
    jsonb_build_object('outcome', p_outcome, 'courses', p_courses));
end;
$$;

create or replace function learning.onboard_pool_member(p_pool uuid, p_contract_ref text, p_hours numeric)
returns void
language plpgsql
security definer
set search_path = core, learning, audit, pg_temp
as $$
declare
  v learning.pool_members;
  v_required numeric := coalesce(core.get_setting_numeric('learning.onboarding_hours'), 4);
begin
  if not core.has_any_role(array['ProgrammeLead', 'SuperAdmin']::core.role_type[]) then
    raise exception 'The Programme Lead onboards a pool member (CF8)' using errcode = '42501';
  end if;

  select * into v from learning.pool_members where id = p_pool for update;
  if v.id is null then
    raise exception 'Pool member % does not exist', p_pool using errcode = '23503';
  end if;
  if v.status not in ('vetted', 'onboarded') then
    raise exception 'Only a vetted applicant is onboarded (this one is %)', v.status using errcode = '23514';
  end if;
  if coalesce(p_hours, 0) < v_required then
    raise exception 'Onboarding is % hours of the platform, marking, data protection and conduct course (CF8)',
      v_required using errcode = '23514';
  end if;
  if coalesce(trim(p_contract_ref), '') = '' then
    raise exception 'The contract is signed before the first assignment (§19A)' using errcode = '23514';
  end if;

  update learning.pool_members
     set status = 'listed', contract_ref = p_contract_ref, onboarding_hours = p_hours,
         onboarded_at = now(), approved_until = (current_date + interval '1 year')::date,
         updated_at = now()
   where id = p_pool;

  perform audit.log('pool.onboarded', 'pool_member', p_pool::text,
    jsonb_build_object('status', v.status),
    jsonb_build_object('status', 'listed', 'hours', p_hours, 'contract', p_contract_ref));
end;
$$;

create or replace function learning.record_probation(
  p_pool uuid,
  p_eval numeric,
  p_passed boolean
)
returns void
language plpgsql
security definer
set search_path = core, learning, audit, pg_temp
as $$
declare
  v_floor numeric := coalesce(core.get_setting_numeric('learning.pool_eval_floor'), 3.5);
begin
  if not core.has_any_role(array['ProgrammeLead', 'SuperAdmin']::core.role_type[]) then
    raise exception 'The Programme Lead observes the first delivery and decides (CF8)' using errcode = '42501';
  end if;

  update learning.pool_members
     set eval_avg = p_eval,
         status = case when p_passed and p_eval >= v_floor
                       then 'listed'::learning.pool_status else 'left'::learning.pool_status end,
         left_reason = case when p_passed and p_eval >= v_floor then null else 'probation' end,
         updated_at = now()
   where id = p_pool;

  if not found then
    raise exception 'Pool member % does not exist', p_pool using errcode = '23503';
  end if;

  perform audit.log('pool.probation', 'pool_member', p_pool::text, null,
    jsonb_build_object('eval', p_eval, 'passed', p_passed));
end;
$$;

-- An evaluation below 3.5, or an upheld complaint, removes a person until cleared (CF8).
create or replace function learning.remove_from_pool(p_pool uuid, p_reason text)
returns void
language plpgsql
security definer
set search_path = core, learning, audit, pg_temp
as $$
begin
  if not core.has_any_role(array['ProgrammeLead', 'CurriculumQualityLead', 'SuperAdmin']::core.role_type[]) then
    raise exception 'Only a lead removes a person from the pool (CF8)' using errcode = '42501';
  end if;

  update learning.pool_members
     set status = 'left', left_reason = p_reason, updated_at = now()
   where id = p_pool;

  if not found then
    raise exception 'Pool member % does not exist', p_pool using errcode = '23503';
  end if;

  perform audit.log('pool.removed', 'pool_member', p_pool::text, null,
    jsonb_build_object('reason', p_reason));
end;
$$;

create or replace function learning.reapprove_pool(p_pool uuid, p_until date default null)
returns void
language plpgsql
security definer
set search_path = core, learning, audit, pg_temp
as $$
begin
  if not core.has_any_role(array['ProgrammeLead', 'SuperAdmin']::core.role_type[]) then
    raise exception 'The Programme Lead re-approves the bench each year (CF8)' using errcode = '42501';
  end if;

  update learning.pool_members
     set status = 'listed',
         approved_until = coalesce(p_until, (current_date + interval '1 year')::date),
         left_reason = null,
         updated_at = now()
   where id = p_pool;

  if not found then
    raise exception 'Pool member % does not exist', p_pool using errcode = '23503';
  end if;
end;
$$;

-- The bench is unpaid until assigned (D96); pay follows the rate card (F).
create or replace function learning.pool_member_onboarded(p_person uuid, p_role learning.pool_role)
returns boolean
language sql
stable
security definer
set search_path = learning, pg_temp
as $$
  select exists (
    select 1 from learning.pool_members m
    where m.person_id = p_person
      and m.role = p_role
      and m.status in ('listed', 'probation')
      and m.onboarded_at is not null
      and m.contract_ref is not null
  );
$$;

comment on function learning.pool_member_onboarded(uuid, learning.pool_role) is
  'Acceptance D-AC-05: nobody is assigned before onboarding is complete.';
