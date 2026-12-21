-- E: the assessment bounded context. E owns the bank, the exam instance, marking,
-- moderation, results and their windows; B owns progress and access.

create schema if not exists assessment;

comment on schema assessment is
  'Group E: question bank, CBT engine and exam instances, projects, marking, rolling moderation, results, remarking, supplementary work, claims, accommodations, sittings, integrity cases and evaluations.';

do $idem$ begin
  create type assessment.assessment_kind as enum ('monthly_test_1', 'monthly_test_2', 'final_exam');
exception when duplicate_object then null; end $idem$;

do $idem$ begin
  create type assessment.component as enum ('monthly_test_1', 'monthly_test_2', 'project', 'final_exam');
exception when duplicate_object then null; end $idem$;

do $idem$ begin
  create type assessment.item_status as enum ('draft', 'reviewed', 'active', 'rested', 'retired');
exception when duplicate_object then null; end $idem$;

do $idem$ begin
  create type assessment.item_difficulty as enum ('easy', 'medium', 'hard');
exception when duplicate_object then null; end $idem$;

-- A monthly test runs a lighter proctoring profile than a final exam (D7).
do $idem$ begin
  create type assessment.proctor_mode as enum ('automated_full', 'automated_light', 'human_only');
exception when duplicate_object then null; end $idem$;

do $idem$ begin
  create type assessment.assessment_status as enum ('scheduled', 'open', 'closed', 'voided');
exception when duplicate_object then null; end $idem$;

do $idem$ begin
  create type assessment.sitting_type as enum ('automated', 'human_proctored');
exception when duplicate_object then null; end $idem$;

do $idem$ begin
  create type assessment.instance_status as enum ('started', 'submitted', 'expired', 'voided');
exception when duplicate_object then null; end $idem$;

do $idem$ begin
  create type assessment.project_stage as enum ('proposal', 'checkpoint', 'final');
exception when duplicate_object then null; end $idem$;

do $idem$ begin
  create type assessment.project_status as enum ('open', 'submitted', 'marked', 'moderated', 'compiled', 'published');
exception when duplicate_object then null; end $idem$;

do $idem$ begin
  create type assessment.mark_status as enum ('draft', 'submitted', 'moderated', 'final');
exception when duplicate_object then null; end $idem$;

do $idem$ begin
  create type assessment.moderation_reason as enum ('distinction', 'borderline', 'fail', 'random', 'tolerance');
exception when duplicate_object then null; end $idem$;

do $idem$ begin
  create type assessment.moderation_status as enum ('queued', 'assigned', 'remarked', 'agreed', 'escalated');
exception when duplicate_object then null; end $idem$;

do $idem$ begin
  create type assessment.result_status as enum ('draft', 'compiled', 'published', 'final');
exception when duplicate_object then null; end $idem$;

do $idem$ begin
  create type assessment.grade_band as enum ('distinction', 'merit', 'pass', 'fail');
exception when duplicate_object then null; end $idem$;

do $idem$ begin
  create type assessment.remark_status as enum ('requested', 'assigned', 'completed', 'refused');
exception when duplicate_object then null; end $idem$;

do $idem$ begin
  create type assessment.supplementary_status as enum ('requested', 'submitted', 'marked', 'closed');
exception when duplicate_object then null; end $idem$;

do $idem$ begin
  create type assessment.claim_status as enum ('filed', 'accepted', 'refused', 'appealed');
exception when duplicate_object then null; end $idem$;

do $idem$ begin
  create type assessment.accommodation_kind as enum ('extra_time', 'assistive_tool', 'human_proctored', 'other');
exception when duplicate_object then null; end $idem$;

do $idem$ begin
  create type assessment.accommodation_status as enum ('requested', 'granted', 'refused', 'expired');
exception when duplicate_object then null; end $idem$;

do $idem$ begin
  create type assessment.case_type as enum ('malpractice', 'plagiarism', 'collusion', 'ai_misuse', 'conduct');
exception when duplicate_object then null; end $idem$;

do $idem$ begin
  create type assessment.case_status as enum ('open', 'evidence', 'opinion', 'decided', 'closed');
exception when duplicate_object then null; end $idem$;

do $idem$ begin
  create type assessment.incident_kind as enum ('platform', 'conferencing', 'network');
exception when duplicate_object then null; end $idem$;

do $idem$ begin
  create type assessment.evaluation_target as enum ('course', 'instructor');
exception when duplicate_object then null; end $idem$;

-- Who may see and do what. Every policy and guard calls these, never a role name in the browser (Pack S3).
create or replace function assessment.is_exam_staff(p_user uuid default core.current_actor())
returns boolean
language sql
stable
security definer
set search_path = core, pg_temp
as $$
  select core.has_any_role(array['ExaminationOfficer', 'Registrar', 'AcademicDirector', 'SuperAdmin']::core.role_type[], null, null, p_user);
$$;

comment on function assessment.is_exam_staff(uuid) is
  'The Examination Officer, the Registrar and the panels: the only people who read an exam instance (D72).';

create or replace function assessment.is_teaching_staff(p_user uuid default core.current_actor())
returns boolean
language sql
stable
security definer
set search_path = core, pg_temp
as $$
  select core.has_any_role(array['Instructor', 'MentorTA', 'AssociateModerator', 'ProgrammeLead',
                                 'CurriculumQualityLead', 'ExaminationOfficer', 'Registrar',
                                 'AcademicDirector', 'SuperAdmin']::core.role_type[], null, null, p_user);
$$;

create or replace function assessment.is_programme_lead(p_user uuid default core.current_actor())
returns boolean
language sql
stable
security definer
set search_path = core, pg_temp
as $$
  select core.has_any_role(array['ProgrammeLead', 'AcademicDirector', 'SuperAdmin']::core.role_type[], null, null, p_user);
$$;

-- The grade band is data (D4).
create or replace function assessment.band_for(p_total numeric)
returns assessment.grade_band
language sql
stable
security definer
set search_path = core, pg_temp
as $$
  select case
    when p_total >= core.get_setting_numeric('assessment.band_distinction') then 'distinction'::assessment.grade_band
    when p_total >= core.get_setting_numeric('assessment.band_merit') then 'merit'::assessment.grade_band
    when p_total >= core.get_setting_numeric('assessment.band_pass') then 'pass'::assessment.grade_band
    else 'fail'::assessment.grade_band
  end;
$$;

-- The level total is the weighted sum from data (D1, D54).
create or replace function assessment.level_total(
  p_tests numeric,
  p_project numeric,
  p_exam numeric
)
returns numeric
language sql
stable
security definer
set search_path = core, pg_temp
as $$
  select round(
    (core.get_setting_numeric('assessment.weight_tests') / 100.0) * coalesce(p_tests, 0)
    + (core.get_setting_numeric('assessment.weight_project') / 100.0) * coalesce(p_project, 0)
    + (core.get_setting_numeric('assessment.weight_exam') / 100.0) * coalesce(p_exam, 0), 2);
$$;

comment on function assessment.level_total(numeric, numeric, numeric) is
  'total = 0.20 x tests + 0.40 x project + 0.40 x exam, every weight from core.settings (D1, D54).';
