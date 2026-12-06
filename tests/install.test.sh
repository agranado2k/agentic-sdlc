#!/bin/sh
# tests/install.test.sh — install.sh installs the agentic-sdlc program on a
# person's yes, checking its checksum (PRD-17, T-108).
#
# install.sh is the one command the kit's agent setup page names: it detects
# the platform, resolves the newest release, says what it will download and
# where it will put it, and fetches nothing until the person answers `yes`.
# This suite drives it from the outside, the way a person runs it, against a
# FAKE LOCAL RELEASE — no case reaches the network:
#
# - the release is a scratch directory holding the four platform files,
#   `agentic-sdlc-<platform>` for linux-x86_64, linux-aarch64, macos-x86_64 and
#   macos-aarch64, and one `SHA256SUMS` covering them. The host's own platform
#   file is the program built from this tree (tests/program.test.sh's
#   build_program, reused), so the install that follows a yes really
#   bootstraps; the other three are stand-ins;
# - `curl` on PATH is a stub that serves that directory. A URL holding
#   `releases/download/<tag>/<file>` or `releases/latest/download/<file>` gets
#   the file (`-o <path>`, `-O`, or stdout) and logs `fetched <file>`; any other
#   URL holding `releases/latest` is the newest-release query and answers it the
#   three ways GitHub does — the API's JSON `"tag_name"`, a `-I` head's
#   `location:` header, a `-w '%{url_effective}'` tag URL — fetching no file;
#   every other URL fails (exit 6) and logs `unmapped`. `wget` is a stub that
#   always fails, so install.sh downloads with curl;
# - `uname` on PATH is a stub: `-s` and `-m` answer STUB_UNAME_S and
#   STUB_UNAME_M when set, and the real uname otherwise — the platform probe;
# - HOME is a scratch directory, so the install directory is the default
#   `$HOME/.local/bin`; whether it is on PATH is the case's choice;
# - the answer is install.sh's standard input; the arguments install.sh is
#   given are handed to `agentic-sdlc bootstrap` unchanged.
#
# One banner per requirement of docs/specs/distribution.md (R6 to R11), each
# named on T-108's `Accept-test:` lines. "Downloaded nothing" means the stub
# logged no `fetched` line and the install directory holds no program: the
# newest-release query fetches release metadata, never a file of the release.
#
# Kit-only: bootstrap.sh's KIT_ONLY list deletes it, like every suite.
#
# Usage: sh tests/install.test.sh

set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
. "$ROOT/tests/lib.sh"
cd "$ROOT" || exit 2
t_init

INSTALL="$ROOT/install.sh"
PLATFORMS='linux-x86_64 linux-aarch64 macos-x86_64 macos-aarch64'
BOOT_ARGS='--no-dogfood --no-agents --no-trace'
NAME='Demo Project'
DESC='A throwaway project built by the install suite.'
BASE_PATH=$PATH

# --- the program and the comparator, read from the program suite --------------
# build_program, tree_list and tree_diff are REUSED from tests/program.test.sh,
# never copied (the same read tests/program-compare.test.sh makes).
banner "The program suite's builder and comparator, read from tests/program.test.sh"
sed -n '/^build_program() {$/,/^}$/p; /^tree_list() {$/,/^}$/p; /^tree_diff() {$/,/^}$/p' \
	"$ROOT/tests/program.test.sh" >"$SCRATCH/reused.sh"
HAVE_REUSED=0
if grep -q '^build_program() {$' "$SCRATCH/reused.sh" &&
	grep -q '^tree_list() {$' "$SCRATCH/reused.sh" &&
	grep -q '^tree_diff() {$' "$SCRATCH/reused.sh"; then
	# shellcheck disable=SC1091 # written above
	. "$SCRATCH/reused.sh"
	HAVE_REUSED=1
	pass "build_program, tree_list and tree_diff are read from the program suite"
else
	fail "tests/program.test.sh defines no build_program, tree_list or tree_diff at column 0"
fi

BIN=''
BUILD_WHY='the program suite could not be read'
if [ "$HAVE_REUSED" = 1 ]; then
	if build_program; then
		pass "built $BIN"
	else
		fail "$BUILD_WHY"
	fi
fi

if [ -f "$INSTALL" ]; then
	pass "install.sh is at the repository root"
else
	fail "install.sh is absent: no $INSTALL to run — every case below fails on it"
fi

# --- the host --------------------------------------------------------------------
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
	fail "this host is none of the four platforms — the install arm has no program to install"

# sha256_of <file> — the file's SHA-256, hex.
sha256_of() {
	if command -v sha256sum >/dev/null 2>&1; then
		sha256sum "$1" | cut -d' ' -f1
	else
		shasum -a 256 "$1" | cut -d' ' -f1
	fi
}

VER=$(sed -n 's/^shared-layer:[[:space:]]*\([0-9][0-9.]*[0-9]\)[[:space:]]*$/\1/p' "$ROOT/VERSION" | head -1)
TAG="v$VER"

# --- the fake release --------------------------------------------------------------
# make_release <dir> — the four platform files and SHA256SUMS. The host's file
# is the built program when there is one.
make_release() {
	mkdir -p "$1"
	for _mr_p in $PLATFORMS; do
		if [ "$_mr_p" = "$HOST" ] && [ -n "$BIN" ]; then
			cp "$BIN" "$1/agentic-sdlc-$_mr_p"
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

# --- the stubs ---------------------------------------------------------------------
STUBS="$SCRATCH/stubs"
mkdir -p "$STUBS"
REAL_UNAME=$(command -v uname)

cat >"$STUBS/uname" <<EOF
#!/bin/sh
# the platform probe, stubbed: STUB_UNAME_S / STUB_UNAME_M, else the real one.
if [ "\$#" = 1 ]; then
	case "\$1" in
	-s) [ -n "\${STUB_UNAME_S:-}" ] && { echo "\$STUB_UNAME_S"; exit 0; } ;;
	-m | -p) [ -n "\${STUB_UNAME_M:-}" ] && { echo "\$STUB_UNAME_M"; exit 0; } ;;
	-sm) [ -n "\${STUB_UNAME_S:-}" ] && { echo "\$STUB_UNAME_S \$STUB_UNAME_M"; exit 0; } ;;
	-ms) [ -n "\${STUB_UNAME_S:-}" ] && { echo "\$STUB_UNAME_M \$STUB_UNAME_S"; exit 0; } ;;
	esac
elif [ "\$#" = 0 ] && [ -n "\${STUB_UNAME_S:-}" ]; then
	echo "\$STUB_UNAME_S"
	exit 0
fi
exec "$REAL_UNAME" "\$@"
EOF

cat >"$STUBS/wget" <<'EOF'
#!/bin/sh
# no network: wget is stubbed off.
echo "wget $*" >>"$STUB_LOG"
echo "wget: stubbed off by tests/install.test.sh" >&2
exit 1
EOF

cat >"$STUBS/curl" <<'EOF'
#!/bin/sh
# no network: curl serves the fake release in STUB_RELEASE, tag STUB_TAG,
# logging to STUB_LOG.
url='' out='' remote=0 head=0 wout='' odir=''
while [ "$#" -gt 0 ]; do
	case "$1" in
	-o | --output) out=$2; shift 2; continue ;;
	-O | --remote-name) remote=1 ;;
	-I | --head) head=1 ;;
	-w | --write-out) wout=$2; shift 2; continue ;;
	--output-dir) odir=$2; shift 2; continue ;;
	-H | --header | -A | --user-agent | -m | --max-time | --connect-timeout | --retry | --retry-delay | --retry-max-time | --proto | --proto-redir | -u | --user | -e | --referer | -X | --request | -d | --data | -r | --range | -K | --config | --tlsv1.2 | --tlsv1.3)
		case "$1" in --tlsv1.*) ;; *) shift ;; esac ;;
	*://*) url=$1 ;;
	--*) ;;
	-*)
		case "$1" in *I*) head=1 ;; esac
		case "$1" in *O*) remote=1 ;; esac
		case "$1" in
		*o) out=$2; shift ;;
		*w) wout=$2; shift ;;
		*H | *A | *m | *u | *e | *X | *d | *r | *K) shift ;;
		esac ;;
	esac
	shift
done
echo "curl $url" >>"$STUB_LOG"
name=${url##*/}
name=${name%%\?*}
serve() {
	if [ -n "$out" ] && [ "$out" != - ]; then
		cat "$1" >"$out"
	elif [ "$remote" = 1 ]; then
		cat "$1" >"${odir:-.}/$name"
	else
		cat "$1"
	fi
}
case "$url" in
*/releases/download/"$STUB_TAG"/* | */releases/latest/download/*)
	if [ -f "$STUB_RELEASE/$name" ]; then
		echo "fetched $name" >>"$STUB_LOG"
		serve "$STUB_RELEASE/$name"
		exit 0
	fi
	echo "missing $url" >>"$STUB_LOG"
	echo "curl: (22) The requested URL returned error: 404" >&2
	exit 22 ;;
*releases/latest*)
	tagurl="https://github.com/agranado2k/agentic-sdlc/releases/tag/$STUB_TAG"
	if [ "$head" = 1 ]; then
		printf 'HTTP/2 302\r\nlocation: %s\r\n\r\n' "$tagurl"
	elif [ -n "$wout" ]; then
		case "$wout" in *url_effective*) printf '%s' "$tagurl" ;; esac
	else
		printf '{\n  "url": "https://api.github.com/repos/agranado2k/agentic-sdlc/releases/1",\n  "tag_name": "%s",\n  "name": "%s",\n  "draft": false,\n  "prerelease": false\n}\n' "$STUB_TAG" "$STUB_TAG" >"${out:-/dev/stdout}"
	fi
	exit 0 ;;
esac
echo "unmapped $url" >>"$STUB_LOG"
echo "curl: (6) Could not resolve host (stubbed by tests/install.test.sh)" >&2
exit 6
EOF
chmod +x "$STUBS/uname" "$STUBS/wget" "$STUBS/curl"

# --- one install run -------------------------------------------------------------
# new_case <name> — a fresh case directory: home, tmp, a git repository named
# demo-project to stand in, and an empty log. Sets CASE, CWD, IHOME, IDIR, LOG.
new_case() {
	CASE="$SCRATCH/case-$1"
	IHOME="$CASE/home"
	IDIR="$IHOME/.local/bin"
	CWD="$CASE/demo-project"
	LOG="$CASE/stub.log"
	mkdir -p "$IHOME" "$CASE/tmp" "$CWD"
	t_git_identity "$CWD" "Install Suite" "install@example.invalid"
	: >"$LOG"
	STUB_UNAME_S='' STUB_UNAME_M='' ON_PATH=0
}

# answer <text> — the case's standard input: the text and a newline; `answer`
# with no text is an empty input, no answer at all.
answer() {
	if [ "$#" = 0 ]; then
		: >"$CASE/answer"
	else
		printf '%s\n' "$1" >"$CASE/answer"
	fi
}

# run_install [args...] — install.sh, from the case's repository, with the
# stubs first on PATH and the install directory on it when ON_PATH=1.
run_install() {
	if [ "$ON_PATH" = 1 ]; then
		_ri_path="$STUBS:$IDIR:$BASE_PATH"
	else
		_ri_path="$STUBS:$BASE_PATH"
	fi
	(
		cd "$CWD" || exit 2
		HOME=$IHOME TMPDIR="$CASE/tmp" PATH=$_ri_path \
			STUB_LOG=$LOG STUB_RELEASE=$RELEASE STUB_TAG=$TAG \
			STUB_UNAME_S=$STUB_UNAME_S STUB_UNAME_M=$STUB_UNAME_M \
			exec sh "$INSTALL" "$@"
	) <"$CASE/answer"
}

# fetched_nothing <label> — the stub logged no file of the release fetched,
# and no program sits in the install directory.
fetched_nothing() {
	if grep -q '^fetched ' "$LOG"; then
		fail "$1 — downloaded $(grep '^fetched ' "$LOG" | sed 's/^fetched //' | tr '\n' ' ')"
	else
		pass "$1 — no file of the release was fetched"
	fi
	if [ -e "$IDIR/agentic-sdlc" ]; then
		fail "$1 — a program sits at $IDIR/agentic-sdlc"
	else
		pass "$1 — nothing installed in $IDIR"
	fi
}

# said_dir <label> — the install directory is named: as $HOME's path, or as
# ~/.local/bin or $HOME/.local/bin.
said_dir() {
	if _t_has "$T_OUT$T_ERR" "$IDIR" || _t_has "$T_OUT$T_ERR" '~/.local/bin' ||
		_t_has "$T_OUT$T_ERR" '$HOME/.local/bin'; then
		pass "$1"
	else
		fail "$1 — neither stream names $IDIR"
		[ -n "$T_OUT" ] && printf '%s\n' "$T_OUT" | sed 's/^/        > /'
		[ -n "$T_ERR" ] && printf '%s\n' "$T_ERR" | sed 's/^/        | /'
	fi
}

# not_bootstrapped <label> — the case's repository is as it was: no kit in it.
not_bootstrapped() {
	if [ -e "$CWD/AGENTS.md" ] || [ -e "$CWD/bootstrap.sh" ]; then
		fail "$1 — the repository was bootstrapped"
	else
		pass "$1 — the repository holds no kit"
	fi
}

# --- R6 ---------------------------------------------------------------------------
banner "R6 install-sh-says-what-and-where-before-a-yes"
# Each of the four platforms, no answer given: the platform, the release, the
# file and the install directory are printed, and nothing is downloaded.
for r6 in 'Linux x86_64 linux-x86_64' 'Linux aarch64 linux-aarch64' \
	'Darwin x86_64 macos-x86_64' 'Darwin arm64 macos-aarch64'; do
	set -- $r6
	new_case "r6-$3"
	STUB_UNAME_S=$1 STUB_UNAME_M=$2
	answer
	t_exec run_install
	expect_said "$3" "R6: $1 $2 — install.sh prints the platform $3"
	expect_said "$TAG" "R6: $1 $2 — install.sh prints the newest release $TAG"
	expect_said "agentic-sdlc-$3" "R6: $1 $2 — install.sh prints the file it will download, agentic-sdlc-$3"
	for other in $PLATFORMS; do
		[ "$other" = "$3" ] && continue
		expect_unsaid "agentic-sdlc-$other" "R6: $1 $2 — install.sh does not choose agentic-sdlc-$other"
	done
	said_dir "R6: $1 $2 — install.sh prints the install directory"
	fetched_nothing "R6: $1 $2, no answer"
	not_bootstrapped "R6: $1 $2, no answer"
done
# The kit's agent setup page names the install command.
assert_file_has "$ROOT/setup/agent-bootstrap.md" 'install.sh' \
	"R6: the kit's agent setup page names install.sh"

# --- R7 ---------------------------------------------------------------------------
banner "R7 install-sh-any-answer-but-yes-downloads-nothing"
for r7 in no y n 'yes please' ''; do
	new_case "r7-$(printf '%s' "${r7:-blank}" | tr ' ' '-')"
	answer "$r7"
	t_exec run_install
	# It asked: the question named the file. A refusal that never asked —
	# install.sh missing, say — is not this answer's refusal.
	expect_said "agentic-sdlc-$HOST" "R7: answered '$r7' — install.sh asked first, naming agentic-sdlc-$HOST"
	[ "$T_STATUS" != 0 ] && pass "R7: answered '$r7' — install.sh exits non-zero ($T_STATUS)" ||
		fail "R7: answered '$r7' — install.sh exits 0"
	fetched_nothing "R7: answered '$r7'"
	not_bootstrapped "R7: answered '$r7'"
done

# --- R8 ---------------------------------------------------------------------------
banner "R8 install-sh-refuses-an-unsupported-platform"
for r8 in 'FreeBSD amd64' 'Linux riscv64' 'MINGW64_NT-10.0 x86_64' 'Darwin ppc'; do
	set -- $r8
	new_case "r8-$1-$2"
	STUB_UNAME_S=$1 STUB_UNAME_M=$2
	answer yes
	t_exec run_install
	[ "$T_STATUS" != 0 ] && pass "R8: $1 $2 — install.sh exits non-zero ($T_STATUS)" ||
		fail "R8: $1 $2 — install.sh exits 0"
	for p in $PLATFORMS; do
		expect_said "$p" "R8: $1 $2 — install.sh names the supported platform $p"
	done
	expect_said 'cargo install --git' "R8: $1 $2 — install.sh prints the cargo install command"
	expect_said '--tag' "R8: $1 $2 — the cargo install command names a tag"
	fetched_nothing "R8: $1 $2, answered yes"
	not_bootstrapped "R8: $1 $2"
done

# --- R9 ---------------------------------------------------------------------------
banner "R9 install-sh-refuses-a-checksum-mismatch"
# A release whose file for the host differs from its SHA256SUMS line.
BAD="$SCRATCH/release-corrupt"
cp -R "$RELEASE" "$BAD"
printf 'corrupted\n' >>"$BAD/agentic-sdlc-$HOST"
new_case r9
answer yes
ON_PATH=1
# run_install_bad [args...] — run_install against the corrupted release.
run_install_bad() {
	_rb_release=$RELEASE
	RELEASE=$BAD
	run_install "$@"
	_rb_rc=$?
	RELEASE=$_rb_release
	return "$_rb_rc"
}
# shellcheck disable=SC2086 # BOOT_ARGS is three words on purpose
t_exec run_install_bad $BOOT_ARGS "$NAME" "$DESC"
[ "$T_STATUS" != 0 ] && pass "R9: a corrupted agentic-sdlc-$HOST — install.sh exits non-zero ($T_STATUS)" ||
	fail "R9: a corrupted agentic-sdlc-$HOST — install.sh exits 0"
expect_said "agentic-sdlc-$HOST" "R9: install.sh names the file whose checksum does not match"
grep -qx "fetched agentic-sdlc-$HOST" "$LOG" &&
	pass "R9: install.sh did download agentic-sdlc-$HOST on the yes" ||
	fail "R9: install.sh never fetched agentic-sdlc-$HOST — the mismatch was not reached"
grep -qx 'fetched SHA256SUMS' "$LOG" &&
	pass "R9: install.sh downloaded SHA256SUMS to check against" ||
	fail "R9: install.sh never fetched SHA256SUMS"
[ -e "$IDIR/agentic-sdlc" ] && fail "R9: a program was installed at $IDIR/agentic-sdlc" ||
	pass "R9: nothing installed in $IDIR"
left=$(find "$CASE" -type f ! -path '*/.git/*' 2>/dev/null | while IFS= read -r f; do
	cmp -s "$f" "$BAD/agentic-sdlc-$HOST" && printf '%s\n' "$f"
done)
[ -z "$left" ] && pass "R9: the corrupted download is deleted — no copy left under home, tmp or the repository" ||
	fail "R9: the corrupted download is left behind: $left"
not_bootstrapped "R9: a checksum mismatch"

# --- R10 --------------------------------------------------------------------------
banner "R10 install-sh-installs-and-bootstraps-on-a-yes"
# The sh arm: the program suite's — a copy of this tree, its own bootstrap.sh.
SH_ARM="$SCRATCH/sh-arm/demo-project"
t_kit_tree "$ROOT" "$SH_ARM"
t_git_identity "$SH_ARM" "Install Suite" "install@example.invalid"
git -C "$SH_ARM" add -A >/dev/null
mkdir -p "$SCRATCH/sh-arm/home"
# shellcheck disable=SC2086 # BOOT_ARGS is three words on purpose
(cd "$SH_ARM" && HOME="$SCRATCH/sh-arm/home" sh bootstrap.sh $BOOT_ARGS "$NAME" "$DESC" </dev/null >"$SCRATCH/sh-arm.log" 2>&1)
sh_rc=$?
[ "$sh_rc" = 0 ] && pass "R10: sh bootstrap.sh builds the sh arm's project" ||
	{ fail "R10: sh bootstrap.sh exited $sh_rc on the sh arm"; sed 's/^/        | /' "$SCRATCH/sh-arm.log"; }

# The install arm: the host's real platform, the install directory on PATH.
new_case r10
ON_PATH=1
answer yes
# shellcheck disable=SC2086
t_exec run_install $BOOT_ARGS "$NAME" "$DESC"
expect_status 0 "R10: answered yes on $HOST — install.sh exits 0"
R10_OUT="$T_OUT$T_ERR"
if [ -x "$IDIR/agentic-sdlc" ] && cmp -s "$IDIR/agentic-sdlc" "$RELEASE/agentic-sdlc-$HOST"; then
	pass "R10: $IDIR/agentic-sdlc is the release's agentic-sdlc-$HOST, executable"
else
	fail "R10: $IDIR/agentic-sdlc is absent, not executable, or not the release's agentic-sdlc-$HOST"
fi
installed=$(ls -A "$IDIR" 2>/dev/null | tr '\n' ' ')
[ "$installed" = 'agentic-sdlc ' ] && pass "R10: the install directory holds the program and nothing else" ||
	fail "R10: the install directory holds '$installed', not exactly agentic-sdlc"
for p in $PLATFORMS; do
	[ "$p" = "$HOST" ] && continue
	grep -qx "fetched agentic-sdlc-$p" "$LOG" &&
		fail "R10: install.sh downloaded agentic-sdlc-$p, another platform's file" ||
		pass "R10: install.sh did not download agentic-sdlc-$p"
done
grep -q '^unmapped ' "$LOG" && fail "R10: install.sh asked for a URL outside the release: $(grep '^unmapped ' "$LOG" | head -3 | tr '\n' ' ')" ||
	pass "R10: install.sh asked for nothing outside the release"
[ -n "$(tree_list "$SH_ARM")" ] && pass "R10: the sh arm's project is not empty" ||
	fail "R10: the sh arm's project is empty — the comparison would be vacuous"
diffs=$(tree_diff "$SH_ARM" "$CWD")
if [ -z "$diffs" ]; then
	pass "R10: install.sh's bootstrap and sh bootstrap.sh build identical projects, file for file"
else
	fail "R10: install.sh's project differs from sh bootstrap.sh's ($(printf '%s\n' "$diffs" | grep -c .) difference(s))"
	printf '%s\n' "$diffs" | head -40 | sed 's/^/        > /'
fi

# --- R11 --------------------------------------------------------------------------
banner "R11 install-sh-prints-the-path-line-off-path"
new_case r11
ON_PATH=0
answer yes
# shellcheck disable=SC2086
t_exec run_install $BOOT_ARGS "$NAME" "$DESC"
expect_status 0 "R11: the install directory off PATH — install.sh still installs, exit 0"
[ -x "$IDIR/agentic-sdlc" ] && pass "R11: the program is installed in $IDIR" ||
	fail "R11: no program at $IDIR/agentic-sdlc"
path_line=$(printf '%s\n%s\n' "$T_OUT" "$T_ERR" | grep 'PATH=' | grep -e "$IDIR" -e '.local/bin' | head -1)
if [ -n "$path_line" ]; then
	pass "R11: install.sh prints the line that adds the install directory to PATH: $path_line"
else
	fail "R11: install.sh prints no PATH= line naming the install directory"
	[ -n "$T_OUT" ] && printf '%s\n' "$T_OUT" | sed 's/^/        > /'
	[ -n "$T_ERR" ] && printf '%s\n' "$T_ERR" | sed 's/^/        | /'
fi
# The contrast: the R10 run, the directory on PATH, printed no such line.
if printf '%s\n' "$R10_OUT" | grep 'PATH=' | grep -q -e "$IDIR" -e '.local/bin'; then
	fail "R11: install.sh prints a PATH line when the install directory is already on PATH"
else
	pass "R11: with the install directory on PATH, no PATH line is printed"
fi

t_done "install.sh"
