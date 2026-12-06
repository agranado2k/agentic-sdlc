#!/bin/sh
# tests/install-edges.test.sh — install.sh's refusals the approved suite does
# not reach (T-108; tests/install.test.sh holds R6 to R11 and is not edited).
#
# Each case answers `yes` and must still install nothing:
#
# - a SHA256SUMS that carries no line for the platform's file — an unlisted
#   file is unchecked, never trusted;
# - a newest-release query that fails (offline) — no release, no question;
# - a file the release does not hold (a 404) — no partial download kept.
#
# `curl` on PATH is a stub serving a scratch directory, `wget` and `uname` are
# stubbed as in tests/install.test.sh; no case reaches the network, and none
# needs the program built: every case stops before the install.
#
# Kit-only: bootstrap.sh's KIT_ONLY list deletes it, like every suite.
#
# Usage: sh tests/install-edges.test.sh

set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
. "$ROOT/tests/lib.sh"
cd "$ROOT" || exit 2
t_init

INSTALL="$ROOT/install.sh"
TAG=v9.9.9
STUBS="$SCRATCH/stubs"
mkdir -p "$STUBS"

cat >"$STUBS/uname" <<'EOF'
#!/bin/sh
case "$1" in -s) echo Linux ;; -m) echo x86_64 ;; *) echo Linux ;; esac
EOF
cat >"$STUBS/wget" <<'EOF'
#!/bin/sh
exit 1
EOF
# curl: STUB_OFFLINE=1 fails every URL; otherwise the API answers STUB_TAG and
# a releases/download URL serves STUB_RELEASE/<file>, 404 when it is absent.
cat >"$STUBS/curl" <<'EOF'
#!/bin/sh
url='' out=''
while [ "$#" -gt 0 ]; do
	case "$1" in
	-o) out=$2; shift ;;
	-H | --proto) shift ;;
	*://*) url=$1 ;;
	esac
	shift
done
echo "curl $url" >>"$STUB_LOG"
[ "${STUB_OFFLINE:-0}" = 1 ] && { echo "curl: (6) offline" >&2; exit 6; }
case "$url" in
*/releases/download/*)
	name=${url##*/}
	[ -f "$STUB_RELEASE/$name" ] || { echo "curl: (22) 404" >&2; exit 22; }
	echo "fetched $name" >>"$STUB_LOG"
	cat "$STUB_RELEASE/$name" >"$out"
	exit 0 ;;
*releases/latest*)
	printf '{\n  "tag_name": "%s"\n}\n' "$STUB_TAG"
	exit 0 ;;
esac
exit 6
EOF
chmod +x "$STUBS/uname" "$STUBS/wget" "$STUBS/curl"

# run_case <name> <release-dir> [offline] — install.sh answered yes, from an
# empty repository, HOME and TMPDIR under the case.
run_case() {
	CASE="$SCRATCH/case-$1"
	mkdir -p "$CASE/home" "$CASE/tmp" "$CASE/repo"
	git -C "$CASE/repo" init -q
	LOG="$CASE/stub.log"
	: >"$LOG"
	printf 'yes\n' >"$CASE/answer"
	t_exec sh -c 'cd "$1" && HOME="$2" TMPDIR="$3" PATH="$4" STUB_LOG="$5" STUB_RELEASE="$6" STUB_TAG="$7" STUB_OFFLINE="$8" sh "$9" --no-dogfood <"${10}"' \
		_ "$CASE/repo" "$CASE/home" "$CASE/tmp" "$STUBS:$PATH" "$LOG" "$2" "$TAG" "${3:-0}" "$INSTALL" "$CASE/answer"
}

# installed_nothing <label> — non-zero, no program, no download left behind.
installed_nothing() {
	[ "$T_STATUS" != 0 ] && pass "$1 — install.sh exits non-zero ($T_STATUS)" ||
		fail "$1 — install.sh exits 0"
	[ -e "$CASE/home/.local/bin/agentic-sdlc" ] && fail "$1 — a program was installed" ||
		pass "$1 — nothing installed"
	left=$(find "$CASE/tmp" "$CASE/repo" -name 'agentic-sdlc-*' 2>/dev/null)
	[ -z "$left" ] && pass "$1 — no download left under tmp or the repository" ||
		fail "$1 — a download is left behind: $left"
	[ -e "$CASE/repo/AGENTS.md" ] && fail "$1 — the repository was bootstrapped" ||
		pass "$1 — the repository holds no kit"
}

banner "A SHA256SUMS with no line for the file"
REL="$SCRATCH/release-unlisted"
mkdir -p "$REL"
printf '#!/bin/sh\nexit 0\n' >"$REL/agentic-sdlc-linux-x86_64"
printf '%s  agentic-sdlc-macos-aarch64\n' \
	0000000000000000000000000000000000000000000000000000000000000000 >"$REL/SHA256SUMS"
run_case unlisted "$REL"
installed_nothing "unlisted file"
expect_said 'agentic-sdlc-linux-x86_64' "unlisted file — install.sh names the file it could not check"

banner "The newest-release query fails"
run_case offline "$REL" 1
installed_nothing "offline"
expect_unsaid 'Answer yes' "offline — install.sh asks nothing it cannot say a release for"
grep -q '^fetched ' "$LOG" && fail "offline — a file was fetched" || pass "offline — no file fetched"

banner "The release does not hold the platform's file"
EMPTY="$SCRATCH/release-empty"
mkdir -p "$EMPTY"
cp "$REL/SHA256SUMS" "$EMPTY/SHA256SUMS"
run_case missing "$EMPTY"
installed_nothing "missing file"
expect_said 'agentic-sdlc-linux-x86_64' "missing file — install.sh names the file it could not download"

t_done "install.sh's edges"
