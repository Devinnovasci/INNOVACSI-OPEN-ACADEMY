-- 0019: opt-in entry-level lock for direct-entry runs.
-- Existing runs default to false, so current behaviour is unchanged.
ALTER TABLE academic.level_runs
  ADD COLUMN IF NOT EXISTS enforce_entry_level boolean NOT NULL DEFAULT false;

CREATE OR REPLACE FUNCTION admissions.enforce_entry_level_lock()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_level academic.level;
  v_kind academic.run_kind;
  v_enforce boolean;
BEGIN
  SELECT lr.level, lr.kind, lr.enforce_entry_level
    INTO v_level, v_kind, v_enforce
  FROM academic.level_runs lr
  WHERE lr.id = NEW.level_run_id;

  IF COALESCE(v_enforce, false)
     AND (v_kind <> 'direct_entry' OR NEW.entry_level <> v_level) THEN
    RAISE EXCEPTION 'This run only accepts % direct-entry applications', v_level
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_entry_level_lock';
  END IF;

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_entry_level_lock ON admissions.applications;
CREATE TRIGGER trg_entry_level_lock
  BEFORE INSERT OR UPDATE OF level_run_id, entry_level ON admissions.applications
  FOR EACH ROW EXECUTE FUNCTION admissions.enforce_entry_level_lock();

CREATE OR REPLACE FUNCTION admissions.enforce_entry_level_lock_decision()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_app admissions.applications;
  v_run academic.level_runs;
BEGIN
  SELECT * INTO v_app FROM admissions.applications WHERE id = NEW.application_id;
  IF NOT FOUND THEN
    RETURN NEW;
  END IF;

  SELECT * INTO v_run FROM academic.level_runs WHERE id = v_app.level_run_id;
  IF NOT FOUND THEN
    RETURN NEW;
  END IF;

  IF COALESCE(v_run.enforce_entry_level, false)
     AND (v_run.kind <> 'direct_entry' OR v_app.entry_level <> v_run.level) THEN
    RAISE EXCEPTION 'This run only accepts % direct-entry applications', v_run.level
      USING ERRCODE = 'check_violation', CONSTRAINT = 'chk_entry_level_lock';
  END IF;

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_entry_level_lock_decision ON admissions.decisions;
CREATE TRIGGER trg_entry_level_lock_decision
  BEFORE INSERT ON admissions.decisions
  FOR EACH ROW EXECUTE FUNCTION admissions.enforce_entry_level_lock_decision();

REVOKE EXECUTE ON FUNCTION admissions.enforce_entry_level_lock() FROM authenticated, PUBLIC;
REVOKE EXECUTE ON FUNCTION admissions.enforce_entry_level_lock_decision() FROM authenticated, PUBLIC;
