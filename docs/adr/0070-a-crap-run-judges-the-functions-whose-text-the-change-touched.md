# ADR-0070: A CRAP run judges the functions whose text the change touched

- **Status**: Proposed
- **Date**: 2027-01-02
- **Deciders**: the operator for the rule, as the approved factory ticket T-260 states it, marked **[operator]**; the implementer session for T-260 for how the run tells, marked **[session]**, which the operator has not confirmed
- **Supersedes / amends**: amends ADR-0065: its honest limitation that an untouched function in a changed file is scored, which it left to T-159, and what a `pass` says; as a new record
- **Superseded by**: —

## Context and problem statement

crapper scores every function of a file the change touched, and its result
gives a function's name, its namespace and its score, but no line. So the run
printed, recorded and judged functions nobody changed, and a gate on it would
block a change for an old one. T-260 asks that a function be judged when the
change added it or changed its text, and when the run cannot tell. How the run
sees a changed text was left to the build.

A run that judged nothing also ended on the same line as one whose scores were
all low.

## Decision drivers

1. Calling a changed function untouched is the harmful mistake: nothing would
   judge it. Calling an untouched one changed costs a look.
2. The score does not say so: a function can be rewritten and score the same,
   or be left alone and score otherwise when its tests change.
3. crapper's output is the only thing known of it here, from its published
   source; no run of the real tool has been seen yet (T-156).
4. The program has no dependency outside the standard library for this, and a
   parser per language is a large one.

## Considered options

1. **Find the function's text by its name at the head and at the merge base,
   and compare** *(chosen)*.
2. **Score the merge base too, and compare the scores** — rejected: driver 2,
   and it doubles the coverage run.
3. **Judge a function when its name is on a line of the diff** — rejected: a
   change to a body does not name the function, which is the harmful mistake.
4. **A parser per language** — rejected for driver 4. It would tell more
   functions apart, and can replace option 1 without changing the rule.
5. **Ask the author for a line**, or keep whole files and let T-159 waive —
   rejected: the ticket settles the rule, and a waiver is a person's work on
   every change to an old file.

## Decision outcome

Chosen: **option 1**.

1. **A function is judged when the change added it or changed its text**, and
   when the run cannot tell. Any other is neither printed nor recorded
   **[operator]**.
2. **A function's text** is its lines, from the decorators or attributes
   above the line that opens it to its end **[session]**. A comment above it,
   with no decorator over that, is not its text; a comment or a blank line
   inside it is.
3. **It is found by its name**, in the changed files of three language
   families: JavaScript and TypeScript, Python, and Rust **[session]**. What
   opens a function is that language's keyword, or in the first a method or a
   name bound to a function; its end is found by brackets and indentation, and
   a body in braces has ended only on a line that closes it. A
   name bound with `const`, `let` or `var` to what does not read as a function,
   and in TypeScript a name given a type alone, which reads like one, cannot be
   told; nor can a function opened after a decorator on its line, under a
   quoted name or in an object written on one line.
4. **It is untouched only when all of this holds** **[session]**: the head
   holds as many functions of that name as crapper scored, in the files clause
   5 names; the end of each is found; and each has the same text, byte for
   byte, in the file of the same path at the merge base. So a renamed function,
   one moved to another file, one crapper names by a word its source does not
   have, and one in a file of another language are judged, as every function
   was before. So is one whose name a changed file of another language, prose
   and data apart, also has, where the namespace names no one file. One moved
   within its file, its text the same, is matched and left out.
5. **Functions of one name are judged together** **[session]**, in one file
   where the namespace is that file's path, `src.board` for `src/board.js`, and
   no other changed file's, and over all changed files otherwise: no result
   says which of them a score is of, so when one is touched, all are judged.
6. **A run with nothing to judge ends `crap: pass, no function to judge`**,
   and its event's `reason` is `crapper scored no function` or `no function
   crapper scored was added or changed`. That it says so, in both places, and
   stays a `pass` is **[operator]**; the words are **[session]**. A run that
   judged any function has no reason, unless it is `unavailable`.

## Consequences

- **Good**: an old function over the threshold no longer makes a change `over`
  for touching its file, which T-159's gate needs before it is `enforce`.
- **Good**: every doubt is judged, so the run is never wider than it was, and
  narrows only where it can show the same text twice.
- **Bad / trade-off**: a name used twice in a file, such as `new` in Rust, is
  judged for each when one of them changed, and in every changed file where
  the namespace is not the file's path.
- **Honest limitation**: finding a function is a reading of text, not a parse.
  Brackets in a string can hide a function's end, and it is then judged. The
  kit's own JavaScript and Rust functions, 1,869 of them, were read this way
  once: 64 ends were not found, so those would be judged, and every text that
  was found over several lines ends on a closing bracket. Code laid out
  against its language's habits could still be cut short, and a change past the
  cut missed.
- **Bad / trade-off**: a function that is a property of a TypeScript object,
  `f: (n) => …`, reads like a type and is always judged.
- **Honest limitation**: a function whose own text is the same may behave
  otherwise because something it calls changed. That is no change of its text,
  and it is not judged.
- **Honest limitation**: when crapper scores one of two functions of a name
  and this reading finds only the other, it can take the one for the other.
- Held by `tests/evidence-crap-edges.test.sh` and the unit tests of
  `src/evidence/touched.rs`.

## More information

- Implemented in: factory ticket T-260.
- Related: ADR-0065, PRD-20 R1 and R4, T-159, `docs/specs/evidence.md`.
