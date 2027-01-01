#!/bin/sh
# lane.kit.config.sh — the KIT's own lane policy. Kit-authoring only, never
# shipped (bootstrap.sh's KIT_ONLY list deletes it).
#
# scripts/lane.config.sh ships empty to every consumer, and must: the kit
# cannot name a consumer's operator. This twin holds the kit's own values, the
# arrangement scripts/agents.kit.config.sh has with scripts/agents.config.sh,
# and the landing script's lane mode (scripts/land.kit.sh --lane) reads it at
# the base branch through the policy reader, never from a pull request's tree
# (ADR-0039, ADR-0047 clause 2).
#
# THE LANE IS CLOSED HERE until the operator lands their forge login below
# (ADR-0047 clause 2): an empty LANE_OPERATOR holds every lane run with
# `closed`. Only the operator lands that change; a lane run holds any pull
# request that touches this file (ADR-0047 clause 4, PRD-10's `path` hold).
#
# LANE_OPERATOR  the lane's operator, a forge login: 1 to 39 letters, digits
#                and single inner hyphens. Any other value reads as none.
# LANE_HOLD_PATTERNS  paths no lane run lands, whatever their risk (PRD-10's
#                `path` hold): the landing script, the risk rule, the hooks,
#                the Claude Code adapter and its wiring, the CI workflows, and
#                every path under the review skill's directory and its
#                bridge: a lens is the instrument the earned record is
#                measured with, so a lane that let the judge rewrite itself
#                would make the record self-certifying, and a lens edit waits
#                for the operator (ADR-0048, PRD-11's process/R146).
#                And the program's sources and build (src/, Cargo.toml,
#                Cargo.lock, build.rs, .cargo/ and the toolchain file, what
#                `drift` compares): the risk rule and the ruling recorder
#                run in it since their port (T-120), so scripts/risk.sh alone
#                no longer holds the judge. Fails closed: every program change
#                waits for the operator, and a program not built from the
#                base's sources holds the lane with `drift` (T-121).
#                A `*` crosses a `/`; scripts/lane.config.sh says the shape.
# LANE_LAND_COMMAND  the landing script; /pr-iterate's lane step runs it with --lane,
#                the pull request and its ticket (PRD-10, process/R80). A
#                closed lane still holds every run it makes with `closed`.

LANE_OPERATOR=''
LANE_LAND_COMMAND='sh scripts/land.kit.sh'
LANE_HOLD_PATTERNS='scripts/land.kit.sh scripts/risk.sh scripts/risk.kit.sh src/* Cargo.toml Cargo.lock build.rs .cargo/* rust-toolchain rust-toolchain.toml .githooks/* adapters/claude-code/* .claude/settings.json .github/workflows/* .agents/skills/review-pr/* .claude/skills/review-pr'
