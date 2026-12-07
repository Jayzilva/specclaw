#!/usr/bin/env bash
# run-apply-tests.sh — specclaw-pm apply: bounded op batches, all or nothing (change 070, FR-4..FR-6,
# FR-8, NFR-2, AC-4..AC-6). Offline, plain bash + python3.
#
# A scratch .specclaw/ with pm.steps.tick: owner, one change with a steps file (H<n> owned by @dev-a),
# an item whose done check fails, a release, and an excluded timeline.jsonl. Every refusal compares a
# recursive sha listing of the tree before and after.
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
BIN="$HERE/../bin/specclaw-pm"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
PASS=0
FAIL=0
check() {
  if eval "$2"; then echo "PASS: $1"; PASS=$((PASS + 1))
  else echo "FAIL: $1"; FAIL=$((FAIL + 1)); [ -f "$TMP/out" ] && cat "$TMP/out"; [ -f "$TMP/err" ] && cat "$TMP/err"; fi
}
pm() { python3 "$BIN" "$@" </dev/null; }
sums() { (cd "$TMP/repo" && find .specclaw -type f -print | LC_ALL=C sort | while IFS= read -r f; do
  printf '%s  %s\n' "$(sha1sum < "$f" | cut -d' ' -f1)" "$f"; done); }
ops() { printf '%s\n' "$1" > "$TMP/ops.json"; }
apply_() { pm apply "$SC" "$TMP/ops.json" "$@" >"$TMP/out" 2>"$TMP/err"; }

mkdir -p "$TMP/repo" && cd "$TMP/repo" || exit 2
SC=.specclaw
mkdir -p "$SC/changes/101-contract-link"
echo '{"phase": "build", "size": "bounded"}' > "$SC/changes/101-contract-link/state.json"
echo '{"event": "x"}' > "$SC/changes/101-contract-link/timeline.jsonl"
printf '# Proposal: Contract link\n\nBody.\n' > "$SC/changes/101-contract-link/proposal.md"
cat > "$SC/config.yaml" <<'EOF'
# fixture
project:
  name: "kelani-portal"
pm:
  billable_default: yes
  steps:
    tick: owner      # any | owner | listed
    allowed: []
EOF
pm steps init "$SC" 101-contract-link >/dev/null || exit 2
H="$(pm steps add "$SC" 101-contract-link configuration --owner @dev-a)" || exit 2
pm item new "$SC" other "Environment setup" >/dev/null || exit 2   # I-001, ## Outcome empty
pm release new "$SC" 1.2.0 >/dev/null || exit 2
NEXT="$(pm next "$SC")"
S0="$(sums)"

# --- AC-4: third op invalid -> exit 2 naming op 2, byte-identical ---------------------------------
ops '{"on_behalf_of": "@dev-a", "request": "orb-1", "ops": [
  {"op": "item.new", "type": "other", "title": "Setup"},
  {"op": "step.tick", "change": "101-contract-link", "id": "'"$H"'"},
  {"op": "release.add", "version": "1.2.0", "name": "101-contract-link", "colour": "red"}]}'
apply_; r=$?
check "AC-4 batch with an invalid third op exits 2 naming op 2; tree byte-identical" \
  '[ "$r" = 2 ] && grep -q "^op 2 release.add: unknown field" "$TMP/err" && [ ! -s "$TMP/out" ] && [ "$(sums)" = "$S0" ]'

ops '{"on_behalf_of": "@dev-a", "request": "orb-1", "ops": [
  {"op": "item.new", "type": "other", "title": "Setup"},
  {"op": "step.tick", "change": "101-contract-link", "id": "'"$H"'"},
  {"op": "release.add", "version": "9.9.9", "name": "101-contract-link"}]}'
apply_; r=$?
check "AC-4 a third op failing at run time (no such release) exits 2 naming op 2; byte-identical" \
  '[ "$r" = 2 ] && grep -q "^op 2 release.add: no release" "$TMP/err" && ! grep -q specclaw-apply- "$TMP/err" && [ "$(sums)" = "$S0" ]'

# --- AC-6 / FR-6: bounds ---------------------------------------------------------------------------
ops '{"on_behalf_of": "@dev-b", "request": "orb-2", "ops": [
  {"op": "step.tick", "change": "101-contract-link", "id": "'"$H"'"}]}'
apply_; r=$?
check "AC-6 step.tick under tick: owner by a non-owner exits 1 naming the rule; byte-identical" \
  '[ "$r" = 1 ] && grep -q "^op 0 step.tick: pm.steps.tick is owner" "$TMP/err" && [ "$(sums)" = "$S0" ]'

ops '{"on_behalf_of": "@dev-a", "request": "orb-3", "ops": [
  {"op": "item.status", "id": "I-001", "status": "doing"},
  {"op": "change.new", "name": "999-evil"}]}'
apply_; r=$?
check "AC-6 a change.new op exits 2 naming op 1; byte-identical" \
  '[ "$r" = 2 ] && grep -q "^op 1 change.new:" "$TMP/err" && [ "$(sums)" = "$S0" ]'

ops '{"on_behalf_of": "@dev-a", "request": "orb-4", "ops": [
  {"op": "task.add", "change": "101-contract-link", "ref": "T9", "title": "Sneak a task"}]}'
apply_; r=$?
check "AC-6 an op adding a T<n> task exits 2; byte-identical" \
  '[ "$r" = 2 ] && grep -q "^op 0 task.add: unknown op" "$TMP/err" && [ "$(sums)" = "$S0" ]'

ops '{"on_behalf_of": "@dev-a", "request": "orb-5", "ops": [
  {"op": "item.status", "id": "I-001", "status": "done"}]}'
apply_; r1=$?
ops '{"on_behalf_of": "@dev-a", "request": "orb-5", "ops": [
  {"op": "step.add", "change": "../escape", "step": "qa"}]}'
apply_; r2=$?
ops '{"on_behalf_of": "@dev-a", "request": "orb-5", "ops": [
  {"op": "item.new", "type": "other", "title": 7}]}'
apply_; r3=$?
check "FR-6 item.status done, a path-like change name and a wrong field type each exit 2; byte-identical" \
  '[ "$r1$r2$r3" = 222 ] && [ "$(sums)" = "$S0" ]'

ops '{"on_behalf_of": "@dev-a", "request": "orb-6", "ops": [
  {"op": "item.status", "id": "I-001", "status": "doing"},
  {"op": "item.close", "id": "I-001"}]}'
apply_; r=$?
check "FR-4 item.close failing its done check exits 1 naming op 1; earlier op discarded; byte-identical" \
  '[ "$r" = 1 ] && grep -q "^op 1 item.close: cannot close" "$TMP/err" && [ "$(sums)" = "$S0" ]'

for doc in '{"on_behalf_of": "dev-a", "request": "x", "ops": [{"op": "item.close", "id": "I-001"}]}' \
           '{"on_behalf_of": "@dev-a", "request": "", "ops": [{"op": "item.close", "id": "I-001"}]}' \
           '{"on_behalf_of": "@dev-a", "request": "x", "ops": []}' \
           '{"on_behalf_of": "@dev-a", "request": "x", "ops": [' ; do
  ops "$doc"; apply_; echo "$?" >> "$TMP/codes"
done
pm apply "$TMP/nope" "$TMP/ops.json" >/dev/null 2>&1; echo "$?" >> "$TMP/codes"
pm apply "$SC" "$TMP/missing.json" >/dev/null 2>&1; echo "$?" >> "$TMP/codes"
check "FR-4 bad handle, empty request, empty ops, bad JSON, missing dir, missing file each exit 2" \
  '[ "$(tr -d "\r\n" < "$TMP/codes")" = 222222 ] && [ "$(sums)" = "$S0" ]'

# --- AC-5: dry run --------------------------------------------------------------------------------
VALID='{"on_behalf_of": "@dev-a", "request": "orb-7", "ops": [
  {"op": "item.new", "type": "other", "title": "Setup", "release": "1.2.0", "estimate": 2, "billable": false},
  {"op": "step.tick", "change": "101-contract-link", "id": "'"$H"'"},
  {"op": "release.add", "version": "1.2.0", "name": "101-contract-link"}]}'
ops "$VALID"; apply_ --dry-run; r=$?
check "AC-5 --dry-run prints a unified diff with repo-root paths and writes nothing" \
  '[ "$r" = 0 ] && grep -q "^+++ b/.specclaw/steps/101-contract-link.md$" "$TMP/out" \
   && grep -q "^--- /dev/null$" "$TMP/out" && grep -q "^+++ b/.specclaw/items/$NEXT-other-setup/item.md$" "$TMP/out" \
   && grep -q "^@@ " "$TMP/out" && grep -q "^+- \[x\] \`$H\` configuration .* · by: @dev-a$" "$TMP/out" \
   && ! grep -q "^changed:" "$TMP/out" && [ "$(sums)" = "$S0" ] && ! grep -q $'"'"'\r'"'"' "$TMP/out"'

# --- AC-4: valid batch ----------------------------------------------------------------------------
[ -d "$SC/sync" ] && rm -rf "$SC/sync"
apply_; r=$?
S1="$(sums)"
CHANGED="$(diff <(echo "$S0") <(echo "$S1") | sed -n 's/^> [0-9a-f]*  //p' | LC_ALL=C sort -u)"
EXPECT="$(printf '%s\n' ".specclaw/items/$NEXT-other-setup/item.md" .specclaw/releases.json \
  .specclaw/releases/1.2.0/release.md .specclaw/steps/101-contract-link.md | LC_ALL=C sort)"
LISTED="$(sed -n 's/^changed: //p' "$TMP/out" | LC_ALL=C sort)"
check "AC-4 valid batch prints one ok line per op" \
  '[ "$r" = 0 ] && [ "$(grep -c "^ok " "$TMP/out")" = 3 ] && grep -q "^ok 0 item.new $NEXT$" "$TMP/out" \
   && grep -q "^ok 1 step.tick 101-contract-link:$H$" "$TMP/out" && grep -q "^ok 2 release.add 1.2.0:101-contract-link$" "$TMP/out"'
check "AC-4 valid batch changes exactly those files and lists them" \
  '[ "$CHANGED" = "$EXPECT" ] && [ "$LISTED" = "$EXPECT" ]'
check "AC-4 the files carry the edits (Release, Estimate, ticked by on_behalf_of, release scope)" \
  'grep -q "^\*\*Release:\*\* 1.2.0" "$SC/items/$NEXT-other-setup/item.md" && grep -q "^\*\*Billable:\*\* no" "$SC/items/$NEXT-other-setup/item.md" \
   && grep -q "^Estimate: 2h" "$SC/items/$NEXT-other-setup/item.md" \
   && grep -q "\`$H\` configuration .* · by: @dev-a$" "$SC/steps/101-contract-link.md" \
   && grep -q "101-contract-link" "$SC/releases/1.2.0/release.md" && grep -q "101-contract-link" "$SC/releases.json"'
check "FR-8 no sync/ dir: apply creates no snapshot; excluded jsonl untouched" \
  '[ ! -e "$SC/sync" ] && [ "$(cat "$SC/changes/101-contract-link/timeline.jsonl")" = "{\"event\": \"x\"}" ]'

# --- FR-8: snapshot regenerated when sync/ exists -------------------------------------------------
pm export "$SC" >/dev/null || exit 2
SNAP0="$(sha1sum < "$SC/sync/snapshot.json")"
ops '{"on_behalf_of": "@dev-a", "request": "orb-8", "ops": [
  {"op": "item.status", "id": "I-001", "status": "blocked"}]}'
apply_; r=$?
pm export "$SC" --stdout > "$TMP/fresh.json"
check "FR-8 with sync/: the snapshot is regenerated, listed as changed and equals a fresh export" \
  '[ "$r" = 0 ] && grep -q "^changed: .specclaw/sync/snapshot.json$" "$TMP/out" \
   && [ "$SNAP0" != "$(sha1sum < "$SC/sync/snapshot.json")" ] && cmp -s "$TMP/fresh.json" "$SC/sync/snapshot.json" \
   && grep -q "\"status\": \"blocked\"" "$SC/sync/snapshot.json"'

ops '{"on_behalf_of": "@dev-a", "request": "orb-9", "ops": [
  {"op": "item.drop", "id": "I-001", "reason": "not needed"},
  {"op": "release.remove", "version": "1.2.0", "name": "101-contract-link"},
  {"op": "step.add", "change": "101-contract-link", "step": "handover", "owner": "@pm", "estimate": "1h"}]}'
apply_; r=$?
check "FR-6 item.drop, release.remove and step.add apply; step.add reports the new H id" \
  '[ "$r" = 0 ] && grep -q "^\*\*Status:\*\* dropped" "$SC"/items/I-001-*/item.md \
   && ! grep -q "101-contract-link" "$SC/releases/1.2.0/release.md" \
   && grep -q "^ok 2 step.add 101-contract-link:H[0-9]*$" "$TMP/out" && grep -q "handover · @pm · Estimate: 1h" "$SC/steps/101-contract-link.md"'

# --- AC-7 / FR-7: task.status on a change's T<n> tasks ---------------------------------------------
PARSE="$(command -v specclaw-parse-tasks || echo "$HERE/../../specclaw/bin/specclaw-parse-tasks")"
C2="$SC/changes/102-picker"
mkdir -p "$C2" "$SC/changes/archive/090-old"
cat > "$C2/tasks.md" <<'EOF'
# Tasks

```markdown
- [ ] `T9` — fenced example, not a task
```

- [ ] `T1` — Contract table
  - Files: a.ts
  - Estimate: 2h
- [!] `T2` — Picker
  - Files: b.ts
- [ ] `T3` — Wire it
  - Files: c.ts
EOF
printf '# Change\n\n## Tasks\n\n- [ ] `T1` — Old\n' > "$SC/changes/archive/090-old/change.md"
count() { bash "$PARSE" --count "$C2/tasks.md" 2>/dev/null; }   # <done> <total> <failed> <deferred>
N0="$(count)"

ops '{"on_behalf_of": "@dev-a", "request": "orb-t1", "ops": [
  {"op": "task.status", "change": "102-picker", "ref": "T1", "status": "done"},
  {"op": "task.status", "change": "102-picker", "ref": "T3", "status": "in_progress"}]}'
apply_; r=$?
check "AC-7 done adds one Done-By line under T1; in_progress marks T3; fenced T9 untouched" \
  '[ "$r" = 0 ] && grep -q "^ok 0 task.status 102-picker:T1$" "$TMP/out" \
   && [ "$(sed -n "/\`T1\`/{n;p;}" "$C2/tasks.md")" = "  - Done-By: @dev-a via ORBIT (unverified)" ] \
   && grep -q "^- \[x\] \`T1\`" "$C2/tasks.md" && grep -q "^- \[~\] \`T3\`" "$C2/tasks.md" \
   && grep -q "^- \[ \] \`T9\`" "$C2/tasks.md" && [ "$(grep -c "Done-By" "$C2/tasks.md")" = 1 ]'

ops '{"on_behalf_of": "@dev-b", "request": "orb-t2", "ops": [
  {"op": "task.status", "change": "102-picker", "ref": "T1", "status": "done"}]}'
apply_
check "AC-7 done again replaces the Done-By line (one line, new handle)" \
  '[ "$(grep -c "Done-By" "$C2/tasks.md")" = 1 ] && grep -q "Done-By: @dev-b via ORBIT" "$C2/tasks.md"'

if [ -n "$N0" ]; then
  check "AC-7 core specclaw-parse-tasks --count: total unchanged (3), done 0 to 1"     '( set -- $N0; t0=$2; d0=$1; set -- $(count); [ "$2" = "$t0" ] && [ "$t0" = 3 ] && [ "$1" = $((d0 + 1)) ] )'
else
  echo "SKIP: specclaw-parse-tasks not runnable here; marker checks still ran"
fi

ops '{"on_behalf_of": "@dev-a", "request": "orb-t3", "ops": [
  {"op": "task.status", "change": "102-picker", "ref": "T1", "status": "todo"}]}'
apply_
check "AC-7 moving away from done removes the Done-By line" \
  'grep -q "^- \[ \] \`T1\`" "$C2/tasks.md" && ! grep -q "Done-By" "$C2/tasks.md" && grep -q "  - Estimate: 2h" "$C2/tasks.md"'

S1="$(sums)"
ops '{"on_behalf_of": "@dev-a", "request": "orb-t4", "ops": [
  {"op": "task.status", "change": "102-picker", "ref": "T2", "status": "done"}]}'
apply_; r=$?
check "AC-7 a failed task cannot go to done (exit 1, byte-identical)" \
  '[ "$r" = 1 ] && grep -q "^op 0 task.status: 102-picker:T2 is failed" "$TMP/err" && [ "$(sums)" = "$S1" ]'

ops '{"on_behalf_of": "@dev-a", "request": "orb-t5", "ops": [
  {"op": "task.status", "change": "090-old", "ref": "T1", "status": "done"}]}'
apply_; r=$?
check "AC-7 an archived change is refused (exit 1, byte-identical)" \
  '[ "$r" = 1 ] && grep -q "archived" "$TMP/err" && [ "$(sums)" = "$S1" ]'

ops '{"on_behalf_of": "@dev-a", "request": "orb-t6", "ops": [
  {"op": "task.status", "change": "102-picker", "ref": "T9", "status": "done"}]}'
apply_; r=$?
check "AC-7 a fenced or unknown ref exits 2; failed task can move to in_progress" \
  '[ "$r" = 2 ] && [ "$(sums)" = "$S1" ] && { ops "{\"on_behalf_of\": \"@dev-a\", \"request\": \"orb-t7\", \"ops\": [{\"op\": \"task.status\", \"change\": \"102-picker\", \"ref\": \"T2\", \"status\": \"in_progress\"}]}"; apply_; } && grep -q "^- \[~\] \`T2\`" "$C2/tasks.md"'

# --- AC-8 / FR-9: pm.time.store: psa refuses item log and steps log ------------------------------
pm item log "$SC" I-001 2h "file mode works" --who @dev-a >/dev/null 2>&1
check "AC-8 default store (file): item log writes Actual" 'grep -q "^- .* · @dev-a · 2h · file mode works" "$SC/items/"I-001-*/item.md'
cp "$SC/config.yaml" "$TMP/config.bak"
cat >> "$SC/config.yaml" <<'EOF'
  time:
    store: psa       # file | psa
EOF
S2="$(sums)"
pm item log "$SC" I-001 3h "env setup" --who @dev-a >"$TMP/out" 2>"$TMP/err"; r1=$?
pm steps log "$SC" 101-contract-link "$H" 1h "config" --who @dev-a >>"$TMP/out" 2>>"$TMP/err"; r2=$?
check "AC-8 store psa: item log and steps log exit 1 pointing to specclaw-psa time; byte-identical" \
  '[ "$r1" = 1 ] && [ "$r2" = 1 ] && [ "$(grep -c "time is kept in PSA for this project: use specclaw-psa time" "$TMP/err")" = 2 ] && [ "$(sums)" = "$S2" ]'
cp "$TMP/config.bak" "$SC/config.yaml"

# --- review fixes (070 code review) ---------------------------------------------------------------
# 1. A trailing newline never passes a validator ($ matched before it; now fullmatch / \Z).
S3="$(sums)"
ops '{"on_behalf_of": "@dev\n", "request": "orb-r1", "ops": [
  {"op": "task.status", "change": "102-picker", "ref": "T1", "status": "done"}]}'
apply_; r1=$?
ops '{"on_behalf_of": "@dev-a", "request": "orb-r1", "ops": [
  {"op": "step.add", "change": "101-contract-link\n", "step": "qa"}]}'
apply_; r2=$?
ops '{"on_behalf_of": "@dev-a", "request": "orb-r1", "ops": [
  {"op": "release.add", "version": "1.2.0\n", "name": "101-contract-link"}]}'
apply_; r3=$?
python3 - "$HERE/../lib" <<'PY' >"$TMP/out" 2>&1; r4=$?
import sys
sys.path.insert(0, sys.argv[1])
import pm_tasks
for bad in ("@dev\n", "@a b", "@x\ty", "@a\x1b[31m", ""):
    try:
        pm_tasks.set_status("- [ ] `T1` one\n", "T1", "done", done_by=bad)
    except ValueError:
        continue
    sys.exit("accepted %r" % bad)
PY
check "review-1 on_behalf_of \"@dev\\n\", change \"101-x\\n\", version \"1.2.0\\n\" each exit 2; set_status refuses whitespace/control in done_by; byte-identical" \
  '[ "$r1$r2$r3" = 222 ] && [ "$r4" = 0 ] && grep -q "^op 0 release.add: bad version" "$TMP/err" && [ "$(sums)" = "$S3" ]'

# 2. Copy-back is one unit: a failure part-way restores every file already written.
NEXT2="$(pm next "$SC")"
ROLL='{"on_behalf_of": "@dev-a", "request": "orb-r2", "ops": [
  {"op": "item.new", "type": "other", "title": "Rollback probe"},
  {"op": "release.add", "version": "1.2.0", "name": "101-contract-link"},
  {"op": "task.status", "change": "102-picker", "ref": "T3", "status": "todo"}]}'
D0="$(cd "$TMP/repo" && find .specclaw -type d | LC_ALL=C sort)"
ops "$ROLL"; SPECCLAW_PM_APPLY_FAIL_AFTER=3 apply_; r1=$?
D1="$(cd "$TMP/repo" && find .specclaw -type d | LC_ALL=C sort)"
SPECCLAW_PM_APPLY_FAIL_AFTER=0 apply_; r2=$?
check "review-2 copy-back failing after 3 files (and after 0) exits 1, prints no ok/changed lines, tree and dirs byte-identical" \
  '[ "$r1$r2" = 11 ] && grep -q "^apply: copy-back failed, nothing written" "$TMP/err" && [ ! -s "$TMP/out" ] \
   && [ "$(sums)" = "$S3" ] && [ "$D1" = "$D0" ] && [ ! -e "$SC/items/$NEXT2-other-rollback-probe" ]'

# 3. A real file edited between staging and copy-back aborts the whole batch, nothing written.
cp "$SC/changes/102-picker/tasks.md" "$TMP/tasks.bak"
SPECCLAW_PM_APPLY_TEST_EDIT=changes/102-picker/tasks.md apply_; r=$?
LAST="$(tail -n 1 "$SC/changes/102-picker/tasks.md")"
cp "$TMP/tasks.bak" "$SC/changes/102-picker/tasks.md"
check "review-3 a file changed during apply exits 1 naming it; no other file written; no ok lines" \
  '[ "$r" = 1 ] && grep -q "^apply: .specclaw/changes/102-picker/tasks.md changed during apply; retry" "$TMP/err" \
   && [ "$LAST" = "concurrent edit" ] && [ ! -s "$TMP/out" ] && [ "$(sums)" = "$S3" ]'

# 4. worktrees/.lock/review-memory are excluded only at the top of .specclaw/.
mkdir -p "$SC/changes/worktrees" "$SC/worktrees/wt1"
printf -- '- [ ] `T1` one\n' > "$SC/changes/worktrees/tasks.md"
printf 'scratch\n' > "$SC/worktrees/wt1/notes.md"
ops '{"on_behalf_of": "@dev-a", "request": "orb-r4", "ops": [
  {"op": "task.status", "change": "worktrees", "ref": "T1", "status": "done"}]}'
apply_; r=$?
check "review-4 a change folder named worktrees is staged and copied back; top-level worktrees/ stays excluded" \
  '[ "$r" = 0 ] && grep -q "^changed: .specclaw/changes/worktrees/tasks.md$" "$TMP/out" && grep -q "^- \[x\] \`T1\`" "$SC/changes/worktrees/tasks.md" \
   && ! grep -q "^changed: .specclaw/worktrees/" "$TMP/out" && [ "$(cat "$SC/worktrees/wt1/notes.md")" = scratch ]'

# 5. CRLF tasks.md stays CRLF after done (Done-By inserted) and after todo (Done-By removed).
mkdir -p "$SC/changes/103-crlf"
printf -- '# Tasks\r\n\r\n- [ ] `T1` one\r\n  - Files: a.ts\r\n- [ ] `T2` two\r\n' > "$SC/changes/103-crlf/tasks.md"
allcrlf() { [ "$(grep -c '' "$1")" = "$(grep -c $'\r$' "$1")" ]; }
ops '{"on_behalf_of": "@dev-a", "request": "orb-r5", "ops": [
  {"op": "task.status", "change": "103-crlf", "ref": "T1", "status": "done"}]}'
apply_; r1=$?
allcrlf "$SC/changes/103-crlf/tasks.md"; c1=$?
[ "$(sed -n '4p' "$SC/changes/103-crlf/tasks.md" | tr -d '\r')" = "  - Done-By: @dev-a via ORBIT (unverified)" ]; d1=$?  # allcrlf checks its \r
ops '{"on_behalf_of": "@dev-a", "request": "orb-r5", "ops": [
  {"op": "task.status", "change": "103-crlf", "ref": "T1", "status": "todo"}]}'
apply_; r2=$?
allcrlf "$SC/changes/103-crlf/tasks.md"; c2=$?
check "review-5 CRLF tasks.md: no mixed line endings after done and after todo; Done-By added then removed" \
  '[ "$r1$c1$d1$r2$c2" = 00000 ] && ! grep -q "Done-By" "$SC/changes/103-crlf/tasks.md" \
   && [ "$(grep -c "" "$SC/changes/103-crlf/tasks.md")" = 5 ]'

rm -f "$TMP/out" "$TMP/err"
echo "PASS $PASS / FAIL $FAIL"
[ "$FAIL" = 0 ] || exit 1
