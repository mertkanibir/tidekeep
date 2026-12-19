use serde::Serialize;

/// Version 1 wire model. Report paths are relative to a single, absolute root.
#[derive(Default, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct ScanReport {
    pub status: String,
    pub message: String,
    pub root: String,
    pub root_device: u64,
    pub root_inode: u64,
    pub files: u64,
    pub folders: u64,
    pub bytes: u64,
    pub logical: u64,
    pub skipped: u64,
    pub complete: bool,
    pub warnings: Vec<String>,
    pub items: Vec<Item>,
    pub large_files: Vec<Item>,
    pub candidates: Vec<Candidate>,
}

impl ScanReport {
    pub(crate) fn error(message: &str) -> Self {
        Self {
            status: "error".into(),
            message: message.into(),
            ..Self::default()
        }
    }

    pub(crate) fn cancelled() -> Self {
        Self {
            status: "cancelled".into(),
            message: "Scan cancelled.".into(),
            ..Self::default()
        }
    }
}

#[derive(Default, Serialize)]
pub struct Item {
    pub path: String,
    pub bytes: u64,
    pub logical: u64,
    pub files: u64,
    pub directory: bool,
    pub children: Vec<Item>,
    /// Identities for folder navigation and opt-in large-file comparisons.
    #[serde(flatten)]
    pub stamp: Option<FileStamp>,
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
pub struct FileStamp {
    pub device: u64,
    pub inode: u64,
    pub modified: i64,
    pub modified_ns: i64,
    pub changed: i64,
    pub changed_ns: i64,
}

#[derive(Serialize)]
pub struct Candidate {
    /// Relative directories from the root's child to the immediate parent.
    /// Neither the selected root nor the candidate is included.
    #[serde(rename = "ancestorInodes")]
    pub ancestor_inodes: Vec<u64>,
    pub path: String,
    pub project: String,
    pub kind: String,
    pub bytes: u64,
    pub logical: u64,
    pub files: u64,
    pub modified: i64,
    pub eligible: bool,
    pub reason: String,
    pub fingerprint: String,
    pub device: u64,
    pub inode: u64,
}
