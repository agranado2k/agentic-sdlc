---
id: T-221
type: ticket
title: The review skill's fenced lens-return emit records in the kit repo
parent: agentic-sdlc
class: toil
stage: done
created: 2026-12-21
updated: 2026-12-30
deps: []
priority: 3
stages:
  - {stage: proposed, at: 2026-12-21T03:54Z}
  - {stage: ready, at: 2026-12-26T17:31Z}
  - {stage: build, at: 2026-12-26T18:05Z}
  - {stage: review, at: 2026-12-26T18:31Z}
  - {stage: qa, at: 2026-12-30T15:45Z}
  - {stage: done, at: 2026-12-30T15:45Z}
approved_by: "agranado"
approved_at: 2026-12-26T17:31Z
links:
  pr: "#1128"
review:
  outcome: approved
  commit: "af07d747920667832c3f3cf4d91c9086183cb32c"
  by: "claude-agent (delegated by operator, 2026-12-30)"
  at: 2026-12-30T15:45Z
qa:
  outcome: pass
  by: "claude-agent (delegated by operator, 2026-12-30)"
  at: 2026-12-30T15:45Z
---

# T-221 · The review skill's fenced lens-return emit records in the kit repo

## Behaviour

The review skill's lens-return helper, `lens_raise`, is a fenced shell function the coordinator runs as written, and it records each finding with the plain trace script. That is intentional for a consumer: skills ship unstamped and may name no kit-only file, and the plain trace script is correct there (the kit wrapper's own header says so). In this repo the plain script reads the shipped, empty trace policy and records nothing. Hard rule 10 tells a session to type the kit wrapper in its place, but a fenced function run verbatim gets no such substitution unless the session rewrites the body. The kit's agent-harness hooks solve the same problem in the kit's harness settings, by handing the plain script the kit's trace policy, never by editing what ships. One other fenced body calls the plain trace script, in the retro skill's questions, as a reader.

- Decide the kit-side route for fenced skill code that calls the plain trace script: a kit-only one (for example the kit's harness handing every session the kit trace policy, as it does for the hooks, or hard rule 10 naming fenced bodies explicitly) is preferred, and a change to a shipped skill is taken only if no kit-only route holds.
- WHEN `lens_raise` runs as written in this repo, its `finding.raise` lines land in the kit's trace; a consumer's behaviour is unchanged.
- The retro skill's fenced reader is judged by the same rule.

## Acceptance

- A suite runs the fenced `lens_raise` as written, under the kit's own setup, and finds its raises in the kit's trace; it fails against today's setup.
- A consumer's bootstrapped project still ships the skill naming only the plain trace script.

Tier: implementer
Confidence: low
Class: toil
Label: none
Risk: high shared-layer
Risk-confidence: low
