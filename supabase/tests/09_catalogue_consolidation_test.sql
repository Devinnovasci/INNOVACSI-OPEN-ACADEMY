-- B5 acceptance: the run approval list, the consolidation round, the map and the move offers.
begin;

select plan(16);

select tests.mk_profile('b5-reg@example.com') as reg,
       tests.mk_profile('b5-ad@example.com') as ad,
       tests.mk_profile('b5-fin@example.com') as fin,
       tests.mk_profile('b5-pl@example.com') as pl,
       tests.mk_profile('b5-st1@example.com', 'student', 'active') as st1,
       tests.mk_profile('b5-st2@example.com', 'student', 'active') as st2,
       tests.mk_profile('b5-st3@example.com', 'student', 'active') as st3,
       tests.mk_profile('b5-st4@example.com', 'student', 'active') as st4,
       tests.unit('Academy', 'ISOA') as academy,
       tests.unit('Domain', 'CLS') as cls
\gset

select tests.mk_role(:'reg', 'Registrar', 'Academy', :'academy');
select tests.mk_role(:'ad', 'AcademicDirector', 'Academy', :'academy');
select tests.mk_role(:'fin', 'FinanceOfficer', 'Academy', :'academy');
select tests.mk_role(:'pl', 'ProgrammeLead', 'Domain', :'cls');

select p.id as p07 from catalogue.programmes p join catalogue.programme_families f on f.id = p.family_id where f.code = 'CLS-07' \gset
select p.id as p08 from catalogue.programmes p join catalogue.programme_families f on f.id = p.family_id where f.code = 'CLS-08' \gset
select p.id as p11 from catalogue.programmes p join catalogue.programme_families f on f.id = p.family_id where f.code = 'CLS-11' \gset
select id as f07 from catalogue.programme_families where code = 'CLS-07' \gset
select id as f11 from catalogue.programme_families where code = 'CLS-11' \gset

select tests.login(:'ad');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'ad', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select catalogue.create_intake(2027, 'regular', date '2027-01-11') as intake \gset

select tests.login(:'reg');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'reg', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select catalogue.create_cohort(:'p07', :'intake') as co7 \gset
select catalogue.create_level_run(:'co7', 'beginner', date '2027-01-11') as run7 \gset
select catalogue.create_cohort(:'p08', :'intake') as co8 \gset
select catalogue.create_level_run(:'co8', 'beginner', date '2027-01-11') as run8 \gset
select catalogue.create_cohort(:'p11', :'intake') as co11 \gset
select catalogue.create_level_run(:'co11', 'beginner', date '2027-01-11') as run11 \gset

select catalogue.set_run_signals(:'run7', 4, 0);
select catalogue.set_run_signals(:'run8', 9, 0);
select catalogue.set_run_signals(:'run11', 2, 0);

select catalogue.assign_seat(:'run7', :'st1', 'new_applicant');
select catalogue.assign_seat(:'run7', :'st2', 'new_applicant');
select catalogue.assign_seat(:'run7', :'st3', 'new_applicant');
select catalogue.assign_seat(:'run8', :'st4', 'new_applicant');

select catalogue.open_run_list(:'intake') as list \gset

-- The map: three ranked families per family, and a note always exists (Annex A).
select is((select count(*) from catalogue.nearest_family_map), 99::bigint,
  'Annex A: every family carries three ranked receiving families');
select is((select code from catalogue.nearest_families(:'f07') where rank = 1), 'CLS-08',
  'Annex A: CLS-07''s first choice is CLS-08');
select is((select count(*) from catalogue.nearest_families(:'f07') where coalesce(relationship_note, '') <> ''), 3::bigint,
  'D94: a relationship note is always available, even when none was written');

-- A run is never activated without an approved list (D95).
select throws_ok(
  format('select catalogue.activate_level_run(%L)', :'run8'),
  '23514', null,
  'B-AC-01: a run cannot be activated before the run list is approved');

-- Consolidation: CLS-07 has four committed, CLS-08 has nine, so thirteen qualify the move.
select catalogue.start_consolidation_round(:'intake') as round \gset

select is((select run_status from catalogue.level_runs where id = :'run7'), 'consolidated',
  'B-AC-06: a new Beginner run below ten committed students is consolidated');
select is((select run_status from catalogue.level_runs where id = :'run11'), 'postponed',
  'B-AC-06: a small run with no qualifying neighbour is postponed for the Academic Director');
select is((select count(*) from catalogue.move_offers where source_run_id = :'run7'), 3::bigint,
  'D94: every seated student receives a move offer');
select is((select bool_and(coalesce(relationship_note, '') <> '') from catalogue.move_offers where source_run_id = :'run7'), true,
  'D94: no message is sent without a relationship note');
select is((select family_status_for_intake from catalogue.family_status_for_intake(:'f07', :'intake')), 'Consolidated',
  'B-AC-12: a consolidated family shows the status Consolidated');
select is((select count(*) from catalogue.consolidation_rounds where id = :'round' and log ? 'runs'), 1::bigint,
  'D94: the round is logged with its counts and outcomes');

-- Answers: accept, and silence that becomes a deferral.
select id as offer1 from catalogue.move_offers where source_run_id = :'run7' and student_id = :'st1' \gset
select id as offer2 from catalogue.move_offers where source_run_id = :'run7' and student_id = :'st2' \gset

select catalogue.answer_move_offer(:'offer1', 'accept');
select is((select answer from catalogue.move_offers where id = :'offer1'), 'accept',
  'D94: a student can accept the move');
select tests.logout();
select is((select count(*) from core.outbox where event_name = 'student.move_answered'), 1::bigint,
  'B: the answer is emitted for C, F and H to apply');

update catalogue.move_offers set due_on = current_date - 1 where id = :'offer2';

select tests.login(:'reg');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'reg', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select is(catalogue.resolve_move_offers(:'round'), 1,
  'D94: an unanswered offer is resolved after the window');
select is((select answer from catalogue.move_offers where id = :'offer2'), 'defer',
  'D94: silence means a deferral with the fee held, never a move');

-- A run that carries admitted students is never removed from the list for being small (D76).
select catalogue.enrol_student(:'st4', :'run8');
select item_id as item8 from (select id as item_id from catalogue.run_list_items where level_run_id = :'run8') x \gset

select tests.login(:'ad');
select set_config('request.jwt.claims',
  jsonb_build_object('sub', :'ad', 'role', 'authenticated', 'aal', 'aal2')::text, true);
select throws_ok(
  format('select catalogue.remove_run_from_list(%L, %L)', :'item8', 'too few students'),
  '23514', null,
  'D76: a run that carries admitted students is never removed for being small');

select is(catalogue.map_version(), 1,
  'D94: the map is versioned data');

select * from finish();
rollback;
