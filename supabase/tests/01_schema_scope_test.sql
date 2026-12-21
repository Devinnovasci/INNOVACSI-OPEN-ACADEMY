-- A1/A2 acceptance: roles, scope resolution and assignment rules.
begin;

select plan(23);

select is((select count(*) from core.role_types), 17::bigint, 'A-AC-01: seventeen role types exist');
select is((select requires_scope_end from core.role_types where code = 'Invigilator'), true,
  'A-AC-02: an Invigilator assignment needs an end date (D100)');
select is((select requires_phishing_resistant_factor from core.role_types where code = 'Registrar'), true,
  'A-AC-03: the Registrar needs a phishing-resistant factor (D18)');

select tests.mk_profile('ad@example.com') as ad,
       tests.mk_profile('pl@example.com') as pl,
       tests.mk_profile('instructor@example.com') as instructor,
       tests.mk_profile('eo@example.com') as eo,
       tests.mk_profile('sa@example.com') as sa,
       tests.unit('Academy', 'ISOA') as academy,
       tests.unit('Domain', 'CLS') as cls,
       tests.unit('Domain', 'CMS') as cms,
       tests.unit('ProgrammeFamily', 'CLS-01') as cls01,
       tests.unit('ProgrammeFamily', 'CMS-01') as cms01,
       tests.unit('Section', 'CLS-01-2027-01-A') as section
\gset

select tests.mk_role(:'ad', 'AcademicDirector', 'Academy', :'academy');
select tests.mk_role(:'pl', 'ProgrammeLead', 'Domain', :'cls');
select tests.mk_role(:'sa', 'SuperAdmin', 'Academy', :'academy');

select is(core.has_role('AcademicDirector', 'Section', :'section', :'ad'), true,
  'A-AC-04: an Academy-scoped role covers a section beneath it');
select is(core.has_role('ProgrammeLead', 'ProgrammeFamily', :'cls01', :'pl'), true,
  'A-AC-05: a Programme Lead scoped to a Domain covers the families inside it (D69)');
select is(core.has_role('ProgrammeLead', 'ProgrammeFamily', :'cms01', :'pl'), false,
  'A-AC-06: a Programme Lead cannot reach another Domain (D69)');
select is((select count(*) from core.programme_lead_scope(:'pl') s
              where not core.unit_within(:'cls', s)), 0::bigint,
  'A-AC-07: programme_lead_scope returns only the units inside the assignment');

select tests.mk_role(:'pl', 'Instructor', 'Section', :'section', current_date + 40) as future_id
\gset
update core.role_assignments
   set scope_start_date = current_date + 10, scope_end_date = current_date + 40
 where id = :'future_id';
select is(core.has_role('Instructor', 'Section', :'section', :'pl'), false,
  'A-AC-08: an assignment that has not started grants nothing');

select is(core.unit_within(:'academy', :'section'), true, 'A-AC-09: the Academy root is inside every scope');
select is(core.unit_within(:'section', :'academy'), false, 'A-AC-10: the Academy root is not inside a section');

select throws_ok(
  format('insert into core.role_assignments (user_id, role_type, org_unit_type, org_unit_id) values (%L, %L, %L, %L)',
         :'instructor', 'Instructor', 'Section', :'section'),
  '23514', null,
  'A-AC-11: an Instructor assignment without an end date is refused (D25)');

select throws_ok(
  format('insert into core.role_assignments (user_id, role_type, org_unit_type, org_unit_id, scope_end_date) values (%L, %L, %L, %L, current_date + 30)',
         :'instructor', 'Instructor', 'Domain', :'cls'),
  '23514', null,
  'A-AC-12: an Instructor cannot be scoped to a Domain');

select tests.mk_role(:'eo', 'ExaminationOfficer', 'Academy', :'academy');
select throws_ok(
  format('insert into core.role_assignments (user_id, role_type, org_unit_type, org_unit_id) values (%L, %L, %L, %L)',
         :'eo', 'FinanceOfficer', 'Academy', :'academy'),
  '23514', null,
  'A-AC-13: nobody holds two of Examination Officer, Finance Officer and Registrar (D90)');

select throws_ok(
  format('insert into core.role_assignments (user_id, role_type, org_unit_type, org_unit_id) values (%L, %L, %L, %L)',
         :'sa', 'DataProtectionOfficer', 'Academy', :'academy'),
  '23514', null,
  'A-AC-14: the DPO cannot hold another role, including Super Admin (D83)');

select throws_ok(
  format('insert into core.profiles (user_id, account_kind, display_name, email) values (%L, %L, %L, %L)',
         tests.mk_user('nostudentid@example.com'), 'student', 'No Student ID', 'nostudentid@example.com'),
  '23514', null,
  'A-AC-15: a student profile needs a Student ID (D50)');

select throws_ok(
  format('insert into core.role_assignments (user_id, role_type, org_unit_type, org_unit_id) values (%L, %L, %L, %L)',
         :'ad', 'AcademicDirector', 'Academy', :'academy'),
  '23505', null,
  'A-AC-16: the same role cannot be granted twice in one scope');

select tests.login(:'ad');
select throws_ok(
  format('select core.assign_role(%L, %L, %L, %L)', :'instructor', 'Instructor', 'Section', :'section'),
  '42501', null,
  'A-AC-17: a non-Super-Admin cannot assign a role');
select tests.logout();

select tests.login(:'sa');
select lives_ok(
  format('select core.assign_role(%L, %L, %L, %L, current_date, current_date + 30, %L)',
         :'instructor', 'Instructor', 'Section', :'section', 'first teaching assignment'),
  'A-AC-18: the Super Admin assigns a role');
select lives_ok(
  format('select core.revoke_role(%L, %L)',
         (select id from core.role_assignments
           where user_id = :'instructor' and role_type = 'Instructor'), 'left the run'),
  'A-AC-19: the Super Admin revokes a role');
select tests.logout();

select is((select status from core.role_assignments
            where user_id = :'instructor' and role_type = 'Instructor'), 'revoked'::core.role_status,
  'A-AC-20: a revoked assignment is marked revoked');
select is(core.has_role('Instructor', 'Section', :'section', :'instructor'), false,
  'A-AC-21: a revoked assignment grants nothing');

insert into core.entity_scopes (entity_type, entity_id, org_unit_id)
values ('level_run', gen_random_uuid(), :'cls01')
returning entity_id as probe_run \gset
select is(core.in_scope(:'pl', 'level_run', :'probe_run'), true,
  'A-AC-22: in_scope resolves a registered record to its org unit');
select is(core.in_scope(:'pl', 'org_unit', :'cms01'), false,
  'A-AC-23: in_scope refuses a record outside the assignment');

select * from finish();
rollback;
