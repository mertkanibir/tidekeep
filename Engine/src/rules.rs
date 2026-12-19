//! Shape rules for explicitly selected local trees. Unknown content is a
//! blocker, even when the surrounding directory has the expected name.
use crate::{
    dir::{Dir, Metadata},
    Candidate, Item,
};
use sha2::{Digest, Sha256};
use std::ffi::{CStr, CString};

pub(crate) const QUIET: i64 = 14 * 86_400;
const BYTECODE_LIMIT: usize = 4096;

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

pub(crate) fn protected_child(root: &str, parent: &str, name: &str) -> bool {
    if excluded(name) {
        return true;
    }
    let container = if parent.is_empty() { root } else { parent };
    name.eq_ignore_ascii_case("Archives")
        && container
            .rsplit('/')
            .next()
            .is_some_and(|n| n.eq_ignore_ascii_case("Xcode"))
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
    if lower.ends_with("/library")
        || lower.ends_with("/xcode/archives")
        || lower.contains("/xcode/archives/")
    {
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
    path_inodes: Vec<u64>,
}

impl Lineage {
    pub fn root(dir: &Dir, m: Metadata, user: u32) -> Self {
        let mut stamp = Sha256::new();
        stamp.update(b"tidekeep-v1");
        stamp.update(m.device.to_le_bytes());
        stamp.update(m.inode.to_le_bytes());
        Self {
            trusted: dir.traversable(m, user, false),
            debug: 0,
            cargo: false,
            stamp,
            path_inodes: Vec::new(),
        }
    }

    pub fn child(&self, parent: &Dir, child: &Dir, path: &str, m: Metadata, user: u32) -> Self {
        let mut next = self.clone();
        let is_debug = path == "target/debug" || path.ends_with("/target/debug");
        let name = path.rsplit('/').next().unwrap_or_default();
        // Cargo needs a writable debug parent. A bytecode cache must also
        // be writable by its owner for normal module imports.
        next.trusted &= child.traversable(m, user, is_debug || name == "__pycache__");
        next.stamp.update(m.inode.to_le_bytes());
        next.path_inodes.push(m.inode);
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
                            && d.readable_file(entry, marker, user) =>
                    {
                        snapshot(&mut next.stamp, entry.to_str().unwrap(), marker)
                    }
                    _ => next.cargo = false,
                }
            }
        }
        if is_debug {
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
    // Bounded independently of the traversal's directory name budget.
    sources: Vec<CString>,
}

// Xcode gives each workspace a generated lowercase suffix. Keep ordinary
// project names containing dashes intact.
fn xcode_label(project: &str) -> Option<&str> {
    let (label, hash) = project.rsplit_once('-')?;
    if !label.is_empty()
        && (26..=28).contains(&hash.len())
        && hash.bytes().all(|c| c.is_ascii_lowercase())
    {
        Some(label)
    } else {
        None
    }
}

impl Audit {
    pub fn discover<'a>(
        root: &'a str,
        path: &'a str,
        m: Metadata,
        parents: &Lineage,
        parent: &Dir,
        folder: &Dir,
    ) -> Option<Self> {
        let name = path.rsplit('/').next()?;
        let label = |relative: &'a str| {
            if relative.is_empty() {
                root.rsplit('/').next().unwrap_or_default()
            } else {
                relative.rsplit('/').next().unwrap_or_default()
            }
        };
        let mut project = label(path.rsplit_once('/').map(|x| x.0).unwrap_or_default());
        let marker = |d: &Dir, n: &CStr| {
            d.entry(n).is_ok_and(|v| {
                v.device == m.device && !v.dataless() && v.is_file() && v.logical > 0
            })
        };
        let contains = |n: &CStr| {
            folder
                .entry(n)
                .is_ok_and(|v| v.device == m.device && !v.dataless() && v.is_dir())
        };
        let exact_tail = |suffix: &str| {
            path.strip_suffix(suffix)
                .is_some_and(|prefix| prefix.is_empty() || prefix.ends_with('/'))
        };
        let (kind, mut blocked) = match name {
            "incremental" if exact_tail("target/debug/incremental") => {
                project = label(
                    path.strip_suffix("target/debug/incremental")?
                        .trim_end_matches('/'),
                );
                (
                    "cargo",
                    if parents.cargo && parents.debug != 0 {
                        ""
                    } else {
                        "Cargo workspace markers are missing, inaccessible or ambiguous."
                    },
                )
            }
            "release"
                if parents.cargo
                    && exact_tail("target/release")
                    && (contains(c".fingerprint") || contains(c"deps") || contains(c"build")) =>
            {
                project = label(path.strip_suffix("target/release")?.trim_end_matches('/'));
                (
                    "cargoRelease",
                    "Release builds may include the only copy of a binary. Review in Finder.",
                )
            }
            "deps" if parents.cargo && parents.debug != 0 && exact_tail("target/debug/deps") => {
                project = label(
                    path.strip_suffix("target/debug/deps")?
                        .trim_end_matches('/'),
                );
                (
                    "cargoDeps",
                    "Review these compiled dependencies in Finder. Future builds may need them.",
                )
            }
            "Index.noindex" => {
                project = xcode_label(project).unwrap_or(project);
                (
                    "xcode",
                    "A normal Xcode build may only reindex changed files. Review in Finder.",
                )
            }
            "Build"
                if xcode_label(project).is_some()
                    && marker(parent, c"info.plist")
                    && (contains(c"Intermediates.noindex") || contains(c"Products")) =>
            {
                project = xcode_label(project)?;
                (
                    "xcodeBuild",
                    "Build products can include app bundles and debug symbols. Review in Finder.",
                )
            }
            "ModuleCache.noindex" if project == "DerivedData" => {
                project = "Xcode";
                (
                    "xcodeModules",
                    "Several workspaces may use these modules. Review in Finder.",
                )
            }
            "ModuleCache.noindex"
                if xcode_label(project).is_some()
                    && marker(parent, c"info.plist")
                    && marker(folder, c"Session.modulevalidation") =>
            {
                project = xcode_label(project)?;
                (
                    "xcodeModules",
                    "These compiled modules belong to a workspace. Review in Finder.",
                )
            }
            "node_modules" => (
                "node",
                "Dependencies may include local edits or require a download.",
            ),
            ".build"
                if marker(parent, c"Package.swift") || marker(folder, c"workspace-state.json") =>
            {
                (
                    "swift",
                    "Swift package builds may contain edited checkouts. Review in Finder.",
                )
            }
            ".gradle" => ("gradle", "Gradle may store settings or credentials here."),
            "build"
                if (marker(parent, c"build.gradle") || marker(parent, c"build.gradle.kts"))
                    && (contains(c"classes")
                        || contains(c"generated")
                        || contains(c"intermediates")
                        || contains(c"outputs")) =>
            {
                (
                    "gradle",
                    "Review Gradle build outputs and generated files in Finder.",
                )
            }
            "target"
                if marker(parent, c"pom.xml")
                    && !marker(parent, c"Cargo.toml")
                    && (contains(c"maven-status")
                        || contains(c"maven-archiver")
                        || contains(c"classes")) =>
            {
                (
                    "maven",
                    "Maven build outputs may include locally packaged binaries. Review in Finder.",
                )
            }
            "__pycache__" => (
                "pythonBytecode",
                if m.mode & 0o7000 != 0 || m.modified <= 0 || !python_project(root, path) {
                    "This Python location needs manual review in Finder."
                } else {
                    ""
                },
            ),
            ".venv" => (
                "python",
                "Review this Python environment in Finder before making changes.",
            ),
            ".build" | ".next" | ".nuxt" | ".turbo" | ".parcel-cache" | ".vite" => {
                ("build", "This build folder needs manual review in Finder.")
            }
            _ => return None,
        };
        if !parents.trusted {
            blocked = "Folder ownership or access permissions require manual review.";
        }
        let mut hash = parents.stamp.clone();
        snapshot(&mut hash, path, m);
        Some(Self {
            candidate: Candidate {
                ancestor_inodes: parents.path_inodes.split_last()?.1.to_vec(),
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
            sources: Vec::new(),
        })
    }

    /// Validate every session independently. A complete sibling cannot
    /// supply a missing marker for a partial or unexpected session.
    pub fn inspect_directory(&mut self, path: &str, names: &[CString]) {
        if self.is_bytecode() || !self.blocked.is_empty() || path.len() <= self.candidate.path.len()
        {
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

    pub fn needs_access(&self) -> bool {
        self.blocked.is_empty()
    }

    pub fn is_bytecode(&self) -> bool {
        self.candidate.kind == "pythonBytecode"
    }

    pub fn observe(&mut self, path: &str, m: Metadata, accessible: bool, links_ok: bool) {
        self.candidate.modified = self.candidate.modified.max(m.modified);
        snapshot(&mut self.hash, path, m);
        if !self.blocked.is_empty() {
            return;
        }
        if !accessible || !links_ok || m.modified <= 0 {
            self.blocked = "File permissions, timestamps or shared files need manual review.";
            return;
        }
        let tail = &path[self.candidate.path.len() + 1..];
        if self.is_bytecode() {
            if let Some(source) = bytecode_source(tail, m) {
                if self.sources.len() < BYTECODE_LIMIT {
                    self.sources.push(source);
                    return;
                }
            }
            self.blocked = "Only flat caches of recognized CPython bytecode can be reviewed.";
        } else if !cargo_artifact(tail, m) {
            self.blocked = "Unexpected content in this cache. Review the folder in Finder.";
        }
    }

    /// Adjacent sources are evidence only. Bind their metadata to approval
    /// without charging their sizes or including them in the proposed move.
    /// Require observed spellings even on case-insensitive filesystems.
    pub fn inspect_sources(&mut self, parent: &Dir, names: &[CString], user: u32) {
        if !self.is_bytecode() || !self.blocked.is_empty() {
            return;
        }
        let exact = |name: &CStr| names.binary_search_by(|n| n.as_c_str().cmp(name)).is_ok();
        if !exact(c"__pycache__")
            || !parent
                .meta()
                .is_ok_and(|m| m.mode & 0o7000 == 0 && parent.traversable(m, user, true))
        {
            self.blocked = "Python source folder access needs manual review.";
            return;
        }
        for name in &self.sources {
            let Some(source) = parent.entry(name).ok().filter(|m| {
                exact(name)
                    && m.device == self.candidate.device
                    && ordinary_python_file(*m)
                    && parent.readable_file(name, *m, user)
            }) else {
                self.blocked =
                    "Each bytecode file needs a matching readable Python source beside the cache.";
                return;
            };
            self.candidate.modified = self.candidate.modified.max(source.modified);
            snapshot(&mut self.hash, name.to_str().unwrap(), source);
        }
        self.shape = !self.sources.is_empty();
    }

    pub fn finish(mut self, item: &Item, skipped: bool, now: i64) -> Candidate {
        let python = self.is_bytecode();
        let c = &mut self.candidate;
        c.bytes = item.bytes;
        c.logical = item.logical;
        c.files = item.files;
        if skipped && self.blocked.is_empty() {
            self.blocked = "Some items could not be inspected. Review the folder in Finder.";
        }
        if self.blocked.is_empty() && (!self.shape || c.files == 0 || c.bytes == 0) {
            self.blocked = if python {
                "No complete Python bytecode cache with matching sources."
            } else {
                "No recognized incremental session with allocated files."
            };
        }
        if self.blocked.is_empty() && (c.modified <= 0 || c.modified > now.saturating_sub(QUIET)) {
            self.blocked = "Updated within 14 days or has an uncertain modification time.";
        }
        c.eligible = self.blocked.is_empty();
        if python && !c.eligible {
            c.kind = "python".into();
        }
        // A report-only observation must never look like an approval-ready
        // fingerprint in the narrow recheck, even if metadata matches.
        self.hash.update([u8::from(c.eligible)]);
        c.fingerprint = format!("{:x}", self.hash.finalize());
        c.reason = if python && c.eligible {
            "CPython can rebuild bytecode from adjacent source files. The next import may take longer."
        } else if c.eligible {
            "Cargo can regenerate this cache. The next changed build may take longer."
        } else {
            self.blocked
        }
        .into();
        self.candidate
    }
}

fn python_project(root: &str, path: &str) -> bool {
    let parent = path.rsplit_once('/').map_or("", |(p, _)| p);
    !root.split('/').chain(parent.split('/')).any(|part| {
        matches!(
            part.to_ascii_lowercase().as_str(),
            "__pycache__"
                | ".venv"
                | "venv"
                | ".tox"
                | ".nox"
                | ".conda"
                | "__pypackages__"
                | "site-packages"
                | "dist-packages"
                | "node_modules"
        )
    })
}

fn ordinary_python_file(m: Metadata) -> bool {
    m.is_file()
        && m.inode != 0
        && m.links == 1
        && m.mode & 0o7111 == 0
        && m.logical > 0
        && m.allocated > 0
        && m.modified > 0
        && !m.dataless()
}

fn bytecode_source(name: &str, m: Metadata) -> Option<CString> {
    // A header alone is insufficient. Contents remain strictly unexamined.
    if !ordinary_python_file(m) || m.logical < 64 {
        return None;
    }
    let (module, tag) = name.strip_suffix(".pyc")?.split_once(".cpython-")?;
    let version = tag
        .strip_suffix(".opt-1")
        .or_else(|| tag.strip_suffix(".opt-2"))
        .unwrap_or(tag);
    if !matches!(
        version,
        "38" | "39" | "310" | "311" | "312" | "313" | "314" | "315"
    ) || !module.starts_with(|c: char| c == '_' || c.is_ascii_alphabetic())
        || !module
            .bytes()
            .all(|b| b == b'_' || b.is_ascii_alphanumeric())
    {
        return None;
    }
    CString::new(format!("{module}.py")).ok()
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
