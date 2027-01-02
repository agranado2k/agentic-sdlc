---
id: T-268
type: ticket
title: The steps that run the landing script read an unknown merge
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

# T-268 · The steps that run the landing script read an unknown merge

## Behaviour

Since T-143 the landing script, run again in the same run, finishes a merge the forge took and reported failed. Two steps run that script, `/merge-train` and the low-risk lane's step of `/pr-iterate`, and neither says to run it again. Two exits leave the merge in doubt:

- **69 with `unknown-outcome` on stderr.** The forge did not say whether this run already merged the pull request. Without that word, 69 means no forge CLI, and nothing was merged.
- **1 with the forge's rejection of the merge on stderr.** The forge may have taken the merge and lost the answer.

The lane step says every exit but 0 and 4 merged nothing and recorded nothing. That is wrong for both, and for an exit 1 after `lane: landed`, which merged and recorded a landing the script could not call verified. It also allows no retry in the same iteration, while a later iteration opens another run, in which the script refuses the merged pull request. The train stops on both exits, as it should, but does not say why or what to run. Found in T-143's review and in the review of the PR that filed this ticket.

- Both steps say that on either exit the merge's outcome is unknown, that the same command is run again once, in the same run, and that nothing else is landed before it answers. The lane step makes that one exception to its no-retry rule, before the iteration's run closes.
- Still unknown after that, the step stops and its report gives the operator the command with its run id, which finishes the merge later.
- The lane step reports an exit 1 after `lane: landed` as landed and not verified, which is a red base, workflows unknown or a release left untagged, and never as refused.
- On a retry that finishes a merge already made with no iteration or review at its head, the script's stderr no longer says it is landing on a flag nobody gave.

## Acceptance

- A suite that holds no approved acceptance test reads each rule above in the two skills, and goes red on today's text. The landing script's own suite holds approved ones, so it is not edited.
- A case in the landing script's edges suite finds no flag named on that retry's stderr, and goes red on today's program. The same retry given the flag still names it.
- No byte ceiling of a skill is raised.

Tier: implementer
Confidence: medium
Class: toil
Label: none
Risk: high invisible
Risk-confidence: medium
