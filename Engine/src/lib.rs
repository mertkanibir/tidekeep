//! Tidekeep scanner. The engine has no operation for changing a file.
mod bytecode;
#[cfg(target_os = "macos")]
mod darwin;
mod dir;
mod model;
#[path = "../../Verification/policy.rs"]
mod policy;
mod python;

pub use model::{Candidate, FileStamp, Item, ScanReport};

#[no_mangle]
pub extern "C" fn tide_review_gate_v1(evidence: u16) -> u16 {
    policy::first_blocker(evidence)
}
mod rules;
mod scan;
pub use scan::scan;

use std::{
    ffi::{c_char, c_void, CStr, CString},
    panic::catch_unwind,
};

pub type TideProgress = extern "C" fn(u64, u64, *mut c_void) -> bool;

/// Return an owned JSON report. See include/tide_engine.h for ownership.
///
/// # Safety
/// absolute_path must be null or a valid NUL-terminated string for the
/// duration of the call. The optional callback and context must likewise
/// remain valid until this function returns. Callbacks must not unwind.
#[no_mangle]
pub unsafe extern "C" fn tide_scan(
    absolute_path: *const c_char,
    progress: Option<TideProgress>,
    context: *mut c_void,
) -> *mut c_char {
    // SAFETY: Forward the input and synchronous callback under the same contract.
    unsafe { scan_wire(absolute_path, None, progress, context) }
}

/// Require an exact previous folder identity before inspecting entries.
///
/// # Safety
/// Same call, pointer lifetime and output ownership contract as tide_scan.
#[no_mangle]
pub unsafe extern "C" fn tide_scan_folder(
    absolute_path: *const c_char,
    expected_device: u64,
    expected_inode: u64,
    progress: Option<TideProgress>,
    context: *mut c_void,
) -> *mut c_char {
    // SAFETY: As for tide_scan. Both identity values are copied by value.
    unsafe {
        scan_wire(
            absolute_path,
            Some((expected_device, expected_inode)),
            progress,
            context,
        )
    }
}

unsafe fn scan_wire(
    absolute_path: *const c_char,
    expected: Option<(u64, u64)>,
    progress: Option<TideProgress>,
    context: *mut c_void,
) -> *mut c_char {
    catch_unwind(|| {
        let path = if absolute_path.is_null() {
            None
        } else {
            // SAFETY: the caller owns a valid NUL-terminated string.
            unsafe { CStr::from_ptr(absolute_path) }.to_str().ok()
        };
        let report = match path {
            Some(p) => scan::scan_matching(p, expected, |entries, bytes| {
                progress.is_none_or(|cb| cb(entries, bytes, context))
            }),
            None => ScanReport::error("A valid local path is required."),
        };
        serde_json::to_vec(&report)
            .ok()
            .and_then(|json| CString::new(json).ok())
            .map_or(std::ptr::null_mut(), CString::into_raw)
    })
    .unwrap_or(std::ptr::null_mut())
}

/// # Safety
/// json must be null or a string returned from tide_scan, still allocated
/// and unmodified. Pass it at most once.
#[no_mangle]
pub unsafe extern "C" fn tide_free(json: *mut c_char) {
    if !json.is_null() {
        // SAFETY: the caller returns our original CString allocation.
        drop(unsafe { CString::from_raw(json) });
    }
}
pub use scan::validate;

/// # Safety
/// Pointers must be null or valid NUL-terminated strings throughout this
/// call. expected_fingerprint must come from an eligible, fully rescanned
/// candidate. This comparison includes approved CPython bytecode reads.
/// It grants no permission on its own.
#[no_mangle]
pub unsafe extern "C" fn tide_validate(
    absolute_root: *const c_char,
    relative_path: *const c_char,
    expected_fingerprint: *const c_char,
) -> bool {
    catch_unwind(|| {
        if absolute_root.is_null() || relative_path.is_null() || expected_fingerprint.is_null() {
            return false;
        }
        // SAFETY: no null pointers, all strings live for this call.
        let (Ok(root), Ok(path), Ok(expected)) = (unsafe {
            (
                CStr::from_ptr(absolute_root).to_str(),
                CStr::from_ptr(relative_path).to_str(),
                CStr::from_ptr(expected_fingerprint).to_str(),
            )
        }) else {
            return false;
        };
        validate(root, path, expected)
    })
    .unwrap_or(false)
}
