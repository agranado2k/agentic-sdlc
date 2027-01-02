---
id: T-265
type: ticket
title: The kit's wrappers say why the tier policy could not be found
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

# T-265 · The kit's wrappers say why the tier policy could not be found

## Behaviour

The kit's wrappers for the trace, the risk rule and the ruling recorder ask the resolver's wrapper for the tier policy and throw its stderr away. With the program missing, or too old to know the resolver, they say only that no policy was named and to run from the kit's root. With the program missing, the line naming the install command is lost; with an older one, the program's answer is its usage text, which names no install command, and that is lost too. Either way the advice is wrong. Found in T-126's build.

- When the resolver's wrapper fails at the kit's root, each of the three prints what that wrapper said on stderr beside its own line, which no longer says to run from the root.
- With a program too old to know the resolver, each also says so and names the kit's `install.sh`, as the trace's forward does for its own version gap.
- Away from the kit's root, where there is no resolver's wrapper to run, each says what it says today. The exit stays 2 in every case.
- The trace hooks read the tier names from the program's one list, instead of a second copy of it. This changes no behaviour, so it is a commit of its own.

## Acceptance

- With no program on PATH, and with a stand-in for an older one that prints its usage and exits 2, a suite finds `install.sh` named on each wrapper's stderr, exit 2 and nothing recorded, and goes red on today's wrappers.
- The trace suite's check of the wrapper with no resolver beside it passes unchanged.
- The list of the four tier names stands once in the program's sources outside its tests, and the trace hooks' suites pass unchanged.

Tier: implementer
Confidence: high
Class: toil
Label: ready-for-agent
Risk: low
Risk-confidence: medium
