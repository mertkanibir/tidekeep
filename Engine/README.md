# Tidekeep engine

The Rust library walks one directory selected by the user, summarizes storage and identifies developer artifacts. The scanner opens directories and inspects file metadata. It never opens regular file contents, runs project tools, moves files, or deletes anything. Swift handles an optional content comparison, permissions, approval and Trash.

## Build and test

From this directory on macOS with a current stable Rust toolchain, run

```sh
cargo build --release --locked
cargo test --locked
cargo clippy --locked --all-targets -- -D warnings
cargo fmt --all -- --check
```

Keep [the shared policy](../Verification/policy.rs) alongside this crate. The app links `target/release/libtide_engine.a` using [the C header](include/tide_engine.h). The optional Rattle toolchain is independent of the Mac build.

## Calling the library

- Call `tide_scan` on a worker thread. Supply an absolute UTF-8 path with no symlink components. The callback and context are borrowed only until return. Returning false cancels and discards any partial plan. A slow filesystem call can delay cancellation.
- Decode the returned UTF-8 JSON using [the wire model](src/model.rs). Call `tide_free` on that original pointer exactly once. Handle a null pointer as an internal failure. The status is `ok`, `cancelled` or `error`.
- An incomplete report may still be useful for exploring readable folders. Never authorize a move from it. Intentional exclusions increment `skipped`. An exclusion inside a candidate also blocks that candidate. Read errors, observed directory changes and traversal limits turn off eligibility throughout the report.
- Before execution, rescan the selected root to verify the plan and hard links. Then call `tide_validate` on the reviewed root, candidate-relative path and fingerprint. This narrower pass reopens the root and parent chain, inspects the selected tree, and rechecks Cargo markers or adjacent Python sources. It depends on the full scan for Cargo hard-link names elsewhere. Never use it alone to decide eligibility.
- `tide_review_gate_v1` interprets an evidence word. Only zero permits the next check. The caller must collect accurate evidence for the same item and plan.

## Interpreting a scan

`bytes` sums allocated file blocks once per observed identity on the selected volume. The first name in byte-sorted depth-first traversal receives the allocation. `logical` sums file lengths per name. Directory overhead is excluded. Hard links outside the grant, APFS clones, compression, snapshots, open handles and Trash can all affect actual capacity. These values describe what was observed. They cannot predict how much space a move will free.

All paths beyond the root are relative to it, including child rows. Each candidate carries `ancestorInodes` in descent order, starting immediately below the selected root and ending at its own parent. The root and candidate IDs are separate. Items sort by descending allocated size, then path. A report contains up to 200 immediate children, 40 children per visible top-level folder and 100 largest files with positive allocated size. Those view limits do not truncate the scan totals. Directory and large-file rows carry device, inode, modification and change timestamps for optional rechecks. File and folder counts exclude skipped entries and the root itself.

Work is bounded to 80 directory levels below the root, fewer than 1,024 UTF-8 bytes per path, 4,096 reportable candidates, 250,000 distinct multiply linked file identities and a 24 MiB accounting budget for names along the active walk. The name budget is separate from other arrays, the JSON response, caller allocations and system buffers.

## What can qualify

Choose a project or a containing folder. Two layouts can reach manual approval. Both need a complete scan, owner read and effective access, directory search access, a writable move parent and at least 14 days since the newest observed cache modification. The scanner checks file flags and permissions, refuses symlinks and verifies identities without reading file contents. A SHA-256 fingerprint binds paths, identities, sizes, timestamps, root and ancestor identities, supporting metadata and eligibility. An incomplete report withholds the fingerprint.

### Cargo incremental builds

1. The workspace has a nonempty, single-link `Cargo.toml`. The target folder has `CACHEDIR.TAG` and `.rustc_info.json` under the same checks. The engine checks their structure without reading their contents.
2. Every recognized session in `target/debug/incremental` must have its dependency graph, query cache and work products. Unknown entries, missing markers and unexpected shared files prevent approval. Generated object links require matching names in the same debug build output. The full walk must account for all of those names.

### CPython bytecode

1. A writable `__pycache__` must hold 1–4,096 direct files. Every name has an ASCII module identifier, a CPython 3.8–3.15 version tag, an optional `.opt-1` or `.opt-2` suffix and a final `.pyc`. The minimum file length is 64 bytes. Unknown entries and nested directories block the entire folder.
2. Each file needs its own readable source in the parent. For example, `atlas.cpython-313.opt-1.pyc` needs `atlas.py` with exactly that spelling. The full walk uses the observed parent names. The focused recheck enumerates those names again to detect case mismatches on case-insensitive volumes.
3. Sources and bytecode must be regular, nonempty, allocated, singly linked, locally present, user-owned files without execute or special mode bits. Both must meet the 14-day cutoff. The fingerprint includes source metadata. The cache totals exclude the adjacent sources.
4. Only qualifying rows use `pythonBytecode`. Other Python observations retain `python`. Known environment paths such as `.venv` and `site-packages` remain inspection-only. Environment names cannot identify every custom environment.

Run the [optional CPython regeneration check](../Docs/Execution.md#testing) to exercise the C validator on real generated bytecode. The application itself never launches Python.

### Other results

The rest are inspection aids. Examples include Xcode indexes, build outputs and module caches, Cargo release and dependency outputs, Swift package builds, Maven targets, Gradle state and outputs, Node dependencies, Python environments and other build folders. The first recognized parent owns the row. Nested artifacts remain in its totals without becoming overlapping candidates.

## Boundaries

Directory descent uses descriptor-relative operations and refuses symlinks. On macOS the scanner disables dataless-file materialization and access-time updates on its worker thread, then restores prior settings. It skips common cloud roots, archives, packages, protected areas, other volumes and special files. These exclusions are conservative name and metadata checks. They do not identify every possible sync provider, custom package, ACL grant or active writer.

Read and search access can change between checks. A writable parent does not guarantee that a later Trash operation is permitted. Matching structure cannot establish that every file is disposable. Modification dates cannot establish that a build is idle. A metadata digest does not attest to file contents. The final native URL operation can still race another writer. Do not authorize moves in untrusted or actively changing locations. The proof experiment concerns policy logic only.

## Reproducible timing fixture

The optional [stress test](tests/stress.rs) creates a temporary tree, verifies totals, runs the Rust scanner and removes its own fixture. The default test command skips this larger run.

```sh
cargo test --locked --release --test stress -- --ignored --nocapture
```

The tree has 100,000 generated files across 1,100 folders, including 100 mock dependency caches. One file in ten contains 1 KiB of data. The others are extended to a logical 4 KiB without writing their contents.

| Rust release build on Apple M1 Pro, macOS 27.3 | First traversal after generation | Median of 20 subsequent traversals | p95 | Peak test-process RSS |
|---|---:|---:|---:|---:|
| afa2daf | 274 ms | 256 ms | 265 ms | 3.0 MiB |
| ae3dd55 | 239 ms | 216 ms | 221 ms | 3.0 MiB |

These are two observations on one machine with Rust 1.100.1. Generating the fixture warms filesystem caches. The times exclude fixture creation, JSON serialization, the Swift interface, optional file comparisons and cleanup. The difference between rows does not establish a performance improvement. Real projects with more directories, permissions, providers or shared files may take longer.

## Why Xcode indexes are inspection-only

A successful incremental build can leave the index absent or partial. Tidekeep shows the index and its location without offering to move it. This matters when source navigation or code completion is more valuable than the potential space savings.

The optional [Xcode probe](tests/xcode_index.py) creates a 13-file Swift command-line project importing SwiftUI and Foundation in a fresh temporary directory. It uses an explicit DerivedData path, disables signing and package updates, moves only the generated index aside, then builds the synthetic target three more times. It accepts no project path and never opens the Xcode GUI. To run it with a full Xcode installation selected, use

```sh
python3 tests/xcode_index.py
```

Two runs on Apple silicon with Xcode 27.0 beta (27A5209h) produced these observations under `Index.noindex/DataStore/v5`.

| Build stage | Source records | Object units | All index files | Allocated MiB |
|---|---:|---:|---:|---:|
| Initial | 13 | 13 | 2,071–2,073 | 24.41–26.91 |
| After setting the index aside, no source changes | 0 | 0 | 0 | 0 |
| Edited one Swift file | 1 | 1 | 1,181 | 13.15 |
| Clean rebuild | 13 | 13 | 2,071 | 24.41 |

Every build succeeded. The unchanged build left the index directory absent. Most of the files after the one-file edit belonged to dependencies, so a large directory alone was poor evidence of complete project coverage. The probe counts generated record and unit names, excluding hidden files. Sizes vary across runs and toolchains. It does not measure interactive Xcode behavior, other versions, third-party index stores or a running editor's response to removal.
