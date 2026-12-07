---
description: Use when tracking the human work on a change (requirements, reviews, QA, UAT, deployment, configuration, debugging, documentation, monitoring) or logging hours against it.
---

# specclaw-pm steps

**First, run** `specclaw-ensure-init .specclaw` — idempotently creates `.specclaw/` if it does not exist.

The agent builds; people still gather requirements, review, test, deploy and monitor. Each change
gets one checklist, `.specclaw/steps/<change>.md`, so every hour of human work on it has a place.
It is **tracking only**: no step ever blocks a specclaw command. Every write goes through
`specclaw-pm steps`; never edit the file by hand.

| Intent | Command |
|---|---|
| start a checklist | `specclaw-pm steps init .specclaw <change> [--profile P]` |
| add a step | `specclaw-pm steps add .specclaw <change> <step> [--owner @h] [--estimate 3h]` |
| skip a step | `specclaw-pm steps skip .specclaw <change> <H> "<reason>"` |
| change owner or estimate | `specclaw-pm steps set .specclaw <change> <H> owner\|estimate <value>` |
| reset a step to todo (also unskips) | `specclaw-pm steps set .specclaw <change> <H> status todo --who @h` |
| begin, block, finish | `specclaw-pm steps start\|block\|tick .specclaw <change> <H> --who @h` |
| log hours | `specclaw-pm steps log .specclaw <change> <H> <hours> "<note>" --who @h [--date D]` |
| apply automatic ticks | `specclaw-pm steps sync .specclaw <change>` |
| look | `specclaw-pm steps show .specclaw <change>` |

- **Profile.** `init` picks the profile named like the change's size (spike, bounded, architectural)
  unless the user names one. Profiles live in `pm.steps.profiles` and differ per project. After `init`,
  show the list and ask once which steps to skip, add or reassign.
- **Who may tick** is a project setting, `pm.steps.tick`: `any`, `owner` (only the step's owner) or
  `listed` (the owner or a handle in `pm.steps.allowed`). Always pass the person doing the work as
  `--who`. When the CLI refuses, tell the user which rule stopped it. It records who did the work; it
  is not a login check.
- **Automatic steps.** Planning ticks when the tasks are written, code review when verify passes, peer
  review moves to doing on a raised PR and to done on merge. They only move forward and never change a
  step a person ticked. Hours can still be logged on them.
- Hours accept `2h`, `1.5 h`, `45m`, `45 min`. A change's actual hours on the board are the sum of its
  steps' logged hours.
