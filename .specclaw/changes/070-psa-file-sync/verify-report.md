# Verify Report: 070-psa-file-sync

**Verdict:** PASS
**Date:** 2026-12-07
**Commit:** 76c4682 (branch specclaw/070-psa-file-sync)
**Host:** Windows 11, Git Bash, Python 3.13

## Acceptance criteria

| AC | Result | Evidence |
|---|---|---|
| AC-1 | pass | run-export-tests: golden file `fixtures/snapshot-expected.json` (lean, full, archived change, items, steps, releases); second run byte-identical |
| AC-2 | pass | run-export-tests AC-2: no Actual/actual/log text with logged items and steps |
| AC-3 | pass | run-export-tests AC-3: fenced T9 ignored, five markers, plan fields one line or per line, bad estimate null + stderr |
| AC-4 | pass | run-apply-tests AC-4: valid batch changes exactly its files; invalid third op exits 2 naming op 2, tree byte-identical |
| AC-5 | pass | run-apply-tests AC-5: unified diff, nothing written, no CR |
| AC-6 | pass | run-apply-tests AC-6: non-owner tick exits 1; change.new and task.add exit 2 |
| AC-7 | pass | run-apply-tests AC-7 (6 checks): Done-By add/replace/remove, fenced T9 untouched, core `specclaw-parse-tasks --count` total unchanged, failed→done refused, archived refused; review-5 CRLF |
| AC-8 | pass | run-apply-tests AC-8: psa store refuses item log and steps log, byte-identical |
| AC-9 | pass | run-psa-tests AC-9: block + store psa, rest byte-identical, second link replaces in place |
| AC-10 | pass | run-psa-tests AC-10: method/path/header/body for step, task, item; missing token, missing link, unknown target, 403 exit 1/2 with messages; token never in output; untrusted host sends nothing |
| AC-11 | pass | run-psa-tests AC-11: 0 fresh, 1 after item edit (`items[0].status`), 1 missing; CRLF snapshot accepted |
| AC-12 | pass | run-psa-tests AC-12: one block after two installs; items commit gets the snapshot; old hook runs; uninstall removes only its block |
| AC-13 | pass (see note) | split and codex lists include specclaw-psa; 0.9.19 in 18 manifests + 9 marketplace entries; description lint 53 skills, no new offences; CI lists export, apply and psa suites |

## Commands

- `bash plugins/specclaw-pm/tests/run-apply-tests.sh` → exit 0, PASS 29 / FAIL 0
- `bash plugins/specclaw-pm/tests/run-export-tests.sh` → exit 0, PASS 20 / FAIL 0
- `bash plugins/specclaw-pm/tests/run-pm-tests.sh` → exit 0, PASS 27 / FAIL 0 (fix-6 skipped on Windows)
- `bash plugins/specclaw-pm/tests/run-steps-tests.sh` → exit 0, PASS 44 / FAIL 0
- `bash plugins/specclaw-psa/tests/run-psa-tests.sh` → exit 0, PASS 41 / FAIL 0 (1 POSIX-only skip: token permission warning)
- `bash plugins/specclaw/tests/run-bootstrap-hook-tests.sh` → PASS 44 / FAIL 0
- `bash plugins/specclaw/tests/run-description-lint-tests.sh` → no new offences (53 skills)
- `bash plugins/specclaw/tests/run-codex-plugin-tests.sh` → all checks passed
- session-start hint checked with an isolated copy of the core plugin: config with `psa: project_key` names `/plugin install specclaw-psa@chan4lk`; without it, no hint
- `python3 -m py_compile` on the four pm modules, the pm bin and the psa bin → ok
- `specclaw-verify size .specclaw 070-psa-file-sync` → 4730 production lines against origin/main (includes 069's 2903), over the 400 cap, with the operator's size waiver in proposal.md (exit 0)
- Screenshots: not applicable (CLI plugins, no UI).

## Not verified on this host

- `run-plugin-split-tests.sh` AC-7 fails on Windows only (glob `\` vs `/` paths), as for 069. Linux CI must confirm.
- Token-file permission warning (POSIX only) and fix-6 mode checks: Linux CI must confirm.
- CI does not run on the fork (Actions disabled), so no CI run exists yet.
- The One Global Portal side (snapshot ingest, `/api/psa/time`, token screen, ORBIT) is out of scope; the contracts are in `plugins/specclaw-psa/README.md`.

## Code review

**Code Review:** CHANGES_REQUESTED → addressed — 14 findings: 2 BLOCK, 5 WARN, 7 NOTE (review-report.md). All fixed in 76c4682 with tests (apply review-1..5, psa "review ..." checks), except: the token permission warning is untested on Windows, and the hook still reads the working tree rather than the index (documented in the README; `specclaw-psa check` in CI catches a mismatch). Not re-reviewed after the fixes.
