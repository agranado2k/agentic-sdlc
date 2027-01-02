---
id: T-151
type: ticket
title: Every emitted event carries kit, program, stream, instance and project under schema 2
parent: PRD-22
stage: ready
created: 2026-12-05
updated: 2026-12-05
deps: [T-150, T-116, T-121, T-128]
priority: 3
stages:
  - {stage: ready, at: 2026-12-05T20:59Z}
---

# T-151 · Every emitted event carries kit, program, stream, instance and project under schema 2

Part of PRD-22 (Trace identity and anonymisation): Give every trace event the kit and program versions, its stream, its installation's instance id and its project's id, and build, still on the local machine, the anonymised form of each event that the central trace will receive: private values replaced by ids keyed with a per-project key the project's developers share, the map back to the private values kept under `.trace/` and never sent, shipped as a shared-layer release (D-05, operator, 2026-12-02 to 2026-12-05).

## Behaviour

- `agentic-sdlc trace emit`, and `trace.sh emit` forwarding to it, adds `kit` (the shared-layer version), `program` (the program's version), `stream`, `instance` and `project` to every event and writes it under schema 2, as the schema-2 decision record, ADR-0064, fixes: its clause 1 for the line, 3 for `SCHEMA`, 5 for the stream, 6, 8 and 9 for the two ids. An event with no subject carries the five where the subject would stand.
- A field whose value cannot be had is left out and the event is still written (clause 4): no `VERSION`, an instance id that cannot be kept, a project id that is not 32 lowercase hex digits, which is left as it is and never minted over, or one that could not be written down.
- The five fields count towards the writer's 4000 bytes: an event they push over it is refused as any other, exit 2, and never loses a field to fit. An unconfigured emit and a dry run mint nothing.
- `stream` is `kit` for an event the kit's tools write and `factory` for one the factory writes, told apart by `stream=factory` on the emit itself and by nothing else; any value but `kit` and `factory` is exit 2, nothing written.
- An installation with no instance id: the first emit mints a random one and keeps it in the trace directory; later emits reuse it.
- A project with no project id: the first emit mints a random one, writes it as `TRACE_PROJECT_ID` to the project's trace policy, the file the emit read, or as `trace_project_id` to the factory's project manifest in a factory project, read there as a value the factory defines through the policy reader (`trace-project-id`), and says on stderr, once, that the change must be committed. Every other line of that file is kept. Later emits reuse it, and emitters racing on the first emit agree on both ids.
- This repository's own project id is minted once and committed in its manifest, `.factory/project.yaml`, in this ticket's diff. Left out, the first emit of each session, hook and suite would mint one into whatever checkout it ran from, the root checkout among them, and each uncommitted checkout would be another project.
- The shipped trace policy, `scripts/trace.config.sh`, and the kit's own, `scripts/trace.kit.config.sh`, never hold a project id in this repository: a consumer would inherit the first, and the manifest is this project's home for it.
- Events already in the trace are never rewritten.
- This moves the shared layer and lands unreleased (ADR-0053): its fragment, `.unreleased/T-151.md`, names each listed path it moves, `scripts/trace.sh` at least, whose `TRACE_SCHEMA` table goes to 2; wave D's release ticket, T-189, bumps `VERSION`. Documenting the project id in the trace policy's template is T-155's.
- Left open, and asked by no test: what two linked worktrees do while the minted project id is uncommitted, each holding its own copy of the file, and whether `TRACE_QUIET=1` silences the line asking for the commit.

## Acceptance

- Suite, on a fixture project with a trace configured: an emit writes one schema-2 event carrying the five fields with the expected values; a second emit reuses the same instance and project ids; the project id appears in the trace policy as an uncommitted change with the stderr line, and in the manifest instead in a fixture factory project; the instance id is in the trace directory and in no tracked file; a factory-stream emit writes `stream=factory`.
- Schema-1 events written before the first schema-2 emit are byte-identical afterwards, and every reader reads both.
- The trace's existing suites pass, and so does every other, but for the checks below. Each pins the schema-1 line, or compares two traces whose instance ids differ by design, or two trees where one has no `VERSION` or no project id to write. This ticket's diff amends these and no others, and its PR's check table says so. An amended comparison drops the five fields and the `identity/` directory from both sides and keeps every other byte, and a fixture's trace policy may be given a project id, so no case differs by the line that asks for its commit; nothing is loosened further.
  - `tests/trace.test.sh`, six: "the line opens with the schema version and the timestamp", "fields follow the documented order, absent optionals omitted, empty data values kept", "--dry-run prints the line it would append", "and appends run.start naming the skill, the subject and the run", "the first write left a SCHEMA file naming version 1", "and the next write repairs it, so no trace stays nameless". A seventh, "and is silent on both streams", fails only until this repository's own project id is committed, and is not amended.
  - `tests/trace-program.test.sh`, the suite of T-112: the line each form writes or prints against its schema-1 golden, under `R21 via trace.sh` and `R21 the program`, "R21: the event carries TRACE_SESSION, TRACE_RUN and TRACE_PARENT, as the sh writer's did", and R23's run of `tests/trace.test.sh`.
  - `tests/outcome-recorder.test.sh`, two: "a GIT_DIR and GIT_WORK_TREE naming another repository change no … outcome", for `qa-failed` and for `reverted`.
  - `tests/port-trace.test.sh`, the suite of T-119: "the reference's verify on the outcomes trace exits 0", where the previous release's sh reader meets SCHEMA 2, each case in its R3 banners that writes an event, and R1's runs of `tests/trace.test.sh` and `tests/outcome-recorder.test.sh`.
  - `tests/port-risk-ruling.test.sh`, the suite of T-120: each risk and ruling case that records an event, in the two R3 banners against the sh tools and the R3 banner of the forwards. Two of them, "risk: the same verdict twice records it once" and "risk: the switch judged twice records it once", stay different when amended so: the previous release's sh rule cannot judge the SCHEMA 2 its own first run wrote, so these two are held to the program's output alone.
  - `tests/port-forge-broker.test.sh`, the suite of T-123, `tests/port-agent-dispatch.test.sh`, of T-125, and `tests/port-skill-dispatch.test.sh`, of T-124: each case that records an event, in the R3 banners and the skill dispatcher's self-replay, and the last two's R1 runs of `tests/skill-phase.test.sh` and, for the agent dispatcher, `tests/trace.test.sh`.
  - `tests/skill-phase.test.sh`, one: the verifier's "…the working tree left clean", whose fixture's trace policy holds no project id, so the first emit writes one there. The fixture gets an id; the check stays.
  - `tests/forward-version-gap.test.sh`, one: "a configured emit writes its event, exit 0, nothing said", whose fixture's trace policy holds no project id either. The same remedy.
  - `tests/trace-cost-missing.test.sh`, three, only through the suites it runs: `tests/trace.test.sh`, `tests/outcome-recorder.test.sh` and `tests/self-host.test.sh`, the last red only while a new source file is missing from `KIT_ONLY`.
  - `src/tests/mod.rs`, the unit test that holds `TRACE_SCHEMA` to 1.
  - `tests/port-land.test.sh`, the approved test of T-121: each case of its four R3 banners that seeds or records an event.
  - `tests/port-trace-hooks.test.sh`, the approved test of T-128: each case of its R3 banners that records an event, and R1's runs of `tests/trace.test.sh` and `tests/skill-phase.test.sh`.
  The last two are held until T-121 and T-128 are done, which is why this ticket waits on both.

Blocked by: T-150, T-116, T-121, T-128
Covers: R1, R3, R4, R5, R6
Test-tier: R1 suite
Test-tier: R3 suite
Test-tier: R4 suite
Test-tier: R5 suite
Test-tier: R6 suite
Accept-test: R1 tests/trace-identity.test.sh::R1 an-emit-writes-one-schema-2-line-carrying-the-five-fields-after-the-subject
Accept-test: R1 tests/trace-identity.test.sh::R1 a-field-that-cannot-be-had-is-left-out-and-the-event-is-still-written
Accept-test: R1 tests/trace-identity.test.sh::R1 no-line-passes-the-size-limit-the-five-fields-counted
Accept-test: R1 tests/trace-identity.test.sh::R1 an-unconfigured-trace-and-a-dry-run-write-nothing-and-mint-nothing
Accept-test: R3 tests/trace-identity.test.sh::R3 the-first-schema-2-emit-raises-schema-by-rename-and-touches-no-event-already-written
Accept-test: R3 tests/trace-identity.test.sh::R3 a-trace-begun-under-schema-1-goes-on-and-every-reader-reads-it
Accept-test: R4 tests/trace-identity.test.sh::R4 stream-is-kit-unless-the-emit-says-factory-and-any-other-value-is-refused
Accept-test: R5 tests/trace-identity.test.sh::R5 a-project-with-no-id-mints-one-in-its-trace-policy-and-says-once-to-commit-it
Accept-test: R5 tests/trace-identity.test.sh::R5 a-factory-project-keeps-the-id-in-its-manifest-read-through-the-policy-reader
Accept-test: R6 tests/trace-identity.test.sh::R6 the-instance-id-is-minted-once-per-trace-directory-and-shared-by-linked-worktrees
Accept-test: R6 tests/trace-identity.test.sh::R6 emitters-racing-on-the-first-emit-agree-on-both-ids-and-lose-no-line
Tier: implementer
Confidence: medium
Label: none
Risk: high irreversible
Risk-confidence: medium
