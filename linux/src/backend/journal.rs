//! Remembers for a year which app was opened in which hour and collection, and which one was in front
//! before. The page Activity draws its pictures from it.
//!
//! Each line is an `Opened`. A new one goes to the end of the file, so that nothing else has to be read
//! or written while the app runs. Only the thread that saves files uses this.
use super::preferences::write_private;
use crate::activity::Opened;
use std::fs::{self, File, OpenOptions};
use std::io::{self, BufRead, BufReader, ErrorKind, Read, Seek, SeekFrom, Write};
use std::os::unix::fs::OpenOptionsExt;
use std::path::PathBuf;

const HOURS_TO_KEEP: i64 = 366 * 24;
/// Far more than anybody opens in a year. It only stops a file that grows for another reason.
const MAXIMUM_LINES: usize = 200_000;

pub struct Journal {
    path: PathBuf,
    /// The day of the last look for lines that are too old.
    checked_day: Option<i64>,
}

impl Journal {
    pub fn new(path: PathBuf) -> Self {
        Self {
            path,
            checked_day: None,
        }
    }

    pub fn append(&mut self, event: &Opened) -> io::Result<()> {
        if self.checked_day.replace(event.day()) != Some(event.day()) {
            self.remove_old(event.hour)?;
        }
        if let Some(folder) = self.path.parent() {
            fs::create_dir_all(folder)?;
        }
        let mut file = OpenOptions::new()
            .read(true)
            .append(true)
            .create(true)
            .mode(0o600)
            .open(&self.path)?;
        let mut last = *b"\n";
        if file.seek(SeekFrom::End(0))? > 0 {
            file.seek(SeekFrom::End(-1))?;
            file.read_exact(&mut last)?;
        }
        // The last line can be incomplete, for example after a power cut.
        let start = if last == *b"\n" { "" } else { "\n" };
        file.write_all(format!("{start}{event}\n").as_bytes())
    }

    pub fn events(&self) -> io::Result<Vec<Opened>> {
        self.read().map(|(events, _)| events)
    }

    /// Changes all events. Without a result, an event goes away.
    pub fn change(&self, change: impl Fn(Opened) -> Option<Opened>) -> io::Result<()> {
        let (old, is_damaged) = self.read()?;
        let mut new: Vec<Opened> = old.iter().copied().filter_map(change).collect();
        new.drain(..new.len().saturating_sub(MAXIMUM_LINES));
        if new == old {
            return Ok(());
        }
        if is_damaged {
            fs::copy(&self.path, self.damaged_copy())?;
        }
        let text: String = new.iter().map(|event| format!("{event}\n")).collect();
        write_private(&self.path, text.as_bytes())
    }

    pub fn clear(&mut self) -> io::Result<()> {
        self.checked_day = None;
        for path in [&self.path, &self.damaged_copy()] {
            match fs::remove_file(path) {
                Err(error) if error.kind() != ErrorKind::NotFound => return Err(error),
                _ => {}
            }
        }
        Ok(())
    }

    fn damaged_copy(&self) -> PathBuf {
        self.path.with_extension("invalid.tsv")
    }

    fn remove_old(&self, now: i64) -> io::Result<()> {
        let file = match File::open(&self.path) {
            Err(error) if error.kind() == ErrorKind::NotFound => return Ok(()),
            file => file?,
        };
        let is_large = file.metadata()?.len() > MAXIMUM_LINES as u64 * 64;
        let mut first = Vec::new();
        BufReader::new(file)
            .take(200)
            .read_until(b'\n', &mut first)?;
        let first = Opened::parse(String::from_utf8_lossy(&first).trim_end());
        let oldest = now - HOURS_TO_KEEP;
        if is_large || first.is_none_or(|event| event.hour < oldest) {
            self.change(|event| (event.hour >= oldest).then_some(event))?;
        }
        Ok(())
    }

    /// All events, and whether there are lines that nobody can read.
    fn read(&self) -> io::Result<(Vec<Opened>, bool)> {
        let bytes = match fs::read(&self.path) {
            Err(error) if error.kind() == ErrorKind::NotFound => Vec::new(),
            bytes => bytes?,
        };
        let mut is_damaged = false;
        let text = String::from_utf8_lossy(&bytes);
        let lines = text.lines().filter(|line| !line.is_empty());
        let events = lines.filter_map(|line| {
            let event = Opened::parse(line);
            is_damaged |= event.is_none();
            event
        });
        Ok((events.collect(), is_damaged))
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::activity::{Key, Place};
    use std::os::unix::fs::PermissionsExt;
    use uuid::Uuid;

    fn event(hour: i64, app: u64) -> Opened {
        Opened {
            hour,
            place: Place {
                app: Key(app),
                collection: Some(Key(7)),
            },
            origin: None,
        }
    }

    #[test]
    fn journal_keeps_a_year() {
        let folder = std::env::temp_dir().join(format!("dc-journal-{}", Uuid::new_v4()));
        let path = folder.join("activity.tsv");
        let mut journal = Journal::new(path.clone());
        assert_eq!(journal.events().unwrap(), []);
        let now = 500_000;
        journal.append(&event(now, 1)).unwrap();
        journal.append(&event(now, 2)).unwrap();
        assert_eq!(journal.events().unwrap(), [event(now, 1), event(now, 2)]);
        let mode = fs::metadata(&path).unwrap().permissions().mode();
        assert_eq!(mode & 0o777, 0o600);

        // A line without its end stays alone, and the next one is complete.
        fs::write(&path, format!("{}\n499999\t0000", event(now, 1))).unwrap();
        journal.append(&event(now, 3)).unwrap();
        assert_eq!(journal.events().unwrap(), [event(now, 1), event(now, 3)]);
        assert!(!journal.damaged_copy().exists());

        // On a new day, old events go. The line that nobody can read stays in a copy.
        let later = now + HOURS_TO_KEEP + 1;
        journal.append(&event(later, 4)).unwrap();
        assert_eq!(journal.events().unwrap(), [event(later, 4)]);
        let copy = fs::read_to_string(journal.damaged_copy()).unwrap();
        assert!(copy.contains("499999\t0000\n"));

        journal
            .change(|event| (event.place.app != Key(4)).then_some(event))
            .unwrap();
        assert_eq!(journal.events().unwrap(), []);
        journal.clear().unwrap();
        assert_eq!(fs::read_dir(&folder).unwrap().count(), 0);
        journal.clear().unwrap();
        fs::remove_dir(&folder).unwrap();
    }
}
