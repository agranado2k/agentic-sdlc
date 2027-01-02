---
id: T-264
type: ticket
title: A spawn step reads the resolver's exit before it reads silence
parent: agentic-sdlc
class: toil
stage: proposed
created: 2027-01-02
updated: 2027-01-02
deps: []
priority: 3
stages:
  - {stage: proposed, at: 2027-01-02T02:28Z}
---

# T-264 · A spawn step reads the resolver's exit before it reads silence

## Behaviour

Every skill that spawns an agent asks the tier resolver for a model, and many say that nothing printed means the spawn inherits the session's own. Since T-126 the resolver also prints nothing when it fails: 78 on a policy file holding a line that is no assignment, 127 with no program on PATH. Both say why on stderr. A step that reads the silence alone then runs on the session's model, and a review can run on the model that wrote the change. Found in T-126's review.

- A step that resolves a tier reads the exit status first. Nothing printed with exit 0 keeps its meaning.
- On any other exit the step spawns nothing, quotes the resolver's line and stops, as it does for a review with no reviewer left.
- The consumer's manual and the agent harness adapter say the same where they give the rule.

## Acceptance

- A suite reads each place that gives the rule and goes red when one of them gives the silence a meaning without naming the exit.
- The skill suites pass.

Tier: implementer
Confidence: medium
Class: toil
Label: none
Risk: high invisible
Risk-confidence: high
