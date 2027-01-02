#!/bin/sh
# scripts/replay.kit.sh — the REVIEW REPLAY: measure /review-pr on this
# repository's past pull requests whose outcome is known (PRD-16). Kit-only,
# never shipped: bootstrap.sh's KIT_ONLY list deletes it with its suite.
#
#   sh scripts/replay.kit.sh cases [--refreeze]
#   sh scripts/replay.kit.sh run [--trials <1..5>] [--set test|tuning] [--dry-run]
#   sh scripts/replay.kit.sh judge --label|--check|--status
#   sh scripts/replay.kit.sh report
#
# `cases` (T-100) builds the replay's cases from git history, run from any
# checkout of the repository:
#
# - A LANDING is a merge commit on the default branch's first-parent history
#   whose message opens `Merge pull request #<N> `; its PR is <N>, its title
#   the message's first non-blank line after that one, the landing script's
#   idempotency marker passed over. The default branch is origin/HEAD, else
#   `main`, else `master`.
# - A REPAIRING LANDING is one whose title opens with the type `fix` or
#   `revert`, as the outcome recorder (`trace.sh outcomes`) reads it:
#   `^(fix|revert)(\([^)]*\))?!?:`. Its repaired lines are the lines its diff
#   against its first parent removed or rewrote; git blame at that parent
#   names the commit each came from, and the landing that brought that commit
#   names the PR. A commit no landing brought (a direct push) names none.
# - A DEFECT CASE is a PR one repairing landing's lines blame to, the two
#   merges' committer dates under the fix window apart (whole days, rounded
#   down). Its ANSWER KEY is a `key-fix:` line — the repairing PR and its
#   title — and one `key: <path> <start>[-<end>]` line per run of the
#   repaired lines that PR wrote, numbered and named as the commit that wrote
#   them has them.
# - A repairing landing whose lines blame to more than one PR makes a defect
#   case of each PR inside the window (T-183, the operator's amendment of
#   2026-12-06): each one's key-fix group also carries one `key-also:` line,
#   every PR the repairing landing's lines blame to, in number order. Lines
#   that blame to no landed PR make no case.
# - A CONTROL CASE is a PR landed longer ago than the fix window whose lines
#   no repairing landing, at any distance, touched.
#
# The fix window is the kit's trace policy's TRACE_FIX_WINDOW_DAYS
# (scripts/trace.kit.config.sh), 30 days when unset or unusable — so "fixed"
# means what it means to the outcome recorder.
#
# The files live under `.replay/` at the root checkout (gitignored, like
# `.retro/`): one `cases/pr-<N>` per case, `<field>: <value>` lines (kind, pr,
# reviewed — the merge's second parent, base — its first, merged — the merge's
# committer date in UTC, and a defect's key), and `split`, one `<set> <pr>`
# line per case, `test` or `tuning`. With no split, the newest third of the
# defect cases and the newest third of the control cases, each kind by merge
# date and each third rounded up, become the FIXED TEST SET and the split is
# frozen; later runs add new cases to the tuning set, and only `--refreeze`
# splits again, printing the old and new test set sizes. A file is written
# only when its content changed, so a second run on an unchanged history
# writes nothing.
#
# Exit 0 done, 2 a caller error, a history git could not read (no case file
# touched) or a file under `.replay/` that could not be written.
#
# `run` (T-102) reviews each case of a set — `--set test`, the default, or
# `tuning`, the cases the judge's labels are drawn from — `--trials` times,
# 1 by default and from 1 to 5 (anything else is exit 2, before any spawn):
#
# - Each case is checked out, detached at its reviewed commit, in a throwaway
#   worktree under scratch, removed when the case's trials end — or when the
#   run stops, whichever way.
# - Each trial stages the review worker contract
#   (.agents/prompts/review-worker.md) the way the skill dispatcher stages a
#   handed-back review: the case's `git diff <base>...<reviewed>` as a file,
#   the PR's merge message less its first line (its title and body) as the
#   spec, the commit named as REVIEWED. It spawns the reviewer the kit's tier
#   resolver names, then stages the verifier contract — the dispatcher's own
#   verifier role, read from src/skill_dispatch/verifier-role.txt, before the
#   same worker contract — with that trial's kit findings, the reviewer's report's
#   findings in the dispatcher's `findings` shape, and no pins, and spawns
#   the verifier the kit wrapper's cross-provider walk names.
# - A spawn goes through scripts/agent-dispatch.sh on a copy of the tier
#   policy that maps the resolved model and, for the session's own agent
#   harness (Claude Code), adds the replay's own template asking for its JSON
#   envelope (T-101). The forge's token variables are unset and GH_CONFIG_DIR
#   points at an empty directory, so no forge credential reaches a worker;
#   TRACE_DIR is empty for the spawn, so the dispatcher records nothing.
# - Each trial is stored under `.replay/runs/<run>/pr-<N>/trial-<k>/`, <run>
#   an id `trace.sh id` mints, per
#   role: `<role>.envelope` (what the agent harness printed), `<role>.report`
#   (the report: the envelope's `result` for a JSON envelope, the envelope
#   itself otherwise), `<role>.usage` (T-101's shape: one `<model> <tok_in>
#   <tok_out> <tok_cache_w> <tok_cache_r>` line per model, or `missing
#   <reason>`) and `<role>.check` (`valid`, or why not: the broker's
#   `--validate`, which posts nothing). A failed spawn leaves
#   `<role>.failed`, its failure signature; the verifier does not run on a
#   trial whose reviewer failed or returned an invalid report.
# - A spawn failing with the same failure signature (scripts/failure-signature.sh)
#   three times in a row stops the run, exit 1, the signature printed; a
#   spawn that succeeds starts the count again.
# - A check that could not run — the broker ending on any status but 0, a valid
#   report, or 65, one that fails the contract: an agentic-sdlc program older
#   than these scripts, say — stops the run, exit 1, naming the program, and
#   leaves no `<role>.check`: it says nothing of the report (T-243).
# - A reviewer or verifier whose agent harness has no confined replay
#   template — the session's own Claude Code has the replay's restricted one;
#   any other needs AGENT_HARNESS_<TOKEN>_REPLAY_CONFINED='yes' in the tier
#   policy — is refused before any spawn, exit 2, `--dry-run` too.
# - `--dry-run` resolves both models and prints the cases, trials and spawns
#   the run would make, and spawns, stages and stores nothing.
#
# `judge` (T-103) checks the judge against the operator's labels before any
# of its matches count:
#
# - A PAIR is one finding of a stored reviewer report the broker found valid,
#   on a defect case of the tuning set, with that case's answer key. A control
#   has no key, and a test-set case is never shown.
# - `--label` shows each pair not yet labelled on stdout, one at a time — the
#   finding and its key — and reads the operator's answer as one line on
#   stdin, `match` or `no-match`, appending it to `.replay/judge/labels`
#   (`<label> <run> <pr> <trial> <finding id>`, tab-separated). End of input
#   stops it, the labels so far kept.
# - `--check` asks the judge every labelled pair: the `mechanical judge` the
#   kit's tier policy maps (ADR-0055), the rank-or-verify shape, one pair per
#   spawn, through scripts/agent-dispatch.sh as `run` spawns. Its question is
#   scripts/replay-judge.kit.md, naming a directory that holds the finding
#   and the key as two files — state, never spliced into the question; it
#   answers `match <p>` and `no-match <p>`, the higher its answer. A finding
#   citing no file the key names is `no-match` with no spawn. The agreement
#   is appended to `.replay/judge/checks` — `valid|invalid
#   <agreed>/<labelled> prompt:<hash> model:<harness>:<model> at:<utc>`, the
#   hash git's of the question file — each pair's answer written to
#   `.replay/judge/answers`, and `judge: valid <agreed>/<labelled>` printed at
#   90% or more, exit 0, else `judge: invalid <agreed>/<labelled>`, exit 1. A
#   failed spawn stops it, exit 2, recording no check.
# - `--status` prints `judge: valid`, `judge: invalid` — the last check
#   failed — or `judge: unchecked`: no check yet, or the question's hash or
#   the judge's model differs from the last passing check's.
#
# `report` (T-104) reads the newest stored run on the fixed test set:
#
# - With a valid judge (`judge --status`) it prints `recall-raw:`,
#   `recall-confirmed:` and `recall-with-verifier:` — the share of the defect
#   cases' trials in which the judge matched a kit finding to the key, one
#   the verifier also confirmed, or such a one or a finding of the
#   verifier's own — and `pass^<k>:` for k from 1 to the run's trials, the
#   chance that k of a case's trials drawn without replacement all matched
#   raw, C(c,k)/C(n,k) averaged over the defect cases. The judge is asked as
#   `judge --check` asks it, the finding and the key as state.
# - With an unchecked or invalid judge those lines give way to
#   `judge: unchecked` or `judge: invalid`.
# - Either way it prints `false-alarm:`, the share of the control cases'
#   trials whose kit review raised a CRITICAL or HIGH finding.
#
# - Then (T-105) `tokens-per-review:` and `cost-per-review:` — every model's
#   four stored counts, the reviewer's and the verifier's, over the run's
#   reviews (one per trial), and those counts priced by the trace policy's
#   TRACE_PRICE_<MODEL> table, USD per million tokens. A trial with a spawn
#   whose usage is `missing <reason>` is counted on `usage-missing:`, and the
#   cost reads `partial`, as it does when a model has no price.
# - Against the previous test-set run — the one just older than the newest —
#   one `verdict:` line: `better` when recall rose and cost per review did not,
#   or cost fell and recall did not, `worse` when recall fell and cost did not
#   fall, `flag` otherwise; `verdict: not comparable — <why>` in its place when
#   the two runs' case lists differ or the previous run was read through
#   another judge. Recall here is raw. Each reading is kept as
#   `<run>/measure`, the judge on its first line, so a run keeps the judge it
#   was read through; a previous run never read through a valid judge is
#   not comparable, since it keeps none.
#
# A ratio is written with at most two decimals and no trailing zero, then its
# counts (`0.6 3/5`). A trial whose report the broker did not find valid
# found nothing.
#
# The replay records no trace event: its own files are its record (PRD-16 §7).

set -u

KIT=$(cd "$(dirname "$0")/.." && pwd)

usage() {
	echo "usage: sh scripts/replay.kit.sh cases [--refreeze]" >&2
	echo "       sh scripts/replay.kit.sh run [--trials <1..5>] [--set test|tuning] [--dry-run]" >&2
	echo "       sh scripts/replay.kit.sh judge --label|--check|--status" >&2
	echo "       sh scripts/replay.kit.sh report" >&2
	exit 2
}
die() {
	echo "x replay: $1" >&2
	exit 2
}

# fix_window — print the fix window in days: the kit's trace policy's
# TRACE_FIX_WINDOW_DAYS when it is a whole number from 1, else 30, saying so
# on stderr when a value was set and unusable. Only the file sets it.
fix_window() {
	_fw_v=$(
		TRACE_FIX_WINDOW_DAYS=
		[ -f "$KIT/scripts/trace.kit.config.sh" ] && . "$KIT/scripts/trace.kit.config.sh" >/dev/null 2>&1
		printf '%s' "${TRACE_FIX_WINDOW_DAYS:-}"
	)
	case $_fw_v in
	'') echo 30 && return 0 ;;
	*[!0-9]*) ;;
	*)
		_fw_n=$(printf '%s' "$_fw_v" | sed 's/^0*//')
		[ -n "$_fw_n" ] && echo "$_fw_n" && return 0
		;;
	esac
	echo "replay: TRACE_FIX_WINDOW_DAYS='$_fw_v' in scripts/trace.kit.config.sh is not a whole number of days from 1 — the 30-day fix window holds" >&2
	echo 30
}

# default_ref — the default branch's tip, as a ref git resolves.
default_ref() {
	for _dr in refs/remotes/origin/HEAD refs/heads/main refs/heads/master; do
		git rev-parse -q --verify "$_dr^{commit}" >/dev/null && echo "$_dr" && return 0
	done
	echo HEAD
}

# sync_file <new> <dest> — replace <dest> with <new> only when they differ,
# atomically: copy to `<dest>.new` beside it, then rename over it, so no
# reader ever sees <dest> half-written. Prints `1` when it wrote, nothing
# otherwise; a failed copy leaves <dest> as it was and no `.new` behind.
sync_file() {
	cmp -s "$1" "$2" 2>/dev/null && return 0
	mkdir -p "$(dirname "$2")"
	if cp "$1" "$2.new" && mv -f "$2.new" "$2"; then
		echo 1
	else
		rm -f "$2.new"
		return 1
	fi
}

cmd_cases() {
	refreeze=no
	for _a in "$@"; do
		case $_a in
		--refreeze) refreeze=yes ;;
		*) usage ;;
		esac
	done
	git rev-parse --git-dir >/dev/null 2>&1 || die "cases: not inside a git repository — the cases are read from its history"
	common=$(git rev-parse --path-format=absolute --git-common-dir) || die "cases: git named no common directory"
	out="$(dirname "$common")/.replay"
	window=$(fix_window)
	now=$(date +%s)
	ref=$(default_ref)
	tab=$(printf '\t')
	tmp=$(mktemp -d "${TMPDIR:-/tmp}/replay.XXXXXX") || die "cases: no scratch directory"
	trap 'rm -rf "$tmp"' EXIT INT TERM

	# landings: <merge> <first parent> <second parent> <ct> <utc date> <pr> <title>
	# Read to a file first: a history git could not read is a failed run, never
	# an empty one, which would delete every case file below.
	TZ=UTC git log --first-parent --merges --date=format-local:%Y-%m-%dT%H:%M:%SZ \
		--format='%x01%H%x09%P%x09%ct%x09%cd%n%B' "$ref" -- >"$tmp/log" ||
		die "cases: git could not read the history of $ref — no case file was touched"
	awk -F '\t' '
		function flush() { if (sha != "" && pr != "") print sha "\t" p1 "\t" p2 "\t" ct "\t" cd "\t" pr "\t" title; sha = "" }
		/^\001/ { flush(); sha = substr($1, 2); split($2, ps, " "); p1 = ps[1]; p2 = ps[2]; ct = $3; cd = $4; ln = 0; pr = ""; title = ""; next }
		{
			ln++
			if (ln == 1) { if (match($0, /^Merge pull request #[0-9]+ /)) pr = substr($0, 21, RLENGTH - 21); next }
			if ($0 ~ /^<!-- idempotency: key=[^ ]* -->$/) next
			if (title == "" && $0 !~ /^[ \t]*$/) { title = $0; gsub(/\t/, " ", title); sub(/^[ ]+/, "", title) }
		}
		END { flush() }' "$tmp/log" | awk -F '\t' '!seen[$6]++' >"$tmp/landings"

	# map: <commit> <pr> for every commit a landing brought, the merge included.
	# Every git read below goes to a scratch file first and a failure stops the
	# run before any case file is touched: a lost read would silently move a
	# PR between defect and control.
	while IFS=$tab read -r _m _p1 _p2 _ct _cd _pr _t; do
		printf '%s\t%s\n' "$_m" "$_pr"
		if [ -n "$_p2" ]; then
			git rev-list "$_p2" "^$_p1" >"$tmp/revs" ||
				die "cases: git could not read the history of PR #$_pr (rev-list) — no case file was touched"
			sed "s/\$/$tab$_pr/" "$tmp/revs"
		fi
	done <"$tmp/landings" >"$tmp/map"

	# hits: <fix pr> <culprit pr, or - for no landing's> <path> <line> per line
	# a repairing landing removed or rewrote, as blame at its first parent
	# names the commit, path and line number that wrote it.
	: >"$tmp/hits"
	awk -F '\t' '$7 ~ /^(fix|revert)(\([^)]*\))?!?:/' "$tmp/landings" >"$tmp/fixes"
	while IFS=$tab read -r _m _p1 _p2 _ct _cd _pr _t; do
		git -c core.quotePath=false diff -U0 --no-color --no-ext-diff --no-renames --src-prefix=a/ --dst-prefix=b/ "$_p1" "$_m" >"$tmp/diff" ||
			die "cases: git could not read the history of fix #$_pr (diff) — no case file was touched"
		awk '
			/^diff --git / { hdr = 1; f = ""; next }
			hdr && /^--- / { f = substr($0, 5); sub(/\t$/, "", f); if (f == "/dev/null") f = ""; else sub(/^a\//, "", f); next }
			/^@@ -/ { hdr = 0; if (f == "") next; n = split($2, r, ","); st = substr(r[1], 2) + 0; c = n > 1 ? r[2] + 0 : 1; if (c > 0) print f "\t" st "\t" c }' "$tmp/diff" >"$tmp/hunks"
		: >"$tmp/blame"
		while IFS=$tab read -r _f _st _n; do
			git blame --line-porcelain -L "$_st,+$_n" "$_p1" -- "$_f" >"$tmp/porcelain" ||
				die "cases: git could not read the history of fix #$_pr (blame of $_f) — no case file was touched"
			awk '
				/^[0-9a-f]+ [0-9]+ [0-9]+( [0-9]+)?$/ && length($1) == 40 { c = $1; o = $2; next }
				/^filename / { print c "\t" o "\t" substr($0, 10) }' "$tmp/porcelain" >>"$tmp/blame"
		done <"$tmp/hunks"
		awk -F '\t' -v fx="$_pr" 'FILENAME == ARGV[1] { pr[$1] = $2; next } { print fx "\t" (($1 in pr) ? pr[$1] : "-") "\t" $3 "\t" $2 }' \
			"$tmp/map" "$tmp/blame" >>"$tmp/hits"
	done <"$tmp/fixes"

	# Judge each PR a repairing landing's lines blame to: a defect when the
	# landing came inside the window after it, touched either way.
	# verdicts: T <culprit> | D <culprit> <fix>
	# also: <fix> <every PR its lines blame to, in number order>, for a
	# landing whose lines blame to more than one.
	awk -F '\t' -v w="$window" -v also="$tmp/also" '
		FILENAME == ARGV[1] { ct[$6] = $4; next }
		$2 == "-" { next }
		!(($1, $2) in seen) { seen[$1, $2] = 1; n[$1]++; prs[$1, n[$1]] = $2 }
		END {
			for (fx in n) {
				m = n[fx]
				for (a = 1; a <= m; a++) for (b = a + 1; b <= m; b++)
					if (prs[fx, b] + 0 < prs[fx, a] + 0) { t = prs[fx, a]; prs[fx, a] = prs[fx, b]; prs[fx, b] = t }
				l = ""
				for (a = 1; a <= m; a++) {
					c = prs[fx, a]; l = l " " c; print "T\t" c
					d = int((ct[fx] - ct[c]) / 86400)
					if (d >= 0 && d < w) print "D\t" c "\t" fx
				}
				if (m > 1) print fx "\t" substr(l, 2) > also
			}
		}' "$tmp/landings" "$tmp/hits" >"$tmp/verdicts"
	[ -f "$tmp/also" ] || : >"$tmp/also"

	# The answer keys: <culprit> <fix> <path> <range>, one per run of a defect's
	# repaired lines, numbered as the commit that wrote them numbers them.
	awk -F '\t' 'FILENAME == ARGV[1] { if ($1 == "D") want[$3, $2] = 1; next } ($1, $2) in want { print $2 "\t" $1 "\t" $3 "\t" $4 }' \
		"$tmp/verdicts" "$tmp/hits" | LC_ALL=C sort -t "$tab" -k1,1n -k2,2n -k3,3 -k4,4n -u | awk -F '\t' '
		function out() { if (k != "") print k "\t" (lo == hi ? lo : lo "-" hi) }
		{ key = $1 "\t" $2 "\t" $3; if (key == k && $4 == hi + 1) { hi = $4; next } out(); k = key; lo = hi = $4 }
		END { out() }' >"$tmp/keys"

	# The case files, built in scratch: a defect per D verdict, its key-fix
	# groups in the repairing landings' merge order, each with its key-also:
	# line when that landing blames several PRs, and a control per PR older
	# than the window that no repairing landing touched.
	mkdir -p "$tmp/cases"
	awk -F '\t' -v now="$now" -v w="$window" -v dir="$tmp/cases" '
		function head(p, k,   f) { split(L[p], f, "\t"); return "kind: " k "\npr: " p "\nreviewed: " f[3] "\nbase: " f[2] "\nmerged: " f[5] "\n" }
		FILENAME == ARGV[1] { L[$6] = $0; ct[$6] = $4; title[$6] = $7; order[++n] = $6; next }
		FILENAME == ARGV[2] { if ($1 == "T") touched[$2] = 1; if ($1 == "D") defect[$2] = 1; next }
		FILENAME == ARGV[3] { also[$1] = "key-also: " $2 "\n"; next }
		{ key[$1, $2] = key[$1, $2] "key: " $3 " " $4 "\n"; if (!(($1, $2) in seen)) { seen[$1, $2] = 1; fixes[$1] = fixes[$1] " " $2 } }
		END {
			for (i = 1; i <= n; i++) {
				p = order[i]; file = dir "/pr-" p
				if (p in defect) {
					s = head(p, "defect")
					m = split(substr(fixes[p], 2), fl, " ")
					for (a = 1; a <= m; a++) for (b = a + 1; b <= m; b++)
						if (ct[fl[b]] < ct[fl[a]] || (ct[fl[b]] == ct[fl[a]] && fl[b] + 0 < fl[a] + 0)) { t = fl[a]; fl[a] = fl[b]; fl[b] = t }
					for (a = 1; a <= m; a++) s = s "key-fix: " fl[a] " " title[fl[a]] "\n" also[fl[a]] key[p, fl[a]]
					printf "%s", s > file; close(file)
				} else if (!(p in touched) && now - ct[p] >= w * 86400) {
					printf "%s", head(p, "control") > file; close(file)
				}
			}
		}' "$tmp/landings" "$tmp/verdicts" "$tmp/also" "$tmp/keys"

	# Write what changed, remove a case history no longer makes.
	# A write or removal that fails is counted, never read as "unchanged".
	written=0 failed=0
	for _f in "$tmp"/cases/pr-*; do
		[ -f "$_f" ] || continue
		_w=$(sync_file "$_f" "$out/cases/${_f##*/}") || failed=$((failed + 1))
		[ -n "$_w" ] && written=$((written + 1))
	done
	for _f in "$out"/cases/pr-*; do
		[ -f "$_f" ] && [ ! -f "$tmp/cases/${_f##*/}" ] || continue
		if rm -f "$_f" && [ ! -e "$_f" ]; then written=$((written + 1)); else failed=$((failed + 1)); fi
	done

	# The cases in merge order: <pr> <kind>.
	awk -F '\t' 'FILENAME == ARGV[1] { ct[$6] = $4; next } FNR == 1 { p = FILENAME; sub(/.*\/pr-/, "", p) } /^kind: / { print ct[p] "\t" p "\t" substr($0, 7) }' \
		"$tmp/landings" "$tmp"/cases/pr-* 2>/dev/null | LC_ALL=C sort -t "$tab" -k1,1n -k2,2n | cut -f2,3 >"$tmp/order"
	total=$(grep -c . "$tmp/order")

	# The split: frozen once, appended to after, re-split only on --refreeze.
	# Each kind is split on its own: the newest third of its cases, rounded up.
	if [ "$total" -gt 0 ] && { [ ! -f "$out/split" ] || [ "$refreeze" = yes ]; }; then
		awk -F '\t' '
			NR == FNR { n[$2]++; next }
			{ r[$2]++; print (r[$2] > n[$2] - int((n[$2] + 2) / 3) ? "test" : "tuning") " " $1 }' "$tmp/order" "$tmp/order" >"$tmp/split"
		if [ -f "$out/split" ]; then
			echo "refrozen: test set $(grep -c '^test ' "$out/split") -> $(grep -c '^test ' "$tmp/split")"
		fi
	elif [ -f "$out/split" ]; then
		cp "$out/split" "$tmp/split"
		cut -f1 "$tmp/order" | awk 'FILENAME == ARGV[1] { have[$2] = 1; next } !($1 in have) { print "tuning " $1 }' "$out/split" - >>"$tmp/split"
	fi
	if [ -f "$tmp/split" ]; then
		_w=$(sync_file "$tmp/split" "$out/split") || failed=$((failed + 1))
		[ -n "$_w" ] && written=$((written + 1))
	fi

	awk -F '\t' -v split_file="$out/split" '
		BEGIN { while ((getline l < split_file) > 0) { split(l, a, " "); set[a[2]] = a[1] } }
		{ c[$2]++; if (set[$1] == "test") t[$2]++ }
		END {
			printf "cases: %d defect, %d control\n", c["defect"], c["control"]
			printf "test set: %d defect, %d control\n", t["defect"], t["control"]
		}' "$tmp/order"
	echo "written: $written file(s) under $out"
	[ "$failed" -eq 0 ] || die "cases: $failed file(s) under $out could not be written"
}

# --- run (T-102) -------------------------------------------------------------

# The replay's own template for the session's own agent harness (T-101): the
# CLI's JSON envelope carries the reply and its token usage. The Claude Code
# adapter's restricted path (its README): --tools leaves only the read tools,
# --restricted confines them to the working directory — the case's worktree —
# and the --add-dir the policy copy appends, the case's staged files, and
# ignores the reviewed commit's project settings; --strict-mcp-config admits
# no tool server. So no read reaches a credential under HOME or an answer key
# under the root's .replay/ (R11); the worker writes nothing.
REPLAY_CLAUDE_CODE_CMD='claude -p --output-format json --restricted --tools Read,Grep,Glob --strict-mcp-config --add-dir {stage} {model_flag} < {prompt_file}'
REPLAY_CLAUDE_CODE_MODEL_FLAG='--model {model}'

# spawn_env_keeps <name> — exit 0 for a variable a worker may inherit: what
# the agent CLI runs on (its PATH, HOME, locale, terminal, temporary and XDG
# directories, proxy and CA settings) and authenticates to its model with
# (ANTHROPIC_*, CLAUDE_*, OPENAI_*, CODEX_HOME, GEMINI_*), and the agent
# dispatcher's own depth and budget. Everything else — a forge token, an SSH
# agent, an askpass helper, a cloud credential — never reaches a worker.
spawn_env_keeps() {
	case $1 in
	PATH | HOME | TMPDIR | LANG | LANGUAGE | TERM | USER | LOGNAME | SHELL | TZ) return 0 ;;
	LC_* | XDG_CONFIG_HOME | XDG_DATA_HOME | XDG_CACHE_HOME | XDG_STATE_HOME) return 0 ;;
	HTTPS_PROXY | HTTP_PROXY | NO_PROXY | https_proxy | http_proxy | no_proxy) return 0 ;;
	SSL_CERT_FILE | SSL_CERT_DIR | NODE_EXTRA_CA_CERTS) return 0 ;;
	ANTHROPIC_* | CLAUDE_* | OPENAI_* | CODEX_HOME | GEMINI_*) return 0 ;;
	AGENT_DISPATCH_DEPTH | AGENT_DISPATCH_BUDGET_*) return 0 ;;
	esac
	return 1
}

# resolve <form> [domain] — the kit wrapper's answer for the reviewer tier,
# quiet, from the kit's root.
resolve() { (cd "$KIT" && AGENTS_TIER_QUIET=1 sh scripts/agents.kit.sh "$1" reviewer ${2:+"$2"} 2>/dev/null); }

# confined <role> <agent harness token> — refuse, exit 2, an agent harness
# with no confined replay template (R11, failing closed): the session's own
# Claude Code is confined by the replay's restricted template above, and any
# other agent harness only by the tier policy declaring its own template
# confined to the case's worktree and staged files with
# AGENT_HARNESS_<TOKEN>_REPLAY_CONFINED='yes'. Read before any spawn.
confined() {
	[ "$2" = claude-code ] && return 0
	_c_key="AGENT_HARNESS_$(printf '%s' "$2" | tr 'a-z-' 'A-Z_')_REPLAY_CONFINED"
	_c_val=$(sh -c '. "$1" >/dev/null 2>&1; eval "printf %s \"\${$2:-}\""' _ "$policy" "$_c_key")
	[ "$_c_val" = yes ] ||
		die "the $1 agent harness '$2' has no confined replay template — declare $_c_key='yes' in $policy only for a template confined to the case's worktree and staged files"
}

# spawn_policy <value> <dest> <stage> [<variable>] — the tier policy with the
# reviewer tier (or <variable>, the judge's) mapped to <value> alone and, for
# the session's own agent harness, the replay's template declared as the
# copy's one agent harness, its --add-dir <stage>: the copy serves one case's
# or one pair's spawns, so it never reads the policy's own list (the resolver
# alone does).
spawn_policy() {
	case $3 in /*) ;; *) die "the staging directory '$3' is not absolute" ;; esac
	case $3 in *[!A-Za-z0-9_./-]*) die "the staging directory '$3' holds a character a command template cannot carry — point TMPDIR elsewhere" ;; esac
	{
		cat "$policy"
		case ${4:-AGENT_TIER_REVIEWER} in
		AGENT_TIER_REVIEWER) printf '\nAGENT_TIER_REVIEWER=%s\nAGENT_TIER_REVIEWER_FALLBACK=\n' "'$1'" ;;
		*) printf '\n%s=%s\n' "$4" "'$1'" ;;
		esac
		case $1 in claude-code:*)
			printf "AGENT_HARNESSES='claude-code'\n"
			printf "AGENT_HARNESS_CLAUDE_CODE_CMD='%s'\n" "$(printf '%s\n' "$REPLAY_CLAUDE_CODE_CMD" | sed "s#{stage}#$3#")"
			printf "AGENT_HARNESS_CLAUDE_CODE_MODEL_FLAG='%s'\n" "$REPLAY_CLAUDE_CODE_MODEL_FLAG"
			;;
		esac
	} >"$2"
}

# render <contract> <lead> <spec note> — the dispatcher's staged prompt: the
# lead naming the commit and the staged diff, then the contract, its editor
# header stripped and its markers filled in one pass. Reads $sha, $base,
# $stage and $case_spec.
render() {
	printf '%s The commit to review is %s — `git rev-parse %s` when this review was staged — and `git diff %s...%s` is staged at %s.%s Wherever the text below tells you to run either command, read those instead, and report that sha as REVIEWED.\n\n' \
		"$2" "$sha" "$sha" "$base" "$sha" "$stage/diff" "$3"
	R_BRANCH=$sha R_BASE=$base R_SPEC=$(cat "$case_spec") awk '
		BEGIN { n = split("BRANCH BASE SPEC", k, " "); for (i = 1; i <= n; i++) v["%%" k[i] "%%"] = ENVIRON["R_" k[i]] }
		NR == 1 && $0 == "<!--" { hdr = 1; next }
		hdr { if ($0 == "-->") { hdr = 0; lead = 1 }; next }
		lead && $0 == "" { next }
		{
			lead = 0; line = $0; out = ""
			while (match(line, /%%(BRANCH|BASE|SPEC)%%/)) {
				out = out substr(line, 1, RSTART - 1) v[substr(line, RSTART, RLENGTH)]
				line = substr(line, RSTART + RLENGTH)
			}
			print out line
		}' "$1"
}

# envelope_split <role> — from <role>.envelope, write <role>.report and
# <role>.usage in the trial directory $td.
envelope_split() {
	_e="$td/$1.envelope"
	if [ ! -s "$_e" ]; then
		: >"$td/$1.report"
		echo 'missing no-envelope' >"$td/$1.usage"
		return 0
	fi
	case $(sed -n '/[^[:space:]]/{s/^[[:space:]]*//p;q;}' "$_e") in
	'{'*)
		if ! command -v node >/dev/null 2>&1; then
			cp "$_e" "$td/$1.report"
			echo 'missing no-parser' >"$td/$1.usage"
			return 0
		fi
		node -e '
			const fs = require("fs");
			const [, env, report, usage] = process.argv;
			const nl = String.fromCharCode(10);
			let o = null;
			try { o = JSON.parse(fs.readFileSync(env, "utf8")); } catch (e) { o = null; }
			const r = o && typeof o.result === "string" ? o.result : null;
			fs.writeFileSync(report, r === null ? fs.readFileSync(env) : (r.endsWith(nl) ? r : r + nl));
			const mu = o && o.modelUsage;
			if (!mu || typeof mu !== "object" || !Object.keys(mu).length) { fs.writeFileSync(usage, "missing no-usage" + nl); process.exit(0); }
			const count = (x) => Number.isInteger(x) && x >= 0;
			const lines = [];
			for (const [key, u] of Object.entries(mu)) {
				const model = key.replace(/\[[^\]]*\]$/, "");
				const t = [u && u.inputTokens, u && u.outputTokens, u && u.cacheCreationInputTokens, u && u.cacheReadInputTokens];
				if (!model || /[\s"'"'"'\\]/.test(model) || !t.every(count)) { fs.writeFileSync(usage, "missing shape" + nl); process.exit(0); }
				lines.push([model, ...t].join(" "));
			}
			fs.writeFileSync(usage, lines.join(nl) + nl);
		' "$_e" "$td/$1.report" "$td/$1.usage" 2>/dev/null || {
			cp "$_e" "$td/$1.report"
			echo 'missing shape' >"$td/$1.usage"
		}
		;;
	*)
		cp "$_e" "$td/$1.report"
		echo 'missing no-usage' >"$td/$1.usage"
		;;
	esac
}

# spawn <role> <policy copy> <prompt> [<tier> [<domain>]] — run one worker,
# the reviewer tier unless named, from $spawn_cwd (the case's worktree, or the
# judge's staged pair), its envelope into $td. Returns its exit status; on a
# failure the signature is in $td/<role>.failed and the streak is counted,
# stopping the run on the third identical one in a row ($spawn_what names
# the spawn on stderr).
spawn() {
	_s_rc=0
	(
		# The worker's environment is built from an allow-list, never by
		# unsetting the names a denylist knows (R11): only what the agent CLI
		# runs on and authenticates to its model with reaches it — no forge
		# token, SSH agent, askpass helper or cloud credential, by any name.
		_s_policy=$2 _s_prompt=$3 _s_tier=${4:-reviewer} _s_domain=${5:-}
		set --
		for _n in $(env | sed -n 's/^\([A-Za-z_][A-Za-z0-9_]*\)=.*/\1/p' | sort -u); do
			spawn_env_keeps "$_n" || continue
			eval "[ \"\${$_n+set}\" = set ]" || continue
			eval "set -- \"\$@\" \"$_n=\${$_n}\""
		done
		cd "$spawn_cwd" && env -i "$@" GH_CONFIG_DIR="$tmp/no-forge" TRACE_DIR='' AGENTS_CONFIG="$_s_policy" \
			sh "$KIT/scripts/agent-dispatch.sh" "$_s_tier" $_s_domain --prompt-file "$_s_prompt"
	) >"$td/$1.envelope" 2>"$tmp/spawn.err" || _s_rc=$?
	if [ "$_s_rc" = 0 ]; then
		last_sig='' streak=0
		envelope_split "$1"
		return 0
	fi
	_s_sig=$(sh "$KIT/scripts/failure-signature.sh" sign spawn "$tmp/spawn.err") || _s_sig="spawn	exit $_s_rc"
	printf '%s\n' "$_s_sig" >"$td/$1.failed"
	if [ "$_s_sig" = "$last_sig" ]; then streak=$((streak + 1)); else last_sig=$_s_sig streak=1; fi
	echo "replay: $spawn_what: the $1 spawn failed (exit $_s_rc): $_s_sig" >&2
	if [ "$streak" -ge 3 ]; then
		echo "x replay: run stopped — three spawns in a row failed with the same signature: $_s_sig" >&2
		[ -n "${stop_file:-}" ] && echo "stopped: $_s_sig" >"$stop_file"
		exit 1
	fi
	return "$_s_rc"
}

# check <role> [broker args…] — the broker's validation of <role>.report,
# posting nothing; `valid` or the reasons into <role>.check. The broker ends
# on 0 or 65 once it has judged the report; on any other status it could not
# run, which stops the run naming the program, with no check written.
check() {
	_c_role=$1 _c_rc=0
	shift
	(cd "$wt" && sh "$KIT/scripts/forge-broker.kit.sh" "$pr" "$td/$_c_role.report" --validate --commit "$sha" "$@") >/dev/null 2>"$tmp/check.err" || _c_rc=$?
	case $_c_rc in
	0) echo valid >"$td/$_c_role.check" ;;
	65)
		sed 's/^forge-broker: *//' "$tmp/check.err" >"$td/$_c_role.check"
		return 1
		;;
	*)
		_c_why="the broker's check of the $_c_role's report could not run on $(command -v agentic-sdlc || echo 'agentic-sdlc, which is not on PATH') (exit $_c_rc): $(sed -n '/./{p;q;}' "$tmp/check.err")"
		echo "x replay: run stopped — $spawn_what: $_c_why — reinstall the program with the kit's install.sh (UPDATING.md) if it is older than these scripts" >&2
		echo "stopped: $_c_why" >"$stop_file"
		exit 1
		;;
	esac
}

# findings_of <report> — its findings in the dispatcher's staged shape:
# `<id>\t<severity>\t<path:line>\t<text>`, the severity lowercase as the
# trace records it.
findings_of() {
	LC_ALL=C awk '
		/^##[ \t]+Axis[ \t]*2/ { exit }
		/^#### (CRITICAL|HIGH|MEDIUM|LOW)[ \t]*$/ { sev = tolower($2); next }
		sev != "" && /^([-*][ \t]+)?\*\*[CHML]-[0-9]+\*\*/ {
			line = $0; sub(/^[-*][ \t]+/, "", line)
			id = line; sub(/^\*\*/, "", id); sub(/\*\*.*$/, "", id)
			rest = line; sub(/^\*\*[^*]*\*\*[ \t]*/, "", rest)
			where = "-"
			if (match(rest, /^`[^`]+`/)) { where = substr(rest, 2, RLENGTH - 2); rest = substr(rest, RLENGTH + 1) }
			k = index(rest, " — "); text = k ? substr(rest, k + length(" — ")) : rest
			gsub(/\t/, " ", text); sub(/^[ ]+/, "", text)
			print id "\t" sev "\t" where "\t" (text == "" ? "-" : text)
		}' "$1"
}

# cleanup_worktree — remove the case's worktree, if one stands.
cleanup_worktree() {
	[ -n "${wt:-}" ] || return 0
	git -C "$top" worktree remove --force "$wt" >/dev/null 2>&1 || rm -rf "$wt"
	git -C "$top" worktree prune >/dev/null 2>&1
	wt=''
}

cmd_run() {
	trials=1 set=test dry=no
	while [ $# -gt 0 ]; do
		case $1 in
		--trials)
			[ $# -ge 2 ] || die "run: --trials needs a number of trials, from 1 to 5"
			trials=$2
			shift
			;;
		--set)
			[ $# -ge 2 ] || die "run: --set needs test or tuning"
			set=$2
			shift
			;;
		--dry-run) dry=yes ;;
		*) usage ;;
		esac
		shift
	done
	case $trials in [1-5]) ;; *) die "run: --trials takes a whole number of trials from 1 to 5, got '$trials'" ;; esac
	case $set in test | tuning) ;; *) die "run: --set takes test or tuning, got '$set'" ;; esac
	git rev-parse --git-dir >/dev/null 2>&1 || die "run: not inside a git repository — the cases are reviewed from its history"
	common=$(git rev-parse --path-format=absolute --git-common-dir) || die "run: git named no common directory"
	top=$(dirname "$common")
	out="$top/.replay"
	[ -f "$out/split" ] || die "run: no split under $out — run 'sh scripts/replay.kit.sh cases' first"
	prs=$(awk -v s="$set" '$1 == s { print $2 }' "$out/split" | sort -n)
	n=$(printf '%s
' "$prs" | grep -c .)
	[ "$n" -gt 0 ] || die "run: the $set set holds no case"
	for pr in $prs; do
		[ -f "$out/cases/pr-$pr" ] || die "run: the split names #$pr, but $out/cases/pr-$pr is missing — run 'cases' again"
	done

	# The models: the reviewer tier as the kit wrapper resolves it, and the
	# verifier its cross-provider walk names, the diff's author in
	# AGENT_SESSION_MODEL as for any review.
	policy="$KIT/$(cd "$KIT" && sh scripts/agents.kit.sh --policy)"
	r_model=$(resolve --model) r_harness=$(resolve --harness)
	[ -n "$r_model" ] || die "run: the kit's tier policy names no reviewer model — nothing to replay"
	r_value="${r_harness:-${AGENT_HARNESS_SELF:-claude-code}}:$r_model"
	v_rung=$(resolve --rung cross-provider) v_model=$(resolve --model cross-provider) v_harness=$(resolve --harness cross-provider)
	[ -n "$v_rung" ] && [ -n "$v_model" ] ||
		die "run: the cross-provider walk names no verifier (set AGENT_SESSION_MODEL to the author the walk crosses from) — nothing to replay"
	v_on=${v_harness:-${AGENT_HARNESS_SELF:-claude-code}}
	v_value="$v_on:$v_model"
	v_provider=$(sh -c '. "$1" >/dev/null 2>&1; eval "printf %s "\${AGENT_KIT_PROVIDER_$2:-}""' _ "$policy" "$(printf '%s' "$v_on" | tr 'a-z-' 'A-Z_')")
	case $v_provider in '' | [!a-z]* | *[!a-z0-9._-]*) die "run: the verifier '$v_value' has no provider token in $policy" ;; esac
	confined reviewer "${r_value%%:*}"
	confined verifier "$v_on"

	total=$((n * trials))
	echo "run: set $set, $n case(s), $trials trial(s) per case — $total trial(s), $((total * 2)) spawn(s), a reviewer and a verifier each"
	echo "reviewer: $r_value"
	echo "verifier: $v_value ($v_rung, provider $v_provider)"
	if [ "$dry" = yes ]; then
		echo "cases: $(printf '%s
' "$prs" | tr '
' ' ' | sed 's/ $//')"
		echo "dry run: nothing spawned, staged or stored"
		return 0
	fi

	tmp=$(mktemp -d "${TMPDIR:-/tmp}/replay-run.XXXXXX") || die "run: no scratch directory"
	wt=''
	trap 'cleanup_worktree; rm -rf "$tmp"' EXIT
	trap 'exit 130' INT
	trap 'exit 143' TERM
	mkdir -p "$tmp/no-forge"
	# Named by an id the trace mints, writing nothing: the trace owns that
	# shape (runtime/R15), and the replay records no event of its own.
	run_id=$(sh "$KIT/scripts/trace.sh" id) && [ -n "$run_id" ] || die "run: the trace minted no id for the run's directory"
	rundir="$out/runs/$run_id"
	mkdir -p "$rundir" || die "run: cannot create $rundir"
	{
		echo "set: $set"
		echo "trials: $trials"
		echo "cases: $(printf '%s
' "$prs" | tr '
' ' ' | sed 's/ $//')"
		echo "reviewer: $r_value"
		echo "verifier: $v_value"
		echo "verifier-rung: $v_rung"
		echo "verifier-provider: $v_provider"
	} >"$rundir/run"
	worker="$KIT/.agents/prompts/review-worker.md"
	[ -f "$worker" ] || die "run: no worker contract at $worker"
	role="$KIT/src/skill_dispatch/verifier-role.txt"
	[ -s "$role" ] || die "run: the verifier's role could not be read from src/skill_dispatch/verifier-role.txt"
	last_sig='' streak=0 stop_file="$rundir/stopped"
	ref=$(default_ref)

	for pr in $prs; do
		sha=$(sed -n 's/^reviewed: //p' "$out/cases/pr-$pr")
		base=$(sed -n 's/^base: //p' "$out/cases/pr-$pr")
		merge=$(git -C "$top" rev-list --first-parent --merges --parents "$ref" | awk -v b="$base" -v r="$sha" '$2 == b && $3 == r { print $1; exit }')
		[ -n "$merge" ] || die "run: no merge of $sha onto $base on $ref for #$pr — run 'cases' again"
		stage="$tmp/pr-$pr"
		mkdir -p "$stage"
		spawn_policy "$r_value" "$tmp/reviewer.policy" "$stage"
		spawn_policy "$v_value" "$tmp/verifier.policy" "$stage"
		case_spec="$stage/spec"
		git -C "$top" log -1 --format=%B "$merge" | sed '1d; /^<!-- idempotency: key=[^ ]* -->$/d' | sed '/./,$!d' >"$case_spec"
		git -C "$top" diff --no-color --no-ext-diff --src-prefix=a/ --dst-prefix=b/ "$base...$sha" >"$stage/diff" ||
			die "run: git could not diff $base...$sha for #$pr"
		wt="$tmp/wt-$pr"
		git -C "$top" worktree add -q --detach "$wt" "$sha" >/dev/null 2>&1 || { wt=''; die "run: could not check out $sha for #$pr in a worktree"; }
		render "$worker" 'The replay ran git for you, and you hold no network.' '' >"$stage/reviewer.prompt"
		k=1
		while [ "$k" -le "$trials" ]; do
			td="$rundir/pr-$pr/trial-$k" spawn_what="pr-$pr trial $k" spawn_cwd=$wt
			mkdir -p "$td"
			if spawn reviewer "$tmp/reviewer.policy" "$stage/reviewer.prompt" &&
				check reviewer; then
				vstage="$stage/verify-$k"
				mkdir -p "$vstage/pin"
				: >"$vstage/pins"
				findings_of "$td/reviewer.report" >"$vstage/findings"
				cp "$stage/diff" "$vstage/diff"
				cp "$case_spec" "$vstage/spec"
				{
					cat "$role"
					printf '%s

' "The pins file is $vstage/pins, its spec lines and pinned tests under $vstage/pin/ as <n>.spec and <n>.test, <n> its line number. The findings file is $vstage/findings. An empty file means there is nothing of that kind to judge, and no line of that kind to write."
					printf 'The review worker'"'"'s contract follows.

'
					awk 'NR == 1 && $0 == "<!--" { h = 1; next } h { if ($0 == "-->") h = 0; next } { print }' "$worker"
				} >"$vstage/contract"
				_stage_saved=$stage
				stage=$vstage
				render "$vstage/contract" 'The replay ran git for you, and you hold no network.' " The ticket body is staged at $vstage/spec." >"$vstage/prompt"
				stage=$_stage_saved
				if spawn verifier "$tmp/verifier.policy" "$vstage/prompt"; then
					check verifier --verifier --rung "$v_rung" --provider "$v_provider" --staged "$vstage" || :
				fi
			fi
			k=$((k + 1))
		done
		cleanup_worktree
		rm -rf "$stage"
	done
	echo "stored: $rundir"
}

# --- judge (T-103) -----------------------------------------------------------

# replay_dir — the root checkout's .replay/, refusing outside a repository.
replay_dir() {
	git rev-parse --git-dir >/dev/null 2>&1 || die "judge: not inside a git repository"
	_rd_common=$(git rev-parse --path-format=absolute --git-common-dir) || die "judge: git named no common directory"
	printf '%s/.replay\n' "$(dirname "$_rd_common")"
}

# judge_pairs <.replay> — every finding-and-key pair of the stored runs, one
# per line: `<run>\t<pr>\t<trial>\t<id>\t<severity>\t<path:line>\t<text>`. A
# pair is one finding of a stored reviewer report the broker found valid, on
# a defect case of the tuning set: a control has no key, and a test-set case
# is never shown, so the judge is never checked on what it later measures.
judge_pairs() {
	for _jp_run in "$1"/runs/*/; do
		[ -f "$_jp_run/run" ] || continue
		_jp_id=$(basename "$_jp_run")
		for _jp_td in "$_jp_run"pr-*/trial-*/; do
			[ -f "$_jp_td/reviewer.report" ] && [ "$(cat "$_jp_td/reviewer.check" 2>/dev/null)" = valid ] || continue
			_jp_pr=$(basename "$(dirname "$_jp_td")") _jp_pr=${_jp_pr#pr-}
			_jp_k=$(basename "$_jp_td") _jp_k=${_jp_k#trial-}
			awk -v p="$_jp_pr" '$1 == "tuning" && $2 == p { f = 1 } END { exit !f }' "$1/split" || continue
			grep -qx 'kind: defect' "$1/cases/pr-$_jp_pr" 2>/dev/null || continue
			findings_of "$_jp_td/reviewer.report" | sed "s/^/$_jp_id	$_jp_pr	$_jp_k	/"
		done
	done
}

# judge_key <.replay> <pr> — the case's answer key, its key lines only.
judge_key() { grep -E '^key(-fix|-also)?: ' "$1/cases/pr-$2"; }

# judge_inside <.replay> <pr> <path:line> — exit 0 when the finding cites a
# file the key names; a finding citing none is outside.
judge_inside() {
	_ji_path=${3%:*}
	[ "$3" != - ] && [ -n "$_ji_path" ] || return 1
	sed -n 's/^key: \(.*\) [0-9][0-9-]*$/\1/p' "$1/cases/pr-$2" | grep -qxF -- "$_ji_path"
}

# judge_now — `<value> <prompt hash>`: the judge as the kit's tier policy maps
# `mechanical judge` now, `<harness>:<model>`, and the hash of its question,
# scripts/replay-judge.kit.md. Empty when the policy maps no model.
judge_now() {
	_jn_m=$(cd "$KIT" && AGENTS_TIER_QUIET=1 sh scripts/agents.kit.sh --model mechanical judge 2>/dev/null)
	_jn_h=$(cd "$KIT" && AGENTS_TIER_QUIET=1 sh scripts/agents.kit.sh --harness mechanical judge 2>/dev/null)
	[ -n "$_jn_m" ] || return 0
	_jn_q=$(git hash-object --no-filters "$KIT/scripts/replay-judge.kit.md") || die "judge: the judge's question, scripts/replay-judge.kit.md, cannot be read"
	printf '%s:%s %s\n' "${_jn_h:-${AGENT_HARNESS_SELF:-claude-code}}" "$_jn_m" "$_jn_q"
}

# judge_answer <report> — `match` or `no-match`, the option the judge's typed
# reply gives the higher probability; `none` for a reply not of that shape.
judge_answer() {
	awk '
		/^(match|no-match)[ \t]+[0-9.]+[ \t]*$/ { if (($1 in p) || $2 + 0 > 1) bad = 1; p[$1] = $2 + 0; next }
		/[^ \t]/ { bad = 1 }
		END {
			if (bad || !("match" in p) || !("no-match" in p)) print "none"
			else print (p["match"] > p["no-match"] ? "match" : "no-match")
		}' "$1"
}

# judge_ask <n> <pr> — ask the judge one pair, the finding on stdin
# (`<id>\t<severity>\t<path:line>\t<text>`) with case <pr>'s key, and print
# its answer, `match`, `no-match` or `none`; exit non-zero on a failed spawn.
# The state: the finding and the key, each a file of its own in a directory
# of this pair alone; the question names the directory and holds no text of
# either (R17). Reads $out, $tmp, $value and the spawn's streak state; <n>
# names the pair's files under $tmp, so no two asks of one run share one.
judge_ask() {
	_ja_stage="$tmp/pair-$1"
	mkdir -p "$_ja_stage" "$tmp/out-$1"
	tr '\t' ' ' >"$_ja_stage/finding"
	judge_key "$out" "$2" >"$_ja_stage/key"
	awk -v s="State: $_ja_stage" '$0 == "%%STATE%%" { print s; next } { print }' "$KIT/scripts/replay-judge.kit.md" >"$tmp/prompt-$1"
	spawn_policy "$value" "$tmp/judge.policy" "$_ja_stage" AGENT_TIER_MECHANICAL_JUDGE
	td="$tmp/out-$1" spawn_what="pair $1" spawn_cwd=$_ja_stage
	spawn judge "$tmp/judge.policy" "$tmp/prompt-$1" mechanical judge >&2 || return 1
	judge_answer "$td/judge.report"
}

cmd_judge_label() {
	out=$(replay_dir)
	[ -f "$out/split" ] || die "judge: no split under $out — run 'sh scripts/replay.kit.sh cases' first"
	mkdir -p "$out/judge" || die "judge: cannot create $out/judge"
	labels="$out/judge/labels"
	[ -f "$labels" ] || : >"$labels"
	tmp=$(mktemp -d "${TMPDIR:-/tmp}/replay-label.XXXXXX") || die "judge: no scratch directory"
	trap 'rm -rf "$tmp"' EXIT
	trap 'exit 130' INT
	trap 'exit 143' TERM
	judge_pairs "$out" >"$tmp/pairs"
	awk -F '\t' 'FILENAME == ARGV[1] { have[$2 " " $3 " " $4 " " $5] = 1; next } !(($1 " " $2 " " $3 " " $4) in have)' \
		"$labels" "$tmp/pairs" >"$tmp/todo" || die "judge: cannot read the labels in $labels"
	total=$(grep -c . "$tmp/todo")
	echo "judge: $total pair(s) to label, $(grep -c . "$labels") labelled already — answer match or no-match, one line each"
	n=0
	tab=$(printf '\t')
	while IFS=$tab read -r _run _pr _k _id _sev _where _text <&4; do
		n=$((n + 1))
		echo
		# A finding and its key are untrusted text: no control byte of theirs
		# reaches the operator's terminal, where it could rewrite what they label.
		{
			echo "pair $n of $total: #$_pr trial $_k, $_id ($_sev) at $_where (run $_run)"
			printf 'finding: %s\n' "$_text"
			judge_key "$out" "$_pr" | sed 's/^/answer /'
		} | LC_ALL=C tr -d '\000-\010\013-\037\177'
		while :; do
			echo "match or no-match?"
			IFS= read -r _a || {
				echo "judge: stopped at pair $n of $total — the labels so far are kept in $labels"
				return 0
			}
			case $_a in match | no-match) break ;; esac
		done
		printf '%s\t%s\t%s\t%s\t%s\n' "$_a" "$_run" "$_pr" "$_k" "$_id" >>"$labels" || die "judge: cannot write $labels"
	done 4<"$tmp/todo"
	echo
	echo "judge: $(grep -c . "$labels") pair(s) labelled in $labels"
}

# judge_setup <command> — the judge as the kit's tier policy maps it now:
# $now, $value (`<harness>:<model>`), $hash (its question's) and $policy,
# refusing a policy that maps no model and an agent harness with no confined
# template. <command> names the caller in a refusal.
judge_setup() {
	now=$(judge_now)
	[ -n "$now" ] || die "$1: the kit's tier policy names no model for 'mechanical judge'"
	value=${now% *} hash=${now#* }
	policy="$KIT/$(cd "$KIT" && sh scripts/agents.kit.sh --policy)"
	confined judge "${value%%:*}"
}

# judge_scratch <command> — the scratch directory $tmp, removed on every way
# out, its empty no-forge directory, and the spawn streak reset.
judge_scratch() {
	tmp=$(mktemp -d "${TMPDIR:-/tmp}/replay-$1.XXXXXX") || die "$1: no scratch directory"
	trap 'rm -rf "$tmp"' EXIT
	trap 'exit 130' INT
	trap 'exit 143' TERM
	mkdir -p "$tmp/no-forge"
	last_sig='' streak=0 stop_file=''
}

cmd_judge_check() {
	out=$(replay_dir)
	labels="$out/judge/labels"
	[ -s "$labels" ] || die "judge: no labels in $labels — run 'sh scripts/replay.kit.sh judge --label' first"
	judge_setup judge
	judge_scratch judge
	judge_pairs "$out" >"$tmp/pairs"
	agreed=0 labelled=0 n=0
	tab=$(printf '\t')
	: >"$tmp/answers"
	while IFS=$tab read -r _label _run _pr _k _id <&4; do
		[ -n "$_label" ] || continue
		_line=$(awk -F '\t' -v r="$_run" -v p="$_pr" -v k="$_k" -v i="$_id" '$1 == r && $2 == p && $3 == k && $4 == i { print; exit }' "$tmp/pairs")
		[ -n "$_line" ] || die "judge: the label for #$_pr trial $_k $_id (run $_run) names a pair no stored tuning run holds"
		n=$((n + 1))
		_where=$(printf '%s\n' "$_line" | cut -f6)
		if judge_inside "$out" "$_pr" "$_where"; then
			_said=$(printf '%s\n' "$_line" | cut -f4- | judge_ask "$n" "$_pr") ||
				die "judge: the judge's spawn failed on pair $n — no check recorded"
			_how=asked
		else
			_said=no-match _how=outside-key
		fi
		labelled=$((labelled + 1))
		[ "$_said" = "$_label" ] && agreed=$((agreed + 1))
		printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$_run" "$_pr" "$_k" "$_id" "$_label" "$_said" "$_how" >>"$tmp/answers"
	done 4<"$labels"
	if [ $((agreed * 10)) -ge $((labelled * 9)) ]; then verdict=valid; else verdict=invalid; fi
	cp "$tmp/answers" "$out/judge/answers" || die "judge: cannot write $out/judge/answers"
	printf '%s %s/%s prompt:%s model:%s at:%s\n' "$verdict" "$agreed" "$labelled" "$hash" "$value" \
		"$(date -u +%Y-%m-%dT%H:%M:%SZ)" >>"$out/judge/checks" || die "judge: cannot write $out/judge/checks"
	echo "judge: $verdict $agreed/$labelled"
	[ "$verdict" = valid ]
}

# judge_status — valid, invalid or unchecked: invalid after a check that
# failed until one passes; unchecked before any check, and whenever the
# judge's prompt hash or model differs from the last passing check's.
judge_status() {
	_js_checks="$(replay_dir)/judge/checks"
	_js_last=$(tail -n 1 "$_js_checks" 2>/dev/null)
	case $_js_last in
	'') echo unchecked && return 0 ;;
	invalid\ *) echo invalid && return 0 ;;
	esac
	_js_now=$(judge_now)
	_js_pass=$(grep '^valid ' "$_js_checks" | tail -n 1)
	_js_hash=$(printf '%s\n' "$_js_pass" | sed -n 's/.* prompt:\([^ ]*\) .*/\1/p')
	_js_model=$(printf '%s\n' "$_js_pass" | sed -n 's/.* model:\([^ ]*\) .*/\1/p')
	if [ -n "$_js_now" ] && [ "${_js_now% *}" = "$_js_model" ] && [ "${_js_now#* }" = "$_js_hash" ]; then
		echo valid
	else
		echo unchecked
	fi
}

# --- report (T-104) ----------------------------------------------------------

# FMT2 — the awk function every ratio is written with: at most two decimals
# and no trailing zero, `0.6`, `0.25`, `0`.
FMT2='function fmt2(x,   r) { r = sprintf("%.2f", x); sub(/0+$/, "", r); sub(/\.$/, "", r); return r }'
# FMT4 — the same at four decimals, for a cost in USD.
FMT4='function fmt4(x,   r) { r = sprintf("%.4f", x); sub(/0+$/, "", r); sub(/\.$/, "", r); return r }'

# ratio <num> <den> — <num>/<den> as fmt2 writes it, then the counts:
# `0.6 3/5`; `- 0/0` with nothing to count.
ratio() {
	awk -v a="$1" -v b="$2" "$FMT2"'
	BEGIN {
		if (b + 0 == 0) { print "- 0/0"; exit }
		print fmt2(a / b) " " a "/" b
	}'
}

# verdict_of <verifier report> <id> — the verifier's word on kit finding <id>,
# from its `finding: <id> — <word> — …` line; empty when it wrote none.
verdict_of() {
	awk -v id="$2" '
		/^[ \t]*([-*][ \t]+)?finding:/ {
			x = $0; sub(/^[ \t]*([-*][ \t]+)?finding:[ \t]*/, "", x)
			k = index(x, " — "); if (!k) next
			i = substr(x, 1, k - 1); gsub(/^[ \t]+|[ \t]+$/, "", i)
			if (i != id) next
			x = substr(x, k + length(" — ")); k = index(x, " — ")
			w = k ? substr(x, 1, k - 1) : x; gsub(/^[ \t]+|[ \t]+$/, "", w)
			print w; exit
		}' "$1"
}

# report_matched <pr> <report> — the ids of the report's findings the judge
# matches to case <pr>'s key, one per line; a finding citing no file of the
# key is no-match, with no spawn. Counts the asks in $asked.
report_matched() {
	findings_of "$2" >"$tmp/findings"
	while IFS= read -r _rm_line <&5; do
		_rm_where=$(printf '%s\n' "$_rm_line" | cut -f3)
		judge_inside "$out" "$1" "$_rm_where" || continue
		asked=$((asked + 1))
		_rm_said=$(printf '%s\n' "$_rm_line" | judge_ask "$asked" "$1") ||
			die "report: the judge's spawn failed on #$1 — no report"
		[ "$_rm_said" = match ] && printf '%s\n' "$_rm_line" | cut -f1
	done 5<"$tmp/findings"
	return 0
}

# price_of <model> — the trace policy's price for <model>, folded as the
# trace folds it (TRACE_PRICE_<MODEL>, upper case, every other character an
# underscore): `<in>,<out>,<cache_write>,<cache_read>`, USD per million
# tokens; nothing when the policy sets none, and nothing but a stderr line
# naming the variable for a value not of that shape. A deliberate copy of
# trace.sh's fold and shape check: trace.sh is shared layer, and a lookup
# command of its own would be a release action (hard rule 3).
price_of() {
	_po_v=$(printf '%s' "$1" | tr 'a-z' 'A-Z' | sed 's/[^A-Z0-9]/_/g')
	case $_po_v in '' | *[!A-Z0-9_]*) return 0 ;; esac
	_po_p=$(
		[ -f "$KIT/scripts/trace.kit.config.sh" ] && . "$KIT/scripts/trace.kit.config.sh" >/dev/null 2>&1
		eval "printf '%s' \"\${TRACE_PRICE_$_po_v:-}\""
	)
	[ -n "$_po_p" ] || return 0
	if printf '%s\n' "$_po_p" | grep -qxE '([0-9]+(\.[0-9]+)?,){3}[0-9]+(\.[0-9]+)?'; then
		printf '%s\n' "$_po_p"
	else
		echo "!  replay: TRACE_PRICE_$_po_v is not four prices — <in>,<out>,<cache_write>,<cache_read>, each a non-negative number of USD per million tokens" >&2
	fi
	return 0
}

# measure_cost <run> — the run's spend, from each trial's stored usage: sets
# $reviews (its trials, one review each), $missing (the trials with a spawn
# whose usage is `missing <reason>`), $tokens_pr and $cost_pr (every model's
# four counts, reviewer's and verifier's, over the reviews, and those counts
# priced by the trace policy's table) and $partial (`partial` when a trial's
# usage is missing or a model has no price, else empty), naming each unpriced
# model on stderr.
measure_cost() {
	: >"$tmp/usage"
	reviews=0 missing=0
	for _mc_pr in $prs; do
		_mc_k=1
		while [ "$_mc_k" -le "$trials" ]; do
			reviews=$((reviews + 1))
			_mc_miss=no
			for _mc_role in reviewer verifier; do
				_mc_f="$1/pr-$_mc_pr/trial-$_mc_k/$_mc_role.usage"
				[ -f "$_mc_f" ] || continue
				if grep -q '^missing' "$_mc_f"; then _mc_miss=yes; else cat "$_mc_f" >>"$tmp/usage"; fi
			done
			[ "$_mc_miss" = yes ] && missing=$((missing + 1))
			_mc_k=$((_mc_k + 1))
		done
	done
	: >"$tmp/prices"
	for _mc_m in $(awk 'NF == 5 { print $1 }' "$tmp/usage" | LC_ALL=C sort -u); do
		_mc_p=$(price_of "$_mc_m")
		if [ -n "$_mc_p" ]; then
			printf '%s %s\n' "$_mc_m" "$_mc_p" >>"$tmp/prices"
		else
			echo "!  replay: no price for $_mc_m in the trace policy (TRACE_PRICE_<MODEL>) — its tokens are counted, not priced" >&2
		fi
	done
	set -- $(awk -v n="$reviews" '
		FILENAME == ARGV[1] { split($2, p, ","); for (i = 1; i <= 4; i++) price[$1, i] = p[i]; have[$1] = 1; next }
		NF == 5 && $2 ~ /^[0-9]+$/ && $3 ~ /^[0-9]+$/ && $4 ~ /^[0-9]+$/ && $5 ~ /^[0-9]+$/ {
			for (i = 1; i <= 4; i++) { tok += $(i + 1); if ($1 in have) usd += $(i + 1) * price[$1, i] / 1000000 }
			if (!($1 in have)) unpriced = 1
			next
		}
		NF { unpriced = 1 }
		END { if (!n) n = 1; printf "%.6f %.6f %d\n", tok / n, usd / n, unpriced + 0 }' "$tmp/prices" "$tmp/usage")
	tokens_pr=$1 cost_pr=$2 partial=''
	[ "$missing" -gt 0 ] || [ "$3" = 1 ] && partial=partial
	return 0
}

# measure_run <run> — read one stored test-set run: its recall and pass^k
# through the judge when $status is valid, its false alarms and its spend;
# sets $raw $confirmed $withv $dtrials $alarms $ctrials, $tmp/hits (each
# defect case's raw-matched trials) and measure_cost's values, and keeps the
# reading as `<run>/measure`, the judge it was read through on its first
# line, so a later report compares against the judge a run was read with.
measure_run() {
	run=$1
	trials=$(sed -n 's/^trials: //p' "$run/run")
	case $trials in [1-5]) ;; *) die "report: $run/run names no number of trials from 1 to 5" ;; esac
	prs=$(sed -n 's/^cases: //p' "$run/run")
	raw=0 confirmed=0 withv=0 dtrials=0 alarms=0 ctrials=0
	: >"$tmp/hits"
	for pr in $prs; do
		kind=$(sed -n 's/^kind: //p' "$out/cases/pr-$pr" 2>/dev/null)
		c=0 k=1
		while [ "$k" -le "$trials" ]; do
			td_k="$run/pr-$pr/trial-$k"
			r_ok=no v_ok=no
			[ "$(cat "$td_k/reviewer.check" 2>/dev/null)" = valid ] && r_ok=yes
			[ "$(cat "$td_k/verifier.check" 2>/dev/null)" = valid ] && v_ok=yes
			case $kind in
			control)
				ctrials=$((ctrials + 1))
				[ "$r_ok" = yes ] && findings_of "$td_k/reviewer.report" | cut -f2 | grep -qxE 'critical|high' &&
					alarms=$((alarms + 1))
				;;
			defect)
				dtrials=$((dtrials + 1))
				[ "$status" = valid ] || { k=$((k + 1)) && continue; }
				h1=no h2=no h3=no
				if [ "$r_ok" = yes ]; then
					report_matched "$pr" "$td_k/reviewer.report" >"$tmp/matched"
					[ -s "$tmp/matched" ] && h1=yes
					if [ "$v_ok" = yes ]; then
						while IFS= read -r _id; do
							[ "$(verdict_of "$td_k/verifier.report" "$_id")" = confirmed ] && h2=yes
						done <"$tmp/matched"
					fi
				fi
				h3=$h2
				if [ "$h3" = no ] && [ "$v_ok" = yes ]; then
					report_matched "$pr" "$td_k/verifier.report" >"$tmp/matched"
					[ -s "$tmp/matched" ] && h3=yes
				fi
				[ "$h1" = yes ] && raw=$((raw + 1)) c=$((c + 1))
				[ "$h2" = yes ] && confirmed=$((confirmed + 1))
				[ "$h3" = yes ] && withv=$((withv + 1))
				;;
			esac
			k=$((k + 1))
		done
		[ "$kind" = defect ] && echo "$c" >>"$tmp/hits"
	done
	measure_cost "$run"
	{
		if [ "$status" = valid ]; then
			printf 'judge: %s %s\nrecall: %s %s\n' "$value" "$hash" "$raw" "$dtrials"
		else
			printf 'judge: %s\n' "$status"
		fi
		printf 'cost-per-review: %s%s\n' "$cost_pr" "${partial:+ $partial}"
	} >"$run/measure" || die "report: cannot write $run/measure"
}

# verdict_against <previous run> — the verdict line against the previous run
# on the test set, read after measure_run on the newest: `not comparable` and
# why when the previous run holds another case list or was read through
# another judge, nothing when the judge gives no recall now, else `better`
# when recall rose and cost per review did not, or cost fell and recall did
# not, `worse` when recall fell and cost did not fall, `flag` otherwise. A
# previous run never read through a valid judge keeps no judge, so it is not
# comparable either. A partial cost on either side is said on the line.
verdict_against() {
	_va_id=$(basename "$1")
	if [ "$(sed -n 's/^cases: //p' "$1/run")" != "$prs" ]; then
		echo "verdict: not comparable — the previous run $_va_id was on another test set: its case list differs, a refreeze between them"
		return 0
	fi
	[ "$status" = valid ] || return 0
	if ! grep -q '^recall: ' "$1/measure" 2>/dev/null; then
		echo "verdict: not comparable — the previous run $_va_id was never read through a valid judge, so it keeps no judge to compare; run report after each run"
		return 0
	fi
	_va_judge=$(sed -n 's/^judge: //p' "$1/measure")
	if [ "$_va_judge" != "$value $hash" ]; then
		echo "verdict: not comparable — the previous run $_va_id was read through another judge (${_va_judge%% *}, now $value) or another question"
		return 0
	fi
	set -- "$1" $(sed -n 's/^recall: //p' "$1/measure") $(sed -n 's/^cost-per-review: //p' "$1/measure")
	awk -v r="$raw" -v d="$dtrials" -v pr="$2" -v pd="$3" -v c="$cost_pr" -v pc="$4" -v id="$_va_id" \
		-v part="$partial${5:-}" "$FMT2$FMT4"'
	BEGIN {
		rn = d ? r / d : 0; rp = pd ? pr / pd : 0
		up = rn > rp; down = rn < rp; cheaper = c + 0 < pc + 0; dearer = c + 0 > pc + 0
		if ((up && !dearer) || (cheaper && !down)) v = "better"
		else if (down && !cheaper) v = "worse"
		else v = "flag"
		printf "verdict: %s — recall %s %d/%d against %s %d/%d, cost per review %s against %s%s, previous run %s\n",
			v, fmt2(rn), r, d, fmt2(rp), pr, pd, fmt4(c), fmt4(pc), (part != "" ? " (a partial cost)" : ""), id
	}'
}

# report reads the newest stored run on the fixed test set and prints, for
# its defect cases, recall at three stages — a trial counts when the judge
# matched one of the kit review's findings to the case's key (raw), one the
# verifier also confirmed (confirmed), or such a one or one of the verifier's
# own findings (with-verifier) — and pass^k for k from 1 to the run's trials,
# the chance that k of a case's trials drawn without replacement all matched
# raw, C(c,k)/C(n,k) averaged over the defect cases; and, for its control
# cases, the share of trials whose kit review raised a CRITICAL or HIGH
# finding (false-alarm). With an unchecked or invalid judge the recall and
# pass^k lines give way to `judge: unchecked` or `judge: invalid`: both are
# read through the judge. A trial whose report the broker did not find valid
# counts as one that found nothing. Then the run's tokens and cost per
# review, the trials whose usage is missing, and the verdict against the
# previous test-set run (T-105).
cmd_report() {
	[ $# -eq 0 ] || usage
	out=$(replay_dir)
	[ -f "$out/split" ] || die "report: no split under $out — run 'sh scripts/replay.kit.sh cases' first"
	newest='' previous=''
	for _r in "$out"/runs/*/; do
		grep -qx 'set: test' "$_r/run" 2>/dev/null && previous=$newest newest=${_r%/}
	done
	[ -n "$newest" ] || die "report: no stored run on the test set — run 'sh scripts/replay.kit.sh run' first"
	status=$(judge_status)
	[ "$status" = valid ] && judge_setup report
	judge_scratch report
	asked=0
	measure_run "$newest"
	echo "run: $(basename "$run"), $trials trial(s) per case"
	if [ "$status" = valid ]; then
		echo "recall-raw: $(ratio "$raw" "$dtrials")"
		echo "recall-confirmed: $(ratio "$confirmed" "$dtrials")"
		echo "recall-with-verifier: $(ratio "$withv" "$dtrials")"
		k=1
		while [ "$k" -le "$trials" ]; do
			awk -v k="$k" -v n="$trials" "$FMT2"'
				function choose(a, b,   r, i) { if (b > a) return 0; r = 1; for (i = 1; i <= b; i++) r = r * (a - b + i) / i; return r }
				{ s += choose($1, k) / choose(n, k); m++ }
				END {
					if (!m) { print "pass^" k ": - 0 case(s)"; exit }
					print "pass^" k ": " fmt2(s / m) " " m " case(s)"
				}' "$tmp/hits"
			k=$((k + 1))
		done
	else
		echo "judge: $status"
	fi
	echo "false-alarm: $(ratio "$alarms" "$ctrials")"
	awk -v t="$tokens_pr" -v c="$cost_pr" -v p="$partial" -v n="$reviews" "$FMT4"'
	BEGIN {
		print "tokens-per-review: " sprintf("%.0f", t) " over " n " review(s)"
		print "cost-per-review: " fmt4(c) (p != "" ? " partial" : "") " USD over " n " review(s)"
	}'
	[ "$missing" -gt 0 ] && echo "usage-missing: $missing trial(s) with a spawn that reported no usage"
	[ -n "$previous" ] && verdict_against "$previous"
	return 0
}

cmd_judge() {
	case "${1:-} ${2:-x}" in
	'--label x') cmd_judge_label ;;
	'--check x') cmd_judge_check ;;
	'--status x') echo "judge: $(judge_status)" ;;
	*) usage ;;
	esac
}

case ${1:-} in
cases)
	shift
	cmd_cases "$@"
	;;
run)
	shift
	cmd_run "$@"
	;;
judge)
	shift
	cmd_judge "$@"
	;;
report)
	shift
	cmd_report "$@"
	;;
*) usage ;;
esac
