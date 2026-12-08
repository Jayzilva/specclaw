"""pm_export: the `specclaw.snapshot/1` document PSA reads (change 070, FR-1, FR-2, NFR-3).

Imported by bin/specclaw-pm; never imports the bin. The bin passes its item, change and release
readers in `readers` (a dict), so the snapshot uses the same parsing as the board.

Rules: deterministic (sorted keys via dumps(), changes by folder name, items by id, steps by change
then id, releases by natural version), unknown values are null, and no hours worked anywhere: no
Actual, no log lines, no rates, cost or tokens (NFR-3).
"""
import json
import os
import re
import sys

import pm_steps
import pm_tasks

SCHEMA = "specclaw.snapshot/1"
ID_DIR_RE = re.compile(r"^I-(\d+)(?:-|$)")
EMPTY = ("", "—", "-", "–")
REQUIRED = ("iter_items", "get_field", "get_plan", "item_title", "iter_changes", "change_title",
            "read_state", "iter_releases", "scope_list", "read_text", "parse_hours")


def _num(x):
    return int(x) if x is not None and float(x).is_integer() else x


def _val(v):
    v = (v or "").strip()
    return None if v in EMPTY else v


def _clean(v):
    v = re.sub(r"\s+#.*$", "", v).strip()
    if v.startswith("#"):
        return ""
    if len(v) >= 2 and v[0] == v[-1] and v[0] in "'\"":
        v = v[1:-1]
    return v.strip()


def read_config(specclaw_dir, read_text):
    """(project name or None, psa dict or None) from config.yaml, block-scoped.

    project: the `name:` key of the column-0 `project:` block, else a column-0 `name:`.
    psa: {"projectKey": <project_key of the column-0 psa: block or None>}, None without the block.
    """
    try:
        text = read_text(os.path.join(specclaw_dir, "config.yaml"))
    except OSError:
        return None, None
    block, project, top_name, psa = None, None, None, None
    for raw in text.split("\n"):
        if not raw.strip() or raw.lstrip().startswith("#"):
            continue
        if not raw[0].isspace():
            m = re.match(r"^([A-Za-z0-9_-]+):(.*)$", raw)
            block = m.group(1) if m and _clean(m.group(2)) == "" else None
            if m and m.group(1) == "name" and _clean(m.group(2)):
                top_name = _clean(m.group(2))
            if block == "psa" and psa is None:
                psa = {"projectKey": None}
            continue
        m2 = re.match(r"^  ([A-Za-z0-9_-]+):(.*)$", raw)
        if not m2:
            continue
        if block == "project" and m2.group(1) == "name" and _clean(m2.group(2)):
            project = _clean(m2.group(2))
        elif block == "psa" and m2.group(1) == "project_key":
            psa["projectKey"] = _clean(m2.group(2)) or None
    return project or top_name, psa


def _hours(r, raw, what, warn):
    v = _val(raw)
    if v is None:
        return None
    h = r["parse_hours"](v)
    if h is None:
        warn("%s: bad estimate %r" % (what, v))
    return _num(h)


def _releases(specclaw_dir, r):
    out, change_rel, item_rel = [], {}, {}
    for v, p in r["iter_releases"](specclaw_dir):
        t = r["read_text"](p)
        changes, items = r["scope_list"](t, "Changes"), r["scope_list"](t, "Items")
        out.append({"version": v, "target": _val(r["get_field"](t, "Target")),
                    "status": _val(r["get_field"](t, "Status")),
                    "billingMilestone": (r["get_field"](t, "Billing milestone") or "").strip().lower() == "yes",
                    "changes": changes, "items": items})
        for c in changes:
            change_rel.setdefault(c, v)
        for i in items:
            item_rel.setdefault(i, v)
    return out, change_rel, item_rel


def _items(specclaw_dir, r, item_rel, known, warn):
    out = []
    for name, p in r["iter_items"](specclaw_dir):
        t = r["read_text"](p)
        f = lambda label: _val(r["get_field"](t, label))  # noqa: E731
        iid = f("Id") or "I-%03d" % int(ID_DIR_RE.match(name).group(1))
        bill = (f("Billable") or "").lower()
        rel = item_rel.get(iid)
        if rel is None:  # same rule as the board: release.md scope first, then a known Release field
            rel = f("Release") if f("Release") in known else None
        est, _ = r["get_plan"](t)
        out.append({"id": iid, "type": f("Type"), "title": r["item_title"](t) or None,
                    "status": f("Status"), "owner": f("Owner"), "release": rel, "due": f("Due"),
                    "billable": True if bill == "yes" else False if bill == "no" else None,
                    "clientVisible": (f("Client visible") or "").lower() == "yes",
                    "estimateHours": _hours(r, est, iid, warn),
                    "links": [x.strip() for x in (f("Links") or "").split(",") if x.strip()],
                    "mode": f("Mode"), "capacity": f("Capacity")})
    return out  # iter_items is already in numeric id order


def _changes(specclaw_dir, r, change_rel, warn):
    out = []
    for name, p in r["iter_changes"](specclaw_dir):
        archived = os.path.basename(os.path.dirname(p)) == "archive"
        state = r["read_state"](p)
        state = state if isinstance(state, dict) else {}
        tasks, issues = pm_tasks.read_tasks(p)
        for msg in issues:
            warn("%s: %s" % (name, msg))
        measured = pm_tasks.measured_minutes(p)
        for t in tasks:
            if t["ref"] in measured:  # only when measured: a task with no closed span keeps its shape
                t["agentMinutesActual"] = measured[t["ref"]]
        human = None
        if pm_steps.CHANGE_RE.match(name) and os.path.isfile(pm_steps.steps_path(specclaw_dir, name)):
            done, total = pm_steps.counts(pm_steps.iter_steps(specclaw_dir, name))
            human = {"done": done, "total": total}
        out.append({"key": name, "title": r["change_title"](p), "phase": state.get("phase") or None,
                    "size": state.get("size") or None, "archived": archived,
                    "release": change_rel.get(name), "tasks": tasks, "human": human})
    out.sort(key=lambda c: (c["key"], c["archived"]))
    return out


def _steps(specclaw_dir, r, warn):
    d = os.path.join(specclaw_dir, "steps")
    out = []
    if not os.path.isdir(d):
        return out
    for fname in sorted(os.listdir(d)):
        change = fname[:-3] if fname.endswith(".md") else None
        if not change or not pm_steps.CHANGE_RE.match(change) or not pm_steps.change_dir(specclaw_dir, change):
            continue
        for s in sorted(pm_steps.iter_steps(specclaw_dir, change), key=lambda s: s["n"]):
            sid = "H%d" % s["n"]
            out.append({"change": change, "id": sid, "step": s["name"], "owner": _val(s["owner"]),
                        "status": s["status"],
                        "estimateHours": _hours(r, s["estimate"], "%s %s" % (change, sid), warn),
                        "auto": _val(s["auto"]), "by": _val(s["by"])})
    return out


def _stderr(msg):
    print("specclaw-pm: export: %s" % msg, file=sys.stderr)


def build_snapshot(specclaw_dir, readers, warn=None):
    """The snapshot dict. `readers` holds the bin's reader functions (see REQUIRED); `warn` gets
    one message per bad value (default: stderr)."""
    missing = [k for k in REQUIRED if k not in readers]
    if missing:
        raise KeyError("pm_export readers missing: %s" % ", ".join(missing))
    warn = warn or _stderr
    project, psa = read_config(specclaw_dir, readers["read_text"])
    releases, change_rel, item_rel = _releases(specclaw_dir, readers)
    known = set(x["version"] for x in releases)
    return {"schema": SCHEMA, "project": project, "psa": psa,
            "changes": _changes(specclaw_dir, readers, change_rel, warn),
            "items": _items(specclaw_dir, readers, item_rel, known, warn),
            "steps": _steps(specclaw_dir, readers, warn),
            "releases": releases}


def dumps(snapshot):
    return json.dumps(snapshot, sort_keys=True, indent=2, ensure_ascii=False) + "\n"
