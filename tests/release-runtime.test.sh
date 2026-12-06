#!/bin/sh
# tests/release-runtime.test.sh — the built program runs with no Rust
# toolchain and no language runtime (PRD-17, T-107).
#
# distribution/R2: the program SHALL run with no Rust toolchain and no language
# runtime installed. The release page's files are R2's manual demo, recorded
# in the diary; this suite holds the part a local build can show. The program
# is built from this tree, copied ALONE into a scratch directory, and run there
# with an emptied environment — no PATH, so no cargo, rustc, node or python can
# be found, and no CARGO_HOME or RUSTUP_HOME — and must report VERSION's
# version. The checker is driven red first on a stand-in that needs a toolchain
# on PATH, so a check that cannot fail is not mistaken for one that passed.
#
# With no cargo, the R2 test FAILS naming why — never skips.
#
# Kit-only: bootstrap.sh's KIT_ONLY list deletes it, like every suite.
#
# Usage: sh tests/release-runtime.test.sh

set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
. "$ROOT/tests/lib.sh"
cd "$ROOT" || exit 2
t_init

WANT=$(sed -n 's/^shared-layer:[[:space:]]*//p' "$ROOT/VERSION" | head -1)

# runs_bare <program> <version> — copy <program> alone into a fresh directory,
# run `<copy> version` there with an emptied environment, and print one
# finding when it fails or does not report <version>. Exit 1 when it falls short.
runs_bare() {
	_rb_dir=$(mktemp -d "$SCRATCH/bare.XXXXXX")
	cp "$1" "$_rb_dir/agentic-sdlc" && chmod +x "$_rb_dir/agentic-sdlc"
	_rb_out=$(cd "$_rb_dir" && env -i HOME="$_rb_dir" "$_rb_dir/agentic-sdlc" version 2>&1)
	_rb_rc=$?
	if [ "$_rb_rc" != 0 ]; then
		echo "bare: exited $_rb_rc with no toolchain on PATH: $(printf '%s' "$_rb_out" | head -3 | tr '\n' ' ')"
		return 1
	fi
	if ! printf '%s\n' "$_rb_out" | tr -s ' \t' '\n\n' | grep -qxF "$2"; then
		echo "version: reports '$_rb_out', not $2"
		return 1
	fi
	return 0
}

banner "The checker, driven red on stand-ins"
STAND="$SCRATCH/stand-in"
mkdir -p "$STAND"
printf '#!/bin/sh\ncargo run --quiet -- "$@"\n' >"$STAND/needs-cargo"
printf '#!/bin/sh\necho "agentic-sdlc 0.0.0"\n' >"$STAND/wrong-version"
out=$(runs_bare "$STAND/needs-cargo" "$WANT")
[ $? = 1 ] && printf '%s\n' "$out" | grep -q '^bare:' &&
	pass "a program that needs cargo on PATH is a finding" ||
	fail "a program that needs cargo on PATH is not caught — a rule it cannot fail is a claim"
out=$(runs_bare "$STAND/wrong-version" "$WANT")
[ $? = 1 ] && printf '%s\n' "$out" | grep -q '^version:' &&
	pass "a program reporting another version is a finding" ||
	fail "a program reporting another version is not caught"

banner "distribution/R2 the-program-runs-with-no-toolchain-or-runtime"
if ! command -v cargo >/dev/null 2>&1; then
	fail "R2: cargo is not on PATH, so this suite cannot build the program"
elif ! cargo build --release --quiet --bin agentic-sdlc --manifest-path "$ROOT/Cargo.toml" >"$SCRATCH/build.log" 2>&1; then
	fail "R2: the program did not build: $(tail -5 "$SCRATCH/build.log" | tr '\n' ' ')"
else
	target=$(cargo metadata --no-deps --format-version 1 --manifest-path "$ROOT/Cargo.toml" 2>/dev/null |
		sed -n 's/.*"target_directory":"\([^"]*\)".*/\1/p' | head -1)
	if [ -z "$target" ] || [ ! -x "$target/release/agentic-sdlc" ]; then
		fail "R2: the build left no executable agentic-sdlc under '${target:-?}/release'"
	elif out=$(runs_bare "$target/release/agentic-sdlc" "$WANT"); then
		pass "R2: the program, copied alone and run with no PATH, reports $WANT"
	else
		fail "R2: the program does not run on its own"
		printf '%s\n' "$out" | sed 's/^/        > /'
	fi
fi

t_done "the program runs with no toolchain and no runtime"
