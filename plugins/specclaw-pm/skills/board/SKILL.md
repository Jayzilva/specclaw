---
description: Use when asked for the project board, what is in a release, or where planned work stands across dev changes and non-dev items.
---

# specclaw-pm board

**First, run** `specclaw-ensure-init .specclaw` — idempotently creates `.specclaw/` if it does not exist.

1. Run `specclaw-pm board .specclaw`. It writes `BOARD.md` (inside `.git` on a change branch, the
   tracked `.specclaw/BOARD.md` on an integration branch) and prints its path.
2. Show the user the board: one table per release, then Unplanned, with dev changes and PM items side
   by side in To do / Doing / Blocked / Done, the capacity line and the totals line.
3. For a tool or a question about numbers, use `specclaw-pm board .specclaw --json` instead; it writes no
   file. Unknown hours are null, never 0.
4. Never edit `BOARD.md` by hand: it is rebuilt from `item.md`, `release.md` and each change's
   `state.json`. To move a card, change its source (`/specclaw-pm:item` for items, the specclaw
   lifecycle for changes).
