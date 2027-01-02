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

Every skill that spawns an agent asks the tier resolver for a model, and many say that nothing printed means the spawn inherits the session's own. The resolver also prints nothing when it fails: exit 2 on a caller's error, a policy file named and missing, or a program too old to know it, and, since T-126, 78 on a policy file holding a line that is no assignment and 127 with no program on PATH. Each says why on stderr. A step that reads the silence alone then runs on the session's model, and a review can run on the model that wrote the change. Found in T-126's review.

- A step that resolves a tier reads the exit status first. Nothing printed with exit 0 keeps its meaning.
- On any other exit the step spawns nothing, quotes what the resolver said on stderr and stops.
- A step that reports the silence says the same. `/implement`, `/review-pr`, `/merge-train` and `/housekeeping` report "reviewer tier unmapped" and `/implement` asks for no verifier, each on nothing printed alone: each does so on exit 0 only, and on any other exit reports what the resolver said.
- The consumer's manual and workflow article, the agent harness adapter, its agent types included, and the kit's own tier article say the same where they give the rule.
- `/implement`, `/review-pr`, `/pr-iterate` and `/to-tickets` stand at or near their byte ceilings. The words fit under them, and no ceiling is raised.

## Acceptance

- A suite holds a named list of the passages that say what nothing printed by the resolver means, and goes red on one that does not name the exit, so on today's text. The list holds the places that give the rule without naming the resolver's file: `constitution/local-workflow.md.template`, the Claude Code adapter's four agent types and `docs/capability-tiers.md`.
- Each file of the skills, the adapters and the constitution's templates that names `scripts/agents.lib.sh` is on that list too, or named beside it as giving the silence no meaning. The suite goes red on one that is neither.
- The skill suites and the docs gate pass.

Tier: implementer
Confidence: medium
Class: toil
Label: none
Risk: high invisible
Risk-confidence: high
