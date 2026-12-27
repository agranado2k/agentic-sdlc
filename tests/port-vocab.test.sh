#!/bin/sh
# tests/port-vocab.test.sh — wave 1's vocabulary checker, moved into the
# program (PRD-18, T-117; port/R1, port/R2, port/R3).
#
# WHAT IT HOLDS.
#
# - THE PROGRAM PRINTS THE SH TOOL'S LINES (port/R3). `agentic-sdlc vocab`
#   takes the sh checker's arguments and standard input and gives its stdout,
#   stderr and exit status byte for byte: `check` (the verb said or left
#   out), `--writer`, `fields`, lines as arguments or on stdin, every kind of
#   field the shipped policy declares, and every policy error a named
#   VOCAB_CONFIG can carry. THE REFERENCE is the sh checker as it was before
#   the port: `scripts/` at REF_COMMIT (main, T-115 landed, before T-116 and
#   T-117), extracted with git into a scratch directory, the current tree's
#   vocabulary policy copied beside it so both sides read the same tokens.
#   The program is run directly, AGENTIC_SDLC_SCRIPT set as the forward sets
#   it. A message naming where a side's checker lives names it `ROOT`.
#
#   Every policy file here is comments, blanks and assignments: the program
#   reads its policy through the policy-file parser (docs/specs/port.md,
#   rulings 6 to 8), so a policy that runs a command is refused there, by
#   design, where sh sourced it — no byte-for-byte case can hold both.
#
# - THE POLICY AS THE BASE HAS IT (port/R3). Under POLICY_BASE the checker
#   reads its own repository's policy at that ref. Each side runs from a
#   fixture repository of its own — the reference's `scripts/`, or this
#   tree's — with the same history: `main` holds the shipped policy, `pr`
#   widens the tiers, `nopolicy` deletes the file. Beside those: an override
#   naming the judging file, one outside the repository, a ref that names no
#   commit, a checker standing in another repository, and a checker extracted
#   outside any repository, with and without a policy beside it.
#
# - THE FORWARD PASSES THE PROGRAM THROUGH (port/R3). `sh scripts/vocab.sh`
#   gives what the program run directly gives, on the same cases.
#
# - THE SH FILE IS THE FORWARD (port/R2). The checker's file is its shebang,
#   comments, blanks and the one guarded exec line of docs/specs/port.md's
#   ruling 5; the inventory lists it `rust` and holds the tree.
#
# - THE SUITES PASS AGAINST THE FORWARD (port/R1). The checker's two suites,
#   and the suites of the tools that run it, run unchanged with the program
#   first on PATH, once its file is the forward — so it is the program those
#   suites judge.
#
# HERMETIC. Every run has AGENTIC_SDLC_FEED=off, a scratch HOME, no
# VOCAB_CONFIG or POLICY_BASE but a case's own, and git held below the
# scratch directory. The program is built here, from this tree, by
# tests/lib.sh's t_build_program: no cargo, or a failed build, FAILS every
# case naming why — never a skip. REF_COMMIT must be reachable: a shallow
# clone fails the reference banner, naming why.
#
# One banner per acceptance test, each named on T-117's `Accept-test:` lines.
#
# Kit-only: bootstrap.sh's KIT_ONLY list deletes it, like every suite.
#
# Usage: sh tests/port-vocab.test.sh

set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
. "$ROOT/tests/lib.sh"
cd "$ROOT" || exit 2
t_init
SCRATCH=$(cd "$SCRATCH" && pwd -P)

REF_COMMIT=97805c85e5890e2aa214385b2557abfcf2e2c59c
TOOLS="vocab"
BASE_PATH=$PATH

# --- the program ----------------------------------------------------------------
banner "Build the agentic-sdlc program from this tree"
if BIN=$(t_build_program "$ROOT" "$SCRATCH/build.log"); then
	pass "built $BIN"
else
	fail "$BIN"
	BIN=/nonexistent/agentic-sdlc
fi

# path_without_program — BASE_PATH with every directory holding an executable
# agentic-sdlc taken out: this machine may have one installed.
path_without_program() {
	_pw_out=
	_pw_ifs=$IFS
	IFS=:
	for _pw_d in $BASE_PATH; do
		[ -n "$_pw_d" ] || continue
		[ -x "$_pw_d/agentic-sdlc" ] && continue
		_pw_out="${_pw_out:+$_pw_out:}$_pw_d"
	done
	IFS=$_pw_ifs
	printf '%s\n' "$_pw_out"
}
NOPROG_PATH=$(path_without_program)
PROGDIR="$SCRATCH/progbin"
mkdir -p "$PROGDIR"
ln -s "$BIN" "$PROGDIR/agentic-sdlc"
WITHPROG_PATH="$PROGDIR:$NOPROG_PATH"

HOMEDIR="$SCRATCH/home"
mkdir -p "$HOMEDIR/state"

# hermetic <cmd…> — the command with this suite's environment, the program
# first on PATH, git never looking above the scratch directory.
hermetic() {
	env -u TRACE_SESSION -u TRACE_RUN -u TRACE_PARENT -u TRACE_DIR -u TRACE_QUIET \
		-u AGENTIC_SDLC_SCRIPT -u VOCAB_CONFIG -u POLICY_BASE -u GIT_DIR -u GIT_WORK_TREE \
		PATH="$WITHPROG_PATH" HOME="$HOMEDIR" XDG_STATE_HOME="$HOMEDIR/state" \
		GIT_CEILING_DIRECTORIES="$SCRATCH" AGENTIC_SDLC_FEED=off "$@"
}

# --- the reference: the sh tool before the port ---------------------------------
banner "Extract the sh tool as it was before the port"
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

# --- the fixture roots ----------------------------------------------------------
# A root is where a side's checker lives, as `<root>/scripts/vocab.sh`:
#   tree   — the reference's extraction, or this tree;
#   repo   — a git repository holding the side's scripts/, its history the
#            same on both sides: main, pr (widened), nopolicy (deleted);
#   loose  — the side's scripts/ outside any repository, its policy beside it;
#   bare   — the same with no policy beside it.
fixture_repo() {
	_fr_d=$1
	mkdir -p "$_fr_d"
	cp -R "$2" "$_fr_d/scripts"
	git -C "$_fr_d" init -q -b main
	git -C "$_fr_d" config user.name "Port Fixture"
	git -C "$_fr_d" config user.email "fixture@example.invalid"
	git -C "$_fr_d" config commit.gpgsign false
	git -C "$_fr_d" config core.hooksPath .git/no-such-hooks
	git -C "$_fr_d" add -A && git -C "$_fr_d" commit -q -m "chore: base"
	git -C "$_fr_d" checkout -q -b nopolicy
	git -C "$_fr_d" rm -q scripts/vocab.config.sh && git -C "$_fr_d" commit -q -m "chore: drop the vocabulary policy"
	git -C "$_fr_d" checkout -q -b pr main
	printf "VOCAB_TIER='planner implementer mechanical reviewer wizard'\n" >>"$_fr_d/scripts/vocab.config.sh"
	git -C "$_fr_d" add -A && git -C "$_fr_d" commit -q -m "feat: widen the tiers"
}
fixture_repo "$SCRATCH/repo-ref" "$REF/scripts"
fixture_repo "$SCRATCH/repo-prog" "$ROOT/scripts"
for side in ref prog; do
	if [ "$side" = ref ]; then src="$REF/scripts"; else src="$ROOT/scripts"; fi
	mkdir -p "$SCRATCH/loose-$side" "$SCRATCH/bare-$side"
	cp -R "$src" "$SCRATCH/loose-$side/scripts"
	cp -R "$src" "$SCRATCH/bare-$side/scripts"
	rm -f "$SCRATCH/bare-$side/scripts/vocab.config.sh"
done
# Another repository, whose main is not the checker's.
OTHER="$SCRATCH/other"
mkdir -p "$OTHER"
git -C "$OTHER" init -q -b main
git -C "$OTHER" -c user.name=x -c user.email=x@example.invalid -c commit.gpgsign=false commit -q --allow-empty -m "chore: root"
OTHER_HEAD=$(git -C "$OTHER" rev-parse HEAD)

# root_of <side> — the case's root for a side, from CASE_ROOT.
root_of() {
	case ${CASE_ROOT:-tree} in
	tree) if [ "$1" = ref ]; then echo "$REF"; else echo "$ROOT"; fi ;;
	*) echo "$SCRATCH/$CASE_ROOT-$1" ;;
	esac
}

# subst <root> <text> — the text with @ROOT@ written as the side's root.
subst() { printf '%s\n' "$2" | sed "s#@ROOT@#$1#g"; }

# run_to <prefix> <root> <cmd…> — run it in the case's cwd (CASE_CWD, @ROOT@
# its root; WORK by default) with the case's environment (CASE_ENV, blank
# separated assignments, @ROOT@ its root) and stdin from RUN_IN (or
# /dev/null), its streams kept byte for byte in <prefix>.out and <prefix>.err
# — the root's path written ROOT — and its status in <prefix>.status.
run_to() {
	_rt_p=$1
	_rt_root=$2
	shift 2
	_rt_cwd=$(subst "$_rt_root" "${CASE_CWD:-$WORK}")
	_rt_env=$(subst "$_rt_root" "${CASE_ENV:-}")
	# shellcheck disable=SC2086  # the case's assignments, one word each
	(cd "$_rt_cwd" && hermetic env $_rt_env "$@") <"${RUN_IN:-/dev/null}" >"$_rt_p.out" 2>"$_rt_p.err"
	echo $? >"$_rt_p.status"
	_rt_phys=$(cd "$_rt_root" && pwd -P)
	for _rt_f in "$_rt_p.out" "$_rt_p.err"; do
		sed -e "s#$_rt_root#ROOT#g" -e "s#$_rt_phys#ROOT#g" "$_rt_f" >"$_rt_f.n" && mv "$_rt_f.n" "$_rt_f"
	done
	return 0
}

ref_vocab() {
	_rv_p=$1
	shift
	_rv_r=$(root_of ref)
	run_to "$_rv_p" "$_rv_r" sh "$_rv_r/scripts/vocab.sh" "$@"
}
prog_vocab() {
	_pv_p=$1
	shift
	_pv_r=$(root_of prog)
	run_to "$_pv_p" "$_pv_r" env AGENTIC_SDLC_SCRIPT="$_pv_r/scripts/vocab.sh" "$BIN" vocab "$@"
}
fwd_vocab() {
	_fv_p=$1
	shift
	_fv_r=$(root_of prog)
	run_to "$_fv_p" "$_fv_r" sh "$_fv_r/scripts/vocab.sh" "$@"
}

# show <file> — a file's bytes for a failure message.
show() { sed 's/^/        > /' "$1" | head -12; }

same_run() {
	cmp -s "$1.out" "$2.out" && cmp -s "$1.err" "$2.err" && cmp -s "$1.status" "$2.status"
}

differ() {
	fail "$1: $2 and $4 differ (status $(cat "$3.status") vs $(cat "$5.status"))"
	echo "        $2 stdout:"
	show "$3.out"
	echo "        $2 stderr:"
	show "$3.err"
	echo "        $4 stdout:"
	show "$5.out"
	echo "        $4 stderr:"
	show "$5.err"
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
		pass "vocab: $_pr_l (status $(cat "$SCRATCH/p$PAIR_N.a.status"))"
	else
		differ "vocab: $_pr_l" "$PAIR_AN" "$SCRATCH/p$PAIR_N.a" "$PAIR_BN" "$SCRATCH/p$PAIR_N.b"
	fi
	REPLAYED=$((REPLAYED + 1))
}

# plain <label> <args…> — a case in the tree, no policy named, no stdin.
plain() {
	CASE_ROOT=tree CASE_ENV= CASE_CWD= RUN_IN=
	pair "$@"
}
# stdin <label> <file> <args…> — a case in the tree with <file> on stdin.
stdin() {
	_si_l=$1
	CASE_ROOT=tree CASE_ENV= CASE_CWD= RUN_IN=$2
	shift 2
	pair "$_si_l" "$@"
}
# under <label> <policy file> <args…> — a case under a named policy.
under() {
	_un_l=$1
	CASE_ROOT=tree CASE_ENV="VOCAB_CONFIG=$2" CASE_CWD= RUN_IN=
	shift 2
	pair "$_un_l" "$@"
}
# based <label> <root> <env> <cwd> <args…> — a POLICY_BASE case.
based() {
	_bd_l=$1
	CASE_ROOT=$2 CASE_ENV=$3 CASE_CWD=$4 RUN_IN=
	shift 4
	pair "$_bd_l" "$@"
}

# --- the inputs ------------------------------------------------------------------
P="$WORK/pol"
mkdir -p "$P"
printf 'Prose.\nTier: implementer\nConfidence: low\n- Tier: planner\n**Severity:** high\nDomain: content\n' >"$WORK/body"
printf 'Tier: implementer\r\nConfidence: high\r\n' >"$WORK/crlf"
printf 'Tier: implementer\nTier: planner\n' >"$WORK/two-tiers"
: >"$WORK/empty"
printf 'Command shaped: yes\nAction: apply\n' >"$WORK/rule"
printf 'Tier: Implementor\nSeverity: Medium-High\nLabel: maybe\n' >"$WORK/three-bad"

# Named policies, every one comments, blanks and assignments.
w() { printf '%s\n' "$2" >"$P/$1"; }
w own.config.sh "VOCAB_FIELDS='tier severity mood'
VOCAB_OPEN=''
VOCAB_TIER='planner implementer mechanical reviewer'
VOCAB_SEVERITY='blocking advisory'
VOCAB_MOOD='calm brisk'
VOCAB_RULES=''"
w norules.config.sh "VOCAB_FIELDS='action command-shaped'
VOCAB_ACTION='apply reply escalate'
VOCAB_COMMAND_SHAPED='yes no'"
: >"$P/empty.config.sh"
w comments.config.sh "# only comments

# and blanks"
w badrule.config.sh "VOCAB_FIELDS='tier'
VOCAB_OPEN=''
VOCAB_TIER='planner implementer mechanical reviewer'
VOCAB_RULES='tier=planner => label=none'"
w badtok.config.sh "VOCAB_FIELDS='tier'
VOCAB_OPEN=''
VOCAB_TIER='planner implementer mechanical reviewer'
VOCAB_RULES='tier=senior => tier!=planner'"
w badshape.config.sh "VOCAB_FIELDS='severity'
VOCAB_OPEN=''
VOCAB_SEVERITY='Critical High'
VOCAB_RULES=''"
w notok.config.sh "VOCAB_FIELDS='severity mood'
VOCAB_OPEN=''
VOCAB_SEVERITY='high low'
VOCAB_RULES=''"
w malformed.config.sh "VOCAB_FIELDS='tier label'
VOCAB_OPEN=''
VOCAB_TIER='planner implementer mechanical reviewer'
VOCAB_LABEL='ready-for-agent none'
VOCAB_RULES='tier planner => label=none'"
w malformed2.config.sh "VOCAB_FIELDS='tier'
VOCAB_OPEN=''
VOCAB_TIER='planner implementer mechanical reviewer'
VOCAB_RULES='tier=planner'"
w reserved.config.sh "VOCAB_FIELDS='tier fields'
VOCAB_OPEN=''
VOCAB_TIER='planner'
VOCAB_RULES=''"
w badfield.config.sh "VOCAB_FIELDS='Tier'
VOCAB_OPEN=''
VOCAB_TIER='planner'
VOCAB_RULES=''"
w openrule.config.sh "VOCAB_FIELDS='domain tier'
VOCAB_OPEN='domain'
VOCAB_TIER='planner implementer mechanical reviewer'
VOCAB_RULES='domain=content => tier=planner'"
w contradiction.config.sh "VOCAB_FIELDS='tier label'
VOCAB_OPEN=''
VOCAB_TIER='planner'
VOCAB_LABEL='none'
VOCAB_RULES='tier=planner => label!=none'"
w spelled.config.sh "# the file's own names expand, in double quotes and bare
LEVELS='low high'
VOCAB_FIELDS=\"risk confidence\"
VOCAB_RISK=\$LEVELS
VOCAB_CONFIDENCE=\"\${LEVELS} medium\"
VOCAB_RULES='risk=high => confidence!=low'"
w qualified.config.sh "VOCAB_FIELDS='risk'
VOCAB_QUALIFIED='risk'
VOCAB_RISK='low high'
VOCAB_RISK_QUALIFIED='high'
VOCAB_RISK_REASONS='security unclear'
VOCAB_RISK_RESERVED='unclear'"
w qualified-bad.config.sh "VOCAB_FIELDS='risk'
VOCAB_QUALIFIED='risk'
VOCAB_RISK='low high'
VOCAB_RISK_QUALIFIED='medium'
VOCAB_RISK_REASONS='security'"
w bounds-bad.config.sh "VOCAB_FIELDS='tier'
VOCAB_TIER='planner'
VOCAB_BOUND='many'"
w outside.config.sh "VOCAB_FIELDS='tier'
VOCAB_TIER='wizard'"
cp "$P/own.config.sh" "$WORK/slashless.config.sh"

# vocab_cases — every case, through PAIR_A and PAIR_B. REPLAYED counts.
vocab_cases() {
	REPLAYED=0
	# Lines as arguments, under the shipped policy.
	plain "a legal tier" 'Tier: implementer'
	plain "the check verb said" check 'Tier: implementer'
	plain "an invented tier" 'Tier: Implementor'
	plain "an empty value" 'Tier: '
	plain "a value outside the shape" 'Severity: Medium-High'
	plain "three refusals, one line each" 'Tier: Implementor' 'Severity: Medium-High' 'Label: maybe'
	plain "keys in any case, spaces and underscores for hyphens" 'TIER: planner' 'command_shaped: no' 'Command shaped: no' 'risk confidence: high'
	plain "a field twice with two values" 'Tier: implementer' 'tier: planner'
	plain "a field twice with one value" 'Tier: implementer' 'tier: implementer'
	plain "a line that is no decision line" 'Just prose' '- Tier: planner' '**Tier:** planner' 'Mood: brisk'
	plain "the shipped rule refuses its pair" 'Command shaped: yes' 'Action: apply'
	plain "the shipped rule accepts the others" 'Command shaped: yes' 'Action: reply'
	plain "an open field's token" 'Domain: content' 'Class: toil'
	plain "an open field's value outside the shape" 'Domain: Content'
	plain "a Targets: filter in its grammar" 'Targets: kind=finding.raise data.agent=security data.severity=high'
	plain "a Targets: filter outside it" "Targets: kind=finding.raise data.agent=x';touch PWN;'"
	plain "a qualified level with its reason" 'Risk: high shared-layer'
	plain "a qualified level with no reason" 'Risk: high'
	plain "a level that takes no reason, given one" 'Risk: low security'
	plain "a reserved reason from the planner" 'Risk: high outward'
	plain "a reserved reason from the risk rule" --writer risk-rule 'Risk: high outward'
	plain "the planner named as the writer" --writer planner 'Risk: high shared-layer'
	plain "a writer no policy names" --writer operator 'Risk: low'
	plain "a writer flag with no writer" --writer
	plain "a keyed field: an id and a tier" 'Test-tier: process/R41 suite' 'Test-tier: R2 unit'
	plain "a keyed field: a token outside it" 'Test-tier: process/R41 quantum'
	plain "a keyed field: an id outside the bound" 'Test-tier: R1234567 suite'
	plain "a keyed field: one key, two tokens" 'Test-tier: R1 suite' 'Test-tier: R1 unit'
	plain "a pin field: two pins for one key" 'Accept-test: report/R3 tests/r.test.sh::totals by area' 'Accept-test: report/R3 tests/r.test.sh::empty'
	plain "a pin field: a space in the path" 'Accept-test: report/R3 tests/report test.sh::totals'
	plain "a pin field: a leading /" 'Accept-test: report/R3 /etc/passwd::x'
	plain "a pin field: no test name" 'Accept-test: report/R3 tests/r.test.sh::'
	plain "a named field: a kind and a name" 'Edits: check self-host'
	plain "a named field: no name" 'Edits: check'
	plain "a named field: a kind outside it" 'Edits: wish self-host'
	plain "a run-id field: two run ids" 'Runs: 20261011T000000Z-2-0000dead 20261012T000000Z-3-0000beef'
	plain "a run-id field: not a run id" 'Runs: yesterday'
	plain "the verifier's word" 'Finding-verdict: confirmed'
	plain "closed fields of the ticket contract" 'Result: pass' 'Scope: outward' 'Surface: exit-code' 'Author-kind: bot'
	plain "fields" fields
	plain "fields with an argument" fields extra
	plain "no line at all, stdin empty"
	plain "an unknown verb" frobnicate
	plain "check with no line, stdin empty" check
	# Lines on stdin.
	stdin "a body on stdin" "$WORK/body"
	stdin "a body on stdin after check" "$WORK/body" check
	stdin "a CRLF body on stdin" "$WORK/crlf"
	stdin "two tiers on stdin" "$WORK/two-tiers"
	stdin "the rule's pair on stdin" "$WORK/rule"
	stdin "three refusals on stdin" "$WORK/three-bad"
	stdin "arguments win over stdin" "$WORK/three-bad" 'Tier: planner'
	# A named policy.
	under "a project's own vocabularies" "$P/own.config.sh" 'Severity: advisory' 'Mood: brisk'
	under "the shipped word refused once a project narrowed it" "$P/own.config.sh" 'Severity: high'
	under "a field the named policy does not declare" "$P/own.config.sh" 'Domain: content'
	under "fields under a named policy" "$P/own.config.sh" fields
	under "a policy with no VOCAB_RULES line" "$P/norules.config.sh" 'Command shaped: yes' 'Action: apply'
	under "fields under it: nothing of the defaults" "$P/norules.config.sh" fields
	under "an empty policy file" "$P/empty.config.sh" 'Tier: planner'
	under "a policy of comments and blanks" "$P/comments.config.sh" fields
	under "a named policy file that is missing" "$P/absent.config.sh" 'Tier: planner'
	under "a rule naming an undeclared field" "$P/badrule.config.sh" 'Tier: planner'
	under "a rule naming an undeclared token" "$P/badtok.config.sh" 'Tier: planner'
	under "a token outside the shape in the policy" "$P/badshape.config.sh" 'Severity: Critical'
	under "a closed field with no tokens" "$P/notok.config.sh" 'Severity: high'
	under "a rule with no = on its left" "$P/malformed.config.sh" 'Tier: planner'
	under "a rule with no =>, said by fields" "$P/malformed2.config.sh" fields
	under "a field named for the checker's own" "$P/reserved.config.sh" fields
	under "a field name outside the shape" "$P/badfield.config.sh" 'Tier: planner'
	under "a rule on an open field fires" "$P/openrule.config.sh" 'Domain: content' 'Tier: implementer'
	under "a rule set nothing can satisfy" "$P/contradiction.config.sh" 'Tier: planner'
	under "the file's own names expand" "$P/spelled.config.sh" fields
	under "…and its rule fires" "$P/spelled.config.sh" 'Risk: high' 'Confidence: low'
	under "a named qualified field" "$P/qualified.config.sh" 'Risk: high security'
	under "a named qualified field's reserved reason" "$P/qualified.config.sh" 'Risk: high unclear'
	under "a qualified level the levels lack" "$P/qualified-bad.config.sh" fields
	under "a line bound out of shape" "$P/bounds-bad.config.sh" fields
	CASE_ROOT=tree CASE_ENV="VOCAB_CONFIG=slashless.config.sh" CASE_CWD= RUN_IN=
	pair "a slash-less VOCAB_CONFIG is the cwd's file" fields
	# The policy as the base has it.
	based "POLICY_BASE unset: the working tree's widened policy" repo "" @ROOT@ 'Tier: wizard'
	based "POLICY_BASE=main refuses the word main lacks" repo POLICY_BASE=main @ROOT@ 'Tier: wizard'
	based "POLICY_BASE=main accepts main's word" repo POLICY_BASE=main @ROOT@ 'Tier: implementer'
	based "fields at the base" repo POLICY_BASE=main @ROOT@ fields
	based "fields at the branch" repo POLICY_BASE=pr @ROOT@ fields
	based "the base from a subdirectory" repo POLICY_BASE=main @ROOT@/scripts 'Tier: wizard'
	based "an override naming the judging file, read at the base" repo "POLICY_BASE=main VOCAB_CONFIG=@ROOT@/scripts/vocab.config.sh" @ROOT@ 'Tier: wizard'
	based "an override outside the repository, read as given" repo "POLICY_BASE=main VOCAB_CONFIG=$P/outside.config.sh" @ROOT@ 'Tier: wizard'
	based "a policy missing at the base fails closed" repo POLICY_BASE=nopolicy @ROOT@ 'Tier: implementer'
	based "fields fails closed the same way" repo POLICY_BASE=nopolicy @ROOT@ fields
	based "a base that names no commit fails closed" repo POLICY_BASE=no-such-ref @ROOT@ 'Tier: implementer'
	based "a checker standing in another repository reads its own" repo "POLICY_BASE=$OTHER_HEAD" "$OTHER" 'Tier: wizard'
	based "an extracted checker reads the policy beside it" loose POLICY_BASE=main "$SCRATCH/repo-ref" 'Tier: implementer'
	based "…and holds a line to it" loose POLICY_BASE=main "$SCRATCH/repo-ref" 'Tier: wizard'
	based "an extracted checker with no policy beside it fails closed" bare POLICY_BASE=main "$SCRATCH/repo-ref" 'Tier: implementer'
	based "no policy anywhere and no base: the shipped words" bare "" "$OTHER" 'Severity: high'
	based "…and a foreign word is not among them" bare "" "$OTHER" 'Severity: foreign'
}

# --- R3 ------------------------------------------------------------------------
banner "R3 the-programs-vocab-prints-the-sh-tools-lines-and-statuses"
PAIR_A=ref_vocab PAIR_AN="the sh tool" PAIR_B=prog_vocab PAIR_BN="the program"
vocab_cases
[ "$REPLAYED" -ge 90 ] && pass "$REPLAYED vocab cases replayed" || fail "only $REPLAYED vocab cases replayed"

banner "R3 the-forward-gives-what-the-program-gives"
PAIR_A=prog_vocab PAIR_AN="the program" PAIR_B=fwd_vocab PAIR_BN="the forward"
vocab_cases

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

banner "R2 the-tools-file-is-the-forward-and-its-sh-body-is-gone"
for t in $TOOLS; do
	if is_forward "$t"; then
		pass "scripts/$t.sh is the forward: one code line, the guarded exec"
	else
		fail "scripts/$t.sh is not the forward — its sh body is still there"
	fi
done
for t in $TOOLS; do
	(cd "$WORK" && env PATH="$NOPROG_PATH" HOME="$HOMEDIR" AGENTIC_SDLC_FEED=off sh "$ROOT/scripts/$t.sh" 'Tier: planner') \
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

banner "R2 the-inventory-lists-the-tool-rust-and-holds-the-tree"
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
# on PATH; it judges the program only once the file is the forward.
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

banner "R1 the-vocabulary-checkers-suites-pass-against-the-forward"
for s in vocab vocab-policy; do suite_against_forward "$s"; done

banner "R1 each-vocabulary-checker-callers-suite-passes-against-the-forward"
# The tools that run the checker: the stamp reader, the check-table reader,
# the acceptance guard, and the typed and prescreened returns.
for s in stamp check-table acceptance-guard typed-return prescreen-return; do
	suite_against_forward "$s"
done

t_done
