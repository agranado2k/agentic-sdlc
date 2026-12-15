# ADR-0056: The trace writes through the agentic-sdlc program

- **Status**: Accepted
- **Date**: 2026-12-14
- **Deciders**: the operator (PRD-17, 2026-12-05: consumers install the program from the first release that ships it; factory ticket T-112's rulings, 2026-12-14); written by the implementer session for T-112; the merge of this record's pull request is the operator's yes
- **Supersedes / amends**: none — builds on ADR-0024 clauses 1, 4 and 5 (the line, emit is never load-bearing, one short write) and ADR-0050 (the kit ships one Rust program); ADR-0024 is at its amendment ceiling (ADR-0021), so this is a record of its own
- **Superseded by**: —

## Context and problem statement

PRD-17 moves the kit into one program, a tool at a time, behind its
unchanged sh suites; the trace writer is the first tool ported. Its line,
its blob store, its refusals and its exit statuses are ADR-0024's, and they
must not move: every reader of the trace is still sh, and so is every caller.
What moves is who writes the line, and so a new failure exists that the sh
writer could not have — the writer may not be installed.

## Decision drivers

1. One writer of the line, never two: a fallback writer would drift from the
   program unseen.
2. No caller changes: `sh scripts/trace.sh emit …` stays the one command.
3. ADR-0024 clause 4: a trace error is never in an exit status a caller acts
   on, and an unconfigured trace is a working state that needs nothing.

## Considered options

1. **`trace.sh emit` forwards to `agentic-sdlc trace emit`; no program is a
   one-line refusal** *(chosen)*.
2. **Forward when the program is installed, else write in sh** — rejected:
   two live writers, the drift driver 1 rules out, and PRD-17 decided there
   is no sh fallback.
3. **Callers call the program directly** — rejected: every skill, hook and
   script would change, against driver 2.

## Decision outcome

Chosen: **option 1.**

1. **`sh scripts/trace.sh emit` forwards its arguments, unchanged, to
   `agentic-sdlc trace emit`**, which writes the line, the blob and the exit
   status ADR-0024 clauses 1 and 5 describe. `begin`, `end` and `outcomes`
   write their events through the same forward; every other subcommand stays
   in sh. The sh writer's body is gone.
2. **What only sh can answer stays in sh and is handed over** in the
   program's environment: the policy file, sourced by `trace.sh`; the run
   stack, which `begin` and `end` keep, answered as the session, run and
   parent; the resolved directory; and the kind, outcome, shape and
   required-key tables of the `trace.sh` that forwards, so a line is held to
   the tables its own checkout's readers judge it by. Called directly, the
   program reads the tables it was built with and the environment alone.
3. **Unconfigured, an emit needs no program**: the note and exit 0, as
   ADR-0024 clause 2 has it. A dry run is forwarded either way, since it
   prints a line.
4. **No program on `PATH`, with the trace configured: one line naming the
   install command on stderr, exit 127, nothing written.** It is neither of
   ADR-0024 clause 4's two emitter states: not a caller error (exit 2 would
   tell the caller to fix its command) and not a trace error hidden from the
   exit status (a missing writer that exited 0 would record nothing in
   silence). 127 is the shell's own "command not found". Call sites still end
   `|| :`, so no skill's outcome changes; a refused `begin` or `end` leaves
   its run stack untouched.
5. **Releasing it is a MAJOR** (1.0.0): a consumer installs the program to
   keep recording.

## Consequences

- Every machine and CI job that records through a configured trace needs the
  program on `PATH`; the kit's own CI builds it in each such job.
- The trace's suites run unchanged against the forward but for one case that
  read the deleted sh agent-type filter as text (operator, T-112).
- Held by `tests/trace-program.test.sh` (distribution/R21 to R23).

## More information

PRD-17 (factory item), `docs/specs/distribution.md` R21 to R23, ADR-0024,
ADR-0050.
