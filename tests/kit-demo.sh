#!/bin/sh
# The kit's acceptance test — and its demo.
#
# The claim is one sentence: "a project created from this template, bootstrapped,
# passes its own gate — and the gate is not vacuous." A claim that nothing runs
# is a claim nobody should believe, so this script runs the whole path end to
# end against a throwaway copy of the kit, red and green, once per failure mode
# the gate says it catches:
#
#   1.  RED    with no root manual, the gate refuses — proved on the tree the
#              template hands you, minus the KIT's own manual layer, which is
#              what bootstrap strips in step 2
#   2.  GREEN  bootstrap strips the kit's own files, stamps AGENTS.md and the
#              two shims, wires, self-deletes; the gate passes
#   2b. GREEN  the three entry points exist and the shims are PURE — then RED
#              when a shim grows content, and RED when AGENTS.md is deleted
#   3.         a second bootstrap is refused (idempotency)
#   4.  GREEN  the harness's own fixture tests pass inside the project
#   4b. GREEN  the skills came through un-stamped and intact, every command in
#              the manual resolves to one, and no skill is orphaned — then RED
#              when a skill is deleted out from under its row
#   5.  GREEN  a real `git push` to a real remote passes through the real hook
#   6.  RED    an unstamped placeholder fails the gate AND blocks the push
#   7.  RED    a missing shared-layer file fails the gate
#   8.  RED    a stale PATH reference fails the REAL validator
#   9.  RED    a stale SLASH COMMAND fails the real validator
#   10. RED    a leak of the project's own name into the shared article
#   11. RED→GREEN  an unreachable article, then the documented fix
#   12.        the POSIX fallback: green without node, and honest about the
#              coverage it does not have
#   13.        the documented bypass lets a red tree through, loudly
#
# Usage: sh tests/kit-demo.sh

# tests/lib.sh pins collation and puts this suite under the worker budget (its
# header says how, and how to turn it off); the assertion helpers are this
# suite's own, so nothing else of the harness is used.
. "$(dirname "$0")/lib.sh"

# THE CONSUMER HERE IS A HUMAN COMMITTING ON main FROM ITS MAIN WORKING COPY,
# which the shipped .githooks/pre-commit lets through: it refuses an agent's
# commit only (hard rule 1, #392). An agent may be the one running this suite,
# so its markers are cleared first; tests/root-guard.test.sh holds the refusal.
t_as_human

set -u

KIT=$(cd "$(dirname "$0")/.." && pwd)
t_scratch # the harness's owner-named scratch, swept at start (#221, #676)
PROJ="$SCRATCH/demo-project"
REMOTE="$SCRATCH/demo-remote.git"
PROJECT_NAME="Demo Project"

trap 'rm -rf "$SCRATCH"' EXIT INT TERM HUP

failures=0
HAVE_NODE=0
command -v node >/dev/null 2>&1 && HAVE_NODE=1

# The double-brace MARK, assembled from variables so this script never contains
# a literal one.
#
# It has to PLANT marks (steps 6 and 13) and SEARCH for them (step 4b), and the
# kit repo is itself bootstrapped now — so `scripts/check.sh`'s placeholder rule
# runs over this file too. That rule exempts only `*.template` sources,
# deliberately: a gate blind to its own tooling is not a gate, which is why
# check.sh spells its own pattern out of variables in the same way.
ob='{'
cb='}'
mark() { printf '%s%s%s%s%s' "$ob" "$ob" "$1" "$cb" "$cb"; }
mark_re="${ob}${ob}[A-Z][A-Z0-9_]*${cb}${cb}"


# Snapshot / restore the manual layer, so each red step starts from green.
save_good() {
	cp AGENTS.md "$SCRATCH/AGENTS.md.good"
	cp CLAUDE.md "$SCRATCH/CLAUDE.md.good"
	cp GEMINI.md "$SCRATCH/GEMINI.md.good"
	cp constitution/shared-invariants.md "$SCRATCH/shared-invariants.good"
}
restore_good() {
	cp "$SCRATCH/AGENTS.md.good" AGENTS.md
	cp "$SCRATCH/CLAUDE.md.good" CLAUDE.md
	cp "$SCRATCH/GEMINI.md.good" GEMINI.md
	cp "$SCRATCH/shared-invariants.good" constitution/shared-invariants.md
	rm -f constitution/local-notes.md
}

# ---------------------------------------------------------------------------
banner "Setup — simulate 'Use this template'"
# ---------------------------------------------------------------------------
# The kit as "Use this template" hands it over: no .git, no ignored build
# output, no nested worktree carrying a sibling branch's checkout (T-205).
t_kit_tree "$KIT" "$PROJ"
cd "$PROJ" || exit 2

git init -q -b main
git config user.name "Kit Demo"
git config user.email "demo@example.invalid"
git config commit.gpgsign false
git add -A
git init -q --bare "$REMOTE"
git remote add origin "$REMOTE"
pass "fresh repo at \$SCRATCH/demo-project with a bare origin"
[ "$HAVE_NODE" = 1 ] && pass "node is available — the full harness will run" ||
	skip "node is NOT available — harness steps will be skipped, fallback still proven"

# ---------------------------------------------------------------------------
banner "1. RED — the gate fails on a tree with no manual of its own"
# ---------------------------------------------------------------------------
# If it passed here, it would be passing on a tree with no agent manual at all,
# and the green in step 2 would mean nothing.
#
# A tree freshly created from the template is NOT that tree, though: the kit
# follows its own framework, so it arrives carrying the kit's own AGENTS.md and
# shims (docs/adr/0001-the-kit-self-hosts-its-own-constitution.md). Those are
# what bootstrap strips in step 2 before stamping yours. So the non-vacuity
# claim is made where it is actually true — with the kit's manual layer taken
# out of the way, exactly as bootstrap is about to take it out.
for kit_own in AGENTS.md CLAUDE.md GEMINI.md; do
	mv "$kit_own" "$SCRATCH/$kit_own.kit"
done
expect_exit 1 "check.sh rejects a tree with no root manual" -- sh scripts/check.sh
expect_said "root-manual-missing"
for kit_own in AGENTS.md CLAUDE.md GEMINI.md; do
	mv "$SCRATCH/$kit_own.kit" "$kit_own"
done
# And back to where "Use this template" leaves you: the kit's own layer present,
# and bootstrap yet to run.
expect_exit 0 "the kit's own manual layer passes the kit's own gate" -- sh scripts/check.sh

# ---------------------------------------------------------------------------
banner "2. GREEN — bootstrap, then the gate"
# ---------------------------------------------------------------------------
# `--with-dogfood` is deliberate, and it is the stricter of the two answers.
# One skill is optional at bootstrap (F6, #27), so "the manual and the skills
# directory are the same set" has two correct shapes. This demo takes the
# MAXIMAL one: every command the kit can ship must resolve, and every skill it
# can ship must be on the map — a superset assertion, so a break in either
# direction shows up here. The other shape (the skill declined, and NOTHING
# dangling afterwards) is a different claim about a different tree, and it gets
# its own suite rather than a branch inside this one:
# `sh tests/dogfood-optin.test.sh` runs bootstrap three ways and holds each
# result to the same gate. The flag is also what keeps this script
# non-interactive — without it, bootstrap would ask a question on a terminal.
#
# Bootstrap runs on sh and git alone, so it runs here with no agentic-sdlc
# program on PATH: the vocabulary checker it asks for the tier names forwards
# to the program (T-117), and with none it reads the policy's tier line.
NOPROG_PATH=$(printf '%s\n' "$PATH" | tr ':' '\n' | while IFS= read -r d; do
	[ -n "$d" ] && [ ! -x "$d/agentic-sdlc" ] && printf '%s:' "$d"
done)
expect_exit 0 "bootstrap.sh runs, with no agentic-sdlc program on PATH" -- \
	env PATH="${NOPROG_PATH%:}" sh bootstrap.sh --with-dogfood "$PROJECT_NAME" "A throwaway project proving the kit walks."
printf '%s\n' "$T_OUT" | sed 's/^/      > /'
# The next steps end in a commit, which the project's own hooks refuse with no
# program on PATH (T-127), so the step that commits names the installer first.
case $(printf '%s\n' "$T_OUT" | sed -n '/^  7\. /,/^  8\. /p') in
*install.sh*) pass "the next steps say the first commit needs the program installed" ;;
*) fail "the next steps send a project to commit without naming the program its hooks need" ;;
esac

assert_file "AGENTS.md"
assert_no_file "constitution/AGENTS.md.template"
assert_no_file "bootstrap.sh"
assert_no_file "tests/kit-demo.sh"
assert_no_file ".github/workflows/kit-ci.yml"
# The kit's record of what the KIT does not ship. Inside a project that sentence
# has no referent, so it leaves with the rest of the kit-authoring material —
# and the project's own exclusions record, if it wants one, starts empty.
assert_no_file "EXCLUSIONS.md"
assert_no_file "tests/dogfood-optin.test.sh"
assert_file "constitution/shared-invariants.md"
assert_file "constitution/shared-code-craft.md"
assert_file "constitution/local-engineering.md.template"
assert_file "constitution/local-workflow.md.template"
assert_file "scripts/docs-conformance/local-vocabulary.mjs"
assert_no_file "scripts/docs-conformance/local-vocabulary.mjs.template"

# The mutation decision (issue #85): bootstrap's Next: list must name it
# beside the other day-one decisions, and the engineering article template
# must carry the labeled anchor a consumer fills — a tool plus its on-demand
# command, or an explicit "none" with the reason. A blank an agent can
# honestly fill with silence is how a real consumer shipped without one.
printf '%s\n' "$T_OUT" | grep -qi 'mutation decision' &&
	pass "bootstrap's Next: output names the mutation decision" ||
	fail "bootstrap's Next: output never names the mutation decision (issue #85)"
# The design brief (PRD #107, ticket #113): the same list names the other
# day-one decision, so the shape of the system is chosen out loud before the
# first feature diff chooses it by accident.
printf '%s\n' "$T_OUT" | grep -qi 'design brief' &&
	pass "bootstrap's Next: output names the design brief" ||
	fail "bootstrap's Next: output never names the design brief (ticket #113)"
grep -q '^\*\*Mutation decision\*\*:' constitution/local-engineering.md.template &&
	pass "the engineering article template carries the mutation-decision anchor" ||
	fail "the engineering article template has no mutation-decision anchor line (issue #85)"

# The design brief (PRD #107, ticket #108): the same shape, three times over,
# for the architecture decisions nobody asked out loud before — a stamped
# article carries a labeled anchor per decision, each filled with a choice or
# an explicit "none" with the reason. A blank Architecture section is how a
# first feature diff picks an architecture by accident.
for anchor in 'Paradigm' 'Architectural style' 'Context map'; do
	grep -q "^\*\*$anchor\*\*:" constitution/local-engineering.md.template &&
		pass "the engineering article template carries the $anchor anchor" ||
		fail "the engineering article template has no '$anchor' anchor line (ticket #108)"
done

# The skills' neutral home (issue #97): canonical files live at
# .agents/skills/ — the vendor-neutral address the Agent Skills ecosystem
# reads — and .claude/skills/<name> is a committed per-skill symlink, the
# shape one harness's docs support. Both addresses must work in a produced
# project, or one family of tools goes blind.
if [ -f .agents/skills/tdd/SKILL.md ] && [ ! -L .agents/skills/tdd ]; then
	pass "the canonical skill home is real files at .agents/skills/"
else
	fail "no real skill at .agents/skills/tdd — the neutral home is missing (issue #97)"
fi
if [ -L .claude/skills/tdd ] && [ -f .claude/skills/tdd/SKILL.md ]; then
	pass ".claude/skills/tdd is a symlink that resolves — the harness bridge holds"
else
	fail ".claude/skills/tdd is not a resolving symlink — the harness bridge is broken (issue #97)"
fi
if [ -L .claude/skills/dogfood ] && [ -f .agents/skills/dogfood/SKILL.md ]; then
	pass "the accepted optional skill exists on both addresses"
else
	fail "the accepted optional skill is missing an address (issue #97)"
fi

grep -q "$PROJECT_NAME" AGENTS.md && pass "AGENTS.md carries the project name" ||
	fail "AGENTS.md was not stamped with the project name"
grep -q "$PROJECT_NAME" scripts/docs-conformance/local-vocabulary.mjs &&
	pass "local-vocabulary.mjs carries the project name" ||
	fail "local-vocabulary.mjs was not stamped"
[ "$(git config core.hooksPath)" = ".githooks" ] && pass "core.hooksPath is .githooks" ||
	fail "core.hooksPath is '$(git config core.hooksPath)', expected .githooks"

# Deliberately NOT `git add`-ed first: a just-bootstrapped project has committed
# nothing, and the gate must see the new AGENTS.md anyway.
expect_exit 0 "check.sh passes on the bootstrapped project" -- sh scripts/check.sh
# Read from VERSION, never pinned by hand: a literal here is one more copy to
# re-type at every release, and this suite has caught itself on exactly that.
expect_said "shared-layer $(sed -n 's/^shared-layer: *//p' "$KIT/VERSION")"
if [ "$HAVE_NODE" = 1 ]; then
	expect_said "engine: docs harness"
else
	expect_said "engine: fallback"
fi

save_good

# ---------------------------------------------------------------------------
banner "2b. The three entry points — one manual, two shims that stay shims"
# ---------------------------------------------------------------------------
# AGENTS.md is the manual. CLAUDE.md and GEMINI.md exist so a tool that looks for
# its own filename finds the same rules — which is only true while they contain
# nothing but the import. The claim has two halves and both are checked here:
# the files are there, and they are PURE.
assert_file "AGENTS.md"
assert_file "CLAUDE.md"
assert_file "GEMINI.md"

# Purity, stated as the gate states it: dropping blanks, a shim holds exactly one
# `@AGENTS.md` line and at most one comment line. Anything else is a rule living
# in a tool-specific file, which is the whole failure mode.
for shim in CLAUDE.md GEMINI.md; do
	imports=$(grep -c '^@AGENTS\.md$' "$shim")
	other=$(grep -v '^[[:space:]]*$' "$shim" | grep -vc -e '^@AGENTS\.md$' -e '^<!--.*-->$')
	if [ "$imports" = 1 ] && [ "$other" = 0 ]; then
		pass "$shim is a pure shim (one @AGENTS.md import, no rules of its own)"
	else
		fail "$shim is not a pure shim — $imports import line(s), $other other line(s)"
		sed 's/^/        | /' "$shim"
	fi
done

# RED — a shim that grows a rule. Only the harness sees this: it is a content
# rule, and the POSIX fallback says in its own NOTICE that it does not check it.
if [ "$HAVE_NODE" = 1 ]; then
	printf '\n## Extra rule\n\nAlways squash before merging.\n' >>CLAUDE.md
	expect_exit 1 "check.sh rejects a shim that has grown content" -- sh scripts/check.sh
	expect_said "shim-invalid"
	expect_said "CLAUDE.md"
	restore_good
	expect_exit 0 "check.sh is green again once the shim is pure" -- sh scripts/check.sh

	# And a deleted shim, which is the other half of the same claim: that tool
	# now loads no manual at all.
	mv GEMINI.md "$SCRATCH/GEMINI.md.moved"
	expect_exit 1 "check.sh rejects a missing shim" -- sh scripts/check.sh
	expect_said "shim-invalid"
	expect_said "GEMINI.md"
	mv "$SCRATCH/GEMINI.md.moved" GEMINI.md
else
	skip "shim integrity (no node — the fallback's NOTICE says it cannot see this)"
fi

# RED — the manual itself renamed away. This one is POSIX, so it holds with or
# without node: a project whose shims point at nothing is broken whichever
# engine is available.
mv AGENTS.md "$SCRATCH/AGENTS.md.moved"
expect_exit 1 "check.sh rejects a deleted AGENTS.md" -- sh scripts/check.sh
expect_said "root-manual-missing"
mv "$SCRATCH/AGENTS.md.moved" AGENTS.md
expect_exit 0 "check.sh is green again once the manual is back" -- sh scripts/check.sh

# ---------------------------------------------------------------------------
banner "3. Idempotency — bootstrap refuses a second run"
# ---------------------------------------------------------------------------
cp "$KIT/bootstrap.sh" bootstrap.sh
expect_exit 1 "second bootstrap is refused" -- sh bootstrap.sh "Other Name"
expect_said "already exists"
rm -f bootstrap.sh

# ---------------------------------------------------------------------------
banner "4. GREEN — the gate's own tests pass inside the project"
# ---------------------------------------------------------------------------
# The gate is code, and code with no test that can fail is a claim, not a check
# (shared invariant §3). These fixture tests ship with the project precisely so
# a local rule change can be tested the same way.
if [ "$HAVE_NODE" = 1 ]; then
	# The reporter is named, not defaulted. Before node 23 the default test
	# reporter depended on the terminal — `spec` on a TTY, `tap` otherwise —
	# and v23.0.0 made the non-TTY default `spec` too. This suite captures the
	# output, so under 20 and 22 it read TAP's `# fail 0` and under 23+ it read
	# spec's `ℹ fail 0`. An assertion on the default's output is an assertion
	# on the developer's node version, and on whether stdout was a terminal —
	# the same trap as tag.sort in docs-demo, one tool over. Pinned to TAP so
	# the line means the same thing everywhere.
	expect_exit 0 "harness fixture tests pass" -- \
		node --test --test-reporter=tap scripts/docs-conformance/test/claude-md-refs.test.mjs
	expect_said "# fail 0"
else
	skip "harness fixture tests (no node)"
fi

# ---------------------------------------------------------------------------
banner "4b. The skills — the manual's command map, checked both ways"
# ---------------------------------------------------------------------------
# The skills are the one part of the kit that is COPIED, not stamped: nothing
# personalizes them, so they have to read correctly in a project nobody
# personalized. Three claims, and each is checkable:
#
#   (a) they survived bootstrap and carry no unstamped mark;
#   (b) every /command in the manual resolves to a skill on disk;
#   (c) every skill shipped is named by the manual — no orphans.
#
# (b) is the direction the docs gate already enforces, so the positive form here
# would be redundant on its own — that is why the step ends by deleting a skill
# and watching the gate go red. A check that has never failed is a claim.
assert_file ".claude/skills/LICENSE-mattpocock-skills.md"
assert_file ".claude/skills/tdd/SKILL.md"
assert_file "scripts/worktree-cleanup.sh"

# (a) The gate's placeholder rule covers the whole tree; this narrows the report
# to the skills, because "a mark leaked into a skill" and "a mark leaked into
# the manual" have completely different causes.
if grep -rq "$mark_re" .claude/skills 2>/dev/null; then
	fail "a skill carries an unstamped placeholder — skills are copied, never stamped"
	grep -rn "$mark_re" .claude/skills | sed 's/^/        | /'
else
	pass "no skill carries an unstamped placeholder"
fi

# Commands as the harness reads them: code spans outside fences, split into
# words, keeping the tokens that OPEN with a slash command. The fence rule is
# scripts/requirement.lib.sh's, which tests/lib.sh sources (#557).
manual_commands() {
	fence_strip AGENTS.md |
		grep -o '`[^`]*`' | tr -d '`' | tr ' \t' '\n\n' |
		grep '^[([{"]*/[a-z]' | grep -o '/[a-z][a-z0-9-]*' | sort -u
}

# Harness built-ins, mirroring claudeMdRefs.ignoreCommands in config.mjs. They
# are real commands that are deliberately not repo skills.
is_ignored() {
	case "$1" in
	/loop | /security-review | /review | /init) return 0 ;;
	esac
	return 1
}

resolved=0
for cmd in $(manual_commands); do
	is_ignored "$cmd" && continue
	if [ -f ".claude/skills/${cmd#/}/SKILL.md" ]; then
		resolved=$((resolved + 1))
	else
		fail "AGENTS.md references $cmd but .claude/skills/${cmd#/}/SKILL.md does not exist"
	fi
done
# The manual-side floor is the shipped roster itself, derived from disk rather
# than hand-maintained: a new skill widens it on arrival. Deriving BOTH sides
# means a hunk deleting a skill dir together with its manual row shrinks them
# in lockstep, so the roster keeps its own explicit minimum below — the one
# count that must move deliberately, on add or remove, never from drift.
# (This fixture was bootstrapped with `--with-dogfood` above, so the optional
# skill is part of the set the manual must map.)
shipped=0
for d in .claude/skills/*/; do
	[ -f "$d/SKILL.md" ] && shipped=$((shipped + 1))
done
# README's prose count of the skills is checked by nothing else; hold the
# number word to the shipped roster (the manual-side floor is below).
case "$shipped" in
15) roster_word=fifteen ;; 16) roster_word=sixteen ;; 17) roster_word=seventeen ;;
18) roster_word=eighteen ;; 19) roster_word=nineteen ;; 20) roster_word=twenty ;;
*) roster_word="" ;;
esac
if [ -z "$roster_word" ]; then
	fail "$shipped skills shipped — extend the roster number words in this check"
elif grep -q "holds $roster_word skills" "$KIT/README.md"; then
	pass "README says the kit holds $roster_word skills, matching the $shipped shipped"
else
	fail "README's skill count does not say $roster_word ($shipped shipped): $(grep -o 'holds [a-z]* skills' "$KIT/README.md")"
fi
[ "$shipped" -ge 17 ] ||
	fail "skill roster shrank to $shipped — deleting a skill must lower this floor deliberately"
[ "$resolved" -ge "$shipped" ] &&
	pass "all $resolved slash commands in AGENTS.md resolve to a skill (shipped roster: $shipped)" ||
	fail "only $resolved commands resolved of a $shipped-skill roster — the manual should map the whole chain"

# (c) The other direction. An unreferenced skill is the article-unreferenced
# problem one layer down: nothing points at it, so nobody loads it, so it rots.
orphans=0
for d in .claude/skills/*/; do
	[ -f "$d/SKILL.md" ] || continue
	name=$(basename "$d")
	manual_commands | grep -qx "/$name" || {
		fail ".claude/skills/$name ships but AGENTS.md never names /$name"
		orphans=$((orphans + 1))
	}
done
[ "$orphans" = 0 ] && pass "no orphaned skills — every shipped skill is on the map"

# RED — pull one skill out and watch the gate report it. Only the harness can
# see this: resolving a command needs command-span parsing, which the POSIX
# fallback deliberately does not do (it says so in its NOTICE).
if [ "$HAVE_NODE" = 1 ]; then
	# BOTH addresses: since the legacy fallback, a skill present at either one
	# resolves — which is the point — so only removing canonical AND bridge
	# makes the row truly dead. (Moving just the symlink used to be enough,
	# and the fallback correctly made that stop failing.)
	mv .agents/skills/tdd "$SCRATCH/tdd.skill"
	mv .claude/skills/tdd "$SCRATCH/tdd.bridge"
	expect_exit 1 "check.sh rejects the manual's now-dead /tdd row" -- sh scripts/check.sh
	expect_said "skill-missing"
	expect_said "/tdd"
	mv "$SCRATCH/tdd.skill" .agents/skills/tdd
	mv "$SCRATCH/tdd.bridge" .claude/skills/tdd
	expect_exit 0 "check.sh is green again once the skill is back" -- sh scripts/check.sh
else
	skip "deleted-skill detection (no node)"
fi

# ---------------------------------------------------------------------------
banner "5. GREEN — a real push through the real pre-push hook"
# ---------------------------------------------------------------------------
git add -A
git commit -q -m "chore: bootstrap from agentic-sdlc"
expect_exit 0 "git push succeeds (hook ran the gate and it passed)" -- git push -q origin main
expect_exit 0 "the pre-push hook is executable" -- test -x .githooks/pre-push

# ---------------------------------------------------------------------------
banner "6. RED — an unstamped placeholder fails the gate and blocks the push"
# ---------------------------------------------------------------------------
printf '\nOwner: %s\n' "$(mark PROJECT_OWNER)" >>AGENTS.md
expect_exit 1 "check.sh rejects the surviving placeholder" -- sh scripts/check.sh
expect_said "placeholder-unstamped"

git add -A
git commit -q -m "docs: add an owner line (with an unstamped placeholder)"
expect_exit 1 "git push is BLOCKED by the hook" -- git push origin main
expect_said "pre-push: docs gate failed"

restore_good
git add -A
git commit -q -m "revert: drop the unstamped owner line"

# ---------------------------------------------------------------------------
banner "7. RED — a deleted shared-layer file fails the gate"
# ---------------------------------------------------------------------------
rm -f constitution/shared-invariants.md
expect_exit 1 "check.sh rejects the missing shared-layer file" -- sh scripts/check.sh
expect_said "shared-layer-missing"
# The root manual points at it, so the reference check catches the same deletion
# from the other side — whichever engine is running.
expect_said "path-missing"
restore_good

# ---------------------------------------------------------------------------
banner "8. RED — a planted STALE PATH fails the real validator"
# ---------------------------------------------------------------------------
# This is the failure the K0 stopgap could only approximate. The reference now
# goes through claude-md-refs: whole-code-span matching, configured path roots,
# and a violation that names the validator and the rule.
printf '\nThe onboarding guide is `docs/ghost-guide.md`.\n' >>AGENTS.md
expect_exit 1 "check.sh rejects the stale path reference" -- sh scripts/check.sh
expect_said "ghost-guide"
if [ "$HAVE_NODE" = 1 ]; then
	expect_said "claude-md-refs"
	expect_said "path-missing"
fi
restore_good

# ---------------------------------------------------------------------------
banner "9. RED — a planted STALE SLASH COMMAND fails the real validator"
# ---------------------------------------------------------------------------
# Not reachable by the POSIX fallback at all: it needs command-span parsing and
# skill-directory resolution. This is the coverage the harness buys.
if [ "$HAVE_NODE" = 1 ]; then
	printf '\nWhen finished, run `/ghost-command` to wrap up.\n' >>AGENTS.md
	expect_exit 1 "check.sh rejects the dead slash command" -- sh scripts/check.sh
	expect_said "skill-missing"
	expect_said "ghost-command"
	restore_good
else
	skip "stale slash command (no node)"
fi

# ---------------------------------------------------------------------------
banner "10. RED — the project's own name leaks into the shared article"
# ---------------------------------------------------------------------------
# The shared layer's only job is to be copyable verbatim. bootstrap seeded
# local-vocabulary.mjs with this project's name, so the guard is armed on day 1.
if [ "$HAVE_NODE" = 1 ]; then
	printf '\nThis rule exists because %s needed it.\n' "$PROJECT_NAME" >>constitution/shared-invariants.md
	expect_exit 1 "check.sh rejects the portability leak" -- sh scripts/check.sh
	expect_said "portability-leak"
	expect_said "product-name"
	restore_good
else
	skip "portability leak (no node)"
fi

# ---------------------------------------------------------------------------
banner "11. RED then GREEN — an unreachable article, and the documented fix"
# ---------------------------------------------------------------------------
# An article the root never points at is dead text: it binds nobody and drifts
# unnoticed. The fix is the one the hint names — add the pointer.
if [ "$HAVE_NODE" = 1 ]; then
	printf '# Local notes\n\nSomething binding.\n' >constitution/local-notes.md
	expect_exit 1 "check.sh rejects the unreachable article" -- sh scripts/check.sh
	expect_said "article-unreferenced"

	printf '\nLocal notes live in `constitution/local-notes.md`.\n' >>AGENTS.md
	expect_exit 0 "check.sh passes once the root points at it" -- sh scripts/check.sh
	restore_good
else
	skip "unreachable article (no node)"
fi

# ---------------------------------------------------------------------------
banner "12. The POSIX fallback — green without node, and honest about it"
# ---------------------------------------------------------------------------
# A project that has not chosen a toolchain still inherits a working gate. What
# it must NOT inherit is a false sense of coverage, so the fallback says what it
# cannot see — and this step proves that claim in both directions.
expect_exit 0 "fallback passes on the clean tree" -- env DOCS_CHECK_NO_NODE=1 sh scripts/check.sh
expect_said "reduced coverage"
expect_said "engine: fallback"

printf '\nThe onboarding guide is `docs/ghost-guide.md`.\n' >>AGENTS.md
expect_exit 1 "fallback still catches a stale repo path" -- env DOCS_CHECK_NO_NODE=1 sh scripts/check.sh
expect_said "ghost-guide"
restore_good

printf '\nThis rule exists because %s needed it.\n' "$PROJECT_NAME" >>constitution/shared-invariants.md
expect_exit 0 "fallback does NOT catch the portability leak" -- env DOCS_CHECK_NO_NODE=1 sh scripts/check.sh
expect_unsaid "portability-leak"
restore_good

# ---------------------------------------------------------------------------
banner "12b. RED then GREEN — a living requirement no test names (process/R14)"
# ---------------------------------------------------------------------------
# A fresh bootstrap carries the living-spec check and no living spec of the
# kit's — only the docs/specs/ starter, a README that explains the format and
# holds no requirement (#533), so the gate above was green on it in both
# engines. The README is no area file: its examples sit in fences and its name
# is no area token, so neither engine reads a requirement from it. The first
# requirement the project writes is held to its suite from that moment: the
# full gate runs the harness's validator, the forced fallback its twin.
assert_file "docs/specs/README.md"
# A fresh project holds only the kit's skills, each declaring its tools, so the
# stamped policy keeps the missing-allowed-tools rule failing (process/R30).
assert_file_has scripts/docs-conformance/config.mjs '  missingAllowedTools: "violation",' \
	"a new project gets the missing-allowed-tools rule failing, not advisory"
for w in '### ADDED' '### MODIFIED' '### REMOVED' '~~R<n>.~~ Removed by #<PRD>: <why>' 'docs/specs/<area>.md' '<area>/R<n>'; do
	assert_file_has docs/specs/README.md "$w" "the starter explains the living spec (#533)"
done
specs_now=$(ls docs/specs)
[ "$specs_now" = "README.md" ] && pass "the starter is the README alone — no living spec of the kit's (process/R14)" ||
	fail "docs/specs holds more than the starter README: $specs_now"
expect_exit 0 "the starter alone passes the forced fallback's twin (#533)" -- env DOCS_CHECK_NO_NODE=1 sh scripts/check.sh
printf '# Signup\n\nR1. WHEN a visitor signs up, the system SHALL send one confirmation.\n' >docs/specs/signup.md
expect_exit 1 "check.sh rejects a living requirement no test names" -- sh scripts/check.sh
expect_said "living-spec-untested"
expect_said "docs/specs/signup.md"
expect_said "signup/R1"
expect_exit 1 "so does the fallback, without node" -- env DOCS_CHECK_NO_NODE=1 sh scripts/check.sh
expect_said "signup/R1 is named by no test"
mkdir -p tests
printf '#!/bin/sh\n# signup/R1: one confirmation per signup\n' >tests/signup.test.sh
expect_exit 0 "check.sh passes once a test names it" -- sh scripts/check.sh
expect_exit 0 "and so does the fallback" -- env DOCS_CHECK_NO_NODE=1 sh scripts/check.sh
# A REMOVED delta leaves a tombstone in place of the line (process/R11): it
# keeps the id from reuse and is no requirement line, so neither engine asks a
# test to name it.
printf '~~R2.~~ Removed by #12: folded into signup/R1.\n' >>docs/specs/signup.md
expect_exit 0 "a tombstone needs no test — check.sh (#533)" -- sh scripts/check.sh
expect_exit 0 "a tombstone needs no test — the fallback's twin (#533)" -- env DOCS_CHECK_NO_NODE=1 sh scripts/check.sh
rm -f docs/specs/signup.md tests/signup.test.sh
rmdir tests 2>/dev/null || :

# ---------------------------------------------------------------------------
banner "13. The bypass is real, and loud"
# ---------------------------------------------------------------------------
printf '\nOwner: %s\n' "$(mark PROJECT_OWNER)" >>AGENTS.md
git add -A
git commit -q --allow-empty -m "docs: reintroduce the bad line to test the bypass"
out=$(PUSH_WITHOUT_DOCS=1 git push origin main 2>&1)
status=$?
if [ "$status" = 0 ]; then
	pass "PUSH_WITHOUT_DOCS=1 lets the push through (exit 0)"
else
	fail "bypass did not work — exit $status"
	printf '%s\n' "$out" | sed 's/^/        | /'
fi
T_OUT=$out T_ERR=
expect_said "BYPASSED"

# ---------------------------------------------------------------------------
banner "14. The README names every suite a contributor is asked to run"
# ---------------------------------------------------------------------------
# This list went stale silently: four suites shipped without being added, and
# nothing noticed until someone read the two lists side by side. A contributor
# who runs what the README says and pushes a red branch was failed by the
# README, not by their own carelessness. tests/lib.sh is a helper, not a suite.
missing_from_readme=""
for suite in "$KIT"/tests/*.sh; do
	base=${suite##*/}
	[ "$base" = "lib.sh" ] && continue
	grep -qF "tests/$base" "$KIT/README.md" || missing_from_readme="$missing_from_readme $base"
done
if [ -z "$missing_from_readme" ]; then
	pass "every suite in tests/ is named in the README"
else
	fail "the README does not name:$missing_from_readme"
fi

# ---------------------------------------------------------------------------
banner "Result"
# ---------------------------------------------------------------------------
if [ "$failures" = 0 ]; then
	echo "  ALL GREEN — the kit walks."
	exit 0
fi
echo "  $failures assertion(s) failed."
exit 1
