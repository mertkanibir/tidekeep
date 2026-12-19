//! Darwin's public per-thread I/O controls from sys/resource.h. A worker
//! borrowed from the Swift concurrency pool must restore its original state
//! on ordinary completion, cancellation and unwinding.
use std::{io, marker::PhantomData, rc::Rc};

const THREAD: i32 = 1;
const ATIME_UPDATES: i32 = 2;
const MATERIALIZE_DATALESS_FILES: i32 = 3;
const OFF: i32 = 1;

unsafe extern "C" {
    fn getiopolicy_np(kind: i32, scope: i32) -> i32;
    fn setiopolicy_np(kind: i32, scope: i32, policy: i32) -> i32;
}

fn current(kind: i32) -> i32 {
    // SAFETY: thread-scoped policy, integer parameters only.
    unsafe { getiopolicy_np(kind, THREAD) }
}

pub(crate) struct ThreadPolicy {
    kind: i32,
    previous: i32,
    // The owning thread is the only appropriate place to restore policy.
    _same_thread: PhantomData<Rc<()>>,
}
impl ThreadPolicy {
    fn disable(kind: i32) -> io::Result<Self> {
        let previous = current(kind);
        if previous < 0 {
            return Err(io::Error::last_os_error());
        }
        // SAFETY: OFF is valid for these two per-thread policy kinds.
        if unsafe { setiopolicy_np(kind, THREAD, OFF) } != 0 {
            return Err(io::Error::last_os_error());
        }
        Ok(Self {
            kind,
            previous,
            _same_thread: PhantomData,
        })
    }
}
impl Drop for ThreadPolicy {
    fn drop(&mut self) {
        // SAFETY: restore the policy read by this guard on this thread.
        unsafe {
            setiopolicy_np(self.kind, THREAD, self.previous);
        }
    }
}

pub(crate) fn metadata_only() -> io::Result<(ThreadPolicy, ThreadPolicy)> {
    Ok((
        ThreadPolicy::disable(MATERIALIZE_DATALESS_FILES)?,
        ThreadPolicy::disable(ATIME_UPDATES)?,
    ))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn policy_is_nested_and_restored() {
        let state = || (current(MATERIALIZE_DATALESS_FILES), current(ATIME_UPDATES));
        let before = state();
        {
            let _outer = metadata_only().unwrap();
            assert_eq!(state(), (OFF, OFF));
            {
                let _inner = metadata_only().unwrap();
            }
            assert_eq!(state(), (OFF, OFF));
        }
        assert_eq!(state(), before);
    }
}
