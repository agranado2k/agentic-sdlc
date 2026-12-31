#!/bin/sh
# tests/broker-idempotency.test.sh — the broker checks a review post's
# idempotency key before it posts (PRD-21, T-142; reliability/R1 to R4, R21).
#
# WHAT IT HOLDS.
#
# - EACH BODY CARRIES ITS KEY (R1). The review and the behavior comment the
#   broker posts each carry an idempotency key — the run id and the step,
#   `<run>:review-post` and `<run>:comment-post` — inside the hidden marker
#   that opens the body, the HTML comment the marker line already is. The run
#   is the one the caller hands the broker in TRACE_RUN.
#
# - A RETRY FINDS THE KEY AND POSTS NOTHING TWICE (R2). The forge stores a
#   review and then answers its POST with a failure; the caller runs the
#   broker again under the same run. The retry looks the key up, finds the
#   stored review, posts no second one, posts the comment, and the trace
#   holds the review's URL once. The key, not the report's content, decides:
#   a retry whose report was rewritten in between still finds the review its
#   run already left. A body at the forge wins over a trace that says
#   nothing: both bodies there under the run's key, an empty trace, and the
#   broker posts nothing and records the forge's URLs once.
#
# - A KEY NOT FOUND POSTS ONCE (R3). A forge holding no body, or only bodies
#   carrying another run's key, gets one review and one comment, each under
#   this run's key.
#
# - A LOOKUP THE FORGE REFUSES IS `unknown-outcome` (R4). Either listing
#   refused: nothing is posted, the broker exits 69 as it does today, says
#   `unknown-outcome` on stderr, and records one event with outcome
#   `unknown-outcome` for the pull request — the outcome its caller counts
#   as a retry of the run.
#
# - THE BROKER IS PORTED FIRST (R21). scripts/forge-broker.kit.sh is the
#   forward of docs/specs/port.md's ruling 5 — its shebang, comments, blanks
#   and one guarded exec line, subcommand `forge-broker-kit` — listed `rust`
#   in the port inventory, and tests/forge-broker.test.sh passes, unchanged,
#   with the program built from this tree first on PATH.
#
# THE FAKE FORGE. A stub `gh` first on PATH that KEEPS STATE in a scratch
# directory: a POST stores its body and answers with a new URL; a listing
# prints `url<TAB>body` per stored item, the shape the broker's `--jq` asks
# for, the body's JSON escapes decoded. FAKE_STORE_THEN_FAIL=reviews makes the
# next review POST store its body and then answer a 502; FAKE_REFUSE names a
# listing (`reviews` or `comments`) the forge refuses. No network, ever.
#
# HERMETIC. The trace is written under the scratch directory through the
# kit's trace policy (the writer is the program on PATH — CI's
# program-on-path step); no run but the case's own TRACE_RUN. R21 builds the
# program from this tree with tests/lib.sh's t_build_program, and only once
# the broker's file is the forward: until then that banner fails naming why,
# with no build.
#
# One banner per acceptance test, each named on T-142's `Accept-test:` lines.
#
# Kit-only: bootstrap.sh's KIT_ONLY list deletes it, like every suite.
#
# Usage: sh tests/broker-idempotency.test.sh

set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
BROKER="$ROOT/scripts/forge-broker.kit.sh"
. "$ROOT/tests/lib.sh"
cd "$ROOT" || exit 2
t_init
SCRATCH=$(cd "$SCRATCH" && pwd -P)
BASE_PATH=$PATH

# --- the fake forge -------------------------------------------------------------
STUBDIR="$SCRATCH/bin"
mkdir -p "$STUBDIR"
cat >"$STUBDIR/gh" <<'EOF'
#!/bin/sh
# The fake forge: state under $FORGE, a log of every call in $FORGE/log.
printf 'ARGV: %s\n' "$*" >>"$FORGE/log"
# decode_body — the first "body" string of the JSON payload on stdin, its
# escapes decoded: the text the forge would store.
decode_body() {
	LC_ALL=C awk '
		{ buf = buf (NR > 1 ? "\n" : "") $0 }
		END {
			i = index(buf, "\"body\":\"")
			if (!i) exit
			s = substr(buf, i + 8)
			out = ""
			for (k = 1; k <= length(s); k++) {
				c = substr(s, k, 1)
				if (c == "\\") {
					k++; d = substr(s, k, 1)
					if (d == "n") out = out "\n"
					else if (d == "t") out = out "\t"
					else if (d == "r") out = out "\r"
					else out = out d
				} else if (c == "\"") break
				else out = out c
			}
			printf "%s", out
		}'
}
# store <kind> <url-fragment> — keep the posted body, print its new URL.
store() {
	n=$(cat "$FORGE/next" 2>/dev/null || echo 1)
	echo $((n + 1)) >"$FORGE/next"
	mkdir -p "$FORGE/$1"
	decode_body >"$FORGE/$1/$n.body"
	url="https://forge.invalid/pull/$FAKE_PR#$2-$n"
	printf '%s\n' "$url" >"$FORGE/$1/$n.url"
	printf 'POSTED %s %s\n' "$1" "$url" >>"$FORGE/log"
	printf '%s\n' "$url"
}
# listing <kind> — `url<TAB>body` per stored item, oldest first.
listing() {
	[ -d "$FORGE/$1" ] || return 0
	for u in $(ls "$FORGE/$1" | sed -n 's/\.url$//p' | sort -n); do
		printf '%s\t' "$(cat "$FORGE/$1/$u.url")"
		cat "$FORGE/$1/$u.body"
		printf '\n'
	done
}
case " $* " in
*" --method POST "*"/reviews "*)
	out=$(store reviews pullrequestreview)
	if [ "${FAKE_STORE_THEN_FAIL:-}" = reviews ]; then
		printf 'gh: HTTP 502 Bad Gateway\n' >&2
		exit 1
	fi
	printf '%s\n' "$out"
	;;
*" --method POST "*"/comments "*) store comments issuecomment ;;
*" pr view "*"baseRefOid"*) printf '%s\n' "$FAKE_BASE" ;;
*"/pulls/"*"/commits "*) printf '%s\n' "$FAKE_HEAD" ;;
*"/compare/"*) cat "$FAKE_DIFF" ;;
*" pr view "*) printf '%s\n' "$FAKE_HEAD" ;;
*" pr diff "*) cat "$FAKE_DIFF" ;;
*"/reviews "* | *"/reviews")
	[ "${FAKE_REFUSE:-}" = reviews ] && { printf 'gh: HTTP 502 Bad Gateway\n' >&2; exit 1; }
	listing reviews
	;;
*"/comments "* | *"/comments")
	[ "${FAKE_REFUSE:-}" = comments ] && { printf 'gh: HTTP 502 Bad Gateway\n' >&2; exit 1; }
	listing comments
	;;
esac
exit 0
EOF
chmod +x "$STUBDIR/gh"

FAKE_HEAD=0123456789abcdef0123456789abcdef01234567
FAKE_BASE=89abcdef0123456789abcdef0123456789abcdef
FAKE_DIFF="$SCRATCH/pr.diff"
cat >"$FAKE_DIFF" <<'EOF'
diff --git a/scripts/a.sh b/scripts/a.sh
index 1111111..2222222 100644
--- a/scripts/a.sh
+++ b/scripts/a.sh
@@ -1,4 +1,5 @@
 #!/bin/sh
 set -eu
+echo "a new line"
 main() {
 	:
EOF

# report <file> <verdict tail> — a report in the worker contract: one MEDIUM
# finding in the diff, one behavior item. The tail changes its content, and
# so its content hash, and nothing else.
report() {
	cat >"$1" <<EOF
REVIEWED: $FAKE_HEAD
VERDICT: not blocking — $2

## Axis 1 — Standards

#### CRITICAL
— none found.

#### HIGH
— none found.

#### MEDIUM
**M-1** \`scripts/a.sh:3\` — the echo prints on every run.
↳ fix: guard it behind a flag.

#### LOW
— none found.

## Axis 2 — Behavior (for a human)

✅ SPECIFIED    a.sh gains the line the ticket named.
EOF
}
REPORT1="$SCRATCH/report1.md"
REPORT2="$SCRATCH/report2.md"
report "$REPORT1" "fix M-1 when convenient"
report "$REPORT2" "fix M-1 when convenient, rewritten on the retry"

RUN=20261201T000000Z-4242-0a1b2c3d
OTHER_RUN=20261130T000000Z-4141-9f8e7d6c

# fresh_case <pr> — a new forge and a new trace for one case.
CASE=0
fresh_case() {
	CASE=$((CASE + 1))
	FORGE="$SCRATCH/forge$CASE"
	TRACE_DIR="$SCRATCH/trace$CASE"
	mkdir -p "$FORGE" "$TRACE_DIR"
	: >"$FORGE/log"
	FAKE_PR=$1
}

# broker <run> <pr> <report> [VAR=value…] — one broker run under the fake
# forge, the case's trace and the named run; streams in T_OUT and T_ERR.
broker() {
	_b_run=$1 _b_pr=$2 _b_rep=$3
	shift 3
	t_exec env -u TRACE_SESSION -u TRACE_PARENT -u TRACE_QUIET -u BROKER_CONFIG \
		-u FAKE_STORE_THEN_FAIL -u FAKE_REFUSE \
		PATH="$STUBDIR:$BASE_PATH" FORGE="$FORGE" FAKE_PR="$_b_pr" FAKE_HEAD="$FAKE_HEAD" \
		FAKE_BASE="$FAKE_BASE" FAKE_DIFF="$FAKE_DIFF" AGENTIC_SDLC_FEED=off \
		TRACE_DIR="$TRACE_DIR" TRACE_CONFIG="$ROOT/scripts/trace.kit.config.sh" TRACE_RUN="$_b_run" \
		"$@" sh "$BROKER" "$_b_pr" "$_b_rep"
}

# stored <reviews|comments> — how many bodies the forge holds.
stored() { ls "$FORGE/$1" 2>/dev/null | grep -c '\.url$'; }
# posts <reviews|comments> — how many POSTs the forge saw for that kind.
posts() { grep -c "^ARGV: .*--method POST .*/$1" "$FORGE/log"; }
# marker_line <reviews|comments> <n> — the first line of the n-th stored body.
marker_line() { ls "$FORGE/$1" 2>/dev/null | sed -n 's/\.body$//p' | sort -n | sed -n "${2}p" |
	while read -r _ml; do head -n 1 "$FORGE/$1/$_ml.body"; done; }
# url_of <reviews|comments> <n> — the n-th stored body's URL.
url_of() { ls "$FORGE/$1" 2>/dev/null | sed -n 's/\.url$//p' | sort -n | sed -n "${2}p" |
	while read -r _uo; do cat "$FORGE/$1/$_uo.url"; done; }
# trace_lines — every event the case's trace holds, one JSON line each.
trace_lines() { cat "$TRACE_DIR"/*.jsonl "$TRACE_DIR"/*/*.jsonl "$TRACE_DIR"/*/*/*.jsonl 2>/dev/null; }
# trace_count <fixed string> — how many trace events carry it.
trace_count() { trace_lines | grep -cF "$1"; }

show_state() {
	echo "        broker exit $T_STATUS; stderr:"
	printf '%s\n' "$T_ERR" | head -6 | sed 's/^/        | /'
	echo "        forge log:"
	grep -E '^(POSTED|ARGV: .*POST)' "$FORGE/log" | sed 's/^/        | /' | head -8
}

# has_key <reviews|comments> <n> <run> <step> — the n-th body's marker line is
# one hidden HTML comment naming the broker and carrying <run>:<step>.
has_key() {
	_hk=$(marker_line "$1" "$2")
	case $_hk in
	"<!-- forge-broker"*"$3:$4"*"-->"*) return 0 ;;
	*) return 1 ;;
	esac
}

# ================================================================================
banner "R1 each-posted-body-carries-its-idempotency-key-in-its-hidden-marker"
fresh_case 51
broker "$RUN" 51 "$REPORT1"
[ "$T_STATUS" = 0 ] && pass "a first post exits 0" || { fail "a first post exits $T_STATUS"; show_state; }
[ "$(stored reviews)" = 1 ] && [ "$(stored comments)" = 1 ] &&
	pass "one review and one comment are at the forge" ||
	fail "expected one review and one comment at the forge, found $(stored reviews) and $(stored comments)"
if has_key reviews 1 "$RUN" review-post; then
	pass "the review's marker carries $RUN:review-post"
else
	fail "the review's marker does not carry the key $RUN:review-post: $(marker_line reviews 1)"
fi
if has_key comments 1 "$RUN" comment-post; then
	pass "the comment's marker carries $RUN:comment-post"
else
	fail "the comment's marker does not carry the key $RUN:comment-post: $(marker_line comments 1)"
fi
case $(marker_line reviews 1) in
*"$RUN:comment-post"*) fail "the review's marker carries the comment's key" ;;
*) pass "the review's marker carries no comment key" ;;
esac

# ================================================================================
banner "R2 a-retry-after-a-stored-but-failed-review-leaves-one-review-and-traces-its-url-once"
fresh_case 52
broker "$RUN" 52 "$REPORT1" FAKE_STORE_THEN_FAIL=reviews
[ "$T_STATUS" != 0 ] && pass "the attempt the forge answered with a failure exits $T_STATUS" ||
	fail "the attempt the forge answered with a failure exits 0"
[ "$(posts reviews)" = 1 ] && pass "the failing attempt POSTs the review once — the broker never retries on its own" ||
	{ fail "the failing attempt POSTed the review $(posts reviews) times"; show_state; }
[ "$(posts comments)" = 0 ] && pass "…and attempts no comment" || fail "the failing attempt POSTed $(posts comments) comment(s)"
REVIEW_URL=$(url_of reviews 1)
broker "$RUN" 52 "$REPORT1"
[ "$T_STATUS" = 0 ] && pass "the retry under the same run exits 0" || { fail "the retry exits $T_STATUS"; show_state; }
[ "$(stored reviews)" = 1 ] && pass "exactly one review is on the pull request" ||
	{ fail "the pull request holds $(stored reviews) reviews after the retry"; show_state; }
[ "$(stored comments)" = 1 ] && pass "exactly one comment is on the pull request" ||
	fail "the pull request holds $(stored comments) comments after the retry"
has_key reviews 1 "$RUN" review-post && pass "the one review carries $RUN:review-post" ||
	fail "the one review carries no key $RUN:review-post: $(marker_line reviews 1)"
printf '%s\n' "$T_OUT" | grep -qxF "$REVIEW_URL" && pass "the retry prints the stored review's URL" ||
	fail "the retry does not print the stored review's URL $REVIEW_URL"
n=$(trace_count "$REVIEW_URL")
[ "$n" = 1 ] && pass "the trace records the review's URL once" ||
	{ fail "the trace records the review's URL $n times"; trace_lines | grep -F "$REVIEW_URL" | sed 's/^/        | /' | head -4; }

# ================================================================================
banner "R2 a-retry-whose-report-was-rewritten-finds-the-runs-key-and-posts-no-second-review"
fresh_case 53
broker "$RUN" 53 "$REPORT1" FAKE_STORE_THEN_FAIL=reviews
REVIEW_URL=$(url_of reviews 1)
broker "$RUN" 53 "$REPORT2"
[ "$T_STATUS" = 0 ] && pass "the retry with a rewritten report exits 0" || { fail "the retry exits $T_STATUS"; show_state; }
[ "$(posts reviews)" = 1 ] && [ "$(stored reviews)" = 1 ] &&
	pass "the key decides, not the content: no second review is posted" ||
	{ fail "a rewritten report under the same run left $(stored reviews) reviews — the key was not looked up"; show_state; }
[ "$(stored comments)" = 1 ] && pass "the comment is posted once" || fail "the pull request holds $(stored comments) comments"
n=$(trace_count "$REVIEW_URL")
[ "$n" = 1 ] && pass "the trace records the stored review's URL once" ||
	fail "the trace records the stored review's URL $n times"

# ================================================================================
banner "R2 a-body-at-the-forge-wins-over-an-empty-trace-and-nothing-is-posted"
# The run's first attempt landed both bodies and died before its trace: the
# forge holds them under the run's key, the trace holds nothing. A rewritten
# report makes the content hash useless, so only the key can find them.
fresh_case 54
broker "$RUN" 54 "$REPORT1"
REVIEW_URL=$(url_of reviews 1)
COMMENT_URL=$(url_of comments 1)
rm -rf "$TRACE_DIR"
mkdir -p "$TRACE_DIR"
: >"$FORGE/log"
broker "$RUN" 54 "$REPORT2"
[ "$T_STATUS" = 0 ] && pass "the retry exits 0" || { fail "the retry exits $T_STATUS"; show_state; }
[ "$(posts reviews)" = 0 ] && [ "$(posts comments)" = 0 ] && pass "nothing is posted" ||
	{ fail "the retry POSTed $(posts reviews) review(s) and $(posts comments) comment(s) though the forge holds the run's key"; show_state; }
printf '%s\n' "$T_OUT" | grep -qxF "$REVIEW_URL" && printf '%s\n' "$T_OUT" | grep -qxF "$COMMENT_URL" &&
	pass "it prints the forge's two URLs" || fail "it does not print the forge's URLs $REVIEW_URL and $COMMENT_URL"
n=$(trace_count "$REVIEW_URL")
[ "$n" = 1 ] && pass "the trace records the forge's review URL once" ||
	fail "the trace records the forge's review URL $n times"

# ================================================================================
banner "R3 a-key-the-forge-does-not-hold-is-posted-once"
# The forge holds another run's bodies, of another report: neither the key
# nor the content is this run's.
fresh_case 55
broker "$OTHER_RUN" 55 "$REPORT1"
: >"$FORGE/log"
broker "$RUN" 55 "$REPORT2"
[ "$T_STATUS" = 0 ] && pass "the post under a key the forge does not hold exits 0" || { fail "it exits $T_STATUS"; show_state; }
[ "$(posts reviews)" = 1 ] && [ "$(posts comments)" = 1 ] && pass "one review and one comment are posted, once each" ||
	{ fail "expected one review and one comment POST, saw $(posts reviews) and $(posts comments)"; show_state; }
has_key reviews 2 "$RUN" review-post && pass "the new review carries this run's key" ||
	fail "the new review does not carry $RUN:review-post: $(marker_line reviews 2)"
has_key comments 2 "$RUN" comment-post && pass "the new comment carries this run's key" ||
	fail "the new comment does not carry $RUN:comment-post: $(marker_line comments 2)"
# And an empty forge: the first attempt posts once.
fresh_case 56
broker "$RUN" 56 "$REPORT1"
[ "$(posts reviews)" = 1 ] && [ "$(posts comments)" = 1 ] && pass "an empty forge gets one review and one comment" ||
	fail "an empty forge saw $(posts reviews) review and $(posts comments) comment POST(s)"
has_key reviews 1 "$RUN" review-post && has_key comments 1 "$RUN" comment-post &&
	pass "both carry this run's key" || fail "the first post's bodies do not carry this run's keys"

# ================================================================================
banner "R4 a-lookup-the-forge-refuses-posts-nothing-and-fails-unknown-outcome"
for kind in reviews comments; do
	fresh_case 57
	broker "$RUN" 57 "$REPORT1" FAKE_REFUSE=$kind
	[ "$T_STATUS" = 69 ] && pass "a refused $kind lookup exits 69" || { fail "a refused $kind lookup exits $T_STATUS"; show_state; }
	[ "$(posts reviews)" = 0 ] && [ "$(posts comments)" = 0 ] && pass "…and posts nothing" ||
		fail "a refused $kind lookup still POSTed $(posts reviews) review(s), $(posts comments) comment(s)"
	printf '%s\n' "$T_ERR" | grep -qF 'unknown-outcome' && pass "…and says unknown-outcome on stderr" ||
		{ fail "a refused $kind lookup does not say unknown-outcome"; show_state; }
	n=$(trace_lines | grep -F '"subject":"pr:#57"' | grep -cF '"outcome":"unknown-outcome"')
	[ "$n" = 1 ] && pass "…and records one event with outcome unknown-outcome for pr:#57" ||
		{ fail "a refused $kind lookup records $n events with outcome unknown-outcome for pr:#57"; trace_lines | sed 's/^/        | /' | head -4; }
done

# ================================================================================
FWD_SUB=forge-broker-kit
forward_line() {
	printf '%s\n' "command -v agentic-sdlc >/dev/null 2>&1 || { echo \"x forge-broker.kit: the agentic-sdlc program is not installed — install it with the kit's install.sh (UPDATING.md)\" >&2; exit 127; }; AGENTIC_SDLC_SCRIPT=\$0 exec agentic-sdlc $FWD_SUB \"\$@\""
}
is_forward() {
	[ "$(head -1 "$BROKER")" = '#!/bin/sh' ] || return 1
	_if_code=$(sed '1d' "$BROKER" | grep -v '^[[:space:]]*#' | grep -v '^[[:space:]]*$')
	[ "$_if_code" = "$(forward_line)" ]
}

banner "R21 the-brokers-file-is-the-forward-listed-rust-in-the-inventory"
if is_forward; then
	pass "scripts/forge-broker.kit.sh is the forward: one code line, the guarded exec"
else
	fail "scripts/forge-broker.kit.sh is not the forward — its sh body is still there, so the broker is not ported (T-123)"
fi
grep -qx 'scripts/forge-broker.kit.sh 4 rust' "$ROOT/scripts/port-inventory.kit.txt" &&
	pass "the inventory lists scripts/forge-broker.kit.sh wave 4 rust" ||
	fail "the inventory does not list scripts/forge-broker.kit.sh as '4 rust': $(grep '^scripts/forge-broker.kit.sh ' "$ROOT/scripts/port-inventory.kit.txt")"

banner "R21 the-brokers-own-suite-passes-against-the-forward"
if ! is_forward; then
	fail "tests/forge-broker.test.sh: scripts/forge-broker.kit.sh is not yet the forward, so the suite would judge the sh body, not the program"
elif BIN=$(t_build_program "$ROOT" "$SCRATCH/build.log"); then
	mkdir -p "$SCRATCH/progbin"
	ln -sf "$BIN" "$SCRATCH/progbin/agentic-sdlc"
	if env PATH="$SCRATCH/progbin:$BASE_PATH" AGENTIC_SDLC_FEED=off sh "$ROOT/tests/forge-broker.test.sh" >"$SCRATCH/suite-forge-broker.log" 2>&1; then
		pass "tests/forge-broker.test.sh passes, unchanged, against the forward"
	else
		fail "tests/forge-broker.test.sh fails against the forward:"
		grep -E '^ *(✗|FAIL|not ok)' "$SCRATCH/suite-forge-broker.log" | head -8 | sed 's/^/        | /'
	fi
else
	fail "$BIN"
fi

t_done
