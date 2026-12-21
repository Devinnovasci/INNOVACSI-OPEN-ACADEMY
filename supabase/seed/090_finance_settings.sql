-- F: every figure of Sub-Master F is a setting with an owner role (Pack S8, "nothing hardcoded").

insert into core.settings (key, value, value_type, owner_role, default_value, validation, description)
values
  -- The fee (D12, D82, D91)
  ('finance.fee_level_ngn', '50000', 'number', 'FinanceOfficer', '50000', '{"min": 0}',
   'The naira fee for each level; the programme fee is three level lines (D12, D82).'),
  ('finance.fee_level_usd', '60', 'number', 'FinanceOfficer', '60', '{"min": 0}',
   'The fixed dollar price for a level for a student paying from abroad (D91).'),
  ('finance.fee_change_approval_pct', '20', 'percent', 'AcademicDirector', '20', '{"min": 0, "max": 100}',
   'A fee change above this share needs the Academic Director''s approval (D82).'),
  ('finance.installment_lead_days', '7', 'days', 'FinanceOfficer', '7', '{"min": 0, "max": 60}',
   'An installment falls due this many days before its level starts (D12).'),
  ('finance.reminder_days', '[7, 3, 1]', 'json', 'FinanceOfficer', '[7, 3, 1]', '{}',
   'Reminder days before an installment is due (D12).'),
  ('finance.access_restrict_days', '3', 'days', 'FinanceOfficer', '3', '{"min": 0, "max": 30}',
   'Access becomes restricted this many days after the due date (D12).'),
  ('finance.terms_version', '"2026-12-20"', 'string', 'FinanceOfficer', '"2026-12-20"', null,
   'The version of the refund, deferment and postponement terms accepted before payment (D78).'),

  -- Refunds, deferment, repeat (D53, D81)
  ('finance.refund_half_weeks', '2', 'integer', 'FinanceOfficer', '2', '{"min": 1, "max": 12}',
   'The 50% refund band runs for this many weeks from the level start (D53).'),
  ('finance.refund_payout_days', '10', 'days', 'FinanceOfficer', '10', '{"min": 1, "max": 30}',
   'A refund returns to the original payment method within this many working days (D53).'),
  ('finance.repeat_fee_pct', '50', 'percent', 'FinanceOfficer', '50', '{"min": 0, "max": 100}',
   'A repeater pays this share of the level fee (D81).'),
  ('finance.supplementary_fee_ngn', '0', 'number', 'FinanceOfficer', '0', '{"min": 0}',
   'A supplementary resubmission carries no fee by default (D54, D81).'),
  ('finance.leave_price_lock_months', '12', 'integer', 'FinanceOfficer', '12', '{"min": 1, "max": 24}',
   'On leave the paid installment is held and the price lock holds this long (C).'),
  ('finance.credit_expiry_months', '12', 'integer', 'FinanceOfficer', '12', '{"min": 1, "max": 36}',
   'A credit expires this many months after issue (D77).'),

  -- Payments and reconciliation (CF7, D85)
  ('finance.manual_proof_days', '2', 'days', 'FinanceOfficer', '2', '{"min": 1, "max": 10}',
   'A manual transfer proof is verified within this many working days (CF7).'),
  ('finance.gateway_poll_minutes', '15', 'minutes', 'SystemAdmin', '15', '{"min": 5, "max": 60}',
   'A missed gateway event is recovered by a polling check this often (CF7).'),
  ('finance.chargeback_access_days', '7', 'days', 'FinanceOfficer', '7', '{"min": 0, "max": 30}',
   'Access is unchanged for this long while a dispute is open (CF7).'),
  ('finance.tax_retention_years', '6', 'integer', 'FinanceOfficer', '6', '{"min": 1, "max": 10}',
   'Tax records are kept this many years (D78).'),
  ('finance.fiscal_year_start_month', '1', 'integer', 'FinanceOfficer', '1', '{"min": 1, "max": 12}',
   'The month a fiscal year starts, used by the gap-free numbering (CF7).'),

  -- Scholarships (D36)
  ('finance.scholarship_ad_threshold_ngn', '75000', 'number', 'AcademicDirector', '75000', '{"min": 0}',
   'An award above this amount carries the Academic Director''s personal approval (D36).'),
  ('finance.scholarship_budget_pct', '10', 'percent', 'AcademicDirector', '10', '{"min": 0, "max": 100}',
   'Total awards in an intake stay within this share of the intake fee revenue (D36).'),

  -- Promotions, group rates, referrals (CF10, D37, D77)
  ('finance.promotion_ad_threshold_pct', '20', 'percent', 'AcademicDirector', '20', '{"min": 0, "max": 100}',
   'A promotion above this share needs the Academic Director''s approval (CF10).'),
  ('finance.referral_credit_ngn', '5000', 'number', 'FinanceOfficer', '5000', '{"min": 0}',
   'The fee credit a referrer earns (D37).'),
  ('finance.referral_credit_limit_per_intake', '5', 'integer', 'FinanceOfficer', '5', '{"min": 0, "max": 50}',
   'A referrer earns at most this many credits per intake (D77).'),

  -- Pay (D13, D87, D88)
  ('finance.light_mode_students', '8', 'integer', 'FinanceOfficer', '8', '{"min": 1, "max": 30}',
   'A run under this many students uses light mode and the flat instructor fee (D74).'),
  ('finance.scarcity_premium_pct', '50', 'percent', 'FinanceOfficer', '50', '{"min": 0, "max": 100}',
   'The most that may be added to a course''s fixed fee as a scarcity premium (§9).'),
  ('finance.build_fee_overdue_months', '12', 'integer', 'FinanceOfficer', '12', '{"min": 1, "max": 24}',
   'A build fee is overdue this many months after the course is confirmed (D88).'),
  ('finance.retainer_tier_a_total', '1750000', 'number', 'FinanceOfficer', '1750000', '{"min": 0}',
   'The monthly fixed cost of tier A as listed in D87.'),
  ('finance.retainer_tier_a_founder_unpaid', '1350000', 'number', 'FinanceOfficer', '1350000', '{"min": 0}',
   'The monthly fixed cost of tier A with the Founder''s roles unpaid (D87, D90).'),
  ('finance.retainer_tier_b_extra', '160000', 'number', 'FinanceOfficer', '160000', '{"min": 0}',
   'What tier B adds to the monthly fixed cost (D87).'),
  ('finance.contract_gate_open', 'false', 'boolean', 'FinanceOfficer', 'false', null,
   'No contract is signed until the accountant advises (Gate L4).'),
  ('finance.payout_gate_open', 'false', 'boolean', 'FinanceOfficer', 'false', null,
   'No payout is made until the payout rail passes Gate L8d (CF7).')
on conflict (key) do nothing;
