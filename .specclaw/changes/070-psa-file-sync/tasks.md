# Tasks: specclaw-psa: the repo's .specclaw files as the single source for the PSA board

**Change:** 070-psa-file-sync
**Created:** 2026-12-07
**Total Tasks:** 8

## Summary

Three new specclaw-pm modules (tasks, export, apply) with thin bin registration, then the time-store
switch, then the specclaw-psa plugin (CLI, then skills and docs), then registration and release.
Each task touches the bin only through `grep -n` and small edits; it never reads the whole file.

## Tasks

### Wave 1 — Task lines and export

- [x] `T1` — `lib/pm_tasks.py` and `lib/pm_export.py`; `specclaw-pm export`; golden-file tests (AC-1, AC-2, AC-3)
  - Files: plugins/specclaw-pm/lib/pm_tasks.py, plugins/specclaw-pm/lib/pm_export.py, plugins/specclaw-pm/bin/specclaw-pm, plugins/specclaw-pm/tests/run-export-tests.sh, plugins/specclaw-pm/tests/fixtures/snapshot-expected.json
  - Estimate: large
  - Kind: backend
  - Context: 58000
  - Notes: spec FR-1..FR-3, NFR-3; design Data Model. pm_tasks: fence-aware T-line reader (marker → status, Done-By handle, plan fields with PSA grammar) and a marker writer used later by T3. Export reuses item/release/step readers passed in from the bin (never import the bin). Deterministic output. Read the bin only via grep -n and the regions you need.

### Wave 2 — Apply engine

- [x] `T2` — `lib/pm_apply.py` staging engine, `specclaw-pm apply` with `--dry-run`, ops item.*, step.*, release.add/remove; tests (AC-4, AC-5, AC-6)
  - Files: plugins/specclaw-pm/lib/pm_apply.py, plugins/specclaw-pm/bin/specclaw-pm, plugins/specclaw-pm/tests/run-apply-tests.sh
  - Estimate: large
  - Kind: backend
  - Context: 59000
  - Depends: T1
  - Notes: FR-4..FR-6, FR-8. Copy .specclaw to a temp dir (exclusions in design), run handlers there by calling existing command functions with Namespace objects (`on_behalf_of` becomes `--who`), diff, copy back atomically only on full success, then export when sync/ exists. Unknown op, change.*, or adding T tasks → exit 2 with the op index.

### Wave 3 — Dev task status

- [x] `T3` — `task.status` op with the Done-By line, archived refusal, failed/deferred rule; tests (AC-7)
  - Files: plugins/specclaw-pm/lib/pm_apply.py, plugins/specclaw-pm/lib/pm_tasks.py, plugins/specclaw-pm/tests/run-apply-tests.sh
  - Estimate: medium
  - Kind: backend
  - Context: 50000
  - Depends: T2
  - Notes: FR-7. Assert with core `specclaw-parse-tasks --count` (PATH or ../../specclaw/bin fallback) that totals are unchanged; skip that assert if bash cannot run it, but keep the marker checks.

### Wave 4 — Time store switch

- [x] `T4` — `pm.time.store: psa` refuses `item log` and `steps log`; tests (AC-8)
  - Files: plugins/specclaw-pm/bin/specclaw-pm, plugins/specclaw-pm/lib/pm_steps.py, plugins/specclaw-pm/tests/run-apply-tests.sh
  - Estimate: small
  - Kind: backend
  - Context: 45000
  - Depends: T3
  - Notes: Context is the real working set: the estimator counts the whole 1550-line bin (read=64000), but this task reads it only through grep -n and a few regions. FR-9. Read the setting block-scoped (pm: → time: → store). Byte-identical on refusal.

### Wave 5 — specclaw-psa CLI

- [x] `T5` — `plugins/specclaw-psa/bin/specclaw-psa`: link, time (HTTP client), check, hook install/uninstall; tests with a 127.0.0.1 stub server (AC-9..AC-12)
  - Files: plugins/specclaw-psa/bin/specclaw-psa, plugins/specclaw-psa/tests/run-psa-tests.sh
  - Estimate: large
  - Kind: backend
  - Context: 58000
  - Depends: T4
  - Notes: FR-10..FR-13, NFR-1, NFR-2, NFR-5. python3 stdlib, mode 100755 (git update-index --chmod=+x). Calls `specclaw-pm` by name with ../../specclaw-pm/bin fallback. Token file `~/.onegp/psa-token` (tests set HOME to a temp dir). The hook block is POSIX sh, marked `# >>> specclaw-psa` / `# <<< specclaw-psa`.

### Wave 6 — Skills and docs

- [x] `T6` — specclaw-psa skills (link, time), manifests, README with the four contracts; specclaw-pm README sections; config template `psa:` and `pm.time.store` (FR-14, FR-15)
  - Files: plugins/specclaw-psa/skills/link/SKILL.md, plugins/specclaw-psa/skills/time/SKILL.md, plugins/specclaw-psa/.claude-plugin/plugin.json, plugins/specclaw-psa/.codex-plugin/plugin.json, plugins/specclaw-psa/README.md, plugins/specclaw-pm/README.md, plugins/specclaw/templates/config.yaml
  - Estimate: medium
  - Kind: docs
  - Context: 48000
  - Depends: T5
  - Notes: description lint rules. The time skill resolves the target with the user (change step, dev task or item; offers to create an item via `specclaw-pm item new` when none fits) and never guesses hours.

### Wave 7 — Registration and version

- [x] `T7` — Marketplaces, split and codex lists, CI suites, `psa` feature in plugins.sh plus session-start hint, version_files, 0.9.19 everywhere (AC-13)
  - Files: .claude-plugin/marketplace.json, .agents/plugins/marketplace.json, plugins/specclaw/tests/run-plugin-split-tests.sh, plugins/specclaw/tests/run-codex-plugin-tests.sh, .github/workflows/ci.yml, plugins/specclaw/lib/plugins.sh, plugins/specclaw/hooks/session-start, .specclaw/config.yaml
  - Estimate: small
  - Kind: config
  - Context: 45000
  - Depends: T6
  - Notes: version bump as its own commit. Session-start: `[ -n "$(section_val psa project_key)" ] && missing "One Global Portal PSA sync" psa`.

### Wave 8 — Changelog and context

- [ ] `T8` — CHANGELOG 0.9.19 and context.md line for specclaw-psa
  - Files: CHANGELOG.md, .specclaw/context.md
  - Estimate: small
  - Kind: docs
  - Context: 55000
  - Depends: T7
  - Notes: read only the top of CHANGELOG.md (the estimator counts all 52 KB).

---

## Legend

- `[ ]` Pending
- `[~]` In Progress
- `[x]` Complete
- `[!]` Failed
- `[>]` Deferred
