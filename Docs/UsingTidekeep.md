# Using Tidekeep

For an offline version of the main instructions, open **Help → Tidekeep Guide**. Start with **Try a sample**. The sample has its own invented disk, projects, pins and matching file examples. You can follow the entire review without giving Tidekeep access to a folder.

![First launch with the sample capacity figure](Images/start.png)

At launch the number on the wave shows available disk space. When you open a folder, the wave moves left and shows that folder’s measured size. Use the five tabs along the top to explore it. The search in each tool, map position, draft target and review selection stay in place as you switch tools within a scan. The bottom bar shows how much is available for review or how much you selected. In a folder with no build caches, it offers Files or Map. During an inspection it keeps the available actions in view even if you scroll through a long path.

In **Settings** choose System, Light or Dark. Light has a pink sky and a warm shoreline. Dark adds moonlight and stars. Turn off **Animate the coast** for a still background. Tidekeep respects Reduce Motion and pauses the water while inactive, hidden or in Low Power Mode.

![The same workspace after dark](Images/night.png)

## Walk through a change during review

1. Open **Caches**. Look for two projects named Orbit. The Work checkout is pinned. Only Archive/Orbit is eligible.
2. Select Harbor and Archive/Orbit. The total is 8.6 GB of estimated allocation.
3. Open **Review**, check both paths and choose **Review sample**. Turn on **Simulate a build starting in Orbit after approval** and run the simulation.
4. Activity shows zero moves. The archive cache changed, so the original approval is gone. Harbor remains available for a new review.
5. Return to **Caches** and select Harbor alone. A successful simulation updates the overview. It does not grant any access or create a persistent receipt.

Use the refresh arrow to reset the sample. Close it with the × beside the arrow or press ⇧⌘W. The full coastline returns and the reading switches to available space on your Mac.

![The simulated build changed a reviewed cache, stopping both moves](Images/changed.png)

## Choose a real folder

Choose **Scan a folder** or press **⌘O**. Select one local folder that contains a project. **Downloads** and **Xcode** suggest starting locations in the macOS picker. Confirm the selected path in the picker. If the suggested folder is unavailable, navigate to the actual location. Dropping a folder inside the window offers it to the picker. Dropping it on the app’s Dock icon uses the macOS file-open grant.

A scan reads file names and metadata. The build is sandboxed with permission to read and write explicitly selected files. Scanning alone does not move them. The app does not request Full Disk Access. Prefer a specific project folder to a whole library or home folder. Some paths are always excluded, including common cloud and backup locations.

**Close folder** forgets the current scan, its comparison, selected rows and temporary paths. Background reads stop at a cancellation boundary. The session holds its access until all borrowers finish. No bookmark reopens that folder on the next launch.

## Find what is taking space

- **Overview** shows the selected folder’s allocation on the wave and the available space on its disk below. The colored folders and bars match the entries in Map. Point to a row to preview that entry’s size, or click a folder to open it on the map. Choose the information button for skipped and unreadable entries. Press **⌘R** after a build and compare the two latest scans in memory. A folder missing from a capped list may simply have fallen below the display cutoff.
- **Map** shows both a ring and treemap. Use a chevron or named folder row to open contents. Follow the breadcrumb trail or go Back to return. A deeper measurement rechecks the observed path. It cannot authorize any cleanup or replace the original inventory. The sample uses preloaded entries only.
- **Files** lists up to 100 files ranked by allocated space. Filter by type, size, name or folder. Logical length can differ from allocated space. **Duplicates** asks before comparing local file contents, including same-length files hidden by filters. Equal data can have different metadata, resource forks or purposes. Use Finder to inspect them. [More on comparisons](Explorer.md).
- **Caches** lists detected build and dependency folders. Open a row for its full path, most recent write, recognized layout and likely rebuild impact. **Inspect** means it won’t enter a cleanup plan.
- **Plan** previews how a target could be met. Choose the fewest folders or prefer older or smaller caches. A stricter age threshold affects suggestions only. No goal checks a box automatically. [Planner examples](Planner.md).

![Different sizes and file categories in the sample](Images/large.png)

## Inspect a cache

Choose a row to see its exact path and the effect of rebuilding it. A checkmark adds that cache to the review. Clearing the checkmark removes it. The review bar shows the total across tools, including entries hidden by a filter.

![A cache inspection keeps the current folder and selection in view](Images/inspect.png)

## Keep a checkout protected

Pin a cache from **Caches** or its details. Open the pin icon at the top to see protected items. A pinned item leaves the selection. Existing pins still apply if you scan a narrower folder. A lock marks inherited protection. Return to the enclosing location to remove its pin. If a pinned cache was renamed and a new one appeared at its former path, unpinning one preserves protection for the other.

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
| ⌘1 through ⌘8 | Overview, Map, Files, Caches, Plan, Review, Protected, Activity |
| ⌘[ | Return one level in the storage map |
| ⌘/ | Open the offline guide |
| ⌘, | Settings, appearance, coast animation and the optional menu bar |
| Escape | Go back in a panel, cancel confirmation or stop an active operation |

For example, type **Orbit** in Quick Open to distinguish the two sample checkouts. The pinned checkout can still be inspected. Choose the PDF to open **Files** with a matching search. The number on the wave follows the highlighted match as you use the arrow keys. Opening a cache shows it in place. Back returns to the same search and keyboard selection.

![Quick Open results for Orbit](Images/quick-open.png)

## Try the decision simulator

Go to **Settings → Try the decision simulator**. Toggle a pin and a changed inventory. The first missing condition appears above the grid. Fix the pin and the changed inventory becomes the next reason to stop. This is an isolated demonstration of the Rust policy used by the app. It has no access to a live plan. The [Rattle research model](../Verification/README.md) describes the same decision separately.

![An example inventory change in the simulator](Images/simulator.png)
