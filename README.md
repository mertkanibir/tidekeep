<p align="center">
  <img src="Resources/Mark.png" width="112" alt="">
</p>

<h1 align="center">Tidekeep</h1>
<p align="center">Explore disk usage, protect active projects and review old build caches on your Mac.</p>
<p align="center"><b>macOS 15+ · SwiftUI · Rust · Preview</b></p>

![Tidekeep showing the sample workspace in light mode](Docs/Images/overview.png)

Tidekeep scans one local folder you choose. Start with **Try a sample** to walk through a review without reading a real project. Compare before and after a rescan, or enable a menu bar capacity view in Settings. The harbor follows the Mac’s appearance. Its light, waves, boat and gulls move while the window is active. You can switch off motion in Settings.

## Try it locally

You’ll need a Mac with the full Xcode toolchain, Swift 6 and a current stable Rust toolchain with Cargo. The build uses your host architecture. Development and testing have focused on Apple Silicon.

```sh
git clone https://github.com/mertkanibir/tidekeep.git
cd tidekeep
make run
```

`make app` creates a locally signed, sandboxed build, a shortcut at `dist/Tidekeep.app` and a ZIP at `dist/Tidekeep.zip`. The signed product lives in a checkout-specific local build cache so a sync provider can’t attach Finder metadata during signing. This is an ad-hoc development signature. There is no notarized public binary.

## Take a tour

| Storage map | Developer |
| --- | --- |
| ![Interactive ring with folder breakdown](Docs/Images/map.png) | ![Developer caches with protected checkout](Docs/Images/developer.png) |

1. **Choose a folder.** The overview shows disk capacity separately from the allocated size of the chosen folder. Open scan coverage for skipped paths and limitations.
2. **Explore.** Switch between a ring and a treemap. Select a folder to drill down. Large Files lists the largest 100 measured files. Explicit comparison can read same-length local files and compare their data forks byte by byte.
3. **Protect.** Pin the build caches you want to keep. Xcode, Swift, Node, Cargo, Maven, Gradle and Python results include inspection-only categories. Reveal an item in Finder for a closer look.
4. **Review.** Start with an empty selection. Read the full paths and the rebuild impact. Stop active builds, then confirm the exact selection. The app rechecks the whole plan and each folder before its move.
5. **Inspect the receipt.** Local activity records show moves, skipped items, failures and unconfirmed outcomes. If an operation is interrupted, review it manually. The app never replays a pending request.

## What can change on disk?

Only recognized Cargo `target/debug/incremental` and narrow CPython `__pycache__` layouts qualify for review. Python caches must have matching adjacent source files and pass [the supported CPython 3.9 or 3.15 format checks](Engine/README.md#cpython-bytecode). Unsupported, mixed and optimized variants stay in place. Both rules require at least 14 days without observed changes and explicit approval. Metadata cannot prove a file’s contents. An active build is not always detectable. Never use this preview on an untrusted workspace. A final race remains between the last identity check and macOS’s URL-based Trash operation. Keep backups.

Nothing is selected automatically. There is no permanent-delete fallback, privileged helper, background scanning or automatic Trash emptying. Moving an item to Trash usually leaves available space unchanged. Finder recovery depends on the item still being in Trash.

The app requests read/write access to user-selected folders. It keeps the current grant in memory. It stores local protection hashes, preferences and redacted 30-day receipts. No accounts, analytics, network entitlement or uploaded scans. A normal scan reads metadata. An explicitly requested comparison reads file data. Confirming Python cleanup also authorizes a local check of the selected .pyc files, with no source reads or Python execution. See [scan boundaries](Engine/README.md), [comparison semantics](Docs/ContentComparison.md) and [cleanup and recovery](Docs/Execution.md).

## Engineering

| Component | Responsibility |
| --- | --- |
| [SwiftUI](Sources/Tidekeep) | Native window, animated harbor, navigation, storage visualizations and confirmations |
| [TideCore](Sources/TideCore) | Folder lifetimes, operation plans, local comparisons, SQLite receipts and Trash |
| [Rust](Engine) | Bounded metadata walk, link accounting, developer rules, cancellation and inventory checks over a small C ABI |
| [Rattle and AnTT](Verification) | Separate research model of the review decision with an exhaustive host-side comparison |

The Mac app uses the Rust review predicate. The Rattle code is an experiment. The host tests cover all 65,536 evidence words and a deliberately broken pin rule. The real Rattle and AnTT build needs an x86-64 Linux AVX2 runner and has not been verified here. No formal correctness guarantee applies to the Mac app.

```sh
make check                         # Rust, Swift, model comparison, Clippy and formatting
python3 Scripts/ExecutionSmoke.py   # Optional signed sandbox test with a simulated mover
Scripts/gallery.sh                 # Render sample screenshots without scanning your files
```

The test suite uses disposable generated projects. The sandbox probe opens only its own generated folder. For benchmark details and interpretation of hard links, clones and file sizes, see the [engine notes](Engine/README.md).

Built by Mert Kanıbir.
