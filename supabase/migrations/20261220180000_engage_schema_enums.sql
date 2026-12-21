-- H: the engage schema (Pack S2). Careers, alumni, communications, reports and governance.
create schema if not exists engage;

-- The pipeline keeps four message classes apart so a marketing opt-out never
-- silences a notice the student must receive (D42, D65).
do $idem$ begin
  create type engage.message_class as enum ('transactional', 'run_status', 'breach', 'consent', 'marketing');
exception when duplicate_object then null; end $idem$;
do $idem$ begin
  create type engage.message_channel as enum ('email', 'sms', 'in_portal');
exception when duplicate_object then null; end $idem$;
do $idem$ begin
  create type engage.message_status as enum ('queued', 'sent', 'failed', 'suppressed', 'skipped', 'cancelled');
exception when duplicate_object then null; end $idem$;
do $idem$ begin
  create type engage.campaign_status as enum ('draft', 'scheduled', 'sending', 'sent', 'cancelled');
exception when duplicate_object then null; end $idem$;

do $idem$ begin
  create type engage.employer_status as enum ('registered', 'verified', 'suspended');
exception when duplicate_object then null; end $idem$;
do $idem$ begin
  create type engage.employer_type as enum ('company', 'ngo', 'university', 'agency');
exception when duplicate_object then null; end $idem$;
do $idem$ begin
  create type engage.opportunity_kind as enum ('internship', 'job', 'project');
exception when duplicate_object then null; end $idem$;
do $idem$ begin
  create type engage.opportunity_status as enum ('draft', 'submitted', 'approved', 'rejected', 'closed');
exception when duplicate_object then null; end $idem$;
do $idem$ begin
  create type engage.opportunity_application_status as enum ('applied', 'shortlisted', 'declined', 'withdrawn', 'hired');
exception when duplicate_object then null; end $idem$;
do $idem$ begin
  create type engage.review_state as enum ('queued', 'in_review', 'reviewed');
exception when duplicate_object then null; end $idem$;
do $idem$ begin
  create type engage.reference_status as enum ('requested', 'assigned', 'issued', 'declined');
exception when duplicate_object then null; end $idem$;
do $idem$ begin
  create type engage.guest_session_status as enum ('scheduled', 'held', 'cancelled');
exception when duplicate_object then null; end $idem$;

do $idem$ begin
  create type engage.referral_event as enum ('clicked', 'applied', 'admitted', 'enrolled', 'paid');
exception when duplicate_object then null; end $idem$;
do $idem$ begin
  create type engage.referral_status as enum ('tracked', 'blocked', 'verified', 'voided');
exception when duplicate_object then null; end $idem$;

do $idem$ begin
  create type engage.consent_purpose as enum ('directory', 'newsletter', 'mentorship', 'donor_report',
                                              'testimonial', 'employer_contact', 'outcomes_report');
exception when duplicate_object then null; end $idem$;
do $idem$ begin
  create type engage.chapter_kind as enum ('country', 'state');
exception when duplicate_object then null; end $idem$;
do $idem$ begin
  create type engage.chapter_status as enum ('pending', 'approved', 'suspended');
exception when duplicate_object then null; end $idem$;
do $idem$ begin
  create type engage.mentorship_status as enum ('active', 'completed', 'ended');
exception when duplicate_object then null; end $idem$;
do $idem$ begin
  create type engage.event_kind as enum ('reunion', 'webinar', 'guest_talk');
exception when duplicate_object then null; end $idem$;
do $idem$ begin
  create type engage.rsvp_status as enum ('going', 'declined');
exception when duplicate_object then null; end $idem$;
do $idem$ begin
  create type engage.gift_status as enum ('pending', 'confirmed', 'refunded');
exception when duplicate_object then null; end $idem$;

do $idem$ begin
  create type engage.ceremony_kind as enum ('welcome', 'graduation');
exception when duplicate_object then null; end $idem$;
do $idem$ begin
  create type engage.ceremony_status as enum ('planned', 'held', 'cancelled');
exception when duplicate_object then null; end $idem$;
do $idem$ begin
  create type engage.circular_audience as enum ('staff', 'students', 'all');
exception when duplicate_object then null; end $idem$;
do $idem$ begin
  create type engage.banner_severity as enum ('info', 'warning', 'critical');
exception when duplicate_object then null; end $idem$;
do $idem$ begin
  create type engage.banner_audience as enum ('all', 'applicants', 'students', 'alumni', 'staff');
exception when duplicate_object then null; end $idem$;
do $idem$ begin
  create type engage.news_kind as enum ('news', 'event', 'press_release', 'media_coverage');
exception when duplicate_object then null; end $idem$;
do $idem$ begin
  create type engage.publication_status as enum ('draft', 'in_review', 'published', 'archived');
exception when duplicate_object then null; end $idem$;
do $idem$ begin
  create type engage.signpost_kind as enum ('support', 'emergency');
exception when duplicate_object then null; end $idem$;

do $idem$ begin
  create type engage.survey_window as enum ('six_months', 'twelve_months');
exception when duplicate_object then null; end $idem$;
do $idem$ begin
  create type engage.survey_status as enum ('pending', 'sent', 'completed', 'closed');
exception when duplicate_object then null; end $idem$;
do $idem$ begin
  create type engage.outcome_work as enum ('work', 'further_study', 'both', 'neither');
exception when duplicate_object then null; end $idem$;
do $idem$ begin
  create type engage.review_status as enum ('draft', 'signed');
exception when duplicate_object then null; end $idem$;
do $idem$ begin
  create type engage.risk_rating as enum ('low', 'medium', 'high', 'critical');
exception when duplicate_object then null; end $idem$;
do $idem$ begin
  create type engage.risk_status as enum ('open', 'mitigated', 'closed');
exception when duplicate_object then null; end $idem$;
