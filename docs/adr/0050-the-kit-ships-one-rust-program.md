# ADR-0050: The kit ships one Rust program, and its code may move into it

- **Status**: Accepted
- **Date**: 2026-12-06
- **Deciders**: the operator (D-05 decisions, 2026-12-02 and 2026-12-04; PRD-17 approved 2026-12-05); written by the implementer session for T-106; the merge of this record's pull request is the operator's yes
- **Supersedes / amends**: — (the sh-and-git rule it retires had no record of its own; D-05's brief and decisions named ADR-0001, the self-hosting record, by mistake, and are corrected with this record)
- **Superseded by**: —

## Context and problem statement

Since the kit's first release its code has been POSIX sh and git, by a rule
written only in the kit's manual ("What this repo is") and its README: the
kit's core runs before a consumer project has chosen a toolchain, so it may
not need one. The docs harness is the one exception, and it is optional — the
gate falls back to a reduced sh form without node.

The rule held because it kept setup free of dependencies: a person clones a
tag, runs `sh bootstrap.sh`, and every gate, guard and the trace work with
what any Unix machine already has. Nothing was installed, nothing was
fetched, and the kit could not break on a toolchain it never asked for.

It has two costs the operator wants removed (D-05, PRD-17 §2). No mutation
tester or CRAP scorer covers sh, so the code that judges every other change —
the gates, the guards, the trace — is the one part of the kit nobody can
measure. And getting and updating the kit is manual: a clone, a bootstrap,
and a long recipe in `UPDATING.md` applied by hand for each release, with
nobody told a new one exists.

## Decision drivers

- The kit's own judging code becomes measurable by mutation testing.
- A consumer still needs no language toolchain to run the kit.
- No behaviour exists in two live implementations at once.
- Every behaviour stays asserted by an sh suite driving the program from the outside.

## Considered options

1. **One Rust program, `agentic-sdlc`, built from this repository, that carries the kit and takes its code one tool at a time** *(chosen)*.
2. **Keep the sh-and-git rule** — rejected: the kit's judging code stays unmeasurable, and installing and updating stay manual.
3. **Ship sh and Rust side by side until the last tool is ported** — rejected: every change is made twice and the copies drift (PRD-17 §9).
4. **A Rust rewrite in one step** — rejected: a horizontal layer with no suite to referee it; ported one tool at a time, each behind its unchanged suite, every step is judged.

## Decision outcome

Chosen: **option 1**.

1. **The sh-and-git rule is retired.** The kit's code may be Rust, in one
   program, `agentic-sdlc`, built with cargo from the Cargo manifest at the
   repository's root.
2. **One version.** The program's version is the shared layer's version in
   `VERSION`, read at build time; nothing else names it. `agentic-sdlc
   version` prints it.
3. **The program carries the kit.** It embeds, at build time, the kit's files
   for its version — the files git would hand over from the tree it is built
   from — so it can bootstrap a project with no clone.
4. **Bootstrap is not ported here.** `agentic-sdlc bootstrap` writes the files
   it carries into the git repository it is run in and runs their own
   `bootstrap.sh`, so bootstrap keeps one live implementation until a later
   record ports it.
5. **A consumer needs no toolchain.** The program is what a consumer runs,
   ready-built; its sources are the kit's own, and bootstrap strips them like
   every kit-authoring file.
6. **Tools move one at a time.** Each port keeps the tool's existing sh suite,
   unchanged, as its referee; the sh implementation it replaces is removed in
   the same change, never left as a second live copy.
7. **Suites stay sh.** Every behaviour is asserted by an sh suite under
   `tests/` driving the built program; the program's own unit tests run with
   `cargo test` in a CI job beside them.
8. **Explicit non-goal**: publishing the program (ready-built files, checksums,
   `install.sh`, the nudge, `update`) and the first port are later PRD-17
   tickets; until the first port, a consumer's project still runs on sh and
   git alone.

## Consequences

- **Good**: the kit's code can move into a language mutation testing and CRAP
  measure, and a project can be bootstrapped from one binary.
- **Bad / trade-off**: building the kit now needs a Rust toolchain on the
  kit's own machines and CI; the program embeds a copy of the kit, so every
  release binary is several megabytes.
- **Neutral**: the manual's "What this repo is" and the README describe Rust
  beside sh; consumer trees are unchanged.
- **Honest limitation**: the embedded kit is whatever git lists in the tree
  at build time, working changes included — a program built from a dirty tree
  carries the dirt. Building from a release tag is what makes it that
  release's kit.

## More information

- Implemented in: T-106 (PRD-17, D-05), `Cargo.toml`, `build.rs`, `src/`;
  held by `tests/program.test.sh` and `docs/specs/distribution.md`.
- Related: ADR-0001 (the kit self-hosts its constitution — not this rule).
