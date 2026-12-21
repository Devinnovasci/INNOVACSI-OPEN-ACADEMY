# Register review runbook

Owner: Data Protection Officer. Review: each row carries its own `review_on` date.

## Monthly

1. Open `/privacy` in the staff console and read `ops.v_registers_due`. Every row inside 30 days is listed.
2. For each processing row, confirm the purpose, the categories and the retention still match the system.
3. For each transfer row, confirm the processor is still used, the country is right, and the safeguard is current. A new processor needs a new row before any personal data reaches it.
4. For each DPIA, confirm the signature and the review date. Proctoring, at-risk analytics, AI-generated video and accommodation or scholarship data each need a signed DPIA before launch.

## Retention

1. Read `ops.retention_rules` against the confirmed periods. The live-session record is 12 months, exam recordings 6 months, exam instances 24 months.
2. The nightly sweep writes counts only to `ops.deletion_log`. Read the counts; never the content.
3. An erasure or retention deletion needs the Data Protection Officer's sign-off before it and the System Admin's confirmation after it.
