//! The gate `root-guard-open` (PRD-19 R16, R17; the kit's ADR-0058): the calls
//! the root guard cannot judge, let through or refused as the gate's mode
//! says. The mode, the escape and the events are `gate`'s.

use crate::checkout::git_path;
use crate::gate;
use crate::requirement::{path, toplevel};
use crate::trace;
use std::path::{Path, PathBuf};

pub struct Gate {
    top: Option<PathBuf>,
    branch: String,
}

impl Gate {
    /// The gate, judged with the scripts of the hook's own checkout: a hook
    /// runs on every call, so it never runs those of the worktree or the
    /// repository the caller stands in. The branch is the caller's where it
    /// stands in this repository. A hook that lies in no repository has only
    /// the caller's checkout to judge from. None for a caller in another
    /// repository where the hook's has no gates policy at its base: nothing
    /// says how to judge (ADR-0066).
    pub fn from(hooks: &[u8]) -> Option<Gate> {
        let caller = trace::toplevel();
        let here = Path::new(".");
        let Some(own) = toplevel(Some(hooks)).map(|t| path(&t).to_path_buf()) else {
            return Some(Gate { top: caller, branch: gate::branch_at(here) });
        };
        let common = |dir: &[u8]| git_path(dir, b"--git-common-dir");
        let ours = caller.is_some() && common(b".") == common(hooks);
        if caller.is_some() && !ours && !adopted(&own) {
            return None;
        }
        let branch = gate::branch_at(if ours { here } else { &own });
        Some(Gate { top: Some(own), branch })
    }

    /// A call the guard cannot judge, the exit status: 0 through, 2 refused.
    pub fn case(&self, cause: &str) -> u8 {
        let call = self.call(cause);
        let mode = gate::mode(self.top(), &call);
        if gate::would_block(self.top(), &call, mode) == 0 {
            return 0;
        }
        let why = match cause {
            "unparsed" => "it cannot parse the tool call",
            "unresolved" => "it cannot resolve the root checkout",
            _ => "it cannot load hook.lib.sh, the library beside it",
        };
        eprintln!("x root-guard: {why}, and its gate root-guard-open refuses such a call in enforce.\n  Report it to the operator: the gate's mode is a line of scripts/gates.config.sh at the base branch.");
        2
    }

    /// A call the guard read, which ends a run of blocks.
    pub fn pass(&self) {
        let call = self.call("");
        if gate::mode(self.top(), &call) != gate::Mode::Off {
            gate::passed(self.top(), &call);
        }
    }

    fn top(&self) -> Option<&Path> {
        self.top.as_deref()
    }

    /// The gate's call, made from the top of the checkout it judges from: a
    /// relative trace policy is named from there, and the caller may stand
    /// anywhere.
    fn call(&self, cause: &str) -> gate::Call {
        if let Some(top) = self.top() {
            let _ = std::env::set_current_dir(top);
        }
        // An unconfigured trace is no news on a hook that runs on every call.
        std::env::set_var("TRACE_QUIET", "1");
        let branch = self.branch.clone();
        gate::Call { gate: "root-guard-open".into(), subject: format!("branch:{branch}"), branch, cause: cause.into(), base: None }
    }
}

/// Whether the checkout's base holds a gates policy, a base that cannot be
/// read counted as one: the gate then fails closed.
fn adopted(top: &Path) -> bool {
    let top_arg = top.to_string_lossy();
    let git = |args: &[&str]| trace::git(&[&["-C", &*top_arg], args].concat());
    let base = gate::default_base(top).and_then(|b| git(&["rev-parse", "--verify", "--quiet", &format!("{b}^{{commit}}")]));
    base.is_none_or(|b| git(&["ls-tree", "--name-only", &b, "--", gate::POLICY]).is_some())
}

#[cfg(test)]
mod tests {
    use super::Gate;
    use crate::gate::OPENED;
    use crate::stamp::Scratch;
    use std::fs;
    use std::io::Write;
    use std::path::Path;
    use std::process::Command;

    fn event(id: &str, kind: &str, gate: &str, branch: &str) -> String {
        format!(r#"{{"v":1,"id":"{id}","kind":"{kind}","data":{{"gate":"{gate}","branch":"{branch}"}}}}"#) + "\n"
    }

    fn append(trace: &Path, day: &str, text: &str) {
        let events = trace.join("events");
        fs::create_dir_all(&events).unwrap();
        let file = events.join(format!("{day}.jsonl"));
        fs::OpenOptions::new().create(true).append(true).open(file).unwrap().write_all(text.as_bytes()).unwrap();
    }

    /// A command run in a directory's own repository, whichever one a git
    /// hook that runs the tests names in the environment.
    fn at<'a>(command: &'a mut Command, dir: &Path) -> &'a mut Command {
        command.env_remove("GIT_DIR").env_remove("GIT_WORK_TREE").env_remove("GIT_INDEX_FILE").current_dir(dir)
    }

    /// A repository on feat/x whose main sets the root guard's gate to
    /// `mode`, its policy reader a stand-in that needs no program on PATH.
    fn repository(dir: &Path, mode: &str) {
        fs::create_dir_all(dir.join("scripts")).unwrap();
        fs::write(dir.join("scripts/gates.config.sh"), format!("GATE_ROOT_GUARD_OPEN={mode}\n")).unwrap();
        let reader = "f=$(git rev-parse --absolute-git-dir)/policy-copy\ngit show \"$4:$2\" >\"$f\" && echo \"$f\"\n";
        fs::write(dir.join("scripts/policy.sh"), reader).unwrap();
        let identity = ["-c", "user.name=t", "-c", "user.email=t@t", "-c", "commit.gpgsign=false", "-c", "core.hooksPath=/dev/null"];
        for args in [&["init", "-q", "-b", "main"][..], &["add", "-A"], &["commit", "-qm", "chore: base"], &["checkout", "-qb", "feat/x"]] {
            let ran = at(&mut Command::new("git"), dir).args(identity).args(args).status().unwrap();
            assert!(ran.success(), "git {args:?}");
        }
    }

    /// The event files one call the guard judged opens, run as the hook runs
    /// it: in a process of its own, since the gate reads the environment and
    /// the directory it stands in.
    fn judged_call(repository: &Path, trace: &Path) -> usize {
        let out = at(&mut Command::new(std::env::current_exe().unwrap()), repository)
            .args(["--exact", "root_guard::open::tests::the_judged_call_itself", "--ignored", "--nocapture"])
            .env("TRACE_DIR", trace)
            .env("JUDGED_CALL", "1")
            .env_remove("POLICY_BASE")
            .output()
            .unwrap();
        let said = String::from_utf8_lossy(&out.stdout).into_owned();
        assert!(out.status.success() && !String::from_utf8_lossy(&out.stderr).contains("runs enforce"), "{said}");
        said.split_once("opened=").and_then(|(_, n)| n.split_whitespace().next()).and_then(|n| n.parse().ok()).expect("a count")
    }

    #[test]
    #[ignore = "the child process of judged_call"]
    fn the_judged_call_itself() {
        // Run with the other tests, it would judge from the developer's own
        // checkout and write in their trace.
        if std::env::var_os("JUDGED_CALL").is_none() {
            return;
        }
        let top = std::env::current_dir().unwrap();
        Gate::from(top.as_os_str().as_encoded_bytes()).expect("a gate").pass();
        println!("opened={} ", OPENED.with(std::cell::Cell::get));
    }

    // T-259's acceptance: a judged call opens as many event files over a long
    // trace, an ended run of the gate's blocks in it, as over an empty one.
    #[test]
    fn a_judged_call_opens_as_many_event_files_over_a_long_trace_as_over_an_empty_one() {
        for mode in ["observe", "enforce"] {
            let dir = Scratch::make("root-guard-open").unwrap();
            let (repo, empty, long) = (dir.0.join("r"), dir.0.join("empty"), dir.0.join("long"));
            repository(&repo, mode);
            fs::create_dir_all(empty.join("events")).unwrap();
            append(&long, "2026-12-01", &event("a", "gate.block", "root-guard-open", "feat/x"));
            append(&long, "2026-12-02", &event("b", "gate.block", "root-guard-open", "feat/x"));
            append(&long, "2026-12-03", &event("c", "gate.pass", "root-guard-open", "feat/x"));
            append(&long, "2026-12-04", &event("d", "tool.use", "", ""));
            // The first call on a trace nothing has read yet reads it whole.
            assert_eq!((judged_call(&repo, &empty), judged_call(&repo, &long)), (0, 4), "{mode}: the first call");
            assert_eq!((judged_call(&repo, &empty), judged_call(&repo, &long)), (0, 0), "{mode}: the next");
            // Every tool call appends an event; the same one costs both the same.
            for trace in [&empty, &long] {
                append(trace, "2026-12-05", &event("e", "tool.use", "", ""));
            }
            assert_eq!((judged_call(&repo, &empty), judged_call(&repo, &long)), (1, 1), "{mode}: after an event");
        }
    }
}
