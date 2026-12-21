# Breach runbook

Owner: Data Protection Officer. Notifications go through the communications group's legal class.

## Contain, then assess

1. Contain: revoke the key, close the route, disable the account.
2. Assess: what data, whose, how many, and what risk. Record it on the breach row.
3. Decide notification. The NDPC is notified within 72 hours when the law requires it. Affected people are told without undue delay when the risk is high.
4. Record every notice with `ops.breach_notified(reference, 'ndpc')` or `'individuals'`. `ops.v_breaches_due` shows a breach past 72 hours without a notice.
5. Close the breach only after the post-incident review is filed.

## What is never done

- A breach is never closed without a decision on notification, even when the decision is "no notice needed", and that reason is written on the row.
- Personal data from a live incident is never copied into a chat or a ticket.
