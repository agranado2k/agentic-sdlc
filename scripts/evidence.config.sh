# evidence.config.sh — the EVIDENCE POLICY: the limits an evidence run judges
# a change by, and the commit each of its two tools is installed at (PRD-20;
# the kit's ADR-0065).
#
# An EVIDENCE RUN scores the code a change touches with one tool:
# `agentic-sdlc evidence crap --base <ref>` with crapper, which weighs each
# function's complexity against its coverage.
#
# A judging file: a run reads it AS THE BASE BRANCH HAS IT, through the policy
# reader (scripts/policy.sh), so a branch cannot loosen the limit that judges
# it — change one by a reviewed pull request here. It is read, never run:
# comments, blank lines and assignments only. A copy the reader cannot give, or
# a value the run uses out of shape, FAILS CLOSED (`fail-closed <reason>
# scripts/evidence.config.sh`, exit 3) — never a quiet default.
#
# Ships FILLED with the kit's defaults, and has no kit twin: the same file here
# and in a consumer. Yours to edit.
#
# EVIDENCE_CRAP_THRESHOLD      a plain decimal. A function whose CRAP score is
#                              strictly above it is `over`: 30 passes, 31 is
#                              over. 30 is crapper's own threshold.
# EVIDENCE_MUTANT_LIMIT        a whole number: the mutants one mutation run
#                              makes before it stops as `capped`.
# EVIDENCE_TIME_LIMIT_MINUTES  a whole number: the minutes one mutation run
#                              takes before it stops as `capped`.
# EVIDENCE_CRAPPER_PIN         a full 40-hex commit id each: the version of
# EVIDENCE_MUTATOR_PIN         github.com/unclebob/crapper and of
#                              github.com/unclebob/mutator a person installs.
#                              Neither tool has a tag, a release or a checksum,
#                              so the commit id, which git verifies on checkout,
#                              is the pin. One install of each serves every
#                              language it covers, so there is one pin per tool.
#                              Scores taken at different pins are not compared.
#
# The mutation run that reads the two limits, and the mutator pin, ships in a
# later release; no command reads them yet.

EVIDENCE_CRAP_THRESHOLD=30
EVIDENCE_MUTANT_LIMIT=50
EVIDENCE_TIME_LIMIT_MINUTES=10
EVIDENCE_CRAPPER_PIN=fdd0c01387e4211c74b23c2cdd11c06d90883838
EVIDENCE_MUTATOR_PIN=264dc965fa79b60942018143e7e323b517635a69
