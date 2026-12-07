# specclaw-psa

One Global Portal PSA sync for specclaw. The repo's `.specclaw/` files are the single source for the
PSA board. Developers keep them up to date with specclaw and specclaw-pm, PSA reads a generated
snapshot at every pushed commit, and ORBIT (PSA's agent) writes back by committing. Hours worked are
kept in PSA, never in git, so PSA's roles apply: a PM sees every entry, a developer sees only their own.

Requires `specclaw` and `specclaw-pm` (same version).

```
developer (Claude Code)                          One Global Portal PSA / ORBIT
  .specclaw/ ──push──► repo ◄── commit ── specclaw-pm apply ops.json (bot, trailers)
      ▲                 │ push webhook
      └── git pull      ▼
              PSA reads .specclaw/sync/snapshot.json at that sha → board

  time: specclaw-psa time / ORBIT ──► POST /api/psa/time ──► PSA database (role-scoped)
```

## Commands

| Command | Does |
|---|---|
| `specclaw-psa link <dir> --url <https://...> --project <KEY>` | writes the `psa:` block in `config.yaml` and sets `pm.time.store: psa`; the rest of the file is unchanged |
| `specclaw-psa time <dir> <hours> "<note>" --on <target> [--date YYYY-MM-DD]` | logs one time entry to PSA |
| `specclaw-psa check <dir>` | CI check: exit 0 when `sync/snapshot.json` matches the files, 1 when stale or missing |
| `specclaw-psa hook install\|uninstall <dir>` | pre-commit hook that restages a fresh snapshot when `.specclaw/` changed |

Skills: `/specclaw-psa:link` (set up) and `/specclaw-psa:time` (log time from a sentence).

Exit codes: 0 ok, 1 refused or failed (the message says how to fix it), 2 usage error.

`time` takes hours with a unit, like specclaw-pm (`4h`, `1.5 h`, `45m`; a bare `4` is a usage
error), a one-line note, and a target that exists in the local files: `<change>:H<n>` (a human step),
`<change>:T<n>` (a dev task) or `I-NNN` (an item). On success it prints `logged 4h on <target>`.
Redirects are not followed, so the token is never sent to another host.

## Setup

1. `/specclaw-psa:link`, or run `link`, then `specclaw-pm export .specclaw` and `hook install`.
2. Put your personal token, issued in One Global Portal, in `~/.onegp/psa-token`. It is never stored
   in the repo and never printed.
3. Add `specclaw-psa check .specclaw` to CI.

```yaml
pm:
  time:
    store: psa          # file (default) | psa
psa:
  url: "https://portal.example"
  project_key: "KEL"
```

## Contract 1: the snapshot

`specclaw-pm export <dir>` writes `<dir>/sync/snapshot.json`, schema `specclaw.snapshot/1`. It is
deterministic (sorted keys, fixed list order, indent 2, no timestamps). Within v1 the schema only
grows: fields are added, never renamed or removed. It holds no hours worked, rates, cost or tokens.

```json
{
  "schema": "specclaw.snapshot/1",
  "project": "kelani-portal",
  "psa": { "projectKey": "KEL" },
  "changes": [
    { "key": "129-contract-link", "title": "Contract link", "phase": "build", "size": "bounded",
      "archived": false, "release": "1.2.0",
      "tasks": [ { "ref": "T1", "title": "Contract table", "status": "done", "estimateHours": 2,
                   "agentMinutes": 20, "aiBudgetUsd": 1.0, "doneBy": null } ],
      "human": { "done": 2, "total": 5 } }
  ],
  "items": [ { "id": "I-012", "type": "other", "title": "Environment setup", "status": "doing",
               "owner": "@dev-a", "release": "1.2.0", "due": null, "billable": true,
               "clientVisible": false, "estimateHours": null, "links": [], "mode": null,
               "capacity": null } ],
  "steps": [ { "change": "129-contract-link", "id": "H5", "step": "configuration", "owner": "@devops",
               "status": "todo", "estimateHours": 2, "auto": null, "by": null } ],
  "releases": [ { "version": "1.2.0", "target": "2026-12-20", "status": "planning",
                  "billingMilestone": true, "changes": ["129-contract-link"], "items": ["I-012"] } ]
}
```

- Task `status`: `todo | in_progress | done | failed | deferred`. `doneBy` is set when ORBIT marked
  the task done (see contract 2); such a task is unverified until specclaw verify passes.
- Unknown values are `null`.

## Contract 2: ops (ORBIT writes)

PSA runs on a server without Claude Code, so ORBIT does not propose or plan. It only moves planned
work and adds non-dev tasks, through `specclaw-pm apply <dir> ops.json [--dry-run]`:

```json
{ "on_behalf_of": "@dev-a", "request": "orb-7f3a",
  "ops": [ { "op": "item.new", "type": "other", "title": "Environment setup", "release": "1.2.0" },
           { "op": "step.start", "change": "129-contract-link", "id": "H5" },
           { "op": "task.status", "change": "129-contract-link", "ref": "T3", "status": "done" } ] }
```

| Op | Fields |
|---|---|
| `item.new` | `type, title, release?, owner?, due?, estimate?, billable?, links?, mode?, capacity?` |
| `item.status` | `id, status: todo\|doing\|blocked` |
| `item.close` / `item.drop` | `id` / `id, reason` |
| `step.add` | `change, step, owner?, estimate?` |
| `step.start` / `step.block` / `step.tick` | `change, id` (who-may-tick applies to `on_behalf_of`) |
| `task.status` | `change, ref, status: todo\|in_progress\|done` |
| `release.add` / `release.remove` | `version, name` |

- The batch is all or nothing: it runs on a staging copy, and the repo is untouched unless every op
  succeeds. A failure exits 1 (refused) or 2 (invalid) and names the op index.
- Any other op, any `change.*` op, or adding a `T<n>` task exits 2.
- `task.status done` adds `  - Done-By: @handle via ORBIT (unverified)` under the task line. It is not
  build evidence; verify still asks for its own.
- `--dry-run` prints a unified diff and writes nothing. ORBIT shows it to the user before applying.
- When `sync/` exists, `apply` regenerates the snapshot, so it lands in the same commit.

## Contract 3: time API (implemented in One Global Portal)

```
POST {psa.url}/api/psa/time
Authorization: Bearer <~/.onegp/psa-token>
Content-Type: application/json

{ "projectKey": "KEL",
  "target": { "kind": "step", "change": "129-contract-link", "id": "H5" },
  "hours": 4, "date": "2026-12-07", "note": "configuration", "source": "cli" }
```

- `target.kind` is `step` (`<change>:H<n>`), `task` (`<change>:T<n>`) or `item` (`I-NNN`, no `change`).
- Responses: `201 {id}`; `400`, `403` or `404 {error}`.
- PSA scopes reads by role: a PM sees every entry on the project, a developer only their own.
- With `pm.time.store: psa`, `specclaw-pm item log` and `steps log` refuse and point here, so no
  `Actual:` hours are written to files.

## Contract 4: commit trailers

PSA reads these trailers from pushed commits:

| Trailer | Meaning |
|---|---|
| `Change: <NNN-slug>` | the specclaw change the commit belongs to |
| `Task: T<n>` | the task within that change |
| `On-Behalf-Of: @handle` | ORBIT commits: the person who asked |
| `Orbit-Request: <id>` | ORBIT commits: the request id, matching `ops.json` `request` |

ORBIT commits directly to the integration branch as a bot identity and always sets the last two.
