-- D acceptance: live delivery, consent, the lost-session rule, reports and content operations.
begin;

select plan(16);

select tests.mk_staff('g-ad@example.com', 'AcademicDirector') as ad,
       tests.mk_staff('g-pl@example.com', 'ProgrammeLead', 'Domain',
                      (select id from core.org_units where unit_type = 'Domain' and code = 'CLS')) as pl,
       tests.mk_staff('g-pl3@example.com', 'ProgrammeLead', 'Domain',
                      (select id from core.org_units where unit_type = 'Domain' and code = 'CMS')) as pl3,
       tests.mk_staff('g-pl2@example.com', 'ProgrammeLead', 'Domain',
                      (select id from core.org_units where unit_type = 'Domain' and code = 'CMS')) as pl2,
       tests.mk_staff('g-cql@example.com', 'CurriculumQualityLead') as cql,
       tests.mk_staff('g-sup@example.com', 'Support') as sup,
       tests.mk_staff('g-ao@example.com', 'AdmissionOfficer') as ao,
       tests.mk_staff('g-reg@example.com', 'Registrar') as reg,
       tests.mk_instructor('g-ins1@example.com') as ins1,
       tests.mk_instructor('g-ins2@example.com') as ins2,
       tests.mk_profile('g-s1@example.com', 'student', 'active') as s1,
       tests.mk_profile('g-s2@example.com', 'student', 'active') as s2
\gset

select p.id as programme from catalogue.programmes p
  join catalogue.programme_families f on f.id = p.family_id where f.code = 'CLS-02' \gset
select id as level from catalogue.levels where programme_id = :'programme' and level = 'beginner' \gset
select id as domain from core.org_units where unit_type = 'Domain' and code = 'CLS' \gset

select tests.mk_run(:'ad', :'reg', :'programme', tests.monday_after(0)) as run \gset

select tests.login(:'cql');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'cql', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select catalogue.upsert_course('CLS-02-G1', 'Ecology', 20, 'draft') as e1 \gset
select catalogue.upsert_course('CLS-02-G2', 'Ecology Practice', 20, 'draft') as e2 \gset
select catalogue.attach_course(:'e1', :'level');
select catalogue.attach_course(:'e2', :'level');
select tests.mk_published_course(:'ins1', :'cql', :'pl', :'ad', :'e1', 20) as v1 \gset
select tests.mk_published_course(:'ins2', :'cql', :'pl', :'ad', :'e2', 20) as v2 \gset

select tests.logout();
update catalogue.level_runs set run_status = 'approved' where id = :'run';
insert into catalogue.sections (level_run_id, label, cap) values (:'run', 'A', 30), (:'run', 'B', 30);
insert into catalogue.student_level_progress (student_id, programme_id, level, level_run_id)
values (:'s1', :'programme', 'beginner', :'run'), (:'s2', :'programme', 'beginner', :'run');
insert into learning.deliveries
  (level_run_id, course_id, section_id, instructor_id, backup_instructor_id, status, hours_per_week)
select :'run', :'e1', s.id, :'ins1', :'ins2', 'accepted', 4
from catalogue.sections s where s.level_run_id = :'run' and s.label = 'A';
insert into learning.deliveries
  (level_run_id, course_id, section_id, instructor_id, backup_instructor_id, status, hours_per_week)
select :'run', :'e2', s.id, :'ins1', :'ins2', 'accepted', 4
from catalogue.sections s where s.level_run_id = :'run' and s.label = 'B';

select id as d1 from learning.deliveries where level_run_id = :'run' and course_id = :'e1' \gset
select id as d2 from learning.deliveries where level_run_id = :'run' and course_id = :'e2' \gset

-- Live sessions (D9, D89) ----------------------------------------------------------
select tests.login(:'ins1');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'ins1', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select learning.schedule_live_session(:'d1', (select starts_on + time '18:00' from catalogue.level_runs where id = :'run'),
                                      90, 'zoom', 'https://zoom.example/1', 'consent-v1') as session \gset
select is((select count(*) from learning.live_sessions where id = :'session'), 1::bigint,
  'D-AC-07: the instructor sets the live-session calendar through the adapter (§9)');

select throws_ok(
  format('select learning.schedule_live_session(%L, %L, 90, %L, %L, %L)',
         :'d2', (select starts_on + time '18:30' from catalogue.level_runs where id = :'run'),
         'zoom', 'https://zoom.example/2', 'consent-v1'),
  '23514', null,
  'D-AC-03: overlapping live sessions for one instructor are blocked (D89)');

select throws_ok(
  format('select learning.schedule_live_session(%L, %L, 90, %L, %L, %L)',
         :'d1', (select starts_on + time '18:00' from catalogue.level_runs where id = :'run') + interval '3 days',
         'zoom', 'https://zoom.example/3', 'consent-v1'),
  '23514', null,
  'D-AC-07: a run in light mode holds one live session every second week (D9)');

-- Consent (D71, D-AC-08) ----------------------------------------------------------
select tests.login(:'s1');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'s1', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select learning.record_attendance(:'session', 'chat');
select is((learning.session_capture_plan(:'session') ->> 'student_voice_video')::boolean, false,
  'D-AC-08: no student voice or video is captured before consent (D71)');

select tests.login(:'ins1');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'ins1', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select throws_ok(
  format('select learning.mark_session_held(%L, %L, true)', :'session', 'rec-1'),
  '23514', null,
  'D-AC-08: a recording may not capture a student who has not consented (D71)');

select tests.login(:'s1');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'s1', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select learning.set_session_consent(:'session', true);
select tests.login(:'ins1');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'ins1', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select learning.mark_session_held(:'session', 'rec-1', true);
select is((select status from learning.live_sessions where id = :'session'), 'held'::learning.session_status,
  'D-AC-08: with consent the session is held and recorded (D71)');

-- A lost session is replaced within 7 days (CF1, D-AC-10) -------------------------
select learning.mark_session_failed(:'session', 'The provider dropped the call');
select throws_ok(
  format('select learning.schedule_replacement(%L, %L)', :'session',
         (select starts_on + time '18:00' from catalogue.level_runs where id = :'run') + interval '10 days'),
  '23514', null,
  'D-AC-10: a lost live session is re-held or replaced within 7 days (CF1)');
select learning.schedule_replacement(:'session',
         (select starts_on + time '18:00' from catalogue.level_runs where id = :'run') + interval '3 days') as replacement \gset
select is(learning.session_replacement_overdue(:'session'), false,
  'D-AC-10: the replacement clears the lost-session alert (CF1)');

-- Content operations (CF13) --------------------------------------------------------
select tests.logout();
update learning.link_checks set checked_at = now() - interval '10 days', status = 'broken'
 where version_id = :'v1';
select tests.login(:'cql');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'cql', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select is(learning.job_link_checks() >= 1, true,
  'D-AC-06: a broken link still broken after 7 days raises a task (CF13)');

select learning.open_takedown('Rights holder', 'figure-3', :'v1') as takedown \gset
select learning.acknowledge_takedown(:'takedown');
select is((select status from learning.takedowns where id = :'takedown'), 'removed'::learning.takedown_status,
  'CF13: a take-down is acknowledged and the material removed pending review');

-- Reports and conduct (CF12, D-AC-09) ---------------------------------------------
select tests.login(:'s1');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'s1', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select learning.start_thread(:'run', :'e1', 'Week 1 questions') as thread \gset
select tests.login(:'pl2');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'pl2', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select learning.post_to_forum(:'thread', 'An inappropriate reply') as post \gset

select tests.login(:'s2');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'s2', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select learning.report_post(:'post', 'Harassment in a reply', true) as report \gset

select tests.logout();
update learning.abuse_reports set created_at = now() - interval '4 days' where id = :'report';
select tests.login(:'sup');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'sup', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select is(learning.report_ack_overdue(:'report'), true,
  'D-AC-09: a report not acknowledged in 2 working days is overdue (CF12)');
select learning.acknowledge_report(:'report');
select is(learning.report_ack_overdue(:'report'), false,
  'D-AC-09: Support acknowledges the report and the clock stops (CF12)');
select learning.record_interim_measure(:'report', 'The post is hidden and the section is changed');

select throws_ok(
  format('select learning.assign_investigator(%L, %L)', :'report', :'pl3'),
  '23514', null,
  'D-AC-09: a Programme Lead of the accused''s own Domain cannot investigate (CF12)');

select learning.assign_investigator(:'report', :'pl');
select is((select investigator from learning.abuse_reports where id = :'report'), :'pl'::uuid,
  'D-AC-09: a Programme Lead from another Domain investigates the staff case (CF12)');

select tests.login(:'pl2');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'pl2', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select is((select count(*) from learning.abuse_reports where id = :'report'), 0::bigint,
  'D-AC-09: the accused has no access to the file (CF12)');

select tests.login(:'ad');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'ad', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select learning.decide_report(:'report', true, 'Upheld: the post is removed and the person leaves the pool');
select is(learning.instructor_upheld_complaint(:'pl2'), true,
  'D-AC-09: an upheld report is recorded against the person (CF12)');

select * from finish();
rollback;
