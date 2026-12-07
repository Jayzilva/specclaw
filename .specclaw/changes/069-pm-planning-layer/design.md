# Design: specclaw-pm: a planning layer for non-dev work and releases

**Change:** 069-pm-planning-layer
**Created:** 2026-12-07

## Technical Approach

One add-on plugin with one CLI. `bin/specclaw-pm` is a python3 stdlib program (the specclaw-review
precedent, `plugins/specclaw-review/bin/specclaw-review`) with argparse subcommands. All file formats are
plain markdown with bold-field header lines, the same style as `status.md`, so they stay readable,
diffable and parseable by grep in bash and by regex in PSA's TypeScript. Skills are thin: they gather
answers from the user and call the CLI. Generated files (`releases.json`, `BOARD.md`,
`release-notes.md`) are always rebuilt from source files (`item.md`, `release.md`, `state.json`) and
never edited in place, so they cannot drift.

Core gets one guarded step in `/specclaw:plan` and the usual add-on registration. No core script
imports or requires the plugin.

## Architecture

```
skills/plan      skills/item      skills/release     skills/board        core /specclaw:plan
     │                 │                 │                 │               (guarded ask step)
     └────────────┬────┴─────────────────┴─────────────────┘                     │
                  ▼                                                               ▼
           bin/specclaw-pm  ── next | item new/set/log/close/drop/occur/show/list
                             ── release new/add/remove/status/notes | releases-json
                             ── board [--json] | ask | decline
                  │ reads/writes                         │ reads only
                  ▼                                      ▼
   .specclaw/items/I-NNN-<type>-<slug>/item.md     .specclaw/changes/**/state.json, proposal.md,
   .specclaw/releases/<v>/release.md               change.md, tasks.md, config.yaml
   .specclaw/pm/declined
                  │ generates
                  ▼
   releases.json  BOARD.md (or git-path copy)  releases/<v>/release-notes.md
                  │
                  ▼  (later, separate change in One-Global-Portal)
   PSA sync: parseReleases (already reads version/target/changes), new item reader
```

Inside `bin/specclaw-pm`, small modules as sections of one file (no package, so the plugin stays a
single drop-in executable like specclaw-review):

| Section | Responsibility |
|---|---|
| `fields` | read/write bold-field header lines; canonical field order; atomic write (`tempfile` + `os.replace`) |
| `hours` | parse `2h`, `1.5 h`, `45m`, `45 min` (same grammar as PSA `hoursOf`); format `3h`, `1.25h` |
| `config` | read `pm:` block from `config.yaml` with a two-level indentation reader (column-0 section, 2-space key, 4-space subkey), mirroring core's `section_val` |
| `items` | id allocation, create from template, set/log/close/drop/occur, done checks table |
| `releases` | create, scope edit, status gate, notes, json |
| `changes` | list change folders (active + archive), title, phase → column, task counts |
| `board` | collect rows, group, render markdown or JSON, choose output path |
| `cli` | argparse wiring, exit codes 0/1/2 |

## File Changes Map

New, `plugins/specclaw-pm/`:

| File | Purpose |
|---|---|
| `.claude-plugin/plugin.json` | manifest, version 0.9.18 |
| `.codex-plugin/plugin.json` | same plus `"skills": "./skills/"` |
| `README.md` | what it adds, file layout, commands, meeting modes, PSA contract |
| `bin/specclaw-pm` | the CLI |
| `templates/spike.md` `kt.md` `meeting.md` `release-plan.md` `customer-release.md` `support.md` `other.md` | item bodies per type |
| `templates/release.md` | release body |
| `skills/plan/SKILL.md` | suggest and create PM items for a change or project; ask meeting mode |
| `skills/item/SKILL.md` | create / update / log / close one item |
| `skills/release/SKILL.md` | plan, scope, status, notes |
| `skills/board/SKILL.md` | regenerate and show the board |
| `tests/run-pm-tests.sh` | offline bash suite, temp git repo |

Edited:

| File | Change |
|---|---|
| `plugins/specclaw/references/full/plan.md` | new step after Jira sync, before lock release: guarded PM ask |
| `plugins/specclaw/skills/plan/SKILL.md` | same step, lean wording, after step 4 |
| `plugins/specclaw/lib/plugins.sh` | `pm)` row in `plugin_feature` |
| `plugins/specclaw/hooks/session-start` | `[ -d ./.specclaw/items ] && missing "planning items and releases" pm` |
| `plugins/specclaw/templates/config.yaml` | commented `pm:` block; `pm` added to the `plugins.dismissed` comment list |
| `plugins/specclaw/tests/run-plugin-split-tests.sh` | add `specclaw-pm` to the AC-7 name list |
| `.claude-plugin/marketplace.json`, `.agents/plugins/marketplace.json` | new entry |
| every `plugins/*/.c*-plugin/plugin.json`, marketplace versions | 0.9.17 → 0.9.18 |
| `.github/workflows/ci.yml` | `bash plugins/specclaw-pm/tests/run-pm-tests.sh` step |
| `CHANGELOG.md` | 0.9.18 entry |
| `.specclaw/context.md` | add specclaw-pm to the architecture list (archive step normally does this) |

## Data Model Changes

`item.md` (example, kt):

```markdown
# Item: Payroll module handover to new SE

**Id:** I-004
**Type:** kt
**Status:** doing
**Release:** 1.2.0
**Owner:** @dev-a
**Due:** 2026-12-15
**Billable:** no
**Client visible:** no
**Links:** 129-psa-project-contract-link

Estimate: 6h · Actual: 3h

## From / To
## Topics
## Sessions
## Material
## Checklist
- [ ] `T1` — Walk through payroll band mapping
Signed off:

## Log
- 2026-12-08 · @dev-a · 1.5h · session 1, data model
- 2026-12-09 · @dev-a · 1.5h · session 2, rules
```

Canonical header order: Id, Type, Status, Release, Owner, Due, Billable, Client visible, Links, Mode,
Capacity. Absent optional fields (Mode, Capacity) are omitted. Checklists use the core task-line form,
so `specclaw-parse-tasks --count item.md` works on them unchanged.

`release.md`:

```markdown
# Release: 1.2.0

**Target:** 2026-12-20
**Status:** planning
**Billing milestone:** yes

## Scope
### Changes
- 129-psa-project-contract-link
### Items
- I-004

## Go / no-go
- [ ] UAT signed off
- [ ] Release notes reviewed
- [ ] Deploy plan agreed
```

`releases.json` (superset; first three keys are PSA's today):

```json
{ "releases": [ { "version": "1.2.0", "target": "2026-12-20",
  "changes": ["129-psa-project-contract-link"],
  "status": "planning", "billingMilestone": true, "items": ["I-004"] } ] }
```

`board --json` row: `{ id, kind: "change"|<item type>, title, owner, column, release, estimateHours,
actualHours, billable, link }`. Hours are null when unknown, never 0. Change rows take estimate from
PSA-style plan lines in `tasks.md` when present, otherwise null.

`config.yaml`:

```yaml
pm:
  billable_default: yes      # an item's Billable when neither --billable nor a type default applies
  billable:
    kt: no
    meeting: no
  meetings:
    mode: series             # series | occurrence | series+client | capacity
```

### Human steps (amendment)

`.specclaw/steps/129-psa-project-contract-link.md`:

```markdown
# Steps: 129-psa-project-contract-link

**Profile:** bounded

- [x] `H1` requirements-gathering · @ba · Estimate: 3h · Actual: 4h
- [x] `H2` planning · @pm · Estimate: — · Actual: 0h · auto: tasks done
- [~] `H3` peer-review · @dev-b · Estimate: 1h · Actual: 0.5h · auto: pr
- [ ] `H4` qa · @qa · Estimate: 4h · Actual: 0h
- [-] `H5` deployment · @devops · Estimate: — · Actual: 0h · skipped: library, nothing to deploy

## Log
- 2026-12-08 · @ba · 2h · H1 workshop with client
- 2026-12-09 · @ba · 2h · H1 follow-up
- 2026-12-10 · @dev-b · 0.5h · H3 first pass
```

The steps code is a module, `lib/pm_steps.py`, imported by the bin (the bin reached 1500 lines, and a
single file had stopped fitting a build agent's context). It has its own suite, `tests/run-steps-tests.sh`.
Steps live outside the change folder, so core's change readers and `specclaw-parse-tasks` never see
them. They use `H<n>` ids rather than `T<n>`. The config reader gains a third level for
`pm.steps.roles.<step>` and `pm.steps.profiles.<name>`, and inline `[a, b]` lists (block lists are
also accepted).

```yaml
pm:
  steps:
    tick: any                # any | owner | listed
    allowed: []              # handles that may tick when tick: listed
    roles: {}                # e.g. qa: "@qa-lead"
    profiles:
      spike: [requirements-gathering, code-review]
      bounded: [requirements-gathering, planning, peer-review, qa, deployment]
      architectural: [requirements-gathering, requirements-engineering, planning, design-review, peer-review, code-review, qa, uat, deployment, configuration, documentation, monitoring]
```

## API Changes

CLI surface (all take `.specclaw` as first positional after the verb, the core convention):

```
specclaw-pm next .specclaw
specclaw-pm item new|set|log|close|drop|occur|show|list .specclaw ...
specclaw-pm release new|add|remove|status|notes .specclaw <version> ...
specclaw-pm releases-json .specclaw [--import]
specclaw-pm board .specclaw [--json]
specclaw-pm ask .specclaw <change>
specclaw-pm steps init|add|skip|set|start|block|tick|log|show|sync .specclaw <change> ...
specclaw-pm decline .specclaw <change>
```

Skills: `/specclaw-pm:plan`, `/specclaw-pm:item`, `/specclaw-pm:release`, `/specclaw-pm:board`.

## Key Decisions

1. **python3, one file**, not bash. Field editing, hour sums, JSON and board grouping are awkward and
   fragile in awk; specclaw-review already sets the python3-stdlib precedent and is shellcheck-exempt
   for the same reason: `shellcheck-gate.sh` selects only `bin/` files with a sh/bash shebang, so a
   python3 shebang file is skipped (confirmed during planning).
2. **Bold-field markdown, not YAML frontmatter**: matches `status.md`, greppable from bash, and
   trivially parsed by PSA's regex style.
3. **Generated files are derived, never edited**: `releases.json`, `BOARD.md`, notes. Source of truth is
   `item.md` + `release.md` + `state.json`.
4. **Separate `I-` counter and `items/` dir**: no core reader of `changes/` ever sees an item, so dev
   numbering and every core script stay unaffected (operator decision 1).
5. **Core ask lives in core docs, guarded**: core already calls add-ons only behind `command -v`; this is
   the same pattern as the sync steps, so no new extension mechanism is needed (operator decision 2).
6. **Billable snapshot at creation**: an item's billing never changes because config changed.
7. **No money in notes or json beyond hours**: rates and cost stay in PSA (operator decision 4).

8. **Human steps are a checklist per change, not items**: they happen on every change, and items would
   multiply folders and board rows. They reuse the item machinery (hours, log lines, owner) and are
   tracking only (operator decision 7).
9. **Auto steps read `state.json`** so work specclaw already records is never ticked twice, and they
   only move forward.

## Risks & Mitigations

| Risk | Mitigation |
|---|---|
| Overwriting a hand-written `releases.json` PSA relies on | refuse unless `releases/` exists or `--import` (spec edge case) |
| Windows line endings or `python3` missing on Git Bash | strip `\r` on read, write `\n`; README notes `python3`; the core ask is guarded so a broken plugin never blocks plan |
| Core test AC-6 forbids certain words in core skills/references | the new core text names only `specclaw-pm`; run the split test in T7 |
| Board column mapping for changes drifts from core phases | mapping table in one function, covered by a fixture per phase (AC-11) |
| Upstream merges later conflict in version files | fork-only for now; version bump kept as its own commit |

## Grounding sources

- `.specclaw/context.md`: "Core never runs an add-on script without a `command -v` guard; add-on scripts
  call core scripts by bare name, with a PATH fallback to `../../specclaw/bin`. All ten manifests and
  both marketplaces share one version."
- `.specclaw/context.md`: "`plugins/specclaw-review/` … It is python3-stdlib only".
- `plugins/specclaw/bin/specclaw-update-status` `status_file()`: integration-branch rule reused for
  `BOARD.md` (FR-17).
- `plugins/specclaw/tests/run-plugin-split-tests.sh` AC-7: hard-coded plugin name list.
- One-Global-Portal `modules/psa/sync/read.ts` `parseReleases` and `parse.ts` `hoursOf`/`planFields`:
  shapes kept compatible.
