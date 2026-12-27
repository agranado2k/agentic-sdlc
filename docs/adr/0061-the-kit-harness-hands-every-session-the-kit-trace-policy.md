# ADR-0061: The kit's agent-harness settings hand every session the kit's trace policy

- **Status**: Accepted
- **Date**: 2026-12-26
- **Deciders**: the operator (factory ticket T-221, approved 2026-12-26, which prefers a kit-only route); written by the implementer session for T-221; the merge of this record's pull request is the operator's yes
- **Supersedes / amends**: —; builds on ADR-0024 clause 8 (the agent harness is the adapter's business) and AGENTS.md hard rule 10
- **Superseded by**: —

## Context and problem statement

A skill ships unstamped, so a fenced shell body in one names the plain
`sh scripts/trace.sh`, never a kit-only file. `/review-pr`'s `lens_raise` is
such a body, run as written by the review coordinator, and `/retro`'s
questions carry fenced readers of the same script. In this repo the plain
script alone reads the shipped, empty trace policy, so every `finding.raise`
`lens_raise` recorded here was written nowhere. Hard rule 10 has a session type
the kit wrapper in place of the plain script, but a body run verbatim takes no
substitution unless the session rewrites it. The kit's agent-harness hooks met
the same problem in `.claude/settings.json`, by handing the plain script the
kit's policy through `TRACE_CONFIG`.

## Decision drivers

- A consumer's behaviour, and every shipped skill, stays unchanged.
- One route covers every fenced body that calls the plain trace script, the
  writers and the readers, with nothing for a session to remember.
- A suite proves it can fail.

## Considered options

1. **The kit's agent-harness settings set `TRACE_CONFIG` for every session** *(chosen)* — the hooks' route, one `env` entry in the kit-only `.claude/settings.json`.
2. **Hard rule 10 names fenced bodies, and the session rewrites them** — rejected: a rewrite of a fence run verbatim is the drift the fence exists to stop, and it rests on a session remembering.
3. **The skill names the kit wrapper when it exists** — rejected: a shipped skill would name a kit-only file, which the portability contract forbids.

## Decision outcome

Chosen: **the agent-harness settings' environment**.

1. `.claude/settings.json` carries `"env": {"TRACE_CONFIG": "scripts/trace.kit.config.sh"}`, so the plain trace script any Bash call in a kit session runs from a checkout's root reads the kit's trace policy. `lens_raise`, run as written, records in the kit's trace.
2. `/retro`'s fenced readers are judged by the same rule and covered by the same entry: run from a checkout's root, they read the kit's trace.
3. The file stays kit-only: bootstrap strips it, so a consumer's sessions read its own `scripts/trace.config.sh`, and the shipped skill names only the plain script. `tests/self-host.test.sh` holds both.
4. `tests/lib.sh` unsets `TRACE_CONFIG`, so no suite inherits the session's.
5. **Explicit non-goal**: hard rule 10 stands. The agents policy a spawn's model is held to is still reached only through `scripts/trace.kit.sh`; this entry carries the trace policy alone.

## Consequences

- **Good**: every fenced trace call in a kit session records, with no rewrite and no reminder.
- **Bad / trade-off**: the path is relative, as the hooks' is. A Bash call that runs the plain trace script from outside a checkout's root now dies naming the missing policy file, where before it recorded nothing in silence.
- **Neutral**: the wrappers that already set `TRACE_CONFIG` set it to the same file.
- **Honest limitation**: it reaches only sessions of the agent harness that reads this file. Another agent harness running a fence verbatim here still records nothing until its own settings do the same.

## More information

- Implemented in: factory ticket T-221; held by `tests/review-pr-output.test.sh` section 31.
- Related: ADR-0024 clause 8, ADR-0035 (`lens_raise`).
