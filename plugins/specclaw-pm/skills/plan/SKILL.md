---
description: Use when a project or change needs its non-dev work planned (spikes, KT, meetings, release planning, customer releases, support) alongside the technical plan.
---

# specclaw-pm plan

**First, run** `specclaw-ensure-init .specclaw` — idempotently creates `.specclaw/` if it does not exist.

Plan the PM side of a change, or of the whole project when no change is named. Technical scope keeps
its own path (`/specclaw:propose`, `/specclaw:plan`); this runs beside it. All writes go through
`specclaw-pm`. Never edit `item.md`, `release.md`, `releases.json` or `BOARD.md` by hand.

1. **Read the scope.** With a change: its `proposal.md` (or lean `change.md`) and `tasks.md`. Without
   one: `.specclaw/context.md` and `specclaw-pm item list .specclaw` plus the `releases/` folder, so
   you do not suggest what already exists.
2. **Human steps (with a change).** Run `specclaw-pm steps init .specclaw <change>` (add `--profile P`
   when the user names one) and `specclaw-pm steps show .specclaw <change>`. Ask once which steps to
   skip (with a reason), add, or give another owner, and apply the answers with `specclaw-pm steps`.
   Skip this when `.specclaw/steps/<change>.md` already exists.
2b. **Suggest items.** One line each: type, title, why it is needed, estimate, billable default. Types:
   `spike` (an open question with a timebox), `kt` (handover in or out), `meeting` (ceremonies, client
   syncs, workshops, demos), `release-plan`, `customer-release`, `support`, `other`. Billable defaults
   come from the `pm:` block in `config.yaml` (KT and meetings ship non-billable); say so, and let the
   user override per item, because billing depends on the project.
3. **Ask the user to pick** which items to create, and to correct titles, owners, estimates, release
   and billable. Ask once, as one list.
4. **For each meeting, ask the tracking mode**, showing all four with one line each:
   - `series`: one item per recurring meeting; each occurrence is an hours line (standups, ceremonies).
   - `occurrence`: one item per meeting, with agenda, decisions and actions (client meetings, workshops, demos).
   - `series+client`: a series item; client-facing occurrences also get their own linked item.
   - `capacity`: no items; a reserved share per person (e.g. 10%) shown on the board.
   The project default is `pm.meetings.mode`; offer it as the default answer.
5. **Create** each chosen item:
   `specclaw-pm item new .specclaw <type> "<title>" --link <change> [--release V] [--owner @h] [--due YYYY-MM-DD] [--estimate 4h] [--billable yes|no] [--mode M] [--capacity N%]`
   Without a change, omit `--link`.
6. **Releases.** If the user names a release that does not exist, offer `/specclaw-pm:release` to
   create it, then `specclaw-pm release add .specclaw <version> <id>` for each item.
7. **Show the board:** `specclaw-pm board .specclaw`, then show the section for the change's release.
