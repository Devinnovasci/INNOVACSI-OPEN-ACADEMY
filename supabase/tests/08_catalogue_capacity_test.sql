-- B4 acceptance: the cap of 30, seat order, the waitlist, repeater projection and delivery modes.
begin;

select plan(17);

select tests.mk_profile('b4-reg@example.com') as reg,
       tests.mk_profile('b4-ad@example.com') as ad,
       tests.mk_profile('b4-fin@example.com') as fin,
       tests.mk_profile('b4-pl@example.com') as pl,
       tests.unit('Academy', 'ISOA') as academy,
       tests.unit('Domain', 'CLS') as cls
\gset

select tests.mk_role(:'reg', 'Registrar', 'Academy', :'academy');
select tests.mk_role(:'ad', 'AcademicDirector', 'Academy', :'academy');
select tests.mk_role(:'fin', 'FinanceOfficer', 'Academy', :'academy');
select tests.mk_role(:'pl', 'ProgrammeLead', 'Domain', :'cls');

-- Students are created before any role switch: auth.users is not writable as `authenticated`.
create temporary table cap_students on commit drop as
select g, tests.mk_profile('b4-cap' || g || '@example.com', 'student', 'active') as uid
from generate_series(1, 31) g;
grant select on cap_students to authenticated;

select tests.mk_profile('b4-order-new@example.com', 'student', 'active') as s_new,
       tests.mk_profile('b4-order-prog@example.com', 'student', 'active') as s_prog,
       tests.mk_profile('b4-order-rep@example.com', 'student', 'active') as s_rep,
       tests.mk_profile('b4-order-de@example.com', 'student', 'active') as s_de,
       tests.mk_profile('b4-order-con@example.com', 'student', 'active') as s_con
\gset


select p.id as p06 from catalogue.programmes p
join catalogue.programme_families f on f.id = p.family_id where f.code = 'CLS-06' \gset

select tests.login(:'ad');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'ad', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select catalogue.create_intake(2027, 'regular', date '2027-01-11') as intake \gset
select catalogue.create_intake(2027, 'regular', date '2027-07-12') as intake2 \gset

select tests.login(:'reg');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'reg', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select catalogue.create_cohort(:'p06', :'intake') as cohort \gset
select catalogue.create_level_run(:'cohort', 'beginner', date '2027-01-11') as run \gset

select count(*) filter (where s = 'seated') as seated,
       count(*) filter (where s = 'waitlisted') as waiting
from (select catalogue.assign_seat(:'run', uid, 'new_applicant') as s from cap_students order by g) x
\gset

select is((:'seated')::bigint, 30::bigint,
  'B-AC-03: thirty seats are filled and no more');
select is((:'waiting')::bigint, 1::bigint,
  'B-AC-03: a thirty-first applicant goes to the waitlist');
select is((select student_id from catalogue.seats where level_run_id = :'run' and status = 'waitlisted'),
  (select uid from cap_students where g = 31),
  'B-AC-03: the last applicant is the one waitlisted');

select catalogue.withdraw_seat(:'run', (select uid from cap_students where g = 1));

select is((select status from catalogue.seats where level_run_id = :'run'
           and student_id = (select uid from cap_students where g = 31)), 'seated',
  'B-AC-03: promotion from the waitlist is automatic when a place opens');
select is((select count(*) from catalogue.seats where level_run_id = :'run' and status = 'seated'), 30::bigint,
  'B-AC-03: the run stays at thirty seated students');

-- Seat order: progressors, repeaters, direct entrants, new applicants, consolidated students (D47).
select catalogue.create_cohort(:'p06', :'intake2') as cohort2 \gset
select catalogue.create_level_run(:'cohort2', 'beginner', date '2027-07-12') as run2 \gset

select catalogue.assign_seat(:'run2', :'s_new', 'new_applicant', now() - interval '4 days');
select catalogue.assign_seat(:'run2', :'s_con', 'consolidated', now() - interval '3 days');
select catalogue.assign_seat(:'run2', :'s_de', 'direct_entry', now() - interval '2 days');
select catalogue.assign_seat(:'run2', :'s_rep', 'repeater', now() - interval '1 days');
select catalogue.assign_seat(:'run2', :'s_prog', 'progressor', now());

select is((select position from catalogue.seats where level_run_id = :'run2' and student_id = :'s_prog'), 1,
  'B-AC-03: a progressor takes the first seat even when accepted last');
select is((select position from catalogue.seats where level_run_id = :'run2' and student_id = :'s_rep'), 2,
  'B-AC-03: a repeater comes second');
select is((select position from catalogue.seats where level_run_id = :'run2' and student_id = :'s_de'), 3,
  'B-AC-03: a direct entrant comes third');
select is((select position from catalogue.seats where level_run_id = :'run2' and student_id = :'s_new'), 4,
  'B-AC-03: a new applicant comes fourth');
select is((select position from catalogue.seats where level_run_id = :'run2' and student_id = :'s_con'), 5,
  'B-AC-03: a consolidated student comes last, after new applicants');

-- Repeater projection (D81).
select is(catalogue.repeater_projection(40), 6,
  'D81: a cohort of forty projects six repeaters at the 15% rate');
select is(catalogue.new_beginner_places(40), 27,
  'D81: a repeater seat earns half a new seat, leaving 27 new places');

-- Delivery modes (D74, D76).
select catalogue.apply_delivery_mode(:'run2');
select is((select delivery_mode from catalogue.level_runs where id = :'run2'), 'light',
  'D74: a new run under eight students uses light mode');

select catalogue.create_level_run(:'cohort2', 'intermediate', date '2027-10-11', 'continuity') as run_cont \gset
select catalogue.assign_seat(:'run_cont', :'s_new', 'progressor', now());
select catalogue.assign_seat(:'run_cont', :'s_rep', 'repeater', now());
select catalogue.assign_seat(:'run_cont', :'s_de', 'new_applicant', now());
select catalogue.apply_delivery_mode(:'run_cont');
select is((select delivery_mode from catalogue.level_runs where id = :'run_cont'), 'reduced',
  'D76: a small continuity run uses reduced mode, never cancellation');

select catalogue.create_level_run(:'cohort2', 'advanced', date '2028-01-10') as run_big \gset
select catalogue.assign_seat(:'run_big', uid, 'new_applicant')
from cap_students where g <= 8;
select catalogue.apply_delivery_mode(:'run_big');
select is((select delivery_mode from catalogue.level_runs where id = :'run_big'), 'standard',
  'D74: eight students are enough for standard mode');

-- Sections: one at launch; a second needs both approvals (D74).
select catalogue.create_section(:'run_big', 'A') as section_a \gset
select throws_ok(format('select catalogue.create_section(%L, %L)', :'run_big', 'B'),
  '42501', null,
  'D74: a second section needs the Programme Lead and the Finance Officer');
select lives_ok(
  format('select catalogue.create_section(%L, %L, 30, %L, %L)', :'run_big', 'B', :'pl', :'fin'),
  'D74: both approvals unlock a second section');

select * from finish();
rollback;
