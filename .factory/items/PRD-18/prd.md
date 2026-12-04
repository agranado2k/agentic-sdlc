---
id: PRD-18
type: prd
title: Port the remaining kit tools to the Rust program, wave by wave
parent: D-05
stage: draft
created: 2026-12-04
updated: 2026-12-04
stages:
  - {stage: draft, at: 2026-12-04T21:53Z}
---

# PRD-18 · Port the remaining kit tools to the Rust program, wave by wave

## 1. Objective

Move every sh tool the kit ships, from its guards and gates to bootstrap, into the `agentic-sdlc` program one tool at a time, each behind its existing suite run unchanged and its sh body deleted in the same release, so that the kit's whole codebase can be measured by mutation testing and CRAP, while every skill, hook and consumer keeps calling the same command lines (D-05, operator, 2026-12-04).

## 2. Problem Statement

PRD-17 ships the program and ports its first tool, the trace writer. About thirty sh tools remain: the guards and gates, the trace's readers, the risk rule, ruling recorder and landing script, the tier resolver and dispatchers, the broker, the adapter's hooks and git hooks, and bootstrap, some 24,000 lines in all. While they stay in sh, the code that judges every change in the kit is the one part no mutation tester or CRAP scorer can measure (D-05 research.md, S-2, S-4), and the operator's criterion that the kit's own code be mutation-tested is unmet. The port must not break anything on the way: skills, hooks, CI and consumers call these tools by their sh command lines, and their suites are the kit's only statement of what each tool does.

## 3. Solution

- **One tool at a time, in waves.** The tools are ported in an order set by what D-05's later PRDs touch next: guards and gates first (PRD 4 adds modes to them, PRD 5 measures them), then the trace's readers (PRDs 7 to 10 change the trace), then the chain's judges and landing (risk rule, ruling recorder, lane, landing script), then the resolver, dispatchers and broker, then the hooks and bootstrap. A PRD that has to change an sh tool before its wave ports it first, inside its own tickets, and this PRD skips it.
- **The same command line.** A ported tool's sh file becomes a one-line forward to the program, so `sh scripts/<tool>.sh …` still works for every caller. Its suite runs unchanged and is the referee: a port that needs its suite changed is not a port.
- **Deleted in the same release.** The sh body goes in the release that ships the Rust one; no tool has two live implementations.
- **Policy files keep their format.** The program reads the kit's policy files, which hold only variable assignments, as the shell would; anything else in one fails closed, naming the file and the line.
- **An inventory says where each tool stands.** One data file lists every tool as `sh` or `rust`, and a suite fails when a tool listed `rust` still carries an sh body, or a shipped sh tool is missing from the list.
- **Measured at the end.** When the last wave lands, crapper and mutator run on the program's code, on demand, and the first whole-kit scores are recorded. The Node docs harness stays in Node: mutator already covers it (operator, 2026-12-04).

## 4. User Stories

1. As the operator, I want the kit's tools moved into Rust behind their existing suites, so that the code judging every change can itself be mutation-tested and CRAP-scored.
2. As a skill, hook or consumer calling a kit tool, I want its command line, output and exit status unchanged by the port, so that nothing I do has to change.
3. As the operator, I want to see which tools are ported and which are not, so that I know when the kit is fully measurable.
4. As a consumer with my own policy files, I want the program to read them as the shell did, and to refuse loudly what it cannot read, so that a port never changes a policy silently.

## 5. Scenarios

**UC1 — Port one tool.**
Actor: an implementing session working a port ticket. Goal: the tool in Rust, its suite green and unchanged.
1. The session picks `scripts/vocab.sh` from the guards-and-gates wave in the inventory.
2. It implements `agentic-sdlc vocab` with the same arguments, streams and exit statuses.
3. It replaces `scripts/vocab.sh` with a one-line forward to the program, and marks the tool `rust` in the inventory.
4. It runs `sh tests/vocab.test.sh` and `sh tests/vocab-policy.test.sh`, unchanged, and both pass.
5. The tool's port ships in a shared-layer release, with its `UPDATING.md` entry and migration.

Extensions:
4a. A suite fails: the port is not done. The suite is never edited to pass; a behaviour the suite does not cover and the port changed is reported as a finding, not fixed by changing the test.
1a. A later PRD needs to change a tool before its wave: that PRD ports it first, and this PRD's wave skips it.

*Accept:* for each ported tool, its existing suites pass with zero changes to any file under `tests/` in the porting diff, and the inventory lists it `rust`.

**UC2 — A caller runs a ported tool.**
Actor: a skill, hook or CI job. Goal: the same result as before the port.
1. `/to-tickets` runs `sh scripts/vocab.sh 'Tier: implementer'`.
2. The forward runs `agentic-sdlc vocab 'Tier: implementer'`.
3. The output and exit status are what the sh tool gave.

Extensions:
2a. The program is not installed: the forward prints one line naming the install command, exits non-zero, and does nothing else.

*Accept:* the forward passes its arguments, standard input and exit status through unchanged, and with no program installed prints the install line and exits non-zero.

**UC3 — Read a policy file.**
Actor: a ported tool. Goal: the same policy values the shell would have read.
1. The ported tier resolver reads `scripts/agents.config.sh`.
2. It reads each assignment, with the shell's quoting rules for single and double quotes and no expansion beyond what the file's own values need.
3. It resolves the tier exactly as the sh resolver did.

Extensions:
2a. The file holds a line that is not a comment, a blank or an assignment (a function, a command, an `if`): the tool fails closed with one line naming the file and the line number.

*Accept:* every policy file the kit ships reads to the same values in the program as when sourced by sh, and a fixture policy file holding a command makes the tool fail closed naming that line.

**UC4 — Measure the whole kit.**
Actor: the operator. Goal: the kit's first whole-codebase mutation and CRAP scores.
1. The last wave lands; the inventory lists every tool `rust`.
2. The operator runs the kit's measurement command.
3. crapper scores every function of the program, and mutator mutates it, both on demand and never as a gate.
4. The scores are recorded in the diary as the kit's first whole-codebase baseline.

*Accept:* the measurement command runs crapper and mutator on the program's code and prints both scores; the baseline is in the diary.

**UC5 — See where the port stands.**
Actor: the operator. Goal: the tools left to port.
1. The operator reads the inventory, or runs its suite.
2. It lists each tool, its wave and `sh` or `rust`.

Extensions:
2a. A tool listed `rust` still carries an sh body, or a shipped sh tool is missing from the inventory: the suite fails naming it.

*Accept:* the inventory suite passes on the kit as it stands and fails on a fixture tree with a `rust` tool that has an sh body, and on one with an unlisted sh tool.

## 6. Requirements

Area: port

R1. WHEN a tool is ported, its existing suites SHALL pass with no file under `tests/` changed in the porting diff. [UC1 4]
R2. WHEN a tool is ported, its sh file SHALL become a forward to the program with the same command line, and its sh body SHALL be removed in the same release. [UC1 3, 5]
R3. The forward SHALL pass its arguments and standard input to the program, and SHALL exit with the program's exit status and print its streams unchanged. [UC2 2, 3]
R4. IF the program is not installed, THEN a forward SHALL print one line naming the install command and exit non-zero, doing nothing else. [UC2 2a]
R5. The program SHALL read a policy file's comments, blanks and variable assignments to the values sh sourcing gives them. [UC3 2, 3]
R6. IF a policy file holds any other line, THEN the reading tool SHALL fail closed with one line naming the file and the line number. [UC3 2a]
R7. The kit SHALL keep one inventory listing every sh tool it ships with its wave and its state, `sh` or `rust`. [UC5 2]
R8. IF a tool the inventory lists as `rust` still carries an sh body, or a shipped sh tool is missing from the inventory, THEN the inventory suite SHALL fail naming it. [UC5 2a]
R9. WHEN every tool in the inventory is `rust`, the kit's measurement command SHALL run crapper and mutator on the program's code and print both scores, on demand and never as a gate. [UC4 2, 3]
R10. WHEN a wave that ports the resolver, a dispatcher or the broker lands, the review replay's verdict on the fixed test set against the run before the wave SHALL NOT be `worse`. [UC1 5]

## 7. Implementation Decisions

- **One PRD, waves as tickets.** The operator chose one PRD for the whole port, cut into tickets in waves, over one PRD per group (operator, 2026-12-04). `/to-tickets` cuts this PRD wave by wave: the first cut covers the inventory and the guards-and-gates wave, and each later cut is run when the wave before it has landed, so the pace PRD-17 shows can reshape the later waves.
- **Wave order.** (1) guards and gates: the pairing guard, the acceptance guard, the vocabulary checker, the coverage check, the check-table check, the stamp reader, the policy reader, the failure signature, the guards library; (2) the trace's readers; (3) the risk rule, the ruling recorder, the landing script and the lane's policy reading; (4) the tier resolver, the agent and skill dispatchers, the broker, the budget library and the lens slicer; (5) the git hooks, the adapter's hooks, the worktree cleanup, the task contract, the catalogue check, the docs gate's sh wrapper and its POSIX fallback, and bootstrap last.
- **The forward is the command line.** Callers never change: every `sh scripts/<tool>.sh` stays a valid command, now a forward. A later decision may retire the forwards; this PRD keeps them.
- **Policy files keep their sh format.** The program reads only the assignment subset, which every policy file the kit ships uses today; anything else fails closed. Changing the format is not part of this PRD.
- **Each port that touches a shared-layer file is a release**, under the kit's release rule: a minor bump, its `UPDATING.md` entry, its migration in the program (PRD-17), and its tag. Two such tickets never share a frontier.
- **The Node docs harness stays in Node** (operator, 2026-12-04): mutator covers JavaScript, and the harness has no sh to port beyond its wrapper.

## 8. Testing Decisions

A good test here is the tool's own existing suite, run unchanged: it states the tool's behaviour from outside, and the port is judged by it alone. The seams, proposed to the operator on 2026-12-04, who answered the PRD's two scope questions on them without changing them:

1. **Each tool's existing suites, unchanged**, against the forward (R1 to R3). The porting diff touches no file under `tests/`, which the PR's check table states.
2. **One new suite for the forward and the inventory**: the forward with the program absent (R4), a policy file read by sh and by the program to the same values and a fixture with a command line in it failing closed (R5, R6), and the inventory against the tree and two broken fixture trees (R7, R8).
3. **The review replay** on the fixed test set before and after each wave that ports the resolver, a dispatcher or the broker, its verdict recorded in the wave's PR (R10).
4. **crapper and mutator** run once on the whole program when the last wave lands, their first scores recorded in the diary (R9); a suite asserts the measurement command runs both and never runs from a gate.

Prior art: every suite under `tests/`; `tests/self-host.test.sh` (the kit keeps its own rules, bootstrap strips kit-only files); `scripts/mutation.kit.sh` (measurement on demand, never a gate).

## 9. Alternatives Considered

- **One PRD per group of tools.** Smaller PRDs, each one `/to-tickets` run, but the operator chose one PRD cut in waves (operator, 2026-12-04).
- **Port the Node docs harness too.** One language for everything, but mutator already measures JavaScript and the port would buy nothing the operator asked for (operator, 2026-12-04).
- **Keep sh and Rust side by side until the end.** Rejected in D-05: every change made twice, and the copies drift (operator, 2026-12-04, Q9).
- **Rewrite the tools with new behaviour while porting.** Rejected: a port that changes behaviour cannot be judged by the existing suite, and a behaviour change is its own ticket (the kit's refactor/behaviour separation).

## 10. Out of Scope

- Porting the Node docs harness: *never* in D-05 (operator, 2026-12-04).
- Retiring the sh forwards so callers call the program directly: *later*, reopened once every tool is `rust` and a release has run on them.
- Changing a policy file's format: *later*, reopened when a policy needs more than assignments.
- Making CRAP or mutation a gate: D-05 PRD 5 decides that for the diff; whole-kit scores here are measurement only.

## 11. Open Issues

- **Whether ported tools reach consumers one release at a time.** The problem: each wave that ports a shared-layer tool is a release consumers must take with the program installed; PRD-17's open issue on when consumers must install the program decides whether these releases reach consumers as they land or are held kit-only. The options: follow PRD-17's answer as it stands. The next step: PRD-17's first ticket, a question to the operator; this PRD's first wave waits on it.

## 12. Further Notes

- Depends on PRD-17 (D-05 PRD 2): the program, its release and its migration code. Runs in parallel with D-05 PRDs 4 to 10; a PRD that changes an sh tool ports it first (D-05 decisions.md, Q10).
- The tools and their sizes, as of 2026-12-04: about 30 sh tools and hooks, some 24,000 lines; the largest are the trace (3,594 lines, its writer ported by PRD-17), bootstrap (1,646), the skill dispatcher (1,581), the agent dispatcher (1,380), the landing script (1,319), the adapter's hook library (1,286) and the vocabulary checker (1,218).
- Ids: the area `port` has no living spec, and no PRD not yet `done` uses `Area: port`, so the ids are plain `R1` to `R10`. The first ticket that covers one creates `docs/specs/port.md`, keeping these numbers.
