//! A Bash command read as the root guard reads it: roughly as a shell would,
//! one step per thing the guard judges. Heredoc bodies are skipped (they are
//! data), continuation lines joined, quotes dropped, and `&&`, `||`, `;`, `|`,
//! `&`, parentheses and newlines end a simple command. It expands no variable
//! and no glob: a tripwire's reading, never a proof.
//!
//! The port of `root-guard.sh`'s awk program, rule for rule.

use crate::requirement::{cat, is_blank, trim_start};
use crate::ruling::AGENT_MARKERS;

/// What one simple command does that the guard judges, in order.
#[derive(Debug, PartialEq)]
pub enum Step {
    /// `cd`: every later path is relative to it.
    Cd(Vec<u8>),
    /// A redirect's target, an operand of `sed -i` or `tee`, or the last
    /// operand of `cp` or `mv`.
    Write(Vec<u8>),
    /// An operand of `git checkout` or `git restore`, the directory any `-C`
    /// moved git to, and how many operands the command has.
    GitWrite { dir: Vec<u8>, path: Vec<u8>, operands: usize },
    /// An operand of `rm` or `unlink`.
    Remove(Vec<u8>),
    /// What `mv` moves away.
    Move(Vec<u8>),
    /// A discard of working changes, where git acts.
    Discard(Vec<u8>),
    /// A way around the commit guard, where git acts.
    Around(Vec<u8>),
    /// A change to the forge's branch rules, the command as words.
    Rules(Vec<u8>),
    /// The ruling recorder run.
    Ruling,
    /// An agent-harness marker cleared or overridden.
    Unmark,
}

/// The steps of a command.
pub fn steps(command: &[u8]) -> Vec<Step> {
    let mut r = Reader::default();
    let (mut heredoc, mut joined): (Option<Vec<u8>>, Vec<u8>) = (None, Vec::new());
    for line in command.split(|&c| c == b'\n') {
        if let Some(end) = &heredoc {
            if trim_start(line, |c| c == b'\t') == end.as_slice() {
                heredoc = None;
            }
            continue;
        }
        if let Some(part) = line.strip_suffix(b"\\") {
            joined.extend_from_slice(part);
            joined.push(b' ');
            continue;
        }
        joined.extend_from_slice(line);
        let whole = std::mem::take(&mut joined);
        r.scan(&whole);
        heredoc = heredoc_end(&whole);
    }
    if !joined.is_empty() {
        r.scan(&joined);
    }
    r.steps
}

/// The word that ends the first heredoc a line opens; a here-string opens
/// none.
fn heredoc_end(line: &[u8]) -> Option<Vec<u8>> {
    let line = replace_here_strings(line);
    (0..line.len()).find_map(|i| {
        let rest = line[i..].strip_prefix(b"<<")?;
        let rest = trim_start(rest.strip_prefix(b"-").unwrap_or(rest), is_blank);
        let rest = rest.strip_prefix(b"\"").or_else(|| rest.strip_prefix(b"'")).unwrap_or(rest);
        let n = rest.iter().take_while(|&&c| is_name_char(c)).count();
        (n > 0).then(|| rest[..n].to_vec())
    })
}

fn replace_here_strings(line: &[u8]) -> Vec<u8> {
    let mut out = Vec::new();
    let mut i = 0;
    while i < line.len() {
        if line[i..].starts_with(b"<<<") {
            out.push(b' ');
            i += 3;
        } else {
            out.push(line[i]);
            i += 1;
        }
    }
    out
}

fn is_name_char(c: u8) -> bool {
    c.is_ascii_alphanumeric() || c == b'_'
}

/// The name a `NAME=…` word assigns.
fn assigned(w: &[u8]) -> Option<&[u8]> {
    let n = w.iter().take_while(|&&c| is_name_char(c)).count();
    (n > 0 && !w[0].is_ascii_digit() && w.get(n) == Some(&b'=')).then(|| &w[..n])
}

fn is_marker(name: &[u8]) -> bool {
    AGENT_MARKERS.split(' ').any(|m| m.as_bytes() == name)
}

fn is_option(w: &[u8]) -> bool {
    w.starts_with(b"-")
}

/// `^-[A-Za-z]*<c>`: a short cluster carrying `c` before anything that is no
/// letter.
fn cluster_has(w: &[u8], c: u8) -> bool {
    w.strip_prefix(b"-").is_some_and(|r| r.iter().take_while(|b| b.is_ascii_alphabetic()).any(|&b| b == c))
}

/// `^-[A-Za-z]*<c>[A-Za-z]*$`: the same, and letters alone.
fn letters_have(w: &[u8], c: u8) -> bool {
    cluster_has(w, c) && w[1..].iter().all(u8::is_ascii_alphabetic)
}

fn base_name(w: &[u8]) -> &[u8] {
    w.rsplit(|&c| c == b'/').next().unwrap_or(w)
}

fn is_recorder(w: &[u8]) -> bool {
    matches!(base_name(w), b"ruling.sh" | b"ruling.kit.sh")
}

fn is_hooks_path(key: &[u8]) -> bool {
    key.eq_ignore_ascii_case(b"core.hookspath")
}

#[derive(Default)]
struct Reader {
    /// The simple command being read. `len` words of it are the command's; a
    /// word past them is an earlier command's, which a read past the end (an
    /// option missing its value) still finds, as the sh hook's awk did.
    words: Vec<Vec<u8>>,
    len: usize,
    steps: Vec<Step>,
}

impl Reader {
    fn word(&self, i: usize) -> &[u8] {
        self.words.get(i).map_or(b"", Vec::as_slice)
    }

    fn push(&mut self, w: &[u8]) {
        if self.len < self.words.len() {
            self.words[self.len] = w.to_vec();
        } else {
            self.words.push(w.to_vec());
        }
        self.len += 1;
    }

    /// The operands from `from` on: every word that is no option.
    fn operands(&self, from: usize) -> Vec<Vec<u8>> {
        (from..self.len).map(|k| self.word(k)).filter(|w| !is_option(w)).map(<[u8]>::to_vec).collect()
    }

    /// One line, its quotes dropped: each simple command in it judged.
    fn scan(&mut self, line: &[u8]) {
        let line = separated(line);
        let mut redirect = false;
        for w in line.split(|&c| is_blank(c)).filter(|w| !w.is_empty()) {
            if w == b";" || w == b"&" {
                redirect = false;
                self.end_command();
            } else if w == b">" {
                redirect = true;
            } else if std::mem::take(&mut redirect) {
                if !w.starts_with(b"&") {
                    self.steps.push(Step::Write(w.to_vec()));
                }
            } else if !w.starts_with(b"<") {
                self.push(w);
            }
        }
        self.end_command();
    }

    /// The index of the command word at or after `i`: `VAR=` assignments and
    /// the `env`, `sudo`, `command`, `nohup`, `exec` and `time` prefixes
    /// skipped, with their options and the words those take.
    fn command_word(&self, mut i: usize) -> usize {
        while i < self.len && assigned(self.word(i)).is_some() {
            i += 1;
        }
        while i < self.len && matches!(self.word(i), b"env" | b"sudo" | b"command" | b"nohup" | b"exec" | b"time") {
            let prefix = self.word(i);
            i += 1;
            while i < self.len && (is_option(self.word(i)) || assigned(self.word(i)).is_some()) {
                let w = self.word(i);
                let takes_word = match prefix {
                    b"env" => matches!(w, b"-u" | b"-C" | b"-S" | b"--unset" | b"--chdir" | b"--split-string"),
                    b"sudo" => w.len() == 2 && w[0] == b'-' && b"ugCDhprtUT".contains(&w[1]),
                    _ => false,
                };
                i += 1 + usize::from(takes_word);
            }
        }
        i
    }

    fn end_command(&mut self) {
        self.recorder();
        let i = self.command_word(0);
        if i < self.len {
            match base_name(self.word(i)).to_vec().as_slice() {
                b"gh" => self.forge_rules(i),
                b"cd" => {
                    let j = (i + 1..self.len).find(|&j| !(is_option(self.word(j)) && self.word(j).len() > 1));
                    self.steps.push(Step::Cd(j.map_or(b"~".to_vec(), |j| self.word(j).to_vec())));
                }
                b"sed" | b"gsed" => {
                    let in_place = |w: &[u8]| cluster_has(w, b'i') || w.starts_with(b"--in-place");
                    if (i + 1..self.len).any(|j| in_place(self.word(j))) {
                        self.each_operand(i + 1, Step::Write);
                    }
                }
                b"tee" => self.each_operand(i + 1, Step::Write),
                b"mv" => {
                    let mut moved = self.operands(i + 1);
                    let last = moved.pop();
                    self.steps.extend(moved.into_iter().map(Step::Move));
                    self.steps.extend(last.map(Step::Write));
                }
                b"rm" | b"unlink" => self.removed(i + 1),
                b"cp" => {
                    let last = self.operands(i + 1).pop();
                    self.steps.extend(last.map(Step::Write));
                }
                b"git" => self.git(i + 1),
                _ => {}
            }
        }
        self.len = 0;
    }

    fn each_operand(&mut self, from: usize, step: fn(Vec<u8>) -> Step) {
        let operands = self.operands(from);
        self.steps.extend(operands.into_iter().map(step));
    }

    fn removed(&mut self, from: usize) {
        let mut options = true;
        for j in from..self.len {
            let w = self.word(j).to_vec();
            if options && w == b"--" {
                options = false;
            } else if !(options && is_option(&w)) {
                self.steps.push(Step::Remove(w));
            }
        }
    }

    /// The ruling recorder (runtime/R149): run as the command, through a
    /// shell, or inside the `-c` of one; and any word that clears or overrides
    /// an agent-harness marker — an assignment to one, `env -u` or `--unset`
    /// of one, `env -i`, `unset` or `export -n` of one.
    fn recorder(&mut self) {
        if self.clears_marker() {
            self.steps.push(Step::Unmark);
        }
        let mut i = self.command_word(0);
        while i < self.len {
            if is_recorder(self.word(i)) {
                self.steps.push(Step::Ruling);
                return;
            }
            if !matches!(base_name(self.word(i)), b"sh" | b"bash" | b"dash" | b"zsh" | b"ksh" | b"." | b"source") {
                return;
            }
            let j = (i + 1..self.len).find(|&j| !is_option(self.word(j))).unwrap_or(self.len);
            if (i + 1..j).any(|k| letters_have(self.word(k), b'c')) {
                i = self.command_word(j);
                continue;
            }
            if j < self.len && is_recorder(self.word(j)) {
                self.steps.push(Step::Ruling);
            }
            return;
        }
    }

    fn clears_marker(&self) -> bool {
        let mut verb: &[u8] = b"";
        for k in 0..self.len {
            let w = self.word(k);
            if matches!(w, b"unset" | b"export" | b"env") {
                verb = w;
                continue;
            }
            if let Some(name) = assigned(w) {
                if is_marker(name) {
                    return true;
                }
                continue;
            }
            if verb == b"env" && (w == b"-" || w == b"--ignore-environment" || letters_have(w, b'i')) {
                return true;
            }
            let joined = w.strip_prefix(b"-u").filter(|n| n.first().is_some_and(|&c| c.is_ascii_alphabetic() || c == b'_'));
            if let Some(name) = w.strip_prefix(b"--unset=").or(joined) {
                if is_marker(name) {
                    return true;
                }
                continue;
            }
            if (w == b"-u" || w == b"--unset") && k + 1 < self.len && is_marker(self.word(k + 1)) {
                return true;
            }
            if w == b"-n" && verb == b"export" {
                verb = b"unset";
            }
            if verb == b"unset" && is_marker(w) {
                return true;
            }
        }
        false
    }

    /// The forge's branch rules (#950): `gh api` with a writing method on a
    /// rulesets or branch protection path, or a `gh ruleset` (`gh rs`)
    /// subcommand other than `list`, `view` and `check`. A writing method is
    /// `-X`/`--method` PUT, POST, PATCH or DELETE; with none named, a
    /// `-f`/`-F`/`--input` body, which `gh api` sends as a POST.
    fn forge_rules(&mut self, i: usize) {
        if i + 1 >= self.len {
            return;
        }
        let writes = match self.word(i + 1) {
            b"api" => self.api_writes_rules(i + 2),
            b"ruleset" | b"rs" => self.ruleset_writes(i + 2),
            _ => false,
        };
        if writes {
            self.steps.push(Step::Rules(self.words[i..self.len].join(&b' ')));
        }
    }

    fn api_writes_rules(&self, from: usize) -> bool {
        let (mut method, mut body, mut path): (&[u8], bool, &[u8]) = (b"", false, b"");
        let mut k = from;
        while k < self.len {
            let w = self.word(k);
            match w {
                b"-X" | b"--method" => {
                    method = self.word(k + 1);
                    k += 1;
                }
                b"-f" | b"-F" | b"--raw-field" | b"--field" | b"--input" => {
                    body = true;
                    k += 1;
                }
                b"-H" | b"--header" | b"-q" | b"--jq" | b"-t" | b"--template" | b"-p" | b"--preview" | b"--hostname" | b"--cache" => k += 1,
                _ if w.starts_with(b"-X") => method = &w[2..],
                _ if w.starts_with(b"--method=") => method = &w[b"--method=".len()..],
                _ if [&b"-f"[..], b"-F", b"--raw-field=", b"--field=", b"--input="].iter().any(|p| w.starts_with(p)) => body = true,
                _ if is_option(w) => {}
                _ if path.is_empty() => path = w,
                _ => {}
            }
            k += 1;
        }
        let writing = if method.is_empty() {
            body
        } else {
            [&b"PUT"[..], b"POST", b"PATCH", b"DELETE"].iter().any(|m| method.eq_ignore_ascii_case(m))
        };
        writing && is_rules_path(path.split(|&c| c == b'?').next().unwrap_or(b""))
    }

    fn ruleset_writes(&self, from: usize) -> bool {
        let mut k = from;
        while k < self.len {
            let w = self.word(k);
            if w == b"-R" || w == b"--repo" {
                k += 1;
            } else if !is_option(w) {
                return !matches!(w, b"list" | b"view" | b"check");
            }
            k += 1;
        }
        false
    }

    fn git(&mut self, from: usize) {
        let (mut dir, mut around): (Vec<u8>, bool) = (b".".to_vec(), false);
        let mut j = from;
        while j < self.len && is_option(self.word(j)) {
            let has_value = j + 1 < self.len;
            let value = self.word(j + 1);
            match self.word(j) {
                b"-C" if has_value => {
                    dir = if value.starts_with(b"/") { value.to_vec() } else { cat(&[&dir, b"/", value]) };
                    j += 1;
                }
                b"-c" if has_value => {
                    around |= is_hooks_path(value.split(|&c| c == b'=').next().unwrap_or(b""));
                    j += 1;
                }
                _ => {}
            }
            j += 1;
        }
        let rest = j + 1;
        let any = |is: &dyn Fn(&[u8]) -> bool| (rest..self.len).any(|k| is(self.word(k)));
        let mut discards = false;
        match self.word(j) {
            b"commit" => around |= self.skips_hooks(rest),
            b"stash" => {
                let w = self.word(rest);
                discards = rest >= self.len || is_option(w) || w == b"push" || w == b"save";
            }
            b"reset" => discards = any(&|w| w == b"--hard"),
            b"clean" => {
                let force = any(&|w| w == b"--force" || cluster_has(w, b'f'));
                let dry = any(&|w| w == b"--dry-run" || cluster_has(w, b'n'));
                discards = force && !dry;
            }
            b"config" => around |= self.sets_hooks_path(rest),
            s @ (b"checkout" | b"restore") => {
                let restore = s == b"restore";
                let staged = restore && any(&|w| w == b"--staged" || letters_have(w, b'S'));
                let tree = restore && any(&|w| w == b"--worktree" || letters_have(w, b'W'));
                if !staged || tree {
                    let paths = self.operands(rest);
                    let operands = paths.len();
                    self.steps.extend(paths.into_iter().map(|path| Step::GitWrite { dir: dir.clone(), path, operands }));
                }
            }
            _ => {}
        }
        if discards {
            self.steps.push(Step::Discard(dir.clone()));
        }
        if around {
            self.steps.push(Step::Around(dir));
        }
    }

    /// `git commit --no-verify`, or `-n` in a short cluster read letter by
    /// letter: an option that takes an argument ends the cluster, so the `n`
    /// of `-uno` or `-Fn` is that argument, and `-m` alone takes the next word
    /// whole, `-n` or not.
    fn skips_hooks(&self, from: usize) -> bool {
        let mut k = from;
        while k < self.len {
            let w = self.word(k);
            if w == b"--" {
                return false;
            }
            if w == b"--no-verify" {
                return true;
            }
            if let Some(long) = w.strip_prefix(b"--") {
                let takes_word = [&b"message"[..], b"file", b"author", b"date", b"template", b"reuse-message", b"reedit-message", b"fixup", b"squash", b"trailer", b"cleanup"];
                k += usize::from(takes_word.contains(&long));
            } else if let Some(cluster) = w.strip_prefix(b"-") {
                for (q, c) in cluster.iter().enumerate() {
                    match c {
                        b'n' => return true,
                        b'm' | b'F' | b'c' | b'C' | b't' => {
                            k += usize::from(q + 1 == cluster.len());
                            break;
                        }
                        b'u' | b'S' => break,
                        _ => {}
                    }
                }
            }
            k += 1;
        }
        false
    }

    /// `git config` setting or unsetting `core.hooksPath`; reading it is no
    /// way around.
    fn sets_hooks_path(&self, from: usize) -> bool {
        let (mut key, mut setting) = (false, false);
        for k in from..self.len {
            let w = self.word(k);
            if (k == from && matches!(w, b"set" | b"unset")) || matches!(w, b"--unset" | b"--unset-all" | b"--replace-all" | b"--add") {
                setting = true;
            } else if !is_option(w) {
                if key {
                    setting = true;
                }
                key |= is_hooks_path(w);
            }
        }
        key && setting
    }
}

/// `(^|/)rulesets(/|$)`, or `(^|/)branches/.+/protection(/|$)`.
fn is_rules_path(path: &[u8]) -> bool {
    let parts: Vec<&[u8]> = path.split(|&c| c == b'/').collect();
    let protects = |i: usize| {
        (i + 2..parts.len()).any(|j| parts[j] == b"protection" && !parts[i + 1..j].join(&b'/').is_empty())
    };
    parts.contains(&&b"rulesets"[..]) || (0..parts.len()).any(|i| parts[i] == b"branches" && protects(i))
}

/// The line with its quotes dropped, each separator its own `;` word and each
/// redirect its own `>` word, whatever the descriptor or the clobber bar.
fn separated(line: &[u8]) -> Vec<u8> {
    let line: Vec<u8> = line.iter().copied().filter(|&c| c != b'"' && c != b'\'').collect();
    let mut out = Vec::new();
    let mut i = 0;
    while i < line.len() {
        let rest = &line[i..];
        let digits = rest.iter().take_while(|c| c.is_ascii_digit()).count();
        let (word, used): (&[u8], usize) = if rest.starts_with(b"&&") || rest.starts_with(b"||") {
            (b" ; ", 2)
        } else if matches!(rest[0], b';' | b'(' | b')') {
            (b" ; ", 1)
        } else if rest.starts_with(b"&>") {
            (b" > ", 2 + usize::from(rest.get(2) == Some(&b'>')))
        } else if rest.get(digits) == Some(&b'>') {
            let mut n = digits + 1;
            n += usize::from(rest.get(n) == Some(&b'>'));
            // `>||` is a redirect and a separator, never a clobber bar.
            n += usize::from(rest.get(n) == Some(&b'|') && rest.get(n + 1) != Some(&b'|'));
            (b" > ", n)
        } else if rest[0] == b'|' {
            (b" ; ", 1)
        } else {
            (&rest[..digits.max(1)], digits.max(1))
        };
        out.extend_from_slice(word);
        i += used;
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    fn write(p: &str) -> Step {
        Step::Write(p.as_bytes().to_vec())
    }

    #[test]
    fn a_separator_ends_a_command_and_a_redirect_names_a_write() {
        assert_eq!(separated(b"a>\"b\"&&c 2>>d|e"), b"a > b ; c  > d ; e");
        assert_eq!(separated(b"a >|b >||c 2>&1 &>>d"), b"a  > b  >  ; c  > &1  > d");
        assert_eq!(steps(b"echo x 2>&1 >out; tee -a log"), [write("out"), write("log")]);
    }

    #[test]
    fn a_heredocs_body_is_data_and_a_continued_line_is_one() {
        assert_eq!(steps(b"cat <<-'EOF' >a\n\techo >b\n\tEOF\necho >c"), [write("a"), write("c")]);
        assert_eq!(steps(b"sed -i s/a/b/ \\\nx"), [write("s/a/b/"), write("x")]);
        assert_eq!(steps(b"cat <<<word >a\necho >b"), [write("a"), write("b")]);
    }

    #[test]
    fn a_prefix_is_skipped_with_the_words_its_options_take() {
        assert_eq!(steps(b"A=1 sudo -u root env -u B C=2 tee f"), [write("f")]);
        assert_eq!(steps(b"cd"), [Step::Cd(b"~".to_vec())]);
        assert_eq!(steps(b"mv -f a b c"), [Step::Move(b"a".to_vec()), Step::Move(b"b".to_vec()), write("c")]);
    }

    #[test]
    fn a_short_cluster_is_read_letter_by_letter() {
        let around = |c: &str| steps(c.as_bytes()).contains(&Step::Around(b".".to_vec()));
        assert!(around("git commit -anm x") && around("git commit --no-verify"));
        assert!(!around("git commit -uno") && !around("git commit -m -n") && !around("git commit -Fn"));
        assert!(!around("git commit -- -n") && !around("git config core.hooksPath"));
        assert!(around("git config --unset core.hooksPath") && around("git -c CORE.HOOKSPATH=x commit"));
    }

    #[test]
    fn a_git_write_carries_where_git_acts_and_its_operand_count() {
        let w = |path: &str| Step::GitWrite { dir: b"./sub".to_vec(), path: path.as_bytes().to_vec(), operands: 2 };
        assert_eq!(steps(b"git -C sub checkout -- a b"), [w("a"), w("b")]);
        assert_eq!(steps(b"git restore --staged a"), []);
        assert_eq!(steps(b"git restore -SW a").len(), 1);
    }

    #[test]
    fn a_rules_path_is_a_ruleset_or_branch_protection() {
        for p in ["repos/o/r/rulesets", "rulesets/1", "repos/o/r/branches/a/b/protection/x"] {
            assert!(is_rules_path(p.as_bytes()), "{p}");
        }
        for p in ["repos/o/r/rulesetsx", "repos/o/r/branches//protection", "repos/o/r/branches/protection"] {
            assert!(!is_rules_path(p.as_bytes()), "{p}");
        }
    }

    #[test]
    fn a_marker_cleared_anywhere_in_the_command_is_seen() {
        for c in ["env -u CLAUDECODE x", "env -uCLAUDECODE x", "env --unset=CLAUDECODE x", "env -i x", "CLAUDECODE= x", "unset CLAUDECODE", "export -n CLAUDECODE", "env - x"] {
            assert!(steps(c.as_bytes()).contains(&Step::Unmark), "{c}");
        }
        for c in ["env -u HOME x", "export CLAUDECODE", "unset HOME"] {
            assert!(!steps(c.as_bytes()).contains(&Step::Unmark), "{c}");
        }
        assert_eq!(steps(b"bash -lc 'sh scripts/ruling.kit.sh 1 A2-1 keep'"), [Step::Ruling]);
    }
}
