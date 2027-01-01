---
id: PRD-20
type: prd
title: "Evidence on the diff: CRAP and mutation"
parent: D-05
stage: approved
created: 2026-12-05
updated: 2026-12-05
stages:
  - {stage: draft, at: 2026-12-05T16:21Z}
  - {stage: review, at: 2026-12-05T16:51Z}
  - {stage: approved, at: 2026-12-05T16:51Z}
approved_by: "agranado"
approved_at: 2026-12-05T16:51Z
---

# PRD-20 · Evidence on the diff: CRAP and mutation

## 1. Objective

Score every pull request's changed code with crapper (CRAP per function) and mutator (surviving mutants), as two gates on PRD-19's modes that start in `observe`, with the scores in the PR's check table and the trace, and give each project a way to install the two tools for its own languages on a person's `yes`, so that a change is judged by evidence about its tests, not only by the tests passing (D-05, operator, 2026-12-04 and 2026-12-05).

## 2. Problem Statement

A green suite says the tests passed. It does not say whether they would have failed had the code been wrong, or whether the changed code is so complex and so thinly covered that a reviewer cannot trust it. The research found two cheap, diff-scoped measures for that: a mutation score on the changed lines, which is how mutation testing became practical at scale (S-26), and the CRAP score, complexity weighed against coverage per function (S-2, S-25). unclebob's crapper and mutator compute both, answer by exit code and scope themselves to the diff with `--changed` (S-2, S-4).

The kit measures neither on a diff today. Its one mutation run, `scripts/mutation.kit.sh`, runs Stryker over all the Node validators on demand and is never evidence on a PR. Consumers get no help at all: nothing tells them the tools exist, which of their languages the tools cover, or how to install them.

## 3. Solution

- **Two gates on the diff.** `crap-diff` would block when a changed function scores above 30, crapper's own threshold; `mutation-diff` would block when a mutant survives in the changed code. Both run on PRD-19's modes and start in `observe`; the operator promotes each through `gate report`.
- **One wrapper.** `agentic-sdlc evidence crap|mutation --base <ref>` runs the tool on the change since the base (crapper's `--changed` takes no base: it reads the uncommitted change, so the wrapper sets that up away from the caller's checkout; T-157), turns its output into one line per function or per mutant, and records one `evidence.crap` or `evidence.mutation` trace event with the scores. It is a new tool, so it is written in Rust from the start (D-05's port rule).
- **A cap on cost.** A mutation run stops at a mutant limit and a time limit set in the evidence policy, 50 mutants and 10 minutes to start. A run that hits either records `capped`, which never counts as a pass.
- **Evidence in the PR.** `/implement` puts both results in the PR body's check table, as `crap` and `mutation` rows, and the check-table reader accepts them.
- **The tools, installed on a yes.** `agentic-sdlc evidence install` finds the project's languages, lists for each the tools that cover it at the versions the evidence policy pins, shows the commands it would run, and runs nothing before the person answers `yes`. An agent that meets the question stops for its human. A missing tool is never a pass: the gate records `unavailable` and prints the install command.
- **Node validators first, in the kit.** They are the only kit code either tool covers until PRD-18 ports the rest; the whole kit's scores come from PRD-18's last wave. `scripts/mutation.kit.sh` stays as the whole-validator baseline, so its recorded history stays comparable.
- **An optional gate for consumers.** Bootstrap asks once, as it does for `/dogfood`; on a yes it copies in a workflow running both gates in `observe`.

## 4. User Stories

1. As the operator, I want each PR's changed code scored for CRAP and surviving mutants, so that I can tell tests that would catch a mistake from tests that only pass.
2. As the operator, I want both gates to log before they block, so that a noisy threshold is found before it stops work.
3. As a reviewer reading a PR, I want the scores in the check table, so that the evidence is in front of me without rerunning anything.
4. As a consumer, I want the kit to tell me which of my languages the tools cover and to install them when I say yes, so that I can use the gates without researching the tools.
5. As the operator, I want a mutation run's cost bounded, so that a large diff cannot stall a PR for an hour.

## 5. Scenarios

**UC1 — A PR's diff is scored in observe.**
Actor: an implementing session at the end of `/implement`. Goal: both scores recorded and in the PR body.
1. The gates policy at `main` sets `crap-diff=observe` and `mutation-diff=observe`.
2. The session runs `agentic-sdlc evidence crap --base main`. One changed validator function scores 42.
3. The gate lets it through, records one `evidence.crap` with the function and its score, and one `gate.observe` with the reason `crap-over`.
4. The session runs `agentic-sdlc evidence mutation --base main`. 18 mutants, 17 killed, 1 surviving.
5. The gate lets it through, records one `evidence.mutation` with the counts and the survivor's line, and one `gate.observe` with the reason `survived`.
6. The PR body's check table carries `crap` and `mutation` rows with these results, and `check-table.sh` accepts them.

Extensions:
2a. crapper is not installed: the wrapper records `unavailable`, prints the install command, and the gate records `gate.observe` with the reason `unavailable`.
4a. The run reaches 50 mutants or 10 minutes: it stops and records `capped` with the counts so far.
1a. The gates are `enforce`: step 3 and step 5 block, with PRD-19's two-block escape.

*Accept:* with stub tools on `PATH`, a changed function over 30 and a surviving mutant each give one evidence event and one `gate.observe` in `observe`, and a block in `enforce`; `unavailable` and `capped` are recorded and never pass in `enforce`.

**UC2 — A consumer installs the tools.**
Actor: a developer in a project with Python and TypeScript code. Goal: crapper and mutator installed for both languages.
1. The developer runs `agentic-sdlc evidence install`.
2. It lists the languages found, `python` and `typescript`, the tools that cover each at the pinned versions, and the exact commands it would run.
3. The developer answers `yes`; it runs the commands and confirms each tool reports its pinned version.

Extensions:
2a. A language no tool covers (POSIX sh, for example): it is listed as `not covered`, and nothing is offered for it.
3a. The developer answers anything else: nothing is run, exit non-zero.
3b. A tool reports a version other than the pin: it is named, and the install fails.
3c. An agent runs it with nobody to answer: it stops at the question and runs nothing.

*Accept:* nothing runs before a `yes`; on a `yes` each listed tool reports its pinned version; an uncovered language is listed and offered nothing.

**UC3 — A consumer opts in at bootstrap.**
Actor: a developer bootstrapping a project. Goal: the evidence workflow, or none.
1. Bootstrap asks whether to add the evidence gates.
2. On a yes it copies the workflow in, running both gates in `observe`, and points to `agentic-sdlc evidence install`.

Extensions:
2a. On a no it copies nothing, and the project is clean.

*Accept:* bootstrap answered yes and no both give a project whose docs gate passes, and only the yes has the workflow.

## 6. Requirements

Area: evidence

R1. WHEN `agentic-sdlc evidence crap --base <ref>` runs, it SHALL run crapper on the code changed since `<ref>` and print one line per changed function with its CRAP score. [UC1 2]
R2. WHEN `agentic-sdlc evidence mutation --base <ref>` runs, it SHALL run mutator on the code changed since `<ref>` and print the killed and surviving counts and one line per surviving mutant. [UC1 4]
R3. Each evidence run SHALL record one `evidence.crap` or `evidence.mutation` trace event with its scores and outcome. [UC1 3, 5]
R4. The `crap-diff` gate SHALL judge a change blocked when any changed function scores above the evidence policy's CRAP threshold, 30 as shipped. [UC1 3]
R5. The `mutation-diff` gate SHALL judge a change blocked when any mutant survives in the changed code. [UC1 5]
R6. Both gates SHALL run on PRD-19's modes, and SHALL start in `observe` in the shipped gates policy. [UC1 1, 1a]
R7. IF a tool is not installed, THEN the wrapper SHALL record the outcome `unavailable` and print the install command. [UC1 2a]
R8. A mutation run SHALL stop at the evidence policy's mutant limit or time limit, 50 mutants and 10 minutes as shipped, whichever comes first, and record the outcome `capped` with the counts so far. [UC1 4a]
R9. WHILE a gate is `enforce`, an outcome of `unavailable` or `capped` SHALL be judged blocked. [UC1 Accept]
R10. The check-table reader SHALL accept `crap` and `mutation` rows. [UC1 6]
R11. WHEN `/implement` opens a PR, it SHALL put the latest evidence results for the PR's head in the check table's `crap` and `mutation` rows. [UC1 6]
R12. WHEN `agentic-sdlc evidence install` runs, it SHALL list the project's languages, the tools covering each at the evidence policy's pinned versions, and the commands it would run. [UC2 2]
R13. `agentic-sdlc evidence install` SHALL run nothing before the person answers `yes`, and SHALL exit non-zero with nothing run on any other answer. [UC2 3, 3a, 3c]
R14. IF a project language is covered by neither tool, THEN `evidence install` SHALL list it as `not covered` and offer nothing for it. [UC2 2a]
R15. WHEN an install command has run, `evidence install` SHALL check that the tool reports its pinned version, and SHALL fail naming the tool when it does not. [UC2 3, 3b]
R16. WHEN bootstrap is answered yes to the evidence gates, it SHALL copy in a workflow running both gates in `observe`; answered no, it SHALL copy nothing for them. [UC3 2, 2a]
R17. In the kit, the evidence gates SHALL score the Node docs harness's validators, and `scripts/mutation.kit.sh` SHALL stay as the whole-validator baseline. [UC1 2, 4]

## 7. Implementation Decisions

- **The kit installs the tools only on a person's `yes`** (operator, 2026-12-05). This narrows the trust boundary's "never fetch and run remote code" the way PRD-17's `install.sh` does: the commands and pinned versions are shown first, nothing runs before the answer, and an agent stops for its human. A decision record says so, since it is the kit's second fetch of outside code after its own program.
- **Versions are pinned in the evidence policy**, one per tool and language, read at the base like every judging policy (ADR-0039). Bumping a pin is a reviewed change, and scores taken under different pins are not compared.
- **The thresholds are crapper's and mutator's own**: CRAP above 30, any surviving mutant. A different threshold is the operator's policy change after `gate report`, not a default.
- **The tools' output is data.** The wrapper reads their machine-readable results into closed fields (function, score, counts, line; crapper gives a namespace and no line, T-157); free text from a tool never reaches a prompt.
- **Evidence events are keyed by the head commit and the base**, so `/implement` and the verifier read the result for the exact diff they judge.
- **Stryker stays for the whole-validator baseline.** Replacing it would break the history the diary records; mutator measures the diff only.

## 8. Testing Decisions

- **External behaviour only:** exit statuses, printed lines and trace events. The suites never need the real tools: stub `crapper` and `mutator` programs on `PATH` print fixed results, run long to hit the cap, or are absent.
- **The seams, as the operator confirmed them (2026-12-05):**
  1. *The wrapper:* on a fixture diff, output to one line per function or mutant, one evidence event, `unavailable` when a tool is missing.
  2. *The two gates on their modes:* over 30 or a survivor recorded in `observe` and blocking in `enforce`; `unavailable` and `capped` never pass in `enforce`. This reuses PRD-19's mode and escape fixtures.
  3. *The cap:* a stub that runs past the mutant or time limit gives `capped`.
  4. *The PR evidence:* the check-table reader accepts the two rows.
  5. *The install:* on a fixture project with two languages and one uncovered, the listing; nothing run before `yes`; a stub install that reports the wrong version fails.
  6. *The consumer opt-in:* bootstrap answered yes and no, after `tests/dogfood-optin.test.sh`.
- **Numbers:** the CRAP threshold 30, the mutant cap 50, the time cap 10 minutes, each asserted at the boundary (30 passes, 31 is over; the 51st mutant is never run).

## 9. Alternatives Considered

- **Stryker on the diff instead of mutator.** Lost: it covers JavaScript only, and the kit is moving to Rust (PRD-17, PRD-18), which mutator covers (S-4).
- **The operator installs the tools by hand, and the kit only detects them.** Lost: the operator asked for the kit to suggest and install them on a yes (operator, 2026-12-05).
- **Mutation on the whole codebase per PR.** Lost: the cost; diff scoping is what made it practical (S-26).

## 10. Out of Scope

- Measuring the kit's sh code: *later*, as each tool is ported (PRD-18), and in full at its last wave.
- Held tests beyond acceptance tests, so an agent cannot weaken the tests a score depends on (S-55): IN-02. *Later*.
- Property and differential test tiers: IN-02. *Later*.
- Package-manager installs beyond the tools' own documented ones: *later*, on a consumer's request.
- Promoting a gate automatically: *never*; promotion is the operator's (PRD-19).

## 11. Open Issues

- **How each tool is installed per language, and how a pinned version is verified.** The problem: the research read the tools' READMEs, not their packaging; the install commands and whether a checksum is published per release are unknown. The options: the tools' own packaging per language, building from a pinned tag, or a checksum the kit records. The next step: a `/prototype` spike installing both tools for Node and Rust, as the first ticket, blocking the install ticket. **Answered, provisionally** by T-156's spike, `docs/diary.md` entry "2026-12-05 — how crapper and mutator are installed, pinned and fed coverage (T-156)": build from a pinned commit, the commit id recorded by the kit (neither tool has a tag, a release or a checksum). Read from the READMEs, not from an install: the run that confirms it is the entry's "Owed to a run".
- **How crapper reads coverage for the Node validators.** The problem: CRAP needs coverage per function, and the docs harness has no coverage run today. The options: Node's built-in coverage, or a pinned coverage tool. The next step: the same spike. **Answered, provisionally** by the same entry: Node's built-in coverage, written as LCOV by the test runner; no pinned tool. That crapper scores the validators from that LCOV is unconfirmed until the same owed run.

## 12. Further Notes

- Depends on PRD-19 (D-05 PRD 4) for the gate modes, `gate report` and the escape; follows PRD-18's port rule for the new wrapper; its whole-kit scores come from PRD-18's last wave.
- Evidence: S-2 (crapper), S-4 (mutator), S-25 (Savoia's CRAP, and its warning not to use it as a proxy for quality), S-26 (diff-scoped mutation at scale), D-05 research.md §4 (adapt: mutation and CRAP on the changed code as review evidence), D-05 decisions.md Q10a.
- Ids: the area `evidence` has no living spec, and no PRD not yet `done` uses `Area: evidence`, so the ids are plain `R1` to `R17`. The first ticket that covers one creates `docs/specs/evidence.md`, keeping these numbers.
