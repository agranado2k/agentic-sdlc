---
id: PRD-22
type: prd
title: Trace identity and anonymisation
parent: D-05
stage: approved
created: 2026-12-05
updated: 2026-12-05
stages:
  - {stage: draft, at: 2026-12-05T16:37Z}
  - {stage: review, at: 2026-12-05T16:51Z}
  - {stage: approved, at: 2026-12-05T16:51Z}
approved_by: "agranado"
approved_at: 2026-12-05T16:51Z
---

# PRD-22 · Trace identity and anonymisation

## 1. Objective

Give every trace event the kit and program versions, its stream, its installation's instance id and its project's id, and build, still on the local machine, the anonymised form of each event that the central trace will receive: private values replaced by ids keyed with a per-project key the project's developers share, the map back to the private values kept under `.trace/` and never sent, shipped as a shared-layer release (D-05, operator, 2026-12-02 to 2026-12-05).

## 2. Problem Statement

D-05 moves the trace to a central service that the factory's and the kit's owners read across every project (PRD 8 onwards). Two things the service needs are missing from today's events.

- **Who and what wrote an event.** An event names its session and harness, but not the kit version or program version that wrote it, whether the kit or the factory wrote it, which installation it came from, or which project it belongs to. Without these, events from several developers, several projects and several kit versions cannot be told apart in one store (operator, 2026-12-02).
- **Private data.** Events carry the project's private values: PR and ticket numbers in subjects, branch and worktree names, repository paths, the repository's owner and name, the git user's name and email, and the text of tool calls. The operator decided every sent event is anonymous: private values replaced by kit ids, the map back kept locally under `.trace/` and never sent, free text kept once the map's values are replaced in it (operator, 2026-12-03 and 2026-12-04).

The ids must also agree across a project's developers. The service's narrow questions (PRD 9) join events about one PR from different machines, a `merge.land` from one developer and a `merge.outcome` from another, so the same private value must get the same id on every machine of the project, and a different one in another project.

## 3. Solution

- **Identity on every event.** The trace writer adds `kit` (the shared-layer version), `program` (the Rust program's version), `stream` (`kit` or `factory`), `instance` and `project` to every event, under trace schema 2. Every reader judges schema 1 and 2; earlier events are not rewritten.
- **Two ids, minted once.** The project id is random, minted by the first developer and committed in the project's trace policy, or its factory manifest in a factory project, so every developer sends under it. The instance id is random, minted once per installation, kept under `.trace/` and never committed.
- **A project key.** Each private value's id is a keyed hash of the value under a per-project key. The key is kept under `.trace/`, never committed and never sent. `agentic-sdlc trace key export` prints it for another developer, and `trace key import` takes it in; an installation with no key mints its own and warns that its ids will not match the project's other developers until the key is imported.
- **The id map.** Each value hashed is recorded with its id in a map under `.trace/`, so the owner can turn an id back into the value on the machine that holds it. The map is never sent.
- **The anonymiser.** `agentic-sdlc trace anonymise` turns events into their sent form: the subjects, related subjects, session and run ids, branch, worktree and path fields, the repository's owner and name, and the git user's name and email replaced by their ids; free text (`reason`, a tool call's recorded text) kept with each value the map holds replaced; payload files under `.trace/blobs` never included, the event keeping only their size; the kit's closed tokens (kinds, outcomes, tiers, models, review areas) kept as they are.
- **Nothing is sent yet.** This PRD builds and tests the sent form; PRD 8 sends it.

## 4. User Stories

1. As an owner reading the central trace, I want each event to say which kit and program versions, stream, installation and project wrote it, so that I can compare across versions and keep projects and workstreams apart.
2. As a project's developer, I want my private values replaced before any event leaves my machine, so that the service never holds my project's names, paths or people.
3. As a project's developer, I want my events about a PR to carry the same id as my teammates' events about it, so that the project's narrow questions work across all of us.
4. As an owner, I want to turn an id back into its value on a machine that holds the map, so that a finding in the central trace can be traced to the real PR.

## 5. Scenarios

**UC1 — An event carries its identity.**
Actor: `/implement`, recording a `pr.open` in a kit-bootstrapped project. Goal: the event names what wrote it.
1. The project's trace policy holds `TRACE_PROJECT_ID=p-7f3a9c21e4b0`; the installation's instance id under `.trace/` is `i-02d4e8a1c6f9`.
2. The session runs `sh scripts/trace.sh emit kind=pr.open subject=pr:#57 …`.
3. The event is written under schema 2 with `kit=0.140.0`, `program=0.140.0`, `stream=kit`, `instance=i-02d4e8a1c6f9`, `project=p-7f3a9c21e4b0`.
4. `trace.sh show pr:#57` reads it, beside the schema-1 events written before the release.

Extensions:
1a. The project has no project id: the first emit mints one, writes it to the trace policy as an uncommitted change and says on stderr that it must be committed.
1b. The installation has no instance id: the first emit mints one under `.trace/`.

*Accept:* every event written after the release carries the five fields under schema 2, and every reader shows schema-1 and schema-2 events alike.

**UC2 — A developer joins a project and imports its key.**
Actor: a second developer cloning the project. Goal: ids that match the first developer's.
1. The first developer runs `agentic-sdlc trace key export` and passes the key to the second through a channel they trust.
2. The second runs `agentic-sdlc trace key import` and pastes it.
3. Both anonymise an event about `pr:#57`; both get the same id for it.

Extensions:
2a. The second never imports: the first emit mints a key of their own and warns once per day that their ids will not match the project's.
2b. The second imports a key while holding one already minted: the import says the old key's ids will not match the new ones, and replaces the key only on a `yes`.

*Accept:* the same key on two installations gives the same id for the same value; different keys give different ids; a key never appears in a committed file or an anonymised event.

**UC3 — Events are anonymised.**
Actor: the trace client of PRD 8, or the operator by hand. Goal: the sent form of a day's events.
1. The operator runs `agentic-sdlc trace anonymise .trace/events/2026-12-05.jsonl`.
2. Each event comes out with its private values replaced: `pr:#57` becomes `pr:h-91c2…`, the branch `feat/login` and the path `src/auth/login.ts` become ids, `reason='fixes login for alice@example.com'` keeps its words with the email replaced, since the map holds the git user's email.
3. A `tool.use` event's payload file is left out, its size kept.
4. Closed tokens (`kind=pr.open`, `outcome=ok`, `tier=implementer`) are unchanged.

Extensions:
2a. A private value the map does not hold, such as a name typed into a reason, is sent as written (operator, 2026-12-04).

*Accept:* the anonymised output holds none of a fixture list of private values the map holds, the same value always gets the same id, and payload files are absent with their sizes kept.

**UC4 — The owner turns an id back into its value.**
Actor: the operator, holding the map. Goal: the PR behind an id.
1. The operator runs `agentic-sdlc trace reveal pr:h-91c2…`.
2. It prints `pr:#57`.

Extensions:
1a. The id is not in this machine's map: it prints `unknown` and exits 1.

*Accept:* `reveal` prints the value for every id this machine's map holds, and `unknown` with exit 1 otherwise.

## 6. Requirements

Area: trace-identity

R1. WHEN an event is written, the trace writer SHALL add the fields `kit`, `program`, `stream`, `instance` and `project`, and write it under trace schema 2. [UC1 3]
R2. Every trace reader SHALL read events of schema 1 and schema 2, and SHALL keep exiting 3 for a schema it cannot judge. [UC1 4]
R3. The trace writer SHALL NOT rewrite events written before schema 2. [UC1 4]
R4. `stream` SHALL be `kit` for an event the kit's tools write and `factory` for one the factory writes. [UC1 3]
R5. IF the project has no project id, THEN the first emit SHALL mint a random one, write it to the project's trace policy, or to its factory manifest in a factory project, and say on stderr that it must be committed. [UC1 1a]
R6. IF the installation has no instance id, THEN the first emit SHALL mint a random one and keep it under `.trace/`. [UC1 1b]
R7. The id of a private value SHALL be a keyed hash of the value under the project key. [UC2 3]
R8. IF the installation has no project key, THEN the first anonymisation SHALL mint one under `.trace/` and warn, at most once a day, that its ids will not match the project's other developers. [UC2 2a]
R9. `agentic-sdlc trace key export` SHALL print the project key, and `trace key import` SHALL store a given key under `.trace/`. [UC2 1, 2]
R10. IF `trace key import` would replace a key already held, THEN it SHALL say the old key's ids will not match, and replace it only on a `yes`. [UC2 2b]
R11. The project key and the id map SHALL never be written to a committed file or to an anonymised event. [UC2 Accept]
R12. WHEN a value is given an id, the kit SHALL record the pair in the id map under `.trace/`. [UC4 1]
R13. `agentic-sdlc trace anonymise` SHALL replace each event's subjects, related subjects, session and run ids, branch, worktree and path fields, the repository's owner and name, and the git user's name and email with their ids. [UC3 2]
R14. `trace anonymise` SHALL keep free-text fields, with each value the id map holds replaced by its id. [UC3 2, 2a]
R15. `trace anonymise` SHALL leave payload files out of the sent form and keep only their size. [UC3 3]
R16. `trace anonymise` SHALL keep the kit's closed tokens (kinds, outcomes, tiers, models, review areas) unchanged. [UC3 4]
R17. `agentic-sdlc trace reveal <id>` SHALL print the value the id map holds for the id, or `unknown` and exit 1 when it holds none. [UC4 2, 1a]
R18. This PRD's changes to the trace SHALL ship as a shared-layer release. [UC1 3]

## 7. Implementation Decisions

- **Ids are keyed hashes under a per-project key** (operator, 2026-12-05). A keyed hash gives the same id on every machine holding the key and a different one in every other project, and it cannot be reversed without the map. The key is shared by hand, `trace key export` and `import`; the kit adds no key service.
- **The project id is committed; the key, the instance id and the map are not.** The project id is random and says nothing private; committing it is what puts every developer's events under one project. Everything private, or able to reveal private values, stays under `.trace/`, which is gitignored.
- **Schema 2, readers for both.** A new field set is a schema change; readers keep the exit 3 contract for a schema they cannot judge (the trace's existing rule). The new fields and kinds are recorded in the kit's usual decision record for a trace schema change.
- **Free text is kept** (operator, 2026-12-04): replaced value by value from the map, longest first, so that a path is replaced before a directory inside it. A private detail the map does not hold is sent as written, which the operator accepted.
- **Payload files are never sent.** A payload is a whole tool input or output; replacing values inside it cannot be trusted to catch everything, and the event's size field keeps what cost and `/retro` need.
- **Built in the Rust program.** The trace writer is Rust by then (PRD-17); the anonymiser, `key` and `reveal` are new commands of the program.

## 8. Testing Decisions

- **External behaviour only:** event lines, printed output and exit statuses on fixture repositories.
- **The seams, as the operator confirmed them (2026-12-05):**
  1. *The writer:* every event carries the five fields under schema 2; the trace's existing suites pass; readers read schema 1 and 2.
  2. *The ids:* the project id minted once and written to the policy; the instance id minted once and kept across runs.
  3. *The anonymiser:* on fixture events, the same value gives the same id, the map reverses each id, free text has the map's values replaced, payload files are absent with their sizes kept.
  4. *The leak check:* a fixture list of private values (the owner, the repository, paths, a branch, the git name and email, PR numbers) is searched for in the anonymised output, and none is found.
  5. *The key:* the same key on two installations gives the same ids; different keys give different ids; the key appears in no committed file and no anonymised event.
- **Prior art:** the trace's suites for the writer, its schema handling and its exit 3 contract; the policy reader's suite for a value read from the factory manifest.

## 9. Alternatives Considered

- **Random ids per installation** (option b, 2026-12-05). Lost: events about one PR from two developers could not be joined, and the narrow questions of PRD 9 need that join.
- **Free text dropped or reduced to closed tokens.** Lost: the operator kept free text (2026-12-04), accepting that a private detail the map does not hold is sent as written.
- **Payload files anonymised and sent.** Lost: replacing values inside a whole payload cannot be trusted; the size is what is needed.

## 10. Out of Scope

- Sending events, the send buffer and switching the local store off: PRD 8. *Later*, next.
- The service's authentication of installations: PRD 8. *Later*.
- Detecting private values the map does not hold (names in free text). *Later*, reopened by a leak found in the central store.
- A key service or key rotation. *Later*, reopened when a project's developers find sharing the key by hand too costly.

## 11. Further Notes

- Depends on PRD-17 (D-05 PRD 2): the trace writer is in Rust by then. PRD 8 (the central service and its client) depends on this PRD.
- D-05 decisions.md, 2026-12-02 (streams and instance ids), 2026-12-03 (every sent event anonymous; the service authenticates every installation), 2026-12-04 (free text kept; the id map local under `.trace/`), 2026-12-05 (keyed ids under a project key).
- Ids: the area `trace-identity` has no living spec, and no PRD not yet `done` uses `Area: trace-identity`, so the ids are plain `R1` to `R18`. The first ticket that covers one creates `docs/specs/trace-identity.md`, keeping these numbers.
