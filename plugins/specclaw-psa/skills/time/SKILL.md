---
description: Use when someone wants to log hours worked on a change, a human step, a dev task or a PM item to One Global Portal PSA.
---

# specclaw-psa time

**First, run** `specclaw-ensure-init .specclaw` — idempotently creates `.specclaw/` if it does not exist.

Hours are kept in PSA, not in git, so each person's entries follow PSA's roles. This skill turns a
sentence like "4h on configuration and about 3h setting up environments" into entries.

1. **Split** the sentence into entries: hours, what the work was, and the date (default today). Ask
   when hours are vague ("about 3h") rather than guessing.
2. **Resolve each target** against the local files:
   - a human step: `specclaw-pm steps show .specclaw <change>` → `<change>:H<n>`
   - a dev task → `<change>:T<n>`
   - a PM item: `specclaw-pm item list .specclaw` → `I-NNN`

   Show the match and confirm it. When nothing fits, offer to create an item
   (`specclaw-pm item new .specclaw other "<title>"`) or a step (`specclaw-pm steps add …`) first.
3. **Log** each entry: `specclaw-psa time .specclaw <hours> "<note>" --on <target> [--date YYYY-MM-DD]`,
   with a unit on the hours (`4h`, `1.5h`, `45m`) and a one-line note.
4. **If the command exits 1,** show its message as is. It names the fix: link the repo, add the token
   file, or ask a PM for access. Never print or read the token yourself.
