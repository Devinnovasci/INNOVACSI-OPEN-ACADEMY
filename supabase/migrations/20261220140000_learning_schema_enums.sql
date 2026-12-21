-- D: the learning bounded context. D owns authoring, staffing and delivery; B owns the catalogue and the run.

create schema if not exists learning;

comment on schema learning is
  'Group D: course authoring, build commissions, the pool, staffing, live and recorded delivery, community and content operations.';

do $idem$ begin
  create type learning.version_state as enum (
    'draft', 'submitted', 'in_review', 'approved', 'published', 'retired'
  );
exception when duplicate_object then null; end $idem$;

-- There is no quiz kind: a guide is quiz-free and questions live in the bank (E).
do $idem$ begin
  create type learning.lesson_kind as enum (
    'video', 'reading', 'practice', 'demo', 'live', 'project_brief'
  );
exception when duplicate_object then null; end $idem$;

do $idem$ begin
  create type learning.test_result as enum ('pass', 'fail', 'pending');
exception when duplicate_object then null; end $idem$;

do $idem$ begin
  create type learning.licence_item as enum ('dataset', 'image', 'video', 'reading');
exception when duplicate_object then null; end $idem$;

do $idem$ begin
  create type learning.review_outcome as enum ('passed', 'returned', 'failed');
exception when duplicate_object then null; end $idem$;

do $idem$ begin
  create type learning.commission_status as enum (
    'commissioned', 'building', 'submitted', 'approved', 'paid'
  );
exception when duplicate_object then null; end $idem$;

do $idem$ begin
  create type learning.pool_role as enum ('instructor', 'mentor', 'moderator', 'invigilator');
exception when duplicate_object then null; end $idem$;

do $idem$ begin
  create type learning.pool_status as enum (
    'applied', 'vetted', 'onboarded', 'listed', 'probation', 'left'
  );
exception when duplicate_object then null; end $idem$;

do $idem$ begin
  create type learning.pool_outcome as enum ('approved', 'refused', 'deferred');
exception when duplicate_object then null; end $idem$;

do $idem$ begin
  create type learning.demand_status as enum ('draft', 'cost_approved', 'staffed');
exception when duplicate_object then null; end $idem$;

do $idem$ begin
  create type learning.delivery_status as enum ('proposed', 'accepted', 'declined', 'confirmed');
exception when duplicate_object then null; end $idem$;

do $idem$ begin
  create type learning.session_status as enum ('scheduled', 'held', 'failed', 'recorded');
exception when duplicate_object then null; end $idem$;

do $idem$ begin
  create type learning.session_adapter as enum ('zoom', 'google_meet', 'microsoft_teams', 'jitsi');
exception when duplicate_object then null; end $idem$;

do $idem$ begin
  create type learning.report_status as enum ('open', 'acknowledged', 'investigating', 'decided', 'withdrawn');
exception when duplicate_object then null; end $idem$;

do $idem$ begin
  create type learning.takedown_status as enum ('received', 'acknowledged', 'removed', 'resolved', 'rejected');
exception when duplicate_object then null; end $idem$;

do $idem$ begin
  create type learning.announcement_scope as enum ('academy', 'domain', 'family', 'run');
exception when duplicate_object then null; end $idem$;

do $idem$ begin
  create type learning.announcement_severity as enum ('info', 'important', 'urgent');
exception when duplicate_object then null; end $idem$;

do $idem$ begin
  create type learning.link_status as enum ('ok', 'broken', 'unchecked');
exception when duplicate_object then null; end $idem$;
