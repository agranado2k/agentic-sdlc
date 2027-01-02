//! Which of a changed file's functions the change touched: added, or given
//! another text (T-260; the kit's ADR-0070).
//!
//! The tools score whole files, and crapper's result names a function but no
//! line, so a function's text is found here by its name, in the file as the
//! head and as the base have it. This is no parser. It knows how a function
//! is opened in each language of `Language` and follows brackets and
//! indentation to its end, and it always leans one way: a function is called
//! untouched only when every function of its name was found at the head, as
//! many as the tool scored, and each has its exact text in the same file at
//! the base. Anything else, a language not listed or a layout it cannot
//! follow included, is touched.

use crate::sibling;

/// The changed files the functions of a change are looked for in, each as the
/// head and as the base have it.
pub struct Touched(Vec<File>);

struct File {
    path: String,
    /// None for a file whose functions cannot be read.
    language: Option<Language>,
    head: String,
    base: String,
}

impl Touched {
    pub fn between(base: &str, head: &str) -> Touched {
        let bytes = |commit: &str, path: &[u8]| {
            let shown = sibling::git(&[b"show", &[commit.as_bytes(), b":", path].concat()]);
            shown.ok().then_some(shown.out)
        };
        let file = |path: &Vec<u8>| {
            if holds_no_function(path) {
                return None;
            }
            // No text at the head has nothing to find, and none at the base
            // nothing to match.
            let (language, head) = match String::from_utf8(bytes(head, path)?) {
                Ok(text) => (Language::of(path), text),
                Err(other) => (None, String::from_utf8_lossy(other.as_bytes()).into_owned()),
            };
            let base = bytes(base, path).and_then(|b| String::from_utf8(b).ok()).unwrap_or_default();
            Some(File { path: sibling::s(path), language, head, base })
        };
        Touched(sibling::changed_paths(base.as_bytes(), head.as_bytes()).iter().filter_map(file).collect())
    }

    /// The one file a namespace is the path of, `src.board` for
    /// `src/board.js`.
    pub fn file_of(&self, namespace: &str) -> Option<&str> {
        let mut named = self.0.iter().filter(|f| f.path.rsplit_once('.').is_some_and(|(stem, _)| stem.replace('/', ".") == namespace));
        named.next().filter(|_| named.next().is_none()).map(|f| f.path.as_str())
    }

    /// Whether the change touched a function of this name, in one file or in
    /// any, where the tool scored `scored` of them. Namesakes are answered
    /// together: no result says which of them a score is of.
    pub fn holds(&self, name: &str, scored: usize, within: Option<&str>) -> bool {
        let mut found = 0;
        for file in self.0.iter().filter(|f| within.is_none_or(|path| f.path == path)) {
            // A file not read may hold the function itself.
            let Some(language) = file.language else {
                if mentions(&file.head, name).next().is_some() {
                    return true;
                }
                continue;
            };
            let mut before = language.functions(&file.base, name);
            for now in language.functions(&file.head, name) {
                found += 1;
                match before.iter().position(|b| now.is_some() && *b == now) {
                    Some(same) => before.swap_remove(same),
                    None => return true,
                };
            }
        }
        found != scored
    }
}

/// Prose and data: a name in one is a mention, never a function.
fn holds_no_function(path: &[u8]) -> bool {
    [&b".md"[..], b".txt", b".json", b".yaml", b".yml", b".toml", b".lock"].iter().any(|end| path.ends_with(end))
}

/// Where a source has this name as a whole word.
fn mentions<'a>(source: &'a str, name: &'a str) -> impl Iterator<Item = usize> + 'a {
    let part_of_name = |c: char| c.is_alphanumeric() || c == '_' || c == '$';
    let whole = move |at: &usize| !source[..*at].ends_with(part_of_name) && !source[at + name.len()..].starts_with(part_of_name);
    source.match_indices(name).map(|(at, _)| at).filter(whole)
}

/// A language whose functions are found by name.
#[derive(Clone, Copy, PartialEq)]
enum Language {
    JavaScript,
    TypeScript,
    Python,
    Rust,
}

impl Language {
    fn of(path: &[u8]) -> Option<Language> {
        let file = path.rsplit(|&c| c == b'/').next()?;
        let dot = file.iter().rposition(|&c| c == b'.')?;
        match &file[dot + 1..] {
            b"js" | b"mjs" | b"cjs" | b"jsx" => Some(Language::JavaScript),
            b"ts" | b"mts" | b"cts" | b"tsx" => Some(Language::TypeScript),
            b"py" => Some(Language::Python),
            b"rs" => Some(Language::Rust),
            _ => None,
        }
    }

    /// Each function of this name in a source: its text, or `None` where its
    /// end cannot be told.
    fn functions<'a>(self, source: &'a str, name: &str) -> Vec<Option<&'a str>> {
        mentions(source, name)
            .filter_map(|at| {
                let (before, after) = (&source[..at], &source[at + name.len()..]);
                let line = before.rfind('\n').map_or(0, |n| n + 1);
                let before = &before[line..];
                if self.is_comment(before.trim_start()) || self.comment_marks().iter().any(|m| before.contains(m)) {
                    return None;
                }
                let opened = self.opening(before, after)?;
                Some(self.text(source, line, opened))
            })
            .collect()
    }

    /// What opens a comment.
    fn comment_marks(self) -> &'static [&'static str] {
        match self {
            Language::Python => &["#"],
            _ => &["//", "/*"],
        }
    }

    /// Whether a line, its indentation dropped, is a comment or the inside of
    /// a block one.
    fn is_comment(self, line: &str) -> bool {
        self.comment_marks().iter().any(|m| line.starts_with(m))
            || (self != Language::Python && (line == "*" || line.starts_with("* ") || line.starts_with("*/")))
    }

    /// How a name opens a function, by what stands before it on its line and
    /// what follows it; `None` where it opens none.
    fn opening(self, before: &str, after: &str) -> Option<Opening> {
        let keyword = match self {
            Language::Python => "def",
            Language::Rust => "fn",
            _ => "function",
        };
        if before.trim_end_matches(|c: char| c.is_whitespace() || c == '*').rsplit(|c: char| !c.is_alphanumeric()).next() == Some(keyword) {
            return Some(if self == Language::Python { Opening::Indented } else { Opening::Braced });
        }
        if self == Language::Rust || self == Language::Python {
            return None;
        }
        let words: Vec<&str> = before.split(|c: char| c.is_whitespace() || c == '*' || c == '#').filter(|w| !w.is_empty()).collect();
        let separator = after.trim_start();
        if before.chars().all(|c| c.is_alphanumeric() || " \t_$.#".contains(c))
            && separator.starts_with(['=', ':'])
            && !separator[1..].starts_with(['=', '>', ':'])
        {
            // A name given a type and no value, which looks like a function
            // and is none, could stand in for one that was not found.
            let declared = words.iter().any(|w| ["const", "let", "var"].contains(w));
            let typed = words.iter().any(|w| ["type", "declare"].contains(w))
                || (self == Language::TypeScript && separator.starts_with(':') && !declared);
            return match is_function(&separator[1..]) {
                true if !typed => Some(Opening::Bound),
                false if !declared => None,
                _ => Some(Opening::Unknown),
            };
        }
        // A method, `async f(n) {`: a call has other words before it, or no
        // body after it.
        const MODIFIERS: [&str; 11] =
            ["async", "static", "get", "set", "public", "private", "protected", "readonly", "override", "abstract", "declare"];
        let modified = words.iter().all(|w| MODIFIERS.contains(w));
        if modified && after_parameters(after).is_some_and(|rest| rest.starts_with(['{', ':'])) {
            return Some(Opening::Braced);
        }
        // What may still be a function, after a decorator on its line, in an
        // object on one line or under a quoted name: not read, never skipped.
        let after = after.trim_start_matches(['\'', '"', '`', ']']).trim_start();
        let unread = match after_parameters(after) {
            Some(rest) => rest.starts_with('{') || (rest.starts_with(':') && !before.contains('?')),
            None => after.starts_with(['=', ':']) && !after[1..].starts_with(['=', '>', ':']) && is_function(&after[1..]),
        };
        unread.then_some(Opening::Unknown)
    }

    /// The function opened on the line at `line`, from the decorators above it
    /// to its end.
    fn text(self, source: &str, line: usize, opened: Opening) -> Option<&str> {
        if opened == Opening::Unknown {
            return None;
        }
        let indent = |l: &str| l.len() - l.trim_start().len();
        let margin = indent(source[line..].lines().next()?);
        let mut start = line;
        let mut above = line;
        for l in source[..line].split_inclusive('\n').rev() {
            above -= l.len();
            let t = l.trim();
            if indent(l) == margin && (t.starts_with('@') || t.starts_with("#[")) {
                start = above;
            } else if !t.is_empty() && indent(l) <= margin && !self.is_comment(t) && !closes_a_list(t) {
                break;
            }
        }

        let (mut end, mut at) = (line, line);
        let (mut depth, mut in_string, mut in_comment, mut braced) = (0i32, false, false, false);
        for l in source[line..].split_inclusive('\n') {
            let t = l.trim();
            at += l.len();
            let inside = end == line || depth > 0 || in_string || (opened == Opening::Braced && !braced);
            if !inside {
                // Blank lines and comments are the function's only when more
                // of it follows them.
                if t.is_empty() || in_comment || self.comment_marks().iter().any(|m| t.starts_with(m)) {
                    in_comment = self != Language::Python && (in_comment || t.starts_with("/*")) && !t.contains("*/");
                    continue;
                }
                if indent(l) <= margin && !t.starts_with('{') {
                    // At the function's own margin a closing bracket was
                    // miscounted, and a value may go on past its line.
                    // In a class, `*f() {` and `[f]() {` open a new member.
                    let member = opened == Opening::Braced && t.starts_with(['*', '[', '(']);
                    let goes_on = t.starts_with(CLOSING) || (opened != Opening::Indented && !member && t.starts_with(CONTINUING));
                    if goes_on && indent(l) == margin {
                        return None;
                    }
                    break;
                }
            }
            end = at;
            for c in t.chars() {
                match c {
                    '(' | '[' | '{' => depth += 1,
                    ')' | ']' | '}' => depth -= 1,
                    _ => {}
                }
                braced |= c == '{';
            }
            // Closed more than it opened, or a signature with no body.
            if depth < 0 || (opened == Opening::Braced && !braced && depth == 0 && t.ends_with(';')) {
                return None;
            }
            let quotes = match self {
                Language::Python => t.matches("\"\"\"").count() + t.matches("'''").count(),
                Language::Rust => t.matches('"').count() - t.matches("\\\"").count() - t.matches("'\"'").count(),
                _ => t.matches('`').count(),
            };
            in_string ^= quotes % 2 == 1;
        }
        let text = source[start..end].trim_end();
        let (first, last) = (text[line - start..].lines().next()?, source[line..end].trim_end().lines().last()?);
        // A body in braces ends on a line that only closes it, at the margin,
        // or on the line it opened on. Anything else may be a signature whose
        // body was not reached.
        let closed = match opened {
            Opening::Braced if first == last => first.trim_end_matches(|c: char| c.is_whitespace() || ";,".contains(c)).ends_with('}'),
            Opening::Braced => indent(last) == margin && last.trim().starts_with('}') && last.trim().chars().all(|c| "});,".contains(c)),
            _ => !text.ends_with("=>") && !text.ends_with(CONTINUED),
        };
        (depth == 0 && !in_string && closed).then_some(text)
    }
}

const CLOSING: [char; 3] = ['}', ')', ']'];
/// What opens a line that goes on with the value of the line before it.
const CONTINUING: [char; 14] = ['(', '[', '?', '.', ':', '+', '-', '*', '/', '&', '|', '=', '<', '>'];
/// What ends a line whose value goes on in the next one.
const CONTINUED: [char; 10] = ['<', '=', '\\', '+', '-', '?', ':', '&', '|', '.'];

/// How a function's end is known.
#[derive(Clone, Copy, PartialEq)]
enum Opening {
    /// It has a body in braces.
    Braced,
    /// Its body is what is indented under it.
    Indented,
    /// It is a value, which may have neither.
    Bound,
    /// A name that may be a function's, in a form this reading cannot follow.
    Unknown,
}

/// Whether a line closes what a decorator spread over several lines opened,
/// `)`, `]` or `})`, and not a block.
fn closes_a_list(line: &str) -> bool {
    line.trim_start_matches('}').starts_with([')', ']'])
}

/// Whether what a name is bound to looks like a function, a type before it
/// allowed: `async (n) =>`, its parameters over several lines or not, one
/// inside a call, `function`, or a value that starts on the next line.
fn is_function(value: &str) -> bool {
    let line = value.lines().next().unwrap_or("");
    let value = line.find(" = ").map_or(value, |at| &value[at + 3..]).trim_start_matches([' ', '\t']);
    let parameters = value.strip_prefix("async").unwrap_or(value).trim_start_matches([' ', '\t']);
    let line = line.trim();
    line.is_empty()
        || line.ends_with('(')
        || line.contains("=>")
        || line.contains("function")
        || after_parameters(parameters).is_some_and(|rest| rest.starts_with("=>") || rest.starts_with(':'))
}

/// What follows a parameter list, type parameters before it allowed.
fn after_parameters(after: &str) -> Option<&str> {
    let list = if after.starts_with('<') { &after[after.find(">(")? + 1..] } else { after.trim_start() };
    let mut depth = 0i32;
    for (i, c) in list.char_indices() {
        match c {
            '(' => depth += 1,
            ')' => depth -= 1,
            _ => {}
        }
        if depth == 0 {
            return (i > 0).then(|| list[i + 1..].trim_start());
        }
    }
    None
}

#[cfg(test)]
mod tests {
    use super::*;

    fn touched(path: &str, base: &str, head: &str, name: &str) -> bool {
        let language = Language::of(path.as_bytes()).unwrap();
        Touched(vec![File { path: String::new(), language: Some(language), base: base.into(), head: head.into() }]).holds(name, 1, None)
    }

    /// A source with `f` in it, and edits of it that leave `f` alone or not.
    fn judge(path: &str, source: &str, outside: &[(&str, &str)], inside: &[(&str, &str)]) {
        assert!(!touched(path, source, source, "f"), "{path}: not found in\n{source}");
        for (edits, want) in [(outside, false), (inside, true)] {
            for (old, new) in edits {
                let head = source.replacen(old, new, 1);
                assert_ne!(head, source, "{old} is not in\n{source}");
                assert_eq!(touched(path, source, &head, "f"), want, "{path}: {old} -> {new} in\n{source}");
            }
        }
    }

    #[test]
    fn script_functions_are_found_however_they_are_opened() {
        for f in [
            "export function f(n) {\n  return 1;\n}",
            "async function* f(\n  n,\n) {\n  return 1;\n}",
            "function f({ n })\n{\n  return 1;\n}",
            "const f = (n) => {\n  return 1;\n};",
            "const f = (n) => 1;",
            "const f = (n) =>\n  n ? 1 : 2;",
            "const f =\n  (n) => 1;",
            "exports.f = function (n) {\n  return 1;\n};",
            "const f = memo(\n  (n) => 1,\n);",
            "const f = (n) => {\nreturn 1;\n};",
            "const f = () => {\n  const s = `\ntext\n  `;\n  return 1;\n};",
            "export const f: Handler<T> = async (n) => 1;",
            "export const f = async ({\n  n,\n}) => {\n  return 1;\n};",
            "const f: FC<P> = ({\n  n,\n}: P) => 1;",
            "const f = (a,\n  b): number => 1;",
            "const f = (n) => base(n)\n  * 1;",
        ] {
            let source = format!("const a = () => 0;\n/**\n * about f\n */\n{f}\n/**\n * about b\n */\nconst b = () => f(3);\n");
            judge("m.ts", &source, &[("a = () => 0", "a = () => 9"), ("about f", "said of f"), ("about b", "said\n * of b"), ("f(3)", "f(4)")], &[("1", "7")]);
        }
        for (path, f) in [("m.ts", "f(n) {\n    return 1;\n  }"), ("m.ts", "static async #f<T>(n: T): number {\n    return 1;\n  }"), ("m.js", "f: (n) => 1,"), ("m.ts", "get f() { return 1; }")] {
            let source = format!("class C {{\n  // not function f\n  @other({{\n    b: 8,\n  }})\n  a() {{ return this.f(0); }}\n\n  @kept({{\n    x: 5,\n  }})\n  // a note\n  {f}\n  b() {{\n    return this.f(2);\n  }}\n}}\n");
            judge(path, &source, &[("f(0)", "f(9)"), ("f(2)", "f(9)"), ("b: 8", "b: 9")], &[("1", "7"), ("x: 5", "x: 6")]);
        }
    }

    #[test]
    fn python_and_rust_functions_end_where_their_language_ends_them() {
        let python = "@keep\n@cache(\n    size=3,\n)\n# why\ndef f(\n    n,\n):\n    \"\"\"\nnote\n\"\"\"\n    a = 1\n# aside\n\n    return f(n)\n\n\n# about b\ndef b():\n    return f(2)\n";
        judge("m.py", python, &[("about b", "of b"), ("f(2)", "f(3)")], &[("a = 1", "a = 7"), ("return f(n)", "return n"), ("size=3", "size=4"), ("@keep\n", ""), ("note", "other")]);
        let rust = "#[inline]\n/// about f\npub fn f<T>(n: T) -> T\nwhere\n    T: Copy,\n{\n    n\n}\n\n#[test]\nfn b() {\n    f(2);\n}\n";
        judge("m.rs", rust, &[("f(2)", "f(3)"), ("#[test]\n", "")], &[("    n\n", "    n + 1\n"), ("#[inline]\n", ""), ("Copy", "Clone")]);
        let quoted = "fn f() -> usize {\n    let s = \"\n}\ntext\n{\";\n    s.len() + 1\n}\n\nfn b() {}\n";
        judge("m.rs", quoted, &[("b()", "b(n: u8)")], &[("+ 1", "+ 2")]);
    }

    #[test]
    fn a_body_past_a_signature_over_several_lines_is_never_missed() {
        for (path, source) in [
            ("m.ts", "function f({\n  a,\n}: P): Promise<\n  R\n> {\n  return 1;\n}\n"),
            ("m.ts", "function f<\n  T extends { a: P },\n>(x: T) {\n  return 1;\n}\n"),
            ("m.ts", "function f(): {\n  a: P;\n}\n| null {\n  return 1;\n}\n"),
            ("m.ts", "const f = ({\n  a,\n}: P): Promise<\n  R\n> => {\n  return 1;\n};\n"),
            ("m.ts", "const f: Handler<\n  P\n> = (a) => {\n  return 1;\n};\n"),
            ("m.rs", "fn f(S { a }: S)\n-> T\n{\n    1\n}\n"),
            ("m.rs", "fn f(S { a }: S) -> T\nwhere\n    T: U,\n{\n    1\n}\n"),
            ("m.rs", "fn f(\n    S { a }: S,\n) -> T\nwhere\n    T: U,\n{\n    1\n}\n"),
        ] {
            assert!(touched(path, source, &source.replace('1', "7"), "f"), "{source}");
        }
    }

    #[test]
    fn nothing_stands_in_for_a_function_in_a_form_not_read() {
        let stand_in = "const f = rows.reduce((a, b) => a + b, 0);\n";
        for form in [
            "class C {\n  @Get() f() {\n    return 1;\n  }\n}\n",
            "class C {\n  @Get() f(): number {\n    return 1;\n  }\n}\n",
            "const o = { f: () => 1 };\n",
            "const o = { f() { return 1; } };\n",
            "const o = {\n  'f': (n) => 1,\n};\n",
            "const o = {\n  ['f'](n) {\n    return 1;\n  },\n};\n",
            "let a = 2, f = (n) => 1;\n",
        ] {
            let source = format!("{stand_in}{form}");
            assert!(touched("m.ts", &source, &source.replace('1', "7"), "f"), "{form}");
        }
    }

    #[test]
    fn a_namespace_two_files_share_names_neither() {
        let file = |path: &str, head: &str| File { path: path.into(), language: Some(Language::JavaScript), base: "const f = () => 1;\n".into(), head: head.into() };
        let two = Touched(vec![file("src/board.js", "const f = () => 1;\n"), file("src/board.ts", "const f = () => 7;\n")]);
        assert_eq!((two.file_of("src.board"), two.holds("f", 2, None)), (None, true));
        assert_eq!(Touched(vec![file("src/board.js", "")]).file_of("src.board"), Some("src/board.js"));
    }

    #[test]
    fn nothing_stands_in_for_a_function_in_a_file_not_read() {
        let script = "const f = rows.reduce((a, b) => a + b, 0);\n";
        let beside = |head: &str| {
            let read = File { path: "a.js".into(), language: Some(Language::JavaScript), base: script.into(), head: script.into() };
            Touched(vec![read, File { path: "b.go".into(), language: None, base: String::new(), head: head.into() }]).holds("f", 1, None)
        };
        assert!(beside("func f() int { return 1 }\n"));
        assert!(!beside("func other() int { return 1 }\n"));
        assert!(holds_no_function(b"docs/a.md") && !holds_no_function(b"b.go"));
    }

    #[test]
    fn what_cannot_be_told_is_touched() {
        for (path, source) in [
            ("m.js", "// function f is bound below\nconst f = curried;\n"),
            ("m.js", "/*\n * f() {}\n */\nconst f = curried;\n"),
            ("m.js", "a(); // function f() {}\nconst f = curried;\n"),
            ("m.js", "const f = curried;\nconst g = {\n  f: () => 2,\n};\n"),
            ("m.ts", "interface A {\n  f: (n: number) => void;\n}\nconst f: A = cond ? a : b;\n"),
            ("m.ts", "interface A {\n  f: (n: number) => void;\n}\nexports['f'] = a;\n"),
            ("m.ts", "interface A {\n  f(n: number): void;\n}\nconst b = { c() {} };\n"),
            ("m.ts", "type f = (n: number) => void;\n"),
            ("m.ts", "declare const f: (n: number) => void;\n"),
            ("m.py", "# def f\nf = lambda n: n\n"),
            ("m.js", "const handlers = { ['f']: () => 1 };\n"),
            ("m.js", "function f() {\n  return ')';\n}\n"),
            ("m.js", "const f = (n) => n\n? 1 : 2;\n"),
            ("m.js", "const f = (n) =>\nn;\n"),
            ("m.js", "function f() {\n"),
            ("m.js", "const f = () => 1;\nconst g = { f: () => 2 };\n  f: () => 3\n"),
            ("m.py", "f = lambda n: n\n"),
            ("m.rs", "macro!(f);\n"),
        ] {
            assert!(touched(path, source, source, "f"), "{source}");
        }
        assert!(Language::of(b"src/m.clj").is_none() && Language::of(b"src/js").is_none());
        assert!(Touched(Vec::new()).holds("f", 1, None));
    }

    #[test]
    fn a_second_copy_of_a_function_is_added() {
        let one = "class A {\n  f() { return 1; }\n}\n";
        let two = format!("{one}{}", one.replace('A', "B"));
        let file = |base: &str, head: &str| Touched(vec![File { path: String::new(), language: Some(Language::JavaScript), base: base.into(), head: head.into() }]);
        assert!(file(one, &two).holds("f", 2, None));
        assert!(!file(&two, &format!("// note\n{two}")).holds("f", 2, None));
        assert!(file(&two, &two).holds("f", 1, None));
    }
}
