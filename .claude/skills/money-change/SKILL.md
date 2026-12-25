---
name: money-change
description: "Lists the failures to test for anything that moves, records, or reports money: bills, payments, refunds, cash reports, fiscal receipts, the till. Use with new-feature, new-endpoint, or db-change when a change touches one of these."
---

# Money change (always Tier 4)

Reviews and late checks keep finding the same failures here. Write down the answer to each question **before** you build, and a test for each one that applies.

| What happens | What must be true |
| :--- | :--- |
| **Repeat**: the same request twice, also after the first answer was lost | One effect. A retry carries the same idempotency key; a changed request gets a new one |
| **At once**: two people, or a person and a worker, act on one bill | One wins, and the other hears why. A save says what it saw before |
| **Stop**: the server stops between a call to an outside service and the save | After a restart it asks the service, or waits for a person. It never just sends again |
| **Unclear**: a timeout, or an answer nobody understands | "Unknown" is shown to a person. It is not "failed", "empty", or "done" |
| **Late**: money arrives after a cancel, after staff took it, or on a closed bill | It is recorded and somebody is told. Nothing is paid twice |
| **Reverse**: an undo, a refund, or a reopened bill, before and after this change's step | Every "already done, so success" answer still holds. Sums may have negative parts |
| **Restore**: yesterday's backup comes back, but the till and the payment service know about today | Nothing goes out a second time by itself |
| **Update**: an older server runs next to the new tables, or old rows lack the new column | Both work, or the PR says why it can't happen |

Then follow the same amount through every place that shows it: the bill, the cash report, the statistics, the receipt, and what the guest sees. They have to agree.

`scripts/test_deploy.sh` restores a backup in CI. If your change keeps a queue, or a state that an outside service also knows, extend it.

In the PR, add one line for `pr_gate.py`: `Money cases: <each word in bold above, with its test, or why it can't happen>`. That makes the PR Tier 4, also outside the Tier 4 paths. If the check asks for the line but your change touches no amount, write `Money cases: none, <why>`.
