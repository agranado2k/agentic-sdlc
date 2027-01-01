#!/bin/sh
# mutation-delta-ci.sh — the CI half of the differential mutation diagnostic.
#
# Runs mutation-delta.sh over the pull request's own changes and publishes the
# summary as exactly ONE pull-request comment, edited in place on every re-run
# and found by its `<!-- mutation-delta -->` marker, never by author: every
# workflow's token posts as the same bot.
#
# Usage: mutation-delta-ci.sh          (no arguments; reads the Actions env)
#
# Requires, from the GitHub Actions environment: GITHUB_EVENT_PATH (the
# pull_request event payload), GITHUB_REPOSITORY, `jq`, and a `gh`
# authenticated for `pull-requests: write`; and mutation-delta.sh beside this
# file, executable.
#
# WHY THE LOGIC IS HERE AND NOT IN THE WORKFLOW. Everything this gate decides —
# the label rule, the comment body, find-the-marker-or-create — lives behind
# this command, where it can be driven by simulated event payloads and a
# recording `gh` stub in a test. What is left in the workflow is checkout,
# install, and one call. The workflow's job-level `if:` is the one deliberate
# restatement: it is the only place that can stop a runner from being allocated
# at all, and this command re-checks the same rule so that widening the trigger
# cannot quietly start spending.
#
# THE SPEND GATE, and the whole reason this is not a per-push job. Two actions
# reach it and they ask DIFFERENT questions:
#
#   labeled      — did THIS event add `mutation-check`? A labelled PR keeps its
#                  label, so `labeled` fires again for every other label anyone
#                  adds; asking "does the PR carry it" here would charge a
#                  mutation run to an event that changed no code.
#   synchronize  — does the PR carry `mutation-check` now? New commits on an
#                  already-labelled PR must re-measure, or the comment describes
#                  a diff that has moved on, which is worse than no comment.
#
# THE FORWARD (PRD-18, T-129; docs/specs/port.md in the kit, ruling 5): the body
# is the agentic-sdlc program's `mutation-delta-ci`, which this file runs with
# the same streams. With no program on PATH it prints one line naming the
# install command and exits 127.
command -v agentic-sdlc >/dev/null 2>&1 || { echo "x mutation-delta-ci: the agentic-sdlc program is not installed — install it with the kit's install.sh (UPDATING.md)" >&2; exit 127; }; AGENTIC_SDLC_SCRIPT=$0 exec agentic-sdlc mutation-delta-ci "$@"
