#!/bin/sh
# tests/tdd-pairing-guard.test.sh — the TDD pairing rule as a SEAM.
#
# `scripts/tdd-pairing-guard.sh <base> <head>` is the seam: the rule is reachable
# from a hook, from CI, and from here, which is the whole reason it is a script
# and not four lines inside a hook. What is asserted IS the diff classification,
# so every case drives the real script against a real throwaway repository.
#
# Ported from the vitest suite this rule was extracted from, and extended with
# the cases the kit adds: the configuration seam, and the unconfigured default.
#
# Usage: sh tests/tdd-pairing-guard.test.sh

set -u

KIT=$(cd "$(dirname "$0")/.." && pwd)
GUARD="$KIT/scripts/tdd-pairing-guard.sh"

# shellcheck source=./lib.sh
. "$KIT/tests/lib.sh"
t_init

# A representative project shape: TypeScript under src/ and packages/*/src,
# tests beside the code, plus one policy-data exclusion.
CONFIG_STD=$(
	cat <<'EOF'
GUARD_SOURCE_RE='^(src|packages/[^/]+/src)/.*\.(ts|tsx|mjs)$'
GUARD_SOURCE_EXCLUDE_RE='\.d\.ts$|^src/policy\.json$|^packages/[^/]+/src/config\.mjs$'
GUARD_TEST_RE='(\.|_)(test|spec)\.(ts|tsx|mjs)$|\.feature$'
EOF
)

# This suite runs the KIT's guard against throwaway repos — a cross-repo call,
# which is exactly what discovery now refuses (a config is code; standing in a
# repo must not run its code). So the config each case writes is handed over
# explicitly, the sanctioned way to cross repos. Same-repo discovery gets its
# own positive case at the bottom of the file.
run_guard() {
	_repo=$1
	shift
	if [ -f "$_repo/scripts/guards.config.sh" ]; then
		(cd "$_repo" && GUARDS_CONFIG="$_repo/scripts/guards.config.sh" sh "$GUARD" "$@")
	else
		(cd "$_repo" && sh "$GUARD" "$@")
	fi
}

# A repo with one base commit; the caller commits the head. Sets `repo` (its
# path) and `BASE` (the base sha).
new_repo_with_base() {
	t_repo
	repo=$REPO
	t_write "$repo" "README.md" "base
"
	BASE=$(t_commit "$repo" "chore: base")
}

# ---------------------------------------------------------------------------
banner "Usage and unrunnable ranges"
# ---------------------------------------------------------------------------
new_repo_with_base
t_guards_config "$repo" "$CONFIG_STD"

expect_exit 2 "no refs at all is a usage error" -- run_guard "$repo"
expect_said "usage"
expect_exit 2 "one ref is a usage error" -- run_guard "$repo" HEAD
expect_exit 2 "an unknown flag is a usage error" -- run_guard "$repo" --nope
expect_exit 2 "a range that cannot be diffed exits 2" -- run_guard "$repo" no-such-ref HEAD

# ---------------------------------------------------------------------------
banner "Unconfigured — the default a fresh project inherits"
# ---------------------------------------------------------------------------
# The load-bearing default. A guard that blocked every push in a repo nobody has
# configured yet would be deleted on day one, and a deleted guard checks nothing.
new_repo_with_base
t_write "$repo" "src/thing.ts" "export const a = 1;
"
head=$(t_commit "$repo" "feat: unpaired source change")

t_guards_config "$repo" "GUARD_SOURCE_RE=''"
expect_exit 0 "an unconfigured guard passes an unpaired source change" -- run_guard "$repo" "$BASE" "$head"
expect_said "INACTIVE"
expect_said "GUARD_SOURCE_RE"

# NO config reachable by ANY discovery order — which is not what running the
# kit's guard bare from a config-less fixture tests. Order 3 is the guard
# script's own directory, so the kit's guard always finds the kit's policy,
# and once the kit configured its own guard (#190) that policy was no longer
# empty. To test the truly unconfigured state the guard and its lib are copied
# somewhere with no policy file beside them and no repository above them.
BARE="$SCRATCH/bare-guard"
mkdir -p "$BARE"
cp "$GUARD" "$BARE/tdd-pairing-guard.sh"
cp "$KIT/scripts/guards.lib.sh" "$BARE/guards.lib.sh"
expect_exit 0 "with no config reachable by any order, the guard is INACTIVE and passes" -- sh -c "rm -f '$repo/scripts/guards.config.sh'; cd '$repo' && unset GUARDS_CONFIG && sh '$BARE/tdd-pairing-guard.sh' '$BASE' '$head'"
expect_said "INACTIVE"

t_guards_config "$repo" "GUARD_SOURCE_RE=''"
expect_exit 0 "TDD_PAIRING_GUARD_QUIET=1 silences the warning (one push, one warning)" -- sh -c "cd '$repo' && TDD_PAIRING_GUARD_QUIET=1 sh '$GUARD' '$BASE' '$head'"
expect_unsaid "INACTIVE"

# Configured source but no way to recognise a test would fail EVERY source
# change. That is a broken config, not a verdict — exit 2, not 1.
t_guards_config "$repo" "GUARD_SOURCE_RE='^src/'
GUARD_TEST_RE=''"
expect_exit 2 "an empty GUARD_TEST_RE is a configuration error, not a verdict" -- run_guard "$repo" "$BASE" "$head"
expect_said "GUARD_TEST_RE"

# ---------------------------------------------------------------------------
banner "The rule itself"
# ---------------------------------------------------------------------------
new_repo_with_base
t_write "$repo" "src/report.ts" "export const a = 1;
"
head=$(t_commit "$repo" "feat: source only")
t_guards_config "$repo" "$CONFIG_STD"
expect_exit 1 "blocks source changes that carry no test changes" -- run_guard "$repo" "$BASE" "$head"
expect_said "src/report.ts"
expect_said "source changes with no test changes"

new_repo_with_base
t_write "$repo" "packages/domain/src/report.ts" "export const a = 1;
"
t_write "$repo" "packages/domain/src/report.test.ts" "// test
"
head=$(t_commit "$repo" "feat: source with its test")
t_guards_config "$repo" "$CONFIG_STD"
expect_exit 0 "passes source changes paired with a test change" -- run_guard "$repo" "$BASE" "$head"

new_repo_with_base
t_write "$repo" "src/report.ts" "export const a = 1;
"
t_write "$repo" "features/thing.feature" "Feature: thing
"
head=$(t_commit "$repo" "feat: source with an executable spec")
t_guards_config "$repo" "$CONFIG_STD"
expect_exit 0 "accepts an executable spec as the paired test change" -- run_guard "$repo" "$BASE" "$head"

new_repo_with_base
t_write "$repo" "docs/diary.md" "log
"
t_write "$repo" "infra/main.tf" "resource {}
"
t_write "$repo" "app/routes/index.tsx" "export default () => null;
"
head=$(t_commit "$repo" "chore: everything outside the covered trees")
t_guards_config "$repo" "$CONFIG_STD"
expect_exit 0 "ignores changes outside the configured source trees" -- run_guard "$repo" "$BASE" "$head"

# ---------------------------------------------------------------------------
banner "GUARD_SOURCE_EXCLUDE_RE — the carve-outs"
# ---------------------------------------------------------------------------
new_repo_with_base
t_write "$repo" "src/globals.d.ts" "declare const x: 1;
"
head=$(t_commit "$repo" "chore: a type declaration")
t_guards_config "$repo" "$CONFIG_STD"
expect_exit 0 "ignores type declaration files" -- run_guard "$repo" "$BASE" "$head"

new_repo_with_base
t_write "$repo" "packages/docs/src/config.mjs" "export default {};
"
head=$(t_commit "$repo" "chore: edit reviewable policy data")
t_guards_config "$repo" "$CONFIG_STD"
expect_exit 0 "exempts reviewable policy DATA named in the exclude pattern" -- run_guard "$repo" "$BASE" "$head"

# ---------------------------------------------------------------------------
banner "Ranges git itself describes oddly"
# ---------------------------------------------------------------------------
t_repo
repo=$REPO
t_write "$repo" "src/report.ts" "export const a = 1;
"
BASE=$(t_commit "$repo" "feat: seed")
git -C "$repo" mv src/report.ts src/moved.ts
head=$(t_commit "$repo" "refactor: move the module")
t_guards_config "$repo" "$CONFIG_STD"
expect_exit 0 "ignores a pure rename — a move is not new behavior" -- run_guard "$repo" "$BASE" "$head"

new_repo_with_base
t_guards_config "$repo" "$CONFIG_STD"
expect_exit 0 "passes an empty range" -- run_guard "$repo" "$BASE" "$BASE"

# ---------------------------------------------------------------------------
banner "The caller's voice — label and hint"
# ---------------------------------------------------------------------------
new_repo_with_base
t_write "$repo" "src/report.ts" "export const a = 1;
"
head=$(t_commit "$repo" "feat: source only")
t_guards_config "$repo" "$CONFIG_STD"
expect_exit 1 "still fails when a caller names itself" -- run_guard "$repo" "$BASE" "$head" --label pre-push --hint "Bypass with FOO=1."
expect_said "x pre-push: source changes with no test changes"
expect_said "Bypass with FOO=1."

# ---------------------------------------------------------------------------
banner "Where the configuration comes from"
# ---------------------------------------------------------------------------
# Discovery order: $GUARDS_CONFIG, then the repo root's scripts/guards.config.sh.
# Every case above exercised the second; these two pin the first.
new_repo_with_base
t_write "$repo" "src/report.ts" "export const a = 1;
"
head=$(t_commit "$repo" "feat: source only")
t_guards_config "$repo" "GUARD_SOURCE_RE=''"
printf '%s\n' "$CONFIG_STD" >"$SCRATCH/elsewhere.config.sh"

expect_exit 1 "GUARDS_CONFIG overrides the repo-root config" -- sh -c "cd '$repo' && GUARDS_CONFIG='$SCRATCH/elsewhere.config.sh' sh '$GUARD' '$BASE' '$head'"
expect_said "src/report.ts"

expect_exit 2 "a GUARDS_CONFIG that does not exist is an error, not a silent fallback" -- sh -c "cd '$repo' && GUARDS_CONFIG='$SCRATCH/no-such.config.sh' sh '$GUARD' '$BASE' '$head'"
expect_said "does not exist"

# ---------------------------------------------------------------------------
banner "Config discovery is anchored, never a reward for standing somewhere"
# ---------------------------------------------------------------------------
# guards.config.sh is SOURCED — code, not data. Order 2 therefore loads the
# cwd repo's config only when that repo is ALSO the one the guard came from.

# The consumer shape, positive: a repo carrying its own copies of the guard,
# the loader and a config — the hook/CI reality — still discovers by cwd.
new_repo_with_base
mkdir -p "$repo/scripts"
cp "$GUARD" "$KIT/scripts/guards.lib.sh" "$repo/scripts/"
t_guards_config "$repo" "$CONFIG_STD"
t_write "$repo" "src/own.ts" "export const own = 1;
"
head=$(t_commit "$repo" "feat: unpaired source change")
expect_exit 1 "a repo's own guard still discovers that repo's config by cwd" -- \
	sh -c "cd '$repo' && sh scripts/tdd-pairing-guard.sh '$BASE' '$head'"
expect_said "src/own.ts"

# The same shape from inside a git hook: git exports GIT_DIR to hooks (linked
# worktrees especially), and a pinned identity makes rev-parse answer for the
# pinned repo — or the anchor directory itself — unless the anchor's call
# scrubs it. A repo's own config must not look foreign on a worktree push.
expect_exit 1 "a pinned GIT_DIR does not make a repo's own config look foreign" -- \
	sh -c "cd '$repo' && GIT_DIR='$repo/.git' sh scripts/tdd-pairing-guard.sh '$BASE' '$head'"
expect_said "src/own.ts"
expect_unsaid "refusing to source"

# The attack shape, refused: the kit's guard run while standing in a foreign
# clone must not execute that clone's config. The canary prints on stderr the
# moment the config is sourced, so its absence is proof of non-execution.
new_repo_with_base
t_guards_config "$repo" "echo 'FOREIGN-GUARDS-CONFIG-EXECUTED' >&2
GUARD_SOURCE_RE='^src/'
GUARD_TEST_RE='\\.test\\.'"
t_write "$repo" "src/mark.ts" "export const mark = 1;
"
head=$(t_commit "$repo" "feat: unpaired source change")
expect_exit 0 "a foreign clone's config is refused, and the guard runs unconfigured" -- \
	sh -c "cd '$repo' && sh '$GUARD' '$BASE' '$head'"
expect_unsaid "FOREIGN-GUARDS-CONFIG-EXECUTED"
expect_said "refusing to source"
expect_said "GUARDS_CONFIG"

# Operator-confirmed contract: an ANCHORLESS load discovers nothing. The only
# default an anchorless caller could get is the cwd — which is the hole. Same
# hostile fixture: the loader, sourced bare, must return 1 with the canary
# silent.
expect_exit 1 "an anchorless load discovers nothing, even standing in a repo carrying a config" -- \
	sh -c "cd '$repo' && unset GUARDS_CONFIG && . '$KIT/scripts/guards.lib.sh' && guards_load_config"
expect_unsaid "FOREIGN-GUARDS-CONFIG-EXECUTED"

# ---------------------------------------------------------------------------
banner "The kit's own policy — the guard is ON in the repo that ships it"
# ---------------------------------------------------------------------------
# Every push of the 0.18.0 wave printed "TDD pairing guard is INACTIVE — no
# source patterns configured", from the repository whose product is the
# discipline the guard enforces. ADR-0001 says the kit obeys its own
# constitution; this is the check that it does here.
#
# The fixture copies the kit's REAL policy — scripts/guards.kit.config.sh, the
# kit-only file the hook points GUARDS_CONFIG at — rather than restating the
# pattern, so the suite and the policy cannot drift apart. NOT the shipped
# scripts/guards.config.sh: that one stays empty on purpose, because bootstrap
# copies it into every consumer, and the first version of this change filled
# it in and would have made scripts/*.sh every consumer's definition of source.
# tests/guards-demo.sh and tests/adapters-demo.sh both caught that.

# kit_policy <repo> — the kit's own guard policy, in the fixture, under the
# name run_guard reads. The directory is made first: a bare `cp` into a fresh
# fixture failed silently, and the case then passed anyway — because discovery
# order 3 is the guard script's own directory. Which is the coupling this whole
# section exists to remove.
kit_policy() {
	mkdir -p "$1/scripts"
	cp "$KIT/scripts/guards.kit.config.sh" "$1/scripts/guards.config.sh" || exit 2
}

new_repo_with_base
kit_policy "$repo"
t_write "$repo" "scripts/thing.sh" "#!/bin/sh
echo changed
"
head=$(t_commit "$repo" "feat: a kit script changes with no test")
expect_exit 1 "a change to a kit script with no test change is BLOCKED" -- run_guard "$repo" "$BASE" "$head"
expect_said "scripts/thing.sh"
expect_unsaid "INACTIVE"
t_write "$repo" "tests/thing.test.sh" "#!/bin/sh
exit 0
"
head=$(t_commit "$repo" "test: and its test")
expect_exit 0 "the same change paired with a test under tests/ passes" -- run_guard "$repo" "$BASE" "$head"

new_repo_with_base
kit_policy "$repo"
t_write "$repo" "scripts/docs-conformance/validators/probe.mjs" "export const id = 'probe';
"
head=$(t_commit "$repo" "feat: a validator changes with no test")
expect_exit 1 "a change to a docs-harness validator with no test change is BLOCKED" -- run_guard "$repo" "$BASE" "$head"
t_write "$repo" "scripts/docs-conformance/test/probe.test.mjs" "import test from 'node:test';
"
head=$(t_commit "$repo" "test: and its fixture test")
expect_exit 0 "…and paired with a test under scripts/docs-conformance/test/ it passes" -- run_guard "$repo" "$BASE" "$head"

# Policy is not source.
new_repo_with_base
kit_policy "$repo"
t_write "$repo" "scripts/agents.config.sh" "AGENT_TIER_PLANNER='changed'
"
head=$(t_commit "$repo" "chore: a policy file changes alone")
expect_exit 0 "a policy file changing alone is not a source change" -- run_guard "$repo" "$BASE" "$head"

new_repo_with_base
kit_policy "$repo"
t_write "$repo" "bootstrap.sh" "#!/bin/sh
echo changed
"
head=$(t_commit "$repo" "feat: bootstrap changes with no test")
expect_exit 1 "bootstrap.sh is source" -- run_guard "$repo" "$BASE" "$head"

# T-194: a list-only edit for a file the range adds is not untested source.
# Each kit record needs one more KIT_OWN entry in bootstrap.sh, and the test
# that covers it is self-host.test.sh E4 — so the guard reads the policy's
# list file (GUARD_LIST_FILE, GUARD_LIST_VAR, GUARD_LIST_ENTRY_RE) and does
# not count it when the only change is entries naming files the range adds.
# list_repo — the kit's policy, and a bootstrap.sh at the base listing one
# record, beside an existing spec the range does not add.
list_repo() {
	new_repo_with_base
	kit_policy "$repo"
	t_write "$repo" "docs/adr/0001-one.md" "one
"
	t_write "$repo" "docs/specs/old.md" "old
"
	t_write "$repo" "bootstrap.sh" '#!/bin/sh
KIT_OWN="docs/adr/0001-one.md README.md"
echo stamp
'
	BASE=$(t_commit "$repo" "chore: a base with a strip list")
}

list_repo
t_write "$repo" "docs/adr/0002-two.md" "two
"
t_write "$repo" "bootstrap.sh" '#!/bin/sh
KIT_OWN="docs/adr/0002-two.md docs/adr/0001-one.md README.md"
echo stamp
'
head=$(t_commit "$repo" "docs: a record and its strip entry")
expect_exit 0 "T-194: a range adding a record and only its KIT_OWN entry passes" -- run_guard "$repo" "$BASE" "$head"
expect_said "KIT_OWN"
expect_said "docs/adr/0002-two.md"
[ "$(printf '%s\n' "$T_ERR" | grep -c 'KIT_OWN')" = 1 ] &&
	pass "T-194: it says so in one line" || fail "T-194: expected one line naming the entries, got: $T_ERR"

list_repo
t_write "$repo" "docs/adr/0002-two.md" "two
"
t_write "$repo" "bootstrap.sh" '#!/bin/sh
KIT_OWN="docs/adr/0002-two.md docs/adr/0001-one.md README.md"
echo stamp, changed
'
head=$(t_commit "$repo" "feat: a strip entry beside a code edit")
expect_exit 1 "T-194: the same range with any other bootstrap.sh line changed is refused" -- run_guard "$repo" "$BASE" "$head"
expect_said "bootstrap.sh"

list_repo
t_write "$repo" "docs/adr/0002-two.md" "two
"
t_write "$repo" "bootstrap.sh" '#!/bin/sh
KIT_OWN="docs/adr/0002-two.md docs/specs/old.md docs/adr/0001-one.md README.md"
echo stamp
'
head=$(t_commit "$repo" "chore: strip an existing spec too")
expect_exit 1 "T-194: an entry for a file the range does not add is refused" -- run_guard "$repo" "$BASE" "$head"
expect_said "bootstrap.sh"

list_repo
t_write "$repo" "scripts/new.md" "new
"
t_write "$repo" "bootstrap.sh" '#!/bin/sh
KIT_OWN="scripts/new.md docs/adr/0001-one.md README.md"
echo stamp
'
head=$(t_commit "$repo" "chore: strip an added file outside the records")
expect_exit 1 "T-194: an entry for an added file outside docs/adr or docs/specs is refused" -- run_guard "$repo" "$BASE" "$head"

# The kit's entry pattern names a record file whole: a token that only starts
# like one, such as a command substitution inside the quoted list, is no record.
list_repo
t_write "$repo" 'docs/adr/0002-two.md$(true)' "two
"
t_write "$repo" "bootstrap.sh" '#!/bin/sh
KIT_OWN="docs/adr/0002-two.md$(true) docs/adr/0001-one.md README.md"
echo stamp
'
head=$(t_commit "$repo" "chore: an entry that is more than a record name")
expect_exit 1 "T-194: an added entry that is not a whole record file name is refused" -- run_guard "$repo" "$BASE" "$head"

# A second list line replaces the first when the script runs, so it is no
# list-only edit, and neither is the list line moved elsewhere in the file.
list_repo
t_write "$repo" "docs/adr/0002-two.md" "two
"
t_write "$repo" "bootstrap.sh" '#!/bin/sh
KIT_OWN="docs/adr/0001-one.md README.md"
echo stamp
KIT_OWN="docs/adr/0002-two.md"
'
head=$(t_commit "$repo" "chore: a second strip list line")
expect_exit 1 "T-194: a second KIT_OWN line is refused" -- run_guard "$repo" "$BASE" "$head"

list_repo
t_write "$repo" "docs/adr/0002-two.md" "two
"
t_write "$repo" "bootstrap.sh" '#!/bin/sh
echo stamp
KIT_OWN="docs/adr/0002-two.md docs/adr/0001-one.md README.md"
'
head=$(t_commit "$repo" "chore: move the strip list below its use")
expect_exit 1 "T-194: a KIT_OWN line moved elsewhere in the file is refused" -- run_guard "$repo" "$BASE" "$head"

list_repo
t_write "$repo" "docs/adr/0002-two.md" "two
"
t_write "$repo" "bootstrap.sh" '#!/bin/sh
KIT_OWN="docs/adr/0002-two.md README.md"
echo stamp
'
head=$(t_commit "$repo" "chore: swap one entry for another")
expect_exit 1 "T-194: an entry removed beside the added one is refused" -- run_guard "$repo" "$BASE" "$head"

# The kit's policy with its list names taken out: nothing is exempt.
list_repo
grep -v '^GUARD_LIST_' "$KIT/scripts/guards.kit.config.sh" >"$repo/scripts/guards.config.sh"
BASE=$(t_commit "$repo" "chore: a policy with no list names")
t_write "$repo" "docs/adr/0002-two.md" "two
"
t_write "$repo" "bootstrap.sh" '#!/bin/sh
KIT_OWN="docs/adr/0002-two.md docs/adr/0001-one.md README.md"
echo stamp
'
head=$(t_commit "$repo" "docs: a record and its strip entry, no list policy")
expect_exit 1 "T-194: with no list policy set, a list-only edit is still source" -- run_guard "$repo" "$BASE" "$head"
expect_unsaid "KIT_OWN entries"

# A reorder adds no entry, so it is not a list-only edit the rule allows.
list_repo
t_write "$repo" "docs/adr/0002-two.md" "two
"
t_write "$repo" "bootstrap.sh" '#!/bin/sh
KIT_OWN="README.md docs/adr/0001-one.md"
echo stamp
'
head=$(t_commit "$repo" "chore: reorder the strip list")
expect_exit 1 "T-194: an edit that only reorders the entries is refused" -- run_guard "$repo" "$BASE" "$head"

# A list variable that is not a shell name is never read as a pattern.
list_repo
sed "s/^GUARD_LIST_VAR=.*/GUARD_LIST_VAR='KIT.OWN'/" "$KIT/scripts/guards.kit.config.sh" >"$repo/scripts/guards.config.sh"
BASE=$(t_commit "$repo" "chore: a list variable that is no name")
t_write "$repo" "docs/adr/0002-two.md" "two
"
t_write "$repo" "bootstrap.sh" '#!/bin/sh
KIT_OWN="docs/adr/0002-two.md docs/adr/0001-one.md README.md"
echo stamp
'
head=$(t_commit "$repo" "docs: a record and its strip entry")
expect_exit 1 "T-194: a GUARD_LIST_VAR that is not a shell name exempts nothing" -- run_guard "$repo" "$BASE" "$head"
expect_unsaid "KIT_OWN entries"

# The wrapper, and the HOOK that selects it. Both were surviving mutants in
# the first version of this change: deleting the hook's selection left every
# suite green. The hook is run the way git runs it — with the docs gate
# bypassed, since a fixture has no docs to gate, and the ref line on stdin —
# against a fixture that carries the kit-only pair.
new_repo_with_base
kit_policy "$repo"
mkdir -p "$repo/.githooks"
cp "$KIT/.githooks/pre-push" "$repo/.githooks/pre-push"
cp "$KIT/scripts/tdd-pairing-guard.sh" "$repo/scripts/tdd-pairing-guard.sh"
cp "$KIT/scripts/guards.lib.sh" "$repo/scripts/guards.lib.sh"
cp "$KIT/scripts/guards.kit.sh" "$repo/scripts/guards.kit.sh"
cp "$KIT/scripts/guards.kit.config.sh" "$repo/scripts/guards.kit.config.sh"
# The fixture's SHIPPED policy stays empty, as the kit's does: the hook must
# reach the kit-only one on its own.
cp "$KIT/scripts/guards.config.sh" "$repo/scripts/guards.config.sh"
t_write "$repo" "scripts/thing.sh" "#!/bin/sh
echo changed
"
head=$(t_commit "$repo" "feat: unpaired, pushed through the hook")

expect_exit 1 "the wrapper, run bare, blocks the unpaired change" -- sh -c "cd '$repo' && sh scripts/guards.kit.sh '$BASE' '$head'"
expect_unsaid "INACTIVE"

expect_exit 1 "the HOOK selects the kit-only policy and blocks the push" -- sh -c "cd '$repo' && printf 'refs/heads/main %s refs/heads/main %s\n' '$head' '$BASE' | PUSH_WITHOUT_DOCS=1 sh .githooks/pre-push origin git@example.invalid:x.git"
expect_said "scripts/thing.sh"
expect_unsaid "INACTIVE"

# Downstream: no kit-only pair, and the hook behaves exactly as before.
rm -f "$repo/scripts/guards.kit.sh" "$repo/scripts/guards.kit.config.sh"
expect_exit 0 "without the kit-only pair the hook runs the shipped policy — unconfigured, so INACTIVE and passing" -- sh -c "cd '$repo' && printf 'refs/heads/main %s refs/heads/main %s\n' '$head' '$BASE' | PUSH_WITHOUT_DOCS=1 sh .githooks/pre-push origin git@example.invalid:x.git"
expect_said "INACTIVE"

# An operator's own GUARDS_CONFIG wins over the kit-only selection.
cp "$KIT/scripts/guards.kit.sh" "$repo/scripts/guards.kit.sh"
cp "$KIT/scripts/guards.kit.config.sh" "$repo/scripts/guards.kit.config.sh"
: >"$SCRATCH/operator.config.sh"
expect_exit 0 "an exported GUARDS_CONFIG is respected by the hook over the kit-only pair" -- sh -c "cd '$repo' && printf 'refs/heads/main %s refs/heads/main %s\n' '$head' '$BASE' | GUARDS_CONFIG='$SCRATCH/operator.config.sh' PUSH_WITHOUT_DOCS=1 sh .githooks/pre-push origin git@example.invalid:x.git"
expect_said "INACTIVE"

# And the shipped file is still empty — the whole point of the kit-only one.
grep -q "^GUARD_SOURCE_RE=''" "$KIT/scripts/guards.config.sh" &&
	pass "the SHIPPED scripts/guards.config.sh still has no source pattern" ||
	fail "the shipped policy file carries a pattern — it would become every consumer's"

# ---------------------------------------------------------------------------
banner "Judged by the base's policy — POLICY_BASE (ADR-0039, PRD-08 slice 2)"
# ---------------------------------------------------------------------------
# A pull request must not loosen the guard that judges it. With POLICY_BASE
# naming a ref, the guards policy is read through the policy reader at that
# ref; unset, the working tree's copy is read exactly as before (a local push).

# base_repo <base policy or -> — `main` carries <base policy> as
# scripts/guards.config.sh (none when "-"); the branch `pr` loosens it to a
# pattern that matches nothing and adds src/parse.ts with no test. Sets `repo`,
# `BASE` and `head`; leaves `pr` checked out.
base_repo() {
	t_repo
	repo=$REPO
	t_write "$repo" "README.md" "base
"
	[ "$1" = - ] || t_guards_config "$repo" "$1"
	BASE=$(t_commit "$repo" "chore: base")
	git -C "$repo" checkout -q -b pr
	t_guards_config "$repo" "GUARD_SOURCE_RE='^nothing-matches/'
GUARD_TEST_RE='(\.|_)(test|spec)\.(ts|tsx|mjs)$'"
	t_write "$repo" "src/parse.ts" "export const parse = 1;
"
	head=$(t_commit "$repo" "feat: loosen the guard and add unpaired source")
}

# at_base <repo> <POLICY_BASE or -> <GUARDS_CONFIG or -> <base> <head> — the
# kit's guard, run from <repo> as CI runs it; "-" leaves a variable unset.
at_base() {
	_ab_env=""
	[ "$2" = - ] || _ab_env="POLICY_BASE='$2'"
	[ "$3" = - ] || _ab_env="$_ab_env GUARDS_CONFIG='$3'"
	sh -c "cd '$1' && unset POLICY_BASE GUARDS_CONFIG; env $_ab_env sh '$GUARD' '$4' '$5'"
}

# UC2: the branch's own policy would pass it; main's fails it.
base_repo "$CONFIG_STD"
expect_exit 1 "policy/R18: POLICY_BASE=main judges the PR by main's source pattern — its loosening does not count" -- at_base "$repo" main scripts/guards.config.sh "$BASE" "$head"
expect_said "src/parse.ts"
expect_exit 0 "policy/R16: with POLICY_BASE unset the working tree's (loosened) policy is read, as a local push reads it" -- at_base "$repo" - scripts/guards.config.sh "$BASE" "$head"
expect_exit 1 "an absolute override inside the repository is the same judging file, read at the base" -- at_base "$repo" main "$repo/scripts/guards.config.sh" "$BASE" "$head"
expect_exit 1 "a base named by commit works as a base named by branch" -- at_base "$repo" "$BASE" scripts/guards.config.sh "$BASE" "$head"
expect_exit 1 "a './'-led override is the same judging file" -- at_base "$repo" main ./scripts/guards.config.sh "$BASE" "$head"

# T-194 in CI: the list names come back from the base's policy too.
list_repo
t_write "$repo" "docs/adr/0003-three.md" "two
"
t_write "$repo" "bootstrap.sh" '#!/bin/sh
KIT_OWN="docs/adr/0003-three.md docs/adr/0001-one.md README.md"
echo stamp
'
head=$(t_commit "$repo" "docs: a record and its strip entry, judged at the base")
expect_exit 0 "T-194: read at POLICY_BASE, the base's list policy exempts a list-only edit" -- at_base "$repo" "$BASE" scripts/guards.config.sh "$BASE" "$head"
expect_said "docs/adr/0003-three.md"

# …and a list policy the branch adds is not the base's: it exempts nothing.
list_repo
grep -v '^GUARD_LIST_' "$KIT/scripts/guards.kit.config.sh" >"$repo/scripts/guards.config.sh"
BASE=$(t_commit "$repo" "chore: a base policy with no list names")
kit_policy "$repo"
t_write "$repo" "docs/adr/0003-three.md" "three
"
t_write "$repo" "bootstrap.sh" '#!/bin/sh
KIT_OWN="docs/adr/0003-three.md docs/adr/0001-one.md README.md"
echo stamp
'
head=$(t_commit "$repo" "docs: the branch opts in to the list policy")
expect_exit 1 "T-194: read at POLICY_BASE, a list policy only the branch sets exempts nothing" -- at_base "$repo" "$BASE" scripts/guards.config.sh "$BASE" "$head"
expect_said "bootstrap.sh"

# Same-repository discovery with no override reads the base too: a fixture
# carrying its own guard, its loader and the reader, committed on main.
t_repo
repo=$REPO
mkdir -p "$repo/scripts"
cp "$GUARD" "$KIT/scripts/guards.lib.sh" "$KIT/scripts/policy.sh" "$repo/scripts/"
t_guards_config "$repo" "$CONFIG_STD"
BASE=$(t_commit "$repo" "chore: base with its own guard")
git -C "$repo" checkout -q -b pr
t_guards_config "$repo" "GUARD_SOURCE_RE=''"
t_write "$repo" "src/parse.ts" "export const parse = 1;
"
head=$(t_commit "$repo" "feat: unconfigure the guard and add unpaired source")
expect_exit 1 "discovery in the guard's own repository reads the base's policy, not the emptied one" -- sh -c "cd '$repo' && unset GUARDS_CONFIG; POLICY_BASE=main sh scripts/tdd-pairing-guard.sh '$BASE' '$head'"
expect_unsaid "INACTIVE"
expect_exit 0 "…and unset, the emptied working-tree policy warns and passes, as before" -- sh -c "cd '$repo' && unset GUARDS_CONFIG POLICY_BASE; sh scripts/tdd-pairing-guard.sh '$BASE' '$head'"
expect_said "INACTIVE"

# UC2 2a: no guards policy at the base fails closed — never the warn-and-pass path.
base_repo -
expect_exit 3 "policy/R19: main with no guards policy fails closed" -- at_base "$repo" main scripts/guards.config.sh "$BASE" "$head"
expect_said "fail-closed missing scripts/guards.config.sh"
expect_unsaid "INACTIVE"
expect_exit 3 "a base ref that names no commit fails closed" -- at_base "$repo" no-such-ref scripts/guards.config.sh "$BASE" "$head"
expect_said "fail-closed no-base scripts/guards.config.sh"
git -C "$repo" checkout -q main
t_write "$repo" "scripts/guards.config.sh" "GUARD_SOURCE_RE='(unclosed"
printf 'if then\n' >>"$repo/scripts/guards.config.sh"
git -C "$repo" add -A && git -C "$repo" commit -q -m "chore: break the policy"
git -C "$repo" checkout -q pr
expect_exit 3 "a base policy that is not valid shell fails closed" -- at_base "$repo" main scripts/guards.config.sh "$BASE" "$head"
expect_said "fail-closed invalid scripts/guards.config.sh"

# The guard's reader is beside it; a guard copied without one cannot read the
# base, and that is the strictest path too.
BARE2="$SCRATCH/bare-guard-no-reader"
mkdir -p "$BARE2"
cp "$GUARD" "$BARE2/tdd-pairing-guard.sh"
cp "$KIT/scripts/guards.lib.sh" "$BARE2/guards.lib.sh"
base_repo "$CONFIG_STD"
expect_exit 3 "with no policy reader beside the guard, a POLICY_BASE run fails, never passes" -- sh -c "cd '$repo' && POLICY_BASE=main GUARDS_CONFIG=scripts/guards.config.sh sh '$BARE2/tdd-pairing-guard.sh' '$BASE' '$head'"
expect_unsaid "INACTIVE"

# UC2 2b: a base policy present but unconfigured warns once and passes.
base_repo "GUARD_SOURCE_RE=''"
t_guards_config "$repo" "$CONFIG_STD"
git -C "$repo" add -A && git -C "$repo" commit -q -m "chore: the branch configures the guard"
head=$(git -C "$repo" rev-parse HEAD)
expect_exit 0 "policy/R20: main's unconfigured policy warns and passes, whatever the branch configured" -- at_base "$repo" main scripts/guards.config.sh "$BASE" "$head"
[ "$(printf '%s\n' "$T_ERR" | grep -c 'INACTIVE')" = 1 ] &&
	pass "it warns exactly once" || fail "the INACTIVE warning should appear once, got: $T_ERR"

# policy/R17: an override naming a judging file is read at the base; one naming
# a path outside the judging set is read as given.
t_repo
repo=$REPO
t_write "$repo" "scripts/guards.kit.config.sh" "$CONFIG_STD
"
# The reader answers "not judged" for a path outside its fixed set only once
# it has read the base's risk policy (its extra list) — so the base carries one.
mkdir -p "$repo/scripts" && cp "$KIT/scripts/risk.config.sh" "$repo/scripts/risk.config.sh"
BASE=$(t_commit "$repo" "chore: the kit twin and the risk policy on main")
git -C "$repo" checkout -q -b pr
t_write "$repo" "scripts/guards.kit.config.sh" "GUARD_SOURCE_RE=''
"
t_write "$repo" "src/parse.ts" "export const parse = 1;
"
head=$(t_commit "$repo" "feat: empty the twin and add unpaired source")
expect_exit 1 "policy/R17: the kit's guards twin, named by override, is read at the base" -- at_base "$repo" main scripts/guards.kit.config.sh "$BASE" "$head"
expect_unsaid "INACTIVE"

t_write "$repo" "ci/guards.config.sh" "$CONFIG_STD
"
expect_exit 1 "policy/R17: an override outside the judging set is read as given (here: only in the working tree)" -- at_base "$repo" main ci/guards.config.sh "$BASE" "$head"
expect_unsaid "fail-closed"
printf '%s\n' "$CONFIG_STD" >"$SCRATCH/outside.config.sh"
expect_exit 1 "an override outside the repository is read as given" -- at_base "$repo" main "$SCRATCH/outside.config.sh" "$BASE" "$head"
: >"$SCRATCH/empty-outside.config.sh"
expect_exit 0 "…an empty one outside the repository warns and passes, as given" -- at_base "$repo" main "$SCRATCH/empty-outside.config.sh" "$BASE" "$head"
expect_said "INACTIVE"

# Without the base's risk policy the reader cannot say an in-repository path is
# not judged — so it fails closed rather than reading the working tree.
t_repo
repo=$REPO
BASE=$(t_commit "$repo" "chore: a base with no risk policy")
t_write "$repo" "ci/guards.config.sh" "$CONFIG_STD
"
t_write "$repo" "src/parse.ts" "export const parse = 1;
"
head=$(t_commit "$repo" "feat: unpaired source")
expect_exit 3 "an in-repository override the reader cannot place fails closed, never reads as given" -- at_base "$repo" main ci/guards.config.sh "$BASE" "$head"
expect_said "fail-closed missing scripts/risk.config.sh"

# The base's policy is read, never run (docs/specs/port.md, ruling 8): a line
# that is not an assignment cannot end the guard early with a pass — the
# parser refuses the file, naming its line, and the guard exits 78.
base_repo "$CONFIG_STD
exit 0"
expect_exit 78 "a base policy that ends in 'exit 0' cannot end the guard early" -- at_base "$repo" main scripts/guards.config.sh "$BASE" "$head"
expect_said "guards.config.sh:4: not a comment, a blank or an assignment"

t_done "tdd-pairing-guard.sh"
