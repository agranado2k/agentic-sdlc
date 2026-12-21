// docs-conformance policy — THIS FILE IS YOURS.
//
// The validators own no rules. Every rule they enforce is data in this file, so
// the policy is reviewable in a pull request instead of buried in a regex
// somewhere in `validators/`. The engine (`index.mjs`, `runner.mjs`,
// `context.mjs`, `validators/`) is shared layer and is copied verbatim from the
// kit; this file is a *starter* you are expected to edit as your repo grows.
//
// It ships deliberately generic: no product name, no vendor, no path that only
// makes sense in the repo the framework was extracted from.

import { existsSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";

const here = dirname(fileURLToPath(import.meta.url));

/**
 * Turn a plain list of literal terms into a portability deny-list entry.
 *
 * Local vocabulary is *data*, not regex authorship: you know your product's
 * name, not how to escape it. Terms are escaped, joined into one alternation,
 * and matched case-insensitively on word boundaries.
 */
export function denyEntryFromTerms({ id, terms, reason }) {
  const alt = terms.map((t) => t.replace(/[.*+?^${}()|[\]\\]/g, "\\$&")).join("|");
  return { id, scope: "prose", re: new RegExp(`\\b(?:${alt})\\b`, "i"), reason };
}

/**
 * Your project's own vocabulary — the words that must NOT appear in the shared
 * layer, because they are exactly what makes a file un-copyable.
 *
 * `local-vocabulary.mjs` is stamped by `bootstrap.sh` from its `.template`
 * sibling, seeded with your project name (the template carries the double-brace
 * mark; this file must not, because the gate rejects unstamped marks outside
 * `*.template` files). Add your service names, internal codenames, and org
 * names to it as they appear.
 *
 * The kit itself has no product, so in the kit repo the template is never
 * stamped and this list is empty — which is the correct reading: the kit's own
 * shared layer must be free of *any* product vocabulary. (The kit repo IS
 * otherwise bootstrapped, and runs this gate on itself; only the vocabulary
 * file is deliberately absent there.)
 */
const localVocabularyFile = join(here, "local-vocabulary.mjs");
const localVocabulary = existsSync(localVocabularyFile)
  ? ((await import(pathToFileURL(localVocabularyFile).href)).default ?? [])
  : [];

/**
 * The agent manual is a layered set of files, all of them standing instructions
 * the agent obeys: the root `AGENTS.md`, the on-demand articles under
 * `constitutionDir`, and any nested package manuals. Every layer gets the same
 * two existence checks — slash commands must resolve to a skill directory,
 * referenced repo paths must exist — plus, for the shared article only, the
 * portability guard further down.
 */
export const claudeMdRefs = {
  /**
   * The always-loaded root manual.
   *
   * `AGENTS.md` rather than a tool-specific filename: the manual is one file,
   * and the tools that look for a different name are served by the shims below.
   * This value is also the nested-manual filename — a package manual is
   * `<dir>/AGENTS.md` — so there is exactly one knob for "what the manual is
   * called".
   */
  rootManual: "AGENTS.md",

  /**
   * Tool-specific entry points that must contain NOTHING but an import of the
   * root manual (plus, optionally, one comment line saying so).
   *
   * The rule exists because the alternative is silent divergence: the moment a
   * tool-specific file can hold a rule of its own, somebody adds one there, and
   * the repo now has two manuals whose difference nobody can see. Keeping the
   * shims provably empty is what makes "AGENTS.md is the manual" a fact rather
   * than a convention.
   *
   * `shim-invalid` is only evaluated when the root manual exists — an
   * unbootstrapped tree and a fixture that does not model the manual layer both
   * stay silent, exactly as the other manual checks do.
   * Delete an entry here if you do not want that tool's entry point at all; the
   * gate follows this list, not a hard-coded pair.
   */
  shims: ["CLAUDE.md", "GEMINI.md"],

  /**
   * Where the on-demand articles live. The kit puts them in `constitution/`, at
   * the repo root, so they are visible to a human browsing the repo rather than
   * hidden in a tool-specific dot-directory. Projects that prefer the
   * tool-native location can set `.claude/constitution` here instead — the
   * validator does not care, it just reads this.
   */
  constitutionDir: "constitution",

  /** Where a `/command` resolves: `<skillsDir>/<name>/SKILL.md`. */
  skillsDir: ".agents/skills",

  /**
   * Commands that are real but are not repo skills. Each carries its reason
   * here so the exemption is itself reviewable.
   */
  ignoreCommands: [
    "/loop", // agent-harness global skill (interval runner), not a repo skill
    "/security-review", // agent-harness built-in
    "/review", // agent-harness built-in
    "/init", // agent-harness built-in
    "/tmp", // a filesystem path that is command-shaped in a code span, never a skill
    "/codebase-design", // upstream skill named in a provenance note; deliberately not shipped (folded into /improve-codebase-architecture)
  ],

  /**
   * Repo-anchored path roots — the trees the manual layer points into, and the
   * reviewed surface of the repo. A backticked token whose FIRST segment is one
   * of these is resolved repo-relative, from whichever manual names it.
   *
   * This list is also half of the nested-manual resolution rule (see
   * `nestedManuals`): anchored first segment → repo-relative; anything else in
   * a nested manual → relative to that manual's own directory. Roots
   * deliberately absent (dependency trees, worktrees, generated output) are not
   * part of the reviewed surface, so references into them stay unchecked.
   *
   * Add your own source roots here as you create them (`src`, `apps`,
   * `packages`, `infra`, …). A root that does not exist yet is harmless: it only
   * widens what counts as a checkable reference.
   */
  pathRoots: [
    "constitution",
    "scripts",
    "docs",
    "tests",
    "adapters",
    ".githooks",
    ".github",
    ".agents/skills",
    ".claude/hooks",
    ".claude/skills",
    ".claude/constitution",
  ],

  /**
   * Nested package manuals. An agent loads one of these only when it works in
   * that tree, which makes them exactly as binding as the root while loaded —
   * and exactly as poisonous when stale.
   *
   * THE RESOLUTION RULE, decided here because it is policy: inside a nested
   * manual, a path token whose first segment is in `pathRoots` above means the
   * repo-root path; every other path token is resolved against `dir`. To keep
   * prose out of the check, a package-relative token must contain a `/` AND
   * either end in `/` (a directory) or have a dotted final segment (a
   * filename) — so `src/tools.ts` and `packaging/` are checked while
   * `server.test.ts`, `*.test.ts` and `SOME_CONSTANT` are not.
   *
   * Repo-level manuals (root + articles) never resolve package-relative: they
   * have no package to be relative to.
   *
   * Nested manuals are NOT subject to the `article-unreferenced` reachability
   * rule — unlike an article, nothing has to point at them to make them load.
   *
   * Starter: empty. Add `{ dir: "apps/api" }` when you write one, with a
   * comment saying why that tree needs its own manual.
   */
  nestedManuals: [],

  /**
   * Portability guard for the shared (framework) article.
   *
   * `cp constitution/shared-invariants.md <other repo>` is the *test* of that
   * file's portability, and its own header states the constraint: it "names no
   * product, no package, no command, and no vendor". That claim is only worth
   * anything if something checks it — otherwise the first local detail to leak
   * in silently converts a framework artifact back into a project document, and
   * nobody notices until the copy fails somewhere else.
   *
   * The deny-list is grounded in that sentence: one entry per category of local
   * vocabulary, each with the reason it cannot appear. `scope` says where an
   * entry is looked for:
   *   - `prose`  — the whole file, fences included. Names leak in sentences.
   *   - `spans`  — markdown code spans only. Paths and commands are written in
   *                code spans by convention, and scanning prose for them would
   *                misread ordinary "either/or" phrasing as a path.
   */
  portability: {
    // TWO files, and `.claude/skills/**` is deliberately not in the list.
    //
    // Portability is not a virtue every file should have — it is a contract
    // these files sign, because they are the articles that get copied verbatim
    // into another repo (see VERSION). The skills are copied too, but they are
    // YOURS on arrival and are expected to name your paths, your commands, and
    // your tooling the moment you adapt them. Adding them here would either
    // produce a permanent wall of violations or force the deny-list to be
    // watered down until it stopped catching the leak it exists for — and a
    // weakened guard is worse than a narrow one, because it still looks like
    // coverage. Keep the scope tight instead.
    //
    // What DOES hold the skills honest is a different check: every `/command`
    // in the manual layer must resolve to a skill directory (`skill-missing`,
    // above), so the map and the skills cannot drift apart.
    files: [
      "constitution/shared-invariants.md",
      "constitution/shared-code-craft.md",
    ],
    deny: [
      // Your vocabulary first: the leaks only you can enumerate.
      ...localVocabulary.map(denyEntryFromTerms),
      {
        id: "product-hostname",
        scope: "prose",
        // No `sh`: every shell script in the tree ends in it, so a TLD
        // alternation containing `sh` reads `check.sh` as a hostname and
        // reports a real leak under the wrong id, with a hint about deployment
        // addresses. Script paths are covered by `repo-path`/`tool-invocation`.
        re: /\b(?:[a-z0-9-]+\.)+(?:com|dev|io|app|net|org)\b/i,
        reason:
          "A hostname is deployment-specific, and the framework has no deployment. Describe the role ('the published origin'), not the address.",
      },
      {
        id: "vendor-name",
        scope: "prose",
        // Vendors and tools that would bind a rule to one stack. Extend it with
        // whatever your local articles legitimately name — the point is that
        // the SHARED file may not.
        // Deliberately excluded, though they are real vendors: "Linear" and
        // "Go" are ordinary English first. A deny-list entry that fires on
        // prose trains people to ignore the guard.
        re: /\b(?:Anthropic|Claude|Gemini|OpenAI|Copilot|GitHub|GitLab|Bitbucket|Jira|Vercel|Netlify|Cloudflare|Terraform|Docker|Kubernetes|Postgres(?:QL)?|MySQL|Redis|Vitest|Mocha|Pytest|JUnit|Cypress|Playwright|Selenium|Cucumber|Stryker|ESLint|Biome|Prettier|Husky|Turborepo|Gradle|Maven)\b/i,
        reason:
          "Naming a vendor or tool binds the rule to this stack. State what the mechanism must achieve; the tool that achieves it belongs in a local-* article.",
      },
      {
        id: "tool-invocation",
        scope: "prose",
        // No `go` and no `make`: "findings go to humans" and "make it pass" are
        // English, not invocations, and a guard that cries wolf on prose gets
        // switched off. The cost is an accepted gap, stated plainly: `go test`
        // and `make check` are NOT caught. If your shared layer is at risk of
        // naming them, add them here and accept the prose noise.
        re: /\b(?:pnpm|npm|npx|yarn|bun|pip|poetry|cargo|mvn|gradle|git|gh|terraform|docker|kubectl)\s+[a-z][\w:-]*/i,
        reason:
          "A concrete command cannot survive a copy into a repo with a different toolchain. Name the obligation ('the docs gate must pass before push'), not the invocation.",
      },
      {
        id: "slash-command",
        scope: "spans",
        re: /^[([{"']?\/[a-z][a-z0-9-]*/,
        reason:
          "A slash command names a skill that exists in THIS repo's skills directory. The portable rule is the practice, not the command that runs it.",
      },
      {
        id: "repo-path",
        scope: "spans",
        re: /^[\w.@-]+(?:\/[\w.@*-]+)+\/?$/,
        reason:
          "A repo path bakes in this project's layout. Sibling article filenames (no directory separator) are part of the framework and stay legal; anything with a `/` does not.",
      },
    ],
  },
};

/**
 * Policy for the skill-paths validator: skill interiors (SKILL.md + sidecar
 * markdown) must not name repo paths that resolve nowhere. Two exemption
 * shapes, both reviewable here rather than buried in the validator:
 *
 *   - exemptFiles: whole files whose interiors are skipped — for
 *     upstream-verbatim documents this repo is not free to edit.
 *   - exemptTokens: exact path tokens that are legitimately absent until
 *     something creates them. Each entry carries its reason; an entry whose
 *     reason has expired is a line to delete, not to keep.
 */
const skillPaths = {
  exemptFiles: [],
  exemptTokens: [
    // DOGFOOD:BEGIN — this block leaves with the skill when it is declined
    // Created by the dogfood skill's first run in a project that opted in — a
    // report directory no repo carries before its first report.
    "docs/dogfood-reports/",
    // DOGFOOD:END
    // Installed by bootstrap from templates/workflows/ — real in every stamped
    // project, absent in the kit tree the skill also ships from.
    ".github/workflows/ai-review.example.yml",
    // Written by the software factory's `factory install-skill`, never by the
    // kit: /to-tickets' factory deferral tests for its presence (the kit's ADR-0042).
    ".claude/skills/factory-tickets/",
    // …and /to-prd's, for `factory-prd` (PRD-12 slice 3).
    ".claude/skills/factory-prd/",
  ],
};

/**
 * Policy for the mutation-decision advisory: which file is YOUR engineering
 * article once it is stamped. The validator warns (never fails) when that
 * article exists but carries no `**Mutation decision**:` line in either of
 * its two honest forms — a tool with its on-demand command, or an explicit
 * none-with-reason. Point `article` elsewhere if your article lives under a
 * different name; the default follows `claudeMdRefs.constitutionDir`.
 */
const mutationDecision = {
  // article: "constitution/local-engineering.md",
};

/**
 * Policy for the design-brief advisory: the same article, read for the three
 * architecture anchors the 0.15.0 template stamps — `**Paradigm**:`,
 * `**Architectural style**:` and `**Context map**:`. The validator warns
 * (never fails) when the stamped article carries none of them in either
 * honest form — a decision, or an explicit none-with-reason. One recorded
 * anchor is a brief; which ones a project fills is the project's call. Point
 * `article` elsewhere if yours lives under a different name; the default
 * follows `claudeMdRefs.constitutionDir`.
 */
const designBrief = {
  // article: "constitution/local-engineering.md",
};

/**
 * Policy for the housekeeping-due advisory: how long a project may go
 * between housekeeping passes before the gate says so. The diary's Current
 * state table carries a `**Last housekeeping**` row holding the ISO date of
 * the last pass; the validator warns (never fails) once that date is older
 * than `windowDays`, and warns naming the row when the row is absent.
 *
 * The default is a month: long enough that a quiet repo is not nagged on
 * every push, short enough that a manual's drift is caught before a second
 * release ships on top of it. A fast-moving repo may want two weeks; a
 * dormant one, a quarter. Point `diary` elsewhere if yours lives under a
 * different name.
 */
const housekeepingDue = {
  windowDays: 30,
  // diary: "docs/diary.md",
};

/**
 * Policy for the trace-off advisory: which file holds YOUR trace policy, the
 * ignore file, and the trace directory. The validator warns (never fails)
 * when the policy leaves TRACE_DIR empty while the ignore file already
 * ignores the directory — the trace could be on, and nothing says it was
 * decided off. `policyFiles` is an ordered list and the first that exists is
 * read, the way the trace script reaches its policy through a seam.
 *
 * The kit's own tree traces through a never-shipped twin of the policy file,
 * so the kit lists the twin first; in your project the twin does not exist
 * and the list falls through to the shipped file. A repo that keeps its policy
 * elsewhere lists that file first, the same way.
 */
const traceOff = {
  policyFiles: ["scripts/trace.kit.config.sh", "scripts/trace.config.sh"],
  // ignoreFile: ".gitignore",
  // dir: ".trace",
};

/**
 * Policy for the reviewer-unmapped advisory: which file holds YOUR tier
 * mapping. The validator warns (never fails) when that file leaves
 * AGENT_TIER_REVIEWER empty — every review then runs on the author's model.
 * An ordered list, first existing read, for the reason traceOff gives: the
 * kit's twin first, which your project does not have.
 */
const reviewerUnmapped = {
  policyFiles: ["scripts/agents.kit.config.sh", "scripts/agents.config.sh"],
};

/**
 * Policy for the banned-words advisory: the glossary whose "Words this
 * project does not use" section is the list, and the files the scan leaves
 * alone. The scan covers the root manual, every article in the constitution
 * directory, every Markdown file of every skill, and the glossary itself
 * (minus its banned section and its _Avoid_ items, whose job is to write the
 * word); the two shared articles
 * are excluded by default because they arrive verbatim from the kit and are
 * not yours to reword. A use is a warning, never a violation. An entry may
 * carve out a legitimate sense with `Except:` followed by the permitted
 * phrases as code spans — the glossary template shows the shape.
 */
const bannedWords = {
  // glossary: "docs/domain-glossary.md",
  // exclude: ["constitution/shared-invariants.md", "constitution/shared-code-craft.md"],
};

/**
 * Policy for the living-spec rule (the kit's ADR-0012): every requirement in a living
 * spec — a line opening `R<n>.` in `<specsDir>/<area>.md` — must be named, as
 * `<area>/R<n>`, by at least one file these globs match. With no living spec
 * the rule is silent. A requirement no test names FAILS the gate.
 *
 * A glob reads as a shell `case` pattern over the repo-relative path: `*` is
 * any run of characters, `/` included, `?` exactly one; use no brackets. Name
 * the trees your test runner actually runs — a file matched here that no
 * runner executes would let a requirement pass on a name nothing checks.
 *
 * KEEP BOTH VALUES LITERAL — `specsDir` on one line, `testGlobs` one quoted
 * glob per line. The gate's POSIX twin in scripts/check.sh runs where there
 * is no node to import this file with, so it reads these two values by text.
 * A computed list here is one the twin cannot see.
 */
const livingSpec = {
  specsDir: "docs/specs",
  testGlobs: [
    "tests/*",
    "test/*",
    "spec/*",
    "*/tests/*",
    "*/test/*",
    "*/spec/*",
    "*/__tests__/*",
    "*.test.*",
    "*.spec.*",
    "*_test.*",
    "*_spec.*",
    "test_*",
    "*/test_*",
  ],
};

/**
 * skill-ceiling — the most bytes each named SKILL.md may hold. Every byte of a
 * skill is re-read by every agent that runs it, so a skill that grows past its
 * ceiling fails the gate, naming the file, its size and the ceiling. A skill
 * not named here has no ceiling; a ceiling whose file is absent is silent.
 *
 * The first ceilings are the four largest skills' sizes when the rule landed
 * plus a stated margin: 10%, rounded up to the next 1000 bytes. Splitting a
 * skill lowers its ceiling; raising one is this visible policy diff.
 * /pr-iterate's rose 500 bytes for the risk rule's step and report line
 * (PRD-09 slice 1, #905): it sat 3 bytes under 38000, and the step's whole
 * text already lives in its RISK.md.
 * /to-tickets' rose 500 bytes for the risk stamp (PRD-09, T-48, #911): it
 * sat 60 bytes under 35000; the rubric lives in its RISK.md, and what stays
 * is rule 17's pointer, the quiz's check and line, and ticket.write's keys.
 * /review-pr's rose 500 bytes for the detached run's line at its begin
 * (T-207): it sat 14 bytes under 40500, and a review begun detached that
 * read the rule only in its spawn prompt filed its lines under its
 * spawner's run (PR #1087) — the rule belongs where its lines are typed.
 *
 * KEEP IT LITERAL — one `"<repo-relative path>": <bytes>,` per line. The
 * gate's POSIX twin in scripts/check.sh reads this block by text.
 */
const skillCeilings = {
  ".agents/skills/review-pr/SKILL.md": 41000,
  ".agents/skills/to-tickets/SKILL.md": 35500,
  ".agents/skills/pr-iterate/SKILL.md": 38500,
  ".agents/skills/implement/SKILL.md": 27500,
};

/**
 * skill-dated — dated kit evidence a shipped SKILL.md body may not carry: an
 * ISO date, a cite of the kit's own retro, an amendment's issue number. A
 * consumer copies the skill verbatim and reads the kit's dates and history as
 * its own. Every skill home is read (claudeMdRefs.skillsDir, then the
 * default and legacy homes), once per skill name. Fenced blocks are skipped;
 * supporting files beside a SKILL.md are not read. Each pattern is a POSIX ERE with no backslash, so both engines
 * read the same text.
 *
 * knownExceptions are open sites, one `<skill>|<token>` each (the skill
 * by name, so the entry holds at any skill home). Empty since the sweep
 * (#685) removed the last three; a fixed site leaves the list, and the
 * fixture test fails an entry whose file no longer carries its token.
 *
 * KEEP IT LITERAL — one `"<value>",` per line. The gate's POSIX twin in
 * scripts/check.sh reads this block by text.
 */
const skillDated = {
  patterns: [
    "[0-9]{4}-[0-9]{2}-[0-9]{2}",
    "[Tt]he kit's retro",
    "[Aa]mended,? #[0-9]+",
  ],
  knownExceptions: [],
};

/**
 * skill-tools — declared tools, so a spawned subagent may only ever narrow
 * what its spawner may do. Three rules: a SKILL.md with no `allowed-tools`
 * in its frontmatter; an agent type with no `tools:` line (it would inherit
 * every tool); and a skill naming a spawn type — "the `reviewer` agent
 * type" — whose `tools:` holds a tool absent from the skill's
 * `allowed-tools`, named with the skill, the type and the tools outside.
 *
 * agentTypeDirs are where the agent types live, every `*.md` in each one an
 * agent type; `*` stands for one directory. missingAllowedTools is the first
 * rule's severity: "violation", since every skill the kit ships declares its
 * tools (#803); "warning" turns it to one advisory for a project still
 * sweeping its own skills. The other two rules always fail.
 *
 * KEEP IT LITERAL — one `"<value>",` per line in the list, the severity on
 * one line. The gate's POSIX twin in scripts/check.sh reads this block by
 * text.
 */
const skillTools = {
  agentTypeDirs: [
    "adapters/*/agents",
    ".claude/agents",
  ],
  missingAllowedTools: "violation",
};

/**
 * supersession — held both ways between decision records. A record whose
 * "Supersedes / amends" line has a clause opening "supersedes" (whole or a
 * clause) obliges each record it names to carry its id on the "Superseded
 * by" line. recordsDir is where the records live, `NNNN-*.md` each.
 *
 * knownExceptions are open links excused for now, one
 * `<superseded>|<superseding>` each, both records named by file name without
 * `.md` (a bare number would silence a consumer's own records of the same
 * numbers). Empty since the sweep (#686) closed the last two; a closed link
 * leaves the list, and the fixture test fails an entry that is no longer
 * one-sided.
 *
 * KEEP IT LITERAL — one `"<value>",` per line. The gate's POSIX twin in
 * scripts/check.sh reads this block by text.
 */
const supersession = {
  recordsDir: "docs/adr",
  knownExceptions: [],
};

export default { bannedWords, claudeMdRefs, designBrief, housekeepingDue, livingSpec, mutationDecision, reviewerUnmapped, skillCeilings, skillDated, skillPaths, skillTools, supersession, traceOff };
