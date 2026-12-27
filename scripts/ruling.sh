#!/bin/sh
# ruling.sh — the RULING RECORDER: records a `keep` or `change` ruling on one
# outward item of a pull request's Axis-2 confirm-list as a `ruling` event, and
# lists the outward items not yet ruled `keep` at the head, each with the two
# commands that would rule it (the kit's PRD-11 slice 3; the kit's ADR-0048 clauses 7, 8).
#
#   sh scripts/ruling.sh <PR> <A2-n> keep|change [--head <commit>]
#   sh scripts/ruling.sh <PR> --unruled [--head <commit>]
#   sh scripts/ruling.sh <PR> --defaults --base <ref> [--head <commit>]
#
# THE INTERFACE — the later tickets build on it, so it is fixed here:
#   * arguments: the PR's number (digits), then the item id `A2-<n>` and one
#     of `keep` and `change`, or `--unruled`, or `--defaults` with `--base
#     <ref>`, the base the ruling defaults are read at (`--base` goes with
#     `--defaults` only; the head must be in the clone). `--head <commit>` names the head
#     to rule at, read from the local clone; left out, the head is the forge's
#     (`gh pr view <PR> --json headRefOid,commits`), its sha and committed date.
#     Any other argument is a caller error, and so is any argument naming
#     `by` (`--by`, `by=…`, `data.by=…`): who rules is never the caller's word
#     (runtime/R145).
#   * THE VERDICT AT THE HEAD: the latest Axis-2 `review.verdict` on pr:#<PR>
#     in the trace, which must be stamped at or after the head commit's
#     committed date (UTC) — the landing script's reading of "at the head"
#     (the kit's ADR-0032), the one the risk rule reads. Its
#     `data.outward_items`, `A2-<n>:<surface>` entries, are the outward items;
#     a surface the vocabulary's `surface` field does not hold reads `other`
#     (process/R148). No Axis-2 verdict, a latest one older than the head, or
#     an item not among its outward items: exit 2, nothing recorded
#     (runtime/R144).
#   * WHO RULES (`data.by`): `session` when any agent-harness marker below is
#     set and non-empty, `operator` otherwise — the pre-commit hook's list,
#     word for word, held equal by tests/ruling.test.sh. `default` is written
#     only by `--defaults`, whoever runs it.
#   * THE EVENT: `ruling`, subject pr:#<PR>, outcome keep|change,
#     `data.item`, `data.surface`, `data.head` (the head's 40-hex sha) and
#     `data.by`. When the trace already holds a ruling with the same PR, item,
#     head, by and outcome, nothing is recorded (runtime/R146).
#   * RULED: an outward item is ruled `keep` at a head when the latest of its
#     rulings at that head by `operator` or `default` reads `keep` — a
#     `session` ruling never counts (the risk rule's runtime/R59).
#   * STDOUT, recording: one line, `ruling: <outcome> pr:#<PR> <item>
#     <surface> <head> <by>` — printed also when the ruling was already held.
#     `--unruled`, per outward item in confirm-list order: `ruled: <item>
#     <surface> <by>` for one ruled keep at the head; otherwise
#     `unruled: <item> <surface>`, then `keep: sh <self> <PR> <item> keep` and
#     `change: sh <self> <PR> <item> change`, which /pr-iterate prints beside
#     the item and runs neither (process/R150). <self> is scripts/ruling.sh, or
#     the wrapper RULING_SELF names when it is of the form scripts/<name>.sh
#     (the kit's own, scripts/ruling.kit.sh).
#   * THE RULING DEFAULTS (`--defaults`; runtime/R150-R153): the risk
#     policy's RISK_RULING_DEFAULTS, `<review area>:<surface>` entries, read
#     only through the policy reader at the base (`policy.sh read
#     scripts/risk.config.sh --base <ref>`) and parsed by the program's policy
#     parser, never run — a copy it cannot parse holds no entry. A read that fails closed records nothing and says
#     the reader's `fail-closed <reason> <path>` line on stderr, exit 0. An
#     entry whose area is not a review area of the lens-slice policy, or whose
#     surface is not the vocabulary's or is `other`, is named on stderr and not
#     applied. Each outward item whose surface is paired with EVERY review area
#     the diff from merge-base(<base>, <head>) to <head> touches — a path in no
#     area pairs with none — is ruled `keep` by `default`, once; an item of
#     surface `other`, or one the operator ruled at the head, gets none. STDOUT:
#     one line per item so ruled, recorded or already held, `ruling: keep
#     pr:#<PR> <item> <surface> <head> default <area>:<surface>…`, naming the
#     entries that ruled it.
#   * NOTHING ELSE LEAVES IT: item ids, surface tokens, PR numbers, commit
#     shas and the `ruling` kind's words — never text from a PR, a comment, a
#     commit message or a ticket (runtime/R147). The forge is asked for a sha
#     and a date, each held to its shape before use.
#
# An unconfigured trace records nothing, prints nothing on stdout, says so on
# stderr and exits 0 (runtime/R148).
#
# Exit: 0 recorded, already held, listed, or an unconfigured trace; 1 the trace
# refused the event; 2 a caller error, no verdict or item to rule on, or a
# trace that could not be read — nothing recorded; 4 the forge named no head.
#
# Shared layer (see VERSION): copied verbatim, not edited downstream.
#
# THE FORWARD (PRD-18, T-120; docs/specs/port.md, ruling 5): the body is the
# agentic-sdlc program's `ruling`, which this file runs with the same
# arguments and streams; it still runs scripts/trace.sh, policy.sh,
# lens-slice.sh and vocab.sh from beside this file. The agent-harness
# markers are the program's AGENT_MARKERS (src/ruling.rs). With no program on
# PATH it prints one line naming the install command and exits 127.
command -v agentic-sdlc >/dev/null 2>&1 || { echo "x ruling: the agentic-sdlc program is not installed — install it with the kit's install.sh (UPDATING.md)" >&2; exit 127; }; AGENTIC_SDLC_SCRIPT=$0 exec agentic-sdlc ruling "$@"
