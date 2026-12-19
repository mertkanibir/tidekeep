//! POSIX directory access. Inventory uses only metadata. Each child is
//! opened relative to its checked parent. Only the explicit bytecode
//! validation step can read a regular file.
use std::{
    ffi::{CStr, CString},
    fs::File,
    io::{self, Read},
    mem::MaybeUninit,
    os::fd::{AsRawFd, FromRawFd, OwnedFd, RawFd},
};

#[derive(Debug, Clone, Copy, Eq, PartialEq)]
pub(crate) struct Metadata {
    pub device: u64,
    pub inode: u64,
    pub links: u64,
    pub uid: u32,
    pub gid: u32,
    pub flags: u32,
    pub mode: u32,
    pub modified: i64,
    pub modified_ns: i64,
    pub changed: i64,
    pub changed_ns: i64,
    pub logical: u64,
    pub allocated: u64,
}

const OPEN: i32 = libc::O_RDONLY | libc::O_DIRECTORY | libc::O_CLOEXEC | libc::O_NOFOLLOW;

impl Metadata {
    fn load(f: impl FnOnce(*mut libc::stat) -> i32) -> io::Result<Self> {
        let mut raw = MaybeUninit::uninit();
        if f(raw.as_mut_ptr()) != 0 {
            return Err(io::Error::last_os_error());
        }
        // SAFETY: all callers use stat-family functions which initialize the
        // output struct on a zero return.
        let s = unsafe { raw.assume_init() };
        let bad_size = || io::Error::other("Unsupported file size");
        Ok(Self {
            #[cfg(target_os = "macos")]
            device: u64::from(s.st_dev as u32),
            #[cfg(not(target_os = "macos"))]
            device: s.st_dev,
            inode: s.st_ino,
            links: s.st_nlink as u64,
            uid: s.st_uid,
            gid: s.st_gid,
            #[cfg(target_os = "macos")]
            flags: s.st_flags,
            #[cfg(not(target_os = "macos"))]
            flags: 0,
            mode: s.st_mode as u32,
            modified: s.st_mtime,
            modified_ns: s.st_mtime_nsec,
            changed: s.st_ctime,
            changed_ns: s.st_ctime_nsec,
            logical: s.st_size.try_into().map_err(|_| bad_size())?,
            allocated: u64::try_from(s.st_blocks)
                .ok()
                .and_then(|n| n.checked_mul(512))
                .ok_or_else(bad_size)?,
        })
    }

    pub fn is_dir(self) -> bool {
        self.mode & libc::S_IFMT as u32 == libc::S_IFDIR as u32
    }

    pub fn is_file(self) -> bool {
        self.mode & libc::S_IFMT as u32 == libc::S_IFREG as u32
    }

    pub fn dataless(self) -> bool {
        // SF_DATALESS is not exposed by all versions of the libc crate.
        self.flags & 0x4000_0000 != 0
    }

    pub fn owned(self, user: u32) -> bool {
        // Reject immutable/append-only flags, restricted, no-unlink,
        // datavault, firmlink and dataless. Linux flags are zero here.
        const BLOCKED: u32 = 0x409e_0086;
        let required = if self.is_dir() { 0o500 } else { 0o400 };
        self.uid == user
            && self.mode & required == required
            && self.mode & 0o022 == 0
            && self.flags & BLOCKED == 0
    }
}

fn to_fd(raw: RawFd) -> io::Result<OwnedFd> {
    if raw < 0 {
        Err(io::Error::last_os_error())
    } else {
        // SAFETY: a successful open or openat gives us sole ownership.
        Ok(unsafe { OwnedFd::from_raw_fd(raw) })
    }
}

// A valid data fork says nothing about a resource fork. Only an empty
// fork or a definite absence is safe. Query the size, never the contents.
#[cfg(target_os = "macos")]
fn no_resource_fork(fd: &impl AsRawFd) -> bool {
    // SAFETY: the descriptor is borrowed throughout the call. A null buffer
    // with size zero asks fgetxattr for the length of this named attribute.
    let size = unsafe {
        libc::fgetxattr(
            fd.as_raw_fd(),
            c"com.apple.ResourceFork".as_ptr(),
            std::ptr::null_mut(),
            0,
            0,
            0,
        )
    };
    size == 0 || (size == -1 && io::Error::last_os_error().raw_os_error() == Some(libc::ENOATTR))
}

pub(crate) fn user() -> u32 {
    // SAFETY: geteuid has no preconditions.
    unsafe { libc::geteuid() }
}

pub(crate) struct Dir(OwnedFd);

impl Dir {
    #[cfg(target_os = "macos")]
    pub fn root(path: &str) -> io::Result<Self> {
        let c = CString::new(path)?;
        // SAFETY: a terminated path, and flags that never create a file.
        // O_NOFOLLOW_ANY rejects symlinks in ALL path components.
        let fd = to_fd(unsafe {
            libc::open(
                c.as_ptr(),
                (OPEN & !libc::O_NOFOLLOW) | libc::O_NOFOLLOW_ANY,
            )
        })?;
        let mut fs = MaybeUninit::<libc::statfs>::uninit();
        // SAFETY: fd is open and the output buffer is a statfs object.
        if unsafe { libc::fstatfs(fd.as_raw_fd(), fs.as_mut_ptr()) } != 0 {
            return Err(io::Error::last_os_error());
        }
        // SAFETY: fstatfs returned zero.
        let fs = unsafe { fs.assume_init() };
        let dir = Self(fd);
        if !crate::rules::allowed_root(&dir.canonical()?) {
            return Err(io::Error::other(
                "The resolved location is outside scan scope",
            ));
        }
        if fs.f_flags & libc::MNT_LOCAL as u32 == 0 {
            return Err(io::Error::other("Network locations are unsupported"));
        }
        Ok(dir)
    }

    #[cfg(target_os = "macos")]
    pub fn canonical(&self) -> io::Result<String> {
        let mut canonical = [0u8; libc::MAXPATHLEN as usize];
        // SAFETY: F_GETPATH writes at most MAXPATHLEN bytes, including NUL.
        if unsafe { libc::fcntl(self.0.as_raw_fd(), libc::F_GETPATH, canonical.as_mut_ptr()) } != 0
        {
            return Err(io::Error::last_os_error());
        }
        CStr::from_bytes_until_nul(&canonical)
            .ok()
            .and_then(|s| s.to_str().ok())
            .map(str::to_owned)
            .ok_or_else(|| io::Error::other("Invalid resolved path"))
    }

    #[cfg(not(target_os = "macos"))]
    pub fn root(path: &str) -> io::Result<Self> {
        if !path.starts_with('/') {
            return Err(io::Error::other("Absolute path required"));
        }
        // SAFETY: "/" is terminated. Open never creates a file.
        let mut dir = Self(to_fd(unsafe { libc::open(c"/".as_ptr(), OPEN) })?);
        for part in path.split('/').skip(1) {
            dir = dir.open_name(&CString::new(part)?)?;
        }
        Ok(dir)
    }

    pub fn meta(&self) -> io::Result<Metadata> {
        // SAFETY: a held fd and a stat output supplied by Metadata::load.
        Metadata::load(|out| unsafe { libc::fstat(self.0.as_raw_fd(), out) })
    }

    pub fn entry(&self, name: &CStr) -> io::Result<Metadata> {
        // SAFETY: name is a single terminated component.
        Metadata::load(|out| unsafe {
            libc::fstatat(
                self.0.as_raw_fd(),
                name.as_ptr(),
                out,
                libc::AT_SYMLINK_NOFOLLOW,
            )
        })
    }

    #[cfg(target_os = "macos")]
    pub fn cache_fork_clear(&self) -> bool {
        no_resource_fork(&self.0)
    }

    #[cfg(target_os = "macos")]
    pub fn case_insensitive(&self) -> bool {
        // SAFETY: the descriptor is live, and the Darwin selector is valid.
        // An indeterminate answer must use an exact name enumeration.
        unsafe { libc::fpathconf(self.0.as_raw_fd(), libc::_PC_CASE_SENSITIVE) == 0 }
    }

    /// Called only after a full fingerprint match. Never follow a substituted
    /// link or block on a FIFO. Read exactly the previously bounded size.
    pub fn read_bytecode(&self, name: &CStr, expected: Metadata) -> Option<Vec<u8>> {
        if !expected.is_file()
            || expected.logical > crate::python::MAX_BYTES
            || !name.to_bytes().ends_with(b".pyc")
            || name.to_bytes().contains(&b'/')
            || self.entry(name).ok()? != expected
        {
            return None;
        }
        let flags =
            libc::O_RDONLY | libc::O_CLOEXEC | libc::O_NOFOLLOW | libc::O_NONBLOCK | libc::O_NOCTTY;
        // SAFETY: single terminated bytecode name, no creation flags.
        let raw = unsafe { libc::openat(self.0.as_raw_fd(), name.as_ptr(), flags) };
        let mut file = File::from(to_fd(raw).ok()?);
        // SAFETY: file owns raw until the end of this function.
        let meta = || Metadata::load(|out| unsafe { libc::fstat(raw, out) }).ok();
        if meta()? != expected {
            return None;
        }
        #[cfg(target_os = "macos")]
        if !no_resource_fork(&file) {
            return None;
        }
        let mut data = vec![0; expected.logical.try_into().ok()?];
        file.read_exact(&mut data).ok()?;
        #[cfg(target_os = "macos")]
        if !no_resource_fork(&file) {
            return None;
        }
        (meta()? == expected && self.entry(name).ok()? == expected).then_some(data)
    }

    fn permits(&self, name: &CStr, requested: i32) -> bool {
        // SAFETY: one component relative to a held directory fd. Check the
        // effective user and ACL without opening or following a data file.
        unsafe {
            libc::faccessat(
                self.0.as_raw_fd(),
                name.as_ptr(),
                requested,
                libc::AT_EACCESS | libc::AT_SYMLINK_NOFOLLOW,
            ) == 0
        }
    }

    pub fn readable_file(&self, name: &CStr, expected: Metadata, user: u32) -> bool {
        // faccessat(NO_FOLLOW) may succeed on the link itself. Require the
        // original regular object before and after the permission check.
        expected.is_file()
            && expected.owned(user)
            && self.permits(name, libc::R_OK)
            && self.entry(name).ok() == Some(expected)
    }

    pub fn traversable(&self, expected: Metadata, user: u32, writes: bool) -> bool {
        let access = libc::R_OK | libc::X_OK | if writes { libc::W_OK } else { 0 };
        expected.is_dir()
            && expected.owned(user)
            && (!writes || expected.mode & 0o200 != 0)
            && self.permits(c".", access)
            && self.meta().ok() == Some(expected)
    }

    fn open_name(&self, name: &CStr) -> io::Result<Self> {
        // SAFETY: one terminated, slash-free entry name, no creation flags.
        let opened = unsafe { libc::openat(self.0.as_raw_fd(), name.as_ptr(), OPEN) };
        to_fd(opened).map(Self)
    }

    pub fn child(&self, name: &CStr, expected: Metadata) -> io::Result<Self> {
        let child = self.open_name(name)?;
        if child.meta()? != expected {
            return Err(io::Error::other("Folder changed before reading"));
        }
        Ok(child)
    }

    /// Return an independent stream for one pass. The parent fd stays open.
    pub fn entries(&self) -> io::Result<Entries> {
        // SAFETY: fd is valid. fdopendir takes ownership of a successful dup.
        let raw = unsafe { libc::fcntl(self.0.as_raw_fd(), libc::F_DUPFD_CLOEXEC, 0) };
        if raw < 0 {
            return Err(io::Error::last_os_error());
        }
        let stream = unsafe { libc::fdopendir(raw) };
        if stream.is_null() {
            let err = io::Error::last_os_error();
            // SAFETY: fdopendir did not take ownership on failure.
            unsafe {
                libc::close(raw);
            }
            return Err(err);
        }
        Ok(Entries(stream))
    }
}

pub(crate) struct Entries(*mut libc::DIR);
impl Iterator for Entries {
    type Item = io::Result<CString>;
    fn next(&mut self) -> Option<Self::Item> {
        loop {
            // SAFETY: each invocation borrows this live stream exclusively.
            // Copy the name before readdir invalidates it on the next call.
            unsafe {
                #[cfg(target_os = "macos")]
                let errno = libc::__error();
                #[cfg(not(target_os = "macos"))]
                let errno = libc::__errno_location();
                *errno = 0;
                let entry = libc::readdir(self.0);
                if entry.is_null() {
                    return if *errno == 0 {
                        None
                    } else {
                        Some(Err(io::Error::last_os_error()))
                    };
                }
                let name = CStr::from_ptr((*entry).d_name.as_ptr());
                if !matches!(name.to_bytes(), b"." | b"..") {
                    return Some(Ok(name.to_owned()));
                }
            }
        }
    }
}
impl Drop for Entries {
    fn drop(&mut self) {
        // SAFETY: fdopendir succeeded and this is the sole owner.
        unsafe {
            libc::closedir(self.0);
        }
    }
}
