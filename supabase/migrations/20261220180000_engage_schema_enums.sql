-- H: the engage schema (Pack S2). Careers, alumni, communications, reports and governance.
create schema if not exists engage;

-- The pipeline keeps four message classes apart so a marketing opt-out never
-- silences a notice the student must receive (D42, D65).
create type engage.message_class as enum ('transactional', 'run_status', 'breach', 'consent', 'marketing');
create type engage.message_channel as enum ('email', 'sms', 'in_portal');
create type engage.message_status as enum ('queued', 'sent', 'failed', 'suppressed', 'skipped', 'cancelled');
create type engage.campaign_status as enum ('draft', 'scheduled', 'sending', 'sent', 'cancelled');

create type engage.employer_status as enum ('registered', 'verified', 'suspended');
create type engage.employer_type as enum ('company', 'ngo', 'university', 'agency');
create type engage.opportunity_kind as enum ('internship', 'job', 'project');
create type engage.opportunity_status as enum ('draft', 'submitted', 'approved', 'rejected', 'closed');
create type engage.opportunity_application_status as enum ('applied', 'shortlisted', 'declined', 'withdrawn', 'hired');
create type engage.review_state as enum ('queued', 'in_review', 'reviewed');
create type engage.reference_status as enum ('requested', 'assigned', 'issued', 'declined');
create type engage.guest_session_status as enum ('scheduled', 'held', 'cancelled');

create type engage.referral_event as enum ('clicked', 'applied', 'admitted', 'enrolled', 'paid');
create type engage.referral_status as enum ('tracked', 'blocked', 'verified', 'voided');

create type engage.consent_purpose as enum ('directory', 'newsletter', 'mentorship', 'donor_report',
                                            'testimonial', 'employer_contact', 'outcomes_report');
create type engage.chapter_kind as enum ('country', 'state');
create type engage.chapter_status as enum ('pending', 'approved', 'suspended');
create type engage.mentorship_status as enum ('active', 'completed', 'ended');
create type engage.event_kind as enum ('reunion', 'webinar', 'guest_talk');
create type engage.rsvp_status as enum ('going', 'declined');
create type engage.gift_status as enum ('pending', 'confirmed', 'refunded');

create type engage.ceremony_kind as enum ('welcome', 'graduation');
create type engage.ceremony_status as enum ('planned', 'held', 'cancelled');
create type engage.circular_audience as enum ('staff', 'students', 'all');
create type engage.banner_severity as enum ('info', 'warning', 'critical');
create type engage.banner_audience as enum ('all', 'applicants', 'students', 'alumni', 'staff');
create type engage.news_kind as enum ('news', 'event', 'press_release', 'media_coverage');
create type engage.publication_status as enum ('draft', 'in_review', 'published', 'archived');
create type engage.signpost_kind as enum ('support', 'emergency');

create type engage.survey_window as enum ('six_months', 'twelve_months');
create type engage.survey_status as enum ('pending', 'sent', 'completed', 'closed');
create type engage.outcome_work as enum ('work', 'further_study', 'both', 'neither');
create type engage.review_status as enum ('draft', 'signed');
create type engage.risk_rating as enum ('low', 'medium', 'high', 'critical');
create type engage.risk_status as enum ('open', 'mitigated', 'closed');
