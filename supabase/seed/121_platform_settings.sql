-- Group J: the portal settings of the UX and performance targets (J §10, §4, §12).
-- Budgets and thresholds are data, so CI reads them from here and no limit is hardcoded.
insert into core.settings (key, value, value_type, owner_role, default_value, description) values
  ('portal.js_budget_learn_kb', '200'::jsonb, 'integer', 'SuperAdmin', '200'::jsonb,
   'Initial JavaScript budget for learn pages, KB compressed (J §10).'),
  ('portal.js_budget_exam_kb', '150'::jsonb, 'integer', 'SuperAdmin', '150'::jsonb,
   'Initial JavaScript budget for the exam client, KB compressed (J §10).'),
  ('portal.js_budget_public_kb', '120'::jsonb, 'integer', 'SuperAdmin', '120'::jsonb,
   'Initial JavaScript budget for a public page, KB compressed (J §10).'),
  ('portal.low_bandwidth_default', 'false'::jsonb, 'boolean', 'SuperAdmin', 'false'::jsonb,
   'Whether the player starts in data-saver mode for new students (J §6, CF9).'),
  ('portal.axe_blocking_impact', '"serious"'::jsonb, 'string', 'SuperAdmin', '"serious"'::jsonb,
   'The lowest axe impact that blocks a merge (J §4).'),
  ('portal.min_contrast_ratio', '4.5'::jsonb, 'number', 'SuperAdmin', '4.5'::jsonb,
   'Minimum contrast for body text; large text and components use 3.0 (J §4, D86).'),
  ('portal.time_zone_label_required', 'true'::jsonb, 'boolean', 'SuperAdmin', 'true'::jsonb,
   'Whether every time shown carries its zone label (J §4, D58).'),
  ('portal.offline_queue_minutes', '30'::jsonb, 'minutes', 'SuperAdmin', '30'::jsonb,
   'How long a queued forum post or lesson note waits before it is discarded (J §6, CF9).'),
  ('portal.session_idle_minutes', '60'::jsonb, 'minutes', 'SuperAdmin', '60'::jsonb,
   'Idle time before a portal session is ended (J §11).')
on conflict (key) do nothing;
