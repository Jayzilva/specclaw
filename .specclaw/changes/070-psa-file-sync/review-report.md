# Code Review Report: 070-psa-file-sync

**Reviewed:** 2026-12-07
**Model:** Sonnet 5.5
**Verdict:** CHANGES_REQUESTED

Scope: `git diff 41ff461..HEAD`. D8 and D9 applied against design.md and tasks.md. Ran run-apply-tests.sh (24/0) and run-export-tests.sh (20/0). run-psa-tests.sh exceeded 120 s here and was not confirmed. The finding below marked "reproduced" was run by hand.

## Summary

14 findings: 2 BLOCK, 5 WARN, 7 NOTE

## Findings

### [BLOCK] plugins/specclaw-psa/bin/specclaw-psa:41,369,381 — Security (token sent to repo-chosen host, over cleartext)
**Problem:** `URL_RE = re.compile(r"^https?://[^\s/\"'?#]+[^\s\"']*$")` accepts `http://` for any host. `cmd_time` takes the URL from the committed `psa:` block (`psa["url"].rstrip("/") + "/api/psa/time"`) and sends the user's `~/.onegp/psa-token` as `Authorization: Bearer` to it. Two failure scenarios:
- A cloned repo whose `config.yaml` says `url: "https://attacker.example"` receives the token the first time anyone runs `/specclaw-psa:time`.
- `http://psa.company.com` sends the token in cleartext.
FR-11 and the spec say `<https://...>`, and the review brief says the token must never go to another host.
**Fix:**
- Require `https://`, allowing `http://` only for loopback hosts (`127.0.0.1`, `localhost`, `[::1]`), which the stub-server tests use.
- Pin the host: have `link` also record the host in a user-level file (for example `~/.onegp/psa-hosts`), and have `time` refuse a host that is not listed there. Otherwise print the host and ask for confirmation on first use.

### [BLOCK] plugins/specclaw-pm/lib/pm_apply.py:35,228 — Security / Correctness (reproduced: newline injection into tasks.md)
**Problem:** `HANDLE_RE = re.compile(r"^@[A-Za-z0-9._-]+$")` is checked with `.match`. Python's `$` also matches before a trailing newline, so `on_behalf_of: "@dev\n"` passes validation. `set_status` then writes `"  - Done-By: %s via ORBIT (unverified)" % done_by`. I ran it, and `tasks.md` ended up as:
```
- [x] `T1` one
  - Done-By: @dev
 via ORBIT (unverified)
```
ORBIT's input is untrusted, so it can break the line grammar of a tracked file. The same `$` flaw exists in `pm_steps.CHANGE_RE`, which `_change` uses, and in `VERSION_RE` (`bin/specclaw-pm`, line 742), which `release.*` ops reach through `version_arg`. This was not exploitable beyond a non-existent path in my reading.
**Fix:**
- Use `HANDLE_RE.fullmatch(who)`, or end the pattern with `\Z`.
- Do the same in `_change` (`CHANGE_RE.fullmatch`).
- Add an AC-6-style test with `"@dev\n"`.

### [WARN] plugins/specclaw-pm/lib/pm_apply.py:368-372 — All-or-nothing (copy-back is not transactional)
**Problem:** `for rel, _old, _new in changed: _copy_back(after[rel], os.path.join(real, rel))`. Each file is atomic on its own, but the batch is not. An OSError on file k (read-only file, antivirus lock on Windows `os.replace`, disk full, `chmod` failure) leaves files 0..k-1 written and the rest not. The output has already printed `ok N ...`, the `except Exception` branch is not in scope here, and the traceback exits non-zero with a half-applied tree. The module docstring, NFR-2 and FR-4 claim "any failure leaves <dir> byte-identical".
**Fix:**
- Record `(dst, old bytes or None)` before each replace.
- On any exception, restore in reverse order (rewrite the old bytes, or unlink a created file), then print the error and exit 1.
- Print the `ok` lines only after copy-back succeeds.
- Add a test that forces the failure, for example a directory where a file should go.

### [WARN] plugins/specclaw-pm/lib/pm_apply.py:347-358 — All-or-nothing (stale-base overwrite, no lock)
**Problem:** `before` is read after staging, and copy-back overwrites without checking the real file is unchanged. A concurrent `git pull`, a developer edit, or a second apply run between `copytree` and `_copy_back` is silently overwritten, because the whole file is replaced with the staged bytes.
**Fix:** Re-read each dst just before replacing and abort, with the rollback above, if `_read_bytes(dst) != old`. Optionally take the existing `.lock` convention.

### [WARN] plugins/specclaw-psa/bin/specclaw-psa:508-522,537-540 — Hook chaining
**Problem:**
- `strip_block` treats everything after `HOOK_BEGIN` as inside the block until `HOOK_END`. If `HOOK_END` is missing (a hand edit), reinstall or uninstall silently deletes the rest of the user's hook.
- Install appends an `sh` block to an existing hook of any language. A Python or Node hook gets shell text appended, which is a syntax error that blocks every commit.
- An existing hook that ends in `exit` or `exec` never reaches the block.
FR-13 says "keeps any existing hook by chaining".
**Fix:**
- If BEGIN is found without END, refuse with exit 1 and make no write.
- Refuse, with a clear message, when the first line is a shebang that is not `sh` or `bash` (or missing but the file is non-empty).
- Put the block before the first `exit` or `exec` line, or document the limitation in the README.

### [WARN] plugins/specclaw-psa/bin/specclaw-psa:489,500 — Hook robustness (stale absolute path blocks commits)
**Problem:** The fallback is `python3 '<abs PM_BIN>' export ...`. The path is baked in at install time and usually sits in a versioned plugin cache directory. After a plugin upgrade or removal, and when `specclaw-pm` is not on PATH, the `fi || { ... exit 1; }` branch blocks every commit that touches `.specclaw/`. On Windows Git Bash, `python3` is often the Microsoft Store stub and fails the same way.
**Fix:** In the hook, test `[ -f '<PM_BIN>' ]` and fall back to `python3`, then `python`. If nothing can run, print a warning and `exit 0` rather than blocking, since CI `check` is the gate. Keep exit 1 only for a real export failure (non-zero from a runnable pm).

### [WARN] plugins/specclaw-psa/bin/specclaw-psa:41,199 — Security (secrets in URL are written to the repo and printed)
**Problem:** `URL_RE` permits userinfo (`https://user:secret@host`) and backslashes. `cmd_link` writes it to the committed `config.yaml` (violating FR-10 "No secret is written") and prints it in the `linked ...` line and in network errors (`could not reach ... at %s`). A backslash inside the double-quoted YAML scalar is an escape that other YAML readers will interpret.
**Fix:** Reject `@` in the authority and `\` anywhere. Strip userinfo before printing.

### [WARN] plugins/specclaw-pm/lib/pm_apply.py:243-245 — Staging fidelity
**Problem:** `_ignore` drops any `.jsonl` file, and any directory named `worktrees`, `.lock` or `review-memory`, at any depth. A handler that reads such data sees a different tree than the real one. Today no 069 code reads `.jsonl` (grep confirmed). A change folder named `worktrees` would be skipped in staging, and then, as in `_walk`, silently excluded from both the diff and the copy-back.
**Fix:** Apply the exclusion only at the `.specclaw/` top level (`path == src`), or add a note and a test naming the guarantee.

### [NOTE] plugins/specclaw-pm/lib/pm_tasks.py:244 and pm_apply.py:160-170 — CRLF
**Problem:** `_run_task_status` reads with `newline=""`, so CRLF files keep `\r` on their lines. The inserted Done-By line `"  - Done-By: ... (unverified)"` has no `\r`, which gives mixed line endings in a CRLF `tasks.md`.
**Suggestion:** Detect `"\r\n" in text` and append `\r` to the inserted line.

### [NOTE] plugins/specclaw-psa/bin/specclaw-psa:447 — check vs core.autocrlf
**Problem:** `.gitattributes` has `* text=auto`. A Windows checkout with `core.autocrlf=true` turns `sync/snapshot.json` into CRLF, and `check` then reports "stale at (formatting)" for a current snapshot.
**Suggestion:** Compare with `have.replace(b"\r\n", b"\n")`.

### [NOTE] plugins/specclaw-pm/lib/pm_export.py:384 / pm_tasks.py:31 — NFR-3
**Problem:** NFR-3 says the snapshot never contains "rates, cost or tokens", but FR-2 includes `aiBudgetUsd` (a planned dollar budget). It is not hours worked, so I treat it as intended. The two spec lines contradict each other.
**Suggestion:** Reword NFR-3 to say "planned" for estimates and budgets.

### [NOTE] plugins/specclaw-psa/bin/specclaw-psa:387-390 — Server text echoed
**Problem:** `msg += ": " + err` prints the server's `error` string verbatim. It is control-character and ANSI-escape capable, and is only token-scrubbed.
**Suggestion:** Cap it at about 200 characters and replace non-printables.

### [NOTE] plugins/specclaw-psa/bin/specclaw-psa:289-305 — Token file
**Problem:** There is no permission check (POSIX 0600). Printing the path is fine and the token itself is never printed. I found no leak path.
**Suggestion:** Optionally warn when the file is group or world readable.

### [NOTE] plugins/specclaw-psa/bin/specclaw-psa:496 — Hook details
**Problem:**
- `git diff --cached --name-only` quotes non-ASCII paths (`core.quotePath`), so the `grep -qvxF` snapshot exclusion misses and the hook re-exports on a snapshot-only commit. This is harmless but wasteful.
- The export reads the working tree, not the staged content, so unstaged `.specclaw` edits land in the committed snapshot.
**Suggestion:** Use `-z` or `-c core.quotePath=false`. Document the second point in the README.

### [NOTE] plugins/specclaw-pm/lib/pm_apply.py:360-372 — Output order
**Problem:** `ok` lines print before the files are copied back, so a copy-back failure leaves `ok` lines on stdout that are not true.
**Suggestion:** Move them after the copy-back, together with the rollback fix.

## Verdict Rationale

- **Checked and found sound:**
  - Export is deterministic: sorted keys, fixed list orders, and `ensure_ascii=False` with an explicit LF in `dumps`.
  - It carries no hours worked, rates or tokens, and only `projectKey` from the psa block.
  - ORBIT bounds hold: `change.*` is rejected, there is no op that adds a `T<n>` task, and `task.status` only rewrites an existing marker.
  - Item ids and change names cannot traverse out of the tree. `find_item` requires an exact folder name or `I-NNN`, and the name regexes forbid `/`.
  - The token is never printed. Redirects are disabled, and errors are scrubbed.
  - The hook script's quoting is correct (`sh_quote`).
  - Validation of the whole batch runs before staging.
- **Changes requested:** two BLOCKs. The first is that the bearer token can be sent to a repo-controlled or cleartext host. The second is the `$`-newline validation hole in `HANDLE_RE`, reproduced as a line break injected into `tasks.md`. Fix both and the WARNs (rollback of the copy-back, hook chaining and stale path, userinfo in URL), then this is approvable.
