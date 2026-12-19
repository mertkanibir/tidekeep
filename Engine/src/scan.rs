//! A bounded, cancellable, deterministic metadata walk. We sort names per
//! directory so hard-link charging and the review digest are reproducible.
use crate::{
    dir::{user, Dir, Metadata},
    rules::{self, Audit, Lineage},
    Item, ScanReport,
};
use std::{
    cmp::Reverse,
    collections::HashMap,
    ffi::CString,
    time::{SystemTime, UNIX_EPOCH},
};

fn observation(m: Metadata) -> crate::FileStamp {
    crate::FileStamp {
        device: m.device,
        inode: m.inode,
        modified: m.modified,
        modified_ns: m.modified_ns,
        changed: m.changed,
        changed_ns: m.changed_ns,
    }
}

const MAX_DEPTH: usize = 80;
const NAME_LIMIT: usize = 24 * 1024 * 1024;
const NAME_OVERHEAD: usize = 64;
const LINK_LIMIT: usize = 250_000;
const TOP: usize = 200;
const CHILDREN: usize = 40;
const LARGE: usize = 100;
const CACHE_LIMIT: usize = 4096;
const MAX_WARNINGS: usize = 20;

type Progress<'a> = dyn FnMut(u64, u64) -> bool + 'a;
type Result<T> = std::result::Result<T, Stop>;
enum Stop {
    Cancelled,
    Size,
}

pub fn scan(root: &str, progress: impl FnMut(u64, u64) -> bool) -> ScanReport {
    scan_matching(root, None, progress)
}

pub(crate) fn scan_matching(
    root: &str,
    expected: Option<(u64, u64)>,
    mut progress: impl FnMut(u64, u64) -> bool,
) -> ScanReport {
    if !progress(0, 0) {
        return ScanReport::cancelled();
    }
    let root = root.trim_end_matches('/');
    if !rules::allowed_root(root) {
        return ScanReport::error(
            "Choose a local project folder or DerivedData, outside protected and cloud locations.",
        );
    }
    #[cfg(target_os = "macos")]
    let Ok(_guard) = crate::darwin::metadata_only() else {
        return ScanReport::error("This Mac could not protect cloud placeholders during a scan.");
    };
    let Ok(dir) = Dir::root(root) else {
        return ScanReport::error("Choose a readable local folder that is not a symbolic link.");
    };
    let Ok(meta) = dir.meta() else {
        return ScanReport::error("Could not inspect this folder.");
    };
    if !meta.is_dir() || meta.dataless() || meta.inode == 0 {
        return ScanReport::error("Choose a local folder that is present on this Mac.");
    }
    if expected.is_some_and(|pair| pair != (meta.device, meta.inode)) {
        return ScanReport::error("This folder changed. Rescan the parent before exploring.");
    }
    let uid = user();
    let mut scanner = Scan::new(root, meta, uid, &mut progress, Mode::Inventory);
    let lineage = Lineage::root(&dir, meta, uid);
    match scanner.walk(&dir, "", meta, &lineage, None, 0) {
        Err(Stop::Cancelled) => return ScanReport::cancelled(),
        Err(Stop::Size) => {
            return ScanReport::error("A storage total was too large to display safely.")
        }
        Ok(tree) => scanner.report.items = tree.children,
    }
    if Dir::root(root).and_then(|d| d.meta()).ok() != Some(meta) {
        scanner.skip("The selected folder changed during the scan", true);
    }
    if !(scanner.progress)(scanner.visited, scanner.report.bytes) {
        return ScanReport::cancelled();
    }
    let mut report = scanner.report;
    if !report.complete {
        report.message =
            "Incomplete scan. Choose a smaller or more stable folder to enable review.".into();
        for c in &mut report.candidates {
            c.eligible = false;
            if c.kind == "pythonBytecode" {
                c.kind = "python".into();
            }
            c.fingerprint.clear();
            c.reason = "This scan was incomplete.".into();
        }
    }
    report
        .candidates
        .sort_unstable_by(|a, b| (Reverse(a.bytes), &a.path).cmp(&(Reverse(b.bytes), &b.path)));
    report
}

#[derive(Clone, Copy, Eq, PartialEq)]
enum Mode {
    Inventory,
    Recheck,
}

struct Scan<'a> {
    progress: &'a mut Progress<'a>,
    uid: u32,
    mode: Mode,
    visited: u64,
    budget: usize,
    now: i64,
    links: HashMap<u64, Links>,
    report: ScanReport,
}

struct Links {
    count: u64,
    debug: u64,
    expected: u64,
    object: Option<String>,
}

fn add(total: &mut u64, n: u64) -> Result<()> {
    *total = total.checked_add(n).ok_or(Stop::Size)?;
    Ok(())
}

fn insert(items: &mut Vec<Item>, item: Item, limit: usize) {
    let key = (Reverse(item.bytes), &item.path);
    let i = items.partition_point(|a| (Reverse(a.bytes), &a.path) < key);
    if i < limit {
        if items.len() == limit {
            items.pop();
        }
        items.insert(i, item);
    }
}

impl<'a> Scan<'a> {
    fn new(
        root: &str,
        meta: Metadata,
        uid: u32,
        progress: &'a mut Progress<'a>,
        mode: Mode,
    ) -> Self {
        Self {
            progress,
            mode,
            uid,
            visited: 0,
            budget: NAME_LIMIT,
            now: SystemTime::now()
                .duration_since(UNIX_EPOCH)
                .map(|t| t.as_secs() as i64)
                .unwrap_or_default(),
            links: HashMap::new(),
            report: ScanReport {
                root: root.into(),
                root_device: meta.device,
                root_inode: meta.inode,
                status: "ok".into(),
                complete: true,
                ..ScanReport::default()
            },
        }
    }

    fn skip(&mut self, what: &str, failed: bool) {
        if failed {
            self.report.complete = false;
        }
        self.report.skipped += 1;
        if self.report.warnings.len() < MAX_WARNINGS
            && !self.report.warnings.iter().any(|s| s == what)
        {
            self.report.warnings.push(what.into());
        }
    }

    fn tick(&mut self) -> Result<()> {
        if !(self.progress)(self.visited, self.report.bytes) {
            return Err(Stop::Cancelled);
        }
        Ok(())
    }

    fn names(&mut self, dir: &Dir) -> Result<Vec<CString>> {
        let mut names = Vec::new();
        let Ok(iter) = dir.entries() else {
            self.skip("A directory could not be opened", true);
            return Ok(names);
        };
        for entry in iter {
            let Ok(name) = entry else {
                self.skip("A directory could not be read completely", true);
                break;
            };
            if names.len() % 512 == 0 {
                self.tick()?;
            }
            // Account for Vec slots, per-allocation overhead and the NUL.
            let charge = name.as_bytes().len() + NAME_OVERHEAD;
            if charge > self.budget {
                self.skip("A folder exceeded the scan memory budget", true);
                break;
            }
            self.budget -= charge;
            names.push(name);
        }
        names.sort_unstable();
        Ok(names)
    }

    /// A shared object in a Cargo cache is explainable only if every other
    /// name is a matching generated object in this same debug output. The
    /// sorted walk observes 'build' before 'incremental'. Other links block.
    fn file_size(
        &mut self,
        path: &str,
        m: Metadata,
        parents: &Lineage,
        readable: bool,
    ) -> (u64, bool) {
        if m.links == 1 {
            return (m.allocated, true);
        }
        // This narrow final check compares a previously approved digest.
        // A full scan is still required to inspect external object names.
        // Only Cargo object files could have passed that prior link test.
        if self.mode == Mode::Recheck {
            return (0, m.links > 1 && path.ends_with(".o"));
        }
        if self.links.len() >= LINK_LIMIT && !self.links.contains_key(&m.inode) {
            self.skip("Too many linked files to account for", true);
            return (0, false);
        }
        let generated = if parents.trusted && readable && parents.debug != 0 {
            generated_object(path)
        } else {
            None
        };
        let slot = self.links.entry(m.inode).or_insert_with(|| Links {
            count: 0,
            debug: parents.debug,
            expected: m.links,
            object: generated.map(str::to_owned),
        });
        slot.count += 1;
        let matches =
            slot.debug == parents.debug && slot.expected == m.links && slot.object.is_some();
        let ok = matches
            && slot.count == m.links
            && path.rsplit('/').next().and_then(|n| n.strip_suffix(".o")) == slot.object.as_deref();
        if !matches || generated != slot.object.as_deref() {
            slot.object = None;
        }
        (if slot.count == 1 { m.allocated } else { 0 }, ok)
    }

    fn walk(
        &mut self,
        dir: &Dir,
        path: &str,
        meta: Metadata,
        parents: &Lineage,
        mut audit: Option<&mut Audit>,
        depth: usize,
    ) -> Result<Item> {
        let mut item = Item {
            path: path.into(),
            directory: true,
            stamp: (depth <= 2).then(|| observation(meta)),
            ..Item::default()
        };
        // Keep the full sorted list for exact adjacent-source name checks.
        let available = self.budget;
        let names = self.names(dir)?;
        if let Some(check) = audit.as_deref_mut() {
            check.inspect_directory(path, &names);
        }
        let environment = names.iter().any(|n| environment_marker(n.as_bytes()));
        for raw in &names {
            self.visited += 1;
            if self.visited.is_multiple_of(128) {
                self.tick()?;
            }
            let Ok(name) = raw.to_str() else {
                self.skip("A name could not be represented safely", false);
                continue;
            };
            if !rules::valid(name) || rules::protected_child(&self.report.root, path, name) {
                self.skip(
                    "Protected locations, packages or unusual names skipped",
                    false,
                );
                continue;
            }
            if self.report.root.len() + path.len() + name.len() + 2 >= 1024 {
                self.skip("Some paths exceeded the safe length limit", true);
                continue;
            }
            let Ok(m) = dir.entry(raw) else {
                self.skip("A file disappeared or was unreadable", true);
                continue;
            };
            if m.device != self.report.root_device || m.dataless() || !(m.is_dir() || m.is_file()) {
                self.skip(
                    "Links, other volumes, placeholders or special files skipped",
                    false,
                );
                continue;
            }
            let child_path = if path.is_empty() {
                name.into()
            } else {
                format!("{path}/{name}")
            };
            let child = if m.is_dir() {
                if depth >= MAX_DEPTH {
                    self.skip("Some paths exceeded the scan depth limit", true);
                    continue;
                }
                let Ok(child_dir) = dir.child(raw, m) else {
                    self.skip("A folder was unreadable or changed during the scan", true);
                    continue;
                };
                self.report.folders += 1;
                let mut lineage = parents.child(dir, &child_dir, &child_path, m, self.uid);
                lineage.python &= !environment;
                if let Some(check) = audit.as_deref_mut() {
                    check.observe(&child_path, m, lineage.trusted, true);
                }
                let mut own = if audit.is_none() {
                    Audit::discover(&self.report.root, &child_path, m, &lineage, dir, &child_dir)
                } else {
                    None
                };
                let before = self.report.skipped;
                let child = self.walk(
                    &child_dir,
                    &child_path,
                    m,
                    &lineage,
                    own.as_mut().or(audit.as_deref_mut()),
                    depth + 1,
                )?;
                if let Some(mut check) = own {
                    if self.report.candidates.len() >= CACHE_LIMIT {
                        self.skip("Too many caches to review in a single scan", true);
                    } else {
                        check.bind_sources(dir, &names, self.uid);
                        self.report.candidates.push(check.finish(
                            &child,
                            before != self.report.skipped,
                            self.now,
                        ));
                    }
                }
                child
            } else {
                self.report.files += 1;
                let needs_access = audit.as_ref().is_some_and(|a| a.needs_access())
                    || (m.links > 1 && parents.debug != 0);
                let readable = needs_access && dir.readable_file(raw, m, self.uid);
                let (bytes, links_ok) = self.file_size(&child_path, m, parents, readable);
                if let Some(check) = audit.as_deref_mut() {
                    check.observe(&child_path, m, readable, links_ok);
                }
                add(&mut self.report.bytes, bytes)?;
                add(&mut self.report.logical, m.logical)?;
                if self.mode == Mode::Inventory
                    && bytes > 0
                    && (self.report.large_files.len() < LARGE
                        || self
                            .report
                            .large_files
                            .last()
                            .is_some_and(|l| bytes >= l.bytes))
                {
                    let file = Item {
                        path: child_path.clone(),
                        stamp: Some(observation(m)),
                        bytes,
                        logical: m.logical,
                        files: 1,
                        ..Item::default()
                    };
                    insert(&mut self.report.large_files, file, LARGE);
                }
                Item {
                    path: child_path,
                    bytes,
                    logical: m.logical,
                    files: 1,
                    ..Item::default()
                }
            };
            add(&mut item.bytes, child.bytes)?;
            add(&mut item.logical, child.logical)?;
            item.files += child.files;
            if depth < 2 {
                insert(
                    &mut item.children,
                    child,
                    if depth == 0 { TOP } else { CHILDREN },
                );
            }
        }
        self.budget = available;
        if dir.meta().ok() != Some(meta) {
            self.skip("A directory changed during the scan", true);
        }
        Ok(item)
    }
}

fn generated_object(path: &str) -> Option<&str> {
    let mut parts = path.rsplit('/');
    let file = parts.next()?.strip_suffix(".rcgu.o")?;
    if parts.next()? != "out" {
        return None;
    }
    let hash = parts.next()?;
    let krate = parts.next()?;
    if hash.len() != 16
        || !hash.bytes().all(|b| b.is_ascii_hexdigit())
        || !krate
            .bytes()
            .all(|b| b.is_ascii_alphanumeric() || b == b'_')
        || parts.next()? != "build"
        || parts.next()? != "debug"
        || parts.next()? != "target"
    {
        return None;
    }
    let mut segments = file.split('.');
    if segments.next()? != krate {
        return None;
    }
    let object = segments.next()?;
    let suffix = segments.next()?;
    if object.len() != 25
        || suffix.len() != 7
        || !suffix.bytes().all(|c| c.is_ascii_alphanumeric())
        || segments.next().is_some()
    {
        return None;
    }
    Some(object)
}

struct Target {
    parent: Dir,
    dir: Dir,
    root_meta: Metadata,
    meta: Metadata,
    lineage: Lineage,
    audit: Audit,
}

impl Target {
    /// Repeat the same descent, permission and marker checks as a full walk.
    /// Authority starts at the selected root and never at a client path.
    fn open(root: &str, path: &str, uid: u32) -> Option<Self> {
        let mut dir = Dir::root(root).ok()?;
        let root_meta = dir.meta().ok()?;
        if root_meta.dataless() || !root_meta.owned(uid) || root_meta.inode == 0 {
            return None;
        }
        let mut lineage = Lineage::root(&dir, root_meta, uid);
        if !lineage.trusted {
            return None;
        }
        let mut current = String::new();
        let python = python_path(path);
        let mut marker_budget = NAME_LIMIT;
        for name in path.split('/') {
            if !rules::valid(name) || rules::protected_child(root, &current, name) {
                return None;
            }
            if !current.is_empty() {
                current.push('/');
            }
            current.push_str(name);
            let component = CString::new(name).ok()?;
            let meta = dir.entry(&component).ok()?;
            if !meta.is_dir()
                || meta.device != root_meta.device
                || meta.dataless()
                || !meta.owned(uid)
                || meta.inode == 0
            {
                return None;
            }
            let child = dir.child(&component, meta).ok()?;
            lineage = lineage.child(&dir, &child, &current, meta, uid);
            if python {
                outside_environment(&dir, &mut marker_budget)?;
            }
            if !lineage.trusted {
                return None;
            }
            if let Some(audit) = Audit::discover(root, &current, meta, &lineage, &dir, &child) {
                let kind = if python { "pythonBytecode" } else { "cargo" };
                if current != path || audit.candidate.kind != kind || !audit.needs_access() {
                    return None;
                }
                #[cfg(target_os = "macos")]
                if python && !child.cache_fork_clear() {
                    return None;
                }
                return Some(Self {
                    parent: dir,
                    dir: child,
                    root_meta,
                    meta,
                    lineage,
                    audit,
                });
            }
            dir = child;
        }
        None
    }
}

fn python_path(path: &str) -> bool {
    path == "__pycache__" || path.ends_with("/__pycache__")
}

fn environment_marker(name: &[u8]) -> bool {
    name.eq_ignore_ascii_case(b"pyvenv.cfg")
}

/// Match the inventory's case-insensitive exclusion. A definite miss is
/// enough on typical Mac volumes. Otherwise inspect only immediate names
/// along the descent, with one shared bound and no recursive traversal.
fn outside_environment(dir: &Dir, remaining: &mut usize) -> Option<()> {
    if !dir
        .entry(c"pyvenv.cfg")
        .is_err_and(|e| e.kind() == std::io::ErrorKind::NotFound)
    {
        return None;
    }
    #[cfg(target_os = "macos")]
    if dir.case_insensitive() {
        return Some(());
    }
    let meta = dir.meta().ok()?;
    // A separate open avoids advancing the source directory's read cursor.
    let stream = dir.child(c".", meta).ok()?;
    for entry in stream.entries().ok()? {
        let name = entry.ok()?;
        *remaining = remaining.checked_sub(name.as_bytes().len() + NAME_OVERHEAD)?;
        if environment_marker(name.as_bytes()) {
            return None;
        }
    }
    (dir.meta().ok()? == meta).then_some(())
}

/// A last recheck after full review, before the URL-based system operation.
/// An equal digest does not prove that no later change can occur.
pub fn validate(root: &str, path: &str, expected: &str) -> bool {
    if !rules::allowed_root(root)
        || path.len() >= 1024
        || root.len() + 1 + path.len() >= 1024
        || path.split('/').count() > MAX_DEPTH
        || expected.len() != 64
        || !expected.bytes().all(|c| c.is_ascii_hexdigit())
        || !(path == "target/debug/incremental"
            || path.ends_with("/target/debug/incremental")
            || python_path(path))
    {
        return false;
    }
    #[cfg(target_os = "macos")]
    let Ok(_guard) = crate::darwin::metadata_only() else {
        return false;
    };
    let uid = user();
    let Some(mut target) = Target::open(root, path, uid) else {
        return false;
    };
    let origin = target.audit.origin();
    let mut progress = |_, _| true;
    let mut scanner = Scan::new(root, target.root_meta, uid, &mut progress, Mode::Recheck);
    let Ok(item) = scanner.walk(
        &target.dir,
        path,
        target.meta,
        &target.lineage,
        Some(&mut target.audit),
        path.split('/').count(),
    ) else {
        return false;
    };
    // Reconstruct the source evidence using the same bounded exact-name
    // lookup as inventory. Only a match permits reading approved bytecode.
    let python = if python_path(path) {
        let Ok(parent_meta) = target.parent.meta() else {
            return false;
        };
        let Ok(names) = scanner.names(&target.parent) else {
            return false;
        };
        let Some(pairs) = target.audit.bind_sources(&target.parent, &names, uid) else {
            return false;
        };
        Some((parent_meta, pairs))
    } else {
        None
    };
    if !scanner.report.complete || scanner.report.skipped != 0 {
        return false;
    }
    let candidate = target.audit.finish(&item, false, scanner.now);
    if !candidate.eligible || candidate.fingerprint != expected {
        return false;
    }
    if let Some((_, pairs)) = &python {
        if !pairs.iter().all(|pair| pair.valid(&target.dir, root, path)) {
            return false;
        }
    }
    let Some(last) = Target::open(root, path, uid) else {
        return false;
    };
    last.audit.origin() == origin
        && python.is_none_or(|(parent_meta, pairs)| {
            pairs
                .iter()
                .all(|pair| pair.unchanged(&last.parent, &last.dir, uid))
                && last.parent.meta().ok() == Some(parent_meta)
                && last.dir.meta().ok() == Some(target.meta)
        })
}
