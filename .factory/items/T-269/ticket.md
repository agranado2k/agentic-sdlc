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

A CRAP evidence run finds each function's text by reading it, since crapper gives no line, and leaves out a function whose text is the same at the head and the merge base (ADR-0070). Where the reading ends a function too early, a change after that end is in no text the run compares, and the function is left out though it changed. T-260's verifier found one such layout: a function bound to a name whose body continues on a line that opens with a closed block comment, `const f = (n) => base(n)` and then `/* scale */ * 2;`. Today's reader cuts two more short: a body whose line ends in `*` and goes on in the next, `const f = (n) => n *` and then `2;`, and one that goes on with a word, `const f = (n) => n` and then `instanceof A;`. There may be others.

- In these layouts the function is judged when the change touches the continued line.
- Where the run cannot show that the first code after a function's read end, past blank lines and comments, starts something of its own, the function's end is not known. The function is then judged when anything changed from its read end up to the first line shown to start something of its own, and may be judged when nothing did. This closes the layouts nobody named: a doubt is judged, as ADR-0070's clause 1 says.
- T-260's rule stays for a function whose end is known. With the same text at the merge base it is left out where ADR-0070's clauses 4 and 5 leave it out, whatever the change did after it: an import, a comment, a blank line, another function, or a statement of its own such as `const LIMIT = 4;`.
- The known limit in `docs/specs/evidence.md` is brought up to date, and a decision record of its own amends ADR-0070 where the build changes what that one says.
- This lands before T-159's gate can be set to `enforce`. T-159 is approved, so its edges stay as they are, and the operator holds the order.

## Acceptance

- In the CRAP edges suite, with a stub `crapper`, a function at 50 in each of the three layouts above ends the run `over` when only its continued line changed. Each goes red on today's program.
- So does a function at 50 in a layout not named above, over more than one continued line and with only the last of them changed: `const f = (n) => n`, then `% 2`, then `% 3;`, each at the margin.
- An untouched function at 50, `const f = (n) => n;` with `const LIMIT = 4;` on the next line, is not judged and the run ends `pass` when the change beside it adds a comment, a blank line, an import or a function scored low, or changes `LIMIT`. So is one with a body in braces that ends on its own `}`.
- T-157's approved suite passes unchanged, and so does every case T-260 added to the CRAP edges suite.

Tier: implementer
Confidence: medium
Class: toil
Label: none
Risk: high invisible
Risk-confidence: high
