# A fix push that failed — look it up before the retry

Opened from `/pr-iterate` step 4 when its `git push` fails. `SKILL.md` stays the entry point; this file is the branch.

**A push that reported a failure may still have landed**: the remote took it and the answer was lost. So each push has an **idempotency key**, your run's id and the step, `<run>:push`, and the retry asks for it first.

- Before you run the failed push again, from the same checkout: `agentic-sdlc lookup push`

It asks the remote whether the branch holds your commit, acts on nothing, and answers by its exit status:

- **0, `found:`** — the remote has it; do not push again. Run `git fetch origin`, so the next iteration's check sees it, and go on.
- **1, `not-found:`** — push once. When that fails too, look it up again before anything else.
- **69, `unknown-outcome`** — the remote did not answer, so nobody can tell. Push nothing: end the iteration `stopped` (step 6) with the reason `unknown-outcome`, and report the key.
- **Any other status** — no lookup was made: a program that is missing, or older than this command. Stop as for 69, and report the line it printed.

With no run — the trace unconfigured — there is no key: the lookup goes by the commit alone, and its line says so.

A push your own hook refused never left the machine: fix the cause, and push the fix, a new commit, as a first attempt.
