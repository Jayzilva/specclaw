"""pm_tasks: specclaw task lines (`- [m] `T<n>` title`) for specclaw-pm (change 070, FR-3, FR-7).

Imported by pm_export and pm_apply; never imports the bin. Pure text functions plus read_tasks().

A task is a top-level checkbox line with a backticked `T<n>` (or `T<n>.<m>`) id, outside any ```
fence (a line starting with ``` toggles the fence, as in core specclaw-parse-tasks). In tasks.md the
whole file is read; in a lean change.md only the section headed exactly `Tasks` (ending at the next
heading of its level or higher). tasks.md wins when both exist.

Indented lines under a task may carry plan fields (same grammar as PSA's planFields), on one line or
one per line, split on `·`, `|` or `;`:
    Estimate: 2h · Agent: 20m · AI budget: $1.00
    - Done-By: @dev-a via ORBIT (unverified)
A bad value is None and is reported as an issue, never guessed. A t-shirt Estimate
(small/medium/large, the build planner's size) is None without an issue: it is not hours.
"""
import json
import os
import re

HOURS_RE = re.compile(r"^(\d+(?:\.\d+)?)\s*(h|hr|hrs|hours?|m|min|mins|minutes?)$", re.I)
MONEY_RE = re.compile(r"^\$?\s*(\d+(?:\.\d+)?)$")
TASK_RE = re.compile(r"^- \[(.)\] `(T\d+(?:\.\d+)?)`(.*)$")
HEADING_RE = re.compile(r"^(#{1,6})\s+(.*?)\s*#*\s*$")
HANDLE_RE = re.compile(r"@[A-Za-z0-9._-]+")
SPLIT_RE = re.compile(r"[·|;]")

STATUS_OF = {" ": "todo", "~": "in_progress", "x": "done", "X": "done", "!": "failed", ">": "deferred"}
MARKER_OF = {"todo": " ", "in_progress": "~", "done": "x", "failed": "!", "deferred": ">"}
TSHIRT = ("small", "medium", "large")
EMPTY = ("", "—", "-", "–")
PLAN_KEYS = {"estimate": "estimateHours", "agent": "agentMinutes", "ai budget": "aiBudgetUsd",
             "done-by": "doneBy"}


def _read(path):
    with open(path, "r", encoding="utf-8", newline="") as f:
        return f.read().replace("\r", "")


def _num(x):
    """Whole floats as ints so 2h prints 2, not 2.0 (stable JSON)."""
    return int(x) if x is not None and float(x).is_integer() else x


def _scope(lines, lean):
    """Indexes of the lines that may hold tasks: all of them, or the `Tasks` section when lean."""
    if not lean:
        return range(len(lines))
    fence, start, level = False, None, None
    for i, ln in enumerate(lines):
        if ln.startswith("```"):
            fence = not fence
            continue
        if fence:
            continue
        m = HEADING_RE.match(ln)
        if not m:
            continue
        if start is None:
            if m.group(2) == "Tasks":
                start, level = i + 1, len(m.group(1))
        elif len(m.group(1)) <= level:
            return range(start, i)
    return range(start, len(lines)) if start is not None else range(0)


def task_lines(text, lean=False):
    """[(line index, match)] of task lines outside fences (lean: only under the Tasks heading)."""
    lines = text.split("\n")
    scope = _scope(lines, lean)
    out, fence = [], False
    lo = scope.start if len(scope) else len(lines)
    hi = scope.stop if len(scope) else len(lines)
    for i, ln in enumerate(lines):
        if ln.startswith("```"):
            fence = not fence
            continue
        if fence or i < lo or i >= hi:
            continue
        m = TASK_RE.match(ln)
        if m:
            out.append((i, m))
    return lines, out


def _title(rest):
    t = rest.strip()
    bold = False
    while True:
        if t.startswith("**"):
            t, bold = t[2:].lstrip(), True
        elif t[:1] in ("—", "-", ":", "–"):
            t = t[1:].lstrip()
        else:
            break
    if bold and t.endswith("**"):
        t = t[:-2].rstrip()
    return t


def _hours(v):
    m = HOURS_RE.match(v)
    if not m:
        return None, None
    n = float(m.group(1))
    unit_min = m.group(2).lower().startswith("m")
    return round(n / 60.0 if unit_min else n, 2), round(n if unit_min else n * 60.0, 2)


def _plan_parts(line):
    """[(key, value)] when the line starts with a known plan key, else []."""
    s = line.strip()
    if s.startswith("- ") or s.startswith("* "):
        s = s[2:]
    s = s.replace("**", "")
    parts = []
    for p in SPLIT_RE.split(s):
        if ":" not in p:
            parts.append((None, p))
            continue
        k, v = p.split(":", 1)
        parts.append((k.strip().lower(), v.strip()))
    if not parts or parts[0][0] not in PLAN_KEYS:
        return []
    if parts[0][0] == "done-by":  # one Done-By per line; "via ORBIT (unverified)" is free text
        return [parts[0]]
    return [(k, v) for k, v in parts if k in PLAN_KEYS]


def _apply_field(task, key, value, issues):
    name = PLAN_KEYS[key]
    if task.get("_seen_" + name):
        return
    task["_seen_" + name] = True
    v = value.strip()
    if key == "done-by":
        m = HANDLE_RE.match(v)
        task[name] = m.group(0) if m else None
        if not m:
            issues.append("%s: bad Done-By %r (want @handle)" % (task["ref"], v))
        return
    if v in EMPTY:
        return
    if key == "estimate":
        h, _ = _hours(v)
        if h is None and v.lower() not in TSHIRT:
            issues.append("%s: bad Estimate %r (want hours like 2h or 30m)" % (task["ref"], v))
        task[name] = _num(h)
    elif key == "agent":
        _, mins = _hours(v)
        if mins is None:
            issues.append("%s: bad Agent %r (want a duration like 20m or 1h)" % (task["ref"], v))
        task[name] = _num(mins)
    else:
        m = MONEY_RE.match(v)
        if not m:
            issues.append("%s: bad AI budget %r (want an amount like $1.00)" % (task["ref"], v))
        task[name] = round(float(m.group(1)), 2) if m else None


def parse_tasks(text, lean=False):
    """(tasks, issues) from one file's text."""
    lines, found = task_lines(text, lean)
    tasks, issues = [], []
    for k, (i, m) in enumerate(found):
        task = {"ref": m.group(2), "title": _title(m.group(3)),
                "status": STATUS_OF.get(m.group(1), "todo"), "estimateHours": None,
                "agentMinutes": None, "aiBudgetUsd": None, "doneBy": None}
        end = found[k + 1][0] if k + 1 < len(found) else len(lines)
        for ln in lines[i + 1:end]:
            if ln.strip() == "":
                continue
            if not ln[0].isspace():  # the task's indented block has ended
                break
            for key, value in _plan_parts(ln):
                _apply_field(task, key, value, issues)
        tasks.append({kk: vv for kk, vv in task.items() if not kk.startswith("_")})
    return tasks, issues


def measured_minutes(change_dir):
    """{task ref: minutes} from the closed task spans in the change's timeline.jsonl.

    A span is a start and the next stop with the same ref (specclaw-timer). Retries add up. An
    open span, a bad line or a missing file adds nothing, so the result depends only on the file.
    """
    try:
        text = _read(os.path.join(change_dir, "timeline.jsonl"))
    except OSError:
        return {}
    open_at, seconds = {}, {}
    for line in text.split(chr(10)):
        try:
            ev = json.loads(line)
        except ValueError:
            continue
        if not isinstance(ev, dict) or not isinstance(ev.get("ts"), (int, float)):
            continue
        ref = ev.get("span")
        if ev.get("ev") == "start" and ev.get("kind") == "task":
            open_at[ref] = ev["ts"]
        elif ev.get("ev") == "stop" and ref in open_at:
            seconds[ref] = seconds.get(ref, 0) + max(0, ev["ts"] - open_at.pop(ref))
    return {ref: _num(round(s / 60.0, 1)) for ref, s in seconds.items()}


def task_file(change_dir):
    """(path, lean) of the file holding the change's tasks, or (None, False)."""
    p = os.path.join(change_dir, "tasks.md")
    if os.path.isfile(p):
        return p, False
    p = os.path.join(change_dir, "change.md")
    if os.path.isfile(p):
        return p, True
    return None, False


def read_tasks(change_dir):
    """(tasks, issues): tasks.md when present, else the Tasks section of a lean change.md."""
    path, lean = task_file(change_dir)
    if path is None:
        return [], []
    try:
        text = _read(path)
    except OSError:
        return [], []
    return parse_tasks(text, lean)


def set_marker(text, ref, marker, lean=False):
    """Text with the marker of task `ref` replaced; exactly one line changes.

    `marker` is a status name (todo, in_progress, done, failed, deferred) or the marker character.
    Raises KeyError when no task line outside fences has that ref, ValueError on a bad marker.
    """
    ch = MARKER_OF.get(marker, marker)
    if ch not in STATUS_OF:
        raise ValueError("bad marker %r" % marker)
    lines, found = task_lines(text, lean)
    for i, m in found:
        if m.group(2) == ref:
            lines[i] = lines[i][:3] + ch + lines[i][4:]
            return "\n".join(lines)
    raise KeyError("no task %s" % ref)


DONE_BY_RE = re.compile(r"^\s+- Done-By:")  # a prefix match: a CRLF line (trailing \r) matches too


def set_status(text, ref, status, done_by=None, lean=False):
    """(new text, old status) with task `ref` moved to `status` (FR-7).

    `done` with `done_by` puts `  - Done-By: <handle> via ORBIT (unverified)` directly under the task
    line, replacing an earlier Done-By line in the task's block; any other status removes it.
    The inserted line takes the task line's ending (CRLF files stay CRLF). Raises KeyError for an
    unknown ref, ValueError for a bad status or a done_by holding whitespace or a control character
    (defence in depth: callers validate the handle, but a newline here would break the line grammar).
    """
    if status not in MARKER_OF:
        raise ValueError("bad status %r" % status)
    if done_by is not None and (not done_by or any(c.isspace() or not c.isprintable() for c in done_by)):
        raise ValueError("bad done_by %r" % (done_by,))
    lines, found = task_lines(text, lean)
    for k, (i, m) in enumerate(found):
        if m.group(2) != ref:
            continue
        old = STATUS_OF.get(m.group(1), "todo")
        end = found[k + 1][0] if k + 1 < len(found) else len(lines)
        j = i + 1
        while j < end and (lines[j].strip() == "" or lines[j][:1].isspace()):
            j += 1
        block = [ln for ln in lines[i + 1:j] if not DONE_BY_RE.match(ln)]
        if status == "done" and done_by:
            eol = "\r" if lines[i].endswith("\r") else ""  # lines split on \n keep \r: CRLF stays CRLF
            block.insert(0, "  - Done-By: %s via ORBIT (unverified)%s" % (done_by, eol))
        head = lines[i][:3] + MARKER_OF[status] + lines[i][4:]
        return "\n".join(lines[:i] + [head] + block + lines[j:]), old
    raise KeyError("no task %s" % ref)
