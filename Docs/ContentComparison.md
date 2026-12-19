# Comparing large files

The folder scan reads metadata. Comparing content is a separate, explicit action. It uses only the first 100 large-file rows from the selected scan. A result applies to those rows at the time of comparison. A match elsewhere in the folder may be missing.

A group means that the ordinary file contents, also called the **data fork**, were equal byte for byte when read. Two files may have different resource forks, extended attributes, Finder tags, permissions, histories, or roles in a project. Shared APFS storage can also make one file's logical size a poor estimate of recoverable space. Comparison results never select items for cleanup or authorize file operations.

## What the app reads

1. The caller holds the folder grant until the comparison returns. A background worker disables materializing dataless files on its own thread. If the system does not confirm that setting, the comparison stops before reading files.
2. The worker checks the original folder's volume and identity. It rejects malformed relative paths, known cloud locations, missing timestamps and ambiguous identities. A file with no other candidate of the same logical length requires no content read.
3. For each remaining path it walks from the selected directory using no-follow file descriptors. It checks the device, entry type and placeholder flag before and after opening. Only singly linked regular files matching the scanned identity, length, modification time and change time qualify.
4. CryptoKit SHA-256 narrows the candidates. For rows sharing a length and digest, the worker rereads the files and checks every byte against one member of the group. Two 512 KiB buffers serve files of any length. The progress callback counts attempted hashes. The final byte checks can take longer.
5. The worker rechecks matches by name and identity before returning. A read failure, change or disagreement invalidates that provisional group. The app discards digests after the operation. Cancellation checks run between reads, and the worker closes its descriptors before the task returns.

There is no filesystem snapshot or exclusive lock. A file can change again immediately after a check. Rescan and compare again if the folder has changed.

## Counts

- **Considered** counts the input rows, capped at 100.
- **Unpaired** counts eligible rows whose length has no eligible peer. These rows are left unread.
- **Skipped** includes unsupported, changed or inaccessible files and any inconclusive group.
- **Compared** counts successfully hashed rows after those exclusions. Only byte-confirmed matches appear in groups.

Run the generated-fixture tests after building the Rust library.

```sh
./Scripts/swift.sh test --filter ContentComparisonTests
```

They cover same-size mismatches across multiple read blocks, changes after hashing, hard links, directory substitutions, special files, missing identity information, cancellation and the input cap. Synthetic provider-like paths test the path exclusions and the worker checks its active system policy. Real cloud-provider behavior still needs separate validation.
