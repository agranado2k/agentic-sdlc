# Replay

The kit's living spec for the **replay** area: the review replay
(`scripts/replay.kit.sh`), which measures `/review-pr` on this repository's
past pull requests whose outcome is known — the cases it builds from git
history and, as later slices land, the runs, the judge and the report. The
file's format is the starter a consumer gets, `templates/docs/specs/README.md`.

Seeded by T-100 from PRD-16's Requirements (factory item, D-05), keeping its
numbers; each requirement joins this file with the ticket that delivers it.
R4 and R5 were amended in place by T-183 under the operator's decision of
2026-12-06 (D-05's decisions): a fix whose lines blame to several PRs makes a
defect case of each, and defects and controls are split separately.
Outside this file a requirement is cited as `replay/R<n>`, and the docs gate
fails one that no suite under `tests/` names. The kit's own: bootstrap strips
it, so no consumer inherits a spec whose tests it does not have.

R1. WHEN the operator runs `replay.kit.sh cases`, the replay SHALL write one defect case per merged PR whose added lines a later `fix` or `revert` landing inside the fix window removed or rewrote, found by git blame at that landing's first parent. [UC1 2, 3]
R2. The replay SHALL record in each defect case's answer key the files and line ranges the repairing landing touched in that PR's diff, and the repairing PR's number and subject. [UC1 3]
R3. WHEN the operator runs `cases`, the replay SHALL write one control case per merged PR older than the fix window whose lines no later `fix` or `revert` landing touched. [UC1 4]
R4. IF a repairing landing's lines blame to more than one PR, THEN the replay SHALL write a defect case of each PR it blames inside the fix window, and SHALL add to each such case's answer key a `key-also:` line naming every PR the repairing landing's lines blame to; lines that blame to no landed PR SHALL make no case. [UC1 2a]
R5. WHEN `cases` runs with no frozen split, or with `--refreeze`, the replay SHALL place the newest third of the defect cases and the newest third of the control cases, each by merge date and rounded up, in the test set and the rest in the tuning set, and SHALL freeze that split. [UC1 5]
R6. WHILE a split is frozen, the replay SHALL add newly found cases to the tuning set and SHALL leave the test set unchanged unless the operator passes `--refreeze`. [UC1 5a]
R7. WHEN `cases` runs twice on an unchanged history, the replay SHALL write nothing the second time. [UC1 Accept]
R25. The replay SHALL be kit-only: bootstrap SHALL strip it, and no file a consumer receives SHALL name it. [UC3]
