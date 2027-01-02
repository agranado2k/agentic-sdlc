#!/bin/sh
# agentic-sdlc — one-shot bootstrap.
#
# Run this ONCE, immediately after creating your repo from the template. It
# personalizes the kit, wires the git hook, tells you what to do next, and then
# deletes itself. It commits nothing: the first commit of your project is yours
# to read and to sign.
#
# Usage:
#   sh bootstrap.sh                          # prompts for the values
#   sh bootstrap.sh "My Project"             # name as an argument
#   sh bootstrap.sh "My Project" "One line." # name + description
#
# Options (they may appear anywhere among the arguments):
#   --with-dogfood   take the optional /dogfood skill
#   --no-dogfood     skip it
# Without either flag the script asks, once, on a terminal; with no terminal to
# ask on it skips. See the F6 block below for why skip is the safe default.
#   --with-agents    map the capability tiers (needs a terminal to ask on)
#   --no-agents      skip that question
#   --with-trace     trace the chain's decisions under .trace/ — unattended
#   --no-trace       leave the trace off
# The trace question is asked on a terminal and, with none, left off — and the
# next-steps text says it was not asked. See THE TRACE block below.
#
# POSIX sh, git only. No node, no package manager — the kit's core is
# language-agnostic, and bootstrap runs before your project has a toolchain.

set -eu

die() {
	echo "bootstrap: $*" >&2
	exit 1
}

# The double-brace MARK, assembled from two variables so this script never
# contains a literal one.
#
# `scripts/check.sh` scans every file in the tree for a surviving mark and
# exempts only `*.template` sources — deliberately, because a gate blind to its
# own tooling is not a gate, and check.sh spells its own pattern out of
# variables for exactly this reason. Now that the kit repo is itself
# bootstrapped (docs/adr/0001-the-kit-self-hosts-its-own-constitution.md), that
# scan runs over THIS file too, so the kit-authoring scripts that have to NAME
# the mark spell it the same way rather than carving an exemption into a
# shared-layer file every consumer also receives.
ob='{'
cb='}'
# mark <NAME> — the placeholder as it appears in a template, e.g. PROJECT_NAME.
mark() { printf '%s%s%s%s%s' "$ob" "$ob" "$1" "$cb" "$cb"; }

# --- single-source constants both arms share --------------------------------
# The new-project arm (F6/K4/K7 below) and the adopt arm (F13) write the same
# bytes in several places. One definition each, or the two arms drift the day
# one of them is edited alone.
#
# `|` as the sed delimiter, and the values are escaped for it plus `&` and `\`.
esc() {
	printf '%s' "$1" | sed -e 's/[\\&|]/\\&/g'
}
# The vocabulary file is JavaScript, and the name lands inside a double-quoted
# string literal there. Escape for JS first, then for sed — in that order, or
# the sed pass would escape the backslashes the JS pass just added.
esc_js() {
	printf '%s' "$1" | sed -e 's/["\\]/\\&/g'
}
# A shim's exact bytes: the gate's shim-invalid rule rejects anything else, so
# there is exactly one writer.
shim_body() {
	printf '%s\n%s\n' "<!-- Shim: the agent manual is $MANUAL. Edit that file, not this one. -->" "@$MANUAL"
}
# ============================================================================
# The declared optional set — the ONE place an optional skill is named.
# ----------------------------------------------------------------------------
# An optional skill is data. Each entry says what the skill is called, which
# files carry its marker pair and in what comment syntax, what a decline
# removes beyond the skill's two homes, and what to tell the human either
# way. Everything below this block — both arms' flag parsing, the question,
# the stamp-time marker filters, the decline's removals, the closing note —
# reads the set and never names a skill. The kit-only deletion list
# (KIT_ONLY, further down) is a separate set on purpose: those files are the
# kit's own and never a consumer's choice.
#
# The seam is in the stamper, not the gate (ADR-0001): the gate reads no
# policy about optional skills and only checks the tree it is given, so
# what a consumer receives for either answer is decided entirely here.
#
# OPTIONAL_SKILLS lists the entries; each is a group of `optional_<name>_`
# variables:
#   marker    the token in the skill's BEGIN/END marker pair
#   marked    the files carrying that pair, as <path>:<dialect>. A dialect is
#             the comment syntax the pair is written in: `md` for
#             `<!-- TOKEN:BEGIN -->`, `js` for `// TOKEN:BEGIN`
#   carries   paths that travel with the skill beyond .agents/skills/<name>
#             and its .claude/skills bridge: copied on an accept by the
#             adopt arm, removed on a decline by both
#   exempt    the gate-policy token the skill's marked block adds, so the
#             adopt arm can say when a kept policy file lacks it
#   prompt    the one question, asked by whichever arm runs
#   note_yes / note_no   what the answer meant, printed at the end
#
# WHY /dogfood IS OPTIONAL AND THE OTHERS ARE NOT. Every other skill works on
# the day the repo is created — they operate on specs, tickets, diffs,
# branches and worktrees, all of which a one-hour-old project already has.
# `/dogfood` operates on a RUNNING PRODUCT: it walks declared personas
# through a real user-facing surface. A project with no such surface would
# inherit a command it cannot run and a row on the manual's map pointing at
# it, which is the exact failure the docs gate exists to prevent one level
# up. The product article goes with it on a decline: it exists to hold the
# persona/surface declaration the skill reads, so on its own it would be an
# unfilled template nothing points at.
OPTIONAL_SKILLS="dogfood"
optional_dogfood_marker=DOGFOOD
optional_dogfood_marked="constitution/AGENTS.md.template:md scripts/docs-conformance/config.mjs:js"
optional_dogfood_carries="constitution/local-product.md.template"
optional_dogfood_exempt="docs/dogfood-reports/"
optional_dogfood_prompt='Include the /dogfood skill? Needs a runnable user-facing surface. [y/N] '
# Plain strings, not heredocs: bash 3.2 (macOS's /bin/sh) misparses a heredoc
# inside $( ) when its body carries an apostrophe.
optional_dogfood_note_yes="/dogfood is in place, and it does NOT work yet. It walks your personas through
your real user-facing surface, and both of those are yours to declare: fill in
the DOGFOOD DECLARATION in constitution/local-product.md.template, drop the
.template suffix, and point AGENTS.md's article layer at it — the same three
steps as the other two local articles. Until then the skill stops and says so,
which is the correct behaviour: a guessed persona produces a report about a
user who does not exist."
optional_dogfood_note_no="/dogfood was NOT taken — it needs a runnable user-facing surface, and the
default is to skip. Nothing is lost: copy .agents/skills/dogfood/ and
constitution/local-product.md.template out of the kit on the day you have one,
and add a row for it to AGENTS.md's quick reference."

# --- reading the set ---------------------------------------------------------
# An entry's name is its skill directory, which may carry a hyphen; in a
# variable name the hyphen folds to an underscore, the same fold the tier
# resolver applies to a domain token. `dogfood` has none; a second optional
# skill's ticket owns the fixture that exercises the fold.
opt_var() { printf '%s' "$1" | tr '-' '_'; }
# opt_field <name> <field> — one field of an entry; empty when unset.
opt_field() { eval "printf '%s' \"\${optional_$(opt_var "$1")_$2:-}\""; }
# opt_in_set <name> — 0 when <name> is an optional skill.
opt_in_set() {
	for _ois in $OPTIONAL_SKILLS; do [ "$_ois" = "$1" ] && return 0; done
	return 1
}
# The answer per skill: ask | yes | no. Both arms resolve it the same way.
opt_choice() { eval "printf '%s' \"\${optional_choice_$(opt_var "$1"):-ask}\""; }
opt_set_choice() { eval "optional_choice_$(opt_var "$1")=\$2"; }
# opt_declined <name> — 0 when <name> is optional and not accepted.
opt_declined() { opt_in_set "$1" && [ "$(opt_choice "$1")" != yes ]; }
# opt_flag <arg> — takes --with-<name> / --no-<name> for a skill in the set;
# 1 for anything else, so a typo'd flag dies instead of becoming a name.
opt_flag() {
	case "$1" in
	--with-*) _n=${1#--with-} _c=yes ;;
	--no-*) _n=${1#--no-} _c=no ;;
	*) return 1 ;;
	esac
	opt_in_set "$_n" || return 1
	opt_set_choice "$_n" "$_c"
}
# opt_usage → "[--with-x|--no-x]"; opt_supported → "--with-x, --no-x".
opt_usage() {
	_u=""
	for _o in $OPTIONAL_SKILLS; do _u="$_u${_u:+ }[--with-$_o|--no-$_o]"; done
	printf '%s' "$_u"
}
opt_supported() {
	_u=""
	for _o in $OPTIONAL_SKILLS; do _u="$_u${_u:+, }--with-$_o, --no-$_o"; done
	printf '%s' "$_u"
}
# opt_marked_files — every marked path in the set, once each.
opt_marked_files() {
	for _o in $OPTIONAL_SKILLS; do
		for _m in $(opt_field "$_o" marked); do printf '%s\n' "${_m%:*}"; done
	done | sort -u
}

# opt_decide <kit-tree> <what it is> — resolve every `ask`. ONE QUESTION, and
# only when there is somebody to ask: with no terminal the answer is SKIP,
# because the two mistakes are not symmetric — a project that skipped a skill
# copies it back out of the kit in a minute, while a project that took it
# silently carries a dead command until someone notices. A yes the tree
# cannot honour (somebody pruned the skill before running) falls back to no
# and says so, rather than stamping rows for a skill that is not there.
opt_decide() {
	for _o in $OPTIONAL_SKILLS; do
		if [ "$(opt_choice "$_o")" = ask ]; then
			if [ -t 0 ]; then
				printf %s "$(opt_field "$_o" prompt)"
				read -r _ans || _ans=""
				case "$_ans" in
				[Yy] | [Yy][Ee][Ss]) opt_set_choice "$_o" yes ;;
				*) opt_set_choice "$_o" no ;;
				esac
			else
				opt_set_choice "$_o" no
			fi
		fi
		if [ "$(opt_choice "$_o")" = yes ] && [ ! -f "$1/.agents/skills/$_o/SKILL.md" ]; then
			echo "  note: /$_o was requested but $2 does not carry .agents/skills/$_o/ — skipping it" >&2
			opt_set_choice "$_o" no
		fi
	done
}

# ============================================================================
# THE AGENT ROSTER — which agent harness and which model runs each tier
# ----------------------------------------------------------------------------
# scripts/agents.config.sh ships EMPTY and will keep shipping empty: the kit
# names no model, because model identifiers rot on a vendor's schedule and a
# kit that shipped one would be shipping a standing instruction with a timer on
# it. That principle is about what the KIT asserts, and this prompt asserts
# nothing — it ASKS, and writes down the operator's own answer. The file still
# arrives empty in the tarball; the person running bootstrap fills it, at the
# one moment they are already answering questions about their project.
#
# WHAT THIS WILL NOT DO: suggest a model id. Not a default, not a menu, not an
# example that could be pasted. The operator types identifiers their own
# account can actually invoke, which is the only source that is ever right —
# and a suggestion here would rot in the worst possible place, inside the
# prompt of the tool that exists to prevent exactly that.
# tests/agent-roster.test.sh holds this file to carrying no model id.
#
# IT DOES NOT PROBE FOR AGENT CLIs EITHER, and that was a real decision rather
# than an oversight. A hardcoded list of vendor CLI names to look for on PATH
# is still the kit naming vendors' tools, which ADR-0005's second driver
# forbids in the same breath as model identifiers. The argument for it — a
# probe can only under-report, so it goes stale by finding nothing rather than
# by being wrong — is true and was not enough: the list would still be the kit
# asserting which agent harnesses exist in the world, and that assertion rots
# on somebody else's schedule.
#
# So the operator names their own, the same way they name their own models.
agents_choice=ask

# agents_flag <arg> — --with-agents / --no-agents. Tried BEFORE opt_flag, which
# dies on anything it does not recognise.
agents_flag() {
	case "$1" in
	--with-agents) agents_choice=yes ;;
	--no-agents) agents_choice=no ;;
	*) return 1 ;;
	esac
	return 0
}

# agents_set <file> <variable> <value> — fill ONE shipped-empty assignment.
#
# The pattern anchors on `^VAR=''`, so it can only ever rewrite the empty form
# the kit ships. A project that has already mapped a tier keeps its value:
# re-running bootstrap over a filled policy file is the operator's business to
# sort out, not something to do behind their back.
agents_set() {
	_as_file=$1 _as_var=$2 _as_val=$3
	grep -q "^$_as_var=''" "$_as_file" 2>/dev/null || return 0
	# `|` as the delimiter: the values reaching here are an agent-harness token
	# and a model id, both shape-checked before they are written, and the
	# trace wizard's literal `.trace` — no alphabet among them has a pipe.
	sed "s|^$_as_var=''|$_as_var='$_as_val'|" "$_as_file" >"$_as_file.tmp" &&
		mv "$_as_file.tmp" "$_as_file" || die "could not write $_as_file"
}

# agents_read_token <prompt> <alphabet-name> — one shape-checked answer.
#
# Sets _ar_val, empty when the operator pressed Enter. The checks are the same
# whitelists scripts/agents.lib.sh and scripts/agent-dispatch.sh apply, so a
# typo is refused here rather than read out of a worker three days later.
agents_read_token() {
	_ar_low='abcdefghijklmnopqrstuvwxyz'
	_ar_alnum='abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789'
	while :; do
		printf '%s' "$1"
		read -r _ar_val || _ar_val=""
		[ -z "$_ar_val" ] && return 0
		if [ "$2" = harness ]; then
			case "$_ar_val" in
			[!$_ar_low]* | *[!$_ar_low"0123456789"-]*)
				echo "    an agent harness token is lower-case letters, digits and hyphens." >&2
				continue
				;;
			esac
		else
			case "$_ar_val" in
			[!$_ar_alnum]* | *[!$_ar_alnum._:/-]*)
				echo "    that is not a model identifier — letters, digits and . _ - : / only." >&2
				continue
				;;
			esac
		fi
		return 0
	done
}

# ============================================================================
# THE TRACE — whether this project records its chain's decisions (#654)
# ----------------------------------------------------------------------------
# scripts/trace.config.sh ships EMPTY and keeps shipping empty: a trace is
# findings, reasons and token counts in plain text, private data the kit does
# not write unasked (the kit's ADR-0008, clause 2). But "off" inherited by
# silence is how a consumer ran a whole wave and recorded nothing, and found
# out after the merge. So bootstrap ASKS — one question, beside the roster's —
# and an answer of off is said again in the next-steps text, with how to
# reverse it. The default stays no: Enter is an answer, and the note says so.
#
# Unlike the roster, the answer needs no typing, so --with-trace is honoured
# unattended. A yes is written only where the ignore file already covers the
# directory: the new-project arm's .gitignore ships `.trace/`, an adopted
# repo's may not, and a trace written into a tracked tree is one `git add -A`
# away from being pushed.
trace_choice=ask
# trace_state — what the next-steps note reports: on | no | unasked | uncovered
# | missing (no policy file to write the answer into) | kept (the project's
# file was already filled, so nothing was asked).
trace_state=unasked

# trace_flag <arg> — --with-trace / --no-trace, tried beside agents_flag.
trace_flag() {
	case "$1" in
	--with-trace) trace_choice=yes ;;
	--no-trace) trace_choice=no ;;
	*) return 1 ;;
	esac
	return 0
}

# trace_wizard <path to trace.config.sh> — ask, then write.
trace_wizard() {
	_tw_file=$1
	if [ ! -f "$_tw_file" ]; then
		trace_state=missing
		return 0
	fi
	if ! grep -q "^TRACE_DIR=''" "$_tw_file" 2>/dev/null; then
		trace_state=kept
		return 0
	fi
	if [ "$trace_choice" = ask ]; then
		if [ ! -t 0 ]; then
			trace_state=unasked
			echo "  note: the trace question was not asked — no terminal; scripts/trace.config.sh keeps TRACE_DIR empty." >&2
			return 0
		fi
		echo ""
		echo "  The trace records the chain's decisions — the tier each ticket ran on,"
		echo "  every review finding and what became of it, what each run cost — as"
		echo "  plain text under .trace/ at the root checkout: gitignored, never pushed."
		echo "  /retro reads it after a wave; with it off, a wave leaves nothing to read."
		echo ""
		printf "Trace the chain's decisions locally, under .trace/? [y/N] "
		read -r _tw_ans || _tw_ans=""
		case "$_tw_ans" in
		[Yy] | [Yy][Ee][Ss]) trace_choice=yes ;;
		*) trace_choice=no ;;
		esac
	fi
	if [ "$trace_choice" = no ]; then
		trace_state=no
		return 0
	fi
	# The project's own .gitignore must be what covers it: a global excludes
	# file or .git/info/exclude ignores .trace/ on this machine only, and the
	# next clone would see the trace as untracked files waiting for a commit.
	# `-v` names the deciding line, a negation included, so a `!` there is
	# git saying the directory is NOT ignored. Both arms run inside a repo.
	if git check-ignore -v .trace/probe 2>/dev/null | grep -q '^\.gitignore:[0-9]*:[^!]'; then
		agents_set "$_tw_file" TRACE_DIR .trace
		trace_state=on
	else
		trace_state=uncovered
		echo "  note: a trace was asked for, but .gitignore does not cover .trace/ — TRACE_DIR was left empty." >&2
	fi
}

# trace_note — the next-steps paragraph: the decision, said either way.
trace_note() {
	case "$trace_state" in
	kept) return 0 ;;
	on)
		cat <<'EOF'

The trace is ON: scripts/trace.config.sh sets TRACE_DIR='.trace', so the
chain's decisions land in .trace/ at the root checkout — gitignored, never
pushed. /retro reads them after a wave; /housekeeping checks the setting.
EOF
		return 0
		;;
	no) _tn_why="you answered no" ;;
	uncovered) _tn_why=".gitignore does not cover .trace/ yet" ;;
	missing) _tn_why="scripts/trace.config.sh is missing" ;;
	*) _tn_why="the question was not asked: no terminal" ;;
	esac
	cat <<EOF

The trace is OFF — $_tn_why.
That is a day-one decision, not a default to inherit: with TRACE_DIR empty
every skill run records nothing, and /retro has no wave to read. To turn it
on, make sure .gitignore lists .trace/, then set TRACE_DIR='.trace' in
scripts/trace.config.sh. Off on purpose is fine — say so in docs/diary.md, so
the next session does not have to ask.
EOF
}

# agents_wizard <path to agents.config.sh> — ask, then write.
#
# NOT ASKING IS A WORKING STATE and the quiet default everywhere it matters:
# with no terminal, with --no-agents, or with the file already filled, this
# returns having changed nothing, and the project starts exactly where every
# project started before this existed — every tier unmapped, the resolver
# warning once, every spawn inheriting the session's own model.
agents_wizard() {
	_aw_file=$1
	[ -f "$_aw_file" ] || return 0
	[ "$agents_choice" = no ] && return 0

	# Same asymmetry opt_decide reasons from: a project that skipped the
	# question fills the file in a minute, while a project that answered it
	# silently carries a mapping nobody chose.
	#
	# A --with-agents that cannot be honoured says so rather than evaporating,
	# the way opt_decide reports a yes its tree cannot honour.
	if [ ! -t 0 ]; then
		[ "$agents_choice" = yes ] &&
			echo "  note: --with-agents needs a terminal to ask on; the roster was left empty." >&2
		return 0
	fi

	if [ "$agents_choice" = ask ]; then
		echo ""
		echo "  Capability tiers map work to models: planner (decomposition),"
		echo "  implementer (one ticket, test-first), mechanical (checkable, cheap),"
		echo "  reviewer (adversarial read of a finished diff — and it must NOT be"
		echo "  the model that implemented, or the review is theatre)."
		echo ""
		printf 'Map the four tiers to models now? Unmapped is a working state. [y/N] '
		read -r _aw_ans || _aw_ans=""
		case "$_aw_ans" in
		[Yy] | [Yy][Ee][Ss]) ;;
		*) return 0 ;;
		esac
	fi

	echo ""
	echo "  An AGENT HARNESS is the CLI a tier's model runs in. Naming one runs"
	echo "  that tier THERE — which is how a reviewer reaches a different vendor"
	echo "  than the implementer. Enter alone keeps a tier in whatever session is"
	echo "  already running, which is what every tier did before this existed."
	echo "  Both answers are yours: the kit names no agent harness and no model."
	echo ""

	_aw_declared=""
	for _aw_tier in $TIER_NAMES; do
		_aw_upper=$(printf '%s' "$_aw_tier" | tr 'a-z' 'A-Z')

		# A tier the project already mapped is not asked about at all. Asking
		# and then discarding the answer is worse than not asking: the operator
		# types a considered choice, nothing records it, and — before this
		# check — the agent harness they named was still added to
		# AGENT_HARNESSES, leaving a file that declared a harness no tier used.
		# The --adopt arm meets this on every run.
		if ! grep -q "^AGENT_TIER_$_aw_upper=''" "$_aw_file" 2>/dev/null; then
			echo "  $(printf '%-12s' "$_aw_tier") already mapped — left alone."
			continue
		fi

		agents_read_token "  $(printf '%-12s' "$_aw_tier") agent harness (Enter = this session): " harness
		_aw_h=$_ar_val
		agents_read_token "  $(printf '%-12s' "$_aw_tier") model id (Enter = leave unmapped): " model
		_aw_m=$_ar_val

		# An agent harness with no model is legal and means "that CLI's own
		# default" — but only when the operator named one. Both blank is a tier
		# deliberately left alone.
		[ -z "$_aw_h" ] && [ -z "$_aw_m" ] && continue

		if [ -n "$_aw_h" ]; then
			case " $_aw_declared " in
			*" $_aw_h "*) ;;
			*) _aw_declared="$_aw_declared${_aw_declared:+ }$_aw_h" ;;
			esac
			agents_set "$_aw_file" "AGENT_TIER_$_aw_upper" "$_aw_h:$_aw_m"
			eval "_aw_seen_$_aw_tier=\"\$_aw_h:\$_aw_m\""
		else
			agents_set "$_aw_file" "AGENT_TIER_$_aw_upper" "$_aw_m"
			eval "_aw_seen_$_aw_tier=\"\$_aw_m\""
		fi
	done

	[ -n "$_aw_declared" ] && agents_set "$_aw_file" "AGENT_HARNESSES" "$_aw_declared"

	# The one cross-check worth making here, because it is the one the kit
	# argues about out loud: a reviewer resolving to the same thing as the
	# implementer is an editorial pass wearing a second hat. Say so; do not
	# refuse it, because an operator may have exactly one model.
	_aw_i=$(eval "printf '%s' \"\${_aw_seen_implementer:-}\"")
	_aw_r=$(eval "printf '%s' \"\${_aw_seen_reviewer:-}\"")
	if [ -n "$_aw_i" ] && [ "$_aw_i" = "$_aw_r" ]; then
		echo ""
		echo "  note: reviewer and implementer resolve to the same thing ($_aw_i)."
		echo "        A review from the model that wrote the code shares its blind"
		echo "        spots. Map them apart in scripts/agents.config.sh when you can."
	fi

	if [ -n "$_aw_declared" ]; then
		echo ""
		echo "  You named these agent harnesses: $_aw_declared"
		echo "  Each still needs its invocation before anything can be dispatched:"
		for _aw_h in $_aw_declared; do
			_aw_hu=$(printf '%s' "$_aw_h" | tr 'a-z-' 'A-Z_')
			echo "    AGENT_HARNESS_${_aw_hu}_CMD='...  {model_flag} < {prompt_file}'"
			echo "    AGENT_HARNESS_${_aw_hu}_MODEL_FLAG='...  {model}'"
		done
		echo "  Those lines carry the autonomy flags a headless worker runs under, so"
		echo "  the kit will not write them for you. scripts/agents.config.sh says how,"
		echo "  and 'sh scripts/agent-dispatch.sh reviewer --prompt x --dry-run' checks"
		echo "  a wiring without spending a token."
	fi
	echo ""
}

# --- the marker pair ---------------------------------------------------------
# A marked file carries the skill's block between a matched pair of comment
# markers. The marker lines themselves ALWAYS go, so a project never inherits
# scaffolding it did not ask about; declined, the lines between them go too.
#
# opt_marks <dialect> <token> — the one dialect table: sets _mb and _me to
# the BEGIN and END marker lines as plain text.
opt_marks() {
	case "$1" in
	md) _mb="<!-- $2:BEGIN -->" _me="<!-- $2:END -->" ;;
	js) _mb="// $2:BEGIN" _me="// $2:END" ;;
	*) die "the optional set names an unknown marker dialect '$1'" ;;
	esac
}
# opt_marker_expr <choice> <dialect> <token> — the sed filter for one pair,
# the plain markers escaped for a sed address.
opt_marker_expr() {
	opt_marks "$2" "$3"
	_sb=$(printf '%s' "$_mb" | sed 's|/|\\/|g')
	_se=$(printf '%s' "$_me" | sed 's|/|\\/|g')
	if [ "$1" = yes ]; then
		printf '/%s/d;/%s/d' "$_sb" "$_se"
	else
		printf '/%s/,/%s/d' "$_sb" "$_se"
	fi
}
# opt_pair_check <file> <dialect> <token> — every BEGIN is followed by its
# END before the next BEGIN, and nothing is left open. 0 when the file
# carries the pair(s), 1 when it carries none; anything else dies naming the
# file and the line. A decline's RANGE delete would run to end-of-file on a
# lone or out-of-order BEGIN — a truncated file with exit 0, the
# silent-data-loss shape §11 exists for. A broken pair is one somebody
# edited; refuse loudly rather than guess which half they meant.
opt_pair_check() {
	opt_marks "$2" "$3"
	_verdict=$(awk -v b="$_mb" -v e="$_me" '
		index($0, b) { if (open) { print "broken: a second BEGIN at line " NR " before the END"; exit } open = 1; nb++; next }
		index($0, e) { if (!open) { print "broken: an END at line " NR " with no BEGIN before it"; exit } open = 0; ne++ }
		END { if (open) print "broken: the BEGIN at line " nb " has no END"; else print nb + 0 }
	' "$1")
	case "$_verdict" in
	broken:*) die "$1 carries a broken $3 marker pair (${_verdict#broken: }) — fix the pair before stamping" ;;
	0) return 1 ;;
	esac
	return 0
}
# opt_reject_marks <text> — a stamped value carrying a marker token would
# write a marker into the manual and break the pair the preflight just
# passed, so it is refused where '{{' is, before anything is stamped.
opt_reject_marks() {
	for _o in $OPTIONAL_SKILLS; do
		case "$1" in
		*"$(opt_field "$_o" marker):BEGIN"* | *"$(opt_field "$_o" marker):END"*)
			die "project name/description must not contain a $(opt_field "$_o" marker) marker." ;;
		esac
	done
}
# opt_preflight <tree> — every marked file present in <tree> carries its pairs
# whole, checked BEFORE anything is stamped or removed, so a refusal leaves
# the tree exactly as it found it.
opt_preflight() {
	for _o in $OPTIONAL_SKILLS; do
		for _m in $(opt_field "$_o" marked); do
			[ -f "$1/${_m%:*}" ] || continue
			opt_pair_check "$1/${_m%:*}" "${_m##*:}" "$(opt_field "$_o" marker)" || :
		done
	done
}
# opt_stamp <marked path> [file] — apply every pair a marked path carries, by
# the answers given, to [file] (default: the path itself) in place. The two
# arms stamp the same bytes; only where the file sits differs.
opt_stamp() {
	_t=${2:-$1}
	for _o in $OPTIONAL_SKILLS; do
		for _m in $(opt_field "$_o" marked); do
			[ "${_m%:*}" = "$1" ] || continue
			opt_pair_check "$_t" "${_m##*:}" "$(opt_field "$_o" marker)" || continue
			sed "$(opt_marker_expr "$(opt_choice "$_o")" "${_m##*:}" "$(opt_field "$_o" marker)")" "$_t" >"$_t.stamp" &&
				mv "$_t.stamp" "$_t" || die "stamping $_t failed"
		done
	done
}
# opt_decline — remove what every declined skill leaves behind. Exactly the
# way the kit-authoring files go: no archive, no `.disabled` suffix, no
# commented-out row. A skill that is half-present is worse than an absent one
# — the manual's map and the skills directory are supposed to be the same set,
# and the gate checks it. -L as well as -e: once the canonical dir is gone,
# the .claude/skills bridge is a dangling symlink, and a bare -e follows it
# to "no".
opt_decline() {
	for _o in $OPTIONAL_SKILLS; do
		opt_declined "$_o" || continue
		for _f in ".agents/skills/$_o" ".claude/skills/$_o" $(opt_field "$_o" carries); do
			if [ -e "$_f" ] || [ -L "$_f" ]; then
				rm -rf "$_f"
				echo "  removed $_f (/$_o not selected)"
			fi
		done
	done
}
# ============================================================================

TEMPLATE="constitution/AGENTS.md.template"
MANUAL="AGENTS.md"
# The manual is ONE file. AGENTS.md is the filename the agent-tool ecosystem has
# converged on, and the tools that read a differently-named file get a SHIM: one
# import line pointing at the manual, no rules of its own. Two manuals is the
# failure mode this prevents — the moment a tool-specific file can hold a rule,
# it does, and the rules diverge silently per tool.
SHIMS="CLAUDE.md GEMINI.md"
# The docs-gate policy file: seeded with your project name so the portability
# guard protects the shared layer from your own vocabulary from the first run.
VOCAB_TEMPLATE="scripts/docs-conformance/local-vocabulary.mjs.template"
VOCAB="scripts/docs-conformance/local-vocabulary.mjs"
# Kit-authoring artifacts: they test and ship the kit itself, and mean nothing
# inside a consumer project. Removed at the end together with this script.
#
# The kit's CI goes too: it runs the kit's OWN acceptance test against the kit's
# OWN shared layer, and inheriting it would give a fresh project a workflow that
# fails for reasons that are none of its business. Consumer CI workflow
# templates are copied separately below (K3).
# EXCLUSIONS.md goes the same way, and it is one of two entries here that are
# not a test: it records what the KIT deliberately does not ship, which is a
# sentence with no referent inside a consumer project — a reader there would
# take it for a record of their own decisions. It is prose, not scaffolding,
# but its lifetime is the kit's. That is also why it is not shared layer (see
# VERSION): a file bootstrap deletes cannot be copied verbatim or diffed
# against a later release.
#
# scripts/agents.kit.config.sh is the other non-test entry, and a different
# class again: it is the kit's OWN capability-tier -> model mapping (AGENTS.md,
# "Capability tiers"). scripts/agents.config.sh — the file every consumer
# edits — ships EMPTY by principle, because the kit names no model to a
# consumer; but this repo is itself a consumer of the mechanism it ships, and
# needs a real mapping so its own subagents do not silently fall back to
# whatever model the session happens to be running on. Naming a model is
# exactly the kind of content with no business surviving into a stamped
# project. Its codex twin, scripts/agents.kit.codex.config.sh, is the same
# mapping for a session running in the other agent harness, and goes with it —
# it was missing here until #562, and reached every consumer meanwhile; the
# self-host and adoption suites now sweep for any `*.kit.*` survivor rather
# than naming each one. scripts/agents.kit.sh sits beside it for the same reason: it exists
# only to reach a policy file that does not exist in a stamped project, so keeping
# it would ship a broken command rather than a useless one.
#
# The agentic-sdlc program's sources go too — Cargo.toml, Cargo.lock, build.rs
# and src/ (ADR-0050): the program is built from the kit and carries it, and a
# consumer runs the built program, never builds it from their own tree.
#
# Space-separated; each kit ticket that adds a demo, or a kit-authoring-only
# script, adds its entry here.
KIT_ONLY="tests/land-idempotency.test.sh tests/land-idempotency-edges.test.sh scripts/worktree-cleanup.kit.sh scripts/port-inventory.kit.sh scripts/port-inventory.kit.txt tests/port-inventory.test.sh tests/port-inventory-edges.test.sh tests/forward-version-gap.test.sh tests/policy-forward.test.sh tests/port-first-tools.test.sh tests/port-skill-dispatch.test.sh tests/port-agents.test.sh tests/port-agents-edges.test.sh tests/skill-dispatch-edges.test.sh tests/port-hooks.test.sh tests/port-trace-hooks.test.sh tests/port-stamp-policy.test.sh tests/port-vocab.test.sh tests/port-guards.test.sh tests/port-risk-ruling.test.sh tests/port-land.test.sh tests/port-forge-broker.test.sh tests/broker-idempotency.test.sh tests/port-agent-dispatch.test.sh tests/port-lens-slice.test.sh install.sh Cargo.toml Cargo.lock build.rs src/main.rs src/archive.rs src/nudge.rs src/json.rs src/sha256.rs src/update.rs src/trace.rs src/gate.rs src/skill_dispatch.rs src/skill_dispatch/cascade.rs src/skill_dispatch/review.rs src/skill_dispatch/verify.rs src/skill_dispatch/verifier-role.txt src/checkout.rs src/held.rs src/pre_commit.rs src/pre_push.rs src/root_guard.rs src/root_guard/command.rs src/root_guard/open.rs src/root_guard/record.rs src/trace_hooks.rs src/trace_hooks/guard.rs src/trace_hooks/handed.rs src/trace_hooks/session.rs src/trace_hooks/stop.rs src/trace_hooks/tool.rs src/trace_hooks/usage.rs src/trace_hooks/wait.rs src/gate_report.rs src/gate_standing.rs src/policy.rs src/policy_reader.rs src/vocab.rs src/guards.rs src/lens_slice.rs src/acceptance.rs src/behavior_delta.rs src/risk.rs src/ruling.rs src/sibling.rs src/spawn.rs src/stamp.rs src/requirement.rs src/coverage.rs src/check_table.rs src/commit_gate.rs src/failure_signature.rs src/land.rs src/land/after.rs src/land/forge.rs src/land/gate.rs src/land/lane.rs src/forge_broker.rs src/idempotency.rs src/lookup.rs src/agent_dispatch.rs src/agents.rs src/agents/kit.rs src/budget.rs src/worker_prompt.rs src/forge_broker/contract.rs src/forge_broker/diff.rs src/forge_broker/tally.rs src/suite.rs src/ere.rs src/history.rs src/migrate.rs src/version.rs src/tests/mod.rs tests/program.test.sh tests/program-compare.test.sh tests/release.test.sh tests/release-runtime.test.sh tests/install.test.sh tests/install-edges.test.sh tests/nudge.test.sh tests/nudge-off.test.sh tests/git-isolation.test.sh tests/fixtures/suite.gitconfig tests/update.test.sh tests/update-migrate.test.sh tests/tag-history.test.sh tests/trace-program.test.sh tests/trace-schema.test.sh tests/trace-schema-edges.test.sh tests/gate-mode.test.sh tests/gate-escape.test.sh tests/gate-report.test.sh tests/gate-report-edges.test.sh tests/commit-gate.test.sh tests/commit-gate-edges.test.sh tests/commit-gate-suite-claim.test.sh tests/gate-standing.test.sh tests/gate-escape-edges.test.sh tests/gate-env.test.sh tests/git-environment.test.sh tests/suite-run.test.sh tests/catalogue.test.sh tests/kit-demo.sh tests/gate-path-roots.test.sh tests/docs-demo.sh tests/lib.sh tests/self-host.test.sh tests/guards-demo.sh tests/adapters-demo.sh tests/tdd-pairing-guard.test.sh tests/tdd-pairing-guard-ci.test.sh tests/behavior-delta.test.sh tests/lens-slice.test.sh tests/worktree-cleanup.test.sh tests/agents-tiers.test.sh tests/agent-harness.test.sh tests/agent-dispatch.test.sh tests/agent-roster.test.sh tests/implement-deliver.test.sh tests/ai-review-template.test.sh tests/exclusions.test.sh tests/dogfood-optin.test.sh tests/setup-demo.sh tests/review-pr-output.test.sh tests/adopt-demo.sh tests/docs-gate-advisory.test.sh tests/docs-gate-base.test.sh tests/design-brief-skill.test.sh tests/housekeeping-skill.test.sh tests/manifest.test.sh tests/spec-skills.test.sh tests/vocab.test.sh tests/vocab-policy.test.sh .github/workflows/kit-ci.yml .github/workflows/kit-guards.yml .github/actions/program-on-path/action.yml tests/ci-program-step.test.sh EXCLUSIONS.md scripts/agents.kit.config.sh scripts/agents.kit.codex.config.sh scripts/agents.kit.sh scripts/guards.kit.config.sh scripts/guards.kit.sh SETUP.md setup/agent-bootstrap.md setup/agent-forge-token.md tests/no-box-art.test.sh tests/mutation-kit.test.sh scripts/mutation.kit.sh scripts/mutation.kit.config.json tests/fixture-builders.test.sh tests/harness-helpers.test.sh tests/harness-fixture-cleanup.test.sh tests/suite-budget.test.sh tests/budget-lib.test.sh tests/budget-parity.test.sh tests/skill-phase.test.sh tests/cheap-reads.test.sh tests/skill-cascade.test.sh scripts/skill-dispatch.kit.sh scripts/trace.kit.config.sh scripts/trace.kit.sh tests/trace.test.sh tests/trace-skills.test.sh tests/outcome-recorder.test.sh scripts/forge-broker.kit.sh scripts/forge-broker.kit.config.sh tests/forge-broker.test.sh scripts/land.kit.sh tests/land.test.sh tests/fixtures/claude-code/README.md tests/fixtures/claude-code/session-end.payload.json tests/fixtures/claude-code/session-start.payload.json tests/fixtures/claude-code/subagent-stop.payload.json tests/fixtures/claude-code/subagent-transcript.redacted.jsonl tests/fixtures/claude-code/transcript.redacted.jsonl tests/trace-hooks.test.sh tests/retro-skill.test.sh .claude/settings.json scripts/trace-prices.kit.sh tests/trace-prices.test.sh tests/trace-cost-missing.test.sh tests/trace-cost-missing-edges.test.sh tests/fixtures/prices/README.md tests/fixtures/prices/litellm-moved.json tests/fixtures/prices/litellm-partial.json tests/fixtures/prices/openrouter-moved.json tests/fixtures/prices/openrouter-disagrees.json tests/fixtures/prices/openrouter-partial.json tests/fixtures/claude-code/tool-post.payload.json tests/fixtures/claude-code/tool-post-failure.payload.json tests/fixtures/claude-code/resumed-transcript.redacted.jsonl tests/fixtures/claude-code/thinking-transcript.redacted.jsonl tests/fixtures/claude-code/thinking-subagent-transcript.redacted.jsonl tests/fixtures/claude-code/compacted-transcript.redacted.jsonl tests/fixtures/claude-code/forked-transcript.redacted.jsonl tests/fixtures/claude-code/handback-subagent-transcript.redacted.jsonl tests/fixtures/claude-code/snapshot-subagent-transcript.redacted.jsonl tests/typed-return.test.sh tests/prescreen-return.test.sh tests/stamp.test.sh tests/root-guard.test.sh tests/root-guard-open.test.sh tests/root-guard-open-edges.test.sh tests/coverage.test.sh tests/check-table.test.sh tests/requirement-grammar.test.sh tests/failure-signature.test.sh tests/ci-timeouts.test.sh tests/policy.test.sh tests/acceptance-guard.test.sh tests/acceptance-tripwires.test.sh tests/factory-config.test.sh tests/agents-verifier.test.sh tests/risk.test.sh scripts/risk.kit.sh tests/ruling.test.sh scripts/ruling.kit.sh scripts/lane.kit.config.sh scripts/ruleset-drift.kit.sh tests/ruleset-drift.test.sh tests/factory-no-mirror.test.sh tests/shell-parse.test.sh scripts/replay.kit.sh tests/replay.test.sh tests/replay-cli.test.sh .github/rulesets.kit.json .github/workflows/kit-rules.yml .github/workflows/kit-release.yml tests/replay-run.test.sh tests/push-trace-guard.test.sh tests/replay-judge.test.sh scripts/replay-judge.kit.md tests/replay-report.test.sh tests/replay-cost.test.sh tests/replay-verdict-edges.test.sh tests/port-trace.test.sh src/trace/sh.rs src/trace/read.rs src/trace/missing.rs src/trace/record.rs src/trace/outcomes.rs tests/lookup-idempotency.test.sh tests/lookup-edges.test.sh tests/retry-budget.test.sh src/evidence.rs src/evidence/edn.rs src/evidence/touched.rs tests/evidence-crap.test.sh tests/evidence-crap-edges.test.sh tests/port-cleanup-task.test.sh tests/cleanup-task-edges.test.sh src/worktree_cleanup.rs src/task.rs src/catalogue.rs src/mutation_delta.rs tests/lane-gate-escape.test.sh"
# .claude/agents/<tier>.md: the kit's own wiring of the Claude Code adapter's
# agent types, links into adapters/ (#588). Stripped like .claude/settings.json
# below, so a consumer's agent types arrive dormant, wired only by them.
# One per tier, named by the vocabulary checker's tier field (#681) — asked
# here, before the cd below, of the scripts/ beside this script. The checker,
# not the resolver: a kit tree older than the resolver (the docs demo's 0.3.0
# kit) still carries the checker, and still has agent types to strip.
TIER_NAMES=$(sh "$(dirname -- "$0")/scripts/vocab.sh" fields 2>/dev/null | sed -n 's/^tier: //p')
# The checker forwards to the agentic-sdlc program (T-117), and bootstrap runs
# on sh and git alone: with no program on PATH, the tier line of the policy
# beside it is read instead — its plain single-quoted assignment, never run.
[ -n "$TIER_NAMES" ] || TIER_NAMES=$(sed -n "s/^VOCAB_TIER='\([a-z0-9 -]*\)'[[:space:]]*\$/\1/p" \
	"$(dirname -- "$0")/scripts/vocab.config.sh" 2>/dev/null | tail -n 1)
[ -n "$TIER_NAMES" ] || die "cannot read the tier names from scripts/vocab.sh beside $0"
_tier_agents=
for _tn in $TIER_NAMES; do _tier_agents="$_tier_agents .claude/agents/$_tn.md"; done
KIT_ONLY="tests/task.test.sh$_tier_agents $KIT_ONLY"

# ON the list, and the reason is the whole shape of ADR-0008 clause 8:
# .claude/settings.json. The trace hooks under adapters/claude-code/hooks/ SHIP
# — adapters/ is reference material and arrives intact, see below — and they
# arrive dormant, because nothing in a stamped project names them. This file is
# the only thing that does, it is the kit turning its own tracing on, and a
# consumer receiving it would have session hooks wired to a policy file the
# strip has already deleted. tests/adapters-demo.sh asserts the absence and
# tests/self-host.test.sh asserts the non-leak.
#
# NOT in KIT_ONLY, and deliberately: adapters/. It is reference material a
# project wants LATER — on the day it turns a guard on, typically weeks after
# bootstrap — so it arrives intact and dormant rather than being deleted here or
# copied in automatically. Nothing in it is copied, stamped or activated; see
# adapters/node-ts/INSTALL.md, "Why bootstrap.sh does not touch this directory".
# tests/adapters-demo.sh asserts exactly that, byte for byte.

# --- ground checks ----------------------------------------------------------
# Run from the repo root regardless of where the caller invoked it.
root=$(git rev-parse --show-toplevel 2>/dev/null) ||
	die "not inside a git repository. Run \`git init\` (or clone from the template) first — bootstrap wires a git hook and has nothing to wire otherwise."
cd "$root"

# ============================================================================
# F13 BEGIN — ADOPT MODE: the existing-repo arm (#82, PRD #81)
# ----------------------------------------------------------------------------
# `--adopt` runs FROM INSIDE a target repository, against the scratch kit
# clone this script lives in. A script meeting a collision can only refuse or
# clobber, so adopt mode does exactly and only what a script is good at:
# CLASSIFY every kit file per the recorded per-class policy, COPY IN the
# non-colliding set in one pass, and REPORT each conflict as one stable line —
#
#     COLLISION <class> <path> <verb>
#
# — resolving nothing itself. Exit 3 means "partial: collisions pending" (the
# agent and the human resolve them per the payload document's existing-repo
# arm, one approval at a time, then re-run this same command); exit 0 means
# the tree was — or has become — clean, and the run completes exactly as the
# new-project arm does: stamped manual, shims, hook wired, self-deletion.
# Re-runs are idempotent: a copied file compares equal and stays silent.
#
# This block sits BEFORE the F12 strip and the idempotency refusals on
# purpose: those checks read "AGENTS.md exists" as "already bootstrapped",
# which is exactly wrong for a target repo whose manual is the adoption's
# hardest collision. Everything below F13 END is the new-project arm,
# untouched.
ADOPT=0
for a_arg in "$@"; do
	[ "$a_arg" = "--adopt" ] && ADOPT=1
done
if [ "$ADOPT" = 1 ]; then
	a_kit=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd) ||
		die "cannot resolve the kit clone's own directory from $0"
	[ -f "$a_kit/constitution/AGENTS.md.template" ] && [ -f "$a_kit/VERSION" ] ||
		die "--adopt needs an UNSTAMPED kit clone beside the script — constitution/AGENTS.md.template or VERSION is missing next to $0"
	[ "$a_kit" = "$root" ] &&
		die "--adopt runs from inside the TARGET repository, against a kit clone elsewhere: cd <your repo> && sh <kit-clone>/bootstrap.sh --adopt $(opt_usage) \"My Project\" \"One line.\""

	# Arguments: same vocabulary as the new-project arm, parsed self-contained
	# so an unknown flag dies instead of becoming a project name.
	a_name="" a_desc="" a_have=0
	for a_arg in "$@"; do
		case "$a_arg" in
		--adopt) ;;
		-*) agents_flag "$a_arg" || trace_flag "$a_arg" || opt_flag "$a_arg" || die "unknown option '$a_arg' for --adopt. Supported: $(opt_supported), --with-agents, --no-agents, --with-trace, --no-trace." ;;
		*)
			if [ "$a_have" = 0 ]; then
				a_name=$a_arg a_have=1
			elif [ "$a_have" = 1 ]; then
				a_desc=$a_arg a_have=2
			else
				die "too many arguments. Usage: sh <kit-clone>/bootstrap.sh --adopt $(opt_usage) \"My Project\" \"One line.\""
			fi
			;;
		esac
	done
	[ "$a_have" = 2 ] ||
		die "usage: sh <kit-clone>/bootstrap.sh --adopt $(opt_usage) \"My Project\" \"One line.\""
	case "$a_name$a_desc" in
	*'{{'* | *'}}'*) die "project name/description must not contain '{{' or '}}'." ;;
	esac
	opt_reject_marks "$a_name$a_desc"
	opt_decide "$a_kit" "the kit clone"
	opt_preflight "$a_kit"

	a_name_esc=$(esc "$a_name")
	a_desc_esc=$(esc "$a_desc")
	a_name_js_esc=$(esc "$(esc_js "$a_name")")
	a_today_esc=$(esc "$(date +%Y-%m-%d)")
	a_scratch=$(mktemp -d) || die "cannot create a scratch directory"
	trap 'rm -rf "$a_scratch"' EXIT

	a_collisions=0
	a_hit() {
		printf 'COLLISION %s %s %s\n' "$1" "$2" "$3"
		a_collisions=$((a_collisions + 1))
	}
	# Presence, as OWNERSHIP: a symlink is theirs even when its destination is
	# gone. `[ -e ]` alone reads a dangling link as an empty slot, and a copy
	# into that slot writes THROUGH the link — outside the repo, on a clean
	# exit. That is the one hole a classifier absolutely may not have.
	a_exists() { [ -e "$1" ] || [ -L "$1" ]; }
	# a_stamp <kit-relative template> <destination> — always via scratch: sed
	# writes a temp file and the bytes move only once they exist (craft §11).
	a_stamp() {
		sed \
			-e "s|$(mark PROJECT_NAME)|$a_name_esc|g" \
			-e "s|$(mark PROJECT_DESCRIPTION)|$a_desc_esc|g" \
			-e "s|$(mark BOOTSTRAP_DATE)|$a_today_esc|g" \
			"$a_kit/$1" >"$a_scratch/stamp.$$" || die "stamping $1 failed"
		mkdir -p "$(dirname "$2")"
		mv "$a_scratch/stamp.$$" "$2"
		echo "  stamped $2"
	}
	# Scratch-then-move, files and directories alike: mv replaces whatever name
	# is at the destination (a link included) instead of writing through it —
	# the same §11 posture a_stamp already keeps. The destinations are only
	# ever absent slots (a_exists gated), so this is defense in depth, not the
	# primary control.
	a_copy() {
		mkdir -p "$(dirname "$2")"
		cp -p "$a_kit/$1" "$a_scratch/copy.$$" && mv "$a_scratch/copy.$$" "$2"
		echo "  copied $2"
	}
	a_copy_dir() {
		mkdir -p "$(dirname "$2")"
		rm -rf "$a_scratch/dir.$$"
		cp -Rp "$a_kit/$1" "$a_scratch/dir.$$" && mv "$a_scratch/dir.$$" "$2"
		echo "  copied $2/"
	}
	# kept, and said so once per run: project memory and policy already in
	# place is a fact, not a conflict — a verdict must be resolvable, and
	# "your diary exists" never stops being true.
	a_keep() { echo "  kept $1 (yours — never overwritten)"; }

	# A symlinked PARENT routes every write below through it. What matters is
	# WHERE it lands: a link that stays inside the repository is a layout
	# choice — the one-link `.claude/skills -> ../.agents/skills` bridge
	# UPDATING.md blesses is exactly that — and the project's files still end
	# up in the project, which is the whole requirement. A link that leaves
	# the repository (or resolves nowhere) is the hole: the files land
	# outside, on a clean exit, and git never sees them. So the test is
	# containment, not symlink-ness, and it covers EVERY directory this arm
	# writes beneath rather than a hand-picked four.
	a_root=$(pwd -P)
	# a_escapes <path> — the path is a link that does not resolve to
	# somewhere inside this repository.
	a_escapes() {
		[ -L "$1" ] || return 1
		a_dest=$(cd "$1" 2>/dev/null && pwd -P)
		[ -n "$a_dest" ] || return 0 # dangling — nothing to write into
		case "$a_dest/" in
		"$a_root"/*) return 1 ;;
		*) return 0 ;;
		esac
	}
	for a_parent in .claude .claude/skills .agents .agents/skills \
		.githooks .github .github/workflows constitution docs docs/adr \
		scripts scripts/docs-conformance; do
		a_escapes "$a_parent" &&
			die "adopt: $a_parent is a symlink that does not resolve inside this repository — refusing to write the project's own files outside it. Point it inside the repo (or make it a real directory) and re-run."
		[ -e "$a_parent" ] && [ ! -d "$a_parent" ] &&
			die "adopt: $a_parent is a file, not a directory — refusing to write beneath it. Move it aside and re-run."
	done
	# --- 1. the shared layer: byte-verbatim or a relocation proposal --------
	# The manifest grammar is scripts/manifest.lib.sh's, sourced from the kit
	# clone beside this script — the same grammar the gate and the suites
	# read; UPDATING.md keeps its own self-contained copy by contract.
	# shellcheck disable=SC1091
	. "$a_kit/scripts/manifest.lib.sh"
	a_manifest() { manifest_section files <"$a_kit/VERSION"; }
	for f in $(a_manifest) VERSION; do
		if a_exists "$f"; then
			cmp -s "$a_kit/$f" "$f" || a_hit shared "$f" relocate
		else
			a_copy "$f" "$f"
		fi
	done

	# --- 2. the manual and its shims: one group, all or nothing -------------
	# Stamp what the manual SHOULD be into scratch first, so a re-run that
	# meets its own earlier output stays silent instead of colliding with it.
	a_manual_pending=0
	sed \
		-e "s|$(mark PROJECT_NAME)|$a_name_esc|g" \
		-e "s|$(mark PROJECT_DESCRIPTION)|$a_desc_esc|g" \
		"$a_kit/$TEMPLATE" >"$a_scratch/manual.expected"
	opt_stamp "$TEMPLATE" "$a_scratch/manual.expected"
	for shim in $SHIMS; do
		shim_body >"$a_scratch/shim.$shim"
	done
	if a_exists "$MANUAL" && ! cmp -s "$a_scratch/manual.expected" "$MANUAL"; then
		a_hit manual "$MANUAL" distill
		a_manual_pending=1
	fi
	for shim in $SHIMS; do
		if a_exists "$shim" && ! cmp -s "$a_scratch/shim.$shim" "$shim"; then
			a_hit manual "$shim" distill
			a_manual_pending=1
		fi
	done
	if [ "$a_manual_pending" = 0 ]; then
		if ! a_exists "$MANUAL"; then
			mkdir -p "$(dirname "$MANUAL")" 2>/dev/null || true
			mv "$a_scratch/manual.expected" "$MANUAL"
			echo "  stamped $MANUAL"
		fi
		for shim in $SHIMS; do
			a_exists "$shim" || { mv "$a_scratch/shim.$shim" "$shim"; echo "  wrote   $shim (shim -> $MANUAL)"; }
		done
	fi

	# --- 3. project memory: stamp or copy where absent, keep where present -
	a_exists "docs/diary.md" && a_keep "docs/diary.md" || a_stamp "templates/docs/diary.md.template" "docs/diary.md"
	a_exists "docs/domain-glossary.md" && a_keep "docs/domain-glossary.md" || a_stamp "templates/docs/domain-glossary.md.template" "docs/domain-glossary.md"
	a_exists "docs/adr/INDEX.md" && a_keep "docs/adr/INDEX.md" || a_stamp "templates/docs/adr/INDEX.md.template" "docs/adr/INDEX.md"
	a_exists "docs/adr/NNNN-template.md" && a_keep "docs/adr/NNNN-template.md" || a_copy "templates/docs/adr/NNNN-template.md" "docs/adr/NNNN-template.md"
	a_exists ".github/PULL_REQUEST_TEMPLATE.md" && a_keep ".github/PULL_REQUEST_TEMPLATE.md" || a_copy "templates/docs/PULL_REQUEST_TEMPLATE.md" ".github/PULL_REQUEST_TEMPLATE.md"
	a_exists "docs/specs/README.md" && a_keep "docs/specs/README.md" || a_copy "templates/docs/specs/README.md" "docs/specs/README.md"
	# Their README is their front page; an adopted repo keeps it, always.
	a_exists "README.md" && a_keep "README.md" || a_stamp "templates/docs/README.md.template" "README.md"

	# --- 4. skills: the kit's set, name collisions surfaced -----------------
	# Canonical home is the vendor-neutral .agents/skills/; .claude/skills/<s>
	# is a committed per-skill symlink (the shape one harness's docs support).
	# A collision is a NON-IDENTICAL occupant at EITHER address; identical
	# content at the old address is our own earlier copy (or a consumer's
	# deliberate real copy) and stays silent. The symlink is laid
	# scratch-then-move like every other copy.
	a_link_skill() {
		rm -f "$a_scratch/link.$$"
		ln -s "../../.agents/skills/$1" "$a_scratch/link.$$" &&
			mv "$a_scratch/link.$$" ".claude/skills/$1"
	}
	# The bridge slot's states, classified: absent -> lay ours; our own link
	# -> nothing to do; anything else (foreign or dangling link, a stray
	# file) -> a collision at that address. Returns 0 when the canonical
	# copy may proceed. Their identical REAL directory is handled by the
	# caller before this runs — that one is theirs to keep, bridge and all.
	# A bridge's identity is WHERE it points, not how it is spelled. The
	# byte-compare in a_bridge is the fast path for our own spelling; this
	# asks the same question of every other one — an absolute path, a repo
	# reached through a link — so a bridge that is already correct is not
	# reported as a foreign occupant the operator is told to rename, which
	# is advice with nothing to act on. The link's PARENT is resolved rather
	# than the link itself, so a bridge laid before its canonical skill
	# exists still reads as ours, exactly as the relative spelling does.
	a_points_home() {
		a_p_target=$(readlink ".claude/skills/$1")
		[ "$(basename "$a_p_target")" = "$1" ] || return 1
		a_p_dir=$(cd ".claude/skills" 2>/dev/null &&
			cd "$(dirname "$a_p_target")" 2>/dev/null && pwd -P)
		[ -n "$a_p_dir" ] && [ "$a_p_dir" = "$a_new_home" ]
	}
	a_bridge() {
		# When the two addresses ARE one directory, the alias is already the
		# bridge and a per-skill link would point at itself.
		[ "$a_same_home" = yes ] && return 0
		if [ -L ".claude/skills/$1" ]; then
			[ "$(readlink ".claude/skills/$1")" = "../../.agents/skills/$1" ] && return 0
			a_points_home "$1" && return 0
			a_hit skill ".claude/skills/$1" rename-or-decline
			return 1
		elif a_exists ".claude/skills/$1"; then
			return 2 # a real occupant — the caller decides identical vs collision
		fi
		a_link_skill "$1"
	}
	mkdir -p .claude/skills .agents/skills
	# Do the two skill addresses name the same directory? They do under a
	# directory-level bridge, and then every per-skill link below would be
	# self-referential. Resolved once, after the mkdir, so the answer is the
	# same for the licence as for the skills.
	a_same_home=no
	a_old_home=$(cd .claude/skills 2>/dev/null && pwd -P)
	a_new_home=$(cd .agents/skills 2>/dev/null && pwd -P)
	[ -n "$a_new_home" ] && [ "$a_old_home" = "$a_new_home" ] && a_same_home=yes
	for d in "$a_kit"/.agents/skills/*/; do
		[ -d "$d" ] || continue
		s=$(basename "$d")
		opt_declined "$s" && continue
		if a_exists ".agents/skills/$s"; then
			if diff -rq "$a_kit/.agents/skills/$s" ".agents/skills/$s" >/dev/null 2>&1; then
				# Our own earlier copy (or their identical copy) — repair
				# a missing bridge so a clean exit never leaves a red gate.
				a_bridge "$s" || :
			else
				a_hit skill ".agents/skills/$s" rename-or-decline
			fi
		elif a_exists ".claude/skills/$s" && [ ! -L ".claude/skills/$s" ]; then
			if diff -rq "$a_kit/.agents/skills/$s" ".claude/skills/$s" >/dev/null 2>&1; then
				: # identical real copy at the old address — theirs to keep
			else
				a_hit skill ".claude/skills/$s" rename-or-decline
			fi
		else
			# The bridge slot decides whether the copy may proceed: a
			# foreign or dangling link there is a collision, and canonical
			# holds back until it is resolved (all-or-nothing per skill).
			if a_bridge "$s"; then
				a_copy_dir ".agents/skills/$s" ".agents/skills/$s"
			fi
		fi
	done
	# The licence is classified like a skill, not merely kept. `a_exists` is
	# ownership, so a DANGLING link at the canonical address counted as
	# present and the file was skipped — a clean exit whose gate is red on
	# every skill, because each one names this path literally. Same verdict
	# the skills get: hold, and let a human decide.
	if [ -L ".agents/skills/LICENSE-mattpocock-skills.md" ] &&
		[ ! -e ".agents/skills/LICENSE-mattpocock-skills.md" ]; then
		a_hit skill ".agents/skills/LICENSE-mattpocock-skills.md" rename-or-decline
	elif ! a_exists ".agents/skills/LICENSE-mattpocock-skills.md"; then
		a_copy ".agents/skills/LICENSE-mattpocock-skills.md" ".agents/skills/LICENSE-mattpocock-skills.md"
	fi
	# The licence gets the same bridge the skills do — an adopted tree should
	# not differ from a templated one by one entry.
	if [ "$a_same_home" != yes ] &&
		[ ! -L ".claude/skills/LICENSE-mattpocock-skills.md" ] &&
		! a_exists ".claude/skills/LICENSE-mattpocock-skills.md"; then
		rm -f "$a_scratch/link.$$"
		ln -s "../../.agents/skills/LICENSE-mattpocock-skills.md" "$a_scratch/link.$$" &&
			mv "$a_scratch/link.$$" ".claude/skills/LICENSE-mattpocock-skills.md"
	fi

	# --- 5. policy and local files: copy only where absent -----------------
	if ! a_exists "scripts/docs-conformance/config.mjs"; then
		# An optional skill's marked exemption block travels with the skill,
		# exactly as the new-project arm stamps it.
		cp "$a_kit/scripts/docs-conformance/config.mjs" "$a_scratch/config.mjs" ||
			die "preparing the gate policy file failed"
		opt_stamp "scripts/docs-conformance/config.mjs" "$a_scratch/config.mjs"
		# declares_allowed_tools <SKILL.md> — exit 0 when its frontmatter
		# declares at least one tool under allowed-tools, read as the docs
		# gate reads it (validators/skill-tools.mjs and its POSIX twin): the
		# value inline, or a block list of `- <tool>` lines under the key.
		declares_allowed_tools() {
			awk 'NR == 1 { if ($0 ~ /^---[ \t\r]*$/) next; exit 1 }
				/^---[ \t\r]*$/ { exit found ? 0 : 1 }
				inlist { if ($0 ~ /^[ \t]+-/) { v = $0; sub(/^[ \t]+-/, "", v); if (v ~ /[^][ \t\r,"\047()]/) { found = 1; exit 0 } next } inlist = 0 }
				index($0, "allowed-tools:") == 1 { v = substr($0, 15); if (v ~ /[^][ \t\r,"\047()]/) { found = 1; exit 0 } inlist = 1 }
				END { exit found ? 0 : 1 }' "$1"
		}
		# Every kit skill declares its allowed-tools, so a SKILL.md here that
		# does not is theirs: the rule ships failing, and their own sweep is
		# not this run's to force — stamp it as an advisory, and say so.
		_undeclared=
		for _s in .agents/skills/*/SKILL.md .claude/skills/*/SKILL.md; do
			[ -f "$_s" ] || continue
			declares_allowed_tools "$_s" && continue
			_undeclared=yes
			echo "  note: $_s declares no allowed-tools — the gate's rule for it is stamped as an advisory" >&2
		done
		if [ -n "$_undeclared" ]; then
			sed 's/^  missingAllowedTools: "violation",$/  missingAllowedTools: "warning",/' \
				"$a_scratch/config.mjs" >"$a_scratch/config.mjs.tools" &&
				mv "$a_scratch/config.mjs.tools" "$a_scratch/config.mjs" ||
				die "preparing the gate policy file failed"
			echo "  note: declare allowed-tools in each, then set skillTools.missingAllowedTools to \"violation\"" >&2
		fi
		mkdir -p scripts/docs-conformance
		mv "$a_scratch/config.mjs" "scripts/docs-conformance/config.mjs"
		echo "  stamped scripts/docs-conformance/config.mjs"
	else
		a_keep "scripts/docs-conformance/config.mjs"
		# A kept policy file plus an accepted skill can contradict each other
		# — the flag may have flipped between runs, or their policy file predates
		# the exemption. The gate would only whisper about it later (a
		# skill-path advisory on the skill's first report), so say it now,
		# while the human is already approving things.
		for _o in $OPTIONAL_SKILLS; do
			_x=$(opt_field "$_o" exempt)
			[ "$(opt_choice "$_o")" = yes ] && [ -n "$_x" ] || continue
			if ! grep -q -F -- "$_x" "scripts/docs-conformance/config.mjs"; then
				echo "  note: config.mjs is yours and was kept, but it lacks the exemption /$_o" >&2
				echo "  note: needs — add \"$_x\" to skillPaths.exemptTokens by hand," >&2
				echo "  note: or the gate will warn the day the skill writes its first report." >&2
			fi
		done
	fi
	if ! a_exists "scripts/docs-conformance/local-vocabulary.mjs"; then
		sed -e "s|$(mark PROJECT_NAME)|$a_name_js_esc|g" \
			"$a_kit/scripts/docs-conformance/local-vocabulary.mjs.template" >"$a_scratch/vocab.mjs" ||
			die "stamping the vocabulary failed"
		mv "$a_scratch/vocab.mjs" "scripts/docs-conformance/local-vocabulary.mjs"
		echo "  stamped scripts/docs-conformance/local-vocabulary.mjs"
	else
		a_keep "scripts/docs-conformance/local-vocabulary.mjs"
	fi
	for f in scripts/guards.config.sh scripts/agents.config.sh scripts/vocab.config.sh scripts/lens-slice.config.sh scripts/risk.config.sh scripts/trace.config.sh scripts/gates.config.sh scripts/evidence.config.sh scripts/worktree-cleanup.sh \
		scripts/docs-conformance/README.md \
		constitution/local-engineering.md.template constitution/local-workflow.md.template; do
		if a_exists "$f"; then a_keep "$f"; else a_copy "$f" "$f"; fi
	done

	# Asked once the file it writes into is actually here. In this arm it may
	# have been KEPT rather than copied, in which case it is the project's own
	# and probably already filled — agents_set only ever rewrites the shipped
	# empty form, so a filled policy file is left alone either way.
	agents_wizard "scripts/agents.config.sh"
	trace_wizard "scripts/trace.config.sh"
	for _o in $OPTIONAL_SKILLS; do
		[ "$(opt_choice "$_o")" = yes ] || continue
		for f in $(opt_field "$_o" carries); do
			if a_exists "$f"; then a_keep "$f"; else a_copy "$f" "$f"; fi
		done
	done
	for d in scripts/docs-conformance/test adapters .agents/prompts; do
		if a_exists "$d"; then
			a_keep "$d/"
		else
			a_copy_dir "$d" "$d"
		fi
	done

	# --- 6. automation: additive, with chaining proposals -------------------
	for wf in "$a_kit"/templates/workflows/*; do
		[ -e "$wf" ] || continue
		dest=".github/workflows/$(basename "$wf")"
		if a_exists "$dest"; then
			cmp -s "$wf" "$dest" || a_hit workflow "$dest" chain
		else
			a_copy "templates/workflows/$(basename "$wf")" "$dest"
		fi
	done
	# The hooks the one core.hooksPath wires: pre-push runs the gates,
	# pre-commit holds the worktree rule (#392), commit-msg is the commit gate
	# (T-134), post-merge offers a newer agentic-sdlc release after a merge on
	# the default branch (T-109).
	for h in pre-push pre-commit commit-msg post-merge; do
		if a_exists ".githooks/$h"; then
			cmp -s "$a_kit/.githooks/$h" ".githooks/$h" ||
				a_hit hook ".githooks/$h" chain
		else
			a_copy ".githooks/$h" ".githooks/$h"
		fi
	done
	a_hookspath=$(git config core.hooksPath 2>/dev/null || true)
	if [ -n "$a_hookspath" ] && [ "$a_hookspath" != ".githooks" ]; then
		# Their configured value can carry a space; the verdict token must not. The
		# stable key IS the finding.
		a_hit hook "core.hooksPath" chain
	fi

	# --- the verdict ---------------------------------------------------------
	if [ "$a_collisions" -gt 0 ]; then
		echo ""
		echo "adopt: $a_collisions collision(s) pending — nothing above was resolved for you."
		echo "adopt: resolve each with your human, one approval at a time (the payload document's"
		echo "adopt: existing-repo arm is the walkthrough), then re-run this exact command."
		exit 3
	fi
	# Clean: wire and finish exactly as the new-project arm would. The hook is
	# wired only here, on the clean exit, so a parked adoption leaves the
	# target's own automation exactly as it found it.
	git config core.hooksPath .githooks
	echo "  wired core.hooksPath -> .githooks"
	# No chmod sweep: their files' modes are theirs (a 644 script of theirs must
	# stay 644), and every kit file arrived through cp -p with its own mode.
	echo ""
	echo "adopt: complete. The gate is yours now — run: sh scripts/check.sh"
	echo "adopt: the scratch kit clone at $a_kit can be deleted; its bootstrap has retired itself."
	trace_note
	rm -f "$a_kit/bootstrap.sh"
	exit 0
fi
# F13 END
# ============================================================================

# ============================================================================
# F12 BEGIN — the kit's own bootstrapped state (#f12)
# ----------------------------------------------------------------------------
# The kit repo follows the constitution it ships: it has a root AGENTS.md written
# for its own authoring context, the two shims beside it, and a documentation
# set. Every one of those files is sitting in the tree you just created your
# repo from — so they have to come OUT before the idempotency check below, which
# would otherwise read the kit's own manual as evidence that YOUR repo is
# already bootstrapped and refuse every consumer's first run.
#
# Removed and then re-created from the templates, not kept: a manual describing
# how to author the kit is worse than no manual inside a project that is not the
# kit. Everything on this list has a stamped replacement further down (K4, K7),
# which is why the strip is safe rather than lossy — the two-run byte-identity
# check in `tests/self-host.test.sh` is what holds that claim.
#
# The list is FILES, one per line-item, never a directory. `rm -rf docs/adr`
# would take the first ADR a consumer wrote in the window between creating their
# repo and running this script — the exact window in which people write one —
# and an uncommitted one would be gone for good. Deleting only the names the kit
# itself ships means a consumer's `docs/adr/0002-….md` is never in reach of this
# block at all. `tests/self-host.test.sh` section E holds that, and also holds
# that every file in the kit's own `docs/adr/` and `docs/specs/` is named here —
# a kit ADR or living spec added later and forgotten shows up as a failing
# assertion rather than as a leak. The kit's living spec goes for a sharper
# reason too: its requirements are held to the kit's suites, which the strip
# deletes, so a consumer that kept it would open on a red gate.
#
# THREE CONDITIONS, all required, because this deletes files without asking:
#   1. constitution/AGENTS.md.template is still here — i.e. this tree has not
#      been stamped yet. A bootstrapped project has no template, so a second run
#      strips nothing and still hits "already exists" below.
#   2. the root manual carries the kit-own SENTINEL. That is what keeps the old
#      safety intact for the one case that would otherwise regress: a repo
#      created from the template whose owner hand-wrote an AGENTS.md BEFORE
#      running bootstrap. Their file has no sentinel, so nothing is removed and
#      they get the same refusal they get today.
#   3. every file about to be deleted is still the kit's — git reports no local
#      modification to it. A consumer who personalized the manual IN PLACE (the
#      sentinel comment survives an edit, so condition 2 cannot see them) gets a
#      refusal naming the file instead of a silent delete and exit 0. Refusing
#      is cheap; silently overwriting an afternoon of local rules is not — the
#      same reasoning as the idempotency check below.
#
# What condition 3 can and cannot see: a modification git has not been told
# about yet — the overwhelmingly common shape, since the file arrived in the
# template's own initial commit and an edit sits in the working tree. It cannot
# see an edit the consumer already COMMITTED (that one is at least recoverable
# from their own history), and it is skipped entirely in a tree with no commits,
# where there is no "as it arrived" to compare against. Ruling those out would
# take a shipped hash of every kit-own file — including `docs/diary.md`, which
# this repo rewrites in every ticket — and a stale hash would refuse EVERY
# consumer's first run. A protection whose failure mode is worse than the bug is
# not worth the maintenance.
KIT_OWN_SENTINEL="agentic-sdlc:kit-own"
KIT_OWN="docs/adr/0070-a-crap-run-judges-the-functions-whose-text-the-change-touched.md docs/adr/0068-the-landing-script-keys-what-it-does-at-the-forge-and-finishes-its-own-runs-merge.md docs/adr/0069-a-gate-keeps-a-reading-mark-so-a-pass-does-not-read-the-whole-trace.md docs/adr/0067-the-lane-holds-a-pull-request-whose-branch-carries-a-gate-escape.md docs/adr/0066-the-root-guards-gate-lets-a-session-in-another-repository-through-with-no-policy-at-the-base.md docs/adr/0064-the-trace-gains-schema-2-which-says-who-wrote-an-event.md docs/adr/0063-an-outward-action-carries-its-runs-idempotency-key.md docs/adr/0062-a-stale-stack-run-whose-checkout-was-removed-is-closed-by-id.md docs/adr/0061-the-kit-harness-hands-every-session-the-kit-trace-policy.md docs/adr/0060-the-root-guard-lets-an-agent-discard-a-superseded-factory-record.md docs/adr/0059-a-program-built-from-a-tag-alone-says-it-carries-no-history.md docs/adr/0058-a-gate-reads-its-mode-from-the-gates-policy-at-the-base.md docs/adr/0057-the-landing-reads-a-job-no-runner-took-as-neutral.md docs/adr/0056-the-trace-writes-through-the-agentic-sdlc-program.md docs/adr/0055-the-kit-maps-the-review-replays-judge.md docs/adr/0054-a-claim-branch-push-needs-a-trace-run-for-its-ticket.md docs/adr/0053-shared-layer-tickets-land-unreleased-and-one-release-ticket-per-wave-bumps.md docs/adr/0052-the-kits-session-cap-is-six.md docs/adr/0051-a-held-file-is-changed-only-when-the-pull-request-moves-it.md docs/adr/0050-the-kit-ships-one-rust-program.md docs/specs/distribution.md docs/adr/0049-the-lane-handles-a-lane-landings-escape-once.md docs/adr/0048-a-loop-ticket-is-judged-against-noise-after-it-lands.md docs/adr/0047-a-low-risk-pr-lands-through-the-lane-on-a-standing-authorization.md docs/adr/0046-approved-acceptance-tests-are-held-from-approval-to-done.md docs/adr/0045-a-chain-skill-runs-the-risk-rule-which-reads-the-trace.md docs/adr/0044-a-verifier-from-another-provider-records-an-advisory-verdict.md docs/adr/0043-the-chain-names-a-ticket-by-its-handle.md docs/adr/0042-a-planning-skill-defers-to-an-installed-factory-skill.md docs/adr/0041-a-value-the-factory-defines-is-read-from-its-manifest.md docs/adr/0040-a-numbered-subject-takes-its-canonical-factory-id.md docs/adr/0039-a-judge-reads-its-policy-from-the-base-branch-failing-closed.md docs/adr/0038-every-unspecified-item-carries-a-scope.md docs/adr/0037-the-ticket-contract-risk-test-tier-and-the-check-table.md docs/adr/0036-the-trace-records-post-merge-outcomes-and-a-reader-prints-the-earned-record.md docs/adr/0035-a-reviewer-tier-spawn-runs-on-the-reviewer-type.md docs/adr/0034-a-review-event-carries-its-join-keys.md docs/adr/0033-a-frontier-holds-one-shared-layer-ticket.md docs/adr/0032-the-landing-script-counts-no-blocked-verdict-as-a-review.md docs/adr/0031-a-subagent-in-its-parents-checkout-runs-detached.md docs/adr/0030-a-cascade-diffs-reviewer-is-resolved-from-its-recorded-author.md docs/adr/0029-a-frontiers-session-cap-is-held-to-the-usage-window.md docs/adr/0028-a-run-opened-before-the-registry-is-closed-by-name.md docs/adr/0027-a-diff-the-sonnet-family-wrote-is-reviewed-by-the-opus-family.md docs/adr/0026-open-runs-are-registered-by-id.md docs/adr/0025-the-landing-script-refuses-a-shared-layer-move-with-no-version-bump.md docs/adr/0022-the-codex-sessions-reviewer-follows-the-sonnet-family.md docs/adr/0024-decisions-are-traced-to-a-local-append-only-record-as-amended.md docs/adr/0023-the-worktree-cleanup-keeps-a-checkout-a-live-session-holds.md docs/adr/0021-a-record-past-five-amendments-is-consolidated-into-a-successor.md docs/adr/0020-the-kits-reviewer-follows-the-sonnet-family.md docs/adr/0019-the-landing-script-refuses-a-pr-with-no-iteration-at-its-head.md docs/adr/0018-two-kit-tiers-follow-a-model-family.md docs/adr/0017-a-shipped-file-cites-a-kit-record-only-as-the-kits.md docs/adr/0016-the-kit-accepts-train-only-verdicts-while-it-delegates-landing.md docs/adr/0015-a-release-is-tagged-by-its-landing-before-main-is-judged.md docs/specs/process.md docs/specs/runtime.md docs/specs/spend.md docs/specs/policy.md docs/specs/acceptance.md docs/specs/replay.md docs/specs/port.md docs/specs/gates.md docs/specs/reliability.md docs/specs/trace-identity.md docs/capability-tiers.md docs/adr/0014-the-root-manual-points-at-one-kit-own-article.md docs/adr/0013-a-reviewers-next-answer-is-an-ordered-fallback-in-the-shared-resolver.md docs/adr/0012-requirements-are-numbered-traced-and-anchored-in-living-specs.md docs/adr/0011-task-local-contracts-bound-the-lifecycle.md AGENTS.md CLAUDE.md GEMINI.md docs/diary.md docs/domain-glossary.md docs/adr/INDEX.md docs/adr/0001-the-kit-self-hosts-its-own-constitution.md docs/adr/0002-strategic-means-ousterhout.md docs/adr/0003-the-kit-maps-its-own-tiers.md docs/adr/NNNN-template.md .github/PULL_REQUEST_TEMPLATE.md docs/adr/0004-the-root-manual-is-the-kits-local-article.md docs/adr/0005-the-agent-harness-axis.md docs/adr/0006-the-worker-budget-is-derived-from-the-host.md docs/adr/0007-a-review-never-resolves-to-the-sessions-own-model.md docs/adr/0008-decisions-are-traced-to-a-local-append-only-record.md docs/adr/0009-a-dispatched-worker-acts-on-the-forge-only-through-the-broker.md docs/adr/0010-a-typed-judge-is-a-task-domain-named-by-its-contract.md docs/adr/0065-an-evidence-run-scores-a-change-and-records-it-by-commit.md docs/specs/evidence.md"

if git rev-parse --verify -q HEAD >/dev/null 2>&1; then
	have_head=1
else
	have_head=0
fi

# kit_own_touched <path> — true when git can see a local change to a tracked
# kit-own file. Untracked or historyless means "no evidence either way", which
# reads as untouched: see the note above.
kit_own_touched() {
	[ "$have_head" = 1 ] || return 1
	git ls-files --error-unmatch -- "$1" >/dev/null 2>&1 || return 1
	! git diff --quiet HEAD -- "$1"
}

if [ -f "$TEMPLATE" ] && [ -f "$MANUAL" ] && grep -q "$KIT_OWN_SENTINEL" "$MANUAL" 2>/dev/null; then
	# Check the WHOLE set before deleting any of it. A refusal that fires halfway
	# through leaves a half-stripped tree, which is a worse place to stand than
	# either end of the run.
	for f in $KIT_OWN; do
		[ -f "$f" ] || continue
		if kit_own_touched "$f"; then
			die "$f is the kit's own file and you have local changes to it — bootstrap replaces it and would take your edits with it.
  Save what you wrote somewhere outside the repo, restore the file with \`git checkout -- $f\`, and run bootstrap again.
  (Everything the kit ships at that path is re-created from the templates; write your own rules into the manual bootstrap stamps, not into this one.)"
		fi
	done
	for f in $KIT_OWN; do
		if [ -f "$f" ]; then
			rm -f "$f"
			echo "  removed $f (the kit's own; yours is stamped below)"
		fi
	done
	# The kit's own software-factory tree (#812). A directory, unlike every
	# KIT_OWN entry, so it is named by identity instead: only a .factory/ whose
	# project manifest carries the kit's id goes, and one a consumer started
	# names its own project and stays.
	if grep -qx 'id: agentic-sdlc' .factory/project.yaml 2>/dev/null; then
		rm -rf .factory
		echo "  removed .factory/ (the kit's own software-factory items)"
	fi
	# The kit's unreleased-change fragments (the kit's ADR-0053): each one a
	# note for the kit's next release, never a consumer's. Files, by name;
	# the directory goes only once empty.
	for f in .unreleased/*.md; do
		[ -f "$f" ] || continue
		rm -f "$f"
		echo "  removed $f (the kit's own unreleased-change fragment)"
	done
	rmdir .unreleased 2>/dev/null || true
	# Only if now empty. K4 re-creates all three (docs/specs/ with its
	# starter), and a directory still holding something is holding a
	# consumer's file — `rmdir` refuses, which is the behavior we want and
	# the reason this is not `rm -rf`.
	rmdir docs/adr 2>/dev/null || true
	rmdir docs/specs 2>/dev/null || true
	rmdir docs 2>/dev/null || true
fi
# F12 END
# ============================================================================

# Idempotency: refuse the second run rather than re-stamping over a manual you
# have since edited. Refusing is cheap; silently overwriting a week of local
# rules is not.
[ -f "$MANUAL" ] &&
	die "$MANUAL already exists — this repo looks bootstrapped already. Delete $MANUAL first if you really mean to re-stamp it."
# Same reasoning one level down: a shim is written unconditionally, so a
# pre-existing file at that path would be destroyed. If you arrived here with a
# hand-written CLAUDE.md, its content is the thing worth keeping — move it into
# the manual yourself, then delete it and re-run.
for shim in $SHIMS; do
	if [ -e "$shim" ]; then
		die "$shim already exists, and bootstrap would overwrite it with a one-line shim. Move its content into $MANUAL, delete $shim, then re-run."
	fi
done
[ -f "$TEMPLATE" ] ||
	die "$TEMPLATE not found. Either this is not an agentic-sdlc repo, or bootstrap already ran."

# --- gather values ----------------------------------------------------------
# Options and positionals are parsed in one pass so a flag may sit before or
# after the name. An UNKNOWN option is a hard error rather than a positional:
# `--with-dogfod` silently becoming the project name is the kind of typo you
# only discover in the stamped manual a week later.
name=""
description=""
have_name=0
have_desc=0
# take_positional <value> — name first, then description, then it is an error.
take_positional() {
	if [ "$have_name" = 0 ]; then
		name=$1
		have_name=1
	elif [ "$have_desc" = 0 ]; then
		description=$1
		have_desc=1
	else
		die "too many arguments. Usage: sh bootstrap.sh $(opt_usage) \"My Project\" \"One line.\""
	fi
}

while [ $# -gt 0 ]; do
	case "$1" in
	--) # everything after this is positional, even if it looks like a flag
		shift
		while [ $# -gt 0 ]; do
			take_positional "$1"
			shift
		done
		break
		;;
	-*) agents_flag "$1" || trace_flag "$1" || opt_flag "$1" || die "unknown option '$1'. Supported: $(opt_supported), --with-agents, --no-agents, --with-trace, --no-trace." ;;
	*) take_positional "$1" ;;
	esac
	shift
done

if [ -z "$name" ]; then
	if [ -t 0 ]; then
		printf 'Project name: '
		read -r name
	else
		die "no project name given and no terminal to ask on. Pass it: sh bootstrap.sh \"My Project\""
	fi
fi
[ -n "$name" ] || die "project name cannot be empty."

if [ -z "$description" ]; then
	if [ -t 0 ]; then
		printf 'One-line description (Enter to skip): '
		read -r description || description=""
	fi
fi
[ -n "$description" ] || description="An agent-assisted project built on the agentic-sdlc framework."

# ============================================================================
# F6 BEGIN — the optional skills (#27, #130)
# ----------------------------------------------------------------------------
# The set is declared at the top of the file; this block only resolves the
# answers and checks the marked files before anything is stamped. Same
# discipline as K4/K5/K7: bootstrap.sh is touched by several kit tickets, and
# a named block is the difference between a merge and a rewrite.
#
# WHAT "SKIP" REMOVES: the skill's two homes (the way KIT_ONLY files go,
# further down), the entry's `carries` paths, and — at stamp time, below —
# the marked blocks in the manual and the gate policy. The shims are
# untouched: they hold one import line and no rules, so there is nothing in
# them to be conditional about.
opt_decide . "this tree"
opt_preflight .
# F6 END
# ============================================================================

# A stamped value containing the placeholder syntax would defeat the gate, and a
# `/` or `&` would corrupt the sed replacement below.
case "$name$description" in
*'{{'* | *'}}'*) die "project name/description must not contain '{{' or '}}'." ;;
esac
opt_reject_marks "$name$description"

# --- stamp ------------------------------------------------------------------
# esc/esc_js live at the top of the file — both arms stamp with them.
name_esc=$(esc "$name")
description_esc=$(esc "$description")
name_js_esc=$(esc "$(esc_js "$name")")

sed \
	-e "s|$(mark PROJECT_NAME)|$name_esc|g" \
	-e "s|$(mark PROJECT_DESCRIPTION)|$description_esc|g" \
	"$TEMPLATE" >"$MANUAL"
opt_stamp "$TEMPLATE" "$MANUAL"
rm -f "$TEMPLATE"
echo "  stamped $MANUAL"

# ============================================================================
# K7 BEGIN — the tool shims (#16)
# ----------------------------------------------------------------------------
# One manual, several tool-specific filenames. Each shim is written from
# scratch — never stamped, never appended to — and holds exactly two lines: a
# comment saying what it is, and the import line the tool resolves.
#
# The comment is an HTML comment on purpose: it renders as nothing and reads as
# metadata rather than as a rule, which is the whole point. A shim that can hold
# a rule stops being a shim.
#
# The docs gate enforces the shape (`shim-invalid` in the docs-conformance
# harness), so a shim that grows a second instruction fails the push rather than
# quietly becoming a rival manual.
for shim in $SHIMS; do
	shim_body >"$shim"
	echo "  wrote   $shim (shim -> $MANUAL)"
done
# K7 END
# ============================================================================

if [ -f "$VOCAB_TEMPLATE" ]; then
	sed -e "s|$(mark PROJECT_NAME)|$name_js_esc|g" "$VOCAB_TEMPLATE" >"$VOCAB"
	rm -f "$VOCAB_TEMPLATE"
	echo "  stamped $VOCAB"
fi

# --- wire the hook ----------------------------------------------------------
# Native git hooks path. This is per-clone config, not a tracked setting, so
# every collaborator runs it once — which is why the next-steps text says so.
git config core.hooksPath .githooks
chmod +x .githooks/* scripts/*.sh 2>/dev/null || true
echo "  wired core.hooksPath -> .githooks"

# ============================================================================
# K4 BEGIN — the documentation set (#6)
# ----------------------------------------------------------------------------
# Everything between this banner and `K4 END` belongs to K4. bootstrap.sh is
# touched by several kit tickets (K1 constitution articles, K3 guards); keeping
# each one's edits inside a named block is the difference between a three-way
# merge and a rewrite. Do not interleave.
#
# The skeletons live under templates/docs/ and are put in place here:
#   *.template      -> stamped through sed (they carry double-brace marks)
#   everything else -> copied verbatim (it must carry NO marks: once it lands
#                      it is ordinary repo content and the gate scans it)
#
# The templates/docs/ source tree is removed afterwards. A project holding both
# a stamped docs/diary.md and an unstamped templates/docs/diary.md.template has
# two answers to the same question, and bootstrap does not run a second time to
# reconcile them — same reasoning as constitution/AGENTS.md.template above.
DOCS_TEMPLATES="templates/docs"
today=$(date +%Y-%m-%d)
today_esc=$(esc "$today")

# stamp <source> <destination>
stamp() {
	mkdir -p "$(dirname "$2")"
	sed \
		-e "s|$(mark PROJECT_NAME)|$name_esc|g" \
		-e "s|$(mark PROJECT_DESCRIPTION)|$description_esc|g" \
		-e "s|$(mark BOOTSTRAP_DATE)|$today_esc|g" \
		"$1" >"$2"
	echo "  stamped $2"
}

# copy <source> <destination>
copy() {
	mkdir -p "$(dirname "$2")"
	cp "$1" "$2"
	echo "  copied  $2"
}

if [ -d "$DOCS_TEMPLATES" ]; then
	# The kit's own README describes the kit. Overwriting it is the point:
	# a project whose README advertises the template it came from tells every
	# reader the wrong thing on day one.
	stamp "$DOCS_TEMPLATES/README.md.template" "README.md"
	stamp "$DOCS_TEMPLATES/diary.md.template" "docs/diary.md"
	stamp "$DOCS_TEMPLATES/domain-glossary.md.template" "docs/domain-glossary.md"
	stamp "$DOCS_TEMPLATES/adr/INDEX.md.template" "docs/adr/INDEX.md"

	# Verbatim: the MADR skeleton stays a working template inside the project
	# (it is copied per new decision), and GitHub reads the PR template from
	# .github/ by name.
	copy "$DOCS_TEMPLATES/adr/NNNN-template.md" "docs/adr/NNNN-template.md"
	copy "$DOCS_TEMPLATES/PULL_REQUEST_TEMPLATE.md" ".github/PULL_REQUEST_TEMPLATE.md"
	# The living specs' starter: a README that explains the format and holds
	# no requirement, so the gate's living-spec check passes on it (#533).
	copy "$DOCS_TEMPLATES/specs/README.md" "docs/specs/README.md"

	rm -rf "$DOCS_TEMPLATES"
	rmdir templates 2>/dev/null || true
	echo "  removed $DOCS_TEMPLATES (stamped into place)"
else
	echo "  skipped the documentation set — $DOCS_TEMPLATES not found"
fi
# K4 END
# ============================================================================
# --- copy in the CI workflow templates --------------------------------------
# The kit ships these under templates/ rather than .github/workflows/ because a
# TEMPLATE repository must not run its consumers' CI against its own tree — the
# docs gate expects a bootstrapped project, and the kit is deliberately not one.
# They become real workflows here, where there IS a project to gate.
#
# Never overwrites: a file already at the destination is somebody's decision.
if [ -d templates/workflows ]; then
	mkdir -p .github/workflows
	for wf in templates/workflows/*; do
		[ -e "$wf" ] || continue
		dest=".github/workflows/$(basename "$wf")"
		if [ -e "$dest" ]; then
			echo "  kept $dest (already present — not overwritten)"
		else
			cp "$wf" "$dest"
			echo "  copied $dest"
		fi
	done
	rm -rf templates/workflows
	rmdir templates 2>/dev/null || true
fi

# --- the declined optional skills (F6, #27, #130) ---------------------------
opt_decline

# Every other marked file (the manual's template was consumed above) carries
# its optional blocks in its own comment syntax; a declined tree must not
# mention the command anywhere (the opt-in suite holds it to that), so the
# blocks go with the skill — and accepted, only the scaffolding markers go.
for _p in $(opt_marked_files); do
	[ "$_p" = "$TEMPLATE" ] && continue
	[ -f "$_p" ] && opt_stamp "$_p"
done

# --- clean up the kit's own scaffolding -------------------------------------
for f in $KIT_ONLY; do
	if [ -e "$f" ]; then
		rm -f "$f"
		echo "  removed $f (kit-authoring only)"
	fi
done
# The ignore file's kit-only block (`# >>> kit-only` to `# <<< kit-only`)
# names the kit's own tools' scratch directories; the tools are gone, so the
# lines go with them, markers included.
if [ -f .gitignore ] && grep -q '^# >>> kit-only' .gitignore; then
	sed '/^# >>> kit-only/,/^# <<< kit-only/d' .gitignore >.gitignore.stamp && mv .gitignore.stamp .gitignore ||
		die "stripping the kit-only block from .gitignore failed"
	echo "  removed the kit-only block from .gitignore"
fi
# Only if now empty — a project that already has its own workflows keeps them.
rmdir src/tests src/agents src/trace src/trace_hooks src/forge_broker src/land src/root_guard src/skill_dispatch src/evidence src .claude/agents tests/fixtures/claude-code tests/fixtures/prices tests/fixtures setup tests .github/workflows .github/actions/program-on-path .github/actions .github 2>/dev/null || true

# --- the agent roster -------------------------------------------------------
# Asked LAST, after the tree is final, for two reasons. It is a question about
# models rather than about the kit, so it does not belong among the stamping;
# and it is the one question whose answer changes the next-steps note below.
# The trace question sits beside it, and its answer is said after the list.
agents_wizard "scripts/agents.config.sh"
trace_wizard "scripts/trace.config.sh"

# --- next steps -------------------------------------------------------------
cat <<EOF

Bootstrapped: $name

Next:
  1. sh scripts/check.sh          run the docs gate — it should pass now
  2. read AGENTS.md               it is loaded into every agent session; every
                                  line is yours to keep, cut, or replace.
                                  CLAUDE.md and GEMINI.md are one-line shims
                                  importing it — never edit those
  3. fill in the two articles     constitution/local-engineering.md.template
                                  constitution/local-workflow.md.template
                                  replace the marks, drop the .template suffix,
                                  then point AGENTS.md's article layer at them.
                                  The engineering article includes the
                                  mutation decision: name a tool and its
                                  on-demand command, or "none" with the reason —
                                  never leave it to silence (adapters/ holds
                                  worked wirings to copy the shape from).
                                  Its Architecture section carries the other
                                  day-one decision, the design brief: run
                                  /design-brief before the first feature diff
                                  — it designs the shape twice and records
                                  paradigm, style and context map after your
                                  yes, or "none" with the reason on each
  4. edit scripts/guards.config.sh
                                  the TDD pairing guard is INACTIVE until you
                                  set GUARD_SOURCE_RE to match your source
                                  trees. Until then it warns on every push and
                                  blocks nothing — on purpose, because it cannot
                                  know your layout and will not guess it.
  5. edit scripts/agents.config.sh
                                  map the four capability tiers (planner,
                                  implementer, mechanical, reviewer) onto your
                                  provider's model ids — the prompt above wrote
                                  whatever you answered, and nothing if you
                                  skipped. Unmapped is a working state: every
                                  tier then runs on the session's own model and
                                  the resolver warns once. The kit ships no
                                  model id on purpose — they rot. A tier may
                                  also name an AGENT HARNESS, which is how a
                                  reviewer reaches a different vendor than the
                                  implementer; that file says how, and
                                  scripts/agent-dispatch.sh --dry-run checks a
                                  wiring without spending a token.
                                  scripts/vocab.config.sh beside it needs no
                                  day-one edit: it arrived FILLED with the
                                  kit's own vocabularies, and is yours to
                                  widen the day a field's words change.
  6. fill in docs/diary.md        the "Current state" block at the top is what
                                  an agent reads first; README.md is stamped
                                  but thin — make it say what $name is
  7. git add -A && git commit     bootstrap committed nothing on purpose. The
                                  git hooks run the agentic-sdlc program: with
                                  none on PATH they refuse the commit, so
                                  install it first (the kit's install.sh)
  8. start your next agent session IN THIS DIRECTORY
                                  a harness discovers skills from the directory
                                  a session starts in, so the slash commands the
                                  manual's chain names are invisible to a session
                                  launched a level above. In Claude Code, /cd
                                  moves a live session here (2.1.246 or newer);
                                  --add-dir does it at startup

Both gates run automatically before every push (.githooks/pre-push), each with
its own loud bypass: PUSH_WITHOUT_DOCS=1 and PUSH_WITHOUT_TESTS=1. The matching
CI workflows were copied into .github/workflows/, so a local bypass only
defers the failure. Commit linting ships DISABLED as
.github/workflows/commitlint.yml.example — rename it once you have a runner.

Cross-provider AI review ships DISABLED the same way, as
.github/workflows/ai-review.example.yml: two advisory reviewers from two
vendors, firing on PR open. Add one or both provider secrets, then rename the
file — a provider with no secret skips itself, so one key is enough to start.
This is the review \`/implement\` requests when it delivers a pull request.

Collaborators cloning this repo run \`git config core.hooksPath .githooks\`
once — hooks path is per-clone config and cannot be committed — and install
the agentic-sdlc program the hooks run.

With node on PATH the gate runs the full docs-conformance harness
(scripts/docs-conformance); without it, a reduced POSIX fallback runs and says
so. The policy it enforces is data you own: scripts/docs-conformance/config.mjs
and scripts/docs-conformance/local-vocabulary.mjs.

The shared layer (see VERSION) is copied verbatim from the kit and is not
edited here. Everything else is yours.
EOF
trace_note

# ============================================================================
# F6 BEGIN — what each optional answer meant (#27, #130)
# ----------------------------------------------------------------------------
# Say it either way. "Nothing happened" is not a report: a project that skipped
# a skill needs to know it can still have it, and one that took it needs to
# know what the skill still waits on.
for _o in $OPTIONAL_SKILLS; do
	if [ "$(opt_choice "$_o")" = yes ]; then
		printf '\n%s\n' "$(opt_field "$_o" note_yes)"
	else
		printf '\n%s\n' "$(opt_field "$_o" note_no)"
	fi
done
# F6 END
# ============================================================================

# ============================================================================
# K5 BEGIN — the adapters pointer (#7)
# ----------------------------------------------------------------------------
# adapters/ is NOT copied, stamped or removed by this script (see KIT_ONLY
# above). It arrives dormant. All this block does is TELL you it is there —
# without a mention, a fresh project contains a directory nobody introduced,
# which is how reference material gets mistaken for a description of the
# project. A pointer, not a copy.
if [ -d adapters ]; then
	cat <<'EOF'
adapters/ holds worked reference wirings — one directory per stack, copied from
a real project with the reasoning left in. Nothing in it runs, nothing in it was
stamped, and no gate reads it: it is documentation you can copy from on the day
you configure a guard. Read adapters/README.md. If no adapter matches your
stack, `rm -rf adapters` is the right answer.
EOF
fi
# K5 END
# ============================================================================

# --- self-delete ------------------------------------------------------------
# Last, so a failure above leaves bootstrap runnable.
rm -f "$root/bootstrap.sh"
