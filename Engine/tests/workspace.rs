mod shared;
use shared::{read, Fixture};
use std::{
    fs::{self, File, Permissions},
    os::unix::fs::{symlink, PermissionsExt},
    path::{Path, PathBuf},
    time::{Duration, SystemTime},
};
use tide_engine::Candidate;

const SESSION: &str = "atlas-0m4f3au0jb5q0/s-hp8gk85818-1mq95by-beibwkvjz5045l3w4elkduv5i";
const OBJECT: &str = "bpwf2qnfz1bm2nbsgd5n2no05";
const CACHE: &str = "target/debug/incremental";

fn quiet(p: &Path) {
    if p.is_dir() {
        for entry in fs::read_dir(p).unwrap() {
            let entry = entry.unwrap();
            if !entry.file_type().unwrap().is_symlink() {
                quiet(&entry.path());
            }
        }
    }
    let old = SystemTime::UNIX_EPOCH + Duration::from_secs(1_600_000_000);
    File::open(p).unwrap().set_modified(old).unwrap();
}

fn workspace(f: &Fixture, where_: &str) -> PathBuf {
    for marker in [
        "Cargo.toml",
        "target/CACHEDIR.TAG",
        "target/.rustc_info.json",
    ] {
        f.file(&format!("{where_}/{marker}"));
    }
    let cache = format!("{where_}/{CACHE}");
    for artifact in ["dep-graph.bin", "query-cache.bin", "work-products.bin"] {
        f.file(&format!("{cache}/{SESSION}/{artifact}"));
    }
    f.file(&format!("{cache}/{SESSION}/{OBJECT}.o"));
    File::create(f.path(&format!(
        "{cache}/atlas-0m4f3au0jb5q0/s-hp8gk85818-1mq95by.lock"
    )))
    .unwrap();
    let root = f.path(&cache);
    quiet(&root);
    root
}

fn one(f: &Fixture) -> Candidate {
    let mut r = f.scan();
    assert_eq!(r.status, "ok");
    assert!(r.complete, "{:?}", r.warnings);
    assert_eq!(r.candidates.len(), 1);
    r.candidates.pop().unwrap()
}

#[test]
fn distinguishes_two_checkouts_and_keeps_fingerprint_through_a_sibling_move() {
    let f = Fixture::new();
    let a = workspace(&f, "archive/Atlas");
    workspace(&f, "work/Atlas");
    let r = f.scan();
    assert!(r.complete);
    assert_eq!(r.candidates.len(), 2);
    let [first, second] = r.candidates.as_slice() else {
        unreachable!()
    };
    assert_eq!(first.project, "Atlas");
    assert_eq!(first.project, second.project);
    assert!(first.eligible && second.eligible);
    assert_ne!(first.path, second.path);
    assert_ne!(first.inode, second.inode);
    assert_ne!(first.fingerprint, second.fingerprint);
    assert_eq!(second.files, 5);
    let keeper = r
        .candidates
        .iter()
        .find(|c| c.path.starts_with("work/"))
        .unwrap();
    fs::rename(a, f.path("parked")).unwrap();
    assert_eq!(one(&f).fingerprint, keeper.fingerprint);
    let project = read(&f.path("work/Atlas"));
    assert!(project.candidates[0].eligible);
    assert_eq!(project.candidates[0].path, CACHE);
    assert_eq!(project.candidates[0].project, "Atlas");
}

#[test]
fn hash_tracks_in_place_edits_and_replacements_even_at_same_length() {
    let f = Fixture::new();
    let c = workspace(&f, "Atlas");
    let before = one(&f);
    assert!(before.eligible, "{}", before.reason);
    assert_eq!(one(&f).fingerprint, before.fingerprint);
    let p = c.join(SESSION).join("dep-graph.bin");
    fs::write(&p, [2u8; 8192]).unwrap();
    let active = one(&f);
    assert_ne!(active.fingerprint, before.fingerprint);
    assert!(!active.eligible);
    assert_eq!(active.logical, before.logical);
    fs::rename(&p, f.path("prior")).unwrap();
    fs::write(&p, [1u8; 8192]).unwrap();
    quiet(&c);
    let replacement = one(&f);
    assert_ne!(replacement.fingerprint, before.fingerprint);
    assert_eq!(replacement.modified, before.modified);
    assert_eq!(replacement.logical, before.logical);
    assert_eq!(replacement.inode, before.inode);
}

#[test]
fn incomplete_markers_and_skipped_content_are_ineligible() {
    let f = Fixture::new();
    let c = workspace(&f, "A");
    assert!(one(&f).eligible);
    let marker = f.path("A/Cargo.toml");
    fs::remove_file(&marker).unwrap();
    assert!(!one(&f).eligible);
    symlink(f.path("A/target/CACHEDIR.TAG"), &marker).unwrap();
    assert!(!one(&f).eligible);
    fs::remove_file(marker).unwrap();
    f.file("A/Cargo.toml");
    assert!(one(&f).eligible);
    let extra = c.join("sources.swift");
    fs::write(&extra, b"precious").unwrap();
    quiet(&c);
    assert!(!one(&f).eligible);
    fs::remove_file(extra).unwrap();
    symlink(f.path("A"), c.join("alias")).unwrap();
    quiet(&c);
    assert!(!one(&f).eligible);
    fs::remove_file(c.join("alias")).unwrap();
    fs::create_dir(c.join("Library.app")).unwrap();
    quiet(&c);
    assert!(!one(&f).eligible);
}

#[test]
fn shared_objects_require_every_other_name_to_be_explained() {
    let f = Fixture::new();
    let c = workspace(&f, "Atlas");
    let original = one(&f);
    let object = c.join(SESSION).join(format!("{OBJECT}.o"));
    let generated = f
        .dir("Atlas/target/debug/build/atlas/94f43d9dabe6cd01/out")
        .join(format!("atlas.{OBJECT}.164znee.rcgu.o"));
    fs::hard_link(&object, &generated).unwrap();
    let shared = one(&f);
    assert!(shared.eligible, "{}", shared.reason);
    assert!(shared.bytes < original.bytes);
    assert!(tide_engine::validate(
        f.0.to_str().unwrap(),
        &shared.path,
        &shared.fingerprint
    ));
    assert_eq!(shared.logical, original.logical);
    assert_ne!(shared.fingerprint, original.fingerprint);
    fs::hard_link(&object, f.path("unexplained")).unwrap();
    let blocked = one(&f);
    assert!(!blocked.eligible);
    assert!(!tide_engine::validate(
        f.0.to_str().unwrap(),
        &blocked.path,
        &blocked.fingerprint
    ));
    assert!(!tide_engine::validate(
        f.0.to_str().unwrap(),
        &shared.path,
        &shared.fingerprint
    ));
    let sub = read(&f.path("Atlas"));
    assert!(!sub.candidates[0].eligible);
    fs::remove_file(f.path("unexplained")).unwrap();
    fs::rename(generated, f.path("Atlas/target/debug/build/non-generated")).unwrap();
    assert!(!one(&f).eligible);
}

#[test]
fn read_only_rules_do_not_generate_nested_or_actionable_candidates() {
    let f = Fixture::new();
    for path in [
        "App-abcdefghijklmnopqrstuvwxyz/Index.noindex/DataStore/v1/units/x",
        "foo/.build/debug/object",
        "www/node_modules/pkg/node_modules/dep/file",
        "proj/.venv/bin/python/__pycache__/x",
        "Android/.gradle/key",
        "site/.next/build",
    ] {
        f.file(path);
    }
    quiet(&f.0);
    let r = f.scan();
    assert_eq!(r.candidates.len(), 6);
    assert!(r.candidates.iter().all(|c| !c.eligible));
    assert_eq!(
        r.candidates
            .iter()
            .find(|c| c.kind == "xcode")
            .unwrap()
            .project,
        "App"
    );
}

#[test]
fn permissions_and_timestamps_are_required() {
    let f = Fixture::new();
    let c = workspace(&f, "Code");
    assert!(one(&f).eligible);
    for changed in [
        f.path("Code"),
        f.path("Code/target"),
        c.clone(),
        c.join(SESSION).join("dep-graph.bin"),
    ] {
        let old = changed.metadata().unwrap().permissions();
        fs::set_permissions(&changed, Permissions::from_mode(0o777)).unwrap();
        assert!(!one(&f).eligible);
        fs::set_permissions(changed, old).unwrap();
    }
    assert!(one(&f).eligible);
    File::open(c)
        .unwrap()
        .set_modified(SystemTime::now() + Duration::from_secs(86400))
        .unwrap();
    assert!(!one(&f).eligible);
}

#[test]
fn one_valid_session_does_not_mask_an_incomplete_sibling() {
    let f = Fixture::new();
    let c = workspace(&f, "Atlas");
    let extra = c.join(SESSION.replace("s-hp8gk85818", "s-hp8gk85819"));
    fs::create_dir(&extra).unwrap();
    fs::write(extra.join("dep-graph.bin"), b"partial").unwrap();
    quiet(&c);
    assert!(!one(&f).eligible);
    for name in ["query-cache.bin", "work-products.bin"] {
        fs::write(extra.join(name), b"marker").unwrap();
    }
    quiet(&c);
    assert!(one(&f).eligible);
    fs::set_permissions(extra.join("dep-graph.bin"), Permissions::from_mode(0o700)).unwrap();
    assert!(!one(&f).eligible);
}

#[test]
fn last_recheck_follows_fresh_metadata_through_the_c_abi() {
    use std::ffi::CString;
    use tide_engine::{tide_validate, validate};
    let f = Fixture::new();
    let cache = workspace(&f, "Atlas");
    let a = one(&f);
    let root = f.0.to_str().unwrap();
    let ok = || validate(root, &a.path, &a.fingerprint);
    assert!(ok());
    let args = [root, &a.path, &a.fingerprint].map(|s| CString::new(s).unwrap());
    let ffi = || {
        // SAFETY: the CString values outlive all calls.
        unsafe { tide_validate(args[0].as_ptr(), args[1].as_ptr(), args[2].as_ptr()) }
    };
    assert!(ffi());
    for wrong in [
        "",
        "../Atlas/target/debug/incremental",
        "/Atlas/target/debug/incremental",
        "Atlas/target/./debug/incremental",
        "Atlas/target/debug",
        "Atlas/target/debug//incremental",
    ] {
        assert!(!validate(root, wrong, &a.fingerprint));
    }
    assert!(!validate(root, &a.path, &"0".repeat(64)));
    assert!(!validate(root, &a.path, ""));
    f.file("separate/untouched");
    assert!(ok());
    let file = cache.join(SESSION).join("dep-graph.bin");
    fs::write(file, [0u8; 8192]).unwrap();
    assert!(!ffi());
}

#[test]
fn last_recheck_blocks_ancestor_permissions_marker_replacement_and_symlink_swaps() {
    let f = Fixture::new();
    workspace(&f, "Orbit");
    let root = f.0.to_str().unwrap();
    let original = one(&f);
    let ok = || tide_engine::validate(root, &original.path, &original.fingerprint);
    assert!(ok());
    fs::set_permissions(f.path("Orbit"), Permissions::from_mode(0o777)).unwrap();
    assert!(!ok());
    fs::set_permissions(f.path("Orbit"), Permissions::from_mode(0o700)).unwrap();
    fs::rename(f.path("Orbit/Cargo.toml"), f.path("saved")).unwrap();
    f.file("Orbit/Cargo.toml");
    assert!(!ok());
    let valid = one(&f);
    let recheck = || tide_engine::validate(root, &valid.path, &valid.fingerprint);
    assert!(recheck());
    fs::rename(f.path("Orbit/target"), f.path("holding")).unwrap();
    symlink(f.path("holding"), f.path("Orbit/target")).unwrap();
    assert!(!recheck());
}

#[test]
fn report_only_build_products_use_project_markers_and_never_overlap() {
    let f = Fixture::new();
    workspace(&f, "Space");
    for path in [
        "Space/target/debug/deps/libx.rlib",
        "Space/target/release/deps/libx.rlib",
        "Space/target/release/node_modules/x",
        "DerivedData/Star-chart-abcdefghijklmnopqrstuvwxyz/info.plist",
        "DerivedData/Star-chart-abcdefghijklmnopqrstuvwxyz/Build/Intermediates.noindex/x",
        "DerivedData/ModuleCache.noindex/abc/Core.pcm",
        "Script/Package.swift",
        "Script/.build/checkouts/Node/node_modules/x",
        "Android/build.gradle.kts",
        "Android/build/outputs/app.apk",
        "Java/pom.xml",
        "Java/target/classes/App.class",
        "Java/target/inner/.gradle/local",
    ] {
        f.file(path);
    }
    let r = f.scan();
    assert!(r.complete);
    let mut observed: Vec<_> = r
        .candidates
        .iter()
        .map(|c| (c.kind.as_str(), c.project.as_str()))
        .collect();
    observed.sort_unstable();
    assert_eq!(
        observed,
        [
            ("cargo", "Space"),
            ("cargoDeps", "Space"),
            ("cargoRelease", "Space"),
            ("gradle", "Android"),
            ("maven", "Java"),
            ("swift", "Script"),
            ("xcodeBuild", "Star-chart"),
            ("xcodeModules", "Xcode")
        ]
    );
    assert_eq!(r.candidates.iter().filter(|c| c.eligible).count(), 1);
    for c in &r.candidates {
        let prefix = format!("{}/", c.path);
        assert!(r
            .candidates
            .iter()
            .all(|other| !other.path.starts_with(&prefix)));
        if c.kind != "cargo" {
            assert!(!tide_engine::validate(
                f.0.to_str().unwrap(),
                &c.path,
                &c.fingerprint
            ));
        }
    }
}

#[test]
fn generic_names_and_symlinked_markers_are_not_build_evidence() {
    let f = Fixture::new();
    for p in [
        "Unknown/Build/Products/x",
        "Unknown/build/outputs/x",
        "Unknown/target/classes/Output.java",
        "Unknown/target/release/deps/user-input",
        "Unknown/target/debug/deps/notes",
        "Unrelated/ModuleCache.noindex/x",
    ] {
        f.file(p);
    }
    let manifest = f.file("test-manifest");
    for marker in [
        "Unknown/pom.xml",
        "Unknown/build.gradle",
        "Unknown/Cargo.toml",
    ] {
        symlink(&manifest, f.path(marker)).unwrap();
    }
    assert!(f.scan().candidates.is_empty());
}

#[test]
fn incomplete_inventory_withholds_usable_fingerprints() {
    let f = Fixture::new();
    workspace(&f, "Atlas");
    let c = one(&f);
    assert!(c.eligible);
    f.file(&format!("Z/{}leaf", "deep/".repeat(90)));
    let r = f.scan();
    assert!(!r.complete);
    assert_eq!(r.candidates.len(), 1);
    assert!(!r.candidates[0].eligible);
    assert!(r.candidates[0].fingerprint.is_empty());
}

#[test]
fn workspace_module_cache_and_index_are_always_inspection_only() {
    let f = Fixture::new();
    let folder = "DerivedData/IndexProbe-abcdefghijklmnopqrstuvwxyz";
    for leaf in [
        "info.plist",
        "ModuleCache.noindex/Session.modulevalidation",
        "ModuleCache.noindex/Swift.pcm",
        "Index.noindex/DataStore/v5/units/main.o-EXAMPLE",
        "Index.noindex/DataStore/v5/records/AB/main.swift-EXAMPLEAB",
    ] {
        f.file(&format!("{folder}/{leaf}"));
    }
    quiet(&f.0);
    let r = f.scan();
    assert!(r.complete);
    assert_eq!(r.candidates.len(), 2);
    assert!(r
        .candidates
        .iter()
        .all(|c| !c.eligible && c.project == "IndexProbe"));
    assert!(r.candidates.iter().any(|c| c.kind == "xcodeModules"));
    assert!(r.candidates.iter().any(|c| c.kind == "xcode"));
    fs::remove_file(f.path(&format!("{folder}/info.plist"))).unwrap();
    assert_eq!(one(&f).kind, "xcode");
}

#[test]
fn unreadable_markers_and_cache_contents_block_both_passes() {
    let f = Fixture::new();
    let cache = workspace(&f, "Atlas");
    for p in [
        f.path("Atlas/Cargo.toml"),
        f.path("Atlas/target/.rustc_info.json"),
        f.path("Atlas/target/CACHEDIR.TAG"),
        cache.join(SESSION).join("query-cache.bin"),
        cache.join(SESSION).join(format!("{OBJECT}.o")),
    ] {
        let prior = one(&f);
        assert!(prior.eligible);
        let old = p.metadata().unwrap().permissions();
        fs::set_permissions(&p, Permissions::from_mode(0o000)).unwrap();
        let changed = f.scan();
        let valid = tide_engine::validate(f.0.to_str().unwrap(), &prior.path, &prior.fingerprint);
        fs::set_permissions(&p, old).unwrap();
        // fstatat may see the file even though nobody may read it.
        assert!(changed.complete);
        assert_eq!(changed.candidates.len(), 1);
        assert!(!changed.candidates[0].eligible);
        assert!(!valid);
    }
}

#[test]
fn ancestors_require_read_and_search_and_the_move_parent_requires_write() {
    let f = Fixture::new();
    let cache = workspace(&f, "Atlas");
    for (p, mode) in [
        (f.0.clone(), 0o300),
        (f.path("Atlas"), 0o600),
        (f.path("Atlas/target"), 0o300),
        (f.path("Atlas/target/debug"), 0o500),
        (cache.join(SESSION), 0o300),
    ] {
        let prior = one(&f);
        assert!(prior.eligible);
        let old = p.metadata().unwrap().permissions();
        fs::set_permissions(&p, Permissions::from_mode(mode)).unwrap();
        let changed = f.scan();
        let valid = tide_engine::validate(f.0.to_str().unwrap(), &prior.path, &prior.fingerprint);
        fs::set_permissions(&p, old).unwrap();
        assert!(changed.candidates.iter().all(|c| !c.eligible));
        assert!(!valid);
    }
}

#[cfg(target_os = "macos")]
#[test]
fn effective_acl_denial_blocks_even_when_owner_mode_allows() {
    use std::process::Command;
    let f = Fixture::new();
    let cache = workspace(&f, "Atlas");
    // Apply test ACLs only to this disposable tree. Remove them before
    // asserting results so even a failing test can clean its fixtures.
    for (p, permission) in [
        (f.path("Atlas/Cargo.toml"), "read"),
        (cache.join(SESSION).join("query-cache.bin"), "read"),
        (f.path("Atlas/target/debug"), "add_file"),
        (f.path("Atlas/target"), "search"),
    ] {
        let prior = one(&f);
        assert!(prior.eligible);
        let mode = p.metadata().unwrap().permissions().mode();
        let add = Command::new("/bin/chmod")
            .arg("+a")
            .arg(format!("everyone deny {permission}"))
            .arg(&p)
            .status()
            .unwrap();
        assert!(add.success());
        let new_mode = p.metadata().unwrap().permissions().mode();
        let changed = f.scan();
        let valid = tide_engine::validate(f.0.to_str().unwrap(), &prior.path, &prior.fingerprint);
        let clear = Command::new("/bin/chmod")
            .arg("-N")
            .arg(&p)
            .status()
            .unwrap();
        assert!(clear.success());
        assert_eq!(mode, new_mode);
        assert!(
            changed.candidates.iter().all(|c| !c.eligible),
            "{permission}"
        );
        assert!(!valid, "{permission}");
    }
}

#[test]
fn replacing_readable_artifact_with_a_link_blocks_the_previously_approved_cache() {
    let f = Fixture::new();
    let cache = workspace(&f, "Atlas");
    let prior = one(&f);
    assert!(prior.eligible);
    let artifact = cache.join(SESSION).join("query-cache.bin");
    let saved = f.path("other-copy");
    fs::rename(&artifact, &saved).unwrap();
    symlink(&saved, artifact).unwrap();
    quiet(&cache);
    assert!(!one(&f).eligible);
    assert!(!tide_engine::validate(
        f.0.to_str().unwrap(),
        &prior.path,
        &prior.fingerprint
    ));
}
