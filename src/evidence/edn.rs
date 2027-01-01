//! A small EDN reader for the evidence tools' result files. The file is
//! untrusted data, so the reader never panics, bounds its nesting, and
//! answers `None` for anything that is not one well-formed value of the
//! subset the tools write: maps, vectors, strings, numbers, keywords, and
//! bare words, which are recognised and kept as nothing. A list, a set, a
//! tagged value or a character is outside the subset.

/// One value; a number is kept as its own text.
#[derive(Debug, PartialEq)]
pub enum Value {
    Map(Vec<(Value, Value)>),
    Vector(Vec<Value>),
    Text(String),
    Number(String),
    Keyword(String),
    Word,
}

impl Value {
    /// The value a map's keyword names, the first one.
    pub fn get(&self, keyword: &str) -> Option<&Value> {
        let Value::Map(pairs) = self else { return None };
        pairs.iter().find(|(k, _)| matches!(k, Value::Keyword(w) if w == keyword)).map(|(_, v)| v)
    }
}

/// The deepest nesting the reader follows; crapper's result needs three.
const MAX_DEPTH: usize = 16;

/// The one value a text holds.
pub fn parse(text: &str) -> Option<Value> {
    let mut p = Parser { rest: text };
    let value = p.value(0)?;
    p.blanks();
    p.rest.is_empty().then_some(value)
}

struct Parser<'a> {
    rest: &'a str,
}

impl<'a> Parser<'a> {
    /// Blanks, commas and comments, which EDN reads as nothing.
    fn blanks(&mut self) {
        loop {
            self.rest = self.rest.trim_start_matches(|c: char| c.is_ascii_whitespace() || c == ',');
            let Some(comment) = self.rest.strip_prefix(';') else { return };
            self.rest = comment.split_once('\n').map_or("", |(_, after)| after);
        }
    }

    fn value(&mut self, depth: usize) -> Option<Value> {
        if depth > MAX_DEPTH {
            return None;
        }
        self.blanks();
        match self.rest.chars().next()? {
            '{' => {
                let mut items = self.items('}', depth)?.into_iter();
                let mut pairs = Vec::new();
                while let Some(key) = items.next() {
                    pairs.push((key, items.next()?));
                }
                Some(Value::Map(pairs))
            }
            '[' => self.items(']', depth).map(Value::Vector),
            '"' => self.text().map(Value::Text),
            _ => self.atom(),
        }
    }

    /// The values up to `close`, the opening character taken first.
    fn items(&mut self, close: char, depth: usize) -> Option<Vec<Value>> {
        self.rest = &self.rest[1..];
        let mut items = Vec::new();
        loop {
            self.blanks();
            if let Some(after) = self.rest.strip_prefix(close) {
                self.rest = after;
                return Some(items);
            }
            items.push(self.value(depth + 1)?);
        }
    }

    fn text(&mut self) -> Option<String> {
        let mut out = String::new();
        let mut chars = self.rest[1..].chars();
        loop {
            match chars.next()? {
                '"' => {
                    self.rest = chars.as_str();
                    return Some(out);
                }
                '\\' => out.push(match chars.next()? {
                    'n' => '\n',
                    't' => '\t',
                    'r' => '\r',
                    c @ ('"' | '\\') => c,
                    _ => return None,
                }),
                c => out.push(c),
            }
        }
    }

    /// A keyword, a number or a bare word, up to the next delimiter.
    fn atom(&mut self) -> Option<Value> {
        let end = self.rest.find(|c: char| c.is_whitespace() || ",;{}[]()\"".contains(c)).unwrap_or(self.rest.len());
        let (atom, after) = self.rest.split_at(end);
        if atom.is_empty() || atom.starts_with(['#', '\\']) {
            return None;
        }
        self.rest = after;
        Some(match atom.strip_prefix(':') {
            Some(name) => Value::Keyword(name.into()),
            None if atom.trim_start_matches(['+', '-']).starts_with(|c: char| c.is_ascii_digit()) => Value::Number(atom.into()),
            None => Value::Word,
        })
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_map_is_read_by_its_keywords_past_comments_and_commas() {
        let v = parse("; a comment\n{:a 1.50, :b [\"x\\\"y\" nil :k] ; more\n \"s\" {}}\n").unwrap();
        assert_eq!(v.get("a"), Some(&Value::Number("1.50".into())));
        assert_eq!(v.get("b"), Some(&Value::Vector(vec![Value::Text("x\"y".into()), Value::Word, Value::Keyword("k".into())])));
        assert_eq!(v.get("s"), None);
    }

    #[test]
    fn what_is_no_value_of_the_subset_is_none() {
        for bad in ["", "{:a}", "[1", "\"open", "(1)", "#{1}", "#inst \"x\"", "\\a", "1 2", "]", "\"\\q\""] {
            assert_eq!(parse(bad), None, "{bad}");
        }
        assert_eq!(parse(&"[".repeat(100_000)), None);
    }
}
