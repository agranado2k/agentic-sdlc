#!/bin/sh
# The kit follows its own framework — and stamping still produces a clean project.
#
# Two claims, and they pull in opposite directions, which is the whole reason
# this suite exists:
#
#   A. THE KIT IS BOOTSTRAPPED. It has a root AGENTS.md written for its own
#      authoring context, the two shims beside it, the documentation set, and a
#      GREEN docs gate at its own root. A framework whose own repo cannot pass
#      the gate it ships is selling a rule it does not keep.
#
#   B. A CONSUMER STILL GETS A CLEAN PROJECT. Consumers create their repo FROM
#      this tree, so every kit-own file above is sitting in the tree bootstrap
#      runs against. Bootstrap must strip them before its idempotency check
#      would trip on them, and the stamped result must be exactly what it was
#      when the kit had none of them.
#
# (B) is asserted as byte-identity rather than as a spot-check: bootstrap runs
# twice, once against the kit tree as it really is and once against the same
# tree with the kit-own files removed by hand, and the two results must be
# identical file for file. A spot-check only finds the leaks somebody thought
# of; a diff finds the ones nobody did.
#
# Usage: sh tests/self-host.test.sh

set -u

KIT=$(cd "$(dirname "$0")/.." && pwd)
. "$KIT/tests/lib.sh"

t_init

PROJECT_NAME="Self Host Demo"
PROJECT_DESC="A throwaway project proving the kit strips its own files."

# The kit's own files — the ones bootstrap has to take out of a consumer's way.
# Kept here rather than derived from bootstrap.sh so the two lists can disagree
# and something notices.
KIT_OWN="AGENTS.md CLAUDE.md GEMINI.md docs/diary.md docs/domain-glossary.md docs/adr/INDEX.md docs/specs/process.md docs/specs/runtime.md docs/specs/spend.md .github/PULL_REQUEST_TEMPLATE.md docs/capability-tiers.md"

# t_kit_copy <dest> — "Use this template": the files git would hand over, no
# .git, no nested worktree and no ignored directory (t_kit_tree, #690), in a
# fresh repo of its own.
t_kit_copy() {
	t_kit_tree "$KIT" "$1"
	git -C "$1" init -q -b main
	git -C "$1" config user.name "Self Host"
	git -C "$1" config user.email "self-host@example.invalid"
	git -C "$1" config commit.gpgsign false
	git -C "$1" config core.hooksPath .git/no-such-hooks
}

# ---------------------------------------------------------------------------
banner "A. The kit is bootstrapped — its own manual layer exists"
# ---------------------------------------------------------------------------
for f in $KIT_OWN; do
	[ -f "$KIT/$f" ] && pass "$f exists in the kit" || fail "$f is missing from the kit"
done

# The ADR that records this decision. Numbered, so a glob rather than a name:
# renumbering it is a documentation choice, having none is a framework failure.
adr_count=0
for a in "$KIT"/docs/adr/0*.md; do
	[ -f "$a" ] && adr_count=$((adr_count + 1))
done
[ "$adr_count" -ge 1 ] &&
	pass "the kit records at least one decision of its own in docs/adr/" ||
	fail "docs/adr/ holds no numbered ADR — the kit decides nothing on the record"

# The shims are shims. Same shape bootstrap writes, held to the same rule the
# gate applies to a consumer's: one import line, at most one comment.
for shim in CLAUDE.md GEMINI.md; do
	[ -f "$KIT/$shim" ] || continue
	imports=$(grep -c '^@AGENTS\.md$' "$KIT/$shim")
	other=$(grep -v '^[[:space:]]*$' "$KIT/$shim" | grep -vc -e '^@AGENTS\.md$' -e '^<!--.*-->$')
	if [ "$imports" = 1 ] && [ "$other" = 0 ]; then
		pass "$shim is a pure shim (one @AGENTS.md import, no rules of its own)"
	else
		fail "$shim is not a pure shim — $imports import line(s), $other other line(s)"
	fi
done

# The manual's first hard rule puts feature work in `worktree/<slug>` and says
# that directory stays out of version control. The first half is prose a session
# either follows or does not; the SECOND half is a claim about git's behaviour,
# and nothing was holding it — with a live worktree present, `git add -A` in the
# root checkout staged it as an embedded repository, git's own warning being the
# only signal. A manual that claims something about the tool has to be checked
# against the tool.
# `-v` and the source check, not a bare `-q`: git answers "is this ignored"
# from the TRACKED .gitignore, from .git/info/exclude, and from the developer's
# global core.excludesFile alike, and only the first of those is the repository
# making the manual's claim true. A bare `-q` therefore goes green on a machine
# whose owner once excluded the path by hand, in a clone where the rule is
# missing entirely — the suite would be reporting the reviewer's setup back to
# them. Asking WHICH file answered is what pins it to the repo.
if git -C "$KIT" check-ignore -v worktree/ 2>/dev/null | grep -q '^\.gitignore:'; then
	pass "worktree/ is out of version control by the repo's own .gitignore, as hard rule 1 says it is"
else
	fail "worktree/ is NOT ignored by the tracked .gitignore — a live worktree would be staged as an embedded repository by git add -A"
fi

# The hooks path is per-clone config and cannot be committed, so the only thing
# a test can hold is that the manual TELLS a fresh clone to set it.
assert_file_has "$KIT/AGENTS.md" "git config core.hooksPath .githooks" \
	"per-clone setup — a clone that skips it pushes past both gates"

# ---------------------------------------------------------------------------
banner "B. The kit's own gate is GREEN at the kit root"
# ---------------------------------------------------------------------------
# This is the claim the whole ticket exists for. Run from the kit root, both
# engines: the harness (which alone sees shims, reachability and commands) and
# the POSIX fallback a consumer without node would get.
expect_exit 0 "check.sh passes at the kit root" -- sh "$KIT/scripts/check.sh"
expect_exit 0 "check.sh passes at the kit root without node" -- \
	env DOCS_CHECK_NO_NODE=1 sh "$KIT/scripts/check.sh"

# spend/R8: the kit's own policy holds its largest skills to a byte ceiling,
# in both engines. A project carrying the kit's gate, its harness and its
# config.mjs, with one skill the policy names grown one byte past its ceiling:
# the gate fails, naming the file, its size and the ceiling. Not a copy of the
# kit — its tree would carry every other rule's findings in with it.
CEIL="$SCRATCH/ceiling"
mkdir -p "$CEIL/scripts" "$CEIL/.agents/skills/review-pr"
cp -R "$KIT/scripts/docs-conformance" "$CEIL/scripts/"
cp "$KIT/scripts/check.sh" "$KIT/scripts/manifest.lib.sh" "$KIT/scripts/requirement.lib.sh" "$CEIL/scripts/"
printf '# Manual\n' >"$CEIL/AGENTS.md"
for shim in CLAUDE.md GEMINI.md; do cp "$KIT/$shim" "$CEIL/$shim"; done
printf 'shared-layer: 0.0.0\n' >"$CEIL/VERSION"
ceiling=$(sed -n 's|^[[:space:]]*"\.agents/skills/review-pr/SKILL\.md":[[:space:]]*\([0-9][0-9]*\),.*|\1|p' "$KIT/scripts/docs-conformance/config.mjs")
if [ -z "$ceiling" ]; then
	fail "spend/R8: the kit's config.mjs declares no ceiling for .agents/skills/review-pr/SKILL.md"
else
	head -c "$((ceiling + 1))" /dev/zero | tr '\0' x >"$CEIL/.agents/skills/review-pr/SKILL.md"
	ceil_check() {
		t_exec env GIT_CEILING_DIRECTORIES="$SCRATCH" "$@" sh -c 'cd "$1" && sh scripts/check.sh' sh "$CEIL"
		# Each engine lays the finding out its own way, so each part is
		# asked for on its own: the rule, the file, and size with ceiling.
		_cc_named=0
		for _cc_shape in "skill-over-ceiling] .agents/skills/review-pr/SKILL.md" ".agents/skills/review-pr/SKILL.md [skill-over-ceiling]"; do
			printf '%s\n' "$T_ERR" | grep -qF "$_cc_shape" && _cc_named=1
		done
		if [ "$T_STATUS" = 1 ] && [ "$_cc_named" = 1 ] &&
			printf '%s\n' "$T_ERR" | grep -qF "is $((ceiling + 1)) bytes, over its ceiling of $ceiling bytes"; then
			return 0
		fi
		printf '%s\n%s\n' "$T_OUT" "$T_ERR" | sed 's/^/        | /'
		return 1
	}
	ceil_check DOCS_CHECK_NO_NODE=1 &&
		pass "spend/R8: without node, a skill one byte past its ceiling fails the gate, naming file, size and ceiling" ||
		fail "spend/R8: without node, a skill past its ceiling did not fail the gate as named (exit $T_STATUS)"
	if command -v node >/dev/null 2>&1; then
		ceil_check DOCS_CHECK_NO_NODE= &&
			pass "spend/R8: with the docs harness, the same skill fails the gate, naming file, size and ceiling" ||
			fail "spend/R8: with the docs harness, a skill past its ceiling did not fail the gate as named (exit $T_STATUS)"
	else
		skip "spend/R8: node is not on PATH — the docs harness engine is not run here"
	fi
fi

# process/R30, process/R31, process/R32: declared tools, in both engines. A
# project carrying the kit's gate, its harness and its config.mjs — the first
# rule a violation, as it ships — and the Claude Code adapter's agent types. Each rule is
# driven RED by one edit, with the message PRD-04 gives, and green without it.
TOOLS="$SCRATCH/tools"
mkdir -p "$TOOLS/scripts" "$TOOLS/.agents/skills/review-pr" "$TOOLS/.claude/agents"
cp -R "$KIT/scripts/docs-conformance" "$TOOLS/scripts/"
cp "$KIT/scripts/check.sh" "$KIT/scripts/manifest.lib.sh" "$KIT/scripts/requirement.lib.sh" "$TOOLS/scripts/"
printf '# Manual\n' >"$TOOLS/AGENTS.md"
for shim in CLAUDE.md GEMINI.md; do cp "$KIT/$shim" "$TOOLS/$shim"; done
printf 'shared-layer: 0.0.0\n' >"$TOOLS/VERSION"
for t in reviewer implementer; do cp "$KIT/adapters/claude-code/agents/$t.md" "$TOOLS/.claude/agents/$t.md"; done
# tools_skill <spawn type> [<allowed-tools value>] — /review-pr, spawning its
# lenses as that type; an empty value leaves the key out.
tools_skill() {
	{
		echo '---'
		echo 'name: review-pr'
		echo 'description: reviews.'
		[ "${2-x}" = "" ] || echo "allowed-tools: ${2:-Read, Grep, Glob, Bash, Skill}"
		echo '---'
		echo ''
		printf 'Spawn each lens as the `%s` agent type.\n' "$1"
	} >"$TOOLS/.agents/skills/review-pr/SKILL.md"
}
# tools_check <status> <message or empty> <engine env…> — the gate's verdict on the tree.
tools_check() {
	_tc_status=$1 _tc_msg=$2
	shift 2
	t_exec env GIT_CEILING_DIRECTORIES="$SCRATCH" "$@" sh -c 'cd "$1" && sh scripts/check.sh' sh "$TOOLS"
	[ "$T_STATUS" = "$_tc_status" ] && { [ -z "$_tc_msg" ] || printf '%s\n' "$T_ERR" | grep -qF -- "$_tc_msg"; } && return 0
	printf '%s\n%s\n' "$T_OUT" "$T_ERR" | sed 's/^/        | /'
	return 1
}
tools_engines="DOCS_CHECK_NO_NODE=1"
command -v node >/dev/null 2>&1 && tools_engines="$tools_engines DOCS_CHECK_NO_NODE=" ||
	skip "process/R30-R32: node is not on PATH — the docs harness engine is not run here"
for tools_env in $tools_engines; do
	tools_engine="without node"
	[ "$tools_env" = "DOCS_CHECK_NO_NODE=" ] && tools_engine="with the docs harness"
	tools_skill reviewer
	tools_check 0 "" "$tools_env" &&
		pass "process/R30-R32 ($tools_engine): a skill declaring its tools, spawning a type within them, beside typed agents, passes" ||
		fail "process/R30-R32 ($tools_engine): the declared-tools tree did not pass (exit $T_STATUS)"
	tools_skill reviewer ""
	tools_check 1 "review-pr has no allowed-tools in its frontmatter" "$tools_env" &&
		pass "process/R30 ($tools_engine): a SKILL.md with no allowed-tools fails the gate" ||
		fail "process/R30 ($tools_engine): a SKILL.md with no allowed-tools did not fail as named (exit $T_STATUS)"
	tools_skill reviewer
	cp "$TOOLS/.claude/agents/reviewer.md" "$SCRATCH/reviewer.kept"
	sed '/^tools:/d' "$SCRATCH/reviewer.kept" >"$TOOLS/.claude/agents/reviewer.md"
	tools_check 1 "reviewer has no tools line, so it inherits every tool" "$tools_env" &&
		pass "process/R31 ($tools_engine): an agent type with no tools line fails the gate — UC2 2a" ||
		fail "process/R31 ($tools_engine): an agent type with no tools line did not fail as named (exit $T_STATUS)"
	cp "$SCRATCH/reviewer.kept" "$TOOLS/.claude/agents/reviewer.md"
	tools_skill implementer
	tools_check 1 "review-pr spawns implementer, whose tools (Edit, Write, Agent) are outside its allowed-tools" "$tools_env" &&
		pass "process/R32 ($tools_engine): a skill spawning a type with tools outside its own fails the gate — UC2" ||
		fail "process/R32 ($tools_engine): a widening spawn did not fail as named (exit $T_STATUS)"
	# A scoped entry covers only its own spelling, never the unscoped tool.
	tools_skill implementer "Read, Grep, Glob, Bash(git diff:*), Skill, Edit, Write, Agent"
	tools_check 1 "review-pr spawns implementer, whose tools (Bash) are outside its allowed-tools" "$tools_env" &&
		pass "process/R32 ($tools_engine): a scoped allowed-tools entry does not cover a type's unscoped tool" ||
		fail "process/R32 ($tools_engine): a scoped entry covered the unscoped tool (exit $T_STATUS)"
	printf -- '---\nname: scout\ntools: Read, Bash(git diff:*)\n---\n' >"$TOOLS/.claude/agents/scout.md"
	tools_skill scout "Read, Bash(git diff:*)"
	tools_check 0 "" "$tools_env" &&
		pass "process/R32 ($tools_engine): the exact scoped entry covers a type holding that scope" ||
		fail "process/R32 ($tools_engine): the exact scoped entry did not cover its own spelling (exit $T_STATUS)"
	rm -f "$TOOLS/.claude/agents/scout.md"
done

# process/R29: every SKILL.md the kit ships declares allowed-tools — read by
# the gate's own reader, the POSIX twin here, so no second reader can drift
# from it — and the kit's own gate holds it: the first rule a violation,
# never the advisory.
t_exec env GIT_CEILING_DIRECTORIES="$SCRATCH" DOCS_CHECK_NO_NODE=1 sh -c 'cd "$1" && sh scripts/check.sh' sh "$KIT"
printf '%s\n%s\n' "$T_OUT" "$T_ERR" | grep -q 'skill-allowed-tools-missing' &&
	fail "process/R29: the kit's gate names a shipped skill with no allowed-tools" ||
	pass "process/R29: every SKILL.md the kit ships declares allowed-tools in its frontmatter"
grep -q '^  missingAllowedTools: "violation",$' "$KIT/scripts/docs-conformance/config.mjs" &&
	pass "process/R30: the kit's gate fails a SKILL.md with no allowed-tools — a violation, not an advisory" ||
	fail "process/R30: the kit's config.mjs still runs the missing-allowed-tools rule as an advisory"

# The reduced form must SAY what it cannot check, and every scan the harness
# runs is one it cannot: the NOTICE's "NOT checked" list has to name each
# validator the runner registers, by id. Held to the runner itself — a
# validator added to the registration list and not to the notice is the
# drift this probe exists for (#129). The notice is read from a real
# no-node run's stderr, not from the wrapper's source, and only from
# "NOT checked:" on. An id on the "Checked:" lines instead is an over-claim
# the probe refuses — unless the reduced form really runs that scan: a
# validator with a POSIX twin (living-spec, ADR-0012 clause 10) may sit there
# only when the wrapper reports every rule the validator emits. A twin is
# held to the rules it reports, never to a sentence about it.
#
# registered_symbols <harness dir> — the symbols on the runner's VALIDATORS line.
registered_symbols() {
	sed -n 's/^export const VALIDATORS = \[\(.*\)\];$/\1/p' "$1/runner.mjs" | tr ',' '\n' | tr -d ' ' | grep .
}
# twinned <validator file> <check.sh> — true when the validator emits at least
# one rule and the wrapper reports every one of them.
twinned() {
	_tw_rules=$(sed -n 's/.*rule: "\([^"]*\)".*/\1/p' "$1" | sort -u)
	[ -n "$_tw_rules" ] || return 1
	for _tw_r in $_tw_rules; do
		grep -q -F -- "report \"$_tw_r\"" "$2" || return 1
	done
}
# notice_gaps <notice text file> <harness dir> [<check.sh>] — one id per
# registered validator the notice neither lists as NOT checked nor claims,
# with a real twin, as checked; empty means current.
notice_gaps() {
	_ng_not=$(sed -n '/NOT checked:/,$p' "$1")
	_ng_chk=$(sed -n '/Checked:/,/NOT checked:/p' "$1" | sed '$d')
	_ng_wrapper=${3:-$KIT/scripts/check.sh}
	for _ng_sym in $(registered_symbols "$2"); do
		_ng_file=$(sed -n "s|^import \* as $_ng_sym from \"\./\(.*\)\";$|\1|p" "$2/runner.mjs")
		_ng_id=$(sed -n 's/^export const id = "\(.*\)";$/\1/p' "$2/$_ng_file" 2>/dev/null)
		[ -n "$_ng_id" ] || { echo "(unreadable id for $_ng_sym)"; continue; }
		printf '%s\n' "$_ng_not" | grep -q -F -- "$_ng_id" && continue
		printf '%s\n' "$_ng_chk" | grep -q -F -- "$_ng_id" && twinned "$2/$_ng_file" "$_ng_wrapper" && continue
		echo "$_ng_id"
	done
}
NOTICE="$SCRATCH/notice.txt"
(cd "$KIT" && DOCS_CHECK_NO_NODE=1 sh scripts/check.sh 2>"$NOTICE" >/dev/null) || :
grep -q 'NOT checked:' "$NOTICE" && pass "the no-node run printed its NOTICE with a NOT-checked list" || fail "the no-node run printed no NOT-checked list"
# The registration list must be readable, and must register every validator
# file the harness ships — the count is the directory's, not a number.
n_reg=$(registered_symbols "$KIT/scripts/docs-conformance" | wc -l | tr -d ' ')
n_files=$(ls "$KIT"/scripts/docs-conformance/validators/*.mjs | wc -l | tr -d ' ')
[ "$n_reg" -gt 0 ] && [ "$n_reg" = "$n_files" ] &&
	pass "the runner registers every validator file the harness ships ($n_reg)" ||
	fail "the runner registers $n_reg validators but the harness ships $n_files files"
gaps=$(notice_gaps "$NOTICE" "$KIT/scripts/docs-conformance")
[ -z "$gaps" ] && pass "the no-node NOTICE accounts for every scan the runner registers — NOT checked, or checked by a real twin" ||
	fail "the no-node NOTICE is stale — registered but not named: $(printf '%s' "$gaps" | tr '\n' ' ')"
# Bait: a stub validator registered in a scratch copy of the harness, and the
# notice untouched — the probe must name exactly it.
STUBH="$SCRATCH/harness"
mkdir -p "$STUBH/validators" && cp "$KIT/scripts/docs-conformance/runner.mjs" "$STUBH/" && cp "$KIT"/scripts/docs-conformance/validators/*.mjs "$STUBH/validators/"
printf 'export const id = "stub-scan";\nexport function run() { return []; }\n' >"$STUBH/validators/stub-scan.mjs"
sed 's|^export const VALIDATORS = \[\(.*\)\];$|import * as stubScan from "./validators/stub-scan.mjs";\
export const VALIDATORS = [\1, stubScan];|' "$STUBH/runner.mjs" >"$STUBH/runner.tmp" && mv "$STUBH/runner.tmp" "$STUBH/runner.mjs"
[ "$(notice_gaps "$NOTICE" "$STUBH")" = "stub-scan" ] &&
	pass "a validator registered in the runner alone is the one id reported as missing from the notice" ||
	fail "the probe did not report exactly the stub validator: '$(notice_gaps "$NOTICE" "$STUBH" | tr '\n' ' ')'"
# Bait for the twin arm: the stub now emits a rule and the notice claims it on
# the Checked line. With no wrapper reporting that rule the claim is refused;
# with one that does, it stands.
printf 'export const id = "stub-scan";\nexport function run() { return [{ rule: "stub-rule" }]; }\n' >"$STUBH/validators/stub-scan.mjs"
sed 's|^\( *Checked:.*\)$|\1 stub-scan,|' "$NOTICE" >"$SCRATCH/notice.claimed"
grep -q 'Checked:.*stub-scan' "$SCRATCH/notice.claimed" || fail "the twin bait could not plant its claim on the Checked line"
[ "$(notice_gaps "$SCRATCH/notice.claimed" "$STUBH")" = "stub-scan" ] &&
	pass "a Checked-line claim with no wrapper reporting the validator's rules is refused" ||
	fail "the probe accepted a Checked-line claim no wrapper backs: '$(notice_gaps "$SCRATCH/notice.claimed" "$STUBH" | tr '\n' ' ')'"
{ cat "$KIT/scripts/check.sh"; printf '\treport "stub-rule" x y z\n'; } >"$SCRATCH/check.twinned"
[ -z "$(notice_gaps "$SCRATCH/notice.claimed" "$STUBH" "$SCRATCH/check.twinned")" ] &&
	pass "a Checked-line claim stands when the wrapper reports every rule the validator emits" ||
	fail "the probe refused a claim the wrapper backs: '$(notice_gaps "$SCRATCH/notice.claimed" "$STUBH" "$SCRATCH/check.twinned" | tr '\n' ' ')'"

# ---------------------------------------------------------------------------
banner "C. Bootstrap strips the kit's own files, and stamps a clean project"
# ---------------------------------------------------------------------------
PROJ="$SCRATCH/consumer"
# The fixture is built from the files git would hand over, never from whatever
# an ignored directory holds (#690). A checkout carries ignored directories —
# the trace (hundreds of megabytes on a working machine), the retro folder, the
# worktree directory — and a fixture that took them in failed nine assertions
# from the root checkout that passed from a clean worktree. The probe is planted
# in an ignored directory of the checkout under test and removed on exit.
PROBE_DIR="$KIT/worktree/self-host-probe.$$"
mkdir -p "$PROBE_DIR" && printf 'ignored probe\n' >"$PROBE_DIR/690-ignored-probe.txt"
trap 'rm -rf "$PROBE_DIR"; rmdir "$KIT/worktree" 2>/dev/null; t_cleanup' EXIT INT TERM HUP
git -C "$KIT" check-ignore -q "$PROBE_DIR/690-ignored-probe.txt" ||
	fail "the probe is not under an ignored path — the leg below proves nothing"
t_kit_copy "$PROJ"
[ ! -e "$PROJ/worktree/self-host-probe.$$" ] &&
	pass "an ignored directory in the checkout never reaches the fixture (#690)" ||
	fail "the fixture took in an ignored directory: worktree/self-host-probe.$$"
# The kit's ADR-0053: fragments are kit-only. A kit between releases holds
# some; one is planted when this tree holds none, so the strip is always tried.
ls "$PROJ"/.unreleased/*.md >/dev/null 2>&1 ||
	{ mkdir -p "$PROJ/.unreleased" && printf 'Moves: UPDATING.md\n' >"$PROJ/.unreleased/T-0.md"; }
expect_exit 0 "bootstrap runs on a tree that already holds the kit's own files" -- \
	sh -c "cd '$PROJ' && sh bootstrap.sh --no-dogfood '$PROJECT_NAME' '$PROJECT_DESC'"
[ ! -e "$PROJ/.unreleased" ] &&
	pass "bootstrap strips .unreleased/, the kit's fragments (the kit's ADR-0053)" ||
	fail "the kit's .unreleased/ fragments reached the stamped project: $(ls -A "$PROJ/.unreleased")"

# The manual is the CONSUMER's, stamped from the template — not the kit's.
grep -q "$PROJECT_NAME" "$PROJ/AGENTS.md" &&
	pass "AGENTS.md carries the project name (stamped from the template)" ||
	fail "AGENTS.md was not stamped — the kit's own manual survived"
assert_file_lacks "$PROJ/AGENTS.md" "agentic-sdlc:kit-own" \
	"the kit-own sentinel must never reach a consumer"

# Nothing kit-authored leaked into the documentation set.
for a in "$PROJ"/docs/adr/0*.md; do
	[ -e "$a" ] && fail "a kit ADR leaked into the project: ${a#"$PROJ"/}"
done
[ -e "$PROJ/docs/adr/0001-the-kit-self-hosts-its-own-constitution.md" ] &&
	fail "the kit's own ADR-0001 leaked into the project" ||
	pass "no kit ADR leaked into the project"
# ADR-0054, the pre-push trace-run guard's record, leaves through bootstrap's
# KIT_OWN list like every kit record (T-184): pinned by name, so dropping
# its entry fails here and not only in the generic sweep below.
adr54=$(cd "$PROJ" && ls docs/adr/0054-* 2>/dev/null)
[ -n "$adr54" ] &&
	fail "the kit's own ADR-0054 reached the stamped project: $adr54" ||
	pass "a freshly stamped project carries no docs/adr/0054-* file"
# ADR-0014: the root manual's read-on-demand elaboration is a kit-own
# article, and a kit-own file never reaches a consumer.
[ -e "$PROJ/docs/capability-tiers.md" ] &&
	fail "the kit's own capability-tiers article leaked into the project" ||
	pass "the kit's own capability-tiers article did not leak into the project"
# process/R14: the consumer gets the living-spec check, in both engines,
# and no living spec of the kit's — its requirements would be held to tests
# the strip has already deleted, and the consumer's gate would open red.
# The one file bootstrap lays there is the starter README (#533), which holds
# no requirement line outside a fence — the grammar both engines read,
# sourced from its one home (scripts/requirement.lib.sh, via tests/lib.sh).
leaked_specs=$(ls "$PROJ"/docs/specs/*.md 2>/dev/null | grep -v '/docs/specs/README\.md$')
[ -z "$leaked_specs" ] &&
	pass "no kit living spec leaked into the project (process/R14)" ||
	fail "a kit living spec leaked into the project: $leaked_specs"
[ -f "$PROJ/docs/specs/README.md" ] &&
	pass "the project has the docs/specs/ starter README (#533)" ||
	fail "the project has no docs/specs/README.md starter"
starter_reqs=$(req_spec_lines "$PROJ/docs/specs/README.md" 2>/dev/null)
[ -z "$starter_reqs" ] &&
	pass "the starter README holds no requirement line outside a fence (#533)" ||
	fail "the starter README holds a requirement line: $starter_reqs"
[ ! -e "$PROJ/templates" ] &&
	pass "the starter's source left with templates/ (#533)" ||
	fail "templates/ survived bootstrap"
[ -f "$PROJ/scripts/docs-conformance/validators/living-spec.mjs" ] &&
	grep -q 'livingSpec' "$PROJ/scripts/docs-conformance/runner.mjs" &&
	pass "the project's harness carries the living-spec check (process/R14)" ||
	fail "the project's harness lacks the living-spec check"
grep -q 'report "living-spec-untested"' "$PROJ/scripts/check.sh" &&
	grep -q 'testGlobs' "$PROJ/scripts/docs-conformance/config.mjs" &&
	pass "the project's gate carries the twin, and its policy the test globs the twin reads (process/R14)" ||
	fail "the project's gate lacks the living-spec twin or its policy"
grep -q "$PROJECT_NAME" "$PROJ/docs/diary.md" &&
	pass "docs/diary.md is the stamped starter, not the kit's diary" ||
	fail "docs/diary.md was not stamped — the kit's diary survived"
grep -q "$PROJECT_NAME" "$PROJ/docs/domain-glossary.md" &&
	pass "docs/domain-glossary.md is the stamped starter, not the kit's glossary" ||
	fail "docs/domain-glossary.md was not stamped — the kit's glossary survived"

# The kit's own tier -> model mapping (f13) never reaches a consumer: it names
# a model, and the kit names no model to consumers. It is kit-authoring only,
# same deletion list as tests/ and the kit's own CI.
[ -e "$PROJ/scripts/agents.kit.config.sh" ] &&
	fail "scripts/agents.kit.config.sh leaked into the project — the kit's own model mapping reached a consumer" ||
	pass "no scripts/agents.kit.config.sh in the project — the kit's own mapping stayed kit-side"
# Its wrapper (f13 review M-2) is kit-authoring only for the same reason: it
# exists only to reach a kit-only config that no longer exists in a stamped
# project, so it would be dead weight at best and a broken command at worst.
[ -e "$PROJ/scripts/agents.kit.sh" ] &&
	fail "scripts/agents.kit.sh leaked into the project — the kit's own resolver wrapper reached a consumer" ||
	pass "no scripts/agents.kit.sh in the project — the kit's own wrapper stayed kit-side"
# The kit's mutation measurement (#132) is kit-authoring only for the same
# reason: it measures files a consumer may have changed, with a tool the kit
# does not ship, on a decision that is the consumer's to make.
for f in scripts/mutation.kit.sh scripts/mutation.kit.config.json; do
	[ -e "$PROJ/$f" ] &&
		fail "$f leaked into the project — the kit's own mutation measurement reached a consumer" ||
		pass "no $f in the project — the kit's own measurement stayed kit-side"
done
# The consumer's own mapping file still ships, still empty.
[ -f "$PROJ/scripts/agents.config.sh" ] &&
	pass "scripts/agents.config.sh (the consumer-shipped mapping) is still present" ||
	fail "scripts/agents.config.sh did not reach the project"

[ -e "$PROJ/scripts/guards.kit.config.sh" ] &&
	fail "scripts/guards.kit.config.sh leaked into the project — the kit's own source pattern reached a consumer" ||
	pass "no scripts/guards.kit.config.sh in the project — the kit's own guard policy stayed kit-side"
[ -e "$PROJ/scripts/guards.kit.sh" ] &&
	fail "scripts/guards.kit.sh leaked into the project" ||
	pass "no scripts/guards.kit.sh in the project"
# The trace twin and wrapper (ADR-0008): the kit turns tracing on for itself
# and must not hand that decision to a consumer.
[ -e "$PROJ/scripts/trace.kit.config.sh" ] &&
	fail "scripts/trace.kit.config.sh leaked into the project — the kit's own trace policy reached a consumer" ||
	pass "no scripts/trace.kit.config.sh in the project — the kit's own trace policy stayed kit-side"
[ -e "$PROJ/scripts/trace.kit.sh" ] &&
	fail "scripts/trace.kit.sh leaked into the project" ||
	pass "no scripts/trace.kit.sh in the project"
# The agent-harness wiring (ADR-0008 clause 8): the adapter's session hooks
# SHIP, under adapters/, and arrive dormant because nothing names them. This
# file is the only thing that does, and it names a kit-only trace policy the
# strip has already deleted — so a consumer inheriting it would get three
# session hooks wired to nothing.
[ -e "$PROJ/.claude/settings.json" ] &&
	fail ".claude/settings.json leaked into the project — the kit's own session hooks reached a consumer" ||
	pass "no .claude/settings.json in the project — the trace hooks stayed dormant"
# T-221: the kit's fenced lens_raise records through that settings file's
# environment, never through the skill — the shipped fence names only the plain
# trace script, and no kit-only file.
LR221="$PROJ/.agents/skills/review-pr/LENS-RETURN.md"
grep -qF 'sh scripts/trace.sh emit kind=finding.raise' "$LR221" 2>/dev/null && ! grep -qF '.kit.' "$LR221" &&
	pass "the project's lens_raise names only the plain trace script" ||
	fail "the project's LENS-RETURN.md lost the plain trace script or names a kit-only file"
[ -f "$PROJ/adapters/claude-code/hooks/session-start.sh" ] &&
	pass "the adapter's hooks themselves did reach the project, as reference material" ||
	fail "adapters/claude-code/hooks/session-start.sh did not reach the project — adapters/ arrives intact"
[ -f "$PROJ/scripts/trace.config.sh" ] && grep -q "^TRACE_DIR=''" "$PROJ/scripts/trace.config.sh" &&
	pass "the consumer's scripts/trace.config.sh arrived with TRACE_DIR empty — tracing is the consumer's decision" ||
	fail "the consumer's scripts/trace.config.sh is missing or not empty"
grep -q "^TRACE_NUMBERED_TYPES=''" "$PROJ/scripts/trace.config.sh" &&
	pass "and with TRACE_NUMBERED_TYPES empty — which of its subjects are numbered is the consumer's policy, never the kit's (#305)" ||
	fail "the consumer's scripts/trace.config.sh does not carry TRACE_NUMBERED_TYPES=''"
# The vocabulary policy file (PRD #273) is the one policy file that ships
# FILLED, and it must arrive that way: a file that exists is the whole policy
# — the checker's own words stand in only for a consumer with NO file, and an
# EMPTY one is refused at load as declaring no field — so the consumer needs
# the words in front of them to edit.
[ -f "$PROJ/scripts/vocab.config.sh" ] && grep -q "^VOCAB_TIER='planner implementer mechanical reviewer'" "$PROJ/scripts/vocab.config.sh" &&
	pass "the consumer's scripts/vocab.config.sh arrived filled — the vocabularies are the kit's to name" ||
	fail "the consumer's scripts/vocab.config.sh is missing or empty"

expect_exit 0 "the stamped project's gate is green" -- \
	sh -c "cd '$PROJ' && sh scripts/check.sh"

# The sweep the spot-checks above cannot be (#562): any `*.kit.*` name, any
# file carrying the kit-own sentinel, any kit ADR or living spec. The codex
# twin of the kit's tier mapping leaked past a header that
# said bootstrap deleted it, because no assertion named it.
t_assert_no_kit_residue "$KIT" "$PROJ" "a fresh bootstrap"

# process/R136: a project with no .factory/ folder of its own gets none from
# bootstrap — the kit's own factory items leave with the kit — so its
# planning skills find no manifest and run their forge flow, unchanged. The
# copy above carried the kit's .factory/, so this fails if the strip goes.
[ -d "$KIT/.factory" ] && [ ! -e "$PROJ/.factory" ] &&
	pass "process/R136: the stamped project holds no .factory/ folder" ||
	fail "process/R136: bootstrap left a .factory/ folder in the stamped project (or the kit has none to strip)"

# And nothing that did survive cites a kit record as the project's (#564): the
# records are gone, so a shipped file names one only as `the kit's ADR-<n>`.
# The optional /dogfood skill is not in this tree (--no-dogfood above), so it
# is swept where it ships from.
t_assert_no_kit_record_cite "$PROJ" "a fresh bootstrap"
t_assert_no_kit_record_cite "$KIT/.agents/skills/dogfood" "the optional /dogfood skill"

# Nothing kit-authoring survived either. `tests/` is the whole set: every suite
# is on bootstrap's KIT_ONLY list, so the directory itself must be gone — which
# is the assertion that catches a NEW suite somebody forgot to add to that list.
[ -e "$PROJ/tests" ] &&
	fail "tests/ survived bootstrap — a suite is missing from KIT_ONLY: $(ls "$PROJ/tests")" ||
	pass "tests/ is gone — every suite is on bootstrap's KIT_ONLY list"

# The program's sources are the kit's alone (ADR-0050), each named on KIT_ONLY,
# so src/ must be gone too — the assertion that catches a NEW source file
# somebody forgot to add to that list.
# A source directory of its own (src/trace/, T-119) must be on bootstrap's
# rmdir line too: with its files deleted and the directory kept, src/ survives
# holding no file, so the finding names every entry left, directories included.
[ -e "$PROJ/src" ] &&
	fail "src/ survived bootstrap — a program source is missing from KIT_ONLY, or a source directory from its rmdir line: $(find "$PROJ/src" -mindepth 1 | sed "s|^$PROJ/||" | tr '\n' ' ')" ||
	pass "src/ is gone — every program source is on bootstrap's KIT_ONLY list, every source directory on its rmdir line"

# process/R243: the stop's suite holds this repository's own factory tickets, so
# it is the kit's and never a consumer's — named on KIT_ONLY, gone after a bootstrap.
grep "^KIT_ONLY=" "$KIT/bootstrap.sh" | grep -q " tests/factory-no-mirror.test.sh " && [ ! -e "$PROJ/tests/factory-no-mirror.test.sh" ] &&
	pass "process/R243: bootstrap strips tests/factory-no-mirror.test.sh, the stop's kit-only suite" ||
	fail "process/R243: tests/factory-no-mirror.test.sh is not on KIT_ONLY, or survived bootstrap"

# port/R7: the port inventory and its checker say where the KIT's own tools
# stand in the port to the program, so they are the kit's and never a
# consumer's — gone after a bootstrap (T-113).
for f in scripts/port-inventory.kit.txt scripts/port-inventory.kit.sh; do
	[ -e "$PROJ/$f" ] &&
		fail "port/R7: $f, the kit's port inventory, survived bootstrap" ||
		pass "port/R7: bootstrap strips $f, the kit's port inventory"
done

# Idempotency is unchanged: the strip must not turn "already bootstrapped" into
# a silent re-stamp. It is guarded on the kit's own sentinel, and a stamped
# project carries neither that nor the template.
cp "$KIT/bootstrap.sh" "$PROJ/bootstrap.sh"
expect_exit 1 "a second bootstrap is still refused" -- \
	sh -c "cd '$PROJ' && sh bootstrap.sh 'Other Name'"
expect_said "already exists"
rm -f "$PROJ/bootstrap.sh"

# ---------------------------------------------------------------------------
banner "D. The stamped result is byte-identical to a kit without kit-own files"
# ---------------------------------------------------------------------------
# The regression this ticket could most easily cause is invisible: a kit-own
# file that bootstrap forgets, quietly riding into every project made from the
# template forever after. Two runs, one diff.
BASE="$SCRATCH/baseline"
t_kit_copy "$BASE"
for f in $KIT_OWN; do rm -rf "${BASE:?}/$f"; done
rm -rf "$BASE/docs" "$BASE/.factory" "$BASE/.unreleased"
expect_exit 0 "bootstrap runs on a tree with the kit-own files pre-removed" -- \
	sh -c "cd '$BASE' && sh bootstrap.sh --no-dogfood '$PROJECT_NAME' '$PROJECT_DESC'"

rm -rf "$PROJ/.git" "$BASE/.git"
if diff -r "$BASE" "$PROJ" >"$SCRATCH/bootstrap.diff" 2>&1; then
	pass "both bootstraps produced byte-identical trees"
else
	fail "the kit's own files changed what a consumer gets"
	sed 's/^/        | /' "$SCRATCH/bootstrap.diff"
fi

# ---------------------------------------------------------------------------
banner "E. Consumer content in the strip's reach is never silently destroyed"
# ---------------------------------------------------------------------------
# Sections C and D prove the strip works. This one proves its GUARDS work, and
# it exists because they did not have a check that could fail: the sentinel
# condition could be deleted from bootstrap.sh outright and every suite in this
# repo stayed green. A rule with no failing check is a claim (hard rule 9), and
# this is the highest-consequence line in the kit — the one that deletes a
# consumer's files, before they have run anything else, without asking.
#
# The window matters. Bootstrap runs ONCE, right after "Use this template", and
# that is exactly when somebody writes their first ADR or personalizes the
# manual they were just handed. Every fixture below is that person.
#
# Fixtures here COMMIT, unlike C and D: "Use this template" hands you a repo
# with an initial commit, and bootstrap's third condition compares against it.

# consumer_repo <dest> — a consumer's tree as GitHub hands it over.
consumer_repo() {
	t_kit_copy "$1"
	git -C "$1" add -A
	git -C "$1" commit -q -m "Initial commit from template"
}

# --- E1: a manual the consumer wrote themselves, before bootstrapping -------
# No sentinel, so condition 2 stops the strip. This is the case the F12 comment,
# the README and the PR description all claim is safe, and until now no suite
# said so: removing the sentinel check turns all four assertions below red.
HAND="$SCRATCH/hand-written"
consumer_repo "$HAND"
printf '# House rules\n\nOurs, hand written, no sentinel anywhere.\n' >"$HAND/AGENTS.md"
git -C "$HAND" add AGENTS.md
git -C "$HAND" commit -q -m "docs: our own manual"
cp "$HAND/AGENTS.md" "$SCRATCH/hand-written.AGENTS.md"

expect_exit 1 "a hand-written manual with no sentinel is refused" -- \
	sh -c "cd '$HAND' && sh bootstrap.sh --no-dogfood 'Other Name' 'One line.'"
expect_said "already exists"
if cmp -s "$HAND/AGENTS.md" "$SCRATCH/hand-written.AGENTS.md"; then
	pass "the hand-written manual is byte-identical after the refusal"
else
	fail "bootstrap rewrote or deleted a manual that is not the kit's"
fi
[ -f "$HAND/docs/adr/0001-the-kit-self-hosts-its-own-constitution.md" ] &&
	pass "nothing was stripped — the refusal came before any deletion" ||
	fail "bootstrap deleted files on a run it went on to refuse"

# --- E2: decisions the consumer recorded before bootstrapping ---------------
# The strip names FILES. A directory-wide `rm -rf docs/adr` takes these two with
# it, and the uncommitted one is gone for good.
ADRS="$SCRATCH/consumer-adrs"
consumer_repo "$ADRS"
printf '# We will use Postgres\n\nRecorded and committed before the first bootstrap.\n' \
	>"$ADRS/docs/adr/0002-we-will-use-postgres.md"
git -C "$ADRS" add docs/adr/0002-we-will-use-postgres.md
git -C "$ADRS" commit -q -m "docs: our first decision"
printf '# We will queue with SQS\n\nStill a draft, never committed.\n' \
	>"$ADRS/docs/adr/0003-draft.md"

expect_exit 0 "bootstrap still runs on a tree holding consumer ADRs" -- \
	sh -c "cd '$ADRS' && sh bootstrap.sh --no-dogfood '$PROJECT_NAME' '$PROJECT_DESC'"
assert_file_has "$ADRS/docs/adr/0002-we-will-use-postgres.md" "Recorded and committed" \
	"a consumer's committed ADR is not the kit's to delete"
assert_file_has "$ADRS/docs/adr/0003-draft.md" "Still a draft" \
	"an uncommitted ADR is unrecoverable — git history cannot give it back"
[ -e "$ADRS/docs/adr/0001-the-kit-self-hosts-its-own-constitution.md" ] &&
	fail "the kit's own ADR survived beside the consumer's" ||
	pass "the kit's own ADR was stripped from beside the consumer's"

# --- E2b: a factory the consumer started before bootstrapping (#812) -------
# The kit's own .factory/ goes, but only the kit's: the strip reads the
# project manifest's id, and a factory that names another project is the
# consumer's, not the kit's to delete.
FACT="$SCRATCH/consumer-factory"
consumer_repo "$FACT"
rm -rf "$FACT/.factory"
mkdir -p "$FACT/.factory/items/PRD-01"
printf 'id: their-shop\nname: their-shop\n' >"$FACT/.factory/project.yaml"
printf '# Their first PRD\n' >"$FACT/.factory/items/PRD-01/prd.md"
expect_exit 0 "bootstrap runs on a tree holding the consumer's own factory" -- \
	sh -c "cd '$FACT' && sh bootstrap.sh --no-dogfood '$PROJECT_NAME' '$PROJECT_DESC'"
assert_file_has "$FACT/.factory/items/PRD-01/prd.md" "Their first PRD" \
	"a consumer's own factory is not the kit's to delete (#812)"

# --- E3: the kit's manual, personalized in place ----------------------------
# An edit leaves the sentinel comment intact — it says so itself — so condition
# 2 cannot see this consumer at all. Condition 3 is what turns a silent delete
# and exit 0 into a refusal that names the file.
EDITED="$SCRATCH/edited-manual"
consumer_repo "$EDITED"
printf '\n## Our house rule\n\nAlways rebase, never merge.\n' >>"$EDITED/AGENTS.md"

expect_exit 1 "the kit's manual with local edits is refused, not deleted" -- \
	sh -c "cd '$EDITED' && sh bootstrap.sh --no-dogfood '$PROJECT_NAME' '$PROJECT_DESC'"
expect_said "local changes"
assert_file_has "$EDITED/AGENTS.md" "Always rebase, never merge." \
	"the edit survives — the refusal is the point of condition 3"
# And the refusal is atomic: the whole set is checked before any of it is
# deleted, so a tree that gets refused is a tree nothing happened to.
for f in CLAUDE.md GEMINI.md docs/diary.md docs/adr/INDEX.md .github/PULL_REQUEST_TEMPLATE.md; do
	[ -f "$EDITED/$f" ] &&
		pass "$f survived the refusal (the strip is all-or-nothing)" ||
		fail "$f was deleted before the refusal fired — the tree is half-stripped"
done

# --- E4: the enumeration cannot silently go stale ---------------------------
# Naming files instead of a directory buys the safety above and owes one debt:
# a kit ADR added later has to join the list. This is that debt's check.
kit_own_line=$(grep '^KIT_OWN=' "$KIT/bootstrap.sh")
# The kit's living specs (docs/specs/process.md since #556) owe the same
# debt as its records: each one named, so none rides into a consumer.
for a in "$KIT"/docs/adr/* "$KIT"/docs/specs/*; do
	[ -f "$a" ] || continue
	rel="${a#"$KIT"/}"
	case "$kit_own_line" in
	*"$rel"*) pass "bootstrap names $rel explicitly" ;;
	*) fail "$rel is one of the kit's own but is not on bootstrap's KIT_OWN list — it would ride into every consumer's tree" ;;
	esac
done
# …and the other half of the same debt: not one entry may be a DIRECTORY, or the
# enumeration is decorative and everything beside it goes too.
kit_own_files=$(printf '%s\n' "$kit_own_line" | sed 's/^KIT_OWN=//; s/"//g')
dir_entries=0
for entry in $kit_own_files; do
	if [ -d "$KIT/$entry" ]; then
		fail "bootstrap's KIT_OWN names the DIRECTORY $entry — everything a consumer put in it goes with the strip"
		dir_entries=$((dir_entries + 1))
	fi
done
[ "$dir_entries" = 0 ] &&
	pass "every KIT_OWN entry is a file the kit ships, not a directory"

# --- E5: every record has an index row, and every row has a record ---------
# The index is what says which decisions are binding. A record with no row is
# invisible to the reader the index exists for; a row with no file is a
# decision nobody can read. One probe covers both halves; it runs on the kit
# and then on two baits, because a rule with no failing check is a claim
# (hard rule 9). Numbered records only: the template is NNNN, not digits.
# One notion of "row" for both directions: a table line `| [N](file) …`,
# extracted once. A record linked only from the index's prose is NOT
# indexed — the table is what the reader scans. A link's `#fragment` is
# dropped before the file test.
adr_index_gaps() {
	_rows=$(sed -n 's/^| \[[0-9][0-9]*\](\([^)#]*\)[^)]*).*/\1/p' "$1/INDEX.md")
	for _a in "$1"/[0-9][0-9][0-9][0-9]-*.md; do
		[ -f "$_a" ] || continue
		printf '%s\n' "$_rows" | grep -q -x -F "$(basename "$_a")" || echo "unindexed: $(basename "$_a")"
	done
	printf '%s\n' "$_rows" | while IFS= read -r _f; do
		[ -n "$_f" ] || continue
		[ -f "$1/$_f" ] || echo "no such record: $_f"
	done
}
gaps=$(adr_index_gaps "$KIT/docs/adr")
[ -z "$gaps" ] &&
	pass "every record under docs/adr/ has an index row, and every row names a record" ||
	fail "docs/adr/ and its index disagree — $(printf '%s' "$gaps" | tr '\n' ';')"
BAIT="$SCRATCH/adr-bait"
mkdir -p "$BAIT" && cp "$KIT"/docs/adr/*.md "$BAIT"/
printf '# ADR-9999: Bait\n' >"$BAIT/9999-bait-without-a-row.md"
case "$(adr_index_gaps "$BAIT")" in
*"unindexed: 9999-bait-without-a-row.md"*) pass "the probe catches a record with no index row" ;;
*) fail "the probe missed an unindexed record" ;;
esac
# Linked from prose only, never given a row: still unindexed.
printf '\n- See [9999](9999-bait-without-a-row.md) — mentioned, never tabled.\n' >>"$BAIT/INDEX.md"
case "$(adr_index_gaps "$BAIT")" in
*"unindexed: 9999-bait-without-a-row.md"*) pass "a record linked only from the index's prose is still unindexed" ;;
*) fail "a prose-only link passed as an index row" ;;
esac
rm -f "$BAIT/9999-bait-without-a-row.md"
printf '| [9998](9998-row-without-a-record.md) | Bait | Accepted 2026-09-02 |\n' >>"$BAIT/INDEX.md"
case "$(adr_index_gaps "$BAIT")" in
*"no such record: 9998-row-without-a-record.md"*) pass "the probe catches an index row with no record" ;;
*) fail "the probe missed a row with no file" ;;
esac
# A row whose link carries a fragment still names its record.
printf '| [9997](0001-the-kit-self-hosts-its-own-constitution.md#decision-outcome) | Bait | Accepted 2026-09-02 |\n' >>"$BAIT/INDEX.md"
case "$(adr_index_gaps "$BAIT")" in
*"#decision-outcome"*) fail "a row link with a fragment was reported as a missing record" ;;
*) pass "a row link with a fragment resolves to its record" ;;
esac

# ---------------------------------------------------------------------------
banner "F. The kit's public face stays current"
# ---------------------------------------------------------------------------
# Two staleness modes the merge train of 2026-08-27 caught in the wild, each
# now a check instead of a diary follow-up (hard rule 9).

# --- F1: every suite runs in CI ---------------------------------------------
# README.md names every suite; nothing said every suite is WIRED. A suite with
# no CI job is local-only — its claim holds exactly as long as somebody
# remembers to run it, which is the failure mode docs-demo.sh actually shipped.
#
# Only real `run:` lines count — a comment mentioning a suite must not satisfy
# this — and quotes are stripped so `run: sh "tests/x.sh"` still matches. A
# suite invoked through a variable is NOT recognized and fails red: the safe
# direction, and the price of keeping this a text check rather than a parser.
workflow_runs=$(sed -n 's/^[[:space:]]*run:[[:space:]]*//p' \
	"$KIT"/.github/workflows/*.yml | tr -d '"'\''')
for suite in "$KIT"/tests/*.sh; do
	rel="tests/$(basename "$suite")"
	[ "$rel" = "tests/lib.sh" ] && continue # the harness, not a suite
	case "$workflow_runs" in
	*"sh $rel"*) pass "$rel is invoked by a workflow in .github/workflows/" ;;
	*) fail "$rel has no CI job — it is a suite in name only until a workflow runs it" ;;
	esac
done

# A run line is only as good as the workflow that carries it: a file the forge
# refuses to load runs NOTHING, while every `run:` line in it still reads as
# wired above. The observed failure mode is a job block pasted over a sibling,
# leaving one job with two `name:`/`runs-on:`/`steps:` — so hold every job to
# unique immediate keys. Indentation-based on purpose: both kit workflows are
# hand-written two-space YAML, and this is a tripwire for one edit class, not
# a parser.
for wf in "$KIT"/.github/workflows/*.yml; do
	dup=$(awk '
		/^  [A-Za-z0-9_-]+:/ { delete seen }
		/^    [A-Za-z0-9_-]+:/ {
			key = $1
			if (key in seen) { print FILENAME ": duplicate key " key " in one job"; bad = 1 }
			seen[key] = 1
		}
		END { exit bad }
	' "$wf") || {
		fail "$(basename "$wf") has a job with duplicate keys — the forge will refuse the whole workflow"
		printf '%s\n' "$dup" | sed 's/^/        | /'
		continue
	}
	pass "$(basename "$wf") has no job with duplicate keys"
done

# --- F2: README's shared-layer claim tracks VERSION -------------------------
# README quotes the manifest's marker as a worked example. An example pinned to
# a dead release teaches the reader the wrong current state — the same defect
# class the diary's Current state block guards against, one file over.
version_now=$(sed -n 's/^shared-layer: *//p' "$KIT/VERSION")
[ -n "$version_now" ] || fail "VERSION carries no shared-layer marker to compare against"
# The marker's dots are regex wildcards to grep; escape them, or 0x7x0 passes.
version_re=$(printf '%s' "$version_now" | sed 's/\./\\./g')
stale_readme=$(grep -n 'shared-layer: *[0-9][0-9.]*' "$KIT/README.md" | grep -v "shared-layer: *$version_re" || true)
if [ -z "$stale_readme" ]; then
	pass "every shared-layer marker README quotes is the current one ($version_now)"
else
	fail "README quotes a shared-layer marker that is not $version_now:"
	printf '%s\n' "$stale_readme" | sed 's/^/        | /'
fi

# --- F2a: the root manual stays under its budget ---------------------------
# ADR-0004: the kit's root is also its local article, and its budget is the
# number the record names — read from the record, so the two cannot drift —
# a rule only because this check can fail. Growth past it is a decision
# (split, or supersede the record), never a silent line.
ROOT_BUDGET=$(sed -n 's/.*budgeted at \([0-9][0-9]*\) lines.*/\1/p' "$KIT/docs/adr/0004-the-root-manual-is-the-kits-local-article.md" | head -1)
[ -n "$ROOT_BUDGET" ] || fail "ADR-0004 names no 'budgeted at N lines' — the probe has no number to hold the root to"
# One function, driven by both the real subject and the bait: a mutant in the
# comparison is caught by the bait; a wrong-SUBJECT mutant (checking some
# other file) is the one shape no self-bait can catch.
root_over_budget() { [ "$(wc -l <"$1" | tr -d ' ')" -gt "${ROOT_BUDGET:-0}" ]; }
root_lines=$(wc -l <"$KIT/AGENTS.md" | tr -d ' ')
root_over_budget "$KIT/AGENTS.md" &&
	fail "AGENTS.md is $root_lines lines — over the $ROOT_BUDGET-line budget ADR-0004 records; split it or supersede the record" ||
	pass "AGENTS.md is $root_lines lines, within the $ROOT_BUDGET-line budget (ADR-0004)"
awk -v n="$((${ROOT_BUDGET:-0} + 1))" 'BEGIN { for (i = 0; i < n; i++) print "line" }' >"$SCRATCH/root.bait"
root_over_budget "$SCRATCH/root.bait" &&
	pass "the root-budget probe rejects a manual over the budget" ||
	fail "the root-budget probe passed a manual over the budget — the check is vacuous"
# ADR-0014: the elaboration that left the root lives in one kit-own article,
# and the root names it — an article nothing points at is never loaded.
assert_file_has "$KIT/AGENTS.md" "docs/capability-tiers.md" \
	"the root manual points at the kit-own article its elaboration moved to"
# The budget is held HERE and nowhere else (#489): a second suite counting the
# root's lines against its own copy of the number is the decision known in two
# places, and the copy rots the day the record names a new one. Comments may
# point here; code may not re-measure.
counts_root() { grep -v '^[[:space:]]*#' "$1" | grep -qE "wc -l[^|]*AGENTS\.md|${ROOT_BUDGET:-0}-line budget"; }
other_counters=""
for t in "$KIT"/tests/*.sh; do
	[ "$t" = "$KIT/tests/self-host.test.sh" ] && continue
	counts_root "$t" && other_counters="$other_counters ${t#"$KIT"/}"
done
[ -z "$other_counters" ] &&
	pass "no other suite re-measures the root manual against its budget" ||
	fail "the root budget is asserted outside this suite:$other_counters — read the number here, assert it once"
printf 'lines=$(wc -l <"$KIT/AGENTS.md")\n[ "$lines" -le %s ]\n' "${ROOT_BUDGET:-0}" >"$SCRATCH/counter.bait"
counts_root "$SCRATCH/counter.bait" &&
	pass "the one-home probe flags a suite that re-measures the root" ||
	fail "the one-home probe missed a suite that re-measures the root — the check is vacuous"

# --- F2b: the manuals' craft-rule count tracks the article -----------------
# The manual template and the kit's own manual both say how many portable
# craft rules the shared article carries, and the number rotted twice in a
# row: "ten" survived §11 and §12 joining in 0.10.0, and stamped consumers
# inherited the wrong count for four releases. Count the article's numbered
# sections, spell the number the way prose does, and hold every sentence that
# names the count to it. A sentence that stops matching the shape is its own
# failure — a probe that finds nothing must not pass.
craft_sections=$(grep -c '^## [0-9][0-9]*\. ' "$KIT/constitution/shared-code-craft.md")
case "$craft_sections" in
10) craft_word=ten ;; 11) craft_word=eleven ;; 12) craft_word=twelve ;;
13) craft_word=thirteen ;; 14) craft_word=fourteen ;; 15) craft_word=fifteen ;;
16) craft_word=sixteen ;; 17) craft_word=seventeen ;; 18) craft_word=eighteen ;;
19) craft_word=nineteen ;; 20) craft_word=twenty ;;
*) craft_word="" ;;
esac
[ -n "$craft_word" ] ||
	fail "shared-code-craft.md has $craft_sections numbered sections — extend this check's number words"
# Prose wraps, so the count and its noun can sit on different lines: join the
# file before probing, and read every "<word> portable [craft] rules" phrase.
# Each manual names the count TWICE — the article-layer sentence and the
# quick-reference row — so the probe holds the number of phrases as well as
# their content: a reworded sentence that drops the count would otherwise
# narrow the check silently.
craft_probe() {
	_cp_manual=$1
	_cp_expect=$2
	_cp_phrases=$(tr '\n' ' ' <"$_cp_manual" | tr -s ' ' |
		grep -oi '[a-z]* portable \(craft \)\{0,1\}rules' || true)
	_cp_found=$(printf '%s\n' "$_cp_phrases" | grep -c . || true)
	[ "$_cp_found" -ge "$_cp_expect" ] || return 1
	_cp_stale=$(printf '%s\n' "$_cp_phrases" | tr 'A-Z' 'a-z' | grep -v "^$craft_word " || true)
	[ -z "$_cp_stale" ] || { printf '%s\n' "$_cp_stale"; return 2; }
	return 0
}
for manual in constitution/AGENTS.md.template AGENTS.md; do
	if out=$(craft_probe "$KIT/$manual" 2); then
		pass "$manual says $craft_word portable craft rules in both places, matching the article's $craft_sections sections"
	elif [ $? = 1 ]; then
		fail "$manual names the craft-rule count fewer than twice — a count sentence was reworded out of the probe's reach"
	else
		fail "$manual names a craft-rule count that is not $craft_word (the article has $craft_sections sections):"
		printf '%s\n' "$out" | sed 's/^/        | /'
	fi
done
# The probe can go red, in both directions: a wrong word, and a lost sentence.
printf 'the ten portable craft rules; and the ten portable rules\n' >"$SCRATCH/craft.wrong"
craft_probe "$SCRATCH/craft.wrong" 2 >/dev/null; [ $? = 2 ] &&
	pass "the craft-count probe rejects a manual naming the wrong count" ||
	fail "the craft-count probe passed a manual naming the wrong count — the check is vacuous"
printf 'the %s portable craft rules\n' "$craft_word" >"$SCRATCH/craft.one"
craft_probe "$SCRATCH/craft.one" 2 >/dev/null; [ $? = 1 ] &&
	pass "the craft-count probe rejects a manual that lost one of its count sentences" ||
	fail "the craft-count probe passed a manual with a count sentence missing"

# --- F5b: no ticket is enumerated twice in the current note -----------------
# Stacked branches each grew the current note; merging them up pasted one
# ticket's clause twice, and F5 only checks the marker exists. Read the
# current note (from its heading to the version line), count each "From #N"
# reference, and fail on any that appears more than once — with its own bait.
current_note() {
	awk -v v="$1" '
		$0 ~ ("^# " v " ") { on = 1 }
		on && /^shared-layer:/ { exit }
		on { print }
	' "$2"
}
dup_refs() { current_note "$1" "$2" | grep -o 'From #[0-9]*' | sort | uniq -d; }
if [ -n "$(dup_refs "$version_now" "$KIT/VERSION")" ]; then
	fail "the $version_now note enumerates a ticket twice: $(dup_refs "$version_now" "$KIT/VERSION" | tr '\n' ' ')"
else
	pass "the $version_now note enumerates each ticket once"
fi
{ printf '# %s — bait\n# From #1: a. From #1: again.\n#   NON-MANIFEST HALF: x\nshared-layer: %s\n' "$version_now" "$version_now"; } >"$SCRATCH/version.f5bbait"
[ -n "$(dup_refs "$version_now" "$SCRATCH/version.f5bbait")" ] &&
	pass "the duplicate-clause probe rejects a note that repeats a ticket" ||
	fail "the duplicate-clause probe passed a note that repeats a ticket — the check is vacuous"

# --- F3: the shared layer is REACHABLE — a declared release has its tag ----
# The lesson of the v0.9.0 wave, learned in a consumer's clone: UPDATING.md
# derives FROM_REF/TO_REF from release tags, so a VERSION bump that never gets
# its tag is a release no consumer can follow — declared, unshipped, invisible.
# Two legs, both ways:
#   (i)  the marker VERSION declares has a v-tag. RED on push to main — the
#        deliberate forcing function that makes cutting the tag part of
#        landing the bump — and a spoken note on pull requests, where the tag
#        rightly does not exist yet. Locally (no CI env) the tolerant arm runs.
#   (ii) the tag's content still matches the tree: a manifest-listed file that
#        drifted past the tag with no bump is the 0.5.0-interval failure — an
#        unreleased change wearing a released version's number. RED always,
#        pull requests included, because the drift is already in the diff —
#        and marked `release-bound:` in its own output, because only a
#        version bump cures it: /pr-iterate sets such a red aside (#347).

# The manifest grammar is scripts/manifest.lib.sh's, sourced by tests/lib.sh;
# UPDATING.md's own copies are held equal to it by tests/manifest.test.sh.
manifest_files() { manifest_section files <"$KIT/VERSION"; }

# Between releases (the kit's ADR-0053 clause 4), a listed file that drifted
# from the tag is not red when a fragment in the tree — `.unreleased/<id>.md`
# — names it on a `Moves:` line: it is reported `unreleased: <path>
# (<fragment>)`, the change the wave's release ticket will ship. Drift no
# fragment names stays red and `release-bound:`. Written over a root and a
# version, so the same code runs against a tree built to fail it.
# f3_fragment_for <root> <path> — the first fragment under <root> naming
# <path> on a Moves: line, printed; exit 1 when none does.
f3_fragment_for() {
	for _ff in "$1"/.unreleased/*.md; do
		[ -f "$_ff" ] || continue
		awk -v p="$2" '{ sub(/\r$/, "") } /^Moves:/ { m = $0; sub(/^Moves:[ \t]*/, "", m); sub(/[ \t]*$/, "", m); if (m == p) f = 1 }
			END { exit !f }' "$_ff" && { printf '.unreleased/%s\n' "${_ff##*/}"; return 0; }
	done
	return 1
}
# f3_drift <root> <version> — one line per listed file of <root>'s VERSION
# that is absent at, or differs from, v<version>: `unreleased: <path>
# (<fragment>)` when a fragment names it, `release-bound: …` when none does.
f3_drift() {
	manifest_section files <"$1/VERSION" | while IFS= read -r _f3; do
		[ -n "$_f3" ] || continue
		if ! git -C "$1" cat-file -e "v$2:$_f3" 2>/dev/null; then
			# Absent at the tag is its own failure, not "differs": a joined
			# file — even an EMPTY one, which a bare cmp against empty stdin
			# would wave through — is a layer change wearing an old number.
			_f3_why="is manifest-listed but absent at v$2 — a file joined the layer with no bump and no fragment naming it"
		elif git -C "$1" show "v$2:$_f3" 2>/dev/null | cmp -s - "$1/$_f3"; then
			continue
		else
			_f3_why="differs from v$2 — shared content drifted past the tag with no bump and no fragment naming it (add .unreleased/<ticket id>.md with 'Moves: $_f3', or bump VERSION)"
		fi
		if _f3_frag=$(f3_fragment_for "$1" "$_f3"); then
			printf 'unreleased: %s (%s)\n' "$_f3" "$_f3_frag"
		else
			printf 'release-bound: %s %s\n' "$_f3" "$_f3_why"
		fi
	done
}
if git -C "$KIT" rev-parse -q --verify "v$version_now^{commit}" >/dev/null 2>&1; then
	pass "the declared shared layer has its tag (v$version_now)"
	f3_out=$(f3_drift "$KIT" "$version_now")
	while IFS= read -r line; do
		case $line in
		release-bound:*) fail "$line" ;;
		unreleased:*) printf '  --    %s\n' "$line" ;;
		esac
	done <<EOF
$f3_out
EOF
	printf '%s\n' "$f3_out" | grep -q '^release-bound:' ||
		pass "every manifest-listed file is byte-identical to v$version_now, or named by a fragment"
else
	if [ "${GITHUB_EVENT_NAME:-}" = "push" ]; then
		fail "shared-layer $version_now has NO tag — an untagged bump is a release no consumer can reach. Cut it: git tag -a v$version_now <merge sha> && git push origin v$version_now"
	else
		printf '  --    v%s does not exist yet — fine before the bump merges; on main this stays RED until the tag is cut\n' "$version_now"
	fi
fi

# F3 (ii) can go red, and a fragment turns that red into a report: a fixture
# with listed files tagged, then moved past the tag.
F3B="$SCRATCH/f3-bait"
mkdir -p "$F3B"
t_git_identity "$F3B" "F3 Bait" f3@example.invalid
printf 'shared-layer: 0.1.0\n\nfiles:\n  a.sh\n  b.sh\n' >"$F3B/VERSION"
printf 'one\n' >"$F3B/a.sh"
git -C "$F3B" add -A && git -C "$F3B" commit -qm base && git -C "$F3B" tag -a v0.1.0 -m v0.1.0
printf 'two\n' >"$F3B/a.sh"
printf 'joined\n' >"$F3B/b.sh"
f3_bait=$(f3_drift "$F3B" 0.1.0)
printf '%s\n' "$f3_bait" | grep -q '^release-bound: a\.sh differs' &&
	pass "F3 (ii) goes red, release-bound, on drift no fragment names" ||
	fail "F3 (ii) passed drift no fragment names — the check is vacuous: $f3_bait"
printf '%s\n' "$f3_bait" | grep -q '^release-bound: b\.sh is manifest-listed but absent' &&
	pass "…and on a joined file no fragment names" ||
	fail "F3 (ii) passed a joined file no fragment names: $f3_bait"
mkdir -p "$F3B/.unreleased"
printf '# T-1\nMoves: a.sh\nMoves: b.sh\n' >"$F3B/.unreleased/T-1.md"
f3_bait=$(f3_drift "$F3B" 0.1.0)
[ "$f3_bait" = "unreleased: a.sh (.unreleased/T-1.md)
unreleased: b.sh (.unreleased/T-1.md)" ] &&
	pass "F3 (ii) reports drift a fragment names as unreleased: <path> (<fragment>), not red" ||
	fail "F3 (ii) did not report the named drift as unreleased: $f3_bait"
printf '# T-1\nMoves: a.sh\n' >"$F3B/.unreleased/T-1.md"
printf 'Moves: b.sh.old\n' >"$F3B/.unreleased/T-2.md"
f3_bait=$(f3_drift "$F3B" 0.1.0)
printf '%s\n' "$f3_bait" | grep -q '^release-bound: b\.sh ' && printf '%s\n' "$f3_bait" | grep -qx 'unreleased: a.sh (.unreleased/T-1.md)' &&
	pass "a fragment names only the paths its Moves: lines spell exactly" ||
	fail "a near-miss Moves: line covered a path: $f3_bait"

# --- F4: the skills manifest names exactly the shipped set ------------------
#
# Skills are versioned as a SET — by name and release, never by bytes: adapting
# a skill's prose locally is the intended workflow, so a byte check would flag
# every invited edit. What the manifest owes a consumer is the NAME list, and
# it owes it as STATE, not delta: the update recipe diffs `skills:` in VERSION
# against the consumer's installed set, so any number of skipped update windows
# still yields the exact missing list. A manifest that drifts from the shipped
# directories re-opens the gap it exists to close, in one of two ways: a
# shipped skill the manifest misses is invisible to every consumer forever,
# and a manifest entry with no directory promises a skill the release does not
# ship. Both directions fail here.
#
# An entry may carry an annotation after the name (the optional skill does);
# only the first word is the name. The list also must NOT leak into the files:
# parser above — `skills:` is a sibling section, and a parser that swallowed it
# would tell step 5 of the recipe to copy skill names as shared files.

manifest_skills() { manifest_section skills <"$KIT/VERSION"; }

manifest_skills | sort >"$SCRATCH/skills.manifest"
for d in "$KIT"/.agents/skills/*/; do
	basename "$d"
done | sort >"$SCRATCH/skills.shipped"

# The bridge holds, per skill: every canonical directory has a .claude/skills
# symlink that resolves back to it, and no bridge entry is a stray real file.
# Written as a function over a root so the SAME code can be pointed at a tree
# built to fail it — the f5_check convention below, applied here.
bridge_bad_for() {
	_root="$1"
	_bad=""
	for _d in "$_root"/.agents/skills/*/; do
		[ -d "$_d" ] || continue
		_s=$(basename "$_d")
		if [ ! -L "$_root/.claude/skills/$_s" ] || [ ! -f "$_root/.claude/skills/$_s/SKILL.md" ]; then
			_bad="$_bad $_s"
		fi
	done
	# The licence is a FILE symlink, not a directory one, and bootstrap lays it
	# deliberately so an adopted tree matches a templated one — the directory
	# glob above would never see it.
	for _f in "$_root"/.agents/skills/*.md; do
		[ -f "$_f" ] || continue
		_b=$(basename "$_f")
		if [ ! -L "$_root/.claude/skills/$_b" ] || [ ! -f "$_root/.claude/skills/$_b" ]; then
			_bad="$_bad $_b"
		fi
	done
	printf '%s' "$_bad"
}

bridge_bad=$(bridge_bad_for "$KIT")
if [ -z "$bridge_bad" ]; then
	pass "every canonical skill and sidecar has a resolving .claude/skills bridge"
else
	fail "bridge broken or missing for:$bridge_bad — the harness that reads only .claude/skills goes blind there"
fi

# …and the leg is not vacuous. The previous form of this probe asked whether a
# name that was never created lacks a bridge, which is true of any nonexistent
# path however the loop above behaves — it passed even when the loop was broken.
# Drive the real code instead: a tree with a canonical skill and a canonical
# sidecar, neither bridged, must come back naming both.
probe_root="$SCRATCH/bridge-probe"
mkdir -p "$probe_root/.agents/skills/probe-skill" "$probe_root/.claude/skills"
: >"$probe_root/.agents/skills/probe-skill/SKILL.md"
: >"$probe_root/.agents/skills/probe-sidecar.md"
probe_bad=$(bridge_bad_for "$probe_root")
case " $probe_bad " in
*" probe-skill "*)
	case " $probe_bad " in
	*" probe-sidecar.md "*)
		pass "the bridge check reports an unbridged skill AND an unbridged sidecar — it can go red"
		;;
	*) fail "the bridge check missed an unbridged SIDECAR (got:$probe_bad) — the *.md leg is vacuous" ;;
	esac
	;;
*) fail "the bridge check missed an unbridged SKILL (got:$probe_bad) — the directory leg is vacuous" ;;
esac

# The delta guard has to SEE the canonical skills home, or a wave that
# rewrites every skill in the kit reports no agent-surface change at all.
# tests/behavior-delta.test.sh cannot cover this: it drives the script with a
# synthetic four-surface config of its own, so the kit's real one is never
# read there and the entry could be deleted with that suite green.
#
# surface_covers <path> — the path matches some pattern in the kit's own
# BEHAVIOR_DELTA_SURFACES. Each record is `Label|re|re|…`; a label cannot
# match a path, so splitting on | and testing every field is enough.
surface_covers() {
	# The patterns come out through a FILE, not a pipe: a `while read` on the
	# right of a pipe runs in a subshell, so its `return` would leave the
	# loop rather than the function and every call answered "no match".
	# shellcheck source=/dev/null
	( . "$KIT/scripts/guards.config.sh" >/dev/null 2>&1
	  printf '%s\n' "$BEHAVIOR_DELTA_SURFACES" | tr '|' '\n' ) >"$SCRATCH/surfaces.re"
	while IFS= read -r _re; do
		[ -n "$_re" ] || continue
		printf '%s\n' "$1" | grep -Eq "$_re" && return 0
	done <"$SCRATCH/surfaces.re"
	return 1
}

if surface_covers ".agents/skills/tdd/SKILL.md"; then
	pass "the delta guard's surfaces cover the canonical skills home"
else
	fail "BEHAVIOR_DELTA_SURFACES does not match .agents/skills/… — a wave that rewrites every skill would report no agent-surface change"
fi
# …and the check discriminates: a path on no surface must not match, or the
# leg above would pass for any string at all.
if surface_covers "some/ordinary/file.txt"; then
	fail "the surface check matched a path on no surface — it is vacuous"
else
	pass "the surface check rejects a path on no surface — it can go red"
fi

if [ ! -s "$SCRATCH/skills.manifest" ]; then
	fail "VERSION has no skills: section — the skill set ships unversioned, and a consumer's update has no state to diff against"
else
	unshipped=$(comm -23 "$SCRATCH/skills.manifest" "$SCRATCH/skills.shipped")
	unlisted=$(comm -13 "$SCRATCH/skills.manifest" "$SCRATCH/skills.shipped")
	if [ -n "$unshipped" ]; then
		fail "manifest-listed but not shipped: $(printf '%s' "$unshipped" | tr '\n' ' ')— VERSION promises a skill this release does not carry"
	elif [ -n "$unlisted" ]; then
		fail "shipped but not manifest-listed: $(printf '%s' "$unlisted" | tr '\n' ' ')— invisible to every consumer's update, the exact gap the manifest closes"
	else
		pass "skills: in VERSION and .agents/skills/ name the same set ($(wc -l <"$SCRATCH/skills.manifest" | tr -d ' ') skills)"
	fi

	# First word only on BOTH sides: skills.manifest already holds first words,
	# and an annotated entry that leaked into the files list would otherwise
	# arrive as its whole line and never match. Paths have no spaces here, so
	# the files side loses nothing.
	leaked=$(manifest_files | awk '{ print $1 }' | sort | comm -12 - "$SCRATCH/skills.manifest")
	if [ -n "$leaked" ]; then
		fail "skills entries leak into the files: parser: $(printf '%s' "$leaked" | tr '\n' ' ')— the shared-file list would copy skill names as paths"
	else
		pass "the files: parser stops before skills: — no entry leaks between the sections"
	fi
fi

# --- F5: the current release note enumerates its non-manifest half ----------
#
# The manifest (F4) covers skills; everything else a wave ships outside the
# files: list — wiring bullets, template markers, workflow changes — has
# exactly one carrier: the release's history note in VERSION, which Part 2 of
# the recipe points consumers at. A wave that forgets the enumeration re-opens
# the #69 gap for every non-skill feature, so the CURRENT version's note must
# exist and must carry the enumeration marker. (The dots in the version are
# regex-any here, which can only ever make the match more permissive.)

# The window closes at the NEXT note heading as well as at shared-layer: —
# without that, a current note filed above an older one would let the older
# note's marker satisfy this check (found vacuous exactly that way by the
# independent review of the 0.13.0 wave).
f5_check() {
	awk -v v="$version_now" '
		$0 ~ ("^# " v " — ") { innote = 1; next }
		innote && /^# [0-9]+\.[0-9]+\.[0-9]+ — / { innote = 0 }
		innote && /NON-MANIFEST HALF/ { hit = 1 }
		/^shared-layer:/ { innote = 0 }
		END { exit !hit }
	' "$1"
}

if f5_check "$KIT/VERSION"; then
	pass "the $version_now history note enumerates its NON-MANIFEST HALF"
else
	fail "VERSION's $version_now note is missing or has no 'NON-MANIFEST HALF' enumeration — the recipe's Part 2 has nothing to point a consumer at"
fi

# …and the check is not vacuous: the same awk over a copy whose marker is
# rewritten must fail (the C4f/C4h bait convention — a green-on-arrival check
# earns its keep by proving it can go red).
sed 's/NON-MANIFEST HALF/nonmanifest part/' "$KIT/VERSION" >"$SCRATCH/version.f5bait"
if f5_check "$SCRATCH/version.f5bait"; then
	fail "F5's pattern passed a note whose enumeration marker was rewritten — the check is vacuous"
else
	pass "F5's pattern fails when the enumeration marker is absent"
fi

# --- F6: the notes are held to the release delta ---------------------------
# F5 checks the enumeration marker and F5b that no ticket repeats; neither
# reads what actually changed, which is how a wave shipped a note that
# omitted two changed files (found by the review of PR #159, ticket #160).
# While the declared version has NO tag yet — a wave in flight — every file
# that changed since the previous release in the categories the recipe's
# step 9 names (9a the skills, 9b the manual and article templates, 9c the
# docs and workflow templates, 9d the six policy files, 9e the adapters)
# must be named in the current note or in an "Arriving from <previous> or
# older" paragraph of the recipe — that paragraph only, from its bold lead
# at column one to the next blank line. Once the version is tagged there is
# nothing to hold: what changes after a tag belongs to the next bump's note,
# which does not exist yet. A repo with no release tag is a skip, not a pass.
#
# "Named" is a substring match, and the comment says where that is loose: a
# file counts by its basename (a mention by repo path contains it, so there
# is no separate path arm), and a skill's SKILL.md by the skill's `/name`;
# so a basename that is a prefix of another file's, a
# sentence that names a file to say it did NOT change, and a SKILL.md change
# hidden behind a mention of its skill for another reason all pass. What is
# caught is a changed file that no current note mentions at all — which is
# what #159's two were.
DELTA_CATEGORIES=".agents/skills constitution templates adapters scripts/guards.config.sh scripts/agents.config.sh scripts/vocab.config.sh scripts/trace.config.sh scripts/docs-conformance/config.mjs scripts/docs-conformance/local-vocabulary.mjs.template"
# notes_text <repo> <prev version> — the current note plus the recipe's
# arriving-from paragraph(s) for that previous release.
notes_text() {
	current_note "$(sed -n 's/^shared-layer: *//p' "$1/VERSION")" "$1/VERSION"
	awk -v lead="**Arriving from $2 or older" 'index($0, lead) == 1 { on = 1 } on && /^$/ { on = 0 } on { print }' "$1/UPDATING.md"
}
# notes_gaps <repo> — one line per changed file the notes do not name; empty
# when every file is named or when the version is already tagged; exit 3
# when no release tag exists to diff against.
notes_gaps() {
	_gap_v=$(sed -n 's/^shared-layer: *//p' "$1/VERSION")
	git -C "$1" rev-parse -q --verify "v$_gap_v^{commit}" >/dev/null 2>&1 && return 0
	_gap_prev=$(git -C "$1" describe --tags --abbrev=0 --match 'v*' HEAD 2>/dev/null) || return 3
	_gap_notes=$(notes_text "$1" "${_gap_prev#v}")
	# shellcheck disable=SC2086  # the categories are a list on purpose
	git -C "$1" diff --name-only "$_gap_prev" HEAD -- $DELTA_CATEGORIES | while IFS= read -r _gap_f; do
		case "$_gap_f" in
		# The OPTIONAL skill is the one a note may not name by its command: a
		# consumer who declined it still receives VERSION, and
		# tests/dogfood-optin.test.sh holds that tree to no mention of the
		# command. A note names it "the dogfood skill" instead.
		.agents/skills/dogfood/SKILL.md) _gap_alt="dogfood skill" ;;
		.agents/skills/*/SKILL.md) _gap_alt="/$(basename "$(dirname "$_gap_f")")" ;;
		*) _gap_alt=$(basename "$_gap_f") ;;
		esac
		printf '%s\n' "$_gap_notes" | grep -q -F -- "$_gap_alt" || echo "$_gap_f"
	done
}
if git -C "$KIT" rev-parse -q --verify "v$version_now^{commit}" >/dev/null 2>&1; then
	pass "v$version_now is tagged — the release delta has nothing to hold until the next bump"
else
	f6=$(notes_gaps "$KIT"); f6_rc=$?
	if [ "$f6_rc" = 3 ]; then
		printf '  --    no release tag reachable from HEAD — the release delta cannot be held (a shallow clone?)\n'
	elif [ -z "$f6" ]; then
		pass "every shipped file that changed since the previous tag is named in the $version_now note or the recipe"
	else
		fail "changed since the previous tag and named in no note: $(printf '%s' "$f6" | tr '\n' ' ')"
	fi
fi
# Baits, in a scratch repo with a real tag. One file per category, all
# changed after the tag, and the note or the recipe named or silent by turns.
F6R="$SCRATCH/f6-repo"
mkdir -p "$F6R/.agents/skills/probe" "$F6R/templates/docs" "$F6R/constitution" "$F6R/scripts/docs-conformance" "$F6R/adapters/a" && cd "$F6R" || exit 2
git init -q -b main && git config user.name t && git config user.email t@example.invalid && git config commit.gpgsign false && git config tag.gpgSign false
f6_write() { # <content> — every category's file
	printf '%s\n' "$1" >.agents/skills/probe/SKILL.md; printf '%s\n' "$1" >templates/docs/x.md.template
	printf '%s\n' "$1" >constitution/local-x.md.template; printf '%s\n' "$1" >scripts/docs-conformance/config.mjs
	printf '%s\n' "$1" >adapters/a/README.md; printf '%s\n' "$1" >scripts/trace.config.sh
}
f6_write one; printf 'shared-layer: 0.1.0\n' >VERSION; printf '# recipe\n' >UPDATING.md
git add -A >/dev/null && git commit -q -m "release 0.1.0" && git tag v0.1.0
f6_write two
printf '# 0.2.0 — bait\n#   NON-MANIFEST HALF, enumerated: nothing named here.\nshared-layer: 0.2.0\n' >VERSION
git add -A >/dev/null && git commit -q -m "bump without notes"
cd "$KIT" || exit 2
F6_ALL=".agents/skills/probe/SKILL.md adapters/a/README.md constitution/local-x.md.template scripts/docs-conformance/config.mjs scripts/trace.config.sh templates/docs/x.md.template"
[ "$(notes_gaps "$F6R" | sort | tr '\n' ' ')" = "$F6_ALL " ] &&
	pass "the delta probe names every changed file an in-flight note omits, one per category" ||
	fail "the delta probe missed a category: '$(notes_gaps "$F6R" | sort | tr '\n' ' ')'"
# Named in the note — a skill by command, two files by basename, two by
# repo path (which the basename match covers).
printf '# 0.2.0 — bait\n# From #1: /probe, x.md.template and config.mjs changed; so did\n# constitution/local-x.md.template, adapters/a/README.md and trace.config.sh.\n#   NON-MANIFEST HALF, enumerated: above.\nshared-layer: 0.2.0\n' >"$F6R/VERSION"
[ -z "$(notes_gaps "$F6R")" ] && pass "the delta probe is silent once the note names each — by command, basename or path" || fail "the delta probe still reports a named file: $(notes_gaps "$F6R" | tr '\n' ' ')"
printf '# 0.2.0 — bait\n#   NON-MANIFEST HALF, enumerated: nothing named here.\nshared-layer: 0.2.0\n' >"$F6R/VERSION"
# The recipe's paragraph for the PREVIOUS release counts; an older release's
# does not, a paragraph not at column one does not, and the paragraph ends
# at the first blank line.
printf '# recipe\n\n**Arriving from 0.0.1 or older, everything.** /probe, x.md.template,\nconstitution/local-x.md.template, config.mjs, adapters/a/README.md.\n\n' >"$F6R/UPDATING.md"
[ "$(notes_gaps "$F6R" | wc -l | tr -d ' ')" = 6 ] && pass "an older release's arriving-from paragraph does not count" || fail "an older release's paragraph satisfied the probe"
printf '> **Arriving from 0.1.0 or older, quoted.** /probe, x.md.template,\n> constitution/local-x.md.template, config.mjs, adapters/a/README.md.\n\n' >>"$F6R/UPDATING.md"
[ "$(notes_gaps "$F6R" | wc -l | tr -d ' ')" = 6 ] && pass "a lead that is not at column one does not count" || fail "an indented lead satisfied the probe"
printf '**Arriving from 0.1.0 or older, one thing.** /probe changed.\n\nAlso x.md.template, constitution/local-x.md.template, config.mjs and\nadapters/a/README.md — but this line is past the blank, so it is prose.\n' >>"$F6R/UPDATING.md"
[ "$(notes_gaps "$F6R" | sort | tr '\n' ' ')" = "adapters/a/README.md constitution/local-x.md.template scripts/docs-conformance/config.mjs scripts/trace.config.sh templates/docs/x.md.template " ] &&
	pass "the previous release's paragraph counts, and ends at the first blank line" ||
	fail "the paragraph terminator or the lead match is wrong: '$(notes_gaps "$F6R" | sort | tr '\n' ' ')'"
printf '# recipe\n' >"$F6R/UPDATING.md"; git -C "$F6R" tag v0.2.0
[ -z "$(notes_gaps "$F6R")" ] && pass "a tagged version has nothing to hold, whatever changed" || fail "the delta probe reported a tagged version"
git -C "$F6R" tag -d v0.1.0 v0.2.0 >/dev/null; notes_gaps "$F6R" >/dev/null; [ $? = 3 ] && pass "no release tag reachable is a skip, never a pass" || fail "the probe passed a repo with no release tag"

# …and the window really is ONE note: gut only the current note's marker while
# an OLDER note keeps its own, and the check must still fail. This is the
# vacuity the review reproduced — a current note filed out of order borrowed
# the 0.12.0 note's marker and passed.
awk -v v="$version_now" '
	$0 ~ ("^# " v " — ") { innote = 1; print; next }
	innote && /^# [0-9]+\.[0-9]+\.[0-9]+ — / { innote = 0 }
	/^shared-layer:/ { innote = 0 }
	innote { gsub(/NON-MANIFEST HALF/, "nonmanifest part") }
	{ print }
' "$KIT/VERSION" >"$SCRATCH/version.f5bait2"
if f5_check "$SCRATCH/version.f5bait2"; then
	fail "F5 passed when only an OLDER note carries the marker — the window spans more than the current note"
else
	pass "F5's window is the current note alone — an older note's marker cannot stand in"
fi

# --- F7: the manual names the landing script as the one by-hand path --------
# Retro H5, fourth recurrence (#422): three landings in one window left no
# `merge.land` — merged by a session's own forge call after the landing
# script (#391) existed. The quick-reference row names the script; nothing
# held it there. Three claims on the kit manual's `/merge-train` row: it
# names the landing script by path, it calls it the landing script, and the
# path it names exists — a row naming a ghost sends the operator back to the
# bare forge merge the script replaces. One claim on the consumer template's
# row: it names NO kit-only file, because the template is stamped into a
# project bootstrap has deleted the script from.
LANDING_SCRIPT="scripts/land.kit.sh"
# landing_row <manual> — the quick-reference row that lands PRs, as grep
# prints it: one line, or none, or several.
landing_row() { grep -F '| Land a batch of green PRs' "$1"; }
# landing_row_holds <manual> — 0 when exactly one such row names the landing
# script by path AND by name; 1 when the row drops either; 2 when the manual
# has no such row, or more than one.
landing_row_holds() {
	_lrh_row=$(landing_row "$1")
	[ "$(printf '%s\n' "$_lrh_row" | grep -c .)" = 1 ] || return 2
	printf '%s\n' "$_lrh_row" | grep -qF "$LANDING_SCRIPT" || return 1
	printf '%s\n' "$_lrh_row" | grep -qF 'landing script' || return 1
	return 0
}
# template_row_clean <template> — 0 when exactly one such row exists and
# names no kit-only file; 1 when it names one — any `.kit.` name, by path or
# bare, since every kit-only script carries that infix and bootstrap deletes
# them all; 2 as above.
template_row_clean() {
	_trc_row=$(landing_row "$1")
	[ "$(printf '%s\n' "$_trc_row" | grep -c .)" = 1 ] || return 2
	printf '%s\n' "$_trc_row" | grep -q '\.kit\.' && return 1
	return 0
}
landing_row_holds "$KIT/AGENTS.md"
case $? in
0) pass "AGENTS.md's /merge-train row names $LANDING_SCRIPT as the landing script" ;;
1) fail "AGENTS.md's /merge-train row no longer names $LANDING_SCRIPT as the landing script — a by-hand merge then has no named path, and goes unrecorded" ;;
*) fail "AGENTS.md has no single 'Land a batch of green PRs' row to hold" ;;
esac
assert_file "$KIT/$LANDING_SCRIPT"
template_row_clean "$KIT/constitution/AGENTS.md.template"
case $? in
0) pass "the consumer template's /merge-train row names no kit-only landing script" ;;
1) fail "constitution/AGENTS.md.template's /merge-train row names a kit-only file — a stamped project has no such file" ;;
*) fail "constitution/AGENTS.md.template has no single 'Land a batch of green PRs' row to hold" ;;
esac
# Baits, one per return value, so a probe that cannot fail is caught here.
sed "s|$LANDING_SCRIPT|scripts/gone.sh|" "$KIT/AGENTS.md" >"$SCRATCH/manual.f7-nopath"
landing_row_holds "$SCRATCH/manual.f7-nopath"; [ $? = 1 ] &&
	pass "the landing-row probe rejects a row that drops the script's path" ||
	fail "the landing-row probe passed a row with no script path — the check is vacuous"
sed 's/landing script/one-PR form/' "$KIT/AGENTS.md" >"$SCRATCH/manual.f7-noname"
landing_row_holds "$SCRATCH/manual.f7-noname"; [ $? = 1 ] &&
	pass "the landing-row probe rejects a row that stops calling it the landing script" ||
	fail "the landing-row probe passed a row that no longer names the landing script"
grep -vF '| Land a batch of green PRs' "$KIT/AGENTS.md" >"$SCRATCH/manual.f7-norow"
landing_row_holds "$SCRATCH/manual.f7-norow"; [ $? = 2 ] &&
	pass "the landing-row probe reports a manual with no landing row as missing, never as passing" ||
	fail "the landing-row probe passed a manual with no landing row"
sed "s#^| Land a batch of green PRs.*#& — by hand: \`sh $(basename "$LANDING_SCRIPT")\` |#" "$KIT/constitution/AGENTS.md.template" >"$SCRATCH/template.f7-leak"
template_row_clean "$SCRATCH/template.f7-leak"; [ $? = 1 ] &&
	pass "the template probe rejects a consumer row that names a kit-only file, by bare name or by path" ||
	fail "the template probe passed a consumer row naming $(basename "$LANDING_SCRIPT") — the check is vacuous"
grep -vF '| Land a batch of green PRs' "$KIT/constitution/AGENTS.md.template" >"$SCRATCH/template.f7-norow"
template_row_clean "$SCRATCH/template.f7-norow"; [ $? = 2 ] &&
	pass "the template probe reports a template with no landing row as missing, never as passing" ||
	fail "the template probe passed a template with no landing row"

# ---------------------------------------------------------------------------
banner "G. Every self-measurement carries an oracle clause"
# ---------------------------------------------------------------------------
# A measurement is a row that reports a percentage. Every such row must name
# its oracle: who wrote the fixtures, when, against which version, and what it
# was compared to.
#
# The probe finds measurement rows by grepping for the oracle clause and
# reporting any row with a percentage that lacks one.

# diary_measurement_rows <path> — grep lines from the diary's Current state
# table that contain a percentage measurement. Return the lines that LACK an
# oracle clause (detected by the absence of " — oracle:"). Empty result means
# every measurement is properly oracle'd.
diary_measurement_rows() {
	# Extract the Current state table only (from "## Current state" to "### ")
	_dmr_lines=$(sed -n '/^## Current state/,/^### /p' "$1" |
		# Find lines with any percentage measurement (integer or decimal)
		grep -E '[0-9]+(\.[0-9]+)? *%' |
		# Exclude lines that already have oracle clause
		grep -v ' — oracle:')
	printf '%s' "$_dmr_lines"
}

missing_oracles=$(diary_measurement_rows "$KIT/docs/diary.md")
if [ -z "$missing_oracles" ]; then
	pass "every measurement in the diary's Current state carries an oracle clause"
else
	fail "measurement rows in the diary lack oracle clauses:"
	printf '%s\n' "$missing_oracles" | sed 's/^/        | /'
fi

# Bait: add a measurement without an oracle and verify the probe catches it.
ORACLE_BAIT="$SCRATCH/diary.oracle-bait"
sed 's/ — oracle:[^|)]*//g' "$KIT/docs/diary.md" >"$ORACLE_BAIT"
missing_oracles_bait=$(diary_measurement_rows "$ORACLE_BAIT")
if [ -n "$missing_oracles_bait" ]; then
	pass "the oracle probe detects a measurement without an oracle clause"
else
	fail "the oracle probe failed to detect a measurement missing its oracle — the check is vacuous"
fi
# ---------------------------------------------------------------------------
banner "H. A record takes at most five in-place amendments (ADR-0021)"
# ---------------------------------------------------------------------------
# An amendment is counted where the record's header names it: every dated
# note starting "amend" between the title and the first section. Past five,
# a record's next change is a consolidating successor, never another
# amendment. The records already past the cap when ADR-0021 was decided are
# held at the count they had, and ADR-0021 names those ceilings on one line
# this section reads, so the record and the check cannot drift apart. A
# superseded record is skipped.
ADR_AMEND_CAP=5
ADR_AMEND_FROZEN=$(sed -n 's/.*`frozen: \([0-9: ]*\)`.*/\1/p' "$KIT"/docs/adr/0021-*.md 2>/dev/null)
[ -n "$ADR_AMEND_FROZEN" ] &&
	pass "ADR-0021 names the frozen amendment ceilings: $ADR_AMEND_FROZEN" ||
	fail "ADR-0021 names no \`frozen: NNNN:N …\` line — section H has no ceilings to read"
adr_amendments() {
	sed -n '1,/^## /p' "$1" | grep -oi 'amend[a-z ]* [0-9][0-9]*-[0-9][0-9]*-[0-9][0-9]*' | wc -l | tr -d ' '
}
adr_amend_violations() { # <adr dir>
	for a in "$1"/0*.md; do
		[ -f "$a" ] || continue
		grep -q '^- \*\*Status\*\*: Superseded' "$a" && continue
		n=$(adr_amendments "$a")
		num=$(basename "$a" | cut -c1-4)
		ceiling=$ADR_AMEND_CAP
		for fz in $ADR_AMEND_FROZEN; do
			[ "${fz%%:*}" = "$num" ] && ceiling=${fz#*:}
		done
		[ "$n" -gt "$ceiling" ] && printf '%s names %s amendments, ceiling %s\n' "$(basename "$a")" "$n" "$ceiling"
	done
	return 0
}
over=$(adr_amend_violations "$KIT/docs/adr")
if [ -z "$over" ]; then
	pass "no live record names more in-place amendments than its ceiling"
else
	fail "a record is past its amendment ceiling — its next change is a successor (ADR-0021):"
	printf '%s\n' "$over" | sed 's/^/        | /'
fi

# Bait, built from scratch so it outlives the records it imitates: a sixth
# amendment on an ordinary record, one more than a frozen ceiling allows
# (worded "Amends", to hold the wider match), and a superseded record far
# past the cap, which must stay silent.
AMEND_BAIT="$SCRATCH/adr.amend-bait"
mkdir -p "$AMEND_BAIT"
amend_bait() { # <file> <status> <count> <word>
	{
		printf '# ADR: bait\n\n- **Status**: %s\n- **Superseded by**: — (' "$2"
		k=0
		while [ "$k" -lt "$3" ]; do k=$((k + 1)); printf '%s 2026-10-%02d, #1; ' "$4" "$k"; done
		printf ')\n\n## Context\n'
	} >"$AMEND_BAIT/$1"
}
frozen_one=${ADR_AMEND_FROZEN%% *}
amend_bait 0001-bait.md Accepted $((ADR_AMEND_CAP + 1)) amended
amend_bait "${frozen_one%%:*}-bait.md" Accepted $((${frozen_one#*:} + 1)) Amends
amend_bait 0002-bait.md 'Superseded by 0099' 30 amended
bait=$(adr_amend_violations "$AMEND_BAIT")
case "$bait" in
*0001-bait.md*"${frozen_one%%:*}-bait.md"*) pass "the amendment probe catches a sixth amendment and a frozen record that grew" ;;
*) fail "the amendment probe missed its bait — the check is vacuous: ${bait:-nothing reported}" ;;
esac
case "$bait" in
*0002-bait.md*) fail "the amendment probe counted a superseded record: $bait" ;;
*) pass "the amendment probe skips a superseded record" ;;
esac

t_done "self-host"
