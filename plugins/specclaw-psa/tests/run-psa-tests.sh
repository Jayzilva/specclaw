#!/usr/bin/env bash
# run-psa-tests.sh — specclaw-psa: link, time, check, hook (change 070, FR-10..FR-13, NFR-1, NFR-2,
# NFR-5, AC-9..AC-12). Offline, plain bash + python3 + git.
#
# A scratch git repo with a .specclaw/ holding a config (commented `# psa:` example, pm.time.store:
# file), one change with tasks.md and a steps file, and one item. `time` posts to a stub HTTP server
# bound to 127.0.0.1 that records method, path, headers and body and answers with the status in
# $TMP/status. HOME points at a temp dir, so the token file and git's global config are scratch.
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
BIN="$HERE/../bin/specclaw-psa"
PMBIN="$HERE/../../specclaw-pm/bin/specclaw-pm"
TMP="$(mktemp -d)"
STUB=""
cleanup() {
  : > "$TMP/stop" 2>/dev/null
  [ -n "$STUB" ] && kill "$STUB" 2>/dev/null && wait "$STUB" 2>/dev/null
  rm -rf "$TMP"
}
trap cleanup EXIT
PASS=0
FAIL=0
check() {
  if eval "$2"; then echo "PASS: $1"; PASS=$((PASS + 1))
  else echo "FAIL: $1"; FAIL=$((FAIL + 1)); [ -f "$TMP/out" ] && cat "$TMP/out"; [ -f "$TMP/err" ] && cat "$TMP/err"; fi
}
psa() { python3 "$BIN" "$@" </dev/null >"$TMP/out" 2>"$TMP/err"; }
pm() { python3 "$PMBIN" "$@" </dev/null; }

export HOME="$TMP/home"
export GIT_CONFIG_NOSYSTEM=1
unset http_proxy HTTP_PROXY https_proxy HTTPS_PROXY all_proxy ALL_PROXY GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE
export NO_PROXY="127.0.0.1,localhost" no_proxy="127.0.0.1,localhost"
mkdir -p "$HOME"

# --- stub PSA server -------------------------------------------------------------------------------
cat > "$TMP/stub.py" <<'EOF'
import http.server, json, os, sys, time
d = sys.argv[1]
class H(http.server.BaseHTTPRequestHandler):
    def do_POST(self):
        n = int(self.headers.get("Content-Length") or 0)
        body = self.rfile.read(n).decode("utf-8")
        rec = {"method": self.command, "path": self.path, "headers": dict(self.headers.items()), "body": body}
        with open(os.path.join(d, "req.json"), "w", encoding="utf-8") as f:
            json.dump(rec, f)
        try:
            status = int(open(os.path.join(d, "status")).read().strip())
        except (OSError, ValueError):
            status = 201
        try:
            err = open(os.path.join(d, "errtext"), encoding="utf-8").read()
        except OSError:
            err = "not allowed on this project"
        out = json.dumps({"id": "t-1"} if status < 300 else {"error": err}).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(out)))
        self.end_headers()
        self.wfile.write(out)
    def log_message(self, *a):
        pass
srv = http.server.HTTPServer(("127.0.0.1", 0), H)
srv.timeout = 0.3
with open(os.path.join(d, "port.tmp"), "w") as f:
    f.write(str(srv.server_address[1]))
os.replace(os.path.join(d, "port.tmp"), os.path.join(d, "port"))
end = time.time() + 300
while time.time() < end and not os.path.exists(os.path.join(d, "stop")):
    srv.handle_request()
EOF
python3 "$TMP/stub.py" "$TMP" </dev/null >/dev/null 2>&1 &
STUB=$!
for _ in $(seq 1 100); do [ -s "$TMP/port" ] && break; python3 -c "import time; time.sleep(0.1)"; done
[ -s "$TMP/port" ] || { echo "stub server did not start"; exit 2; }
PORT="$(cat "$TMP/port")"
URL="http://127.0.0.1:$PORT"
req() { python3 -c "import json,sys; r=json.load(open(sys.argv[1],encoding='utf-8')); print(eval(sys.argv[2]))" "$TMP/req.json" "$1"; }

# --- fixture ---------------------------------------------------------------------------------------
mkdir -p "$TMP/repo" && cd "$TMP/repo" || exit 2
SC=.specclaw
mkdir -p "$SC/changes/101-contract-link"
echo '{"phase": "build", "size": "bounded"}' > "$SC/changes/101-contract-link/state.json"
printf '# Proposal: Contract link\n\nBody.\n' > "$SC/changes/101-contract-link/proposal.md"
cat > "$SC/changes/101-contract-link/tasks.md" <<'EOF'
# Tasks

```markdown
- [ ] `T9` — fenced example, not a task
```

- [ ] `T1` — Contract table
  - Estimate: 2h
EOF
cat > "$SC/config.yaml" <<'EOF'
# fixture
project:
  name: "kelani-portal"
pm:
  billable_default: yes
# a column-0 comment inside the pm block
  time:
    store: file              # file | psa

# psa:
#   url: "https://portal.example"
#   project_key: "KEL"

party:
  enabled: true
EOF
cp "$SC/config.yaml" "$TMP/config.orig"
pm steps init "$SC" 101-contract-link >/dev/null || exit 2
H="$(pm steps add "$SC" 101-contract-link configuration --owner @dev-a)" || exit 2
pm item new "$SC" other "Environment setup" >/dev/null || exit 2   # I-001

# --- AC-9: link ------------------------------------------------------------------------------------
{ sed 's/^    store: file  /    store: psa  /' "$TMP/config.orig"
  printf '\npsa:\n  url: "https://portal.example"\n  project_key: "KEL"\n'; } > "$TMP/config.want1"
psa link "$SC" --url https://portal.example --project KEL; r=$?
check "AC-9 link writes the psa: block and store: psa; everything else byte-identical" \
  '[ "$r" = 0 ] && cmp -s "$SC/config.yaml" "$TMP/config.want1"'

sed 's#^  url: "https://portal.example"#  url: "https://other.example"#; s#^  project_key: "KEL"#  project_key: "K-2"#' \
  "$TMP/config.want1" > "$TMP/config.want2"
psa link "$SC" --url https://other.example --project K-2; r=$?
check "AC-9 a second link replaces the block in place (same position, one block)" \
  '[ "$r" = 0 ] && cmp -s "$SC/config.yaml" "$TMP/config.want2" && [ "$(grep -c "^psa:" "$SC/config.yaml")" = 1 ]'

cp "$SC/config.yaml" "$TMP/config.before"
psa link "$SC" --url 'https://a b.example' --project KEL; r1=$?
psa link "$SC" --url 'ftp://portal.example' --project KEL; r2=$?
psa link "$SC" --url 'https://portal.example' --project 'K"EL'; r3=$?
check "FR-10 bad url or key exits 2 and leaves config byte-identical" \
  '[ "$r1" = 2 ] && [ "$r2" = 2 ] && [ "$r3" = 2 ] && cmp -s "$SC/config.yaml" "$TMP/config.before"'

psa link "$SC" --url 'http://portal.example' --project KEL; r1=$?
psa link "$SC" --url 'http://10.0.0.5:8080' --project KEL; r2=$?
check "review http:// to a non-loopback host exits 2; config byte-identical; host not trusted" \
  '[ "$r1" = 2 ] && [ "$r2" = 2 ] && cmp -s "$SC/config.yaml" "$TMP/config.before" \
   && grep -q "http:// only for 127.0.0.1" "$TMP/err" && ! grep -q "^http://portal.example\|10.0.0.5" "$HOME/.onegp/psa-hosts"'

BADS=0
for u in 'https://user:secret@portal.example' 'https://portal.example\x' 'https://portal.example/#frag' \
         'https://portal.example:abc' 'https://portal.example?x=1' "https://portal.example/'x" 'https://' \
         'https://portal.example:'; do
  # no MSYS argument conversion on Git Bash: it would turn the backslash into a slash
  MSYS_NO_PATHCONV=1 MSYS2_ARG_CONV_EXCL='*' psa link "$SC" --url "$u" --project KEL; [ $? = 2 ] || BADS="$BADS $u"
  grep -q secret "$TMP/err" && BADS="$BADS echoed:$u"
done
check "review url with userinfo, backslash, fragment, bad port, query, quote or no host exits 2; never echoed" \
  '[ "$BADS" = 0 ] && cmp -s "$SC/config.yaml" "$TMP/config.before"'

check "review link trusts each origin once in ~/.onegp/psa-hosts" \
  '[ "$(grep -cx "https://portal.example" "$HOME/.onegp/psa-hosts")" = 1 ] \
   && [ "$(grep -cx "https://other.example" "$HOME/.onegp/psa-hosts")" = 1 ]'

mkdir -p "$TMP/c2"
printf 'pm:\n  billable_default: yes\nparty:\n  enabled: true\n' > "$TMP/c2/config.yaml"
psa link "$TMP/c2" --url https://portal.example --project KEL; r=$?
check "FR-10 link adds time: store: psa inside a pm block that has none" \
  '[ "$r" = 0 ] && [ "$(cat "$TMP/c2/config.yaml")" = "$(printf "pm:\n  billable_default: yes\n  time:\n    store: psa\nparty:\n  enabled: true\n\npsa:\n  url: \"https://portal.example\"\n  project_key: \"KEL\"")" ]'

psa link "$TMP/c2" --url https://Portal.Example:8443/base/ --project KEL; r=$?
check "review link trusts the lowercased origin scheme://host:port, once" \
  '[ "$r" = 0 ] && [ "$(grep -cx "https://portal.example:8443" "$HOME/.onegp/psa-hosts")" = 1 ] \
   && [ "$(grep -c "^https://portal.example$" "$HOME/.onegp/psa-hosts")" = 1 ]'

printf 'version: 1\n' > "$TMP/c2/config.yaml"
psa link "$TMP/c2" --url https://portal.example --project KEL; r=$?
check "FR-10 link adds a pm: block when there is none" \
  '[ "$r" = 0 ] && [ "$(cat "$TMP/c2/config.yaml")" = "$(printf "version: 1\n\npm:\n  time:\n    store: psa\n\npsa:\n  url: \"https://portal.example\"\n  project_key: \"KEL\"")" ]'

# relink at the stub server for the time tests
psa link "$SC" --url "$URL" --project KEL || exit 2

# --- AC-10: time -----------------------------------------------------------------------------------
TOKEN="tok-SECRET-4f9a"
LEAK=""
leak() { grep -q "$TOKEN" "$TMP/out" "$TMP/err" && LEAK="$LEAK $1"; }

psa time "$SC" 4h "configuration" --on "101-contract-link:$H" --date 2026-12-07; r=$?; leak no-token
check "AC-10 no token file exits 1 naming the path and the fix; nothing sent" \
  '[ "$r" = 1 ] && grep -q "no PSA token at .*/.onegp/psa-token: issue a token in One Global Portal" "$TMP/err" && [ ! -e "$TMP/req.json" ]'

mkdir -p "$HOME/.onegp" && printf '   \n' > "$HOME/.onegp/psa-token"
psa time "$SC" 4h "configuration" --on "101-contract-link:$H"; r=$?
check "AC-10 an empty token file exits 1" \
  '[ "$r" = 1 ] && grep -q "PSA token at .*/.onegp/psa-token is empty" "$TMP/err" && [ ! -e "$TMP/req.json" ]'

printf '%s\n' "$TOKEN" > "$HOME/.onegp/psa-token"
chmod 600 "$HOME/.onegp/psa-token"

cp "$HOME/.onegp/psa-hosts" "$TMP/hosts.bak"
grep -vxF "$URL" "$TMP/hosts.bak" > "$HOME/.onegp/psa-hosts"
psa time "$SC" 4h "configuration" --on "101-contract-link:$H" --date 2026-12-07; r=$?; leak untrusted
check "review a config url whose origin is not in psa-hosts: exit 1, nothing sent, no token" \
  '[ "$r" = 1 ] && [ ! -e "$TMP/req.json" ] \
   && [ "$(cat "$TMP/err")" = "specclaw-psa: psa.url $URL is not trusted on this machine: run specclaw-psa link .specclaw --url <url> --project <KEY> to trust it" ]'
psa link "$SC" --url "$URL" --project KEL || exit 2
check "review link puts the origin back in psa-hosts" '[ "$(grep -cxF "$URL" "$HOME/.onegp/psa-hosts")" = 1 ]'
psa time "$SC" 4h "configuration" --on "101-contract-link:$H" --date 2026-12-07; r=$?; leak step
check "AC-10 a step entry: prints logged and exits 0" \
  '[ "$r" = 0 ] && [ "$(cat "$TMP/out")" = "logged 4h on 101-contract-link:$H" ] && [ ! -s "$TMP/err" ]'
check "AC-10 step request: POST /api/psa/time, bearer header, JSON content type" \
  '[ "$(req "r[\"method\"]")" = POST ] && [ "$(req "r[\"path\"]")" = /api/psa/time ] \
   && [ "$(req "r[\"headers\"][\"Authorization\"]")" = "Bearer $TOKEN" ] \
   && [ "$(req "r[\"headers\"][\"Content-Type\"]")" = application/json ]'
check "AC-10 step request body is the documented JSON" \
  '[ "$(req "json.dumps(json.loads(r[\"body\"]), sort_keys=True)")" = "{\"date\": \"2026-12-07\", \"hours\": 4, \"note\": \"configuration\", \"projectKey\": \"KEL\", \"source\": \"cli\", \"target\": {\"change\": \"101-contract-link\", \"id\": \"$H\", \"kind\": \"step\"}}" ]'

rm -f "$TMP/req.json"
psa time "$SC" 90m "environment setup" --on I-1; r=$?; leak item
check "AC-10 an item entry has kind item, no change key, minutes in hours, today's date" \
  '[ "$r" = 0 ] && [ "$(cat "$TMP/out")" = "logged 1.5h on I-001" ] \
   && [ "$(req "json.dumps(json.loads(r[\"body\"])[\"target\"], sort_keys=True)")" = "{\"id\": \"I-001\", \"kind\": \"item\"}" ] \
   && [ "$(req "json.loads(r[\"body\"])[\"hours\"]")" = 1.5 ] \
   && [ "$(req "json.loads(r[\"body\"])[\"date\"]")" = "$(python3 -c "import datetime; print(datetime.date.today())")" ]'

rm -f "$TMP/req.json"
psa time "$SC" 2h "table" --on 101-contract-link:T1; r=$?; leak task
check "AC-10 a task entry has kind task and the change" \
  '[ "$r" = 0 ] && [ "$(req "json.dumps(json.loads(r[\"body\"])[\"target\"], sort_keys=True)")" = "{\"change\": \"101-contract-link\", \"id\": \"T1\", \"kind\": \"task\"}" ]'

rm -f "$TMP/req.json"
psa time "$SC" 2h "x" --on 101-contract-link:T9; r1=$?; leak t9
psa time "$SC" 2h "x" --on 101-contract-link:H99; r2=$?
psa time "$SC" 2h "x" --on I-042; r3=$?
psa time "$SC" 2h "x" --on 999-nope:T1; r4=$?
check "AC-10 unknown targets (fenced T9, H99, I-042, unknown change) exit 2; nothing sent" \
  '[ "$r1" = 2 ] && [ "$r2" = 2 ] && [ "$r3" = 2 ] && [ "$r4" = 2 ] && grep -q "no task 999-nope:T1" "$TMP/err" && [ ! -e "$TMP/req.json" ]'

psa time "$SC" 4 "x" --on I-001; r1=$?
psa time "$SC" 0h "x" --on I-001; r2=$?
psa time "$SC" 1h "x" --on I-001 --date 2026-13-01; r3=$?
psa time "$SC" 1h "x" --on "nonsense"; r4=$?
check "FR-11 bad hours, zero hours, bad date, bad target syntax exit 2; nothing sent" \
  '[ "$r1" = 2 ] && [ "$r2" = 2 ] && [ "$r3" = 2 ] && [ "$r4" = 2 ] && [ ! -e "$TMP/req.json" ]'

echo 403 > "$TMP/status"
psa time "$SC" 1h "x" --on I-001; r=$?; leak 403
check "AC-10 a 403 exits 1 with the status and the error field" \
  '[ "$r" = 1 ] && grep -q "HTTP 403: not allowed on this project" "$TMP/err" && [ ! -s "$TMP/out" ]'

python3 -c "import sys; open(sys.argv[1],'w',encoding='utf-8').write('\x1b[31mred\x07' + 'A' * 500)" "$TMP/errtext"
psa time "$SC" 1h "x" --on I-001; r=$?; leak longerr
check "review a long server error with escapes is printed without control chars, capped at 300" \
  '[ "$r" = 1 ] && python3 -c "
import sys
t = open(sys.argv[1], encoding=\"utf-8\").read().rstrip(chr(10))
pre = \"specclaw-psa: One Global Portal PSA refused the entry: HTTP 403: \"
assert t.startswith(pre), t[:80]
rest = t[len(pre):]
assert len(rest) <= 300 and all(c.isprintable() for c in t), (len(rest), repr(t[:80]))
" "$TMP/err"'
rm -f "$TMP/status" "$TMP/errtext"

case "$(uname -s)" in
  MINGW*|MSYS*|CYGWIN*) echo "SKIP: review token file permission warning (POSIX only)" ;;
  *)
    chmod 644 "$HOME/.onegp/psa-token"
    rm -f "$TMP/req.json"
    psa time "$SC" 1h "x" --on I-001; r=$?; leak perms
    check "review a group/world-readable token warns (chmod 600) but still logs" \
      '[ "$r" = 0 ] && grep -q "warning: .*psa-token is readable by other users: run chmod 600" "$TMP/err"'
    chmod 600 "$HOME/.onegp/psa-token" ;;
esac

PORT2="$(python3 -c "import socket; s=socket.socket(); s.bind(('127.0.0.1',0)); print(s.getsockname()[1]); s.close()")"
cp "$SC/config.yaml" "$TMP/config.linked"
psa link "$SC" --url "http://127.0.0.1:$PORT2" --project KEL >/dev/null
psa time "$SC" 1h "x" --on I-001; r=$?; leak network
check "FR-11 a network error exits 1 naming the URL" \
  '[ "$r" = 1 ] && grep -q "could not reach One Global Portal PSA at http://127.0.0.1:$PORT2/api/psa/time" "$TMP/err"'
cp "$TMP/config.linked" "$SC/config.yaml"

cp "$TMP/config.orig" "$SC/config.yaml"
psa time "$SC" 1h "x" --on I-001; r=$?
check "AC-10 no psa: link (a commented example only) exits 1 with the fix" \
  '[ "$r" = 1 ] && [ "$(cat "$TMP/err")" = "specclaw-psa: this repo is not linked to One Global Portal PSA: run specclaw-psa link" ]'
cp "$TMP/config.linked" "$SC/config.yaml"

check "AC-10 the token never appears in stdout or stderr" '[ -z "$LEAK" ]'

# --- AC-11: check ----------------------------------------------------------------------------------
psa check "$SC"; r=$?
check "AC-11 check exits 1 when the snapshot is missing" \
  '[ "$r" = 1 ] && grep -q "sync/snapshot.json is missing: run specclaw-pm export" "$TMP/err"'
pm export "$SC" >/dev/null || exit 2
psa check "$SC"; r=$?
check "AC-11 check exits 0 on a fresh snapshot" '[ "$r" = 0 ] && grep -q "^snapshot is current" "$TMP/out"'
cp "$SC/sync/snapshot.json" "$TMP/snap.lf"
python3 -c "import sys; p=sys.argv[1]; b=open(p,'rb').read(); open(p,'wb').write(b.replace(b'\n', b'\r\n'))" "$SC/sync/snapshot.json"
psa check "$SC"; r=$?
CRLF="$(python3 -c "import sys; print('yes' if b'\r\n' in open(sys.argv[1], 'rb').read() else 'no')" "$SC/sync/snapshot.json")"
check "review check accepts a CRLF (autocrlf) snapshot that is otherwise current" \
  '[ "$r" = 0 ] && [ "$CRLF" = yes ]'
cp "$TMP/snap.lf" "$SC/sync/snapshot.json"
ITEM="$(ls -d "$SC"/items/I-001-*)/item.md"
cp "$ITEM" "$TMP/item.bak"
sed -i 's/^\*\*Status:\*\* .*/**Status:** doing/' "$ITEM"
psa check "$SC"; r=$?
check "AC-11 check exits 1 after an item edit, naming the key path" \
  '[ "$r" = 1 ] && grep -q "is stale at items\[0\]\.status: run specclaw-pm export" "$TMP/err"'
cp "$TMP/item.bak" "$ITEM"
psa check "$TMP/nope"; r=$?
check "FR-12 check on a missing dir exits 2" '[ "$r" = 2 ]'

# --- AC-12: hook -----------------------------------------------------------------------------------
git init -q . && git config user.email t@example.com && git config user.name t \
  && git config commit.gpgsign false && git config core.autocrlf false || exit 2
HOOK="$(git rev-parse --git-path hooks)/pre-commit"
mkdir -p "$(dirname "$HOOK")"
printf '#!/bin/sh\ntouch "%s"\n' "$TMP/marker" > "$HOOK"
chmod +x "$HOOK"
cp "$HOOK" "$TMP/hook.orig"
git add -A && git commit -qm init >/dev/null 2>&1 || exit 2
rm -f "$TMP/marker"

psa hook install "$SC"; r1=$?
psa hook install "$SC"; r2=$?
check "AC-12 hook install twice gives one block; the existing hook is kept first" \
  '[ "$r1" = 0 ] && [ "$r2" = 0 ] && [ "$(grep -c "^# >>> specclaw-psa$" "$HOOK")" = 1 ] \
   && [ "$(grep -c "^# <<< specclaw-psa$" "$HOOK")" = 1 ] && [ "$(head -2 "$HOOK")" = "$(cat "$TMP/hook.orig")" ]'

pm item new "$SC" spike "Try the picker" >/dev/null || exit 2   # I-002, snapshot now stale
git add "$SC/items" && git commit -qm "item" >"$TMP/out" 2>"$TMP/err"; r=$?
check "AC-12 a commit touching .specclaw/items/ commits the regenerated snapshot; the old hook ran" \
  '[ "$r" = 0 ] && git show --name-only --format= HEAD | grep -qx ".specclaw/sync/snapshot.json" \
   && grep -q "I-002" "$SC/sync/snapshot.json" && [ -z "$(git status --porcelain)" ] && [ -e "$TMP/marker" ]'
psa check "$SC"; r=$?
check "AC-12 after the hooked commit, check is green" '[ "$r" = 0 ]'

echo "notes" > README.txt
git add README.txt && git commit -qm "outside" >/dev/null 2>&1; r=$?
check "FR-13 a commit outside .specclaw/ leaves the snapshot alone" \
  '[ "$r" = 0 ] && ! git show --name-only --format= HEAD | grep -q snapshot.json'

# a stale baked specclaw-pm path and no specclaw-pm on PATH: warn, let the commit go on
cp "$HOOK" "$TMP/hook.good"
sed -i "s#^specclaw_psa_bin=.*#specclaw_psa_bin='$TMP/gone/specclaw-pm'#" "$HOOK"
NOPM_PATH=""
OLDIFS="$IFS"; IFS=:
for d in $PATH; do
  [ -e "$d/specclaw-pm" ] || [ -e "$d/specclaw-pm.cmd" ] || [ -e "$d/specclaw-pm.exe" ]     || NOPM_PATH="$NOPM_PATH${NOPM_PATH:+:}$d"
done
IFS="$OLDIFS"
pm item new "$SC" other "Stale path one" >/dev/null || exit 2
git add "$SC/items"
PATH="$NOPM_PATH" git commit -qm "stale" >"$TMP/out" 2>"$TMP/err"; r=$?
check "review a stale baked path with no specclaw-pm on PATH: commit succeeds with the warning" \
  '[ "$r" = 0 ] && grep -qF "specclaw-psa: specclaw-pm not found; snapshot not refreshed (CI specclaw-psa check will catch a stale snapshot)" "$TMP/err" \
   && ! git show --name-only --format= HEAD | grep -q snapshot.json'
cp "$TMP/hook.good" "$HOOK"
pm export "$SC" >/dev/null && git add "$SC/sync" && git commit -qm "resync" >/dev/null 2>&1

mkdir -p "$TMP/bin"
printf '#!/bin/sh\necho "boom: export broke" >&2\nexit 3\n' > "$TMP/bin/specclaw-pm"
chmod +x "$TMP/bin/specclaw-pm"
pm item new "$SC" other "Blocked one" >/dev/null || exit 2
git add "$SC/items"
HEAD0="$(git rev-parse HEAD)"
PATH="$TMP/bin:$PATH" git commit -qm "blocked" >"$TMP/out" 2>"$TMP/err"; r=$?
check "FR-13 a failing export (specclaw-pm on PATH) blocks the commit with its message" \
  '[ "$r" != 0 ] && [ "$(git rev-parse HEAD)" = "$HEAD0" ] && grep -q "boom: export broke" "$TMP/err" \
   && grep -q "commit blocked" "$TMP/err"'
git reset -q --hard && git clean -qfd "$SC/items"

psa hook uninstall "$SC"; r=$?
check "AC-12 uninstall removes only its block (old hook byte-identical, still executable)" \
  '[ "$r" = 0 ] && cmp -s "$HOOK" "$TMP/hook.orig" && [ -x "$HOOK" ]'

BADM=""
n=0
for extra in '# >>> specclaw-psa\necho mine\n' '# <<< specclaw-psa\necho mine\n' \
             '# >>> specclaw-psa\n# <<< specclaw-psa\n# >>> specclaw-psa\n# <<< specclaw-psa\n' \
             '# <<< specclaw-psa\n# >>> specclaw-psa\n'; do
  n=$((n + 1))
  { cat "$TMP/hook.orig"; printf "$extra"; } > "$HOOK"
  cp "$HOOK" "$TMP/hook.bad"
  psa hook install "$SC"; ri=$?; cmp -s "$HOOK" "$TMP/hook.bad" || BADM="$BADM install-changed-$n"
  psa hook uninstall "$SC"; ru=$?; cmp -s "$HOOK" "$TMP/hook.bad" || BADM="$BADM uninstall-changed-$n"
  [ "$ri" = 1 ] && [ "$ru" = 1 ] || BADM="$BADM exit-$n:$ri/$ru"
done
check "review unmatched or repeated markers: install and uninstall exit 1, hook byte-identical" \
  '[ -z "$BADM" ] && grep -q "unmatched or repeated specclaw-psa markers" "$TMP/err"'

printf '#!/usr/bin/env python3\nprint("mine")\n' > "$HOOK"
cp "$HOOK" "$TMP/hook.py"
psa hook install "$SC"; r=$?
check "review install into a non-shell hook exits 1, prints the block to add by hand, no write" \
  '[ "$r" = 1 ] && cmp -s "$HOOK" "$TMP/hook.py" && grep -q "is not a POSIX shell script" "$TMP/err" \
   && grep -q "by hand" "$TMP/err" && grep -q "^# >>> specclaw-psa$" "$TMP/err" && grep -q "^# <<< specclaw-psa$" "$TMP/err"'

printf '#!/usr/bin/env bash\necho mine\n' > "$HOOK"
psa hook install "$SC"; r=$?
check "review install into a /usr/bin/env bash hook works" \
  '[ "$r" = 0 ] && [ "$(grep -c "^# >>> specclaw-psa$" "$HOOK")" = 1 ] && [ "$(head -1 "$HOOK")" = "#!/usr/bin/env bash" ]'

rm -f "$HOOK"
psa hook install "$SC" && psa hook uninstall "$SC"; r=$?
check "FR-13 a hook file holding only the block is deleted on uninstall" '[ "$r" = 0 ] && [ ! -e "$HOOK" ]'

rm -f "$TMP/out" "$TMP/err"
echo "PASS $PASS / FAIL $FAIL"
[ "$FAIL" = 0 ] || exit 1
