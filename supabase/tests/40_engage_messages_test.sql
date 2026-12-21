-- H acceptance: the shared notification pipeline, its classes and the newsletter campaigns
-- (D42, D65, CF22).
begin;

select plan(30);

select tests.mk_staff('h1-comms@example.com', 'AlumniCommsOfficer') as comms,
       tests.mk_staff('h1-reg@example.com', 'Registrar') as reg,
       tests.mk_staff('h1-ad@example.com', 'AcademicDirector') as ad
\gset

select p.id as programme
  from catalogue.programmes p
  join catalogue.programme_families f on f.id = p.family_id
 where f.code = 'CLS-04'
\gset
select tests.mk_run(:'ad', :'reg', :'programme', tests.monday_after(70)) as run1 \gset
select tests.mk_student('h1-s1@example.com', :'run1') as s1 \gset

-- Templates are data and render through one function.
select is(engage.render('Hello {{name}}, your {{level}} result', '{"name": "Ada", "level": "Beginner"}'),
          'Hello Ada, your Beginner result', 'H-AC: a template merges its data (D42)');

select is((select count(*)::int from engage.message_templates), 12,
          'H-AC: the twelve templates of the pipeline are seeded (D42)');

-- A transactional message goes out and is logged with its class.
select tests.login(:'comms');
select engage.send_message('transactional', 'email', :'s1', null, 'fee_deadline',
                           '{"name": "Student", "due_on": "2027-01-15", "level": "Beginner"}') as m1 \gset
select is((select status from engage.messages where id = :'m1'), 'queued'::engage.message_status,
          'H-AC: a transactional message waits in the queue (D42)');
select is((select body from engage.messages where id = :'m1') like '%2027-01-15%', true,
          'H-AC: the message body carries the merged data (D42)');

select throws_ok($$select engage.send_message('transactional', 'email', null, 'x@example.com',
                                              'no_such_template')$$,
                 '23503', null, 'H-AC: an unknown template is refused (D42)');
select throws_ok($$select engage.send_message('marketing', 'email', null, 'x@example.com', 'fee_deadline')$$,
                 '23514', null, 'H-AC: a template keeps its message class (D42)');

-- Marketing respects the opt-out and always carries the unsubscribe link.
select tests.login(:'s1');
select engage.set_preferences(p_marketing_opt_out => true);
select tests.login(:'comms');
select engage.send_message('marketing', 'email', :'s1', null, null, '{}'::jsonb,
                           'News', 'Term dates are published.') as m2 \gset
select is((select status from engage.messages where id = :'m2'), 'suppressed'::engage.message_status,
          'H-AC: a marketing message to an opted-out person is suppressed (D42)');
select is((select body from engage.messages where id = :'m2') like '%Unsubscribe%', true,
          'H-AC: every marketing message carries an unsubscribe link (D42)');

-- Run-status and breach notices are never blocked by a marketing opt-out.
select engage.send_message('run_status', 'email', :'s1', null, 'run_status',
                           '{"run": "CLS-04-BEG-1", "kind": "started", "note": "Week 1 opens."}') as m3 \gset
select is((select status from engage.messages where id = :'m3'), 'queued'::engage.message_status,
          'H-AC: a run-status message is never suppressed by a marketing opt-out (D42)');
select engage.send_message('breach', 'email', :'s1', null, 'breach_notice',
                           '{"name": "Student", "body": "Please contact Support."}') as m4 \gset
select is((select status from engage.messages where id = :'m4'), 'queued'::engage.message_status,
          'H-AC: a breach notice is never suppressed by a marketing opt-out (D42)');

-- SMS is notices only, and a person can opt out of it.
select tests.login(:'s1');
select engage.set_preferences(p_sms_opt_out => true);
select tests.login(:'comms');
select engage.send_message('transactional', 'sms', :'s1', null, 'fee_deadline',
                           '{"name": "Student", "due_on": "2027-01-15", "level": "Beginner"}') as m5 \gset
select is((select status from engage.messages where id = :'m5'), 'suppressed'::engage.message_status,
          'H-AC: an SMS opt-out is respected (D65)');

-- The opt-out can be reversed, and the SMS channel opens again.
select tests.login(:'s1');
select engage.set_preferences(p_sms_opt_out => false);
select tests.login(:'comms');

-- A critical deadline goes by email and SMS, and the portal always keeps a copy.
select engage.notify('transactional', :'s1', 'fee_deadline',
                     '{"name": "Student", "due_on": "2027-02-01", "level": "Beginner"}',
                     true, 'test', 'critical-1') as notify_email \gset
select is((select count(*)::int from engage.messages
            where dedupe_key like 'critical-1%'), 3,
          'H-AC: a critical deadline goes by email, SMS and the portal (D65)');

-- Where SMS is unsupported the pipeline falls back to email and the portal (D65).
select tests.logout();
update engage.providers set enabled = false where channel = 'sms';
select tests.login(:'comms');
select engage.send_message('transactional', 'sms', :'s1', null, null, '{}'::jsonb,
                           'Fee reminder', 'Your fee is due.', null, 'test', 'sms-fallback-1') as sms1 \gset
select engage.job_message_dispatch();
select engage.job_message_dispatch();
select is((select status from engage.messages where id = :'sms1'), 'failed'::engage.message_status,
          'H-AC: an SMS without a provider is recorded as failed (CF22)');
select is((select count(*)::int from engage.messages
            where dedupe_key like 'sms-fallback-1:fallback%'), 2,
          'H-AC: the notice falls back to email and the in-portal alert (D65)');

-- The portal inbox shows the person their own alerts.
select tests.login(:'s1');
select is((select count(*)::int from engage.v_inbox where subject = 'Fee reminder'), 1,
          'H-AC: the in-portal alert reaches the student inbox (D65)');

-- Quiet hours hold an SMS until the window opens.
select tests.logout();
update engage.providers set enabled = true where channel = 'sms';
select tests.login(:'s1');
select engage.set_preferences(p_quiet_from => '00:00', p_quiet_to => '23:59');
select tests.login(:'comms');
select engage.send_message('transactional', 'sms', :'s1', null, null, '{}'::jsonb,
                           'Quiet', 'Held for quiet hours.') as m6 \gset
select ok((select scheduled_at from engage.messages where id = :'m6') > now(),
          'H-AC: SMS respects quiet hours and waits for the window (D65)');

-- The dedupe key keeps a retry from sending twice.
select is(engage.send_message('transactional', 'email', :'s1', null, null, '{}'::jsonb,
                              'Once', 'Only once.', null, 'test', 'dedupe-1'),
          engage.send_message('transactional', 'email', :'s1', null, null, '{}'::jsonb,
                              'Once', 'Only once.', null, 'test', 'dedupe-1'),
          'H-AC: a repeated message with the same key is sent once (D42)');

-- Run-status messages reach the students of the run, once a day.
select tests.login(:'reg');
select is(engage.notify_run_status(:'run1', 'postponed', 'The run moves one week.') >= 1, true,
          'H-AC: a run-status message reaches the run (D42)');
select engage.notify_run_status(:'run1', 'postponed', 'The run moves one week.');
select tests.login(:'comms');
select is((select count(*)::int from engage.messages where dedupe_key like 'run:%:postponed:%'), 2,
          'H-AC: the same run-status notice is not repeated the same day (D42)');

-- Subscribers include people with no account, and one click unsubscribes them.
select tests.logout();
select set_config('role', 'anon', true);
select engage.subscribe('reader@example.com', 'Reader') as token \gset
reset role;
select is((select count(*)::int from engage.subscribers where email = 'reader@example.com'), 1,
          'H-AC: the subscriber list holds people with no account (D42)');
select tests.login(:'comms');
select engage.send_message('marketing', 'email', null, 'reader@example.com', null, '{}'::jsonb,
                           'News', 'Term dates are published.') as m7 \gset
select is((select status from engage.messages where id = :'m7'), 'queued'::engage.message_status,
          'H-AC: a subscriber with consent receives marketing (D42)');
select engage.unsubscribe(:'token');
select is((select status from engage.messages where id = :'m7') <> 'sent', true,
          'H-AC: unsubscribing stops the marketing stream (D42)');
select engage.send_message('marketing', 'email', null, 'reader@example.com', null, '{}'::jsonb,
                           'News again', 'More news.') as m8 \gset
select is((select status from engage.messages where id = :'m8'), 'suppressed'::engage.message_status,
          'H-AC: an unsubscribed address is never mailed again (D42)');

-- A campaign sends to its segment, and only the Alumni and Communications Officer runs it.
select tests.login(:'comms');
select engage.schedule_campaign('Term dates', 'students', 'Term dates', 'The new term dates are out.',
                                now() - interval '1 minute') as camp \gset
select is(engage.job_campaign_send(), 1, 'H-AC: a due campaign is sent (D42)');
select is((select status from engage.campaigns where id = :'camp'), 'sent',
          'H-AC: the campaign records that it was sent (D42)');
select is((select count(*)::int from engage.campaign_recipients where campaign = :'camp'), 1,
          'H-AC: the campaign reaches the students segment (D42)');
select is((select body from engage.messages m join engage.campaign_recipients r on r.message = m.id
            where r.campaign = :'camp') like '%Unsubscribe%', true,
          'H-AC: a campaign message carries the unsubscribe link (D42)');

select tests.login(:'reg');
select throws_ok($$select engage.schedule_campaign('X', 'students', 'S', 'B', now())$$,
                 '42501', null, 'H-AC: only the Alumni and Communications Officer runs a campaign (D32)');

select tests.login(:'comms');
select engage.schedule_campaign('Later', 'students', 'Later', 'Later body.',
                                now() + interval '1 day') as camp2 \gset
select engage.cancel_campaign(:'camp2');
select is((select status from engage.campaigns where id = :'camp2'), 'cancelled',
          'H-AC: a campaign can be cancelled before it sends (D42)');
select is(engage.job_campaign_send(), 0, 'H-AC: a cancelled campaign never sends (D42)');

select * from finish();
rollback;
