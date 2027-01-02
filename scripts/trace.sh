#!/bin/sh
# trace.sh — THE decision trace. One implementation, every caller.
#
#   sh scripts/trace.sh emit kind=<kind> [subject=<type:ref>] [related='<type:ref> …']
#                            [<field>=<value> …] [data.<key>=<value> …]
#                            [--blob <file>|--blob=<file>|-] [--dry-run]
#   sh scripts/trace.sh blob <file>|-
#   sh scripts/trace.sh begin <skill> [subject=<type:ref>] [<field>=<value> …]
#   sh scripts/trace.sh begin --detached <skill> [subject=<type:ref>] [<field>=<value> …]
#   sh scripts/trace.sh end <run> [outcome=<outcome>] [reason=<text>] [<field>=<value> …]
#   sh scripts/trace.sh end --unregistered <run> reason=<text> [<field>=<value> …]
#   sh scripts/trace.sh end --stale <run> reason=<text> [<field>=<value> …]
#   sh scripts/trace.sh show <type:ref> [--since YYYY-MM-DD] [--kind <kind>]
#   sh scripts/trace.sh show --kind <kind> [--since YYYY-MM-DD]
#   sh scripts/trace.sh summary [--by kind|skill|model|session|tier|domain] [--since YYYY-MM-DD]
#   sh scripts/trace.sh export [--since YYYY-MM-DD] [--csv]
#   sh scripts/trace.sh verify [--since YYYY-MM-DD]
#   sh scripts/trace.sh dir
#   sh scripts/trace.sh stack <dir> [session=<id>]
#   sh scripts/trace.sh stack <dir> --all
#   sh scripts/trace.sh current
#   sh scripts/trace.sh id [--check <id>]
#   sh scripts/trace.sh runs [<id>]
#   sh scripts/trace.sh record [--settled]
#
# WHAT IT IS. Every decision the chain makes — a tier stamped, a model resolved,
# a finding raised or rejected, a PR iterated, a merge landed — is one JSON line
# appended to a per-day file under the trace directory. The chain writes it and
# never reads it (shared invariant §4: a reviewer must not see implementation
# history); the operator, a diagnosis and a retrospective read it after the
# fact. The kit's ADR-0008 is the record; PRD #237 the design.
#
# STREAMS AND EXIT CODES. stdout carries the answer and nothing else — `dir`
# prints the resolved directory, `begin` the run id it just opened, `show` the
# matching lines, `summary` its table, `export` its rows, `emit --dry-run` the
# line it would append, `stack` a checkout's open run and the run below it, `current` this
# process's own run and its parent, `id` a fresh run id, `runs` the open runs; a
# successful `emit` and a successful `end` print nothing on stdout — a bare
# `end`, with no <run>, closes nothing: it refuses with exit 2 (#769). Every
# diagnostic is on stderr, prefixed `trace:`.
# Exit 0 is done,
# INCLUDING the unconfigured no-op; exit 2 is a usage error, an unknown kind,
# an outcome its kind does not declare, a data value its kind's shape refuses
# (TRACE_SHAPES) or a data key a row requires and the line lacks, a malformed
# subject, value or price, or a policy file named
# explicitly and missing; exit 1 is `verify`'s
# verdict, and an `export` that refuses because verify fails carries that
# same verdict out. `begin` and `end` add two exits
# of their own to the 2 — closing a run that is not open, and a run stack that
# cannot be named or read. Both are CALLER errors, the thing the caller asked
# for did not happen, which the kit's ADR-0008 clause 4 (as amended) keeps apart from a
# trace error: an `emit` never fails a caller this way. `stack` refuses with
# the same 2 and for the same reasons — a stack that cannot be named or read —
# and for one more, a directory that is no checkout of this repository.
#   And exit 3 is A TRACE THIS READER CANNOT JUDGE — a SCHEMA naming a version
# this script does not read. Neither of the two above: nothing failed and the
# call was well formed, there is simply no verdict to give. It is the docs
# gate's "could not run" by meaning and not by number, because 2 here is the
# caller's own error and the two ask opposite things — fix your command, versus
# update the shared layer and change nothing about the call. `verify` exits 3
# and judges no line; `export` refuses with 3 and prints nothing; `summary`
# still exits 0 and says so in its first line (the kit's ADR-0008 clause 4, as amended
# 2026-09-28 for #271).
#
# THE WRITER IS THE PROGRAM. `emit` forwards its arguments, unchanged, to
# `agentic-sdlc trace emit` (PRD-17, the kit's ADR-0056), which writes the
# line this file's header describes; `begin`,
# `end` and `outcomes` write theirs through that same forward, and every other
# subcommand stays here. With no program on PATH, a configured emit prints one
# line naming the install command and exits 127, writing nothing; an
# unconfigured one needs no program. The tables below are the writer's too:
# `emit` hands them to the program, so the lines this checkout writes and the
# lines its readers judge are held to one table.
#
# UNCONFIGURED IS A WORKING STATE. The policy file scripts/trace.config.sh ships
# with TRACE_DIR empty, and an empty TRACE_DIR means every emit exits 0 having
# written nothing, after one note on stderr (TRACE_QUIET=1 silences it — hooks
# set that). This is the arrangement the guards and the tiers have: mechanism
# is shared, the decision to trace is the consumer's, and the kit's own answer
# lives in a never-shipped twin reached through the TRACE_CONFIG seam.
#
# POLICY DISCOVERY, first hit wins — anchored on where THIS FILE lives, never
# on the caller's cwd, for the reason scripts/agents.lib.sh gives: a policy
# file is sourced, which is to say executed, and standing in a foreign clone
# must never run its code as you.
#   1. $TRACE_CONFIG            — explicit; set and missing is exit 2.
#   2. <this file's repo root>/scripts/trace.config.sh
#   3. <this file's directory>/trace.config.sh
# An environment TRACE_DIR beats the file's: that is how a suite points the
# script at scratch, and how an operator keeps the trace outside the tree.
#
# WHERE THE DIRECTORY IS. A relative TRACE_DIR resolves against the ROOT
# CHECKOUT, found through git's common directory — the same derivation
# scripts/worktree-cleanup.sh uses — so an emit from inside a linked worktree
# lands beside the root's .git, and pruning the worktree loses nothing. An
# absolute value is taken as given. Outside any repository a relative value
# resolves against this file's parent directory.
#
# THE LINE. Fields in a fixed order, absent optionals omitted, no nulls:
#   v ts id kind · skill subject related session run parent · tier domain
#   harness model · outcome reason · tok_in tok_out tok_cache_w tok_cache_r ·
#   blob · data
# `kind` is a CLOSED vocabulary (an unknown one is exit 2, like an unknown
# tier), and so is each kind's `outcome` (TRACE_OUTCOMES below); `data.*`
# keys are OPEN (like task domains), string values only, except the shapes
# the kind table declares (TRACE_SHAPES below), which hold a present key, and
# a key a row requires of a line its condition matches. A subject is
# `<type>:<reference>` — lowercase type, then anything without a space, a
# quote or a backslash — so a PRD, a ticket, a PR, a branch, a session and a
# run all join on one column. The types a project's policy
# file names in TRACE_NUMBERED_TYPES are spelled one way, `<type>:#<digits>`,
# because a join key with synonyms is not one (#305); every other type, and
# every type when the list is empty as it ships, stays open.
# Token counts are bare integers.
# A value may not carry a control character other than a tab: a multi-line
# payload is a blob, not a field.
#
# Craft §11: an event is one `printf` of one short line to an append-mode
# descriptor, and nothing here ever truncates a file it did not create. The
# 4000-byte CAP is that single write made checkable — an event whose write
# would exceed it is refused at emit, with the refusal pointing at --blob,
# rather than split across two writes that a parallel emit could interleave.
# The cap is on THE WRITE, which is the line and its newline, so the longest
# event line is 3999 bytes; the refusal prints the number it measured.
#
# A RUN IS A SKILL INVOCATION, and `begin`/`end` are its two ends: `begin`
# prints a fresh run id, appends run.start and pushes the run onto a stack
# under the trace directory; `end` pops it and appends run.end with the
# outcome — `end <run>`, naming the id `begin` printed, pops only that run:
# a stack whose top is any other run is exit 2, nothing written (#543), since
# a subagent sharing a session and a checkout shares the stack, and a bare
# `end` from one that never began would close its parent's run — which is why
# a bare `end` is exit 2 too (#769).
# Every emit in between carries that run without being told, and a
# nested `begin` carries the outer run as its `parent`. Identity's precedence
# is an explicit field, then TRACE_SESSION / TRACE_RUN / TRACE_PARENT in the
# environment (how a dispatched worker is told whose trail it joins), then the
# pointer file and the run stack, then the field is omitted — save that a
# run the environment names that is open in the registry takes the parent
# its entry names when TRACE_PARENT is unset (T-207). The stack is
# per working tree and per session (#453), and `begin` and `end` are its only
# writers — an emit never touches it, so fifty parallel sub-agents only ever
# append.
#
# EVERY OPEN RUN IS REGISTERED BY ID (the kit's ADR-0026). The open-run
# registry is one file per run that has begun and not ended, runs/<run id>
# under the trace directory, landed by rename so parallel writers never share
# a file. `begin` registers its run (opened `stack`); `begin --detached` mints
# a run, registers it (opened `detached`), prints it and touches no stack — the
# run of a dispatched worker or a cascade, whose owner holds the id and ends it
# with `end <run>` from wherever it stands; `end` removes the entry of the run
# it closes. `runs` prints one line per entry, `runs <id>` one entry's fields.
# A stack run reads `stale` once it is on no run stack or the checkout it was
# begun in no longer exists, a detached one once its process is gone from this
# host; a stale entry stays: only `end` removes one. The registry answers "what is running now"; the
# event log stays the durable record. A run begun BEFORE the registry existed
# has no entry, and the checkout whose stack held it may be gone, so no `end
# <run>` reaches it: `end --unregistered <run> reason=<text>` closes it,
# outcome `stopped`, only while the log has its run.start and no run.end, the
# registry has no entry for it, and no stack of a checkout that still exists
# holds it — any other run is exit 2, nothing written (#772,
# the kit's ADR-0028). A REGISTERED stack run whose checkout was removed is
# just as unreachable: `end --stale <run> reason=<text>` closes it from
# anywhere, outcome `stopped`, data.via=stale, takes its id off its stack file
# and removes its entry — only while the checkout its entry names no longer
# exists; any other run is exit 2, nothing written (T-222).
#
# A BLOB IS A PAYLOAD THAT DOES NOT FIT ON A LINE — a prompt, a tool result,
# spike evidence. `--blob <file>` (or `--blob=<file>`, the same thing; or `-`
# for standard input) stores it under blobs/<first two of the hash>/<hash>,
# named by GIT's own content hash OF THE BYTES THAT WERE STORED — the payload
# is staged first and the staged copy is what is hashed, counted and landed, so
# a file whose size the filesystem does not know cannot be named as something
# it is not. Identical content is stored once and never rewritten; the landing
# is a rename.
#
# SCHEMA, a file in the trace directory, names the version of the lines under
# it. `verify` refuses a trace whose schema it does not know rather than
# reporting every line as malformed, and that refusal is exit 3 — the code
# above, for a trace this reader cannot judge.
#
# COST IS COMPUTED ON READ, NEVER ON WRITE (the kit's ADR-0008 clause 6). An event carries
# raw token counts and the model that spent them, because that is a fact; a
# price is an interpretation that rots on a vendor's schedule. So `summary` and
# `export` price the tokens at the moment you ask, from the policy file:
#
#   TRACE_PRICE_<MODEL>='<in>,<out>,<cache_write>,<cache_read>'
#
# four USD-per-MILLION-token prices, in the order the four `tok_*` fields sit
# in. <MODEL> is the model id folded to a variable token the way a task domain
# is in scripts/agents.lib.sh, with the wider alphabet a model id needs: every
# character that is not a letter or a digit becomes `_`, and the result is
# upper-cased. A fold that does not come out as `[A-Z][A-Z0-9_]*` is refused
# rather than evaluated — the fold is a convenience, that check is the
# whitelist standing in front of the eval. A malformed price is exit 2 and
# names the variable: a typo that silently priced a wave at zero would be worse
# than a stopped command.
#
# WHAT `unpriced` MEANS. A cost cell reads `unpriced` — never 0 — when an event
# carries tokens and its model has no price. An event with NO tokens costs
# 0.000000 whatever its model, because zero tokens cost nothing at any price,
# and that is most events: a decision is not a spend. A spawn or session whose
# usage is missing is the exception: its export cell reads `missing`, and a
# `summary` group holding it ends on `partial`. A `summary` GROUP reads
# `unpriced` as soon as one token-bearing event in it is, rather than showing a
# partial sum a reader would take for the group's cost; the models that were
# missing a price are named on stderr, and `--by model` is how you see which.
# An export stamps `priced_at` (when it was read) and `price_src` (the policy
# file that priced it) beside the figure, so a re-priced export is comparable
# with an older one. The kit itself ships no price, for the reason it ships no
# model id.
#
# AND A DATED TABLE ROTS. Pricing on read is what lets a correction reach the
# whole past; the price of it is a table nobody re-checks. So a priced read —
# `summary`, and `export --csv` — reads the `Last checked: <YYYY-MM-DD>` line
# the table's header carries and prints ONE advisory on stderr when it is older
# than TRACE_PRICES_STALE_DAYS days. Never a failure, never on stdout, silenced
# by TRACE_QUIET=1; and silent when the window is empty (no window, no
# advisory, the way an empty TRACE_DIR is no trace) or when no dated line
# exists. The JSONL `export` prices nothing, so it says nothing.
#
# THE RECORD READER, `record`, prints each review area's earned record
# (the kit's ADR-0036): one row per lens of the lens-slice policy, its most recent
# 20 landed PRs, how many landed inside the fix window (30 days, or the
# policy file's TRACE_FIX_WINDOW_DAYS), how many
# carry a `merge.outcome`, how many carry one the review missed, and how the
# lens findings raised on them held up. It reads `merge.land`,
# `merge.outcome`, the findings' raises, triages and dismissals, and git, and
# writes nothing. The operator and /retro run it; no chain skill does. Its
# settled form, `record --settled`, is the risk rule's (scripts/risk.sh,
# the kit's ADR-0045): digits only, over each area's settled landings.
#
# THE OUTCOME RECORDER, `outcomes`, writes the `merge.outcome` lines git and
# the trace prove (the kit's ADR-0036): a `reverted` against each landed PR
# whose lines a later `revert` landing removed, and a `fixed` against each
# whose lines a `fix` landing removed or rewrote inside the fix window, as git
# blame at that landing's first parent says, mapped to the PR only through a
# `merge.land` merge sha; and, where the repository holds a `.factory/`
# folder, a `qa-failed` against the PR each factory ticket whose QA failed
# links, with the ticket's id in `data.ticket`.
# It reads nothing from a commit message but the type token and, for a revert
# that removes no line, a 40-hex sha, and nothing from a factory ticket but
# `qa.outcome` and `links.pr` — `#<digits>`, or the origin repository's
# pull request URL. A second run writes nothing. The
# operator and /retro run it, before `record`; no chain skill does.
#
# Shared layer (see VERSION): copied verbatim, not edited downstream. Your
# policy goes in scripts/trace.config.sh.


# THE FORWARD (PRD-18 wave 2, T-119). Every subcommand above is the
# agentic-sdlc program's: `agentic-sdlc trace <subcommand>`, handed this
# file's path, prints these lines and statuses byte for byte, reads its
# policy file without running it, and reads the tables below from this file
# — so a copy of it that edits a table is the table the program holds a line
# to. What stays here is data, never a function: the tables, one literal
# assignment each, then one forward line. With no program on PATH it prints
# the install line and exits 127 — save the call a hook makes on a trace
# nobody configured, `begin` or `emit` with no TRACE_DIR in the environment
# or the policy file, which stays the no-op it always was: exit 0, nothing
# written, one note on stderr that TRACE_QUIET=1 drops. `begin --detached
# <skill>` prints a run id there too, as it always did (runtime/R9).
#
# A PROGRAM OLDER THAN THIS FILE (T-239). One built before T-119 has an `emit`
# of its own, which reads no policy file: it would call a configured trace
# unconfigured and lose the event at exit 0. It does read the kind table from
# the environment, so the forward hands it one holding no kind, whose text
# names the gap: its `emit` refuses the line with that text, exit 2. It has no
# other subcommand, `begin` included, and exits 2 on each with its usage line,
# which does not name the gap. A current program reads the table below from
# this file, never from the environment.
#
# A relative TRACE_DIR resolves, as it always did, against the parent of the
# repository's common directory, asked from this file's directory as
#   git rev-parse --path-format=absolute --git-common-dir
# so every worktree of a clone writes the one trace (the retro skill's export
# resolves it the same way).

TRACE_SCHEMA=1
# The exit status for a trace this reader cannot judge, kept as a name because
# three readers have to agree on it: verify returns it, export refuses with it,
# and summary recognises it to mark its own first line (the kit's ADR-0008 clause 4).
TRACE_EX_SCHEMA=3
TRACE_EVENT_CAP=4000
# THE KIND TABLE: every kind, and the outcome vocabulary of its own (the kit's ADR-0008
# clause 1, as amended 2026-10-01 for #348). The kind set was closed from the
# start; the outcome was open per kind, so a whole sentence could stand where
# a verdict belonged and every reader counting the verdict missed it. Each
# entry is `<kind>=<word>|<word>…`; `<kind>=` with nothing after it is a kind
# that carries NO outcome, and any outcome on it is refused; `note=*` is the
# one open kind, held to a single word ([a-z][a-z0-9-]*) and to nothing else,
# because a note is the free remark. An emit with no outcome at all is legal
# on every kind but those TRACE_REQUIRED names (below, #832). The kind
# list after it stays a literal line, because the skill suites read it as
# one; the trace suite holds the two to the same kinds, row for row.
TRACE_OUTCOMES='session.start=fail session.end= session.usage=ok|fail agent.stop=ok|fail tool.use=ok|fail|denied run.start= run.end=ok|stopped spawn=dispatched|in-session|refused|passed|escalated|failed spawn.end=ok|fail|timeout|budget|unreachable prd.write=published ticket.write=stamped ticket.start=read|defaulted|disputed|resumed tdd.cycle=red|green|refactor review.verdict=pass|blocked|confirm finding.raise=raised finding.triage=accepted|rejected|escalated|answered finding.dismiss=dismissed pr.open=opened pr.iterate=green|red|stopped merge.land=landed|skipped|stopped merge.outcome=reverted|fixed|qa-failed lane.escape=revert|fix|notified risk.judge=agreed|disagreed verify.verdict=pass|blocked|unavailable finding.verify=confirmed|disputed hypothesis=proposed|confirmed|refuted|inconclusive spike.verdict=true|false|inconclusive brief.decide=presented|recorded housekeeping.finding=ticket|deepening|brief|deletion|none worktree.prune=removed|kept grill.decision=accepted|overridden feedback=hit|adjusted|missed|unasked ruling=keep|change gate.observe=observed gate.block=blocked gate.pass=passed gate.escape=escaped gate.ruling=right|wrong commit.stamp=stamped|missing|unknown suite.run=pass|fail evidence.crap=pass|over|unavailable evidence.mutation=pass|survived|unavailable|capped note=*'
TRACE_KINDS='session.start session.end session.usage agent.stop tool.use run.start run.end spawn spawn.end prd.write ticket.write ticket.start tdd.cycle review.verdict finding.raise finding.triage finding.dismiss pr.open pr.iterate merge.land merge.outcome lane.escape risk.judge verify.verdict finding.verify hypothesis spike.verdict brief.decide housekeeping.finding worktree.prune grill.decision feedback ruling gate.observe gate.block gate.pass gate.escape gate.ruling commit.stamp suite.run evidence.crap evidence.mutation note'
# THE SHAPES, beside the outcome words (the kit's ADR-0008 clause 1, as amended
# 2026-10-01 for #420, 2026-10-02 for #466, 2026-10-07 for #567,
# 2026-10-08 for #628 and 2026-10-09 for #663): a data key a reader joins
# on, held at emit to a shape. Each row is
# `<kind>[/<when>~<ERE>]=<key>[!]:<ERE>`, and a value matches an ERE only
# whole. `<kind>=<key>:<ERE>` holds a PRESENT key: data.* stays open, and an
# emit missing the key writes as before. A `/<when>~<ERE>` applies the row
# only to a line whose `<when>` — `outcome`, or `data.<key>` — matches; a `!`
# after the key makes the key required on such a line. So: a raise's id is the
# review's severity id, C-, H-, M- or L- and a number — never the INITIAL-N
# placeholder the review's prose names them by; a triage's source is check,
# bot, human or local; a local finding's id is that same severity id, or A2-N
# for a confirm-list item (numbered in the list's order, 2026-10-02 at PR
# #487), and that id is the local source's alone; and a green or red iteration
# carries its three counts, digits; an iteration's cause, when it names one,
# is the interruption that turned it red or stopped it: a conflict, or a
# pending-stuck check; and a review's verdict, when it counts its lenses,
# counts them in digits — the lens agents that returned a report, and the
# lenses the review planned; and a verdict's axis is 1 or 2, the two axes
# /review-pr records (#832); and a post-merge outcome's evidence is a commit
# sha, 40 hex digits, or for a failed QA the factory ticket's id, required on
# the outcomes it proves, and its days are digits (the kit's ADR-0036, #875).
# A verifier's finding is the review's severity id with V- before it, so it
# never shares an id with a lens's finding on the same PR; a verifier's
# verdict that ran names the head commit it reviewed, 40 hex digits, and its
# model's provider, a token; and its verdict on one kit finding names that
# lens finding's id, never a V- one, and a <path>:<line> place
# (the kit's ADR-0044, #939).
# A risk rule's verdict names the head it judged, a commit sha, and the
# kill switch's state, on or tripped (PRD-09 slice 1).
# A ruling on one outward confirm-list item names the item, A2-N, the head
# it was made at, a commit sha, and who made it: the operator, a session or a
# default; and an Axis-2 verdict's outward items are a comma-separated list
# of A2-N:<surface> entries (the kit's ADR-0048 clause 7, #926). A
# surface's WORD is the vocabulary checker's, asked by the writer (agentic-sdlc trace emit).
# A gate's verdict names the gate, a lowercase word, and for a block, a pass
# or an escape the branch, printable and with no space; a would-block's cause
# is one of the six closed causes; an escape names its two blocks by event
# id, and a gate ruling the event it rules on; a stamp's words are a
# comma-separated list (the kit's ADR-0058, PRD-19).
# An evidence run names the head it scored and the base it scored it against,
# commit ids, 40 hex digits or 64 in a SHA-256 repository; a CRAP run's scores
# are printable and hold no space, so no sentence of the tool's stands there
# (the kit's ADR-0065, PRD-20).
# `verify` advises on a raise and on a lens count
# written before its row (TRACE_AWK_RAISE and TRACE_AWK_LENS read the rows
# from here).
TRACE_SHAPES='finding.raise=id:[CHML]-[0-9]+|V-[CHML]-[0-9]+ finding.triage=id:[A-Za-z0-9._#-]+ finding.triage=source:check|bot|human|local finding.triage/data.source~local=id:[CHML]-[0-9]+|A2-[0-9]+ finding.triage/data.id~[CHML]-[0-9]+|A2-[0-9]+=source:local pr.iterate=iteration:[0-9]+ pr.iterate=applied:[0-9]+ pr.iterate=rejected:[0-9]+ pr.iterate=escalated:[0-9]+ pr.iterate=cause:conflict|pending-stuck pr.iterate/outcome~green|red=applied!:[0-9]+ pr.iterate/outcome~green|red=rejected!:[0-9]+ pr.iterate/outcome~green|red=escalated!:[0-9]+ review.verdict=lenses:[0-9]+ review.verdict=roster:[0-9]+ review.verdict=axis:1|2 merge.outcome=by_sha:[0-9a-f]{40} merge.outcome=days:[0-9]+ merge.outcome/outcome~reverted|fixed=by_sha!:[0-9a-f]{40} merge.outcome/outcome~qa-failed=ticket!:[A-Za-z0-9._-]+ verify.verdict=reviewed:[0-9a-f]{40} verify.verdict=provider:[a-z][a-z0-9._-]* verify.verdict/outcome~pass|blocked=reviewed!:[0-9a-f]{40} verify.verdict/outcome~pass|blocked=provider!:[a-z][a-z0-9._-]* finding.verify=id:[CHML]-[0-9]+ finding.verify=where:.+:[0-9]+ risk.judge=head:[0-9a-f]{40} risk.judge=switch:on|tripped ruling=item:A2-[0-9]+ ruling=head:[0-9a-f]{40} ruling=by:operator|session|default ruling=surface:[a-z][a-z0-9-]* review.verdict=outward_items:A2-[0-9]+:[a-z][a-z0-9-]*(,A2-[0-9]+:[a-z][a-z0-9-]*)* gate.observe=gate:[a-z][a-z0-9-]* gate.observe=cause:missing|unknown|unbacked|unparsed|unresolved|unloaded gate.block=gate:[a-z][a-z0-9-]* gate.block=cause:missing|unknown|unbacked|unparsed|unresolved|unloaded gate.block=branch:[!-~]+ gate.pass=gate:[a-z][a-z0-9-]* gate.pass=branch:[!-~]+ gate.escape=gate:[a-z][a-z0-9-]* gate.escape=branch:[!-~]+ gate.escape=blocks:[0-9]{8}T[0-9]{6}Z-[0-9]+-[0-9a-f]{8},[0-9]{8}T[0-9]{6}Z-[0-9]+-[0-9a-f]{8} gate.ruling=event:[0-9]{8}T[0-9]{6}Z-[0-9]+-[0-9a-f]{8} commit.stamp=words:[A-Za-z0-9_-]+(,[A-Za-z0-9_-]+)* evidence.crap=head:[0-9a-f]{40}|[0-9a-f]{64} evidence.crap=base:[0-9a-f]{40}|[0-9a-f]{64} evidence.crap=scores:[!-~]+ evidence.mutation=head:[0-9a-f]{40}|[0-9a-f]{64} evidence.mutation=base:[0-9a-f]{40}|[0-9a-f]{64}'
# THE REQUIRED KEYS (the kit's ADR-0034, amending the kit's ADR-0024 clause 1, #832):
# a field or data key every line of a kind must carry, whatever its outcome.
# Each entry is `<kind>=outcome` or `<kind>=data.<key>`. A raise names its
# finding by id and severity, and a verdict its axis and outcome: a line
# missing one joins no triage, falls out of every per-severity count, or is
# no verdict a reader can count; and a post-merge outcome names its outcome,
# or it is nothing a reader can count (the kit's ADR-0036, #875); a
# verifier's verdict names its outcome, and its verdict on one finding its
# outcome, the finding's id and the evidence's place (the kit's ADR-0044,
# #939); and a risk rule's verdict names whether it agreed with the
# planner (PRD-09 slice 1); and a ruling names its outcome, item,
# surface, head and maker (the kit's ADR-0048 clause 7, #926); and each of
# PRD-19's gate and stamp kinds names its outcome, and a gate's verdict the
# gate, its cause or branch as its kind needs, an escape its two blocks and a
# gate ruling its event (the kit's ADR-0058); and an evidence run its outcome,
# head and base (the kit's ADR-0065). An empty
# value is no value. The VALUE stays the shape row's, the outcome table's, and for a raise's severity the
# vocabulary checker's, asked by the writer. `verify` advises on a line
# already written without one (TRACE_AWK_REQUIRED reads this table).
TRACE_REQUIRED='finding.raise=data.id finding.raise=data.severity review.verdict=outcome review.verdict=data.axis merge.outcome=outcome lane.escape=outcome verify.verdict=outcome finding.verify=outcome finding.verify=data.id finding.verify=data.where risk.judge=outcome ruling=outcome ruling=data.item ruling=data.surface ruling=data.head ruling=data.by gate.observe=outcome gate.observe=data.gate gate.observe=data.cause gate.block=outcome gate.block=data.gate gate.block=data.branch gate.block=data.cause gate.pass=outcome gate.pass=data.gate gate.pass=data.branch gate.escape=outcome gate.escape=data.gate gate.escape=data.branch gate.escape=data.blocks gate.ruling=outcome gate.ruling=data.event commit.stamp=outcome suite.run=outcome evidence.crap=outcome evidence.crap=data.head evidence.crap=data.base evidence.mutation=outcome evidence.mutation=data.head evidence.mutation=data.base'
TRACE_STRING_FIELDS='skill subject related session run parent tier domain harness model outcome reason'
TRACE_TOKEN_FIELDS='tok_in tok_out tok_cache_w tok_cache_r'


# THE RUN ID'S SHAPE, the one spelling of it: what trace_id mints, and nothing
# else — a UTC second, the minting process's id, eight lower-case hex digits.
# A caller that holds a `Trace-Run:` line or a handed-in run to the shape asks
# `id --check` rather than spelling the expression again (#744).
TRACE_RUN_ID_ERE='[0-9]{8}T[0-9]{6}Z-[0-9]+-[0-9a-f]{8}'
# Its first part as `date` prints it, for the id the forward line mints when no
# program is on PATH (T-238); the program never reads it.
TRACE_RUN_STAMP='%Y%m%dT%H%M%SZ'

case ${1-} in begin|emit) if [ -z "${TRACE_DIR-}" ] && { [ -n "${TRACE_DIR+x}" ] || ! grep -Eq "^[[:space:]]*TRACE_DIR=['\"]?[^'\" ]" "${TRACE_CONFIG:-${0%${0##*/}}trace.config.sh}" 2>/dev/null; }; then command -v agentic-sdlc >/dev/null 2>&1 || { [ "${TRACE_QUIET-}" = 1 ] || echo "!  trace: unconfigured — set TRACE_DIR in scripts/trace.config.sh to record decisions; nothing was written." >&2; case $1:${2-}:${3-} in begin:--detached:|begin:--detached:-*|begin:--detached:*=*) ;; begin:--detached:*) echo "$(date -u "+$TRACE_RUN_STAMP")-$$-$(od -An -N4 -tx1 /dev/urandom | tr -d ' \n')" ;; esac; exit 0; }; else export TRACE_KINDS="none — the agentic-sdlc program on PATH is older than this trace.sh, so nothing was written; reinstall it with the kit's install.sh (UPDATING.md)"; fi ;; esac; command -v agentic-sdlc >/dev/null 2>&1 || { echo "x trace: the agentic-sdlc program is not installed — install it with the kit's install.sh (UPDATING.md)" >&2; exit 127; }; AGENTIC_SDLC_SCRIPT=$0 exec agentic-sdlc trace "$@"

# trace_key — sets TRACE_KEY, TRACE_POINTER, TRACE_KEY_SESSION (the session
# this process belongs to, or empty) and TRACE_STACK, that session's stack in
# this working tree — or in the toplevel its one optional argument names, for
# `stack`, which reads another checkout's. A non-empty `session=` on the
# command line names the session first (trace_arg_session), so an event's run
# is read from the stack of the session the event itself names — a hook that
# is told its session id by a payload and passes it explicitly reads that
# session's runs. Needs TRACE_ROOT_DIR. Returns 1 when git cannot hash the
# path, which leaves identity to the environment alone rather than failing an
# emit. Answered
# once per process: nothing it reads changes while it runs, and a second
# pointer read would repeat the pointer's note.
# (The program answers it now: `src/trace/sh.rs`, `Sh::key`.)
