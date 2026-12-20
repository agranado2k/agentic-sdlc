#!/bin/sh
# tests/release.test.sh — a release tag publishes the agentic-sdlc program for
# four platforms with SHA256SUMS, and `cargo install` at a tag builds the same
# program (PRD-17, T-107).
#
# Two claims of the distribution area's living spec:
#
# - distribution/R1: the kit publishes, for each release tag, the program built
#   for linux-x86_64, linux-aarch64, macos-x86_64 and macos-aarch64, and one
#   `SHA256SUMS` file covering them. Held on the release workflow's DEFINITION,
#   `.github/workflows/kit-release.yml`, after the prior art that asserts on
#   workflow definitions (tests/ci-timeouts.test.sh): triggered by a version
#   tag and nothing else, exactly four Rust targets, the Linux two statically
#   linked (a musl target, or a gnu target with crt-static), each platform's
#   name on a published file, the kit's files built in (a full checkout of the
#   tag, then a release build — build.rs embeds what git hands over), a
#   `SHA256SUMS` written by a sha256 tool and attached to the tag's release,
#   and the write permission that attaching needs — granted to one job, the
#   workflow's own permissions reading only. Two more shapes since v0.127.0's
#   release run waited on a second macOS runner until it was cancelled: one
#   job on a macOS runner builds both Apple targets, and a `workflow_dispatch`
#   trigger with a required `tag` input publishes an existing tag — its shape
#   held to `^v[0-9]+\.[0-9]+\.[0-9]+$` before anything is checked out, its
#   `refs/tags/` ref checked out, compared with VERSION, and no step reading
#   GITHUB_REF_NAME, which a dispatched run sets to its branch. Since T-111,
#   each job that builds checks out every tag (fetch-depth: 0), so build.rs
#   carries each release's shared layer, and AGENTIC_SDLC_HISTORY=required
#   fails a build that finds none. Indentation- and
#   text-based on purpose, like its prior art: a tripwire, not a YAML parser.
#   The checker is driven red on a mutated model workflow for every finding it
#   names before it judges the real one. The release page itself is R2's
#   manual demo, recorded in the diary — no test here reaches the forge.
#
# - distribution/R4: `cargo install --git <the kit> --tag <version>` builds a
#   program that reports that version and carries the same kit files as the
#   ready-built file of that tag. Held on a TAG FIXTURE: a copy of this tree in
#   a fresh repository, its VERSION set to a version no real release has, a
#   probe file committed, tagged, and then moved past by a later commit — so a
#   program that read the tip, not the tag, is caught. Its bootstrap.sh is a
#   stub that does nothing, so `agentic-sdlc bootstrap` leaves exactly the
#   files the program carries (ADR-0050 §4: it writes them, then runs their
#   own bootstrap.sh). Those files are compared, file for file, with the tag's
#   tree as `git archive` hands it over, and with what a program built by
#   `cargo build --release` from a clone of the tag — the ready-built file's
#   recipe — carries. The fixture is a `file://` URL and the program has no
#   dependencies, so nothing is fetched from a network; CARGO_HOME is the
#   suite's scratch, so the operator's own cargo home is never touched.
#
# The comparator is REUSED from tests/program.test.sh, never copied: its two
# functions are read out of that suite by name and sourced, as
# tests/program-compare.test.sh does.
#
# With no cargo, every R4 test FAILS naming why — never skips.
#
# Kit-only: bootstrap.sh's KIT_ONLY list deletes it, like every suite.
#
# Usage: sh tests/release.test.sh

set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
. "$ROOT/tests/lib.sh"
cd "$ROOT" || exit 2
t_init

RELEASE_WF="$ROOT/.github/workflows/kit-release.yml"
PLATFORMS='linux-x86_64 linux-aarch64 macos-x86_64 macos-aarch64'

# --- the R1 checker -----------------------------------------------------------
# release_findings <workflow> — one line per way the workflow falls short of
# R1, each opening with its kind (`trigger:`, `target:`, `targets:`,
# `static:`, `platform:`, `kit:`, `build:`, `checksums:`, `attach:`,
# `permissions:`, `macos:`, `dispatch:`, `version:`, `no-workflow:`). Exit 1
# when any, 0 when none. Comments are stripped first and backslash-continued
# lines joined, so a comment never satisfies a check and a command split over
# lines reads whole.
release_findings() {
	_rf_wf=$1
	if [ ! -f "$_rf_wf" ]; then
		echo "no-workflow: $_rf_wf does not exist"
		return 1
	fi
	_rf_text=$(sed -e '/^[[:space:]]*#/d' -e 's/[[:space:]]#.*$//' "$_rf_wf" |
		awk '{ if (sub(/\\$/, "")) { buf = buf $0; next } print buf $0; buf = "" } END { if (buf != "") print buf }')
	{
		# The trigger: a push of a v-tag, and no branch, pull request or schedule.
		_rf_on=$(printf '%s\n' "$_rf_text" | awk '/^"?on"?:/ { on = 1; next } /^[^[:space:]]/ { on = 0 } on')
		if ! printf '%s\n' "$_rf_on" | grep -q '^[[:space:]]*tags:' ||
			! printf '%s\n' "$_rf_on" | grep -qE "^[[:space:]]*-[[:space:]]*['\"]?v|tags:[[:space:]]*\\[[[:space:]]*['\"]?v"; then
			echo "trigger: no push trigger on a version tag (tags: matching v…)"
		fi
		for _rf_k in branches pull_request pull_request_target schedule; do
			printf '%s\n' "$_rf_on" | grep -qE "^[[:space:]]*$_rf_k:" &&
				echo "trigger: runs on $_rf_k as well as on a version tag"
		done

		# The four targets, the Linux two statically linked.
		for _rf_t in x86_64-apple-darwin aarch64-apple-darwin; do
			printf '%s\n' "$_rf_text" | grep -qF "$_rf_t" || echo "target: $_rf_t is not built"
		done
		for _rf_a in x86_64 aarch64; do
			if printf '%s\n' "$_rf_text" | grep -qF "$_rf_a-unknown-linux-musl"; then
				:
			elif printf '%s\n' "$_rf_text" | grep -qF "$_rf_a-unknown-linux-gnu"; then
				printf '%s\n' "$_rf_text" | grep -qF 'crt-static' ||
					echo "static: $_rf_a-unknown-linux-gnu is not statically linked (no musl target, no crt-static)"
			else
				echo "target: no $_rf_a Linux target is built"
			fi
		done
		_rf_triples=$(printf '%s\n' "$_rf_text" |
			grep -oE '[a-z0-9_]+-(unknown|apple|pc)-[a-z0-9_]+(-[a-z0-9_]+)?' | sort -u)
		_rf_n=$(printf '%s\n' "$_rf_triples" | grep -c .)
		[ "$_rf_n" = 4 ] ||
			echo "targets: $_rf_n distinct targets, want exactly 4: $(printf '%s\n' "$_rf_triples" | tr '\n' ' ')"

		# Each platform's name, on what is published.
		for _rf_p in $PLATFORMS; do
			printf '%s\n' "$_rf_text" | grep -qE "(^|[^A-Za-z0-9_])$_rf_p([^A-Za-z0-9_]|\$)" ||
				echo "platform: $_rf_p names no published file"
		done

		# The kit built in: the whole tag checked out, then a release build.
		printf '%s\n' "$_rf_text" | grep -q 'actions/checkout' ||
			echo "kit: the tag is never checked out, so no kit files can be built in"
		printf '%s\n' "$_rf_text" | grep -q 'sparse-checkout' &&
			echo "kit: a sparse checkout builds in part of the kit, not the tag's files"
		printf '%s\n' "$_rf_text" | grep -qE '(cargo|cross)[[:space:]][^#]*(build|zigbuild)[^#]*--release' ||
			echo "build: no cargo (or cross) release build of the program"

		# SHA256SUMS written by a sha256 tool, then attached with the four.
		printf '%s\n' "$_rf_text" | grep -E 'sha256sum|shasum[[:space:]]+-a[[:space:]]*256' | grep -qF 'SHA256SUMS' ||
			echo "checksums: no SHA256SUMS written by sha256sum or shasum -a 256"
		if printf '%s\n' "$_rf_text" | grep -qE 'gh[[:space:]]+release[[:space:]]+(create|upload)'; then
			printf '%s\n' "$_rf_text" | grep -E 'gh[[:space:]]+release[[:space:]]+(create|upload)' | grep -qF 'SHA256SUMS' ||
				echo "attach: gh release never attaches SHA256SUMS"
		elif printf '%s\n' "$_rf_text" | grep -q 'softprops/action-gh-release'; then
			printf '%s\n' "$_rf_text" | grep -E 'SHA256SUMS' | grep -vE 'sha256sum|shasum' | grep -q . ||
				echo "attach: the release action never attaches SHA256SUMS"
		else
			echo "attach: nothing attaches files to the tag's release (gh release create/upload, or softprops/action-gh-release)"
		fi
		printf '%s\n' "$_rf_text" | grep -qE '^[[:space:]]*contents:[[:space:]]*write' ||
			echo "permissions: no contents: write, so the release cannot be written"
		# Least privilege: the workflow's own permissions read, and one job —
		# the publishing one — writes.
		printf '%s\n' "$_rf_text" | awk '/^permissions:/ { p = 1; if ($0 ~ /write/) print; next } /^[^[:space:]]/ { p = 0 } p && /write/' | grep -q . &&
			echo "permissions: the workflow-level permissions grant write to every job"
		_rf_w=$(printf '%s\n' "$_rf_text" | grep -cE '^[[:space:]]*contents:[[:space:]]*write')
		[ "$_rf_w" -gt 1 ] &&
			echo "permissions: contents: write granted $_rf_w times, want only the publishing job's"

		# One macOS runner builds both Apple targets: an account may get one
		# macOS runner at a time, and a second macOS job then waits until it
		# is cancelled (v0.127.0's run 49334330742).
		_rf_mac=$(printf '%s\n' "$_rf_text" | grep -cE "^[[:space:]]*(-[[:space:]]*)?(os|runs-on):[[:space:]]*['\"]?macos-")
		[ "$_rf_mac" = 1 ] ||
			echo "macos: $_rf_mac jobs on a macOS runner, want exactly 1 building both Apple targets"

		# A dispatched run publishes an existing tag: a required tag input, its
		# shape checked before anything is checked out, the tag's ref checked
		# out, compared with VERSION, and never the run's own branch name.
		_rf_d=$(printf '%s\n' "$_rf_on" | awk '/^[[:space:]]*workflow_dispatch:/ { d = 1; next } d && /^  [^[:space:]]/ { d = 0 } d')
		if ! printf '%s\n' "$_rf_d" | grep -qE '^[[:space:]]*tag:' ||
			! printf '%s\n' "$_rf_d" | grep -qE '^[[:space:]]*required:[[:space:]]*true'; then
			echo "dispatch: no workflow_dispatch trigger with a required tag input"
		fi
		# Per job, under `jobs:`: the job holding the shape check checks it before
		# its checkout, and every other job that checks out needs that job
		# (an inline `needs:`, the kit's two-space YAML).
		printf '%s\n' "$_rf_text" | RF_SHAPE="'^v[0-9]+\.[0-9]+\.[0-9]+\$'" awk '
			/^jobs:/ { j = 1; next }
			j && /^[^[:space:]]/ { j = 0 }
			!j { next }
			/^  [A-Za-z0-9_-]+:/ { name = $1; sub(/:$/, "", name); order[++n] = name; next }
			name == "" { next }
			index($0, ENVIRON["RF_SHAPE"]) && !(name in shape) { shape[name] = NR }
			/actions\/checkout/ && !(name in co) { co[name] = NR }
			/^    needs:/ { needs[name] = $0 }
			END {
				for (s in shape) any = 1
				if (!any) { print "dispatch: the tag is never held to ^v[0-9]+\\.[0-9]+\\.[0-9]+$"; exit }
				for (i = 1; i <= n; i++) {
					jn = order[i]
					if (!(jn in co)) continue
					if (jn in shape) {
						if (co[jn] < shape[jn]) print "dispatch: the tag is checked out before its shape is checked"
						continue
					}
					ok = 0
					for (s in shape) if (needs[jn] ~ ("(^|[^A-Za-z0-9_-])" s "([^A-Za-z0-9_-]|$)")) ok = 1
					if (!ok) print "dispatch: job " jn " checks out the tag without needing the job that checks its shape"
				}
			}'
		printf '%s\n' "$_rf_text" | grep -qE "^[[:space:]]*ref:[[:space:]]*['\"]?refs/tags/" ||
			echo "dispatch: the checkout names no refs/tags/ ref, so a dispatched run builds its branch"
		# VERSION read by a command, and the tag compared in a test.
		if ! printf '%s\n' "$_rf_text" | grep -vE '^[[:space:]]*(-[[:space:]]*)?name:' | grep -qE '(sed|grep|awk|cat|head)[^|]*VERSION' ||
			! printf '%s\n' "$_rf_text" | grep -qE '"\$TAG"[[:space:]]*!?=|!?=[[:space:]]*"\$TAG"'; then
			echo "version: the tag is never compared with VERSION"
		fi
		printf '%s\n' "$_rf_text" | grep -qE '\$\{?GITHUB_REF_NAME' &&
			echo "dispatch: a step reads GITHUB_REF_NAME, the branch on a dispatched run, not the tag"
		# The shared-layer history (T-111): build.rs reads every release since
		# v1.0.0 from its tag, so each job that builds checks out every tag
		# (fetch-depth: 0), and a build that finds none fails, not ships.
		printf '%s\n' "$_rf_text" | grep -qE '^[[:space:]]*AGENTIC_SDLC_HISTORY:[[:space:]]*required[[:space:]]*$' ||
			echo "history: AGENTIC_SDLC_HISTORY is never set to required, so a build without the tags ships"
		printf '%s\n' "$_rf_text" | awk '
			/^jobs:/ { j = 1; next }
			j && /^[^[:space:]]/ { j = 0 }
			!j { next }
			/^  [A-Za-z0-9_-]+:/ { name = $1; sub(/:$/, "", name); order[++n] = name; next }
			/(cargo|cross)[[:space:]][^#]*build/ { builds[name] = 1 }
			/^[[:space:]]*fetch-depth:[[:space:]]*0[[:space:]]*$/ { deep[name] = 1 }
			END {
				for (i = 1; i <= n; i++)
					if ((order[i] in builds) && !(order[i] in deep))
						print "history: job " order[i] " builds from a checkout without the tags (no fetch-depth: 0)"
			}'
	} | grep . && return 1
	return 0
}

# --- the checker is not vacuous -----------------------------------------------
banner "The R1 checker, driven red and green on a model workflow"
FIX="$SCRATCH/wf"
mkdir -p "$FIX"
cat >"$FIX/good.yml" <<'EOF'
# A model release workflow, the shape R1 asks for.
name: Release
on:
  push:
    tags:
      - 'v*'
  workflow_dispatch:
    inputs:
      tag:
        required: true
        type: string
permissions:
  contents: read
env:
  TAG: ${{ github.event_name == 'workflow_dispatch' && inputs.tag || github.ref_name }}
  AGENTIC_SDLC_HISTORY: required
jobs:
  tag:
    runs-on: ubuntu-latest
    timeout-minutes: 5
    steps:
      - name: The tag's shape
        run: printf '%s\n' "$TAG" | grep -Eq '^v[0-9]+\.[0-9]+\.[0-9]+$'
      - uses: actions/checkout@v4
        with:
          ref: refs/tags/${{ env.TAG }}
      - name: The tag matches VERSION
        run: test "$TAG" = "v$(sed -n 's/^shared-layer: //p' VERSION)"
  build:
    needs: tag
    runs-on: ${{ matrix.os }}
    timeout-minutes: 30
    strategy:
      matrix:
        include:
          - platform: linux-x86_64
            target: x86_64-unknown-linux-musl
            os: ubuntu-latest
          - platform: linux-aarch64
            target: aarch64-unknown-linux-musl
            os: ubuntu-24.04-arm
    steps:
      - uses: actions/checkout@v4
        with:
          ref: refs/tags/${{ env.TAG }}
          fetch-depth: 0
      - name: Build
        run: |
          rustup target add ${{ matrix.target }}
          cargo build --release --locked \
            --target ${{ matrix.target }}
          cp target/${{ matrix.target }}/release/agentic-sdlc agentic-sdlc-${{ matrix.platform }}
      - uses: actions/upload-artifact@v4
        with:
          name: agentic-sdlc-${{ matrix.platform }}
          path: agentic-sdlc-${{ matrix.platform }}
  build-macos:
    needs: tag
    runs-on: macos-14
    timeout-minutes: 30
    steps:
      - uses: actions/checkout@v4
        with:
          ref: refs/tags/${{ env.TAG }}
          fetch-depth: 0
      - name: Build
        run: |
          rustup target add x86_64-apple-darwin aarch64-apple-darwin
          cargo build --release --locked --target x86_64-apple-darwin
          cargo build --release --locked --target aarch64-apple-darwin
          cp target/x86_64-apple-darwin/release/agentic-sdlc agentic-sdlc-macos-x86_64
          cp target/aarch64-apple-darwin/release/agentic-sdlc agentic-sdlc-macos-aarch64
      - uses: actions/upload-artifact@v4
        with:
          name: agentic-sdlc-macos-x86_64
          path: agentic-sdlc-macos-x86_64
      - uses: actions/upload-artifact@v4
        with:
          name: agentic-sdlc-macos-aarch64
          path: agentic-sdlc-macos-aarch64
  publish:
    needs: [build, build-macos]
    runs-on: ubuntu-latest
    timeout-minutes: 10
    permissions:
      contents: write
    steps:
      - uses: actions/download-artifact@v4
        with:
          merge-multiple: true
      - name: Checksums and the release
        env:
          GH_TOKEN: ${{ github.token }}
        run: |
          sha256sum agentic-sdlc-* > SHA256SUMS
          gh release create "$TAG" agentic-sdlc-* SHA256SUMS --verify-tag
EOF

out=$(release_findings "$FIX/good.yml") &&
	pass "the model workflow has no findings" ||
	{ fail "the model workflow has findings — the checker refuses the shape R1 asks for"; printf '%s\n' "$out" | sed 's/^/        > /'; }

# mutant <name> <expected finding prefix> <filter command...> — the model put
# through a filter must draw a finding that opens with the expected text.
mutant() {
	_m_name=$1 _m_want=$2
	shift 2
	"$@" <"$FIX/good.yml" >"$FIX/$_m_name.yml"
	_m_out=$(release_findings "$FIX/$_m_name.yml")
	_m_rc=$?
	if [ "$_m_rc" = 1 ] && printf '%s\n' "$_m_out" | grep -qF -- "$_m_want"; then
		pass "$_m_name: the checker says '$_m_want'"
	else
		fail "$_m_name: the checker does not say '$_m_want' (exit $_m_rc) — a rule it cannot fail is a claim"
		[ -n "$_m_out" ] && printf '%s\n' "$_m_out" | sed 's/^/        > /'
	fi
}

mutant branch-trigger 'trigger: no push trigger on a version tag' sed 's/^    tags:/    branches:/'
mutant non-v-tag 'trigger: no push trigger on a version tag' sed "s/- 'v\\*'/- 'release-*'/"
mutant pull-request-too 'trigger: runs on pull_request' awk '{ print } /^on:/ { print "  pull_request:" }'
mutant no-arm-mac 'target: aarch64-apple-darwin is not built' sed '/aarch64-apple-darwin/d'
mutant no-arm-linux 'target: no aarch64 Linux target is built' sed '/aarch64-unknown-linux-musl/d'
mutant fifth-target 'targets: 5 distinct targets' awk '{ print } /target: aarch64-unknown-linux-musl/ { print "          - target: x86_64-pc-windows-msvc" }'
mutant dynamic-linux 'static: x86_64-unknown-linux-gnu is not statically linked' sed 's/x86_64-unknown-linux-musl/x86_64-unknown-linux-gnu/'
mutant platform-renamed 'platform: macos-x86_64 names no published file' sed 's/macos-x86_64/darwin-amd64/g'
mutant no-checkout 'kit: the tag is never checked out' sed '/actions\/checkout/d'
mutant sparse 'kit: a sparse checkout' awk '{ print } /actions\/checkout/ { print "        with:"; print "          sparse-checkout: src" }'
mutant debug-build 'build: no cargo (or cross) release build' sed 's/--release //'
mutant no-sums 'checksums: no SHA256SUMS written' sed 's/sha256sum agentic-sdlc-\* > SHA256SUMS/ls agentic-sdlc-*/'
mutant sums-not-attached 'attach: gh release never attaches SHA256SUMS' sed 's/ SHA256SUMS --verify-tag/ --verify-tag/'
mutant no-release 'attach: nothing attaches files' sed '/gh release create/d'
mutant read-only 'permissions: no contents: write' sed 's/contents: write/contents: read/'
mutant commented-out 'trigger: no push trigger on a version tag' sed "s/^      - 'v\\*'/      # - 'v*'/"
mutant two-mac-runners 'macos: 2 jobs on a macOS runner' awk '{ print } /^  build:/ { print "    runs-on: macos-13" }'
mutant no-dispatch 'dispatch: no workflow_dispatch trigger with a required tag input' sed '/workflow_dispatch:/d'
mutant optional-tag 'dispatch: no workflow_dispatch trigger with a required tag input' sed 's/required: true/required: false/'
mutant no-shape-check 'dispatch: the tag is never held to' sed '/grep -Eq/d'
mutant shape-after-checkout 'dispatch: the tag is checked out before its shape is checked' awk '/name: The tag.s shape/ { print "      - uses: actions/checkout@v4" } { print }'
mutant branch-checkout 'dispatch: the checkout names no refs/tags/ ref' sed '/ref: refs\/tags\//d'
mutant ref-name 'dispatch: a step reads GITHUB_REF_NAME' sed 's/gh release create "$TAG"/gh release create "$GITHUB_REF_NAME"/'
mutant no-version-check 'version: the tag is never compared with VERSION' sed '/sed -n .*VERSION/d'
mutant version-not-tag 'version: the tag is never compared with VERSION' sed 's/test "$TAG" = /test "$GITHUB_SHA" = /'
mutant build-not-needing-tag 'dispatch: job build checks out the tag without needing the job that checks its shape' sed '/^  build:/,/^  build-macos:/{/needs: tag/d;}'
mutant write-all-jobs 'permissions: the workflow-level permissions grant write' sed 's/^  contents: read/  contents: write/'
mutant write-in-build 'permissions: contents: write granted 2 times' awk '{ print } /^  build-macos:/ { print "    permissions:"; print "      contents: write" }'
mutant no-history-required 'history: AGENTIC_SDLC_HISTORY is never set to required' sed '/AGENTIC_SDLC_HISTORY: required/d'
mutant shallow-build 'history: job build builds from a checkout without the tags' awk '/^  build:/ { b = 1 } /^  build-macos:/ { b = 0 } !(b && /fetch-depth: 0/)'
mutant shallow-macos 'history: job build-macos builds from a checkout without the tags' awk '/^  build-macos:/ { b = 1 } /^  publish:/ { b = 0 } !(b && /fetch-depth: 0/)'

# A gnu target with crt-static is static: the other arm of the rule, green.
sed -e 's/x86_64-unknown-linux-musl/x86_64-unknown-linux-gnu/' \
	-e 's/^          rustup target add/          RUSTFLAGS="-C target-feature=+crt-static" rustup target add/' \
	"$FIX/good.yml" >"$FIX/crt-static.yml"
out=$(release_findings "$FIX/crt-static.yml") &&
	pass "a gnu Linux target built with crt-static reads as statically linked" ||
	{ fail "a gnu Linux target built with crt-static draws findings"; printf '%s\n' "$out" | sed 's/^/        > /'; }

out=$(release_findings "$FIX/absent.yml")
[ $? = 1 ] && printf '%s\n' "$out" | grep -q '^no-workflow:' &&
	pass "an absent workflow is a finding, never a pass" ||
	fail "an absent workflow does not read as a finding"

# --- R1 -----------------------------------------------------------------------
banner "R1 release-workflow-publishes-four-platforms-with-sha256sums"
if out=$(release_findings "$RELEASE_WF"); then
	pass "R1: .github/workflows/kit-release.yml builds the four platforms on a version tag, statically linked on Linux, with the kit built in, and attaches SHA256SUMS"
else
	fail "R1: .github/workflows/kit-release.yml falls short of R1 ($(printf '%s\n' "$out" | grep -c .) finding(s))"
	printf '%s\n' "$out" | sed 's/^/        > /'
fi

# --- R4 -----------------------------------------------------------------------
banner "R4 cargo-install-at-a-tag-carries-that-tag"

# The comparator, read out of the program suite by name.
sed -n '/^tree_list() {$/,/^}$/p; /^tree_diff() {$/,/^}$/p' "$ROOT/tests/program.test.sh" >"$SCRATCH/comparator.sh"
if grep -q '^tree_diff() {$' "$SCRATCH/comparator.sh" && grep -q '^tree_list() {$' "$SCRATCH/comparator.sh"; then
	. "$SCRATCH/comparator.sh"
	HAVE_CMP=1
else
	HAVE_CMP=0
	fail "R4: tests/program.test.sh defines no tree_list or tree_diff at column 0 — no comparator to judge the carried files with"
fi

# carried <program> <dir> — run <program> bootstrap in a fresh, empty
# repository at <dir>; the fixture's bootstrap.sh does nothing, so what is
# left is what the program carries. Exit status is the program's.
carried() {
	mkdir -p "$2"
	t_git_identity "$2" "Release Suite" "release@example.invalid"
	(cd "$2" && "$1" bootstrap </dev/null >"$2.log" 2>&1)
}

# differences <a> <b> — the comparator's lines, a as the tag's side.
differences() {
	tree_diff "$1" "$2" | sed -e 's/^only-in-sh-arm:/only-in-the-tag:/' -e 's/^only-in-program-arm:/only-in-the-program:/'
}

FX_VERSION='9.9.9'
FX_LATER='9.9.10'
FX="$SCRATCH/fixture/agentic-sdlc"
if ! command -v cargo >/dev/null 2>&1; then
	fail "R4: cargo is not on PATH, so this suite cannot cargo install the program"
elif [ "$HAVE_CMP" = 1 ]; then
	# The tag fixture: this tree, a version no release has, a probe file, a
	# do-nothing bootstrap.sh — tagged, then moved past.
	t_kit_tree "$ROOT" "$FX"
	printf '#!/bin/sh\n# The release suite'\''s fixture: does nothing, so the carried files stay as written.\nexit 0\n' >"$FX/bootstrap.sh"
	chmod +x "$FX/bootstrap.sh"
	sed "s/^shared-layer:.*/shared-layer: $FX_VERSION/" "$FX/VERSION" >"$FX/VERSION.new" && mv "$FX/VERSION.new" "$FX/VERSION"
	mkdir -p "$FX/release-probe"
	printf 'carried at v%s\n' "$FX_VERSION" >"$FX/release-probe/at-the-tag.txt"
	t_git_identity "$FX" "Release Suite" "release@example.invalid"
	git -C "$FX" add -A >/dev/null
	git -C "$FX" commit -q -m "fixture: v$FX_VERSION"
	git -C "$FX" tag -a -m "v$FX_VERSION" "v$FX_VERSION"
	sed "s/^shared-layer:.*/shared-layer: $FX_LATER/" "$FX/VERSION" >"$FX/VERSION.new" && mv "$FX/VERSION.new" "$FX/VERSION"
	printf 'moved past the tag\n' >"$FX/release-probe/at-the-tag.txt"
	printf 'not at the tag\n' >"$FX/release-probe/after-the-tag.txt"
	git -C "$FX" add -A >/dev/null
	git -C "$FX" commit -q -m "fixture: past v$FX_VERSION"
	git -C "$FX" rev-parse -q --verify "refs/tags/v$FX_VERSION" >/dev/null &&
		pass "R4: the fixture holds tag v$FX_VERSION, with a later commit past it" ||
		fail "R4: the fixture's tag v$FX_VERSION was not made"

	# The tag's tree, as git hands it over.
	TAG_TREE="$SCRATCH/tag-tree"
	mkdir -p "$TAG_TREE"
	git -C "$FX" archive "v$FX_VERSION" | (cd "$TAG_TREE" && tar -xf -)
	[ -f "$TAG_TREE/release-probe/at-the-tag.txt" ] && [ ! -e "$TAG_TREE/release-probe/after-the-tag.txt" ] &&
		pass "R4: the tag's tree holds the tag's probe and not the later one" ||
		fail "R4: the tag's tree does not read as the tag — the comparison would be vacuous"

	# The cargo-install arm.
	INSTALL="$SCRATCH/install"
	CARGO_HOME="$SCRATCH/cargo-home" CARGO_TARGET_DIR="$SCRATCH/install-target" \
		cargo install --quiet --git "file://$FX" --tag "v$FX_VERSION" --root "$INSTALL" agentic-sdlc \
		>"$SCRATCH/install.log" 2>&1
	in_rc=$?
	INSTALLED="$INSTALL/bin/agentic-sdlc"
	if [ "$in_rc" = 0 ] && [ -x "$INSTALLED" ]; then
		pass "R4: cargo install --git <fixture> --tag v$FX_VERSION installs agentic-sdlc"
	else
		fail "R4: cargo install --git <fixture> --tag v$FX_VERSION exited $in_rc, or left no $INSTALLED"
		tail -15 "$SCRATCH/install.log" | sed 's/^/        | /'
		INSTALLED=''
	fi

	# The ready-built arm: the release workflow's recipe — a checkout of the
	# tag, a release build.
	CLONE="$SCRATCH/clone/agentic-sdlc"
	READY=''
	if git clone -q --branch "v$FX_VERSION" "$FX" "$CLONE" 2>"$SCRATCH/clone.log" &&
		READY=$(CARGO_HOME="$SCRATCH/cargo-home" CARGO_TARGET_DIR="$SCRATCH/ready-target" \
			t_build_program "$CLONE" "$SCRATCH/ready.log"); then
		pass "R4: a release build from a checkout of v$FX_VERSION builds the ready-built program"
	else
		fail "R4: the ready-built program could not be built from a checkout of v$FX_VERSION"
		READY=''
		tail -15 "$SCRATCH/ready.log" "$SCRATCH/clone.log" 2>/dev/null | sed 's/^/        | /'
	fi

	if [ -n "$INSTALLED" ]; then
		expect_exit 0 "R4: the installed agentic-sdlc version exits 0" -- "$INSTALLED" version
		if printf '%s\n' "$T_OUT" | tr -s ' \t' '\n\n' | grep -qxF "$FX_VERSION"; then
			pass "R4: the installed program reports $FX_VERSION, the tag's version"
		else
			fail "R4: the installed program does not report $FX_VERSION, the tag's version"
			[ -n "$T_OUT" ] && printf '%s\n' "$T_OUT" | sed 's/^/        > /'
		fi

		if carried "$INSTALLED" "$SCRATCH/carried-installed"; then
			pass "R4: the installed program's bootstrap writes the files it carries"
			diffs=$(differences "$TAG_TREE" "$SCRATCH/carried-installed")
			if [ -z "$diffs" ]; then
				pass "R4: the installed program carries the tag's files, file for file"
			else
				fail "R4: the installed program's files differ from the tag's ($(printf '%s\n' "$diffs" | grep -c .) difference(s))"
				printf '%s\n' "$diffs" | head -40 | sed 's/^/        > /'
			fi
		else
			fail "R4: the installed program's bootstrap failed"
			sed 's/^/        | /' "$SCRATCH/carried-installed.log"
		fi
	fi

	if [ -n "$INSTALLED" ] && [ -n "$READY" ]; then
		expect_exit 0 "R4: the ready-built agentic-sdlc version exits 0" -- "$READY" version
		ready_version=$T_OUT
		expect_exit 0 "R4: the installed agentic-sdlc version exits 0, again" -- "$INSTALLED" version
		[ "$ready_version" = "$T_OUT" ] &&
			pass "R4: the installed and the ready-built program report the same version" ||
			fail "R4: the installed program reports '$T_OUT', the ready-built '$ready_version'"
		if carried "$READY" "$SCRATCH/carried-ready"; then
			diffs=$(tree_diff "$SCRATCH/carried-ready" "$SCRATCH/carried-installed" |
				sed -e 's/^only-in-sh-arm:/only-in-the-ready-built:/' -e 's/^only-in-program-arm:/only-in-the-installed:/')
			if [ -z "$diffs" ]; then
				pass "R4: the installed program carries the same kit files as the ready-built one"
			else
				fail "R4: the installed program's kit files differ from the ready-built one's ($(printf '%s\n' "$diffs" | grep -c .) difference(s))"
				printf '%s\n' "$diffs" | head -40 | sed 's/^/        > /'
			fi
		else
			fail "R4: the ready-built program's bootstrap failed"
			sed 's/^/        | /' "$SCRATCH/carried-ready.log"
		fi
	fi
fi

t_done "the release: four platforms with SHA256SUMS, and cargo install at a tag"
