-- Migration 0010: Communications, alumni, careers, support, reports and governance
-- InnovaSci Open Academy - SM-H
-- One outbox pipeline for every email and SMS; alumni and referral; employer
-- access; helpdesk; wellbeing; student voice; reports; governance; public site.

CREATE SCHEMA IF NOT EXISTS comms;
CREATE SCHEMA IF NOT EXISTS alumni;
CREATE SCHEMA IF NOT EXISTS careers;
CREATE SCHEMA IF NOT EXISTS support;
CREATE SCHEMA IF NOT EXISTS reporting;
CREATE SCHEMA IF NOT EXISTS governance;
CREATE SCHEMA IF NOT EXISTS content;

DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE comms.message_class AS ENUM (
        'critical', 'run_status', 'legal', 'transactional', 'marketing'
      );
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;
DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE comms.channel AS ENUM ('email', 'sms', 'in_portal');
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;
DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE comms.delivery_status AS ENUM ('queued', 'sent', 'delivered', 'failed', 'suppressed');
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;
DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE comms.suppression_reason AS ENUM ('bounce', 'complaint', 'unsubscribe');
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;
DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE comms.template_status AS ENUM ('draft', 'approved', 'retired');
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;

ALTER TABLE platform.outbox
  ADD COLUMN IF NOT EXISTS class text
    CHECK (class IS NULL OR class IN ('critical','run_status','legal','transactional','marketing')),
  ADD COLUMN IF NOT EXISTS recipient_ref text,
  ADD COLUMN IF NOT EXISTS template_code text,
  ADD COLUMN IF NOT EXISTS idempotency_key text,
  ADD COLUMN IF NOT EXISTS next_attempt_at timestamptz,
  ADD COLUMN IF NOT EXISTS dead_lettered_at timestamptz;

CREATE UNIQUE INDEX IF NOT EXISTS uq_outbox_idempotency
  ON platform.outbox (idempotency_key)
  WHERE idempotency_key IS NOT NULL;

CREATE INDEX IF NOT EXISTS idx_outbox_dispatch
  ON platform.outbox (created_at)
  WHERE processed_at IS NULL AND dead_lettered_at IS NULL;

CREATE TABLE IF NOT EXISTS comms.templates (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid (),
  code text NOT NULL,
  class comms.message_class NOT NULL,
  locale text NOT NULL DEFAULT 'en',
  version int NOT NULL CHECK (version > 0),
  subject text NOT NULL,
  body text NOT NULL,
  merge_schema jsonb NOT NULL DEFAULT '{"required":[]}'::jsonb,
  status comms.template_status NOT NULL DEFAULT 'draft',
  approved_by uuid REFERENCES auth.users (id),
  approved_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now (),
  UNIQUE (code, locale, version)
);

CREATE INDEX IF NOT EXISTS idx_templates_code_status ON comms.templates (code, status);

CREATE TABLE IF NOT EXISTS comms.segments (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid (),
  code text NOT NULL UNIQUE,
  definition jsonb NOT NULL DEFAULT '{}'::jsonb,
  created_by uuid REFERENCES auth.users (id),
  created_at timestamptz NOT NULL DEFAULT now ()
);

CREATE TABLE IF NOT EXISTS comms.subscribers (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid (),
  email citext NOT NULL UNIQUE,
  name text,
  consent_id uuid REFERENCES platform.consents (id),
  unsubscribed_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now ()
);

CREATE TABLE IF NOT EXISTS comms.campaigns (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid (),
  name text NOT NULL,
  template_id uuid NOT NULL REFERENCES comms.templates (id),
  segment_id uuid REFERENCES comms.segments (id),
  scheduled_at timestamptz,
  status text NOT NULL DEFAULT 'draft'
    CHECK (status IN ('draft','scheduled','sending','sent','cancelled')),
  created_by uuid REFERENCES auth.users (id),
  approved_by uuid REFERENCES auth.users (id),
  created_at timestamptz NOT NULL DEFAULT now ()
);

CREATE TABLE IF NOT EXISTS comms.messages (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid (),
  outbox_id uuid NOT NULL REFERENCES platform.outbox (id) ON DELETE CASCADE,
  event_type text NOT NULL,
  class comms.message_class NOT NULL,
  channel comms.channel NOT NULL,
  stream text NOT NULL DEFAULT 'transactional'
    CHECK (stream IN ('transactional','broadcast','internal')),
  recipient_id uuid REFERENCES auth.users (id) ON DELETE SET NULL,
  recipient_ref text,
  template_id uuid NOT NULL REFERENCES comms.templates (id),
  subject text,
  body text NOT NULL,
  payload jsonb NOT NULL DEFAULT '{}'::jsonb,
  unsubscribe_token text,
  created_at timestamptz NOT NULL DEFAULT now (),
  UNIQUE (outbox_id, channel)
);

CREATE INDEX IF NOT EXISTS idx_messages_recipient ON comms.messages (recipient_id, created_at DESC);

CREATE TABLE IF NOT EXISTS comms.deliveries (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid (),
  message_id uuid NOT NULL UNIQUE REFERENCES comms.messages (id) ON DELETE CASCADE,
  channel comms.channel NOT NULL,
  provider text NOT NULL,
  provider_stream text NOT NULL DEFAULT 'transactional',
  status comms.delivery_status NOT NULL DEFAULT 'queued',
  provider_id text,
  attempts int NOT NULL DEFAULT 0 CHECK (attempts >= 0),
  last_error text,
  sent_at timestamptz,
  delivered_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now ()
);

CREATE INDEX IF NOT EXISTS idx_deliveries_status ON comms.deliveries (status, created_at);
CREATE INDEX IF NOT EXISTS idx_deliveries_channel_day ON comms.deliveries (channel, created_at);

CREATE TABLE IF NOT EXISTS comms.suppressions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid (),
  channel comms.channel NOT NULL,
  address_hash text NOT NULL,
  reason comms.suppression_reason NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now (),
  revoked_at timestamptz,
  UNIQUE (channel, address_hash)
);

CREATE TABLE IF NOT EXISTS comms.unsubscribe_tokens (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid (),
  token_hash text NOT NULL UNIQUE,
  user_id uuid REFERENCES auth.users (id) ON DELETE CASCADE,
  email citext,
  created_at timestamptz NOT NULL DEFAULT now (),
  used_at timestamptz
);

CREATE TABLE IF NOT EXISTS comms.notifications (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid (),
  user_id uuid NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  message_id uuid REFERENCES comms.messages (id) ON DELETE CASCADE,
  title text NOT NULL,
  body text NOT NULL,
  read_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now ()
);

CREATE INDEX IF NOT EXISTS idx_notifications_user ON comms.notifications (user_id, read_at, created_at DESC);

CREATE TABLE IF NOT EXISTS comms.dead_letters (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid (),
  outbox_id uuid REFERENCES platform.outbox (id) ON DELETE SET NULL,
  event_type text,
  payload jsonb NOT NULL DEFAULT '{}'::jsonb,
  error text NOT NULL,
  attempts int NOT NULL DEFAULT 0,
  created_at timestamptz NOT NULL DEFAULT now ()
);

CREATE TABLE IF NOT EXISTS alumni.alumni_profiles (
  person_id uuid PRIMARY KEY REFERENCES auth.users (id) ON DELETE CASCADE,
  became_alumnus_at timestamptz NOT NULL DEFAULT now (),
  directory_opt_in boolean NOT NULL DEFAULT false,
  consent_id uuid REFERENCES platform.consents (id),
  created_at timestamptz NOT NULL DEFAULT now ()
);

CREATE TABLE IF NOT EXISTS alumni.referral_codes (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid (),
  person_id uuid NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  code text NOT NULL UNIQUE,
  active boolean NOT NULL DEFAULT true,
  created_at timestamptz NOT NULL DEFAULT now ()
);

CREATE TABLE IF NOT EXISTS alumni.referral_events (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid (),
  code text NOT NULL REFERENCES alumni.referral_codes (code) ON DELETE CASCADE,
  event text NOT NULL CHECK (event IN ('click','apply','admit','enrol')),
  person_id uuid REFERENCES auth.users (id) ON DELETE SET NULL,
  at timestamptz NOT NULL DEFAULT now (),
  metadata jsonb NOT NULL DEFAULT '{}'::jsonb,
  attribution_expires_at timestamptz
);

CREATE INDEX IF NOT EXISTS idx_referral_events_code ON alumni.referral_events (code, at DESC);

CREATE TABLE IF NOT EXISTS alumni.referral_reviews (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid (),
  referral_code text NOT NULL,
  referrer_id uuid NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  referred_id uuid NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  match_kind text NOT NULL CHECK (match_kind IN ('email','phone','government_id','payment_instrument','self_referral')),
  match_hash text,
  status text NOT NULL DEFAULT 'open' CHECK (status IN ('open','cleared','abuse')),
  reviewer_id uuid REFERENCES auth.users (id),
  sanction text,
  created_at timestamptz NOT NULL DEFAULT now ()
);

CREATE TABLE IF NOT EXISTS alumni.match_hashes (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid (),
  person_id uuid NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  kind text NOT NULL CHECK (kind IN ('email','phone','government_id','payment_instrument')),
  hash text NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now (),
  UNIQUE (person_id, kind, hash)
);

CREATE TABLE IF NOT EXISTS alumni.referral_credits (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid (),
  referrer_id uuid NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  referred_id uuid NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  amount_minor bigint NOT NULL CHECK (amount_minor > 0),
  currency char(3) NOT NULL DEFAULT 'NGN',
  status text NOT NULL DEFAULT 'issued'
    CHECK (status IN ('pending','issued','voided','expired')),
  issued_at timestamptz NOT NULL DEFAULT now (),
  expires_on date NOT NULL,
  source_event_id uuid REFERENCES alumni.referral_events (id) ON DELETE SET NULL,
  programme_id uuid REFERENCES org.programmes (id),
  intake_id uuid REFERENCES academic.intakes (id),
  created_at timestamptz NOT NULL DEFAULT now (),
  UNIQUE (referrer_id, referred_id)
);

CREATE INDEX IF NOT EXISTS idx_referral_credits_referrer ON alumni.referral_credits (referrer_id, status);

CREATE TABLE IF NOT EXISTS careers.partners (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid (),
  name text NOT NULL,
  kind text NOT NULL DEFAULT 'employer',
  contact_name text,
  contact_email citext NOT NULL,
  terms_version text NOT NULL,
  terms_accepted_at timestamptz,
  status text NOT NULL DEFAULT 'pending'
    CHECK (status IN ('pending','verified','suspended')),
  verified_by uuid REFERENCES auth.users (id),
  verified_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now ()
);

CREATE TABLE IF NOT EXISTS careers.partner_users (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid (),
  partner_id uuid NOT NULL REFERENCES careers.partners (id) ON DELETE CASCADE,
  user_id uuid NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  role text NOT NULL DEFAULT 'member' CHECK (role IN ('owner','member')),
  status text NOT NULL DEFAULT 'active' CHECK (status IN ('active','revoked')),
  created_at timestamptz NOT NULL DEFAULT now (),
  UNIQUE (partner_id, user_id)
);

CREATE TABLE IF NOT EXISTS careers.opportunities (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid (),
  partner_id uuid NOT NULL REFERENCES careers.partners (id) ON DELETE CASCADE,
  kind text NOT NULL CHECK (kind IN ('internship','job','project')),
  title text NOT NULL,
  description text NOT NULL,
  status text NOT NULL DEFAULT 'draft'
    CHECK (status IN ('draft','submitted','approved','rejected','closed')),
  approved_by uuid REFERENCES auth.users (id),
  approved_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now ()
);

CREATE INDEX IF NOT EXISTS idx_opportunities_status ON careers.opportunities (status, created_at DESC);

CREATE TABLE IF NOT EXISTS careers.opportunity_applications (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid (),
  opportunity_id uuid NOT NULL REFERENCES careers.opportunities (id) ON DELETE CASCADE,
  student_id uuid NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  status text NOT NULL DEFAULT 'submitted'
    CHECK (status IN ('submitted','shortlisted','offered','accepted','rejected','withdrawn')),
  cover_note text,
  submitted_at timestamptz NOT NULL DEFAULT now (),
  UNIQUE (opportunity_id, student_id)
);

CREATE TABLE IF NOT EXISTS careers.guidance_slots (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid (),
  officer_id uuid NOT NULL REFERENCES auth.users (id),
  starts_at timestamptz NOT NULL,
  ends_at timestamptz NOT NULL,
  capacity int NOT NULL DEFAULT 1 CHECK (capacity > 0),
  mode text NOT NULL DEFAULT 'video' CHECK (mode IN ('video','phone','in_person')),
  status text NOT NULL DEFAULT 'open' CHECK (status IN ('open','full','cancelled')),
  created_at timestamptz NOT NULL DEFAULT now (),
  CHECK (ends_at > starts_at)
);

CREATE TABLE IF NOT EXISTS careers.guidance_bookings (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid (),
  slot_id uuid NOT NULL REFERENCES careers.guidance_slots (id) ON DELETE CASCADE,
  student_id uuid NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  status text NOT NULL DEFAULT 'booked'
    CHECK (status IN ('booked','attended','cancelled','no_show')),
  booked_at timestamptz NOT NULL DEFAULT now (),
  UNIQUE (slot_id, student_id)
);

CREATE TABLE IF NOT EXISTS careers.portfolio_reviews (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid (),
  student_id uuid NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  programme_id uuid REFERENCES org.programmes (id),
  reviewed_by uuid NOT NULL REFERENCES auth.users (id),
  outcome text NOT NULL CHECK (outcome IN ('ready','needs_work','not_reviewed')),
  notes text,
  reviewed_at timestamptz NOT NULL DEFAULT now ()
);

CREATE TABLE IF NOT EXISTS careers.guest_sessions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid (),
  partner_id uuid NOT NULL REFERENCES careers.partners (id) ON DELETE CASCADE,
  title text NOT NULL,
  live_session_id uuid,
  scheduled_by uuid REFERENCES auth.users (id),
  status text NOT NULL DEFAULT 'scheduled'
    CHECK (status IN ('scheduled','completed','cancelled')),
  created_at timestamptz NOT NULL DEFAULT now ()
);

CREATE TABLE IF NOT EXISTS support.tickets (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid (),
  requester_id uuid NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  category text NOT NULL
    CHECK (category IN ('technical','academic','payment','account','conduct','wellbeing')),
  subject text NOT NULL,
  body text NOT NULL,
  status text NOT NULL DEFAULT 'open'
    CHECK (status IN ('open','acknowledged','resolved','closed')),
  assigned_to uuid REFERENCES auth.users (id),
  acknowledged_at timestamptz,
  resolved_at timestamptz,
  conduct_case_id uuid REFERENCES assessment.conduct_cases (id) ON DELETE SET NULL,
  sla_due_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now ()
);

CREATE INDEX IF NOT EXISTS idx_tickets_status ON support.tickets (status, created_at);

CREATE TABLE IF NOT EXISTS support.ticket_events (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid (),
  ticket_id uuid NOT NULL REFERENCES support.tickets (id) ON DELETE CASCADE,
  actor_id uuid REFERENCES auth.users (id) ON DELETE SET NULL,
  kind text NOT NULL,
  detail text,
  created_at timestamptz NOT NULL DEFAULT now ()
);

CREATE TABLE IF NOT EXISTS support.lookups (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid (),
  staff_id uuid NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  student_id uuid NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  reason text NOT NULL,
  fields jsonb NOT NULL DEFAULT '{}'::jsonb,
  at timestamptz NOT NULL DEFAULT now ()
);

CREATE INDEX IF NOT EXISTS idx_support_lookups_student ON support.lookups (student_id, at DESC);

CREATE TABLE IF NOT EXISTS support.wellbeing_resources (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid (),
  name text NOT NULL,
  description text,
  url text NOT NULL,
  country char(2),
  kind text NOT NULL DEFAULT 'service',
  reviewed_at date NOT NULL,
  review_due date NOT NULL,
  active boolean NOT NULL DEFAULT true,
  CHECK (review_due > reviewed_at)
);

CREATE TABLE IF NOT EXISTS support.student_reps (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid (),
  level_run_id uuid NOT NULL REFERENCES academic.level_runs (id) ON DELETE CASCADE,
  student_id uuid NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  chosen_at timestamptz NOT NULL DEFAULT now (),
  term text NOT NULL,
  UNIQUE (level_run_id, student_id, term)
);

CREATE TABLE IF NOT EXISTS support.rep_meetings (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid (),
  level_run_id uuid NOT NULL REFERENCES academic.level_runs (id) ON DELETE CASCADE,
  held_on date NOT NULL,
  minutes text NOT NULL,
  created_by uuid REFERENCES auth.users (id),
  created_at timestamptz NOT NULL DEFAULT now ()
);

CREATE TABLE IF NOT EXISTS governance.kpis (
  code text PRIMARY KEY,
  name text NOT NULL,
  target numeric NOT NULL,
  unit text NOT NULL DEFAULT 'percent',
  active boolean NOT NULL DEFAULT true,
  updated_by uuid REFERENCES auth.users (id),
  updated_at timestamptz NOT NULL DEFAULT now ()
);

CREATE TABLE IF NOT EXISTS governance.annual_reviews (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid (),
  family_id uuid NOT NULL REFERENCES org.programme_families (id) ON DELETE CASCADE,
  year int NOT NULL,
  author_id uuid REFERENCES auth.users (id),
  signed_by uuid REFERENCES auth.users (id),
  signed_at timestamptz,
  summary text,
  completion_rate numeric,
  repeat_rate numeric,
  evaluation_avg numeric,
  moderation_outcomes text,
  complaints int,
  employer_feedback text,
  viability numeric,
  status text NOT NULL DEFAULT 'draft' CHECK (status IN ('draft','signed')),
  created_at timestamptz NOT NULL DEFAULT now (),
  UNIQUE (family_id, year)
);

CREATE TABLE IF NOT EXISTS governance.review_actions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid (),
  review_id uuid NOT NULL REFERENCES governance.annual_reviews (id) ON DELETE CASCADE,
  description text NOT NULL,
  owner uuid REFERENCES auth.users (id),
  due_on date,
  status text NOT NULL DEFAULT 'open' CHECK (status IN ('open','done','overdue')),
  closed_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now ()
);

CREATE TABLE IF NOT EXISTS governance.risks (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid (),
  title text NOT NULL,
  owner uuid REFERENCES auth.users (id),
  rating text NOT NULL CHECK (rating IN ('low','medium','high','critical')),
  mitigation text,
  review_due date,
  status text NOT NULL DEFAULT 'open' CHECK (status IN ('open','mitigated','closed')),
  created_by uuid REFERENCES auth.users (id),
  created_at timestamptz NOT NULL DEFAULT now ()
);

CREATE TABLE IF NOT EXISTS governance.management_reviews (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid (),
  quarter text NOT NULL,
  held_on date NOT NULL,
  attendees uuid[] NOT NULL DEFAULT '{}',
  minutes_path text,
  created_by uuid REFERENCES auth.users (id),
  created_at timestamptz NOT NULL DEFAULT now ()
);

CREATE TABLE IF NOT EXISTS governance.policy_cycle (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid (),
  policy text NOT NULL UNIQUE,
  last_reviewed_on date NOT NULL,
  next_review_on date NOT NULL,
  owner uuid REFERENCES auth.users (id),
  CHECK (next_review_on > last_reviewed_on)
);

CREATE TABLE IF NOT EXISTS content.data_keys (
  key text PRIMARY KEY,
  description text NOT NULL,
  source_table text NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now ()
);

CREATE TABLE IF NOT EXISTS content.pages (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid (),
  slug text NOT NULL UNIQUE,
  title text NOT NULL,
  status text NOT NULL DEFAULT 'draft' CHECK (status IN ('draft','published','archived')),
  is_data_rendered boolean NOT NULL DEFAULT false,
  created_by uuid REFERENCES auth.users (id),
  updated_by uuid REFERENCES auth.users (id),
  published_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now ()
);

CREATE TABLE IF NOT EXISTS content.page_versions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid (),
  page_id uuid NOT NULL REFERENCES content.pages (id) ON DELETE CASCADE,
  version int NOT NULL CHECK (version > 0),
  title text NOT NULL,
  status text NOT NULL DEFAULT 'draft',
  created_by uuid REFERENCES auth.users (id),
  created_at timestamptz NOT NULL DEFAULT now (),
  published_at timestamptz,
  UNIQUE (page_id, version)
);

CREATE TABLE IF NOT EXISTS content.blocks (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid (),
  page_id uuid NOT NULL REFERENCES content.pages (id) ON DELETE CASCADE,
  position int NOT NULL CHECK (position >= 0),
  kind text NOT NULL CHECK (kind IN ('rich_text','data')),
  source text NOT NULL CHECK (source IN ('editorial','data')),
  data_key text REFERENCES content.data_keys (key),
  body text,
  version int NOT NULL DEFAULT 1,
  status text NOT NULL DEFAULT 'draft' CHECK (status IN ('draft','published')),
  created_at timestamptz NOT NULL DEFAULT now (),
  UNIQUE (page_id, position, version)
);

-- ============================================================
-- COMMS SETTINGS AND HELPERS
-- ============================================================
CREATE OR REPLACE FUNCTION comms.setting_int(p_key text, p_default int)
RETURNS int
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT COALESCE(NULLIF(platform.settings_get(p_key) #>> '{}','null'), p_default::text)::int;
$$;

CREATE OR REPLACE FUNCTION comms.setting_text(p_key text, p_default text)
RETURNS text
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT COALESCE(NULLIF(platform.settings_get(p_key) #>> '{}','null'), p_default);
$$;

CREATE OR REPLACE FUNCTION comms.address_hash(p_address text)
RETURNS text
LANGUAGE sql
IMMUTABLE
SET search_path = ''
AS $$
  SELECT encode(extensions.digest(lower(trim(p_address)), 'sha256'), 'hex');
$$;

CREATE OR REPLACE FUNCTION comms.infer_class(p_event_type text)
RETURNS comms.message_class
LANGUAGE sql
IMMUTABLE
SET search_path = ''
AS $$
  SELECT CASE
    WHEN p_event_type LIKE '%incident%' OR p_event_type LIKE '%critical%' THEN 'critical'::comms.message_class
    WHEN p_event_type LIKE '%conduct%' OR p_event_type LIKE '%revoked%'
      OR p_event_type LIKE '%legal%' OR p_event_type LIKE '%blocked%' THEN 'legal'::comms.message_class
    WHEN p_event_type LIKE '%result%' OR p_event_type LIKE '%run%' THEN 'run_status'::comms.message_class
    WHEN p_event_type LIKE '%marketing%' OR p_event_type LIKE '%newsletter%'
      OR p_event_type LIKE '%reunion%' OR p_event_type LIKE '%campaign%' THEN 'marketing'::comms.message_class
    ELSE 'transactional'::comms.message_class
  END;
$$;

CREATE OR REPLACE FUNCTION comms.sms_supported(p_country char(2))
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT COALESCE(platform.settings_get('comms.sms.supported_countries') ? p_country, false);
$$;

CREATE OR REPLACE FUNCTION comms.sms_cap_reached()
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT (
    SELECT count(*) FROM comms.deliveries
    WHERE channel = 'sms' AND created_at >= current_date
  ) >= comms.setting_int('comms.sms.daily_cap', 500);
$$;

CREATE OR REPLACE FUNCTION comms.has_marketing_consent(p_user_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT p_user_id IS NOT NULL AND platform.has_consent(p_user_id, 'marketing');
$$;

CREATE OR REPLACE FUNCTION comms.resolve_recipient(p_ref text)
RETURNS TABLE (user_id uuid, email citext, phone citext, country char(2), subscriber_id uuid)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_uuid uuid;
BEGIN
  IF p_ref IS NULL OR length(trim(p_ref)) = 0 THEN
    RETURN;
  END IF;

  BEGIN
    v_uuid := p_ref::uuid;
  EXCEPTION WHEN invalid_text_representation THEN
    v_uuid := NULL;
  END;

  IF v_uuid IS NOT NULL THEN
    RETURN QUERY
      SELECT p.user_id, u.email::public.citext, p.phone, p.country_code, NULL::uuid
      FROM core.profiles p
      JOIN auth.users u ON u.id = p.user_id
      WHERE p.user_id = v_uuid
      LIMIT 1;
    RETURN;
  END IF;

  IF position('@' IN p_ref) > 0 THEN
    RETURN QUERY
      SELECT p.user_id, u.email::public.citext, p.phone, p.country_code, NULL::uuid
      FROM auth.users u
      LEFT JOIN core.profiles p ON p.user_id = u.id
      WHERE lower(u.email::text) = lower(p_ref)
      LIMIT 1;
    IF FOUND THEN
      RETURN;
    END IF;
    RETURN QUERY
      SELECT NULL::uuid, s.email::public.citext, NULL::public.citext, NULL::char(2), s.id
      FROM comms.subscribers s
      WHERE lower(s.email::text) = lower(p_ref)
      LIMIT 1;
    RETURN;
  END IF;

  RETURN QUERY
    SELECT p.user_id, u.email::public.citext, p.phone, p.country_code, NULL::uuid
    FROM core.profiles p
    JOIN auth.users u ON u.id = p.user_id
    WHERE p.phone = p_ref::public.citext
    LIMIT 1;
END;
$$;

CREATE OR REPLACE FUNCTION comms.is_suppressed(
  p_channel comms.channel,
  p_address text,
  p_class comms.message_class
)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT EXISTS (
    SELECT 1 FROM comms.suppressions s
    WHERE s.channel = p_channel
      AND s.address_hash = comms.address_hash(p_address)
      AND s.revoked_at IS NULL
      AND (
        s.reason IN ('bounce','complaint')
        OR (s.reason = 'unsubscribe' AND p_class = 'marketing')
      )
  );
$$;

CREATE OR REPLACE FUNCTION comms.template_missing(p_template_id uuid, p_payload jsonb)
RETURNS text
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_key text;
  v_value jsonb;
BEGIN
  FOR v_key IN
    SELECT DISTINCT k FROM (
      SELECT jsonb_array_elements_text(COALESCE(t.merge_schema->'required','[]'::jsonb)) AS k
      FROM comms.templates t WHERE t.id = p_template_id
      UNION ALL
      SELECT (regexp_matches(t.subject || ' ' || t.body, '\{\{([a-z_]+)\}\}', 'g'))[1] AS k
      FROM comms.templates t WHERE t.id = p_template_id
    ) q
  LOOP
    IF NOT (p_payload ? v_key) THEN
      RETURN v_key;
    END IF;
    v_value := p_payload -> v_key;
    IF v_value IS NULL
       OR jsonb_typeof(v_value) = 'null'
       OR (jsonb_typeof(v_value) = 'string' AND length(trim(v_value #>> '{}')) = 0) THEN
      RETURN v_key;
    END IF;
  END LOOP;
  RETURN NULL;
END;
$$;

CREATE OR REPLACE FUNCTION comms.render(p_text text, p_payload jsonb, p_unsubscribe_token text DEFAULT NULL)
RETURNS text
LANGUAGE plpgsql
STABLE
SET search_path = ''
AS $$
DECLARE
  v_key text;
  v_out text := COALESCE(p_text, '');
  v_base text := COALESCE(
    (SELECT platform.settings_get('comms.marketing.unsubscribe_base_url') #>> '{}'),
    'https://innovasciopenacademy.com.ng/unsubscribe');
BEGIN
  FOR v_key IN SELECT jsonb_object_keys(COALESCE(p_payload,'{}'::jsonb)) LOOP
    v_out := replace(v_out, '{{' || v_key || '}}', COALESCE(p_payload->>v_key,''));
  END LOOP;
  IF p_unsubscribe_token IS NOT NULL THEN
    v_out := v_out || E'\n\nUnsubscribe: ' || v_base || '?token=' || p_unsubscribe_token;
  END IF;
  RETURN v_out;
END;
$$;

CREATE OR REPLACE FUNCTION comms.new_unsubscribe_token(p_user_id uuid, p_email citext)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_token text;
BEGIN
  IF p_user_id IS NULL AND p_email IS NULL THEN
    RETURN NULL;
  END IF;
  v_token := encode(extensions.gen_random_bytes(24), 'hex');
  INSERT INTO comms.unsubscribe_tokens (token_hash, user_id, email)
  VALUES (encode(extensions.digest(v_token, 'sha256'), 'hex'), p_user_id, p_email);
  RETURN v_token;
END;
$$;

CREATE OR REPLACE FUNCTION comms.unsubscribe(p_token text)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_row comms.unsubscribe_tokens;
BEGIN
  SELECT * INTO v_row FROM comms.unsubscribe_tokens
  WHERE token_hash = encode(extensions.digest(p_token, 'sha256'), 'hex')
    AND used_at IS NULL;
  IF NOT FOUND THEN
    RETURN false;
  END IF;

  UPDATE comms.unsubscribe_tokens SET used_at = now() WHERE id = v_row.id;

  IF v_row.email IS NOT NULL THEN
    INSERT INTO comms.suppressions (channel, address_hash, reason)
    VALUES ('email', comms.address_hash(v_row.email::text), 'unsubscribe')
    ON CONFLICT (channel, address_hash) DO UPDATE
      SET reason = 'unsubscribe', revoked_at = NULL;
  END IF;

  IF v_row.user_id IS NOT NULL THEN
    UPDATE platform.consents
    SET withdrawn_at = now()
    WHERE user_id = v_row.user_id AND purpose_code = 'marketing' AND withdrawn_at IS NULL;
  END IF;

  RETURN true;
END;
$$;

CREATE OR REPLACE FUNCTION comms.record_bounce(
  p_channel comms.channel,
  p_address text,
  p_reason comms.suppression_reason DEFAULT 'bounce'
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF p_channel = 'in_portal' THEN
    RAISE EXCEPTION 'in_portal has no bounce address' USING ERRCODE = 'invalid_parameter_value';
  END IF;
  INSERT INTO comms.suppressions (channel, address_hash, reason)
  VALUES (p_channel, comms.address_hash(p_address), p_reason)
  ON CONFLICT (channel, address_hash) DO UPDATE
    SET reason = EXCLUDED.reason, revoked_at = NULL;

  PERFORM core.audit('COMMS_ADDRESS_SUPPRESSED', 'comms.suppressions', NULL, NULL,
    jsonb_build_object('channel', p_channel, 'reason', p_reason));
END;
$$;

CREATE OR REPLACE FUNCTION comms.mark_delivery(
  p_message_id uuid,
  p_status comms.delivery_status,
  p_provider_id text DEFAULT NULL,
  p_error text DEFAULT NULL
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  UPDATE comms.deliveries
  SET status = p_status,
      provider_id = COALESCE(p_provider_id, provider_id),
      last_error = p_error,
      attempts = attempts + 1,
      sent_at = CASE WHEN p_status IN ('sent','delivered') THEN COALESCE(sent_at, now()) ELSE sent_at END,
      delivered_at = CASE WHEN p_status = 'delivered' THEN COALESCE(delivered_at, now()) ELSE delivered_at END
  WHERE message_id = p_message_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Delivery not found' USING ERRCODE = 'no_data_found';
  END IF;
END;
$$;

CREATE OR REPLACE FUNCTION comms.enqueue_event(
  p_event_type text,
  p_payload jsonb,
  p_class comms.message_class DEFAULT 'transactional',
  p_recipient_ref text DEFAULT NULL,
  p_template_code text DEFAULT NULL,
  p_idempotency_key text DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_id uuid;
BEGIN
  INSERT INTO platform.outbox (event_type, payload, class, recipient_ref, template_code, idempotency_key)
  VALUES (p_event_type, p_payload, p_class::text, p_recipient_ref, p_template_code, p_idempotency_key)
  ON CONFLICT (idempotency_key) WHERE idempotency_key IS NOT NULL DO NOTHING
  RETURNING id INTO v_id;
  RETURN v_id;
END;
$$;

-- ============================================================
-- THE ONE OUTBOX CONSUMER
-- ============================================================
CREATE OR REPLACE FUNCTION comms.dispatch_outbox(p_limit int DEFAULT 100)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  r record;
  v_class comms.message_class;
  v_template comms.templates;
  v_ref text;
  v_rcpt record;
  v_missing text;
  v_channels comms.channel[];
  v_ch comms.channel;
  v_address text;
  v_status comms.delivery_status;
  v_stream text;
  v_body text;
  v_subject text;
  v_token text;
  v_message uuid;
  v_processed int := 0;
  v_messages int := 0;
  v_suppressed int := 0;
  v_dead int := 0;
  v_max_retries int := comms.setting_int('comms.retry.max', 5);
  v_attempts int;
BEGIN
  IF auth.uid() IS NOT NULL
     AND NOT (core.has_role('SystemAdmin') OR core.has_role('SuperAdmin')
              OR core.has_role('AlumniCommsOfficer')) THEN
    RAISE EXCEPTION 'Not authorised to dispatch the outbox'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  FOR r IN
    SELECT * FROM platform.outbox
    WHERE processed_at IS NULL
      AND dead_lettered_at IS NULL
      AND (next_attempt_at IS NULL OR next_attempt_at <= now())
    ORDER BY created_at
    LIMIT p_limit
    FOR UPDATE SKIP LOCKED
  LOOP
    BEGIN
      v_class := COALESCE(r.class, comms.infer_class(r.event_type)::text)::comms.message_class;

      SELECT * INTO v_template
      FROM comms.templates
      WHERE code = COALESCE(r.template_code, r.event_type)
        AND status = 'approved'
      ORDER BY version DESC
      LIMIT 1;
      IF NOT FOUND THEN
        INSERT INTO comms.dead_letters (outbox_id, event_type, payload, error, attempts)
        VALUES (r.id, r.event_type, r.payload,
                'no approved template for ' || COALESCE(r.template_code, r.event_type),
                r.attempts + 1);
        UPDATE platform.outbox
        SET processed_at = now(), dead_lettered_at = now(), attempts = attempts + 1,
            last_error = 'no approved template'
        WHERE id = r.id;
        v_dead := v_dead + 1;
        v_processed := v_processed + 1;
        CONTINUE;
      END IF;

      v_missing := comms.template_missing(v_template.id, r.payload);
      IF v_missing IS NOT NULL THEN
        INSERT INTO comms.dead_letters (outbox_id, event_type, payload, error, attempts)
        VALUES (r.id, r.event_type, r.payload,
                'unresolved merge field: ' || v_missing, r.attempts + 1);
        UPDATE platform.outbox
        SET processed_at = now(), dead_lettered_at = now(), attempts = attempts + 1,
            last_error = 'unresolved merge field: ' || v_missing
        WHERE id = r.id;
        v_dead := v_dead + 1;
        v_processed := v_processed + 1;
        CONTINUE;
      END IF;

      v_ref := COALESCE(r.recipient_ref, r.payload->>'recipient_id',
                        r.payload->>'user_id', r.payload->>'holder_id',
                        r.payload->>'student_id', r.payload->>'email');
      SELECT * INTO v_rcpt FROM comms.resolve_recipient(v_ref);
      IF NOT FOUND OR (v_rcpt.user_id IS NULL AND v_rcpt.email IS NULL) THEN
        INSERT INTO comms.dead_letters (outbox_id, event_type, payload, error, attempts)
        VALUES (r.id, r.event_type, r.payload, 'recipient could not be resolved', r.attempts + 1);
        UPDATE platform.outbox
        SET processed_at = now(), dead_lettered_at = now(), attempts = attempts + 1,
            last_error = 'recipient could not be resolved'
        WHERE id = r.id;
        v_dead := v_dead + 1;
        v_processed := v_processed + 1;
        CONTINUE;
      END IF;

      IF v_class = 'critical' THEN
        IF v_rcpt.phone IS NOT NULL
           AND comms.sms_supported(v_rcpt.country)
           AND NOT comms.sms_cap_reached() THEN
          v_channels := ARRAY['email','sms']::comms.channel[];
        ELSE
          v_channels := ARRAY['email','in_portal']::comms.channel[];
        END IF;
      ELSIF v_class = 'marketing' THEN
        v_channels := ARRAY['email']::comms.channel[];
      ELSE
        v_channels := ARRAY['email','in_portal']::comms.channel[];
      END IF;

      FOREACH v_ch IN ARRAY v_channels LOOP
        IF EXISTS (
          SELECT 1 FROM comms.messages m
          WHERE m.outbox_id = r.id AND m.channel = v_ch
        ) THEN
          CONTINUE;
        END IF;

        v_address := CASE
          WHEN v_ch = 'email' THEN v_rcpt.email::text
          WHEN v_ch = 'sms' THEN v_rcpt.phone::text
          ELSE NULL
        END;
        v_status := 'queued';

        IF v_class = 'marketing' THEN
          IF v_rcpt.user_id IS NOT NULL THEN
            IF NOT comms.has_marketing_consent(v_rcpt.user_id) THEN
              v_status := 'suppressed';
            END IF;
          ELSIF v_rcpt.subscriber_id IS NOT NULL THEN
            IF NOT EXISTS (
              SELECT 1 FROM comms.subscribers s
              WHERE s.id = v_rcpt.subscriber_id AND s.unsubscribed_at IS NULL
            ) THEN
              v_status := 'suppressed';
            END IF;
          END IF;
        END IF;

        IF v_ch <> 'in_portal' AND v_status = 'queued'
           AND v_address IS NOT NULL
           AND comms.is_suppressed(v_ch, v_address, v_class) THEN
          v_status := 'suppressed';
        END IF;

        v_token := NULL;
        IF v_class = 'marketing' AND v_status = 'queued' THEN
          v_token := comms.new_unsubscribe_token(v_rcpt.user_id, v_rcpt.email);
        END IF;

        v_stream := CASE
          WHEN v_class = 'marketing' THEN 'broadcast'
          WHEN v_ch = 'in_portal' THEN 'internal'
          ELSE 'transactional'
        END;
        v_body := comms.render(v_template.body, r.payload, v_token);
        v_subject := comms.render(v_template.subject, r.payload, NULL);

        INSERT INTO comms.messages
          (outbox_id, event_type, class, channel, stream, recipient_id, recipient_ref,
           template_id, subject, body, payload, unsubscribe_token)
        VALUES
          (r.id, r.event_type, v_class, v_ch, v_stream, v_rcpt.user_id, v_ref,
           v_template.id, v_subject, v_body, r.payload, v_token)
        RETURNING id INTO v_message;

        INSERT INTO comms.deliveries (message_id, channel, provider, provider_stream, status)
        VALUES (
          v_message, v_ch,
          CASE v_ch WHEN 'email' THEN 'postmark' WHEN 'sms' THEN 'termii' ELSE 'in_portal' END,
          v_stream, v_status
        );

        IF v_status = 'suppressed' THEN
          v_suppressed := v_suppressed + 1;
        END IF;

        IF v_ch = 'in_portal' AND v_status = 'queued' AND v_rcpt.user_id IS NOT NULL THEN
          INSERT INTO comms.notifications (user_id, message_id, title, body)
          VALUES (v_rcpt.user_id, v_message, v_subject, v_body);
        END IF;

        v_messages := v_messages + 1;
      END LOOP;

      UPDATE platform.outbox
      SET processed_at = now(), attempts = attempts + 1, last_error = NULL
      WHERE id = r.id;
      v_processed := v_processed + 1;

    EXCEPTION WHEN OTHERS THEN
      v_attempts := r.attempts + 1;
      UPDATE platform.outbox
      SET attempts = v_attempts,
          last_error = SQLERRM,
          next_attempt_at = now() + make_interval(mins => 5 * v_attempts)
      WHERE id = r.id;

      IF v_attempts >= v_max_retries THEN
        UPDATE platform.outbox SET dead_lettered_at = now() WHERE id = r.id;
        INSERT INTO comms.dead_letters (outbox_id, event_type, payload, error, attempts)
        VALUES (r.id, r.event_type, r.payload, SQLERRM, v_attempts);
        v_dead := v_dead + 1;
      END IF;
    END;
  END LOOP;

  RETURN jsonb_build_object(
    'processed', v_processed,
    'messages', v_messages,
    'suppressed', v_suppressed,
    'dead_letters', v_dead
  );
END;
$$;

-- ============================================================
-- ALUMNI
-- ============================================================
CREATE OR REPLACE FUNCTION alumni.create_referral_code(p_person_id uuid DEFAULT NULL)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_person uuid := COALESCE(p_person_id, auth.uid());
  v_code text;
  v_attempt int := 0;
BEGIN
  IF v_person IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = 'insufficient_privilege';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM alumni.alumni_profiles WHERE person_id = v_person) THEN
    RAISE EXCEPTION 'A referral code belongs to an alumnus' USING ERRCODE = 'check_violation';
  END IF;

  SELECT code INTO v_code FROM alumni.referral_codes
  WHERE person_id = v_person AND active
  ORDER BY created_at LIMIT 1;
  IF FOUND THEN
    RETURN v_code;
  END IF;

  LOOP
    v_code := 'IOA-' || upper(encode(extensions.gen_random_bytes(4), 'hex'));
    BEGIN
      INSERT INTO alumni.referral_codes (person_id, code) VALUES (v_person, v_code);
      RETURN v_code;
    EXCEPTION WHEN unique_violation THEN
      v_attempt := v_attempt + 1;
      IF v_attempt >= 5 THEN RAISE; END IF;
    END;
  END LOOP;
END;
$$;

CREATE OR REPLACE FUNCTION alumni.ensure_alumnus(p_person_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  INSERT INTO alumni.alumni_profiles (person_id)
  VALUES (p_person_id)
  ON CONFLICT (person_id) DO NOTHING;
  PERFORM alumni.create_referral_code(p_person_id);
END;
$$;

CREATE OR REPLACE FUNCTION alumni.certificate_issued()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF NEW.type = 'certificate' AND NEW.status = 'issued' AND NEW.holder_id IS NOT NULL
     AND (TG_OP = 'INSERT' OR OLD.status IS DISTINCT FROM 'issued') THEN
    PERFORM alumni.ensure_alumnus(NEW.holder_id);
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_certificate_alumnus ON credentials.documents;
CREATE TRIGGER trg_certificate_alumnus
AFTER INSERT OR UPDATE OF status ON credentials.documents
FOR EACH ROW EXECUTE FUNCTION alumni.certificate_issued();

CREATE OR REPLACE FUNCTION alumni.record_match_hash(
  p_person_id uuid,
  p_kind text,
  p_value text
)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_hash text;
BEGIN
  IF auth.uid() IS NULL
     OR NOT (core.has_role('DataProtectionOfficer') OR core.has_role('SystemAdmin')) THEN
    RAISE EXCEPTION 'Only the DPO records match hashes' USING ERRCODE = 'insufficient_privilege';
  END IF;
  IF p_kind NOT IN ('email','phone','government_id','payment_instrument') THEN
    RAISE EXCEPTION 'Unknown match kind' USING ERRCODE = 'invalid_parameter_value';
  END IF;
  v_hash := encode(extensions.digest(lower(trim(p_value)), 'sha256'), 'hex');
  INSERT INTO alumni.match_hashes (person_id, kind, hash)
  VALUES (p_person_id, p_kind, v_hash)
  ON CONFLICT (person_id, kind, hash) DO NOTHING;
  RETURN v_hash;
END;
$$;

CREATE OR REPLACE FUNCTION alumni.referral_block_reason(p_referrer uuid, p_referred uuid)
RETURNS text
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_kind text;
BEGIN
  IF p_referrer = p_referred THEN
    RETURN 'self_referral';
  END IF;

  IF EXISTS (SELECT 1 FROM admissions.student_ids WHERE person_id = p_referred)
     OR EXISTS (SELECT 1 FROM admissions.applications WHERE applicant_id = p_referred)
     OR EXISTS (SELECT 1 FROM core.profiles WHERE user_id = p_referred AND kind = 'student') THEN
    RETURN 'existing_student';
  END IF;

  SELECT a.kind INTO v_kind
  FROM alumni.match_hashes a
  JOIN alumni.match_hashes b ON b.kind = a.kind AND b.hash = a.hash
  WHERE a.person_id = p_referrer AND b.person_id = p_referred
  LIMIT 1;

  RETURN v_kind;
END;
$$;

CREATE OR REPLACE FUNCTION alumni.register_referral_click(
  p_code text,
  p_person_id uuid,
  p_metadata jsonb DEFAULT '{}'::jsonb
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_code alumni.referral_codes;
  v_reason text;
  v_hash text;
  v_review uuid;
  v_event uuid;
  v_days int := comms.setting_int('alumni.referral.attribution_days', 60);
BEGIN
  SELECT * INTO v_code FROM alumni.referral_codes WHERE code = p_code AND active;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('status', 'invalid_code');
  END IF;

  v_reason := alumni.referral_block_reason(v_code.person_id, p_person_id);
  IF v_reason IN ('self_referral', 'existing_student') THEN
    RETURN jsonb_build_object('status', 'blocked', 'reason', v_reason);
  END IF;

  IF v_reason IS NOT NULL THEN
    SELECT b.hash INTO v_hash
    FROM alumni.match_hashes a
    JOIN alumni.match_hashes b ON b.kind = a.kind AND b.hash = a.hash
    WHERE a.person_id = v_code.person_id AND b.person_id = p_person_id
      AND a.kind = v_reason
    LIMIT 1;

    INSERT INTO alumni.referral_reviews
      (referral_code, referrer_id, referred_id, match_kind, match_hash, status)
    VALUES
      (p_code, v_code.person_id, p_person_id, v_reason, v_hash, 'open')
    RETURNING id INTO v_review;

    RETURN jsonb_build_object('status', 'blocked_review', 'review_id', v_review, 'match_kind', v_reason);
  END IF;

  INSERT INTO alumni.referral_events
    (code, event, person_id, metadata, attribution_expires_at)
  VALUES
    (p_code, 'click', p_person_id, p_metadata, now() + make_interval(days => v_days))
  RETURNING id INTO v_event;

  RETURN jsonb_build_object(
    'status', 'attributed',
    'event_id', v_event,
    'attribution_expires_at', now() + make_interval(days => v_days)
  );
END;
$$;

CREATE OR REPLACE FUNCTION alumni.record_referral_event(
  p_code text,
  p_person_id uuid,
  p_event text,
  p_metadata jsonb DEFAULT '{}'::jsonb
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_code alumni.referral_codes;
  v_click alumni.referral_events;
  v_id uuid;
BEGIN
  SELECT * INTO v_code FROM alumni.referral_codes WHERE code = p_code AND active;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Referral code is not active' USING ERRCODE = 'check_violation';
  END IF;
  IF p_event NOT IN ('apply','admit','enrol') THEN
    RAISE EXCEPTION 'Unknown referral event' USING ERRCODE = 'invalid_parameter_value';
  END IF;

  SELECT * INTO v_click FROM alumni.referral_events
  WHERE code = p_code AND person_id = p_person_id AND event = 'click'
  ORDER BY at DESC LIMIT 1;
  IF NOT FOUND OR v_click.attribution_expires_at < now() THEN
    RAISE EXCEPTION 'The referral attribution window has closed'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_referral_attribution';
  END IF;

  INSERT INTO alumni.referral_events (code, event, person_id, metadata)
  VALUES (p_code, p_event, p_person_id, p_metadata)
  RETURNING id INTO v_id;
  RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION alumni.release_referral_credit(p_event_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_event alumni.referral_events;
  v_code alumni.referral_codes;
  v_enrol admissions.enrolments;
  v_existing alumni.referral_credits;
  v_reason text;
  v_window int := comms.setting_int('alumni.referral.refund_window_days', 14);
  v_amount bigint := comms.setting_int('alumni.referral.credit_minor', 5000);
  v_cap int := comms.setting_int('alumni.referral.cap', 5);
  v_months int := comms.setting_int('alumni.referral.expiry_months', 12);
  v_currency char(3) := comms.setting_text('alumni.referral.currency', 'NGN');
  v_intake uuid;
  v_count int;
  v_credit uuid;
BEGIN
  SELECT * INTO v_event FROM alumni.referral_events WHERE id = p_event_id;
  IF NOT FOUND OR v_event.event <> 'enrol' THEN
    RAISE EXCEPTION 'A credit is released only from an enrolment event'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_referral_enrol_event';
  END IF;

  SELECT * INTO v_code FROM alumni.referral_codes WHERE code = v_event.code;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Referral code not found' USING ERRCODE = 'no_data_found';
  END IF;

  SELECT * INTO v_existing FROM alumni.referral_credits
  WHERE referrer_id = v_code.person_id AND referred_id = v_event.person_id;
  IF FOUND THEN
    RETURN jsonb_build_object('status', v_existing.status, 'credit_id', v_existing.id);
  END IF;

  IF v_code.person_id = v_event.person_id THEN
    RETURN jsonb_build_object('status', 'blocked', 'reason', 'self_referral');
  END IF;
  SELECT a.kind INTO v_reason
  FROM alumni.match_hashes a
  JOIN alumni.match_hashes b ON b.kind = a.kind AND b.hash = a.hash
  WHERE a.person_id = v_code.person_id AND b.person_id = v_event.person_id
  LIMIT 1;
  IF v_reason IS NOT NULL THEN
    RETURN jsonb_build_object('status', 'blocked_review', 'match_kind', v_reason);
  END IF;

  SELECT * INTO v_enrol FROM admissions.enrolments
  WHERE student_id = v_event.person_id
  ORDER BY finalised_at DESC LIMIT 1;
  IF NOT FOUND OR v_enrol.first_installment_paid_at IS NULL THEN
    RETURN jsonb_build_object('status', 'held', 'reason', 'payment_not_cleared');
  END IF;

  IF now() < v_enrol.first_installment_paid_at + make_interval(days => v_window) THEN
    RETURN jsonb_build_object('status', 'held', 'reason', 'refund_window_open');
  END IF;

  SELECT intake_id INTO v_intake FROM academic.level_runs WHERE id = v_enrol.level_run_id;

  IF v_enrol.status IN ('withdrawn','deferred','ended') THEN
    INSERT INTO alumni.referral_credits
      (referrer_id, referred_id, amount_minor, currency, status, expires_on, source_event_id, programme_id, intake_id)
    VALUES
      (v_code.person_id, v_event.person_id, v_amount, v_currency, 'voided',
       current_date + make_interval(months => v_months), p_event_id, v_enrol.programme_id, v_intake)
    ON CONFLICT (referrer_id, referred_id) DO UPDATE SET status = 'voided'
    RETURNING id INTO v_credit;
    RETURN jsonb_build_object('status', 'voided', 'credit_id', v_credit);
  END IF;

  SELECT count(*) INTO v_count FROM alumni.referral_credits
  WHERE referrer_id = v_code.person_id
    AND intake_id = v_intake
    AND status IN ('pending','issued');
  IF v_count >= v_cap THEN
    RETURN jsonb_build_object('status', 'refused', 'reason', 'cap_reached');
  END IF;

  INSERT INTO alumni.referral_credits
    (referrer_id, referred_id, amount_minor, currency, status, expires_on, source_event_id, programme_id, intake_id)
  VALUES
    (v_code.person_id, v_event.person_id, v_amount, v_currency, 'issued',
     current_date + make_interval(months => v_months), p_event_id, v_enrol.programme_id, v_intake)
  RETURNING id INTO v_credit;

  INSERT INTO platform.outbox (event_type, payload, class, recipient_ref)
  VALUES ('alumni.referral.credit_issued', jsonb_build_object(
    'credit_id', v_credit, 'referrer_id', v_code.person_id,
    'referred_id', v_event.person_id, 'amount_minor', v_amount, 'currency', v_currency
  ), 'transactional', v_code.person_id::text);

  RETURN jsonb_build_object(
    'status', 'issued',
    'credit_id', v_credit,
    'amount_minor', v_amount,
    'currency', v_currency,
    'expires_on', current_date + make_interval(months => v_months)
  );
END;
$$;

CREATE OR REPLACE FUNCTION alumni.void_referral_credit(p_credit_id uuid, p_reason text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF auth.uid() IS NULL
     OR NOT (core.has_role('AlumniCommsOfficer') OR core.has_role('FinanceOfficer')
             OR core.has_role('AcademicDirector')) THEN
    RAISE EXCEPTION 'Not authorised to void a referral credit'
      USING ERRCODE = 'insufficient_privilege';
  END IF;
  UPDATE alumni.referral_credits
  SET status = 'voided'
  WHERE id = p_credit_id AND status IN ('pending','issued');
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Credit not found or already voided' USING ERRCODE = 'no_data_found';
  END IF;
  INSERT INTO platform.outbox (event_type, payload, class)
  VALUES ('alumni.referral.credit_voided', jsonb_build_object(
    'credit_id', p_credit_id, 'reason', p_reason), 'legal');
END;
$$;

CREATE OR REPLACE FUNCTION alumni.opt_in_directory(p_person_id uuid, p_consent_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF auth.uid() IS NULL OR (auth.uid() <> p_person_id AND NOT core.has_role('DataProtectionOfficer')) THEN
    RAISE EXCEPTION 'Only the alumnus may opt in' USING ERRCODE = 'insufficient_privilege';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM platform.consents c
    WHERE c.id = p_consent_id AND c.user_id = p_person_id
      AND c.purpose_code = 'alumni_directory' AND c.withdrawn_at IS NULL
  ) THEN
    RAISE EXCEPTION 'An alumni-directory consent is required'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_alumni_directory_consent';
  END IF;
  UPDATE alumni.alumni_profiles
  SET directory_opt_in = true, consent_id = p_consent_id
  WHERE person_id = p_person_id;
END;
$$;

CREATE OR REPLACE FUNCTION alumni.opt_out_directory(p_person_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF auth.uid() IS NULL OR (auth.uid() <> p_person_id AND NOT core.has_role('DataProtectionOfficer')) THEN
    RAISE EXCEPTION 'Only the alumnus may opt out' USING ERRCODE = 'insufficient_privilege';
  END IF;
  UPDATE alumni.alumni_profiles
  SET directory_opt_in = false, consent_id = NULL
  WHERE person_id = p_person_id;
END;
$$;

-- ============================================================
-- CAREERS AND EMPLOYER ACCESS
-- ============================================================
CREATE OR REPLACE FUNCTION careers.is_partner_user(p_partner_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT EXISTS (
    SELECT 1 FROM careers.partner_users pu
    JOIN careers.partners p ON p.id = pu.partner_id
    WHERE pu.partner_id = p_partner_id
      AND pu.user_id = auth.uid()
      AND pu.status = 'active'
      AND p.status = 'verified'
  );
$$;

CREATE OR REPLACE FUNCTION careers.current_partner_ids()
RETURNS SETOF uuid
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT pu.partner_id
  FROM careers.partner_users pu
  JOIN careers.partners p ON p.id = pu.partner_id
  WHERE pu.user_id = auth.uid()
    AND pu.status = 'active'
    AND p.status = 'verified';
$$;

CREATE OR REPLACE FUNCTION careers.partner_can_view_item(p_item_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT EXISTS (
    SELECT 1
    FROM credentials.portfolio_items i
    WHERE i.id = p_item_id
      AND i.visibility = 'employers'
      AND i.withdrawn_at IS NULL
      AND i.public_hidden_at IS NULL
      AND EXISTS (
        SELECT 1 FROM platform.consents c
        WHERE c.id = i.consent_id AND c.withdrawn_at IS NULL
      )
      AND EXISTS (SELECT 1 FROM careers.current_partner_ids())
  );
$$;

CREATE OR REPLACE FUNCTION careers.approve_opportunity(p_opportunity_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF auth.uid() IS NULL
     OR NOT (core.has_role('CareerServicesOfficer') OR core.has_role('AcademicDirector')) THEN
    RAISE EXCEPTION 'Only Career Services may approve an opportunity'
      USING ERRCODE = 'insufficient_privilege';
  END IF;
  UPDATE careers.opportunities
  SET status = 'approved', approved_by = auth.uid(), approved_at = now()
  WHERE id = p_opportunity_id AND status IN ('submitted','draft');
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Opportunity not found or not approvable' USING ERRCODE = 'no_data_found';
  END IF;
  INSERT INTO platform.outbox (event_type, payload, class)
  VALUES ('careers.opportunity.approved', jsonb_build_object('opportunity_id', p_opportunity_id), 'transactional');
END;
$$;

CREATE OR REPLACE FUNCTION careers.apply_to_opportunity(
  p_opportunity_id uuid,
  p_cover_note text DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_id uuid;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = 'insufficient_privilege';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM careers.opportunities o
    WHERE o.id = p_opportunity_id AND o.status = 'approved'
  ) THEN
    RAISE EXCEPTION 'Only an approved opportunity can be applied for'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_opportunity_approved';
  END IF;
  INSERT INTO careers.opportunity_applications (opportunity_id, student_id, cover_note)
  VALUES (p_opportunity_id, auth.uid(), p_cover_note)
  RETURNING id INTO v_id;
  RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION careers.book_guidance(p_slot_id uuid)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_slot careers.guidance_slots;
  v_booked int;
  v_id uuid;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = 'insufficient_privilege';
  END IF;
  SELECT * INTO v_slot FROM careers.guidance_slots WHERE id = p_slot_id FOR UPDATE;
  IF NOT FOUND OR v_slot.status <> 'open' THEN
    RAISE EXCEPTION 'The guidance slot is not open' USING ERRCODE = 'check_violation';
  END IF;
  SELECT count(*) INTO v_booked FROM careers.guidance_bookings
  WHERE slot_id = p_slot_id AND status IN ('booked','attended');
  IF v_booked >= v_slot.capacity THEN
    UPDATE careers.guidance_slots SET status = 'full' WHERE id = p_slot_id;
    RAISE EXCEPTION 'The guidance slot is full' USING ERRCODE = 'check_violation';
  END IF;
  INSERT INTO careers.guidance_bookings (slot_id, student_id)
  VALUES (p_slot_id, auth.uid())
  RETURNING id INTO v_id;
  IF v_booked + 1 >= v_slot.capacity THEN
    UPDATE careers.guidance_slots SET status = 'full' WHERE id = p_slot_id;
  END IF;
  RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION careers.record_portfolio_review(
  p_student_id uuid,
  p_programme_id uuid,
  p_outcome text,
  p_notes text DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_id uuid;
BEGIN
  IF auth.uid() IS NULL
     OR NOT (core.has_role('CareerServicesOfficer') OR core.has_role('AcademicDirector')) THEN
    RAISE EXCEPTION 'Only Career Services may review a portfolio'
      USING ERRCODE = 'insufficient_privilege';
  END IF;
  INSERT INTO careers.portfolio_reviews (student_id, programme_id, reviewed_by, outcome, notes)
  VALUES (p_student_id, p_programme_id, auth.uid(), p_outcome, p_notes)
  RETURNING id INTO v_id;
  RETURN v_id;
END;
$$;

-- ============================================================
-- SUPPORT, WELLBEING AND STUDENT VOICE
-- ============================================================
CREATE OR REPLACE FUNCTION support.set_ticket_sla()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  IF NEW.category = 'conduct' THEN
    NEW.sla_due_at := NEW.created_at + make_interval(days => comms.setting_int('support.sla.conduct_days', 2));
  ELSIF NEW.category = 'wellbeing' THEN
    NEW.sla_due_at := NEW.created_at + make_interval(days => comms.setting_int('support.sla.wellbeing_days', 2));
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_ticket_sla ON support.tickets;
CREATE TRIGGER trg_ticket_sla
BEFORE INSERT ON support.tickets
FOR EACH ROW EXECUTE FUNCTION support.set_ticket_sla();

CREATE OR REPLACE FUNCTION support.open_ticket(
  p_category text,
  p_subject text,
  p_body text
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_ticket uuid;
  v_case uuid;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = 'insufficient_privilege';
  END IF;
  IF p_category NOT IN ('technical','academic','payment','account','conduct','wellbeing') THEN
    RAISE EXCEPTION 'Unknown ticket category' USING ERRCODE = 'invalid_parameter_value';
  END IF;

  IF p_category = 'conduct' THEN
    INSERT INTO assessment.conduct_cases (subject_id, kind, opened_by, status)
    VALUES (auth.uid(), 'harassment', auth.uid(), 'open')
    RETURNING id INTO v_case;
  END IF;

  INSERT INTO support.tickets
    (requester_id, category, subject, body, conduct_case_id)
  VALUES
    (auth.uid(), p_category, p_subject, p_body, v_case)
  RETURNING id INTO v_ticket;

  INSERT INTO support.ticket_events (ticket_id, actor_id, kind, detail)
  VALUES (v_ticket, auth.uid(), 'opened', p_category);

  INSERT INTO platform.outbox (event_type, payload, class, recipient_ref)
  VALUES ('support.ticket.opened', jsonb_build_object(
    'ticket_id', v_ticket, 'category', p_category, 'subject', p_subject
  ), 'transactional', auth.uid()::text);

  RETURN v_ticket;
END;
$$;

CREATE OR REPLACE FUNCTION support.acknowledge_ticket(p_ticket_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_ticket support.tickets;
  v_late boolean;
BEGIN
  IF auth.uid() IS NULL
     OR NOT (core.has_role('Support') OR core.has_role('AcademicDirector')
             OR core.has_role('SystemAdmin')) THEN
    RAISE EXCEPTION 'Not authorised to acknowledge a ticket'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  UPDATE support.tickets
  SET status = 'acknowledged', acknowledged_at = now(), assigned_to = COALESCE(assigned_to, auth.uid())
  WHERE id = p_ticket_id AND acknowledged_at IS NULL
  RETURNING * INTO v_ticket;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Ticket not found or already acknowledged' USING ERRCODE = 'no_data_found';
  END IF;

  v_late := v_ticket.sla_due_at IS NOT NULL AND now() > v_ticket.sla_due_at;
  INSERT INTO support.ticket_events (ticket_id, actor_id, kind, detail)
  VALUES (p_ticket_id, auth.uid(), CASE WHEN v_late THEN 'sla_breached' ELSE 'acknowledged' END,
          CASE WHEN v_late THEN 'Acknowledged after the two-day target' ELSE NULL END);

  INSERT INTO platform.outbox (event_type, payload, class, recipient_ref)
  VALUES ('support.ticket.acknowledged', jsonb_build_object(
    'ticket_id', p_ticket_id, 'late', v_late
  ), 'transactional', v_ticket.requester_id::text);
END;
$$;

CREATE OR REPLACE FUNCTION support.lookup_student(p_student_id uuid, p_reason text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_out jsonb;
BEGIN
  IF auth.uid() IS NULL
     OR NOT (core.has_role('Support') OR core.has_role('AdmissionOfficer')
             OR core.has_role('AcademicDirector')) THEN
    RAISE EXCEPTION 'Not authorised to look up a student'
      USING ERRCODE = 'insufficient_privilege';
  END IF;
  IF p_reason IS NULL OR length(trim(p_reason)) = 0 THEN
    RAISE EXCEPTION 'A lookup reason is required' USING ERRCODE = 'invalid_parameter_value';
  END IF;

  SELECT jsonb_build_object(
    'legal_name', p.legal_name,
    'student_number', (SELECT s.student_number FROM admissions.student_ids s WHERE s.person_id = p_student_id),
    'programme', (SELECT f.name FROM admissions.enrolments e
                  JOIN org.programme_families f ON f.id = e.family_id
                  WHERE e.student_id = p_student_id ORDER BY e.finalised_at DESC LIMIT 1),
    'status', p.status
  ) INTO v_out
  FROM core.profiles p WHERE p.user_id = p_student_id;

  INSERT INTO support.lookups (staff_id, student_id, reason, fields)
  VALUES (auth.uid(), p_student_id, p_reason, COALESCE(v_out, '{}'::jsonb));

  RETURN v_out;
END;
$$;

CREATE OR REPLACE FUNCTION support.choose_rep(
  p_level_run_id uuid,
  p_student_id uuid,
  p_term text
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_id uuid;
BEGIN
  IF auth.uid() IS NULL
     OR (auth.uid() <> p_student_id
         AND NOT (core.has_role('Support') OR core.has_role('AcademicDirector'))) THEN
    RAISE EXCEPTION 'Not authorised to choose a student representative'
      USING ERRCODE = 'insufficient_privilege';
  END IF;
  INSERT INTO support.student_reps (level_run_id, student_id, term)
  VALUES (p_level_run_id, p_student_id, p_term)
  RETURNING id INTO v_id;
  RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION support.record_rep_meeting(
  p_level_run_id uuid,
  p_held_on date,
  p_minutes text
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_id uuid;
BEGIN
  IF auth.uid() IS NULL
     OR NOT (core.has_role('Support') OR core.has_role('AcademicDirector')
             OR core.has_role('ProgrammeLead')) THEN
    RAISE EXCEPTION 'Not authorised to record a representative meeting'
      USING ERRCODE = 'insufficient_privilege';
  END IF;
  INSERT INTO support.rep_meetings (level_run_id, held_on, minutes, created_by)
  VALUES (p_level_run_id, p_held_on, p_minutes, auth.uid())
  RETURNING id INTO v_id;
  RETURN v_id;
END;
$$;

-- ============================================================
-- REPORTING
-- ============================================================
CREATE OR REPLACE FUNCTION reporting.min_cell()
RETURNS int
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT comms.setting_int('reporting.min_cell', 5);
$$;

CREATE OR REPLACE FUNCTION reporting.can_view_family(p_family_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT core.has_role('AcademicDirector')
      OR core.has_role('FinanceOfficer')
      OR core.has_role('AdmissionOfficer')
      OR (core.has_role('ProgrammeLead') AND core.in_scope('ProgrammeFamily', p_family_id));
$$;

CREATE OR REPLACE VIEW reporting.completion_by_level AS
SELECT run.family_id,
       f.code AS family_code,
       run.level,
       count(DISTINCT p.student_id) AS enrolled,
       count(DISTINCT p.student_id) FILTER (WHERE p.result = 'passed') AS completed,
       round(100.0 * count(DISTINCT p.student_id) FILTER (WHERE p.result = 'passed')
             / NULLIF(count(DISTINCT p.student_id), 0), 1) AS completion_pct
FROM academic.level_runs run
JOIN org.programme_families f ON f.id = run.family_id
JOIN academic.student_level_progress p ON p.level_run_id = run.id
WHERE reporting.can_view_family(run.family_id)
GROUP BY run.family_id, f.code, run.level
HAVING count(DISTINCT p.student_id) >= reporting.min_cell();

CREATE OR REPLACE VIEW reporting.repeat_rate AS
SELECT run.family_id,
       f.code AS family_code,
       run.level,
       count(DISTINCT p.student_id) FILTER (WHERE p.attempt_number > 1) AS repeats,
       count(DISTINCT p.student_id) AS students,
       round(100.0 * count(DISTINCT p.student_id) FILTER (WHERE p.attempt_number > 1)
             / NULLIF(count(DISTINCT p.student_id), 0), 1) AS repeat_pct
FROM academic.student_level_progress p
JOIN academic.level_runs run ON run.id = p.level_run_id
JOIN org.programme_families f ON f.id = run.family_id
WHERE reporting.can_view_family(run.family_id)
GROUP BY run.family_id, f.code, run.level
HAVING count(DISTINCT p.student_id) >= reporting.min_cell();

CREATE OR REPLACE VIEW reporting.time_to_completion AS
SELECT p.programme_id,
       f.code AS family_code,
       round(avg(extract(epoch FROM (adv.final_at - first_seen.first_at)) / 86400.0), 1) AS avg_days,
       count(DISTINCT p.student_id) AS graduates
FROM academic.student_level_progress p
JOIN org.programmes pr ON pr.id = p.programme_id
JOIN org.programme_families f ON f.id = pr.family_id
JOIN LATERAL (
  SELECT min(p2.created_at) AS first_at
  FROM academic.student_level_progress p2
  WHERE p2.student_id = p.student_id AND p2.programme_id = p.programme_id
) first_seen ON true
JOIN LATERAL (
  SELECT max(lr.final_at) AS final_at
  FROM assessment.level_results lr
  JOIN academic.level_runs run ON run.id = lr.level_run_id
  WHERE lr.student_id = p.student_id AND run.family_id = p.family_id
    AND run.level = 'advanced' AND lr.result = 'passed' AND lr.final_at IS NOT NULL
) adv ON adv.final_at IS NOT NULL
WHERE reporting.can_view_family(p.family_id)
GROUP BY p.programme_id, f.code
HAVING count(DISTINCT p.student_id) >= reporting.min_cell();

CREATE OR REPLACE VIEW reporting.drop_off_week AS
SELECT run.family_id,
       f.code AS family_code,
       ew.week_no,
       count(*) FILTER (WHERE NOT ew.engaged) AS not_engaged,
       count(*) AS students,
       round(100.0 * count(*) FILTER (WHERE NOT ew.engaged) / NULLIF(count(*), 0), 1) AS drop_off_pct
FROM academic.engagement_weeks ew
JOIN academic.level_runs run ON run.id = ew.level_run_id
JOIN org.programme_families f ON f.id = run.family_id
WHERE reporting.can_view_family(run.family_id)
GROUP BY run.family_id, f.code, ew.week_no
HAVING count(*) >= reporting.min_cell();

CREATE OR REPLACE VIEW reporting.engagement_by_week AS
SELECT run.family_id,
       f.code AS family_code,
       ew.week_no,
       round(100.0 * count(*) FILTER (WHERE ew.engaged) / NULLIF(count(*), 0), 1) AS engaged_pct,
       count(*) AS students
FROM academic.engagement_weeks ew
JOIN academic.level_runs run ON run.id = ew.level_run_id
JOIN org.programme_families f ON f.id = run.family_id
WHERE reporting.can_view_family(run.family_id)
GROUP BY run.family_id, f.code, ew.week_no
HAVING count(*) >= reporting.min_cell();

CREATE OR REPLACE VIEW reporting.applications_by_source AS
SELECT a.family_id,
       f.code AS family_code,
       COALESCE(a.source, 'unknown') AS source,
       count(*) AS applications
FROM admissions.applications a
JOIN org.programme_families f ON f.id = a.family_id
WHERE reporting.can_view_family(a.family_id)
GROUP BY a.family_id, f.code, COALESCE(a.source, 'unknown')
HAVING count(*) >= reporting.min_cell();

CREATE OR REPLACE VIEW reporting.funnel_conversion AS
SELECT a.family_id,
       f.code AS family_code,
       a.status,
       count(*) AS applications
FROM admissions.applications a
JOIN org.programme_families f ON f.id = a.family_id
WHERE reporting.can_view_family(a.family_id)
GROUP BY a.family_id, f.code, a.status
HAVING count(*) >= reporting.min_cell();

CREATE OR REPLACE VIEW reporting.evaluation_aggregates AS
SELECT run.family_id,
       f.code AS family_code,
       er.course_id,
       er.instructor_id,
       round(avg(er.score), 2) AS average_score,
       count(*) AS responses
FROM delivery.evaluation_responses er
JOIN delivery.evaluation_forms ef ON ef.id = er.form_id
JOIN academic.level_runs run ON run.id = ef.level_run_id
JOIN org.programme_families f ON f.id = run.family_id
WHERE reporting.can_view_family(run.family_id)
GROUP BY run.family_id, f.code, er.course_id, er.instructor_id
HAVING count(*) >= reporting.min_cell();

CREATE OR REPLACE VIEW reporting.ticket_service_level AS
SELECT t.category,
       count(*) AS tickets,
       round(avg(extract(epoch FROM (t.acknowledged_at - t.created_at)) / 3600.0), 1) AS avg_ack_hours,
       round(avg(extract(epoch FROM (t.resolved_at - t.created_at)) / 3600.0), 1) AS avg_resolve_hours
FROM support.tickets t
GROUP BY t.category
HAVING count(*) >= reporting.min_cell();

CREATE OR REPLACE VIEW reporting.forum_service_level AS
SELECT run.family_id,
       f.code AS family_code,
       count(DISTINCT ft.id) AS threads,
       count(fp.id) AS posts,
       round(count(fp.id)::numeric / NULLIF(count(DISTINCT ft.id), 0), 1) AS posts_per_thread
FROM delivery.forum_threads ft
JOIN delivery.forum_posts fp ON fp.thread_id = ft.id
JOIN academic.level_runs run ON run.id = ft.level_run_id
JOIN org.programme_families f ON f.id = run.family_id
WHERE reporting.can_view_family(run.family_id)
GROUP BY run.family_id, f.code
HAVING count(fp.id) >= reporting.min_cell();

-- ============================================================
-- GOVERNANCE
-- ============================================================
CREATE OR REPLACE FUNCTION governance.update_kpi(p_code text, p_target numeric)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF auth.uid() IS NULL OR NOT core.has_role('AcademicDirector') THEN
    RAISE EXCEPTION 'Only the Academic Director changes a KPI target'
      USING ERRCODE = 'insufficient_privilege';
  END IF;
  UPDATE governance.kpis
  SET target = p_target, updated_by = auth.uid(), updated_at = now()
  WHERE code = p_code;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'KPI not found' USING ERRCODE = 'no_data_found';
  END IF;
  PERFORM core.audit('KPI_TARGET_CHANGED', 'governance.kpis', NULL, NULL,
    jsonb_build_object('code', p_code, 'target', p_target));
END;
$$;

CREATE OR REPLACE FUNCTION governance.add_review_action(
  p_review_id uuid,
  p_description text,
  p_owner uuid DEFAULT NULL,
  p_due_on date DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_id uuid;
BEGIN
  IF auth.uid() IS NULL
     OR NOT (core.has_role('AcademicDirector') OR core.has_role('ProgrammeLead')) THEN
    RAISE EXCEPTION 'Not authorised to add a review action'
      USING ERRCODE = 'insufficient_privilege';
  END IF;
  INSERT INTO governance.review_actions (review_id, description, owner, due_on)
  VALUES (p_review_id, p_description, p_owner, p_due_on)
  RETURNING id INTO v_id;
  RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION governance.sign_annual_review(p_review_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_review governance.annual_reviews;
BEGIN
  IF auth.uid() IS NULL OR NOT core.has_role('AcademicDirector') THEN
    RAISE EXCEPTION 'Only the Academic Director signs an annual review'
      USING ERRCODE = 'insufficient_privilege';
  END IF;
  SELECT * INTO v_review FROM governance.annual_reviews WHERE id = p_review_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Review not found' USING ERRCODE = 'no_data_found';
  END IF;
  IF v_review.summary IS NULL OR length(trim(v_review.summary)) = 0 THEN
    RAISE EXCEPTION 'An annual review needs a written summary'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_review_summary';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM governance.review_actions WHERE review_id = p_review_id) THEN
    RAISE EXCEPTION 'An annual review needs at least one tracked action'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_review_actions';
  END IF;

  UPDATE governance.annual_reviews
  SET signed_by = auth.uid(), signed_at = now(), status = 'signed'
  WHERE id = p_review_id;

  PERFORM core.audit('ANNUAL_REVIEW_SIGNED', 'governance.annual_reviews', p_review_id, NULL, NULL);
END;
$$;

CREATE OR REPLACE FUNCTION governance.log_risk(
  p_title text,
  p_rating text,
  p_mitigation text DEFAULT NULL,
  p_owner uuid DEFAULT NULL,
  p_review_due date DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_id uuid;
BEGIN
  IF auth.uid() IS NULL
     OR NOT (core.has_role('AcademicDirector') OR core.has_role('ProgrammeLead')
             OR core.has_role('SystemAdmin')) THEN
    RAISE EXCEPTION 'Not authorised to log a risk' USING ERRCODE = 'insufficient_privilege';
  END IF;
  INSERT INTO governance.risks (title, rating, mitigation, owner, review_due, created_by)
  VALUES (p_title, p_rating, p_mitigation, p_owner, p_review_due, auth.uid())
  RETURNING id INTO v_id;
  RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION governance.record_management_review(
  p_quarter text,
  p_held_on date,
  p_attendees uuid[],
  p_minutes_path text DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_id uuid;
BEGIN
  IF auth.uid() IS NULL OR NOT core.has_role('AcademicDirector') THEN
    RAISE EXCEPTION 'Only the Academic Director records a management review'
      USING ERRCODE = 'insufficient_privilege';
  END IF;
  INSERT INTO governance.management_reviews (quarter, held_on, attendees, minutes_path, created_by)
  VALUES (p_quarter, p_held_on, p_attendees, p_minutes_path, auth.uid())
  RETURNING id INTO v_id;
  RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION governance.policy_review_reminders()
RETURNS int
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  r record;
  v_count int := 0;
BEGIN
  FOR r IN
    SELECT * FROM governance.policy_cycle
    WHERE next_review_on <= current_date + 30
  LOOP
    INSERT INTO platform.outbox (event_type, payload, class, idempotency_key)
    VALUES ('governance.policy.review_due', jsonb_build_object(
      'policy_id', r.id, 'policy', r.policy, 'next_review_on', r.next_review_on
    ), 'legal', 'policy-review-' || r.id::text || '-' || r.next_review_on::text)
    ON CONFLICT (idempotency_key) WHERE idempotency_key IS NOT NULL DO NOTHING;
    v_count := v_count + 1;
  END LOOP;
  RETURN v_count;
END;
$$;

-- ============================================================
-- PUBLIC SITE CONTENT
-- ============================================================
CREATE OR REPLACE FUNCTION content.enforce_data_page()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_page content.pages;
BEGIN
  SELECT * INTO v_page FROM content.pages WHERE id = NEW.page_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Page not found' USING ERRCODE = 'no_data_found';
  END IF;

  IF NEW.source = 'data' THEN
    IF NEW.data_key IS NULL OR NOT EXISTS (
      SELECT 1 FROM content.data_keys WHERE key = NEW.data_key
    ) THEN
      RAISE EXCEPTION 'Data block key is not in the approved data-key list'
        USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_content_data_key';
    END IF;
    NEW.kind := 'data';
  ELSE
    IF NEW.data_key IS NOT NULL THEN
      RAISE EXCEPTION 'An editorial block cannot carry a data key'
        USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_content_editorial_key';
    END IF;
    IF v_page.is_data_rendered THEN
      RAISE EXCEPTION 'A data-rendered page cannot accept editorial content that overrides fees, dates or catalogue data'
        USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_content_data_rendered';
    END IF;
    NEW.kind := 'rich_text';
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_content_data_page ON content.blocks;
CREATE TRIGGER trg_content_data_page
BEFORE INSERT OR UPDATE ON content.blocks
FOR EACH ROW EXECUTE FUNCTION content.enforce_data_page();

CREATE OR REPLACE FUNCTION content.create_page(
  p_slug text,
  p_title text,
  p_is_data_rendered boolean DEFAULT false
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_id uuid;
BEGIN
  IF auth.uid() IS NULL
     OR NOT (core.has_role('AlumniCommsOfficer') OR core.has_role('AcademicDirector')) THEN
    RAISE EXCEPTION 'Only Alumni and Communications manages public pages'
      USING ERRCODE = 'insufficient_privilege';
  END IF;
  INSERT INTO content.pages (slug, title, is_data_rendered, created_by, updated_by)
  VALUES (p_slug, p_title, p_is_data_rendered, auth.uid(), auth.uid())
  RETURNING id INTO v_id;
  RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION content.add_block(
  p_page_id uuid,
  p_position int,
  p_source text,
  p_data_key text DEFAULT NULL,
  p_body text DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_id uuid;
BEGIN
  IF auth.uid() IS NULL
     OR NOT (core.has_role('AlumniCommsOfficer') OR core.has_role('AcademicDirector')) THEN
    RAISE EXCEPTION 'Only Alumni and Communications manages public pages'
      USING ERRCODE = 'insufficient_privilege';
  END IF;
  INSERT INTO content.blocks (page_id, position, kind, source, data_key, body)
  VALUES (p_page_id, p_position, CASE WHEN p_source = 'data' THEN 'data' ELSE 'rich_text' END,
          p_source, p_data_key, p_body)
  RETURNING id INTO v_id;
  RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION content.publish_page(p_page_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_page content.pages;
  v_version int;
BEGIN
  IF auth.uid() IS NULL
     OR NOT (core.has_role('AlumniCommsOfficer') OR core.has_role('AcademicDirector')) THEN
    RAISE EXCEPTION 'Only Alumni and Communications publishes public pages'
      USING ERRCODE = 'insufficient_privilege';
  END IF;
  SELECT * INTO v_page FROM content.pages WHERE id = p_page_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Page not found' USING ERRCODE = 'no_data_found';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM content.blocks WHERE page_id = p_page_id) THEN
    RAISE EXCEPTION 'A page needs at least one block' USING ERRCODE = 'check_violation';
  END IF;

  SELECT COALESCE(max(version), 0) + 1 INTO v_version
  FROM content.page_versions WHERE page_id = p_page_id;

  INSERT INTO content.page_versions (page_id, version, title, status, created_by, published_at)
  VALUES (p_page_id, v_version, v_page.title, 'published', auth.uid(), now());

  UPDATE content.pages
  SET status = 'published', published_at = now(), updated_by = auth.uid()
  WHERE id = p_page_id;

  UPDATE content.blocks SET status = 'published' WHERE page_id = p_page_id;

  INSERT INTO platform.outbox (event_type, payload, class)
  VALUES ('content.page.published', jsonb_build_object('page_id', p_page_id, 'slug', v_page.slug),
          'transactional');

  PERFORM core.audit('PUBLIC_PAGE_PUBLISHED', 'content.pages', p_page_id, NULL,
    jsonb_build_object('slug', v_page.slug, 'version', v_version));
END;
$$;

-- ============================================================
-- ROW LEVEL SECURITY
-- ============================================================
ALTER TABLE comms.templates ENABLE ROW LEVEL SECURITY;
ALTER TABLE comms.segments ENABLE ROW LEVEL SECURITY;
ALTER TABLE comms.subscribers ENABLE ROW LEVEL SECURITY;
ALTER TABLE comms.campaigns ENABLE ROW LEVEL SECURITY;
ALTER TABLE comms.messages ENABLE ROW LEVEL SECURITY;
ALTER TABLE comms.deliveries ENABLE ROW LEVEL SECURITY;
ALTER TABLE comms.suppressions ENABLE ROW LEVEL SECURITY;
ALTER TABLE comms.unsubscribe_tokens ENABLE ROW LEVEL SECURITY;
ALTER TABLE comms.notifications ENABLE ROW LEVEL SECURITY;
ALTER TABLE comms.dead_letters ENABLE ROW LEVEL SECURITY;
ALTER TABLE alumni.alumni_profiles ENABLE ROW LEVEL SECURITY;
ALTER TABLE alumni.referral_codes ENABLE ROW LEVEL SECURITY;
ALTER TABLE alumni.referral_events ENABLE ROW LEVEL SECURITY;
ALTER TABLE alumni.referral_reviews ENABLE ROW LEVEL SECURITY;
ALTER TABLE alumni.match_hashes ENABLE ROW LEVEL SECURITY;
ALTER TABLE alumni.referral_credits ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS templates_staff_read ON comms.templates;
CREATE POLICY templates_staff_read ON comms.templates
  FOR SELECT TO authenticated
  USING (core.has_role('AlumniCommsOfficer') OR core.has_role('SystemAdmin')
         OR core.has_role('AcademicDirector'));

DROP POLICY IF EXISTS templates_comms_write ON comms.templates;
CREATE POLICY templates_comms_write ON comms.templates
  FOR ALL TO authenticated
  USING (core.has_role('AlumniCommsOfficer') OR core.has_role('SystemAdmin'))
  WITH CHECK (core.has_role('AlumniCommsOfficer') OR core.has_role('SystemAdmin'));

DROP POLICY IF EXISTS segments_comms_all ON comms.segments;
CREATE POLICY segments_comms_all ON comms.segments
  FOR ALL TO authenticated
  USING (core.has_role('AlumniCommsOfficer') OR core.has_role('SystemAdmin'))
  WITH CHECK (core.has_role('AlumniCommsOfficer') OR core.has_role('SystemAdmin'));

DROP POLICY IF EXISTS subscribers_comms_all ON comms.subscribers;
CREATE POLICY subscribers_comms_all ON comms.subscribers
  FOR ALL TO authenticated
  USING (core.has_role('AlumniCommsOfficer') OR core.has_role('SystemAdmin'))
  WITH CHECK (core.has_role('AlumniCommsOfficer') OR core.has_role('SystemAdmin'));

DROP POLICY IF EXISTS campaigns_comms_all ON comms.campaigns;
CREATE POLICY campaigns_comms_all ON comms.campaigns
  FOR ALL TO authenticated
  USING (core.has_role('AlumniCommsOfficer') OR core.has_role('SystemAdmin'))
  WITH CHECK (core.has_role('AlumniCommsOfficer') OR core.has_role('SystemAdmin'));

DROP POLICY IF EXISTS messages_self_read ON comms.messages;
CREATE POLICY messages_self_read ON comms.messages
  FOR SELECT TO authenticated
  USING (recipient_id = auth.uid());

DROP POLICY IF EXISTS messages_comms_read ON comms.messages;
CREATE POLICY messages_comms_read ON comms.messages
  FOR SELECT TO authenticated
  USING (core.has_role('AlumniCommsOfficer') OR core.has_role('SystemAdmin'));

DROP POLICY IF EXISTS deliveries_comms_read ON comms.deliveries;
CREATE POLICY deliveries_comms_read ON comms.deliveries
  FOR SELECT TO authenticated
  USING (core.has_role('AlumniCommsOfficer') OR core.has_role('SystemAdmin'));

DROP POLICY IF EXISTS suppressions_comms_all ON comms.suppressions;
CREATE POLICY suppressions_comms_all ON comms.suppressions
  FOR ALL TO authenticated
  USING (core.has_role('AlumniCommsOfficer') OR core.has_role('SystemAdmin'))
  WITH CHECK (core.has_role('AlumniCommsOfficer') OR core.has_role('SystemAdmin'));

DROP POLICY IF EXISTS notifications_self_all ON comms.notifications;
CREATE POLICY notifications_self_all ON comms.notifications
  FOR ALL TO authenticated
  USING (user_id = auth.uid())
  WITH CHECK (user_id = auth.uid());

DROP POLICY IF EXISTS dead_letters_comms_read ON comms.dead_letters;
CREATE POLICY dead_letters_comms_read ON comms.dead_letters
  FOR SELECT TO authenticated
  USING (core.has_role('AlumniCommsOfficer') OR core.has_role('SystemAdmin'));

DROP POLICY IF EXISTS alumni_profiles_self_read ON alumni.alumni_profiles;
CREATE POLICY alumni_profiles_self_read ON alumni.alumni_profiles
  FOR SELECT TO authenticated
  USING (person_id = auth.uid());

DROP POLICY IF EXISTS alumni_profiles_self_update ON alumni.alumni_profiles;
CREATE POLICY alumni_profiles_self_update ON alumni.alumni_profiles
  FOR UPDATE TO authenticated
  USING (person_id = auth.uid())
  WITH CHECK (person_id = auth.uid());

DROP POLICY IF EXISTS alumni_profiles_comms_read ON alumni.alumni_profiles;
CREATE POLICY alumni_profiles_comms_read ON alumni.alumni_profiles
  FOR SELECT TO authenticated
  USING (core.has_role('AlumniCommsOfficer') OR core.has_role('SystemAdmin'));

DROP POLICY IF EXISTS referral_codes_self_read ON alumni.referral_codes;
CREATE POLICY referral_codes_self_read ON alumni.referral_codes
  FOR SELECT TO authenticated
  USING (person_id = auth.uid());

DROP POLICY IF EXISTS referral_codes_comms_read ON alumni.referral_codes;
CREATE POLICY referral_codes_comms_read ON alumni.referral_codes
  FOR SELECT TO authenticated
  USING (core.has_role('AlumniCommsOfficer') OR core.has_role('SystemAdmin'));

DROP POLICY IF EXISTS referral_events_self_read ON alumni.referral_events;
CREATE POLICY referral_events_self_read ON alumni.referral_events
  FOR SELECT TO authenticated
  USING (EXISTS (
    SELECT 1 FROM alumni.referral_codes c
    WHERE c.code = referral_events.code AND c.person_id = auth.uid()
  ));

DROP POLICY IF EXISTS referral_events_comms_read ON alumni.referral_events;
CREATE POLICY referral_events_comms_read ON alumni.referral_events
  FOR SELECT TO authenticated
  USING (core.has_role('AlumniCommsOfficer') OR core.has_role('SystemAdmin'));

DROP POLICY IF EXISTS referral_reviews_comms_read ON alumni.referral_reviews;
CREATE POLICY referral_reviews_comms_read ON alumni.referral_reviews
  FOR SELECT TO authenticated
  USING (core.has_role('AlumniCommsOfficer') OR core.has_role('AcademicDirector')
         OR core.has_role('DataProtectionOfficer'));

DROP POLICY IF EXISTS match_hashes_dpo_only ON alumni.match_hashes;
CREATE POLICY match_hashes_dpo_only ON alumni.match_hashes
  FOR ALL TO authenticated
  USING (core.has_role('DataProtectionOfficer') OR core.has_role('SystemAdmin'))
  WITH CHECK (core.has_role('DataProtectionOfficer') OR core.has_role('SystemAdmin'));

DROP POLICY IF EXISTS referral_credits_self_read ON alumni.referral_credits;
CREATE POLICY referral_credits_self_read ON alumni.referral_credits
  FOR SELECT TO authenticated
  USING (referrer_id = auth.uid() OR referred_id = auth.uid());

DROP POLICY IF EXISTS referral_credits_staff_read ON alumni.referral_credits;
CREATE POLICY referral_credits_staff_read ON alumni.referral_credits
  FOR SELECT TO authenticated
  USING (core.has_role('AlumniCommsOfficer') OR core.has_role('FinanceOfficer')
         OR core.has_role('SystemAdmin'));

ALTER TABLE careers.partners ENABLE ROW LEVEL SECURITY;
ALTER TABLE careers.partner_users ENABLE ROW LEVEL SECURITY;
ALTER TABLE careers.opportunities ENABLE ROW LEVEL SECURITY;
ALTER TABLE careers.opportunity_applications ENABLE ROW LEVEL SECURITY;
ALTER TABLE careers.guidance_slots ENABLE ROW LEVEL SECURITY;
ALTER TABLE careers.guidance_bookings ENABLE ROW LEVEL SECURITY;
ALTER TABLE careers.portfolio_reviews ENABLE ROW LEVEL SECURITY;
ALTER TABLE careers.guest_sessions ENABLE ROW LEVEL SECURITY;
ALTER TABLE support.tickets ENABLE ROW LEVEL SECURITY;
ALTER TABLE support.ticket_events ENABLE ROW LEVEL SECURITY;
ALTER TABLE support.lookups ENABLE ROW LEVEL SECURITY;
ALTER TABLE support.wellbeing_resources ENABLE ROW LEVEL SECURITY;
ALTER TABLE support.student_reps ENABLE ROW LEVEL SECURITY;
ALTER TABLE support.rep_meetings ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS partners_partner_read ON careers.partners;
CREATE POLICY partners_partner_read ON careers.partners
  FOR SELECT TO authenticated
  USING (careers.is_partner_user(id));

DROP POLICY IF EXISTS partners_staff_all ON careers.partners;
CREATE POLICY partners_staff_all ON careers.partners
  FOR ALL TO authenticated
  USING (core.has_role('CareerServicesOfficer') OR core.has_role('AcademicDirector')
         OR core.has_role('SystemAdmin'))
  WITH CHECK (core.has_role('CareerServicesOfficer') OR core.has_role('AcademicDirector')
              OR core.has_role('SystemAdmin'));

DROP POLICY IF EXISTS partner_users_self_read ON careers.partner_users;
CREATE POLICY partner_users_self_read ON careers.partner_users
  FOR SELECT TO authenticated
  USING (user_id = auth.uid());

DROP POLICY IF EXISTS partner_users_staff_all ON careers.partner_users;
CREATE POLICY partner_users_staff_all ON careers.partner_users
  FOR ALL TO authenticated
  USING (core.has_role('CareerServicesOfficer') OR core.has_role('SystemAdmin'))
  WITH CHECK (core.has_role('CareerServicesOfficer') OR core.has_role('SystemAdmin'));

DROP POLICY IF EXISTS opportunities_partner_read ON careers.opportunities;
CREATE POLICY opportunities_partner_read ON careers.opportunities
  FOR SELECT TO authenticated
  USING (careers.is_partner_user(partner_id));

DROP POLICY IF EXISTS opportunities_student_read ON careers.opportunities;
CREATE POLICY opportunities_student_read ON careers.opportunities
  FOR SELECT TO authenticated
  USING (status = 'approved'
         AND NOT EXISTS (
           SELECT 1 FROM careers.partner_users pu
           WHERE pu.user_id = auth.uid() AND pu.status = 'active'
         ));

DROP POLICY IF EXISTS opportunities_staff_all ON careers.opportunities;
CREATE POLICY opportunities_staff_all ON careers.opportunities
  FOR ALL TO authenticated
  USING (core.has_role('CareerServicesOfficer') OR core.has_role('AcademicDirector')
         OR core.has_role('SystemAdmin'))
  WITH CHECK (core.has_role('CareerServicesOfficer') OR core.has_role('AcademicDirector')
              OR core.has_role('SystemAdmin'));

DROP POLICY IF EXISTS applications_self_read ON careers.opportunity_applications;
CREATE POLICY applications_self_read ON careers.opportunity_applications
  FOR SELECT TO authenticated
  USING (student_id = auth.uid());

DROP POLICY IF EXISTS applications_partner_read ON careers.opportunity_applications;
CREATE POLICY applications_partner_read ON careers.opportunity_applications
  FOR SELECT TO authenticated
  USING (EXISTS (
    SELECT 1 FROM careers.opportunities o
    WHERE o.id = opportunity_id AND careers.is_partner_user(o.partner_id)
  ));

DROP POLICY IF EXISTS applications_staff_all ON careers.opportunity_applications;
CREATE POLICY applications_staff_all ON careers.opportunity_applications
  FOR ALL TO authenticated
  USING (core.has_role('CareerServicesOfficer') OR core.has_role('AcademicDirector')
         OR core.has_role('SystemAdmin'))
  WITH CHECK (core.has_role('CareerServicesOfficer') OR core.has_role('AcademicDirector')
              OR core.has_role('SystemAdmin'));

DROP POLICY IF EXISTS guidance_slots_read ON careers.guidance_slots;
CREATE POLICY guidance_slots_read ON careers.guidance_slots
  FOR SELECT TO authenticated
  USING (status = 'open' OR core.has_role('CareerServicesOfficer')
         OR core.has_role('AcademicDirector') OR core.has_role('SystemAdmin'));

DROP POLICY IF EXISTS guidance_slots_staff_all ON careers.guidance_slots;
CREATE POLICY guidance_slots_staff_all ON careers.guidance_slots
  FOR ALL TO authenticated
  USING (core.has_role('CareerServicesOfficer') OR core.has_role('AcademicDirector')
         OR core.has_role('SystemAdmin'))
  WITH CHECK (core.has_role('CareerServicesOfficer') OR core.has_role('AcademicDirector')
              OR core.has_role('SystemAdmin'));

DROP POLICY IF EXISTS guidance_bookings_self_read ON careers.guidance_bookings;
CREATE POLICY guidance_bookings_self_read ON careers.guidance_bookings
  FOR SELECT TO authenticated
  USING (student_id = auth.uid());

DROP POLICY IF EXISTS guidance_bookings_staff_all ON careers.guidance_bookings;
CREATE POLICY guidance_bookings_staff_all ON careers.guidance_bookings
  FOR ALL TO authenticated
  USING (core.has_role('CareerServicesOfficer') OR core.has_role('AcademicDirector')
         OR core.has_role('SystemAdmin'))
  WITH CHECK (core.has_role('CareerServicesOfficer') OR core.has_role('AcademicDirector')
              OR core.has_role('SystemAdmin'));

DROP POLICY IF EXISTS portfolio_reviews_self_read ON careers.portfolio_reviews;
CREATE POLICY portfolio_reviews_self_read ON careers.portfolio_reviews
  FOR SELECT TO authenticated
  USING (student_id = auth.uid());

DROP POLICY IF EXISTS portfolio_reviews_staff_all ON careers.portfolio_reviews;
CREATE POLICY portfolio_reviews_staff_all ON careers.portfolio_reviews
  FOR ALL TO authenticated
  USING (core.has_role('CareerServicesOfficer') OR core.has_role('AcademicDirector')
         OR core.has_role('SystemAdmin'))
  WITH CHECK (core.has_role('CareerServicesOfficer') OR core.has_role('AcademicDirector')
              OR core.has_role('SystemAdmin'));

DROP POLICY IF EXISTS guest_sessions_partner_read ON careers.guest_sessions;
CREATE POLICY guest_sessions_partner_read ON careers.guest_sessions
  FOR SELECT TO authenticated
  USING (careers.is_partner_user(partner_id));

DROP POLICY IF EXISTS guest_sessions_staff_all ON careers.guest_sessions;
CREATE POLICY guest_sessions_staff_all ON careers.guest_sessions
  FOR ALL TO authenticated
  USING (core.has_role('CareerServicesOfficer') OR core.has_role('SystemAdmin'))
  WITH CHECK (core.has_role('CareerServicesOfficer') OR core.has_role('SystemAdmin'));

DROP POLICY IF EXISTS tickets_self_read ON support.tickets;
CREATE POLICY tickets_self_read ON support.tickets
  FOR SELECT TO authenticated
  USING (requester_id = auth.uid());

DROP POLICY IF EXISTS tickets_support_all ON support.tickets;
CREATE POLICY tickets_support_all ON support.tickets
  FOR ALL TO authenticated
  USING (core.has_role('Support') OR core.has_role('AcademicDirector')
         OR core.has_role('SystemAdmin'))
  WITH CHECK (core.has_role('Support') OR core.has_role('AcademicDirector')
              OR core.has_role('SystemAdmin'));

DROP POLICY IF EXISTS ticket_events_self_read ON support.ticket_events;
CREATE POLICY ticket_events_self_read ON support.ticket_events
  FOR SELECT TO authenticated
  USING (EXISTS (
    SELECT 1 FROM support.tickets t
    WHERE t.id = ticket_id AND t.requester_id = auth.uid()
  ));

DROP POLICY IF EXISTS ticket_events_support_all ON support.ticket_events;
CREATE POLICY ticket_events_support_all ON support.ticket_events
  FOR ALL TO authenticated
  USING (core.has_role('Support') OR core.has_role('AcademicDirector')
         OR core.has_role('SystemAdmin'))
  WITH CHECK (core.has_role('Support') OR core.has_role('AcademicDirector')
              OR core.has_role('SystemAdmin'));

DROP POLICY IF EXISTS lookups_staff_read ON support.lookups;
CREATE POLICY lookups_staff_read ON support.lookups
  FOR SELECT TO authenticated
  USING (core.has_role('Support') OR core.has_role('AcademicDirector')
         OR core.has_role('DataProtectionOfficer') OR core.has_role('SystemAdmin'));

DROP POLICY IF EXISTS wellbeing_resources_read ON support.wellbeing_resources;
CREATE POLICY wellbeing_resources_read ON support.wellbeing_resources
  FOR SELECT TO authenticated
  USING (active);

DROP POLICY IF EXISTS wellbeing_resources_staff_all ON support.wellbeing_resources;
CREATE POLICY wellbeing_resources_staff_all ON support.wellbeing_resources
  FOR ALL TO authenticated
  USING (core.has_role('Support') OR core.has_role('AcademicDirector')
         OR core.has_role('SystemAdmin'))
  WITH CHECK (core.has_role('Support') OR core.has_role('AcademicDirector')
              OR core.has_role('SystemAdmin'));

DROP POLICY IF EXISTS student_reps_read ON support.student_reps;
CREATE POLICY student_reps_read ON support.student_reps
  FOR SELECT TO authenticated USING (true);

DROP POLICY IF EXISTS student_reps_staff_all ON support.student_reps;
CREATE POLICY student_reps_staff_all ON support.student_reps
  FOR ALL TO authenticated
  USING (core.has_role('Support') OR core.has_role('AcademicDirector')
         OR core.has_role('SystemAdmin'))
  WITH CHECK (core.has_role('Support') OR core.has_role('AcademicDirector')
              OR core.has_role('SystemAdmin'));

DROP POLICY IF EXISTS rep_meetings_read ON support.rep_meetings;
CREATE POLICY rep_meetings_read ON support.rep_meetings
  FOR SELECT TO authenticated USING (true);

DROP POLICY IF EXISTS rep_meetings_staff_all ON support.rep_meetings;
CREATE POLICY rep_meetings_staff_all ON support.rep_meetings
  FOR ALL TO authenticated
  USING (core.has_role('Support') OR core.has_role('AcademicDirector')
         OR core.has_role('SystemAdmin'))
  WITH CHECK (core.has_role('Support') OR core.has_role('AcademicDirector')
              OR core.has_role('SystemAdmin'));

ALTER TABLE governance.kpis ENABLE ROW LEVEL SECURITY;
ALTER TABLE governance.annual_reviews ENABLE ROW LEVEL SECURITY;
ALTER TABLE governance.review_actions ENABLE ROW LEVEL SECURITY;
ALTER TABLE governance.risks ENABLE ROW LEVEL SECURITY;
ALTER TABLE governance.management_reviews ENABLE ROW LEVEL SECURITY;
ALTER TABLE governance.policy_cycle ENABLE ROW LEVEL SECURITY;
ALTER TABLE content.data_keys ENABLE ROW LEVEL SECURITY;
ALTER TABLE content.pages ENABLE ROW LEVEL SECURITY;
ALTER TABLE content.page_versions ENABLE ROW LEVEL SECURITY;
ALTER TABLE content.blocks ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS kpis_read ON governance.kpis;
CREATE POLICY kpis_read ON governance.kpis
  FOR SELECT TO authenticated USING (true);

DROP POLICY IF EXISTS kpis_ad_write ON governance.kpis;
CREATE POLICY kpis_ad_write ON governance.kpis
  FOR ALL TO authenticated
  USING (core.has_role('AcademicDirector'))
  WITH CHECK (core.has_role('AcademicDirector'));

DROP POLICY IF EXISTS annual_reviews_ad_all ON governance.annual_reviews;
CREATE POLICY annual_reviews_ad_all ON governance.annual_reviews
  FOR ALL TO authenticated
  USING (core.has_role('AcademicDirector') OR core.has_role('SystemAdmin'))
  WITH CHECK (core.has_role('AcademicDirector') OR core.has_role('SystemAdmin'));

DROP POLICY IF EXISTS annual_reviews_pl_read ON governance.annual_reviews;
CREATE POLICY annual_reviews_pl_read ON governance.annual_reviews
  FOR SELECT TO authenticated
  USING (core.has_role('ProgrammeLead') AND core.in_scope('ProgrammeFamily', family_id));

DROP POLICY IF EXISTS review_actions_ad_all ON governance.review_actions;
CREATE POLICY review_actions_ad_all ON governance.review_actions
  FOR ALL TO authenticated
  USING (core.has_role('AcademicDirector') OR core.has_role('ProgrammeLead')
         OR core.has_role('SystemAdmin'))
  WITH CHECK (core.has_role('AcademicDirector') OR core.has_role('ProgrammeLead')
              OR core.has_role('SystemAdmin'));

DROP POLICY IF EXISTS risks_governance_all ON governance.risks;
CREATE POLICY risks_governance_all ON governance.risks
  FOR ALL TO authenticated
  USING (core.has_role('AcademicDirector') OR core.has_role('ProgrammeLead')
         OR core.has_role('SystemAdmin'))
  WITH CHECK (core.has_role('AcademicDirector') OR core.has_role('ProgrammeLead')
              OR core.has_role('SystemAdmin'));

DROP POLICY IF EXISTS management_reviews_ad_read ON governance.management_reviews;
CREATE POLICY management_reviews_ad_read ON governance.management_reviews
  FOR SELECT TO authenticated
  USING (core.has_role('AcademicDirector') OR core.has_role('SystemAdmin'));

DROP POLICY IF EXISTS management_reviews_ad_write ON governance.management_reviews;
CREATE POLICY management_reviews_ad_write ON governance.management_reviews
  FOR ALL TO authenticated
  USING (core.has_role('AcademicDirector'))
  WITH CHECK (core.has_role('AcademicDirector'));

DROP POLICY IF EXISTS policy_cycle_staff_read ON governance.policy_cycle;
CREATE POLICY policy_cycle_staff_read ON governance.policy_cycle
  FOR SELECT TO authenticated USING (core.current_is_staff());

DROP POLICY IF EXISTS policy_cycle_ad_write ON governance.policy_cycle;
CREATE POLICY policy_cycle_ad_write ON governance.policy_cycle
  FOR ALL TO authenticated
  USING (core.has_role('AcademicDirector'))
  WITH CHECK (core.has_role('AcademicDirector'));

DROP POLICY IF EXISTS data_keys_staff_read ON content.data_keys;
CREATE POLICY data_keys_staff_read ON content.data_keys
  FOR SELECT TO authenticated USING (core.current_is_staff());

DROP POLICY IF EXISTS pages_public_read ON content.pages;
CREATE POLICY pages_public_read ON content.pages
  FOR SELECT TO anon, authenticated
  USING (status = 'published');

DROP POLICY IF EXISTS pages_comms_all ON content.pages;
CREATE POLICY pages_comms_all ON content.pages
  FOR ALL TO authenticated
  USING (core.has_role('AlumniCommsOfficer') OR core.has_role('AcademicDirector')
         OR core.has_role('SystemAdmin'))
  WITH CHECK (core.has_role('AlumniCommsOfficer') OR core.has_role('AcademicDirector')
              OR core.has_role('SystemAdmin'));

DROP POLICY IF EXISTS page_versions_comms_read ON content.page_versions;
CREATE POLICY page_versions_comms_read ON content.page_versions
  FOR SELECT TO authenticated
  USING (core.has_role('AlumniCommsOfficer') OR core.has_role('AcademicDirector')
         OR core.has_role('SystemAdmin'));

DROP POLICY IF EXISTS blocks_public_read ON content.blocks;
CREATE POLICY blocks_public_read ON content.blocks
  FOR SELECT TO anon, authenticated
  USING (EXISTS (
    SELECT 1 FROM content.pages p
    WHERE p.id = page_id AND p.status = 'published'
  ));

DROP POLICY IF EXISTS blocks_comms_all ON content.blocks;
CREATE POLICY blocks_comms_all ON content.blocks
  FOR ALL TO authenticated
  USING (core.has_role('AlumniCommsOfficer') OR core.has_role('AcademicDirector')
         OR core.has_role('SystemAdmin'))
  WITH CHECK (core.has_role('AlumniCommsOfficer') OR core.has_role('AcademicDirector')
              OR core.has_role('SystemAdmin'));

DROP POLICY IF EXISTS portfolio_items_partner_read ON credentials.portfolio_items;
CREATE POLICY portfolio_items_partner_read ON credentials.portfolio_items
  FOR SELECT TO authenticated
  USING (careers.partner_can_view_item(id));

-- ============================================================
-- GRANTS
-- ============================================================
GRANT USAGE ON SCHEMA comms, alumni, careers, support, reporting, governance, content
  TO authenticated, service_role;
GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA comms TO authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA alumni TO authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA careers TO authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA support TO authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA governance TO authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA content TO authenticated;
GRANT SELECT ON ALL TABLES IN SCHEMA reporting TO authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA comms TO service_role;
GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA alumni TO service_role;
GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA careers TO service_role;
GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA support TO service_role;
GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA governance TO service_role;
GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA content TO service_role;
GRANT SELECT ON ALL TABLES IN SCHEMA reporting TO service_role;
GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA comms TO authenticated, service_role;
GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA alumni TO authenticated, service_role;
GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA careers TO authenticated, service_role;
GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA support TO authenticated, service_role;
GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA reporting TO authenticated, service_role;
GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA governance TO authenticated, service_role;
GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA content TO authenticated, service_role;

-- ============================================================
-- EXPORT REGISTRY (D84 / K)
-- ============================================================
INSERT INTO platform.export_registry (table_schema, table_name, person_column, category) VALUES
  ('comms', 'notifications', 'user_id', 'student'),
  ('comms', 'unsubscribe_tokens', 'user_id', 'student'),
  ('careers', 'partner_users', 'user_id', 'staff'),
  ('careers', 'opportunity_applications', 'student_id', 'student'),
  ('careers', 'guidance_bookings', 'student_id', 'student'),
  ('careers', 'portfolio_reviews', 'student_id', 'student'),
  ('support', 'lookups', 'student_id', 'student'),
  ('support', 'student_reps', 'student_id', 'student')
ON CONFLICT (table_schema, table_name) DO NOTHING;

-- ============================================================
-- RETENTION REGISTRY (D60 / K)
-- ============================================================
INSERT INTO platform.retention_schedule (table_schema, table_name, date_column, period_days, review_date) VALUES
  ('comms', 'messages', 'created_at', 730, '2027-11-27'),
  ('comms', 'deliveries', 'created_at', 730, '2027-11-27'),
  ('comms', 'notifications', 'created_at', 365, '2027-11-27'),
  ('comms', 'suppressions', 'created_at', 1095, '2027-11-27'),
  ('comms', 'dead_letters', 'created_at', 365, '2027-11-27'),
  ('comms', 'unsubscribe_tokens', 'created_at', 365, '2027-11-27'),
  ('alumni', 'referral_events', 'at', 2190, '2027-11-27'),
  ('alumni', 'referral_credits', 'issued_at', 2555, '2027-11-27'),
  ('alumni', 'referral_reviews', 'created_at', 2555, '2027-11-27'),
  ('alumni', 'match_hashes', 'created_at', 1095, '2027-11-27'),
  ('careers', 'opportunity_applications', 'submitted_at', 1095, '2027-11-27'),
  ('careers', 'guidance_bookings', 'booked_at', 1095, '2027-11-27'),
  ('careers', 'portfolio_reviews', 'reviewed_at', 1095, '2027-11-27'),
  ('support', 'tickets', 'created_at', 1095, '2027-11-27'),
  ('support', 'lookups', 'at', 730, '2027-11-27'),
  ('governance', 'annual_reviews', 'created_at', 3650, '2027-11-27'),
  ('content', 'pages', 'created_at', 3650, '2027-11-27')
ON CONFLICT (table_schema, table_name) DO NOTHING;

-- ============================================================
-- API VIEWS (the only browser-facing surface)
-- ============================================================
CREATE OR REPLACE VIEW api.my_notifications WITH (security_invoker = true) AS
SELECT id, title, body, read_at, created_at
FROM comms.notifications
WHERE user_id = auth.uid();

CREATE OR REPLACE VIEW api.my_alumni_profile WITH (security_invoker = true) AS
SELECT person_id, became_alumnus_at, directory_opt_in, consent_id
FROM alumni.alumni_profiles
WHERE person_id = auth.uid();

CREATE OR REPLACE VIEW api.my_referral_code WITH (security_invoker = true) AS
SELECT code, active, created_at
FROM alumni.referral_codes
WHERE person_id = auth.uid();

CREATE OR REPLACE VIEW api.my_referral_credits WITH (security_invoker = true) AS
SELECT id, referred_id, amount_minor, currency, status, issued_at, expires_on
FROM alumni.referral_credits
WHERE referrer_id = auth.uid() OR referred_id = auth.uid();

CREATE OR REPLACE VIEW api.alumni_directory AS
SELECT p.user_id, p.legal_name, p.display_name, a.became_alumnus_at
FROM alumni.alumni_profiles a
JOIN core.profiles p ON p.user_id = a.person_id
WHERE a.directory_opt_in
  AND a.consent_id IS NOT NULL
  AND EXISTS (
    SELECT 1 FROM platform.consents c
    WHERE c.id = a.consent_id AND c.withdrawn_at IS NULL
  );

CREATE OR REPLACE VIEW api.opportunities WITH (security_invoker = true) AS
SELECT o.id, o.kind, o.title, o.description, o.approved_at, p.name AS partner_name
FROM careers.opportunities o
JOIN careers.partners p ON p.id = o.partner_id
WHERE o.status = 'approved';

CREATE OR REPLACE VIEW api.my_opportunity_applications WITH (security_invoker = true) AS
SELECT a.id, a.opportunity_id, a.status, a.cover_note, a.submitted_at
FROM careers.opportunity_applications a
WHERE a.student_id = auth.uid();

CREATE OR REPLACE VIEW api.partner_applications WITH (security_invoker = true) AS
SELECT a.id, a.opportunity_id, a.student_id, a.status, a.cover_note, a.submitted_at
FROM careers.opportunity_applications a
JOIN careers.opportunities o ON o.id = a.opportunity_id
WHERE EXISTS (SELECT 1 FROM careers.current_partner_ids() pid WHERE pid = o.partner_id);

CREATE OR REPLACE VIEW api.my_guidance_bookings WITH (security_invoker = true) AS
SELECT b.id, b.slot_id, b.status, b.booked_at, s.starts_at, s.ends_at, s.mode
FROM careers.guidance_bookings b
JOIN careers.guidance_slots s ON s.id = b.slot_id
WHERE b.student_id = auth.uid();

CREATE OR REPLACE VIEW api.my_portfolio_reviews WITH (security_invoker = true) AS
SELECT id, programme_id, outcome, notes, reviewed_at
FROM careers.portfolio_reviews
WHERE student_id = auth.uid();

CREATE OR REPLACE VIEW api.my_tickets WITH (security_invoker = true) AS
SELECT id, category, subject, status, acknowledged_at, resolved_at, sla_due_at, created_at
FROM support.tickets
WHERE requester_id = auth.uid();

CREATE OR REPLACE VIEW api.support_wellbeing_resources WITH (security_invoker = true) AS
SELECT id, name, description, url, country, kind, reviewed_at, review_due
FROM support.wellbeing_resources
WHERE active;

CREATE OR REPLACE VIEW api.public_pages AS
SELECT id, slug, title, published_at, is_data_rendered
FROM content.pages
WHERE status = 'published';

CREATE OR REPLACE VIEW api.public_page_blocks AS
SELECT b.id, p.slug, b.position, b.kind, b.source, b.data_key, b.body
FROM content.blocks b
JOIN content.pages p ON p.id = b.page_id
WHERE p.status = 'published'
ORDER BY p.slug, b.position;

CREATE OR REPLACE VIEW api.report_completion WITH (security_invoker = true) AS
SELECT * FROM reporting.completion_by_level;

CREATE OR REPLACE VIEW api.report_repeat_rate WITH (security_invoker = true) AS
SELECT * FROM reporting.repeat_rate;

CREATE OR REPLACE VIEW api.report_applications_by_source WITH (security_invoker = true) AS
SELECT * FROM reporting.applications_by_source;

CREATE OR REPLACE VIEW api.report_funnel WITH (security_invoker = true) AS
SELECT * FROM reporting.funnel_conversion;

CREATE OR REPLACE VIEW api.report_engagement WITH (security_invoker = true) AS
SELECT * FROM reporting.engagement_by_week;

CREATE OR REPLACE VIEW api.report_ticket_sla WITH (security_invoker = true) AS
SELECT * FROM reporting.ticket_service_level;

GRANT SELECT ON api.my_notifications TO authenticated;
GRANT SELECT ON api.my_alumni_profile TO authenticated;
GRANT SELECT ON api.my_referral_code TO authenticated;
GRANT SELECT ON api.my_referral_credits TO authenticated;
GRANT SELECT ON api.alumni_directory TO authenticated;
GRANT SELECT ON api.opportunities TO authenticated;
GRANT SELECT ON api.my_opportunity_applications TO authenticated;
GRANT SELECT ON api.partner_applications TO authenticated;
GRANT SELECT ON api.my_guidance_bookings TO authenticated;
GRANT SELECT ON api.my_portfolio_reviews TO authenticated;
GRANT SELECT ON api.my_tickets TO authenticated;
GRANT SELECT ON api.support_wellbeing_resources TO authenticated;
GRANT SELECT ON api.report_completion TO authenticated;
GRANT SELECT ON api.report_repeat_rate TO authenticated;
GRANT SELECT ON api.report_applications_by_source TO authenticated;
GRANT SELECT ON api.report_funnel TO authenticated;
GRANT SELECT ON api.report_engagement TO authenticated;
GRANT SELECT ON api.report_ticket_sla TO authenticated;
GRANT SELECT ON api.public_pages TO anon, authenticated;
GRANT SELECT ON api.public_page_blocks TO anon, authenticated;
