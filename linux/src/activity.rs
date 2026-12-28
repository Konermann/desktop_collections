//! Which app was opened in which hour. The backend writes it down, and the page Activity draws it.
use jiff::civil::{self, Date};
use jiff::{Span, Zoned};
use std::collections::HashMap;
use std::fmt;

const FIRST_DAY: Date = civil::date(1970, 1, 1);

/// An app or a collection in the journal: the first digits of its fingerprint. That is enough to tell
/// them apart, and tells nobody a name.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, PartialOrd, Ord)]
pub struct Key(pub u64);

impl Key {
    /// Apps that are not installed anymore. Nobody knows their names.
    pub const GONE: Self = Self(0);
    const DIGITS: usize = 12;

    pub fn new(fingerprint: &str) -> Self {
        let digits = fingerprint.get(..Self::DIGITS).unwrap_or_default();
        u64::from_str_radix(digits, 16).map_or(Self::GONE, Self)
    }
}

/// An app in a collection.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, PartialOrd, Ord)]
pub struct Place {
    pub app: Key,
    pub collection: Option<Key>,
}

/// An app that was opened with Desktop Collections.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Opened {
    /// Hours since 1970 on the clock of the user, so that ten o'clock stays ten o'clock after a journey.
    pub hour: i64,
    pub place: Place,
    /// The app that was in front before.
    pub origin: Option<Place>,
}

impl Opened {
    pub fn day(&self) -> i64 {
        self.hour / 24
    }

    /// Reads a line of the journal.
    pub fn parse(line: &str) -> Option<Self> {
        let mut fields = line.split('\t');
        let hour = fields.next()?.parse().ok()?;
        let mut key = || match fields.next()? {
            "-" => Some(None),
            digits => u64::from_str_radix(digits, 16).ok().map(Key).map(Some),
        };
        let (app, collection) = (key()??, key()?);
        let (previous_app, previous_collection) = (key()?, key()?);
        (0..10_000_000).contains(&hour).then_some(Self {
            hour,
            place: Place { app, collection },
            origin: previous_app.map(|app| Place {
                app,
                collection: previous_collection,
            }),
        })
    }
}

/// One line of the journal: the hour, the app, its collection, the app before and the collection of that
/// one, with tabs between them. Something unknown is a "-".
impl fmt::Display for Opened {
    fn fmt(&self, line: &mut fmt::Formatter) -> fmt::Result {
        write!(line, "{}", self.hour)?;
        let keys = [
            Some(self.place.app),
            self.place.collection,
            self.origin.map(|origin| origin.app),
            self.origin.and_then(|origin| origin.collection),
        ];
        for key in keys {
            match key {
                Some(Key(number)) => write!(line, "\t{number:0width$x}", width = Key::DIGITS)?,
                None => line.write_str("\t-")?,
            }
        }
        Ok(())
    }
}

/// What is known about the past.
#[derive(Clone, Debug, Default, PartialEq)]
pub struct History {
    /// Each opened app of the last year.
    pub events: Vec<Opened>,
    /// How often each app was opened in all, and how many apps on each day. These plain counts are older
    /// than the events and can be larger.
    pub counts_by_app: HashMap<Key, u32>,
    pub counts_by_day: HashMap<i64, u32>,
    pub total: u32,
}

/// The past with the identifiers of its apps and collections.
#[derive(Clone, Debug, Default)]
pub struct Past {
    pub history: History,
    pub apps: HashMap<Key, String>,
    pub collections: HashMap<Key, String>,
}

impl Past {
    /// Makes one app of all that are gone.
    pub fn new(
        mut history: History,
        apps: HashMap<Key, String>,
        collections: HashMap<Key, String>,
    ) -> Self {
        let known = |app: Key| {
            if apps.contains_key(&app) {
                app
            } else {
                Key::GONE
            }
        };
        for event in &mut history.events {
            event.place.app = known(event.place.app);
            if let Some(origin) = &mut event.origin {
                origin.app = known(origin.app);
            }
        }
        for (app, count) in std::mem::take(&mut history.counts_by_app) {
            *history.counts_by_app.entry(known(app)).or_default() += count;
        }
        Self {
            history,
            apps,
            collections,
        }
    }
}

/// The current hour on the clock of the user.
pub fn hour_now() -> i64 {
    let now = Zoned::now();
    (now.timestamp().as_second() + i64::from(now.offset().seconds())).div_euclid(3_600)
}

pub fn day_of(date: Date) -> i64 {
    date.duration_since(FIRST_DAY).as_secs().div_euclid(86_400)
}

pub fn date_of(day: i64) -> Date {
    let distance = Span::new().try_days(day);
    distance
        .and_then(|distance| FIRST_DAY.checked_add(distance))
        .unwrap_or(FIRST_DAY)
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::Value;

    #[test]
    fn lines_are_read_like_on_macos() {
        let fixture = include_str!(concat!(
            env!("CARGO_MANIFEST_DIR"),
            "/../shared/fixtures/activity-cases.json"
        ));
        let fixture: Value = serde_json::from_str(fixture).unwrap();
        for case in fixture["lines"].as_array().unwrap() {
            let text = case["text"].as_str().unwrap();
            let expected = case["event"].as_array().map(|fields| {
                let key = |index: usize| fields[index].as_u64().map(Key);
                Opened {
                    hour: fields[0].as_i64().unwrap(),
                    place: Place {
                        app: key(1).unwrap(),
                        collection: key(2),
                    },
                    origin: key(3).map(|app| Place {
                        app,
                        collection: key(4),
                    }),
                }
            });
            assert_eq!(Opened::parse(text), expected, "{text}");
            if let Some(event) = expected {
                // More fields come from a newer version.
                let known: Vec<&str> = text.split('\t').take(5).collect();
                assert_eq!(event.to_string(), known.join("\t"));
            }
        }
    }

    #[test]
    fn days_are_counted_since_1970() {
        assert_eq!(day_of(civil::date(1970, 1, 2)), 1);
        assert_eq!(day_of(civil::date(2026, 12, 28)), 20_815);
        assert_eq!(date_of(20_815), civil::date(2026, 12, 28));
        assert_eq!(hour_now() / 24, day_of(Zoned::now().date()));
    }

    #[test]
    fn apps_that_are_gone_become_one() {
        let place = |app| Place {
            app: Key(app),
            collection: None,
        };
        let event = |app, origin| Opened {
            hour: 1,
            place: place(app),
            origin: Some(place(origin)),
        };
        let history = History {
            events: vec![event(1, 2), event(3, 1)],
            counts_by_app: [(Key(1), 4), (Key(2), 5), (Key(3), 6)].into(),
            ..History::default()
        };
        let past = Past::new(history, [(Key(1), "editor".into())].into(), HashMap::new());
        assert_eq!(past.history.events, [event(1, 0), event(0, 1)]);
        let counts = [(Key(1), 4), (Key::GONE, 11)].into();
        assert_eq!(past.history.counts_by_app, counts);
    }
}
