//! `mutation-delta` and `mutation-delta-ci` — the node-ts adapter's
//! differential mutation diagnostic and its pull-request comment (PRD-18,
//! T-129). The ports of `mutation-delta.sh` and `mutation-delta-ci.sh` under
//! `adapters/node-ts/mutation/`, whose files are now their forwards; what the
//! two answer, and why neither is a gate, is written in those files' headers.
//!
//! The mutation policy is read through the policy-file parser, never sourced:
//! any line but a comment, a blank or an assignment is exit 78, and a name the
//! file does not assign is not taken from the environment. Patterns are
//! matched by `grep -E` and the scope sorted by `sort -u`, in the caller's
//! locale; the report is read by the formatter beside the forward, the event
//! payload by `jq`.

use crate::behavior_delta::git;
use crate::guards::{print, read_policy, Load, Policy};
use crate::requirement::{self as req, cat, chomp, env_nonempty, grep, is_file, join, lines, path, physical, sort_u, toplevel};
use crate::sibling::{say_err, say_out, shell_line, status, through};
use std::ffi::OsString;
use std::os::fd::AsFd;
use std::os::unix::ffi::OsStringExt;
use std::process::Stdio;

type Step<T> = Result<T, u8>;

const DIR: &str = "adapters/node-ts/mutation";

/// The policy, from the one place that gives it. A named file that does not
/// exist is an error, and so is none at all: there is no default answer to
/// which package to mutate.
fn policy(root: &[u8], here: &[u8]) -> Step<Policy> {
    let own = join(root, "scripts/mutation.config.sh");
    let beside = join(here, "mutation.config.sh");
    let file = if let Some(named) = env_nonempty("MUTATION_CONFIG") {
        if !is_file(&named) {
            say_err(&cat(&[b"mutation-delta: MUTATION_CONFIG=", &named, b" does not exist."]));
            return Err(2);
        }
        named
    } else if is_file(&own) {
        own
    } else if is_file(&beside) {
        beside
    } else {
        say_err(b"mutation-delta: no mutation.config.sh found.");
        say_err(&cat(&[b"  Looked at: $MUTATION_CONFIG, ", &own, b", ", &beside]));
        say_err(b"  Copy the example: cp adapters/node-ts/mutation/mutation.config.sh.example scripts/mutation.config.sh");
        return Err(2);
    };
    match read_policy(&file) {
        Load::Loaded(p) => Ok(p),
        Load::Exit(code) => Err(code),
        Load::Unconfigured | Load::Closed(_) => Err(2),
    }
}

/// `${NAME:-default}` of a policy's name.
fn or<'a>(value: &'a [u8], default: &'a [u8]) -> &'a [u8] {
    if value.is_empty() {
        default
    } else {
        value
    }
}

/// The mutable source files changed since `base`, package-relative — what the
/// runner's `--mutate` is resolved against — sorted, one a line. A deleted
/// file cannot be mutated.
fn scope(p: &Policy, pkg: &[u8], base: &[u8]) -> Vec<u8> {
    let changed = git(&[b"diff", b"--name-only", b"--diff-filter=d", base, b"HEAD", b"--", &join(pkg, "src")]).1;
    let mut changed = grep("-E", or(p.get("MUTATION_SRC_RE"), b"\\.ts$"), &changed);
    let exclude = p.get("MUTATION_SRC_EXCLUDE_RE");
    if !exclude.is_empty() {
        changed = grep("-Ev", exclude, &changed);
    }
    let lead = join(pkg, "");
    let kept: Vec<&[u8]> = lines(&changed).into_iter().map(|l| l.strip_prefix(&lead[..]).unwrap_or(l)).filter(|l| !l.is_empty()).collect();
    if kept.is_empty() {
        Vec::new()
    } else {
        sort_u(&kept.join(&b'\n'))
    }
}

/// The policy's command prefix as words: `%s` is the package's name, `%%` a
/// percent sign, and blanks divide the words.
fn prefix(template: &[u8], name: &[u8]) -> Vec<Vec<u8>> {
    let mut line = Vec::new();
    let mut rest = template;
    let mut name = Some(name);
    while let Some((&c, after)) = rest.split_first() {
        rest = match (c, after.first()) {
            // A second `%s` has no argument left, and printf gives it nothing.
            (b'%', Some(b's')) => {
                line.extend_from_slice(name.take().unwrap_or_default());
                &after[1..]
            }
            (b'%', Some(b'%')) => {
                line.push(b'%');
                &after[1..]
            }
            _ => {
                line.push(c);
                after
            }
        };
    }
    line.split(u8::is_ascii_whitespace).filter(|w| !w.is_empty()).map(<[u8]>::to_vec).collect()
}

/// The mutation run over `mutate`, everything it says on stderr so stdout
/// stays the summary: its exit status. A workspace's prefix routes the run
/// into the package from where the caller stands; with none, the run starts
/// inside the package.
fn mutate(p: &Policy, dir: &[u8], mutate: &[u8]) -> u8 {
    let words = prefix(p.get("MUTATION_EXEC"), p.get("MUTATION_PKG_NAME"));
    let run: [&[u8]; 7] = [b"stryker", b"run", b"--mutate", mutate, b"--reporters", b"json", b"--allowEmpty"];
    let words: Vec<&[u8]> = words.iter().map(Vec::as_slice).chain(run).collect();
    let mut c = if words.len() > run.len() {
        through(words[0], &words[1..])
    } else {
        let mut c = through(b"npx", &words);
        c.current_dir(path(dir));
        c
    };
    c.stdout(std::io::stderr().as_fd().try_clone_to_owned().map_or_else(|_| Stdio::null(), Stdio::from));
    say_err(b"");
    status(&mut c)
}

fn delta(args: &[Vec<u8>]) -> Step<u8> {
    let mut list = false;
    let mut base_ref: &[u8] = b"origin/main";
    for arg in args {
        match arg.as_slice() {
            b"--list" => list = true,
            a if a.starts_with(b"-") => {
                say_err(&cat(&[b"unknown option: ", a]));
                return Err(2);
            }
            a => base_ref = a,
        }
    }
    let here = req::forward_dir_of("mutation-delta", &format!("{DIR}/mutation-delta.sh"))?;
    let here = physical(&here).unwrap_or(here);
    let Some(root) = toplevel(None) else {
        say_err(b"mutation-delta: not inside a git repository.");
        return Err(1);
    };
    let p = policy(&root, &here)?;
    let pkg = p.get("MUTATION_PKG_DIR");
    if pkg.is_empty() {
        say_err("mutation-delta: MUTATION_PKG_DIR is empty \u{2014} say which package to mutate.".as_bytes());
        return Err(2);
    }
    let (Some(0), base) = git(&[b"merge-base", base_ref, b"HEAD"]) else {
        say_err(&cat(&[b"mutation-delta: cannot resolve merge-base(", base_ref, b", HEAD)."]));
        return Err(1);
    };
    let changed = scope(&p, pkg, &base);
    let branch = git(&[b"rev-parse", b"--abbrev-ref", b"HEAD"]).1;
    let short = git(&[b"rev-parse", b"--short", &base]).1;
    say_out(&cat(&["# Mutation delta \u{2014} ".as_bytes(), &branch, b" vs ", base_ref, b" (merge-base ", &short, b")"]));
    if changed.is_empty() {
        print("\nNo mutable source changed on this branch \u{2014} mutation run skipped.\n".as_bytes());
        return Ok(0);
    }
    let files = lines(&changed);
    print(&cat(&[format!("\n## Scope ({} changed source file(s) in ", files.len()).as_bytes(), pkg, b")\n"]));
    for f in &files {
        say_out(&cat(&[b"  ", f]));
    }
    if list {
        return Ok(0);
    }
    let dir = cat(&[&root, b"/", pkg]);
    let report = cat(&[&dir, b"/", or(p.get("MUTATION_REPORT"), b"reports/mutation/mutation.json")]);
    // An old report that stays would be read as this run's.
    match status(&mut through(b"rm", &[b"-f", &report])) {
        0 => {}
        failed => return Err(failed),
    }
    let ended = mutate(&p, &dir, &files.join(&b','));
    if !is_file(&report) {
        // A diagnostic, never a gate: a failed run is reported, not raised.
        print(&cat(&[
            format!("\nStryker produced no report (exit {ended}) \u{2014} see the run output above.\nExpected it at ").as_bytes(),
            &report,
            b".\nIf the run itself looked fine, check that stryker.config.mjs does NOT set\n\
              `jsonReporter.fileName` to something other than MUTATION_REPORT \xe2\x80\x94 this script\n\
              reads the path the config file names and nothing else.\n",
        ]));
        return Ok(0);
    }
    print(b"\n");
    Ok(status(&mut through(b"node", &[&join(&here, "mutation-delta-report.mjs"), &report])))
}

const MARKER: &[u8] = b"<!-- mutation-delta -->";
const LABEL: &[u8] = b"mutation-check";

/// The first line the sh tool's environment check stood on.
const ENV_LINE: usize = 29;

/// A program's stdout as `$(…)` keeps it, `input` on its stdin and its stderr
/// the caller's; its status when it failed.
fn said(program: &str, args: &[&[u8]], input: &[u8]) -> Step<Vec<u8>> {
    match req::filter(program, args, input, &[]) {
        (Some(0), out) => Ok(chomp(out)),
        (Some(code), _) => Err(code as u8),
        (None, _) => {
            say_err(format!("mutation-delta-ci: {program} could not be run").as_bytes());
            Err(127)
        }
    }
}

/// Whether the event asks for a run: `labeled` only when THIS event added the
/// label — it fires again for every other label on a pull request that keeps
/// ours — and any other action when the pull request carries it now. The
/// skip's one line otherwise.
fn asked_for(event: &[u8]) -> Step<Result<(), Vec<u8>>> {
    let skip = |why: &[&[u8]]| Ok(Err(cat(&["::notice title=Mutation delta::skipped \u{2014} ".as_bytes(), &why.concat()])));
    if said("jq", &[b"-r", b".action // empty", event], b"")? == b"labeled" {
        let added = said("jq", &[b"-r", b".label.name // empty", event], b"")?;
        if added != LABEL {
            return skip(&[b"this event added '", &added, b"', not '", LABEL, b"'."]);
        }
    } else if said("jq", &[b"-e", b"--arg", b"l", LABEL, b"[.pull_request.labels[]?.name] | index($l)", event], b"").is_err() {
        return skip(&[b"this pull request does not carry the '", LABEL, b"' label."]);
    }
    Ok(Ok(()))
}

/// The delta the script beside the forward prints, a project's own copy of it
/// included, its stderr the caller's; its status when it failed.
fn own_delta(here: &[u8], base: &[u8]) -> Step<Vec<u8>> {
    let script = join(here, "mutation-delta.sh");
    match through(&script, &[base]).stdin(Stdio::null()).stderr(Stdio::inherit()).output() {
        Ok(o) if o.status.success() => Ok(chomp(o.stdout)),
        Ok(o) => Err(crate::stamp::code(o.status) as u8),
        Err(e) => {
            say_err(&cat(&[b"mutation-delta-ci: cannot run ", &script, format!(": {e}").as_bytes()]));
            Err(126)
        }
    }
}

/// The comment around one delta.
fn comment(delta: &[u8]) -> Vec<u8> {
    cat(&[
        &cat(&[MARKER, b"\n## Mutation delta\n\n```\n", delta, b"\n```\n"]),
        "\n<sub>A **diagnostic, never a gate**: it gates no merge and is not a required check. \
         Each survivor is behaviour this branch's tests do not enforce \u{2014} strengthen the test, or say why the mutant is equivalent. \
         Pushing again refreshes this comment; removing the `"
            .as_bytes(),
        LABEL,
        b"` label stops it. Locally: `scripts/mutation-delta.sh`.</sub>\n",
    ])
}

fn ci(here: &[u8]) -> Step<u8> {
    for (at, name) in ["GITHUB_EVENT_PATH", "GITHUB_REPOSITORY"].into_iter().enumerate() {
        if env_nonempty(name).is_none() {
            // In a subshell: bash ends a script on this check with 1 and a
            // `-c` string with 127, and the sh tool was a script.
            let check = format!("(: \"${{{name}:?not set \u{2014} this script runs inside a GitHub Actions pull_request event}}\")");
            return Err(shell_line(ENV_LINE + at, &check, &[]));
        }
    }
    let event = env_nonempty("GITHUB_EVENT_PATH").unwrap_or_default();
    let repository = env_nonempty("GITHUB_REPOSITORY").unwrap_or_default();
    if let Err(why) = asked_for(&event)? {
        say_out(&why);
        return Ok(0);
    }
    let pr = said("jq", &[b"-r", b".pull_request.number // empty", &event], b"")?;
    let base = said("jq", &[b"-r", b".pull_request.base.sha // empty", &event], b"")?;
    if pr.is_empty() || base.is_empty() {
        say_err(&cat(&[
            b"::error title=Mutation delta::the event payload names no pull request (number='",
            &pr,
            b"', base='",
            &base,
            "') \u{2014} this job only runs on `pull_request`.".as_bytes(),
        ]));
        return Err(1);
    }
    // The commit the pull request forked from, so the run is its own changes.
    let delta = own_delta(here, &base)?;
    say_out(&delta);

    // One comment per pull request, found by its marker and never by author:
    // every workflow's token posts as the same bot. A forge that cannot list
    // the comments reads as none, and a new one is posted.
    let listed = req::filter("gh", &[b"api", b"--paginate", &cat(&[b"repos/", &repository, b"/issues/", &pr, b"/comments"])], b"", &[]).1;
    let find: &[u8] = b"map(select((.body // \"\") | contains($m))) | .[0].id // empty";
    let found = req::filter("jq", &[b"-r", b"--arg", b"m", MARKER, find], &listed, &[]).1;
    let existing = lines(&found).first().map_or(Vec::new(), |l| l.to_vec());
    let payload = said("jq", &[b"-Rs", b"{body: .}"], &comment(&delta))?;
    let (method, at): (&[u8], _) = if existing.is_empty() {
        (b"POST", cat(&[b"repos/", &repository, b"/issues/", &pr, b"/comments"]))
    } else {
        (b"PATCH", cat(&[b"repos/", &repository, b"/issues/comments/", &existing]))
    };
    let answered = said("gh", &[b"api", b"--method", method, &at, b"--input", b"-", b"--silent"], &payload)?;
    if !answered.is_empty() {
        say_out(&answered);
    }
    say_out(&if existing.is_empty() {
        cat(&[b"::notice title=Mutation delta::posted the mutation delta on PR #", &pr, b"."])
    } else {
        cat(&[b"::notice title=Mutation delta::updated comment ", &existing, b" on PR #", &pr, b"."])
    });
    Ok(0)
}

/// `agentic-sdlc mutation-delta [--list] [<base-ref>]`, its exit status.
pub fn run(args: &[OsString]) -> u8 {
    delta(&args.iter().map(|a| a.clone().into_vec()).collect::<Vec<_>>()).unwrap_or_else(|code| code)
}

/// `agentic-sdlc mutation-delta-ci`, its exit status; it takes no argument.
pub fn ci_run() -> u8 {
    req::forward_dir_of("mutation-delta-ci", &format!("{DIR}/mutation-delta-ci.sh")).and_then(|here| ci(&here)).unwrap_or_else(|code| code)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_prefix_names_the_package_and_divides_at_blanks() {
        let words = |t: &[u8]| prefix(t, b"domain").join(&b'|');
        assert_eq!(words(b"pnpm --filter %s exec"), b"pnpm|--filter|domain|exec");
        assert_eq!(words(b"npm  --workspace=%s exec -- %s 100%% %d"), b"npm|--workspace=domain|exec|--|100%|%d");
        assert_eq!(words(b""), b"");
        assert_eq!(words(b"  "), b"");
    }

    #[test]
    fn a_comment_opens_on_the_marker_it_is_found_by() {
        let c = comment(b"line");
        assert!(c.starts_with(b"<!-- mutation-delta -->\n## Mutation delta\n\n```\nline\n```\n"));
        assert!(c.ends_with(b"`scripts/mutation-delta.sh`.</sub>\n"));
    }
}
