# Key rotation runbook

Owner: System Admin. Review: every 90 days, and on any suspicion.

## Every 90 days

1. Rotate the service-role key. New key first, then redeploy every app and Edge Function, then revoke the old key.
2. Rotate the Supabase Management API token. Tokens are scoped, personal, and stored in the System Admin's vault.
3. Rotate the Cloudflare R2 keys used by the nightly backup.
4. Rotate the SMTP password with the provider, then update the Edge Function secret.
5. Record each rotation in `ops.job_heartbeats` with job `key-rotation`.

## On suspicion

1. Revoke first, investigate second. Revoking is always safe; leaving a key live is not.
2. If a key may have reached a log, rotate every key in the same family.
3. If personal data may have been reached, open a breach (`ops.log_breach`).

## Never

- A key in the repository, in a screenshot, or in a prompt.
- The service-role key in the browser. Every browser call uses the anonymous key and RLS.
