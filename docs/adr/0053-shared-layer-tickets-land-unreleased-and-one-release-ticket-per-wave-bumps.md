# ADR-0053: Shared-layer tickets land unreleased, and one release ticket per wave bumps

- **Status**: Accepted
- **Date**: 2026-12-11
- **Deciders**: Arthur Granado (operator), 2026-12-11 — batch shared-layer releases per wave; written by the planner session that re-cut the PRD-17 to PRD-25 tickets; the merge of this record's pull request is the operator's yes
- **Supersedes / amends**: supersedes ADR-0033 whole (one shared-layer ticket per frontier); amends ADR-0025 clause 4 (the refusal gains one allowance, an unreleased change named by its fragment) and adds a refusal beside it; amends the root manual's hard rule 3 and `/to-tickets` rule 16 (their new wording is below, landed by the first ticket of the plan); supersedes PRD-18's constraint "Two such tickets never share a frontier". How a release is tagged is unchanged.
- **Superseded by**: —

## Context and problem statement

Hard rule 3 makes every change to a file `VERSION` lists a release: the
`shared-layer:` minor bumped, an `UPDATING.md` entry, the pinned transcripts
`tests/docs-demo.sh` quotes re-captured, the non-manifest half enumerated in
`VERSION`'s history note, and the merge commit tagged (ADR-0015). ADR-0025
makes the landing script refuse a move with no bump, with no override, and
`tests/self-host.test.sh` F3 leg (ii) is red on any pull request whose
listed file drifts from the declared version's tag. ADR-0033 then chained
every shared-layer ticket behind the one before it (`/to-tickets` rule 16),
because two releases cut in parallel collide on the `shared-layer:` line.

That chain now sets the pace of the whole programme. Of the 75 open tickets
under PRD-17 to PRD-25, 53 are stamped `Risk: high shared-layer` or carry a
release in their body, and rule 16 strings them into 28 waves, most of width 1
to 2: the PRD-18 ports run T-115 → T-116 → T-117 → T-118 → T-119 → … → T-131,
each carrying an edge to every port before it (T-131 has 16), though most of
them call nothing the others build. Each of those tickets also pays a full
release — bump, notes, migration, transcripts, tag — for what is often a
one-tool port. The operator decided on 2026-12-11 to batch the releases per
wave, so that 8 to 12 tickets can be worked at once after the first wave lands.

ADR-0033 rejected exactly this form, for one reason: every ticket before the
release tail would move a listed file with no bump, which ADR-0025 refuses and
F3 (ii) turns red. Batching is only safe if that reason is answered, not
waved past: the base branch must stay green between the wave's landings, and
an unreleased move must still be accounted for at the merge.

## Decision drivers

- **Width.** The frontier is bounded by real code dependencies, not by the
  release line: a ticket waits only on a ticket whose code it calls, sources
  or ports on top of.
- **Green between landings.** No landing leaves the base branch red on a
  release-bound check, the incident ADR-0025 and ADR-0033 exist to prevent.
- **Every shared-layer move is accounted for at the merge.** An unbumped move
  the landing script cannot tie to a named, pending release is still refused.
- **A release stays whole.** What reaches a consumer is still a bumped, noted,
  transcribed, tagged release; ADR-0015's tagging and F3 (i) keep their
  strength.
- **No collision on the release files.** Parallel tickets must not all edit
  the same lines of `VERSION` and `UPDATING.md`.

## Considered options

1. **Unreleased changes named by per-ticket fragments, one release ticket per
   wave** *(chosen)* — a ticket that moves a listed file lands with no bump and
   adds one fragment file naming each listed path it moved; the landing script
   and F3 (ii) accept a move a fragment names; one release ticket per wave
   folds every fragment into one bump.
2. **An `Unreleased` section in `UPDATING.md` (or `VERSION`) that each ticket
   appends to** — rejected: every wave ticket edits the same lines of the same
   shared file, so the parallel landings collide on it as they collided on the
   `shared-layer:` line — the conflict ADR-0033 measured, moved one file over.
3. **A wave marker in `VERSION` (`wave: open`) that disables the refusal while
   set** — rejected: it accounts for nothing per change. Any move lands while
   the marker is up, including one nobody meant to release, and opening and
   closing the marker are two more edits to the one file every release edits.
4. **Keep ADR-0033** — rejected by the operator: 28 waves, width 1 to 2, and a
   release's full cost paid per one-tool port.
5. **Release every merge automatically (a bot bumps on each landing)** —
   rejected: it keeps one release per ticket, which is the cost being cut, and
   puts an unreviewed commit on the release line.

## Decision outcome

Chosen: **option 1**.

1. **The fragment.** A pull request that moves a listed path — a file
   `VERSION`'s `files:` list names at its merge base or its head (ADR-0025
   clauses 1 and 2), or `VERSION` itself — without bumping `shared-layer:`
   adds one fragment, `.unreleased/<ticket id>.md` (a branch slug where there
   is no ticket), in the same pull request. A fragment carries one
   `Moves: <path>` line per listed path the pull request moves, `Non-manifest:
   <item>` lines for the skills, wiring, templates and workflows it changes
   outside the manifest, and prose saying what moved and how a consumer takes
   it, for the release's `UPDATING.md` entry. `.unreleased/` is kit-only:
   bootstrap strips it and the self-host suite holds that. One file per ticket
   is what keeps parallel landings from colliding on the release files.
2. **The landing script's allowance (amends ADR-0025 clause 4).** A pull
   request that moves listed paths with no bump is accepted when every moved
   listed path appears on a `Moves:` line of a fragment under `.unreleased/`
   that the pull request's own diff adds or changes, read with git at the head
   as ADR-0025 reads the rest. A moved listed path no such fragment names is
   refused as today, naming each unnamed path. A fragment the script cannot
   read, or a `Moves:` line naming a path that is not listed, refuses the same
   way. There is still no override flag.
3. **The release refusal (new, beside ADR-0025's).** A pull request that bumps
   `shared-layer:` is refused when its head still holds any fragment under
   `.unreleased/`. A release folds every fragment on its base — the wave's own
   and any later ticket's that landed first — so it ships everything the base
   carries, and leaves no unreleased move behind it.
4. **F3 between releases.** Leg (ii) of `tests/self-host.test.sh` F3 reports a
   listed file that differs from (or is absent at) the declared version's tag
   as `unreleased: <path> (<fragment>)`, not red, when a fragment in the tree
   names it on a `Moves:` line. Drift no fragment names stays red and
   `release-bound:` as today. Leg (i), the tag on a declared version, F5 and F6
   are unchanged: no wave ticket changes the declared version, so the tag they
   read still exists.
5. **The release ticket.** A decomposition that holds shared-layer tickets
   ends each wave with one release ticket, stamped `Covers: none (release)`,
   blocked on the wave's shared-layer tickets and on the previous wave's
   release ticket. It is the only ticket of the wave that bumps: one minor
   bump of `VERSION`, every fragment on its base folded into `VERSION`'s
   history note (its non-manifest half enumerated, F5) and one `UPDATING.md`
   entry, the release's migration carried in the program (PRD-17), the
   pinned transcripts re-captured, and the fragments deleted. The landing
   script tags its merge commit before it waits (ADR-0015, unchanged). Release
   tickets run one at a time: their chain is the one edge rule 16 keeps.
6. **A standalone release still exists.** A ticket stamped as its own release
   (as T-184 is) bumps in its own pull request, under clause 3: it folds every
   fragment on its base, so a standalone release landing mid-wave ships the
   wave's landed changes with it, and the wave's release ticket folds only
   what is left.
7. **Hard rule 3, as the plan's first ticket rewrites it.** "Changing one is a
   release action, taken once per wave: a ticket that moves a listed file
   lands with a fragment under `.unreleased/` naming each path it moved and no
   bump (ADR-0053), and the wave's release ticket bumps the minor (a fix that
   adds nothing, the patch), folds every fragment into `UPDATING.md` and the
   history note, re-captures the pinned transcripts and deletes the
   fragments." The rule's remaining sentences — the tag on the bump's merge
   commit, release notes written from the tag, the non-manifest half and F5 —
   stand as written.
8. **`/to-tickets` rule 16, as the plan's first ticket rewrites it: "One
   release ticket per wave."** Shared-layer tickets of one wave share the
   frontier; none carries a `Blocked by:` edge only because both move the
   shared layer. Each wave that holds one ends in a release ticket as clause 5
   says. A ticket's edges name only the tickets whose code it calls, sources
   or builds on. Step 5's hand-off starts no release ticket while another
   release's pull request is open, another wave's included (ADR-0033 clause 3,
   kept for release tickets only).
9. **Order of work.** None of clauses 1 to 4 and 7 to 8 is true until the
   plan's first ticket lands them: the landing script's allowance and release
   refusal with `tests/land.test.sh` section 16 driving each red, F3 (ii)'s
   `unreleased:` report driven red by an unnamed drift, bootstrap stripping
   `.unreleased/`, hard rule 3 and rule 16 rewritten with
   `tests/spec-skills.test.sh`'s "The release frontier" banner moved to the new
   rule, and the glossary gaining **fragment** and **release ticket**. Every
   ticket of a batched wave depends on it, directly or through another, so
   none lands an unreleased move before the mechanism exists. Until then a
   shared-layer change outside a batched plan takes the standalone form of
   clause 6.
10. **Explicit non-goal**: this does not change what counts as a release, how
    it is tagged or who lands it (ADR-0015, shared invariant §7), nor does it
    let an agent land a release ticket. It does not decide the waves; the
    decomposition does, per PRD.

## Consequences

- **Good**: the frontier widens to what the code allows. The re-cut of the
  PRD-17 to PRD-25 tickets made with this record goes from 28 waves (widest
  7) to 19 (widest 11), with 8 release tickets in place of about 30 releases;
  once the first port, T-115, has set the pace, waves 6 to 8 hold 10, 11 and
  11 workable tickets.
- **Good**: a port pays for its own work only; the notes, migration and
  transcripts are written once per wave, by a ticket that sees the whole wave.
- **Bad / trade-off**: `main` carries shared-layer content that no tag holds,
  for as long as a wave runs. A consumer never sees it — consumers update from
  tags — but a program built from `main` between releases carries the kit's
  files under the previous release's version number. A release ticket that
  stalls holds every landed change of its wave back from consumers.
- **Bad / trade-off**: the release ticket writes notes for changes it did not
  build, from fragments; a thin fragment makes a thin `UPDATING.md` entry.
  The fragment's prose is reviewed with the ticket that wrote it.
- **Neutral**: two wave tickets that both change the same listed file still
  conflict on that file, as any two tickets editing one file do; and two that
  both add entries to `VERSION`'s `files:` list conflict on that list. The
  decomposition keeps such pairs apart, by an edge, only when they edit the
  same lines.
- **Honest limitation**: the allowance trusts the fragment to name what moved,
  and checks only that it names every moved listed path. A fragment whose prose
  misdescribes the change passes the script; the review and the release
  ticket's reading are what catch it. A bare `gh pr merge` still bypasses
  every check here, as it bypasses ADR-0025's.

## More information

- Implemented in: the plan's first ticket (T-185), then the wave release
  tickets T-186 to T-193; the re-cut is this record's pull request.
- Related: hard rule 3 in the root `AGENTS.md`; ADR-0015 (tagging, unchanged);
  ADR-0025 (amended, clause 4); ADR-0033 (superseded); ADR-0029 (the session
  cap the hand-off still holds); PRD-18's constraints; `tests/self-host.test.sh`
  F3 and F5; `tests/land.test.sh` section 16.
