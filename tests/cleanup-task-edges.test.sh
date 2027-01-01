#!/bin/sh
# tests/cleanup-task-edges.test.sh — what the lifecycle tools' port does that
# their sh bodies did not (T-129).
#
# tests/port-cleanup-task.test.sh holds the port to the sh tools byte for byte,
# so what the port changed on purpose needs a suite of its own:
#
# - run with no forward (AGENTIC_SDLC_SCRIPT unset or empty) each of the five
#   subcommands refuses, exit 2, and does nothing: no kit is named, and a
#   scripts/ under the current directory is never run in its place;
# - the mutation policy is read, never run (docs/specs/port.md, port/R5 and
#   port/R6): a line that is a command is refused, exit 78, and never runs, and
#   a MUTATION_ name the policy does not assign is not taken from the
#   environment;
# - two paths that suite's fixtures do not take: the policy beside the script,
#   and a report an earlier run left;
# - the cleanup finds its root with the flag pair the retro skill quotes:
#   tests/retro-skill.test.sh reads that off the sh file, which is a forward
#   now and holds it in a comment alone, so the code is read here.
#
# HERMETIC. The program is built from this tree, and FAILS naming why where it
# cannot be. The fixture is a scratch repository; the release feed is off.
#
# Kit-only: bootstrap.sh's KIT_ONLY list deletes it, like every suite.
#
# Usage: sh tests/cleanup-task-edges.test.sh

set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
. "$ROOT/tests/lib.sh"
cd "$ROOT" || exit 2
t_init

banner "A scratch repository and this tree's program"
mkdir -p "$SCRATCH/bin"
if BIN=$(t_build_program "$ROOT" "$SCRATCH/build.log"); then
	ln -s "$BIN" "$SCRATCH/bin/agentic-sdlc"
	pass "built this tree's program"
else
	fail "$BIN"
fi
PATH="$SCRATCH/bin:$PATH"
AGENTIC_SDLC_FEED=off
export PATH AGENTIC_SDLC_FEED
unset AGENTIC_SDLC_SCRIPT MUTATION_CONFIG MUTATION_PKG_DIR
t_repo
mkdir -p "$REPO/scripts" "$REPO/packages/domain/src"
printf '#!/bin/sh\n: >"%s"\n' "$SCRATCH/ran" >"$REPO/scripts/catalogue.sh"
cp "$REPO/scripts/catalogue.sh" "$REPO/scripts/trace.sh"
t_commit "$REPO" 'chore: a base' >/dev/null
printf 'export const a = 1;\n' >"$REPO/packages/domain/src/a.ts"
t_commit "$REPO" 'feat: a source file' >/dev/null
cd "$REPO" || exit 2

banner "Run with no forward, each subcommand refuses and does nothing"
for call in 'worktree-cleanup --dry-run' 'task status .' 'catalogue check .' 'mutation-delta --list HEAD~1' mutation-delta-ci; do
	for empty in unset empty; do
		if [ "$empty" = unset ]; then
			# shellcheck disable=SC2086
			t_exec agentic-sdlc $call
		else
			# shellcheck disable=SC2086
			t_exec env AGENTIC_SDLC_SCRIPT= agentic-sdlc $call
		fi
		[ "$T_STATUS" = 2 ] && [ -z "$T_OUT" ] && [ "$(printf '%s\n' "$T_ERR" | wc -l)" -eq 1 ] &&
			case $T_ERR in "x ${call%% *}: run it through "*) true ;; *) false ;; esac &&
			pass "${call%% *}, the script's name $empty: one refusal, exit 2" ||
			fail "${call%% *}, the script's name $empty: exit $T_STATUS, '$T_OUT' '$T_ERR'"
	done
done
[ ! -e "$SCRATCH/ran" ] && pass "no scripts/ under the current directory was run" ||
	fail "a scripts/ under the current directory was run"

banner "The mutation policy is read, never run"
DELTA="$ROOT/adapters/node-ts/mutation/mutation-delta.sh"
POLICY="$SCRATCH/mutation.config.sh"
printf "MUTATION_PKG_DIR='packages/domain'\n" >"$POLICY"
t_exec env MUTATION_CONFIG="$POLICY" sh "$DELTA" --list HEAD~1
expect_status 0 "a policy of plain assignments is read"
expect_out_has '  src/a.ts' "…and the changed file is in its scope"
printf ': >"%s"\n' "$SCRATCH/policy-ran" >>"$POLICY"
t_exec env MUTATION_CONFIG="$POLICY" sh "$DELTA" --list HEAD~1
expect_status 78 "a policy with a command on its second line is refused"
expect_err_has "x $POLICY:2: not a comment, a blank or an assignment" "…naming the file and the line"
[ ! -e "$SCRATCH/policy-ran" ] && pass "…and the command never ran" || fail "the policy's command ran"
printf "MUTATION_PKG_NAME='domain'\n" >"$POLICY"
t_exec env MUTATION_CONFIG="$POLICY" MUTATION_PKG_DIR=packages/domain sh "$DELTA" --list HEAD~1
expect_status 2 "a package only the environment names is no policy"
expect_err_has 'MUTATION_PKG_DIR is empty' "…and the refusal says the policy names none"

banner "The policy beside the script, and a report left by an earlier run"
mkdir -p "$SCRATCH/beside"
cp "$DELTA" "$SCRATCH/beside/mutation-delta.sh"
printf "MUTATION_PKG_DIR='packages/domain'\n" >"$SCRATCH/beside/mutation.config.sh"
t_exec sh "$SCRATCH/beside/mutation-delta.sh" --list HEAD~1
expect_status 0 "with no policy named and none in scripts/, the one beside the script is read"
expect_out_has '  src/a.ts' "…and the changed file is in its scope"
printf '#!/bin/sh\n: >"%s"\n' "$SCRATCH/mutated" >"$SCRATCH/bin/npx"
chmod +x "$SCRATCH/bin/npx"
REPORT="$REPO/packages/domain/reports/mutation/mutation.json"
mkdir -p "${REPORT%/*}"
printf '{}\n' >"$REPORT"
t_exec sh "$SCRATCH/beside/mutation-delta.sh" HEAD~1
expect_status 0 "a runner that writes no report is a diagnostic, never a gate"
expect_out_has 'Stryker produced no report (exit 0)' "…and the earlier run's report is not read as this one's"
[ -e "$SCRATCH/mutated" ] && [ ! -e "$REPORT" ] && pass "…the runner ran, and the earlier report is gone" ||
	fail "the runner did not run, or the earlier report is still there"
rm -f "$SCRATCH/mutated"
mkdir "$REPORT"
t_exec sh "$SCRATCH/beside/mutation-delta.sh" HEAD~1
expect_status 1 "an earlier report that cannot be removed stops the run"
expect_err_has "$REPORT" "…naming it"
[ ! -e "$SCRATCH/mutated" ] && pass "…before the runner starts" || fail "the runner ran beside a report it could not replace"

banner "The cleanup's root derivation is the one the retro skill quotes"
grep -qF -- 'asked(&[b"rev-parse", b"--path-format=absolute", b"--git-common-dir"])' "$ROOT/src/worktree_cleanup.rs" &&
	pass "the program asks git with the same flag pair" ||
	fail "src/worktree_cleanup.rs no longer asks 'rev-parse --path-format=absolute --git-common-dir' — the retro skill's parity claim is stale"

t_done cleanup-task-edges
