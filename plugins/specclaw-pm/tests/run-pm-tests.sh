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

# --- T3: releases, notes, releases.json (AC-8, AC-9, AC-10) -----------------

mkdir -p "$SC/changes/051-x" "$SC/changes/archive/040-old"
echo "# Proposal: Contract link" > "$SC/changes/051-x/proposal.md"
echo "# Change: Old lean change" > "$SC/changes/archive/040-old/change.md"
ri="$(pm item new "$SC" customer-release "Client demo" --owner @rel-owner --estimate 3h --billable yes)"
rif="$(item_md "$ri")"
pm release new "$SC" 1.2.0 --target 2026-12-20 --billing-milestone yes > /dev/null; rn=$?
rel="$SC/releases/1.2.0/release.md"
pm release new "$SC" 1.2.0 > "$TMP/out" 2>&1; rdup=$?
pm release new "$SC" "../x" > "$TMP/out" 2>&1; rbad=$?
pm release add "$SC" 1.2.0 051-x && pm release add "$SC" 1.2.0 051-x \
  && pm release add "$SC" 1.2.0 040-old && pm release add "$SC" 1.2.0 "${ri:0:5}"; ra=$?
pm release add "$SC" 1.2.0 999-nope > "$TMP/out" 2>&1; runk=$?
pm release add "$SC" 1.2.0 archive > "$TMP/out" 2>&1; rarch=$?
json_ok="$(python3 -c '
import json, sys
d = json.load(open(sys.argv[1], encoding="utf-8"))
r = d["releases"][0]
ok = (len(d["releases"]) == 1 and r["version"] == "1.2.0" and r["target"] == "2026-12-20"
      and r["changes"] == ["051-x", "040-old"] and r["status"] == "planning"
      and r["billingMilestone"] is True and r["items"] == [sys.argv[2]])
print("yes" if ok else "no: %r" % d)
' "$SC/releases.json" "${ri:0:5}")"
check "AC-8 release new + add change and item: scope, item Release, releases.json shape; unknown exits 2" \
  '[ "$rn" = 0 ] && [ "$rdup" = 2 ] && [ "$rbad" = 2 ] && [ "$ra" = 0 ] && [ "$runk" = 2 ] && [ "$rarch" = 2 ] \
   && grep -qx "# Release: 1.2.0" "$rel" && grep -qx "\*\*Target:\*\* 2026-12-20" "$rel" \
   && grep -qx "\*\*Status:\*\* planning" "$rel" && grep -qx "\*\*Billing milestone:\*\* yes" "$rel" \
   && [ "$(grep -cx -- "- 051-x" "$rel")" = 1 ] && grep -qx -- "- ${ri:0:5}" "$rel" \
   && grep -qx "\*\*Release:\*\* 1.2.0" "$rif" && [ "$json_ok" = yes ]'
[ "$json_ok" = yes ] || echo "  $json_ok"

# An item lives in one release only; remove clears its Release
pm release new "$SC" 1.10.0 > /dev/null && pm release add "$SC" 1.10.0 "${ri:0:5}"; r1=$?
order="$(python3 -c 'import json,sys; print(" ".join(r["version"] for r in json.load(open(sys.argv[1]))["releases"]))' "$SC/releases.json")"
moved=0; ! grep -qx -- "- ${ri:0:5}" "$rel" && grep -qx "\*\*Release:\*\* 1.10.0" "$rif" && moved=1
pm release remove "$SC" 1.10.0 "${ri:0:5}"; r2=$?
check "item moves between releases; remove clears Release; releases.json sorted naturally" \
  '[ "$r1" = 0 ] && [ "$moved" = 1 ] && [ "$order" = "1.2.0 1.10.0" ] && [ "$r2" = 0 ] \
   && grep -qx "\*\*Release:\*\*" "$rif" && ! grep -qx -- "- ${ri:0:5}" "$SC/releases/1.10.0/release.md"'
pm release add "$SC" 1.2.0 "${ri:0:5}"

# AC-9 go/no-go gate
pm release status "$SC" 1.2.0 released > "$TMP/out" 2>&1; rs1=$?
st1="$(grep "^\*\*Status:\*\*" "$rel")"
pm release status "$SC" 1.2.0 frozen; rs2=$?
sed -i 's/^- \[ \] /- [x] /' "$rel"
pm release status "$SC" 1.2.0 released; rs3=$?
check "AC-9 released with open boxes exits 1 naming them; ticked exits 0 and Status released" \
  '[ "$rs1" = 1 ] && grep -q "UAT signed off" "$TMP/out" && [ "$st1" = "**Status:** planning" ] \
   && [ "$rs2" = 0 ] && [ "$rs3" = 0 ] && grep -qx "\*\*Status:\*\* released" "$rel" \
   && grep -q "\"status\": \"released\"" "$SC/releases.json"'
pm release new "$SC" 1.3.0 > /dev/null
pm release status "$SC" 1.3.0 released --force "hotfix"; rf=$?
check "status released --force records the reason under the checklist" \
  '[ "$rf" = 0 ] && grep -qx "Released without full go/no-go: hotfix" "$SC/releases/1.3.0/release.md" \
   && grep -qx "\*\*Status:\*\* released" "$SC/releases/1.3.0/release.md"'

# AC-10 notes: change titles + done client-visible items, no money or hours
hid="$(pm item new "$SC" other "Internal tidy" --owner @rel-owner)"
pm release add "$SC" 1.2.0 "${hid:0:5}"
pm item log "$SC" "${ri:0:5}" 2h "demo prep" --who @rel-owner
sed -i 's/^Client accepted:$/Client accepted: @client 2026-12-07/' "$rif"
pm item close "$SC" "${ri:0:5}" && pm item set "$SC" "${ri:0:5}" client-visible yes
np="$(pm release notes "$SC" 1.2.0)"; rno=$?
notes="$SC/releases/1.2.0/release-notes.md"
cp "$notes" "$TMP/out"
check "AC-10 notes list change titles and done client-visible items only; no money, hours or owners" \
  '[ "$rno" = 0 ] && [ "$np" = "$notes" ] && grep -qx "# Release notes: 1.2.0" "$notes" \
   && grep -qx -- "- Contract link" "$notes" && grep -qx -- "- Old lean change" "$notes" \
   && grep -qx -- "- Client demo" "$notes" && ! grep -q "Internal tidy" "$notes" \
   && grep -q "2026-12-20" "$notes" \
   && ! grep -qE "Billable|Estimate|Actual|h ·|@rel-owner|[0-9]h\b" "$notes"'

# Guard: a hand-written releases.json without releases/ is never silently replaced
G="$TMP/guard/.specclaw"; mkdir -p "$G"
printf '%s\n' '{"releases":[{"version":"0.9.0","target":"2026-11-30","changes":["010-a"]}]}' > "$G/releases.json"
cp "$G/releases.json" "$TMP/psa.json"
pm releases-json "$G" > "$TMP/out" 2>&1; rg1=$?
cmp -s "$G/releases.json" "$TMP/psa.json"; same1=$?
pm release new "$G" 1.0.0 > "$TMP/out2" 2>&1; rg2=$?
cmp -s "$G/releases.json" "$TMP/psa.json"; same2=$?
pm releases-json "$G" --import > /dev/null; rg3=$?
gj="$(python3 -c 'import json,sys; r=json.load(open(sys.argv[1]))["releases"][0]; print(r["version"], r["target"], ",".join(r["changes"]), r["status"], r["billingMilestone"])' "$G/releases.json")"
check "guard: releases-json and release new exit 1 without releases/, file unchanged; --import creates release.md" \
  '[ "$rg1" = 1 ] && grep -q -- "--import" "$TMP/out" && [ "$same1" = 0 ] && [ "$rg2" = 1 ] && [ "$same2" = 0 ] \
   && [ ! -d "$G/releases/1.0.0" ] && [ "$rg3" = 0 ] && grep -qx "# Release: 0.9.0" "$G/releases/0.9.0/release.md" \
   && grep -qx -- "- 010-a" "$G/releases/0.9.0/release.md" && [ "$gj" = "0.9.0 2026-11-30 010-a planning False" ]'

# --- T4: board, board --json, output path (AC-11, AC-12) ---------------------

B="$TMP/board"
mkdir -p "$B" && cd "$B" && git init -q -b main repo && cd repo || exit 2
git config user.email t@example.com && git config user.name t && git config core.autocrlf false
BS=.specclaw
mkdir -p "$BS/changes/archive"
printf 'git:\n  base_branch: ""\n' > "$BS/config.yaml"
mkchange() {  # <folder under changes/> <title> <state.json or "">
  mkdir -p "$BS/changes/$1"
  printf '# Proposal: %s\n' "$2" > "$BS/changes/$1/proposal.md"
  [ -n "$3" ] && printf '%s\n' "$3" > "$BS/changes/$1/state.json"
  return 0
}
mkchange 010-prop "Proposed" '{"phase":"proposal","phases":{"proposal":{"status":"approved"}}}'
mkchange 011-tasks "Tasked" '{"phase":"tasks","phases":{"proposal":{"status":"approved"}}}'
printf -- '- [ ] T1\n  Estimate: 3h · Actual: —\n- [ ] T2\n  Estimate: 2h · Actual: —\n' > "$BS/changes/011-tasks/tasks.md"
mkchange 012-build "Broken build" '{"phase":"build","phases":{"build":{"status":"in_progress","tasks":{"done":1,"total":2,"failed":1}}}}'
mkchange 013-verify "Verifying" '{"phase":"verify","phases":{"build":{"status":"done","tasks":{"done":1,"total":1,"failed":0}},"verify":{"status":"running"}}}'
mkchange 014-nostate "No state" ''
mkchange 015-merged "Merged" '{"phase":"pr","phases":{"verify":{"status":"passed"},"pr":{"status":"merged"}}}'
mkchange archive/009-old "Old one" '{"phase":"archived","phases":{"verify":{"status":"passed"},"pr":{"status":"raised"},"archived":{"status":"done"}}}'
mkchange archive/008-legacy "Legacy, archived before state.json existed" ''
pm release new "$BS" 1.0.0 --target 2026-12-20 > /dev/null
pm release new "$BS" 2.0.0 --target 2026-12-10 > /dev/null
pm release add "$BS" 1.0.0 010-prop && pm release add "$BS" 1.0.0 009-old && pm release add "$BS" 2.0.0 013-verify
bi() { pm item new "$BS" "$@" | cut -c1-5; }
i1="$(bi spike "Spike one" --owner @a --estimate 4h --billable yes)"; pm release add "$BS" 1.0.0 "$i1"
pm item log "$BS" "$i1" 2h "work" --who @a
i2="$(bi kt "Handover" --owner @b --billable no)"; pm item set "$BS" "$i2" release 2.0.0 > /dev/null
pm item log "$BS" "$i2" 1h "kt" --who @b
i3="$(bi support "Ticket" --billable yes)"
i4="$(bi other "Finished" --billable yes)"
i5="$(bi other "Dropped one")"
i6="$(bi meeting "Standup" --owner @pm --mode capacity --capacity 20%)"
i7="$(bi other "Doing thing" --billable yes)"
setst() { sed -i "s/^\*\*Status:\*\* todo$/**Status:** $2/" "$(ls -d $BS/items/$1-*)/item.md"; }
setst "$i2" doing; setst "$i3" blocked; setst "$i4" done; setst "$i5" dropped; setst "$i7" doing
pm board "$BS" --json > "$TMP/board.json"; bj=$?
bjf=0; [ -e "$BS/BOARD.md" ] && bjf=1
got="$(python3 - "$TMP/board.json" <<'PY' | tr -d '\r'
import json, sys
d = json.load(open(sys.argv[1], encoding="utf-8"))
out = []
for r in d["releases"]:
    out.append("%s:%s:%s" % (r["version"], r["target"], ",".join("%s=%s" % (x["id"], x["column"]) for x in r["rows"])))
out.append("U:" + ",".join("%s=%s" % (x["id"], x["column"]) for x in d["unplanned"]))
out.append("C:" + ",".join("%s/%s/%s" % (c["id"], c["owner"], c["capacity"]) for c in d["capacity"]))
rows = {x["id"]: x for r in d["releases"] for x in r["rows"]}
rows.update({x["id"]: x for x in d["unplanned"]})
s, k, t = rows["I-001"], rows["I-002"], rows["011-tasks"]
out.append("H:%s/%s/%s %s/%s/%s %s/%s %s/%s %s" % (s["estimateHours"], s["actualHours"], s["billable"],
           k["estimateHours"], k["actualHours"], k["billable"], t["estimateHours"], t["actualHours"],
           rows["I-003"]["actualHours"], rows["010-prop"]["billable"], s["link"]))
print("\n".join(out))
PY
)"
want="2.0.0:2026-12-10:013-verify=Doing,I-002=Doing
1.0.0:2026-12-20:010-prop=To do,I-001=To do,009-old=Done
U:011-tasks=To do,014-nostate=To do,I-007=Doing,012-build=Blocked,I-003=Blocked,008-legacy=Done,015-merged=Done,I-004=Done
C:I-006/@pm/20%
H:4.0/2.0/True None/1.0/False 5.0/None None/None .specclaw/items/I-001-spike-spike-one"
printf '%s\n---\n%s\n' "$got" "$want" > "$TMP/out"
check "AC-11 board --json: columns per phase and status (archived folder without state is Done), release sections by target, dropped hidden, capacity listed, no file" \
  '[ "$bj" = 0 ] && [ "$bjf" = 0 ] && [ "$got" = "$want" ] && ! grep -q "I-005" "$TMP/board.json"'

bp="$(pm board "$BS")"; bm=$?
cp "$BS/BOARD.md" "$TMP/out" 2>/dev/null
check "AC-11 BOARD.md: section per release then Unplanned, capacity and totals lines, dropped hidden" \
  '[ "$bm" = 0 ] && [ "$bp" = "$BS/BOARD.md" ] && grep -qx "# Board" "$BS/BOARD.md" \
   && [ "$(grep "^## " "$BS/BOARD.md" | tr "\n" "|")" = "## 2.0.0 — target 2026-12-10 — planning|## 1.0.0 — target 2026-12-20 — planning|## Unplanned|## Capacity|" ] \
   && grep -qx "| Id | Kind | Title | Owner | Column | Human | Est | Actual | Billable |" "$BS/BOARD.md" \
   && grep -qx "| I-001 | spike | Spike one | @a | To do | — | 4h | 2h | yes |" "$BS/BOARD.md" \
   && grep -qx "| 011-tasks | change | Tasked | — | To do | — | 5h | — | — |" "$BS/BOARD.md" \
   && grep -qx "Totals: estimate 4h · actual 2h · billable 2h · non-billable 0h" "$BS/BOARD.md" \
   && grep -qx "Totals: estimate 0h · actual 1h · billable 0h · non-billable 1h" "$BS/BOARD.md" \
   && grep -qx -- "- I-006 Standup: @pm 20%" "$BS/BOARD.md" && ! grep -q "Dropped one" "$BS/BOARD.md"'

# AC-12 output path: tracked file on main, git-path copy on a change branch
git add -A >/dev/null && git commit -qm fixture && git checkout -q -b specclaw/x
rm -f "$BS/BOARD.md"
gp="$(git rev-parse --path-format=absolute --git-path specclaw-BOARD.md)"
xp="$(pm board "$BS")"; xr=$?
echo "$xp vs $gp" > "$TMP/out"
check "AC-12 on specclaw/x board writes the git-path copy, not .specclaw/BOARD.md" \
  '[ "$xr" = 0 ] && [ "$xp" = "$gp" ] && [ -f "$gp" ] && grep -qx "# Board" "$gp" && [ ! -e "$BS/BOARD.md" ]'
git checkout -q main && rm -f "$gp"
mp="$(pm board "$BS")"
check "AC-12 on main board writes .specclaw/BOARD.md" '[ "$mp" = "$BS/BOARD.md" ] && [ -f "$BS/BOARD.md" ] && [ ! -e "$gp" ]'

# --- review fixes ---------------------------------------------------------------

# fix 1: the bin is committed executable, so plugin bin/ puts it on PATH
REPO="$(cd "$(dirname "$BIN")" && git rev-parse --show-toplevel)"
mode="$(git -C "$REPO" ls-files -s plugins/specclaw-pm/bin/specclaw-pm | cut -c1-6)"
check "fix-1 bin/specclaw-pm is git mode 100755" '[ "$mode" = 100755 ]'

# fix 4: releases.json --import is all or nothing
F="$TMP/imp1/.specclaw"; mkdir -p "$F"
printf '%s\n' '{"releases":[{"version":"1.0.0"},{"target":"2026-12-01"},{"version":"1.1.0","target":"soon"}]}' > "$F/releases.json"
cp "$F/releases.json" "$TMP/imp1.json"
pm releases-json "$F" --import > /dev/null 2>"$TMP/out"; r1=$?
check "fix-4 --import with invalid entries exits 2 naming them, writes nothing, no releases/" \
  '[ "$r1" = 2 ] && grep -q "#2" "$TMP/out" && grep -q "#3" "$TMP/out" && cmp -s "$F/releases.json" "$TMP/imp1.json" && [ ! -e "$F/releases" ]'
E="$TMP/imp2/.specclaw"; mkdir -p "$E"
printf '%s\n' '{"releases":[]}' > "$E/releases.json"
pm releases-json "$E" --import > /dev/null 2>&1; r2=$?
check "fix-4 --import of an empty list exits 2 and creates no releases/" \
  '[ "$r2" = 2 ] && [ ! -e "$E/releases" ] && grep -qx "{\"releases\":\[\]}" "$E/releases.json"'

# fix 5: change names never escape .specclaw (drive prefix, ..)
pm ask "$SC" 'C:foo' > /dev/null 2>&1; r1=$?
pm decline "$SC" '../x' > /dev/null 2>&1; r2=$?
pm steps init "$SC" '../x' > /dev/null 2>&1; r3=$?
check "fix-5 ask C:foo, decline ../x and steps init ../x exit 2" '[ "$r1$r2$r3" = 222 ]'

# fix 6: rewritten files are 0644, not mkstemp's 0600 (POSIX only)
case "$(uname -s)" in
  MINGW*|MSYS*|CYGWIN*) echo "SKIP: fix-6 file mode (Windows)" ;;
  *)
    fi6="$(pm item new "$SC" other "Mode check")"
    pm item set "$SC" "${fi6:0:5}" owner @m
    fm="$(stat -c %a "$(item_md "$fi6")" 2>/dev/null || stat -f %Lp "$(item_md "$fi6")")"
    check "fix-6 rewritten item.md is mode 644" '[ "$fm" = 644 ]' ;;
esac

# fix 7: item set status done/dropped go through close/drop
fi7="$(pm item new "$SC" other "Status gate")"
cp "$(item_md "$fi7")" "$TMP/before7"
pm item set "$SC" "${fi7:0:5}" status done 2>"$TMP/e1"; r1=$?
pm item set "$SC" "${fi7:0:5}" status dropped 2>"$TMP/e2"; r2=$?
check "fix-7 item set status done/dropped exit 2 pointing to item close/drop; file unchanged" \
  '[ "$r1$r2" = 22 ] && grep -q "item close" "$TMP/e1" && grep -q "item drop" "$TMP/e2" && cmp -s "$TMP/before7" "$(item_md "$fi7")"'

echo "PASS $PASS / FAIL $FAIL"
[ "$FAIL" = 0 ] || exit 1
