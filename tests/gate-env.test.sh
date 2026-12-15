#!/bin/sh
# tests/gate-env.test.sh — the mode switch judges the repository it stands
# in, whatever repository-selection variables a hook hands it (PRD-19,
# factory ticket T-133; the kit's ADR-0058).
#
# A git hook runs with GIT_DIR (and sometimes GIT_WORK_TREE) in its
# environment. `agentic-sdlc gate check`, called from one, must still read
# the gates policy of the checkout it was run in, as the trace's writer does
# by scrubbing both variables from every git it asks — never the policy of a
# repository an inherited GIT_DIR points at. This holds gates/R2 (the mode is
# read at the base, through the policy reader) under a hook's environment.
#
# It also holds two checkout gaps a consumer can hit: no policy reader runs the
# gate as enforce (gates/R3), and no trace writer leaves the verdict's exit
# status alone (gates/R5).
#
# THE SEAM: the BUILT program in a fixture repository A whose base says
# `observe`, run with GIT_DIR (and GIT_WORK_TREE) naming a second fixture
# repository B whose base says `enforce`. Exit status and trace events only.
#
# Kit-only: bootstrap.sh's KIT_ONLY list deletes it, like every suite.
#
# Usage: sh tests/gate-env.test.sh

set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
. "$ROOT/tests/lib.sh"
cd "$ROOT" || exit 2
t_init
t_as_human

banner "Build the agentic-sdlc program from this tree"
if BIN=$(t_build_program "$ROOT" "$SCRATCH/build.log"); then
	pass "built $BIN"
else
	fail "$BIN"
	BIN=/nonexistent/agentic-sdlc
fi
PROGDIR="$SCRATCH/prog"
mkdir -p "$PROGDIR" "$SCRATCH/home"
ln -s "$BIN" "$PROGDIR/agentic-sdlc"

# fixture <mode> — a repository on main whose base names GATE_X=<mode>, with
# the kit scripts the switch reaches. Sets REPO.
fixture() {
	t_repo
	mkdir -p "$REPO/scripts"
	for _f in policy.sh trace.sh vocab.sh vocab.config.sh agents.lib.sh agents.config.sh; do
		cp "$ROOT/scripts/$_f" "$REPO/scripts/$_f"
	done
	t_write "$REPO" scripts/gates.config.sh "GATE_X=$1
"
	t_commit "$REPO" "chore: base" >/dev/null
}
fixture observe
A=$REPO
fixture enforce
B=$REPO
TDIR="$SCRATCH/trace"
TPOLICY="$SCRATCH/tpolicy.sh"
printf "TRACE_DIR='%s'\n" "$TDIR" >"$TPOLICY"
events() { cat "$TDIR"/events/*.jsonl 2>/dev/null; }

# in_a <env assignment…> — gate check in A, with these extra variables.
in_a() {
	rm -rf "$TDIR"
	t_exec env -u TRACE_SESSION -u TRACE_RUN -u TRACE_PARENT -u TRACE_DIR -u POLICY_BASE \
		-u CLAUDECODE -u CLAUDE_CODE_SESSION_ID -u GIT_DIR -u GIT_WORK_TREE \
		PATH="$PROGDIR:$PATH" HOME="$SCRATCH/home" AGENTIC_SDLC_FEED=off TRACE_CONFIG="$TPOLICY" "$@" \
		sh -c 'cd "$1" && exec agentic-sdlc gate check x --subject tree:0123456789abcdef0123456789abcdef01234567 --branch feat/x --reason missing' _ "$A"
}

banner "gates/R2 a hook's GIT_DIR naming another repository does not move the base the mode is read at"
in_a
expect_status 0 "gates/R2: with no repository variable, A's base (observe) lets the change through"
in_a GIT_DIR="$B/.git"
expect_status 0 "gates/R2: GIT_DIR naming B (enforce there) still reads A's base: the change passes"
case $(events) in *'"kind":"gate.observe"'*) pass "gates/R2: and A's observe is recorded" ;; *) fail "gates/R2: no gate.observe — the switch read B: $(events)" ;; esac
in_a GIT_DIR="$B/.git" GIT_WORK_TREE="$B"
expect_status 0 "gates/R2: GIT_DIR and GIT_WORK_TREE naming B still read A's base"
in_a GIT_DIR=.git
expect_status 0 "gates/R2: a hook's own relative GIT_DIR=.git reads A's base"

banner "gates/R3 a checkout with no policy reader runs the gate as enforce and says so"
rm "$A/scripts/policy.sh"
in_a
expect_status 1 "gates/R3: no scripts/policy.sh — the gate runs as enforce"
expect_err_has "runs enforce" "gates/R3: and one stderr line says so"
case $(events) in *'"kind":"gate.block"'*) pass "gates/R3: and the block is recorded" ;; *) fail "gates/R3: no gate.block: $(events)" ;; esac
cp "$ROOT/scripts/policy.sh" "$A/scripts/policy.sh"

banner "gates/R5 a checkout with no trace writer still lets an observed change through"
rm "$A/scripts/trace.sh"
in_a
expect_status 0 "gates/R5: no scripts/trace.sh — observe still exits 0 (an emit is never load-bearing)"
[ -z "$(events)" ] && pass "gates/R5: and nothing is written" || fail "gates/R5: an event was written with no writer: $(events)"

t_done "gate-env"
