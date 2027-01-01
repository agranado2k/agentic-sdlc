# ADR-0064: The trace gains schema 2, whose events say what wrote them, and a line says its own schema

- **Status**: Accepted
- **Date**: 2027-01-01
- **Deciders**: the operator (PRD-22, approved 2026-12-05, D-05's decisions of 2026-12-02 to 2026-12-05, and T-150's acceptance test, approved 2026-12-31, save what it states as an assumption) for what is marked **[operator]**; the implementer session for T-150 for what is marked **[session]**, each the choice easiest to take back, and **all of them confirmed by the operator on 2027-01-01**, with the rest of this record: the marks say who made a choice, not that one is open
- **Supersedes / amends**: amends ADR-0024 clauses 1, 3 and 4 as a new record (ADR-0024 is at its amendment cap, ADR-0021); ADR-0024's "Private data stays local" stands until PRD-23's record reverses it
- **Superseded by**: — (amended 2027-01-01 from T-150's gate review: what the approved test states as an assumption, and the line's own `v` deciding in clause 2, are marked **[session]**, no longer **[operator]**; clause 2 says what changes in ADR-0024 clause 4; no clause decides anything new; and again 2027-01-01, the operator's confirmation of every **[session]** choice, on the Deciders line)

## Context and problem statement

A central service will hold the trace events of every project (D-05). Today's
event does not say which kit, program, installation or project wrote it, so
events from two machines cannot be told apart, and it carries private values
no service may hold. PRD-22 adds five identity fields and an anonymised form.
Five tickets build them (T-150 to T-154), and each needs the same answers:
what a schema-2 line looks like, how it lives beside schema-1 lines that are
never rewritten, and where the secrets of the anonymised form are kept.

## Decision drivers

- An event already written is never rewritten (ADR-0024 clause 5).
- A reader that cannot judge a trace says so, exit 3, rather than guess.
- What can reveal a private value never leaves the trace directory.
- Nothing is settled here that a later record could not change: **no tool
  writes a schema-2 event yet**, so until T-151 lands each clause is free to
  change, and the readers alone are built.

## Considered options

1. **The line says its schema, and the directory's `SCHEMA` names the newest
   one it holds** *(chosen)*.
2. **`SCHEMA` says the schema of every line** — rejected: a directory holding
   both would need its old lines rewritten.
3. **A new directory per schema** — rejected: a run, a landing or a gate's run
   of blocks that crosses the update would be split between two traces.
4. **`SCHEMA` left at 1 for ever** — rejected: a program from before this
   record would call every schema-2 line malformed, exit 1, where the truth is
   "not mine to judge", exit 3.

## Decision outcome

Chosen: **option 1.**

1. **A schema-2 line** opens `{"v":2,"ts":"`, where a schema-1 line opens
   `{"v":1,"ts":"`, and carries five string fields directly after `subject`,
   in this order:

   | Field | What it says | Shape |
   | --- | --- | --- |
   | `kit` | the shared-layer version of the project's `VERSION` | digits and full stops, `1.2.3` |
   | `program` | the version of the `agentic-sdlc` program that wrote the line | as `kit` |
   | `stream` | whose tool wrote it | `kit` or `factory` |
   | `instance` | the installation | 32 lowercase hex digits |
   | `project` | the project | 32 lowercase hex digits |

   Every other field keeps its name, order and shape. The five fields and what
   they say are **[operator]**. How a line spells them is **[session]**: the
   opening, the place after `subject`, the order, the shape of the two versions,
   and the 32 digits with no prefix all follow the approved test, which took
   its spelling as an assumption.
   PRD-22's scenarios print shorter ids with a prefix (`p-7f3a…`).
2. **A reader judges each line by its own `v`**, 1 or 2, whichever of the two
   `SCHEMA` names **[session]**. That both schemas are read side by side in one
   directory, and that a `SCHEMA` past 2 is exit 3 wherever it was for a schema
   past 1, is **[operator]**: of ADR-0024 clause 4 only the versions read
   change. A line of any other `v` in a directory that is judged is a malformed
   line, `verify`'s exit 1, as it was before this record **[session]**: a later
   schema's writer would raise `SCHEMA` first, as clause 3 does, so a lone line
   of one is damage, not a newer trace.
3. **The first schema-2 emit raises `SCHEMA` from 1 to 2**, by rename, before
   it appends its line; no emit lowers it and no event file is touched
   **[session]**. An older program then says it cannot judge the trace.
4. **A field whose value cannot be had is left out, and the event is still
   written** **[session]**: an emit is never load-bearing (ADR-0024 clause 4).
   `verify` therefore names no fault in a schema-2 line that lacks one. T-151,
   which writes them, may add an advisory.
5. **An emit is the factory's when it says so**: the argument `stream=factory`
   on the emit itself; an emit without it is `kit`, an explicit `stream=kit`
   is accepted and means the same as leaving it out, and any other value is a
   caller error, exit 2 **[session]**. It is never read from the environment,
   which a kit tool the factory runs would inherit, and never inferred from
   the project being a factory project, where kit tools write too.
6. **The project id is committed, under one name per home** **[operator]** for
   the two homes: `TRACE_PROJECT_ID` in the project's trace policy, or the
   factory's project manifest in a factory project. The manifest's key is
   `trace_project_id` **[session]**.
7. **A private value's id is `h-` and the first 32 lowercase hex digits of
   HMAC-SHA-256** under the project key; a subject keeps its type, so `pr:#57`
   becomes `pr:h-…`. That it is a keyed hash, and the `h-`, are
   **[operator]**; the function and the length are **[session]**. The message
   hashed is `<type>:<value>`, the subject as written, and for a value in a
   field the type a subject of it would carry (`run`, `session`, `branch`)
   **[session]**: a pull request and a ticket of one number then get two ids,
   and a run named by a subject and by a field gets one. The types of the
   values no subject names (a path, the repository's owner and name, the git
   user's name and email) are T-154's to fix.
8. **The project key is 32 random bytes**, written as 64 lowercase hex digits,
   read from the system's random source; when that source cannot be read no
   key is minted **[session]**. The project id and the instance id are random
   too, 16 bytes each, and say nothing of the project or the machine.
9. **The instance id, the project key and the id map live in `identity/`
   under the trace directory**, mode 0700: `identity/instance`,
   `identity/project.key` and `identity/ids`, the last two mode 0600
   **[session]**. That all three are local and never committed, and that the
   key and the map are never sent, is **[operator]**; the instance id is sent,
   in the field clause 1 gives it. "Installation" is read as one trace
   directory: a clone, its worktrees included **[session]**. The map's line form is T-152's to choose: no other tool
   reads the file.
10. **The CSV export keeps its columns**; the five fields are read from the
    JSONL export **[session]**. A `data.*` key of the same name is another
    key, as it is for every field.
11. **Explicit non-goals**: sending anything (PRD-23), rotating a key, and
    finding a private value the map does not hold.

## Consequences

- **Good**: the update splits nothing. A trace started under schema 1 goes on,
  and every reader counts both kinds of line.
- **Good**: every reader takes the new lines before any writer makes one, so a
  consumer that updates its program first loses nothing.
- **Bad / trade-off**: once `SCHEMA` reads 2, a program from before this record
  refuses `verify`, `export` and `record --settled` on the whole trace, its
  schema-1 lines included, until it is updated.
- **Bad / trade-off**: changing the key, the function or the message of clause
  7 after T-152 gives every value a new id, and the old ids only reveal on a
  machine that kept its map.
- **Honest limitation**: a factory tool that does not pass `stream=factory` is
  recorded as `kit`, and that event is never corrected.
- **Honest limitation**: the key and the instance id are per trace directory.
  Two projects that name one absolute directory share both, and their ids
  then match across them.
- **Honest limitation**: whoever holds the key can confirm a guess. Pull
  request numbers are few, so the key is as private as the map.

## More information

- PRD-22, `docs/specs/trace-identity.md`, D-05's decisions, ADR-0024, ADR-0021.
- Confirmation: `tests/trace-schema.test.sh` and `tests/trace-schema-edges.test.sh`.
- Clauses 3 to 9 bind T-151 to T-154, whose suites confirm them.
