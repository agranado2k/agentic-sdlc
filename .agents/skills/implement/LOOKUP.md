# A push or an opening that failed — look it up before the retry

Opened from `/implement` steps 7 and 8: for the marker, before the pull request is opened; for the lookup, when a push or an opening fails. `SKILL.md` stays the entry point; this file is the branch.

**A command that reported a failure may still have done the work**: the remote took the push, or the forge opened the pull request, and the answer was lost. Retried blind, it is done twice. So each push and each opening has an **idempotency key**, your run's id and the step — `<run>:push`, `<run>:pr-open` — and the retry asks for it first.

**The marker, on every opening.** The pull request body's first line is `<!-- idempotency: key=<run>:pr-open -->`, `<run>` the id your `begin` printed, spelled exactly so. A later edit of the body keeps the line. A push has no body to carry a key: the commit it pushes is what the remote is asked for.

**The lookup, before every retry**, from the same checkout:

- Before you run a failed `git push` again: `agentic-sdlc lookup push`
- Before you run a failed opening again: `agentic-sdlc lookup pr-open`

It reads your run as the trace does, acts on nothing, and answers by its exit status:

- **0, `found:`** — it was done; do not do it again. A push: refresh what the lost answer left behind, `git fetch origin` and `git branch --set-upstream-to=origin/<branch>`, and go on. An opening: the line ends with the pull request's URL; go on with it, recording its `pr.open` as step 8 says.
- **1, `not-found:`** — it was not done: do it once. When that fails too, look it up again before anything else.
- **69, `unknown-outcome`** — the remote or the forge did not answer, so nobody can tell. Push nothing and open nothing: end the run `stopped` (step 10) with the reason `unknown-outcome`, and report the step and its key.
- **Any other status** — no lookup was made: a program that is missing, or older than this command. Stop as for 69, and report the line it printed.

**With no run** — the trace unconfigured, so `begin` printed nothing — there is no key: leave the marker out. The lookup then goes by the commit alone for a push and by the branch alone for an opening, and its line says so.

A push your own hook refused never left the machine: fix the cause, as step 7 says, and push the fix, a new commit, as a first attempt.
