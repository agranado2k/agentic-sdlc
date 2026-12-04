# D-05 · Proposals

Phase 4, opened 2026-12-02. The operator's ideas come first, in their words; the session's options
come after them, so they don't anchor the operator's. Each option gets a PRD sketch and a diagram
(`diagrams/option-<n>.excalidraw`), and the choice is recorded at the end.

## The operator's ideas

Given as comments on the phase 3 explainer, 2026-12-02, before any option was shown:

1. **A self-improving loop.** "The case should come from the project ./trace and PRs. The system
   should evolute from these learning and transmit it to the factory (and agentic-sdlc) project so
   it can improve itself."
2. **A central trace.** "We should have a central place where any/all project should push the
   ./trace so we don't loose that and if we have different factory instance working in the same
   project, it can append the trace to the central place."
3. **The kit in Rust.** "Let's migrate the agentic-sdlc project to Rust so we can use Rust mutator
   tool."
4. **A retry cap.** "It should allow max 5 retries before it stops and raise the issue."
5. **The stamp in both places.** The verification stamp goes in a commit trailer and in the trace.

Refined the same day, after the session flagged three conflicts with recorded decisions
(decisions.md, 2026-12-02):

- Ideas 1 and 2 become one: "we should have a central place where we would have the all
  different traces from the diffrent projects (scoped by user and project id) that we can run
  /retro and lean from that and improve factory and agentic-sdlc". The chain still never reads
  its own history; `/retro` over the central store is the learning loop.
- Ideas 2 and 3 go ahead as reversals of ADR-0024 (the local trace) and ADR-0001 (the sh-and-git
  core).

The operator added no more ideas and asked to move on (operator, 2026-12-04).

## The options

Four options, each different in kind. 1 and 4 are the operator's; 2 and 3 are the session's,
from schools D and C and the measurement frame (research.md §2). The smallest is 2; the boldest
is 4. The stamp (idea 5) and the retry cap (idea 4) sit inside options 2 and 3.

### Option 1 · The central trace and a cross-project retro (operator)

- **Objective:** every project's trace reaches one service the owners read, so `/retro` learns
  across projects and improves the factory and the kit.
- **Users and scenario:** the owners run `/retro` over all projects; a consumer's risk rule asks
  the service "is this area earned?" and gets an answer, never events.
- **What it changes:** the trace writer sends anonymised events (ids from a local map, versions,
  stream and instance id) instead of keeping them; a new authenticated, append-only service; a
  narrow query interface; `/retro` reads the service. Supersedes ADR-0024.
- **Rough slices:** (1) versions, stream and instance id on every event, still local; (2) the id
  map and anonymisation; (3) the service accepting authenticated appends from one installation;
  (4) the send buffer and switching the local store off; (5) narrow questions for the risk rule,
  landing script, ruling recorder and lane; (6) cross-project `/retro`.
- **Cost and risk:** a hosted service to run and secure; private data crosses the network
  (free text is sent as written); every trace reader is rewritten; the trace script is shared
  layer, so each slice is a release. Offline behaviour must be designed.
- **Rules out:** a consumer reading its own history.
- **Evidence:** no source read builds this. Closest: S-19 ("traces are best effort, not a
  billing ledger"), S-53 (holdouts), D-02's K1. **No precedent in the research.**

### Option 2 · The review replay, local first (session; the smallest)

- **Objective:** measure the reviewer on past PRs with known outcomes, so every later harness
  change is judged by numbers.
- **Users and scenario:** the operator changes a reviewer prompt, runs the replay, and sees
  recall per stage, pass^k and cost against the last run.
- **What it changes:** a case builder over the repo's history (89 fix PRs blamed back, clean
  merged PRs as the control), an answer key per case, a replay runner (up to 5 trials a case), a
  model judge validated on hand-labelled cases, a report; the per-commit stamp in a trailer and
  the trace.
- **Rough slices:** (1) ten hand-built cases and one replay run with recall; (2) the case
  builder over git history; (3) pass^k and cost per review; (4) the judge and its validation;
  (5) the stamp.
- **Cost and risk:** tokens for every trial (5 per case); few clean cases if blame is noisy;
  the judge can be wrong.
- **Rules out:** nothing; it reads the central store later if option 1 lands.
- **Evidence:** S-14, S-7, S-33, S-53, S-31.

### Option 3 · Evidence gates rolled out by mode (session)

- **Objective:** a change counts as done only on diff-scoped evidence, and each new gate is
  watched before it blocks.
- **Users and scenario:** `/implement` runs CRAP and mutation on the diff; the gate starts in
  observe mode, logs what it would block, and the operator promotes it.
- **What it changes:** gate modes (off, observe, enforce, two-block escape); diff-scoped CRAP and
  mutation on the Node validators; property and differential tiers in the test vocabulary; held
  tests beyond acceptance tests; the stamp.
- **Rough slices:** (1) the mode switch on one existing guard; (2) the stamp; (3) mutation on
  the diff in observe mode; (4) held tests; (5) the new test tiers.
- **Cost and risk:** mutation compute; the kit's sh code stays unmeasured; enforcing without a
  replay is a guess.
- **Rules out:** nothing.
- **Evidence:** S-14, S-36, S-38, S-2, S-4, S-26, S-28, S-29, S-55.

### Option 4 · The kit rewritten in Rust (operator; the boldest)

- **Objective:** move the kit's code to Rust so mutation testing (S-4) and CRAP (S-2) cover it.
- **Users and scenario:** a kit contributor gets a mutation score on every diff to the kit;
  a consumer installs one binary before bootstrap.
- **What it changes:** every script, gate, guard and suite; the bootstrap story; a new record
  superseding ADR-0001's toolchain rule; a major release.
- **Rough slices:** one tool at a time behind the same command line, oldest suite as the
  oracle, starting with the trace writer.
- **Cost and risk:** the largest by far; consumers need a binary before they have chosen a
  toolchain, which is what the sh core avoided.
- **Rules out:** nothing in D-05, but it delays every other option that touches the scripts.
- **Evidence:** S-2, S-4 (Rust coverage). No source argues for a rewrite.

## Comparison

| Criterion | 1 · Central trace | 2 · Replay | 3 · Gates by mode | 4 · Rust |
|---|---|---|---|---|
| Measured effect (research) | None by itself | The measure itself | Unmeasured until 2 exists | None by itself |
| Cost | High: a service | Low to medium: tokens | Medium: compute | Highest |
| Reversibility | Hard: data leaves machines | Easy | Easy: modes switch off | Hard |
| Fit with the records | Supersedes ADR-0024 | Fits | Fits; settles D-02's fail-open question | Supersedes ADR-0001 |
| Time to a first demoable slice | Medium (slice 1 is local) | Short | Short | Long |
| Enough real cases (operator) | Grows cases from every project | Starts on 89 fix PRs | No | No |
| Learns from outcomes (operator) | Yes, across projects | Yes, one repo | No | No |
| Trace never lost (operator) | Yes | No | No | No |
| Bounded effort, ≤ 5 (operator) | No | Yes, trials | Yes, the two-block escape | No |
| Stamp in both (operator) | Carries it | Yes | Yes | No |
| Kit code mutation-tested (operator) | No | No | Node only | Yes |

## Recommendation

Combine **2, then 1, then 3**, and raise **4** as a discovery of its own. **[inference]**

- 2 first: it is the operator's own criterion from 2026-11-27 ("measurement first"), it is the
  shortest path to a demoable slice, and it is how 1 and 3 are later judged.
- 1 next: it answers four of the operator's criteria no other option meets, and its first slice
  (versions, stream and instance id on every event) is local and cheap.
- 3 after 2 exists, so each gate is promoted to enforce on replay evidence.
- 4 apart: it changes every file the kit ships, so it needs its own survey of the rewrite's
  cost and the bootstrap question.

**The operator's choice** (2026-12-04): **2, then 3, then 1, then 4, all inside D-05.** This
overrides the session's recommendation on two points:
- 3 comes before 1, so the gates by mode build on the replay before the central trace is built.
- The Rust rewrite is a D-05 PRD, last in the order, not a discovery of its own.

No option lost outright: all four are in, ordered.
