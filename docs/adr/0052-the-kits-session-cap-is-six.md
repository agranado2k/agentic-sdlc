# ADR-0052: The kit's session cap is six

- **Status**: Accepted
- **Date**: 2026-12-11
- **Deciders**: the operator (agranado), 2026-12-11
- **Supersedes / amends**: ADR-0029, in its value only: the kit's `AGENT_WINDOW_SESSIONS` moves from `3` to `6`
- **Superseded by**: —

## Context and problem statement

ADR-0029 held a frontier's session cap to the vendor's usage window. It set the
kit's own value at three, after the usage window stopped every parallel session
at once five times during PRD #742's wave. The mechanism stays as it was: the
value lives in the kit's two policy twins, and `--session-cap <n>` prints the
lower of `<n>` and the window.

On 2026-12-11 the operator asked to run ten or more tickets in parallel. In the
same decision, the shared-layer releases were batched per wave (a separate
record) so that the ticket frontier can actually be that wide. A cap of three
would then hold back a frontier that has room for more.

## Decision

The kit's usage window is **six** review-bearing sessions: `AGENT_WINDOW_SESSIONS='6'`
in `scripts/agents.kit.config.sh` and `scripts/agents.kit.codex.config.sh`. The
shipped `scripts/agents.config.sh` stays empty, as ADR-0029 has it.

The operator chose six over ten as a middle step: watch the usage window at six,
and raise the cap again by a new record once a wave has run there without a stop.

## Consequences

- **Good**: up to six tickets build and review at once, twice the throughput
  of three on a frontier that wide.
- **Bad**: a usage-window stop now takes down up to six sessions at once, not
  three. The repeated-failure stop (`REPEATED-FAILURE.md`) and the trace's
  stopped runs are where such a stop shows; `/retro` reads them.
- **Neutral**: nothing else moves. `tests/agents-tiers.test.sh` reads the kit's
  value from the policy file, so it holds the new value without an edit.
