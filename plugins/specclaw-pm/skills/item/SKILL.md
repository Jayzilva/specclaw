---
description: Use when creating, updating, logging hours on, closing or dropping one PM work item (spike, KT, meeting, release plan, customer release, support).
---

# specclaw-pm item

**First, run** `specclaw-ensure-init .specclaw` — idempotently creates `.specclaw/` if it does not exist.

One item at a time. Every write goes through `specclaw-pm`; never edit `item.md` by hand except to
fill in its body sections (findings, decisions, sign-off lines), which are the item's evidence.

| Intent | Command |
|---|---|
| create | `specclaw-pm item new .specclaw <type> "<title>" [--release V] [--owner @h] [--due D] [--estimate 4h] [--billable yes\|no] [--link X]... [--mode M] [--capacity N%]` |
| change a field | `specclaw-pm item set .specclaw <id> <field> <value>` (status, release, owner, due, billable, client-visible, links, mode, capacity, estimate) |
| log hours | `specclaw-pm item log .specclaw <id> <hours> "<note>" [--who @h] [--date D]` |
| close | `specclaw-pm item close .specclaw <id>` |
| drop | `specclaw-pm item drop .specclaw <id> "<reason>"` |
| one client meeting of a series | `specclaw-pm item occur .specclaw <series-id> "<title>" --date D` |
| look | `specclaw-pm item show .specclaw <id>` · `specclaw-pm item list .specclaw [--type] [--release] [--status]` |

- **Creating a meeting:** ask which mode (`series`, `occurrence`, `series+client`, `capacity`), one line
  each, with `pm.meetings.mode` as the default.
- **Billable:** show the default the item will get and let the user override it. It is copied onto the
  item at creation, so later config edits never change it.
- **Closing:** each type has a done check (spike: a Decision; KT: `Signed off:`; release plan:
  `Approved:`; customer release: `Client accepted:`; support: a Resolution; other: an Outcome). When
  `close` exits 1, tell the user exactly what evidence is missing and offer to write it. Use
  `--force "<reason>"` only when the user asks to close without evidence.
- Hours accept `2h`, `1.5 h`, `45m`, `45 min`.
