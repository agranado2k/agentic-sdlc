#!/bin/sh
# acceptance-guard.sh — the ACCEPTANCE GUARD: a factory ticket's approved
# acceptance test files held from the approval to the ticket's done, judged
# from the base, failing closed.
#
#   sh scripts/acceptance-guard.sh check <base> <head>
#   sh scripts/acceptance-guard.sh tests <ticket> --base <ref>
#   sh scripts/acceptance-guard.sh held --base <ref>
#
# A FACTORY PROJECT is a repository whose git top level holds the software
# factory's project manifest, .factory/project.yaml; nothing above the top
# level counts. Only one has approved tests: anywhere else every command
# prints nothing and exits 0.
#
# A FACTORY TICKET is .factory/items/<id>/ticket.md, its id the directory's
# name (letters, digits, `.`, `_`, `-`). From its front matter — the block
# between the first two `---` lines — the guard reads `stage`, `created`, and
# the APPROVAL RECORD: `commit`, `by` and `at` nested under a top-level
# `tests:`, which the factory writes when the operator approves the ticket's
# tests. The APPROVAL COMMIT is its `commit`: a commit whose tree holds every
# file the ticket's `Accept-test:` lines name, at the approved content; it
# need not be on the base branch. From the body it reads only the `Covers:`,
# `Test-tier:` and `Accept-test:` stamp lines, each checked by the vocabulary
# checker beside this file (the requirement grammar for `Covers:`). A HELD
# TICKET carries an approval record and is not at stage `done`.
#
# WHERE IT READS. `check` reads the tickets and the manifest at POLICY_BASE
# when it names a ref, and from the working tree when it is unset; `tests`
# and `held` read them at --base. A read at a ref goes through the policy
# reader beside this file (scripts/policy.sh), never the working tree, and
# reads the guards policy there too, so a missing one fails closed. File
# content is compared from git's objects alone: nothing is checked out,
# fetched or written in the working tree.
#
# check   prints, sorted, one `changed: <ticket> <requirement-id> <path>`
#         line per `Accept-test:` path of a held ticket whose content at
#         <head> differs from its content at the approval commit and from
#         its content at <base> — the pull request moved it; a path absent
#         at <head> is changed when <base> holds it (the pull request
#         deleted it); one absent at both was never brought in, and is not —
#         and exits 1 when it printed one, 0
#         when none. Every held ticket is scanned, not one PR's.
# tests   for a ticket with an approval record, `approved <commit>` then its
#         `Accept-test:` lines as spelled, exit 0. Without one:
#           no-tests <ticket> no-adoption-date        exit 0 (the manifest's
#                                                     acceptance_tests_since
#                                                     absent or empty)
#           no-tests <ticket> created-before-adoption exit 0 (`created`, a
#                                                     date, before it)
#           no-tests <ticket> no-automated-id         exit 0 (no covered id
#                                                     stamped other than
#                                                     `manual`, or no Covers:)
#           owed <ticket>                             exit 4
#         A `created` missing or not a date never exempts.
# held    one `<ticket> <path>` line per file a held ticket's `Accept-test:`
#         lines name, sorted, exit 0.
#
# FAIL CLOSED: one `fail-closed <reason> <path>` line on stdout and exit 3 —
# the policy reader's own line when it fails closed on the guards policy, the
# manifest or a ticket file; `fail-closed invalid <ticket file>` for an
# approval record the guard cannot hold (a commit this clone does not hold, a
# missing `commit`, `by` or `at`, a record not written field by field, an
# `Accept-test:` line the checker refuses, an approved path absent at the
# approval commit) and, for `tests`, a stamp the checker refuses;
# `fail-closed missing <helper>` when a script this guard reads through is
# not beside it. Nothing read from a ticket is ever printed except ticket ids,
# requirement ids, approval commits, and `Accept-test:` lines the checker
# accepted.
#
# Exit: 0 pass or an answer; 1 `check` found a changed held file; 2 a caller
# error, nothing on stdout; 3 failed closed; 4 `tests` found the ticket owed.
#
# Shared layer (see VERSION): copied verbatim, not edited downstream.
#
# THE FORWARD (PRD-18, T-118; docs/specs/port.md, ruling 5): the body is the
# agentic-sdlc program's `acceptance-guard`, which this file runs with the same
# arguments and streams. The program still reads through scripts/policy.sh, scripts/vocab.sh and
# scripts/requirement.lib.sh beside this file, and fails closed `missing`
# without one.
# With no program on PATH it prints one line naming the install command and
# exits 127.
command -v agentic-sdlc >/dev/null 2>&1 || { echo "x acceptance-guard: the agentic-sdlc program is not installed — install it with the kit's install.sh (UPDATING.md)" >&2; exit 127; }; AGENTIC_SDLC_SCRIPT=$0 exec agentic-sdlc acceptance-guard "$@"
