#!/bin/sh
# tests/nudge-off.test.sh — the release nudge never reaches the real forge
# from a suite, and reaches it only for release metadata (PRD-17, T-109).
#
# tests/nudge.test.sh holds the nudge itself against a local file:// feed.
# This suite holds what keeps every OTHER run honest:
#
# - AGENTIC_SDLC_FEED=off turns the feed check off: no fetch, no line, no
#   remembered day — and the post-merge offer is off with it;
# - tests/lib.sh sets AGENTIC_SDLC_FEED=off for every suite, whatever the
#   caller's environment holds, so a suite that runs the program, the
#   landing script or a bootstrapped project's hooks without naming a feed
#   never reaches the network;
# - with AGENTIC_SDLC_FEED unset, the feed is the kit's latest-release answer
#   on the forge, fetched once with curl — release metadata only, never the
#   asset it names (distribution/R12). A stub curl, first on PATH, stands in
#   for the forge and logs every call; nothing here reaches the network;
# - an unreachable feed still spends the day's check: a second command the
#   same day fetches nothing, even once the feed answers again (T-109, A2-5).
#
# Kit-only: bootstrap.sh's KIT_ONLY list deletes it, like every suite.
#
# Usage: sh tests/nudge-off.test.sh

set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
. "$ROOT/tests/lib.sh"
cd "$ROOT" || exit 2
t_init

DEFAULT_FEED='https://api.github.com/repos/agranado2k/agentic-sdlc/releases/latest'

# --- the harness --------------------------------------------------------------
banner "tests/lib.sh turns the feed off for every suite"
# $0 is a path under tests/, as a suite's is: lib.sh finds the kit from it.
t_exec env AGENTIC_SDLC_FEED="$DEFAULT_FEED" sh -c '. "$1/tests/lib.sh" && printf %s "$AGENTIC_SDLC_FEED"' "$ROOT/tests/probe" "$ROOT"
expect_out_is off "a suite sees AGENTIC_SDLC_FEED=off even when its caller named a feed"
t_exec env -u AGENTIC_SDLC_FEED sh -c '. "$1/tests/lib.sh" && sh -c "printf %s \"\$AGENTIC_SDLC_FEED\""' "$ROOT/tests/probe" "$ROOT"
expect_out_is off "and exports it, so the programs a suite runs see it too"

# --- the program --------------------------------------------------------------
banner "Build the agentic-sdlc program from this tree"
if BIN=$(t_build_program "$ROOT" "$SCRATCH/build.log"); then
	pass "built $BIN"
else
	fail "$BIN"
	BIN=''
fi
MINE=$(sed -n 's/^shared-layer:[[:space:]]*\([0-9][0-9.]*[0-9]\)[[:space:]]*$/\1/p' "$ROOT/VERSION" | head -1)

# The stub forge: a curl that logs its arguments and answers with a newer
# release whose asset is a file a fetch of code would have to read — or, with
# STUB_UNREACHABLE=1, logs them and fails as curl does on a host it cannot
# resolve.
STUB="$SCRATCH/stub"
CALLS="$SCRATCH/curl.calls"
mkdir -p "$STUB"
cat >"$STUB/curl" <<EOF
#!/bin/sh
printf '%s\n' "\$*" >>"$CALLS"
[ "\${STUB_UNREACHABLE:-0}" = 1 ] && exit 6
printf '{"tag_name": "v999.0.0", "assets": [{"browser_download_url": "https://example.invalid/agentic-sdlc"}]}\n'
EOF
chmod +x "$STUB/curl"
PLAIN="$SCRATCH/plain"
mkdir -p "$PLAIN"

# run <name> <feed|-> <args…> — the program in a plain directory with a home
# of its own and the stub curl first on PATH; `-` leaves AGENTIC_SDLC_FEED
# unset.
HOMEDIR=''
run() {
	HOMEDIR="$SCRATCH/home-$1"
	mkdir -p "$HOMEDIR"
	_r_feed=$2
	shift 2
	: >"$CALLS"
	if [ -z "$BIN" ]; then
		T_OUT='' T_ERR='no program' T_STATUS=127
		return 0
	fi
	if [ "$_r_feed" = - ]; then
		t_exec env -u AGENTIC_SDLC_FEED PATH="$STUB:$PATH" HOME="$HOMEDIR" XDG_STATE_HOME="$HOMEDIR/state" \
			AGENTIC_SDLC_TODAY=2026-09-01 sh -c 'cd "$1" && shift && exec "$@"' _ "$PLAIN" "$BIN" "$@" </dev/null
	else
		t_exec env AGENTIC_SDLC_FEED="$_r_feed" PATH="$STUB:$PATH" HOME="$HOMEDIR" XDG_STATE_HOME="$HOMEDIR/state" \
			AGENTIC_SDLC_TODAY=2026-09-01 sh -c 'cd "$1" && shift && exec "$@"' _ "$PLAIN" "$BIN" "$@" </dev/null
	fi
}
calls() { grep -c . "$CALLS" | tr -d ' '; }

banner "AGENTIC_SDLC_FEED=off turns the feed check off"
run off off version
expect_status 0 "version exits 0 with the feed off"
expect_out_is "agentic-sdlc $MINE" "and prints its version"
[ -z "$T_ERR" ] && pass "the feed off prints nothing on stderr" || fail "the feed off printed '$T_ERR'"
[ "$(calls)" = 0 ] && pass "the feed off fetches nothing" || fail "the feed off fetched: $(cat "$CALLS")"
[ -z "$(find "$HOMEDIR" -type f)" ] && pass "the feed off remembers no day" ||
	fail "the feed off wrote: $(find "$HOMEDIR" -type f | tr '\n' ' ')"
run off-merge off after-merge
expect_status 0 "after-merge exits 0 with the feed off"
[ -z "$T_ERR$T_OUT" ] && [ "$(calls)" = 0 ] && pass "after-merge with the feed off fetches nothing and offers nothing" ||
	fail "after-merge with the feed off: stderr '$T_ERR', calls $(calls)"
run empty '' version
[ -z "$T_ERR" ] && [ "$(calls)" = 0 ] && pass "an empty AGENTIC_SDLC_FEED is off too" ||
	fail "an empty AGENTIC_SDLC_FEED fetched or printed: '$T_ERR', calls $(calls)"

banner "With no AGENTIC_SDLC_FEED, the feed is the forge's latest release — metadata only"
run default - version
expect_status 0 "version exits 0 on the default feed"
expect_out_is "agentic-sdlc $MINE" "its stdout is the command's own"
[ "$(calls)" = 1 ] && grep -qF "$DEFAULT_FEED" "$CALLS" &&
	pass "one fetch, of the forge's latest-release answer" ||
	fail "expected one curl call naming $DEFAULT_FEED, got: $(cat "$CALLS")"
grep -q 'example.invalid' "$CALLS" && fail "the check fetched the release's asset — code, not metadata" ||
	pass "the asset the release names is never fetched"
_t_has "$T_ERR" '999.0.0' && _t_has "$T_ERR" 'agentic-sdlc update'
_t_expect $? "the default feed's newer release nudges" "expected a nudge naming 999.0.0"

banner "after-merge checks whatever the day"
run merge-day "file://$SCRATCH/none.json" version
run merge-day - after-merge
[ "$(calls)" = 1 ] && _t_has "$T_ERR" 'agentic-sdlc update' &&
	pass "after-merge fetches and offers on a day already checked" ||
	fail "after-merge on a checked day: calls $(calls), stderr '$T_ERR'"
run merge-day - version
[ "$(calls)" = 0 ] && [ -z "$T_ERR" ] && pass "and a command after it the same day checks no more" ||
	fail "a command after after-merge the same day: calls $(calls), stderr '$T_ERR'"

banner "An unreachable feed still spends the day's check"
export STUB_UNREACHABLE=1
run unreachable - version
unset STUB_UNREACHABLE
expect_status 0 "version exits 0 on an unreachable feed"
[ "$(calls)" = 1 ] && [ -z "$T_ERR" ] && pass "the unreachable feed is asked once, and nothing is printed" ||
	fail "the unreachable feed: calls $(calls), stderr '$T_ERR'"
run unreachable - version
[ "$(calls)" = 0 ] && [ -z "$T_ERR" ] &&
	pass "a second command the same day fetches nothing, though the feed now answers" ||
	fail "a second command after an unreachable feed fetched again: calls $(calls), stderr '$T_ERR'"

t_done "the release nudge stays off the network in a suite"
