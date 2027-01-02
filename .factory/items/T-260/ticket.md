---
id: T-260
type: ticket
title: A CRAP evidence run judges only the functions the change touched
parent: agentic-sdlc
class: toil
stage: done
created: 2027-01-01
updated: 2027-01-02
deps: []
priority: 3
stages:
  - {stage: proposed, at: 2027-01-01T19:21Z}
  - {stage: ready, at: 2027-01-01T20:51Z}
  - {stage: build, at: 2027-01-02T05:11Z}
  - {stage: review, at: 2027-01-02T05:19Z}
  - {stage: qa, at: 2027-01-02T07:06Z}
  - {stage: done, at: 2027-01-02T07:06Z}
links:
  pr: "#1209"
approved_by: "agranado"
approved_at: 2027-01-01T20:51Z
review:
  outcome: approved
  commit: "395f0750db154c9b90d76aaaa7924069543bb7ba"
  by: "claude-agent (delegated by operator, 2026-12-30): review-pr did not block and the verifier, on the author's own provider, passed at the final head; its finding on a continued one-line function is filed as a follow-up (#1209)"
  at: 2027-01-02T07:06Z
qa:
  outcome: pass
  by: "claude-agent (delegated by operator, 2026-12-30): #1209 landed, QA suites green on main"
  at: 2027-01-02T07:06Z
---

# T-260 · A CRAP evidence run judges only the functions the change touched

## Behaviour

`agentic-sdlc evidence crap` runs crapper on the files the change since the merge base touched. crapper scores every function of such a file and gives no line, so the run prints, records and judges functions nobody changed. PRD-20's R1 asks for one line per changed function, and T-159's gate would block a change for an old function it never touched. T-157 shipped it so as a known limit.

A run also ends `pass` when crapper found nothing it can score, such as a change in a language it does not read. It prints the same last line, `crap: pass`, as a run in which every function scored low. Only the missing function lines and the event's count, `data.functions=0`, tell them apart, and nothing says why there are none.

- A function is judged when the change added it or changed its text. Its score does not say so: a function rewritten and still at 31 is a changed one, and an untouched one whose score moved with its tests is not. Any other function is neither printed nor recorded as the change's.
- A function that cannot be matched with one at the merge base, renamed or moved, is judged as added. crapper names no line, so how a run sees a changed text is the build's first question. Where it cannot tell, the function is judged. That is wider than the changed function of PRD-20's R1 and R4, though narrower than today, and approving this ticket accepts it.
- A run with no function to judge says so, in its last line and in its event's reason, apart from a run whose scores are all low. Its outcome stays `pass`, as T-157's approved test of an empty change asks.
- ADR-0065 and `docs/specs/evidence.md` leave the untouched function to T-159. This ticket settles it instead, in a decision record of its own that amends ADR-0065, and brings the spec up to date.
- This lands before T-159's gate can be set to `enforce`. T-159 is approved, so its edges stay as they are, and the operator holds the order.

T-157's acceptance tests are approved. IF one of them cannot pass with this rule, THEN the build stops and the operator approves the change to it first.

## Acceptance

- In a suite with a stub `crapper`: a file holding an untouched function at 50 and a changed one at 10 ends `pass` and prints the changed one alone.
- A function at 50 that the run can match with one at the merge base, and whose text is the same there, never makes the run `over`, though the change touches its file and whatever it scored there. A new one at 50 does, and so does one in that file whose name crapper gives as two words, which the run shows as `?` and can match with nothing.
- A function whose text changed and whose score stayed at 50 makes the run `over`.
- A change that leaves no function to judge, whether crapper selects no file or none of a selected file's functions changed, ends `pass` with a last line and a recorded reason that a run with low scores does not have.

Tier: implementer
Confidence: low
Class: toil
Label: none
Risk: high invisible
Risk-confidence: medium
