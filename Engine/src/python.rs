//! A candidate must consist entirely of supported bytecode adjacent to
//! matching sources. Source files only contribute metadata to the review.
use crate::dir::{Dir, Metadata};
use std::ffi::CString;

pub const FILE_LIMIT: usize = 256;
pub const MAX_BYTES: u64 = 1 << 20;
const TOTAL_BYTES: u64 = 16 << 20;

pub fn allowed(root: &str, path: &str, folder: &Dir) -> bool {
    // On a case-insensitive volume, a successful lookup need not have used
    // the on-disk spelling. Verify every component, including the root.
    #[cfg(target_os = "macos")]
    if !folder
        .canonical()
        .is_ok_and(|p| p == format!("{root}/{path}"))
    {
        return false;
    }
    #[cfg(not(target_os = "macos"))]
    let _ = folder;
    let parent = path.rsplit_once('/').map_or("", |(p, _)| p);
    !root.split('/').chain(parent.split('/')).any(|name| {
        matches!(
            name.to_ascii_lowercase().as_str(),
            ".venv"
                | "venv"
                | "site-packages"
                | "dist-packages"
                | ".tox"
                | ".nox"
                | ".conda"
                | "__pypackages__"
                | ".eggs"
                | "__pycache__"
                | ".build"
                | "node_modules"
        )
    })
}

pub struct Pair {
    filename: CString,
    bytecode: Metadata,
    tag: &'static str,
    pub source_name: CString,
    pub source: Metadata,
}

fn regular(m: Metadata, uid: u32) -> bool {
    m.is_file()
        && m.owned(uid)
        && m.inode != 0
        && m.links == 1
        && m.logical > 0
        && m.allocated > 0
        && m.mode & 0o7111 == 0
        && m.modified > 0
        && (0..1_000_000_000).contains(&m.modified_ns)
}

fn parse(name: &str) -> Option<(&str, &'static str)> {
    let (stem, tag) = name.strip_suffix(".pyc")?.rsplit_once(".cpython-")?;
    let tag = match tag {
        "315" => "315",
        "39" => "39",
        _ => return None,
    };
    let mut bytes = stem.bytes();
    let first = bytes.next()?;
    if !(first.is_ascii_alphabetic() || first == b'_')
        || !bytes.all(|b| b.is_ascii_alphanumeric() || b == b'_')
    {
        return None;
    }
    Some((stem, tag))
}

pub fn bind(
    entries: Vec<(String, Metadata)>,
    parent: &Dir,
    names: &[CString],
    uid: u32,
) -> Option<Vec<Pair>> {
    if entries.is_empty()
        || entries.len() > FILE_LIMIT
        || names
            .binary_search_by(|s| s.as_c_str().cmp(c"__pycache__"))
            .is_err()
    {
        return None;
    }
    let mut remaining = TOTAL_BYTES;
    let mut pairs = Vec::with_capacity(entries.len());
    let mut version = None;
    for (name, bytecode) in entries {
        let (stem, tag) = parse(&name)?;
        if version.replace(tag).is_some_and(|t| t != tag)
            || !regular(bytecode, uid)
            || !(96..=MAX_BYTES).contains(&bytecode.logical)
        {
            return None;
        }
        remaining = remaining.checked_sub(bytecode.logical)?;
        let source_name = CString::new(format!("{stem}.py")).ok()?;
        // Require the literal entry, not a case-insensitive or normalized alias.
        names.binary_search(&source_name).ok()?;
        let source = parent.entry(&source_name).ok()?;
        if !regular(source, uid)
            || source.device != bytecode.device
            || source.inode == bytecode.inode
            || !parent.readable_file(&source_name, source, uid)
            || source.logical > u64::from(u32::MAX)
            || source.modified > i64::from(u32::MAX)
            || (source.modified, source.modified_ns) > (bytecode.modified, bytecode.modified_ns)
        {
            return None;
        }
        pairs.push(Pair {
            filename: CString::new(name).ok()?,
            bytecode,
            tag,
            source_name,
            source,
        });
    }
    Some(pairs)
}

impl Pair {
    /// Only after reconciling the approved metadata fingerprint. No Python
    /// interpreter or project code runs, and we never open a source file.
    pub fn valid(&self, folder: &Dir, root: &str, path: &str) -> bool {
        let Some(data) = folder.read_bytecode(&self.filename, self.bytecode) else {
            return false;
        };
        let Some(parent) = path.strip_suffix("__pycache__") else {
            return false;
        };
        self.source_name.to_str().is_ok_and(|name| {
            let source = format!("{root}/{parent}{name}");
            crate::bytecode::valid(&data, self.tag, &source, self.source)
        })
    }

    pub fn unchanged(&self, parent: &Dir, folder: &Dir, uid: u32) -> bool {
        parent.readable_file(&self.source_name, self.source, uid)
            && folder.readable_file(&self.filename, self.bytecode, uid)
    }
}
