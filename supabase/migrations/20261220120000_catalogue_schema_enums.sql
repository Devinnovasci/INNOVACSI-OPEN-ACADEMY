-- B1: the catalogue schema and its vocabulary (Sub-Master B §3, §4; Pack S2).
-- One schema per group: B owns catalogue, and no other group writes here.

create schema if not exists catalogue;

comment on schema catalogue is
  'Group B: domains, programme families, programmes, levels, courses, intakes, cohorts, level runs, sections, progress, run lists and consolidation (Pack S2).';

grant usage on schema catalogue to authenticated, anon;

do $idem$ begin
  create type catalogue.domain_status as enum ('active', 'archived');
exception when duplicate_object then null; end $idem$;
do $idem$ begin
  create type catalogue.family_status as enum ('active', 'phased_out', 'archived');
exception when duplicate_object then null; end $idem$;
do $idem$ begin
  create type catalogue.programme_status as enum ('active', 'phased_out', 'archived');
exception when duplicate_object then null; end $idem$;

do $idem$ begin
  create type catalogue.level_code as enum ('beginner', 'intermediate', 'advanced');
exception when duplicate_object then null; end $idem$;

-- D owns the authoring workflow; B stores the state it publishes (D75).
do $idem$ begin
  create type catalogue.course_status as enum ('draft', 'in_review', 'published', 'retired');
exception when duplicate_object then null; end $idem$;

do $idem$ begin
  create type catalogue.intake_kind as enum ('regular', 'direct_entry');
exception when duplicate_object then null; end $idem$;
do $idem$ begin
  create type catalogue.intake_status as enum ('planned', 'open', 'closed', 'archived');
exception when duplicate_object then null; end $idem$;
do $idem$ begin
  create type catalogue.cohort_status as enum ('draft', 'active', 'archived');
exception when duplicate_object then null; end $idem$;

-- The run workflow of §9: count, checks, approval, activation.
do $idem$ begin
  create type catalogue.run_status as enum (
    'counted', 'consolidated', 'postponed', 'content_confirmed', 'finance_cleared',
    'approved', 'activated', 'started', 'completed'
  );
exception when duplicate_object then null; end $idem$;

do $idem$ begin
  create type catalogue.run_kind as enum ('new', 'continuity', 'repeat', 'direct_entry');
exception when duplicate_object then null; end $idem$;

do $idem$ begin
  create type catalogue.section_status as enum ('planned', 'open', 'full', 'closed');
exception when duplicate_object then null; end $idem$;

-- 'exempt' records the April direct entrant's Beginner level (D46).
do $idem$ begin
  create type catalogue.progress_result as enum ('in_progress', 'passed', 'failed', 'provisional', 'exempt');
exception when duplicate_object then null; end $idem$;
do $idem$ begin
  create type catalogue.progress_status as enum ('active', 'waiting_for_next_run', 'completed');
exception when duplicate_object then null; end $idem$;
do $idem$ begin
  create type catalogue.access_state as enum ('restricted', 'fee_cleared', 'full');
exception when duplicate_object then null; end $idem$;
do $idem$ begin
  create type catalogue.entry_route as enum ('standard', 'direct_entry', 'consolidated', 'family_change');
exception when duplicate_object then null; end $idem$;

do $idem$ begin
  create type catalogue.run_list_status as enum ('draft', 'counting', 'checking', 'approved', 'closed');
exception when duplicate_object then null; end $idem$;
do $idem$ begin
  create type catalogue.run_list_decision as enum ('pending', 'approve', 'remove', 'keep_light_mode', 'exception');
exception when duplicate_object then null; end $idem$;
do $idem$ begin
  create type catalogue.move_answer as enum ('pending', 'accept', 'defer', 'refund');
exception when duplicate_object then null; end $idem$;
do $idem$ begin
  create type catalogue.break_scope as enum ('academy', 'domain', 'family');
exception when duplicate_object then null; end $idem$;

do $idem$ begin
  create type catalogue.alert_reason as enum (
    'no_contact_7_days', 'two_consecutive_weeks', 'missed_milestone', 'four_weeks_not_engaged'
  );
exception when duplicate_object then null; end $idem$;

do $idem$ begin
  create type catalogue.delivery_mode as enum ('standard', 'light', 'reduced');
exception when duplicate_object then null; end $idem$;

do $idem$ begin
  create type catalogue.seat_class as enum (
    'progressor', 'repeater', 'direct_entry', 'new_applicant', 'consolidated', 'waitlist'
  );
exception when duplicate_object then null; end $idem$;

do $idem$ begin
  create type catalogue.seat_status as enum ('seated', 'waitlisted', 'withdrawn');
exception when duplicate_object then null; end $idem$;
