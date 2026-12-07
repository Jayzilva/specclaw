---
description: Use when connecting a specclaw repo to a One Global Portal PSA project, or when its board sync or pre-commit snapshot hook needs setting up.
---

# specclaw-psa link

**First, run** `specclaw-ensure-init .specclaw` — idempotently creates `.specclaw/` if it does not exist.

Connect this repo to its One Global Portal PSA project. After this, the repo's `.specclaw/` files are
the source for the PSA board: PSA reads `.specclaw/sync/snapshot.json` at every pushed commit, and
ORBIT writes back by committing.

1. Ask for the PSA URL and the project key. Never ask for or store a token in the repo.
2. Run `specclaw-psa link .specclaw --url <url> --project <KEY>`. It writes the `psa:` block and sets
   `pm.time.store: psa`, so hours go to PSA (role-scoped: a PM sees all entries, a developer only
   their own) and never into git. It also trusts the URL's host for this user in
   `~/.onegp/psa-hosts`; `time` sends the token only to trusted hosts.
3. Run `specclaw-pm export .specclaw` to write the first snapshot.
4. Run `specclaw-psa hook install .specclaw` so every commit that touches `.specclaw/` restages a
   fresh snapshot.
5. Tell the user to:
   - put their personal token in `~/.onegp/psa-token` (issued in One Global Portal)
   - add `specclaw-psa check .specclaw` to CI
   - commit `config.yaml` and `sync/snapshot.json`
