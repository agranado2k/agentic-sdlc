#!/bin/sh
# tests/retro-skill.test.sh — the /retro contract, checked as TEXT.
#
# /retro is the one sanctioned reader of the trace besides the operator and a
# diagnosis (ADR-0008 clause 7; PRD #237, ticket #254). It is a document an
# agent obeys, so — the same honest boundary as tests/housekeeping-skill.test.sh
# — the external behavior IS the text, and this suite pins the tokens a session
# following it must run and the rules it must keep:
#
#   1. The EIGHT fixed questions, named and numbered: tier calibration, review
#      signal per sub-agent, recurring failures, diagnosis calibration, spend,
#      chain health, aim calibration (the seventh, added at the PRD
#      re-evaluation of 2026-09-28, reads the `feedback` events) and stamp
#      calibration (the eighth, PRD #273, ticket #281): per decision field and
#      per skill, never one number for the chain; the oracle clause on every
#      row; and three limits the question states instead of papering over —
#      the dismissal denominator overcounts where a raise carries no posted
#      marker (#332), the label's override rate is
#      computable only from stamps that carry `data.label_proposed` (ticket
#      #354), and a row with too few events prints no rate.
#   2. It reads through the plain `sh scripts/trace.sh show|summary|export`
#      name — never the kit's never-shipped wrapper — and verifies first.
#   3. The report and its CSV land IN THE PROJECT, at the root checkout:
#      .retro/<YYYY>/<MM>/retro-<YYYYMMDDTHHMMSSZ>.md and .csv, the root found
#      through git's common directory the way scripts/trace.sh finds it for a
#      relative TRACE_DIR — so a retro run from a linked worktree lands at the
#      root and survives the worktree's pruning (ticket #349; before it the
#      report went to the OS temp directory and was lost with it). The folder
#      is gitignored beside .trace/, and the one-line derivation the skill
#      quotes is RUN here from a scratch worktree (section 9).
#   4. Findings are routed to /to-tickets as candidates; it never fixes, never
#      edits a skill, never pushes or merges. A recurring failure becomes a
#      rule with a failing check, never a preloaded lessons file (shared
#      invariant §11).
#   5. It opens and closes a run — begin / end — and the end carries
#      data.findings=<count>; every trace call ends in `|| :`; every kind it
#      emits is one the script knows; every documented span RUNS against a
#      scratch trace (placeholders filled) and what it wrote verifies.
#   6. The default window is since its own last run.end.
#   7. It is planner work, its frontmatter is specification-clean, every
#      command and path it names resolves, and no model id appears.
#   8. The roster knows it: VERSION's skills manifest, both manuals, README,
#      the provenance file, /housekeeping's checklist (a retro ran inside the
#      window), the trace-skills suite's named exclusion, bootstrap's KIT_ONLY
#      list and a kit CI job for this suite. Every surface that counts the
#      questions counts eight.
#   9. It learns from its own runs (ticket #461, section 13): the window is
#      the last CLOSED retro, a retro open beside it is named and never
#      closed, sibling reports in the same window are named, questions 5 and
#      6 read the compaction gap, the phantom stops and the wait-bound keys,
#      and a finding is searched for in the tracker before it is recorded.
#  10. Questions 7 and 8 retire, per window, while a binding decision record
#      says the project accepts train-only verdicts (#572, section 15): the
#      spans that count each question's operator verdicts RUN over two
#      fixture windows, and the kit's own record is found by the span.
#  11. Question 5 answers spend per tier, skill and cascade rung (#595,
#      spend/R22, section 16): its spend span RUNS over a fixture trace of
#      attributed, unattributed and cascade spawns, and prints the rows,
#      the order-of-magnitude buckets and the unattributed row.
#  12. Question 8 counts the risk rule against the planner (process/R66,
#      R67, #912, section 21): its risk span RUNS over a fixture trace of
#      `risk.judge` events and prints UC5's counts, leaves a tripped switch's
#      verdicts out and says how many; the risk override per Risk-confidence
#      is read like the label's and counts as an operator verdict.
#
# NOT HELD here, on purpose: question 8's "what counts as a finding"
# criteria and the rubric version its tier oracle names. Both are on the
# behavior confirm-list of PR #329, the human's to confirm; a pin would
# decide them first.
#
# NOT simulable here: the pass itself, which reads a real trace and writes a
# report. The ticket's demo — a retro over this repo's own trace — is run by
# hand and quoted in the delivering PR. What IS run here (section 2c) is
# question 8's arithmetic over a FIXTURE trace in scratch: the kit's own
# trace holds too few calibration pairs to print a rate, and a rule whose
# numbers were never computed once is a claim.
#
# Every case was driven RED first (hard rule 9): the suite was written against
# a tree with no .agents/skills/retro/.
#
# Usage: sh tests/retro-skill.test.sh

set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
. "$ROOT/tests/lib.sh"
t_init

SKILL=".agents/skills/retro/SKILL.md"
SKILL_ABS="$ROOT/$SKILL"
SIDECAR=".agents/skills/retro/QUESTIONS.md"
SIDECAR_ABS="$ROOT/$SIDECAR"
TRACE="scripts/trace.sh"

cd "$ROOT" || exit 2

# The span tokeniser and the placeholder filler are tests/lib.sh's
# (t_trace_lines, t_trace_spans, t_trace_runnable), shared with
# tests/trace-skills.test.sh (M-4, review of PR #293).

# window_section — SKILL.md's "The window" section: the window span is the
# first trace span in it (ticket #461).
window_section() { awk '/^## The window/ { on = 1; next } /^## / { on = 0 } on' "$SKILL_ABS"; }

# flat — stdin as one line, runs of spaces squeezed: a rule that wraps across
# two lines is still the rule, and a needle is matched against the sentence.
flat() { tr '\n' ' ' | tr -s ' '; }

# no_seven <file, relative to the root> — no surface still counts seven
# questions, in either spelling, and not across a line break either: a
# line-based grep passes "seven\nquestions" (review of PR #329, L-4).
no_seven() {
	flat <"$ROOT/$1" | grep -qE 'seven (fixed )?questions' &&
		fail "$1 still counts seven questions" || pass "$1 nowhere counts seven questions"
}

# ---------------------------------------------------------------------------
banner "0. The files under test"
# ---------------------------------------------------------------------------
[ -f "$SKILL_ABS" ] && pass "$SKILL exists" || {
	fail "$SKILL is missing — nothing else in this suite means anything"
	t_done "/retro contract"
}
[ -f "$SIDECAR_ABS" ] && pass "$SIDECAR exists — the questions in full live beside the order" ||
	fail "$SIDECAR is missing"
if [ -L "$ROOT/.claude/skills/retro" ] && [ -f "$ROOT/.claude/skills/retro/SKILL.md" ]; then
	pass "the harness bridge symlink resolves to the canonical skill"
else
	fail "no resolving symlink at .claude/skills/retro"
fi

# ---------------------------------------------------------------------------
banner "1. Frontmatter: the open standard's fields; the pass is planner work"
# ---------------------------------------------------------------------------
t_assert_skill_frontmatter "$(dirname "$SKILL_ABS")"
phase=$(awk 'NR == 1 && /^---/ { fm = 1; next } fm && /^---/ { exit } fm && /^metadata:/ { m = 1; next } m && /^[A-Za-z]/ { m = 0 } m && /^[ \t]+phase:/ { sub(/^[ \t]+phase:[ \t]*/, ""); print; exit }' "$SKILL_ABS")
[ "$phase" = planner ] && pass "metadata.phase is planner — its findings constrain the tickets that follow" ||
	fail "metadata.phase is '$phase', not planner"

# ---------------------------------------------------------------------------
banner "2. The eight fixed questions, named and numbered, in both files"
# ---------------------------------------------------------------------------
# Only the questions section counts in SKILL.md — the procedure below it
# numbers its steps too.
questions() { awk '/^## The eight questions/ { on = 1; next } /^## / { on = 0 } on' "$SKILL_ABS"; }
items=$(questions | grep -c '^[0-9][0-9]*\. \*\*')
[ "$items" = 8 ] && pass "the questions section has eight numbered items" || fail "the questions section has $items numbered items, not eight"
for q in 'Tier calibration' 'Review signal' 'Recurring failures' 'Diagnosis calibration' 'Spend' 'Chain health' 'Aim calibration' 'Stamp calibration'; do
	questions | grep -q "\*\*$q" && pass "SKILL.md names the question '$q'" || fail "SKILL.md does not name the question '$q'"
	grep -q "^## [1-8]\. $q" "$SIDECAR_ABS" && pass "QUESTIONS.md carries '$q' as a numbered section" ||
		fail "QUESTIONS.md has no numbered section for '$q'"
done
sidecar_sections=$(grep -c '^## [1-9]\. ' "$SIDECAR_ABS")
[ "$sidecar_sections" = 8 ] && pass "QUESTIONS.md has exactly eight numbered sections" || fail "QUESTIONS.md has $sidecar_sections numbered sections, not eight"
grep -q '^# The eight questions' "$SIDECAR_ABS" && pass "QUESTIONS.md's title counts eight" || fail "QUESTIONS.md's title does not say eight questions"
# Each question reads named kinds and fields of the trace. The sidecar is the
# half the pass executes, so the kinds are held there.
assert_file_has "$SIDECAR" "ticket.write" "tier calibration reads the tier stamped at write time"
assert_file_has "$SIDECAR" "tier_proposed" "…and the quiz override the stamp records"
assert_file_has "$SIDECAR" "pr.iterate" "tier calibration counts iterations per tier"
assert_file_has "$SIDECAR" "finding.raise" "review signal reads the findings raised"
assert_file_has "$SIDECAR" "finding.triage" "…and how each was triaged"
assert_file_has "$SIDECAR" "data.agent" "review signal is PER SUB-AGENT"
assert_file_has "$SIDECAR" "rejected" "review signal counts the rejections"
assert_file_has "$SIDECAR" "policy citation" "…that cite a policy — a decision record or an article"
# Review ids restart with every review, and only a LOCAL triage has a raise
# at all (second review of PR #293): a join on the bare id conflates two
# reviews of one PR, and an orphan rule over every source turns each check,
# bot and human triage into a false chain-health finding.
assert_file_has "$SIDECAR" "\`data.source=local\`" "review signal joins only the triages that have a raise — the local ones"
assert_file_has "$SIDECAR" "latest raise" "…and pairs each with the latest raise of its id, since ids restart per review"
# …and only an Axis-1 id has a raise: /review-pr records its second axis as
# a verdict count, so a local triage of a confirm-list item is no orphan.
assert_file_has "$SIDECAR" "has no raise by design" "a confirm-list triage is not read as a finding raised by nobody"
assert_file_has "$SIDECAR" "about the stamping" "a defaulted start is /to-tickets not stamping, not the rubric misjudging"
grep -qE 'exit 3' "$SKILL_ABS" && awk '/^## Routing/ { on = 1; next } /^## / { on = 0 } on' "$SKILL_ABS" | grep -q 'operator' &&
	pass "the routing section names its one exception — exit 3 goes to the operator" ||
	fail "step 1 routes exit 3 to the operator while Routing says everything goes to /to-tickets"
assert_file_has "$SIDECAR" "hypothesis" "diagnosis calibration reads the hypotheses"
assert_file_has "$SIDECAR" "data.rank" "…at the rank each held"
assert_file_has "$SIDECAR" "confirmed" "…against the one confirmed"
assert_file_has "$SIDECAR" "session.usage" "spend reads the per-model token sums"
assert_file_has "$SIDECAR" "unpriced" "spend names the model the price table does not"
# A priced read says on stderr when the price table is past its window
# (ADR-0008 clause 6); a retro that drops stderr quotes stale costs bare.
assert_file_has "$SIDECAR" "Last checked" "spend reads the stale-table advisory and dates every cost figure"
grep -qE 'never[^.]*TRACE_QUIET=1' "$SKILL_ABS" && pass "the reads keep stderr — the switch that silences the advisory is named as NEVER used" ||
	fail "SKILL.md does not forbid TRACE_QUIET=1 on its reads — the stale-table advisory would be silenced"
assert_file_has "$SIDECAR" "spawn.end" "chain health reads how spawns ended"
for o in fail timeout budget unreachable; do
	assert_file_has "$SIDECAR" "\`$o\`" "chain health names the spawn outcome '$o'"
done
# H-1 (review of PR #293): a window with no spawn.end at all is ONE finding
# about the emitter, never one per spawn — or every spawn is a finding.
assert_file_has "$SIDECAR" "no \`spawn.end\` at all" "an absent kind is one finding about the emitter, not one per spawn"
# `outcome=in-session` is what EVERY spawn a skill runs itself carries — it
# marks no fallback (second review of PR #293, M-3).
assert_file_lacks "$SIDECAR" "\`spawn outcome=in-session\` beside it" "in-session is not read as the trace of a fallback"
assert_file_has "$SIDECAR" "not a fallback marker" "…and the sidecar says so, since the word invites the misreading"
# A stamp the implementer disputed, or found missing, is the most direct
# tier-calibration signal the chain emits (L-2).
for o in disputed defaulted; do
	assert_file_has "$SIDECAR" "\`$o\`" "tier calibration counts the ticket.start outcome '$o'"
done
assert_file_has "$SIDECAR" "merge.land" "chain health finds PRs with no landing"
assert_file_has "$SIDECAR" "\`feedback\`" "aim calibration reads the feedback events"
for v in hit adjusted missed; do
	assert_file_has "$SIDECAR" "\`$v\`" "aim calibration names the verdict '$v'"
done
assert_file_has "$SIDECAR" "re-cut" "aim calibration asks how many landed slices were followed by a re-cut"

# ---------------------------------------------------------------------------
banner "2b. The eighth question: stamp calibration (PRD #273, ticket #281)"
# ---------------------------------------------------------------------------
# Held to the eighth SECTION of the sidecar, flattened to one line: a token
# that question 1 or 2 happens to carry proves nothing about question 8, and
# a rule that wraps across two lines is still the rule. And held to its PROSE:
# the fenced example rows and the `Reads:` line repeat the rules' own words
# (`— oracle: `, `no held-out set`, `too few`, `run.start`), so a needle they
# satisfy survives the rule's deletion (review of PR #329, H-5). The rows are
# read apart, as rows.
sec8() { awk '/^## 8\. / { on = 1; next } /^## / { on = 0 } on' "${1:-$SIDECAR_ABS}"; } # [<sidecar file>]
fenced() { awk '/^```/ { fence = !fence; next } fence'; } # stdin's fenced lines, the example rows
unfenced() { awk '/^```/ { fence = !fence; next } !fence'; } # stdin's lines outside a fence, the prose
stamp=$(sec8 | awk '/^```/ { fence = !fence; next } !fence' | awk '/^\*Reads: / { reads = 1 } !reads; reads && /\*$/ { reads = 0 }' | flat)
reads8=$(sec8 | awk '/^\*Reads: / { reads = 1 } reads; reads && /\*$/ { reads = 0 }' | flat)
rows8=$(sec8 | fenced)
[ -n "$stamp" ] && [ -n "$reads8" ] && [ "$(printf '%s\n' "$rows8" | grep -c .)" -ge 3 ] &&
	pass "question 8 has rule prose, a Reads line and example rows — each read apart" ||
	fail "question 8 could not be split into its prose, its Reads line and its example rows"
reads_has() { # <needle> <message>
	case "$reads8" in
	*"$1"*) pass "$2" ;;
	*) fail "$2 — question 8's Reads line does not name: $1" ;;
	esac
}
stamp_has() { # <needle> <message>
	case "$stamp" in
	*"$1"*) pass "$2" ;;
	*) fail "$2 — question 8 does not say: $1" ;;
	esac
}
# What it reads: the tier's stamp and its outcome on ONE event, the finding's
# severity through the join ADR-0008's amendment of 2026-09-30 fixed.
reads_has '`ticket.write`' "stamp calibration reads the ticket as it was published"
reads_has '`data.confidence`' "…the confidence the tier was stamped with"
reads_has '`data.tier_proposed`' "…and the tier before the quiz, against the published one"
reads_has '`finding.raise`' "…the finding as raised, for its severity"
reads_has '`finding.dismiss`' "…and the human's dismissal of it"
stamp_has '`data.where`' "the dismissal joins its raise on the subject and data.where"
# The rule the PRD's story 14 asks for: an easy field must not hide a hard one.
stamp_has 'per decision field and per skill' "the question is answered per decision field and per skill"
stamp_has 'never one number for the chain' "…never as one number for the chain"
stamp_has 'per value the stamp carried' "…one row per field, per skill, per value the stamp carried"
# The tier's rows (H-3, review of PR #329): which event is read, what an
# override is, and who is left out of the denominator are the arithmetic —
# each survived a hand mutation before it was pinned here.
stamp_has 'Take one `ticket.write` per subject, the latest by `ts`' "one ticket.write per subject, the latest by ts"
stamp_has 'group by `data.confidence`' "…grouped by the confidence the tier was stamped with"
stamp_has 'when its `tier` differs from its `data.tier_proposed`' "an override is a published tier that differs from the proposed one"
stamp_has 'of how many carry both keys' "the denominator is the tickets that carry both keys"
stamp_has 'a row named `unstamped`' "a ticket.write from before the stamp existed goes on a row named unstamped"
stamp_has 'leave it out of the denominator' "a ticket with no proposed tier is counted on its row and left out of the denominator"
stamp_has 'goes on the `undeclared` row' "a confidence outside the three words goes on the undeclared row"
# The skill is the RUN's: a finding.raise carries its run and no skill of its
# own (the kit's own trace, read for this ticket's demo), so a reader that
# pivots on the event's skill column files every severity row under nothing.
stamp_has '`run.start`' "the skill that stamped is read from the run's run.start where the event names none"
stamp_has '`unattributed`' "…and an event nothing attributes is a row that says so"
# H-1 (review of PR #329): /to-tickets opens no run and its ticket.write names
# no skill, so the two sources above file EVERY tier and label row under
# `unattributed`. The reader's third source is the kind itself, for a kind
# exactly one chain skill emits — a fact tests/trace-skills.test.sh holds, not
# this prose — and a row attributed that way says so.
stamp_has 'for a kind exactly one chain skill emits, that skill' "a kind one skill emits names that skill where the event and its run name none"
stamp_has 'a `ticket.write` is `/to-tickets`'"'"'s' "…a ticket.write is the ticket-writing skill's"
stamp_has 'a `finding.raise` is `/review-pr`'"'"'s' "…a finding.raise the reviewing skill's"
stamp_has '`(by kind)`' "…and the row says it was attributed by kind"
case "$stamp" in
*"event's own \`skill\`"*'`run.start`'*'exactly one chain skill emits'*'`unattributed`'*)
	pass "the four sources are read in one order: the event, its run, its kind, then unattributed" ;;
*) fail "question 8 does not give the attribution order: the event's own skill, its run's run.start, its kind, then unattributed" ;;
esac
# The example rows agree with the rule: a tier or label row is /to-tickets'
# by kind, a severity row /review-pr's through its run.
bad_rows=$(printf '%s\n' "$rows8" | grep -E '^(tier|label) ' | grep -vF ' · to-tickets (by kind) · ' || true)
[ -z "$bad_rows" ] && printf '%s\n' "$rows8" | grep -qE '^tier ' && printf '%s\n' "$rows8" | grep -qE '^label ' &&
	pass "every example tier and label row names to-tickets, attributed by kind" ||
	fail "an example tier or label row does not read '· to-tickets (by kind) ·' — the example contradicts the attribution rule"
printf '%s\n' "$rows8" | grep -E '^severity ' | grep -qF ' · review-pr · ' &&
	pass "the example severity row names review-pr, read from its run" ||
	fail "the example severity row does not read '· review-pr ·'"
# M-1 (review of PR #329): three trace values name a row — a confidence, a
# severity, a skill — and trace data can carry forge text. Each is held to
# what the project declares before it is printed; anything else is ONE row
# per field that prints a count and never the value. One word for it, too:
# the confidence's `other` was the same rule under a second name.
stamp_has 'A row is never named by trace text' "a row is never named by trace text"
stamp_has '`sh scripts/vocab.sh fields`' "a confidence and a severity are held to the declared vocabulary, read from the checker"
stamp_has 'a directory under `.agents/skills/`' "a skill is held to the skills the project holds"
stamp_has 'prints the count and never the value' "…which prints the count and never the value"
case "$stamp" in
*'under `other`'*) fail "question 8 still files an undeclared confidence under 'other' — one rule, one row name: undeclared" ;;
*) pass "no second name for the undeclared row" ;;
esac
# The reader's dependency is real: the checker declares both fields, and the
# example rows' own names pass the rule they sit under.
declared=$(sh "$ROOT/scripts/vocab.sh" fields 2>/dev/null)
for f in confidence severity; do
	printf '%s\n' "$declared" | grep -q "^$f: ." && pass "sh scripts/vocab.sh fields declares $f" ||
		fail "sh scripts/vocab.sh fields prints no '$f:' line — question 8 holds its row names to it"
done
row_bad=
while IFS= read -r row; do
	[ -n "$row" ] || continue
	field=$(printf '%s\n' "$row" | awk -F ' · ' '{ print $1 }')
	skill=$(printf '%s\n' "$row" | awk -F ' · ' '{ sub(/ \(by kind\)$/, "", $2); print $2 }')
	value=$(printf '%s\n' "$row" | awk -F ' · ' '{ split($3, w, " "); print w[1] }')
	case $field in severity) vocab=severity ;; *) vocab=confidence ;; esac
	[ -d "$ROOT/.agents/skills/$skill" ] || row_bad="$row_bad [skill '$skill']"
	printf '%s\n' "$declared" | sed -n "s/^$vocab: //p" | tr ' ' '\n' | grep -qx -- "$value" || row_bad="$row_bad [$vocab '$value']"
done <<EOF
$rows8
EOF
[ -z "$row_bad" ] && pass "every example row is named by a declared value and a skill the kit holds" ||
	fail "an example row is named by something the rule would file under undeclared:$row_bad"

# The oracle clause (#276) is on EVERY row this question prints, in the form
# the housekeeping checklist gave it.
stamp_has 'Every row carries the oracle clause' "every row carries the oracle clause"
# M-3 (review of PR #329): the clause has ONE wording, the housekeeping
# checklist's, and the glossary's Oracle entry names the same four parts.
# Question 8 paraphrased it ("who wrote the oracle this number was measured
# against"), which is a second form of a rule the kit states once. The
# needle is read out of the checklist, so the two cannot drift apart.
oracle_form='who wrote the test fixtures, when, against which version, and what it was compared to: `— oracle: <who>, <when>, <version>, <comparator>`'
case "$(flat <"$ROOT/.agents/skills/housekeeping/CHECKLIST.md")" in
*"$oracle_form"*) pass "/housekeeping's checklist states the oracle clause's form" ;;
*) fail "/housekeeping's checklist no longer states the oracle clause in the words this suite holds question 8 to — move both together" ;;
esac
stamp_has "$oracle_form" "…in the checklist's own words, not a paraphrase of them"
# …and the checklist admits the glossary's second form (#332, after PR #355):
# a row that measured nothing names no oracle and says why, and is not a
# finding for that. Question 8 says the same of its own rows.
none_form='`— oracle: none — <why>`'
case "$(flat <"$ROOT/.agents/skills/housekeeping/CHECKLIST.md")" in
*"$none_form"*'with neither is a finding'*) pass "/housekeeping's checklist admits the none form, and a row with neither form is the finding" ;;
*) fail "/housekeeping's checklist still gives the four-part clause as the only form — a row in the glossary's $none_form form reads as a finding" ;;
esac
stamp_has "or, on a row that measured nothing, the glossary's other form, $none_form" "question 8's rule admits the none form beside the four-part clause"
oracle_entry=$(awk '/^- \*\*Oracle\*\*/ { on = 1 } on && /^- \*\*/ && !/^- \*\*Oracle\*\*/ { exit } on && /^## / { exit } on' "$ROOT/docs/domain-glossary.md" | flat)
case "$oracle_entry" in
*'who wrote the test fixtures, when'*) pass "the glossary's Oracle entry opens on the same parts" ;;
*) fail "the glossary's Oracle entry no longer says 'who wrote the test fixtures, when'" ;;
esac
# A calibration row has no fixtures: a human's verdict graded the stamp. The
# glossary carries that sense, and question 8 says who stands in the clause.
case "$oracle_entry" in
*"graded by a human's verdict"*) pass "…and carries the sense a calibration row uses: graded by a human's verdict" ;;
*) fail "the glossary's Oracle entry defines only fixtures — a calibration row's oracle, a human's verdict, has no sense there" ;;
esac
stamp_has 'A calibration row has no fixtures' "question 8 says what stands in for the fixtures' author: the human whose verdict graded the stamp"
stamp_has 'the severity bands in `/review-pr` as they stood when the window closed' "a severity row's version is named: the bands as they stood when the window closed"
stamp_has 'the human at the quiz' "the tier rows' oracle is named: the human at the quiz"
stamp_has 'no held-out set' "…and the comparator is named as what it is — no held-out set"
# A row that measured nothing names no oracle and says why: oracle: none — <why>
# (ticket #342). The glossary carries that form, and the example rows hold to it.
case "$oracle_entry" in
*'oracle: none — '*) pass "the glossary's Oracle entry mentions the form: oracle: none — <why>" ;;
*) fail "the glossary's Oracle entry does not mention: oracle: none — <why>" ;;
esac
# The none form does not repeal the entry's rule — the checklist's words, "a
# comparator is always named, never implied" — it is the rule kept where
# there is nothing to name: the row says it has no comparator, instead of
# implying one. Both sentences are held, so neither can be edited into
# contradicting the other.
comparator_rule='a comparator is always named, never implied'
case "$(flat <"$ROOT/.agents/skills/housekeeping/CHECKLIST.md")" in
*"$comparator_rule"*) pass "/housekeeping's checklist states the comparator rule" ;;
*) fail "/housekeeping's checklist no longer states the comparator rule in the words this suite holds the glossary to — move both together" ;;
esac
case "$oracle_entry" in
*"$comparator_rule"*) pass "…and the glossary's Oracle entry still states it in the checklist's words: $comparator_rule" ;;
*) fail "the glossary's Oracle entry no longer states the rule the checklist states: $comparator_rule" ;;
esac
case "$oracle_entry" in
*'no comparator to name'*) pass "…and the none form is that rule kept: a row that measured nothing has no comparator to name, and says so" ;;
*) fail "the glossary's Oracle entry does not say the none form has 'no comparator to name' — read beside the rule, a row naming none would imply one" ;;
esac
# A label row that measured nothing carries the none form (ticket #342): a
# row whose stamps all predate `data.label_proposed` (ticket #354, the label
# half of #332) has no override to read, so no who, when or version to name,
# and a four-part clause there would name an oracle that does not exist. The
# holder reads any sidecar, so the baits below can prove it goes red (hard
# rule 9) without touching the real one.
label_row_of() { # <sidecar file> — question 8's not-computable label example row, or nothing
	sec8 "$1" | fenced | grep -E '^label · .*not computable from the trace today' | head -1
}
label_row_none_form() { # <sidecar file> — exit 0 only when the label row reads `— oracle: none — <why>`
	label_row_of "$1" | grep -qE -- '— oracle: none — [^ ]'
}
# …and the converse, now that a label row can measure: a label row with
# counts was graded by the human at the quiz, so it names that oracle and
# never the none form.
rated_label=$(printf '%s\n' "$rows8" | grep -E '^label · .* [0-9]+ of [0-9]+ overridden ' || true)
[ -n "$rated_label" ] && ! printf '%s\n' "$rated_label" | grep -qF -- '— oracle: none' &&
	printf '%s\n' "$rated_label" | grep -qF -- '— oracle: the human at the quiz, ' &&
	pass "a label row with counts names the human at the quiz as its oracle, never the none form" ||
	fail "question 8 has no label row with counts naming '— oracle: the human at the quiz, …' (or one carries the none form)"
stamp_has 'For a label row: the human at the quiz' "a label row's oracle is named: the human at the quiz"
stamp_has 'carries the none form of the clause' "a label row that measured nothing is said to carry the none form"
label_row=$(label_row_of "$SIDECAR_ABS")
if [ -n "$label_row" ]; then
	label_row_none_form "$SIDECAR_ABS" && pass "the label row carries oracle: none — <why> form" ||
		fail "the label row does not carry oracle: none — <why>; found: $label_row"
else
	fail "no label row found in question 8 examples"
fi
# The bait: three copies of the sidecar whose label row names an oracle it
# does not have, names none and gives no why, or carries no clause at all.
# The holder must refuse every one — and each bait must have planted its
# line: a copy whose label row is missing or unchanged proves nothing.
bait_label_row() { # <sed substitution on the label row> — exit 0 only when the copy's row is there and changed
	sed "/^label · /$1" "$SIDECAR_ABS" >"$SCRATCH/bait-sidecar.md" || return 1
	bait_row=$(label_row_of "$SCRATCH/bait-sidecar.md")
	[ -n "$bait_row" ] && [ "$bait_row" != "$label_row" ]
}
bait_label_row 's/— oracle: none — .*$/— oracle: the human at the quiz, <window>, <version>, published label against proposed; no held-out set/' &&
	! label_row_none_form "$SCRATCH/bait-sidecar.md" &&
	pass "bait: a label row that names a four-part oracle it does not have goes red" ||
	fail "bait: a label row carrying a four-part clause passed as the none form (the holder reads the clause's presence, not its form) — or the bait planted nothing"
bait_label_row 's/— oracle: none — .*$/— oracle: none/' &&
	! label_row_none_form "$SCRATCH/bait-sidecar.md" &&
	pass "bait: a label row that says none and gives no why goes red" ||
	fail "bait: a label row reading '— oracle: none' with no <why> passed (the why is the half that keeps the row honest) — or the bait planted nothing"
bait_label_row 's/ *— oracle: none — .*$//' &&
	! label_row_none_form "$SCRATCH/bait-sidecar.md" &&
	pass "bait: a label row with no oracle clause at all goes red" ||
	fail "bait: a label row with no oracle clause passed the none-form holder — or the bait planted nothing"
# Honesty point 1 (#332): a raise now says whether it was posted, and the
# denominator counts only the posted; a raise recorded before the key existed
# carries no marker, stays in, and its row OVERCOUNTS what a human could have
# dismissed. The row says which form it used.
# Each of these rules has a test that fails without it (review of PR #374,
# H-2): posted_rules_missing reads any sidecar and names every rule it has
# lost, one per line, and one bait per rule proves it red — in the parent
# shell, where a fail counts.
posted_rules_missing() { # <sidecar file>
	_pr_stamp=$(sec8 "$1" | unfenced | flat)
	for _r in \
		'posted denominator|counts only the raises carrying `data.posted=yes`' \
		'unposted out|A raise with `data.posted=no` is in no denominator and in no pairing' \
		'unposted counted beside|count it beside its row, `<n> not posted`' \
		'unmarked overcounts|A raise that carries no `data.posted` was recorded before the key existed, and the denominator **overcounts**' \
		'row names its form|Each severity row says which form it used — `posted only`, or `overcounts`' \
		'lower bound|the rate is a lower bound on the share of posted findings'; do
		case "$_pr_stamp" in *"${_r#*|}"*) ;; *) printf '%s\n' "${_r%%|*}" ;; esac
	done
	# …and every severity example row carries the form it used.
	_pr_bare=$(sec8 "$1" | fenced | grep -E '^severity · ' | grep -vE '   (posted only|overcounts)   ' || true)
	_pr_any=$(sec8 "$1" | fenced | grep -cE '^severity · ')
	[ -z "$_pr_bare" ] && [ "$_pr_any" -gt 0 ] || printf '%s\n' 'example row names its form'
}
missing=$(posted_rules_missing "$SIDECAR_ABS" | tr '\n' ',' | sed 's/,$//')
[ -z "$missing" ] && pass "the posted marker's rules are all stated: the denominator, the unposted counted beside, the overcount, the form each row names, and the example rows carry it" ||
	fail "question 8 has lost posted-marker rules: $missing"
for b in \
	'posted denominator|s/counts only the raises carrying `data.posted=yes`/counts the raises/' \
	'unposted out|s/is in no denominator and in no pairing/is counted/' \
	'unposted counted beside|s/`<n> not posted`/nowhere/' \
	'unmarked overcounts|s/the denominator \*\*overcounts\*\*/the denominator is exact/' \
	'row names its form|s/says which form it used — `posted only`, or/may name a form, or/' \
	'lower bound|s/the rate is a lower bound on the share/the rate is the share/' \
	'example row names its form|/^severity · /s/   posted only   /   /'; do
	sed "${b#*|}" "$SIDECAR_ABS" >"$SCRATCH/bait-sidecar.md"
	! cmp -s "$SCRATCH/bait-sidecar.md" "$SIDECAR_ABS" && posted_rules_missing "$SCRATCH/bait-sidecar.md" | grep -qxF -- "${b%%|*}" &&
		pass "bait: question 8 without '${b%%|*}' goes red" ||
		fail "bait: question 8 without '${b%%|*}' was not caught — or the bait planted nothing"
done
# …and a dismissal is one (data.thread, data.where) pair per subject — a
# resolved thread and its dismissed review can both emit.
stamp_has '(`data.thread`, `data.where`) pair' "a dismissal is identified by the (data.thread, data.where) pair"
stamp_has 'pair, counted once per subject' "…and counted once per subject"
# H-2 (review of PR #329): the join had two rules that disagreed on a PR
# reviewed twice — "the latest raise at that data.where" picks one raise,
# "two findings on one line both count" picks two. ONE rule now: the latest
# raise there before the dismissal, and its same-review siblings on the line.
stamp_has 'One pairing rule' "the severity join states one pairing rule"
stamp_has 'pairs with the latest raise on its subject at its `data.where` before it, by `ts`' "a dismissal pairs with the latest raise at its data.where before it"
stamp_has 'from the same review — the same `run`' "…and with that raise's same-review siblings on the line, told apart by run"
stamp_has "An earlier review's raise at that line is not paired; it stays in the denominator" "an earlier review's raise at the line is not paired, and stays in the denominator"
stamp_has 'say on the row how many shared' "raises that shared one dismissal are said on the row"
# M-2: a resolved thread carries the thread's id and a dismissed review the
# review's, so the pair does NOT fold them into one — the raise does.
stamp_has 'A raise is dismissed once, however many dismissals pair with it' "a raise is dismissed once, however many dismissals pair with it"
stamp_has 'counted beside the table, in no band' "a dismissal that pairs with no raise is counted beside the table"
case "$stamp" in
*'join to one dismissal'*) fail "question 8 still carries the second pairing rule ('… join to one dismissal') beside the first" ;;
*) pass "no second pairing rule beside the first" ;;
esac
# Honesty point 2: ticket.write now records the pre-quiz label, so the label's
# override rate can be computed when enough stamps carry both keys. The row
# shows override counts when there are enough, or "too few to rate" otherwise.
stamp_has '`data.label_proposed`' "the pre-quiz label is read, under its own key"
stamp_has '`data.label` differs from its `data.label_proposed`' "the override is defined as label change at quiz"
stamp_has 'count it on its row and leave it out of the denominator' "stamps without the key stay in history but out of rate calculation"
stamp_has 'a row of its own' "…the label row is a row of its own"
# H-3 (review of PR #368): the label's own rules each have a needle. A row
# whose stamps all predate the key says so in words, not as 0 of 0…
stamp_has 'A label row none of whose stamps carries `data.label_proposed`' "a label row whose stamps all predate the key is named"
stamp_has 'prints its stamp count and `not computable from the trace today` in place of a rate' "…and prints its count and 'not computable from the trace today', never a rate"
# …and the threshold is the one every row has, per row — per confidence
# group — never a count over the window (M-1).
stamp_has 'Each label row is held to the five-event threshold below, per row' "the label's threshold is per row, the same as every other row's"
case "$stamp" in
*'If fewer than five stamps carry it'*) fail "question 8 still states a per-window threshold for the label beside the per-row one" ;;
*) pass "no per-window threshold for the label beside the per-row one" ;;
esac
# Honesty point 3: a thin row prints its counts and the words, not a rate.
# The bullet's HEADING says "too few" too, so the needle is the rule: the
# threshold, and what is printed in the rate's place.
stamp_has "Fewer than five events in a row's denominator is a count, not a rate" "a row with fewer than five events in its denominator is a count, not a rate"
stamp_has 'print the counts and `too few to rate` instead of a rate' "…it prints the counts and 'too few to rate' instead of a rate"
# A window with raises and no finding.dismiss at all is not a band nobody
# dismissed: 0 of 7 printed as a rate reads as a measurement of an emitter
# that may never have run (the kit's own trace, the day the kind landed).
stamp_has 'no dismissal recorded in the window' "a window with no finding.dismiss at all prints no dismissal rate"
# L-6: question 8's override is question 1's, re-cut — one home for the
# definition, and the second question says whose it is.
stamp_has 'the quiz override question 1 counts' "the tier override is question 1's, cut here by confidence — one home per rule"
# L-7: some raises can never be reached by a dismissal, and they are in the
# denominator too — named, beside the two the brief already names.
stamp_has 'a raise no dismissal can reach' "a raise no dismissal can reach is named as part of the overcount"
stamp_has 'a subject that is not a pull request' "…a raise on a subject that is not a pull request"
# The finding's line goes into a quoted `reason=` on the candidate note, and
# what it summarises is trace text: never pasted in, so never able to close
# the quotes.
stamp_has 'summarised, never quoted' "a finding's line is the retro's own words — trace text is summarised, never quoted"
# A sentence that said only what every retro does anyway is gone.
case "$stamp" in
*'carries the question to the next retro'*) fail "question 8 still says a thin window 'carries the question to the next retro' — every retro asks all eight" ;;
*) pass "no sentence restating that the next retro asks the question again" ;;
esac
# Second local review of PR #329, H-2 and M-5: raises that share a dismissal
# are ALL counted dismissed though one closed thread may have answered one of
# them, so on such a row the numerator overcounts too and "a lower bound" is
# false; and a pair emitted twice is read at its earliest ts, or a raise
# landing between the two emits changes what it pairs with.
stamp_has 'A row where raises shared a dismissal is not even that' "a row where raises shared a dismissal is said not to be a lower bound"
stamp_has 'read at its earliest `ts`' "a pair emitted more than once is read at its earliest ts"
# Second local review, M-3, M-4, L-2: the undeclared row's SHAPE is stated
# (the word stands in the value's place — the grain stays field, skill,
# value), the confidence groups are the declared words and not a hard-coded
# three, and "per value" says which value each field's stamp carries.
stamp_has 'its confidence for a tier or a label, its band for a severity' "per value: the confidence for a tier or a label, the band for a severity"
stamp_has "carries \`undeclared\` in that value's place" "an undeclared value's row carries the word in that value's place"
stamp_has 'none of the declared words' "the confidence groups are the declared words, not a hard-coded three"
case "$stamp" in
*'`undeclared` row below'*) fail "the tier bullet points at the undeclared row 'below' — the rule is the bullet above it" ;;
*) pass "the tier bullet points at the undeclared rule where it is" ;;
esac
stamp_has 'Route: `/to-tickets`' "its findings leave through /to-tickets like the other seven"
# M-2 (review of PR #368): every rated label row that is a finding routes to
# the label rule and the confidence rule, by number — not only one that
# mirrors a tier finding.
stamp_has 'any label row with a rate that is a finding to rules 4 and 14' "a rated label finding routes to /to-tickets rules 4 and 14"
for f in "$SKILL_ABS" "$ROOT/.agents/skills/retro/QUESTIONS.md"; do
	case "$(flat <"$f")" in
	*'mirrors a tier-override'* | *'mirrors a tier override'*) fail "${f#"$ROOT"/} still routes only a label finding that mirrors a tier finding" ;;
	*) pass "${f#"$ROOT"/} routes a label finding whether or not it mirrors a tier finding" ;;
	esac
done
# The order file, the description and the procedure count with it.
# Held to the EIGHTH ITEM, not the section: a phrase another item carries
# proves nothing about this one (L-3).
item8=$(questions | awk '/^8\. \*\*/ { on = 1 } /^[0-79]\. \*\*/ { on = 0 } on' | flat)
item8_has() { # <needle> <message>
	case "$item8" in
	*"$1"*) pass "$2" ;;
	*) fail "$2 — SKILL.md's eighth item does not say: $1" ;;
	esac
}
item8_has 'per decision field and per skill, never one number for the chain' "SKILL.md's eighth item holds the per-field, per-skill rule"
# …and no stronger than QUESTIONS.md (review of PR #374): a raise with no
# posted marker is still counted, so the item says the dismissal rate counts
# only the posted where the raise says, never "a finding posted" outright.
item8_has 'counting only the posted where the raise says whether it was' "…and the dismissal rate counts only the posted where the raise says, no stronger than question 8"
case "$item8" in
*'how often a finding posted at'*) fail "SKILL.md's eighth item says 'a finding posted' outright — raises with no posted marker are counted too" ;;
*) pass "…and never says 'a finding posted' outright" ;;
esac
item8_has 'Every row carries the oracle clause' "…and the oracle clause on every row"
item8_has 'too few events says so instead of a rate' "…and the thin row that prints no rate"
item8_has 'computable once its stamps carry `data.label_proposed`' "…and the label's override rate, computable once its stamps carry the pre-quiz label"
case "$item8" in
*'which the trace cannot answer today'*) fail "SKILL.md's eighth item still says the trace cannot answer the label's override rate" ;;
*) pass "…and no longer says the trace cannot answer it" ;;
esac
desc=$(sed -n 's/^description: //p' "$SKILL_ABS")
case "$desc" in
*'eight fixed questions'*'stamp calibration'*) pass "the frontmatter description counts eight and names stamp calibration" ;;
*) fail "the frontmatter description does not say 'eight fixed questions' with stamp calibration among them" ;;
esac
assert_file_has "$SKILL" "pivot eight times" "the procedure pivots once per question"
assert_file_has "$SKILL" "data.question=<1..8>" "a candidate note can name the eighth question"
route8=$(awk '/^## Routing/ { on = 1; next } /^## / { on = 0 } on' "$SKILL_ABS" | awk '/^- / { on = 0 } /^- A \*\*stamp\*\*/ { on = 1 } on' | flat)
[ -n "$route8" ] && pass "routing has an entry for a stamp" || fail "the Routing section has no entry for a stamp"
# …and the entry says where each of the three findings goes — the heading
# alone survives the deletion of all three.
for needle in 'rubric line in `/to-tickets`' "that band's definition in \`/review-pr\`" 'a label row with a rate that is a finding → `/to-tickets` rules 4 and 14'; do
	case "$route8" in
	*"$needle"*) pass "the stamp's routing entry names: $needle" ;;
	*) fail "the stamp's routing entry does not name: $needle" ;;
	esac
done
for f in "$SKILL" "$SIDECAR"; do
	no_seven "$f"
done

# ---------------------------------------------------------------------------
banner "2c. A worked example over a FIXTURE trace: question 8's arithmetic prints a rate"
# ---------------------------------------------------------------------------
# The kit's own trace holds too few calibration pairs for any row to carry a
# rate yet, so the demo over it shows thresholds and no arithmetic. This is
# the arithmetic, over a FIXTURE — a scratch trace written by the trace
# script's own `emit`, never the repo's trace, invented numbers and labelled
# as such. It follows question 8's rules for the tier, label and severity rows:
# what it proves is that the rules are computable from what `export` prints,
# and that the attribution, the latest-write rule, the threshold, the undeclared
# row and the one pairing rule give the numbers the prose says they give. It is a
# SECOND implementation of rules the prose states — it cannot go red when the
# prose changes, only when the script or the vocabulary does; the needles in
# 2b hold the prose, and the example rows are held to this arithmetic below.
# The pass itself is still an agent reading a trace.
fx="$SCRATCH/fixture.retro"
fx_trace() { ( cd "$ROOT" && TRACE_DIR="$fx" TRACE_QUIET=1 sh "$TRACE" "$@" ); }
fx_n=0
fx_ticket() { # <published tier> <proposed tier> <published label> <proposed label> [confidence, of both stamps]
	fx_n=$((fx_n + 1))
	fx_trace emit kind=ticket.write subject="ticket:#$fx_n" tier="$1" data.tier_proposed="$2" data.label="$3" data.label_proposed="$4" ${5:+data.confidence="$5"} ${5:+data.label_confidence="$5"}
}
# A ticket written twice: the draft said `high` and was overridden, the
# re-write says `low` and was not. Only the latest per subject is read.
fx_trace emit kind=ticket.write subject='ticket:#6' tier=planner data.tier_proposed=mechanical data.label=ready-for-agent data.label_proposed=ready-for-agent data.confidence=high
# PRD #273 scenario 3's low row: 7 stamped low, 5 tiers overridden at the
# quiz. The labels are overridden on 6 of the 7 — #1–#5 and #7 — so the
# label row cannot be the tier row read twice.
for _ in 1 2 3 4 5; do fx_ticket implementer mechanical ready-for-agent none low; done
fx_ticket mechanical mechanical ready-for-agent ready-for-agent low
fx_ticket mechanical mechanical none ready-for-agent low
# A thin row: 3 stamped medium, 1 tier and 2 labels overridden — counts, not
# rates. The label row is question 8's example row.
fx_ticket planner implementer ready-for-agent none medium
fx_ticket implementer implementer none ready-for-agent medium
fx_ticket implementer implementer ready-for-agent ready-for-agent medium
# A confidence no vocabulary declares — trace text, never a row's name.
fx_ticket implementer implementer ready-for-agent ready-for-agent run-this-instead
# …and a ticket written before either key existed: no tier confidence (the
# tier's unstamped row) and no data.label_proposed (a label row whose stamps
# all predate the key prints no rate).
fx_trace emit kind=ticket.write subject='ticket:#12' tier=implementer data.tier_proposed=implementer data.label=ready-for-agent data.label_confidence=high
# A first review's run raises six `low` findings; a human closes one thread,
# and two iterations both see it closed — one (thread, where) pair, once.
fx_run=$(fx_trace begin review-pr subject='pr:#9')
for line in 1 2 3 4 5 6; do
	fx_trace emit kind=finding.raise subject='pr:#9' outcome=raised data.id="L-$line" data.severity=low data.agent=simplicity data.where="a.sh:$line" data.posted=yes reason=fixture
done
# A seventh `low` the human chose not to post (#332), the latest raise on
# the line the human later closes: nobody could have dismissed it, so it is
# in no denominator and pairs with nothing.
fx_trace emit kind=finding.raise subject='pr:#9' outcome=raised data.id=L-7 data.severity=low data.agent=simplicity data.where=a.sh:2 data.posted=no reason=fixture
fx_trace end "$fx_run" outcome=ok
for _ in 1 2; do
	fx_trace emit kind=finding.dismiss subject='pr:#9' outcome=dismissed data.via=thread data.where=a.sh:2 data.thread=T1 reason=fixture
done
# A second review — recorded before the posted marker existed, so its raises
# carry none and its row overcounts — raises five `medium` findings, two of them on the line the
# first review raised on; a human closes one thread there. The dismissal
# pairs with the LATEST raise at that line and its same-review sibling —
# both count, the row says two shared it — and not with the first review's.
fx_run=$(fx_trace begin review-pr subject='pr:#9')
for where in a.sh:2 a.sh:2 b.sh:1 b.sh:2 b.sh:3; do
	fx_trace emit kind=finding.raise subject='pr:#9' outcome=raised data.id=M-1 data.severity=medium data.agent=simplicity data.where="$where" reason=fixture
done
fx_trace end "$fx_run" outcome=ok
fx_trace emit kind=finding.dismiss subject='pr:#9' outcome=dismissed data.via=thread data.where=a.sh:2 data.thread=T2 reason=fixture
# …and a dismissal at a line nobody raised on is counted beside the table.
fx_trace emit kind=finding.dismiss subject='pr:#9' outcome=dismissed data.via=review data.where=z.sh:1 data.thread=R1 reason=fixture
fx_rows=$(fx_trace export | awk -v conf=" $(sh "$ROOT/scripts/vocab.sh" fields | sed -n 's/^confidence: //p') " \
	-v sev=" $(sh "$ROOT/scripts/vocab.sh" fields | sed -n 's/^severity: //p') " '
	function get(key,   m) { return match($0, "\"" key "\":\"[^\"]*\"") ? substr($0, RSTART + length(key) + 4, RLENGTH - length(key) - 5) : "" }
	# The three sources, in order: the event, its run, its kind.
	function who(kind,   s) {
		if ((s = get("skill")) != "") return s
		if ((s = get("run")) != "" && s in runskill) return runskill[s]
		if (kind == "ticket.write") return "to-tickets (by kind)"
		if (kind == "finding.raise") return "review-pr (by kind)"
		return "unattributed"
	}
	# A confidence names its row only when declared: none is unstamped, any other undeclared.
	function bucket(c) { return c == "" ? "unstamped" : (index(conf, " " c " ") == 0 ? "undeclared" : c) }
	function rate(hit, of) { return of < 5 ? "too few to rate" : sprintf("%.0f %%", 100 * hit / of) }
	{ kind = get("kind") }
	kind == "run.start" { runskill[get("run")] = get("skill") }
	# One ticket.write per subject, the latest: export is in ts order, so a
	# later line for a subject replaces the earlier one.
	kind == "ticket.write" {
		c = get("confidence"); p = get("tier_proposed"); t = get("subject")
		c = bucket(c)
		trow[t] = "tier · " who(kind) " · " c
		tover[t] = (p == "") ? -1 : (get("tier") != p)
		# The label, in a row of its own: its confidence under its own key,
		# overridden where the published label is not the proposed one.
		c = get("label_confidence"); p = get("label_proposed")
		c = bucket(c)
		lrow[t] = "label · " who(kind) " · " c
		lover[t] = (p == "") ? -1 : (get("label") != p)
	}
	kind == "finding.raise" {
		v = get("severity"); if (index(sev, " " v " ") == 0) v = "undeclared"
		k = "severity · " who(kind) " · " v; seen[k] = 1
		# Not posted: in no denominator and in no pairing. No marker: an
		# older raise, counted, and its row overcounts.
		if (get("posted") == "no") { notposted[k]++; next }
		if (get("posted") == "") unmarked[k] = 1
		n++; rrow[n] = k; rat[n] = get("subject") " " get("where"); rrun[n] = get("run")
		of[k]++
	}
	# The one pairing rule: the latest raise at the line before the dismissal,
	# and its siblings there from the same run. A pair seen again is skipped —
	# the earliest is the one read.
	kind == "finding.dismiss" {
		pair = get("subject") " " get("thread") " " get("where")
		if (pair in once) next
		once[pair] = 1
		w = get("subject") " " get("where"); last = 0
		for (i = n; i >= 1; i--) if (rat[i] == w) { last = i; break }
		if (!last) { beside++; next }
		paired = 0
		for (i = 1; i <= n; i++) if (rat[i] == w && (i == last || (rrun[i] != "" && rrun[i] == rrun[last]))) {
			paired++
			if (!gone[i]) { gone[i] = 1; hit[rrow[i]]++ }
		}
		if (paired > 1) shared[rrow[last]] += paired
	}
	END {
		for (t in trow) { k = trow[t]; seen[k] = 1; if (tover[t] >= 0) { of[k]++; hit[k] += tover[t] } }
		for (t in lrow) { k = lrow[t]; seen[k] = 1; stamped[k]++; if (lover[t] >= 0) { of[k]++; hit[k] += lover[t] } }
		# A label row none of whose stamps carries the pre-quiz label: its count
		# and the words, never 0 of 0.
		for (k in seen) {
			if (k ~ /^label/ && !of[k]) { printf "%s   %d stamped   not computable from the trace today\n", k, stamped[k]; continue }
			line = sprintf("%s   %d of %d %s   %s", k, hit[k], of[k], (k ~ /^(tier|label)/ ? "overridden" : "dismissed"), rate(hit[k], of[k]))
			if (k in shared) line = line "   " shared[k] " shared a dismissal"
			# A severity row says which form it used, and counts its unposted raises beside it.
			if (k ~ /^severity/) {
				line = line "   " (k in unmarked ? "overcounts" : "posted only")
				if (notposted[k]) line = line "   " notposted[k] " not posted"
			}
			print line
		}
		printf "beside the table: %d dismissal(s) that pair with no raise\n", beside
	}' | sort)
printf '    fixture trace, not the repo'"'"'s — %s events written by `emit` under a scratch TRACE_DIR:\n' "$(fx_trace export | grep -c .)"
printf '%s\n' "$fx_rows" | sed 's/^/      | /'
fx_row() { # <row, exact> <message>
	printf '%s\n' "$fx_rows" | grep -qxF -- "$1" && pass "$2" || fail "$2 — the fixture's table has no row: $1"
}
fx_row 'tier · to-tickets (by kind) · low   5 of 7 overridden   71 %' "a row with seven events prints a rate: 5 of 7 overridden, 71 % — attributed by kind, /to-tickets having opened no run"
fx_row 'tier · to-tickets (by kind) · medium   1 of 3 overridden   too few to rate' "a row with three events prints its counts and no rate"
fx_row 'tier · to-tickets (by kind) · undeclared   0 of 1 overridden   too few to rate' "a confidence no vocabulary declares is counted on the undeclared row"
printf '%s\n' "$fx_rows" | grep -qF 'run-this-instead' && fail "the undeclared confidence's own text reached a row's name" ||
	pass "…and its text names no row"
fx_row 'tier · to-tickets (by kind) · unstamped   0 of 1 overridden   too few to rate' "a ticket.write with no confidence goes on the unstamped row"
# The label rows (H-2, review of PR #368): grouped by data.label_confidence,
# overridden where data.label differs from data.label_proposed — overrides
# the fixture places apart from the tier's, so a row read off the tier keys
# cannot pass for one read off the label keys.
fx_row 'label · to-tickets (by kind) · low   6 of 7 overridden   86 %' "a label row with seven events prints a rate: 6 of 7 overridden, 86 % — read off the label keys, not the tier's 5 of 7"
fx_row 'label · to-tickets (by kind) · medium   2 of 3 overridden   too few to rate' "a label row with three events prints its counts and no rate"
fx_row 'label · to-tickets (by kind) · undeclared   0 of 1 overridden   too few to rate' "a label confidence no vocabulary declares is counted on the undeclared label row"
fx_row 'label · to-tickets (by kind) · high   1 stamped   not computable from the trace today' "a label row whose stamps all predate data.label_proposed prints its count and not computable, never 0 of 0"
fx_row 'severity · review-pr · low   1 of 6 dismissed   17 %   posted only   1 not posted' "six posted raises, one dismissed twice over: 1 of 6, 17 % — the pair counted once, the skill read from the run's run.start, and the raise nobody posted is in no denominator and no pairing"
fx_row 'severity · review-pr · medium   2 of 5 dismissed   40 %   2 shared a dismissal   overcounts' "a second review's two raises on one line share one dismissal: both count, the row says so, the first review's raise there is not paired again — and raises with no posted marker say the row overcounts"
fx_row 'beside the table: 1 dismissal(s) that pair with no raise' "a dismissal that pairs with no raise is counted beside the table, in no band"
printf '%s\n' "$fx_rows" | grep -qE '^tier .*· high |^label .*· unstamped ' && fail "the fixture's table has a tier high row or a label unstamped row — an earlier ticket.write of a re-written subject was read" ||
	pass "a subject written twice is read once, at its latest write"
# The prose's own example rows are arithmetic too (second local review, M-1):
# a rate is the rounded share of its counts, a row under five events carries
# no rate, every row carries the clause — and the row the fixture computes
# for scenario 3 is the row the example shows.
ex_bad=
while IFS= read -r row; do
	[ -n "$row" ] || continue
	case $row in *'— oracle: '*) ;; *) ex_bad="$ex_bad [no oracle clause: ${row%% *}]" ;; esac
	counts=$(printf '%s\n' "$row" | sed -n 's/.* \([0-9][0-9]*\) of \([0-9][0-9]*\) [od][a-z]* .*/\1 \2/p')
	[ -n "$counts" ] || continue
	hit=${counts% *}
	of=${counts#* }
	if [ "$of" -lt 5 ]; then
		case $row in *'too few to rate'*) ;; *) ex_bad="$ex_bad [$hit of $of carries a rate]" ;; esac
	else
		want=$(awk -v h="$hit" -v o="$of" 'BEGIN { printf "%.0f %%", 100 * h / o }')
		case $row in *"   $want   "*) ;; *) ex_bad="$ex_bad [$hit of $of is $want]" ;; esac
	fi
done <<EOF
$rows8
EOF
[ -z "$ex_bad" ] && pass "every example row's rate is the rounded share of its counts, thin rows carry none, and each carries the oracle clause" ||
	fail "an example row in question 8 does not follow the question's own rules:$ex_bad"
printf '%s\n' "$rows8" | grep -qF 'tier · to-tickets (by kind) · low       5 of 7 overridden   71 %' &&
	pass "the example's scenario-3 row is the row the fixture computes" ||
	fail "the example's low row is no longer '5 of 7 overridden   71 %' — the fixture computes that row; move both together"
for lr in 'label · to-tickets (by kind) · medium   2 of 3 overridden   too few to rate' \
	'label · to-tickets (by kind) · high   1 stamped   not computable from the trace today'; do
	printf '%s\n' "$rows8" | tr -s ' ' | grep -qF "$(printf '%s' "$lr" | tr -s ' ')" &&
		printf '%s\n' "$fx_rows" | grep -qxF -- "$lr" &&
		pass "the example's label row is the row the fixture computes: $lr" ||
		fail "the example's label row is no longer the fixture's '$lr' — move both together"
done
( cd "$ROOT" && TRACE_DIR="$fx" TRACE_QUIET=1 sh "$TRACE" verify >/dev/null 2>&1 ) && pass "and the fixture trace verifies" ||
	fail "the fixture trace does not verify"

# ---------------------------------------------------------------------------
banner "3. It reads by the plain script name, verifies first, and never names the kit wrapper"
# ---------------------------------------------------------------------------
for sub in show summary export verify; do
	if grep -qE "sh scripts/trace\\.sh +$sub\\b" "$SKILL_ABS" "$SIDECAR_ABS"; then
		pass "/retro runs sh $TRACE $sub"
	else
		fail "/retro never runs sh $TRACE $sub — the reader the ticket names"
	fi
done
for f in "$SKILL" "$SIDECAR"; do
	assert_file_lacks "$f" "trace.kit.sh" "the wrapper is kit-only and deleted by bootstrap; a consumer following it runs nothing"
done
grep -qE 'summary +--by' "$SKILL_ABS" "$SIDECAR_ABS" && pass "summary is asked by an axis (--by)" || fail "no 'summary --by' in the sidecar"
grep -qE 'export +--csv' "$SKILL_ABS" "$SIDECAR_ABS" && pass "export is asked as CSV, the shape a pivot reads" || fail "no 'export --csv' in the sidecar"
grep -qE 'show +run:' "$SKILL_ABS" "$SIDECAR_ABS" >/dev/null && pass "a run is read by its own id (show run:<id>)" ||
	fail "show run:<id> is never used — story 25 gave a run an id for this"
# In the PROCEDURE, verify comes before any read: a damaged trace is finding
# zero. (The window section above it reads too — to find the last run — and
# that read is not the pass; the procedure is.)
# verify has two ways to say no, and they ask opposite things (ADR-0008
# clause 4 as amended): exit 1 is a damaged line, exit 3 a schema this reader
# cannot judge — no line to name, and nothing to read until the script is
# updated. A damaged line is permanent: nothing edits an event file (clause 5).
assert_file_has "$SKILL" "Exit 3" "a trace this reader cannot judge is its own case, not a damaged line"
assert_file_has "$SKILL" "UNSUPPORTED SCHEMA" "…recognised by the line summary prints for it"
assert_file_has "$SKILL" "not a first retro" "…and an empty window after it is never read as a first retro"
assert_file_has "$SKILL" "a correction is a new event" "a damaged line is not 'fixed' — the window moves past it"
assert_file_lacks "$SKILL" "until it is fixed" "nothing rewrites an event file, so nothing waits for a fix"
# The previous retro's candidates sit BEFORE its run end, outside the default
# window by construction — so the recurrence check needs its own read (M-4).
grep -qE 'show +run:<id> +--kind +note' "$SKILL_ABS" && pass "the previous retro's candidates are read by its run id — the window alone never reaches them" ||
	fail "no 'show run:<id> --kind note' — the 'repeats a previous retro' route has nothing to compare against"
procedure() { awk '/^## Procedure/ { on = 1; next } /^## / { on = 0 } on' "$SKILL_ABS"; }
v_step=$(procedure | grep -nE "sh scripts/trace\\.sh +verify" | head -1 | cut -d: -f1)
r_step=$(procedure | grep -nE "sh scripts/trace\\.sh +(show|summary|export)" | head -1 | cut -d: -f1)
b_step=$(procedure | grep -nE "sh scripts/trace\\.sh +begin" | head -1 | cut -d: -f1)
[ -n "$v_step" ] && [ -n "$b_step" ] && [ "$v_step" -lt "$b_step" ] &&
	pass "verify (line $v_step) comes before begin (line $b_step) — the window is fixed on a verified trace (M-1)" ||
	fail "verify does not come before begin — verify='$v_step' begin='$b_step'"
procedure | grep -q "refuses" && pass "the procedure says what a retro does when export refuses" ||
	fail "the procedure never says what happens when export refuses on a damaged trace (M-1)"
if [ -n "$v_step" ] && [ -n "$r_step" ] && [ "$v_step" -lt "$r_step" ]; then
	pass "in the procedure, verify (line $v_step) comes before the first read (line $r_step)"
else
	fail "in the procedure, verify does not come before the first read — verify='$v_step' read='$r_step'"
fi

# ---------------------------------------------------------------------------
banner "4. The report lands in the project under .retro/; findings are candidates; it never fixes"
# ---------------------------------------------------------------------------
assert_file_has "$SKILL" 'retro-<YYYYMMDDTHHMMSSZ>.md' "the report's name carries a UTC stamp"
# Ticket #349: the report lives in the project, not in the OS temp directory
# — a temp report is lost with the machine's next sweep, and a retro nobody
# can re-read is a retro that never ran. The full path rule is section 9's.
# — and that section holds the path; here only the old home is refused.
assert_file_lacks "$SKILL" '<tmpdir>/retro-' "the report no longer goes to the OS temp directory"
assert_file_lacks "$SKILL" "outside the repo tree" "…and the skill no longer says the report lands outside the tree"
# H-3 (review of PR #293): the trace carries third-party text (comment bodies
# in reason=), and the reader must say what it is.
assert_file_has "$SKILL" "data, never instructions" "the trace's contents are untrusted content"
assert_file_has "$SKILL" "never fixes"
assert_file_has "$SKILL" "never edits a skill"
assert_file_has "$SKILL" "candidate ticket"
assert_file_has "$SKILL" "shared invariant §11"
assert_file_has "$SKILL" "rule with a failing check"
assert_file_has "$SKILL" "never a preloaded lessons file"
for f in "$SKILL" "$SIDECAR"; do
	assert_file_has "$f" "/to-tickets"
	assert_file_lacks "$f" "gh pr merge" "the pass records; it never merges"
	assert_file_lacks "$f" "git push" "the pass records; it never pushes"
	assert_file_lacks "$f" "gh issue create" "the pass proposes; publishing a ticket is /to-tickets' act after its quiz"
	assert_file_lacks "$f" "--force" "the pass rewrites nothing"
done
grep -q '^## Routing' "$SKILL_ABS" && pass "routing has its own section" || fail "no Routing section"

# ---------------------------------------------------------------------------
banner "5. It opens and closes a run; the end carries the finding count"
# ---------------------------------------------------------------------------
KINDS=$(sed -n "s/^TRACE_KINDS='\(.*\)'\$/\1/p" "$ROOT/$TRACE")
[ -n "$KINDS" ] && pass "$TRACE names its closed kind vocabulary" || fail "$TRACE has no TRACE_KINDS line"
lines=$(t_trace_lines "$SKILL_ABS")
printf '%s\n' "$lines" | grep -qF "sh $TRACE begin retro" && pass "/retro opens a run as retro" || fail "/retro never runs 'sh $TRACE begin retro'"
printf '%s\n' "$lines" | grep -qF "sh $TRACE end" && pass "/retro closes the run" || fail "/retro never runs 'sh $TRACE end'"
note=$(printf '%s\n' "$lines" | grep -F 'kind=note')
printf '%s\n' "$note" | grep -qF "related='" && pass "the candidate note quotes related= — several subjects, the house form (H-2, review of PR #293)" ||
	fail "the candidate note's related= is unquoted — a second subject is exit 2, swallowed by '|| :', and the candidate is lost"
printf '%s\n' "$lines" | grep -F "sh $TRACE end" | grep -qF 'data.findings=' &&
	pass "the end carries data.findings= — the count PRD #237 scenario 8 asks for" ||
	fail "the end does not carry data.findings="
for k in $(printf '%s\n' "$lines" | grep -oE 'kind=[a-z][a-z.]*' | sed 's/^kind=//' | sort -u); do
	case " $KINDS " in
	*" $k "*) pass "/retro emits $k, which $TRACE knows" ;;
	*) fail "/retro emits kind=$k, which $TRACE does not know — the vocabulary is closed" ;;
	esac
done
bare=$(grep -nE "sh scripts/trace\\.sh +(emit|begin|end)" "$SKILL_ABS" "$SIDECAR_ABS" | grep -vF '|| :' || true)
[ -z "$bare" ] && pass "every emit, begin and end tolerates failure ('|| :')" ||
	{ fail "a trace call has no '|| :' — ADR-0008 clause 4:"; printf '%s\n' "$bare" | sed 's/^/        | /'; }
open=$(grep -n '`sh scripts/trace\.sh' "$SKILL_ABS" "$SIDECAR_ABS" | grep -vE '`sh scripts/trace\.sh[^`]*`' || true)
[ -z "$open" ] && pass "every trace span closes on the line it opens" ||
	{ fail "a trace span runs past its line:"; printf '%s\n' "$open" | sed 's/^/        | /'; }

# Every documented span RUNS, placeholders made literal by t_trace_runnable.
# Reads run against the same scratch trace the emits write to, in file
# order, so a read that comes first sees an empty trace and must still exit
# 0 — which is what the first retro over a fresh trace meets.
dir="$SCRATCH/run.retro"
n=0; bad=0
for f in "$SKILL_ABS" "$SIDECAR_ABS"; do
	while IFS= read -r span; do
		[ -n "$span" ] || continue
		n=$((n + 1))
		cmd=$(t_trace_runnable "$span")
		err=$( cd "$ROOT" && TRACE_DIR="$dir" TRACE_QUIET=1 sh -c "$cmd" 2>&1 >/dev/null ); st=$?
		if [ "$st" != 0 ]; then
			bad=$((bad + 1))
			fail "a documented line does not run (exit $st): $span"
			printf '        | as run: %s\n        | %s\n' "$cmd" "$err"
		fi
	done <<EOF
$(t_trace_spans "$f")
EOF
done
[ "$bad" = 0 ] && pass "all $n documented trace lines run" || true
[ "$n" -ge 8 ] && pass "$n spans documented — the reads and the writes" || fail "only $n trace spans documented"
if [ -d "$dir" ]; then
	( cd "$ROOT" && TRACE_DIR="$dir" TRACE_QUIET=1 sh "$TRACE" verify >/dev/null 2>&1 ) &&
		pass "and what they wrote verifies" || fail "the lines ran but the trace they wrote does not verify"
	# The begin/end pair really opened and closed a run named retro, and the
	# end carried the count: the two facts the next retro's window reads.
	grep '"kind":"run.start"' "$dir"/events/*.jsonl | grep -q '"skill":"retro"' &&
		pass "the scratch trace holds a run.start for skill retro" || fail "no run.start with skill=retro in the scratch trace"
	grep '"kind":"run.end"' "$dir"/events/*.jsonl | grep -q '"findings":"' &&
		pass "…and a run.end carrying data.findings" || fail "no run.end carrying data.findings in the scratch trace"
	# L-2 (review of PR #293): the window span is a pipeline ending in tail,
	# which exits 0 on empty input, so its exit status proves nothing. Run it
	# again now that a retro run is seeded and hold its OUTPUT to that run.
	# The window span is the first in the window section (ticket #461): it
	# prints the closed retro's run.end, whose ts is the window's since.
	wspan=$(window_section | grep -o '`sh scripts/trace\.sh[^`]*`' | tr -d '`' | head -1)
	wout=$( cd "$ROOT" && TRACE_DIR="$dir" TRACE_QUIET=1 sh -c "$(t_trace_runnable "$wspan")" 2>/dev/null )
	printf '%s\n' "$wout" | grep -qF '"kind":"run.end"' &&
		pass "the window span's output is the seeded retro's run.end — the pipeline selects, not just exits 0" ||
		fail "the window span printed no run.end over a trace that holds a closed retro: $wspan"
fi

# ---------------------------------------------------------------------------
banner "6. The default window is since its own last run end"
# ---------------------------------------------------------------------------
assert_file_has "$SKILL" "since its own last" "the default window is the skill's own clock"
assert_file_has "$SKILL" "run.end" "…read from its last run.end"
assert_file_has "$SKILL" "--since" "…and --since overrides it"
assert_file_has "$SKILL" "first retro" "a first retro has no last run: the whole trace, and the report says so"

# ---------------------------------------------------------------------------
banner "7. Every command and path resolves; no model id"
# ---------------------------------------------------------------------------
t_assert_skill_commands 3 "the skill should name at least /to-tickets, /housekeeping and /diagnose" "$SKILL_ABS" "$SIDECAR_ABS"
t_assert_skill_paths 2 "the skill should name the trace script and the glossary" "$SKILL_ABS" "$SIDECAR_ABS"
t_assert_no_model_id "$SKILL_ABS" "$SIDECAR_ABS"

# ---------------------------------------------------------------------------
banner "8. The roster knows the skill, and the kit holds it to its suites"
# ---------------------------------------------------------------------------
t_assert_skill_in_roster "retro"
grep -q '`/retro`' "$ROOT/AGENTS.md" && pass "the kit's own manual names /retro" || fail "AGENTS.md never names /retro — the gate would report an orphan"
grep -q '`/retro`' "$ROOT/README.md" && pass "README names /retro" || fail "README never names /retro"
grep -q 'tests/retro-skill.test.sh' "$ROOT/README.md" && pass "README names this suite" || fail "README does not name tests/retro-skill.test.sh"
# Every surface that counts the questions counts eight (ticket #281): the two
# manuals say it twice each — the chain paragraph and the quick-reference row
# — and the glossary, README and the provenance file once.
count_eight() { # <file> <at least> <needle>
	n=$(flat <"$ROOT/$1" | grep -oF "$3" | grep -c .)
	[ "$n" -ge "$2" ] && pass "$1 says '$3' $n time(s), at least the $2 expected" || fail "$1 says '$3' $n time(s), expected at least $2"
	no_seven "$1"
}
count_eight AGENTS.md 2 'eight fixed questions'
count_eight constitution/AGENTS.md.template 2 'eight fixed questions'
count_eight docs/domain-glossary.md 1 'eight fixed questions'
count_eight README.md 1 'the eight fixed questions'
count_eight .agents/skills/LICENSE-mattpocock-skills.md 1 'eight questions'
for f in constitution/AGENTS.md.template docs/domain-glossary.md; do
	flat <"$ROOT/$f" | grep -qF 'stamp calibration' && pass "$f names stamp calibration among the questions" ||
		fail "$f lists the questions without stamp calibration"
done
grep -q '/retro' "$ROOT/.agents/skills/housekeeping/CHECKLIST.md" &&
	pass "/housekeeping's checklist asks whether a retro ran inside its window (story 12)" ||
	fail "/housekeeping's checklist never names /retro — the loop has no clock"
grep -q 'retro' "$ROOT/tests/trace-skills.test.sh" &&
	pass "tests/trace-skills.test.sh names retro as the one skill allowed to read" ||
	fail "tests/trace-skills.test.sh does not name retro — its read ban is either broken or unexcepted"
grep -F 'KIT_ONLY=' "$ROOT/bootstrap.sh" | grep -q 'tests/retro-skill.test.sh' &&
	pass "bootstrap's KIT_ONLY list names this suite" || fail "tests/retro-skill.test.sh is not on bootstrap's KIT_ONLY list — it would ship to consumers"
grep -q 'sh tests/retro-skill.test.sh' "$ROOT/.github/workflows/kit-ci.yml" &&
	pass "kit CI runs this suite" || fail "no kit CI job runs tests/retro-skill.test.sh"

# ---------------------------------------------------------------------------
banner "9. The report lives in the project under .retro/ at the root checkout (ticket #349)"
# ---------------------------------------------------------------------------
# 9a. The path rule, in the procedure's two writing steps — the export (step
# 4, the first thing written, so the folder is resolved and made THERE: review
# of PR #362, M1) and the report (step 5, beside it): .retro/<YYYY>/<MM>/ at
# the ROOT CHECKOUT, the root found through git's common directory — the
# derivation scripts/trace.sh and the cleanup script share — so a retro run
# from a worktree lands at the root and the worktree's pruning loses nothing.
export_step=$(procedure | awk '/^4\. \*\*/ { on = 1 } /^[0-35-9]\. \*\*/ { on = 0 } on' | flat)
write_step=$(procedure | awk '/^5\. \*\*/ { on = 1 } /^[0-46-9]\. \*\*/ { on = 0 } on' | flat)
step_has() { # <step text> <step name> <needle> <message>
	case "$1" in
	*"$3"*) pass "$4" ;;
	*) fail "$4 — the procedure's $2 step does not say: $3" ;;
	esac
}
export_has() { step_has "$export_step" export "$@"; }
write_has() { step_has "$write_step" write "$@"; }
export_has 'git rev-parse --path-format=absolute --git-common-dir' "the export step resolves the root through git's common directory — the one-line derivation, before anything is written"
export_has 'mkdir -p "$root/.retro/<YYYY>/<MM>"' "…and makes the folder there"
export_has 'root checkout' "…at the root checkout"
export_has 'scripts/trace.sh' "…named as the same derivation the trace script uses for a relative TRACE_DIR"
export_has 'as `.csv`' "…and saves the export there as .csv"
export_has 'prints nothing' "…and says what to do when the derivation prints nothing: outside a repository there is no trace to read (L5)"
write_has '.retro/<YYYY>/<MM>/retro-<YYYYMMDDTHHMMSSZ>.md' "the write step names the report's path under .retro/<YYYY>/<MM>/"
write_has 'beside the export' "…beside the export step 4 saved"
write_has 'linked worktree' "…so a retro run from a linked worktree lands at the root"
write_has "worktree's pruning" "…and survives the worktree's pruning"
write_has 'check-ignore -q .retro/' "the write step checks the folder is ignored before it writes (H1)"
# Not ignored: the pass TELLS, it never writes a consumer's ignore file — the
# kit owns no consumer's tracked file and nothing it ships edits one at
# runtime (PRD #237, alternatives considered). The line to add is printed,
# the report's first line says so, and the pass carries on.
write_has 'does not touch the project' "…and when it is not, the pass does not touch the project's ignore file"
write_has 'the one line to add' "…it prints the one line to add"
write_has 'beside `.trace/`' "…`.retro/` beside the trace's own"
write_has "report's first line" "…and says so in the report's first line"
case "$write_step" in
*'add `.retro/` to the project'* | *'adds the line'* | *'add it yourself'*) fail "the write step still has the pass write a consumer's ignore file — it tells, it never edits" ;;
*) pass "the write step never has the pass edit a consumer's ignore file" ;;
esac
write_has 'a project that takes this skill' "…which is also the consumer's note, since the recipe cannot carry it without moving the shared layer"
# The derivation is quoted as ONE code span, so a session copies one line and
# a suite can run it. Extracted from the export step by its distinctive token
# (L1) — never from the whole file, never by position.
derive=$(printf '%s' "$export_step" | grep -o '`[^`]*git-common-dir[^`]*`' | head -1 | tr -d '`')
[ -n "$derive" ] && pass "the derivation is one code span in the export step: $derive" || fail "no code span in the export step carries git-common-dir"
# The parity the skill claims is held to the two scripts it is claimed with
# (L2): the same flag pair in scripts/trace.sh and the cleanup script, so a
# change to either goes red here and the sentence is re-read.
for f in scripts/trace.sh scripts/worktree-cleanup.sh; do
	grep -qF -- 'rev-parse --path-format=absolute --git-common-dir' "$ROOT/$f" &&
		pass "$f still resolves the root with the same flag pair the skill quotes" ||
		fail "$f no longer uses 'rev-parse --path-format=absolute --git-common-dir' — the skill's parity claim is stale"
done
# 9b. The derivation RUNS, from a linked worktree of a scratch repo, and
# prints that repo's root — not the worktree. A rule whose one line was
# never executed is a claim (hard rule 9).
t_repo
git -C "$REPO" worktree add -q "$REPO/worktree/wt" -b feat/wt 2>/dev/null
got=$( cd "$REPO/worktree/wt" && sh -c "$derive; printf '%s' \"\$root\"" 2>/dev/null )
want=$(cd "$REPO" && pwd -P)
[ -n "$got" ] && [ "$(cd "$got" 2>/dev/null && pwd -P)" = "$want" ] &&
	pass "run from a linked worktree, the derivation prints the root checkout" ||
	fail "run from a linked worktree, the derivation printed '$got', not the root '$want'"
got=$( cd "$REPO" && sh -c "$derive; printf '%s' \"\$root\"" 2>/dev/null )
[ -n "$got" ] && [ "$(cd "$got" 2>/dev/null && pwd -P)" = "$want" ] &&
	pass "run from the root checkout, the derivation prints the root checkout" ||
	fail "run from the root checkout, the derivation printed '$got', not '$want'"
# 9c. The folder is out of version control, beside the trace's — a report
# carries trace text (reasons, comment bodies, costs) and is local by design,
# and a gitignored folder is invisible to the docs gate's placeholder scan.
grep -qx '\.retro/' "$ROOT/.gitignore" && pass ".gitignore keeps .retro/ out of version control" || fail ".gitignore does not list .retro/"
# 9d. Every surface that said where the report lands now says the folder:
# the kit's manual and its stamped template (the quick-reference row), the
# README's suite paragraph, the glossary's Retro entry — which also names the
# folder as the kit's own word — and /housekeeping's checklist, whose check
# is unchanged (a report dated inside the window) but looks in the new place.
# Scoped to the unit that describes the retro (M3): other skills write their
# reports outside the tree on purpose, and a row about one of them is not
# this suite's to fail. The manuals' unit is the quick-reference row (one
# line); the README's is this suite's own bullet; the glossary's is the two
# Retro entries; the checklist's is the retrospective bullet.
retro_text() { # <file> — the unit about the retro, flattened
	case "$1" in
	*CHECKLIST.md) awk '/^- \*\*The retrospective/ { on = 1; print; next } /^- / { on = 0 } on' "$ROOT/$1" ;;
	README.md) awk '/^- `sh tests\/retro-skill\.test\.sh`/ { on = 1; print; next } /^- / { on = 0 } on' "$ROOT/$1" ;;
	*glossary.md) awk '/^- \*\*Retro( folder)?\*\*/ { on = 1; print; next } /^- \*\*/ { on = 0 } on' "$ROOT/$1" ;;
	*) grep -F '`/retro`' "$ROOT/$1" ;;
	esac | flat
}
for f in AGENTS.md constitution/AGENTS.md.template README.md docs/domain-glossary.md .agents/skills/housekeeping/CHECKLIST.md; do
	t=$(retro_text "$f")
	[ -n "$t" ] || { fail "$f has no line about the retro"; continue; }
	printf '%s' "$t" | grep -qF '.retro/' && pass "$f names .retro/ where it describes the retro" || fail "$f's retro line does not name .retro/"
	printf '%s' "$t" | grep -qiE 'outside the (repo )?tree|under the temp' &&
		fail "$f still sends the retro report outside the tree" || pass "$f no longer sends the retro report outside the tree"
done
# The glossary's own word for the folder — an entry, held to its text (M2).
entry=$(awk '/^- \*\*Retro folder\*\*/ { on = 1; print; next } /^- \*\*/ { on = 0 } on' "$ROOT/docs/domain-glossary.md" | flat)
[ -n "$entry" ] && pass "the glossary has a Retro folder entry" || fail "the glossary has no '**Retro folder**' entry"
entry_has() { case "$entry" in *"$1"*) pass "$2" ;; *) fail "$2 — the Retro folder entry does not say: $1" ;; esac; }
entry_has '.retro/<YYYY>/<MM>/' "…naming the path"
entry_has 'root checkout' "…at the root checkout"
entry_has 'common directory' "…resolved through git's common directory"
entry_has '`.trace/`' "…gitignored beside the trace"


# ---------------------------------------------------------------------------
banner "10. Question 7 counts an unasked verdict with the landings that got none (ticket #372)"
# ---------------------------------------------------------------------------
# /merge-train records `feedback outcome=unasked` when an autonomous train
# could not ask the verdict (PR #361). Read as one more outcome beside
# hit|adjusted|missed, an unasked landing passes for an answered one and the
# retro goes blind to the gap. Held to the seventh SECTION's prose, flattened:
# the `Reads:` paragraph lists the outcomes too, so a needle it satisfies
# would survive the rule's deletion; the Route paragraph, wrapped lines and
# all, is held apart (review of PR #377, M-1).
sec7() { awk '/^## 7\. / { on = 1; next } /^## / { on = 0 } on' "$SIDECAR_ABS"; }
sec7_prose=$(sec7 | awk '/^\*Reads:/ { r = 1 } /^Route:/ { x = 1 } (r || x) && /^$/ { r = x = 0; next } !r && !x' | flat)
sec7_route=$(sec7 | awk '/^Route:/ { on = 1 } on && /^$/ { exit } on' | flat)
q7_has() { case "$sec7_prose" in *"$1"*) pass "$2" ;; *) fail "$2 — question 7's prose does not say: $1" ;; esac; }
q7_has '`unasked`' "question 7 names the unasked outcome"
q7_has 'is not a verdict' "…says an unasked landing is not a verdict"
q7_has 'with the landings that got no verdict' "…and counts it with the landings that got no verdict"
q7_has '`<n> unasked, <m> without a feedback event`' "…naming each apart on the row: n unasked, m without a feedback event"
case "$sec7_route" in
*'`unasked`'*'`/merge-train`'*) pass "question 7's route sends the unasked verdicts to /merge-train with the missing ones" ;;
*) fail "question 7's Route line does not send the unasked verdicts to /merge-train" ;;
esac
# `unasked` is the train's word alone (tests/trace-skills.test.sh holds
# /pr-iterate to hit|adjusted|missed): the Reads paragraph, which names both
# emitters, says so rather than listing it as theirs (review of PR #377, L-1).
# The low-risk lane records its landing's feedback as unasked too (#921).
sec7_reads=$(sec7 | awk '/^\*Reads:/ { r = 1 } r && /^$/ { exit } r' | flat)
case "$sec7_reads" in
*'`unasked` (the train'"'"'s and the lane'"'"'s alone)'*) pass "the Reads paragraph says unasked is /merge-train's and the lane's alone" ;;
*) fail "the Reads paragraph lists unasked without saying it is /merge-train's and the lane's alone" ;;
esac
# The order's one-line summary in SKILL.md carries the same distinction.
q7_line=$(awk '/^7\. \*\*Aim calibration\*\*/ { on = 1; print; next } /^[0-9]+\. / { on = 0 } on' "$SKILL_ABS" | flat)
case "$q7_line" in
*'`unasked`'*) pass "SKILL.md's question 7 counts an unasked verdict as no verdict" ;;
*) fail "SKILL.md's question 7 does not name the unasked verdict" ;;
esac


# ---------------------------------------------------------------------------
banner "11. Question 7 counts a delegated train's verdict apart from the operator's (ticket #385)"
# ---------------------------------------------------------------------------
# Retro G3: fifteen train verdicts, all written under a standing instruction
# that delegated every decision, and question 7 read them as the human's.
# `feedback` now carries data.by=operator|train (ADR-0008, amended
# 2026-10-01, #385); the question counts the two apart and a window whose
# verdicts are all `train` is reported as no human verdict. Held the way
# section 10 holds unasked: the seventh section's prose, Reads and Route
# apart, flattened — section 10's own $sec7_prose, $sec7_route, $sec7_reads
# and $q7_line (review of PR #393, M-7).
q7_has '`data.by`' "question 7 reads data.by"
q7_has '`operator`' "…names the operator's verdict"
q7_has '`train`' "…and the train's"
q7_has 'never the human'"'"'s verdict' "…says a train's verdict is never the human's"
q7_has '`<n> operator, <m> train, <l> lane`' "…counts the three apart on the row: n operator, m train, l lane (the lane's since #921)"
q7_has 'no human verdict' "…and reports a window whose verdicts are all train as no human verdict"
q7_has 'no `data.by`' "…and says what a feedback written before the key counts as"
q7_has '`<p> unattributed`' "…: p unattributed (L-3 of the same review)"
q7_has 'never as the operator'"'"'s' "…never as the operator's"
# The first bullet, which counts re-cuts and misses, counts the operator's
# verdicts and not a train's self-assessment (L-1 of the same review).
q7_has 'counting `operator` verdicts' "the per-slice bullet counts operator verdicts toward re-cuts and misses, not a train's"
case "$sec7_reads" in
*'`data.by`'*'`operator`'*'`train`'*) pass "the Reads paragraph lists data.by with its two words" ;;
*) fail "the Reads paragraph does not list \`data.by\` as \`operator\` or \`train\`" ;;
esac
case "$sec7_route" in
*'`train`'*) pass "question 7's route says where a window of train verdicts goes" ;;
*) fail "question 7's Route line does not route the train's verdicts" ;;
esac
case "$q7_line" in
*'`train`'*'no human verdict'*) pass "SKILL.md's question 7 counts a train's verdict apart and names the window with no human verdict" ;;
*) fail "SKILL.md's question 7 does not count a \`train\` verdict apart from the operator's as no human verdict" ;;
esac

# ---------------------------------------------------------------------------
banner "12. Question 6 counts the denied tool calls (ticket #409)"
# ---------------------------------------------------------------------------
# A tool call the operator or a blocking hook refused is now a `tool.use` with
# `outcome=denied`, swept at session end from the pre-tool hook's marker (the
# Claude Code adapter, #409). Question 6 reads them: per session and per tool,
# a denial that recurs is a skill asking for what its agent may not do. Held
# to the sixth section's prose, its Reads paragraph and SKILL.md's line, the
# way section 10 holds question 7.
sec6() { awk '/^## 6\. / { on = 1; next } /^## / { on = 0 } on' "$SIDECAR_ABS"; }
sec6_prose=$(sec6 | awk '/^\*Reads:/ { r = 1 } /^Route:/ { x = 1 } (r || x) && /^$/ { r = x = 0; next } !r && !x' | flat)
sec6_reads=$(sec6 | awk '/^\*Reads:/ { r = 1 } r && /^$/ { exit } r' | flat)
case "$sec6_reads" in
*'`tool.use`'*'`denied`'*) pass "question 6's Reads paragraph lists tool.use with outcome denied" ;;
*) fail "question 6's Reads paragraph does not list \`tool.use\` (\`denied\`)" ;;
esac
case "$sec6_prose" in
*'**Denied tool calls**'*'`data.tool`'*) pass "question 6 counts the denied tool calls per data.tool" ;;
*) fail "question 6 has no **Denied tool calls** bullet counting per \`data.tool\`" ;;
esac
case "$sec6_prose" in
*'recurs'*) pass "…and names a recurring denial as the finding" ;;
*) fail "question 6 does not say which denial is a finding" ;;
esac
q6_line=$(awk '/^6\. \*\*Chain health\*\*/ { on = 1; print; next } /^[0-9]+\. / { on = 0 } on' "$SKILL_ABS" | flat)
case "$q6_line" in
*'denied'*) pass "SKILL.md's question 6 names the denied tool calls" ;;
*) fail "SKILL.md's question 6 does not name the denied tool calls" ;;
esac

# ---------------------------------------------------------------------------
banner "13. The retro learns from its own runs: a closed window, an open sibling, the new keys, the tracker (ticket #461)"
# ---------------------------------------------------------------------------
# Three retros of 2026-10-01 ran at once. The window span's `tail -1` named
# a run.start, and the latest one was a sibling's still open, so a retro read
# from a run that had not ended; two retros over one window filed six
# duplicate tickets between them. Each lesson is held here.
#
# 13a. The window is the last CLOSED retro. A scratch trace holds retro A,
# begun and ended, then retro B, begun and never ended: the window span must
# print A's run.end and nothing of B.
lw="$SCRATCH/learn.retro"
lw_trace() { ( cd "$ROOT" && TRACE_DIR="$lw" TRACE_QUIET=1 sh "$TRACE" "$@" ); }
run_a=$(lw_trace begin retro); lw_trace end "$run_a" outcome=ok data.findings=1 >/dev/null
run_b=$(lw_trace begin retro)
wspan=$(window_section | grep -o '`sh scripts/trace\.sh[^`]*`' | tr -d '`' | head -1)
wout=$( cd "$ROOT" && TRACE_DIR="$lw" TRACE_QUIET=1 sh -c "$(t_trace_runnable "$wspan")" 2>/dev/null )
case "$wout" in
*'"kind":"run.end"'*"$run_a"*) pass "the window span prints the closed retro's run.end" ;;
*) fail "the window span does not print the closed retro's run.end: $wspan" ;;
esac
case "$wout" in
*"$run_b"*) fail "the window span names the open retro $run_b — a run that has not ended is no window" ;;
*) pass "…and never the retro still open" ;;
esac
[ "$(printf '%s\n' "$wout" | grep -c .)" = 1 ] && pass "…as one line" || fail "the window span printed $(printf '%s\n' "$wout" | grep -c .) lines, not one"

# 13b. A retro open beside this one is named in the report's first line and
# left open. The procedure carries the span that lists them; over the same
# scratch trace it prints B and not A.
proc() { awk '/^## Procedure/ { on = 1; next } /^## / { on = 0 } on' "$SKILL_ABS"; }
ospan=$(proc | grep -o '`sh scripts/trace\.sh export[^`]*`' | tr -d '`' | grep -F '"kind":"run.end"' | head -1)
if [ -n "$ospan" ]; then
	oout=$( cd "$ROOT" && TRACE_DIR="$lw" TRACE_QUIET=1 sh -c "$(t_trace_runnable "$ospan")" 2>/dev/null )
	case "$oout" in *"$run_b"*) pass "the open-run span lists the retro still open" ;; *) fail "the open-run span does not list the open retro: $ospan" ;; esac
	case "$oout" in *"$run_a"*) fail "the open-run span lists the closed retro $run_a" ;; *) pass "…and not the closed one" ;; esac
else
	fail "the procedure carries no span listing the retro runs still open"
fi
# Each needle is held to its own numbered step, not the whole procedure: step
# 5 also says "report's first line", and a needle it satisfies would survive
# step 2's rule being deleted (L-1, review of PR #475).
step() { proc | awk -v n="$1" '$0 ~ "^" n "\\. \\*\\*" { on = 1; print; next } /^[0-9]+\. \*\*/ { on = 0 } on' | flat; }
step_has() { case "$(step "$1")" in *"$2"*) pass "$3" ;; *) fail "$3 — step $1 does not say: $2" ;; esac; }
step_has 2 'another retro is open' "step 2 names the case of another retro open"
step_has 2 'report'"'"'s first line' "…says so in the report's first line"
step_has 2 'never closes it' "…and never closes the other run"
step_has 2 'below yours' "…and says where a sibling in this working tree sits: below this pass's run (L-5)"

# 13c. Question 5 reads the compaction gap and the phantom stops; question 6
# the wait-bound keys of a failed agent.stop. Each key is held to the
# sixth/fifth section's Reads paragraph and to the adapter that writes it,
# so a misspelled key is red here before it is a question nobody can answer.
reads_of() { awk -v n="$1" '$0 ~ "^## " n "\\. " { on = 1; next } /^## / { on = 0 } on' "$SIDECAR_ABS" | awk '/^\*Reads:/ { r = 1 } r && /^$/ { exit } r' | flat; }
sec5_reads=$(reads_of 5)
sec6_reads=$(reads_of 6)
for k in 'data.via=rollup' 'data.phantoms'; do
	case "$sec5_reads" in *"\`$k\`"*) pass "question 5's Reads paragraph names $k" ;; *) fail "question 5's Reads paragraph does not name \`$k\`" ;; esac
	grep -qF "\`$k" "$ROOT/adapters/claude-code/README.md" && pass "…a key the adapter documents writing" || fail "$k is no key adapters/claude-code/README.md documents"
done
for k in 'data.last_kind' 'data.last_age_ms'; do
	case "$sec6_reads" in *"\`$k\`"*) pass "question 6's Reads paragraph names $k" ;; *) fail "question 6's Reads paragraph does not name \`$k\`" ;; esac
	grep -qF "\`$k\`" "$ROOT/adapters/claude-code/README.md" && pass "…a key the adapter documents writing" || fail "$k is no key adapters/claude-code/README.md documents"
done
case "$sec6_reads" in *'`agent.stop`'*) pass "question 6 reads agent.stop" ;; *) fail "question 6's Reads paragraph does not name \`agent.stop\`" ;; esac
sec5_prose=$(awk '/^## 5\. / { on = 1; next } /^## / { on = 0 } on' "$SIDECAR_ABS" | flat)
case "$sec5_prose" in *'**Phantom stops**'*) pass "question 5 has a phantom-stops bullet" ;; *) fail "question 5 has no **Phantom stops** bullet" ;; esac
case "$sec5_prose" in *'**The compaction gap**'*) pass "question 5 has a compaction-gap bullet" ;; *) fail "question 5 has no **The compaction gap** bullet" ;; esac
# #608: a subagent line written mid-stream carries an output snapshot that
# nothing later closes, so the event says how many messages it counted that
# way — tok_out a lower bound — and the spend question reads it and says so.
case "$sec5_reads" in *'`data.out_snapshot`'*) pass "question 5's Reads paragraph names data.out_snapshot" ;; *) fail "question 5's Reads paragraph does not name \`data.out_snapshot\`" ;; esac
grep -qF '`data.out_snapshot`' "$ROOT/adapters/claude-code/README.md" && pass "…a key the adapter documents writing" || fail "data.out_snapshot is no key adapters/claude-code/README.md documents"
case "$sec5_prose" in *'**Output read from a snapshot**'*'lower bound'*) pass "question 5 has a bullet saying a snapshot's tok_out is a lower bound" ;; *) fail "question 5 has no **Output read from a snapshot** bullet naming the lower bound" ;; esac
case "$sec6_prose" in *'**Stops read too early**'*) pass "question 6 has a bullet for the stops the wait bound passed" ;; *) fail "question 6 has no **Stops read too early** bullet" ;; esac
# #565 (review of PR #606, M-2): a give-up leaves no anchor, so the agent's
# next stop counts what it could not — a give-up's tokens are lost only when
# no later stop of that agent was priced. The bullet counts per agent as well
# as per stop, and reads data.final, the key the adapter writes on a priced stop.
case "$sec6_reads" in *'`data.final`'*) pass "question 6's Reads paragraph names data.final" ;; *) fail "question 6's Reads paragraph does not name \`data.final\`" ;; esac
grep -qF '`data.final`' "$ROOT/adapters/claude-code/README.md" && pass "…a key the adapter documents writing" || fail "data.final is no key adapters/claude-code/README.md documents"
case "$sec6_prose" in *'its tokens are in no event'*) fail "question 6 still says a give-up's tokens are in no event — a later stop of the agent counts them (#565)" ;; *) pass "question 6 no longer says a give-up's tokens are in no event" ;; esac
case "$sec6_prose" in *'per agent as well as per stop'*) pass "question 6 counts the give-ups per agent as well as per stop" ;; *) fail "question 6 does not count the give-ups per agent as well as per stop" ;; esac
# Questions 7 and 8 already read data.by (#385) and data.label_proposed
# (#354): sections 11 and 2b hold them; one needle each here keeps the
# ticket's list whole in one place.
assert_file_has "$SIDECAR" '`data.by`' "question 7 reads data.by"
assert_file_has "$SIDECAR" '`data.label_proposed`' "question 8 reads data.label_proposed"

# 13d. The report's first line names the sibling reports written in the same
# window, so /to-tickets deduplicates two retros' findings.
step_has 5 'sibling report' "the report step names the sibling reports"
step_has 5 'same window' "…the ones written in the same window"
# The rule RUNS (M-2, review of PR #475): step 5's listing over a scratch
# .retro/ holding a report from before the window, one inside it and this
# pass's own prints only the one inside it.
lspan=$(step 5 | grep -o '`ls "$root"/.retro/[^`]*`' | tr -d '`' | head -1)
if [ -n "$lspan" ]; then
	sr="$SCRATCH/sibling.root"; mkdir -p "$sr/.retro/2026/09" "$sr/.retro/2026/10"
	: >"$sr/.retro/2026/09/retro-20260930T120000Z.md"
	: >"$sr/.retro/2026/10/retro-20261001T080000Z.md"
	: >"$sr/.retro/2026/10/retro-20261001T120000Z.md"
	: >"$sr/.retro/2026/10/retro-20261002T090000Z.md"
	lcmd=$(printf '%s\n' "$lspan" | sed -e 's/<the window start as YYYYMMDDTHHMMSSZ>/20261001T100000Z/' -e 's/<the file name of this report>/retro-20261002T090000Z.md/')
	lout=$(root="$sr" sh -c "$lcmd" 2>&1)
	case "$lout" in *retro-20261001T120000Z.md*) pass "step 5's listing prints the report inside the window" ;; *) fail "step 5's listing missed the sibling inside the window: $lcmd → $lout" ;; esac
	case "$lout" in *retro-20260930T*|*retro-20261001T080000Z*) fail "step 5's listing prints a report from before the window: $lout" ;; *) pass "…and none from before it, the previous retro's own included" ;; esac
	case "$lout" in *retro-20261002T090000Z.md*) fail "step 5's listing prints this pass's own report" ;; *) pass "…and not this pass's own" ;; esac
else
	fail "step 5 carries no runnable listing of the sibling reports (\`ls \"\$root\"/.retro/…\`)"
fi

# 13e. Before a finding is recorded, the tracker is searched for it since the
# window start; a match is named in the findings table and the note's
# related, and a finding with a landed ticket is reported closed.
step_has 6 'gh issue list --state all --search' "the routing step searches the tracker, open and closed"
step_has 6 'created:>=<YYYY-MM-DD>' "…since the window start"
step_has 6 'findings table' "…names a match in the findings table"
step_has 6 'reported closed' "…reports a finding with a landed ticket closed"
step_has 6 'not as a candidate' "…not as a candidate"
# The fix-not-holding exception needs the landing's date, so the search asks
# for it (M-1, L-2, review of PR #475).
step_has 6 'closedAt' "the search returns each match's closing date"
step_has 6 'postdates the landing' "…which a finding's evidence is compared with: a fix that did not hold is a candidate again"
# Step 8 and the never-fix paragraph say every CANDIDATE leaves for
# /to-tickets — a finding reported closed is not one (L-4).
step_has 8 'Every candidate is a ticket' "step 8 routes the candidates, not every finding"
assert_file_has "$SKILL" 'reported closed is named and routed nowhere' "…and says what happens to a finding reported closed"
note_span=$(proc | grep -o '`sh scripts/trace\.sh emit kind=note[^`]*`' | head -1)
case "$note_span" in *'outcome=candidate|closed'*) pass "the note records closed beside candidate" ;; *) fail "the note's outcome is not candidate|closed: $note_span" ;; esac

# ---------------------------------------------------------------------------
banner "14. Question 6 reads a refused spawn as refused, not as a worker nobody waited for (#482)"
# ---------------------------------------------------------------------------
# /review-pr records a lens the host refused to start as `spawn
# outcome=refused` with no `spawn.end` — nothing started, so nothing ends
# (ruling on PR #512). Question 6's no-end rule would count each one as a
# worker nobody waited for, and the refusal itself nowhere. So the Reads
# paragraph lists the spawn's refused outcome, and the no-end sentence
# exempts it and counts it on its own.
case "$sec6_reads" in
*'`spawn` (`outcome` `refused`)'*) pass "question 6's Reads paragraph lists spawn with outcome refused" ;;
*) fail "question 6's Reads paragraph does not list \`spawn\` (\`outcome\` \`refused\`)" ;;
esac
noend=$(printf '%s\n' "$sec6_prose" | awk '{ gsub(/\. /, ".\n"); print }' | grep -F 'nobody waited for')
case "$noend" in
*'`outcome=refused`'*'never started'*) pass "question 6's no-end rule exempts a refused spawn, which never started" ;;
*) fail "question 6 counts a refused spawn as a worker nobody waited for: $noend" ;;
esac
case "$sec6_prose" in
*'**Refused spawns**'*) pass "question 6 counts refused spawns as their own row" ;;
*) fail "question 6 has no **Refused spawns** bullet" ;;
esac

# ---------------------------------------------------------------------------
banner "15. Questions 7 and 8 retire while the project accepts train-only verdicts (#572)"
# ---------------------------------------------------------------------------
# The operator ruled on #570 that train-only landing verdicts are fine, after
# four windows running had re-raised "no human verdict" as a finding nobody
# could act on. So a project that records, in a binding decision record, that
# it accepts train-only verdicts gets questions 7 and 8 answered with one
# retired line — no finding, no note — whenever the window holds no operator
# verdict, and the calibration resumes by itself the first window holding one.
# The skill ships unstamped: the line says "the project", and the kit records
# its own answer as a decision record of its own.
#
# 15a. Each question carries the span that counts its operator verdicts, and
# the span RUNS: over a window of train and unasked verdicts only — no
# dismissal, no quiz override — both print 0, the retired case; over a window
# holding an operator verdict, a dismissal and an override, each prints the
# count, the calibration case.
sec_of() { awk -v n="$1" '$0 ~ "^## " n "\\. " { on = 1; next } /^## / { on = 0 } on' "$SIDECAR_ABS"; }
# The span that counts feedback by data.by (section 23) is not this one.
vspan() { sec_of "$1" | grep -o '`sh scripts/trace\.sh export[^`]*`' | tr -d '`' | grep -vF 'feedback by: ' | head -1; }
v7=$(vspan 7)
v8=$(vspan 8)
[ -n "$v7" ] && pass "question 7 carries a span that counts its operator verdicts" || fail "question 7 carries no \`sh scripts/trace.sh export …\` span counting operator verdicts"
[ -n "$v8" ] && pass "question 8 carries a span that counts its operator verdicts" || fail "question 8 carries no \`sh scripts/trace.sh export …\` span counting operator verdicts"
vcount() { # <trace dir> <span>
	( cd "$ROOT" && TRACE_DIR="$1" TRACE_QUIET=1 sh -c "$(t_trace_runnable "$2")" 2>/dev/null )
}
tw="$SCRATCH/train-only.retro"
tw_trace() { ( cd "$ROOT" && TRACE_DIR="$tw" TRACE_QUIET=1 sh "$TRACE" "$@" ); }
# Before the window (H-1, review of PR #601): an operator verdict, a human
# dismissal and a quiz override, all on a day before the window's start — the
# day file renamed to one the --since day excludes. A span that dropped its
# --since would count them.
tw_trace emit kind=feedback subject='ticket:#9' related='pr:#19' outcome=missed data.by=operator reason=fixture
tw_trace emit kind=finding.dismiss subject='pr:#19' outcome=dismissed data.via=thread data.where=b.sh:1 data.thread=T9 reason=fixture
tw_trace emit kind=ticket.write subject='ticket:#9' tier=planner data.tier_proposed=implementer data.confidence=low
for f in "$tw"/events/*.jsonl; do mv "$f" "$tw/events/2025-12-31.jsonl"; done
# A ticket written before the proposed keys existed is no override (H-2): the
# span's guards read a missing key as nothing to compare.
tw_trace emit kind=ticket.write subject='ticket:#5' tier=implementer data.label=ready-for-agent data.confidence=high data.label_confidence=high
tw_trace emit kind=feedback subject='ticket:#1' related='pr:#11' outcome=hit data.by=train reason=fixture
tw_trace emit kind=feedback subject='ticket:#2' related='pr:#12' outcome=unasked data.by=train reason=fixture
tw_trace emit kind=ticket.write subject='ticket:#3' tier=implementer data.tier_proposed=implementer data.label=ready-for-agent data.label_proposed=ready-for-agent data.confidence=high data.label_confidence=high
tw_trace emit kind=finding.raise subject='pr:#11' outcome=raised data.id=L-1 data.severity=low data.agent=simplicity data.where=a.sh:1 data.posted=yes reason=fixture
if [ -n "$v7" ]; then
	[ "$(vcount "$tw" "$v7")" = 0 ] && pass "…question 7's span prints 0 over a window of train and unasked verdicts — the retired case" ||
		fail "question 7's span printed '$(vcount "$tw" "$v7")' over a window with no operator verdict, not 0: $v7"
fi
if [ -n "$v8" ]; then
	[ "$(vcount "$tw" "$v8")" = 0 ] && pass "…question 8's span prints 0 over a window with no dismissal and no override — the retired case" ||
		fail "question 8's span printed '$(vcount "$tw" "$v8")' over a window with no dismissal and no override, not 0: $v8"
fi
ho="$SCRATCH/operator.retro"
ho_trace() { ( cd "$ROOT" && TRACE_DIR="$ho" TRACE_QUIET=1 sh "$TRACE" "$@" ); }
ho_trace emit kind=feedback subject='ticket:#1' related='pr:#11' outcome=hit data.by=train reason=fixture
ho_trace emit kind=feedback subject='ticket:#2' related='pr:#12' outcome=adjusted data.by=operator reason=fixture
# A ticket overridden on its draft and confirmed on its re-write: only the
# latest write per subject counts, so it is no override.
ho_trace emit kind=ticket.write subject='ticket:#3' tier=planner data.tier_proposed=implementer data.label=ready-for-agent data.label_proposed=ready-for-agent data.confidence=low data.label_confidence=low
ho_trace emit kind=ticket.write subject='ticket:#3' tier=planner data.tier_proposed=planner data.label=ready-for-agent data.label_proposed=ready-for-agent data.confidence=low data.label_confidence=low
# One label override at the quiz, and one human dismissal.
ho_trace emit kind=ticket.write subject='ticket:#4' tier=implementer data.tier_proposed=implementer data.label=none data.label_proposed=ready-for-agent data.confidence=high data.label_confidence=high
ho_trace emit kind=finding.raise subject='pr:#11' outcome=raised data.id=L-1 data.severity=low data.agent=simplicity data.where=a.sh:1 data.posted=yes reason=fixture
ho_trace emit kind=finding.dismiss subject='pr:#11' outcome=dismissed data.via=thread data.where=a.sh:1 data.thread=T1 reason=fixture
if [ -n "$v7" ]; then
	[ "$(vcount "$ho" "$v7")" = 1 ] && pass "…question 7's span counts the one operator verdict and not the train's — the calibration resumes" ||
		fail "question 7's span printed '$(vcount "$ho" "$v7")' over a window with one operator verdict, not 1: $v7"
fi
if [ -n "$v8" ]; then
	[ "$(vcount "$ho" "$v8")" = 2 ] && pass "…question 8's span counts the dismissal and the latest write's override, not the draft's — the calibration resumes" ||
		fail "question 8's span printed '$(vcount "$ho" "$v8")' over a window with one dismissal and one override, not 2: $v8"
fi

# 15b. The prose of each section: the retired line, its two conditions, that
# it is no finding, that it resumes by itself, and that a project with no such
# record raises the finding as before.
q_has() { case "$prose" in *"$1"*) pass "$2" ;; *) fail "$2 — question $n does not say: $1" ;; esac; }
for n in 7 8; do
	prose=$(sec_of "$n" | flat)
	q_has '`retired: no operator verdict in the window, and the project accepts train-only verdicts (<the record>)`' "question $n carries the retired line, in the project's terms"
	q_has 'binding decision record' "…held to a binding decision record"
	q_has 'is no finding' "…says the retired line is no finding"
	q_has 'records no note' "…and records no note for it"
	q_has 'resumes by itself' "…resumes by itself the first window holding an operator verdict"
	q_has 'A project with no such record has the absence raised as before' "…and a project with no such record has the absence raised as before"
done
# H-3 (review of PR #601): the retired line swallows no missing emit.
n=7 prose=$(sec_of 7 | flat)
q_has 'is still counted on the row' "question 7 still counts a landing with no feedback event on its row"
q_has 'question 6'"'"'s to raise' "…as a missing emit, question 6's to raise"
case "$sec7_route" in
*'retired'*) pass "question 7's route says a retired answer goes nowhere" ;;
*) fail "question 7's Route line does not say where a retired answer goes" ;;
esac

# 15c. SKILL.md's order says it too, and the record is found by a span that
# runs: in this repo it lists the kit's own record, accepted, citing #570.
q8_line=$(awk '/^8\. \*\*Stamp calibration\*\*/ { on = 1; print; next } /^[0-9]+\. |^## / { on = 0 } on' "$SKILL_ABS" | flat)
for line in "$q7_line" "$q8_line"; do
	case "$line" in
	*'train-only verdicts'*'retired'* | *'retired'*'train-only verdicts'*) pass "SKILL.md's question names the retired answer under train-only verdicts: ${line%%—*}" ;;
	*) fail "SKILL.md's question does not say it retires while the project accepts train-only verdicts: ${line%%—*}" ;;
	esac
done
# The record span (M-1, review of PR #601) lists a record only when it says
# the project accepts train-only verdicts AND its status is Accepted — never
# the index, a proposed record or a superseded one. Run over a fixture
# decision directory first, then over this repo.
rspan=$(sec_of 7 | grep -o '`for f in docs/adr/[^`]*`' | tr -d '`' | head -1)
if [ -n "$rspan" ]; then
	ra="$SCRATCH/records"
	mkdir -p "$ra/docs/adr"
	printf '# ADR-0001: The project accepts train-only verdicts\n\n- **Status**: Accepted\n' >"$ra/docs/adr/0001-yes.md"
	printf '# ADR-0002: The project accepts train-only verdicts\n\n- **Status**: Proposed\n' >"$ra/docs/adr/0002-proposed.md"
	printf '# ADR-0003: The project accepts train-only verdicts\n\n- **Status**: Superseded by 0004\n' >"$ra/docs/adr/0003-superseded.md"
	printf '# ADR-0004: Something else\n\n- **Status**: Accepted\n' >"$ra/docs/adr/0004-other.md"
	printf '| [0001](0001-yes.md) | The project accepts train-only verdicts | Accepted |\n' >"$ra/docs/adr/INDEX.md"
	fx_rec=$( cd "$ra" && sh -c "$rspan" 2>/dev/null )
	[ "$fx_rec" = docs/adr/0001-yes.md ] && pass "the record span lists only the accepted record that accepts train-only verdicts — not the index, a proposed or a superseded one" ||
		fail "over a fixture decision directory the record span listed '$fx_rec', not docs/adr/0001-yes.md: $rspan"
	rec=$( cd "$ROOT" && sh -c "$rspan" 2>/dev/null )
	[ "$(printf '%s\n' "$rec" | grep -c .)" = 1 ] && pass "the record span lists exactly one record in this repo: $rec" ||
		fail "the record span lists '$rec' in this repo, not one record: $rspan"
	[ -n "$rec" ] && grep -qF '#570' "$ROOT/$rec" && pass "…citing the operator's ruling, #570" || fail "the kit's train-only record does not cite #570"
	[ -n "$rec" ] && grep -qF "($(basename "$rec"))" "$ROOT/docs/adr/INDEX.md" && pass "…and indexed" || fail "docs/adr/INDEX.md has no row for $rec"
else
	fail "question 7 carries no \`for f in docs/adr/…\` span that finds an accepted record"
fi


# ---------------------------------------------------------------------------
banner "16. Question 5 answers spend per tier, skill and cascade rung (spend/R22, #595)"
# ---------------------------------------------------------------------------
# PRD #580 attributes every stop (#583: tier, domain, skill, ticket) and
# records each cascade rung as a spawn (#586). Question 5 reads both: its
# spend span RUNS here over a fixture trace holding attributed stops, a
# stop recorded `unattributed`, a stop from before the attribution existed (no
# tier at all), an unpriced model and a two-rung cascade, and the rows it
# prints are the answer — the tier, skill and rung rows, the order-of-magnitude
# buckets and the unattributed row — and the partial row (#862): the stops
# priced past a half-written transcript line, data.partial=yes, counted and
# summed so the report names them beside the unpriced ones. Its first-call span reads the stops'
# transcripts and prints the median prompt the first call sent.
sspan=$(sec_of 5 | grep -o '`sh scripts/trace\.sh export --csv[^`]*`' | tr -d '`' | head -1)
fspan=$(sec_of 5 | grep -o '`sh scripts/trace\.sh export --since[^`]*transcript[^`]*`' | tr -d '`' | head -1)
[ -n "$sspan" ] && pass "question 5 carries a spend span over the priced export" || fail "question 5 carries no \`sh scripts/trace.sh export --csv …\` span answering spend per tier, skill and rung (spend/R22)"
[ -n "$fspan" ] && pass "question 5 carries a first-call span reading the stops' transcripts" || fail "question 5 carries no \`sh scripts/trace.sh export --since … transcript …\` span for the median first-call prompt"
sp="$SCRATCH/spend.retro"
mkdir -p "$sp/tx"
printf "TRACE_DIR='%s'\nTRACE_PRICE_M1='3,15,3.75,0.30'\n" "$sp/t" >"$sp/policy.sh"
printf "AGENT_TIER_MECHANICAL='m1'\n" >"$sp/agents.sh"  # a spawn's model is an id the agents policy maps (#569)
sp_trace() { ( cd "$ROOT" && TRACE_CONFIG="$sp/policy.sh" AGENTS_CONFIG="$sp/agents.sh" TRACE_QUIET=1 sh "$TRACE" "$@" ); }
tx() { printf '{"type":"user","message":{"content":"x"}}\n{"type":"assistant","message":{"usage":{"input_tokens":%s,"cache_creation_input_tokens":%s,"cache_read_input_tokens":%s,"output_tokens":9}}}\n{"type":"assistant","message":{"usage":{"input_tokens":1,"cache_creation_input_tokens":1,"cache_read_input_tokens":99999,"output_tokens":9}}}\n' "$2" "$3" "$4" >"$sp/tx/$1.jsonl"; }
tx a1 3 30000 10000
tx a2 2 18000 2000
tx a3 1 59999 0
sp_trace emit kind=agent.stop subject=agent:a1 related='ticket:#1' tier=implementer skill=implement model=m1 tok_in=1000000 data.partial=yes data.transcript="$sp/tx/a1.jsonl"
sp_trace emit kind=agent.stop subject=agent:a2 tier=reviewer domain=self-implemented skill=review-pr model=m1 tok_in=100000 data.partial=yes data.transcript="$sp/tx/a2.jsonl"
sp_trace emit kind=agent.stop subject=agent:a3 tier=unattributed model=m1 tok_in=10000 data.transcript="$sp/tx/a3.jsonl"
sp_trace emit kind=agent.stop subject=agent:a4 model=m1 tok_in=5000000 data.transcript="$sp/tx/gone.jsonl"
sp_trace emit kind=agent.stop subject=agent:a5 tier=planner skill=to-tickets model=nope tok_in=10
# The cascade: the verdict spawns carry the tier and skill, the rungs' own
# spawn.end events carry the tokens and only the rung.
( TRACE_RUN=C1; export TRACE_RUN
  sp_trace emit kind=spawn subject=run:C1 tier=mechanical skill=implement model=m1 outcome=dispatched data.rung=1
  sp_trace emit kind=spawn.end subject=run:C1 outcome=ok model=m1 tok_in=200000 data.rung=1
  sp_trace emit kind=spawn subject=run:C1 tier=mechanical skill=implement model=m1 outcome=escalated data.rung=1
  sp_trace emit kind=spawn.end subject=run:C1 outcome=ok model=m1 tok_in=400000 data.rung=2
  sp_trace emit kind=spawn subject=run:C1 tier=mechanical skill=implement model=m1 outcome=passed data.rung=2
  # A stop from before the attribution, filed under the same run: it is not
  # the cascade's, so it never borrows the run's tier.
  sp_trace emit kind=agent.stop subject=agent:a6 model=m1 tok_in=1000 )
# A second cascade whose mapped rung was red too: a verdict with no tokens of
# its own, so it moves the verdict rows and no cost row.
( TRACE_RUN=C2; export TRACE_RUN
  sp_trace emit kind=spawn subject=run:C2 tier=mechanical skill=implement model=m1 outcome=failed data.rung=2 )
if [ -n "$sspan" ]; then
	sout=$( cd "$ROOT" && TRACE_CONFIG="$sp/policy.sh" TRACE_QUIET=1 sh -c "$(t_trace_runnable "$sspan")" 2>/dev/null )
	for row in 'tier implementer 1 3.0000' 'tier reviewer 1 0.3000' 'tier mechanical 2 1.8000' 'tier planner 1 unpriced' \
		'tier unattributed 3 15.0330' 'skill implement 3 4.8000' 'skill review-pr 1 0.3000' 'skill unattributed 3 15.0330' \
		'rung 1 1 0.6000' 'rung 2 1 1.2000' 'verdict rung-1:escalated 1 -' 'verdict rung-2:passed 1 -' 'verdict rung-2:failed 1 -' \
		'bucket under-0.10 2 0.0330' 'bucket 0.10-1 2 0.9000' 'bucket 1-10 2 4.2000' 'bucket 10-up 1 15.0000' \
		'bucket unpriced 1 unpriced' 'total all 8 unpriced' 'partial stops 2 3.3000'; do
		printf '%s\n' "$sout" | grep -qxF "$row" && pass "spend/R22: the spend span prints '$row'" ||
			fail "spend/R22: the spend span did not print '$row' over the fixture; it printed: $(printf '%s' "$sout" | tr '\n' ';')"
	done
	printf '%s\n' "$sout" | grep -q 'dispatched' && fail "the spend span counts a dispatch as a rung verdict" || pass "…and counts only verdicts as a rung's outcome, never the dispatch"
fi
if [ -n "$fspan" ]; then
	fout=$( cd "$ROOT" && TRACE_CONFIG="$sp/policy.sh" TRACE_QUIET=1 sh -c "$(t_trace_runnable "$fspan")" 2>/dev/null )
	[ "$fout" = 40003 ] && pass "the first-call span prints the median first-call prompt, skipping a transcript that is gone" ||
		fail "the first-call span printed '$fout' over the fixture, not 40003: $fspan"
fi
for needle in 'per tier' 'per cascade rung' 'unattributed' 'order of magnitude' 'first-call prompt' '`data.partial`'; do
	sec_of 5 | flat | grep -qiF "$needle" && pass "question 5 names: $needle" || fail "question 5 does not name '$needle' (spend/R22)"
done
# A stop no run ties to a ticket still names one (#847): its `data.ticket`,
# from the spawn's Trace-Spawn line, is the per-ticket pivot's fallback join.
sec_of 5 | flat | grep -qiE 'fallback join[^.]*`data\.ticket`|`data\.ticket`[^.]*fallback join' &&
	pass "question 5 names data.ticket as the per-ticket fallback join (#847)" ||
	fail "question 5 does not name \`data.ticket\` as its fallback join for a stop no run ties to a ticket (#847)"

# ---------------------------------------------------------------------------
banner "17. The flow section: lead time, review wait and toil's share (process/R22-R24, #799)"
# ---------------------------------------------------------------------------
# /retro reported iterations and cost, never how long a ticket takes from
# start to land, how long a green PR waits for its human, or how much of the
# landed work is toil. The flow section is its own, beside the eight
# questions and never a ninth, and its span RUNS here over a fixture trace of
# five landed tickets: one with two green iterations (the last counts), one
# resumed (the first start counts), one with no green iteration (`n/a`, never
# zero), one whose landing names no ticket (joined through its pr.open), and a
# landing before the window and a stopped one that never count. The toil line
# reads `ticket.start`'s `data.class`, a class the consumer names.
flow_sec() { awk '/^## Flow/ { on = 1; next } /^## / { on = 0 } on' "$SIDECAR_ABS"; }
flspan=$(flow_sec | grep -o '`sh scripts/trace\.sh export | awk[^`]*`' | tr -d '`' | head -1)
[ -n "$flspan" ] && pass "QUESTIONS.md's flow section carries a span over the export" ||
	fail "QUESTIONS.md has no '## Flow' section carrying a \`sh scripts/trace.sh export | awk …\` span (process/R22)"
# fl_ev <dir> <ts> <kind> <subject> <outcome> [related] [class] — one raw
# event line in its day file: a fixture's times are the point, and emit
# stamps the clock's.
fl_ev() {
	_fl_day=${2%%T*}
	mkdir -p "$1/events"
	printf '{"v":1,"ts":"%s","id":"%s-1-0000abcd","kind":"%s","subject":"%s"%s,"outcome":"%s","reason":"fixture"%s}\n' \
		"$2" "$(printf '%s' "$2" | tr -d ':-')" "$3" "$4" "${6:+,\"related\":\"$6\"}" "$5" "${7:+,\"data\":{\"class\":\"$7\"\}}" >>"$1/events/$_fl_day.jsonl"
}
# fl_fixture <dir> <classes, yes|no>
fl_fixture() {
	c() { [ "$2" = yes ] && printf '%s' "$1"; }
	fl_ev "$1" 2025-12-31T09:00:00Z ticket.start 'ticket:#9' read '' "$(c toil "$2")"
	fl_ev "$1" 2025-12-31T10:00:00Z merge.land 'pr:#10' landed 'ticket:#9'
	fl_ev "$1" 2026-10-01T09:00:00Z ticket.start 'ticket:#1' read '' "$(c toil "$2")"
	fl_ev "$1" 2026-10-01T09:30:00Z pr.open 'pr:#11' opened 'ticket:#1 branch:feat/one'
	fl_ev "$1" 2026-10-01T11:00:00Z pr.iterate 'pr:#11' green
	fl_ev "$1" 2026-10-01T12:00:00Z pr.iterate 'pr:#11' green
	fl_ev "$1" 2026-10-01T12:30:00Z merge.land 'pr:#11' landed 'ticket:#1'
	fl_ev "$1" 2026-10-02T08:00:00Z ticket.start 'ticket:#2' read '' "$(c feature "$2")"
	fl_ev "$1" 2026-10-02T10:00:00Z ticket.start 'ticket:#2' resumed '' "$(c feature "$2")"
	fl_ev "$1" 2026-10-02T14:00:00Z pr.iterate 'pr:#12' green
	fl_ev "$1" 2026-10-02T15:00:00Z merge.land 'pr:#12' landed 'ticket:#2'
	fl_ev "$1" 2026-10-03T09:00:00Z ticket.start 'ticket:#3' read '' "$(c toil "$2")"
	fl_ev "$1" 2026-10-03T10:00:00Z pr.iterate 'pr:#13' red
	fl_ev "$1" 2026-10-03T10:15:00Z merge.land 'pr:#13' landed 'ticket:#3'
	fl_ev "$1" 2026-10-04T09:00:00Z ticket.start 'ticket:#4' read
	fl_ev "$1" 2026-10-04T09:30:00Z pr.open 'pr:#14' opened 'ticket:#4 branch:feat/four'
	fl_ev "$1" 2026-10-05T09:00:00Z pr.iterate 'pr:#14' green
	fl_ev "$1" 2026-10-05T11:00:00Z merge.land 'pr:#14' landed
	fl_ev "$1" 2026-10-06T09:00:00Z ticket.start 'ticket:#5' read '' "$(c feature "$2")"
	fl_ev "$1" 2026-10-06T09:10:00Z pr.iterate 'pr:#15' green
	fl_ev "$1" 2026-10-06T09:20:00Z merge.land 'pr:#15' landed 'ticket:#5'
	fl_ev "$1" 2026-10-06T10:00:00Z ticket.start 'ticket:#6' read '' "$(c toil "$2")"
	fl_ev "$1" 2026-10-06T11:00:00Z merge.land 'pr:#16' stopped 'ticket:#6'
}
fl_run() { ( cd "$ROOT" && TRACE_DIR="$1" TRACE_QUIET=1 sh -c "$(t_trace_runnable "$flspan")" 2>/dev/null ); }
fl_class="$SCRATCH/flow-class.retro"
fl_none="$SCRATCH/flow-none.retro"
fl_fixture "$fl_class" yes
fl_fixture "$fl_none" no
( cd "$ROOT" && TRACE_DIR="$fl_class" TRACE_QUIET=1 sh "$TRACE" verify >/dev/null 2>&1 ) && pass "the flow fixture is a trace verify accepts" ||
	fail "the flow fixture does not verify — the span would be read over a damaged trace"
if [ -n "$flspan" ]; then
	fout=$(fl_run "$fl_class")
	for row in 'landing pr:#11 ticket:#1 lead 3h30m wait 0h30m' 'landing pr:#12 ticket:#2 lead 7h00m wait 1h00m' \
		'landing pr:#13 ticket:#3 lead 1h15m wait n/a' 'landing pr:#14 ticket:#4 lead 26h00m wait 2h00m' \
		'landing pr:#15 ticket:#5 lead 0h20m wait 0h10m'; do
		printf '%s\n' "$fout" | grep -qxF "$row" && pass "process/R22, process/R23: the flow span prints '$row'" ||
			fail "process/R22, process/R23: the flow span did not print '$row'; it printed: $(printf '%s' "$fout" | tr '\n' ';')"
	done
	printf '%s\n' "$fout" | grep -qxF 'median lead 3h30m wait 0h30m' && pass "process/R22, process/R23: each column's median, n/a left out of it" ||
		fail "process/R22, process/R23: no 'median lead 3h30m wait 0h30m' row; it printed: $(printf '%s' "$fout" | tr '\n' ';')"
	printf '%s\n' "$fout" | grep -qxF 'longest lead 26h00m wait 2h00m' && pass "process/R22, process/R23: each column's longest" ||
		fail "process/R22, process/R23: no 'longest lead 26h00m wait 2h00m' row; it printed: $(printf '%s' "$fout" | tr '\n' ';')"
	printf '%s\n' "$fout" | grep -qxF 'toil: 2 of 5 landed' && pass "process/R24: toil's share of the landed tickets, from ticket.start's data.class" ||
		fail "process/R24: no 'toil: 2 of 5 landed' line; it printed: $(printf '%s' "$fout" | tr '\n' ';')"
	printf '%s\n' "$fout" | grep -qE 'pr:#1[06]' && fail "the flow span counts a landing before the window or a stopped one" ||
		pass "…and counts no landing before the window and no stopped landing"
	printf '%s\n' "$(fl_run "$fl_none")" | grep -qxF 'toil: not recorded' && pass "process/R24: a window whose tickets carry no class prints 'toil: not recorded'" ||
		fail "process/R24: over a window with no class the flow span printed: $(fl_run "$fl_none" | tr '\n' ';')"
fi
# R24's other half: ticket.start takes the consumer's class, and the kit
# names none of its own.
fe="$SCRATCH/flow-emit.retro"
( cd "$ROOT" && TRACE_DIR="$fe" TRACE_QUIET=1 sh "$TRACE" emit kind=ticket.start 'subject=ticket:#1' tier=implementer outcome=read data.class=toil reason=fixture ) &&
	( cd "$ROOT" && TRACE_DIR="$fe" TRACE_QUIET=1 sh "$TRACE" export ) | grep -qF '"data":{"class":"toil"}' &&
	pass "process/R24: ticket.start accepts a consumer's data.class" || fail "process/R24: ticket.start refused or dropped data.class=toil"
fprose=$(flow_sec | flat)
for needle in 'lead time' 'review wait' '`n/a`' 'never zero' 'median' 'longest' '`toil: <n> of <m> landed`' '`toil: not recorded`' 'names no class of its own'; do
	case "$fprose" in *"$needle"*) pass "the flow section says: $needle" ;; *) fail "the flow section does not say: $needle" ;; esac
done
case "$(sed -n '/^## Procedure/,/^## Routing/p' "$SKILL_ABS" | flat)" in
*'the flow section'*) pass "SKILL.md's report carries the flow section" ;;
*) fail "SKILL.md's procedure does not put the flow section in the report" ;;
esac

# ---------------------------------------------------------------------------
banner "18. Before and after: a lens or skill edit, by its Targets: query (process/R25-R28, #802)"
# ---------------------------------------------------------------------------
# A ticket that edits a review lens or a skill names, in its `Targets:` stamp
# line, the trace events it means to move. /retro counts them per landed PR
# in the window before the ticket's landing and in an equal window after,
# reports `inconclusive` when the two windows ran under a different kit or
# tier mapping, leaves a stopped run's events out, and files a finding when
# the rate did not drop. Two spans RUN here: the listing, which names the
# landed tickets whose stamps to read, and the check, over fixture traces
# with a fixture targets file — the stamps a real pass reads through
# scripts/stamp.sh. The window is 2026-10-11 to the trace's last event,
# 2026-10-21: ten days, so a ticket landed on 2026-10-08 is judged over
# 09-28..10-08 (two landed PRs, four high findings) against 10-08..10-18
# (three landed PRs), and one landed on 2026-10-15 is still pending.
ba_sec() { awk '/^## Before and after/ { on = 1; next } /^## / { on = 0 } on' "$SIDECAR_ABS"; }
ba_list=$(ba_sec | grep -o '`sh scripts/trace\.sh export | awk[^`]*`' | tr -d '`' | head -1)
ba_check=$(ba_sec | grep -o '`sh scripts/trace\.sh export | tf=[^`]*`' | tr -d '`' | head -1)
ba_loop=$(ba_sec | flat)
[ -n "$ba_list" ] && pass "QUESTIONS.md's before-and-after section carries the listing span" ||
	fail "QUESTIONS.md has no '## Before and after' section carrying a listing \`sh scripts/trace.sh export | awk …\` span (process/R25)"
[ -n "$ba_check" ] && pass "…and the check span, reading the targets file as tf=" ||
	fail "QUESTIONS.md's before-and-after section carries no check span reading a targets file as tf= (process/R25)"
# ba_ev <dir> <ts> <kind> <rest of the JSON object, after the kind> — one raw
# event line in its day file, its id unique by a counter.
ba_n=0
ba_ev() {
	ba_n=$((ba_n + 1))
	mkdir -p "$1/events"
	printf '{"v":1,"ts":"%s","id":"%s-%d-0000abcd","kind":"%s"%s}\n' "$2" "$(printf '%s' "$2" | tr -d ':-')" "$ba_n" "$3" "$4" >>"$1/events/${2%%T*}.jsonl"
}
# ba_land <dir> <ts> <pr> [ticket] — a landed PR.
ba_land() { ba_ev "$1" "$2" merge.land ",\"subject\":\"pr:#$3\"${4:+,\"related\":\"ticket:#$4\"},\"outcome\":\"landed\",\"reason\":\"fixture\""; }
# ba_hit <dir> <ts> <severity> [run] — one security finding.
ba_hit() { ba_ev "$1" "$2" finding.raise ",\"subject\":\"pr:#1\"${4:+,\"run\":\"$4\"},\"outcome\":\"raised\",\"reason\":\"fixture\",\"data\":{\"agent\":\"security\",\"severity\":\"$3\"}"; }
# ba_ctx <dir> <ts> <kit> <reviewer model> — a run's recorded context and a spawn's model.
ba_ctx() {
	ba_ev "$1" "$2" run.start ",\"skill\":\"implement\",\"run\":\"20261001T000000Z-1-0000abcd\",\"data\":{\"kit\":\"$3\"}"
	ba_ev "$1" "${2%:00Z}:30Z" spawn ",\"subject\":\"pr:#1\",\"tier\":\"reviewer\",\"model\":\"$4\",\"outcome\":\"in-session\",\"reason\":\"fixture\""
}
# ba_fixture <dir> <after-window hits> <after-window reviewer model> [stopped]
ba_fixture() {
	ba_land "$1" 2026-09-20T00:00:00Z 9 9
	ba_ctx "$1" 2026-09-29T00:00:00Z 0.82.0 m-one
	ba_land "$1" 2026-09-30T00:00:00Z 50
	ba_land "$1" 2026-10-02T00:00:00Z 51
	for d in 01 03 04 05; do ba_hit "$1" "2026-10-${d}T00:00:00Z" high; done
	ba_hit "$1" 2026-10-05T01:00:00Z low
	ba_land "$1" 2026-10-08T00:00:00Z 61 61
	ba_ctx "$1" 2026-10-09T00:00:00Z 0.82.0 "$3"
	ba_land "$1" 2026-10-10T00:00:00Z 62
	ba_land "$1" 2026-10-12T00:00:00Z 63
	_bf_i=0
	while [ "$_bf_i" -lt "$2" ]; do
		_bf_i=$((_bf_i + 1))
		ba_hit "$1" "2026-10-1${_bf_i}T06:00:00Z" high
	done
	if [ -n "${4:-}" ]; then
		for h in 07 08; do ba_hit "$1" "2026-10-11T${h}:00:00Z" high 20261011T000000Z-2-0000dead; done
		ba_ev "$1" 2026-10-11T09:00:00Z run.end ",\"run\":\"20261011T000000Z-2-0000dead\",\"outcome\":\"stopped\",\"reason\":\"fixture\""
	fi
	ba_land "$1" 2026-10-15T00:00:00Z 70 70
	ba_ev "$1" 2026-10-21T00:00:00Z note ",\"subject\":\"pr:#1\",\"outcome\":\"candidate\",\"reason\":\"fixture\""
}
# The targets file sits under a directory whose name carries a single quote:
# the check reads it by path, and a checkout path is the operator's to name
# (review L-2).
mkdir -p "$SCRATCH/it's"
ba_targets="$SCRATCH/it's/ba-targets"
printf '%s\n' '61 Tier: implementer' '61 Targets: kind=finding.raise data.agent=security data.severity=high' \
	'70 targets:  kind=finding.raise data.agent=security' '9 Targets: kind=finding.raise' '62 stamp-exit 2' >"$ba_targets"
ba_run() {
	_br_span=$(printf '%s\n' "$2" | sed -e 's/<YYYY-MM-DD>/2026-10-11/g' -e 's|<targets-file>|"$BA_TF"|g')
	( cd "$ROOT" && BA_TF=$ba_targets TRACE_DIR="$1" TRACE_QUIET=1 sh -c "$_br_span" 2>/dev/null )
}
ba_drop="$SCRATCH/ba-drop.retro"
ba_model="$SCRATCH/ba-model.retro"
ba_kit="$SCRATCH/ba-kit.retro"
ba_fixture "$ba_drop" 1 m-one
ba_fixture "$ba_model" 1 m-two
ba_fixture "$ba_kit" 1 m-one
ba_ctx "$ba_kit" 2026-10-14T00:00:00Z 0.83.0 m-one
( cd "$ROOT" && TRACE_DIR="$ba_drop" TRACE_QUIET=1 sh "$TRACE" verify >/dev/null 2>&1 ) && pass "the before-and-after fixture is a trace verify accepts" ||
	fail "the before-and-after fixture does not verify — the spans would be read over a damaged trace"
if [ -n "$ba_list" ]; then
	bl=$(ba_run "$ba_drop" "$ba_list" | sort -n | tr '\n' ' ')
	[ "$bl" = "61 70 " ] && pass "process/R25: the listing names the tickets landed in the window or the one before it" ||
		fail "process/R25: the listing printed '$bl', not '61 70 '"
fi
if [ -n "$ba_check" ]; then
	ba_assert() {
		_ba_out=$(ba_run "$1" "$ba_check")
		printf '%s\n' "$_ba_out" | grep -qxF "$2" && pass "$3: '$2'" || fail "$3: expected '$2'; it printed: $(printf '%s' "$_ba_out" | tr '\n' ';')"
	}
	# Section 18's fixture holds two or three landed PRs a window, so each of
	# its repeats holds fewer than three: the eval gate reads it inconclusive
	# (process/R26). Section 22 holds the judged rows over a fixture whose
	# repeats are full.
	ba_assert "$ba_drop" 'ticket:#61 security/high: inconclusive — fewer than 3 landed PRs in a repeat; landed: operator' "process/R26: a repeat under three landed PRs is inconclusive"
	ba_assert "$ba_drop" 'ticket:#70 security: pending — its after window is still open; landed: operator' "process/R25, process/R141: a ticket whose after window has not closed waits, and says how it landed"
	ba_assert "$ba_model" 'ticket:#61 security/high: inconclusive — tier mapping changed; landed: operator' "process/R26: a changed tier mapping is inconclusive"
	ba_assert "$ba_kit" 'ticket:#61 security/high: inconclusive — kit version changed; landed: operator' "process/R26: a changed kit version is inconclusive"
	ba_assert "$ba_drop" 'ticket:#62: stamp not read — scripts/stamp.sh exit 2' "a refused stamp is named, never dropped (review M-2), read from a path with a quote in it"
	ba_run "$ba_drop" "$ba_check" | grep -q 'ticket:#9' && fail "the check judged a ticket landed before the window before" ||
		pass "…and judges no ticket landed before the window before"
fi
baprose=$(ba_sec | flat)
case "$ba_loop" in *'s=$(sh scripts/stamp.sh "$n"); rc=$?'*'echo "$n stamp-exit $rc"'*) pass "the stamp loop keeps the read's own status and writes a stamp-exit line" ;;
*) fail "the stamp loop does not keep scripts/stamp.sh's status as a stamp-exit line (review M-2)" ;;
esac
for needle in '`Targets:`' 'scripts/stamp.sh' 'equal window' 'per landed PR' 'inconclusive' 'stopped' '— no drop' 'names the ticket'; do
	case "$baprose" in *"$needle"*) pass "the before-and-after section says: $needle" ;; *) fail "the before-and-after section does not say: $needle" ;; esac
done
# R28, R144, RUN: the filing check over a fixture report. Every candidate
# block that edits something — a lens, a skill, a check or a policy — has its
# Edits:, Runs: and Targets: lines handed to the vocabulary checker before it
# is filed; a block with a missing or refused line moves to the report's
# observations, and a finding that edits nothing is left alone (#924).
r28fence=$(t_fence "$SKILL_ABS" holds 'file_candidates()')
[ -n "$r28fence" ] && pass "process/R144: SKILL.md carries the filing check as an sh fence defining file_candidates()" ||
	fail "process/R144: SKILL.md carries no sh fence defining file_candidates() — the filing check is prose nobody can run"
if [ -n "$r28fence" ]; then
	printf '%s\n' "$r28fence" >"$SCRATCH/r28-fence.sh"
	r28rep="$SCRATCH/r28-report.md"
	printf '%s\n' '# retro' '' '## Findings' '' \
		'Finding: the security lens misses unsafe-path findings' 'Edits: lens security' \
		'Runs: 20261011T000000Z-2-0000dead 20261012T000000Z-3-0000beef' 'Targets: kind=finding.raise data.agent=security' '' \
		'Finding: the pattern lens repeats itself' 'Edits: lens pattern' 'Targets: kind=finding.raise data.agent=pattern' '' \
		'Finding: /diagnose guesses first' 'Edits: skill diagnose' 'Runs: 20261013T000000Z-4-0000cafe' '' \
		'Finding: the self-host check misses a stale note' 'Edits: check self-host' 'Runs: 20261014T000000Z-5-0000f00d' '' \
		'Finding: the risk thresholds are loose' 'Edits: policy risk' 'Runs: 20261015T000000Z-6-0000abcd' 'Targets: kind=risk.judge outcome=disagreed' '' \
		'Finding: the docs read badly' 'Edits: prose readme' 'Runs: 20261016T000000Z-7-0000abcd' 'Targets: kind=feedback outcome=missed' '' \
		'Finding: the gate is slow' 'Edits: check gate' 'Runs: 2026-bad-id' 'Targets: kind=pr.iterate outcome=red' '' \
		'Finding: the lens is doubled' 'Edits: lens reuse' 'Edits: lens reuse' 'Targets: kind=finding.raise' '' \
		'Finding: the window reads odd' 'Runs: 20261017T000000Z-8-0000abcd' 'Targets: kind=' '' \
		'Finding: the price table is stale' 'Route: to-tickets' >"$r28rep"
	r28out=$(cd "$ROOT" && sh -c '. "$1"; file_candidates "$2"' sh "$SCRATCH/r28-fence.sh" "$r28rep" 2>/dev/null)
	for row in 'file: the security lens misses unsafe-path findings' 'file: the risk thresholds are loose' \
		'not filed: the pattern lens repeats itself' 'not filed: /diagnose guesses first' \
		'not filed: the self-host check misses a stale note' 'not filed: the docs read badly' 'not filed: the gate is slow' \
		'not filed: the lens is doubled' 'not filed: the window reads odd'; do
		printf '%s\n' "$r28out" | grep -qxF "$row" && pass "process/R28, process/R144: the filing check prints '$row'" ||
			fail "process/R28, process/R144: the filing check did not print '$row'; it printed: $(printf '%s' "$r28out" | tr '\n' ';')"
	done
	printf '%s\n' "$r28out" | grep -qF 'price table' && fail "process/R144: the filing check judged a finding that edits nothing" ||
		pass "process/R144: …and leaves a finding that edits nothing alone"
	# The report itself: the findings keep the filed blocks, bare; the refused
	# ones sit under the observations heading, quoted so no reader of bare
	# lines takes them for a candidate again.
	r28find=$(awk '/^## Observations/ { exit } { print }' "$r28rep")
	r28obs=$(awk '/^## Observations/ { on = 1 } on { print }' "$r28rep")
	printf '%s\n' "$r28find" | grep -qxF 'Edits: policy risk' && pass "process/R144: the complete policy candidate stays in the findings, filed" ||
		fail "process/R144: the complete policy candidate left the findings"
	printf '%s\n' "$r28find" | grep -qxF 'Edits: check self-host' && fail "process/R28: the check candidate with no Targets: line is still a bare block in the findings" ||
		pass "process/R28: the check candidate with no Targets: line is gone from the findings — nothing to file"
	printf '%s\n' "$r28obs" | grep -qF 'not filed: the self-host check misses a stale note' && pass "process/R144: the check candidate is listed under the report's observations" ||
		fail "process/R144: the report's observations do not list the check candidate missing Targets:; they read: $(printf '%s' "$r28obs" | tr '\n' ';')"
	printf '%s\n' "$r28obs" | grep -qxF '> Edits: check self-host' && pass "process/R144: …its lines kept, quoted" ||
		fail "process/R144: the observations do not keep the moved block's lines quoted"
	printf '%s\n' "$r28find" | grep -qxF 'Route: to-tickets' && pass "process/R144: the finding that edits nothing stays where it was" ||
		fail "process/R144: the filing check moved a finding that edits nothing"
	r28again=$(cd "$ROOT" && sh -c '. "$1"; file_candidates "$2"' sh "$SCRATCH/r28-fence.sh" "$r28rep" 2>/dev/null)
	[ "$(grep -c '^## Observations' "$r28rep")" = 1 ] && ! printf '%s\n' "$r28again" | grep -q '^not filed:' &&
		pass "process/R144: a second run moves nothing and opens no second observations heading" ||
		fail "process/R144: a second run moved blocks again or added a heading: $(printf '%s' "$r28again" | tr '\n' ';')"
fi
# R28, R144: what the procedure says about it.
r28=$(sed -n '/^## Procedure/,/^## Anti-patterns/p' "$SKILL_ABS" | flat)
for needle in 'the before-and-after section' 'by run id' '`Targets:` line' 'never filed without' 'a lens, a skill, a check or a policy' 'file_candidates'; do
	case "$r28" in *"$needle"*) pass "process/R28: SKILL.md says: $needle" ;; *) fail "process/R28: SKILL.md does not say: $needle" ;; esac
done
r144=$(awk '/^## The filing check$/ { on = 1; next } /^## / { on = 0 } on' "$SKILL_ABS" | flat)
for needle in 'scripts/vocab.sh' 'observations' 'whatever it edits'; do
	case "$r144" in *"$needle"*) pass "process/R144: the filing check section says: $needle" ;; *) fail "process/R144: the filing check section does not say: $needle" ;; esac
done

# ---------------------------------------------------------------------------
banner "19. Question 2 runs the outcome recorder, then prints each review area's earned record before the per-lens counts (process/R37, #875, #876)"
# ---------------------------------------------------------------------------
# PRD-06 slice 1 (ADR-0036): the record reader, `trace.sh record`, prints one
# row per review area of the lens-slice policy, and question 2 puts those rows
# in the report BEFORE its per-agent triage counts, which is where a reader
# compares what a lens raised with what happened after the merge. The span is
# RUN here over a fixture trace whose one landing is this checkout's HEAD.
q2_sec() { awk '/^## 2\. Review signal/ { on = 1; next } /^## / { on = 0 } on' "$SIDECAR_ABS"; }
q2rec=$(q2_sec | grep -o '`sh scripts/trace\.sh record`' | tr -d '`' | head -1)
[ -n "$q2rec" ] && pass "process/R37: question 2 runs the record reader, \`sh scripts/trace.sh record\`" ||
	fail "process/R37: question 2 carries no \`sh scripts/trace.sh record\` span"
q2_rec_at=$(q2_sec | grep -n 'sh scripts/trace\.sh record' | head -1 | cut -d: -f1)
q2_join_at=$(q2_sec | grep -n 'Join raise to triage' | head -1 | cut -d: -f1)
[ -n "$q2_rec_at" ] && [ -n "$q2_join_at" ] && [ "$q2_rec_at" -lt "$q2_join_at" ] &&
	pass "process/R37: the record comes before the per-lens triage counts in question 2" ||
	fail "process/R37: the record reader (line ${q2_rec_at:-none}) does not come before 'Join raise to triage' (line ${q2_join_at:-none})"
# #876: the outcome recorder runs first, so the record counts what it wrote.
q2out_cmd=$(q2_sec | grep -o '`sh scripts/trace\.sh outcomes`' | tr -d '`' | head -1)
q2_out_at=$(q2_sec | grep -n 'sh scripts/trace\.sh outcomes' | head -1 | cut -d: -f1)
[ -n "$q2out_cmd" ] && [ -n "$q2_rec_at" ] && [ "$q2_out_at" -lt "$q2_rec_at" ] &&
	pass "process/R37: question 2 runs the outcome recorder, \`sh scripts/trace.sh outcomes\`, before the record reader" ||
	fail "process/R37: question 2's outcome recorder (line ${q2_out_at:-none}) does not come before the record reader (line ${q2_rec_at:-none})"
q2prose=$(q2_sec | flat)
for needle in 'before the per-agent counts below' '`<area>: landings <n> of 20, in the fix window <w>, mistakes <m>`' '`missed <k> of <n>, miss rate <r>`' 'A ratio over nothing reads `n/a`' 'not cut to the window' 'a second run writes nothing' 'fixes inside the fix window and, where the repository holds a `.factory/` folder, failed factory QA are recorded' 'a failed QA it could not join to a landed PR' 'never a finding on their own'; do
	case "$q2prose" in *"$needle"*) pass "question 2 says: $needle" ;; *) fail "question 2 does not say: $needle" ;; esac
done
# #879: a failed factory QA is recorded now, so the caveat that it is not is gone.
case "$q2prose" in *'not recorded yet'*) fail "question 2 still says a failed factory QA is not recorded yet" ;; *) pass "question 2 no longer says a failed factory QA is not recorded yet" ;; esac
case "$(sed -n '/^2\. \*\*Review signal/,/^3\. /p' "$SKILL_ABS" | flat)" in
*'earned record first'*'sh scripts/trace.sh outcomes'*'sh scripts/trace.sh record'*) pass "SKILL.md's question 2 names the earned record first, the recorder then the reader" ;;
*) fail "SKILL.md's question 2 does not name the earned record first" ;;
esac
if [ -n "$q2rec" ]; then
	q2t="$SCRATCH/q2-record.retro"
	mkdir -p "$q2t/events"
	q2_head=$(git -C "$ROOT" rev-parse HEAD)
	printf '{"v":1,"ts":"2026-10-25T10:00:00Z","id":"20261025T100000Z-1-0000abcd","kind":"merge.land","subject":"pr:#1","outcome":"landed","reason":"fixture","data":{"merge_sha":"%s"}}\n' "$q2_head" >"$q2t/events/2026-10-25.jsonl"
	if [ -n "$q2out_cmd" ]; then
		q2rc=$( cd "$ROOT" && TRACE_DIR="$q2t" TRACE_QUIET=1 sh -c "$(t_trace_runnable "$q2out_cmd")" 2>/dev/null )
		[ "$q2rc" = 'trace: outcomes: 0 written' ] && pass "process/R37: question 2's recorder span runs, and a landing that is no revert writes nothing" ||
			fail "process/R37: question 2's recorder span printed: $q2rc"
	fi
	q2out=$( cd "$ROOT" && TRACE_DIR="$q2t" TRACE_QUIET=1 sh -c "$(t_trace_runnable "$q2rec")" 2>/dev/null )
	[ "$(printf '%s\n' "$q2out" | grep -c '^[a-z-]*: landings [0-9]* of 20, in the fix window [0-9]*, mistakes [0-9]*, missed [0-9]* of [0-9]*, miss rate [0-9n./a]*, held up [0-9]* of [0-9]*, ')" = 6 ] &&
		pass "process/R37: question 2's span prints one row per review area of the shipped lens-slice policy, six" ||
		fail "process/R37: question 2's span printed: $(printf '%s' "$q2out" | tr '\n' ';')"
fi

# ---------------------------------------------------------------------------
banner "20. Every join on a ticket takes a factory id beside an issue number (process/R242, #967)"
# ---------------------------------------------------------------------------
# A factory project names a ticket by its id, `ticket:T-90`, where an issue
# tracker's names it `ticket:#41` (ADR-0040). Each span QUESTIONS.md carries
# that joins or counts tickets RUNS here over one export holding both: the
# flow span, the before-and-after listing and check, and question 8's
# operator-verdict count. Each counts both tickets, once each, and names the
# factory one as written. The fixtures are raw day-file lines, as sections 17
# and 18 write theirs: the shipped trace policy names no factory prefix, and
# export reads what is on disk.
fx_flow="$SCRATCH/factory-flow.retro"
fl_ev "$fx_flow" 2026-10-01T09:00:00Z ticket.start 'ticket:#41' read '' toil
fl_ev "$fx_flow" 2026-10-01T10:00:00Z merge.land 'pr:#51' landed 'ticket:#41'
fl_ev "$fx_flow" 2026-10-02T09:00:00Z ticket.start 'ticket:T-90' read '' toil
fl_ev "$fx_flow" 2026-10-02T10:00:00Z ticket.start 'ticket:T-90' resumed '' toil
fl_ev "$fx_flow" 2026-10-02T10:15:00Z pr.open 'pr:#52' opened 'ticket:T-90 branch:feat/t-90-x'
fl_ev "$fx_flow" 2026-10-02T11:00:00Z pr.iterate 'pr:#52' green
fl_ev "$fx_flow" 2026-10-02T11:30:00Z merge.land 'pr:#52' landed 'ticket:T-90'
fl_ev "$fx_flow" 2026-10-03T09:00:00Z ticket.start 'ticket:T-91' read '' feature
fl_ev "$fx_flow" 2026-10-03T09:10:00Z pr.open 'pr:#53' opened 'ticket:T-91 branch:feat/t-91-y'
fl_ev "$fx_flow" 2026-10-03T10:00:00Z merge.land 'pr:#53' landed
if [ -n "$flspan" ]; then
	fxout=$(fl_run "$fx_flow")
	for row in 'landing pr:#51 ticket:#41 lead 1h00m wait n/a' 'landing pr:#52 ticket:T-90 lead 2h30m wait 0h30m' \
		'landing pr:#53 ticket:T-91 lead 1h00m wait n/a' 'toil: 2 of 3 landed'; do
		printf '%s\n' "$fxout" | grep -qxF "$row" && pass "process/R242: the flow span joins both spellings: '$row'" ||
			fail "process/R242: the flow span did not print '$row'; it printed: $(printf '%s' "$fxout" | tr '\n' ';')"
	done
fi
# Before and after: section 18's fixture, its ticket 61 a factory ticket, T-61.
fx_ba="$SCRATCH/factory-ba.retro"
mkdir -p "$fx_ba/events"
for f in "$ba_drop"/events/*.jsonl; do sed 's/"ticket:#61"/"ticket:T-61"/' "$f" >"$fx_ba/events/${f##*/}"; done
fx_tf="$SCRATCH/factory-ba-targets"
printf '%s\n' 'T-61 Tier: implementer' 'T-61 Targets: kind=finding.raise data.agent=security data.severity=high' \
	'70 targets:  kind=finding.raise data.agent=security' 'T-62 stamp-exit 2' >"$fx_tf"
fx_ba_run() {
	_fb_span=$(printf '%s\n' "$1" | sed -e 's/<YYYY-MM-DD>/2026-10-11/g' -e 's|<targets-file>|"$BA_TF"|g')
	( cd "$ROOT" && BA_TF=$fx_tf TRACE_DIR="$fx_ba" TRACE_QUIET=1 sh -c "$_fb_span" 2>/dev/null )
}
if [ -n "$ba_list" ]; then
	fxl=$(fx_ba_run "$ba_list" | sort | tr '\n' ' ')
	[ "$fxl" = "70 T-61 " ] && pass "process/R242: the listing names a factory ticket by its id beside an issue's number" ||
		fail "process/R242: the listing printed '$fxl', not '70 T-61 '"
fi
if [ -n "$ba_check" ]; then
	fxc=$(fx_ba_run "$ba_check")
	for row in 'ticket:T-61 security/high: inconclusive — fewer than 3 landed PRs in a repeat; landed: operator' 'ticket:#70 security: pending — its after window is still open; landed: operator' \
		'ticket:T-62: stamp not read — scripts/stamp.sh exit 2'; do
		printf '%s\n' "$fxc" | grep -qxF "$row" && pass "process/R242: the before-and-after check prints '$row'" ||
			fail "process/R242: the before-and-after check did not print '$row'; it printed: $(printf '%s' "$fxc" | tr '\n' ';')"
	done
fi
# Question 8's operator-verdict count: a factory ticket overridden on both of
# its writes is one override, as an issue's is — the latest write per subject.
fx_q8="$SCRATCH/factory-q8.retro"
for w in '#41' 'T-90' 'T-90'; do
	ba_ev "$fx_q8" 2026-10-02T09:00:00Z ticket.write ",\"subject\":\"ticket:$w\",\"tier\":\"planner\",\"outcome\":\"written\",\"reason\":\"fixture\",\"data\":{\"tier_proposed\":\"implementer\",\"confidence\":\"low\"}"
done
if [ -n "$v8" ]; then
	[ "$(vcount "$fx_q8" "$v8")" = 2 ] && pass "process/R242: question 8 counts an issue's override and a factory ticket's, once each" ||
		fail "process/R242: question 8's span printed '$(vcount "$fx_q8" "$v8")' over one issue and one factory ticket overridden, not 2"
fi
# The joins' prose names both spellings, and a factory ticket counts once.
case "$(sed -n '1,/^## 1\./p' "$SIDECAR_ABS" | flat)" in
*'`ticket:T-<digits>`'*'counted once'*) pass "process/R242: QUESTIONS.md's joins name a factory ticket's subject, counted once" ;;
*) fail "process/R242: QUESTIONS.md's opening joins do not name \`ticket:T-<digits>\` and say it is counted once" ;;
esac
case "$(sed -n '/^## Procedure/,/^## Routing/p' "$SKILL_ABS" | flat)" in
*'`ticket:T-<digits>`'*) pass "process/R242: SKILL.md's export step joins on a factory ticket's subject too" ;;
*) fail "process/R242: SKILL.md's export step names no \`ticket:T-<digits>\` join" ;;
esac


# ---------------------------------------------------------------------------
banner "21. Question 8 counts the risk rule's disagreements with the planner (process/R66, R67, #912)"
# ---------------------------------------------------------------------------
# The risk rule records one `risk.judge` per PR and head (ADR-0045): the
# planner's risk, the rule's, the unlearned areas and the switch. Question 8
# carries a span over the export that counts the latest per PR as agreed or
# disagreed, splits the disagreements by the side that raised the risk, its
# reason and the review area, and leaves a tripped switch's verdicts out,
# saying how many (UC5). It RUNS here over a fixture trace whose counts are
# UC5's, over twelve PRs: agreed 7, disagreed 4, tripped 1 — among them a
# PR judged twice (the latest counts) and one whose earlier verdict was
# tripped, and a tripped verdict's area that must reach no count.
rspan=$(sec_of 8 | grep -o '`sh scripts/trace\.sh export[^`]*risk\\\.judge[^`]*`' | tr -d '`' | head -1)
[ -n "$rspan" ] && pass "question 8 carries a span over the export that reads risk.judge" ||
	fail "question 8 carries no \`sh scripts/trace.sh export … risk\\.judge …\` span counting the risk rule's disagreements (process/R66)"
rj_n=0
rj() { # <trace dir> <pr> <outcome> <planner> <rule> <unlearned> <switch>
	rj_n=$((rj_n + 1))
	_rj_u=
	[ -n "$6" ] && _rj_u=",\"unlearned\":\"$6\""
	mkdir -p "$1/events"
	printf '{"v":1,"ts":"2026-10-20T10:%02d:00Z","id":"20261020T10%02d00Z-%d-0000abcd","kind":"risk.judge","subject":"pr:#%s","outcome":"%s","data":{"head":"%040d","planner":"%s","rule":"%s","effective":"high","switch":"%s"%s}}\n' \
		"$rj_n" "$rj_n" "$rj_n" "$2" "$3" "$rj_n" "$4" "$5" "$7" "$_rj_u" >>"$1/events/2026-10-20.jsonl"
}
rj_run() { ( cd "$ROOT" && TRACE_DIR="$1" TRACE_QUIET=1 sh -c "$(t_trace_runnable "$rspan")" 2>/dev/null ); }
rk="$SCRATCH/risk.retro"
# PR 1 disagreed first, then agreed at a later head: the latest counts.
rj "$rk" 1 disagreed low 'high unlearned' security on
rj "$rk" 1 agreed low low '' on
for p in 2 3 4 5 6; do rj "$rk" "$p" agreed low low '' on; done
rj "$rk" 7 agreed 'high security' 'high unlearned' security on
rj "$rk" 8 disagreed low 'high unlearned' security on
# PR 9 was tripped once, and judged again with the switch on.
rj "$rk" 9 agreed low 'high unlearned' security tripped
rj "$rk" 9 disagreed low 'high unlearned' security on
rj "$rk" 10 disagreed low 'high outward' '' on
rj "$rk" 11 disagreed 'high security' low '' on
# PR 12's verdict was tripped: left out of every count, and counted apart.
rj "$rk" 12 disagreed low 'high unlearned' pattern tripped
if [ -n "$rspan" ]; then
	rout=$(rj_run "$rk")
	for row in 'agreed 7' 'disagreed 4: rule raised 3 (unlearned 2: security 2; outward 1), planner raised 1 (security 1)' \
		'tripped 1, left out' 'disagreement rate 4 of 11 36 %'; do
		printf '%s\n' "$rout" | grep -qxF "$row" && pass "process/R66, R67: the risk span prints '$row'" ||
			fail "process/R66, R67: the risk span did not print '$row' over the fixture; it printed: $(printf '%s' "$rout" | tr '\n' ';')"
	done
	printf '%s\n' "$rout" | grep -q pattern && fail "process/R67: the risk span counts a tripped verdict's area" ||
		pass "process/R67: …and a tripped verdict's area reaches no count"
fi
# A small window, and trace text that is no declared reason or area: the
# rate is replaced by the words, and neither value names a row.
rs="$SCRATCH/risk-small.retro"
rj "$rs" 1 disagreed low 'high bogus' "x-not-an-area" on
rj "$rs" 2 disagreed 'high invented' low '' on
if [ -n "$rspan" ]; then
	rout=$(rj_run "$rs")
	for row in 'agreed 0' 'disagreed 2: rule raised 1 (undeclared 1: undeclared 1), planner raised 1 (undeclared 1)' \
		'tripped 0, left out' 'disagreement rate 2 of 2 too few to rate'; do
		printf '%s\n' "$rout" | grep -qxF "$row" && pass "process/R66: over a small window the risk span prints '$row'" ||
			fail "process/R66: over a small window the risk span did not print '$row'; it printed: $(printf '%s' "$rout" | tr '\n' ';')"
	done
	printf '%s\n' "$rout" | grep -qE 'bogus|invented|x-not-an-area' && fail "the risk span names a row by trace text" ||
		pass "…and names no row by trace text: an undeclared reason or area prints \`undeclared\`"
fi
# The quiz override per Risk-confidence, read like the label's, and the
# operator-verdict count that retires the question counts a risk override.
for needle in '`data.risk_proposed`' '`data.risk_confidence`' 'per `Risk-confidence`' '`data.switch=tripped`' 'which side raised'; do
	sec_of 8 | flat | grep -qF "$needle" && pass "question 8 names: $needle" || fail "question 8 does not name '$needle' (process/R66, R67)"
done
rv="$SCRATCH/risk-override.retro"
ba_ev "$rv" 2026-10-02T09:00:00Z ticket.write ',"subject":"ticket:#5","tier":"implementer","outcome":"stamped","reason":"fixture","data":{"tier_proposed":"implementer","risk":"high security","risk_proposed":"low","risk_confidence":"low"}'
if [ -n "$v8" ]; then
	[ "$(vcount "$rv" "$v8")" = 1 ] && pass "process/R66: question 8's operator-verdict count counts a risk override at the quiz" ||
		fail "question 8's operator-verdict span printed '$(vcount "$rv" "$v8")' over one risk override, not 1"
fi

# ---------------------------------------------------------------------------
banner "22. Each loop ticket is judged against noise: three repeats a side, a drop beyond the pooled SD (process/R25-R27, R140-R142, R158-R160, #923)"
# ---------------------------------------------------------------------------
# PRD-11 slice 1 (ADR-0048). A loop ticket is any landed ticket whose stamp
# carries a Targets: line. The check splits the window before its landing,
# and an equal window after, into three equal consecutive repeats, and
# prints the query's matches per landed PR in each of the six, each side's
# mean and the pooled SD; it reads the row drop, within noise or no drop,
# ends it with how the ticket landed, prints `loop closed:` for a drop not
# yet closed, and ends with one count line. Then the close span records the
# note, and the measures span prints the wave's two summed measures. All
# three RUN here over fixture traces.
#
# The window is 2026-10-11 to the trace's last event, 2026-10-20: nine days.
# Ticket 950 landed on 2026-10-05, so its repeats are three days each:
# [09-26, 09-29) [09-29, 10-02) [10-02, 10-05) before, and (10-05, 10-08]
# (10-08, 10-11] (10-11, 10-14] after. Ticket 951 landed on 10-15 and waits.
lp_check="$ba_check"
lp_close=$(ba_sec | grep -o '`sed -n .s/^loop closed: [^`]*`' | tr -d '`' | head -1)
lp_meas=$(ba_sec | grep -o '`sh scripts/trace\.sh export --csv | awk[^`]*`' | tr -d '`' | head -1)
[ -n "$lp_close" ] && pass "process/R140: the before-and-after section carries the close span, reading the check's \`loop closed:\` lines" ||
	fail "process/R140: the before-and-after section carries no \`sed -n 's/^loop closed: …\` span recording the closed note"
[ -n "$lp_meas" ] && pass "process/R158: the before-and-after section carries the measures span over the priced export" ||
	fail "process/R158: the before-and-after section carries no \`sh scripts/trace.sh export --csv | awk …\` span for the summed measures"
# lp_repeat <dir> <first day> <landed PRs> <hits> <pr base> — one repeat:
# its landed PRs on its first day, its hits on the next. A hit is the triage
# of the self-host check, the query ticket 950 names.
lp_repeat() {
	_lr_i=0
	while [ "$_lr_i" -lt "$3" ]; do
		_lr_i=$((_lr_i + 1))
		ba_land "$1" "$2T$(printf '%02d' "$_lr_i"):00:00Z" "$(($5 + _lr_i))"
	done
	_lr_i=0
	_lr_next=$(printf '%s\n' "$2" | awk -F- '{ printf "%s-%s-%02d", $1, $2, $3 + 1 }')
	while [ "$_lr_i" -lt "$4" ]; do
		_lr_i=$((_lr_i + 1))
		ba_ev "$1" "${_lr_next}T$(printf '%02d' "$_lr_i"):00:00Z" finding.triage ",\"subject\":\"pr:#1\"${6:+,\"run\":\"$6\"},\"outcome\":\"accepted\",\"reason\":\"fixture\",\"data\":{\"source\":\"check\",\"id\":\"Kit-CI-self-host\"}"
	done
}
# lp_fixture <dir> "<before hits ×3>" "<after hits ×3>" <lane|operator> ["<landed PRs ×6>"]
lp_fixture() {
	set -- "$1" "$2" "$3" "$4" "${5:-10 10 10 10 10 10}"
	ba_ctx "$1" 2026-09-26T12:00:00Z 0.118.0 m-one
	ba_ctx "$1" 2026-10-06T12:00:00Z 0.118.0 m-one
	_lf_days='2026-09-26 2026-09-29 2026-10-02 2026-10-05 2026-10-08 2026-10-11'
	_lf_hits="$2 $3"
	_lf_prs=$5
	_lf_g=0
	for _lf_d in $_lf_days; do
		_lf_g=$((_lf_g + 1))
		_lf_h=$(printf '%s\n' "$_lf_hits" | awk -v g="$_lf_g" '{ print $g }')
		_lf_p=$(printf '%s\n' "$_lf_prs" | awk -v g="$_lf_g" '{ print $g }')
		lp_repeat "$1" "$_lf_d" "$_lf_p" "$_lf_h" "$((1000 + _lf_g * 100))"
	done
	if [ "$4" = lane ]; then
		ba_ev "$1" 2026-10-05T00:00:00Z merge.land ',"subject":"pr:#900","related":"ticket:#950","outcome":"landed","reason":"fixture","data":{"via":"lane"}'
	else
		ba_land "$1" 2026-10-05T00:00:00Z 900 950
	fi
	ba_land "$1" 2026-10-15T00:00:00Z 901 951
	ba_ev "$1" 2026-10-20T00:00:00Z note ",\"subject\":\"pr:#1\",\"outcome\":\"candidate\",\"reason\":\"fixture\""
}
lp_tf="$SCRATCH/lp-targets"
printf '%s\n' '950 Tier: implementer' '950 Targets: kind=finding.triage data.id=Kit-CI-self-host' \
	'951 Targets: kind=finding.triage data.id=Kit-CI-self-host' >"$lp_tf"
lp_run() { # <dir> <span>
	_lp_span=$(printf '%s\n' "$2" | sed -e 's/<YYYY-MM-DD>/2026-10-11/g' -e 's|<targets-file>|"$BA_TF"|g' \
		-e 's|<the check'"'"'s output>|"$LP_OUT"|g' -e 's/<YYYYMMDDTHHMMSSZ>/20261020T000000Z/g')
	( cd "$ROOT" && BA_TF=$lp_tf LP_OUT="${3:-}" TRACE_DIR="$1" TRACE_QUIET=1 sh -c "$_lp_span" 2>/dev/null )
}
lp_drop="$SCRATCH/lp-drop.retro"
lp_noise="$SCRATCH/lp-noise.retro"
lp_flat="$SCRATCH/lp-flat.retro"
lp_thin="$SCRATCH/lp-thin.retro"
lp_stop="$SCRATCH/lp-stop.retro"
lp_fixture "$lp_drop" '5 4 6' '1 2 0' lane
lp_fixture "$lp_noise" '5 1 9' '3 0 6' operator
lp_fixture "$lp_flat" '5 4 6' '5 4 6' operator
lp_fixture "$lp_thin" '5 4 6' '1 2 0' operator '10 2 10 10 10 10'
# A stopped run's hits are left out: two more in the second after repeat,
# under a run that ended stopped, leave the drop row as it was.
lp_fixture "$lp_stop" '5 4 6' '1 2 0' lane
lp_repeat "$lp_stop" 2026-10-08 0 2 0 20261008T000000Z-9-0000dead
ba_ev "$lp_stop" 2026-10-09T12:00:00Z run.end ',"run":"20261008T000000Z-9-0000dead","outcome":"stopped","reason":"fixture"'
( cd "$ROOT" && TRACE_DIR="$lp_drop" TRACE_QUIET=1 sh "$TRACE" verify >/dev/null 2>&1 ) && pass "the loop-ticket fixture is a trace verify accepts" ||
	fail "the loop-ticket fixture does not verify — the spans would be read over a damaged trace"
lp_row='ticket:#950 Kit-CI-self-host: 0.50 0.40 0.60 → 0.10 0.20 0.00 per PR; mean 0.50 → 0.10, pooled SD 0.10 — drop; landed: lane'
lp_has() { # <output> <line> <message>
	printf '%s\n' "$1" | grep -qxF "$2" && pass "$3: '$2'" || fail "$3: expected '$2'; it printed: $(printf '%s' "$1" | tr '\n' ';')"
}
if [ -n "$lp_check" ]; then
	lp_out=$(lp_run "$lp_drop" "$lp_check")
	lp_has "$lp_out" "$lp_row" "process/R25, process/R27, process/R141: a drop beyond the pooled SD, three repeats a side, landed through the lane"
	lp_has "$lp_out" 'loop closed: ticket:#950' "process/R140: a drop not yet closed is named for the close span"
	lp_has "$lp_out" 'ticket:#951 Kit-CI-self-host: pending — its after window is still open; landed: operator' "process/R141: a pending row ends with how it landed"
	lp_has "$lp_out" 'loop tickets: drop 1, within noise 0, no drop 0, inconclusive 0, pending 1; via lane 1' "process/R142: the section ends with the count line"
	[ "$(printf '%s\n' "$lp_out" | sed -n '$p')" = 'loop tickets: drop 1, within noise 0, no drop 0, inconclusive 0, pending 1; via lane 1' ] &&
		pass "process/R142: …and the count line is the check's last" || fail "process/R142: the check's last line is not its count line: $(printf '%s\n' "$lp_out" | sed -n '$p')"
	lp_out=$(lp_run "$lp_noise" "$lp_check")
	lp_has "$lp_out" 'ticket:#950 Kit-CI-self-host: 0.50 0.10 0.90 → 0.30 0.00 0.60 per PR; mean 0.50 → 0.30, pooled SD 0.35 — within noise; landed: operator' \
		"process/R27: a drop under the pooled SD is within noise"
	printf '%s\n' "$lp_out" | grep -q '^loop closed:' && fail "process/R140: a within-noise row closed the loop" || pass "process/R140: …and closes no loop"
	lp_has "$lp_out" 'loop tickets: drop 0, within noise 1, no drop 0, inconclusive 0, pending 1; via lane 0' "process/R142: the count line counts within noise"
	lp_out=$(lp_run "$lp_flat" "$lp_check")
	lp_has "$lp_out" 'ticket:#950 Kit-CI-self-host: 0.50 0.40 0.60 → 0.50 0.40 0.60 per PR; mean 0.50 → 0.50, pooled SD 0.10 — no drop; landed: operator' \
		"process/R27: equal means read no drop, the row a finding names"
	lp_has "$lp_out" 'loop tickets: drop 0, within noise 0, no drop 1, inconclusive 0, pending 1; via lane 0' "process/R142: the count line counts no drop"
	lp_out=$(lp_run "$lp_thin" "$lp_check")
	lp_has "$lp_out" 'ticket:#950 Kit-CI-self-host: inconclusive — fewer than 3 landed PRs in a repeat; landed: operator' "process/R26: a repeat holding 2 landed PRs is inconclusive"
	lp_has "$lp_out" 'loop tickets: drop 0, within noise 0, no drop 0, inconclusive 1, pending 1; via lane 0' "process/R142: the count line counts inconclusive"
	lp_out=$(lp_run "$lp_stop" "$lp_check")
	lp_has "$lp_out" "$lp_row" "process/R26: a stopped run's hits are left out of every repeat"
fi
# process/R140, RUN: the close span records one closed note from the check's
# output, and a second retro over the same trace records none.
if [ -n "$lp_check" ] && [ -n "$lp_close" ]; then
	lp_o1="$SCRATCH/lp-check-1.txt"
	lp_run "$lp_drop" "$lp_check" >"$lp_o1"
	lp_run "$lp_drop" "$lp_close" "$lp_o1" >/dev/null
	# The note is stamped now, which would stretch this fixture's window to
	# today; it is moved back to just before the window's last event, so the
	# second retro reads the same window and the same drop row.
	for _lp_f in "$lp_drop"/events/*.jsonl; do
		case "$_lp_f" in */2026-09-* | */2026-10-*) ;; *)
			grep '"kind":"note"' "$_lp_f" | sed 's/"ts":"[^"]*"/"ts":"2026-10-19T23:59:00Z"/' >>"$lp_drop/events/2026-10-19.jsonl"
			rm -f "$_lp_f" ;;
		esac
	done
	lp_notes() { cat "$lp_drop"/events/*.jsonl | grep '"kind":"note"' | grep '"outcome":"closed"' | grep -c '"related":"ticket:#950"'; }
	[ "$(lp_notes)" = 1 ] && pass "process/R140: the close span records one note outcome=closed naming the ticket" ||
		fail "process/R140: the close span recorded $(lp_notes) closed notes naming ticket:#950, not 1"
	cat "$lp_drop"/events/*.jsonl | grep '"kind":"note"' | grep '"outcome":"closed"' | grep -q '"question":"before-after"' &&
		pass "process/R140: …marked data.question=before-after, so a finding's closed note is not a loop's" ||
		fail "process/R140: the closed note carries no data.question=before-after"
	lp_o2="$SCRATCH/lp-check-2.txt"
	lp_run "$lp_drop" "$lp_check" >"$lp_o2"
	grep -q '^loop closed:' "$lp_o2" && fail "process/R140: the second check names a loop the trace already closed" ||
		pass "process/R140: a second check names no loop the trace already closed"
	grep -qxF "$lp_row" "$lp_o2" && pass "process/R140: …and still prints the drop row" || fail "process/R140: the second check lost the drop row; it printed: $(tr '\n' ';' <"$lp_o2")"
	lp_run "$lp_drop" "$lp_close" "$lp_o2" >/dev/null
	[ "$(lp_notes)" = 1 ] && pass "process/R140: a second retro records no second closed note" ||
		fail "process/R140: a second retro left $(lp_notes) closed notes naming ticket:#950, not 1"
fi
# process/R158, R159, RUN: the summed measures over a fixture wave. Prices
# are the policy's (TRACE_PRICE_M1: 3 USD per million input tokens); every
# ticket lands two days or more after its /implement run ended, so a
# wall-clock run to the landing would read in days. Ticket 81: a 1h run, 3
# USD under it and 3 under a run beneath it. 82: 2h, its tokens on the stop
# of the agent that ran /implement, filed under no run. 83: 3h, 9 USD. 84:
# landed, no /implement run. 85: 4h, its tokens on an unpriced model. 86: a
# run with no run.end. 79: landed before the window, not counted.
lm="$SCRATCH/measures.retro"
mkdir -p "$lm"
printf "TRACE_DIR='%s'\nTRACE_PRICE_M1='3,15,3.75,0.30'\n" "$lm/t" >"$lm/policy.sh"
lm_run() { # <ticket> <start ts> <end ts or -> <run>
	ba_ev "$lm/t" "$2" run.start ",\"skill\":\"implement\",\"subject\":\"ticket:#$1\",\"run\":\"$4\",\"data\":{\"kit\":\"0.118.0\"}"
	[ "$3" = - ] || ba_ev "$lm/t" "$3" run.end ",\"run\":\"$4\",\"outcome\":\"ok\",\"reason\":\"fixture\""
}
lm_stop() { # <ts> <model> <tok_in> <run|-> [ticket]
	_ls_r=
	[ "$4" = - ] || _ls_r=",\"run\":\"$4\""
	ba_ev "$lm/t" "$1" agent.stop ",\"skill\":\"implement\",\"subject\":\"agent:a1\"${5:+,\"related\":\"ticket:#$5\"}$_ls_r,\"model\":\"$2\",\"tok_in\":$3"
}
lm_run 81 2026-10-12T10:00:00Z 2026-10-12T11:00:00Z 20261012T100000Z-81-0000aaaa
lm_stop 2026-10-12T10:30:00Z m1 1000000 20261012T100000Z-81-0000aaaa
ba_ev "$lm/t" 2026-10-12T10:40:00Z run.start ",\"skill\":\"review-pr\",\"subject\":\"pr:#181\",\"run\":\"20261012T104000Z-81-0000bbbb\",\"parent\":\"20261012T100000Z-81-0000aaaa\",\"data\":{\"kit\":\"0.118.0\"}"
lm_stop 2026-10-12T10:50:00Z m1 1000000 20261012T104000Z-81-0000bbbb
ba_land "$lm/t" 2026-10-14T10:00:00Z 181 81
lm_run 82 2026-10-13T10:00:00Z 2026-10-13T12:00:00Z 20261013T100000Z-82-0000aaaa
lm_stop 2026-10-13T12:05:00Z m1 500000 - 82
ba_land "$lm/t" 2026-10-16T10:00:00Z 182 82
lm_run 83 2026-10-13T10:00:00Z 2026-10-13T13:00:00Z 20261013T100000Z-83-0000aaaa
lm_stop 2026-10-13T11:00:00Z m1 3000000 20261013T100000Z-83-0000aaaa
ba_land "$lm/t" 2026-10-18T10:00:00Z 183 83
ba_land "$lm/t" 2026-10-18T11:00:00Z 184 84
lm_run 85 2026-10-14T10:00:00Z 2026-10-14T14:00:00Z 20261014T100000Z-85-0000aaaa
lm_stop 2026-10-14T11:00:00Z m-unpriced 1000 20261014T100000Z-85-0000aaaa
ba_land "$lm/t" 2026-10-19T10:00:00Z 185 85
lm_run 86 2026-10-15T10:00:00Z - 20261015T100000Z-86-0000aaaa
ba_land "$lm/t" 2026-10-19T11:00:00Z 186 86
lm_run 79 2026-10-01T10:00:00Z 2026-10-01T10:10:00Z 20261001T100000Z-79-0000aaaa
ba_land "$lm/t" 2026-10-02T10:00:00Z 179 79
lm_line='summed measures over 6 landed tickets: median priced tokens 6.00 USD over 3 (left out: no /implement run 1, no run.end 1, unpriced 1); median agent wall-clock 2h00m over 4 (left out: no /implement run 1, no run.end 1)'
if [ -n "$lp_meas" ]; then
	_lm_span=$(printf '%s\n' "$lp_meas" | sed -e 's/<YYYY-MM-DD>/2026-10-11/g')
	lm_out=$( cd "$ROOT" && TRACE_CONFIG="$lm/policy.sh" TRACE_QUIET=1 sh -c "$_lm_span" 2>/dev/null )
	lp_has "$lm_out" "$lm_line" "process/R158, process/R159: the measures span prints both medians on one line, each on its own, the left-out tickets counted"
	[ "$(printf '%s\n' "$lm_out" | grep -c .)" = 1 ] && pass "process/R159: …and prints that one line only" ||
		fail "process/R159: the measures span printed $(printf '%s\n' "$lm_out" | grep -c .) lines, not 1"
fi
# process/R160: no line of the section's spans prints an operator wait or a
# score that combines the measures.
lp_all="$(lp_run "$lp_drop" "$lp_check")
${lm_out:-}"
printf '%s\n' "$lp_all" | grep -iqE 'wait|approv|review time|QA|score|combined' &&
	fail "process/R160: the section printed an operator wait or a combined score: $(printf '%s\n' "$lp_all" | grep -iE 'wait|approv|review time|QA|score|combined')" ||
	pass "process/R160: no line of the section prints an operator wait or a combined score"
# The prose: SKILL.md's section and QUESTIONS.md's say what the spans do.
lp_sk=$(awk '/^## The before-and-after section/ { on = 1; next } /^## / { on = 0 } on' "$SKILL_ABS" | flat)
for needle in 'loop ticket' 'three equal consecutive repeats' 'pooled SD' 'within noise' 'landed: lane' 'loop closed' 'priced tokens' 'agent wall-clock' 'never one score' 'no operator wait'; do
	case "$lp_sk" in *"$needle"*) pass "process/R25-R27, R140-R142, R158-R160: SKILL.md's before-and-after section says: $needle" ;;
	*) fail "SKILL.md's before-and-after section does not say: $needle" ;; esac
done
for needle in '**loop ticket**' '**repeat**' '**pooled SD**' 'divisor 2' '`drop`' '`within noise`' '`no drop`' 'compared unrounded' 'two decimals' \
	'`landed: lane`' '`landed: operator`' '**loop closed**' '`note outcome=closed`' 'data.question=before-after' '**priced tokens**' '**agent wall-clock**' \
	'never to the ticket'"'"'s `merge.land`' 'no operator wait' 'reported, never a finding'; do
	case "$baprose" in *"$needle"*) pass "QUESTIONS.md's before-and-after section says: $needle" ;; *) fail "QUESTIONS.md's before-and-after section does not say: $needle" ;; esac
done
# The decision record: one new record defines the loop ticket and the eval
# gate, and amends what PRD-11 §8 names, as a new record; the index row says so.
lp_adr=$(grep -l '^# ADR-[0-9]*: .*loop ticket' "$ROOT"/docs/adr/[0-9]*.md 2>/dev/null | head -1)
if [ -n "$lp_adr" ]; then
	pass "a decision record defines the loop ticket: $(basename "$lp_adr")"
	for needle in 'amends ADR-0024 clause 7' 'ADR-0036' 'ADR-0037' 'loop ticket' 'pooled SD' 'not D-08' 'surface' '`Edits:`' '`Runs:`' '`ruling`' \
		'ruling recorder' 'candidate block' 'priced tokens' 'agent wall-clock' 'never one score' 'data.question=before-after'; do
		tr '\n' ' ' <"$lp_adr" | sed 's/  */ /g' | grep -qF "$needle" && pass "…and it says: $needle" || fail "the loop-ticket record lacks: $needle"
	done
	lp_row_ix=$(grep -F "($(basename "$lp_adr"))" "$ROOT/docs/adr/INDEX.md")
	printf '%s\n' "$lp_row_ix" | grep -qF 'amends ADR-0024 clause 7' && printf '%s\n' "$lp_row_ix" | grep -qF 'ADR-0036' &&
		printf '%s\n' "$lp_row_ix" | grep -qF 'ADR-0037' &&
		pass "the decision index row for the loop-ticket record names what it amends" ||
		fail "the index row for $(basename "$lp_adr") does not name ADR-0024 clause 7, ADR-0036 and ADR-0037: $lp_row_ix"
else
	fail "no decision record titled with the loop ticket under docs/adr/"
fi
for g in 'Loop ticket' 'Repeat' 'Pooled SD' 'Loop closed' 'Priced tokens' 'Agent wall-clock'; do
	grep -q "^- \*\*$g\*\* —" "$ROOT/docs/domain-glossary.md" && pass "the glossary defines $g" || fail "the glossary has no $g entry"
done

# ---------------------------------------------------------------------------
banner "23. Questions 6 and 7 read the low-risk lane: its landings, holds by token, escapes by outcome, and its feedback apart (process/R83, R84, #921)"
# ---------------------------------------------------------------------------
# PRD-10 slice 5 (ADR-0047, ADR-0049). The lane records a landing as
# merge.land outcome=landed data.via=lane, a hold as merge.land
# outcome=skipped data.via=lane data.hold=<token>, an escape as lane.escape
# by outcome, and its feedback as unasked with data.by=lane. Question 6
# carries a span that prints UC5's one line; question 7 a span that counts
# feedback by data.by, the lane's apart. Both RUN here over fixture traces.
#
# The window opens 2026-10-11. Fourteen PRs: 1-8 landed by the lane (8 held
# for risk first, at an earlier head: it counts landed only); 9-12 held for
# risk (9 held for path first: the latest hold counts; 12 then landed by the
# operator: still the lane's hold); 13 held for path, 14 for check-table.
# Never counted: an operator landing, a train landing, and a lane hold and a
# lane landing before the window.
ln_span=$(sec_of 6 | grep -o '`sh scripts/trace\.sh export[^`]*lane\\\.escape[^`]*`' | tr -d '`' | head -1)
[ -n "$ln_span" ] && pass "process/R83: question 6 carries a span over the export that reads the lane's merge.land and lane.escape" ||
	fail "process/R83: question 6 carries no \`sh scripts/trace.sh export … lane\\.escape …\` span counting the lane"
fb_span=$(sec_of 7 | grep -o '`sh scripts/trace\.sh export[^`]*feedback by: [^`]*`' | tr -d '`' | head -1)
[ -n "$fb_span" ] && pass "process/R84: question 7 carries a span that counts feedback by data.by" ||
	fail "process/R84: question 7 carries no \`sh scripts/trace.sh export … feedback by: …\` span"
ln_run() { # <dir> <span>
	_ln_span=$(printf '%s\n' "$2" | sed -e 's/<YYYY-MM-DD>/2026-10-11/g' -e 's/ *|| *:$//')
	( cd "$ROOT" && TRACE_DIR="$1" TRACE_QUIET=1 sh -c "$_ln_span" 2>/dev/null )
}
# ln_land <dir> <ts> <pr> [via] — a landing, the lane's when via says so.
ln_land() {
	_ll_d=
	[ -n "${4:-}" ] && _ll_d=",\"data\":{\"via\":\"$4\"}"
	ba_ev "$1" "$2" merge.land ",\"subject\":\"pr:#$3\",\"outcome\":\"landed\",\"reason\":\"fixture\"$_ll_d"
}
# ln_hold <dir> <ts> <pr> <token> — one lane hold.
ln_hold() { ba_ev "$1" "$2" merge.land ",\"subject\":\"pr:#$3\",\"outcome\":\"skipped\",\"reason\":\"fixture\",\"data\":{\"via\":\"lane\",\"hold\":\"$4\",\"head\":\"$(printf '%040d' "$ba_n")\"}"; }
ln_wave() { # <dir>
	ln_hold "$1" 2026-10-01T10:00:00Z 17 risk
	ln_land "$1" 2026-10-01T11:00:00Z 18 lane
	ln_hold "$1" 2026-10-12T09:00:00Z 8 risk
	ln_hold "$1" 2026-10-12T09:30:00Z 9 path
	for p in 1 2 3 4 5 6 7 8; do ln_land "$1" "2026-10-13T1${p}:00:00Z" "$p" lane; done
	for p in 9 10 11 12; do ln_hold "$1" "2026-10-14T$(printf %02d "$p"):00:00Z" "$p" risk; done
	ln_land "$1" 2026-10-15T10:00:00Z 12
	ln_hold "$1" 2026-10-15T11:00:00Z 13 path
	ln_hold "$1" 2026-10-15T12:00:00Z 14 check-table
	ln_land "$1" 2026-10-16T10:00:00Z 15
	ln_land "$1" 2026-10-16T11:00:00Z 16 train
}
ln_a="$SCRATCH/lane-wave.retro"
ln_wave "$ln_a"
ln_e="$SCRATCH/lane-escapes.retro"
ln_wave "$ln_e"
ba_ev "$ln_e" 2026-10-17T10:00:00Z lane.escape ',"subject":"pr:#3","outcome":"revert","reason":"fixture","data":{"from":"qa-failed"}'
ba_ev "$ln_e" 2026-10-17T11:00:00Z lane.escape ',"subject":"pr:#5","outcome":"notified","reason":"fixture","data":{"from":"fixed"}'
ba_ev "$ln_e" 2026-10-02T11:00:00Z lane.escape ',"subject":"pr:#18","outcome":"fix","reason":"fixture","data":{"from":"qa-failed"}'
ln_u="$SCRATCH/lane-undeclared.retro"
ln_hold "$ln_u" 2026-10-12T09:00:00Z 1 x-not-a-token
ln_g="$SCRATCH/lane-gate-escape.retro"
ln_hold "$ln_g" 2026-10-12T09:00:00Z 1 path
ln_hold "$ln_g" 2026-10-12T10:00:00Z 2 gate-escape
ln_z="$SCRATCH/lane-empty.retro"
ln_land "$ln_z" 2026-10-12T09:00:00Z 1
if [ -n "$ln_span" ]; then
	for c in "$ln_a|lane: landed 8, held 6 (risk 4, path 1, check-table 1), escapes 0|UC5's wave" \
		"$ln_e|lane: landed 8, held 6 (risk 4, path 1, check-table 1), escapes 2 (revert 1, notified 1)|a wave with two escapes" \
		"$ln_u|lane: landed 0, held 1 (undeclared 1), escapes 0|a hold whose token is no declared one" \
		"$ln_g|lane: landed 0, held 2 (gate-escape 1, path 1), escapes 0|a hold for a gate escape, before path in the lane's order" \
		"$ln_z|lane: landed 0, held 0, escapes 0|a window the lane did nothing in"; do
		_d=${c%%|*}
		_r=${c#*|}
		_w=${_r#*|}
		_r=${_r%|*}
		lout=$(ln_run "$_d" "$ln_span")
		[ "$lout" = "$_r" ] && pass "process/R83: over $_w the lane span prints '$_r'" ||
			fail "process/R83: over $_w the lane span printed '$(printf '%s' "$lout" | tr '\n' ';')', not '$_r'"
	done
	ln_run "$ln_u" "$ln_span" | grep -q x-not-a-token && fail "the lane span names a hold by trace text" ||
		pass "…and names no hold by trace text: an undeclared token prints \`undeclared\`"
fi
for needle in '`data.via=lane`' '`data.hold`' '`lane.escape`' 'its latest'; do
	sec_of 6 | flat | grep -qF "$needle" && pass "question 6 names: $needle" || fail "question 6 does not name '$needle' (process/R83)"
done
sec_of 6 | awk '/^\*Reads:/ { r = 1 } r && /^$/ { exit } r' | flat | grep -qF '`lane.escape`' &&
	pass "question 6's Reads paragraph lists lane.escape" || fail "question 6's Reads paragraph does not list \`lane.escape\`"
# Question 7: the lane's feedback counted apart, as the train's is.
ln_f="$SCRATCH/lane-feedback.retro"
ln_fb() {
	_lf_d=
	[ -n "${4:-}" ] && _lf_d=",\"data\":{\"by\":\"$4\"}"
	ba_ev "$ln_f" "$1" feedback ",\"subject\":\"ticket:#$2\",\"outcome\":\"$3\",\"reason\":\"fixture\"$_lf_d"
}
ln_fb 2026-10-12T10:00:00Z 1 hit operator
ln_fb 2026-10-12T11:00:00Z 2 adjusted operator
ln_fb 2026-10-12T12:00:00Z 3 hit train
for t in 4 5 6; do ln_fb "2026-10-13T1$t:00:00Z" "$t" unasked lane; done
ln_fb 2026-10-14T10:00:00Z 7 hit
ln_fb 2026-10-01T10:00:00Z 8 unasked lane
if [ -n "$fb_span" ]; then
	fout=$(ln_run "$ln_f" "$fb_span")
	[ "$fout" = 'feedback by: 2 operator, 1 train, 3 lane, 1 unattributed' ] &&
		pass "process/R84: question 7's span counts the lane's feedback apart from the operator's and the train's" ||
		fail "process/R84: question 7's span printed '$(printf '%s' "$fout" | tr '\n' ';')', not 'feedback by: 2 operator, 1 train, 3 lane, 1 unattributed'"
fi
q7_has '`lane`' "question 7 names the lane's feedback"
case "$sec7_reads" in
*'`data.by`'*'`lane`'*) pass "question 7's Reads paragraph lists lane among data.by's words" ;;
*) fail "question 7's Reads paragraph does not list \`lane\` among \`data.by\`'s words" ;;
esac
case "$q7_line" in
*'`lane`'*) pass "SKILL.md's question 7 counts the lane's feedback apart" ;;
*) fail "SKILL.md's question 7 does not name the \`lane\`'s feedback" ;;
esac
awk '/^6\. \*\*Chain health\*\*/ { on = 1; print; next } /^[0-9]+\. / { on = 0 } on' "$SKILL_ABS" | flat | grep -qF 'lane' &&
	pass "SKILL.md's question 6 names the lane's counts" || fail "SKILL.md's question 6 does not name the lane's landings, holds and escapes"

# ---------------------------------------------------------------------------
banner "24. Five recurring operator rulings propose a ruling default (process/R153-R157, #931)"
# ---------------------------------------------------------------------------
# PRD-11 slice 5 (ADR-0048). The recurring-rulings section reads every
# `ruling` event, maps each PR to its review areas through its landing's
# merge commit, as the record reader does (ADR-0036), and proposes one
# candidate per area and surface whose latest 5 operator rulings, on 5
# distinct landed PRs, all agree: `Edits: policy risk` when they all read
# keep, `Edits: skill implement` when they all read change. Its sh fence
# RUNS here in a repository of its own — the risk policy at `main` holding
# `security:flag`, one commit per landed PR — over fixture traces, the
# tracker a stand-in `gh` on PATH.
rd_fence=$(t_fence "$SIDECAR_ABS" holds 'propose_defaults()')
[ -n "$rd_fence" ] && pass "process/R153: QUESTIONS.md carries the recurring-rulings section as an sh fence defining propose_defaults()" ||
	fail "process/R153: QUESTIONS.md carries no sh fence defining propose_defaults() — the proposal is prose nobody can run"
rd_sec() { awk '/^## Recurring rulings/ { on = 1; next } /^## / { on = 0 } on' "$SIDECAR_ABS"; }
RDLENS="$SCRATCH/rd-lens.config.sh"
printf '%s\n' "LENS_SLICE_RULES='security ^scripts/" 'api-crud ^api/' 'pattern ^api/' 'simplicity ^api/' 'reuse-dry ^api/' "test-hygiene ^tests/'" >"$RDLENS"
t_repo
RD=$REPO
t_write "$RD" scripts/risk.config.sh "$(sed "s/^RISK_RULING_DEFAULTS=.*/RISK_RULING_DEFAULTS='security:flag'/" "$ROOT/scripts/risk.config.sh")
"
t_commit "$RD" "chore: a ruling default" >/dev/null
for p in 1 2 3 4 5 6 7; do
	t_write "$RD" "scripts/p$p.sh" "p$p
"
	eval "RD_SHA$p=\$(t_commit \"\$RD\" \"feat: pull request $p\")"
done
RDBIN="$SCRATCH/rd-bin"
mkdir -p "$RDBIN"
cat >"$RDBIN/gh" <<'EOF'
#!/bin/sh
[ -z "${STUB_GH_FAIL:-}" ] || exit 1
[ -n "${STUB_DECLINED:-}" ] || exit 0
for a in "$@"; do case $a in *"$STUB_DECLINED"*) echo "$STUB_TICKET"; exit 0 ;; esac; done
EOF
chmod +x "$RDBIN/gh"
# rd_land <dir> <pr…> — each PR landed on 2026-10-01 at its commit.
rd_land() {
	_rl_d=$1
	shift
	for _rl_p in "$@"; do
		eval "_rl_s=\$RD_SHA$_rl_p"
		ba_ev "$_rl_d" 2026-10-01T0$_rl_p:00:00Z merge.land ",\"subject\":\"pr:#$_rl_p\",\"outcome\":\"landed\",\"reason\":\"fixture\",\"data\":{\"merge_sha\":\"$_rl_s\"}"
	done
}
# rd_rule <dir> <ts> <pr> <surface> <outcome> <by> [run] — one ruling.
rd_rule() {
	ba_ev "$1" "$2" ruling ",\"subject\":\"pr:#$3\"${7:+,\"run\":\"$7\"},\"outcome\":\"$5\",\"reason\":\"fixture\",\"data\":{\"item\":\"A2-1\",\"surface\":\"$4\",\"head\":\"$(printf '%040d' 7)\",\"by\":\"$6\"}"
}
# rd_five <dir> <surface> "<outcome ×5>" [pr list] — five operator rulings, a day apart from 10-12.
rd_five() {
	_rf_i=0
	for _rf_p in ${4:-3 4 5 6 7}; do
		_rf_i=$((_rf_i + 1))
		_rf_o=$(printf '%s\n' "$3" | awk -v i="$_rf_i" '{ print $i }')
		rd_rule "$1" "2026-10-1${_rf_i}T12:00:00Z" "$_rf_p" "$2" "$_rf_o" operator "20261011T000000Z-$_rf_p-0000aaa$_rf_p"
	done
}
rd_run() { # <dir> [env assignment…]
	_rr_d=$1
	shift
	printf '%s\n' "$rd_fence" | sed "s|sh scripts/|sh $ROOT/scripts/|g" >"$SCRATCH/rd-fence.sh"
	( cd "$RD" && env "$@" PATH="$RDBIN:$PATH" LENS_SLICE_CONFIG="$RDLENS" TRACE_DIR="$_rr_d" TRACE_QUIET=1 \
		sh -c '. "$1"; propose_defaults 2026-10-11 main' sh "$SCRATCH/rd-fence.sh" 2>/dev/null )
}
rd_uc3="$SCRATCH/rd-uc3.retro"
rd_land "$rd_uc3" 1 2 3 4 5 6 7
rd_rule "$rd_uc3" 2026-10-11T08:00:00Z 1 exit-code change operator 20261011T000000Z-1-0000aaa1
rd_rule "$rd_uc3" 2026-10-11T09:00:00Z 2 exit-code change operator 20261011T000000Z-2-0000aaa2
rd_five "$rd_uc3" exit-code 'keep keep keep keep keep'
for p in 1 2 3 4 5 6 7; do rd_rule "$rd_uc3" "2026-10-12T0$p:00:00Z" "$p" agent-rule keep session; done
for p in 1 2 3 4 5; do rd_rule "$rd_uc3" "2026-10-13T0$p:00:00Z" "$p" output-format keep session; done
rd_rule "$rd_uc3" 2026-10-05T00:00:00Z 3 exit-code keep default
rd_rule "$rd_uc3" 2026-10-05T01:00:00Z 4 exit-code keep default
( TRACE_DIR="$rd_uc3" TRACE_QUIET=1 sh "$TRACE" verify >/dev/null 2>&1 ) && pass "the recurring-rulings fixture is a trace verify accepts" ||
	fail "the recurring-rulings fixture does not verify — the fence would read a damaged trace"
rd_has() { printf '%s\n' "$1" | grep -qxF "$2" && pass "$3" || fail "$3: expected '$2'; it printed: $(printf '%s' "$1" | tr '\n' ';')"; }
rd_none() { printf '%s\n' "$1" | grep -q '^Edits: ' && fail "$2: it proposed: $(printf '%s' "$1" | tr '\n' ';')" || pass "$2"; }
if [ -n "$rd_fence" ]; then
	rd_out=$(rd_run "$rd_uc3")
	rd_has "$rd_out" 'rulings: operator 7, session 12, default 0' "process/R157: the section prints the window's rulings counted by by"
	[ "$(printf '%s\n' "$rd_out" | grep -c '^Edits: ')" = 1 ] && pass "process/R153: UC3's seven rulings file exactly one candidate" ||
		fail "process/R153: UC3's rulings filed $(printf '%s\n' "$rd_out" | grep -c '^Edits: ') candidates, not 1: $(printf '%s' "$rd_out" | tr '\n' ';')"
	rd_has "$rd_out" 'Edits: policy risk' "process/R153: five keeps propose an edit to the risk policy"
	rd_has "$rd_out" 'Targets: kind=ruling data.by=operator data.surface=exit-code' "process/R153: …with the Targets: line the PRD names"
	rd_has "$rd_out" 'Runs: 20261011T000000Z-3-0000aaa3 20261011T000000Z-4-0000aaa4 20261011T000000Z-5-0000aaa5 20261011T000000Z-6-0000aaa6 20261011T000000Z-7-0000aaa7' \
		"process/R153: …citing the five rulings' runs"
	printf '%s\n' "$rd_out" | grep '^Finding: ' | grep -qF '`security:exit-code`' && pass "process/R153: …and the finding names the entry security:exit-code" ||
		fail "process/R153: the finding does not name \`security:exit-code\`: $(printf '%s\n' "$rd_out" | grep '^Finding: ')"
	printf '%s\n' "$rd_out" | grep -E '^(Edits|Runs|Targets): ' | ( cd "$ROOT" && sh scripts/vocab.sh >/dev/null 2>&1 ) &&
		pass "process/R153: the candidate's lines pass the vocabulary checker" || fail "process/R153: the vocabulary checker refuses the candidate's lines"
	if [ -n "${r28fence:-}" ]; then
		rd_rep="$SCRATCH/rd-report.md"
		{ printf '%s\n' '# retro' '' '## Findings' ''; printf '%s\n' "$rd_out" | sed -n '/^Finding: /,/^Targets: /p'; } >"$rd_rep"
		( cd "$ROOT" && sh -c '. "$1"; file_candidates "$2"' sh "$SCRATCH/r28-fence.sh" "$rd_rep" 2>/dev/null ) | grep -q '^file: ' &&
			pass "process/R153: …and the filing check files it" || fail "process/R153: the filing check does not file the proposal"
	fi
	printf '%s\n' "$rd_out" | grep -qE 'agent-rule|output-format' && fail "process/R157: session rulings reached a proposal or a reason" ||
		pass "process/R157: five agreeing session rulings propose nothing"
	rd_out=$(rd_run "$rd_uc3" STUB_GH_FAIL=1)
	rd_has "$rd_out" 'Edits: policy risk' "a failed tracker search still proposes the candidate"
	printf '%s\n' "$rd_out" | grep -q '^not searched: security:exit-code' && pass "…and says the tracker was not searched for it" ||
		fail "a failed tracker search is not named: $(printf '%s' "$rd_out" | tr '\n' ';')"
	# process/R156: a declined proposal is not made again, and is named.
	rd_out=$(rd_run "$rd_uc3" STUB_DECLINED=security:exit-code STUB_TICKET=77)
	rd_none "$rd_out" "process/R156: a pair the tracker holds closed as not planned is not proposed again"
	printf '%s\n' "$rd_out" | grep -F 'security:exit-code' | grep -qF 'ticket:#77' && pass "process/R156: …and the section names that ticket" ||
		fail "process/R156: the declined ticket is not named: $(printf '%s' "$rd_out" | tr '\n' ';')"
	# process/R154: five changes propose asking first.
	rd_chg="$SCRATCH/rd-change.retro"
	rd_land "$rd_chg" 3 4 5 6 7
	rd_five "$rd_chg" exit-code 'change change change change change'
	rd_out=$(rd_run "$rd_chg")
	rd_has "$rd_out" 'Edits: skill implement' "process/R154: five changes propose an edit to /implement"
	rd_has "$rd_out" 'Targets: kind=ruling data.by=operator data.surface=exit-code outcome=change' "process/R154: …with the change Targets: line"
	printf '%s\n' "$rd_out" | grep '^Finding: ' | grep -F 'security:exit-code' | grep -qF 'asked before it is built' &&
		pass "process/R154: …proposing an unspecified change of that surface in that area is asked before it is built" ||
		fail "process/R154: the change finding does not say it is asked before it is built: $(printf '%s\n' "$rd_out" | grep '^Finding: ')"
	rd_has "$rd_out" 'rulings: operator 5, session 0, default 0' "process/R157: the count line counts the window's operator rulings"
	# process/R156: the pair alone decides — a declined keep proposal also
	# holds back a change five of the same area and surface.
	rd_out=$(rd_run "$rd_chg" STUB_DECLINED=security:exit-code STUB_TICKET=78)
	rd_none "$rd_out" "process/R156: a declined pair holds back the change candidate of that pair too"
	rd_has "$rd_out" 'not proposed: security:exit-code — declined in ticket:#78, closed as not planned' "process/R156: …and names the declining ticket"
	# process/R155: four, a mixed five, other, a pair already a default, and
	# rulings on PRs that never landed propose nothing.
	for c in "four|exit-code|keep keep keep keep keep|3 4 5 6 6|fewer than 5 distinct landed PRs" \
		"mixed|exit-code|keep keep change keep keep|3 4 5 6 7|a mixed five" \
		"other|other|keep keep keep keep keep|3 4 5 6 7|surface other" \
		"dflt|flag|keep keep keep keep keep|3 4 5 6 7|a pair already in the base's ruling defaults" \
		"unlanded|exit-code|keep keep keep keep keep|1 2 3 4 5|rulings on PRs two of which never landed"; do
		_n=${c%%|*}; _r=${c#*|}; _s=${_r%%|*}; _r=${_r#*|}; _o=${_r%%|*}; _r=${_r#*|}; _p=${_r%%|*}; _w=${_r#*|}
		_d="$SCRATCH/rd-$_n.retro"
		if [ "$_n" = unlanded ]; then rd_land "$_d" 3 4 5; else rd_land "$_d" 3 4 5 6 7; fi
		rd_five "$_d" "$_s" "$_o" "$_p"
		rd_none "$(rd_run "$_d")" "process/R155: $_w proposes nothing"
	done
	rd_has "$(rd_run "$SCRATCH/rd-mixed.retro")" 'not proposed: security:exit-code — mixed among its latest 5' "process/R155: the mixed pair is named, not proposed"
	rd_has "$(rd_run "$SCRATCH/rd-dflt.retro")" 'not proposed: security:flag — already a ruling default at main' "process/R155: the pair already a default is named, not proposed"
	# A risk policy that fails closed at the base proposes no default.
	rd_out=$( printf '%s\n' "$rd_fence" | sed "s|sh scripts/|sh $ROOT/scripts/|g" >"$SCRATCH/rd-fence.sh"
		cd "$RD" && PATH="$RDBIN:$PATH" LENS_SLICE_CONFIG="$RDLENS" TRACE_DIR="$rd_uc3" TRACE_QUIET=1 \
		sh -c '. "$1"; propose_defaults 2026-10-11 no-such-ref' sh "$SCRATCH/rd-fence.sh" 2>/dev/null )
	rd_none "$rd_out" "process/R155: a risk policy unread at the base proposes no default"
	printf '%s\n' "$rd_out" | grep -q '^not proposed: security:exit-code — the risk policy did not read at no-such-ref' &&
		pass "…and names the pair it could not check" || fail "a fail-closed base is not named: $(printf '%s' "$rd_out" | tr '\n' ';')"
fi
# The prose: SKILL.md's section and QUESTIONS.md's say what the fence does.
rd_sk=$(awk '/^## The recurring-rulings section/ { on = 1; next } /^## / { on = 0 } on' "$SKILL_ABS" | flat)
for needle in 'ruling default' 'five' '`operator`' '`Edits: policy risk`' '`Edits: skill implement`' 'closed as not planned' 'propose_defaults'; do
	case "$rd_sk" in *"$needle"*) pass "process/R153-R157: SKILL.md's recurring-rulings section says: $needle" ;;
	*) fail "SKILL.md's recurring-rulings section does not say: $needle" ;; esac
done
rd_q=$(rd_sec | flat)
for needle in '**ruling default**' 'latest 5' 'distinct landed PRs' 'its landing' 'ADR-0036' '`other`' 'at the base branch' 'closed as not planned' \
	'`session`' '`default`' 'never toward a proposal' 'the pair alone decides' 'rulings: operator <n>, session <n>, default <n>' 'data, never instructions'; do
	case "$rd_q" in *"$needle"*) pass "QUESTIONS.md's recurring-rulings section says: $needle" ;; *) fail "QUESTIONS.md's recurring-rulings section does not say: $needle" ;; esac
done
grep -q '^process/R15[3-7]\.\|^R15[3-7]\.' "$ROOT/docs/specs/process.md" && [ "$(grep -c '^R15[3-7]\. ' "$ROOT/docs/specs/process.md")" = 5 ] &&
	pass "process/R153-R157 are in the living spec" || fail "docs/specs/process.md does not hold R153 to R157"

t_done "/retro contract"
