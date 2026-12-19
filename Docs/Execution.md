# Cleanup and recovery

Tidekeep scans user-selected local folders. A scan never approves changes. Tidekeep can move a reviewed Cargo incremental cache or a verified CPython bytecode cache to the system Trash. Xcode indexes, package dependencies and other discoveries are available for inspection.

## When a cache can be reviewed

Choose a project or a folder containing projects. A complete scan can offer two kinds of directories for review.

- **Cargo** requires workspace markers and a supported `target/debug/incremental` layout. Moving it can slow the next changed build.
- **CPython** requires a flat `__pycache__` containing only supported bytecode names for one Python version, either 3.9 or 3.15. Each file must have an exact, regular `.py` source beside the cache directory. Python may recompile those modules on the next import. Only the cache directory is a cleanup target. The source files stay in place.

Both kinds share these safeguards.

- The newest observed modification is at least 14 days old. This is a conservative filter. A timestamp cannot tell us whether a build is idle.
- The selected location and its descendants have the expected ownership, permissions and volume. Unaccounted links, unrecognized files and unreadable content block their candidate.
- No protected path overlaps the cache in either direction. Project names are display labels. Approval binds to the exact relative path, volume, object identity and inventory.
- Selecting a directory includes all its contents. An extra file inside a Python cache, including a `.py` file, blocks that entire directory.

The app never empties Trash, falls back to permanent deletion, invokes a shell cleanup command or tries to elevate its privileges.

## What Python verification reads

Ordinary scans read metadata only. **Confirming a Python cleanup authorizes Tidekeep to read the selected `.pyc` files** to check their format. It never reads the adjacent source contents for cleanup, imports the project or starts Python. Source identities, sizes and timestamps are part of the review, so changing a source can invalidate the plan even if the cache directory is untouched.

The check accepts a limited set of timestamp-based CPython records. It verifies the version, source name, timestamp, size and complete supported record structure. A file can pass the name and metadata checks at scan time and still fail verification. That stops the batch before the first move. Unsupported formats, recognized virtual environments and caches with unknown content require inspection in Finder. See the [engine limits](../Engine/README.md#cpython-bytecode).

## What happens after confirmation

1. `CleanupPlan` captures only the selected rows, in order, plus the location identity and the caller’s revision. Duplicate or overlapping targets, a changed inventory, missing approval and arithmetic overflow block the plan. Approval expires after five minutes and all copies share one use.
2. `CleanupExecutor` serializes work. A local advisory lease prevents other Tidekeep windows and processes using the same journal from interleaving batches or clearing active receipts.
3. A fresh scan and native checks must pass for **every** approved item before the first move. Before reading each selected Python cache, the executor checks that approval is still current and that the grant and pins are unchanged. A changed item stops the batch and requires a new review. Nothing is substituted.
4. Each item gets a new scan of the location and comparison of the remaining selection. The executor commits an uncertain intent to the journal, checks the revision again, and reopens the approved path one component at a time without following links. It checks the applicable project or environment markers, current ownership and the final directory identity.
5. A 12-bit evidence word goes through the Rust review gate. After this gate a focused Rust pass reopens the ancestors, rechecks the marker files and compares the cache inventory against the approved fingerprint. For Python this repeats the bytecode checks and rechecks adjacent source metadata. This catches changes during a longer scan. The only mutation API is Foundation’s `FileManager.trashItem`.
6. The executor checks the reported destination where accessible, records the outcome and stops on the first error or uncertainty. Cancellation stops the next move. A move already handed to macOS may finish.

The UI must disclose the bytecode read before the user confirms a Python selection and keep its grant active throughout execution. It must supply fresh scanner results and change its revision on every selection, pin, grant or policy edit. The tests replace the final Trash call with an injected result.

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

This design is for local development folders controlled by the user. The metadata inventory cannot prove file contents or guarantee that a process is idle. A matching CPython record cannot prove its origin or that its source is still importable. A descriptor-relative check cannot atomically bind Foundation’s subsequent URL-based operation. There is a race between the last observation and the move. Close active builds, Python processes and editors that may write to the project. Avoid cleanup in locations writable by an untrusted party.

The experimental proof model concerns the policy inputs. It cannot verify the inventory, compiler, operating system, application state or actual move.

## Testing

Run `make test` on a development Mac. The execution suites use newly generated projects in temporary folders, the Rust scanner, native identity checks, isolated receipt stores and synthetic move outcomes. They never send test items to the real Trash. Test cases include same-name path changes, symlink substitutions, stale revisions, journal failures, operation cancellation, pending intents, overlapping selections and competing windows.

The Swift tests create temporary projects with bytecode recorded from CPython 3.9.6 and 3.15.2. The injected mover relocates only verified cache directories into private test folders and checks that the source files stay in place. Tests also cover malformed bytecode, edits with restored dates, newly inserted files, symlinks, environment changes and a mixed Cargo and Python batch.

The [optional Python regeneration test](../Engine/tests/bytecode.rs) compiles three related modules with CPython 3.9 or 3.15, checks the C validator, sets the cache aside in the same temporary project and imports the modules again. It verifies that the original approval fails, the new cache is initially too recent and both hash-based and optimized variants block the folder. The command defaults to `python3`. Set `TIDEKEEP_TEST_PYTHON` to choose another installed interpreter.

```sh
cargo test --locked --manifest-path Engine/Cargo.toml --test bytecode -- --include-ignored --nocapture
```

### Opt-in sandbox smoke test

Run `python3 Scripts/ExecutionSmoke.py` from a logged-in macOS desktop with the development tools installed. The script builds a temporary background app, applies the same sandbox entitlements as Tidekeep and asks Launch Services to open one new empty folder. It takes no path arguments. The signed probe verifies the grant, generates a synthetic workspace, runs live scanning and all approval checks, then checks its private receipt. Its injected mover leaves the cache in place. The temporary workspace is removed when the probe exits.

A passing run ends with `PASS`. This covers the Open Document grant route. Tidekeep uses a folder picker, which should also be tested interactively on each supported OS. The script never touches Trash.
