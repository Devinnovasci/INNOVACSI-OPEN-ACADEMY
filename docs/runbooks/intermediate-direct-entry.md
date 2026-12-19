# Intermediate direct entry

The direct-entry entry-level lock is **opt-in per run**. Existing runs default to `false`, so their current behaviour is unchanged.

## Enable it on the run

```text
UPDATE academic.level_runs
SET kind = 'direct_entry',
    level = 'intermediate',
    enforce_entry_level = true
WHERE id = '<run-id>';
```

## What the lock does

When `enforce_entry_level = true`:

- an application must have `entry_level` equal to the run's `level` (for example `intermediate`);
- the run's `kind` must be `direct_entry`;
- the same check runs again when the decision is recorded.

The application is rejected with `chk_entry_level_lock` if either condition fails.

## Normal flow

1. Create or update the run as `kind = 'direct_entry'`, `level = 'intermediate'`, `enforce_entry_level = true`.
2. Start the application with `entry_level = 'intermediate'`.
3. Upload `direct_entry_evidence`.
4. The Programme Lead for the family signs off; the decision is admitted.
5. `admissions.advanced_standing` records the skipped beginner level.

## What is not changed

- Existing `new_beginner`, `continuity` and `repeat` runs keep `enforce_entry_level = false` and behave exactly as before.
- No existing application or decision is modified.
- The guard is a new nullable/defaulted column plus two triggers; it does not replace `admissions.start_application` or `admissions.decide`.
