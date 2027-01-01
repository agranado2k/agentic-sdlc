# Trace identity

The kit's living spec for the **trace-identity** area: what wrote each trace
event, and the anonymised form of an event that may leave the machine.
ADR-0064 is the decision it stands on, amending ADR-0024; the file's format is
the starter a consumer gets, `templates/docs/specs/README.md`.

Seeded by T-150 from PRD-22's Requirements (factory item, D-05), keeping its
numbers R1 to R18. T-150 delivered R2. Outside this file a requirement is
cited as `trace-identity/R<n>`, and the docs gate fails one that no suite under
`tests/` names. The kit's own: bootstrap strips it, so no consumer inherits a
spec whose tests it does not have.

R2. Every trace reader SHALL read events of schema 1 and schema 2, and SHALL keep exiting 3 for a schema it cannot judge. [UC1 4]

## Not built yet

The fence keeps these out of the gate's reading, since no suite holds them
yet. The ticket that delivers one moves its line above, beside the test that
names it: T-151 R1 and R3 to R6, T-152 R7, R8, R12 and R17, T-153 R9 and R10,
T-153 and T-154 R11, T-154 R13 to R16, and T-155 R18.

```md
R1. WHEN an event is written, the trace writer SHALL add the fields `kit`, `program`, `stream`, `instance` and `project`, and write it under trace schema 2. [UC1 3]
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
```
