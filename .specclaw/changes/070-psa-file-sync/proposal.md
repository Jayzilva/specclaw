# Proposal: specclaw-psa: the repo's .specclaw files as the single source for the PSA board

**Created:** 2026-12-07
**Status:** 🟡 Draft
**Builds on:** 069-pm-planning-layer (specclaw-pm)

## Problem

One Global Portal PSA keeps its board in step with specclaw through several routes: a pushed MCP
payload (`psa_sync_plan`), delivery events, push trailers and effort hooks. Each route has its own
rules, and the board can hold data that no file in the repo shows. PSA also needs board writes to
come from one place. Its agent, ORBIT, does the writing (time, new tasks, ticks), so people do not
type into the platform by hand. Today an ORBIT write would land only in the database, and a
developer's local `.specclaw/` would never see it.

Hours are personal. In PSA a PM sees everyone's entries and a developer sees only their own. Git
cannot enforce that, because everyone with repo access reads every file.

## Proposed Solution

Planning **structure** lives in git. Planning **time** lives in PSA. One path writes each.

```
developer (Claude Code)                            PSA board / ORBIT
  specclaw + specclaw-pm + specclaw-psa            (One Global Portal)
       │ files                                            │ ops (item.new, step.tick, ...)
       ▼                                                  ▼
  .specclaw/  ──push──►  repo  ◄── direct commit ── specclaw-pm apply (bot, On-Behalf-Of trailer)
       ▲                   │ push webhook
       └── git pull        ▼
                    PSA ingests .specclaw/sync/snapshot.json at that sha → board (read model)

  time entries:  specclaw-psa time / ORBIT  ──API──►  PSA database (role-scoped, never in git)
```

**1. `specclaw-pm export`.** It writes `.specclaw/sync/snapshot.json`, schema-versioned: changes
(phase, tasks with estimates), items, human steps (owner, status, estimate), releases. It carries no
hours actually worked and no per-person data beyond owner handles, so PSA reads one file and keeps
no second parser.

**2. `specclaw-pm apply <ops.json> [--dry-run]`.** ORBIT runs on the PSA server, where Claude Code
does not run; specclaw changes are still proposed and built on developers' machines. So ORBIT only
moves work that is already planned, and creates new non-dev tasks. Its ops:
- **Status of planned work:** `item.status` (todo, doing, blocked), `item.close`, `step.start`,
  `step.block`, `step.tick`, and `task.status` for a change's `T<n>` tasks (`todo`, `in_progress`,
  `done`). A dev task marked done by ORBIT gets an indented `- Done-By: @user via ORBIT (unverified)`
  line. It never counts as build evidence, and verify still asks for its own.
- **New tasks:** `item.new` (any PM type) and `step.add` (a human step on an existing change).
  ORBIT never adds `T<n>` tasks to a change's plan, because that would change an approved plan
  outside specclaw.
- **Releases:** `release.add` and `release.remove`.

Time is not an op. ORBIT's timelog goes to PSA's time API, like `specclaw-psa time`.
 The whole batch is validated first and applied all or nothing. Existing rules
(who may tick, done checks, name validation) are enforced here, never in a prompt. `--dry-run`
prints the diff ORBIT shows the user before confirming. Every op carries `on_behalf_of: @handle`.

**3. Time store switch.** `pm.time.store: file | psa` (default `file`, today's behaviour for projects
without PSA). With `psa`, `item log` and `steps log` refuse and point to `specclaw-psa time`, and
`Actual:` in files is no longer written. The board's actual hours come from PSA, which applies its
roles: PM sees all entries, a developer sees only their own.

**4. New plugin `specclaw-psa`** (the PSA-facing add-on):
- `/specclaw-psa:link`: writes `psa:` in config (`url`, `project_key`); no secrets in the repo.
- `specclaw-psa time <hours> "<note>" --on <change:H5 | I-004>`: posts one entry to PSA with the
  developer's personal token (`~/.onegp/psa-token`). This change defines the API contract and
  ships a client that reports clearly when the endpoint or token is missing.
- **pre-commit hook**: regenerates `snapshot.json` when `.specclaw/` changed, so it is never stale.
- **`specclaw-psa check`**: a CI check that fails a push whose snapshot does not match the files.
- Commit trailers (`Change:`, `Task:`, `On-Behalf-Of:`, `Orbit-Request:`) are documented as the
  contract PSA reads.

**5. ORBIT commits directly** to the integration branch as a bot identity. Its commits carry
`On-Behalf-Of: @user` and `Orbit-Request: <id>`. The ORBIT agent itself, the webhook ingest and the
role-scoped time API are built in One Global Portal, in separate changes.

## Scope

### In Scope
- `specclaw-pm export` and the snapshot JSON schema (versioned, documented in the README).
- `specclaw-pm apply` with the op set above, all-or-nothing, `--dry-run` diff, `on_behalf_of`.
- `pm.time.store` switch and the refusal path in `item log` / `steps log`.
- `plugins/specclaw-psa/`: manifests, `link` and `time` skills, `bin/specclaw-psa` (python3 stdlib:
  `link`, `time`, `check`, `hook install`), the pre-commit hook, README with the API contract and the
  trailer contract, tests.
- Registration (marketplaces, plugin-split and codex lists, CI), version 0.9.19, CHANGELOG.

### Out of Scope
- Everything in One Global Portal: the ORBIT agent (Claude Agent SDK), the push webhook and
  snapshot ingest, the read model, the role-scoped time API and token screen. These are separate
  changes in that repo, under its own rules.
- Removing the existing routes (`psa_sync_plan`, delivery events, push tracking). PSA retires them
  once ingest is live.
- The Delivery team's specclaw sync. The snapshot could serve them too; that is an ask to that team,
  not a change to their module.
- Two-way merge of concurrent edits beyond what git already does; per-entity files keep conflicts rare.

## Impact

- **Size:** architectural (a new plugin and a file contract, the snapshot schema and ops, that
  One Global Portal will depend on)
- **Files affected:** ~25 (estimated)
- **Complexity:** large
- **Risk:** medium. The snapshot schema becomes a cross-repo contract: it is versioned and
  additive-only from v1.

## Decisions (2026-12-07, operator)

1. Personal time stays in PSA behind its roles: PM sees all entries, a developer sees only their
   own. No per-person hours in git.
2. ORBIT commits directly to the integration branch (bot identity, trailers), not through PRs.
3. User-facing names use "One Global Portal". The old product name stays only in existing code
   identifiers owned by other teams.

4. Token path `~/.onegp/psa-token` and time API `/api/psa/time` confirmed.
5. The deployed PSA cannot run Claude Code; it runs on developers' machines. ORBIT therefore only
   changes the status of planned tasks (dev `T<n>` tasks, items, steps), logs time (to PSA, not git)
   and creates new non-dev tasks (items, steps). It never creates changes and never adds `T<n>` tasks.

Size waiver: one connected feature (export, apply, time store switch and the specclaw-psa plugin) that
defines the cross-repo contract One Global Portal builds against (snapshot schema, ops, time API,
trailers); splitting it would ship a contract in halves. About 1,830 production lines on top of 069.
Approved by the operator on 2026-12-07.

## Open Questions

- None blocking.

---

**To proceed:** Review this proposal and approve to begin planning.
