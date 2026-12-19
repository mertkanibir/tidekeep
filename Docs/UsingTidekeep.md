# Using Tidekeep

For an offline version of the main instructions, open **Help → Tidekeep Guide**. Start with **Try a sample**. The sample has its own invented disk, projects, pins and matching file examples. You can follow the entire review without giving Tidekeep access to a folder.

![First launch with the sample capacity figure](Images/start.png)

## Walk through a change during review

1. Open **Developer**. Look for two projects named Orbit. The Work checkout is pinned. Only Archive/Orbit is eligible.
2. Select Harbor and Archive/Orbit. The total is 8.6 GB of estimated allocation.
3. Open **Review**, check both paths and choose **Review sample**. Turn on **Simulate a build starting in Orbit after approval** and run the simulation.
4. Activity shows zero moves. The archive cache changed, so the original approval is gone. Harbor remains available for a new review.
5. Return to Developer and select Harbor alone. A successful simulation updates the overview. It does not grant any access or create a persistent receipt.

Use the refresh button to reset the sample. Close the sample with the × beside its name in the sidebar.

![The simulated build changed a reviewed cache, stopping both moves](Images/changed.png)

## Choose a real folder

Choose **Scan folder** or press **⌘O**. Select one local folder that contains a project. **Explore Downloads** and **Inspect Xcode** suggest starting locations in the macOS picker. Confirm the selected path in the picker. If the suggested folder is unavailable, navigate to the actual location. Dropping a folder inside the window offers it to the picker. Dropping it on the app’s Dock icon uses the macOS file-open grant.

A scan reads file names and metadata. The build is sandboxed with permission to read and write explicitly selected files. Scanning alone does not move them. The app does not request Full Disk Access. Prefer a specific project folder to a whole library or home folder. Some paths are always excluded, including common cloud and backup locations.

**Close folder** forgets the current scan, its comparison, selected rows and temporary paths. Background reads stop at a cancellation boundary. The session holds its access until all borrowers finish. No bookmark reopens that folder on the next launch.

## Find what is taking space

- **Overview** shows the macOS volume reading above the selected folder’s measured totals. Choose the information button for skipped and unreadable entries. Press **⌘R** after a build and compare the two latest scans in memory. A folder missing from a capped list may simply have fallen below the display cutoff.
- **Storage map** shows both a ring and treemap. Use a chevron or named folder row to open contents. Follow the breadcrumb trail or go Back to return. A deeper measurement rechecks the observed path. It cannot authorize any cleanup or replace the original inventory. The sample uses preloaded entries only.
- **Large files** lists up to 100 files ranked by allocated space. Filter by type, size, name or folder. Logical length can differ from allocated space. **Duplicates** asks before comparing local file contents, including same-length files hidden by filters. Equal data can have different metadata, resource forks or purposes. Use Finder to inspect them. [More on comparisons](Explorer.md).
- **Developer** lists detected build and dependency folders. Open a row for its full path, most recent write, recognized layout and likely rebuild impact. **Inspect** means it won’t enter a cleanup plan.
- **Space planner** previews how a target could be met. Choose the fewest folders or prefer older or smaller caches. A stricter age threshold affects suggestions only. No goal checks a box automatically. [Planner examples](Planner.md).

![Different sizes and file categories in the sample](Images/large.png)

## Keep a checkout protected

Pin a cache from its Developer row or details sheet. A pinned item leaves the selection. Existing pins still apply if you scan a narrower folder. A lock marks inherited protection. Return to the enclosing location to remove its pin. If a pinned cache was renamed and a new one appeared at its former path, unpinning one preserves protection for the other.

Only local digests of paths and file identities are stored, along with a revision. Hashes are not encryption. Ancestors outside a newly granted folder can be checked by path spelling only. Tidekeep cannot follow a renamed ancestor that is entirely outside the grant. If the app can’t verify the pin file, it disables cleanup.

## Review and recover

The preview considers only the [narrow Cargo and CPython rules](Execution.md). Build and import activity can race observations. Stop those tasks before confirming. Inspect the entire cache, including anything you saved manually, and keep backups. Skip cleanup in an untrusted checkout.

A real confirmation binds a five-minute approval to an exact list. It lets the app check each approved Python cache by reading its bytecode without executing Python or opening the adjacent source data. A missing fact, unsupported format or changed inventory stops the plan. Each whole approved directory moves to the macOS Trash. The app never empties Trash.

**Stop remaining moves** prevents new moves once cancellation reaches the executor. A system move already in progress may finish. Check **Activity**. Current paths are shown temporarily with outcomes. Saved receipts omit paths and names and expire after 30 days. Check an uncertain result in Finder before trying again.

If you need a folder back, open the Trash in Finder. Verify the original location. Choose **Put Back** when available. If the original path already exists, move the recovered folder to a separate location to avoid overwriting new data. Emptying Trash can remove recovery options. Free space usually does not increase immediately after moving files.

## Shortcuts

| Shortcut | Action |
| --- | --- |
| ⌘O | Choose a folder |
| ⌘R | Rescan the current real folder |
| ⇧⌘W | Close the current folder |
| ⌘K | Search pages, detected caches and the largest files already scanned |
| ⌘1 through ⌘8 | Open a page in sidebar order |
| ⌘[ | Return one level in the storage map |
| ⌘/ | Open the offline guide |
| ⌘, | Settings, appearance, harbor motion and optional menu bar |
| Escape | Cancel the active sheet or stop a running operation when available |

For example, type **Orbit** in Quick Open to distinguish the two sample checkouts. The pinned checkout can still be inspected. Choose the PDF to switch to Large files with a matching search.

![Quick Open results for Orbit](Images/quick-open.png)

## Try the decision simulator

Go to **Settings → Try the decision simulator**. Toggle a pin and a changed inventory. The first missing condition appears above the grid. Fix the pin and the changed inventory becomes the next reason to stop. This is an isolated demonstration of the Rust policy used by the app. It has no access to a live plan. The [Rattle research model](../Verification/README.md) describes the same decision separately.

![An example inventory change in the simulator](Images/simulator.png)
