# ADR-0059: A program built from a tag alone says it carries no history

- **Status**: Accepted
- **Date**: 2026-12-26
- **Deciders**: the operator (factory ticket T-213, approved 2026-12-20, its build delegated to the session); written by the implementer session for T-213; the merge of this record's pull request is the operator's yes
- **Supersedes / amends**: none. Builds on T-111's carried history (`build.rs`, `src/history.rs`, `src/migrate.rs`) and the release workflow's `AGENTIC_SDLC_HISTORY=required`
- **Superseded by**: —

## Context and problem statement

`agentic-sdlc update --migrate` checks each shared-layer file against the copy
the project's release shipped, so the program must carry that release's
shared layer. The build script reads it from the release's `v<version>` tag.
The release workflow checks out with `fetch-depth: 0` and sets
`AGENTIC_SDLC_HISTORY=required`, so a ready-built program carries every
release since v1.0.0, and a release build that finds no tags fails.

`cargo install --git <the kit> --tag <v>` is different. Cargo fetches that one
tag, and the checkout it builds in holds no `refs/tags` at all. The build
script finds no older release, so the program carries its own release's
shared layer and nothing else. Until now, asked to migrate a project from an
older release, it said only that it "carries no copy" of that release. That
was true, but it did not say why, or what to do about it.
`tests/tag-history.test.sh` builds a program this way and shows it.

## Decision drivers

1. When a program is built from a tag alone, it either carries the history it
   migrates from or says plainly that it does not.
2. A build from source must keep working offline and must not reach the
   network on its own. `tests/release.test.sh` holds `cargo install --tag` to
   the ready-built program's files (distribution/R4).
3. Nothing changes in a project that the program cannot migrate.
4. No change to the shared layer or to the release workflow.

## Considered options

1. **The build fetches the release tags it needs.** `build.rs` runs
   `git fetch --tags` against the checkout's origin before it reads the
   history.
2. **The program says the limit when asked.** The install docs already state
   it (T-111's fragment, for the release's `UPDATING.md` entry). The program,
   asked to migrate from a release it does not carry, names the tag its build
   lacked, says why a `cargo install --tag` build lacks it, names the
   ready-built program that carries it, and changes nothing.
3. **The build refuses.** Without the history, `build.rs` fails with a message
   naming the missing tags, as it already does under
   `AGENTIC_SDLC_HISTORY=required`.

## Decision outcome

Chosen: **option 2, the program says it**. It is the only option that keeps
every build working, offline, and still gives the person the whole answer at
the moment it matters: the missing tag, why it is missing, and the program to
install instead.

Option 1 was not taken. A build script that fetches makes `cargo build` reach
the network, which cargo's `--offline` and `--frozen` modes and sandboxed
builds forbid. Cargo's checkout also has as its origin cargo's own local git
database, not the kit's forge, and that database holds only the one tag. So
the fetch would bring nothing back unless the build script also learned the
kit's URL. That would make a build from source depend on the forge, which no
build of the program does today.

Option 3 was not taken. It turns every `cargo install --tag` into a failure,
including a build for a fresh project, a bootstrap, or a project already at
that release. The program would work for all of those cases. A refusal at
build time also comes long before anyone asks to migrate, and names a problem
the person may never have. The release workflow keeps this refusal through
`AGENTIC_SDLC_HISTORY=required`, because a published program must carry the
history.

## Consequences

- Good: a program built from a tag alone keeps building, bootstrapping and
  migrating a project already at its own release. Asked to migrate from an
  older release, it exits 1, writes no branch, commit or edit, and its one
  stderr line names the tag `v<project>` that its build's checkout lacked,
  `cargo install`, and `install.sh`.
- Good: no change to `build.rs`, the release workflow or the shared layer.
- Bad: the limit shows up only when the person asks to migrate, not at
  install. A person who installs from source learns it then and must install
  again. The docs half (T-111's fragment, carried into `UPDATING.md` at the
  release) is the earlier warning.
- Neutral: a project older than v1.0.0, which no program migrates, keeps the
  old message, since no tag would give the program that release's shared
  layer.

## More information

- Held by `tests/tag-history.test.sh`: a fixture copy of this tree tagged at
  two releases, the program `cargo install`ed at the later one, and a project
  at the earlier one. The program reports its tag's version and refuses the
  migration with the message above, and the project stays untouched.
- The message is `missing_release` in `src/migrate.rs`.
