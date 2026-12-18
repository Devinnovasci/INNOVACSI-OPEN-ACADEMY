-- Migration 0011: Finance (SM-F)
-- InnovaSci Open Academy
-- Fees as data, quotes, invoices, Paystack payments, receipts, refunds,
-- deferment holds, repeat fees, credits, promotions, sponsor and group invoices,
-- scholarships, tax and consumer rules, the cost register and staff payouts.
-- Money is integer minor units with a currency code. Card data never lands here.

CREATE SCHEMA IF NOT EXISTS finance;

-- ============================================================
-- ENUMS
-- ============================================================
DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE finance.fee_scope AS ENUM ('academy', 'domain', 'family', 'level', 'intake');
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;
DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE finance.invoice_status AS ENUM ('draft', 'issued', 'part_paid', 'paid', 'void');
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;
DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE finance.payment_status AS ENUM ('pending', 'awaiting_confirmation', 'confirmed', 'failed', 'refunded', 'disputed');
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;
DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE finance.payment_method AS ENUM ('card', 'transfer', 'payment_link');
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;
DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE finance.refund_basis AS ENUM ('band', 'postponement', 'consolidation', 'duplicate', 'dispute', 'legal_minimum');
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;
DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE finance.credit_kind AS ENUM (
        'leave_hold', 'deferral_hold', 'provisional_prepay', 'referral', 'scholarship', 'price_difference'
      );
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;
DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE finance.credit_status AS ENUM ('issued', 'applied', 'expired', 'void');
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;
DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE finance.promo_kind AS ENUM ('percent', 'fixed');
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;
DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE finance.sponsor_invoice_status AS ENUM ('draft', 'issued', 'part_paid', 'paid', 'void');
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;
DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE finance.payment_link_status AS ENUM ('active', 'used', 'expired', 'void');
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;
DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE finance.scholarship_type AS ENUM ('need', 'merit', 'sponsor');
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;
DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE finance.scholarship_status AS ENUM (
        'draft', 'submitted', 'admission_review', 'finance_review', 'committee_review', 'decided', 'rejected', 'withdrawn'
      );
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;
DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE finance.award_status AS ENUM ('pending_ratification', 'ratified', 'rejected', 'paid');
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;
DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE finance.scholarship_batch_status AS ENUM ('draft', 'ratified', 'closed');
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;
DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE finance.dispute_status AS ENUM ('open', 'evidence_sent', 'won', 'lost', 'closed');
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;
DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE finance.reconciliation_status AS ENUM ('open', 'resolved', 'ignored');
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;
DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE finance.payout_status AS ENUM ('draft', 'prepared', 'approved', 'paid', 'rejected');
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;
DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE finance.contract_status AS ENUM ('recorded', 'accepted', 'terminated');
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;
DO $idem_type$
BEGIN
  EXECUTE $idem_ddl$
      CREATE TYPE finance.transfer_status AS ENUM ('pending', 'verified', 'rejected');
$idem_ddl$;
EXCEPTION
  WHEN duplicate_object THEN NULL;
END
$idem_type$;

-- ============================================================
-- SETTING HELPERS
-- ============================================================
CREATE OR REPLACE FUNCTION finance.setting_json(p_key text, p_default jsonb DEFAULT 'null'::jsonb)
RETURNS jsonb
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT COALESCE(platform.settings_get(p_key), p_default);
$$;

CREATE OR REPLACE FUNCTION finance.setting_text(p_key text, p_default text DEFAULT NULL)
RETURNS text
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT COALESCE(finance.setting_json(p_key) #>> '{}', p_default);
$$;

CREATE OR REPLACE FUNCTION finance.setting_int(p_key text, p_default int DEFAULT NULL)
RETURNS int
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT COALESCE(NULLIF(finance.setting_json(p_key) #>> '{}', 'null'), p_default::text)::int;
$$;

CREATE OR REPLACE FUNCTION finance.setting_numeric(p_key text, p_default numeric DEFAULT NULL)
RETURNS numeric
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT COALESCE(NULLIF(finance.setting_json(p_key) #>> '{}', 'null'), p_default::text)::numeric;
$$;

CREATE OR REPLACE FUNCTION finance.setting_bool(p_key text, p_default boolean DEFAULT NULL)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT COALESCE(NULLIF(finance.setting_json(p_key) #>> '{}', 'null'), p_default::text)::boolean;
$$;

-- Only the fields the ledger needs. Card data and the raw gateway body never
-- reach storage, even when the gateway includes them in the webhook.
CREATE OR REPLACE FUNCTION finance.safe_event_payload(p_payload jsonb)
RETURNS jsonb
LANGUAGE sql
IMMUTABLE
SET search_path = ''
AS $$
  SELECT jsonb_strip_nulls(jsonb_build_object(
    'reference', p_payload ->> 'reference',
    'amount', p_payload -> 'amount',
    'currency', p_payload ->> 'currency',
    'status', p_payload ->> 'status',
    'channel', p_payload ->> 'channel',
    'paid_at', p_payload ->> 'paid_at'
  ));
$$;

-- ============================================================
-- FEE SCHEDULE, FX, TAX AND CONSUMER RULES
-- ============================================================
CREATE TABLE IF NOT EXISTS finance.fee_lines (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid (),
  scope_type finance.fee_scope NOT NULL DEFAULT 'academy',
  scope_id uuid,
  level academic.level NOT NULL,
  currency char(3) NOT NULL CHECK (currency ~ '^[A-Z]{3}$'),
  amount_minor bigint NOT NULL CHECK (amount_minor >= 0),
  effective_from timestamptz NOT NULL DEFAULT now (),
  version int NOT NULL DEFAULT 1 CHECK (version > 0),
  created_by uuid REFERENCES auth.users (id),
  approved_by uuid REFERENCES auth.users (id),
  reason text,
  created_at timestamptz NOT NULL DEFAULT now (),
  CONSTRAINT chk_fee_scope_id CHECK (
    (scope_type = 'academy' AND scope_id IS NULL)
    OR (scope_type <> 'academy' AND scope_id IS NOT NULL)
  )
);

CREATE INDEX IF NOT EXISTS idx_fee_lines_lookup ON finance.fee_lines (level, currency, scope_type, effective_from DESC);
CREATE UNIQUE INDEX IF NOT EXISTS uq_fee_line_version
  ON finance.fee_lines (scope_type, COALESCE(scope_id, '00000000-0000-0000-0000-000000000000'::uuid), level, currency, version);

CREATE TABLE IF NOT EXISTS finance.fx_rates (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid (),
  pair text NOT NULL,
  rate numeric NOT NULL CHECK (rate > 0),
  set_by uuid NOT NULL REFERENCES auth.users (id),
  effective_from timestamptz NOT NULL DEFAULT now (),
  created_at timestamptz NOT NULL DEFAULT now (),
  UNIQUE (pair, effective_from)
);

CREATE INDEX IF NOT EXISTS idx_fx_rates_pair ON finance.fx_rates (pair, effective_from DESC);

CREATE TABLE IF NOT EXISTS finance.tax_rules (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid (),
  fee_line_id uuid NOT NULL REFERENCES finance.fee_lines (id) ON DELETE CASCADE,
  category text NOT NULL,
  rate numeric NOT NULL CHECK (rate >= 0 AND rate <= 100),
  inclusive boolean NOT NULL DEFAULT false,
  jurisdiction char(2) NOT NULL,
  effective_from timestamptz NOT NULL DEFAULT now (),
  created_at timestamptz NOT NULL DEFAULT now ()
);

CREATE INDEX IF NOT EXISTS idx_tax_rules_fee_line ON finance.tax_rules (fee_line_id, effective_from DESC);

CREATE TABLE IF NOT EXISTS finance.consumer_rules (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid (),
  country_code char(2) NOT NULL,
  cooling_off_days int NOT NULL DEFAULT 0 CHECK (cooling_off_days >= 0),
  refund_min_pct numeric NOT NULL DEFAULT 0 CHECK (refund_min_pct >= 0 AND refund_min_pct <= 100),
  notice text,
  effective_from timestamptz NOT NULL DEFAULT now (),
  created_at timestamptz NOT NULL DEFAULT now (),
  UNIQUE (country_code, effective_from)
);

CREATE INDEX IF NOT EXISTS idx_consumer_rules_country ON finance.consumer_rules (country_code, effective_from DESC);

-- ============================================================
-- QUOTES AND PRICE LOCKS
-- ============================================================
CREATE TABLE IF NOT EXISTS finance.quotes (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid (),
  person_id uuid NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  application_id uuid REFERENCES admissions.applications (id) ON DELETE SET NULL,
  level academic.level NOT NULL,
  fee_line_id uuid REFERENCES finance.fee_lines (id),
  currency char(3) NOT NULL DEFAULT 'NGN' CHECK (currency ~ '^[A-Z]{3}$'),
  base_minor bigint NOT NULL DEFAULT 0 CHECK (base_minor >= 0),
  scholarship_minor bigint NOT NULL DEFAULT 0 CHECK (scholarship_minor >= 0),
  sponsor_minor bigint NOT NULL DEFAULT 0 CHECK (sponsor_minor >= 0),
  referral_minor bigint NOT NULL DEFAULT 0 CHECK (referral_minor >= 0),
  promo_minor bigint NOT NULL DEFAULT 0 CHECK (promo_minor >= 0),
  tax_minor bigint NOT NULL DEFAULT 0 CHECK (tax_minor >= 0),
  total_minor bigint NOT NULL CHECK (total_minor >= 0),
  fx_rate numeric CHECK (fx_rate IS NULL OR fx_rate > 0),
  fx_pair text,
  indicative boolean NOT NULL DEFAULT false,
  lines jsonb NOT NULL DEFAULT '{}'::jsonb,
  expires_at timestamptz NOT NULL,
  frozen boolean NOT NULL DEFAULT false,
  created_by uuid REFERENCES auth.users (id),
  created_at timestamptz NOT NULL DEFAULT now ()
);

CREATE INDEX IF NOT EXISTS idx_quotes_person ON finance.quotes (person_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_quotes_application ON finance.quotes (application_id, level, created_at DESC);

CREATE TABLE IF NOT EXISTS finance.price_locks (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid (),
  enrolment_id uuid NOT NULL REFERENCES admissions.enrolments (id) ON DELETE CASCADE,
  level academic.level NOT NULL,
  fee_line_id uuid REFERENCES finance.fee_lines (id),
  amount_minor bigint NOT NULL CHECK (amount_minor >= 0),
  currency char(3) NOT NULL DEFAULT 'NGN',
  locked_at timestamptz NOT NULL DEFAULT now (),
  UNIQUE (enrolment_id, level)
);

CREATE INDEX IF NOT EXISTS idx_price_locks_enrolment ON finance.price_locks (enrolment_id);

-- ============================================================
-- INVOICES, PAYMENTS, RECEIPTS AND PROOFS
-- ============================================================
CREATE TABLE IF NOT EXISTS finance.invoices (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid (),
  application_id uuid REFERENCES admissions.applications (id) ON DELETE SET NULL,
  enrolment_id uuid REFERENCES admissions.enrolments (id) ON DELETE SET NULL,
  level academic.level NOT NULL,
  instalment_no int NOT NULL CHECK (instalment_no BETWEEN 1 AND 3),
  status finance.invoice_status NOT NULL DEFAULT 'draft',
  due_on date NOT NULL,
  quote_id uuid REFERENCES finance.quotes (id),
  lines_snapshot jsonb NOT NULL DEFAULT '{}'::jsonb,
  number text NOT NULL UNIQUE,
  fiscal_year int NOT NULL,
  currency char(3) NOT NULL DEFAULT 'NGN',
  total_minor bigint NOT NULL CHECK (total_minor >= 0),
  amount_paid_minor bigint NOT NULL DEFAULT 0 CHECK (amount_paid_minor >= 0),
  issued_at timestamptz,
  created_by uuid REFERENCES auth.users (id),
  created_at timestamptz NOT NULL DEFAULT now (),
  CHECK (amount_paid_minor <= total_minor)
);

CREATE UNIQUE INDEX IF NOT EXISTS uq_invoice_enrolment_instalment
  ON finance.invoices (enrolment_id, level, instalment_no)
  WHERE enrolment_id IS NOT NULL;
CREATE UNIQUE INDEX IF NOT EXISTS uq_invoice_application_instalment
  ON finance.invoices (application_id, level, instalment_no)
  WHERE enrolment_id IS NULL AND application_id IS NOT NULL;
CREATE INDEX IF NOT EXISTS idx_invoices_due ON finance.invoices (status, due_on);

CREATE TABLE IF NOT EXISTS finance.payments (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid (),
  invoice_id uuid REFERENCES finance.invoices (id) ON DELETE SET NULL,
  quote_id uuid REFERENCES finance.quotes (id),
  payer_id uuid REFERENCES auth.users (id) ON DELETE SET NULL,
  gateway text NOT NULL DEFAULT 'paystack',
  gateway_ref text UNIQUE,
  amount_minor bigint NOT NULL CHECK (amount_minor > 0),
  currency char(3) NOT NULL CHECK (currency ~ '^[A-Z]{3}$'),
  fx_rate_used numeric CHECK (fx_rate_used IS NULL OR fx_rate_used > 0),
  status finance.payment_status NOT NULL DEFAULT 'pending',
  method finance.payment_method NOT NULL DEFAULT 'card',
  idempotency_key text NOT NULL UNIQUE,
  last_polled_at timestamptz,
  confirmed_at timestamptz,
  failed_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now ()
);

CREATE INDEX IF NOT EXISTS idx_payments_invoice ON finance.payments (invoice_id, status);
CREATE INDEX IF NOT EXISTS idx_payments_status ON finance.payments (status, created_at);

CREATE TABLE IF NOT EXISTS finance.payment_events (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid (),
  gateway text NOT NULL,
  event_id text NOT NULL UNIQUE,
  signature_ok boolean NOT NULL,
  payload jsonb NOT NULL DEFAULT '{}'::jsonb,
  outcome text,
  processed_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now ()
);

CREATE TABLE IF NOT EXISTS finance.receipts (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid (),
  payment_id uuid NOT NULL UNIQUE REFERENCES finance.payments (id) ON DELETE CASCADE,
  number text NOT NULL UNIQUE,
  fiscal_year int NOT NULL,
  amount_minor bigint NOT NULL CHECK (amount_minor > 0),
  currency char(3) NOT NULL,
  issued_at timestamptz NOT NULL DEFAULT now (),
  pdf_path text
);

CREATE TABLE IF NOT EXISTS finance.credit_notes (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid (),
  refund_id uuid,
  invoice_id uuid REFERENCES finance.invoices (id) ON DELETE SET NULL,
  number text NOT NULL UNIQUE,
  fiscal_year int NOT NULL,
  amount_minor bigint NOT NULL CHECK (amount_minor > 0),
  currency char(3) NOT NULL,
  reason text,
  issued_at timestamptz NOT NULL DEFAULT now ()
);

CREATE TABLE IF NOT EXISTS finance.transfer_proofs (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid (),
  payment_id uuid NOT NULL REFERENCES finance.payments (id) ON DELETE CASCADE,
  file_path text NOT NULL,
  uploaded_by uuid NOT NULL REFERENCES auth.users (id),
  uploaded_at timestamptz NOT NULL DEFAULT now (),
  due_by date NOT NULL,
  verified_by uuid REFERENCES auth.users (id),
  verified_at timestamptz,
  status finance.transfer_status NOT NULL DEFAULT 'pending'
);

CREATE INDEX IF NOT EXISTS idx_transfer_proofs_payment ON finance.transfer_proofs (payment_id, status);

-- ============================================================
-- REFUNDS, CREDITS AND DISPUTES
-- ============================================================
CREATE TABLE IF NOT EXISTS finance.refunds (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid (),
  payment_id uuid NOT NULL REFERENCES finance.payments (id) ON DELETE CASCADE,
  basis finance.refund_basis NOT NULL,
  band_pct numeric NOT NULL DEFAULT 0 CHECK (band_pct >= 0 AND band_pct <= 100),
  country_min_pct numeric NOT NULL DEFAULT 0 CHECK (country_min_pct >= 0 AND country_min_pct <= 100),
  applied_pct numeric NOT NULL DEFAULT 0 CHECK (applied_pct >= 0 AND applied_pct <= 100),
  amount_minor bigint NOT NULL CHECK (amount_minor >= 0),
  currency char(3) NOT NULL,
  approved_by uuid REFERENCES auth.users (id),
  executed_at timestamptz,
  due_by date,
  method text,
  credit_note_id uuid REFERENCES finance.credit_notes (id) ON DELETE SET NULL,
  reason text,
  created_at timestamptz NOT NULL DEFAULT now ()
);

CREATE INDEX IF NOT EXISTS idx_refunds_payment ON finance.refunds (payment_id);

CREATE TABLE IF NOT EXISTS finance.credits (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid (),
  holder_id uuid NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  kind finance.credit_kind NOT NULL,
  amount_minor bigint NOT NULL CHECK (amount_minor > 0),
  applied_minor bigint NOT NULL DEFAULT 0 CHECK (applied_minor >= 0),
  currency char(3) NOT NULL DEFAULT 'NGN',
  expires_on date,
  source_ref text,
  status finance.credit_status NOT NULL DEFAULT 'issued',
  applied_invoice_id uuid REFERENCES finance.invoices (id) ON DELETE SET NULL,
  applied_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now (),
  CHECK (applied_minor <= amount_minor)
);

CREATE INDEX IF NOT EXISTS idx_credits_holder ON finance.credits (holder_id, status, expires_on);

CREATE TABLE IF NOT EXISTS finance.disputes (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid (),
  payment_id uuid NOT NULL REFERENCES finance.payments (id) ON DELETE CASCADE,
  gateway_ref text NOT NULL,
  deadline timestamptz NOT NULL,
  evidence jsonb NOT NULL DEFAULT '{}'::jsonb,
  status finance.dispute_status NOT NULL DEFAULT 'open',
  outcome text,
  opened_at timestamptz NOT NULL DEFAULT now (),
  resolved_at timestamptz,
  access_unchanged_until timestamptz NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_disputes_payment ON finance.disputes (payment_id, status);

-- ============================================================
-- SETTLEMENT AND RECONCILIATION
-- ============================================================
CREATE TABLE IF NOT EXISTS finance.settlements (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid (),
  gateway text NOT NULL,
  settlement_date date NOT NULL,
  expected_minor bigint NOT NULL DEFAULT 0,
  settled_minor bigint NOT NULL DEFAULT 0,
  currency char(3) NOT NULL DEFAULT 'NGN',
  file_ref text,
  imported_at timestamptz NOT NULL DEFAULT now (),
  UNIQUE (gateway, settlement_date)
);

CREATE TABLE IF NOT EXISTS finance.reconciliation_items (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid (),
  settlement_id uuid REFERENCES finance.settlements (id) ON DELETE CASCADE,
  payment_id uuid REFERENCES finance.payments (id) ON DELETE SET NULL,
  mismatch_type text NOT NULL,
  expected_minor bigint NOT NULL DEFAULT 0,
  actual_minor bigint NOT NULL DEFAULT 0,
  owner_id uuid REFERENCES auth.users (id),
  status finance.reconciliation_status NOT NULL DEFAULT 'open',
  created_at timestamptz NOT NULL DEFAULT now (),
  resolved_at timestamptz
);

CREATE INDEX IF NOT EXISTS idx_reconciliation_open ON finance.reconciliation_items (status, created_at);

-- ============================================================
-- PROMOTIONS, SPONSOR INVOICES AND PAYMENT LINKS
-- ============================================================
CREATE TABLE IF NOT EXISTS finance.promo_codes (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid (),
  code text NOT NULL UNIQUE,
  kind finance.promo_kind NOT NULL,
  percent numeric CHECK (percent IS NULL OR (percent > 0 AND percent <= 100)),
  amount_minor bigint CHECK (amount_minor IS NULL OR amount_minor > 0),
  scope_type finance.fee_scope NOT NULL DEFAULT 'academy',
  scope_id uuid,
  expires_on date,
  use_limit int CHECK (use_limit IS NULL OR use_limit > 0),
  used_count int NOT NULL DEFAULT 0 CHECK (used_count >= 0),
  created_by uuid REFERENCES auth.users (id),
  approved_by uuid REFERENCES auth.users (id),
  active boolean NOT NULL DEFAULT false,
  created_at timestamptz NOT NULL DEFAULT now (),
  CONSTRAINT chk_promo_value CHECK (
    (kind = 'percent' AND percent IS NOT NULL)
    OR (kind = 'fixed' AND amount_minor IS NOT NULL)
  )
);

CREATE TABLE IF NOT EXISTS finance.promo_redemptions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid (),
  promo_id uuid NOT NULL REFERENCES finance.promo_codes (id) ON DELETE CASCADE,
  quote_id uuid REFERENCES finance.quotes (id) ON DELETE SET NULL,
  invoice_id uuid REFERENCES finance.invoices (id) ON DELETE SET NULL,
  person_id uuid REFERENCES auth.users (id) ON DELETE SET NULL,
  amount_minor bigint NOT NULL DEFAULT 0,
  redeemed_at timestamptz NOT NULL DEFAULT now (),
  UNIQUE (promo_id, quote_id)
);

CREATE TABLE IF NOT EXISTS finance.sponsor_invoices (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid (),
  sponsor_id uuid NOT NULL REFERENCES admissions.sponsors (id) ON DELETE CASCADE,
  sponsor_seat_id uuid REFERENCES admissions.sponsor_seats (id) ON DELETE SET NULL,
  intake_id uuid REFERENCES academic.intakes (id),
  seats int NOT NULL CHECK (seats > 0),
  unit_amount_minor bigint NOT NULL CHECK (unit_amount_minor >= 0),
  group_rate_pct numeric NOT NULL DEFAULT 0 CHECK (group_rate_pct >= 0 AND group_rate_pct <= 100),
  total_minor bigint NOT NULL CHECK (total_minor >= 0),
  amount_paid_minor bigint NOT NULL DEFAULT 0 CHECK (amount_paid_minor >= 0),
  currency char(3) NOT NULL DEFAULT 'NGN',
  status finance.sponsor_invoice_status NOT NULL DEFAULT 'draft',
  number text UNIQUE,
  fiscal_year int,
  issued_at timestamptz,
  due_on date,
  paid_at timestamptz,
  created_by uuid REFERENCES auth.users (id),
  created_at timestamptz NOT NULL DEFAULT now ()
);

CREATE TABLE IF NOT EXISTS finance.payment_links (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid (),
  token text NOT NULL UNIQUE,
  sponsor_invoice_id uuid REFERENCES finance.sponsor_invoices (id) ON DELETE CASCADE,
  invoice_id uuid REFERENCES finance.invoices (id) ON DELETE CASCADE,
  amount_minor bigint NOT NULL CHECK (amount_minor > 0),
  currency char(3) NOT NULL DEFAULT 'NGN',
  expires_at timestamptz NOT NULL,
  status finance.payment_link_status NOT NULL DEFAULT 'active',
  created_by uuid REFERENCES auth.users (id),
  used_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now ()
);

ALTER TABLE finance.payments
  ADD COLUMN IF NOT EXISTS sponsor_invoice_id uuid REFERENCES finance.sponsor_invoices (id) ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS payment_link_id uuid REFERENCES finance.payment_links (id) ON DELETE SET NULL;

CREATE INDEX IF NOT EXISTS idx_payments_sponsor_invoice ON finance.payments (sponsor_invoice_id, status);
CREATE INDEX IF NOT EXISTS idx_payments_link ON finance.payments (payment_link_id, status);

-- ============================================================
-- SCHOLARSHIPS
-- ============================================================
CREATE TABLE IF NOT EXISTS finance.scholarship_catalogue (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid (),
  code text NOT NULL UNIQUE,
  name text NOT NULL,
  type finance.scholarship_type NOT NULL,
  description text,
  eligibility jsonb NOT NULL DEFAULT '{}'::jsonb,
  opens_on date,
  closes_on date,
  fund_source text NOT NULL DEFAULT 'institutional',
  active boolean NOT NULL DEFAULT true,
  created_at timestamptz NOT NULL DEFAULT now ()
);

CREATE TABLE IF NOT EXISTS finance.scholarship_applications (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid (),
  catalogue_id uuid NOT NULL REFERENCES finance.scholarship_catalogue (id) ON DELETE CASCADE,
  person_id uuid NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  application_id uuid REFERENCES admissions.applications (id) ON DELETE SET NULL,
  status finance.scholarship_status NOT NULL DEFAULT 'draft',
  documents jsonb NOT NULL DEFAULT '[]'::jsonb,
  eligibility jsonb NOT NULL DEFAULT '{}'::jsonb,
  submitted_at timestamptz,
  decided_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now ()
);

CREATE UNIQUE INDEX IF NOT EXISTS uq_scholarship_application_person
  ON finance.scholarship_applications (catalogue_id, person_id, COALESCE(application_id, '00000000-0000-0000-0000-000000000000'::uuid));

CREATE TABLE IF NOT EXISTS finance.scholarship_reviews (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid (),
  application_id uuid NOT NULL REFERENCES finance.scholarship_applications (id) ON DELETE CASCADE,
  reviewer_id uuid NOT NULL REFERENCES auth.users (id),
  stage text NOT NULL CHECK (stage IN ('admission', 'finance', 'committee')),
  decision text NOT NULL CHECK (decision IN ('received', 'feasible', 'infeasible', 'recommend', 'decline')),
  notes text,
  created_at timestamptz NOT NULL DEFAULT now ()
);

CREATE TABLE IF NOT EXISTS finance.scholarship_batches (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid (),
  intake_id uuid NOT NULL UNIQUE REFERENCES academic.intakes (id) ON DELETE CASCADE,
  status finance.scholarship_batch_status NOT NULL DEFAULT 'draft',
  total_awarded_minor bigint NOT NULL DEFAULT 0,
  ratified_by uuid REFERENCES auth.users (id),
  ratified_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now ()
);

CREATE TABLE IF NOT EXISTS finance.awards (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid (),
  application_id uuid NOT NULL UNIQUE REFERENCES finance.scholarship_applications (id) ON DELETE CASCADE,
  person_id uuid NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  batch_id uuid REFERENCES finance.scholarship_batches (id) ON DELETE SET NULL,
  programme_id uuid REFERENCES org.programmes (id),
  intake_id uuid REFERENCES academic.intakes (id),
  level academic.level,
  amount_minor bigint NOT NULL CHECK (amount_minor > 0),
  currency char(3) NOT NULL DEFAULT 'NGN',
  status finance.award_status NOT NULL DEFAULT 'pending_ratification',
  approved_by uuid REFERENCES auth.users (id),
  ratified_by uuid REFERENCES auth.users (id),
  created_at timestamptz NOT NULL DEFAULT now ()
);

CREATE INDEX IF NOT EXISTS idx_awards_person ON finance.awards (person_id, status);

CREATE TABLE IF NOT EXISTS finance.sponsor_funds (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid (),
  sponsor_id uuid NOT NULL REFERENCES admissions.sponsors (id) ON DELETE CASCADE,
  catalogue_id uuid REFERENCES finance.scholarship_catalogue (id) ON DELETE SET NULL,
  amount_minor bigint NOT NULL CHECK (amount_minor > 0),
  currency char(3) NOT NULL DEFAULT 'NGN',
  committed_at timestamptz NOT NULL DEFAULT now (),
  notes text
);

-- ============================================================
-- COST REGISTER AND CONTRACTS
-- ============================================================
CREATE TABLE IF NOT EXISTS finance.rate_card (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid (),
  item text NOT NULL,
  role text NOT NULL,
  amount_minor bigint NOT NULL CHECK (amount_minor >= 0),
  unit text NOT NULL DEFAULT 'per_item',
  valid_from timestamptz NOT NULL DEFAULT now (),
  created_by uuid REFERENCES auth.users (id),
  approved_by uuid REFERENCES auth.users (id),
  created_at timestamptz NOT NULL DEFAULT now (),
  UNIQUE (item, valid_from)
);

CREATE INDEX IF NOT EXISTS idx_rate_card_item ON finance.rate_card (item, valid_from DESC);

CREATE TABLE IF NOT EXISTS finance.retainers (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid (),
  user_id uuid NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  role core.role_type NOT NULL,
  monthly_minor bigint NOT NULL DEFAULT 0 CHECK (monthly_minor >= 0),
  currency char(3) NOT NULL DEFAULT 'NGN',
  valid_from timestamptz NOT NULL DEFAULT now (),
  reviewed_at timestamptz,
  created_by uuid REFERENCES auth.users (id),
  created_at timestamptz NOT NULL DEFAULT now ()
);

CREATE TABLE IF NOT EXISTS finance.contracts (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid (),
  user_id uuid NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  role core.role_type NOT NULL,
  terms_version text NOT NULL,
  signed_on date NOT NULL,
  recorded_by uuid NOT NULL REFERENCES auth.users (id),
  status finance.contract_status NOT NULL DEFAULT 'recorded',
  created_at timestamptz NOT NULL DEFAULT now (),
  UNIQUE (user_id, role, terms_version)
);

CREATE TABLE IF NOT EXISTS finance.run_costs (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid (),
  level_run_id uuid NOT NULL REFERENCES academic.level_runs (id) ON DELETE CASCADE,
  user_id uuid REFERENCES auth.users (id) ON DELETE SET NULL,
  role text NOT NULL,
  item text NOT NULL,
  amount_minor bigint NOT NULL CHECK (amount_minor >= 0),
  currency char(3) NOT NULL DEFAULT 'NGN',
  detail jsonb NOT NULL DEFAULT '{}'::jsonb,
  computed_at timestamptz NOT NULL DEFAULT now ()
);

CREATE INDEX IF NOT EXISTS idx_run_costs_run ON finance.run_costs (level_run_id, role);

-- ============================================================
-- PAYOUTS
-- ============================================================
CREATE TABLE IF NOT EXISTS finance.payout_batches (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid (),
  level_run_id uuid NOT NULL UNIQUE REFERENCES academic.level_runs (id) ON DELETE CASCADE,
  status finance.payout_status NOT NULL DEFAULT 'draft',
  prepared_by uuid REFERENCES auth.users (id),
  approved_by uuid REFERENCES auth.users (id),
  prepared_at timestamptz,
  approved_at timestamptz,
  paid_at timestamptz,
  total_minor bigint NOT NULL DEFAULT 0 CHECK (total_minor >= 0),
  currency char(3) NOT NULL DEFAULT 'NGN',
  created_at timestamptz NOT NULL DEFAULT now (),
  CONSTRAINT chk_payout_maker_checker CHECK (
    approved_by IS NULL OR prepared_by IS NULL OR approved_by <> prepared_by
  )
);

CREATE TABLE IF NOT EXISTS finance.payout_lines (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid (),
  batch_id uuid NOT NULL REFERENCES finance.payout_batches (id) ON DELETE CASCADE,
  user_id uuid NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  role text NOT NULL,
  amount_minor bigint NOT NULL CHECK (amount_minor >= 0),
  currency char(3) NOT NULL DEFAULT 'NGN',
  basis jsonb NOT NULL DEFAULT '{}'::jsonb,
  created_at timestamptz NOT NULL DEFAULT now ()
);

CREATE INDEX IF NOT EXISTS idx_payout_lines_batch ON finance.payout_lines (batch_id);
CREATE INDEX IF NOT EXISTS idx_payout_lines_user ON finance.payout_lines (user_id);

CREATE TABLE IF NOT EXISTS finance.payout_statements (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid (),
  batch_id uuid NOT NULL REFERENCES finance.payout_batches (id) ON DELETE CASCADE,
  line_id uuid NOT NULL UNIQUE REFERENCES finance.payout_lines (id) ON DELETE CASCADE,
  user_id uuid NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  number text NOT NULL UNIQUE,
  fiscal_year int NOT NULL,
  content jsonb NOT NULL DEFAULT '{}'::jsonb,
  pdf_path text,
  generated_at timestamptz NOT NULL DEFAULT now ()
);

-- ============================================================
-- GATEWAY ADAPTER REGISTRY AND NUMBERING
-- ============================================================
CREATE TABLE IF NOT EXISTS finance.payment_gateways (
  name text PRIMARY KEY,
  adapter text NOT NULL,
  config jsonb NOT NULL DEFAULT '{}'::jsonb,
  active boolean NOT NULL DEFAULT true,
  created_at timestamptz NOT NULL DEFAULT now ()
);

CREATE TABLE IF NOT EXISTS finance.number_sequences (
  fiscal_year int NOT NULL,
  doc_type text NOT NULL,
  last_value bigint NOT NULL DEFAULT 0,
  PRIMARY KEY (fiscal_year, doc_type)
);

-- ============================================================
-- UTILITY FUNCTIONS
-- ============================================================
CREATE OR REPLACE FUNCTION finance.fiscal_year(p_at timestamptz DEFAULT now())
RETURNS int
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT EXTRACT(YEAR FROM p_at)::int;
$$;

CREATE OR REPLACE FUNCTION finance.next_document_number(
  p_doc_type text,
  p_prefix text,
  p_at timestamptz DEFAULT now()
)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_year int := finance.fiscal_year(p_at);
  v_seq bigint;
BEGIN
  -- The counter row is the lock. A rolled-back transaction also rolls back the
  -- increment, so committed numbers have no gaps.
  INSERT INTO finance.number_sequences (fiscal_year, doc_type, last_value)
  VALUES (v_year, p_doc_type, 1)
  ON CONFLICT (fiscal_year, doc_type)
  DO UPDATE SET last_value = finance.number_sequences.last_value + 1
  RETURNING last_value INTO v_seq;

  RETURN format('%s/%s/%s', p_prefix, v_year, lpad(v_seq::text, 6, '0'));
END;
$$;

CREATE OR REPLACE FUNCTION finance.fx_rate(p_pair text, p_at timestamptz DEFAULT now())
RETURNS numeric
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT rate
  FROM finance.fx_rates
  WHERE pair = p_pair AND effective_from <= p_at
  ORDER BY effective_from DESC
  LIMIT 1;
$$;

CREATE OR REPLACE FUNCTION finance.add_working_days(p_start timestamptz, p_days int)
RETURNS timestamptz
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_date date := p_start::date;
  v_left int := GREATEST(p_days, 0);
BEGIN
  WHILE v_left > 0 LOOP
    v_date := v_date + 1;
    IF EXTRACT(ISODOW FROM v_date) < 6 THEN
      v_left := v_left - 1;
    END IF;
  END LOOP;
  RETURN v_date::timestamptz;
END;
$$;

CREATE OR REPLACE FUNCTION finance.is_finance_officer()
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT core.has_role('FinanceOfficer');
$$;

CREATE OR REPLACE FUNCTION finance.dpo_case_open(p_person_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT core.has_role('DataProtectionOfficer')
    AND (
      EXISTS (
        SELECT 1 FROM platform.rights_cases rc
        WHERE rc.user_id = p_person_id AND rc.status = 'open'
      )
      OR EXISTS (SELECT 1 FROM platform.breaches b WHERE b.status = 'open')
    );
$$;

-- ============================================================
-- FEE LINES: MOST SPECIFIC SCOPE WINS
-- ============================================================
CREATE OR REPLACE FUNCTION finance.scope_rank(p_scope finance.fee_scope)
RETURNS int
LANGUAGE sql
IMMUTABLE
SET search_path = ''
AS $$
  SELECT CASE p_scope
    WHEN 'academy' THEN 1
    WHEN 'domain' THEN 2
    WHEN 'family' THEN 3
    WHEN 'level' THEN 4
    WHEN 'intake' THEN 5
  END;
$$;

CREATE OR REPLACE FUNCTION finance.fee_line_for(
  p_level academic.level,
  p_currency char(3),
  p_family_id uuid DEFAULT NULL,
  p_domain_id uuid DEFAULT NULL,
  p_intake_id uuid DEFAULT NULL,
  p_programme_id uuid DEFAULT NULL,
  p_at timestamptz DEFAULT now()
)
RETURNS uuid
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT fl.id
  FROM finance.fee_lines fl
  WHERE fl.level = p_level
    AND fl.currency = p_currency
    AND fl.effective_from <= p_at
    AND (
      fl.scope_type = 'academy'
      OR (fl.scope_type = 'domain' AND fl.scope_id = p_domain_id)
      OR (fl.scope_type = 'family' AND fl.scope_id = p_family_id)
      OR (fl.scope_type = 'intake' AND fl.scope_id = p_intake_id)
      OR (fl.scope_type = 'level' AND fl.scope_id = (
        SELECT l.id FROM org.levels l
        WHERE l.programme_id = p_programme_id AND l.level = p_level
        LIMIT 1
      ))
    )
  ORDER BY finance.scope_rank(fl.scope_type) DESC, fl.effective_from DESC, fl.version DESC
  LIMIT 1;
$$;

CREATE OR REPLACE FUNCTION finance.enforce_fee_line_change()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_previous bigint;
  v_pct numeric;
  v_threshold numeric := finance.setting_numeric('finance.fee.change.approval_pct', 20);
  v_next_version int;
BEGIN
  SELECT fl.amount_minor INTO v_previous
  FROM finance.fee_lines fl
  WHERE fl.scope_type = NEW.scope_type
    AND fl.scope_id IS NOT DISTINCT FROM NEW.scope_id
    AND fl.level = NEW.level
    AND fl.currency = NEW.currency
  ORDER BY fl.version DESC
  LIMIT 1;

  SELECT COALESCE(MAX(fl.version), 0) + 1 INTO v_next_version
  FROM finance.fee_lines fl
  WHERE fl.scope_type = NEW.scope_type
    AND fl.scope_id IS NOT DISTINCT FROM NEW.scope_id
    AND fl.level = NEW.level
    AND fl.currency = NEW.currency;

  NEW.version := v_next_version;

  IF v_previous IS NOT NULL AND v_previous > 0 THEN
    v_pct := abs(NEW.amount_minor - v_previous)::numeric * 100 / v_previous;
    IF v_pct > v_threshold
       AND NOT COALESCE(admissions.user_has_role(NEW.approved_by, 'AcademicDirector'), false) THEN
      RAISE EXCEPTION 'A fee change over % percent needs Academic Director approval', v_threshold
        USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_fee_change_approval';
    END IF;
  END IF;

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_fee_line_change ON finance.fee_lines;
CREATE TRIGGER trg_fee_line_change
  BEFORE INSERT ON finance.fee_lines
  FOR EACH ROW EXECUTE FUNCTION finance.enforce_fee_line_change();

CREATE OR REPLACE FUNCTION finance.create_fee_line(
  p_scope_type finance.fee_scope,
  p_scope_id uuid,
  p_level academic.level,
  p_currency char(3),
  p_amount_minor bigint,
  p_effective_from timestamptz DEFAULT now(),
  p_reason text DEFAULT NULL,
  p_approved_by uuid DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_id uuid;
BEGIN
  IF auth.uid() IS NOT NULL AND NOT finance.is_finance_officer() THEN
    RAISE EXCEPTION 'Only the Finance Officer changes the fee schedule'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  INSERT INTO finance.fee_lines (
    scope_type, scope_id, level, currency, amount_minor, effective_from,
    created_by, approved_by, reason
  ) VALUES (
    p_scope_type, p_scope_id, p_level, upper(p_currency), p_amount_minor,
    p_effective_from, auth.uid(), p_approved_by, p_reason
  ) RETURNING id INTO v_id;

  PERFORM core.audit('FEE_LINE_CREATED', 'finance.fee_lines', v_id, NULL,
    jsonb_build_object(
      'scope_type', p_scope_type, 'scope_id', p_scope_id, 'level', p_level,
      'currency', upper(p_currency), 'amount_minor', p_amount_minor,
      'effective_from', p_effective_from, 'reason', p_reason
    ));

  RETURN v_id;
END;
$$;

-- ============================================================
-- QUOTES: THE ONLY PRICE CALCULATOR
-- ============================================================
CREATE OR REPLACE FUNCTION finance.active_promo(
  p_code text,
  p_family_id uuid,
  p_domain_id uuid,
  p_intake_id uuid,
  p_level academic.level
)
RETURNS finance.promo_codes
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT p.*
  FROM finance.promo_codes p
  WHERE upper(p.code) = upper(p_code)
    AND p.active
    AND (p.expires_on IS NULL OR p.expires_on >= CURRENT_DATE)
    AND (p.use_limit IS NULL OR p.used_count < p.use_limit)
    AND (
      p.scope_type = 'academy'
      OR (p.scope_type = 'domain' AND p.scope_id = p_domain_id)
      OR (p.scope_type = 'family' AND p.scope_id = p_family_id)
      OR (p.scope_type = 'intake' AND p.scope_id = p_intake_id)
    )
  LIMIT 1;
$$;

CREATE OR REPLACE FUNCTION finance.quote(
  p_person_id uuid,
  p_application_id uuid DEFAULT NULL,
  p_level academic.level DEFAULT 'beginner',
  p_promo_code text DEFAULT NULL,
  p_sponsor_seat_id uuid DEFAULT NULL,
  p_currency char(3) DEFAULT 'NGN',
  p_fx_rate numeric DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_currency char(3) := upper(p_currency);
  v_family_id uuid;
  v_domain_id uuid;
  v_intake_id uuid;
  v_programme_id uuid;
  v_country char(2);
  v_fee_ngn uuid;
  v_fee uuid;
  v_fee_row finance.fee_lines;
  v_base bigint;
  v_fx numeric;
  v_pair text := 'USD/NGN';
  v_indicative boolean := false;
  v_scholarship bigint := 0;
  v_promo bigint := 0;
  v_referral bigint := 0;
  v_sponsor bigint := 0;
  v_tax bigint := 0;
  v_tax_rule finance.tax_rules;
  v_total bigint;
  v_promo_row finance.promo_codes;
  v_credit record;
  v_award bigint;
  v_quote_id uuid;
  v_expiry_hours int := finance.setting_int('finance.quote.expiry_hours', 24);
  v_lines jsonb;
BEGIN
  IF auth.uid() IS NOT NULL AND auth.uid() <> p_person_id AND NOT (
    finance.is_finance_officer() OR core.has_role('AdmissionOfficer') OR core.has_role('SystemAdmin')
  ) THEN
    RAISE EXCEPTION 'A quote is requested only for yourself or by Finance'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  IF p_fx_rate IS NOT NULL AND auth.uid() IS NOT NULL
     AND NOT (finance.is_finance_officer() OR core.has_role('SystemAdmin')) THEN
    RAISE EXCEPTION 'Only the Finance Officer sets the exchange rate'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  IF p_application_id IS NOT NULL THEN
    SELECT a.family_id, f.domain_id, r.intake_id, c.programme_id, a.country_code
    INTO v_family_id, v_domain_id, v_intake_id, v_programme_id, v_country
    FROM admissions.applications a
    JOIN org.programme_families f ON f.id = a.family_id
    JOIN academic.level_runs r ON r.id = a.level_run_id
    JOIN academic.cohorts c ON c.id = r.cohort_id
    WHERE a.id = p_application_id;
  END IF;

  v_fee_ngn := finance.fee_line_for(p_level, 'NGN', v_family_id, v_domain_id, v_intake_id, v_programme_id);
  IF v_fee_ngn IS NULL THEN
    RAISE EXCEPTION 'No NGN fee line is set for %', p_level
      USING ERRCODE = 'no_data_found';
  END IF;
  SELECT * INTO v_fee_row FROM finance.fee_lines WHERE id = v_fee_ngn;

  IF v_currency = 'NGN' THEN
    v_fee := v_fee_ngn;
    v_base := v_fee_row.amount_minor;
    v_fx := 1;
    v_pair := 'NGN/NGN';
  ELSIF v_currency = 'USD' THEN
    v_fee := finance.fee_line_for(p_level, 'USD', v_family_id, v_domain_id, v_intake_id, v_programme_id);
    IF v_fee IS NOT NULL THEN
      SELECT * INTO v_fee_row FROM finance.fee_lines WHERE id = v_fee;
      v_base := v_fee_row.amount_minor;
      v_fx := 1;
      v_pair := 'USD/USD';
    ELSE
      v_fx := COALESCE(p_fx_rate, finance.fx_rate('USD/NGN'));
      IF v_fx IS NULL OR v_fx <= 0 THEN
        RAISE EXCEPTION 'No USD/NGN exchange rate is set' USING ERRCODE = 'no_data_found';
      END IF;
      v_base := round(v_fee_row.amount_minor / v_fx)::bigint;
      v_pair := 'USD/NGN';
    END IF;
  ELSE
    v_fx := COALESCE(p_fx_rate, finance.fx_rate('USD/NGN'));
    IF v_fx IS NULL OR v_fx <= 0 THEN
      RAISE EXCEPTION 'An indicative quote needs an exchange rate' USING ERRCODE = 'no_data_found';
    END IF;
    v_base := round(v_fee_row.amount_minor / v_fx)::bigint;
    v_pair := v_currency || '/NGN';
    v_indicative := true;
  END IF;

  -- Scholarships reduce the price. Awards are held in NGN.
  SELECT COALESCE(SUM(a.amount_minor), 0) INTO v_award
  FROM finance.awards a
  WHERE a.person_id = p_person_id
    AND a.status IN ('pending_ratification', 'ratified')
    AND (a.programme_id IS NULL OR a.programme_id = v_programme_id)
    AND (a.intake_id IS NULL OR a.intake_id = v_intake_id)
    AND (a.level IS NULL OR a.level = p_level);
  IF v_award > 0 THEN
    v_scholarship := CASE WHEN v_currency = 'NGN' THEN v_award
                          ELSE round(v_award / v_fx)::bigint END;
  END IF;

  IF p_promo_code IS NOT NULL AND p_promo_code <> '' THEN
    SELECT * INTO v_promo_row
    FROM finance.active_promo(p_promo_code, v_family_id, v_domain_id, v_intake_id, p_level);

    IF FOUND THEN
      IF v_promo_row.kind = 'percent' THEN
        v_promo := round(v_base * v_promo_row.percent / 100)::bigint;
      ELSE
        v_promo := CASE WHEN v_currency = 'NGN' THEN v_promo_row.amount_minor
                        ELSE round(v_promo_row.amount_minor / v_fx)::bigint END;
      END IF;
    END IF;
  END IF;

  -- A referral credit never stacks with a promotion on one invoice.
  IF v_promo = 0 THEN
    FOR v_credit IN
      SELECT c.id, c.amount_minor - c.applied_minor AS available
      FROM finance.credits c
      WHERE c.holder_id = p_person_id
        AND c.kind = 'referral'
        AND c.status = 'issued'
        AND (c.expires_on IS NULL OR c.expires_on >= CURRENT_DATE)
        AND c.amount_minor > c.applied_minor
      ORDER BY c.created_at
    LOOP
      v_referral := v_referral + v_credit.available;
    END LOOP;
    IF v_currency <> 'NGN' AND v_referral > 0 THEN
      v_referral := round(v_referral / v_fx)::bigint;
    END IF;
  END IF;

  -- Promotions and scholarships together never exceed the fee.
  IF v_scholarship + v_promo > v_base THEN
    v_promo := GREATEST(v_base - v_scholarship, 0);
    v_scholarship := v_base - v_promo;
  END IF;

  -- A referral credit covers only what scholarship and promotion leave.
  v_referral := LEAST(v_referral, GREATEST(v_base - v_scholarship - v_promo, 0));

  -- A sponsor seat covers what is left after scholarship and promotion.
  IF p_sponsor_seat_id IS NOT NULL THEN
    IF NOT EXISTS (
      SELECT 1 FROM admissions.sponsor_seats s
      WHERE s.id = p_sponsor_seat_id AND s.status IN ('open', 'paid')
    ) THEN
      RAISE EXCEPTION 'Sponsor seat % is not available', p_sponsor_seat_id
        USING ERRCODE = 'check_violation';
    END IF;
    IF auth.uid() IS NOT NULL AND auth.uid() = p_person_id AND NOT EXISTS (
      SELECT 1 FROM admissions.sponsor_nominations n
      WHERE n.sponsor_seat_id = p_sponsor_seat_id
        AND n.nominee_user_id = p_person_id
        AND n.status = 'accepted'
    ) THEN
      RAISE EXCEPTION 'A sponsor seat covers only its accepted nominee'
        USING ERRCODE = 'insufficient_privilege';
    END IF;
    v_sponsor := GREATEST(v_base - v_scholarship - v_promo - v_referral, 0);
  END IF;

  SELECT * INTO v_tax_rule
  FROM finance.tax_rules tr
  WHERE tr.fee_line_id = v_fee
    AND tr.effective_from <= now()
    AND tr.jurisdiction = COALESCE(v_country, 'NG')
  ORDER BY tr.effective_from DESC
  LIMIT 1;

  IF FOUND THEN
    IF v_tax_rule.inclusive THEN
      v_tax := round(GREATEST(v_base - v_scholarship - v_promo, 0) * v_tax_rule.rate / (100 + v_tax_rule.rate))::bigint;
    ELSE
      v_tax := round(GREATEST(v_base - v_scholarship - v_promo - v_referral - v_sponsor, 0) * v_tax_rule.rate / 100)::bigint;
    END IF;
  END IF;

  v_total := GREATEST(v_base - v_scholarship - v_promo - v_referral - v_sponsor + (
    CASE WHEN v_tax_rule.inclusive THEN 0 ELSE v_tax END
  ), 0);

  v_lines := jsonb_build_object(
    'fee_line_id', v_fee,
    'fee_version', v_fee_row.version,
    'fee_amount_minor', v_fee_row.amount_minor,
    'currency', v_currency,
    'fx_pair', v_pair,
    'fx_rate', v_fx,
    'fixed_usd', (v_currency = 'USD' AND v_pair = 'USD/USD'),
    'base_minor', v_base,
    'scholarship_minor', v_scholarship,
    'promotion_minor', v_promo,
    'promo_code', CASE WHEN v_promo > 0 THEN upper(p_promo_code) ELSE NULL END,
    'referral_minor', v_referral,
    'sponsor_minor', v_sponsor,
    'tax_minor', v_tax,
    'tax_inclusive', COALESCE(v_tax_rule.inclusive, false),
    'tax_rate', COALESCE(v_tax_rule.rate, 0),
    'total_minor', v_total,
    'indicative', v_indicative
  );

  INSERT INTO finance.quotes (
    person_id, application_id, level, fee_line_id, currency, base_minor,
    scholarship_minor, sponsor_minor, referral_minor, promo_minor, tax_minor,
    total_minor, fx_rate, fx_pair, indicative, lines, expires_at, created_by
  ) VALUES (
    p_person_id, p_application_id, p_level, v_fee, v_currency, v_base,
    v_scholarship, v_sponsor, v_referral, v_promo, v_tax,
    v_total, v_fx, v_pair, v_indicative, v_lines,
    now() + make_interval(hours => v_expiry_hours), auth.uid()
  ) RETURNING id INTO v_quote_id;

  PERFORM core.audit('QUOTE_CREATED', 'finance.quotes', v_quote_id, NULL,
    jsonb_build_object('person_id', p_person_id, 'level', p_level,
                       'currency', v_currency, 'total_minor', v_total));

  RETURN v_quote_id;
END;
$$;

-- ============================================================
-- INVOICES AND ACCESS
-- ============================================================
CREATE OR REPLACE FUNCTION finance.owns_invoice(p_invoice_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT EXISTS (
    SELECT 1
    FROM finance.invoices i
    LEFT JOIN admissions.enrolments e ON e.id = i.enrolment_id
    LEFT JOIN admissions.applications a ON a.id = COALESCE(i.application_id, e.application_id)
    WHERE i.id = p_invoice_id
      AND COALESCE(e.student_id, a.applicant_id) = auth.uid()
  );
$$;

CREATE OR REPLACE FUNCTION finance.owns_quote(p_quote_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT EXISTS (
    SELECT 1 FROM finance.quotes q
    WHERE q.id = p_quote_id AND q.person_id = auth.uid()
  );
$$;

CREATE OR REPLACE FUNCTION finance.owns_payment(p_payment_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT EXISTS (
    SELECT 1
    FROM finance.payments p
    LEFT JOIN finance.invoices i ON i.id = p.invoice_id
    LEFT JOIN finance.quotes q ON q.id = p.quote_id
    WHERE p.id = p_payment_id
      AND (
        p.payer_id = auth.uid()
        OR (i.id IS NOT NULL AND finance.owns_invoice(i.id))
        OR (q.id IS NOT NULL AND q.person_id = auth.uid())
      )
  );
$$;

CREATE OR REPLACE FUNCTION finance.owns_credit(p_credit_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT EXISTS (
    SELECT 1 FROM finance.credits c
    WHERE c.id = p_credit_id AND c.holder_id = auth.uid()
  );
$$;

CREATE OR REPLACE FUNCTION finance.owns_sponsor_invoice(p_invoice_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT EXISTS (
    SELECT 1
    FROM finance.sponsor_invoices si
    JOIN admissions.sponsors s ON s.id = si.sponsor_id
    WHERE si.id = p_invoice_id AND s.user_id = auth.uid()
  );
$$;

CREATE OR REPLACE FUNCTION finance.level_start(p_enrolment_id uuid, p_level academic.level)
RETURNS date
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT COALESCE(
    (SELECT lr.starts_on
     FROM admissions.enrolments e
     JOIN academic.level_runs lr ON lr.id = e.level_run_id
     WHERE e.id = p_enrolment_id AND lr.level = p_level),
    (SELECT lr.starts_on
     FROM admissions.enrolments e
     JOIN academic.level_runs lr ON lr.family_id = e.family_id
       AND lr.intake_id = (SELECT intake_id FROM academic.level_runs WHERE id = e.level_run_id)
       AND lr.level = p_level
     WHERE e.id = p_enrolment_id
     ORDER BY lr.starts_on
     LIMIT 1)
  );
$$;

CREATE OR REPLACE FUNCTION finance._on_invoice_paid(p_invoice_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_inv finance.invoices;
  v_enrol_id uuid;
  v_student uuid;
  v_programme uuid;
  v_outstanding bigint;
BEGIN
  SELECT * INTO v_inv FROM finance.invoices WHERE id = p_invoice_id;
  IF NOT FOUND THEN
    RETURN;
  END IF;

  v_enrol_id := v_inv.enrolment_id;
  IF v_enrol_id IS NULL AND v_inv.application_id IS NOT NULL THEN
    SELECT id INTO v_enrol_id FROM admissions.enrolments WHERE application_id = v_inv.application_id;
  END IF;

  IF v_enrol_id IS NOT NULL THEN
    SELECT student_id, programme_id INTO v_student, v_programme
    FROM admissions.enrolments WHERE id = v_enrol_id;

    UPDATE academic.student_level_progress
    SET access = 'fee_cleared', updated_at = now()
    WHERE student_id = v_student AND programme_id = v_programme AND level = v_inv.level
      AND access = 'restricted';

    SELECT COALESCE(SUM(i.total_minor - i.amount_paid_minor), 0) INTO v_outstanding
    FROM finance.invoices i
    WHERE i.enrolment_id = v_enrol_id AND i.status <> 'void';

    INSERT INTO credentials.fee_clearances (
      student_id, programme_id, cleared, outstanding_minor, currency, source, detail, recorded_by, recorded_at
    ) VALUES (
      v_student, v_programme, v_outstanding = 0, v_outstanding, v_inv.currency, 'finance',
      jsonb_build_object('invoice_id', p_invoice_id), auth.uid(), now()
    )
    ON CONFLICT (student_id, programme_id) DO UPDATE
      SET cleared = EXCLUDED.cleared,
          outstanding_minor = EXCLUDED.outstanding_minor,
          currency = EXCLUDED.currency,
          detail = EXCLUDED.detail,
          recorded_by = EXCLUDED.recorded_by,
          recorded_at = EXCLUDED.recorded_at;
  END IF;
END;
$$;

CREATE OR REPLACE FUNCTION finance.on_invoice_paid(p_invoice_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF auth.uid() IS NOT NULL AND NOT finance.is_finance_officer() THEN
    RAISE EXCEPTION 'Only the Finance Officer marks an invoice paid'
      USING ERRCODE = 'insufficient_privilege';
  END IF;
  PERFORM finance._on_invoice_paid(p_invoice_id);
END;
$$;

CREATE OR REPLACE FUNCTION finance._issue_invoice(
  p_quote_id uuid,
  p_instalment_no int DEFAULT 1,
  p_due_on date DEFAULT CURRENT_DATE
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_quote finance.quotes;
  v_enrol_id uuid;
  v_existing uuid;
  v_number text;
  v_year int := finance.fiscal_year(now());
  v_id uuid;
BEGIN
  SELECT * INTO v_quote FROM finance.quotes WHERE id = p_quote_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Quote % not found', p_quote_id;
  END IF;

  IF v_quote.application_id IS NOT NULL THEN
    SELECT id INTO v_enrol_id FROM admissions.enrolments WHERE application_id = v_quote.application_id;
  END IF;

  SELECT id INTO v_existing
  FROM finance.invoices
  WHERE level = v_quote.level
    AND instalment_no = p_instalment_no
    AND (
      (v_enrol_id IS NOT NULL AND enrolment_id = v_enrol_id)
      OR (v_enrol_id IS NULL AND application_id = v_quote.application_id)
    )
  LIMIT 1;

  IF v_existing IS NOT NULL THEN
    RETURN v_existing;
  END IF;

  v_number := finance.next_document_number('invoice', 'INV', now());

  INSERT INTO finance.invoices (
    application_id, enrolment_id, level, instalment_no, status, due_on,
    quote_id, lines_snapshot, number, fiscal_year, currency, total_minor,
    issued_at, created_by
  ) VALUES (
    v_quote.application_id, v_enrol_id, v_quote.level, p_instalment_no, 'issued', p_due_on,
    p_quote_id, v_quote.lines, v_number, v_year, v_quote.currency, v_quote.total_minor,
    now(), auth.uid()
  ) RETURNING id INTO v_id;

  PERFORM core.audit('INVOICE_ISSUED', 'finance.invoices', v_id, NULL,
    jsonb_build_object('number', v_number, 'total_minor', v_quote.total_minor,
                       'currency', v_quote.currency));

  RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION finance.issue_invoice(
  p_quote_id uuid,
  p_instalment_no int DEFAULT 1,
  p_due_on date DEFAULT CURRENT_DATE
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF auth.uid() IS NOT NULL AND NOT (
    finance.is_finance_officer() OR core.has_role('SystemAdmin')
  ) THEN
    RAISE EXCEPTION 'Only the Finance Officer issues invoices'
      USING ERRCODE = 'insufficient_privilege';
  END IF;
  RETURN finance._issue_invoice(p_quote_id, p_instalment_no, p_due_on);
END;
$$;


CREATE OR REPLACE FUNCTION finance.checkout(p_quote_id uuid)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_quote finance.quotes;
  v_allowed jsonb := finance.setting_json('finance.currency.allowed', '["NGN","USD"]'::jsonb);
  v_invoice_id uuid;
  v_payment_id uuid;
BEGIN
  SELECT * INTO v_quote FROM finance.quotes WHERE id = p_quote_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Quote % not found', p_quote_id;
  END IF;

  IF auth.uid() IS NOT NULL AND v_quote.person_id <> auth.uid()
     AND NOT finance.is_finance_officer() THEN
    RAISE EXCEPTION 'A checkout is created only for your own quote'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  IF v_quote.expires_at < now() THEN
    RAISE EXCEPTION 'The quote has expired' USING ERRCODE = 'check_violation';
  END IF;

  IF NOT (v_allowed ? v_quote.currency) THEN
    RAISE EXCEPTION 'The gateway charges in NGN or USD only; % is indicative', v_quote.currency
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_charge_currency';
  END IF;

  -- A fully funded quote settles without a gateway payment. The invoice id is
  -- returned because there is no payment to charge.
  IF v_quote.total_minor = 0 THEN
    SELECT id INTO v_invoice_id FROM finance.invoices WHERE quote_id = p_quote_id LIMIT 1;
    IF v_invoice_id IS NULL THEN
      v_invoice_id := finance._issue_invoice(p_quote_id, 1, CURRENT_DATE);
      UPDATE finance.invoices
      SET status = 'paid', amount_paid_minor = 0
      WHERE id = v_invoice_id;
      PERFORM finance._on_invoice_paid(v_invoice_id);
    END IF;
    UPDATE finance.quotes SET frozen = true WHERE id = p_quote_id;
    PERFORM core.audit('CHECKOUT_SETTLED', 'finance.invoices', v_invoice_id, NULL,
      jsonb_build_object('quote_id', p_quote_id, 'total_minor', 0));
    RETURN v_invoice_id;
  END IF;

  SELECT id INTO v_payment_id FROM finance.payments WHERE idempotency_key = 'quote:' || p_quote_id;
  IF v_payment_id IS NOT NULL THEN
    RETURN v_payment_id;
  END IF;

  v_invoice_id := finance._issue_invoice(p_quote_id, 1, CURRENT_DATE);

  INSERT INTO finance.payments (
    invoice_id, quote_id, payer_id, gateway, gateway_ref, amount_minor,
    currency, fx_rate_used, status, method, idempotency_key
  ) VALUES (
    v_invoice_id, p_quote_id, v_quote.person_id,
    finance.setting_text('finance.payment.gateway', 'paystack'),
    gen_random_uuid()::text, v_quote.total_minor, v_quote.currency,
    v_quote.fx_rate, 'pending', 'card', 'quote:' || p_quote_id
  ) RETURNING id INTO v_payment_id;

  UPDATE finance.quotes SET frozen = true WHERE id = p_quote_id;

  PERFORM core.audit('CHECKOUT_CREATED', 'finance.payments', v_payment_id, NULL,
    jsonb_build_object('quote_id', p_quote_id, 'amount_minor', v_quote.total_minor,
                       'currency', v_quote.currency, 'fx_rate', v_quote.fx_rate));

  RETURN v_payment_id;
END;
$$;

CREATE OR REPLACE FUNCTION finance.record_receipt(p_payment_id uuid)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_payment finance.payments;
  v_id uuid;
  v_number text;
BEGIN
  IF auth.uid() IS NOT NULL AND NOT finance.is_finance_officer() THEN
    RAISE EXCEPTION 'Only the Finance Officer records a receipt'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  SELECT * INTO v_payment FROM finance.payments WHERE id = p_payment_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Payment % not found', p_payment_id;
  END IF;

  SELECT id INTO v_id FROM finance.receipts WHERE payment_id = p_payment_id;
  IF v_id IS NOT NULL THEN
    RETURN v_id;
  END IF;

  v_number := finance.next_document_number('receipt', 'RCP', now());

  INSERT INTO finance.receipts (payment_id, number, fiscal_year, amount_minor, currency)
  VALUES (p_payment_id, v_number, finance.fiscal_year(now()), v_payment.amount_minor, v_payment.currency)
  RETURNING id INTO v_id;

  RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION finance.submit_transfer_proof(p_payment_id uuid, p_file_path text)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_payment finance.payments;
  v_id uuid;
BEGIN
  SELECT * INTO v_payment FROM finance.payments WHERE id = p_payment_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Payment % not found', p_payment_id;
  END IF;

  IF auth.uid() IS NOT NULL AND v_payment.payer_id IS DISTINCT FROM auth.uid()
     AND NOT finance.is_finance_officer() THEN
    RAISE EXCEPTION 'A transfer proof is uploaded by its payer'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  IF v_payment.status NOT IN ('pending', 'awaiting_confirmation') THEN
    RAISE EXCEPTION 'Payment % cannot take a transfer proof', p_payment_id
      USING ERRCODE = 'check_violation';
  END IF;

  INSERT INTO finance.transfer_proofs (payment_id, file_path, uploaded_by, due_by)
  VALUES (p_payment_id, p_file_path, auth.uid(), finance.add_working_days(now(), 2)::date)
  RETURNING id INTO v_id;

  UPDATE finance.payments
  SET method = 'transfer', status = 'awaiting_confirmation'
  WHERE id = p_payment_id;

  PERFORM core.audit('TRANSFER_PROOF_UPLOADED', 'finance.transfer_proofs', v_id, NULL,
    jsonb_build_object('payment_id', p_payment_id, 'file_path', p_file_path));

  RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION finance.verify_transfer_proof(
  p_proof_id uuid,
  p_approve boolean DEFAULT true
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_proof finance.transfer_proofs;
BEGIN
  IF auth.uid() IS NOT NULL AND NOT finance.is_finance_officer() THEN
    RAISE EXCEPTION 'Only the Finance Officer verifies a transfer proof'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  SELECT * INTO v_proof FROM finance.transfer_proofs WHERE id = p_proof_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Transfer proof % not found', p_proof_id;
  END IF;
  IF v_proof.status <> 'pending' THEN
    RAISE EXCEPTION 'Transfer proof % has already been reviewed', p_proof_id
      USING ERRCODE = 'check_violation';
  END IF;

  IF p_approve THEN
    PERFORM finance.confirm_payment(v_proof.payment_id);
    UPDATE finance.transfer_proofs
    SET status = 'verified', verified_by = auth.uid(), verified_at = now()
    WHERE id = p_proof_id;
  ELSE
    UPDATE finance.transfer_proofs
    SET status = 'rejected', verified_by = auth.uid(), verified_at = now()
    WHERE id = p_proof_id;
    UPDATE finance.payments
    SET status = 'failed', failed_at = now()
    WHERE id = v_proof.payment_id AND status <> 'confirmed';
  END IF;

  PERFORM core.audit('TRANSFER_PROOF_REVIEWED', 'finance.transfer_proofs', p_proof_id, NULL,
    jsonb_build_object('payment_id', v_proof.payment_id, 'approved', p_approve));

  RETURN v_proof.payment_id;
END;
$$;

CREATE OR REPLACE FUNCTION finance.confirm_payment(
  p_payment_id uuid,
  p_gateway_ref text DEFAULT NULL,
  p_amount_minor bigint DEFAULT NULL,
  p_currency char(3) DEFAULT NULL,
  p_fx_rate numeric DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_payment finance.payments;
  v_inv finance.invoices;
  v_sinv finance.sponsor_invoices;
  v_app admissions.applications;
  v_offer admissions.offers;
  v_enrol_id uuid;
BEGIN
  IF auth.uid() IS NOT NULL AND NOT finance.is_finance_officer() THEN
    RAISE EXCEPTION 'Only the Finance Officer confirms a payment'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  SELECT * INTO v_payment FROM finance.payments WHERE id = p_payment_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Payment % not found', p_payment_id;
  END IF;

  IF v_payment.status = 'confirmed' THEN
    RETURN v_payment.id;
  END IF;

  IF p_amount_minor IS NOT NULL AND p_amount_minor <> v_payment.amount_minor THEN
    RAISE EXCEPTION 'The charged amount does not match the quoted amount'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_amount_match';
  END IF;

  IF p_currency IS NOT NULL AND upper(p_currency) <> v_payment.currency THEN
    RAISE EXCEPTION 'The charged currency does not match the quoted currency'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_currency_match';
  END IF;

  UPDATE finance.payments
  SET status = 'confirmed',
      gateway_ref = COALESCE(p_gateway_ref, gateway_ref),
      fx_rate_used = COALESCE(p_fx_rate, fx_rate_used),
      confirmed_at = now()
  WHERE id = p_payment_id;

  IF v_payment.invoice_id IS NOT NULL THEN
    SELECT * INTO v_inv FROM finance.invoices WHERE id = v_payment.invoice_id FOR UPDATE;
    UPDATE finance.invoices
    SET amount_paid_minor = LEAST(total_minor, amount_paid_minor + v_payment.amount_minor),
        status = CASE
          WHEN amount_paid_minor + v_payment.amount_minor >= total_minor THEN 'paid'::finance.invoice_status
          ELSE 'part_paid'::finance.invoice_status
        END
    WHERE id = v_inv.id
    RETURNING * INTO v_inv;

    PERFORM finance._on_invoice_paid(v_inv.id);

    -- A confirmed first instalment finalises the enrolment through Group C.
    IF v_inv.instalment_no = 1 AND v_inv.application_id IS NOT NULL THEN
      SELECT id INTO v_enrol_id FROM admissions.enrolments WHERE application_id = v_inv.application_id;
      IF v_enrol_id IS NULL THEN
        SELECT * INTO v_app FROM admissions.applications WHERE id = v_inv.application_id;
        SELECT * INTO v_offer FROM admissions.offers WHERE application_id = v_inv.application_id;
        IF FOUND AND v_app.status = 'admitted' AND v_offer.accepted_at IS NOT NULL THEN
          v_enrol_id := admissions.finalise_enrolment(
            v_inv.application_id, now(), COALESCE(p_gateway_ref, v_payment.gateway_ref), v_payment.quote_id
          );
        END IF;
      END IF;
    END IF;
  END IF;

  IF v_payment.sponsor_invoice_id IS NOT NULL THEN
    SELECT * INTO v_sinv FROM finance.sponsor_invoices
    WHERE id = v_payment.sponsor_invoice_id FOR UPDATE;
    UPDATE finance.sponsor_invoices
    SET amount_paid_minor = LEAST(total_minor, amount_paid_minor + v_payment.amount_minor),
        status = CASE
          WHEN amount_paid_minor + v_payment.amount_minor >= total_minor THEN 'paid'::finance.sponsor_invoice_status
          ELSE 'part_paid'::finance.sponsor_invoice_status
        END,
        paid_at = CASE
          WHEN amount_paid_minor + v_payment.amount_minor >= total_minor THEN now()
          ELSE paid_at
        END
    WHERE id = v_sinv.id
    RETURNING * INTO v_sinv;

    IF v_sinv.status = 'paid' AND v_sinv.sponsor_seat_id IS NOT NULL THEN
      UPDATE admissions.sponsor_seats SET status = 'paid' WHERE id = v_sinv.sponsor_seat_id;
    END IF;
  END IF;

  IF v_payment.payment_link_id IS NOT NULL THEN
    UPDATE finance.payment_links
    SET status = 'used', used_at = now()
    WHERE id = v_payment.payment_link_id;
  END IF;

  PERFORM finance.record_receipt(p_payment_id);
  PERFORM core.audit('PAYMENT_CONFIRMED', 'finance.payments', p_payment_id, NULL,
    jsonb_build_object('amount_minor', v_payment.amount_minor, 'currency', v_payment.currency,
                       'gateway_ref', COALESCE(p_gateway_ref, v_payment.gateway_ref)));

  RETURN p_payment_id;
END;
$$;

CREATE OR REPLACE FUNCTION finance.process_payment_event(
  p_event_id text,
  p_gateway text,
  p_signature_ok boolean,
  p_payload jsonb
)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_reference text;
  v_payment finance.payments;
  v_status text;
BEGIN
  IF auth.uid() IS NOT NULL AND NOT finance.is_finance_officer() THEN
    RAISE EXCEPTION 'Only the gateway or the Finance Officer processes a payment event'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  IF EXISTS (SELECT 1 FROM finance.payment_events WHERE event_id = p_event_id) THEN
    RETURN 'duplicate';
  END IF;

  INSERT INTO finance.payment_events (gateway, event_id, signature_ok, payload, processed_at)
  VALUES (p_gateway, p_event_id, p_signature_ok, finance.safe_event_payload(p_payload), now());

  IF NOT p_signature_ok THEN
    UPDATE finance.payment_events SET outcome = 'rejected_bad_signature' WHERE event_id = p_event_id;
    RETURN 'rejected';
  END IF;

  v_reference := COALESCE(p_payload ->> 'reference', p_payload #>> '{data,reference}');
  v_status := lower(COALESCE(p_payload ->> 'status', p_payload #>> '{data,status}', 'success'));

  SELECT * INTO v_payment FROM finance.payments
  WHERE gateway_ref = v_reference OR id::text = v_reference
  FOR UPDATE;

  IF NOT FOUND THEN
    UPDATE finance.payment_events SET outcome = 'unknown_reference' WHERE event_id = p_event_id;
    RETURN 'unknown_reference';
  END IF;

  IF v_payment.status = 'confirmed' THEN
    UPDATE finance.payment_events SET outcome = 'already_processed' WHERE event_id = p_event_id;
    RETURN 'already_processed';
  END IF;

  IF v_status NOT IN ('success', 'successful', 'confirmed') THEN
    UPDATE finance.payments SET status = 'failed', failed_at = now() WHERE id = v_payment.id;
    UPDATE finance.payment_events SET outcome = 'failed' WHERE event_id = p_event_id;
    RETURN 'failed';
  END IF;

  PERFORM finance.confirm_payment(
    v_payment.id,
    v_reference,
    (p_payload ->> 'amount')::bigint,
    (p_payload ->> 'currency')::char(3),
    (p_payload ->> 'fx_rate')::numeric
  );

  UPDATE finance.payment_events SET outcome = 'confirmed' WHERE event_id = p_event_id;
  RETURN 'confirmed';
END;
$$;

CREATE OR REPLACE FUNCTION finance.paystack_poll(p_reference text DEFAULT NULL)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_payment finance.payments;
BEGIN
  IF auth.uid() IS NOT NULL AND NOT finance.is_finance_officer() THEN
    RAISE EXCEPTION 'Only the gateway or the Finance Officer polls Paystack'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  IF p_reference IS NULL THEN
    RETURN 'polled';
  END IF;

  SELECT * INTO v_payment FROM finance.payments
  WHERE gateway_ref = p_reference AND status IN ('pending', 'awaiting_confirmation')
  FOR UPDATE;

  IF NOT FOUND THEN
    RETURN 'not_found';
  END IF;

  UPDATE finance.payments SET last_polled_at = now(), status = 'awaiting_confirmation' WHERE id = v_payment.id;
  PERFORM finance.confirm_payment(v_payment.id, p_reference, v_payment.amount_minor, v_payment.currency, v_payment.fx_rate_used);
  RETURN 'confirmed';
END;
$$;


-- ============================================================
-- REFUNDS AND CREDITS
-- ============================================================
CREATE OR REPLACE FUNCTION finance.refund_band_pct(
  p_enrolment_id uuid,
  p_level academic.level,
  p_at timestamptz DEFAULT now()
)
RETURNS numeric
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_start date := finance.level_start(p_enrolment_id, p_level);
  v_full numeric := finance.setting_numeric('finance.refund.band.full_before_start_pct', 100);
  v_part numeric := finance.setting_numeric('finance.refund.band.first_two_weeks_pct', 50);
  v_after numeric := finance.setting_numeric('finance.refund.band.after_pct', 0);
  v_window int := finance.setting_int('finance.refund.first_two_weeks_days', 14);
BEGIN
  IF v_start IS NULL THEN
    RETURN 0;
  END IF;
  IF p_at::date < v_start THEN
    RETURN v_full;
  ELSIF p_at::date <= v_start + v_window THEN
    RETURN v_part;
  ELSE
    RETURN v_after;
  END IF;
END;
$$;

CREATE OR REPLACE FUNCTION finance.country_refund_min_pct(p_country_code char(2))
RETURNS numeric
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT COALESCE((
    SELECT cr.refund_min_pct
    FROM finance.consumer_rules cr
    WHERE cr.country_code = p_country_code
    ORDER BY cr.effective_from DESC
    LIMIT 1
  ), 0);
$$;

CREATE OR REPLACE FUNCTION finance.execute_refund(
  p_payment_id uuid,
  p_basis finance.refund_basis,
  p_reason text DEFAULT NULL,
  p_approved_by uuid DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_payment finance.payments;
  v_inv finance.invoices;
  v_enrol_id uuid;
  v_country char(2);
  v_band numeric := 0;
  v_country_min numeric := 0;
  v_applied numeric := 0;
  v_amount bigint;
  v_id uuid;
  v_note_id uuid;
  v_note_no text;
  v_days int := finance.setting_int('finance.refund.execute_working_days', 10);
BEGIN
  IF auth.uid() IS NOT NULL AND NOT finance.is_finance_officer() THEN
    RAISE EXCEPTION 'Only the Finance Officer executes a refund'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  SELECT * INTO v_payment FROM finance.payments WHERE id = p_payment_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Payment % not found', p_payment_id;
  END IF;

  SELECT id INTO v_id FROM finance.refunds WHERE payment_id = p_payment_id LIMIT 1;
  IF v_id IS NOT NULL THEN
    RETURN v_id;
  END IF;

  IF v_payment.invoice_id IS NOT NULL THEN
    SELECT * INTO v_inv FROM finance.invoices WHERE id = v_payment.invoice_id;
    v_enrol_id := v_inv.enrolment_id;
    SELECT a.country_code INTO v_country
    FROM admissions.applications a
    WHERE a.id = COALESCE(v_inv.application_id,
      (SELECT application_id FROM admissions.enrolments WHERE id = v_inv.enrolment_id));
  END IF;

  IF p_basis IN ('postponement', 'consolidation', 'duplicate', 'dispute') THEN
    v_applied := 100;
  ELSE
    v_band := finance.refund_band_pct(v_enrol_id, COALESCE(v_inv.level, 'beginner'));
    v_country_min := finance.country_refund_min_pct(v_country);
    v_applied := GREATEST(v_band, v_country_min);
  END IF;

  v_amount := round(v_payment.amount_minor * v_applied / 100)::bigint;

  INSERT INTO finance.refunds (
    payment_id, basis, band_pct, country_min_pct, applied_pct, amount_minor,
    currency, approved_by, executed_at, due_by, method, reason
  ) VALUES (
    p_payment_id, p_basis, v_band, v_country_min, v_applied, v_amount,
    v_payment.currency, COALESCE(p_approved_by, auth.uid()), now(),
    finance.add_working_days(now(), v_days)::date, v_payment.method::text, p_reason
  ) RETURNING id INTO v_id;

  v_note_no := finance.next_document_number('credit_note', 'CRN', now());
  INSERT INTO finance.credit_notes (
    refund_id, invoice_id, number, fiscal_year, amount_minor, currency, reason
  ) VALUES (
    v_id, v_payment.invoice_id, v_note_no, finance.fiscal_year(now()),
    v_amount, v_payment.currency, COALESCE(p_reason, p_basis::text)
  ) RETURNING id INTO v_note_id;

  UPDATE finance.refunds SET credit_note_id = v_note_id WHERE id = v_id;

  IF v_amount >= v_payment.amount_minor THEN
    UPDATE finance.payments SET status = 'refunded' WHERE id = p_payment_id;
  END IF;

  PERFORM core.audit('REFUND_EXECUTED', 'finance.refunds', v_id, NULL,
    jsonb_build_object('payment_id', p_payment_id, 'basis', p_basis,
                       'applied_pct', v_applied, 'amount_minor', v_amount));

  RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION finance.hold_fee(
  p_payment_id uuid,
  p_kind finance.credit_kind,
  p_expiry_months int DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_payment finance.payments;
  v_months int := COALESCE(p_expiry_months, finance.setting_int('finance.credit.expiry_months', 12));
  v_id uuid;
BEGIN
  IF auth.uid() IS NOT NULL AND NOT finance.is_finance_officer() THEN
    RAISE EXCEPTION 'Only the Finance Officer holds a fee'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  SELECT * INTO v_payment FROM finance.payments WHERE id = p_payment_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Payment % not found', p_payment_id;
  END IF;
  IF v_payment.status <> 'confirmed' THEN
    RAISE EXCEPTION 'Only a confirmed payment can be held as a credit'
      USING ERRCODE = 'check_violation';
  END IF;

  INSERT INTO finance.credits (
    holder_id, kind, amount_minor, currency, expires_on, source_ref, status
  ) VALUES (
    v_payment.payer_id, p_kind, v_payment.amount_minor, v_payment.currency,
    (CURRENT_DATE + make_interval(months => v_months))::date,
    p_payment_id::text, 'issued'
  ) RETURNING id INTO v_id;

  PERFORM core.audit('FEE_HELD', 'finance.credits', v_id, NULL,
    jsonb_build_object('payment_id', p_payment_id, 'kind', p_kind,
                       'amount_minor', v_payment.amount_minor));

  RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION finance.apply_credit(p_invoice_id uuid, p_credit_id uuid)
RETURNS bigint
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_inv finance.invoices;
  v_credit finance.credits;
  v_holder uuid;
  v_available bigint;
  v_outstanding bigint;
  v_apply bigint;
BEGIN
  IF auth.uid() IS NOT NULL AND NOT finance.is_finance_officer() THEN
    RAISE EXCEPTION 'Only the Finance Officer applies a credit'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  SELECT * INTO v_inv FROM finance.invoices WHERE id = p_invoice_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Invoice % not found', p_invoice_id;
  END IF;

  SELECT * INTO v_credit FROM finance.credits WHERE id = p_credit_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Credit % not found', p_credit_id;
  END IF;

  IF v_credit.status <> 'issued' THEN
    RAISE EXCEPTION 'The credit is not available' USING ERRCODE = 'check_violation';
  END IF;
  IF v_credit.expires_on IS NOT NULL AND v_credit.expires_on < CURRENT_DATE THEN
    RAISE EXCEPTION 'The credit has expired' USING ERRCODE = 'check_violation';
  END IF;

  SELECT COALESCE(e.student_id, a.applicant_id) INTO v_holder
  FROM finance.invoices i
  LEFT JOIN admissions.enrolments e ON e.id = i.enrolment_id
  LEFT JOIN admissions.applications a ON a.id = COALESCE(i.application_id, e.application_id)
  WHERE i.id = p_invoice_id;

  IF v_holder IS DISTINCT FROM v_credit.holder_id THEN
    RAISE EXCEPTION 'The credit belongs to another person'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  v_available := v_credit.amount_minor - v_credit.applied_minor;
  v_outstanding := v_inv.total_minor - v_inv.amount_paid_minor;
  v_apply := LEAST(v_available, v_outstanding);

  IF v_apply <= 0 THEN
    RETURN 0;
  END IF;

  UPDATE finance.credits
  SET applied_minor = applied_minor + v_apply,
      status = CASE WHEN applied_minor + v_apply >= amount_minor THEN 'applied'::finance.credit_status
                    ELSE 'issued'::finance.credit_status END,
      applied_invoice_id = p_invoice_id,
      applied_at = now()
  WHERE id = p_credit_id;

  UPDATE finance.invoices
  SET amount_paid_minor = amount_paid_minor + v_apply,
      status = CASE WHEN amount_paid_minor + v_apply >= total_minor THEN 'paid'::finance.invoice_status
                    ELSE 'part_paid'::finance.invoice_status END
  WHERE id = p_invoice_id;

  PERFORM finance._on_invoice_paid(p_invoice_id);

  PERFORM core.audit('CREDIT_APPLIED', 'finance.credits', p_credit_id, NULL,
    jsonb_build_object('invoice_id', p_invoice_id, 'amount_minor', v_apply));

  RETURN v_apply;
END;
$$;

CREATE OR REPLACE FUNCTION finance.apply_credits(p_invoice_id uuid)
RETURNS bigint
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_total bigint := 0;
  v_credit record;
BEGIN
  FOR v_credit IN
    SELECT c.id
    FROM finance.credits c
    JOIN finance.invoices i ON i.id = p_invoice_id
    LEFT JOIN admissions.enrolments e ON e.id = i.enrolment_id
    LEFT JOIN admissions.applications a ON a.id = COALESCE(i.application_id, e.application_id)
    WHERE c.holder_id = COALESCE(e.student_id, a.applicant_id)
      AND c.status = 'issued'
      AND (c.expires_on IS NULL OR c.expires_on >= CURRENT_DATE)
      AND c.amount_minor > c.applied_minor
    ORDER BY c.created_at
  LOOP
    v_total := v_total + finance.apply_credit(p_invoice_id, v_credit.id);
    IF EXISTS (SELECT 1 FROM finance.invoices WHERE id = p_invoice_id AND status = 'paid') THEN
      EXIT;
    END IF;
  END LOOP;
  RETURN v_total;
END;
$$;

CREATE OR REPLACE FUNCTION finance._issue_credit(
  p_holder_id uuid,
  p_kind finance.credit_kind,
  p_amount_minor bigint,
  p_currency char(3) DEFAULT 'NGN',
  p_source_ref text DEFAULT NULL,
  p_expiry_months int DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_months int := COALESCE(p_expiry_months, finance.setting_int('finance.credit.expiry_months', 12));
  v_id uuid;
BEGIN
  INSERT INTO finance.credits (holder_id, kind, amount_minor, currency, expires_on, source_ref, status)
  VALUES (
    p_holder_id, p_kind, p_amount_minor, upper(p_currency),
    (CURRENT_DATE + make_interval(months => v_months))::date, p_source_ref, 'issued'
  ) RETURNING id INTO v_id;

  PERFORM core.audit('CREDIT_ISSUED', 'finance.credits', v_id, NULL,
    jsonb_build_object('holder_id', p_holder_id, 'kind', p_kind,
                       'amount_minor', p_amount_minor, 'source_ref', p_source_ref));

  RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION finance.issue_credit(
  p_holder_id uuid,
  p_kind finance.credit_kind,
  p_amount_minor bigint,
  p_currency char(3) DEFAULT 'NGN',
  p_source_ref text DEFAULT NULL,
  p_expiry_months int DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF auth.uid() IS NOT NULL AND NOT (
    finance.is_finance_officer() OR core.has_role('AcademicDirector')
  ) THEN
    RAISE EXCEPTION 'Only Finance or the Academic Director issues a credit'
      USING ERRCODE = 'insufficient_privilege';
  END IF;
  RETURN finance._issue_credit(p_holder_id, p_kind, p_amount_minor, p_currency, p_source_ref, p_expiry_months);
END;
$$;

-- ============================================================
-- DISPUTES, SETTLEMENT AND RECONCILIATION
-- ============================================================
CREATE OR REPLACE FUNCTION finance.record_dispute(
  p_payment_id uuid,
  p_gateway_ref text,
  p_deadline timestamptz DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_days int := finance.setting_int('finance.dispute.access_days', 7);
  v_id uuid;
BEGIN
  IF auth.uid() IS NOT NULL AND NOT finance.is_finance_officer() THEN
    RAISE EXCEPTION 'Only the Finance Officer records a dispute'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  INSERT INTO finance.disputes (
    payment_id, gateway_ref, deadline, status, access_unchanged_until
  ) VALUES (
    p_payment_id, p_gateway_ref, COALESCE(p_deadline, now() + interval '7 days'),
    'open', now() + make_interval(days => v_days)
  ) RETURNING id INTO v_id;

  UPDATE finance.payments SET status = 'disputed' WHERE id = p_payment_id;

  PERFORM core.audit('DISPUTE_OPENED', 'finance.disputes', v_id, NULL,
    jsonb_build_object('payment_id', p_payment_id, 'gateway_ref', p_gateway_ref));

  RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION finance.resolve_dispute(p_dispute_id uuid, p_outcome text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF auth.uid() IS NOT NULL AND NOT finance.is_finance_officer() THEN
    RAISE EXCEPTION 'Only the Finance Officer resolves a dispute'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  IF p_outcome NOT IN ('won', 'lost', 'closed') THEN
    RAISE EXCEPTION 'Unknown dispute outcome %', p_outcome;
  END IF;

  UPDATE finance.disputes
  SET status = p_outcome::finance.dispute_status,
      outcome = p_outcome,
      resolved_at = now()
  WHERE id = p_dispute_id;

  PERFORM core.audit('DISPUTE_RESOLVED', 'finance.disputes', p_dispute_id, NULL,
    jsonb_build_object('outcome', p_outcome));
END;
$$;

CREATE OR REPLACE FUNCTION finance.job_apply_dispute_restrictions()
RETURNS int
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_count int := 0;
  v_row record;
BEGIN
  IF auth.uid() IS NOT NULL AND NOT finance.is_finance_officer() THEN
    RAISE EXCEPTION 'Only the Finance Officer applies dispute restrictions'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  FOR v_row IN
    SELECT d.id, p.invoice_id
    FROM finance.disputes d
    JOIN finance.payments p ON p.id = d.payment_id
    WHERE d.status = 'lost'
      AND d.access_unchanged_until <= now()
  LOOP
    UPDATE academic.student_level_progress slp
    SET access = 'restricted', updated_at = now()
    FROM finance.invoices i
    JOIN admissions.enrolments e ON e.id = i.enrolment_id
    WHERE i.id = v_row.invoice_id
      AND slp.student_id = e.student_id
      AND slp.programme_id = e.programme_id
      AND slp.level = i.level
      AND slp.access <> 'restricted';
    v_count := v_count + 1;
  END LOOP;
  RETURN v_count;
END;
$$;

CREATE OR REPLACE FUNCTION finance.reconcile_settlement(p_settlement_id uuid)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_settlement finance.settlements;
  v_id uuid;
BEGIN
  IF auth.uid() IS NOT NULL AND NOT finance.is_finance_officer() THEN
    RAISE EXCEPTION 'Only the Finance Officer reconciles a settlement'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  SELECT * INTO v_settlement FROM finance.settlements WHERE id = p_settlement_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Settlement % not found', p_settlement_id;
  END IF;

  IF v_settlement.expected_minor <> v_settlement.settled_minor THEN
    INSERT INTO finance.reconciliation_items (
      settlement_id, mismatch_type, expected_minor, actual_minor, owner_id, status
    ) VALUES (
      p_settlement_id, 'settlement_total', v_settlement.expected_minor,
      v_settlement.settled_minor, auth.uid(), 'open'
    ) RETURNING id INTO v_id;

    PERFORM core.audit('RECONCILIATION_CASE', 'finance.reconciliation_items', v_id, NULL,
      jsonb_build_object('settlement_id', p_settlement_id,
                         'expected_minor', v_settlement.expected_minor,
                         'actual_minor', v_settlement.settled_minor));
  END IF;

  RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION finance.daily_reconcile()
RETURNS int
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_count int := 0;
  v_row record;
BEGIN
  IF auth.uid() IS NOT NULL AND NOT finance.is_finance_officer() THEN
    RAISE EXCEPTION 'Only the Finance Officer runs reconciliation'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  FOR v_row IN
    SELECT s.id
    FROM finance.settlements s
    WHERE NOT EXISTS (
      SELECT 1 FROM finance.reconciliation_items ri WHERE ri.settlement_id = s.id
    )
  LOOP
    IF finance.reconcile_settlement(v_row.id) IS NOT NULL THEN
      v_count := v_count + 1;
    END IF;
  END LOOP;
  RETURN v_count;
END;
$$;

-- ============================================================
-- TIME JOBS: REMINDERS, RESTRICTION, EXPIRY
-- ============================================================
CREATE OR REPLACE FUNCTION finance.job_deadline_reminders()
RETURNS int
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_count int := 0;
  v_days jsonb := finance.setting_json('finance.deadline.reminder_days', '[7,3,1]'::jsonb);
  v_row record;
  v_d int;
BEGIN
  IF auth.uid() IS NOT NULL AND NOT finance.is_finance_officer() THEN
    RAISE EXCEPTION 'Only the Finance Officer runs the reminder job'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  FOR v_row IN
    SELECT i.id, i.due_on, i.total_minor, i.currency,
           COALESCE(e.student_id, a.applicant_id) AS person_id
    FROM finance.invoices i
    LEFT JOIN admissions.enrolments e ON e.id = i.enrolment_id
    LEFT JOIN admissions.applications a ON a.id = COALESCE(i.application_id, e.application_id)
    WHERE i.status IN ('issued', 'part_paid')
      AND i.due_on > CURRENT_DATE
  LOOP
    FOR v_d IN SELECT value::int FROM jsonb_array_elements_text(v_days) AS value LOOP
      IF v_row.due_on - CURRENT_DATE = v_d THEN
        INSERT INTO platform.outbox (event_type, payload, idempotency_key)
        VALUES (
          'finance.deadline.reminder',
          jsonb_build_object('invoice_id', v_row.id, 'person_id', v_row.person_id,
                             'days_before', v_d, 'amount_minor', v_row.total_minor,
                             'currency', v_row.currency),
          'deadline-reminder:' || v_row.id || ':' || v_d
        )
        ON CONFLICT (idempotency_key) WHERE idempotency_key IS NOT NULL DO NOTHING;
        v_count := v_count + 1;
      END IF;
    END LOOP;
  END LOOP;
  RETURN v_count;
END;
$$;

CREATE OR REPLACE FUNCTION finance.job_deadline_restrict()
RETURNS int
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_count int := 0;
  v_days int := finance.setting_int('finance.deadline.restrict_after_days', 3);
  v_row record;
BEGIN
  IF auth.uid() IS NOT NULL AND NOT finance.is_finance_officer() THEN
    RAISE EXCEPTION 'Only the Finance Officer runs the restriction job'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  FOR v_row IN
    SELECT i.id, i.level, i.enrolment_id
    FROM finance.invoices i
    WHERE i.status IN ('issued', 'part_paid')
      AND i.due_on + v_days < CURRENT_DATE
      AND NOT EXISTS (
        SELECT 1 FROM finance.payments p
        WHERE p.invoice_id = i.id AND p.status = 'awaiting_confirmation'
      )
      AND i.enrolment_id IS NOT NULL
  LOOP
    UPDATE academic.student_level_progress slp
    SET access = 'restricted', updated_at = now()
    FROM admissions.enrolments e
    WHERE e.id = v_row.enrolment_id
      AND slp.student_id = e.student_id
      AND slp.programme_id = e.programme_id
      AND slp.level = v_row.level
      AND slp.access IN ('fee_cleared', 'full');

    INSERT INTO platform.outbox (event_type, payload, idempotency_key)
    VALUES (
      'finance.deadline.restricted',
      jsonb_build_object('invoice_id', v_row.id, 'enrolment_id', v_row.enrolment_id,
                         'level', v_row.level),
      'deadline-restricted:' || v_row.id
    )
    ON CONFLICT (idempotency_key) WHERE idempotency_key IS NOT NULL DO NOTHING;

    v_count := v_count + 1;
  END LOOP;
  RETURN v_count;
END;
$$;

CREATE OR REPLACE FUNCTION finance.job_credit_expiry()
RETURNS int
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_count int;
BEGIN
  IF auth.uid() IS NOT NULL AND NOT finance.is_finance_officer() THEN
    RAISE EXCEPTION 'Only the Finance Officer runs the credit expiry job'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  UPDATE finance.credits
  SET status = 'expired'
  WHERE status = 'issued' AND expires_on IS NOT NULL AND expires_on < CURRENT_DATE;
  GET DIAGNOSTICS v_count = ROW_COUNT;
  RETURN v_count;
END;
$$;

CREATE OR REPLACE FUNCTION finance.job_promo_expiry()
RETURNS int
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_count int;
BEGIN
  IF auth.uid() IS NOT NULL AND NOT finance.is_finance_officer() THEN
    RAISE EXCEPTION 'Only the Finance Officer runs the promotion expiry job'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  UPDATE finance.promo_codes
  SET active = false
  WHERE active AND expires_on IS NOT NULL AND expires_on < CURRENT_DATE;
  GET DIAGNOSTICS v_count = ROW_COUNT;
  RETURN v_count;
END;
$$;


-- ============================================================
-- SCHOLARSHIPS
-- ============================================================
CREATE OR REPLACE FUNCTION finance.submit_scholarship_application(
  p_person_id uuid,
  p_catalogue_id uuid,
  p_application_id uuid DEFAULT NULL,
  p_documents jsonb DEFAULT '[]'::jsonb,
  p_eligibility jsonb DEFAULT '{}'::jsonb
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_id uuid;
  v_status finance.scholarship_status := 'submitted';
BEGIN
  IF auth.uid() IS NOT NULL AND auth.uid() <> p_person_id
     AND NOT core.has_role('AdmissionOfficer') THEN
    RAISE EXCEPTION 'A scholarship application is filed for yourself or by Admissions'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  INSERT INTO finance.scholarship_applications (
    catalogue_id, person_id, application_id, status, documents, eligibility, submitted_at
  ) VALUES (
    p_catalogue_id, p_person_id, p_application_id, v_status, p_documents, p_eligibility, now()
  )
  ON CONFLICT (catalogue_id, person_id, COALESCE(application_id, '00000000-0000-0000-0000-000000000000'::uuid))
  DO UPDATE SET documents = EXCLUDED.documents, eligibility = EXCLUDED.eligibility,
                submitted_at = now(), status = 'submitted'
  RETURNING id INTO v_id;

  PERFORM core.audit('SCHOLARSHIP_SUBMITTED', 'finance.scholarship_applications', v_id, NULL,
    jsonb_build_object('person_id', p_person_id, 'catalogue_id', p_catalogue_id));

  RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION finance.review_scholarship_application(
  p_application_id uuid,
  p_stage text,
  p_decision text,
  p_notes text DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_id uuid;
  v_status finance.scholarship_status;
BEGIN
  IF p_stage NOT IN ('admission', 'finance', 'committee') THEN
    RAISE EXCEPTION 'Unknown scholarship review stage %', p_stage;
  END IF;

  IF auth.uid() IS NOT NULL THEN
    IF p_stage = 'admission' AND NOT (core.has_role('AdmissionOfficer') OR core.has_role('SystemAdmin')) THEN
      RAISE EXCEPTION 'Only Admissions receives scholarship applications'
        USING ERRCODE = 'insufficient_privilege';
    ELSIF p_stage = 'finance' AND NOT finance.is_finance_officer() THEN
      RAISE EXCEPTION 'Only Finance reviews scholarship feasibility'
        USING ERRCODE = 'insufficient_privilege';
    ELSIF p_stage = 'committee' AND NOT (
      finance.is_finance_officer() OR core.has_role('ProgrammeLead') OR core.has_role('AdmissionOfficer')
    ) THEN
      RAISE EXCEPTION 'Only the Scholarship Committee decides'
        USING ERRCODE = 'insufficient_privilege';
    END IF;
  END IF;

  INSERT INTO finance.scholarship_reviews (application_id, reviewer_id, stage, decision, notes)
  VALUES (p_application_id, auth.uid(), p_stage, p_decision, p_notes)
  RETURNING id INTO v_id;

  v_status := CASE p_stage
    WHEN 'admission' THEN 'admission_review'
    WHEN 'finance' THEN 'finance_review'
    ELSE 'committee_review'
  END;
  UPDATE finance.scholarship_applications
  SET status = v_status
  WHERE id = p_application_id;

  RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION finance.decide_scholarship(
  p_application_id uuid,
  p_amount_minor bigint,
  p_level academic.level DEFAULT NULL,
  p_approved_by uuid DEFAULT NULL,
  p_decision text DEFAULT 'award'
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_app finance.scholarship_applications;
  v_person uuid;
  v_programme uuid;
  v_intake uuid;
  v_threshold bigint := finance.setting_int('finance.scholarship.award_approval_minor', 7500000);
  v_id uuid;
  v_approver uuid := COALESCE(p_approved_by, auth.uid());
BEGIN
  SELECT * INTO v_app FROM finance.scholarship_applications WHERE id = p_application_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Scholarship application % not found', p_application_id;
  END IF;

  IF p_decision = 'reject' THEN
    UPDATE finance.scholarship_applications SET status = 'rejected', decided_at = now()
    WHERE id = p_application_id;
    RETURN NULL;
  END IF;

  IF auth.uid() IS NOT NULL AND NOT (
    finance.is_finance_officer() OR core.has_role('ProgrammeLead') OR core.has_role('AdmissionOfficer')
    OR core.has_role('AcademicDirector')
  ) THEN
    RAISE EXCEPTION 'Only the Scholarship Committee awards a scholarship'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  IF p_amount_minor > v_threshold
     AND NOT COALESCE(admissions.user_has_role(v_approver, 'AcademicDirector'), false) THEN
    RAISE EXCEPTION 'An award over the threshold needs the Academic Director'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_award_approval';
  END IF;

  IF v_app.application_id IS NOT NULL THEN
    SELECT a.applicant_id, c.programme_id, r.intake_id
    INTO v_person, v_programme, v_intake
    FROM admissions.applications a
    JOIN academic.level_runs r ON r.id = a.level_run_id
    JOIN academic.cohorts c ON c.id = r.cohort_id
    WHERE a.id = v_app.application_id;
  ELSE
    v_person := v_app.person_id;
  END IF;

  INSERT INTO finance.awards (
    application_id, person_id, programme_id, intake_id, level, amount_minor,
    status, approved_by
  ) VALUES (
    p_application_id, COALESCE(v_person, v_app.person_id), v_programme, v_intake,
    p_level, p_amount_minor, 'pending_ratification', v_approver
  )
  ON CONFLICT (application_id) DO UPDATE
    SET amount_minor = EXCLUDED.amount_minor, level = EXCLUDED.level,
        status = 'pending_ratification', approved_by = EXCLUDED.approved_by
  RETURNING id INTO v_id;

  UPDATE finance.scholarship_applications
  SET status = 'decided', decided_at = now()
  WHERE id = p_application_id;

  PERFORM core.audit('SCHOLARSHIP_AWARDED', 'finance.awards', v_id, NULL,
    jsonb_build_object('application_id', p_application_id, 'amount_minor', p_amount_minor));

  RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION finance.ratify_scholarship_batch(p_intake_id uuid)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_batch_id uuid;
  v_total bigint;
  v_revenue bigint;
  v_cap_pct numeric := finance.setting_numeric('finance.scholarship.intake_cap_pct', 10);
  v_cap_minor bigint;
BEGIN
  IF auth.uid() IS NOT NULL AND NOT core.has_role('AcademicDirector') THEN
    RAISE EXCEPTION 'Only the Academic Director ratifies scholarship batches'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  SELECT COALESCE(SUM(a.amount_minor), 0) INTO v_total
  FROM finance.awards a
  WHERE a.intake_id = p_intake_id AND a.status = 'pending_ratification';

  SELECT COALESCE(SUM(i.amount_paid_minor), 0) INTO v_revenue
  FROM finance.invoices i
  JOIN admissions.enrolments e ON e.id = i.enrolment_id
  JOIN academic.level_runs r ON r.id = e.level_run_id
  WHERE r.intake_id = p_intake_id;

  v_cap_minor := round(v_revenue * v_cap_pct / 100)::bigint;
  IF v_cap_minor > 0 AND v_total > v_cap_minor THEN
    RAISE EXCEPTION 'Scholarship awards exceed % percent of intake fee revenue', v_cap_pct
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_scholarship_cap';
  END IF;

  INSERT INTO finance.scholarship_batches (intake_id, status, total_awarded_minor, ratified_by, ratified_at)
  VALUES (p_intake_id, 'ratified', v_total, auth.uid(), now())
  ON CONFLICT (intake_id) DO UPDATE
    SET status = 'ratified', total_awarded_minor = EXCLUDED.total_awarded_minor,
        ratified_by = EXCLUDED.ratified_by, ratified_at = EXCLUDED.ratified_at
  RETURNING id INTO v_batch_id;

  UPDATE finance.awards
  SET batch_id = v_batch_id, status = 'ratified', ratified_by = auth.uid()
  WHERE intake_id = p_intake_id AND status = 'pending_ratification';

  PERFORM core.audit('SCHOLARSHIP_BATCH_RATIFIED', 'finance.scholarship_batches', v_batch_id, NULL,
    jsonb_build_object('intake_id', p_intake_id, 'total_minor', v_total));

  RETURN v_batch_id;
END;
$$;

CREATE OR REPLACE FUNCTION finance.renew_scholarships(p_intake_id uuid)
RETURNS int
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_count int := 0;
  v_row record;
BEGIN
  IF auth.uid() IS NOT NULL AND NOT core.has_role('AcademicDirector') THEN
    RAISE EXCEPTION 'Only the Academic Director renews scholarships'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  FOR v_row IN
    SELECT a.id, a.person_id, a.programme_id, a.level, a.amount_minor, a.currency
    FROM finance.awards a
    WHERE a.intake_id <> p_intake_id
      AND a.status = 'ratified'
      AND EXISTS (
        SELECT 1 FROM assessment.level_results lr
        JOIN academic.student_level_progress slp
          ON slp.student_id = lr.student_id AND slp.level_run_id = lr.level_run_id
        WHERE lr.student_id = a.person_id AND lr.result = 'passed'
          AND slp.level = a.level
      )
      AND NOT EXISTS (
        SELECT 1 FROM finance.awards n
        WHERE n.person_id = a.person_id AND n.intake_id = p_intake_id
      )
  LOOP
    INSERT INTO finance.awards (
      application_id, person_id, programme_id, intake_id, level, amount_minor,
      currency, status, approved_by
    )
    SELECT a.application_id, v_row.person_id, v_row.programme_id, p_intake_id,
           CASE v_row.level WHEN 'beginner' THEN 'intermediate'::academic.level
                            WHEN 'intermediate' THEN 'advanced'::academic.level
                            ELSE v_row.level END,
           v_row.amount_minor, v_row.currency, 'pending_ratification', auth.uid()
    FROM finance.awards a
    WHERE a.id = v_row.id
    ON CONFLICT (application_id) DO NOTHING;
    v_count := v_count + 1;
  END LOOP;
  RETURN v_count;
END;
$$;

-- ============================================================
-- PROMOTIONS AND GROUP RATES
-- ============================================================
CREATE OR REPLACE FUNCTION finance.create_promo_code(
  p_code text,
  p_kind finance.promo_kind,
  p_percent numeric DEFAULT NULL,
  p_amount_minor bigint DEFAULT NULL,
  p_scope_type finance.fee_scope DEFAULT 'academy',
  p_scope_id uuid DEFAULT NULL,
  p_expires_on date DEFAULT NULL,
  p_use_limit int DEFAULT NULL,
  p_approved_by uuid DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_threshold numeric := finance.setting_numeric('finance.promotion.approval_pct', 20);
  v_id uuid;
BEGIN
  IF auth.uid() IS NOT NULL AND NOT finance.is_finance_officer() THEN
    RAISE EXCEPTION 'Only the Finance Officer creates promotions'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  IF p_kind = 'percent' AND p_percent > v_threshold
     AND NOT COALESCE(admissions.user_has_role(p_approved_by, 'AcademicDirector'), false) THEN
    RAISE EXCEPTION 'A promotion over % percent needs the Academic Director', v_threshold
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_promo_approval';
  END IF;

  INSERT INTO finance.promo_codes (
    code, kind, percent, amount_minor, scope_type, scope_id, expires_on,
    use_limit, created_by, approved_by, active
  ) VALUES (
    upper(p_code), p_kind, p_percent, p_amount_minor, p_scope_type, p_scope_id,
    p_expires_on, p_use_limit, auth.uid(), p_approved_by, true
  ) RETURNING id INTO v_id;

  PERFORM core.audit('PROMO_CREATED', 'finance.promo_codes', v_id, NULL,
    jsonb_build_object('code', upper(p_code), 'kind', p_kind,
                       'percent', p_percent, 'amount_minor', p_amount_minor));

  RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION finance.activate_promo_code(p_code text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_promo finance.promo_codes;
  v_threshold numeric := finance.setting_numeric('finance.promotion.approval_pct', 20);
BEGIN
  IF auth.uid() IS NOT NULL AND NOT finance.is_finance_officer() THEN
    RAISE EXCEPTION 'Only the Finance Officer activates a promotion'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  SELECT * INTO v_promo FROM finance.promo_codes WHERE code = upper(p_code);
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Promotion % not found', p_code;
  END IF;

  IF v_promo.kind = 'percent' AND v_promo.percent > v_threshold
     AND NOT COALESCE(admissions.user_has_role(v_promo.approved_by, 'AcademicDirector'), false) THEN
    RAISE EXCEPTION 'A promotion over % percent cannot be activated without the Academic Director', v_threshold
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_promo_approval';
  END IF;

  UPDATE finance.promo_codes SET active = true WHERE id = v_promo.id;
  PERFORM core.audit('PROMO_ACTIVATED', 'finance.promo_codes', v_promo.id, NULL, NULL);
END;
$$;

CREATE OR REPLACE FUNCTION finance.group_rate_pct(p_seats int)
RETURNS numeric
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT CASE
    WHEN p_seats >= finance.setting_int('finance.group.rate_10_min', 10)
      THEN finance.setting_numeric('finance.group.rate_10_plus_pct', 10)
    WHEN p_seats >= finance.setting_int('finance.group.rate_5_min', 5)
      THEN finance.setting_numeric('finance.group.rate_5_9_pct', 5)
    ELSE 0
  END;
$$;

CREATE OR REPLACE FUNCTION finance.create_sponsor_invoice(
  p_sponsor_seat_id uuid,
  p_level academic.level DEFAULT 'beginner',
  p_currency char(3) DEFAULT 'NGN'
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_seat admissions.sponsor_seats;
  v_family uuid;
  v_domain uuid;
  v_programme uuid;
  v_fee uuid;
  v_unit bigint;
  v_pct numeric;
  v_total bigint;
  v_number text;
  v_id uuid;
BEGIN
  IF auth.uid() IS NOT NULL AND NOT finance.is_finance_officer() THEN
    RAISE EXCEPTION 'Only the Finance Officer issues a sponsor invoice'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  SELECT * INTO v_seat FROM admissions.sponsor_seats WHERE id = p_sponsor_seat_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Sponsor seat % not found', p_sponsor_seat_id;
  END IF;

  SELECT f.domain_id, p.id INTO v_domain, v_programme
  FROM org.programme_families f
  JOIN org.programmes p ON p.family_id = f.id
  WHERE f.id = v_seat.family_id;

  v_fee := finance.fee_line_for(p_level, upper(p_currency), v_seat.family_id, v_domain, v_seat.intake_id, v_programme);
  IF v_fee IS NULL THEN
    RAISE EXCEPTION 'No fee line is set for the sponsor block'
      USING ERRCODE = 'no_data_found';
  END IF;
  SELECT amount_minor INTO v_unit FROM finance.fee_lines WHERE id = v_fee;

  v_pct := finance.group_rate_pct(v_seat.seats);
  v_total := round(v_unit * v_seat.seats * (100 - v_pct) / 100)::bigint;
  v_number := finance.next_document_number('sponsor_invoice', 'SINV', now());

  INSERT INTO finance.sponsor_invoices (
    sponsor_id, sponsor_seat_id, intake_id, seats, unit_amount_minor,
    group_rate_pct, total_minor, currency, status, number, fiscal_year,
    issued_at, due_on, created_by
  ) VALUES (
    v_seat.sponsor_id, p_sponsor_seat_id, v_seat.intake_id, v_seat.seats, v_unit,
    v_pct, v_total, upper(p_currency), 'issued', v_number, finance.fiscal_year(now()),
    now(), CURRENT_DATE + 14, auth.uid()
  ) RETURNING id INTO v_id;

  UPDATE admissions.sponsor_seats
  SET invoice_ref = v_number
  WHERE id = p_sponsor_seat_id;

  PERFORM core.audit('SPONSOR_INVOICE_ISSUED', 'finance.sponsor_invoices', v_id, NULL,
    jsonb_build_object('sponsor_seat_id', p_sponsor_seat_id, 'seats', v_seat.seats,
                       'group_rate_pct', v_pct, 'total_minor', v_total));

  RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION finance.create_payment_link(
  p_sponsor_invoice_id uuid,
  p_expiry_hours int DEFAULT 72
)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_inv finance.sponsor_invoices;
  v_token text := encode(extensions.gen_random_bytes(24), 'hex');
BEGIN
  IF auth.uid() IS NOT NULL AND NOT finance.is_finance_officer() THEN
    RAISE EXCEPTION 'Only the Finance Officer creates a payment link'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  SELECT * INTO v_inv FROM finance.sponsor_invoices WHERE id = p_sponsor_invoice_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Sponsor invoice % not found', p_sponsor_invoice_id;
  END IF;

  INSERT INTO finance.payment_links (
    token, sponsor_invoice_id, amount_minor, currency, expires_at, created_by
  ) VALUES (
    v_token, p_sponsor_invoice_id, v_inv.total_minor, v_inv.currency,
    now() + make_interval(hours => p_expiry_hours), auth.uid()
  );

  RETURN v_token;
END;
$$;

CREATE OR REPLACE FUNCTION finance.checkout_payment_link(p_token text)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_link finance.payment_links;
  v_id uuid;
BEGIN
  SELECT * INTO v_link FROM finance.payment_links WHERE token = p_token FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Payment link not found' USING ERRCODE = 'no_data_found';
  END IF;
  IF v_link.status <> 'active' OR v_link.expires_at < now() THEN
    RAISE EXCEPTION 'Payment link is no longer active' USING ERRCODE = 'check_violation';
  END IF;

  SELECT id INTO v_id FROM finance.payments WHERE idempotency_key = 'link:' || p_token;
  IF v_id IS NOT NULL THEN
    RETURN v_id;
  END IF;

  INSERT INTO finance.payments (
    invoice_id, sponsor_invoice_id, payment_link_id, payer_id, gateway, gateway_ref,
    amount_minor, currency, status, method, idempotency_key
  ) VALUES (
    v_link.invoice_id, v_link.sponsor_invoice_id, v_link.id, auth.uid(),
    finance.setting_text('finance.payment.gateway', 'paystack'), gen_random_uuid()::text,
    v_link.amount_minor, v_link.currency, 'pending', 'payment_link', 'link:' || p_token
  ) RETURNING id INTO v_id;

  PERFORM core.audit('PAYMENT_LINK_CHECKOUT', 'finance.payments', v_id, NULL,
    jsonb_build_object('payment_link_id', v_link.id, 'amount_minor', v_link.amount_minor,
                       'currency', v_link.currency));

  RETURN v_id;
END;
$$;

-- ============================================================
-- COST REGISTER, RATE CARD AND RUN COSTS
-- ============================================================
CREATE OR REPLACE FUNCTION finance.rate_amount(p_item text)
RETURNS bigint
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT COALESCE((
    SELECT rc.amount_minor FROM finance.rate_card rc
    WHERE rc.item = p_item AND rc.valid_from <= now()
    ORDER BY rc.valid_from DESC
    LIMIT 1
  ), 0);
$$;

CREATE OR REPLACE FUNCTION finance.rate_for(
  p_role text,
  p_students int DEFAULT 0,
  p_sections int DEFAULT 1,
  p_light boolean DEFAULT false,
  p_premium_pct numeric DEFAULT 0
)
RETURNS bigint
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_light_max int := finance.setting_int('finance.light_mode_max_students', 8);
  v_cap numeric := finance.setting_numeric('finance.scarcity_premium_cap_pct', 50);
  v_fixed bigint;
  v_premium bigint;
  v_base bigint;
  v_per bigint;
BEGIN
  IF p_role = 'instructor' THEN
    v_fixed := CASE WHEN p_light OR p_students < v_light_max
                    THEN finance.rate_amount('instructor_light')
                    ELSE finance.rate_amount('instructor_base') END;
    v_premium := round(v_fixed * LEAST(GREATEST(p_premium_pct, 0), v_cap) / 100)::bigint;
    v_per := finance.rate_amount('instructor_per_student');
    RETURN v_fixed + v_premium + v_per * GREATEST(p_students, 0);

  ELSIF p_role = 'mentor' THEN
    v_base := finance.rate_amount('mentor_base');
    v_per := finance.rate_amount('mentor_per_student');
    v_premium := round(v_base * LEAST(GREATEST(p_premium_pct, 0), v_cap) / 100)::bigint;
    RETURN (v_base + v_premium + v_per * GREATEST(p_students, 0)) * GREATEST(p_sections, 1);

  ELSIF p_role IN ('marker', 'project_marking') THEN
    RETURN finance.rate_amount('project_marking') * GREATEST(p_students, 0);

  ELSIF p_role IN ('moderator', 'associate_moderator') THEN
    RETURN finance.rate_amount('associate_moderator') * GREATEST(p_students, 0);

  ELSIF p_role = 'build_fee' THEN
    RETURN finance.rate_amount('build_fee');

  ELSE
    RAISE EXCEPTION 'Unknown rate card role %', p_role;
  END IF;
END;
$$;

CREATE OR REPLACE FUNCTION finance.compute_run_cost(p_run_id uuid)
RETURNS bigint
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_students int;
  v_total bigint := 0;
  v_row record;
  v_amount bigint;
  v_section_students int;
  v_premium numeric;
BEGIN
  IF auth.uid() IS NOT NULL AND NOT (
    finance.is_finance_officer() OR core.has_role('AcademicDirector')
  ) THEN
    RAISE EXCEPTION 'Only Finance or the Academic Director computes a run cost'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  SELECT COUNT(*) INTO v_students
  FROM academic.student_level_progress
  WHERE level_run_id = p_run_id AND access IN ('fee_cleared', 'full');

  -- approved: recomputing a run cost replaces the previous computation
  DELETE FROM finance.run_costs WHERE level_run_id = p_run_id;

  FOR v_row IN
    SELECT a.user_id, a.role::text AS role, a.course_id,
           COUNT(DISTINCT a.section_id) AS sections,
           MAX(a.premium_pct) AS premium_pct
    FROM delivery.assignments a
    WHERE a.level_run_id = p_run_id
      AND a.status IN ('accepted', 'confirmed')
    GROUP BY a.user_id, a.role, a.course_id
  LOOP
    IF v_row.role = 'instructor' THEN
      v_amount := finance.rate_for('instructor', v_students, v_row.sections::int, v_students < 8, v_row.premium_pct);
      v_total := v_total + v_amount;
      INSERT INTO finance.run_costs (level_run_id, user_id, role, item, amount_minor, detail)
      VALUES (p_run_id, v_row.user_id, 'instructor', 'course_delivery', v_amount,
              jsonb_build_object('course_id', v_row.course_id, 'students', v_students,
                                 'sections', v_row.sections, 'premium_pct', v_row.premium_pct));
    ELSIF v_row.role = 'mentor' THEN
      SELECT COUNT(*) INTO v_section_students
      FROM academic.student_level_progress slp
      JOIN delivery.assignments a ON a.section_id = slp.section_id
      WHERE a.level_run_id = p_run_id AND a.user_id = v_row.user_id
        AND slp.access IN ('fee_cleared', 'full');
      v_amount := finance.rate_for('mentor', v_section_students, 1, false, v_row.premium_pct);
      v_total := v_total + v_amount;
      INSERT INTO finance.run_costs (level_run_id, user_id, role, item, amount_minor, detail)
      VALUES (p_run_id, v_row.user_id, 'mentor', 'section_mentoring', v_amount,
              jsonb_build_object('course_id', v_row.course_id, 'students', v_section_students));
    END IF;
  END LOOP;

  FOR v_row IN
    SELECT a.user_id, COUNT(*) AS projects
    FROM delivery.assignments a
    WHERE a.level_run_id = p_run_id AND a.role = 'marker'
      AND a.status IN ('accepted', 'confirmed')
    GROUP BY a.user_id
  LOOP
    v_amount := finance.rate_for('marker', v_row.projects::int);
    v_total := v_total + v_amount;
    INSERT INTO finance.run_costs (level_run_id, user_id, role, item, amount_minor, detail)
    VALUES (p_run_id, v_row.user_id, 'marker', 'project_marking', v_amount,
            jsonb_build_object('projects', v_row.projects));
  END LOOP;

  FOR v_row IN
    SELECT ma.moderator_id AS user_id, COUNT(ms.id) AS remarks
    FROM assessment.moderator_assignments ma
    LEFT JOIN assessment.moderation_samples ms
      ON ms.level_run_id = ma.level_run_id AND ms.section_id = ma.section_id
    WHERE ma.level_run_id = p_run_id
    GROUP BY ma.moderator_id
  LOOP
    v_amount := finance.rate_for('moderator', v_row.remarks::int);
    v_total := v_total + v_amount;
    INSERT INTO finance.run_costs (level_run_id, user_id, role, item, amount_minor, detail)
    VALUES (p_run_id, v_row.user_id, 'moderator', 'blind_remark', v_amount,
            jsonb_build_object('remarks', v_row.remarks));
  END LOOP;

  RETURN v_total;
END;
$$;

-- ============================================================
-- PAYOUTS: MAKER-CHECKER AND GATE L4
-- ============================================================
CREATE OR REPLACE FUNCTION finance.build_payout_batch(p_run_id uuid)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_existing uuid;
  v_total bigint;
  v_batch uuid;
  v_row record;
  v_line uuid;
  v_statement_no text;
BEGIN
  IF auth.uid() IS NOT NULL AND NOT finance.is_finance_officer() THEN
    RAISE EXCEPTION 'Only the Finance Officer prepares a payout batch'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  SELECT id INTO v_existing FROM finance.payout_batches WHERE level_run_id = p_run_id;
  IF v_existing IS NOT NULL THEN
    RETURN v_existing;
  END IF;

  IF finance.setting_bool('finance.payout.require_final_results', true)
     AND NOT EXISTS (
       SELECT 1 FROM assessment.level_results
       WHERE level_run_id = p_run_id AND final_at IS NOT NULL
     ) THEN
    RAISE EXCEPTION 'A payout batch is prepared only after the final result date'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_final_results';
  END IF;

  v_total := finance.compute_run_cost(p_run_id);

  INSERT INTO finance.payout_batches (
    level_run_id, status, prepared_by, prepared_at, total_minor
  ) VALUES (
    p_run_id, 'prepared', auth.uid(), now(), v_total
  ) RETURNING id INTO v_batch;

  FOR v_row IN
    SELECT user_id, role, SUM(amount_minor) AS amount_minor, jsonb_agg(detail) AS basis
    FROM finance.run_costs
    WHERE level_run_id = p_run_id AND user_id IS NOT NULL
    GROUP BY user_id, role
  LOOP
    INSERT INTO finance.payout_lines (batch_id, user_id, role, amount_minor, basis)
    VALUES (v_batch, v_row.user_id, v_row.role, v_row.amount_minor, v_row.basis)
    RETURNING id INTO v_line;

    v_statement_no := finance.next_document_number('statement', 'PAY', now());
    INSERT INTO finance.payout_statements (
      batch_id, line_id, user_id, number, fiscal_year, content
    ) VALUES (
      v_batch, v_line, v_row.user_id, v_statement_no, finance.fiscal_year(now()),
      jsonb_build_object('role', v_row.role, 'amount_minor', v_row.amount_minor)
    );
  END LOOP;

  PERFORM core.audit('PAYOUT_BATCH_PREPARED', 'finance.payout_batches', v_batch, NULL,
    jsonb_build_object('run_id', p_run_id, 'total_minor', v_total));

  RETURN v_batch;
END;
$$;

CREATE OR REPLACE FUNCTION finance.approve_payout_batch(p_batch_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_batch finance.payout_batches;
  v_lines int;
  v_statements int;
BEGIN
  IF auth.uid() IS NOT NULL AND NOT core.has_role('AcademicDirector') THEN
    RAISE EXCEPTION 'Only the Academic Director approves a payout batch'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  SELECT * INTO v_batch FROM finance.payout_batches WHERE id = p_batch_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Payout batch % not found', p_batch_id;
  END IF;

  IF v_batch.prepared_by = auth.uid() THEN
    RAISE EXCEPTION 'The same person cannot prepare and approve a payout batch'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_payout_maker_checker';
  END IF;

  IF NOT platform.gate_status('L4') THEN
    RAISE EXCEPTION 'No payout batch can be approved before Gate L4 passes'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_gate_l4';
  END IF;

  SELECT COUNT(*) INTO v_lines FROM finance.payout_lines WHERE batch_id = p_batch_id;
  SELECT COUNT(*) INTO v_statements FROM finance.payout_statements WHERE batch_id = p_batch_id;
  IF v_statements < v_lines THEN
    RAISE EXCEPTION 'Every payout line needs a statement'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_payout_statements';
  END IF;

  UPDATE finance.payout_batches
  SET status = 'approved', approved_by = auth.uid(), approved_at = now()
  WHERE id = p_batch_id;

  PERFORM core.audit('PAYOUT_BATCH_APPROVED', 'finance.payout_batches', p_batch_id, NULL,
    jsonb_build_object('total_minor', v_batch.total_minor));
END;
$$;

CREATE OR REPLACE FUNCTION finance.pay_payout_batch(p_batch_id uuid, p_bank_file_ref text DEFAULT NULL)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF auth.uid() IS NOT NULL AND NOT finance.is_finance_officer() THEN
    RAISE EXCEPTION 'Only the Finance Officer records a payout as paid'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  UPDATE finance.payout_batches
  SET status = 'paid', paid_at = now()
  WHERE id = p_batch_id AND status = 'approved';

  IF NOT FOUND THEN
    RAISE EXCEPTION 'The payout batch is not approved' USING ERRCODE = 'check_violation';
  END IF;

  PERFORM core.audit('PAYOUT_BATCH_PAID', 'finance.payout_batches', p_batch_id, NULL,
    jsonb_build_object('bank_file_ref', p_bank_file_ref));
END;
$$;

-- ============================================================
-- PRICE LOCK AND FAMILY-MOVE PROTECTION
-- ============================================================
CREATE OR REPLACE FUNCTION finance.lock_prices_for_enrolment(p_enrolment_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_enrol admissions.enrolments;
  v_domain uuid;
  v_family_code text;
  v_level academic.level;
  v_fee uuid;
  v_amount bigint;
BEGIN
  SELECT * INTO v_enrol FROM admissions.enrolments WHERE id = p_enrolment_id;
  IF NOT FOUND THEN
    RETURN;
  END IF;

  SELECT f.domain_id INTO v_domain FROM org.programme_families f WHERE f.id = v_enrol.family_id;

  FOREACH v_level IN ARRAY ARRAY['beginner', 'intermediate', 'advanced']::academic.level[] LOOP
    v_fee := finance.fee_line_for(v_level, 'NGN', v_enrol.family_id, v_domain,
                                  (SELECT intake_id FROM academic.level_runs WHERE id = v_enrol.level_run_id),
                                  v_enrol.programme_id);
    IF v_fee IS NOT NULL THEN
      SELECT amount_minor INTO v_amount FROM finance.fee_lines WHERE id = v_fee;
      INSERT INTO finance.price_locks (enrolment_id, level, fee_line_id, amount_minor, currency)
      VALUES (p_enrolment_id, v_level, v_fee, v_amount, 'NGN')
      ON CONFLICT (enrolment_id, level) DO NOTHING;
    END IF;
  END LOOP;
END;
$$;

CREATE OR REPLACE FUNCTION finance.trg_lock_prices()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  PERFORM finance.lock_prices_for_enrolment(NEW.id);
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_enrolment_price_lock ON admissions.enrolments;
CREATE TRIGGER trg_enrolment_price_lock
  AFTER INSERT ON admissions.enrolments
  FOR EACH ROW EXECUTE FUNCTION finance.trg_lock_prices();

CREATE OR REPLACE FUNCTION finance.trg_student_move_price()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_enrol_id uuid;
  v_old bigint;
  v_new bigint;
  v_level academic.level;
  v_locked bigint;
  v_keep bigint;
BEGIN
  SELECT id INTO v_enrol_id
  FROM admissions.enrolments
  WHERE student_id = NEW.student_id AND status = 'active'
  ORDER BY finalised_at DESC
  LIMIT 1;

  IF v_enrol_id IS NULL THEN
    RETURN NEW;
  END IF;

  v_old := round(COALESCE(NEW.fee_before, 0) * 100)::bigint;
  v_new := round(COALESCE(NEW.fee_after, 0) * 100)::bigint;

  IF v_old <= 0 OR v_new <= 0 THEN
    RETURN NEW;
  END IF;

  FOR v_level IN SELECT level FROM finance.price_locks WHERE enrolment_id = v_enrol_id LOOP
    SELECT amount_minor INTO v_locked FROM finance.price_locks
    WHERE enrolment_id = v_enrol_id AND level = v_level;

    -- D94: the student pays no more than the lower of the two families' fees.
    v_keep := LEAST(v_locked, v_new);
    UPDATE finance.price_locks SET amount_minor = v_keep WHERE enrolment_id = v_enrol_id AND level = v_level;

    IF v_new < v_locked THEN
      PERFORM finance._issue_credit(
        NEW.student_id, 'price_difference', v_locked - v_new, 'NGN',
        'student_move:' || NEW.id::text, 12
      );
    END IF;
  END LOOP;

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_student_move_price ON academic.student_moves;
CREATE TRIGGER trg_student_move_price
  AFTER INSERT ON academic.student_moves
  FOR EACH ROW EXECUTE FUNCTION finance.trg_student_move_price();

-- ============================================================
-- DPO LOGGED READ
-- ============================================================
CREATE OR REPLACE FUNCTION finance.dpo_read_payment(p_payment_id uuid)
RETURNS finance.payments
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_payment finance.payments;
  v_person uuid;
BEGIN
  SELECT * INTO v_payment FROM finance.payments WHERE id = p_payment_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Payment % not found', p_payment_id;
  END IF;

  SELECT COALESCE(e.student_id, a.applicant_id, q.person_id) INTO v_person
  FROM finance.payments p
  LEFT JOIN finance.invoices i ON i.id = p.invoice_id
  LEFT JOIN admissions.enrolments e ON e.id = i.enrolment_id
  LEFT JOIN admissions.applications a ON a.id = COALESCE(i.application_id, e.application_id)
  LEFT JOIN finance.quotes q ON q.id = p.quote_id
  WHERE p.id = p_payment_id;

  IF NOT finance.dpo_case_open(v_person) THEN
    RAISE EXCEPTION 'The DPO reads payment data only inside an open rights or breach case'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  PERFORM core.audit('DPO_READ_PAYMENT', 'finance.payments', p_payment_id, NULL,
    jsonb_build_object('person_id', v_person, 'case_access', true));

  RETURN v_payment;
END;
$$;


-- ============================================================
-- ROW LEVEL SECURITY
-- ============================================================
ALTER TABLE finance.fee_lines ENABLE ROW LEVEL SECURITY;
ALTER TABLE finance.fx_rates ENABLE ROW LEVEL SECURITY;
ALTER TABLE finance.tax_rules ENABLE ROW LEVEL SECURITY;
ALTER TABLE finance.consumer_rules ENABLE ROW LEVEL SECURITY;
ALTER TABLE finance.quotes ENABLE ROW LEVEL SECURITY;
ALTER TABLE finance.price_locks ENABLE ROW LEVEL SECURITY;
ALTER TABLE finance.invoices ENABLE ROW LEVEL SECURITY;
ALTER TABLE finance.payments ENABLE ROW LEVEL SECURITY;
ALTER TABLE finance.payment_events ENABLE ROW LEVEL SECURITY;
ALTER TABLE finance.receipts ENABLE ROW LEVEL SECURITY;
ALTER TABLE finance.credit_notes ENABLE ROW LEVEL SECURITY;
ALTER TABLE finance.transfer_proofs ENABLE ROW LEVEL SECURITY;
ALTER TABLE finance.refunds ENABLE ROW LEVEL SECURITY;
ALTER TABLE finance.credits ENABLE ROW LEVEL SECURITY;
ALTER TABLE finance.disputes ENABLE ROW LEVEL SECURITY;
ALTER TABLE finance.settlements ENABLE ROW LEVEL SECURITY;
ALTER TABLE finance.reconciliation_items ENABLE ROW LEVEL SECURITY;
ALTER TABLE finance.promo_codes ENABLE ROW LEVEL SECURITY;
ALTER TABLE finance.promo_redemptions ENABLE ROW LEVEL SECURITY;
ALTER TABLE finance.sponsor_invoices ENABLE ROW LEVEL SECURITY;
ALTER TABLE finance.payment_links ENABLE ROW LEVEL SECURITY;
ALTER TABLE finance.scholarship_catalogue ENABLE ROW LEVEL SECURITY;
ALTER TABLE finance.scholarship_applications ENABLE ROW LEVEL SECURITY;
ALTER TABLE finance.scholarship_reviews ENABLE ROW LEVEL SECURITY;
ALTER TABLE finance.scholarship_batches ENABLE ROW LEVEL SECURITY;
ALTER TABLE finance.awards ENABLE ROW LEVEL SECURITY;
ALTER TABLE finance.sponsor_funds ENABLE ROW LEVEL SECURITY;
ALTER TABLE finance.rate_card ENABLE ROW LEVEL SECURITY;
ALTER TABLE finance.retainers ENABLE ROW LEVEL SECURITY;
ALTER TABLE finance.contracts ENABLE ROW LEVEL SECURITY;
ALTER TABLE finance.run_costs ENABLE ROW LEVEL SECURITY;
ALTER TABLE finance.payout_batches ENABLE ROW LEVEL SECURITY;
ALTER TABLE finance.payout_lines ENABLE ROW LEVEL SECURITY;
ALTER TABLE finance.payout_statements ENABLE ROW LEVEL SECURITY;
ALTER TABLE finance.payment_gateways ENABLE ROW LEVEL SECURITY;
ALTER TABLE finance.number_sequences ENABLE ROW LEVEL SECURITY;

-- Fee schedule and reference data: Finance writes, everyone signed in reads.
DROP POLICY IF EXISTS fee_lines_read ON finance.fee_lines;
CREATE POLICY fee_lines_read ON finance.fee_lines
  FOR SELECT TO authenticated USING (true);
DROP POLICY IF EXISTS fee_lines_public_read ON finance.fee_lines;
CREATE POLICY fee_lines_public_read ON finance.fee_lines
  FOR SELECT TO anon USING (scope_type = 'academy' AND effective_from <= now());
DROP POLICY IF EXISTS fee_lines_finance_write ON finance.fee_lines;
CREATE POLICY fee_lines_finance_write ON finance.fee_lines
  FOR ALL TO authenticated
  USING (finance.is_finance_officer())
  WITH CHECK (finance.is_finance_officer());

DROP POLICY IF EXISTS fx_rates_read ON finance.fx_rates;
CREATE POLICY fx_rates_read ON finance.fx_rates
  FOR SELECT TO authenticated USING (true);
DROP POLICY IF EXISTS fx_rates_finance_write ON finance.fx_rates;
CREATE POLICY fx_rates_finance_write ON finance.fx_rates
  FOR ALL TO authenticated
  USING (finance.is_finance_officer())
  WITH CHECK (finance.is_finance_officer());

DROP POLICY IF EXISTS tax_rules_read ON finance.tax_rules;
CREATE POLICY tax_rules_read ON finance.tax_rules
  FOR SELECT TO authenticated USING (true);
DROP POLICY IF EXISTS tax_rules_finance_write ON finance.tax_rules;
CREATE POLICY tax_rules_finance_write ON finance.tax_rules
  FOR ALL TO authenticated
  USING (finance.is_finance_officer())
  WITH CHECK (finance.is_finance_officer());

DROP POLICY IF EXISTS consumer_rules_read ON finance.consumer_rules;
CREATE POLICY consumer_rules_read ON finance.consumer_rules
  FOR SELECT TO authenticated USING (true);
DROP POLICY IF EXISTS consumer_rules_finance_write ON finance.consumer_rules;
CREATE POLICY consumer_rules_finance_write ON finance.consumer_rules
  FOR ALL TO authenticated
  USING (finance.is_finance_officer())
  WITH CHECK (finance.is_finance_officer());

-- Quotes and invoices: the person sees their own; Finance sees the Academy.
DROP POLICY IF EXISTS quotes_self_read ON finance.quotes;
CREATE POLICY quotes_self_read ON finance.quotes
  FOR SELECT TO authenticated USING (person_id = auth.uid());
DROP POLICY IF EXISTS quotes_finance_all ON finance.quotes;
CREATE POLICY quotes_finance_all ON finance.quotes
  FOR ALL TO authenticated
  USING (finance.is_finance_officer())
  WITH CHECK (finance.is_finance_officer());

DROP POLICY IF EXISTS price_locks_self_read ON finance.price_locks;
CREATE POLICY price_locks_self_read ON finance.price_locks
  FOR SELECT TO authenticated
  USING (EXISTS (
    SELECT 1 FROM admissions.enrolments e
    WHERE e.id = enrolment_id AND e.student_id = auth.uid()
  ));
DROP POLICY IF EXISTS price_locks_finance_all ON finance.price_locks;
CREATE POLICY price_locks_finance_all ON finance.price_locks
  FOR ALL TO authenticated
  USING (finance.is_finance_officer())
  WITH CHECK (finance.is_finance_officer());

DROP POLICY IF EXISTS invoices_self_read ON finance.invoices;
CREATE POLICY invoices_self_read ON finance.invoices
  FOR SELECT TO authenticated USING (finance.owns_invoice(id));
DROP POLICY IF EXISTS invoices_finance_all ON finance.invoices;
CREATE POLICY invoices_finance_all ON finance.invoices
  FOR ALL TO authenticated
  USING (finance.is_finance_officer())
  WITH CHECK (finance.is_finance_officer());

-- Payments: the payer sees their own; Finance sees the Academy. No other
-- staff role has a policy. The DPO reads through finance.dpo_read_payment().
DROP POLICY IF EXISTS payments_self_read ON finance.payments;
CREATE POLICY payments_self_read ON finance.payments
  FOR SELECT TO authenticated USING (finance.owns_payment(id));
DROP POLICY IF EXISTS payments_finance_all ON finance.payments;
CREATE POLICY payments_finance_all ON finance.payments
  FOR ALL TO authenticated
  USING (finance.is_finance_officer())
  WITH CHECK (finance.is_finance_officer());

DROP POLICY IF EXISTS payment_events_finance_all ON finance.payment_events;
CREATE POLICY payment_events_finance_all ON finance.payment_events
  FOR ALL TO authenticated
  USING (finance.is_finance_officer())
  WITH CHECK (finance.is_finance_officer());

DROP POLICY IF EXISTS receipts_self_read ON finance.receipts;
CREATE POLICY receipts_self_read ON finance.receipts
  FOR SELECT TO authenticated USING (finance.owns_payment(payment_id));
DROP POLICY IF EXISTS receipts_finance_all ON finance.receipts;
CREATE POLICY receipts_finance_all ON finance.receipts
  FOR ALL TO authenticated
  USING (finance.is_finance_officer())
  WITH CHECK (finance.is_finance_officer());

DROP POLICY IF EXISTS credit_notes_self_read ON finance.credit_notes;
CREATE POLICY credit_notes_self_read ON finance.credit_notes
  FOR SELECT TO authenticated
  USING (invoice_id IS NOT NULL AND finance.owns_invoice(invoice_id));
DROP POLICY IF EXISTS credit_notes_finance_all ON finance.credit_notes;
CREATE POLICY credit_notes_finance_all ON finance.credit_notes
  FOR ALL TO authenticated
  USING (finance.is_finance_officer())
  WITH CHECK (finance.is_finance_officer());

DROP POLICY IF EXISTS transfer_proofs_self_read ON finance.transfer_proofs;
CREATE POLICY transfer_proofs_self_read ON finance.transfer_proofs
  FOR SELECT TO authenticated USING (finance.owns_payment(payment_id));
DROP POLICY IF EXISTS transfer_proofs_finance_all ON finance.transfer_proofs;
CREATE POLICY transfer_proofs_finance_all ON finance.transfer_proofs
  FOR ALL TO authenticated
  USING (finance.is_finance_officer())
  WITH CHECK (finance.is_finance_officer());

DROP POLICY IF EXISTS refunds_self_read ON finance.refunds;
CREATE POLICY refunds_self_read ON finance.refunds
  FOR SELECT TO authenticated USING (finance.owns_payment(payment_id));
DROP POLICY IF EXISTS refunds_finance_all ON finance.refunds;
CREATE POLICY refunds_finance_all ON finance.refunds
  FOR ALL TO authenticated
  USING (finance.is_finance_officer())
  WITH CHECK (finance.is_finance_officer());

DROP POLICY IF EXISTS credits_self_read ON finance.credits;
CREATE POLICY credits_self_read ON finance.credits
  FOR SELECT TO authenticated USING (holder_id = auth.uid());
DROP POLICY IF EXISTS credits_finance_all ON finance.credits;
CREATE POLICY credits_finance_all ON finance.credits
  FOR ALL TO authenticated
  USING (finance.is_finance_officer())
  WITH CHECK (finance.is_finance_officer());

DROP POLICY IF EXISTS disputes_finance_all ON finance.disputes;
CREATE POLICY disputes_finance_all ON finance.disputes
  FOR ALL TO authenticated
  USING (finance.is_finance_officer())
  WITH CHECK (finance.is_finance_officer());

DROP POLICY IF EXISTS settlements_finance_all ON finance.settlements;
CREATE POLICY settlements_finance_all ON finance.settlements
  FOR ALL TO authenticated
  USING (finance.is_finance_officer())
  WITH CHECK (finance.is_finance_officer());

DROP POLICY IF EXISTS reconciliation_finance_all ON finance.reconciliation_items;
CREATE POLICY reconciliation_finance_all ON finance.reconciliation_items
  FOR ALL TO authenticated
  USING (finance.is_finance_officer())
  WITH CHECK (finance.is_finance_officer());

-- Promotions: signed-in users may read active codes; Finance writes.
DROP POLICY IF EXISTS promo_codes_read ON finance.promo_codes;
CREATE POLICY promo_codes_read ON finance.promo_codes
  FOR SELECT TO authenticated USING (active OR finance.is_finance_officer());
DROP POLICY IF EXISTS promo_codes_finance_all ON finance.promo_codes;
CREATE POLICY promo_codes_finance_all ON finance.promo_codes
  FOR ALL TO authenticated
  USING (finance.is_finance_officer())
  WITH CHECK (finance.is_finance_officer());

DROP POLICY IF EXISTS promo_redemptions_finance_all ON finance.promo_redemptions;
CREATE POLICY promo_redemptions_finance_all ON finance.promo_redemptions
  FOR ALL TO authenticated
  USING (finance.is_finance_officer())
  WITH CHECK (finance.is_finance_officer());

DROP POLICY IF EXISTS sponsor_invoices_sponsor_read ON finance.sponsor_invoices;
CREATE POLICY sponsor_invoices_sponsor_read ON finance.sponsor_invoices
  FOR SELECT TO authenticated USING (finance.owns_sponsor_invoice(id));
DROP POLICY IF EXISTS sponsor_invoices_finance_all ON finance.sponsor_invoices;
CREATE POLICY sponsor_invoices_finance_all ON finance.sponsor_invoices
  FOR ALL TO authenticated
  USING (finance.is_finance_officer())
  WITH CHECK (finance.is_finance_officer());

DROP POLICY IF EXISTS payment_links_sponsor_read ON finance.payment_links;
CREATE POLICY payment_links_sponsor_read ON finance.payment_links
  FOR SELECT TO authenticated
  USING (sponsor_invoice_id IS NOT NULL AND finance.owns_sponsor_invoice(sponsor_invoice_id));
DROP POLICY IF EXISTS payment_links_finance_all ON finance.payment_links;
CREATE POLICY payment_links_finance_all ON finance.payment_links
  FOR ALL TO authenticated
  USING (finance.is_finance_officer())
  WITH CHECK (finance.is_finance_officer());

-- Scholarships: the applicant sees their own; the committee reads.
DROP POLICY IF EXISTS scholarship_catalogue_read ON finance.scholarship_catalogue;
CREATE POLICY scholarship_catalogue_read ON finance.scholarship_catalogue
  FOR SELECT TO authenticated USING (active OR finance.is_finance_officer());
DROP POLICY IF EXISTS scholarship_catalogue_finance_all ON finance.scholarship_catalogue;
CREATE POLICY scholarship_catalogue_finance_all ON finance.scholarship_catalogue
  FOR ALL TO authenticated
  USING (finance.is_finance_officer())
  WITH CHECK (finance.is_finance_officer());

DROP POLICY IF EXISTS scholarship_applications_self_read ON finance.scholarship_applications;
CREATE POLICY scholarship_applications_self_read ON finance.scholarship_applications
  FOR SELECT TO authenticated USING (person_id = auth.uid());
DROP POLICY IF EXISTS scholarship_applications_committee_read ON finance.scholarship_applications;
CREATE POLICY scholarship_applications_committee_read ON finance.scholarship_applications
  FOR SELECT TO authenticated
  USING (finance.is_finance_officer() OR core.has_role('AcademicDirector')
         OR core.has_role('AdmissionOfficer') OR core.has_role('ProgrammeLead'));
DROP POLICY IF EXISTS scholarship_applications_self_write ON finance.scholarship_applications;
CREATE POLICY scholarship_applications_self_write ON finance.scholarship_applications
  FOR INSERT TO authenticated
  WITH CHECK (person_id = auth.uid());
DROP POLICY IF EXISTS scholarship_applications_finance_all ON finance.scholarship_applications;
CREATE POLICY scholarship_applications_finance_all ON finance.scholarship_applications
  FOR ALL TO authenticated
  USING (finance.is_finance_officer())
  WITH CHECK (finance.is_finance_officer());

DROP POLICY IF EXISTS scholarship_reviews_self_read ON finance.scholarship_reviews;
CREATE POLICY scholarship_reviews_self_read ON finance.scholarship_reviews
  FOR SELECT TO authenticated
  USING (EXISTS (
    SELECT 1 FROM finance.scholarship_applications a
    WHERE a.id = application_id AND a.person_id = auth.uid()
  ));
DROP POLICY IF EXISTS scholarship_reviews_committee_read ON finance.scholarship_reviews;
CREATE POLICY scholarship_reviews_committee_read ON finance.scholarship_reviews
  FOR SELECT TO authenticated
  USING (finance.is_finance_officer() OR core.has_role('AcademicDirector')
         OR core.has_role('AdmissionOfficer') OR core.has_role('ProgrammeLead'));
DROP POLICY IF EXISTS scholarship_reviews_committee_write ON finance.scholarship_reviews;
CREATE POLICY scholarship_reviews_committee_write ON finance.scholarship_reviews
  FOR INSERT TO authenticated
  WITH CHECK (finance.is_finance_officer() OR core.has_role('AcademicDirector')
              OR core.has_role('AdmissionOfficer') OR core.has_role('ProgrammeLead'));

DROP POLICY IF EXISTS scholarship_batches_read ON finance.scholarship_batches;
CREATE POLICY scholarship_batches_read ON finance.scholarship_batches
  FOR SELECT TO authenticated
  USING (finance.is_finance_officer() OR core.has_role('AcademicDirector')
         OR core.has_role('AdmissionOfficer') OR core.has_role('ProgrammeLead'));
DROP POLICY IF EXISTS scholarship_batches_finance_all ON finance.scholarship_batches;
CREATE POLICY scholarship_batches_finance_all ON finance.scholarship_batches
  FOR ALL TO authenticated
  USING (finance.is_finance_officer())
  WITH CHECK (finance.is_finance_officer());

DROP POLICY IF EXISTS awards_self_read ON finance.awards;
CREATE POLICY awards_self_read ON finance.awards
  FOR SELECT TO authenticated USING (person_id = auth.uid());
DROP POLICY IF EXISTS awards_committee_read ON finance.awards;
CREATE POLICY awards_committee_read ON finance.awards
  FOR SELECT TO authenticated
  USING (finance.is_finance_officer() OR core.has_role('AcademicDirector')
         OR core.has_role('AdmissionOfficer') OR core.has_role('ProgrammeLead'));
DROP POLICY IF EXISTS awards_finance_all ON finance.awards;
CREATE POLICY awards_finance_all ON finance.awards
  FOR ALL TO authenticated
  USING (finance.is_finance_officer())
  WITH CHECK (finance.is_finance_officer());

DROP POLICY IF EXISTS sponsor_funds_sponsor_read ON finance.sponsor_funds;
CREATE POLICY sponsor_funds_sponsor_read ON finance.sponsor_funds
  FOR SELECT TO authenticated
  USING (EXISTS (
    SELECT 1 FROM admissions.sponsors s
    WHERE s.id = sponsor_id AND s.user_id = auth.uid()
  ));
DROP POLICY IF EXISTS sponsor_funds_finance_all ON finance.sponsor_funds;
CREATE POLICY sponsor_funds_finance_all ON finance.sponsor_funds
  FOR ALL TO authenticated
  USING (finance.is_finance_officer())
  WITH CHECK (finance.is_finance_officer());

-- Cost register: rates are visible to signed-in staff; run costs are Finance,
-- Academic Director and Programme Lead only.
DROP POLICY IF EXISTS rate_card_read ON finance.rate_card;
CREATE POLICY rate_card_read ON finance.rate_card
  FOR SELECT TO authenticated USING (core.current_is_staff());
DROP POLICY IF EXISTS rate_card_finance_all ON finance.rate_card;
CREATE POLICY rate_card_finance_all ON finance.rate_card
  FOR ALL TO authenticated
  USING (finance.is_finance_officer())
  WITH CHECK (finance.is_finance_officer());

DROP POLICY IF EXISTS retainers_self_read ON finance.retainers;
CREATE POLICY retainers_self_read ON finance.retainers
  FOR SELECT TO authenticated
  USING (user_id = auth.uid() OR finance.is_finance_officer() OR core.has_role('AcademicDirector'));
DROP POLICY IF EXISTS retainers_finance_all ON finance.retainers;
CREATE POLICY retainers_finance_all ON finance.retainers
  FOR ALL TO authenticated
  USING (finance.is_finance_officer())
  WITH CHECK (finance.is_finance_officer());

DROP POLICY IF EXISTS contracts_self_read ON finance.contracts;
CREATE POLICY contracts_self_read ON finance.contracts
  FOR SELECT TO authenticated
  USING (user_id = auth.uid() OR finance.is_finance_officer() OR core.has_role('AcademicDirector'));
DROP POLICY IF EXISTS contracts_finance_all ON finance.contracts;
CREATE POLICY contracts_finance_all ON finance.contracts
  FOR ALL TO authenticated
  USING (finance.is_finance_officer())
  WITH CHECK (finance.is_finance_officer());

DROP POLICY IF EXISTS run_costs_read ON finance.run_costs;
CREATE POLICY run_costs_read ON finance.run_costs
  FOR SELECT TO authenticated
  USING (finance.is_finance_officer() OR core.has_role('AcademicDirector')
         OR core.has_role('ProgrammeLead'));
DROP POLICY IF EXISTS run_costs_finance_all ON finance.run_costs;
CREATE POLICY run_costs_finance_all ON finance.run_costs
  FOR ALL TO authenticated
  USING (finance.is_finance_officer())
  WITH CHECK (finance.is_finance_officer());

-- Payouts: Finance prepares, the Academic Director approves, staff see their
-- own statement.
DROP POLICY IF EXISTS payout_batches_read ON finance.payout_batches;
CREATE POLICY payout_batches_read ON finance.payout_batches
  FOR SELECT TO authenticated
  USING (finance.is_finance_officer() OR core.has_role('AcademicDirector'));
DROP POLICY IF EXISTS payout_batches_finance_all ON finance.payout_batches;
CREATE POLICY payout_batches_finance_all ON finance.payout_batches
  FOR ALL TO authenticated
  USING (finance.is_finance_officer())
  WITH CHECK (finance.is_finance_officer());

DROP POLICY IF EXISTS payout_lines_self_read ON finance.payout_lines;
CREATE POLICY payout_lines_self_read ON finance.payout_lines
  FOR SELECT TO authenticated
  USING (user_id = auth.uid() OR finance.is_finance_officer() OR core.has_role('AcademicDirector'));
DROP POLICY IF EXISTS payout_lines_finance_all ON finance.payout_lines;
CREATE POLICY payout_lines_finance_all ON finance.payout_lines
  FOR ALL TO authenticated
  USING (finance.is_finance_officer())
  WITH CHECK (finance.is_finance_officer());

DROP POLICY IF EXISTS payout_statements_self_read ON finance.payout_statements;
CREATE POLICY payout_statements_self_read ON finance.payout_statements
  FOR SELECT TO authenticated
  USING (user_id = auth.uid() OR finance.is_finance_officer() OR core.has_role('AcademicDirector'));
DROP POLICY IF EXISTS payout_statements_finance_all ON finance.payout_statements;
CREATE POLICY payout_statements_finance_all ON finance.payout_statements
  FOR ALL TO authenticated
  USING (finance.is_finance_officer())
  WITH CHECK (finance.is_finance_officer());

DROP POLICY IF EXISTS payment_gateways_finance_all ON finance.payment_gateways;
CREATE POLICY payment_gateways_finance_all ON finance.payment_gateways
  FOR ALL TO authenticated
  USING (finance.is_finance_officer())
  WITH CHECK (finance.is_finance_officer());

DROP POLICY IF EXISTS number_sequences_finance_all ON finance.number_sequences;
CREATE POLICY number_sequences_finance_all ON finance.number_sequences
  FOR ALL TO authenticated
  USING (finance.is_finance_officer())
  WITH CHECK (finance.is_finance_officer());

-- ============================================================
-- AUDIT TRIGGERS
-- ============================================================
DROP TRIGGER IF EXISTS audit_finance_fee_lines ON finance.fee_lines;
CREATE TRIGGER audit_finance_fee_lines
  AFTER INSERT OR UPDATE OR DELETE ON finance.fee_lines
  FOR EACH ROW EXECUTE FUNCTION core.audit_trigger();
DROP TRIGGER IF EXISTS audit_finance_quotes ON finance.quotes;
CREATE TRIGGER audit_finance_quotes
  AFTER INSERT OR UPDATE OR DELETE ON finance.quotes
  FOR EACH ROW EXECUTE FUNCTION core.audit_trigger();
DROP TRIGGER IF EXISTS audit_finance_invoices ON finance.invoices;
CREATE TRIGGER audit_finance_invoices
  AFTER INSERT OR UPDATE OR DELETE ON finance.invoices
  FOR EACH ROW EXECUTE FUNCTION core.audit_trigger();
DROP TRIGGER IF EXISTS audit_finance_payments ON finance.payments;
CREATE TRIGGER audit_finance_payments
  AFTER INSERT OR UPDATE OR DELETE ON finance.payments
  FOR EACH ROW EXECUTE FUNCTION core.audit_trigger();
DROP TRIGGER IF EXISTS audit_finance_refunds ON finance.refunds;
CREATE TRIGGER audit_finance_refunds
  AFTER INSERT OR UPDATE OR DELETE ON finance.refunds
  FOR EACH ROW EXECUTE FUNCTION core.audit_trigger();
DROP TRIGGER IF EXISTS audit_finance_credits ON finance.credits;
CREATE TRIGGER audit_finance_credits
  AFTER INSERT OR UPDATE OR DELETE ON finance.credits
  FOR EACH ROW EXECUTE FUNCTION core.audit_trigger();
DROP TRIGGER IF EXISTS audit_finance_promo_codes ON finance.promo_codes;
CREATE TRIGGER audit_finance_promo_codes
  AFTER INSERT OR UPDATE OR DELETE ON finance.promo_codes
  FOR EACH ROW EXECUTE FUNCTION core.audit_trigger();
DROP TRIGGER IF EXISTS audit_finance_awards ON finance.awards;
CREATE TRIGGER audit_finance_awards
  AFTER INSERT OR UPDATE OR DELETE ON finance.awards
  FOR EACH ROW EXECUTE FUNCTION core.audit_trigger();
DROP TRIGGER IF EXISTS audit_finance_payout_batches ON finance.payout_batches;
CREATE TRIGGER audit_finance_payout_batches
  AFTER INSERT OR UPDATE OR DELETE ON finance.payout_batches
  FOR EACH ROW EXECUTE FUNCTION core.audit_trigger();
DROP TRIGGER IF EXISTS audit_finance_payout_lines ON finance.payout_lines;
CREATE TRIGGER audit_finance_payout_lines
  AFTER INSERT OR UPDATE OR DELETE ON finance.payout_lines
  FOR EACH ROW EXECUTE FUNCTION core.audit_trigger();

-- ============================================================
-- GRANTS
-- ============================================================
GRANT USAGE ON SCHEMA finance TO authenticated, service_role;
GRANT USAGE ON SCHEMA finance TO anon;
GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA finance TO authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA finance TO service_role;
GRANT SELECT ON finance.fee_lines TO anon;
GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA finance TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION finance.checkout_payment_link(text) TO anon;
REVOKE EXECUTE ON FUNCTION finance._issue_invoice(uuid, int, date) FROM authenticated, public;
REVOKE EXECUTE ON FUNCTION finance._on_invoice_paid(uuid) FROM authenticated, public;
REVOKE EXECUTE ON FUNCTION finance._issue_credit(uuid, finance.credit_kind, bigint, character, text, integer) FROM authenticated, public;
REVOKE EXECUTE ON FUNCTION finance.next_document_number(text, text, timestamptz) FROM authenticated, public;
GRANT EXECUTE ON FUNCTION finance._issue_invoice(uuid, int, date) TO service_role;
GRANT EXECUTE ON FUNCTION finance._on_invoice_paid(uuid) TO service_role;
GRANT EXECUTE ON FUNCTION finance._issue_credit(uuid, finance.credit_kind, bigint, character, text, integer) TO service_role;
GRANT EXECUTE ON FUNCTION finance.next_document_number(text, text, timestamptz) TO service_role;

-- ============================================================
-- EXPORT REGISTRY (D84 / K)
-- ============================================================
INSERT INTO platform.export_registry (table_schema, table_name, person_column, category) VALUES
  ('finance', 'quotes', 'person_id', 'student'),
  ('finance', 'payments', 'payer_id', 'student'),
  ('finance', 'transfer_proofs', 'uploaded_by', 'student'),
  ('finance', 'credits', 'holder_id', 'student'),
  ('finance', 'scholarship_applications', 'person_id', 'student'),
  ('finance', 'awards', 'person_id', 'student'),
  ('finance', 'retainers', 'user_id', 'staff'),
  ('finance', 'contracts', 'user_id', 'staff'),
  ('finance', 'run_costs', 'user_id', 'staff'),
  ('finance', 'payout_lines', 'user_id', 'staff'),
  ('finance', 'payout_statements', 'user_id', 'staff')
ON CONFLICT (table_schema, table_name) DO NOTHING;

-- ============================================================
-- RETENTION REGISTRY (D60 / K)
-- ============================================================
INSERT INTO platform.retention_schedule (table_schema, table_name, date_column, period_days, review_date) VALUES
  ('finance', 'payments', 'created_at', 2190, '2027-11-27'),
  ('finance', 'receipts', 'issued_at', 2190, '2027-11-27'),
  ('finance', 'credit_notes', 'issued_at', 2190, '2027-11-27'),
  ('finance', 'refunds', 'created_at', 2190, '2027-11-27'),
  ('finance', 'credits', 'created_at', 2190, '2027-11-27'),
  ('finance', 'scholarship_applications', 'created_at', 1095, '2027-11-27'),
  ('finance', 'awards', 'created_at', 2190, '2027-11-27'),
  ('finance', 'payout_statements', 'generated_at', 2555, '2027-11-27')
ON CONFLICT (table_schema, table_name) DO NOTHING;

-- ============================================================
-- API VIEWS (the only browser-facing surface)
-- ============================================================
CREATE OR REPLACE VIEW api.my_quotes WITH (security_invoker = true) AS
SELECT id, application_id, level, currency, base_minor, scholarship_minor,
       sponsor_minor, referral_minor, promo_minor, tax_minor, total_minor,
       fx_rate, fx_pair, indicative, lines, expires_at, frozen, created_at
FROM finance.quotes
WHERE person_id = auth.uid();

CREATE OR REPLACE VIEW api.my_invoices WITH (security_invoker = true) AS
SELECT i.id, i.number, i.level, i.instalment_no, i.status, i.due_on,
       i.currency, i.total_minor, i.amount_paid_minor, i.issued_at,
       i.lines_snapshot
FROM finance.invoices i
WHERE finance.owns_invoice(i.id);

CREATE OR REPLACE VIEW api.my_payments WITH (security_invoker = true) AS
SELECT p.id, p.gateway, p.gateway_ref, p.amount_minor, p.currency,
       p.fx_rate_used, p.status, p.method, p.confirmed_at, p.created_at
FROM finance.payments p
WHERE finance.owns_payment(p.id);

CREATE OR REPLACE VIEW api.my_receipts WITH (security_invoker = true) AS
SELECT r.id, r.number, r.amount_minor, r.currency, r.issued_at, r.pdf_path
FROM finance.receipts r
WHERE finance.owns_payment(r.payment_id);

CREATE OR REPLACE VIEW api.my_credits WITH (security_invoker = true) AS
SELECT id, kind, amount_minor, applied_minor, currency, expires_on, status,
       applied_invoice_id, applied_at, created_at
FROM finance.credits
WHERE holder_id = auth.uid();

CREATE OR REPLACE VIEW api.my_sponsor_invoices WITH (security_invoker = true) AS
SELECT id, seats, unit_amount_minor, group_rate_pct, total_minor, currency,
       status, number, issued_at, due_on
FROM finance.sponsor_invoices
WHERE finance.owns_sponsor_invoice(id);

CREATE OR REPLACE VIEW api.my_payout_statements WITH (security_invoker = true) AS
SELECT id, batch_id, number, content, pdf_path, generated_at
FROM finance.payout_statements
WHERE user_id = auth.uid();

CREATE OR REPLACE VIEW api.public_fees WITH (security_invoker = true) AS
SELECT DISTINCT ON (level, currency)
       level, currency, amount_minor, effective_from, version
FROM finance.fee_lines
WHERE scope_type = 'academy' AND effective_from <= now()
ORDER BY level, currency, effective_from DESC, version DESC;

CREATE OR REPLACE FUNCTION finance.sponsor_results()
RETURNS TABLE (
  sponsor_id uuid,
  nominee_email citext,
  student_id uuid,
  level academic.level,
  result assessment.level_result_status,
  band assessment.result_band,
  published_at timestamptz
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT s.id, n.email, n.nominee_user_id, run.level, lr.result, lr.band, lr.published_at
  FROM admissions.sponsors s
  JOIN admissions.sponsor_nominations n ON n.sponsor_seat_id IN (
    SELECT ss.id FROM admissions.sponsor_seats ss WHERE ss.sponsor_id = s.id
  )
  JOIN assessment.level_results lr ON lr.student_id = n.nominee_user_id
  JOIN academic.level_runs run ON run.id = lr.level_run_id
  WHERE s.user_id = auth.uid()
    AND n.results_consent
    AND n.status = 'accepted';
$$;

CREATE OR REPLACE VIEW api.sponsor_results WITH (security_invoker = true) AS
SELECT * FROM finance.sponsor_results();

GRANT SELECT ON api.my_quotes TO authenticated;
GRANT SELECT ON api.my_invoices TO authenticated;
GRANT SELECT ON api.my_payments TO authenticated;
GRANT SELECT ON api.my_receipts TO authenticated;
GRANT SELECT ON api.my_credits TO authenticated;
GRANT SELECT ON api.my_sponsor_invoices TO authenticated;
GRANT SELECT ON api.my_payout_statements TO authenticated;
GRANT SELECT ON api.public_fees TO anon, authenticated;
GRANT SELECT ON api.sponsor_results TO authenticated;

