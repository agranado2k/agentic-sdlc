#!/bin/sh
# tests/program.test.sh — the `agentic-sdlc` program carries the kit and
# bootstraps a project (PRD-17, T-106).
#
# The kit ships one Rust program per release. This suite drives the BUILT
# program from the outside, the way a person runs it, and holds two claims:
#
# - R3: `agentic-sdlc version` prints the shared layer's version, the
#   `shared-layer:` value of VERSION in the tree it was built from;
# - R5: `agentic-sdlc bootstrap` produces the same project, file for file, as
#   `sh bootstrap.sh` run from a copy of that same tree — same paths, same
#   bytes, same symlink targets, same executable bits.
#
# The program is built here, from this tree, with cargo: `cargo build --release
# --bin agentic-sdlc` against the Cargo manifest at the repository's root, the
# binary read from the target directory cargo reports. With no cargo, no
# manifest, or a build that fails, every test FAILS naming why — a program
# this suite cannot build is a program it cannot vouch for, so it never skips.
#
# Kit-only: bootstrap.sh's KIT_ONLY list deletes it, like every suite.
#
# Usage: sh tests/program.test.sh

set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
. "$ROOT/tests/lib.sh"
cd "$ROOT" || exit 2
t_init

# The bootstrap answers both arms are given, so neither asks on a terminal.
BOOT_ARGS='--no-dogfood --no-agents --no-trace'
NAME='Demo Project'
DESC='A throwaway project built by the program suite.'

# --- the program --------------------------------------------------------------
# The program, built once through tests/lib.sh's t_build_program: BIN is the
# built program, or empty with BUILD_WHY naming why. Both tests read BIN.
BIN=''
BUILD_WHY=''
banner "Build the agentic-sdlc program from this tree"
if BIN=$(t_build_program "$ROOT" "$SCRATCH/build.log"); then
	pass "built $BIN"
else
	BUILD_WHY=$BIN
	BIN=''
	fail "$BUILD_WHY"
fi

# --- R3 -----------------------------------------------------------------------
banner "R3 version-prints-the-shared-layer-version"
want=$(sed -n 's/^shared-layer:[[:space:]]*\([0-9][0-9.]*[0-9]\)[[:space:]]*$/\1/p' "$ROOT/VERSION" | head -1)
[ -n "$want" ] && pass "VERSION names shared-layer $want" ||
	fail "VERSION names no shared-layer version — R3 has nothing to compare against"
if [ -z "$BIN" ]; then
	fail "R3: agentic-sdlc version cannot run — $BUILD_WHY"
else
	expect_exit 0 "R3: agentic-sdlc version exits 0" -- "$BIN" version
	# The version is a whole token on stdout: `0.126.1` or `agentic-sdlc 0.126.1`
	# reads, `0.126.10` does not.
	if [ -n "$want" ] && printf '%s\n' "$T_OUT" | tr -s ' \t' '\n\n' | grep -qxF "$want"; then
		pass "R3: agentic-sdlc version prints $want, VERSION's shared-layer version"
	else
		fail "R3: agentic-sdlc version does not print $want, VERSION's shared-layer version"
		[ -n "$T_OUT" ] && printf '%s\n' "$T_OUT" | sed 's/^/        > /'
	fi
fi

# --- the comparator -----------------------------------------------------------
# tree_list <dir> — every file and symlink under <dir>, .git excluded, one
# relative path per line, sorted.
tree_list() {
	(cd "$1" && find . -path ./.git -prune -o \( -type f -o -type l \) -print) | sed 's|^\./||' | sort
}

# tree_diff <a> <b> — one line per difference between two trees, file for file:
# a path in one only, a symlink target, a content, an executable bit. Prints
# nothing when they are identical.
tree_diff() {
	tree_list "$1" >"$SCRATCH/list.a"
	tree_list "$2" >"$SCRATCH/list.b"
	comm -23 "$SCRATCH/list.a" "$SCRATCH/list.b" | sed 's/^/only-in-sh-arm: /'
	comm -13 "$SCRATCH/list.a" "$SCRATCH/list.b" | sed 's/^/only-in-program-arm: /'
	comm -12 "$SCRATCH/list.a" "$SCRATCH/list.b" | while IFS= read -r _td_p; do
		_td_a="$1/$_td_p"
		_td_b="$2/$_td_p"
		if [ -L "$_td_a" ] || [ -L "$_td_b" ]; then
			{ [ -L "$_td_a" ] && [ -L "$_td_b" ] &&
				[ "$(readlink "$_td_a")" = "$(readlink "$_td_b")" ]; } ||
				echo "symlink-differs: $_td_p"
			continue
		fi
		cmp -s "$_td_a" "$_td_b" || echo "content-differs: $_td_p"
		_td_xa=0 _td_xb=0
		[ -x "$_td_a" ] && _td_xa=1
		[ -x "$_td_b" ] && _td_xb=1
		[ "$_td_xa" = "$_td_xb" ] || echo "mode-differs: $_td_p"
	done
}

# The comparator is not vacuous: two trees differing by one byte, one extra
# file and one executable bit are reported, each, and identical trees are not.
mkdir -p "$SCRATCH/cmp/a/d" "$SCRATCH/cmp/b/d"
printf 'one\n' >"$SCRATCH/cmp/a/d/f"
printf 'one\n' >"$SCRATCH/cmp/b/d/f"
printf '#!/bin/sh\n' >"$SCRATCH/cmp/a/x"
printf '#!/bin/sh\n' >"$SCRATCH/cmp/b/x"
chmod +x "$SCRATCH/cmp/a/x" "$SCRATCH/cmp/b/x"
[ -z "$(tree_diff "$SCRATCH/cmp/a" "$SCRATCH/cmp/b")" ] &&
	pass "the comparator reports nothing for identical trees" ||
	fail "the comparator reports a difference between identical trees"
printf 'two\n' >"$SCRATCH/cmp/b/d/f"
printf 'extra\n' >"$SCRATCH/cmp/b/extra"
chmod -x "$SCRATCH/cmp/b/x"
cmp_out=$(tree_diff "$SCRATCH/cmp/a" "$SCRATCH/cmp/b")
for want_line in 'content-differs: d/f' 'only-in-program-arm: extra' 'mode-differs: x'; do
	printf '%s\n' "$cmp_out" | grep -qxF "$want_line" &&
		pass "the comparator reports '$want_line'" ||
		fail "the comparator misses '$want_line' — a file-for-file claim it cannot fail is no claim"
done

# --- R5 -----------------------------------------------------------------------
banner "R5 bootstrap-matches-sh-bootstrap-file-for-file"
if [ -z "$BIN" ]; then
	fail "R5: agentic-sdlc bootstrap cannot run — $BUILD_WHY"
else
	# The sh arm: the kit demo's fixture — a copy of this tree as git hands it
	# over, a fresh repository, everything staged, then its own bootstrap.sh.
	# Both projects share a directory name, so nothing that reads it differs.
	SH_ARM="$SCRATCH/sh-arm/demo-project"
	t_kit_tree "$ROOT" "$SH_ARM"
	t_git_identity "$SH_ARM" "Program Suite" "program@example.invalid"
	git -C "$SH_ARM" add -A >/dev/null
	# shellcheck disable=SC2086 # BOOT_ARGS is three words on purpose
	(cd "$SH_ARM" && sh bootstrap.sh $BOOT_ARGS "$NAME" "$DESC" </dev/null >"$SCRATCH/sh-arm.log" 2>&1)
	sh_rc=$?
	[ "$sh_rc" = 0 ] && pass "R5: sh bootstrap.sh builds the sh arm's project" ||
		{ fail "R5: sh bootstrap.sh exited $sh_rc on the sh arm"; sed 's/^/        | /' "$SCRATCH/sh-arm.log"; }

	# The program arm: a fresh, empty repository, the program run inside it with
	# the same answers. What it carries is all it has: the tree is not beside it.
	BIN_ARM="$SCRATCH/program-arm/demo-project"
	mkdir -p "$BIN_ARM"
	t_git_identity "$BIN_ARM" "Program Suite" "program@example.invalid"
	# shellcheck disable=SC2086
	(cd "$BIN_ARM" && "$BIN" bootstrap $BOOT_ARGS "$NAME" "$DESC" </dev/null >"$SCRATCH/program-arm.log" 2>&1)
	bin_rc=$?
	[ "$bin_rc" = 0 ] && pass "R5: agentic-sdlc bootstrap builds the program arm's project" ||
		{ fail "R5: agentic-sdlc bootstrap exited $bin_rc on the program arm"; sed 's/^/        | /' "$SCRATCH/program-arm.log"; }

	[ -n "$(tree_list "$SH_ARM")" ] && pass "R5: the sh arm's project is not empty" ||
		fail "R5: the sh arm's project is empty — the comparison would be vacuous"
	diffs=$(tree_diff "$SH_ARM" "$BIN_ARM")
	if [ -z "$diffs" ]; then
		pass "R5: agentic-sdlc bootstrap and sh bootstrap.sh build identical projects, file for file"
	else
		fail "R5: agentic-sdlc bootstrap's project differs from sh bootstrap.sh's ($(printf '%s\n' "$diffs" | grep -c .) difference(s))"
		printf '%s\n' "$diffs" | head -40 | sed 's/^/        > /'
	fi
fi

# --- update's two quiet ends -------------------------------------------------
# `update` with nothing newer than the project says so and exits 0, asking
# nothing and fetching nothing; outside a project it refuses, exit 1. The
# release list is a local file (AGENTIC_SDLC_RELEASES), and curl on PATH is a
# stub that logs and fails, so a fetch would show.
banner "update-says-nothing-to-update-and-refuses-outside-a-project"
if [ -z "$BIN" ]; then
	fail "update cannot run — $BUILD_WHY"
else
	UPD="$SCRATCH/update"
	mkdir -p "$UPD/bin" "$UPD/newest" "$UPD/bare"
	printf '#!/bin/sh\necho "curl $*" >>"%s/curl.log"\nexit 6\n' "$UPD" >"$UPD/bin/curl"
	chmod +x "$UPD/bin/curl"
	: >"$UPD/curl.log"
	printf '[{"tag_name":"v999.2.0","body":"NOTES-999.2.0","assets":[]},{"tag_name":"v999.1.0","body":"NOTES-999.1.0","assets":[]}]\n' >"$UPD/releases.json"
	git -C "$UPD/newest" init -q
	printf 'shared-layer: 999.2.0\n' >"$UPD/newest/VERSION"
	# run_update <dir> — `agentic-sdlc update` from <dir>, no answer on stdin.
	run_update() {
		t_exec env PATH="$UPD/bin:$PATH" AGENTIC_SDLC_RELEASES="file://$UPD/releases.json" \
			sh -c 'cd "$1" && exec "$2" update </dev/null' _ "$1" "$BIN"
	}
	run_update "$UPD/newest"
	expect_status 0 "update in a project at the newest release exits 0"
	expect_said 'nothing to update' "update says there is nothing to update"
	expect_unsaid 'Type yes' "update asks nothing when nothing is newer"
	expect_unsaid 'NOTES-999' "update lists no release when nothing is newer"
	run_update "$UPD/bare"
	expect_status 1 "update outside a project exits 1"
	expect_said 'no project here' "update outside a project says it needs one"
	[ ! -s "$UPD/curl.log" ] && pass "neither run fetched anything" ||
		fail "update fetched: $(tr '\n' ' ' <"$UPD/curl.log")"
fi

# --- policy-values: its caller errors -------------------------------------------
# port/R5's reader refuses a call it cannot serve as a caller error, exit 2, one
# stderr line, nothing on stdout: a wrong argument count prints the usage, and a
# file it cannot read is named. Exit 78 is a refused policy FILE, never these.
banner "policy-values: a wrong argument count or an unreadable file is a caller error, exit 2"
if [ -z "$BIN" ]; then
	fail "policy-values cannot run — $BUILD_WHY"
else
	pv_case() { # <label> <cmd...> — exit 2, one stderr line, empty stdout
		_pv_label=$1
		shift
		t_exec "$@"
		expect_status 2 "$_pv_label exits 2"
		[ -z "$T_OUT" ] && pass "$_pv_label prints nothing on stdout" ||
			fail "$_pv_label printed on stdout: $T_OUT"
		[ "$(printf '%s\n' "$T_ERR" | grep -c '')" -eq 1 ] && [ -n "$T_ERR" ] &&
			pass "$_pv_label says one stderr line" ||
			fail "$_pv_label said $(printf '%s\n' "$T_ERR" | grep -c '') stderr lines"
	}
	pv_case "policy-values with no argument" "$BIN" policy-values
	expect_said 'usage: agentic-sdlc policy-values <file|->' "with no argument it prints its usage"
	pv_case "policy-values with two arguments" "$BIN" policy-values a b
	expect_said 'usage: agentic-sdlc policy-values <file|->' "with two arguments it prints its usage"
	pv_case "policy-values on a missing file" "$BIN" policy-values "$SCRATCH/no-such-policy.sh"
	expect_said "x $SCRATCH/no-such-policy.sh: cannot read it:" "a missing file is named as one it cannot read"
fi

# --- a non-UTF-8 argument is refused -------------------------------------------
# T-230: every command that reads its arguments as text refuses an argument that
# is not valid UTF-8 — exit 2, one stderr line naming its position, nothing on
# stdout — before doing anything, so it never acts on a mangled path. Each runs
# from a throwaway git repository holding its own HOME and trace directory, and
# that tree must be byte for byte what it was. The byte-for-byte forwards
# (failure-signature, coverage, check-table, vocab, stamp, policy) read bytes,
# never text, and are not refused: their own port suites hold what they print.
banner "a non-UTF-8 argument is refused with exit 2 and no side effect"
if [ -z "$BIN" ]; then
	fail "the non-UTF-8 refusal cannot run — $BUILD_WHY"
else
	U8="$SCRATCH/utf8"
	mkdir -p "$U8/home" "$U8/trace"
	git -C "$U8" init -q
	BAD=$(printf 'x\377y')
	u8_state() { (cd "$U8" && find . -path ./.git/objects -prune -o -print | LC_ALL=C sort && git status --porcelain) | cksum; }
	u8_case() { # <position> <args...> — exit 2, one line naming the position, no stdout, no change
		_u8_pos=$1
		shift
		_u8_before=$(u8_state)
		t_exec env HOME="$U8/home" XDG_CACHE_HOME="$U8/home" TRACE_DIR="$U8/trace" \
			sh -c 'cd "$1" && shift && exec "$@" </dev/null' _ "$U8" "$BIN" "$@"
		_u8_label="agentic-sdlc $(printf '%s ' "$@" | sed "s/$BAD/<non-UTF-8>/g")"
		expect_status 2 "$_u8_label exits 2"
		expect_out_is "" "$_u8_label prints nothing on stdout"
		[ "$T_ERR" = "agentic-sdlc: argument $_u8_pos is not valid UTF-8" ] &&
			pass "$_u8_label names argument $_u8_pos, on one line" ||
			fail "$_u8_label said: $T_ERR"
		[ "$(u8_state)" = "$_u8_before" ] && pass "$_u8_label changed nothing" ||
			fail "$_u8_label changed the tree it ran in"
	}
	u8_case 2 version "$BAD"
	u8_case 2 after-merge "$BAD"
	u8_case 3 trace emit "kind=$BAD"
	u8_case 4 trace emit kind=note "subject=$BAD"
	u8_case 2 policy-values "$BAD"
	u8_case 3 gate check "$BAD" --subject pr:#1 --branch b --reason other
	u8_case 8 gate pass g --subject pr:#1 --branch b "--base=$BAD"
	u8_case 2 suite "$BAD"
	u8_case 2 update "$BAD"
	u8_case 3 update --migrate "$BAD"
	u8_case 2 bootstrap "$BAD"
	u8_case 3 bootstrap --no-dogfood "$BAD"
	u8_case 1 "$BAD"
	# A byte-for-byte forward reads the argument as bytes: no refusal.
	t_exec "$BIN" coverage "$SCRATCH/$BAD" "$SCRATCH/$BAD"
	expect_unsaid 'not valid UTF-8' "coverage reads a non-UTF-8 path as bytes, unrefused"
	t_exec "$BIN" vocab "Tier: $BAD"
	expect_unsaid 'not valid UTF-8' "vocab reads a non-UTF-8 line as bytes, unrefused"
	t_exec "$BIN" stamp "$BAD"
	expect_unsaid 'not valid UTF-8' "stamp reads a non-UTF-8 argument as bytes, unrefused"
	t_exec "$BIN" policy read "$BAD" --base origin/main
	expect_unsaid 'not valid UTF-8' "policy reads a non-UTF-8 path as bytes, unrefused"
fi

t_done "the agentic-sdlc program"
