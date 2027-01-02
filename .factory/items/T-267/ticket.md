---
id: T-267
type: ticket
title: A retried landing records the notice and the tag it finds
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

# T-267 · A retried landing records the notice and the tag it finds

## Behaviour

Since T-143 a landing run again in the same run finishes a merge its first attempt made. When the trace already holds that landing, the retry records nothing. T-143 asks that a result found on a retry be recorded once, and two are not:

- **The red base's notice.** The first attempt recorded the landing with no notice, because the forge refused it or its answer was lost. The retry files or finds the notice, and the trace never names it.
- **A release's tag.** The first attempt cut the tag and origin refused the push, so the landing says `tagged=no`. The retry cuts the tag again, git refuses because this clone holds it, and the release stays untagged until someone pushes the tag by hand. A retry that then finds the tag on origin does not record it either.

Found by T-143's verifier, and the refused second cut in the review of the PR that filed this ticket.

- A retry pushes a tag this clone already holds when it names the merge commit, and cuts none. A tag of that name on another commit, here or on origin, is never moved or pushed, as today.
- A retry that files or finds the notice, or pushes or finds the tag, that the recorded landing lacks records it once, in an event of its own naming the pull request and the merge commit. The landing's own event is never rewritten and never written twice.
- A further retry records nothing more, and a retry that finds nothing new records nothing, as today.
- The event is the trace's open `note` kind, so no kind joins the vocabulary and no shared-layer file moves. Reading it back is a new read of the trace by the landing script, so a decision record admits it as ADR-0019 asks, and says how it sits beside ADR-0068's clause 5. The reliability spec says the same.

## Acceptance

- In the landing script's edges suite, each of these first attempts is run again: a notice the forge refused, a notice the forge filed and reported failed, and a release whose tag push origin refused. After each retry the trace holds one landing and one follow-up naming the notice's number or the tag, and origin holds the tag on the merge commit. A third attempt adds nothing. Each case goes red on today's program.
- A tag of that name held here on another commit is not pushed, and the retry still exits 1.
- T-143's approved suite passes unchanged. So does the landing script's own, save its pinned list of the trace kinds the script reads, which gains `note` and nothing else.

Tier: implementer
Confidence: medium
Class: toil
Label: none
Risk: high irreversible
Risk-confidence: medium
