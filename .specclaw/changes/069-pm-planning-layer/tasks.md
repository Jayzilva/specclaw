# Tasks: specclaw-pm: a planning layer for non-dev work and releases

**Change:** 069-pm-planning-layer
**Created:** 2026-12-07
**Total Tasks:** 12

## Summary

One python3 CLI (`plugins/specclaw-pm/bin/specclaw-pm`) built in four sequential slices (items,
item lifecycle, releases, board), because they share one file. Each slice ships with its own tests in
`tests/run-pm-tests.sh`. Skills, README and manifests follow. Core integration, registration and the
0.9.18 version bump close it.

## Tasks

### Wave 1 — Items foundation

- [x] `T1` — Items foundation: fields, hours, config, `next`, `item new/set/log`, per-type templates, test suite skeleton (AC-1..AC-5)
  - Files: plugins/specclaw-pm/bin/specclaw-pm, plugins/specclaw-pm/templates/spike.md, plugins/specclaw-pm/templates/kt.md, plugins/specclaw-pm/templates/meeting.md, plugins/specclaw-pm/templates/release-plan.md, plugins/specclaw-pm/templates/customer-release.md, plugins/specclaw-pm/templates/support.md, plugins/specclaw-pm/templates/other.md, plugins/specclaw-pm/tests/run-pm-tests.sh
  - Estimate: large
  - Kind: backend
  - Context: 59000
  - Notes: python3 stdlib only, single file, argparse. Sections per design.md (fields, hours, config, items, cli). Bold-field header in canonical order (design.md Data Model). Hours grammar must match One-Global-Portal `modules/psa/sync/parse.ts` `hoursOf` (`2h`, `1.5 h`, `45m`, `45 min`). `pm:` config read block-scoped (column-0 `pm:`, never a whole-file grep; the test fixture carries a decoy `billable:` key in another block). Billable snapshot at creation (FR-4). Atomic writes (tempfile + os.replace). Exit codes 0/1/2. Test suite: bash + coreutils, temp git repo via mktemp -d, PASS/FAIL counters like plugins/specclaw-sync/tests/run-release-tests.sh; resolve the bin relative to the test file.

### Wave 2 — Item lifecycle

- [x] `T2` — Item lifecycle: `item close/drop/occur/show/list`, per-type done checks, meeting modes, `ask`/`decline`, tests (AC-6, AC-7, AC-13)
  - Files: plugins/specclaw-pm/bin/specclaw-pm, plugins/specclaw-pm/tests/run-pm-tests.sh
  - Estimate: medium
  - Kind: backend
  - Context: 55000
  - Depends: T1
  - Notes: done-check table per FR-7 in one dict; `--force "<reason>"` logs `Closed without evidence`. Meeting modes per FR-9 (`capacity` requires `--capacity`; `occur` only on `series+client`). `ask`/`decline` per FR-19 using `.specclaw/pm/declined`; `ask` also prints `skip` when any item's Links names the change.

### Wave 3 — Releases

- [x] `T3` — Releases: release new/add/remove/status/notes, releases-json (superset of PSA shape, --import guard), release template, tests (AC-8..AC-10)
  - Files: plugins/specclaw-pm/bin/specclaw-pm, plugins/specclaw-pm/templates/release.md, plugins/specclaw-pm/tests/run-pm-tests.sh
  - Estimate: medium
  - Kind: backend
  - Context: 58000
  - Depends: T2
  - Notes: change titles from `# Proposal:` (full) or `# Change:` (lean), searched in changes/ and changes/archive/. `releases.json` keys `version`, `target`, `changes` keep PSA `parseReleases` meaning; add `status`, `billingMilestone`, `items`. Refuse to overwrite an existing releases.json when no releases/ dir exists unless `--import`. Notes never contain Billable/Estimate/Actual/hours. Every release mutation regenerates releases.json.

### Wave 4 — Board

- [x] `T4` — Board: board (BOARD.md) and board --json, change phase→column mapping, capacity and totals lines, integration-branch output path, tests (AC-11, AC-12)
  - Files: plugins/specclaw-pm/bin/specclaw-pm, plugins/specclaw-pm/tests/run-pm-tests.sh
  - Estimate: medium
  - Kind: backend
  - Context: 59000
  - Depends: T3
  - Notes: phase mapping in one function (FR-15). Output path rule copied from plugins/specclaw/bin/specclaw-update-status `status_file()` (main, master, feature/*, git.base_branch → tracked file; else `git rev-parse --path-format=absolute --git-path specclaw-BOARD.md`). Change task counts via `specclaw-parse-tasks --count` when on PATH (fallback ../../specclaw/bin), never grep. Unknown hours are null in JSON and `—` in markdown, never 0.

### Wave 5 — Skills, docs, manifests

- [x] `T5` — Skills plan/item/release/board, README, Claude and Codex manifests (FR-18, FR-21, FR-22)
  - Files: plugins/specclaw-pm/skills/plan/SKILL.md, plugins/specclaw-pm/skills/item/SKILL.md, plugins/specclaw-pm/skills/release/SKILL.md, plugins/specclaw-pm/skills/board/SKILL.md, plugins/specclaw-pm/README.md, plugins/specclaw-pm/.claude-plugin/plugin.json, plugins/specclaw-pm/.codex-plugin/plugin.json
  - Estimate: medium
  - Kind: docs
  - Context: 50000
  - Depends: T4
  - Notes: descriptions ≤300 chars, start with "Use when", no "→", no " then ", no "Step N" (description lint; new skills get no baseline entries). Bodies open with `specclaw-ensure-init .specclaw` and only call `specclaw-pm`; never hand-edit items, releases or the board. plan skill: suggest items (type, title, why, estimate, billable default), let the user pick, create linked items, and for each meeting show the four modes with one line each and ask. Manifests at version 0.9.18, author/homepage/license as specclaw-review's; Codex adds `"skills": "./skills/"`.

### Wave 6 — Core integration

- [x] `T6` — Core: guarded "plan PM tasks too?" step in full plan reference and lean plan skill, `pm` feature in lib/plugins.sh, session-start hint, `pm:` config block, context.md line (AC-14)
  - Files: plugins/specclaw/references/full/plan.md, plugins/specclaw/skills/plan/SKILL.md, plugins/specclaw/lib/plugins.sh, plugins/specclaw/hooks/session-start, plugins/specclaw/templates/config.yaml, .specclaw/context.md
  - Estimate: small
  - Kind: config
  - Context: 59000
  - Depends: T5
  - Notes: full plan: new step between Jira sync and lock release. Lean plan: fold into step 4. Guard `command -v specclaw-pm` and `specclaw-pm ask .specclaw <change>` = `ask`. Core text must not contain bf-/brownfield/rebuild (split test AC-6). Session-start: `[ -d ./.specclaw/items ] && missing "planning items and releases" pm`. Add `pm` to the `plugins.dismissed` comment list. context.md: add specclaw-pm to the add-on list ("planning layer: items, releases, board; python3 stdlib CLI"). Run run-bootstrap-hook-tests.sh, run-suggest-tests.sh, shellcheck-gate.sh.

### Wave 7 — Human steps: model and editing

- [x] `T9` — Human steps model: catalogue + default roles, 3-level config (`pm.steps.*`), profiles, `steps init/add/skip/set/show`, tests (AC-17, AC-18 except log)
  - Files: plugins/specclaw-pm/lib/pm_steps.py, plugins/specclaw-pm/tests/run-steps-tests.sh, plugins/specclaw-pm/bin/specclaw-pm
  - Estimate: medium
  - Kind: backend
  - Context: 59000
  - Depends: T4
  - Notes: spec FR-25..FR-28, design "Human steps (amendment)". File `.specclaw/steps/<change>.md`, never inside the change folder. Step line grammar exactly as FR-25; parse and rewrite one line at a time, atomic writes. Size from the change's state.json `size` (missing → architectural). The steps code lives in `lib/pm_steps.py` (imported by the bin via a sys.path entry for `../lib`), with its own suite `tests/run-steps-tests.sh`, so later tasks never read the whole 1500-line bin: read only its helper signatures (`grep -n '^def \|^class \|^COMMANDS'`) and the `COMMANDS` table, then add the `steps` subcommand group there. Config reader: extend block-scoped `pm:` read to a third level and inline/block lists; keep the decoy-block test passing.

### Wave 8 — Human steps: work, who-may-tick, auto rules

- [ ] `T10` — `steps start/block/tick/log/sync`, per-project who-may-tick rule, auto rules from state.json, tests (AC-18 log part, AC-19, AC-20)
  - Files: plugins/specclaw-pm/lib/pm_steps.py, plugins/specclaw-pm/tests/run-steps-tests.sh, plugins/specclaw-pm/bin/specclaw-pm
  - Estimate: medium
  - Kind: backend
  - Context: 59000
  - Depends: T9
  - Notes: FR-28 log format `- D · @h · 1.5h · H<n> note`, step Actual = sum of its log lines. FR-29 rule check exits 1 with the file byte-identical. FR-30 auto rules forward-only; never touch a manually ticked step (track which steps were auto-set by the `· auto:` suffix).

### Wave 9 — Human steps on the board

- [ ] `T11` — Board and ask integration: `human` done/total, steps in `--json`, change actualHours from steps, `Human` column, board runs sync first, `ask` skips when a steps file exists (AC-21)
  - Files: plugins/specclaw-pm/lib/pm_steps.py, plugins/specclaw-pm/tests/run-steps-tests.sh, plugins/specclaw-pm/bin/specclaw-pm
  - Estimate: small
  - Kind: backend
  - Context: 55000
  - Depends: T10
  - Notes: FR-32, FR-33 (ask part). Read only the board section of the bin (`grep -n` for `def board`, `change_column`, `board_rows`) plus `lib/pm_steps.py`; the bin is too large to read whole. Board calls a `pm_steps` function for each change's steps. Existing AC-11/AC-12 board tests in run-pm-tests.sh must stay green; update the expected table header for the new column there.

### Wave 10 — Human steps: skills, docs, config, core wording

- [ ] `T12` — `/specclaw-pm:steps` skill, plan skill runs `steps init`, README section, `pm.steps` block in core config template, widened core plan question (FR-33, FR-34)
  - Files: plugins/specclaw-pm/skills/steps/SKILL.md, plugins/specclaw-pm/skills/plan/SKILL.md, plugins/specclaw-pm/README.md, plugins/specclaw/templates/config.yaml, plugins/specclaw/references/full/plan.md, plugins/specclaw/skills/plan/SKILL.md
  - Estimate: small
  - Kind: docs
  - Context: 52000
  - Depends: T11
  - Notes: description lint (≤300 chars, "Use when", no " then "/"→"). Steps skill: show profile, let the user add/skip/assign owners, log hours, tick; say it is tracking only and who may tick per `pm.steps.tick`.

### Wave 11 — Registration and version

- [ ] `T7` — Registration and version: both marketplaces, plugin-split list, CI step, 0.9.18 in every manifest and marketplace entry (AC-15, AC-16)
  - Files: .claude-plugin/marketplace.json, .agents/plugins/marketplace.json, plugins/specclaw/tests/run-plugin-split-tests.sh, .github/workflows/ci.yml, plugins/specclaw/.claude-plugin/plugin.json, plugins/specclaw/.codex-plugin/plugin.json, plugins/specclaw-bf/.claude-plugin/plugin.json, plugins/specclaw-bf/.codex-plugin/plugin.json, plugins/specclaw-sync/.claude-plugin/plugin.json, plugins/specclaw-sync/.codex-plugin/plugin.json, plugins/specclaw-extras/.claude-plugin/plugin.json, plugins/specclaw-extras/.codex-plugin/plugin.json, plugins/specclaw-review/.claude-plugin/plugin.json, plugins/specclaw-review/.codex-plugin/plugin.json, plugins/specclaw-fleet/.claude-plugin/plugin.json, plugins/specclaw-fleet/.codex-plugin/plugin.json, plugins/specclaw-dash/.claude-plugin/plugin.json, plugins/specclaw-dash/.codex-plugin/plugin.json
  - Estimate: small
  - Kind: config
  - Context: 45000
  - Depends: T12
  - Notes: append specclaw-pm to the AC-7 list in run-plugin-split-tests.sh. Version bump as its own commit `chore: bump version to 0.9.18`. CI steps `bash plugins/specclaw-pm/tests/run-pm-tests.sh` and `bash plugins/specclaw-pm/tests/run-steps-tests.sh`. Run run-plugin-split-tests.sh, run-description-lint-tests.sh, run-codex-plugin-tests.sh and run-pm-tests.sh.

### Wave 12 — Changelog

- [ ] `T8` — Docs: CHANGELOG 0.9.18 entry for specclaw-pm
  - Files: CHANGELOG.md
  - Estimate: small
  - Kind: docs
  - Context: 52000
  - Depends: T7
  - Notes: Keep a Changelog style, explain the why (non-dev work invisible to the board and to cost).

---

## Legend

- `[ ]` Pending
- `[~]` In Progress
- `[x]` Complete
- `[!]` Failed
- `[>]` Deferred
