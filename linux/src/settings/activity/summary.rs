//! The numbers for all charts of the page. Each chart ignores what was chosen in itself, so that the
//! choice still has its neighbors to compare with.
//!
//! `shared/fixtures/activity-cases.json` makes sure that both apps count in the same way.
use crate::activity::{History, Key, Place, date_of, day_of};
use std::cmp::Reverse;
use std::collections::{BTreeMap, HashMap};

/// From the first to the last day, counted since 1970.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Days {
    pub first: i64,
    pub last: i64,
}

impl Days {
    pub fn count(self) -> i64 {
        self.last - self.first + 1
    }

    fn contains(self, day: i64) -> bool {
        (self.first..=self.last).contains(&day)
    }
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum Span {
    #[default]
    Week,
    Month,
    All,
}

/// What somebody wants to know about the past.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct Filter {
    pub span: Span,
    pub collection: Option<Key>,
    pub app: Option<Key>,
    /// The days of a chosen column.
    pub days: Option<Days>,
    /// Monday is 0.
    pub weekday: Option<usize>,
    pub hour: Option<usize>,
}

impl Filter {
    fn has_app(&self, app: Key) -> bool {
        self.app.is_none_or(|chosen| chosen == app)
    }

    fn has_collection(&self, collection: Option<Key>) -> bool {
        self.collection.is_none() || self.collection == collection
    }

    fn has_day(&self, day: i64) -> bool {
        self.days.is_none_or(|days| days.contains(day))
    }

    fn has_time(&self, weekday: usize, hour: usize) -> bool {
        self.weekday.is_none_or(|chosen| chosen == weekday)
            && self.hour.is_none_or(|chosen| chosen == hour)
    }
}

/// By collection. Without a known one, the count belongs to nothing.
pub type Counts = BTreeMap<Option<Key>, u32>;

#[derive(Clone, Debug, PartialEq)]
pub struct Column {
    pub days: Days,
    pub counts: Counts,
}

#[derive(Clone, Debug, PartialEq)]
pub struct App {
    pub key: Key,
    pub counts: Counts,
}

impl App {
    pub fn total(&self) -> u32 {
        self.counts.values().sum()
    }
}

/// How often one app followed the other, in any order.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Way {
    pub places: [Place; 2],
    pub count: u32,
}

#[derive(Clone, Debug, Default, PartialEq)]
pub struct Summary {
    pub total: u32,
    pub columns: Vec<Column>,
    /// A row for each day of the week, from Monday, with its hours.
    pub hours: [[u32; 24]; 7],
    /// The most used app first.
    pub apps: Vec<App>,
    pub ways: Vec<Way>,
    /// The first day with events, if there are plain counts from before it in the chosen time.
    pub details_start: Option<i64>,
}

impl Summary {
    pub fn new(history: &History, filter: &Filter, today: i64) -> Self {
        let first_event = history.events.iter().map(|event| event.day()).min();
        let first_day = match filter.span {
            Span::Week => today - 6,
            Span::Month => today - 29,
            Span::All => {
                let counted = history.counts_by_day.keys().copied();
                counted.chain(first_event).fold(today - 6, i64::min)
            }
        };
        let columns = columns(first_day, today).into_iter().map(|days| Column {
            days,
            counts: Counts::new(),
        });
        let mut summary = Self {
            columns: columns.collect(),
            ..Self::default()
        };

        let mut older_by_day = history.counts_by_day.clone();
        let mut older_by_app = history.counts_by_app.clone();
        let mut apps: HashMap<Key, Counts> = HashMap::new();
        let mut ways: HashMap<[Place; 2], u32> = HashMap::new();
        for event in &history.events {
            let (day, place) = (event.day(), event.place);
            let older = [older_by_day.get_mut(&day), older_by_app.get_mut(&place.app)];
            for count in older.into_iter().flatten() {
                *count = count.saturating_sub(1);
            }
            if !(first_day..=today).contains(&day) {
                continue;
            }
            let (weekday, hour) = (weekday(day), (event.hour % 24) as usize);
            let is_in_time = filter.has_time(weekday, hour);
            let is_in_days = filter.has_day(day);
            let is_in_collection = filter.has_collection(place.collection);
            let is_app = filter.has_app(place.app);
            if is_app && is_in_collection && is_in_time {
                summary.add_to_day(day, place.collection, 1);
            }
            if is_app && is_in_collection && is_in_days {
                summary.hours[weekday][hour] += 1;
            }
            if !is_in_days || !is_in_time {
                continue;
            }
            if is_in_collection {
                let counts = apps.entry(place.app).or_default();
                *counts.entry(place.collection).or_default() += 1;
                summary.total += u32::from(is_app);
            }
            if let Some(origin) = event.origin
                && origin != place
                && (is_app || filter.has_app(origin.app))
                && (is_in_collection || filter.has_collection(origin.collection))
            {
                let mut places = [place, origin];
                places.sort();
                *ways.entry(places).or_default() += 1;
            }
        }

        older_by_day.retain(|day, count| *count > 0 && (first_day..=today).contains(day));
        older_by_app.retain(|_, count| *count > 0);
        if filter.collection.is_none() && filter.weekday.is_none() && filter.hour.is_none() {
            summary.add_older(history, filter, &older_by_day, &older_by_app, &mut apps);
        }
        let apps = apps.into_iter().map(|(key, counts)| App { key, counts });
        summary.apps = apps.collect();
        summary
            .apps
            .sort_by_key(|app| (Reverse(app.total()), app.key));
        let ways = ways
            .into_iter()
            .map(|(places, count)| Way { places, count });
        summary.ways = ways.collect();
        summary
            .ways
            .sort_by_key(|way| (Reverse(way.count), way.places));
        if !older_by_day.is_empty() || filter.span == Span::All && !older_by_app.is_empty() {
            summary.details_start = Some(first_event.unwrap_or(today));
        }
        summary
    }

    /// Adds the plain counts that are older than the events.
    fn add_older(
        &mut self,
        history: &History,
        filter: &Filter,
        by_day: &HashMap<i64, u32>,
        by_app: &HashMap<Key, u32>,
        apps: &mut HashMap<Key, Counts>,
    ) {
        if filter.app.is_none() {
            for (day, count) in by_day {
                self.add_to_day(*day, None, *count);
            }
        }
        let is_whole_time = filter.span == Span::All && filter.days.is_none();
        if is_whole_time {
            for (app, count) in by_app {
                *apps.entry(*app).or_default().entry(None).or_default() += count;
            }
        }
        self.total += match filter.app {
            Some(app) if is_whole_time => by_app.get(&app).copied().unwrap_or(0),
            Some(_) => 0,
            None if is_whole_time => {
                let known = u32::try_from(history.events.len()).unwrap_or(u32::MAX);
                history.total.saturating_sub(known)
            }
            None => {
                let days = by_day.iter().filter(|(day, _)| filter.has_day(**day));
                days.map(|(_, count)| count).sum()
            }
        };
    }

    fn add_to_day(&mut self, day: i64, collection: Option<Key>, count: u32) {
        let column = self
            .columns
            .partition_point(|column| column.days.last < day);
        if let Some(column) = self.columns.get_mut(column) {
            *column.counts.entry(collection).or_default() += count;
        }
    }

    /// The day of the week and the hour in which most happens.
    pub fn busiest(&self) -> Option<(usize, usize)> {
        let highest = self.highest_hour();
        let fields = (0..7).flat_map(|weekday| (0..24).map(move |hour| (weekday, hour)));
        let mut busiest = fields.filter(|(weekday, hour)| self.hours[*weekday][*hour] == highest);
        busiest.next().filter(|_| highest > 0)
    }

    pub fn highest_hour(&self) -> u32 {
        self.hours.iter().flatten().copied().max().unwrap_or(0)
    }
}

/// Monday is 0. The year 1970 started on a Thursday.
pub fn weekday(day: i64) -> usize {
    (day + 3).rem_euclid(7) as usize
}

/// Days, weeks or months, so that there are never too many.
fn columns(first: i64, last: i64) -> Vec<Days> {
    let mut columns = Vec::new();
    let distance = last - first;
    let mut start = first;
    if (31..26 * 7).contains(&distance) {
        start -= weekday(first) as i64;
    }
    while start <= last {
        let date = date_of(start);
        let days = if distance < 31 {
            Days {
                first: start,
                last: start,
            }
        } else if distance < 26 * 7 {
            Days {
                first: start,
                last: start + 6,
            }
        } else {
            Days {
                first: day_of(date.first_of_month()),
                last: day_of(date.last_of_month()),
            }
        };
        columns.push(Days {
            last: days.last.min(last),
            ..days
        });
        start = days.last + 1;
    }
    columns
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::activity::Opened;
    use serde_json::Value;

    /// The names in the test cases as numbers.
    fn key(name: &str) -> Key {
        let digits = name.bytes().map(|byte| format!("{byte:02x}"));
        Key::new(&format!("{:0<12}", digits.collect::<String>()))
    }

    fn place(app: &Value, collection: &Value) -> Option<Place> {
        Some(Place {
            app: key(app.as_str()?),
            collection: collection.as_str().map(key),
        })
    }

    fn counts(counts: &Value) -> Counts {
        let counts = counts.as_object().unwrap().iter();
        let name = |name: &String| (!name.is_empty()).then(|| key(name));
        counts
            .map(|(collection, count)| (name(collection), count.as_u64().unwrap() as u32))
            .collect()
    }

    fn fixture() -> Value {
        let text = include_str!(concat!(
            env!("CARGO_MANIFEST_DIR"),
            "/../shared/fixtures/activity-cases.json"
        ));
        serde_json::from_str(text).unwrap()
    }

    #[test]
    fn charts_pass_the_shared_cases() {
        let fixture = fixture();
        let today = fixture["today"].as_i64().unwrap();
        let number = |value: &Value| value.as_u64().unwrap() as u32;
        let day = |value: &Value| today + value.as_i64().unwrap();
        let events = fixture["events"].as_array().unwrap().iter();
        let by_app = fixture["countsByApp"].as_object().unwrap().iter();
        let by_day = fixture["countsByDay"].as_object().unwrap().iter();
        let history = History {
            events: events
                .map(|event| Opened {
                    hour: day(&event[0]) * 24 + event[1].as_i64().unwrap(),
                    place: place(&event[2], &event[3]).unwrap(),
                    origin: place(&event[4], &event[5]),
                })
                .collect(),
            counts_by_app: by_app
                .map(|(app, count)| (key(app), number(count)))
                .collect(),
            counts_by_day: by_day
                .map(|(day, count)| (today + day.parse::<i64>().unwrap(), number(count)))
                .collect(),
            total: number(&fixture["total"]),
        };
        for case in fixture["cases"].as_array().unwrap() {
            let name = case["name"].as_str().unwrap();
            let wanted = &case["filter"];
            let filter = Filter {
                span: match wanted["span"].as_str().unwrap() {
                    "week" => Span::Week,
                    "month" => Span::Month,
                    _ => Span::All,
                },
                collection: wanted["collection"].as_str().map(key),
                app: wanted["app"].as_str().map(key),
                days: wanted["days"].as_array().map(|days| Days {
                    first: day(&days[0]),
                    last: day(&days[1]),
                }),
                weekday: wanted["weekday"].as_u64().map(|weekday| weekday as usize),
                hour: wanted["hour"].as_u64().map(|hour| hour as usize),
            };
            let summary = Summary::new(&history, &filter, today);

            assert_eq!(summary.total, number(&case["total"]), "{name}: total");
            let columns = case["columns"].as_array().unwrap().iter().map(counts);
            let shown = summary.columns.iter().map(|column| column.counts.clone());
            assert!(shown.eq(columns), "{name}: {:?}", summary.columns);
            let mut hours = [[0; 24]; 7];
            for hour in case["hours"].as_array().unwrap() {
                hours[number(&hour[0]) as usize][number(&hour[1]) as usize] = number(&hour[2]);
            }
            assert_eq!(summary.hours, hours, "{name}: hours");
            let busiest = &case["busiest"];
            let busiest = (number(&busiest[0]) as usize, number(&busiest[1]) as usize);
            assert_eq!(summary.busiest(), Some(busiest), "{name}: busiest");
            let shown: HashMap<Key, Counts> = summary
                .apps
                .iter()
                .map(|app| (app.key, app.counts.clone()))
                .collect();
            let apps = case["apps"].as_object().unwrap().iter();
            let apps: HashMap<Key, Counts> =
                apps.map(|(app, used)| (key(app), counts(used))).collect();
            assert_eq!(shown, apps, "{name}: apps");
            assert!(summary.apps.is_sorted_by_key(|app| Reverse(app.total())));
            let shown: HashMap<[Place; 2], u32> = summary
                .ways
                .iter()
                .map(|way| (way.places, way.count))
                .collect();
            let ways = case["ways"].as_array().unwrap().iter().map(|way| {
                let mut places = [0, 2].map(|at| place(&way[at], &way[at + 1]).unwrap());
                places.sort();
                (places, number(&way[4]))
            });
            assert_eq!(shown, ways.collect(), "{name}: ways");
            let start = case["detailsStart"].as_i64().map(|start| today + start);
            assert_eq!(summary.details_start, start, "{name}: start of the details");
        }
    }

    #[test]
    fn columns_pass_the_shared_cases() {
        let fixture = fixture();
        let today = fixture["today"].as_i64().unwrap();
        // Here, weeks always start on a Monday.
        let cases = fixture["columnCases"].as_array().unwrap().iter();
        for case in cases.filter(|case| case["firstWeekday"] == 0) {
            let day = |value: &Value| today + value.as_i64().unwrap();
            let days = |value: &Value| Days {
                first: day(&value[0]),
                last: day(&value[1]),
            };
            let columns = columns(day(&case["first"]), day(&case["last"]));
            let count = case["count"].as_u64().unwrap() as usize;
            assert_eq!(columns.len(), count, "{}", case["name"]);
            assert_eq!(columns[0], days(&case["start"]), "{}", case["name"]);
            assert_eq!(columns[count - 1], days(&case["end"]), "{}", case["name"]);
        }
    }
}
