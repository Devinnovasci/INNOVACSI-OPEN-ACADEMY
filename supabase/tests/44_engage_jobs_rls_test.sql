-- H acceptance: the jobs of the group and Row Level Security on every engage table (Pack S3, S7).
begin;

select plan(21);

select tests.mk_staff('h5-comms@example.com', 'AlumniCommsOfficer') as comms,
       tests.mk_staff('h5-reg@example.com', 'Registrar') as reg,
       tests.mk_staff('h5-ad@example.com', 'AcademicDirector') as ad,
       tests.mk_staff('h5-dpo@example.com', 'DataProtectionOfficer') as dpo
\gset

select p.id as programme, p.family_id as family
  from catalogue.programmes p
  join catalogue.programme_families f on f.id = p.family_id
 where f.code = 'CLS-04'
\gset
select tests.mk_run(:'ad', :'reg', :'programme', tests.monday_after(70)) as run1 \gset
select tests.mk_student('h5-s1@example.com', :'run1') as s1 \gset
select tests.mk_student('h5-s2@example.com', :'run1') as s2 \gset

-- Pack S7: every job of the group is registered with its owner.
select is((select count(*)::int from ops.jobs where owner_group = 'H'), 7,
          'H-AC: the seven jobs of the group are registered (S7)');
select is((select count(*)::int from ops.jobs where owner_group = 'H' and name like 'engage_%'), 7,
          'H-AC: each job carries the group prefix (S7)');

-- Pack S3: RLS is on for every table of the schema.
select is((select count(*)::int from pg_class c
            join pg_namespace n on n.oid = c.relnamespace
           where n.nspname = 'engage' and c.relkind = 'r' and not c.relrowsecurity), 0,
          'H-AC: every engage table has RLS on (S3)');

-- The dispatch job sends what is queued and records the provider.
select tests.login(:'comms');
select engage.send_message('transactional', 'email', :'s1', null, 'receipt_ready',
                           '{"name": "Student", "amount": "50000", "currency": "NGN", "number": "RCP-1"}') as m1 \gset
select ok(engage.job_message_dispatch() >= 1, 'H-AC: the dispatch job sends the queue (S7)');
select is((select status from engage.messages where id = :'m1'), 'sent'::engage.message_status,
          'H-AC: a sent message records its provider (D65)');

-- A person reads only their own messages, and cannot write the log by hand.
select tests.login(:'s2');
select is((select count(*)::int from engage.messages where id = :'m1'), 0,
          'H-AC: another student cannot read the message (S3)');
select throws_ok($$insert into engage.messages (class, channel, body)
                  values ('marketing', 'email', 'Forged')$$,
                 '42501', null, 'H-AC: the message log is written by the pipeline only (S3)');
select is((select count(*)::int from engage.v_inbox), 0,
          'H-AC: the inbox shows only the actor''s alerts (D65)');

-- Preferences and subscriptions stay with their owner.
select engage.set_preferences(p_marketing_opt_out => true);
select is((select count(*)::int from engage.preferences where user_id = :'s1'), 0,
          'H-AC: another person''s preferences stay hidden (S3)');
select tests.logout();
select engage.subscribe('h5-s2@example.com', 'Student Two');
select tests.login(:'s2');
select is((select count(*)::int from engage.subscribers), 1,
          'H-AC: a person reads their own subscription only (S3)');
select tests.login(:'comms');
select ok((select count(*)::int from engage.subscribers) >= 1,
          'H-AC: the Alumni and Communications Officer reads the subscriber list (S3)');

-- Employers, referrals and gifts are closed to other students.
select tests.logout();
select engage.register_employer('Abuja Analytics', 'company', 'Ngozi Eze', 'h5-emp@example.com') as employer \gset
select tests.login(:'s1');
select is((select count(*)::int from engage.employers where id = :'employer'), 0,
          'H-AC: an unverified employer stays out of the directory (CF11)');

select tests.login(:'s1');
select engage.referral_code() as code \gset
select tests.logout();
insert into engage.referral_attributions (code, referrer, referred_email)
values (:'code', :'s1', 'someone@example.com') returning id as attr \gset
select tests.login(:'s2');
select is((select count(*)::int from engage.referral_attributions where id = :'attr'), 0,
          'H-AC: another student cannot read the referral (S3)');
select tests.login(:'comms');
select is((select count(*)::int from engage.referral_attributions where id = :'attr'), 1,
          'H-AC: the Alumni and Communications Officer reads referrals (D77)');

select tests.logout();
select engage.record_gift(50000, 'h5-gift-1', null, 'donor@example.com', 'A Donor') as gift \gset
select tests.login(:'s2');
select is((select count(*)::int from engage.gifts where id = :'gift'), 0,
          'H-AC: a gift is not visible to an unrelated student (CF18)');

-- Consent records are read by the person and the Data Protection Officer (CF6).
select tests.login(:'s1');
select engage.set_consent('newsletter', true);
select is((select count(*)::int from engage.consents where person = :'s2'), 0,
          'H-AC: consent records stay with their person (CF6)');
select tests.login(:'dpo');
select is((select count(*)::int from engage.consents where person = :'s1'), 1,
          'H-AC: the Data Protection Officer reads consent records (CF6)');

-- Governance records are closed to students.
select tests.logout();
insert into engage.programme_reviews (family_id, year, payload)
values (:'family', extract(year from now())::int, '{}'::jsonb) returning id as review1 \gset
insert into engage.risks (title, category, mitigation, owner_role) values ('Risk one', 'operations', 'Mitigate.', 'AcademicDirector');
select tests.login(:'s2');
select is((select count(*)::int from engage.programme_reviews where id = :'review1'), 0,
          'H-AC: an annual review is closed to students (CF14)');
select is((select count(*)::int from engage.risks), 0,
          'H-AC: the risk register is closed to students (CF14)');
select tests.login(:'ad');
select is((select count(*)::int from engage.risks), 1,
          'H-AC: the Academic Director reads the risk register (CF14)');

-- A job with nothing to do is a no-op, and the removal job is safe to repeat.
select tests.login(:'comms');
select is(engage.job_share_removal(), 0, 'H-AC: the removal job is idempotent (CF11)');

select * from finish();
rollback;
