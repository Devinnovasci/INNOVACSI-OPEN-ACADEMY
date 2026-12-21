-- H acceptance: employers, the directory, opportunities and the portfolios a student
-- shares item by item (CF11, §17).
begin;

select plan(24);

select tests.mk_staff('h2-comms@example.com', 'AlumniCommsOfficer') as comms,
       tests.mk_staff('h2-career@example.com', 'CareerServicesOfficer') as career,
       tests.mk_staff('h2-reg@example.com', 'Registrar') as reg,
       tests.mk_staff('h2-ad@example.com', 'AcademicDirector') as ad
\gset

select p.id as programme
  from catalogue.programmes p
  join catalogue.programme_families f on f.id = p.family_id
 where f.code = 'CLS-04'
\gset
select tests.mk_run(:'ad', :'reg', :'programme', tests.monday_after(70)) as run1 \gset
select tests.mk_student('h2-s1@example.com', :'run1') as s1 \gset
select tests.mk_student('h2-s2@example.com', :'run1') as s2 \gset
select tests.mk_profile('h2-employer@example.com', 'employer', 'active') as emp_user \gset
select tests.mk_course('H2-01') as course \gset

-- An employer registers, and posting waits for Career Services to verify it (CF11).
select tests.logout();
select engage.register_employer('Lagos Data Lab', 'company', 'Tunde Bello', 'h2-employer@example.com',
                                'https://lagosdatalab.example', 'NG') as employer \gset
select is((select status from engage.employers where id = :'employer'), 'registered'::engage.employer_status,
          'H-AC: an employer registers and waits for verification (CF11)');

select tests.login(:'emp_user');
select throws_ok(format('select engage.post_opportunity(%L, %L, %L, %L)',
                        :'employer', 'internship', 'Data intern', 'Six months with the team.'),
                 '23514', null, 'H-AC: an unverified employer cannot post an opportunity (CF11)');

select tests.login(:'reg');
select throws_ok(format('select engage.verify_employer(%L, true)', :'employer'),
                 '42501', null, 'H-AC: only Career Services verifies an employer (CF11)');

select tests.login(:'career');
select engage.verify_employer(:'employer', true, 'Company documents checked.');
select is((select status from engage.employers where id = :'employer'), 'verified'::engage.employer_status,
          'H-AC: the Career Services Officer verifies the employer (CF11)');

-- The employer posts, and the posting shows only after review (CF11).
select tests.login(:'emp_user');
select engage.post_opportunity(:'employer', 'internship', 'Data intern',
                               'Six months with the analytics team.', 'Lagos', false,
                               current_date + 30) as opp1 \gset
select is((select status from engage.opportunities where id = :'opp1'), 'submitted'::engage.opportunity_status,
          'H-AC: a posting starts as submitted (CF11)');
select tests.login(:'s1');
select is((select count(*)::int from engage.opportunities where id = :'opp1'), 0,
          'H-AC: an unreviewed posting is not visible to students (CF11)');
select throws_ok(format('select engage.apply_to_opportunity(%L)', :'opp1'),
                 '23514', null, 'H-AC: a student applies only to an approved posting (CF11)');

select tests.login(:'career');
select engage.review_opportunity(:'opp1', true, 'Checked and approved.');
select is((select published_at from engage.opportunities where id = :'opp1') is not null, true,
          'H-AC: an approved posting is published (CF11)');

select tests.login(:'s1');
select engage.apply_to_opportunity(:'opp1', 'My portfolio is shared.') as app1 \gset
select is((select status from engage.opportunity_applications where id = :'app1'),
          'applied'::engage.opportunity_application_status,
          'H-AC: a student applies to an approved opportunity (CF11)');
select is(engage.apply_to_opportunity(:'opp1', 'Updated note.'), :'app1'::uuid,
          'H-AC: applying twice keeps one application (CF11)');

-- The directory of verified employers is open to signed-in people (CF11).
select tests.login(:'s2');
select is((select count(*)::int from engage.employers where id = :'employer'), 1,
          'H-AC: a verified employer is in the directory (CF11)');

-- A student shares their portfolio item by item, and every view is logged (CF11, CF6).
select tests.logout();
insert into assessment.projects (student_id, level_run_id, course_id)
values (:'s1', :'run1', :'course') returning id as project1 \gset
select tests.login(:'s1');
select credentials.register_portfolio_item(:'project1', 'Malaria model', 'MIT') as item1 \gset
select credentials.set_work_consent(:'item1', 'employer', true);
select engage.share_portfolio(:'employer', false) as share1 \gset

select tests.login(:'emp_user');
select is((engage.employer_portfolio(:'employer', :'s1') -> 'items' -> 0 ->> 'title'), 'Malaria model',
          'H-AC: the employer sees the item the student shared (CF11)');
select is((engage.employer_portfolio(:'employer', :'s1') -> 'contact')::text, 'null',
          'H-AC: contact details stay hidden unless the student allows them (CF11)');

select tests.login(:'s1');
select is((select count(*)::int from engage.portfolio_views where employer = :'employer'
            and student = :'s1'), 2,
          'H-AC: every employer view is logged for the student (CF11)');

-- Withdrawing an item removes it from the employer view at once (CF6).
select credentials.set_work_consent(:'item1', 'employer', false);
select tests.login(:'emp_user');
select is(jsonb_array_length(engage.employer_portfolio(:'employer', :'s1') -> 'items'), 0,
          'H-AC: a withdrawn item leaves the employer view (CF6)');
select tests.login(:'s1');
select credentials.set_work_consent(:'item1', 'employer', true);

-- Revoking the share closes the employer view and purges its log (CF11).
select engage.revoke_portfolio_share(:'share1');
select tests.login(:'emp_user');
select throws_ok(format('select engage.employer_portfolio(%L, %L)', :'employer', :'s1'),
                 '23514', null, 'H-AC: a revoked share closes the employer view (CF11)');
select tests.logout();
select is(engage.job_share_removal(), 1, 'H-AC: the removal job purges the view log (CF11)');
select is((select count(*)::int from engage.portfolio_views where employer = :'employer'), 0,
          'H-AC: the employer keeps no trace of a revoked item (CF11)');

-- Career Services reviews the portfolio (CF11, D24).
select tests.login(:'career');
select engage.review_portfolio(:'project1', 'reviewed', 'Clear methods section.');
select is((select state from engage.portfolio_reviews where project = :'project1'),
          'reviewed'::engage.review_state,
          'H-AC: Career Services reviews a portfolio (CF11)');
select tests.login(:'s1');
select is((select count(*)::int from engage.portfolio_reviews where project = :'project1'), 1,
          'H-AC: the student sees the review of their work (CF11)');

-- Reference letters run through Career Services and are signed by a Programme Lead (CF11).
select engage.request_reference('employment') as ref1 \gset
select is((select status from engage.reference_requests where id = :'ref1'),
          'requested'::engage.reference_status,
          'H-AC: a student requests a reference through Career Services (CF11)');
select tests.login(:'career');
select engage.assign_reference(:'ref1', :'ad');
select is((select status from engage.reference_requests where id = :'ref1'),
          'assigned'::engage.reference_status,
          'H-AC: Career Services assigns the request to a lead (CF11)');

-- A guest session is scheduled by Career Services only (CF11).
select throws_ok(format('select engage.schedule_guest_session(%L, now(), 60, null, null)',
                        'Data careers talk'),
                 '23514', null, 'H-AC: a guest session names its speaker (CF11)');
select engage.schedule_guest_session('Data careers talk', now() + interval '7 days',
                                     60, :'employer') as guest1 \gset
select is((select count(*)::int from engage.guest_sessions where id = :'guest1'), 1,
          'H-AC: Career Services schedules a guest session (CF11)');

select * from finish();
rollback;
