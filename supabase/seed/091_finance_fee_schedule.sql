-- F: the launch fee schedule, the rate card and the retainers, all as data (D12, D13, D82, D87, D91).

insert into finance.fee_lines (scope_type, scope_id, level, intake_id, currency, amount, tax_category,
                               tax_rate, tax_inclusive, jurisdiction, effective_from, version_no,
                               created_by, reason)
select 'academy', null, v.level, null, v.currency, v.amount, 'to_be_confirmed', 0, false, 'NG',
       current_date, 1, null,
       'Launch schedule: 50,000 naira and 60 dollars per level (D82, D91)'
from (values
  ('beginner'::catalogue.level_code, 'NGN'::char(3), 50000::numeric),
  ('intermediate'::catalogue.level_code, 'NGN'::char(3), 50000::numeric),
  ('advanced'::catalogue.level_code, 'NGN'::char(3), 50000::numeric),
  ('beginner'::catalogue.level_code, 'USD'::char(3), 60::numeric),
  ('intermediate'::catalogue.level_code, 'USD'::char(3), 60::numeric),
  ('advanced'::catalogue.level_code, 'USD'::char(3), 60::numeric)
) as v(level, currency, amount)
where not exists (
  select 1 from finance.fee_lines f
   where f.scope_type = 'academy' and f.level = v.level and f.currency = v.currency
);

insert into finance.rate_cards (item, base, per_student, effective_from)
select v.item, v.base, v.per_student, current_date
from (values
  ('instructor', 50000::numeric, 1000::numeric),
  ('instructor_light', 30000::numeric, 0::numeric),
  ('mentor', 35000::numeric, 1000::numeric),
  ('marking', 2500::numeric, 0::numeric),
  ('moderation', 2000::numeric, 0::numeric),
  ('invigilation', 5000::numeric, 0::numeric),
  ('build_fee', 50000::numeric, 0::numeric)
) as v(item, base, per_student)
where not exists (
  select 1 from finance.rate_cards r where r.item = v.item and r.effective_from = current_date
);

insert into finance.retainers (role_type, amount, tier, effective_from)
select v.role_type, v.amount, 'A', current_date
from (values
  ('AcademicDirector'::core.role_type, 150000::numeric),
  ('ProgrammeLead'::core.role_type, 180000::numeric),
  ('ExaminationOfficer'::core.role_type, 150000::numeric),
  ('Registrar'::core.role_type, 150000::numeric),
  ('AdmissionOfficer'::core.role_type, 120000::numeric),
  ('FinanceOfficer'::core.role_type, 120000::numeric),
  ('CurriculumQualityLead'::core.role_type, 150000::numeric),
  ('SystemAdmin'::core.role_type, 250000::numeric),
  ('Support'::core.role_type, 60000::numeric),
  ('CareerServicesOfficer'::core.role_type, 80000::numeric),
  ('AlumniCommsOfficer'::core.role_type, 80000::numeric)
) as v(role_type, amount)
where not exists (
  select 1 from finance.retainers r where r.role_type = v.role_type and r.effective_from = current_date
);
