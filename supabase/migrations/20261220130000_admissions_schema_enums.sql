-- C: the admissions bounded context. C owns every table it introduces and reads B's catalogue.

create schema if not exists admissions;

create type admissions.application_status as enum (
  'draft', 'submitted', 'verifying', 'admitted', 'waitlisted', 'rejected',
  'offer_accepted', 'enrolled', 'withdrawn'
);

create type admissions.document_type as enum (
  'enrolment_proof', 'degree_certificate', 'government_id', 'passport_photo', 'direct_entry_evidence'
);

create type admissions.verification_status as enum (
  'pending', 'provider_ok', 'provider_flag', 'manual_ok', 'rejected'
);

create type admissions.decision_kind as enum ('admitted', 'waitlisted', 'rejected');

create type admissions.lead_stage as enum ('lead', 'applicant', 'admitted', 'enrolled');

create type admissions.lead_event_type as enum (
  'enquiry', 'webinar', 'interest_list', 'draft_saved', 'submitted', 'offer_sent', 'enrolled'
);

create type admissions.interest_reason as enum ('country', 'consolidated', 'other');

create type admissions.sponsor_type as enum ('employer', 'ngo', 'university', 'agency');

create type admissions.sponsor_status as enum ('active', 'closed');

create type admissions.nomination_status as enum ('invited', 'applied', 'enrolled', 'declined');

create type admissions.change_kind as enum ('before_start', 'after_start');

create type admissions.change_status as enum ('requested', 'approved', 'refused', 'applied');

create type admissions.leave_status as enum ('requested', 'approved', 'refused', 'returned');

create type admissions.readmission_decision as enum ('credited', 'beginner', 'refused');

create type admissions.appeal_status as enum ('open', 'decided', 'withdrawn');

create type admissions.proof_status as enum ('requested', 'issued');

create type admissions.offer_answer as enum ('pending', 'accepted', 'declined');

create type admissions.signoff_decision as enum ('approved', 'refused');

comment on schema admissions is
  'Group C: applications, verification, offers, admission numbers, direct entry, funnel, sponsors and student requests.';
