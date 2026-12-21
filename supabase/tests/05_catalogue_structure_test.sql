-- B1 acceptance: the launch catalogue, its codes, its levels and its lifecycle.
begin;

select plan(16);

select tests.mk_profile('b-sa@example.com') as sa,
       tests.mk_profile('b-ad@example.com') as ad,
       tests.mk_profile('b-pl@example.com') as pl,
       tests.mk_profile('b-reg@example.com') as reg,
       tests.mk_profile('b-cql@example.com') as cql,
       tests.unit('Academy', 'ISOA') as academy,
       tests.unit('Domain', 'CLS') as cls
\gset

select tests.mk_role(:'sa', 'SuperAdmin', 'Academy', :'academy');
select tests.mk_role(:'ad', 'AcademicDirector', 'Academy', :'academy');
select tests.mk_role(:'pl', 'ProgrammeLead', 'Domain', :'cls');
select tests.mk_role(:'reg', 'Registrar', 'Academy', :'academy');
select tests.mk_role(:'cql', 'CurriculumQualityLead', 'Academy', :'academy');

select id as f01 from catalogue.programme_families where code = 'CLS-01' \gset
select id as f02 from catalogue.programme_families where code = 'CLS-02' \gset
select id as p01 from catalogue.programmes where family_id = :'f01' \gset
select id as p02 from catalogue.programmes where family_id = :'f02' \gset
select org_unit_id as f01_unit from catalogue.programme_families where id = :'f01' \gset

select is((select count(*) from catalogue.domains), 3::bigint,
  'B-AC-05: the catalogue holds three Domains');
select is((select count(*) from catalogue.programme_families), 33::bigint,
  'B-AC-05: thirty-three programme families are seeded from data');
select is((select count(*) from catalogue.levels), 99::bigint,
  'B-AC-05: ninety-nine levels exist, three per family');
select is((select count(*) from (
    select programme_id from catalogue.levels group by programme_id having count(*) = 3
  ) x), 33::bigint,
  'every programme carries exactly three levels');
select is((select ordinal from catalogue.levels where programme_id = :'p01' and level = 'advanced'), 3::smallint,
  'D20: Advanced is the third level');
select ok((select bool_and(code ~ '^(CLS|CMS|DAS)-[0-9]{2}$') from catalogue.programme_families),
  'D67: every family carries a Domain code of the architect''s scheme');
select is((select count(*) from catalogue.programme_families where domain_id = (select id from catalogue.domains where code = 'DAS')),
  12::bigint, 'DAS holds twelve families');

-- Every family is registered against its scope unit so A's in_scope() resolves it.
select is((select org_unit_id from core.entity_scopes where entity_type = 'family' and entity_id = :'f01'),
  :'f01_unit'::uuid, 'B: a family is registered in core.entity_scopes');
select ok(core.has_role('ProgrammeLead', 'ProgrammeFamily', :'f01_unit'::uuid, :'pl'),
  'D69: a Programme Lead scoped to CLS reaches CLS-01');
select ok(not core.has_role('ProgrammeLead', 'ProgrammeFamily',
    (select org_unit_id from catalogue.programme_families where code = 'CMS-01'), :'pl'),
  'D69: a Programme Lead scoped to CLS cannot reach CMS-01');

-- A shared course is one record attached to two families and creates no rule linking them (D80).
select tests.login(:'cql');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'cql', 'role', 'authenticated', 'aal', 'aal2')::text, true);

select catalogue.upsert_course('SH-PY-101', 'Python for Scientists', 20, 'published');

select catalogue.attach_course((select id from catalogue.courses where code = 'SH-PY-101'),
                               (select id from catalogue.levels where programme_id = :'p01' and level = 'beginner'));
select catalogue.attach_course((select id from catalogue.courses where code = 'SH-PY-101'),
                               (select id from catalogue.levels where programme_id = :'p02' and level = 'beginner'));

select is((select count(*) from catalogue.course_levels cl
           join catalogue.courses c on c.id = cl.course_id
           where c.code = 'SH-PY-101'), 2::bigint,
  'D80: a shared course is cross-listed into two families');
select is((select count(*) from catalogue.courses), 1::bigint,
  'D80: cross-listing keeps one course record, not two');
select is((select count(*) from catalogue.levels l
           join catalogue.programmes p on p.id = l.programme_id
           join catalogue.course_levels cl on cl.level_id = l.id
           where p.family_id = :'f02' and cl.course_id = (select id from catalogue.courses where code = 'SH-PY-101')),
  1::bigint, 'D80: the shared course appears in the receiving family''s level');

-- Lifecycle: never hard-deleted, and phased_out waits for every cohort to finish (D26, D76).
select tests.login(:'ad');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'ad', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select catalogue.create_intake(2027, 'regular', date '2027-01-11') as intake \gset

select tests.login(:'reg');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'reg', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select catalogue.create_cohort(:'p01', :'intake') as cohort \gset

select tests.login(:'sa');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'sa', 'role', 'authenticated', 'aal', 'aal2')::text, true);

select throws_ok(
  format('select catalogue.set_family_status(%L, %L)', :'f01', 'phased_out'),
  '23514', null,
  'D76: a family with an open cohort cannot be phased out');

select tests.login(:'pl');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'pl', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select throws_ok(
  format('select catalogue.set_family_status(%L, %L)', :'f02', 'archived'),
  '42501', null,
  'only the Super Admin changes a family lifecycle');

select tests.login(:'sa');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'sa', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select lives_ok(
  format('select catalogue.set_family_status(%L, %L)', :'f02', 'phased_out'),
  'a family with no open cohort can be phased out');

select * from finish();
rollback;
