# Cleanup and recovery

Tidekeep scans user-selected local folders. A scan never approves changes. You can review supported Cargo incremental caches and CPython bytecode caches for a move to the system Trash. Xcode indexes, Python environments, package dependencies and other discoveries remain available for inspection.

## When a cache can be reviewed

- A complete scan must recognize one of the two layouts below. Choose the project folder or a containing folder so Tidekeep can inspect the evidence outside the cache.
- The newest observed cache modification must be at least 14 days old. For CPython, every matching source file must also meet that cutoff. A timestamp cannot tell us whether a project is idle.
- The selected location and its descendants have the expected ownership, permissions and volume. Unaccounted links, unrecognized files and unreadable content block their candidate.
- No protected path overlaps the cache in either direction. Project names are display labels. Approval binds to the exact relative path, volume, object identity and inventory.
- Selecting a directory includes all its contents.

**Cargo incremental builds.** Tidekeep checks the workspace manifest, generated target markers and the sessions in `target/debug/incremental`. Moving the cache can make the next changed build slower.

**CPython bytecode.** Tidekeep checks a flat `__pycache__` folder. Every entry must look like a supported CPython 3.8–3.15 file, such as `atlas.cpython-313.pyc` or `atlas.cpython-313.opt-2.pyc`. Each needs an exact, readable, nonempty source file such as `atlas.py` alongside the cache. A missing source, an empty package initializer, a link, a subfolder, a temporary write or an unfamiliar file keeps the entire folder inspection-only. Only the cache is selected and counted. CPython can regenerate bytecode on a later import when writing caches is enabled and permitted. That import may take longer.

The app never empties Trash, falls back to permanent deletion, invokes a shell cleanup command or tries to elevate its privileges.

## What happens after confirmation

1. `CleanupPlan` captures only the selected rows, in order, plus the location identity and the caller’s revision. Duplicate or overlapping targets, a changed inventory, missing approval and arithmetic overflow block the plan. Approval expires after five minutes and all copies share one use.
2. `CleanupExecutor` serializes work. A local advisory lease prevents other Tidekeep windows and processes using the same journal from interleaving batches or clearing active receipts.
3. A fresh scan and native checks must pass for **every** approved item before the first move. A changed item stops the batch and requires a new review. Nothing is substituted.
4. Each item gets a new scan of the location and comparison of the remaining selection. The executor commits an uncertain intent to the journal, checks the revision again, and reopens the approved path one component at a time without following links. It checks current ownership and the final directory identity. Cargo needs its project markers. CPython needs the same adjacent sources that were present at approval.
5. A 12-bit evidence word goes through the Rust review gate. After this gate a focused Rust pass reopens the ancestors, rechecks the Cargo markers or Python sources and compares the cache inventory against the approved fingerprint. Replacing a Python source can invalidate the plan even when the cache itself is untouched. The only mutation API for caches is Foundation’s `FileManager.trashItem`.
6. The executor checks the reported destination where accessible, records the outcome and stops on the first error or uncertainty. Cancellation stops the next move. A move already handed to macOS may finish.

The UI must keep its grant active throughout execution. It must supply fresh scanner results and change its revision on every selection, pin, grant or policy edit. The tests replace the final Trash call with an injected result.

## Reading Activity

| State | Meaning |
|---|---|
| Moved | macOS reported success, and Tidekeep matched the destination identity. |
| Skipped | No move was attempted for this item. Review the reason and rescan. |
| Failed | macOS reported a problem and the original object still matched at its source. |
| Uncertain | A move or its journal update was interrupted, or the destination could not be confirmed. Inspect both the original folder and Trash before trying anything else. |

The receipt contains an operation ID, date, selection offsets, cache types, estimated allocations, states and fixed explanations. It omits paths, user names and project labels. Receipt data stays in a private local SQLite database under Application Support. History covers the last 30 days. Older receipts are pruned when the journal opens. Clearing history does not affect Trash or undo a move.

A crash never triggers automatic replay. An intent without a confirmed outcome remains uncertain, and later items stay skipped. If a batch stops partway through, earlier successful moves remain in Trash.

## Recovering a cache

Open Trash in Finder and identify the folder using its original location and date. If the original path is free and Finder offers **Put Back**, use that action. If a build already recreated the folder, stop the build and move the old folder to a different location for inspection. Avoid overwriting the new cache. Emptying Trash can make recovery impossible.

Moving to Trash usually leaves the allocation on the same volume. Shared data, hard links and snapshots can also affect available capacity. The size on a receipt describes the selected allocation and should not be interpreted as freed space.

## Limits

This design is for local development folders controlled by the user. The scanner does not read Python source or bytecode contents. A matching name and metadata cannot establish that a file contains valid bytecode or that the source will reproduce the same program. A descriptor-relative check cannot atomically bind Foundation’s subsequent URL-based operation. There is a race between the last observation and the move. Close active builds, Python processes and editors that may write to the project. Avoid cleanup in locations writable by an untrusted party.

The experimental proof model concerns the policy inputs. It cannot verify the inventory, compiler, operating system, application state or actual move.

## Testing

Run `make test` on a development Mac. The execution suites use newly generated projects in temporary folders, the Rust scanner, native identity checks, isolated receipt stores and synthetic move outcomes. They never send test items to the real Trash. Test cases include same-name path changes, symlink substitutions, stale revisions, journal failures, operation cancellation, pending intents, overlapping selections and competing windows.

The [CPython fixture](../Engine/tests/bytecode.rs) also has an opt-in check with a locally installed CPython 3.8–3.15. It compiles a generated module at three optimization levels, ages the fixtures, checks eligibility and moves the cache aside inside its temporary project. Importing the same module must recreate the default cache and the old approval must fail.

```sh
cargo test --locked --manifest-path Engine/Cargo.toml --test bytecode -- --include-ignored --nocapture
```

### Opt-in sandbox smoke test

Run `python3 Scripts/ExecutionSmoke.py` from a logged-in macOS desktop with the development tools installed. The script builds a temporary background app, applies the same sandbox entitlements as Tidekeep and asks Launch Services to open one new empty folder. It takes no path arguments. The signed probe verifies the grant, generates a synthetic workspace, runs live scanning and all approval checks, then checks its private receipt. Its injected mover leaves the cache in place. The temporary workspace is removed when the probe exits.

A passing run ends with `PASS`. This covers the Open Document grant route. Tidekeep uses a folder picker, which should also be tested interactively on each supported OS. The script never touches Trash.
