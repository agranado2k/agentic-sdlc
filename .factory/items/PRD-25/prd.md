---
id: PRD-25
type: prd
title: Cross-project retro over the central trace
parent: D-05
stage: approved
created: 2026-12-05
updated: 2026-12-05
stages:
  - {stage: draft, at: 2026-12-05T16:48Z}
  - {stage: review, at: 2026-12-05T16:52Z}
  - {stage: approved, at: 2026-12-05T16:52Z}
approved_by: "agranado"
approved_at: 2026-12-05T16:52Z
---

# PRD-25 · Cross-project retro over the central trace

## 1. Objective

Let the owners of the factory and the kit run `/retro` over the central trace, across every project or for one, with each finding marked by the projects and kit versions that showed it and routed to the factory's or the kit's own tickets, and switch the kit's own local trace off, so that what every project teaches improves the factory and the kit (D-05, operator, 2026-12-02 and 2026-12-05).

## 2. Problem Statement

`/retro` is the kit's one skill that reads the trace: eight fixed questions over a window, a report and a CSV under `.retro/`, findings sent to `/to-tickets`. It reads only the local trace of the repository it runs in, so the owners learn only from the projects they run themselves.

The operator's first idea for D-05 was a loop that learns from every project's trace and PRs and feeds the factory and the kit (2026-12-02), refined into one central store, scoped by project, that the owners run `/retro` over (2026-12-02). PRD-23 builds the store and PRD-24 lets projects work with their local trace off; nothing yet reads the store as a whole. And once a consumer's local trace is off, its own `/retro` has nothing to read: by the operator's decision, a project sends its trace and reads nothing back (2026-12-03).

## 3. Solution

- **A central mode, owners only.** `/retro --central` reads the central store with an owner's token, over its usual window, for every project or for one project id. A developer's token is refused (PRD-23).
- **Bulk reads for owners.** The server's owner read gains a date range and an all-projects form, so one retro covers every project in one read.
- **The same eight questions, two new breakdowns.** The report and CSV gain a `project` column and a `kit` version column, from PRD-22's fields. A finding seen in two or more projects is marked cross-project and listed first. Each measure can be split by kit version, so a regression between releases shows.
- **Findings stay anonymous.** Reports carry project ids and kit ids. An owner sees a real value only for a project whose id map is on their machine, through `trace reveal` (PRD-22). Reports stay local under `.retro/`, gitignored as today.
- **Findings improve the factory and the kit.** As today, findings go to `/to-tickets`, run in the factory's or the kit's own repository; each finding names the project ids that showed it.
- **The kit's local trace goes off.** PRD-24 kept the kit on `keep` until this PRD; here the kit switches to `off`, and its own `/retro` reads the central store by default.
- **A consumer's `/retro` stops cleanly.** With the local store `off` and no owner's token, `/retro` prints one line saying the trace is central and read by the owners, and exits 0.

## 4. User Stories

1. As an owner, I want `/retro` over every project's trace, so that the factory and the kit learn from all the projects built with them.
2. As an owner, I want to see which findings recur across projects and which kit version they started in, so that I fix the kit's problems first and catch a release that made things worse.
3. As a consumer's developer, I want the owners' reports to carry no private value of my project, so that my project's names and people stay mine.
4. As a consumer's developer, I want `/retro` to tell me plainly why it has nothing to read, so that I am not left with a failure to diagnose.

## 5. Scenarios

**UC1 — The owner runs a cross-project retro.**
Actor: an owner, in the kit's repository. Goal: a report over every project for the past month.
1. The owner runs `/retro --central --since 2026-11-05`.
2. `/retro` reads the window across all projects with the owner's token: 3 projects, 2 kit versions.
3. It answers the eight questions. The CSV carries `project` and `kit` columns.
4. "Reviewer misses a test-hygiene finding" appears in projects `p-7f3a…` and `p-1c09…`: it is marked cross-project and listed first.
5. Spend per review rose from `0.139.0` to `0.140.0`: the version split shows it.
6. The owner sends the findings to `/to-tickets` in the kit's repository; each candidate names the project ids.

Extensions:
1a. `--project p-7f3a…`: the same, for that one project.
2a. The token is a developer's: the service refuses, and `/retro` says so and stops.
2b. The service is unreachable: `/retro` says so and stops; it does not fall back to a local trace.

*Accept:* over a fixture store of two projects and two kit versions, the report answers the eight questions, its CSV carries both columns, a finding in both projects is marked cross-project and listed first, and a measure that differs by version is reported per version.

**UC2 — The owner looks behind an id.**
Actor: an owner, on the machine that holds project `p-7f3a…`'s map. Goal: the real PR behind a finding.
1. The finding names `pr:h-91c2…` in `p-7f3a…`.
2. The owner runs `agentic-sdlc trace reveal pr:h-91c2…` and gets `pr:#57`.

Extensions:
2a. The map for that project is not on this machine: `unknown`, exit 1 (PRD-22).

*Accept:* the report holds no private value from a fixture list, and `reveal` gives the value only where the map is held.

**UC3 — A consumer's developer runs `/retro`.**
Actor: a developer in a consumer project with the local store `off`. Goal: a clear answer.
1. The developer runs `/retro`.
2. It prints `retro: this project's trace is central and read by the kit's owners; nothing to read here` and exits 0.

*Accept:* with the local store `off` and no owner's token, `/retro` prints that one line, writes no report and exits 0.

## 6. Requirements

Area: central-retro

R1. WHEN `/retro --central` runs with an owner's token, it SHALL read the window's events from the central store across every project, or for the one project `--project` names. [UC1 2, 1a]
R2. The server's owner read SHALL accept a date range and an all-projects form, and SHALL refuse both to a developer's token. [UC1 2, 2a]
R3. `/retro --central` SHALL answer the same eight questions as a local retro. [UC1 3]
R4. The central retro's report and CSV SHALL carry a `project` column and a `kit` version column. [UC1 3]
R5. A finding seen in two or more projects SHALL be marked cross-project and listed before the others. [UC1 4]
R6. The central retro SHALL report each measure per kit version when it differs between versions in the window. [UC1 5]
R7. The central retro's report SHALL hold ids, never a private value the id map holds. [UC2 Accept]
R8. Each finding the central retro routes to `/to-tickets` SHALL name the project ids that showed it. [UC1 6]
R9. IF the service is unreachable or refuses the token, THEN `/retro --central` SHALL say which and stop, writing no report and reading no local trace. [UC1 2a, 2b]
R10. The kit's own local store switch SHALL be `off`, and the kit's `/retro` SHALL read the central store by default. [UC1 1]
R11. WHILE a project's local store is `off` and it holds no owner's token, `/retro` SHALL print one line saying the trace is central and read by the owners, write no report and exit 0. [UC3 2]

## 7. Implementation Decisions

- **One skill, two sources.** `/retro` keeps its eight questions and its report; only where it reads from changes. The questions run over the same event shapes, which PRD-22's anonymised form keeps (closed tokens unchanged).
- **Owners read in bulk; projects never do.** The range and all-projects read are owner-only, consistent with the store being read only by the owners (2026-12-03); a project's only way back in stays the narrow questions (PRD-24).
- **The kit goes `off` here** (PRD-24 kept it `keep` until now), so the kit lives by the same rule as every project.
- **A consumer's `/retro` stops with a line, not a failure** (operator, 2026-12-05). This follows from a project reading nothing back (2026-12-03); keeping a local retro for consumers would have kept their local store, against PRD-24.
- **`/retro` is shared layer.** Its change ships as a shared-layer release, with its `UPDATING.md` entry.

## 8. Testing Decisions

- **External behaviour only:** the report, the CSV, printed lines and exit statuses, against PRD-23's local server with a fixture central store of two projects and two kit versions.
- **The seams, as the operator confirmed them (2026-12-05):**
  1. *The owner read:* an owner's token reads a range across every project and for one project; a developer's token reads nothing.
  2. *`/retro --central`:* the eight questions over the fixture; the CSV's `project` and `kit` columns; a finding in both projects marked cross-project and listed first.
  3. *The version split:* a measure that differs between the two versions is reported per version.
  4. *Anonymity:* the report holds no private value from a fixture list; `reveal` works where the map is held.
  5. *The consumer stop:* in a consumer with the local store `off`, `/retro` prints the one line and exits 0.
  6. *The kit's switch:* the kit's local store is `off` and its `/retro` reads the central store by default.
- **Prior art:** `/retro`'s existing suites over a fixture trace; PRD-23's server suites.

## 9. Alternatives Considered

- **Consumers keep a local `/retro`.** Lost: it would keep their local store, against PRD-24 and the operator's rule that a project reads nothing back (2026-12-03).
- **The chain reads its own history to improve itself.** Lost: the chain never reads its own history; `/retro` over the central store is the learning loop (operator, 2026-12-02).

## 10. Out of Scope

- Findings filed as tickets automatically: *never*; `/to-tickets` and the operator's quiz stay the route.
- Sharing reports with a project's developers: *later*, reopened by an owner's request.
- A web view of the central store: *later*.

## 11. Further Notes

- Depends on PRD-23 (D-05 PRD 8) for the store and owner reads, PRD-22 for the anonymised form and `reveal`, and PRD-24 for the switch it turns off in the kit. It is the last of D-05's ten PRDs.
- D-05 decisions.md: 2026-12-02 (the operator's ideas 1 and 2, made one), 2026-12-03 (who reads the central trace), 2026-12-05 (the consumer's `/retro` stops with a line).
- Ids: the area `central-retro` has no living spec, and no PRD not yet `done` uses `Area: central-retro`, so the ids are plain `R1` to `R11`. The first ticket that covers one creates `docs/specs/central-retro.md`, keeping these numbers.
