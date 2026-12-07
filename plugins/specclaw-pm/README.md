# specclaw-pm

A planning layer for specclaw. specclaw tracks code changes; a real project plan also holds work with
no code to build or verify: spikes, knowledge transfer, meetings, release planning, customer releases
and support. specclaw-pm tracks that work next to the changes, on one board, so a team can plan
without Jira and every hour has somewhere to land.

```
Release   .specclaw/releases/<version>/release.md
 ├─ Item  .specclaw/items/I-NNN-<type>-<slug>/item.md      non-dev work, own counter
 └─ Change .specclaw/changes/NNN-<slug>/                   dev work, unchanged
```

## Install

Add it from the same marketplace as specclaw. It needs `python3` (standard library only). Core
specclaw works the same without it; with it, `/specclaw:plan` asks once per change whether to plan
PM tasks too.

## Skills

| Skill | Use |
|---|---|
| `/specclaw-pm:plan [<change>]` | suggest and create the non-dev items a change or project needs |
| `/specclaw-pm:item` | create, update, log hours, close or drop one item |
| `/specclaw-pm:release` | plan a release, edit scope, go/no-go, notes |
| `/specclaw-pm:steps` | track the human steps of one change and log hours on them |
| `/specclaw-pm:board` | regenerate and show the board |

## Human steps per change

The agent builds; people still gather requirements, review, test, deploy and monitor. Each change can
have one checklist, `.specclaw/steps/<change>.md`, built from a profile:

```
- [x] `H1` requirements-gathering · @ba · Estimate: 3h · Actual: 4h
- [~] `H3` peer-review · @dev-b · Estimate: 1h · Actual: 0.5h · auto: pr
- [-] `H5` deployment · @devops · Estimate: — · Actual: 0h · skipped: library, nothing to deploy
```

- Catalogue: requirements-gathering, requirements-engineering, planning, design-review, peer-review,
  code-review, qa, uat, deployment, configuration, debugging, documentation, monitoring. Other names
  are allowed.
- Profiles in `pm.steps.profiles` differ per project; the default is the profile named like the
  change's size.
- Planning, code review and peer review tick themselves from `state.json`, forward only.
- Who may tick: `pm.steps.tick: any | owner | listed` (with `pm.steps.allowed`).
- **Tracking only.** No step ever blocks a specclaw command.
- The board shows `Human done/total` per change, and a change's actual hours are its steps' logged
  hours.

## Item types and their done check

| Type | Body | Done when |
|---|---|---|
| `spike` | Question, Timebox, Options, Findings, Decision | a Decision is written |
| `kt` | From / To, Topics, Sessions, Material, Checklist | `Signed off:` is filled |
| `meeting` | Cadence, Attendees, Agenda, Decisions, Actions | always (a series closes when it ends) |
| `release-plan` | Scope, Dates, Risks, Go / no-go | `Approved:` is filled |
| `customer-release` | Release, UAT, Deploy record, Notes | `Client accepted:` is filled |
| `support` | Report, Resolution | a Resolution is written |
| `other` | Goal, Outcome | an Outcome is written |

`specclaw-pm item close --force "<reason>"` closes without evidence and logs the reason.

## Meeting modes

| Mode | Tracking |
|---|---|
| `series` | one item per recurring meeting; each occurrence is an hours line |
| `occurrence` | one item per meeting, with agenda, decisions and actions |
| `series+client` | a series item; `item occur` adds linked items for client-facing occurrences |
| `capacity` | no items; a reserved share per person (`--capacity 10%`) on the board |

## Billable

Per item, `Billable: yes|no`. When not given, it comes from `config.yaml`:

```yaml
pm:
  billable_default: yes
  billable:
    kt: no
    meeting: no
  meetings:
    mode: series
```

The value is copied onto the item when it is created, so changing config never re-bills old items.

## Hours

Each item has `Estimate: 4h · Actual: 3h`, the plan-line format One Global Portal PSA already parses.
`Actual` is the sum of the `## Log` lines, written by `specclaw-pm item log`:

```
- 2026-12-08 · @dev-a · 1.5h · session 1
```

Hours accept `2h`, `1.5 h`, `45m`, `45 min`.

With `pm.time.store: psa` (set by `specclaw-psa link`), `item log` and `steps log` refuse with
"time is kept in PSA for this project: use specclaw-psa time". Hours then live in One Global Portal
PSA, where a PM sees every entry and a developer only their own; no `Actual` hours are written to files.

## Snapshot and apply (One Global Portal PSA sync)

- `specclaw-pm export .specclaw [--stdout]` writes `.specclaw/sync/snapshot.json`
  (`specclaw.snapshot/1`): changes with their `T<n>` tasks, items, human steps and releases. It is
  deterministic and holds no hours worked. PSA reads it at every pushed commit.
- `specclaw-pm apply .specclaw ops.json [--dry-run]` applies a batch of ops (`item.*`, `step.*`,
  `task.status`, `release.add|remove`) all or nothing, on behalf of a person. ORBIT uses it to write
  back. It never creates changes or adds `T<n>` tasks.

The schema and the ops contract are in the specclaw-psa README.

## Generated files

Never edit these by hand; they are rebuilt from `item.md`, `release.md` and each change's `state.json`.

| File | Contents |
|---|---|
| `.specclaw/releases.json` | `{ releases: [{ version, target, changes, status, billingMilestone, items }] }`. The first three keys keep the shape PSA reads today |
| `.specclaw/releases/<v>/release-notes.md` | scoped change titles and done client-visible items; no hours or money |
| `.specclaw/BOARD.md` | one table per release, changes and items in To do / Doing / Blocked / Done, capacity and totals lines. Written inside `.git` on change branches, like `STATUS.md` |

`specclaw-pm board .specclaw --json` prints the board for tools and writes no file.

## CLI

```
specclaw-pm next .specclaw
specclaw-pm item new|set|log|close|drop|occur|show|list .specclaw ...
specclaw-pm release new|add|remove|status|notes .specclaw <version> ...
specclaw-pm releases-json .specclaw [--import]
specclaw-pm board .specclaw [--json]
specclaw-pm ask .specclaw <change>
specclaw-pm steps init|add|skip|set|start|block|tick|log|show|sync .specclaw <change> ...
specclaw-pm decline .specclaw <change>
specclaw-pm export .specclaw [--stdout]
specclaw-pm apply .specclaw <ops.json> [--dry-run]
```

Exit codes: 0 ok, 1 refused (done check, release gate), 2 usage or validation error.

## Tests

`bash plugins/specclaw-pm/tests/run-pm-tests.sh`, `run-steps-tests.sh`, `run-export-tests.sh` and
`run-apply-tests.sh` (all in `plugins/specclaw-pm/tests/`), offline, in temp repos.
