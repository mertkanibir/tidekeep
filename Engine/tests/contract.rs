mod shared;
use shared::{read, Fixture};
use std::{
    ffi::{c_void, CStr, CString},
    fs,
    os::unix::fs::{symlink, MetadataExt},
    ptr,
};
use tide_engine::{scan, tide_free, tide_review_gate_v1, tide_scan};

#[test]
fn rejects_unsupported_locations_even_if_they_do_not_exist() {
    for path in [
        "",
        "/",
        "/Users",
        "/Users/Someone",
        "..",
        "/Volumes/Other/Folder",
        "/System/Foo",
        "/private/../etc",
        "/Users/x/Library/Mobile Documents/iCloud",
        "/Users/x/Library/CloudStorage/file",
        "/Applications/Test.app/Contents",
        "/Users/x/Library/Developer/Xcode/Archives/Collection",
        "/Users/x/Library/Containers/app",
        "/user//folder",
    ] {
        let r = scan(path, |_, _| true);
        assert_eq!(r.status, "error", "{path}");
        assert!(!r.complete);
        assert!(r.root.is_empty() && r.items.is_empty());
    }
}

#[test]
fn no_symlink_even_in_an_ancestor_of_the_root() {
    let f = Fixture::new();
    let parent = f.dir("garden/child");
    f.file("garden/child/outside");
    symlink(parent.parent().unwrap(), f.path("shortcut")).unwrap();
    assert_eq!(read(&f.path("shortcut")).status, "error");
    assert_eq!(read(&f.path("shortcut/child")).status, "error");
    let root = f.dir("grant");
    symlink(parent, root.join("alias")).unwrap();
    symlink(&root, root.join("loop")).unwrap();
    symlink(f.path("garden/child/outside"), root.join("file")).unwrap();
    let r = read(&root);
    assert_eq!(r.status, "ok");
    assert_eq!((r.files, r.folders, r.bytes, r.skipped), (0, 0, 0, 3));
    assert!(r.large_files.is_empty());
}

#[test]
fn no_opaque_contents_or_unsafe_names() {
    let f = Fixture::new();
    for dir in [
        "Photos.photoslibrary",
        "Clients.app",
        ".git",
        "iCloud Drive",
        "Dropbox",
        "Agent.appex",
        "Container.xcarchive",
        "dir\u{202e}name",
        "Mail",
        "a\nb",
    ] {
        f.file(&format!("{dir}/private/input"));
    }
    f.file("🌱/λ.rs");
    let r = f.scan();
    assert_eq!(r.status, "ok");
    assert_eq!((r.files, r.skipped), (1, 10));
    assert_eq!(r.items[0].children[0].path, "🌱/λ.rs");
    assert!(r.items[0].children[0].children.is_empty());
    assert!(r.warnings.iter().all(|s| !s.contains("private")));
}

#[test]
fn accounts_for_links_by_identity_and_sparse_by_allocation() {
    let f = Fixture::new();
    let p = f.file("b");
    fs::hard_link(&p, f.path("a")).unwrap();
    let sparse = fs::File::create(f.path("x")).unwrap();
    sparse.set_len(1 << 24).unwrap();
    let r = f.scan();
    assert!(r.complete);
    assert_eq!((r.files, r.logical), (3, 2 * 8192 + (1 << 24)));
    assert_eq!(
        r.bytes,
        (p.metadata().unwrap().blocks() + sparse.metadata().unwrap().blocks()) * 512
    );
    assert_eq!(r.items.iter().find(|i| i.path == "b").unwrap().bytes, 0);
    assert_eq!(r.items.iter().map(|i| i.bytes).sum::<u64>(), r.bytes);
    assert_eq!(
        r.large_files
            .iter()
            .filter(|i| i.path == "a" || i.path == "b")
            .count(),
        1
    );
    assert_eq!(r.root_inode, f.0.metadata().unwrap().ino());
}

#[test]
fn cancellation_discards_partial_plans_and_releases_handles() {
    let f = Fixture::new();
    for i in 0..300 {
        f.file(&format!("example/node_modules/{i}"));
    }
    let mut observed = 0;
    let r = scan(f.0.to_str().unwrap(), |entries, _| {
        assert!(entries >= observed);
        observed = entries;
        entries < 128
    });
    assert_eq!(r.status, "cancelled");
    assert_eq!(observed, 128);
    assert!(r.candidates.is_empty() && !r.complete);
    assert_eq!(f.scan().files, 300);
}

#[test]
fn concurrent_root_replacement_is_visible_and_blocks_review() {
    let f = Fixture::new();
    let root = f.dir("grant");
    for i in 0..145 {
        f.file(&format!("grant/{i}"));
    }
    let mut changed = false;
    let r = scan(root.to_str().unwrap(), |entries, _| {
        if entries >= 128 && !changed {
            fs::rename(&root, f.path("prior")).unwrap();
            f.file("grant/substitute");
            changed = true;
        }
        true
    });
    assert!(changed && !r.complete);
    assert!(!r.items.iter().any(|item| item.path == "substitute"));
    assert!(r.candidates.iter().all(|c| !c.eligible));
}

#[test]
fn output_caps_do_not_lose_aggregates() {
    let f = Fixture::new();
    for i in 0..230 {
        f.file(&format!("{i:03}.txt"));
    }
    for i in 0..60 {
        f.file(&format!("wide/entry-{i:02}"));
    }
    let r = f.scan();
    assert_eq!((r.files, r.folders, r.logical), (290, 1, 290 * 8192));
    assert_eq!((r.items.len(), r.large_files.len()), (200, 100));
    assert_eq!(r.items[0].path, "wide");
    assert_eq!(r.items[0].children.len(), 40);
    assert_eq!(r.items[0].files, 60);
    assert_eq!(r.items[1].path, "000.txt");
    assert!(r.complete);
}

#[test]
fn callback_and_wire_model_are_stable() {
    extern "C" fn callback(entries: u64, _: u64, context: *mut c_void) -> bool {
        // SAFETY: this context is the u64 below and used synchronously.
        unsafe {
            *(context as *mut u64) = entries;
        }
        true
    }
    let f = Fixture::new();
    f.file("sample/node_modules/library");
    let path = CString::new(f.0.to_str().unwrap()).unwrap();
    let mut last = 0u64;
    // SAFETY: all pointers are live until the call returns. Each returned
    // allocation is read without mutation and released exactly once.
    unsafe {
        let p = tide_scan(
            path.as_ptr(),
            Some(callback),
            ptr::from_mut(&mut last).cast(),
        );
        assert!(!p.is_null());
        let r: serde_json::Value = serde_json::from_slice(CStr::from_ptr(p).to_bytes()).unwrap();
        tide_free(p);
        assert_eq!(last, 3);
        assert_eq!(r["status"], "ok");
        assert!(r["rootDevice"].is_u64() && r["rootInode"].is_u64());
        assert!(r["largeFiles"].is_array() && r["items"][0]["children"].is_array());
        assert_eq!(r["candidates"][0]["kind"], "node");
        let observed = f.path("sample/node_modules/library").metadata().unwrap();
        let large = &r["largeFiles"][0];
        assert_eq!(large["device"], observed.dev());
        assert_eq!(large["inode"], observed.ino());
        assert_eq!(large["changed"], observed.ctime());
        assert_eq!(large["changedNs"], observed.ctime_nsec());
        assert_eq!(large["modified"], observed.mtime());
        assert_eq!(large["modifiedNs"], observed.mtime_nsec());
        let directory = &r["items"][0];
        assert_eq!(
            directory["inode"],
            f.path("sample").metadata().unwrap().ino()
        );
        assert_eq!(
            directory["children"][0]["inode"],
            f.path("sample/node_modules").metadata().unwrap().ino()
        );
        let p = tide_scan(ptr::null(), None, ptr::null_mut());
        assert!(!p.is_null());
        let r: serde_json::Value = serde_json::from_slice(CStr::from_ptr(p).to_bytes()).unwrap();
        tide_free(p);
        tide_free(ptr::null_mut());
        assert_eq!(r["status"], "error");
    }
}
#[test]
fn exhaustive_gate_abi() {
    for mask in u16::MIN..=u16::MAX {
        let expected = if mask >= 4096 {
            13
        } else if mask == 4095 {
            0
        } else {
            (!mask).trailing_zeros() as u16 + 1
        };
        assert_eq!(tide_review_gate_v1(mask), expected);
    }
}

#[test]
fn xcode_archives_are_opaque_even_when_a_parent_is_chosen() {
    let f = Fixture::new();
    f.file("Xcode/Archives/2025-12-19/irreplaceable");
    f.file("Xcode/DerivedData/Example/Index.noindex/DataStore/unit");
    let r = f.scan();
    assert_eq!((r.files, r.skipped), (1, 1));
    assert_eq!(read(&f.path("Xcode")).files, 1);
    assert_eq!(read(&f.path("Xcode/Archives/2025-12-19")).status, "error");
}

#[test]
fn reports_only_intermediate_folder_identities_in_descent_order() {
    let f = Fixture::new();
    f.file("work/Orbit/node_modules/a.js");
    f.file(".build/info");
    let report = f.scan();
    let nested = report.candidates.iter().find(|c| c.kind == "node").unwrap();
    let expected = ["work", "work/Orbit"].map(|name| f.path(name).metadata().unwrap().ino());
    assert_eq!(nested.ancestor_inodes, expected);
    assert_eq!(
        serde_json::to_value(nested).unwrap()["ancestorInodes"],
        serde_json::json!(expected)
    );
    let top = report
        .candidates
        .iter()
        .find(|c| c.path == ".build")
        .unwrap();
    assert!(top.ancestor_inodes.is_empty());
    assert_eq!(
        serde_json::to_value(top).unwrap()["ancestorInodes"],
        serde_json::json!([])
    );
}
