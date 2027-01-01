#!/bin/sh
# tests/forward-version-gap.test.sh — the trace's forward on a program older
# than it names the gap, instead of writing nothing at exit 0 (T-239).
#
# THE GAP. A checkout's scripts/trace.sh can be newer than the agentic-sdlc
# program installed on the machine. A program built before the trace's port
# (T-119) has a `trace emit` of its own, which read its trace directory from
# the environment and never the policy file: handed a configured emit, it
# printed "unconfigured", wrote nothing and exited 0. Every other forward's
# subcommand is one an older program lacks, so it answers with its usage line
# and exit 2. The old program cannot be changed; what it does read is the kind
# table the forward hands it, so the forward hands it a table that holds no
# kind and says why. A current program reads the table from the file.
#
# WHAT IT HOLDS.
#
# - the older program really is silent, called as the forward called it before;
# - through the forward, a configured emit there exits non-zero, in one line
#   naming the gap and the reinstall, with no "unconfigured" line and nothing
#   written — whatever the kind, and wherever the trace directory is named;
# - the other subcommands fail there too, and none says "unconfigured";
# - on an unconfigured trace, emit stays the no-op at exit 0 there, since an
#   unconfigured trace needs nothing (the kit's ADR-0056, clause 3);
# - a current program is untouched: a configured emit writes its event and says
#   nothing, an unknown kind is refused with the file's own table, and an
#   unconfigured begin or emit is the silent no-op;
# - the port inventory holds the handed table byte for byte.
#
# HERMETIC. Two programs are built here: this tree's, and OLD_COMMIT's from git
# history, so a shallow clone FAILS naming why, as no cargo does. Every run has
# AGENTIC_SDLC_FEED=off, a scratch HOME, and no TRACE_* but the case's, and
# writes to a scratch trace. Every agent CLI is a stand-in.
#
# Kit-only: bootstrap.sh's KIT_ONLY list deletes it, like every suite.
#
# Usage: sh tests/forward-version-gap.test.sh

set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
. "$ROOT/tests/lib.sh"
cd "$ROOT" || exit 2
t_init

# The commit main stood at when the trace's port merged (9e90e84a's first
# parent): the newest program with the silent emit.
OLD_COMMIT=d5899538d49fa906c9e45c253c2075caf9fcf4ce

banner "Build this tree's program, and the one from before the trace's port"
mkdir -p "$SCRATCH/new" "$SCRATCH/old" "$SCRATCH/old-src" "$SCRATCH/home"
if BIN=$(t_build_program "$ROOT" "$SCRATCH/new-build.log"); then
	ln -s "$BIN" "$SCRATCH/new/agentic-sdlc"
	pass "built this tree's program"
else
	fail "$BIN"
fi
if git archive "$OLD_COMMIT" 2>"$SCRATCH/old-archive.log" | tar -x -C "$SCRATCH/old-src" 2>/dev/null &&
	[ -f "$SCRATCH/old-src/Cargo.toml" ]; then
	git -C "$SCRATCH/old-src" init -q
	if BIN=$(CARGO_TARGET_DIR="$SCRATCH/old-target" && export CARGO_TARGET_DIR && t_build_program "$SCRATCH/old-src" "$SCRATCH/old-build.log"); then
		ln -s "$BIN" "$SCRATCH/old/agentic-sdlc"
		pass "built the program at $OLD_COMMIT"
	else
		fail "$BIN"
	fi
else
	fail "OLD_COMMIT $OLD_COMMIT is not in this clone — fetch the full history (fetch-depth: 0): $(head -1 "$SCRATCH/old-archive.log")"
fi
for _cli in claude codex gemini opencode cursor-agent aider; do
	for _d in old new; do
		printf '#!/bin/sh\necho "%s $*" >>"%s"\nexit 99\n' "$_cli" "$SCRATCH/agent-calls" >"$SCRATCH/$_d/$_cli"
		chmod +x "$SCRATCH/$_d/$_cli"
	done
done

# The fixture checkout: this tree's scripts, unconfigured as they ship, and a
# policy naming a trace directory.
FX="$SCRATCH/fx"
TD="$SCRATCH/trace"
mkdir -p "$FX"
t_git_identity "$FX" "Gap Fixture" "fixture@example.invalid"
cp -R "$ROOT/scripts" "$FX/scripts"
printf "TRACE_DIR='%s'\n" "$TD" >"$SCRATCH/configured.sh"

# run <old|new> <NAME=value …> <command…> — the command in the fixture, that
# program first on PATH: RC, and $SCRATCH/out and $SCRATCH/err.
run() {
	_r_p=$1 _r_e=$2
	shift 2
	rm -rf "$TD"
	# shellcheck disable=SC2086
	(cd "$FX" && env -u TRACE_DIR -u TRACE_CONFIG -u TRACE_QUIET -u TRACE_SESSION -u TRACE_RUN -u TRACE_PARENT \
		-u TRACE_KINDS -u AGENTIC_SDLC_SCRIPT PATH="$SCRATCH/$_r_p:$PATH" HOME="$SCRATCH/home" AGENTIC_SDLC_FEED=off \
		GIT_CEILING_DIRECTORIES="$SCRATCH" $_r_e "$@") </dev/null >"$SCRATCH/out" 2>"$SCRATCH/err"
	RC=$?
}
CONF="TRACE_CONFIG=$SCRATCH/configured.sh"
said() { echo "exit $RC: $(cat "$SCRATCH/out" "$SCRATCH/err" | head -3 | tr '\n' '|')"; }
wrote() { find "$TD" -type f 2>/dev/null | grep -q .; }
# names_the_gap — non-zero, one stderr line with the gap and the remedy, no
# word of an unconfigured trace, nothing on stdout, nothing written.
names_the_gap() {
	[ "$RC" -ne 0 ] && [ ! -s "$SCRATCH/out" ] && [ "$(grep -c . "$SCRATCH/err")" = 1 ] &&
		grep -q '^x trace: .*the agentic-sdlc program on PATH is older than' "$SCRATCH/err" &&
		grep -q "reinstall it with the kit's install.sh" "$SCRATCH/err" &&
		! grep -q unconfigured "$SCRATCH/err" && ! wrote
}

banner "The gap is real: the older program alone loses a configured emit at exit 0"
run old "$CONF AGENTIC_SDLC_SCRIPT=scripts/trace.sh" agentic-sdlc trace emit kind=note reason=x
[ "$RC" = 0 ] && grep -q unconfigured "$SCRATCH/err" && ! wrote &&
	pass "it says unconfigured, writes nothing and exits 0" ||
	fail "the older program no longer shows the gap this suite is about — $(said)"

banner "Through the forward, an older program names the version gap"
for env in "$CONF" "$CONF TRACE_QUIET=1" "TRACE_DIR=$TD" "$CONF TRACE_KINDS=note"; do
	run old "$env" sh scripts/trace.sh emit kind=note reason=x
	label=$(printf '%s' "$env" | sed "s#$SCRATCH/##g")
	names_the_gap && pass "emit ($label): exit $RC, one line, nothing written" ||
		fail "emit ($label) did not name the gap — $(said)"
done
# The consumer's shape: the policy file beside the script, no variable set.
cp "$SCRATCH/configured.sh" "$FX/scripts/trace.config.sh"
run old "HOME=$SCRATCH/home" sh scripts/trace.sh emit kind=note reason=x
names_the_gap && pass "emit (scripts/trace.config.sh names the directory): exit $RC, one line, nothing written" ||
	fail "emit under the project's own policy file did not name the gap — $(said)"
run old "HOME=$SCRATCH/home" sh -c 'cd scripts && sh trace.sh emit kind=note reason=x'
names_the_gap && pass "and when called by its bare name from inside scripts/" ||
	fail "emit called as trace.sh from inside scripts/ did not name the gap — $(said)"
cp "$ROOT/scripts/trace.config.sh" "$FX/scripts/trace.config.sh"
kinds=$(sed -n "s/^TRACE_KINDS='\(.*\)'\$/\1/p" "$ROOT/scripts/trace.sh")
missed=
[ -n "$kinds" ] || missed=' (no TRACE_KINDS line read)'
for kind in $kinds; do
	run old "$CONF" sh scripts/trace.sh emit "kind=$kind" reason=x
	names_the_gap || missed="$missed $kind"
done
[ -z "$missed" ] && pass "and for every kind of the table" || fail "these kinds did not name the gap:$missed"

banner "No other subcommand passes on an older program, or calls the trace unconfigured"
for args in 'begin implement' 'end x' 'show pr:#1' 'summary' 'verify' 'dir' 'runs' 'id' 'blob -'; do
	# shellcheck disable=SC2086
	run old "$CONF" sh scripts/trace.sh $args
	[ "$RC" -ne 0 ] && [ -s "$SCRATCH/err" ] && ! grep -q 'unconfigured' "$SCRATCH/err" &&
		pass "trace.sh $args: exit $RC, said on stderr" || fail "trace.sh $args — $(said)"
done

banner "An unconfigured trace needs nothing of the program, older or not"
run old "TRACE_QUIET=1" sh scripts/trace.sh emit kind=note reason=x
[ "$RC" = 0 ] && [ ! -s "$SCRATCH/out" ] && [ ! -s "$SCRATCH/err" ] &&
	pass "emit on the older program: silent, exit 0" || fail "an unconfigured emit on the older program — $(said)"
for args in 'emit kind=note reason=x' 'begin implement'; do
	# shellcheck disable=SC2086
	run new "TRACE_QUIET=1" sh scripts/trace.sh $args
	[ "$RC" = 0 ] && [ ! -s "$SCRATCH/out" ] && [ ! -s "$SCRATCH/err" ] &&
		pass "$args on the current program: silent, exit 0" || fail "an unconfigured $args on the current program — $(said)"
done

banner "A current program is untouched"
run new "$CONF" sh scripts/trace.sh emit kind=note reason=x
[ "$RC" = 0 ] && [ ! -s "$SCRATCH/out" ] && [ ! -s "$SCRATCH/err" ] && grep -q '"kind":"note"' "$TD"/events/*.jsonl &&
	pass "a configured emit writes its event, exit 0, nothing said" || fail "a configured emit — $(said)"
run new "$CONF" sh scripts/trace.sh emit kind=bogus
[ "$RC" = 2 ] && grep -q 'session\.start' "$SCRATCH/err" && ! grep -q 'older than' "$SCRATCH/err" &&
	pass "an unknown kind is refused with the file's own table" || fail "an unknown kind — $(said)"

banner "The port inventory holds the handed table"
INVFX="$SCRATCH/invfx"
inventory() {
	rm -rf "$INVFX"
	mkdir -p "$INVFX/scripts"
	git -C "$INVFX" init -q -b main
	cp "$1" "$INVFX/scripts/trace.sh"
	printf 'scripts/trace.sh 2 rust\n' >"$INVFX/scripts/port-inventory.kit.txt"
	sh "$ROOT/scripts/port-inventory.kit.sh" "$INVFX" 2>&1
}
out=$(inventory "$ROOT/scripts/trace.sh") && [ -z "$out" ] &&
	pass "this tree's trace.sh is the forward" || fail "this tree's trace.sh is refused: $out"
sed 's/TRACE_KINDS="none/TRACE_KINDS="/' "$ROOT/scripts/trace.sh" >"$SCRATCH/edited.sh"
if cmp -s "$ROOT/scripts/trace.sh" "$SCRATCH/edited.sh"; then
	fail "the edit changed nothing, so this case proves nothing"
else
	out=$(inventory "$SCRATCH/edited.sh")
	[ "$out" = 'sh-body: scripts/trace.sh' ] && pass "another text there is named sh-body" ||
		fail "an edited handed table was not named: $out"
fi

[ ! -e "$SCRATCH/agent-calls" ] && pass "no agent CLI was called" || fail "an agent CLI was called: $(head -1 "$SCRATCH/agent-calls")"

t_done "forward-version-gap"
