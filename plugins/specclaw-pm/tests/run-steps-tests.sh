#!/usr/bin/env bash
# run-steps-tests.sh — specclaw-pm human steps (change 069, FR-25..FR-30). Offline, plain bash + python3.
#
# A scratch .specclaw/ with a decoy block above pm: (holding profiles: and tick: keys) to prove the
# steps config reader is block-scoped, and a pm.steps block with a custom profile and a role override.
set -u

BIN="$(cd "$(dirname "$0")/.." && pwd)/bin/specclaw-pm"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
PASS=0
FAIL=0
check() {
  if eval "$2"; then echo "PASS: $1"; PASS=$((PASS + 1))
  else echo "FAIL: $1"; FAIL=$((FAIL + 1)); [ -f "$TMP/out" ] && cat "$TMP/out"; fi
}
pm() { python3 "$BIN" "$@"; }

mkdir -p "$TMP/repo" && cd "$TMP/repo" || exit 2
SC=.specclaw
mkdir -p "$SC/changes/101-bounded" "$SC/changes/archive/102-arch" "$SC/changes/103-nosize"
echo '{"size": "bounded", "status": "building"}' > "$SC/changes/101-bounded/state.json"
echo '{"size": "architectural"}' > "$SC/changes/archive/102-arch/state.json"
cat > "$SC/config.yaml" <<'EOF'
# fixture
build:
  steps:
    tick: owner
    roles:
      qa: "@decoy"
    profiles:
      bounded: [qa]
pm:
  billable_default: yes
  steps:
    tick: any        # any | owner | listed
    allowed: []
    roles:
      qa: "@qa-lead"   # override
    profiles:
      lean-api: [planning, contract-check, qa]
review:
  profiles:
    bounded: [debugging]
EOF
SF="$SC/steps/101-bounded.md"
others() {  # lines of file $1 except line number $2
  awk -v n="$2" 'NR != n' "$1"
}

# --- T9: init, add, skip, set, show (AC-17, AC-18 minus log) ------------------

# AC-17 init on a bounded change writes the bounded profile with default roles (qa from config)
out="$(pm steps init "$SC" 101-bounded)"; r=$?
cat > "$TMP/want" <<'EOF'
# Steps: 101-bounded

**Profile:** bounded

- [ ] `H1` requirements-gathering · @ba · Estimate: — · Actual: 0h
- [ ] `H2` planning · @pm · Estimate: — · Actual: 0h · auto: tasks done
- [ ] `H3` peer-review · @dev · Estimate: — · Actual: 0h · auto: pr
- [ ] `H4` qa · @qa-lead · Estimate: — · Actual: 0h
- [ ] `H5` deployment · @devops · Estimate: — · Actual: 0h

## Log
EOF
diff "$TMP/want" "$SF" > "$TMP/out" 2>&1
check "AC-17 init bounded change writes bounded profile, default roles, qa @qa-lead, auto tags" \
  '[ "$r" = 0 ] && [ "$out" = "$SF" ] && diff -q "$TMP/want" "$SF" >/dev/null'
rm -f "$TMP/out"

# AC-17 refusals: existing file, unknown profile, missing change — each exit 2, nothing written
cp "$SF" "$TMP/before"
pm steps init "$SC" 101-bounded 2>/dev/null; r1=$?
pm steps init "$SC" 103-nosize --profile nope 2>/dev/null; r2=$?
pm steps init "$SC" 999-missing 2>/dev/null; r3=$?
check "AC-17 existing file, unknown profile, missing change each exit 2; nothing written" \
  '[ "$r1" = 2 ] && [ "$r2" = 2 ] && [ "$r3" = 2 ] && cmp -s "$TMP/before" "$SF" && [ ! -e "$SC/steps/103-nosize.md" ] && [ ! -e "$SC/steps/999-missing.md" ]'

# AC-17 custom config profile with a non-catalogue step (owner —, no auto suffix)
pm steps init "$SC" 103-nosize --profile lean-api >/dev/null; r=$?
L="$SC/steps/103-nosize.md"
check "AC-17 --profile lean-api works; contract-check has owner — and no auto" \
  '[ "$r" = 0 ] && grep -qx "\*\*Profile:\*\* lean-api" "$L" && grep -qxF -- "- [ ] \`H2\` contract-check · — · Estimate: — · Actual: 0h" "$L" && grep -qxF -- "- [ ] \`H1\` planning · @pm · Estimate: — · Actual: 0h · auto: tasks done" "$L" && [ "$(grep -c "^- \[" "$L")" = 3 ]'

# FR-27 default profile: archived change with recorded size; no size falls back to architectural
pm steps init "$SC" 102-arch >/dev/null; r=$?
A="$SC/steps/102-arch.md"
check "FR-27 archived change gets architectural profile (12 steps) from its size" \
  '[ "$r" = 0 ] && grep -qx "\*\*Profile:\*\* architectural" "$A" && [ "$(grep -c "^- \[" "$A")" = 12 ] && [ "$(tail -n 1 "$A")" = "## Log" ]'

# AC-18 add appends H6 after H5; the other lines are unchanged
cp "$SF" "$TMP/before"
h="$(pm steps add "$SC" 101-bounded smoke-test --owner @sam --estimate 90m)"; r=$?
check "AC-18 add appends H6 with owner and estimate, existing lines unchanged" \
  '[ "$r" = 0 ] && [ "$h" = H6 ] && [ "$(sed -n 10p "$SF")" = "- [ ] \`H6\` smoke-test · @sam · Estimate: 1.5h · Actual: 0h" ] && [ "$(others "$SF" 10)" = "$(cat "$TMP/before")" ]'
pm steps add "$SC" 101-bounded documentation >/dev/null
check "AC-18 add of a catalogue step takes its default role" \
  'grep -qxF -- "- [ ] \`H7\` documentation · @dev · Estimate: — · Actual: 0h" "$SF"'
cp "$SF" "$TMP/before"
pm steps add "$SC" 101-bounded "Bad Name" 2>/dev/null; r1=$?
pm steps add "$SC" 101-bounded qa --estimate lots 2>/dev/null; r2=$?
pm steps add "$SC" 999-missing qa 2>/dev/null; r3=$?
check "AC-18 add with bad name, bad estimate, unknown change exit 2; file byte-identical" \
  '[ "$r1" = 2 ] && [ "$r2" = 2 ] && [ "$r3" = 2 ] && cmp -s "$TMP/before" "$SF"'

# AC-18 skip requires a reason; it marks [-] and changes only the target line
pm steps skip "$SC" 101-bounded H5 2>/dev/null; r1=$?
pm steps skip "$SC" 101-bounded H5 "  " 2>/dev/null; r2=$?
check "AC-18 skip without a reason exits 2, file byte-identical" \
  '[ "$r1" = 2 ] && [ "$r2" = 2 ] && cmp -s "$TMP/before" "$SF"'
pm steps skip "$SC" 101-bounded H5 "library, nothing to deploy"; r=$?
check "AC-18 skip marks H5 [-] with the reason, other lines unchanged" \
  '[ "$r" = 0 ] && [ "$(sed -n 9p "$SF")" = "- [-] \`H5\` deployment · @devops · Estimate: — · Actual: 0h · skipped: library, nothing to deploy" ] && [ "$(others "$SF" 9)" = "$(others "$TMP/before" 9)" ]'

# AC-18 set owner / estimate / status each change only the target line
cp "$SF" "$TMP/before"
pm steps set "$SC" 101-bounded H1 owner @ana; r1=$?
pm steps set "$SC" 101-bounded H1 estimate "3 h"; r2=$?
pm steps tick "$SC" 101-bounded H1 --who @ana; r3=$?
check "AC-18 set owner, estimate (then tick) rewrite only H1" \
  '[ "$r1$r2$r3" = 000 ] && [ "$(sed -n 5p "$SF")" = "- [x] \`H1\` requirements-gathering · @ana · Estimate: 3h · Actual: 0h · by: @ana" ] && [ "$(others "$SF" 5)" = "$(others "$TMP/before" 5)" ]'
pm steps start "$SC" 101-bounded H2 --who @pm
pm steps block "$SC" 101-bounded H3 --who @dev
check "AC-18 status markers: doing [~], blocked [!], auto tag kept" \
  'grep -qxF -- "- [~] \`H2\` planning · @pm · Estimate: — · Actual: 0h · auto: tasks done · by: @pm" "$SF" && grep -q "^- \[!\] \`H3\` peer-review .* · auto: pr · by: @dev$" "$SF"'

# AC-18 invalid set → exit 2 and byte-identical
cp "$SF" "$TMP/before"
ok=1
for args in "H1 status finished" "H1 status skipped" "H1 status done" "H2 status doing" "H1 status blocked" "H1 status todo""H1 estimate soon" "H1 owner bob" "H1 colour red" \
            "H99 owner @x" "X1 owner @x"; do
  # shellcheck disable=SC2086
  pm steps set "$SC" 101-bounded $args 2>/dev/null; [ $? = 2 ] || { ok=0; echo "  not 2: $args"; }
done
pm steps set "$SC" 999-missing H1 owner @x 2>/dev/null; [ $? = 2 ] || ok=0
check "AC-18 invalid set values exit 2 and leave the file byte-identical" '[ "$ok" = 1 ] && cmp -s "$TMP/before" "$SF"'

# AC-18 show prints the checklist then done/total, skipped excluded from total
pm steps show "$SC" 101-bounded > "$TMP/show"; r=$?
check "AC-18 show prints 7 step lines then 1/6 done (H5 skipped excluded)" \
  '[ "$r" = 0 ] && [ "$(grep -c "^- \[" "$TMP/show")" = 7 ] && [ "$(tail -n 1 "$TMP/show")" = "1/6 done" ]'
pm steps show "$SC" 999-missing 2>/dev/null; r=$?
check "show of a change with no steps file exits 2" '[ "$r" = 2 ]'


# --- T10: start, block, tick, log (AC-18, FR-28), who-may-tick (AC-19), sync (AC-20) ---
cp "$SC/config.yaml" "$TMP/cfg0"
LIB="$(cd "$(dirname "$BIN")/../lib" && pwd)"

# start / block / tick set the marker, append by: after auto:, and change only the target line
cp "$SF" "$TMP/before"
pm steps tick "$SC" 101-bounded H2 --who @pm; r=$?
check "AC-18 tick marks H2 [x], by: @pm after auto:, other lines unchanged" \
  '[ "$r" = 0 ] && [ "$(sed -n 6p "$SF")" = "- [x] \`H2\` planning · @pm · Estimate: — · Actual: 0h · auto: tasks done · by: @pm" ] && [ "$(others "$SF" 6)" = "$(others "$TMP/before" 6)" ]'
cp "$SF" "$TMP/before"
pm steps start "$SC" 101-bounded H6 --who @sam; r1=$?
pm steps block "$SC" 101-bounded H7 --who @dev; r2=$?
check "AC-18 start marks [~] and block marks [!], each with by:" \
  '[ "$r1$r2" = 00 ] && [ "$(sed -n 10p "$SF")" = "- [~] \`H6\` smoke-test · @sam · Estimate: 1.5h · Actual: 0h · by: @sam" ] && [ "$(sed -n 11p "$SF")" = "- [!] \`H7\` documentation · @dev · Estimate: — · Actual: 0h · by: @dev" ] && [ "$(others "$SF" 10 | awk "NR != 10")" = "$(others "$TMP/before" 10 | awk "NR != 10")" ]'
cp "$SF" "$TMP/before"
pm steps tick "$SC" 101-bounded H5 --who @devops 2>/dev/null; r1=$?
pm steps tick "$SC" 101-bounded H4 2>/dev/null; r2=$?
pm steps start "$SC" 101-bounded H4 --who bob 2>/dev/null; r3=$?
pm steps block "$SC" 101-bounded H99 --who @x 2>/dev/null; r4=$?
check "AC-18 tick of a skipped step, missing --who, bad --who, unknown step exit 2; byte-identical" \
  '[ "$r1$r2$r3$r4" = 2222 ] && cmp -s "$TMP/before" "$SF"'

# AC-18 log: three logs on H1 sum into Actual; logs on another step do not count
pm steps log "$SC" 101-bounded H1 1h "kick-off" --who @ana --date 2026-12-01; r1=$?
pm steps log "$SC" 101-bounded H1 30m "follow-up" --who @ana --date 2026-12-02; r2=$?
pm steps log "$SC" 101-bounded H1 "1.5 h" "review notes" --who @ana --date 2026-12-03; r3=$?
pm steps log "$SC" 101-bounded H6 2h "smoke run" --who @sam --date 2026-12-03; r4=$?
check "AC-18 three logs on H1 (1h, 30m, 1.5 h) make Actual 3h; H6 log is 2h on its own" \
  '[ "$r1$r2$r3$r4" = 0000 ] && [ "$(sed -n 5p "$SF")" = "- [x] \`H1\` requirements-gathering · @ana · Estimate: 3h · Actual: 3h · by: @ana" ] && grep -q "^- \[~\] \`H6\` smoke-test · @sam · Estimate: 1.5h · Actual: 2h · by: @sam$" "$SF"'
check "AC-18 log lines appended under ## Log in the FR-28 shape" \
  '[ "$(sed -n "/^## Log$/,\$p" "$SF" | grep -c "^- ")" = 4 ] && grep -qxF -- "- 2026-12-03 · @ana · 1.5h · H1 review notes" "$SF" && grep -qxF -- "- 2026-12-02 · @ana · 0.5h · H1 follow-up" "$SF" && [ "$(tail -n 1 "$SF")" = "- 2026-12-03 · @sam · 2h · H6 smoke run" ]'
pm steps show "$SC" 101-bounded > "$TMP/show"
check "show still ends with done/total (H1, H2 done of 6)" '[ "$(tail -n 1 "$TMP/show")" = "2/6 done" ]'
cp "$SF" "$TMP/before"
ok=1
for h in lots 0h -1h "2 days" ""; do
  pm steps log "$SC" 101-bounded H1 "$h" "x" --who @ana --date 2026-12-04 2>/dev/null; [ $? = 2 ] || { ok=0; echo "  not 2: hours '$h'"; }
done
for d in 2026-13-01 yesterday 2026-2-1; do
  pm steps log "$SC" 101-bounded H1 1h "x" --who @ana --date "$d" 2>/dev/null; [ $? = 2 ] || { ok=0; echo "  not 2: date $d"; }
done
pm steps log "$SC" 101-bounded H1 1h "x" 2>/dev/null; [ $? = 2 ] || ok=0
check "AC-18 log with bad hours, bad date or no --who exits 2; file byte-identical" \
  '[ "$ok" = 1 ] && cmp -s "$TMP/before" "$SF"'

# AC-19 who may tick: owner / listed / any (separate config fixtures)
steps_cfg() {  # $1 tick rule, $2 allowed value
  cat > "$SC/config.yaml" <<EOF
pm:
  steps:
    tick: $1
    allowed: $2
    roles:
      qa: "@qa-lead"
EOF
}
steps_cfg owner '[]'
cp "$SF" "$TMP/before"
pm steps tick "$SC" 101-bounded H4 --who @bob 2>"$TMP/err"; r1=$?
pm steps log "$SC" 101-bounded H4 1h "x" --who @bob --date 2026-12-04 2>/dev/null; r2=$?
pm steps start "$SC" 101-bounded H4 --who @bob 2>/dev/null; r3=$?
check "AC-19 tick: owner — another --who exits 1 naming the rule; tick/log/start byte-identical" \
  '[ "$r1$r2$r3" = 111 ] && grep -q "pm.steps.tick is owner: H4 belongs to @qa-lead" "$TMP/err" && cmp -s "$TMP/before" "$SF"'
# review fix 2: set status may only reset to todo, through the same who-may-tick rule
cp "$SF" "$TMP/before"
pm steps set "$SC" 101-bounded H1 status todo --who @bob 2>"$TMP/err"; r1=$?
pm steps set "$SC" 101-bounded H4 status done --who @qa-lead 2>"$TMP/err2"; r2=$?
check "fix-2 set status todo by a non-owner under tick: owner exits 1; set status done exits 2 naming tick; byte-identical" \
  '[ "$r1$r2" = 12 ] && grep -q "pm.steps.tick is owner" "$TMP/err" && grep -q "steps tick" "$TMP/err2" && cmp -s "$TMP/before" "$SF"'
pm steps tick "$SC" 101-bounded H4 --who @qa-lead; r1=$?
pm steps tick "$SC" 103-nosize H2 --who @anyone; r2=$?
check "AC-19 tick: owner — the owner succeeds; a step with owner — accepts anyone" \
  '[ "$r1$r2" = 00 ] && grep -q "^- \[x\] \`H4\` qa · @qa-lead .* · by: @qa-lead$" "$SF" && grep -q "^- \[x\] \`H2\` contract-check · — .* · by: @anyone$" "$SC/steps/103-nosize.md"'
steps_cfg listed '["@lead"]'
cp "$SF" "$TMP/before"
pm steps start "$SC" 101-bounded H3 --who @random 2>"$TMP/err"; r1=$?
check "AC-19 tick: listed — a handle not listed and not owner exits 1, byte-identical" \
  '[ "$r1" = 1 ] && grep -q "pm.steps.tick is listed" "$TMP/err" && cmp -s "$TMP/before" "$SF"'
pm steps start "$SC" 101-bounded H3 --who @lead; r1=$?
pm steps tick "$SC" 101-bounded H7 --who @dev; r2=$?
check "AC-19 tick: listed — @lead (allowed) and the owner succeed" \
  '[ "$r1$r2" = 00 ] && grep -q "^- \[~\] \`H3\` peer-review .* · by: @lead$" "$SF" && grep -q "^- \[x\] \`H7\` documentation .* · by: @dev$" "$SF"'
steps_cfg any '[]'
pm steps block "$SC" 101-bounded H6 --who @random; r1=$?
pm steps log "$SC" 101-bounded H4 15m "x" --who @someone-else --date 2026-12-04; r2=$?
check "AC-19 tick: any — everyone succeeds" '[ "$r1$r2" = 00 ] && grep -q "^- \[!\] \`H6\` smoke-test .* · by: @random$" "$SF"'

# shipped template block parses: roles {} and allowed [] are empty
cat > "$SC/config.yaml" <<'EOF'
pm:
  steps:
    tick: any
    allowed: []
    roles: {}
    profiles:
      spike: [requirements-gathering, code-review]
EOF
got="$(python3 -B - "$LIB" "$SC" <<'PY'
import sys
sys.path.insert(0, sys.argv[1])
import pm_steps
c = pm_steps.read_steps_config(sys.argv[2])
print(c["tick"], c["allowed"], c["roles"], c["profiles"])
PY
)"
check "shipped template pm.steps block parses (allowed [] and roles {} empty)" \
  '[ "$got" = "any [] {} {'"'"'spike'"'"': ['"'"'requirements-gathering'"'"', '"'"'code-review'"'"']}" ]'
cp "$TMP/cfg0" "$SC/config.yaml"

# AC-20 sync: tasks done → planning, verify passed → code-review, pr raised/merged → peer-review
mkdir -p "$SC/changes/104-sync"
ST="$SC/changes/104-sync/state.json"
pm steps init "$SC" 104-sync --profile architectural >/dev/null
Y="$SC/steps/104-sync.md"   # H3 planning, H5 peer-review, H6 code-review
cp "$Y" "$TMP/before"
out="$(pm steps sync "$SC" 104-sync)"; r=$?
check "AC-20 missing state.json: nothing to sync, byte-identical" \
  '[ "$r" = 0 ] && [ "$out" = "nothing to sync" ] && cmp -s "$TMP/before" "$Y"'
echo '{"phase":"tasks","phases":{"proposal":{"status":"approved"},"tasks":{"status":"done"}}}' > "$ST"
out="$(pm steps sync "$SC" 104-sync)"; r=$?
check "AC-20 tasks done ticks planning (H3) only" \
  '[ "$r" = 0 ] && [ "$out" = "synced: H3 → done" ] && grep -qxF -- "- [x] \`H3\` planning · @pm · Estimate: — · Actual: 0h · auto: tasks done" "$Y" && [ "$(others "$Y" 7)" = "$(others "$TMP/before" 7)" ]'
echo '{"phase":"verify","phases":{"tasks":{"status":"done"},"build":{"status":"done"},"verify":{"status":"passed","verdict":"PASS"}}}' > "$ST"
out="$(pm steps sync "$SC" 104-sync)"
check "AC-20 verify passed ticks code-review (H6)" \
  '[ "$out" = "synced: H6 → done" ] && grep -q "^- \[x\] \`H6\` code-review .* · auto: verify passed$" "$Y"'
out="$(pm steps sync "$SC" 104-sync)"
check "AC-20 a second sync on the same state is a no-op" '[ "$out" = "nothing to sync" ]'
echo '{"phase":"pr","phases":{"tasks":{"status":"done"},"verify":{"status":"passed"},"pr":{"status":"raised"}}}' > "$ST"
out="$(pm steps sync "$SC" 104-sync)"
check "AC-20 pr raised moves peer-review (H5) to doing" \
  '[ "$out" = "synced: H5 → doing" ] && grep -q "^- \[~\] \`H5\` peer-review .* · auto: pr$" "$Y"'
echo '{"phase":"pr","phases":{"tasks":{"status":"done"},"verify":{"status":"passed"},"pr":{"status":"merged"}}}' > "$ST"
out="$(pm steps sync "$SC" 104-sync)"
check "AC-20 pr merged moves peer-review (H5) to done" \
  '[ "$out" = "synced: H5 → done" ] && grep -q "^- \[x\] \`H5\` peer-review .* · auto: pr$" "$Y"'
cp "$Y" "$TMP/before"
echo '{"phase":"tasks","phases":{"tasks":{"status":"in_progress"}}}' > "$ST"
out="$(pm steps sync "$SC" 104-sync)"
check "AC-20 state back at an earlier phase never un-ticks (byte-identical)" \
  '[ "$out" = "nothing to sync" ] && cmp -s "$TMP/before" "$Y"'

# AC-20 a person-set step (by:) and a blocked step are left alone; archived ticks the rest
mkdir -p "$SC/changes/105-manual"
pm steps init "$SC" 105-manual --profile bounded >/dev/null
M="$SC/steps/105-manual.md"   # H2 planning, H3 peer-review
pm steps start "$SC" 105-manual H2 --who @pm
echo '{"phase":"archived","phases":{"tasks":{"status":"done"},"pr":{"status":"raised"},"archived":{"status":"done"}}}' > "$SC/changes/105-manual/state.json"
pm steps block "$SC" 105-manual H3 --who @dev
cp "$M" "$TMP/before"
out="$(pm steps sync "$SC" 105-manual)"
check "AC-20 manual [~] with by: and a blocked step stay unchanged after sync" \
  '[ "$out" = "nothing to sync" ] && cmp -s "$TMP/before" "$M" && grep -qxF -- "- [~] \`H2\` planning · @pm · Estimate: — · Actual: 0h · auto: tasks done · by: @pm" "$M"'
pm steps set "$SC" 105-manual H3 status todo --who @dev
sed -i 's/ · by: @dev$//' "$M"
out="$(pm steps sync "$SC" 105-manual)"
check "AC-20 archived change: peer-review without by: goes to done" \
  '[ "$out" = "synced: H3 → done" ] && grep -q "^- \[x\] \`H3\` peer-review .* · auto: pr$" "$M"'
got="$(python3 -B - "$LIB" "$SC" <<'PY'
import sys
sys.path.insert(0, sys.argv[1])
import pm_steps
print(pm_steps.sync(sys.argv[2], "105-manual"), pm_steps.sync(sys.argv[2], "999-missing"))
PY
)"
check "sync() function returns False when nothing changed or no steps file" '[ "$got" = "False False" ]'
pm steps sync "$SC" 999-missing 2>/dev/null; r=$?
check "steps sync of a change with no steps file exits 2" '[ "$r" = 2 ]'

# --- T11: board shows human steps, ask skips changes with steps (AC-21) ------------

mkdir -p "$TMP/brepo" && cd "$TMP/brepo" || exit 2
git init -q -b main . 2>/dev/null || { git init -q . && git checkout -q -b main; }
B=.specclaw
mkdir -p "$B/changes/201-steps" "$B/changes/202-plain"
printf 'pm:\n  steps:\n    tick: any\n' > "$B/config.yaml"
echo '{"phase":"tasks","phases":{"tasks":{"status":"done"}}}' > "$B/changes/201-steps/state.json"
echo '{"phase":"tasks","phases":{"tasks":{"status":"done"}}}' > "$B/changes/202-plain/state.json"
pm steps init "$B" 201-steps --profile bounded >/dev/null
pm steps log "$B" 201-steps H1 2h "gather" --who @ba --date 2026-12-01 >/dev/null
pm steps log "$B" 201-steps H2 1h "plan" --who @pm --date 2026-12-01 >/dev/null
nsteps="$(grep -c '^- \[.\] `H' "$B/steps/201-steps.md")"
pm board "$B" --json > "$TMP/board.json"; r=$?
got="$(python3 -B - "$TMP/board.json" "$nsteps" <<'PY'
import json, sys
d = json.load(open(sys.argv[1], encoding="utf-8"))
rows = {r["id"]: r for r in d["unplanned"]}
a, b = rows["201-steps"], rows["202-plain"]
h = a["human"]
ok = (h["done"] >= 1 and h["total"] == int(sys.argv[2]) and len(a["steps"]) == int(sys.argv[2])
      and a["actualHours"] == 3 and a["steps"][0]["id"] == "H1" and a["steps"][0]["actualHours"] == 2
      and all(s["status"] in ("todo", "doing", "blocked", "done", "skipped") for s in a["steps"])
      and any(s["step"] == "planning" and s["status"] == "done" for s in a["steps"])
      and b["human"] is None and b["steps"] == [] and b["actualHours"] is None)
print("ok" if ok else json.dumps([a, b]))
PY
)"
check "AC-21 board --json: human counts after sync, steps list, actual 3h; plain change null/[]/null" \
  '[ "$r" = 0 ] && [ "$got" = ok ]'
hd="$(python3 -B -c 'import json,sys; h=[r for r in json.load(open(sys.argv[1],encoding="utf-8"))["unplanned"] if r["id"]=="201-steps"][0]["human"]; print("%d/%d" % (h["done"], h["total"]))' "$TMP/board.json")"
pm board "$B" >/dev/null; r=$?
check "AC-21 BOARD.md has the Human column with n/m and —" \
  '[ "$r" = 0 ] && grep -qx "| Id | Kind | Title | Owner | Column | Human | Est | Actual | Billable |" "$B/BOARD.md" \
   && grep -q "^| 201-steps | change | .* | $hd | — | 3h | — |$" "$B/BOARD.md" \
   && grep -q "^| 202-plain | change | .* | To do | — | — | — | — |$" "$B/BOARD.md"'
s1="$(pm ask "$B" 201-steps)"; s2="$(pm ask "$B" 202-plain)"
check "AC-21 ask prints skip for a change with steps, ask for one without" '[ "$s1" = skip ] && [ "$s2" = ask ]'

# --- review fixes ---------------------------------------------------------------

# fix 3 (FR-16): board --json writes no file, yet shows auto moves; markdown board persists them
mkdir -p "$B/changes/203-auto"
pm steps init "$B" 203-auto --profile bounded >/dev/null
echo '{"phase":"tasks","phases":{"tasks":{"status":"done"}}}' > "$B/changes/203-auto/state.json"
A3="$B/steps/203-auto.md"
cp "$A3" "$TMP/before"
pm board "$B" --json > "$TMP/board.json"; r1=$?
same=1; cmp -s "$TMP/before" "$A3" && same=0
jd="$(python3 -B -c 'import json,sys; r=[r for g in [json.load(open(sys.argv[1],encoding="utf-8"))] for r in g["unplanned"] if r["id"]=="203-auto"][0]; print([s["status"] for s in r["steps"] if s["step"]=="planning"][0])' "$TMP/board.json")"
pm board "$B" >/dev/null; r2=$?
check "fix-3 board --json leaves the steps file byte-identical but shows planning done; board (markdown) saves it" \
  '[ "$r1$r2$same" = 000 ] && [ "$jd" = done ] && grep -q "^- \[x\] \`H2\` planning .* · auto: tasks done$" "$A3"'

# fix 9 (FR-30): a closed (not raised) PR moves nothing on the pr rule
mkdir -p "$B/changes/204-prclosed"
pm steps init "$B" 204-prclosed --profile bounded >/dev/null
echo '{"phase":"pr","phases":{"pr":{"status":"closed"}}}' > "$B/changes/204-prclosed/state.json"
out="$(pm steps sync "$B" 204-prclosed)"
check "fix-9 pr status closed leaves peer-review (auto: pr) at todo" \
  '[ "$out" = "synced: H2 → done" ] && grep -q "^- \[ \] \`H3\` peer-review .* · auto: pr$" "$B/steps/204-prclosed.md"'

echo "PASS $PASS / FAIL $FAIL"
[ "$FAIL" = 0 ] || exit 1
