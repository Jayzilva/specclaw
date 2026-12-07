"""pm_apply: `specclaw-pm apply` — a bounded batch of planning ops, all or nothing (change 070,
FR-4..FR-6, FR-8, NFR-2, NFR-4).

Imported by bin/specclaw-pm; never imports the bin. The bin rebinds Usage and Refused below to its own
classes (as it does for pm_steps), and passes the command functions in a `handlers` map, so every
rule (done checks, who-may-tick, name validators) lives in one place and apply cannot drift from the
CLI.

Flow: validate the whole document and every op's shape -> copy <dir> to a staging dir -> run each op's
handler there -> regenerate the snapshot in staging when <dir>/sync/ exists -> compare bytes ->
dry run: print a unified diff; otherwise copy each changed file back atomically. Any failure leaves
<dir> byte-identical (the staging dir is discarded).
"""
import argparse
import contextlib
import difflib
import io
import os
import re
import shutil
import sys
import tempfile

import pm_steps


class Usage(Exception):
    """Invalid input: exit 2. The bin rebinds this to its own Usage."""


class Refused(Exception):
    """A check refused the op: exit 1. The bin rebinds this to its own Refused."""


HANDLE_RE = re.compile(r"^@[A-Za-z0-9._-]+$")
EXCLUDE_DIRS = ("worktrees", ".lock", "review-memory")
ITEM_STATUSES = ("todo", "doing", "blocked")
TASK_STATUSES = ("todo", "in_progress", "done")


# ---------------------------------------------------------------------------
# field checks: each returns the normalised value or raises Usage
# ---------------------------------------------------------------------------

def _str(v, field):
    if not isinstance(v, str) or not v.strip():
        raise Usage("%s must be a non-empty string" % field)
    return v


def _change(v, field):
    v = _str(v, field)
    if not pm_steps.CHANGE_RE.match(v) or v == "archive":
        raise Usage("bad change name %r (use [A-Za-z0-9][A-Za-z0-9._-]*)" % v)
    return v


def _hours(v, field):
    if isinstance(v, bool) or not isinstance(v, (str, int, float)):
        raise Usage("%s must be a string like 4h or a number of hours" % field)
    return v if isinstance(v, str) else "%gh" % v


def _yes_no(v, field):
    if isinstance(v, bool):
        return "yes" if v else "no"
    if v in ("yes", "no"):
        return v
    raise Usage("%s must be true, false, \"yes\" or \"no\"" % field)


def _links(v, field):
    if isinstance(v, str):
        v = [v]
    if not isinstance(v, list) or not all(isinstance(x, str) for x in v):
        raise Usage("%s must be a list of strings" % field)
    return v


def _capacity(v, field):
    if isinstance(v, bool) or not isinstance(v, (str, int, float)):
        raise Usage("%s must be a percent like \"10%%\"" % field)
    return v if isinstance(v, str) else "%g%%" % v


def _one_of(values):
    def check(v, field):
        if v not in values:
            raise Usage("%s must be one of: %s" % (field, ", ".join(values)))
        return v
    return check


# ---------------------------------------------------------------------------
# runners: build a Namespace, call the existing command, return the ref for the ok line
# ---------------------------------------------------------------------------

def _call(func, **kw):
    buf = io.StringIO()
    with contextlib.redirect_stdout(buf):
        func(argparse.Namespace(**kw))
    return buf.getvalue().strip()


def _run_item_new(h, d, op, who):
    name = _call(h["item_new"], dir=d, type=op["type"], title=op["title"], release=op.get("release"),
                 owner=op.get("owner"), due=op.get("due"), estimate=op.get("estimate"),
                 billable=op.get("billable"), link=op.get("links") or [], mode=op.get("mode"),
                 capacity=op.get("capacity"))
    m = re.match(r"^(I-\d+)", name.splitlines()[-1] if name else "")
    return m.group(1) if m else name


def _run_item_status(h, d, op, who):
    _call(h["item_set"], dir=d, id=op["id"], field="status", value=op["status"])
    return op["id"]


def _run_item_close(h, d, op, who):
    _call(h["item_close"], dir=d, id=op["id"], force=None)
    return op["id"]


def _run_item_drop(h, d, op, who):
    _call(h["item_drop"], dir=d, id=op["id"], reason=op["reason"])
    return op["id"]


def _run_step_add(h, d, op, who):
    sid = _call(h["step_add"], dir=d, change=op["change"], step=op["step"], owner=op.get("owner"),
                estimate=op.get("estimate"))
    return "%s:%s" % (op["change"], sid)


def _step_mark(key):
    def run(h, d, op, who):
        _call(h[key], dir=d, change=op["change"], step=op["id"], who=who)
        return "%s:%s" % (op["change"], op["id"])
    return run


def _release_edit(key):
    def run(h, d, op, who):
        _call(h[key], dir=d, version=op["version"], name=op["name"])
        return "%s:%s" % (op["version"], op["name"])
    return run


def _run_task_status(h, d, op, who):
    """FR-7: move one T<n> task of a live change; never adds or removes tasks."""
    import pm_tasks
    cdir = pm_steps.change_dir(d, op["change"])
    if cdir is None:
        raise Usage("no change %s" % op["change"])
    if os.path.basename(os.path.dirname(cdir)) == "archive":
        raise Refused("%s is archived; its tasks are closed" % op["change"])
    path, lean = pm_tasks.task_file(cdir)
    if path is None:
        raise Usage("%s has no tasks.md or change.md" % op["change"])
    with open(path, encoding="utf-8", newline="") as f:
        text = f.read()
    try:
        new, old = pm_tasks.set_status(text, op["ref"], op["status"], done_by=who, lean=lean)
    except KeyError:
        raise Usage("%s has no task %s" % (op["change"], op["ref"]))
    if old in ("failed", "deferred") and op["status"] == "done":
        raise Refused("%s:%s is %s; it can only move to todo or in_progress" % (op["change"], op["ref"], old))
    if new != text:  # staging copy: a plain write; copy-back to the real tree is the atomic step
        with open(path, "w", encoding="utf-8", newline="") as f:
            f.write(new)
    return "%s:%s" % (op["change"], op["ref"])


# op -> (required {field: check}, optional {field: check}, runner). A runner of None is a reserved op:
# it validates but refuses to run.
OPS = {
    "item.new": ({"type": _str, "title": _str},
                 {"release": _str, "owner": _str, "due": _str, "estimate": _hours,
                  "billable": _yes_no, "links": _links, "mode": _str, "capacity": _capacity},
                 _run_item_new),
    "item.status": ({"id": _str, "status": _one_of(ITEM_STATUSES)}, {}, _run_item_status),
    "item.close": ({"id": _str}, {}, _run_item_close),
    "item.drop": ({"id": _str, "reason": _str}, {}, _run_item_drop),
    "step.add": ({"change": _change, "step": _str}, {"owner": _str, "estimate": _hours}, _run_step_add),
    "step.start": ({"change": _change, "id": _str}, {}, _step_mark("step_start")),
    "step.block": ({"change": _change, "id": _str}, {}, _step_mark("step_block")),
    "step.tick": ({"change": _change, "id": _str}, {}, _step_mark("step_tick")),
    "release.add": ({"version": _str, "name": _str}, {}, _release_edit("release_add")),
    "release.remove": ({"version": _str, "name": _str}, {}, _release_edit("release_remove")),
    "task.status": ({"change": _change, "ref": _str, "status": _one_of(TASK_STATUSES)}, {}, _run_task_status),
}


def validate_op(op):
    """Normalised copy of one op, or Usage. Never touches the filesystem."""
    if not isinstance(op, dict):
        raise Usage("an op must be an object")
    name = op.get("op")
    if not isinstance(name, str) or not name:
        raise Usage("missing \"op\"")
    if name.startswith("change."):
        raise Usage("change ops are not allowed (apply never creates or edits changes)")
    if name not in OPS:
        raise Usage("unknown op %r; allowed: %s" % (name, ", ".join(sorted(OPS))))
    required, optional, _run = OPS[name]
    unknown = sorted(k for k in op if k != "op" and k not in required and k not in optional)
    if unknown:
        raise Usage("unknown field(s): %s" % ", ".join(unknown))
    out = {"op": name}
    for k, check in required.items():
        if k not in op or op[k] is None:
            raise Usage("missing field %r" % k)
        out[k] = check(op[k], k)
    for k, check in optional.items():
        if op.get(k) is not None:
            out[k] = check(op[k], k)
    return out


def validate_doc(doc):
    """(on_behalf_of, request, [(index, op-or-Usage)]). Document errors raise Usage."""
    if not isinstance(doc, dict):
        raise Usage("ops document must be a JSON object")
    unknown = sorted(k for k in doc if k not in ("on_behalf_of", "request", "ops"))
    if unknown:
        raise Usage("unknown top-level field(s): %s" % ", ".join(unknown))
    who = doc.get("on_behalf_of")
    if not isinstance(who, str) or not HANDLE_RE.match(who):
        raise Usage("on_behalf_of must be a handle like @dev-a, got %r" % (who,))
    req = doc.get("request")
    if not isinstance(req, str) or not req.strip():
        raise Usage("request must be a non-empty string")
    ops = doc.get("ops")
    if not isinstance(ops, list) or not ops:
        raise Usage("ops must be a non-empty list")
    return who, req, ops


# ---------------------------------------------------------------------------
# staging tree: copy, walk, compare, copy back
# ---------------------------------------------------------------------------

def _ignore(path, names):
    return [n for n in names
            if n.endswith(".jsonl") or (n in EXCLUDE_DIRS and os.path.isdir(os.path.join(path, n)))]


def _walk(root):
    """{relative path (os.sep): absolute path} of every included file under root."""
    out = {}
    for base, dirs, files in os.walk(root):
        skip = set(_ignore(base, dirs + files))
        dirs[:] = sorted(x for x in dirs if x not in skip)
        for f in files:
            if f not in skip:
                p = os.path.join(base, f)
                out[os.path.relpath(p, root)] = p
    return out


def _read_bytes(path):
    with open(path, "rb") as f:
        return f.read()


def _copy_back(src, dst):
    d = os.path.dirname(dst)
    os.makedirs(d, exist_ok=True)
    try:
        mode = os.stat(dst).st_mode & 0o7777
    except OSError:
        mode = (os.stat(src).st_mode & 0o7777) | 0o644
    data = _read_bytes(src)
    fd, tmp = tempfile.mkstemp(prefix=".specclaw-pm-", dir=d)
    try:
        with os.fdopen(fd, "wb") as f:
            f.write(data)
        os.replace(tmp, dst)
        os.chmod(dst, mode)
    except BaseException:
        if os.path.exists(tmp):
            os.unlink(tmp)
        raise


def _diff(rel, shown, old, new):
    a = old.decode("utf-8", "replace").splitlines(True) if old is not None else []
    b = new.decode("utf-8", "replace").splitlines(True)
    lines = difflib.unified_diff(a, b, "a/" + shown if old is not None else "/dev/null", "b/" + shown)
    out = []
    for ln in lines:
        out.append(ln if ln.endswith("\n") else ln + "\n\\ No newline at end of file\n")
    return "".join(out)


def _scrub(msg, stage, real):
    for s in (stage, stage.replace(os.sep, "/")):
        msg = msg.replace(s, real)
    return msg


# ---------------------------------------------------------------------------
# entry point
# ---------------------------------------------------------------------------

def apply(specclaw_dir, ops_doc, handlers, dry_run=False, out=None):
    """Run the batch. Returns 0, 1 (an op refused) or 2 (an op invalid); document errors raise Usage."""
    out = out or sys.stdout
    if not os.path.isdir(specclaw_dir):
        raise Usage("no such directory: %s" % specclaw_dir)
    who, _req, raw_ops = validate_doc(ops_doc)
    ops = []
    for i, raw in enumerate(raw_ops):  # the whole batch is checked before anything runs
        name = raw.get("op") if isinstance(raw, dict) else None
        try:
            ops.append(validate_op(raw))
        except Usage as e:
            print("op %d %s: %s" % (i, name or "?", e), file=sys.stderr)
            return 2

    real = os.path.abspath(specclaw_dir)
    root = os.path.dirname(real)  # printed paths are relative to the repo root
    tmp = tempfile.mkdtemp(prefix="specclaw-apply-")
    try:
        stage = os.path.join(tmp, ".specclaw")
        shutil.copytree(real, stage, ignore=_ignore)
        refs = []
        for i, op in enumerate(ops):
            runner = OPS[op["op"]][2]
            try:
                if runner is None:
                    raise Usage("%s is not implemented yet" % op["op"])
                refs.append(runner(handlers, stage, op, who))
            except Usage as e:
                print("op %d %s: %s" % (i, op["op"], _scrub(str(e), stage, specclaw_dir)), file=sys.stderr)
                return 2
            except Refused as e:
                print("op %d %s: %s" % (i, op["op"], _scrub(str(e), stage, specclaw_dir)), file=sys.stderr)
                return 1
            except Exception as e:  # noqa: BLE001  anything else is a refusal; the tree is untouched
                print("op %d %s: error: %s" % (i, op["op"], _scrub(str(e), stage, specclaw_dir)),
                      file=sys.stderr)
                return 1
        if os.path.isdir(os.path.join(stage, "sync")) and handlers.get("export"):
            handlers["export"](stage)  # FR-8: the snapshot lands in the same commit

        before, after = _walk(real), _walk(stage)
        gone = sorted(set(before) - set(after))
        if gone:
            print("apply: refusing, a file disappeared in staging: %s" % gone[0].replace(os.sep, "/"),
                  file=sys.stderr)
            return 1
        changed = []
        for rel in sorted(after, key=lambda r: r.replace(os.sep, "/")):
            new = _read_bytes(after[rel])
            old = _read_bytes(before[rel]) if rel in before else None
            if new != old:
                changed.append((rel, old, new))

        for i, op in enumerate(ops):
            out.write("ok %d %s %s\n" % (i, op["op"], refs[i]))
        shown = {rel: os.path.relpath(os.path.join(real, rel), root).replace(os.sep, "/")
                 for rel, _o, _n in changed}
        if dry_run:
            for rel, old, new in changed:
                out.write(_diff(rel, shown[rel], old, new))
            return 0
        for rel, _old, _new in changed:
            _copy_back(after[rel], os.path.join(real, rel))
        for rel, _old, _new in changed:
            out.write("changed: %s\n" % shown[rel])
        return 0
    finally:
        shutil.rmtree(tmp, ignore_errors=True)
