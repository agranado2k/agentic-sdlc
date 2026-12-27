#!/bin/sh
# policy.sh — the POLICY READER: a judging file as the base branch has it,
# never as the pull request left it, and failing closed when it cannot say.
#
#   sh scripts/policy.sh read <path> --base <ref>
#   sh scripts/policy.sh touched <base> <head>
#   sh scripts/policy.sh thresholds --base <ref>
#   sh scripts/policy.sh value <name> [--base <ref>]
#
# A guard, gate or review reader that judges a pull request reads its policy
# through this script, so no pull request can loosen the rule that judges it.
#
# read        writes the base's version of one JUDGING FILE to a copy under the
#             repository's git directory — policy/<base commit>/<path>, so a
#             module's relative import resolves once its sibling is read too
#             (each `read` copies one file) — prints the
#             copy's absolute path, and exits 0. A file whose name ends `.sh`
#             must pass `sh -n` there.
# touched     prints, sorted, one per line, each judging-set path the diff from
#             merge-base(<base>, <head>) to <head> adds, modifies, deletes, or
#             renames from or to; exit 1 when it printed one, 0 when none.
# thresholds  prints `miss-rate-below <n>` then `precision-floor <n>`, read from
#             the risk policy (scripts/risk.config.sh) at the base; exit 0.
# value       prints `<name> <value>`, or `<name> unset`, for one configuration
#             value the kit reads that the software factory defines; exit 0.
#             Its one home in a FACTORY PROJECT — the base's commit or HEAD's
#             holds .factory/project.yaml — is the factory's key in that
#             manifest (the kit's ADR-0041). Outside one it prints NOTHING and
#             exits 0: the value has no home there, and no kit file stands in.
#             With --base the manifest is read at the base, through `fetch`
#             like any judging file: absent there, or a value out of shape,
#             fails closed. With no --base it reads the git top level's working
#             tree — the one working-tree read, for a local session; a judge
#             always passes --base. The values, each a YYYY-MM-DD date:
#               acceptance-tests-since  manifest `acceptance_tests_since`
#             The next value the factory comes to define joins `factory_value`
#             below, and its kit judges read it through here.
#
# THE JUDGING SET, matched by whole repository-relative path: every file
# directly under scripts/ whose name ends `.config.sh`; the docs gate's
# scripts/docs-conformance/config.mjs and local-vocabulary.mjs; every file
# directly under .githooks/ and .github/workflows/; the risk policy; the
# software factory's project manifest, .factory/project.yaml; every factory
# ticket file, `ticket.md` directly under a directory directly under
# .factory/items/; and each path the risk policy's RISK_JUDGING_EXTRA names
# AT THE BASE. A file of the same name anywhere else is not in it. `touched`
# reports a factory ticket file only when its front matter's `tests:`
# approval record — the `tests:` key and the lines indented under it —
# differs between the merge base and the head: added, removed or changed. The
# factory moves a ticket's stage on every build branch; the approval record
# is the operator's act alone.
#
# FAIL CLOSED. Any answer it cannot give is ONE line on stdout,
#   fail-closed <reason> <path>
# and exit 3, the reason one of: no-base (the ref names no commit here),
# missing (absent at the base), unreadable (not a regular file there, or git
# cannot produce it), invalid (a `.sh` file fails `sh -n`, or a threshold or an
# extra path is out of shape). The line carries nothing read from any file.
# When the risk policy fails closed during `touched`, the paths the rest of the
# set selects print first, then its line, and the exit is 3. `touched` with
# no merge base between the two refs (unrelated histories, a shallow clone)
# answers `fail-closed no-base scripts/risk.config.sh`, and a diff git cannot
# produce `fail-closed unreadable scripts/risk.config.sh`. When `read` is
# asked for a path outside the fixed set and the risk policy fails closed, its
# line answers: the reader cannot say the path is not judged.
#
# Exit: 0 the answer; 1 `touched` found judging files; 2 a caller error, or a
# path outside the judging set — nothing on stdout, nothing written; 3 failed
# closed.
#
# IT READS GIT'S OBJECTS ONLY (`value` with no --base aside): no checkout, no fetch, no read of the working
# tree — an unfetched ref is no-base, and the working tree's copy of a file is
# never a fallback. A shell judging file is evaluated only in a child process,
# so nothing it sets, defines or changes reaches this script or its caller.
#
# Shared layer (see VERSION): copied verbatim, not edited downstream. Your
# thresholds and extra judging paths go in scripts/risk.config.sh.
#
# THE FORWARD (PRD-18, T-116; docs/specs/port.md, ruling 5): the body is the
# agentic-sdlc program's `policy`, which this file runs with the same
# arguments and streams. With no program on PATH it prints one line naming
# the install command and exits 127.
command -v agentic-sdlc >/dev/null 2>&1 || { echo "x policy: the agentic-sdlc program is not installed — install it with the kit's install.sh (UPDATING.md)" >&2; exit 127; }; AGENTIC_SDLC_SCRIPT=$0 exec agentic-sdlc policy "$@"
