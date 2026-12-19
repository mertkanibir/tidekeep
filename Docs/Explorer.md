# Large files and duplicates

Open **Large files** after a scan, or choose **Try a sample** to explore synthetic data. The two views share a scan. Browsing, searching and changing views use metadata already in memory. Only a separate confirmation in **Duplicates** can start a content comparison.

## Browse

The scanner returns up to 100 files with the most allocated space. A partial scan may omit files. Hard links count once. A file outside this list stays outside it when you change the order or size measure.

- **Allocated** measures space attributed to the file on disk. APFS copies can share blocks, so the sum does not predict free space.
- **Logical** measures the length of the file data. Sparse files and compression can make this very different from allocation.
- The chart groups the entire list by filename extension. The selected measure controls the chart, the minimum size and both size orders. Selecting a type filters the rows. The count and both subtotals above the rows reflect the active filters.
- Search matches filenames and folders anywhere in the displayed full path. Select **Name** for natural filename order or **Newest first** for modification time. Unknown dates sort last.
- Expand a row to select its full path, inspect exact byte counts and see its share of the full list. Filter to the containing folder to include its descendants. Move up one level or choose **All folders** to widen the view.
- **Clear filters** keeps the size measure and sort order. Revealing a real item in Finder uses its original scan-relative path.

For example, open the sample, select **Video**, then filter to the folder containing `Render.mov`. Two of the three listed videos are inside `Northern Lights`. Clear the filters to return to all eight examples.

## Duplicates

The comparison covers the full capped list, including rows hidden in Browse. Equal logical lengths are only a clue. Confirming the comparison lets Tidekeep read eligible local files and check their data byte by byte. A match applies at the time of the check. Metadata, resource forks and the purpose of each copy may differ. No group selects a file for cleanup.

If no two listed files share a nonzero logical size, the metadata already rules out eligible pairs. Otherwise, use **Compare contents…** to review the exact scope first. You can stop a comparison in progress.

Search for any member’s path to find a group, then expand it to see every member, including those outside the search. Order groups by logical size per file or by file count. The allocated size is listed separately for each path.

After a comparison finds matches, **Matches only** appears in Browse. Expand a matched file and choose **View matching group** to open the group directly. This link requires the original scan record, including its exact path spelling and file identity. **Show all groups** returns to the full result.

See [Comparing large files](ContentComparison.md) for the identity checks, skipped and unpaired counts, and cancellation behavior. A fresh scan clears earlier results.

The sample shows two fictional groups, separate from the eight Browse examples. They illustrate the review interface without opening files, requesting a folder grant or running a comparison. Finder actions are unavailable in the sample.

## Verification

With the local engine built, run the generated-fixture tests from the repository root.

```sh
Scripts/swift.sh test --filter ExplorerTests
Scripts/swift.sh test --filter ContentComparisonTests
```
