#!/usr/bin/env bash
# run-pm-tests.sh — specclaw-pm, the planning layer (change 069). Offline, plain bash + git + python3.
#
# A scratch repo with a .specclaw/config.yaml whose pm: block sets billable defaults, plus a decoy
# block above it to prove the config reader is block-scoped.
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

cd "$TMP" && git init -q repo && cd repo || exit 2
mkdir -p .specclaw/changes/001-x
SC=.specclaw
cat > "$SC/config.yaml" <<'EOF'
# fixture
build:
  billable: no
  mode: capacity
  meetings:
    mode: capacity
pm:
  billable_default: yes   # fallback
  billable:
    kt: no
    meeting: "no"
  meetings:
    mode: series
review:
  billable_default: no
EOF
item_md() { echo "$SC/items/$1/item.md"; }

# --- T1: items foundation (AC-1 .. AC-5) -------------------------------------

# AC-1 next: I-001 on empty, I-003 after two items, changes/ ignored and untouched
n0="$(pm next "$SC")"
a="$(pm item new "$SC" spike "First spike")"
b="$(pm item new "$SC" other "Second thing!")"
n2="$(pm next "$SC")"
check "AC-1 next gives I-001, then I-003; changes/ ignored and untouched" \
  '[ "$n0" = I-001 ] && [ "$n2" = I-003 ] && [ "$a" = I-001-spike-first-spike ] && [ "$b" = I-002-other-second-thing ] && [ "$(ls $SC/changes)" = 001-x ] && [ -z "$(ls -A $SC/changes/001-x)" ]'

# AC-2 seven types write their template headings and the header; unknown type exits 2
ok=1
for spec in "spike:## Decision" "kt:Signed off:" "meeting:## Actions" "release-plan:Approved:" \
            "customer-release:Client accepted:" "support:## Resolution" "other:## Outcome"; do
  t="${spec%%:*}"; h="${spec#*:}"
  d="$(pm item new "$SC" "$t" "Type $t")" || ok=0
  f="$(item_md "$d")"
  grep -qx "# Item: Type $t" "$f" && grep -qx "\*\*Type:\*\* $t" "$f" && grep -qx "\*\*Status:\*\* todo" "$f" \
    && grep -qx "\*\*Client visible:\*\* no" "$f" && grep -qx "Estimate: — · Actual: 0h" "$f" \
    && grep -qF "$h" "$f" && [ "$(tail -n 1 "$f")" = "## Log" ] || { ok=0; echo "  bad $t"; }
done
pm item new "$SC" bogus "Nope" > "$TMP/out" 2>&1; rc=$?
check "AC-2 seven types get headings and header; unknown type exits 2 and lists types" \
  '[ "$ok" = 1 ] && [ "$rc" = 2 ] && grep -q "customer-release" "$TMP/out"'

# AC-3 billable defaults from the pm: block only; flag wins; config edits never touch items
kt="$(pm item new "$SC" kt "Handover")"
mt="$(pm item new "$SC" meeting "Weekly sync")"
sp="$(pm item new "$SC" spike "Try it")"
kt2="$(pm item new "$SC" kt "Paid handover" --billable yes)"
before="$(cat "$(item_md "$kt")")"
sed -i 's/^    kt: no/    kt: yes/' "$SC/config.yaml"
after="$(cat "$(item_md "$kt")")"
check "AC-3 kt/meeting Billable no, spike yes, --billable wins, meeting mode series, config edit leaves item" \
  'grep -qx "\*\*Billable:\*\* no" "$(item_md "$kt")" && grep -qx "\*\*Billable:\*\* no" "$(item_md "$mt")" \
   && grep -qx "\*\*Billable:\*\* yes" "$(item_md "$sp")" && grep -qx "\*\*Billable:\*\* yes" "$(item_md "$kt2")" \
   && grep -qx "\*\*Mode:\*\* series" "$(item_md "$mt")" && ! grep -q "Mode:" "$(item_md "$kt")" \
   && [ "$before" = "$after" ]'

# AC-4 bad status / date / hours exit 2 and leave the file byte-identical
f="$(item_md "$sp")"; cp "$f" "$TMP/orig"
pm item set "$SC" "${sp:0:5}" status nope > "$TMP/out" 2>&1; r1=$?
pm item set "$SC" "$sp" due 2026-02-30 > "$TMP/out" 2>&1; r2=$?
pm item set "$SC" "${sp:0:5}" estimate 3x > "$TMP/out" 2>&1; r3=$?
pm item set "$SC" "${sp:0:5}" billable maybe > "$TMP/out" 2>&1; r4=$?
cmp -s "$f" "$TMP/orig"; same=$?
pm item set "$SC" "${sp:0:5}" due 2026-03-01 && pm item set "$SC" "${sp:0:5}" estimate 90m; r5=$?
check "AC-4 bad status/date/hours exit 2, file byte-identical; good set works" \
  '[ "$r1" = 2 ] && [ "$r2" = 2 ] && [ "$r3" = 2 ] && [ "$r4" = 2 ] && [ "$same" = 0 ] \
   && [ "$r5" = 0 ] && grep -qx "\*\*Due:\*\* 2026-03-01" "$f" && grep -qx "Estimate: 1.5h · Actual: 0h" "$f"'

# AC-5 three log calls sum to Actual: 3h
pm item log "$SC" "$kt" 1h "session 1" --who @dev-a --date 2026-12-08 \
  && pm item log "$SC" "${kt:0:5}" 30m "notes" --date 2026-12-09 \
  && pm item log "$SC" "${kt:0:5}" "1.5 h" "session 2" --who @dev-a; rc=$?
f="$(item_md "$kt")"
check "AC-5 log 1h, 30m, 1.5 h: three lines, Actual: 3h" \
  '[ "$rc" = 0 ] && [ "$(grep -c "^- [0-9-]* · @[a-z-]* · [0-9.]*h · " "$f")" = 3 ] \
   && grep -qx "Estimate: — · Actual: 3h" "$f" && grep -qx "\- 2026-12-09 · @unknown · 0.5h · notes" "$f"'

# Missing field: set inserts it at the canonical position
sed -i '/^\*\*Owner:\*\*/d' "$f"
pm item set "$SC" "${kt:0:5}" owner @dev-b
check "set re-inserts a missing field in canonical position" \
  '[ "$(grep -A1 "^\*\*Release:\*\*" "$f" | tail -n 1)" = "**Owner:** @dev-b" ]'

# Meeting capacity mode needs --capacity; mode on non-meeting is rejected
pm item new "$SC" meeting "Standup" --mode capacity > "$TMP/out" 2>&1; r1=$?
c="$(pm item new "$SC" meeting "Standup" --mode capacity --capacity 10%)"; r2=$?
pm item new "$SC" spike "X" --mode series > "$TMP/out" 2>&1; r3=$?
check "meeting capacity needs --capacity; mode on non-meeting exits 2" \
  '[ "$r1" = 2 ] && [ "$r2" = 0 ] && grep -qx "\*\*Capacity:\*\* 10%" "$(item_md "$c")" && [ "$r3" = 2 ]'

# --- T2..T4 tests are appended below (close/drop/occur/show/list, ask/decline, releases, board) ---

echo "PASS $PASS / FAIL $FAIL"
[ "$FAIL" = 0 ] || exit 1
