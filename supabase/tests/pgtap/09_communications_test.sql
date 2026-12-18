-- pgTAP tests for SM-H: outbox, alumni and referral, careers, support,
-- reports, governance and public content.
BEGIN;
SELECT no_plan();

CREATE OR REPLACE FUNCTION pg_temp.as_user(p_user uuid, p_staff boolean DEFAULT false, p_mfa boolean DEFAULT false)
RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  PERFORM set_config('request.jwt.claim.sub', p_user::text, true);
  PERFORM set_config('request.jwt.claims', jsonb_build_object(
    'sub', p_user, 'staff', p_staff, 'mfa_verified', p_mfa,
    'aal', CASE WHEN p_mfa THEN 'aal2' ELSE 'aal1' END,
    'amr', CASE WHEN p_mfa THEN '{"webauthn"}'::text[] ELSE '{}'::text[] END
  )::text, true);
END;
$$;

INSERT INTO auth.users (id, instance_id, aud, role, email, email_confirmed_at, raw_app_meta_data, raw_user_meta_data)
VALUES
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0001','00000000-0000-0000-0000-000000000000','authenticated','authenticated','h-student1@example.test',now(),'{}','{}'),
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0002','00000000-0000-0000-0000-000000000000','authenticated','authenticated','h-student2@example.test',now(),'{}','{}'),
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0003','00000000-0000-0000-0000-000000000000','authenticated','authenticated','h-alumnus@example.test',now(),'{}','{}'),
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0004','00000000-0000-0000-0000-000000000000','authenticated','authenticated','h-referred1@example.test',now(),'{}','{}'),
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0005','00000000-0000-0000-0000-000000000000','authenticated','authenticated','h-referred2@example.test',now(),'{}','{}'),
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0006','00000000-0000-0000-0000-000000000000','authenticated','authenticated','h-referred3@example.test',now(),'{}','{}'),
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0007','00000000-0000-0000-0000-000000000000','authenticated','authenticated','h-partner@example.test',now(),'{}','{}'),
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0008','00000000-0000-0000-0000-000000000000','authenticated','authenticated','h-support@example.test',now(),'{}','{}'),
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0009','00000000-0000-0000-0000-000000000000','authenticated','authenticated','h-careers@example.test',now(),'{}','{}'),
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0010','00000000-0000-0000-0000-000000000000','authenticated','authenticated','h-ad@example.test',now(),'{}','{}'),
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0011','00000000-0000-0000-0000-000000000000','authenticated','authenticated','h-pl1@example.test',now(),'{}','{}'),
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0012','00000000-0000-0000-0000-000000000000','authenticated','authenticated','h-comms@example.test',now(),'{}','{}'),
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0013','00000000-0000-0000-0000-000000000000','authenticated','authenticated','h-dpo@example.test',now(),'{}','{}'),
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0014','00000000-0000-0000-0000-000000000000','authenticated','authenticated','h-zz@example.test',now(),'{}','{}'),
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0015','00000000-0000-0000-0000-000000000000','authenticated','authenticated','h-referred4@example.test',now(),'{}','{}'),
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0016','00000000-0000-0000-0000-000000000000','authenticated','authenticated','h-pl2@example.test',now(),'{}','{}'),
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0017','00000000-0000-0000-0000-000000000000','authenticated','authenticated','h-referred5@example.test',now(),'{}','{}')
ON CONFLICT (id) DO NOTHING;

INSERT INTO core.profiles (user_id, legal_name, display_name, kind, status, country_code, phone)
VALUES
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0001','Hannah Student','Hannah Student','student','active','NG','+2348000000001'),
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0002','Henry Student','Henry Student','student','active','NG','+2348000000002'),
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0003','Alice Alumna','Alice Alumna','student','active','NG','+2348000000003'),
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0004','Rita Referred','Rita Referred','applicant','active','NG',NULL),
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0005','Ralph Existing','Ralph Existing','applicant','active','NG',NULL),
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0006','Rachel Refund','Rachel Refund','applicant','active','NG',NULL),
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0007','Peter Partner','Peter Partner','partner','active','NG',NULL),
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0008','Sara Support','Sara Support','staff','active','NG',NULL),
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0009','Cara Careers','Cara Careers','staff','active','NG',NULL),
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0010','Ade Director','Ade Director','staff','active','NG',NULL),
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0011','Paul Lead One','Paul Lead One','staff','active','NG',NULL),
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0012','Cora Comms','Cora Comms','staff','active','NG',NULL),
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0013','Dora DPO','Dora DPO','staff','active','NG',NULL),
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0014','Zara Zone','Zara Zone','student','active','ZZ','+9998000000001'),
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0015','Mona Match','Mona Match','applicant','active','NG',NULL),
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0016','Paul Lead Two','Paul Lead Two','staff','active','NG',NULL),
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0017','Cara Cap','Cara Cap','applicant','active','NG',NULL)
ON CONFLICT (user_id) DO NOTHING;

SELECT pg_temp.as_user('00000000-0000-0000-0000-000000000001', true, true);
INSERT INTO core.staff_accounts (user_id, status, mfa_enrolled_at, webauthn_enrolled_at)
SELECT u, 'active', now(), now()
FROM unnest(ARRAY[
  'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0008'::uuid,
  'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0009'::uuid,
  'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0010'::uuid,
  'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0011'::uuid,
  'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0012'::uuid,
  'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0013'::uuid,
  'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0016'::uuid
]) u
ON CONFLICT (user_id) DO NOTHING;

CREATE TEMP TABLE t_family AS
SELECT f.id AS family_id, p.id AS programme_id, f.code AS family_code, f.domain_id
FROM org.programme_families f JOIN org.programmes p ON p.family_id = f.id
WHERE f.code = 'CLS-01';
CREATE TEMP TABLE t_family2 AS
SELECT f.id AS family_id, p.id AS programme_id, f.code AS family_code, f.domain_id
FROM org.programme_families f JOIN org.programmes p ON p.family_id = f.id
WHERE f.code = 'CLS-02';

INSERT INTO core.role_assignments (user_id, role_type, org_unit_type, org_unit_id, scope_start_date, assigned_by)
VALUES
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0008','Support',NULL,NULL,CURRENT_DATE,'00000000-0000-0000-0000-000000000001'),
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0009','CareerServicesOfficer',NULL,NULL,CURRENT_DATE,'00000000-0000-0000-0000-000000000001'),
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0010','AcademicDirector',NULL,NULL,CURRENT_DATE,'00000000-0000-0000-0000-000000000001'),
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0011','ProgrammeLead','ProgrammeFamily',(SELECT family_id FROM t_family),CURRENT_DATE,'00000000-0000-0000-0000-000000000001'),
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0012','AlumniCommsOfficer',NULL,NULL,CURRENT_DATE,'00000000-0000-0000-0000-000000000001'),
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0013','DataProtectionOfficer',NULL,NULL,CURRENT_DATE,'00000000-0000-0000-0000-000000000001'),
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0016','ProgrammeLead','ProgrammeFamily',(SELECT family_id FROM t_family2),CURRENT_DATE,'00000000-0000-0000-0000-000000000001')
ON CONFLICT DO NOTHING;

CREATE TEMP TABLE t_intake AS SELECT id FROM academic.intakes ORDER BY starts_on LIMIT 1;
CREATE TEMP TABLE t_cohort AS
WITH ins AS (
  INSERT INTO academic.cohorts (programme_id, intake_id, status)
  VALUES ((SELECT programme_id FROM t_family),(SELECT id FROM t_intake),'active')
  RETURNING id
) SELECT id FROM ins;
CREATE TEMP TABLE t_run AS
WITH ins AS (
  INSERT INTO academic.level_runs (cohort_id, family_id, intake_id, level, starts_on, ends_on, status, kind)
  VALUES ((SELECT id FROM t_cohort),(SELECT family_id FROM t_family),(SELECT id FROM t_intake),'beginner',CURRENT_DATE-120,CURRENT_DATE-30,'planned','new_beginner')
  RETURNING id
) SELECT id FROM ins;
CREATE TEMP TABLE t_course AS
WITH ins AS (
  INSERT INTO delivery.courses (code,title,hours,owner_id,domain_id)
  VALUES ('H-B1','Comms test course',10,'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0010',(SELECT domain_id FROM t_family))
  RETURNING id
) SELECT id FROM ins;

INSERT INTO admissions.student_ids (person_id, student_number) VALUES
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0001','IOA-STU-H-0001'),
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0002','IOA-STU-H-0002'),
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0003','IOA-STU-H-0003'),
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0005','IOA-STU-H-0005');

INSERT INTO academic.student_level_progress (student_id, programme_id, family_id, level, level_run_id, result, status, access)
VALUES
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0001',(SELECT programme_id FROM t_family),(SELECT family_id FROM t_family),'beginner',(SELECT id FROM t_run),'passed','active','full'),
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0002',(SELECT programme_id FROM t_family),(SELECT family_id FROM t_family),'beginner',(SELECT id FROM t_run),'passed','active','full');

INSERT INTO admissions.applications (applicant_id, family_id, level_run_id, entry_level, status, source)
VALUES
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0001',(SELECT family_id FROM t_family),(SELECT id FROM t_run),'beginner','admitted','webinar'),
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0002',(SELECT family_id FROM t_family),(SELECT id FROM t_run),'beginner','submitted','referral');

-- A graduate's certificate creates the alumnus record automatically.
SELECT pg_temp.as_user('00000000-0000-0000-0000-000000000001', true, true);
CREATE TEMP TABLE t_cert AS
WITH ins AS (
  INSERT INTO credentials.documents
    (reference_no, type, holder_id, programme_id, template_id, data_snapshot, sha256,
     status, issued_at, issued_by)
  SELECT 'IOA-CERT-H-ALUM', 'certificate', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0003',
         (SELECT programme_id FROM t_family), t.id,
         jsonb_build_object(
           'holder', jsonb_build_object('name','Alice Alumna'),
           'programme', jsonb_build_object('code','CLS-01','name','Computational Life Sciences'),
           'overall_result', 82, 'band', 'distinction',
           'completion_date', to_char(current_date - 30, 'YYYY-MM-DD')),
         repeat('a', 64), 'issued', now(), '00000000-0000-0000-0000-000000000001'
  FROM credentials.templates t
  WHERE t.type = 'certificate' AND t.status = 'approved'
  ORDER BY t.version DESC LIMIT 1
  RETURNING id
) SELECT id FROM ins;

-- Portfolio: one employer-shared item and one private item.
SELECT pg_temp.as_user('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0001', false, false);
CREATE TEMP TABLE t_consent AS SELECT platform.record_consent('portfolio_sharing') AS id;
CREATE TEMP TABLE t_item AS
WITH ins AS (
  INSERT INTO credentials.portfolio_items (student_id, title, file_path)
  VALUES ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0001','Hannah capstone','portfolio/hannah.zip')
  RETURNING id
) SELECT id FROM ins;
SELECT credentials.set_portfolio_visibility((SELECT id FROM t_item),'employers',(SELECT id FROM t_consent));
CREATE TEMP TABLE t_private_item AS
WITH ins AS (
  INSERT INTO credentials.portfolio_items (student_id, title, file_path)
  VALUES ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0001','Private draft','portfolio/private.zip')
  RETURNING id
) SELECT id FROM ins;

-- Verified employer partner and opportunities.
SELECT pg_temp.as_user('00000000-0000-0000-0000-000000000001', true, true);
CREATE TEMP TABLE t_partner AS
WITH ins AS (
  INSERT INTO careers.partners (name, contact_name, contact_email, terms_version, terms_accepted_at,
                                status, verified_by, verified_at)
  VALUES ('Acme Labs','Acme Recruiter','jobs@acme.test','2026-11-27',now(),'verified',
          '00000000-0000-0000-0000-000000000001',now())
  RETURNING id
) SELECT id FROM ins;
INSERT INTO careers.partner_users (partner_id, user_id, role)
VALUES ((SELECT id FROM t_partner),'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0007','owner');
CREATE TEMP TABLE t_opp_approved AS
WITH ins AS (
  INSERT INTO careers.opportunities (partner_id, kind, title, description, status, approved_by, approved_at)
  VALUES ((SELECT id FROM t_partner),'internship','Data internship','Work with the data team','approved',
          'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0009',now())
  RETURNING id
) SELECT id FROM ins;
CREATE TEMP TABLE t_opp_draft AS
WITH ins AS (
  INSERT INTO careers.opportunities (partner_id, kind, title, description, status)
  VALUES ((SELECT id FROM t_partner),'job','Draft role','Not yet approved','draft')
  RETURNING id
) SELECT id FROM ins;
CREATE TEMP TABLE t_opp_submitted AS
WITH ins AS (
  INSERT INTO careers.opportunities (partner_id, kind, title, description, status)
  VALUES ((SELECT id FROM t_partner),'project','Submitted project','Waiting for review','submitted')
  RETURNING id
) SELECT id FROM ins;

SELECT pg_temp.as_user('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0001', false, false);
CREATE TEMP TABLE t_application AS
SELECT careers.apply_to_opportunity((SELECT id FROM t_opp_approved),'I would like to apply') AS id;

-- Support: a conduct allegation becomes a conduct case.
SELECT pg_temp.as_user('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0001', false, false);
CREATE TEMP TABLE t_ticket AS
SELECT support.open_ticket('conduct','Concern about conduct','Another student behaved abusively.') AS id;

-- Governance review and public page.
SELECT pg_temp.as_user('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0010', true, true);
CREATE TEMP TABLE t_review AS
WITH ins AS (
  INSERT INTO governance.annual_reviews
    (family_id, year, author_id, summary, completion_rate, repeat_rate, evaluation_avg, viability)
  VALUES ((SELECT family_id FROM t_family), 2026, 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0010',
          'Annual review of CLS-01.', 72, 8, 4.2, 1.4)
  RETURNING id
) SELECT id FROM ins;

SELECT pg_temp.as_user('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0012', true, true);
CREATE TEMP TABLE t_page AS
SELECT content.create_page('fees-and-dates','Fees and dates', true) AS id;
SELECT content.add_block((SELECT id FROM t_page), 0, 'data', 'fees', NULL);
SELECT content.add_block((SELECT id FROM t_page), 1, 'data', 'dates', NULL);
CREATE TEMP TABLE t_editorial_page AS
SELECT content.create_page('about-innovasci','About InnovaSci', false) AS id;
SELECT content.add_block((SELECT id FROM t_editorial_page), 0, 'editorial', NULL, 'Our editorial introduction.');
SELECT content.publish_page((SELECT id FROM t_editorial_page));

-- Match hashes for the anti-abuse check.
SELECT pg_temp.as_user('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0013', true, true);
SELECT alumni.record_match_hash('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0003','email','shared-identity@example.test');
SELECT alumni.record_match_hash('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0015','email','shared-identity@example.test');

-- ============================================================
-- H: NOTIFICATION PIPELINE
-- ============================================================
SELECT is((SELECT count(*) FROM comms.templates WHERE status='approved'), 23::bigint,
  'H: the approved notification template library is seeded');

SELECT pg_temp.as_user('00000000-0000-0000-0000-000000000001', true, true);
CREATE TEMP TABLE t_ev_crit AS
SELECT comms.enqueue_event('platform.incident.critical',
  '{"incident":"INC-1","name":"Hannah"}'::jsonb, 'critical',
  'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0001', 'platform.incident.critical', 'crit-1') AS id;
SELECT comms.dispatch_outbox();
SELECT is((SELECT count(*) FROM comms.messages WHERE outbox_id=(SELECT id FROM t_ev_crit)), 2::bigint,
  'H: a critical alert creates an email and an SMS');
SELECT is((SELECT array_agg(channel::text ORDER BY channel) FROM comms.messages WHERE outbox_id=(SELECT id FROM t_ev_crit)),
  ARRAY['email','sms'], 'H: the critical alert uses both email and SMS');
SELECT is((SELECT count(*) FROM comms.deliveries d
           JOIN comms.messages m ON m.id = d.message_id
           WHERE m.outbox_id=(SELECT id FROM t_ev_crit) AND d.status='queued'), 2::bigint,
  'H: both critical channels are queued');

CREATE TEMP TABLE t_ev_zz AS
SELECT comms.enqueue_event('platform.incident.critical',
  '{"incident":"INC-2","name":"Zara"}'::jsonb, 'critical',
  'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0014', 'platform.incident.critical', 'crit-2') AS id;
SELECT comms.dispatch_outbox();
SELECT is((SELECT array_agg(channel::text ORDER BY channel) FROM comms.messages WHERE outbox_id=(SELECT id FROM t_ev_zz)),
  ARRAY['email','in_portal'], 'H: an unsupported SMS country falls back to email and in-portal');
SELECT is((SELECT count(*) FROM comms.notifications n JOIN comms.messages m ON m.id=n.message_id
           WHERE m.outbox_id=(SELECT id FROM t_ev_zz)), 1::bigint,
  'H: the in-portal fallback creates a notification');

CREATE TEMP TABLE t_ev_missing AS
SELECT comms.enqueue_event('platform.incident.critical',
  '{"name":"No incident"}'::jsonb, 'critical',
  'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0001', 'platform.incident.critical', 'crit-missing') AS id;
SELECT comms.dispatch_outbox();
SELECT is((SELECT count(*) FROM comms.messages WHERE outbox_id=(SELECT id FROM t_ev_missing)), 0::bigint,
  'H: a message with an unresolved merge field is not sent');
SELECT ok((SELECT count(*) FROM comms.dead_letters WHERE outbox_id=(SELECT id FROM t_ev_missing)) = 1,
  'H: the unresolved merge field goes to dead letters');
SELECT ok((SELECT last_error FROM platform.outbox WHERE id=(SELECT id FROM t_ev_missing)) LIKE '%unresolved merge field%',
  'H: the outbox records the unresolved merge field');

SELECT comms.dispatch_outbox();
SELECT is((SELECT count(*) FROM comms.messages WHERE outbox_id=(SELECT id FROM t_ev_crit)), 2::bigint,
  'H: replaying an event keeps one message per channel');

CREATE TEMP TABLE t_unknown_event AS
SELECT comms.enqueue_event('unknown.event', '{"name":"Nobody"}'::jsonb, 'transactional',
  'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0001', NULL, 'unknown-1') AS id;
SELECT comms.dispatch_outbox();
SELECT ok((SELECT count(*) FROM comms.dead_letters WHERE outbox_id=(SELECT id FROM t_unknown_event)) = 1,
  'H: an event without an approved template is dead-lettered');

-- Marketing consent, then an unsubscribe suppression.
SELECT pg_temp.as_user('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0001', false, false);
SELECT platform.record_consent('marketing');
SELECT pg_temp.as_user('00000000-0000-0000-0000-000000000001', true, true);
SELECT comms.record_bounce('email','h-student1@example.test','unsubscribe');

CREATE TEMP TABLE t_ev_legal AS
SELECT comms.enqueue_event('assessment.conduct.opened', '{"reference":"CASE-1"}'::jsonb,
  'legal','aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0001','assessment.conduct.opened','legal-1') AS id;
SELECT comms.dispatch_outbox();
SELECT is((SELECT d.status::text FROM comms.deliveries d JOIN comms.messages m ON m.id=d.message_id
           WHERE m.outbox_id=(SELECT id FROM t_ev_legal) AND d.channel='email'), 'queued',
  'H: a legal message ignores a marketing unsubscribe');
SELECT is((SELECT stream FROM comms.messages WHERE outbox_id=(SELECT id FROM t_ev_legal) AND channel='email'),
  'transactional', 'H: legal mail uses the transactional stream');

CREATE TEMP TABLE t_ev_run AS
SELECT comms.enqueue_event('assessment.result.published', '{"reference":"RES-1"}'::jsonb,
  'run_status','aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0001','assessment.result.published','run-1') AS id;
SELECT comms.dispatch_outbox();
SELECT is((SELECT d.status::text FROM comms.deliveries d JOIN comms.messages m ON m.id=d.message_id
           WHERE m.outbox_id=(SELECT id FROM t_ev_run) AND d.channel='email'), 'queued',
  'H: a run-status message ignores a marketing unsubscribe');

CREATE TEMP TABLE t_ev_marketing AS
SELECT comms.enqueue_event('comms.marketing.newsletter', '{"name":"Hannah"}'::jsonb,
  'marketing','aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0001','comms.marketing.newsletter','mkt-1') AS id;
SELECT comms.dispatch_outbox();
SELECT is((SELECT d.status::text FROM comms.deliveries d JOIN comms.messages m ON m.id=d.message_id
           WHERE m.outbox_id=(SELECT id FROM t_ev_marketing)), 'suppressed',
  'H: an unsubscribed address receives no marketing');

-- A consenting student receives marketing with an unsubscribe link.
SELECT pg_temp.as_user('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0002', false, false);
SELECT platform.record_consent('marketing');
SELECT pg_temp.as_user('00000000-0000-0000-0000-000000000001', true, true);
CREATE TEMP TABLE t_ev_marketing2 AS
SELECT comms.enqueue_event('comms.marketing.newsletter', '{"name":"Henry"}'::jsonb,
  'marketing','aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0002','comms.marketing.newsletter','mkt-2') AS id;
SELECT comms.dispatch_outbox();
SELECT ok((SELECT m.body LIKE '%Unsubscribe: %' FROM comms.messages m WHERE m.outbox_id=(SELECT id FROM t_ev_marketing2)),
  'H: every marketing message carries an unsubscribe link');
SELECT ok((SELECT m.unsubscribe_token IS NOT NULL FROM comms.messages m WHERE m.outbox_id=(SELECT id FROM t_ev_marketing2)),
  'H: the unsubscribe link carries a token');
SELECT is((SELECT bool_and(stream='broadcast') FROM comms.messages WHERE outbox_id=(SELECT id FROM t_ev_marketing2)),
  true, 'H: marketing uses a separate broadcast stream');
SELECT comms.unsubscribe((SELECT m.unsubscribe_token FROM comms.messages m WHERE m.outbox_id=(SELECT id FROM t_ev_marketing2)));

CREATE TEMP TABLE t_ev_marketing3 AS
SELECT comms.enqueue_event('comms.marketing.newsletter', '{"name":"Henry"}'::jsonb,
  'marketing','aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0002','comms.marketing.newsletter','mkt-3') AS id;
SELECT comms.dispatch_outbox();
SELECT is((SELECT d.status::text FROM comms.deliveries d JOIN comms.messages m ON m.id=d.message_id
           WHERE m.outbox_id=(SELECT id FROM t_ev_marketing3)), 'suppressed',
  'H: after unsubscribing the person receives no marketing');

-- A hard bounce suppresses every class.
SELECT comms.record_bounce('email','h-student1@example.test','bounce');
CREATE TEMP TABLE t_ev_bounce AS
SELECT comms.enqueue_event('finance.payment.received', '{"reference":"PAY-1"}'::jsonb,
  'transactional','aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0001','finance.payment.received','bounce-1') AS id;
SELECT comms.dispatch_outbox();
SELECT is((SELECT d.status::text FROM comms.deliveries d JOIN comms.messages m ON m.id=d.message_id
           WHERE m.outbox_id=(SELECT id FROM t_ev_bounce) AND d.channel='email'), 'suppressed',
  'H: a bounced address is not sent to again');

SELECT ok(NOT EXISTS (
  SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
  WHERE n.nspname NOT IN ('pg_catalog','information_schema')
    AND p.proname IN ('send_email','send_sms')
), 'H: no group can send email or SMS outside the outbox');

-- ============================================================
-- H: ALUMNI AND REFERRAL
-- ============================================================
SELECT is((SELECT count(*) FROM alumni.alumni_profiles
           WHERE person_id='aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0003'), 1::bigint,
  'H: issuing a certificate records the graduate as an alumnus');
SELECT is((SELECT count(*) FROM alumni.referral_codes
           WHERE person_id='aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0003'), 1::bigint,
  'H: the alumnus receives one referral code');

SELECT pg_temp.as_user('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0003', false, false);
SELECT ok((SELECT count(*) FROM api.my_issued_documents) > 0,
  'H: an alumnus keeps access to the issued certificate');
SELECT is((SELECT status::text FROM core.profiles
           WHERE user_id='aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0003'), 'active',
  'H: the alumnus account stays active');
SELECT ok(EXISTS (SELECT 1 FROM admissions.student_ids
                  WHERE person_id='aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0003'),
  'H: the alumnus keeps the student record and student access');

CREATE TEMP TABLE t_dir_consent AS SELECT platform.record_consent('alumni_directory') AS id;
SELECT alumni.opt_in_directory('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0003',(SELECT id FROM t_dir_consent));
SELECT pg_temp.as_user('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0002', false, false);
SELECT ok(EXISTS (SELECT 1 FROM api.alumni_directory
                  WHERE user_id='aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0003'),
  'H: the alumni directory shows an opted-in alumnus');
SELECT pg_temp.as_user('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0003', false, false);
SELECT alumni.opt_out_directory('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0003');
SELECT pg_temp.as_user('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0002', false, false);
SELECT ok(NOT EXISTS (SELECT 1 FROM api.alumni_directory
                      WHERE user_id='aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0003'),
  'H: opting out removes the alumnus from the directory');

SELECT pg_temp.as_user('00000000-0000-0000-0000-000000000001', true, true);
CREATE TEMP TABLE t_code AS
SELECT code FROM alumni.referral_codes WHERE person_id='aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0003';

CREATE TEMP TABLE t_click1 AS
SELECT alumni.register_referral_click((SELECT code FROM t_code),
  'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0004','{}'::jsonb) AS r;
SELECT is((SELECT r->>'status' FROM t_click1), 'attributed',
  'H: a new person is attributed to the referral code');

SELECT is((alumni.register_referral_click((SELECT code FROM t_code),
  'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0003'))->>'reason', 'self_referral',
  'H: an alumnus cannot refer themselves');

SELECT is((alumni.register_referral_click((SELECT code FROM t_code),
  'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0005'))->>'reason', 'existing_student',
  'H: a person with an existing student record is blocked');

CREATE TEMP TABLE t_click_match AS
SELECT alumni.register_referral_click((SELECT code FROM t_code),
  'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0015','{}'::jsonb) AS r;
SELECT is((SELECT r->>'status' FROM t_click_match), 'blocked_review',
  'H: a matching identity hash blocks the referral');
SELECT ok(EXISTS (SELECT 1 FROM alumni.referral_reviews
                  WHERE referred_id='aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0015' AND status='open'),
  'H: a blocked referral is queued for review');

CREATE OR REPLACE FUNCTION pg_temp.make_enrolment(
  p_person uuid,
  p_status admissions.enrolment_status,
  p_paid timestamptz
)
RETURNS uuid LANGUAGE plpgsql AS $$
DECLARE
  v_app uuid;
  v_offer uuid;
  v_enrol uuid;
BEGIN
  INSERT INTO admissions.applications (applicant_id, family_id, level_run_id, entry_level, status)
  VALUES (p_person,(SELECT family_id FROM t_family),(SELECT id FROM t_run),'beginner','admitted')
  RETURNING id INTO v_app;
  INSERT INTO admissions.offers (application_id, applicant_id, sent_at, expires_at, accepted_at,
                                 terms_version, weekly_effort_hours)
  VALUES (v_app, p_person, now()-interval '40 days', now()+interval '20 days',
          now()-interval '35 days', '2026-11-27', 8)
  RETURNING id INTO v_offer;
  INSERT INTO admissions.enrolments (student_id, application_id, offer_id, programme_id, family_id,
                                     level_run_id, status, first_installment_paid_at)
  VALUES (p_person, v_app, v_offer, (SELECT programme_id FROM t_family),
          (SELECT family_id FROM t_family), (SELECT id FROM t_run), p_status, p_paid)
  RETURNING id INTO v_enrol;
  RETURN v_enrol;
END;
$$;

CREATE TEMP TABLE t_enrol1 AS
SELECT alumni.record_referral_event((SELECT code FROM t_code),
  'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0004','enrol') AS id;
SELECT is((alumni.release_referral_credit((SELECT id FROM t_enrol1)))->>'reason',
  'payment_not_cleared', 'H: a credit is held until the first payment clears');

SELECT pg_temp.make_enrolment('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0004','active',now());
SELECT is((alumni.release_referral_credit((SELECT id FROM t_enrol1)))->>'reason',
  'refund_window_open', 'H: a credit is held during the refund window');

UPDATE admissions.enrolments SET first_installment_paid_at = now() - interval '30 days'
WHERE student_id='aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0004';
CREATE TEMP TABLE t_credit1 AS
SELECT alumni.release_referral_credit((SELECT id FROM t_enrol1)) AS r;
SELECT is((SELECT r->>'status' FROM t_credit1), 'issued',
  'H: a qualifying referral credit is issued');
SELECT is((SELECT amount_minor FROM alumni.referral_credits
           WHERE referrer_id='aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0003'
             AND referred_id='aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0004'), 5000::bigint,
  'H: the referral credit amount is data');
SELECT is((SELECT expires_on FROM alumni.referral_credits
           WHERE referrer_id='aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0003'
             AND referred_id='aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0004'),
  (SELECT (issued_at::date + interval '12 months')::date FROM alumni.referral_credits
   WHERE referrer_id='aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0003'
     AND referred_id='aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0004'),
  'H: the referral credit expires after twelve months');
SELECT is((alumni.release_referral_credit((SELECT id FROM t_enrol1)))->>'status', 'issued',
  'H: releasing the same credit twice returns the issued credit');

SELECT alumni.register_referral_click((SELECT code FROM t_code),
  'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0006','{}'::jsonb);
SELECT pg_temp.make_enrolment('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0006','withdrawn',now()-interval '30 days');
CREATE TEMP TABLE t_enrol3 AS
SELECT alumni.record_referral_event((SELECT code FROM t_code),
  'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0006','enrol') AS id;
SELECT is((alumni.release_referral_credit((SELECT id FROM t_enrol3)))->>'status', 'voided',
  'H: a refund inside the refund window voids the credit');

INSERT INTO auth.users (id, instance_id, aud, role, email, email_confirmed_at, raw_app_meta_data, raw_user_meta_data)
VALUES ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0018','00000000-0000-0000-0000-000000000000','authenticated','authenticated','h-referred6@example.test',now(),'{}','{}')
ON CONFLICT (id) DO NOTHING;
INSERT INTO core.profiles (user_id, legal_name, kind, status, country_code)
VALUES ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0018','Nora Phone','applicant','active','NG')
ON CONFLICT (user_id) DO NOTHING;
SELECT pg_temp.as_user('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0013', true, true);
SELECT alumni.record_match_hash('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0003','phone','+2348000000003');
SELECT alumni.record_match_hash('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0018','phone','+2348000000003');
SELECT pg_temp.as_user('00000000-0000-0000-0000-000000000001', true, true);
SELECT is((alumni.register_referral_click((SELECT code FROM t_code),
  'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0018','{}'::jsonb))->>'match_kind', 'phone',
  'H: a matching phone hash blocks the referral');

SELECT alumni.register_referral_click((SELECT code FROM t_code),
  'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0017','{}'::jsonb);
SELECT pg_temp.make_enrolment('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0017','active',now()-interval '30 days');
CREATE TEMP TABLE t_enrol5 AS
SELECT alumni.record_referral_event((SELECT code FROM t_code),
  'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0017','enrol') AS id;
INSERT INTO alumni.referral_credits
  (referrer_id, referred_id, amount_minor, currency, status, expires_on, programme_id, intake_id)
SELECT 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0003', u, 5000, 'NGN', 'issued',
       current_date + interval '12 months', (SELECT programme_id FROM t_family), (SELECT id FROM t_intake)
FROM unnest(ARRAY[
  'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0002'::uuid,
  'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0005'::uuid,
  'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0014'::uuid,
  'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0015'::uuid
]) u;
SELECT is((alumni.release_referral_credit((SELECT id FROM t_enrol5)))->>'reason', 'cap_reached',
  'H: the sixth referral credit in an intake is refused');

SELECT pg_temp.as_user('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0003', false, false);
SELECT ok((SELECT count(*) FROM api.my_referral_credits WHERE status='issued') >= 1,
  'H: the alumnus sees the issued referral credit');

-- ============================================================
-- H: CAREERS AND EMPLOYERS
-- ============================================================
SELECT pg_temp.as_user('00000000-0000-0000-0000-000000000001', true, true);
CREATE TEMP TABLE t_partner2 AS
WITH ins AS (
  INSERT INTO careers.partners (name, contact_email, terms_version, terms_accepted_at, status)
  VALUES ('Other Corp','other@corp.test','2026-11-27',now(),'verified')
  RETURNING id
) SELECT id FROM ins;
INSERT INTO careers.opportunities (partner_id, kind, title, description, status, approved_by, approved_at)
VALUES ((SELECT id FROM t_partner2),'job','Other approved role','Visible to students only','approved',
        'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0009',now());

SELECT pg_temp.as_user('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0007', false, false);
SET LOCAL ROLE authenticated;
SELECT is((SELECT count(*) FROM credentials.portfolio_items), 1::bigint,
  'H: an employer sees only the portfolio item shared with employers');
SELECT is((SELECT count(*) FROM careers.opportunities), 3::bigint,
  'H: an employer sees only its own opportunities');
SELECT is((SELECT count(*) FROM api.partner_applications), 1::bigint,
  'H: an employer sees applications to its own opportunity');
RESET ROLE;

SELECT ok(NOT EXISTS (
  SELECT 1 FROM information_schema.columns
  WHERE table_schema='api' AND table_name='partner_applications'
    AND column_name IN ('email','phone','contact_email')
), 'H: the employer application view has no student contact details');

SELECT pg_temp.as_user('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0001', false, false);
SET LOCAL ROLE authenticated;
SELECT is((SELECT count(*) FROM careers.opportunities), 2::bigint,
  'H: a student sees approved opportunities only');
SELECT is((SELECT count(*) FROM api.my_opportunity_applications), 1::bigint,
  'H: a student sees their own application');
RESET ROLE;

SELECT credentials.withdraw_portfolio_item((SELECT id FROM t_item));
SELECT pg_temp.as_user('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0007', false, false);
SET LOCAL ROLE authenticated;
SELECT is((SELECT count(*) FROM credentials.portfolio_items), 0::bigint,
  'H: withdrawing consent removes employer access to the item');
RESET ROLE;

SELECT pg_temp.as_user('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0009', true, true);
CREATE TEMP TABLE t_slot AS
WITH ins AS (
  INSERT INTO careers.guidance_slots (officer_id, starts_at, ends_at, capacity, mode)
  VALUES ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0009', now()+interval '1 day',
          now()+interval '1 day 1 hour', 1, 'video')
  RETURNING id
) SELECT id FROM ins;
SELECT pg_temp.as_user('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0001', false, false);
SELECT careers.book_guidance((SELECT id FROM t_slot));
SELECT is((SELECT count(*) FROM api.my_guidance_bookings), 1::bigint,
  'H: a student books a career guidance slot');
SELECT pg_temp.as_user('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0002', false, false);
SELECT throws_ok($$ SELECT careers.book_guidance((SELECT id FROM t_slot)) $$,
  '23514', NULL, 'H: a full guidance slot cannot be overbooked');

SELECT pg_temp.as_user('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0009', true, true);
SELECT careers.record_portfolio_review('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0001',
  (SELECT programme_id FROM t_family),'ready','Strong portfolio');
SELECT pg_temp.as_user('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0001', false, false);
SELECT is((SELECT count(*) FROM api.my_portfolio_reviews), 1::bigint,
  'H: a student sees the career portfolio review');

-- ============================================================
-- H: SUPPORT, WELLBEING AND STUDENT VOICE
-- ============================================================
SELECT ok((SELECT conduct_case_id IS NOT NULL FROM support.tickets WHERE id=(SELECT id FROM t_ticket)),
  'H: a conduct allegation becomes a conduct case');
SELECT ok((SELECT sla_due_at <= created_at + interval '2 days' FROM support.tickets WHERE id=(SELECT id FROM t_ticket)),
  'H: a conduct ticket has a two-day acknowledgement target');

SELECT pg_temp.as_user('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0008', true, true);
SELECT support.acknowledge_ticket((SELECT id FROM t_ticket));
SELECT is((SELECT status FROM support.tickets WHERE id=(SELECT id FROM t_ticket)), 'acknowledged',
  'H: support acknowledges the ticket');

CREATE TEMP TABLE t_lookups_before AS SELECT count(*) AS n FROM support.lookups;
SELECT support.lookup_student('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0001','Helping with a ticket');
SELECT is((SELECT count(*) FROM support.lookups), (SELECT n + 1 FROM t_lookups_before),
  'H: every student lookup is logged');
SELECT ok(NOT (support.lookup_student('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0001','Second check') ? 'grades'),
  'H: the support lookup does not expose grades');

SELECT throws_ok($$ SELECT assessment.correct_mark(gen_random_uuid(), 90, 'Support edit') $$,
  '42501', NULL, 'H: support cannot edit a grade');
SELECT ok(NOT EXISTS (
  SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
  WHERE n.nspname='support' AND p.proname ILIKE '%create_account%'
), 'H: support has no account-creation function');

SELECT is((SELECT count(*) FROM support.wellbeing_resources WHERE active), 4::bigint,
  'H: wellbeing resources are published');
SELECT ok(NOT EXISTS (SELECT 1 FROM support.wellbeing_resources WHERE review_due <= reviewed_at),
  'H: every wellbeing resource has a review date');

SELECT pg_temp.as_user('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0001', false, false);
SELECT support.choose_rep((SELECT id FROM t_run),'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0001','2026-T1');
SELECT pg_temp.as_user('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0008', true, true);
SELECT support.record_rep_meeting((SELECT id FROM t_run), CURRENT_DATE, 'Students raised timetable concerns.');
SELECT is((SELECT count(*) FROM support.student_reps WHERE level_run_id=(SELECT id FROM t_run)), 1::bigint,
  'H: a student representative is recorded');
SELECT is((SELECT count(*) FROM support.rep_meetings WHERE level_run_id=(SELECT id FROM t_run)), 1::bigint,
  'H: a representative meeting is recorded');

-- ============================================================
-- H: REPORTS
-- ============================================================
SELECT is((SELECT count(*) FROM api.report_completion), 0::bigint,
  'H: a report cell below the minimum size shows nothing');

INSERT INTO platform.settings (key, value, scope_type, scope_id, effective_from, set_by, reason)
VALUES ('reporting.min_cell','1',NULL,NULL,now(),'00000000-0000-0000-0000-000000000001','test min cell');

SELECT pg_temp.as_user('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0011', true, true);
SELECT ok((SELECT count(*) FROM api.report_completion) > 0,
  'H: a programme lead sees their own family report');
SELECT pg_temp.as_user('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0016', true, true);
SELECT is((SELECT count(*) FROM api.report_completion), 0::bigint,
  'H: a programme lead does not see another family report');
SELECT pg_temp.as_user('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0010', true, true);
SELECT ok((SELECT count(*) FROM api.report_completion) > 0,
  'H: the academic director sees the report');
SELECT ok((SELECT count(*) FROM api.report_applications_by_source) > 0,
  'H: the applications-by-source report returns rows');

DELETE FROM platform.settings
WHERE key='reporting.min_cell' AND set_by='00000000-0000-0000-0000-000000000001'
  AND reason='test min cell';

-- ============================================================
-- H: GOVERNANCE
-- ============================================================
SELECT is((SELECT count(*) FROM governance.kpis WHERE active), 8::bigint,
  'H: the governance KPI targets are seeded');
SELECT pg_temp.as_user('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0011', true, true);
SELECT throws_ok($$ SELECT governance.update_kpi('completion_rate', 99) $$,
  '42501', NULL, 'H: a programme lead cannot change a KPI target');
SELECT pg_temp.as_user('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0010', true, true);
SELECT governance.update_kpi('completion_rate', 75);
SELECT is((SELECT target FROM governance.kpis WHERE code='completion_rate'), 75::numeric,
  'H: the academic director changes a KPI target');

SELECT throws_ok($$ SELECT governance.sign_annual_review((SELECT id FROM t_review)) $$,
  '23514', NULL, 'H: an annual review without a tracked action cannot be signed');
SELECT governance.add_review_action((SELECT id FROM t_review),'Revise the tutorial plan',
  'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0011', CURRENT_DATE + 60);
SELECT governance.sign_annual_review((SELECT id FROM t_review));
SELECT is((SELECT status FROM governance.annual_reviews WHERE id=(SELECT id FROM t_review)), 'signed',
  'H: the signed annual review is complete');
SELECT is((SELECT signed_by FROM governance.annual_reviews WHERE id=(SELECT id FROM t_review)),
  'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0010', 'H: the academic director signs the review');
SELECT ok((SELECT count(*) FROM governance.review_actions WHERE review_id=(SELECT id FROM t_review)) >= 1,
  'H: the annual review has tracked actions');

SELECT ok(governance.log_risk('Single tutor dependency','high','Cross-train a second tutor',
  'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0010', CURRENT_DATE + 30) IS NOT NULL,
  'H: a risk is added to the risk register');

SELECT ok(governance.policy_review_reminders() >= 1,
  'H: a due policy produces a review reminder');
SELECT ok(EXISTS (SELECT 1 FROM platform.outbox WHERE event_type='governance.policy.review_due'),
  'H: the policy reminder enters the one outbox');

-- ============================================================
-- H: PUBLIC SITE CONTENT
-- ============================================================
SELECT pg_temp.as_user('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaa0012', true, true);
SELECT throws_ok($$ SELECT content.add_block((SELECT id FROM t_page), 2, 'editorial', NULL, 'Override fees') $$,
  '23514', NULL, 'H: a data-rendered page refuses an editorial override');
SELECT throws_ok($$ SELECT content.add_block((SELECT id FROM t_page), 2, 'data', 'not_a_key', NULL) $$,
  '23514', NULL, 'H: a data block must use an approved data key');
SELECT content.publish_page((SELECT id FROM t_page));
CREATE TEMP TABLE t_draft_page AS
SELECT content.create_page('draft-page','Draft page', false) AS id;

SELECT set_config('request.jwt.claims','{}',true);
SET LOCAL ROLE anon;
SELECT ok(EXISTS (SELECT 1 FROM api.public_pages WHERE slug = 'fees-and-dates'),
  'H: the public site lists a published page');
SELECT is((SELECT count(*) FROM api.public_pages WHERE slug = 'draft-page'), 0::bigint,
  'H: a draft page is not public');
SELECT is((SELECT count(*) FROM api.public_page_blocks WHERE slug='fees-and-dates'), 2::bigint,
  'H: a data-rendered page publishes its data blocks');
SELECT ok(NOT EXISTS (SELECT 1 FROM api.public_page_blocks WHERE slug='draft-page'),
  'H: a draft page is not public');
SELECT is((SELECT array_agg(data_key ORDER BY position) FROM api.public_page_blocks WHERE slug='fees-and-dates'),
  ARRAY['fees','dates'], 'H: the public page renders fee and date data by key');
RESET ROLE;

SELECT * FROM finish();
ROLLBACK;
