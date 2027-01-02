#!/bin/sh
# tests/evidence-crap-edges.test.sh — the edges of `agentic-sdlc evidence crap
# --base <ref>` its acceptance suite (tests/evidence-crap.test.sh) leaves open
# (PRD-20, T-157; evidence/R1, evidence/R3, evidence/R7; the kit's ADR-0065).
#
# WHAT IT HOLDS.
#
# - The change is the one since the MERGE BASE: a base that moved on adds
#   nothing of its own to it, while the policy is read at the base's tip.
# - Of a changed file's functions, only those whose text the change added or
#   changed are judged (here in JavaScript; the other languages in the
#   program's unit tests); one it cannot find or match is judged, and a run
#   left with none says so (T-260).
# - Every file the change added or modified is before crapper, a renamed one
#   and one git ignores among them.
# - A crapper that fails, writes no result, or writes one that cannot be read
#   is `unavailable`, exit 69: never a pass.
# - Nothing is left behind — no worktree, no scratch — a signal included; and
#   the index a hook names in the environment is not written.
# - A signal ends what crapper started, and a closed stdout loses no event.
# - Coverage is offered to a JavaScript change whose tree names none, and the
#   package managers crapper may start are told to stay offline.
# - A list of scores too long for an event's line is the event's blob.
# - The trace holds the event to its shapes: full commit ids, no sentence.
#
# THE SEAM is the acceptance suite's: a stand-in `crapper` on PATH. This one
# reads each file `git status` lists as added or modified and scores what the
# file says of itself, a `// crap [<namespace>#]<name> <score>` line per function; CRAPPER_IS
# makes it fail in one named way.
#
# HERMETIC. `env -i`, a scratch HOME, TMPDIR and trace, the release feed off.
# The program is built from this tree; no cargo, or a failed build, FAILS
# every case naming why — never a skip.
#
# Kit-only: bootstrap.sh's KIT_ONLY list deletes it, like every suite.
#
# Usage: sh tests/evidence-crap-edges.test.sh

set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
. "$ROOT/tests/lib.sh"
cd "$ROOT" || exit 2
t_init
SCRATCH=$(cd "$SCRATCH" && pwd -P)
POLICY=scripts/evidence.config.sh

banner "Build the agentic-sdlc program from this tree"
if BIN=$(t_build_program "$ROOT" "$SCRATCH/build.log"); then
	pass "built $BIN"
else
	fail "$BIN"
	BIN=/nonexistent/agentic-sdlc
fi
mkdir -p "$SCRATCH/bin" "$SCRATCH/home" "$SCRATCH/tmp"
ln -s "$BIN" "$SCRATCH/bin/agentic-sdlc"
cat >"$SCRATCH/bin/crapper" <<END
#!/bin/sh
case \${CRAPPER_IS-} in
exit*) exit "\${CRAPPER_IS#exit}" ;;
silent) exit 0 ;;
slow) sleep 60 & echo \$! >"$SCRATCH/started"; wait ;;
esac
cp package.json "$SCRATCH/offered" 2>/dev/null
env >"$SCRATCH/env"
git status --porcelain --untracked-files=all | sed -n '/^D/d; /^.D/d; s/^...//p' >"$SCRATCH/selected"
while read -r f; do sed -n 's|^// crap ||p' "\$f"; done <"$SCRATCH/selected" >"$SCRATCH/found"
[ -s "$SCRATCH/found" ] || { echo 'No source files to analyze.'; exit 0; }
mkdir -p .metrics
{
	echo '{:entries ['
	[ "\${CRAPPER_IS-}" = garbled ] && echo '{:name "cut'
	sed 's|^\(.*\) \([^ ]*\)$|{:name "\1" :namespace "m" :complexity 1 :coverage 0.0 :crap \2}|
		s|:name "\([^"#]*\)#\([^"]*\)" :namespace "m"|:name "\2" :namespace "\1"|' "$SCRATCH/found"
	echo ']}'
} >.metrics/crap.edn
END
chmod +x "$SCRATCH/bin/crapper"

# fixture — a project on main carrying the kit's shipped scripts, with a
# branch checked out. Sets FIX, FORK and a fresh trace, TDIR.
FIX_N=0
fixture() {
	t_repo
	FIX=$REPO
	FIX_N=$((FIX_N + 1))
	mkdir -p "$FIX/scripts"
	for _f in "$ROOT"/scripts/*.sh; do
		case $_f in *.kit.*) ;; *) cp "$_f" "$FIX/scripts/" ;; esac
	done
	t_write "$FIX" old.js '// crap old 99
'
	t_write "$FIX" .gitignore 'dist/
'
	t_commit "$FIX" "chore: base" >/dev/null
	FORK=$(git -C "$FIX" rev-parse HEAD)
	git -C "$FIX" checkout -q -b feat/x
	TDIR="$SCRATCH/trace-$FIX_N"
	printf "TRACE_DIR='%s'\n" "$TDIR" >"$SCRATCH/trace.config.sh"
}
# crap [<NAME=value>…] — the run against main, those in its environment.
crap() {
	t_exec env -i PATH="$SCRATCH/bin:$PATH" HOME="$SCRATCH/home" TMPDIR="$SCRATCH/tmp" AGENTIC_SDLC_FEED=off \
		GIT_CONFIG_NOSYSTEM=1 TRACE_CONFIG="$SCRATCH/trace.config.sh" "$@" \
		sh -c 'cd "$1" && exec agentic-sdlc evidence crap --base "${BASE-main}"' _ "$FIX"
}
event() { cat "$TDIR"/events/*.jsonl 2>/dev/null | grep '"kind":"evidence.crap"' || :; }
nothing_left() { # <label>
	if [ -z "$(ls -A "$SCRATCH/tmp")" ] && [ "$(git -C "$FIX" worktree list | wc -l | tr -d ' ')" = 1 ]; then
		pass "$1"
	else
		fail "$1 — left: $(ls -A "$SCRATCH/tmp" | head -3) $(git -C "$FIX" worktree list | tail -n +2)"
	fi
}

banner "evidence/R1: the change is the one since the merge base"
fixture
t_write "$FIX" mine.js '// crap mine 4
'
HEAD_SHA=$(t_commit "$FIX" "feat: mine")
git -C "$FIX" checkout -q main
t_write "$FIX" theirs.js '// crap theirs 50
'
sed 's/^EVIDENCE_CRAP_THRESHOLD=.*/EVIDENCE_CRAP_THRESHOLD=3/' "$ROOT/$POLICY" >"$FIX/$POLICY"
t_commit "$FIX" "feat: theirs, and a lower threshold" >/dev/null
git -C "$FIX" checkout -q feat/x
crap
_t_has "$T_OUT" 'm#mine 4' && ! _t_has "$T_OUT" theirs && ! _t_has "$T_OUT" old && pass "what the base gained since is not scored" ||
	fail "want mine alone: $T_OUT (stderr: $T_ERR)"
_t_has "$(event)" "\"base\":\"$FORK\"" && _t_has "$(event)" "\"head\":\"$HEAD_SHA\"" && _t_has "$(event)" "\"subject\":\"commit:$HEAD_SHA\"" &&
	pass "evidence/R3: the event names the merge base, and the head as its subject" || fail "the event's ids: $(event)"
expect_status 1 "the policy is the base's tip's: 4 is over its threshold of 3, exit 1"
_t_has "$T_OUT" 'm#mine 4 over' && pass "and the line says so" || fail "no 'over' on the line: $T_OUT"

banner "evidence/R1: every added or modified file is before crapper"
fixture
git -C "$FIX" mv old.js renamed.js
t_write "$FIX" dist/out.js '// crap ignored 5
'
git -C "$FIX" add -f dist/out.js
t_commit "$FIX" "feat: a rename, a new file and an ignored one" >/dev/null
mkdir -p "$FIX/.git/live-hooks"
printf '#!/bin/sh\n: >%s\n' "'$SCRATCH/hooked'" >"$FIX/.git/live-hooks/post-checkout"
chmod +x "$FIX/.git/live-hooks/post-checkout"
git -C "$FIX" config core.hooksPath "$FIX/.git/live-hooks"
crap
for w in 'old 99' 'ignored 5'; do
	_t_has "$T_OUT" "m#$w" && pass "scored: $w" || fail "not scored: $w — $T_OUT (stderr: $T_ERR)"
done
[ ! -e "$SCRATCH/hooked" ] && pass "no hook of the project's is run for the throwaway worktree" || fail "the project's post-checkout hook ran"
nothing_left "and nothing is left behind"

# judges <label> <status> <function>… — the last run judged those alone.
judges() {
	_j_l=$1 _j_s=$2
	shift 2
	_j_got=$(printf '%s\n' "$T_OUT" | sed -n 's/^m#\([^ ]*\) .*/\1/p' | LC_ALL=C sort | tr '\n' ' ')
	if [ "$T_STATUS" = "$_j_s" ] && [ "$_j_got" = "${*:+$* }" ]; then
		pass "$_j_l"
	else
		fail "$_j_l — want exit $_j_s judging '$*', got exit $T_STATUS judging '$_j_got' ($T_ERR)"
	fi
}
# based <file> <text> — a fresh fixture whose base holds that file too.
based() {
	fixture
	git -C "$FIX" checkout -q main
	t_write "$FIX" "$1" "$2"
	t_commit "$FIX" "feat: $1" >/dev/null
	git -C "$FIX" checkout -q -B feat/x
}
BODY_OLD='// crap old 50
export function old(n) {
  if (n) return 1;

  return 0;
}
'
BODY_OTHER='
// crap other 10
export const other = (n) => {
  return n;
};
'

banner "evidence/R1: a function whose text the change left alone is not judged"
based lib.js "$BODY_OLD$BODY_OTHER"
t_write "$FIX" lib.js "$BODY_OLD$(printf '%s' "$BODY_OTHER" | sed 's/return n;/return n + 1;/')
"
t_commit "$FIX" "feat: change other" >/dev/null
crap
judges "an untouched function at 50 beside a changed one at 10: a pass, the changed one alone" 0 other
_t_has "$(event)" '"functions":"1"' && _t_has "$(event)" '"scores":"m#other=10"' && ! _t_has "$(event)" '"reason"' &&
	pass "evidence/R3: and the event holds that one alone" || fail "the event: $(event)"
[ "$(printf '%s\n' "$T_OUT" | tail -1)" = 'crap: pass' ] && pass "its last line is crap: pass" || fail "its last line: $T_OUT"
t_write "$FIX" lib.js "$(printf '%s' "$BODY_OLD" | sed 's/crap old 50/crap old 80/')
$BODY_OTHER"
t_commit "$FIX" "feat: only its score moved" >/dev/null
crap
judges "an untouched function whose score moved is not judged" 0

banner "evidence/R1: a new function, one named with two words and one rewritten are judged"
based lib.js "$BODY_OLD"
t_write "$FIX" lib.js "$BODY_OLD
// crap fresh 50
export const fresh = (n) => n;
"
t_commit "$FIX" "feat: a new function" >/dev/null
crap
judges "a new function at 50 is over" 1 fresh
t_write "$FIX" lib.js "$BODY_OLD
// crap two words 50
"
t_commit "$FIX" "feat: a name of two words" >/dev/null
crap
judges "a function crapper names with two words is over, shown as ?" 1 '?'
t_write "$FIX" lib.js "$(printf '%s' "$BODY_OLD" | sed 's/if (n)/if (n > 1)/')
"
t_commit "$FIX" "feat: rewrite old" >/dev/null
crap
judges "a function rewritten and still at 50 is over" 1 old
t_write "$FIX" lib.js "$(printf '%s' "$BODY_OLD" | sed 's/old/young/')
"
t_commit "$FIX" "feat: rename old" >/dev/null
crap
judges "a renamed function is judged as added" 1 young
t_write "$FIX" lib.js '// nothing here now
'
t_write "$FIX" elsewhere.js "$BODY_OLD"
t_commit "$FIX" "feat: move old to another file" >/dev/null
crap
judges "a function moved to another file is judged as added" 1 old

banner "evidence/R1: two functions of one name are judged together"
based lib.js "$BODY_OLD"
t_write "$FIX" lib.js "// touched
$BODY_OLD"
t_write "$FIX" second.js "$BODY_OLD"
t_commit "$FIX" "feat: a namesake" >/dev/null
crap
judges "crapper does not say which one is new, so both are judged" 1 old old

based src/lib.js "$(printf '%s' "$BODY_OLD" | sed 's/crap old/crap src.lib#old/')
"
t_write "$FIX" src/lib.js "// touched
$(cat "$FIX/src/lib.js")
"
t_write "$FIX" src/second.js "$(printf '%s' "$BODY_OLD" | sed 's/crap old 50/crap src.second#old 10/')
"
t_commit "$FIX" "feat: a namesake in a namespace of its own" >/dev/null
crap
expect_status 0 "an untouched function at 50 is not over for a new namesake in another file"
_t_has "$T_OUT" 'src.second#old 10' && ! _t_has "$T_OUT" 'src.lib#old' && pass "where the namespace is a file's path, only its own file is asked" || fail "want src.second#old alone: $T_OUT"

banner "evidence/R1, evidence/R3: a run with no function to judge says so, and is a pass"
none_judged() { # <label> <reason>
	judges "$1: a pass, and no function judged" 0
	[ "$(printf '%s\n' "$T_OUT" | tail -1)" = 'crap: pass, no function to judge' ] && pass "$1: the last line says so" || fail "$1: the last line: $T_OUT"
	_t_has "$(event)" '"outcome":"pass"' && _t_has "$(event)" '"functions":"0"' && _t_has "$(event)" "\"reason\":\"$2\"" &&
		pass "$1: and so does the event" || fail "$1: the event: $(event)"
}
fixture
t_write "$FIX" NOTES.md 'notes
'
t_commit "$FIX" "docs: notes" >/dev/null
crap
none_judged "crapper scored nothing" 'crapper scored no function'
based lib.js "$BODY_OLD"
t_write "$FIX" lib.js "// a comment at the top
$BODY_OLD"
t_commit "$FIX" "docs: a comment" >/dev/null
crap
none_judged "no scored function changed" 'no function crapper scored was added or changed'

banner "evidence/R7: a crapper that gives no result is unavailable, never a pass"
fixture
t_write "$FIX" mine.js '// crap mine 4
'
t_commit "$FIX" "feat: mine" >/dev/null
for how in 'exit1:crapper exited 1' 'exit2:crapper exited 2' 'silent:crapper left no result' "garbled:crapper's result could not be read"; do
	rm -rf "$TDIR"
	crap "CRAPPER_IS=${how%%:*}"
	expect_status 69 "${how%%:*}: exit 69"
	[ "$(event | grep -c '"outcome":"unavailable"')" = 1 ] && _t_has "$(event)" "\"reason\":\"${how#*:}\"" &&
		pass "${how%%:*}: one event, unavailable, and why" || fail "${how%%:*}: $(event)"
done
nothing_left "and nothing is left behind"

banner "A signal ends the run with nothing left behind and nothing recorded"
rm -rf "$TDIR" "$SCRATCH/started"
env -i PATH="$SCRATCH/bin:$PATH" HOME="$SCRATCH/home" TMPDIR="$SCRATCH/tmp" AGENTIC_SDLC_FEED=off CRAPPER_IS=slow \
	TRACE_CONFIG="$SCRATCH/trace.config.sh" sh -c 'cd "$1" && exec agentic-sdlc evidence crap --base main' _ "$FIX" >/dev/null 2>&1 &
run=$!
n=0
while [ ! -s "$SCRATCH/started" ] && [ "$n" -lt 100 ]; do
	sleep 0.2
	n=$((n + 1))
done
grandchild=$(cat "$SCRATCH/started")
kill -TERM "$run"
# Looked for before the run is waited for: a run that does not end it waits
# out its whole sleep, and would find it gone.
n=0
while kill -0 "$grandchild" 2>/dev/null && [ "$n" -lt 50 ]; do
	sleep 0.2
	n=$((n + 1))
done
if [ -z "$grandchild" ]; then
	fail "crapper never started its child"
elif kill -0 "$grandchild" 2>/dev/null; then
	fail "the process crapper started still runs"
	kill "$grandchild"
else
	pass "what crapper started is ended with it"
fi
wait "$run"
_sig=$?
[ "$_sig" = 143 ] && pass "TERM: exit 143" || fail "TERM: exit $_sig, not 143"
[ -z "$(event)" ] && pass "no event" || fail "an event was recorded: $(event)"
nothing_left "no worktree and no scratch"

banner "evidence/R3: a reader that closes the pipe early loses lines, never the event"
rm -rf "$TDIR"
env -i PATH="$SCRATCH/bin:$PATH" HOME="$SCRATCH/home" TMPDIR="$SCRATCH/tmp" AGENTIC_SDLC_FEED=off \
	TRACE_CONFIG="$SCRATCH/trace.config.sh" sh -c 'cd "$1" && { agentic-sdlc evidence crap --base main 2>"$2/err"; echo $? >"$2/status"; } | :' _ "$FIX" "$SCRATCH"
[ "$(event | grep -c '"outcome":"pass"')" = 1 ] && [ "$(cat "$SCRATCH/status")" = 0 ] && [ ! -s "$SCRATCH/err" ] &&
	pass "one event, exit 0, nothing on stderr" || fail "event: $(event), exit $(cat "$SCRATCH/status"), stderr: $(head -2 "$SCRATCH/err")"

banner "evidence/R1: coverage is Node's own where the project names none, and nothing is fetched"
offered() { # — the last run's package.json, as crapper saw it
	cat "$SCRATCH/offered" 2>/dev/null
}
rm -f "$SCRATCH/offered"
crap
_t_has "$(offered)" '"coverage":"' && _t_has "$(offered)" 'node --test --experimental-test-coverage --test-reporter=lcov' &&
	! _t_has "$(offered)" ependencies && pass "no package.json: a coverage script, and no dependency" || fail "offered: $(offered)"
[ ! -e "$FIX/package.json" ] && pass "and none in the caller's checkout" || fail "a package.json was written in the caller's checkout"
if command -v node >/dev/null 2>&1; then
	mkdir -p "$SCRATCH/node/test"
	cp "$SCRATCH/offered" "$SCRATCH/node/package.json"
	echo 'export const f = (n) => n;' >"$SCRATCH/node/f.mjs"
	echo "import test from 'node:test'; import { f } from '../f.mjs'; test('f', () => f(1));" >"$SCRATCH/node/test/f.test.mjs"
	(cd "$SCRATCH/node" && sh -c "$(sed 's/.*"coverage":"\([^"]*\)".*/\1/' package.json)") >/dev/null 2>&1
	grep -q '^SF:.*f.mjs' "$SCRATCH/node/coverage/lcov.info" 2>/dev/null && pass "and the script writes coverage/lcov.info" || fail "the offered script wrote no LCOV for f.mjs"
else
	pass "no node here: the offered script is not run"
fi
for v in npm_config_offline=true PIP_NO_INDEX=1 UV_OFFLINE=1 CARGO_NET_OFFLINE=true; do
	grep -qx "$v" "$SCRATCH/env" && pass "crapper runs with $v" || fail "crapper runs without $v"
done
t_write "$FIX" package.json '{"name":"its-own"}
'
t_commit "$FIX" "chore: a package of its own" >/dev/null
crap
[ "$(offered)" = '{"name":"its-own"}' ] && pass "a project's own package.json is left as it is" || fail "its package.json became: $(offered)"
fixture
t_write "$FIX" lib.py '# crap py 2
'
t_commit "$FIX" "feat: python alone" >/dev/null
rm -f "$SCRATCH/offered"
crap
[ -z "$(offered)" ] && pass "a change with no JavaScript is offered none" || fail "offered: $(offered)"

banner "evidence/R1: the index a hook names is not written"
cp "$FIX/.git/index" "$SCRATCH/index"
before=$(cksum <"$SCRATCH/index")
crap GIT_INDEX_FILE="$SCRATCH/index" GIT_DIR="$FIX/.git"
expect_status 0 "the run scores as it does outside a hook"
[ "$(cksum <"$SCRATCH/index")" = "$before" ] && pass "the named index is as it was" || fail "the named index was written"

banner "evidence/R3: a list of scores past the event's line is its blob"
fixture
i=0
while [ "$i" -lt 400 ]; do
	echo "// crap function_number_$i 2.5"
	i=$((i + 1))
done >"$FIX/many.js"
t_commit "$FIX" "feat: many functions" >/dev/null
crap
expect_status 0 "400 functions: a pass"
ev=$(event)
blob=$(printf '%s\n' "$ev" | sed -n 's/.*"blob":"\([0-9a-f]*\)".*/\1/p')
[ "$(printf '%s\n' "$ev" | grep -c .)" = 1 ] && _t_has "$ev" '"functions":"400"' && pass "one event, its count on the line" || fail "the event: $(printf '%s' "$ev" | cut -c1-300)"
[ -n "$blob" ] && [ "$(grep -c '^m#function_number_[0-9]*=2.5$' "$TDIR/blobs/$(printf '%s' "$blob" | cut -c1-2)/$blob")" = 400 ] &&
	pass "and every score in its blob" || fail "the blob '$blob' does not hold the 400 scores"

banner "evidence/R1: a value out of shape in the base's policy fails closed, exit 3"
for bad in EVIDENCE_CRAPPER_PIN=main EVIDENCE_CRAPPER_PIN= EVIDENCE_CRAP_THRESHOLD=nan; do
	fixture
	git -C "$FIX" checkout -q main
	sed "s/^${bad%%=*}=.*/$bad/" "$ROOT/$POLICY" >"$FIX/$POLICY"
	t_commit "$FIX" "chore: a policy with $bad" >/dev/null
	git -C "$FIX" checkout -q feat/x
	crap
	expect_status 3 "$bad: exit 3"
	_t_has "$T_ERR" "fail-closed invalid $POLICY (${bad%%=*})" && [ -z "$T_OUT$(event)" ] &&
		pass "$bad: the line that names it, no score and no event" || fail "$bad: stderr: $T_ERR, stdout: $T_OUT, event: $(event)"
done

banner "A caller error is exit 2, and records nothing"
fixture
refused() { # <label> — the last run was a caller error
	[ "$T_STATUS" = 2 ] && [ -n "$T_ERR" ] && [ -z "$(event)" ] && pass "$1" || fail "$1 — exit $T_STATUS, stderr: $T_ERR, event: $(event)"
}
crap BASE=no-such-ref
refused "a base that names no commit"
crap BASE=
refused "an empty base"
git -C "$FIX" checkout -q --orphan alone && t_commit "$FIX" "chore: another root" >/dev/null
crap
refused "a base that shares no commit with HEAD"
for args in '' 'crap' 'crap --base' 'crap main --base' 'crap --base main more' 'score --base main'; do
	# shellcheck disable=SC2086 # the words are the arguments
	PATH="$SCRATCH/bin:$PATH" t_exec env AGENTIC_SDLC_FEED=off TRACE_CONFIG="$SCRATCH/trace.config.sh" sh -c 'cd "$1" && shift && exec agentic-sdlc evidence "$@"' _ "$FIX" $args
	_t_has "$T_ERR" 'usage: agentic-sdlc evidence' && refused "the usage line for: evidence $args" || fail "evidence $args: exit $T_STATUS, $T_ERR"
done

banner "evidence/R3: the trace holds an evidence event to its shapes"
SHA=0123456789abcdef0123456789abcdef01234567
emit() {
	t_exec env PATH="$SCRATCH/bin:$PATH" AGENTIC_SDLC_FEED=off TRACE_CONFIG="$SCRATCH/trace.config.sh" sh "$ROOT/scripts/trace.sh" emit --dry-run "$@"
}
for kind in evidence.crap evidence.mutation; do
	emit kind=$kind outcome=pass data.head=$SHA data.base=$SHA
	expect_status 0 "$kind: two full commit ids are taken"
	emit kind=$kind outcome=pass data.head=$SHA
	expect_status 2 "$kind: no base is refused"
	emit kind=$kind outcome=pass data.base=$SHA
	expect_status 2 "$kind: no head is refused"
	emit kind=$kind data.head=$SHA data.base=$SHA
	expect_status 2 "$kind: no outcome is refused"
	emit kind=$kind outcome=pass data.head=HEAD data.base=$SHA
	expect_status 2 "$kind: a ref in place of a commit id is refused"
done
emit kind=evidence.crap outcome=pass data.head=$SHA data.base=$SHA data.scores='a sentence=1'
expect_status 2 "evidence.crap: scores holding a space are refused"

t_done "evidence-crap-edges"
