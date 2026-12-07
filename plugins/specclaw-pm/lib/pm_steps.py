"""pm_steps: human steps per change for specclaw-pm (change 069, FR-25..FR-30).

Imported by bin/specclaw-pm; never imports the bin. The bin replaces Usage and Refused below with its
own classes right after import so its main() maps them to exit 2 and exit 1.

Layout: catalogue, config, file model (parse/render lines), commands.
"""
import datetime
import json
import os
import re
import tempfile


class Usage(Exception):
    """Usage or validation error: exit 2. The bin rebinds this to its own Usage."""


class Refused(Exception):
    """A check refused the action: exit 1. The bin rebinds this to its own Refused."""


def _usage(msg):
    raise Usage(msg)


# ---------------------------------------------------------------------------
# tiny helpers (same behaviour as the bin's; duplicated to avoid a circular import)
# ---------------------------------------------------------------------------

HOURS_RE = re.compile(r"^(\d+(?:\.\d+)?)\s*(h|hr|hrs|hours?|m|min|mins|minutes?)$", re.I)
DASH = "—"


def read_text(path):
    with open(path, "r", encoding="utf-8", newline="") as f:
        return f.read().replace("\r", "")


def write_atomic(path, text):
    d = os.path.dirname(os.path.abspath(path))
    try:
        mode = os.stat(path).st_mode & 0o7777
    except OSError:
        mode = 0o644  # mkstemp is 0600; these files are committed and read by others
    fd, tmp = tempfile.mkstemp(prefix=".specclaw-pm-", dir=d)
    try:
        with os.fdopen(fd, "w", encoding="utf-8", newline="\n") as f:
            f.write(text)
        os.replace(tmp, path)
        os.chmod(path, mode)
    except BaseException:
        if os.path.exists(tmp):
            os.unlink(tmp)
        raise


def parse_hours(s):
    m = HOURS_RE.match((s or "").strip())
    if not m:
        return None
    n = float(m.group(1))
    if m.group(2).lower().startswith("m"):
        n = n / 60.0
    return round(n, 2)


def fmt_hours(h):
    s = "%.2f" % round(h, 2)
    s = s.rstrip("0").rstrip(".")
    return s + "h"


def one_line(s, what):
    if "\n" in s or "\r" in s:
        _usage("%s must be one line" % what)
    return s.strip()


# ---------------------------------------------------------------------------
# catalogue (FR-26) and auto rules (FR-30, applied by T10's sync)
# ---------------------------------------------------------------------------

CATALOGUE = [
    ("requirements-gathering", "@ba"),
    ("requirements-engineering", "@ba"),
    ("planning", "@pm"),
    ("design-review", "@lead"),
    ("peer-review", "@dev"),
    ("code-review", "@lead"),
    ("qa", "@qa"),
    ("uat", "@client"),
    ("deployment", "@devops"),
    ("configuration", "@devops"),
    ("debugging", "@dev"),
    ("documentation", "@dev"),
    ("monitoring", "@devops"),
]
DEFAULT_ROLES = dict(CATALOGUE)
AUTO_RULES = {"planning": "tasks done", "code-review": "verify passed", "peer-review": "pr"}

BUILTIN_PROFILES = {
    "spike": ["requirements-gathering", "code-review"],
    "bounded": ["requirements-gathering", "planning", "peer-review", "qa", "deployment"],
    "architectural": ["requirements-gathering", "requirements-engineering", "planning",
                      "design-review", "peer-review", "code-review", "qa", "uat", "deployment",
                      "configuration", "documentation", "monitoring"],
}
DEFAULT_PROFILE = "architectural"

STEP_NAME_RE = re.compile(r"^[a-z0-9-]+\Z")  # \Z: $ would also accept a trailing newline
HANDLE_RE = re.compile(r"^@[A-Za-z0-9._-]+\Z")
CHANGE_RE = re.compile(r"^[A-Za-z0-9][A-Za-z0-9._-]*\Z")


# ---------------------------------------------------------------------------
# config: pm.steps block of <dir>/config.yaml (block-scoped, never a whole-file grep)
# ---------------------------------------------------------------------------

def _clean(v):
    v = re.sub(r"\s+#.*$", "", v).strip()
    if v.startswith("#"):
        return ""
    if len(v) >= 2 and v[0] == v[-1] and v[0] in "'\"":
        v = v[1:-1]
    return v.strip()


def _list_value(v):
    """Inline `[a, b]` → list; `[]` → []; empty → None (a block list may follow); scalar → [scalar]."""
    v = _clean(v)
    if v == "":
        return None
    if v.startswith("[") and v.endswith("]"):
        return [x for x in (_clean(p) for p in v[1:-1].split(",")) if x]
    return [v]


def read_steps_config(specclaw_dir):
    """{'tick', 'allowed', 'roles', 'profiles'} from the pm: → steps: block, defaults filled in."""
    cfg = {"tick": "any", "allowed": [], "roles": {}, "profiles": {}}
    try:
        text = read_text(os.path.join(specclaw_dir, "config.yaml"))
    except OSError:
        text = ""
    in_pm = in_steps = False
    key4 = None      # current 4-space key under steps:
    key6 = None      # current 6-space entry under roles:/profiles: awaiting a block list
    for raw in text.split("\n"):
        if not raw.strip() or raw.lstrip().startswith("#"):
            continue
        if not raw[0].isspace():
            in_pm = re.match(r"^pm:\s*(#.*)?$", raw) is not None
            in_steps = False
            key4 = key6 = None
            continue
        if not in_pm:
            continue
        m2 = re.match(r"^  ([A-Za-z0-9_+-]+):(.*)$", raw)
        if m2:
            in_steps = m2.group(1) == "steps" and _clean(m2.group(2)) == ""
            key4 = key6 = None
            continue
        if not in_steps:
            continue
        m4 = re.match(r"^    ([A-Za-z0-9_+-]+):(.*)$", raw)
        if m4:
            key4, key6 = m4.group(1), None
            val = m4.group(2)
            if key4 == "tick":
                cfg["tick"] = _clean(val) or "any"
            elif key4 == "allowed":
                cfg["allowed"] = _list_value(val) or []
            continue
        m6 = re.match(r"^      ([A-Za-z0-9_+-]+):(.*)$", raw)
        if m6 and key4 in ("roles", "profiles"):
            name, val = m6.group(1), m6.group(2)
            if key4 == "roles":
                cfg["roles"][name] = _clean(val)
                key6 = None
            else:
                lst = _list_value(val)
                cfg["profiles"][name] = lst or []
                key6 = name if lst is None else None
            continue
        mb = re.match(r"^\s+- (.*)$", raw)
        if mb:
            item = _clean(mb.group(1))
            if not item:
                continue
            if key4 == "profiles" and key6:
                cfg["profiles"][key6].append(item)
            elif key4 == "allowed" and key6 is None:
                cfg["allowed"].append(item)
    return cfg


PSA_TIME_MSG = "time is kept in PSA for this project: use specclaw-psa time"


def time_store(specclaw_dir):
    """'file' or 'psa' from the pm: → time: → store: block (FR-9 of change 070); default 'file'."""
    try:
        text = read_text(os.path.join(specclaw_dir, "config.yaml"))
    except OSError:
        return "file"
    in_pm = in_time = False
    for raw in text.split("\n"):
        if not raw.strip() or raw.lstrip().startswith("#"):
            continue
        if not raw[0].isspace():
            in_pm, in_time = re.match(r"^pm:\s*(#.*)?$", raw) is not None, False
            continue
        if not in_pm:
            continue
        m2 = re.match(r"^  ([A-Za-z0-9_+-]+):(.*)$", raw)
        if m2:
            in_time = m2.group(1) == "time" and _clean(m2.group(2)) == ""
            continue
        m4 = re.match(r"^    store:(.*)$", raw)
        if in_time and m4:
            return "psa" if _clean(m4.group(1)) == "psa" else "file"
    return "file"


def refuse_if_psa_time(specclaw_dir):
    if time_store(specclaw_dir) == "psa":
        raise Refused(PSA_TIME_MSG)


def profiles(cfg):
    out = {k: list(v) for k, v in BUILTIN_PROFILES.items()}
    out.update(cfg["profiles"])
    return out


def role_for(cfg, step):
    if step in cfg["roles"] and cfg["roles"][step]:
        return cfg["roles"][step]
    return DEFAULT_ROLES.get(step, DASH)


# ---------------------------------------------------------------------------
# file model: <dir>/steps/<change>.md
# ---------------------------------------------------------------------------

MARKERS = {"todo": " ", "doing": "~", "blocked": "!", "done": "x", "skipped": "-"}
STATUS_OF = {v: k for k, v in MARKERS.items()}
STEP_RE = re.compile(
    r"^- \[([ ~!x-])\] `H(\d+)` (\S+) · (.+?) · Estimate: (.+?) · Actual: (.+?)"
    r"(?: · auto: (.+?))?(?: · by: (@[A-Za-z0-9._-]+))?(?: · skipped: (.+))?$")
LOG_RE = re.compile(r"^- (\d{4}-\d{2}-\d{2}) · (@[A-Za-z0-9._-]+) · (.+?) · H(\d+)(?: (.*))?$")


def steps_path(specclaw_dir, change):
    return os.path.join(specclaw_dir, "steps", change + ".md")


def change_dir(specclaw_dir, change):
    for p in (os.path.join(specclaw_dir, "changes", change),
              os.path.join(specclaw_dir, "changes", "archive", change)):
        if os.path.isdir(p):
            return p
    return None


def parse_step(line):
    m = STEP_RE.match(line)
    if not m:
        return None
    return {"status": STATUS_OF[m.group(1)], "n": int(m.group(2)), "name": m.group(3),
            "owner": m.group(4), "estimate": m.group(5), "actual": m.group(6),
            "auto": m.group(7), "by": m.group(8), "skipped": m.group(9)}


def render_step(s):
    line = "- [%s] `H%d` %s · %s · Estimate: %s · Actual: %s" % (
        MARKERS[s["status"]], s["n"], s["name"], s["owner"] or DASH, s["estimate"] or DASH,
        s["actual"] or "0h")
    if s.get("auto"):
        line += " · auto: " + s["auto"]
    if s.get("by"):
        line += " · by: " + s["by"]
    if s.get("skipped"):
        line += " · skipped: " + s["skipped"]
    return line


def new_step(cfg, n, name, owner=None, estimate=None):
    return {"status": "todo", "n": n, "name": name, "owner": owner or role_for(cfg, name),
            "estimate": estimate or DASH, "actual": "0h", "auto": AUTO_RULES.get(name),
            "by": None, "skipped": None}


def render_file(change, profile, steps):
    out = ["# Steps: %s" % change, "", "**Profile:** %s" % profile, ""]
    out += [render_step(s) for s in steps]
    out += ["", "## Log", ""]
    return "\n".join(out)


def load(specclaw_dir, change):
    """(path, lines, [(index, step)]) or Usage when there is no steps file."""
    _change_arg(change)
    path = steps_path(specclaw_dir, change)
    if not os.path.isfile(path):
        _usage("no steps file for %s (run: steps init)" % change)
    lines = read_text(path).split("\n")
    steps = [(i, s) for i, s in ((i, parse_step(l)) for i, l in enumerate(lines)) if s]
    return path, lines, steps


def iter_steps(specclaw_dir, change):
    """Parsed steps of a change, [] when it has no steps file (for the board, T11)."""
    path = steps_path(specclaw_dir, change)
    if not os.path.isfile(path):
        return []
    return [s for s in (parse_step(l) for l in read_text(path).split("\n")) if s]


def find_step(steps, ref):
    m = re.match(r"^[Hh](\d+)\Z", ref or "")
    if not m:
        _usage("bad step id %r (use H<n>)" % ref)
    n = int(m.group(1))
    for i, s in steps:
        if s["n"] == n:
            return i, s
    _usage("no step H%d" % n)


def save_line(path, lines, i, step):
    lines = list(lines)
    lines[i] = render_step(step)
    write_atomic(path, "\n".join(lines))


def counts(steps):
    """(done, total) with skipped steps excluded from total."""
    live = [s for s in steps if s["status"] != "skipped"]
    return sum(1 for s in live if s["status"] == "done"), len(live)


def board_info(specclaw_dir, change, persist=True):
    """(human, steps, actual) for a board change row (FR-32).

    The FR-30 auto rules are applied first. persist=False applies them in memory only, so
    `board --json` writes no file (FR-16); persist=True saves them like `steps sync`.

    human = {"done", "total"} or None without a steps file; steps = list of row dicts ([] without
    a file); actual = sum of the steps' Actual: hours when at least one step has log lines, else None.
    """
    path = steps_path(specclaw_dir, change)
    if not os.path.isfile(path):
        return None, [], None
    lines, _moved = _auto_lines(specclaw_dir, change, persist)
    if lines is None:
        return None, [], None
    steps = [s for s in (parse_step(l) for l in lines) if s]
    done, total = counts(steps)
    rows, total_h, logged = [], 0.0, False
    for s in steps:
        act = parse_hours(s["actual"]) if s["actual"] else None
        est = None if not s["estimate"] or s["estimate"] == DASH else parse_hours(s["estimate"])
        rows.append({"id": "H%d" % s["n"], "step": s["name"],
                     "owner": None if not s["owner"] or s["owner"] == DASH else s["owner"],
                     "status": s["status"], "estimateHours": est,
                     "actualHours": act if act is not None else 0.0})
        total_h += act or 0.0
        if step_log_hours(lines, s["n"]) is not None:
            logged = True
    return {"done": done, "total": total}, rows, (round(total_h, 2) if logged else None)


# ---------------------------------------------------------------------------
# argument checks
# ---------------------------------------------------------------------------

def _change_arg(s):
    if not CHANGE_RE.match(s or ""):
        _usage("bad change name %r" % s)
    return s


def owner_arg(s):
    s = (s or "").strip()
    if s == DASH:
        return s
    if not HANDLE_RE.match(s):
        _usage("bad owner %r (use @handle or —)" % s)
    return s


def estimate_arg(s):
    s = (s or "").strip()
    if s == DASH:
        return s
    h = parse_hours(s)
    if h is None:
        _usage("bad hours %r (use forms like 2h, 1.5 h, 45m, 45 min)" % s)
    return fmt_hours(h)


# ---------------------------------------------------------------------------
# commands (T9: init, add, skip, set, show; T10 adds start, block, tick, log, sync)
# ---------------------------------------------------------------------------

def _recorded_size(cdir):
    try:
        return json.loads(read_text(os.path.join(cdir, "state.json"))).get("size")
    except (OSError, ValueError, AttributeError):
        return None


def cmd_init(a):
    change = _change_arg(a.change)
    cdir = change_dir(a.dir, change)
    if not cdir:
        _usage("no change folder %s in changes/ or changes/archive/" % change)
    path = steps_path(a.dir, change)
    if os.path.exists(path):
        _usage("steps file already exists: %s" % path)
    cfg = read_steps_config(a.dir)
    profs = profiles(cfg)
    name = a.profile
    if name is None:
        size = _recorded_size(cdir)
        name = size if size in profs else DEFAULT_PROFILE
    if name not in profs:
        _usage("unknown profile %r (known: %s)" % (name, ", ".join(sorted(profs))))
    for step in profs[name]:
        if not STEP_NAME_RE.match(step):
            _usage("bad step name %r in profile %s" % (step, name))
    steps = [new_step(cfg, i + 1, s) for i, s in enumerate(profs[name])]
    os.makedirs(os.path.dirname(path), exist_ok=True)
    write_atomic(path, render_file(change, name, steps))
    print(path.replace(os.sep, "/"))


def cmd_add(a):
    if not STEP_NAME_RE.match(a.step or ""):
        _usage("bad step name %r (use [a-z0-9-]+)" % a.step)
    owner = owner_arg(a.owner) if a.owner is not None else None
    estimate = estimate_arg(a.estimate) if a.estimate is not None else None
    path, lines, steps = load(a.dir, a.change)
    cfg = read_steps_config(a.dir)
    n = max([s["n"] for _, s in steps] + [0]) + 1
    step = new_step(cfg, n, a.step, owner, estimate)
    if steps:
        at = steps[-1][0] + 1
    else:
        at = next((i + 1 for i, l in enumerate(lines) if l.startswith("**Profile:**")), len(lines))
        if at < len(lines) and lines[at] == "":
            at += 1
    lines = lines[:at] + [render_step(step)] + lines[at:]
    write_atomic(path, "\n".join(lines))
    print("H%d" % n)


def cmd_skip(a):
    reason = one_line(a.reason or "", "reason")
    if not reason:
        _usage("a reason is required to skip a step")
    path, lines, steps = load(a.dir, a.change)
    i, s = find_step(steps, a.step)
    s = dict(s, status="skipped", skipped=reason)
    save_line(path, lines, i, s)


SET_FIELDS = ("owner", "estimate", "status")


def cmd_set(a):
    if a.field not in SET_FIELDS:
        _usage("bad field %r (use owner, estimate or status)" % a.field)
    path, lines, steps = load(a.dir, a.change)
    i, s = find_step(steps, a.step)
    s = dict(s)
    if a.field == "owner":
        s["owner"] = owner_arg(a.value)
    elif a.field == "estimate":
        s["estimate"] = estimate_arg(a.value)
    else:
        # FR-29: only `todo` (reset / unskip) goes through set; the rest need start|block|tick
        v = (a.value or "").strip()
        if v == "skipped":
            _usage("use: steps skip <dir> <change> <H> \"<reason>\"")
        if v in ("doing", "blocked", "done"):
            _usage("use: steps %s <dir> <change> <H> --who @handle"
                   % {"doing": "start", "blocked": "block", "done": "tick"}[v])
        if v != "todo":
            _usage("bad status %r (set accepts only todo; use steps start|block|tick)" % v)
        if a.who is None:
            _usage("--who @handle is required for: steps set ... status todo")
        who = who_arg(a.who)
        check_who(read_steps_config(a.dir), s, who)
        s["status"] = "todo"
        s["skipped"] = None
        s["by"] = None
    save_line(path, lines, i, s)


def cmd_show(a):
    _path, lines, steps = load(a.dir, a.change)
    for i, _s in steps:
        print(lines[i])
    done, total = counts([s for _, s in steps])
    print("%d/%d done" % (done, total))


# --- T10: start, block, tick, log (FR-28, FR-29) and sync (FR-30) ---------------

def who_arg(s):
    s = (s or "").strip()
    if not HANDLE_RE.match(s):
        _usage("bad --who %r (use @handle)" % s)
    return s


def check_who(cfg, step, who):
    """FR-29: raise Refused naming the rule when `who` may not change `step`."""
    rule = cfg.get("tick") or "any"
    owner = step["owner"]
    if rule == "any" or owner == who:
        return
    if rule == "owner":
        if owner == DASH:
            return
        raise Refused("pm.steps.tick is owner: H%d belongs to %s" % (step["n"], owner))
    if rule == "listed":
        if who in cfg.get("allowed", []):
            return
        raise Refused("pm.steps.tick is listed: %s is not H%d's owner (%s) or in pm.steps.allowed"
                      % (who, step["n"], owner))
    raise Refused("pm.steps.tick is %r (unknown rule; use any, owner or listed)" % rule)


def _mark(a, status):
    who = who_arg(a.who)
    path, lines, steps = load(a.dir, a.change)
    i, s = find_step(steps, a.step)
    if s["status"] == "skipped":
        _usage("H%d is skipped (unskip with: steps set %s %s H%d status todo)"
               % (s["n"], a.dir, a.change, s["n"]))
    check_who(read_steps_config(a.dir), s, who)
    save_line(path, lines, i, dict(s, status=status, by=who))


def cmd_start(a):
    _mark(a, "doing")


def cmd_block(a):
    _mark(a, "blocked")


def cmd_tick(a):
    _mark(a, "done")


def _log_index(lines):
    for i, l in enumerate(lines):
        if l.strip() == "## Log":
            return i
    return None


def step_log_hours(lines, n):
    """Sum of valid log lines for step H<n> (None when there are none)."""
    li = _log_index(lines)
    if li is None:
        return None
    total, seen = 0.0, False
    for l in lines[li + 1:]:
        m = LOG_RE.match(l)
        if not m or int(m.group(4)) != n:
            continue
        h = parse_hours(m.group(3))
        if h is None:
            continue
        total += h
        seen = True
    return round(total, 2) if seen else None


def cmd_log(a):
    refuse_if_psa_time(a.dir)
    who = who_arg(a.who)
    h = parse_hours(a.hours)
    if h is None or h <= 0:
        _usage("bad hours %r (use forms like 2h, 1.5 h, 45m, 45 min)" % a.hours)
    note = one_line(a.note or "", "note")
    if a.date is None:
        day = datetime.date.today().isoformat()
    else:
        day = (a.date or "").strip()
        try:
            if not re.match(r"^\d{4}-\d{2}-\d{2}\Z", day):
                raise ValueError(day)
            datetime.date.fromisoformat(day)
        except ValueError:
            _usage("bad date %r (use YYYY-MM-DD)" % a.date)
    path, lines, steps = load(a.dir, a.change)
    i, s = find_step(steps, a.step)
    check_who(read_steps_config(a.dir), s, who)
    entry = "- %s · %s · %s · H%d" % (day, who, fmt_hours(h), s["n"]) + (" " + note if note else "")
    lines = list(lines)
    li = _log_index(lines)
    if li is None:
        while lines and lines[-1] == "":
            lines.pop()
        lines += ["", "## Log"]
        li = len(lines) - 1
    end = len(lines)
    while end > li + 1 and lines[end - 1] == "":
        end -= 1
    lines = lines[:end] + [entry] + [""]
    total = step_log_hours(lines, s["n"]) or 0.0
    lines[i] = render_step(dict(s, actual=fmt_hours(total)))
    write_atomic(path, "\n".join(lines))


RANK = {"todo": 0, "doing": 1, "done": 2}


def _read_state(specclaw_dir, change):
    cdir = change_dir(specclaw_dir, change)
    if not cdir:
        return None
    try:
        st = json.loads(read_text(os.path.join(cdir, "state.json")))
    except (OSError, ValueError):
        return None
    return st if isinstance(st, dict) else None


def auto_target(rule, state):
    """Status an auto rule asks for from state.json, or None."""
    ph = state.get("phases") if isinstance(state.get("phases"), dict) else {}

    def st(k):
        v = ph.get(k)
        return v if isinstance(v, dict) else ({} if v is None else {"status": v})

    archived = state.get("phase") == "archived" or "archived" in ph
    if rule == "tasks done":
        if st("tasks").get("status") == "done" or archived or any(
                k in ph for k in ("build", "verify", "pr")):
            return "done"
    elif rule == "verify passed":
        v = st("verify")
        if v.get("status") == "passed" or v.get("verdict") == "PASS" or archived:
            return "done"
    elif rule == "pr":
        pr = st("pr").get("status")
        if archived or pr in ("merged", "archived"):
            return "done"
        if pr in ("raised", "open", "created", "draft"):
            return "doing"
    return None


def sync_moves(specclaw_dir, change):
    """Apply FR-30 auto rules forward only; return [(H<n>, status)] moved ([] = none).

    A missing steps file or state.json changes nothing. Steps without `auto:`, with `by:` (a person
    set the marker), skipped or blocked are never touched.
    """
    return _auto_lines(specclaw_dir, change, True)[1]


def _auto_lines(specclaw_dir, change, persist):
    """(lines, moved) after the FR-30 auto rules; lines is None without a steps file.

    persist=False leaves the file untouched (board --json, FR-16).
    """
    if not CHANGE_RE.match(change or ""):
        return None, []
    path = steps_path(specclaw_dir, change)
    if not os.path.isfile(path):
        return None, []
    lines = read_text(path).split("\n")
    state = _read_state(specclaw_dir, change)
    if state is None:
        return lines, []
    moved = []
    for i, l in enumerate(lines):
        s = parse_step(l)
        if not s or not s["auto"] or s["by"] or s["status"] not in RANK:
            continue
        want = auto_target(s["auto"], state)
        if want and RANK[want] > RANK[s["status"]]:
            lines[i] = render_step(dict(s, status=want))
            moved.append(("H%d" % s["n"], want))
    if moved and persist:
        write_atomic(path, "\n".join(lines))
    return lines, moved


def sync(specclaw_dir, change):
    """FR-30 for the board (T11): True when the steps file changed."""
    return bool(sync_moves(specclaw_dir, change))


def cmd_sync(a):
    load(a.dir, a.change)
    moved = sync_moves(a.dir, a.change)
    if moved:
        print("synced: " + ", ".join("%s → %s" % m for m in moved))
    else:
        print("nothing to sync")


# ---------------------------------------------------------------------------
# argparse registration, called by the bin's COMMANDS["steps"]
# ---------------------------------------------------------------------------

def add_init(sub):
    p = sub.add_parser("init", help="write steps/<change>.md from a profile")
    p.add_argument("dir")
    p.add_argument("change")
    p.add_argument("--profile")
    p.set_defaults(func=cmd_init)


def add_add(sub):
    p = sub.add_parser("add", help="append a step")
    p.add_argument("dir")
    p.add_argument("change")
    p.add_argument("step")
    p.add_argument("--owner")
    p.add_argument("--estimate")
    p.set_defaults(func=cmd_add)


def add_skip(sub):
    p = sub.add_parser("skip", help="skip a step with a reason")
    p.add_argument("dir")
    p.add_argument("change")
    p.add_argument("step")
    p.add_argument("reason", nargs="?", default="")
    p.set_defaults(func=cmd_skip)


def add_set(sub):
    p = sub.add_parser("set", help="set a step's owner, estimate or status")
    p.add_argument("dir")
    p.add_argument("change")
    p.add_argument("step")
    p.add_argument("field")
    p.add_argument("value")
    p.add_argument("--who", help="@handle; required for status todo")
    p.set_defaults(func=cmd_set)


def add_show(sub):
    p = sub.add_parser("show", help="print the checklist and done/total")
    p.add_argument("dir")
    p.add_argument("change")
    p.set_defaults(func=cmd_show)


def _add_mark(name, func, help_):
    def adder(sub):
        p = sub.add_parser(name, help=help_)
        p.add_argument("dir")
        p.add_argument("change")
        p.add_argument("step")
        p.add_argument("--who", required=True)
        p.set_defaults(func=func)
    return adder


add_start = _add_mark("start", cmd_start, "mark a step doing [~]")
add_block = _add_mark("block", cmd_block, "mark a step blocked [!]")
add_tick = _add_mark("tick", cmd_tick, "mark a step done [x]")


def add_log(sub):
    p = sub.add_parser("log", help="log hours on a step and rewrite its Actual")
    p.add_argument("dir")
    p.add_argument("change")
    p.add_argument("step")
    p.add_argument("hours")
    p.add_argument("note", nargs="?", default="")
    p.add_argument("--who", required=True)
    p.add_argument("--date")
    p.set_defaults(func=cmd_log)


def add_sync(sub):
    p = sub.add_parser("sync", help="apply auto rules from state.json (forward only)")
    p.add_argument("dir")
    p.add_argument("change")
    p.set_defaults(func=cmd_sync)


ADDERS = [add_init, add_add, add_skip, add_set, add_show, add_start, add_block, add_tick, add_log,
          add_sync]
GROUP_HELP = "human steps: init, add, skip, set, show, start, block, tick, log, sync"
