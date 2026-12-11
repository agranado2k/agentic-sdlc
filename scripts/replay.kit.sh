#!/bin/sh
# scripts/replay.kit.sh — the REVIEW REPLAY: measure /review-pr on this
# repository's past pull requests whose outcome is known (PRD-16). Kit-only,
# never shipped: bootstrap.sh's KIT_ONLY list deletes it with its suite.
#
#   sh scripts/replay.kit.sh cases [--refreeze]
#
# `cases` (T-100) builds the replay's cases from git history, run from any
# checkout of the repository:
#
# - A LANDING is a merge commit on the default branch's first-parent history
#   whose message opens `Merge pull request #<N> `; its PR is <N>, its title
#   the message's first non-blank line after that one. The default branch is
#   origin/HEAD, else `main`, else `master`.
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
# The replay records no trace event: its own files are its record (PRD-16 §7).

set -u

KIT=$(cd "$(dirname "$0")/.." && pwd)

usage() {
	echo "usage: sh scripts/replay.kit.sh cases [--refreeze]" >&2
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

case ${1:-} in
cases)
	shift
	cmd_cases "$@"
	;;
*) usage ;;
esac
