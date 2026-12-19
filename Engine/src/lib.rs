//! Tidekeep scanner. The engine has no operation for changing a file.
mod dir;
mod model;
#[path = "../../Verification/policy.rs"]
mod policy;

pub use model::{Candidate, Item, ScanReport};

#[no_mangle]
pub extern "C" fn tide_review_gate_v1(evidence: u16) -> u16 {
    policy::first_blocker(evidence)
}
