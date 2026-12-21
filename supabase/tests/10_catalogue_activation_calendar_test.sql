-- B6/B7 acceptance: activation, continuity, the calendar feed and engagement alerts.
begin;

select plan(20);

select tests.mk_profile('b6-reg@example.com') as reg,
       tests.mk_profile('b6-ad@example.com') as ad,
       tests.mk_profile('b6-fin@example.com') as fin,
       tests.mk_profile('b6-pl@example.com') as pl,
       tests.mk_profile('b6-cql@example.com') as cql,
       tests.mk_profile('b6-st1@example.com', 'student', 'active') as st1,
       tests.mk_profile('b6-st2@example.com', 'student', 'active') as st2,
       tests.unit('Academy', 'ISOA') as academy,
       tests.unit('Domain', 'CLS') as cls
\gset

select tests.mk_role(:'reg', 'Registrar', 'Academy', :'academy');
select tests.mk_role(:'ad', 'AcademicDirector', 'Academy', :'academy');
select tests.mk_role(:'fin', 'FinanceOfficer', 'Academy', :'academy');
select tests.mk_role(:'pl', 'ProgrammeLead', 'Domain', :'cls');
select tests.mk_role(:'cql', 'CurriculumQualityLead', 'Academy', :'academy');

select (current_date - (extract(isodow from current_date)::int - 1) - 21) as past_monday \gset
select extract(year from date :'past_monday')::int as past_year \gset

select p.id as p09 from catalogue.programmes p join catalogue.programme_families f on f.id = p.family_id where f.code = 'CLS-09' \gset
select p.id as p10 from catalogue.programmes p join catalogue.programme_families f on f.id = p.family_id where f.code = 'CLS-10' \gset
select l.id as lvl9 from catalogue.levels l join catalogue.programmes p on p.id = l.programme_id
  join catalogue.programme_families f on f.id = p.family_id where f.code = 'CLS-09' and l.level = 'beginner' \gset

-- Content for CLS-09 Beginner, published (D75).
select tests.login(:'cql');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'cql', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select catalogue.upsert_course('CLS09-B1', 'Ecology Foundations', 33, 'published') as c1 \gset
select catalogue.upsert_course('CLS09-B2', 'Field Data Practice', 33, 'published') as c2 \gset
select catalogue.attach_course(:'c1', :'lvl9');
select catalogue.attach_course(:'c2', :'lvl9');

select tests.login(:'ad');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'ad', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select catalogue.create_intake(:'past_year', 'regular', :'past_monday'::date) as intake \gset

select tests.login(:'reg');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'reg', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select catalogue.create_cohort(:'p09', :'intake') as co9 \gset
select catalogue.create_level_run(:'co9', 'beginner', :'past_monday'::date) as run9 \gset
select catalogue.create_cohort(:'p10', :'intake') as co10 \gset
select catalogue.create_level_run(:'co10', 'beginner', :'past_monday'::date) as run10 \gset

select catalogue.open_run_list(:'intake') as list \gset
select catalogue.record_run_check(:'run9', true, true, true);
select catalogue.record_run_check(:'run10', true, true, true);

select tests.login(:'ad');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'ad', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select catalogue.approve_run_list(:'list') as approved \gset

select is((:'approved')::int >= 2, true,
  'D95: the Academic Director approves the intake run list as one batch');

select tests.login(:'reg');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'reg', 'role', 'authenticated', 'aal', 'aal2')::text, true);

-- Activation needs a paid student (D74).
select throws_ok(format('select catalogue.activate_level_run(%L)', :'run9'),
  '23514', null,
  'B-AC-01: a run is not activated until at least one admitted student has paid');

select catalogue.set_run_signals(:'run9', 12, 1);
select lives_ok(format('select catalogue.activate_level_run(%L)', :'run9'),
  'B-AC-01: an approved run with a paid student activates');

select is((select run_status from catalogue.level_runs where id = :'run9'), 'activated',
  'B-AC-01: the run is activated');
select is((select status from catalogue.cohorts where id = :'co9'), 'active',
  'B-AC-01: activation makes the cohort visible');

-- Content readiness gates the run whose first level is not published (D75).
select catalogue.set_run_signals(:'run10', 12, 1);
select throws_ok(format('select catalogue.activate_level_run(%L)', :'run10'),
  '23514', null,
  'B-AC-04: a run whose first level is not published is never activated');

-- Continuity: the next level is scheduled for an admitted student (D76).
select catalogue.enrol_student(:'st1', :'run9');
select is(catalogue.schedule_continuity(:'p09'), 1,
  'D76: the next level is scheduled for an admitted student');
select is((select kind from catalogue.level_runs r
           join catalogue.cohorts c on c.id = r.cohort_id
           where c.programme_id = :'p09' and r.level = 'intermediate'), 'continuity',
  'D76: the scheduled run is a continuity run');
select is((select continuity from catalogue.level_runs r
           join catalogue.cohorts c on c.id = r.cohort_id
           where c.programme_id = :'p09' and r.level = 'intermediate'), true,
  'D76: the Registrar can see the run exists to finish admitted students');

-- The calendar feed is generated from the intake data (CF21).
select is((select count(*) from catalogue.calendar_events(:'intake')) >= 5, true,
  'CF21: the calendar lists applications, consolidation, admission close, runs and results');
select ok(catalogue.ics_feed(:'intake') like '%BEGIN:VCALENDAR%',
  'CF21: the ICS feed is a calendar');
select ok(catalogue.ics_feed(:'intake') like '%X-WR-TIMEZONE:Africa/Lagos%',
  'CF21: the feed is labelled with the time zone');
select ok(catalogue.ics_feed(:'intake') like '%DTSTART;VALUE=DATE:%',
  'CF21: the feed carries dated events');

select ok(catalogue.publish_calendar(:'intake') like 'ISOA-CAL-%',
  'CF21: a publication carries a reference');
select is(catalogue.publish_calendar(:'intake') like '%-v2', true,
  'CF21: every publication carries a new version');

-- Engagement (§8, D41): a student who watches the recordings is never flagged.
select catalogue.generate_plan(:'run9');
select catalogue.enrol_student(:'st2', :'run9');

select is(catalogue.record_engagement(:'st1', :'run9', 1, 0, 85, false), true,
  '§8: watching at least 80% of the recordings counts as engaged');
select catalogue.evaluate_engagement(:'run9', 1);
select is((select count(*) from catalogue.at_risk_alerts where student_id = :'st1'), 0::bigint,
  'B-AC-13: a student who watches every recording is not flagged at risk');

select catalogue.record_engagement(:'st2', :'run9', 1, 0, 10, false);
select catalogue.record_engagement(:'st2', :'run9', 2, 0, 10, false);
select is(catalogue.evaluate_engagement(:'run9', 2) >= 2, true,
  'B-AC-13: two unengaged weeks raise the mentor alert and the missed milestone');
select is((select count(*) from catalogue.at_risk_alerts
           where student_id = :'st2' and reason = 'two_consecutive_weeks'), 1::bigint,
  'B-AC-13: the two-week alert is raised once, not repeatedly');
select tests.logout();
select is((select count(*) from ops.tasks where source = 'engagement'), 1::bigint,
  '§8: the mentor receives a contact task');

select * from finish();
rollback;
