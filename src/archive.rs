//! The kit archive: the files the program carries, in one flat byte format.
//! The build script writes it and the program reads it, so both include this
//! one file and the format has one home.
//!
//! Layout: the magic, then per entry a tag byte (`f` a file, `l` a symlink),
//! the file's permission bits (u32, 0 for a symlink), the path's length (u32)
//! and bytes, then the content's length (u64) and bytes — a file's content or
//! a symlink's target. Every integer is little-endian.

pub const MAGIC: &[u8; 8] = b"ASDLKIT1";

#[derive(Debug, PartialEq, Eq)]
pub enum Entry {
    File { path: String, mode: u32, data: Vec<u8> },
    Link { path: String, target: String },
}

impl Entry {
    pub fn path(&self) -> &str {
        match self {
            Entry::File { path, .. } | Entry::Link { path, .. } => path,
        }
    }
}

// The build script writes the archive; the program only reads it.
#[cfg_attr(not(test), allow(dead_code))]
pub fn encode(entries: &[Entry]) -> Vec<u8> {
    let mut out = MAGIC.to_vec();
    for entry in entries {
        let (tag, mode, body) = match entry {
            Entry::File { mode, data, .. } => (b'f', *mode, data.as_slice()),
            Entry::Link { target, .. } => (b'l', 0, target.as_bytes()),
        };
        out.push(tag);
        out.extend_from_slice(&mode.to_le_bytes());
        out.extend_from_slice(&(entry.path().len() as u32).to_le_bytes());
        out.extend_from_slice(entry.path().as_bytes());
        out.extend_from_slice(&(body.len() as u64).to_le_bytes());
        out.extend_from_slice(body);
    }
    out
}

pub fn decode(bytes: &[u8]) -> Result<Vec<Entry>, String> {
    let mut rest = bytes
        .strip_prefix(MAGIC.as_slice())
        .ok_or("the carried kit has no archive header")?;
    let mut entries = Vec::new();
    while let Some((&tag, after)) = rest.split_first() {
        rest = after;
        let mode = u32::from_le_bytes(take(&mut rest, 4)?.try_into().unwrap());
        let path_len = u32::from_le_bytes(take(&mut rest, 4)?.try_into().unwrap()) as usize;
        let path = utf8(take(&mut rest, path_len)?)?;
        let body_len = u64::from_le_bytes(take(&mut rest, 8)?.try_into().unwrap()) as usize;
        let body = take(&mut rest, body_len)?;
        entries.push(match tag {
            b'f' => Entry::File { path, mode, data: body.to_vec() },
            b'l' => Entry::Link { path, target: utf8(body)? },
            other => return Err(format!("the carried kit has an entry of unknown kind {other}")),
        });
    }
    Ok(entries)
}

fn take<'a>(rest: &mut &'a [u8], n: usize) -> Result<&'a [u8], String> {
    if rest.len() < n {
        return Err("the carried kit's archive is truncated".into());
    }
    let (head, tail) = rest.split_at(n);
    *rest = tail;
    Ok(head)
}

fn utf8(bytes: &[u8]) -> Result<String, String> {
    String::from_utf8(bytes.to_vec()).map_err(|_| "the carried kit names a path that is not UTF-8".into())
}
