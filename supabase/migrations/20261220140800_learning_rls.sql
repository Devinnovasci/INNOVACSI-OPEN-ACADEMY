-- D: Row Level Security on every learning table, default deny (Pack S3).
-- A student reads the published content of their own run; an accused person never reads the report file.

create or replace function learning.is_learning_staff(p_user uuid default core.current_actor())
returns boolean
language sql
stable
security definer
set search_path = core, pg_temp
as $$
  select core.has_any_role(array['Instructor', 'MentorTA', 'ProgrammeLead', 'CurriculumQualityLead',
                                 'AcademicDirector', 'Registrar', 'SuperAdmin']::core.role_type[], null, null, p_user);
$$;

create or replace function learning.is_lead(p_user uuid default core.current_actor())
returns boolean
language sql
stable
security definer
set search_path = core, pg_temp
as $$
  select core.has_any_role(array['ProgrammeLead', 'CurriculumQualityLead', 'AcademicDirector', 'SuperAdmin']::core.role_type[], null, null, p_user);
$$;

-- A student reads the content of a course when a published version exists on a level they are running.
create or replace function learning.can_read_version(p_version uuid, p_user uuid default core.current_actor())
returns boolean
language plpgsql
stable
security definer
set search_path = catalogue, learning, pg_temp
as $$
declare
  v_state learning.version_state;
  v_course uuid;
begin
  select state, course_id into v_state, v_course from learning.course_versions where id = p_version;

  if v_state is null then
    return false;
  end if;

  if learning.is_learning_staff(p_user) then
    return true;
  end if;

  if v_state <> 'published' then
    return false;
  end if;

  return exists (
    select 1
    from catalogue.student_level_progress p
    join catalogue.levels l on l.programme_id = p.programme_id
    join catalogue.course_levels cl on cl.level_id = l.id
    where p.student_id = p_user
      and cl.course_id = v_course
  );
end;
$$;

alter table learning.course_versions enable row level security;
alter table learning.modules enable row level security;
alter table learning.lessons enable row level security;
alter table learning.lesson_media enable row level security;
alter table learning.course_guides enable row level security;
alter table learning.licences enable row level security;
alter table learning.quality_reviews enable row level security;
alter table learning.approvals enable row level security;
alter table learning.errata enable row level security;
alter table learning.link_checks enable row level security;
alter table learning.takedowns enable row level security;
alter table learning.offline_packages enable row level security;
alter table learning.viewer_preferences enable row level security;
alter table learning.watch_progress enable row level security;
alter table learning.orientation_completions enable row level security;
alter table learning.qualifications enable row level security;
alter table learning.commissions enable row level security;
alter table learning.pool_members enable row level security;
alter table learning.pool_applications enable row level security;
alter table learning.demand_sheets enable row level security;
alter table learning.evaluations enable row level security;
alter table learning.conduct_outcomes enable row level security;
alter table learning.deliveries enable row level security;
alter table learning.mentor_assignments enable row level security;
alter table learning.live_sessions enable row level security;
alter table learning.session_consents enable row level security;
alter table learning.session_attendance enable row level security;
alter table learning.forum_threads enable row level security;
alter table learning.forum_posts enable row level security;
alter table learning.announcements enable row level security;
alter table learning.abuse_reports enable row level security;
alter table learning.class_representatives enable row level security;

grant usage on schema learning to authenticated, anon;
grant select on all tables in schema learning to authenticated;
grant select on learning.v_course_status to authenticated;

-- Authoring -------------------------------------------------------------------------

create policy course_versions_staff on learning.course_versions for select to authenticated
  using (learning.is_learning_staff());

create policy course_versions_author on learning.course_versions for select to authenticated
  using (authored_by = core.current_actor());

create policy course_versions_student on learning.course_versions for select to authenticated
  using (learning.can_read_version(id));

create policy modules_read on learning.modules for select to authenticated
  using (learning.can_read_version(course_version_id));

create policy lessons_read on learning.lessons for select to authenticated
  using (exists (select 1 from learning.modules m where m.id = module_id and learning.can_read_version(m.course_version_id)));

create policy lesson_media_read on learning.lesson_media for select to authenticated
  using (exists (
    select 1 from learning.lessons l
    join learning.modules m on m.id = l.module_id
    where l.id = lesson_id and learning.can_read_version(m.course_version_id)));

create policy guides_read on learning.course_guides for select to authenticated
  using (learning.can_read_version(version_id));

create policy licences_read on learning.licences for select to authenticated
  using (learning.can_read_version(version_id));

create policy quality_reviews_lead on learning.quality_reviews for select to authenticated
  using (learning.is_lead() or core.has_role('Instructor'));

create policy approvals_lead on learning.approvals for select to authenticated
  using (learning.is_lead() or core.has_role('Instructor'));

create policy errata_read on learning.errata for select to authenticated
  using (learning.can_read_version(version_id));

create policy link_checks_lead on learning.link_checks for select to authenticated
  using (core.has_any_role(array['CurriculumQualityLead', 'AcademicDirector', 'SystemAdmin', 'SuperAdmin']::core.role_type[]));

create policy takedowns_lead on learning.takedowns for select to authenticated
  using (core.has_any_role(array['CurriculumQualityLead', 'Support', 'AcademicDirector', 'SuperAdmin']::core.role_type[]));

create policy offline_packages_read on learning.offline_packages for select to authenticated
  using (learning.can_read_version(version_id));

create policy viewer_preferences_self on learning.viewer_preferences for select to authenticated
  using (student_id = core.current_actor());

create policy watch_progress_self on learning.watch_progress for select to authenticated
  using (student_id = core.current_actor() or learning.is_learning_staff());

create policy orientation_self on learning.orientation_completions for select to authenticated
  using (student_id = core.current_actor() or learning.is_learning_staff());

-- The pool and staffing --------------------------------------------------------------

create policy qualifications_read on learning.qualifications for select to authenticated
  using (learning.is_lead() or instructor_id = core.current_actor());

create policy commissions_read on learning.commissions for select to authenticated
  using (learning.is_lead() or core.has_role('FinanceOfficer')
         or instructor_id = core.current_actor());

create policy pool_members_read on learning.pool_members for select to authenticated
  using (learning.is_lead()
         or core.has_any_role(array['AdmissionOfficer', 'FinanceOfficer']::core.role_type[])
         or person_id = core.current_actor());

create policy pool_applications_read on learning.pool_applications for select to authenticated
  using (learning.is_lead()
         or core.has_any_role(array['AdmissionOfficer', 'FinanceOfficer']::core.role_type[])
         or exists (select 1 from learning.pool_members m
                     where m.id = pool_member_id and m.person_id = core.current_actor()));

create policy demand_sheets_read on learning.demand_sheets for select to authenticated
  using (learning.is_lead() or core.has_any_role(array['FinanceOfficer', 'Registrar']::core.role_type[]));

create policy evaluations_read on learning.evaluations for select to authenticated
  using (learning.is_lead() or instructor_id = core.current_actor());

create policy conduct_read on learning.conduct_outcomes for select to authenticated
  using (core.has_any_role(array['AcademicDirector', 'ProgrammeLead', 'CurriculumQualityLead', 'SuperAdmin']::core.role_type[])
         or instructor_id = core.current_actor());

create policy deliveries_read on learning.deliveries for select to authenticated
  using (learning.is_learning_staff()
         or core.has_role('FinanceOfficer')
         or instructor_id = core.current_actor()
         or backup_instructor_id = core.current_actor()
         or exists (select 1 from catalogue.student_level_progress p
                     where p.level_run_id = level_run_id and p.student_id = core.current_actor()));

create policy mentors_read on learning.mentor_assignments for select to authenticated
  using (learning.is_learning_staff()
         or mentor_id = core.current_actor()
         or exists (select 1 from catalogue.sections s
                    join catalogue.student_level_progress p on p.level_run_id = s.level_run_id
                    where s.id = section_id and p.student_id = core.current_actor()));

-- Delivery --------------------------------------------------------------------------

create policy live_sessions_read on learning.live_sessions for select to authenticated
  using (learning.is_learning_staff() or learning.in_run(level_run_id));

create policy session_consents_read on learning.session_consents for select to authenticated
  using (student_id = core.current_actor()
         or exists (select 1 from learning.live_sessions s
                    where s.id = session_id and learning.is_learning_staff()));

create policy session_attendance_read on learning.session_attendance for select to authenticated
  using (student_id = core.current_actor()
         or exists (select 1 from learning.live_sessions s
                    where s.id = session_id and learning.is_learning_staff()));

-- Community -------------------------------------------------------------------------

create policy forum_threads_read on learning.forum_threads for select to authenticated
  using (learning.in_run(level_run_id));

create policy forum_posts_read on learning.forum_posts for select to authenticated
  using (exists (select 1 from learning.forum_threads t
                  where t.id = thread_id and learning.in_run(t.level_run_id))
         and (not hidden or learning.is_learning_staff()));

create policy announcements_read on learning.announcements for select to authenticated
  using (case scope
           when 'run' then learning.in_run(level_run_id)
           when 'academy' then true
           else learning.is_learning_staff()
         end);

create policy class_representatives_read on learning.class_representatives for select to authenticated
  using (learning.in_run(level_run_id));

-- CF12: the accused never reads the file; a confidential report is read only by Support,
-- the Academic Director, the Super Admin and the investigator.
create policy abuse_reports_read on learning.abuse_reports for select to authenticated
  using (
    (accused is distinct from core.current_actor())
    and (
      core.has_any_role(array['Support', 'AcademicDirector', 'SuperAdmin']::core.role_type[])
      or investigator = core.current_actor()
      or (not confidential and learning.is_learning_staff())
      or reporter = core.current_actor()
    )
  );

grant execute on all functions in schema learning to authenticated, anon;

alter view learning.v_course_status set (security_invoker = true);
