# Code Review Report: 069-pm-planning-layer

**Reviewed:** 2026-12-07
**Model:** claude-sonnet-5-5
**Verdict:** CHANGES_REQUESTED

## Summary

9 findings: 1 BLOCK, 5 WARN, 3 NOTE. design.md and tasks.md were not weighted for D8/D9; the review targeted the requested focus areas.

## Findings

### [BLOCK] plugins/specclaw-pm/bin/specclaw-pm (git mode 100644) — Correctness / packaging
**Problem:** `git ls-files -s plugins/specclaw-pm/bin` shows `100644 ... plugins/specclaw-pm/bin/specclaw-pm`. All 62 other plugin bins are `100755`. The plugin's `bin/` goes on PATH only for executable files on Linux/macOS, so `command -v specclaw-pm` fails after a fresh clone or marketplace install. Core `plan.md` step 12 and the lean `skills/plan/SKILL.md` step 5 are guarded by that check, so the PM prompt would silently never fire on those platforms. The skills would also fail with "command not found". The tests pass only because they call `python3 "$BIN"` directly and never exercise the exec bit.
**Fix:** `git update-index --chmod=+x plugins/specclaw-pm/bin/specclaw-pm`. Add a check to run-pm-tests.sh such as `[ -x "$BIN" ]` plus `git ls-files -s` showing mode 100755.

### [WARN] plugins/specclaw-pm/lib/pm_steps.py:427-446 (cmd_set) — Correctness (FR-29, FR-30)
**Problem:** `steps set <H> status done|doing|blocked|todo` changes a step's status with no `check_who` call and without recording `by:`. Quoted: `s["status"] = v` / `s["skipped"] = None` / `save_line(path, lines, i, s)`.
- With `pm.steps.tick: owner` or `listed`, anyone can mark any step done through `set`, so the who-may-tick rule can be bypassed.
- A person's `set status doing` on an `auto:` step leaves it without `by:`. `sync` then moves it to `done` when the rule fires, which breaks "a step a person ticked is never changed".

**Fix:** Run the same `who_arg` and `check_who` path for `status`, and set `by`. Or make `set status` accept only `todo` (unskip) and send the rest through start/block/tick. `owner` and `estimate` can stay open if reassignment is intended; say so in the README.

### [WARN] plugins/specclaw-pm/bin/specclaw-pm:1178-1186 (board_data) with 1334-1342 (cmd_board) — FR-16
**Problem:** `board --json` is specified to "write no file". `board_data` calls `pm_steps.sync(specclaw_dir, name)` for every change that has a steps file, and `sync` calls `write_atomic` on `steps/<change>.md`. `--json` therefore mutates tracked files, and so does any read-only use of the board. FR-30 does say `board` syncs first, so the two FRs conflict. Decide which one wins.
**Fix:** Either compute the auto status in memory for `--json` without writing, or document in FR-16 and the README that steps files may be updated.

### [WARN] plugins/specclaw-pm/bin/specclaw-pm:1061-1085 (_import_releases_json) and 1088-1097 — releases.json guard
**Problem:** `--import` is guarded only by the missing `releases/` directory.
- Entries with an invalid version are skipped with a stderr line, then `write_releases_json` replaces the hand-written file with only the imported releases. Skipped entries, unrecognised keys and malformed targets are lost silently.
- If every row is skipped, `os.makedirs(releases_dir)` still runs, so the guard is disarmed for later runs.
- The guard only checks `not isdir(releases/)`. Any other path that creates an empty `releases/` removes the protection for a hand-written `releases.json`.

**Fix:** In `--import`, refuse (exit 1) when any entry cannot be imported, or write the original to `releases.json.bak` first. Make the guard compare the versions in the file with those under `releases/` rather than the bare existence of the directory.

### [WARN] plugins/specclaw-pm/bin/specclaw-pm:848-856 (change_path) and plugins/specclaw-pm/bin/specclaw-pm:677-681 (_change_arg), plus pm_steps.steps_path via cmd_ask — path traversal on Windows
**Problem:** `change_path` rejects `/`, `\\`, `.` and `..`, but not `:`. On Windows `os.path.join(changes_dir, "C:foo")` returns the drive-relative `C:foo`, which escapes `.specclaw/changes`. `release add <v> C:foo` and release.md scope lines read in `release notes` and `board` then probe and read `C:foo/proposal.md`. The effect is limited (an isdir check plus reading a title), but it breaks the containment the function is written to give. `cmd_ask` also feeds an unvalidated `change` into `pm_steps.steps_path` (`steps/../x.md`); that only performs an existence check, but `pm_steps.CHANGE_RE` already exists.
**Fix:** Validate change names with `^[A-Za-z0-9][A-Za-z0-9._-]*$` in `change_path` and `_change_arg`, as pm_steps already does.

### [WARN] plugins/specclaw-pm/bin/specclaw-pm:91-101 and plugins/specclaw-pm/lib/pm_steps.py:34-44 (write_atomic) — portability
**Problem:** `tempfile.mkstemp` creates the file with mode 0600, and `os.replace` installs it. Every rewritten item, release, steps file, `releases.json` and `BOARD.md` becomes 0600 on POSIX. core `specclaw-set-phase` explicitly does `chmod 644` for this reason ("mktemp is 0600; state.json is committed and read by every renderer"). Files that other users, containers (fleet) or CI read can break. A crash between mkstemp and replace also leaves a `.specclaw-pm-*` file in tracked directories.
**Fix:** `os.chmod(tmp, 0o644)` (or copy the old file's mode) before `os.replace`.

### [WARN] plugins/specclaw-pm/bin/specclaw-pm:406-413 (item_set status) — FR-7
**Problem:** `item set <id> status done` is allowed by FR-5, but it skips every done check in FR-7 and the `--force "<reason>"` audit line. Evidence-gated closing is therefore advisory.
**Fix:** Refuse `status done` in `item set` with a pointer to `item close`, or document the escape hatch.

### [NOTE] plugins/specclaw-pm/bin/specclaw-pm:1315-1330 (board_path) — FR-17
**Problem:** On failure of `git rev-parse --path-format=absolute --git-path ...` (git older than 2.31), the code falls back to `return tracked`. Off an integration branch that writes the tracked BOARD.md, which is what FR-17 exists to prevent.
**Suggestion:** Drop `--path-format=absolute` and resolve a relative result against the repo toplevel, or return a non-tracked path on failure.

### [NOTE] plugins/specclaw/templates/config.yaml:234-251 — FR-24
**Problem:** FR-24 says a commented `pm:` block, "inert without the plugin". The template ships a live, uncommented `pm:` block (`billable_default: yes`, `kt: no`, ...). It is harmless with the block-scoped readers here and the tests cover that scoping, but other whole-file grep readers can now see `billable:` and `mode:` keys.
**Suggestion:** Comment the block, or amend FR-24.

### [NOTE] plugins/specclaw-pm/lib/pm_steps.py:~560 (auto_target, rule "pr") — FR-30
**Problem:** `if "pr" in ph: return "doing"` fires for any recorded `pr` phase record, whatever its status (`set-phase` accepts free-form statuses, for example `failed`). The spec says "doing when a PR is raised".
**Suggestion:** Require `st("pr").get("status")` to be one of `raised|merged|open`.

## Checked and found sound

- **Config scoping:** `read_pm_config`, `read_steps_config` and `_base_branch` all enter and leave blocks on column-0 keys. The fixture also puts `build: billable/meetings.mode` before `pm:`.
- **Refusals:** every refusal path checked raises before any `write_atomic` call (`item set`, `item close`, `release status`, `release add` of an unknown name, `steps` commands), so files stay byte-identical.
- **Path safety:** `find_item` only joins names found in `os.listdir`.
- **Git calls:** every git call uses a list argv with no shell.
- **Hours:** the grammar accepts 2h, 1.5 h, 45m and 45 min, and minutes are stored as hours rounded to two places.
- **Auto rules:** forward only through `RANK`, and a step with `by:` is skipped.
- **Guard in core:** both core edits are conditional on `specclaw-pm` being on PATH. See the BLOCK about the exec bit, which defeats the guard's purpose. The session-start hint is gated on `.specclaw/items` existing.
- **Notes:** `release notes` emits only change titles and client-visible done item titles, with no hours, billable or cost.
- **Line endings:** `read_text` strips `\r` and writes use `newline="\n"`, so CRLF files are normalised to LF on first write.

## Verdict Rationale

One packaging defect would make the core integration inert on Linux and macOS: the non-executable `specclaw-pm` bin. It is a one-line fix, but it breaks FR-20 end to end and the tests do not catch it. The remaining findings are real but bounded, so they are WARN or NOTE. The most substantive are the `steps set status` bypass of the who-may-tick rule and the auto-rule guarantee (FR-29, FR-30), the releases.json `--import` data-loss path, and the `board --json` side effect. Requesting changes for the exec bit; the rest can ride with it or follow.
