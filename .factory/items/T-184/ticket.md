---
id: T-184
type: ticket
title: Refuse a claim-branch push with no trace run for its ticket
parent: agentic-sdlc
class: toil
stage: done
created: 2026-12-11
updated: 2026-12-15
deps: []
priority: 3
stages:
  - {stage: proposed, at: 2026-12-11T22:56Z}
  - {stage: ready, at: 2026-12-11T23:18Z}
  - {stage: build, at: 2026-12-11T23:18Z}
  - {stage: review, at: 2026-12-12T00:08Z}
  - {stage: qa, at: 2026-12-15T19:44Z}
  - {stage: done, at: 2026-12-15T19:44Z}
approved_by: "agranado"
approved_at: 2026-12-11T23:18Z
links:
  pr: "#1074"
review:
  outcome: approved
  commit: "235e259300e43e8ecccee5ddedb498a44cf516d1"
  by: "agranado"
  at: 2026-12-15T19:44Z
qa:
  outcome: pass
  by: "agranado"
  at: 2026-12-15T19:44Z
---

# T-184 · Refuse a claim-branch push with no trace run for its ticket

## Behaviour

An /implement build in a consumer project (software-factory-suite, its T-112, PR #190) ran end to end with no trace run. After a context compaction the session worked from a summary of the skill and never began a run, and no gate noticed. This ticket makes that skip caught rather than remembered.

- WHEN a push carries a claim branch, `<type>/t-<n>-<slug>`, and the trace is configured (`trace.sh dir` prints a directory), the pre-push hook refuses it unless the trace holds a run whose `ticket.start` names that ticket. It prints one line naming the ticket and the command that begins the run.
- With the trace unconfigured, or on a branch that is not a claim branch, the hook behaves as it does today.
- A loud bypass, logged like `PUSH_WITHOUT_DOCS`, lets the operator push anyway.
- /implement's SKILL.md says: after a context compaction or a resume, re-read SKILL.md and run `trace.sh current` before continuing; with no open run for the ticket, begin one.
- The hook is in the shared layer, so this is a minor release: `VERSION` bumped, an `UPDATING.md` entry, the pinned transcripts re-captured, and the tag cut. Reply to software-factory-suite with the version it ships in.

## Acceptance

- A suite drives the hook red: a claim-branch push with the trace configured and no matching run is refused with the one line. It then drives it green: with a matching run, the trace unconfigured, a branch that is not a claim branch, and the bypass, each push goes through.
- The hook's existing suite still passes.
- The self-host suite is green with the release's tag.

Tier: implementer
Confidence: medium
Label: none
Risk: high shared-layer
Risk-confidence: high
