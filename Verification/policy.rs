// Tidekeep v1. The caller must assemble fresh evidence for one item and plan.
// No path handling, I/O, or authority to modify the filesystem lives here.

/// Zero means eligible for a subsequent native check. A missing fact blocks.
/// Bits 12–15 are reserved. An unknown schema is rejected before diagnosis.
pub fn first_blocker(evidence: u16) -> u16 {
    if evidence > 4095 {
        return 13;
    }
    // Live grant
    if evidence & 1 == 0 {
        return 1;
    }
    // Contained path
    if evidence & 2 == 0 {
        return 2;
    }
    // Supported layout
    if evidence & 4 == 0 {
        return 3;
    }
    // Complete inventory
    if evidence & 8 == 0 {
        return 4;
    }
    // Unprotected
    if evidence & 16 == 0 {
        return 5;
    }
    // Quiet
    if evidence & 32 == 0 {
        return 6;
    }
    // Explicitly approved
    if evidence & 64 == 0 {
        return 7;
    }
    // Disjoint selection
    if evidence & 128 == 0 {
        return 8;
    }
    // Current plan
    if evidence & 256 == 0 {
        return 9;
    }
    // Same identity
    if evidence & 512 == 0 {
        return 10;
    }
    // Unchanged inventory
    if evidence & 1024 == 0 {
        return 11;
    }
    // Execution prerequisites
    if evidence & 2048 == 0 {
        return 12;
    }
    0
}
