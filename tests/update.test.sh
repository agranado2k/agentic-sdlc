#!/bin/sh
# tests/update.test.sh — `agentic-sdlc update` replaces the program on a
# person's yes, checking its checksum (PRD-17, T-110).
#
# The suite drives the BUILT program from the outside, the way a developer
# runs it in a project: its standard streams, its exit status, and what is on
# disk afterwards — the program's own file, the directory it sits in, the
# project's refs and working tree. It holds three requirements of the
# distribution spec:
#
# - distribution/R16: `update` prints the releases between the project's
#   version and the newest, their notes and their migrations, and changes
#   nothing — downloads nothing — before the developer answers `yes`;
# - distribution/R17: on `yes` it downloads the newest release's program for
#   this platform and `SHA256SUMS`, checks the one against the other, and
#   replaces ITSELF (the file it runs from) only when they match; a mismatch,
#   an unlisted file, a missing `SHA256SUMS` or a failed download replaces
#   nothing, leaves no staged file behind, and exits 1; and a feed naming a
#   download URL that is not https on the kit's own forge releases is refused
#   before anything is fetched;
# - distribution/R20: a project older than the first release that ships the
#   program gets the last release whose `UPDATING.md` recipe applies by hand,
#   named, and a stop (exit 1): nothing downloaded, nothing changed.
#
# Exit 1 is every answer but `yes` and every refusal, as install.sh's is; 2
# stays the usage error it is for every other command.
#
# THE SEAMS (no case reaches the network — PRD-17 §8):
#
# - AGENTIC_SDLC_RELEASES — the release feed `update` reads: the URL of a JSON
#   document shaped like the forge's list-releases answer, newest first, each
#   release with its `tag_name`, its `body` (the notes, a `## Migration`
#   section among them) and its `assets`. Here it is a `file://` URL of a
#   local file; a file that is not there is an unreachable feed. The nudge's
#   own feed stays off (tests/lib.sh sets AGENTIC_SDLC_FEED=off).
# - `curl` on PATH is tests/lib.sh's t_install_stubs stub — T-108's — serving
#   the newest release's files from a scratch directory for a URL holding
#   `releases/download/<STUB_TAG>/<file>`, logging `fetched <file>`; any other
#   URL fails and is logged. The feed names its assets by those forge URLs,
#   so every download the program makes is one the stub logs: "downloaded
#   nothing" is a log with no `fetched` line. STUB_OFFLINE=1 fails every URL.
# - HOME, the XDG directories and TMPDIR point into each case's scratch, so a
#   file the program stages anywhere it is told to put temporary files is
#   seen, and judged, after the run.
#
# The fake release feed holds releases N-1, N, N+1 and N+2 — 998.0.0,
# 999.0.0, 999.1.0 and 999.2.0 — and the project stands at N. The versions
# are far past any real release so that N is surely a release that ships
# the program; the pre-program project of R20 stands at 0.1.0, surely
# before it. The newest release's file for this host is a small sh program
# that prints its own version, so a replaced program is told from the old one
# by running it; the other three platforms' files are stand-ins.
#
# The program is built here, from this tree, with cargo (tests/lib.sh's
# t_build_program): no cargo, or a failed build, FAILS every test naming why —
# never a skip. Each case runs its own copy of it, in a directory of its own
# that is neither on PATH nor the install directory, so "replaces itself"
# means the file the program was started from.
#
# Kit-only: bootstrap.sh's KIT_ONLY list deletes it, like every suite.
#
# Usage: sh tests/update.test.sh

set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
. "$ROOT/tests/lib.sh"
cd "$ROOT" || exit 2
t_init

BASE_PATH=$PATH
PLATFORMS='linux-x86_64 linux-aarch64 macos-x86_64 macos-aarch64'

# --- the program --------------------------------------------------------------
banner "Build the agentic-sdlc program from this tree"
if BIN=$(t_build_program "$ROOT" "$SCRATCH/build.log"); then
	pass "built $BIN"
	BUILD_WHY=''
else
	BUILD_WHY=$BIN BIN=''
	fail "$BUILD_WHY"
fi

# --- the host -----------------------------------------------------------------
# host_platform — this machine's platform in the release's names, or nothing.
host_platform() {
	case "$(uname -s)" in
	Linux) _hp_os=linux ;;
	Darwin) _hp_os=macos ;;
	*) return 0 ;;
	esac
	case "$(uname -m)" in
	x86_64 | amd64) _hp_arch=x86_64 ;;
	aarch64 | arm64) _hp_arch=aarch64 ;;
	*) return 0 ;;
	esac
	printf '%s-%s\n' "$_hp_os" "$_hp_arch"
}
HOST=$(host_platform)
[ -n "$HOST" ] && pass "this host is $HOST, one of the four" ||
	fail "this host is none of the four platforms — the release has no program for it"
ASSET="agentic-sdlc-$HOST"

# sha256_of <file> — the file's SHA-256, hex.
sha256_of() {
	if command -v sha256sum >/dev/null 2>&1; then
		sha256sum "$1" | cut -d' ' -f1
	else
		shasum -a 256 "$1" | cut -d' ' -f1
	fi
}

# --- the fake release feed ----------------------------------------------------
OLDER='998.0.0'
N='999.0.0'
N1='999.1.0'
N2='999.2.0'
PRE='0.1.0'
TAG="v$N2"
FORGE='https://github.com/agranado2k/agentic-sdlc/releases/download'

# release_json <version> [<asset-base> [<sums-base>]] — one release of the
# list, its notes and its migration in the body, its four platform files and
# SHA256SUMS as assets: the platform files at <asset-base>/v<version>/, and
# SHA256SUMS at <sums-base>/v<version>/, both the forge's releases unless
# named. The notes hold an escaped quote, read back unescaped.
release_json() {
	_rj_files=${2:-$FORGE} _rj_sums=${3:-${2:-$FORGE}}
	printf '{"tag_name":"v%s","name":"v%s","draft":false,"prerelease":false,' "$1" "$1"
	printf '"body":"NOTES-%s: the \\"update\\" command learns a step.\\r\\n\\r\\n## Migration\\r\\n\\r\\nMIGRATION-%s rewrites the shared layer.\\r\\n",' "$1" "$1"
	printf '"assets":['
	for _rj_p in $PLATFORMS; do
		printf '{"name":"agentic-sdlc-%s","browser_download_url":"%s/v%s/agentic-sdlc-%s"},' "$_rj_p" "$_rj_files" "$1" "$_rj_p"
	done
	printf '{"name":"SHA256SUMS","browser_download_url":"%s/v%s/SHA256SUMS"}]}' "$_rj_sums" "$1"
}

# write_feed <file> [<asset-base> [<sums-base>]] — the feed of releases N-1
# to N+2, newest first, their files at those bases (release_json).
write_feed() {
	_wf_file=$1
	shift
	{
		printf '['
		release_json "$N2" "$@"
		printf ','
		release_json "$N1" "$@"
		printf ','
		release_json "$N" "$@"
		printf ','
		release_json "$OLDER" "$@"
		printf ']\n'
	} >"$_wf_file"
}

FEED_FILE="$SCRATCH/feed/releases.json"
FEED="file://$FEED_FILE"
OFFLINE="file://$SCRATCH/feed/not-there.json"
mkdir -p "$SCRATCH/feed"
write_feed "$FEED_FILE"

# make_release <dir> — the newest release's four platform files and
# SHA256SUMS. The host's file is the NEW program: an sh script printing the
# newest version and exiting 0, whatever it is asked.
make_release() {
	mkdir -p "$1"
	for _mr_p in $PLATFORMS; do
		if [ "$_mr_p" = "$HOST" ]; then
			printf '#!/bin/sh\necho "agentic-sdlc %s"\nexit 0\n' "$N2" >"$1/agentic-sdlc-$_mr_p"
		else
			printf '#!/bin/sh\necho "stand-in for agentic-sdlc-%s"\nexit 97\n' "$_mr_p" >"$1/agentic-sdlc-$_mr_p"
		fi
		chmod +x "$1/agentic-sdlc-$_mr_p"
	done
	(cd "$1" && for _mr_p in $PLATFORMS; do
		printf '%s  agentic-sdlc-%s\n' "$(sha256_of "agentic-sdlc-$_mr_p")" "$_mr_p"
	done) >"$SCRATCH/sums.tmp"
	mv "$SCRATCH/sums.tmp" "$1/SHA256SUMS"
}
RELEASE="$SCRATCH/release"
make_release "$RELEASE"

# --- the stubs and the project ------------------------------------------------
STUBS="$SCRATCH/stubs"
t_install_stubs "$STUBS"

# project <dir> <version> — a git repository with one commit, its VERSION at
# <version>.
project() {
	mkdir -p "$1"
	t_git_identity "$1" "Update Suite" "update@example.invalid"
	printf '# the shared-layer manifest\nshared-layer: %s\n\nfiles:\n' "$2" >"$1/VERSION"
	printf 'a project\n' >"$1/README.md"
	git -C "$1" add -A >/dev/null
	git -c core.hooksPath=/dev/null -C "$1" commit -q -m 'chore: the project'
}
PROJECT="$SCRATCH/project"
project "$PROJECT" "$N"
PREPROJECT="$SCRATCH/project-pre"
project "$PREPROJECT" "$PRE"

# --- one update run -----------------------------------------------------------
# new_case <name> — a fresh case: its own copy of the built program in a
# directory of its own (PROGDIR/PROG), home, tmp, and an empty stub log.
new_case() {
	CASE="$SCRATCH/case-$1"
	PROGDIR="$CASE/opt/agentic-sdlc/bin"
	PROG="$PROGDIR/agentic-sdlc"
	LOG="$CASE/stub.log"
	mkdir -p "$PROGDIR" "$CASE/home/state" "$CASE/home/cache" "$CASE/home/config" "$CASE/tmp"
	[ -z "$BIN" ] || cp "$BIN" "$PROG"
	: >"$LOG"
}

# run_update <dir> <feed> <release-dir> [<answer>] — `agentic-sdlc update`
# from <dir>, its standard input the answer and a newline, or nothing at all
# when no answer is given. Streams and status in T_OUT, T_ERR, T_STATUS.
# STUB_OFFLINE in the caller's environment reaches the stub.
run_update() {
	_ru_dir=$1 _ru_feed=$2 _ru_rel=$3
	if [ "$#" -ge 4 ]; then
		printf '%s\n' "$4" >"$CASE/answer"
	else
		: >"$CASE/answer"
	fi
	if [ -z "$BIN" ]; then
		T_OUT='' T_ERR="$BUILD_WHY" T_STATUS=127
		return 0
	fi
	t_exec env PATH="$STUBS:$BASE_PATH" HOME="$CASE/home" XDG_STATE_HOME="$CASE/home/state" \
		XDG_CACHE_HOME="$CASE/home/cache" XDG_CONFIG_HOME="$CASE/home/config" TMPDIR="$CASE/tmp" \
		AGENTIC_SDLC_RELEASES="$_ru_feed" STUB_LOG="$LOG" STUB_RELEASE="$_ru_rel" STUB_TAG="$TAG" \
		STUB_OFFLINE="${STUB_OFFLINE:-0}" \
		sh -c 'cd "$1" && exec "$2" update <"$3"' _ "$_ru_dir" "$PROG" "$CASE/answer"
}

# snapshot <dir> <file> — what "changed nothing" is judged on: the program's
# bytes and mode, every name in its directory and in TMPDIR, and the
# project's refs, HEAD and status.
snapshot() {
	{
		echo "program:"
		cksum <"$PROG" 2>/dev/null
		ls -l "$PROG" 2>/dev/null | cut -c1-10
		echo "program dir:"
		ls -A "$PROGDIR"
		echo "tmp:"
		ls -A "$CASE/tmp"
		echo "project:"
		git -C "$1" for-each-ref --format='%(refname) %(objectname)'
		git -C "$1" rev-parse HEAD
		git -C "$1" status --porcelain --untracked-files=all
	} >"$2" 2>&1
}

# unchanged <dir> <before> <label> — the snapshot after the run is the one
# before it.
unchanged() {
	snapshot "$1" "$CASE/after"
	if cmp -s "$2" "$CASE/after"; then
		pass "$3 — the program, its directory, TMPDIR and the project are unchanged"
	else
		fail "$3 — something changed"
		diff "$2" "$CASE/after" | sed 's/^/        > /'
	fi
}

# fetched_nothing <label> — the stub logged no file of the release fetched.
fetched_nothing() {
	if grep -q '^fetched ' "$LOG"; then
		fail "$1 — downloaded $(grep '^fetched ' "$LOG" | sed 's/^fetched //' | tr '\n' ' ')"
	else
		pass "$1 — no file of the release was downloaded"
	fi
}

# old_program_runs <label> — the case's program is still the built one: its
# bytes are the build's, and it still answers `version` with its own.
old_program_runs() {
	if [ -n "$BIN" ] && cmp -s "$BIN" "$PROG"; then
		pass "$1 — the program's bytes are the old program's"
	else
		fail "$1 — the program at $PROG is not the old program"
	fi
	if [ -x "$PROG" ] && ! "$PROG" version 2>/dev/null | grep -qF "$N2"; then
		pass "$1 — the program still runs as the old one"
	else
		fail "$1 — the program does not run as the old one"
	fi
}

# line_of <needle> — the first line of the run's stdout and stderr, together,
# holding the needle; nothing when none does.
line_of() { printf '%s\n%s\n' "$T_OUT" "$T_ERR" | grep -n -F -- "$1" | head -1 | cut -d: -f1; }

# --- R16 ----------------------------------------------------------------------
banner "R16 update-lists-releases-notes-and-migrations-before-asking"
new_case r16-list
snapshot "$PROJECT" "$CASE/before"
run_update "$PROJECT" "$FEED" "$RELEASE" no
for v in "$N1" "$N2"; do
	expect_said "$v" "R16: the listing names release $v, between the project's $N and the newest"
	expect_said "NOTES-$v" "R16: the listing prints release $v's notes"
	expect_said "MIGRATION-$v" "R16: the listing prints release $v's migration"
done
expect_said 'the "update" command learns a step' "R16: the notes are printed as written, the feed's escaped quotes read back"
for v in "$N" "$OLDER"; do
	expect_unsaid "NOTES-$v" "R16: release $v, not newer than the project's $N, is not listed"
	expect_unsaid "MIGRATION-$v" "R16: release $v's migration is not listed"
done
at1=$(line_of "NOTES-$N1")
at2=$(line_of "NOTES-$N2")
[ -n "$at1" ] && [ -n "$at2" ] && [ "$at1" -lt "$at2" ] &&
	pass "R16: the releases are listed in version order, $N1 before $N2" ||
	fail "R16: $N1 is not listed before $N2 (lines '${at1:-none}' and '${at2:-none}')"
expect_said 'yes' "R16: the program asks for a yes"
fetched_nothing "R16: listing and asking"
unchanged "$PROJECT" "$CASE/before" "R16: listing and asking"

banner "R16 update-any-answer-but-yes-changes-nothing"
for answer in no y YES Yes ' ' 'yes please' 'yess' '' EOF; do
	new_case "r16-answer-$(printf '%s' "$answer" | tr -c 'a-zA-Z' '_')"
	snapshot "$PROJECT" "$CASE/before"
	if [ "$answer" = EOF ]; then
		label="R16: no answer at all (end of input)"
		run_update "$PROJECT" "$FEED" "$RELEASE"
	else
		label="R16: the answer '$answer'"
		run_update "$PROJECT" "$FEED" "$RELEASE" "$answer"
	fi
	expect_status 1 "$label — update exits 1, as install.sh does on no yes"
	fetched_nothing "$label"
	unchanged "$PROJECT" "$CASE/before" "$label"
	old_program_runs "$label"
done

# --- R17 ----------------------------------------------------------------------
banner "R17 update-on-a-yes-replaces-the-program-with-the-checked-file"
new_case r17-yes
run_update "$PROJECT" "$FEED" "$RELEASE" yes
expect_status 0 "R17: a yes with a matching checksum exits 0"
grep -qx "fetched $ASSET" "$LOG" && pass "R17: the program downloaded $ASSET, this platform's file" ||
	fail "R17: the program never downloaded $ASSET"
grep -qx 'fetched SHA256SUMS' "$LOG" && pass "R17: the program downloaded SHA256SUMS to check against" ||
	fail "R17: the program never downloaded SHA256SUMS"
other=$(grep '^fetched agentic-sdlc-' "$LOG" | grep -vx "fetched $ASSET")
[ -z "$other" ] && pass "R17: no other platform's file was downloaded" ||
	fail "R17: another platform's file was downloaded: $other"
cmp -s "$RELEASE/$ASSET" "$PROG" && pass "R17: the program's own file now holds the newest release's $ASSET" ||
	fail "R17: the program at $PROG is not the newest release's $ASSET"
[ -x "$PROG" ] && pass "R17: the replaced program is executable" || fail "R17: the replaced program is not executable"
[ -x "$PROG" ] && "$PROG" version 2>/dev/null | grep -qx "agentic-sdlc $N2" &&
	pass "R17: the replaced program runs as $N2" || fail "R17: the replaced program does not run as $N2"
[ "$(ls -A "$PROGDIR")" = agentic-sdlc ] && pass "R17: the program's directory holds the program and nothing else" ||
	fail "R17: the program's directory holds more than the program: $(ls -A "$PROGDIR" | tr '\n' ' ')"
[ -z "$(ls -A "$CASE/tmp")" ] && pass "R17: nothing is left in TMPDIR" ||
	fail "R17: TMPDIR holds leftovers: $(ls -A "$CASE/tmp" | tr '\n' ' ')"
[ ! -e "$CASE/home/.local/bin/agentic-sdlc" ] && pass "R17: the program replaced itself, not a copy in the install directory" ||
	fail "R17: a program was written to $CASE/home/.local/bin, not over the running one"

banner "R17 update-refuses-a-checksum-mismatch-keeping-the-program"
# refused <case> <label> <release-dir> <named> — a yes against the release in
# <release-dir> is refused: exit 1, naming <named>, the old program kept,
# nothing left behind, the project unchanged.
refused() {
	new_case "$1"
	snapshot "$PROJECT" "$CASE/before"
	run_update "$PROJECT" "$FEED" "$3" yes
	expect_status 1 "$2 — update refuses, exiting 1"
	expect_said "$4" "$2 — the refusal names $4"
	old_program_runs "$2"
	unchanged "$PROJECT" "$CASE/before" "$2"
}

BAD="$SCRATCH/release-bad"
make_release "$BAD"
printf '# tampered\n' >>"$BAD/$ASSET"
refused r17-mismatch "R17: a file whose checksum differs from its SHA256SUMS line" "$BAD" "$ASSET"
grep -qx "fetched $ASSET" "$LOG" && pass "R17: the mismatched file was downloaded, then refused" ||
	fail "R17: the mismatch case never downloaded $ASSET — the refusal is vacuous"

UNLISTED="$SCRATCH/release-unlisted"
make_release "$UNLISTED"
grep -v " $ASSET\$" "$UNLISTED/SHA256SUMS" >"$SCRATCH/sums.tmp" && mv "$SCRATCH/sums.tmp" "$UNLISTED/SHA256SUMS"
refused r17-unlisted "R17: a file SHA256SUMS does not list" "$UNLISTED" "$ASSET"

# A line for a longer name that begins with the platform's carries the right
# sum; the platform's own line carries a wrong one. Only the exact name counts.
PREFIX="$SCRATCH/release-prefix"
make_release "$PREFIX"
right=$(sha256_of "$PREFIX/$ASSET")
grep -v " $ASSET\$" "$PREFIX/SHA256SUMS" >"$SCRATCH/sums.tmp"
printf '%s  %s.old\n%s  %s\n' "$right" "$ASSET" \
	0000000000000000000000000000000000000000000000000000000000000000 "$ASSET" >>"$SCRATCH/sums.tmp"
mv "$SCRATCH/sums.tmp" "$PREFIX/SHA256SUMS"
refused r17-prefix "R17: a matching sum on a line for another name ($ASSET.old)" "$PREFIX" "$ASSET"

NOSUMS="$SCRATCH/release-nosums"
make_release "$NOSUMS"
rm -f "$NOSUMS/SHA256SUMS"
refused r17-nosums "R17: a release with no SHA256SUMS" "$NOSUMS" SHA256SUMS

banner "R17 update-refuses-a-failed-download-keeping-the-program"
MISSING="$SCRATCH/release-missing"
make_release "$MISSING"
rm -f "$MISSING/$ASSET"
refused r17-missing "R17: the platform's file cannot be downloaded" "$MISSING" "$ASSET"

# The feed answers; every download fails — the network went away after the
# listing.
STUB_OFFLINE=1 refused r17-offline "R17: every download fails" "$RELEASE" "$ASSET"

# The feed itself is unreachable: nothing to list, nothing asked.
new_case r17-nofeed
snapshot "$PROJECT" "$CASE/before"
run_update "$PROJECT" "$OFFLINE" "$RELEASE" yes
expect_status 1 "R17: an unreachable release feed — update refuses, exiting 1"
expect_unsaid "NOTES-$N2" "R17: an unreachable release feed — nothing is listed"
fetched_nothing "R17: an unreachable release feed"
old_program_runs "R17: an unreachable release feed"
unchanged "$PROJECT" "$CASE/before" "R17: an unreachable release feed"

banner "R17 update-refuses-a-download-url-outside-the-forge-releases"
# The feed may come from anywhere the seam names — here a local file — but
# every URL it names for a download must be https on the kit's own forge
# releases, $FORGE/…. The stub serves any URL whose path holds
# releases/download/$TAG/, whatever its host or scheme, so a program that did
# not hold the rule would fetch the file and log it: the refusal is never
# vacuous.
# foreign <case> <label> <url> <file> <asset-base> [<sums-base>] — a yes
# against a feed whose newest release names <url> for <file> is refused:
# exit 1, naming the URL or the file, nothing fetched, the old program kept.
foreign() {
	_fo_case=$1 _fo_label=$2 _fo_url=$3 _fo_file=$4
	shift 4
	write_feed "$SCRATCH/feed/$_fo_case.json" "$@"
	new_case "$_fo_case"
	snapshot "$PROJECT" "$CASE/before"
	run_update "$PROJECT" "file://$SCRATCH/feed/$_fo_case.json" "$RELEASE" yes
	expect_status 1 "$_fo_label — update refuses, exiting 1"
	{ _t_has "$T_OUT" "$_fo_url" || _t_has "$T_ERR" "$_fo_url" || _t_has "$T_OUT" "$_fo_file" || _t_has "$T_ERR" "$_fo_file"; }
	_t_expect $? "$_fo_label — the refusal names $_fo_url or $_fo_file" "neither stream names the URL or the file"
	fetched_nothing "$_fo_label"
	old_program_runs "$_fo_label"
	unchanged "$PROJECT" "$CASE/before" "$_fo_label"
}
ELSEWHERE='https://downloads.example.invalid/agentic-sdlc/releases/download'
PLAIN_HTTP='http://github.com/agranado2k/agentic-sdlc/releases/download'
foreign r17-foreign-host "R17: the platform's file on a host other than the forge's releases" \
	"$ELSEWHERE/$TAG/$ASSET" "$ASSET" "$ELSEWHERE"
foreign r17-plain-http "R17: the platform's file over plain http on the forge's own host" \
	"$PLAIN_HTTP/$TAG/$ASSET" "$ASSET" "$PLAIN_HTTP"
foreign r17-foreign-sums "R17: SHA256SUMS on a host other than the forge's releases" \
	"$ELSEWHERE/$TAG/SHA256SUMS" SHA256SUMS "$FORGE" "$ELSEWHERE"
foreign r17-plain-http-sums "R17: SHA256SUMS over plain http on the forge's own host" \
	"$PLAIN_HTTP/$TAG/SHA256SUMS" SHA256SUMS "$FORGE" "$PLAIN_HTTP"

# --- R20 ----------------------------------------------------------------------
banner "R20 update-names-the-by-hand-recipe-for-a-pre-program-project-and-stops"
new_case r20
snapshot "$PREPROJECT" "$CASE/before"
# Answered yes: a stop must not read it.
run_update "$PREPROJECT" "$FEED" "$RELEASE" yes
expect_status 1 "R20: a project at $PRE — update stops, exiting 1"
expect_said 'UPDATING.md' "R20: it names UPDATING.md, the recipe applied by hand"
named=$(printf '%s\n%s\n' "$T_OUT" "$T_ERR" | grep -oE 'v[0-9]+\.[0-9]+\.[0-9]+' | grep -vE "^v($(printf '%s' "$PRE|$OLDER|$N|$N1|$N2" | sed 's/\./\\./g'))\$" | head -1)
[ -n "$named" ] && pass "R20: it names a release, $named, the last whose recipe applies by hand" ||
	fail "R20: it names no release besides the project's and the feed's"
for v in "$N1" "$N2"; do
	expect_unsaid "NOTES-$v" "R20: release $v is not offered"
done
fetched_nothing "R20: a pre-program project"
old_program_runs "R20: a pre-program project"
unchanged "$PREPROJECT" "$CASE/before" "R20: a pre-program project"

t_done "agentic-sdlc update"
