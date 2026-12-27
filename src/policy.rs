//! `policy-values` — a policy file read, never run (PRD-18, port/R5, port/R6).
//!
//! A policy file is comments, blank lines and variable assignments. This
//! reads them to the values sourcing the file in sh gives — single quotes,
//! double quotes and backslashes by the shell's rules, values spanning lines —
//! and prints each name the file assigns, in the order first assigned, as
//! `NAME=value` and one NUL byte (docs/specs/port.md, ruling 6).
//!
//! The one expansion kept is `$NAME` or `${NAME}` of a name the same file
//! assigned earlier, outside single quotes (ruling 7). Any other line — a
//! function, a command, an `if`, a substitution, any other expansion — is
//! refused: one stderr line naming the file and the line, nothing on stdout,
//! exit 78, EX_CONFIG (ruling 8). The file is never executed.

use std::io::{Read, Write};

/// The exit status of a refused file: EX_CONFIG.
const EX_CONFIG: u8 = 78;

const USAGE: &str = "usage: agentic-sdlc policy-values <file|->";

/// The values a file assigns, in first-assignment order, each its last value.
#[derive(Debug, Default, PartialEq)]
pub struct Values(Vec<(String, Vec<u8>)>);

impl Values {
    pub fn get(&self, name: &str) -> Option<&[u8]> {
        self.0.iter().find(|(n, _)| n == name).map(|(_, v)| v.as_slice())
    }

    fn set(&mut self, name: String, value: Vec<u8>) {
        match self.0.iter_mut().find(|(n, _)| *n == name) {
            Some(slot) => slot.1 = value,
            None => self.0.push((name, value)),
        }
    }

    /// `NAME=value` and one NUL byte per name.
    pub fn render(&self) -> Vec<u8> {
        let mut out = Vec::new();
        for (name, value) in &self.0 {
            out.extend_from_slice(name.as_bytes());
            out.push(b'=');
            out.extend_from_slice(value);
            out.push(0);
        }
        out
    }

    /// Each name and its value, in first-assignment order.
    pub fn into_pairs(self) -> Vec<(String, Vec<u8>)> {
        self.0
    }

    #[cfg(test)]
    pub fn pairs(&self) -> &[(String, Vec<u8>)] {
        &self.0
    }
}

/// `agentic-sdlc policy-values <file|->`.
pub fn run(args: &[String]) -> u8 {
    let [file] = args else {
        eprintln!("{USAGE}");
        return 2;
    };
    let mut text = Vec::new();
    let read = if file == "-" {
        std::io::stdin().read_to_end(&mut text)
    } else {
        std::fs::File::open(file).and_then(|mut f| f.read_to_end(&mut text))
    };
    if let Err(e) = read {
        eprintln!("x {file}: cannot read it: {e}");
        return 2;
    }
    match parse(&text) {
        Ok(values) => {
            let mut out = std::io::stdout().lock();
            if out.write_all(&values.render()).and_then(|()| out.flush()).is_err() {
                return 1;
            }
            0
        }
        Err(line) => {
            eprintln!("x {file}:{line}: not a comment, a blank or an assignment — a policy file is read, never run");
            EX_CONFIG
        }
    }
}

/// Read a policy file's text to its values, or the number of the first line
/// that is not a comment, a blank or an assignment.
pub fn parse(text: &[u8]) -> Result<Values, usize> {
    let mut p = Parser { s: text, i: 0, line: 1, values: Values::default() };
    while p.i < p.s.len() {
        p.statement()?;
    }
    Ok(p.values)
}

struct Parser<'a> {
    s: &'a [u8],
    i: usize,
    line: usize,
    values: Values,
}

fn is_blank(c: u8) -> bool {
    c == b' ' || c == b'\t'
}

fn is_name_start(c: u8) -> bool {
    c.is_ascii_alphabetic() || c == b'_'
}

fn is_name(c: u8) -> bool {
    c.is_ascii_alphanumeric() || c == b'_'
}

impl Parser<'_> {
    fn peek(&self) -> Option<u8> {
        self.s.get(self.i).copied()
    }

    fn peek2(&self) -> Option<u8> {
        self.s.get(self.i + 1).copied()
    }

    /// Step over one byte, counting the line it ends.
    fn bump(&mut self) -> u8 {
        let c = self.s[self.i];
        self.i += 1;
        if c == b'\n' {
            self.line += 1;
        }
        c
    }

    /// Blanks, and an unquoted backslash-newline, which the shell removes.
    fn skip_blanks(&mut self) {
        loop {
            match self.peek() {
                Some(c) if is_blank(c) => {
                    self.bump();
                }
                Some(b'\\') if self.peek2() == Some(b'\n') => {
                    self.bump();
                    self.bump();
                }
                _ => return,
            }
        }
    }

    /// One line: a blank, a comment, or assignments with an optional
    /// trailing comment, through its newline.
    fn statement(&mut self) -> Result<(), usize> {
        self.skip_blanks();
        loop {
            match self.peek() {
                None => return Ok(()),
                Some(b'\n') => {
                    self.bump();
                    return Ok(());
                }
                Some(b'#') => {
                    while let Some(c) = self.peek() {
                        if c == b'\n' {
                            break;
                        }
                        self.bump();
                    }
                }
                Some(c) if is_name_start(c) => {
                    self.assignment()?;
                    // A word ends at a blank, a newline or the end; anything
                    // else glued on (`X='a';`) is refused by the next turn.
                    match self.peek() {
                        None | Some(b'\n') => {}
                        Some(c) if is_blank(c) || (c == b'\\' && self.peek2() == Some(b'\n')) => self.skip_blanks(),
                        Some(_) => return Err(self.line),
                    }
                }
                Some(_) => return Err(self.line),
            }
        }
    }

    /// `NAME=word`, assigned as soon as it is read: a later assignment on
    /// the same line sees it, as in sh.
    fn assignment(&mut self) -> Result<(), usize> {
        let start = self.i;
        while self.peek().is_some_and(is_name) {
            self.bump();
        }
        if self.peek() != Some(b'=') {
            return Err(self.line);
        }
        let name = String::from_utf8(self.s[start..self.i].to_vec()).map_err(|_| self.line)?;
        self.bump();
        let value = self.word()?;
        self.values.set(name, value);
        Ok(())
    }

    /// An assignment's value: unquoted, single- and double-quoted parts
    /// joined, up to an unquoted blank, newline or the end.
    fn word(&mut self) -> Result<Vec<u8>, usize> {
        let mut out = Vec::new();
        let mut first = true;
        loop {
            let Some(c) = self.peek() else { return Ok(out) };
            match c {
                b' ' | b'\t' | b'\n' => return Ok(out),
                b'\'' => {
                    let opened = self.line;
                    self.bump();
                    loop {
                        match self.peek() {
                            None => return Err(opened),
                            Some(b'\'') => {
                                self.bump();
                                break;
                            }
                            Some(0) => return Err(self.line),
                            Some(_) => out.push(self.bump()),
                        }
                    }
                }
                b'"' => {
                    let opened = self.line;
                    self.bump();
                    loop {
                        match self.peek() {
                            None => return Err(opened),
                            Some(b'"') => {
                                self.bump();
                                break;
                            }
                            Some(b'\\') => {
                                self.bump();
                                match self.peek() {
                                    None => return Err(opened),
                                    Some(b'\n') => {
                                        self.bump();
                                    }
                                    Some(e @ (b'$' | b'`' | b'"' | b'\\')) => {
                                        self.bump();
                                        out.push(e);
                                    }
                                    Some(_) => out.push(b'\\'),
                                }
                            }
                            Some(b'$') => self.expand(&mut out)?,
                            Some(b'`') | Some(0) => return Err(self.line),
                            Some(_) => out.push(self.bump()),
                        }
                    }
                }
                b'\\' => {
                    self.bump();
                    match self.peek() {
                        None => {}
                        Some(b'\n') => {
                            self.bump();
                        }
                        Some(0) => return Err(self.line),
                        Some(_) => out.push(self.bump()),
                    }
                }
                b'$' => self.expand(&mut out)?,
                // A tilde opening the value, or after a colon, would expand.
                b'~' if first || out.last() == Some(&b':') => return Err(self.line),
                b';' | b'&' | b'|' | b'<' | b'>' | b'(' | b')' | b'`' | 0 => return Err(self.line),
                _ => out.push(self.bump()),
            }
            first = false;
        }
    }

    /// `$NAME` or `${NAME}` of a name this file assigned earlier; any other
    /// `$` is refused.
    fn expand(&mut self, out: &mut Vec<u8>) -> Result<(), usize> {
        self.bump();
        let braced = self.peek() == Some(b'{');
        if braced {
            self.bump();
        }
        let start = self.i;
        if !self.peek().is_some_and(is_name_start) {
            return Err(self.line);
        }
        while self.peek().is_some_and(is_name) {
            self.bump();
        }
        let end = self.i;
        if braced {
            if self.peek() != Some(b'}') {
                return Err(self.line);
            }
            self.bump();
        }
        let name = std::str::from_utf8(&self.s[start..end]).map_err(|_| self.line)?;
        let value = self.values.get(name).ok_or(self.line)?;
        out.extend_from_slice(value);
        Ok(())
    }
}
