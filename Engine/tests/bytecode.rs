//! Only disposable fixtures. The default suite uses real CPython records,
//! and the opt-in test compiles and reimports generated modules.
mod shared;

use shared::{read, Fixture};
use std::{
    ffi::CString,
    fs::{self, File, Permissions},
    os::unix::fs::{symlink, MetadataExt, PermissionsExt},
    path::{Path, PathBuf},
    process::Command,
    time::{Duration, SystemTime},
};
use tide_engine::{tide_validate, validate, Candidate};

const SOURCE: &str = "work/demo.py";
const CACHE: &str = "work/__pycache__";
const BYTECODE: &str = "work/__pycache__/demo.cpython-39.pyc";
const OLD: u64 = 1_600_000_000;

// Generated with py_compile on CPython 3.9.6 and 3.15.2 using dfile="demo.py"
// and TIMESTAMP invalidation. No interpreter dependency or project execution.
const PY39: &str = concat!(
    "610d0d0a0000000000105e5f0c000000e30000000000000000000000000000000001000000",
    "40000000730800000064005a00640153002902e97b0000004e2901da0576616c7565a900",
    "72030000007203000000da0764656d6f2e7079da083c6d6f64756c653e01000000f300000000"
);
const PY315: &str = concat!(
    "520e0d0a0000000000105e5f0c000000630000000000000000000000000100000000000000",
    "f30c000000800000005d7b7300500721002901e97b0000002901da0576616c7565a900",
    "f300000000da0764656d6f2e7079da083c6d6f64756c653e720600000001000000730a",
    "000000f103010101d8080b82057204000000"
);

fn age(path: &Path, secs: u64) {
    File::open(path)
        .unwrap()
        .set_modified(SystemTime::UNIX_EPOCH + Duration::from_secs(secs))
        .unwrap();
}

fn generate(f: &Fixture) -> PathBuf {
    let cache = f.dir(CACHE);
    let source = f.path(SOURCE);
    fs::write(&source, b"value = 123\n").unwrap();
    age(&source, OLD);
    let pyc = f.path(BYTECODE);
    fs::write(&pyc, decode(PY39)).unwrap();
    age(&pyc, OLD + 1);
    age(&cache, OLD + 2);
    pyc
}

fn decode(hex: &str) -> Vec<u8> {
    (0..hex.len())
        .step_by(2)
        .map(|i| u8::from_str_radix(&hex[i..i + 2], 16).unwrap())
        .collect()
}

fn one(f: &Fixture) -> Candidate {
    let mut report = f.scan();
    assert!(report.complete, "{:?}", report.warnings);
    assert_eq!(report.candidates.len(), 1);
    report.candidates.pop().unwrap()
}

fn checks(f: &Fixture, c: &Candidate) -> bool {
    let root = f.0.to_str().unwrap();
    let result = validate(root, &c.path, &c.fingerprint);
    let args = [root, &c.path, &c.fingerprint].map(|s| CString::new(s).unwrap());
    // SAFETY: All three C strings outlive the call.
    let ffi = unsafe { tide_validate(args[0].as_ptr(), args[1].as_ptr(), args[2].as_ptr()) };
    assert_eq!(ffi, result);
    result
}

fn blocked(f: &Fixture) {
    let c = one(f);
    assert!(!c.eligible, "{}", c.path);
    assert_eq!(c.kind, "python");
    assert!(!checks(f, &c));
}

#[test]
fn exact_cache_is_the_only_target_and_its_sources_are_never_charged() {
    let f = Fixture::new();
    let file = generate(&f);
    let c = one(&f);
    assert_eq!(
        (&*c.kind, &*c.path, &*c.project),
        ("pythonBytecode", CACHE, "work")
    );
    assert!(c.eligible, "{}", c.reason);
    assert_eq!(
        c.ancestor_inodes,
        [f.path("work").metadata().unwrap().ino()]
    );
    assert_eq!(c.files, 1);
    assert_eq!(f.scan().files, 2);
    assert_eq!(c.logical, file.metadata().unwrap().len());
    assert_eq!(c.bytes, file.metadata().unwrap().blocks() * 512);
    assert_eq!(c.fingerprint, one(&f).fingerprint);
    assert!(checks(&f, &c));
    let root = f.0.to_str().unwrap();
    for path in [
        SOURCE,
        "work",
        BYTECODE,
        "__pycache__",
        "work/my__pycache__",
        "work/./__pycache__",
        "work//__pycache__",
        "work/../__pycache__",
        "work/__PYCACHE__",
    ] {
        assert!(!validate(root, path, &c.fingerprint));
    }
    let parent = f.path("work");
    let local = read(&parent).candidates.pop().unwrap();
    assert_eq!(local.path, "__pycache__");
    assert!(local.eligible && local.ancestor_inodes.is_empty());
    assert!(validate(
        parent.to_str().unwrap(),
        &local.path,
        &local.fingerprint
    ));
    assert!(!validate(root, CACHE, &local.fingerprint));
    assert_eq!(fs::read(f.path(SOURCE)).unwrap(), b"value = 123\n");
}

#[test]
fn incomplete_reports_withhold_python_approval() {
    let f = Fixture::new();
    generate(&f);
    assert!(one(&f).eligible);
    f.file(&format!("Z/{}leaf", "deep/".repeat(90)));
    let r = f.scan();
    assert!(!r.complete);
    assert_eq!(r.candidates.len(), 1);
    let c = &r.candidates[0];
    assert_eq!(c.kind, "python");
    assert!(!c.eligible && c.fingerprint.is_empty() && !checks(&f, c));
}

#[test]
fn supported_versions_cannot_be_mixed_or_assigned_to_another_module() {
    let f = Fixture::new();
    let legacy = generate(&f);
    let cache = f.path(CACHE);
    let modern = cache.join("demo.cpython-315.pyc");
    fs::write(&modern, decode(PY315)).unwrap();
    age(&modern, OLD + 1);
    age(&cache, OLD + 2);
    blocked(&f);
    fs::remove_file(legacy).unwrap();
    age(&cache, OLD + 2);
    let c = one(&f);
    assert!(c.eligible && checks(&f, &c));
    fs::rename(&modern, cache.join("other.cpython-315.pyc")).unwrap();
    fs::rename(f.path(SOURCE), f.path("work/other.py")).unwrap();
    age(&cache, OLD + 2);
    let renamed = one(&f);
    assert!(renamed.eligible);
    assert!(!checks(&f, &renamed), "embedded filename must match");
}

#[test]
fn replacements_and_backdated_edits_invalidate_the_original_approval() {
    for (name, timestamp) in [(SOURCE, OLD), (BYTECODE, OLD + 1)] {
        let f = Fixture::new();
        generate(&f);
        let before = one(&f);
        let path = f.path(name);
        let original = fs::read(&path).unwrap();
        fs::rename(&path, f.path("held")).unwrap();
        fs::write(&path, &original).unwrap();
        age(&path, timestamp);
        age(&f.path(CACHE), OLD + 2);
        let replaced = one(&f);
        assert!(replaced.eligible && checks(&f, &replaced));
        assert_eq!(replaced.modified, before.modified);
        assert_eq!(replaced.bytes, before.bytes);
        assert_eq!(replaced.inode, before.inode);
        assert_ne!(replaced.fingerprint, before.fingerprint);
        assert!(!checks(&f, &before));

        // Same file identity, length and modification time. Only ctime
        // distinguishes this edit in the approved metadata inventory.
        let mut changed = original;
        changed[0] ^= 1;
        fs::write(&path, changed).unwrap();
        age(&path, timestamp);
        let after = one(&f);
        assert!(after.eligible);
        assert_ne!(after.fingerprint, replaced.fingerprint);
        assert!(!checks(&f, &replaced));
    }
}

#[test]
fn timestamp_must_be_no_later_than_the_cache_and_match_its_header() {
    let f = Fixture::new();
    generate(&f);
    let source = f.path(SOURCE);
    age(&source, OLD + 2);
    blocked(&f);
    age(&source, OLD - 1);
    let stale = one(&f);
    assert!(stale.eligible);
    assert!(!checks(&f, &stale), "header must match source timestamp");
}

#[test]
fn source_must_match_the_observed_name_including_case() {
    for alternate in [
        "Demo.py",
        "demo.PY",
        "demo.pyw",
        "demo.pyi",
        "demo.py/inner",
    ] {
        let f = Fixture::new();
        generate(&f);
        let prior = one(&f);
        fs::remove_file(f.path(SOURCE)).unwrap();
        let path = f.file(&format!("work/{alternate}"));
        fs::write(&path, b"value = 123\n").unwrap();
        age(&path, OLD);
        blocked(&f);
        assert!(!checks(&f, &prior));
    }
}

#[test]
fn one_valid_file_cannot_mask_other_cache_contents() {
    let f = Fixture::new();
    generate(&f);
    let cache = f.path(CACHE);
    let original = one(&f);
    for name in ["bad.name.py", "bad-name.py", "2demo.py", ".py", "vær.py"] {
        age(&f.file(&format!("work/{name}")), OLD);
    }
    for extra in [
        "notes",
        "demo.py",
        "demo.pyc",
        "demo.pyo",
        "demo.pypy-39.pyc",
        "demo.cpython-39.pyc.101",
        "demo.cpython-39.PYC.bak",
        "missing.cpython-39.pyc",
        ".cpython-39.pyc",
        "bad.name.cpython-39.pyc",
        "bad-name.cpython-39.pyc",
        "2demo.cpython-39.pyc",
        "vær.cpython-39.pyc",
        ".DS_Store",
        "Folder.app",
        ".git",
    ] {
        let path = cache.join(extra);
        fs::write(&path, decode(PY39)).unwrap();
        age(&path, OLD);
        age(&cache, OLD);
        blocked(&f);
        assert!(!checks(&f, &original));
        fs::remove_file(path).unwrap();
    }
    let nested = f.file(&format!("{CACHE}/nested/demo.cpython-39.pyc"));
    age(&nested, OLD);
    age(&cache.join("nested"), OLD);
    age(&cache, OLD);
    blocked(&f);
}

#[test]
fn unsupported_versions_and_optimization_tags_alone_are_report_only() {
    for suffix in [
        "38.pyc",
        "310.pyc",
        "311.pyc",
        "312.pyc",
        "313.pyc",
        "314.pyc",
        "315t.pyc",
        "3.pyc",
        "999.pyc",
        "039.pyc",
        "39.PYC",
        "39.opt-0.pyc",
        "39.opt-1.pyc",
        "315.opt-2.pyc",
        "39.opt-3.pyc",
        "39.opt-1.opt-2.pyc",
    ] {
        let f = Fixture::new();
        let pyc = generate(&f);
        let prior = one(&f);
        fs::rename(pyc, f.path(&format!("{CACHE}/demo.cpython-{suffix}"))).unwrap();
        age(&f.path(CACHE), OLD + 2);
        blocked(&f);
        assert!(!checks(&f, &prior));
    }
}

#[test]
fn aliases_and_shared_sources_or_bytecode_never_qualify() {
    for path in [SOURCE, BYTECODE] {
        let f = Fixture::new();
        generate(&f);
        let prior = one(&f);
        let file = f.path(path);
        let other = f.path("another-name");
        fs::hard_link(&file, &other).unwrap();
        blocked(&f);
        assert!(!checks(&f, &prior));
        fs::remove_file(&file).unwrap();
        symlink(other, &file).unwrap();
        age(&f.path(CACHE), OLD + 2);
        blocked(&f);
        assert!(!checks(&f, &prior));
    }
    let f = Fixture::new();
    generate(&f);
    let prior = one(&f);
    fs::rename(f.path("work"), f.path("held")).unwrap();
    symlink(f.path("held"), f.path("work")).unwrap();
    assert!(!checks(&f, &prior));
}

#[test]
fn unsafe_permissions_block_both_passes() {
    let f = Fixture::new();
    generate(&f);
    // Use the sticky bit for the special-mode case. macOS may silently
    // clear setuid/setgid on a non-executable file in a temporary tree.
    let file_modes = &[0, 0o755, 0o664, 0o1600];
    let dir_modes = &[0o500, 0o777, 0o1700];
    for (path, modes) in [
        (f.path(SOURCE), file_modes.as_slice()),
        (f.path(BYTECODE), file_modes.as_slice()),
        (f.path(CACHE), dir_modes.as_slice()),
        (f.path("work"), dir_modes.as_slice()),
        (f.0.clone(), &[0o777]),
    ] {
        for &mode in modes {
            let prior = one(&f);
            assert!(prior.eligible);
            let saved = path.metadata().unwrap().permissions();
            fs::set_permissions(&path, Permissions::from_mode(mode)).unwrap();
            let observed = path.metadata().unwrap().permissions().mode() & 0o7777;
            let report = f.scan();
            let still_valid = checks(&f, &prior);
            fs::set_permissions(&path, saved).unwrap();
            assert_eq!(observed, mode);
            assert!(
                report.candidates.iter().all(|c| !c.eligible),
                "{path:?} {mode:o}"
            );
            assert!(!still_valid, "{path:?} {mode:o}");
        }
    }
}

#[cfg(target_os = "macos")]
#[test]
fn mode_bits_cannot_override_effective_acl_denials() {
    let f = Fixture::new();
    let pyc = generate(&f);
    for (path, denied) in [
        (f.path(SOURCE), "read"),
        (pyc, "read"),
        (f.path("work"), "add_file"),
        (f.path(CACHE), "search"),
        (f.path(CACHE), "add_file"),
    ] {
        let prior = one(&f);
        assert!(checks(&f, &prior));
        let mode = path.metadata().unwrap().permissions().mode();
        let add = Command::new("/bin/chmod")
            .args(["+a", &format!("everyone deny {denied}")])
            .arg(&path)
            .status()
            .unwrap();
        assert!(add.success());
        let current_mode = path.metadata().unwrap().permissions().mode();
        let report = f.scan();
        let still_valid = checks(&f, &prior);
        let clear = Command::new("/bin/chmod")
            .arg("-N")
            .arg(&path)
            .status()
            .unwrap();
        assert!(clear.success());
        assert_eq!(mode, current_mode);
        assert!(report.candidates.iter().all(|c| !c.eligible), "{denied}");
        assert!(!still_valid, "{denied}");
    }
}

#[cfg(target_os = "macos")]
#[test]
fn nonempty_or_inaccessible_resource_forks_block_confirmation() {
    let f = Fixture::new();
    let pyc = generate(&f);
    let cache = f.path(CACHE);
    assert!(checks(&f, &one(&f)));
    // The data fork still contains a complete, valid CPython record.
    let add = Command::new("/usr/bin/xattr")
        .args(["-w", "com.apple.ResourceFork", "keep"])
        .arg(&pyc)
        .status()
        .unwrap();
    assert!(add.success());
    age(&pyc, OLD + 1);
    age(&cache, OLD + 2);
    let review = one(&f);
    assert!(review.eligible);
    assert!(!checks(&f, &review));

    // APFS does not permit creating a resource fork on a directory. Deny
    // the size query to exercise the indeterminate result on both objects.
    let f = Fixture::new();
    let pyc = generate(&f);
    for path in [pyc, f.path(CACHE)] {
        let add = Command::new("/bin/chmod")
            .args(["+a", "everyone deny readextattr"])
            .arg(&path)
            .status()
            .unwrap();
        assert!(add.success());
        let review = one(&f);
        let ok = checks(&f, &review);
        let clear = Command::new("/bin/chmod")
            .arg("-N")
            .arg(&path)
            .status()
            .unwrap();
        assert!(clear.success());
        assert!(review.eligible);
        assert!(!ok);
        assert!(checks(&f, &one(&f)));
    }
}

#[test]
fn environment_ancestors_stay_protected_even_if_a_child_is_selected() {
    let f = Fixture::new();
    generate(&f);
    let first = one(&f);
    for marker in [
        "pyvenv.cfg",
        "work/pyvenv.cfg",
        "PYVENV.CFG",
        "work/PyVenv.cfg",
    ] {
        let path = f.file(marker);
        blocked(&f);
        assert!(!checks(&f, &first));
        fs::remove_file(path).unwrap();
    }
    for name in [
        ".venv",
        "venv",
        "site-packages",
        "dist-packages",
        "__pycache__",
        ".tox",
        ".nox",
        ".eggs",
        ".conda",
        "__pypackages__",
        ".build",
        "node_modules",
    ] {
        let env = f.dir(name);
        let child = env.join("project");
        fs::rename(f.path("work"), &child).unwrap();
        for root in [&f.0, &env, &child] {
            let report = read(root);
            assert!(report.complete);
            assert_eq!(report.candidates.len(), 1);
            let c = &report.candidates[0];
            assert!(!c.eligible, "{name}");
            assert!(!validate(root.to_str().unwrap(), &c.path, &c.fingerprint));
        }
        fs::rename(child, f.path("work")).unwrap();
        fs::remove_dir(env).unwrap();
    }
}

#[test]
fn recent_future_and_unknown_times_block_both_passes() {
    for path in [SOURCE, CACHE, BYTECODE] {
        for time in [
            SystemTime::now() - Duration::from_secs(13 * 86_400),
            SystemTime::now() + Duration::from_secs(86_400),
            SystemTime::UNIX_EPOCH,
        ] {
            let f = Fixture::new();
            generate(&f);
            let prior = one(&f);
            File::open(f.path(path))
                .unwrap()
                .set_modified(time)
                .unwrap();
            blocked(&f);
            assert!(!checks(&f, &prior));
        }
    }
}

#[test]
fn empty_truncated_and_oversized_items_stay_ineligible() {
    for (name, size) in [
        (SOURCE, 0),
        (BYTECODE, 0),
        (BYTECODE, 16),
        (BYTECODE, 95),
        (BYTECODE, (1 << 20) + 1),
    ] {
        let f = Fixture::new();
        generate(&f);
        let prior = one(&f);
        fs::write(f.path(name), vec![0; size]).unwrap();
        age(&f.path(name), OLD);
        blocked(&f);
        assert!(!checks(&f, &prior));
    }
    let f = Fixture::new();
    let pyc = generate(&f);
    let prior = one(&f);
    fs::remove_file(pyc).unwrap();
    age(&f.path(CACHE), OLD);
    blocked(&f);
    assert!(!checks(&f, &prior));
}

#[test]
fn aggregate_count_and_size_caps_block_the_entire_folder() {
    for (limit, size) in [(256, 128), (16, 1 << 20)] {
        let f = Fixture::new();
        let cache = f.dir(CACHE);
        for index in 0..=limit {
            let src = f.file(&format!("work/mod{index}.py"));
            let pyc = cache.join(format!("mod{index}.cpython-39.pyc"));
            fs::write(&pyc, [0; 128]).unwrap();
            File::options()
                .write(true)
                .open(&pyc)
                .unwrap()
                .set_len(size)
                .unwrap();
            age(&src, OLD);
            age(&pyc, OLD + 1);
            if index + 1 == limit {
                age(&cache, OLD + 2);
                let c = one(&f);
                assert!(c.eligible, "metadata at the limit: {}", c.reason);
                assert!(!checks(&f, &c), "dummy bytes cannot pass validation");
            }
        }
        age(&cache, OLD + 2);
        blocked(&f);
    }
}

#[test]
fn bytecode_format_is_checked_only_after_metadata_approval() {
    let f = Fixture::new();
    let pyc = generate(&f);
    let before = one(&f);
    let data = fs::read(&pyc).unwrap();
    let mut appended = data.clone();
    appended.extend_from_slice(b"notes");
    for forged in [
        vec![b'A'; data.len()],
        data[..data.len() - 1].to_vec(),
        appended,
    ] {
        fs::write(&pyc, forged).unwrap();
        age(&pyc, OLD + 1);
        let current = one(&f);
        assert!(current.eligible, "inventory uses metadata only");
        assert!(!checks(&f, &current));
        assert!(!checks(&f, &before));
    }
}

#[test]
#[ignore = "Requires CPython 3.9 or 3.15. Set TIDEKEEP_TEST_PYTHON to select the interpreter."]
fn real_bytecode_can_be_regenerated_from_the_adjacent_source() {
    let f = Fixture::new();
    let modules = [
        (
            "tidekeep_probe.py",
            "from _Example2 import add\nVALUE = add(20, 22)\n",
        ),
        (
            "_Example2.py",
            "def add(a, b):\n    return a + b\n\nVALUE = add(1, 41)\n",
        ),
        ("__init__.py", "from tidekeep_probe import VALUE\n"),
    ];
    for (name, source) in modules {
        let path = f.path(name);
        fs::write(&path, source).unwrap();
        age(&path, OLD);
    }
    let python = |script: &str| {
        let interpreter =
            std::env::var_os("TIDEKEEP_TEST_PYTHON").unwrap_or_else(|| "python3".into());
        assert!(Command::new(interpreter)
            .current_dir(&f.0)
            .args(["-I", "-S", "-B", "-c", script])
            .status()
            .unwrap()
            .success());
    };
    let cache = f.path("__pycache__");
    let quiet = || {
        for entry in fs::read_dir(&cache).unwrap() {
            age(&entry.unwrap().path(), OLD + 1);
        }
        age(&cache, OLD + 2);
    };
    python(
        r#"
import pathlib, py_compile, sys
assert sys.implementation.cache_tag in ('cpython-39', 'cpython-315')
print(sys.implementation.cache_tag)
for path in pathlib.Path.cwd().glob('*.py'):
    py_compile.compile(str(path), doraise=True,
        invalidation_mode=py_compile.PycInvalidationMode.TIMESTAMP)
"#,
    );
    quiet();
    let original = one(&f);
    assert!(original.eligible, "{}", original.reason);
    assert_eq!(original.files, 3);
    assert_eq!(f.scan().files, 6);
    assert!(checks(&f, &original));
    fs::rename(&cache, f.path("held")).unwrap();
    assert!(!checks(&f, &original));
    // Import only our generated fixture. The production validator never
    // runs Python or asks the interpreter to deserialize arbitrary input.
    python(
        r#"
import os, sys
sys.path[:] = [os.getcwd()]
sys.dont_write_bytecode = False
import tidekeep_probe, _Example2, __init__
assert tidekeep_probe.VALUE == _Example2.VALUE == __init__.VALUE == 42
"#,
    );
    assert_eq!(fs::read_dir(&cache).unwrap().count(), 3);
    for (name, source) in modules {
        assert_eq!(fs::read_to_string(f.path(name)).unwrap(), source);
    }
    blocked(&f);
    quiet();
    let rebuilt = one(&f);
    assert!(rebuilt.eligible && checks(&f, &rebuilt));
    assert_ne!(rebuilt.fingerprint, original.fingerprint);
    // Hash-based files have ordinary names. They reach metadata review
    // but cannot pass confirmation, even when emitted by the interpreter.
    for mode in ["CHECKED_HASH", "UNCHECKED_HASH"] {
        python(&format!(
            "import py_compile\npy_compile.compile('tidekeep_probe.py', doraise=True, invalidation_mode=py_compile.PycInvalidationMode.{mode})"
        ));
        quiet();
        let hashed = one(&f);
        assert!(hashed.eligible && !checks(&f, &hashed));
    }
    python(
        r#"
import py_compile
for level in (1, 2):
    py_compile.compile('tidekeep_probe.py', doraise=True, optimize=level,
        invalidation_mode=py_compile.PycInvalidationMode.TIMESTAMP)
"#,
    );
    quiet();
    blocked(&f);
    assert!(!checks(&f, &rebuilt));
}
