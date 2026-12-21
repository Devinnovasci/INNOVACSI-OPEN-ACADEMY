-- H acceptance: ceremonies, official communications, the public site and the reports and
-- governance of §10A and CF14.
begin;

select plan(34);

select tests.mk_staff('h4-comms@example.com', 'AlumniCommsOfficer') as comms,
       tests.mk_staff('h4-support@example.com', 'Support') as support,
       tests.mk_staff('h4-reg@example.com', 'Registrar') as reg,
       tests.mk_staff('h4-ad@example.com', 'AcademicDirector') as ad,
       tests.mk_staff('h4-fin@example.com', 'FinanceOfficer') as fin
\gset

select p.id as programme, p.family_id as family
  from catalogue.programmes p
  join catalogue.programme_families f on f.id = p.family_id
 where f.code = 'CLS-04'
\gset
select tests.mk_run(:'ad', :'reg', :'programme', tests.monday_after(70)) as run1 \gset
select tests.mk_student('h4-s1@example.com', :'run1') as s1 \gset

-- CF19: the welcome ceremony records the Community Code and integrity acknowledgement.
select tests.login(:'ad');
select engage.create_ceremony('welcome', now() + interval '14 days', null, :'run1') as welcome \gset
select tests.login(:'s1');
select throws_ok(format('select engage.acknowledge_ceremony(%L, true, false)', :'welcome'),
                 '23514', null, 'H-AC: the welcome ceremony needs both acknowledgements (CF19)');
select engage.acknowledge_ceremony(:'welcome', true, true, false);
select is((select count(*)::int from engage.ceremony_attendance
            where ceremony = :'welcome' and person = :'s1'), 1,
          'H-AC: the welcome ceremony acknowledgement is recorded (CF19)');
select is((select count(*)::int from credentials.documents where person_id = :'s1'), 0,
          'H-AC: the ceremony is not a condition of any certificate (CF19)');

-- CF20: numbered circulars on letterhead, with an acknowledgement where required.
select tests.login(:'reg');
select engage.issue_circular('Term dates', 'The term starts on 12 January.', 'all', '{}'::jsonb, true) as circ1 \gset
select is((select number from engage.circulars where id = :'circ1'), 'CIRC-' || extract(year from now())::int || '-001',
          'H-AC: a circular carries a numbered reference (CF20)');
select is((select document_id from engage.circulars where id = :'circ1') is not null, true,
          'H-AC: the circular is issued on letterhead by G (CF20)');
select engage.issue_circular('Second notice', 'A second notice.', 'staff') as circ2 \gset
select is((select number from engage.circulars where id = :'circ2'), 'CIRC-' || extract(year from now())::int || '-002',
          'H-AC: circular numbers run in sequence (CF20)');
select tests.login(:'s1');
select engage.acknowledge_circular(:'circ1');
select is((select count(*)::int from engage.circular_acknowledgements where circular = :'circ1'), 1,
          'H-AC: a required circular records the acknowledgement (CF20)');
select is((select count(*)::int from engage.circulars where id = :'circ2'), 0,
          'H-AC: a staff circular is not shown to a student (CF20)');

-- CF20: a platform banner with severity, audience and dates.
select tests.login(:'comms');
select engage.publish_banner('Portal maintenance', 'The portal is read-only on Sunday.',
                             'warning', 'all') as banner \gset
select tests.logout();
select set_config('role', 'anon', true);
select is((select count(*)::int from engage.active_banners()), 1,
          'H-AC: an active banner reaches the public site (CF20)');
reset role;

-- CF20: news is reviewed before it is published.
select tests.login(:'comms');
select engage.submit_news('news', 'New intake opens', 'Applications for the April intake open.') as news1 \gset
select is((select status from engage.news where id = :'news1'), 'in_review'::engage.publication_status,
          'H-AC: a news item waits for review (CF20)');
select tests.logout();
select set_config('role', 'anon', true);
select is((select count(*)::int from engage.news where id = :'news1'), 0,
          'H-AC: an unpublished item is not on the public site (CF20)');
reset role;
select tests.login(:'comms');
select engage.review_news(:'news1', true);
select tests.logout();
select set_config('role', 'anon', true);
select is((select count(*)::int from engage.news where id = :'news1'), 1,
          'H-AC: a reviewed item is published (CF20)');
reset role;

-- The public pages and the Media and Brand Kit are read-only and public (CF20).
select tests.login(:'comms');
select engage.publish_page('media-brand-kit', 'Media and Brand Kit', 'Use the navy and the Lora type.');
select engage.add_public_person('Dr Ada Obi', 'Academic Director', 'Leads the faculty.');
select tests.logout();
select set_config('role', 'anon', true);
select is((select count(*)::int from engage.public_pages where slug = 'media-brand-kit'), 1,
          'H-AC: a published page is public (CF20)');
select ok(jsonb_array_length(engage.brand_kit() -> 'colours_and_type') > 0,
          'H-AC: the brand kit reads its colours and type from data (CF20)');
select is((select count(*)::int from engage.public_people), 0,
          'H-AC: a person stays off the site until published (CF20)');
reset role;

-- A testimonial is published only with consent (CF20).
select tests.login(:'s1');
select engage.add_testimonial('The programme changed how I work.', 'Student One') as testi \gset
select tests.login(:'comms');
select engage.publish_testimonial(:'testi');
select is((select approved from engage.testimonials where id = :'testi'), true,
          'H-AC: a consented testimonial is published (CF20)');
select tests.login(:'s1');
select engage.set_consent('testimonial', false);
select tests.login(:'comms');
select throws_ok(format('select engage.publish_testimonial(%L)', :'testi'),
                 '23514', null, 'H-AC: a withdrawn consent blocks a testimonial (CF20)');

-- CF12: Support keeps the signposting page; the Academy offers no counselling.
select tests.login(:'support');
select engage.add_signposting('Lagos mental health line', 'support', '0800-000-0000',
                              'https://example.org', 'NG');
select tests.login(:'reg');
select throws_ok($$select engage.add_signposting('X', 'support')$$,
                 '42501', null, 'H-AC: only Support keeps the signposting page (CF12)');

-- CF11: the outcomes survey goes at 6 and 12 months and is optional.
select tests.logout();
insert into credentials.documents (document_type, person_id, holder_name, reference, fiscal_year,
                                   status, programme_id, level_run_id, level, issued_by, issued_at)
values ('certificate', :'s1', 'Graduate One', 'CERT-H4-0001', extract(year from now())::int,
        'issued', :'programme', :'run1', 'advanced', :'reg', now() - interval '13 months')
returning id as cert \gset
select is(engage.job_outcomes_surveys(), 2, 'H-AC: the 6-month and 12-month surveys are scheduled (CF11)');
select is(engage.job_outcomes_surveys(), 0, 'H-AC: a survey is scheduled once (CF11)');
select tests.login(:'s1');
select is((select count(*)::int from engage.outcomes_surveys where graduate = :'s1' and status = 'sent'), 2,
          'H-AC: the graduate receives both surveys (CF11)');
select (select id from engage.outcomes_surveys where graduate = :'s1'
         and survey_window = 'six_months') as survey1 \gset
select engage.submit_outcomes(:'survey1', 'work', 5, 'Strong analysis.', true);
select is((select status from engage.outcomes_surveys where id = :'survey1'), 'completed'::engage.survey_status,
          'H-AC: the graduate answers the survey (CF11)');
select tests.login(:'comms');
select is((select responses from engage.outcomes_by_family() where family = 'CLS-04'), 1,
          'H-AC: the outcomes report counts the response (CF11)');

-- §10A: the reports the Academic Director and the Finance Officer read.
select tests.login(:'ad');
select ok((select count(*)::int from engage.report_completion()) >= 0,
          'H-AC: the completion report runs (D63)');
select ok((select count(*)::int from engage.report_referrals()) >= 0,
          'H-AC: the referral report runs (D63)');
select is((select count(*)::int from engage.report_kpis()), 2,
          'H-AC: the launch KPIs are measured against their targets (CF14)');
select tests.login(:'fin');
select ok((select count(*)::int from engage.report_revenue()) >= 0,
          'H-AC: the revenue report runs for Finance (D63)');

-- CF14: the annual review is written by the lead and signed by the Academic Director.
select tests.login(:'ad');
select engage.write_programme_review(:'family', extract(year from now())::int,
                                     '{"completion": "72%", "repeat": "8%"}'::jsonb) as review1 \gset
select is((select status from engage.programme_reviews where id = :'review1'), 'draft'::engage.review_status,
          'H-AC: an annual review starts as a draft (CF14)');
select engage.add_review_action(:'review1', 'Refresh the week 4 materials', 'ProgrammeLead',
                                current_date + 30) as action1 \gset
select engage.close_review_action(:'action1');
select is((select status from engage.review_actions where id = :'action1'), 'done'::core.task_status,
          'H-AC: a review action is closed when done (CF14)');
select engage.sign_programme_review(:'review1');
select is((select signed_by from engage.programme_reviews where id = :'review1'), :'ad'::uuid,
          'H-AC: the Academic Director signs the review (CF14)');
select tests.login(:'reg');
select throws_ok($$select engage.write_programme_review(null, 2027, '{}'::jsonb)$$,
                 '42501', null, 'H-AC: only a lead writes an annual review (CF14)');

-- CF14: the risk register is reviewed each quarter.
select tests.login(:'ad');
select engage.upsert_risk('Single SMS provider', 'operations', 'high', 'Keep the email fallback.') as risk1 \gset
select tests.logout();
update engage.risks set reviewed_at = now() - interval '120 days' where id = :'risk1';
select tests.login(:'ad');
select is(engage.job_risk_review(), 1, 'H-AC: a stale risk raises a review task (CF14)');
select is((select count(*)::int from ops.tasks
            where source = 'engage.risk:' || :'risk1'), 1,
          'H-AC: the task goes to the risk owner (CF14)');
select engage.record_management_review('2027-Q1', current_date, '["AcademicDirector"]'::jsonb,
                                       'Completion and risk reviewed.') as mgmt \gset
select engage.sign_management_review(:'mgmt');
select is((select signed_by from engage.management_reviews where id = :'mgmt'), :'ad'::uuid,
          'H-AC: the management review is signed (CF14)');

select * from finish();
rollback;
