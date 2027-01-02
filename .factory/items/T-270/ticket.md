---
id: T-270
type: ticket
title: The replay report never scores a run that stopped early
parent: agentic-sdlc
class: toil
stage: proposed
created: 2027-01-02
updated: 2027-01-02
deps: []
priority: 3
stages:
  - {stage: proposed, at: 2027-01-02T08:13Z}
---

# T-270 · The replay report never scores a run that stopped early

## Behaviour

The replay's `run` stops early in two cases: three spawns in a row fail the same way (replay/R13), or the broker's check of a report cannot run (replay/R26). Either way it leaves the reason in the run's `stopped` file, and the run stays on disk. `report` reads the newest stored run on the test set, and the one before it for the verdict, and never looks for that file. The trials the stop left unrun or unchecked then count as reviews that found nothing. So recall, the false-alarm rate and the cost per review all read too low, and the verdict against a stopped run, or of one, compares two different amounts of work: it can hide a `worse`, or read `better` only because the run before stopped. Found by T-243's review (PR 1215).

- `report` never takes a stopped run as the newest run or as the previous one. It reads the newest test-set run that did not stop, and compares it with the one before that did not stop either.
- It names each stopped run it passed over, with the recorded reason on one line, so that a missing measurement is seen and not taken for a good one.
- IF every stored run on the test set stopped, THEN `report` refuses, prints no measure, and says so apart from having no run at all.
- A stopped run stays on disk, as it does today: its reports can still be read by hand.
- The replay's living spec gains the rule, citing this ticket, and the root manual's row on the replay, which says `report` reads the newest test-set run, says it too.

Two other ends write no `stopped` file: one from outside, by a kill or a closed terminal, and one of `run`'s own refusals partway, such as a case it cannot check out. This ticket leaves both out, and the spec names them as a known limit.

## Acceptance

- In the replay report suite, with stored fixtures: a stopped run newer than a full one leaves the full run's measures as they were without it, and the report names the stopped one. It goes red on today's script.
- A stopped run between two full ones is passed over, and the verdict names and compares the two full ones. It goes red on today's script.
- With only stopped runs on the test set, `report` exits non-zero and prints no recall, false-alarm, cost or verdict line.
- The suite spawns no real agent CLI, and the replay's existing suites pass.

Tier: implementer
Confidence: high
Class: toil
Label: none
Risk: high invisible
Risk-confidence: medium
