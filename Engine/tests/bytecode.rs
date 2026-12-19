//! Only disposable fixtures. Synthetic file bodies deliberately exercise the
//! metadata contract. The opt-in test also compiles a real CPython module.
mod shared;
use shared::{read, Fixture};
use std::{
    ffi::CString,
    fs::{self, File, Permissions},
    os::unix::fs::{symlink, MetadataExt, PermissionsExt},
    path::Path,
    process::Command,
    time::{Duration, SystemTime},
};
use tide_engine::{tide_validate, validate, Candidate};

const MODULE: &str = "Project/mod.py";
const CACHE: &str = "Project/__pycache__";
const BYTECODE: &str = "Project/__pycache__/mod.cpython-311.pyc";

fn quiet(path: &Path) {
    let old = SystemTime::UNIX_EPOCH + Duration::from_secs(1_600_000_000);
    File::open(path).unwrap().set_modified(old).unwrap();
}

fn project() -> Fixture {
    let f = Fixture::new();
    quiet(&f.file(MODULE));
    quiet(&f.file(BYTECODE));
    quiet(&f.path(CACHE));
    f
}

fn one(f: &Fixture) -> Candidate {
    let mut report = f.scan();
    assert!(report.complete, "{:?}", report.warnings);
    assert_eq!(report.candidates.len(), 1);
    report.candidates.pop().unwrap()
}

fn check(f: &Fixture, candidate: &Candidate) -> bool {
    let root = f.0.to_str().unwrap();
    let result = validate(root, &candidate.path, &candidate.fingerprint);
    let args = [root, &candidate.path, &candidate.fingerprint].map(|s| CString::new(s).unwrap());
    // SAFETY: Each CString remains alive for this synchronous call.
    let ffi = unsafe { tide_validate(args[0].as_ptr(), args[1].as_ptr(), args[2].as_ptr()) };
    assert_eq!(ffi, result);
    result
}

fn blocked(f: &Fixture, prior: &Candidate) {
    let current = one(f);
    assert!(!current.eligible, "{}", current.reason);
    assert_eq!(current.kind, "python");
    assert!(!check(f, prior));
    assert!(!check(f, &current));
}

#[test]
fn exact_sources_and_optimized_variants_bind_only_cache_bytes() {
    let f = project();
    for name in [
        "mod.cpython-38.opt-1.pyc",
        "mod.cpython-315.opt-2.pyc",
        "_Example2.cpython-314.pyc",
        "__init__.cpython-312.pyc",
    ] {
        quiet(&f.file(&format!("{CACHE}/{name}")));
    }
    for name in ["_Example2.py", "__init__.py"] {
        quiet(&f.file(&format!("Project/{name}")));
    }
    quiet(&f.path(CACHE));
    let c = one(&f);
    assert!(c.eligible, "{}", c.reason);
    assert_eq!(
        (c.kind.as_str(), c.project.as_str()),
        ("pythonBytecode", "Project")
    );
    assert_eq!(c.path, CACHE);
    assert_eq!(
        c.ancestor_inodes,
        [f.path("Project").metadata().unwrap().ino()]
    );
    assert_eq!((c.files, c.logical), (5, 5 * 8192));
    assert_eq!(f.scan().files, 8);
    assert!(check(&f, &c));
    assert_eq!(c.fingerprint, one(&f).fingerprint);
    let selected = f.path("Project");
    let at_root = &read(&selected).candidates[0];
    assert!(at_root.eligible && at_root.ancestor_inodes.is_empty());
    assert!(validate(
        selected.to_str().unwrap(),
        "__pycache__",
        &at_root.fingerprint
    ));
    for invalid in [
        "__pycache__",
        "Project/__PYCACHE__",
        "Project//__pycache__",
        "Project/./__pycache__",
        "Project/my__pycache__",
        BYTECODE,
    ] {
        assert!(!validate(f.0.to_str().unwrap(), invalid, &c.fingerprint));
    }
}

#[test]
fn one_valid_file_cannot_mask_other_cache_contents() {
    for bad in [
        "mod.py",
        "mod.pyc",
        "mod.pyo",
        "mod.pypy-311.pyc",
        "mod.cpython-311.pyc.101",
        "mod.cpython-3.pyc",
        "mod.cpython-999.pyc",
        "mod.cpython-0311.pyc",
        "mod.cpython-311.opt-0.pyc",
        "mod.cpython-311.opt-3.pyc",
        "mod.cpython-311.opt-1.opt-2.pyc",
        "mod.cpython-313.PYC",
        ".DS_Store",
        "missing.cpython-311.pyc",
        ".cpython-311.pyc",
        "bad.name.cpython-311.pyc",
        "bad-name.cpython-311.pyc",
        "2mod.cpython-311.pyc",
        "nested/mod.cpython-311.pyc",
    ] {
        let f = project();
        let prior = one(&f);
        for source in ["bad.name.py", "bad-name.py", "2mod.py", ".py"] {
            quiet(&f.file(&format!("Project/{source}")));
        }
        quiet(&f.file(&format!("{CACHE}/{bad}")));
        quiet(&f.path(CACHE));
        blocked(&f, &prior);
    }
    let f = project();
    let prior = one(&f);
    fs::remove_file(f.path(BYTECODE)).unwrap();
    quiet(&f.path(CACHE));
    blocked(&f, &prior);
}

#[test]
fn source_must_match_the_observed_name_including_case() {
    for alternate in ["Mod.py", "mod.PY", "mod.pyw", "mod.pyi", "mod.py/inner"] {
        let f = project();
        let prior = one(&f);
        fs::remove_file(f.path(MODULE)).unwrap();
        quiet(&f.file(&format!("Project/{alternate}")));
        blocked(&f, &prior);
    }
}

#[test]
fn replacements_and_backdated_edits_invalidate_the_original_approval() {
    for path in [MODULE, BYTECODE] {
        let f = project();
        let prior = one(&f);
        let file = f.path(path);
        fs::rename(&file, f.path("held")).unwrap();
        quiet(&f.file(path));
        quiet(&f.path(CACHE));
        let replaced = one(&f);
        assert!(replaced.eligible && check(&f, &replaced));
        assert_eq!(replaced.modified, prior.modified);
        assert_eq!(replaced.bytes, prior.bytes);
        assert_eq!(replaced.inode, prior.inode);
        assert!(!check(&f, &prior));
        // Same identity, length and modification time. The change time differs.
        fs::write(&file, [2; 8192]).unwrap();
        quiet(&file);
        assert!(one(&f).eligible);
        assert!(!check(&f, &replaced));
    }
}

#[test]
fn aliases_and_shared_sources_or_bytecode_never_qualify() {
    for path in [MODULE, BYTECODE] {
        let f = project();
        let prior = one(&f);
        let file = f.path(path);
        let outside = f.path("another-name");
        fs::hard_link(&file, &outside).unwrap();
        blocked(&f, &prior);
        fs::remove_file(&file).unwrap();
        symlink(outside, &file).unwrap();
        quiet(&f.path(CACHE));
        blocked(&f, &prior);
    }
    let f = project();
    let prior = one(&f);
    fs::rename(f.path("Project"), f.path("held")).unwrap();
    symlink(f.path("held"), f.path("Project")).unwrap();
    assert!(!check(&f, &prior));
}

#[test]
fn recent_sources_cache_or_bytecode_and_unknown_timestamps_block_both_passes() {
    for path in [MODULE, CACHE, BYTECODE] {
        for time in [
            SystemTime::now() - Duration::from_secs(13 * 86_400),
            SystemTime::now() + Duration::from_secs(86_400),
            SystemTime::UNIX_EPOCH,
        ] {
            let f = project();
            let prior = one(&f);
            File::open(f.path(path))
                .unwrap()
                .set_modified(time)
                .unwrap();
            blocked(&f, &prior);
        }
    }
}

#[test]
fn empty_sources_and_truncated_bytecode_do_not_qualify() {
    for (name, size) in [(MODULE, 0), (BYTECODE, 0), (BYTECODE, 16)] {
        let f = project();
        let prior = one(&f);
        fs::write(f.path(name), vec![8; size]).unwrap();
        quiet(&f.path(name));
        blocked(&f, &prior);
    }
}

#[test]
fn unsafe_permissions_on_cache_source_and_move_parent_block_both_passes() {
    for (name, mode) in [
        (MODULE, 0),
        (MODULE, 0o755),
        (MODULE, 0o666),
        (BYTECODE, 0),
        (BYTECODE, 0o755),
        (BYTECODE, 0o664),
        (CACHE, 0o500),
        (CACHE, 0o777),
        ("Project", 0o500),
        ("Project", 0o777),
    ] {
        let f = project();
        let prior = one(&f);
        let p = f.path(name);
        let old = p.metadata().unwrap().permissions();
        fs::set_permissions(&p, Permissions::from_mode(mode)).unwrap();
        let changed = f.scan();
        let valid = check(&f, &prior);
        fs::set_permissions(&p, old).unwrap();
        assert!(
            changed.candidates.iter().all(|c| !c.eligible),
            "{name} {mode:o}"
        );
        assert!(!valid, "{name} {mode:o}");
    }
}

#[cfg(target_os = "macos")]
#[test]
fn effective_acl_denials_block_sources_bytecode_and_move_parent() {
    for (name, permission) in [
        (MODULE, "read"),
        (BYTECODE, "read"),
        ("Project", "add_file"),
    ] {
        let f = project();
        let prior = one(&f);
        let p = f.path(name);
        let add = Command::new("/bin/chmod")
            .arg("+a")
            .arg(format!("everyone deny {permission}"))
            .arg(&p)
            .status()
            .unwrap();
        assert!(add.success());
        let changed = f.scan();
        let valid = check(&f, &prior);
        let clear = Command::new("/bin/chmod")
            .arg("-N")
            .arg(&p)
            .status()
            .unwrap();
        assert!(clear.success());
        assert!(changed.candidates.iter().all(|c| !c.eligible), "{name}");
        assert!(!valid, "{name}");
    }
}

#[test]
fn environments_and_nested_inspection_only_trees_cannot_grant_approval() {
    for parent in [
        ".venv",
        "venv",
        "site-packages",
        "dist-packages",
        "node_modules",
    ] {
        let f = project();
        fs::rename(f.path("Project"), f.dir(parent).join("Project")).unwrap();
        for root in [
            f.0.clone(),
            f.path(parent),
            f.path(&format!("{parent}/Project")),
        ] {
            let r = read(&root);
            assert!(r.complete);
            assert!(r.candidates.iter().all(|c| !c.eligible));
            for c in r.candidates {
                assert!(!validate(root.to_str().unwrap(), &c.path, &c.fingerprint));
            }
        }
    }
}

#[test]
#[ignore = "Requires an installed CPython 3.8–3.15, generates and reimports one isolated module"]
fn real_bytecode_can_be_regenerated_from_the_adjacent_source() {
    let f = Fixture::new();
    let module = f.path("tidekeep_probe.py");
    fs::write(&module, b"VALUE = 42\n").unwrap();
    quiet(&module);
    let python = |script: &str| {
        assert!(Command::new("python3")
            .current_dir(&f.0)
            .args(["-I", "-S", "-B", "-c", script])
            .status()
            .unwrap()
            .success());
    };
    python("import py_compile\nfor level in range(3): py_compile.compile('tidekeep_probe.py', doraise=True, optimize=level)");
    let cache = f.path("__pycache__");
    for entry in fs::read_dir(&cache).unwrap() {
        let path = entry.unwrap().path();
        println!(
            "{:?} · {} bytes",
            path.file_name().unwrap(),
            path.metadata().unwrap().len()
        );
        quiet(&path);
    }
    quiet(&cache);
    let c = one(&f);
    assert!(c.eligible, "{}", c.reason);
    assert_eq!(c.files, 3);
    assert!(check(&f, &c));
    fs::rename(&cache, f.path("held")).unwrap();
    assert!(!check(&f, &c));
    python("import os, sys\nsys.path.insert(0, os.getcwd())\nsys.dont_write_bytecode = False\nimport tidekeep_probe\nassert tidekeep_probe.VALUE == 42");
    assert_eq!(fs::read_dir(&cache).unwrap().count(), 1);
    blocked(&f, &c);
}
