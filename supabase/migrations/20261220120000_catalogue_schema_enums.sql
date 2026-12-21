-- B1: the catalogue schema and its vocabulary (Sub-Master B §3, §4; Pack S2).
-- One schema per group: B owns catalogue, and no other group writes here.

create schema if not exists catalogue;

comment on schema catalogue is
  'Group B: domains, programme families, programmes, levels, courses, intakes, cohorts, level runs, sections, progress, run lists and consolidation (Pack S2).';

grant usage on schema catalogue to authenticated, anon;

create type catalogue.domain_status as enum ('active', 'archived');
create type catalogue.family_status as enum ('active', 'phased_out', 'archived');
create type catalogue.programme_status as enum ('active', 'phased_out', 'archived');

create type catalogue.level_code as enum ('beginner', 'intermediate', 'advanced');

-- D owns the authoring workflow; B stores the state it publishes (D75).
create type catalogue.course_status as enum ('draft', 'in_review', 'published', 'retired');

create type catalogue.intake_kind as enum ('regular', 'direct_entry');
create type catalogue.intake_status as enum ('planned', 'open', 'closed', 'archived');
create type catalogue.cohort_status as enum ('draft', 'active', 'archived');

-- The run workflow of §9: count, checks, approval, activation.
create type catalogue.run_status as enum (
  'counted', 'consolidated', 'postponed', 'content_confirmed', 'finance_cleared',
  'approved', 'activated', 'started', 'completed'
);

create type catalogue.run_kind as enum ('new', 'continuity', 'repeat', 'direct_entry');

create type catalogue.section_status as enum ('planned', 'open', 'full', 'closed');

-- 'exempt' records the April direct entrant's Beginner level (D46).
create type catalogue.progress_result as enum ('in_progress', 'passed', 'failed', 'provisional', 'exempt');
create type catalogue.progress_status as enum ('active', 'waiting_for_next_run', 'completed');
create type catalogue.access_state as enum ('restricted', 'fee_cleared', 'full');
create type catalogue.entry_route as enum ('standard', 'direct_entry', 'consolidated', 'family_change');

create type catalogue.run_list_status as enum ('draft', 'counting', 'checking', 'approved', 'closed');
create type catalogue.run_list_decision as enum ('pending', 'approve', 'remove', 'keep_light_mode', 'exception');
create type catalogue.move_answer as enum ('pending', 'accept', 'defer', 'refund');
create type catalogue.break_scope as enum ('academy', 'domain', 'family');

create type catalogue.alert_reason as enum (
  'no_contact_7_days', 'two_consecutive_weeks', 'missed_milestone', 'four_weeks_not_engaged'
);

create type catalogue.delivery_mode as enum ('standard', 'light', 'reduced');

create type catalogue.seat_class as enum (
  'progressor', 'repeater', 'direct_entry', 'new_applicant', 'consolidated', 'waitlist'
);

create type catalogue.seat_status as enum ('seated', 'waitlisted', 'withdrawn');
