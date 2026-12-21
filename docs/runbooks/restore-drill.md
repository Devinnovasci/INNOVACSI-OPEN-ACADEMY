# Restore drill runbook

Owner: System Admin. Frequency: every 6 months. Targets: recover within 4 hours, lose at most 1 hour.

## Before

1. Confirm the point-in-time recovery window is active (weekly `pitr_check` row in `ops.backup_runs`).
2. Confirm the last nightly logical dump and bucket sync are `ok`.
3. Create a scratch Supabase project. Never restore over production.

## During

1. Restore the production point-in-time state to the scratch project at a chosen minute.
2. Restore the storage buckets from the second provider into the scratch project.
3. Run the smoke suite: sign in, open a programme, save an answer, submit, verify a certificate.
4. Re-ingest one recorded lesson into Cloudflare Stream.
5. Measure the time taken (RTO) and the data lost (RPO).

## After

1. Record the result with `ops.record_restore_drill(rto_minutes, rpo_minutes, evidence_ref, note)`. A drill passes only at 240 minutes or less and 60 minutes or less.
2. Delete the scratch project and its data the same day, and record `scratch_deleted_at`.
3. If the drill fails, the System Admin opens a P1 and the next drill is scheduled within 30 days.
