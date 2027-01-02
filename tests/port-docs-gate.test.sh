#!/bin/sh
# tests/port-docs-gate.test.sh — wave 5's docs gate and the requirement
# library it reads through, moved into the program (PRD-18, T-130; port/R1,
# port/R2, port/R3).
#
# WHAT IT HOLDS.
#
# - THE REDUCED FORM RUNS IN THE PROGRAM (port/R3). With no node, `agentic-sdlc
#   check` finds what the sh gate's reduced form found: the same findings in
#   the same order on the same streams, the same exit status, the gate config
#   read at POLICY_BASE included. THE REFERENCE is `scripts/check.sh` and
#   `scripts/requirement.lib.sh` at REF_COMMIT (main, before T-130), taken out
#   of git's history into a scratch directory.
#
# - THE FULL FORM STILL RUNS THE NODE HARNESS (port/R3). With node, the program
#   runs the project's own scripts/docs-conformance/index.mjs, relays what it
#   prints and takes its verdict. The harness here is a STAND-IN the fixture
#   commits, answering as the case says, so the cases judge the wrapper and not
#   one day's validators; the real harness is judged by the suites below.
#
# - THE REQUIREMENT LIBRARY'S FUNCTIONS READ AS THEY DID (port/R3): sourced, on
#   a file, on several, on standard input.
#
# - EACH FILE IS THE FORWARD (port/R2), and with no program says the install
#   line and does nothing else. The inventory lists both `rust`; the fragment
#   names both.
#
# - THE SUITES THAT DRIVE THEM PASS, UNCHANGED (port/R1), with node and without.
#
# CHOICES approving this suite settles:
#
#   1. The full form keeps running the Node harness; only the gate's own
#      checks move.
#   2. `scripts/requirement.lib.sh` stays, as a function forward with its
#      patterns as sh data (docs/specs/port.md, rulings 1 to 3), where T-130
#      first had it removed: tests/lib.sh and the harness's fixture tests read
#      it, and port/R1 changes no suite. A function may hand the program
#      options before the caller's arguments: tests/requirement-grammar.test.sh
#      moves the id bounds in the file and expects `req_prd_ids` to follow.
#   3. `scripts/check.sh` may keep ONE line above the forward line, the
#      reduced form's `path_roots='…'`, which tests/gate-path-roots.test.sh
#      reads there. No other.
#   4. What is not held: see `normal` below.
#
# HERMETIC. One throwaway repository under the scratch directory, one side's
# two files copied in at a time; an environment built from nothing; the release
# feed off; every agent CLI a stand-in that records the call. The program is
# built here, once, by tests/lib.sh's t_build_program: no cargo, or a failed
# build, FAILS every case naming why — never a skip. REF_COMMIT must be
# reachable: a shallow clone fails the reference banner, naming why.
#
# One banner per acceptance test, each named on T-130's `Accept-test:` lines.
#
# Kit-only: bootstrap.sh's KIT_ONLY list deletes it, like every suite.
#
# Usage: sh tests/port-docs-gate.test.sh

set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
. "$ROOT/tests/lib.sh"
cd "$ROOT" || exit 2
t_init
SCRATCH=$(cd "$SCRATCH" && pwd -P)

REF_COMMIT=d617e34b16d22d947ae666b318bed50f6b6aacf4
GATE=scripts/check.sh
LIB=scripts/requirement.lib.sh
LIB_FNS="req_spec_lines req_spec_ids req_prd_ids req_covers_ids fence_strip"
LIB_VARS="REQ_AREA_ERE REQ_FENCE_ERE REQ_FENCE_CLOSE_ERE REQ_LINE_ERE REQ_CITED_NAME_ERE REQ_CITED_TOKEN_ERE REQ_ID_AREA_MAX REQ_ID_NUM_MAX REQ_PRD_ID_ERE REQ_PRD_LINE_ERE REQ_BOUNDED_ID_ERE"
BASE_PATH=$PATH

# --- the program and node ---------------------------------------------------------
banner "Build the agentic-sdlc program from this tree"
if BIN=$(t_build_program "$ROOT" "$SCRATCH/build.log"); then
	pass "built $BIN"
else
	fail "$BIN"
	BIN=/nonexistent/agentic-sdlc
fi
if NODE=$(node -p process.execPath 2>/dev/null) && [ -x "$NODE" ]; then
	pass "node runs: $NODE"
else
	fail "node does not run, and the full form needs it"
	NODE=/nonexistent/node
fi

# path_hiding <name> <path> — <path> with <name> in no directory: one that
# holds it is replaced by a directory of links to everything else it holds, so
# a tool that lives beside it is not lost with it.
path_hiding() {
	_ph_out=
	_ph_ifs=$IFS
	IFS=:
	for _ph_d in $2; do
		[ -n "$_ph_d" ] || continue
		if [ -e "$_ph_d/$1" ] || [ -L "$_ph_d/$1" ]; then
			_ph_s="$SCRATCH/hide-$1$_ph_d"
			if [ ! -d "$_ph_s" ]; then
				mkdir -p "$_ph_s"
				ln -s "$_ph_d"/* "$_ph_s/" 2>/dev/null
				rm -f "${_ph_s:?}/${1:?}"
			fi
			_ph_d=$_ph_s
		fi
		_ph_out="${_ph_out:+$_ph_out:}$_ph_d"
	done
	IFS=$_ph_ifs
	printf '%s\n' "$_ph_out"
}

AGENT_CALLS="$SCRATCH/agent-calls"
STUBS="$SCRATCH/stubs"
mkdir -p "$STUBS" "$SCRATCH/progbin" "$SCRATCH/nodebin"
for a in claude codex gemini opencode cursor-agent aider; do
	printf '#!/bin/sh\necho "%s $*" >>"%s"\nexit 99\n' "$a" "$AGENT_CALLS" >"$STUBS/$a"
	chmod +x "$STUBS/$a"
done
ln -s "$BIN" "$SCRATCH/progbin/agentic-sdlc"
ln -s "$NODE" "$SCRATCH/nodebin/node"
NOPROG_BASE=$(path_hiding agentic-sdlc "$BASE_PATH")
NOPROG_PATH="$STUBS:$SCRATCH/nodebin:$NOPROG_BASE"
WITHPROG_PATH="$SCRATCH/progbin:$NOPROG_PATH"
NONODE_PATH="$SCRATCH/progbin:$STUBS:$(path_hiding node "$NOPROG_BASE")"
# A nested suite keeps this machine's own PATH, the built program first.
SUITE_PATH="$SCRATCH/progbin:$STUBS:$BASE_PATH"
SUITE_NONODE_PATH="$SCRATCH/progbin:$STUBS:$(path_hiding node "$BASE_PATH")"
env PATH="$NONODE_PATH" sh -c '! command -v node >/dev/null 2>&1 && command -v git >/dev/null 2>&1' &&
	pass "the PATH without node holds no node, and still holds git" ||
	fail "the PATH without node is not what it says"

# --- the reference ------------------------------------------------------------------
banner "Extract the sh gate and its library as they were before the port"
REF="$SCRATCH/ref"
mkdir -p "$REF"
if git -C "$ROOT" cat-file -e "$REF_COMMIT^{commit}" 2>/dev/null &&
	git -C "$ROOT" archive "$REF_COMMIT" "$GATE" "$LIB" | tar -x -C "$REF"; then
	pass "$GATE and $LIB at $REF_COMMIT"
else
	fail "REF_COMMIT $REF_COMMIT is not in this clone — fetch the full history (fetch-depth: 0)"
fi
for f in "$GATE" "$LIB"; do
	[ -f "$REF/$f" ] && ! grep -q 'agentic-sdlc' "$REF/$f" &&
		pass "the reference $f is an sh body" || fail "no sh body for $f at REF_COMMIT"
done

# ================================================================================
# What a forward is
# ================================================================================
install_line() { printf "x %s: the agentic-sdlc program is not installed — install it with the kit's install.sh (UPDATING.md)" "$1"; }
guard_of() { printf 'command -v agentic-sdlc >/dev/null 2>&1 || { echo "%s" >&2; %s 127; };' "$(install_line "$1")" "$2"; }
code_of() { sed '1d' "$1" | grep -v '^[[:space:]]*#' | grep -v '^[[:space:]]*$'; }

# gate_is_forward — the gate's file is its shebang, comments, blanks, at most
# the path roots' literal line (choice 3), and ruling 5's one line.
gate_is_forward() {
	[ "$(head -1 "$ROOT/$GATE")" = '#!/bin/sh' ] || return 1
	[ "$(code_of "$ROOT/$GATE" | sed "1{/^path_roots='[^']*'\$/d;}")" = "$(guard_of check exit) AGENTIC_SDLC_SCRIPT=\$0 exec agentic-sdlc check \"\$@\"" ]
}

# library_is_forward — each function the library defined is one line: ruling
# 2's guard, then one call of the program for that function, which may pass
# options before the caller's arguments (choice 2). Every other code line is a
# one-line assignment; the inventory's checker holds that it runs nothing.
library_is_forward() {
	for _lf in $LIB_FNS; do
		_lf_l=$(grep "^$_lf() {" "$ROOT/$LIB")
		_lf_m=${_lf_l#"$_lf() { $(guard_of requirement.lib return) agentic-sdlc requirement-lib $_lf"}
		[ "$_lf_m" != "$_lf_l" ] || return 1
		case $_lf_m in *' "$@"; }') _lf_m=${_lf_m%' "$@"; }'} ;; *) return 1 ;; esac
		case $_lf_m in *[\;\|\&\<\>\`\(]*) return 1 ;; esac
	done
	! code_of "$ROOT/$LIB" | grep -vE '^[A-Za-z_][A-Za-z0-9_]*=' | grep -vqE "^($(printf '%s' "$LIB_FNS" | tr ' ' '|'))\(\) \{ "
}

# ================================================================================
# The fixture: one small project the gate is green on
# ================================================================================
R="$SCRATCH/repo"
BOX="$SCRATCH/box"
CFG=scripts/docs-conformance/config.mjs
mkdir -p "$R"
git -C "$R" init -q -b main
git -C "$R" config user.name "Port Fixture"
git -C "$R" config user.email "fixture@example.invalid"
git -C "$R" config commit.gpgsign false
git -C "$R" config core.hooksPath .git/no-such-hooks
# The side's two files, and the sh parts both sides share, are no part of what
# the gate reads.
printf '/%s\n/%s\n/scripts/policy.sh\n/scripts/manifest.lib.sh\n' "$GATE" "$LIB" >>"$R/.git/info/exclude"
# w <path> <printf format> — write one of the fixture's files.
w() {
	mkdir -p "$(dirname "$1")"
	# shellcheck disable=SC2059  # the text is this suite's own
	printf -- "$2" >"$1"
}
# add <path> <printf format> — append to one.
add() {
	# shellcheck disable=SC2059
	printf -- "$2" >>"$1"
}
# edit <path> <sed script>
edit() { sed "$2" "$1" >"$1.edited" && mv "$1.edited" "$1"; }
Q='`'
F='```'
MARK=$(t_mark PROJECT_NAME)
AD=ADR # the fixture's own records, never the kit's
VENDOR=opus # an identifier is this word and a number; this file spells none whole
(
	cd "$R" || exit 1
	w AGENTS.md "# Manual\n\nRun ${Q}sh scripts/run.sh${Q}, read ${Q}docs/guide.md${Q} and ${Q}docs/specs/${Q}.\n"
	w constitution/local-rules.md "# Rules\n\nSee ${Q}docs/guide.md${Q}.\n"
	w constitution/shared-invariants.md "# Shared\n\nAn example, ${Q}docs/no-such.md${Q}, is never checked here.\n"
	w VERSION '# The manifest.\nshared-layer: 1.2.3\n\nfiles:\n  AGENTS.md\n  constitution/shared-invariants.md\n'
	w scripts/run.sh 'echo run\n'
	w docs/guide.md '# Guide\n'
	w .gitignore 'ignored/\n'
	w docs/specs/ledger.md '# Ledger\n\nR1. The ledger SHALL balance.\nR2. The ledger SHALL keep both entries.\n'
	w tests/ledger.test.sh '# ledger/R1 and ledger/R2\n'
	w docs/adr/0001-old.md "# ${AD}-0001\n\n- **Supersedes / amends**: none\n- **Superseded by**: ${AD}-0002, whole\n"
	w docs/adr/0002-new.md "# ${AD}-0002\n\n- **Supersedes / amends**: supersedes ${AD}-0001, whole; amends ${AD}-0003\n- **Superseded by**: none\n"
	w docs/adr/0003-kept.md "# ${AD}-0003\n\n- **Supersedes / amends**: none\n- **Superseded by**: none\n"
	w adapters/one/agents/scout.md '---\nname: scout\ntools: Read, Grep\n---\nReads.\n'
	w .agents/skills/alpha/SKILL.md "---\nname: alpha\nallowed-tools: Read, Grep, Bash\n---\nSpawn the ${Q}scout${Q} agent type.\n"
	mkdir -p scripts/docs-conformance
	# The policy, in the shape the kit's own config.mjs keeps it: the reduced
	# form reads each block by text.
	cat >"$CFG" <<'END'
export const claudeMdRefs = {
  skillsDir: ".agents/skills",
};

const livingSpec = {
  specsDir: "docs/specs",
  testGlobs: [
    "tests/*",
    "*.spec.*",
  ],
};

const skillCeilings = {
  ".agents/skills/alpha/SKILL.md": 200,
  ".agents/skills/absent/SKILL.md": 10,
};

const skillDated = {
  patterns: [
    "[0-9]{4}-[0-9]{2}-[0-9]{2}",
    "[Aa]mended,? #[0-9]+",
  ],
  knownExceptions: [
    "alpha|2001-01-01",
  ],
};

const skillTools = {
  agentTypeDirs: [
    "adapters/*/agents",
    ".claude/agents",
  ],
  missingAllowedTools: "violation",
};

const supersession = {
  recordsDir: "docs/adr",
  knownExceptions: [
    "0003-kept|0004-excused",
  ],
};

export default { claudeMdRefs, livingSpec, skillCeilings, skillDated, skillTools, supersession };
END
	# The stand-in harness: it answers from the file harness-answer.json at the
	# root it was pointed at — green and silent with none — and names the base
	# it was told to read.
	cat >scripts/docs-conformance/index.mjs <<'END'
import { existsSync, readFileSync, writeSync } from "node:fs";
import { join } from "node:path";
const file = join(process.argv[2] ?? process.cwd(), "harness-answer.json");
const answer = existsSync(file) ? JSON.parse(readFileSync(file, "utf8")) : { out: "OK  docs conformance: all checks passed\n" };
const say = (fd, text) => text && writeSync(fd, text.replaceAll("BASE", process.env.POLICY_BASE ?? "no base"));
say(2, answer.err);
say(1, answer.out);
process.exit(answer.status ?? 0);
END
	git add -A && git commit -q -m "chore: a project the gate is green on"
	git checkout -q -b base-no-config && git rm -q "$CFG" && git commit -q -m "chore: no gate config"
	git checkout -q main
	git checkout -q -b base-strict && edit "$CFG" '/"tests\/\*",/d' && git commit -qam "chore: no suite cites"
	git checkout -q main
)

# hermetic <cmd…> — the command with the case's environment and nothing else.
hermetic() {
	# shellcheck disable=SC2086
	env -i PATH="$C_PATH" HOME="$BOX/home" TMPDIR="$BOX/tmp" LC_ALL=C AGENTIC_SDLC_FEED=off \
		GIT_CEILING_DIRECTORIES="$SCRATCH" GIT_CONFIG_NOSYSTEM=1 $C_ENV "$@"
}

# normal — the two things the comparison does NOT hold, and no more:
#   - the reduced form's NOTICE past its first line: its list names the day's
#     validators, and tests/self-host.test.sh holds it to them;
#   - the clause of a hint saying the gate's sh body sources a file, which
#     stops being true.
# A hint is otherwise held, word for word.
normal() {
	sed 's/; scripts\/check\.sh sources it\././' |
		awk '/^NOTICE  docs gate running WITHOUT node/ { print; skip = 1; next } skip { if ($0 == "") skip = 0; next } { print }'
}

# run_gate <ref|prog|fwd> <prefix> <state function> — the fixture as committed,
# the side's two files in, the state's edits made, then the gate once: its
# stdout, stderr and status, and whatever it left in the tree or in TMPDIR,
# in <prefix>.got.
run_gate() {
	git -C "$R" checkout -q -f main && git -C "$R" clean -qfdx
	rm -rf "${BOX:?}"
	mkdir -p "$BOX/home" "$BOX/tmp"
	cp "$ROOT/scripts/policy.sh" "$ROOT/scripts/manifest.lib.sh" "$R/scripts/"
	case $1 in ref) _rg_s=$REF ;; *) _rg_s=$ROOT ;; esac
	cp "$_rg_s/$GATE" "$_rg_s/$LIB" "$R/scripts/"
	CWD=$R
	cd "$R" || return 1
	$3
	_rg_was=$(git -C "$R" status --porcelain -uall)
	cd "$CWD" || return 1
	case $1 in
	prog) hermetic AGENTIC_SDLC_SCRIPT="$R/$GATE" "$BIN" check $C_ARGS ;;
	*) hermetic sh "$R/$GATE" $C_ARGS ;;
	esac >"$2.out" 2>"$2.err" <"$C_IN"
	_rg_st=$?
	cd "$ROOT" || exit 2
	{
		echo "status $_rg_st"
		sed 's/^/out: /' "$2.out"
		normal <"$2.err" | sed 's/^/err: /'
		[ "$_rg_was" = "$(git -C "$R" status --porcelain -uall)" ] || echo "left: the working tree changed"
		find "$BOX/tmp" -mindepth 1 | sed "s#^$BOX#left: #"
	} >"$2.got"
}

# c <label> <want> <state> [<env or @word>…] — one case, in the phase PHASE
# names: `prog` compares the program with the sh gate, `fwd` the forward with
# the program. <want> is the sh gate's status, then the rules it must report
# (sorted, comma-joined; `-` for none): the proof that the fixture reaches what
# the case is for. @nonode takes node off PATH; @args and @stdin pass some.
CASE_N=0
c() {
	_c_l=$1 _c_want=$2 _c_state=$3
	shift 3
	C_ENV= C_PATH=$WITHPROG_PATH C_ARGS= C_IN=/dev/null
	for _c_w; do
		case $_c_w in
		@nonode) C_PATH=$NONODE_PATH ;;
		@args) C_ARGS="--flag two" ;;
		@stdin) C_IN="$ROOT/VERSION" ;;
		*) C_ENV="$C_ENV $_c_w" ;;
		esac
	done
	CASE_N=$((CASE_N + 1))
	_c_p="$SCRATCH/case-$GROUP-$CASE_N"
	[ -f "$_c_p.prog.got" ] || run_gate prog "$_c_p.prog" "$_c_state"
	if [ "$PHASE" = fwd ]; then
		_c_a=prog _c_an="the program" _c_b=fwd _c_bn="the forward"
		run_gate fwd "$_c_p.fwd" "$_c_state"
	else
		_c_a=ref _c_an="the sh gate" _c_b=prog _c_bn="the program"
		run_gate ref "$_c_p.ref" "$_c_state"
		_c_is="$(sed -n '1s/^status //p' "$_c_p.ref.got") $(sed -n 's/^err:   \[\([a-z-]*\)\] .*/\1/p' "$_c_p.ref.got" | sort -u | paste -sd, - | sed 's/^$/-/')"
		[ "$_c_is" = "$_c_want" ] || {
			fail "$_c_l: the FIXTURE is broken — the sh gate gave '$_c_is', wanted '$_c_want'"
			return 0
		}
	fi
	if cmp -s "$_c_p.$_c_a.got" "$_c_p.$_c_b.got"; then
		pass "$_c_l ($(head -1 "$_c_p.$_c_a.got"))"
	else
		fail "$_c_l: $_c_an and $_c_bn differ"
		diff "$_c_p.$_c_a.got" "$_c_p.$_c_b.got" | head -8 | cut -c1-240 | sed 's/^/        | /'
	fi
}

# ================================================================================
# The states: one edit each, made in the fixture
# ================================================================================
ALPHA=.agents/skills/alpha/SKILL.md
SCOUT=adapters/one/agents/scout.md
s_green() { :; }
s_sub() { CWD=$R/docs; }
s_mark() { add docs/guide.md "one $MARK\ntwo\nthree $MARK\n"; }
s_mark_untracked() {
	w docs/new.md "$MARK\n"
	w 'docs/with space.md' "$MARK\n"
	w ignored/x.md "$MARK\n"
	w docs/form.md.template "$MARK\n"
}
s_no_version() { rm VERSION; }
s_no_pin() { edit VERSION '/^shared-layer:/d'; }
s_shared_gone() { add VERSION '  docs/gone.md\n  docs/also-gone.md\n'; }
s_no_manual() { rm AGENTS.md; edit VERSION '/AGENTS/d'; }
s_type_model() { w "$SCOUT" "---\nname: scout\n Model : any\ntools: Read\n---\nRuns $VENDOR-9 well.\nmodel: prose\n"; }
s_path() {
	add AGENTS.md "See ${Q}scripts/ghost.sh${Q}, ${Q}docs/gone/${Q} and ${Q}sh tests/none.sh --now${Q}.\n"
	add constitution/local-rules.md "And ${Q}docs/lost.md${Q}.\n"
}
s_path_silent() { add AGENTS.md "No root: ${Q}lib/x.sh${Q}. A pattern: ${Q}docs/*.txt${Q}. Punctuated: ${Q}docs/guide.md).${Q}\n"; }
s_path_fenced() { add AGENTS.md "\n~~~md\n${F}sh\n${Q}scripts/quoted.sh${Q}\n${F}\n~~~\n\nAfter it: ${Q}scripts/ghost.sh${Q}.\n"; }
s_spec() {
	add docs/specs/ledger.md '\nR3. Untested.\n\n~~~\nR4. An example.\n~~~\n R5. Indented.\nR6.glued\nR3. Again.\n'
	w docs/specs/stock.md 'R0. Zero.\r\nR1.\tTab.\r\n'
}
s_spec_cites() {
	w docs/specs/stock.md 'R1. a\nR2. b\nR3. c\nR4. d\nR5. e\n'
	w tests/stock.sh '# xstock/R1 sub/stock/R1 stock/R2a stock/R2.5 (stock/R3) stock/R4-stock/R2 stock/R5.\n'
	w notes/stock.txt 'stock/R1\n'
	w scripts/docs-conformance/stock.spec.mjs '// stock/R2\n'
}
s_spec_area() { w docs/specs/Big_Ledger.md 'R1. Named by no area.\n'; w docs/specs/README.md 'No requirement here.\n'; }
s_no_specs() { git rm -rq docs/specs; edit AGENTS.md 's#docs/specs/#docs/#'; }
pad_alpha() { head -c "$1" /dev/zero | tr '\0' x >>"$ALPHA"; }
s_ceiling() { pad_alpha 300; }
s_ceiling_at() { pad_alpha $((200 - $(wc -c <"$ALPHA"))); }
s_dated() { add "$ALPHA" "2001-01-01, 2002-02-02, Amended #7.\n2002-02-02\n${F}\n2003-03-03\n${F}\n"; }
s_dated_homes() {
	for d in .agents/skills/beta .claude/skills/beta .claude/skills/alpha .claude/skills/gamma; do
		w "$d/SKILL.md" "---\nname: x\nallowed-tools: Read\n---\nOn 2004-04-04, in $d.\n"
	done
}
s_superseded() { edit docs/adr/0001-old.md "s/${AD}-0002, whole/none/"; }
s_superseded_more() {
	w docs/adr/0004-excused.md "- **Supersedes / amends**: SUPERSEDES ${AD}-0003 and ${AD}-0004; supersedes ${AD}-0099; supersedesnot ${AD}-0002\n- **Superseded by**: none\n"
	w docs/adr/0005-late.md "- **Supersedes / amends**: amends ${AD}-0001; supersedes ${AD}-0003\n- **Superseded by**: none\n"
}
s_type_untooled() { edit "$SCOUT" '/^tools:/d'; }
s_skill_untooled() { edit "$ALPHA" '/^allowed-tools:/d'; }
s_skill_advisory() { s_skill_untooled; edit "$CFG" 's/"violation"/"warning"/'; }
s_advisory_and_red() { s_skill_advisory; s_path; }
s_widens() {
	edit "$ALPHA" 's/^allowed-tools:.*/allowed-tools: Read, Bash(git diff:*)/'
	w adapters/one/agents/hand.md '---\ntools:\n  - Read\n  - Grep\n  - Bash\n---\n'
	add "$ALPHA" "And the ${Q}hand${Q}\nagent type.\n"
}
s_scoped() {
	edit "$ALPHA" 's/^allowed-tools:.*/allowed-tools: [Read, "Grep", Bash(git diff:*)]/'
	edit "$SCOUT" 's/^tools:.*/tools: Read, Bash(git diff:*)/'
}
s_no_config() { rm "$CFG"; }
s_no_config_no_spec() { rm "$CFG"; s_no_specs; }
s_everything() { s_mark; s_shared_gone; s_type_model; s_path; s_spec; s_dated; s_superseded; s_widens; pad_alpha 99; }
s_outside() {
	mkdir -p "$BOX/tree"
	cp -R AGENTS.md VERSION constitution scripts docs tests "$BOX/tree/"
	CWD=$BOX/tree
	w "$BOX/tree/docs/new.md" "$MARK\n"
}
s_exempts_itself() {
	edit "$CFG" 's#"[*][.]spec[.][*]",#"notes/*",#'
	w docs/specs/stock.md 'R1. a\n'
	w notes/stock.txt 'stock/R1\n'
}
# The full form's states: what the harness answers.
answer() { printf '{"status":%s,"out":"%s","err":"%s"}\n' "$1" "$2" "$3" >harness-answer.json; }
h_advises() { answer 0 'OK  docs conformance: all checks passed\n' 'WARN  docs conformance: advisories (gate stays green)\n\n  [a-rule] ! AGENTS.md [x] — look\n      -> here\n\n'; }
h_chatty() { answer 0 'OK  docs conformance: all checks passed\nsomething else\n' ''; }
h_red() { answer 1 '' 'FAIL  docs conformance: violations found\n\n  [a-rule] (1)\n    x AGENTS.md [x] — broken\n'; }
h_red_sub() { h_red; CWD=$R/docs; }
h_red_and_mark() { h_red; s_mark; }
h_mark_only() { h_advises; s_mark; }
h_dies() { answer 7 'half an answer\n' ''; }
h_silent() { answer 3 '' ''; }
h_reduced_only() { s_path; s_spec; s_widens; }
h_base() { answer 1 '' 'the harness judged by BASE\n'; }
h_no_harness() { rm scripts/docs-conformance/index.mjs; s_path; }

reduced_cases() {
	GROUP=reduced CASE_N=0
	set -- DOCS_CHECK_NO_NODE=1
	c "a project with nothing wrong" "0 -" s_green "$@"
	c "node is on no PATH directory" "0 -" s_green @nonode
	c "the project carries no harness" "1 path-missing" h_no_harness
	c "from a subdirectory" "0 -" s_sub "$@"
	c "arguments and standard input are ignored" "0 -" s_green "$@" @args @stdin
	c "a mark left unstamped, on two lines" "1 placeholder-unstamped" s_mark "$@"
	c "a mark in an untracked file counts; in an ignored one or a template it does not" "1 placeholder-unstamped" s_mark_untracked "$@"
	c "no VERSION" "1 shared-layer-missing" s_no_version "$@"
	c "a VERSION that pins no version" "1 shared-layer-missing" s_no_pin "$@"
	c "two shared files gone" "1 shared-layer-missing" s_shared_gone "$@"
	c "no root manual" "1 root-manual-missing" s_no_manual "$@"
	c "an agent type with a model line and an identifier" "1 agent-type-model" s_type_model "$@"
	c "paths that do not exist, in the manual and an article" "1 path-missing" s_path "$@"
	c "spans that are no checkable path" "0 -" s_path_silent "$@"
	c "a fence of the other kind hides a span, and ends" "1 path-missing" s_path_fenced "$@"
	c "requirements no test names" "1 living-spec-untested" s_spec "$@"
	c "what cites a requirement, and what does not" "1 living-spec-untested" s_spec_cites "$@"
	c "a spec file whose name is no area" "1 living-spec-area-invalid" s_spec_area "$@"
	c "no specs directory" "0 -" s_no_specs "$@"
	c "a skill over its ceiling" "1 skill-over-ceiling" s_ceiling "$@"
	c "a skill at its ceiling" "0 -" s_ceiling_at "$@"
	c "dated evidence: each token once, not the excused one, not in a fence" "1 skill-dated-evidence" s_dated "$@"
	c "every skill home is read, the first one winning" "1 skill-dated-evidence" s_dated_homes "$@"
	c "a one-sided supersession" "1 supersession-one-sided" s_superseded "$@"
	c "supersession: the excused, the missing, itself, and one more" "1 supersession-one-sided" s_superseded_more "$@"
	c "an agent type with no tools line" "1 agent-type-tools-missing" s_type_untooled "$@"
	c "a skill with no allowed-tools, a violation" "1 skill-allowed-tools-missing" s_skill_untooled "$@"
	c "a skill with no allowed-tools, an advisory: green, and said" "0 skill-tools" s_skill_advisory "$@"
	c "an advisory beside a violation" "1 path-missing,skill-tools" s_advisory_and_red "$@"
	c "a spawn that widens the skill's tools" "1 spawn-widens-tools" s_widens "$@"
	c "scoped and quoted tools, covered" "0 -" s_scoped "$@"
	c "no gate config: a requirement still fails" "1 living-spec-untested" s_no_config "$@"
	c "no gate config and no requirement" "0 -" s_no_config_no_spec "$@"
	c "every kind at once, in the gate's order" \
		"1 agent-type-model,living-spec-untested,path-missing,placeholder-unstamped,shared-layer-missing,skill-dated-evidence,skill-over-ceiling,spawn-widens-tools,supersession-one-sided" s_everything "$@"
	c "outside any git repository" "1 placeholder-unstamped" s_outside "$@"
}
base_cases() {
	GROUP=base CASE_N=0
	set -- DOCS_CHECK_NO_NODE=1
	c "a branch that exempts its own violation passes on its own config" "0 -" s_exempts_itself "$@"
	c "…and fails on the base's" "1 living-spec-untested" s_exempts_itself "$@" POLICY_BASE=main
	c "a base stricter than the branch" "1 living-spec-untested" s_green "$@" POLICY_BASE=base-strict
	c "a branch with no config, judged by the base's" "0 -" s_no_config "$@" POLICY_BASE=main
	c "a base with no gate config fails closed" "1 -" s_path "$@" POLICY_BASE=base-no-config
	c "a base that names no commit fails closed" "1 -" s_path "$@" POLICY_BASE=no-such-ref
	c "…and with node, before the harness runs" "1 -" h_red POLICY_BASE=no-such-ref
}
full_cases() {
	GROUP=full CASE_N=0
	c "a green harness, its own OK line not repeated" "0 -" s_green
	c "a green harness's advisories are relayed" "0 a-rule" h_advises
	c "a green harness's other words are not" "0 -" h_chatty
	c "a red harness is a red gate" "1 a-rule" h_red
	c "a red harness beside an unstamped mark" "1 a-rule,placeholder-unstamped" h_red_and_mark
	c "an advisory beside an unstamped mark" "1 placeholder-unstamped" h_mark_only
	c "a harness that dies is a red gate" "1 -" h_dies
	c "a harness that dies in silence is a red gate" "1 -" h_silent
	c "the reduced form's checks are the harness's to make" "0 -" h_reduced_only
	c "the harness is told the base" "1 -" h_base POLICY_BASE=main
	c "from a subdirectory the harness still judges the whole project" "1 a-rule" h_red_sub
	c "DOCS_CHECK_NO_NODE set to anything but 1 runs the harness" "1 a-rule" h_red DOCS_CHECK_NO_NODE=
}

# --- R3 ------------------------------------------------------------------------
PHASE=prog
banner "R3 the-programs-reduced-gate-finds-what-the-sh-gate-found-without-node"
reduced_cases
banner "R3 the-programs-reduced-gate-reads-its-config-at-the-base-and-fails-closed"
base_cases
banner "R3 the-programs-full-gate-runs-the-node-harness-and-relays-it"
full_cases

banner "R3 the-gates-forward-gives-what-the-program-gives"
if gate_is_forward; then
	PHASE=fwd
	reduced_cases
	base_cases
	full_cases
else
	fail "$GATE is not yet the forward, so its file runs the sh body, not the program"
fi

# --- the requirement library -----------------------------------------------------
D="$SCRATCH/docs"
mkdir -p "$D"
A32=abcdefghijklmnopqrstuvwxyzabcdef
{
	printf '# Ledger\nR1. one\nR2.\ttab\nR3.\r\nR4.\nR0. zero\nR1. again\n'
	printf ' R5. indented\nR6a. no\nR7.x glued\nledger/R8. qualified\nledger/R9.\ttab\nR10. \351 not UTF-8\n'
	printf '%s/R11. at the area bound\n%sg/R12. past it\n' "$A32" "$A32"
	printf 'R123456. at the number bound\nR1234567. past it\nLedger/R13. no area\n'
} >"$D/lines.md"
{
	printf 'shown\n  %ssh\nR1. hidden\n~~~\n%s%s R2\n%s%s  \nR3. shown\n' "$F" "$F" "$Q" "$F" "$Q"
	printf '\t~~~~ info\n~~~\nR4. hidden\n%s\n~~~~~\r\nR5. shown\nlast, no newline' "$F"
} >"$D/fences.md"
printf 'R1. before\n%s\nR2. hidden\n' "$F" >"$D/open.md"
: >"$D/empty.md"
# lib_run <ref|new> <prefix> <stdin> <fn> [<args>…] — the function, sourced and
# called as a caller does.
lib_run() {
	case $1 in ref) _lr_l="$REF/$LIB" ;; *) _lr_l="$ROOT/$LIB" ;; esac
	_lr_p=$2 _lr_i=$3
	shift 3
	C_ENV= C_PATH=$WITHPROG_PATH
	mkdir -p "$BOX/home" "$BOX/tmp"
	(cd "$D" && hermetic sh -c 'set -u; . "$1"; shift; "$@"' _ "$_lr_l" "$@") <"$_lr_i" >"$_lr_p.out" 2>"$_lr_p.err"
	echo "status $?" >>"$_lr_p.out"
}
# l <label> <stdin> <fn> [<args>…] — one call, both libraries.
LIB_N=0
l() {
	_l_l=$1 _l_i=$2
	shift 2
	LIB_N=$((LIB_N + 1))
	_l_p="$SCRATCH/lib-$LIB_N"
	lib_run ref "$_l_p.ref" "$_l_i" "$@"
	lib_run new "$_l_p.new" "$_l_i" "$@"
	if cmp -s "$_l_p.ref.out" "$_l_p.new.out" && cmp -s "$_l_p.ref.err" "$_l_p.new.err"; then
		pass "$_l_l ($(tail -1 "$_l_p.ref.out"))"
	else
		fail "$_l_l: the sh library and the forward differ"
		diff "$_l_p.ref.out" "$_l_p.new.out" | head -6 | cut -c1-200 | sed 's/^/        | /'
		sed 's/^/        | stderr: /' "$_l_p.new.err" | head -3
	fi
}

banner "R3 the-requirement-librarys-readers-read-what-the-sh-library-read"
if library_is_forward; then
	for fn in req_spec_lines req_spec_ids req_prd_ids fence_strip; do
		for f in lines fences open empty; do
			l "$fn on $f.md" /dev/null "$fn" "$f.md"
		done
		l "$fn on standard input" "$D/fences.md" "$fn"
		l "$fn on two files, an open fence running into the second" /dev/null "$fn" open.md lines.md
	done
else
	fail "$LIB is not yet the function forward, so its functions run the sh bodies, not the program"
fi

banner "R3 the-requirement-librarys-covers-reader-takes-and-refuses-what-it-did"
if library_is_forward; then
	for v in R1 'R1,R2' 'R1 , ledger/R2,  R3' 'none (prefactor)' 'none (open-issue)' 'none (release)' \
		'' none 'none (other)' R0 'R1,' ',R1' 'R1 R2' R1234567 'R1, none (release)' 'Ledger/R1' "$A32/R1" "${A32}g/R1"; do
		l "Covers: '$v'" /dev/null req_covers_ids "$v"
	done
else
	fail "$LIB is not yet the function forward, so its functions run the sh bodies, not the program"
fi

# --- R2 ------------------------------------------------------------------------
banner "R2 the-gates-file-is-the-forward-and-with-no-program-names-the-install"
gate_is_forward && pass "$GATE is the forward: one guarded line, no sh body" ||
	fail "$GATE is not the forward — its sh body is still there ($(code_of "$ROOT/$GATE" | wc -l | tr -d ' ') code lines)"
C_ENV= C_PATH=$NOPROG_PATH C_ARGS= C_IN=/dev/null
run_gate fwd "$SCRATCH/absent" h_red
{
	echo "status 127"
	echo "err: $(install_line check)"
} >"$SCRATCH/absent.want"
if cmp -s "$SCRATCH/absent.want" "$SCRATCH/absent.got"; then
	pass "with no program: the one install line, exit 127, no check run and nothing left"
else
	fail "with no program: want exit 127 and the one line '$(install_line check)', got:"
	head -6 "$SCRATCH/absent.got" | cut -c1-200 | sed 's/^/        | /'
fi

banner "R2 the-requirement-library-is-a-function-forward-that-keeps-its-patterns"
library_is_forward && pass "$LIB: each function is one line calling the program, every other line an assignment" ||
	fail "$LIB is not the function forward — its sh bodies are still there ($(code_of "$ROOT/$LIB" | wc -l | tr -d ' ') code lines)"
for fn in $LIB_FNS; do
	(cd "$D" && hermetic sh -c '. "$1" && "$2" "$3"; echo "returned $?"' _ "$ROOT/$LIB" "$fn" lines.md) </dev/null >"$SCRATCH/absent.out" 2>"$SCRATCH/absent.err"
	if [ "$(cat "$SCRATCH/absent.out")" = "returned 127" ] && [ "$(cat "$SCRATCH/absent.err")" = "$(install_line requirement.lib)" ]; then
		pass "$fn with no program: the one install line, return 127"
	else
		fail "$fn with no program: want return 127 and the one line '$(install_line requirement.lib)', got '$(tail -1 "$SCRATCH/absent.out")', '$(head -1 "$SCRATCH/absent.err")'"
	fi
done
# Sourcing it needs no program: every suite does, and the patterns are data.
# shellcheck disable=SC2016,SC2086
got=$(hermetic sh -c '. "$1"; shift; for v; do eval "x=\${$v-}"; [ -n "$x" ] || echo "$v is empty"; done' _ "$ROOT/$LIB" $LIB_VARS 2>&1)
[ -z "$got" ] && pass "sourced with no program it says nothing and sets every pattern" ||
	fail "sourced with no program: $(printf '%s' "$got" | head -3 | tr '\n' ' ')"

banner "R2 the-inventory-lists-both-rust-and-holds-the-tree"
for f in "$GATE" "$LIB"; do
	grep -qx "$f 5 rust" "$ROOT/scripts/port-inventory.kit.txt" && pass "the inventory lists $f wave 5 rust" ||
		fail "the inventory does not list $f as '5 rust': $(grep "^$f " "$ROOT/scripts/port-inventory.kit.txt")"
done
if out=$(sh "$ROOT/scripts/port-inventory.kit.sh" "$ROOT" 2>&1); then
	pass "the inventory holds the tree"
else
	fail "the inventory does not hold the tree:"
	printf '%s\n' "$out" | sed 's/^/        | /' | head -8
fi

# suite <PATH> <command…> — a suite as the tree has it, the program first on
# PATH and every agent CLI a stand-in.
suite() {
	_su_log="$SCRATCH/suite.log"
	_su_path=$1
	shift
	env -u POLICY_BASE -u DOCS_CHECK_NO_NODE PATH="$_su_path" AGENTIC_SDLC_FEED=off "$@" >"$_su_log" 2>&1 </dev/null
}
suite_why() {
	grep -E '^ *(FAIL|not ok)' "$_su_log" | head -8 | cut -c1-300 | sed 's/^/        | /'
	tail -3 "$_su_log" | cut -c1-300 | sed 's/^/        | /'
}

banner "R2 the-fragment-names-both-moved-files-and-self-host-is-green"
# The release ticket folds the fragment into VERSION's history note and deletes
# it, so a released tree is judged by that note.
FRAG="$ROOT/.unreleased/T-130.md"
suite "$SUITE_PATH" sh "$ROOT/tests/self-host.test.sh" && pass "tests/self-host.test.sh is green" || { fail "tests/self-host.test.sh is red:"; suite_why; }
if [ -f "$FRAG" ]; then
	for f in "$GATE" "$LIB"; do
		grep -qx "Moves: $f" "$FRAG" && pass "the fragment names $f on a Moves: line" || fail "the fragment has no 'Moves: $f' line"
		grep -q "unreleased: $f (" "$_su_log" && pass "the self-host suite reports $f unreleased:" || fail "the self-host suite does not report $f unreleased:"
	done
elif grep -q 'T-130' "$ROOT/VERSION"; then
	pass "the fragment is folded into the release: VERSION names T-130"
else
	fail ".unreleased/T-130.md is missing: the port moves two VERSION-listed files and lands unreleased (the kit's ADR-0053)"
fi

# --- R1 ------------------------------------------------------------------------
# against_forward <label> <PATH> <command…> — that suite passes, run only once
# it is the program it judges.
against_forward() {
	_af_l=$1
	shift
	if ! gate_is_forward || ! library_is_forward; then
		fail "$_af_l: $GATE and $LIB are not both the forward yet, so the suite judges the sh bodies, not the program"
	elif suite "$@"; then
		pass "$_af_l passes, unchanged, against the forward"
	else
		fail "$_af_l fails against the forward:"
		suite_why
	fi
}

banner "R1 the-docs-gates-own-suites-and-the-docs-demo-pass-with-node"
for s in requirement-grammar.test.sh gate-path-roots.test.sh docs-gate-base.test.sh docs-gate-advisory.test.sh docs-demo.sh; do
	against_forward "tests/$s" "$SUITE_PATH" sh "$ROOT/tests/$s"
done
against_forward "the docs harness's fixture tests" "$SUITE_PATH" node --test "$ROOT"/scripts/docs-conformance/test/*.test.mjs

banner "R1 the-docs-gates-own-suites-pass-with-no-node-on-path"
# The docs demo forces the reduced form in legs of its own, run above; with no
# node on PATH at all it fails on the sh gate too, since it asks for rules only
# the harness holds. The advisory suite runs the harness itself.
for s in requirement-grammar.test.sh gate-path-roots.test.sh docs-gate-base.test.sh; do
	against_forward "tests/$s, no node on PATH" "$SUITE_NONODE_PATH" sh "$ROOT/tests/$s"
done

banner "R1 each-other-suite-that-drives-the-gate-or-reads-the-library-passes"
# The manifest reader the gate asks, a stamped project end to end, the tools
# and the suite helpers that read through the library, and the inventory's two.
for s in manifest.test.sh kit-demo.sh coverage.test.sh check-table.test.sh stamp.test.sh spec-skills.test.sh \
	port-inventory.test.sh port-inventory-edges.test.sh; do
	against_forward "tests/$s" "$SUITE_PATH" sh "$ROOT/tests/$s"
done

banner "No agent CLI was called"
[ ! -e "$AGENT_CALLS" ] && pass "none" || fail "an agent CLI was called: $(head -1 "$AGENT_CALLS")"

t_done "port-docs-gate"
