#ifndef TIDE_ENGINE_H
#define TIDE_ENGINE_H
#include <stdbool.h>
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif

/* Called synchronously on the scanning thread, including at the start.
 * Return false to cancel. Context is never retained by the engine.
 * Bytes count observed allocated blocks, not projected savings. */
typedef bool (*TideProgress)(uint64_t entries, uint64_t bytes, void *context);

/* Pass an absolute UTF-8 directory path, or receive an error report.
 * The progress callback and context may be NULL. All arguments are borrowed.
 * Returns a UTF-8 JSON ScanReport to release once with tide_free. */
char *tide_scan(const char *absolute_path, TideProgress progress, void *context);
/* Require the opened folder to match the observed identity before walking.
 * Same synchronous callback, error and ownership contract as tide_scan. */
char *tide_scan_folder(const char *absolute_path, uint64_t expected_device,
                       uint64_t expected_inode, TideProgress progress, void *context);
void tide_free(char *json);

/* Recheck a reviewed Cargo or CPython cache against its scan fingerprint.
 * Requires a fresh full scan and explicit approval. Python validation reads
 * the selected .pyc files after matching metadata. It never reads .py data.
 * False on mismatch, failure, or unsupported scope. Never moves files. */
bool tide_validate(const char *absolute_root, const char *relative_path,
                   const char *expected_fingerprint);

/* Pure model only. A zero result is not authority to move a file. */
uint16_t tide_review_gate_v1(uint16_t evidence);

#ifdef __cplusplus
}
#endif
#endif
