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
T-102 added R8 to R13, the `run` step; R8 carries the operator's `--set tuning`
widening of 2026-12-04.
T-103 added R14 to R17, the judge: `judge --label`, `judge --check` and
`judge --status`. T-104 added R18 to R20, `report`, which asks
`judge --status` before it prints a recall, so R15's and R16's `report`
clauses bind with it. R19 reads pass^k as the unbiased estimator over a
case's trials, by the operator's ruling of 2026-12-15: PRD-16's "each of its
first k trials" gave a single case's pass^1 only 0 or 1.
T-105 added R21 to R24: `report`'s tokens and cost per review, its
`usage-missing:` line, and its verdict against the previous test-set run. A
run's judge is the one its report was read through, kept with the run, so a
judge re-pointed and checked again makes the runs before it not comparable.
A known residual of R8: a linked worktree's history reaches the case's fix
commit, so a worker holding a shell could read the answer key — the spawns
hold no shell: on Claude Code the replay's template takes the adapter's
restricted path, its read tools confined to the case's worktree and staged
files, and the worker's environment is an allow-list that carries no forge,
SSH or cloud credential (R11). Any other agent harness is refused before a
spawn unless the tier policy declares its template confined
(`AGENT_HARNESS_<TOKEN>_REPLAY_CONFINED='yes'`), so no worker runs unconfined.
T-243 added R26, which no PRD numbers: a check the broker could not run stops
the run, where it was read as an invalid report.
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
R8. WHEN the operator runs `replay.kit.sh run`, the replay SHALL review each test-set case at its reviewed commit against its base in a throwaway worktree, and SHALL remove the worktree after the case; with `--set tuning` it SHALL review the tuning cases instead. [UC3 3, 4]
R9. The replay SHALL stage for each trial the same review worker contract `/review-pr`'s dispatched review uses, the case's diff, and the PR body as the spec, and then the verifier contract with that trial's kit findings. [UC3 3]
R10. The replay SHALL run between 1 and 5 trials per case, as `--trials` names, and SHALL refuse a value outside that range with exit 2. [UC3 2]
R11. The replay SHALL post nothing to the forge and SHALL hand no forge credential to a reviewer, verifier or judge. [UC3 Accept]
R12. WHEN `run` is given `--dry-run`, the replay SHALL print the number of cases, trials and spawns it would make and SHALL spawn nothing. [UC3 1]
R13. IF a spawn fails with the same failure signature three times in a row, THEN the replay SHALL stop the run and print the signature. [UC3 3a]
R14. WHEN the operator runs `replay.kit.sh judge --check`, the replay SHALL ask the judge every labelled pair and SHALL record the agreement with the judge's prompt hash and model. [UC2 3]
R15. IF the judge agrees with fewer than 90% of the labels, THEN the replay SHALL print `judge: invalid <agreed>/<labelled>` and `report` SHALL print no recall. [UC2 4a]
R16. IF the judge's prompt hash or model differs from the last passing check, THEN `report` SHALL print `judge: unchecked` and no recall. [UC2 4b]
R17. The replay SHALL pass a finding and an answer key to the judge as state, never spliced into the judge's question. [UC2 3]
R18. WHEN the operator runs `report` with a valid judge, the replay SHALL print recall on the test set at three stages: the kit review's findings, those the verifier confirmed, and those plus the verifier's own findings. [UC3 6]
R19. The replay SHALL print pass^k for each k from 1 to the number of trials run: for each defect case, the chance that k of its n trials drawn without replacement all had a kit finding the judge matched to its defect, C(c,k)/C(n,k) for c such trials, averaged over the defect cases. [UC3 6]
R20. The replay SHALL print the share of control-case trials that raised a CRITICAL or HIGH finding as the false-alarm rate. [UC3 6]
R21. The replay SHALL print tokens and cost per review from each spawn's reported usage priced by the trace policy's price table. [UC3 6]
R22. IF a trial's spawn reported no usage, THEN the replay SHALL count it on a `usage-missing:` line and SHALL mark the cost partial. [UC3 4a]
R23. WHEN a previous run exists on the same test set and judge, `report` SHALL print one verdict: `better` when recall rose and cost per review did not, or cost fell and recall did not; `worse` when recall fell and cost did not fall; and `flag` otherwise. [UC4 2]
R24. IF the previous run used a different test set or judge, THEN `report` SHALL print `not comparable` with the reason and no verdict. [UC4 2a]
R25. The replay SHALL be kit-only: bootstrap SHALL strip it, and no file a consumer receives SHALL name it. [UC3]
R26. IF the broker's check of a report could not run — it ends on any status but valid (0) or contract failure (65) — THEN the replay SHALL stop the run with exit 1, naming the program, and SHALL store no check for that report. [T-243]
