-- A3/A4 acceptance: staff and student second factors, sessions, trusted devices, recovery.
begin;

select plan(25);

select tests.unit('Academy', 'ISOA') as academy
\gset

select tests.mk_profile('staff-invited@example.com') as staff_invited,
       tests.mk_profile('staff-nofactor@example.com') as staff_nofactor,
       tests.mk_profile('support1@example.com') as support1,
       tests.mk_profile('support2@example.com') as support2,
       tests.mk_profile('student@example.com', 'student') as student,
       tests.mk_profile('student-nofactor@example.com', 'student') as student_nofactor
\gset

select tests.mk_role(:'support1', 'Support', 'Academy', :'academy');
select tests.mk_role(:'support2', 'Support', 'Academy', :'academy');

-- Staff factor enforcement ----------------------------------------------------------
select lives_ok(
  format('update core.profiles set status = %L where user_id = %L', 'invited', :'staff_invited'),
  'A-AC-24: a staff account may wait in invited state before enrolling a factor');

select throws_ok(
  format('update core.profiles set status = %L where user_id = %L', 'active', :'staff_nofactor'),
  '23514', null,
  'A-AC-25: an active staff account cannot exist without an enrolled factor (D18)');

insert into auth.mfa_factors (id, user_id, factor_type, status, created_at, updated_at)
values (gen_random_uuid(), :'staff_invited', 'totp', 'verified', now(), now());

select is((select status from core.profiles where user_id = :'staff_invited'), 'active'::core.account_status,
  'A-AC-26: enrolling a verified factor activates the invited staff account');

select throws_ok(
  format('delete from auth.mfa_factors where user_id = %L', :'staff_invited'),
  '23514', null,
  'A-AC-27: an active staff account cannot lose its last factor');

-- Student factor enforcement --------------------------------------------------------
select throws_ok(
  format('update core.profiles set status = %L where user_id = %L', 'fee_cleared', :'student_nofactor'),
  '23514', null,
  'A-AC-28: a student cannot reach fee_cleared without a factor (D103)');

insert into auth.mfa_factors (id, user_id, factor_type, status, created_at, updated_at)
values (gen_random_uuid(), :'student', 'totp', 'verified', now(), now());

select is(core.student_factor_enrolled(:'student'), true,
  'A-AC-29: student_factor_enrolled is true after enrolment');
select is((select factor_type from core.student_security where user_id = :'student'), 'totp'::core.factor_type,
  'A-AC-30: the factor type is recorded for the student');

select lives_ok(
  format('update core.profiles set status = %L where user_id = %L', 'fee_cleared', :'student'),
  'A-AC-31: a student with a factor may reach fee_cleared');

-- Assurance level and step-up -------------------------------------------------------
select tests.login(:'student', 'aal2');
select is(core.current_aal(), 'aal2', 'A-AC-32: current_aal reads the session assurance level');
select lives_ok('select core.require_aal2()', 'A-AC-33: an aal2 session passes the privileged check');
select lives_ok('select core.require_fresh_factor()', 'A-AC-34: a factor verified moments ago passes step-up');
select tests.logout();

select tests.login(:'student', 'aal1');
select throws_ok('select core.require_aal2()', '42501', null,
  'A-AC-35: an aal1 session cannot perform a privileged action');
select is(core.second_factor_satisfied(:'student'), true,
  'A-AC-36: an enrolled factor satisfies the session check even at aal1');
select tests.logout();

-- Trusted devices --------------------------------------------------------------------
select tests.login(:'student', 'aal2');
select lives_ok(
  format('select core.trust_device(%L, %L)', 'device-hash-1', 'private laptop'),
  'A-AC-37: a private device can be trusted');
select is((select trusted_until <= now() + interval '31 days' from core.trusted_devices
            where user_id = :'student' and device_hash = 'device-hash-1'), true,
  'A-AC-38: a trusted device never exceeds 30 days');
select is(core.device_trusted('device-hash-1'), true, 'A-AC-39: device_trusted recognises the device');

-- Sessions and the one-session exam rule ---------------------------------------------
select lives_ok(
  format('select core.register_session(%L, %L, %L)', 'sess-1', 'device-hash-1', 'exam'),
  'A-AC-40: the first exam session is registered');
select throws_ok(
  format('select core.register_session(%L, %L, %L)', 'sess-2', 'device-hash-2', 'exam'),
  '23505', null,
  'A-AC-41: a second active exam session is refused (CF4)');
select tests.logout();

-- Factor reset: identity check plus a second approver --------------------------------
select tests.login(:'support1', 'aal2');
select lives_ok(
  format('select core.request_factor_reset(%L, %L, %L)', :'student', 'video', 'live video check done'),
  'A-AC-42: Support records the identity check for a lost factor');
select tests.logout();

select tests.login(:'staff_invited', 'aal2');
select throws_ok(
  format('select core.request_factor_reset(%L, %L)', :'student', 'video'),
  '42501', null,
  'A-AC-43: only Support performs the identity check');
select tests.logout();

select tests.login(:'support1', 'aal2');
select is(
  core.approve_factor_reset((select id from core.factor_resets where subject_user = :'student')),
  'pending'::core.factor_reset_status,
  'A-AC-44: the first approval leaves the reset pending a second officer');
select throws_ok(
  format('select core.approve_factor_reset(%L)', (select id from core.factor_resets where subject_user = :'student')),
  '23514', null,
  'A-AC-45: the same officer cannot be both approvers');
select tests.logout();

select tests.login(:'support2', 'aal2');
select is(
  core.approve_factor_reset((select id from core.factor_resets where subject_user = :'student')),
  'approved'::core.factor_reset_status,
  'A-AC-46: a second Support officer approves the reset');
select tests.logout();

select is(core.student_factor_enrolled(:'student'), false,
  'A-AC-47: the student must re-enrol a factor after a reset');
select is((select count(*) from audit.log_table where action = 'factor_reset.approved'
            and entity_id = (select id::text from core.factor_resets where subject_user = :'student')), 1::bigint,
  'A-AC-48: the approved reset is audit-logged');

select * from finish();
rollback;
