-- B8: Row Level Security on every catalogue table, default deny (Pack S3).
-- Policies call A's scope functions; the browser never sees a role name as an authority.

alter table catalogue.domains enable row level security;
alter table catalogue.programme_families enable row level security;
alter table catalogue.programmes enable row level security;
alter table catalogue.levels enable row level security;
alter table catalogue.courses enable row level security;
alter table catalogue.course_levels enable row level security;
alter table catalogue.intakes enable row level security;
alter table catalogue.calendar_breaks enable row level security;
alter table catalogue.cohorts enable row level security;
alter table catalogue.level_runs enable row level security;
alter table catalogue.sections enable row level security;
alter table catalogue.student_level_progress enable row level security;
alter table catalogue.plan_templates enable row level security;
alter table catalogue.plan_template_weeks enable row level security;
alter table catalogue.level_plan_weeks enable row level security;
alter table catalogue.run_signals enable row level security;
alter table catalogue.seats enable row level security;
alter table catalogue.nearest_family_map enable row level security;
alter table catalogue.run_lists enable row level security;
alter table catalogue.run_list_items enable row level security;
alter table catalogue.consolidation_rounds enable row level security;
alter table catalogue.move_offers enable row level security;
alter table catalogue.engagement_weeks enable row level security;
alter table catalogue.at_risk_alerts enable row level security;
alter table catalogue.calendar_publications enable row level security;

grant select on all tables in schema catalogue to authenticated, anon;

-- The catalogue is public: a prospective student reads families, levels and course titles.
drop policy if exists domains_read on catalogue.domains;
create policy domains_read on catalogue.domains for select to anon, authenticated using (true);
drop policy if exists families_read on catalogue.programme_families;
create policy families_read on catalogue.programme_families for select to anon, authenticated using (true);
drop policy if exists programmes_read on catalogue.programmes;
create policy programmes_read on catalogue.programmes for select to anon, authenticated using (true);
drop policy if exists levels_read on catalogue.levels;
create policy levels_read on catalogue.levels for select to anon, authenticated using (true);
drop policy if exists courses_read on catalogue.courses;
create policy courses_read on catalogue.courses for select to anon, authenticated using (status <> 'retired');
drop policy if exists course_levels_read on catalogue.course_levels;
create policy course_levels_read on catalogue.course_levels for select to anon, authenticated using (true);
drop policy if exists plan_templates_read on catalogue.plan_templates;
create policy plan_templates_read on catalogue.plan_templates for select to anon, authenticated using (true);
drop policy if exists plan_template_weeks_read on catalogue.plan_template_weeks;
create policy plan_template_weeks_read on catalogue.plan_template_weeks for select to anon, authenticated using (true);
drop policy if exists calendar_breaks_read on catalogue.calendar_breaks;
create policy calendar_breaks_read on catalogue.calendar_breaks for select to anon, authenticated using (true);
drop policy if exists calendar_publications_read on catalogue.calendar_publications;
create policy calendar_publications_read on catalogue.calendar_publications for select to anon, authenticated using (true);
drop policy if exists intakes_read on catalogue.intakes;
create policy intakes_read on catalogue.intakes for select to anon, authenticated using (status <> 'archived');
drop policy if exists level_runs_public_read on catalogue.level_runs;
create policy level_runs_public_read on catalogue.level_runs for select to anon, authenticated using (true);
drop policy if exists map_read on catalogue.nearest_family_map;
create policy map_read on catalogue.nearest_family_map for select to authenticated using (true);

-- A draft cohort is invisible to every portal (D19).
drop policy if exists cohorts_staff_read on catalogue.cohorts;
create policy cohorts_staff_read on catalogue.cohorts for select to authenticated
  using (
    status = 'active'
    or core.has_any_role(array['Registrar', 'AcademicDirector', 'AdmissionOfficer', 'ProgrammeLead', 'SuperAdmin']::core.role_type[])
  );

drop policy if exists sections_read on catalogue.sections;
create policy sections_read on catalogue.sections for select to authenticated
  using (
    core.has_any_role(array['Registrar', 'AcademicDirector', 'ProgrammeLead', 'Instructor', 'MentorTA', 'Support', 'SuperAdmin']::core.role_type[])
    or exists (
      select 1 from catalogue.student_level_progress p
      where p.section_id = catalogue.sections.id and p.student_id = core.current_actor()
    )
  );

drop policy if exists progress_self on catalogue.student_level_progress;
create policy progress_self on catalogue.student_level_progress for select to authenticated
  using (student_id = core.current_actor());

drop policy if exists progress_staff on catalogue.student_level_progress;
create policy progress_staff on catalogue.student_level_progress for select to authenticated
  using (core.has_any_role(array['Registrar', 'AcademicDirector', 'ProgrammeLead', 'Support',
                                 'ExaminationOfficer', 'SuperAdmin']::core.role_type[]));

drop policy if exists seats_self on catalogue.seats;
create policy seats_self on catalogue.seats for select to authenticated
  using (student_id = core.current_actor());

drop policy if exists seats_staff on catalogue.seats;
create policy seats_staff on catalogue.seats for select to authenticated
  using (core.has_any_role(array['Registrar', 'AcademicDirector', 'AdmissionOfficer', 'ProgrammeLead', 'SuperAdmin']::core.role_type[]));

drop policy if exists run_signals_staff on catalogue.run_signals;
create policy run_signals_staff on catalogue.run_signals for select to authenticated
  using (core.has_any_role(array['Registrar', 'AcademicDirector', 'AdmissionOfficer', 'FinanceOfficer',
                                 'ProgrammeLead', 'CurriculumQualityLead', 'SuperAdmin']::core.role_type[]));

drop policy if exists level_plan_weeks_read on catalogue.level_plan_weeks;
create policy level_plan_weeks_read on catalogue.level_plan_weeks for select to authenticated
  using (true);

drop policy if exists run_lists_staff on catalogue.run_lists;
create policy run_lists_staff on catalogue.run_lists for select to authenticated
  using (core.has_any_role(array['Registrar', 'AcademicDirector', 'FinanceOfficer', 'ProgrammeLead',
                                 'CurriculumQualityLead', 'SuperAdmin']::core.role_type[]));

drop policy if exists run_list_items_staff on catalogue.run_list_items;
create policy run_list_items_staff on catalogue.run_list_items for select to authenticated
  using (core.has_any_role(array['Registrar', 'AcademicDirector', 'FinanceOfficer', 'ProgrammeLead',
                                 'CurriculumQualityLead', 'SuperAdmin']::core.role_type[]));

drop policy if exists consolidation_staff on catalogue.consolidation_rounds;
create policy consolidation_staff on catalogue.consolidation_rounds for select to authenticated
  using (core.has_any_role(array['Registrar', 'AcademicDirector', 'AdmissionOfficer', 'FinanceOfficer', 'SuperAdmin']::core.role_type[]));

-- Nobody is moved without being told: the student sees their own offer and its deadline.
drop policy if exists move_offers_self on catalogue.move_offers;
create policy move_offers_self on catalogue.move_offers for select to authenticated
  using (student_id = core.current_actor());

drop policy if exists move_offers_staff on catalogue.move_offers;
create policy move_offers_staff on catalogue.move_offers for select to authenticated
  using (core.has_any_role(array['Registrar', 'AcademicDirector', 'AdmissionOfficer', 'Support', 'SuperAdmin']::core.role_type[]));

drop policy if exists engagement_self on catalogue.engagement_weeks;
create policy engagement_self on catalogue.engagement_weeks for select to authenticated
  using (student_id = core.current_actor());

drop policy if exists engagement_staff on catalogue.engagement_weeks;
create policy engagement_staff on catalogue.engagement_weeks for select to authenticated
  using (core.has_any_role(array['MentorTA', 'Instructor', 'ProgrammeLead', 'Registrar', 'Support', 'SuperAdmin']::core.role_type[]));

drop policy if exists alerts_self on catalogue.at_risk_alerts;
create policy alerts_self on catalogue.at_risk_alerts for select to authenticated
  using (student_id = core.current_actor());

drop policy if exists alerts_staff on catalogue.at_risk_alerts;
create policy alerts_staff on catalogue.at_risk_alerts for select to authenticated
  using (core.has_any_role(array['MentorTA', 'Instructor', 'ProgrammeLead', 'Registrar', 'Support', 'SuperAdmin']::core.role_type[]));
