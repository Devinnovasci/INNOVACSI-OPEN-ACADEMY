-- K acceptance: gates open only on evidence, a changed legal page blocks until it is accepted,
-- and every consent carries its wording version (K §6, §12; Master §22, D71).
begin;

select plan(20);

select tests.mk_staff('k-ad@example.com', 'AcademicDirector') as ad,
       tests.mk_staff('k-sa@example.com', 'SuperAdmin') as sa,
       tests.mk_staff('k-dpo@example.com', 'DataProtectionOfficer') as dpo,
       tests.mk_staff('k-sys@example.com', 'SystemAdmin') as sys
\gset

select p.id as programme from catalogue.programmes p
  join catalogue.programme_families f on f.id = p.family_id where f.code = 'CLS-03' \gset
select tests.mk_run(:'ad', :'sa', :'programme', tests.monday_after(90)) as run \gset
select tests.mk_student('k-s1@example.com', :'run') as s1 \gset

-- ---------------------------------------------------------------- gates (§22)
select is((select count(*) from ops.gates), 14::bigint, 'K-GATE: the gate table holds L1 to W2 as data');
select is(ops.applications_open(), false, 'K-GATE: applications are closed while any gate is open');

select tests.login(:'s1');
select throws_ok($$ select ops.request_gate('L1', 'evidence') $$,
  '42501', null, 'K-GATE: a student cannot ask for a gate');

select tests.login(:'ad');
select lives_ok($$ select ops.request_gate('L1', 'CAC certificate 1234') $$,
  'K-GATE: the Academic Director asks for a gate');
select throws_ok($$ select ops.approve_gate('L1') $$,
  '42501', null, 'K-GATE: the person who asks cannot confirm the same gate (two-person rule)');

select tests.login(:'sa');
select lives_ok($$ select ops.approve_gate('L1') $$,
  'K-GATE: the Founder confirms the gate');
select is(ops.registration_number_visible(), true, 'K-GATE: L1 makes the registration number visible');
select is(ops.applications_open(), false, 'K-GATE: one gate does not open applications');

-- ---------------------------------------------------------------- legal pages (§19, K §12)
select tests.login(:'s1');
select is((select count(*) from ops.pending_legal(:'s1')), 6::bigint,
  'K-LEGAL: six pages need acceptance and the cookie notice does not');

select lives_ok($$ select ops.accept_legal_version('terms') $$,
  'K-LEGAL: the student accepts the terms');
select is((select count(*) from ops.pending_legal(:'s1')), 5::bigint,
  'K-LEGAL: the accepted page leaves the pending list');
select is((select count(*) from ops.legal_acceptances where person = :'s1'), 1::bigint,
  'K-LEGAL: the acceptance log holds the person, version and time');

select throws_ok($$ select ops.publish_legal_version('privacy', '# v2', 'changed') $$,
  '42501', null, 'K-LEGAL: a student cannot publish a legal page');

select tests.login(:'dpo');
select is(ops.publish_legal_version('privacy', '# Privacy v2', 'A changed notice'), 2,
  'K-LEGAL: the Data Protection Officer publishes version 2');
select throws_ok($$ select ops.assert_legal_current() $$,
  '42501', null, 'K-LEGAL: a changed page blocks the person until it is accepted');

-- ---------------------------------------------------------------- consent (§12, D71)
select tests.login(:'s1');
select lives_ok($$ select ops.record_consent('marketing', true) $$,
  'K-CONSENT: a consent is recorded with its wording version');
select is(ops.has_consent(:'s1', 'marketing'), true, 'K-CONSENT: the consent is in force');
select lives_ok($$ select ops.withdraw_consent('marketing') $$,
  'K-CONSENT: the person withdraws the consent');
select is(ops.has_consent(:'s1', 'marketing'), false, 'K-CONSENT: withdrawal applies from that moment');
select is((select wording_version from ops.consent_events
            where person = :'s1' and purpose = 'marketing' order by id limit 1), 1,
  'K-CONSENT: every event carries the wording version it was given under');

select * from finish();
rollback;
