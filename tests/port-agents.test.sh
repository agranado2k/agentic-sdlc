#!/bin/sh
# tests/port-agents.test.sh — wave 4 closes: the tier resolver and the kit's
# wrapper over it move into the program (PRD-18, T-126; port/R1, port/R2,
# port/R3).
#
# A wrong answer here changes which MODEL a spawn or a review runs on, and
# nothing else says so: an empty stdout is a working answer, "inherit the
# session's". So every case compares all three of stdout, stderr and status.
#
# WHAT IT HOLDS.
#
# - THE PROGRAM ANSWERS AS THE SH TOOLS DID (port/R3). `agentic-sdlc
#   agents-lib` and `agentic-sdlc agents-kit` — ruling 5's subcommands for
#   scripts/agents.lib.sh and scripts/agents.kit.sh — take the sh files'
#   arguments and environment and give their stdout, stderr and status byte
#   for byte. THE REFERENCE is the two sh files as they were before the port,
#   at REF_COMMIT, extracted with git. Each side answers from a fixture tree
#   of its own, built alike, whose path is written SIDE before comparing; the
#   forward's side is the same tree the program's is.
#
# - A POLICY FILE IS READ, NEVER RUN (port/R3; docs/specs/port.md, rulings 6
#   to 8). The one place the program is NOT the sh tool, which sourced it: any
#   line that is not a comment, a blank or an assignment is one line on stderr
#   and exit 78, nothing on stdout, and the command in it never runs. The
#   banner proves the sh tool ran it.
#
# - THE SOURCED FORM STILL ANSWERS (port/R1, port/R3; ruling 2). The suites
#   source agents.lib.sh and no file under tests/ changes in the port, so the
#   file stays sourceable and defines resolve_tier, agents_tier_names and
#   agents_split_harness, each one line calling the program. A child process
#   sees only what its caller exports and sets nothing in it, so the cases are
#   the ones that go wrong in silence: each input SET AND NOT EXPORTED, the
#   once-per-process warnings over several calls, and the two variables
#   agents_split_harness leaves its caller.
#
# - NO CALLER IS LEFT ON AN UNSET VARIABLE (port/R2). scripts/budget.lib.sh
#   stays sh (ruling 11) and read the agents policy by sourcing the resolver:
#   left as it is, every budget number a project set would fall back to the
#   default with nothing said. Its numbers are compared with the sh tool's,
#   with the program on PATH and with none — tests/lib.sh runs it either way.
#   A tripwire then logs every read of the resolver by each tool that asks it:
#   each must RUN it, none source it.
#
# - THE FILES ARE THE FORWARDS (port/R2). agents.kit.sh is ruling 5's one
#   line. agents.lib.sh is both sourced and run, which no shape in the
#   inventory's checker covers, so that checker gains one; what is asked here
#   is that it takes this file and still names an sh body added to it.
#
# - THE SUITES PASS AGAINST THE FORWARDS (port/R1), but for ONE check, which
#   appends a function of its own to a copy of agents.lib.sh and expects the
#   kit wrapper to source it. No forward sources anything: see
#   CANNOT_PASS below, and T-126's Acceptance.
#
# HERMETIC. Every run is `env -i`, its policies fixtures, a scratch HOME and
# TMPDIR, git held below the scratch directory, and a refusing stand-in first
# on PATH for every agent CLI and for systemd-run. The program is built here,
# from this tree, by tests/lib.sh's t_build_program: no cargo, or a failed
# build, FAILS every case naming why — never a skip. REF_COMMIT must be
# reachable: a shallow clone fails the reference banner, naming why.
#
# One banner per acceptance test, each named on T-126's `Accept-test:` lines.
#
# Kit-only: bootstrap.sh's KIT_ONLY list deletes it, like every suite.
#
# Usage: sh tests/port-agents.test.sh

set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
# shellcheck source=./lib.sh
. "$ROOT/tests/lib.sh"
cd "$ROOT" || exit 2
t_init
SCRATCH=$(cd "$SCRATCH" && pwd -P)

REF_COMMIT=746d13d4bf4dda605ce2afeaa4dafc49ed2296f7
BASE_PATH=$PATH
NOTE_TAIL="the agentic-sdlc program is not installed — install it with the kit's install.sh (UPDATING.md)"
NL='
'

# --- the program ----------------------------------------------------------------
banner "Build the agentic-sdlc program from this tree"
if BIN=$(t_build_program "$ROOT" "$SCRATCH/build.log"); then
	pass "built $BIN"
else
	fail "$BIN"
	BIN=/nonexistent/agentic-sdlc
fi

# NOPROG_PATH — this machine's PATH with every directory holding an
# agentic-sdlc taken out; cargo's own goes with it, so a tool a suite needs
# from there is linked back beside the built program.
NOPROG_PATH=
_ifs=$IFS
IFS=:
for _d in $BASE_PATH; do
	[ -n "$_d" ] && [ ! -x "$_d/agentic-sdlc" ] || continue
	NOPROG_PATH="${NOPROG_PATH:+$NOPROG_PATH:}$_d"
done
IFS=$_ifs
STUBS="$SCRATCH/stubs"
PROGDIR="$SCRATCH/progbin"
TOOLDIR="$SCRATCH/toolbin"
mkdir -p "$STUBS" "$PROGDIR" "$TOOLDIR" "$SCRATCH/home" "$SCRATCH/tmp"
ln -s "$BIN" "$PROGDIR/agentic-sdlc"
for _t in cargo rustc; do
	_p=$(command -v "$_t") && ln -s "$_p" "$TOOLDIR/$_t"
done
for _c in claude codex gemini opencode cursor-agent aider systemd-run; do
	printf '#!/bin/sh\necho "%s $*" >>"%s"\nexit 99\n' "$_c" "$SCRATCH/cli-calls" >"$STUBS/$_c"
	chmod +x "$STUBS/$_c"
done
NOPROG="$STUBS:$NOPROG_PATH"
WITHPROG="$STUBS:$PROGDIR:$NOPROG_PATH"

# --- the reference: the sh tools before the port ----------------------------------
banner "Extract the sh tools as they were before the port"
REF="$SCRATCH/reference"
mkdir -p "$REF"
if git -C "$ROOT" cat-file -e "$REF_COMMIT^{commit}" 2>/dev/null &&
	git -C "$ROOT" archive "$REF_COMMIT" scripts | tar -x -C "$REF"; then
	pass "scripts/ at $REF_COMMIT"
else
	fail "REF_COMMIT $REF_COMMIT is not in this clone — fetch the full history (fetch-depth: 0)"
fi
for _f in agents.lib.sh agents.kit.sh; do
	[ -f "$REF/scripts/$_f" ] && ! grep -q 'agentic-sdlc agents-' "$REF/scripts/$_f" &&
		pass "the reference $_f is an sh body" || fail "no sh body for $_f at REF_COMMIT"
done

# ================================================================================
# The fixture trees
# ================================================================================
W="$SCRATCH/w"
P="$W/policies"
mkdir -p "$P"

cat >"$P/full.sh" <<'EOF'
# every tier, and two domains
AGENT_TIER_PLANNER='model-plan'
AGENT_TIER_IMPLEMENTER="model-build"   # the builder
AGENT_TIER_MECHANICAL=model-mech
AGENT_TIER_REVIEWER='model-review'
AGENT_TIER_IMPLEMENTER_CONTENT='model-prose'
AGENT_TIER_IMPLEMENTER_HTML_REPORT='model-html'
AGENT_TIER_REVIEWER_SELF_IMPLEMENTED='model-build'
AGENT_TIER_MECHANICAL_JUDGE=''
EOF
cat >"$P/empty.sh" <<'EOF'
AGENT_TIER_PLANNER=''
AGENT_TIER_IMPLEMENTER=''
AGENT_TIER_MECHANICAL=''
AGENT_TIER_REVIEWER=''
EOF
: >"$P/nothing.sh"
# A value naming an earlier one, a list over two lines, an old global's name.
cat >"$P/refs.sh" <<'EOF'
AGENT_TIERS='alpha beta'
BIG='model-big'
AGENT_TIER_PLANNER="$BIG"
AGENT_TIER_IMPLEMENTER="${BIG}-2"
AGENT_TIER_REVIEWER=$AGENT_TIER_PLANNER
AGENT_TIER_REVIEWER_FALLBACK='model-two
	model-three'
AGENT_CASCADE_MECHANICAL='model-cheap'
AGENT_WINDOW_SESSIONS='3'
EOF
cat >"$P/walk.sh" <<'EOF'
AGENT_HARNESSES='other'
AGENT_TIER_PLANNER='model-strong'
AGENT_TIER_IMPLEMENTER='model-build'
AGENT_TIER_REVIEWER='model-review'
AGENT_TIER_REVIEWER_SELF_IMPLEMENTED='model-build'
AGENT_TIER_REVIEWER_CROSSED='other:model-far'
AGENT_TIER_REVIEWER_FALLBACK='model-review other:model-far model-last'
EOF
cat >"$P/harness.sh" <<'EOF'
AGENT_HARNESSES='alpha
	gamma'
AGENT_TIER_PLANNER='alpha:model-a'
AGENT_TIER_IMPLEMENTER='alph:model-a'
AGENT_TIER_IMPLEMENTER_CONTENT='gamma:runtime:8b'
AGENT_TIER_MECHANICAL='Alpha:model-a'
AGENT_TIER_REVIEWER='gamma:'
EOF
cat >"$P/colons.sh" <<'EOF'
AGENT_TIER_PLANNER='local:tag-7'
AGENT_TIER_REVIEWER='local:tag-8'
EOF
cat >"$P/ids.sh" <<'EOF'
AGENT_HARNESSES='other'
AGENT_TIER_PLANNER='maker-wise-3'
AGENT_TIER_IMPLEMENTER='maker-big-2'
AGENT_TIER_MECHANICAL='maker-big-2'
AGENT_TIER_REVIEWER='other:remote-x'
AGENT_TIER_REVIEWER_FALLBACK='maker-mid-1 local:tag-7'
AGENT_CASCADE_MECHANICAL='maker-cheap-0'
EOF
for _w in 2 9 0 05 many; do printf "AGENT_WINDOW_SESSIONS='%s'\n" "$_w" >"$P/window-$_w.sh"; done
POLICIES='full empty nothing refs walk harness colons'

# The kit wrapper's policies, one per AGENT_HARNESS_SELF.
# kit_policies <scripts dir>
kit_policies() {
	cat >"$1/agents.kit.config.sh" <<'EOF'
AGENT_HARNESSES='other'
AGENT_TIER_PLANNER='vendor-strong-9'
AGENT_TIER_IMPLEMENTER='vendor-mid-4-20260101'
AGENT_TIER_IMPLEMENTER_CONTENT='vendor-prose-3'
AGENT_TIER_MECHANICAL='plainword'
AGENT_TIER_REVIEWER='vendor-strong-9'
AGENT_TIER_REVIEWER_SELF_IMPLEMENTED='vendor-mid-4-20260101'
AGENT_TIER_REVIEWER_FALLBACK='vendor-strong-8 other:vendor-strong-5 vendor-third-3'
AGENT_KIT_PROVIDER_CLAUDE_CODE='home'
AGENT_KIT_PROVIDER_OTHER='away'
AGENT_KIT_VERIFIER_CANDIDATES='vendor-mid-1 other:rival-one-2 other:rival-two-3'
AGENT_WINDOW_SESSIONS='6'
EOF
	# A reviewer that follows a family by its bare word, its fallback fenced to
	# a diff that family wrote.
	cat >"$1/agents.kit.fence.config.sh" <<'EOF'
AGENT_TIER_PLANNER='strong'
AGENT_TIER_IMPLEMENTER='vendor-strong-4'
AGENT_TIER_MECHANICAL='small'
AGENT_TIER_REVIEWER='small'
AGENT_TIER_REVIEWER_FALLBACK='strong vendor-third-3'
AGENT_KIT_REVIEWER_FALLBACK_SERVES='own-family'
AGENT_KIT_PROVIDER_FENCE='home'
AGENT_KIT_VERIFIER_CANDIDATES=''
EOF
	sed "s/own-family/any/" "$1/agents.kit.fence.config.sh" >"$1/agents.kit.unfenced.config.sh"
	sed "s/own-family/own-famly/" "$1/agents.kit.fence.config.sh" >"$1/agents.kit.misfenced.config.sh"
	# The reviewer crosses, and a declared prefix is malformed.
	cat >"$1/agents.kit.far.config.sh" <<'EOF'
AGENT_HARNESSES='other Shout'
AGENT_TIER_PLANNER='other:vendor-strong-9'
AGENT_TIER_REVIEWER='other:vendor-small-2'
AGENT_TIER_REVIEWER_FALLBACK='Shout:vendor-strong-5 vendor-third-3'
AGENT_KIT_PROVIDER_FAR='away'
AGENT_KIT_PROVIDER_OTHER='home'
AGENT_KIT_VERIFIER_CANDIDATES='lost:x-y-1 other:vendor-mid-1'
EOF
	printf "AGENT_TIER_PLANNER=''\n" >"$1/agents.kit.sparse.config.sh"
}

# make_side <side> <dir holding the two tools> — repo/ (the tools and every
# policy under scripts/, a copy of the resolver under tools/), loose/ (the
# resolver and a policy beside it, in no repository), bare/ (a repository
# with the resolver and no policy).
make_side() {
	_ms="$W/$1"
	mkdir -p "$_ms/repo/scripts" "$_ms/repo/tools" "$_ms/repo/docs" "$_ms/loose" "$_ms/bare/tools"
	cp "$2/agents.lib.sh" "$2/agents.kit.sh" "$_ms/repo/scripts/"
	cp "$2/agents.lib.sh" "$_ms/repo/tools/"
	cp "$2/agents.lib.sh" "$_ms/loose/"
	cp "$2/agents.lib.sh" "$_ms/bare/tools/"
	cp "$P/full.sh" "$_ms/repo/scripts/agents.config.sh"
	cp "$P/walk.sh" "$_ms/loose/agents.config.sh"
	kit_policies "$_ms/repo/scripts"
	git init -q "$_ms/repo"
	git init -q "$_ms/bare"
}
make_side ref "$REF/scripts"
make_side prg "$ROOT/scripts"
# A stranger's repository, whose policy no resolver of ours may read.
mkdir -p "$W/foreign/scripts"
printf "AGENT_TIER_PLANNER='model-the-stranger-chose'\n" >"$W/foreign/scripts/agents.config.sh"
git init -q "$W/foreign"

# ================================================================================
# The runner
# ================================================================================
# A case is a tool (TOOL, a path in the side's tree), its arguments, CASE_ENV (NAME=value, one per line; SIDE is the side's tree) and
# CASE_CWD.
GROUP_N=0
GROUP_BAD=0
CASE_ENV=
CASE_CWD=

# run_side <ref|prog|fwd> <prefix> <tool, relative> <subcommand> <args…>
run_side() {
	_rs_side=$1 _rs_p=$2 _rs_tool=$3 _rs_sub=$4
	shift 4
	_rs_t="$W/prg" _rs_path=$WITHPROG
	[ "$_rs_side" != ref ] || { _rs_t="$W/ref" _rs_path=$NOPROG; }
	_rs_cwd=$(printf '%s' "${CASE_CWD:-SIDE/repo}" | sed "s#SIDE#$_rs_t#")
	(
		cd "$_rs_cwd" || exit 2
		IFS=$NL
		set -f
		# shellcheck disable=SC2046  # one assignment per line, split there on purpose
		set -- "$_rs_side" "$_rs_t" "$_rs_tool" "$_rs_sub" $(printf '%s' "$CASE_ENV" | sed "s#SIDE#$_rs_t#g") -- "$@"
		unset IFS
		_rs_side=$1 _rs_t=$2 _rs_tool=$3 _rs_sub=$4
		shift 4
		# The assignments go before the command, the arguments after it.
		_rs_n=0
		for _rs_a; do
			[ "$_rs_a" != -- ] || break
			_rs_n=$((_rs_n + 1))
		done
		_rs_i=0
		_rs_total=$#
		while [ "$_rs_i" -lt "$_rs_total" ]; do
			_rs_i=$((_rs_i + 1))
			_rs_a=$1
			shift
			if [ "$_rs_i" -eq $((_rs_n + 1)) ]; then
				# the `--` becomes the command
				if [ "$_rs_side" = prog ]; then
					set -- "$@" AGENTIC_SDLC_SCRIPT="$_rs_t/$_rs_tool" "$BIN" "$_rs_sub"
				else
					set -- "$@" sh "$_rs_t/$_rs_tool"
				fi
			else
				set -- "$@" "$_rs_a"
			fi
		done
		exec env -i PATH="$_rs_path" HOME="$SCRATCH/home" TMPDIR="$SCRATCH/tmp" LC_ALL=C \
			AGENTIC_SDLC_FEED=off GIT_CEILING_DIRECTORIES="$SCRATCH" "$@"
	) </dev/null >"$_rs_p.out" 2>"$_rs_p.err"
	echo $? >"$_rs_p.st"
	sed "s#$_rs_t#SIDE#g" "$_rs_p.err" >"$_rs_p.n" && mv "$_rs_p.n" "$_rs_p.err"
	sed "s#$_rs_t#SIDE#g" "$_rs_p.out" >"$_rs_p.n" && mv "$_rs_p.n" "$_rs_p.out"
}

# said <prefix> — one run in a failure message.
said() {
	printf 'status %s, stdout "%s", stderr "%s"' "$(cat "$1.st")" "$(tr '\n' '/' <"$1.out" | cut -c1-120)" "$(tr '\n' '/' <"$1.err" | cut -c1-260)"
}
same() { cmp -s "$1.out" "$2.out" && cmp -s "$1.err" "$2.err" && cmp -s "$1.st" "$2.st"; }

# c <label> <args…> — the case on PAIR_A and PAIR_B, the tool under test TOOL.
TOOL=repo/scripts/agents.lib.sh
c() {
	_c_l=$1
	shift
	case $TOOL in *kit.sh) _c_sub=agents-kit ;; *) _c_sub=agents-lib ;; esac
	run_side "$PAIR_A" "$SCRATCH/a" "$TOOL" "$_c_sub" "$@"
	run_side "$PAIR_B" "$SCRATCH/b" "$TOOL" "$_c_sub" "$@"
	GROUP_N=$((GROUP_N + 1))
	same "$SCRATCH/a" "$SCRATCH/b" && return 0
	GROUP_BAD=$((GROUP_BAD + 1))
	[ "$GROUP_BAD" -le 3 ] || return 0
	fail "$_c_l [$(printf '%s' "$CASE_ENV" | tr '\n' ' ') $*]"
	echo "        | $PAIR_A: $(said "$SCRATCH/a")"
	echo "        | $PAIR_B: $(said "$SCRATCH/b")"
}
# group <what> <floor> — close the cases run since the last group.
group() {
	if [ "$GROUP_BAD" != 0 ]; then
		fail "$1: $GROUP_BAD of $GROUP_N cases differ"
	elif [ "$GROUP_N" -lt "$2" ]; then
		fail "$1: only $GROUP_N cases ran, expected $2"
	else
		pass "$1: $GROUP_N cases"
	fi
	GROUP_N=0 GROUP_BAD=0 CASE_ENV= CASE_CWD=
}

# ================================================================================
# The cases
# ================================================================================
tier_cases() {
	for _p in $POLICIES; do
		CASE_ENV="AGENTS_CONFIG=$P/$_p.sh"
		for _t in planner implementer mechanical reviewer; do
			for _f in '' --model --harness; do
				c "$_p" ${_f:+"$_f"} "$_t"
			done
			for _dm in content html-report no-such; do
				c "$_p, a domain" "$_t" "$_dm"
			done
		done
		c "$_p, a domain's harness" --harness implementer content
	done
	CASE_ENV="AGENTS_CONFIG=$P/empty.sh${NL}AGENTS_TIER_QUIET=1"
	for _t in planner reviewer; do c "quiet" "$_t"; done
	CASE_ENV="AGENTS_CONFIG=$P/harness.sh${NL}AGENTS_TIER_QUIET=1"
	for _t in planner implementer mechanical reviewer; do c "quiet" "$_t"; done
	group "$1: every tier, mode and domain over every policy" 181
}
walk_cases() {
	for _p in walk full refs empty harness; do
		for _s in '' model-build model-review model-far other:model-far nobody; do
			for _u in '' model-review 'model-review model-last' 'model-far  nobody' 'model-build model-review model-far model-last model-big model-two model-three'; do
				[ -n "$_s$_u" ] || continue
				CASE_ENV="AGENTS_CONFIG=$P/$_p.sh"
				[ -z "$_s" ] || CASE_ENV="$CASE_ENV${NL}AGENT_SESSION_MODEL=$_s"
				[ -z "$_u" ] || CASE_ENV="$CASE_ENV${NL}AGENT_UNREACHABLE_MODELS=$_u"
				c "$_p" reviewer
				[ "$_p" = walk ] || continue
				c "$_p" --model reviewer self-implemented
				c "$_p" --harness reviewer crossed
			done
		done
	done
	CASE_ENV="AGENTS_CONFIG=$P/walk.sh${NL}AGENT_SESSION_MODEL=model-build${NL}AGENT_UNREACHABLE_MODELS=model-build"
	for _t in planner implementer mechanical; do c "only the reviewer walks" "$_t"; done
	CASE_ENV="AGENTS_CONFIG=$P/walk.sh${NL}AGENT_UNREACHABLE_MODELS=nobody model-review${NL}AGENTS_TIER_QUIET=1"
	c "quiet" reviewer
	group "$1: the reviewer's walk past the session's and the unreachable models" 207
}
error_cases() {
	CASE_ENV="AGENTS_CONFIG=$P/full.sh"
	c "no arguments"
	c "an empty tier" ''
	c "three arguments" implementer content more
	c "a flag and no tier" --model
	c "two flags" --harness --model planner
	c "an unknown flag" --harnes planner
	for _t in implementor Planner 'planner implementer' -x '$(echo planner)' resolve_tier agents_tier_names; do c "an unknown tier" "$_t"; done
	for _dm in '' CONTENT 9a a_b 'a b' -a '$(echo x)' 'a;b'; do c "a malformed domain" implementer "$_dm"; done
	c "an unknown tier and a malformed domain" nobody CONTENT
	CASE_ENV="AGENTS_CONFIG=$P/absent.sh"
	c "a named policy that is missing" planner
	c "an unknown tier before the policy is read" nobody
	c "--ids with it" --ids
	c "--session-cap with it" --session-cap 4
	group "$1: the caller's errors" 26
}
list_cases() {
	for _p in $POLICIES ids; do
		CASE_ENV="AGENTS_CONFIG=$P/$_p.sh"
		c "$_p" --ids
	done
	c "--ids and a tier" --ids planner
	CASE_ENV="AGENTS_CONFIG=$P/ids.sh${NL}AGENT_TIER_PLANNER=from-the-environment${NL}AGENT_TIER_PLANNER_DRAFT=exported-7"
	c "an exported name the policy does not assign" --ids
	for _p in full window-2 window-9 window-0 window-05 window-many absent; do
		CASE_ENV="AGENTS_CONFIG=$P/$_p.sh"
		for _n in 1 2 4 10; do c "$_p" --session-cap "$_n"; done
	done
	CASE_ENV="AGENTS_CONFIG=$P/window-2.sh"
	c "no cap" --session-cap
	c "two caps" --session-cap 3 4
	for _n in '' 0 05 -1 3x '3 4'; do c "a bad cap" --session-cap "$_n"; done
	group "$1: --ids and --session-cap" 46
}
# Where the policy comes from: the resolver's own repository, then beside it,
# never the caller's directory.
place_cases() {
	for _cw in SIDE/repo SIDE/repo/docs "$W/foreign" "$SCRATCH/tmp"; do
		for _tl in scripts tools; do
			TOOL=repo/$_tl/agents.lib.sh CASE_CWD=$_cw
			c "the resolver's own repository" planner
			c "the resolver's own repository" --ids
		done
		TOOL=loose/agents.lib.sh
		c "beside the resolver" planner
		TOOL=bare/tools/agents.lib.sh
		c "no policy anywhere" planner
		c "no policy anywhere" --ids
		c "no policy anywhere" --session-cap 5
	done
	# An exported tier answers only where no policy assigns it.
	CASE_ENV="AGENT_TIER_PLANNER=from-the-environment"
	c "an exported tier and no policy" planner
	TOOL=repo/scripts/agents.lib.sh
	c "an exported tier and a policy that maps it" planner
	CASE_ENV="AGENTS_CONFIG=" CASE_CWD=
	c "an empty AGENTS_CONFIG" planner
	CASE_ENV="AGENTS_CONFIG=scripts/agents.kit.fence.config.sh"
	c "a relative AGENTS_CONFIG" planner
	CASE_CWD=SIDE/repo/docs
	c "a relative AGENTS_CONFIG, from elsewhere" planner
	TOOL=repo/scripts/agents.lib.sh
	group "$1: where the policy is found" 37
}
lib_cases() {
	TOOL=repo/scripts/agents.lib.sh
	tier_cases "$1"
	walk_cases "$1"
	error_cases "$1"
	list_cases "$1"
	place_cases "$1"
}

KITS='default fence unfenced misfenced far sparse no-such-policy'
kit_env() {
	CASE_ENV=
	[ "$1" = default ] || CASE_ENV="AGENT_HARNESS_SELF=$1"
}
kit_plain_cases() {
	for _k in $KITS; do
		kit_env "$_k"
		c "$_k" --policy
		for _t in planner implementer mechanical reviewer; do
			for _f in '' --model --harness --alias; do c "$_k" ${_f:+"$_f"} "$_t"; done
		done
		c "$_k" implementer content
		c "$_k" --alias implementer content
		c "$_k" --ids
		c "$_k" --session-cap 9
	done
	CASE_ENV="AGENT_HARNESS_SELF=claude-code"
	c "the default harness, named" planner
	CASE_ENV="AGENTS_CONFIG=$P/walk.sh"
	c "the wrapper's own choice over an inherited AGENTS_CONFIG" planner
	c "the wrapper's own choice over an inherited AGENTS_CONFIG" --policy
	CASE_ENV="AGENT_HARNESS_SELF=../x;y"
	c "a harness name that names no file" --policy
	CASE_ENV=
	c "no arguments"
	c "--alias and no tier" --alias
	c "--alias, an unknown tier" --alias janitor
	c "--alias, a malformed domain" --alias implementer CONTENT
	c "an unknown tier" janitor
	c "an unknown flag" --frob planner
	c "--rung on a tier with no verifier" --rung planner
	c "three arguments" implementer content more
	group "$1: every kit policy, tier and form" 159
}
kit_walk_cases() {
	for _k in default fence unfenced misfenced far sparse; do
		for _s in '' small strong vendor-strong-4 vendor-small-7 vendor-third-9 vendor-mid-4-20260101; do
			for _u in '' small strong 'small strong' 'vendor-strong-9 nosuch' 'vendor-small-7 vendor-third-3'; do
				[ -n "$_s$_u" ] || continue
				kit_env "$_k"
				[ -z "$_s" ] || CASE_ENV="$CASE_ENV${NL}AGENT_SESSION_MODEL=$_s"
				[ -z "$_u" ] || CASE_ENV="$CASE_ENV${NL}AGENT_UNREACHABLE_MODELS=$_u"
				c "$_k" --alias reviewer self-implemented
			done
		done
		kit_env "$_k"
		CASE_ENV="$CASE_ENV${NL}AGENT_SESSION_MODEL=strong${NL}AGENT_UNREACHABLE_MODELS=small"
		c "$_k" reviewer
		c "$_k" --model reviewer
		c "$_k" --harness reviewer
		c "$_k" reviewer CONTENT
		c "$_k" --alias planner
		CASE_ENV="$CASE_ENV${NL}AGENTS_TIER_QUIET=1"
		c "$_k, quiet" reviewer
	done
	group "$1: the family bridge and the fence" 282
}
kit_verifier_cases() {
	for _k in default fence far sparse no-such-policy; do
		for _s in '' vendor-strong-9 vendor-mid-4 other:rival-two-3 else:x-y-1 small; do
			for _u in '' rival-one-2 'other:rival-one-2 rival-two-3' 'rival strong' 'rival mid strong third small'; do
				kit_env "$_k"
				[ -z "$_s" ] || CASE_ENV="$CASE_ENV${NL}AGENT_SESSION_MODEL=$_s"
				[ -z "$_u" ] || CASE_ENV="$CASE_ENV${NL}AGENT_UNREACHABLE_MODELS=$_u"
				c "$_k" --model reviewer cross-provider
			done
		done
	done
	for _s in vendor-strong-9 other:rival-two-3 nobody; do
		kit_env default
		CASE_ENV="AGENT_SESSION_MODEL=$_s"
		for _f in '' --harness --alias --rung --ids --frob; do c "forms" ${_f:+"$_f"} reviewer cross-provider; done
		CASE_ENV="$CASE_ENV${NL}AGENTS_TIER_QUIET=1"
		c "quiet" --rung reviewer cross-provider
	done
	group "$1: the verifier's two rungs" 171
}
kit_cases() {
	TOOL=repo/scripts/agents.kit.sh
	kit_plain_cases "$1"
	kit_walk_cases "$1"
	kit_verifier_cases "$1"
}

# --- R3: the run form -------------------------------------------------------------
banner "R3 the-programs-resolver-prints-the-sh-resolvers-lines-and-statuses"
PAIR_A=ref PAIR_B=prog
lib_cases "the resolver"

banner "R3 the-programs-kit-wrapper-prints-the-sh-wrappers-lines-and-statuses"
kit_cases "the wrapper"
# Run away from the kit's root, the wrapper finds no policy. The words are the
# shell's own, so only this is asked: never an answer, never exit 0.
CASE_ENV= CASE_CWD="$SCRATCH/tmp"
run_side prog "$SCRATCH/a" repo/scripts/agents.kit.sh agents-kit planner
[ "$(cat "$SCRATCH/a.st")" != 0 ] && [ ! -s "$SCRATCH/a.out" ] && [ -s "$SCRATCH/a.err" ] &&
	pass "away from the kit's root the wrapper refuses, aloud, naming no model" ||
	fail "away from the kit's root the wrapper should refuse: $(said "$SCRATCH/a")"
CASE_CWD=

banner "R3 each-forward-gives-what-the-program-gives"
PAIR_A=prog PAIR_B=fwd
lib_cases "the resolver's forward"
kit_cases "the wrapper's forward"

# --- R3: a policy is read, never run ------------------------------------------------
banner "R3 a-policy-line-that-is-no-assignment-is-refused-and-never-run"
RAN="$SCRATCH/the-policy-ran"
# refused <n> <bad line…> — a policy whose line 2 is that, over both tools.
refused() {
	_rf_n=$1
	shift
	_rf_f="$P/bad-$_rf_n.sh"
	printf "AGENT_TIER_PLANNER='model-plan'\n%s\nAGENT_TIER_REVIEWER='model-review'\n" "$*" >"$_rf_f"
	for _sd in ref prg; do cp "$_rf_f" "$W/$_sd/repo/scripts/agents.kit.bad.config.sh"; done
	TOOL=repo/scripts/agents.lib.sh _rf_sub=agents-lib _rf_name=$_rf_f
	CASE_ENV="AGENTS_CONFIG=$_rf_f"
	for _rf_a in planner '--harness planner' 'reviewer content' --ids '--session-cap 4'; do refuse_one; done
	TOOL=repo/scripts/agents.kit.sh _rf_sub=agents-kit _rf_name=scripts/agents.kit.bad.config.sh
	CASE_ENV="AGENT_HARNESS_SELF=bad"
	for _rf_a in planner '--alias planner' --ids; do refuse_one; done
	CASE_ENV="AGENT_HARNESS_SELF=bad${NL}AGENT_SESSION_MODEL=model-plan${NL}AGENT_UNREACHABLE_MODELS=x"
	for _rf_a in reviewer '--alias reviewer' '--rung reviewer cross-provider'; do refuse_one; done
	if [ "$_rf_bad" = 0 ]; then
		pass "$*: exit 78 and the one line, from 11 command lines"
	fi
	_rf_bad=0
}
_rf_bad=0
refuse_one() {
	rm -f "$RAN"
	# shellcheck disable=SC2086  # the arguments, words by construction
	run_side prog "$SCRATCH/a" "$TOOL" "$_rf_sub" $_rf_a
	_rf_want="x $_rf_name:2: not a comment, a blank or an assignment — a policy file is read, never run"
	if [ "$(cat "$SCRATCH/a.st")" = 78 ] && [ ! -s "$SCRATCH/a.out" ] && [ "$(cat "$SCRATCH/a.err")" = "$_rf_want" ] && [ ! -e "$RAN" ]; then
		return 0
	fi
	_rf_bad=$((_rf_bad + 1))
	[ "$_rf_bad" -gt 2 ] || fail "$_rf_sub $_rf_a over '$(sed -n 2p "$P/bad-$_rf_n.sh")': want exit 78 and '$_rf_want', got $(said "$SCRATCH/a")$([ ! -e "$RAN" ] || echo ' — and the line RAN')"
}
refused 1 ": >'$RAN'"
refused 2 "AGENT_TIER_IMPLEMENTER=\$(: >'$RAN'; echo model-run)"
refused 3 "[ -z \"\${CI:-}\" ] || AGENT_TIER_PLANNER='other'"
rm -f "$RAN"
CASE_ENV="AGENTS_CONFIG=$P/bad-1.sh"
run_side ref "$SCRATCH/a" repo/scripts/agents.lib.sh agents-lib planner
[ -e "$RAN" ] && [ "$(cat "$SCRATCH/a.out")" = model-plan ] && pass "the sh resolver ran that command and answered: the difference is real" ||
	fail "the sh resolver did not run the planted command: $(said "$SCRATCH/a")"
CASE_ENV="AGENTS_CONFIG=$P/bad-1.sh"
run_side prog "$SCRATCH/a" repo/scripts/agents.lib.sh agents-lib nobody
[ "$(cat "$SCRATCH/a.st")" = 2 ] && pass "a caller's own error is still exit 2, before the policy is read" ||
	fail "an unknown tier over a bad policy: $(said "$SCRATCH/a")"
CASE_ENV="AGENT_HARNESS_SELF=bad"
run_side prog "$SCRATCH/a" repo/scripts/agents.kit.sh agents-kit --policy
[ "$(cat "$SCRATCH/a.st")" = 0 ] && [ "$(cat "$SCRATCH/a.out")" = scripts/agents.kit.bad.config.sh ] &&
	pass "--policy names the file without reading it" || fail "--policy over a bad policy: $(said "$SCRATCH/a")"
rm -f "$RAN"

# --- what a forward is ------------------------------------------------------------
# code_of <file> — its lines after the shebang, comments and blanks out.
code_of() { sed '1d' "$1" | grep -vE '^[[:space:]]*(#|$)'; }
LIB_FILE="$ROOT/scripts/agents.lib.sh"
KIT_FILE="$ROOT/scripts/agents.kit.sh"
GUARD_HEAD='command -v agentic-sdlc >/dev/null 2>&1 || { echo "x '
KIT_LINE="${GUARD_HEAD}agents.kit: $NOTE_TAIL\" >&2; exit 127; }; AGENTIC_SDLC_SCRIPT=\$0 exec agentic-sdlc agents-kit \"\$@\""
kit_is_forward() { [ "$(head -1 "$KIT_FILE")" = '#!/bin/sh' ] && [ "$(code_of "$KIT_FILE")" = "$KIT_LINE" ]; }
# The library's: one-line assignments that run nothing, one-line functions
# that each call `agentic-sdlc agents-lib`, and one run line, the last, that
# execs it. Nothing else — no policy variable, no sourcing, no eval.
lib_why() {
	[ "$(head -1 "$LIB_FILE")" = '#!/bin/sh' ] || echo "no shebang"
	code_of "$LIB_FILE" | awk '
		{ last = $0 }
		/^[A-Za-z_][A-Za-z0-9_]*=/ { if (/[`]|[$][(]/) print "an assignment runs a command: " substr($0, 1, 80); next }
		/^[A-Za-z_][A-Za-z0-9_]*[(][)] [{] .*agentic-sdlc agents-lib .*[}]$/ { fns++; next }
		/exec agentic-sdlc agents-lib "[$]@"/ { runs++; next }
		{ if (odd++ < 3) print "an sh body line: " substr($0, 1, 80) }
		END {
			if (!fns) print "no function calls agentic-sdlc agents-lib"
			if (runs != 1 || last !~ /exec agentic-sdlc agents-lib "[$]@"/) print "it does not end in one line that execs agentic-sdlc agents-lib"
		}'
	code_of "$LIB_FILE" | grep -qE 'AGENT_TIER_|(^|[;&{ ])(eval|\.|source) ' && echo "it still reads a policy or evaluates text"
	return 0
}
lib_is_forward() { [ -z "$(lib_why)" ]; }

# --- R3: the sourced form -----------------------------------------------------------
banner "R3 the-sourced-form-answers-as-the-sh-library-did"
lib_is_forward && pass "the file sourced here is the forward" ||
	fail "scripts/agents.lib.sh is not yet the forward, so these cases judge the sh library against itself: $(lib_why | head -1)"
# src <shell> <label> <body> — the body with the library's path in $1 and the
# policies' directory in $2, on each side; nothing is exported to it. Every
# body ends by printing a status, so a caller the library ended is seen.
SRC_SHELLS='sh bash'
SRC_ENV= SRC_ARG0=
command -v zsh >/dev/null 2>&1 && SRC_SHELLS="$SRC_SHELLS zsh" || note "zsh is not installed here — its sourcing cases did not run"
src_one() {
	_so_t="$W/prg" _so_path=$WITHPROG
	[ "$1" != ref ] || { _so_t="$W/ref" _so_path=$NOPROG; }
	(
		cd "$W/foreign" || exit 2
		# shellcheck disable=SC2086  # SRC_ENV is NAME=value words
		exec env -i PATH="$_so_path" HOME="$SCRATCH/home" TMPDIR="$SCRATCH/tmp" LC_ALL=C AGENTIC_SDLC_FEED=off \
			GIT_CEILING_DIRECTORIES="$SCRATCH" ${SRC_ENV:-} "$2" -c "$3" "${SRC_ARG0:+$_so_t/}${SRC_ARG0:-caller}" "$_so_t/repo/scripts/agents.lib.sh" "$P" "$_so_t"
	) </dev/null >"$4.out" 2>"$4.err"
	echo $? >"$4.st"
	for _so_s in out err; do
		sed "s#$_so_t#SIDE#g" "$4.$_so_s" >"$4.n" && mv "$4.n" "$4.$_so_s"
	done
}
src() {
	_sr_bad=0
	for _sr_sh in $SRC_SHELLS; do
		src_one ref "$_sr_sh" "$2" "$SCRATCH/a"
		src_one fwd "$_sr_sh" "$2" "$SCRATCH/b"
		case "$(cat "$SCRATCH/a.out")" in *[!\ ]*) ;; *) fail "$1: the sh library printed nothing under $_sr_sh — the case is empty: $(said "$SCRATCH/a")" ;; esac
		same "$SCRATCH/a" "$SCRATCH/b" && continue
		_sr_bad=1
		fail "$1, under $_sr_sh"
		echo "        | the sh library: $(said "$SCRATCH/a")"
		echo "        | the forward:    $(said "$SCRATCH/b")"
	done
	[ "$_sr_bad" != 0 ] || pass "$1 ($SRC_SHELLS)"
	SRC_ENV=
}
src "AGENTS_CONFIG set and not exported" '. "$1"; AGENTS_CONFIG=$2/full.sh; resolve_tier implementer content; echo "$?"'
src "_agents_here set and not exported: that repository's policy, not the cwd's" '_agents_here=$3/repo/tools; . "$1"; resolve_tier planner; echo "$?"'
src "neither set: nothing, never the cwd's policy" '. "$1"; resolve_tier planner; echo "$?"'
src "AGENT_SESSION_MODEL set and not exported: a reviewer is never its author" 'AGENTS_CONFIG=$2/walk.sh; . "$1"; AGENT_SESSION_MODEL=model-review; resolve_tier reviewer; echo "$?"'
src "AGENT_UNREACHABLE_MODELS set and not exported" 'AGENTS_CONFIG=$2/walk.sh; . "$1"; AGENT_UNREACHABLE_MODELS="model-review model-far"; resolve_tier --model reviewer; echo "$?"'
src "AGENTS_TIER_QUIET set and not exported" 'AGENTS_CONFIG=$2/empty.sh; . "$1"; AGENTS_TIER_QUIET=1; resolve_tier planner; echo "$?"'
src "the answer in a command substitution" 'AGENTS_CONFIG=$2/harness.sh; . "$1"; m=$(resolve_tier --model planner); h=$(resolve_tier --harness planner); echo "$h runs $m"'
src "four unmapped lookups warn once" 'AGENTS_CONFIG=$2/empty.sh; . "$1"; for t in planner implementer mechanical reviewer; do resolve_tier "$t"; done; echo "$?"'
src "the undeclared-prefix warning is said once" 'AGENTS_CONFIG=$2/harness.sh; . "$1"; resolve_tier --model implementer; resolve_tier --model mechanical; echo "$?"'
src "the dropped-harness and no-model warnings are said once each" 'AGENTS_CONFIG=$2/harness.sh; . "$1"; resolve_tier planner; resolve_tier planner; resolve_tier reviewer; resolve_tier reviewer; echo "$?"'
src "a caller's error is returned, not exited" 'AGENTS_CONFIG=$2/full.sh; . "$1"; resolve_tier nobody; echo "$?"; resolve_tier; echo "$?"; resolve_tier planner; echo "$?"'
src "under set -eu, an unmapped tier returns to the caller" 'set -eu; . "$1"; resolve_tier planner; echo "survived $?"'
src "the tier names" '. "$1"; n=$(agents_tier_names); echo "[$n]"'
src "agents_split_harness leaves both halves in the caller" 'set -u; . "$1"; AGENT_HARNESSES="alpha gamma"; for v in alpha:model-a beta:model-b gamma: plain alpha:x:y; do agents_split_harness "$v"; echo "$? [$_ah_harness] [$_ah_model]"; done'
src "sourcing runs nothing and leaves the caller's arguments" 'l=$1; set -- reviewer two; . "$l"; echo "$# $*"'
# A tool the program runs inherits AGENTIC_SDLC_SCRIPT from its own forward.
SRC_ENV="AGENTIC_SDLC_SCRIPT=$W/prg/repo/scripts/other.sh"
src "a caller with AGENTIC_SDLC_SCRIPT already in its environment" 'AGENTS_CONFIG=$2/full.sh; . "$1"; resolve_tier planner; agents_tier_names; echo " $?"'
# zsh gives a sourced file its own path as $0.
SRC_ENV="ZSH_EVAL_CONTEXT=toplevel:file"
SRC_ARG0=repo/scripts/agents.lib.sh
src "sourced with \$0 the library's own path, as zsh gives it" '. "$0"; echo "survived $?"'
SRC_ARG0=

# --- R2 ---------------------------------------------------------------------------
banner "R2 each-file-is-the-forward-its-sh-body-gone-and-with-no-program-names-the-install"
kit_is_forward && pass "scripts/agents.kit.sh is the forward: one guarded line, no sh body" ||
	fail "scripts/agents.kit.sh is not the forward — its sh body is still there ($(code_of "$KIT_FILE" | wc -l | tr -d ' ') code lines)"
lib_is_forward && pass "scripts/agents.lib.sh is the forward: one line a function, and one run line" ||
	fail "scripts/agents.lib.sh is not the forward: $(lib_why | head -3 | tr '\n' ';')"
# no_program <stem> <command…> — the one install line, exit 127, no answer.
no_program() {
	_np_s=$1
	shift
	(cd "$W/prg/repo" && env -i PATH="$NOPROG" HOME="$SCRATCH/home" LC_ALL=C GIT_CEILING_DIRECTORIES="$SCRATCH" \
		AGENTS_CONFIG="$P/full.sh" "$@") </dev/null >"$SCRATCH/a.out" 2>"$SCRATCH/a.err"
	_np_st=$?
	[ "$_np_st" = 127 ] && [ ! -s "$SCRATCH/a.out" ] && [ "$(cat "$SCRATCH/a.err")" = "x $_np_s: $NOTE_TAIL" ] && return 0
	echo "$_np_st" >"$SCRATCH/a.st"
	return 1
}
for _a in planner '--harness planner' --ids '--session-cap 3' ''; do
	# shellcheck disable=SC2086  # the arguments, words by construction
	no_program agents.lib sh scripts/agents.lib.sh $_a && pass "agents.lib.sh ${_a:-(no argument)} with no program: the install line, exit 127" ||
		fail "agents.lib.sh ${_a:-(no argument)} with no program: want the one install line and exit 127, got $(said "$SCRATCH/a")"
done
for _a in planner --policy '--alias reviewer'; do
	# shellcheck disable=SC2086  # the arguments, words by construction
	no_program agents.kit sh scripts/agents.kit.sh $_a && pass "agents.kit.sh $_a with no program: the install line, exit 127" ||
		fail "agents.kit.sh $_a with no program: want the one install line and exit 127, got $(said "$SCRATCH/a")"
done
for _a in 'resolve_tier planner' agents_tier_names 'agents_split_harness alpha:x'; do
	no_program agents.lib sh -c ". scripts/agents.lib.sh; $_a" && pass "sourced, ${_a%% *} with no program: the install line, 127 returned" ||
		fail "sourced, ${_a%% *} with no program: want the one install line and 127, got $(said "$SCRATCH/a")"
done

banner "R2 no-caller-is-left-on-a-variable-the-sourced-resolver-set"
# 1. The budget library: the numbers a project's agents policy sets.
t_fake_host "$SCRATCH/host" 10008 2141820
t_no_user_manager "$SCRATCH/nosd"
cat >"$SCRATCH/budget-policy.sh" <<'EOF'
AGENT_BUDGET_TASKS_PERCENT='10'
AGENT_BUDGET_TASKS_FLOOR='11'
AGENT_BUDGET_MEMORY_PERCENT='40'
AGENT_BUDGET_MEMORY_FLOOR_MIB='12'
EOF
# budget <scripts dir> <with|no> [NAME=value] — budget_derive's record.
budget() {
	_bg_path=$NOPROG
	[ "$2" = no ] || _bg_path=$WITHPROG
	(cd "$W/foreign" && env -i PATH="$SCRATCH/nosd:$_bg_path" HOME="$SCRATCH/home" LC_ALL=C GIT_CEILING_DIRECTORIES="$SCRATCH" \
		AGENT_DISPATCH_HOST_ROOT="$SCRATCH/host" AGENTIC_SDLC_FEED=off ${3:+"$3"} \
		sh -c '_budget_here=$1; . "$1/budget.lib.sh"; budget_derive; echo "status=$?"' lib "$1") </dev/null 2>&1
}
for _sd in ref:"$REF" prg:"$ROOT"; do
	for _pl in own beside none; do
		_b="$W/budget/${_sd%%:*}/$_pl/scripts"
		mkdir -p "$_b"
		cp "${_sd#*:}/scripts/budget.lib.sh" "${_sd#*:}/scripts/agents.lib.sh" "$_b/"
	done
	_b="$W/budget/${_sd%%:*}"
	git init -q "$_b/own"
	mv "$_b/own/scripts" "$_b/own/tools"
	mkdir "$_b/own/scripts"
	cp "$SCRATCH/budget-policy.sh" "$_b/own/scripts/agents.config.sh"
	cp "$SCRATCH/budget-policy.sh" "$_b/beside/scripts/agents.config.sh"
done
# budget_case <label> <place> <tasks wanted> [NAME=value]
budget_case() {
	_bc_ref=$(budget "$W/budget/ref/$2" no ${4:+"$4"})
	case "$NL$_bc_ref$NL" in
	*"${NL}tasks=$3$NL"*) ;;
	*) fail "$1: the sh library itself did not derive $3 tasks: $(printf '%s' "$_bc_ref" | tr '\n' ' ' | cut -c1-200)" ;;
	esac
	for _bc_w in with no; do
		_bc_got=$(budget "$W/budget/prg/$2" "$_bc_w" ${4:+"$4"})
		[ "$_bc_got" = "$_bc_ref" ] && pass "$1: $3 tasks, $_bc_w program on PATH" ||
			fail "$1, $_bc_w program on PATH: the budget library no longer reads the policy — $(printf '%s\n' "$_bc_got" | grep -E '^(tasks|memory_mib|status|x )' | tr '\n' ' ' | cut -c1-200)"
	done
}
budget_case "the policy of the library's repository" own/tools 1000
budget_case "the policy beside the library" beside/scripts 1000
budget_case "the policy AGENTS_CONFIG names" none/scripts 1000 "AGENTS_CONFIG=$SCRATCH/budget-policy.sh"
budget_case "no policy: the defaults" none/scripts 2502
# 2. A function the file keeps must still leave its caller what it left; one
# it drops is `not found`, which no caller reads as an answer.
for _fn in agents_load_config agents_values; do
	_got=$(cd "$W/foreign" && env -i PATH="$WITHPROG" HOME="$SCRATCH/home" LC_ALL=C AGENTIC_SDLC_FEED=off sh -c '
		. "$1"; AGENTS_CONFIG=$2; command -v "$3" >/dev/null || { echo gone; exit 0; }
		"$3" >/dev/null 2>&1; echo "kept [${AGENT_TIER_PLANNER:-}]"' caller "$LIB_FILE" "$P/full.sh" "$_fn" 2>&1)
	case "$_fn:$_got" in
	*:gone | "agents_load_config:kept [model-plan]" | agents_values:kept*) pass "$_fn is gone or still does what it did ($_got)" ;;
	*) fail "$_fn still answers and leaves AGENT_TIER_PLANNER unset in its caller: $_got" ;;
	esac
done
# 3. No sh file but the library itself names what only sourcing it gives.
_left=$(cd "$ROOT" && git ls-files --cached --others --exclude-standard -- bootstrap.sh scripts adapters .githooks .agents templates constitution setup |
	grep -v '^scripts/agents\.lib\.sh$' | while IFS= read -r _f; do
	[ -f "$_f" ] || continue
	case $_f in
	(*.sh | *.template | .githooks/*) sed 's/^[[:space:]]*#.*//' "$_f" ;;
	(*) cat "$_f" ;;
	esac | grep -qE '(^|[^a-z_])(_ah_harness|_ah_model|_agents_here|agents_load_config|agents_split_harness|agents_values|agents_ids|agents_session_cap|agents_tier_names|resolve_tier)([^a-z_]|$)|(^|[;&({[:space:]])\.[[:space:]]+[^ ]*agents\.lib\.sh' && printf '%s ' "$_f"
done)
[ -z "$_left" ] && pass "no shipped or kit file outside the library sources it or names a variable it set" ||
	fail "these still source the resolver or read what sourcing it set: $_left"

banner "R2 every-tool-that-asks-the-resolver-runs-it-and-never-sources-it"
# A kit of this tree's scripts and skills over fixture policies, its resolver
# logging the $0 it is read by: its own file's when a tool runs it, the
# tool's (or `sh`) when one sources it.
# tripwired <dir> <scripts from> <resolver from>
tripwired() {
	mkdir -p "$1/.agents"
	cp -R "$2" "$1/scripts"
	cp -R "$ROOT/.agents/skills" "$1/.agents/skills"
	{
		printf '%s\n' '#!/bin/sh' 'printf "%s\n" "$0" >>"$READS"'
		sed 1d "$3/agents.lib.sh"
	} >"$1/scripts/agents.lib.sh"
	cat >"$1/scripts/agents.config.sh" <<'EOF'
AGENT_HARNESSES='stub'
AGENT_HARNESS_STUB_CMD='stub-cli {model_flag} < {prompt_file}'
AGENT_HARNESS_STUB_MODEL_FLAG='--model {model}'
AGENT_TIER_PLANNER='stub:model-plan'
AGENT_TIER_IMPLEMENTER='stub:model-build'
AGENT_TIER_MECHANICAL='stub:model-mech'
AGENT_TIER_REVIEWER='stub:model-review'
AGENT_TIER_REVIEWER_FALLBACK='stub:model-plan'
AGENT_BUDGET_TASKS_PERCENT='10'
AGENT_BUDGET_TASKS_FLOOR='11'
AGENT_KIT_PROVIDER_STUB='home'
AGENT_KIT_PROVIDER_CLAUDE_CODE='away'
AGENT_KIT_VERIFIER_CANDIDATES='model-check'
EOF
	rm -f "$1"/scripts/agents.kit*.config.sh
	cp "$1/scripts/agents.config.sh" "$1/scripts/agents.kit.config.sh"
	for _tw in trace.config.sh trace.kit.config.sh; do
		grep -v '^TRACE_DIR=' "$2/$_tw" >"$1/scripts/$_tw"
		printf "TRACE_DIR='%s'\n" "$1/trace" >>"$1/scripts/$_tw"
	done
	git init -q "$1"
}
KITSB="$W/kit-prg" REFSB="$W/kit-ref"
tripwired "$KITSB" "$ROOT/scripts" "$ROOT/scripts"
tripwired "$REFSB" "$REF/scripts" "$REF/scripts"
# ask <kit dir> <command…> — the command from that kit's root; its streams in
# T_OUT and T_ERR, the readers in READERS.
ask() {
	_ak=$1
	shift
	rm -f "$SCRATCH/reads"
	t_exec env -i -C "$_ak" PATH="$SCRATCH/nosd:$WITHPROG" HOME="$SCRATCH/home" TMPDIR="$SCRATCH/tmp" LC_ALL=C AGENTIC_SDLC_FEED=off \
		GIT_CEILING_DIRECTORIES="$SCRATCH" READS="$SCRATCH/reads" AGENT_DISPATCH_HOST_ROOT="$SCRATCH/host" "$@"
	READERS=$(sort -u "$SCRATCH/reads" 2>/dev/null)
	READERS_INTO=$(printf '%s\n' "$READERS" | grep -vE '(^|/)agents\.lib\.sh$' | tr '\n' ' ')
}
# asks <label> <text its answer holds> <command…>
asks() {
	_as_l=$1 _as_x=$2
	shift 2
	ask "$KITSB" "$@"
	case "$T_OUT$NL$T_ERR" in
	*"$_as_x"*) ;;
	*)
		fail "$_as_l no longer answers '$_as_x' (exit $T_STATUS): $(printf '%s %s' "$T_OUT" "$T_ERR" | tr '\n' '/' | cut -c1-240)"
		return 0
		;;
	esac
	[ -z "$(printf %s "$READERS_INTO" | tr -d ' ')" ] && pass "$_as_l answers, and sources no resolver" ||
		fail "$_as_l read the resolver into itself: $READERS_INTO"
}
BUDGET_BODY='_budget_here=scripts; . scripts/budget.lib.sh; budget_derive'
ask "$REFSB" env AGENT_SESSION_MODEL=model-review sh scripts/agents.kit.sh reviewer
case "$READERS_INTO" in *agents.kit.sh*) pass "the wire holds: the sh wrapper sourced the resolver" ;; *) fail "the tripwire caught nothing on the sh wrapper, which sources it: $READERS" ;; esac
ask "$REFSB" sh -c "$BUDGET_BODY" harness
case "$READERS_INTO" in *harness*) pass "the wire holds: the sh budget library sourced the resolver" ;; *) fail "the tripwire caught nothing on the sh budget library: $READERS" ;; esac
asks "the resolver, run," model-build sh scripts/agents.lib.sh implementer
asks "the kit wrapper" model-plan env AGENT_SESSION_MODEL=model-review sh scripts/agents.kit.sh reviewer
asks "the kit wrapper's verifier walk" model-check env AGENT_SESSION_MODEL=stub:model-build sh scripts/agents.kit.sh reviewer cross-provider
asks "the budget library" tasks=1000 sh -c "$BUDGET_BODY" harness
asks "the agent dispatcher" model-build sh scripts/agent-dispatch.sh implementer --prompt x --dry-run
asks "the agent dispatcher's usage" "tier is one of: planner implementer mechanical reviewer" sh scripts/agent-dispatch.sh
asks "the skill dispatcher" model-build sh scripts/skill-dispatch.kit.sh tdd --tier implementer --prompt x --dry-run
asks "the skill dispatcher's refusal" "planner" sh scripts/skill-dispatch.kit.sh tdd --tier nobody --prompt x --dry-run
asks "the trace, a spawn's model that is no id" "is not a model id the agents policy maps" \
	sh scripts/trace.sh emit kind=spawn subject=skill:tdd outcome=in-session model=nobody data.tier=implementer
ask "$KITSB" sh scripts/trace.sh emit kind=spawn subject=skill:tdd outcome=in-session model=model-build data.tier=implementer
[ "$T_STATUS" = 0 ] && grep -rq '"model":"model-build"' "$KITSB/trace" 2>/dev/null && pass "the trace takes an id the resolver lists" ||
	fail "the trace did not record a spawn on the implementer's own id (exit $T_STATUS): $T_ERR"
[ ! -e "$SCRATCH/cli-calls" ] && pass "no agent CLI was called" || fail "an agent CLI was called: $(head -1 "$SCRATCH/cli-calls")"

banner "R2 the-inventory-lists-each-tool-rust-and-still-names-an-sh-body"
INV="$ROOT/scripts/port-inventory.kit.txt"
for _r in 'scripts/agents.lib.sh 4 rust' 'scripts/agents.kit.sh 6 rust'; do
	grep -qxF "$_r" "$INV" && pass "the inventory lists $_r" || fail "the inventory does not list '$_r': $(grep -F "${_r%% *} " "$INV" | tr '\n' ' ')"
done
if out=$(sh "$ROOT/scripts/port-inventory.kit.sh" "$ROOT" 2>&1); then
	pass "the inventory holds the tree"
else
	fail "the inventory does not hold the tree: $(printf '%s' "$out" | head -5 | tr '\n' ' ')"
fi
# The checker's shape for this file must still be a shape: in a fixture of
# the two files, the forward passes, and each body put back is named.
IV="$W/inventory"
mkdir -p "$IV/scripts"
git init -q "$IV"
cp "$KIT_FILE" "$IV/scripts/"
printf 'scripts/agents.lib.sh 4 rust\nscripts/agents.kit.sh 6 rust\n' >"$IV/scripts/port-inventory.kit.txt"
# inv_case <label> <want> [<line added to the library>]
inv_case() {
	cp "$LIB_FILE" "$IV/scripts/agents.lib.sh"
	[ $# -lt 3 ] || printf '%s\n' "$3" >>"$IV/scripts/agents.lib.sh"
	t_exec sh "$ROOT/scripts/port-inventory.kit.sh" "$IV"
	[ "$T_OUT" = "$2" ] && pass "$1" || fail "$1: the checker printed '$T_OUT', expected '$2' $T_ERR"
}
inv_case "the two forwards, alone, pass the checker" ''
inv_case "a command after the forward is an sh body" 'sh-body: scripts/agents.lib.sh' 'echo more'
inv_case "a function with a body of its own is an sh body" 'sh-body: scripts/agents.lib.sh' "agents_more() { env | sed -n 's/^AGENT_TIER_//p'; }"
inv_case "a sourced policy is an sh body" 'sh-body: scripts/agents.lib.sh' '. scripts/agents.config.sh'
inv_case "an assignment that runs a command is an sh body" 'sh-body: scripts/agents.lib.sh' 'AGENT_TIER_PLANNER=$(echo x)'
cp "$REF/scripts/agents.lib.sh" "$IV/scripts/agents.lib.sh"
t_exec sh "$ROOT/scripts/port-inventory.kit.sh" "$IV"
case "$NL$T_OUT$NL" in *"${NL}sh-body: scripts/agents.lib.sh$NL"*) pass "the sh library itself is named" ;; *) fail "the checker takes the sh library for a forward: '$T_OUT'" ;; esac

# suite <file> — the suite, as the tree has it, with the built program first on
# PATH; its FAIL lines in SUITE_FAILS. No stand-ins here: a suite brings its own.
SUITE_PATH="$PROGDIR:$NOPROG_PATH:$TOOLDIR"
suite() {
	_su_log="$SCRATCH/suite-$1.log"
	env PATH="$SUITE_PATH" AGENTIC_SDLC_FEED=off sh "$ROOT/tests/$1" >"$_su_log" 2>&1 </dev/null
	_su_st=$?
	SUITE_FAILS=$(sed -n 's/^  FAIL  //p' "$_su_log")
	return "$_su_st"
}
suite_why() {
	printf '%s\n' "$SUITE_FAILS" | head -8 | cut -c1-300 | sed 's/^/        | /'
	tail -3 "$_su_log" | cut -c1-300 | sed 's/^/        | /'
}

banner "R2 the-fragment-names-each-moved-file-and-self-host-is-green"
# The release ticket folds the fragment into VERSION's history note and deletes
# it, so a released tree is judged by that note.
FRAG="$ROOT/.unreleased/T-126.md"
if [ -f "$FRAG" ]; then
	manifest_section files <"$ROOT/VERSION" >"$SCRATCH/listed"
	for _f in scripts/agents.lib.sh scripts/budget.lib.sh; do
		grep -qxF "$_f" "$SCRATCH/listed" || fail "$_f is no longer VERSION-listed"
		grep -qxF "Moves: $_f" "$FRAG" && pass "the fragment names $_f on a Moves: line" ||
			fail "the fragment has no 'Moves: $_f' line"
	done
	sed -n 's/^Moves: //p' "$FRAG" | while IFS= read -r _f; do
		grep -qxF "$_f" "$SCRATCH/listed" || printf '%s ' "$_f"
	done >"$SCRATCH/unlisted"
	[ ! -s "$SCRATCH/unlisted" ] && pass "every path it moves is VERSION-listed" || fail "the fragment moves unlisted paths: $(cat "$SCRATCH/unlisted")"
elif grep -q 'T-126' "$ROOT/VERSION"; then
	pass "the fragment is folded into the release: VERSION names T-126"
else
	fail ".unreleased/T-126.md is missing: the port moves two VERSION-listed files and lands unreleased (the kit's ADR-0053)"
fi
if suite self-host.test.sh; then
	pass "tests/self-host.test.sh is green"
else
	fail "tests/self-host.test.sh is red:"
	suite_why
fi

# --- R1 ---------------------------------------------------------------------------
# CANNOT_PASS — the one existing check no forward can pass, by how its FAIL
# line starts (tests/agents-tiers.test.sh, the kit wrapper's section). It
# appends an agents_split_harness of its own to a copy of agents.lib.sh and
# expects the wrapper to source that copy and take the override's answer. The
# ported wrapper is one exec line and sources nothing.
CANNOT_PASS="the bridge did not take agents_split_harness's answer: "

# against_forward <file> [allow] — the suite passes, judged only once the files
# are the forwards it should judge; with `allow`, CANNOT_PASS alone may fail.
against_forward() {
	if ! lib_is_forward || ! kit_is_forward; then
		fail "tests/$1: the resolver is not yet the forward, so the suite judges the sh body, not the program"
	elif suite "$1"; then
		pass "tests/$1 passes against the forward"
	elif [ "${2:-}" = allow ] && [ "$(printf '%s\n' "$SUITE_FAILS" | grep -c .)" = 1 ] &&
		case "$SUITE_FAILS" in "$CANNOT_PASS"*) true ;; *) false ;; esac; then
		pass "tests/$1 passes against the forward but for the one check that has the wrapper source a changed library"
	else
		fail "tests/$1 fails against the forward:"
		suite_why
	fi
}

banner "R1 the-tier-roster-and-verifier-suites-pass-against-the-forward"
against_forward agents-tiers.test.sh allow
for s in agent-harness agents-verifier agent-roster; do against_forward "$s.test.sh"; done

banner "R1 each-other-suite-that-sources-the-resolver-or-its-callers-passes-against-the-forward"
# Sourced in a bootstrapped consumer, for its split, for its tier names, by a
# stand-in beside the dispatcher, and through the budget library.
for s in guards-demo.sh skill-phase.test.sh vocab-policy.test.sh skill-dispatch-edges.test.sh \
	budget-lib.test.sh budget-parity.test.sh suite-budget.test.sh; do
	against_forward "$s"
done

banner "R1 each-other-suite-that-runs-the-resolver-passes-against-the-forward"
# The two dispatchers, the trace's spawn rule, the replay's reviewer and judge,
# the wrappers that ask --policy, a project brought up to date with the kit, the
# files' shell syntax and the inventory's own two suites.
for s in docs-demo.sh agent-dispatch.test.sh skill-cascade.test.sh trace.test.sh replay-run.test.sh replay-judge.test.sh \
	risk.test.sh ruling.test.sh shell-parse.test.sh port-inventory.test.sh port-inventory-edges.test.sh; do
	against_forward "$s"
done

t_done "port-agents"
