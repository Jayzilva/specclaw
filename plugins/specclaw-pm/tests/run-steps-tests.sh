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
pm steps set "$SC" 101-bounded H1 status done; r3=$?
check "AC-18 set owner, estimate, status rewrite only H1" \
  '[ "$r1$r2$r3" = 000 ] && [ "$(sed -n 5p "$SF")" = "- [x] \`H1\` requirements-gathering · @ana · Estimate: 3h · Actual: 0h" ] && [ "$(others "$SF" 5)" = "$(others "$TMP/before" 5)" ]'
pm steps set "$SC" 101-bounded H2 status doing
pm steps set "$SC" 101-bounded H3 status blocked
check "AC-18 status markers: doing [~], blocked [!], auto tag kept" \
  'grep -qxF -- "- [~] \`H2\` planning · @pm · Estimate: — · Actual: 0h · auto: tasks done" "$SF" && grep -q "^- \[!\] \`H3\` peer-review .* · auto: pr$" "$SF"'

# AC-18 invalid set → exit 2 and byte-identical
cp "$SF" "$TMP/before"
ok=1
for args in "H1 status finished" "H1 status skipped" "H1 estimate soon" "H1 owner bob" "H1 colour red" \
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

# --- T10/T11 tests are appended below ---

echo "PASS $PASS / FAIL $FAIL"
[ "$FAIL" = 0 ] || exit 1
