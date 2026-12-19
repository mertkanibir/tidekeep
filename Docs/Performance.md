# Timing a full scan from Swift

[The benchmark](../Scripts/Benchmark.swift) measures the production [Swift scanner](../Sources/TideCore/Scanner.swift) calling the [Rust engine](../Engine) through the C interface. Each timed interval begins immediately before `await Scanner.scan` and ends when the caller receives a decoded `ScanReport`. It includes task scheduling, the metadata walk, Rust JSON serialization, the C buffer copy and release, Swift JSON decoding, and recording progress.

Run from the repository root on a Mac with Swift 6 and stable Rust. Cache the crates in `Engine/Cargo.lock` first. A normal `make engine` does this.

```sh
Scripts/benchmark.sh
```

[The launcher](../Scripts/benchmark.sh) accepts no user paths. The default run checks for 1 GiB of free temporary space and creates a private working directory on the local temporary volume. It compiles Rust in release mode offline and Swift with `-O` and whole-module optimization. It uses two build jobs and keeps the build products and generated fixture together. On exit it checks ownership and directory identity before removing the working directory. The benchmark is opt-in and never launches the graphical app.

## Fixture and checks

- 100 generated projects each contain ten folders of 100 regular files. Eight folders use source, test, resource and documentation names. Every project has `node_modules`. The remaining folder rotates between `.build`, `.gradle`, `.venv` and `Index.noindex`.
- In each folder, ten files receive a 1 KiB payload and 90 are extended to 4 KiB without writing their contents. This yields 378,880,000 logical bytes. File extensions and marker names exercise metadata rules. The contents are synthetic.
- An empty `.git` directory and a relative symlink to the same project’s `Sources` folder provide two deliberate exclusions per project.
- Every full scan must report 100,000 files, 1,100 included folders, 200 skipped entries, 100 top-level projects with ten children each, 100 largest files, and 200 inspection-only developer cache results of the expected types. The benchmark checks logical size, stable allocated totals and nondecreasing progress after stopping the timer.

## Observed release run

One run of `6b56ac1` on an 8-core Apple M1 Pro with 16 GiB of memory, an APFS SSD and macOS 27.3 used Swift 6.4.4 and Rust 1.100.1. The Mac was running other work concurrently. The one-minute load average was 8.05 before the command and 21.68 afterward.

The first complete scan returned in **280.024 ms**. It emitted four callbacks, with the first nonzero count after 80.229 ms. The report attributed 40,960,000 allocated bytes to the fixture. Setup took 10.587 seconds. The entire command, including compilation and cleanup, took 67.17 seconds.

| Caller observation | Samples | Median | p95 |
| --- | ---: | ---: | ---: |
| Warm scan through decoded report | 20 | 275.285 ms | 328.865 ms |
| First callback with zero entries | 20 | 0.027 ms | 0.032 ms |
| First callback with a positive entry count | 20 | 80.104 ms | 80.191 ms |
| Cancellation request through thrown error | 5 | 0.095 ms | 0.178 ms |

Warm scans ranged from 259.210 to 357.261 ms. Eighteen emitted four callbacks and two emitted five. All five cancellation requests followed positive counts of 26,745 to 29,784 entries. Each returned `CancellationError` without a report. With five samples, cancellation p95 equals the observed maximum.

| Benchmark process high-water mark | Peak resident memory |
| --- | ---: |
| After fixture creation | 3.969 MiB |
| Through first scan | 8.359 MiB |
| Through all 21 complete scans | 9.828 MiB |
| Through the five cancellation probes | 9.938 MiB |

<details>
<summary>Warm scan times in run order, in milliseconds</summary>

```text
264.628 275.417 264.036 261.797 265.410
264.582 259.210 282.738 273.583 269.640
275.154 283.274 262.770 313.021 326.188
328.865 357.261 317.266 291.657 279.683
```

Statistics use the original unrounded times.

</details>

## Interpreting the measurements

The first traversal immediately follows generation, which already warms filesystem caches. The 20 warm scans run sequentially on the same tree. The median averages the two central times. The nearest-rank p95 is the 19th sorted sample. These are observations on one machine under load. They are sensitive to filesystem state, competing work, hardware and project structure.

The first Swift callback starts at zero. [The progress sink](../Sources/TideCore/Scanner.swift) throttles subsequent emissions to approximately 80 ms apart. A callback can arrive well before the app would render the update. The final callback can also precede the final count. The decoded report supplies the totals.

Five additional probes request cancellation through the caller task after the first nonzero callback. Their timer runs from the request through receipt of `CancellationError`. It excludes the wait for the first positive callback. A filesystem operation can delay cancellation. On a very fast machine a scan can finish inside the throttle interval, in which case the benchmark reports the number of available samples.

Peak resident memory comes from Darwin `getrusage(RUSAGE_SELF)` for the benchmark process, in MiB. It includes fixture creation and previously completed scans. Each reading is a high-water mark. This measurement excludes the compiler, shell and SwiftUI app.

Timing excludes compilation, fixture creation, assertions, cleanup, file-content comparisons and UI work. The [Rust-only fixture](../Engine/README.md#reproducible-timing-fixture) uses a different tree and ends before JSON serialization. Subtracting its times from these results would give a misleading estimate of bridge overhead.

## Million-file stress check

Use `Scripts/benchmark.sh --million` for an optional heavier run. The launcher requires 8 GiB free in the private temporary location. Expect significant filesystem activity during generation and removal. It creates 1,000 entries per project group and leaves the directory count and report caps unchanged. It checks 1,000,000 files, 1,100 directories, 3,788,800,000 logical bytes, 200 intentional skips and 200 inspection-only caches on every complete scan. It never uses a real workspace.

On the same M1 Pro, running at reduced scheduling priority (`nice -n 12`), generating the disposable tree took 82.6 seconds. The first complete Swift-to-Rust scan took 13.750 seconds. Subsequent scans took 13.724, 13.717 and 13.195 seconds. Peak benchmark-process RSS was 9.109 MiB through the full scans and 9.188 MiB including the cancellation probes. Each scan returned the same allocation of 409,600,000 bytes. The first positive callback arrived after about 81 ms. All five cancellations returned errors as expected, with a median response of 1.764 ms after the cancellation request.

This checks correctness at a larger scale. Three repeat scans are too few to characterize tail latency, and the cache state and concurrent machine load differ from the smaller benchmark. No SwiftUI rendering or file comparison is included.
