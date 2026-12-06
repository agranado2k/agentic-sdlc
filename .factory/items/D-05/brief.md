---
id: D-05
type: discovery
title: Improve the SDLC agent harness
parent: agentic-sdlc
stage: shaped
created: 2026-11-16
updated: 2026-12-04
stages:
  - {stage: exploring, at: 2026-11-16T10:31Z}
  - {stage: shaped, at: 2026-12-04T20:40Z}
closed_by: "agranado"
closed_at: 2026-12-04T20:43Z
---

## Problem

The kit's agent harness is what runs its SDLC chain end to end: the skills, the hooks and guards around an agent's tools, the dispatcher that spawns sessions and reviewers, and the trace they write. The question: what should change in that harness so agents deliver more reliably and at lower cost, and which practices from other agent harnesses are worth adopting?

Phase 3 added the operator's own gaps (research.md §4, "Operator's criteria"): there are not enough real cases to judge a reviewer, the system does not learn from its outcomes, a project's trace can be lost with its machine, and the kit's own sh code cannot be mutation-tested.

## Target user

- **The kit and factory owners** (the operator). They change the harness and need numbers saying whether a change helped. They are also the only readers of the central trace, through `/retro` across projects.
- **Developers on a consumer project**, one or several per project. They install and update the kit's program, their sessions send anonymised events to the central trace, and they read nothing back except narrow answers.
- **The agents in the chain.** `/implement` and `/review-pr` work under the gates' modes and the evidence on the diff, and the low-risk lane lands on the risk rule's narrow answers.

## Outcome

A change to the kit's harness (a skill, a guard, a lens, the dispatcher) is accepted on measured evidence. The review replay restores past landed PRs whose outcome is known to the reviewed commit, runs `/review-pr` on them up to 5 times each, and reports recall and cost per review on a fixed test set (the newest third of cases), judged by a model checked against the operator's labels. Every commit carries a stamp of how it was verified, "none" included. New gates are watched in observe mode before they enforce. CRAP and mutation scores cover the diff. Every project's trace reaches one central, append-only service that only the owners read, so `/retro` learns across projects. The kit ships as one Rust program that installs and updates itself with the person's yes, so its own code is measured too.

## Scope

In:
- **The review replay** on the repo's history (89 fix PRs and clean controls), recall and cost on the fixed test set, and a validated judge (S-14, S-7, S-53).
- **The Rust program and its distribution:** ready-built programs with checksums, `install.sh`, a daily nudge, `agentic-sdlc update` with migrations as code, `cargo install` for a chosen version, and every tool ported behind its unchanged suite. Retires the sh-and-git rule, which had no record of its own: its first record is ADR-0050 (ADR-0001, named here before, is the self-hosting record).
- **Gate rollout modes and the stamp:** off, observe and enforce, a two-block escape, the stamp in a commit trailer and the trace, a commit gate, and `root-guard.sh` on the modes, which settles D-02's fail-open question (S-14, S-36, S-38).
- **Evidence on the diff:** crapper and mutator (S-2, S-4), the Node validators first, the whole kit after the port, and an optional gate for consumers.
- **Run reliability and cost:** reconciling a side effect before a retry, a skill content hash per spawn, counting missing usage, per-run budgets, and a completion gate when an agent stops (S-15, S-19, S-23, D-02/S-17).
- **The central trace:** kit and factory versions, stream and instance ids, anonymisation through a local id map, an authenticated append-only service built kit-only and moved out later, a send buffer, narrow questions with an expiring local copy of answers, and cross-project `/retro`. Supersedes ADR-0024 and amends ADR-0045.

Out: which model runs which tier (D-04); the review process itself beyond measuring it (D-03); per-turn supervisor mods (rejected in D-02); a consumer reading its own or another project's history; held tests beyond acceptance tests, and property and differential test tiers (raised as inbox item IN-02); acceptance tests in agnesse's format (S-3), dropped after a spike on 2026-12-04 (see decisions.md).

Later: formal proof (Lean, Rocq) as an optional top rung for a consumer (S-8 to S-13); decision models for fixed-choice gates (D-02/S-8); incident-backed diff triggers once incidents exist (S-14); the topology record D-02 recommended and no PRD took; signing the released programs beyond checksums.

## Hypotheses

- **H1.** The repo's history yields enough usable cases to read recall. Disproved if fewer than 30 cases with a clean answer key land in the fixed test set.
- **H2.** A tuned `/review-pr` raises recall on the fixed test set without raising cost per review (S-14). Disproved if no tuned change beats the baseline on the test set.
- **H3.** Observe mode shows a gate's wrong blocks before it enforces. Disproved if a gate promoted on a clean observe log then wrongly blocks within its first month.
- **H4.** CRAP and mutation on the diff flag under-tested changes the review missed. Disproved if, over a wave, they flag nothing `/review-pr` had not already flagged.
- **H5.** The central trace loses no events across outages, and cross-project `/retro` finds candidate tickets no single project's retro finds. Disproved by any lost event, or by no such ticket after three projects send.
- **H6.** Porting a tool to Rust changes no behaviour and costs no recall. Disproved by a port that needs its suite changed, or that lowers replay recall.

## PRDs

1. **Review replay.** Measure `/review-pr` (Axis 1 lenses and the verifier) on past PRs with known outcomes: cases from git history, answer keys, up to 5 trials per case, the judge and its 20-label check, recall and cost on the fixed test set. Depends on nothing. First. Written as **PRD-16** (draft, 2026-12-04).
2. **The Rust program and its distribution.** One program carrying the kit, with ready-built files and checksums, `install.sh`, the nudge, `update` with migrations, and `cargo install`; its first port is the trace writer. Retires the sh-and-git rule, which had no record of its own: its first record is ADR-0050 (ADR-0001, named here before, is the self-hosting record). Depends on 1. Written as **PRD-17** (draft, 2026-12-04).
3. **Port the remaining tools.** Each sh tool is ported behind its unchanged suite and its sh version deleted in the same release, ending with CRAP and mutation on the whole kit. It runs in parallel with 4 to 10, and a PRD that changes an sh tool ports it first. May split once 2 shows the pace. Depends on 2. Written as **PRD-18** (draft, 2026-12-04).
4. **Gate modes and the stamp.** Off, observe and enforce with the two-block escape, the stamp in the trailer and the trace, the commit gate, and `root-guard.sh` on the modes. Depends on 1, and on 2 for the ports it touches. Written as **PRD-19** (draft, 2026-12-05).
5. **Evidence on the diff: CRAP and mutation.** crapper and mutator on the changed code in observe mode, the Node validators first, and an optional consumer gate. Depends on 4. Written as **PRD-20** (draft, 2026-12-05).
6. **Run reliability and cost.** Reconcile before a retry, a skill content hash per spawn, the missing-usage count, per-run budgets, and the completion gate. Depends on 1. Runs in parallel with the others. Written as **PRD-21** (draft, 2026-12-05).
7. **Trace identity and anonymisation.** Versions, stream and instance ids on every event, and the local id map, shipped as a shared-layer release. Depends on 2, because the trace writer is in Rust by then. Written as **PRD-22** (draft, 2026-12-05).
8. **Central trace service and client.** The kit-only service with authenticated appends, the send buffer, and the local store switched off. Supersedes ADR-0024. Depends on 7. Written as **PRD-23** (draft, 2026-12-05).
9. **Narrow questions.** The risk rule, landing script, ruling recorder and lane ask the service, with an expiring local copy of answers. Amends ADR-0045. Depends on 8. Written as **PRD-24** (draft, 2026-12-05).
10. **Cross-project retro.** `/retro` over the central store, for the owners only. Depends on 8. Written as **PRD-25** (draft, 2026-12-05).
