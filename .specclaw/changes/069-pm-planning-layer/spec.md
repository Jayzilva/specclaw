# Spec: specclaw-pm: a planning layer for non-dev work and releases

**Change:** 069-pm-planning-layer
**Created:** 2026-12-07
**Size:** architectural

## Overview

A new add-on plugin, `plugins/specclaw-pm/`, adds typed non-dev work items, releases and one board that
shows dev changes and items together. All writes go through one python3 (stdlib only) CLI,
`specclaw-pm`. Four skills call it. Core specclaw gets one edit: a once-per-change ask at the end of
`/specclaw:plan`, guarded by `command -v specclaw-pm`.

Storage, all under `.specclaw/`:

```
items/I-001-kt-payroll-handover/item.md     one folder per item, separate counter
releases/1.2.0/release.md                   one folder per release
releases/1.2.0/release-notes.md             generated
releases.json                               generated; superset of PSA's shape
BOARD.md                                    generated (git-path copy off integration branches)
pm/declined                                 changes whose "plan PM tasks?" answer was no
```

## Requirements

### Functional Requirements

**Items**

- **FR-1** `specclaw-pm next .specclaw` prints the next item id `I-NNN` (three digits, max existing + 1,
  starting at `I-001`). It reads only `items/` and never reads or changes `changes/`.
- **FR-2** `specclaw-pm item new .specclaw <type> "<title>" [--release V] [--owner @h] [--due YYYY-MM-DD]
  [--estimate 4h] [--billable yes|no] [--link <change-or-item>]... [--mode M]` creates
  `items/<id>-<type>-<slug>/item.md` from `templates/<type>.md` and prints the folder name.
  Types: `spike kt meeting release-plan customer-release support other`. An unknown type is rejected
  with exit 2 and the list of valid types.
- **FR-3** `item.md` header: `# Item: <title>`, then bold-field lines, one per field:
  `**Id:**`, `**Type:**`, `**Status:**` (`todo | doing | blocked | done | dropped`, default `todo`),
  `**Release:**`, `**Owner:**`, `**Due:**`, `**Billable:**`, `**Client visible:**` (`yes | no`, default
  `no`), `**Links:**` (comma-separated), `**Mode:**` (meetings only), `**Capacity:**` (meetings in
  `capacity` mode), then the plan line `Estimate: 4h · Actual: 0h`. Fields are read and written with
  line-anchored regex, never a YAML library.
- **FR-4** `Billable` is resolved once, at creation: the `--billable` flag, else
  `pm.billable.<type>` in config, else `pm.billable_default`, else `yes`. The shipped config template
  sets `kt: no`, `meeting: no`. Editing config later never changes an existing item.
- **FR-5** `specclaw-pm item set .specclaw <id> <field> <value>` updates one header field. Allowed
  fields: status, release, owner, due, billable, client-visible, links, mode, capacity, estimate.
  An invalid value (status outside the enum, a bad date, bad hours) exits 2 and leaves the file
  unchanged.
- **FR-6** `specclaw-pm item log .specclaw <id> <hours> "<note>" [--who @h] [--date YYYY-MM-DD]` appends
  `- YYYY-MM-DD · @h · 1.5h · note` under `## Log` (created if missing) and rewrites `Actual:` as the
  sum of all log lines. Hours accept the PSA forms `2h`, `1.5 h`, `45m`, `45 min`; minutes are stored
  as hours rounded to two places.
- **FR-7** `specclaw-pm item close .specclaw <id>` sets `Status: done` only when the type's done check
  passes, and otherwise exits 1 naming the missing evidence:
  - `spike`: `## Decision` has non-placeholder text
  - `kt`: a line `Signed off: <who> <date>` exists
  - `meeting`: always (a series closes when it ends)
  - `release-plan`: a line `Approved: <who> <date>` exists
  - `customer-release`: a line `Client accepted: <who> <date>` exists
  - `support`: `## Resolution` has text
  - `other`: `## Outcome` has text

  `--force "<reason>"` closes anyway and appends `Closed without evidence: <reason>` to the log.
  `item drop` sets `dropped` with a required reason.
- **FR-8** `specclaw-pm item show .specclaw <id>` and `item list .specclaw [--type] [--release]
  [--status]` print items (id, type, status, title, owner, estimate, actual, billable).

**Meetings**

- **FR-9** Meeting items carry `**Mode:**`, one of:
  - `series`: one item; each occurrence is a log line.
  - `occurrence`: one item per meeting, with `## Agenda`, `## Decisions`, `## Actions`.
  - `series+client`: a series item. `specclaw-pm item occur .specclaw <series-id> "<title>" --date D`
    creates an `occurrence` item linked to the series (`Links:` holds the series id) and logs nothing
    on the series.
  - `capacity`: no log lines expected; `**Capacity:** 10%` is required, and the board shows it on a
    capacity line instead of in a column.

  When `--mode` is omitted, the default is `pm.meetings.mode` in config, else `series`. The skills ask
  the user to choose and show all four with one line each.

**Releases**

- **FR-10** `specclaw-pm release new .specclaw <version> [--target YYYY-MM-DD] [--billing-milestone
  yes|no]` creates `releases/<version>/release.md` with `# Release: <version>`, `**Target:**`,
  `**Status:** planning`, `**Billing milestone:**` (default `no`), `## Scope` (`### Changes`,
  `### Items`) and `## Go / no-go` (a checkbox list). It rejects an existing version.
- **FR-11** `release add|remove .specclaw <version> <change-or-item>` edits the scope list. An item's
  `Release:` field is updated to match. A name that is neither an existing change folder (active or
  archived) nor an item exits 2.
- **FR-12** `release status .specclaw <version> planning|frozen|released`. `released` is refused while
  a go/no-go box is unticked, unless `--force "<reason>"`.
- **FR-13** `release notes .specclaw <version>` writes `releases/<version>/release-notes.md`: one line
  per scoped change (title from `# Proposal:` or lean `# Change:`), and one line per scoped item that
  is `done` with `Client visible: yes`. Cost, billable and hours never appear in notes.
- **FR-14** `releases-json .specclaw` writes `.specclaw/releases.json` as
  `{ "releases": [ { "version", "target", "changes", "status", "billingMilestone", "items" } ] }`,
  sorted by version. `version`, `target` (YYYY-MM-DD or null) and `changes` (change folder names)
  keep the meaning PSA's `parseReleases` reads today. Every release mutation (FR-10..12) regenerates it.

**Board**

- **FR-15** `specclaw-pm board .specclaw` writes `BOARD.md`: one section per release (by target date,
  then "Unplanned"), each a table with columns `Id | Kind | Title | Owner | Column | Est | Actual |
  Billable`. Rows include changes and items. Column mapping:
  - item status: `todo`→To do, `doing`→Doing, `blocked`→Blocked, `done`→Done; `dropped` is hidden
  - change phase (from `state.json`): proposal pending→To do; proposal approved, spec, design,
    tasks→To do; build→Doing; verify, pr→Doing; archived or verify passed with PR merged→Done; a
    build with failed tasks→Blocked

  A change belongs to a release when a `release.md` lists it; otherwise it is Unplanned. A capacity
  line lists `capacity` meetings and their percentages. A totals line per release shows estimate,
  actual, billable hours and non-billable hours.
- **FR-16** `board --json` prints the same data as JSON (`{ releases: [{ version, target, rows: [...] },
  ...], capacity: [...] }`) to stdout and writes no file.
- **FR-17** `BOARD.md` path follows `specclaw-update-status`'s rule (change 057): the tracked file on
  `main`, `master`, `feature/*` or `git.base_branch`; otherwise
  `git rev-parse --git-path specclaw-BOARD.md`.

**Planning and the core ask**

- **FR-18** `/specclaw-pm:plan [<change>]` reads the change's proposal (or, with no change, the
  project's `context.md` and open releases), suggests the non-dev items the work needs (one line
  each: type, title, why, estimate, billable default), asks the user to pick, then creates the chosen
  items linked to the change. For each meeting it asks for the mode (FR-9).
- **FR-19** `specclaw-pm ask .specclaw <change>` prints `ask` or `skip`. `skip` when `pm/declined` lists
  the change, or when any item already links to it. `specclaw-pm decline .specclaw <change>` appends
  the change to `pm/declined` (idempotent).
- **FR-20** Core `references/full/plan.md` and lean `skills/plan/SKILL.md` gain one step after the
  tracker sync: when `command -v specclaw-pm` succeeds and `specclaw-pm ask .specclaw <change>` prints
  `ask`, ask once "Plan PM tasks (spikes, KT, meetings, releases) for this change too?". On yes, follow
  `/specclaw-pm:plan <change>`; on no, run `specclaw-pm decline`. Without the plugin, nothing is said.
- **FR-21** `/specclaw-pm:item`, `/specclaw-pm:release` and `/specclaw-pm:board` are thin skills over
  the CLI; skills never edit item, release or board files by hand.

**Packaging**

- **FR-22** `plugins/specclaw-pm/` has `.claude-plugin/plugin.json`, `.codex-plugin/plugin.json` (same
  plus `"skills": "./skills/"`), `skills/{plan,item,release,board}/SKILL.md`, `bin/specclaw-pm`,
  `templates/{spike,kt,meeting,release-plan,customer-release,support,other,release}.md`, `README.md`,
  `tests/run-pm-tests.sh`.
- **FR-23** It is registered in `.claude-plugin/marketplace.json` and `.agents/plugins/marketplace.json`,
  in `run-plugin-split-tests.sh`'s plugin list, in `lib/plugins.sh` (`pm` feature) with a
  session-start hint when `.specclaw/items` exists, and in `.github/workflows/ci.yml`. Every plugin
  and marketplace entry is bumped to 0.9.18.
- **FR-24** The core config template gains a documented (comment-annotated) `pm:` block (`billable_default`, `billable.kt`,
  `billable.meeting`, `meetings.mode`), inert without the plugin.

**Human steps per change (amendment)**

- **FR-25** `.specclaw/steps/<change>.md` holds one checklist per change: `# Steps: <change>`,
  `**Profile:** <name>`, then one line per step
  `- [ ] \`H1\` <step> · <@owner or —> · Estimate: <h or —> · Actual: <h>` with an optional trailing
  `· auto: <rule>`, `· by: @h` (a person set the marker; auto rules then leave the step alone) and
  `· skipped: <reason>`, in that order, then `## Log`. Markers: `[ ]` todo, `[~]` doing, `[!]`
  blocked, `[x]` done, `[-]` skipped. Step ids `H<n>` are per change and never reused.
- **FR-26** Catalogue (built in, each with a default role): `requirements-gathering` (@ba),
  `requirements-engineering` (@ba), `planning` (@pm), `design-review` (@lead), `peer-review` (@dev),
  `code-review` (@lead), `qa` (@qa), `uat` (@client), `deployment` (@devops), `configuration` (@devops),
  `debugging` (@dev), `documentation` (@dev), `monitoring` (@devops). Names outside the catalogue are
  allowed in profiles and `steps add`; they have no default role and no auto rule.
  `pm.steps.roles.<step>` overrides a default role.
- **FR-27** Profiles: `pm.steps.profiles.<name>: [step, ...]` in config. Shipped template profiles:
  `spike: [requirements-gathering, code-review]`;
  `bounded: [requirements-gathering, planning, peer-review, qa, deployment]`;
  `architectural: [requirements-gathering, requirements-engineering, planning, design-review,
  peer-review, code-review, qa, uat, deployment, configuration, documentation, monitoring]`.
  With no config profiles, the same three are built in. `steps init .specclaw <change> [--profile P]`
  uses `--profile`, else the profile named like the change's recorded size, else `architectural`.
  `init` refuses (exit 2) when the file exists, the change folder does not, or the profile is unknown.
- **FR-28** `steps add <dir> <change> <step> [--owner @h] [--estimate 3h]`,
  `steps skip <dir> <change> <H> "<reason>"` (reason required),
  `steps set <dir> <change> <H> owner|estimate|status <value>`,
  `steps start|block|tick <dir> <change> <H> --who @h`, and
  `steps log <dir> <change> <H> <hours> "<note>" --who @h [--date D]`, which appends
  `- D · @h · 1.5h · H<n> note` and rewrites that step's `Actual`.
  `steps show <dir> <change>` prints the checklist with `done/total` (skipped steps excluded from total).
- **FR-29** Who may change a step, per project, from `pm.steps.tick`: `any` (default, any `--who`),
  `owner` (the step's owner only, and anyone when the step has no owner), `listed` (the step owner or a
  handle in `pm.steps.allowed`). Start, block, tick and log check it, and the CLI exits 1 naming the
  rule when the check fails. `--who` is required for those commands. It is a record of who did the work,
  not authentication.
- **FR-30** Auto rules, applied by `steps sync <dir> <change>` and by `board` before it reads steps:
  `planning` done when phase `tasks` is done; `code-review` done when verify passed; `peer-review`
  doing when a PR is raised and done when it is merged or the change is archived. An auto step never
  moves backwards, and a step a person ticked is never changed. Logging hours on an auto step is
  allowed.
- **FR-31** Steps are tracking only: no specclaw command reads them to allow or refuse anything.
- **FR-32** Board: each change row gains `human: {done, total}` and its `actualHours` becomes the sum of
  its steps' logged hours (null when none). Markdown shows a `Human` column `3/6` (`—` without a steps
  file). `--json` rows for changes carry `steps: [{id, step, owner, status, estimateHours,
  actualHours}]`.
- **FR-33** `ask` also prints `skip` when `steps/<change>.md` exists. The core question (FR-20) reads
  "Plan PM tasks and human steps (requirements, reviews, QA, deploy, monitoring) for this change too?".
  `/specclaw-pm:plan <change>` runs `steps init` (showing the profile and letting the user add, skip or
  assign owners) before suggesting items.
- **FR-34** The core config template documents `pm.steps` (`tick`, `allowed`, `roles`, `profiles`).

### Non-Functional Requirements

- **NFR-1** python3 standard library only, same as specclaw-review. No YAML, no network.
- **NFR-2** Runs on Windows Git Bash, macOS and Linux. `bin/specclaw-pm` is a python file with a
  `#!/usr/bin/env python3` shebang. Paths are joined with `os.path`. Files are written with `\n` and
  read with CRLF stripped.
- **NFR-3** Writes are atomic (write a temp file, then `os.replace`). A failed validation never leaves a
  half-written file.
- **NFR-4** Core stays independent: no core script calls `specclaw-pm` without `command -v`; the
  existing core test suites pass unchanged (except the plugin list in AC-7 of the split test).
- **NFR-5** Privacy: release notes and `--json` rows carry no money. Hours appear only in `BOARD.md`,
  `--json` and the item itself.
- **NFR-6** Exit codes: 0 ok, 1 refused (done check, release gate), 2 usage or validation error.

## Acceptance Criteria

- **AC-1** `next` on an empty project prints `I-001`; after two items it prints `I-003`; creating
  items never changes `specclaw-next-change-number .specclaw` output. (FR-1)
- **AC-2** `item new` for each of the seven types writes the matching template sections and header;
  an unknown type exits 2. (FR-2, FR-3)
- **AC-3** With the shipped config, a new `kt` and `meeting` are `Billable: no`, a `spike` is
  `Billable: yes`; `--billable yes` on a kt wins; changing config afterwards leaves the item unchanged.
  (FR-4)
- **AC-4** `item set` with a bad status, date or hours exits 2 and the file is byte-identical. (FR-5)
- **AC-5** Three `item log` calls (`1h`, `30m`, `1.5 h`) give three log lines and `Actual: 3h`. (FR-6)
- **AC-6** `item close` on each type without its evidence exits 1 naming it; with the evidence it
  exits 0 and the status is `done`; `--force` closes and logs the reason. (FR-7)
- **AC-7** Meeting modes: default from `pm.meetings.mode`; `capacity` without `--capacity` exits 2;
  `item occur` on a `series+client` item creates a linked `occurrence` item. (FR-9)
- **AC-8** `release new` + `release add` of one change and one item writes both into scope, sets the
  item's `Release:`, and `releases.json` parses with PSA's shape: `version`, `target`, `changes` as
  today, plus `status`, `billingMilestone`, `items`. Adding an unknown name exits 2. (FR-10, FR-11,
  FR-14)
- **AC-9** `release status <v> released` with an unticked go/no-go box exits 1; ticked, it exits 0.
  (FR-12)
- **AC-10** `release notes` lists scoped change titles and done client-visible items only, and the
  file contains no `Billable`, `Estimate`, `Actual` or hour values. (FR-13, NFR-5)
- **AC-11** `board` on a fixture with one change in each phase and items in each status puts every row
  in the column FR-15 defines, hides dropped items, groups by release, and prints the capacity and
  totals lines. `board --json` matches the table and writes no file. (FR-15, FR-16)
- **AC-12** On a branch `specclaw/x`, `board` writes the git-path copy, not `.specclaw/BOARD.md`; on
  `main` it writes the tracked file. (FR-17)
- **AC-13** `ask` prints `ask` for a fresh change, `skip` after `decline`, and `skip` when an item
  links the change; `decline` twice leaves one line. (FR-19)
- **AC-14** Core plan reference and lean plan skill contain the guarded ask step; with `specclaw-pm`
  off PATH, the core test suites pass unchanged. (FR-20, NFR-4)
- **AC-15** `run-plugin-split-tests.sh` passes with specclaw-pm in the list; every manifest and
  marketplace entry reads 0.9.18; the description lint and shellcheck gates pass. (FR-22, FR-23)
- **AC-17** `steps init` on a bounded change writes the bounded profile with default roles; an
  unknown profile, a missing change and an existing file each exit 2; a custom config profile with a
  non-catalogue step works. (FR-25..FR-27)
- **AC-18** `add`, `skip` (reason required), `set`, `start`, `tick` and `log` change only the target
  line; three logs on one step sum into its `Actual`; `show` prints `done/total` without skipped
  steps. (FR-28)
- **AC-19** With `tick: owner`, a different `--who` exits 1 and the file is byte-identical; with
  `tick: listed`, a handle in `allowed` succeeds; with `any`, everyone succeeds. (FR-29)
- **AC-20** `steps sync` ticks `planning` after tasks done, `code-review` after verify passed and moves
  `peer-review` to doing on PR raised; it never un-ticks, and a manually ticked step is unchanged.
  (FR-30)
- **AC-21** `board --json` change rows carry `human` and `steps`, `actualHours` is the steps' sum,
  and BOARD.md shows the `Human` column; `ask` prints `skip` once a steps file exists. (FR-32, FR-33)
- **AC-16** `tests/run-pm-tests.sh` runs offline in a temp repo, covers AC-1 to AC-13 and AC-17 to AC-21, and is listed in
  `ci.yml`. (FR-22, FR-23)

## Edge Cases

- Item titles with punctuation or non-ASCII: the slug keeps `[a-z0-9-]` only, up to 40 characters; the
  title is kept verbatim in the header.
- Two items created at once could take the same id: `item new` creates the folder with `os.mkdir`
  (fails if it exists) and retries with the next id, up to five times.
- A change archived after it was scoped: `release add`/`board` look in `changes/` and
  `changes/archive/`.
- A hand-edited `item.md` with a missing field: readers treat it as empty, `set` adds the line in the
  canonical position.
- An existing hand-written `releases.json` with no `release.md` folders: `releases-json` refuses to
  overwrite it unless `releases/` exists or `--import` is given, which creates `release.md` folders
  from it first. PSA's file is never silently replaced.
- Log line written by hand with a bad hours value: `Actual` sums the valid lines and `item show`
  reports the bad line; it is never guessed.

## Dependencies

- Core binaries by bare name with a PATH fallback to `../../specclaw/bin`: none required for writing;
  `board` reads `state.json` directly and uses `specclaw-parse-tasks --count` when present for the
  change task counts.
- One Global Portal PSA reads `releases.json` (`modules/psa/sync/read.ts`, `parseReleases`) and the plan
  line format (`modules/psa/sync/parse.ts`, `planFields`). This change keeps both shapes; reading items
  in PSA is a separate change in that repo.

## Notes

- Decisions from the proposal (2026-12-07): separate `I-NNN` counter; PM planning in parallel with
  technical planning via the core ask; four meeting modes chosen with the user; money stays in PSA;
  fork only.
- Out of scope: tracker sync of items, a dash section, calendar import, a PR to chan4lk.
