---
id: PRD-19
type: prd
title: Gate modes and the verification stamp
parent: D-05
stage: approved
created: 2026-12-05
updated: 2026-12-05
stages:
  - {stage: draft, at: 2026-12-05T16:10Z}
  - {stage: review, at: 2026-12-05T16:51Z}
  - {stage: approved, at: 2026-12-05T16:51Z}
approved_by: "agranado"
approved_at: 2026-12-05T16:51Z
---

# PRD-19 · Gate modes and the verification stamp

## 1. Objective

Give every kit gate a mode, `off`, `observe` or `enforce`, set in a policy read from the base branch, with a two-block escape in `enforce`, and stamp every commit with how it was verified, in a `Verified-by:` trailer and a trace event held by a new commit gate, so that the operator can watch a new gate before it blocks and see, per commit, what checked it (D-05, operator, 2026-12-02 and 2026-12-04).

## 2. Problem Statement

A kit gate has one behaviour today: it blocks or it does not. A new gate goes straight from not existing to blocking, so a gate that is wrong is found by the work it stops, and the only way back is a bypass variable or a revert. The research found the opposite practice in the field: a new check runs first in a warn or audit mode, logs what it would have blocked, and is promoted once that log is clean (D-05 research.md §4, S-14, S-36). D-02 left one such question open, whether the adapter's root guard should keep failing open when it cannot read a call; nothing records how often that happens, so the question cannot be answered from evidence.

Nor does a commit say how it was checked. The PR body's check table says it for a pull request as a whole, but a commit made with no suite run looks the same as one made after a green suite, and the trace cannot tell them apart. The operator asked for the stamp in both places, the commit and the trace (operator, 2026-12-02).

## 3. Solution

- **A mode per gate, from the base.** A gates policy names each gate's mode: `off` (the gate does not run), `observe` (it runs, lets the change through, and records what it would have blocked) or `enforce` (it blocks). The policy is read at the base branch, as every judging policy is (ADR-0039); a policy that cannot be read counts as `enforce`.
- **The two-block escape.** In `enforce`, after a gate has blocked twice on the same branch, the third attempt passes and records a `gate.escape`. The change is not lost and the work is not stuck, but the low-risk lane holds any pull request whose branch carries an escape, so it always waits for the operator.
- **The stamp.** Every commit carries one `Verified-by:` trailer whose words come from a closed list: `suite`, `acceptance`, `review`, `verifier`, `manual`, `none`. The commit gate, a new `commit-msg` hook, records one `commit.stamp` trace event per commit with those words. In `enforce` it refuses a missing or unknown stamp, and a `suite` claim with no passing suite run recorded for that commit's tree. A suite run is recorded by a new suite runner, `agentic-sdlc suite`, which runs every script in `tests/` and records one `suite.run` event with the tree it ran on and its outcome; the trace holds no such record today. `none` is always accepted: it is honest.
- **The root guard on the modes.** The adapter's root guard keeps its blocking rules; its fail-open cases (a call it cannot parse, a root it cannot resolve, a library it cannot load) become a gate with a mode. In `observe`, each one is recorded; in `enforce`, it is refused. The log is the evidence that settles D-02's question.
- **Promotion is the operator's.** `gate report <gate>` lists each would-have-blocked case since the gate's mode last changed; the operator rules each `right` or `wrong`, and a gate is ready for `enforce` when no case is ruled `wrong` (D-05 decisions.md, Q8). The policy change that promotes it is a reviewed PR like any other.
- **Ported first.** This PRD changes the root guard and the git hooks, which PRD-18 ports in its last wave; under D-05's port rule it ports each of them to the Rust program first, judged by their existing suites unchanged (D-05 decisions.md, Q10).

## 4. User Stories

1. As the operator, I want a new gate to log what it would block before it blocks anything, so that I find its mistakes before they stop real work.
2. As the operator, I want to promote a gate to `enforce` on a list of its would-have-blocked cases I have ruled on, so that the promotion rests on evidence, not on a guess.
3. As an implementing agent, I want a gate that keeps blocking me to let me through on the third try with a record, so that a wrong gate cannot trap the work, and the operator still sees every escape.
4. As the operator, I want every commit to say how it was verified, in the commit and in the trace, so that I can tell a tested commit from an untested one without rerunning anything.
5. As the operator, I want the root guard's fail-open cases counted, so that D-02's question is decided on how often they happen.

## 5. Scenarios

**UC1 — A new gate runs in observe.**
Actor: the commit gate, on an agent's commit. Goal: the commit lands and the gate's verdict is recorded.
1. The gates policy at `main` sets `commit-stamp=observe`.
2. An agent commits on `feat/foo` with no `Verified-by:` trailer.
3. The commit gate finds the stamp missing, lets the commit through, and records one `gate.observe` event naming the gate, the commit and the reason `missing`.
4. It records one `commit.stamp` event with the words `missing`.

Extensions:
1a. The policy sets `off`: the gate does not run and records nothing.
1b. The policy cannot be read at the base: the gate runs as `enforce`, and says so on stderr.

*Accept:* with `commit-stamp=observe`, a commit with no stamp exits 0 and the trace holds exactly one `gate.observe` and one `commit.stamp` for it; with `off`, it exits 0 and the trace holds neither.

**UC2 — An enforced gate blocks, then escapes.**
Actor: an implementing agent. Goal: the work moves on, and the operator sees the escape.
1. The policy sets `commit-stamp=enforce`.
2. The agent commits on `feat/foo` claiming `Verified-by: suite`, but the trace holds no suite run for that tree. The gate refuses, naming the reason `unbacked`, and records a `gate.block`.
3. The agent tries again unchanged and is refused a second time.
4. The third attempt passes. The gate records one `gate.escape` naming the gate, the branch and the two blocks.
5. The agent opens a PR from `feat/foo`. `/pr-iterate`'s lane step runs the landing script with `--lane`, which holds with `lane: held gate-escape`.

Extensions:
2a. The agent ran `agentic-sdlc suite` on that tree first, and it passed: the trace holds a `suite.run outcome=pass` for the tree, and the commit passes with no block.
2b. The stamp is `none`: the commit passes.
3a. The agent fixes the stamp before the third try: it passes on its merits, and no escape is recorded.

*Accept:* the third consecutive refused attempt of the same gate on the same branch exits 0 with one `gate.escape`, and the landing script in lane mode holds that branch's PR with the token `gate-escape`.

**UC3 — The root guard records a call it cannot read.**
Actor: the root guard, on an agent's tool call. Goal: the case is counted, and blocked only once the operator says so.
1. The policy sets `root-guard-open=observe`.
2. An agent's tool call arrives as JSON the guard cannot parse.
3. The guard lets it through, as today, and records one `gate.observe` with the reason `unparsed`.

Extensions:
1a. The policy sets `enforce`: the guard refuses the call with exit 2 and records a `gate.block`.
2a. The call is one the guard reads and refuses by its rules today: it is refused whatever the mode.

*Accept:* the root guard's existing suite passes unchanged with the mode `observe`, and an unparseable call is let through and recorded in `observe` and refused in `enforce`.

**UC4 — The operator promotes a gate.**
Actor: the operator. Goal: `commit-stamp` in `enforce`, on evidence.
1. The operator runs `gate report commit-stamp`. It lists each `gate.observe` since the gate's mode last changed: commit, reason, date, and any ruling.
2. The operator rules each case `right` or `wrong` with `gate rule <event> right|wrong`.
3. With no case ruled `wrong` and none unruled, the report's last line reads `ready: enforce`.
4. The operator opens a PR changing the policy to `enforce`; it lands by the usual review.

Extensions:
3a. A case is ruled `wrong`: the report reads `not-ready: <n> wrong`, and the gate is fixed before it is promoted.
3b. A case is unruled: the report reads `not-ready: <n> unruled`.

*Accept:* `gate report` prints `ready: enforce` only when every listed case is ruled `right`, and a ruling is recorded once per event and outcome.

## 6. Requirements

Area: gates

R1. The kit SHALL keep one gates policy naming each gate's mode, one of `off`, `observe` or `enforce`. [UC1 1]
R2. A gate SHALL read its mode from the gates policy at the base branch, through the policy reader. [UC1 1]
R3. IF the gates policy cannot be read at the base, or names a mode outside the three, THEN the gate SHALL run in `enforce` and say so on stderr. [UC1 1b]
R4. WHILE a gate is `off`, it SHALL let every change through and record nothing. [UC1 1a]
R5. WHILE a gate is `observe`, it SHALL let every change through, and SHALL record one `gate.observe` event naming the gate, the subject and the reason for each change it would have blocked. [UC1 3; UC3 3]
R6. WHILE a gate is `enforce`, it SHALL refuse each change it judges blocked and record one `gate.block` event naming the gate, the branch and the reason. [UC2 2, 3; UC3 1a]
R7. WHEN an `enforce` gate has blocked twice in a row on the same branch, the gate SHALL let the third attempt through and record one `gate.escape` event naming the gate, the branch and both blocks. [UC2 4]
R8. IF a change passes a gate between two blocks, THEN the count of blocks toward the escape SHALL restart at zero. [UC2 3a]
R9. IF a `gate.escape` names a pull request's branch, THEN the landing script in lane mode SHALL hold that pull request with the token `gate-escape`. [UC2 5]
R10. Each commit message SHALL be able to carry one `Verified-by:` trailer whose words come from the closed list `suite`, `acceptance`, `review`, `verifier`, `manual`, `none`. [UC1 2]
R11. WHEN a commit is made, the commit gate SHALL record one `commit.stamp` event naming the commit's tree and the stamp's words, or `missing`. [UC1 4]
R12. WHILE the commit gate is `enforce`, it SHALL refuse a commit whose stamp is missing or holds a word outside the list. [UC2 2]
R13. WHILE the commit gate is `enforce`, it SHALL refuse a commit whose stamp claims `suite` when the trace holds no `suite.run outcome=pass` for that commit's tree. [UC2 2, 2a]
R14. The commit gate SHALL accept the stamp `none` in every mode. [UC2 2b]
R15. The commit gate SHALL start in `observe` in the shipped gates policy. [UC1 1]
R16. The root guard's fail-open cases (a call it cannot parse, a root it cannot resolve, a library it cannot load) SHALL be one gate, `root-guard-open`, run in its mode. [UC3 2, 3; UC3 1a]
R17. A refusal the root guard makes by its own rules today SHALL be made in every mode of `root-guard-open`. [UC3 2a]
R18. `gate report <gate>` SHALL list each `gate.observe` of that gate since its mode last changed, with its subject, reason, date and ruling. [UC4 1]
R19. `gate rule <event> right|wrong` SHALL record one ruling per event and outcome, and record nothing on a repeat. [UC4 2]
R20. `gate report` SHALL end with `ready: enforce` only when every listed case is ruled `right`, and with `not-ready: <n> wrong` or `not-ready: <n> unruled` otherwise. [UC4 3, 3a, 3b]
R21. WHEN `agentic-sdlc suite` runs, it SHALL run every script in `tests/` and record one `suite.run` event naming the tree it ran on and the outcome `pass` or `fail`. [UC2 2a]
R22. IF the working tree differs from the index when `agentic-sdlc suite` runs, THEN the `suite.run` event SHALL name the working tree's content, so that a claim is backed only for the tree the suite saw. [UC2 2a]
R23. WHEN this PRD changes the root guard or a git hook, that tool SHALL first be ported to the Rust program with its existing suites passing unchanged. [UC3 1]
R24. The commit gate SHALL judge every commit, whether or not an agent-harness marker is set. [UC1 2]

## 7. Implementation Decisions

- **The gates policy is a judging policy.** It joins ADR-0039's judging set and is read at the base through the policy reader, so a branch cannot loosen a gate on itself. Its shape follows the kit's policy files: one variable assignment per gate, a shipped file filled with the kit's defaults and no kit twin, like the vocabulary's.
- **Unreadable means `enforce`.** Failing closed matches every other judging read in the kit (ADR-0039, ADR-0045). The two-block escape is what keeps that from trapping work.
- **Three new trace kinds, one per verdict:** `gate.observe`, `gate.block`, `gate.escape`, each with the gate's name and a closed reason token; plus `commit.stamp`, `suite.run` and a `gate.ruling`. Each is a trace schema change, recorded with the kit's usual decision record for a new kind.
- **The escape counts on the branch, from the trace.** The count is the trace's `gate.block` events for the gate and branch since the last pass or escape. A worker in another clone does not share the count; that is accepted, since each escape still reaches the trace.
- **The stamp's words are vocabulary.** `Verified-by` joins the vocabulary checker's fields, so its list lives in the vocabulary policy and the checker refuses a word outside it.
- **`suite` is the only claim checked against the trace**, through a new `suite.run` event. The trace records no suite run today (`tdd.cycle` names a test, not a tree), so this PRD adds the suite runner that records one, keyed by the tree the suite ran on. The other words are recorded as claimed; checking them is a later PRD's job, if the replay shows a need.
- **The commit gate judges every commit**, the operator's own included, whether or not an agent-harness marker is set (operator, 2026-12-05); unlike the pre-commit hook's worktree rule, it is not an agent-only tripwire.
- **The ports ship to consumers as they land.** Consumers have the program from PRD-17's first release and upgrade it with the kit after every merge (operator, 2026-12-05), so this PRD's ports are not held kit-only.
- **The lane's hold joins its existing order.** `gate-escape` is one more hold token, read like `escape` (ADR-0049), after it.
- **Ports come first.** The root guard and the pre-commit and commit-msg hooks are ported to the program before their modes are added (D-05 decisions.md, Q10); the new commit-msg hook is written in Rust from the start, with an sh forward.

## 8. Testing Decisions

- **External behaviour only:** exit statuses, stderr lines and trace events on fixture repositories. No test reads a gate's internals.
- **The seams, as the operator confirmed them (2026-12-05):**
  1. *The mode switch:* a fixture gate under a fixture gates policy committed at the base: `off` passes silently, `observe` passes and records, `enforce` blocks, an unreadable policy means `enforce`.
  2. *The escape:* an `enforce` gate blocks twice on a branch and lets the third through with `gate.escape`; a pass between blocks restarts the count; the landing script's lane mode then holds that PR with `gate-escape`.
  3. *The commit gate:* on a fixture repository, a missing or unknown stamp recorded in `observe` and refused in `enforce`; a `suite` claim with and without a passing `suite.run` for the tree; the suite runner recording the tree it ran on, a dirty working tree included; `none` accepted; one `commit.stamp` per commit.
  4. *The root guard:* its existing suite unchanged in `observe`; an unparseable call let through and recorded in `observe`, refused in `enforce`.
  5. *The observe report:* `gate report` lists the cases and the rulings, and its last line follows R20.
- **Prior art:** the policy reader's suite for reads at the base and failing closed; the landing script's lane sections for hold tokens; the root guard's and the trace hooks' suites for hook fixtures.
- **Numbers, not quality words:** the escape is on the third attempt exactly; a gate in `observe` adds one event per would-have-blocked change, never more.

## 9. Alternatives Considered

- **Every gate keeps blocking, and a bypass variable stays the escape** (today's state). Lost: a bypass leaves no record a later reader can count, and a new gate's mistakes are found by the work it stops (research.md §4, S-36).
- **The stamp in the trace only, or in the PR body's check table only.** Lost: the operator asked for the commit and the trace both (operator, 2026-12-02); the check table speaks for a whole PR, not a commit.
- **Mutation and CRAP gates in this PRD** (option 3's slices 3 to 5). Lost: they are D-05 PRD 5, built on the modes this PRD adds.

## 10. Out of Scope

- Mutation and CRAP scores on the diff as gates: D-05 PRD 5. *Later*, once this PRD's modes exist.
- Moving an existing gate other than the root guard's fail-open cases onto the modes. *Later*: each one is a ticket of its own, once a gate's observe log is wanted.
- Checking stamp words other than `suite` against evidence. *Later*, if the replay shows a claim that is often false.
- Promoting a gate automatically. *Never*: promotion is the operator's act.
- Held tests beyond acceptance tests, property and differential tiers: IN-02. *Later*, from the inbox.

## 11. Further Notes

- Depends on PRD-16 (D-05 PRD 1): `gate report`'s rulings are the check of Q8, and the replay judges a promotion where it can. Depends on PRD-17 (D-05 PRD 2) for the program, and follows PRD-18's port rule for the tools it touches.
- Evidence: S-14 (a new gate starts in observe; two blocks, then let through; every commit stamped, `none` included), S-36 (warn and audit before enforce), D-05 research.md §4 (gate modes: adopt; the stamp: adapt; the root guard's fail-open question: settle per guard through observe).
- Settles, once its observe log has run, D-02's open question on the root guard failing open.
- Ids: the area `gates` has no living spec, and no PRD not yet `done` uses `Area: gates`, so the ids are plain `R1` to `R24`. The first ticket that covers one creates `docs/specs/gates.md`, keeping these numbers.
