-- ============================================================================
-- ISOA migration and seed verifier
-- Run the whole file in the Supabase SQL Editor (as the database owner).
-- It changes nothing: it only reads the catalog and the CLI history table.
--
-- It answers three questions:
--   1. Which of the 89 migrations in the repository are recorded as applied?
--   2. If the history table is empty (SQL pasted by hand), do the objects exist anyway?
--   3. Did the seed data run? `supabase db push` never runs seeds, `supabase db reset` does.
--
-- Every row comes back with a status:
--   ok        present and correct
--   MISSING   expected, not found
--   MISMATCH  found, but the count or shape is wrong
--   EXTRA     recorded in the history, not in this repository
--   SKIP      cannot be checked (prerequisite missing)
-- ============================================================================

drop table if exists _expected, _applied, _objects, _seed, _seed_actual;

-- 1. What the repository contains, in order -----------------------------------
create temp table _expected (version text primary key, name text not null, grp text not null);
insert into _expected (version, name, grp) values
  ('20261220100000', 'core_schemas_enums', 'A-F'),
  ('20261220100100', 'core_role_types_org_units', 'A-F'),
  ('20261220100200', 'core_profiles_role_assignments', 'A-F'),
  ('20261220100300', 'audit_log', 'A-F'),
  ('20261220100400', 'core_settings', 'A-F'),
  ('20261220100500', 'core_scope_functions', 'A-F'),
  ('20261220100600', 'core_identity_factors', 'A-F'),
  ('20261220100700', 'core_outbox_tasks', 'A-F'),
  ('20261220100800', 'core_panels_delegations', 'A-F'),
  ('20261220100900', 'core_backups_acting_capacity', 'A-F'),
  ('20261220101000', 'ops_jobs', 'A-F'),
  ('20261220101100', 'core_rls', 'A-F'),
  ('20261220120000', 'catalogue_schema_enums', 'A-F'),
  ('20261220120100', 'catalogue_structure', 'A-F'),
  ('20261220120200', 'catalogue_intakes_runs', 'A-F'),
  ('20261220120300', 'catalogue_plan_validator', 'A-F'),
  ('20261220120400', 'catalogue_capacity', 'A-F'),
  ('20261220120500', 'catalogue_runlist_consolidation', 'A-F'),
  ('20261220120600', 'catalogue_activation_calendar', 'A-F'),
  ('20261220120700', 'catalogue_engagement', 'A-F'),
  ('20261220120800', 'catalogue_rls', 'A-F'),
  ('20261220130000', 'admissions_schema_enums', 'A-F'),
  ('20261220130100', 'admissions_tables', 'A-F'),
  ('20261220130200', 'admissions_flow', 'A-F'),
  ('20261220130300', 'admissions_enrolment', 'A-F'),
  ('20261220130400', 'admissions_direct_entry', 'A-F'),
  ('20261220130500', 'admissions_funnel', 'A-F'),
  ('20261220130600', 'admissions_sponsors', 'A-F'),
  ('20261220130700', 'admissions_student_requests', 'A-F'),
  ('20261220130800', 'admissions_rls', 'A-F'),
  ('20261220140000', 'learning_schema_enums', 'A-F'),
  ('20261220140100', 'learning_authoring', 'A-F'),
  ('20261220140200', 'learning_workflow', 'A-F'),
  ('20261220140300', 'learning_commissions_pool', 'A-F'),
  ('20261220140400', 'learning_staffing', 'A-F'),
  ('20261220140500', 'learning_delivery', 'A-F'),
  ('20261220140600', 'learning_community', 'A-F'),
  ('20261220140700', 'learning_content_ops', 'A-F'),
  ('20261220140800', 'learning_rls', 'A-F'),
  ('20261220150000', 'assessment_schema_enums', 'A-F'),
  ('20261220150100', 'assessment_bank', 'A-F'),
  ('20261220150200', 'assessment_engine', 'A-F'),
  ('20261220150300', 'assessment_projects', 'A-F'),
  ('20261220150400', 'assessment_marking', 'A-F'),
  ('20261220150500', 'assessment_results', 'A-F'),
  ('20261220150600', 'assessment_claims', 'A-F'),
  ('20261220150700', 'assessment_sittings', 'A-F'),
  ('20261220150800', 'assessment_cases', 'A-F'),
  ('20261220150900', 'assessment_evaluations', 'A-F'),
  ('20261220151000', 'assessment_jobs', 'A-F'),
  ('20261220151100', 'assessment_rls', 'A-F'),
  ('20261220160000', 'finance_schema_enums', 'A-F'),
  ('20261220160100', 'finance_fee_schedule', 'A-F'),
  ('20261220160200', 'finance_invoices_payments', 'A-F'),
  ('20261220160300', 'finance_refunds_credits', 'A-F'),
  ('20261220160400', 'finance_scholarships_promotions', 'A-F'),
  ('20261220160500', 'finance_pay_payouts', 'A-F'),
  ('20261220160600', 'finance_costs_margin', 'A-F'),
  ('20261220160700', 'finance_jobs', 'A-F'),
  ('20261220160800', 'finance_rls', 'A-F'),
  ('20261220170000', 'credentials_schema_enums', 'A-F'),
  ('20261220170100', 'credentials_vault_templates', 'A-F'),
  ('20261220170200', 'credentials_marks_documents', 'A-F'),
  ('20261220170300', 'credentials_signing', 'A-F'),
  ('20261220170400', 'credentials_clearance', 'A-F'),
  ('20261220170500', 'credentials_credentials', 'A-F'),
  ('20261220170600', 'credentials_library', 'A-F'),
  ('20261220170700', 'credentials_badges_portfolio', 'A-F'),
  ('20261220170800', 'credentials_jobs', 'A-F'),
  ('20261220170900', 'credentials_rls', 'A-F'),
  ('20261220180000', 'engage_schema_enums', 'A-F'),
  ('20261220180100', 'engage_messages', 'A-F'),
  ('20261220180200', 'engage_newsletters', 'A-F'),
  ('20261220180300', 'engage_employers', 'A-F'),
  ('20261220180400', 'engage_alumni', 'A-F'),
  ('20261220180500', 'engage_referrals', 'A-F'),
  ('20261220180600', 'engage_ceremonies_comms', 'A-F'),
  ('20261220180700', 'engage_reports_governance', 'A-F'),
  ('20261220180800', 'engage_jobs', 'A-F'),
  ('20261220180900', 'engage_rls', 'A-F'),
  ('20261221090000', 'platform_schema', 'J'),
  ('20261221091000', 'platform_public_pages', 'J'),
  ('20261221092000', 'platform_exam_client', 'J'),
  ('20261221100000', 'ops_gates_legal_consent', 'K'),
  ('20261221101000', 'ops_privacy_and_resilience', 'K'),
  ('20261221102000', 'api_schema', 'K'),
  ('20261221103000', 'audit_rls_hardening', 'K'),
  ('20261221104000', 'ops_release_windows', 'K'),
  ('20261221105000', 'api_export_person', 'K');

-- 2. What this database says it has applied -----------------------------------
create temp table _applied (version text, name text);
do $$
begin
  if to_regclass('supabase_migrations.schema_migrations') is not null then
    execute 'insert into _applied select version::text, name::text from supabase_migrations.schema_migrations';
  end if;
end $$;

-- 3. Do the objects exist, whatever the history says --------------------------
create temp table _objects (item text, ok boolean, note text);
insert into _objects (item, ok, note) values
  ('schema core',        to_regclass('core.profiles') is not null, 'group A'),
  ('schema catalogue',   to_regclass('catalogue.programmes') is not null, 'group B'),
  ('schema admissions',  to_regclass('admissions.applications') is not null, 'group C'),
  ('schema learning',    to_regclass('learning.modules') is not null, 'group D'),
  ('schema assessment',  to_regclass('assessment.assessments') is not null, 'group E'),
  ('schema finance',     to_regclass('finance.invoices') is not null, 'group F'),
  ('schema credentials', to_regclass('credentials.documents') is not null, 'group G'),
  ('schema engage',      to_regclass('engage.messages') is not null, 'group H'),
  ('schema platform',    to_regclass('platform.nav_items') is not null, 'group J'),
  ('schema audit',       to_regclass('audit.log_2026_12') is not null, 'group A, partitioned'),
  ('schema ops',         to_regclass('ops.gates') is not null, 'group K'),
  ('schema api',         exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'api' and p.proname = 'v1_status'), 'group K'),
  ('table ops.gates',                  to_regclass('ops.gates') is not null, 'K gates'),
  ('table ops.legal_documents',        to_regclass('ops.legal_documents') is not null, 'K legal'),
  ('table ops.legal_versions',         to_regclass('ops.legal_versions') is not null, 'K legal'),
  ('table ops.legal_acceptances',      to_regclass('ops.legal_acceptances') is not null, 'K legal'),
  ('table ops.consent_events',         to_regclass('ops.consent_events') is not null, 'K consent'),
  ('table ops.consent_wording',        to_regclass('ops.consent_wording') is not null, 'K consent'),
  ('table ops.processing_register',    to_regclass('ops.processing_register') is not null, 'K privacy'),
  ('table ops.transfer_register',      to_regclass('ops.transfer_register') is not null, 'K privacy'),
  ('table ops.dpia_register',          to_regclass('ops.dpia_register') is not null, 'K privacy'),
  ('table ops.rights_cases',           to_regclass('ops.rights_cases') is not null, 'K rights'),
  ('table ops.retention_rules',        to_regclass('ops.retention_rules') is not null, 'K retention'),
  ('table ops.deletion_log',           to_regclass('ops.deletion_log') is not null, 'K retention'),
  ('table ops.legal_holds',            to_regclass('ops.legal_holds') is not null, 'K retention'),
  ('table ops.breaches',               to_regclass('ops.breaches') is not null, 'K breach'),
  ('table ops.incidents',              to_regclass('ops.incidents') is not null, 'K incidents'),
  ('table ops.backup_runs',            to_regclass('ops.backup_runs') is not null, 'K backups'),
  ('table ops.restore_drills',         to_regclass('ops.restore_drills') is not null, 'K backups'),
  ('table ops.alert_rules',            to_regclass('ops.alert_rules') is not null, 'K monitoring'),
  ('table ops.export_registry',        to_regclass('ops.export_registry') is not null, 'K export'),
  ('table ops.release_windows',        to_regclass('ops.release_windows') is not null, 'K release'),
  ('view ops.v_rights_due',            to_regclass('ops.v_rights_due') is not null, 'K rights'),
  ('view ops.v_breaches_due',          to_regclass('ops.v_breaches_due') is not null, 'K breach'),
  ('view ops.v_incidents_due',         to_regclass('ops.v_incidents_due') is not null, 'K incidents'),
  ('view ops.v_registers_due',         to_regclass('ops.v_registers_due') is not null, 'K registers'),
  ('function ops.request_gate',        exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'ops' and p.proname = 'request_gate'), 'K gates'),
  ('function ops.approve_gate',        exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'ops' and p.proname = 'approve_gate'), 'K gates'),
  ('function ops.applications_open',   exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'ops' and p.proname = 'applications_open'), 'K gates'),
  ('function ops.pending_legal',       exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'ops' and p.proname = 'pending_legal'), 'K legal'),
  ('function ops.record_consent',      exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'ops' and p.proname = 'record_consent'), 'K consent'),
  ('function ops.open_rights_case',    exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'ops' and p.proname = 'open_rights_case'), 'K rights'),
  ('function ops.retention_sweep',     exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'ops' and p.proname = 'retention_sweep'), 'K retention'),
  ('function ops.record_restore_drill',exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'ops' and p.proname = 'record_restore_drill'), 'K backups'),
  ('function ops.release_freeze_reason',exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'ops' and p.proname = 'release_freeze_reason'), 'K release'),
  ('function api.export_person',       exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'api' and p.proname = 'export_person'), 'K export');

-- 4. Did the seed data run? ---------------------------------------------------
create temp table _seed_actual (tbl text, expected bigint, actual bigint);
do $$
declare
  r record;
  v bigint;
begin
  for r in
    select * from (values
      ('ops.gates', 14::bigint),
      ('ops.legal_documents', 7::bigint),
      ('ops.legal_versions', 7::bigint),
      ('ops.consent_wording', 10::bigint),
      ('ops.processing_register', 8::bigint),
      ('ops.transfer_register', 8::bigint),
      ('ops.dpia_register', 4::bigint),
      ('ops.retention_rules', 5::bigint),
      ('ops.alert_rules', 14::bigint),
      ('ops.export_registry', 62::bigint),
      ('platform.nav_items', 1::bigint)
    ) as t (tbl, n)
  loop
    if to_regclass(r.tbl) is null then
      insert into _seed_actual values (r.tbl, r.n, null);
    elsif r.tbl = 'platform.nav_items' then
      execute 'select count(*) from platform.nav_items where route in (''/ops'', ''/privacy'', ''/legal'')' into v;
      insert into _seed_actual values (r.tbl, r.n, v);
    else
      execute format('select count(*) from %s', r.tbl) into v;
      insert into _seed_actual values (r.tbl, r.n, v);
    end if;
  end loop;
end $$;

-- 5. The report ---------------------------------------------------------------
select area, item, status, note
  from (
    select '1 history' as area,
           e.version || '  ' || e.name as item,
           case when a.version is null then 'MISSING' else 'ok' end as status,
           'group ' || e.grp as note
      from _expected e
      left join _applied a on a.version = e.version

    union all

    select '1 history',
           a.version || '  ' || coalesce(a.name, ''),
           'EXTRA',
           'applied here, not in this repository'
      from _applied a
     where not exists (select 1 from _expected e where e.version = a.version)

    union all

    select '2 objects' as area, o.item, case when o.ok then 'ok' else 'MISSING' end, o.note
      from _objects o

    union all

    select '3 seeds' as area, s.tbl,
           case
             when s.actual is null then 'SKIP'
             when s.actual = 0 then 'MISSING'
             when s.actual < s.expected then 'MISMATCH'
             else 'ok'
           end,
           coalesce(s.actual::text, 'no table') || ' of ' || s.expected::text || ' rows'
      from _seed_actual s
  ) report
 order by
   case status when 'MISSING' then 1 when 'MISMATCH' then 2 when 'SKIP' then 3 when 'EXTRA' then 4 else 5 end,
   area, item;
