-- A1: Row Level Security on every table, default deny (Pack S3). Policies call A's scope
-- functions; no role name in the browser is an authority.

alter table core.profiles enable row level security;
alter table core.role_assignments enable row level security;
alter table core.role_backups enable row level security;
alter table core.on_call_rota enable row level security;
alter table core.capacity_triggers enable row level security;
alter table core.capacity_snapshots enable row level security;
alter table core.settings enable row level security;
alter table core.settings_history enable row level security;
alter table core.student_security enable row level security;
alter table core.trusted_devices enable row level security;
alter table core.active_sessions enable row level security;
alter table core.factor_resets enable row level security;
alter table core.panels enable row level security;
alter table core.panel_members enable row level security;
alter table core.recusals enable row level security;
alter table core.delegations enable row level security;
alter table core.decision_types enable row level security;
alter table core.outbox enable row level security;
alter table core.dead_letters enable row level security;
alter table core.entity_scopes enable row level security;
alter table core.org_units enable row level security;
alter table core.role_types enable row level security;
alter table audit.log_table enable row level security;
alter table ops.tasks enable row level security;
alter table ops.jobs enable row level security;
alter table ops.job_runs enable row level security;

-- Reference data every signed-in user may read.
create policy role_types_read on core.role_types for select to authenticated using (true);
create policy org_units_read on core.org_units for select to authenticated using (true);
create policy decision_types_read on core.decision_types for select to authenticated using (true);

-- Profiles: your own row; the Super Admin, Support and the Registrar see accounts.
create policy profiles_self on core.profiles for select to authenticated
  using (user_id = core.current_actor());
create policy profiles_staff_read on core.profiles for select to authenticated
  using (core.has_any_role(array['SuperAdmin', 'Support', 'Registrar']::core.role_type[]));

-- Role assignments: your own; the Super Admin and the Academic Director see all.
create policy role_assignments_self on core.role_assignments for select to authenticated
  using (user_id = core.current_actor());
create policy role_assignments_admin on core.role_assignments for select to authenticated
  using (core.has_any_role(array['SuperAdmin', 'AcademicDirector']::core.role_type[]));

create policy role_backups_admin on core.role_backups for select to authenticated
  using (core.has_any_role(array['SuperAdmin', 'AcademicDirector']::core.role_type[]));

create policy on_call_read on core.on_call_rota for select to authenticated
  using (core.has_any_role(array['SuperAdmin', 'SystemAdmin']::core.role_type[]));

create policy capacity_triggers_read on core.capacity_triggers for select to authenticated
  using (core.has_any_role(array['SuperAdmin', 'AcademicDirector', 'FinanceOfficer', 'Registrar']::core.role_type[]));

create policy capacity_snapshots_read on core.capacity_snapshots for select to authenticated
  using (core.has_any_role(array['SuperAdmin', 'AcademicDirector', 'FinanceOfficer', 'Registrar']::core.role_type[]));

-- Settings are configuration: readable by every signed-in user, writable only through set_setting.
create policy settings_read on core.settings for select to authenticated using (true);
create policy settings_history_read on core.settings_history for select to authenticated
  using (core.has_role('SuperAdmin') or core.has_role('DataProtectionOfficer'));

-- Student security: your own; Support for identity-checked recovery.
create policy student_security_self on core.student_security for select to authenticated
  using (user_id = core.current_actor());
create policy student_security_support on core.student_security for select to authenticated
  using (core.has_any_role(array['Support', 'SuperAdmin']::core.role_type[]));

create policy trusted_devices_self on core.trusted_devices for select to authenticated
  using (user_id = core.current_actor());
create policy trusted_devices_self_delete on core.trusted_devices for delete to authenticated
  using (user_id = core.current_actor());

create policy active_sessions_self on core.active_sessions for select to authenticated
  using (user_id = core.current_actor());
create policy active_sessions_support on core.active_sessions for select to authenticated
  using (core.has_any_role(array['Support', 'SuperAdmin']::core.role_type[]));

create policy factor_resets_read on core.factor_resets for select to authenticated
  using (subject_user = core.current_actor()
         or requested_by = core.current_actor()
         or core.has_any_role(array['Support', 'SuperAdmin', 'ExaminationOfficer']::core.role_type[]));

-- Panels: members, the Academic Director and the Super Admin.
create policy panels_read on core.panels for select to authenticated
  using (core.has_any_role(array['AcademicDirector', 'SuperAdmin']::core.role_type[])
         or core.is_panel_member(core.panels.id));
create policy panel_members_read on core.panel_members for select to authenticated
  using (core.has_any_role(array['AcademicDirector', 'SuperAdmin']::core.role_type[])
         or core.is_panel_member(core.panel_members.panel_id));
create policy recusals_read on core.recusals for select to authenticated
  using (user_id = core.current_actor()
         or core.has_any_role(array['AcademicDirector', 'SuperAdmin']::core.role_type[]));
create policy delegations_read on core.delegations for select to authenticated
  using (from_user = core.current_actor() or to_user = core.current_actor()
         or core.has_any_role(array['AcademicDirector', 'SuperAdmin']::core.role_type[]));

-- Events and operational records.
create policy outbox_admin on core.outbox for select to authenticated
  using (core.has_any_role(array['SuperAdmin', 'SystemAdmin']::core.role_type[]));
create policy dead_letters_admin on core.dead_letters for select to authenticated
  using (core.has_any_role(array['SuperAdmin', 'SystemAdmin']::core.role_type[]));
create policy entity_scopes_read on core.entity_scopes for select to authenticated using (true);

create policy tasks_owner on ops.tasks for select to authenticated
  using (core.has_role(owner_role) or core.has_role('SuperAdmin'));
create policy jobs_read on ops.jobs for select to authenticated
  using (core.has_any_role(array['SuperAdmin', 'SystemAdmin']::core.role_type[]));
create policy job_runs_read on ops.job_runs for select to authenticated
  using (core.has_any_role(array['SuperAdmin', 'SystemAdmin']::core.role_type[]));

-- Audit: the Super Admin, the Finance Officer and the DPO read (Master Prompt 5.9).
create policy audit_read on audit.log_table for select to authenticated
  using (core.has_any_role(array['SuperAdmin', 'FinanceOfficer', 'DataProtectionOfficer']::core.role_type[]));

-- No table is written straight from the browser: writes go through the functions above.
revoke insert, update, delete on all tables in schema core from authenticated, anon;
revoke insert, update, delete on all tables in schema ops from authenticated, anon;
revoke all on all tables in schema audit from authenticated, anon;
grant select on all tables in schema core to authenticated;
grant select on all tables in schema ops to authenticated;
grant select on all tables in schema audit to authenticated;
grant insert, delete on core.trusted_devices to authenticated;

grant usage on schema core, audit, ops to authenticated, anon, service_role;
grant execute on all functions in schema core to authenticated, service_role;
grant execute on all functions in schema audit to authenticated, service_role;
grant execute on all functions in schema ops to authenticated, service_role;

-- The service role is used only by the bootstrap command and the job runner.
grant all on all tables in schema core, ops, audit to service_role;
grant all on all sequences in schema core, ops, audit to service_role;
