# Design: specclaw-psa: the repo's .specclaw files as the single source for the PSA board

**Change:** 070-psa-file-sync
**Created:** 2026-12-07

## Technical Approach

The specclaw-pm bin is already about 1550 lines, so new logic goes into modules next to
`lib/pm_steps.py` (the 069 precedent). The bin only registers commands:

- `lib/pm_export.py`: reads changes, items, steps and releases into the snapshot dict. It reuses the
  item and release readers by taking them as parameters, so it never imports the bin.
- `lib/pm_apply.py`: the staging-copy engine and op handlers. Handlers build `argparse.Namespace`
  objects and call the existing command functions (item_new, item_close, pm_steps.cmd_tick, ...)
  against the staging dir. Validation and rules therefore stay in one place, and apply cannot drift
  from the CLI.
- `lib/pm_tasks.py`: fence-aware `T<n>` line reader and writer for `tasks.md` / lean `change.md`,
  used by export (read) and `task.status` (write).

`specclaw-psa` is a separate plugin with one python3 stdlib bin. It calls `specclaw-pm` by name, with
the `../../specclaw-pm/bin` PATH fallback that add-ons use for core.

## Architecture

```
specclaw-pm export ──► pm_export ──► sync/snapshot.json ──(push)──► PSA ingest (One Global Portal)
                          ▲ uses pm_tasks, pm_steps, item/release readers

ORBIT ──ops.json──► specclaw-pm apply ──► pm_apply: copy .specclaw → tmp
                                            run handlers (existing commands) on tmp
                                            all ok? copy changed files back (atomic) + export
                                            any fail? discard tmp, exit 1/2

specclaw-psa link   ──► config.yaml psa: block, pm.time.store: psa
specclaw-psa time   ──► POST {url}/api/psa/time  (token ~/.onegp/psa-token)
specclaw-psa check  ──► export in memory == sync/snapshot.json ?
specclaw-psa hook   ──► .git/hooks/pre-commit block: export + git add snapshot
```

Staging copy: `shutil.copytree(<dir>, tmp/.specclaw)`, excluding `worktrees/`, `.lock/`,
`*.jsonl` and `review-memory/`. The diff and copy-back compare file bytes under the included set.
Deleted files are not expected (no op deletes), and the engine refuses if one appears.

## File Changes Map

| File | Change |
|---|---|
| plugins/specclaw-pm/lib/pm_tasks.py | new: T-line parse and marker edit, fence-aware, plan fields |
| plugins/specclaw-pm/lib/pm_export.py | new: snapshot builder |
| plugins/specclaw-pm/lib/pm_apply.py | new: staging engine and ops |
| plugins/specclaw-pm/bin/specclaw-pm | register `export`, `apply`; time-store check in `item log`; pass readers to modules |
| plugins/specclaw-pm/lib/pm_steps.py | time-store check in `cmd_log` |
| plugins/specclaw-pm/tests/run-export-tests.sh | new |
| plugins/specclaw-pm/tests/run-apply-tests.sh | new |
| plugins/specclaw-pm/tests/fixtures/snapshot-expected.json | new: AC-1 golden file |
| plugins/specclaw-pm/README.md | export, apply, time store sections |
| plugins/specclaw-psa/{.claude-plugin,.codex-plugin}/plugin.json | new |
| plugins/specclaw-psa/bin/specclaw-psa | new: link, time, check, hook |
| plugins/specclaw-psa/skills/{link,time}/SKILL.md | new |
| plugins/specclaw-psa/README.md | new: contracts (snapshot, ops, time API, trailers) |
| plugins/specclaw-psa/tests/run-psa-tests.sh | new, with a stub HTTP server |
| plugins/specclaw/templates/config.yaml | `psa:` block, `pm.time.store` |
| plugins/specclaw/lib/plugins.sh, hooks/session-start | `psa` feature and hint |
| marketplaces, split/codex tests, ci.yml, version files, .specclaw/config.yaml version_files | registration, 0.9.19 |
| CHANGELOG.md, .specclaw/context.md | docs |

## Data Model Changes

Snapshot (abridged):

```json
{
  "schema": "specclaw.snapshot/1",
  "project": "kelani-portal",
  "psa": { "projectKey": "KEL" },
  "changes": [
    { "key": "129-psa-project-contract-link", "title": "Contract link", "phase": "build",
      "size": "bounded", "archived": false, "release": "1.2.0",
      "tasks": [ { "ref": "T1", "title": "Contract table", "status": "done", "estimateHours": 2,
                   "agentMinutes": 20, "aiBudgetUsd": 1.0, "doneBy": null } ],
      "human": { "done": 2, "total": 5 } }
  ],
  "items": [ { "id": "I-012", "type": "other", "title": "Environment setup", "status": "doing",
               "owner": "@dev-a", "release": "1.2.0", "due": null, "billable": true,
               "clientVisible": false, "estimateHours": null, "links": [], "mode": null, "capacity": null } ],
  "steps": [ { "change": "129-psa-project-contract-link", "id": "H5", "step": "configuration",
               "owner": "@devops", "status": "todo", "estimateHours": 2, "auto": null, "by": null } ],
  "releases": [ { "version": "1.2.0", "target": "2026-12-20", "status": "planning",
                  "billingMilestone": true, "changes": ["129-psa-project-contract-link"], "items": ["I-012"] } ]
}
```

ops.json:

```json
{ "on_behalf_of": "@dev-a", "request": "orb-7f3a",
  "ops": [ { "op": "item.new", "type": "other", "title": "Environment setup", "release": "1.2.0" },
           { "op": "step.start", "change": "129-psa-project-contract-link", "id": "H5" },
           { "op": "task.status", "change": "129-psa-project-contract-link", "ref": "T3", "status": "done" } ] }
```

`task.status done` result in tasks.md:

```markdown
- [x] `T3` — Wire the contract picker
  - Done-By: @dev-a via ORBIT (unverified)
  - Files: ...
```

Config:

```yaml
pm:
  time:
    store: psa                # file | psa
psa:
  url: "https://portal.example"
  project_key: "KEL"
```

## API Changes

```
specclaw-pm export <dir> [--stdout]
specclaw-pm apply <dir> <ops.json> [--dry-run]
specclaw-psa link <dir> --url U --project KEY
specclaw-psa time <dir> <hours> "<note>" --on <target> [--date D]
specclaw-psa check <dir>
specclaw-psa hook install|uninstall <dir>
```

Time API (implemented in One Global Portal): `POST /api/psa/time`, bearer token, body as FR-11,
responses `201 {id}`, `400/403/404 {error}`.

## Key Decisions

1. **Snapshot over a second parser.** PSA reads one generated JSON file. specclaw owns the parsing
   rules, and PSA does not re-implement them in TypeScript.
2. **No hours in git.** Per-person time has role-scoped visibility in PSA; git cannot provide that.
3. **apply calls the existing commands on a staging copy.** Rules are enforced in one place, and the
   batch is all-or-nothing without a transaction log.
4. **ORBIT is bounded by the op set, not by its prompt.** Anything outside it exits 2.
5. **Dev task done by ORBIT is marked unverified.** specclaw's evidence gate is unchanged.
6. **Hook plus CI check** keeps the snapshot fresh without trusting either one alone.

## Risks & Mitigations

| Risk | Mitigation |
|---|---|
| Snapshot schema drift breaks PSA ingest | versioned `schema`, additive-only within v1, golden-file test |
| Staging copy slow on large `.specclaw/` | exclude worktrees, logs and review memory; only markdown and json |
| Token leak | never printed, read from the home dir, never written to the repo; tests assert absence |
| Developer without the hook pushes a stale snapshot | `specclaw-psa check` in CI; PSA can also reject a stale sha |
| ORBIT commit conflicts with a developer push | per-entity files; ORBIT retries on a non-fast-forward after a rebase (One Global Portal side) |

## Grounding sources

- `plugins/specclaw-pm/lib/pm_steps.py` (069): module pattern, who-may-tick `check_who`.
- `plugins/specclaw/bin/specclaw-parse-tasks` rules quoted in plugins/specclaw/CLAUDE.md: "A task is a
  top-level checkbox line carrying a backtick-wrapped `T<n>` id, **outside** any fence".
- One-Global-Portal `modules/psa/sync/parse.ts` `planFields` / `hoursOf`: plan field grammar.
