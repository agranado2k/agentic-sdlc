---
id: T-268
type: ticket
title: The steps that run the landing script read exit 69
parent: agentic-sdlc
class: toil
stage: proposed
created: 2027-01-02
updated: 2027-01-02
deps: []
priority: 3
stages:
  - {stage: proposed, at: 2027-01-02T04:25Z}
---

# T-268 · The steps that run the landing script read exit 69

## Behaviour

Since T-143 the landing script, run inside a run, answers 69 when the forge does not say whether this run already merged the pull request, and writes one `note` saying so. `/merge-train` and the low-risk lane's step of `/pr-iterate` were written before that: the lane step says every other exit merged nothing and recorded nothing, which is not known on a 69, and the train does not name it. Found in T-143's review.

- Both say that on 69 the merge's outcome is unknown, that the same command is run again in the same run once the forge answers, and that nothing else is landed before then.
- On a retry that finishes a merge already made with no iteration or review at its head, the script's stderr no longer says it is landing on a flag nobody gave.

## Acceptance

- The suites that hold the two skills read the exit in each and go red on today's text.
- A case in the landing script's edges suite finds no flag named on that retry's stderr, and goes red on today's program.
- No byte ceiling of a skill is raised.

Tier: implementer
Confidence: high
Class: toil
Label: none
Risk: high invisible
Risk-confidence: medium
