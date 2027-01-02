# Port

The kit's living spec for the **port** area: moving every sh tool the kit
ships into the `agentic-sdlc` program, one tool at a time, each behind its
existing suite run unchanged, while every caller keeps its command line.
ADR-0050 is the decision the program stands on; the file's format is the
starter a consumer gets, `templates/docs/specs/README.md`.

Seeded by T-113 from PRD-18's Requirements (factory item, D-05), keeping its
numbers R1 to R10; each requirement joins this file with the ticket that
delivers it. Outside this file a requirement is cited as `port/R<n>`, and the
docs gate fails one that no suite under `tests/` names. The kit's own:
bootstrap strips it, so no consumer inherits a spec whose tests it does not
have.

## The rulings every port ticket follows

The operator ruled on T-113's decision brief (operator, 2026-12-15); the port
inventory's header, `scripts/port-inventory.kit.txt`, records them too.

1. **Libraries port with their last sh sourcer.** The guards library with the
   lens slicer (wave 4), the budget library with the agent dispatcher (wave
   4), the tier resolver with its kit wrapper after both dispatchers (wave 4),
   the adapter's hook library with the adapter's hooks (wave 5), the
   requirement library with the docs gate (wave 5), the manifest library with
   bootstrap (wave 5). `scripts/behavior-delta.sh` moves to wave 1.
2. **A library's port is a function forward.** It stays a sourceable sh file
   and each function is one line calling the program, so the suites that
   source it pass unchanged (port/R1).
3. **The requirement library keeps its patterns as sh data.** The docs
   harness's fixture tests hold them byte for byte; only its functions port.
   A ported library may keep one-line assignments that run no command.
4. **Everything is listed.** The inventory names every file git lists that is
   `*.sh` or under `.githooks/`, minus `tests/`, `worktree/`, policy files
   (`*.config.sh`, `*.example`) and templates (`*.template.sh`). The kit-only
   tools no earlier wave names are wave 6, the node-ts adapter's mutation
   scripts wave 5, `scripts/behavior-delta.sh` and
   `scripts/tdd-pairing-guard-ci.sh` wave 1, and `install.sh` is `keep`: it
   installs the program, so it cannot forward to it.
5. **The forward is one guarded exec line.** After the shebang, comments and
   blanks, one line: with no `agentic-sdlc` on PATH it prints
   `x <stem>: the agentic-sdlc program is not installed — install it with the
   kit's install.sh (UPDATING.md)` on stderr and exits 127; otherwise it runs
   `AGENTIC_SDLC_SCRIPT=$0 exec agentic-sdlc <subcommand> "$@"`. `<stem>` is
   the file name minus `.sh`, and `<subcommand>` is `<stem>` with its dots
   turned into hyphens. A library's function forward is
   `<fn>() { <the same guard, with return 127>; agentic-sdlc <subcommand> <fn> "$@"; }`.

The operator ruled on T-114's decision brief (operator, 2026-12-15):

6. **The parser is one subcommand.** `agentic-sdlc policy-values <file|->`
   prints each name the file assigns, in the order first assigned, as
   `NAME=value` and one NUL byte; `-` is standard input. Every ported tool
   reads its policy file through the same parser.
7. **Only the file's own names expand.** `$NAME` and `${NAME}` of a name the
   same file assigned earlier expand, outside single quotes; every other
   expansion there — an environment name, `${X:-…}`, `$(…)`, a backtick,
   arithmetic, a leading `~` — fails closed.
8. **A refused line is one line and exit 78.** On stderr,
   `x <file>:<line>: not a comment, a blank or an assignment — a policy file
   is read, never run`, nothing on stdout, exit 78 (EX_CONFIG), whichever
   tool reads the file: 3 already means something else to several tools.
9. **The trace writer's forward says the ruled line.** Its install line is
   ruling 5's for the stem `trace`, exit 127, carried as a shared-layer move
   in a fragment with no bump; the rest of `scripts/trace.sh` stays sh until
   wave 2.
10. **The trace's forward keeps its tables** (operator, 2026-12-27, T-119).
    `scripts/trace.sh` is its data tables — one literal assignment each, which
    runs nothing — then one forward line, and no function; the program reads
    the tables from the file that forwarded to it. The inventory's forward rule
    takes that shape for this one file. The forward line opens with one
    carve-out: `begin` or `emit` on a trace nobody configured stays the silent
    no-op it was, exit 0, even with no program on PATH; every other call with
    no program prints the install line and exits 127. The "only emit calls the
    program" half of T-112's suite is retired with it.
11. **The budget library stays sh past the dispatcher's port** (T-125's
    reading, not an operator ruling; its approved test requires it). Ruling 1
    sent it with the agent dispatcher as its last sh sourcer, and the
    dispatcher was not: the test harness, `tests/lib.sh`, sources
    `scripts/budget.lib.sh` for every suite, with or without a program on
    PATH. So the file keeps its sh body, listed `4 sh`, while the program carries
    the dispatcher's budget itself and runs with no library beside it. Until
    the harness has another way to confine a suite, the rule has two homes:
    `tests/budget-parity.test.sh` holds today's library and the program to the
    same derivation and the same verdicts.
12. **The tier resolver is asked, never read in** (T-124's reading, not an
    operator ruling; its approved test requires it). The skill dispatcher
    sourced `scripts/agents.lib.sh` for its tier names. The resolver stays sh,
    so the program runs it and reads the names off its usage line, `tier is
    one of:`; a resolver that prints none stops the dispatch, exit 2. The
    verifier's role, once a heredoc in the dispatcher's sh body, is
    `src/skill_dispatch/verifier-role.txt`, which the program carries and
    `scripts/replay.kit.sh` reads, so both stage one text.
    Two things the port does and the sh tool did not, kept on
    purpose: a `/review-pr` worker dispatched on the contract is
    handed none of the forge's four token variables, as the verifier already
    was not, and a HUP, INT or TERM is passed on to the worker, its scratch
    removed. `tests/skill-dispatch-edges.test.sh` holds both.
13. **The landing script's port changes two existing suites** (operator,
    2027-01-01, T-121). Asked "Do you accept the edits to tests/land.test.sh
    and tests/risk.test.sh, so that I can land #1167?", the operator answered
    to land it. The edits go past what T-121's approved test excuses: checks
    that read the script's sh text now read the program's modules, and lane
    `drift` and hold cases were added. The acceptance covers the two files'
    edits as they stood at fe9061bf311a28867cb1b64d161f1a56d9200c70 and
    nothing more; port/R1 binds every other port as written.
14. **The trace hooks' port changes two existing suites** (operator,
    2027-01-01, T-128). Asked "Do you accept removing the five outdated lines
    from tests/port-hooks.test.sh and keeping the changes to five checks in
    tests/trace-hooks.test.sh, so that I can land #1193?", the operator
    answered "yes". The five lines said that a hook still sources the hook
    library, and none does. The five checks read a hook's sh source, which no
    forward can pass. The acceptance covers the removal of those five lines,
    and the edits to tests/trace-hooks.test.sh as they stood at
    f41c95eb5629c44653e649d8a65d032b63bc81b7, and nothing more; port/R1 binds
    every other port as written.

15. **The tier resolver's file is both run and sourced** (T-126's reading, not
    an operator ruling; the acceptance test the operator approved on
    2027-01-01 requires a file that is both). Its last line is ruling 5's
    forward behind the test of whether the file was sourced, and sourced it
    defines three functions, `resolve_tier`, `agents_tier_names` and
    `agents_split_harness`, each one line calling the program. They differ
    from ruling 2's shape where a child process falls short of a sourced
    function: each passes on the command line what a caller may have set
    without exporting, keeps in `_agents_said` which warnings were said, so
    one is said once a process, and sets `_ah_harness` and `_ah_model` itself.
    `AGENTIC_SDLC_SCRIPT` passed empty names a function call; unset, the
    program refuses, exit 2. The inventory holds that shape: one call of the
    program a function, and otherwise only steps that run no command. Nothing
    in the kit sources it: the agent dispatcher takes the tier names from the
    program, which ends ruling 12's "stays sh", and the budget library, still
    sh (ruling 11), finds and sources the tier policy itself, by the
    resolver's order.

One forward is written, not ported: `.githooks/commit-msg`, the commit gate
(PRD-19, T-134), is `rust` from its first landing. Its one line differs from
ruling 5's where a hook must: it refuses a commit on the program's exit 1
alone, and with no program on PATH, or one that cannot run the gate, it says
so and exits 0. The inventory holds that line byte for byte.

A program older than a forward fails loudly on it: an unknown subcommand is its
usage line and exit 2. The trace's `emit` was the one exception (T-239). A
program from before T-119 has an `emit` of its own that reads no policy file,
so it called a configured trace unconfigured and lost the event at exit 0. The
forward line therefore hands it, on a configured trace, a `TRACE_KINDS` that
holds no kind and whose text names the gap and the reinstall. Its `emit`
refuses the line with that text, exit 2; its missing `begin` stays the usage
line; a current program never reads the variable. An unconfigured `emit` stays
the no-op on any program, and the commit gate keeps letting a commit through.

Ruling 10's carve-out writes nothing, and for one call it prints: with no
program on PATH, `begin --detached <skill>` on an unconfigured trace prints a
run id, as the sh trace did and runtime/R9 asks (T-238). The forward line mints
it with `date`, `od` and `tr`, which no other call starts.

The pre-commit hook and the adapter's root guard keep one line above their
ruling 5 forward, the agent-harness marker list: `agent_markers='…'`, a literal
that runs nothing, which `tests/root-guard.test.sh` and `tests/ruling.test.sh`
read there (T-127; the acceptance test the operator approved on 2026-12-31
requires it). The inventory lets a file under `.githooks/` or an adapter's
`hooks/` keep that line and no other. Ruling 5 holds for the three hooks T-127
ports whole: with no program on PATH each exits 127, which git reads as a
refused commit or push, and the agent harness as a hook error that lets the
call through.

The adapter's five trace hooks that only record (session-start, session-end,
subagent-stop, tool-pre and tool-post; T-128) take a forward of their own. The
agent harness reads a hook's exit 2 as a refusal, and 2 is also what an older
program answers a command it does not know, so ruling 5's line would block
every tool call behind a hook whose whole promise is to change nothing. Theirs
opens with ruling 5's guard, runs the program, and passes its status on, save
that a 2 is said on stderr, naming the reinstall, and turned into 1. The
inventory holds it byte for byte for those five names. The spawn guard and the
kill guard keep ruling 5's line: on an older program they refuse.

`hook.lib.sh` stays `5 sh` past those hooks: the root guard, in the program
since T-127, asks it for the root checkout, and existing suites read it. T-253
removes it. The hooks' two Node readers stay beside them, run by the program.
Their three policy values (`TRACE_TOOLS`, `TRACE_AGENT_WAIT_MS`,
`TRACE_BEHIND_WARN`) are read through the parser (R5, R6), so a policy file
that holds a command sets none of them.

Ruling 14 covers five checks of `tests/trace-hooks.test.sh`, and no other
check there changes. Four proved that the check "tracing off spawns no trace
work" can fail, by taking a guard line out of an sh body; they now prove it by
running the same hook with tracing on. The fifth read the spelling of an sh
pattern and is gone with the pattern; the hostile model ids beside it still run
through the hook.

Two more edits under `tests/` are session rulings, not the operator's, and
change no existing check: `tests/port-inventory-edges.test.sh` gains cases for
the recording hooks' forward, and the words beside the library's inventory
check in `tests/port-hooks.test.sh` now name the root guard as its reader.

## Requirements

R1. WHEN a tool is ported, its existing suites SHALL pass with no file under `tests/` changed in the porting diff. [UC1 4]
R2. WHEN a tool is ported, its sh file SHALL become a forward to the program with the same command line, and its sh body SHALL be removed in the same release. [UC1 3, 5]
R3. The forward SHALL pass its arguments and standard input to the program, and SHALL exit with the program's exit status and print its streams unchanged. [UC2 2, 3]
R4. IF the program is not installed, THEN a forward SHALL print one line naming the install command and exit non-zero, doing nothing else. [UC2 2a]
R5. The program SHALL read a policy file's comments, blanks and variable assignments to the values sh sourcing gives them. [UC3 2, 3]
R6. IF a policy file holds any other line, THEN the reading tool SHALL fail closed with one line naming the file and the line number. [UC3 2a]
R7. The kit SHALL keep one inventory listing every sh tool it ships with its wave and its state, `sh` or `rust`. [UC5 2]
R8. IF a tool the inventory lists as `rust` still carries an sh body, or a shipped sh tool is missing from the inventory, THEN the inventory suite SHALL fail naming it. [UC5 2a]
