-- A5/A6 acceptance: panels, recusal, delegation, backups, acting cover, on-call.
begin;

select plan(29);

select tests.unit('Academy', 'ISOA') as academy,
       tests.unit('Domain', 'CLS') as cls,
       tests.unit('Domain', 'CMS') as cms
\gset

select tests.mk_profile('ad@example.com') as ad,
       tests.mk_profile('pl1@example.com') as pl1,
       tests.mk_profile('pl2@example.com') as pl2,
       tests.mk_profile('registrar@example.com') as registrar,
       tests.mk_profile('quality@example.com') as quality,
       tests.mk_profile('finance@example.com') as finance,
       tests.mk_profile('admission@example.com') as admission,
       tests.mk_profile('sa@example.com') as sa,
       tests.mk_profile('sa2@example.com') as sa2,
       tests.mk_profile('sys@example.com') as sys,
       tests.mk_profile('sys2@example.com') as sys2
\gset

select tests.mk_role(:'ad', 'AcademicDirector', 'Academy', :'academy');
select tests.mk_role(:'pl1', 'ProgrammeLead', 'Domain', :'cls');
select tests.mk_role(:'pl2', 'ProgrammeLead', 'Domain', :'cms');
select tests.mk_role(:'registrar', 'Registrar', 'Academy', :'academy');
select tests.mk_role(:'quality', 'CurriculumQualityLead', 'Academy', :'academy');
select tests.mk_role(:'finance', 'FinanceOfficer', 'Academy', :'academy');
select tests.mk_role(:'admission', 'AdmissionOfficer', 'Academy', :'academy');
select tests.mk_role(:'sa', 'SuperAdmin', 'Academy', :'academy');
select tests.mk_role(:'sa2', 'SuperAdmin', 'Academy', :'academy');
select tests.mk_role(:'sys', 'SystemAdmin', 'Academy', :'academy');
select tests.mk_role(:'sys2', 'SystemAdmin', 'Academy', :'academy');

-- Panels ----------------------------------------------------------------------------
select tests.login(:'pl1');
select throws_ok(
  format('select core.create_panel(%L, %L, %L, array[%L, %L]::uuid[])',
         'malpractice_conduct', 'CASE-1', :'ad', :'registrar', :'quality'),
  '42501', null,
  'A-AC-49: only the Academic Director creates a panel');
select tests.logout();

select tests.login(:'ad');
select lives_ok(
  format('select core.create_panel(%L, %L, %L, array[%L, %L]::uuid[])',
         'malpractice_conduct', 'CASE-1', :'ad', :'registrar', :'quality'),
  'A-AC-50: the Academic Director creates a panel with two eligible members');

select id as case1_id from core.panels where case_ref = 'CASE-1'
\gset

select throws_ok(
  format('select core.create_panel(%L, %L, %L, array[%L]::uuid[])',
         'malpractice_conduct', 'CASE-2', :'ad', :'registrar'),
  '23514', null,
  'A-AC-51: a panel needs exactly two members');

select throws_ok(
  format('select core.create_panel(%L, %L, %L, array[%L, %L]::uuid[])',
         'malpractice_conduct', 'CASE-3', :'pl1', :'registrar', :'quality'),
  '23514', null,
  'A-AC-52: the chair must be the Academic Director');
select tests.logout();

select core.declare_recusal('CASE-4', 'marked', :'quality');

select tests.login(:'ad');
select throws_ok(
  format('select core.create_panel(%L, %L, %L, array[%L, %L]::uuid[])',
         'malpractice_conduct', 'CASE-4', :'ad', :'registrar', :'quality'),
  '23514', null,
  'A-AC-53: a recused person cannot sit on the panel (D79)');
select tests.logout();

select tests.login(:'pl1');
select throws_ok(
  format('select core.decide_panel(%L, %L)', :'case1_id', 'warning'),
  '42501', null,
  'A-AC-54: a non-member cannot decide a case');
select tests.logout();

select tests.login(:'quality');
select lives_ok(
  format('select core.decide_panel(%L, %L)', :'case1_id', 'warning'),
  'A-AC-55: a panel member records the decision');
select is((select status from core.panels where case_ref = 'CASE-1'), 'decided'::core.panel_status,
  'A-AC-56: the panel is closed after the decision');
select tests.logout();

select tests.login(:'ad');
select lives_ok(
  format('select core.create_panel(%L, %L, %L, array[%L, %L]::uuid[])',
         'malpractice_conduct', 'CASE-5', :'ad', :'registrar', :'pl1'),
  'A-AC-57: a second panel is created for a separate case');

select id as case5_id from core.panels where case_ref = 'CASE-5'
\gset
select tests.logout();

select tests.login(:'registrar');
select throws_ok(
  format('select core.decide_panel(%L, %L)', :'case5_id', 'expulsion'),
  '42501', null,
  'A-AC-58: expulsion needs the Academic Director personally (D79)');
select tests.logout();

select tests.login(:'ad');
select lives_ok(
  format('select core.decide_panel(%L, %L)', :'case5_id', 'expulsion'),
  'A-AC-59: the Academic Director decides the expulsion');
select tests.logout();

-- Delegation ------------------------------------------------------------------------
select tests.login(:'ad');
select throws_ok(
  format('select core.create_delegation(%L, %L, current_date, current_date + 10, %L)',
         'expulsion', :'pl1', 'cover'),
  '23514', null,
  'A-AC-60: expulsion cannot be delegated');
select throws_ok(
  format('select core.create_delegation(%L, %L, current_date, current_date + 10, %L)',
         'admission_appeal', :'registrar', 'cover'),
  '23514', null,
  'A-AC-61: a decision is delegated only to a named Programme Lead');
select lives_ok(
  format('select core.create_delegation(%L, %L, current_date, current_date + 10, %L)',
         'admission_appeal', :'pl1', 'absence cover'),
  'A-AC-62: the Academic Director delegates an admission appeal');
select tests.logout();

select is(core.has_delegation('admission_appeal', :'pl1'), true,
  'A-AC-63: has_delegation recognises the delegate');

select tests.login(:'ad');
select lives_ok(
  format('select core.end_delegation(%L, %L)',
         (select id from core.delegations where to_user = :'pl1'), 'returned'),
  'A-AC-64: the delegation can be ended');
select tests.logout();
select is(core.has_delegation('admission_appeal', :'pl1'), false,
  'A-AC-65: an ended delegation grants nothing');

-- Backup holders and acting cover ----------------------------------------------------
select tests.login(:'pl1');
select throws_ok(
  format('select core.set_role_backup(%L, %L, %L, %L, %L)',
         'AcademicDirector', 'Academy', :'academy', :'ad', :'pl1'),
  '42501', null,
  'A-AC-66: only the Super Admin records a backup holder');
select tests.logout();

select tests.mk_role(:'sa2', 'AcademicDirector', 'Academy', :'academy');

select tests.login(:'sa');
select throws_ok(
  format('select core.set_role_backup(%L, %L, %L, %L, %L)',
         'AcademicDirector', 'Academy', :'academy', :'ad', :'pl1'),
  '23514', null,
  'A-AC-67: the backup must already hold the role');
select lives_ok(
  format('select core.set_role_backup(%L, %L, %L, %L, %L)',
         'AcademicDirector', 'Academy', :'academy', :'ad', :'sa2'),
  'A-AC-68: the Super Admin records the Academic Director''s backup');
select tests.logout();

select tests.login(:'sa');
select lives_ok(
  format('select core.start_acting(%L, %L, %L, %L, current_date, current_date + 10, %L)',
         :'sa2', 'AcademicDirector', 'Academy', :'academy', 'annual leave'),
  'A-AC-69: acting cover is issued to the named backup');
select tests.logout();
select is(core.is_acting(:'sa2', 'AcademicDirector'), true,
  'A-AC-70: is_acting is true while the acting assignment runs');

select tests.login(:'sys');
select throws_ok(
  format('select core.start_acting(%L, %L, %L, %L, current_date, current_date + 5, %L)',
         :'sys2', 'SuperAdmin', 'Academy', :'academy', 'cover'),
  '23514', null,
  'A-AC-71: acting as Super Admin needs the Academic Director''s written approval reference');
select tests.logout();

select tests.login(:'sa');
select lives_ok(
  format('select core.end_acting(%L, %L)',
         (select id from core.role_assignments where user_id = :'sa2' and status = 'acting'), 'returned'),
  'A-AC-72: acting cover ends and is logged');
select tests.logout();
select is(core.is_acting(:'sa2', 'AcademicDirector'), false,
  'A-AC-73: ended acting cover grants nothing');

-- On-call rota ----------------------------------------------------------------------
select is(core.on_call_alert(), true, 'A-AC-74: an empty on-call rota raises the red alert (D101)');

select tests.login(:'sys');
select throws_ok(
  format('select core.set_on_call(now(), now() + interval %L, %L, %L)',
         '1 day', :'sys', :'sa2'),
  '23514', null,
  'A-AC-75: both on-call people must hold System Admin');
select lives_ok(
  format('select core.set_on_call(now() - interval %L, now() + interval %L, %L, %L)',
         '1 hour', '1 day', :'sys', :'sys2'),
  'A-AC-76: the System Admin sets the on-call rota with two people');
select tests.logout();
select is(core.on_call_alert(), false, 'A-AC-77: two named people clear the alert');

select * from finish();
rollback;
