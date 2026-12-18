-- Seed 0008: SM-F finance settings, fee schedule, rate card and gateways.
-- Run after seed.sql and 0002_catalogue.sql. Only synthetic data.
INSERT INTO auth.users (
  id,
  instance_id,
  aud,
  role,
  email,
  email_confirmed_at,
  raw_app_meta_data,
  raw_user_meta_data,
  created_at,
  updated_at
)
VALUES (
  '00000000-0000-0000-0000-000000000001',
  '00000000-0000-0000-0000-000000000000',
  'authenticated',
  'authenticated',
  platform.settings_get('super_admin.email') #>> '{}',
  now(),
  '{"provider": "email", "providers": ["email"]}',
  jsonb_build_object('legal_name', platform.settings_get('super_admin.legal_name') #>> '{}', 'is_staff', true),
  now(),
  now()
)
ON CONFLICT (id) DO NOTHING;

SELECT set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-000000000001', FALSE),
       set_config('request.jwt.claim.role', 'authenticated', FALSE);

INSERT INTO platform.settings (key, value, scope_type, scope_id, effective_from, set_by, reason)
SELECT v.key, v.value, NULL, NULL, now(),
       '00000000-0000-0000-0000-000000000001'::uuid, 'SM-F defaults'
FROM (VALUES
  ('finance.currency.base', '"NGN"'::jsonb),
  ('finance.currency.allowed', '["NGN","USD"]'::jsonb),
  ('finance.currency.indicative_label', '"Indicative only. The charge is made in naira or US dollars."'::jsonb),
  ('finance.fx.pair', '"USD/NGN"'::jsonb),
  ('finance.quote.expiry_hours', '24'::jsonb),
  ('finance.fee.change.approval_pct', '20'::jsonb),
  ('finance.refund.band.full_before_start_pct', '100'::jsonb),
  ('finance.refund.band.first_two_weeks_pct', '50'::jsonb),
  ('finance.refund.band.after_pct', '0'::jsonb),
  ('finance.refund.first_two_weeks_days', '14'::jsonb),
  ('finance.refund.execute_working_days', '10'::jsonb),
  ('finance.deadline.reminder_days', '[7,3,1]'::jsonb),
  ('finance.deadline.restrict_after_days', '3'::jsonb),
  ('finance.transfer.verify_working_days', '2'::jsonb),
  ('finance.dispute.access_days', '7'::jsonb),
  ('finance.repeat.fee_pct', '50'::jsonb),
  ('finance.credit.expiry_months', '12'::jsonb),
  ('finance.scholarship.award_approval_minor', '7500000'::jsonb),
  ('finance.scholarship.intake_cap_pct', '10'::jsonb),
  ('finance.promotion.approval_pct', '20'::jsonb),
  ('finance.promotion.max_total_pct', '100'::jsonb),
  ('finance.group.rate_5_min', '5'::jsonb),
  ('finance.group.rate_10_min', '10'::jsonb),
  ('finance.group.rate_5_9_pct', '5'::jsonb),
  ('finance.group.rate_10_plus_pct', '10'::jsonb),
  ('finance.light_mode_max_students', '8'::jsonb),
  ('finance.scarcity_premium_cap_pct', '50'::jsonb),
  ('finance.payment.gateway', '"paystack"'::jsonb),
  ('finance.payment.poll_minutes', '15'::jsonb),
  ('finance.payment.charge_currencies', '["NGN","USD"]'::jsonb),
  ('finance.payout.require_final_results', 'true'::jsonb),
  ('finance.payout.build_fee_months', '12'::jsonb),
  ('finance.tax.default_jurisdiction', '"NG"'::jsonb)
) AS v(key, value)
WHERE NOT EXISTS (
  SELECT 1 FROM platform.settings s WHERE s.key = v.key
);

INSERT INTO finance.fx_rates (pair, rate, set_by, effective_from)
SELECT 'USD/NGN', 1343, '00000000-0000-0000-0000-000000000001'::uuid, now()
WHERE NOT EXISTS (
  SELECT 1 FROM finance.fx_rates WHERE pair = 'USD/NGN'
);

-- Academy-wide fee schedule: three level lines, NGN 50,000 and USD 60 each.
INSERT INTO finance.fee_lines (scope_type, scope_id, level, currency, amount_minor, effective_from, created_by, reason)
SELECT 'academy', NULL, v.level, v.currency, v.amount, now(),
       '00000000-0000-0000-0000-000000000001'::uuid, 'SM-F launch fee schedule'
FROM (VALUES
  ('beginner'::academic.level, 'NGN'::char(3), 5000000::bigint),
  ('intermediate'::academic.level, 'NGN'::char(3), 5000000::bigint),
  ('advanced'::academic.level, 'NGN'::char(3), 5000000::bigint),
  ('beginner'::academic.level, 'USD'::char(3), 6000::bigint),
  ('intermediate'::academic.level, 'USD'::char(3), 6000::bigint),
  ('advanced'::academic.level, 'USD'::char(3), 6000::bigint)
) AS v(level, currency, amount)
WHERE NOT EXISTS (
  SELECT 1 FROM finance.fee_lines fl
  WHERE fl.scope_type = 'academy' AND fl.scope_id IS NULL
    AND fl.level = v.level AND fl.currency = v.currency
);

-- Consumer rules. The legal minimum is data; no tax rule is active before L4.
INSERT INTO finance.consumer_rules (country_code, cooling_off_days, refund_min_pct, notice, effective_from)
SELECT 'NG', 0, 0, 'The Academy refund band applies; the longer of the band and your country minimum is used.', now()
WHERE NOT EXISTS (SELECT 1 FROM finance.consumer_rules WHERE country_code = 'NG');

-- Teaching rate card (D13, D88, D91).
INSERT INTO finance.rate_card (item, role, amount_minor, unit, valid_from, created_by)
SELECT v.item, v.role, v.amount, v.unit, now(), '00000000-0000-0000-0000-000000000001'::uuid
FROM (VALUES
  ('instructor_base', 'instructor', 5000000::bigint, 'per_course_delivery'),
  ('instructor_per_student', 'instructor', 100000::bigint, 'per_student'),
  ('instructor_light', 'instructor', 3000000::bigint, 'per_light_course'),
  ('mentor_base', 'mentor', 3500000::bigint, 'per_section'),
  ('mentor_per_student', 'mentor', 100000::bigint, 'per_student'),
  ('project_marking', 'marker', 250000::bigint, 'per_project'),
  ('associate_moderator', 'moderator', 200000::bigint, 'per_blind_remark'),
  ('build_fee', 'instructor', 5000000::bigint, 'per_new_course')
) AS v(item, role, amount, unit)
WHERE NOT EXISTS (
  SELECT 1 FROM finance.rate_card rc WHERE rc.item = v.item
);

-- Gateway adapter registry. Paystack is the first implementation.
INSERT INTO finance.payment_gateways (name, adapter, config, active)
VALUES ('paystack', 'PaystackGateway', '{"charge_currencies":["NGN","USD"]}'::jsonb, true)
ON CONFLICT (name) DO NOTHING;

-- Public scholarship catalogue.
INSERT INTO finance.scholarship_catalogue (code, name, type, description, eligibility, opens_on, closes_on, fund_source)
VALUES
  ('ISOA-NEED-2027', 'InnovaSci Need-based Scholarship 2027', 'need',
   'Support for applicants who cannot meet the full fee.', '{"max_household_income_ngn":1200000}'::jsonb,
   DATE '2027-01-01', DATE '2027-06-30', 'institutional'),
  ('ISOA-MERIT-2027', 'InnovaSci Merit Scholarship 2027', 'merit',
   'Award for an outstanding academic record.', '{"min_previous_result_pct":80}'::jsonb,
   DATE '2027-01-01', DATE '2027-06-30', 'institutional')
ON CONFLICT (code) DO NOTHING;
