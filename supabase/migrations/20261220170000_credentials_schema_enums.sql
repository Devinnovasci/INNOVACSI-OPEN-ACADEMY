-- G: the credentials schema and its enums (Pack S2: one schema per group).
-- Every document type, mark, stamp and reference prefix is data in credentials.document_marks (D99).

create schema if not exists credentials;

do $idem$ begin
  create type credentials.document_type as enum (
    'certificate', 'transcript', 'certified_copy', 'level_statement', 'provisional_statement',
    'proof_of_enrolment', 'enrolment_confirmation', 'exam_slip', 'change_notice', 'student_id_card',
    'admission_letter', 'scholarship_letter', 'invoice', 'receipt', 'credit_note', 'refund_note',
    'sponsor_confirmation', 'sponsor_results_report', 'appointment_letter', 'certificate_of_service',
    'reference_letter', 'circular', 'conduct_letter', 'publication'
  );
exception when duplicate_object then null; end $idem$;

do $idem$ begin
  create type credentials.document_status as enum ('draft', 'issued', 'superseded', 'revoked');
exception when duplicate_object then null; end $idem$;

do $idem$ begin
  create type credentials.mark_kind as enum ('seal', 'emblem');
exception when duplicate_object then null; end $idem$;

do $idem$ begin
  create type credentials.watermark_strength as enum ('none', 'light', 'strong');
exception when duplicate_object then null; end $idem$;

do $idem$ begin
  create type credentials.signature_rule as enum (
    'none', 'system', 'registrar', 'registrar_and_director', 'registrar_or_director',
    'director', 'director_or_programme_lead'
  );
exception when duplicate_object then null; end $idem$;

do $idem$ begin
  create type credentials.asset_kind as enum (
    'logo', 'seal', 'watermark', 'letterhead', 'stamp', 'signature_meta', 'template'
  );
exception when duplicate_object then null; end $idem$;

do $idem$ begin
  create type credentials.stamp_kind as enum ('officer', 'programme_lead', 'functional');
exception when duplicate_object then null; end $idem$;

do $idem$ begin
  create type credentials.certificate_status as enum ('active', 'revoked', 'expired');
exception when duplicate_object then null; end $idem$;

do $idem$ begin
  create type credentials.clearance_status as enum ('pending', 'cleared', 'blocked');
exception when duplicate_object then null; end $idem$;

do $idem$ begin
  create type credentials.request_status as enum ('requested', 'issued', 'refused', 'withdrawn');
exception when duplicate_object then null; end $idem$;

do $idem$ begin
  create type credentials.consent_purpose as enum ('public', 'marketing', 'employer');
exception when duplicate_object then null; end $idem$;

do $idem$ begin
  create type credentials.badge_kind as enum ('certificate', 'level');
exception when duplicate_object then null; end $idem$;

comment on schema credentials is
  'Group G: the document engine, library and marks, PKI signatures, verification, clearance, badges and student work (D99, D30, CF16, CF17, CF6).';

comment on type credentials.document_type is
  'The 24 document kinds the library renders (Master §13, Sub-Master G §4).';

comment on type credentials.document_status is
  'A document is issued once; a re-issue supersedes it and a revocation keeps the record (D99).';
