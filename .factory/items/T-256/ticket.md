---
id: T-256
type: ticket
title: The review skill says what to do when the lens slicer refuses
parent: agentic-sdlc
class: toil
stage: done
created: 2027-01-01
updated: 2027-01-02
deps: []
priority: 3
stages:
  - {stage: proposed, at: 2027-01-01T17:13Z}
  - {stage: ready, at: 2027-01-01T20:51Z}
  - {stage: build, at: 2027-01-02T03:04Z}
  - {stage: review, at: 2027-01-02T03:13Z}
  - {stage: qa, at: 2027-01-02T04:00Z}
  - {stage: done, at: 2027-01-02T04:00Z}
approved_by: "agranado"
approved_at: 2027-01-01T20:51Z
links:
  pr: "#1204"
review:
  outcome: approved
  commit: "0e3926e2e118f14c78090ae41b9bd02f1468ff50"
  by: "claude-agent (delegated by operator, 2026-12-30): review-pr did not block and the verifier, on the author's own provider, passed at the final head (#1204)"
  at: 2027-01-02T04:00Z
qa:
  outcome: pass
  by: "claude-agent (delegated by operator, 2026-12-30): #1204 landed, QA suites green on main"
  at: 2027-01-02T04:00Z
---

# T-256 · The review skill says what to do when the lens slicer refuses

## Behaviour

Found in T-122's review. Since the slicer runs in the program it has two exits the review skill does not name: 78, a slice policy holding a line that is no assignment, and 127, no program on PATH. Both write no slice. A session that reads on finds no file for any lens, and an absent slice can be taken for an empty one, which means a lens has nothing to read.

- The review skill names both exits beside the two it names today, 2 and 3. On either it does what it does on 2: every lens is handed the whole diff, and the summary quotes the slicer's line.
- The slice policy's header and the slicer's own say a pattern cannot hold a space, since a space ends the field, and give a spelling that works, `[[:space:]]`. The one both give today, `[ ]`, holds a space itself: the pattern is split in two, awk refuses the first half on stderr, and the lens gets an empty slice with exit 0. A pattern with a bare space is split the same way, and with no word said when both halves are valid.
- The slicer's file is shared layer, so this lands unreleased (ADR-0053), with a fragment naming it.

## Acceptance

- A suite reads the review skill's passage and finds both exits and the whole diff handed to every lens on each, and goes red with either taken out.
- The spelling the two headers give selects a path holding a space, in the slicer's suite.

Tier: implementer
Confidence: medium
Class: toil
Label: none
Risk: high shared-layer
Risk-confidence: high
