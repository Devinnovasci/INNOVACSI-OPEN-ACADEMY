-- H acceptance: the alumni view, the directory, mentorship, chapters, events, giving and
-- the referral programme (D51, D32, CF18, D77).
begin;

select plan(27);

select tests.mk_staff('h3-comms@example.com', 'AlumniCommsOfficer') as comms,
       tests.mk_staff('h3-career@example.com', 'CareerServicesOfficer') as career,
       tests.mk_staff('h3-fin@example.com', 'FinanceOfficer') as fin,
       tests.mk_staff('h3-reg@example.com', 'Registrar') as reg,
       tests.mk_staff('h3-ad@example.com', 'AcademicDirector') as ad
\gset

select p.id as programme
  from catalogue.programmes p
  join catalogue.programme_families f on f.id = p.family_id
 where f.code = 'CLS-04'
\gset
select tests.mk_run(:'ad', :'reg', :'programme', tests.monday_after(70)) as run1 \gset
select tests.mk_student('h3-s1@example.com', :'run1') as s1 \gset
select tests.mk_student('h3-s2@example.com', :'run1') as s2 \gset
select tests.mk_profile('h3-referred@example.com', 'student', 'invited') as referred \gset

-- The certificate is the trigger: a graduate becomes an alumnus (D51).
select tests.logout();
insert into credentials.documents (document_type, person_id, holder_name, reference, fiscal_year,
                                   status, programme_id, level_run_id, level, issued_by)
values ('certificate', :'s1', 'Alumni One', 'CERT-H3-0001', extract(year from now())::int,
        'issued', :'programme', :'run1', 'advanced', :'reg') returning id as cert \gset

select is(engage.job_alumni_activation(), 1, 'H-AC: an issued certificate activates the alumnus (D51)');
select is(engage.job_alumni_activation(), 0, 'H-AC: activation is idempotent (D51)');

select tests.login(:'s1');
select ok((engage.alumni_view() -> 'documents') @> jsonb_build_array(jsonb_build_object('type', 'certificate')),
          'H-AC: the alumni view shows the certificate (D51)');
select ok(engage.alumni_view() -> 'profile' ->> 'email' = 'h3-s1@example.com',
          'H-AC: the alumni view carries the profile (D51)');

-- The referral code is issued once per alumnus (D37).
select engage.referral_code() as code \gset
select is(engage.referral_code(), :'code', 'H-AC: an alumnus has one referral code (D37)');

-- Directory consent is explicit and revocable (D32).
select engage.set_consent('directory', true);
select is(engage.has_consent(:'s1', 'directory'), true,
          'H-AC: the directory needs the alumnus consent (D32)');
select tests.login(:'comms');
select engage.create_chapter('country', 'Nigeria', 'NG') as chapter \gset
select engage.approve_chapter(:'chapter', :'s1');
select tests.login(:'s1');
select engage.join_chapter(:'chapter');
select is((select count(*)::int from engage.directory('NG')), 1,
          'H-AC: a consenting alumnus with a chapter is in the directory (D32)');
select engage.set_consent('directory', false);
select is((select count(*)::int from engage.directory('NG')), 0,
          'H-AC: a withdrawn directory consent removes the alumnus (D32)');

-- Mentorship: 12 weeks, at most 3 students, one mentor per student (CF18).
select engage.mentor_opt_in(null, 1);
select tests.login(:'career');
select engage.match_mentor(:'s2', :'s1') as mentorship \gset
select is((select ends_on - starts_on from engage.mentorships where id = :'mentorship'), 84,
          'H-AC: a mentorship runs for 12 weeks (CF18)');
select throws_ok(format('select engage.match_mentor(%L, %L)', :'s2', :'s1'),
                 '23514', null, 'H-AC: a mentor takes at most the capacity they offered (CF18)');
select tests.login(:'s1');
select is((select count(*)::int from engage.mentorships where mentor = :'s1'), 1,
          'H-AC: the mentor sees their mentorship (CF18)');

-- Alumni events and their RSVP (CF18).
select tests.login(:'comms');
select engage.create_alumni_event('reunion', 'First reunion', now() + interval '30 days',
                                  120, :'chapter') as event1 \gset
select tests.login(:'s1');
select engage.rsvp_event(:'event1', 'going');
select is((select count(*)::int from engage.event_rsvps where event = :'event1'), 1,
          'H-AC: an alumnus answers an invitation (CF18)');

-- A gift enters the scholarship fund and never touches fees (CF18).
select tests.logout();
select engage.record_gift(250000, 'h3-gift-1', null, 'donor@example.com', 'A Donor') as gift \gset
select tests.login(:'fin');
select engage.confirm_gift(:'gift') as fund \gset
select is((select balance from finance.sponsor_funds where id = :'fund'), 250000::numeric,
          'H-AC: a confirmed gift enters a sponsor fund (CF18)');
select is((select status from engage.gifts where id = :'gift'), 'confirmed'::engage.gift_status,
          'H-AC: the gift is recorded as confirmed (CF18)');

-- Referrals: tracked, attributed, verified, and blocked when abused (D77).
select tests.login(:'s1');
select engage.track_referral(:'code', 'clicked', 'h3-referred@example.com');
select is((select count(*)::int from engage.referral_events where code = :'code'), 1,
          'H-AC: a referral click is tracked (D37)');
select engage.register_referral(:'code', :'referred') as attr \gset
select is((select status from engage.referral_attributions where id = :'attr'),
          'tracked'::engage.referral_status,
          'H-AC: a valid referral is tracked (D77)');
select is((select count(*)::int from finance.referrals where referrer = :'s1' and referred = :'referred'), 1,
          'H-AC: the referral enters the credit ledger of F (D77)');
select engage.register_referral(:'code', :'s1') as self_attr \gset
select is((select status from engage.referral_attributions where id = :'self_attr'),
          'blocked'::engage.referral_status,
          'H-AC: a person cannot refer themselves (D77)');
select is((select block_reason from engage.referral_attributions where id = :'self_attr'),
          'self-referral',
          'H-AC: a blocked referral is recorded for review (D77)');
select engage.register_referral(:'code', :'s2') as old_attr \gset
select is((select status from engage.referral_attributions where id = :'old_attr'),
          'blocked'::engage.referral_status,
          'H-AC: only new people can be referred (D77)');

-- Verification waits for enrolment, payment and the refund window (D77).
select tests.login(:'comms');
select throws_ok(format('select engage.verify_referral(%L)', :'attr'),
                 '23514', null, 'H-AC: a referral is verified only after enrolment (D77)');

select tests.logout();
insert into admissions.persons (student_id, user_id, full_name, country_code)
values ('ISO-H3-1', :'referred', 'Referred One', 'NG');
insert into admissions.enrolments (person_id, programme_id, admission_number, intake_year, entry_route, level_run_id)
values ('ISO-H3-1', :'programme', 'ISO-H3-A-0001', extract(year from current_date)::int, 'standard', :'run1');
insert into catalogue.student_level_progress (student_id, programme_id, level, level_run_id, result,
                                              status, access, orientation_completed_at)
values (:'referred', :'programme', 'beginner', :'run1', 'in_progress', 'active', 'full', now());
insert into core.student_security (user_id, second_factor_enrolled_at)
values (:'referred', now());

select tests.login(:'fin');
select finance.create_invoice(:'referred', :'run1', 'beginner', 'NGN') as inv \gset
select finance.record_payment(:'inv', 'paystack', 'h3-ref-1', 50000, 'NGN') as pay \gset
select tests.logout();
update finance.payments set paid_at = now() - interval '30 days' where id = :'pay';

select tests.login(:'comms');
select is(engage.verify_referral(:'attr'), 'verified'::engage.referral_status,
          'H-AC: a paid referral is verified after the refund window (D77)');
select is((select status from engage.referral_attributions where id = :'attr'),
          'verified'::engage.referral_status,
          'H-AC: the attribution records the verification (D77)');
select tests.logout();
select is((select count(*)::int from core.outbox where event_name = 'referral.verified'), 1,
          'H-AC: H hands the verified referral to F as an event (D77)');
select tests.login(:'comms');
select is(engage.job_referral_verify(), 0, 'H-AC: the job does not verify twice (D77)');

-- A refund inside the window voids the credit (D77).
select tests.logout();
insert into finance.refunds (payment_id, band, amount, currency, status, reason)
values (:'pay', 'half', 25000, 'NGN', 'approved', 'Refund inside the window');
select tests.login(:'comms');
select engage.void_referral(:'attr', 'refund inside the refund window');
select is((select status from engage.referral_attributions where id = :'attr'),
          'voided'::engage.referral_status,
          'H-AC: confirmed abuse or a refund voids the referral (D77)');

select tests.login(:'reg');
select throws_ok(format('select engage.verify_referral(%L)', :'attr'),
                 '42501', null, 'H-AC: only the Alumni and Communications Officer verifies a referral (D77)');

select * from finish();
rollback;
