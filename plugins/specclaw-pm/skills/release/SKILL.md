---
description: Use when planning a release, changing what is in it, running its go/no-go, marking it released or drafting customer release notes.
---

# specclaw-pm release

**First, run** `specclaw-ensure-init .specclaw` — idempotently creates `.specclaw/` if it does not exist.

A release groups changes and PM items under one version and target date. Every write goes through
`specclaw-pm`, and each one regenerates `.specclaw/releases.json`, which One Global Portal PSA reads.

| Intent | Command |
|---|---|
| plan | `specclaw-pm release new .specclaw <version> [--target YYYY-MM-DD] [--billing-milestone yes\|no]` |
| scope | `specclaw-pm release add .specclaw <version> <change-or-item>` · `release remove ...` |
| status | `specclaw-pm release status .specclaw <version> planning\|frozen\|released` |
| notes | `specclaw-pm release notes .specclaw <version>` |
| rebuild json | `specclaw-pm releases-json .specclaw [--import]` |

- **Billing milestone** depends on the project: ask whether this release triggers an invoice. Money
  itself stays in PSA; notes never carry hours, billable flags or cost.
- **Go / no-go:** the checklist lives in `release.md`. Tick boxes only when the user confirms each.
  `released` is refused while a box is open; use `--force "<reason>"` only on the user's word.
- **Notes** list the scoped changes and the done items marked `Client visible: yes`. Offer to set
  `client-visible` on items the user wants customers to see.
- **Existing `releases.json`:** if the project already has a hand-written one and no `releases/`
  folder, `releases-json` refuses to overwrite it. Offer `--import` to turn it into `release.md` folders.
