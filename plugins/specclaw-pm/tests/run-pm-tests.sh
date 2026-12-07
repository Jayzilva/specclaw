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

# --- T2: close, drop, occur, show, list, ask/decline (AC-6, AC-7, AC-13) ----

# AC-6 each type: close without evidence exits 1 (status unchanged); with evidence exits 0, done
ok=1
for spec in "spike:s/^_pending_$/Use option A./" "kt:s/^Signed off:$/Signed off: @lead 2026-12-07/" \
            "meeting:" "release-plan:s/^Approved:$/Approved: @pm 2026-12-07/" \
            "customer-release:s/^Client accepted:$/Client accepted: @client 2026-12-07/" \
            "support:s/^_What was done._$/Restarted the job./" "other:s/^_What happened._$/Shipped it./"; do
  t="${spec%%:*}"; ed="${spec#*:}"
  d="$(pm item new "$SC" "$t" "Close $t")"; f="$(item_md "$d")"; id="${d:0:5}"
  if [ "$t" != meeting ]; then
    pm item close "$SC" "$id" > "$TMP/out" 2>&1; rc=$?
    [ "$rc" = 1 ] && grep -qx "\*\*Status:\*\* todo" "$f" && grep -q "cannot close" "$TMP/out" || { ok=0; echo "  no-evidence $t rc=$rc"; }
    sed -i "$ed" "$f"
  fi
  pm item close "$SC" "$id" > "$TMP/out" 2>&1; rc=$?
  [ "$rc" = 0 ] && grep -qx "\*\*Status:\*\* done" "$f" || { ok=0; echo "  evidence $t rc=$rc"; cat "$TMP/out"; }
done
fs="$(pm item new "$SC" spike "Forced spike" --estimate 2h)"; f="$(item_md "$fs")"
pm item log "$SC" "${fs:0:5}" 1h "looked"
pm item close "$SC" "${fs:0:5}" --force "timebox ran out"; rc=$?
check "AC-6 seven types: no evidence exits 1 and status unchanged, evidence closes; --force logs reason" \
  '[ "$ok" = 1 ] && [ "$rc" = 0 ] && grep -qx "\*\*Status:\*\* done" "$f" \
   && grep -q "^- [0-9-]* · @unknown · 0h · Closed without evidence: timebox ran out$" "$f" \
   && grep -qx "Estimate: 2h · Actual: 1h" "$f"'

# drop needs a reason; with one, Status dropped and a 0h log line
dd="$(pm item new "$SC" other "Drop me")"; f="$(item_md "$dd")"
pm item drop "$SC" "${dd:0:5}" "" > "$TMP/out" 2>&1; r1=$?
pm item drop "$SC" "${dd:0:5}" > "$TMP/out" 2>&1; r2=$?
pm item drop "$SC" "${dd:0:5}" "not needed"; r3=$?
check "drop without a reason exits 2; with one sets dropped and logs it" \
  '[ "$r1" = 2 ] && [ "$r2" = 2 ] && [ "$r3" = 0 ] && grep -qx "\*\*Status:\*\* dropped" "$f" \
   && grep -q "· 0h · Dropped: not needed$" "$f"'

# AC-7 default mode from config, capacity needs --capacity, occur on series+client only
dm="$(pm item new "$SC" meeting "Default mode")"
pm item new "$SC" meeting "Cap" --mode capacity > "$TMP/out" 2>&1; rcap=$?
sc="$(pm item new "$SC" meeting "Client weekly" --mode series+client --release 1.0.0 --billable yes)"
scf="$(item_md "$sc")"; cp "$scf" "$TMP/series"
oc="$(pm item occur "$SC" "${sc:0:5}" "Client weekly 8 Dec" --date 2026-12-08 --owner @pm)"; roc=$?
ocf="$(item_md "$oc")"
pm item occur "$SC" "${dm:0:5}" "Nope" --date 2026-12-08 > "$TMP/out" 2>&1; rplain=$?
check "AC-7 default mode series; capacity needs --capacity; occur makes a linked occurrence; plain series exits 2" \
  'grep -qx "\*\*Mode:\*\* series" "$(item_md "$dm")" && [ "$rcap" = 2 ] && [ "$roc" = 0 ] \
   && grep -qx "\*\*Mode:\*\* occurrence" "$ocf" && grep -qx "\*\*Links:\*\* ${sc:0:5}" "$ocf" \
   && grep -qx "\*\*Due:\*\* 2026-12-08" "$ocf" && grep -qx "\*\*Release:\*\* 1.0.0" "$ocf" \
   && grep -qx "\*\*Billable:\*\* yes" "$ocf" && cmp -s "$scf" "$TMP/series" && [ "$rplain" = 2 ]'

# show prints header, plan, log; bad log line reported on stderr without failing
f="$(item_md "$kt")"; echo "- garbage line" >> "$f"
pm item show "$SC" "${kt:0:5}" > "$TMP/show" 2> "$TMP/err"; rs=$?
pm item list "$SC" --type kt --status todo > "$TMP/list"; rl=$?
empty="$(pm item list "$SC" --release 9.9.9)"; re=$?
check "show prints header/plan/log and flags bad log lines; list filters and formats" \
  '[ "$rs" = 0 ] && grep -qx "\*\*Type:\*\* kt" "$TMP/show" && grep -qx "Estimate: — · Actual: 3h" "$TMP/show" \
   && grep -q "^bad log line [0-9]*: - garbage line$" "$TMP/err" && [ "$rl" = 0 ] \
   && grep -qx "${kt:0:5}  kt  todo  Handover  owner=@dev-b  est=—  actual=3h  billable=no" "$TMP/list" \
   && ! grep -q "  spike  " "$TMP/list" && [ "$re" = 0 ] && [ -z "$empty" ]'

# AC-13 ask / decline
a1="$(pm ask "$SC" 050-fresh)"
pm decline "$SC" 050-fresh && pm decline "$SC" 050-fresh
a2="$(pm ask "$SC" 050-fresh)"
pm item new "$SC" spike "Linked" --link "040-other, 051-linked" > /dev/null
a3="$(pm ask "$SC" 051-linked)"
a4="$(pm ask "$SC" 051-link)"
check "AC-13 ask for fresh, skip after decline (one line), skip when an item links the change" \
  '[ "$a1" = ask ] && [ "$a2" = skip ] && [ "$(grep -cx 050-fresh $SC/pm/declined)" = 1 ] \
   && [ "$a3" = skip ] && [ "$a4" = ask ]'


echo "PASS $PASS / FAIL $FAIL"
[ "$FAIL" = 0 ] || exit 1
