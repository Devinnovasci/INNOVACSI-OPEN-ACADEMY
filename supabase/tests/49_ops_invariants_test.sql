-- K acceptance, as invariants: RLS on every table, a fixed search path on every definer
-- function, an export registry row for every table that holds a person, and retention rules that
-- point at real columns (K §4, §12, §15; S2, S3).
begin;

select plan(11);

-- ---------------------------------------------------------------- RLS everywhere
select is(
  (select count(*)::int
     from pg_tables t
    where t.schemaname in ('core', 'catalogue', 'admissions', 'learning', 'assessment',
                           'finance', 'credentials', 'engage', 'platform', 'ops', 'audit', 'api')
      and not exists (
        select 1 from pg_class c
          join pg_namespace n on n.oid = c.relnamespace
         where n.nspname = t.schemaname and c.relname = t.tablename and c.relrowsecurity)),
  0, 'K-INVARIANT: every table has row level security');

-- ---------------------------------------------------------------- fixed search path
select is(
  (select count(*)::int
     from pg_proc p
     join pg_namespace n on n.oid = p.pronamespace
    where n.nspname in ('core', 'catalogue', 'admissions', 'learning', 'assessment',
                        'finance', 'credentials', 'engage', 'platform', 'ops', 'api')
      and p.prosecdef
      and not exists (select 1 from unnest(coalesce(p.proconfig, array[]::text[])) c
                       where c like 'search_path=%')),
  0, 'K-INVARIANT: no security definer function lacks a fixed search path');

-- ---------------------------------------------------------------- the exposed schema holds no table
select is(
  (select count(*)::int from pg_tables where schemaname = 'api'),
  0, 'K-INVARIANT: the api schema holds functions only');

-- ---------------------------------------------------------------- export registry covers every person
select is(
  (select count(*)::int
     from information_schema.columns c
     join information_schema.tables t
       on t.table_schema = c.table_schema and t.table_name = c.table_name and t.table_type = 'BASE TABLE'
    where c.table_schema in ('core', 'catalogue', 'admissions', 'learning', 'assessment',
                             'finance', 'credentials', 'engage', 'platform', 'ops')
      and c.column_name in ('person', 'person_id', 'student_id', 'user_id', 'subject_user')
      and not exists (
        select 1 from ops.export_registry r
         where r.schema_name = c.table_schema and r.table_name = c.table_name)),
  0, 'K-INVARIANT: every table that holds a person is in the export registry');

select is(
  (select count(*)::int from ops.export_registry) >= 50,
  true, 'K-INVARIANT: the export registry is populated');

-- ---------------------------------------------------------------- retention rules point at real columns
select is(
  (select count(*)::int
     from ops.retention_rules r
    where not exists (
      select 1 from information_schema.columns c
       where c.table_schema = r.schema_name and c.table_name = r.table_name
         and c.column_name = r.date_column)),
  0, 'K-INVARIANT: every retention rule names a real date column');

select is(
  (select count(*)::int from ops.retention_rules where period_months <= 0),
  0, 'K-INVARIANT: every retention period is positive');

-- ---------------------------------------------------------------- registers and alerts are owned
select is(
  (select count(*)::int
     from ops.processing_register where owner_role is null or review_on is null),
  0, 'K-INVARIANT: every processing row has an owner and a review date');

select is(
  (select count(*)::int
     from ops.transfer_register where owner_role is null or review_on is null or country is null),
  0, 'K-INVARIANT: every transfer row has an owner, a country and a review date');

select is(
  (select count(*)::int from ops.alert_rules where owner_role is null),
  0, 'K-INVARIANT: every alert has an owner role');

select is(
  (select count(*)
     from ops.export_registry r
    where not exists (
      select 1 from information_schema.columns c
       where c.table_schema = r.schema_name
         and c.table_name = r.table_name
         and c.column_name = r.person_column)),
  0::bigint,
  'K-INVARIANT: every export row names a real person column');

select * from finish();
rollback;
