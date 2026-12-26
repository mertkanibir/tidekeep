<p align="center">
  <img src="Resources/Mark.png" width="112" alt="">
</p>

<h1 align="center">Tidekeep</h1>
<p align="center">Explore disk usage, protect active projects and review old build caches on your Mac.</p>
<p align="center"><b>macOS 15+ · SwiftUI · Rust · 0.3 preview</b></p>

<p align="center"><img src="Docs/Images/Harbor.gif" width="904" alt="A purple wave curls back to make room for the folders on a sample disk"></p>
<p align="center"><a href="Docs/Tidekeep.mp4">32-second tour</a> · <a href="Docs/Images/start.png">Light</a> · <a href="Docs/Images/starlight.png">Dark</a> · <a href="Docs/UsingTidekeep.md">User guide</a> · <a href="Docs/Packaging.md">Build and verify</a></p>

## 15-second demo

Choose two build caches on a sample disk and simulate moving 8.6 GB to the Trash.

https://github.com/user-attachments/assets/6ba6b6f2-7128-4bce-8925-a5c45ba7c037

Tidekeep scans a local folder you choose. Pick **Scan a folder**, drop one on the Dock icon or open it from Finder. **Try a sample** lets you explore a fictional disk and walk through a cleanup without reading a real project.

The wave curls to one side as your results open. Hover over a folder or use the arrow keys in Quick Open to see how much space an entry takes. Map, Files and Plan keep their place as you move between them. The [illustrated coast](Docs/Design.md) follows your Mac’s appearance. Choose **Light** for pink skies, **Dark** for moonlight or turn off **Animate the coast** for a still scene.

## Try it locally

You’ll need a Mac with the full Xcode toolchain, Swift 6 and a current stable Rust toolchain with Cargo. Packaging uses Python 3 for an offline report of the locked dependencies. The build uses your host architecture. Development and testing have focused on Apple Silicon.

```sh
git clone https://github.com/mertkanibir/tidekeep.git
cd tidekeep
make run
```

`make app` creates a locally signed, sandboxed build, a shortcut at `dist/Tidekeep.app` and a ZIP at `dist/Tidekeep.zip`. The signed product lives in a checkout-specific local build cache so a sync provider can’t attach Finder metadata during signing. This is an ad-hoc development signature. There is no notarized public binary. An [optional Finder disk image](Docs/Packaging.md#optional-finder-disk-image) can be built and checked against the ZIP.

## Take a tour

Press **⌘K** to find a page, a recognized cache or one of the largest files without another disk scan. Use the arrow keys and Return to open a result. Searching never changes your cleanup plan.

| Map | Caches |
| --- | --- |
| ![Treemap and corresponding folder list](Docs/Images/map.png) | ![Developer caches with protected checkout](Docs/Images/developer.png) |

1. **Choose a folder.** The overview shows disk capacity separately from the allocated size of the chosen folder. Open scan coverage for skipped paths and limitations.
2. **Explore.** Switch between a ring and a treemap. Follow folders to open deeper read-only views without changing the review plan. Files lists the largest 100 measured files. Explicit comparison can read same-length local files and compare their data forks byte by byte.
3. **Protect.** Pin the build caches you want to keep. Xcode, Swift, Node, Cargo, Maven, Gradle and Python results include inspection-only categories. Reveal an item in Finder for a closer look.
4. **Plan a target.** Choose a target allocation, a minimum age and the suggestion order. The [space planner](Docs/Planner.md) leaves your current choices in place. It only adds a cache when you check it.
5. **Review.** Start with an empty selection. Read the full paths and the rebuild impact. Stop active builds, then confirm the exact selection. The app rechecks the whole plan and each folder before its move.
6. **Inspect the receipt.** Local activity records show moves, skipped items, failures and unconfirmed outcomes. If an operation is interrupted, review it manually. The app never replays a pending request.

| Plan | Files |
| --- | --- |
| ![Space planner with an adjustable target and manual review](Docs/Images/planner.png) | ![Breakdown by file type with logical and allocated sizes](Docs/Images/large.png) |

## What can change on disk?

Only recognized Cargo `target/debug/incremental` and narrow CPython `__pycache__` layouts qualify for review. Python caches must have matching adjacent source files and pass [the supported CPython 3.9 or 3.15 format checks](Engine/README.md#cpython-bytecode). Unsupported, mixed and optimized variants stay in place. Both rules require at least 14 days without observed changes and explicit approval. Metadata cannot prove a file’s contents. An active build is not always detectable. Never use this preview on an untrusted workspace. A final race remains between the last identity check and macOS’s URL-based Trash operation. Keep backups.

Nothing is selected automatically. There is no permanent-delete fallback, privileged helper, background scanning or automatic Trash emptying. Moving an item to Trash usually leaves available space unchanged. Finder recovery depends on the item still being in Trash.

The app requests read/write access to user-selected folders. It keeps the current grant in memory. It stores local protection hashes, preferences and redacted 30-day receipts. No accounts, analytics, network entitlement or uploaded scans. A normal scan reads metadata. An explicitly requested comparison reads file data. Confirming Python cleanup also authorizes a local check of the selected .pyc files, with no source reads or Python execution. See [file filters and duplicates](Docs/Explorer.md), [scan boundaries](Engine/README.md), [comparison semantics](Docs/ContentComparison.md) and [cleanup and recovery](Docs/Execution.md).

## Engineering

| Component | Responsibility |
| --- | --- |
| [SwiftUI](Sources/Tidekeep) | Native controls, animated coastal illustration, storage visualizations and confirmations |
| [TideCore](Sources/TideCore) | Folder lifetimes, operation plans, local comparisons, SQLite receipts and Trash |
| [Rust](Engine) | Bounded metadata walk, link accounting, developer rules, cancellation and inventory checks over a small C ABI |
| [Rattle and AnTT](Verification) | Separate research model of the review decision with an exhaustive host-side comparison |

Open **Settings → Try the decision simulator** to toggle each of the 12 safety conditions without a real grant. The Mac app uses the Rust review predicate. The Rattle code is an experiment. The host tests cover all 65,536 evidence words and a deliberately broken pin rule. The real Rattle and AnTT build needs an x86-64 Linux AVX2 runner and has not been verified here. No formal correctness guarantee applies to the Mac app.

```sh
make check                         # Rust, Swift, model comparison, Clippy and formatting
python3 Scripts/ExecutionSmoke.py   # Optional signed sandbox test with a simulated mover
Scripts/gallery.sh                 # Render sample screenshots without scanning your files
Scripts/tour.sh                    # Optional 60 fps walkthrough with FFmpeg and libx264
python3 Scripts/CheckMotion.py     # Check the published walkthrough with FFmpeg and FFprobe
Scripts/release-check.sh --self-test   # Check the ZIP from make app and run rejection tests
```

On an Apple M1 Pro, [the Swift-to-Rust benchmark](Docs/Performance.md) measured a median of 275 ms and p95 of 329 ms over 20 warm scans of a generated 100,000-file tree. That includes decoding the report and excludes UI rendering.

The test suite uses disposable generated projects. The sandbox probe opens only its own generated folder. For benchmark details and interpretation of hard links, clones and file sizes, see the [engine notes](Engine/README.md).

Built by Mert Kanıbir.
