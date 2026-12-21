-- C: Row Level Security on every admissions table, default deny (Pack S3).
-- An applicant sees only their own application; a sponsor sees only its own account and nominees.

alter table admissions.persons enable row level security;
alter table admissions.leads enable row level security;
alter table admissions.lead_events enable row level security;
alter table admissions.webinars enable row level security;
alter table admissions.interest_list enable row level security;
alter table admissions.readiness_results enable row level security;
alter table admissions.applications enable row level security;
alter table admissions.application_documents enable row level security;
alter table admissions.verification_results enable row level security;
alter table admissions.direct_entry_signoffs enable row level security;
alter table admissions.offers enable row level security;
alter table admissions.level_payments enable row level security;
alter table admissions.number_sequences enable row level security;
alter table admissions.enrolments enable row level security;
alter table admissions.waitlist enable row level security;
alter table admissions.country_controls enable row level security;
alter table admissions.sponsor_accounts enable row level security;
alter table admissions.sponsor_seats enable row level security;
alter table admissions.sponsor_nominations enable row level security;
alter table admissions.family_change_requests enable row level security;
alter table admissions.leave_records enable row level security;
alter table admissions.readmissions enable row level security;
alter table admissions.appeals enable row level security;
alter table admissions.proof_requests enable row level security;
alter table admissions.reminders enable row level security;

grant usage on schema admissions to authenticated, anon;
grant select on all tables in schema admissions to authenticated;
grant select on admissions.v_funnel, admissions.v_queue to authenticated;

-- The admission team works the queue; the Academic Director and Super Admin see everything.
drop policy if exists applications_staff on admissions.applications;
create policy applications_staff on admissions.applications for select to authenticated
  using (core.has_any_role(array['AdmissionOfficer', 'Registrar', 'AcademicDirector', 'FinanceOfficer',
                                 'Support', 'SuperAdmin']::core.role_type[]));

drop policy if exists applications_self on admissions.applications;
create policy applications_self on admissions.applications for select to authenticated
  using (user_id = core.current_actor());

drop policy if exists documents_staff on admissions.application_documents;
create policy documents_staff on admissions.application_documents for select to authenticated
  using (core.has_any_role(array['AdmissionOfficer', 'Registrar', 'AcademicDirector', 'Support', 'SuperAdmin']::core.role_type[]));

drop policy if exists documents_self on admissions.application_documents;
create policy documents_self on admissions.application_documents for select to authenticated
  using (exists (
    select 1 from admissions.applications a
    where a.id = admissions.application_documents.application_id and a.user_id = core.current_actor()
  ));

drop policy if exists verification_staff on admissions.verification_results;
create policy verification_staff on admissions.verification_results for select to authenticated
  using (core.has_any_role(array['AdmissionOfficer', 'Registrar', 'AcademicDirector', 'SuperAdmin']::core.role_type[]));

drop policy if exists signoffs_read on admissions.direct_entry_signoffs;
create policy signoffs_read on admissions.direct_entry_signoffs for select to authenticated
  using (core.has_any_role(array['AdmissionOfficer', 'Registrar', 'AcademicDirector', 'ProgrammeLead', 'SuperAdmin']::core.role_type[]));

drop policy if exists offers_self on admissions.offers;
create policy offers_self on admissions.offers for select to authenticated
  using (exists (
    select 1 from admissions.applications a
    where a.id = admissions.offers.application_id and a.user_id = core.current_actor()
  ));

drop policy if exists offers_staff on admissions.offers;
create policy offers_staff on admissions.offers for select to authenticated
  using (core.has_any_role(array['AdmissionOfficer', 'Registrar', 'FinanceOfficer', 'Support', 'SuperAdmin']::core.role_type[]));

drop policy if exists payments_staff on admissions.level_payments;
create policy payments_staff on admissions.level_payments for select to authenticated
  using (core.has_any_role(array['AdmissionOfficer', 'Registrar', 'FinanceOfficer', 'SuperAdmin']::core.role_type[]));

drop policy if exists payments_self on admissions.level_payments;
create policy payments_self on admissions.level_payments for select to authenticated
  using (exists (
    select 1 from admissions.applications a
    where a.id = admissions.level_payments.application_id and a.user_id = core.current_actor()
  ));

drop policy if exists sequences_staff on admissions.number_sequences;
create policy sequences_staff on admissions.number_sequences for select to authenticated
  using (core.has_any_role(array['AdmissionOfficer', 'Registrar', 'SuperAdmin']::core.role_type[]));

drop policy if exists enrolments_staff on admissions.enrolments;
create policy enrolments_staff on admissions.enrolments for select to authenticated
  using (core.has_any_role(array['AdmissionOfficer', 'Registrar', 'AcademicDirector', 'FinanceOfficer',
                                 'ProgrammeLead', 'Support', 'SuperAdmin']::core.role_type[]));

drop policy if exists enrolments_self on admissions.enrolments;
create policy enrolments_self on admissions.enrolments for select to authenticated
  using (exists (
    select 1 from admissions.persons p
    where p.student_id = admissions.enrolments.person_id and p.user_id = core.current_actor()
  ));

drop policy if exists waitlist_staff on admissions.waitlist;
create policy waitlist_staff on admissions.waitlist for select to authenticated
  using (core.has_any_role(array['AdmissionOfficer', 'Registrar', 'SuperAdmin']::core.role_type[]));

drop policy if exists waitlist_self on admissions.waitlist;
create policy waitlist_self on admissions.waitlist for select to authenticated
  using (exists (
    select 1 from admissions.applications a
    where a.id = admissions.waitlist.application_id and a.user_id = core.current_actor()
  ));

drop policy if exists country_controls_staff on admissions.country_controls;
create policy country_controls_staff on admissions.country_controls for select to authenticated
  using (core.has_any_role(array['FinanceOfficer', 'AdmissionOfficer', 'AcademicDirector', 'SuperAdmin']::core.role_type[]));

drop policy if exists persons_self on admissions.persons;
create policy persons_self on admissions.persons for select to authenticated
  using (user_id = core.current_actor());

drop policy if exists persons_staff on admissions.persons;
create policy persons_staff on admissions.persons for select to authenticated
  using (core.has_any_role(array['AdmissionOfficer', 'Registrar', 'AcademicDirector', 'FinanceOfficer',
                                 'Support', 'SuperAdmin']::core.role_type[]));

-- The funnel is the Admission Officer's, the Alumni and Communications Officer's and the Academic Director's.
drop policy if exists leads_staff on admissions.leads;
create policy leads_staff on admissions.leads for select to authenticated
  using (core.has_any_role(array['AdmissionOfficer', 'AlumniCommsOfficer', 'AcademicDirector', 'Registrar', 'SuperAdmin']::core.role_type[]));

drop policy if exists lead_events_staff on admissions.lead_events;
create policy lead_events_staff on admissions.lead_events for select to authenticated
  using (core.has_any_role(array['AdmissionOfficer', 'AlumniCommsOfficer', 'AcademicDirector', 'Registrar', 'SuperAdmin']::core.role_type[]));

drop policy if exists webinars_read on admissions.webinars;
create policy webinars_read on admissions.webinars for select to authenticated using (true);

drop policy if exists interest_staff on admissions.interest_list;
create policy interest_staff on admissions.interest_list for select to authenticated
  using (core.has_any_role(array['AdmissionOfficer', 'AlumniCommsOfficer', 'Registrar', 'SuperAdmin']::core.role_type[]));

drop policy if exists readiness_self on admissions.readiness_results;
create policy readiness_self on admissions.readiness_results for select to authenticated
  using (exists (
    select 1 from admissions.applications a
    where a.id = admissions.readiness_results.application_id and a.user_id = core.current_actor()
  ));

drop policy if exists readiness_staff on admissions.readiness_results;
create policy readiness_staff on admissions.readiness_results for select to authenticated
  using (core.has_any_role(array['AdmissionOfficer', 'Support', 'SystemAdmin', 'SuperAdmin']::core.role_type[]));

drop policy if exists sponsors_staff on admissions.sponsor_accounts;
create policy sponsors_staff on admissions.sponsor_accounts for select to authenticated
  using (core.has_any_role(array['AdmissionOfficer', 'FinanceOfficer', 'Registrar', 'SuperAdmin']::core.role_type[]));

drop policy if exists sponsors_self on admissions.sponsor_accounts;
create policy sponsors_self on admissions.sponsor_accounts for select to authenticated
  using (contact_user = core.current_actor());

drop policy if exists sponsor_seats_staff on admissions.sponsor_seats;
create policy sponsor_seats_staff on admissions.sponsor_seats for select to authenticated
  using (core.has_any_role(array['AdmissionOfficer', 'FinanceOfficer', 'Registrar', 'SuperAdmin']::core.role_type[]));

drop policy if exists sponsor_seats_self on admissions.sponsor_seats;
create policy sponsor_seats_self on admissions.sponsor_seats for select to authenticated
  using (exists (
    select 1 from admissions.sponsor_accounts s
    where s.id = admissions.sponsor_seats.sponsor_id and s.contact_user = core.current_actor()
  ));

drop policy if exists nominations_staff on admissions.sponsor_nominations;
create policy nominations_staff on admissions.sponsor_nominations for select to authenticated
  using (core.has_any_role(array['AdmissionOfficer', 'FinanceOfficer', 'Registrar', 'SuperAdmin']::core.role_type[]));

drop policy if exists nominations_self on admissions.sponsor_nominations;
create policy nominations_self on admissions.sponsor_nominations for select to authenticated
  using (exists (
    select 1 from admissions.sponsor_accounts s
    where s.id = admissions.sponsor_nominations.sponsor_id and s.contact_user = core.current_actor()
  ));

drop policy if exists changes_staff on admissions.family_change_requests;
create policy changes_staff on admissions.family_change_requests for select to authenticated
  using (core.has_any_role(array['AdmissionOfficer', 'Registrar', 'AcademicDirector', 'ProgrammeLead', 'SuperAdmin']::core.role_type[]));

drop policy if exists changes_self on admissions.family_change_requests;
create policy changes_self on admissions.family_change_requests for select to authenticated
  using (student = core.current_actor());

drop policy if exists leave_staff on admissions.leave_records;
create policy leave_staff on admissions.leave_records for select to authenticated
  using (core.has_any_role(array['Registrar', 'ProgrammeLead', 'AcademicDirector', 'Support', 'SuperAdmin']::core.role_type[]));

drop policy if exists leave_self on admissions.leave_records;
create policy leave_self on admissions.leave_records for select to authenticated
  using (student = core.current_actor());

drop policy if exists readmissions_staff on admissions.readmissions;
create policy readmissions_staff on admissions.readmissions for select to authenticated
  using (core.has_any_role(array['AdmissionOfficer', 'Registrar', 'AcademicDirector', 'SuperAdmin']::core.role_type[]));

drop policy if exists appeals_staff on admissions.appeals;
create policy appeals_staff on admissions.appeals for select to authenticated
  using (core.has_any_role(array['AcademicDirector', 'Registrar', 'AdmissionOfficer', 'SuperAdmin']::core.role_type[]));

drop policy if exists appeals_self on admissions.appeals;
create policy appeals_self on admissions.appeals for select to authenticated
  using (exists (
    select 1 from admissions.applications a
    where a.id = admissions.appeals.application_id and a.user_id = core.current_actor()
  ));

drop policy if exists proofs_staff on admissions.proof_requests;
create policy proofs_staff on admissions.proof_requests for select to authenticated
  using (core.has_any_role(array['Registrar', 'Support', 'SuperAdmin']::core.role_type[]));

drop policy if exists proofs_self on admissions.proof_requests;
create policy proofs_self on admissions.proof_requests for select to authenticated
  using (student = core.current_actor());

drop policy if exists reminders_staff on admissions.reminders;
create policy reminders_staff on admissions.reminders for select to authenticated
  using (core.has_any_role(array['AdmissionOfficer', 'AlumniCommsOfficer', 'AcademicDirector', 'SuperAdmin']::core.role_type[]));

grant execute on all functions in schema admissions to authenticated, anon;

-- A view runs as its owner unless it is told otherwise; both of these must obey the caller's policies.
alter view admissions.v_funnel set (security_invoker = true);
alter view admissions.v_queue set (security_invoker = true);
