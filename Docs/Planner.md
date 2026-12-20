# Space planner

Set a target for the **estimated allocation to move to Trash**. The planner reads the current scan and the existing selection. Moving files to Trash usually leaves free space unchanged. The disk reading is the free capacity recorded at scan time. Shared blocks and snapshots can also affect available space.

## Try it with the sample

Choose **Try a sample** and open **Plan**. With the initial sample selection empty, try each preset.

| Target | Suggested caches | Estimated allocation | Result |
| --- | --- | ---: | --- |
| 2 GB | Archive/Orbit | 2.4 GB | 400 MB over |
| 5 GB | Harbor | 6.2 GB | 1.2 GB over |
| 8 GB | Harbor and Archive/Orbit | 8.6 GB | 600 MB over |
| 10 GB | Harbor and Archive/Orbit | 8.6 GB | 1.4 GB short |

The free-space reading stays at 164.2 GB. Work/Orbit is a different, protected cache. At 8 GB, check Harbor, then lower the target to 2 GB. Harbor stays checked and the extra suggestion disappears. Choose **Review** to see the full path. The sample simulates any separately confirmed move.

## Reading the plan

- The dot below the number marks your target. The solid peach line measures checked caches, and dashes preview additional suggestions. The line can extend past the dot because each cache moves as a whole folder.
- **Custom** accepts decimal units from bytes to exabytes. For example, 1.25 GB is 1,250,000,000 bytes. Use your locale’s decimal separator and omit thousands separators. The planner compares whole bytes before rounding the display. **Reset** restores the default target for the current inventory.
- **Plan** shows the selection and suggestions. **Eligible** also shows other caches you can check instead. Open a row to inspect its path and pin controls. Pinning a selected cache removes it from the selection.
- Only checked caches carry into Review. The planner never starts a scan in the background, changes a selection to meet a target, or moves a file. The workspace keeps the target and selection when you switch tools within the same scan. A new scan starts a fresh plan.

## How suggestions work

The planner needs a complete scan and an available review workflow. Only supported, unprotected Cargo incremental or CPython bytecode caches unchanged for at least 14 days can contribute. It checks for ambiguous identities, overlapping paths and invalid sizes. Protected paths also exclude their ancestors and descendants. A stale selection or an overflowing total blocks the handoff.

Existing choices always count first and stay selected across filter changes. The age filter narrows new suggestions without relaxing the minimum of 14 days. Oldest first prioritizes the earliest last write. Smallest first suggests lower allocations first. Suggestions stop at the app’s current batch limit, up to 16 caches.

To minimize the number of additional folders, the planner takes the largest remaining cache while no single cache can fill the gap. It then chooses the smallest sufficient last cache. Equal sizes favor older caches, then path order. This method can leave more excess bytes than another combination of the same length. If every eligible cache together falls short, the planner shows the difference.

The preview grants no approval. [Review and recovery](Execution.md) describes confirmation, rechecks and the limits of moving files to Trash.

## Verification

Run `Scripts/swift.sh test --filter PlannerTests` after building the Rust library. The tests exercise the sample, a generated Cargo project, eligibility and pin changes, integer limits, localized custom targets, and the minimum additional count against exhaustive subsets. They never move a cache to Trash.
