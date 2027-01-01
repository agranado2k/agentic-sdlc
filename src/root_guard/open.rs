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
}

impl Gate {
    /// The gate judged from the checkout the caller stands in (ADR-0058 clause
    /// 2), or from the hook's own where the caller stands in none or in
    /// another repository: judging runs the checkout's scripts, and a hook
    /// never runs another repository's. None for a caller in another
    /// repository whose hook's own has no gates policy at its base: nothing
    /// says how to judge.
    pub fn from(hooks: &[u8]) -> Option<Gate> {
        let own = toplevel(Some(hooks)).map(|t| path(&t).to_path_buf());
        let caller = trace::toplevel();
        let common = |dir: &[u8]| git_path(dir, b"--git-common-dir");
        let Some(own) = own.filter(|_| caller.is_none() || common(b".") != common(hooks)) else {
            return Some(Gate { top: caller });
        };
        (caller.is_none() || adopted(&own)).then_some(Gate { top: Some(own) })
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
    /// relative trace policy is named from there, and a hook's caller may
    /// stand below it or outside it.
    fn call(&self, cause: &str) -> gate::Call {
        if let Some(top) = self.top() {
            let _ = std::env::set_current_dir(top);
        }
        // An unconfigured trace is no news on a hook that runs on every call.
        std::env::set_var("TRACE_QUIET", "1");
        let branch = gate::branch_here();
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
