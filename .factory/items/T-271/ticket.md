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

- A repository already holds the kit when the `VERSION` file at its top level names a shared-layer version, the reading the program makes of a project. There `install.sh` installs the program, runs no bootstrap, says so, and ends 0. What it says before it asks for the yes matches what it will do.
- Anywhere else it does what it does today: it runs bootstrap, and ends with bootstrap's status.
- After installing, when `agentic-sdlc` on `PATH` is another file than the one just installed, it names both paths and says which one will run. It deletes and overwrites nothing outside its own directory.
- The checks it makes today, the yes, the checksum and the refusals, do not change.
- `docs/specs/distribution.md` states the new rule. The installer's own rules, R6 to R11 of PRD-17, never joined that file; they join it with this one, and R10 says where bootstrap still runs.

The operator approved T-108's acceptance tests, and none of them runs the installer where the kit already is. They pass unchanged. IF one cannot, THEN the build stops and the operator approves the change to it first.

## Acceptance

- In `tests/install-edges.test.sh`, with a stubbed release: in a repository that holds the kit, the program is replaced, bootstrap is not run and the script ends 0. The text before the question does not say that it runs bootstrap, and the output says that bootstrap was not run. It goes red on today's script.
- With an older program earlier on `PATH`, the output names both files and says which one will run, and the older file is left as it was. With no other program earlier on `PATH`, the output names no second one. The first case goes red on today's script.
- In a new repository, and in one whose `VERSION` file names no shared-layer version, the script still runs bootstrap and ends with its status.

Tier: implementer
Confidence: high
Class: toil
Label: none
Risk: high security
Risk-confidence: medium
