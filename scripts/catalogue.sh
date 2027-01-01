#!/bin/sh
# catalogue.sh — admit declared runtime skill roots against canonical source
# bytes.
#
# Usage:  sh scripts/catalogue.sh check REPOSITORY [DECLARATION]
#
# The declaration (default scripts/catalogue.config) and what each of its
# records means are scripts/catalogue.md. Every declared root must hold the
# canonical skills' names and bytes, and every executable reference must
# resolve, its case exact; a dependency is hashed, never run.
#
# Exit: 0 admitted, the report on stdout ending `admitted|1`; 2 refused, with
# one `catalogue:` line on stderr and nothing on stdout.
#
# THE FORWARD (PRD-18, T-129; docs/specs/port.md, ruling 5): the body is the
# agentic-sdlc program's `catalogue`, which this file runs with the same
# arguments and streams. With no program on PATH it prints one line naming the
# install command and exits 127.
command -v agentic-sdlc >/dev/null 2>&1 || { echo "x catalogue: the agentic-sdlc program is not installed — install it with the kit's install.sh (UPDATING.md)" >&2; exit 127; }; AGENTIC_SDLC_SCRIPT=$0 exec agentic-sdlc catalogue "$@"
