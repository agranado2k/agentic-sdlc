#!/bin/sh
# tests/trace.test.sh — the trace script records a decision and shows it back.
#
# scripts/trace.sh is the first tracer bullet of PRD #237 (ticket #247): one
# JSON line per decision, appended to a trace directory the policy file names,
# read back by subject. What this suite holds it to is the contract a later
# session builds on — the exit codes, the split streams, the escaper, the
# closed kind vocabulary, and the one property that makes the trace survive
# the kit's own way of working: an emit from inside a linked worktree lands
# under the ROOT checkout, so pruning the worktree loses nothing.
#
# Sections 10 to 16 are the SECOND slice (ticket #248): a run has an identity
# and a payload has a home. `begin` and `end` are a run's two ends, identity
# has one precedence (an explicit field, the environment, then the pointer file
# and the run stack), only those two subcommands rewrite the stack and both by
# rename, an event over 4000 bytes is refused rather than split across two
# writes, a payload is stored once by git's own content hash, and the trace
# directory names the schema its lines were written under.
#
# Every case is driven RED first (hard rule 9): the suite was written against
# no script at all, and each assertion names the wrong implementation it
# would catch.
#
# Usage: sh tests/trace.test.sh

set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
. "$ROOT/tests/lib.sh"
t_init

KIT="$ROOT"
TRACE="$KIT/scripts/trace.sh"
TODAY=$(date -u +%Y-%m-%d)

# A policy file with the given TRACE_DIR value, written to scratch, named
# FROM THE VALUE: the first draft rewrote one path, so every handle pointed at
# the last value written and an "unconfigured" case read a configured trace;
# the second draft counted calls, and a counter inside `$(...)` runs in a
# subshell and never advances. A name derived from the value cannot collide
# with a different value or drift with the caller.
policy() {
	_pn=$(printf '%s' "$1" | tr -c 'A-Za-z0-9' '_')
	[ -n "$_pn" ] || _pn=off
	printf "TRACE_DIR='%s'\n" "$1" >"$SCRATCH/policy.$_pn.sh"
	printf '%s\n' "$SCRATCH/policy.$_pn.sh"
}

banner "1. Unconfigured is a working state: the emit is a no-op, said once, silenced by TRACE_QUIET"
OFF=$(policy '')
# Hermetic: a fixture repo carrying the script and an EMPTY policy file, so
# "wrote nothing" is asserted against a tree that had nothing — the checkout
# this suite runs from may legitimately hold a trace already (H-6, PR #257).
t_repo
QUIET_REPO=$REPO
mkdir -p "$QUIET_REPO/scripts"
cp "$TRACE" "$QUIET_REPO/scripts/trace.sh"
printf "TRACE_DIR=''\n" >"$QUIET_REPO/scripts/trace.config.sh"
t_exec env TRACE_CONFIG=$OFF sh "$TRACE" emit kind=note reason=hello
[ "$T_STATUS" = 0 ] && pass "an unconfigured emit exits 0" || fail "an unconfigured emit exited $T_STATUS, not 0"
[ -z "$T_OUT" ] && pass "and prints nothing on stdout" || fail "stdout carried: $T_OUT"
case $T_ERR in *unconfigured*) pass "and says 'unconfigured' on stderr" ;; *) fail "stderr did not say unconfigured: $T_ERR" ;; esac
( cd "$QUIET_REPO" && sh scripts/trace.sh emit kind=note reason=hello 2>/dev/null )
[ -z "$(find "$QUIET_REPO" -name '*.jsonl' -o -name events -o -name .trace 2>/dev/null)" ] &&
	pass "and wrote nothing anywhere under a fixture whose policy file is empty" || fail "an unconfigured emit wrote under $QUIET_REPO: $(find "$QUIET_REPO" -name '*.jsonl' -o -name .trace)"
t_exec env TRACE_CONFIG=$OFF TRACE_QUIET=1 sh "$TRACE" emit kind=note reason=hello
[ -z "$T_ERR" ] && pass "TRACE_QUIET=1 silences the note" || fail "TRACE_QUIET=1 still printed: $T_ERR"
t_exec env TRACE_CONFIG=$OFF sh "$TRACE" dir
[ "$T_STATUS" = 0 ] && [ -z "$T_OUT" ] && pass "dir prints nothing when unconfigured" || fail "dir printed '$T_OUT' (exit $T_STATUS)"

banner "2. A policy file named explicitly and missing is a caller error"
expect_exit 2 "TRACE_CONFIG pointing nowhere is exit 2" -- env TRACE_CONFIG="$SCRATCH/no-such-policy.sh" sh "$TRACE" emit kind=note reason=x
expect_said "does not exist"

banner "3. A configured emit appends one line to today's file, fields in a fixed order"
DIR="$SCRATCH/abs-trace"
ON=$(policy "$DIR")
t_exec env TRACE_CONFIG=$ON sh "$TRACE" emit kind=ticket.write subject='ticket:#34' related='prd:#12' tier=implementer domain=content outcome=stamped reason='the first slice' data.position=1/7 data.label=''
[ "$T_STATUS" = 0 ] && pass "emit exits 0" || fail "emit exited $T_STATUS: $T_ERR"
[ -z "$T_OUT" ] && [ -z "$T_ERR" ] && pass "and is silent on both streams" || fail "emit was not silent — out: '$T_OUT' err: '$T_ERR'"
FILE="$DIR/events/$TODAY.jsonl"
[ -f "$FILE" ] && pass "today's file exists at events/$TODAY.jsonl" || fail "no $FILE"
[ "$(wc -l <"$FILE" | tr -d ' ')" = 1 ] && pass "with exactly one line" || fail "expected one line, got $(wc -l <"$FILE")"
LINE=$(cat "$FILE")
case $LINE in '{"v":1,"ts":"'*) pass "the line opens with the schema version and the timestamp" ;; *) fail "unexpected opening: $LINE" ;; esac
case $LINE in *'"kind":"ticket.write","subject":"ticket:#34","related":"prd:#12","tier":"implementer","domain":"content","outcome":"stamped","reason":"the first slice","data":{"position":"1/7","label":""}}') pass "fields follow the documented order, absent optionals omitted, empty data values kept" ;; *) fail "field order or content wrong: $LINE" ;; esac
case $LINE in *'"id":"'[0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9]T[0-9][0-9][0-9][0-9][0-9][0-9]Z-*) pass "the id opens with a sortable UTC stamp" ;; *) fail "id shape wrong: $LINE" ;; esac
t_exec env TRACE_CONFIG=$ON sh "$TRACE" emit --dry-run kind=note reason=dry
case $T_OUT in '{"v":1,'*'"kind":"note"'*'"reason":"dry"}') pass "--dry-run prints the line it would append" ;; *) fail "--dry-run printed: $T_OUT" ;; esac
[ "$(wc -l <"$FILE" | tr -d ' ')" = 1 ] && pass "and writes nothing" || fail "--dry-run appended a line"
t_exec env TRACE_CONFIG=$ON sh "$TRACE" emit kind=session.usage subject='session:abc' model=m tok_in=10 tok_out=20 tok_cache_w=0 tok_cache_r=5
case $(tail -n 1 "$FILE") in *'"model":"m","tok_in":10,"tok_out":20,"tok_cache_w":0,"tok_cache_r":5}') pass "token counts are written as bare numbers" ;; *) fail "token fields wrong: $(tail -n 1 "$FILE")" ;; esac
expect_exit 2 "a non-numeric token count is refused" -- env TRACE_CONFIG="$ON" sh "$TRACE" emit kind=session.usage tok_in=ten

banner "4. The escaper: quotes, backslashes, tabs and non-ASCII survive; a newline is refused"
TAB=$(printf '\t')
MARK=$(t_mark NOT_A_MARK)
t_exec env TRACE_CONFIG=$ON sh "$TRACE" emit kind=note reason="say \"hi\" \\ back${TAB}tab é ${MARK}"
[ "$T_STATUS" = 0 ] && pass "the awkward reason is accepted" || fail "escaper refused a legal value: $T_ERR"
case $(tail -n 1 "$FILE") in *'"reason":"say \"hi\" \\ back\ttab é '"$MARK"'"}') pass "quotes, backslashes and tabs are escaped, UTF-8 and the mark-shaped literal pass through" ;; *) fail "escaping wrong: $(tail -n 1 "$FILE")" ;; esac
if command -v node >/dev/null 2>&1; then
	node -e 'const fs=require("fs");for(const l of fs.readFileSync(process.argv[1],"utf8").split("\n"))if(l)JSON.parse(l)' "$FILE" 2>/dev/null &&
		pass "every line so far is JSON a real parser accepts" ||
		fail "a line is not valid JSON"
else
	echo "  skip  node is not on PATH — JSON.parse check not run"
fi
NL=$(printf 'two\nlines')
t_exec env TRACE_CONFIG=$ON sh "$TRACE" emit kind=note reason="$NL"
[ "$T_STATUS" = 2 ] && pass "a value with a newline is exit 2" || fail "a newline was accepted (exit $T_STATUS)"
case $T_ERR in *blob*) pass "and the refusal points at --blob" ;; *) fail "the refusal did not point at --blob: $T_ERR" ;; esac

banner "5. The vocabulary is closed and the grammar is checked at emit"
expect_exit 2 "an unknown kind is exit 2" -- env TRACE_CONFIG="$ON" sh "$TRACE" emit kind=bogus
expect_said "kind"
expect_exit 2 "a subject with a space is exit 2" -- env TRACE_CONFIG="$ON" sh "$TRACE" emit kind=note subject='ticket 34'
expect_exit 2 "a subject with no type prefix is exit 2" -- env TRACE_CONFIG="$ON" sh "$TRACE" emit kind=note subject='34'
expect_exit 2 "an unknown top-level key is exit 2 (almost always a typo for data.)" -- env TRACE_CONFIG="$ON" sh "$TRACE" emit kind=note reasn=x
expect_exit 2 "a capitalised key is exit 2" -- env TRACE_CONFIG="$ON" sh "$TRACE" emit kind=note Data.x=1
expect_exit 2 "no kind at all is exit 2" -- env TRACE_CONFIG="$ON" sh "$TRACE" emit reason=x
expect_exit 2 "an unknown subcommand is exit 2" -- env TRACE_CONFIG="$ON" sh "$TRACE" frobnicate
expect_exit 2 "a leading-zero token count is exit 2 — it is not a JSON integer (H-1)" -- env TRACE_CONFIG="$ON" sh "$TRACE" emit kind=session.usage tok_in=01
expect_exit 2 "two adjacent kinds in one value are exit 2 — membership is per entry, not substring (H-4)" -- env TRACE_CONFIG="$ON" sh "$TRACE" emit 'kind=run.start run.end'
expect_exit 2 "a field name with a space is exit 2, never a membership hit or an eval" -- env TRACE_CONFIG="$ON" sh "$TRACE" emit kind=note 'subject related=x'
[ "$(wc -l <"$FILE" | tr -d ' ')" = 3 ] && pass "none of the refusals wrote a line" || fail "a refused emit still wrote: $(wc -l <"$FILE") lines"

banner "5a. feedback is in the vocabulary — the human's verdict on a landed slice (PRD #237, scenario 13; ticket #250)"
# The "adjust aim" record between tracer bullets: /merge-train emits it at
# landing, /pr-iterate when a human comment changes the plan. Before #250 the
# kind was unknown and exit 2, the same refusal `bogus` gets above.
for _fb in hit adjusted missed; do
	t_exec env TRACE_CONFIG=$ON sh "$TRACE" emit kind=feedback subject='ticket:#247' outcome=$_fb reason='#248 and #253 re-cut after the review'
	[ "$T_STATUS" = 0 ] && pass "feedback outcome=$_fb is accepted" || fail "feedback outcome=$_fb exited $T_STATUS: $T_ERR"
done
case $(tail -n 1 "$FILE") in *'"kind":"feedback"'*'"subject":"ticket:#247"'*'"outcome":"missed","reason":"#248 and #253 re-cut after the review"}') pass "and the line carries the slice, the verdict and its reason" ;; *) fail "feedback line wrong: $(tail -n 1 "$FILE")" ;; esac

banner "5b. finding.dismiss is in the vocabulary — a human closed a posted finding with no commit (ADR-0008, amended 2026-09-30; ticket #277)"
# What a human does with a comment /review-pr posted: a thread resolved, a
# review dismissed, no commit answering it. It sits on the subject of the
# finding.raise it answers and carries that raise's data.where, so severity is
# read through the join. Before #277 the kind was unknown and exit 2.
t_exec env TRACE_CONFIG=$ON sh "$TRACE" emit kind=finding.raise subject='pr:#277' outcome=raised data.id=H-1 data.severity=high data.where=scripts/trace.sh:142 reason='the vocabulary moved without its suite'
[ "$T_STATUS" = 0 ] || fail "the raise the dismissal answers was refused: $T_ERR"
t_exec env TRACE_CONFIG=$ON sh "$TRACE" emit kind=finding.dismiss subject='pr:#277' outcome=dismissed data.via=thread data.where=scripts/trace.sh:142 data.thread=PRRT_x reason='resolved by a human, no commit since the comment, no reply'
[ "$T_STATUS" = 0 ] && pass "finding.dismiss is accepted" || fail "finding.dismiss exited $T_STATUS: $T_ERR"
t_exec env TRACE_CONFIG=$ON sh "$TRACE" show 'pr:#277'
case $T_OUT in
*'"kind":"finding.raise"'*'"severity":"high","where":"scripts/trace.sh:142"'*'"kind":"finding.dismiss"'*'"outcome":"dismissed"'*'"where":"scripts/trace.sh:142"'*) pass "show pr:#277 prints the dismissal beside the raise it answers, joined on data.where" ;;
*) fail "show pr:#277 did not print the raise and its dismissal: $T_OUT" ;;
esac
t_exec env TRACE_CONFIG=$ON sh "$TRACE" show 'pr:#277' --kind finding.dismiss
[ "$T_STATUS" = 0 ] && [ "$(printf '%s\n' "$T_OUT" | grep -c .)" = 1 ] && pass "and --kind finding.dismiss narrows to the one event" ||
	fail "show --kind finding.dismiss exited $T_STATUS with: $T_OUT $T_ERR"

banner "6. A relative TRACE_DIR resolves to the ROOT checkout — from inside a linked worktree too"
t_repo
mkdir -p "$REPO/scripts"
cp "$TRACE" "$REPO/scripts/trace.sh"
printf "TRACE_DIR='.trace'\n" >"$REPO/scripts/trace.config.sh"
t_commit "$REPO" "chore: carry the trace script" >/dev/null
git -C "$REPO" worktree add -q "$REPO/worktree/w" -b feat/w 2>/dev/null || fail "could not add a linked worktree"
( cd "$REPO/worktree/w" && sh scripts/trace.sh emit kind=note subject='worktree:w' reason='from the worktree' ) ||
	fail "emit from inside the worktree failed"
[ -f "$REPO/.trace/events/$TODAY.jsonl" ] && pass "the event landed under the root checkout's .trace/" || fail "no event under $REPO/.trace"
[ ! -e "$REPO/worktree/w/.trace" ] && pass "and nothing was written inside the worktree" || fail "a .trace/ appeared inside the worktree"
( cd "$REPO/worktree/w" && sh scripts/trace.sh dir ) | grep -qx "$REPO/.trace" &&
	pass "dir, from the worktree, names the root's directory" || fail "dir from the worktree printed something else"
git -C "$REPO" worktree remove --force "$REPO/worktree/w" 2>/dev/null || fail "could not remove the worktree"
grep -q 'from the worktree' "$REPO/.trace/events/$TODAY.jsonl" && pass "the event survives the worktree's removal" || fail "the event went with the worktree"
# The policy file next to the script is order 3 — and order 2, the script's
# own repo root, must never be the CALLER's cwd repo: a foreign clone's policy
# file is code nobody asked to run.
FOREIGN="$SCRATCH/foreign"; mkdir -p "$FOREIGN/scripts"
printf "TRACE_DIR='%s'\n" "$SCRATCH/foreign-trace" >"$FOREIGN/scripts/trace.config.sh"
git -C "$FOREIGN" init -q -b main 2>/dev/null
( cd "$FOREIGN" && sh "$REPO/scripts/trace.sh" dir ) | grep -qx "$REPO/.trace" &&
	pass "standing in a foreign repo does not change which policy file is read" || fail "the cwd's repo leaked into policy discovery"
# Git exports GIT_DIR and GIT_WORK_TREE into hooks and some callers inherit
# them; a pinned pair makes rev-parse answer for the pinned repo, so both
# anchored lookups must scrub them (C-1, PR #257; the guards loader does).
t_exec env GIT_DIR="$FOREIGN/.git" GIT_WORK_TREE="$FOREIGN" sh "$REPO/scripts/trace.sh" dir
[ "$T_OUT" = "$REPO/.trace" ] && pass "an inherited GIT_DIR/GIT_WORK_TREE cannot redirect discovery to a foreign checkout's policy" || fail "inherited git identity redirected discovery: dir printed '$T_OUT'"

banner "7. The environment overrides the policy file — including with an explicitly empty value"
t_exec env TRACE_CONFIG=$ON TRACE_DIR="$SCRATCH/env-abs" sh "$TRACE" dir
[ "$T_OUT" = "$SCRATCH/env-abs" ] && pass "an absolute TRACE_DIR in the environment beats the file" || fail "dir printed '$T_OUT'"
t_exec env TRACE_CONFIG=$ON TRACE_DIR= sh "$TRACE" dir
[ "$T_STATUS" = 0 ] && [ -z "$T_OUT" ] && pass "TRACE_DIR set to the empty string turns tracing OFF for that process (H-3)" || fail "an empty environment TRACE_DIR did not switch tracing off: dir printed '$T_OUT'"
( cd "$REPO" && TRACE_DIR=elsewhere sh scripts/trace.sh dir ) | grep -qx "$REPO/elsewhere" &&
	pass "a relative one still resolves under the root checkout" || fail "relative env TRACE_DIR did not resolve under the root"

banner "8. show matches a subject exactly, by subject or by related token, filtered by kind and date"
Q="$SCRATCH/q"; QON=$(policy "$Q")
TRACE_CONFIG=$QON sh "$TRACE" emit kind=ticket.write subject='ticket:#3' reason=three
TRACE_CONFIG=$QON sh "$TRACE" emit kind=ticket.write subject='ticket:#34' reason=thirty-four
TRACE_CONFIG=$QON sh "$TRACE" emit kind=pr.open subject='pr:#9' related='ticket:#3 branch:feat/x' reason=opened
t_exec env TRACE_CONFIG=$QON sh "$TRACE" show 'ticket:#3'
[ "$(printf '%s\n' "$T_OUT" | grep -c .)" = 2 ] && pass "show ticket:#3 returns the two events that name it" || fail "show returned: $T_OUT"
case $T_OUT in *thirty-four*) fail "ticket:#3 matched ticket:#34 — a prefix match, not an exact one" ;; *) pass "and never the longer ticket:#34" ;; esac
case $T_OUT in *opened*) pass "a related token counts as a match" ;; *) fail "the related token was not matched" ;; esac
t_exec env TRACE_CONFIG=$QON sh "$TRACE" show 'ticket:#3' --kind pr.open
[ "$(printf '%s\n' "$T_OUT" | grep -c .)" = 1 ] && pass "--kind narrows to one" || fail "--kind returned: $T_OUT"
t_exec env TRACE_CONFIG=$QON sh "$TRACE" show 'ticket:#3' --since 2999-01-01
[ -z "$T_OUT" ] && [ "$T_STATUS" = 0 ] && pass "--since a future date returns nothing, exit 0" || fail "--since returned '$T_OUT' (exit $T_STATUS)"
expect_exit 2 "show with a malformed subject is exit 2" -- env TRACE_CONFIG="$QON" sh "$TRACE" show 'ticket 3'
# The data map is open: a key may be called subject, related or kind. The
# reader must look at the envelope only (H-2, PR #257).
TRACE_CONFIG=$QON sh "$TRACE" emit kind=note subject='ticket:#34' data.subject='ticket:#3' data.related='ticket:#3' reason=decoy
TRACE_CONFIG=$QON sh "$TRACE" emit kind=note subject='ticket:#3' data.kind=pr.open reason=decoy-kind
t_exec env TRACE_CONFIG=$QON sh "$TRACE" show 'ticket:#3'
case $T_OUT in *'"reason":"decoy"'*) fail "show matched a data.subject/data.related decoy — it read the data map, not the envelope" ;; *) pass "a data.subject or data.related named ticket:#3 is not a match" ;; esac
t_exec env TRACE_CONFIG=$QON sh "$TRACE" show 'ticket:#3' --kind pr.open
case $T_OUT in *decoy-kind*) fail "--kind matched a data.kind decoy" ;; *) pass "a data.kind is not the event's kind" ;; esac
[ "$(printf '%s\n' "$T_OUT" | grep -c .)" = 1 ] && pass "--kind pr.open still finds the one real pr.open" || fail "--kind returned: $T_OUT"

banner "8b. show run:<id> reads the envelope's run field, and a child run's pair under its parent"
# PRD #237 story 25, found missing by #263's review: a run id lives in the `run`
# field, never in `subject`, so a subject-only reader answered nothing for the
# one question a run id is for. The events are emitted with explicit run= and
# parent= fields rather than through begin/end, so this case stays hermetic and
# independent of a working tree's run stack (sections 10 to 13 own that).
R="$SCRATCH/runs"; RON=$(policy "$R")
TRACE_CONFIG=$RON sh "$TRACE" emit kind=run.start skill=implement run=r1 subject='ticket:#7' reason=outer-start
TRACE_CONFIG=$RON sh "$TRACE" emit kind=note run=r1 reason=inside-one
TRACE_CONFIG=$RON sh "$TRACE" emit kind=note run=r1 reason=inside-two
TRACE_CONFIG=$RON sh "$TRACE" emit kind=run.start skill=review-pr run=r1c parent=r1 reason=child-start
TRACE_CONFIG=$RON sh "$TRACE" emit kind=note run=r1c parent=r1 reason=inside-child
TRACE_CONFIG=$RON sh "$TRACE" emit kind=run.end run=r1c parent=r1 reason=child-end
TRACE_CONFIG=$RON sh "$TRACE" emit kind=run.end run=r1 reason=outer-end
TRACE_CONFIG=$RON sh "$TRACE" emit kind=note run=r12 reason=longer-run
TRACE_CONFIG=$RON sh "$TRACE" emit kind=note data.run=r1 reason=run-decoy
TRACE_CONFIG=$RON sh "$TRACE" emit kind=note subject='run:r1' reason=about-the-run

t_exec env TRACE_CONFIG=$RON sh "$TRACE" show 'run:r1'
[ "$(printf '%s\n' "$T_OUT" | grep -c .)" = 7 ] && pass "show run:r1 returns the seven events that belong to it" || fail "show run:r1 returned: $T_OUT"
case $T_OUT in *outer-start*) pass "the run's own run.start is one of them" ;; *) fail "run.start was not matched: $T_OUT" ;; esac
case $T_OUT in *inside-one*) pass "and an event emitted inside the run" ;; *) fail "an event carrying run=r1 was not matched: $T_OUT" ;; esac
case $T_OUT in *about-the-run*) pass "and an event that names the run as its SUBJECT — the run field is added to the match, not substituted for it" ;; *) fail "subject='run:r1' stopped matching: $T_OUT" ;; esac
# The one thing a prefix reader gets wrong, exactly as ticket:#3 must never
# find ticket:#34: r1 is a prefix of r12, and an id is matched whole or not
# at all.
case $T_OUT in *longer-run*) fail "show run:r1 matched run=r12 — a prefix match, not an exact one" ;; *) pass "and never the longer run=r12" ;; esac
case $T_OUT in *run-decoy*) fail "show run:r1 matched a data.run decoy — it read the data map, not the envelope" ;; *) pass "a data.run named r1 is not the event's run" ;; esac
# A dispatched worker's pair shows under the run that dispatched it (PRD
# scenario 11), which is the whole point of reading `parent` — but only for the
# pair: an event a child emitted between them belongs to the child's own id, or
# a nested run would flatten its whole body into its parent's view.
case $T_OUT in *child-start*) pass "the child run's run.start appears under its parent's id" ;; *) fail "a child run.start with parent=r1 was not matched: $T_OUT" ;; esac
case $T_OUT in *child-end*) pass "and its run.end" ;; *) fail "a child run.end with parent=r1 was not matched: $T_OUT" ;; esac
case $T_OUT in *inside-child*) fail "an event the child emitted (parent=r1, kind note) was flattened into the parent's view" ;; *) pass "but not the events between them — those are the child run's own" ;; esac

t_exec env TRACE_CONFIG=$RON sh "$TRACE" show 'run:r1c'
[ "$(printf '%s\n' "$T_OUT" | grep -c .)" = 3 ] && pass "show run:r1c returns the child's own three events" || fail "show run:r1c returned: $T_OUT"
t_exec env TRACE_CONFIG=$RON sh "$TRACE" show 'run:r1' --kind note
[ "$(printf '%s\n' "$T_OUT" | grep -c .)" = 3 ] && pass "--kind still narrows a run's view" || fail "--kind note over run:r1 returned: $T_OUT"
t_exec env TRACE_CONFIG=$RON sh "$TRACE" show 'run:r1' --since 2999-01-01
[ -z "$T_OUT" ] && [ "$T_STATUS" = 0 ] && pass "--since still narrows it, exit 0" || fail "--since over run:r1 returned '$T_OUT' (exit $T_STATUS)"
# The ids above are hand-written so the cases stay hermetic, but the id an
# operator actually types is the one `begin` mints — a stamp, a process id and
# eight hex digits, uppercase letters and hyphens included. Round-trip one, so
# the shape the demo uses is a shape the suite has read back (L-1, review of
# PR #284).
REAL=$(env TRACE_CONFIG=$RON sh "$TRACE" begin implement subject='ticket:#272')
env TRACE_CONFIG=$RON sh "$TRACE" emit kind=tdd.cycle outcome=green reason=real-id-inside
env TRACE_CONFIG=$RON sh "$TRACE" end "$REAL" outcome=ok reason=real-id-done
t_exec env TRACE_CONFIG=$RON sh "$TRACE" show "run:$REAL"
[ "$(printf '%s\n' "$T_OUT" | grep -c .)" = 3 ] && pass "an id begin actually minted round-trips through show" || fail "show run:<a minted id> returned: $T_OUT"
# The type is what switches the run field on: a ticket subject must not start
# matching run ids, or `show ticket:#3` in section 8 would answer for a run
# called `#3`. The decoy carries the REFERENCE the subject would be reduced to
# — `${subject#*:}` of `ticket:#3` is `#3`, never `3` — because a decoy the
# wrong shape leaves the assertion passing with the type switch deleted, which
# is a check that cannot fail (H-1, review of PR #284).
TRACE_CONFIG=$RON sh "$TRACE" emit kind=note run='#3' reason=run-called-three
t_exec env TRACE_CONFIG=$RON sh "$TRACE" show 'ticket:#3'
[ -z "$T_OUT" ] && pass "and a non-run subject never reads the run field" || fail "show ticket:#3 matched on the run field: $T_OUT"

banner "9. verify names the file and line of a bad event, and exits 1"
t_exec env TRACE_CONFIG=$QON sh "$TRACE" verify
[ "$T_STATUS" = 0 ] && pass "a clean trace verifies (exit 0)" || fail "verify failed a clean trace: $T_OUT $T_ERR"
printf '{"v":1,"ts":"2026-09-23T00:00:00Z","id":"x","kind":"bogus","reason":"hand-edited"}\n' >>"$Q/events/$TODAY.jsonl"
printf 'not json at all\n' >>"$Q/events/$TODAY.jsonl"
t_exec env TRACE_CONFIG=$QON sh "$TRACE" verify
[ "$T_STATUS" = 1 ] && pass "a trace with bad lines is exit 1" || fail "verify exited $T_STATUS on bad lines"
case $T_OUT in *"$TODAY.jsonl:6"*) pass "the unknown kind is named by file:line" ;; *) fail "line 6 not named: $T_OUT" ;; esac
case $T_OUT in *"$TODAY.jsonl:7"*) pass "the non-JSON line is named by file:line" ;; *) fail "line 7 not named: $T_OUT" ;; esac
t_exec env TRACE_CONFIG=$OFF sh "$TRACE" verify
[ "$T_STATUS" = 0 ] && pass "verify on an unconfigured trace is exit 0 — nothing to check" || fail "verify unconfigured exited $T_STATUS — out: $T_OUT err: $T_ERR"

banner "10. A run has an identity: begin hands one out, an emit picks it up, end closes it"
R="$SCRATCH/runs"; RON=$(policy "$R")
RFILE="$R/events/$TODAY.jsonl"
t_exec env TRACE_CONFIG=$RON sh "$TRACE" begin implement subject='ticket:#248'
[ "$T_STATUS" = 0 ] && pass "begin exits 0" || fail "begin exited $T_STATUS — out: '$T_OUT' err: '$T_ERR'"
RUN1=$T_OUT
printf '%s\n' "$RUN1" | grep -qE '^[0-9]{8}T[0-9]{6}Z-[0-9]+-[0-9a-f]{8}$' &&
	pass "begin prints a run id of the documented shape: sortable stamp, pid, random bytes" || fail "begin printed '$RUN1'"
case $(tail -n 1 "$RFILE") in
*'"kind":"run.start","skill":"implement","subject":"ticket:#248","run":"'"$RUN1"'"'*) pass "and appends run.start naming the skill, the subject and the run" ;;
*) fail "run.start wrong: $(tail -n 1 "$RFILE")" ;;
esac
case $(tail -n 1 "$RFILE") in *'"parent"'*) fail "the outermost run was given a parent" ;; *) pass "the outermost run has no parent — the field is omitted, not empty" ;; esac
env TRACE_CONFIG=$RON sh "$TRACE" emit kind=tdd.cycle outcome=red reason='the first case'
case $(tail -n 1 "$RFILE") in *'"run":"'"$RUN1"'"'*) pass "an emit inside the run carries it without being told" ;; *) fail "the emit did not pick the run up: $(tail -n 1 "$RFILE")" ;; esac
t_exec env TRACE_CONFIG=$RON sh "$TRACE" begin tdd
RUN2=$T_OUT
[ -n "$RUN2" ] && [ "$RUN2" != "$RUN1" ] && pass "a nested begin hands out a different id" || fail "the nested begin printed '$RUN2'"
case $(tail -n 1 "$RFILE") in *'"run":"'"$RUN2"'","parent":"'"$RUN1"'"'*) pass "and records the run it nests inside as parent" ;; *) fail "the nested run.start: $(tail -n 1 "$RFILE")" ;; esac
env TRACE_CONFIG=$RON sh "$TRACE" emit kind=tdd.cycle outcome=green reason='it passes'
case $(tail -n 1 "$RFILE") in *'"run":"'"$RUN2"'","parent":"'"$RUN1"'"'*) pass "an emit inside the nested run carries both" ;; *) fail "the nested emit: $(tail -n 1 "$RFILE")" ;; esac
t_exec env TRACE_CONFIG=$RON sh "$TRACE" end "$RUN2" outcome=ok reason='the cycle is done'
[ "$T_STATUS" = 0 ] && pass "end exits 0" || fail "end exited $T_STATUS: $T_ERR"
case $(tail -n 1 "$RFILE") in *'"kind":"run.end"'*'"run":"'"$RUN2"'","parent":"'"$RUN1"'"'*'"outcome":"ok"'*) pass "and emits run.end for the run it popped" ;; *) fail "run.end wrong: $(tail -n 1 "$RFILE")" ;; esac
env TRACE_CONFIG=$RON sh "$TRACE" emit kind=note reason='after the pop'
case $(tail -n 1 "$RFILE") in *'"run":"'"$RUN1"'"'*) pass "the next emit is back on the outer run — end popped, it did not clear" ;; *) fail "after the pop: $(tail -n 1 "$RFILE")" ;; esac
case $(tail -n 1 "$RFILE") in *'"parent"'*) fail "the outer run acquired a parent" ;; *) pass "and has no parent again" ;; esac
t_exec env TRACE_CONFIG=$RON sh "$TRACE" end "$RUN1" outcome=ok
[ "$T_STATUS" = 0 ] && pass "the outer run closes too" || fail "the second end exited $T_STATUS: $T_ERR"
t_exec env TRACE_CONFIG=$RON sh "$TRACE" end "$RUN1"
[ "$T_STATUS" = 2 ] && pass "end with no run open is exit 2 — there is nothing to close" || fail "end on an empty stack exited $T_STATUS"
case $T_ERR in *begin*) pass "and the refusal says what opens one" ;; *) fail "the refusal did not name begin: $T_ERR" ;; esac
env TRACE_CONFIG=$RON sh "$TRACE" emit kind=note reason='no run open'
case $(tail -n 1 "$RFILE") in *'"run"'*) fail "an emit outside any run still carried one: $(tail -n 1 "$RFILE")" ;; *) pass "with no run open the run field is omitted" ;; esac
expect_exit 2 "begin being told its kind is exit 2 — the subcommand owns it" -- env TRACE_CONFIG="$RON" sh "$TRACE" begin implement kind=note
expect_said "begin sets kind itself"
expect_exit 2 "end being told which run it closes is exit 2 — the stack says which" -- env TRACE_CONFIG="$RON" sh "$TRACE" end "$RUN1" run=made-up
expect_said "end sets run itself"
expect_exit 2 "begin with no skill is exit 2" -- env TRACE_CONFIG="$RON" sh "$TRACE" begin
# Review C-1..L-7 (PR #263): begin owns `skill` through its positional argument
# as firmly as it owns `kind`, and a trailing skill= silently won (L-2).
expect_exit 2 "begin being told a second skill is exit 2 — the positional argument is the skill" -- env TRACE_CONFIG="$RON" sh "$TRACE" begin implement skill=something-else
expect_said "begin sets skill itself"
# H-1: end popped BEFORE its own event could be refused, so a rejected
# argument destroyed the entry, wrote no run.end, and the retry closed the run
# OUTSIDE it — permanently wrong in a record that can only be appended to.
RUN_A=$(env TRACE_CONFIG=$RON sh "$TRACE" begin implement)
RUN_B=$(env TRACE_CONFIG=$RON sh "$TRACE" begin tdd)
OVER=$(awk 'BEGIN { while (i++ < 4100) printf "x" }')
t_exec env TRACE_CONFIG=$RON sh "$TRACE" end "$RUN_B" outcome=ok reason="$OVER"
[ "$T_STATUS" = 2 ] && pass "an end whose own event is refused is exit 2" || fail "the refused end exited $T_STATUS"
t_exec env TRACE_CONFIG=$RON sh "$TRACE" end "$RUN_B" outcome=ok reason='the retry'
case $(tail -n 1 "$RFILE") in *'"run":"'"$RUN_B"'"'*) pass "and the retry closes the run that was still open, not the one outside it" ;; *) fail "the refused end popped anyway — the retry closed: $(tail -n 1 "$RFILE")" ;; esac
case $(tail -n 1 "$RFILE") in *'"run":"'"$RUN_A"'"'*) fail "the retry closed the OUTER run — the stack lost an entry to a refusal" ;; *) pass "and the outer run is untouched by either" ;; esac
env TRACE_CONFIG=$RON sh "$TRACE" end "$RUN_A" outcome=ok reason='and the outer one'

banner "11. Identity precedence: the environment first, then the pointer file and the stack, then omitted"
STACK=$(ls "$R"/current/*.runs 2>/dev/null | head -n 1)
[ -n "$STACK" ] && pass "the run stack sits at current/<toplevel key>.runs under the trace directory" || fail "no run stack under $R/current"
KEY=$(basename "$STACK" .runs)
printf 'sess-from-pointer\n' >"$R/current/$KEY"
env TRACE_CONFIG=$RON sh "$TRACE" emit kind=note reason=pointer
case $(tail -n 1 "$RFILE") in *'"session":"sess-from-pointer"'*) pass "the pointer file beside the stack, under the same key, names the session" ;; *) fail "the pointer was not read: $(tail -n 1 "$RFILE")" ;; esac
env TRACE_CONFIG=$RON TRACE_SESSION=sess-from-env sh "$TRACE" emit kind=note reason=env-session
case $(tail -n 1 "$RFILE") in *'"session":"sess-from-env"'*) pass "TRACE_SESSION in the environment beats the pointer file" ;; *) fail "the environment lost to the pointer: $(tail -n 1 "$RFILE")" ;; esac
RUN3=$(env TRACE_CONFIG=$RON sh "$TRACE" begin implement)
RUN4=$(env TRACE_CONFIG=$RON sh "$TRACE" begin review-pr)
env TRACE_CONFIG=$RON sh "$TRACE" emit kind=note reason=from-the-stack
case $(tail -n 1 "$RFILE") in *'"run":"'"$RUN4"'","parent":"'"$RUN3"'"'*) pass "two deep, the stack answers both run and parent" ;; *) fail "the stack answered: $(tail -n 1 "$RFILE")" ;; esac
env TRACE_CONFIG=$RON TRACE_RUN=run-from-env sh "$TRACE" emit kind=note reason=env-run
case $(tail -n 1 "$RFILE") in *'"run":"run-from-env"'*) pass "TRACE_RUN beats the stack — a dispatched worker is told its run" ;; *) fail "TRACE_RUN lost to the stack: $(tail -n 1 "$RFILE")" ;; esac
case $(tail -n 1 "$RFILE") in *'"parent"'*) fail "a run named by the environment borrowed a parent from a stack that is not its own: $(tail -n 1 "$RFILE")" ;; *) pass "and the local stack's parent is not borrowed for it" ;; esac
env TRACE_CONFIG=$RON TRACE_RUN=run-from-env TRACE_PARENT=parent-from-env sh "$TRACE" emit kind=note reason=env-parent
case $(tail -n 1 "$RFILE") in *'"run":"run-from-env","parent":"parent-from-env"'*) pass "TRACE_PARENT is how the dispatcher names the run it spawned from" ;; *) fail "TRACE_PARENT was not read: $(tail -n 1 "$RFILE")" ;; esac
env TRACE_CONFIG=$RON TRACE_RUN=run-from-env sh "$TRACE" emit kind=note run=run-from-arg reason=arg
case $(tail -n 1 "$RFILE") in *'"run":"run-from-arg"'*) pass "an explicit run= argument is the most specific answer of the three" ;; *) fail "the argument lost: $(tail -n 1 "$RFILE")" ;; esac
# H-3 (review, PR #263): SET-BUT-EMPTY is the environment SAYING there is no
# run — `RUN=$(trace.sh begin …)` is empty for every consumer whose policy file
# is untouched — and it must not read as "ask the local stack", which is the one
# thing the specification forbids. Same distinction trace_load_config keeps for
# TRACE_DIR a hundred lines above.
env TRACE_CONFIG=$RON TRACE_RUN= sh "$TRACE" emit kind=note reason='a worker whose run came back empty'
case $(tail -n 1 "$RFILE") in *'"run"'*) fail "TRACE_RUN set to the empty string borrowed the local stack: $(tail -n 1 "$RFILE")" ;; *) pass "TRACE_RUN set to the empty string means NO run, as an empty TRACE_DIR means OFF" ;; esac
case $(tail -n 1 "$RFILE") in *'"parent"'*) fail "and it borrowed a parent from a stack that is not its own too" ;; *) pass "and no parent borrowed either" ;; esac
env TRACE_CONFIG=$RON TRACE_SESSION= sh "$TRACE" emit kind=note reason='no session, said explicitly'
case $(tail -n 1 "$RFILE") in *'"session"'*) fail "TRACE_SESSION set to the empty string still read the pointer file" ;; *) pass "and TRACE_SESSION set to the empty string skips the pointer file" ;; esac
# L-6: a pointer naming something `show` could never match would be written to
# every line and queryable from none of them.
printf 'not a session at all\n' >"$R/current/$KEY"
t_exec env TRACE_CONFIG=$RON sh "$TRACE" emit kind=note reason='an unqueryable pointer'
case $(tail -n 1 "$RFILE") in *'"session"'*) fail "an unqueryable session id reached the line: $(tail -n 1 "$RFILE")" ;; *) pass "a session id show could never match is ignored rather than written" ;; esac
case $T_ERR in *"trace:"*) pass "and the reason is on stderr, trace-prefixed" ;; *) fail "nothing was said about it: $T_ERR" ;; esac
printf 'sess-from-pointer\n' >"$R/current/$KEY"

banner "12. Only begin and end rewrite the run stack, and both by rename"
# The pointer names sess-from-pointer, so since #453 the stack this section
# drives is that session's, under the key the pointer shares (section 25).
STACK="$R/current/$KEY.sess-from-pointer.runs"
[ -f "$STACK" ] && pass "the stack is a file at the key the pointer shares, then the pointer's session" || fail "no stack file at $STACK"
INODE=$(ls -i "$STACK" | awk '{ print $1 }')
env TRACE_CONFIG=$RON sh "$TRACE" emit kind=note reason='an emit only appends'
[ "$(ls -i "$STACK" | awk '{ print $1 }')" = "$INODE" ] && pass "an emit leaves the stack file exactly as it was — same inode" || fail "an emit rewrote the run stack"
RUN12=$(env TRACE_CONFIG=$RON sh "$TRACE" begin tdd)
PUSHED=$(ls -i "$STACK" | awk '{ print $1 }')
[ "$PUSHED" != "$INODE" ] && pass "begin replaces the file by rename — a parallel reader sees the old stack or the new one, never half of one" || fail "begin wrote the stack in place"
env TRACE_CONFIG=$RON sh "$TRACE" end "$RUN12" outcome=ok
[ "$(ls -i "$STACK" | awk '{ print $1 }')" != "$PUSHED" ] && pass "and so does end" || fail "end wrote the stack in place"
[ -z "$(find "$R/current" -name '*.runs.*' 2>/dev/null)" ] && pass "and neither leaves its staging file behind" || fail "a staging file survives under $R/current"
# H-2 (review, PR #263): the push staged through a command group whose exit
# status was printf's, so a `cat` that could not READ the existing stack was
# indistinguishable from an empty one — every open run replaced by a single
# entry, and exit 0. Skipped as root, where chmod 000 denies nothing.
if [ "$(id -u)" != 0 ]; then
	STACK_WAS=$(cat "$STACK")
	chmod 000 "$STACK"
	t_exec env TRACE_CONFIG=$RON sh "$TRACE" begin review-pr
	chmod 600 "$STACK"
	[ "$T_STATUS" != 0 ] && pass "a begin that cannot read the run stack refuses instead of reporting success" || fail "begin exited 0 on an unreadable stack"
	[ "$(cat "$STACK")" = "$STACK_WAS" ] && pass "and every open run is still there — nothing was overwritten" || fail "the unreadable stack was replaced by: $(cat "$STACK")"
	case $T_ERR in *"trace:"*) pass "and every diagnostic is trace-prefixed, none of them raw from awk or cat" ;; *) fail "the diagnostics were not trace-prefixed: $T_ERR" ;; esac
	case $T_ERR in *"awk:"* | *"cat:"*) fail "a raw awk or cat diagnostic leaked: $T_ERR" ;; *) pass "and no tool's own error text leaked past it (M-4)" ;; esac
	[ "$(printf '%s\n' "$T_ERR" | grep -c 'exists and cannot be read')" = 1 ] && pass "and says it once, not once per question asked of the stack" || fail "the note was repeated: $T_ERR"
else
	echo "  skip  running as root — chmod 000 denies no read, so the unreadable-stack case cannot be driven"
fi

banner "13. Fifty emits in parallel all land, all verify, carry the open run, and leave the stack alone"
# The first draft ran the fifty against a trace where no run had ever been
# opened, so the run stack this section is named for did not exist and the case
# was green the day it was written (review M-1, PR #263). A run is open now, so
# the section fails an emit that pushes, pops or rewrites the stack — which is
# the claim: fifty writers of events, none of the stack.
P="$SCRATCH/parallel"; PON=$(policy "$P")
PRUN=$(env TRACE_CONFIG=$PON sh "$TRACE" begin implement)
PSTACK=$(ls "$P"/current/*.runs)
PINODE=$(ls -i "$PSTACK" | awk '{ print $1 }')
n=0
while [ "$n" -lt 50 ]; do
	env TRACE_CONFIG=$PON sh "$TRACE" emit kind=note subject="ticket:#$n" reason="parallel $n" &
	n=$((n + 1))
done
wait
PFILE="$P/events/$TODAY.jsonl"
[ "$(grep -c '"reason":"parallel ' "$PFILE")" = 50 ] && pass "fifty backgrounded emits appended fifty whole lines" || fail "expected 50 parallel lines, got $(grep -c '"reason":"parallel ' "$PFILE")"
t_exec env TRACE_CONFIG=$PON sh "$TRACE" verify
[ "$T_STATUS" = 0 ] && pass "and every one of them verifies" || fail "verify failed after fifty parallel appends: $T_OUT"
[ "$(grep -c "\"run\":\"$PRUN\"" "$PFILE")" = 51 ] && pass "and all fifty carry the run that was open, as does the run.start above them" || fail "only $(grep -c "\"run\":\"$PRUN\"" "$PFILE") of the 51 lines carry the run"
[ "$(ls -i "$PSTACK" | awk '{ print $1 }')" = "$PINODE" ] && pass "and not one of them touched the run stack — fifty readers, no writer" || fail "a parallel emit rewrote the run stack"
[ "$(grep -c . "$PSTACK")" = 1 ] && pass "which still holds exactly the one run that was opened" || fail "the stack holds $(grep -c . "$PSTACK") entries, not 1"
[ "$(sed -n 's/.*"id":"\([^"]*\)".*/\1/p' "$PFILE" | sort -u | wc -l | tr -d ' ')" = 51 ] &&
	pass "and no two ids collide — the random bytes are what make that true within one second" || fail "ids collided across the fifty"

banner "14. An event is capped at 4000 bytes, so an append stays one write"
BEFORE=$(wc -l <"$RFILE" | tr -d ' ')
BIG=$(awk 'BEGIN { while (i++ < 4100) printf "x" }')
t_exec env TRACE_CONFIG=$RON sh "$TRACE" emit kind=note reason="$BIG"
[ "$T_STATUS" = 2 ] && pass "a line over the cap is exit 2" || fail "an over-cap line exited $T_STATUS"
case $T_ERR in *4000*) pass "and the refusal names the cap" ;; *) fail "the refusal did not name the cap: $T_ERR" ;; esac
case $T_ERR in *--blob*) pass "and points at --blob, where a payload that size belongs" ;; *) fail "the refusal did not point at --blob: $T_ERR" ;; esac
[ "$(wc -l <"$RFILE" | tr -d ' ')" = "$BEFORE" ] && pass "and nothing was appended" || fail "the refused event was written anyway"
NEARLY=$(awk 'BEGIN { while (i++ < 3600) printf "y" }')
t_exec env TRACE_CONFIG=$RON sh "$TRACE" emit kind=note reason="$NEARLY"
[ "$T_STATUS" = 0 ] && pass "a long line under the cap is still written" || fail "a line under the cap was refused: $T_ERR"
# M-5 (review, PR #263): 3600 accepted and 4100 refused left a 500-byte gap in
# which the enforced number could be anything, and the assertion that names the
# cap reads the MESSAGE, which interpolates the constant. The probe below is
# measured with a dry run in the same trace state; the envelope's own length
# still moves by a byte with the writer's pid width, since the id carries it,
# so the two cases sit two bytes either side — four bytes of slack, not five
# hundred.
CAP=4000
BASE=$(env TRACE_CONFIG=$RON sh "$TRACE" emit --dry-run kind=note reason=x | wc -c | tr -d ' ')
UNDER=$(awk -v n=$((CAP - BASE - 1)) 'BEGIN { while (i++ < n) printf "z" }')
t_exec env TRACE_CONFIG=$RON sh "$TRACE" emit kind=note reason="$UNDER"
[ "$T_STATUS" = 0 ] && pass "a line two bytes under the cap is accepted" || fail "a line two bytes under the cap was refused: $T_ERR"
OVERBY=$(awk -v n=$((CAP - BASE + 3)) 'BEGIN { while (i++ < n) printf "z" }')
t_exec env TRACE_CONFIG=$RON sh "$TRACE" emit kind=note reason="$OVERBY"
[ "$T_STATUS" = 2 ] && pass "and a line two bytes over it is refused" || fail "a line two bytes over the cap was accepted"

banner "15. --blob gives a payload a home: git's own content hash, stored once, moved into place"
PAY="$SCRATCH/payload.txt"
printf 'line one\nline two\na quote " and a backslash \\ and a tab\there\n' >"$PAY"
HASH=$(git hash-object "$PAY")
FAN=$(printf '%.2s' "$HASH")
BYTES=$(wc -c <"$PAY" | tr -d ' ')
t_exec env TRACE_CONFIG=$RON sh "$TRACE" emit kind=spike.verdict subject='ticket:#248' --blob "$PAY" outcome=true reason='the evidence is in the blob'
[ "$T_STATUS" = 0 ] && pass "an emit carrying a blob exits 0" || fail "the blob emit exited $T_STATUS: $T_ERR"
[ -f "$R/blobs/$FAN/$HASH" ] && pass "the payload is stored at blobs/<first two of the hash>/<the hash>" || fail "no blob at $R/blobs/$FAN/$HASH"
[ "$HASH" = "$(git hash-object "$R/blobs/$FAN/$HASH")" ] && pass "and its name is git's hash of its own content — one hashing mechanism, not a second one" || fail "the stored blob does not hash to its name"
cmp -s "$PAY" "$R/blobs/$FAN/$HASH" && pass "byte for byte what was handed in" || fail "the stored blob differs from the payload"
case $(tail -n 1 "$RFILE") in *'"blob":"'"$HASH"'","blob_bytes":'"$BYTES"'}') pass "and the event carries the hash and the byte count, last before data" ;; *) fail "the blob fields are wrong: $(tail -n 1 "$RFILE")" ;; esac
BLOB_INODE=$(ls -i "$R/blobs/$FAN/$HASH" | awk '{ print $1 }')
COPY="$SCRATCH/payload-copy.txt"; cp "$PAY" "$COPY"
env TRACE_CONFIG=$RON sh "$TRACE" emit kind=note --blob "$COPY" reason='the same payload under another name'
[ "$(find "$R/blobs" -type f | wc -l | tr -d ' ')" = 1 ] && pass "identical content under another name is stored once" || fail "the same payload was stored twice"
[ "$(ls -i "$R/blobs/$FAN/$HASH" | awk '{ print $1 }')" = "$BLOB_INODE" ] && pass "and the one already there was not rewritten" || fail "an existing blob was rewritten"
BLOB_OUT=$(cat "$PAY" | env TRACE_CONFIG=$RON sh "$TRACE" emit kind=note --blob - reason='the payload arrived on stdin' 2>&1)
case $(tail -n 1 "$RFILE") in *'"blob":"'"$HASH"'"'*) pass "--blob - hashes what it reads on stdin to the very same name" ;; *) fail "stdin hashed differently: $(tail -n 1 "$RFILE") ($BLOB_OUT)" ;; esac
[ "$(find "$R/blobs" -type f | wc -l | tr -d ' ')" = 1 ] && pass "and that payload too was stored once" || fail "the stdin payload was stored again"
[ -z "$(find "$R/tmp" -type f 2>/dev/null)" ] && pass "and the scratch it staged through is left with nothing in it" || fail "staging files survive under $R/tmp"
expect_exit 2 "--blob naming no file is exit 2" -- env TRACE_CONFIG="$RON" sh "$TRACE" emit kind=note --blob "$SCRATCH/no-such-payload"
# C-1 (review, PR #263 — CRITICAL): the name has to be git's hash of the bytes
# that were STORED. git trusts st_size on a seekable descriptor, so hashing a
# payload whose size the filesystem does not know THROUGH A REDIRECTION read
# nothing and returned the EMPTY blob's hash, while the copy that landed carried
# real bytes: a 28-byte payload stored at the empty blob's address, where every
# later empty payload would then find it instead of its own.
if [ -r /proc/loadavg ]; then
	t_exec env TRACE_CONFIG=$RON sh "$TRACE" emit kind=spike.verdict subject='ticket:#248' --blob /proc/loadavg reason='a payload whose size the filesystem does not know'
	[ "$T_STATUS" = 0 ] && pass "a payload whose st_size is 0 and whose content is not is accepted" || fail "it was refused: $T_ERR"
	STsomething=$(tail -n 1 "$RFILE")
	NAMED=$(printf '%s' "$STsomething" | sed -n 's/.*"blob":"\([^"]*\)".*/\1/p')
	NAMED_BYTES=$(printf '%s' "$STsomething" | sed -n 's/.*"blob_bytes":\([0-9]*\).*/\1/p')
	STORED="$R/blobs/$(printf '%.2s' "$NAMED")/$NAMED"
	[ -f "$STORED" ] && pass "and it is stored" || fail "no blob at $STORED"
	[ "$NAMED" = "$(git hash-object "$STORED")" ] && pass "and the name it was given IS git's hash of the bytes that landed" || fail "the blob is named $NAMED but the stored bytes hash to $(git hash-object "$STORED")"
	[ "$NAMED_BYTES" = "$(wc -c <"$STORED" | tr -d ' ')" ] && pass "and blob_bytes counts those same bytes" || fail "blob_bytes says $NAMED_BYTES, the stored payload is $(wc -c <"$STORED" | tr -d ' ') bytes"
	[ "$NAMED" != e69de29bb2d1d6434b8b29ae775ad8c2e48c5391 ] && pass "and it did not land at the empty blob's address, where every later empty payload would have found it" || fail "a payload with content was stored as git's EMPTY blob"
else
	echo "  skip  no readable /proc/loadavg — the st_size-lies-about-content case cannot be driven here"
fi
# M-2: naming a blob ran before the dry-run and unconfigured checks, so a dry
# run created the store it promised not to write and an unconfigured emit gained
# an exit status it must never have (ADR-0008 clause 4).
DRY="$SCRATCH/dry-trace"; DRYON=$(policy "$DRY")
DRY_OUT=$(cat "$PAY" | env TRACE_CONFIG=$DRYON sh "$TRACE" emit --dry-run kind=note --blob - reason='a dry run carrying a payload' 2>&1)
case $DRY_OUT in *'"blob":"'"$HASH"'"'*) pass "--dry-run still names the blob it would have stored" ;; *) fail "--dry-run printed: $DRY_OUT" ;; esac
[ ! -e "$DRY" ] && pass "and created nothing whatever — not even the store it would have written into" || fail "a dry run brought $DRY into being: $(find "$DRY")"
expect_exit 0 "an unconfigured emit whose --blob names nothing is still a silent no-op, never an exit status a caller acts on" -- env TRACE_DIR= TRACE_QUIET=1 sh "$TRACE" emit kind=note --blob "$SCRATCH/no-such-payload" reason=x
expect_exit 2 "blob= as a field is exit 2 — a blob is stored by --blob, never asserted" -- env TRACE_CONFIG="$RON" sh "$TRACE" emit kind=note blob=deadbeef


banner "15b. blob stores a payload WITHOUT an event: the same store, the same name, one line of answer (ticket #306)"
# The tool hooks (#252) store two payloads and then write ONE event naming
# both, and `emit` carries one blob — so until this subcommand the adapter kept
# a second writer of the store, whose review found three defects in exactly
# that duplication. `blob` is the store on its own: the same staging, hashing
# and landing an emit's payload gets, answered as `<hash> <bytes>` on stdout.
BL="$SCRATCH/blob-trace"; BLON=$(policy "$BL")
BPAY="$SCRATCH/blob-payload.txt"
printf 'a tool result\nwith a "quote", a \\ and a tab\there\n' >"$BPAY"
BHASH=$(git hash-object "$BPAY")
BBYTES=$(wc -c <"$BPAY" | tr -d ' ')
t_exec env TRACE_CONFIG=$BLON sh -c 'umask 022; exec sh "$1" blob "$2"' probe "$TRACE" "$BPAY"
[ "$T_STATUS" = 0 ] && pass "blob <file> exits 0" || fail "blob <file> exited $T_STATUS: $T_ERR"
[ "$T_OUT" = "$BHASH $BBYTES" ] && pass "and prints '<hash> <bytes>' on one line, the hash git's own for the same bytes" ||
	fail "blob printed '$T_OUT', git says '$BHASH $BBYTES'"
[ -z "$T_ERR" ] && pass "and says nothing on stderr" || fail "blob spoke on stderr: $T_ERR"
BSTORED="$BL/blobs/$(printf '%.2s' "$BHASH")/$BHASH"
cmp -s "$BPAY" "$BSTORED" && pass "the bytes are stored at blobs/<first two>/<hash>, byte for byte" ||
	fail "no faithful copy at $BSTORED"
BMODE=$(ls -l "$BSTORED" 2>/dev/null | cut -c1-10)
[ "$BMODE" = '-rw-------' ] && pass "readable by its owner alone under a 022 umask ($BMODE) — a payload is private data" ||
	fail "the stored blob's mode is '$BMODE' under a 022 umask"
[ -z "$(find "$BL" -name '*.jsonl' 2>/dev/null)" ] && pass "and NO event file was written — storing is not a decision" ||
	fail "blob wrote an event: $(find "$BL" -name '*.jsonl' -exec cat {} \;)"
[ -z "$(find "$BL/tmp" -type f 2>/dev/null)" ] && pass "and its staging scratch is left empty" ||
	fail "staging files survive under $BL/tmp"
# The SAME store an emit writes: the name `blob` prints is the name an emit
# records for the same bytes, and the emit that follows stores nothing new.
BINODE=$(ls -i "$BSTORED" | awk '{ print $1 }')
env TRACE_CONFIG=$BLON sh "$TRACE" emit kind=note reason='the same bytes, through --blob' --blob "$BPAY"
BLINE=$(cat "$BL/events/$TODAY.jsonl" 2>/dev/null)
case $BLINE in *'"blob":"'"$BHASH"'","blob_bytes":'"$BBYTES"'}') pass "emit --blob records the very name and size blob printed" ;;
*) fail "emit --blob recorded something else: $BLINE" ;; esac
[ "$(find "$BL/blobs" -type f | wc -l | tr -d ' ')" = 1 ] && [ "$(ls -i "$BSTORED" | awk '{ print $1 }')" = "$BINODE" ] &&
	pass "and identical content is stored once, the stored file never rewritten" ||
	fail "the store holds $(find "$BL/blobs" -type f | wc -l) files, or the first was rewritten"
BEFORE=$(cat "$BL/events/$TODAY.jsonl")
BSTDIN=$(env TRACE_CONFIG=$BLON sh "$TRACE" blob - <"$BPAY")
[ "$BSTDIN" = "$BHASH $BBYTES" ] && pass "blob - reads standard input to the same answer" ||
	fail "blob - printed '$BSTDIN'"
[ "$(cat "$BL/events/$TODAY.jsonl")" = "$BEFORE" ] && [ "$(find "$BL/blobs" -type f | wc -l | tr -d ' ')" = 1 ] &&
	pass "and grew no event file and stored nothing twice" ||
	fail "blob - appended an event or stored a second copy"
# Unconfigured is the working state every write has: nothing stored, nothing on
# stdout, exit 0 — and the payload is not even read, so a missing file cannot
# hand a consumer who never opened the policy file a new exit status.
t_exec env TRACE_DIR= TRACE_QUIET=1 sh "$TRACE" blob "$BPAY"
[ "$T_STATUS" = 0 ] && [ -z "$T_OUT" ] && [ -z "$T_ERR" ] &&
	pass "unconfigured, blob is a silent no-op: exit 0, nothing on either stream" ||
	fail "unconfigured blob: status $T_STATUS, out '$T_OUT', err '$T_ERR'"
expect_exit 0 "and a missing payload is still exit 0 when nothing would be stored" -- env TRACE_DIR= TRACE_QUIET=1 sh "$TRACE" blob "$SCRATCH/no-such-payload"
t_exec env TRACE_CONFIG=$OFF sh "$TRACE" blob "$BPAY"
[ "$T_STATUS" = 0 ] && [ -z "$T_OUT" ] && pass "without TRACE_QUIET it still prints nothing on stdout, where a caller reads the name" ||
	fail "unconfigured blob printed '$T_OUT' (status $T_STATUS)"
# Configured, the grammar is the caller's to get right.
expect_exit 2 "blob naming no file is exit 2" -- env TRACE_CONFIG="$BLON" sh "$TRACE" blob "$SCRATCH/no-such-payload"
expect_exit 2 "blob with no argument is exit 2" -- env TRACE_CONFIG="$BLON" sh "$TRACE" blob
expect_exit 2 "blob with two arguments is exit 2 — one payload, one name" -- env TRACE_CONFIG="$BLON" sh "$TRACE" blob "$BPAY" "$BPAY"
# A dash-led argument is refused as an OPTION, with the usage text, even when
# a file of that name exists — without the refusal it reached `cat` as a flag
# and died naming the wrong problem (review of PR #317). Such a file is
# reached as ./-x.
mkdir -p "$SCRATCH/dashdir" && printf 'x' >"$SCRATCH/dashdir/-x"
t_exec env TRACE_CONFIG=$BLON sh -c 'cd "$1" && exec sh "$2" blob -x' probe "$SCRATCH/dashdir" "$TRACE"
[ "$T_STATUS" = 2 ] && case $T_ERR in *'usage:'*) true ;; *) false ;; esac &&
	pass "blob -x is exit 2 with the usage text — an option is not a payload, and blob has none" ||
	fail "blob -x: status $T_STATUS, stderr '$T_ERR'"
expect_exit 0 "and the same file reached as ./-x is stored" -- env TRACE_CONFIG="$BLON" sh -c 'cd "$1" && exec sh "$2" blob ./-x' probe "$SCRATCH/dashdir" "$TRACE"

banner "16. The trace directory says which schema its lines are, and the marker survives an interrupted write (the refusal itself is section 20's)"
[ "$(cat "$R/SCHEMA" 2>/dev/null)" = 1 ] && pass "the first write left a SCHEMA file naming version 1" || fail "SCHEMA says '$(cat "$R/SCHEMA" 2>/dev/null)'"
t_exec env TRACE_CONFIG=$RON sh "$TRACE" verify
[ "$T_STATUS" = 0 ] && pass "verify is green on a schema it knows" || fail "verify failed a clean trace: $T_OUT $T_ERR"
# M-6 (review, PR #263): an interrupted first write can leave a marker that
# names nothing, and an existence-only guard declined to repair it for good.
: >"$R/SCHEMA"
t_exec env TRACE_CONFIG=$RON sh "$TRACE" verify
[ "$T_STATUS" = 0 ] && pass "a marker that names nothing reads as a trace from before the marker existed — verify proceeds rather than refusing" || fail "verify refused an empty marker (exit $T_STATUS): $T_ERR"
env TRACE_CONFIG=$RON sh "$TRACE" emit kind=note reason='after the marker was emptied'
[ "$(cat "$R/SCHEMA")" = 1 ] && pass "and the next write repairs it, so no trace stays nameless" || fail "SCHEMA is still '$(cat "$R/SCHEMA")'"

banner "17. The kit's own wrapper resolves through the kit twin, and passes every argument through"
# The suite may itself be running from a linked worktree of the kit, so the
# expected answer is the ROOT checkout's .trace/ — the same derivation the
# script uses, asked of git rather than assumed.
KIT_ROOT=$(dirname "$(git -C "$KIT" rev-parse --path-format=absolute --git-common-dir)")
( cd "$KIT" && sh scripts/trace.kit.sh dir ) | grep -qx "$KIT_ROOT/.trace" &&
	pass "trace.kit.sh dir names the kit's own .trace/ at the root checkout" || fail "trace.kit.sh dir printed something other than $KIT_ROOT/.trace"
( cd "$KIT" && sh scripts/trace.kit.sh emit --dry-run kind=note reason=pass-through ) | grep -q '"reason":"pass-through"' &&
	pass "the wrapper hands the whole argument list to the script" || fail "arguments did not reach the script through the wrapper"
( cd "$KIT" && sh scripts/trace.kit.sh emit --dry-run kind=bogus >/dev/null 2>&1 ); [ $? = 2 ] &&
	pass "and the script's exit status comes back through it" || fail "exit status was lost through the wrapper"
grep -q "^TRACE_DIR=''" "$KIT/scripts/trace.config.sh" && pass "the shipped policy file carries TRACE_DIR empty" || fail "scripts/trace.config.sh does not ship TRACE_DIR empty"
grep -q "^TRACE_DIR='.trace'" "$KIT/scripts/trace.kit.config.sh" && pass "the kit twin turns tracing on here" || fail "scripts/trace.kit.config.sh does not set TRACE_DIR"

banner "18. The wiring around the script — what the rest of the repo must say"
grep -qx '\.trace/' "$KIT/.gitignore" && pass ".gitignore keeps .trace/ out of version control" || fail ".gitignore does not list .trace/"
for f in scripts/trace.kit.config.sh scripts/trace.kit.sh tests/trace.test.sh; do
	grep -q "KIT_ONLY=.*$f" "$KIT/bootstrap.sh" && pass "$f is on bootstrap's KIT_ONLY list" || fail "$f is missing from KIT_ONLY"
done
grep -qF 'tests/trace.test.sh' "$KIT/README.md" && pass "README names this suite" || fail "README does not name tests/trace.test.sh"
grep -q 'scripts/trace.kit.sh' "$KIT/AGENTS.md" && pass "the root manual names the kit wrapper" || fail "AGENTS.md does not name scripts/trace.kit.sh"
grep -qF '`begin`/`end`' "$KIT/AGENTS.md" && pass "and names begin/end, the two subcommands this slice adds" || fail "AGENTS.md's row does not name begin/end"
grep -qF 'run stack' "$KIT/docs/domain-glossary.md" && pass "the glossary names the run stack" || fail "the glossary has no run stack"
grep -q '^- \*\*Trace\*\*' "$KIT/docs/domain-glossary.md" && pass "the glossary defines Trace" || fail "the glossary has no Trace entry"
[ -f "$KIT"/docs/adr/0008-*.md ] && pass "ADR-0008 exists" || fail "no ADR-0008"
# ADR-0008 is consolidated into a successor that keeps its clause numbers
# (ADR-0021, #692). The successor is found through ADR-0008's own status line,
# so the check is the one hop a reader takes. ADR-0008 stays, as the history:
# the sections below that read an amendment's text read ADR-0008 on purpose,
# and the rule each amendment made is held in the successor's clause instead
# of in ADR-0008's index row, which now says only that it is superseded.
ADR8_OLD=$(ls "$KIT"/docs/adr/0008-*.md | head -1)
ADR8_NEXT=$(t_adr_successor "$KIT/docs/adr" 0008)
adr8_next_num=$(basename "${ADR8_NEXT:-none}" | cut -c1-4)
[ -n "$ADR8_NEXT" ] && pass "ADR-0008's status names its successor, ADR-$adr8_next_num, and the record exists" ||
	fail "ADR-0008's status line does not read 'Superseded by NNNN' naming a record that exists"
adr8_clause() { t_adr_clause "$ADR8_NEXT" "$1"; }
# adr8_leads_moved <old> <new> — the numbers, 1 to 10, of the clauses whose
# bold lead in <new> does not open as <old>'s clause of the same number does,
# each after a space; nothing when every clause kept its number. A missing,
# renumbered or swapped clause is named (review of PR #715, M-2).
adr8_leads_moved() {
	_lm_k=1
	while [ "$_lm_k" -le 10 ]; do
		_lm_t=$(t_adr_clause_title "$1" "$_lm_k")
		case $(t_adr_clause_title "$2" "$_lm_k") in
		"${_lm_t:-no lead in ADR-0008}"*) ;;
		*) printf ' %s' "$_lm_k" ;;
		esac
		_lm_k=$((_lm_k + 1))
	done
}
# adr8_ledger_tickets <old> — the tickets <old>'s Superseded-by ledger says an
# amendment was decided for, one per line, in the ledger's order.
adr8_ledger_tickets() {
	sed -n '/^- \*\*Superseded by\*\*/p' "$1" | grep -oE '[Dd]ecided (at planner ticket|for) #[0-9]+' | grep -oE '#[0-9]+'
}
# adr8_amendments_unnamed <old> <new> <records dir> — every amendment of <old>
# that <new> does not name, each after a space: the tickets <old>'s
# Superseded-by ledger says an amendment was decided for, and every record in
# <records dir> that amends ADR-0008 (ADR-0021 clause 4). The ledger names 23
# tickets; fewer read means the read broke, and a loop over nothing would pass
# having checked nothing (review of PR #715, L-4) — so that prints why instead.
adr8_amendments_unnamed() {
	_au_n=0 _au_miss=
	for _au_t in $(adr8_ledger_tickets "$1") \
		$(grep -l 'amends ADR-0008' "$3"/0*.md 2>/dev/null | sed 's,.*/\([0-9]*\)-.*,ADR-\1,'); do
		_au_n=$((_au_n + 1))
		grep -qF -- "$_au_t" "${2:-/dev/null}" || _au_miss="$_au_miss $_au_t"
	done
	if [ "$_au_n" -lt 23 ]; then printf " (only %s amendments read from ADR-0008's ledger)" "$_au_n"; else printf '%s' "$_au_miss"; fi
}
# adr8_holds_raise_rule <new> — 0 when <new>'s clause 1 holds finding.raise's
# id to [CHML]-[0-9]+ in that rule's own row. Matching the two tokens anywhere
# in the clause passed with the row deleted: both already appear in the
# finding.triage rows above it (review of PR #715, M-3).
adr8_holds_raise_rule() {
	case $(t_adr_clause "$1" 1) in *'`finding.raise` `data.id` — `[CHML]-[0-9]+`'*) return 0 ;; esac
	return 1
}
_a8_bad=$(adr8_leads_moved "$ADR8_OLD" "$ADR8_NEXT")
[ -z "$_a8_bad" ] && pass "the successor's clauses 1 to 10 open as ADR-0008's clauses 1 to 10 do — numbers kept" ||
	fail "the successor's clause does not open as ADR-0008's clause of the same number:$_a8_bad"
# Baits: each repaired check, run on a copy of the record that breaks the rule
# it holds, must name the break — a check that cannot fail is a claim.
ADR8_BAIT="$SCRATCH/adr8-bait"
mkdir -p "$ADR8_BAIT"
awk '/^## Decision outcome/ { d = 1 }
	d && /^2\. \*\*/ { two = 1; three = 0 } d && /^3\. \*\*/ { two = 0; three = 1 } d && /^4\. \*\*/ { three = 0 }
	two { sub(/^2\./, "3."); b = b $0 "\n"; next }
	three { sub(/^3\./, "2."); print; next }
	!two && !three && b != "" { printf "%s", b; b = "" }
	{ print }' "$ADR8_NEXT" >"$ADR8_BAIT/swapped.md"
[ "$(adr8_leads_moved "$ADR8_OLD" "$ADR8_BAIT/swapped.md")" = " 2 3" ] &&
	pass "bait: with clauses 2 and 3 swapped, the lead check names 2 and 3" ||
	fail "bait: the lead check did not name exactly 2 and 3 on a successor with them swapped: '$(adr8_leads_moved "$ADR8_OLD" "$ADR8_BAIT/swapped.md")'"
grep -qF -- 'supersedes ADR-0008' "${ADR8_NEXT:-/dev/null}" && pass "its header says it supersedes ADR-0008" || fail "the successor's header does not say 'supersedes ADR-0008'"
grep -q '^- \*\*Superseded by\*\*:.*ADR-'"$adr8_next_num" "$ADR8_OLD" && pass "and ADR-0008's Superseded-by line names it back" ||
	fail "ADR-0008's Superseded-by line does not name ADR-$adr8_next_num"
grep -q '\*Amended [0-9]' "${ADR8_NEXT:-/dev/null}" && fail "the successor carries a dated '*Amended' block — its rules are folded in, present tense" ||
	pass "the successor carries no dated amendment block"
case $(grep -F '| [0008]' "$KIT/docs/adr/INDEX.md") in
*"| Superseded by $adr8_next_num |") pass "ADR-0008's index row says it is superseded by ADR-$adr8_next_num, and nothing else" ;;
*) fail "ADR-0008's index row's status is not exactly 'Superseded by $adr8_next_num'" ;;
esac
grep -qF "| [$adr8_next_num](" "$KIT/docs/adr/INDEX.md" && pass "and the successor has its own index row" || fail "the index has no row for ADR-$adr8_next_num"
# No amendment is dropped: every ticket ADR-0008's header names as the one an
# amendment was decided for, and every record that amended ADR-0008 since it
# closed (ADR-0021 clause 4), is named in the successor.
_a8_miss=$(adr8_amendments_unnamed "$ADR8_OLD" "$ADR8_NEXT" "$KIT/docs/adr")
[ -z "$_a8_miss" ] && pass "the successor names every amendment of ADR-0008, by ticket and by record" ||
	fail "the successor does not name:$_a8_miss"
sed '/^- \*\*Superseded by\*\*/d' "$ADR8_OLD" >"$ADR8_BAIT/no-ledger.md"
case $(adr8_amendments_unnamed "$ADR8_BAIT/no-ledger.md" "$ADR8_NEXT" "$ADR8_BAIT") in
*'only 0 amendments read'*) pass "bait: with ADR-0008's ledger gone, the amendment check fails having read nothing" ;;
*) fail "bait: the amendment check passed a ledger it read nothing from" ;;
esac
_a8_last=$(adr8_ledger_tickets "$ADR8_OLD" | tail -1)
grep -vF -- "$_a8_last" "$ADR8_NEXT" >"$ADR8_BAIT/unnamed.md"
case $(adr8_amendments_unnamed "$ADR8_OLD" "$ADR8_BAIT/unnamed.md" "$KIT/docs/adr") in
*" $_a8_last"*) pass "bait: with $_a8_last's lines cut from the successor, the amendment check names it" ;;
*) fail "bait: the amendment check did not name $_a8_last, cut from the successor" ;;
esac
# Each rule the first fold of ADR-0008 dropped is held in the clause it binds
# in (#718, from the review of PR #715): one assertion per rule, its sentence
# as the successor states it — word for word from ADR-0008's amendment where
# it still holds — and one bait per rule, the same check on a copy of the
# clause with that sentence cut, which must fail.
# adr8_states <record> <clause> <sentence> — 0 when clause <clause> of
# <record>, flattened, carries <sentence> exactly.
adr8_states() {
	case $(t_adr_clause "$1" "$2") in *"$3"*) return 0 ;; esac
	return 1
}
# adr8_cut <record> <clause> <sentence> — a record holding only clause
# <clause> of <record>, flattened, with the first <sentence> in it cut: the
# bait each assertion is shown to fail on.
adr8_cut() {
	printf '## Decision outcome\n\n'
	t_adr_clause "$1" "$2" | S=$3 awk '{ i = index($0, ENVIRON["S"]); if (i) $0 = substr($0, 1, i - 1) substr($0, i + length(ENVIRON["S"])); print }'
}
# The rows, `<clause>|<source>|<sentence>`; no sentence holds a `|`. Read
# from a here-document, never a pipe, so the loop is not a subshell and its
# failures count.
while IFS='|' read -r _kr_c _kr_src _kr_s; do
	adr8_states "$ADR8_NEXT" "$_kr_c" "$_kr_s" &&
		pass "the successor's clause $_kr_c keeps the $_kr_src rule: $_kr_s" ||
		fail "the successor's clause $_kr_c does not state the $_kr_src rule: $_kr_s"
	adr8_cut "$ADR8_NEXT" "$_kr_c" "$_kr_s" >"$ADR8_BAIT/cut.md"
	adr8_states "$ADR8_BAIT/cut.md" "$_kr_c" "$_kr_s" &&
		fail "bait: with the $_kr_src sentence cut from clause $_kr_c, the check still passes" ||
		pass "bait: with the $_kr_src sentence cut from clause $_kr_c, the check fails"
done <<'EOF'
5|#543|Unconfigured, a named `end` is the silent no-op every call is.
7|ADR-0019 clause 1|the landing script reads `show` only, for `pr.iterate`, `review.verdict` and `pr.open` on the PR it lands (ADR-0019)
5|#627|The subagent-stop hook reads the first-line form too, through the same parser, so the guard refuses exactly the prompts the stop would record as `unattributed`.
5|#453|The Claude Code adapter's subagent-stop hook keys the stack on the payload's `session_id` the same way.
5|ADR-0023 clause 1|Its refusals are `stack <dir>`'s, exit 2 with nothing on stdout, and one more:
5|#769|writing no event and leaving the stack and the registry as it found them
1|#569, the pointer|`summary` and `export` say the count once and point at `verify`; a resolver that fails judges nothing there
1|#569, the advisory's shape|one stderr line naming the file, the line and the value, never a bad line and never the verdict
1|#409|with tool capture on, the call it refused is swept too. `/retro`'s question 6 counts the denials per session and per tool.
1|#628|`/retro`'s question 6 counts it, and the conflicts and stuck checks `data.cause` records.
8|#608|the session's sum stays whole and its split does not.
1|#586, PR #610|`passed` and `escalated` are `docs/specs/spend.md` R21; `failed` came from PR #610, the dispatcher's own word for the last rung (#586).
EOF

banner "12. summary groups the trace, counts it, sums its tokens and prices it on read"
# A READER fixture is written as FILES, not emitted: only a file whose name is
# an older date can exercise --since, and the emitter always writes today's.
# Every line below is shaped exactly as the emitter writes one, so `verify`
# passes on it — which banner 15's refusal case then relies on.
SUM="$SCRATCH/priced"
mkdir -p "$SUM/events"
OLD="$SUM/events/2026-01-02.jsonl"
NOW="$SUM/events/$TODAY.jsonl"
printf '%s\n' \
	'{"v":1,"ts":"2026-01-02T09:00:00Z","id":"a1","kind":"session.usage","skill":"implement","subject":"session:s1","session":"s1","model":"m1","outcome":"ok","tok_in":1000000,"tok_out":1000000,"tok_cache_w":400000,"tok_cache_r":2000000}' >"$OLD"
printf '%s\n' \
	'{"v":1,"ts":"'"$TODAY"'T10:00:00Z","id":"a2","kind":"session.usage","skill":"review-pr","subject":"session:s2","session":"s2","model":"m1","tok_in":1000,"tok_out":0,"tok_cache_w":0,"tok_cache_r":0}' \
	'{"v":1,"ts":"'"$TODAY"'T10:01:00Z","id":"a3","kind":"session.usage","skill":"review-pr","subject":"session:s2","session":"s2","model":"m2","tok_in":5000,"tok_out":0,"tok_cache_w":0,"tok_cache_r":0}' \
	'{"v":1,"ts":"'"$TODAY"'T10:02:00Z","id":"a4","kind":"note","skill":"implement","subject":"ticket:#253","reason":"say \"hi\", back\\ tab\there é","data":{"note":"1,2"}}' \
	'{"v":1,"ts":"'"$TODAY"'T10:03:00Z","id":"a5","kind":"session.usage","skill":"review-pr","subject":"session:s2","session":"s2","model":"v:pro-1.5","tok_in":2000000,"tok_out":1000000,"tok_cache_w":0,"tok_cache_r":0}' \
	'{"v":1,"ts":"'"$TODAY"'T10:04:00Z","id":"a6","kind":"session.usage","skill":"review-pr","subject":"session:s2","session":"s2","model":"9-bad","tok_in":1000,"tok_out":0,"tok_cache_w":0,"tok_cache_r":0}' >"$NOW"
# The price table is POLICY, in the same file as TRACE_DIR. Two models are
# priced and two are not, on purpose: the unpriced pair is what proves the cost
# column never quietly reads zero. `v:pro-1.5` is priced through a name that
# only survives the fold if a colon and a dot both become underscores, and
# `9-bad` folds to `9_BAD`, a legal suffix (banner 19) that this table simply
# does not price — so it reads unpriced like any other unknown model.
PRICED="$SCRATCH/policy.priced.sh"
{
	printf "TRACE_DIR='%s'\n" "$SUM"
	printf "TRACE_PRICE_M1='3,15,3.75,0.30'\n"
	printf "TRACE_PRICE_V_PRO_1_5='1,2,0,0'\n"
} >"$PRICED"

# summary_row <stdout> <key> — one group's row as space-separated fields, so
# the assertions read the numbers and never the column widths.
summary_row() { printf '%s\n' "$1" | awk -v k="$2" '$1 == k { print $2, $3, $4, $5, $6, $7 }'; }

t_exec env TRACE_CONFIG=$PRICED sh "$TRACE" summary --by model
[ "$T_STATUS" = 0 ] && pass "summary --by model exits 0" || fail "summary exited $T_STATUS: $T_ERR"
case $(printf '%s\n' "$T_OUT" | head -1) in
model*events*tok_in*tok_out*tok_cache_w*tok_cache_r*cost_usd*) pass "the header names the axis and the six columns" ;;
*) fail "unexpected header: $(printf '%s\n' "$T_OUT" | head -1)" ;;
esac
[ "$(summary_row "$T_OUT" m1)" = "2 1001000 1000000 400000 2000000 20.103000" ] &&
	pass "m1: two events, the token sums, and 20.103000 — 3 and 15 per million on input and output, then 400000 cache writes at 3.75 and 2000000 cache reads at 0.30" ||
	fail "m1 row was: $(summary_row "$T_OUT" m1)"
[ "$(summary_row "$T_OUT" 'v:pro-1.5')" = "1 2000000 1000000 0 0 4.000000" ] &&
	pass "v:pro-1.5: the model id folds through a colon and a dot to reach its price" ||
	fail "v:pro-1.5 row was: $(summary_row "$T_OUT" 'v:pro-1.5')"
[ "$(summary_row "$T_OUT" m2)" = "1 5000 0 0 0 unpriced" ] &&
	pass "m2 carries tokens and no price, so its cost reads unpriced and never 0" ||
	fail "m2 row was: $(summary_row "$T_OUT" m2)"
[ "$(summary_row "$T_OUT" 9-bad)" = "1 1000 0 0 0 unpriced" ] &&
	pass "a model whose folded name is no legal variable is unpriced, never evaluated" ||
	fail "9-bad row was: $(summary_row "$T_OUT" 9-bad)"
[ "$(summary_row "$T_OUT" '(none)')" = "1 0 0 0 0 0.000000" ] &&
	pass "an event with no model and no tokens groups under (none) and costs 0 — zero tokens cost nothing at any price" ||
	fail "(none) row was: $(summary_row "$T_OUT" '(none)')"
[ "$(summary_row "$T_OUT" TOTAL)" = "6 3007000 2000000 400000 2000000 unpriced" ] &&
	pass "TOTAL sums every group and refuses to name a figure while any token-bearing event is unpriced" ||
	fail "TOTAL row was: $(summary_row "$T_OUT" TOTAL)"
case $T_ERR in *m2*) pass "stderr names a model that carried tokens and had no price" ;; *) fail "stderr did not name m2: $T_ERR" ;; esac
case $T_ERR in *9-bad*) pass "and the digit-initial one the table does not price" ;; *) fail "stderr did not name 9-bad: $T_ERR" ;; esac

t_exec env TRACE_CONFIG=$PRICED sh "$TRACE" summary --by skill
[ "$(summary_row "$T_OUT" implement)" = "2 1000000 1000000 400000 2000000 20.100000" ] &&
	pass "--by skill prices a group whose only token-bearing event is priced" ||
	fail "implement row was: $(summary_row "$T_OUT" implement)"
[ "$(summary_row "$T_OUT" review-pr)" = "4 2007000 1000000 0 0 unpriced" ] &&
	pass "and a group that mixes a priced and an unpriced model reads unpriced, never a partial sum" ||
	fail "review-pr row was: $(summary_row "$T_OUT" review-pr)"
t_exec env TRACE_CONFIG=$PRICED sh "$TRACE" summary --by kind
[ "$(summary_row "$T_OUT" session.usage)" = "5 3007000 2000000 400000 2000000 unpriced" ] && pass "--by kind groups on the closed vocabulary" || fail "session.usage row was: $(summary_row "$T_OUT" session.usage)"
t_exec env TRACE_CONFIG=$PRICED sh "$TRACE" summary --by session
[ "$(summary_row "$T_OUT" s1)" = "1 1000000 1000000 400000 2000000 20.100000" ] && pass "--by session groups on the session field" || fail "s1 row was: $(summary_row "$T_OUT" s1)"
t_exec env TRACE_CONFIG=$PRICED sh "$TRACE" summary --by model --since "$TODAY"
[ "$(summary_row "$T_OUT" m1)" = "1 1000 0 0 0 0.003000" ] &&
	pass "--since drops the older day's file: 1000 input tokens at 3 per million is 0.003000" ||
	fail "m1 row since $TODAY was: $(summary_row "$T_OUT" m1)"
t_exec env TRACE_CONFIG=$PRICED sh "$TRACE" summary
case $(printf '%s\n' "$T_OUT" | head -1) in kind*) pass "--by defaults to kind" ;; *) fail "the default axis is not kind: $(printf '%s\n' "$T_OUT" | head -1)" ;; esac
# #583: tier and domain join the axes — the columns a spawn's Trace-Spawn line
# fills on its agent.stop. None of these events carries either, so each groups
# whole under (none), priced as any other axis is.
for ax583 in tier domain; do
	t_exec env TRACE_CONFIG=$PRICED sh "$TRACE" summary --by $ax583
	[ "$T_STATUS" = 0 ] && [ "$(printf '%s\n' "$T_OUT" | head -1 | awk '{ print $1 }')" = "$ax583" ] &&
		[ "$(summary_row "$T_OUT" '(none)')" = "$(summary_row "$T_OUT" TOTAL)" ] &&
		pass "summary --by $ax583 is accepted, and events carrying no $ax583 group under (none)" ||
		fail "summary --by $ax583: exit $T_STATUS, stdout '$T_OUT', stderr '$T_ERR'"
done
expect_exit 2 "an unknown --by axis is exit 2 — the axis vocabulary is closed" -- env TRACE_CONFIG="$PRICED" sh "$TRACE" summary --by bogus
expect_said "kind, skill, model, session, tier, domain"
expect_exit 2 "a malformed --since is exit 2" -- env TRACE_CONFIG="$PRICED" sh "$TRACE" summary --since yesterday
t_exec env TRACE_CONFIG=$OFF sh "$TRACE" summary --by model
[ "$T_STATUS" = 0 ] && [ -z "$T_OUT" ] && pass "summary on an unconfigured trace is exit 0 and silent on stdout" || fail "summary unconfigured printed '$T_OUT' (exit $T_STATUS)"

banner "13. A price is four numbers per million tokens, and a malformed one is the operator error it is"
BADP="$SCRATCH/policy.badprice.sh"
printf "TRACE_DIR='%s'\nTRACE_PRICE_M1='3,15'\n" "$SUM" >"$BADP"
expect_exit 2 "a price missing two of its four fields is exit 2" -- env TRACE_CONFIG="$BADP" sh "$TRACE" summary --by model
expect_said "TRACE_PRICE_M1"
BADP2="$SCRATCH/policy.badprice2.sh"
printf "TRACE_DIR='%s'\nTRACE_PRICE_M1='3,15,free,0.30'\n" "$SUM" >"$BADP2"
expect_exit 2 "a price field that is not a number is exit 2, never silently zero" -- env TRACE_CONFIG="$BADP2" sh "$TRACE" summary --by model

banner "14. export is the importable artifact: JSONL verbatim, CSV flat and priced"
t_exec env TRACE_CONFIG=$PRICED sh "$TRACE" export
[ "$T_STATUS" = 0 ] && [ "$(printf '%s\n' "$T_OUT" | grep -c .)" = 6 ] && pass "export prints the six selected events" || fail "export printed $(printf '%s\n' "$T_OUT" | grep -c .) lines (exit $T_STATUS): $T_ERR"
# The WHOLE stream against the files, not just its first line: an export that
# rewrote every event after the first would have passed a first-line check.
[ "$T_OUT" = "$(cat "$OLD" "$NOW")" ] && pass "and prints them verbatim, every line of them, oldest day first — an event is a fact, so the JSONL form adds nothing" || fail "the JSONL form is not the files' own bytes"
t_exec env TRACE_CONFIG=$PRICED sh "$TRACE" export --since "$TODAY"
# WHICH five, not how many: --since returning any five events would have passed
# a count.
[ "$T_OUT" = "$(cat "$NOW")" ] && pass "--since selects by the file's date — exactly today's five events, and the older day's not at all" || fail "export --since printed something other than today's file: $T_OUT"

t_exec env TRACE_CONFIG=$PRICED sh "$TRACE" export --csv
[ "$T_STATUS" = 0 ] && pass "export --csv exits 0" || fail "export --csv exited $T_STATUS: $T_ERR"
CSVH=$(printf '%s\n' "$T_OUT" | head -1)
# Head and tail rather than the whole row: the envelope's middle is the field
# list in scripts/trace.sh, and a later slice adding a field there should widen
# this CSV without failing this assertion.
# The WHOLE header, not head and tail fragments: a CSV that dropped or reordered
# a middle envelope column would have kept both ends intact and passed. The
# column order IS the contract a database reads, so a later slice that adds a
# field to the event owes this line an edit.
WANT_H='v,ts,id,kind,skill,subject,related,session,run,parent,tier,domain,harness,model,outcome,reason,tok_in,tok_out,tok_cache_w,tok_cache_r,cost_usd,priced_at,price_src,data'
[ "$CSVH" = "$WANT_H" ] &&
	pass "the header is the event envelope's own columns in order, then the three computed on read, then the data map" ||
	fail "CSV header is not the documented column list:$(printf '\n    got:  %s\n    want: %s' "$CSVH" "$WANT_H")"
[ "$(printf '%s\n' "$T_OUT" | grep -c .)" = 7 ] && pass "one header row and six event rows" || fail "CSV had $(printf '%s\n' "$T_OUT" | grep -c .) lines"
ROW1=$(printf '%s\n' "$T_OUT" | grep ',a1,')
case $ROW1 in *,1000000,1000000,400000,2000000,20.100000,*) pass "the priced row carries bare token counts and its computed cost_usd" ;; *) fail "row a1 was: $ROW1" ;; esac
case $ROW1 in *,20.100000,2[0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]T[0-9][0-9]:[0-9][0-9]:[0-9][0-9]Z,"$PRICED",*) pass "priced_at stamps when it was priced and price_src names the table that priced it" ;; *) fail "priced_at/price_src wrong in: $ROW1" ;; esac
ROW3=$(printf '%s\n' "$T_OUT" | grep ',a3,')
case $ROW3 in *,unpriced,*) pass "an unpriced model exports the word, not a number" ;; *) fail "row a3 was: $ROW3" ;; esac
# The escaper's inverse: the CSV column carries the REAL value, so a quote is
# doubled per RFC 4180 and the JSON backslash escapes are gone.
WANT=$(printf '"say ""hi"", back\\ tab\there é"')
ROW4=$(printf '%s\n' "$T_OUT" | grep ',a4,')
case $ROW4 in *"$WANT"*) pass "a reason with a quote, a comma, a backslash, a tab and non-ASCII round-trips into one CSV field" ;; *) fail "the reason cell was not CSV-escaped: $ROW4" ;; esac
case $ROW4 in *'"{""note"":""1,2""}"'*) pass "the data map travels as one JSON string column" ;; *) fail "the data cell was not one quoted JSON column: $ROW4" ;; esac
case $ROW4 in *,0.000000,*) pass "an event with no tokens costs 0.000000 whatever its model" ;; *) fail "row a4 cost was not 0.000000: $ROW4" ;; esac
case $ROW4 in *ticket:#253*) pass "and a value needing no quoting is left bare, so a database reads its own types" ;; *) fail "subject missing from row a4: $ROW4" ;; esac
if command -v node >/dev/null 2>&1; then
	printf '%s\n' "$T_OUT" | node -e '
		const rows = require("fs").readFileSync(0, "utf8").trim().split("\n");
		const cols = (l) => { const o = []; let f = "", q = false; for (let i = 0; i < l.length; i++) { const c = l[i];
			if (q) { if (c === "\"" && l[i + 1] === "\"") { f += "\""; i++; } else if (c === "\"") q = false; else f += c; }
			else if (c === "\"") q = true; else if (c === ",") { o.push(f); f = ""; } else f += c; } o.push(f); return o; };
		const n = cols(rows[0]).length;
		for (const r of rows) if (cols(r).length !== n) { console.error("row has " + cols(r).length + " fields, not " + n + ": " + r); process.exit(1); }' &&
		pass "every row parses to the header's field count under a real CSV reader" ||
		fail "a CSV row does not have the header's field count"
else
	echo "  skip  node is not on PATH — the CSV field-count check not run"
fi
t_exec env TRACE_CONFIG=$OFF sh "$TRACE" export --csv
[ "$T_STATUS" = 0 ] && [ -z "$T_OUT" ] && pass "export on an unconfigured trace is exit 0 and silent on stdout" || fail "export unconfigured printed '$T_OUT' (exit $T_STATUS)"

banner "15. export refuses while verify fails — a corrupt trace is never an import"
printf 'hand-edited, not an event\n' >>"$NOW"
t_exec env TRACE_CONFIG=$PRICED sh "$TRACE" export
[ "$T_STATUS" = 1 ] && pass "export over a trace with a bad line is exit 1 — verify's own verdict" || fail "export exited $T_STATUS on a bad line"
[ -z "$T_OUT" ] && pass "and prints no rows at all, so half an import is impossible" || fail "export printed rows despite the bad line"
case $T_ERR in *"$TODAY.jsonl:6"*) pass "and names the file and line on stderr" ;; *) fail "the refusal did not name file:line: $T_ERR" ;; esac
t_exec env TRACE_CONFIG=$PRICED sh "$TRACE" export --csv
[ "$T_STATUS" = 1 ] && [ -z "$T_OUT" ] && pass "the CSV form refuses the same way" || fail "export --csv did not refuse (exit $T_STATUS)"

banner "16. The price table is policy: the shipped file documents the shape, the kit twin carries it filled and dated"
assert_file_has "$KIT/scripts/trace.config.sh" "TRACE_PRICE_" "the shipped policy file documents the price variable"
grep -q '^TRACE_PRICE_' "$KIT/scripts/trace.config.sh" &&
	fail "the shipped policy file ASSIGNS a price — the kit ships none, for the reason it ships no model id" ||
	pass "and assigns none: the kit ships no price, for the reason it ships no model id"
# The twin owes an entry per model its own tier mapping names, each carrying
# FOUR numbers per million tokens, and a header that says when they were read
# off the vendors' pages. An empty value is the honest state for a table
# nobody checked; a filled one is a claim with a date on it (operator decision,
# 2026-09-28: the numbers come from the vendors' own pricing pages).
TWIN_N=$(grep -c "^TRACE_PRICE_[A-Z0-9_]*='[0-9][0-9.]*,[0-9][0-9.]*,[0-9][0-9.]*,[0-9][0-9.]*'$" "$KIT/scripts/trace.kit.config.sh")
[ "$TWIN_N" -ge 5 ] &&
	pass "the kit twin carries the price table FILLED — $TWIN_N entries with four numbers each, one per model its tier mapping names" ||
	fail "scripts/trace.kit.config.sh carries $TWIN_N filled TRACE_PRICE_ entries, fewer than the five models scripts/agents.kit.config.sh maps"
grep -q "^TRACE_PRICE_[A-Z0-9_]*=''" "$KIT/scripts/trace.kit.config.sh" &&
	fail "an entry in the kit twin's price table is still empty — every mapped model owes its four numbers" ||
	pass "and none of them is left empty"
grep -qE 'Last checked: *20[0-9]{2}-[0-9]{2}-[0-9]{2}' "$KIT/scripts/trace.kit.config.sh" &&
	pass "and the table's header carries the date the numbers were read" ||
	fail "the kit twin's price table header does not say 'Last checked: <YYYY-MM-DD>'"
grep -qi 'last checked: *never' "$KIT/scripts/trace.kit.config.sh" &&
	fail "the header still says NEVER over filled values — a claim nobody made" ||
	pass "and no longer says NEVER"
grep -qE 'https?://' "$KIT/scripts/trace.kit.config.sh" &&
	pass "and names the vendor pages the numbers came from" ||
	fail "the kit twin does not name a source for its prices"
assert_file_has "$KIT/AGENTS.md" "summary" "the root manual's trace row names the reading subcommands"
assert_file_has "$KIT/AGENTS.md" "export" "the root manual's trace row names the reading subcommands"

banner "17. The reader's price lookup is the operator's own name for the model (review of PR #262)"
# Every case here is a finding from the independent review on PR #262, each
# reproduced against the branch before it was fixed, each named by its finding
# id so the next reader can follow the trail back to the thread.

# H-1. The lookup folded the JSON-ESCAPED field body, so a model carrying a
# quote, a backslash or a tab resolved to a variable name no operator would
# ever write: `a"b` folded to A__B rather than the A_B they typed. Emitted
# through the real emitter, so the escaping is the emitter's own.
H1="$SCRATCH/h1"
H1P="$SCRATCH/policy.h1.sh"
printf "TRACE_DIR='%s'\nTRACE_PRICE_A_B='1,1,1,1'\nTRACE_PRICE_C_D='2,0,0,0'\n" "$H1" >"$H1P"
TRACE_CONFIG=$H1P sh "$TRACE" emit kind=session.usage model='a"b' tok_in=1000000
TRACE_CONFIG=$H1P sh "$TRACE" emit kind=session.usage model="c${TAB}d" tok_in=1000000
t_exec env TRACE_CONFIG=$H1P sh "$TRACE" summary --by model
[ "$(summary_row "$T_OUT" 'a"b')" = "1 1000000 0 0 0 1.000000" ] &&
	pass "H-1: a model carrying a quote is priced by the name the operator typed, not by the escaped body" ||
	fail "H-1: the a\"b row was: $(summary_row "$T_OUT" 'a\"b') / $(summary_row "$T_OUT" 'a"b')"
case $T_ERR in *'a\"b'*) fail "H-1: the unpriced note still names the escaped body" ;; *) pass "H-1: and the diagnostics name the real id too" ;; esac
t_exec env TRACE_CONFIG=$H1P sh "$TRACE" export --csv
case $T_OUT in *',2.000000,'*) pass "H-1: a model carrying a tab prices in the CSV as well" ;; *) fail "H-1: the tab-carrying model did not price: $T_OUT" ;; esac

# H-2. `for m in $models` and `set -- $(files)` field-split AND glob. A model
# called `alpha*` was silently replaced by whatever file the CALLER's cwd
# happened to hold, so the price of one model was looked up under another
# model's name — and the diagnostics named the wrong one.
H2="$SCRATCH/h2"
H2P="$SCRATCH/policy.h2.sh"
printf "TRACE_DIR='%s'\nTRACE_PRICE_ALPHA_='5,0,0,0'\n" "$H2" >"$H2P"
TRACE_CONFIG=$H2P sh "$TRACE" emit kind=session.usage model='alpha*' tok_in=1000000
mkdir -p "$SCRATCH/globbait" && : >"$SCRATCH/globbait/alphax"
t_exec env TRACE_CONFIG=$H2P sh -c "cd '$SCRATCH/globbait' && sh '$TRACE' summary --by model"
[ "$(summary_row "$T_OUT" 'alpha*')" = "1 1000000 0 0 0 5.000000" ] &&
	pass "H-2: a model carrying a glob character is read literally, whatever files the caller's cwd holds" ||
	fail "H-2: the alpha* row was: $(summary_row "$T_OUT" 'alpha*')"
case $T_ERR in *alphax*) fail "H-2: a filename from the caller's cwd leaked into the price lookup" ;; *) pass "H-2: and no filename from that directory reached the diagnostics" ;; esac
# The same expansion selects the event FILES, so a trace directory whose own
# path carries a glob character must still be read.
H2G="$SCRATCH/glob[1]dir"
H2GP="$SCRATCH/policy.h2g.sh"
printf "TRACE_DIR='%s'\n" "$H2G" >"$H2GP"
TRACE_CONFIG=$H2GP sh "$TRACE" emit kind=note subject='ticket:#262' reason='under a bracketed path'
t_exec env TRACE_CONFIG=$H2GP sh "$TRACE" export
case $T_OUT in *'under a bracketed path'*) pass "H-2: and a trace directory whose path carries a glob character is still read" ;; *) fail "H-2: export found nothing under $H2G: '$T_OUT'" ;; esac

# H-3. The two-stage pipeline rounded each group to six places and then summed
# the rounded rows, so the SAME events totalled differently depending on which
# axis you grouped them by. A total that moves when you change the question is
# not a total.
H3="$SCRATCH/h3"
H3P="$SCRATCH/policy.h3.sh"
printf "TRACE_DIR='%s'\nTRACE_PRICE_T='0.4,0,0,0'\n" "$H3" >"$H3P"
TRACE_CONFIG=$H3P sh "$TRACE" emit kind=note skill=one model=t tok_in=1
TRACE_CONFIG=$H3P sh "$TRACE" emit kind=note skill=two model=t tok_in=1
BY_SKILL=$(env TRACE_CONFIG=$H3P sh "$TRACE" summary --by skill 2>/dev/null | awk '$1 == "TOTAL" { print $7 }')
BY_KIND=$(env TRACE_CONFIG=$H3P sh "$TRACE" summary --by kind 2>/dev/null | awk '$1 == "TOTAL" { print $7 }')
BY_MODEL=$(env TRACE_CONFIG=$H3P sh "$TRACE" summary --by model 2>/dev/null | awk '$1 == "TOTAL" { print $7 }')
[ "$BY_SKILL" = "$BY_KIND" ] && [ "$BY_KIND" = "$BY_MODEL" ] &&
	pass "H-3: TOTAL is the same figure on every axis over the same events ($BY_KIND) — the rounding happens at display, not between the two stages" ||
	fail "H-3: TOTAL moved with the axis — by skill $BY_SKILL, by kind $BY_KIND, by model $BY_MODEL"
[ "$BY_KIND" = "0.000001" ] && pass "H-3: and it is the sum of the two unrounded costs, not the sum of two rounded zeros" || fail "H-3: TOTAL was $BY_KIND, not 0.000001"

# M-1. `IFS=,` word splitting drops a TRAILING empty field, so '1,2,3,4,'
# counted as four prices and was accepted.
BADP3="$SCRATCH/policy.badprice3.sh"
printf "TRACE_DIR='%s'\nTRACE_PRICE_M1='3,15,3.75,0.30,'\n" "$SUM" >"$BADP3"
expect_exit 2 "M-1: a price with a trailing comma is exit 2 — word splitting hid the empty fifth field" -- env TRACE_CONFIG="$BADP3" sh "$TRACE" summary --by model
BADP4="$SCRATCH/policy.badprice4.sh"
printf "TRACE_DIR='%s'\nTRACE_PRICE_M1=',3,15,3.75'\n" "$SUM" >"$BADP4"
expect_exit 2 "M-1: and a leading comma is too" -- env TRACE_CONFIG="$BADP4" sh "$TRACE" summary --by model

# M-2. A missing field and a field whose literal value is the text `(none)`
# were merged into one row, so both counts and both costs were wrong.
M2="$SCRATCH/m2"
M2P=$(policy "$M2")
TRACE_CONFIG=$M2P sh "$TRACE" emit kind=note reason='the skill field is absent'
TRACE_CONFIG=$M2P sh "$TRACE" emit kind=note skill='(none)' reason='the skill field literally says (none)'
t_exec env TRACE_CONFIG=$M2P sh "$TRACE" summary --by skill
[ "$(printf '%s\n' "$T_OUT" | awk '$1 == "(none)"' | grep -c .)" = 2 ] &&
	pass "M-2: an absent field and a literal (none) are two rows, never one merged count" ||
	fail "M-2: the two groups did not stay apart: $T_OUT"
[ "$(printf '%s\n' "$T_OUT" | awk '$1 == "TOTAL" { print $2 }')" = 2 ] && pass "M-2: and the total still counts both events once" || fail "M-2: TOTAL was wrong: $T_OUT"

# M-3. The script lost its executable bit to a `mv` while it was being edited.
# Nothing in this suite invokes it directly, which is exactly why the bit could
# go missing without a single assertion noticing.
[ -x "$TRACE" ] && pass "M-3: scripts/trace.sh is executable, so a direct invocation still works" || fail "M-3: scripts/trace.sh has lost its executable bit"

# The reviewer's coverage audit: cache_write and cache_read were weighted by
# equal token counts everywhere, so swapping the two rates left the whole suite
# green. A cache-only event with unequal counts is the cheapest oracle.
CACHE="$SCRATCH/cache"
CACHEP="$SCRATCH/policy.cache.sh"
printf "TRACE_DIR='%s'\nTRACE_PRICE_K='0,0,10,1'\n" "$CACHE" >"$CACHEP"
TRACE_CONFIG=$CACHEP sh "$TRACE" emit kind=session.usage model=k tok_cache_w=100000 tok_cache_r=3000000
t_exec env TRACE_CONFIG=$CACHEP sh "$TRACE" summary --by model
[ "$(summary_row "$T_OUT" k)" = "1 0 0 100000 3000000 4.000000" ] &&
	pass "the cache rates are weighted by their own counts — 100000 at 10 plus 3000000 at 1 is 4.000000, and swapping the two rates would read 31.000000" ||
	fail "the cache-only row was: $(summary_row "$T_OUT" k)"

banner "18. summary over a damaged trace says so in its own first line — a total nobody mistakes for clean (operator decision, 2026-09-28)"
DAMAGED="$SCRATCH/damaged"
mkdir -p "$DAMAGED/events"
cp "$SUM/events/2026-01-02.jsonl" "$DAMAGED/events/"
grep -v 'hand-edited' "$NOW" >"$DAMAGED/events/$TODAY.jsonl"
DPOL=$(policy "$DAMAGED")
printf "TRACE_PRICE_M1='3,15,3.75,0.30'\n" >>"$DPOL"
t_exec env TRACE_CONFIG=$DPOL sh "$TRACE" summary --by model
[ "$T_STATUS" = 0 ] && pass "summary on a clean trace exits 0" || fail "summary exited $T_STATUS on a clean trace: $T_ERR"
case $T_OUT in *"verify: FAILED"*) fail "a clean trace was marked as failed verify" ;; *) pass "and carries no verify marker when the trace is clean" ;; esac
printf 'hand-edited, not an event\n' >>"$DAMAGED/events/$TODAY.jsonl"
t_exec env TRACE_CONFIG=$DPOL sh "$TRACE" summary --by model
[ "$T_STATUS" = 0 ] && pass "summary on a damaged trace still exits 0 — a glance is not an import" || fail "summary exited $T_STATUS on a damaged trace"
case $(printf '%s\n' "$T_OUT" | sed -n 1p) in "verify: FAILED"*) pass "and its FIRST line says verify FAILED, so the totals below are never quoted as clean" ;; *) fail "the first line of summary did not mark the failed verify: $(printf '%s\n' "$T_OUT" | sed -n 1p)" ;; esac
case $T_OUT in *"1 bad line"*) pass "and counts the bad LINES — one, however many findings verify raised for it" ;; *) fail "the marker does not count the bad lines: $T_OUT" ;; esac
# The trap the count fell into once: with node on PATH verify names the same
# line twice, structurally and from the parse, and a marker that counted
# findings said 2. Pin the double report, so the count's job stays visible.
if command -v node >/dev/null 2>&1; then
	[ "$(printf '%s\n' "$T_ERR" | grep -c "$TODAY.jsonl:")" -ge 2 ] &&
		pass "verify reported that one line more than once on stderr (structural and parse), and the marker still said 1" ||
		fail "expected verify to name the bad line at least twice with node present: $T_ERR"
fi
case $T_ERR in *"$TODAY.jsonl:"*) pass "and verify's own findings go to stderr, file:line" ;; *) fail "stderr did not carry verify's file:line: $T_ERR" ;; esac
[ "$(summary_row "$T_OUT" m1)" = "2 1001000 1000000 400000 2000000 20.103000" ] &&
	pass "and the rows themselves are still the rows" || fail "m1 row changed: $(summary_row "$T_OUT" m1)"

banner "19. A model id that starts with a digit is priceable — the fold's token only has to be a legal suffix (review of PR #262)"
NINE="$SCRATCH/nine"
mkdir -p "$NINE/events"
printf '%s\n' '{"v":1,"ts":"'"$TODAY"'T10:04:00Z","id":"n1","kind":"session.usage","skill":"review-pr","subject":"session:s9","session":"s9","model":"9-bad","tok_in":1000000,"tok_out":0,"tok_cache_w":0,"tok_cache_r":0}' >"$NINE/events/$TODAY.jsonl"
NPOL=$(policy "$NINE")
printf "TRACE_PRICE_9_BAD='2,0,0,0'\n" >>"$NPOL"
t_exec env TRACE_CONFIG=$NPOL sh "$TRACE" summary --by model
[ "$(summary_row "$T_OUT" 9-bad)" = "1 1000000 0 0 0 2.000000" ] &&
	pass "TRACE_PRICE_9_BAD prices the model 9-bad — a digit-initial token is a legal variable suffix" ||
	fail "9-bad did not price through TRACE_PRICE_9_BAD: $(summary_row "$T_OUT" 9-bad)"

banner "20. A schema this reader does not know is its own exit code — 3, cannot judge this trace (ADR-0008 clause 4, amended 2026-09-28 for #271)"
# The state the amendment separates from both its neighbours: nothing failed and
# nobody typed anything wrong, so it is neither verify's verdict (1) nor a caller
# error (2). Driven RED against the script that returned 1 here — where `export`
# refused with a message about a bad line there was none of, and `summary` said
# "verify: FAILED — 0 bad line(s)", a count of nothing that reads as almost clean.
UNS="$SCRATCH/unsupported"
mkdir -p "$UNS/events"
printf '%s\n' '{"v":1,"ts":"'"$TODAY"'T11:00:00Z","id":"u1","kind":"session.usage","skill":"implement","subject":"session:su","session":"su","model":"m1","tok_in":1000000,"tok_out":0,"tok_cache_w":0,"tok_cache_r":0}' >"$UNS/events/$TODAY.jsonl"
UPOL=$(policy "$UNS")
printf "TRACE_PRICE_M1='3,15,3.75,0.30'\n" >>"$UPOL"
# The probe is 3: schema 2 is read beside 1 (T-150, the kit's ADR-0064).
# The two baselines first, because this section must move neither of them.
t_exec env TRACE_CONFIG=$UPOL sh "$TRACE" verify
[ "$T_STATUS" = 0 ] && pass "with no SCHEMA marker at all, verify is green — a trace from before the marker existed is still this reader's" || fail "verify exited $T_STATUS with no marker: $T_ERR"
printf '1\n' >"$UNS/SCHEMA"
t_exec env TRACE_CONFIG=$UPOL sh "$TRACE" verify
[ "$T_STATUS" = 0 ] && pass "and a marker naming version 1 is green too" || fail "verify exited $T_STATUS on schema 1: $T_ERR"

printf '3\n' >"$UNS/SCHEMA"
t_exec env TRACE_CONFIG=$UPOL sh "$TRACE" verify
[ "$T_STATUS" = 3 ] && pass "a SCHEMA of 3 makes verify exit 3 — no verdict is not a bad verdict (1), and the caller's command was well formed (2)" || fail "verify exited $T_STATUS on schema 3, and 3 is the code for a trace it cannot judge"
case $T_ERR in *"schema 3"*) pass "and the refusal names the version it found" ;; *) fail "the refusal did not name version 3: $T_ERR" ;; esac
case $T_ERR in *"reads 1"*) pass "and the version it does read, so the operator knows which end is behind" ;; *) fail "the refusal did not name the version it reads: $T_ERR" ;; esac
[ -z "$T_OUT" ] && pass "and it judges no line" || fail "verify judged lines under a schema it cannot read: $T_OUT"

t_exec env TRACE_CONFIG=$UPOL sh "$TRACE" export
[ "$T_STATUS" = 3 ] && pass "export refuses with the same 3 — a caller told 1 would hunt for a bad line there is none of" || fail "export exited $T_STATUS on an unsupported schema"
[ -z "$T_OUT" ] && pass "and prints nothing at all" || fail "export printed rows under a schema it cannot read: $T_OUT"
# H-1 (review, PR #292): matching *schema* here matched VERIFY's own line
# flowing through, so deleting export's whole refusal branch left the suite
# green. Match export's OWN sentence, and pin the absence of the wrong one.
case $T_ERR in *"export refused — the schema"*) pass "and export's OWN refusal says the schema is why" ;; *) fail "export's refusal did not name the schema: $T_ERR" ;; esac
case $T_ERR in *"verify fails on this selection"*) fail "export blamed a failing verify, the one message this state exists to suppress: $T_ERR" ;; *) pass "and never says verify fails, which would send the operator hunting for a bad line" ;; esac
case $T_ERR in *"$TODAY.jsonl:"*) fail "export blamed a line when no line was judged: $T_ERR" ;; *) pass "and blames no line, because none was judged" ;; esac
t_exec env TRACE_CONFIG=$UPOL sh "$TRACE" export --csv
[ "$T_STATUS" = 3 ] && [ -z "$T_OUT" ] && pass "the CSV form refuses the same way, header included" || fail "export --csv did not refuse with 3 (exit $T_STATUS): $T_OUT"

t_exec env TRACE_CONFIG=$UPOL sh "$TRACE" summary --by model
[ "$T_STATUS" = 0 ] && pass "summary still exits 0 — a glance is not an import" || fail "summary exited $T_STATUS on an unsupported schema"
case $(printf '%s\n' "$T_OUT" | sed -n 1p) in "verify: UNSUPPORTED SCHEMA 3") pass "and its FIRST line is that marker, naming the version" ;; *) fail "summary's first line was: $(printf '%s\n' "$T_OUT" | sed -n 1p)" ;; esac
case $T_OUT in *"bad line"*) fail "summary counted bad lines under a schema it never judged: $T_OUT" ;; *) pass "and counts no bad lines, because it judged none" ;; esac
[ "$(summary_row "$T_OUT" m1)" = "1 1000000 0 0 0 3.000000" ] && pass "and the rows below are still the rows, priced as ever" || fail "the m1 row changed under an unsupported schema: $(summary_row "$T_OUT" m1)"

# The two states must not collapse into one another.
printf '1\n' >"$UNS/SCHEMA"
printf 'hand-edited, not an event\n' >>"$UNS/events/$TODAY.jsonl"
t_exec env TRACE_CONFIG=$UPOL sh "$TRACE" verify
[ "$T_STATUS" = 1 ] && pass "a bad line under a KNOWN schema is still exit 1 — the verdict code did not move" || fail "verify exited $T_STATUS on a bad line"
t_exec env TRACE_CONFIG=$UPOL sh "$TRACE" export
[ "$T_STATUS" = 1 ] && pass "and export still carries that verdict out" || fail "export exited $T_STATUS on a bad line"
t_exec env TRACE_CONFIG=$UPOL sh "$TRACE" summary --by model
case $(printf '%s\n' "$T_OUT" | sed -n 1p) in "verify: FAILED — 1 bad line"*) pass "and summary still counts the bad line" ;; *) fail "summary's first line was: $(printf '%s\n' "$T_OUT" | sed -n 1p)" ;; esac
printf '3\n' >"$UNS/SCHEMA"
t_exec env TRACE_CONFIG=$UPOL sh "$TRACE" verify
[ "$T_STATUS" = 3 ] && pass "and a damaged trace under an UNKNOWN schema reports the schema, not the damage — a reader that cannot read the shape cannot call the line bad" || fail "verify exited $T_STATUS on a bad line under schema 3"
: >"$UNS/SCHEMA"
t_exec env TRACE_CONFIG=$UPOL sh "$TRACE" verify
[ "$T_STATUS" = 1 ] && pass "while a marker that names nothing is no version at all, and the bad line is judged as ever (M-6, PR #263)" || fail "verify exited $T_STATUS on an empty marker"

# The contract is only widened where its readers look for it.
case $(sed -n '/^# STREAMS AND EXIT CODES/,/^#$/p' "$TRACE") in *"exit 3"*) pass "the script's own exit-code paragraph names 3" ;; *) fail "the header's exit-code paragraph does not name exit 3" ;; esac
# L-1 (review, PR #292): the label says ROW, so the check has to say row —
# a bare file-wide grep keeps passing when some other row names the code.
grep -F 'scripts/trace.sh' "$KIT/AGENTS.md" | grep -qF 'exit 3' && pass "and the root manual's trace ROW names it" || fail "AGENTS.md's trace row does not name exit 3"
# Reads ADR-0008 on purpose: the amendment's own text, kept there as history (#692).
grep -qF 'Amended 2026-09-28 (#271)' "$KIT/docs/adr/0008-decisions-are-traced-to-a-local-append-only-record.md" &&
	pass "and ADR-0008 carries the dated amendment that chose it" || fail "ADR-0008 has no dated amendment for #271"

banner "21. A numbered subject is spelled one way: ticket, pr and prd carry their # (ticket #305)"
# The first retrospective over the kit's own trace found one ticket written
# three ways, so `show` on the documented spelling missed events about it. The
# subject is the join key; a join key with synonyms is not one. Each refusal
# below is a spelling a plausible wrong implementation lets through: a check
# on the type alone, a check that the # is present but not that digits follow,
# a check on `subject` that forgets `related`.
# WHICH types are numbered is the project's POLICY, not the kit's mechanism: the
# kit names no tracker, and a consumer whose tracker writes PROJ-12 must not be
# refused. So the shipped policy file sets TRACE_NUMBERED_TYPES empty — today's
# open grammar — and only the kit's twin holds its own trace to the rule.
SP="$SCRATCH/spelling"
SPON="$SCRATCH/policy.spelling.sh"
printf "TRACE_DIR='%s'\nTRACE_NUMBERED_TYPES='ticket pr prd'\n" "$SP" >"$SPON"
OPEN="$SCRATCH/spelling-open"; OPENON=$(policy "$OPEN")
for _sp_any in 'ticket:265' 'ticket:PROJ-12' 'pr:12' 'prd:#012'; do
	expect_exit 0 "with no TRACE_NUMBERED_TYPES, $_sp_any is accepted — the grammar stays open" -- env TRACE_CONFIG="$OPENON" sh "$TRACE" emit kind=note subject="$_sp_any"
done
expect_exit 0 "and the SHIPPED policy file keeps it open — ticket:PROJ-12 is a consumer's legitimate spelling" -- env TRACE_CONFIG="$KIT/scripts/trace.config.sh" TRACE_DIR="$OPEN" sh "$TRACE" emit kind=note subject='ticket:PROJ-12'
expect_exit 2 "while the kit's own twin holds this repo to the rule" -- env TRACE_CONFIG="$KIT/scripts/trace.kit.config.sh" TRACE_DIR="$OPEN" sh "$TRACE" emit kind=note subject='ticket:265'
grep -q "^TRACE_NUMBERED_TYPES=''" "$KIT/scripts/trace.config.sh" && pass "the shipped policy file documents TRACE_NUMBERED_TYPES and carries it empty" || fail "scripts/trace.config.sh does not carry TRACE_NUMBERED_TYPES=''"
grep -q "^TRACE_NUMBERED_TYPES='ticket pr prd'" "$KIT/scripts/trace.kit.config.sh" && pass "the kit twin sets it to ticket pr prd" || fail "scripts/trace.kit.config.sh does not set TRACE_NUMBERED_TYPES='ticket pr prd'"
TRACE_NUMBERED_TYPES='ticket pr prd' TRACE_CONFIG=$OPENON sh "$TRACE" emit kind=note subject='ticket:265' 2>/dev/null &&
	pass "the environment cannot switch the rule on — it is the policy file's to say" || fail "an environment TRACE_NUMBERED_TYPES was honoured"
BADPOL="$SCRATCH/policy.badnumbered.sh"
printf "TRACE_DIR='%s'\nTRACE_NUMBERED_TYPES='ticket PR'\n" "$OPEN" >"$BADPOL"
expect_exit 2 "a TRACE_NUMBERED_TYPES word that is not a lowercase type is the policy error it is" -- env TRACE_CONFIG="$BADPOL" sh "$TRACE" emit kind=note subject='pr:#1'
expect_said "TRACE_NUMBERED_TYPES"
for _sp_bad in 'ticket:265' 'ticket:#abc' 'pr:12' 'prd:#' 'ticket:#12a' 'pr:#-1' 'ticket:#012' 'pr:#00'; do
	expect_exit 2 "emit subject='$_sp_bad' is refused" -- env TRACE_CONFIG="$SPON" sh "$TRACE" emit kind=note subject="$_sp_bad"
done
t_exec env TRACE_CONFIG="$SPON" sh "$TRACE" emit kind=note subject='ticket:265'
case $T_ERR in *"ticket:#<digits>"*) pass "and the refusal names the accepted form, ticket:#<digits>" ;; *) fail "the refusal did not name the accepted form: $T_ERR" ;; esac
t_exec env TRACE_CONFIG="$SPON" sh "$TRACE" emit kind=note subject='pr:12'
case $T_ERR in *"pr:#<digits>"*) pass "and names it per type — pr:#<digits> for a pr" ;; *) fail "the pr refusal did not name pr:#<digits>: $T_ERR" ;; esac
expect_exit 2 "related='prd:#12 ticket:34' is refused — every token is held to the rule, not only the first" -- env TRACE_CONFIG="$SPON" sh "$TRACE" emit kind=note subject='pr:#9' related='prd:#12 ticket:34'
expect_exit 2 "begin refuses the same spelling — it writes through emit" -- env TRACE_CONFIG="$SPON" TRACE_SESSION=spelling-305 sh "$TRACE" begin implement subject='ticket:265'
[ ! -e "$SP/events/$TODAY.jsonl" ] && pass "none of the refusals wrote a line" || fail "a refused spelling was written: $(cat "$SP/events/$TODAY.jsonl")"
t_exec env TRACE_CONFIG="$SPON" sh "$TRACE" emit kind=note subject='ticket:#265' related='prd:#12 pr:#34 branch:feat/x' reason=accepted
[ "$T_STATUS" = 0 ] && [ -z "$T_ERR" ] && pass "ticket:#265 with related prd:#12 pr:#34 is accepted, silently" || fail "the accepted spelling was refused (exit $T_STATUS): $T_ERR"
for _sp_open in 'worktree:anything' 'run:r1' 'branch:feat/265' 'issue:265' 'session:abc'; do
	expect_exit 0 "an open type is untouched — $_sp_open" -- env TRACE_CONFIG="$SPON" sh "$TRACE" emit kind=note subject="$_sp_open"
done
t_exec env TRACE_CONFIG="$SPON" sh "$TRACE" show 'ticket:#265'
case $T_OUT in *'"reason":"accepted"'*) pass "show ticket:#265 finds the accepted event" ;; *) fail "show did not find the accepted event: $T_OUT" ;; esac
expect_exit 2 "show refuses ticket:265 — a reader cannot ask for a spelling that cannot exist" -- env TRACE_CONFIG="$SPON" sh "$TRACE" show 'ticket:265'
expect_exit 2 "and show refuses pr:12" -- env TRACE_CONFIG="$SPON" sh "$TRACE" show 'pr:12'

# verify: history is never rewritten, so an old spelling ALREADY in the trace
# is an advisory — on stderr with file and line, never a bad line on stdout,
# never a change to the exit code. Written by hand, shaped exactly as the
# emitter wrote it before the rule existed.
VF="$SCRATCH/spelling-verify"
VFON="$SCRATCH/policy.spelling-verify.sh"
printf "TRACE_DIR='%s'\nTRACE_NUMBERED_TYPES='ticket pr prd'\n" "$VF" >"$VFON"
TRACE_CONFIG=$VFON sh "$TRACE" emit kind=note subject='ticket:#1' reason=clean
printf '{"v":1,"ts":"2026-09-23T00:00:00Z","id":"old","kind":"note","subject":"ticket:265","reason":"before the rule"}\n' >>"$VF/events/$TODAY.jsonl"
printf '{"v":1,"ts":"2026-09-23T00:00:00Z","id":"old2","kind":"note","subject":"pr:#9","related":"prd:#12 ticket:34","reason":"related before the rule"}\n' >>"$VF/events/$TODAY.jsonl"
# The decoy carries NO subject or related in its envelope, so the only place
# a reader could find one is the data map — a decoy that also had an envelope
# subject would be matched there first and prove nothing (H-1, review of PR #314).
printf '{"v":1,"ts":"2026-09-23T00:00:00Z","id":"old3","kind":"note","reason":"decoy","data":{"subject":"ticket:99","related":"pr:1"}}\n' >>"$VF/events/$TODAY.jsonl"
# A # with a non-digit after it: the awk twin must anchor both ends, as the
# shell check does (M-1, review of PR #314).
printf '{"v":1,"ts":"2026-09-23T00:00:00Z","id":"old4","kind":"note","subject":"ticket:#12a","reason":"half a number"}\n' >>"$VF/events/$TODAY.jsonl"
t_exec env TRACE_CONFIG="$VFON" sh "$TRACE" verify
[ "$T_STATUS" = 0 ] && pass "verify over an old spelling exits 0 — an advisory is not a verdict" || fail "verify exited $T_STATUS over an old spelling: $T_OUT"
[ -z "$T_OUT" ] && pass "and prints nothing on stdout — stdout is the bad-line verdict, and this line is not bad" || fail "verify printed on stdout: $T_OUT"
case $T_ERR in *"$TODAY.jsonl:2"*"ticket:265"*) pass "and names the subject's file:line on stderr" ;; *) fail "stderr did not name $TODAY.jsonl:2 and ticket:265: $T_ERR" ;; esac
case $T_ERR in *"$TODAY.jsonl:3"*"ticket:34"*) pass "and a related token's file:line too" ;; *) fail "stderr did not name $TODAY.jsonl:3 and ticket:34: $T_ERR" ;; esac
case $T_ERR in *"$TODAY.jsonl:1"*) fail "verify flagged the clean line 1: $T_ERR" ;; *) pass "and leaves the clean line alone" ;; esac
case $T_ERR in *"$TODAY.jsonl:4"*) fail "verify read a data.subject or data.related as the event's own: $T_ERR" ;; *) pass "and never reads the data map as the envelope" ;; esac
case $T_ERR in *"$TODAY.jsonl:5"*"ticket:#12a"*) pass "and a # followed by more than digits is advised on too — the awk anchors both ends" ;; *) fail "stderr did not name $TODAY.jsonl:5 and ticket:#12a: $T_ERR" ;; esac
# summary and export read through verify, but repeating every advisory on
# every call would bury their own output under history nobody can rewrite:
# ONE line with the count, and a pointer to verify, which lists each.
for _sp_cmd in summary export; do
	t_exec env TRACE_CONFIG="$VFON" sh "$TRACE" $_sp_cmd
	[ "$T_STATUS" = 0 ] && pass "$_sp_cmd over old spellings still exits 0" || fail "$_sp_cmd exited $T_STATUS: $T_ERR"
	[ "$(printf '%s\n' "$T_ERR" | grep -c 'numbered')" = 1 ] && pass "and $_sp_cmd says so in exactly one stderr line" || fail "$_sp_cmd did not print exactly one advisory line: $T_ERR"
	case $T_ERR in *"3 "*verify*) pass "which carries the count, 3, and points at verify" ;; *) fail "$_sp_cmd's advisory line lacks the count or the pointer: $T_ERR" ;; esac
	case $T_ERR in *"$TODAY.jsonl:"*) fail "$_sp_cmd repeated verify's per-line advisories: $T_ERR" ;; *) pass "and repeats none of verify's per-line advisories" ;; esac
done
t_exec env TRACE_CONFIG="$QON" sh "$TRACE" summary
case $T_ERR in *numbered*) fail "summary advised over a trace with no old spelling: $T_ERR" ;; *) pass "and summary says nothing when there is nothing to say" ;; esac
printf 'not json at all\n' >>"$VF/events/$TODAY.jsonl"
t_exec env TRACE_CONFIG="$VFON" sh "$TRACE" verify
[ "$T_STATUS" = 1 ] && [ "$(printf '%s\n' "$T_OUT" | grep -c "$TODAY.jsonl:6")" -ge 1 ] && [ "$(printf '%s\n' "$T_OUT" | grep -c "$TODAY.jsonl:2")" = 0 ] &&
	pass "a real bad line still fails verify, and the old spelling is still not among the bad lines" || fail "verify mixed the advisory into the verdict (exit $T_STATUS): $T_OUT"

# The rule is written where the vocabulary lives, in one sentence.
sed -n '/^- \*\*Subject\*\*/,/_Avoid_/p' "$KIT/docs/domain-glossary.md" | tr '\n' ' ' | grep -q 'ticket:#<digits>' &&
	pass "the glossary's Subject entry states the numbered spelling" || fail "the glossary's Subject entry does not name ticket:#<digits>"


banner "21b. A factory-id subject is the second spelling of a paired type: ticket:T-07, prd:PRD-15 (PRD-15 slice 1, #963)"
# A factory project names a ticket T-07 and never opens an issue for it, so the
# chain must be able to write ticket:T-07 — and the trace is the receiving end:
# nothing may write it until emit takes it. Which prefix a type takes is POLICY,
# TRACE_FACTORY_IDS, never code: the kit names no tracker. One spelling per
# ticket still holds — the id is canonical, 2 to 6 digits with a leading zero
# only in the two-digit form, the spelling the factory writes in an item's id:
# field — so ticket:T-7 and ticket:T-007 are refused as ticket:#012 is.
FI="$SCRATCH/factory-ids"
FION="$SCRATCH/policy.factory-ids.sh"
printf "TRACE_DIR='%s'\nTRACE_NUMBERED_TYPES='ticket pr prd'\nTRACE_FACTORY_IDS='ticket=T prd=PRD'\n" "$FI" >"$FION"
# runtime/R229: a canonical factory id of the paired prefix is accepted, as a
# subject and as a related token, beside the #<digits> spelling.
t_exec env TRACE_CONFIG="$FION" sh "$TRACE" emit kind=note subject='ticket:T-07' reason=seven
[ "$T_STATUS" = 0 ] && [ -z "$T_ERR" ] && pass "runtime/R229: emit writes subject=ticket:T-07, silently" || fail "runtime/R229: ticket:T-07 was refused (exit $T_STATUS): $T_ERR"
expect_exit 0 "runtime/R229: and subject=ticket:T-101 — three digits, no padding" -- env TRACE_CONFIG="$FION" sh "$TRACE" emit kind=note subject='ticket:T-101' reason=hundred-one
expect_exit 0 "runtime/R229: and related='prd:PRD-15 pr:#9' — each token by its own type's prefix" -- env TRACE_CONFIG="$FION" sh "$TRACE" emit kind=note subject='ticket:#12' related='prd:PRD-15 pr:#9' reason=related
expect_exit 0 "runtime/R229: and ticket:#12 still — the issue spelling stays beside the factory one" -- env TRACE_CONFIG="$FION" sh "$TRACE" emit kind=note subject='ticket:#12'
expect_exit 0 "runtime/R229: and ticket:T-123456 — six digits is the ceiling, not past it" -- env TRACE_CONFIG="$FION" sh "$TRACE" emit kind=note subject='ticket:T-123456'
[ "$(grep -c '"subject":"ticket:T-07"' "$FI/events/$TODAY.jsonl")" = 1 ] && [ "$(grep -c '"subject":"ticket:T-101"' "$FI/events/$TODAY.jsonl")" = 1 ] && [ "$(grep -c '"related":"prd:PRD-15 pr:#9"' "$FI/events/$TODAY.jsonl")" = 1 ] &&
	pass "runtime/R229: and each line is written as given" || fail "runtime/R229: the accepted factory-id lines are not in the trace: $(cat "$FI/events/$TODAY.jsonl")"
# runtime/R230: every other spelling of a paired type is refused at emit, exit 2,
# writing nothing, naming both forms. Each value is one a plausible wrong
# implementation lets through: no padding check, no upper bound, a
# case-insensitive prefix, any prefix the policy names rather than the type's own.
_fi_before=$(wc -l <"$FI/events/$TODAY.jsonl")
for _fi_bad in 'ticket:T-7' 'ticket:T-007' 'ticket:T-1234567' 'ticket:t-07' 'ticket:PRD-07' 'prd:T-07' 'ticket:T-' 'ticket:T07' 'ticket:T-07a' 'ticket:T--07'; do
	expect_exit 2 "runtime/R230: emit subject='$_fi_bad' is refused" -- env TRACE_CONFIG="$FION" sh "$TRACE" emit kind=note subject="$_fi_bad"
done
expect_exit 2 "runtime/R230: and a related token ticket:T-7 is held to the rule too" -- env TRACE_CONFIG="$FION" sh "$TRACE" emit kind=note subject='pr:#9' related='prd:PRD-15 ticket:T-7'
[ "$(wc -l <"$FI/events/$TODAY.jsonl")" = "$_fi_before" ] && pass "runtime/R230: and none of the refusals wrote a line" || fail "runtime/R230: a refused factory id was written"
t_exec env TRACE_CONFIG="$FION" sh "$TRACE" emit kind=note subject='ticket:T-7'
case $T_ERR in *'ticket:#<digits>'*'ticket:T-<digits>'*) pass "runtime/R230: the refusal names both forms, ticket:#<digits> and ticket:T-<digits>" ;; *) fail "runtime/R230: the refusal did not name both forms: $T_ERR" ;; esac
t_exec env TRACE_CONFIG="$FION" sh "$TRACE" emit kind=note subject='prd:T-07'
case $T_ERR in *'prd:#<digits>'*'prd:PRD-<digits>'*) pass "runtime/R230: and names them per type — prd:PRD-<digits> for a prd" ;; *) fail "runtime/R230: the prd refusal did not name prd:PRD-<digits>: $T_ERR" ;; esac
# A paired type's prefix belongs to it alone: pr is numbered but unpaired here.
expect_exit 2 "runtime/R230: a numbered type with no pairing keeps its one spelling — pr:T-07 is refused" -- env TRACE_CONFIG="$FION" sh "$TRACE" emit kind=note subject='pr:T-07'
# runtime/R231: a malformed policy word is the policy error it is.
for _fi_word in 'ticket=t' 'issue=T' 'ticket' 'ticket=TOOLONGXY' 'ticket=' '=T' 'ticket=T-1'; do
	_fi_pol="$SCRATCH/policy.factory-bad.sh"
	printf "TRACE_DIR='%s'\nTRACE_NUMBERED_TYPES='ticket pr prd'\nTRACE_FACTORY_IDS='%s'\n" "$SCRATCH/factory-bad" "$_fi_word" >"$_fi_pol"
	expect_exit 2 "runtime/R231: a TRACE_FACTORY_IDS word '$_fi_word' is exit 2" -- env TRACE_CONFIG="$_fi_pol" sh "$TRACE" emit kind=note subject='ticket:#1'
	case $T_ERR in *"TRACE_FACTORY_IDS word '$_fi_word'"*"$_fi_pol"*) pass "runtime/R231: and the error names the word and the policy file" ;; *) fail "runtime/R231: the error did not name '$_fi_word' and $_fi_pol: $T_ERR" ;; esac
done
[ ! -e "$SCRATCH/factory-bad/events/$TODAY.jsonl" ] && pass "runtime/R231: and no malformed policy let a line through" || fail "runtime/R231: an emit under a malformed policy wrote a line"
# runtime/R232: show matches a factory-id subject whole — never a prefix of a longer id.
# ticket:T-070 is no canonical id, so emit refuses it: the lines a prefix
# match would wrongly catch are written by hand, as an older writer might have.
TRACE_CONFIG=$FION sh "$TRACE" emit kind=note subject='pr:#40' related='ticket:T-07' reason=related-seven
printf '{"v":1,"ts":"2026-11-01T00:00:00Z","id":"t070","kind":"note","subject":"ticket:T-070","reason":"seventy"}\n' >>"$FI/events/$TODAY.jsonl"
printf '{"v":1,"ts":"2026-11-01T00:00:00Z","id":"t070r","kind":"note","subject":"pr:#41","related":"ticket:T-070","reason":"related-seventy"}\n' >>"$FI/events/$TODAY.jsonl"
t_exec env TRACE_CONFIG="$FION" sh "$TRACE" show 'ticket:T-07'
[ "$T_STATUS" = 0 ] && [ "$(printf '%s\n' "$T_OUT" | grep -c .)" = 2 ] && case $T_OUT in *'"reason":"seven"'*'"reason":"related-seven"'*) true ;; *) false ;; esac &&
	pass "runtime/R232: show ticket:T-07 prints its subject event and its related event, and nothing else" || fail "runtime/R232: show ticket:T-07 printed the wrong events (exit $T_STATUS): $T_OUT"
case $T_OUT in *seventy*) fail "runtime/R232: show ticket:T-07 matched a ticket:T-070 line: $T_OUT" ;; *) pass "runtime/R232: and none of a ticket:T-070 line, as subject or related" ;; esac
expect_exit 2 "runtime/R232: show refuses ticket:T-7 — a reader cannot ask for a spelling emit never writes" -- env TRACE_CONFIG="$FION" sh "$TRACE" show 'ticket:T-7'
# runtime/R233: verify passes a canonical factory-id line and advises on a
# hand-written non-canonical one, its verdict unchanged.
FV="$SCRATCH/factory-verify"
FVON="$SCRATCH/policy.factory-verify.sh"
printf "TRACE_DIR='%s'\nTRACE_NUMBERED_TYPES='ticket pr prd'\nTRACE_FACTORY_IDS='ticket=T prd=PRD'\n" "$FV" >"$FVON"
TRACE_CONFIG=$FVON sh "$TRACE" emit kind=note subject='ticket:T-07' related='prd:PRD-15' reason=clean
printf '{"v":1,"ts":"2026-11-01T00:00:00Z","id":"hand","kind":"note","subject":"ticket:T-7","reason":"by hand"}\n' >>"$FV/events/$TODAY.jsonl"
printf '{"v":1,"ts":"2026-11-01T00:00:00Z","id":"hand2","kind":"note","subject":"pr:#9","related":"prd:PRD-015","reason":"by hand"}\n' >>"$FV/events/$TODAY.jsonl"
t_exec env TRACE_CONFIG="$FVON" sh "$TRACE" verify
[ "$T_STATUS" = 0 ] && [ -z "$T_OUT" ] && pass "runtime/R233: verify over a non-canonical factory id exits 0 with nothing on stdout — an advisory is not a verdict" || fail "runtime/R233: verify exited $T_STATUS or printed a verdict: $T_OUT"
case $T_ERR in *"$TODAY.jsonl:1"*) fail "runtime/R233: verify advised on the canonical line 1: $T_ERR" ;; *) pass "runtime/R233: and passes the canonical ticket:T-07 and prd:PRD-15 line" ;; esac
case $T_ERR in *"$TODAY.jsonl:2"*"ticket:T-7"*'ticket:T-<digits>'*) pass "runtime/R233: and advises on ticket:T-7 by file:line, naming the factory form" ;; *) fail "runtime/R233: stderr did not name $TODAY.jsonl:2, ticket:T-7 and ticket:T-<digits>: $T_ERR" ;; esac
case $T_ERR in *"$TODAY.jsonl:3"*"prd:PRD-015"*) pass "runtime/R233: and on a related prd:PRD-015" ;; *) fail "runtime/R233: stderr did not name $TODAY.jsonl:3 and prd:PRD-015: $T_ERR" ;; esac
t_exec env TRACE_CONFIG="$FVON" sh "$TRACE" summary
case $T_ERR in *"2 numbered"*) pass "runtime/R233: and summary counts the two in its one advisory line" ;; *) fail "runtime/R233: summary did not count 2 numbered subjects: $T_ERR" ;; esac
# runtime/R234: with the key empty or unset, nothing changes.
FE="$SCRATCH/factory-empty"
FEON="$SCRATCH/policy.factory-empty.sh"
printf "TRACE_DIR='%s'\nTRACE_NUMBERED_TYPES='ticket pr prd'\nTRACE_FACTORY_IDS=''\n" "$FE" >"$FEON"
expect_exit 2 "runtime/R234: with TRACE_FACTORY_IDS empty, ticket:T-07 is refused as before" -- env TRACE_CONFIG="$FEON" sh "$TRACE" emit kind=note subject='ticket:T-07'
expect_said 'ticket:#<digits> (no leading zero)'
expect_unsaid 'ticket:T-<digits>'
expect_exit 2 "runtime/R234: and with it unset — the numbered-only policy of #305" -- env TRACE_CONFIG="$SPON" sh "$TRACE" emit kind=note subject='ticket:T-07'
expect_exit 0 "runtime/R234: with both keys empty, ticket:T-07 is accepted as before — the grammar is open" -- env TRACE_CONFIG="$OPENON" sh "$TRACE" emit kind=note subject='ticket:T-07'
TRACE_FACTORY_IDS='ticket=T' TRACE_CONFIG=$SPON sh "$TRACE" emit kind=note subject='ticket:T-07' 2>/dev/null &&
	fail "runtime/R234: an environment TRACE_FACTORY_IDS was honoured" || pass "runtime/R234: the environment cannot pair a prefix — it is the policy file's to say"
# runtime/R235: the shipped policy carries it empty with its form named; the kit's twin pairs ticket and prd.
grep -q "^TRACE_FACTORY_IDS=''" "$KIT/scripts/trace.config.sh" && sed -n '/^# TRACE_FACTORY_IDS/,/^TRACE_FACTORY_IDS=/p' "$KIT/scripts/trace.config.sh" | grep -q '<type>=<PREFIX>' &&
	pass "runtime/R235: the shipped policy carries TRACE_FACTORY_IDS empty, its comment naming <type>=<PREFIX>" || fail "runtime/R235: scripts/trace.config.sh does not carry TRACE_FACTORY_IDS='' under a comment naming <type>=<PREFIX>"
grep -q "^TRACE_FACTORY_IDS='ticket=T prd=PRD'" "$KIT/scripts/trace.kit.config.sh" && pass "runtime/R235: the kit twin sets it to ticket=T prd=PRD" || fail "runtime/R235: scripts/trace.kit.config.sh does not set TRACE_FACTORY_IDS='ticket=T prd=PRD'"
t_exec sh -c 'cd "$1" && TRACE_DIR="$2" sh scripts/trace.kit.sh emit kind=note subject=ticket:T-07' _ "$KIT" "$SCRATCH/factory-kit"
[ "$T_STATUS" = 0 ] && pass "runtime/R235: the kit wrapper's emit subject=ticket:T-07 exits 0 in this repository" || fail "runtime/R235: the kit wrapper refused ticket:T-07 (exit $T_STATUS): $T_ERR"
# runtime/R236: the release tells a consumer how to take it — the key, the
# value a factory project with numbered types sets, and that empty changes nothing.
_fi_upd=$(awk '/^\*\*Arriving from 0\.100\.0 or older/ { on = 1 } on && /^$/ { exit } on' "$KIT/UPDATING.md" | tr '\n' ' ')
case $_fi_upd in *TRACE_FACTORY_IDS*'ticket=T prd=PRD'*'changes nothing'*) pass "runtime/R236: UPDATING.md's 0.101.0 entry names TRACE_FACTORY_IDS, ticket=T prd=PRD and that an empty value changes nothing" ;; *) fail "runtime/R236: UPDATING.md has no 'Arriving from 0.100.0 or older' entry naming TRACE_FACTORY_IDS, ticket=T prd=PRD and 'changes nothing'" ;; esac
case $_fi_upd in *TRACE_NUMBERED_TYPES*factory*) pass "runtime/R236: and says it is for a project that sets TRACE_NUMBERED_TYPES and plans in the factory" ;; *) fail "runtime/R236: the entry does not tie the value to TRACE_NUMBERED_TYPES and the factory" ;; esac
# The vocabulary says it where the vocabulary lives.
sed -n '/^- \*\*Subject\*\*/,/_Avoid_/p' "$KIT/docs/domain-glossary.md" | tr '\n' ' ' | grep -q 'ticket:T-07' &&
	pass "the glossary's Subject entry names the factory-id form" || fail "the glossary's Subject entry does not name ticket:T-07"
grep -q '^- \*\*Ticket handle\*\*' "$KIT/docs/domain-glossary.md" && grep -q '^- \*\*Canonical factory id\*\*' "$KIT/docs/domain-glossary.md" &&
	pass "and the glossary gains Ticket handle and Canonical factory id" || fail "the glossary lacks a Ticket handle or a Canonical factory id entry"
grep -l 'TRACE_FACTORY_IDS' "$KIT"/docs/adr/0*.md >/dev/null 2>&1 && pass "and a decision record names TRACE_FACTORY_IDS" || fail "no decision record names TRACE_FACTORY_IDS"

banner "22. Every kind holds outcome to its own vocabulary (ticket #348)"
# The retrospective of 2026-10-01 (F8) found three review.verdict events whose
# outcome was a whole sentence: the kind set was closed and the outcome open
# per kind, so a reader counting pass, blocked and confirm missed them. This
# table is the specification — ADR-0008's, as amended for #348 — written out
# here so a script that drifted from it fails. `-` is a kind that carries no
# outcome; `*` is the one open kind, held to a single word.
OV_TABLE='
session.start fail
session.end -
session.usage ok fail
agent.stop ok fail
tool.use ok fail denied
run.start -
run.end ok stopped
spawn dispatched in-session refused
spawn.end ok fail timeout budget unreachable
prd.write published
ticket.write stamped
ticket.start read defaulted disputed resumed
tdd.cycle red green refactor
review.verdict pass blocked confirm
finding.raise raised
finding.triage accepted rejected escalated answered
finding.dismiss dismissed
pr.open opened
pr.iterate green red stopped
merge.land landed skipped stopped
merge.outcome reverted fixed qa-failed
lane.escape revert fix notified
risk.judge agreed disagreed
verify.verdict pass blocked unavailable
finding.verify confirmed disputed
hypothesis proposed confirmed refuted inconclusive
spike.verdict true false inconclusive
brief.decide presented recorded
housekeeping.finding ticket deepening brief deletion none
worktree.prune removed kept
grill.decision accepted overridden
feedback hit adjusted missed unasked
ruling keep change
gate.observe observed
gate.block blocked
gate.pass passed
gate.escape escaped
gate.ruling right wrong
commit.stamp stamped missing unknown
suite.run pass fail
evidence.crap pass over unavailable
evidence.mutation pass survived unavailable capped
note *
'
OV="$SCRATCH/outcome-vocab"; OVON=$(policy "$OV")

# The demo, first: the ticket's two lines.
t_exec env TRACE_CONFIG="$OVON" sh "$TRACE" emit kind=review.verdict subject='pr:#1' outcome='not blocking'
[ "$T_STATUS" = 2 ] && pass "review.verdict outcome='not blocking' is exit 2 — a sentence is not a verdict" || fail "a sentence in review.verdict's outcome exited $T_STATUS, not 2: $T_ERR"
case $T_ERR in *review.verdict*"'not blocking'"*"pass blocked confirm"*) pass "and the refusal names the kind, the value and the vocabulary, the checker's shape" ;; *) fail "the refusal did not name kind, value and vocabulary: $T_ERR" ;; esac
[ ! -e "$OV/events/$TODAY.jsonl" ] && pass "and wrote nothing" || fail "a refused outcome was written: $(cat "$OV/events/$TODAY.jsonl")"
t_exec env TRACE_CONFIG="$OVON" sh "$TRACE" emit kind=review.verdict subject='pr:#1' outcome=pass data.axis=1
[ "$T_STATUS" = 0 ] && grep -q '"outcome":"pass"' "$OV/events/$TODAY.jsonl" 2>/dev/null &&
	pass "outcome=pass is written" || fail "review.verdict outcome=pass was not written (exit $T_STATUS): $T_ERR"

# The table is the whole kind set: the closed kind list the script names on an
# unknown kind is exactly the table's first column, so no kind is left open.
t_exec env TRACE_CONFIG="$OVON" sh "$TRACE" emit kind=bogus
_ov_script=$(printf '%s\n' "$T_ERR" | sed -n 's/.*the vocabulary is closed: //p' | tr ' ' '\n' | sed '/^$/d' | sort)
_ov_table=$(printf '%s\n' "$OV_TABLE" | sed '/^$/d' | awk '{ print $1 }' | sort)
[ -n "$_ov_script" ] && [ "$_ov_script" = "$_ov_table" ] && pass "every kind the script knows has a row in the table, and no row names a kind it does not" ||
	fail "the kind list and the outcome table disagree: script [$(printf '%s' "$_ov_script" | tr '\n' ' ')] table [$(printf '%s' "$_ov_table" | tr '\n' ' ')]"

# Every row, both ways: each declared word writes, no outcome at all writes,
# and a word from another kind's vocabulary is refused naming the kind.
# ov_held <kind> — the data a kind's TRACE_SHAPES rows require beside an
# outcome (ticket #466: a green or red pr.iterate carries its three counts),
# so this check asks about the outcome word and nothing else.
# Read from the table's `!` rows, never copied, so a new required row moves
# this with it.
# TRACE_REQUIRED's data keys come too (#832), each with a value its own
# rule accepts; a required key with no fixture value here is a FAIL, never a
# silent pass. ov_outcome_required <kind> says whether the kind's outcome is
# required, so "no outcome writes" becomes "no outcome is refused" for it.
ov_held() {
	# A required row's fixture value fits its shape: digits, a commit sha
	# (merge.outcome's evidence, #875), or a factory ticket's id.
	sed -n "s/^TRACE_SHAPES='\(.*\)'\$/\1/p" "$TRACE" | tr ' ' '\n' | sed -n "s|^$1/[^=]*=\([a-z_]*\)!:.*|\1|p" | sort -u | while read -r _oh_s; do
		case $_oh_s in
		by_sha | reviewed) echo "data.$_oh_s=0123456789abcdef0123456789abcdef01234567" ;;
		ticket) echo data.ticket=T-1 ;;
		provider) echo data.provider=openai ;;
		*) echo "data.$_oh_s=0" ;;
		esac
	done
	for _oh_k in $(sed -n "s/^TRACE_REQUIRED='\(.*\)'\$/\1/p" "$TRACE" | tr ' ' '\n' | sed -n "s|^$1=data\.||p"); do
		case $_oh_k in
		id) echo data.id=H-1 ;;
		severity) echo data.severity=low ;;
		axis) echo data.axis=1 ;;
		where) echo data.where=scripts/a.sh:12 ;;
		item) echo data.item=A2-1 ;;
		surface) echo data.surface=other ;;
		head) echo data.head=0123456789abcdef0123456789abcdef01234567 ;;
		base) echo data.base=0123456789abcdef0123456789abcdef01234567 ;;
		by) echo data.by=operator ;;
		gate) echo data.gate=fixture-gate ;;
		cause) echo data.cause=missing ;;
		branch) echo data.branch=feat/x ;;
		blocks) echo data.blocks=20261215T000000Z-1-aaaaaaaa,20261215T000001Z-1-bbbbbbbb ;;
		event) echo data.event=20261215T000000Z-1-aaaaaaaa ;;
		*) echo "data.$_oh_k=no-fixture-value-for-a-required-key" ;;
		esac
	done
}
# ov_subject <kind> — the subject a kind requires, beside its data: a ruling
# names the PR it rules on (runtime/R140).
ov_subject() { [ "$1" != ruling ] || echo 'subject=pr:#1'; }
ov_outcome_required() { sed -n "s/^TRACE_REQUIRED='\(.*\)'\$/\1/p" "$TRACE" | tr ' ' '\n' | grep -qx "$1=outcome"; }
_ov_bad=
_ov_rows=$(printf '%s\n' "$OV_TABLE" | sed '/^$/d')
_ov_ifs=$IFS
IFS='
'
for _ov_row in $_ov_rows; do
	IFS=$_ov_ifs
	set -f
	set -- $_ov_row
	set +f
	_ov_k=$1
	shift
	# shellcheck disable=SC2046 # one data argument per line
	if ov_outcome_required "$_ov_k"; then
		env TRACE_CONFIG="$OVON" sh "$TRACE" emit --dry-run kind="$_ov_k" $(ov_subject "$_ov_k") $(ov_held "$_ov_k") >/dev/null 2>&1 && _ov_bad="$_ov_bad [$_ov_k requires an outcome, none accepted]"
	else
		env TRACE_CONFIG="$OVON" sh "$TRACE" emit --dry-run kind="$_ov_k" $(ov_subject "$_ov_k") $(ov_held "$_ov_k") >/dev/null 2>&1 || _ov_bad="$_ov_bad [$_ov_k with no outcome refused]"
	fi
	case $1 in
	-)
		env TRACE_CONFIG="$OVON" sh "$TRACE" emit --dry-run kind="$_ov_k" outcome=ok >/dev/null 2>&1 && _ov_bad="$_ov_bad [$_ov_k carries no outcome, ok accepted]"
		;;
	'*')
		env TRACE_CONFIG="$OVON" sh "$TRACE" emit --dry-run kind="$_ov_k" outcome=correction >/dev/null 2>&1 || _ov_bad="$_ov_bad [$_ov_k is open, a word refused]"
		env TRACE_CONFIG="$OVON" sh "$TRACE" emit --dry-run kind="$_ov_k" outcome='a whole sentence' >/dev/null 2>&1 && _ov_bad="$_ov_bad [$_ov_k is open to a word, a sentence accepted]"
		;;
	*)
		for _ov_w in "$@"; do
			# shellcheck disable=SC2046 # one data argument per line
			env TRACE_CONFIG="$OVON" sh "$TRACE" emit --dry-run kind="$_ov_k" outcome="$_ov_w" $(ov_subject "$_ov_k") $(ov_held "$_ov_k") >/dev/null 2>&1 || _ov_bad="$_ov_bad [$_ov_k $_ov_w refused]"
		done
		# `landed` belongs to merge.land, `opened` to pr.open — a word no other
		# row declares, so its refusal is the per-kind check and not a global one.
		_ov_foreign=landed
		[ "$_ov_k" = merge.land ] && _ov_foreign=opened
		env TRACE_CONFIG="$OVON" sh "$TRACE" emit --dry-run kind="$_ov_k" outcome="$_ov_foreign" >/dev/null 2>&1 && _ov_bad="$_ov_bad [$_ov_k accepted $_ov_foreign]"
		;;
	esac
	IFS='
'
done
IFS=$_ov_ifs
[ -z "$_ov_bad" ] && pass "every row writes its own words and no outcome, and refuses another kind's word" || fail "the script disagrees with the table:$_ov_bad"
expect_exit 2 "a kind that carries no outcome refuses one — session.end outcome=ok" -- env TRACE_CONFIG="$OVON" sh "$TRACE" emit kind=session.end outcome=ok
expect_said "session.end"
# runtime/R52 (PRD-09 slice 1): the risk rule's verdict is a kind of its own,
# agreed or disagreed, and any other word on it is refused, writing nothing.
_ov_n=$(cat "$OV"/events/*.jsonl 2>/dev/null | wc -l | tr -d ' ')
for _ov_w in agreed disagreed; do
	expect_exit 0 "runtime/R52: risk.judge outcome=$_ov_w is accepted" -- env TRACE_CONFIG="$OVON" sh "$TRACE" emit --dry-run kind=risk.judge subject='pr:#1' outcome="$_ov_w" data.head=0123456789abcdef0123456789abcdef01234567 data.switch=on
done
for _ov_w in low high 'high unlearned' agree; do
	expect_exit 2 "runtime/R52: risk.judge outcome='$_ov_w' is refused" -- env TRACE_CONFIG="$OVON" sh "$TRACE" emit kind=risk.judge subject='pr:#1' outcome="$_ov_w"
done
expect_exit 2 "runtime/R52: a risk.judge with no outcome is refused — it is no verdict a reader can count" -- env TRACE_CONFIG="$OVON" sh "$TRACE" emit kind=risk.judge subject='pr:#1'
expect_exit 2 "a risk.judge's head is a 40-hex commit sha" -- env TRACE_CONFIG="$OVON" sh "$TRACE" emit kind=risk.judge subject='pr:#1' outcome=agreed data.head=HEAD
expect_exit 2 "a risk.judge's switch is on or tripped" -- env TRACE_CONFIG="$OVON" sh "$TRACE" emit kind=risk.judge subject='pr:#1' outcome=agreed data.switch=off
[ "$(cat "$OV"/events/*.jsonl 2>/dev/null | wc -l | tr -d ' ')" = "$_ov_n" ] && pass "runtime/R52: and a refused risk.judge writes nothing" || fail "runtime/R52: a refused risk.judge was written"
# runtime/R93 (PRD-10 slice 3): the lane's handled escape is a kind of its
# own — revert, fix or notified, its subject the escaped PR — and any other
# word on it, or none, is refused, writing nothing.
_ov_n=$(cat "$OV"/events/*.jsonl 2>/dev/null | wc -l | tr -d ' ')
for _ov_w in revert fix notified; do
	expect_exit 0 "runtime/R93: lane.escape outcome=$_ov_w is accepted" -- env TRACE_CONFIG="$OVON" sh "$TRACE" emit --dry-run kind=lane.escape subject='pr:#1' related='pr:#2' outcome="$_ov_w"
done
for _ov_w in other reverted qa-failed held; do
	expect_exit 2 "runtime/R93: lane.escape outcome=$_ov_w is refused" -- env TRACE_CONFIG="$OVON" sh "$TRACE" emit kind=lane.escape subject='pr:#1' outcome="$_ov_w"
done
expect_said "lane.escape"
expect_exit 2 "runtime/R93: a lane.escape with no outcome is refused — it is no handled escape a reader can count" -- env TRACE_CONFIG="$OVON" sh "$TRACE" emit kind=lane.escape subject='pr:#1'
[ "$(cat "$OV"/events/*.jsonl 2>/dev/null | wc -l | tr -d ' ')" = "$_ov_n" ] && pass "runtime/R93: and a refused lane.escape writes nothing" || fail "runtime/R93: a refused lane.escape was written"
# runtime/R92: the lane finds its escapes across every PR, so `show` takes a
# kind with no subject — every event of that kind, and nothing else; with
# neither a subject nor a kind it is a usage error.
env TRACE_CONFIG="$OVON" sh "$TRACE" emit kind=lane.escape subject='pr:#5' related='pr:#6' outcome=revert >/dev/null 2>&1
env TRACE_CONFIG="$OVON" sh "$TRACE" emit kind=lane.escape subject='pr:#7' related='pr:#8' outcome=revert >/dev/null 2>&1
env TRACE_CONFIG="$OVON" sh "$TRACE" emit kind=note subject='pr:#5' outcome=lane >/dev/null 2>&1
t_exec env TRACE_CONFIG="$OVON" sh "$TRACE" show --kind lane.escape
[ "$T_STATUS" = 0 ] && [ "$(printf '%s\n' "$T_OUT" | grep -c .)" = 2 ] && ! printf '%s\n' "$T_OUT" | grep -qv '"kind":"lane.escape"' &&
	printf '%s\n' "$T_OUT" | grep -qF '"subject":"pr:#5"' && printf '%s\n' "$T_OUT" | grep -qF '"subject":"pr:#7"' &&
	pass "runtime/R92: show --kind with no subject prints every event of that kind, across subjects, and nothing else" ||
	fail "runtime/R92: show --kind lane.escape (exit $T_STATUS) printed: $T_OUT"
t_exec env TRACE_CONFIG="$OVON" sh "$TRACE" show --kind lane.escape --since 2000-01-01
[ "$T_STATUS" = 0 ] && [ "$(printf '%s\n' "$T_OUT" | grep -c .)" = 2 ] && pass "runtime/R92: and --since still narrows it, after --kind" || fail "runtime/R92: show --kind --since printed (exit $T_STATUS): $T_OUT"
expect_exit 2 "runtime/R92: show with neither a subject nor a kind is a usage error" -- env TRACE_CONFIG="$OVON" sh "$TRACE" show
expect_exit 2 "runtime/R92: show with only --since, no subject and no kind, is a usage error" -- env TRACE_CONFIG="$OVON" sh "$TRACE" show --since 2000-01-01
expect_exit 2 "begin refuses an outcome on run.start — it writes through emit" -- env TRACE_CONFIG="$OVON" TRACE_SESSION=ov-348 sh "$TRACE" begin implement outcome=ok
OVR=$(env TRACE_CONFIG="$OVON" TRACE_SESSION=ov-348 sh "$TRACE" begin implement)
expect_exit 2 "end refuses an undeclared run.end outcome — delivered" -- env TRACE_CONFIG="$OVON" TRACE_SESSION=ov-348 sh "$TRACE" end "$OVR" outcome=delivered
expect_said "delivered"
env TRACE_CONFIG="$OVON" TRACE_SESSION=ov-348 sh "$TRACE" end "$OVR" outcome=ok
# The skills print every vocabulary as `pass|blocked`, so the alternation
# copied whole is the likeliest typo there is — and each word in it is
# declared, so a substring test lets it through (H-1, review of PR #380).
expect_exit 2 "review.verdict outcome='pass|blocked' is refused — the alternation is not a word" -- env TRACE_CONFIG="$OVON" sh "$TRACE" emit kind=review.verdict outcome='pass|blocked'
expect_exit 2 "and run.end outcome='ok|stopped' too" -- env TRACE_CONFIG="$OVON" sh "$TRACE" emit kind=run.end 'outcome=ok|stopped'

# Every word a shipped emitter writes today is declared: each literal
# `kind=<k> … outcome=<a|b|c>` in a skill and each literal `outcome=<w>` beside
# a kind in the Claude Code adapter's hooks and the shared dispatcher. A skill
# gaining a word the record never decided fails here, before a session does.
_ov_emit_bad=
_ov_pairs=$(
	{
		cat "$KIT"/.agents/skills/*/SKILL.md "$KIT"/.agents/skills/*/*.md
		cat "$KIT"/adapters/claude-code/hooks/*.sh "$KIT"/scripts/agent-dispatch.sh
	} | tr '`' '\n' |
		sed -n -e 's/.*kind=\([a-z][a-z.]*\).* outcome=\([a-z|-]*\).*/\1 \2/p' -e 's/^sh scripts\/trace\.sh end .*outcome=\([a-z|-]*\).*/run.end \1/p' \
			-e 's/.*_dispatch_exit [0-9][0-9]* \([a-z][a-z-]*\).*/spawn.end \1/p' | sort -u
)
[ -n "$_ov_pairs" ] || _ov_emit_bad=" [no emit line was found — the reader is broken]"
# The dispatcher names spawn.end's words through _dispatch_exit, not on an
# emit line, and the scan must reach them (M-1, review of PR #380).
for _ov_w in timeout budget unreachable; do
	printf '%s\n' "$_ov_pairs" | grep -qx "spawn.end $_ov_w" || _ov_emit_bad="$_ov_emit_bad [the scan never saw the dispatcher's spawn.end $_ov_w]"
done
IFS='
'
for _ov_p in $_ov_pairs; do
	IFS=$_ov_ifs
	_ov_k=${_ov_p%% *}
	for _ov_w in $(printf '%s' "${_ov_p#* }" | tr '|' ' '); do
		# shellcheck disable=SC2046 # one data argument per line
		env TRACE_CONFIG="$OVON" sh "$TRACE" emit --dry-run kind="$_ov_k" outcome="$_ov_w" $(ov_subject "$_ov_k") $(ov_held "$_ov_k") >/dev/null 2>&1 || _ov_emit_bad="$_ov_emit_bad [$_ov_k $_ov_w]"
	done
	IFS='
'
done
IFS=$_ov_ifs
[ -z "$_ov_emit_bad" ] && pass "every outcome a skill, a hook or the dispatcher writes today is declared for its kind" || fail "an emitter writes an outcome its kind does not declare:$_ov_emit_bad"

# verify: history is never rewritten, so an undeclared outcome ALREADY written
# is an advisory — stderr, file and line, the kind and the value; never a bad
# line, never a change to the exit code. The lines are shaped as the emitter
# wrote them before the rule, from the kit's own trace.
OVV="$SCRATCH/outcome-verify"; OVVON=$(policy "$OVV")
TRACE_CONFIG=$OVVON sh "$TRACE" emit kind=review.verdict subject='pr:#1' outcome=blocked data.axis=1 reason=clean
printf '{"v":1,"ts":"2026-09-30T00:00:00Z","id":"o1","kind":"review.verdict","subject":"pr:#320","outcome":"not blocking \\u2014 fix M-1 first"}\n' >>"$OVV/events/$TODAY.jsonl"
printf '{"v":1,"ts":"2026-09-30T00:00:00Z","id":"o2","kind":"run.end","outcome":"delivered"}\n' >>"$OVV/events/$TODAY.jsonl"
printf '{"v":1,"ts":"2026-09-30T00:00:00Z","id":"o3","kind":"note","reason":"decoy","data":{"outcome":"a data key is not the outcome"}}\n' >>"$OVV/events/$TODAY.jsonl"
printf '{"v":1,"ts":"2026-09-30T00:00:00Z","id":"o4","kind":"agent.stop"}\n' >>"$OVV/events/$TODAY.jsonl"
printf '{"v":1,"ts":"2026-09-30T00:00:00Z","id":"o5","kind":"pr.iterate","outcome":"green|red|stopped"}\n' >>"$OVV/events/$TODAY.jsonl"
t_exec env TRACE_CONFIG="$OVVON" sh "$TRACE" verify
[ "$T_STATUS" = 0 ] && pass "verify over undeclared outcomes exits 0 — an advisory is not a verdict" || fail "verify exited $T_STATUS over undeclared outcomes: $T_OUT"
[ -z "$T_OUT" ] && pass "and prints nothing on stdout" || fail "verify printed on stdout: $T_OUT"
case $T_ERR in *"$TODAY.jsonl:2"*review.verdict*"not blocking"*) pass "and names the sentence's file:line, kind and value on stderr" ;; *) fail "stderr did not name $TODAY.jsonl:2, review.verdict and the sentence: $T_ERR" ;; esac
case $T_ERR in *"$TODAY.jsonl:3"*run.end*delivered*) pass "and run.end's delivered too" ;; *) fail "stderr did not name $TODAY.jsonl:3 run.end delivered: $T_ERR" ;; esac
case $T_ERR in *"$TODAY.jsonl:1"*) fail "verify flagged the clean line 1: $T_ERR" ;; *) pass "and leaves a declared outcome alone" ;; esac
case $T_ERR in *"$TODAY.jsonl:4"*) fail "verify read data.outcome as the event's own: $T_ERR" ;; *) pass "and never reads the data map as the envelope" ;; esac
case $T_ERR in *"$TODAY.jsonl:5"*) fail "verify advised on an event with no outcome: $T_ERR" ;; *) pass "and an event with no outcome is no advisory" ;; esac
case $T_ERR in *"$TODAY.jsonl:6"*"green|red|stopped"*) pass "and an alternation copied whole is advised on (H-1, review of PR #380)" ;; *) fail "verify did not advise on pr.iterate green|red|stopped: $T_ERR" ;; esac
for _ov_cmd in summary export; do
	t_exec env TRACE_CONFIG="$OVVON" sh "$TRACE" $_ov_cmd
	[ "$T_STATUS" = 0 ] && pass "$_ov_cmd over undeclared outcomes still exits 0" || fail "$_ov_cmd exited $T_STATUS: $T_ERR"
	[ "$(printf '%s\n' "$T_ERR" | grep -c 'outcome')" = 1 ] && pass "and $_ov_cmd says so in exactly one stderr line" || fail "$_ov_cmd did not print exactly one outcome advisory: $T_ERR"
	case $T_ERR in *"3 "*outcome*verify*) pass "which carries the count, 3, and points at verify" ;; *) fail "$_ov_cmd's advisory lacks the count or the pointer: $T_ERR" ;; esac
done

# The vocabulary is written where the decisions live: the record's table
# spells every row, and the glossary's Event entry names the rule. The table
# moved to ADR-0008's successor, clause 1 (#692): it reads the successor, the
# table that binds, and no longer ADR-0008's #348 amendment.
# ADR-0024 is at its amendment cap (ADR-0021), so a kind that joins later is
# recorded in a new record that amends clause 1 (ADR-0036 for merge.outcome,
# #875): the table that binds is the clause plus every such record.
_ov_amend="$(adr8_clause 1) $(grep -l '^- \*\*Supersedes / amends\*\*: amends ADR-0024 clause' "$KIT"/docs/adr/[0-9]*.md 2>/dev/null | xargs cat 2>/dev/null)"
_ov_miss=
IFS='
'
for _ov_row in $_ov_rows; do
	IFS=$_ov_ifs
	set -f
	set -- $_ov_row
	set +f
	case $_ov_amend in *"\`$1\`"*) ;; *) _ov_miss="$_ov_miss $1" ;; esac
	shift
	for _ov_w in "$@"; do
		case $_ov_w in -|'*') continue ;; esac
		case $_ov_amend in *"\`$_ov_w\`"*) ;; *) _ov_miss="$_ov_miss $_ov_w" ;; esac
	done
	IFS='
'
done
IFS=$_ov_ifs
[ -n "$_ov_amend" ] && [ -z "$_ov_miss" ] && pass "the successor's clause 1 spells every kind and every word of the table" || fail "the successor's clause 1 is missing:${_ov_miss:- the clause itself}"
sed -n '/^- \*\*Event\*\*/,/^- \*\*/p' "$KIT/docs/domain-glossary.md" | tr '\n' ' ' | grep -q 'outcome vocabulary of its own' &&
	pass "the glossary's Event entry says every kind has an outcome vocabulary of its own" || fail "the glossary's Event entry does not name the per-kind outcome vocabulary"

banner "23. The kind table holds two data keys to a shape: finding.triage's id and pr.iterate's iteration (ticket #420)"
# The retrospective of 2026-10-01 (H3) found eight finding.triage events on
# one PR carrying a commit sha beside the id inside data.id, and a pr.iterate
# with no countable iteration — the reader cannot join either. Two keys are
# held, beside the outcome words: a PRESENT key of the wrong shape is exit 2,
# naming the kind, the key and the shape, and nothing is written; a MISSING
# key is no violation — data.* stays open.
SH="$SCRATCH/shape"; SHON=$(policy "$SH")
t_exec env TRACE_CONFIG="$SHON" sh "$TRACE" emit kind=finding.triage subject='pr:#1' outcome=accepted data.source=bot data.id='PRRC_1 8f3c1a2' reason='a sha beside the id'
[ "$T_STATUS" = 2 ] && pass "finding.triage data.id='PRRC_1 8f3c1a2' is exit 2 — two tokens are not one id" || fail "a two-token data.id exited $T_STATUS, not 2: $T_ERR"
case $T_ERR in *finding.triage*data.id*"'PRRC_1 8f3c1a2'"*'[A-Za-z0-9._#-]+'*) pass "and the refusal names the kind, the key, the value and the shape" ;; *) fail "the refusal did not name kind, key, value and shape: $T_ERR" ;; esac
[ ! -e "$SH/events/$TODAY.jsonl" ] && pass "and wrote nothing" || fail "a refused data.id was written: $(cat "$SH/events/$TODAY.jsonl")"
# shape_refused <label> <key> <value shown> <emit args…> — exit 2 AND the
# shape's own refusal of data.<key> on stderr, so an exit 2 for any other
# reason is not a pass.
shape_refused() {
	_sr_label=$1 _sr_key=$2 _sr_val=$3; shift 3
	t_exec env TRACE_CONFIG="$SHON" sh "$TRACE" emit "$@"
	case $T_STATUS:$T_ERR in
	2:*"data.$_sr_key '$_sr_val' is not ["*) pass "$_sr_label" ;;
	*) fail "$_sr_label — exit $T_STATUS, not the shape's refusal: $T_ERR" ;;
	esac
}
shape_refused "finding.triage data.id='' is refused by the shape — one or more characters" id '' kind=finding.triage data.id=''
shape_refused "finding.triage data.id='kit-ci/self-host' is refused by the shape — a slash is outside it" id 'kit-ci/self-host' kind=finding.triage data.id=kit-ci/self-host
shape_refused "a refusal holds whichever order: data.id before kind" id 'a b' data.id='a b' kind=finding.triage
shape_refused "and every occurrence: a bad data.id after a good one is held" id 'a b' kind=finding.triage data.id=ok data.id='a b'
shape_refused "and a good data.id after a bad one does not cover it" id 'a b' kind=finding.triage data.id='a b' data.id=ok
t_exec env TRACE_CONFIG="$SHON" sh "$TRACE" emit kind=pr.iterate subject='pr:#1' outcome=green data.iteration=x reason=converged
[ "$T_STATUS" = 2 ] && pass "pr.iterate data.iteration=x is exit 2 — an iteration is digits" || fail "pr.iterate data.iteration=x exited $T_STATUS, not 2: $T_ERR"
case $T_ERR in *pr.iterate*data.iteration*"'x'"*'[0-9]+'*) pass "and the refusal names the kind, the key, the value and the shape" ;; *) fail "the refusal did not name kind, key, value and shape: $T_ERR" ;; esac
[ ! -e "$SH/events/$TODAY.jsonl" ] && pass "and wrote nothing" || fail "a refused data.iteration was written: $(cat "$SH/events/$TODAY.jsonl")"
shape_refused "pr.iterate data.iteration='2 of 3' is refused by the shape" iteration '2 of 3' kind=pr.iterate data.iteration='2 of 3'
# The good shapes write, and are written as given.
t_exec env TRACE_CONFIG="$SHON" sh "$TRACE" emit kind=finding.triage subject='pr:#1' outcome=rejected data.source=check data.id='PRRC_kwDO#12.3-a_b' reason='ADR-0008'
[ "$T_STATUS" = 0 ] && grep -qF '"id":"PRRC_kwDO#12.3-a_b"' "$SH/events/$TODAY.jsonl" 2>/dev/null &&
	pass "finding.triage data.id='PRRC_kwDO#12.3-a_b' is written — every character class of the shape" || fail "a good data.id was not written (exit $T_STATUS): $T_ERR"
t_exec env TRACE_CONFIG="$SHON" sh "$TRACE" emit kind=pr.iterate subject='pr:#1' outcome=green data.iteration=12 data.applied=1 data.rejected=0 data.escalated=0 reason=converged
[ "$T_STATUS" = 0 ] && grep -qF '"iteration":"12"' "$SH/events/$TODAY.jsonl" 2>/dev/null &&
	pass "pr.iterate data.iteration=12 is written" || fail "a good data.iteration was not written (exit $T_STATUS): $T_ERR"
# A missing key is not a violation: the trace stays open in data.*.
_sh_n=$(wc -l <"$SH/events/$TODAY.jsonl" | tr -d ' ')
t_exec env TRACE_CONFIG="$SHON" sh "$TRACE" emit kind=finding.triage subject='pr:#1' outcome=escalated reason='no id given'
_sh_s1=$T_STATUS
t_exec env TRACE_CONFIG="$SHON" sh "$TRACE" emit kind=pr.iterate subject='pr:#1' outcome=red data.applied=0 data.rejected=0 data.escalated=0 reason='no iteration given'
[ "$_sh_s1" = 0 ] && [ "$T_STATUS" = 0 ] && [ "$(wc -l <"$SH/events/$TODAY.jsonl" | tr -d ' ')" = $((_sh_n + 2)) ] &&
	pass "a finding.triage with no data.id and a pr.iterate with no data.iteration both write — a key no row requires is no violation when missing" ||
	fail "an emit missing a held key was refused or not written (exit $_sh_s1 and $T_STATUS): $T_ERR"
# The shape is the kind's, not the key's: another kind's data.id stays open.
# (finding.raise was this case's kind until #567 held a raise's id too.)
t_exec env TRACE_CONFIG="$SHON" sh "$TRACE" emit kind=finding.dismiss subject='pr:#1' data.id='a b'
[ "$T_STATUS" = 0 ] && grep -F '"kind":"finding.dismiss"' "$SH/events/$TODAY.jsonl" 2>/dev/null | grep -qF '"id":"a b"' &&
	pass "finding.dismiss data.id='a b' is written as given — a kind with no id row leaves data.id open" ||
	fail "finding.dismiss data.id='a b' was refused or not written (exit $T_STATUS): $T_ERR"
# The shapes live in the kind table, beside the outcome words.
grep -q "^TRACE_SHAPES='.*finding\.triage=id:.*pr\.iterate=iteration:" "$TRACE" &&
	pass "the script declares both shapes in one TRACE_SHAPES table" || fail "scripts/trace.sh has no TRACE_SHAPES line declaring finding.triage's id and pr.iterate's iteration"
# Reads ADR-0008 on purpose: the amendment's own text, kept there as history (#692).
sed -n '/Amended 2026-10-01 (#420)/,/^[0-9][0-9]*\. /p' "$(ls "$KIT"/docs/adr/0008-*.md)" | tr '\n' ' ' | grep -qF '[A-Za-z0-9._#-]+' &&
	pass "ADR-0008 records the shapes in a #420 amendment" || fail "ADR-0008 has no '*Amended 2026-10-01 (#420):*' block naming the shape"

# The prose that describes the contract says so too: the header's exit-2
# list and its open data.* line, and the glossary's Event entry.
sed -n '1,/^set /s/^# *//p' "$TRACE" | tr '\n' ' ' | grep -q 'exit 2 is .* a data value its kind.s shape refuses' &&
	pass "the script header's exit-2 list names a data value its kind's shape refuses" || fail "the script header's exit-2 list does not name the shape refusal"
sed -n '1,/^set /s/^# *//p' "$TRACE" | tr '\n' ' ' | grep -q 'keys are OPEN .* except the shapes the kind table declares' &&
	pass "and its data.* line says open, except the shapes the kind table declares" || fail "the script header still says data.* keys are OPEN with no exception for TRACE_SHAPES"
sed -n '/^- \*\*Event\*\*/,/^- \*\*/p' "$KIT/docs/domain-glossary.md" | tr '\n' ' ' | grep -q 'TRACE_SHAPES' &&
	pass "the glossary's Event entry names the held data keys (TRACE_SHAPES)" || fail "the glossary's Event entry still calls data an open map with no held key"

# ---------------------------------------------------------------------------
banner "24. A denied tool call has a word: tool.use declares denied (ticket #409)"
# ---------------------------------------------------------------------------
# The Claude Code adapter now sweeps a tool call that fired its pre-tool hook
# and never a post-tool one into `tool.use outcome=denied` at session end. The
# word is tool.use's alone — ADR-0008 clause 1, amended 2026-10-02.
OD="$SCRATCH/outcome-denied"; ODON=$(policy "$OD")
t_exec env TRACE_CONFIG="$ODON" sh "$TRACE" emit kind=tool.use subject=session:od-409 outcome=denied data.tool=Bash
[ "$T_STATUS" = 0 ] && grep -q '"kind":"tool.use".*"outcome":"denied"' "$OD/events/$TODAY.jsonl" 2>/dev/null &&
	pass "tool.use outcome=denied is exit 0 and written" || fail "tool.use outcome=denied exited $T_STATUS: $T_ERR"
for _od_k in agent.stop session.usage spawn.end; do
	expect_exit 2 "$_od_k outcome=denied is exit 2 — denied is tool.use's word alone" -- env TRACE_CONFIG="$ODON" sh "$TRACE" emit kind="$_od_k" outcome=denied
done
# Reads ADR-0008 on purpose: the amendment's own text, kept there as history (#692).
_od_adr=$(ls "$KIT"/docs/adr/0008-*.md)
sed -n '/Amended 2026-10-02 (#409)/,/^[0-9][0-9]*\. /p' "$_od_adr" | tr '\n' ' ' | grep -q '`tool.use`.*`denied`' &&
	pass "ADR-0008 carries the dated #409 amendment declaring denied on tool.use" ||
	fail "ADR-0008 has no 'Amended 2026-10-02 (#409)' clause naming \`tool.use\` and \`denied\`"

# ---------------------------------------------------------------------------
banner "25. The run stack is keyed by session as well as by toplevel (ticket #453)"
# ---------------------------------------------------------------------------
# Retro finding R1 (2026-10-01): two sessions in the root checkout shared one
# per-toplevel stack, so each read — and popped — the other's open runs. The
# stack now sits at current/<toplevel key>.<session>.runs when a session id is
# known (TRACE_SESSION, then the pointer file), and at current/<toplevel
# key>.runs, as before, when none is.
SS="$SCRATCH/sessions"; SSON=$(policy "$SS")
SSFILE="$SS/events/$TODAY.jsonl"
RA=$(env TRACE_CONFIG="$SSON" TRACE_SESSION=sess-a sh "$TRACE" begin implement subject='ticket:#453')
RB=$(env TRACE_CONFIG="$SSON" TRACE_SESSION=sess-b sh "$TRACE" begin review-pr subject='pr:#453')
[ -n "$RA" ] && [ -n "$RB" ] && [ "$RA" != "$RB" ] && pass "two sessions in one toplevel each open a run" || fail "the begins printed '$RA' and '$RB'"
case $(tail -n 1 "$SSFILE") in *'"parent"'*) fail "session B's run nested inside session A's: $(tail -n 1 "$SSFILE")" ;; *) pass "and B's run.start names no parent — A's open run is not B's to nest inside" ;; esac
env TRACE_CONFIG="$SSON" TRACE_SESSION=sess-a sh "$TRACE" emit kind=note reason='said in session A'
case $(tail -n 1 "$SSFILE") in *'"run":"'"$RA"'"'*) pass "an emit in session A carries A's run, though B opened one after it" ;; *) fail "the emit in A carried: $(tail -n 1 "$SSFILE")" ;; esac
case $(tail -n 1 "$SSFILE") in *'"parent"'*) fail "and it was given a parent from the other session: $(tail -n 1 "$SSFILE")" ;; *) pass "and no parent borrowed from B's stack" ;; esac
env TRACE_CONFIG="$SSON" TRACE_SESSION=sess-b sh "$TRACE" emit kind=note reason='said in session B'
case $(tail -n 1 "$SSFILE") in *'"run":"'"$RB"'"'*) pass "an emit in session B carries B's run" ;; *) fail "the emit in B carried: $(tail -n 1 "$SSFILE")" ;; esac
SSKEY=$(printf '%s' "$(git -C "$KIT" rev-parse --show-toplevel)" | git hash-object --stdin)
[ -f "$SS/current/$SSKEY.sess-a.runs" ] && [ -f "$SS/current/$SSKEY.sess-b.runs" ] &&
	pass "each session's stack sits at current/<toplevel key>.<session>.runs" || fail "no per-session stacks: $(ls "$SS/current" 2>&1)"
[ ! -e "$SS/current/$SSKEY.runs" ] && pass "and the per-toplevel stack is not written when a session is known" || fail "a per-toplevel stack was written: $(cat "$SS/current/$SSKEY.runs")"
t_exec env TRACE_CONFIG="$SSON" TRACE_SESSION=sess-b sh "$TRACE" end "$RB" outcome=ok reason='B closes'
[ "$T_STATUS" = 0 ] && pass "end in session B exits 0" || fail "end in B exited $T_STATUS: $T_ERR"
case $(tail -n 1 "$SSFILE") in *'"kind":"run.end"'*'"run":"'"$RB"'"'*) pass "and closes B's run, the one it opened" ;; *) fail "end in B closed: $(tail -n 1 "$SSFILE")" ;; esac
[ "$(cat "$SS/current/$SSKEY.sess-a.runs" 2>/dev/null)" = "$RA" ] && pass "and A's stack still holds A's run — end pops only its own session's stack" || fail "A's stack after B's end: '$(cat "$SS/current/$SSKEY.sess-a.runs" 2>/dev/null)'"
env TRACE_CONFIG="$SSON" TRACE_SESSION=sess-a sh "$TRACE" emit kind=note reason='A after B closed'
case $(tail -n 1 "$SSFILE") in *'"run":"'"$RA"'"'*) pass "so the next emit in A still carries A's run" ;; *) fail "A after B's end carried: $(tail -n 1 "$SSFILE")" ;; esac
# An explicit session= names the stack too: an event's run is read from the
# stack of the session the event itself names, whatever the environment says
# — how a hook told its session by a payload joins that session's run.
env TRACE_CONFIG="$SSON" TRACE_SESSION=sess-b sh "$TRACE" emit kind=note session=sess-a reason='A named on the line'
case $(tail -n 1 "$SSFILE") in *'"session":"sess-a","run":"'"$RA"'"'*) pass "an emit naming session=sess-a carries A's run, though the environment names B" ;; *) fail "the explicit session= carried: $(tail -n 1 "$SSFILE")" ;; esac
expect_exit 2 "a second end in B is exit 2 — B has nothing open, whatever A holds" -- env TRACE_CONFIG="$SSON" TRACE_SESSION=sess-b sh "$TRACE" end "$RB" outcome=ok
t_exec env TRACE_CONFIG="$SSON" TRACE_SESSION=sess-a sh "$TRACE" show "run:$RA"
case $T_OUT in *'said in session B'*) fail "show run:<A> holds B's emit: $T_OUT" ;; *'said in session A'*'A after B closed'*'A named on the line'*) pass "show run:<A> holds A's emits and none of B's" ;; *) fail "show run:<A> missed A's emits: $T_OUT" ;; esac
env TRACE_CONFIG="$SSON" TRACE_SESSION=sess-a sh "$TRACE" end "$RA" outcome=ok reason='A closes'
case $(tail -n 1 "$SSFILE") in *'"kind":"run.end"'*'"run":"'"$RA"'"'*) pass "and A's end closes A's run" ;; *) fail "end in A closed: $(tail -n 1 "$SSFILE")" ;; esac

# The pointer file answers when the environment does not, and names the same
# stack the environment would.
printf 'sess-p\n' >"$SS/current/$SSKEY"
RP=$(env TRACE_CONFIG="$SSON" sh "$TRACE" begin implement)
[ "$(cat "$SS/current/$SSKEY.sess-p.runs" 2>/dev/null)" = "$RP" ] && pass "with no TRACE_SESSION, the pointer's session keys the stack" || fail "the pointer did not key the stack: $(ls "$SS/current")"
env TRACE_CONFIG="$SSON" TRACE_SESSION=sess-p sh "$TRACE" emit kind=note reason='the same session through the environment'
case $(tail -n 1 "$SSFILE") in *'"run":"'"$RP"'"'*) pass "and the same session named in the environment reads that stack" ;; *) fail "the env-named session missed the pointer's stack: $(tail -n 1 "$SSFILE")" ;; esac
env TRACE_CONFIG="$SSON" TRACE_SESSION=sess-p sh "$TRACE" end "$RP" outcome=ok
rm -f "$SS/current/$SSKEY"

# A session with no id behaves as today: the per-toplevel stack.
RN=$(env TRACE_CONFIG="$SSON" sh "$TRACE" begin implement)
[ "$(cat "$SS/current/$SSKEY.runs" 2>/dev/null)" = "$RN" ] && pass "with no session id at all, the run is pushed on current/<toplevel key>.runs, as before" || fail "no session id, and the stack is: $(ls "$SS/current")"
env TRACE_CONFIG="$SSON" sh "$TRACE" emit kind=note reason='no session'
case $(tail -n 1 "$SSFILE") in *'"run":"'"$RN"'"'*) pass "and an emit with no session id carries that run" ;; *) fail "the no-session emit carried: $(tail -n 1 "$SSFILE")" ;; esac
env TRACE_CONFIG="$SSON" TRACE_SESSION=sess-a sh "$TRACE" emit kind=note reason='a session beside an id-less run'
case $(tail -n 1 "$SSFILE") in *'"run"'*) fail "a session with an id borrowed the id-less stack's run: $(tail -n 1 "$SSFILE")" ;; *) pass "while a session with an id does not see it" ;; esac
env TRACE_CONFIG="$SSON" TRACE_SESSION= sh "$TRACE" emit kind=note reason='no session, said explicitly'
case $(tail -n 1 "$SSFILE") in *'"run":"'"$RN"'"'*) pass "and TRACE_SESSION set to the empty string reads the per-toplevel stack too" ;; *) fail "TRACE_SESSION= carried: $(tail -n 1 "$SSFILE")" ;; esac
t_exec env TRACE_CONFIG="$SSON" sh "$TRACE" end "$RN" outcome=ok
[ "$T_STATUS" = 0 ] && case $(tail -n 1 "$SSFILE") in *'"run":"'"$RN"'"'*) true ;; *) false ;; esac &&
	pass "and end with no session id closes it" || fail "the id-less end exited $T_STATUS: $(tail -n 1 "$SSFILE")"

# A session id that is not one path segment keys nothing: the per-toplevel
# stack answers, rather than a file under a directory the id invented.
RX=$(env TRACE_CONFIG="$SSON" TRACE_SESSION='x/y' sh "$TRACE" begin implement)
[ "$(cat "$SS/current/$SSKEY.runs" 2>/dev/null)" = "$RX" ] && [ -z "$(find "$SS/current" -type d -name "$SSKEY*")" ] &&
	pass "a session id with a slash falls back to the per-toplevel stack and creates no directory" || fail "the slashed id went to: $(find "$SS/current")"
env TRACE_CONFIG="$SSON" TRACE_SESSION='x/y' sh "$TRACE" end "$RX" outcome=ok

# Review L-1 (PR #476): the two header comments this change wrote wrap like
# the rest of both files — one had run on to 135 bytes. 100 bytes leaves room
# for the multi-byte dashes the prose uses.
# Each range must find its header: a pattern that matches nothing extracts no
# lines, and no lines are never too wide (review of PR #518).
_ss_tk=$(awk '/^# trace_key — sets/,/^trace_key\(\) \{/' "$TRACE")
_ss_ro=$(awk '/^# hook_run_of </,/^# Ticket #421/' "$KIT/adapters/claude-code/hooks/hook.lib.sh")
[ -n "$_ss_tk" ] && [ -n "$_ss_ro" ] && pass "the trace_key and hook_run_of headers are both found" ||
	fail "a header range matched nothing — trace_key: ${#_ss_tk} bytes, hook_run_of: ${#_ss_ro} bytes"
_ss_wide=$(printf '%s\n%s\n' "$_ss_tk" "$_ss_ro" | awk 'length > 100')
[ -z "$_ss_wide" ] && pass "the trace_key and hook_run_of headers wrap — no comment line past 100 bytes" ||
	fail "a header comment runs on past 100 bytes: $_ss_wide"
# Reads ADR-0008 on purpose: the amendment's own text, kept there as history (#692).
_ss_adr=$(ls "$KIT"/docs/adr/0008-*.md)
sed -n '/Amended 2026-10-02 (#453)/,/^[0-9][0-9]*\. \|^## /p' "$_ss_adr" | tr '\n' ' ' | grep -q 'session' &&
	pass "ADR-0008 carries the dated #453 amendment keying the stack by session" ||
	fail "ADR-0008 has no 'Amended 2026-10-02 (#453)' block naming the session-keyed stack"

# ---------------------------------------------------------------------------
banner "26. A local finding's triage holds its source and its id; pr.iterate holds its counts (ticket #466)"
# ---------------------------------------------------------------------------
# The rest of the retrospective's H3, and its F2 of 2026-10-02: a triage of a
# finding the local review raised was written with data.source=human, or with
# data.source=local and an id off the review's INITIAL-N shape (local-M-1,
# axis2-glossary-readme), so no triage joined its raise; and a pr.iterate was
# written with no counts. The same kind table holds all of it (ADR-0008,
# amended 2026-10-02): data.source to check|bot|human|local; a local finding
# to [CHML]-[0-9]+, and that id to the local source alone; and a pr.iterate
# whose outcome is green or red to its three counts, digits. A refusal is
# exit 2 naming the kind, the key, the value and the shape, nothing written.
LS="$SCRATCH/local-shape"; LSON=$(policy "$LS")
# ls_refused <label> <stderr needle> <emit args…> — exit 2, the needle on
# stderr, and nothing written by this emit.
ls_refused() {
	_lr_label=$1 _lr_needle=$2; shift 2
	_lr_n=$(cat "$LS/events/$TODAY.jsonl" 2>/dev/null | wc -l | tr -d ' ')
	t_exec env TRACE_CONFIG="$LSON" sh "$TRACE" emit "$@"
	_lr_m=$(cat "$LS/events/$TODAY.jsonl" 2>/dev/null | wc -l | tr -d ' ')
	case $T_STATUS:$T_ERR in
	2:*"$_lr_needle"*) [ "$_lr_m" = "$_lr_n" ] && pass "$_lr_label" || fail "$_lr_label — refused, but a line was written" ;;
	*) fail "$_lr_label — exit $T_STATUS, not the refusal naming '$_lr_needle': $T_ERR" ;;
	esac
}
# ls_writes <label> <emit args…> — exit 0 and one line more.
ls_writes() {
	_lw_label=$1; shift
	_lw_n=$(cat "$LS/events/$TODAY.jsonl" 2>/dev/null | wc -l | tr -d ' ')
	t_exec env TRACE_CONFIG="$LSON" sh "$TRACE" emit "$@"
	_lw_m=$(cat "$LS/events/$TODAY.jsonl" 2>/dev/null | wc -l | tr -d ' ')
	[ "$T_STATUS" = 0 ] && [ "$_lw_m" = $((_lw_n + 1)) ] && pass "$_lw_label" ||
		fail "$_lw_label — exit $T_STATUS, $_lw_n -> $_lw_m lines: $T_ERR"
}
T='kind=finding.triage subject=pr:#1 outcome=accepted'
# shellcheck disable=SC2086 # $T is the emit's fixed head, split on purpose
{
ls_refused "finding.triage data.source=robot is refused — the source is check, bot, human or local" \
	"finding.triage: data.source 'robot' is not check|bot|human|local" $T data.source=robot data.id=PRRC_1
ls_refused "finding.triage data.source=local data.id=local-M-1 is refused — a local finding's id is [CHML]-N" \
	"finding.triage: data.id 'local-M-1' is not [CHML]-[0-9]+|A2-[0-9]+ when data.source is local" $T data.source=local data.id=local-M-1
ls_refused "…and data.id=axis2-glossary-readme on a local source too (a form the retrospective found written)" \
	"data.id 'axis2-glossary-readme' is not [CHML]-[0-9]+" $T data.source=local data.id=axis2-glossary-readme
ls_refused "…and the order does not matter: the id before the source" \
	"data.id 'local-M-1' is not [CHML]-[0-9]+" kind=finding.triage data.id=local-M-1 data.source=local
ls_refused "finding.triage data.source=human data.id=M-1 is refused — a local finding's id is the local source's alone" \
	"finding.triage: data.source 'human' is not local when data.id is [CHML]-[0-9]+|A2-[0-9]+" $T data.source=human data.id=M-1
ls_refused "…and data.source=bot data.id=H-2 likewise" \
	"data.source 'bot' is not local" $T data.source=bot data.id=H-2
ls_refused "…and data.source=check data.id=C-1, the source a C-N would most likely collide with" \
	"data.source 'check' is not local" $T data.source=check data.id=C-1
ls_refused "…and data.source=local data.id=X-1 — the letter is a severity, C, H, M or L" \
	"data.id 'X-1' is not" $T data.source=local data.id=X-1
# A row's condition holds on ANY occurrence of its key: a second
# data.source=local still binds the id, and a second id M-1 still binds the
# source (review of #487).
ls_refused "…a second data.source=local still binds the id" \
	"data.id 'local-M-1' is not" $T data.source=human data.source=local data.id=local-M-1
ls_refused "…and a second data.id=M-1 still binds the source" \
	"data.source 'human' is not local" $T data.id=PRRC_1 data.id=M-1 data.source=human
ls_writes "finding.triage data.source=local data.id=M-1 writes" $T data.source=local data.id=M-1
# A confirm-list item is triaged too, and has no INITIAL-N: its id is A2-N,
# numbered in the list's order — legal beside [CHML]-N under the local
# source, and the local source's alone (review of #487, H-1).
ls_writes "finding.triage data.source=local data.id=A2-1 writes — a confirm-list item's id" $T data.source=local data.id=A2-1
ls_refused "…and data.id=A2-x is refused — the item's number is digits" \
	"data.id 'A2-x' is not" $T data.source=local data.id=A2-x
ls_refused "…and data.id=A3-1 is refused — A2 is the confirm-list's axis, and no other" \
	"data.id 'A3-1' is not" $T data.source=local data.id=A3-1
ls_refused "…and data.source=human data.id=A2-1 is refused — that id is the local source's alone" \
	"data.source 'human' is not local" $T data.source=human data.id=A2-1
ls_writes "…and data.id=C-12" $T data.source=local data.id=C-12
ls_writes "…and data.id=L-3" $T data.source=local data.id=L-3
ls_writes "finding.triage data.source=human with a forge comment id writes" $T data.source=human data.id=PRRC_kwDO12
ls_writes "finding.triage data.source=check with a collapsed check name writes" $T data.source=check data.id=Kit-CI-self-host
ls_writes "a missing key stays legal: data.source=local with no data.id" $T data.source=local
ls_writes "…and data.id=M-1 with no data.source" $T data.id=M-1
}
grep -F '"kind":"finding.triage"' "$LS/events/$TODAY.jsonl" 2>/dev/null | grep -F '"source":"local"' | grep -qF '"id":"M-1"' &&
	pass "a local triage is written as given, source and id" || fail "the local triage M-1 is not in the trace as given"

P='kind=pr.iterate subject=pr:#1 data.iteration=1'
# shellcheck disable=SC2086
{
ls_refused "pr.iterate outcome=green without data.escalated is refused — green or red carries its three counts" \
	"pr.iterate: data.escalated is missing — required when outcome is green|red" $P outcome=green data.applied=1 data.rejected=0
# One case per required count, the other two present: deleting any one
# key's required row turns its case red (review of #487, M-6).
for _ls_k in applied rejected escalated; do
	_ls_rest=
	for _ls_o in applied rejected escalated; do [ "$_ls_o" = "$_ls_k" ] || _ls_rest="$_ls_rest data.$_ls_o=0"; done
	ls_refused "pr.iterate outcome=red without data.$_ls_k alone is refused" \
		"pr.iterate: data.$_ls_k is missing — required when outcome is green|red" $P outcome=red $_ls_rest
done
ls_refused "pr.iterate outcome=red with no counts at all is refused" \
	"pr.iterate: data.applied is missing" $P outcome=red
ls_refused "pr.iterate data.applied=two is refused — a count is digits" \
	"pr.iterate: data.applied 'two' is not [0-9]+" $P outcome=green data.applied=two data.rejected=0 data.escalated=0
ls_refused "…and an empty count" \
	"pr.iterate: data.rejected '' is not [0-9]+" $P outcome=red data.applied=0 data.rejected= data.escalated=0
ls_refused "…and a present count on a stopped iteration is held too" \
	"pr.iterate: data.applied 'x' is not [0-9]+" $P outcome=stopped data.applied=x
ls_refused "…and data.rejected=x on a stopped iteration" \
	"pr.iterate: data.rejected 'x' is not [0-9]+" $P outcome=stopped data.rejected=x
ls_refused "…and data.escalated=x on a stopped iteration" \
	"pr.iterate: data.escalated 'x' is not [0-9]+" $P outcome=stopped data.escalated=x
ls_writes "pr.iterate outcome=green with three digit counts writes" $P outcome=green data.applied=2 data.rejected=1 data.escalated=0
ls_writes "pr.iterate outcome=stopped with no counts writes — a stop records the check, not a tally" $P outcome=stopped data.check=self-host
ls_writes "pr.iterate with no outcome and no counts writes — the rule reads the outcome it is given" $P
}
# A row is an ERE with brackets: the check reads the table with globbing
# off, so a file in the caller's directory named like a row is never
# expanded into the shape (review of #487).
mkdir -p "$SCRATCH/ls-glob" && : >"$SCRATCH/ls-glob/pr.iterate=iteration:5+"
_lg_n=$(cat "$LS/events/$TODAY.jsonl" 2>/dev/null | wc -l | tr -d ' ')
t_exec env TRACE_CONFIG="$LSON" sh -c "cd '$SCRATCH/ls-glob' && sh '$TRACE' emit kind=pr.iterate subject=pr:#1 outcome=stopped data.iteration=12"
[ "$T_STATUS" = 0 ] && [ "$(wc -l <"$LS/events/$TODAY.jsonl" | tr -d ' ')" = $((_lg_n + 1)) ] &&
	pass "a file named like a row in the caller's directory does not become the shape — data.iteration=12 writes" ||
	fail "a file named pr.iterate=iteration:5+ in the cwd changed the shape (exit $T_STATUS): $T_ERR"
grep -F '"kind":"pr.iterate"' "$LS/events/$TODAY.jsonl" 2>/dev/null | grep -qF '"applied":"2","rejected":"1","escalated":"0"' &&
	pass "the counts are written as given" || fail "pr.iterate's counts are not in the trace as given"

# A shape is matched byte by byte, whatever the caller's locale: under a
# UTF-8 locale a bracket range can take a non-ASCII letter, so a full-width
# look-alike of a local id under another source wrote, and an id the #420
# class refused wrote too (review of PR #487, M-1).
_lc_utf=$(locale -a 2>/dev/null | grep -i -m1 -E '^en_[A-Z][A-Z]\.utf-?8$')
for _lc_case in "data.source=check data.id=Ｍ-1|data.id 'Ｍ-1'" "data.source=bot data.id=é|data.id 'é'"; do
	_lc_n=$(cat "$LS/events/$TODAY.jsonl" 2>/dev/null | wc -l | tr -d ' ')
	# shellcheck disable=SC2086 # the case's data args, split on purpose
	t_exec env LC_ALL="${_lc_utf:-en_US.UTF-8}" TRACE_CONFIG="$LSON" sh "$TRACE" emit $T ${_lc_case%%|*}
	_lc_m=$(cat "$LS/events/$TODAY.jsonl" 2>/dev/null | wc -l | tr -d ' ')
	case $T_STATUS:$T_ERR in
	2:*"${_lc_case#*|}"*) [ "$_lc_m" = "$_lc_n" ] && pass "${_lc_case%%|*} is refused under LC_ALL=${_lc_utf:-en_US.UTF-8} — a shape is matched in the C locale" ||
		fail "${_lc_case%%|*} — refused, but a line was written" ;;
	*) fail "${_lc_case%%|*} under LC_ALL=${_lc_utf:-en_US.UTF-8} — exit $T_STATUS, not refused: $T_ERR" ;;
	esac
done

# A row whose condition names neither the outcome nor a data key is a
# table error, refused loudly — never a row that silently stops applying
# (review of #487).
mkdir -p "$SCRATCH/ls-cond"
sed 's|pr\.iterate/outcome~green|pr.iterate/outcom~green|' "$TRACE" >"$SCRATCH/ls-cond/trace.sh"
t_exec env TRACE_CONFIG="$LSON" sh "$SCRATCH/ls-cond/trace.sh" emit kind=pr.iterate subject=pr:#1 outcome=green data.iteration=1
case $T_STATUS:$T_ERR in
2:*"unknown condition 'outcom~"*) pass "a TRACE_SHAPES row with an unknown condition (outcom~) is exit 2 naming it" ;;
*) fail "a row with an unknown condition did not die naming it (exit $T_STATUS): $T_ERR" ;;
esac
sed -n '1,/^set /s/^# *//p' "$TRACE" | tr '\n' ' ' | grep -q 'exit 2 is .* a data value its kind.s shape refuses (TRACE_SHAPES) or a data key a row requires and the line lacks' &&
	pass "the script header's exit-2 list names a required key the line lacks" ||
	fail "the script header's exit-2 list does not name a required data key the line lacks"

# The rules live in the one kind table, and the record names them.
grep -q "^TRACE_SHAPES='.*finding\.triage=source:check|bot|human|local.*finding\.triage/data\.source~local=id:\[CHML\]-\[0-9\]+.*pr\.iterate/outcome~green|red=applied!:" "$TRACE" &&
	pass "the rules are rows of the one TRACE_SHAPES table" || fail "scripts/trace.sh's TRACE_SHAPES does not declare the source vocabulary, the local id and the required counts"
# Reads ADR-0008 on purpose: the amendment's own text, kept there as history (#692).
_ls_adr=$(sed -n '/Amended 2026-10-02 (#466)/,/^[0-9][0-9]*\. /p' "$(ls "$KIT"/docs/adr/0008-*.md)" | tr '\n' ' ')
for _ls_t in '`[CHML]-[0-9]+`' '`A2-[0-9]+`' '`check` `bot` `human` `local`' '`data.applied`' '`stopped`'; do
	case $_ls_adr in *"$_ls_t"*) pass "ADR-0008's #466 amendment names $_ls_t" ;; *) fail "ADR-0008 has no '*Amended 2026-10-02 (#466):*' block naming $_ls_t" ;; esac
done
case $(adr8_clause 1) in
*'`[CHML]-[0-9]+`'*'`A2-[0-9]+`'*) pass "the successor's clause 1 folds the #466 rows in: [CHML]-[0-9]+ and A2-[0-9]+" ;;
*) fail "the successor's clause 1 does not name [CHML]-[0-9]+ and A2-[0-9]+ (the #466 rows)" ;;
esac
sed -n '/^- \*\*Event\*\*/,/^- \*\*/p' "$KIT/docs/domain-glossary.md" | tr '\n' ' ' | grep -qF '[CHML]-[0-9]+' &&
	pass "the glossary's Event entry names a local finding's id shape" || fail "the glossary's Event entry does not name the local id shape [CHML]-[0-9]+"


# ---------------------------------------------------------------------------
banner "27. stack <dir> prints the top of that checkout's run stack and the run below it (ticket #472)"
# ---------------------------------------------------------------------------
# The script owns the run stack, and the claude-code adapter's stop hook read
# it by repeating the script's reader — its path, its one-run-per-line format,
# its exists-but-unreadable rule. `stack <dir>` is that read, made public: the
# top of the stack an emit made from <dir>'s checkout would read, then the run
# below it, one per line; nothing when no run is open. The refusals are the
# reader's own, exit 2 with nothing on stdout: a stack that exists and cannot
# be read, a <dir> that is no checkout of this script's repository, a
# malformed call. It reads a stack, never an event: no chain skill calls it
# (ADR-0008 clause 7, held by trace-skills §3).
t_repo
SK_REPO=$REPO
mkdir -p "$SK_REPO/scripts"
cp "$TRACE" "$SK_REPO/scripts/trace.sh"
t_commit "$SK_REPO" "chore: carry the trace script" >/dev/null
git -C "$SK_REPO" worktree add -q "$SK_REPO/worktree/sk" -b feat/sk 2>/dev/null || fail "could not add a linked worktree"
SK_WT="$SK_REPO/worktree/sk"
SK="$SCRATCH/stack-472"; SKON=$(policy "$SK")
# sk_run [NAME=value …] <trace.sh stack args…> — the FIXTURE's own copy of the
# script asked from the fixture's ROOT checkout, the way a hook asks, with the
# leading assignments in its environment (a session, a pinned git pair).
sk_run() {
	(
		cd "$SK_REPO" || exit 2
		export TRACE_CONFIG="$SKON"
		while case ${1:-} in [A-Z]*=*) true ;; *) false ;; esac; do
			export "$1"
			shift
		done
		exec sh scripts/trace.sh stack "$@"
	)
}
# sk_ask <the same> — sk_run, its exit, stdout and stderr in T_STATUS, T_OUT
# and T_ERR.
sk_ask() { t_exec sk_run "$@"; }
sk_ask TRACE_SESSION=sk-s "$SK_WT"
[ "$T_STATUS" = 0 ] && [ -z "$T_OUT" ] && pass "a checkout with no stack at all: exit 0, nothing on stdout" ||
	fail "stack on a checkout with no stack: exit $T_STATUS, stdout '$T_OUT', stderr '$T_ERR'"
SK_OUTER=$(cd "$SK_WT" && env TRACE_CONFIG="$SKON" TRACE_SESSION=sk-s sh scripts/trace.sh begin implement 2>/dev/null)
sk_ask TRACE_SESSION=sk-s "$SK_WT"
[ "$T_STATUS" = 0 ] && [ "$T_OUT" = "$SK_OUTER" ] &&
	pass "one run open in the worktree: asked from the ROOT checkout, it prints that run, one line" ||
	fail "one open run: exit $T_STATUS, stdout '$T_OUT', want '$SK_OUTER'; stderr '$T_ERR'"
SK_INNER=$(cd "$SK_WT" && env TRACE_CONFIG="$SKON" TRACE_SESSION=sk-s sh scripts/trace.sh begin review-pr 2>/dev/null)
sk_ask TRACE_SESSION=sk-s "$SK_WT"
[ "$T_STATUS" = 0 ] && [ "$T_OUT" = "$SK_INNER
$SK_OUTER" ] && [ -z "$T_ERR" ] &&
	pass "two nested runs: the top on the first line, the run below it on the second, silent on stderr" ||
	fail "two nested runs: exit $T_STATUS, stdout '$T_OUT', want '$SK_INNER' then '$SK_OUTER'; stderr '$T_ERR'"
mkdir -p "$SK_WT/deeper/still"
sk_ask TRACE_SESSION=sk-s "$SK_WT/deeper/still"
[ "$T_STATUS" = 0 ] && [ "$(printf '%s\n' "$T_OUT" | sed -n 1p)" = "$SK_INNER" ] &&
	pass "a directory deep inside the worktree names the same checkout" ||
	fail "a deep directory: exit $T_STATUS, stdout '$T_OUT'"
mkdir -p "$SK_WT/a=b"
sk_ask TRACE_SESSION=sk-s "$SK_WT/a=b"
[ "$T_STATUS" = 0 ] && [ "$(printf '%s\n' "$T_OUT" | sed -n 1p)" = "$SK_INNER" ] &&
	pass "a directory whose name carries '=' is a directory, not a field" ||
	fail "a directory named a=b: exit $T_STATUS, stdout '$T_OUT', stderr '$T_ERR'"
sk_ask TRACE_SESSION=sk-s "$SK_REPO"
[ "$T_STATUS" = 0 ] && [ -z "$T_OUT" ] &&
	pass "the root checkout, where no run is open, answers with nothing — never the worktree's" ||
	fail "the idle root: exit $T_STATUS, stdout '$T_OUT'"
# The session: a session= on the line names the stack first, as it does for an
# emit; TRACE_SESSION set to the empty string is a caller with none, and the
# per-toplevel stack answers.
sk_ask TRACE_SESSION=someone-else "$SK_WT" session=sk-s
[ "$T_STATUS" = 0 ] && [ "$(printf '%s\n' "$T_OUT" | sed -n 1p)" = "$SK_INNER" ] &&
	pass "session=<id> on the line names the stack, whatever the environment says" ||
	fail "session= on the line: exit $T_STATUS, stdout '$T_OUT'"
SK_NOID=$(cd "$SK_WT" && env TRACE_CONFIG="$SKON" TRACE_SESSION= sh scripts/trace.sh begin retro 2>/dev/null)
sk_ask TRACE_SESSION= "$SK_WT"
[ "$T_STATUS" = 0 ] && [ "$T_OUT" = "$SK_NOID" ] &&
	pass "TRACE_SESSION set to the empty string reads the per-toplevel stack, and only it" ||
	fail "TRACE_SESSION=: exit $T_STATUS, stdout '$T_OUT', want '$SK_NOID'"
# No session on the line and none in the environment: the NAMED checkout's
# pointer file names it — the worktree's, never the root's the caller runs in.
SK_TOP=$(git -C "$SK_WT" rev-parse --show-toplevel)
SK_KEY=$(printf '%s' "$SK_TOP" | git hash-object --stdin)
SK_ROOTKEY=$(printf '%s' "$(git -C "$SK_REPO" rev-parse --show-toplevel)" | git hash-object --stdin)
printf 'sk-s\n' >"$SK/current/$SK_KEY"
printf 'someone-else\n' >"$SK/current/$SK_ROOTKEY"
(unset TRACE_SESSION && sk_ask "$SK_WT" && printf '%s\n%s\n%s\n' "$T_STATUS" "$T_OUT" "$T_ERR") >"$SCRATCH/sk-pointer.out"
[ "$(sed -n 1p "$SCRATCH/sk-pointer.out")" = 0 ] && [ "$(sed -n 2p "$SCRATCH/sk-pointer.out")" = "$SK_INNER" ] &&
	pass "with no session given, the named checkout's pointer file names the stack — not the caller's" ||
	fail "the pointer fallback: '$(cat "$SCRATCH/sk-pointer.out")', want exit 0 and '$SK_INNER' first"
rm -f "$SK/current/$SK_KEY" "$SK/current/$SK_ROOTKEY"
# A session= the script would never key on is refused, not read as none.
for _sk_bad in 'session=a b' 'session=../../x'; do
	sk_ask TRACE_SESSION= "$SK_WT" "$_sk_bad"
	[ "$T_STATUS" = 2 ] && [ -z "$T_OUT" ] &&
		pass "stack refuses '$_sk_bad' with exit 2 — never the per-toplevel stack in its place" ||
		fail "stack '$_sk_bad': exit $T_STATUS, stdout '$T_OUT'"
done
# A <dir> that reads as an option or a field is refused, as the usage says;
# ./ in front names the same directory.
mkdir -p "$SK_WT/-x" "$SK_WT/session=y"
for _sk_bad in -x session=y; do
	t_exec sk_run TRACE_SESSION=sk-s "$_sk_bad"
	[ "$T_STATUS" = 2 ] && [ -z "$T_OUT" ] &&
		pass "a <dir> written '$_sk_bad' is a usage error, exit 2" ||
		fail "stack '$_sk_bad': exit $T_STATUS, stdout '$T_OUT'"
	sk_ask TRACE_SESSION=sk-s "$SK_WT/$_sk_bad"
	[ "$T_STATUS" = 0 ] && [ "$(printf '%s\n' "$T_OUT" | sed -n 1p)" = "$SK_INNER" ] &&
		pass "and the same directory named by a path is read" ||
		fail "stack '$SK_WT/$_sk_bad': exit $T_STATUS, stdout '$T_OUT', stderr '$T_ERR'"
done
# An empty stack — the file is there, every run closed — is no run, exit 0.
(cd "$SK_WT" && env TRACE_CONFIG="$SKON" TRACE_SESSION= sh scripts/trace.sh end "$SK_NOID" outcome=ok 2>/dev/null)
sk_ask TRACE_SESSION= "$SK_WT"
SK_BYTES=$(sk_run TRACE_SESSION= "$SK_WT" 2>/dev/null | wc -c | tr -d ' ')
[ "$SK_BYTES" = 0 ] && [ -f "$SK/current/$SK_KEY.runs" ] && [ "$T_STATUS" = 0 ] && [ -z "$T_OUT" ] && [ -z "$T_ERR" ] &&
	pass "an empty stack — the file there, every run closed: exit 0, nothing on either stream" ||
	fail "an empty stack: file $(ls "$SK/current" 2>&1), exit $T_STATUS, stdout '$T_OUT', stderr '$T_ERR'"
# It reads; it never writes. The stack it answered from is byte for byte what it was.
SK_STACK="$SK/current/$SK_KEY.sk-s.runs"
SK_BEFORE=$(cat "$SK_STACK")
SK_EVENTS=$(cat "$SK/events/$TODAY.jsonl" | grep -c '')
sk_ask TRACE_SESSION=sk-s "$SK_WT"
[ "$(cat "$SK_STACK")" = "$SK_BEFORE" ] && [ "$(grep -c '' "$SK/events/$TODAY.jsonl")" = "$SK_EVENTS" ] &&
	pass "and a read writes nothing — not the stack, not an event" ||
	fail "stack changed something: stack '$(cat "$SK_STACK")', events $(grep -c '' "$SK/events/$TODAY.jsonl") (was $SK_EVENTS)"
# The refusals: exit 2, nothing on stdout, a trace-prefixed reason on stderr.
if [ "$(id -u)" != 0 ]; then
	chmod 000 "$SK_STACK"
	sk_ask TRACE_SESSION=sk-s "$SK_WT"
	chmod 600 "$SK_STACK"
	[ "$T_STATUS" = 2 ] && [ -z "$T_OUT" ] &&
		pass "a stack that exists and cannot be read is refused, exit 2, nothing on stdout" ||
		fail "an unreadable stack: exit $T_STATUS, stdout '$T_OUT'"
	case $T_ERR in *"$SK_STACK exists and cannot be read"*) pass "and stderr names the stack it could not read" ;;
	*) fail "an unreadable stack's stderr does not name it: '$T_ERR'" ;; esac
	case $T_ERR in *"awk:"* | *"cat:"* | *"sed:"*) fail "a raw tool diagnostic leaked: $T_ERR" ;; *) pass "and no tool's own error text leaks past it" ;; esac
else
	echo "  skip  running as root — chmod 000 denies no read, so the unreadable-stack case cannot be driven"
fi
SK_OTHER="$SCRATCH/other-repo-472"
git init -q "$SK_OTHER"
sk_ask TRACE_SESSION=sk-s "$SK_OTHER"
[ "$T_STATUS" = 2 ] && [ -z "$T_OUT" ] &&
	pass "a checkout of ANOTHER repository is refused, exit 2, nothing on stdout — its stack would be a stranger's" ||
	fail "another repository: exit $T_STATUS, stdout '$T_OUT'"
case $T_ERR in *"trace:"*"not a checkout of"*) pass "and stderr says it is not a checkout of this repository" ;;
*) fail "another repository's refusal does not say why: '$T_ERR'" ;; esac
sk_ask TRACE_SESSION=sk-s GIT_DIR="$SK_OTHER/.git" GIT_WORK_TREE="$SK_OTHER" "$SK_WT"
[ "$T_STATUS" = 0 ] && [ "$(printf '%s\n' "$T_OUT" | sed -n 1p)" = "$SK_INNER" ] &&
	pass "an inherited GIT_DIR/GIT_WORK_TREE pinned to another repository moves nothing" ||
	fail "with GIT_DIR pinned elsewhere: exit $T_STATUS, stdout '$T_OUT', stderr '$T_ERR'"
sk_ask TRACE_SESSION=sk-s "$SK_REPO/.git"
[ "$T_STATUS" = 2 ] && [ -z "$T_OUT" ] && case $T_ERR in *"not a checkout of"*) true ;; *) false ;; esac &&
	pass "a directory inside .git — git names no working tree — is refused, exit 2, saying so" ||
	fail "a .git directory: exit $T_STATUS, stdout '$T_OUT', stderr '$T_ERR'"
mkdir -p "$SCRATCH/nowhere-472"
sk_ask GIT_CEILING_DIRECTORIES="$SCRATCH" "$SCRATCH/nowhere-472"
[ "$T_STATUS" = 2 ] && [ -z "$T_OUT" ] && case $T_ERR in *"not a checkout of"*) true ;; *) false ;; esac &&
	pass "a directory in no checkout at all is refused, exit 2, saying so" ||
	fail "a directory in no checkout: exit $T_STATUS, stdout '$T_OUT'"
sk_ask "$SCRATCH/never-there-472"
[ "$T_STATUS" = 2 ] && [ -z "$T_OUT" ] && case $T_ERR in *"not a checkout of"*) true ;; *) false ;; esac &&
	pass "a directory that does not exist is refused, exit 2, saying so" ||
	fail "a missing directory: exit $T_STATUS, stdout '$T_OUT'"
expect_exit 2 "stack with no directory is a usage error" -- env TRACE_CONFIG="$SKON" sh "$TRACE" stack
expect_exit 2 "stack with an argument it does not take is a usage error" -- env TRACE_CONFIG="$SKON" sh "$TRACE" stack "$KIT" --since 2026-01-01
expect_exit 2 "stack with two directories is a usage error" -- env TRACE_CONFIG="$SKON" sh "$TRACE" stack "$KIT" "$KIT"
# Unconfigured is a working state here too: nothing on stdout, exit 0.
t_exec env TRACE_CONFIG="$OFF" TRACE_QUIET=1 sh "$TRACE" stack "$KIT"
[ "$T_STATUS" = 0 ] && [ -z "$T_OUT" ] && pass "unconfigured, stack prints nothing and exits 0" ||
	fail "unconfigured stack: exit $T_STATUS, stdout '$T_OUT'"
# The interface is recorded where a caller reads it: the usage, the header, the record.
t_exec sh "$TRACE"
case $T_ERR in *'trace.sh stack <dir> [session=<id>]'*) pass "the usage names stack <dir> [session=<id>]" ;; *) fail "the usage does not name 'stack <dir> [session=<id>]': $T_ERR" ;; esac
case $T_ERR in *'a <dir> beginning with - or session= is refused'*) pass "and says which <dir> it refuses" ;; *) fail "the usage does not say a <dir> beginning with - or session= is refused: $T_ERR" ;; esac
sed -n '2,20p' "$TRACE" | grep -qF 'sh scripts/trace.sh stack <dir> [session=<id>]' &&
	pass "and so does the script's header" || fail "the header's command list does not name stack <dir> [session=<id>]"
# Reads ADR-0008 on purpose: the amendment's own text, kept there as history (#692).
_sk_adr=$(sed -n '/Amended 2026-10-02 (#472)/,/^[0-9][0-9]*\. /p' "$(ls "$KIT"/docs/adr/0008-*.md)" | tr '\n' ' ')
for _sk_t in '`stack <dir> [session=<id>]`' 'exit 2' 'never an event' 'hook'; do
	case $_sk_adr in *"$_sk_t"*) pass "ADR-0008's #472 amendment names $_sk_t" ;; *) fail "ADR-0008 has no '*Amended 2026-10-02 (#472):*' block naming $_sk_t" ;; esac
done
case $(adr8_clause 5) in
*'`stack <dir> [session=<id>]`'*'exit 2'*) pass "the successor's clause 5 folds the #472 rule in: stack <dir> [session=<id>], exit 2" ;;
*) fail "the successor's clause 5 does not name \`stack <dir> [session=<id>]\` and its exit 2 (the #472 rule)" ;;
esac

# ---------------------------------------------------------------------------
banner "28. end names the run its caller began, and closes only that one (ticket #543)"
# ---------------------------------------------------------------------------
# The #529 session's `end` answered "no run is open": its /review-pr subagent
# shared the session id (an agent harness's subagent sources the session's
# environment) and the worktree, so it shared the stack — and, having skipped
# its own `begin`, its bare `end` popped the implementer's run. A bare `end`
# closes the top of the stack, whoever began it; `end <run>` closes the run it
# names and nothing else: a top that is any other run is exit 2, nothing
# written and nothing popped. Each call below is a separate `sh` process, as a
# parent and its subagent are.
OW="$SCRATCH/own-543"; OWON=$(policy "$OW")
OWFILE="$OW/events/$TODAY.jsonl"
ow() { env TRACE_CONFIG="$OWON" TRACE_SESSION=sess-543 sh "$TRACE" "$@"; }
ow_lines() { wc -l <"$OWFILE" | tr -d ' '; }
OWP=$(ow begin implement subject='ticket:#543')
OWC=$(ow begin review-pr subject='pr:#543')
[ -n "$OWP" ] && [ -n "$OWC" ] && pass "a parent and a subagent sharing one session and one checkout each open a run" ||
	fail "the begins printed '$OWP' and '$OWC'"
# The parent closing its own run while the subagent's is still open on top of it.
_ow_n=$(ow_lines)
t_exec ow end "$OWP" outcome=ok reason='the parent, too early'
[ "$T_STATUS" = 2 ] && pass "the parent's end naming its run, under the subagent's open run, is exit 2" ||
	fail "end <parent> under an open child exited $T_STATUS: $T_ERR"
case $T_ERR in *"$OWC"*) pass "and the refusal names the run that is open instead" ;; *) fail "the refusal did not name the open run $OWC: $T_ERR" ;; esac
[ "$(ow_lines)" = "$_ow_n" ] && pass "and writes no run.end" || fail "a refused end wrote: $(tail -n 1 "$OWFILE")"
# A subagent that never began — the #529 case — naming a run that is not open.
t_exec ow end 20261005T111906Z-1-deadbeef outcome=ok
[ "$T_STATUS" = 2 ] && [ "$(ow_lines)" = "$_ow_n" ] &&
	pass "an end naming a run nobody opened here is exit 2 and writes nothing" ||
	fail "end <a run never begun> exited $T_STATUS, the file grew to $(ow_lines)"
t_exec ow end "$OWC" outcome=ok reason='the subagent'
[ "$T_STATUS" = 0 ] && pass "the subagent's end naming its own run exits 0" || fail "end <child> exited $T_STATUS: $T_ERR"
case $(tail -n 1 "$OWFILE") in *'"kind":"run.end"'*'"run":"'"$OWC"'","parent":"'"$OWP"'"'*'"reason":"the subagent"'*) pass "and closes the subagent's run" ;;
*) fail "end <child> wrote: $(tail -n 1 "$OWFILE")" ;; esac
t_exec ow end "$OWP" outcome=ok reason='the parent'
[ "$T_STATUS" = 0 ] && pass "then the parent's end naming its own run exits 0" || fail "end <parent> exited $T_STATUS: $T_ERR"
case $(tail -n 1 "$OWFILE") in *'"kind":"run.end"'*'"run":"'"$OWP"'"'*'"reason":"the parent"'*) pass "and closes the parent's run — each closed by its own end" ;;
*) fail "end <parent> wrote: $(tail -n 1 "$OWFILE")" ;; esac
[ "$(grep -c '"kind":"run.end"' "$OWFILE")" = 2 ] && pass "two runs, two run.end lines" || fail "run.end lines: $(grep -c '"kind":"run.end"' "$OWFILE")"
# Nothing open: a named end is the same refusal a bare one is.
t_exec ow end "$OWP" outcome=ok
[ "$T_STATUS" = 2 ] && case $T_ERR in *begin*) true ;; *) false ;; esac &&
	pass "a named end with no run open is exit 2, saying what opens one" || fail "a named end on an empty stack exited $T_STATUS: $T_ERR"
# The run is held to the shape begin mints, and is never a field.
OWX=$(ow begin implement subject='ticket:#543')
_ow_n=$(ow_lines)
expect_exit 2 "an end naming a run that is not one token of [A-Za-z0-9._-] is exit 2" -- env TRACE_CONFIG="$OWON" TRACE_SESSION=sess-543 sh "$TRACE" end 'x/y' outcome=ok
# Review M-2 (PR #551): an empty first argument — `end "$RUN"` with RUN unset —
# is a caller who meant to name a run and lost it; read as a bare end it would
# pop the top, the very case #543 closes.
expect_exit 2 "an end handed an empty run id is exit 2, not a bare end" -- env TRACE_CONFIG="$OWON" TRACE_SESSION=sess-543 sh "$TRACE" end '' outcome=ok
expect_said "empty run id"
# Review M-3 (PR #551): an option and a field are never read as a run id.
expect_exit 2 "end -x is a usage error" -- env TRACE_CONFIG="$OWON" TRACE_SESSION=sess-543 sh "$TRACE" end -x
t_exec ow end id=1 # bare end: a field is never read as a run id
case $T_ERR in *'end <run> closes only'*) fail "end id=1 was read as a run id: $T_ERR" ;; *) pass "end id=1 is a field, never read as a run id" ;; esac
[ "$(ow_lines)" = "$_ow_n" ] &&
	pass "and none of the refused ends wrote a line or popped the run" || fail "a refused end wrote or popped: $(tail -n 1 "$OWFILE")"
[ "$(env TRACE_CONFIG="$OWON" TRACE_SESSION=sess-543 sh "$TRACE" stack "$KIT" | sed -n 1p)" = "$OWX" ] &&
	pass "the open run is still the one begin opened" || fail "the stack top moved after refused ends"
# A bare end closes nothing (#769, section 29): the run begin opened is still open.
t_exec ow end outcome=ok reason='bare' # bare end: refused since #769
[ "$T_STATUS" = 2 ] && [ "$(ow_lines)" = "$_ow_n" ] &&
	pass "a bare end is refused too, and writes nothing" || fail "the bare end exited $T_STATUS: $(tail -n 1 "$OWFILE")"
t_exec ow end "$OWX" outcome=ok reason='named'
[ "$T_STATUS" = 0 ] && case $(tail -n 1 "$OWFILE") in *'"run":"'"$OWX"'"'*'"reason":"named"'*) true ;; *) false ;; esac &&
	pass "and the run it left open closes by its id" || fail "end <run> after a refused bare end exited $T_STATUS: $(tail -n 1 "$OWFILE")"
# Unconfigured, a named end is the no-op every call is — even a malformed one.
expect_exit 0 "unconfigured, end 'x/y' is the silent no-op" -- env TRACE_CONFIG="$OFF" TRACE_QUIET=1 sh "$TRACE" end 'x/y'
# The interface is recorded where a caller reads it.
t_exec sh "$TRACE"
case $T_ERR in *'trace.sh end <run> [outcome='*) pass "the usage names end <run>, the run not optional (#769)" ;; *) fail "the usage does not name 'end <run>': $T_ERR" ;; esac
sed -n '2,20p' "$TRACE" | grep -qF 'sh scripts/trace.sh end <run> [outcome=' &&
	pass "and so does the script's header" || fail "the header's command list does not name end <run>"
# Reads ADR-0008 on purpose: the amendment's own text, kept there as history (#692).
_ow_adr=$(sed -n '/Amended 2026-10-05 (#543)/,/^[0-9][0-9]*\. \|^## /p' "$(ls "$KIT"/docs/adr/0008-*.md)" | tr '\n' ' ')
case $_ow_adr in *'`end <run>`'*'exit 2'*) pass "ADR-0008 carries the dated #543 amendment: end <run>, exit 2" ;;
*) fail "ADR-0008 has no '*Amended 2026-10-05 (#543):*' block naming \`end <run>\` and exit 2" ;; esac
# Review M-1 (PR #551): the header's amendment ledger names it too.
# Reads ADR-0008 on purpose: the amendment's own text, kept there as history (#692).
grep -m1 '^- \*\*Superseded by\*\*' "$(ls "$KIT"/docs/adr/0008-*.md)" | grep -qF 'Decided for #543' &&
	pass "ADR-0008's header ledger records the #543 amendment" || fail "ADR-0008's Superseded-by ledger stops short of #543"
case $(adr8_clause 5) in
*'`end <run>`'*'exit 2'*) pass "the successor's clause 5 folds the #543 rule in: end <run>, exit 2" ;;
*) fail "the successor's clause 5 does not name \`end <run>\` and exit 2 (the #543 rule)" ;;
esac
# ---------------------------------------------------------------------------
banner "29. A bare end refuses: exit 2, nothing written, nothing popped (tickets #560, #769)"
# ---------------------------------------------------------------------------
# #543 made `end <run>` close only the run it names; #560 deprecated the bare
# form and still let it close the top. A re-reviewer spawned inside
# /pr-iterate then ended its parent's run with a bare `end` (PR #767), so the
# deprecation was a claim: the guarantee stays opt-in while the bare form
# closes anything. Since #769 the id is mandatory — a bare `end` is a usage
# error, exit 2, that writes no event, leaves the stack as it found it, and
# names the form to use without naming the run that is open: a caller that
# never began has no run of its own, and handing it the top's id would teach
# it to close its parent's.
DP="$SCRATCH/deprecate-560"; DPON=$(policy "$DP")
DPFILE="$DP/events/$TODAY.jsonl"
dp() { env TRACE_CONFIG="$DPON" TRACE_SESSION=sess-560 sh "$TRACE" "$@"; }
dp_lines() { wc -l <"$DPFILE" | tr -d ' '; }
DPR=$(dp begin implement subject='ticket:#769')
_dp_n=$(dp_lines)
t_exec dp end outcome=ok reason='bare' # bare end: the refused form, driven on purpose
[ "$T_STATUS" = 2 ] && pass "a bare end with a run open is exit 2" || fail "the bare end exited $T_STATUS: $T_ERR"
[ "$(dp_lines)" = "$_dp_n" ] && pass "and writes no event" || fail "a refused bare end wrote: $(tail -n 1 "$DPFILE")"
[ "$(dp stack "$KIT" | sed -n 1p)" = "$DPR" ] && pass "and leaves the stack as it found it, the run begin opened on top" ||
	fail "the stack top after a refused bare end is '$(dp stack "$KIT" | sed -n 1p)', not $DPR"
[ "$(dp runs "$DPR" | grep -c .)" -ge 1 ] && pass "and the run is still registered open" || fail "a refused bare end unregistered $DPR"
[ -z "$T_OUT" ] && pass "and prints nothing on stdout" || fail "a bare end printed on stdout: $T_OUT"
case $T_ERR in *'trace:'*'end <run>'*) pass "a trace-prefixed line naming the form to use: end <run>" ;; *) fail "the refusal does not name 'end <run>': $T_ERR" ;; esac
case $T_ERR in *"$DPR"*) fail "the refusal names the open run $DPR — a caller with no run of its own would copy it: $T_ERR" ;; *) pass "and never the run that is open" ;; esac
# TRACE_QUIET silences notes, never a refusal.
t_exec env TRACE_CONFIG="$DPON" TRACE_SESSION=sess-560 TRACE_QUIET=1 sh "$TRACE" end outcome=ok # bare end: TRACE_QUIET over the refusal
[ "$T_STATUS" = 2 ] && [ -n "$T_ERR" ] && [ "$(dp_lines)" = "$_dp_n" ] &&
	pass "TRACE_QUIET=1 does not turn the refusal into a close" || fail "a quiet bare end: exit $T_STATUS, stderr '$T_ERR'"
# Not even with no field at all — the shape the #767 re-reviewer typed.
t_exec dp end # bare end: no field at all
[ "$T_STATUS" = 2 ] && [ "$(dp_lines)" = "$_dp_n" ] && pass "a bare end with no field is refused the same way" ||
	fail "a fieldless bare end: exit $T_STATUS, stderr '$T_ERR'"
# The named form still closes its run, printing nothing on either stream.
t_exec dp end "$DPR" outcome=ok reason='named'
[ "$T_STATUS" = 0 ] && [ -z "$T_OUT" ] && [ -z "$T_ERR" ] &&
	case $(tail -n 1 "$DPFILE") in *'"kind":"run.end"'*'"run":"'"$DPR"'"'*'"reason":"named"'*) true ;; *) false ;; esac &&
	pass "a named end closes its run and prints nothing on either stream" || fail "the named end: exit $T_STATUS, stdout '$T_OUT', stderr '$T_ERR'"
# Nothing open: still exit 2.
t_exec dp end outcome=ok # bare end: nothing open
[ "$T_STATUS" = 2 ] && pass "a bare end with nothing open is exit 2" || fail "a bare end on an empty stack: exit $T_STATUS, stderr '$T_ERR'"
# Unconfigured, every call is the silent no-op — a skill whose begin printed
# nothing leaves the id out, and that `end` must stay harmless.
t_exec env TRACE_CONFIG="$OFF" TRACE_QUIET=1 sh "$TRACE" end outcome=ok # bare end: unconfigured, the no-op
[ "$T_STATUS" = 0 ] && [ -z "$T_ERR" ] &&
	pass "unconfigured, a bare end is the no-op it was" || fail "an unconfigured bare end: exit $T_STATUS, stderr '$T_ERR'"
# The interface is recorded where a caller reads it.
sed -n '2,40p' "$TRACE" | sed 's/^# *//' | tr '\n' ' ' | grep -q 'bare `end`[^.]*exit 2' &&
	pass "the script's header says a bare end is exit 2" || fail "the header does not say a bare \`end\` is exit 2"
grep -F '| Record a decision, or read the trail |' "$KIT/AGENTS.md" | grep -qF 'a bare `end` refuses, exit 2' &&
	pass "and so does the manual's trace row" || fail "AGENTS.md's trace row does not say a bare \`end\` refuses, exit 2"
# Reads ADR-0008 on purpose: the amendment's own text, kept there as history (#692).
_dp_adr=$(sed -n '/Amended 2026-10-06 (#560)/,/^[0-9][0-9]*\. \|^## /p' "$(ls "$KIT"/docs/adr/0008-*.md)" | tr '\n' ' ')
for _dp_t in 'deprecat' 'mandatory' 'reopen' 'stderr'; do
	case $_dp_adr in *"$_dp_t"*) pass "ADR-0008's #560 amendment names $_dp_t" ;; *) fail "ADR-0008 has no '*Amended 2026-10-06 (#560):*' block naming $_dp_t" ;; esac
done
# Reads ADR-0008 on purpose: the amendment's own text, kept there as history (#692).
grep -m1 '^- \*\*Superseded by\*\*' "$(ls "$KIT"/docs/adr/0008-*.md)" | grep -qF 'Decided for #560' &&
	pass "ADR-0008's header ledger records the #560 amendment" || fail "ADR-0008's Superseded-by ledger stops short of #560"
case $(adr8_clause 5) in
*'bare `end` refuses'*'exit 2'*) pass "the successor's clause 5 says a bare end refuses, exit 2 (#769)" ;;
*) fail "the successor's clause 5 does not say a bare \`end\` refuses, exit 2 (the #769 rule)" ;;
esac
grep -m1 '^- \*\*Superseded by\*\*' "$ADR8_NEXT" | grep -qF 'amended 2026-10-14 for #769' &&
	pass "and its header ledger records the #769 amendment" || fail "the successor's Superseded-by ledger stops short of #769"

# No bare end is left in what the kit runs: its skills, hooks, scripts, suites,
# adapters and stamped sources. A bare end is the trace script — by path, by a
# variable, or by a suite's wrapper — followed by `end` and then a field, a
# redirect, a pipe, a separator or the end of the line, never a run id. Only
# this suite may keep one, on a line marked `# bare end:`, because driving the
# refused form is what this section and section 28's refusal case are for.
bare_ends() {
	grep -nE '(trace(\.kit)?\.sh|\$\{?TRACE(_SH)?\}?|[A-Za-z]*_trace|(^|[[:space:]])ow)["'"'"']?[[:space:]]+end([[:space:]]+([A-Za-z_][A-Za-z0-9_.]*=|[>|;&)`]|2>)|[[:space:]]*$)' "$@" /dev/null |
		grep -vE '^([^:]*/)?tests/trace\.test\.sh:[0-9]+:.*# bare end: '
}
# The scan can fail: a planted bare end is found, a named one is not.
printf '%s\n' 'sh "$TRACE" end outcome=ok' 'sh scripts/trace.sh end' 'fx_trace end >/dev/null' >"$SCRATCH/dp-bait.sh" # bare end: the scan's bait
printf '%s\n' 'sh "$TRACE" end "$RUN" outcome=ok' 'sh scripts/trace.sh end <the run id your begin printed> outcome=ok' >"$SCRATCH/dp-named.sh"
[ "$(bare_ends "$SCRATCH/dp-bait.sh" | grep -c .)" = 3 ] && pass "bait: the scan finds three planted bare ends" ||
	fail "bait: the scan found $(bare_ends "$SCRATCH/dp-bait.sh" | grep -c .) of three planted bare ends"
[ -z "$(bare_ends "$SCRATCH/dp-named.sh")" ] && pass "and passes the named form, a run id or a skill's placeholder" ||
	fail "the scan flagged a named end: $(bare_ends "$SCRATCH/dp-named.sh")"
_dp_files=$(cd "$KIT" && git ls-files -- .agents adapters .githooks scripts tests templates constitution setup bootstrap.sh SETUP.md)
_dp_hits=$(cd "$KIT" && printf '%s\n' "$_dp_files" | while IFS= read -r _f; do [ -f "$_f" ] && bare_ends "$_f"; done)
[ -n "$_dp_files" ] && [ -z "$_dp_hits" ] && pass "no bare end in the kit's skills, hooks, scripts, suites, adapters or stamped sources" ||
	fail "a bare end is left (or nothing was scanned):
$_dp_hits"

# ---------------------------------------------------------------------------
banner "30. A finding raise's id is the review's severity id, held at emit (ticket #567)"
# ---------------------------------------------------------------------------
# The retrospective of 2026-10-06 (question 3): two raises took the review's
# literal placeholder as their id — INITIAL-1, INITIAL-2 on #535, INITIAL-1 on
# #541 — so the triage that answered one, recorded as L-1, joined nothing.
# #466 held the triage side to [CHML]-[0-9]+; this holds the raise side to the
# same shape, read from where the report contract numbers its findings
# (/review-pr's C-/H-/M-/L- ids, the worker contract's "C-1, H-1, M-1, L-1",
# the broker's **[CHML]-[0-9]+** lift). A confirm-list item is never raised,
# so A2-N, legal on the triage side, is refused here. A present id is held,
# and since #832 a missing one is refused too (ADR-0034, section 41).
RI="$SCRATCH/raise-id"; RION=$(policy "$RI")
# ri_emit <emit args…> — runs the emit and sets RI_GREW to the lines it added.
ri_emit() {
	_ri_n=$(cat "$RI/events/$TODAY.jsonl" 2>/dev/null | wc -l | tr -d ' ')
	t_exec env TRACE_CONFIG="$RION" sh "$TRACE" emit "$@"
	RI_GREW=$(($(cat "$RI/events/$TODAY.jsonl" 2>/dev/null | wc -l | tr -d ' ') - _ri_n))
}
R='kind=finding.raise subject=pr:#535 outcome=raised data.severity=low data.agent=simplicity'
# shellcheck disable=SC2086 # $R is the emit's fixed head, split on purpose
{
ri_emit $R data.id=INITIAL-1
case $T_STATUS:$RI_GREW:$T_ERR in
2:0:*"finding.raise: data.id 'INITIAL-1' is not [CHML]-[0-9]+"*) pass "finding.raise data.id=INITIAL-1 is exit 2, names the kind, the value and the shape, and writes nothing" ;;
*) fail "finding.raise data.id=INITIAL-1 was not refused by shape (exit $T_STATUS, $RI_GREW line(s) written): $T_ERR" ;;
esac
for _ri_bad in INITIAL-N A2-1 X-1 h-3 H- H-3a local-H-3 'H 3' PRRC_kwDO12; do
	ri_emit $R "data.id=$_ri_bad"
	[ "$T_STATUS" = 2 ] && [ "$RI_GREW" = 0 ] && pass "…and data.id='$_ri_bad' is refused" ||
		fail "finding.raise data.id='$_ri_bad' was not refused (exit $T_STATUS, $RI_GREW line(s)): $T_ERR"
done
ri_emit $R data.id=H-1 data.id=INITIAL-2
[ "$T_STATUS" = 2 ] && [ "$RI_GREW" = 0 ] && pass "…and a second data.id is held too" ||
	fail "a second, malformed data.id on a raise was not refused (exit $T_STATUS): $T_ERR"
for _ri_ok in H-3 C-1 M-12 L-7; do
	ri_emit $R "data.id=$_ri_ok"
	[ "$T_STATUS" = 0 ] && [ "$RI_GREW" = 1 ] && pass "finding.raise data.id=$_ri_ok writes" ||
		fail "finding.raise data.id=$_ri_ok was refused or not written (exit $T_STATUS): $T_ERR"
done
ri_emit $R
[ "$T_STATUS" = 2 ] && [ "$RI_GREW" = 0 ] && pass "a raise with no data.id is refused since #832 — the id is required" ||
	fail "a raise with no data.id was written (exit $T_STATUS): $T_ERR"
}
grep -F '"kind":"finding.raise"' "$RI/events/$TODAY.jsonl" 2>/dev/null | grep -qF '"id":"H-3"' &&
	pass "and H-3 is in the trace as given" || fail "the raise H-3 is not in the trace as given"
# The shape is one the triage side accepts, read from the table, never copied:
# the two ends of the join cannot drift apart.
_ri_raise=$(sed -n "s/^TRACE_SHAPES='.*finding\.raise=id:\([^ ']*\).*/\1/p" "$TRACE")
_ri_local=$(sed -n "s/^TRACE_SHAPES='.*finding\.triage\/data\.source~local=id:\([^ ']*\).*/\1/p" "$TRACE")
# The raise shape's first alternative, a lens id, is one of the local
# triage's; its V- alternative is the verifier's, triaged as a bot's (#939).
_ri_join=no
[ -n "$_ri_raise" ] && case "|$_ri_local|" in *"|${_ri_raise%%|*}|"*) _ri_join=yes ;; esac
[ "$_ri_join" = yes ] && pass "the raise's shape ($_ri_raise) is one the local triage's ($_ri_local) accepts" ||
	fail "TRACE_SHAPES' raise id shape '$_ri_raise' is not an alternative of the local triage's '$_ri_local'"

# verify: a raise already written with a malformed id is history — an advisory
# on stderr naming file, line and value, never a bad line, never the verdict.
RIV="$SCRATCH/raise-verify"; RIVON=$(policy "$RIV")
TRACE_CONFIG=$RIVON sh "$TRACE" emit kind=finding.raise subject='pr:#1' outcome=raised data.id=H-1 data.severity=high reason=clean
printf '{"v":1,"ts":"2026-10-05T00:00:00Z","id":"r1","kind":"finding.raise","subject":"pr:#535","outcome":"raised","data":{"id":"INITIAL-1","severity":"low"}}\n' >>"$RIV/events/$TODAY.jsonl"
printf '{"v":1,"ts":"2026-10-05T00:00:00Z","id":"r2","kind":"finding.triage","subject":"pr:#535","outcome":"answered","data":{"source":"human","id":"INITIAL-1"}}\n' >>"$RIV/events/$TODAY.jsonl"
printf '{"v":1,"ts":"2026-10-05T00:00:00Z","id":"r3","kind":"finding.raise","subject":"pr:#541","outcome":"raised","data":{"severity":"low","thread_id":"x","id":"M-2"}}\n' >>"$RIV/events/$TODAY.jsonl"
printf '{"v":1,"ts":"2026-10-05T00:00:00Z","id":"r4","kind":"finding.raise","subject":"pr:#541","outcome":"raised","data":{"agent":"simplicity","id":"INITIAL-2"}}\n' >>"$RIV/events/$TODAY.jsonl"
printf '{"v":1,"ts":"2026-10-05T00:00:00Z","id":"r5","kind":"finding.raise","subject":"pr:#541","outcome":"raised"}\n' >>"$RIV/events/$TODAY.jsonl"
t_exec env TRACE_CONFIG="$RIVON" sh "$TRACE" verify
[ "$T_STATUS" = 0 ] && pass "verify over a malformed raise id exits 0 — an advisory is not a verdict" || fail "verify exited $T_STATUS over a malformed raise id: $T_OUT"
[ -z "$T_OUT" ] && pass "and prints nothing on stdout" || fail "verify printed on stdout: $T_OUT"
case $T_ERR in *"$TODAY.jsonl:2:"*finding.raise*INITIAL-1*"[CHML]-[0-9]+"*advisory*) pass "and names the raise's file:line, the value and the shape on stderr" ;; *) fail "stderr did not name $TODAY.jsonl:2, finding.raise, INITIAL-1 and the shape: $T_ERR" ;; esac
case $T_ERR in *"$TODAY.jsonl:5:"*INITIAL-2*) pass "and the second raise too, its id after another key" ;; *) fail "stderr did not name $TODAY.jsonl:5 INITIAL-2: $T_ERR" ;; esac
case $T_ERR in *"$TODAY.jsonl:1:"* | *"$TODAY.jsonl:4:"*) fail "verify advised on a raise whose id is a severity id: $T_ERR" ;; *) pass "and leaves a severity id alone, beside a key ending in id" ;; esac
case $T_ERR in *"$TODAY.jsonl:3:"*) fail "verify held another kind's data.id to the raise shape: $T_ERR" ;; *) pass "and holds no other kind's id to it" ;; esac
case $T_ERR in *"$TODAY.jsonl:6:"*"is not "*) fail "verify held a raise with no id to the shape: $T_ERR" ;; *) pass "and a raise with no id draws no shape advisory" ;; esac
case $T_ERR in *"$TODAY.jsonl:6: finding.raise data.id is missing"*) pass "…only the missing-key one, since #832" ;; *) fail "verify did not say $TODAY.jsonl:6's raise is missing its id: $T_ERR" ;; esac
# summary and export say the count once, as they do for the older advisories,
# and repeat none of verify's per-line notes (review of PR #605, M-1).
for _ri_cmd in summary export; do
	t_exec env TRACE_CONFIG="$RIVON" sh "$TRACE" $_ri_cmd
	[ "$T_STATUS" = 0 ] && pass "$_ri_cmd over malformed raise ids still exits 0" || fail "$_ri_cmd exited $T_STATUS: $T_ERR"
	[ "$(printf '%s\n' "$T_ERR" | grep -c 'raise')" = 1 ] && pass "and $_ri_cmd says so in exactly one stderr line" || fail "$_ri_cmd did not print exactly one raise advisory: $T_ERR"
	case $T_ERR in *"2 "*raise*verify*) pass "which carries the count, 2, and points at verify" ;; *) fail "$_ri_cmd's raise advisory lacks the count or the pointer: $T_ERR" ;; esac
	case $T_ERR in *"$TODAY.jsonl:"*) fail "$_ri_cmd repeated verify's per-line advisories: $T_ERR" ;; *) pass "and repeats none of verify's per-line advisories" ;; esac
done
# A table that lost the raise row is a table error, refused, never a silent
# advisory that matches nothing (review of PR #605, M-3).
RIX="$SCRATCH/raise-norow"; mkdir -p "$RIX"
sed "s/^TRACE_SHAPES='finding\.raise=id:[^ ]* /TRACE_SHAPES='/" "$TRACE" >"$RIX/trace.sh"
grep -q "^TRACE_SHAPES='.*finding\.raise=id:" "$RIX/trace.sh" && fail "the fixture still carries the raise row — the bait proves nothing" || pass "bait: a copy of the script without the raise row"
t_exec env TRACE_CONFIG="$RIVON" sh "$RIX/trace.sh" verify
case $T_STATUS:$T_ERR in 2:*"finding.raise=id"*) pass "verify on a table with no raise row is exit 2, naming the row" ;; *) fail "verify without the raise row exited $T_STATUS, not 2 naming the row: $T_ERR" ;; esac
printf 'not json at all\n' >>"$RIV/events/$TODAY.jsonl"
t_exec env TRACE_CONFIG="$RIVON" sh "$TRACE" verify
_ri_v=no
[ "$T_STATUS" = 1 ] && case $T_OUT in *"$TODAY.jsonl:2:"*) ;; *"$TODAY.jsonl:7:"*) _ri_v=yes ;; esac
[ "$_ri_v" = yes ] && pass "a real bad line still fails verify, and the old raise is not among the bad lines" ||
	fail "verify mixed the raise advisory into the verdict (exit $T_STATUS): $T_OUT"

# The decision is recorded where decisions live, and the review's own raise
# lines name the shape the script holds them to — never the placeholder.
# Reads ADR-0008 on purpose: the amendment's own text, kept there as history (#692).
sed -n '/Amended 2026-10-07 (#567)/,/^[0-9][0-9]*\. /p' "$(ls "$KIT"/docs/adr/0008-*.md)" | tr '\n' ' ' | grep -qF '[CHML]-[0-9]+' &&
	pass "ADR-0008 carries the dated #567 amendment naming the raise's shape" || fail "ADR-0008 has no '*Amended 2026-10-07 (#567):*' block naming [CHML]-[0-9]+"
adr8_holds_raise_rule "$ADR8_NEXT" && pass "the successor's clause 1 folds the #567 rule in: a raise's id is [CHML]-[0-9]+" ||
	fail "the successor's clause 1 does not hold \`finding.raise\`'s id to \`[CHML]-[0-9]+\` (the #567 rule)"
awk '/^     - `finding\.raise` `data\.id` —/ { cut = 1; next } cut && /^     - / { cut = 0 } !cut' "$ADR8_NEXT" >"$ADR8_BAIT/no-raise-rule.md"
adr8_holds_raise_rule "$ADR8_BAIT/no-raise-rule.md" &&
	fail "bait: the #567 check passed a successor with the finding.raise row deleted" ||
	pass "bait: with the finding.raise row deleted, the #567 check fails"
_ri_lines=$(grep -F 'kind=finding.raise' "$KIT/.agents/skills/review-pr/SKILL.md")
[ "$(printf '%s\n' "$_ri_lines" | grep -c .)" -ge 2 ] && ! printf '%s\n' "$_ri_lines" | grep -q 'data\.id=[^ ]*INITIAL' &&
	pass "/review-pr's raise lines never offer INITIAL-N as data.id's value" || fail "a /review-pr raise line still offers the INITIAL-N placeholder as data.id"
# The review's lenses raise lens ids, the shape's first alternative; the V-
# alternative is the verifier's, raised by the broker (#939).
[ -n "$_ri_raise" ] && printf '%s\n' "$_ri_lines" | tr '\n' ' ' | grep -qF "${_ri_raise%%|*}" &&
	pass "and its raise paragraphs state the lens shape TRACE_SHAPES declares, ${_ri_raise%%|*}" || fail "/review-pr's raise paragraphs do not state ${_ri_raise%%|*}"

# ---------------------------------------------------------------------------
banner "31. A spawn's model is one form: an id the agents policy maps, held at emit (ticket #569)"
# ---------------------------------------------------------------------------
# The retrospective of 2026-10-06 (question 5): two models were recorded five
# ways — `opus` and `claude-opus-5-5`, `sonnet`, `claude-sonnet` and
# `claude-sonnet-5-5` — because callers recorded the in-session spawn word or
# the policy id as they happened to hold it, and spend per model split one
# model into several rows. The rule needs no vendor knowledge: a present
# model on a spawn is one the shipped resolver prints, read from it with
# `agents.lib.sh --ids` — the trace reads no policy file of its own.
SM="$SCRATCH/spawn-model"; SMON=$(policy "$SM")
SMA="$SCRATCH/spawn-model.agents.sh"
cat >"$SMA" <<'EOF'
AGENT_HARNESSES='other'
AGENT_TIER_IMPLEMENTER='maker-big-2-0'
AGENT_TIER_REVIEWER='maker-wise-3-1'
AGENT_TIER_REVIEWER_FALLBACK='maker-mid-1-0 other:remote-x'
EOF
SMEMPTY="$SCRATCH/spawn-model.empty.sh"; : >"$SMEMPTY"
# sm_emit <agents policy> <emit args…> — sets SM_GREW to the lines it added.
sm_emit() {
	_sm_cfg=$1; shift
	_sm_n=$(cat "$SM/events/$TODAY.jsonl" 2>/dev/null | wc -l | tr -d ' ')
	t_exec env TRACE_CONFIG="$SMON" AGENTS_CONFIG="$_sm_cfg" sh "$TRACE" emit "$@"
	SM_GREW=$(($(cat "$SM/events/$TODAY.jsonl" 2>/dev/null | wc -l | tr -d ' ') - _sm_n))
}
SP='kind=spawn subject=pr:#1 tier=reviewer outcome=in-session'
# shellcheck disable=SC2086 # $SP is the emit's fixed head, split on purpose
{
sm_emit "$SMA" $SP model=wise
case $T_STATUS:$SM_GREW:$T_ERR in
2:0:*"spawn: model 'wise' is not"*maker-wise-3-1*) pass "a spawn word is exit 2, names the value and the ids the policy maps, and writes nothing" ;;
*) fail "spawn model=wise was not refused (exit $T_STATUS, $SM_GREW line(s)): $T_ERR" ;;
esac
for _sm_bad in maker-wise maker-wise-3-1x other:remote-x 'maker-big-2-0 maker-mid-1-0' MAKER-BIG-2-0; do
	sm_emit "$SMA" $SP "model=$_sm_bad"
	[ "$T_STATUS" = 2 ] && [ "$SM_GREW" = 0 ] && pass "…and model='$_sm_bad' is refused" ||
		fail "spawn model='$_sm_bad' was not refused (exit $T_STATUS, $SM_GREW line(s)): $T_ERR"
done
for _sm_ok in maker-big-2-0 maker-wise-3-1 maker-mid-1-0 remote-x; do
	sm_emit "$SMA" $SP "model=$_sm_ok"
	[ "$T_STATUS" = 0 ] && [ "$SM_GREW" = 1 ] && pass "spawn model=$_sm_ok writes — a mapped id, the fallback's included, a crossing's model part too" ||
		fail "spawn model=$_sm_ok was refused or not written (exit $T_STATUS): $T_ERR"
done
sm_emit "$SMA" $SP
[ "$T_STATUS" = 0 ] && [ "$SM_GREW" = 1 ] && pass "a spawn with no model writes — the inherited case" || fail "a spawn with no model was refused (exit $T_STATUS): $T_ERR"
sm_emit "$SMA" $SP model=
[ "$T_STATUS" = 0 ] && [ "$SM_GREW" = 1 ] && pass "…and so does model= empty, what an unmapped resolver hands \$model" || fail "spawn model= empty was refused (exit $T_STATUS): $T_ERR"
sm_emit "$SMA" kind=session.usage model=wise tok_in=1
[ "$T_STATUS" = 0 ] && [ "$SM_GREW" = 1 ] && pass "another kind's model is not held — a harness reports its own" || fail "session.usage model=wise was refused (exit $T_STATUS): $T_ERR"
sm_emit "$SMEMPTY" $SP model=maker-big-2-0
case $T_STATUS:$SM_GREW:$T_ERR in
2:0:*"maps no model"*) pass "an agents policy that maps nothing refuses any model — the resolver printed nothing, so the spawn inherited" ;;
*) fail "an empty agents policy let a spawn model through (exit $T_STATUS, $SM_GREW): $T_ERR" ;;
esac
sm_emit "$SCRATCH/spawn-model.missing.sh" $SP model=maker-big-2-0
[ "$T_STATUS" = 2 ] && [ "$SM_GREW" = 0 ] && pass "a named agents policy that is missing refuses the model — never a silent pass" ||
	fail "a missing agents policy let a spawn model through (exit $T_STATUS, $SM_GREW): $T_ERR"
sm_emit "$SMA" $SP model=wise --dry-run
[ "$T_STATUS" = 2 ] && pass "--dry-run is held to the same rule" || fail "--dry-run let model=wise through (exit $T_STATUS)"
}
# A copy of the script with no resolver beside it cannot judge the rule, and
# writes: a project that removed the resolver has no ids to hold a model to.
SMX="$SCRATCH/spawn-model-nolib"; mkdir -p "$SMX"; cp "$TRACE" "$SMX/trace.sh"
t_exec env TRACE_CONFIG="$SMON" AGENTS_CONFIG="$SMA" sh "$SMX/trace.sh" emit $SP model=wise
[ "$T_STATUS" = 0 ] && pass "with no resolver beside the script the rule is off, and the spawn writes" ||
	fail "a script with no resolver beside it refused the spawn (exit $T_STATUS): $T_ERR"
# The kit's own wrapper points the resolver at the kit's policy: the kit's
# implementer id writes, and a PINNED tier's spawn word is refused — the
# content domain's, since ADR-0018 and ADR-0020 map the planner, the
# mechanical tier and the reviewer to bare family words, which makes those
# words ids the policy maps (asserted below), not spawn words.
_sm_id=$(cd "$KIT" && sh scripts/agents.kit.sh implementer)
_sm_word=$(cd "$KIT" && sh scripts/agents.kit.sh --alias implementer content)
_sm_fam=$(cd "$KIT" && sh scripts/agents.kit.sh mechanical)
_sm_kit() { cd "$KIT" && env -u AGENTS_CONFIG sh scripts/trace.kit.sh emit "$@" --dry-run; }
t_exec _sm_kit $SP "model=$_sm_id"
[ "$T_STATUS" = 0 ] && pass "through the kit wrapper the kit's implementer id ($_sm_id) is accepted" || fail "the kit wrapper refused $_sm_id (exit $T_STATUS): $T_ERR"
t_exec _sm_kit $SP "model=$_sm_word"
[ "$T_STATUS" = 2 ] && pass "and its spawn word ($_sm_word) is refused" || fail "the kit wrapper let the spawn word $_sm_word through (exit $T_STATUS)"
t_exec _sm_kit $SP "model=$_sm_fam"
[ "$T_STATUS" = 0 ] && pass "and a family word a tier maps ($_sm_fam, ADR-0018) is an id, accepted" ||
	fail "the kit wrapper refused the mapped family word $_sm_fam (exit $T_STATUS): $T_ERR"

# verify: a spawn already written with a model off the rule is history — an
# advisory naming file, line and value, never a bad line, never the verdict.
SMV="$SCRATCH/spawn-verify"; SMVON=$(policy "$SMV")
TRACE_CONFIG=$SMVON AGENTS_CONFIG=$SMA sh "$TRACE" emit $SP model=maker-big-2-0 reason=clean
printf '{"v":1,"ts":"2026-10-05T00:00:00Z","id":"s1","kind":"spawn","subject":"pr:#535","tier":"reviewer","model":"opus","outcome":"in-session"}\n' >>"$SMV/events/$TODAY.jsonl"
printf '{"v":1,"ts":"2026-10-05T00:00:00Z","id":"s2","kind":"session.usage","model":"opus","tok_in":1}\n' >>"$SMV/events/$TODAY.jsonl"
printf '{"v":1,"ts":"2026-10-05T00:00:00Z","id":"s3","kind":"spawn","subject":"pr:#541","outcome":"in-session","data":{"model":"opus"}}\n' >>"$SMV/events/$TODAY.jsonl"
printf '{"v":1,"ts":"2026-10-05T00:00:00Z","id":"s4","kind":"spawn","subject":"pr:#541","model":"claude-sonnet","outcome":"in-session"}\n' >>"$SMV/events/$TODAY.jsonl"
printf '{"v":1,"ts":"2026-10-05T00:00:00Z","id":"s5","kind":"spawn","subject":"pr:#541","model":"maker-mid-1-0","outcome":"in-session"}\n' >>"$SMV/events/$TODAY.jsonl"
t_exec env TRACE_CONFIG="$SMVON" AGENTS_CONFIG="$SMA" sh "$TRACE" verify
[ "$T_STATUS" = 0 ] && pass "verify over an off-rule spawn model exits 0 — an advisory is not a verdict" || fail "verify exited $T_STATUS over an off-rule spawn model: $T_OUT"
[ -z "$T_OUT" ] && pass "and prints nothing on stdout" || fail "verify printed on stdout: $T_OUT"
case $T_ERR in *"$TODAY.jsonl:2:"*spawn*"model 'opus'"*advisory*) pass "and names the spawn's file:line and the value on stderr" ;; *) fail "stderr did not name $TODAY.jsonl:2, spawn and 'opus': $T_ERR" ;; esac
case $T_ERR in *"$TODAY.jsonl:5:"*claude-sonnet*) pass "and the second one too" ;; *) fail "stderr did not name $TODAY.jsonl:5 claude-sonnet: $T_ERR" ;; esac
case $T_ERR in *"$TODAY.jsonl:1:"* | *"$TODAY.jsonl:6:"*) fail "verify advised on a spawn whose model is a mapped id: $T_ERR" ;; *) pass "and leaves a mapped id alone" ;; esac
case $T_ERR in *"$TODAY.jsonl:3:"*) fail "verify held another kind's model to the rule: $T_ERR" ;; *) pass "and holds no other kind's model to it" ;; esac
case $T_ERR in *"$TODAY.jsonl:4:"*) fail "verify read a data key called model as the spawn's: $T_ERR" ;; *) pass "and never reads a data key called model as the envelope's" ;; esac
for _sm_cmd in summary export; do
	t_exec env TRACE_CONFIG="$SMVON" AGENTS_CONFIG="$SMA" sh "$TRACE" $_sm_cmd
	[ "$T_STATUS" = 0 ] && pass "$_sm_cmd over off-rule spawn models still exits 0" || fail "$_sm_cmd exited $T_STATUS: $T_ERR"
	[ "$(printf '%s\n' "$T_ERR" | grep -c 'spawn model')" = 1 ] && pass "and $_sm_cmd says so in exactly one stderr line" || fail "$_sm_cmd did not print exactly one spawn-model advisory: $T_ERR"
	case $T_ERR in *"2 spawn model"*verify*) pass "which carries the count, 2, and points at verify" ;; *) fail "$_sm_cmd's spawn-model advisory lacks the count or the pointer: $T_ERR" ;; esac
	case $T_ERR in *"$TODAY.jsonl:"*) fail "$_sm_cmd repeated verify's per-line advisories: $T_ERR" ;; *) pass "and repeats none of verify's per-line advisories" ;; esac
done
t_exec env TRACE_CONFIG="$SMVON" AGENTS_CONFIG="$SMA" sh "$SMX/trace.sh" verify
case $T_ERR in *"spawn"*) fail "a script with no resolver beside it advised on spawn models: $T_ERR" ;; *) pass "and with no resolver beside the script, verify says nothing of spawn models" ;; esac
# An agents policy that maps nothing advises on every spawn model, as the
# emit refuses every one (review of PR #611, M-1).
t_exec env TRACE_CONFIG="$SMVON" AGENTS_CONFIG="$SMEMPTY" sh "$TRACE" verify
[ "$T_STATUS" = 0 ] && pass "verify under an empty agents policy still exits 0" || fail "verify under an empty agents policy exited $T_STATUS"
case $T_ERR in *"$TODAY.jsonl:1:"*spawn*"$TODAY.jsonl:6:"*maker-mid-1-0*) pass "and advises on every spawn model, a once-mapped id included" ;; *) fail "verify under an empty policy did not advise on lines 1 and 6: $T_ERR" ;; esac
# A resolver that fails judges nothing, and says so once — never a silent
# skip beside an emit that refuses (review of PR #611, M-1 and L-1).
for _sm_cmd in verify summary; do
	t_exec env TRACE_CONFIG="$SMVON" AGENTS_CONFIG="$SCRATCH/spawn-model.missing.sh" sh "$TRACE" $_sm_cmd
	[ "$T_STATUS" = 0 ] && pass "$_sm_cmd with a failing resolver still exits 0" || fail "$_sm_cmd with a failing resolver exited $T_STATUS: $T_ERR"
	[ "$(printf '%s\n' "$T_ERR" | grep -c 'spawn models are not judged')" = 1 ] &&
		pass "and $_sm_cmd says once that spawn models are not judged" || fail "$_sm_cmd did not say once that spawn models are not judged: $T_ERR"
	case $T_ERR in *"spawn model '"*) fail "$_sm_cmd advised per line with no list to judge against: $T_ERR" ;; *) pass "and advises on no line" ;; esac
done
# The kit wrapper's agents-policy lookup failing is said, never a bare exit
# (review of PR #611, M-3).
SMK="$SCRATCH/spawn-model-kit"; mkdir -p "$SMK/scripts"; cp "$KIT/scripts/trace.kit.sh" "$SMK/scripts/"
t_exec sh -c 'cd "$1" && sh scripts/trace.kit.sh dir' _ "$SMK"
case $T_STATUS:$T_ERR in 2:*"trace.kit.sh: "*"agents.kit.sh --policy"*) pass "the kit wrapper with no agents policy to name is exit 2, naming the lookup" ;; *) fail "the kit wrapper's failed policy lookup was not exit 2 naming it (exit $T_STATUS): $T_ERR" ;; esac

# The decision is recorded where decisions live, and the skills that record a
# spawn say which form to pass.
# Reads ADR-0008 on purpose: the amendment's own text, kept there as history (#692).
sed -n '/Amended 2026-10-07 (#569)/,/^[0-9][0-9]*\. /p' "$(ls "$KIT"/docs/adr/0008-*.md)" | tr '\n' ' ' | grep -qF -- '--ids' &&
	pass "ADR-0008 carries the dated #569 amendment naming --ids" || fail "ADR-0008 has no '*Amended 2026-10-07 (#569):*' block naming --ids"
case $(adr8_clause 1) in
*'--ids'*'spawn word'*) pass "the successor's clause 1 folds the #569 rule in: a spawn's model is an --ids id, never the spawn word" ;;
*) fail "the successor's clause 1 does not name --ids and the spawn word (the #569 rule)" ;;
esac
for _sm_skill in implement review-pr; do
	_sm_par=$(grep -F 'kind=spawn subject=' "$KIT/.agents/skills/$_sm_skill/SKILL.md")
	printf '%s\n' "$_sm_par" | grep -qF 'never the spawn word' &&
		pass "/$_sm_skill's spawn line says to record the resolver's id, never the spawn word" ||
		fail "/$_sm_skill's spawn paragraph does not say 'never the spawn word'"
done

# ---------------------------------------------------------------------------
banner "32. An iteration's cause is an interruption's word, held at emit (ticket #628)"
# ---------------------------------------------------------------------------
# The retrospective of 2026-10-07: a conflict with a moving main and a stuck
# check-run were visible only in `reason`, a sentence no reader counts. The
# kind table holds a present `data.cause` on pr.iterate to conflict or
# pending-stuck, on any outcome — /pr-iterate writes it on a red iteration and
# on one stopped by an escalated conflict (ADR-0008, amended 2026-10-08). A
# refusal is exit 2 naming the kind, the key, the value and the shape, and
# nothing is written; a missing cause still writes.
C='kind=pr.iterate subject=pr:#1 data.iteration=1 data.applied=0 data.rejected=0 data.escalated=0'
# shellcheck disable=SC2086 # $C is the emit's fixed head, split on purpose
{
ls_refused "pr.iterate data.cause=stuck is refused — the cause is conflict or pending-stuck" \
	"pr.iterate: data.cause 'stuck' is not conflict|pending-stuck" $C outcome=red data.cause=stuck
ls_refused "pr.iterate data.cause='conflict pending-stuck' is refused — one word, not both" \
	"pr.iterate: data.cause 'conflict pending-stuck' is not conflict|pending-stuck" $C outcome=red data.cause='conflict pending-stuck'
ls_writes "a red pr.iterate with data.cause=conflict is written" $C outcome=red data.cause=conflict
ls_writes "a red pr.iterate with data.cause=pending-stuck is written" $C outcome=red data.cause=pending-stuck
ls_writes "a stopped pr.iterate with data.cause=conflict is written — an escalated conflict keeps its cause" \
	kind=pr.iterate subject=pr:#1 outcome=stopped data.iteration=1 data.cause=conflict
ls_writes "a red pr.iterate with no data.cause is written — a failing check names no cause" $C outcome=red
}
grep -q "^TRACE_SHAPES='.*pr\.iterate=cause:conflict|pending-stuck" "$TRACE" &&
	pass "the script declares the cause row in TRACE_SHAPES" || fail "scripts/trace.sh's TRACE_SHAPES has no pr.iterate=cause:conflict|pending-stuck row"
# Reads ADR-0008 on purpose: the amendment's own text, kept there as history (#692).
sed -n '/Amended 2026-10-08 (#628)/,/^[0-9][0-9]*\. /p' "$(ls "$KIT"/docs/adr/0008-*.md)" | tr '\n' ' ' | grep -qF 'stopped' &&
	pass "ADR-0008's #628 amendment says a stopped iteration may carry the cause" || fail "ADR-0008's #628 amendment does not say where the cause rides beside red"

# ---------------------------------------------------------------------------
banner "33. A review says how many lenses ran, digits, held at emit and advised on by verify (ticket #663)"
# ---------------------------------------------------------------------------
# The retrospective of 2026-10-08: 6 of 16 reviews ran without the lens
# fan-out, and nothing in the trace said so. review.verdict carries
# data.lenses, the lens agents that returned a report, beside data.roster,
# the lenses the review planned; the kind table holds a present one of each
# to digits (ADR-0008, amended 2026-10-09). Optional, so every verdict
# written before the rule still writes; verify advises on one already
# written off the shape and leaves the verdict at 0.
V='kind=review.verdict subject=pr:#1 outcome=pass data.axis=1'
# shellcheck disable=SC2086 # $V is the emit's fixed head, split on purpose
{
ls_refused "review.verdict data.lenses=six is refused — the count is digits" \
	"review.verdict: data.lenses 'six' is not [0-9]+" $V data.lenses=six data.roster=6
ls_refused "review.verdict data.roster='6 lenses' is refused — the roster is digits" \
	"review.verdict: data.roster '6 lenses' is not [0-9]+" $V data.lenses=6 data.roster='6 lenses'
ls_refused "review.verdict data.lenses=-1 is refused — a count carries no sign" \
	"review.verdict: data.lenses '-1' is not [0-9]+" $V data.lenses=-1 data.roster=6
ls_writes "a full review's verdict, data.lenses=6 data.roster=6, is written" $V data.lenses=6 data.roster=6
ls_writes "a single-context review's verdict, data.lenses=0, is written" $V data.lenses=0 data.roster=6 data.agent=single-reviewer
ls_writes "a verdict with neither count is written — a review recorded before the rule still writes" $V
}
grep -q "^TRACE_SHAPES='.*review\.verdict=lenses:\[0-9\]+ review\.verdict=roster:\[0-9\]+" "$TRACE" &&
	pass "the script declares both count rows in TRACE_SHAPES" || fail "scripts/trace.sh's TRACE_SHAPES has no review.verdict=lenses / roster rows"
RLV="$SCRATCH/lens-verify"; RLVON=$(policy "$RLV")
TRACE_CONFIG=$RLVON sh "$TRACE" emit kind=review.verdict subject='pr:#1' outcome=pass data.axis=1 data.lenses=6 data.roster=6
printf '{"v":1,"ts":"2026-10-08T00:00:00Z","id":"l1","kind":"review.verdict","subject":"pr:#649","outcome":"pass","data":{"axis":"1","lenses":"six","roster":"6"}}\n' >>"$RLV/events/$TODAY.jsonl"
printf '{"v":1,"ts":"2026-10-08T00:00:00Z","id":"l2","kind":"review.verdict","subject":"pr:#649","outcome":"pass","data":{"axis":"1","lenses":"0","roster":"all"}}\n' >>"$RLV/events/$TODAY.jsonl"
printf '{"v":1,"ts":"2026-10-08T00:00:00Z","id":"l3","kind":"note","subject":"pr:#649","data":{"lenses":"many"}}\n' >>"$RLV/events/$TODAY.jsonl"
printf '{"v":1,"ts":"2026-10-08T00:00:00Z","id":"l4","kind":"review.verdict","subject":"pr:#649","outcome":"pass","data":{"axis":"2"}}\n' >>"$RLV/events/$TODAY.jsonl"
t_exec env TRACE_CONFIG="$RLVON" sh "$TRACE" verify
[ "$T_STATUS" = 0 ] && pass "verify over a malformed lens count exits 0 — an advisory is not a verdict" || fail "verify exited $T_STATUS over a malformed lens count: $T_OUT"
case $T_ERR in *"$TODAY.jsonl:2:"*review.verdict*lenses*six*"[0-9]+"*advisory*) pass "and names the verdict's file:line, the key, the value and the shape" ;; *) fail "stderr did not name $TODAY.jsonl:2, review.verdict, lenses, six and the shape: $T_ERR" ;; esac
case $T_ERR in *"$TODAY.jsonl:3:"*roster*all*) pass "and the roster key too" ;; *) fail "stderr did not name $TODAY.jsonl:3 roster all: $T_ERR" ;; esac
case $T_ERR in *"$TODAY.jsonl:1:"* | *"$TODAY.jsonl:4:"* | *"$TODAY.jsonl:5:"*) fail "verify advised on a digit count, another kind, or a verdict with no count: $T_ERR" ;; *) pass "and leaves digits, another kind's key and a count-less verdict alone" ;; esac
for _rl_cmd in summary export; do
	t_exec env TRACE_CONFIG="$RLVON" sh "$TRACE" $_rl_cmd
	[ "$T_STATUS" = 0 ] && pass "$_rl_cmd over malformed lens counts still exits 0" || fail "$_rl_cmd exited $T_STATUS: $T_ERR"
	case $T_ERR in *"2 review.verdict lens count"*verify*) pass "and $_rl_cmd says the count, 2, once, pointing at verify" ;; *) fail "$_rl_cmd's lens-count advisory lacks the count or the pointer: $T_ERR" ;; esac
	case $T_ERR in *"$TODAY.jsonl:"*) fail "$_rl_cmd repeated verify's per-line advisories: $T_ERR" ;; *) pass "and repeats none of verify's per-line advisories" ;; esac
done
# Reads ADR-0008 on purpose: the amendment's own text, kept there as history (#692).
sed -n '/Amended 2026-10-09 (#663)/,/^[0-9][0-9]*\. /p' "$(ls "$KIT"/docs/adr/0008-*.md)" | tr '\n' ' ' | grep -qF 'data.lenses' &&
	pass "ADR-0008 carries the #663 amendment naming data.lenses" || fail "ADR-0008 has no 'Amended 2026-10-09 (#663)' naming data.lenses"

# ---------------------------------------------------------------------------
banner "34. stack <dir> --all prints the open run of every session in that checkout (ticket #680)"
# ---------------------------------------------------------------------------
# A worktree cleanup stands in the root checkout and has to tell a worktree a
# live session still holds from a finished one — and it knows no session id:
# the session holding the worktree is somebody else's. Since #453 each session
# keeps its own stack, so `stack <dir>` alone reads only the stack of the one
# session it is told about. `--all` is the question the cleanup asks: the top
# of every stack that checkout holds, one run per line, nothing when no run is
# open anywhere in it. It reads stacks, never an event, and writes nothing.
t_repo
AL_REPO=$REPO
mkdir -p "$AL_REPO/scripts"
cp "$TRACE" "$AL_REPO/scripts/trace.sh"
t_commit "$AL_REPO" "chore: carry the trace script" >/dev/null
git -C "$AL_REPO" worktree add -q "$AL_REPO/worktree/al" -b feat/al 2>/dev/null || fail "could not add a linked worktree"
AL_WT="$AL_REPO/worktree/al"
AL="$SCRATCH/stack-all-680"; ALON=$(policy "$AL")
al_begin() { (cd "$1" && env TRACE_CONFIG="$ALON" TRACE_SESSION="$2" sh scripts/trace.sh begin "$3" 2>/dev/null); }
al_ask() { t_exec env TRACE_CONFIG="$ALON" TRACE_SESSION=the-cleanup sh "$AL_REPO/scripts/trace.sh" stack "$@"; }
al_sorted() { printf '%s\n' "$@" | sort; }
al_ask "$AL_WT" --all
[ "$T_STATUS" = 0 ] && [ -z "$T_OUT" ] && [ -z "$T_ERR" ] &&
	pass "--all on a checkout with no run open anywhere: exit 0, nothing on either stream" ||
	fail "--all, nothing open: exit $T_STATUS, stdout '$T_OUT', stderr '$T_ERR'"
AL_A1=$(al_begin "$AL_WT" al-a implement)
AL_A2=$(al_begin "$AL_WT" al-a review-pr)
AL_B=$(al_begin "$AL_WT" al-b implement)
AL_N=$(al_begin "$AL_WT" '' retro)
[ -n "$AL_A1" ] && [ -n "$AL_A2" ] && [ -n "$AL_B" ] && [ -n "$AL_N" ] &&
	pass "two sessions and a session-less caller each open a run in the worktree" ||
	fail "the begins printed '$AL_A1' '$AL_A2' '$AL_B' '$AL_N'"
al_ask "$AL_WT"
[ "$T_STATUS" = 0 ] && [ -z "$T_OUT" ] &&
	pass "without --all, a caller of another session sees none of them — the gap --all closes" ||
	fail "stack without --all, another session: exit $T_STATUS, stdout '$T_OUT'"
al_ask "$AL_WT" --all
[ "$T_STATUS" = 0 ] && [ "$(printf '%s\n' "$T_OUT" | sort)" = "$(al_sorted "$AL_A2" "$AL_B" "$AL_N")" ] && [ -z "$T_ERR" ] &&
	pass "--all prints the top of every session's stack and of the session-less one, one per line" ||
	fail "--all: exit $T_STATUS, stdout '$T_OUT', want $AL_A2 $AL_B $AL_N; stderr '$T_ERR'"
al_ask "$AL_REPO" --all
[ "$T_STATUS" = 0 ] && [ -z "$T_OUT" ] &&
	pass "the root checkout, where no run is open, answers with nothing — never the worktree's" ||
	fail "--all on the idle root: exit $T_STATUS, stdout '$T_OUT'"
AL_R=$(al_begin "$AL_REPO" al-a implement)
al_ask "$AL_WT" --all
case $T_OUT in *"$AL_R"*) fail "--all on the worktree printed the root's run: $T_OUT" ;; *) pass "a run open in another checkout of the repository is not this one's" ;; esac
(cd "$AL_WT" && env TRACE_CONFIG="$ALON" TRACE_SESSION=al-b sh scripts/trace.sh end "$AL_B" outcome=ok 2>/dev/null)
al_ask "$AL_WT" --all
[ "$T_STATUS" = 0 ] && [ "$(printf '%s\n' "$T_OUT" | sort)" = "$(al_sorted "$AL_A2" "$AL_N")" ] &&
	pass "a closed run leaves --all, and an emptied stack prints nothing" ||
	fail "after al-b's end: exit $T_STATUS, stdout '$T_OUT'"
expect_exit 2 "--all with a session= is a usage error — it names every session" -- env TRACE_CONFIG="$ALON" sh "$TRACE" stack "$AL_WT" --all session=al-a
expect_exit 2 "and so is session= before --all" -- env TRACE_CONFIG="$ALON" sh "$TRACE" stack "$AL_WT" session=al-a --all
AL_KEY=$(printf '%s' "$(git -C "$AL_WT" rev-parse --show-toplevel)" | git hash-object --stdin)
if [ "$(id -u)" != 0 ]; then
	chmod 000 "$AL/current/$AL_KEY.al-a.runs"
	al_ask "$AL_WT" --all
	chmod 600 "$AL/current/$AL_KEY.al-a.runs"
	[ "$T_STATUS" = 2 ] && [ -z "$T_OUT" ] && case $T_ERR in *"$AL_KEY.al-a.runs exists and cannot be read"*) true ;; *) false ;; esac &&
		pass "one stack that exists and cannot be read refuses the whole answer, exit 2, naming it" ||
		fail "--all over an unreadable stack: exit $T_STATUS, stdout '$T_OUT', stderr '$T_ERR'"
	# A run directory that cannot be listed hides every stack in it: refused
	# too, never answered as "nothing open".
	chmod 000 "$AL/current"
	al_ask "$AL_WT" --all
	chmod 700 "$AL/current"
	[ "$T_STATUS" = 2 ] && [ -z "$T_OUT" ] && case $T_ERR in *"$AL/current"*) true ;; *) false ;; esac &&
		pass "a run directory that cannot be listed refuses the answer, exit 2, naming it" ||
		fail "--all over an unlistable run directory: exit $T_STATUS, stdout '$T_OUT', stderr '$T_ERR'"
else
	echo "  skip  running as root — chmod 000 denies no read, so the unreadable-stack case cannot be driven"
fi
# A trace root whose path carries a glob character still finds every stack:
# a stack missed would read as "nothing open", the unsafe direction.
AL2="$SCRATCH/stack-all-[680]"; AL2ON=$(policy "$AL2")
AL2_RUN=$(cd "$AL_WT" && env TRACE_CONFIG="$AL2ON" TRACE_SESSION=al-g sh scripts/trace.sh begin implement 2>/dev/null)
t_exec env TRACE_CONFIG="$AL2ON" TRACE_SESSION=the-cleanup sh "$AL_REPO/scripts/trace.sh" stack "$AL_WT" --all
[ "$T_STATUS" = 0 ] && [ -n "$AL2_RUN" ] && [ "$T_OUT" = "$AL2_RUN" ] &&
	pass "a trace root named with [ ] still yields its session's open run" ||
	fail "--all under a bracketed trace root: exit $T_STATUS, stdout '$T_OUT', want '$AL2_RUN'; stderr '$T_ERR'"
t_exec env TRACE_CONFIG="$OFF" TRACE_QUIET=1 sh "$TRACE" stack "$AL_WT" --all
[ "$T_STATUS" = 0 ] && [ -z "$T_OUT" ] && pass "unconfigured, --all prints nothing and exits 0" ||
	fail "unconfigured --all: exit $T_STATUS, stdout '$T_OUT'"
t_exec sh "$TRACE"
case $T_ERR in *'trace.sh stack <dir> --all'*) pass "the usage names stack <dir> --all" ;; *) fail "the usage does not name 'stack <dir> --all': $T_ERR" ;; esac
sed -n '2,20p' "$TRACE" | grep -qF 'sh scripts/trace.sh stack <dir> --all' &&
	pass "and so does the script's header" || fail "the header's command list does not name stack <dir> --all"
_al_adr=$(ls "$KIT"/docs/adr/0023-*.md 2>/dev/null | head -n 1)
[ -n "$_al_adr" ] && grep -qF 'stack <dir> --all' "$_al_adr" && grep -qF 'amends ADR-0008' "$_al_adr" &&
	pass "ADR-0023 records stack <dir> --all, as a record that amends ADR-0008 (ADR-0021 clause 4)" ||
	fail "no docs/adr/0023-*.md naming 'stack <dir> --all' and saying it amends ADR-0008"

banner "35. current answers \"which run am I in?\", and id owns the run id's shape (ticket #744)"
# ---------------------------------------------------------------------------
# Callers learned their own run by reaching into the stack's file or by
# rebuilding the precedence an emit keeps; and the run id's shape was spelled
# again by every caller that held a Trace-Run line to it. `current` prints the
# identity an emit from the same process would stamp — `<run> [<parent>]` on
# one line, the environment over this session's stack in this checkout — and
# nothing, exit 0, when no run is open, when TRACE_RUN is set empty, or when
# the trace is unconfigured. `id` mints a run id and writes nothing; `id
# --check <id>` is 0 for every id the trace mints and 1 for anything else.
# Requirements held here: runtime/R3 (the line current prints), runtime/R4
# (nothing, exit 0), runtime/R5 (id) and runtime/R6 (id --check).
t_repo
CU_REPO=$REPO
mkdir -p "$CU_REPO/scripts"
cp "$TRACE" "$CU_REPO/scripts/trace.sh"
t_commit "$CU_REPO" "chore: carry the trace script" >/dev/null
CU="$SCRATCH/current-744"; CUON=$(policy "$CU")
# cu_run [NAME=value …] <trace.sh args…> — the fixture's copy, from its root
# checkout, the leading assignments exported; TRACE_RUN and TRACE_PARENT are
# cleared first so the suite's own environment cannot answer for the fixture.
cu_run() {
	(
		cd "$CU_REPO" || exit 2
		unset TRACE_RUN TRACE_PARENT
		export TRACE_CONFIG="$CUON"
		while case ${1:-} in [A-Z]*=*) true ;; *) false ;; esac; do
			export "$1"
			shift
		done
		exec sh scripts/trace.sh "$@"
	)
}
cu_ask() { t_exec cu_run "$@"; }
cu_ask TRACE_SESSION=cu-a current
[ "$T_STATUS" = 0 ] && [ -z "$T_OUT" ] && pass "current with no run open: exit 0, nothing on stdout" ||
	fail "current, no run open: exit $T_STATUS, stdout '$T_OUT', stderr '$T_ERR'"
CU_OUTER=$(cu_run TRACE_SESSION=cu-a begin implement 2>/dev/null)
cu_ask TRACE_SESSION=cu-a current
[ "$T_STATUS" = 0 ] && [ -n "$CU_OUTER" ] && [ "$T_OUT" = "$CU_OUTER" ] && [ -z "$T_ERR" ] &&
	pass "one run open: current prints that run, alone on its line, silent on stderr" ||
	fail "current, one run: exit $T_STATUS, stdout '$T_OUT', want '$CU_OUTER'; stderr '$T_ERR'"
CU_INNER=$(cu_run TRACE_SESSION=cu-a begin review-pr 2>/dev/null)
cu_ask TRACE_SESSION=cu-a current
[ "$T_STATUS" = 0 ] && [ "$T_OUT" = "$CU_INNER $CU_OUTER" ] &&
	pass "a nested run: current prints '<run> <parent>' on one line" ||
	fail "current, nested: stdout '$T_OUT', want '$CU_INNER $CU_OUTER'"
# The line current prints is the one an emit stamps: same run, same parent.
cu_run TRACE_SESSION=cu-a emit kind=note outcome=probe-744 2>/dev/null
_cu_line=$(grep '"probe-744"' "$CU/events/$TODAY.jsonl" | tail -1)
case $_cu_line in *"\"run\":\"$CU_INNER\",\"parent\":\"$CU_OUTER\""*) pass "and an emit from the same session stamps exactly that run and parent" ;;
*) fail "the emit stamped another identity than current printed: $_cu_line" ;; esac
cu_ask TRACE_SESSION=cu-b current
[ "$T_STATUS" = 0 ] && [ -z "$T_OUT" ] &&
	pass "a second session in the same checkout sees none of the first one's runs" ||
	fail "current, another session: stdout '$T_OUT'"
CU_B=$(cu_run TRACE_SESSION=cu-b begin retro 2>/dev/null)
cu_ask TRACE_SESSION=cu-b current
[ "$T_OUT" = "$CU_B" ] && pass "and its own begin is all it sees — no parent from the other session" ||
	fail "current, session cu-b: stdout '$T_OUT', want '$CU_B'"
cu_ask TRACE_SESSION=cu-a current
[ "$T_OUT" = "$CU_INNER $CU_OUTER" ] && pass "while the first session still sees only its own" ||
	fail "current, session cu-a after cu-b began: stdout '$T_OUT'"
# The environment over the stack: a dispatched worker is told its run.
CU_ENV=$(cu_run id)
cu_ask TRACE_SESSION=cu-a TRACE_RUN="$CU_ENV" current
[ "$T_STATUS" = 0 ] && [ "$T_OUT" = "$CU_ENV" ] &&
	pass "TRACE_RUN in the environment wins over the stack, and the stack lends it no parent" ||
	fail "current with TRACE_RUN: stdout '$T_OUT', want '$CU_ENV'"
cu_ask TRACE_SESSION=cu-a TRACE_RUN="$CU_ENV" TRACE_PARENT="$CU_B" current
[ "$T_OUT" = "$CU_ENV $CU_B" ] && pass "TRACE_RUN and TRACE_PARENT together print as the run and its parent" ||
	fail "current with TRACE_RUN and TRACE_PARENT: stdout '$T_OUT'"
cu_ask TRACE_SESSION=cu-a TRACE_PARENT="$CU_B" current
[ "$T_OUT" = "$CU_INNER $CU_B" ] && pass "TRACE_PARENT alone takes the parent and leaves the run to the stack" ||
	fail "current with TRACE_PARENT alone: stdout '$T_OUT', want '$CU_INNER $CU_B'"
cu_ask TRACE_SESSION=cu-a TRACE_RUN= current
[ "$T_STATUS" = 0 ] && [ -z "$T_OUT" ] &&
	pass "TRACE_RUN set empty is a caller saying it has no run: nothing, exit 0, never the stack's" ||
	fail "current with TRACE_RUN empty: exit $T_STATUS, stdout '$T_OUT'"
cu_ask TRACE_SESSION=cu-a TRACE_RUN= TRACE_PARENT="$CU_B" current
[ -z "$T_OUT" ] && pass "and a parent with no run prints nothing either" || fail "current with an empty run and a parent: stdout '$T_OUT'"
t_exec env -u TRACE_RUN TRACE_CONFIG="$OFF" TRACE_SESSION=cu-a sh "$CU_REPO/scripts/trace.sh" current
[ "$T_STATUS" = 0 ] && [ -z "$T_OUT" ] && pass "unconfigured, current prints nothing and exits 0" ||
	fail "unconfigured current: exit $T_STATUS, stdout '$T_OUT'"
t_exec env TRACE_CONFIG="$OFF" TRACE_RUN="$CU_ENV" sh "$CU_REPO/scripts/trace.sh" current
[ "$T_STATUS" = 0 ] && [ -z "$T_OUT" ] && pass "…even with TRACE_RUN in the environment: no trace, no identity" ||
	fail "unconfigured current with TRACE_RUN: exit $T_STATUS, stdout '$T_OUT'"
_cu_n=$(wc -l <"$CU/events/$TODAY.jsonl" | tr -d ' ')
cu_run TRACE_SESSION=cu-a current >/dev/null 2>&1
[ "$(wc -l <"$CU/events/$TODAY.jsonl" | tr -d ' ')" = "$_cu_n" ] && pass "current writes no event" || fail "current appended to the event file"
expect_exit 2 "current takes no argument" -- env TRACE_CONFIG="$CUON" sh "$TRACE" current extra
CU_KEY=$(printf '%s' "$(git -C "$CU_REPO" rev-parse --show-toplevel)" | git hash-object --stdin)
if [ "$(id -u)" != 0 ]; then
	chmod 000 "$CU/current/$CU_KEY.cu-a.runs"
	cu_ask TRACE_SESSION=cu-a current
	chmod 600 "$CU/current/$CU_KEY.cu-a.runs"
	[ "$T_STATUS" = 2 ] && [ -z "$T_OUT" ] &&
		pass "a stack that exists and cannot be read refuses, exit 2 — never read as 'no run open'" ||
		fail "current over an unreadable stack: exit $T_STATUS, stdout '$T_OUT', stderr '$T_ERR'"
else
	echo "  skip  running as root — chmod 000 denies no read, so the unreadable-stack case cannot be driven"
fi
# id: a fresh run id, nothing written, configured or not.
_cu_n=$(wc -l <"$CU/events/$TODAY.jsonl" | tr -d ' ')
_cu_stacks=$(ls "$CU/current" | sort)
cu_ask TRACE_SESSION=cu-a id
[ "$T_STATUS" = 0 ] && printf '%s\n' "$T_OUT" | grep -Eqx '[0-9]{8}T[0-9]{6}Z-[0-9]+-[0-9a-f]{8}' && [ -z "$T_ERR" ] &&
	pass "id prints one run id in the shape begin mints, silent on stderr" ||
	fail "id: exit $T_STATUS, stdout '$T_OUT', stderr '$T_ERR'"
[ "$(wc -l <"$CU/events/$TODAY.jsonl" | tr -d ' ')" = "$_cu_n" ] && [ "$(ls "$CU/current" | sort)" = "$_cu_stacks" ] &&
	[ "$(cu_run TRACE_SESSION=cu-a current)" = "$CU_INNER $CU_OUTER" ] &&
	pass "and writes nothing: no event, no stack touched, the open run unchanged" ||
	fail "id wrote an event or touched a stack"
[ "$(cu_run id)" != "$(cu_run id)" ] && pass "two ids are two ids" || fail "id printed the same id twice"
t_exec env TRACE_CONFIG="$OFF" sh "$TRACE" id
[ "$T_STATUS" = 0 ] && [ -n "$T_OUT" ] && [ -z "$T_ERR" ] && pass "unconfigured, id still mints one — writing nothing, it needs no trace" ||
	fail "unconfigured id: exit $T_STATUS, stdout '$T_OUT', stderr '$T_ERR'"
expect_exit 2 "id with an unknown argument is a usage error" -- sh "$TRACE" id --bogus
expect_exit 2 "id --check with no id is a usage error" -- sh "$TRACE" id --check
expect_exit 2 "id --check with two ids is a usage error" -- sh "$TRACE" id --check "$CU_ENV" "$CU_ENV"
for _cu_ok in "$CU_ENV" "$CU_OUTER" "$CU_B" 20261011T164034Z-1-00000000; do
	expect_exit 0 "id --check accepts $_cu_ok" -- sh "$TRACE" id --check "$_cu_ok"
done
_cu_ts=20261011T164034Z
while IFS='|' read -r _cu_bad _cu_why; do
	t_exec sh "$TRACE" id --check "$_cu_bad"
	[ "$T_STATUS" = 1 ] && [ -z "$T_OUT" ] && pass "id --check refuses $_cu_why, exit 1" ||
		fail "id --check on $_cu_why ('$_cu_bad'): exit $T_STATUS, stdout '$T_OUT'"
done <<EOF
$_cu_ts-361045-2b4b435|a seven-digit suffix
$_cu_ts-361045-2b4b43500|a nine-digit suffix
$_cu_ts-361045-2b4b435g|a non-hex suffix
$_cu_ts-361045-2B4B4350|an upper-case suffix
$_cu_ts-361045-2b4b4350 extra|extra text after the id
x$_cu_ts-361045-2b4b4350|extra text before the id
$_cu_ts-361045-2b4b4350 |a trailing space
20261011T1640Z-361045-2b4b4350|a short time
20261011-164034Z-361045-2b4b4350|a date without its T
$_cu_ts--2b4b4350|no pid
$_cu_ts-36a045-2b4b4350|a pid that is not digits
${_cu_ts%Z}-361045-2b4b4350|no Z
|an empty id
EOF
t_exec sh "$TRACE" id --check "$CU_ENV
$CU_ENV"
[ "$T_STATUS" = 1 ] && pass "id --check refuses two ids on two lines, exit 1 — the id is the whole value" ||
	fail "id --check on a two-line value: exit $T_STATUS"
t_exec sh "$TRACE"
case $T_ERR in *'trace.sh current'*) pass "the usage names current" ;; *) fail "the usage does not name 'trace.sh current': $T_ERR" ;; esac
case $T_ERR in *'trace.sh id [--check <id>]'*) pass "and id [--check <id>]" ;; *) fail "the usage does not name 'trace.sh id [--check <id>]': $T_ERR" ;; esac
sed -n '2,24p' "$TRACE" | grep -qF 'sh scripts/trace.sh current' && sed -n '2,24p' "$TRACE" | grep -qF 'sh scripts/trace.sh id [--check <id>]' &&
	pass "and so does the script's header" || fail "the header's command list does not name current and id [--check <id>]"
grep -F 'scripts/trace.sh' "$KIT/AGENTS.md" | grep -qF '`current`' && grep -F 'scripts/trace.sh' "$KIT/AGENTS.md" | grep -qF '`id [--check <id>]`' &&
	pass "the root manual's trace row names current and id" || fail "AGENTS.md's trace row does not name \`current\` and \`id [--check <id>]\`"
for _cu_s in '`stack <dir>` for a caller in another checkout' '`current` for the caller'"'"'s own identity'; do
	adr8_states "$ADR8_NEXT" 5 "$_cu_s" && pass "ADR-0024 clause 5 names the reader: $_cu_s" ||
		fail "ADR-0024 clause 5 does not say: $_cu_s"
done
grep -F '| [0024]' "$KIT/docs/adr/INDEX.md" | grep -qF '(#744)' && pass "and the index row records the amendment (#744)" ||
	fail "ADR-0024's index row does not record the #744 amendment"

banner "36. Every open run is queryable by id: the open-run registry (ticket #745)"
# ---------------------------------------------------------------------------
# A dispatched worker's run and a cascade's lived only in an environment
# variable; nothing answered "what is running now?". The registry is one entry
# per run that has begun and not ended, keyed by run id: `begin` adds one
# (opened `stack`), `begin --detached` mints a run and adds one (opened
# `detached`) without touching any stack, `end <run>` removes it; `runs` lists
# the entries and `runs <id>` prints one; an entry whose process is gone on
# this host reads `stale` and stays. The event log stays the durable record.
t_repo
RR_REPO=$REPO
mkdir -p "$RR_REPO/scripts"
cp "$TRACE" "$RR_REPO/scripts/trace.sh"
t_commit "$RR_REPO" "chore: carry the trace script" >/dev/null
RR_TOP=$(git -C "$RR_REPO" rev-parse --show-toplevel)
RR="$SCRATCH/registry-745"; RRON=$(policy "$RR")
RR_HOST=$(uname -n)
# rr_run [NAME=value …] <trace.sh args…> — cu_run's shape, on this fixture.
rr_run() {
	(
		cd "$RR_REPO" || exit 2
		unset TRACE_RUN TRACE_PARENT
		export TRACE_CONFIG="$RRON"
		while case ${1:-} in [A-Z]*=*) true ;; *) false ;; esac; do
			export "$1"
			shift
		done
		exec sh scripts/trace.sh "$@"
	)
}
rr_field() { printf '%s\n' "$T_OUT" | sed -n "s/^$1=//p"; }
# runtime/R7: begin registers its run, opened `stack`, naming parent, session,
# checkout, process id, host and start time.
RR_OUTER=$(rr_run TRACE_SESSION=rr-a begin implement 2>/dev/null)
t_exec rr_run TRACE_SESSION=rr-a runs "$RR_OUTER"
expect_status 0 "runs <id> answers for a run begin opened"
expect_out_has "run=$RR_OUTER" "its entry names the run"
expect_out_has "opened=stack" "opened on a stack"
expect_out_has "session=rr-a" "names its session"
expect_out_has "checkout=$RR_TOP" "names the checkout it began in"
expect_out_has "host=$RR_HOST" "names this host"
[ "$(rr_field pid | grep -Ec '^[0-9]+$')" = 1 ] && pass "names a process id, in digits" || fail "no pid=<digits> line: $T_OUT"
[ "$(rr_field started | grep -Ec '^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$')" = 1 ] &&
	pass "names its start, a UTC second" || fail "no started=<UTC second> line: $T_OUT"
[ "$(printf '%s\n' "$T_OUT" | grep -c '^parent=')" = 1 ] && [ -z "$(rr_field parent)" ] &&
	pass "and an outermost run's parent is empty" || fail "an outermost run's parent line: $T_OUT"
RR_INNER=$(rr_run TRACE_SESSION=rr-a begin review-pr 2>/dev/null)
t_exec rr_run TRACE_SESSION=rr-a runs "$RR_INNER"
expect_out_has "parent=$RR_OUTER" "a nested begin's entry names the run it nests in"
# runtime/R8: begin --detached mints, registers `detached`, prints the id, touches no stack.
RR_KEY=$(printf '%s' "$RR_TOP" | git hash-object --stdin)
_rr_stacks=$(cat "$RR/current/$RR_KEY".*.runs | cksum)
t_exec rr_run TRACE_SESSION=rr-a begin --detached agent-dispatch
expect_status 0 "begin --detached exits 0"
RR_DET=$T_OUT
expect_exit 0 "and prints one run id the trace's own check accepts" -- sh "$TRACE" id --check "$RR_DET"
[ "$(cat "$RR/current/$RR_KEY".*.runs | cksum)" = "$_rr_stacks" ] && [ "$(rr_run TRACE_SESSION=rr-a current)" = "$RR_INNER $RR_OUTER" ] &&
	pass "no run stack changed: the session's current run is still its own" || fail "begin --detached touched a run stack"
t_exec rr_run TRACE_SESSION=rr-a runs "$RR_DET"
expect_status 0 "runs <id> answers for a detached run"
expect_out_has "opened=detached" "opened detached"
expect_out_has "parent=$RR_INNER" "its parent is the run current when it was minted"
grep "\"run\":\"$RR_DET\"" "$RR/events/$TODAY.jsonl" | grep -qF '"kind":"run.start"' &&
	pass "and its run.start is in the event log, the durable record" || fail "no run.start for the detached run"
# runtime/R11: runs lists one line per entry.
t_exec rr_run runs
expect_status 0 "runs exits 0"
[ "$(printf '%s\n' "$T_OUT" | grep -c .)" = 3 ] && pass "runs prints one line per open run: three" || fail "runs printed: $T_OUT"
for _rr_r in "$RR_OUTER" "$RR_INNER" "$RR_DET"; do
	printf '%s\n' "$T_OUT" | grep -q "^$_rr_r " && pass "a line opens with $_rr_r" || fail "no runs line opens with $_rr_r: $T_OUT"
done
printf '%s\n' "$T_OUT" | grep "^$RR_DET " | grep -qw detached && printf '%s\n' "$T_OUT" | grep "^$RR_OUTER " | grep -qw stack &&
	pass "and each line says how its run was opened" || fail "runs lines do not say stack/detached: $T_OUT"
# runtime/R10: end removes the entry — a stack run, and a detached one.
rr_run TRACE_SESSION=rr-a end "$RR_INNER" 2>/dev/null
t_exec rr_run runs "$RR_INNER"
expect_status 1 "end <run> removes its entry: runs <id> then exits 1"
expect_out_is "" "and prints nothing"
t_exec rr_run TRACE_SESSION=rr-b end "$RR_DET" outcome=ok
expect_status 0 "end <run> closes a detached run from any session — it is on no stack"
t_exec rr_run runs "$RR_DET"
expect_status 1 "and removes its entry"
grep "\"run\":\"$RR_DET\"" "$RR/events/$TODAY.jsonl" | grep -F '"kind":"run.end"' | grep -qF "\"parent\":\"$RR_INNER\"" &&
	pass "its run.end carries the parent its entry named" || fail "no run.end with the detached run's parent"
[ "$(rr_run TRACE_SESSION=rr-a current)" = "$RR_OUTER" ] && pass "and the session's stack is untouched by it" ||
	fail "ending a detached run moved a stack"
t_exec rr_run TRACE_SESSION=rr-a end "$RR_DET"
expect_status 2 "a detached run ended twice is not open: exit 2"
# runtime/R12: an id with no entry.
t_exec rr_run runs "$(sh "$TRACE" id)"
expect_status 1 "runs <id> for an id with no entry exits 1"
expect_out_is "" "and prints nothing"
t_exec rr_run runs ../current
expect_status 1 "a value no run id has names no entry either, and reads no path"
expect_out_is "" "printing nothing"
expect_exit 2 "runs takes one id at most" -- rr_run runs "$RR_OUTER" "$RR_OUTER"
expect_exit 2 "begin --detached with no skill is a usage error" -- rr_run begin --detached
# runtime/R14: concurrent registrations are all held.
_rr_i=0
: >"$SCRATCH/rr-ids"
while [ $_rr_i -lt 8 ]; do
	rr_run begin --detached cascade >>"$SCRATCH/rr-ids" 2>/dev/null &
	_rr_i=$((_rr_i + 1))
done
wait
_rr_held=0
while read -r _rr_r; do
	rr_run runs "$_rr_r" >/dev/null 2>&1 && _rr_held=$((_rr_held + 1))
done <"$SCRATCH/rr-ids"
[ "$(grep -c . "$SCRATCH/rr-ids")" = 8 ] && [ $_rr_held = 8 ] &&
	pass "eight begin --detached at once: eight ids, eight entries held" ||
	fail "concurrent registrations: $(grep -c . "$SCRATCH/rr-ids") ids, $_rr_held entries"
while read -r _rr_r; do rr_run end "$_rr_r" >/dev/null 2>&1; done <"$SCRATCH/rr-ids"
# runtime/R13: an entry whose process is gone reads stale, and stays.
sh -c 'cd "$1" && TRACE_CONFIG="$2" sh scripts/trace.sh begin --detached agent-dispatch >"$3" 2>/dev/null && exec sleep 60' rr "$RR_REPO" "$RRON" "$SCRATCH/rr-live" &
_rr_pid=$!
_rr_i=0
while [ ! -s "$SCRATCH/rr-live" ] && [ $_rr_i -lt 50 ]; do sleep 0.1 2>/dev/null || sleep 1; _rr_i=$((_rr_i + 1)); done
RR_LIVE=$(cat "$SCRATCH/rr-live")
t_exec rr_run runs "$RR_LIVE"
expect_out_has "pid=$_rr_pid" "a detached run's process is the one that asked for it"
expect_out_has "state=live" "and while that process runs, its entry reads live"
t_exec rr_run runs
printf '%s\n' "$T_OUT" | grep "^$RR_LIVE " | grep -qw live && pass "runs says live on its line" || fail "runs line for a live run: $T_OUT"
kill "$_rr_pid" 2>/dev/null
wait "$_rr_pid" 2>/dev/null
t_exec rr_run runs "$RR_LIVE"
expect_status 0 "once its process is gone the entry is still there"
expect_out_has "state=stale" "and reads stale"
t_exec rr_run runs
printf '%s\n' "$T_OUT" | grep "^$RR_LIVE " | grep -qw stale && pass "runs says stale on its line" || fail "runs line for a stale run: $T_OUT"
t_exec rr_run runs
printf '%s\n' "$T_OUT" | grep -q "^$RR_LIVE " && pass "and reading it did not remove it — only end does" || fail "a stale entry vanished on read"
t_exec rr_run end "$RR_LIVE"
expect_status 0 "end closes a stale run"
expect_exit 1 "and that removes it" -- rr_run runs "$RR_LIVE"
# ADR-0026 clause 4: an entry with no process id this host can ask about
# reads `unknown` — another host's, or a pid that is missing or not digits.
# Hand-written entries, so no process of this suite's stands behind them.
# rr_entry <run> <pid> <host> — lands an entry the way trace_register shapes one.
# A fourth argument names how it was opened; detached when left out.
rr_entry() {
	printf 'run=%s\nparent=\nsession=rr-h\ncheckout=%s\nopened=%s\npid=%s\nhost=%s\nstarted=2000-01-01T00:00:00Z\n' \
		"$1" "$RR_TOP" "${4:-detached}" "$2" "$3" >"$RR/runs/$1"
}
RR_FAR=20000103T000000Z-1-cccccccc
RR_NOPID=20000104T000000Z-1-dddddddd
RR_BADPID=20000105T000000Z-1-eeeeeeee
rr_entry "$RR_FAR" "$$" rr-other-host
rr_entry "$RR_NOPID" '' "$RR_HOST"
rr_entry "$RR_BADPID" x "$RR_HOST"
t_exec rr_run runs "$RR_FAR"
expect_out_has "state=unknown" "an entry from another host reads unknown, even with a pid alive here"
t_exec rr_run runs "$RR_NOPID"
expect_out_has "state=unknown" "an entry with no pid reads unknown"
t_exec rr_run runs "$RR_BADPID"
expect_out_has "state=unknown" "an entry whose pid is not digits reads unknown"
t_exec rr_run runs
expect_out_has "$RR_FAR detached unknown " "and runs says unknown on its line"
# ADR-0026 clause 3: runs lists the oldest run first — landed newest first here.
RR_OLD=20000101T000000Z-1-aaaaaaaa
RR_NEW=20000102T000000Z-1-bbbbbbbb
rr_entry "$RR_NEW" '' "$RR_HOST"
rr_entry "$RR_OLD" '' "$RR_HOST"
# rr_first_two — the run ids of the first two lines runs prints.
rr_first_two() { rr_run runs | cut -d' ' -f1 | sed -n '1,2p'; }
t_exec rr_first_two
expect_out_is "$RR_OLD
$RR_NEW" "runs prints the oldest run first"
for _rr_r in "$RR_FAR" "$RR_NOPID" "$RR_BADPID" "$RR_OLD" "$RR_NEW"; do rm -f "$RR/runs/$_rr_r"; done
# ADR-0026 clause 3: an entry, or the registry, that exists and cannot be read
# refuses with exit 2 — never read as absent.
rr_entry "$RR_OLD" '' "$RR_HOST"
chmod 000 "$RR/runs/$RR_OLD"
if [ -r "$RR/runs/$RR_OLD" ]; then
	echo "  skip  the unreadable-entry refusals: this user reads a mode-000 file"
else
	t_exec rr_run runs "$RR_OLD"
	expect_status 2 "runs <id> refuses an entry it cannot read: exit 2"
	expect_err_has "cannot be read" "naming the entry it could not read"
	t_exec rr_run runs
	expect_status 2 "and runs refuses the listing with it: exit 2"
	expect_err_has "cannot be read" "naming it there too"
fi
chmod 644 "$RR/runs/$RR_OLD"
rm -f "$RR/runs/$RR_OLD"
chmod 000 "$RR/runs"
if [ -r "$RR/runs" ]; then
	echo "  skip  the unlistable-registry refusal: this user lists a mode-000 directory"
else
	t_exec rr_run runs
	expect_status 2 "a registry that cannot be listed refuses: exit 2"
	expect_err_has "cannot be listed" "naming the registry"
fi
chmod 755 "$RR/runs"
# ADR-0026 clause 4: a STACK run's state is its stack's, never a pid's. An
# agent harness runs each command in a fresh shell, so the process a begin
# names is gone when the command returns; the run is live while it is on its
# session's stack. The begin below runs in a shell that has exited before
# runs is asked, from another.
RR_STK=$(rr_run TRACE_SESSION=rr-s begin implement 2>/dev/null)
t_exec rr_run TRACE_SESSION=rr-t runs "$RR_STK"
expect_out_has "opened=stack" "a stack run begun from a shell that has since exited"
expect_out_has "state=live" "reads live from another shell while it is on its stack"
t_exec rr_run runs
expect_out_has "$RR_STK stack live " "and runs says live on its line"
t_exec cat "$RR/current/$RR_KEY.rr-s.runs"
expect_out_is "$RR_STK" "its session's stack holds the run"
chmod 000 "$RR/current/$RR_KEY.rr-s.runs"
if [ -r "$RR/current/$RR_KEY.rr-s.runs" ]; then
	echo "  skip  the unreadable-stack state: this user reads a mode-000 file"
else
	t_exec rr_run runs "$RR_STK"
	expect_out_has "state=unknown" "a stack run whose stack cannot be read reads unknown, never stale"
fi
chmod 644 "$RR/current/$RR_KEY.rr-s.runs"
t_exec rr_run TRACE_SESSION=rr-s end "$RR_STK" outcome=ok
expect_status 0 "end closes the stack run"
expect_exit 1 "and removes its entry" -- rr_run runs "$RR_STK"
# A stack entry whose run is on no stack reads stale, whatever its pid says.
RR_OFFSTK=20000106T000000Z-1-ffffffff
rr_entry "$RR_OFFSTK" "$$" "$RR_HOST" stack
t_exec rr_run runs "$RR_OFFSTK"
expect_out_has "state=stale" "a stack entry on no stack reads stale, even with a pid alive here"
rm -f "$RR/runs/$RR_OFFSTK"
# The pid judgement stays for a detached run: one whose process is dead reads stale.
t_exec sh -c 'echo $$'
RR_DEADPID=$T_OUT
RR_DEAD=20000107T000000Z-1-abababab
rr_entry "$RR_DEAD" "$RR_DEADPID" "$RR_HOST"
t_exec rr_run runs "$RR_DEAD"
expect_out_has "opened=detached" "a detached entry"
expect_out_has "state=stale" "whose process has exited reads stale"
rm -f "$RR/runs/$RR_DEAD"
# runtime/R9: unconfigured, begin --detached still prints a well-formed id and writes nothing.
t_repo
RR_OFF_REPO=$REPO
mkdir -p "$RR_OFF_REPO/scripts"
cp "$TRACE" "$RR_OFF_REPO/scripts/trace.sh"
printf "TRACE_DIR=''\n" >"$RR_OFF_REPO/scripts/trace.config.sh"
t_commit "$RR_OFF_REPO" "chore: carry the trace script, unconfigured" >/dev/null
t_exec env -u TRACE_RUN -u TRACE_CONFIG -u TRACE_DIR TRACE_QUIET=1 sh "$RR_OFF_REPO/scripts/trace.sh" begin --detached agent-dispatch
expect_status 0 "unconfigured, begin --detached exits 0"
expect_exit 0 "and prints a run id the check accepts" -- sh "$TRACE" id --check "$T_OUT"
[ -z "$(git -C "$RR_OFF_REPO" status --porcelain --ignored)" ] && pass "and writes nothing: the checkout holds no new file" ||
	fail "unconfigured begin --detached wrote: $(git -C "$RR_OFF_REPO" status --porcelain --ignored)"
t_exec env TRACE_CONFIG="$OFF" TRACE_QUIET=1 sh "$TRACE" runs
expect_resolved "" "unconfigured, runs prints nothing and exits 0"
t_exec env TRACE_CONFIG="$OFF" TRACE_QUIET=1 sh "$TRACE" end "$RR_OUTER"
expect_status 0 "and end of an open run is the silent no-op every unconfigured call is"
# The surface names the new verbs.
t_exec sh "$TRACE"
expect_err_has 'trace.sh runs [<id>]' "the usage names runs [<id>]"
expect_err_has 'trace.sh begin --detached <skill>' "and begin --detached <skill>"
sed -n '2,26p' "$TRACE" | grep -qF 'sh scripts/trace.sh runs [<id>]' && sed -n '2,26p' "$TRACE" | grep -qF 'sh scripts/trace.sh begin --detached <skill>' &&
	pass "and so does the script's header" || fail "the header's command list does not name runs and begin --detached"
grep -F 'scripts/trace.sh' "$KIT/AGENTS.md" | grep -qF '`runs [<id>]`' && grep -F 'scripts/trace.sh' "$KIT/AGENTS.md" | grep -qF '`begin --detached`' &&
	pass "the root manual's trace row names runs and begin --detached" || fail "AGENTS.md's trace row does not name \`runs [<id>]\` and \`begin --detached\`"
_rr_adr=$(ls "$KIT"/docs/adr/0026-*.md 2>/dev/null | head -1)
[ -n "$_rr_adr" ] && grep -qiF 'open runs are registered by id' "$_rr_adr" && grep -qF 'ADR-0024' "$_rr_adr" &&
	pass "ADR-0026 records that open runs are registered by id, against ADR-0024" ||
	fail "no docs/adr/0026-*.md titled 'open runs are registered by id' naming ADR-0024"
adr8_states "$ADR8_NEXT" 5 'ADR-0026' && pass "ADR-0024 clause 5 links ADR-0026" || fail "ADR-0024 clause 5 does not link ADR-0026"
grep -F '| [0024]' "$KIT/docs/adr/INDEX.md" | grep -qF '(#745)' && grep -qF '| [0026]' "$KIT/docs/adr/INDEX.md" &&
	pass "and the index records the amendment (#745) and the new record" || fail "INDEX.md lacks ADR-0024's #745 amendment or ADR-0026's row"
grep -qF '**Open-run registry**' "$KIT/docs/domain-glossary.md" && pass "the glossary names the open-run registry" ||
	fail "the glossary has no Open-run registry entry"
# An entry of its own, not a bold word inside another entry's prose.
for _rr_term in 'Detached run' 'Stale'; do
	grep -q -- "^- \*\*$_rr_term\*\* — " "$KIT/docs/domain-glossary.md" && pass "and an entry for $_rr_term" ||
		fail "the glossary has no entry of its own for $_rr_term"
done

banner "37. Callers reach run identity only through the trace (ticket #746)"
# ---------------------------------------------------------------------------
# The trace owns a run id's shape (`id`, `id --check`), the run a caller is in
# (`current`), and a run a caller holds for something it spawned (`begin
# --detached`, closed by `end <run>`). A copy of any of them elsewhere drifts
# from it in silence — the dispatcher's worker id did (#743). So no file but
# the trace and this, its own suite, may spell the run id's pattern, mint one
# from the clock, or scrape an event's JSON for the run it carries. The dated
# records that quote history are exempt: VERSION, UPDATING.md, the diary and
# the decision records. So are T-125's and T-124's approved suites, which write
# every run id out of two dispatches' output before they compare them, and judge
# none.
# Requirement held here: runtime/R15.
# CS_SCANS — one `<ERE>@<what it catches>` per line, read by cs_scan. The
# expression's braces may be escaped, so a BRE spelling (\{8\}) is caught too.
CS_SCANS='\\?\{8\\?\}T\[0-9\]\\?\{6\\?\}Z-@spells the run id'"'"'s expression
\]T\[0-9\]\[0-9\]\[0-9\]\[0-9\]\[0-9\]\[0-9\]Z-@spells the run id'"'"'s glob
%Y%m%dT%H%M%SZ@mints a run id from the clock
"(run|parent)":"\\\(@scrapes an event'"'"'s JSON for its run'
# cs_scan <repo> — `<file>: <what>` for each tracked file a scan catches, the
# exempt ones left out; nothing when no file is caught.
cs_scan() {
	printf '%s\n' "$CS_SCANS" | while IFS='@' read -r _cs_ere _cs_what; do
		git -C "$1" grep -lE -- "$_cs_ere" -- . ':!scripts/trace.sh' ':!tests/trace.test.sh' \
			':!VERSION' ':!UPDATING.md' ':!docs/diary.md' ':!docs/adr/' \
			':!tests/port-agent-dispatch.test.sh' ':!tests/port-skill-dispatch.test.sh' 2>/dev/null |
			while IFS= read -r _cs_file; do printf '%s: %s\n' "$_cs_file" "$_cs_what"; done
	done
}
t_exec cs_scan "$KIT"
expect_resolved '' "no file but the trace spells the run id, mints one or scrapes an event for it"
# The scan must be able to fail: a fixture holding one file per way round the
# trace is caught file by file, and a near miss and an exempt file are not.
t_repo
cat >"$REPO/expr.sh" <<'EOF746'
grep -E '^[0-9]{8}T[0-9]{6}Z-[0-9]+-[0-9a-f]{8}$'
EOF746
cat >"$REPO/bre.sh" <<'EOF746'
sed -n 's/^\([0-9]\{8\}T[0-9]\{6\}Z-[0-9]*-[0-9a-f]\{8\}\)$/\1/p'
EOF746
cat >"$REPO/glob.sh" <<'EOF746'
case $id in [0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9]T[0-9][0-9][0-9][0-9][0-9][0-9]Z-*) ;; esac
EOF746
cat >"$REPO/clock.sh" <<'EOF746'
run=$(date -u +%Y%m%dT%H%M%SZ)-$$
EOF746
cat >"$REPO/scrape.sh" <<'EOF746'
sed -n 's/.*"run":"\([^"]*\)".*/\1/p' events.jsonl
EOF746
cat >"$REPO/near.sh" <<'EOF746'
stamp=$(date -u +%Y-%m-%dT%H:%M:%SZ)
printf '{"run":"%s"}\n' "$run"
grep -E '[0-9]{8}' dates
sh scripts/trace.sh id --check "$id"
EOF746
mkdir -p "$REPO/scripts"
cp "$REPO/expr.sh" "$REPO/scripts/trace.sh"
t_commit "$REPO" "test: plant the ways round the trace" >/dev/null
t_exec cs_scan "$REPO"
expect_out_has "expr.sh: spells the run id's expression" "the scan catches a file spelling the run id's expression"
expect_out_has "bre.sh: spells the run id's expression" "the scan catches a file spelling it in BRE, \\{8\\}"
expect_out_has "glob.sh: spells the run id's glob" "the scan catches a file spelling the run id's glob"
expect_out_has "clock.sh: mints a run id from the clock" "the scan catches a file minting a run id from the clock"
expect_out_has "scrape.sh: scrapes an event's JSON for its run" "the scan catches a file scraping an event's JSON for its run"
expect_out_lacks "near.sh" "a near miss — an ISO stamp, an event written, eight digits, id --check — is not caught"
expect_out_lacks "scripts/trace.sh" "the trace itself is exempt"

banner "38. A run opened before the open-run registry is closed by name, stopped (ticket #772)"
# ---------------------------------------------------------------------------
# Runs begun before the registry existed (ADR-0026) have no entry, and the
# checkout whose stack held them is gone, so no `end` could ever close one:
# every retro counted them again. `end --unregistered <run> reason=<text>`
# closes such a run with one run.end, outcome=stopped, and nothing else — only
# when it has a run.start, no run.end, no registry entry, and sits on no run
# stack of a checkout that still exists. Any other run is exit 2, nothing
# written. ADR-0028 records it.
t_repo
UR_REPO=$REPO
mkdir -p "$UR_REPO/scripts"
cp "$TRACE" "$UR_REPO/scripts/trace.sh"
t_commit "$UR_REPO" "chore: carry the trace script" >/dev/null
UR="$SCRATCH/unreg-772"; URON=$(policy "$UR")
# ur_in <dir> [NAME=value …] <trace.sh args…> — the copy <dir> checks out, run from
# <dir>, the leading assignments exported; the suite's own run cleared first.
ur_in() {
	(
		cd "$1" || exit 2
		shift
		unset TRACE_RUN TRACE_PARENT
		export TRACE_CONFIG="$URON"
		while case ${1:-} in [A-Z]*=*) true ;; *) false ;; esac; do
			export "$1"
			shift
		done
		exec sh scripts/trace.sh "$@"
	)
}
# ur_snap — everything the trace holds: the events, the registry, the stacks.
ur_snap() {
	(
		cd "$UR" || exit 0
		cat events/*.jsonl 2>/dev/null
		ls runs 2>/dev/null
		for _us_f in current/*; do [ -f "$_us_f" ] && { echo "$_us_f"; cat "$_us_f"; }; done
	) 2>/dev/null
}
# ur_ends <run> — how many run.end lines name <run>.
ur_ends() { grep -h '"kind":"run.end"' "$UR"/events/*.jsonl 2>/dev/null | grep -cF "\"run\":\"$1\""; }
# The pre-registry shape, as the real ones are: begun in a linked worktree
# that has since been removed, its entry gone (the registry did not exist yet).
UR_WT="$SCRATCH/unreg-wt"
git -C "$UR_REPO" worktree add -q "$UR_WT" -b unreg-wt 2>/dev/null
UR_OUTER=$(ur_in "$UR_WT" TRACE_SESSION=ur-old begin implement 2>/dev/null)
UR_PRE=$(ur_in "$UR_WT" TRACE_SESSION=ur-old begin review-pr 2>/dev/null)
rm -f "$UR/runs/$UR_OUTER" "$UR/runs/$UR_PRE"
git -C "$UR_REPO" worktree remove --force "$UR_WT"
# And one on no stack at all: a run.start and nothing else.
UR_BARE=$(ur_in "$UR_REPO" id)
ur_in "$UR_REPO" emit kind=run.start skill=retro run="$UR_BARE" 2>/dev/null
[ -n "$UR_OUTER" ] && [ -n "$UR_PRE" ] && [ ! -e "$UR/runs/$UR_PRE" ] && [ ! -d "$UR_WT" ] &&
	pass "fixture: two runs begun in a removed worktree, unregistered and never ended" ||
	fail "fixture: outer '$UR_OUTER', inner '$UR_PRE', entry or worktree left behind"
t_exec ur_in "$UR_REPO" TRACE_SESSION=ur-now end --unregistered "$UR_PRE" reason='opened before the registry'
[ "$T_STATUS" = 0 ] && [ -z "$T_OUT" ] && pass "end --unregistered closes a pre-registry run: exit 0, nothing on stdout" ||
	fail "end --unregistered on a pre-registry run: exit $T_STATUS, stdout '$T_OUT', stderr '$T_ERR'"
[ "$(ur_ends "$UR_PRE")" = 1 ] && pass "and writes exactly one run.end for it" || fail "run.end lines for $UR_PRE: $(ur_ends "$UR_PRE")"
_ur_line=$(grep -h '"kind":"run.end"' "$UR"/events/*.jsonl | grep -F "\"run\":\"$UR_PRE\"")
case $_ur_line in *'"outcome":"stopped","reason":"opened before the registry"'*) pass "outcome=stopped, with the reason given" ;;
*) fail "the run.end does not carry outcome=stopped and the reason: $_ur_line" ;; esac
case $_ur_line in *"\"run\":\"$UR_PRE\",\"parent\":\"$UR_OUTER\""*) pass "and the parent its run.start named" ;;
*) fail "the run.end does not carry the run.start's parent $UR_OUTER: $_ur_line" ;; esac
case $_ur_line in *'"via":"unregistered"'*) pass "marked data.via=unregistered, so a reader tells it from an owner's end" ;;
*) fail "the run.end carries no data.via=unregistered: $_ur_line" ;; esac
[ ! -e "$UR/runs/$UR_PRE" ] && pass "and registers nothing" || fail "end --unregistered left a registry entry"
expect_exit 0 "its parent, pre-registry too, closes the same way" -- ur_in "$UR_REPO" end --unregistered "$UR_OUTER" reason='opened before the registry'
expect_exit 0 "and so does a run.start on no stack at all" -- ur_in "$UR_REPO" end --unregistered "$UR_BARE" reason='opened before the registry'
[ "$(ur_ends "$UR_OUTER")" = 1 ] && [ "$(ur_ends "$UR_BARE")" = 1 ] && pass "one run.end each" ||
	fail "run.end lines: outer $(ur_ends "$UR_OUTER"), bare $(ur_ends "$UR_BARE")"
# ur_refused <label> <run> [<args>…] — exit 2 and the trace exactly as it was.
ur_refused() {
	_ur_label=$1
	shift
	_ur_before=$(ur_snap)
	t_exec ur_in "$UR_REPO" TRACE_SESSION=ur-now end --unregistered "$@"
	[ "$T_STATUS" = 2 ] && [ -z "$T_OUT" ] && [ "$(ur_snap)" = "$_ur_before" ] &&
		pass "$_ur_label: exit 2, nothing written" ||
		fail "$_ur_label: exit $T_STATUS, stdout '$T_OUT', stderr '$T_ERR', trace changed: $([ "$(ur_snap)" = "$_ur_before" ] && echo no || echo yes)"
}
ur_refused "a run already ended (by this form)" "$UR_PRE" reason=again
UR_ENDED=$(ur_in "$UR_REPO" TRACE_SESSION=ur-done begin retro 2>/dev/null)
ur_in "$UR_REPO" TRACE_SESSION=ur-done end "$UR_ENDED" 2>/dev/null
ur_refused "a run its owner ended" "$UR_ENDED" reason=x
expect_said "run.end"
UR_DET=$(ur_in "$UR_REPO" begin --detached dispatch 2>/dev/null)
ur_refused "a registered run" "$UR_DET" reason=x
expect_said "registry"
UR_LIVE=$(ur_in "$UR_REPO" TRACE_SESSION=ur-live begin implement 2>/dev/null)
rm -f "$UR/runs/$UR_LIVE"
ur_refused "a run on a live stack of the root checkout, its entry gone" "$UR_LIVE" reason=x
expect_said "stack"
UR_WT2="$SCRATCH/unreg-wt2"
git -C "$UR_REPO" worktree add -q "$UR_WT2" -b unreg-wt2 2>/dev/null
UR_LIVE2=$(ur_in "$UR_WT2" begin implement 2>/dev/null)
ur_in "$UR_WT2" begin review-pr >/dev/null 2>&1
rm -f "$UR/runs/$UR_LIVE2"
ur_refused "a run below the top of a linked worktree's live stack" "$UR_LIVE2" reason=x
ur_refused "a run with no run.start" "$(ur_in "$UR_REPO" id)" reason=x
expect_said "run.start"
UR_OPEN=$(ur_in "$UR_REPO" id)
ur_in "$UR_REPO" emit kind=run.start skill=retro run="$UR_OPEN" 2>/dev/null
ur_refused "no reason" "$UR_OPEN"
expect_said "reason"
ur_refused "an empty reason" "$UR_OPEN" reason=
ur_refused "an outcome of the caller's own — the form sets it" "$UR_OPEN" outcome=ok reason=x
ur_refused "even outcome=stopped spelled again" "$UR_OPEN" outcome=stopped reason=x
ur_refused "a value no run id has the shape of" "not-a-run" reason=x
ur_refused "no run at all" reason=x
ur_refused "an empty run" "" reason=x
if [ "$(id -u)" != 0 ]; then
	_ur_stk=$(ls "$UR"/current/*.runs | head -n 1)
	chmod 000 "$_ur_stk"
	ur_refused "a stack that cannot be read — never read as 'on no stack'" "$UR_OPEN" reason=x
	chmod 600 "$_ur_stk"
else
	skip "running as root — chmod 000 denies no read, so the unreadable-stack case cannot be driven"
fi
expect_exit 0 "the run every refusal above left alone still closes" -- ur_in "$UR_REPO" end --unregistered "$UR_OPEN" reason=x
t_exec env TRACE_CONFIG="$OFF" sh "$UR_REPO/scripts/trace.sh" end --unregistered "$UR_OPEN" reason=x
[ "$T_STATUS" = 0 ] && [ -z "$T_OUT" ] && pass "unconfigured, it is the silent no-op every call is" ||
	fail "unconfigured end --unregistered: exit $T_STATUS, stdout '$T_OUT'"
t_exec sh "$TRACE"
case $T_ERR in *'trace.sh end --unregistered <run> reason=<text>'*) pass "the usage names end --unregistered" ;;
*) fail "the usage does not name 'trace.sh end --unregistered <run> reason=<text>': $T_ERR" ;; esac
sed -n '2,24p' "$TRACE" | grep -qF 'sh scripts/trace.sh end --unregistered <run> reason=<text>' &&
	pass "and so does the script's header" || fail "the header's command list does not name end --unregistered"
grep -F 'scripts/trace.sh' "$KIT/AGENTS.md" | grep -qF '`end --unregistered <run> reason=<text>`' &&
	pass "the root manual's trace row names it" || fail "AGENTS.md's trace row does not name \`end --unregistered <run> reason=<text>\`"
_ur_adr=$(ls "$KIT"/docs/adr/0028-*.md 2>/dev/null | head -n 1)
[ -n "$_ur_adr" ] && grep -qF 'end --unregistered <run>' "$_ur_adr" && grep -qF 'amends ADR-0024 clause 5' "$_ur_adr" &&
	pass "ADR-0028 records the form, as a new record that amends ADR-0024 clause 5 (ADR-0021 clause 5)" ||
	fail "no docs/adr/0028-*.md naming 'end --unregistered <run>' and saying it amends ADR-0024 clause 5"
grep -qF '| [0028]' "$KIT/docs/adr/INDEX.md" && pass "and the index has its row" || fail "INDEX.md has no ADR-0028 row"

# ---------------------------------------------------------------------------
banner "39. A subagent's run in its parent's checkout is detached, and ends by id under the parent's (ticket #782)"
# ---------------------------------------------------------------------------
# PR #781: /pr-iterate's re-reviewer began its review-pr run on the run stack
# it shares with its parent — one checkout, one session — and its `end <run>`
# was refused, because the parent's run sat on top. A stack is last in, first
# out; a parent and its subagent are not. The child begins detached instead
# (ADR-0026): its run is on no stack, its emits carry it by TRACE_RUN, and
# `end <run>` closes it whatever sits on the stack, leaving the parent's runs
# where they were. ADR-0031 records the choice.
t_repo
SR_REPO=$REPO
mkdir -p "$SR_REPO/scripts"
cp "$TRACE" "$SR_REPO/scripts/trace.sh"
t_commit "$SR_REPO" "chore: carry the trace script" >/dev/null
SR="$SCRATCH/subrun-782"; SRON=$(policy "$SR")
# sr_run [NAME=value …] <trace.sh args…> — one session, one checkout, the
# leading assignments exported; the suite's own run cleared first.
sr_run() {
	(
		cd "$SR_REPO" || exit 2
		unset TRACE_RUN TRACE_PARENT
		export TRACE_CONFIG="$SRON" TRACE_SESSION=sr-one
		while case ${1:-} in [A-Z]*=*) true ;; *) false ;; esac; do
			export "$1"
			shift
		done
		exec sh scripts/trace.sh "$@"
	)
}
SR_PARENT=$(sr_run begin pr-iterate subject=pr:#1 2>/dev/null)
# The stack form, for contrast: a child's run under the parent's next one.
SR_STACKED=$(sr_run begin review-pr subject=pr:#1 2>/dev/null)
SR_ABOVE=$(sr_run begin pr-iterate subject=pr:#1 2>/dev/null)
t_exec sr_run end "$SR_STACKED" outcome=ok
expect_status 2 "a child's stack run with the parent's run above it cannot be ended by id — the #781 refusal"
sr_run end "$SR_ABOVE" outcome=ok 2>/dev/null
sr_run end "$SR_STACKED" outcome=ok 2>/dev/null
# The detached form.
t_exec sr_run begin --detached review-pr subject=pr:#1
expect_status 0 "the child begins detached in its parent's checkout"
SR_CHILD=$T_OUT
SR_ABOVE=$(sr_run begin pr-iterate subject=pr:#1 2>/dev/null)
[ "$(sr_run current)" = "$SR_ABOVE $SR_PARENT" ] &&
	pass "the parent's stack holds only the parent's runs" || fail "the parent's stack: $(sr_run current)"
sr_run TRACE_RUN="$SR_CHILD" emit kind=review.verdict subject=pr:#1 outcome=pass data.axis=1 data.lenses=1 2>/dev/null
grep -F '"kind":"review.verdict"' "$SR/events/$TODAY.jsonl" | grep -qF "\"run\":\"$SR_CHILD\"" &&
	pass "the child's emit carries its own run through TRACE_RUN" || fail "the child's verdict does not carry $SR_CHILD"
t_exec sr_run end "$SR_CHILD" outcome=ok reason=pass
expect_status 0 "the child ends its run by id with the parent's run on top"
[ "$(sr_run current)" = "$SR_ABOVE $SR_PARENT" ] &&
	pass "and the parent's stack is as it was" || fail "the child's end moved the parent's stack: $(sr_run current)"
grep -F '"kind":"run.end"' "$SR/events/$TODAY.jsonl" | grep -F "\"run\":\"$SR_CHILD\"" | grep -qF "\"parent\":\"$SR_PARENT\"" &&
	pass "its run.end names the parent run it was begun under" || fail "no run.end for $SR_CHILD naming $SR_PARENT"
t_exec sr_run runs "$SR_CHILD"
expect_status 1 "and its registry entry is gone"
t_exec sr_run end "$SR_ABOVE" outcome=ok
expect_status 0 "the parent then ends its own runs by id, top first"
t_exec sr_run end "$SR_PARENT" outcome=ok
expect_status 0 "down to the outermost"

# ---------------------------------------------------------------------------
banner "40. A run records its context: the kit, the model and harness, a spawn's tools (ticket #798)"
# ---------------------------------------------------------------------------
# runtime/R28, runtime/R29 and runtime/R30. A comparison across time compares
# like with like only when each run says what it ran under: the shared-layer
# version from VERSION, the session's model and its agent harness where the
# harness exposes them — never guessed — and, on a spawn, the tool list of the
# agent type the subagent ran as, read from that type's own definition.
t_repo
RC_REPO=$REPO
mkdir -p "$RC_REPO/scripts" "$RC_REPO/agent-types"
cp "$TRACE" "$RC_REPO/scripts/trace.sh"
printf '# a manifest\nshared-layer: 9.8.7\n\nfiles:\n  scripts/trace.sh\n' >"$RC_REPO/VERSION"
printf -- '---\nname: reviewer\ndescription: reads\ntools: Read, Grep, Glob\n---\nbody\ntools: Bash\n' >"$RC_REPO/agent-types/reviewer.md"
printf -- '---\nname: planner\ntools: Read, Bash, Agent\n---\n' >"$RC_REPO/agent-types/planner.md"
t_commit "$RC_REPO" "chore: carry the trace script" >/dev/null
RC="$SCRATCH/context-798"
printf "TRACE_DIR='%s'\nTRACE_AGENT_TYPES_DIR='agent-types'\n" "$RC" >"$SCRATCH/policy.context-798.sh"
RCON="$SCRATCH/policy.context-798.sh"
# rc_run [NAME=value …] <trace.sh args…> — the fixture checkout, its policy,
# no model or harness in the environment unless a leading assignment sets one.
rc_run() {
	(
		cd "$RC_REPO" || exit 2
		unset TRACE_RUN TRACE_PARENT TRACE_MODEL TRACE_HARNESS
		export TRACE_CONFIG="$RCON" TRACE_SESSION=rc-one
		while case ${1:-} in [A-Z]*=*) true ;; *) false ;; esac; do
			export "$1"
			shift
		done
		exec sh scripts/trace.sh "$@"
	)
}
rc_start() { grep -F '"kind":"run.start"' "$RC/events/$TODAY.jsonl" | grep -F "\"run\":\"$1\""; }
# rc_opened <run> <when> — a "left out" assertion proves nothing about a run
# that never opened, so each one first proves its run.start is there.
rc_opened() {
	[ -n "$1" ] && [ "$(rc_start "$1" | grep -c '')" = 1 ] &&
		pass "the run $2 opened, one run.start" || fail "the run $2 never opened: '$1'"
}

# runtime/R28 — data.kit, read from VERSION.
RC_A=$(rc_run begin implement subject=ticket:#1 2>/dev/null)
rc_start "$RC_A" | grep -qF '"kit":"9.8.7"' &&
	pass "run.start carries data.kit, the shared-layer version VERSION names (runtime/R28)" ||
	fail "run.start carries no data.kit of 9.8.7: $(rc_start "$RC_A")"
rc_run end "$RC_A" outcome=ok 2>/dev/null
t_exec rc_run begin implement subject=ticket:#1 data.kit=0.0.1
expect_status 2 "a caller cannot set data.kit — begin reads it from VERSION (runtime/R28)"
expect_said "data.kit"
mv "$RC_REPO/VERSION" "$RC_REPO/VERSION.away"
RC_B=$(rc_run begin implement subject=ticket:#1 2>/dev/null)
rc_opened "$RC_B" "with no VERSION"
rc_start "$RC_B" | grep -qF '"kit":' &&
	fail "with no VERSION, run.start still carries a kit: $(rc_start "$RC_B")" ||
	pass "with no VERSION to read, run.start carries no kit — never a guess (runtime/R28)"
rc_run end "$RC_B" outcome=ok 2>/dev/null
mv "$RC_REPO/VERSION.away" "$RC_REPO/VERSION"

# runtime/R29 — model and harness, where the harness exposes them.
RC_C=$(rc_run TRACE_MODEL=claude-opus-5-5 TRACE_HARNESS=claude-code begin implement subject=ticket:#1 2>/dev/null)
rc_start "$RC_C" | grep -F '"model":"claude-opus-5-5"' | grep -qF '"harness":"claude-code"' &&
	pass "with the harness variables set, run.start carries model and harness (runtime/R29)" ||
	fail "run.start does not carry the exposed model and harness: $(rc_start "$RC_C")"
rc_run end "$RC_C" outcome=ok 2>/dev/null
RC_D=$(rc_run begin implement subject=ticket:#1 2>/dev/null)
rc_opened "$RC_D" "with no harness variable"
rc_start "$RC_D" | grep -qF '"model":' && fail "with no harness variable, run.start carries a model: $(rc_start "$RC_D")" ||
	pass "with no harness variable set, run.start carries no model (runtime/R29)"
rc_start "$RC_D" | grep -qF '"harness":' && fail "with no harness variable, run.start carries a harness: $(rc_start "$RC_D")" ||
	pass "and no harness (runtime/R29)"
rc_run end "$RC_D" outcome=ok 2>/dev/null
RC_E=$(rc_run TRACE_HARNESS=claude-code begin implement subject=ticket:#1 2>/dev/null)
rc_start "$RC_E" | grep -qF '"harness":"claude-code"' && ! rc_start "$RC_E" | grep -qF '"model":' &&
	pass "a harness that exposes its name and not the model records the one it exposes (runtime/R29)" ||
	fail "a harness-only environment recorded: $(rc_start "$RC_E")"
rc_run end "$RC_E" outcome=ok 2>/dev/null
t_exec rc_run "TRACE_MODEL=opus; touch x" begin implement subject=ticket:#1
expect_status 0 "a model variable that is not a plain id still opens the run"
RC_F=$T_OUT
rc_opened "$RC_F" "under a malformed model variable"
rc_start "$RC_F" | grep -qF '"model":' && fail "a malformed model variable was recorded: $(rc_start "$RC_F")" ||
	pass "and the malformed value is left out, never recorded (runtime/R29)"
rc_run end "$RC_F" outcome=ok 2>/dev/null
RC_G=$(rc_run TRACE_MODEL=claude-opus-5-5 begin implement subject=ticket:#1 model=claude-sonnet-5-5 2>/dev/null)
rc_start "$RC_G" | grep -qF '"model":"claude-sonnet-5-5"' &&
	pass "a model the caller names on begin stands over the environment's" ||
	fail "the caller's model did not stand: $(rc_start "$RC_G")"
rc_run end "$RC_G" outcome=ok 2>/dev/null

# runtime/R30 — a spawn carries the tool list of the agent type it ran as.
rc_spawn() { grep -F '"kind":"spawn"' "$RC/events/$TODAY.jsonl" | grep -F "\"reason\":\"$1\""; }
rc_run emit kind=spawn subject=pr:#1 tier=reviewer outcome=in-session reason=by-tier 2>/dev/null
rc_spawn by-tier | grep -qF '"tools":"Read,Grep,Glob"' &&
	pass "a spawn carries data.tools, its tier's agent type's tool list from the frontmatter alone (runtime/R30)" ||
	fail "the spawn carries no data.tools of Read,Grep,Glob: $(rc_spawn by-tier)"
rc_run emit kind=spawn subject=pr:#1 tier=reviewer data.agent_type=planner outcome=in-session reason=by-type 2>/dev/null
rc_spawn by-type | grep -qF '"tools":"Read,Bash,Agent"' &&
	pass "data.agent_type names the type the spawn took when it is not the tier's (runtime/R30)" ||
	fail "the agent type's tools were not read: $(rc_spawn by-type)"
rc_run emit kind=spawn subject=pr:#1 tier=mechanical outcome=in-session reason=no-type 2>/dev/null
rc_spawn no-type | grep -qF '"tools":"undeclared"' &&
	pass "a type with no definition records data.tools=undeclared — the harness's catch-all, never a guessed list (runtime/R30)" ||
	fail "an undefined type recorded: $(rc_spawn no-type)"
rc_run emit kind=spawn subject=pr:#1 tier=reviewer harness=codex outcome=dispatched reason=elsewhere 2>/dev/null
rc_spawn elsewhere | grep -qF '"tools":"undeclared"' &&
	pass "a spawn dispatched to another agent harness records undeclared — this harness's agent types are not that one's (runtime/R30)" ||
	fail "a dispatched spawn recorded: $(rc_spawn elsewhere)"
rc_run emit kind=spawn subject=pr:#1 tier=reviewer data.tools=Read outcome=in-session reason=given 2>/dev/null
[ "$(rc_spawn given | grep -o '"tools":"[^"]*"')" = '"tools":"Read"' ] &&
	pass "a data.tools the caller passes stands, once" ||
	fail "the caller's data.tools did not stand alone: $(rc_spawn given)"
# Each branch that turns a definition into `undeclared`, and the one that
# reads the directory from an absolute path (review of PR #809, M-3).
printf "TRACE_DIR='%s'\n" "$RC" >"$SCRATCH/policy.context-798-nodir.sh"
# A definition where an empty directory would resolve to, so only the
# unset-directory branch keeps it from being read.
printf -- '---\nname: reviewer\ntools: Bash\n---\n' >"$RC_REPO/reviewer.md"
rc_run TRACE_CONFIG="$SCRATCH/policy.context-798-nodir.sh" emit kind=spawn subject=pr:#1 tier=reviewer outcome=in-session reason=no-dir 2>/dev/null
rc_spawn no-dir | grep -qF '"tools":"undeclared"' &&
	pass "with the agent-types directory unset, as shipped, a defined type is still undeclared (runtime/R30)" ||
	fail "an unset directory recorded: $(rc_spawn no-dir)"
rm -f "$RC_REPO/reviewer.md"
printf "TRACE_DIR='%s'\nTRACE_AGENT_TYPES_DIR='%s'\n" "$RC" "$RC_REPO/agent-types" >"$SCRATCH/policy.context-798-abs.sh"
rc_run TRACE_CONFIG="$SCRATCH/policy.context-798-abs.sh" emit kind=spawn subject=pr:#1 tier=reviewer outcome=in-session reason=abs-dir 2>/dev/null
rc_spawn abs-dir | grep -qF '"tools":"Read,Grep,Glob"' &&
	pass "an absolute agent-types directory is read as given (runtime/R30)" ||
	fail "an absolute directory recorded: $(rc_spawn abs-dir)"
printf -- '---\nname: notools\ndescription: none\n---\ntools: Bash\n' >"$RC_REPO/agent-types/notools.md"
rc_run emit kind=spawn subject=pr:#1 tier=reviewer data.agent_type=notools outcome=in-session reason=no-tools-line 2>/dev/null
rc_spawn no-tools-line | grep -qF '"tools":"undeclared"' &&
	pass "a definition whose frontmatter has no tools: line is undeclared, never the body's (runtime/R30)" ||
	fail "a definition with no tools: line recorded: $(rc_spawn no-tools-line)"
printf -- '---\nname: odd\ntools: Read; rm -rf x, Grep\n---\n' >"$RC_REPO/agent-types/odd.md"
rc_run emit kind=spawn subject=pr:#1 tier=reviewer data.agent_type=odd outcome=in-session reason=odd-tools 2>/dev/null
rc_spawn odd-tools | grep -qF '"tools":"undeclared"' &&
	pass "a tools: line with a character no tool list carries is undeclared, never recorded (runtime/R30)" ||
	fail "an odd tools: line recorded: $(rc_spawn odd-tools)"
printf -- '---\nname: paren\ntools: Read, Bash(git:*), Grep\n---\n' >"$RC_REPO/agent-types/paren.md"
rc_run emit kind=spawn subject=pr:#1 tier=reviewer data.agent_type=paren outcome=in-session reason=paren-tools 2>/dev/null
rc_spawn paren-tools | grep -qF '"tools":"Read,Bash(git:*),Grep"' &&
	pass "a tool with a parenthesised scope is recorded as written (runtime/R30)" ||
	fail "a scoped tool list recorded: $(rc_spawn paren-tools)"
RC_NL_MODEL="claude-opus-5-5
touch x"
t_exec rc_run "TRACE_MODEL=$RC_NL_MODEL" begin implement subject=ticket:#1
RC_H=$T_OUT
rc_opened "$RC_H" "under a two-line model variable"
rc_start "$RC_H" | grep -qF '"model":' && fail "a model variable of two lines was recorded: $(rc_start "$RC_H")" ||
	pass "a model variable whose first line alone is a plain id is left out (runtime/R29)"
expect_said "not a plain id"
rc_run end "$RC_H" outcome=ok 2>/dev/null
# The other shapes a plain id excludes (review of PR #809, M-6): a harness
# that is not one, a model one character past the 128 cap, and one that
# opens with a dash — each left out, with the run still opened.
RC_LONG=$(printf 'm%0128d' 0)
for RC_BAD in "TRACE_HARNESS=claude code" "TRACE_MODEL=$RC_LONG" "TRACE_MODEL=-opus"; do
	RC_I=$(rc_run "$RC_BAD" begin implement subject=ticket:#1 2>/dev/null)
	rc_opened "$RC_I" "under $(printf "%.24s" "$RC_BAD")…"
	rc_start "$RC_I" | grep -qE '"(model|harness)":' &&
		fail "$(printf "%.24s" "$RC_BAD")… was recorded: $(rc_start "$RC_I")" ||
		pass "$(printf "%.24s" "$RC_BAD")… is not a plain id, and is left out (runtime/R29)"
	rc_run end "$RC_I" outcome=ok 2>/dev/null
done
RC_MAX=$(printf 'm%0127d' 0)
RC_J=$(rc_run "TRACE_MODEL=$RC_MAX" begin implement subject=ticket:#1 2>/dev/null)
rc_start "$RC_J" | grep -qF "\"model\":\"$RC_MAX\"" &&
	pass "a model of exactly 128 characters is still a plain id, and recorded (runtime/R29)" ||
	fail "a 128-character model was not recorded: $(rc_start "$RC_J")"
rc_run end "$RC_J" outcome=ok 2>/dev/null
cp "$RC_REPO/VERSION" "$RC_REPO/VERSION.keep"
printf '# a manifest\n\nfiles:\n  scripts/trace.sh\n' >"$RC_REPO/VERSION"
RC_K=$(rc_run begin implement subject=ticket:#1 2>/dev/null)
rc_opened "$RC_K" "with a VERSION that names no shared layer"
rc_start "$RC_K" | grep -qF '"kit":' &&
	fail "a VERSION with no shared-layer: line still gave a kit: $(rc_start "$RC_K")" ||
	pass "a VERSION with no shared-layer: line gives no kit — never a guess (runtime/R28)"
rc_run end "$RC_K" outcome=ok 2>/dev/null
mv "$RC_REPO/VERSION.keep" "$RC_REPO/VERSION"
t_exec rc_run emit kind=spawn subject=pr:#1 tier=reviewer data.agent_type=../x outcome=in-session reason=bad
expect_status 2 "an agent type that is not a [a-z][a-z0-9-]* token is refused before a path is built from it"
# A tier that is not a token names no agent type, so it is the catch-all's,
# undeclared — and never a path: a decoy where ../x.md would resolve to
# proves the reader's own guard is what keeps it out (review of PR #809, H-1).
printf -- '---\nname: x\ntools: Bash\n---\n' >"$RC_REPO/x.md"
rc_run emit kind=spawn subject=pr:#1 tier=../x outcome=in-session reason=dotdot-tier 2>/dev/null
rc_spawn dotdot-tier | grep -qF '"tools":"undeclared"' &&
	pass "a tier of ../x builds no path from it — the decoy it would reach is not read (runtime/R30)" ||
	fail "a tier of ../x recorded: $(rc_spawn dotdot-tier)"
rm -f "$RC_REPO/x.md"
rc_run emit kind=note subject=pr:#1 tier=reviewer reason=a-note 2>/dev/null
grep -qF '"reason":"a-note"' "$RC/events/$TODAY.jsonl" &&
	pass "a note under a tier is recorded" || fail "the note was not recorded at all"
grep -F '"reason":"a-note"' "$RC/events/$TODAY.jsonl" | grep -qF '"tools":' &&
	fail "a kind other than spawn gained data.tools" || pass "and no other kind gains one"


# ---------------------------------------------------------------------------
banner "41. A review event carries its join keys: a raise its id and severity, a verdict its outcome and axis (ticket #832)"
# ---------------------------------------------------------------------------
# The retrospective of 2026-10-22 (F1, questions 3 and 6) found review events
# the readers could not join: three raises with no data.severity, one with no
# data.id and one with severity LOW in upper case; two verdicts with no
# data.axis and one, written through the broker, with no outcome. Each was
# legal at emit, because a shape row held a present key and no key was
# required. A raise without its id joins no triage, one without its severity
# drops out of every per-severity count, and a verdict without its axis or
# its outcome is no verdict the landing script or /retro can read. The
# severity words are the vocabulary checker's, never a copy (ADR-0034).
MK="$SCRATCH/mandatory-keys"; MKON=$(policy "$MK")
# mk_emit <emit args…> — runs the emit and sets MK_GREW to the lines it added.
mk_emit() {
	_mk_n=$(cat "$MK/events/$TODAY.jsonl" 2>/dev/null | wc -l | tr -d ' ')
	t_exec env TRACE_CONFIG="$MKON" sh "$TRACE" emit "$@"
	MK_GREW=$(($(cat "$MK/events/$TODAY.jsonl" 2>/dev/null | wc -l | tr -d ' ') - _mk_n))
}
# mk_refused <label> <stderr fragment> <emit args…> — exit 2, nothing written,
# the refusal naming what is wrong.
mk_refused() {
	_mk_l=$1 _mk_w=$2
	shift 2
	mk_emit "$@"
	case $T_STATUS:$MK_GREW:$T_ERR in
	2:0:*"$_mk_w"*) pass "$_mk_l is exit 2, says '$_mk_w', and writes nothing" ;;
	*) fail "$_mk_l was not refused (exit $T_STATUS, $MK_GREW line(s) written): $T_ERR" ;;
	esac
}
mk_writes() {
	_mk_l=$1
	shift
	mk_emit "$@"
	[ "$T_STATUS" = 0 ] && [ "$MK_GREW" = 1 ] && pass "$_mk_l writes" ||
		fail "$_mk_l was refused or not written (exit $T_STATUS, $MK_GREW line(s)): $T_ERR"
}
RH='kind=finding.raise subject=pr:#832 outcome=raised data.agent=simplicity data.where=a.sh:1'
VH='kind=review.verdict subject=pr:#832'
# shellcheck disable=SC2086 # $RH and $VH are the emits' fixed heads, split on purpose
{
mk_writes "a raise with its id and a declared severity" $RH data.id=H-1 data.severity=high
mk_refused "a raise with no data.id (pr:#826)" "finding.raise: data.id is missing" $RH data.severity=low
mk_refused "a raise with no data.severity (pr:#788, pr:#821)" "finding.raise: data.severity is missing" $RH data.id=M-1
mk_refused "a raise with data.severity=LOW (pr:#826)" "severity: 'LOW' is not one of critical high medium low" $RH data.id=L-1 data.severity=LOW
mk_refused "a raise with data.severity=blocker" "'blocker'" $RH data.id=L-1 data.severity=blocker
mk_refused "a raise with an empty data.severity" "finding.raise: data.severity" $RH data.id=L-1 data.severity=
mk_refused "a raise with data.severity='low|high', the skill's alternation" "finding.raise: data.severity" $RH data.id=L-1 'data.severity=low|high'
mk_refused "a raise with data.severity=' low', which the checker would trim" "is not one word" $RH data.id=L-1 'data.severity= low'
mk_refused "a raise whose second data.severity is off the words" "'LOW'" $RH data.id=L-1 data.severity=low data.severity=LOW
mk_refused "a --dry-run raise with no severity" "finding.raise: data.severity is missing" $RH data.id=L-1 --dry-run
for _mk_s in critical high medium low; do
	mk_writes "a raise with data.severity=$_mk_s" $RH data.id=L-2 "data.severity=$_mk_s"
done
mk_writes "an axis-1 verdict with its outcome and axis" $VH outcome=pass data.axis=1 data.lenses=6 data.roster=6
mk_writes "an axis-2 verdict with its outcome and axis" $VH outcome=confirm data.axis=2
mk_refused "a verdict with no outcome (pr:#811)" "review.verdict: outcome is missing" $VH data.axis=1
mk_refused "a verdict with an empty outcome, the broker's old shape" "review.verdict: outcome is missing" $VH outcome= data.axis=1
mk_refused "a verdict with no data.axis (pr:#806, pr:#810)" "review.verdict: data.axis is missing" $VH outcome=pass
mk_refused "a verdict with data.axis=3" "review.verdict: data.axis '3' is not 1|2" $VH outcome=pass data.axis=3
mk_writes "a note with no outcome — the rule is the two review kinds', no other's" kind=note subject=pr:#832
}

# The words are the vocabulary checker's, read through it: a project whose
# policy names other severity words is held to its own, never the kit's.
MKV="$SCRATCH/mk-vocab.config.sh"
sed "s/^VOCAB_SEVERITY=.*/VOCAB_SEVERITY='blocker minor'/" "$KIT/scripts/vocab.config.sh" >"$MKV"
grep -q "^VOCAB_SEVERITY='blocker minor'" "$MKV" && pass "bait: a vocabulary policy whose severity words are blocker and minor" ||
	fail "the fixture vocabulary policy did not take the new severity words"
# shellcheck disable=SC2086
{
_mk_ok=$(env TRACE_CONFIG="$MKON" VOCAB_CONFIG="$MKV" sh "$TRACE" emit $RH data.id=H-1 data.severity=blocker --dry-run 2>&1) &&
	pass "under VOCAB_CONFIG naming blocker, a raise with data.severity=blocker writes" ||
	fail "the emit did not read the severity words through vocab.sh's policy: $_mk_ok"
_mk_no=$(env TRACE_CONFIG="$MKON" VOCAB_CONFIG="$MKV" sh "$TRACE" emit $RH data.id=H-1 data.severity=high --dry-run 2>&1) &&
	fail "under VOCAB_CONFIG naming blocker and minor, data.severity=high was accepted" ||
	pass "and data.severity=high is refused there — the kit's words are not hard-coded"
}

# A copy of the script with no vocabulary checker beside it judges no word —
# there is none to hold it to — but still requires the key.
MKX="$SCRATCH/mk-alone"; mkdir -p "$MKX"
cp "$TRACE" "$MKX/trace.sh"
# shellcheck disable=SC2086
{
t_exec env TRACE_CONFIG="$MKON" sh "$MKX/trace.sh" emit $RH data.id=H-1 data.severity=anything --dry-run
[ "$T_STATUS" = 0 ] && pass "with no vocab.sh beside it, the script holds a present severity to no words" ||
	fail "a lone trace.sh refused a severity it has no words for (exit $T_STATUS): $T_ERR"
t_exec env TRACE_CONFIG="$MKON" sh "$MKX/trace.sh" emit $RH data.id=H-1 --dry-run
case $T_STATUS:$T_ERR in 2:*"data.severity is missing"*) pass "and still refuses a raise with none" ;; *) fail "a lone trace.sh wrote a raise with no severity (exit $T_STATUS): $T_ERR" ;; esac
}

# verify: the shapes already in the trace are history — one advisory each on
# stderr, naming the file, the line and what is missing or off, never a bad
# line, never the verdict. summary and export say the count once.
MKH="$SCRATCH/mandatory-history"; MKHON=$(policy "$MKH")
TRACE_CONFIG=$MKHON sh "$TRACE" emit kind=finding.raise subject='pr:#1' outcome=raised data.id=H-1 data.severity=high reason=clean
for _mk_line in \
	'"kind":"finding.raise","subject":"pr:#788","outcome":"raised","data":{"id":"M-1","agent":"simplicity"}' \
	'"kind":"finding.raise","subject":"pr:#826","outcome":"raised","data":{"severity":"LOW","agent":"simplicity"}' \
	'"kind":"review.verdict","subject":"pr:#806","outcome":"pass","data":{"lenses":"6"}' \
	'"kind":"review.verdict","subject":"pr:#811","data":{"axis":"1","via":"broker"}' \
	'"kind":"review.verdict","subject":"pr:#1","outcome":"pass","data":{"axis":"2"}' \
	'"kind":"finding.triage","subject":"pr:#1","outcome":"accepted","data":{"source":"local","id":"H-1"}'; do
	printf '{"v":1,"ts":"2026-10-20T00:00:00Z","id":"h",%s}\n' "$_mk_line" >>"$MKH/events/$TODAY.jsonl"
done
t_exec env TRACE_CONFIG="$MKHON" sh "$TRACE" verify
[ "$T_STATUS" = 0 ] && pass "verify over review events missing their keys exits 0 — an advisory is not a verdict" ||
	fail "verify exited $T_STATUS over history: $T_OUT"
[ -z "$T_OUT" ] && pass "and prints nothing on stdout" || fail "verify printed on stdout: $T_OUT"
for _mk_want in \
	"$TODAY.jsonl:2:*finding.raise*data.severity*missing" \
	"$TODAY.jsonl:3:*finding.raise*data.id*missing" \
	"$TODAY.jsonl:3:*finding.raise*data.severity*LOW*critical high medium low" \
	"$TODAY.jsonl:4:*review.verdict*data.axis*missing" \
	"$TODAY.jsonl:5:*review.verdict*outcome*missing"; do
	# shellcheck disable=SC2254 # the pattern is the point
	case $T_ERR in *$_mk_want*advisory*) pass "verify advises: $_mk_want" ;; *) fail "verify did not advise '$_mk_want': $T_ERR" ;; esac
done
case $T_ERR in *"$TODAY.jsonl:1:"* | *"$TODAY.jsonl:6:"* | *"$TODAY.jsonl:7:"*) fail "verify advised on a whole review event or another kind: $T_ERR" ;;
*) pass "and leaves a whole raise, a whole verdict and a triage alone" ;; esac
for _mk_cmd in summary export; do
	t_exec env TRACE_CONFIG="$MKHON" sh "$TRACE" $_mk_cmd
	[ "$T_STATUS" = 0 ] && pass "$_mk_cmd over that history still exits 0" || fail "$_mk_cmd exited $T_STATUS: $T_ERR"
	case $T_ERR in *"5 event key(s)"*verify*) pass "and $_mk_cmd says the count, 5, once, pointing at verify" ;;
	*) fail "$_mk_cmd did not say '5 event key(s)' pointing at verify: $T_ERR" ;; esac
	case $T_ERR in *"$TODAY.jsonl:"*) fail "$_mk_cmd repeated verify's per-line advisories: $T_ERR" ;; *) pass "and repeats none of verify's per-line advisories" ;; esac
done

# The decision is recorded where decisions live.
_mk_adr=$(ls "$KIT"/docs/adr/0034-*.md 2>/dev/null | head -1)
[ -n "$_mk_adr" ] && grep -qF 'ADR-0024 clause 1' "$_mk_adr" && grep -qF 'data.severity' "$_mk_adr" && grep -qF 'data.axis' "$_mk_adr" &&
	pass "ADR-0034 records the rule as an amendment of ADR-0024 clause 1" ||
	fail "no docs/adr/0034-*.md naming ADR-0024 clause 1, data.severity and data.axis"

# ---------------------------------------------------------------------------
# vx_empty — the counts of a verifier row with nothing in it.
vx_empty() { echo 'held up 0 of 0, not held up 0, unlabelled 0, precision n/a, caught 0, blocked where the review passed 0; kit findings confirmed: held up 0, not held up 0, unlabelled 0; disputed: held up 0, not held up 0, unlabelled 0'; }
banner "42. merge.outcome is a kind, and the record reader prints each review area's earned record (runtime/R31, R43-R45, #875)"
# ---------------------------------------------------------------------------
# PRD-06 slice 1 (ADR-0036): the trace learns what happened to a landed PR
# after its merge, and a reader run by the operator and /retro only prints,
# per review area of the lens-slice policy, its most recent landings (up to
# 20), how many landed inside the 30-day fix window, and how many carry a
# mistake. Nothing writes a merge.outcome yet but a hand emit: the recorder is
# the next ticket. The fixture is a real repository, because a landing's paths
# are its merge commit's diff against its FIRST parent — a combined diff of a
# merge shows nothing, and the second parent shows the base's own work.
ER_T="$SCRATCH/earned-record-trace"
NOW=$(date -u +%Y-%m-%dT%H:%M:%SZ)
# er_ev <trace> <ts> <kind> <subject> <outcome> [merge sha] — one raw line in
# its day file: a fixture's times are the point, and emit stamps the clock's.
er_ev() {
	_er_day=${2%%T*}
	mkdir -p "$1/events"
	printf '{"v":1,"ts":"%s","id":"%s-1-0000abcd","kind":"%s","subject":"%s","outcome":"%s","reason":"fixture"%s}\n' \
		"$2" "$(printf '%s' "$2" | tr -d ':-')" "$3" "$4" "$5" "${6:+,\"data\":{\"merge_sha\":\"$6\"\}}" >>"$1/events/$_er_day.jsonl"
}
# er_land <repo> <path> <subject> — one squash-style landing: a commit on main
# writing <path>; prints its sha.
er_land() {
	mkdir -p "$(dirname "$1/$2")"
	printf '%s\n' "$3" >>"$1/$2"
	git -C "$1" add -A && git -C "$1" commit -q -m "feat: $3" && git -C "$1" rev-parse HEAD
}
ER_POL="$SCRATCH/earned-record-policy.sh"
printf '%s\n' "LENS_SLICE_RULES='security ^src/" 'api-crud ^api/' 'test-hygiene ^tests/' 'pattern ^docs/' 'simplicity ^lib/' "reuse-dry ^none/'" >"$ER_POL"
t_repo
ER=$REPO
S1=$(er_land "$ER" src/a.sh 'pr one')
git -C "$ER" checkout -q -b two
er_land "$ER" tests/t.sh 'pr two, a test' >/dev/null
er_land "$ER" src/b.sh 'pr two, a script' >/dev/null
git -C "$ER" checkout -q main
S3=$(er_land "$ER" docs/d.md 'pr three')
git -C "$ER" merge -q --no-ff two -m 'Merge pull request #2'
S2=$(git -C "$ER" rev-parse HEAD)
S4=$(er_land "$ER" lib/l.sh 'pr four')
S5=$(er_land "$ER" api/x.sh 'pr five, stopped')
er_ev "$ER_T" 2025-01-01T10:00:00Z merge.land 'pr:#1' landed "$S1"
er_ev "$ER_T" "$NOW" merge.land 'pr:#3' landed "$S3"
er_ev "$ER_T" "$NOW" merge.land 'pr:#2' landed "$S2"
er_ev "$ER_T" "$NOW" merge.land 'pr:#4' landed "$S4"
er_ev "$ER_T" "$NOW" merge.land 'pr:#5' stopped "$S5"
er_ev "$ER_T" "$NOW" merge.land 'pr:#6' landed
er_ev "$ER_T" "$NOW" merge.land 'pr:#7' landed aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
ER_ON=$(policy "$ER_T")
( cd "$ER" && env TRACE_CONFIG="$ER_ON" sh "$TRACE" verify >/dev/null 2>&1 ) && pass "the record fixture is a trace verify accepts" ||
	fail "the record fixture does not verify — the reader would be judged over a damaged trace"

# runtime/R31: the kind, its three outcomes, and nothing else.
for _er_o in reverted fixed qa-failed; do
	t_exec env TRACE_CONFIG="$ER_ON" sh "$TRACE" emit --dry-run kind=merge.outcome subject='pr:#2' outcome="$_er_o" data.by_sha="$S4" data.ticket=T-1
	[ "$T_STATUS" = 0 ] && pass "runtime/R31: merge.outcome outcome=$_er_o is accepted" || fail "runtime/R31: merge.outcome outcome=$_er_o exited $T_STATUS: $T_ERR"
done
_er_n=$(cat "$ER_T"/events/*.jsonl | wc -l | tr -d ' ')
for _er_o in landed missed 'reverted|fixed'; do
	t_exec env TRACE_CONFIG="$ER_ON" sh "$TRACE" emit kind=merge.outcome subject='pr:#2' outcome="$_er_o" data.by_sha="$S4"
	[ "$T_STATUS" = 2 ] && pass "runtime/R31: merge.outcome outcome='$_er_o' is exit 2" || fail "runtime/R31: merge.outcome outcome='$_er_o' exited $T_STATUS"
done
[ "$(cat "$ER_T"/events/*.jsonl | wc -l | tr -d ' ')" = "$_er_n" ] && pass "runtime/R31: and a refused outcome writes nothing" || fail "runtime/R31: a refused merge.outcome was written"
expect_exit 2 "a merge.outcome with no outcome is refused — it names no outcome a reader can count" -- env TRACE_CONFIG="$ER_ON" sh "$TRACE" emit kind=merge.outcome subject='pr:#2' data.by_sha="$S4"
expect_exit 2 "a reverted outcome carries its evidence, data.by_sha — the key a re-run is checked against" -- env TRACE_CONFIG="$ER_ON" sh "$TRACE" emit kind=merge.outcome subject='pr:#2' outcome=reverted
expect_exit 2 "data.by_sha is a 40-hex commit sha, never a prose reference" -- env TRACE_CONFIG="$ER_ON" sh "$TRACE" emit kind=merge.outcome subject='pr:#2' outcome=fixed data.by_sha=HEAD
expect_exit 2 "a qa-failed outcome carries its factory ticket" -- env TRACE_CONFIG="$ER_ON" sh "$TRACE" emit kind=merge.outcome subject='pr:#2' outcome=qa-failed
expect_exit 2 "data.days is digits" -- env TRACE_CONFIG="$ER_ON" sh "$TRACE" emit kind=merge.outcome subject='pr:#2' outcome=fixed data.by_sha="$S4" data.days=twelve

# The hand emit the ticket's acceptance names: one revert, against #2.
t_exec env TRACE_CONFIG="$ER_ON" sh "$TRACE" emit kind=merge.outcome subject='pr:#2' related='pr:#9' outcome=reverted data.by_sha="$S4" data.files=tests/t.sh
[ "$T_STATUS" = 0 ] && pass "runtime/R31: merge.outcome outcome=reverted is written" || fail "runtime/R31: the hand emit exited $T_STATUS: $T_ERR"

er_snap() { find "$ER_T" -type f -exec cksum {} + | sort; git -C "$ER" status --porcelain; }
_er_before=$(er_snap)
t_exec sh -c 'cd "$1" && env TRACE_CONFIG="$2" LENS_SLICE_CONFIG="$3" sh "$4" record' _ "$ER" "$ER_ON" "$ER_POL" "$TRACE"
[ "$T_STATUS" = 0 ] && pass "record exits 0" || fail "record exited $T_STATUS: $T_ERR"
_er_want='security: landings 2 of 20, in the fix window 1, mistakes 1, missed 1 of 2, miss rate 0.50, held up 0 of 0, not held up 0, unlabelled 0, precision n/a, labels from triage 0, human 0, outcome 0
api-crud: landings 0 of 20, in the fix window 0, mistakes 0, missed 0 of 0, miss rate n/a, held up 0 of 0, not held up 0, unlabelled 0, precision n/a, labels from triage 0, human 0, outcome 0
pattern: landings 1 of 20, in the fix window 1, mistakes 0, missed 0 of 1, miss rate 0.00, held up 0 of 0, not held up 0, unlabelled 0, precision n/a, labels from triage 0, human 0, outcome 0
simplicity: landings 1 of 20, in the fix window 1, mistakes 0, missed 0 of 1, miss rate 0.00, held up 0 of 0, not held up 0, unlabelled 0, precision n/a, labels from triage 0, human 0, outcome 0
reuse-dry: landings 0 of 20, in the fix window 0, mistakes 0, missed 0 of 0, miss rate n/a, held up 0 of 0, not held up 0, unlabelled 0, precision n/a, labels from triage 0, human 0, outcome 0
test-hygiene: landings 1 of 20, in the fix window 1, mistakes 1, missed 1 of 1, miss rate 1.00, held up 0 of 0, not held up 0, unlabelled 0, precision n/a, labels from triage 0, human 0, outcome 0'
# Each area's row is followed by its verifier row per rung (runtime/R216,
# R228): no verifier finding here, so every count is 0 and the ratio n/a.
_er_want=$(printf '%s\n' "$_er_want" | while IFS= read -r _er_l; do
	printf '%s\n' "$_er_l"
	for _er_r in cross-provider same-provider; do printf '%s verifier %s: %s\n' "${_er_l%%:*}" "$_er_r" "$(vx_empty)"; done
done)
[ "$T_OUT" = "$_er_want" ] &&
	pass "runtime/R44, runtime/R45: one row per review area; #2 counts in both areas its first-parent diff touches, with its mistake; #3's base-side docs change is #3's alone; a stopped landing, one with no sha and one not in the repository count nowhere" ||
	fail "runtime/R44, runtime/R45: record printed: $(printf '%s' "$T_OUT" | tr '\n' ';')"
case $T_ERR in *'1 landing'*'not in this repository'*) pass "and says on stderr how many landings' commits it could not read" ;;
*) fail "record did not say on stderr that one landing's commit is not in the repository: $T_ERR" ;; esac
[ "$(er_snap)" = "$_er_before" ] && pass "runtime/R44: record writes nothing — the trace and the repository are unchanged" || fail "record changed the trace or the repository"

# runtime/R44: the most recent 20, said as `<n> of 20`.
ER2_T="$SCRATCH/earned-record-cap"
t_repo
ER2=$REPO
_er_i=1
while [ "$_er_i" -le 21 ]; do
	_er_s=$(er_land "$ER2" "tests/t$_er_i.sh" "pr $_er_i")
	[ "$_er_i" = 1 ] && _er_s1=$_er_s
	er_ev "$ER2_T" "$(printf '2026-01-01T00:%02d:00Z' "$_er_i")" merge.land "pr:#$((100 + _er_i))" landed "$_er_s"
	_er_i=$((_er_i + 1))
done
ER2_ON=$(policy "$ER2_T")
env TRACE_CONFIG="$ER2_ON" sh "$TRACE" emit kind=merge.outcome subject='pr:#101' outcome=reverted data.by_sha="$_er_s1" 2>/dev/null
t_exec sh -c 'cd "$1" && env TRACE_CONFIG="$2" LENS_SLICE_CONFIG="$3" sh "$4" record' _ "$ER2" "$ER2_ON" "$ER_POL" "$TRACE"
printf '%s\n' "$T_OUT" | grep -qF 'test-hygiene: landings 20 of 20, in the fix window 0, mistakes 0, missed 0 of 20,' &&
	pass "runtime/R44: 21 landings count as the most recent 20, and a mistake on the 21st-most-recent is outside them" ||
	fail "runtime/R44: over 21 landings record printed: $(printf '%s' "$T_OUT" | tr '\n' ';')"

# runtime/R43: unconfigured, the reader prints nothing, writes nothing, exits 0.
t_exec sh -c 'cd "$1" && env TRACE_CONFIG="$2" LENS_SLICE_CONFIG="$3" sh "$4" record' _ "$ER" "$OFF" "$ER_POL" "$TRACE"
[ "$T_STATUS" = 0 ] && [ -z "$T_OUT" ] && [ -z "$(git -C "$ER" status --porcelain)" ] &&
	pass "runtime/R43: an unconfigured record exits 0, prints nothing on stdout and writes nothing" ||
	fail "runtime/R43: an unconfigured record exited $T_STATUS, printed '$T_OUT', left '$(git -C "$ER" status --porcelain)'"
expect_exit 2 "record takes no argument" -- env TRACE_CONFIG="$ER_ON" sh "$TRACE" record --since 2026-01-01

# The decision is recorded where decisions live.
_er_adr=$(ls "$KIT"/docs/adr/0036-*.md 2>/dev/null | head -1)
[ -n "$_er_adr" ] && grep -qF 'ADR-0024' "$_er_adr" && grep -qF 'merge.outcome' "$_er_adr" && grep -qF 'record reader' "$_er_adr" &&
	pass "ADR-0036 records the kind and the record reader as an amendment of ADR-0024" ||
	fail "no docs/adr/0036-*.md naming ADR-0024, merge.outcome and the record reader"


banner "43. the earned record shows misses and lens precision (runtime/R46-R51, #877)"
# PRD-06's UC4 fixture, and three areas beside it that each pin one rule. A
# finding is a raw line, like a landing: its time and its run are the point.
# pr_ev <trace> <ts> <kind> <subject> <outcome> <run> <data body> — one line;
# the id's middle field is a counter, so no two fixture lines share an id.
PR_N=0
pr_ev() {
	PR_N=$((PR_N + 1))
	mkdir -p "$1/events"
	printf '{"v":1,"ts":"%s","id":"%s-%d-0000abcd","kind":"%s","subject":"%s","run":"%s","outcome":"%s","reason":"fixture","data":{%s}}\n' \
		"$2" "$(printf '%s' "$2" | tr -d ':-')" "$PR_N" "$3" "$4" "$6" "$5" "$7" >>"$1/events/${2%%T*}.jsonl"
}
PR_RA=20261001T000000Z-1-0000aaaa
PR_RB=20261002T000000Z-1-0000bbbb
# pr_raise <trace> <ts> <pr> <id> <where> [run] — a raise; pr_triage <trace> <ts> <pr> <id> <outcome>.
pr_raise() { pr_ev "$1" "$2" finding.raise "pr:#$3" raised "${6:-$PR_RA}" "\"id\":\"$4\",\"severity\":\"medium\",\"agent\":\"test-hygiene\",\"where\":\"$5\",\"posted\":\"yes\""; }
pr_triage() { pr_ev "$1" "$2" finding.triage "pr:#$3" "$5" "$PR_RA" "\"id\":\"$4\",\"source\":\"local\""; }
PR_T="$SCRATCH/precision-trace"
PR_SHA=1111111111111111111111111111111111111111
t_repo
PR=$REPO
# The 21st-most-recent landing, with an accepted finding: outside the 20, so
# neither it nor its finding counts.
_pr_s=$(er_land "$PR" tests/old.sh 'pr 200')
er_ev "$PR_T" 2025-01-01T00:00:00Z merge.land 'pr:#200' landed "$_pr_s"
pr_raise "$PR_T" 2025-01-01T00:01:00Z 200 H-1 tests/old.sh:1
pr_triage "$PR_T" 2025-01-01T00:02:00Z 200 H-1 accepted
# 20 landings touching tests/: #201-#214 long ago, #215-#220 inside the fix window.
_pr_i=1
while [ "$_pr_i" -le 20 ]; do
	_pr_s=$(er_land "$PR" "tests/t$_pr_i.sh" "pr $((200 + _pr_i))")
	if [ "$_pr_i" -le 14 ]; then
		_pr_ts=$(printf '2026-01-01T00:%02d:00Z' "$_pr_i")
		er_ev "$PR_T" "$_pr_ts" merge.land "pr:#$((200 + _pr_i))" landed "$_pr_s"
		# 14 accepted findings, one per old landing.
		pr_raise "$PR_T" "$_pr_ts" "$((200 + _pr_i))" M-1 "tests/t$_pr_i.sh:1"
		pr_triage "$PR_T" "$_pr_ts" "$((200 + _pr_i))" M-1 accepted
	else
		er_ev "$PR_T" "$NOW" merge.land "pr:#$((200 + _pr_i))" landed "$_pr_s"
	fi
	_pr_i=$((_pr_i + 1))
done
# #215 reverted, and its review's H-1 rejected on the very file the revert removed lines from.
pr_raise "$PR_T" 2026-01-02T00:00:00Z 215 H-1 tests/t15.sh:120
pr_triage "$PR_T" 2026-01-02T00:01:00Z 215 H-1 rejected
pr_ev "$PR_T" 2026-01-03T00:00:00Z merge.outcome 'pr:#215' reverted "$PR_RB" "\"by_sha\":\"$PR_SHA\",\"files\":\"tests/t15.sh\""
# Two more rejected, one dismissed by a human, two escalated.
pr_raise "$PR_T" 2026-01-02T00:00:00Z 216 L-1 tests/t16.sh:2
pr_triage "$PR_T" 2026-01-02T00:01:00Z 216 L-1 rejected
pr_raise "$PR_T" 2026-01-02T00:00:00Z 217 L-1 tests/t17.sh:2
pr_triage "$PR_T" 2026-01-02T00:01:00Z 217 L-1 rejected
pr_raise "$PR_T" 2026-01-02T00:00:00Z 218 M-1 tests/t18.sh:3
pr_ev "$PR_T" 2026-01-02T00:02:00Z finding.dismiss 'pr:#218' dismissed "$PR_RB" '"via":"thread","where":"tests/t18.sh:3","thread":"T1"'
pr_raise "$PR_T" 2026-01-02T00:00:00Z 219 M-1 tests/t19.sh:4
pr_triage "$PR_T" 2026-01-02T00:01:00Z 219 M-1 escalated
pr_raise "$PR_T" 2026-01-02T00:00:00Z 220 M-1 tests/t20.sh:4
pr_triage "$PR_T" 2026-01-02T00:01:00Z 220 M-1 escalated
# simplicity: a revert whose file only an ACCEPTED finding named, and a
# rejected finding on another file — the mistake is missed.
_pr_s=$(er_land "$PR" lib/l.sh 'pr 230')
er_ev "$PR_T" "$NOW" merge.land 'pr:#230' landed "$_pr_s"
pr_raise "$PR_T" 2026-01-02T00:00:00Z 230 H-1 lib/other.sh:1
pr_triage "$PR_T" 2026-01-02T00:01:00Z 230 H-1 rejected
pr_raise "$PR_T" 2026-01-02T00:00:00Z 230 M-1 lib/l.sh:4
pr_triage "$PR_T" 2026-01-02T00:01:00Z 230 M-1 accepted
pr_ev "$PR_T" 2026-01-03T00:00:00Z merge.outcome 'pr:#230' reverted "$PR_RB" "\"by_sha\":\"$PR_SHA\",\"files\":\"lib/l.sh\""
# pattern: a failed factory QA, missed even though a rejected finding names
# the PR's file; and one id raised by two reviews, each triage paired with the
# latest raise of its id before it.
_pr_s=$(er_land "$PR" docs/d.md 'pr 231')
er_ev "$PR_T" "$NOW" merge.land 'pr:#231' landed "$_pr_s"
pr_raise "$PR_T" 2026-01-02T00:00:00Z 231 H-1 docs/d.md:3
pr_triage "$PR_T" 2026-01-02T00:01:00Z 231 H-1 rejected
pr_raise "$PR_T" 2026-01-04T00:00:00Z 231 M-2 docs/d.md:9
pr_triage "$PR_T" 2026-01-04T00:01:00Z 231 M-2 rejected
pr_raise "$PR_T" 2026-01-05T00:00:00Z 231 M-2 docs/d.md:9 "$PR_RB"
pr_triage "$PR_T" 2026-01-05T00:01:00Z 231 M-2 accepted
pr_ev "$PR_T" 2026-01-06T00:00:00Z merge.outcome 'pr:#231' qa-failed "$PR_RB" '"ticket":"T-9","files":"docs/d.md"'
# security: a landing with no finding at all.
_pr_s=$(er_land "$PR" src/a.sh 'pr 232')
er_ev "$PR_T" "$NOW" merge.land 'pr:#232' landed "$_pr_s"
PR_ON=$(policy "$PR_T")
( cd "$PR" && env TRACE_CONFIG="$PR_ON" sh "$TRACE" verify >/dev/null 2>&1 ) && pass "the precision fixture is a trace verify accepts" ||
	fail "the precision fixture does not verify — the reader would be judged over a damaged trace"

pr_snap() { find "$PR_T" -type f -exec cksum {} + | sort; git -C "$PR" status --porcelain; }
_pr_before=$(pr_snap)
t_exec sh -c 'cd "$1" && env TRACE_CONFIG="$2" LENS_SLICE_CONFIG="$3" sh "$4" record' _ "$PR" "$PR_ON" "$ER_POL" "$TRACE"
[ "$T_STATUS" = 0 ] && pass "record exits 0 over the precision fixture" || fail "record exited $T_STATUS: $T_ERR"
pr_row() { printf '%s\n' "$T_OUT" | grep "^$1: " ; }
[ "$(pr_row test-hygiene)" = 'test-hygiene: landings 20 of 20, in the fix window 6, mistakes 1, missed 0 of 20, miss rate 0.00, held up 15 of 18, not held up 3, unlabelled 2, precision 0.83, labels from triage 17, human 1, outcome 1' ] &&
	pass "runtime/R46, runtime/R47, runtime/R48, runtime/R49: UC4 — the revert a rejected finding named is the triage's miss (missed 0 of 20), the vindicated rejection holds up (15 of 18, precision 0.83), and the labels' sources are triage 17, human 1, outcome 1; the 21st landing's finding counts nowhere" ||
	fail "runtime/R46-R49: the UC4 row read: $(pr_row test-hygiene)"
[ "$(pr_row simplicity)" = 'simplicity: landings 1 of 20, in the fix window 1, mistakes 1, missed 1 of 1, miss rate 1.00, held up 1 of 2, not held up 1, unlabelled 0, precision 0.50, labels from triage 2, human 0, outcome 1' ] &&
	pass "runtime/R46: a mistake whose file only an accepted finding named, and no rejected one, is missed" ||
	fail "runtime/R46: the simplicity row read: $(pr_row simplicity)"
[ "$(pr_row pattern)" = 'pattern: landings 1 of 20, in the fix window 1, mistakes 1, missed 1 of 1, miss rate 1.00, held up 1 of 3, not held up 2, unlabelled 0, precision 0.33, labels from triage 3, human 0, outcome 0' ] &&
	pass "runtime/R46, runtime/R48: a qa-failed mistake is always missed and names no file, and a re-raised id's triage pairs with the latest raise before it" ||
	fail "runtime/R46, runtime/R48: the pattern row read: $(pr_row pattern)"
[ "$(pr_row security)" = 'security: landings 1 of 20, in the fix window 1, mistakes 0, missed 0 of 1, miss rate 0.00, held up 0 of 0, not held up 0, unlabelled 0, precision n/a, labels from triage 0, human 0, outcome 0' ] &&
	pass "runtime/R50: an area with no labelled finding prints n/a for its precision, never 0 or 1" ||
	fail "runtime/R50: the security row read: $(pr_row security)"
[ "$(pr_row api-crud)" = 'api-crud: landings 0 of 20, in the fix window 0, mistakes 0, missed 0 of 0, miss rate n/a, held up 0 of 0, not held up 0, unlabelled 0, precision n/a, labels from triage 0, human 0, outcome 0' ] &&
	pass "runtime/R50: an area with no landings prints n/a for its miss rate" ||
	fail "runtime/R50: the api-crud row read: $(pr_row api-crud)"
printf '%s\n' "$T_OUT" | grep -Eiqw 'low|high|risk|threshold' &&
	fail "runtime/R51: a row carries a risk word or a threshold: $(printf '%s' "$T_OUT" | grep -Eiw 'low|high|risk|threshold' | head -1)" ||
	pass "runtime/R51: no row carries low, high, risk or a threshold"
[ "$(pr_snap)" = "$_pr_before" ] && pass "runtime/R51: the run leaves the trace and the working tree byte-identical" ||
	fail "runtime/R51: record changed the trace or the repository"

banner "44. a verifier's verdict, its V- findings and its finding verdicts are trace kinds (runtime/R200-R202, R221, #939)"
# PRD-13 slice 1: the verifier — a reviewer from another provider beside the
# kit's own review — records its verdict as a kind of its own, never a
# review.verdict, so no reader that counts the kit's review counts it; its
# findings carry a V- id; and its judgement of one kit finding is
# finding.verify, never a finding.triage, so it labels nothing.
VV_T="$SCRATCH/verifier-trace"; VVON=$(policy "$VV_T")
VV_SHA=0123456789abcdef0123456789abcdef01234567
vv_lines() { cat "$VV_T"/events/*.jsonl 2>/dev/null | wc -l | tr -d ' '; }
# vv_refused <label> -- <emit args…> — exit 2, and the trace holds no new line.
vv_refused() {
	_vv_l=$1; shift 2
	_vv_n=$(vv_lines)
	t_exec env TRACE_CONFIG="$VVON" sh "$TRACE" emit "$@"
	[ "$T_STATUS" = 2 ] && [ "$(vv_lines)" = "$_vv_n" ] && pass "$_vv_l: exit 2, nothing written" ||
		fail "$_vv_l: exited $T_STATUS, lines $_vv_n -> $(vv_lines): $T_ERR"
}
vv_written() {
	_vv_l=$1; shift 2
	_vv_n=$(vv_lines)
	t_exec env TRACE_CONFIG="$VVON" sh "$TRACE" emit "$@"
	[ "$T_STATUS" = 0 ] && [ "$(vv_lines)" = $((_vv_n + 1)) ] && pass "$_vv_l: written" ||
		fail "$_vv_l: exited $T_STATUS, lines $_vv_n -> $(vv_lines): $T_ERR"
}

# runtime/R200: the kind and its three outcomes, and nothing else.
for _vv_o in pass blocked; do
	vv_written "runtime/R200: verify.verdict outcome=$_vv_o" -- kind=verify.verdict subject='pr:#971' outcome="$_vv_o" data.reviewed="$VV_SHA" data.provider=openai
done
vv_written "runtime/R200: verify.verdict outcome=unavailable" -- kind=verify.verdict subject='pr:#971' outcome=unavailable reason='no verifier resolved'
for _vv_o in confirm green landed; do
	vv_refused "runtime/R200: verify.verdict outcome=$_vv_o" -- kind=verify.verdict subject='pr:#971' outcome="$_vv_o" data.reviewed="$VV_SHA" data.provider=openai
done
vv_refused "runtime/R200: a verify.verdict with no outcome" -- kind=verify.verdict subject='pr:#971' data.reviewed="$VV_SHA" data.provider=openai

# runtime/R201: a pass or a blocked names the head it reviewed and its provider.
for _vv_o in pass blocked; do
	vv_refused "runtime/R201: $_vv_o with no data.reviewed" -- kind=verify.verdict subject='pr:#971' outcome="$_vv_o" data.provider=openai
	vv_refused "runtime/R201: $_vv_o with a data.reviewed that is not 40 hex digits" -- kind=verify.verdict subject='pr:#971' outcome="$_vv_o" data.reviewed=HEAD data.provider=openai
	vv_refused "runtime/R201: $_vv_o with a 39-digit data.reviewed" -- kind=verify.verdict subject='pr:#971' outcome="$_vv_o" data.reviewed="${VV_SHA%?}" data.provider=openai
	vv_refused "runtime/R201: $_vv_o with no data.provider" -- kind=verify.verdict subject='pr:#971' outcome="$_vv_o" data.reviewed="$VV_SHA"
	vv_refused "runtime/R201: $_vv_o with a data.provider that is no token" -- kind=verify.verdict subject='pr:#971' outcome="$_vv_o" data.reviewed="$VV_SHA" data.provider='Open AI'
done

# runtime/R202: a V- before a lens id is a raise's and a triage's id; W- is not.
vv_written "runtime/R202: finding.raise data.id=V-H-1" -- kind=finding.raise subject='pr:#971' outcome=raised data.id=V-H-1 data.severity=high data.agent=verifier
vv_written "runtime/R202: finding.triage data.id=V-H-1, triaged as a bot's" -- kind=finding.triage subject='pr:#971' outcome=accepted data.id=V-H-1 data.source=bot
vv_refused "runtime/R202: a local triage of V-H-1 — refused before, still refused: a verifier finding is triaged as a bot's" -- kind=finding.triage subject='pr:#971' outcome=rejected data.id=V-H-1 data.source=local
vv_written "runtime/R202: and a lens id still raises" -- kind=finding.raise subject='pr:#971' outcome=raised data.id=H-1 data.severity=high
for _vv_i in W-H-1 V-X-1 V-H- V-V-H-1 v-H-1 V-A2-1 INITIAL-1; do
	vv_refused "runtime/R202: finding.raise data.id=$_vv_i" -- kind=finding.raise subject='pr:#971' outcome=raised data.id="$_vv_i" data.severity=high
done
vv_refused "runtime/R202: a local triage of W-H-1" -- kind=finding.triage subject='pr:#971' outcome=accepted data.id=W-H-1 data.source=local
vv_refused "runtime/R202: a triage of an id with a space" -- kind=finding.triage subject='pr:#971' outcome=accepted data.id='V H 1' data.source=bot

# runtime/R221: the verifier's verdict on one kit finding, with its evidence.
for _vv_o in confirmed disputed; do
	vv_written "runtime/R221: finding.verify outcome=$_vv_o on H-1" -- kind=finding.verify subject='pr:#971' outcome="$_vv_o" data.id=H-1 data.where=scripts/trace.sh:12 data.agent=verifier
done
vv_refused "runtime/R221: finding.verify outcome=accepted — a verdict, never a triage" -- kind=finding.verify subject='pr:#971' outcome=accepted data.id=H-1 data.where=scripts/trace.sh:12
vv_refused "runtime/R221: finding.verify with no outcome" -- kind=finding.verify subject='pr:#971' data.id=H-1 data.where=scripts/trace.sh:12
vv_refused "runtime/R221: finding.verify on V-H-1 — the verifier never judges its own findings" -- kind=finding.verify subject='pr:#971' outcome=confirmed data.id=V-H-1 data.where=scripts/trace.sh:12
vv_refused "runtime/R221: finding.verify with no data.id" -- kind=finding.verify subject='pr:#971' outcome=disputed data.where=scripts/trace.sh:12
vv_refused "runtime/R221: finding.verify with no data.where" -- kind=finding.verify subject='pr:#971' outcome=disputed data.id=H-1
vv_refused "runtime/R221: finding.verify whose data.where is no <path>:<line> place" -- kind=finding.verify subject='pr:#971' outcome=disputed data.id=H-1 data.where=scripts/trace.sh
( cd "$KIT" && env TRACE_CONFIG="$VVON" sh "$TRACE" verify >/dev/null 2>&1 ) && pass "runtime/R200-R202, R221: what was written is a trace verify accepts" ||
	fail "runtime/R200-R202, R221: verify refuses the verifier fixture"

# A V- finding is the verifier's, never a lens's: the record reader counts it
# toward no review area (PRD-13 §8; its own row is a later slice's).
VR_T="$SCRATCH/verifier-record-trace"
t_repo
VR=$REPO
_vr_s=$(er_land "$VR" src/a.sh 'pr one')
er_ev "$VR_T" "$NOW" merge.land 'pr:#1' landed "$_vr_s"
pr_ev "$VR_T" "$NOW" finding.raise 'pr:#1' raised run-v '"id":"V-H-1","severity":"high","agent":"verifier","where":"src/a.sh:1"'
pr_ev "$VR_T" "$NOW" finding.triage 'pr:#1' accepted run-v '"id":"V-H-1","source":"bot"'
VR_ON=$(policy "$VR_T")
t_exec sh -c 'cd "$1" && env TRACE_CONFIG="$2" LENS_SLICE_CONFIG="$3" sh "$4" record' _ "$VR" "$VR_ON" "$ER_POL" "$TRACE"
[ "$(printf '%s\n' "$T_OUT" | grep '^security: ')" = 'security: landings 1 of 20, in the fix window 1, mistakes 0, missed 0 of 1, miss rate 0.00, held up 0 of 0, not held up 0, unlabelled 0, precision n/a, labels from triage 0, human 0, outcome 0' ] &&
	pass "a V- finding counts toward no review area's precision" || fail "the record reader counted a V- finding: $(printf '%s\n' "$T_OUT" | grep '^security: ') $T_ERR"

# The decision is recorded where decisions live: a new record amending
# ADR-0024 clause 1 (its amendment cap), naming both kinds and the V- prefix.
_vv_adr=$(grep -l '^- \*\*Supersedes / amends\*\*: amends ADR-0024 clause' "$KIT"/docs/adr/[0-9]*.md 2>/dev/null | xargs grep -l 'verify\.verdict' 2>/dev/null | head -1)
[ -n "$_vv_adr" ] && grep -qF 'finding.verify' "$_vv_adr" && grep -qF '`V-`' "$_vv_adr" && grep -qF 'ADR-0032' "$_vv_adr" &&
	grep -qF "$(basename "$_vv_adr")" "$KIT/docs/adr/INDEX.md" &&
	pass "the verifier's record amends ADR-0024 clause 1, names verify.verdict, finding.verify, the V- prefix and ADR-0032, and is in the index" ||
	fail "no indexed record amending ADR-0024 clause 1 for verify.verdict, finding.verify, V- and ADR-0032"
for _vv_g in Verifier Provider; do
	grep -q "^- \*\*$_vv_g\*\*" "$KIT/docs/domain-glossary.md" && pass "the glossary defines $_vv_g" || fail "the glossary has no $_vv_g entry"
done

banner "45. the earned record shows what the verifier adds, per rung, and the lenses' counts do not move (runtime/R46, R48, R216, R223, R228, #945)"
# ---------------------------------------------------------------------------
# PRD-13 slice 4: section 43's fixture, copied, gains a mistake the kit's
# review missed and three kit findings (run A); then the verifier's findings,
# triages, finding verdicts and verdicts on two rungs, and a re-recorded
# landing the verifier blocked while the kit's Axis-1 passed (run B). Every
# lens row of B is A's, byte for byte.
VX_T="$SCRATCH/verifier-earned-trace"
cp -R "$PR_T" "$VX_T"
VX_ON=$(policy "$VX_T")
VX_SHA=2222222222222222222222222222222222222222
VX_232=$(git -C "$PR" log --format=%H --grep='^feat: pr 232$' -1)
# vx_record — run the record reader over the copy.
vx_record() { t_exec sh -c 'cd "$1" && env TRACE_CONFIG="$2" LENS_SLICE_CONFIG="$3" sh "$4" record' _ "$PR" "$VX_ON" "$ER_POL" "$TRACE"; }
# vx_lens — the lens rows alone: every row but a verifier row.
vx_lens() { printf '%s\n' "$T_OUT" | grep -v '^[a-z-]* verifier '; }
vx_row() { printf '%s\n' "$T_OUT" | grep "^$1 verifier $2: "; }
# Run A's additions: #232 (security, src/a.sh) reverted; the kit's H-1 names
# src/a.sh but no triage rejected it, so the kit missed it; M-1 rejected on
# another file; L-1 left unlabelled.
pr_ev "$VX_T" 2026-01-07T00:00:00Z finding.raise 'pr:#232' raised "$PR_RA" '"id":"H-1","severity":"high","agent":"security","where":"src/a.sh:2","posted":"yes"'
pr_ev "$VX_T" 2026-01-07T00:00:00Z finding.raise 'pr:#232' raised "$PR_RA" '"id":"M-1","severity":"medium","agent":"security","where":"src/b.sh:3","posted":"yes"'
pr_ev "$VX_T" 2026-01-07T00:00:00Z finding.raise 'pr:#232' raised "$PR_RA" '"id":"L-1","severity":"low","agent":"security","where":"src/c.sh:1","posted":"no"'
pr_triage "$VX_T" 2026-01-07T00:01:00Z 232 M-1 rejected
pr_ev "$VX_T" 2026-01-09T00:00:00Z merge.outcome 'pr:#232' reverted "$PR_RB" "\"by_sha\":\"$PR_SHA\",\"files\":\"src/a.sh\""
vx_record
[ "$T_STATUS" = 0 ] && pass "record exits 0 over the verifier fixture, before the verifier" || fail "record exited $T_STATUS: $T_ERR"
_vx_a=$(vx_lens)
[ "$(printf '%s\n' "$_vx_a" | grep '^security: ')" = 'security: landings 1 of 20, in the fix window 1, mistakes 1, missed 1 of 1, miss rate 1.00, held up 1 of 2, not held up 1, unlabelled 1, precision 0.50, labels from triage 1, human 0, outcome 1' ] &&
	pass "runtime/R46: before the verifier, #232's revert is the kit's miss" || fail "runtime/R46: run A's security row: $(printf '%s\n' "$_vx_a" | grep '^security: ')"
# Run B's additions, cross-provider on #232: V-H-1 names the reverted file and
# was rejected at triage (a bot's) — the verifier caught what the kit missed.
vx_vraise() { pr_ev "$VX_T" "$1" finding.raise "pr:#$2" raised run-v "\"id\":\"$3\",\"severity\":\"high\",\"agent\":\"verifier\",\"where\":\"$4\",\"posted\":\"yes\""; }
vx_vtriage() { pr_ev "$VX_T" "$1" finding.triage "pr:#$2" "$4" run-i "\"id\":\"$3\",\"source\":\"bot\""; }
vx_fverify() { pr_ev "$VX_T" "$1" finding.verify "pr:#$2" "$4" run-v "\"id\":\"$3\",\"where\":\"$5\",\"agent\":\"verifier\""; }
vx_verdict() { pr_ev "$VX_T" "$1" verify.verdict "pr:#$2" "$3" run-v "\"via\":\"broker\",\"reviewed\":\"$VX_SHA\",\"provider\":\"other\",\"rung\":\"$4\",\"disputed\":\"0\""; }
vx_vraise 2026-01-07T00:30:00Z 232 V-H-1 src/a.sh:7
vx_vraise 2026-01-07T00:30:00Z 232 V-M-1 src/d.sh:1
vx_vraise 2026-01-07T00:30:00Z 232 V-L-1 src/e.sh:1
vx_vraise 2026-01-07T00:30:00Z 232 V-M-2 src/f.sh:1
vx_fverify 2026-01-07T00:31:00Z 232 H-1 confirmed src/a.sh:2
vx_fverify 2026-01-07T00:31:00Z 232 M-1 disputed src/b.sh:3
vx_fverify 2026-01-07T00:31:00Z 232 L-1 confirmed src/c.sh:1
vx_verdict 2026-01-07T00:32:00Z 232 blocked cross-provider
vx_vtriage 2026-01-07T01:00:00Z 232 V-H-1 rejected
vx_vtriage 2026-01-07T01:00:00Z 232 V-M-1 accepted
vx_vtriage 2026-01-07T01:00:00Z 232 V-M-2 rejected
# #232 landed blocked by the verifier, beside the kit's Axis-1 pass.
pr_ev "$VX_T" "$NOW" merge.land 'pr:#232' landed run-l "\"merge_sha\":\"$VX_232\",\"reviewed\":\"yes\",\"verified\":\"blocked\""
# Same-provider on #231 (pattern): V-H-1 accepted, and a confirmed M-2 — the
# finding verdict pairs with the latest raise of M-2 before it, accepted.
vx_vraise 2026-01-05T00:00:30Z 231 V-H-1 docs/d.md:3
vx_fverify 2026-01-05T00:02:00Z 231 M-2 confirmed docs/d.md:9
vx_verdict 2026-01-05T00:03:00Z 231 pass same-provider
vx_vtriage 2026-01-05T01:00:00Z 231 V-H-1 accepted
( cd "$PR" && env TRACE_CONFIG="$VX_ON" sh "$TRACE" verify >/dev/null 2>&1 ) && pass "the verifier fixture is a trace verify accepts" ||
	fail "the verifier fixture does not verify — the reader would be judged over a damaged trace"
vx_record
[ "$T_STATUS" = 0 ] && pass "record exits 0 over the verifier fixture" || fail "record exited $T_STATUS: $T_ERR"
[ "$(vx_lens)" = "$_vx_a" ] &&
	pass "runtime/R46, runtime/R48, runtime/R223: every lens row is what it was before the verifier's findings and finding verdicts — #232 still missed by the kit's review" ||
	fail "runtime/R46, R48, R223: the lens rows moved — before: $(printf '%s' "$_vx_a" | tr '\n' ';') after: $(vx_lens | tr '\n' ';')"
[ "$(vx_row security cross-provider)" = 'security verifier cross-provider: held up 2 of 3, not held up 1, unlabelled 1, precision 0.67, caught 1, blocked where the review passed 1; kit findings confirmed: held up 1, not held up 0, unlabelled 1; disputed: held up 0, not held up 1, unlabelled 0' ] &&
	pass "runtime/R216, runtime/R223: UC4 — the verifier caught #232's revert, its findings by label, one landing it blocked beside the kit's pass, and the kit findings it confirmed and disputed by label" ||
	fail "runtime/R216, R223: the security cross-provider row read: $(vx_row security cross-provider)"
[ "$(vx_row security same-provider)" = "security verifier same-provider: $(vx_empty)" ] &&
	pass "runtime/R228: the same area's same-provider row counts none of the cross-provider rung's" ||
	fail "runtime/R228: the security same-provider row read: $(vx_row security same-provider)"
[ "$(vx_row pattern same-provider)" = 'pattern verifier same-provider: held up 1 of 1, not held up 0, unlabelled 0, precision 1.00, caught 0, blocked where the review passed 0; kit findings confirmed: held up 1, not held up 0, unlabelled 0; disputed: held up 0, not held up 0, unlabelled 0' ] &&
	pass "runtime/R228, runtime/R46: #231's verdict names same-provider, so its finding and finding verdict count there; a qa-failed mistake is never caught" ||
	fail "runtime/R228: the pattern same-provider row read: $(vx_row pattern same-provider)"
[ "$(vx_row pattern cross-provider)" = "pattern verifier cross-provider: $(vx_empty)" ] &&
	pass "runtime/R228: and its cross-provider row counts none of them" || fail "runtime/R228: the pattern cross-provider row read: $(vx_row pattern cross-provider)"
[ "$(vx_row test-hygiene cross-provider)" = "test-hygiene verifier cross-provider: $(vx_empty)" ] &&
	pass "runtime/R216, runtime/R50: an area with no verifier finding prints n/a for the verifier's precision" ||
	fail "runtime/R216: the test-hygiene cross-provider row read: $(vx_row test-hygiene cross-provider)"
t_exec sh -c 'cd "$1" && env TRACE_CONFIG="$2" LENS_SLICE_CONFIG="$3" sh "$4" record --settled' _ "$PR" "$VX_ON" "$ER_POL" "$TRACE"
printf '%s\n' "$T_OUT" | grep -q verifier && fail "runtime/R55: the settled form gained a verifier row: $T_OUT" ||
	pass "the settled form, the risk rule's, prints no verifier row"

banner "46. a ruling is a kind, and an Axis-2 verdict names each outward item's surface (runtime/R140-R142, #926)"
# PRD-11 slice 3, ADR-0048 clause 7: an operator's (or a session's, or a
# default's) ruling on one outward confirm-list item is the kind `ruling`,
# keep or change, on the PR, naming the item, its surface, the head it was
# made at and who made it; and the Axis-2 verdict lists the outward items with
# their surfaces, one `A2-<n>:<surface>` entry per item counted in
# data.outward. Nothing writes a ruling yet; the recorder is the next ticket.
RU_T="$SCRATCH/ruling-trace"; RUON=$(policy "$RU_T")
RU_SHA=0123456789abcdef0123456789abcdef01234567
ru_lines() { cat "$RU_T"/events/*.jsonl 2>/dev/null | wc -l | tr -d ' '; }
ru_refused() {
	_ru_l=$1; shift 2
	_ru_n=$(ru_lines)
	t_exec env TRACE_CONFIG="$RUON" sh "$TRACE" emit "$@"
	[ "$T_STATUS" = 2 ] && [ "$(ru_lines)" = "$_ru_n" ] && pass "$_ru_l: exit 2, nothing written" ||
		fail "$_ru_l: exited $T_STATUS, lines $_ru_n -> $(ru_lines): $T_ERR"
}
ru_written() {
	_ru_l=$1; shift 2
	_ru_n=$(ru_lines)
	t_exec env TRACE_CONFIG="$RUON" sh "$TRACE" emit "$@"
	[ "$T_STATUS" = 0 ] && [ "$(ru_lines)" = $((_ru_n + 1)) ] && pass "$_ru_l: written" ||
		fail "$_ru_l: exited $T_STATUS, lines $_ru_n -> $(ru_lines): $T_ERR"
}
for _ru_o in keep change; do
	for _ru_by in operator session default; do
		ru_written "runtime/R140: a ruling outcome=$_ru_o by=$_ru_by" -- kind=ruling subject='pr:#7' outcome=$_ru_o data.item=A2-4 data.surface=exit-code data.head=$RU_SHA data.by=$_ru_by
	done
done
ru_refused "runtime/R140: a ruling outcome=maybe" -- kind=ruling subject='pr:#7' outcome=maybe data.item=A2-4 data.surface=exit-code data.head=$RU_SHA data.by=operator
ru_refused "runtime/R140: a ruling item B1-2" -- kind=ruling subject='pr:#7' outcome=keep data.item=B1-2 data.surface=exit-code data.head=$RU_SHA data.by=operator
ru_refused "runtime/R140: a ruling with a 39-digit head" -- kind=ruling subject='pr:#7' outcome=keep data.item=A2-4 data.surface=exit-code data.head=${RU_SHA%?} data.by=operator
ru_refused "runtime/R140: a ruling by=agent" -- kind=ruling subject='pr:#7' outcome=keep data.item=A2-4 data.surface=exit-code data.head=$RU_SHA data.by=agent
ru_refused "runtime/R140: a ruling whose surface is no word of the vocabulary's surface field" -- kind=ruling subject='pr:#7' outcome=keep data.item=A2-4 data.surface=colour data.head=$RU_SHA data.by=operator
case $T_ERR in *"surface"*"'colour'"*"output-format flag exit-code agent-rule other"*) pass "runtime/R140: and the refusal is the checker's own, naming the word and the surface field's words" ;; *) fail "runtime/R140: the surface refusal did not carry the checker's words: $T_ERR" ;; esac
ru_refused "runtime/R140: a ruling on a ticket, not a PR" -- kind=ruling subject='ticket:#7' outcome=keep data.item=A2-4 data.surface=flag data.head=$RU_SHA data.by=operator
ru_refused "runtime/R140: a ruling with no subject" -- kind=ruling outcome=keep data.item=A2-4 data.surface=flag data.head=$RU_SHA data.by=operator
ru_refused "runtime/R140: a ruling with no outcome" -- kind=ruling subject='pr:#7' data.item=A2-4 data.surface=flag data.head=$RU_SHA data.by=operator
for _ru_k in item surface head by; do
	set -- data.item=A2-4 data.surface=flag data.head=$RU_SHA data.by=operator
	_ru_args=
	for _ru_a in "$@"; do case $_ru_a in "data.$_ru_k="*) ;; *) _ru_args="$_ru_args $_ru_a" ;; esac; done
	# shellcheck disable=SC2086 # one data argument per word, on purpose
	ru_refused "runtime/R140: a ruling missing data.$_ru_k" -- kind=ruling subject='pr:#7' outcome=keep $_ru_args
done
grep -q '"kind":"ruling".*"by":"operator"' "$RU_T"/events/*.jsonl 2>/dev/null && pass "runtime/R140: the written ruling carries its fields" || fail "runtime/R140: no written ruling carries data.by"

# runtime/R141: the Axis-2 verdict's outward items, counted against data.outward.
ru_written "runtime/R141: an Axis-2 verdict with two outward items and their surfaces" -- kind=review.verdict subject='pr:#7' outcome=confirm data.axis=2 data.outward=2 data.outward_items=A2-4:exit-code,A2-6:other
ru_written "runtime/R141: an Axis-2 verdict with no outward item and no list" -- kind=review.verdict subject='pr:#7' outcome=pass data.axis=2 data.outward=0
ru_refused "runtime/R141: data.outward=2 with one outward_items entry" -- kind=review.verdict subject='pr:#7' outcome=confirm data.axis=2 data.outward=2 data.outward_items=A2-4:exit-code
ru_refused "runtime/R141: data.outward=1 with two outward_items entries" -- kind=review.verdict subject='pr:#7' outcome=confirm data.axis=2 data.outward=1 data.outward_items=A2-4:exit-code,A2-6:flag
ru_refused "runtime/R141: an entry that reads 'A2-4 exit-code'" -- kind=review.verdict subject='pr:#7' outcome=confirm data.axis=2 data.outward=1 'data.outward_items=A2-4 exit-code'
ru_refused "runtime/R141: an entry whose surface is no vocabulary word" -- kind=review.verdict subject='pr:#7' outcome=confirm data.axis=2 data.outward=1 data.outward_items=A2-4:colour
ru_refused "runtime/R141: an outward_items list with no data.outward beside it" -- kind=review.verdict subject='pr:#7' outcome=confirm data.axis=2 data.outward_items=A2-4:flag
ru_refused "runtime/R141: a list on an Axis-1 verdict" -- kind=review.verdict subject='pr:#7' outcome=pass data.axis=1 data.outward=1 data.outward_items=A2-4:flag
# The release tells a consumer how to take it: the trace's new kind and the
# verdict's new field, the vocabulary's surface field, and /review-pr's text.
_ru_upd=$(awk '/^\*\*Arriving from 0\.122\.0 or older/ { on = 1 } on && /^$/ { exit } on' "$KIT/UPDATING.md" | tr '\n' ' ')
case $_ru_upd in *'`ruling`'*'`data.outward_items`'*'VOCAB_SURFACE='*'/review-pr'*) pass "UPDATING.md's 0.123.0 entry names the ruling kind, data.outward_items, VOCAB_SURFACE and /review-pr" ;; *) fail "UPDATING.md has no 'Arriving from 0.122.0 or older' entry naming ruling, data.outward_items, VOCAB_SURFACE and /review-pr" ;; esac


# ---------------------------------------------------------------------------
banner "47. A detached review's events name its own run, with the iteration as their parent (T-207)"
# ---------------------------------------------------------------------------
# PR #1087: /pr-iterate's re-reviewer began its review-pr run detached, as
# ADR-0031 says, and its lines named the iteration's run — the trace read the
# review as part of the iteration, and /retro could not tell the two apart.
# A line that names its run by TRACE_RUN took no parent at all, so even a
# re-reviewer that carried its run on every line left the edge to its
# iteration out. A registered run knows the run it was begun under: a line
# naming it by TRACE_RUN, with no TRACE_PARENT of its own, takes that parent
# from the run's registry entry. The iteration's own lines keep its run.
t_repo
DR_REPO=$REPO
mkdir -p "$DR_REPO/scripts"
cp "$TRACE" "$DR_REPO/scripts/trace.sh"
t_commit "$DR_REPO" "chore: carry the trace script" >/dev/null
DR="$SCRATCH/detached-review-t207"; DRON=$(policy "$DR")
# dr_run [NAME=value …] <trace.sh args…> — one session, one checkout, the
# leading assignments exported; the suite's own run cleared first.
dr_run() {
	(
		cd "$DR_REPO" || exit 2
		unset TRACE_RUN TRACE_PARENT
		export TRACE_CONFIG="$DRON" TRACE_SESSION=dr-one
		while case ${1:-} in [A-Z]*=*) true ;; *) false ;; esac; do
			export "$1"
			shift
		done
		exec sh scripts/trace.sh "$@"
	)
}
# dr_line <kind> <reason> — the one event of that kind and reason.
dr_line() { grep -F "\"kind\":\"$1\"" "$DR/events/$TODAY.jsonl" | grep -F "\"reason\":\"$2\""; }
DR_ITER=$(dr_run begin pr-iterate subject=pr:#1087 2>/dev/null)
DR_REVIEW=$(dr_run begin --detached review-pr subject=pr:#1087 2>/dev/null)
dr_run TRACE_RUN="$DR_REVIEW" emit kind=review.verdict subject=pr:#1087 outcome=pass data.axis=1 data.lenses=1 reason=the-review 2>/dev/null
_dr=$(dr_line review.verdict the-review)
case $_dr in *"\"run\":\"$DR_REVIEW\""*) pass "the detached review's line names its own run" ;; *) fail "the review's verdict does not name $DR_REVIEW: $_dr" ;; esac
case $_dr in *"\"parent\":\"$DR_ITER\""*) pass "and the iteration it was begun under as its parent" ;; *) fail "the review's verdict does not name the iteration $DR_ITER as its parent: $_dr" ;; esac
[ "$(dr_run TRACE_RUN="$DR_REVIEW" current 2>/dev/null)" = "$DR_REVIEW $DR_ITER" ] &&
	pass "current answers the review's run and its parent" || fail "current under the review's run: $(dr_run TRACE_RUN="$DR_REVIEW" current 2>&1)"
dr_run emit kind=finding.triage subject=pr:#1087 outcome=accepted data.source=local data.id=M-1 reason=the-iteration 2>/dev/null
_dr=$(dr_line finding.triage the-iteration)
case $_dr in *"\"run\":\"$DR_ITER\""*) pass "the iteration's own line keeps the iteration's run" ;; *) fail "the iteration's line does not name $DR_ITER: $_dr" ;; esac
case $_dr in *"$DR_REVIEW"*) fail "the iteration's line names the review's run: $_dr" ;; *) pass "and never the review's" ;; esac
# A parent the caller names still wins, and a run with no entry takes none.
dr_run TRACE_RUN="$DR_REVIEW" TRACE_PARENT= emit kind=review.verdict subject=pr:#1087 outcome=pass data.axis=1 data.lenses=1 reason=parent-said-none 2>/dev/null
_dr=$(dr_line review.verdict parent-said-none)
case $_dr in '') fail "no line was written for the TRACE_PARENT-empty case" ;; *'"parent"'*) fail "TRACE_PARENT set empty still took the entry's parent" ;; *) pass "TRACE_PARENT set empty is a caller saying it has none" ;; esac
DR_ELSEWHERE=$(dr_run id 2>/dev/null)
dr_run TRACE_RUN="$DR_ELSEWHERE" emit kind=review.verdict subject=pr:#1087 outcome=pass data.axis=1 data.lenses=1 reason=no-entry 2>/dev/null
_dr=$(dr_line review.verdict no-entry)
case $_dr in '') fail "no line was written for the no-entry case" ;; *'"parent"'*) fail "a run with no registry entry took a parent" ;; *) pass "a run with no registry entry takes no parent" ;; esac
# A TRACE_RUN off the run-id shape names no registry entry, whatever file a
# path built from it would reach: here `../x` would read $DR/x.
printf 'run=x\nparent=%s\n' "$DR_ITER" >"$DR/x"
case $(dr_run TRACE_RUN=../x current 2>/dev/null) in *"$DR_ITER"*) fail "a TRACE_RUN off the run-id shape read a parent through a path" ;; *) pass "a TRACE_RUN off the run-id shape takes no parent" ;; esac
rm -f "$DR/x"
t_exec dr_run end "$DR_REVIEW" outcome=ok reason=pass
expect_status 0 "the review ends its run by id"
t_exec dr_run end "$DR_ITER" outcome=ok
expect_status 0 "and the iteration its own"

# ---------------------------------------------------------------------------
banner "48. A stale stack run whose checkout was removed is closed by its id, stopped (T-222)"
# A run begun on a linked worktree's stack is registered with that checkout.
# Remove the worktree and nothing can reach the run: `end <run>` reads the
# caller's own stack, `end --unregistered` refuses a registered run, and the
# id stays on the removed checkout's stack file, so `runs` read it live for
# ever. `runs` now reads it stale once its checkout is gone, and `end --stale
# <run> reason=<text>` closes it from anywhere: one run.end, outcome=stopped,
# data.via=stale, its id off its stack file and its registry entry gone. A
# run whose checkout still exists is exit 2, nothing written.
t_repo
SR_REPO=$REPO
mkdir -p "$SR_REPO/scripts"
cp "$TRACE" "$SR_REPO/scripts/trace.sh"
t_commit "$SR_REPO" "chore: carry the trace script" >/dev/null
SR="$SCRATCH/stale-222"; SRON=$(policy "$SR")
# sr_in <dir> [NAME=value …] <trace.sh args…> — as ur_in, on this section's trace.
sr_in() {
	(
		cd "$1" || exit 2
		shift
		unset TRACE_RUN TRACE_PARENT
		export TRACE_CONFIG="$SRON"
		while case ${1:-} in [A-Z]*=*) true ;; *) false ;; esac; do
			export "$1"
			shift
		done
		exec sh scripts/trace.sh "$@"
	)
}
sr_snap() {
	(
		cd "$SR" || exit 0
		cat events/*.jsonl 2>/dev/null
		ls runs 2>/dev/null
		for _ss_f in current/*; do [ -f "$_ss_f" ] && { echo "$_ss_f"; cat "$_ss_f"; }; done
	) 2>/dev/null
}
sr_ends() { grep -h '"kind":"run.end"' "$SR"/events/*.jsonl 2>/dev/null | grep -cF "\"run\":\"$1\""; }
# sr_state <run> — the state `runs` prints for <run>.
sr_state() { sr_in "$SR_REPO" runs 2>/dev/null | awk -v r="$1" '$1 == r { print $3 }'; }
SR_WT="$SCRATCH/stale-wt"
git -C "$SR_REPO" worktree add -q "$SR_WT" -b stale-wt 2>/dev/null
SR_OUTER=$(sr_in "$SR_WT" TRACE_SESSION=sr-old begin implement 2>/dev/null)
SR_INNER=$(sr_in "$SR_WT" TRACE_SESSION=sr-old begin review-pr 2>/dev/null)
[ "$(sr_state "$SR_INNER")" = live ] && pass "fixture: a run begun in a linked worktree reads live while the worktree exists" ||
	fail "fixture: $SR_INNER reads '$(sr_state "$SR_INNER")' before its worktree is removed"
# sr_refused <label> <run> [<args>…] — exit 2 and the trace exactly as it was.
sr_refused() {
	_sr_label=$1
	shift
	_sr_before=$(sr_snap)
	t_exec sr_in "$SR_REPO" TRACE_SESSION=sr-now end --stale "$@"
	[ "$T_STATUS" = 2 ] && [ -z "$T_OUT" ] && [ "$(sr_snap)" = "$_sr_before" ] &&
		pass "$_sr_label: exit 2, nothing written" ||
		fail "$_sr_label: exit $T_STATUS, stdout '$T_OUT', stderr '$T_ERR', trace changed: $([ "$(sr_snap)" = "$_sr_before" ] && echo no || echo yes)"
}
sr_refused "a run whose linked worktree still exists" "$SR_INNER" reason=x
expect_said "still exists"
git -C "$SR_REPO" worktree remove --force "$SR_WT"
[ "$(sr_state "$SR_INNER")" = stale ] && [ "$(sr_state "$SR_OUTER")" = stale ] &&
	pass "runs reads a stack run stale once its checkout is removed, though its id is still on that checkout's stack" ||
	fail "after the worktree went, runs reads inner '$(sr_state "$SR_INNER")', outer '$(sr_state "$SR_OUTER")'"
case $(sr_in "$SR_REPO" runs "$SR_INNER" 2>/dev/null) in *state=stale*) pass "and runs <id> says state=stale" ;;
*) fail "runs $SR_INNER does not say state=stale" ;; esac
sr_refused "no reason" "$SR_INNER"
expect_said "reason"
sr_refused "an empty reason" "$SR_INNER" reason=
sr_refused "an outcome of the caller's own — the form sets it" "$SR_INNER" outcome=ok reason=x
sr_refused "a value no run id has the shape of" "not-a-run" reason=x
sr_refused "no run at all" reason=x
t_exec sr_in "$SR_REPO" TRACE_SESSION=sr-now end --stale "$SR_INNER" reason='its worktree was removed'
[ "$T_STATUS" = 0 ] && [ -z "$T_OUT" ] && pass "end --stale closes it from another checkout: exit 0, nothing on stdout" ||
	fail "end --stale on a removed checkout's run: exit $T_STATUS, stdout '$T_OUT', stderr '$T_ERR'"
[ "$(sr_ends "$SR_INNER")" = 1 ] && pass "and writes exactly one run.end for it" || fail "run.end lines for $SR_INNER: $(sr_ends "$SR_INNER")"
_sr_line=$(grep -h '"kind":"run.end"' "$SR"/events/*.jsonl | grep -F "\"run\":\"$SR_INNER\"")
case $_sr_line in *'"outcome":"stopped","reason":"its worktree was removed"'*) pass "outcome=stopped, with the reason given" ;;
*) fail "the run.end does not carry outcome=stopped and the reason: $_sr_line" ;; esac
case $_sr_line in *"\"run\":\"$SR_INNER\",\"parent\":\"$SR_OUTER\""*) pass "and the parent its registry entry named" ;;
*) fail "the run.end does not carry the parent $SR_OUTER: $_sr_line" ;; esac
case $_sr_line in *'"via":"stale"'*) pass "marked data.via=stale, so a reader tells it from an owner's end" ;;
*) fail "the run.end carries no data.via=stale: $_sr_line" ;; esac
[ ! -e "$SR/runs/$SR_INNER" ] && pass "its registry entry is gone" || fail "end --stale left the registry entry of $SR_INNER"
! cat "$SR"/current/*.runs 2>/dev/null | grep -qxF "$SR_INNER" && cat "$SR"/current/*.runs 2>/dev/null | grep -qxF "$SR_OUTER" &&
	pass "and its id left its stack file, the outer run's staying" || fail "the stack files after end --stale: $(cat "$SR"/current/*.runs 2>/dev/null | tr '\n' ' ')"
sr_refused "the same run again, now closed" "$SR_INNER" reason=again
if [ "$(id -u)" != 0 ]; then
	_sr_stk=$(grep -lxF "$SR_OUTER" "$SR"/current/*.runs | head -n 1)
	chmod 000 "$_sr_stk"
	sr_refused "a stack of the removed checkout that cannot be read — never read as 'not on it'" "$SR_OUTER" reason=x
	expect_said "cannot be read"
	chmod 600 "$_sr_stk"
else
	skip "running as root — chmod 000 denies no read, so the unreadable-stack case cannot be driven"
fi
expect_exit 0 "the outer run closes the same way" -- sr_in "$SR_REPO" end --stale "$SR_OUTER" reason='its worktree was removed'
[ -z "$(sr_in "$SR_REPO" runs 2>/dev/null)" ] && ! cat "$SR"/current/*.runs 2>/dev/null | grep -q . &&
	pass "runs lists neither, and no stack holds either" || fail "after both closes runs reads '$(sr_in "$SR_REPO" runs 2>/dev/null)'"
SR_LIVE=$(sr_in "$SR_REPO" TRACE_SESSION=sr-live begin implement 2>/dev/null)
sr_refused "a live run on the root checkout's stack" "$SR_LIVE" reason=x
expect_said "still exists"
SR_DET=$(sr_in "$SR_REPO" begin --detached dispatch 2>/dev/null)
sr_refused "a detached run — its owner ends it by id" "$SR_DET" reason=x
expect_said "is a detached run"
SR_PRE=$(sr_in "$SR_REPO" id)
sr_in "$SR_REPO" emit kind=run.start skill=retro run="$SR_PRE" 2>/dev/null
sr_refused "a run with no registry entry — end --unregistered's case" "$SR_PRE" reason=x
expect_said "has no open-run registry entry"
t_exec env TRACE_CONFIG="$OFF" sh "$SR_REPO/scripts/trace.sh" end --stale "$SR_LIVE" reason=x
[ "$T_STATUS" = 0 ] && [ -z "$T_OUT" ] && pass "unconfigured, it is the silent no-op every call is" ||
	fail "unconfigured end --stale: exit $T_STATUS, stdout '$T_OUT'"
t_exec sh "$TRACE"
case $T_ERR in *'trace.sh end --stale <run> reason=<text>'*) pass "the usage names end --stale" ;;
*) fail "the usage does not name 'trace.sh end --stale <run> reason=<text>': $T_ERR" ;; esac
sed -n '2,24p' "$TRACE" | grep -qF 'sh scripts/trace.sh end --stale <run> reason=<text>' &&
	pass "and so does the script's header" || fail "the header's command list does not name end --stale"
grep -F 'scripts/trace.sh' "$KIT/AGENTS.md" | grep -qF '`end --stale <run> reason=<text>`' &&
	pass "the root manual's trace row names it" || fail "AGENTS.md's trace row does not name \`end --stale <run> reason=<text>\`"

banner "The forward's edges: no program on PATH, a bare name, an empty forwarded path (T-238)"
# FE_BIN holds the few tools the forward line may run, and no agentic-sdlc.
FE_BIN="$SCRATCH/fe-bin"
mkdir -p "$FE_BIN"
for _fe_t in sh grep date od tr; do
	ln -s "$(command -v "$_fe_t")" "$FE_BIN/$_fe_t"
done
t_repo
FE_REPO=$REPO
mkdir -p "$FE_REPO/scripts"
cp "$TRACE" "$FE_REPO/scripts/trace.sh"
fe_policy() { printf "TRACE_DIR='%s'\n" "$1" >"$FE_REPO/scripts/trace.config.sh"; }
# fe_bare <PATH> <args…> — trace.sh by its bare name from inside scripts/, no
# TRACE_* set, so the policy is the one beside it.
fe_bare() {
	_fe_p=$1
	shift
	t_exec sh -c 'cd "$1" && _p=$2 && shift 2 &&
		exec env -u TRACE_CONFIG -u TRACE_DIR -u TRACE_QUIET -u TRACE_RUN PATH="$_p" sh trace.sh "$@"' \
		_ "$FE_REPO/scripts" "$_fe_p" "$@"
}
FE_NOTE='!  trace: unconfigured — set TRACE_DIR in scripts/trace.config.sh to record decisions; nothing was written.'

# runtime/R9 with no program: what the sh trace printed, the note and an id.
fe_policy ''
fe_bare "$FE_BIN" begin --detached agent-dispatch subject=pr:#1
FE_ONE=$T_OUT
[ "$T_STATUS" = 0 ] && [ "$T_ERR" = "$FE_NOTE" ] && pass "unconfigured, no program: begin --detached exits 0 and says the one note" ||
	fail "unconfigured, no program, begin --detached: exit $T_STATUS, stderr '$T_ERR'"
expect_exit 0 "runtime/R9: and prints one run id the check accepts" -- sh "$TRACE" id --check "$FE_ONE"
fe_bare "$FE_BIN" begin --detached agent-dispatch
[ -n "$T_OUT" ] && [ "$T_OUT" != "$FE_ONE" ] && pass "a second call prints another id" || fail "two calls printed '$FE_ONE' and '$T_OUT'"
t_exec env TRACE_DIR= TRACE_QUIET=1 PATH="$FE_BIN" sh "$TRACE" begin --detached agent-dispatch
[ "$T_STATUS" = 0 ] && [ -n "$T_OUT" ] && [ -z "$T_ERR" ] && pass "TRACE_QUIET=1 drops the note and keeps the id" ||
	fail "TRACE_QUIET=1: exit $T_STATUS, stdout '$T_OUT', stderr '$T_ERR'"
# A call that names no skill, which the program refuses, prints no id either.
for _fe_a in 'begin agent-dispatch' 'begin --detached' 'begin --detached subject=pr:#1' 'begin --detached -x' 'emit kind=note reason=x' 'emit --detached x'; do
	# shellcheck disable=SC2086
	fe_bare "$FE_BIN" $_fe_a
	[ "$T_STATUS" = 0 ] && [ -z "$T_OUT" ] && pass "$_fe_a stays the no-op: exit 0, nothing on stdout" ||
		fail "$_fe_a: exit $T_STATUS, stdout '$T_OUT'"
done
_fe_new=$(git -C "$FE_REPO" status --porcelain --ignored --untracked-files=all | grep -v -e ' scripts/trace\.sh$' -e ' scripts/trace\.config\.sh$')
[ -z "$_fe_new" ] && pass "and nothing is written" || fail "an unconfigured call with no program wrote: $_fe_new"

# The policy beside a bare name, TRACE_CONFIG unset: configured is configured.
FE_TD="$SCRATCH/fe-trace"
fe_policy "$FE_TD"
for _fe_a in 'begin implement' 'begin --detached implement' 'emit kind=note reason=x'; do
	# shellcheck disable=SC2086
	fe_bare "$FE_BIN" $_fe_a
	[ "$T_STATUS" = 127 ] && [ -z "$T_OUT" ] && case $T_ERR in *'not installed'*) true ;; *) false ;; esac &&
		pass "sh trace.sh $_fe_a, configured, no program: the install line, exit 127" ||
		fail "sh trace.sh $_fe_a, configured, no program: exit $T_STATUS, stdout '$T_OUT', stderr '$T_ERR'"
done
fe_bare "$PATH" emit kind=note reason=bare-name
[ "$T_STATUS" = 0 ] && grep -q 'bare-name' "$FE_TD"/events/*.jsonl && pass "and with the program, its event is written" ||
	fail "sh trace.sh emit with the program: exit $T_STATUS, stderr '$T_ERR'"

# An empty AGENTIC_SDLC_SCRIPT names no forward, so the program answers as it
# does with none: emit keeps the environment's context, never the policy's.
rm -rf "$FE_TD"
for _fe_a in 'emit kind=note reason=x' 'dir' 'begin implement'; do
	# shellcheck disable=SC2086
	t_exec env -u AGENTIC_SDLC_SCRIPT -u TRACE_DIR -u TRACE_QUIET TRACE_CONFIG="$FE_REPO/scripts/trace.config.sh" agentic-sdlc trace $_fe_a
	_fe_want="$T_STATUS|$T_OUT|$T_ERR"
	# shellcheck disable=SC2086
	t_exec env -u TRACE_DIR -u TRACE_QUIET AGENTIC_SDLC_SCRIPT= TRACE_CONFIG="$FE_REPO/scripts/trace.config.sh" agentic-sdlc trace $_fe_a
	[ "$T_STATUS|$T_OUT|$T_ERR" = "$_fe_want" ] && [ ! -e "$FE_TD" ] && pass "an empty AGENTIC_SDLC_SCRIPT is an unset one: trace $_fe_a" ||
		fail "trace $_fe_a with an empty AGENTIC_SDLC_SCRIPT gave '$T_STATUS|$T_OUT|$T_ERR', unset gives '$_fe_want'"
done

t_done "trace script"
