---
id: T-189
type: ticket
title: "Release wave D: the last ports, the retry budget, the run gates and trace identity"
parent: agentic-sdlc
class: toil
stage: ready
created: 2026-12-11
updated: 2026-12-15
deps: [T-188, T-122, T-130, T-131, T-145, T-148, T-149, T-155, T-159]
priority: 3
stages:
  - {stage: proposed, at: 2026-12-11T23:30Z}
  - {stage: ready, at: 2026-12-15T19:44Z}
approved_by: "agranado"
approved_at: 2026-12-15T19:44Z
---

# T-189 · Release wave D: the last ports, the retry budget, the run gates and trace identity

## Behaviour

The release ticket of wave D under ADR-0053: the one ticket of the wave that bumps `VERSION`. The wave's shared-layer tickets (T-122, T-130, T-131, T-145, T-148, T-149, T-155, T-159) landed unreleased, each with its fragment under `.unreleased/`; this ticket ships them, and any later ticket's fragment already on its base, as one release.

- It runs after T-188, the previous wave's release, has landed: release tickets run one at a time.
- One minor bump of `VERSION`'s `shared-layer:` line, its history note folding every fragment on the branch's base and enumerating the **non-manifest half** from their `Non-manifest:` lines (F5).
- One `UPDATING.md` entry, written from the fragments' prose and from the tag's content, never from `main` beyond it: what moved and how a consumer takes it.
- The release's migration carried in the program (PRD-17, T-111), covering every shared-layer file the fragments name.
- The pinned transcripts `tests/docs-demo.sh` quotes re-captured.
- Every folded fragment deleted, so the head holds none (the landing script refuses a bump that leaves one).
- The landing script tags the merge commit `v<version>` before it waits (ADR-0015); release notes are written from the tag.

## Acceptance

- The self-host suite is green at the head with no `unreleased:` line, and on `main` with the release's tag; F5 holds the note's non-manifest half.
- The docs demo's pinned transcripts match, and the docs gate passes.
- Every `Moves:` path of every folded fragment is byte-identical to the tag.

Blocked by: T-188, T-122, T-130, T-131, T-145, T-148, T-149, T-155, T-159
Covers: none (release)
Tier: implementer
Confidence: high
Label: none
Risk: high shared-layer
Risk-confidence: high
