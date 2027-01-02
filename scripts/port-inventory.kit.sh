#!/bin/sh
# scripts/port-inventory.kit.sh — hold the port inventory to the tree
# (PRD-18, port/R7 and port/R8; T-113).
#
# The port inventory, scripts/port-inventory.kit.txt, lists every sh tool the
# kit ships with its wave and its state, `sh` or `rust`: where the port of the
# kit's tools into the agentic-sdlc program stands. This checker reads it
# against the tree at <root> (the kit's root when none is given) and prints one
# line per finding, sorted:
#
#   unlisted: <path>   a tool the discovery rule finds and no line names
#   sh-body: <path>    a line says `rust`, and the file is not the forward
#   stale: <path>      a line names a file that is not in the tree
#   bad-row: <n>       line <n> is not `<path> <1-6|keep> <sh|rust>`, names a
#                      path an earlier line named, or reads `keep rust`
#
# Exit 0 when it printed nothing, 1 when it printed a finding, 2 a caller
# error: no inventory at <root>, or <root> not the top of a git work tree.
#
# THE DISCOVERY RULE: every file git lists at <root> (tracked, or untracked and
# not ignored) named `*.sh` or under `.githooks/`, minus `tests/`, `worktree/`,
# `*.config.sh`, `*.example` and `*.template.sh` — suites, policy files and
# templates are not tools.
#
# THE FORWARD (operator, 2026-12-15, Q5): a ported tool's file is a shebang,
# comments and blanks, and ONE code line —
#   command -v agentic-sdlc >/dev/null 2>&1 || { echo "x <stem>: the
#   agentic-sdlc program is not installed — install it with the kit's
#   install.sh (UPDATING.md)" >&2; exit 127; }; AGENTIC_SDLC_SCRIPT=$0 exec
#   agentic-sdlc <subcommand> "$@"
# on one line, where <stem> is the file name minus `.sh` and <subcommand> is
# <stem> with its dots turned into hyphens.
#
# THE TRACE'S FORWARD (operator, 2026-12-27, T-119): `scripts/trace.sh`
# keeps its data tables above the forward line — each code line before it a
# one-line assignment of a literal, single-quoted or a bare word with no
# expansion, which runs nothing — and its forward line opens with the one
# carve-out a hook needs: `begin` or `emit` on a trace nobody configured stays
# the silent no-op it was, exit 0, with no program on PATH, save the run id
# `begin --detached <skill>` prints there (T-238, runtime/R9); a configured one
# hands over a kind table that names the gap, for a program built before the
# port, which would lose the event in silence (T-239). That prefix is
# held byte for byte below (PI_TRACE_HOOK); any other text, or a function,
# is an sh body.
#
# THE COMMIT GATE'S FORWARD (T-134): `.githooks/commit-msg` runs in git's
# hands, where any status but 0 stops a commit, so its one line refuses on the
# program's exit 1 alone and lets a commit through, said on stderr, when the
# program is absent or could not run the gate. Held byte for byte (PI_COMMIT).
#
# A HOOK'S FORWARD (T-127): a file under `.githooks/` or an adapter's `hooks/`
# is a tool's forward, and may keep ONE line above it, the agent-harness marker
# list other suites read from the hook's file: `agent_markers='<names>'`, a
# literal that runs nothing. Any other assignment is an sh body.
#
# A TRACE HOOK'S FORWARD (T-128): the five hooks of an adapter that only
# record — session-start, session-end, subagent-stop, tool-pre, tool-post —
# run in the agent harness's hands, where exit 2 blocks the session and is also
# a program's answer to a command it does not know. So their one line ends on
# the program's status, save that a 2 is said, naming the reinstall, and turned
# into 1. Held byte for byte; the guards beside them keep the tool's forward.
#
# A LIBRARY'S FORWARD (Q2, Q3): a `*.lib.sh` is sourced, so it stays a
# sourceable file. Each code line is either one function forward —
#   <fn>() { command -v agentic-sdlc >/dev/null 2>&1 || { echo "x <stem>: …
#   (UPDATING.md)" >&2; return 127; }; agentic-sdlc <subcommand> <fn> "$@"; }
# — or a one-line assignment that runs no command: its value one shell word
# of single-quoted, double-quoted and bare parts, with no `;`, `&`, `|`,
# redirection, blank or second word outside quotes, and, outside single
# quotes, no backquote and no `$(` but arithmetic `$((`. These are the
# patterns the requirement library keeps as data.
#
# THE TIER RESOLVER'S FORWARD (T-126): `scripts/agents.lib.sh` is both sourced
# and run, and its functions pass the program what their caller may have set
# without exporting and keep what it answered. A function line is then the
# guard and steps joined by `;`, `&&` or `||`: exactly one asks the program,
# `AGENTIC_SDLC_SCRIPT= agentic-sdlc agents-lib <fn>` with its arguments, bare
# or as `<name>=$(<name>=<value> … <ask>)`; every other one is an assignment
# that runs no command, `[ -z "$<name>" ]`, `set --` of a status, `printf
# '%s\n' "$<name>"` or `return`. The one run line comes last, the tool's
# forward behind the test of whether the file was sourced. Any other text is an
# sh body.
#
# Kit-only: bootstrap.sh's KIT_ONLY list deletes it. Its suite is
# tests/port-inventory.test.sh.
#
# Usage: sh scripts/port-inventory.kit.sh [<root>]

set -u
export LC_ALL=C

say() { echo "x port-inventory: $*" >&2; }

[ $# -le 1 ] || {
	say "usage: sh scripts/port-inventory.kit.sh [<root>]"
	exit 2
}
root=${1:-$(dirname "$0")/..}
root=$(cd "$root" 2>/dev/null && pwd -P) || {
	say "'${1:-}' is no directory"
	exit 2
}
top=$(git -C "$root" rev-parse --show-toplevel 2>/dev/null) &&
	[ "$(cd "$top" && pwd -P)" = "$root" ] || {
	say "$root is not the top of a git work tree"
	exit 2
}
inv=$root/scripts/port-inventory.kit.txt
[ -f "$inv" ] || {
	say "no inventory at $inv"
	exit 2
}

found=$(mktemp) || exit 2
trap 'rm -f "$found"' EXIT

# The rows: `bad-row:` findings, and `row <path> <state>` per good one, and
# `named <path>` for every line that names a path at all, good or bad — a bad
# line is reported as itself, never again as an unlisted tool.
rows=$(awk '
	/^[ \t]*(#|$)/ { next }
	{
		if (NF >= 1) print "named " $1
		ok = NF == 3 && $2 ~ /^([1-6]|keep)$/ && $3 ~ /^(sh|rust)$/ && !($2 == "keep" && $3 == "rust") && !($1 in seen)
		if (NF >= 1) seen[$1] = 1
		if (ok) print "row " $1 " " $3
		else print "bad-row: " NR
	}
' "$inv")
printf '%s\n' "$rows" | grep '^bad-row: ' >>"$found"

# is_named <path> — 0 when some inventory line names it.
named=$(printf '%s\n' "$rows" | sed -n 's/^named //p')
is_named() { printf '%s\n' "$named" | grep -qxF -- "$1"; }

# The discovered tools: unlisted unless named.
git -C "$root" ls-files --cached --others --exclude-standard |
	grep -E '(\.sh$|^\.githooks/[^/]+$)' |
	grep -vE '^(tests|worktree)/|\.config\.sh$|\.example$|\.template\.sh$' |
	sort -u |
	while IFS= read -r p; do
		[ -f "$root/$p" ] || continue
		is_named "$p" || echo "unlisted: $p"
	done >>"$found"

# The trace's carve-out, the text its forward line opens with.
PI_TRACE_HOOK='case ${1-} in begin|emit) if [ -z "${TRACE_DIR-}" ] && { [ -n "${TRACE_DIR+x}" ] || ! grep -Eq "^[[:space:]]*TRACE_DIR=['"'"'\"]?[^'"'"'\" ]" "${TRACE_CONFIG:-${0%${0##*/}}trace.config.sh}" 2>/dev/null; }; then command -v agentic-sdlc >/dev/null 2>&1 || { [ "${TRACE_QUIET-}" = 1 ] || echo "!  trace: unconfigured — set TRACE_DIR in scripts/trace.config.sh to record decisions; nothing was written." >&2; case $1:${2-}:${3-} in begin:--detached:|begin:--detached:-*|begin:--detached:*=*) ;; begin:--detached:*) echo "$(date -u "+$TRACE_RUN_STAMP")-$$-$(od -An -N4 -tx1 /dev/urandom | tr -d '"'"' \n'"'"')" ;; esac; exit 0; }; else export TRACE_KINDS="none — the agentic-sdlc program on PATH is older than this trace.sh, so nothing was written; reinstall it with the kit'"'"'s install.sh (UPDATING.md)"; fi ;; esac; '

# The commit gate's forward line.
PI_COMMIT='command -v agentic-sdlc >/dev/null 2>&1 || { echo "!  commit-msg: the agentic-sdlc program is not installed, so this commit was not judged — install it with the kit'"'"'s install.sh (UPDATING.md)" >&2; exit 0; }; said=$(TRACE_QUIET=1 TRACE_CONFIG=${TRACE_CONFIG:-$(ls scripts/trace.kit.config.sh 2>/dev/null)} agentic-sdlc commit-msg "$@" 2>&1); rc=$?; case $rc in 0 | 1) ;; *) said="!  commit-msg: the agentic-sdlc program on PATH could not run the commit gate (exit $rc), so this commit was not judged — reinstall it with the kit'"'"'s install.sh (UPDATING.md)"; rc=0 ;; esac; [ -z "$said" ] || printf '"'"'%s\n'"'"' "$said" >&2; exit $rc'

# is_forward <path> — 0 when the file at <path> is the forward its name asks.
is_forward() {
	_stem=$(basename "$1")
	_stem=${_stem%.sh}
	_sub=$(printf '%s' "$_stem" | tr . -)
	_note="echo \"x $_stem: the agentic-sdlc program is not installed — install it with the kit's install.sh (UPDATING.md)\" >&2"
	_guard="command -v agentic-sdlc >/dev/null 2>&1 || { $_note;"
	_pre=
	case $1 in
	scripts/agents.lib.sh) _lib=4 ;;
	*.lib.sh) _lib=1 ;;
	scripts/trace.sh) _lib=2 _pre=$PI_TRACE_HOOK ;;
	.githooks/* | adapters/*/hooks/*) _lib=3 ;;
	*) _lib=0 ;;
	esac
	_tool="$_pre$_guard exit 127; }; AGENTIC_SDLC_SCRIPT=\$0 exec agentic-sdlc $_sub \"\$@\""
	case $1 in
	.githooks/commit-msg) _tool=$PI_COMMIT ;;
	scripts/agents.lib.sh)
		_tool="case \${ZSH_EVAL_CONTEXT-} in *:file | *:file:*) ;; *) case \$0 in */$_stem.sh | $_stem.sh) $_tool ;; esac ;; esac"
		;;
	adapters/*/hooks/session-start.sh | adapters/*/hooks/session-end.sh | adapters/*/hooks/subagent-stop.sh | adapters/*/hooks/tool-pre.sh | adapters/*/hooks/tool-post.sh)
		_lib=0
		_tool="$_guard exit 127; }; AGENTIC_SDLC_SCRIPT=\$0 agentic-sdlc $_sub \"\$@\"; rc=\$?; [ \"\$rc\" != 2 ] || { echo \"x $_stem: the agentic-sdlc program on PATH is older than this hook, so nothing was recorded — reinstall it with the kit's install.sh (UPDATING.md)\" >&2; exit 1; }; exit \"\$rc\""
		;;
	esac
	PI_TOOL="$_tool" \
		PI_FN_HEAD="$_guard return 127; }; agentic-sdlc $_sub " \
		PI_FN_GUARD="$_guard return 127; }; " PI_ASK="AGENTIC_SDLC_SCRIPT= agentic-sdlc $_sub " \
		PI_WORD="^('[^']*'|\"[^\"]*\"|[^ \t;&|<>'\"()\\\\]+)*\$" \
		awk -v lib="$_lib" '
		# an_ask <step> <fn> — the step is the one call of the program
		function an_ask(step, fn, at, before, rest) {
			if (!(at = index(step, ENVIRON["PI_ASK"] fn))) return 0
			before = substr(step, 1, at - 1)
			rest = substr(step, at + length(ENVIRON["PI_ASK"] fn))
			if (before == "") return rest == "" || rest == " \"$@\""
			return before ~ /^[A-Za-z_][A-Za-z0-9_]*=[$][(]([A-Za-z_][A-Za-z0-9_]*=([$][A-Za-z_][A-Za-z0-9_]*|[$][{][A-Za-z_][A-Za-z0-9_]*-[}])? )*$/ &&
				(rest == ")" || rest == " \"$@\")" || rest == " \"${1-}\")")
		}
		# keeps <step> — the step runs nothing: it keeps or gives an answer
		function keeps(step) {
			return step ~ /^[A-Za-z_][A-Za-z0-9_]*=([$][{][^{}`()]*[}]|[A-Za-z0-9_]*)( [A-Za-z_][A-Za-z0-9_]*=([$][{][^{}`()]*[}]|[A-Za-z0-9_]*))*$/ ||
				step ~ /^\[ -z "[$][A-Za-z_][A-Za-z0-9_]*" \]$/ || step ~ /^set -- ([0-9]+|[$][?])$/ ||
				step ~ /^printf \047%s\\n\047 "[$][A-Za-z_][A-Za-z0-9_]*"$/ || step ~ /^return( "[$]1")?$/
		}
		/^[ \t]*(#|$)/ { next }
		{ code++ }
		lib == 0 { if ($0 != ENVIRON["PI_TOOL"]) bad = 1; next }
		# the trace: literal tables, then the forward as its last code line
		lib == 2 {
			if (last != "" && last !~ /^[A-Z_][A-Z0-9_]*=(\047[^\047]*\047|[A-Za-z0-9_.:\/-]*)$/) bad = 1
			last = $0
			next
		}
		# a hook: at most its marker list, then the forward as its last line
		lib == 3 {
			if (last != "" && (code != 2 || last !~ /^agent_markers=\047[A-Z_]+( [A-Z_]+)*\047$/)) bad = 1
			last = $0
			next
		}
		lib == 4 {
			last = $0
			if ($0 == ENVIRON["PI_TOOL"]) { runs++; next }
			if (match($0, /^[A-Za-z_][A-Za-z0-9_]*[(][)] [{] /)) {
				fn = substr($0, 1, index($0, "(") - 1)
				head = fn "() { " ENVIRON["PI_FN_GUARD"]
				if (substr($0, 1, length(head)) != head || $0 !~ /; [}]$/) { bad = 1; next }
				body = substr($0, length(head) + 1)
				n = split(substr(body, 1, length(body) - 3), steps, / *(;|&&|[|][|]) */)
				asks = 0
				for (i = 1; i <= n; i++) {
					if (an_ask(steps[i], fn)) asks++
					else if (!keeps(steps[i])) bad = 1
				}
				if (asks != 1) bad = 1
				next
			}
		}
		# an assignment that runs no command: its value is one shell word of
		# single-quoted, double-quoted and bare parts, arithmetic `$((…))`
		# read as a digit; outside single quotes, no `$(` and no backquote
		/^[A-Za-z_][A-Za-z0-9_]*=/ {
			v = substr($0, index($0, "=") + 1)
			while (match(v, /[$][(][(][^()]*[)][)]/)) v = substr(v, 1, RSTART - 1) "0" substr(v, RSTART + RLENGTH)
			if (v !~ ENVIRON["PI_WORD"]) { bad = 1; next }
			# one pass, left to right: a single-quoted part runs nothing, and
			# a double-quoted or bare part runs nothing only with no `$(` and
			# no backquote — a quote inside the other kind is a literal
			while (v != "") {
				c = substr(v, 1, 1)
				if (c == "\047" || c == "\"") {
					e = index(substr(v, 2), c)
					part = substr(v, 2, e - 1)
					v = substr(v, e + 2)
				} else {
					match(v, /^[^\047"]+/)
					part = substr(v, 1, RLENGTH)
					v = substr(v, RLENGTH + 1)
				}
				if (c != "\047" && (index(part, "`") || index(part, "$("))) bad = 1
			}
			next
		}
		# a function forward under its own name
		match($0, /^[A-Za-z_][A-Za-z0-9_]*[(][)] [{] /) {
			fn = substr($0, 1, index($0, "(") - 1)
			if ($0 != fn "() { " ENVIRON["PI_FN_HEAD"] fn " \"$@\"; }") bad = 1
			next
		}
		{ bad = 1 }
		END {
			if (lib >= 2 && last != ENVIRON["PI_TOOL"]) bad = 1
			if (lib == 4 && runs != 1) bad = 1
			exit (bad || (lib == 0 && code != 1)) ? 1 : 0
		}
	' "$root/$1"
}

printf '%s\n' "$rows" | sed -n 's/^row //p' | while read -r p state; do
	if [ ! -f "$root/$p" ]; then
		echo "stale: $p"
	elif [ "$state" = rust ] && ! is_forward "$p"; then
		echo "sh-body: $p"
	fi
done >>"$found"

[ -s "$found" ] || exit 0
sort "$found"
exit 1
