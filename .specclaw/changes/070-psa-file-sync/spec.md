# Spec: specclaw-psa: the repo's .specclaw files as the single source for the PSA board

**Change:** 070-psa-file-sync
**Created:** 2026-12-07
**Size:** architectural
**Builds on:** 069-pm-planning-layer

## Overview

Git holds planning structure, and PSA holds time. `specclaw-pm export` writes one snapshot file that
PSA ingests at each pushed commit. `specclaw-pm apply` is the only way ORBIT (server-side, no Claude
Code) changes files: it moves planned work and creates non-dev tasks. The new plugin `specclaw-psa`
links a repo to PSA, sends time entries to PSA, keeps the snapshot fresh through a pre-commit hook,
and checks freshness in CI.

## Requirements

### Functional Requirements

**Export**

- **FR-1** `specclaw-pm export <dir> [--stdout]` writes `<dir>/sync/snapshot.json` (or prints it).
  It is deterministic: keys sorted, lists in a fixed order (changes by folder name, items by id,
  steps by change then id, releases by natural version), indent 2, trailing newline, no timestamps.
  The same files always give a byte-identical snapshot.
- **FR-2** Snapshot schema `specclaw.snapshot/1`:
  `{ schema, project, psa: {projectKey} | null, changes: [...], items: [...], steps: [...], releases: [...] }`.
  - change: `{ key, title, phase, size, archived, release, tasks: [{ ref, title, status, estimateHours,
    agentMinutes, aiBudgetUsd, doneBy }], human: {done,total} | null }`. Task `status` is
    `todo | in_progress | done | failed | deferred`. `doneBy` is the handle from a `Done-By:` line or null.
  - item: `{ id, type, title, status, owner, release, due, billable, clientVisible, estimateHours,
    links, mode, capacity }`.
  - step: `{ change, id, step, owner, status, estimateHours, auto, by }`.
  - release: `{ version, target, status, billingMilestone, changes, items }`.
  - **No hours worked** appear anywhere (no `Actual`, no log lines). Unknown values are null.
- **FR-3** Task parsing follows specclaw's rule: a task is a top-level checkbox line with a backticked
  `T<n>` id outside any ``` fence, in `tasks.md` (full) or under `## Tasks` in `change.md` (lean).
  Markers: `[ ]` todo, `[~]` in_progress, `[x]` done, `[!]` failed, `[>]` deferred. Plan fields
  (`Estimate`, `Agent`, `AI budget`) use the same grammar as PSA's `planFields` (one line or one per
  line); a bad value is null and is reported on stderr, never guessed.

**Apply**

- **FR-4** `specclaw-pm apply <dir> <ops.json> [--dry-run]`. `ops.json` is
  `{ "on_behalf_of": "@handle", "request": "<id>", "ops": [ {"op": ..., ...}, ... ] }`.
  All ops are validated and applied to a staging copy of `<dir>`. Only when every op succeeds are the
  changed files copied back (each atomically). Any failure exits with that op's code (1 refused,
  2 invalid), names the op index, and leaves `<dir>` byte-identical.
- **FR-5** `--dry-run` applies to the staging copy, prints a unified diff of every changed file
  (paths relative to the repo root) and writes nothing.
- **FR-6** Op set (the bounds ORBIT works within):
  - `item.new {type, title, release?, owner?, due?, estimate?, billable?, links?, mode?, capacity?}`
  - `item.status {id, status: todo|doing|blocked}`, `item.close {id}` (done checks apply),
    `item.drop {id, reason}`
  - `step.add {change, step, owner?, estimate?}`, `step.start|step.block|step.tick {change, id}` (the
    acting handle is `on_behalf_of`, so the who-may-tick rule applies to the person, not the bot)
  - `task.status {change, ref, status: todo|in_progress|done}` (FR-7)
  - `release.add|release.remove {version, name}`
  Any other op, including any `change.*` op or adding a `T<n>` task, exits 2.
- **FR-7** `task.status` edits the marker of one `T<n>` line in the change's `tasks.md` (or lean
  `change.md`), outside fences. `done` also inserts, directly under the task line, an indented line
  `  - Done-By: @handle via ORBIT (unverified)`, replacing an earlier `Done-By:` line. Moving away
  from `done` removes it. A change folder that is archived is refused (exit 1). A task currently
  `[!]` failed or `[>]` deferred can only move to `todo` or `in_progress`.
- **FR-8** `apply` prints one line per applied op (`ok 0 item.new I-012`) and, on success, the list of
  changed files. It runs `export` at the end when `<dir>/sync/` exists, so the snapshot is in the
  same commit.

**Time store**

- **FR-9** `pm.time.store: file | psa` (default `file`). With `psa`, `item log` and `steps log` exit 1:
  "time is kept in PSA for this project: use specclaw-psa time". Nothing else changes.

**specclaw-psa**

- **FR-10** `specclaw-psa link <dir> --url <https://...> --project <KEY>` writes or replaces a
  column-0 `psa:` block in `config.yaml` (`url`, `project_key`), keeping the rest of the file
  byte-identical. It sets `pm.time.store: psa`, adding the key when absent. No secret is written.
- **FR-11** `specclaw-psa time <dir> <hours> "<note>" --on <change:H<n> | change:T<n> | I-NNN>
  [--date YYYY-MM-DD]` sends `POST {url}/api/psa/time` with
  `Authorization: Bearer <token from ~/.onegp/psa-token>` and JSON
  `{ projectKey, target: {kind: "step"|"task"|"item", change?, id}, hours, date, note, source: "cli" }`.
  Hours use the specclaw-pm grammar. The target must exist in the local files (exit 2 otherwise).
  - 2xx: prints `logged <h> on <target>` and exits 0.
  - No link, no token file, or an empty token: exit 1 with the exact fix.
  - Network error or non-2xx: exit 1 with the status and the response's `error` field if present.
  The token is never printed.
- **FR-12** `specclaw-psa check <dir>` regenerates the snapshot in memory and compares it with
  `<dir>/sync/snapshot.json`: exit 0 when equal, 1 when stale or missing (naming the first differing
  key path), 2 on usage errors. Usable as a CI step.
- **FR-13** `specclaw-psa hook install <dir>` installs a git pre-commit hook. It is idempotent and keeps
  any existing hook by chaining. When staged paths include `.specclaw/` (other than the snapshot), the
  hook runs `specclaw-pm export` and stages `sync/snapshot.json`. A failing export blocks the commit
  with its message. `hook uninstall` removes only its own block.
- **FR-14** Skills: `/specclaw-psa:link` (set up and install the hook), `/specclaw-psa:time` (log time
  from natural language by resolving the target with the user, then calling `specclaw-psa time`).
- **FR-15** README documents the snapshot schema, the ops contract, the time API contract and the
  commit trailers PSA reads: `Change:`, `Task:`, `On-Behalf-Of:`, `Orbit-Request:`.

**Packaging**

- **FR-16** Register `specclaw-psa` like `specclaw-pm` (both marketplaces, split and codex lists, CI,
  `plugins.sh` feature `psa` with a session-start hint when config has a `psa:` block, config template
  `psa:` block and `pm.time.store`, `plugin.version_files`). Bump every plugin to 0.9.19. CHANGELOG
  and context.md.

### Non-Functional Requirements

- **NFR-1** python3 stdlib only (`urllib.request` for HTTP). No network in tests: they use a local stub
  server bound to 127.0.0.1.
- **NFR-2** Byte-identical on refusal (apply, link, time, item/steps log in psa mode).
- **NFR-3** The snapshot never contains hours worked, rates, actual cost or token counts. Planned
  values from task plan lines (`estimateHours`, `agentMinutes`, `aiBudgetUsd`) are plan, not actuals,
  and are allowed.
- **NFR-4** Names validated before use in paths (reuse the 069 validators).
- **NFR-5** Windows and POSIX: `\n` writes, `/` in printed paths, the hook script is POSIX sh.

## Acceptance Criteria

- **AC-1** `export` on a fixture (lean and full changes, an archived change, items, steps, releases)
  matches a checked-in expected JSON, and a second run is byte-identical. (FR-1, FR-2)
- **AC-2** The snapshot contains no `Actual`, `actual`, `hours` of work or log text, even when items
  and steps have logs. (NFR-3)
- **AC-3** Task parsing: a fenced `` `T9` `` is ignored; markers map to the five statuses; plan
  fields on one line or per line parse; a bad estimate is null with a stderr note. (FR-3)
- **AC-4** `apply` with a valid batch (`item.new`, `step.tick`, `release.add`) changes exactly those
  files and prints ok lines; a batch whose third op is invalid exits 2 naming op 2, and the tree is
  byte-identical. (FR-4, FR-6, FR-8)
- **AC-5** `--dry-run` prints a unified diff and writes nothing. (FR-5)
- **AC-6** `step.tick` under `tick: owner` with `on_behalf_of` not the owner exits 1. A `change.new`
  op or an op adding a `T<n>` exits 2. (FR-6)
- **AC-7** `task.status done` on T2 sets `[x]` and adds one `Done-By:` line; doing it twice keeps one
  line; back to `in_progress` removes it; an archived change exits 1; a fenced T2 example is untouched;
  `specclaw-parse-tasks --count` still counts the same total. (FR-7)
- **AC-8** With `pm.time.store: psa`, `item log` and `steps log` exit 1 and the files are
  byte-identical. (FR-9)
- **AC-9** `link` writes the `psa:` block and `pm.time.store: psa`, changes nothing else in config,
  and a second `link` replaces the block in place. (FR-10)
- **AC-10** `time` against a stub server sends the documented method, path, header and JSON, and
  prints `logged`; a missing token, a missing link, an unknown target and a 403 each exit with the
  documented code and message; the token never appears in output. (FR-11)
- **AC-11** `check` exits 0 on a fresh snapshot, 1 after an item edit, 1 when missing. (FR-12)
- **AC-12** `hook install` twice gives one block; a commit touching `.specclaw/items/` gets the
  regenerated snapshot staged; an existing hook still runs; `uninstall` removes only its block.
  (FR-13)
- **AC-13** Registration: split and codex tests list specclaw-psa; versions 0.9.19 everywhere;
  description lint passes; CI lists the new suites. (FR-16)

## Edge Cases

- A repo with no `sync/` dir: `apply` does not create a snapshot unless `export` was run once
  (the link skill runs it).
- A change folder with both `tasks.md` and `change.md`: `tasks.md` wins, as in PSA's reader.
- `Done-By:` written by hand under a task: treated the same as ORBIT's, replaced on the next done.
- Concurrent ORBIT commit and developer push: plain git; per-entity files keep conflicts rare, and the
  snapshot is regenerated by the hook on the developer's merge commit.

## Dependencies

- 069-pm-planning-layer: `specclaw-pm` items, steps, releases, validators, who-may-tick.
- One Global Portal (separate changes): snapshot ingest on push, `/api/psa/time` with role-scoped
  reads, the token screen, and ORBIT (Claude Agent SDK) calling `apply` in a server-side checkout and
  committing with trailers.

## Notes

- Decisions (2026-12-07): time stays in PSA (PM sees all, developer sees own); ORBIT commits directly;
  "One Global Portal" in user-facing names; token `~/.onegp/psa-token`, endpoint `/api/psa/time`;
  ORBIT only moves planned work, logs time and creates non-dev tasks.
