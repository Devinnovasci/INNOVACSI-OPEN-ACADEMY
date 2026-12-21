# Incident runbook

Owner: System Admin. Second line: Founder. Review: every 6 months, or after any P1.

## Severity

| Severity | Meaning | Response |
| --- | --- | --- |
| P1 | Platform or exams unavailable, or a data breach is suspected | Acknowledge within 15 minutes, update every 30 minutes |
| P2 | A named service degraded, one cohort affected | Acknowledge within 1 hour |
| P3 | Single user or cosmetic | Next working day |
| P4 | Question or observation | Next working day |

## Steps

1. Open the incident in the staff console (`/ops`), which writes `ops.incidents`.
2. Acknowledge it. A P1 acknowledgement later than 15 minutes shows in `ops.v_incidents_due` as `p1_ack_late`.
3. If the incident touches an exam, follow the assessment group's procedure and send the student notice from the communications group.
4. If personal data may be involved, the Data Protection Officer opens a breach (`ops.log_breach`) and follows `breach.md`.
5. Resolve the incident. A post-incident review is due within 5 working days; record its reference with the resolve step.
6. Put the review in the repository, not in a chat.

## Degraded modes

- SMS fails: the pipeline falls back to email and in-portal alerts.
- The conferencing provider fails: live sessions move to the adapter's second provider or a recorded session.
- The database is read-only: exams continue only from the cached paper and saved answers; nothing new is started.
