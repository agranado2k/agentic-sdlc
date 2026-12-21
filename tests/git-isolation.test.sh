#!/bin/sh
# tests/git-isolation.test.sh — no suite's git reads the running user's global
# or system config, and no suite's git can open an editor (T-215).
#
# A developer whose global config carries `tag.gpgsign true` saw a plain
# `git tag pb` in a fixture become a signed tag that needs a message: git
# opened the editor and tests/gate-mode.test.sh hung with no output. CI never
# saw it — its runners carry no global config — so a suite's verdict hung on
# who ran it. This suite holds what keeps that out:
#
# - tests/lib.sh exports, at source time, a git config that ignores the
#   user's global and system files (GIT_CONFIG_GLOBAL at the harness's own
#   tests/fixtures/suite.gitconfig, GIT_CONFIG_NOSYSTEM=1), an editor that
#   fails rather than waits (GIT_EDITOR=false) and no merge auto-edit, over
#   whatever the caller's environment holds;
# - under a hostile global and system config — every signing switch on, an
#   ssh signing key that does not exist, an editor that leaves a mark — a
#   suite's git commits and tags in a bare fixture, opens no editor, and the
#   same git without the harness fails, so the hostility is real;
# - every suite under tests/ that commits or tags sources tests/lib.sh, and
#   the check that says so names a suite that does not.
#
# Kit-only: bootstrap.sh's KIT_ONLY list deletes it, like every suite.
#
# Usage: sh tests/git-isolation.test.sh

set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
. "$ROOT/tests/lib.sh"
cd "$ROOT" || exit 2
t_init

# --- a hostile machine ---------------------------------------------------------
# A home whose global config signs everything with a key that does not exist,
# a system config that does the same, and an editor that marks its opening and
# fails, so nothing here can hang.
HOSTILE="$SCRATCH/home"
MARK="$SCRATCH/editor-opened"
mkdir -p "$HOSTILE"
cat >"$SCRATCH/editor" <<EOF
#!/bin/sh
touch "$MARK"
exit 1
EOF
chmod +x "$SCRATCH/editor"
cat >"$HOSTILE/.gitconfig" <<EOF
[commit]
	gpgsign = true
[tag]
	gpgsign = true
	forceSignAnnotated = true
[gpg]
	format = ssh
[user]
	name = Hostile Machine
	email = hostile@example.invalid
	signingkey = $SCRATCH/no-such-key
[core]
	editor = $SCRATCH/editor
EOF
cp "$HOSTILE/.gitconfig" "$SCRATCH/system.gitconfig"

# hostile <cmd…> — the command on the hostile machine: its home, its system
# config, its editor, and none of the caller's git overrides.
hostile() {
	env -u GIT_CONFIG_GLOBAL -u GIT_CONFIG_NOSYSTEM -u GIT_EDITOR -u GIT_MERGE_AUTOEDIT \
		HOME="$HOSTILE" XDG_CONFIG_HOME="$HOSTILE/.config" GIT_CONFIG_SYSTEM="$SCRATCH/system.gitconfig" \
		EDITOR="$SCRATCH/editor" VISUAL="$SCRATCH/editor" "$@" </dev/null
}

# The fixture: a bare repository with no config of its own, one commit, one
# plain tag, then a commit with no message — which must fail without an editor.
cat >"$SCRATCH/fixture.sh" <<'EOF'
cd "$1" || exit 2
git init -q -b main repo && cd repo || exit 2
printf 'x\n' >f
git add f && git commit -q -m one || { echo "commit: failed"; exit 1; }
git tag pb || { echo "tag: failed"; exit 1; }
echo "tag: $(git cat-file -t pb)"
echo "signature: $(git log -1 --format=%G?)"
echo "author: $(git log -1 --format='%an <%ae>')"
printf 'y\n' >>f
git commit -q -a </dev/null >/dev/null 2>&1 && echo "bare commit: made" || echo "bare commit: refused"
EOF

# --- the harness's exports -----------------------------------------------------
banner "tests/lib.sh exports the isolation for every suite"
# $0 is a path under tests/, as a suite's is: lib.sh finds the kit from it.
t_exec hostile env GIT_CONFIG_GLOBAL="$HOSTILE/.gitconfig" GIT_EDITOR="$SCRATCH/editor" \
	sh -c '. "$1/tests/lib.sh" && sh -c "printf \"%s|%s|%s|%s\" \"\$GIT_CONFIG_GLOBAL\" \"\$GIT_CONFIG_NOSYSTEM\" \"\$GIT_EDITOR\" \"\$GIT_MERGE_AUTOEDIT\""' \
	"$ROOT/tests/probe" "$ROOT"
expect_out_is "$ROOT/tests/fixtures/suite.gitconfig|1|false|no" \
	"a suite and the programs it runs see the harness's config, no system config, a failing editor and no merge auto-edit, whatever the caller set"
[ -f "$ROOT/tests/fixtures/suite.gitconfig" ] && pass "the harness's config is a file in the tree" || fail "tests/fixtures/suite.gitconfig is missing"
[ -f "$ROOT/tests/fixtures/suite.gitconfig" ] && [ -z "$(git config --file "$ROOT/tests/fixtures/suite.gitconfig" --get-regexp 'sign|editor|hook' 2>/dev/null)" ] &&
	pass "the harness's config signs nothing, names no editor and no hooks" ||
	fail "the harness's config carries a signing, editor or hooks key"

# --- the hostile machine bites without the harness -----------------------------
banner "Without the harness, the hostile config bites"
rm -f "$MARK"
mkdir -p "$SCRATCH/bare"
t_exec hostile sh "$SCRATCH/fixture.sh" "$SCRATCH/bare"
expect_out_has "commit: failed" "a commit with no harness tries to sign with the missing key and fails"
rm -rf "$SCRATCH/bare/repo"
t_exec hostile sh -c 'cd "$1" && git init -q -b main repo && cd repo && git -c commit.gpgsign=false commit -q --allow-empty -m one && git tag pb' _ "$SCRATCH/bare"
[ -e "$MARK" ] && pass "a plain tag with no harness becomes a signed tag and opens the editor" ||
	fail "the hostile tag opened no editor — the probe proves nothing"

# --- the hostile machine does not bite a suite ---------------------------------
banner "Inside a suite, the hostile config is out of reach"
rm -f "$MARK"
mkdir -p "$SCRATCH/suite"
t_exec hostile sh -c '. "$1/tests/lib.sh" && sh "$2" "$3"' "$ROOT/tests/probe" "$ROOT" "$SCRATCH/fixture.sh" "$SCRATCH/suite"
expect_status 0 "the fixture runs to its end"
expect_out_has "tag: commit" "a plain tag stays a lightweight tag"
expect_out_has "signature: N" "the commit is not signed"
expect_out_has "author: Suite Harness <suite@example.invalid>" "a repo with no identity of its own commits as the harness's identity"
expect_out_has "bare commit: refused" "a commit that needs a message fails at once"
[ ! -e "$MARK" ] && pass "no editor was opened" || fail "a suite's git opened the editor"

# --- every suite that commits or tags sources the harness ----------------------
banner "Every suite that commits or tags sources tests/lib.sh"
# unisolated <dir> — one line per *.sh in the directory, the harness aside,
# that runs `git … commit` or `git … tag` and never sources lib.sh.
unisolated() {
	for _u in "$1"/*.sh; do
		[ "${_u##*/}" = lib.sh ] && continue
		grep -Eq 'git[^#]*[[:space:]](commit|tag)([[:space:]]|$)' "$_u" || continue
		grep -Eq '^[[:space:]]*\.[[:space:]].*lib\.sh' "$_u" || printf 'unisolated: %s\n' "${_u##*/}"
	done
}
mkdir -p "$SCRATCH/fixture-tests"
printf '#!/bin/sh\n. "$(dirname "$0")/lib.sh"\ngit -C "$R" commit -q -m x\n' >"$SCRATCH/fixture-tests/sourced.test.sh"
printf '#!/bin/sh\ngit -C "$R" tag pb\n' >"$SCRATCH/fixture-tests/bare.test.sh"
printf '#!/bin/sh\necho no git here\n' >"$SCRATCH/fixture-tests/quiet.test.sh"
t_exec unisolated "$SCRATCH/fixture-tests"
expect_out_is "unisolated: bare.test.sh" "the check names a suite that tags without sourcing the harness, and only it"
t_exec unisolated "$ROOT/tests"
expect_out_is "" "every suite under tests/ that commits or tags sources the harness"

t_done "no suite's git reads the user's config or opens an editor"
