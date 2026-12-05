---
id: PRD-17
type: prd
title: The kit ships as one Rust program that installs and updates itself
parent: D-05
stage: approved
created: 2026-12-04
updated: 2026-12-05
stages:
  - {stage: draft, at: 2026-12-04T21:45Z}
  - {stage: review, at: 2026-12-05T16:51Z}
  - {stage: approved, at: 2026-12-05T16:51Z}
approved_by: "agranado"
approved_at: 2026-12-05T16:51Z
---

# PRD-17 · The kit ships as one Rust program that installs and updates itself

## 1. Objective

Ship the kit as one program, `agentic-sdlc`, built from Rust and published with every release as ready-built files for each platform, so that a person installs it with one command and their yes, is told when a newer release exists, updates it with the release's migrations applied, and the kit's code begins moving to a language that mutation testing and CRAP can measure, starting with the trace writer (D-05, operator, 2026-12-04).

## 2. Problem Statement

The kit's code is POSIX sh and git, by a rule that the kit's core must run before a consumer project has chosen a toolchain. That rule has kept setup free of dependencies, but it has two costs the operator wants removed. First, no mutation tester or CRAP scorer covers sh (D-05 research.md, S-2 and S-4), so the kit's own gates, guards and trace, the code that judges every other change, are the one part of the kit nobody can measure. Second, getting and updating the kit is manual: a person or an agent clones a tag and runs `bootstrap.sh`, and taking a new release means following `UPDATING.md`, a 4,000-line recipe read and applied by hand or by an agent, one release at a time. Nobody is told that a new release exists. The rule itself was never written down as a decision: it lives only in the kit's manual and README, so reversing it needs its first record.

## 3. Solution

- **One program.** Each kit release publishes `agentic-sdlc` for Linux (x86-64 and ARM64, statically linked) and macOS (x86-64 and ARM64), with a `SHA256SUMS` file. It needs no Rust and no runtime to run. Anyone who wants a specific version builds the same program with `cargo install --git <the kit> --tag <version>`.
- **The kit inside it.** The program carries the kit's files for its version, so it can bootstrap a project with no clone. In this PRD, `agentic-sdlc bootstrap` unpacks them and runs their own `bootstrap.sh`: bootstrap itself is ported later (D-05 PRD 3), so it never exists in two live versions.
- **Install with a yes.** The kit's setup page for agents points at `install.sh`. It detects the platform, shows what it will download and where it will put it, asks for the person's yes, checks the checksum, installs the program and runs `agentic-sdlc bootstrap`.
- **A nudge.** At most once a day, the program prints one line when a newer release exists, for example `agentic-sdlc v0.141.0 is out (you have v0.140.0) — run: agentic-sdlc update`. Offline it says nothing and blocks nothing.
- **Update with a yes.** `agentic-sdlc update` shows what changes, asks for a yes, replaces itself, runs the release migrations from the project's version to the new one in order, stops rather than overwrite a shared-layer file the project edited, and leaves the result on a branch for review. Each developer updates on their own schedule; the program warns when a project's shared layer is newer than itself (operator, 2026-12-04, Q9).
- **The first port.** The trace writer, `trace emit`, moves into the program. `sh scripts/trace.sh emit …` keeps working by forwarding to it, so every skill and hook is unchanged, and the trace's existing suite, unchanged, is the referee. The trace's readers stay in sh until D-05 PRD 3.

## 4. User Stories

1. As a person setting up the kit, I want one install command that asks before it downloads anything, so that I get the kit without installing a toolchain and without code arriving behind my back.
2. As a developer on a consumer project, I want to be told when a newer kit release exists, so that I do not fall behind without knowing.
3. As a developer on a consumer project, I want an update that applies the release's migrations for me and stops before overwriting my edits, so that taking a release is one reviewed branch instead of a recipe.
4. As someone who needs a specific version, I want to build the program from a tag with cargo, so that I am not tied to the ready-built files.
5. As the operator, I want the kit's code to move into Rust one tool at a time behind its existing suite, so that mutation testing and CRAP can measure it without a big-bang rewrite.

## 5. Scenarios

**UC1 — Install the kit.**
Actor: a person, or an agent following the kit's setup page for them. Goal: the program installed and a project bootstrapped.
1. The person runs the install command named in the kit's agent setup page.
2. `install.sh` detects `linux-x86_64`, resolves the newest release `v0.140.0`, and prints the file it will download, its checksum source, and the install directory `~/.local/bin`.
3. The person answers `yes`.
4. It downloads the file and `SHA256SUMS`, checks the file's checksum, and installs `agentic-sdlc` into `~/.local/bin`.
5. It runs `agentic-sdlc bootstrap` in the project directory, which unpacks the kit the program carries and runs that copy's `bootstrap.sh`.

Extensions:
2a. The platform is not one of the four: it prints the platforms it supports and the `cargo install` command, and exits non-zero having downloaded nothing.
3a. The person answers anything but `yes`: it downloads nothing and exits non-zero.
4a. The checksum does not match: it deletes the download, installs nothing, and exits non-zero naming the file.
5a. The install directory is not on `PATH`: it prints the line to add it, and still installs.

*Accept:* against a fake local release holding four platform files and `SHA256SUMS`, with the platform stubbed to `linux-x86_64`, `install.sh` answered `yes` installs exactly the linux-x86_64 file into a temporary prefix and bootstraps a project identical, file for file, to one `sh bootstrap.sh` builds; answered `no`, or given a corrupted file, it installs nothing.

**UC2 — Be nudged.**
Actor: a developer running any kit command. Goal: knowing a newer release exists.
1. The developer runs `agentic-sdlc trace emit …` through a skill on the morning after `v0.141.0` was tagged.
2. The program finds it has not checked today, asks the release feed, and prints one line on stderr: `agentic-sdlc v0.141.0 is out (you have v0.140.0) — run: agentic-sdlc update`.
3. A second command the same day prints no nudge.

Extensions:
2a. The release feed cannot be reached: the program prints nothing and the command runs as normal.
2b. The project's shared layer is newer than the program: the program prints one warning naming both versions.
1a. A pull request has just been merged in the project: the program checks the release feed then, whatever the day, and on a newer release offers `agentic-sdlc update`, which still changes nothing before a `yes`.

*Accept:* with an injectable clock and a fake feed, the nudge prints once per day and never offline, the command's own output and exit status are unchanged either way, and a project at a newer shared layer than the program prints the warning.

**UC3 — Update a project.**
Actor: a developer. Goal: the project on the new release, on a branch for review.
1. The developer runs `agentic-sdlc update` in a project at `v0.140.0`.
2. The program prints the releases between `v0.140.0` and `v0.142.0`, their notes, and the migrations it will run, and asks for a yes.
3. The developer answers `yes`.
4. The program downloads and checks the new program and replaces itself.
5. It creates a branch `kit-update/v0.142.0` and runs the migrations for `v0.141.0` and then `v0.142.0`, each copying its release's shared-layer files and making its own changes.
6. It commits the result on that branch and prints the branch name for the developer to review and merge.

Extensions:
3a. The answer is not `yes`: nothing changes.
4a. The checksum does not match: the program is not replaced and nothing else changes.
5a. A shared-layer file the migration would overwrite differs from the copy its old release shipped: the migration stops, names the file, shows the difference, and leaves the branch with the migrations done so far and no commit for the stopped one.
5b. The project is older than the first release that ships the program: the program names the last release whose `UPDATING.md` recipe applies by hand and stops.

*Accept:* against a fake feed with releases N, N+1 and N+2 and one migration each, `update` answered `yes` replaces the program, runs both migrations in order on a new branch and commits; with one shared-layer file edited by hand, it stops at that file, names it, and commits nothing for that migration.

**UC4 — Build a chosen version.**
Actor: a developer with Rust installed. Goal: a specific version of the program.
1. The developer runs `cargo install --git https://github.com/agranado2k/agentic-sdlc --tag v0.140.0`.
2. They run `agentic-sdlc version` and it prints `v0.140.0`.
3. Install, nudge and update behave as for the ready-built file.

*Accept:* a program built by cargo from a tag reports that tag's version and carries the same kit files as the ready-built file of that tag.

**UC5 — The trace writer runs in the program.**
Actor: a skill or hook recording an event. Goal: the same event, written by the program.
1. A skill runs `sh scripts/trace.sh emit kind=review.verdict subject=pr:#120 outcome=pass`.
2. `trace.sh` forwards `emit` and its arguments to `agentic-sdlc trace emit`.
3. The program writes the event line the sh writer would have written and exits with the status it would have.

Extensions:
2a. The program is not installed: `trace.sh emit` prints one line saying so with the install command, and exits non-zero; it never writes the event silently another way.

*Accept:* the trace's existing suite passes unchanged against the forwarding `trace.sh`, and fails with the not-installed message when the program is absent.

**UC6 — A release publishes the program.**
Actor: the operator tagging a release. Goal: the four platform files and their checksums on the release.
1. The operator lands a release and the landing script tags its merge commit `v0.140.0`.
2. The release workflow builds the program for the four platforms from that tag, with the kit's files for that tag inside it.
3. It attaches the four files and `SHA256SUMS` to the release.

*Accept:* the release workflow's definition builds exactly the four platforms on a version tag and attaches `SHA256SUMS`; the first real tag's release page shows the five files, recorded in the diary.

## 6. Requirements

Area: distribution

R1. The kit SHALL publish, for each release tag, the program built for linux-x86_64, linux-aarch64, macos-x86_64 and macos-aarch64, and one `SHA256SUMS` file covering them. [UC6 3]
R2. The program SHALL run with no Rust toolchain and no language runtime installed. [UC1 4]
R3. The program SHALL carry the kit's files for the version it reports, and SHALL report that version with `agentic-sdlc version`. [UC4 2]
R4. WHEN the program is built with `cargo install --git <the kit> --tag <version>`, it SHALL report that version and carry the same kit files as the ready-built file of that tag. [UC4 Accept]
R5. WHEN the operator runs `agentic-sdlc bootstrap`, the program SHALL unpack the kit files it carries and run their own `bootstrap.sh`, producing the same project, file for file, that running that `bootstrap.sh` from a clone of the same tag produces. [UC1 5]
R6. WHEN `install.sh` runs, it SHALL print the platform, the release, the file it will download and the install directory, and SHALL download nothing before the person answers `yes`. [UC1 2, 3]
R7. IF the person answers anything but `yes`, THEN `install.sh` SHALL download nothing and exit non-zero. [UC1 3a]
R8. IF the platform is not one of the four published, THEN `install.sh` SHALL print the supported platforms and the `cargo install` command and exit non-zero with nothing downloaded. [UC1 2a]
R9. IF a downloaded file's checksum does not match `SHA256SUMS`, THEN `install.sh` SHALL delete it, install nothing and exit non-zero naming the file. [UC1 4a]
R10. WHEN the checksum matches, `install.sh` SHALL install the program into the install directory and run `agentic-sdlc bootstrap`. [UC1 4, 5]
R11. IF the install directory is not on `PATH`, THEN `install.sh` SHALL print the line that adds it. [UC1 5a]
R12. WHEN a kit command runs and the program has not checked the release feed that calendar day, the program SHALL check it and, if a newer release exists, print one nudge line on stderr naming both versions and the update command. [UC2 2]
R13. The program SHALL check the release feed at most once per calendar day. [UC2 3]
R14. IF the release feed cannot be reached, THEN the program SHALL print nothing about releases, and the command's output and exit status SHALL be unchanged. [UC2 2a]
R15. IF the project's shared-layer version is newer than the program's, THEN the program SHALL print one warning naming both versions. [UC2 2b]
R16. WHEN the developer runs `agentic-sdlc update`, the program SHALL print the releases between the project's version and the newest, their notes and their migrations, and SHALL change nothing before the developer answers `yes`. [UC3 2, 3a]
R17. WHEN the developer answers `yes`, the program SHALL download the new program, check its checksum, and replace itself only when it matches. [UC3 4, 4a]
R18. WHEN the program has replaced itself, it SHALL create a branch named for the new version and run each release's migration in version order on it, committing each migration separately. [UC3 5, 6]
R19. IF a shared-layer file a migration would overwrite differs from the copy its old release shipped, THEN the migration SHALL stop, name the file, show the difference, and commit nothing for that migration. [UC3 5a]
R20. IF the project is older than the first release that ships the program, THEN `update` SHALL name the last release whose `UPDATING.md` recipe applies by hand, and stop. [UC3 5b]
R21. WHEN `sh scripts/trace.sh emit` runs, it SHALL forward its arguments to `agentic-sdlc trace emit`, which SHALL write the same event and exit with the same status the sh writer did. [UC5 2, 3]
R22. IF the program is not installed, THEN `sh scripts/trace.sh emit` SHALL print one line naming the install command and exit non-zero, writing no event. [UC5 2a]
R23. The trace's existing suite SHALL pass unchanged against the forwarding `trace.sh`. [UC5 Accept]
R24. WHEN a merge lands on the project's default branch, the program SHALL check the release feed and, if a newer release exists, offer `agentic-sdlc update`, changing nothing before a `yes`. [UC2 1a]

## 7. Implementation Decisions

- **A new decision record reverses the sh-and-git rule.** That rule (the kit's core needs only `sh` and `git`) has no record of its own: it is stated in the kit's manual and README, and ADR-0001 is the self-hosting record, not this rule (D-05's brief and decisions name ADR-0001 by mistake; correct them when this PRD lands). The first ticket writes one record: it states the old rule, why it held, and that the kit now ships one Rust program, and the manual's "What this repo is" section and the README change with it.
- **One program, one version.** The program's version is the shared layer's version in `VERSION`; the program carries the kit's files for that version. Nothing ships a program and a kit tree of different versions.
- **Bootstrap is not ported here.** `agentic-sdlc bootstrap` unpacks the carried files to a temporary directory and runs their own `bootstrap.sh`, so bootstrap has one live implementation until D-05 PRD 3 ports it.
- **The first port is `trace emit` only.** `trace.sh emit` becomes a forward to `agentic-sdlc trace emit`; every other trace subcommand stays in sh until D-05 PRD 3. The event line format is unchanged, so readers in sh and the writer in Rust agree by the existing suite, not by a second spec.
- **Migrations start with the program.** Each release from the first that ships the program carries its migration as code in the program; `UPDATING.md`'s older recipes stay as they are, applied by hand for earlier versions. A migration's check for an edited shared-layer file compares against the files the old release's program carries.
- **The kit never fetches code without a person's yes.** `install.sh` and `update` each ask before any download; an agent following the setup page stops at that question for its human (the kit's trust boundary). The release feed check of the nudge downloads release metadata only, never code.
- **The setup entry page stays frozen.** The install steps go into the kit's agent bootstrap page, read at the release tag; the frozen entry page and its ceiling, held by the setup suite, do not grow.
- **Consumers install the program from the first release that ships it** (operator, 2026-12-05). That release, which forwards `trace.sh emit` to the program, is a major shared-layer release, and consumers take it with the program; there is no sh fallback and no kit-only period, so the trace never has two live writers. From then on the program is upgraded with the kit: after every merge in the project, the landing script and a shipped post-merge hook run the release check and offer `agentic-sdlc update`, with the person's `yes` as always.
- **Suites stay sh.** Every behaviour is asserted by an sh suite under `tests/` driving the built program, as the kit's suite rule requires; Rust unit tests run with `cargo test` in a new CI job beside them.

## 8. Testing Decisions

A good test drives the program, `install.sh` or `trace.sh` through their command lines, files, standard streams and exit status, never their internals. The seams, confirmed by the operator on 2026-12-04:

1. **Bootstrap through the program.** A suite builds one project with `agentic-sdlc bootstrap` and one with `sh bootstrap.sh` from the same tree, as the kit demo's fixture does, and asserts they are identical file for file. (R3, R5)
2. **The trace port.** The trace's existing suite runs unchanged against the forwarding `trace.sh`; a new case runs `trace.sh emit` with the program absent and asserts the one-line message, the non-zero exit and no event written. (R21 to R23)
3. **`install.sh` against a fake local release.** A local directory serves four platform files and `SHA256SUMS`; the platform probe is stubbed. Cases: the right file chosen, an unknown platform, `no`, a corrupted file, a prefix off `PATH`, and the bootstrap that follows. (R6 to R11)
4. **`update`, the nudge and migrations against a fake release feed**, releases N to N+2 with one migration each and an injectable clock. Cases: one nudge a day and none offline, the warning for a newer shared layer, nothing changed before `yes`, a bad checksum, two migrations committed in order on the new branch, a stop on an edited shared-layer file, and a project older than the first program release. (R12 to R20)
5. **The release workflow.** A suite reads the workflow and asserts the four targets, the tag trigger, the kit files built in, and the `SHA256SUMS` attachment; the first real tag is a manual demo recorded in the diary. (R1, R2, R4)

Prior art: `tests/kit-demo.sh` (a bootstrapped throwaway project), `tests/setup-demo.sh` (the setup pages and the frozen entry page), `tests/trace.test.sh`, `tests/ci-timeouts.test.sh` (asserting on workflow definitions), and `tests/lib.sh`. No suite reaches the network: every release, feed and download is a local fixture.

## 9. Alternatives Considered

- **Bootstrap downloads the program itself.** Smoothest for consumers, but the kit would fetch and run code with no person's yes, which its trust boundary forbids (operator, 2026-12-04, Q9 (b)).
- **Ship sh and Rust side by side until the last tool ports.** Nobody is forced to install, but every change is made twice and the copies drift (operator, 2026-12-04, Q9 (c)).
- **A version pin per project.** Every developer on a project would run one version, but the operator chose that each developer updates on their own schedule, with the version on every trace event and a warning for a newer shared layer instead (operator, 2026-12-04, Q9 (a′)).
- **A Rust rewrite as a discovery of its own.** The session recommended it; the operator kept it in D-05 and moved it up, with later PRDs porting what they touch (operator, 2026-12-04, Q10).

## 10. Out of Scope

- Porting bootstrap, the guards, the gates and the trace's readers: D-05 PRD 3. *later*.
- Signing the released files beyond checksums: *later*, reopened by a supply-chain finding or a consumer's request (D-05 brief, Later).
- Windows: *later*, reopened when a consumer asks for it.
- Package managers (Homebrew, AUR, apt): *later*, reopened once the ready-built files have run through two releases.
- A per-project version pin: *never* in D-05 (operator, 2026-12-04, Q9).

## 11. Further Notes

- Depends on PRD-16 (D-05 PRD 1, the review replay), so the port can be judged by it; D-05 PRD 3 and every trace PRD depend on this one (D-05 brief.md `## PRDs`, item 2).
- Prior art: `bootstrap.sh`'s kit-only list (what the program must not carry to consumers), the setup pages and their suite, `trace.sh`'s writer and its suite, the landing script's release tagging.
- The release workflow is new: the kit has no release workflow today, only its CI, guards and rules workflows.
- Ids: the area `distribution` has no living spec, and no PRD not yet `done` uses `Area: distribution`, so the ids are plain `R1` to `R24`. The first ticket that covers one creates `docs/specs/distribution.md`, keeping these numbers.
