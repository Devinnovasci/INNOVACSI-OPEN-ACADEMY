-- C: the admissions bounded context. C owns every table it introduces and reads B's catalogue.

create schema if not exists admissions;

do $idem$ begin
  create type admissions.application_status as enum (
    'draft', 'submitted', 'verifying', 'admitted', 'waitlisted', 'rejected',
    'offer_accepted', 'enrolled', 'withdrawn'
  );
exception when duplicate_object then null; end $idem$;

do $idem$ begin
  create type admissions.document_type as enum (
    'enrolment_proof', 'degree_certificate', 'government_id', 'passport_photo', 'direct_entry_evidence'
  );
exception when duplicate_object then null; end $idem$;

do $idem$ begin
  create type admissions.verification_status as enum (
    'pending', 'provider_ok', 'provider_flag', 'manual_ok', 'rejected'
  );
exception when duplicate_object then null; end $idem$;

do $idem$ begin
  create type admissions.decision_kind as enum ('admitted', 'waitlisted', 'rejected');
exception when duplicate_object then null; end $idem$;

do $idem$ begin
  create type admissions.lead_stage as enum ('lead', 'applicant', 'admitted', 'enrolled');
exception when duplicate_object then null; end $idem$;

do $idem$ begin
  create type admissions.lead_event_type as enum (
    'enquiry', 'webinar', 'interest_list', 'draft_saved', 'submitted', 'offer_sent', 'enrolled'
  );
exception when duplicate_object then null; end $idem$;

do $idem$ begin
  create type admissions.interest_reason as enum ('country', 'consolidated', 'other');
exception when duplicate_object then null; end $idem$;

do $idem$ begin
  create type admissions.sponsor_type as enum ('employer', 'ngo', 'university', 'agency');
exception when duplicate_object then null; end $idem$;

do $idem$ begin
  create type admissions.sponsor_status as enum ('active', 'closed');
exception when duplicate_object then null; end $idem$;

do $idem$ begin
  create type admissions.nomination_status as enum ('invited', 'applied', 'enrolled', 'declined');
exception when duplicate_object then null; end $idem$;

do $idem$ begin
  create type admissions.change_kind as enum ('before_start', 'after_start');
exception when duplicate_object then null; end $idem$;

do $idem$ begin
  create type admissions.change_status as enum ('requested', 'approved', 'refused', 'applied');
exception when duplicate_object then null; end $idem$;

do $idem$ begin
  create type admissions.leave_status as enum ('requested', 'approved', 'refused', 'returned');
exception when duplicate_object then null; end $idem$;

do $idem$ begin
  create type admissions.readmission_decision as enum ('credited', 'beginner', 'refused');
exception when duplicate_object then null; end $idem$;

do $idem$ begin
  create type admissions.appeal_status as enum ('open', 'decided', 'withdrawn');
exception when duplicate_object then null; end $idem$;

do $idem$ begin
  create type admissions.proof_status as enum ('requested', 'issued');
exception when duplicate_object then null; end $idem$;

do $idem$ begin
  create type admissions.offer_answer as enum ('pending', 'accepted', 'declined');
exception when duplicate_object then null; end $idem$;

do $idem$ begin
  create type admissions.signoff_decision as enum ('approved', 'refused');
exception when duplicate_object then null; end $idem$;

comment on schema admissions is
  'Group C: applications, verification, offers, admission numbers, direct entry, funnel, sponsors and student requests.';
