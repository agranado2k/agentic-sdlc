# ADR-0069: A gate keeps a reading mark, so a pass does not read the whole trace

- **Status**: Proposed
- **Date**: 2027-01-02
- **Deciders**: the implementer session for factory ticket T-259. The ticket asks for the cost and the verdicts; clauses 1 to 6 are that session's own choices, each marked `[session]`. The operator has not confirmed them
- **Supersedes / amends**: amends ADR-0058 clause 8 in how a pass learns that a run of blocks stands, not in what it then does, and ADR-0024 clause 5, whose trace directory gains one derived file; as a new record
- **Superseded by**: —

## Context and problem statement

ADR-0058 clause 8 has a gate call the mode switch on each change it lets
through, and record one `gate.pass` only where that ends a run of blocks. To
know whether a run stands, the switch read every event file of the trace. The
root guard became such a gate with T-139, and it judges every edit and every
shell command. At pr:#1188, with 37 MB of trace on the operator's machine, a
call took 130 ms at the median in `observe` and 40 ms on an empty trace; the
difference is the read, and the trace grows with every tool call.

T-259 asks that a call the guard can judge cost the same however long the
trace is, with the verdicts, events and counts as they are.

## Decision drivers

1. No count of blocks moves: no early escape, and no run forgotten.
2. The events stay the record. Whatever is added can be rebuilt from them.
3. A judged call opens no more event files over a long trace than over an
   empty one.
4. Programs of several versions write one trace, and none of them owes the
   reader anything (ADR-0024 clause 4: an emit is never load-bearing).

## Considered options

1. **A reading mark: how far the trace was read, and which runs stood there**
   *(chosen)*. A call reads what was appended since.
2. **A state file per gate and branch, kept by whoever writes the event**:
   rejected. Every writer must keep it, and an older program, `trace emit`
   called by hand or an emit that failed half-way does not, so a run that
   exists is forgotten with no sign of it. Finding that out needs the read it
   was to save. Two writers at once need a lock.
3. **The event files read backwards until the gate's last event**: rejected.
   It adds no file and can never be stale, but a branch with no gate event,
   the common case, reads every file to learn that.
4. **The files of the last few days only**: rejected. A run from before them
   is forgotten, which driver 1 refuses.

## Decision outcome

Chosen: **a reading mark**.

1. **The mark** is `gate-mark` in the trace directory `[session]`: each event
   file's name, inode, modification time and the size read of it; a hash of
   the last 512 bytes read; the gate and branch of each run that stands there;
   and a hash of all of that as its last line. One mark serves every gate,
   branch and linked worktree of a clone, so a new branch starts with no long
   read.
2. **A pass reads on from it** `[session]`. It lists the event files, reads
   what was appended after the mark and folds those events into the runs: a
   `gate.block` opens its gate's run on its branch, a `gate.pass` or
   `gate.escape` there ends it. No event is asked who wrote it.
3. **A mark that may be wrong is set aside**, and the trace is read whole once
   `[session]`: one that is missing, does not match its own hash or is of
   another format; or one whose files are not the trace's beginning, which is
   so when a file before the newest is gone, new or changed, or the newest
   does not hold the bytes the mark was made from.
4. **The mark moves no count** `[session]`. It only answers whether a run
   stands. Where it says so, the whole trace is read, as before, before
   `gate.pass` is recorded; and a call the gate would block reads the whole
   trace and never the mark, so an escape always rests on the events.
5. **Nobody waits** `[session]`. A mark is written whole beside the events and
   renamed into place, with no lock. Two readers at once each leave a mark true
   of the events before its place, so whichever lands last is right, at worst
   an older one that reads a little more. A mark that cannot be written leaves
   the next call the read it had to do. An unconfigured trace, or one with no
   `events` directory, is given none.
6. **Explicit non-goals** `[session]`: the gate report, the landing script's
   lane hold and the commit gate's `suite` claim still read the whole trace,
   and so does a call the gate would block. None runs on every tool call.

## Consequences

- **Good**: a judged call opens the event file that grew since the last one
  and reads what it gained, whatever the trace's length. The commit gate's
  pass has the same saving.
- **Bad / trade-off**: the trace directory holds a file that is no record, and
  a reader has to be told so. It may be deleted at any time.
- **Bad / trade-off**: a call still lists the event files and asks the size of
  each, one file a day, and the mark has a line for each.
- **Honest limitation**: the first call on a trace with no mark, or after a
  file before the newest changed, reads the whole trace once. So does the
  first call of a program with another mark format, and two such programs used
  in turn each read it whole at every turn.
- **Honest limitation**: while a run stands and its `gate.pass` cannot be
  recorded, each pass reads the whole trace, as every pass did before.
- **Honest limitation**: an edit of an event file before the newest that keeps
  its inode, size and modification time is not seen. Nor is an edit of the
  newest file, before the last 512 bytes read of it, that leaves it longer.
  Nothing rewrites an event file (ADR-0024 clause 5).
- A change to how events are folded into runs, or to the mark's lines, takes a
  new format word in `src/gate_standing.rs`.
- **Beside it**: an event file cut off in its last line no longer takes the
  next file's first line with it, for every reader of the trace in
  `src/gate.rs`; the mark and the whole read must agree there.
- Held by the unit tests of `src/gate_standing.rs`, by
  `src/root_guard/open.rs`'s, which counts the event files a judged call
  opens, and by `tests/gate-standing.test.sh`.

## More information

- Implemented in: factory ticket T-259.
- Related: ADR-0058 clause 8, ADR-0024 clauses 4 and 5, ADR-0066,
  `docs/specs/gates.md` ("The gate escape").
