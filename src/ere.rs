//! A whole-value matcher for the POSIX extended regular expressions the trace
//! writer's tables carry — `grep -Eq "^(<ERE>)$"` in the C locale, which is
//! what the sh writer asked of every shape row, without a regex crate: the
//! program builds from its own sources alone.
//!
//! The subset is the one the tables use: literals, `.`, bracket expressions
//! with ranges and `^` negation, groups, `|`, and the `*` `+` `?` `{n}`
//! `{n,}` `{n,m}` repeats. Matching is on bytes, as the C locale's is. An
//! expression outside the subset matches nothing, so a table row the program
//! cannot read refuses rather than passing.

enum Node {
    Byte(u8),
    Any,
    Class { ranges: Vec<(u8, u8)>, negated: bool },
    Group(Vec<Vec<Node>>),
    Repeat { node: Box<Node>, min: usize, max: Option<usize> },
}

/// `value` matches `ere` whole, byte by byte.
pub fn matches(value: &str, ere: &str) -> bool {
    let Some(alts) = parse(ere.as_bytes()) else { return false };
    let s = value.as_bytes();
    alts.iter().any(|seq| run(seq, s, 0, &mut |i| i == s.len()))
}

fn parse(re: &[u8]) -> Option<Vec<Vec<Node>>> {
    let mut pos = 0;
    let alts = parse_alts(re, &mut pos)?;
    (pos == re.len()).then_some(alts)
}

fn parse_alts(re: &[u8], pos: &mut usize) -> Option<Vec<Vec<Node>>> {
    let mut alts = vec![Vec::new()];
    while *pos < re.len() {
        match re[*pos] {
            b')' => break,
            b'|' => {
                *pos += 1;
                alts.push(Vec::new());
            }
            _ => {
                let atom = parse_atom(re, pos)?;
                let node = parse_repeat(re, pos, atom)?;
                alts.last_mut()?.push(node);
            }
        }
    }
    Some(alts)
}

fn parse_atom(re: &[u8], pos: &mut usize) -> Option<Node> {
    let c = re[*pos];
    *pos += 1;
    Some(match c {
        b'.' => Node::Any,
        b'(' => {
            let alts = parse_alts(re, pos)?;
            (re.get(*pos) == Some(&b')')).then_some(())?;
            *pos += 1;
            Node::Group(alts)
        }
        b'[' => parse_class(re, pos)?,
        b'\\' => {
            let e = *re.get(*pos)?;
            *pos += 1;
            Node::Byte(e)
        }
        b'*' | b'+' | b'?' | b'{' | b'^' | b'$' => return None,
        _ => Node::Byte(c),
    })
}

fn parse_class(re: &[u8], pos: &mut usize) -> Option<Node> {
    let mut negated = false;
    if re.get(*pos) == Some(&b'^') {
        negated = true;
        *pos += 1;
    }
    let mut ranges = Vec::new();
    let mut first = true;
    loop {
        let c = *re.get(*pos)?;
        if c == b']' && !first {
            *pos += 1;
            break;
        }
        if c == b'[' && re.get(*pos + 1) == Some(&b':') {
            return None;
        }
        first = false;
        *pos += 1;
        if re.get(*pos) == Some(&b'-') && re.get(*pos + 1).is_some_and(|&n| n != b']') {
            let hi = re[*pos + 1];
            *pos += 2;
            ranges.push((c, hi));
        } else {
            ranges.push((c, c));
        }
    }
    Some(Node::Class { ranges, negated })
}

fn parse_repeat(re: &[u8], pos: &mut usize, mut node: Node) -> Option<Node> {
    while let Some(&c) = re.get(*pos) {
        let (min, max) = match c {
            b'*' => (0, None),
            b'+' => (1, None),
            b'?' => (0, Some(1)),
            b'{' => {
                let close = re[*pos..].iter().position(|&b| b == b'}')? + *pos;
                let body = std::str::from_utf8(&re[*pos + 1..close]).ok()?;
                let bound = match body.split_once(',') {
                    None => {
                        let n = body.parse().ok()?;
                        (n, Some(n))
                    }
                    Some((lo, "")) => (lo.parse().ok()?, None),
                    Some((lo, hi)) => (lo.parse().ok()?, Some(hi.parse().ok()?)),
                };
                *pos = close;
                bound
            }
            _ => break,
        };
        *pos += 1;
        node = Node::Repeat { node: Box::new(node), min, max };
    }
    Some(node)
}

/// Match `seq` against `s` from `i`, handing every end it can reach to `k`
/// until one is accepted: backtracking by continuation, so a repeat gives
/// back what the rest of the sequence needs.
fn run(seq: &[Node], s: &[u8], i: usize, k: &mut dyn FnMut(usize) -> bool) -> bool {
    let Some((node, rest)) = seq.split_first() else { return k(i) };
    one(node, s, i, &mut |j| run(rest, s, j, k))
}

fn one(node: &Node, s: &[u8], i: usize, k: &mut dyn FnMut(usize) -> bool) -> bool {
    match node {
        Node::Byte(b) => s.get(i) == Some(b) && k(i + 1),
        Node::Any => i < s.len() && k(i + 1),
        Node::Class { ranges, negated } => match s.get(i) {
            Some(&c) => ranges.iter().any(|&(lo, hi)| lo <= c && c <= hi) != *negated && k(i + 1),
            None => false,
        },
        Node::Group(alts) => alts.iter().any(|seq| run(seq, s, i, k)),
        Node::Repeat { node, min, max } => repeat(node, *min, *max, s, i, 0, k),
    }
}

fn repeat(node: &Node, min: usize, max: Option<usize>, s: &[u8], i: usize, n: usize, k: &mut dyn FnMut(usize) -> bool) -> bool {
    // Greedy: one more first, then stop here. A pass that consumed nothing
    // does not count again, so an empty-matching body cannot loop.
    if max.is_none_or(|m| n < m) && one(node, s, i, &mut |j| j > i && repeat(node, min, max, s, j, n + 1, k)) {
        return true;
    }
    n >= min && k(i)
}
