//! Explicit opt-in benchmark. Run with
//! cargo test --locked --release --test stress -- --ignored --nocapture
//! The only generated data lives in a fresh temporary fixture.
mod shared;
use shared::Fixture;
use std::{
    fs::File,
    time::{Duration, Instant},
};
use tide_engine::scan;

#[test]
fn deep_tree_stops_without_offering_a_partial_inventory() {
    let f = Fixture::new();
    f.file(&format!("{}leaf", "a/".repeat(90)));
    let r = f.scan();
    assert!(!r.complete);
    assert_eq!(r.folders, 80);
    assert!(r.skipped > 0);
    assert!(r.warnings.iter().any(|w| w.contains("depth")));
}

#[test]
fn cancel_before_entering_a_wide_directory() {
    let f = Fixture::new();
    for i in 0..900 {
        File::create(f.path(&format!("{i}"))).unwrap();
    }
    let mut polls = 0;
    let r = scan(f.0.to_str().unwrap(), |n, _| {
        assert_eq!(n, 0);
        polls += 1;
        polls < 3
    });
    assert_eq!(r.status, "cancelled");
    assert!(r.items.is_empty());
}

#[test]
#[ignore = "Generates 100,000 local files for a temporary metadata benchmark"]
fn generated_100k() {
    let f = Fixture::new();
    let setup = Instant::now();
    for project in 0..100 {
        for folder in 0..10 {
            let name = if folder == 0 {
                "node_modules".to_owned()
            } else {
                format!("group-{folder:02}")
            };
            let dir = f.dir(&format!("project-{project:03}/{name}"));
            for n in 0..100 {
                let path = dir.join(format!("{n:03}.fixture"));
                if n % 10 == 0 {
                    std::fs::write(path, [27u8; 1024]).unwrap();
                } else {
                    File::create(path).unwrap().set_len(4096).unwrap();
                }
            }
        }
    }
    println!("Fixture setup {:?}", setup.elapsed());
    let run = || {
        let start = Instant::now();
        let mut first = None;
        let mut last = 0;
        let r = scan(f.0.to_str().unwrap(), |n, _| {
            assert!(n >= last);
            last = n;
            if n > 0 && first.is_none() {
                first = Some(start.elapsed());
            }
            true
        });
        let elapsed = start.elapsed();
        assert!(r.complete, "{:?}", r.warnings);
        assert_eq!(
            (r.files, r.folders, r.logical),
            (100_000, 1_100, 10_000 * 1024 + 90_000 * 4096)
        );
        assert_eq!(r.items.len(), 100);
        assert_eq!(r.large_files.len(), 100);
        assert_eq!(r.candidates.len(), 100);
        assert_eq!(last, 101_100);
        (elapsed, first.unwrap())
    };
    let (first, progress) = run();
    println!("First traversal after generation {first:?}, first progress {progress:?}");
    let mut times: Vec<_> = (0..20).map(|_| run().0).collect();
    times.sort_unstable();
    println!(
        "20 warm traversals · median {:?} · p95 {:?}",
        (times[9] + times[10]) / 2,
        times[18]
    );
    let mut stop = None;
    let r = scan(f.0.to_str().unwrap(), |entries, _| {
        if entries >= 10_000 {
            stop = Some(Instant::now());
            return false;
        }
        true
    });
    let drained = stop.unwrap().elapsed();
    assert_eq!(r.status, "cancelled");
    println!("Returned after cancellation callback {drained:?}");
    assert!(
        times[18] < Duration::from_secs(10),
        "Inspect storage speed and scan regression"
    );
    #[cfg(target_os = "macos")]
    {
        let mut usage = std::mem::MaybeUninit::<libc::rusage>::uninit();
        // SAFETY: getrusage initializes this output on success.
        unsafe {
            assert_eq!(libc::getrusage(libc::RUSAGE_SELF, usage.as_mut_ptr()), 0);
            let mib = usage.assume_init().ru_maxrss as f64 / 1048576.0;
            println!("Peak RSS for entire test process {mib:.1} MiB");
        }
    }
}
