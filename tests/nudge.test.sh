#!/bin/sh
# tests/nudge.test.sh — the `agentic-sdlc` program nudges once a day, and
# after each merge, when a newer release exists (PRD-17, T-109).
#
# The suite drives the BUILT program, and the shipped post-merge hook, from
# the outside: their standard streams, their exit status, and what is on disk
# afterwards. It holds five requirements of the distribution spec:
#
# - distribution/R12: on a day the program has not checked the release feed,
#   a kit command checks it and, on a newer release, prints ONE line on stderr
#   naming both versions and `agentic-sdlc update` — and says nothing when the
#   feed's release is the program's own or older;
# - distribution/R13: at most one check per calendar day — a second command
#   the same day prints no nudge, even when the feed has moved since;
# - distribution/R14: an unreachable feed prints nothing about releases, and
#   the command's stdout and exit status are what they would have been;
# - distribution/R15: a project whose shared layer (its VERSION) is newer than
#   the program gets one warning naming both versions;
# - distribution/R24: after a merge lands on the project's default branch, the
#   shipped post-merge hook has the program check the feed whatever the day,
#   and offer `agentic-sdlc update`, changing nothing. The landing script's
#   half of R24 is tests/land.test.sh's section 27 ("R24
#   the-landing-script-offers-update-after-a-landing"), beside its stub forge.
#
# THE SEAMS (no suite reaches the network — PRD-17 §8):
#
# - AGENTIC_SDLC_FEED — the release feed's URL. Here it is a `file://` URL of
#   a local JSON document shaped like the forge's latest-release answer:
#   `{"tag_name":"v999.0.0", …}`. A file that is not there, or a refused
#   loopback port, is an unreachable feed. The document also names a release
#   asset; the check downloads release metadata only, never code.
# - AGENTIC_SDLC_TODAY — the injectable clock: the calendar day, YYYY-MM-DD,
#   the program takes for today.
# - HOME and XDG_STATE_HOME / XDG_CACHE_HOME / XDG_CONFIG_HOME — pointed into
#   this suite's scratch for every run, so whatever the program remembers
#   about the day's check lives there and nowhere on the machine.
#
# The program is built here, from this tree, with cargo, as
# tests/program.test.sh builds it: no cargo, or a failed build, FAILS every
# test naming why — never a skip.
#
# Kit-only: bootstrap.sh's KIT_ONLY list deletes it, like every suite.
#
# Usage: sh tests/nudge.test.sh

set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
. "$ROOT/tests/lib.sh"
cd "$ROOT" || exit 2
t_init

# --- the program --------------------------------------------------------------
BIN=''
BUILD_WHY=''
build_program() {
	if ! command -v cargo >/dev/null 2>&1; then
		BUILD_WHY='the agentic-sdlc program is absent: cargo is not on PATH, so this suite cannot build it'
		return 1
	fi
	if ! cargo build --release --quiet --bin agentic-sdlc --manifest-path "$ROOT/Cargo.toml" \
		>"$SCRATCH/build.log" 2>&1; then
		BUILD_WHY="the agentic-sdlc program did not build: $(tail -5 "$SCRATCH/build.log" | tr '\n' ' ')"
		return 1
	fi
	_bp_target=$(cargo metadata --no-deps --format-version 1 --manifest-path "$ROOT/Cargo.toml" 2>/dev/null |
		sed -n 's/.*"target_directory":"\([^"]*\)".*/\1/p' | head -1)
	if [ -z "$_bp_target" ] || [ ! -x "$_bp_target/release/agentic-sdlc" ]; then
		BUILD_WHY="the build succeeded but no executable agentic-sdlc is at '${_bp_target:-?}/release/agentic-sdlc'"
		return 1
	fi
	BIN="$_bp_target/release/agentic-sdlc"
}

banner "Build the agentic-sdlc program from this tree"
if build_program; then
	pass "built $BIN"
else
	fail "$BUILD_WHY"
fi

# The program's own version: VERSION's shared-layer line (distribution/R3).
MINE=$(sed -n 's/^shared-layer:[[:space:]]*\([0-9][0-9.]*[0-9]\)[[:space:]]*$/\1/p' "$ROOT/VERSION" | head -1)
[ -n "$MINE" ] && pass "VERSION names shared-layer $MINE, the program's version" ||
	fail "VERSION names no shared-layer version — nothing to compare a release against"

# A copy of the program on a PATH directory of its own, for the hook to find.
PROGDIR="$SCRATCH/progbin"
mkdir -p "$PROGDIR"
[ -z "$BIN" ] || cp "$BIN" "$PROGDIR/agentic-sdlc"

# --- the fixtures -------------------------------------------------------------
NEWER='999.0.0'
NEWEST='999.1.0'
FEED_FILE="$SCRATCH/feed/latest.json"
FEED="file://$FEED_FILE"
OFFLINE="file://$SCRATCH/feed/not-there.json"
REFUSED='http://127.0.0.1:9/releases/latest'
mkdir -p "$SCRATCH/feed" "$SCRATCH/asset"
# The asset the document names: a check that downloaded code would read it.
printf 'not a program\n' >"$SCRATCH/asset/agentic-sdlc-linux-x86_64"

# feed_at <version> — the feed's latest release is v<version>.
feed_at() {
	printf '{"tag_name":"v%s","name":"v%s","draft":false,"prerelease":false,"assets":[{"name":"agentic-sdlc-linux-x86_64","browser_download_url":"file://%s"}]}\n' \
		"$1" "$1" "$SCRATCH/asset/agentic-sdlc-linux-x86_64" >"$FEED_FILE"
}

# fresh_home <name> — a home of its own, so the day's check starts unmade.
HOMEDIR=''
fresh_home() {
	HOMEDIR="$SCRATCH/home-$1"
	mkdir -p "$HOMEDIR/state" "$HOMEDIR/cache" "$HOMEDIR/config"
}

# prog <feed> <day> <dir> <args…> — run the program in <dir> as of <day>,
# reading <feed>, remembering into the current home; streams and status in
# T_OUT, T_ERR, T_STATUS.
prog() {
	_p_feed=$1 _p_day=$2 _p_dir=$3
	shift 3
	if [ -z "$BIN" ]; then
		T_OUT='' T_ERR="$BUILD_WHY" T_STATUS=127
		return 0
	fi
	t_exec env HOME="$HOMEDIR" XDG_STATE_HOME="$HOMEDIR/state" XDG_CACHE_HOME="$HOMEDIR/cache" \
		XDG_CONFIG_HOME="$HOMEDIR/config" AGENTIC_SDLC_FEED="$_p_feed" AGENTIC_SDLC_TODAY="$_p_day" \
		sh -c 'cd "$1" && shift && exec "$@"' _ "$_p_dir" "$BIN" "$@" </dev/null
}

# err_lines — how many non-empty lines the last run printed on stderr.
err_lines() { printf '%s\n' "$T_ERR" | grep -c .; }

# expect_quiet_err <label> — the last run printed nothing on stderr.
expect_quiet_err() {
	[ -z "$T_ERR" ]
	_t_expect $? "$1" "stderr should be empty"
}

# expect_nudge <newer> <label> — the last run printed exactly one stderr line,
# naming <newer>, the program's own version and `agentic-sdlc update`.
expect_nudge() {
	[ "$(err_lines)" = 1 ] && _t_has "$T_ERR" "$1" && _t_has "$T_ERR" "$MINE" &&
		_t_has "$T_ERR" 'agentic-sdlc update'
	_t_expect $? "$2" "expected one stderr line naming $1, $MINE and 'agentic-sdlc update'"
}

# A plain directory, no project: the program's own version is all there is.
PLAIN="$SCRATCH/plain"
mkdir -p "$PLAIN"

# The baseline: what `agentic-sdlc version` prints when no check is made —
# its second run on a day already checked against a feed with nothing newer.
fresh_home baseline
feed_at "$MINE"
prog "$FEED" 2026-01-01 "$PLAIN" version
prog "$FEED" 2026-01-01 "$PLAIN" version
BASE_OUT=$T_OUT
BASE_STATUS=$T_STATUS
[ "$BASE_STATUS" = 0 ] && [ -n "$BASE_OUT" ] && pass "the baseline: agentic-sdlc version exits 0 and prints its version" ||
	fail "the baseline run failed: status $BASE_STATUS, stdout '$BASE_OUT', stderr '$T_ERR'"

# --- R12 ----------------------------------------------------------------------
banner "R12 nudges-once-on-a-newer-release-naming-both-versions"
fresh_home r12
feed_at "$NEWER"
prog "$FEED" 2026-03-02 "$PLAIN" version
expect_nudge "$NEWER" "R12: the day's first command on a newer release prints one nudge line on stderr"
expect_out_is "$BASE_OUT" "R12: its stdout is the command's own, unchanged by the nudge"
expect_status "$BASE_STATUS" "R12: its exit status is the command's own"

fresh_home r12-same
feed_at "$MINE"
prog "$FEED" 2026-03-02 "$PLAIN" version
expect_quiet_err "R12: a feed whose latest release is the program's own version prints nothing"
expect_out_is "$BASE_OUT" "R12: and stdout is unchanged"

fresh_home r12-older
feed_at '0.0.1'
prog "$FEED" 2026-03-02 "$PLAIN" version
expect_quiet_err "R12: a feed whose latest release is older than the program prints nothing"

# A failing command keeps its own failure: outside any git repository,
# bootstrap refuses. Its stdout, status and own stderr lines are what a run
# with no check gives; at most a nudge line is added.
fresh_home r12-fail
feed_at "$MINE"
prog "$FEED" 2026-03-02 "$PLAIN" bootstrap
prog "$FEED" 2026-03-02 "$PLAIN" bootstrap
FAIL_OUT=$T_OUT FAIL_ERR=$T_ERR FAIL_STATUS=$T_STATUS
[ "$FAIL_STATUS" != 0 ] && pass "R12: the failing command's baseline exits $FAIL_STATUS" ||
	fail "R12: bootstrap outside a git repository exited 0 — the failing-command case is vacuous"
feed_at "$NEWER"
prog "$FEED" 2026-03-03 "$PLAIN" bootstrap
expect_status "$FAIL_STATUS" "R12: a failing command's exit status is unchanged on a nudge day"
expect_out_is "$FAIL_OUT" "R12: a failing command's stdout is unchanged on a nudge day"
[ "$(printf '%s\n' "$T_ERR" | grep -vF 'agentic-sdlc update')" = "$FAIL_ERR" ] &&
	pass "R12: a failing command's own stderr is unchanged, a nudge line at most added" ||
	fail "R12: a failing command's own stderr changed on a nudge day: '$T_ERR' (baseline '$FAIL_ERR')"

# --- R13 ----------------------------------------------------------------------
banner "R13 checks-the-feed-at-most-once-a-calendar-day"
fresh_home r13
feed_at "$NEWER"
prog "$FEED" 2026-04-10 "$PLAIN" version
expect_nudge "$NEWER" "R13: the day's first command nudges"
prog "$FEED" 2026-04-10 "$PLAIN" version
expect_quiet_err "R13: a second command the same day prints no nudge"
expect_out_is "$BASE_OUT" "R13: and its stdout is unchanged"
# The feed moves on the same day: no second check, so no second nudge.
feed_at "$NEWEST"
prog "$FEED" 2026-04-10 "$PLAIN" version
expect_quiet_err "R13: the feed moving the same day prints nothing — the day's one check is spent"
# The next calendar day checks again, and sees the newest release.
prog "$FEED" 2026-04-11 "$PLAIN" version
expect_nudge "$NEWEST" "R13: the next calendar day checks again and nudges for the newest release"
prog "$FEED" 2026-04-11 "$PLAIN" version
expect_quiet_err "R13: and that day's second command is quiet again"

# --- R14 ----------------------------------------------------------------------
banner "R14 an-unreachable-feed-prints-nothing-and-changes-nothing"
fresh_home r14-missing
prog "$OFFLINE" 2026-05-20 "$PLAIN" version
expect_quiet_err "R14: a feed that is not there prints nothing about releases"
expect_out_is "$BASE_OUT" "R14: stdout is the command's own"
expect_status "$BASE_STATUS" "R14: the exit status is the command's own"

fresh_home r14-refused
prog "$REFUSED" 2026-05-20 "$PLAIN" version
expect_quiet_err "R14: a feed whose host refuses the connection prints nothing about releases"
expect_out_is "$BASE_OUT" "R14: stdout is the command's own"
expect_status "$BASE_STATUS" "R14: the exit status is the command's own"

fresh_home r14-fail
prog "$OFFLINE" 2026-05-20 "$PLAIN" bootstrap
expect_status "$FAIL_STATUS" "R14: a failing command offline keeps its exit status"
expect_out_is "$FAIL_OUT" "R14: a failing command offline keeps its stdout"
[ "$T_ERR" = "$FAIL_ERR" ] && pass "R14: a failing command offline prints its own stderr and nothing else" ||
	fail "R14: a failing command offline printed '$T_ERR', not its own '$FAIL_ERR'"

# --- R15 ----------------------------------------------------------------------
banner "R15 warns-once-when-the-project-shared-layer-is-newer"
# project <dir> <version> — a git repository whose VERSION is at <version>.
project() {
	mkdir -p "$1"
	t_git_identity "$1" "Nudge Suite" "nudge@example.invalid"
	printf '# the shared-layer manifest\nshared-layer: %s\n\nfiles:\n' "$2" >"$1/VERSION"
}
AHEAD="$SCRATCH/project-ahead"
project "$AHEAD" "$NEWER"
fresh_home r15
feed_at "$MINE"
prog "$FEED" 2026-06-01 "$AHEAD" version
[ "$(err_lines)" = 1 ] && _t_has "$T_ERR" "$NEWER" && _t_has "$T_ERR" "$MINE"
_t_expect $? "R15: a project at shared layer $NEWER, newer than the program's $MINE, gets one warning naming both" \
	"expected one stderr line naming $NEWER and $MINE"
expect_out_is "$BASE_OUT" "R15: the warning leaves stdout unchanged"
expect_status "$BASE_STATUS" "R15: and the exit status"

CURRENT="$SCRATCH/project-current"
project "$CURRENT" "$MINE"
fresh_home r15-current
prog "$FEED" 2026-06-01 "$CURRENT" version
expect_quiet_err "R15: a project at the program's own shared layer gets no warning"

BEHIND="$SCRATCH/project-behind"
project "$BEHIND" '0.0.1'
fresh_home r15-behind
prog "$FEED" 2026-06-01 "$BEHIND" version
expect_quiet_err "R15: a project at an older shared layer gets no warning"

# --- R24 ----------------------------------------------------------------------
banner "R24 after-a-merge-on-the-default-branch-the-hook-offers-update"
# A project bootstrapped from this tree, as a consumer has it: the hooks it
# ships, wired by bootstrap. Its origin is a bare repository whose default
# branch is main; a second clone stands in for the forge, landing merges there.
CONSUMER="$SCRATCH/r24/project"
ORIGIN="$SCRATCH/r24/origin.git"
FORGE="$SCRATCH/r24/forge"
t_kit_tree "$ROOT" "$CONSUMER"
t_git_identity "$CONSUMER" "Nudge Suite" "nudge@example.invalid"
git -C "$CONSUMER" add -A >/dev/null
(cd "$CONSUMER" && sh bootstrap.sh --no-dogfood --no-agents --no-trace 'Demo Project' 'A nudge fixture.' \
	</dev/null >"$SCRATCH/r24-bootstrap.log" 2>&1) ||
	{ fail "R24: sh bootstrap.sh failed on the consumer fixture"; sed 's/^/        | /' "$SCRATCH/r24-bootstrap.log"; }
[ -x "$CONSUMER/.githooks/post-merge" ] && pass "R24: the bootstrapped project ships an executable .githooks/post-merge" ||
	fail "R24: the bootstrapped project ships no executable .githooks/post-merge"
[ "$(git -C "$CONSUMER" config core.hooksPath)" = .githooks ] && pass "R24: bootstrap wires core.hooksPath to .githooks" ||
	fail "R24: bootstrap left core.hooksPath at '$(git -C "$CONSUMER" config core.hooksPath)'"
# The fixture's own commits are made with no hooks: they set the scene.
nohooks() { git -c core.hooksPath=/dev/null "$@"; }
git -C "$CONSUMER" add -A >/dev/null
nohooks -C "$CONSUMER" commit -q -m 'chore: bootstrap the project' >/dev/null
git init -q --bare -b main "$ORIGIN"
git -C "$CONSUMER" remote add origin "$ORIGIN"
nohooks -C "$CONSUMER" push -q origin main 2>/dev/null
git -C "$CONSUMER" fetch -q origin
git -C "$CONSUMER" remote set-head origin main >/dev/null
git -C "$CONSUMER" branch -q --set-upstream-to=origin/main main
git clone -q "$ORIGIN" "$FORGE" 2>/dev/null
t_git_identity "$FORGE" "Forge" "forge@example.invalid" 2>/dev/null

# land_on_forge <name> — a feature branch merged into main on the forge, and
# pushed: the merge a pull request's landing makes.
land_on_forge() {
	nohooks -C "$FORGE" checkout -q -b "feat/$1" origin/main 2>/dev/null
	printf '%s\n' "$1" >"$FORGE/$1.txt"
	git -C "$FORGE" add "$1.txt"
	nohooks -C "$FORGE" commit -q -m "feat: $1"
	nohooks -C "$FORGE" checkout -q main 2>/dev/null
	nohooks -C "$FORGE" merge -q --no-ff -m "Merge feat/$1" "feat/$1"
	nohooks -C "$FORGE" push -q origin main 2>/dev/null
}

# path_without_program — PATH with every directory holding an agentic-sdlc
# removed, so only the copy this suite puts first is ever found.
path_without_program() {
	_pw_out=''
	_pw_ifs=$IFS
	IFS=:
	for _pw_d in $PATH; do
		[ -n "$_pw_d" ] && [ ! -e "$_pw_d/agentic-sdlc" ] && _pw_out="${_pw_out:+$_pw_out:}$_pw_d"
	done
	IFS=$_pw_ifs
	printf '%s\n' "$_pw_out"
}
BARE_PATH=$(path_without_program)

# pull <feed> <day> [<path>] — the developer takes the landed merge onto
# main: `git pull` in the project, its hooks live, as of <day>; both streams
# in T_OUT and T_ERR together, as a terminal shows them.
pull() {
	_pl_path=${3:-$PROGDIR:$BARE_PATH}
	t_exec env PATH="$_pl_path" HOME="$HOMEDIR" XDG_STATE_HOME="$HOMEDIR/state" XDG_CACHE_HOME="$HOMEDIR/cache" \
		XDG_CONFIG_HOME="$HOMEDIR/config" AGENTIC_SDLC_FEED="$1" AGENTIC_SDLC_TODAY="$2" \
		sh -c 'git -C "$1" pull --ff-only 2>&1' _ "$CONSUMER" </dev/null
}

# snapshot — what "changing nothing" is judged on: every ref, the status,
# the program's bytes.
snapshot() {
	{
		git -C "$CONSUMER" for-each-ref --format='%(refname) %(objectname)' refs/heads refs/tags
		git -C "$CONSUMER" status --porcelain
		cksum <"$PROGDIR/agentic-sdlc" 2>/dev/null
	} >"$1"
}

fresh_home r24
feed_at "$NEWER"
# The day's check is spent before the merge: the offer must not wait for
# tomorrow.
prog "$FEED" 2026-07-14 "$CONSUMER" version
prog "$FEED" 2026-07-14 "$CONSUMER" version
expect_quiet_err "R24: the day's check is spent before the merge — the next command is quiet"
land_on_forge first
snapshot "$SCRATCH/r24-before"
pull "$FEED" 2026-07-14
expect_status 0 "R24: git pull exits 0 with the hook live"
[ "$(git -C "$CONSUMER" rev-parse HEAD)" = "$(git -C "$ORIGIN" rev-parse main)" ] &&
	pass "R24: the merge landed on the project's main" ||
	fail "R24: the project's main is not at origin's main after the pull"
expect_out_has 'agentic-sdlc update' "R24: after the merge, the same day, the program offers 'agentic-sdlc update'"
expect_out_has "$NEWER" "R24: the offer names the newer release, $NEWER"
snapshot "$SCRATCH/r24-after"
git -C "$CONSUMER" for-each-ref --format='%(refname) %(objectname)' refs/heads refs/tags >"$SCRATCH/r24-refs"
# Only main moved, and only to the landed merge: no branch made, nothing
# staged or written, the program's bytes the same.
sed '/^refs\/heads\/main /d' "$SCRATCH/r24-before" >"$SCRATCH/r24-before.rest"
sed '/^refs\/heads\/main /d' "$SCRATCH/r24-after" >"$SCRATCH/r24-after.rest"
cmp -s "$SCRATCH/r24-before.rest" "$SCRATCH/r24-after.rest" &&
	pass "R24: the offer changed nothing — no branch, no working change, the program untouched" ||
	{ fail "R24: something besides main changed with the offer"; diff "$SCRATCH/r24-before.rest" "$SCRATCH/r24-after.rest" | sed 's/^/        > /'; }

fresh_home r24-current
feed_at "$MINE"
land_on_forge second
pull "$FEED" 2026-07-14
expect_status 0 "R24: git pull exits 0 when nothing is newer"
expect_out_lacks 'agentic-sdlc update' "R24: a merge with no newer release offers nothing"

fresh_home r24-offline
land_on_forge third
pull "$OFFLINE" 2026-07-14
expect_status 0 "R24: git pull exits 0 with the feed unreachable"
expect_out_lacks 'agentic-sdlc update' "R24: an unreachable feed after a merge offers nothing"

fresh_home r24-absent
feed_at "$NEWER"
land_on_forge fourth
pull "$FEED" 2026-07-14 "$BARE_PATH"
expect_status 0 "R24: git pull exits 0 when the program is not installed"
[ "$(git -C "$CONSUMER" rev-parse HEAD)" = "$(git -C "$ORIGIN" rev-parse main)" ] &&
	pass "R24: and the merge still lands" || fail "R24: the merge did not land with the program absent"

# A merge on a branch that is not the default branch offers nothing.
fresh_home r24-branch
feed_at "$NEWER"
land_on_forge fifth
nohooks -C "$CONSUMER" checkout -q -b feat/local HEAD~1 2>/dev/null
printf 'local\n' >"$CONSUMER/local.txt"
git -C "$CONSUMER" add local.txt
nohooks -C "$CONSUMER" commit -q -m 'feat: local'
nohooks -C "$CONSUMER" fetch -q origin
t_exec env PATH="$PROGDIR:$BARE_PATH" HOME="$HOMEDIR" XDG_STATE_HOME="$HOMEDIR/state" XDG_CACHE_HOME="$HOMEDIR/cache" \
	XDG_CONFIG_HOME="$HOMEDIR/config" AGENTIC_SDLC_FEED="$FEED" AGENTIC_SDLC_TODAY=2026-07-14 \
	sh -c 'git -C "$1" merge -q --no-edit origin/main 2>&1' _ "$CONSUMER" </dev/null
expect_status 0 "R24: merging main into a feature branch exits 0"
expect_out_lacks 'agentic-sdlc update' "R24: a merge on a branch that is not the default branch offers nothing"

t_done "the agentic-sdlc release nudge"
