# Domain glossary — Ubiquitous Language

The registry of canonical terms for agentic-sdlc. Use these spellings and
meanings consistently across **code** (script names, variable names, rule ids),
commit messages, PR titles, ADRs, the diary, and conversations with agents.

One name per concept. An agent given two names for one thing will invent a
distinction between them.

**Adding a term** — introduce it in the same change that first uses it in code.
Say what it *is*, not what it does, and cross-reference the ADR or spec section
that defines its behavior.

**Changing a term** — rename across the whole repo in a single change, and
update this file in the same commit. Do **not** leave aliases: the point of a
ubiquitous language is that there is exactly one name per concept.

**Retiring a term** — keep the entry, mark it _(superseded by `NewName`)_, and
say what replaced it. A deleted entry loses the fact that the old name ever
meant something, which is exactly what a reader of old code needs.

> **Source of truth.** This file is canonical for domain *language*. Where other
> documents disagree on a name, this one wins and they are synced to it. They
> still win on architecture — this carve-out is for naming only.

---

<!--
Grouped by the seam each term belongs to. Entry shape:

  - **Term** — what it is, in one or two sentences. Where it lives. Ref: <ADR>.
    - _Avoid_: <the near-synonym people reach for, and why it is wrong>
-->

## Distribution — what the kit hands over

- **Runtime catalogue** — canonical skill content and the declared active roots
  that expose it to a session. Admission checks filesystem identity, never
  model-visible loading. See ADR-0011 and `scripts/catalogue.md`.
- **Active root** — a repository- or caller-declared runtime skill directory,
  mapped to canonical `.agents/skills` content by a supported representation.
- **Catalogue admission** — the read-time check of active-root identity, exact
  path case and explicitly classified references, owned by Distribution.
- **Kit** — this repository, and the thing being built. A template repo, not a
  package: it is consumed by "Use this template" plus one run of
  `bootstrap.sh`, never by a dependency manager.
  - _Avoid_: "the library", "the package" — nothing here is installed or
    versioned into a lockfile.
- **Consumer** — a project created from the kit. The reader of everything under
  `constitution/` and `templates/`, and the only party `UPDATING.md` addresses.
  - _Avoid_: "the user" — ambiguous between the consumer project's authors and
    the end users of whatever they build.
- **Stamp** — to produce a real file from a `*.template` source by substituting
  its double-brace marks, then delete the source. `bootstrap.sh` stamps
  `constitution/AGENTS.md.template` into `AGENTS.md`. A *copied* file, by
  contrast, is placed byte-for-byte with no substitution.
  - _Avoid_: "generate", "render" — both suggest the source stays around and can
    be re-run, and a stamp is one-shot.
- **Manifest** — `VERSION`'s two lists, `files:` (the shared layer) and
  `skills:` (the roster), in one format: an indented entry whose name is its
  first word, the rest annotation. Read by one grammar,
  `scripts/manifest.lib.sh`, which the gate, bootstrap and the suites source;
  the update recipe keeps its own copy by contract and a suite holds the two
  equal.
  - _Avoid_: "the file list" — the manifest is two lists, and the parser is
    the thing that decides what an entry is.
- **Shared layer** — the files listed under `files:` in `VERSION`, copied
  verbatim into a consumer and not edited there. Changing one is a release
  action, taken once per wave: a ticket lands its change with a **fragment**,
  and the wave's **release ticket** bumps the minor, writes the `UPDATING.md`
  entry and re-captures the transcripts. Ref: `VERSION`, ADR-0053.
  - _Avoid_: "the core", "the framework files" — neither says the thing that
    matters, which is *copied verbatim and therefore diffable*.
- **Fragment** — one file, `.unreleased/<ticket id>.md` (a branch slug where
  there is no ticket), that a pull request moving a shared-layer path with no
  bump adds: one `Moves: <path>` line per listed path it moves,
  `Non-manifest: <item>` lines for the skills, wiring and templates it changes
  outside the manifest, and prose saying what moved and how a consumer takes
  it. The landing script accepts the unbumped move only when the PR's own
  fragment names every moved listed path; self-host F3 reports the drift it
  names `unreleased:`, not red. Kit-only: bootstrap strips `.unreleased/`.
  Ref: ADR-0053.
  - _Avoid_: "changeset", "release note" — a fragment is the input to a
    release's notes, not the notes, and it names paths, not a change set.
- **Release ticket** — the one ticket of a wave that bumps `VERSION`'s
  `shared-layer:` line, stamped `Covers: none (release)`, blocked on the
  wave's shared-layer tickets and on the previous wave's release ticket. It
  folds every fragment on its base into `UPDATING.md` and the history note,
  re-captures the pinned transcripts and deletes the fragments; the landing
  script refuses a bump that leaves one. Release tickets run one at a time.
  Ref: ADR-0053, `/to-tickets` rule 16.
  - _Avoid_: "release PR" for any other bump-carrying PR — a standalone
    release (a ticket stamped as its own release) folds the fragments too.
- **Policy file** — a file the kit ships whose whole purpose is to be edited by
  the consumer, deliberately kept OUT of the shared layer:
  `scripts/docs-conformance/config.mjs`, `scripts/guards.config.sh`,
  `scripts/agents.config.sh`, `scripts/trace.config.sh`, `scripts/vocab.config.sh`,
  `scripts/lens-slice.config.sh`. Mechanism is shared; policy is local. The last
  two ship *filled* (the lenses' path rules fit a kit-shaped layout): a
  vocabulary is the kit's to name where a model id is a vendor's, so the
  consumer edits the kit's words rather than an empty form.
  - _Avoid_: "config" alone — it hides the load-bearing half, which is that this
    file is *not* copied verbatim and may diverge freely.
- **Shim** — a tool-specific entry point (`CLAUDE.md`, `GEMINI.md`) holding
  nothing but `@AGENTS.md` and at most one HTML comment. The `shim-invalid` rule
  enforces the shape, because a tool-specific file that *can* hold a rule
  eventually does, and the repo then has two manuals nobody diffs.
  - _Avoid_: "alias", "symlink" — they are real files with real content, just
    provably no rules.
- **Kit-own file** — a file that exists at the kit root because the kit follows
  its own framework, and that `bootstrap.sh` removes before stamping a
  consumer's equivalent: the root `AGENTS.md`, the shims, and the kit's own
  documentation files. Enumerated by exact path in `KIT_OWN`, and recognised as
  a set by the sentinel `agentic-sdlc:kit-own` in the manual. A file at one of
  those paths that the consumer has locally modified is not kit-own any more,
  and bootstrap refuses rather than deleting it. Ref: ADR-0001.
  - _Avoid_: "kit-only" — that is the *other* list in `bootstrap.sh`
    (`KIT_ONLY`: the tests and CI, removed at the END of the run). The two are
    different sets removed at different times for different reasons.

- **Forward** — an sh tool's file once its port to the `agentic-sdlc` program
  lands: the shebang, comments, and one line that runs the program's
  subcommand for the tool (the file name minus `.sh`, dots turned into
  hyphens), or prints one line naming `install.sh` and exits 127 when no
  program is on PATH. Every `sh scripts/<tool>.sh` caller keeps its command line. A sourced
  library's forward is a **function forward**: still a sourceable file, each
  function one line calling the program. Ref: PRD-18, `docs/specs/port.md`.
  - _Avoid_: "wrapper", "shim" — a kit wrapper adds a policy, and a shim is
    the one-import manual file; a forward adds nothing.
- **Port inventory** — `scripts/port-inventory.kit.txt`, one line per sh tool
  the kit ships with its wave and its state, `sh` or `rust`: where the port to
  the program stands. `sh scripts/port-inventory.kit.sh` holds it to the tree.
  Kit-only. Ref: `docs/specs/port.md` (port/R7, port/R8).
- **Policy-file parser** — the program's reader of a kit policy file
  (`scripts/*.config.sh`): comments, blanks and variable assignments read to
  the values sh sourcing gives them, and any other line refused, naming the
  file and the line. Ref: PRD-18 (port/R5, port/R6, not yet built).
  - _Avoid_: "sourcing" for the program's read — the program runs no line of
    the file.

## Enforcement — what keeps the documents honest

- **Gate** — a check that must pass before a push lands, run by
  `.githooks/pre-push` and re-run in CI. The kit has two: the **docs gate**
  (`scripts/check.sh`) and the **TDD pairing guard**
  (`scripts/tdd-pairing-guard.sh`). Every gate has a loud, logged bypass. A
  gate with a **gate mode** hands each change it would block to the mode
  switch, `agentic-sdlc gate check`, and blocks only in `enforce` (ADR-0058,
  PRD-19).
  - _Avoid_: "linter" — a gate checks that documents and reality still describe
    each other, not that code is formatted.
- **Gate mode** — how a gate acts on a change it would block, one of three:
  `off` (it does not run, and records nothing), `observe` (it lets the change
  through and records one `gate.observe`) or `enforce` (it refuses the change
  and records one `gate.block`). Read from the **gates policy** at the base;
  an unreadable policy, a word outside the three or no base is `enforce`
  (ADR-0058).
  - _Avoid_: "warn mode", "audit mode" — `observe` is the one word.
- **Gates policy** — `scripts/gates.config.sh`, one `GATE_<NAME>=<mode>` line
  per gate, read at the base through the policy reader, so a branch cannot
  loosen the gate that judges it. Ships filled, no kit twin; a gate it names
  no line for is `off` — not adopted yet (ADR-0058).
- **Gate escape** — in `enforce`, the third consecutive attempt of a gate on
  one branch after two blocks, let through and recorded as one `gate.escape`
  naming both blocks; a `gate.pass` between blocks restarts the count. The
  **low-risk lane** holds that branch's pull request, `gate-escape`
  (ADR-0058, ADR-0067, PRD-19 R7 to R9).
  - _Avoid_: "escape" alone — that is the **low-risk lane**'s **Escape**, a
    post-merge outcome; and "bypass", which leaves no record.
- **Reading mark** — how far into the trace's event files a gate last read, and
  which gates' runs of blocks stood there: `gate-mark` in the trace directory,
  so a pass reads only what was appended since (the kit's ADR-0069). Derived
  from the events and no record: it is rebuilt when it is missing or wrong.
  - _Avoid_: "cache", "index", "state file".
- **Gate report** — `agentic-sdlc gate report <gate>`: each `gate.observe` of
  a gate since its mode last changed at the base, with its latest **gate
  ruling**, and a last line saying whether the gate is ready for `enforce`.
  It promotes nothing (PRD-19 R18 to R20).
- **Gate ruling** — `right` or `wrong` on one would-have-blocked case,
  recorded by `agentic-sdlc gate rule` as one `gate.ruling` naming who made it,
  `operator` or `session`; the latest stands, and only the operator's `right`
  readies the gate.
  - _Avoid_: "ruling" alone — that is `keep` or `change` on a confirm-list
    item (ADR-0048).
- **Verification stamp** — the one `Verified-by:` trailer a commit carries,
  its words from a closed list (`suite`, `acceptance`, `review`, `verifier`,
  `manual`, `none`), recorded per commit as one `commit.stamp` naming the
  commit's tree, `tree:<tree object id>` (PRD-19).
  - _Avoid_: "stamp" alone — bootstrap's **Stamp** makes a file from a
    template, and a ticket's stamp is its `Tier:`, `Confidence:` lines.
- **Commit gate** — the `commit-msg` hook that judges each commit's
  **verification stamp**, in its **gate mode**, whether or not an
  agent-harness marker is set (PRD-19), holding a `suite` claim to the
  **suite runner**'s latest record on the commit's tree. It judges every commit git
  runs the hook for but one on an unborn HEAD or one with an empty message; a cherry-pick, a rebase's
  picks and `--no-verify` run no hook.
- **Suite runner** — `agentic-sdlc suite`, which runs every script in
  `tests/` and records one `suite.run`, `pass` or `fail`, naming the tree it
  ran on: the evidence a `suite` stamp is checked against (PRD-19).
- **Evidence run** — one scoring of the code a change touches by an outside
  tool, recorded as one trace event naming the head and the base. The CRAP
  run, `agentic-sdlc evidence crap`, judges the functions the change added or
  rewrote, and any it cannot tell about, and records `evidence.crap`; the mutation
  run records `evidence.mutation`. Its outcome is one of five: `pass`; `over`,
  a CRAP score above the threshold; `survived`, a mutant no test killed;
  `unavailable`, the tool is missing or gave no result that can be read; and
  `capped`, a mutation run stopped at a limit. Only `pass` is a pass
  (ADR-0065, ADR-0070, PRD-20).
  - _Avoid_: "evidence" alone for it — the **check table**'s evidence cell is a
    pin or a URL.
- **Evidence policy** — `scripts/evidence.config.sh`, the limits an **evidence
  run** judges by and the commit each tool is installed at, read at the base
  through the policy reader. Ships filled, no kit twin (ADR-0065).
- **CRAP score** — crapper's number for one function: its complexity weighed
  against how much of it the tests cover. Higher is riskier; 30 is the shipped
  threshold, and a score must be above it to be `over`.
- **Guard** — a rule about a *diff* rather than about the tree: the pairing
  guard, the behavior-delta guard. Guards read git history and produce a
  verdict about a range. The **root guard** is the one about *where* a change
  is made rather than what it holds: `.githooks/pre-commit` refuses an agent's
  commit from the root checkout, and the adapter's pre-tool hook refuses an
  agent's edit there (hard rule 1). A call that hook cannot judge is the gate
  `root-guard-open`, run in its **gate mode** (PRD-19).
- **Docs harness** — `scripts/docs-conformance/`, the Node implementation of the
  docs gate's reference checks. Dependency-free ESM. When node is absent,
  `scripts/check.sh` runs a **reduced POSIX fallback** and prints a notice
  naming what it can no longer see.
  - _Avoid_: "the validator" for the whole tree — a *validator* is one module
    under `scripts/docs-conformance/validators/`; and the bare "harness", which
    since the agent-harness axis means two things here — see "Words this
    project does not use".
- **Rule id** — the kebab-case name a violation reports under:
  `placeholder-unstamped`, `root-manual-missing`, `shared-layer-missing`,
  `path-missing`, `skill-missing`, `article-unreferenced`, `shim-invalid`,
  `portability-leak`. Suites assert on these strings, so they are API.
- **Article** — an on-demand layer of the constitution under `constitution/`,
  loaded when relevant and binding while loaded. Every article must be reachable
  from the root manual (`article-unreferenced`), because an article nothing
  points at binds nobody and rots unseen. The kit's one **kit-own article**,
  `docs/capability-tiers.md`, sits outside that directory on purpose: kit-own,
  never shipped, reached from the root manual by name. Ref: ADR-0014.
- **Advisory** — a gate finding on the warning channel: printed to stderr by
  the docs harness and relayed by `scripts/check.sh` on a green run, never failing
  the push. The decision-anchor advisories name a promotion path in their
  validator's header comment. The kit has nine (`skill-web`, `skill-paths`,
  `skill-bridge`, `mutation-decision`, `design-brief`, `housekeeping-due`,
  `banned-words`, and the two that read a policy file's setting, `trace-off`
  and `reviewer-unmapped` — the count moves with
  `scripts/docs-conformance/runner.mjs`). An advisory is the posture for a
  rule about consumer-owned prose, where version skew is a sanctioned state.
  - _Avoid_: "soft failure" — an advisory does not fail; "lint warning" — it
    reports a missing decision, not a style slip.
- **Anchor** — a labeled decision in a stamped article, `**Label**:`
  followed by the decision, with exactly two honest forms: the decision, or an
  explicit `none — <reason>`. The template stamps the label with a mark after
  it; an advisory referees the filled article. The kit has four: the mutation
  decision, and the design brief's paradigm, architectural style and context
  map.
  - _Avoid_: "placeholder" — a placeholder is the unstamped mark the gate
    rejects; an anchor is the line that survives stamping.
- **Portability** — the property the shared articles must keep: copyable
  verbatim into a repo that shares none of this one's vocabulary. Enforced as a
  deny-list (`portability-leak`) over product names, hostnames, vendors,
  tool invocations, slash commands and repo paths.
- **Oracle** — the thing a self-measurement is graded against: who wrote the test
  fixtures, when, which version they were written for, and the comparator
  (another measurement, a held-out set, or the thing itself). Every measurement
  the kit reports names its oracle so the reader can tell a self-graded number
  from a held-out one. Rule: a comparator is always named, never implied.
  Where nothing was written as a fixture — a calibration row in `/retro`,
  graded by a human's verdict at the quiz or on a review thread — that human
  is the *who*, and the clause keeps its four parts. A row that measured
  nothing — no fixtures written, no comparison made — has no comparator to
  name, and says so instead of implying one: `oracle: none — <why>`. Question
  8's label row is one when none of its stamps carries the pre-quiz label.
  _Ref_: #276 (PRD #273), #342, #332; extends the kit's own mutation decision (diary,
  2026-09-02).
  - _Avoid_: "baseline", "ground truth" — the oracle is the complete context
    of comparison, not a single number or an assumption.
- **Base branch's version** — a file's content at the commit a base ref names,
  read from git's objects, never from a working tree: in CI the pull request
  event's base commit, in a review the ref the review diffs against. The base
  branch's tip, never the merge base, so a tightening binds every open pull
  request from the moment it lands. Ref: ADR-0039.
  - _Avoid_: "main's copy" — the base is whatever ref the judge names.
- **Judging file** — a file whose content decides how a change is judged. The
  **judging set** is fixed by place and suffix: every `.config.sh` file directly
  under `scripts/`, the docs gate's `config.mjs` and `local-vocabulary.mjs`,
  every file directly under `.githooks/` and `.github/workflows/`, the risk
  policy, plus each path the risk policy's extra list names at the base. Every
  **policy file** is one; so is the wiring that runs a guard or the gate.
  Matched by whole path: a file of the same name elsewhere is not. Ref:
  ADR-0039, `policy/R9`.
- **Policy reader** — `scripts/policy.sh`, the one program that reads a
  judging file at a base ref. Three questions: `read`, `touched` and
  `thresholds`. Shared layer. Ref: ADR-0039, `docs/specs/policy.md`.
- **Fail closed** — the policy reader's answer when it cannot give the base
  branch's version: one `fail-closed <reason> <path>` line, exit 3, the reason
  one of `no-base`, `missing`, `unreadable`, `invalid`, and nothing read from a
  file. Each judge maps it to its strictest path, never to a pass. Ref:
  ADR-0039.
  - _Avoid_: "fall back" — a fail-closed answer never falls back to the working
    tree or to a shipped default.
- **Risk policy** — `scripts/risk.config.sh`, the policy file holding the two
  thresholds a review area must meet (`miss-rate-below`, `precision-floor`, whole
  percents) and the extra list of judging paths. Ships filled, no twin (the
  ADR-0003 amendment), and is always read at a base. Ref: ADR-0039,
  `policy/R15`.
- **Lane policy** — the policy file naming the **low-risk lane**'s operator (a
  forge login, its standing authorization), the landing command
  `/pr-iterate` runs, and the hold patterns. A file of its own under
  `scripts/`, its name ending `.config.sh`, so it is read at the base like any
  judging file: ships empty, so a consumer's lane is closed, with a kit-only
  twin holding the kit's values. The lane is **open** only when it names an
  operator and can be read. Ref: ADR-0047, PRD-10.
  - _Avoid_: "risk policy" (that one ships filled, no twin), "lane switch"
    (the name opens; the **kill switch** stops).

## Process — how work moves

- **Task contract** — the worktree-local Process record admitted before task
  work: kind, scope, acceptance, phases, endpoint, authorization, source
  provenance, baseline Git identities and runtime catalogue identity. It routes
  proportionately and preserves explicit exceptions; it is operational state,
  separate from the optional trace. See ADR-0011 and `scripts/task.md`.
- **Tier** — the capability size stamped on a ticket when it is *written*:
  `planner`, `implementer`, `mechanical`, `reviewer`. Resolved to a model at
  spawn time by `scripts/agents.lib.sh` from the mapping in
  `scripts/agents.config.sh`. The kit names no model anywhere. A `mechanical`
  stamp needs both of the rubric's conditions — the ticket names the one
  command whose exit is its oracle, and the change is one file or one pattern
  applied uniformly across many — so a refactor that touches many files for
  different reasons, or a definition of done with an "unless" in it, is not
  `mechanical`, and the rubric's later questions size it.
  - _Avoid_: "model", "agent size" — the tier is a decision about the *work*,
    deliberately made before anyone knows which model will run it.
- **Task domain** — the resolver's optional *second* axis: what the work is made
  **of**, where the tier is how big it is. `content`, `code`, `html-report`. A
  ticket carries one only when the medium would change which model you would
  pick. The axis also admits a token that names a **situation** rather than a
  medium, chosen at spawn time and never stamped on a ticket: `self-implemented`
  on the reviewer tier is the worked example — the session wrote the diff on
  the model the reviewer tier maps to, so the reviewer needs a second answer.
  Unlike the four tier names its vocabulary is **open and local**, so an
  unmapped domain falls back to the plain tier silently; what is not open is its
  **shape** (`[a-z][a-z0-9-]*`), because the token is interpolated into the
  variable name `AGENT_TIER_<TIER>_<DOMAIN>`. A situation domain's answer is
  also compared against the **session's own model** when the caller names it
  (`AGENT_SESSION_MODEL`, in the policy file's own word): a reviewer answer equal
  to it is refused, walking on to the plain tier and then the policy's ordered
  `AGENT_TIER_REVIEWER_FALLBACK`, skipping too every model the caller names in
  `AGENT_UNREACHABLE_MODELS`, or to nothing with a warning — the reviewer is a
  relation between two models, and only the caller holds the second. One domain the kit names itself: `judge`, on the
  `mechanical` tier — a typed judge specified by its contract (state and typed
  questions in, typed answers with per-option probabilities out), in two
  shapes, **decide** among supplied options and **rank-or-verify** over
  supplied candidates; shipped unmapped, and mapped by the kit's own policy
  for the review replay's rank-or-verify judge alone. Ref: ADR-0007; ADR-0010
  for the judge, ADR-0055 for the replay's mapping.
  - _Avoid_: "category", "type of work" — and never a second tier. A `Domain:`
    on every ticket is the same non-decision as one tier on every ticket.
- **Vocabulary** — a decision field's closed token set, canonical order
  included: the words a stamp, a finding or a triage may carry for that field
  (`tier`, `label`, `severity`, `status`, `action`, …), declared as data in
  `scripts/vocab.config.sh` and refused outside of by `scripts/vocab.sh` where
  the line is read. The order is part of the vocabulary — it is the order a
  judge is shown the tokens, fixed so position bias can be measured later —
  and every token is a neutral name that carries no answer in its spelling
  (`apply`, `escalate`; never `safe-to-apply`). The task domain's is the one
  open vocabulary, held to its shape alone; the tier's is the resolver's, read
  by the checker and never widened. Ref: PRD #273.
  - _Avoid_: "enum", "options" — neither has a canonical order or an owner;
    and "the vocabulary" for the docs harness's `local-vocabulary.mjs`, which
    is your product's words for the gate, not a decision field's.
- **Decision line** — the vocabulary checker's unit of input: one
  `<Field>: <value>` line — `Tier: implementer`, `Severity: high` — lifted
  out of a ticket body, a review report or a subagent's return by the skill
  that reads it, and handed to `scripts/vocab.sh`. A line whose key is no
  declared field is not one, so a whole body may be handed over; a field said
  twice with two values has no value and is refused. The line is **bare**: one
  wearing a list marker or emphasis (`- Tier: …`, `**Tier:** …`) is not a
  decision line to the checker, and lifting it out of its markup is the
  caller's job. Not an anchor: an anchor is a labeled decision in a stamped
  article, refereed by an advisory, and is never read by the checker.
- **Confidence** — how sure a tier or autonomy-label stamp LOOKED to the
  session that made it, never how likely it is right: one of three tokens
  (`low`, `medium`, `high`), stamped by `/to-tickets` on both. The tier's is
  a `Confidence:` decision line under the `Tier:` line in the ticket body;
  the label's is shown at the quiz and recorded on the `ticket.write` event
  under its own key, never in the body. It sorts the quiz low first
  and sends `/implement` back to its restatement on a `low` tier; no autonomy
  decision reads it, and nothing has measured it yet. Ref: PRD #273.
  - _Avoid_: "probability", "certainty", "score" — it reports a reading, not
    a likelihood.
- **Risk** — how risky a ticket's change is, stamped as one `Risk:` decision
  line: a level, `low` alone or `high` with exactly one reason (`irreversible`,
  `security`, `invisible`, `shared-layer`, `unclear`, `unlearned`,
  `outward`). It is a **qualified field** of the vocabulary: the policy names
  the levels, the levels that take a reason, the reasons and the reserved
  ones. `unlearned` and `outward` are written only by the risk rule, a caller
  that declares itself so to `scripts/vocab.sh` with `--writer risk-rule`;
  a planner, a ticket and the stamp reader never can. A ticket with no
  `Risk:` line is read as `high unclear` by every reader that acts on risk,
  and the line is never written in for it. Its confidence is its own key,
  `Risk-confidence:`, so the body's one `Confidence:` line stays the tier's.
  Ref: ADR-0037.
  - _Avoid_: "severity" — that is a review finding's bucket, not a ticket's
    stamp; and "risky", which a token may not be.
- **Test tier** — the tier of test that checks one requirement: `unit`,
  `suite`, `e2e` or `manual`, stamped as one `Test-tier: <requirement id>
  <tier>` line per id on the ticket's `Covers:` line. It is a **keyed
  field** of the vocabulary: the id is held to the requirement library's
  bounded grammar, the tier to its tokens, and one id given two tiers is
  refused. A ticket carries at most 32 such lines, the bound the vocabulary
  policy publishes. Ref: ADR-0037.
  - _Avoid_: "capability tier" or "tier" alone — the tier is the model's;
    the test tier is the test's.
- **Acceptance test** — a test named on a ticket, before the build, as part
  of the definition of done of one requirement the ticket covers. A
  requirement may have several. A human approves them before the build
  starts, and the build starts from them red and never edits them (PRD-14).
  Ref: ADR-0037.
  - _Avoid_: "the ticket's tests" — the build's own tests are tests too;
    an acceptance test is one named before the build.
- **`Accept-test:` line** — the stamp line that names one acceptance test:
  `Accept-test: <requirement id> <test pin>`. A **keyed field** of the
  vocabulary, like `Test-tier:`, but its value after the id is a test pin
  held to the checker's grammar, never to tokens; the id must be on the
  ticket's `Covers:` line, an id may repeat once per test, and a ticket
  carries at most 32 such lines. `/to-tickets` rule 8 lets it name a path.
  Ref: ADR-0037.
- **Test pin** — `<path>::<test-name>`, the name of one test in one file,
  split at its first `::`: at most 200 bytes of printable ASCII and no `|`,
  the path relative, non-empty, with no space and no `..` segment, the test
  name non-empty and free to hold spaces. The check table's evidence pin is
  a test pin with `@<commit>` after it. Ref: ADR-0037.
- **Approval record** — the `tests:` block of a factory ticket's front
  matter, `commit`, `by` and `at`, which the software factory writes when the
  operator approves the ticket's acceptance tests. The kit reads it and never
  writes one. Ref: ADR-0046.
- **Approval commit** — an approval record's `commit`: a commit whose tree
  holds every file the ticket's `Accept-test:` lines name, at the approved
  content. It need not be on the base branch. Ref: ADR-0046.
- **Held ticket** — a factory ticket that, read at the base, carries an
  approval record and whose `stage` is not `done`. Its approved test files
  are held from the approval until it is done. Ref: ADR-0046.
  - _Avoid_: "locked test" — the hold is a check at the base, not a lock.
- **Acceptance guard** — `scripts/acceptance-guard.sh`: `check` names each
  held file a diff changed, `tests` says what a ticket's approved tests are or
  that they are owed, `held` lists the held files, each read at a base
  through the policy reader and failing closed. CI runs the base's copy of it,
  never the pull request's. Ref: ADR-0046, `docs/specs/acceptance.md`.
- **Adoption date** — the factory project manifest's
  `acceptance_tests_since`: a ticket created before it is exempt from owing
  approved tests, the one exemption there is. Unset, nothing is owed, and
  approvals already recorded are still held. Ref: ADR-0046.
- **Owed** — a ticket that is not exempt, has no approval record, and covers
  an id stamped with a `Test-tier:` other than `manual`: its acceptance tests
  must be approved before it is built. Ref: ADR-0046.
- **Tests-first mode** — how `/implement` builds a factory ticket the
  acceptance guard's `tests` answers `approved` for: the approved files
  committed alone and unchanged as the build's first commit, run red before
  any other code, never edited, and all green with the full suite before the
  pull request opens. An `owed` ticket or a failed-closed answer stops the
  build before its first commit. Ref: ADR-0046, `docs/specs/acceptance.md`.
- **Check table** — the block in a PR body that shows, per requirement the
  ticket covers, the test tier that checked it, the **result** (`pass`,
  `fail`, `skipped`) and the evidence: a `<path>::<test>@<sha>` pin, an
  `https://` URL, or `-` on a `skipped` row. It opens with a
  `<!-- check-table -->` marker and the header `| Requirement | Test tier |
  Result | Evidence |`, holds at most 64 rows, sits above the explain-diff
  marker, and is written by `/implement` alone. The **check-table reader**,
  `scripts/check-table.sh`, holds it to the ticket's `Covers:` and
  `Test-tier:` lines and prints only ids, tokens and row numbers. Ref:
  ADR-0037.
  - _Avoid_: "test report" — the table is evidence per requirement, never a
    suite's log.
- **Scope** — the mark Agent 7 of `/review-pr` puts on every ⚠️ UNSPECIFIED
  item of the confirm-list: `inside` when its effect stays inside the change
  (a name, a structure, internal error wording, a test's shape), `outward`
  when a user, a consumer or another skill sees or relies on it (an output
  format, a flag, an exit code, a rule an agent obeys). Written as the first
  words of the item's arrow line, or right after the tag in a dispatched
  report. An item with no scope, or a word the vocabulary's `scope` field
  does not hold, is read as `outward`. The Axis-2 verdict counts the outward
  items as `data.outward`. Ref: ADR-0038.
  - _Avoid_: "severity" or "impact" — the scope says who may decide an item,
    never how bad it is.
- **Surface** — what an outward ⚠️ UNSPECIFIED item touches, written by Agent 7
  as `surface: <token>` right after `scope: outward`: `output-format`, `flag`,
  `exit-code`, `agent-rule` or `other`, the vocabulary's `surface` field. A
  missing surface, or a word the field does not hold, is read as `other`. The
  Axis-2 verdict lists each outward item with its surface as
  `data.outward_items`, `A2-<n>:<surface>` entries in confirm-list order.
  Ref: ADR-0048.
  - _Avoid_: "category" or "area" — a review area is the lens slicer's word.
- **Ruling** — the trace kind for a decision on one outward confirm-list item:
  `keep` or `change`, on `pr:#<N>`, naming the item (`A2-<n>`), its surface,
  the head commit it was made at and who made it — `operator`, `session` or
  `default`. Ref: ADR-0048.
  - _Avoid_: "approval" — a ruling decides one item, never the PR.
- **Ruling recorder** — `scripts/ruling.sh`, the command that records a
  ruling: given a PR, an item and `keep` or `change`, it takes the surface
  from the latest Axis-2 verdict at the head and the head itself, reads who
  rules from the environment — `session` under an agent-harness marker,
  `operator` otherwise, never an argument — and records once per PR, item,
  head, maker and outcome. `--unruled` lists the outward items not **ruled**
  `keep` at the head — ruled meaning the latest operator or default ruling
  there reads `keep` — each with its two commands. `--defaults` applies the
  **ruling defaults**. Ref: ADR-0048.
  - _Avoid_: "approver" — it records one item's ruling, never the PR's.
- **Ruling default** — an entry `<review area>:<surface>` in the risk
  policy's `RISK_RULING_DEFAULTS`, read at the base: the operator's answer
  given in advance. The ruling recorder's `--defaults` rules an outward item
  of that surface `keep` by `default` when every review area the PR's diff
  touches is paired with it; an operator ruling at the same head wins. Ships
  empty. Ref: ADR-0048.
  - _Avoid_: "auto-approve" — a default rules one item, never the PR.
- **Decision log** — the block in a PR body where `/pr-iterate` records each
  ⚠️ UNSPECIFIED item marked `scope: inside` that it decided itself, kept or
  amended. It opens with a `<!-- decision-log -->` marker and the header
  `| Decision | Surface | What was decided | Why |`, sits above the
  explain-diff marker, and is created by its first row. A row's id, `D-<n>`,
  is numbered from 1 and never renumbered; a row a later review marks
  outward is struck, its id kept, and the item held. Each row is one
  `finding.triage` carrying `data.scope=inside` and `data.decision=D-<n>`.
  Outward items are never logged: they stay the operator's. Its prose is for
  the operator; a skill reads the log only for its ids. Ref: ADR-0038.
  - _Avoid_: "changelog" — the log records rulings on a review's items, not
    what the diff changed.
- **Typed return** — what a delegated untrusted read sends back: a **declared
  shape** of bare decision lines from the vocabularies plus one **evidence**
  line quoting a span of what was read, and nothing else. The caller checks
  every return before reading it — the shape itself, then the values through
  `scripts/vocab.sh` — and one that fails is **unreadable**: refused whole,
  never printed, never acted on, and reported by comment and position only.
  What reaches the session is the declared fields and one verified quoted
  span, which is untrusted data still. Free text in a return is a finding, not a result.
  `/pr-iterate`'s read of review-comment bodies is the first:
  `Command-shaped:`, `Action:`, `Evidence:` — and `Author-kind:`, which the
  forge states, is stamped by the caller and never asked of the reader. A
  typed return carries a classification, never a specification, so where the
  session must read the text itself the return is a **pre-screen** that comes
  before that read and never replaces it: `/to-tickets` over a PRD issue body
  and `/dogfood` over product output each return `Command-shaped:` and
  `Evidence:` — `yes` is a stop, `no` is followed by the ordinary read, as
  data. Ref: PRD #273, #278, #280.
  - _Avoid_: "summary", "report" for what the subagent returns — prose is the
    channel an injected instruction rides back in.
- **Phase** — the kind of work a SKILL is, declared in its own frontmatter
  (`metadata.phase`) and shipped with it: `planner`, `implementer`, `tester`,
  `mechanical`, `reviewer`. Where a tier sizes one ticket, a phase sizes the
  skill, so a session can resolve the model a command deserves without a
  ticket in hand. `tester` is the one that is not a tier — it is implementer
  work whose medium is a test, carried as the `tests` domain, because the
  tier vocabulary is closed.
  Where a ticket and a skill both answer, the **ticket wins**: its tier was
  decided by the actor with a view of the whole wave, and the phase is what
  sizes a command nobody wrote a ticket for. Ref: #229.
  - _Avoid_: "step" (the chain's order is not the work's kind), and "tier"
    for this — a tier is stamped on a ticket, a phase is declared by a skill.
- **Agent harness** — the agent CLI a tier's model runs *in*: the program that
  holds the session, loads `AGENTS.md`, and owns the tool calls. The resolver's
  optional *third* axis: declared in `AGENT_HARNESSES` and written as the
  prefix of a tier's value (`<agent harness>:<model id>`), which is the design
  ADR-0005 records and #173 builds — until that lands, the name is settled here
  and the mechanism does not exist yet. Where the tier is how
  big the work is and the task domain is what it is made of, the agent harness
  is *whose* session runs it — the axis that makes a reviewer from a different
  vendor reachable without CI. An unprefixed value means the caller's own agent
  harness, which is what every tier meant before the axis existed.
  - _Avoid_: the bare "harness" — see "Words this project does not use";
    "provider" (that is the vendor behind the model, not the program running
    it); and "runner".
- **Provider** — the vendor behind a model, as the agent-harness entry above
  already uses the word. The kit's agents policy declares one provider per
  agent harness and one for the session's own, and a model's provider is its
  agent harness's. Comparing **families** (ADR-0027) is a different and finer
  test: two models of one provider can differ in family and share a provider.
  The verifier's walk tries another provider first. Ref: ADR-0044, PRD-13.
  - _Avoid_: "vendor" for the policy's word (it is the plain meaning, not the
    token), and "agent harness" — the program a model runs in.
- **Budget** — the two ceilings a dispatched worker's whole process tree runs
  inside: a task ceiling and a memory ceiling, decided at dispatch time as a
  percentage of the host — the task ceiling the operator's own session runs
  under, and the memory available right now — clamped to a policy floor and
  ceiling. Percentages and clamps are policy-file variables in
  `scripts/agents.config.sh`; derivation, the enforcement ladder and the
  verdict are the program's for a dispatch and the Budget library's
  (`scripts/budget.lib.sh`) for a suite, the exit status (71) the
  dispatcher's, and `--dry-run` shows the budget before a token is
  spent. A nested dispatch inherits the outer's and never opens a fresh one.
  Every suite runs inside one too, applied by the shared test harness through
  that library, down the same ladder; `AGENT_SUITE_BUDGET=off` is the off
  switch. Ref: ADR-0006, and its #209 amendment.
- **Session cap** — how many tickets of a frontier may run as sessions at
  once, stated by `/to-tickets` at its hand-off: the host's
  concurrent-subagent limit divided by the seven lenses one `/review-pr`
  spawns, rounded down and never below one. The limit is the agent tool's,
  read as the project states it in its workflow article; unstated, the cap
  is one session at a time. The cap is then held to the vendor's usage
  window — the most review-bearing sessions one window carries, a value in
  the agents policy that `--session-cap` reads — whichever is lower; a
  window that runs out stops every session on it at once. Not the **Budget**: that bounds one worker's
  process tree by the host's memory and tasks, this bounds how many sessions
  share the tool's subagent slots. Ref: #483, ADR-0029.
- **Trace** — the append-only record of the chain's decisions: one event per
  line, per-day files under a trace directory the policy file names, written
  by `scripts/trace.sh` and read only after the fact — by the operator, a
  diagnosis or a retrospective, never by a chain skill (shared invariant §4).
  Unconfigured is a working state: with no directory named, an emit is a
  silent no-op. The kit traces itself through a never-shipped twin of the
  policy file. Ref: ADR-0008, PRD #237.
  - _Avoid_: "log" (a trace is structured and joinable, a log is lines);
    "telemetry" (nothing leaves the machine); "memory" (ADR-0005's non-goal
    stands — the chain never reads it back).
- **Event** — one line of the trace: a schema version of its own (1 or 2,
  ADR-0064), a UTC timestamp, an id, a **kind** from a closed vocabulary (unknown is a usage error, like an
  unknown tier), the resolver's words where they apply, an outcome
  (every kind has an outcome vocabulary of its own and refuses a word it
  does not declare; `note` alone takes any one word), a one-line reason, raw token counts, and an open `data` map of strings —
  open except the keys a reader joins on, held at emit to the shapes
  `TRACE_SHAPES` declares: `finding.raise`'s `data.id`, the review's
  severity id `[CHML]-[0-9]+` (2026-10-07); `finding.triage`'s `data.id`, one token, its
  `data.source`, one of check, bot, human or local, and a local finding's
  id, `[CHML]-[0-9]+` — or `A2-[0-9]+` for a confirm-list item, numbered in
  the list's order — which no other source may carry; `pr.iterate`'s
  `data.iteration` and its three counts, digits, the counts required when
  the outcome is green or red (ADR-0008, amended 2026-10-01 and 2026-10-02).
  A `spawn`'s `model`, when present, is one id the agents policy maps, as
  `sh scripts/agents.lib.sh --ids` lists it — never the spawn word an
  in-session spawn parameter took (2026-10-07, #569).
  Fields sit in a fixed order and absent optionals are omitted; nothing ever
  rewrites one — a correction is a new event. A finding has three kinds:
  `finding.raise` when a review reports it, `finding.triage` for the
  session's own decision on it, and `finding.dismiss` when a human closes a
  posted one with no commit answering it — on the raise's subject, joined to
  it by the `file:line` both carry as `data.where` (ADR-0008, amended
  2026-09-30).
  - _Avoid_: "entry", "record" — both are used for the decision records.
- **Stream** — whose tool wrote a trace event: `kit` or `factory`, the
  `stream` field of a schema-2 event. An emit is the factory's only when it
  passes `stream=factory`. Ref: ADR-0064, PRD-22.
  - _Avoid_: "source" (a triage's `data.source` is where its finding came
    from).
- **Instance id** — a random id minted once per installation and kept under
  the trace directory, never committed: the `instance` field of a schema-2
  event. It names a trace directory, never a person or a machine's name. Ref:
  ADR-0064.
- **Project id** — a random id minted once per project and **committed**, in
  the trace policy or, in a factory project, the factory's manifest, so every
  developer's events carry one: the `project` field of a schema-2 event. Ref:
  ADR-0064.
  - _Avoid_: the project's name, or the manifest's `id:`; this one says
    nothing private.
- **Project key** — the secret a project's developers share by hand, under
  which a private value is hashed into its id. Kept under the trace directory,
  never committed and never sent. Ref: ADR-0064, PRD-22.
  - _Avoid_: "token", "password" (it opens nothing; it makes ids agree).
- **Id map** — the file under the trace directory pairing each id given to a
  private value with the value, so an id can be turned back on the machine
  that holds it. Never committed and never sent. Ref: ADR-0064, PRD-22.
- **Sent form** — a trace event with its private values replaced by their ids
  and its payload left out, the only form of an event that may leave the
  machine. Nothing sends it yet. Ref: PRD-22, `docs/specs/trace-identity.md`.
  - _Avoid_: "export" (`trace.sh export` prints events as they were written).
- **Feedback** — the event kind that carries a human's verdict on a landed
  slice: subject `ticket:#N`, related to its `pr:#N`, outcome one of `hit`
  (the slice as planned), `adjusted` (the next slices re-cut on what it
  taught) or `missed` (it did not do what it was for), reason the operator's
  words summarised to one line. The tracer bullet's adjust-aim record. `/merge-train` asks it once
  per landed PR and may not end the landing without it; `/pr-iterate` emits
  it when a human comment changes the plan. A fourth outcome, `unasked`, is
  the train's alone: the train ran autonomously and nobody could answer, so
  the reason names the instruction that made it so. `unasked` is not a
  verdict — a reader counts it with the landings that got none (ADR-0008,
  amended 2026-10-01). `data.by` names who answered: `operator`, a human
  in the session; `train`, `/merge-train` judging the slice itself under
  the operator's delegating instruction. `unasked` carries `train` too, and
  `/pr-iterate` writes `operator` always (ADR-0008, amended 2026-10-01,
  #385).
  - _Avoid_: "review" (a review is on a diff; feedback is on a slice);
    "rating".
- **Post-merge outcome** — one `merge.outcome` event: what happened to a
  landed PR after its merge, on subject `pr:#N`. Outcome one of `reverted`,
  `fixed` or `qa-failed`; `related` names the evidence PR where there is
  one, `data.by_sha` its merge commit, `data.files` the files of the PR's
  lines it touched, `data.days` the days between the two landings, and
  `data.ticket` the factory ticket a `qa-failed` comes from. Every field is
  a sha, an id, a path from git's diff, digits or an outcome word, never
  prose (ADR-0036).
  - _Avoid_: "incident"; "regression" (a fix is counted whatever it fixed).
- **Outcome recorder** — `sh scripts/trace.sh outcomes`: reads git and the
  trace and writes the **post-merge outcomes** they prove: a
  `reverted` against each landed PR whose lines a later `revert` landing
  removed, a `fixed` against each whose lines a `fix` landing removed or
  rewrote inside the **fix window**, with the days between in `data.days`,
  as git blame at that landing's first parent says, and — where the
  repository holds a `.factory/` folder — a `qa-failed` against the PR a
  factory ticket whose QA failed links, its id in `data.ticket`. A commit maps
  to a PR only through a `merge.land`'s merge sha; from a commit message
  it reads only the Conventional Commit type and, for a revert that removes
  no line, a 40-hex sha, and from a factory ticket only `qa.outcome` and
  `links.pr`. Idempotent: a second run writes nothing. Run by the
  operator and `/retro`'s question 2, before the record reader (ADR-0036).
  - _Avoid_: "backfill script" (its first run backfills; every run records).
- **Review replay** — `sh scripts/replay.kit.sh`, kit-only: runs the review
  again on this repository's past PRs whose outcome is known and reports how
  many known defects it finds, at what cost (PRD-16). Its first step,
  `cases`, builds the **defect cases** and **control cases** from git
  history with the **outcome recorder**'s method — blame at a `fix` or
  `revert` landing's first parent — reading landings from the default
  branch's merge commits rather than from `merge.land`. Its files live under
  a gitignored `.replay/` at the root checkout; it records no trace event.
  - _Avoid_: "benchmark", "eval" (it measures one review chain on one
    repository's own history).
- **Defect case** — a merged PR whose lines one later `fix` or `revert`
  landing removed or rewrote, inside the **fix window**: a review that
  should have caught a real defect. Its reviewed commit is its merge's
  second parent, its base the first. A repairing landing whose lines blame
  to more than one PR makes a defect case of each, its **answer key** naming
  them all on a `key-also:` line.
- **Control case** — a merged PR landed longer ago than the **fix window**
  whose lines no later `fix` or `revert` landing touched, at any distance:
  the replay's measure of false alarms.
- **Answer key** — a **defect case**'s record of what the review should have
  found: the repairing PR's number and subject (`key-fix:`) and each run of
  the lines it repaired (`key: <path> <start>[-<end>]`), numbered as the
  commit that wrote them has them, and — when the repairing landing's lines
  blame to several PRs — every one of them (`key-also:`).
- **Fixed test set** — the newest third of the replay's defect cases and the
  newest third of its control cases, each kind by merge date, frozen the
  first time `cases` runs; later cases join the tuning set, and only
  `--refreeze` moves it. Nothing is tuned on it.
  - _Avoid_: "holdout" alone (the tuning set is held out of nothing).
- **Mistake** — a landed PR with at least one **post-merge outcome**: a later
  `revert` landing removed lines it introduced or reverted it by sha, a
  `fix` landing inside the **fix window** — 30 days, unless the trace's
  policy file sets `TRACE_FIX_WINDOW_DAYS` to another whole number — removed or rewrote its
  lines, or its factory ticket's QA reads `fail`. A revert has no window
  (ADR-0036, PRD-06 decision Q2).
  - _Avoid_: "bug" (a mistake is a fact about a PR, not a defect report).
- **Settled landing** — a landed PR older than the **fix window**, so that
  whether it is a **mistake** can no longer change except by a revert. Only
  settled landings count toward the 20 an **earned record** needs before its
  review area can earn low risk (operator, 2026-10-31; PRD-09).
  - _Avoid_: "old landing" (the line is the fix window, not an age).
- **Review area** — one record of the lens-slice policy
  (`scripts/lens-slice.config.sh`), named by its lens token. A path belongs
  to every review area whose include pattern matches it and whose exclude
  does not; `sh scripts/lens-slice.sh --areas` says which (ADR-0036).
  - _Avoid_: bare "area", which is a **living spec**'s; "lane".
- **Earned record** — per **review area**, computed on read and stored
  nowhere: its most recent landings, at most 20, how many landed inside the
  fix window, how many carry a **mistake**, how many a mistake the review
  **missed** (any one that no finding rejected at triage named a file of; a
  failed factory QA always), the miss rate over the landings counted, and
  the lens findings on those landings at the area's paths: **held up**
  (accepted at triage, or a mistake against its PR names its file), not
  held up (rejected, or dismissed by a human, with no such mistake),
  unlabelled, the precision (held up over labelled, `n/a` over none) and
  the labels' sources — the kit's own review alone. Where a **verifier**
  reviews too, each area's row is followed by one verifier row per rung:
  its findings by the same labels, its precision, the mistakes it caught,
  the landings it blocked where the kit's review passed, and the kit
  findings it confirmed and disputed, by label. `sh scripts/trace.sh record`
  prints it, one row per review area, for the operator and `/retro`'s
  question 2, and no chain skill reads it. It compares nothing to a
  threshold (ADR-0036); `record --settled`, the **risk rule**'s form, prints
  the same counts over **settled landings**, digits only (ADR-0045).
  - _Avoid_: "score", "trust level" (the record holds counts, never a
    verdict).
- **Earned** — a **review area** whose **earned record**, over its most
  recent 20 **settled landings**, shows all 20, a miss rate below the risk
  policy's `miss-rate-below` and a precision at or above its
  `precision-floor`, with no missed **mistake** on a landing of the area still
  inside the fix window (PRD-09 runtime/R55, ADR-0045). One escape demotes it
  at once.
  - _Avoid_: "trusted", "safe" (earned is a count against two numbers).
- **Unlearned** — any **review area** that is not **earned**, precision `n/a`
  included, and every changed path in no review area, named `none`. Also the
  reserved `Risk:` reason only the **risk rule** writes (ADR-0037).
  - _Avoid_: "risky area" (unlearned says the record cannot vouch, not that
    the area is dangerous).
- **Risk rule** — `scripts/risk.sh`: given a PR's base, head, number and
  ticket, prints the **effective risk**, the planner's, its own, one line per
  review area the diff touches and the **kill switch**'s state, as closed tokens
  only, and records one `risk.judge` event, `agreed` or `disagreed`. Its own
  risk is `high outward` while the Axis-2 verdict at the head counts more
  outward items than are **ruled** `keep` there (a `session` ruling never
  counts), else `high unlearned` when any touched area is **unlearned**, else
  `high unclear` with no Axis-2 verdict at the head, else `low`.
  Every unknown fails closed, toward high. The one route by which a chain
  skill sees anything derived from the trace: `/pr-iterate` reports it, and
  only its lane step acts on it, running the lane policy's landing command on
  a green head the rule calls `low` (ADR-0045, PRD-09; ADR-0047, PRD-10).
  - _Avoid_: "risk score", "risk model" (it is a rule over counts).
- **Effective risk** — the higher of the planner's `Risk:` stamp (`high
  unclear` when there is none) and the **risk rule**'s, `high` above `low`;
  on high it carries the rule's reason when the rule says high, the
  planner's otherwise. The one risk a later lane reads, never recomputes.
  - _Avoid_: "final risk", "overall risk".
- **Kill switch** — the operator's stop on the **risk rule** calling any PR
  low: while it is tripped, a rule's `low` becomes `high unlearned`, the rule
  prints `switch: tripped` and records `data.switch=tripped`. Tripped when the
  risk policy at the base sets `RISK_KILL_SWITCH=tripped`, when that value
  cannot be read there, or when the **trip marker** exists; `on` otherwise.
  Anyone may trip it, since it only makes PRs high; resetting is the
  operator's (ADR-0045, PRD-09 runtime/R65 to R67).
  - _Avoid_: "risk override", "lane switch" (the switch only stops; the lane
    opens by its own name, PRD-10).
- **Trip marker** — the file `risk-switch-tripped` in the clone's git
  directory (`git rev-parse --git-common-dir`), outside version control: one
  act trips the **kill switch** in every worktree of that clone, and no PR
  can delete it. Deleting it is the operator's reset.
  - _Avoid_: "lock file", "flag file".
- **Low-risk lane** — the landing script run with `--lane` by `/pr-iterate`,
  with no operator act, once a PR is green and the **risk rule** printed
  `effective: low` at its head: it makes every refusal the landing script
  makes, then lands that head or **holds** the PR, one PR per run. Closed until
  the **lane policy** names the operator; the **kill switch** stops it at once.
  The one exception to shared invariant §7 (ADR-0047, PRD-10).
  - _Avoid_: "auto-merge", "fast lane" (it lands only what was measured low,
    and holds the rest).
- **Hold** — the **low-risk lane**'s own refusal, after every ordinary refusal
  passed: exit 4, one `lane: held <token>` line, one `merge.land
  outcome=skipped data.via=lane` event. Tokens in checked order: `closed`,
  `drift`, `escape`, `gate-escape` (a **gate escape** on the pull request's
  branch), `path`, `base-red`, `check-table`, `verifier`, `switch`, `risk`.
  A refusal stays exit 2 and silent (ADR-0047, ADR-0067).
  - _Avoid_: "block", "reject"; not a **held ticket** (an acceptance test's
    hold, ADR-0046).
- **Escape** — a **post-merge outcome** against a PR the **low-risk lane**
  landed: a mistake the lane let through. Handled once: a **notice**, and a
  revert PR (or a fix ticket where the revert conflicts) where nothing has
  undone it yet. Its area's demotion is the **risk rule**'s, read from the
  **earned record**, not a state the lane keeps (ADR-0047, PRD-10).
  - _Avoid_: "incident", "regression" (an escape is defined by the outcome
    record, not by severity).
- **Notice** — one forge issue assigned to the **lane policy**'s operator per
  **escape**, and one per failed post-merge workflow after a lane landing,
  carrying only closed tokens, PR and ticket numbers, review area names and a
  run id (ADR-0047, PRD-10).
  - _Avoid_: "alert", "ping".
- **Subject** — what an event is about, written `<type>:<reference>`:
  `prd:#12`, `ticket:#34`, `pr:#56`, `branch:feat/x`, `session:<id>`,
  `run:<id>`, `worktree:<slug>`. The type set is open; the shape is not, so a
  PRD, a ticket, a PR and a session all join on one column, and `show`
  matches one exactly — `ticket:#3` never finds `ticket:#34`. Which types
  are numbered is the project's policy (`TRACE_NUMBERED_TYPES`, empty as
  shipped; the kit's own is `ticket pr prd`): a numbered type is spelled one
  way, `<type>:#<digits>` with no leading zero, as in `ticket:#<digits>` — any
  other spelling is refused at emit, and an old one already in the trace is
  only an advisory. A numbered type the policy pairs with a factory prefix
  (`TRACE_FACTORY_IDS`, empty as shipped; the kit's own is `ticket=T prd=PRD`)
  takes a second spelling, the **factory-id subject** `<type>:<PREFIX>-<digits>`
  with a canonical factory id: `ticket:T-07`, `prd:PRD-15` (ADR-0040). An event
  may name secondary subjects under `related`.
  - _Avoid_: "target", "ref" alone.
- **Ticket handle** — what the chain names a ticket by: an issue number,
  written `#<N>`, or a canonical factory id, `T-07`. One ticket has one
  handle: a ticket mirrored as an issue is named by its number, any other
  factory ticket by its id (PRD-15).
  - _Avoid_: "ticket ref", "ticket key".
- **Canonical factory id** — a factory item's id as the factory writes it in
  the item's `id:` field: its prefix, a hyphen, then 2 to 6 digits with a
  leading zero only in the two-digit form — `T-07`, `T-101`, `PRD-15`; never
  `T-7`, `T-007` or `t-07`. Checked by shape alone, and the one spelling the
  chain writes, so a one-digit id is padded before it is written.
  - _Avoid_: "factory number", "short id".
- **Run** — one invocation of a skill, with an id the trace hands out at
  `begin` and closes at `end`; every event emitted in between carries it, a
  nested skill carries the outer as `parent`, and a dispatched worker gets
  its own with the dispatching run as parent. The open runs of one working
  tree are a **run stack** under the trace directory, written only by `begin`
  and `end`, and read for a caller in another checkout by `stack <dir>`. A subagent spawned inside a run is handed it on its spawn prompt's first line, `Trace-Run: <run id> [<parent run id>]`, which the agent harness's hooks read back from its transcript (#474). A run is readable by its own id: `show run:<id>` matches the `run`
  field as well as the subject, and shows a nested or dispatched run's
  `run.start`/`run.end` pair under the id of the run that opened it.
  - _Avoid_: "session" for this — a session is the agent harness's, and holds
    many runs.
- **Open-run registry** — the live view of every run that has begun and not
  ended, keyed by run id, whoever opened it: a run on a stack, or a
  **detached run** minted for a dispatched worker or a cascade. A run handed
  to a subagent on a `Trace-Run:` line is the spawner's own, already there.
  An entry names the run's parent, session, checkout and start, and reads
  `live`, **stale** or `unknown`. The event log stays the durable record;
  the registry answers only "what is running now". Ref: PRD #742.
  - _Avoid_: "run list", "run table" (one name per concept); "current run"
    for an entry — the current run is the one identity an emit would stamp.
- **Detached run** — a run `begin --detached` mints and registers on no run
  stack, for a dispatched worker or a cascade: its owner holds the id and
  closes it with `end <run>` from any checkout. Its registry state is judged
  by the process that asked for it. Ref: ADR-0026.
  - _Avoid_: "background run" — nothing about it runs in the background.
- **Stale** — the registry state of an open run nothing vouches for any
  more: a stack run that is on no run stack, or a detached run whose process
  is gone from this host. A report, never a verdict and never closed — only
  `end` removes an entry. Ref: ADR-0026 clause 4.
  - _Avoid_: "dead" for an entry — the run may still be open.
- **Blob** — a payload too large or too shaped for one event line — a prompt,
  a tool result, spike evidence — stored once under the trace directory by
  content hash and referenced from the event: `--blob <file>` (or `-` for
  standard input) stores it under `blobs/`, named by git's own hash of its
  content, and the event carries that hash and the byte count. Identical
  content is stored once. `sh scripts/trace.sh blob <file>` (or `-`) stores
  one the same way WITHOUT an event and prints `<hash> <bytes>`, for a caller
  that names several blobs from one event's `data`.
  - _Avoid_: "attachment".
  - _Avoid_: "quota" — a quota is a share allotted for a period; a budget
    here is a ceiling on one tree, derived fresh per dispatch. "Limit" and
    "cap" stay ordinary words for the host facts a budget is derived *from*
    (the slice's `TasksMax`, the per-user process limit); only the derived
    pair is the budget.
- **Price table** — the policy variables that turn an event's raw token counts
  into money: one `TRACE_PRICE_<MODEL>` per model, four prices in USD per
  million tokens for input, output, cache write and cache read, with the model
  id folded to a variable token the way a task domain is. It is read when the
  trace is read and never when an event is written (ADR-0008 clause 6), so
  editing it re-prices the whole past; an export stamps `priced_at` and
  `price_src` to say which table answered. A model the table does not name
  reads **unpriced** — never 0 — wherever a cost would go, and a summary whose
  window misses too much usage reads **unknown** (`TRACE_USAGE_MISSING_PCT`).
  The kit ships no
  price, for the reason it ships no model id. The table carries its own date —
  a `Last checked: <YYYY-MM-DD>` line in the policy file — and its own
  **staleness window**, `TRACE_PRICES_STALE_DAYS`, empty in the shipped file
  and 30 in the kit's twin: past it every priced read prints one advisory on
  stderr and nothing else changes. Refreshing it is the kit-only
  `scripts/trace-prices.kit.sh` — two machine-readable sources, and a refusal
  to write when they differ by more than the **disagreement threshold**
  (`TRACE_PRICES_DISAGREE_PCT`), the vendors' own pages being the tie-breaker.
  - _Avoid_: "rate card", "billing" — the kit charges nothing and talks to no
    vendor; "estimate" — the arithmetic is exact, it is the price that can be
    stale.
- **Broker** — the host-side layer that performs actions on a forge on a
  dispatched worker's behalf, under a policy: `scripts/forge-broker.kit.sh`,
  with its allow-list in `scripts/forge-broker.kit.config.sh`, both kit-only.
  The worker runs offline and read-only and prints its findings in the machine
  contract; the coordinating session hands that report and the PR number to
  the broker, which validates the report against the contract and the diff,
  refuses anything not on the allow-list, and performs exactly the operations
  the policy names — in this release one review with event COMMENT and one
  top-level comment. Nothing in the report can choose the operation, the
  target PR or the event. Distinct from a **gate** (a check on the tree) and a
  **guard** (a check on a diff): a broker *acts*, and what it may do is a list
  with a suite. Ref: ADR-0009, PRD #261.
  - _Avoid_: "proxy" (a proxy forwards what it is given; the broker refuses
    most of it), "relay" (the operator pasting a review by hand — the thing
    the broker replaces), "poster".
- **Idempotency key** — what an outward action (a review or comment posted, a
  push, a PR opened, a merge) carries so a retry can tell it was already
  taken: the run id and the step, `<run>:<step>`, as `<run>:review-post`. The
  tool looks the key up at the forge before it acts and reuses what it finds;
  a lookup the forge does not answer is the outcome `unknown-outcome`, and
  nothing is done. The broker writes it in the hidden marker of each body, and
  `/implement` in the one that opens a pull request's; a skill looks up its own
  push or opening with `agentic-sdlc lookup`, and the landing script writes it on
  the first line of its merge commit's body (ADR-0068). One spelling,
  `src/idempotency.rs`. Ref: PRD-21, `docs/specs/reliability.md`.
  - _Avoid_: "marker" for the key — the marker is the HTML comment that holds
    it, beside the report's content hash.
- **Verifier** — a reviewer-tier spawn in the `cross-provider` domain that
  reviews one PR head beside the kit's own `/review-pr`, with the review
  worker's contract. Its model is resolved by a walk: a model of another
  **provider** than the diff's author first, else one of the author's provider
  and another family, else none (`unavailable`). It also judges each `pass`
  row of the PR's check table and each finding the kit's review raised. It is
  advisory: its verdict, the trace kind `verify.verdict`, is never the review
  a landing requires, and its verdict on a finding, `finding.verify`, is never
  a triage, so it labels nothing. Its own findings carry a `V-` id (`V-H-1`).
  Its one gating use is PRD-10's low-risk lane. Ref: ADR-0044, PRD-13.
  - _Avoid_: "second reviewer" or "co-signer" (it signs nothing), and
    "cross-check".
- **Retro** — the retrospective: `/retro`, the one sanctioned reader of the
  trace beside the operator and a diagnosis (ADR-0008 clause 7). Over a
  window — by default since its own last run end — it answers eight fixed
  questions (tier calibration, review signal per sub-agent, recurring
  failures, diagnosis calibration, spend, chain health, aim calibration,
  stamp calibration — per decision field and per skill, every row carrying
  its oracle clause),
  writes its report and CSV export into the **retro folder**, and routes
  every finding to `/to-tickets` as a candidate; it never fixes and never
  edits a skill. A recurring failure becomes a rule with a failing check
  (shared invariant §11). Ref: PRD #237; the eighth question is PRD #273's.
  - _Avoid_: "post-mortem" (a retro is per wave and has no incident);
    "lessons file" (the thing §11 forbids it from writing).
- **Loop ticket** — a landed ticket whose stamp carries a `Targets:` line,
  whatever wrote it (a retro candidate, a planner, an efficiency proposal).
  `/retro`'s before-and-after section judges it against noise once its after
  window closes (ADR-0048, PRD-11).
  - _Avoid_: "retro ticket" (its source does not matter), "experiment".
- **Repeat** — one third of a side of a loop ticket's landing: the window
  before it and the equal window after are each split into three equal
  consecutive repeats, and a repeat's rate is the query's matches per landed
  PR in it. Fewer than 3 landed PRs in any repeat reads `inconclusive`
  (ADR-0048).
  - _Avoid_: "run" (a run is a trace run), "sample", "trial".
- **Pooled SD** — `sqrt((s_b² + s_a²) / 2)`, each `s` the sample standard
  deviation (divisor 2) of one side's three repeat rates. A loop ticket's row
  reads `drop` only when the before-mean beats the after-mean by more than
  it, `no drop` when the after-mean is not below the before-mean, `within
  noise` otherwise (ADR-0048).
  - _Avoid_: "variance", "error bar".
- **Loop closed** — a loop ticket whose row read `drop`: `/retro` records one
  `note outcome=closed` naming it, marked `data.question=before-after`, and
  never a second (ADR-0048).
  - _Avoid_: "fix verified", "done" (a closed loop says the count dropped
    beyond noise, nothing more).
- **Priced tokens** — per landed ticket, the cost the trace's priced export
  gives, per model, for the token-bearing events of the runs its
  `/implement` opened and the runs beneath them. Reported as a median per
  wave, beside the counts, never folded into a score (ADR-0048, PRD-11).
  - _Avoid_: "spend" alone (question 5's per-tier reading), "token count"
    (it is priced).
- **Agent wall-clock** — per landed ticket, its `/implement` run's
  `run.start` to its `run.end`, at the open, reviewed PR, never to the
  `merge.land`: the human's time after the PR opens is not the change's.
  Reported as a median per wave (ADR-0048, PRD-11).
  - _Avoid_: "lead time" (the flow section's, to the landing), "cycle time".
- **Retro folder** — `.retro/<YYYY>/<MM>/` at the root checkout, where
  `/retro` writes `retro-<YYYYMMDDTHHMMSSZ>.md` and the `.csv` it pivoted,
  the root resolved through git's common directory exactly as the trace
  directory is, so a retro run from a worktree lands at the root and survives
  the worktree's pruning. Gitignored beside `.trace/`: a report quotes the
  trace, so it is local for the same reason. Ref: ticket #349, PRD #237.
  - _Avoid_: "the temp report", "the tmp file" (where it went before #349
    and was lost with the next sweep); "the retro log" (the trace is the log;
    the folder holds readings of it).
- **Dispatch scratch** — the directory `scripts/agent-dispatch.sh` stages a
  worker's prompt in: `agent-dispatch.XXXXXX` under `$TMPDIR` (else `/tmp`),
  removed by the dispatcher's own trap — and, when a dispatch dies before
  reaching it, by a later dispatch's sweep. Recognisable by name alone, which
  is what the sweep and `/housekeeping` item 5 act on. Ref: ADR-0005 (the
  dispatcher's home); #210.
  - _Avoid_: "temp dir", "the tmp directory" — the name is the point; a
    directory that is only a temp dir cannot be told from anyone else's.
- **Sweep age** — how old dispatch scratch must be before the next dispatch
  removes it on entry: `AGENT_DISPATCH_SWEEP_DAYS` in the policy file, whole
  days, kit default one. It exceeds any `--timeout` a dispatch runs under, and
  the dispatcher refuses a `--timeout` that reaches it, so scratch past the
  sweep age was never a dispatch still running *under `--timeout`*. An untimed
  dispatch has no such bound: one that outlives the sweep age has its scratch
  removed under it by the next dispatch, which is survivable — the worker took
  its prompt at exec, and the trap's removal of a directory already gone is a
  no-op. On the scope rung the wrapper's verdict, written there after the
  worker exits, is then lost: the dispatch says so and passes the worker's own
  status through; it never runs the worker again. Ref: #210, #208.
  - _Avoid_: "TTL", "expiry" — the scratch does not expire; it is evidence of
    a dispatch that died, kept long enough to be sure of that.
- **Tracer bullet** — a ticket that is a thin end-to-end slice: something
  demoable, not a horizontal layer. In this repo a tracer bullet is typically a
  rule, the check that enforces it, and the suite that drives that check red
  before green. Ref: shared invariant §2.
  - _Avoid_: "MVP", "spike" — a spike is `/prototype` output and is thrown away;
    a tracer bullet is kept and built on.
- **Worktree** — a checkout under `worktree/<slug>` on branch `<type>/<slug>`,
  where all in-progress work happens. The root checkout is never edited
  directly. `worktree/` is untracked, and fixtures strip nested worktrees before
  copying the tree, because "Use this template" never hands anyone one.
  - _Avoid_: "branch" as a synonym — the branch is the ref, the worktree is the
    directory, and this repo cares about both separately.
- **Suite** — one executable script under `tests/`. `tests/lib.sh` is the shared
  test harness and is not a suite. "The suite" (singular, unqualified) means all of
  them. A suite runs inside the budget from the line that sources the test harness.
- **Diagram language** — mermaid, in a fenced block, wherever a shipped
  markdown document needs a picture; the forge renders it, and craft rule §10
  forbids the alternative. Each block carries an accessible title and
  description. HTML reports draw inline SVG instead. Ref: the architecture
  skill's presenting contract.
  - _Avoid_: "ASCII diagram", "box drawing" — the thing §10 bans.
- **Scenario** — in a PRD, a numbered walkthrough of the finished system in use:
  actor, action, what they see, with concrete names. `/to-prd` writes one per
  major story; `/to-tickets` reads them as the first list of tracer bullets.
  - _Avoid_: the Gherkin sense — a feature file's `Scenario:` is executable
    spec, held by the guards; say "feature file" for that.
- **Requirement** — in a PRD or a living spec, one observable behavior a test
  can fail, written in EARS-lite (`The <system> SHALL …`, `WHEN …`, `WHILE …`,
  `IF … THEN …`, `WHERE …`) and carrying a **requirement id**: `R<n>` within its
  PRD or living spec, `<area>/R<n>` when cited from outside a living spec. A
  ticket's `Covers:` line names the ids it delivers — or `none (prefactor)`,
  `none (open-issue)` or `none (release)` for the three kinds that deliver
  none — and the **coverage check** (`scripts/coverage.sh`, run by
  `/to-tickets` before its quiz) names every requirement no ticket covers and
  every **orphan**, a ticket that covers nothing unexempt. Ref: ADR-0012.
  - _Avoid_: "acceptance criterion" for the PRD's lines — a ticket's acceptance
    criteria restate the requirements it covers; the requirement is the source.
- **Living spec** — `docs/specs/<area>.md`: an area's current requirements,
  each id stable for the file's life and never reused. A PRD changes it by
  **deltas** (`### ADDED`, `### MODIFIED`, `### REMOVED`), each line spelled
  `<area>/R<n>.`, merged by the PR that delivers them, and the docs gate fails
  a requirement no test names. A removed requirement leaves a **tombstone**,
  `~~R<n>.~~ Removed by #<PRD>: <why>` — no requirement line, so no test names
  it, and kept so the id is never reused. Bootstrap lays a starter README in
  `docs/specs/` that holds no requirement. The kit keeps one of its own,
  `docs/specs/process.md` for the Process context, cited by its suites as
  `process/R<n>` and stripped by bootstrap. Ref: ADR-0012, #556.
  - _Avoid_: "the spec" on its own — the PRD, a ticket and a living spec are all
    specs; say which.
- **Open issue** — a PRD question the conversation left unresolved, written as
  problem / options / next step. One whose answer would shape tickets is the
  **open-issue gate**: `/to-tickets` writes its resolution as the first ticket
  and every ticket it shapes is blocked by it. Resolved, it moves into the
  PRD's decisions or a decision record.
  - _Avoid_: "TBD", "TODO" — an open issue has a next step, a TODO has none.
- **Demo** — a suite whose output is meant to be *read*: `tests/kit-demo.sh`,
  `tests/docs-demo.sh`. They build a throwaway project and walk it through every
  failure mode the kit claims to catch, red and green.
- **Strategic** — Ousterhout's sense, only: design as a continuous investment,
  judged by the complexity it removes (dependencies plus obscurity). The
  design brief is one strategic act; `/housekeeping`'s red-flag scan is
  its periodic re-question. Ref: ADR-0002.
  - _Avoid_: "strategic design" (Evans's phrase — say context map);
    "strategic vs tactical" for the human/agent split (that is the tier and
    the autonomy label).
- **Design brief** — the recorded output of one `/design-brief` run: the
  three anchors in the engineering article, the glossary's context map, and
  one decision record. Made after a human yes, never before. Ref: ADR-0002.
  - _Avoid_: "architecture doc" — a brief is three anchors and a record, not
    a document that grows.
- **Context map** — the glossary section where every edge between contexts is
  declared from both sides, one relationship per edge named identically on
  both lines. Two declarations of one edge that disagree are the finding.
  Ref: PRD #107; the section below is the kit's own.
  - _Avoid_: "strategic design" — banned below; "context diagram" — a picture
    of the map is not the map.
- **Subdomain classification** — the design brief's split of a system's
  subdomains into core (where the product wins), supporting (needed, not
  differentiating) and generic (buy or copy). It decides where the design
  investment goes, and the brief's decision record carries it. Ref: PRD #107.
  - _Avoid_: "strategic design" — same reason.
- **Factory project** — a repository that plans in the software factory: its
  git top level holds the factory's project manifest, `.factory/project.yaml`.
  The manifest's presence is the whole test — read and nothing more, so a
  stray `.factory/` folder without it is no factory project, and nothing above
  the git top level counts. Ref: PRD-12 (factory item), process/R128.
  - _Avoid_: "factory repo", "factory-enabled" — one name, one test.
- **Factory ticket** — a ticket the software factory holds as an item in a
  factory project, named by its id, `T-` and digits (a temporary `T-~<hex>`
  id, before `factory renumber`, is not yet one the kit reads). The kit never
  opens its file: the stamp reader reads its stamp through the factory's own
  reader, `factory stamp`, and checks what that prints as it checks an issue
  body. Ref: PRD-12 (factory item), process/R128 to R134.
  - _Avoid_: "factory item" for a ticket alone — an item is any of the
    factory's records, a discovery or a PRD among them.
- **Factory skill** — the software factory's own planning skill for an item:
  `factory-prd` for a PRD, `factory-tickets` for tickets. It is present when
  its `SKILL.md` exists under the user's `~/.claude/skills/<name>/`, where
  `factory install-skill` writes it, or the project's own
  `.claude/skills/<name>/` — no other path counts. Ref: PRD-12 (factory item),
  process/R225, ADR-0042.
  - _Avoid_: "factory plugin" — it is a skill a harness discovers by directory.
- **Deferral** — a planning skill's first step in a factory project whose
  factory skill is present: one hand-off naming that factory skill, nothing
  published to the forge, no trace event, and the run ends. Decided from the
  manifest's and the skill's presence alone, never by running `factory`; only
  the operator's own message in the session lifts it. Ref: PRD-12 (factory
  item), process/R120 to R126, ADR-0042.
  - _Avoid_: "redirect" — the kit writes nothing to the factory; it stops.

---

## Context map

The kit's three sections are its contexts, and the edges between them are
declared here from both sides, in the shape the consumer template teaches.
The map is a chain with a shared kernel closing it, not a cycle of
conformists: `VERSION` is the one file two contexts own together.

### Distribution

- **Distribution → Enforcement**: conformist — upstream; the shared layer's
  manifest and the rule ids are read by the gate exactly as spelled here.
- **Distribution → Process**: shared kernel — co-owner; `VERSION` is the
  kernel — the manifest half is Distribution's, the history note is
  Process's, and only a release action changes either.

### Enforcement

- **Enforcement → Distribution**: conformist — downstream; the gate reads the
  manifest and the rule ids as given and never defines a shared file.
- **Enforcement → Process**: conformist — upstream; the verdicts (green, red,
  advisory) are the words the chain moves on, and a push lands only on green.

### Process

- **Process → Enforcement**: conformist — downstream; the chain never
  redefines what green means.
- **Process → Distribution**: shared kernel — co-owner; the release action
  (bump, note, tag) writes the kernel's note half and ships the manifest
  half unchanged.

---

## Words this project does not use

<!--
The other half of a ubiquitous language, and the half that is usually missing:
the terms that are ambiguous here and are therefore banned. Each line names the
banned word and the word to use instead.
-->

- **install** — ambiguous here (nothing is installed; the kit is copied and
  stamped). Use **bootstrap** for the one-shot run, or **stamp** / **copy** for
  what it does to an individual file. Except: **the dependency sense** —
  `dependency install`, `npm install`, `unpinned installs`, `install error`,
  `installed extension`, `skill is not installed` (the factory's hand-off words, ADR-0042).
- **config** — ambiguous on its own between a **policy file** (the consumer's
  to edit) and shared-layer mechanism. Use **policy file** or **shared-layer
  mechanism**, or qualify it. The unabbreviated **configuration**, in its
  general sense — a system's settings, an interface's required
  configuration — is not this entry's concern and is not banned. Except:
  **a qualified use** — `per-clone config`, `gate config`,
  `test-runner config`, `config schema`, `your config`, `config-as-data`.
- **harness** on its own — ambiguous between the **docs harness**
  (scripts/docs-conformance/, the gate's Node engine) and the **agent harness**
  (the agent CLI a tier's model runs in). Say which.
  The ORDINARY SENSE — a rig you build to exercise code, as the diagnose skill
  builds one to reproduce a bug — is not this entry's concern and is not
  banned, but the check cannot read that sentence: it carves out only the code
  spans in the Except clause below, so the phrases carrying that sense are
  listed there with the rest. A new phrasing needs a new span, which is the
  honest cost of banning a word the language also uses.
  Variable names spelled AGENT_HARNESS_SOMETHING need no carve-out: underscore
  is a word character, so the check never finds a bare word inside one. Do not
  add them to the clause below as documentation — every span there is a carve-out
  phrase, and a span holding a single underscore blanks underscores everywhere,
  which splits those very names apart and reports the fragment.
  Except: **a qualified use** — `docs harness`, `agent harness`,
  `agent-harness`, `test harness`, `throwaway harness`, `bisection harness`,
  `timing harness`.
- **the framework** as a file set — ambiguous between the **kit** (the repo) and
  the **shared layer** (the copied files). Say which.
- **strategic design** — ambiguous between Evans's name for context mapping
  and Ousterhout's "strategic" (design as continuous investment), which is
  the sense the kit's design brief reserves the word for. Use **context map**
  and **subdomain classification**.
