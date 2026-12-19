//! Shape rules for explicitly selected local trees. Unknown content is a
//! blocker, even when the surrounding directory has the expected name.
use crate::{
    dir::{Dir, Metadata},
    Candidate, Item,
};
use sha2::{Digest, Sha256};
use std::ffi::CString;

pub(crate) const QUIET: i64 = 14 * 86_400;

pub(crate) fn excluded(name: &str) -> bool {
    let lower = name.to_lowercase();
    let n = lower.as_str();
    matches!(
        n,
        ".trash"
            | ".trashes"
            | ".git"
            | ".svn"
            | ".hg"
            | ".ssh"
            | ".aws"
            | ".gnupg"
            | "cloudstorage"
            | "mobile documents"
            | "dropbox"
            | "onedrive"
            | "icloud drive"
            | "keychains"
            | "mail"
            | "backups.backupdb"
            | "group containers"
            | "containers"
            | "application scripts"
            | "coresimulator"
    ) || n.starts_with("onedrive - ")
        || n.starts_with("dropbox (")
        || matches!(
            n.rsplit_once('.').map(|(_, ext)| ext),
            Some(
                "app"
                    | "bundle"
                    | "framework"
                    | "plugin"
                    | "appex"
                    | "xpc"
                    | "photoslibrary"
                    | "photolibrary"
                    | "musiclibrary"
                    | "icloud"
                    | "sparsebundle"
                    | "backupbundle"
                    | "xcarchive"
                    | "dsym"
                    | "pages"
                    | "numbers"
                    | "key"
                    | "pkg"
                    | "rtfd"
                    | "playground"
                    | "kext"
                    | "vmdk"
                    | "pvm"
                    | "vmwarevm"
                    | "band"
                    | "logicx"
                    | "xcodeproj"
                    | "xcworkspace"
            )
        )
}

pub(crate) fn valid(name: &str) -> bool {
    !matches!(name, "" | "." | "..") && !name.chars().any(|c| {
        c.is_control() || matches!(c,'/'|'\\'|'\u{200e}'|'\u{200f}'|'\u{202a}'..='\u{202e}'|'\u{2066}'..='\u{2069}')
    })
}

pub(crate) fn allowed_root(path: &str) -> bool {
    if !path.starts_with('/')
        || path.len() >= 1024
        || !path.split('/').skip(1).all(|p| valid(p) && !excluded(p))
    {
        return false;
    }
    let lower = path.to_lowercase();
    let first = lower.split('/').nth(1).unwrap_or_default();
    if matches!(
        first,
        ".vol"
            | "system"
            | "volumes"
            | "dev"
            | "bin"
            | "sbin"
            | "usr"
            | "library"
            | "applications"
            | "network"
            | "cores"
            | "opt"
            | "etc"
            | "proc"
            | "sys"
    ) {
        return false;
    }
    if matches!(
        lower.as_str(),
        "/users"
            | "/home"
            | "/private"
            | "/private/var"
            | "/private/var/folders"
            | "/private/tmp"
            | "/tmp"
            | "/var"
    ) {
        return false;
    }
    if matches!(first, "users" | "home") && lower.split('/').count() <= 3 {
        return false;
    }
    if lower.ends_with("/library") || lower.contains("/library/developer/xcode/archives") {
        return false;
    }
    if let Ok(home) = std::env::var("HOME") {
        if lower == home.to_lowercase() {
            return false;
        }
    }
    true
}

fn snapshot(h: &mut Sha256, name: &str, m: Metadata) {
    h.update((name.len() as u64).to_le_bytes());
    h.update(name.as_bytes());
    for v in [
        m.device,
        m.inode,
        m.links,
        m.uid.into(),
        m.gid.into(),
        m.mode.into(),
        m.flags.into(),
        m.modified as u64,
        m.modified_ns as u64,
        m.changed as u64,
        m.changed_ns as u64,
        m.logical,
        m.allocated,
    ] {
        h.update(v.to_le_bytes());
    }
}

#[derive(Clone)]
pub(crate) struct Lineage {
    pub trusted: bool,
    pub debug: u64,
    cargo: bool,
    stamp: Sha256,
}

impl Lineage {
    pub fn root(m: Metadata, user: u32) -> Self {
        let mut stamp = Sha256::new();
        stamp.update(b"tidekeep-v1");
        stamp.update(m.device.to_le_bytes());
        stamp.update(m.inode.to_le_bytes());
        Self {
            trusted: m.owned(user),
            debug: 0,
            cargo: false,
            stamp,
        }
    }

    pub fn child(&self, parent: &Dir, child: &Dir, path: &str, m: Metadata, user: u32) -> Self {
        let mut next = self.clone();
        next.trusted &= m.owned(user);
        next.stamp.update(m.inode.to_le_bytes());
        let name = path.rsplit('/').next().unwrap_or_default();
        if name == "target" {
            next.cargo = true;
            for (d, entry) in [
                (parent, c"Cargo.toml"),
                (child, c"CACHEDIR.TAG"),
                (child, c".rustc_info.json"),
            ] {
                match d.entry(entry) {
                    Ok(marker)
                        if marker.is_file()
                            && !marker.dataless()
                            && marker.device == m.device
                            && marker.links == 1
                            && marker.logical > 0
                            && marker.owned(user) =>
                    {
                        snapshot(&mut next.stamp, entry.to_str().unwrap(), marker)
                    }
                    _ => next.cargo = false,
                }
            }
        }
        if path == "target/debug" || path.ends_with("/target/debug") {
            next.debug = m.inode;
        }
        next
    }
}

pub(crate) struct Audit {
    pub candidate: Candidate,
    hash: Sha256,
    blocked: &'static str,
    shape: bool,
}

impl Audit {
    pub fn discover(root: &str, path: &str, m: Metadata, parents: &Lineage) -> Option<Self> {
        let name = path.rsplit('/').next()?;
        let (kind, mut blocked) = match name {
            "incremental"
                if path == "target/debug/incremental"
                    || path.ends_with("/target/debug/incremental") =>
            {
                (
                    "cargo",
                    if parents.cargo && parents.debug != 0 {
                        ""
                    } else {
                        "Cargo workspace markers are missing or ambiguous."
                    },
                )
            }
            "Index.noindex" => (
                "xcode",
                "Inspect this Xcode index in Finder. Its workspace and usage need manual review.",
            ),
            "node_modules" => (
                "node",
                "Dependencies may include local edits or require a download.",
            ),
            ".build" => (
                "swift",
                "Build products may include local artifacts. Review in Finder.",
            ),
            ".gradle" => ("gradle", "Gradle may store settings or credentials here."),
            "__pycache__" | ".venv" => (
                "python",
                "Review this Python environment in Finder before making changes.",
            ),
            ".next" | ".nuxt" | ".turbo" | ".parcel-cache" | ".vite" => {
                ("build", "This build folder needs manual review in Finder.")
            }
            _ => return None,
        };
        let project_path = if kind == "cargo" {
            path.strip_suffix("target/debug/incremental")?
                .trim_end_matches('/')
        } else {
            path.rsplit_once('/').map(|x| x.0).unwrap_or_default()
        };
        let mut project = if project_path.is_empty() {
            root.rsplit('/').next()?
        } else {
            project_path.rsplit('/').next()?
        };
        if kind == "xcode" {
            if let Some((label, hash)) = project.rsplit_once('-') {
                if hash.len() == 26
                    && hash.bytes().all(|c| c.is_ascii_lowercase())
                    && !label.is_empty()
                {
                    project = label;
                }
            }
        }
        if !parents.trusted {
            blocked = "Ownership or write permissions require manual review.";
        }
        let mut hash = parents.stamp.clone();
        snapshot(&mut hash, path, m);
        Some(Self {
            candidate: Candidate {
                path: path.into(),
                project: project.into(),
                kind: kind.into(),
                bytes: 0,
                logical: 0,
                files: 0,
                modified: m.modified,
                eligible: false,
                reason: String::new(),
                fingerprint: String::new(),
                device: m.device,
                inode: m.inode,
            },
            hash,
            blocked,
            shape: false,
        })
    }

    /// Validate every session independently. A complete sibling cannot
    /// supply a missing marker for a partial or unexpected session.
    pub fn inspect_directory(&mut self, path: &str, names: &[CString]) {
        if !self.blocked.is_empty() || path.len() <= self.candidate.path.len() {
            return;
        }
        let tail = &path[self.candidate.path.len() + 1..];
        if tail.split('/').count() != 2 {
            return;
        }
        for marker in ["dep-graph.bin", "query-cache.bin", "work-products.bin"] {
            if names
                .binary_search_by(|name| name.as_bytes().cmp(marker.as_bytes()))
                .is_err()
            {
                self.blocked = "Incomplete incremental session. Inspect this cache in Finder.";
                return;
            }
        }
        self.shape = true;
    }

    pub fn origin(&self) -> [u8; 32] {
        self.hash.clone().finalize().into()
    }

    pub fn observe(&mut self, path: &str, m: Metadata, owner: bool, links_ok: bool) {
        self.candidate.modified = self.candidate.modified.max(m.modified);
        snapshot(&mut self.hash, path, m);
        if !self.blocked.is_empty() {
            return;
        }
        if !owner || !links_ok || m.modified <= 0 {
            self.blocked = "Ownership or a shared file needs manual review.";
            return;
        }
        let tail = &path[self.candidate.path.len() + 1..];
        if !cargo_artifact(tail, m) {
            self.blocked = "Unexpected content in this cache. Review the folder in Finder.";
        }
    }

    pub fn finish(mut self, item: &Item, skipped: bool, now: i64) -> Candidate {
        let c = &mut self.candidate;
        c.bytes = item.bytes;
        c.logical = item.logical;
        c.files = item.files;
        c.fingerprint = format!("{:x}", self.hash.finalize());
        if skipped && self.blocked.is_empty() {
            self.blocked = "Some items could not be inspected. Review the folder in Finder.";
        }
        if self.blocked.is_empty() && (!self.shape || c.files == 0 || c.bytes == 0) {
            self.blocked = "No recognized incremental session with allocated files.";
        }
        if self.blocked.is_empty() && (c.modified <= 0 || c.modified > now.saturating_sub(QUIET)) {
            self.blocked = "Updated within 14 days or has an uncertain modification time.";
        }
        c.eligible = self.blocked.is_empty();
        c.reason = if c.eligible {
            "Cargo can regenerate this cache. The next changed build may take longer."
        } else {
            self.blocked
        }
        .into();
        self.candidate
    }
}

fn alnum(s: &str) -> bool {
    !s.is_empty()
        && s.bytes()
            .all(|b| b.is_ascii_lowercase() || b.is_ascii_digit())
}

fn cargo_artifact(tail: &str, m: Metadata) -> bool {
    let mut parts = tail.split('/');
    let Some((krate, id)) = parts.next().and_then(|n| n.rsplit_once('-')) else {
        return false;
    };
    if krate.is_empty()
        || !krate
            .bytes()
            .all(|b| b.is_ascii_alphanumeric() || b == b'_')
        || id.len() != 13
        || !alnum(id)
    {
        return false;
    }
    let Some(session) = parts.next() else {
        return m.is_dir();
    };
    let Some(suffix) = session.strip_prefix("s-") else {
        return false;
    };
    if let Some(lock) = suffix.strip_suffix(".lock") {
        return m.is_file()
            && m.logical == 0
            && parts.next().is_none()
            && valid_session(lock, false);
    }
    if !valid_session(suffix, true) {
        return false;
    }
    let Some(artifact) = parts.next() else {
        return m.is_dir();
    };
    if parts.next().is_some() || !m.is_file() || m.logical == 0 || m.mode & 0o111 != 0 {
        return false;
    }
    matches!(
        artifact,
        "dep-graph.bin" | "work-products.bin" | "query-cache.bin"
    ) || artifact
        .strip_suffix(".o")
        .is_some_and(|id| id.len() == 25 && alnum(id))
}
fn valid_session(s: &str, folder: bool) -> bool {
    let mut parts = s.split('-');
    parts.next().is_some_and(|s| s.len() == 10 && alnum(s))
        && parts.next().is_some_and(|s| s.len() == 7 && alnum(s))
        && (!folder || parts.next().is_some_and(|s| s.len() == 25 && alnum(s)))
        && parts.next().is_none()
}
