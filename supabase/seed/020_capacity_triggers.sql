-- Capacity triggers for every role (D108, Master Prompt §4). Measures are supplied by
-- groups B to K; A stores the trigger and evaluates it.

insert into core.capacity_triggers (role_type, measure_key, trigger_value, comparison, action)
values
  ('Support', 'capacity.support_students_per_officer', 300, 'greater_than', 'Add a Support officer'),
  ('Support', 'capacity.support_overdue_ticket_percent', 10, 'greater_than', 'Add a Support officer'),
  ('AdmissionOfficer', 'capacity.admission_applications_per_window', 400, 'greater_than', 'Add a second Admission Officer'),
  ('ExaminationOfficer', 'capacity.examination_sittings_per_intake', 150, 'greater_than', 'Add a second Examination Officer'),
  ('AssociateModerator', 'capacity.moderator_remarks_per_window', 25, 'greater_than', 'Add moderators from the Instructor pool (D106)'),
  ('ProgrammeLead', 'capacity.programme_lead_families', 12, 'greater_than', 'Split the Domain assignment (D69)'),
  ('CurriculumQualityLead', 'capacity.curriculum_courses_per_quarter', 40, 'greater_than', 'Add a second Curriculum and Quality Lead'),
  ('Registrar', 'capacity.registrar_late_document_percent', 5, 'greater_than', 'Add a deputy Registrar as second holder'),
  ('SystemAdmin', 'capacity.system_admin_p1_unanswered', 0, 'greater_than', 'Add a second on-call engineer')
on conflict (role_type, measure_key) do nothing;
