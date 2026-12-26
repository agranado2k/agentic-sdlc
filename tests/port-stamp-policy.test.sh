#!/bin/sh
# tests/port-stamp-policy.test.sh — wave 1's second port: the stamp reader
# and the policy reader, moved into the program (PRD-18, T-116; port/R1,
# port/R2, port/R3).
#
# WHAT IT HOLDS.
#
# - THE PROGRAM PRINTS THE SH TOOLS' LINES (port/R3). `agentic-sdlc stamp`
#   and `agentic-sdlc policy` take the sh tools' arguments and give their
#   stdout, stderr and exit status byte for byte. THE REFERENCE is each sh
#   tool as it was before the port: `scripts/` at REF_COMMIT (main, T-115
#   landed, before T-116), extracted with git into a scratch directory, the
#   current tree's vocabulary policy copied beside it so both sides read the
#   same tokens. The program is run directly, AGENTIC_SDLC_SCRIPT set as the
#   forward sets it.
#
#   The stamp reader finds its checker, its requirement grammar and whether
#   the checkout is a factory project from where ITS FILE lives, so each side
#   runs from a fixture root of its own: the reference's `scripts/`, or this
#   tree's, in a git repository with or without `.factory/project.yaml`. The
#   tracker and the factory's reader are stand-ins on PATH, `gh` and
#   `factory`, which log every call; the logs must match too, the root's path
#   written `ROOT` on both sides. Beside the streams, a policy `read`'s copy
#   must hold the same bytes.
#
#   The policy reader reads the repository the caller stands in, so both
#   sides run in one fixture repository whose branches are the bases: every
#   fail-closed reason (no-base, missing, unreadable, invalid), the judging
#   set, `touched` with and without hits, the factory ticket's approval
#   record, `value` at the base and in the working tree, and every caller
#   error. A risk policy that runs a command is left to the policy reader's
#   own suite (R1 below): ruling 8 of docs/specs/port.md and that suite's
#   R8 and R14 cases are the operator's to reconcile, not this replay's.
#
# - EACH FORWARD PASSES THE PROGRAM THROUGH (port/R3). `sh scripts/<tool>.sh`
#   gives what the program run directly gives, on the same cases.
#
# - EACH SH FILE IS THE FORWARD (port/R2). The tool's file is its shebang,
#   comments, blanks and the one guarded exec line of docs/specs/port.md's
#   ruling 5; the inventory lists it `rust` and holds the tree.
#
# - THE SUITES PASS AGAINST THE FORWARD (port/R1). Each tool's own suite, and
#   the suite of each sh tool that still calls the policy reader, runs
#   unchanged with the program first on PATH, once both files are the
#   forward — so it is the program those suites judge.
#
# HERMETIC. Every run has AGENTIC_SDLC_FEED=off, a scratch HOME, no
# VOCAB_CONFIG or POLICY_BASE, and git held below the scratch directory. The
# program is built here, from this tree, by tests/lib.sh's t_build_program:
# no cargo, or a failed build, FAILS every case naming why — never a skip.
# REF_COMMIT must be reachable: a shallow clone fails the reference banner,
# naming why.
#
# One banner per acceptance test, each named on T-116's `Accept-test:` lines.
#
# Kit-only: bootstrap.sh's KIT_ONLY list deletes it, like every suite.
#
# Usage: sh tests/port-stamp-policy.test.sh

set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
. "$ROOT/tests/lib.sh"
cd "$ROOT" || exit 2
t_init
SCRATCH=$(cd "$SCRATCH" && pwd -P)

REF_COMMIT=97805c85e5890e2aa214385b2557abfcf2e2c59c
TOOLS="stamp policy"
BASE_PATH=$PATH

# --- the program ----------------------------------------------------------------
banner "Build the agentic-sdlc program from this tree"
if BIN=$(t_build_program "$ROOT" "$SCRATCH/build.log"); then
	pass "built $BIN"
else
	fail "$BIN"
	BIN=/nonexistent/agentic-sdlc
fi

# path_without <name> [<path>] — <path> (BASE_PATH by default) with every
# directory holding an executable <name> taken out: this machine may have one
# installed.
path_without() {
	_pw_out=
	_pw_ifs=$IFS
	IFS=:
	for _pw_d in ${2:-$BASE_PATH}; do
		[ -n "$_pw_d" ] || continue
		[ -x "$_pw_d/$1" ] && continue
		_pw_out="${_pw_out:+$_pw_out:}$_pw_d"
	done
	IFS=$_pw_ifs
	printf '%s\n' "$_pw_out"
}
NOPROG_PATH=$(path_without agentic-sdlc)
PROGDIR="$SCRATCH/progbin"
mkdir -p "$PROGDIR"
ln -s "$BIN" "$PROGDIR/agentic-sdlc"
WITHPROG_PATH="$PROGDIR:$NOPROG_PATH"

HOMEDIR="$SCRATCH/home"
mkdir -p "$HOMEDIR/state"

# hermetic <cmd…> — the command with this suite's environment: the program
# first on PATH (CASE_PATH, when a case sets it, in place of the rest), git
# never looking above the scratch directory.
hermetic() {
	env -u TRACE_SESSION -u TRACE_RUN -u TRACE_PARENT -u TRACE_DIR -u TRACE_QUIET \
		-u AGENTIC_SDLC_SCRIPT -u VOCAB_CONFIG -u POLICY_BASE -u GIT_DIR -u GIT_WORK_TREE \
		PATH="$PROGDIR:${CASE_PATH:-$NOPROG_PATH}" HOME="$HOMEDIR" XDG_STATE_HOME="$HOMEDIR/state" \
		GIT_CEILING_DIRECTORIES="$SCRATCH" AGENTIC_SDLC_FEED=off "$@"
}

# --- the reference: the sh tools before the port --------------------------------
banner "Extract the sh tools as they were before the port"
REF="$SCRATCH/ref"
mkdir -p "$REF"
if git -C "$ROOT" cat-file -e "$REF_COMMIT^{commit}" 2>/dev/null &&
	git -C "$ROOT" archive "$REF_COMMIT" scripts | tar -x -C "$REF"; then
	cp "$ROOT/scripts/vocab.config.sh" "$REF/scripts/vocab.config.sh"
	pass "scripts/ at $REF_COMMIT, with this tree's vocabulary policy"
else
	fail "REF_COMMIT $REF_COMMIT is not in this clone — fetch the full history (fetch-depth: 0)"
fi
for t in $TOOLS; do
	[ -f "$REF/scripts/$t.sh" ] && ! grep -q 'exec agentic-sdlc' "$REF/scripts/$t.sh" &&
		pass "the reference $t.sh is an sh body" || fail "no sh body for $t.sh at REF_COMMIT"
done

WORK="$SCRATCH/work"
mkdir -p "$WORK"

# run_to <prefix> <cmd…> — run it in RUN_CWD (or WORK) with stdin from RUN_IN
# (or /dev/null), its streams kept byte for byte in <prefix>.out and
# <prefix>.err and its status in <prefix>.status. Always returns 0.
run_to() {
	_rt_p=$1
	shift
	(cd "${RUN_CWD:-$WORK}" && "$@") <"${RUN_IN:-/dev/null}" >"$_rt_p.out" 2>"$_rt_p.err"
	echo $? >"$_rt_p.status"
	return 0
}

# show <file> — a file's bytes for a failure message.
show() { sed 's/^/        > /' "$1" | head -12; }

# same_run <a> <b> — 0 when the two runs gave the same stdout, stderr and
# status, and the same side files (<prefix>.calls, .fcalls, .copy) where
# either run left one.
same_run() {
	cmp -s "$1.out" "$2.out" && cmp -s "$1.err" "$2.err" && cmp -s "$1.status" "$2.status" || return 1
	for _sr_x in calls fcalls copy; do
		[ -e "$1.$_sr_x" ] || [ -e "$2.$_sr_x" ] || continue
		cmp -s "$1.$_sr_x" "$2.$_sr_x" 2>/dev/null || return 1
	done
	return 0
}

# differ <label> <a-name> <a> <b-name> <b> — the failure message for two runs.
differ() {
	fail "$1: $2 and $4 differ (status $(cat "$3.status") vs $(cat "$5.status"))"
	for _df_s in out err calls fcalls copy; do
		[ -e "$3.$_df_s" ] || [ -e "$5.$_df_s" ] || continue
		cmp -s "$3.$_df_s" "$5.$_df_s" 2>/dev/null && continue
		echo "        $2 $_df_s:"
		[ -e "$3.$_df_s" ] && show "$3.$_df_s"
		echo "        $4 $_df_s:"
		[ -e "$5.$_df_s" ] && show "$5.$_df_s"
	done
}

# ================================================================================
# The stamp reader's fixtures
# ================================================================================
# Four fixture roots, each a git repository holding a `scripts/`: the
# reference's (`*-ref`) or this tree's (`*-prog`), a factory project
# (`fac-*`, .factory/project.yaml at its top level) or not (`plain-*`).
for kind in fac plain; do
	for side in ref prog; do
		d="$SCRATCH/$kind-$side"
		mkdir -p "$d"
		if [ "$side" = ref ]; then cp -R "$REF/scripts" "$d/scripts"; else cp -R "$ROOT/scripts" "$d/scripts"; fi
		git -C "$d" init -q -b main
		if [ "$kind" = fac ]; then
			mkdir -p "$d/.factory"
			: >"$d/.factory/project.yaml"
		fi
	done
done

# The stand-ins. `gh` logs its argument vector, fails as many times as
# fails-left says (an error on stderr, as the real CLI does), then prints the
# body. `factory` logs where it ran and with what, writes a marker on stderr,
# prints its answer and exits with its status.
STUB="$SCRATCH/stub"
mkdir -p "$STUB/ghbin" "$STUB/factbin"
cat >"$STUB/ghbin/gh" <<EOF
#!/bin/sh
printf '%s\n' "\$*" >>'$STUB/calls'
left=\$(cat '$STUB/fails-left' 2>/dev/null || echo 0)
if [ "\$left" -gt 0 ]; then
	echo \$((left - 1)) >'$STUB/fails-left'
	echo "HTTP 502: Bad gateway (https://api.github.com/graphql)" >&2
	exit 1
fi
cat '$STUB/body'
EOF
cat >"$STUB/factbin/factory" <<EOF
#!/bin/sh
printf '%s|%s\n' "\$(pwd -P)" "\$*" >>'$STUB/factory-calls'
echo "FACTORY-STDERR-MARKER" >&2
cat '$STUB/factory-out'
exit "\$(cat '$STUB/factory-exit')"
EOF
chmod +x "$STUB/ghbin/gh" "$STUB/factbin/factory"
# The stand-ins come first; with no factory, every directory holding one is
# taken out too.
STAMP_PATH="$STUB/ghbin:$STUB/factbin:$NOPROG_PATH"
NOFACT_PATH="$STUB/ghbin:$(path_without factory "$NOPROG_PATH")"

# A vocabulary policy that declares no domain and no accept-test, and one
# that declares no tier: the undeclared-field cases.
cat >"$WORK/nodomain.config.sh" <<'EOF'
VOCAB_FIELDS='tier confidence'
VOCAB_TIER='planner implementer mechanical reviewer'
VOCAB_CONFIDENCE='low medium high'
EOF
cat >"$WORK/notier.config.sh" <<'EOF'
VOCAB_FIELDS='confidence domain'
VOCAB_OPEN='domain'
VOCAB_CONFIDENCE='low medium high'
VOCAB_DOMAIN='code'
EOF

# stamp_reset — the stand-ins' state for the next run, from the CASE_* globals.
stamp_reset() {
	# shellcheck disable=SC2059  # the format IS the fixture
	printf "${CASE_BODY:-}" >"$STUB/body"
	echo "${CASE_FAILS:-0}" >"$STUB/fails-left"
	# shellcheck disable=SC2059
	printf "${CASE_FOUT:-}" >"$STUB/factory-out"
	echo "${CASE_FEXIT:-0}" >"$STUB/factory-exit"
	: >"$STUB/calls"
	: >"$STUB/factory-calls"
}

# stamp_settle <prefix> <root> — keep the stand-ins' logs beside the run, and
# write the fixture root's path, logical or physical, as ROOT everywhere.
stamp_settle() {
	cp "$STUB/calls" "$1.calls"
	cp "$STUB/factory-calls" "$1.fcalls"
	for _ss_f in "$1.err" "$1.fcalls"; do
		sed -e "s#$2/#ROOT/#g" -e "s#$2|#ROOT|#g" -e "s#$2\$#ROOT#g" -e "s#$2 #ROOT #g" -e "s#$2;#ROOT;#g" -e "s#$2,#ROOT,#g" \
			"$_ss_f" >"$_ss_f.n" && mv "$_ss_f.n" "$_ss_f"
	done
}

# stamp_path — the case's PATH: the stand-ins, or the tracker's alone.
stamp_path() { if [ "${CASE_NOFACTORY:-}" = 1 ]; then echo "$NOFACT_PATH"; else echo "$STAMP_PATH"; fi; }

# ref_stamp <prefix> <args…> — the sh tool before the port, in its own root.
ref_stamp() {
	_rs_p=$1
	shift
	_rs_root="$SCRATCH/${CASE_KIND:-fac}-ref"
	stamp_reset
	CASE_PATH=$(stamp_path) run_to "$_rs_p" hermetic env ${CASE_VOCAB:+"VOCAB_CONFIG=$CASE_VOCAB"} \
		sh "$_rs_root/scripts/stamp.sh" "$@"
	stamp_settle "$_rs_p" "$_rs_root"
}

# prog_stamp <prefix> <args…> — the program's subcommand run directly, as the
# forward in this tree's root runs it.
prog_stamp() {
	_ps_p=$1
	shift
	_ps_root="$SCRATCH/${CASE_KIND:-fac}-prog"
	stamp_reset
	CASE_PATH=$(stamp_path) run_to "$_ps_p" hermetic env ${CASE_VOCAB:+"VOCAB_CONFIG=$CASE_VOCAB"} \
		AGENTIC_SDLC_SCRIPT="$_ps_root/scripts/stamp.sh" "$BIN" stamp "$@"
	stamp_settle "$_ps_p" "$_ps_root"
}

# fwd_stamp <prefix> <args…> — this tree's file, as callers run it.
fwd_stamp() {
	_fs_p=$1
	shift
	_fs_root="$SCRATCH/${CASE_KIND:-fac}-prog"
	stamp_reset
	CASE_PATH=$(stamp_path) run_to "$_fs_p" hermetic env ${CASE_VOCAB:+"VOCAB_CONFIG=$CASE_VOCAB"} \
		sh "$_fs_root/scripts/stamp.sh" "$@"
	stamp_settle "$_fs_p" "$_fs_root"
}

# pair <label> <args…> — one case through PAIR_A and PAIR_B, compared.
PAIR_N=0
pair() {
	_pr_l=$1
	shift
	PAIR_N=$((PAIR_N + 1))
	"$PAIR_A" "$SCRATCH/p$PAIR_N.a" "$@"
	"$PAIR_B" "$SCRATCH/p$PAIR_N.b" "$@"
	if same_run "$SCRATCH/p$PAIR_N.a" "$SCRATCH/p$PAIR_N.b"; then
		pass "$PAIR_TOOL: $_pr_l (status $(cat "$SCRATCH/p$PAIR_N.a.status"))"
	else
		differ "$PAIR_TOOL: $_pr_l" "$PAIR_AN" "$SCRATCH/p$PAIR_N.a" "$PAIR_BN" "$SCRATCH/p$PAIR_N.b"
	fi
	REPLAYED=$((REPLAYED + 1))
}

# issue <label> <body format> [<fails>] [<arg>] — an issue-number case.
issue() {
	CASE_KIND=fac CASE_BODY=$2 CASE_FAILS=${3:-0} CASE_FOUT= CASE_FEXIT=0 CASE_NOFACTORY= CASE_VOCAB=
	pair "$1" "${4:-331}"
}
# issue_under <label> <policy> <body format> — an issue case under a policy.
issue_under() {
	CASE_KIND=fac CASE_BODY=$3 CASE_FAILS=0 CASE_FOUT= CASE_FEXIT=0 CASE_NOFACTORY= CASE_VOCAB=$2
	pair "$1" 331
}
# ticket <label> <kind> <factory exit> <factory out format> [<id>] — a
# factory-ticket case.
ticket() {
	CASE_KIND=$2 CASE_BODY='Tier: planner\n' CASE_FAILS=0 CASE_FOUT=$4 CASE_FEXIT=$3 CASE_NOFACTORY= CASE_VOCAB=
	pair "$1" "${5:-T-07}"
}

# stamp_cases — every stamp case, through PAIR_A and PAIR_B. REPLAYED counts.
stamp_cases() {
	REPLAYED=0
	PAIR_TOOL=stamp
	issue "a legal stamp, three lines amid prose" 'Some prose.\nTier: implementer\nConfidence: low\nDomain: content\nMore prose.\n'
	issue "a Targets: line in its grammar" 'Tier: implementer\nTargets: kind=finding.raise data.agent=security data.severity=high\n'
	issue "a Targets: line outside its grammar" "Tier: implementer\nTargets: kind=finding.raise data.agent=x';touch PWN;'\n"
	issue "a Class: line" 'Tier: implementer\nClass: toil\n'
	issue "a Class: line outside its vocabulary" "Tier: implementer\nClass: toil';touch PWN;'\n"
	issue "nine Class: lines, past the bound" "$(awk 'BEGIN { print "Tier: implementer"; for (i = 0; i < 9; i++) print "Class: toil" }')\n"
	issue "an invented tier" 'Tier: Implementor\n'
	issue "two tiers with two values" 'Tier: implementer\nTier: planner\n'
	issue "the same tier twice" 'Tier: implementer\ntier: implementer\n'
	issue "no stamp lines" 'Just prose.\n\nNo stamp here.\n'
	issue "an empty body" ''
	issue "markdown-wrapped lines are not stamp lines" '- Tier: implementer\n**Confidence:** low\n'
	issue "keys spelled with spaces, underscores and case" 'TIER: implementer\nrisk_confidence: high\nTest tier: process/R41 suite\nCovers: process/R41\n'
	issue "a CRLF body" 'Tier: implementer\r\nConfidence: high\r\n'
	issue "a NUL inside a value splits it" 'Tier: implementer\000Confidence: high\n'
	issue "the ticket contract's seven lines" 'Prose.\nTier: implementer\nConfidence: medium\nCovers: process/R41, process/R42\nRisk: high shared-layer\nRisk-confidence: medium\nTest-tier: process/R41 suite\nTest-tier: process/R42 unit\nMore prose.\n'
	issue "a reason only the risk rule writes" 'Tier: implementer\nRisk: high outward\n'
	issue "Risk: high with no reason" 'Tier: implementer\nRisk: high\n'
	issue "a Covers: line that is no list" 'Tier: implementer\nCovers: R1 and R2\n'
	issue "two Covers: lines with two values" 'Tier: implementer\nCovers: R1\nCovers: R2\n'
	issue "Covers: none (prefactor)" 'Tier: mechanical\nCovers: none (prefactor)\n'
	issue "Accept-test: lines on the Covers: ids" 'Tier: implementer\nCovers: report/R3, report/R4\nTest-tier: report/R3 suite\nAccept-test: report/R3 tests/report.test.sh::totals by area\nAccept-test: report/R3 tests/report.test.sh::empty window prints zero\n'
	issue "an Accept-test: id off the Covers: line" 'Tier: implementer\nCovers: report/R3, report/R4\nAccept-test: report/R9 tests/report.test.sh::totals\n'
	issue "an Accept-test: id that merely starts like a covered one" 'Tier: implementer\nCovers: report/R3\nAccept-test: report/R30 tests/a.sh::x\n'
	issue "an Accept-test: line with no Covers: line" 'Tier: implementer\nAccept-test: report/R3 tests/report.test.sh::totals\n'
	issue "an Accept-test: pin with a leading /" 'Tier: implementer\nCovers: report/R3\nAccept-test: report/R3 /etc/passwd::x\n'
	issue "33 Test-tier: lines, past their bound" "$(awk 'BEGIN { print "Tier: implementer"; for (i = 0; i < 33; i++) printf "Test-tier: process/R%d suite\n", i + 1 }')\n"
	issue "32 Test-tier: lines, at their bound" "$(awk 'BEGIN { print "Tier: implementer"; printf "Covers: "; for (i = 0; i < 32; i++) printf "%sprocess/R%d", (i ? ", " : ""), i + 1; print ""; for (i = 0; i < 32; i++) printf "Test-tier: process/R%d suite\n", i + 1 }')\n"
	issue "an issue's Label: line is never lifted" 'Tier: mechanical\nLabel: maybe\n'
	issue "one failed fetch, then a good one" 'Tier: implementer\n' 1
	issue "two failed fetches" 'Tier: implementer\n' 2
	issue_under "an undeclared Domain: line beside a Tier: line" "$WORK/nodomain.config.sh" 'Tier: implementer\nDomain: x;touch PWN\n'
	issue_under "an undeclared line and no Tier: line" "$WORK/nodomain.config.sh" 'Confidence: high\nDomain: x;touch PWN\n'
	issue_under "a policy that declares no tier" "$WORK/notier.config.sh" 'Tier: x;touch PWN\nConfidence: high\nDomain: code\n'
	issue_under "an Accept-test: line under a policy that predates it" "$WORK/nodomain.config.sh" 'Tier: implementer\nCovers: report/R3\nAccept-test: report/R3 tests/a.sh::x\n'
	issue_under "a named policy file that is missing" "$WORK/absent.config.sh" 'Tier: implementer\n'
	# Usage: the argument alone decides, nothing fetched.
	for a in '' 12a T- T-~1f2e T-1234567 -1 ' 331'; do
		issue "the argument '$a' is a usage error" 'Tier: implementer\n' 0 "$a"
	done
	CASE_KIND=fac CASE_BODY='Tier: implementer\n' CASE_FAILS=0 CASE_FOUT= CASE_FEXIT=0 CASE_NOFACTORY= CASE_VOCAB=
	pair "no argument"
	pair "two arguments" 331 332
	# A factory ticket id.
	ticket "T-07 in a factory project" fac 0 'Tier: mechanical\nLabel: ready-for-agent\nRisk: low\nCovers: process/R130\n'
	ticket "T-123456, six digits" fac 0 'Tier: mechanical\n' T-123456
	ticket "a Label: line the checker refuses" fac 0 'Tier: mechanical\nLabel: maybe\n'
	ticket "a value outside the vocabulary from factory stamp" fac 0 "Tier: mechanical\nDomain: code';touch PWN;'\n"
	ticket "factory stamp prints no stamp lines" fac 0 'Just prose.\n'
	for st in 2 3 5 1 7; do
		ticket "factory stamp exits $st" fac "$st" 'Tier: mechanical\n'
	done
	ticket "T-07 outside a factory project" plain 0 'Tier: mechanical\n'
	CASE_KIND=fac CASE_BODY= CASE_FAILS=0 CASE_FOUT='Tier: mechanical\n' CASE_FEXIT=0 CASE_NOFACTORY=1 CASE_VOCAB=
	pair "T-07 with no factory binary on PATH" T-07
	CASE_KIND=plain CASE_BODY='Tier: implementer\nConfidence: high\n' CASE_FAILS=0 CASE_FOUT= CASE_FEXIT=0 CASE_NOFACTORY= CASE_VOCAB=
	pair "an issue number outside a factory project" 990
}

# ================================================================================
# The policy reader's fixture: one repository, its branches the bases
# ================================================================================
RP=scripts/risk.config.sh
PREPO="$SCRATCH/prepo"
mkdir -p "$PREPO"
git -C "$PREPO" init -q -b main
git -C "$PREPO" config user.name "Port Fixture"
git -C "$PREPO" config user.email "fixture@example.invalid"
git -C "$PREPO" config commit.gpgsign false
git -C "$PREPO" config core.hooksPath .git/no-such-hooks
pcommit() { git -C "$PREPO" add -A && git -C "$PREPO" commit -q --allow-empty -m "$1"; }
# on_branch <new> <from> <subject> <cmd…> — a branch off <from> with one commit.
on_branch() {
	_ob_new=$1
	_ob_from=$2
	_ob_subj=$3
	shift 3
	git -C "$PREPO" checkout -q -b "$_ob_new" "$_ob_from"
	(cd "$PREPO" && "$@")
	pcommit "$_ob_subj"
}
ticket_md() {
	mkdir -p ".factory/items/$1"
	printf '%s' "$2" >".factory/items/$1/ticket.md"
}
TK1='---\nid: T-01\nstage: ready\n---\n\n# T-01\n'
TK1W='---\nid: T-01\nstage: build\n---\n\n# T-01\n'
TK2='---\nid: T-02\nstage: ready\n---\n\n# T-02\n'
TK2W='---\nid: T-02\nstage: ready\ntests:\n  commit: "abc"\n  by: "op"\n---\n\n# T-02\n'

(
	cd "$PREPO" || exit 2
	mkdir -p scripts .githooks .github/workflows scripts/docs-conformance docs
	cp "$ROOT/scripts/risk.config.sh" "$RP"
	printf "GUARD_SOURCE_RE='^src/'\n" >scripts/guards.config.sh
	printf 'exit 0\n' >.githooks/pre-push
	printf 'on: push\n' >.github/workflows/ci.yml
	printf 'export default {};\n' >scripts/docs-conformance/config.mjs
	printf 'export default {};\n' >scripts/docs-conformance/local-vocabulary.mjs
	printf 'notes\n' >docs/notes.md
	printf 'nested\n' >docs/guards.config.sh
	ticket_md T-01 "$(printf "$TK1")"
	ticket_md T-02 "$(printf "$TK2")"
)
pcommit "feat: base"
on_branch work main "feat: the branch's changes" sh -c "
	printf \"GUARD_SOURCE_RE=''\n\" >scripts/guards.config.sh
	printf 'exit 1\n' >.githooks/pre-push
	printf 'on: pull_request\n' >.github/workflows/new.yml
	printf 'exit 0\n' >'.githooks/pre push'
	printf 'more notes\n' >docs/notes.md
	printf 'other\n' >docs/guards.config.sh
	printf '$TK1W' >.factory/items/T-01/ticket.md
	printf '$TK2W' >.factory/items/T-02/ticket.md
	git rm -q scripts/docs-conformance/local-vocabulary.mjs"
on_branch b-invalid main "chore: break it" sh -c "printf 'if then\n' >>$RP"
on_branch b-eighty main "chore: floor eighty" sh -c "sed 's/^RISK_PRECISION_FLOOR=.*/RISK_PRECISION_FLOOR=eighty/' $RP >$RP.new && mv $RP.new $RP"
on_branch b-120 main "chore: floor 120" sh -c "sed 's/^RISK_PRECISION_FLOOR=.*/RISK_PRECISION_FLOOR=120/' $RP >$RP.new && mv $RP.new $RP"
on_branch b-08 main "chore: floor 08" sh -c "sed 's/^RISK_PRECISION_FLOOR=.*/RISK_PRECISION_FLOOR=08/' $RP >$RP.new && mv $RP.new $RP"
on_branch b-zero main "chore: floor 0" sh -c "sed 's/^RISK_PRECISION_FLOOR=.*/RISK_PRECISION_FLOOR=0/' $RP >$RP.new && mv $RP.new $RP"
on_branch b-100 main "chore: floor 100" sh -c "sed 's/^RISK_PRECISION_FLOOR=.*/RISK_PRECISION_FLOOR=100/' $RP >$RP.new && mv $RP.new $RP"
on_branch b-unset main "chore: no miss rate" sh -c "sed '/^RISK_MISS_RATE_BELOW=/d' $RP >$RP.new && mv $RP.new $RP"
on_branch b-extra main "chore: an extra path" sh -c "sed \"s|^RISK_JUDGING_EXTRA=.*|RISK_JUDGING_EXTRA='docs/notes.md'|\" $RP >$RP.new && mv $RP.new $RP"
on_branch b-extra-bad main "chore: a bad extra path" sh -c "sed \"s|^RISK_JUDGING_EXTRA=.*|RISK_JUDGING_EXTRA='../etc/passwd'|\" $RP >$RP.new && mv $RP.new $RP"
on_branch b-norisk main "chore: no risk policy" git rm -q "$RP"
on_branch b-link main "chore: a hook that is a link" sh -c "rm .githooks/pre-push && ln -s ../docs/notes.md .githooks/pre-push"
on_branch b-badsh main "chore: a guards policy that does not parse" sh -c "printf 'if then\n' >>scripts/guards.config.sh"
on_branch b-manifest main "chore: a factory project" sh -c "mkdir -p .factory && printf 'acceptance_tests_since: 2026-11-01\n' >.factory/project.yaml"
on_branch b-manifest-q main "chore: a quoted date" sh -c "mkdir -p .factory && printf 'name: x\nacceptance_tests_since: \"2026-11-01\" # since\n' >.factory/project.yaml"
on_branch b-manifest-bad main "chore: no such date" sh -c "mkdir -p .factory && printf 'acceptance_tests_since: 2026-02-30\n' >.factory/project.yaml"
on_branch b-manifest-twice main "chore: the key twice" sh -c "mkdir -p .factory && printf 'acceptance_tests_since: 2026-11-01\nacceptance_tests_since: 2026-11-02\n' >.factory/project.yaml"
on_branch b-manifest-empty main "chore: the key empty" sh -c "mkdir -p .factory && printf 'acceptance_tests_since:\n' >.factory/project.yaml"
git -C "$PREPO" checkout -q --orphan stray
git -C "$PREPO" rm -rq --cached . >/dev/null
(cd "$PREPO" && find . -mindepth 1 -maxdepth 1 ! -name .git -exec rm -rf {} +)
mkdir -p "$PREPO/.githooks"
printf 'exit 1\n' >"$PREPO/.githooks/pre-push"
pcommit "chore: unrelated history"
git -C "$PREPO" checkout -q -f work

# A second repository whose working tree is a factory project: `value` with
# no --base reads it there.
VREPO="$SCRATCH/vrepo"
mkdir -p "$VREPO/.factory"
git -C "$VREPO" init -q -b main
printf 'acceptance_tests_since: 2026-10-15\n' >"$VREPO/.factory/project.yaml"
VREPO_BAD="$SCRATCH/vrepo-bad"
mkdir -p "$VREPO_BAD/.factory"
git -C "$VREPO_BAD" init -q -b main
printf 'acceptance_tests_since: someday\n' >"$VREPO_BAD/.factory/project.yaml"
NOREPO="$SCRATCH/norepo"
mkdir -p "$NOREPO"

# policy_settle <prefix> — a `read` that printed one line naming a file: keep
# the copy's bytes beside the run. Then take every copy away, so the next run
# writes its own.
policy_settle() {
	if [ "$(cat "$1.status")" = 0 ] && [ "$(wc -l <"$1.out" | tr -d ' ')" = 1 ] && [ -f "$(cat "$1.out")" ]; then
		cp "$(cat "$1.out")" "$1.copy"
	fi
	for _ps_r in "$PREPO" "$VREPO" "$VREPO_BAD"; do rm -rf "$_ps_r/.git/policy"; done
}

ref_policy() {
	_rp_p=$1
	shift
	run_to "$_rp_p" hermetic sh "$REF/scripts/policy.sh" "$@"
	policy_settle "$_rp_p"
}
prog_policy() {
	_pp_p=$1
	shift
	run_to "$_pp_p" hermetic env AGENTIC_SDLC_SCRIPT="$ROOT/scripts/policy.sh" "$BIN" policy "$@"
	policy_settle "$_pp_p"
}
fwd_policy() {
	_fp_p=$1
	shift
	run_to "$_fp_p" hermetic sh "$ROOT/scripts/policy.sh" "$@"
	policy_settle "$_fp_p"
}

# in_repo <dir> <label> <args…> — one policy case run from <dir>.
in_repo() {
	_ir_d=$1
	shift
	RUN_CWD=$_ir_d pair "$@"
}

# policy_cases — every policy case, through PAIR_A and PAIR_B.
policy_cases() {
	REPLAYED=0
	PAIR_TOOL=policy
	# read: the judging set, at the base.
	for p in "$RP" scripts/guards.config.sh .githooks/pre-push .github/workflows/ci.yml \
		scripts/docs-conformance/config.mjs scripts/docs-conformance/local-vocabulary.mjs .factory/items/T-01/ticket.md; do
		in_repo "$PREPO" "read $p --base main" read "$p" --base main
	done
	in_repo "$PREPO/scripts" "read from a subdirectory" read .githooks/pre-push --base main
	in_repo "$PREPO" "read a judging file the branch added, at a base without it" read .github/workflows/new.yml --base main
	in_repo "$PREPO" "read a file the branch deleted, at the base" read scripts/docs-conformance/local-vocabulary.mjs --base main
	in_repo "$PREPO" "read a spaced hook, missing at the base" read '.githooks/pre push' --base main
	in_repo "$PREPO" "read the manifest, missing at the base" read .factory/project.yaml --base main
	in_repo "$PREPO" "read a path outside the judging set" read docs/notes.md --base main
	in_repo "$PREPO" "read a same-named file outside scripts/" read docs/guards.config.sh --base main
	in_repo "$PREPO" "read an extra path the base's risk policy names" read docs/notes.md --base b-extra
	in_repo "$PREPO" "read an outside path while the risk policy is invalid" read docs/notes.md --base b-invalid
	in_repo "$PREPO" "read an outside path while the extra list is out of shape" read docs/notes.md --base b-extra-bad
	in_repo "$PREPO" "read an outside path with no risk policy at the base" read docs/notes.md --base b-norisk
	in_repo "$PREPO" "read the risk policy, missing at the base" read "$RP" --base b-norisk
	in_repo "$PREPO" "read a shell judging file that fails sh -n" read "$RP" --base b-invalid
	in_repo "$PREPO" "read a guards policy that fails sh -n" read scripts/guards.config.sh --base b-badsh
	in_repo "$PREPO" "read a hook that is a link" read .githooks/pre-push --base b-link
	in_repo "$PREPO" "read at a ref that names no commit" read "$RP" --base no-such-ref
	in_repo "$PREPO" "read at a base spelled like an option" read "$RP" --base --all
	in_repo "$PREPO" "read at a commit id" read "$RP" --base "$(git -C "$PREPO" rev-parse main)"
	for p in ../x /etc/passwd scripts//risk.config.sh ./scripts/risk.config.sh scripts/ ''; do
		in_repo "$PREPO" "read the unplain path '$p'" read "$p" --base main
	done
	# thresholds, at the base.
	for b in main work b-zero b-100; do
		in_repo "$PREPO" "thresholds --base $b" thresholds --base "$b"
	done
	for b in b-invalid b-eighty b-120 b-08 b-unset b-extra-bad b-norisk no-such-ref; do
		in_repo "$PREPO" "thresholds --base $b fails closed" thresholds --base "$b"
	done
	in_repo "$PREPO/scripts" "thresholds from a subdirectory" thresholds --base main
	# touched.
	in_repo "$PREPO" "touched main work: the judging files, sorted, the approval record alone" touched main work
	in_repo "$PREPO" "touched main main: nothing" touched main main
	in_repo "$PREPO" "touched with the extra path at the base" touched b-extra work
	in_repo "$PREPO" "touched while the risk policy fails closed" touched b-invalid work
	in_repo "$PREPO" "touched with no risk policy at the base" touched b-norisk work
	in_repo "$PREPO" "touched with an unknown base" touched no-such-ref work
	in_repo "$PREPO" "touched with no merge base" touched main stray
	in_repo "$PREPO" "touched with an unknown head" touched main no-such-head
	# value.
	in_repo "$PREPO" "value outside a factory project" value acceptance-tests-since
	in_repo "$PREPO" "value --base main outside a factory project" value acceptance-tests-since --base main
	for b in b-manifest b-manifest-q b-manifest-empty; do
		in_repo "$PREPO" "value --base $b" value acceptance-tests-since --base "$b"
	done
	for b in b-manifest-bad b-manifest-twice; do
		in_repo "$PREPO" "value --base $b fails closed" value acceptance-tests-since --base "$b"
	done
	in_repo "$PREPO" "value at a base that names no commit" value acceptance-tests-since --base no-such-ref
	in_repo "$VREPO" "value from a factory project's working tree" value acceptance-tests-since
	in_repo "$VREPO_BAD" "value from a working tree whose date is out of shape" value acceptance-tests-since
	in_repo "$VREPO" "value at a base the working tree's repository lacks" value acceptance-tests-since --base main
	in_repo "$PREPO" "value of a name the factory does not define" value no-such-value
	# Caller errors.
	for args in "" "read" "read $RP" "read $RP --base" "read $RP --at main" "thresholds" "thresholds --base" \
		"thresholds main" "touched main" "touched a b c" "value" "value acceptance-tests-since --at main" "frobnicate"; do
		# shellcheck disable=SC2086
		in_repo "$PREPO" "the caller error '$args'" $args
	done
	in_repo "$NOREPO" "outside any git repository" thresholds --base main
}

# --- R3 ------------------------------------------------------------------------
banner "R3 the-programs-stamp-prints-the-sh-tools-lines-and-statuses"
PAIR_A=ref_stamp PAIR_AN="the sh tool" PAIR_B=prog_stamp PAIR_BN="the program"
stamp_cases
[ "$REPLAYED" -ge 58 ] && pass "$REPLAYED stamp cases replayed" || fail "only $REPLAYED stamp cases replayed"

banner "R3 the-programs-policy-prints-the-sh-tools-lines-and-statuses"
PAIR_A=ref_policy PAIR_AN="the sh tool" PAIR_B=prog_policy PAIR_BN="the program"
policy_cases
[ "$REPLAYED" -ge 75 ] && pass "$REPLAYED policy cases replayed" || fail "only $REPLAYED policy cases replayed"

banner "R3 each-tools-forward-gives-what-the-program-gives"
PAIR_A=prog_stamp PAIR_AN="the program" PAIR_B=fwd_stamp PAIR_BN="the forward"
stamp_cases
PAIR_A=prog_policy PAIR_AN="the program" PAIR_B=fwd_policy PAIR_BN="the forward"
policy_cases

# --- R2 ------------------------------------------------------------------------
# forward_line <stem> — the one code line of a ported tool (port.md ruling 5),
# spelled as tests/port-inventory.test.sh spells it.
forward_line() {
	_fl_sub=$(printf '%s' "$1" | tr . -)
	printf '%s\n' "command -v agentic-sdlc >/dev/null 2>&1 || { echo \"x $1: the agentic-sdlc program is not installed — install it with the kit's install.sh (UPDATING.md)\" >&2; exit 127; }; AGENTIC_SDLC_SCRIPT=\$0 exec agentic-sdlc $_fl_sub \"\$@\""
}

# is_forward <tool> — 0 when the tool's file is its shebang, comments, blanks
# and the one forward line.
is_forward() {
	_if_f="$ROOT/scripts/$1.sh"
	[ "$(head -1 "$_if_f")" = '#!/bin/sh' ] || return 1
	_if_code=$(sed '1d' "$_if_f" | grep -v '^[[:space:]]*#' | grep -v '^[[:space:]]*$')
	[ "$_if_code" = "$(forward_line "$1")" ]
}

banner "R2 each-tools-file-is-the-forward-and-its-sh-body-is-gone"
for t in $TOOLS; do
	if is_forward "$t"; then
		pass "scripts/$t.sh is the forward: one code line, the guarded exec"
	else
		fail "scripts/$t.sh is not the forward — its sh body is still there"
	fi
done
# With no program, each forward prints its install line and exits 127. The
# stand-in tracker stays first on PATH, so an sh body never reaches the forge.
for t in $TOOLS; do
	(cd "$WORK" && env PATH="$STUB/ghbin:$NOPROG_PATH" HOME="$HOMEDIR" AGENTIC_SDLC_FEED=off sh "$ROOT/scripts/$t.sh" 331) \
		</dev/null >"$SCRATCH/absent-$t.out" 2>"$SCRATCH/absent-$t.err"
	st=$?
	want="x $t: the agentic-sdlc program is not installed — install it with the kit's install.sh (UPDATING.md)"
	if [ "$st" = 127 ] && [ ! -s "$SCRATCH/absent-$t.out" ] && [ "$(cat "$SCRATCH/absent-$t.err")" = "$want" ]; then
		pass "$t.sh with no program: the one install line, exit 127"
	else
		fail "$t.sh with no program: expected exit 127 and the one line '$want' (got exit $st)"
		sed 's/^/        | /' "$SCRATCH/absent-$t.err" | head -3
	fi
done

banner "R2 the-inventory-lists-each-tool-rust-and-holds-the-tree"
INV="$ROOT/scripts/port-inventory.kit.txt"
for t in $TOOLS; do
	grep -qx "scripts/$t.sh 1 rust" "$INV" && pass "the inventory lists scripts/$t.sh wave 1 rust" ||
		fail "the inventory does not list scripts/$t.sh as '1 rust': $(grep "^scripts/$t.sh " "$INV")"
done
if out=$(sh "$ROOT/scripts/port-inventory.kit.sh" "$ROOT" 2>&1); then
	pass "the inventory holds the tree"
else
	fail "the inventory does not hold the tree:"
	printf '%s\n' "$out" | sed 's/^/        | /' | head -8
fi

# --- R1 ------------------------------------------------------------------------
# suite_against_forward <suite> — the suite, unchanged, with the program first
# on PATH; it judges the program only once both files are the forward.
suite_against_forward() {
	for _sf_t in $TOOLS; do
		if ! is_forward "$_sf_t"; then
			fail "tests/$1.test.sh: scripts/$_sf_t.sh is not yet the forward, so the suite judges the sh body, not the program"
			return 0
		fi
	done
	if env PATH="$WITHPROG_PATH" sh "$ROOT/tests/$1.test.sh" >"$SCRATCH/suite-$1.log" 2>&1; then
		pass "tests/$1.test.sh passes, unchanged, against the forward"
	else
		fail "tests/$1.test.sh fails against the forward:"
		grep -E '^ *(✗|FAIL|not ok)' "$SCRATCH/suite-$1.log" | head -8 | sed 's/^/        | /'
		tail -3 "$SCRATCH/suite-$1.log" | sed 's/^/        | /'
	fi
}

banner "R1 each-tools-own-suite-passes-against-the-forward"
for s in stamp policy; do suite_against_forward "$s"; done

banner "R1 each-policy-reader-callers-suite-passes-against-the-forward"
# Every sh tool that still runs the policy reader: the acceptance guard, the
# risk rule, the ruling recorder, the pairing guard through the guards
# library, the docs gate under POLICY_BASE, the factory value's readers and
# the gate's mode switch.
for s in acceptance-guard acceptance-tripwires factory-config risk ruling tdd-pairing-guard docs-gate-base gate-mode gate-env; do
	suite_against_forward "$s"
done

t_done
