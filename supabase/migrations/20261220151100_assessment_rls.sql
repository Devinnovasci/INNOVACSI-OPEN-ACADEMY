-- E: Row Level Security on every assessment table, default deny (Pack S3).
-- The bank is never readable by a student; the accommodations register only by those named in CF24.

create or replace function assessment.in_run(p_run uuid, p_user uuid default core.current_actor())
returns boolean
language sql
stable
security definer
set search_path = catalogue, pg_temp
as $$
  select exists (select 1 from catalogue.student_level_progress
                  where level_run_id = p_run and student_id = p_user);
$$;

create or replace function assessment.moderates(p_project uuid, p_user uuid default core.current_actor())
returns boolean
language sql
stable
security definer
set search_path = assessment, pg_temp
as $$
  select exists (
    select 1 from assessment.moderation_queue q
     where q.project_id = p_project
       and (q.moderator_id = p_user
            or (q.moderator_id is null
                and core.has_any_role(array['AssociateModerator', 'Instructor']::core.role_type[], null, null, p_user))));
$$;

create or replace function assessment.is_panel_member_of(p_case uuid, p_user uuid default core.current_actor())
returns boolean
language sql
stable
security definer
set search_path = assessment, core, pg_temp
as $$
  select exists (select 1 from assessment.cases c
                  where c.id = p_case and c.panel_id is not null and core.is_panel_member(c.panel_id, p_user));
$$;

alter table assessment.question_items enable row level security;
alter table assessment.blueprints enable row level security;
alter table assessment.item_analysis enable row level security;
alter table assessment.assessments enable row level security;
alter table assessment.instance_keys enable row level security;
alter table assessment.exam_instances enable row level security;
alter table assessment.instance_access_log enable row level security;
alter table assessment.proctoring_events enable row level security;
alter table assessment.capture_consents enable row level security;
alter table assessment.system_checks enable row level security;
alter table assessment.projects enable row level security;
alter table assessment.project_versions enable row level security;
alter table assessment.ai_declarations enable row level security;
alter table assessment.similarity_reports enable row level security;
alter table assessment.marks enable row level security;
alter table assessment.moderation_queue enable row level security;
alter table assessment.moderator_assignments enable row level security;
alter table assessment.moderation_demand enable row level security;
alter table assessment.moderation_signoffs enable row level security;
alter table assessment.results enable row level security;
alter table assessment.remarks enable row level security;
alter table assessment.supplementary enable row level security;
alter table assessment.extenuating_claims enable row level security;
alter table assessment.incidents enable row level security;
alter table assessment.incident_remedies enable row level security;
alter table assessment.accommodations enable row level security;
alter table assessment.sittings enable row level security;
alter table assessment.sitting_roster enable row level security;
alter table assessment.sitting_events enable row level security;
alter table assessment.cases enable row level security;
alter table assessment.evidence_files enable row level security;
alter table assessment.oral_checks enable row level security;
alter table assessment.evaluations enable row level security;

-- The bank. A student never reads a question, and no key leaves the server (D72).
drop policy if exists question_items_staff on assessment.question_items;
create policy question_items_staff on assessment.question_items for select to authenticated
  using (assessment.is_teaching_staff() or author = core.current_actor());

drop policy if exists blueprints_staff on assessment.blueprints;
create policy blueprints_staff on assessment.blueprints for select to authenticated
  using (assessment.is_exam_staff()
         or core.has_any_role(array['CurriculumQualityLead', 'Instructor']::core.role_type[]));

drop policy if exists item_analysis_staff on assessment.item_analysis;
create policy item_analysis_staff on assessment.item_analysis for select to authenticated
  using (assessment.is_exam_staff() or core.has_role('CurriculumQualityLead'));

-- The schedule is visible to the student who sits it; the instance is not.
drop policy if exists assessments_read on assessment.assessments;
create policy assessments_read on assessment.assessments for select to authenticated
  using (assessment.is_teaching_staff() or assessment.in_run(level_run_id));

drop policy if exists exam_instances_owner on assessment.exam_instances;
create policy exam_instances_owner on assessment.exam_instances for select to authenticated
  using (student_id = core.current_actor() or assessment.is_exam_staff());

drop policy if exists instance_access_log_staff on assessment.instance_access_log;
create policy instance_access_log_staff on assessment.instance_access_log for select to authenticated
  using (assessment.is_exam_staff());

drop policy if exists proctoring_events_read on assessment.proctoring_events;
create policy proctoring_events_read on assessment.proctoring_events for select to authenticated
  using (assessment.is_exam_staff()
         or exists (select 1 from assessment.exam_instances i
                     where i.id = instance_id and i.student_id = core.current_actor()));

drop policy if exists capture_consents_read on assessment.capture_consents;
create policy capture_consents_read on assessment.capture_consents for select to authenticated
  using (student_id = core.current_actor() or assessment.is_exam_staff());

drop policy if exists system_checks_read on assessment.system_checks;
create policy system_checks_read on assessment.system_checks for select to authenticated
  using (student_id = core.current_actor() or assessment.is_exam_staff());

-- Projects: the student, the marker and the moderator of that project (D102, D106).
drop policy if exists projects_read on assessment.projects;
create policy projects_read on assessment.projects for select to authenticated
  using (student_id = core.current_actor()
         or assessment.is_teaching_staff()
         or assessment.moderates(id));

drop policy if exists project_versions_read on assessment.project_versions;
create policy project_versions_read on assessment.project_versions for select to authenticated
  using (exists (select 1 from assessment.projects p
                  where p.id = project_id
                    and (p.student_id = core.current_actor()
                         or assessment.is_teaching_staff()
                         or assessment.moderates(p.id))));

drop policy if exists ai_declarations_read on assessment.ai_declarations;
create policy ai_declarations_read on assessment.ai_declarations for select to authenticated
  using (exists (select 1 from assessment.project_versions v
                  join assessment.projects p on p.id = v.project_id
                  where v.id = project_version_id
                    and (p.student_id = core.current_actor()
                         or assessment.is_teaching_staff()
                         or assessment.moderates(p.id))));

drop policy if exists similarity_reports_read on assessment.similarity_reports;
create policy similarity_reports_read on assessment.similarity_reports for select to authenticated
  using (exists (select 1 from assessment.project_versions v
                  join assessment.projects p on p.id = v.project_id
                  where v.id = project_version_id
                    and (assessment.is_teaching_staff() or p.student_id = core.current_actor())));

-- Marks and moderation.
drop policy if exists marks_read on assessment.marks;
create policy marks_read on assessment.marks for select to authenticated
  using (student_id = core.current_actor()
         or marker_id = core.current_actor()
         or assessment.is_exam_staff()
         or assessment.is_programme_lead());

drop policy if exists moderation_queue_read on assessment.moderation_queue;
create policy moderation_queue_read on assessment.moderation_queue for select to authenticated
  using (moderator_id = core.current_actor()
         or assessment.is_programme_lead()
         or assessment.is_exam_staff()
         or core.has_any_role(array['AssociateModerator', 'Instructor']::core.role_type[]));

drop policy if exists moderator_assignments_read on assessment.moderator_assignments;
create policy moderator_assignments_read on assessment.moderator_assignments for select to authenticated
  using (moderator_id = core.current_actor() or assessment.is_programme_lead() or assessment.is_exam_staff());

drop policy if exists moderation_demand_read on assessment.moderation_demand;
create policy moderation_demand_read on assessment.moderation_demand for select to authenticated
  using (assessment.is_programme_lead() or assessment.is_exam_staff());

drop policy if exists moderation_signoffs_read on assessment.moderation_signoffs;
create policy moderation_signoffs_read on assessment.moderation_signoffs for select to authenticated
  using (assessment.is_programme_lead() or assessment.is_exam_staff());

-- Results.
drop policy if exists results_read on assessment.results;
create policy results_read on assessment.results for select to authenticated
  using (student_id = core.current_actor() or assessment.is_exam_staff() or assessment.is_programme_lead());

drop policy if exists remarks_read on assessment.remarks;
create policy remarks_read on assessment.remarks for select to authenticated
  using (student_id = core.current_actor()
         or second_marker = core.current_actor()
         or assessment.is_programme_lead()
         or assessment.is_exam_staff());

drop policy if exists supplementary_read on assessment.supplementary;
create policy supplementary_read on assessment.supplementary for select to authenticated
  using (student_id = core.current_actor() or assessment.is_exam_staff() or assessment.is_programme_lead());

-- Claims and incidents.
drop policy if exists claims_read on assessment.extenuating_claims;
create policy claims_read on assessment.extenuating_claims for select to authenticated
  using (student_id = core.current_actor()
         or assessment.is_exam_staff()
         or core.has_role('Support'));

drop policy if exists incidents_read on assessment.incidents;
create policy incidents_read on assessment.incidents for select to authenticated
  using (assessment.is_exam_staff()
         or core.has_any_role(array['SystemAdmin', 'AcademicDirector']::core.role_type[]));

drop policy if exists incident_remedies_read on assessment.incident_remedies;
create policy incident_remedies_read on assessment.incident_remedies for select to authenticated
  using (student_id = core.current_actor() or assessment.is_exam_staff());

-- CF24: the accommodations register is read only by the Examination Officer, the panels and the DPO.
drop policy if exists accommodations_read on assessment.accommodations;
create policy accommodations_read on assessment.accommodations for select to authenticated
  using (assessment.is_exam_staff()
         or core.has_any_role(array['AcademicDirector', 'DataProtectionOfficer']::core.role_type[])
         or student_id = core.current_actor());

drop policy if exists sittings_read on assessment.sittings;
create policy sittings_read on assessment.sittings for select to authenticated
  using (invigilator_id = core.current_actor()
         or assessment.is_exam_staff()
         or core.has_role('AcademicDirector'));

drop policy if exists sitting_roster_read on assessment.sitting_roster;
create policy sitting_roster_read on assessment.sitting_roster for select to authenticated
  using (student_id = core.current_actor()
         or exists (select 1 from assessment.sittings s
                     where s.id = sitting_id
                       and (s.invigilator_id = core.current_actor() or assessment.is_exam_staff())));

drop policy if exists sitting_events_read on assessment.sitting_events;
create policy sitting_events_read on assessment.sitting_events for select to authenticated
  using (exists (select 1 from assessment.sittings s
                  where s.id = sitting_id
                    and (s.invigilator_id = core.current_actor() or assessment.is_exam_staff())));

-- Integrity cases: the student knows a case exists; the evidence file is staff and panel only (CF5, D79).
drop policy if exists cases_read on assessment.cases;
create policy cases_read on assessment.cases for select to authenticated
  using (student_id = core.current_actor()
         or assessment.is_exam_staff()
         or assessment.is_programme_lead()
         or assessment.is_panel_member_of(id));

drop policy if exists evidence_files_read on assessment.evidence_files;
create policy evidence_files_read on assessment.evidence_files for select to authenticated
  using (assessment.is_exam_staff()
         or assessment.is_panel_member_of(case_id)
         or exists (select 1 from assessment.cases c
                     where c.id = case_id
                       and (c.academic_opinion_by = core.current_actor()
                            or c.opened_by = core.current_actor())));

drop policy if exists oral_checks_read on assessment.oral_checks;
create policy oral_checks_read on assessment.oral_checks for select to authenticated
  using (assessment.is_exam_staff() or assessment.is_panel_member_of(case_id));

-- Evaluations: anonymous rows; an instructor reads their own aggregated result through the function.
drop policy if exists evaluations_read on assessment.evaluations;
create policy evaluations_read on assessment.evaluations for select to authenticated
  using (instructor_id = core.current_actor()
         or core.has_any_role(array['CurriculumQualityLead', 'ProgrammeLead', 'AcademicDirector', 'SuperAdmin']::core.role_type[]));

grant usage on schema assessment to authenticated, anon;
grant select on all tables in schema assessment to authenticated;
grant execute on all functions in schema assessment to authenticated, anon;
grant all on all tables in schema assessment to service_role;
grant all on all sequences in schema assessment to service_role;
