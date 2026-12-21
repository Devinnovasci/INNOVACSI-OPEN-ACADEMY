-- D acceptance: the authoring workflow, the publish gate, the weak-computer test and errata.
begin;

select plan(18);

select tests.mk_staff('d-ad@example.com', 'AcademicDirector') as ad,
       tests.mk_staff('d-pl@example.com', 'ProgrammeLead', 'Domain',
                      (select id from core.org_units where unit_type = 'Domain' and code = 'CLS')) as pl,
       tests.mk_staff('d-cql@example.com', 'CurriculumQualityLead') as cql,
       tests.mk_instructor('d-ins@example.com') as ins,
       tests.mk_staff('d-ao@example.com', 'AdmissionOfficer') as ao,
       tests.mk_staff('d-reg@example.com', 'Registrar') as reg
\gset

select p.id as programme, f.id as family, d.id as domain
from catalogue.programmes p
  join catalogue.programme_families f on f.id = p.family_id
  join catalogue.domains d on d.id = f.domain_id
where f.code = 'CLS-02' \gset

select id as level from catalogue.levels where programme_id = :'programme' and level = 'beginner' \gset

select tests.mk_run(:'ad', :'reg', :'programme', tests.monday_after(0)) as run \gset
update catalogue.level_runs set run_status = 'started' where id = :'run';

select tests.login(:'cql');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'cql', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select catalogue.upsert_course('CLS-02-A', 'Bioinformatics Foundations', 20, 'published') as c1 \gset
select catalogue.upsert_course('CLS-02-B', 'Bioinformatics Practice', 20, 'published') as c2 \gset
select catalogue.upsert_course('CLS-02-C', 'Bioinformatics Project', 20, 'draft') as c3 \gset
select catalogue.attach_course(:'c1', :'level');
select catalogue.attach_course(:'c2', :'level');
select catalogue.attach_course(:'c3', :'level');

-- A draft that breaks a rule is not submitted -------------------------------------
select tests.login(:'ins');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'ins', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select learning.create_version(:'c3', 20) as v1 \gset

select throws_ok(
  format('select learning.submit_version(%L)', :'v1'),
  '23514', null,
  'D-AC-01: a version with no module cannot be submitted (§9)');

select learning.set_guide(:'v1', 'RDKit 2024.03', 'Google Colab free tier',
                          '{"cores": 4, "memory_gb": 8, "disk_gb": 30}'::jsonb, 'pack-1', false);
select learning.add_module(:'v1', 1, 'Foundations') as m1 \gset
select learning.add_lesson(:'m1', 1, 'Welcome', 'video', 10, 'stream-1') as l1 \gset
select learning.add_lesson(:'m1', 2, 'Open paper', 'reading', 10) as l2 \gset

select throws_ok(
  format('select learning.submit_version(%L)', :'v1'),
  '23514', null,
  'D-AC-07: a recorded lesson without captions and a transcript cannot be submitted (CF13)');

select learning.add_lesson_media(:'l1', 'stream-1', 'captions-1', 'transcript-1');
select learning.add_licence(:'v1', 'reading', 'https://example.org/paper', 'CC-BY-4.0', false);

select throws_ok(
  format('select learning.submit_version(%L)', :'v1'),
  '23514', null,
  'D-AC-06: a required reading that is paywalled blocks the course (D107)');

select tests.logout();
update learning.licences set open_access = true where version_id = :'v1' and item_type = 'reading';
select tests.login(:'ins');

select is((learning.validate_version(:'v1') ->> 'ok')::boolean, true,
  'D-AC-01: a complete draft passes the rules of §9');
select learning.submit_version(:'v1');
select is((select state from learning.course_versions where id = :'v1'), 'submitted'::learning.version_state,
  'D-AC-01: the instructor submits and the course enters the quality queue');

-- Publication needs three approvals -----------------------------------------------
select tests.login(:'cql');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'cql', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select learning.record_weak_computer_test(:'v1', 'pass', 'Runs in 8 GB on the reduced pack');
select learning.record_quality_review(:'v1', '{"structure": true}'::jsonb, 'passed');
select is((select quality_lead_at is not null from learning.approvals where version_id = :'v1'), true,
  'D-AC-01: the quality review records the Curriculum and Quality Lead''s approval');

select throws_ok(
  format('select learning.publish_version(%L)', :'v1'),
  '42501', null,
  'D-AC-01: a course cannot be published without the Programme Lead and the Academic Director');

select tests.login(:'pl');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'pl', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select learning.approve_version(:'v1');
select is((select state from learning.course_versions where id = :'v1'), 'approved'::learning.version_state,
  'D-AC-01: the Programme Lead approves and the version is ready for the director');

select tests.login(:'ad');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'ad', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select learning.approve_as_director(:'v1');
select tests.login(:'cql');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'cql', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select learning.publish_version(:'v1');

select is((select state from learning.course_versions where id = :'v1'), 'published'::learning.version_state,
  'D-AC-01: with all three approvals the course is published');
select is((select status from catalogue.courses where id = :'c3'), 'published'::catalogue.course_status,
  'D-AC-01: B records the published course it needs (D75)');
select tests.logout();
select is((select count(*) from core.outbox where event_name = 'course.published'), 1::bigint,
  'D-AC-01: course.published is emitted for B, E and J (Pack section 5)');
select tests.login(:'ins');

-- A published version is frozen ---------------------------------------------------
select tests.login(:'ins');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'ins', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select throws_ok(
  format('select learning.add_module(%L, 2, %L)', :'v1', 'More'),
  '23514', null,
  'D-AC-07: a published version is not edited; a new version is started instead (CF13)');

select learning.create_version(:'c3', 20) as v2 \gset
select is((select version_no from learning.course_versions where id = :'v2'), 2,
  'CF13: a change between runs starts version 2');

-- Errata during a run ------------------------------------------------------------
select tests.login(:'cql');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'cql', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select throws_ok(
  format('select learning.add_erratum(%L, %L, true)', :'v1', 'Change an assessed task'),
  '23514', null,
  'D-AC-07: an erratum that alters assessed content is refused during a run (CF13)');
select is(learning.add_erratum(:'v1', 'Corrected a broken link', false) is not null, true,
  'D-AC-07: an erratum that changes nothing assessed is allowed and announced');

-- The weak-computer test gates the level (D107) ------------------------------------
select learning.record_weak_computer_test(:'v1', 'fail', 'The guided practice needs 16 GB');
select throws_ok(
  format('select catalogue.publish_level(%L)', :'level'),
  '23514', null,
  'D-AC-06: a level is not published while a course fails the weak-computer test (D107)');
select learning.record_weak_computer_test(:'v1', 'pass', 'Reduced pack runs in 8 GB');
select catalogue.publish_level(:'level');
select is((select published_at is not null from catalogue.levels where id = :'level'), true,
  'D-AC-06: the level publishes once every course passes the test');

-- A cross-listed guide may not depend on one family (D80) --------------------------
select catalogue.upsert_course('CLS-02-D', 'Shared Python', 20, 'draft') as c4 \gset
select catalogue.attach_course(:'c4', :'level');
select (select id from catalogue.levels where programme_id =
          (select id from catalogue.programmes where family_id =
             (select id from catalogue.programme_families where code = 'CMS-01')) and level = 'beginner') as other_level \gset
select catalogue.attach_course(:'c4', :'other_level');

select tests.login(:'ins');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'ins', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select learning.create_version(:'c4', 10) as v4 \gset
select learning.set_guide(:'v4', 'Python 3.12', 'Colab', '{}'::jsonb, 'pack-2', true);
select learning.add_module(:'v4', 1, 'Python') as m4 \gset
select learning.add_lesson(:'m4', 1, 'Reading', 'reading', 10) as l4 \gset
select throws_ok(
  format('select learning.submit_version(%L)', :'v4'),
  '23514', null,
  'D-AC-01: a cross-listed course whose guide depends on one family is refused (D80)');

select * from finish();
rollback;
