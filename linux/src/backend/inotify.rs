//! Safe wrapper around the Linux file change notifications.
use std::ffi::{CString, OsStr, OsString};
use std::io;
use std::os::fd::{AsRawFd, FromRawFd, OwnedFd, RawFd};
use std::os::unix::ffi::OsStrExt;
use std::path::Path;
use std::time::Duration;

/// A file was written, or it appeared under its final name.
pub const WRITTEN: u32 =
    libc::IN_CLOSE_WRITE | libc::IN_MOVED_TO | libc::IN_CREATE | libc::IN_MODIFY;
/// An entry of the folder appeared or went away.
pub const ENTRIES: u32 =
    libc::IN_CREATE | libc::IN_MOVED_TO | libc::IN_DELETE | libc::IN_MOVED_FROM;

pub struct Change {
    pub folder: i32,
    pub name: OsString,
    pub is_folder: bool,
    /// The kernel dropped changes, so anything may have changed.
    pub overflow: bool,
}

pub struct Inotify(OwnedFd);

impl Inotify {
    pub fn new() -> Option<Self> {
        // SAFETY: the call takes no pointers, and a valid descriptor has no other owner.
        unsafe {
            let fd = libc::inotify_init1(libc::IN_NONBLOCK | libc::IN_CLOEXEC);
            (fd >= 0).then(|| Self(OwnedFd::from_raw_fd(fd)))
        }
    }

    /// Watch a folder. The returned id appears in its changes. Watching it again adds to the mask.
    pub fn watch(&self, folder: &Path, mask: u32) -> Option<i32> {
        let path = CString::new(folder.as_os_str().as_bytes()).ok()?;
        let mask = mask | libc::IN_ONLYDIR | libc::IN_MASK_ADD;
        // SAFETY: `path` is a terminated string that outlives the call.
        let id = unsafe { libc::inotify_add_watch(self.as_raw_fd(), path.as_ptr(), mask) };
        (id >= 0).then_some(id)
    }

    /// Wait until something changes. Returns nothing after the timeout.
    pub fn wait(&self, timeout: Option<Duration>) -> Vec<Change> {
        let mut poll = libc::pollfd {
            fd: self.as_raw_fd(),
            events: libc::POLLIN,
            revents: 0,
        };
        let millis = timeout.map_or(-1, |limit| {
            // Round up, or the last wait of a deadline would be a busy loop.
            i32::try_from(limit.as_micros().div_ceil(1000)).unwrap_or(i32::MAX)
        });
        // SAFETY: `poll` is one valid descriptor entry.
        let ready = unsafe { libc::poll(&mut poll, 1, millis) };
        if ready > 0 {
            self.changes()
        } else {
            Vec::new()
        }
    }

    /// All changes that are waiting. Never blocks.
    pub fn changes(&self) -> Vec<Change> {
        let mut found = Vec::new();
        let mut buffer = [0u8; 8192];
        loop {
            // SAFETY: the kernel writes at most `buffer.len()` bytes.
            let count =
                unsafe { libc::read(self.as_raw_fd(), buffer.as_mut_ptr().cast(), buffer.len()) };
            match usize::try_from(count) {
                Ok(count) if count > 0 => parse(&buffer[..count], &mut found),
                Err(_) if io::Error::last_os_error().kind() == io::ErrorKind::Interrupted => {}
                _ => return found,
            }
        }
    }
}

impl AsRawFd for Inotify {
    fn as_raw_fd(&self) -> RawFd {
        self.0.as_raw_fd()
    }
}

/// Decode `struct inotify_event` entries: four integers, then a name that is padded with zeros.
fn parse(mut bytes: &[u8], found: &mut Vec<Change>) {
    while let Some((header, rest)) = bytes.split_at_checked(16) {
        let field = |index: usize| {
            let start = index * 4;
            u32::from_ne_bytes([
                header[start],
                header[start + 1],
                header[start + 2],
                header[start + 3],
            ])
        };
        let Some((name, rest)) = rest.split_at_checked(field(3) as usize) else {
            return;
        };
        let name = name.split(|byte| *byte == 0).next().unwrap_or_default();
        found.push(Change {
            folder: field(0) as i32,
            name: OsStr::from_bytes(name).to_os_string(),
            is_folder: field(1) & libc::IN_ISDIR != 0,
            overflow: field(1) & libc::IN_Q_OVERFLOW != 0,
        });
        bytes = rest;
    }
}
