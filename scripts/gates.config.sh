# gates.config.sh — the GATES POLICY: each kit gate's mode (PRD-19;
# the kit's ADR-0058).
#
# One line per gate, GATE_<NAME>=<mode>, the gate's name upper-cased with
# `-` written `_` (the gate `commit-stamp` is GATE_COMMIT_STAMP). The mode is
# one of three:
#
#   off      the gate does not run, and records nothing
#   observe  the gate runs and lets the change through, recording one
#            gate.observe per change it would have blocked
#   enforce  the gate refuses the change it judges blocked, recording one
#            gate.block
#
# A judging file: every gate reads it AS THE BASE BRANCH HAS IT, through the
# policy reader (scripts/policy.sh), so a branch cannot loosen the gate that
# judges it — promote or relax a gate by a reviewed pull request here. A gate
# this file names no line for is off: it is not adopted yet. A policy the
# reader cannot give at the base, or a mode word outside the three, runs
# the gate as enforce and says so on stderr.
#
# Ships FILLED with the kit's defaults, and has no kit twin: the same file
# here and in a consumer. Yours to edit. Each gate that joins the modes adds
# its line here, at observe first.

# commit-stamp — the commit gate (.githooks/commit-msg): it records each
# commit's `Verified-by:` stamp as one `commit.stamp`, and would block a
# commit whose stamp is missing, holds a word outside the list, or claims
# `suite` with no passing `agentic-sdlc suite` as the latest run on its tree.
GATE_COMMIT_STAMP=observe

# root-guard-open — the calls the root guard cannot judge (the Claude Code
# adapter's root-guard.sh): a tool call it cannot parse, a root it cannot
# resolve or a library it cannot load. What the guard refuses by its own rules
# it refuses in every mode.
GATE_ROOT_GUARD_OPEN=observe
