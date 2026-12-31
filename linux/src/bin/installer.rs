//! Installs the app after a double-click on one file: this program with the release archive behind it.
//!
//! `linux/scripts/package_release.sh` puts both together. This program only unpacks the archive and starts the
//! `install.sh` in it. A double-click has no terminal, so problems become a notification.

use std::fs::{self, DirBuilder, File};
use std::io::{self, IsTerminal, Read, Seek, SeekFrom};
use std::os::unix::fs::DirBuilderExt;
use std::path::{Path, PathBuf};
use std::process::{Command, ExitCode, Stdio};

/// The file ends with this and the size of the archive in 16 digits.
const MARK: &str = "archive=";
const END: u64 = 24;

fn main() -> ExitCode {
    let result = install();
    let (title, message) = match &result {
        Ok(message) => ("Desktop Collections is installed", message),
        Err(message) => ("Desktop Collections was not installed", message),
    };
    if !message.is_empty() {
        tell(title, message);
    }
    if result.is_ok() {
        ExitCode::SUCCESS
    } else {
        ExitCode::FAILURE
    }
}

/// Returns what did not work: after a success only a hint, and mostly nothing.
fn install() -> Result<String, String> {
    let damaged = |_| "The file is damaged. Download it again.".to_owned();
    let mut archive = open_archive(Path::new("/proc/self/exe")).map_err(damaged)?;
    let folder =
        Temporary::new().map_err(|error| format!("There is no place to unpack it: {error}"))?;
    unpack(&mut archive, &folder.0).map_err(damaged)?;
    let result = Command::new("sh")
        .arg(folder.0.join("install.sh"))
        .arg("--settings")
        .stdin(Stdio::null())
        .stdout(Stdio::inherit())
        .stderr(Stdio::piped())
        .spawn()
        .and_then(|child| child.wait_with_output())
        .map_err(|error| error.to_string())?;
    let message = String::from_utf8_lossy(&result.stderr).trim().to_owned();
    match result.status {
        status if status.success() => Ok(message),
        status if message.is_empty() => Err(format!("The installation stopped: {status}")),
        _ => Err(message),
    }
}

/// The part of a file that contains the archive.
fn open_archive(path: &Path) -> io::Result<impl Read + use<>> {
    let mut file = File::open(path)?;
    let start = file.seek(SeekFrom::End(-(END as i64)))?;
    let mut end = String::new();
    file.read_to_string(&mut end)?;
    let size = end.strip_prefix(MARK).and_then(|size| size.parse().ok());
    let begin = size
        .and_then(|size| start.checked_sub(size))
        .ok_or(io::ErrorKind::InvalidData)?;
    file.seek(SeekFrom::Start(begin))?;
    Ok(file.take(start - begin))
}

fn unpack(archive: &mut impl Read, folder: &Path) -> io::Result<()> {
    let mut tar = Command::new("tar")
        .args(["-xz", "--strip-components=1", "-C"])
        .arg(folder)
        .stdin(Stdio::piped())
        .spawn()?;
    let mut pipe = tar.stdin.take().expect("tar reads from a pipe");
    let copied = io::copy(archive, &mut pipe);
    drop(pipe);
    if !tar.wait()?.success() {
        return Err(io::ErrorKind::InvalidData.into());
    }
    copied.map(drop)
}

/// A folder that nobody else can use. It is gone at the end.
struct Temporary(PathBuf);

impl Temporary {
    fn new() -> io::Result<Self> {
        let folder =
            std::env::temp_dir().join(format!("desktop-collections-{}", uuid::Uuid::new_v4()));
        DirBuilder::new().mode(0o700).create(&folder)?;
        Ok(Self(folder))
    }
}

impl Drop for Temporary {
    fn drop(&mut self) {
        let _ = fs::remove_dir_all(&self.0);
    }
}

fn tell(title: &str, message: &str) {
    eprintln!("{message}");
    if io::stderr().is_terminal() {
        return;
    }
    // KDE reads the text of a notification as HTML.
    let text = message.replace('&', "&amp;").replace('<', "&lt;");
    let name = "org.freedesktop.Notifications";
    let _ = Command::new("busctl")
        .args(["--user", "call", name, "/org/freedesktop/Notifications"])
        .args([name, "Notify", "susssasa{sv}i"])
        .args(["Desktop Collections", "0", "dialog-warning", title, &text])
        // No buttons and no hints. The last 0 lets it stay until somebody has read it.
        .args(["0", "0", "0"])
        .stdout(Stdio::null())
        .status();
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn finds_the_archive_behind_the_program() {
        let folder = Temporary::new().unwrap();
        let path = folder.0.join("installer.run");
        let read = |content: &[u8]| {
            fs::write(&path, content).unwrap();
            let mut archive = Vec::new();
            open_archive(&path)
                .and_then(|mut part| part.read_to_end(&mut archive))
                .map(|_| archive)
                .ok()
        };
        assert_eq!(
            read(b"program/ARCHIVE/archive=0000000000000009").as_deref(),
            Some(&b"/ARCHIVE/"[..])
        );
        // Half of a download, or something else.
        assert_eq!(read(b"program/ARCH"), None);
        assert_eq!(read(b"program without an archive at its end"), None);
        assert_eq!(read(b"archive=0000000000000001"), None);
    }
}
