#!/usr/bin/env bash
# run-export-tests.sh — specclaw-pm export: the PSA snapshot (change 070, FR-1..FR-3, NFR-3,
# AC-1..AC-3). Offline, plain bash + python3.
#
# A scratch .specclaw/ with a config (project name + psa block), a full change (tasks.md), a lean
# change (change.md ## Tasks), an archived change with state.json, a steps file with a log, items
# with logs (spike, kt, other) and a release holding one change and one item. The snapshot must equal
# fixtures/snapshot-expected.json (the contract PSA reads) and carry no hours worked or log text.
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
BIN="$HERE/../bin/specclaw-pm"
GOLDEN="$HERE/fixtures/snapshot-expected.json"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
PASS=0
FAIL=0
check() {
  if eval "$2"; then echo "PASS: $1"; PASS=$((PASS + 1))
  else echo "FAIL: $1"; FAIL=$((FAIL + 1)); [ -f "$TMP/out" ] && cat "$TMP/out"; fi
}
pm() { python3 "$BIN" "$@" </dev/null; }

mkdir -p "$TMP/repo" && cd "$TMP/repo" || exit 2
SC=.specclaw
mkdir -p "$SC/changes/101-contract-link" "$SC/changes/102-lean-api" "$SC/changes/archive/090-old-thing"

cat > "$SC/config.yaml" <<'EOF'
# fixture
version: 1

project:
  name: "kelani-portal"   # shown in PSA
  description: "fixture"

decoy:
  project_key: "WRONG"

pm:
  billable_default: yes

psa:
  url: "https://portal.example"
  project_key: "KEL"
EOF

# full change: tasks.md (T1 done with a one-line plan, T2 in progress with per-line fields and a
# Done-By, T3 t-shirt estimate, T4 bad estimate, a fenced example T9)
cat > "$SC/changes/101-contract-link/proposal.md" <<'EOF'
# Proposal: Contract link

Body.
EOF
echo '{"phase": "build", "size": "bounded"}' > "$SC/changes/101-contract-link/state.json"
cat > "$SC/changes/101-contract-link/tasks.md" <<'EOF'
# Tasks: Contract link

## Tasks

### Wave 1 — Data

- [x] `T1` — Contract table
  - Files: db/contract.sql
  - Estimate: 2h · Agent: 20m · AI budget: $1.00

- [~] `T2` — **Wire the contract picker**
  - Estimate: 90m
  - Agent: 1h
  - AI budget: $0.50
  - Done-By: @dev-a via ORBIT (unverified)

Example of the format:

```markdown
- [ ] `T9` — not a task
```

### Wave 2 — Polish

- [ ] `T3`: Copy review
  - Estimate: medium
- [!] `T4` - Load test
  - Estimate: lots
- [>] `T5` Later work
EOF

# lean change: change.md, tasks only under ## Tasks
cat > "$SC/changes/102-lean-api/change.md" <<'EOF'
# Change: Lean API

## Why

- [x] `T7` — not in the Tasks section

## Tasks

- [ ] `T1` — Endpoint
  Estimate: 1h | Agent: 10m
- [X] `T2` — Tests

### Notes under Tasks

- [~] `T3` — still in the section (lower heading)

## After

- [ ] `T8` — outside the section
EOF

# archived change with state.json
cat > "$SC/changes/archive/090-old-thing/proposal.md" <<'EOF'
# Proposal: Old thing
EOF
echo '{"phase": "archived", "size": "spike"}' > "$SC/changes/archive/090-old-thing/state.json"
cat > "$SC/changes/archive/090-old-thing/tasks.md" <<'EOF'
- [x] `T1` — Done long ago
EOF

ok=0
pm steps init "$SC" 101-contract-link --profile bounded >/dev/null || ok=1
pm steps log "$SC" 101-contract-link H1 2h "SECRETNOTE-step" --who @ba --date 2026-12-01 >/dev/null || ok=1
pm steps tick "$SC" 101-contract-link H1 --who @ba >/dev/null 2>&1 || pm steps tick "$SC" 101-contract-link H1 >/dev/null || ok=1
pm steps set "$SC" 101-contract-link H5 estimate 2h >/dev/null || ok=1
mkdir -p "$SC/steps" && printf '# Steps: 999-gone

- [ ] `H1` qa · @qa · Estimate: 1h · Actual: 0h
' > "$SC/steps/999-gone.md"
pm item new "$SC" spike "Pick a PDF library" --owner @dev-a --estimate 4h --due 2026-12-15 >/dev/null || ok=1
pm item log "$SC" I-001 3h "SECRETNOTE-spike" --who @dev-a --date 2026-12-02 >/dev/null || ok=1
pm item new "$SC" kt "Handover to support" --billable no --link docs/kt.md --link 101-contract-link >/dev/null || ok=1
pm item log "$SC" I-002 1h "SECRETNOTE-kt" --who @dev-b --date 2026-12-03 >/dev/null || ok=1
pm item new "$SC" other "Environment setup" --owner @devops >/dev/null || ok=1
pm item set "$SC" I-003 status doing >/dev/null || ok=1
pm item set "$SC" I-003 client-visible yes >/dev/null || ok=1
pm release new "$SC" 1.2.0 --target 2026-12-20 --billing-milestone yes >/dev/null || ok=1
pm release add "$SC" 1.2.0 101-contract-link >/dev/null || ok=1
pm release add "$SC" 1.2.0 I-003 >/dev/null || ok=1
pm release new "$SC" 1.10.0 >/dev/null || ok=1
check "fixture builds through the CLI" '[ "$ok" = 0 ]'

# AC-1: golden file, deterministic
out="$(pm export "$SC" 2>"$TMP/err1")"; r=$?
SNAP="$SC/sync/snapshot.json"
check "AC-1 export exits 0 and prints the snapshot path with /" \
  '[ "$r" = 0 ] && [ "$out" = ".specclaw/sync/snapshot.json" ] && [ -f "$SNAP" ]'
tr -d '\r' < "$GOLDEN" > "$TMP/golden"
check "AC-1 snapshot equals fixtures/snapshot-expected.json" 'cmp -s "$SNAP" "$TMP/golden" || { diff "$TMP/golden" "$SNAP" | head -40; false; }'
cp "$SNAP" "$TMP/first"
pm export "$SC" >/dev/null 2>&1
check "AC-1 second run is byte-identical" 'cmp -s "$SNAP" "$TMP/first"'
pm export "$SC" --stdout > "$TMP/stdout.json" 2>/dev/null
check "FR-1 --stdout prints the same JSON" 'cmp -s "$TMP/stdout.json" "$TMP/first"'
check "FR-1 no CR bytes, trailing newline" \
  '! grep -q $'"'"'\r'"'"' "$SNAP" && [ "$(tail -c 1 "$SNAP" | od -An -c | tr -d " ")" = "\\n" ]'

# AC-2: no hours worked, no log text
check "AC-2 no Actual / actualHours / actual" '! grep -qi "actual" "$SNAP"'
check "AC-2 no log note text" '! grep -q "SECRETNOTE" "$SNAP"'
check "FR-2 steps only for existing changes (999-gone skipped)" '! grep -q "999-gone" "$SNAP"'
check "AC-2 no log line fragments (· @)" '! grep -q "· @" "$SNAP"'
check "AC-2 the sources really do have logs" \
  'grep -q "SECRETNOTE-spike" "$SC"/items/I-001-*/item.md && grep -q "SECRETNOTE-step" "$SC/steps/101-contract-link.md"'

# AC-3: task parsing
q() { python3 -c 'import json,sys
s=json.load(open(sys.argv[1],encoding="utf-8"))
c={x["key"]:x for x in s["changes"]}
print(eval(sys.argv[2]))' "$SNAP" "$1"; }
check "AC-3 fenced T9 ignored; full change refs" \
  '[ "$(q "[t[\"ref\"] for t in c[\"101-contract-link\"][\"tasks\"]]")" = "['"'"'T1'"'"', '"'"'T2'"'"', '"'"'T3'"'"', '"'"'T4'"'"', '"'"'T5'"'"']" ]'
check "AC-3 markers map to the five statuses" \
  '[ "$(q "\" \".join(t[\"status\"] for t in c[\"101-contract-link\"][\"tasks\"])")" = "done in_progress todo failed deferred" ]'
check "AC-3 one-line plan fields parse" \
  '[ "$(q "[(t[\"estimateHours\"], t[\"agentMinutes\"], t[\"aiBudgetUsd\"]) for t in c[\"101-contract-link\"][\"tasks\"][:1]]")" = "[(2, 20, 1.0)]" ]'
check "AC-3 per-line plan fields and Done-By parse" \
  '[ "$(q "[(t[\"estimateHours\"], t[\"agentMinutes\"], t[\"aiBudgetUsd\"], t[\"doneBy\"], t[\"title\"]) for t in c[\"101-contract-link\"][\"tasks\"][1:2]]")" = "[(1.5, 60, 0.5, '"'"'@dev-a'"'"', '"'"'Wire the contract picker'"'"')]" ]'
check "AC-3 bad estimate is null with a stderr note naming it" \
  '[ "$(q "c[\"101-contract-link\"][\"tasks\"][3][\"estimateHours\"]")" = None ] && grep -q "101-contract-link: T4: bad Estimate '"'"'lots'"'"'" "$TMP/err1"'
check "AC-3 t-shirt estimate is null with no note" \
  '[ "$(q "c[\"101-contract-link\"][\"tasks\"][2][\"estimateHours\"]")" = None ] && ! grep -q "medium" "$TMP/err1" && [ "$(wc -l < "$TMP/err1" | tr -d " ")" = 1 ]'
check "AC-3 lean change: only the Tasks section (with its subheadings)" \
  '[ "$(q "[(t[\"ref\"], t[\"status\"]) for t in c[\"102-lean-api\"][\"tasks\"]]")" = "[('"'"'T1'"'"', '"'"'todo'"'"'), ('"'"'T2'"'"', '"'"'done'"'"'), ('"'"'T3'"'"', '"'"'in_progress'"'"')]" ]'

# set_marker (writer for T3): fence-aware, exactly one line changes, unknown ref raises
LIB="$HERE/../lib"
python3 -B - "$LIB" "$SC/changes/101-contract-link/tasks.md" > "$TMP/out" 2>&1 <<'PY'
import sys
sys.path.insert(0, sys.argv[1])
import pm_tasks
src = open(sys.argv[2], encoding="utf-8").read()
try:
    pm_tasks.set_marker(src, "T9", "done")
    raise SystemExit("fenced T9 was found")
except KeyError:
    pass
new = pm_tasks.set_marker(src, "T3", "done")
a, b = src.split("\n"), new.split("\n")
diff = [i for i in range(len(a)) if a[i] != b[i]]
assert len(a) == len(b) and len(diff) == 1, diff
assert b[diff[0]] == "- [x] `T3`: Copy review", b[diff[0]]
assert pm_tasks.set_marker(src, "T1", "in_progress").count("- [~] `T1`") == 1
print("ok")
PY
check "set_marker changes one line, skips fences, raises on unknown ref" '[ "$(tail -1 "$TMP/out")" = ok ]'
rm -f "$TMP/out"

# measured agent minutes (PSA change 128): closed task spans of timeline.jsonl, retries added, only when measured
printf '%s\n' '{"ev":"start","span":"T1","kind":"task","ts":1000}' '{"ev":"stop","span":"T1","ts":1900}' \
  '{"ev":"start","span":"T1","kind":"task","attempt":"2","ts":2000}' '{"ev":"stop","span":"T1","ts":2330}' \
  '{"ev":"start","span":"plan","kind":"phase","ts":1}' '{"ev":"stop","span":"plan","ts":999}' \
  '{"ev":"start","span":"T2","kind":"task","ts":3000}' 'not json' > "$SC/changes/101-contract-link/timeline.jsonl"
pm export "$SC" >/dev/null 2>&1
check "measured agent minutes: T1 is 20.5 (two attempts), an open span and other changes carry no field" \
  '[ "$(q "[t.get(\"agentMinutesActual\") for t in c[\"101-contract-link\"][\"tasks\"][:2]] + [sum(\"agentMinutesActual\" in t for t in c[\"102-lean-api\"][\"tasks\"])]")" = "[20.5, None, 0]" ]'

pm export "$TMP/nope" >/dev/null 2>&1; r=$?
check "export on a missing dir exits 2" '[ "$r" = 2 ]'

echo "PASS $PASS / FAIL $FAIL"
[ "$FAIL" = 0 ] || exit 1
