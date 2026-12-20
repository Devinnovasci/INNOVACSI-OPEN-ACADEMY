-- Settings registry defaults (Sub-Master A 5, Master Prompt "nothing hardcoded").
-- Every figure the Foundation needs is a row here, owned by a role, editable without a deployment.

insert into core.settings (key, value, value_type, owner_role, default_value, validation, description)
values
  -- Security and factors (A3, A4, Pack S4)
  ('security.staff_session_hours', '8', 'integer', 'SystemAdmin', '8',
   '{"min": 1, "max": 24}', 'Maximum length of a staff session in hours (Pack S4 fallback).'),
  ('security.student_session_hours', '12', 'integer', 'SystemAdmin', '12',
   '{"min": 1, "max": 24}', 'Maximum length of a student session in hours.'),
  ('security.step_up_window_minutes', '5', 'minutes', 'SystemAdmin', '5',
   '{"min": 1, "max": 60}', 'How recently a factor must have been verified before a privileged action (D90 control 2).'),
  ('security.trusted_device_days', '30', 'days', 'SystemAdmin', '30',
   '{"min": 1, "max": 30}', 'How long a private device may be trusted (CF4, hard maximum 30 days).'),
  ('security.email_code_ttl_minutes', '10', 'minutes', 'SystemAdmin', '10',
   '{"min": 1, "max": 30}', 'Lifetime of the student email-code fallback claim (Pack S4).'),
  ('security.repeated_factor_reset_review_after', '3', 'integer', 'SystemAdmin', '3',
   '{"min": 1, "max": 20}', 'Approved factor resets in 90 days that send the account to identity review (CF4).'),
  ('security.lockout_failed_attempts', '5', 'integer', 'SystemAdmin', '5',
   '{"min": 3, "max": 20}', 'Failed sign-ins before lockout (CF4).'),
  ('security.rate_limit_signins_per_minute', '10', 'integer', 'SystemAdmin', '10',
   '{"min": 1, "max": 100}', 'Sign-in attempts allowed per minute per account (CF4).'),
  ('security.breached_password_check', 'true', 'boolean', 'SystemAdmin', 'true',
   null, 'Refuse a password found in a breach list at sign-up and change (CF4).'),

  -- Scope and time-boxing (A2, D25, D100)
  ('scope.result_access_grace_days', '7', 'days', 'AcademicDirector', '7',
   '{"min": 7, "max": 60}', 'Days after the final result date before instructor, mentor or moderator access may end (D25).'),
  ('scope.invigilator_access_grace_days', '7', 'days', 'AcademicDirector', '7',
   '{"min": 7, "max": 30}', 'Days after a sitting before an Invigilator scope may end (D100).'),
  ('scope.expiry_warning_days', '14', 'days', 'AcademicDirector', '14',
   '{"min": 1, "max": 90}', 'When the Programme Lead is warned that a scope is about to expire (Sub-Master A 5.2).'),

  -- Governance: panels, delegation, acting cover (A5, A6, D79, D101)
  ('governance.panel_decision_working_days', '10', 'integer', 'AcademicDirector', '10',
   '{"min": 1, "max": 30}', 'Service level for a panel decision (D79).'),
  ('governance.appeal_decision_working_days', '15', 'integer', 'AcademicDirector', '15',
   '{"min": 1, "max": 45}', 'Service level for an appeal decision (D79).'),
  ('governance.acting_academic_director_limit_days', '14', 'days', 'AcademicDirector', '14',
   '{"min": 1, "max": 90}', 'Days of absence after which an acting Academic Director may decide expulsion and programme approval (D101).'),
  ('governance.capacity_decision_working_days', '5', 'integer', 'AcademicDirector', '5',
   '{"min": 1, "max": 20}', 'Days the Academic Director and Finance Officer have to approve a second holder or a hire (D108).'),
  ('governance.scholarship_award_threshold_ngn', '0', 'money_ngn', 'AcademicDirector', '0',
   '{"min": 0}', 'Awards above this value need the Academic Director personally; 0 means every award until the figure is confirmed.'),
  ('governance.on_call_minimum_people', '2', 'integer', 'SystemAdmin', '2',
   '{"min": 2, "max": 10}', 'The on-call rota must always name at least this many people (D101, Launch Gate L9).'),
  ('governance.intake_role_review', 'true', 'boolean', 'AcademicDirector', 'true',
   null, 'Raise the intake task that reviews whether a Founder role should move to a paid hire (D90 control 6).'),

  -- Capacity triggers (D108). The measures come from B to K; A stores and evaluates them.
  ('capacity.support_students_per_officer', '300', 'integer', 'AcademicDirector', '300',
   '{"min": 1, "max": 1000}', 'Enrolled students per Support officer before a second holder is considered (D108).'),
  ('capacity.support_overdue_ticket_percent', '10', 'percent', 'AcademicDirector', '10',
   '{"min": 1, "max": 100}', 'Share of Support tickets older than the service level that triggers a review (D108).'),
  ('capacity.support_ticket_overdue_working_days', '3', 'integer', 'AcademicDirector', '3',
   '{"min": 1, "max": 30}', 'Age at which a Support ticket counts as overdue (D108).'),
  ('capacity.admission_applications_per_window', '400', 'integer', 'AcademicDirector', '400',
   '{"min": 1, "max": 5000}', 'Applications in one decision window per Admission Officer (D108).'),
  ('capacity.examination_sittings_per_intake', '150', 'integer', 'AcademicDirector', '150',
   '{"min": 1, "max": 2000}', 'CBT sittings in one intake per Examination Officer (D108).'),
  ('capacity.moderator_remarks_per_window', '25', 'integer', 'AcademicDirector', '25',
   '{"min": 1, "max": 500}', 'Sampled re-marks per Associate Moderator per window (D108, D106).'),
  ('capacity.programme_lead_families', '12', 'integer', 'AcademicDirector', '12',
   '{"min": 1, "max": 33}', 'Families with an active run per Programme Lead before the Domain is split (D108, D69).'),
  ('capacity.curriculum_courses_per_quarter', '40', 'integer', 'AcademicDirector', '40',
   '{"min": 1, "max": 500}', 'Courses waiting for review in a quarter before a second Quality Lead is considered (D108).'),
  ('capacity.registrar_late_document_percent', '5', 'percent', 'AcademicDirector', '5',
   '{"min": 1, "max": 100}', 'Share of document requests answered later than the service level (D108).'),
  ('capacity.registrar_document_service_working_days', '2', 'integer', 'AcademicDirector', '2',
   '{"min": 1, "max": 20}', 'Service level for answering a document request (D108).'),
  ('capacity.system_admin_p1_response_minutes', '15', 'minutes', 'AcademicDirector', '15',
   '{"min": 1, "max": 240}', 'Response time for a P1 incident before a second on-call engineer is considered (D108).'),

  -- Audit (A9, D90 control 4)
  ('audit.monthly_extract_day', '1', 'integer', 'FinanceOfficer', '1',
   '{"min": 1, "max": 28}', 'Day of the month the platform audit extract is produced (D90 control 4).')
on conflict (key) do nothing;

-- Defaults are readable by any signed-in user; only the owner role writes (RLS + set_setting).
