---
id: T-269
type: ticket
title: A CRAP run judges the function a change past its read end belongs to
parent: agentic-sdlc
class: toil
stage: proposed
created: 2027-01-02
updated: 2027-01-02
deps: []
priority: 3
stages:
  - {stage: proposed, at: 2027-01-02T07:06Z}
---

# T-269 · A CRAP run judges the function a change past its read end belongs to

## Behaviour

A CRAP evidence run finds each function's text by reading it, since crapper gives no line, and leaves out a function whose text is the same at the head and the merge base (ADR-0070). Where the reading ends a function too early, a change after that end is in no function's text, and the function is left out though it changed. T-260's verifier found one such layout: a function bound to a name whose body continues on a line that opens with a closed block comment, `const f = (n) => base(n)` and then `/* scale */ * 2;`. Other unusual layouts may do the same.

- In that layout the function is judged when the change touches the continued line.
- A changed line that lies in no function's read text, and that the run cannot show to stand outside every function, makes the function above it judged. This closes the other layouts without naming each: a doubt is judged, as ADR-0070 clause 1 says.
- A function whose text did not change is still left out when the change beside it is plainly outside it: an import, a comment, a blank line, or a whole new function.
- This lands before T-159's gate can be set to `enforce`.

## Acceptance

- In the CRAP edges suite, with a stub `crapper`, the layout above ends `over` when only the continued line changed and the function scores 50. It goes red on today's program.
- So does a second layout that the reader cuts short, one the build finds and names.
- An untouched function at 50 stays unjudged beside an added import, comment, blank line or function.
- T-157's approved suite passes unchanged.

Tier: implementer
Confidence: medium
Class: toil
Label: none
Risk: high invisible
Risk-confidence: high
