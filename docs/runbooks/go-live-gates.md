# Go-live gates runbook

Owner: Academic Director with the Founder. Source: Master Prompt §22, held in `ops.gates`.

## What each gate opens

| Gate | Passing it allows |
| --- | --- |
| L1 | The registration number is shown on public pages |
| L3 | Real personal data in production; proctoring may be enabled |
| L4 | Payout batches, retainers and contracts |
| L5 | Student personal data may be collected |
| L6 | Applications open, when the lawyer's classification says registration is required |
| L7 | Non-Nigerian paid enrolment |
| L8a | Identity verification by provider instead of by hand |
| L8b | A proctored assessment may be scheduled |
| L8c | Offers and signed documents |
| L8d | Accounting export and payout rails |
| L8e | AI-generated video lessons |
| L9 | Applications open with the on-call rota covered |
| W1 | Applications open with reviewed course titles |
| W2 | The vector seal is used |

## How a gate is passed

1. The Academic Director or the Founder asks for the gate in the staff console with the evidence reference.
2. The other one confirms it. One person cannot do both, and the database refuses the attempt.
3. Both steps are written to the audit log.

## The opening rule

`ops.applications_open()` needs L1, L3, L5, L6, L7, L8a, L9 and W1. `ops.offers_open()` also needs L8c. No date is kept by lowering a gate.
