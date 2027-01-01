#!/bin/sh
# tests/root-guard-open-edges.test.sh — the edges of the gate
# `root-guard-open` (PRD-19 R16 and R17, factory ticket T-139) that its
# acceptance suite, tests/root-guard-open.test.sh, leaves open:
#
# - which truncated payload is a call the guard cannot parse: one cut inside
#   the path or the command it judges by is, one whose path is whole is judged;
# - a library that loads and defines no `hook_root` is `unloaded`;
# - a call the guard refuses by its own rule ends a run of blocks too;
# - the gate is judged with the scripts of the hook's own checkout, wherever the
#   caller stands: below its top, in a linked worktree, in another repository or
#   in none; the count is the branch's the caller stands on, in this repository;
# - a base with no gates policy is `enforce`, said on stderr, and a policy with
#   no line for the gate is `off`;
# - the guard's own suite passes with its fixture's gate at `observe`, which the
#   acceptance case does not show: the suite's fixtures hold no gates policy;
# - the event's subject is the branch, `HEAD` when detached, and an
#   unconfigured trace adds no note to the call.
#
# THE SEAM is the acceptance suite's: the adapter's hook with a payload on
# stdin, its exit status, its streams and the trace afterwards. The program is
# built here, from this tree; no cargo, or a failed build, FAILS.
#
# Kit-only: bootstrap.sh's KIT_ONLY list deletes it, like every suite.
#
# Usage: sh tests/root-guard-open-edges.test.sh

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
mkdir -p "$PROGDIR" "$SCRATCH/home/state" "$SCRATCH/nowhere"
ln -s "$BIN" "$PROGDIR/agentic-sdlc"
HOOKS=adapters/claude-code/hooks

# fixture <mode|NONE|EMPTY> — a repository on feat/x, cut from a main that
# holds the hook, the scripts the gate reaches, a trace policy pointing at the
# repository's own trace/ and the gates policy: root-guard-open in that mode,
# no policy file (NONE), or one naming no gate (EMPTY).
fixture() {
	t_repo
	FIX=$(cd "$REPO" && pwd -P)
	mkdir -p "$FIX/scripts" "$FIX/$HOOKS" "$FIX/sub/dir"
	for _f in policy.sh trace.sh vocab.sh vocab.config.sh agents.lib.sh agents.config.sh; do
		cp "$ROOT/scripts/$_f" "$FIX/scripts/$_f"
	done
	cp "$ROOT/$HOOKS/root-guard.sh" "$ROOT/$HOOKS/hook.lib.sh" "$FIX/$HOOKS/"
	case $1 in
	NONE) ;;
	EMPTY) printf '# no gate yet\n' >"$FIX/scripts/gates.config.sh" ;;
	*) printf 'GATE_ROOT_GUARD_OPEN=%s\n' "$1" >"$FIX/scripts/gates.config.sh" ;;
	esac
	printf "TRACE_DIR='trace'\n" >"$FIX/scripts/trace.fix.config.sh"
	printf 'trace/\n' >"$FIX/.gitignore"
	printf 'readme\n' >"$FIX/README.md"
	t_commit "$FIX" "chore: base" >/dev/null
	git -C "$FIX" checkout -q -b feat/x
	TRACE_POLICY=scripts/trace.fix.config.sh
}

# guard_in <dir> <payload> — the fixture's hook, run from <dir>, under the
# trace policy TRACE_POLICY names.
guard_in() {
	printf '%s' "$2" >"$SCRATCH/payload.json"
	t_exec env -u POLICY_BASE -u TRACE_DIR -u TRACE_QUIET -u TRACE_SESSION -u TRACE_RUN -u TRACE_PARENT \
		PATH="$PROGDIR:$PATH" HOME="$SCRATCH/home" XDG_STATE_HOME="$SCRATCH/home/state" \
		AGENTIC_SDLC_FEED=off TRACE_CONFIG="$TRACE_POLICY" \
		sh -c 'cd "$1" && exec sh "$2"' _ "$1" "$FIX/$HOOKS/root-guard.sh" <"$SCRATCH/payload.json"
}

events() { cat "$FIX"/trace/events/*.jsonl 2>/dev/null; }
expect_count() { # <n> <kind> <label>
	_n=$(events | grep -c "\"kind\":\"$2\"")
	[ "$_n" = "$1" ] && pass "$3" || fail "$3 — expected $1 $2, found $_n: $(events)"
}
expect_event() { # <kind> <needle> <label>
	_e=$(events | grep "\"kind\":\"$1\"" | tail -n 1)
	_t_has "$_e" "$2" && pass "$3" || fail "$3 — the last $1 lacks $2: ${_e:-none recorded}"
}

write_cut_in_path() { printf '{"cwd":"%s","tool_name":"Write","tool_input":{"file_path":"%s/READ' "$FIX" "$FIX"; }
write_cut_after_path() { printf '{"cwd":"%s","tool_name":"Write","tool_input":{"file_path":"%s/README.md"' "$FIX" "$FIX"; }
root_write() { printf '{"cwd":"%s","tool_name":"Write","tool_input":{"file_path":"%s/README.md"}}' "$FIX" "$FIX"; }

banner "R16 a payload cut inside what the guard judges by is unparsed; one whose path is whole is judged"
fixture observe
guard_in "$FIX" "$(write_cut_in_path)"
expect_status 0 "a Write cut inside its path goes through in observe"
expect_event gate.observe '"cause":"unparsed"' "and is recorded unparsed"
guard_in "$FIX" '{"tool_name":"Bash","tool_input":{"command":"echo hi > READ'
expect_count 2 gate.observe "a Bash call cut inside its command is a second case"
guard_in "$FIX" "$(write_cut_after_path)"
expect_status 2 "a Write at the root cut after its path is refused"
expect_err_has "hard rule 1" "by the guard's own rule"
guard_in "$FIX" '{"tool_name":"Bash","tool_input":{}}'
expect_status 0 "JSON with no command in it goes through, as before the gate"
expect_count 2 gate.observe "and neither is a case of the gate"

banner "R16 a library that defines no hook_root is unloaded"
fixture observe
printf '# nothing here\n' >"$FIX/$HOOKS/hook.lib.sh"
guard_in "$FIX" "$(root_write)"
expect_status 0 "the call goes through in observe"
expect_event gate.observe '"cause":"unloaded"' "and is recorded unloaded"

banner "R17 a call the guard refuses by its rule ends a run of blocks, and is refused"
fixture enforce
guard_in "$FIX" 'not json'
expect_status 2 "a first unparseable call is refused"
guard_in "$FIX" "$(root_write)"
expect_status 2 "a Write at the root is refused"
expect_err_has "hard rule 1" "by the guard's own rule"
expect_count 1 gate.pass "with one gate.pass: the guard read it"
guard_in "$FIX" 'not json'
guard_in "$FIX" 'not json'
expect_status 2 "two more unparseable calls are both refused"
expect_count 0 gate.escape "the count restarted, so nothing escaped"

banner "R16 the gate is judged from the top of the checkout, wherever below it the caller stands"
fixture enforce
guard_in "$FIX/sub/dir" 'not json'
expect_status 2 "a first unparseable call from a subdirectory is refused"
expect_err_has "scripts/gates.config.sh" "and stderr says where the mode is set"
guard_in "$FIX/sub/dir" 'not json'
guard_in "$FIX/sub/dir" 'not json'
expect_status 0 "the third in a row escapes: the relative trace policy is found from the top"
expect_count 1 gate.escape "with one gate.escape"

banner "R16 a caller in no repository is judged from the checkout that holds the hook"
fixture observe
git -C "$SCRATCH/nowhere" rev-parse --git-dir >/dev/null 2>&1 &&
	fail "the scratch directory lies inside a repository" || pass "the caller stands in no repository"
guard_in "$SCRATCH/nowhere" 'not json'
expect_status 0 "an unparseable call goes through in that checkout's observe"
expect_err_lacks "runs enforce" "and the gates policy was read"
expect_count 1 gate.observe "with one gate.observe in its trace"
expect_event gate.observe '"subject":"branch:feat/x"' "on the branch of the hook's checkout"

banner "R16 a caller in another repository is judged from the checkout that holds the hook, and runs none of its scripts"
fixture observe
OURS=$FIX
t_repo
OTHER=$(cd "$REPO" && pwd -P)
mkdir -p "$OTHER/scripts"
for _f in policy.sh trace.sh; do
	printf '#!/bin/sh\necho ran >>"%s/sentinel"\nexit 3\n' "$SCRATCH" >"$OTHER/scripts/$_f"
done
printf 'echo ran >>"%s/sentinel"\nGATE_ROOT_GUARD_OPEN=off\n' "$SCRATCH" >"$OTHER/scripts/gates.config.sh"
t_commit "$OTHER" "chore: another repository" >/dev/null
FIX=$OURS
guard_in "$OTHER" '{"tool_name":"Bash","tool_input":{"command":"ls"}}'
expect_status 0 "a call the guard reads goes through"
guard_in "$OTHER" 'not json'
expect_status 0 "an unparseable call goes through in the hook's observe"
expect_count 1 gate.observe "with one gate.observe in the hook's own trace"
expect_event gate.observe '"subject":"branch:feat/x"' "on the branch of the hook's checkout"
[ ! -e "$SCRATCH/sentinel" ] && pass "and nothing of the other repository ran" ||
	fail "the other repository's scripts ran: $(grep -c . "$SCRATCH/sentinel") time(s)"

banner "R16 a hook whose own checkout holds no gates policy runs none of another repository's scripts either"
fixture NONE
rm -f "$SCRATCH/sentinel"
guard_in "$OTHER" '{"tool_name":"Bash","tool_input":{"command":"ls"}}'
expect_status 0 "a call the guard reads goes through"
guard_in "$OTHER" 'not json'
expect_status 0 "an unparseable call goes through: neither repository gives a mode to judge by"
guard_in "$OTHER" "$(root_write)"
expect_status 2 "a Write at the guarded root is still refused"
[ ! -e "$SCRATCH/sentinel" ] && pass "and nothing of the other repository ran" ||
	fail "the other repository's scripts ran: $(grep -c . "$SCRATCH/sentinel") time(s)"

banner "R16 whether the hook's checkout has a gates policy is read at its base, whoever calls"
fixture enforce
rm "$FIX/scripts/gates.config.sh"
guard_in "$OTHER" 'not json'
expect_status 2 "a policy deleted from the working tree still refuses a caller in another repository"
expect_count 1 gate.block "with one gate.block"
fixture NONE
guard_in "$SCRATCH/nowhere" 'not json'
expect_status 2 "with no policy at the base a caller in no repository is refused, as in enforce"
expect_err_has "root-guard-open runs enforce" "and stderr says the gate runs enforce"

banner "R16 a hook's checkout with no base to read is enforce for a caller in another repository too"
fixture enforce
git -C "$FIX" branch -q -D main
guard_in "$OTHER" 'not json'
expect_status 2 "an unparseable call is refused"
expect_err_has "root-guard-open runs enforce: no base" "and stderr says why"

banner "R16 a hook and a caller both in no repository have no mode to read: every guarded call is refused"
fixture off
mkdir -p "$SCRATCH/loose/$HOOKS"
cp "$FIX/$HOOKS/"*.sh "$SCRATCH/loose/$HOOKS/"
FIX="$SCRATCH/loose"
for _n in 1 2 3; do
	guard_in "$SCRATCH/nowhere" '{"tool_name":"Bash","tool_input":{"command":"ls"}}'
	expect_status 2 "call $_n is refused, and with no trace none escapes"
done
expect_err_has "root-guard-open runs enforce" "and stderr says the gate runs enforce"

banner "R23 the guard's own suite passes where its fixture's base sets the gate to observe"
# The suite's fixtures hold no gates policy, so run as it stands it is no
# evidence for the mode. This copy adds four lines to it: they put the policy,
# its reader and a trace script that only notes its arguments into the files
# the fixture commits first.
OWN="$SCRATCH/own-suite"
mkdir -p "$OWN/tests"
for _e in "$ROOT"/* "$ROOT/.githooks" "$ROOT/.claude" "$ROOT/.github"; do
	[ "${_e##*/}" = tests ] || ln -s "$_e" "$OWN/${_e##*/}"
done
cp "$ROOT/tests/lib.sh" "$OWN/tests/lib.sh"
cat >"$OWN/added" <<EOF
mkdir -p "\$FIX/scripts"
cp "$ROOT/scripts/policy.sh" "\$FIX/scripts/policy.sh"
printf 'GATE_ROOT_GUARD_OPEN=observe\\n' >"\$FIX/scripts/gates.config.sh"
printf 'echo "\$*" >>"$OWN/events"\\n' >"\$FIX/scripts/trace.sh"
EOF
_l=$(grep -n "^printf 'worktree/" "$ROOT/tests/root-guard.test.sh" | head -1 | cut -d: -f1)
sed "${_l:-1}r $OWN/added" "$ROOT/tests/root-guard.test.sh" >"$OWN/tests/root-guard.test.sh"
diff "$ROOT/tests/root-guard.test.sh" "$OWN/tests/root-guard.test.sh" | sed -n 's/^[<>] //p' >"$OWN/diff"
cmp -s "$OWN/added" "$OWN/diff" && pass "the copy differs from the suite by those lines alone" ||
	fail "the copy differs by $(grep -c . "$OWN/diff") lines"
t_exec env PATH="$PROGDIR:$PATH" sh "$OWN/tests/root-guard.test.sh"
expect_status 0 "every case of it passes"
printf '%s\n' "$T_OUT" | grep '^  FAIL' | sed 's/^/        > /'
for _c in unparsed unloaded; do
	grep -q "kind=gate.observe.*$_c" "$OWN/events" && pass "and its gate observed a call as $_c" ||
		fail "no $_c case reached the gate's observe: $(sort -u "$OWN/events" | head -5)"
done

banner "R16 a caller in a linked worktree is judged on that worktree's branch, and runs none of its scripts"
fixture observe
git -C "$FIX" worktree add -q "$SCRATCH/linked" -b feat/wt
rm -f "$SCRATCH/sentinel"
cp "$OTHER/scripts/policy.sh" "$OTHER/scripts/trace.sh" "$SCRATCH/linked/scripts/"
echo "echo ran >>\"$SCRATCH/sentinel\"" >>"$SCRATCH/linked/scripts/trace.fix.config.sh"
guard_in "$SCRATCH/linked" '{"tool_name":"Bash","tool_input":{"command":"ls"}}'
guard_in "$SCRATCH/linked" 'not json'
expect_status 0 "an unparseable call goes through in observe"
[ ! -e "$SCRATCH/sentinel" ] && pass "and no script of the worktree ran" ||
	fail "the worktree's scripts ran: $(grep -c . "$SCRATCH/sentinel") time(s)"
expect_event gate.observe '"subject":"branch:feat/wt"' "the subject is the worktree's branch"

banner "R16 a base with no gates policy is enforce, and a policy with no line for the gate is off"
fixture NONE
guard_in "$FIX" 'not json'
expect_status 2 "with no gates policy at the base an unparseable call is refused"
expect_err_has "root-guard-open runs enforce" "and stderr says the gate runs enforce"
guard_in "$FIX" '{"tool_name":"Bash","tool_input":{"command":"ls"}}'
expect_status 0 "a call the guard reads still goes through"
fixture EMPTY
guard_in "$FIX" 'not json'
expect_status 0 "with no line for the gate the call goes through"
[ -z "$(events)" ] && pass "and nothing is recorded" || fail "recorded: $(events)"

banner "R16 the event names the branch, and an unconfigured trace says nothing"
fixture observe
guard_in "$FIX" 'not json'
expect_event gate.observe '"subject":"branch:feat/x"' "the subject is the caller's branch"
git -C "$FIX" checkout -q --detach
guard_in "$FIX" 'not json'
expect_event gate.observe '"subject":"branch:HEAD"' "and HEAD where it is detached"
printf "TRACE_DIR=''\n" >"$SCRATCH/off.config.sh"
TRACE_POLICY="$SCRATCH/off.config.sh"
guard_in "$FIX" 'not json'
expect_status 0 "with the trace unconfigured the call goes through in observe"
[ -z "$T_ERR" ] && pass "and stderr stays empty" || fail "stderr holds: $T_ERR"

t_done "root-guard-open-edges"
