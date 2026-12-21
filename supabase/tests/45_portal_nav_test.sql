-- J acceptance: the app registry, the institution profile and navigation as data (J §3, §4, §8).
begin;

select plan(17);

select tests.mk_staff('j-sa@example.com', 'SuperAdmin') as sa,
       tests.mk_staff('j-reg@example.com', 'Registrar') as reg,
       tests.mk_staff('j-dpo@example.com', 'DataProtectionOfficer') as dpo,
       tests.mk_staff('j-cs@example.com', 'CareerServicesOfficer') as cs,
       tests.mk_staff('j-sup@example.com', 'Support') as sup
\gset
select tests.mk_student('j-s1@example.com', tests.mk_run(
         tests.mk_staff('j-ad@example.com', 'AcademicDirector'),
         :'reg',
         (select p.id from catalogue.programmes p
            join catalogue.programme_families f on f.id = p.family_id
           where f.code = 'CLS-04'),
         tests.monday_after(70))) as s1 \gset

-- The five apps are the confirmed subdomains (J §3).
select is((select count(*)::int from platform.apps), 5,
          'J: five apps are registered (J §3)');
select is((select subdomain from platform.apps where code = 'learn'), 'learn',
          'J: the Student Portal sits on learn (J §3)');

-- The tagline is data and is the full sentence (J §4, §18A).
select is((select tagline from platform.institution_profile),
          'Learn without limits. Lead without fear.',
          'J: the tagline comes from the institution profile (J §4)');

-- Navigation is data: an anonymous visitor sees only the public pages (J §8).
select tests.logout();
select set_config('role', 'anon', true);
select ok((select count(*) from platform.nav_for('www')) >= 20,
          'J: the public site has its pages from data (J §5)');
select is((select count(*)::int from platform.nav_for('staff')), 0,
          'J: the staff portal shows nothing to an anonymous visitor (J §8)');
select is((select count(*)::int from platform.nav_items where app = 'staff'), 0,
          'J: Row Level Security hides the staff navigation (S3)');
reset role;

-- A role sees its own pages and no one else's (J §8).
select tests.login(:'reg');
select ok((select count(*) from platform.nav_for('staff')) >= 5,
          'J: the Registrar has their pages (J §8)');
select is((select count(*)::int from platform.nav_for('staff') where route = '/navigation'), 0,
          'J: the Registrar does not see navigation editing (J §8)');
select ok((select count(*) from platform.nav_for('staff') where route = '/run-list') = 1,
          'J: the run list is on the Registrar dashboard (J §8)');

select tests.login(:'sa');
select is((select count(*)::int from platform.nav_for('staff') where route = '/navigation'), 1,
          'J: the Super Admin sees navigation editing (J §8)');

-- A student has no staff page at all (J §6, §12).
select tests.login(:'s1');
select is((select count(*)::int from platform.nav_for('staff')), 0,
          'J: a student cannot borrow a staff page (J §12)');

-- Only the Super Admin writes navigation (J §8).
select tests.login(:'reg');
select throws_ok($$select platform.set_nav_item('staff', 'Sneaky page', '/sneaky')$$,
                 '42501', null, 'J: only the Super Admin edits navigation (J §8)');
select tests.login(:'dpo');
select throws_ok($$select platform.set_tagline('Short')$$,
                 '42501', null, 'J: only the Super Admin edits the institution profile (J §4)');

select tests.login(:'sa');
select platform.set_nav_item('staff', 'Test queue', '/test-queue',
                             array['Support']::core.role_type[], false, null, null, 900) as page \gset
select tests.login(:'sup');
select is((select count(*)::int from platform.nav_for('staff') where route = '/test-queue'), 1,
          'J: a new page is a data change, not a deployment (J §8)');
select tests.login(:'sa');
select platform.hide_nav_item(:'page');
select tests.login(:'sup');
select is((select count(*)::int from platform.nav_for('staff') where route = '/test-queue'), 0,
          'J: a hidden page leaves the navigation at once (J §8)');
select tests.login(:'sa');

-- Every role has at least one page: a duty without a page is a defect (CF27).
select is((select count(*)::int from platform.v_role_pages where staff_pages = 0), 0,
          'J: every staff role has a page (CF27)');

-- The performance budgets are settings, not hardcoded numbers (J §10).
select is((select (value)::int from core.settings where key = 'portal.js_budget_learn_kb'), 200,
          'J: the learn budget is a setting (J §10)');

select * from finish();
rollback;
