# Proposal: specclaw-pm: a planning layer for non-dev work and releases

**Created:** 2026-12-07
**Status:** 🟡 Draft

## Problem

specclaw tracks one kind of work: a code change (proposal → spec → design → tasks → build → verify → pr).
A real project plan also holds work that has no code to build or verify: spikes, knowledge transfer (KT),
recurring meetings and ceremonies, release planning, customer releases, support. Today that work lives in
Jira or nowhere, so:

- the board built from `.specclaw/` shows only technical work, and a team cannot drop Jira for planning;
- hours spent on KT, meetings and releases are invisible to cost tracking (a part-time Tech Lead's 50% is
  often mostly this);
- releases exist only as a severity gate (`specclaw-sync release`) and as a hand-written
  `.specclaw/releases.json` that downstream tools (One Global Portal PSA) read. specclaw has no release
  entity, scope, go/no-go or notes.

## Proposed Solution

A new add-on plugin, **`specclaw-pm`**, next to `specclaw-bf` and `specclaw-sync`. It adds a planning layer
*above* changes and leaves the core lifecycle untouched:

```
Release   .specclaw/releases/<version>/release.md
 └─ Item  .specclaw/items/<NNN>-<type>-<slug>/item.md        (non-dev work, typed)
 └─ Change .specclaw/changes/<NNN>-<slug>/                   (dev work, unchanged; linked by name)
```

**1. Typed work items.** Each item is one folder with `item.md` (bold-field header lines, the same style as
`status.md`, read with grep/awk, no YAML library) plus a per-type body:

| Type | Body sections | Done when |
|---|---|---|
| `spike` | Question · Timebox · Options · Findings · Decision (may name a follow-up change) | Decision recorded |
| `kt` | From / To · Topics · Sessions · Material links · Checklist | Receiver sign-off line present |
| `meeting` | One item per **series** (standup, sprint review, client sync), cadence, attendees; occurrences are hour-log lines, never separate items | Series closed |
| `release-plan` | Scope · Dates · Risks · Go/no-go checklist | Plan approved |
| `customer-release` | Release · UAT sign-off · Deploy record · Notes link | Client acceptance line present |
| `support` | Report · Resolution | Resolved |
| `other` | Goal · Outcome | Outcome written |

Common header fields: `Type`, `Status` (`todo | doing | blocked | done | dropped`), `Release`, `Owner`,
`Due`, `Billable` (`yes | no`), `Links` (change names, other items), and the plan line PSA already parses,
`Estimate: 4h · Actual: 3h`. Optional `- [ ] \`T1\`` checklists are counted by core
`specclaw-parse-tasks --count`, the single task counter, which is not copied. Hours are logged as lines
`- YYYY-MM-DD · @handle · 1.5h · note` under `## Log`. Actual hours are the sum of those lines.

**2. Billing defaults (situational, overridable).** A `pm:` block in `config.yaml`:
`billable_default: yes`, plus per-type defaults that ship `kt: no`, `meeting: no`. Each item's
`Billable:` line wins. The default is written into the item at creation, so later config edits never
silently re-bill old items.

**3. Releases.** `release.md` per version: `Target` date, `Status` (`planning | frozen | released`),
`Billing milestone: yes | no` (situational per release), scope (changes + items), go/no-go checklist.
`specclaw-pm release notes <version>` writes `release-notes.md` from the linked changes' proposal titles
and the done items marked `Client visible: yes`. `specclaw-pm releases-json` regenerates
`.specclaw/releases.json` as a **superset** of the shape One Global Portal PSA reads today,
`{ releases: [{ version, target, changes }] }`, adding `status`, `billingMilestone` and `items`. PSA's
reader ignores unknown keys, so existing readers keep working.

**4. Board.** `specclaw-pm board` writes `.specclaw/BOARD.md`, one table per release (plus "Unplanned").
It shows changes (state from `state.json`, mapped to the same columns) and items together. Columns are
To do / Doing / Blocked / Done, and rows show type, owner, estimate / actual, billable.
`specclaw-pm board --json` prints the same data for tools (a PSA importer, a future dash section). It
follows `specclaw-update-status`'s rule: on a non-integration branch it writes to the git-path copy, not
the tracked file.

**5. Skills (verbs):**
- `/specclaw-pm:plan`: plan the PM side of a project or change: propose the non-dev items it needs
  (spikes, KT, meetings, release plan, customer release), show the list, write the approved ones.
- `/specclaw-pm:item`: create, update, log hours, close one item.
- `/specclaw-pm:release`: plan a release, add or remove scope, go/no-go, notes.
- `/specclaw-pm:board`: regenerate and show the board.

**6. Runs in parallel with technical planning.** Technical scope keeps its own path (propose → plan).
At the end of `/specclaw:plan`, after the tracker sync steps, core asks **once**: *"Plan PM tasks
(spikes, KT, meetings, releases) for this change too?"*. A yes runs `/specclaw-pm:plan` for the change.
A no is recorded with `specclaw-suggest --dismiss pm` style so the change is not asked again. The ask
fires only when `specclaw-pm` is on PATH (`command -v`, the same guard core already uses for sync).
This step is the one edit to core: two short lines in `references/full/plan.md` and
`skills/plan/SKILL.md`, plus an install hint in `hooks/session-start` when `.specclaw/items/` exists.

**7. Item numbers never touch changes.** Items have their own counter (`specclaw-pm next`), are shown as
`I-001`, and live under `items/`. `specclaw-next-change-number` and every core reader of `changes/`
never see them.

**8. Meeting tracking modes.** When a meeting is planned, `/specclaw-pm:plan` and `/specclaw-pm:item`
offer the user a choice, and the chosen mode is written on the item (`Mode:`):
- `series`: one item per recurring meeting; each occurrence is a hour-log line (default for standups
  and internal ceremonies).
- `occurrence`: one item per meeting, with agenda, decisions and action items (default for client
  meetings, workshops, demos).
- `series+client`: a series item whose client-facing occurrences are also written as occurrence
  items linked back to the series.
- `capacity`: no items. A reserved percentage per person (`Capacity: 10%`) shown on the board's
  capacity line, for teams that do not want to log ceremonies at all.

The project default is `pm.meetings.mode` in config. The user can always override it per meeting.

A single python3 bin, `specclaw-pm`, with subcommands (the specclaw-sync precedent) does all writes. The
skills only call it.

**9. Human steps per change (amendment, 2026-12-07).** In AI-native development the agent builds,
but developers and other roles still do requirements gathering, requirements engineering, planning,
design review, peer review, QA, UAT, deployment, configuration, debugging, documentation and
monitoring. Each change gets one checklist, `.specclaw/steps/<change>.md`, built from a profile.
Profiles live in config (`pm.steps.profiles`) and vary by project. The default profile is the
change's size. Steps can be added, skipped with a reason, or owned per change. Steps that specclaw
already observes tick themselves from `state.json` (planning, code review, peer review). Every step
logs hours like an item, so the effort per change is people plus agents. Who may tick a step is set
per project (`pm.steps.tick: any | owner | listed`). This is **tracking only**: no step ever blocks a
specclaw phase. The board shows `Human done/total` on each change row. The plan-time question
becomes "Plan PM tasks and human steps for this change too?".

## Scope

### In Scope
- Human steps per change: profiles, catalogue with default roles, auto steps from `state.json`,
  add / skip / set / start / tick / log / show, the per-project who-may-tick rule, board column and
  `--json` steps, widened plan-time question.
- The once-per-change "plan PM tasks too?" ask at the end of core `/specclaw:plan` (full and lean),
  guarded by `command -v specclaw-pm`, plus the session-start install hint.
- Meeting modes `series`, `occurrence`, `series+client`, `capacity`.
- `plugins/specclaw-pm/` with Claude and Codex manifests, four skills, `bin/specclaw-pm`, per-type item
  templates, `release.md` template, README.
- Item numbering (`specclaw-pm next`), create, field update, hour log, close, with done-check per type.
- Releases: plan, scope add/remove, status, notes, `releases.json` superset.
- `BOARD.md` + `--json`.
- `pm:` config block in the core config template (comment-documented, inert when the plugin is absent).
- Offline bash test suite `tests/run-pm-tests.sh`, wired into `.github/workflows/ci.yml`.
- Registration: both marketplace files, `run-plugin-split-tests.sh` plugin list, version bump to 0.9.18
  across all plugins (rule R1), CHANGELOG entry.

### Out of Scope
- Pushing items to Azure Boards / Jira / GitHub through specclaw-sync. That needs a per-item type
  mapping and an `items/` dir fallback in three sync commands. It is a follow-up change.
- A board section in `specclaw-dash`, and any change to core `STATUS.md`. Core has no extension point;
  `BOARD.md` stands alone. The only core edit is the plan-time ask above.
- Calendar import for meetings (`.ics`, Outlook). The modes leave room for it.
- A PR to chan4lk/specclaw.
- The One Global Portal PSA side (reading items and the extended `releases.json`). That is a separate
  change in that repo.
- Two-way sync, importing existing Jira issues, sprints and capacity planning.
- The learn/teach work on `feature/teaching-mode`, which stays on its own branch.

## Impact

- **Size:** architectural (a new plugin whose file formats, `items/`, `releases/`, `releases.json` and
  `BOARD.md --json`, other tools such as PSA will depend on)
- **Files affected:** ~26 (estimated; ~17 new under `plugins/specclaw-pm/`, plus core plan reference,
  lean plan skill, session-start hook, plugins.sh, marketplace ×2, config template, split test, CI,
  CHANGELOG, version files)
- **Size waiver:** new self-contained add-on plugin (one CLI, one module, docs); the edits to core are
  about 30 lines behind `command -v specclaw-pm`. Approved by the operator 2026-12-07.
- **Complexity:** medium
- **Risk:** low for existing users (additive, core lifecycle untouched); medium for the format contract,
  hence the size

## Decisions (2026-12-07, operator)

1. Items use a separate counter (`I-NNN`), never shared with changes.
2. PM planning runs in parallel with technical planning. After `/specclaw:plan`, specclaw asks whether
   to plan PM tasks for the change.
3. Meetings: several tracking modes, chosen with the user per meeting (see 8).
4. Money stays in PSA. Release notes do not draft invoice lines.
5. Fork only for now (Jayzilva/specclaw). No PR to chan4lk/specclaw. The operator will raise a PR to
   specclaw later.
7. Human steps per change are in this change (amendment). Catalogue: requirements gathering,
   requirements engineering, planning, design review, peer review, QA, UAT, deployment,
   configuration, debugging, documentation, monitoring. Profiles vary per project. Who may tick
   is per project (any role, owner only, or a listed set). Tracking only, never a gate.
6. The worktree lives at `D:\fde-program\specclaw` so PSA and specclaw work share one workspace. A
   later PSA-facing specclaw plugin will sit beside this one.

## Open Questions

- None blocking. A PSA-facing plugin is planned next. This change keeps the `--json` board and
  `releases.json` shapes stable for it.

---

**To proceed:** Review this proposal and approve to begin planning.
