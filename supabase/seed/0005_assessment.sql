-- Seed data for SM-E: assessment, results and integrity settings.
-- The bank key is a local test value; production uses Supabase Vault.

SELECT set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-000000000001', false),
       set_config('request.jwt.claim.role', 'authenticated', false);

INSERT INTO platform.settings (key, value, scope_type, scope_id, effective_from, set_by, reason)
SELECT v.key, v.value, NULL, NULL, now(), '00000000-0000-0000-0000-000000000001',
       'SM-E seed default'
FROM (VALUES
  ('assessment.weights.monthly_tests', '20'::jsonb),
  ('assessment.weights.project', '40'::jsonb),
  ('assessment.weights.final', '40'::jsonb),
  ('assessment.pass.overall', '50'::jsonb),
  ('assessment.pass.project', '50'::jsonb),
  ('assessment.band.distinction', '70'::jsonb),
  ('assessment.band.merit', '60'::jsonb),
  ('assessment.band.pass', '50'::jsonb),
  ('assessment.exam.question_count', '10'::jsonb),
  ('assessment.exam.duration_min', '90'::jsonb),
  ('assessment.exam.slot_capacity', '30'::jsonb),
  ('assessment.exam.retention_days', '730'::jsonb),
  ('assessment.evidence.retention_days', '180'::jsonb),
  ('assessment.evidence.face_still_interval_s', '300'::jsonb),
  ('assessment.remark.window_days', '5'::jsonb),
  ('assessment.supplementary.window_days', '14'::jsonb),
  ('assessment.final.window_days', '21'::jsonb),
  ('assessment.moderation.distinction_min', '70'::jsonb),
  ('assessment.moderation.borderline_min', '45'::jsonb),
  ('assessment.moderation.borderline_max', '55'::jsonb),
  ('assessment.moderation.random_pct', '10'::jsonb),
  ('assessment.moderation.min_sample', '5'::jsonb),
  ('assessment.moderation.tolerance', '5'::jsonb),
  ('assessment.moderation.tolerance_ratio', '0.2'::jsonb),
  ('assessment.marking.max_section', '30'::jsonb),
  ('assessment.marking.days', '7'::jsonb),
  ('assessment.extenuating.window_days', '5'::jsonb),
  ('assessment.extenuating.decision_days', '3'::jsonb),
  ('assessment.extenuating.max_per_level', '2'::jsonb),
  ('assessment.extenuating.extension_days', '7'::jsonb),
  ('assessment.incident.threshold_min', '15'::jsonb),
  ('assessment.identity.face_match_enabled', 'false'::jsonb),
  ('assessment.similarity.provider', '"internal"'::jsonb),
  ('assessment.ai.oral_check_min', '10'::jsonb),
  ('assessment.milestone.extension_days', '3'::jsonb),
  ('assessment.conduct.panel_days', '10'::jsonb),
  ('assessment.conduct.appeal_days', '15'::jsonb),
  ('assessment.exam.load_sessions', '990'::jsonb),
  ('assessment.exam.load_multiplier', '1.5'::jsonb),
  ('assessment.bank.key', '"local-test-bank-key"'::jsonb)
) AS v(key, value)
WHERE NOT EXISTS (
  SELECT 1 FROM platform.settings s
  WHERE s.key = v.key AND s.scope_type IS NULL AND s.scope_id IS NULL
);

-- The CF15 load-test record: 990 concurrent sessions at 1.5 times.
-- Guarded so re-running the seed does not add duplicate load-test rows.
DO $seed_load_test$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM platform.load_tests
    WHERE evidence = 'SM-E synthetic CF15 exam load test: 990 sessions at 1.5 times'
  ) THEN
    PERFORM platform.record_load_test(
      1485,
      500,
      0.1,
      'SM-E synthetic CF15 exam load test: 990 sessions at 1.5 times'
    );
  END IF;
END
$seed_load_test$;
