#!/bin/sh
# tests/commit-gate-edges.test.sh — the commit gate's edges that
# tests/commit-gate.test.sh, T-134's approved and held acceptance suite, does
# not drive (PRD-19, factory ticket T-134).
#
# - with no program on PATH, or one that cannot run the gate, a commit lands
#   with one stderr line and nothing recorded, in `enforce` too;
# - gates/R10: a stamp's words are split at commas and blanks, read from the
#   trailers as git reads them; the list is the base's vocabulary policy, and
#   the shipped one where that policy declares no `verified-by`;
# - gates/R11: the `commit.stamp` names the tree the commit carries, whichever
#   way the commit picks its paths; the kit's own clones record under the
#   kit's trace policy; a message git aborts as empty records none, and one git
#   keeps is judged, with `-s` and under each cleanup mode;
# - gates/R12: a refusal says why and names the trailer;
# - gates/R13: a `suite` claim is unbacked where the trace is unconfigured, and
#   is read from the trace the base's policy names, never the branch's;
# - gates/R7, R8: the gate escapes on the third attempt after two blocks, and
#   a passing commit between blocks restarts the count;
# - a repository's first commit is not judged.
#
# THE SEAM: `git commit` in a fixture repository whose hooks path holds this
# tree's `.githooks/commit-msg`, as in the held suite, whose fixture shape is
# repeated here because a held file is not edited (the kit's ADR-0046). The
# program is built from this tree; no build FAILS every case. Every agent CLI
# is a stand-in that fails the suite when called.
#
# Kit-only: bootstrap.sh's KIT_ONLY list deletes it, like every suite.
#
# Usage: sh tests/commit-gate-edges.test.sh

set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
. "$ROOT/tests/lib.sh"
cd "$ROOT" || exit 2
t_init
t_as_human

banner "Build the agentic-sdlc program from this tree"
if BIN=$(t_build_program "$ROOT" "$SCRATCH/build.log"); then
	pass "built $BIN"
else
	fail "$BIN"
	BIN=/nonexistent/agentic-sdlc
fi
PROGDIR="$SCRATCH/prog"
OLDDIR="$SCRATCH/old"
NODIR="$SCRATCH/none"
SHADOW="$SCRATCH/shadow"
AGENT_LOG="$SCRATCH/agent-calls.log"
mkdir -p "$PROGDIR" "$OLDDIR" "$NODIR" "$SHADOW" "$SCRATCH/home"
ln -s "$BIN" "$PROGDIR/agentic-sdlc"
# A program older than the hook: any command it does not know is its usage
# line and exit 2.
printf '#!/bin/sh\necho "usage: agentic-sdlc version" >&2\nexit 2\n' >"$OLDDIR/agentic-sdlc"
chmod +x "$OLDDIR/agentic-sdlc"
: >"$AGENT_LOG"
for _cli in claude codex gemini opencode cursor-agent aider; do
	printf '#!/bin/sh\necho "%s $*" >>"%s"\nexit 99\n' "$_cli" "$AGENT_LOG" >"$SHADOW/$_cli"
	chmod +x "$SHADOW/$_cli"
done
# A PATH with no agentic-sdlc at all: the tools the hook and git need, linked.
for _t in sh git ls cat sed grep; do ln -s "$(command -v "$_t")" "$NODIR/$_t"; done

WITH="$SHADOW:$PROGDIR:$PATH"
TPOLICY="$SCRATCH/tpolicy.sh"
TDIR="$SCRATCH/trace"
printf "TRACE_DIR='%s'\n" "$TDIR" >"$TPOLICY"
CONFIG=$TPOLICY

# hermetic <PATH> <cmd…>
hermetic() {
	_h_path=$1
	shift
	env -u TRACE_SESSION -u TRACE_RUN -u TRACE_PARENT -u TRACE_DIR -u TRACE_QUIET -u POLICY_BASE \
		PATH="$_h_path" HOME="$SCRATCH/home" AGENTIC_SDLC_FEED=off TRACE_CONFIG="$CONFIG" "$@"
}
events() { cat "$TDIR"/events/*.jsonl 2>/dev/null; }
count() { events | grep -c "\"kind\":\"$1\"" || :; }
expect_count() { # <n> <kind> <label>
	_ec=$(count "$2")
	[ "$_ec" = "$1" ] && pass "$3" || fail "$3 — expected $1 $2, found $_ec: $(events)"
}
expect_event() { # <kind> <needle> <label>
	_ee=$(events | grep "\"kind\":\"$1\"" | tail -1)
	_t_has "$_ee" "$2" && pass "$3" || fail "$3 — the last $1 lacks $2: ${_ee:-none}"
}

# kit_scripts <dir> <mode> — the scripts the gate reaches, and its policy.
kit_scripts() {
	mkdir -p "$1/scripts"
	for _f in policy.sh trace.sh vocab.sh vocab.config.sh agents.lib.sh agents.config.sh; do
		cp "$ROOT/scripts/$_f" "$1/scripts/$_f"
	done
	t_write "$1" scripts/gates.config.sh "GATE_COMMIT_STAMP=$2
"
}
wire() {
	mkdir -p "$1/.githooks"
	cp "$ROOT/.githooks/commit-msg" "$1/.githooks/commit-msg"
	chmod +x "$1/.githooks/commit-msg"
	git -C "$1" config core.hooksPath .githooks
}
# fixture <mode> [<vocabulary policy body>] — REPO on feat/x, cut from a main
# that holds the scripts, the policy and the hook; a fresh trace.
fixture() {
	t_repo
	kit_scripts "$REPO" "$1"
	[ -n "${2:-}" ] && t_write "$REPO" scripts/vocab.config.sh "$2"
	mkdir -p "$REPO/.githooks"
	cp "$ROOT/.githooks/commit-msg" "$REPO/.githooks/commit-msg"
	t_commit "$REPO" "chore: base" >/dev/null
	git -C "$REPO" checkout -q -b feat/x
	wire "$REPO"
	rm -rf "$TDIR"
}
# commit <PATH> <message> [<git commit argument>…] — an empty commit with it.
commit() {
	_c_path=$1 _c_msg=$2
	shift 2
	printf '%b' "$_c_msg" >"$SCRATCH/msg"
	t_exec hermetic "$_c_path" git -C "$REPO" commit -q --allow-empty -F "$SCRATCH/msg" "$@"
}

banner "With no program, or an older one, a commit lands unjudged and says so"
fixture enforce
commit "$NODIR" 'feat: x\n'
expect_status 0 "no program on PATH: in enforce, an unstamped commit lands"
expect_err_has "not installed" "no program on PATH: one line names the missing program"
expect_err_has "install.sh" "no program on PATH: and how to install it"
commit "$SHADOW:$OLDDIR:$PATH" 'feat: y\n'
expect_status 0 "an older program: in enforce, an unstamped commit lands"
expect_err_has "exit 2" "an older program: one line names its exit"
expect_err_has "reinstall it with the kit's install.sh" "an older program: and the installer, which replaces it"
case $T_ERR in *usage:*) fail "an older program: its usage reached the committer: $T_ERR" ;; *) pass "an older program: its usage is not shown" ;; esac
[ -z "$(events)" ] && pass "neither commit recorded anything" || fail "recorded: $(events)"

banner "gates/R12 a refusal says why and names the trailer"
fixture enforce
commit "$WITH" 'feat: x\n'
expect_status 1 "gates/R12: an unstamped commit is refused"
expect_err_has "commit-stamp blocked missing on feat/x" "gates/R12: the refusal names the gate, the cause and the branch"
expect_err_has "Verified-by:" "gates/R12: and the trailer to add"
expect_count 1 commit.stamp "gates/R11: a refused commit was judged, so its commit.stamp is recorded"
commit "$WITH" 'feat: x\n\nVerified-by: suite, tested\n'
expect_status 1 "gates/R12: one unknown word among known ones is refused"
expect_err_has "'tested' is not one of" "gates/R12: the checker's refusal names the word"
expect_event commit.stamp '"words":"suite,tested"' "gates/R11: the commit.stamp holds every word"
commit "$WITH" 'feat: x\n\nVerified-by: <b>\n'
expect_event commit.stamp '"outcome":"unknown"' "gates/R11: a word the trace cannot hold still records its commit.stamp, unknown"

banner "gates/R13 a suite claim is held to the trace the base names, and an unconfigured one backs none"
fixture enforce
CONFIG="$SCRATCH/no-trace.sh"
printf "TRACE_DIR=''\n" >"$CONFIG"
commit "$WITH" 'feat: x\n\nVerified-by: suite\n'
expect_status 1 "gates/R13: with the trace unconfigured, a suite claim is refused"
expect_err_has "blocked unbacked on feat/x" "gates/R13: its cause is unbacked"
expect_err_has "trace is unconfigured" "gates/R13: the refusal says the trace is unconfigured"
expect_err_has "agentic-sdlc suite" "gates/R13: and names the suite runner"
commit "$WITH" 'feat: x\n\nVerified-by: review\n'
expect_status 0 "gates/R13: a word that is not checked lands there"
fixture enforce
CONFIG=
t_write "$REPO" scripts/trace.config.sh "TRACE_DIR='$TDIR'
"
git -C "$REPO" add -A
git -C "$REPO" commit -q --no-verify -m 'chore: a trace'
git -C "$REPO" branch -f main HEAD
t_write "$REPO" scripts/trace.config.sh "TRACE_DIR='$SCRATCH/forged'
"
git -C "$REPO" add -A
mkdir -p "$SCRATCH/forged/events"
printf '{"v":1,"kind":"suite.run","subject":"tree:%s","outcome":"pass"}\n' "$(git -C "$REPO" write-tree)" >"$SCRATCH/forged/events/2026-01-01.jsonl"
commit "$WITH" 'feat: x\n\nVerified-by: suite\n'
expect_status 1 "gates/R13: a passing run in the trace the branch's own policy names backs nothing"
expect_err_has "blocked unbacked on feat/x" "gates/R13: its cause is unbacked too"
CONFIG=$TPOLICY

banner "gates/R10 the words are read from the trailers as git reads them"
fixture enforce
commit "$WITH" 'feat: x\n\nVerified-by: suite, review\n'
expect_status 1 "gates/R10: two words, comma and blank apart, are two words: the suite claim among them is unbacked"
expect_event commit.stamp '"words":"suite,review"' "gates/R10: and are recorded comma-joined"
commit "$WITH" 'feat: x\n\nbody\n\n---\nafter a rule\n\nverified-by: manual\nCo-Authored-By: A <a@example.invalid>\n'
expect_status 0 "gates/R10: a rule in the body, another key case and a second trailer do not hide the stamp"
commit "$WITH" 'feat: x\n\nVerified-by: none\n\nMore body.\n'
expect_status 1 "gates/R10: a line in the body, no trailer, is no stamp"

banner "gates/R10 the list is the base's, and the shipped one where the base declares none"
fixture enforce
sed 's/^VOCAB_VERIFIED_BY=.*/VOCAB_VERIFIED_BY="suite none tested"/' "$ROOT/scripts/vocab.config.sh" >"$REPO/scripts/vocab.config.sh"
commit "$WITH" 'feat: widen\n\nVerified-by: tested\n' -a
expect_status 1 "gates/R10: a branch that adds a word to its own policy does not widen the list"
fixture enforce "VOCAB_FIELDS='tier'
VOCAB_TIER='planner'
"
commit "$WITH" 'feat: x\n\nVerified-by: tested\n'
expect_status 1 "gates/R10: a policy with no verified-by field holds the words to the shipped list"
commit "$WITH" 'feat: x\n\nVerified-by: none\n'
expect_status 0 "gates/R14: and none passes there"
fixture enforce "VOCAB_FIELDS='verified-by'
VOCAB_VERIFIED_BY='suite review'
"
commit "$WITH" 'feat: x\n\nVerified-by: none\n'
expect_status 0 "gates/R14: none passes under a list that leaves it out"
commit "$WITH" 'feat: x\n\nVerified-by: manual\n'
expect_status 1 "gates/R10: and another word that list leaves out is refused"

banner "gates/R11 the commit.stamp names the tree the commit carries"
fixture observe
echo one >"$REPO/a"
echo one >"$REPO/b"
git -C "$REPO" add a b
hermetic "$WITH" git -C "$REPO" commit -q -m 'feat: a and b'
echo two >"$REPO/a"
echo two >"$REPO/b"
git -C "$REPO" add b
commit "$WITH" 'feat: a alone\n' -- a
expect_status 0 "gates/R11: a commit naming its paths lands"
expect_event commit.stamp "\"subject\":\"tree:$(git -C "$REPO" rev-parse 'HEAD^{tree}')\"" "gates/R11: its commit.stamp names that commit's tree, not the index's"
WT="$SCRATCH/linked"
git -C "$REPO" worktree add -q "$WT" -b feat/linked
hermetic "$WITH" git -C "$WT" commit -q --allow-empty -m 'feat: linked'
expect_event gate.observe '"branch":"feat/linked"' "gates/R11: a linked worktree's commit names its own branch"
git -C "$REPO" checkout -q -b 'feat/café'
commit "$WITH" 'feat: accented\n'
expect_event gate.observe '"branch":"feat/caf_"' "gates/R11: a branch name the trace cannot hold is recorded in ASCII, never dropped"
git -C "$REPO" checkout -q --detach
commit "$WITH" 'feat: detached\n'
expect_status 0 "gates/R11: a commit on a detached HEAD lands"
expect_event gate.observe '"branch":"HEAD"' "gates/R11: and names the branch HEAD"

banner "gates/R11 a commit git aborts for an empty message is not recorded"
fixture enforce
echo x >"$REPO/f"
git -C "$REPO" add f
t_exec hermetic "$WITH" env GIT_EDITOR=true git -C "$REPO" commit -q
expect_err_has "empty commit message" "an editor left empty: git aborts the commit"
t_exec hermetic "$WITH" env GIT_EDITOR=true git -C "$REPO" commit -q -v
expect_err_has "empty commit message" "with the diff shown below it: git aborts too"
[ -z "$(events)" ] && pass "gates/R11: neither recorded a commit.stamp or a gate.block" || fail "gates/R11: recorded: $(events)"
t_exec hermetic "$WITH" git -C "$REPO" commit -q -m '# a comment is text with no editor'
expect_status 1 "gates/R12: a comment-shaped -m message is a message, and is judged"
printf '#!/bin/sh\n{ printf "feat: x\\n\\nVerified-by: review\\n"; cat "$1"; } >"$1.new" && mv "$1.new" "$1"\n' >"$SCRATCH/editor"
chmod +x "$SCRATCH/editor"
rm -rf "$TDIR"
t_exec hermetic "$WITH" env GIT_EDITOR="$SCRATCH/editor" git -C "$REPO" commit -q -v
expect_status 0 "gates/R10: a stamp typed above git's comments and the -v diff is read"
expect_event commit.stamp '"words":"review"' "gates/R11: and is the one recorded"

banner "gates/R11 a message is empty to the gate exactly when it is to git"
# as_git <made|aborted> <stamped|missing|-> <label> <git argument>… — git's own
# answer is the oracle: the commit it makes is judged, the one it aborts is not.
# EDIT is what the editor leaves in the file; unset, the file as git wrote it.
printf '#!/bin/sh\n[ -z "${EDIT+x}" ] || printf "%%b" "$EDIT" >"$1"\n' >"$SCRATCH/leaves"
chmod +x "$SCRATCH/leaves"
as_git() {
	_ag_want=$1 _ag_stamp=$2 _ag_label=$3
	shift 3
	rm -rf "$TDIR"
	_ag_head=$(git -C "$REPO" rev-parse HEAD)
	t_exec hermetic "$WITH" env GIT_EDITOR="$SCRATCH/leaves" git -C "$REPO" "$@"
	[ "$(git -C "$REPO" rev-parse HEAD)" = "$_ag_head" ] && _ag_got=aborted || _ag_got=made
	[ "$_ag_got" = "$_ag_want" ] || fail "$_ag_label: git $_ag_got the commit, expected $_ag_want: $T_ERR"
	if [ "$_ag_want" = made ]; then
		expect_event commit.stamp "\"outcome\":\"$_ag_stamp\"" "$_ag_label: git makes it, and the gate judges it $_ag_stamp"
	else
		expect_err_has "mpty commit message" "$_ag_label: git aborts it for an empty message"
		[ -z "$(events)" ] && pass "$_ag_label: git aborts it, and the gate records nothing" || fail "$_ag_label: recorded: $(events)"
	fi
}
STAMPED='feat: x

Verified-by: review'
fixture observe
git -C "$REPO" config alias.ci 'commit --cleanup=verbatim'
as_git aborted - "-s, no trailer, no other text" commit --allow-empty -s -m ''
as_git made stamped "-s, with a trailer" commit --allow-empty -s -m "$STAMPED"
as_git aborted - "-s, the editor left alone" commit --allow-empty -s
as_git made missing "-s, a subject and no trailer" commit --allow-empty -s -m 'feat: x'
as_git made missing "text after a sign-off" commit --allow-empty -m 'Signed-off-by: T <t@example.invalid>
more'
as_git made missing "a sign-off in another case" commit --allow-empty -m 'signed-off-by: T <t@example.invalid>'
as_git aborted - "verbatim, nothing at all" commit --allow-empty --cleanup=verbatim -m ''
as_git made missing "verbatim, no trailer, a blank" commit --allow-empty --cleanup=verbatim -m ' '
as_git made stamped "verbatim, with a trailer" commit --allow-empty --cleanup=verbatim -m "$STAMPED"
as_git made missing "verbatim, the editor left alone" commit --allow-empty --cleanup=verbatim
as_git made missing "verbatim and -s, no other text" commit --allow-empty --cleanup=verbatim -s -m ''
as_git made stamped "verbatim and -s, with a trailer" commit --allow-empty --cleanup=verbatim -s -m "$STAMPED"
as_git made missing "verbatim as an abbreviated option and its value" commit --allow-empty --clean verbatim -s -m ''
as_git made missing "verbatim from an alias" ci --allow-empty -s -m ''
as_git made missing "verbatim from git -c" -c commit.cleanup=verbatim commit --allow-empty -s -m ''
as_git aborted - "verbatim, then strip: the last one counts" commit --allow-empty --cleanup=verbatim --cleanup=strip -s -m ''
git -C "$REPO" config commit.cleanup verbatim
as_git made missing "verbatim from the configuration" commit --allow-empty -s -m ''
as_git aborted - "the option over the configuration" commit --allow-empty --cleanup=whitespace -s -m ''
as_git made missing "whitespace, then --no-clean: back to the configuration" commit --allow-empty --cleanup=whitespace --no-clean -s -m ''
as_git made missing "--no-cleanup falls back to the configuration" commit --allow-empty --no-cleanup -s -m ''
git -C "$REPO" config --unset commit.cleanup
as_git aborted - "strip, a comment with no editor" commit --allow-empty --cleanup=strip -m '# c'
as_git made missing "whitespace, the editor left alone: its comments are text" commit --allow-empty --cleanup=whitespace
EDIT='# c\n'
export EDIT
as_git aborted - "the editor leaves a comment" commit --allow-empty
as_git made missing "verbatim, the editor leaves a comment" commit --allow-empty --cleanup=verbatim
as_git made missing "scissors, the editor leaves a comment" commit --allow-empty --cleanup=scissors
unset EDIT
git -C "$REPO" checkout -q -b feat/side main
git -C "$REPO" commit -q --no-verify --allow-empty -m 'feat: side'
git -C "$REPO" checkout -q feat/x
as_git made missing "a merge's sign-off is a message to git" merge --no-ff --signoff -m '' feat/side
echo x >"$REPO/f"
git -C "$REPO" add f
git -C "$REPO" commit -q --no-verify -m 'feat: f here'
git -C "$REPO" checkout -q feat/side
echo y >"$REPO/f"
git -C "$REPO" add f
git -C "$REPO" commit -q --no-verify -m 'feat: f there'
git -C "$REPO" checkout -q feat/x
git -C "$REPO" merge -q --no-commit feat/side >/dev/null 2>&1
echo z >"$REPO/f"
git -C "$REPO" add f
EDIT='Signed-off-by: T <t@example.invalid>\n'
export EDIT
as_git aborted - "merge --continue, a sign-off alone" merge --continue
unset EDIT
fixture observe
if [ -r /proc/self/cmdline ]; then
	as_git made missing "a comment-shaped message that names strip" commit --allow-empty -m '# say --cleanup=strip'
fi
fixture enforce
t_exec hermetic "$WITH" git -C "$REPO" commit -q --allow-empty --cleanup=verbatim -m ' '
expect_status 1 "gates/R12: verbatim, in enforce a blank message git would keep is refused"
expect_count 1 gate.block "gates/R12: by the gate"

banner "gates/R7 gates/R8 two blocks in a row escape, and a pass between them restarts the count"
fixture enforce
commit "$WITH" 'feat: x\n'
commit "$WITH" 'feat: x\n\nVerified-by: none\n'
expect_count 1 gate.pass "gates/R8: a stamped commit after a block records one gate.pass"
commit "$WITH" 'feat: x\n'
commit "$WITH" 'feat: x\n'
expect_status 1 "gates/R8: the second block after the pass is still a block"
commit "$WITH" 'feat: x\n'
expect_status 0 "gates/R7: the third attempt in a row lands"
expect_count 1 gate.escape "gates/R7: with one gate.escape"

banner "A repository's first commit is not judged"
REPO="$SCRATCH/first"
git init -q -b main "$REPO"
git -C "$REPO" config user.name T
git -C "$REPO" config user.email t@example.invalid
git -C "$REPO" config commit.gpgsign false
kit_scripts "$REPO" enforce
wire "$REPO"
rm -rf "$TDIR"
git -C "$REPO" add -A
commit "$WITH" 'chore: root\n'
expect_status 0 "the root commit lands with no stamp, though no base can be read"
[ -z "$(events)$T_ERR" ] && pass "and says and records nothing" || fail "said '$T_ERR', recorded: $(events)"
commit "$WITH" 'feat: next\n'
expect_status 1 "the commit after it is judged at main"

banner "gates/R11 a kit clone's commit records under the kit's trace policy"
fixture observe
TDIR="$REPO/.trace"
CONFIG=
printf "TRACE_DIR='.trace'\n" >"$REPO/scripts/trace.kit.config.sh"
commit "$WITH" 'feat: x\n'
expect_count 1 commit.stamp "gates/R11: with no TRACE_CONFIG, the kit's trace policy is read"
rm -rf "$REPO/scripts/trace.kit.config.sh" "$TDIR"
cp "$ROOT/scripts/trace.config.sh" "$REPO/scripts/trace.config.sh"
commit "$WITH" 'feat: y\n'
expect_status 0 "an unconfigured trace lets the commit through"
[ -z "$(events)$T_ERR" ] && pass "and says and records nothing" || fail "said '$T_ERR', recorded: $(events)"

banner "No agent CLI was started"
[ -s "$AGENT_LOG" ] && fail "an agent CLI stand-in was called: $(cat "$AGENT_LOG")" || pass "no agent CLI was called"

t_done "commit-gate-edges"
