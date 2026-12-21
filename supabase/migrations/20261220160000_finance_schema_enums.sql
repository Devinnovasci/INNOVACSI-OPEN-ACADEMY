-- F: the finance schema and its enums (Pack S2: one schema per group).
-- Money is never a number in code: fees, rates, caps and thresholds are rows (D82, S8).

create schema if not exists finance;

create type finance.fee_scope as enum ('academy', 'domain', 'family', 'level', 'intake');

create type finance.tax_category as enum ('to_be_confirmed', 'vat_exempt', 'vat_standard', 'withholding');

create type finance.invoice_status as enum ('open', 'paid', 'void', 'credited');

create type finance.gateway as enum ('paystack', 'manual_transfer', 'sponsor_link');

create type finance.payment_method as enum ('card', 'manual_transfer', 'sponsor_link');

create type finance.payment_status as enum ('pending', 'confirmed', 'failed', 'abandoned', 'refunded', 'disputed');

create type finance.proof_status as enum ('pending', 'verified', 'rejected');

create type finance.dispute_status as enum ('open', 'evidence_sent', 'won', 'lost');

create type finance.reconciliation_status as enum ('open', 'resolved');

create type finance.refund_band as enum ('full', 'half', 'none');

create type finance.refund_status as enum ('approved', 'paid', 'refused');

create type finance.credit_source as enum ('duplicate_payment', 'leave', 'provisional_fail', 'referral',
                                            'consolidation', 'gift');

create type finance.credit_status as enum ('open', 'applied', 'expired', 'void');

create type finance.scholarship_type as enum ('need', 'merit', 'sponsor');

create type finance.scholarship_status as enum ('draft', 'submitted', 'reviewed', 'decided', 'ratified',
                                                'refused', 'withdrawn');

create type finance.review_step as enum ('admission', 'finance', 'committee', 'director');

create type finance.review_decision as enum ('approved', 'refused');

create type finance.promotion_kind as enum ('percent', 'fixed');

create type finance.payable_kind as enum ('teaching', 'mentor', 'marking', 'moderation', 'invigilation',
                                          'build_fee', 'retainer');

create type finance.payable_status as enum ('due', 'in_batch', 'paid', 'void');

create type finance.batch_status as enum ('prepared', 'approved', 'paid', 'cancelled');

create type finance.funding_source as enum ('institutional', 'sponsor', 'gift');

create type finance.terms_kind as enum ('refund', 'deferment', 'postponement', 'scholarship');

create type finance.contract_kind as enum ('services', 'employment', 'to_be_confirmed');

comment on schema finance is
  'Group F: the fee schedule, invoices, payments, refunds, credits, scholarships, promotions, pay and cost (D12, D13, D82).';

comment on type finance.fee_scope is
  'A fee may be set for the Academy, a Domain, a family, a level or an intake; the most specific rule wins (D82).';
