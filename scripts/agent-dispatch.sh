#!/bin/sh
# agent-dispatch.sh — run a capability tier on the AGENT HARNESS its mapping names.
#
#   sh scripts/agent-dispatch.sh <tier> [domain] --prompt-file <path> [--dry-run]
#   sh scripts/agent-dispatch.sh <tier> [domain] --prompt <text>      [--dry-run]
#
# THE ONE THING THIS ADDS. `scripts/agents.lib.sh` answers which agent harness
# and which model a tier runs on; it deliberately stops there, because where a
# model id goes at spawn time is specific to the agent harness
# (`adapters/claude-code/README.md` is the worked example). That was a complete
# answer while every tier ran in the caller's own session: a skill read the
# model and passed it to its own spawn call.
#
# It stops being complete the moment a tier names a DIFFERENT agent harness,
# because crossing to one means leaving the session, and no in-session spawn
# call can do that. `templates/workflows/ai-review.example.yml` says so in its
# own header: the cross-provider leg "is unreachable from inside the authoring
# harness", which is why the kit's only cross-vendor review runs in CI, where
# the secrets are. This file is that leg, reachable locally. The kit's ADR-0005 records
# the decision and why this script is shared layer.
#
# WHY THIS EXECUTES AND adapters/ DOES NOT. `adapters/README.md` is explicit
# that nothing under it is on an execution path — an adapter is reference prose
# a human reads while wiring the kit up. This is mechanism, so it lives in
# scripts/ beside the resolver it calls.
#
# EXIT STATUS, and why 3 is not a failure:
#   0  dispatched — stdout is the worker's own output
#   3  NOT dispatched, because this tier names no agent harness. stdout is the
#      model id (possibly empty, meaning "inherit"). The caller spawns it
#      itself, exactly as it did before this file existed. This is the DEFAULT
#      for an unconfigured project and it is a working state.
#   2  usage error, unknown tier, or an agent harness with no command template
#  69  NOT dispatched, because the agent harness this tier names is not
#      reachable from here — its command is not on PATH (EX_UNAVAILABLE).
#      Distinct from 2 because it is the OTHER side's failure, not the
#      caller's: stdout is the model id — possibly empty, meaning "inherit",
#      exactly as with 3 — so a caller can spawn it itself rather than report
#      a review that never happened. This script
#      does not take that fallback for you — spawning the author's own model
#      and calling it a review is the failure the tier vocabulary exists to
#      prevent, so the choice stays with the caller, who must say what ran.
#   4  NOT dispatched, because this dispatch would nest past the policy
#      maximum depth. A worker may run this script itself; one whose tier maps
#      back to its own agent harness is a fork bomb with a model in the loop,
#      and this is what stops it. Refused before the tier is resolved or the
#      prompt is read, so nothing spawns. AGENT_DISPATCH_MAX_DEPTH below.
# 124  the worker ran past --timeout and its process tree was killed
#  71  the worker exceeded its budget (the kit's ADR-0006, EX_OSERR — "can't fork"): a
#      task or memory ceiling on its whole process tree was hit. The verdict is
#      a flag the dispatcher writes from the scope's pids.events / memory.events
#      counters, never inferred from the worker's own status. On the weaker
#      rlimit rung a ceiling hit is not observable, so the worker's own status
#      passes through. A worker that both timed out and exceeded its budget
#      exits with whichever fired first; its tree is gone either way.
# 130 / 143 / 129  the DISPATCHER was sent INT / TERM / HUP — wherever it was,
#      after its scratch is removed (and, on the timed path, the worker's tree
#      taken down). Untimed, the signal waits for the worker to finish (#465).
#  78  a line in the tier policy file that is no comment, blank or assignment
# 127  the agentic-sdlc program is not on PATH (THE FORWARD, at the foot)
#   *  the worker's own exit status, passed through untouched
#
# CONFIGURATION lives in scripts/agents.config.sh beside the tier mapping:
#
#   AGENT_HARNESSES='<token> ...'
#   AGENT_HARNESS_<TOKEN>_CMD='<command> {model_flag} < {prompt_file}'
#   AGENT_HARNESS_<TOKEN>_MODEL_FLAG='<the flag> {model}'
#   AGENT_DISPATCH_MAX_DEPTH='<how deep a dispatch may nest>'   empty: 3
#   AGENT_DISPATCH_SWEEP_DAYS='<whole days>'   the sweep age; empty is the default
#   AGENT_DISPATCH_TRACE_PROMPT='1'   keep each worker prompt in the trace as a
#      blob. Empty (the default) keeps prompts out of it; anything but 1 is
#      refused rather than read as off — see WHAT THIS RECORDS below.
#
# THE DEPTH travels the way the other per-dispatch facts do — through the
# worker's environment. AGENT_DISPATCH_DEPTH is this dispatch's own depth,
# unset meaning a top-level dispatch at depth 1; the worker is spawned with it
# set one higher, so a dispatch the worker runs reads its own depth on entry.
# A worker may read it too. A dispatch AT the maximum still runs; one past it
# is exit 4. The ceiling is COOPERATIVE: a worker owns its own environment,
# so `env -u AGENT_DISPATCH_DEPTH` restarts the count at depth 1. It stops an
# accidental loop, not a worker that chooses to nest.
#
# `{model_flag}` expands to the MODEL_FLAG template with `{model}` filled when a
# model is mapped, and to NOTHING when one is not — which is
# `adapters/claude-code/README.md`'s "do not pass an empty string as the model
# parameter; branch on emptiness" rule, made declarative. `{prompt_file}` is the
# assembled prompt.
#
# Everything else in the template is yours — in particular the AUTONOMY FLAGS a
# headless worker needs (approval modes, sandbox settings, tool allowlists) are
# yours to choose, because their blast radius is yours to own. The kit writes
# none of them, for the same reason it names no model: a standing instruction
# about someone else's security posture is worse than none.
#
# THE POLICY FILE IS READ, NEVER RUN, by the program's policy parser: a line
# that is no comment, blank or assignment is exit 78 and nothing is dispatched.
# THE TEMPLATE IS EVAL'D by sh: it is your file, and a command is what it is
# for. It is not a boundary against a hostile config, and it is not one against
# a hostile MODEL ID either — hence the whitelist the program holds every id
# to, which is.
#
# WHAT THIS RECORDS. A spawn is a decision — which tier was asked for, which
# model answered, and how the worker ended — and this file is the only place
# that knows all three at once. So it appends two lines to the decision trace
# (scripts/trace.sh; the kit's ADR-0008 is the record, PRD #237 the design): a `spawn`
# when it crosses, carrying the tier, the task domain, the agent harness, the
# model, the depth and the size of the prompt it assembled, and a `spawn.end`
# at every way out past that point, carrying the outcome — `ok`, `timeout`,
# `budget`, `unreachable`, or `fail` with the exit status recorded beside it. A
# depth refusal is a `spawn` with outcome `refused` and no end: nothing was
# dispatched, so nothing can end. A dry run and the in-session exit 3 emit
# nothing at all, because neither decided anything to record.
#
# The pair's SUBJECT is a run the trace opens FOR THE WORKER — `begin
# --detached`, closed by `end <run>` at every way out past the spawn, so it is
# in the trace's `runs` for as long as the worker works — handed to it in
# TRACE_RUN, with this dispatch's own run in TRACE_PARENT, so a worker inside
# another agent harness emits into a run that joins this trail without knowing
# anything about run stacks. `show run:<id>` prints THE PAIR — it matches the
# subject and related columns, so the worker's own lines, which carry that id in
# their `run` column instead, join it in `export` and `summary` rather than
# there.
#
# The three endings with a word of their own are named by the place that saw
# them. They are spelled this way only for the kit's trace suite, whose text
# scan reads this file; the program's own tests hold the words it emits:
#   _dispatch_exit 69 unreachable
#   _dispatch_exit 71 budget
#   _dispatch_exit 124 timeout
#
# None of it is load-bearing (the kit's ADR-0008 clause 4): a consumer whose shared layer
# has no trace.sh beside this file loses nothing, and a trace that fails is
# loud on stderr and changes no exit status. Whether anything is written at all
# is the trace policy file's business and not this one's; unconfigured, every
# emit writes nothing. The one thing that leaves a pair OPEN is a dispatcher
# that never runs its own way out — a SIGKILL. A signal it can catch does not:
# the way out writes the end, with the signal's own status (128+signal), never
# the worker's — on the untimed path once the worker finishes, since the signal
# waits until then.
#
# WHAT A WORKER MAY NOT DO. Shared invariant §7 puts a human's name on the
# merge, and nothing here changes that: a dispatched worker writes to the
# working tree and says what it did. It does not push and it does not merge.
# That is a property of the prompt and of the flags in your template, not
# something this script can enforce — which is exactly why it is written here.
#
# THE FORWARD (PRD-18, T-125; docs/specs/port.md in the kit, ruling 5): the
# body is the agentic-sdlc program's `agent-dispatch`, the worker budget's
# checks with it, which this file runs with the same arguments and streams. It
# runs scripts/agents.lib.sh and scripts/trace.sh from beside this file, and
# no longer scripts/budget.lib.sh. With no program on PATH it prints one line
# naming the install command and exits 127, dispatching nothing.
command -v agentic-sdlc >/dev/null 2>&1 || { echo "x agent-dispatch: the agentic-sdlc program is not installed — install it with the kit's install.sh (UPDATING.md)" >&2; exit 127; }; AGENTIC_SDLC_SCRIPT=$0 exec agentic-sdlc agent-dispatch "$@"
