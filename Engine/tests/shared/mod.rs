//! All test inputs, including symlinks and hard links, are contained in a
//! uniquely created temp tree. No scan of a caller's real projects is needed.
use std::{
    fs,
    os::unix::fs::DirBuilderExt,
    path::{Path, PathBuf},
    sync::atomic::{AtomicUsize, Ordering},
};
use tide_engine::ScanReport;

pub struct Fixture(pub PathBuf);
impl Fixture {
    pub fn new() -> Self {
        static ID: AtomicUsize = AtomicUsize::new(0);
        let root = std::env::temp_dir().canonicalize().unwrap().join(format!(
            "tidekeep-fixture-{}-{}",
            std::process::id(),
            ID.fetch_add(1, Ordering::Relaxed)
        ));
        // A stale directory causes a test failure. Never adopt or clean it.
        fs::DirBuilder::new().mode(0o700).create(&root).unwrap();
        Self(root)
    }
    pub fn path(&self, name: &str) -> PathBuf {
        self.0.join(name)
    }
    pub fn dir(&self, name: &str) -> PathBuf {
        let p = self.path(name);
        fs::DirBuilder::new()
            .recursive(true)
            .mode(0o700)
            .create(&p)
            .unwrap();
        p
    }
    pub fn file(&self, name: &str) -> PathBuf {
        let path = self.path(name);
        fs::DirBuilder::new()
            .recursive(true)
            .mode(0o700)
            .create(path.parent().unwrap())
            .unwrap();
        fs::write(&path, [1u8; 8192]).unwrap();
        path
    }
    pub fn scan(&self) -> ScanReport {
        read(&self.0)
    }
}
pub fn read(path: &Path) -> ScanReport {
    tide_engine::scan(path.to_str().unwrap(), |_, _| true)
}
impl Drop for Fixture {
    fn drop(&mut self) {
        fs::remove_dir_all(&self.0).unwrap();
    }
}
