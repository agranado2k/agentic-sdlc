---
id: T-271
type: ticket
title: install.sh replaces the program in a project that already has the kit
parent: agentic-sdlc
class: toil
stage: proposed
created: 2027-01-02
updated: 2027-01-02
deps: []
priority: 3
stages:
  - {stage: proposed, at: 2027-01-02T10:01Z}
---

# T-271 · install.sh replaces the program in a project that already has the kit

## Behaviour

The kit's forwards and hooks tell a user whose program is missing or too old to run `install.sh`. That script was written for a new project, and in one that already has the kit it misleads twice. Found by T-252's review (PR 1219).

It installs the program and then always runs `agentic-sdlc bootstrap`, which refuses a repository that already holds the kit's files. So a good replacement ends with a refusal and a failing status. It also always installs to `~/.local/bin`, and says something only when that directory is not on `PATH`. When an older program stands earlier on `PATH`, such as one cargo installed, that one stays in use and nothing says so.

- In a repository that already holds the kit, `install.sh` installs the program, runs no bootstrap, says so, and ends 0. What it says before it asks for the yes matches what it will do.
- In a new, empty repository it does what it does today.
- After installing, when `agentic-sdlc` on `PATH` is another file than the one just installed, it names both paths and says which one will run. It deletes and overwrites nothing outside its own directory.
- The checks it makes today, the yes, the checksum and the refusals, do not change.

T-108's acceptance tests are approved. IF one of them cannot pass with this rule, THEN the build stops and the operator approves the change to it first.

## Acceptance

- In the installer's suite, with a stubbed release: in a repository that holds the kit, the program is replaced, bootstrap is not run and the script ends 0. It goes red on today's script.
- With an older program earlier on `PATH`, the output names both files. It goes red on today's script.
- In a new repository the script still bootstraps, and ends with bootstrap's own status.

Tier: implementer
Confidence: high
Class: toil
Label: none
Risk: high security
Risk-confidence: medium
