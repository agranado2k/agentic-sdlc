//! agentic-sdlc — the kit as one program (ADR-0050).
//!
//! `version` prints the shared layer's version the program was built from.
//! `bootstrap` writes the kit files the program carries into the current git
//! repository and runs their own `bootstrap.sh` there: bootstrap is not
//! ported, so it has one live implementation. `after-merge` asks the release
//! feed whatever the day, for the post-merge hook and the landing script.
//! `trace emit` is the decision trace's writer, the first ported tool: it
//! writes the event `scripts/trace.sh emit` forwards to it (PRD-17 R21).
//! Every command but a usage error, `trace emit`, `policy-values`, `gate
//! check`, `gate pass`, `gate report`, `gate rule`, `commit-msg`, `suite` and the ported tools (`failure-signature`,
//! `coverage`, `check-table`, `stamp`, `policy`, `vocab`, the guards, `risk`,
//! `ruling`, `forge-broker-kit`, `agent-dispatch`, `agents-lib`, `agents-kit`,
//! `skill-dispatch-kit`, `lens-slice`, `guards-lib`, `worktree-cleanup`, `task`, `catalogue`, `mutation-delta`,
//! `mutation-delta-ci`, `land-kit` save after a landing off the lane, and the hooks
//! `root-guard`, `pre-commit`, `pre-push` and the adapter's trace hooks) may
//! print one release line on stderr (`nudge`),
//! never touching its stdout or exit status; an emit runs from hooks many
//! times a minute, so it asks no feed, and nor does `gate check`, the mode
//! switch a kit gate hands a would-block case to (PRD-19, the kit's
//! ADR-0058), nor `gate pass`, its call on a pass, nor `commit-msg`, the
//! commit gate, nor `policy-values`, which
//! reads a policy file to its values without running it (PRD-18), nor `suite`, the suite
//! runner, which runs every `tests/*.sh` and records one `suite.run` naming
//! the tree it ran on, nor `lookup`, which says whether a push or a pull
//! request opening was already taken, before it is retried (PRD-21), nor
//! `evidence`, which scores the change since a base with a code-quality tool
//! and records the scores (PRD-20). `update`
//! lists the releases since the project's and replaces the program on a
//! `yes`, then hands over to the new program's `update --migrate`, which
//! commits each release's migration on a review branch.

mod acceptance;
mod agent_dispatch;
mod agents;
mod archive;
mod behavior_delta;
mod budget;
mod catalogue;
mod check_table;
mod checkout;
mod commit_gate;
mod coverage;
mod ere;
mod evidence;
mod failure_signature;
mod forge_broker;
mod gate;
mod gate_report;
mod gate_standing;
mod guards;
mod held;
mod history;
mod idempotency;
mod json;
mod land;
mod lens_slice;
mod lookup;
mod migrate;
mod mutation_delta;
mod nudge;
mod policy;
mod policy_reader;
mod pre_commit;
mod pre_push;
mod requirement;
mod risk;
mod root_guard;
mod ruling;
mod sha256;
mod sibling;
mod skill_dispatch;
mod spawn;
mod stamp;
mod suite;
mod task;
mod trace;
mod trace_hooks;
mod update;
mod version;
mod vocab;
mod worker_prompt;
mod worktree_cleanup;
#[cfg(test)]
mod tests;

use archive::Entry;
use std::ffi::OsString;
use std::fs;
use std::os::unix::fs::{symlink, PermissionsExt};
use std::path::{Path, PathBuf};
use std::process::ExitCode;

const VERSION: &str = env!("AGENTIC_SDLC_VERSION");
static KIT: &[u8] = include_bytes!(concat!(env!("OUT_DIR"), "/kit.bin"));
static HISTORY: &[u8] = include_bytes!(concat!(env!("OUT_DIR"), "/history.bin"));

const USAGE: &str = "usage: agentic-sdlc version
       agentic-sdlc after-merge
       agentic-sdlc trace emit kind=<kind> [<field>=<value> …] [data.<key>=<value> …] [--blob <file>|-] [--dry-run]
       agentic-sdlc policy-values <file|->
       agentic-sdlc gate check <gate> --subject <type:ref> --branch <name> --reason <cause> [--base <ref>]
       agentic-sdlc gate pass <gate> --subject <type:ref> --branch <name> [--base <ref>]
       agentic-sdlc gate report <gate> | rule <event> right|wrong
       agentic-sdlc commit-msg <message-file>
       agentic-sdlc suite
       agentic-sdlc lookup push|pr-open
       agentic-sdlc evidence crap --base <ref>
       agentic-sdlc failure-signature sign <name> [<log>|-] | streak <state-file>
       agentic-sdlc coverage <prd-body-file> <ticket-file>...
       agentic-sdlc check-table [--paths <file>] <pr-body-file> <ticket-body-file>
       agentic-sdlc vocab [check] [--writer <w>] [<line> …] | fields
       agentic-sdlc stamp <issue-number> | T-<n>
       agentic-sdlc policy read <path> --base <ref> | touched <base> <head> | thresholds --base <ref> | value <name> [--base <ref>]
       agentic-sdlc acceptance-guard check <base> <head> | tests <ticket> --base <ref> | held --base <ref>
       agentic-sdlc tdd-pairing-guard <base-ref> <head-ref> [--label <text>] [--hint <text>]
       agentic-sdlc tdd-pairing-guard-ci
       agentic-sdlc behavior-delta [<base-ref>]
       agentic-sdlc risk <base> <head> --pr <N> [--ticket <N>|T-<n>] [--ticket-file <path>]
       agentic-sdlc ruling <PR> <A2-n> keep|change [--head <commit>] | <PR> --unruled [--head <commit>] | <PR> --defaults --base <ref> [--head <commit>]
       agentic-sdlc land-kit <PR#> [the landing script's options] | --escapes
       agentic-sdlc forge-broker-kit <PR> <report|-> [--dry-run|--validate] [--commit <sha>] [--model <id>] [--harness <name>] [--verifier --rung <rung> --provider <token> --staged <dir>]
       agentic-sdlc agent-dispatch <tier> [domain] (--prompt-file <path> | --prompt <text>) [--set NAME=VALUE …] [--set-file NAME=path …] [--timeout <seconds>] [--budget-tasks <n>] [--budget-memory <MiB>] [--no-budget] [--dry-run]
       agentic-sdlc agents-lib [--model|--harness] <tier> [domain] | --ids | --session-cap <n>
       agentic-sdlc agents-kit [--model|--harness|--alias|--rung] <tier> [domain] | --policy | --ids | --session-cap <n>
       agentic-sdlc skill-dispatch-kit <skill> [--tier <tier> [--domain <token>]] [--ticket <N>|T-<n>] [--prompt <text> | --prompt-file <path>] [--set NAME=VALUE …] [--set-file NAME=path …] [--ticket-file <path> [--worktree <dir> --base <ref> [--rung-done|--deliver|--restart]]] [--pr <N> [--pr-body <file>] [--spawn-failed <model>]] [--dry-run] | --tier-of <skill> | --phase-tier <phase>
       agentic-sdlc root-guard
       agentic-sdlc pre-commit
       agentic-sdlc pre-push [<remote> <url>]
       agentic-sdlc session-start | session-end | subagent-stop | spawn-guard | tool-pre | tool-pre-guard | tool-post
       agentic-sdlc worktree-cleanup [--dry-run]
       agentic-sdlc task start <repository> <contract> | status <repository>
       agentic-sdlc catalogue check <repository> [<declaration>]
       agentic-sdlc mutation-delta [--list] [<base-ref>]
       agentic-sdlc mutation-delta-ci
       agentic-sdlc lens-slice <base-ref> <out-dir> | --areas
       agentic-sdlc guards-lib <function> [<argument> …]
       agentic-sdlc update [--migrate]
       agentic-sdlc bootstrap [bootstrap.sh's options] [\"My Project\" [\"One line.\"]]";

fn main() -> ExitCode {
    let raw: Vec<OsString> = std::env::args_os().skip(1).collect();
    if let Some(code) = raw.first().and_then(|a| a.to_str()).and_then(|name| run_bytes(name, &raw[1..])) {
        return ExitCode::from(code);
    }
    match text_args(&raw) {
        Ok(args) => run_text(&args),
        Err(position) => {
            eprintln!("agentic-sdlc: argument {position} is not valid UTF-8");
            ExitCode::from(2)
        }
    }
}

/// The wave-1 ports (T-115 to T-118): each sh file forwards here, byte for
/// byte its own lines, so none asks the feed. They read their arguments as
/// bytes, so they are the one place a non-UTF-8 argument is not refused
/// (T-230); `None` for every other command.
fn run_bytes(name: &str, args: &[OsString]) -> Option<u8> {
    Some(match name {
        "failure-signature" => failure_signature::run(args),
        "coverage" => coverage::run(args),
        "check-table" => check_table::run(args),
        "vocab" => vocab::run(args),
        "stamp" => stamp::run(args),
        "policy" => policy_reader::run(args),
        // The guards (T-118), closing wave 1.
        "acceptance-guard" => acceptance::run(args),
        "tdd-pairing-guard" => guards::pairing_run(args),
        "tdd-pairing-guard-ci" => guards::ci_run(args),
        "behavior-delta" => behavior_delta::run(args),
        // The risk rule and the ruling recorder (T-120), opening wave 3.
        "risk" => risk::run(args),
        "ruling" => ruling::run(args),
        // The landing script (T-121), closing wave 3: `land-kit` is its
        // forward's name, `land` the ticket's.
        "land-kit" | "land" => land::run(args),
        // The forge broker (T-123), the first of wave 4: a kit-only tool.
        "forge-broker-kit" => forge_broker::run(args),
        // The lens slicer and the guards library, whose last sh sourcer it
        // was (T-122): wave 4.
        "lens-slice" => lens_slice::run(args),
        "guards-lib" => guards::lib_run(args),
        // The agent dispatcher (T-125), the worker's budget with it.
        "agent-dispatch" => agent_dispatch::run(args),
        // The skill dispatcher (T-124): a kit-only tool.
        "skill-dispatch-kit" => skill_dispatch::run(args),
        // The tier resolver and the kit's wrapper over it (T-126).
        "agents-lib" => agents::run(args),
        "agents-kit" => agents::kit::run(args),
        // The root guard and the git hooks (T-127), opening wave 5: they run
        // on every tool call, commit and push.
        "root-guard" => root_guard::run(),
        "pre-commit" => pre_commit::run(),
        "pre-push" => pre_push::run(),
        // The adapter's trace hooks and its two trace-side guards (T-128).
        "session-start" | "session-end" | "subagent-stop" | "spawn-guard" | "tool-pre" | "tool-pre-guard" | "tool-post" => trace_hooks::run(name),
        // The worktree cleanup, the task contract, the catalogue check and
        // the node-ts adapter's mutation delta (T-129), wave 5.
        "worktree-cleanup" => worktree_cleanup::run(args),
        "task" => task::run(args),
        "catalogue" => catalogue::run(args),
        "mutation-delta" => mutation_delta::run(args),
        "mutation-delta-ci" => mutation_delta::ci_run(),
        _ => return None,
    })
}

/// Every argument as text, or the 1-based position of the first that is not
/// valid UTF-8: a command that reads text refuses it rather than run on a
/// lossily replaced path (T-230).
fn text_args(raw: &[OsString]) -> Result<Vec<String>, usize> {
    raw.iter()
        .enumerate()
        .map(|(i, a)| a.to_str().map(str::to_owned).ok_or(i + 1))
        .collect()
}

/// The commands that read their arguments as text, every one already checked.
fn run_text(args: &[String]) -> ExitCode {
    match args.first().map(String::as_str) {
        Some("version") if args.len() == 1 => {
            nudge::warn_newer_project(VERSION);
            println!("agentic-sdlc {VERSION}");
            nudge::daily(VERSION);
            ExitCode::SUCCESS
        }
        Some("after-merge") if args.len() == 1 => {
            nudge::after_merge(VERSION);
            ExitCode::SUCCESS
        }
        // Forwarded by `scripts/trace.sh`, every subcommand is the program's
        // (T-119); called directly, the variable unset or empty, `trace emit`
        // keeps the environment's context.
        Some("trace") if std::env::var_os("AGENTIC_SDLC_SCRIPT").is_some_and(|s| !s.is_empty()) => ExitCode::from(trace::sh::main(&args[1..])),
        Some("trace") if args.get(1).map(String::as_str) == Some("emit") => ExitCode::from(trace::emit(&args[2..])),
        // A policy file is read by every ported tool on every call: no feed.
        Some("policy-values") => ExitCode::from(policy::run(&args[1..])),
        // A gate runs from hooks on every change, so it asks no feed either.
        Some("gate") if args.get(1).map(String::as_str) == Some("check") => ExitCode::from(gate::check(&args[2..])),
        Some("gate") if args.get(1).map(String::as_str) == Some("pass") => ExitCode::from(gate::pass(&args[2..])),
        // The report's last line is its verdict, so neither asks the feed.
        Some("gate") if args.get(1).map(String::as_str) == Some("report") => ExitCode::from(gate_report::report(&args[2..])),
        Some("gate") if args.get(1).map(String::as_str) == Some("rule") => ExitCode::from(gate_report::rule(&args[2..])),
        // The commit-msg hook's call: it runs on every commit, so no feed.
        Some("commit-msg") => ExitCode::from(commit_gate::run(&args[1..])),
        // The suite's stdout is its record of each script, so it asks no feed.
        Some("suite") => ExitCode::from(suite::run(&args[1..])),
        // Asked between an attempt and its retry: its answer alone, no feed.
        Some("lookup") => ExitCode::from(lookup::run(&args[1..])),
        // A gate will read its last line as the outcome, so no feed.
        Some("evidence") => ExitCode::from(evidence::run(&args[1..])),
        // No newer-project warning here: `update` is its remedy.
        Some("update") if args.len() == 1 => update::run(),
        Some("update") if args.len() == 2 && args[1] == "--migrate" => migrate::run(VERSION, HISTORY),
        Some("bootstrap") => {
            nudge::warn_newer_project(VERSION);
            let code = bootstrap(&args[1..]).unwrap_or_else(|why| {
                eprintln!("agentic-sdlc bootstrap: {why}");
                ExitCode::FAILURE
            });
            nudge::daily(VERSION);
            code
        }
        _ => {
            eprintln!("{USAGE}");
            ExitCode::from(2)
        }
    }
}

/// Write the carried kit into the repository the caller stands in, then hand
/// over to its `bootstrap.sh` with the caller's arguments and streams. The
/// exit status is bootstrap's own.
fn bootstrap(args: &[String]) -> Result<ExitCode, String> {
    refuse_adopt(args)?;
    let root = project_root()?;
    let entries = archive::decode(KIT)?;
    let taken = collisions(&root, &entries);
    if !taken.is_empty() {
        return Err(format!(
            "refusing to overwrite what is already in {}: {} — bootstrap a new, empty repository",
            root.display(),
            taken.join(", ")
        ));
    }
    for entry in &entries {
        unpack(&root, entry).map_err(|e| format!("cannot write {}: {e}", entry.path()))?;
    }
    let status = crate::spawn::command("sh")
        .arg("bootstrap.sh")
        .args(args)
        .current_dir(&root)
        .status()
        .map_err(|e| format!("cannot run sh bootstrap.sh: {e}"))?;
    Ok(status.code().map_or(ExitCode::FAILURE, |c| ExitCode::from(c as u8)))
}

/// The adopt arm runs a kit clone's bootstrap from inside another repository;
/// writing the kit into that repository first would be wrong, so it is
/// refused before anything is written.
fn refuse_adopt(args: &[String]) -> Result<(), String> {
    if args.iter().any(|a| a == "--adopt") {
        return Err("--adopt is not supported by the program yet: clone the kit at its release tag \
                    and run sh <clone>/bootstrap.sh --adopt from inside your repository"
            .into());
    }
    Ok(())
}

fn project_root() -> Result<PathBuf, String> {
    let out = crate::spawn::command("git")
        .args(["rev-parse", "--show-toplevel"])
        .output()
        .map_err(|e| format!("cannot run git: {e}"))?;
    if !out.status.success() {
        return Err("not inside a git repository. Run `git init` first — bootstrap wires a git hook".into());
    }
    Ok(PathBuf::from(String::from_utf8_lossy(&out.stdout).trim_end()))
}

/// The kit paths something already occupies under `root`, in archive order.
fn collisions(root: &Path, entries: &[Entry]) -> Vec<String> {
    entries
        .iter()
        .map(Entry::path)
        .filter(|p| fs::symlink_metadata(root.join(p)).is_ok())
        .map(str::to_string)
        .collect()
}

fn unpack(root: &Path, entry: &Entry) -> std::io::Result<()> {
    let dest = root.join(entry.path());
    if let Some(parent) = dest.parent() {
        fs::create_dir_all(parent)?;
    }
    match entry {
        Entry::File { mode, data, .. } => {
            fs::write(&dest, data)?;
            fs::set_permissions(&dest, fs::Permissions::from_mode(*mode))
        }
        Entry::Link { target, .. } => symlink(target, &dest),
    }
}
