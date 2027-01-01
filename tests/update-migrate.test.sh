#!/bin/sh
# tests/update-migrate.test.sh — once `agentic-sdlc update` has replaced the
# program, it runs each release's migration on a review branch and stops on
# an edited shared-layer file (PRD-17, T-111).
#
# The suite drives the BUILT program from the outside, the way a developer
# runs it in a project: its standard streams, its exit status, and the
# project's refs, commits and working tree afterwards. It holds two
# requirements of the distribution spec:
#
# - distribution/R18: once the program has replaced itself, `update` creates
#   a branch named for the new version, `kit-update/v<new>`, and runs each
#   release's migration on it in version order, committing each migration
#   separately — the project's own branch is left where it was;
# - distribution/R19: when a shared-layer file a migration would overwrite
#   differs from the copy its old release shipped, the migration stops, names
#   the file, shows the difference, and commits nothing for that migration;
#   the branch keeps the migrations done before it.
#
# Only the answer to the person matters here, never how the program gets
# there: which program runs a migration, and where it finds a release's
# files, are the implementation's. So every release of the fake feed is a
# REAL program, built by cargo from a fixture copy of this tree tagged at that
# release — each carrying its own release's kit, as a published program does
# — and every one of them is downloadable, checked against its own release's
# SHA256SUMS.
#
# THE FIXTURE KIT. This tree, copied (tests/lib.sh's t_kit_tree) into a git
# repository of its own and committed three times, each commit tagged:
#
#   v999.0.0 (N)   VERSION's shared-layer line set to 999.0.0, nothing else
#   v999.1.0 (N+1) a line appended to constitution/shared-invariants.md
#   v999.2.0 (N+2) a line appended to constitution/shared-code-craft.md
#
# Both files are on VERSION's `files:` list, the shared layer; each release
# also moves VERSION's own shared-layer line. One migration per release, so
# a project at N taking N+2 runs two. The versions are far past any real
# release, so N is surely a release that ships the program.
#
# THE PROJECT stands at N: a git repository on `main` holding N's VERSION and
# every file N's `files:` list names, verbatim, as an update finds a project
# whose shared layer nobody edited — plus a README of its own.
#
# THE SEAMS (no case reaches the network — PRD-17 §8):
#
# - AGENTIC_SDLC_RELEASES — the release feed, a `file://` URL of a local file
#   shaped like the forge's list-releases answer, newest first: N+2, N+1, N,
#   each naming its four platform files and SHA256SUMS at the kit's forge
#   release URLs. The nudge's own feed stays off (tests/lib.sh sets
#   AGENTIC_SDLC_FEED=off).
# - `curl` on PATH routes a URL holding `releases/download/<tag>/` to
#   tests/lib.sh's t_install_stubs stub with that tag's release directory, so
#   every release's files are served, and every fetch logged, without a
#   network. The host's file of each release is that release's built
#   program; the other three platforms' files are stand-ins.
# - HOME, the XDG directories and TMPDIR point into each case's scratch.
#
# The program that starts the update is the one built from this tree (as
# tests/update.test.sh's is), a copy of it per case in a directory of its own
# that is neither on PATH nor the install directory. One `yes` is the whole
# of the person's answer: standard input holds that line and nothing more.
#
# No cargo, or a failed build, FAILS every test naming why — never a skip.
#
# Kit-only: bootstrap.sh's KIT_ONLY list deletes it, like every suite.
#
# Usage: sh tests/update-migrate.test.sh

set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
. "$ROOT/tests/lib.sh"
cd "$ROOT" || exit 2
t_init

BASE_PATH=$PATH
PLATFORMS='linux-x86_64 linux-aarch64 macos-x86_64 macos-aarch64'
N='999.0.0'
N1='999.1.0'
N2='999.2.0'
BRANCH="kit-update/v$N2"
FORGE='https://github.com/agranado2k/agentic-sdlc/releases/download'
FILE1='constitution/shared-invariants.md'
FILE2='constitution/shared-code-craft.md'
MARK1="MIGRATED-$N1: the shared invariants learn a line."
MARK2="MIGRATED-$N2: the code craft learns a line."
HAND='HAND-EDIT: this project changed its copy of the code craft.'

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

# --- the programs ---------------------------------------------------------------
banner "Build the agentic-sdlc program from this tree, and from the fixture kit at each release"
BUILD_WHY=''
if BIN=$(t_build_program "$ROOT" "$SCRATCH/build.log"); then
	pass "built $BIN"
else
	BUILD_WHY=$BIN BIN=''
	fail "$BUILD_WHY"
fi

KIT="$SCRATCH/kit"
t_kit_tree "$ROOT" "$KIT"
t_git_identity "$KIT" "Kit Fixture" "kit@example.invalid"

# release_commit <version> [<file> <line>] — VERSION's shared-layer line set
# to <version>, <line> appended to <file>, committed and tagged v<version>.
release_commit() {
	sed "s/^shared-layer: .*/shared-layer: $1/" "$KIT/VERSION" >"$SCRATCH/VERSION.tmp" &&
		mv "$SCRATCH/VERSION.tmp" "$KIT/VERSION"
	[ "$#" -lt 3 ] || printf '\n%s\n' "$3" >>"$KIT/$2"
	git -C "$KIT" add -A >/dev/null
	git -C "$KIT" commit -q -m "release: v$1"
	git -C "$KIT" tag "v$1"
}
release_commit "$N"
release_commit "$N1" "$FILE1" "$MARK1"
release_commit "$N2" "$FILE2" "$MARK2"

# Each release's program, built at its tag into one target directory of the
# suite's own, copied out before the next build overwrites it.
PROGRAMS="$SCRATCH/programs"
mkdir -p "$PROGRAMS"
for v in "$N" "$N1" "$N2"; do
	git -C "$KIT" checkout -q "v$v"
	if built=$(export CARGO_TARGET_DIR="$SCRATCH/kit-target" && t_build_program "$KIT" "$SCRATCH/build-$v.log") &&
		cp "$built" "$PROGRAMS/$v" && "$PROGRAMS/$v" version 2>/dev/null | grep -qx "agentic-sdlc $v"; then
		pass "built the fixture kit's program at v$v, reporting $v"
	else
		BUILD_WHY="the fixture kit's program at v$v did not build: $built"
		rm -f "$PROGRAMS/$v"
		fail "$BUILD_WHY"
	fi
done

# --- the fake release feed ----------------------------------------------------
# make_release <version> — release <version>'s four platform files and
# SHA256SUMS under RELEASES/v<version>: the host's file that release's
# program, the other three stand-ins.
RELEASES="$SCRATCH/releases"
make_release() {
	_mr_d="$RELEASES/v$1"
	mkdir -p "$_mr_d"
	for _mr_p in $PLATFORMS; do
		if [ "$_mr_p" = "$HOST" ] && [ -f "$PROGRAMS/$1" ]; then
			cp "$PROGRAMS/$1" "$_mr_d/agentic-sdlc-$_mr_p"
		else
			printf '#!/bin/sh\necho "stand-in for agentic-sdlc-%s"\nexit 97\n' "$_mr_p" >"$_mr_d/agentic-sdlc-$_mr_p"
		fi
		chmod +x "$_mr_d/agentic-sdlc-$_mr_p"
	done
	(cd "$_mr_d" && for _mr_p in $PLATFORMS; do
		printf '%s  agentic-sdlc-%s\n' "$(sha256_of "agentic-sdlc-$_mr_p")" "$_mr_p"
	done) >"$SCRATCH/sums.tmp"
	mv "$SCRATCH/sums.tmp" "$_mr_d/SHA256SUMS"
}

# release_json <version> — one release of the list, its notes and migration
# in the body, its four platform files and SHA256SUMS at the forge's URLs.
release_json() {
	printf '{"tag_name":"v%s","name":"v%s","draft":false,"prerelease":false,' "$1" "$1"
	printf '"body":"NOTES-%s.\\n\\n## Migration\\n\\nMIGRATION-%s copies the release'"'"'s shared layer.\\n",' "$1" "$1"
	printf '"assets":['
	for _rj_p in $PLATFORMS; do
		printf '{"name":"agentic-sdlc-%s","browser_download_url":"%s/v%s/agentic-sdlc-%s"},' "$_rj_p" "$FORGE" "$1" "$_rj_p"
	done
	printf '{"name":"SHA256SUMS","browser_download_url":"%s/v%s/SHA256SUMS"}]}' "$FORGE" "$1"
}

for v in "$N" "$N1" "$N2"; do make_release "$v"; done
FEED_FILE="$SCRATCH/feed/releases.json"
mkdir -p "$SCRATCH/feed"
{
	printf '['
	release_json "$N2"
	printf ','
	release_json "$N1"
	printf ','
	release_json "$N"
	printf ']\n'
} >"$FEED_FILE"
FEED="file://$FEED_FILE"

# --- the stubs ------------------------------------------------------------------
# The shared stub serves one tag; the router in front of it picks the tag's
# release directory out of each URL, so every release is served.
STUBS="$SCRATCH/stubs"
t_install_stubs "$STUBS"
ROUTER="$SCRATCH/router"
mkdir -p "$ROUTER"
cat >"$ROUTER/curl" <<'EOF'
#!/bin/sh
# routes releases/download/<tag>/ to that tag's release directory.
for a; do case "$a" in *://*) url=$a ;; esac; done
tag=$(printf '%s\n' "${url:-}" | sed -n 's|.*/releases/download/\([^/]*\)/.*|\1|p')
if [ -n "$tag" ] && [ -d "$ROUTE_RELEASES/$tag" ]; then
	STUB_RELEASE="$ROUTE_RELEASES/$tag" STUB_TAG=$tag
	export STUB_RELEASE STUB_TAG
fi
exec "$ROUTE_STUBS/curl" "$@"
EOF
chmod +x "$ROUTER/curl"

# --- the project ----------------------------------------------------------------
# project <dir> — a git repository on main at release N: N's VERSION and
# every file N's shared layer lists, verbatim, and a README of its own.
project() {
	mkdir -p "$1"
	t_git_identity "$1" "Update Suite" "update@example.invalid"
	git -C "$KIT" show "v$N:VERSION" >"$1/VERSION"
	# shellcheck disable=SC1091 # this tree's own manifest grammar
	(. "$ROOT/scripts/manifest.lib.sh" && manifest_section files <"$1/VERSION") >"$SCRATCH/files.list"
	while IFS= read -r _pj_f; do
		mkdir -p "$1/$(dirname "$_pj_f")"
		git -C "$KIT" show "v$N:$_pj_f" >"$1/$_pj_f"
	done <"$SCRATCH/files.list"
	printf 'a project\n' >"$1/README.md"
	git -C "$1" add -A >/dev/null
	git -c core.hooksPath=/dev/null -C "$1" commit -q -m 'chore: the project at the kit release'
}

# --- one update run -----------------------------------------------------------
# new_case <name> — a fresh case: its project at N, its own copy of the
# program built from this tree (PROGDIR/PROG), home, tmp, and an empty log.
new_case() {
	CASE="$SCRATCH/case-$1"
	PROJECT="$CASE/project"
	PROGDIR="$CASE/opt/agentic-sdlc/bin"
	PROG="$PROGDIR/agentic-sdlc"
	LOG="$CASE/stub.log"
	mkdir -p "$PROGDIR" "$CASE/home/state" "$CASE/home/cache" "$CASE/home/config" "$CASE/tmp"
	[ -z "$BIN" ] || cp "$BIN" "$PROG"
	: >"$LOG"
	project "$PROJECT"
	BASE=$(git -C "$PROJECT" rev-parse main)
}

# run_update — `agentic-sdlc update` from the case's project, answered `yes`.
# Streams and status in T_OUT, T_ERR, T_STATUS.
run_update() {
	printf 'yes\n' >"$CASE/answer"
	if [ -z "$BIN" ] || [ -n "$BUILD_WHY" ]; then
		T_OUT='' T_ERR="${BUILD_WHY:-no program}" T_STATUS=127
		return 0
	fi
	t_exec env PATH="$ROUTER:$STUBS:$BASE_PATH" HOME="$CASE/home" XDG_STATE_HOME="$CASE/home/state" \
		XDG_CACHE_HOME="$CASE/home/cache" XDG_CONFIG_HOME="$CASE/home/config" TMPDIR="$CASE/tmp" \
		AGENTIC_SDLC_RELEASES="$FEED" STUB_LOG="$LOG" STUB_RELEASE="$RELEASES/v$N2" STUB_TAG="v$N2" \
		ROUTE_RELEASES="$RELEASES" ROUTE_STUBS="$STUBS" \
		sh -c 'cd "$1" && exec "$2" update <"$3"' _ "$PROJECT" "$PROG" "$CASE/answer"
}

# commits_on_branch — the commits BRANCH holds past the project's start,
# oldest first, one per line; nothing when the branch is absent.
commits_on_branch() {
	git -C "$PROJECT" rev-parse -q --verify "refs/heads/$BRANCH" >/dev/null 2>&1 || return 0
	git -C "$PROJECT" rev-list --reverse "$BASE..refs/heads/$BRANCH"
}

# shared_layer_at <commit> — the shared-layer version VERSION names at <commit>.
shared_layer_at() { git -C "$PROJECT" show "$1:VERSION" 2>/dev/null | sed -n 's/^shared-layer: *//p'; }

# holds <commit> <file> <text> — <file> at <commit> holds the line <text>.
holds() { git -C "$PROJECT" show "$1:$2" 2>/dev/null | grep -qxF -- "$3"; }

# main_kept <label> — the project's own branch is where it was.
main_kept() {
	[ "$(git -C "$PROJECT" rev-parse main)" = "$BASE" ] &&
		pass "$1 — main is where it was, the migrations on $BRANCH alone" ||
		fail "$1 — main moved"
}

# --- R18 ----------------------------------------------------------------------
banner "R18 update-commits-each-release-migration-in-order-on-a-new-branch"
new_case r18
run_update
expect_status 0 "R18: a yes against releases $N1 and $N2 exits 0"
expect_said "$BRANCH" "R18: update prints the branch, $BRANCH, for review"
git -C "$PROJECT" rev-parse -q --verify "refs/heads/$BRANCH" >/dev/null 2>&1 &&
	pass "R18: the project holds a branch named for the new version, $BRANCH" ||
	fail "R18: the project holds no branch $BRANCH (its branches: $(git -C "$PROJECT" for-each-ref --format='%(refname:short)' refs/heads | tr '\n' ' '))"
commits=$(commits_on_branch)
count=$(printf '%s' "$commits" | grep -c .)
[ "$count" = 2 ] && pass "R18: $BRANCH holds two commits past the project's start, one per migration" ||
	fail "R18: $BRANCH holds $count commit(s) past the project's start, not two"
first=$(printf '%s\n' "$commits" | sed -n 1p)
second=$(printf '%s\n' "$commits" | sed -n 2p)
if [ -n "$first" ] && [ -n "$second" ]; then
	[ "$(git -C "$PROJECT" rev-parse "$second^")" = "$first" ] && [ "$(git -C "$PROJECT" rev-parse "$first^")" = "$BASE" ] &&
		pass "R18: the two commits stand in one line on the project's start" ||
		fail "R18: the two commits are not one line on the project's start"
	[ "$(shared_layer_at "$first")" = "$N1" ] && pass "R18: the first commit is $N1's migration — VERSION names $N1" ||
		fail "R18: the first commit's VERSION names '$(shared_layer_at "$first")', not $N1"
	holds "$first" "$FILE1" "$MARK1" && pass "R18: the first commit carries $N1's copy of $FILE1" ||
		fail "R18: the first commit does not carry $N1's copy of $FILE1"
	! holds "$first" "$FILE2" "$MARK2" && pass "R18: the first commit carries nothing of $N2's" ||
		fail "R18: the first commit already carries $N2's copy of $FILE2"
	[ "$(shared_layer_at "$second")" = "$N2" ] && pass "R18: the second commit is $N2's migration — VERSION names $N2" ||
		fail "R18: the second commit's VERSION names '$(shared_layer_at "$second")', not $N2"
	holds "$second" "$FILE2" "$MARK2" && holds "$second" "$FILE1" "$MARK1" &&
		pass "R18: the second commit carries $N2's copy of $FILE2 over $N1's of $FILE1" ||
		fail "R18: the second commit does not carry both releases' files"
	git -C "$PROJECT" log -1 --format=%s "$first" | grep -qF "$N1" &&
		pass "R18: the first commit's subject names $N1" || fail "R18: the first commit's subject does not name $N1"
	git -C "$PROJECT" log -1 --format=%s "$second" | grep -qF "$N2" &&
		pass "R18: the second commit's subject names $N2" || fail "R18: the second commit's subject does not name $N2"
	[ "$(git -C "$PROJECT" log --format='%(trailers:key=Verified-by,valueonly,separator=)' "$BASE..$second")" = "none
none" ] && pass "R18: each migration commit is stamped Verified-by: none, so an enforced commit gate takes it" ||
		fail "R18: a migration commit carries no Verified-by: none stamp"
	git -C "$PROJECT" diff --quiet "$second" -- README.md &&
		git -C "$PROJECT" diff --quiet "$BASE" "$second" -- README.md &&
		pass "R18: the project's own file is untouched by the migrations" ||
		fail "R18: the migrations touched the project's README.md"
else
	fail "R18: no two migration commits to read"
fi
main_kept "R18"

# --- R19 ----------------------------------------------------------------------
banner "R19 update-stops-at-an-edited-shared-layer-file-naming-it-and-its-difference"
# The project edited its copy of FILE2 by hand and committed it: $N1's
# migration moves FILE1 alone and goes through; $N2's would overwrite FILE2,
# which no longer matches the copy $N shipped.
new_case r19
printf '%s\n' "$HAND" >>"$PROJECT/$FILE2"
git -C "$PROJECT" add -A >/dev/null
git -c core.hooksPath=/dev/null -C "$PROJECT" commit -q -m 'docs: our own line in the code craft'
BASE=$(git -C "$PROJECT" rev-parse main)
run_update
expect_status 1 "R19: the migration stops, and update exits 1"
expect_said "$FILE2" "R19: the stop names the edited file, $FILE2"
if printf '%s\n%s\n' "$T_OUT" "$T_ERR" | grep -qE "^[-+].*$(printf '%s' "$HAND" | sed 's/[].[*^$\\/]/\\&/g')"; then
	pass "R19: the stop shows the difference — the project's own line, as a diff line"
else
	fail "R19: no diff line shows the project's own line in $FILE2"
fi
commits=$(commits_on_branch)
count=$(printf '%s' "$commits" | grep -c .)
[ "$count" = 1 ] && pass "R19: $BRANCH keeps the one migration done before the stop" ||
	fail "R19: $BRANCH holds $count commit(s) past the project's start, not one"
first=$(printf '%s\n' "$commits" | sed -n 1p)
if [ -n "$first" ]; then
	[ "$(shared_layer_at "$first")" = "$N1" ] && holds "$first" "$FILE1" "$MARK1" &&
		pass "R19: that commit is $N1's migration" || fail "R19: the commit kept is not $N1's migration"
	holds "$first" "$FILE2" "$HAND" && ! holds "$first" "$FILE2" "$MARK2" &&
		pass "R19: the edited file keeps the project's line, $N2's copy committed nowhere" ||
		fail "R19: the edited file lost the project's line, or took $N2's copy"
fi
[ -z "$(git -C "$PROJECT" status --porcelain --untracked-files=all)" ] &&
	pass "R19: nothing of the stopped migration is left in the working tree or the index" ||
	fail "R19: the stopped migration left changes behind: $(git -C "$PROJECT" status --porcelain --untracked-files=all | tr '\n' ' ')"
grep -qxF -- "$HAND" "$PROJECT/$FILE2" && ! grep -qxF -- "$MARK2" "$PROJECT/$FILE2" &&
	pass "R19: the file on disk still holds the project's line, not $N2's" ||
	fail "R19: the file on disk was overwritten"
main_kept "R19"

t_done "agentic-sdlc update's migrations"
