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

More ideas from the operator: _(waiting)_
