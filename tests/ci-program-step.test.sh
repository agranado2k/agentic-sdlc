#!/bin/sh
# tests/ci-program-step.test.sh — one step puts the program on PATH in CI.
#
# Twenty-one jobs in the kit's CI and guards workflows each carried the same
# pasted step that builds the agentic-sdlc program and puts it on PATH (T-204,
# found by the review of #1083). A change to that step had to be made
# twenty-one times, and a copy that drifted went unnoticed until its job broke.
# The step now lives once, in the composite action
# .github/actions/program-on-path, and every job that needs the program calls
# it. Three rules hold that:
#
#   1. No workflow pastes the step back: a `run:` that builds the program with
#      `--bin agentic-sdlc` and writes `$GITHUB_PATH` outside the action is a
#      finding. The release workflow cross-builds the program for publishing
#      and writes no PATH, so it is not a copy.
#   2. Every job that had the program on PATH before still calls the action —
#      the job list is pinned below, so a job that loses it fails here before
#      its suite fails for a missing program.
#   3. A job that judges from the base commit — one that extracts its judge
#      with `git archive "$BASE_SHA"` — calls no local action. A local
#      `uses: ./…` reads the action from the PR's checkout, which would let a
#      PR change what the base's judge runs. Today no such job needs the
#      program (the acceptance guard is POSIX sh and git); one that comes to
#      need it builds it from the base's archive, never through this action.
#
# Indentation-based on purpose, like tests/ci-timeouts.test.sh: the kit's
# workflows are hand-written two-space YAML, and this is a tripwire, not a
# parser. A job is a two-space key under `jobs:`.
#
# Usage: sh tests/ci-program-step.test.sh

set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
. "$ROOT/tests/lib.sh"
cd "$ROOT" || exit 2
t_init

ACTION=.github/actions/program-on-path/action.yml
USES="./.github/actions/program-on-path"

# The jobs that had the program on PATH when the step was folded (T-204),
# with the six T-115 (#1129) added on the merge of main, the nine that
# drive the stamp reader or the policy reader, forwards since T-116, and the
# ones whose suites run the vocabulary checker, a forward since T-117; and
# T-142's acceptance suite; and the two whose suites run the git hooks or the
# root guard, forwards since T-127; and the three whose suites run the task
# contract, the catalogue check or a bootstrap of the whole adapters tree with
# the node-ts mutation delta, forwards since T-129.
EXPECTED="kit-ci.yml:acceptance-guard kit-ci.yml:budget-parity kit-ci.yml:acceptance-tripwires
kit-ci.yml:prescreen-return kit-ci.yml:typed-return kit-ci.yml:vocab-policy
kit-ci.yml:adopt-demo kit-ci.yml:broker-idempotency kit-ci.yml:check-table kit-ci.yml:coverage
kit-ci.yml:docs-gate-base kit-ci.yml:factory-config
kit-ci.yml:failure-signature kit-ci.yml:fixture-builders kit-ci.yml:forge-broker
kit-ci.yml:gate-advisory kit-ci.yml:gate-mode kit-ci.yml:land kit-ci.yml:policy kit-ci.yml:portability
kit-ci.yml:replay kit-ci.yml:replay-cli kit-ci.yml:replay-cost
kit-ci.yml:replay-judge kit-ci.yml:replay-report kit-ci.yml:replay-run kit-ci.yml:replay-verdict-edges
kit-ci.yml:requirement-grammar kit-ci.yml:retro
kit-ci.yml:review-output kit-ci.yml:risk kit-ci.yml:ruling kit-ci.yml:self-host
kit-ci.yml:setup-demo kit-ci.yml:skill-cascade kit-ci.yml:skill-phase kit-ci.yml:skills
kit-ci.yml:stamp
kit-ci.yml:spec-skills
kit-ci.yml:suite-budget kit-ci.yml:trace-hooks kit-ci.yml:trace-prices
kit-ci.yml:trace-program kit-ci.yml:trace-skills kit-ci.yml:vocab kit-guards.yml:guards
kit-ci.yml:demo kit-ci.yml:root-guard
kit-ci.yml:task-entry kit-ci.yml:catalogue kit-ci.yml:adapters
kit-ci.yml:docs-demo kit-ci.yml:skill-dispatch-edges"

# step_findings <workflow>... — one line per pasted copy of the step, and per
# base-judged job that calls a local action; exit 1 when any, 0 when none.
step_findings() {
	awk '
		function close_job() {
			if (job != "" && base_judged && local_uses != "")
				printf "%s: job %s judges from the base commit but calls the local action %s, read from the PR checkout\n", cur, job, local_uses
			job = ""; base_judged = 0; local_uses = ""
		}
		function close_run() {
			if (in_run && builds && writes_path)
				printf "%s: job %s pastes the program-on-PATH step; call %s instead\n", cur, job, action
			in_run = 0; builds = 0; writes_path = 0
		}
		FNR == 1 { close_run(); close_job(); in_jobs = 0; cur = FILENAME }
		/^[[:space:]]*#/ { next }
		/^jobs:/ { in_jobs = 1; next }
		/^[^[:space:]]/ { close_run(); close_job(); in_jobs = 0; next }
		!in_jobs { next }
		/^  [A-Za-z0-9_-]+:/ { close_run(); close_job(); job = $1; sub(/:$/, "", job); next }
		/^      - / { close_run() }
		/run:/ { in_run = 1 }
		/--bin agentic-sdlc/ { builds = 1 }
		/GITHUB_PATH/ { writes_path = 1 }
		/git archive "?\$BASE_SHA/ { base_judged = 1 }
		/uses:[[:space:]]*\.\// { local_uses = $0; sub(/.*uses:[[:space:]]*/, "", local_uses) }
		END { close_run(); close_job() }
	' action="$USES" "$@" | grep . && return 1
	return 0
}

# action_jobs <workflow>... — `<file>:<job>` per job that calls the action.
action_jobs() {
	awk -v uses="$USES" '
		FNR == 1 { in_jobs = 0; f = FILENAME; sub(/.*\//, "", f) }
		/^[[:space:]]*#/ { next }
		/^jobs:/ { in_jobs = 1; next }
		/^[^[:space:]]/ { in_jobs = 0; next }
		!in_jobs { next }
		/^  [A-Za-z0-9_-]+:/ { job = $1; sub(/:$/, "", job); next }
		{ line = $0; sub(/^[[:space:]]*-?[[:space:]]*/, "", line) }
		line == "uses: " uses { print f ":" job }
	' "$@" | sort -u
}

FIX="$SCRATCH/wf"
mkdir -p "$FIX"

# --- the check can fail -----------------------------------------------------

cat >"$FIX/pasted.yml" <<'EOF'
jobs:
  one:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - name: Put the agentic-sdlc program on PATH
        run: |
          cargo build --release --locked --quiet --bin agentic-sdlc
          echo "$GITHUB_WORKSPACE/target/release" >> "$GITHUB_PATH"
EOF
out=$(step_findings "$FIX/pasted.yml")
case "$out" in
*"job one pastes the program-on-PATH step"*) pass "a job that pastes the step back is a finding" ;;
*) fail "a pasted step went unreported: '$out'" ;;
esac

cat >"$FIX/release.yml" <<'EOF'
jobs:
  build:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - name: Build
        run: cargo build --release --locked --bin agentic-sdlc --target x86_64
      - name: Unrelated PATH
        run: echo /opt/bin >> "$GITHUB_PATH"
EOF
step_findings "$FIX/release.yml" >/dev/null &&
	pass "a build that writes no PATH in the same step is not a copy" ||
	fail "a build and a PATH write in separate steps read as a pasted copy"

cat >"$FIX/base-judged.yml" <<'EOF'
jobs:
  acceptance:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - uses: ./.github/actions/program-on-path
      - name: Judge
        run: |
          git archive "$BASE_SHA" scripts | tar -x -C "$RUNNER_TEMP"
EOF
out=$(step_findings "$FIX/base-judged.yml")
case "$out" in
*"job acceptance judges from the base commit but calls the local action"*) pass "a base-judged job calling a local action is a finding" ;;
*) fail "a base-judged job read a local action from the PR unreported: '$out'" ;;
esac

cat >"$FIX/calls.yml" <<'EOF'
jobs:
  one:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - name: Put the agentic-sdlc program on PATH
        uses: ./.github/actions/program-on-path
  two:
    runs-on: ubuntu-latest
    steps:
      - uses: ./.github/actions/program-on-path
EOF
step_findings "$FIX/calls.yml" >/dev/null &&
	pass "jobs that call the action are clean" ||
	fail "a job calling the action was reported"
[ "$(action_jobs "$FIX/calls.yml" | tr '\n' ' ')" = "calls.yml:one calls.yml:two " ] &&
	pass "the job reader finds each job that calls the action" ||
	fail "the job reader read: $(action_jobs "$FIX/calls.yml" | tr '\n' ' ')"

# --- the kit's own workflows -----------------------------------------------

out=$(step_findings .github/workflows/*.yml)
[ -z "$out" ] && pass "no kit workflow pastes the step, and no base-judged job calls a local action" ||
	fail "kit workflows: $out"

if [ -f "$ACTION" ]; then
	pass "the shared step exists at $ACTION"
	grep -q '^  using:[[:space:]]*"\{0,1\}composite' "$ACTION" &&
		pass "it is a composite action" || fail "$ACTION is not a composite action"
	grep -q -- '--bin agentic-sdlc' "$ACTION" && grep -q 'GITHUB_PATH' "$ACTION" &&
		pass "it builds the program and puts it on PATH" ||
		fail "$ACTION does not build the program and write GITHUB_PATH"
else
	fail "the shared step $ACTION does not exist"
fi

got=$(action_jobs .github/workflows/*.yml)
want=$(printf '%s\n' $EXPECTED | sort -u)
[ "$got" = "$want" ] && pass "each of the $(printf '%s\n' $EXPECTED | wc -l | tr -d ' ') jobs that had the program on PATH calls the action, and no other" ||
	fail "jobs calling the action differ from the pinned list:
$(printf '%s\n' "$want" >"$SCRATCH/want"; printf '%s\n' "$got" | diff "$SCRATCH/want" - )"

t_done
