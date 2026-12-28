//! The page Activity: when somebody used which app. A click on anything in a chart shows only what
//! belongs to it.
mod charts;
mod ring;
mod ring_chart;
mod summary;
mod words;

use super::bubbles::Color;
use super::dialog::Question;
use super::icons::{Symbol, symbol};
use super::lively::Id;
use super::soft_values::SoftValues;
use super::widgets::{
    Help, Kind, PICTURE, button, column, control, danger, danger_zone, flow, group, lively, note,
    option, place_chip, section, segments,
};
use super::{INSET, LEFT, Part, Settings, embed_in_sight, page_width};
use crate::activity::{Key, Past, Place, hour_now};
use crate::platform::{Application, UiCommand};
use crate::style::SEMIBOLD;
use gpui::{
    AnyElement, Bounds, Context, Div, Entity, HighlightStyle, Pixels, Point, SharedString,
    StyledText, Task, Window, div, prelude::*, px, rgb,
};
use ring::Ring;
use std::cell::Cell;
use std::collections::HashSet;
use std::rc::Rc;
use std::time::{Duration, Instant};
use summary::{Counts, Days, Filter, Span, Summary};

/// Between two charts next to each other.
const GAP: f32 = 20.0;
/// How long a page rests between two parts of the same scrolling.
const PAUSE: Duration = Duration::from_millis(120);

/// A collection with something to show.
struct Group {
    key: Key,
    name: String,
    color: Color,
}

/// The app under the pointer, in the list or in the ring. In the ring, it also has a collection.
#[derive(Clone, Copy, PartialEq, Eq)]
struct Pointed {
    app: Key,
    node: Option<Place>,
}

#[derive(Clone, Copy)]
enum Chart {
    Days,
    Hours,
    Apps,
    Ring,
}

/// What the page shows, and what the user has chosen there.
pub struct Activity {
    /// Nothing until the controller has answered.
    past: Option<Past>,
    today: i64,
    /// All collections that the journal knows.
    known: HashSet<Key>,
    /// The collections in the order of the settings, but only those with something to show.
    groups: Vec<Group>,
    filter: Filter,
    has_chosen_span: bool,
    summary: Summary,
    ring: Ring,
    shows_all_apps: bool,

    // What the pointer is on. An app stands out in the list and in the ring at the same time.
    pointed_days: Option<Days>,
    pointed_hour: Option<(usize, usize)>,
    pointer: Point<Pixels>,
    pointed_app: Option<Pointed>,
    /// While the page scrolls, no app is the one under the pointer.
    scrolling: Option<Task<()>>,

    charts: [Entity<Part>; 4],
    grid: Rc<Cell<Bounds<Pixels>>>,
    /// Where the rows of the list and the circle are, if the page was at its beginning.
    list: Rc<Cell<Bounds<Pixels>>>,
    circle: Rc<Cell<Bounds<Pixels>>>,
    bars: SoftValues<charts::Bar>,
    fields: SoftValues<charts::Field>,
    rows: SoftValues<charts::Row>,
    lights: SoftValues<ring_chart::Light>,
    start: Instant,
}

impl Activity {
    pub fn new(settings: &Entity<Settings>, cx: &mut Context<Settings>) -> Self {
        Self {
            past: None,
            today: hour_now() / 24,
            known: HashSet::new(),
            groups: Vec::new(),
            filter: Filter::default(),
            has_chosen_span: false,
            summary: Summary::default(),
            ring: Ring::default(),
            shows_all_apps: false,
            pointed_days: None,
            pointed_hour: None,
            pointer: Point::default(),
            pointed_app: None,
            scrolling: None,
            charts: [
                Part::new(settings, Settings::days_chart, cx),
                Part::new(settings, Settings::hours_chart, cx),
                Part::new(settings, Settings::apps_chart, cx),
                Part::new(settings, Settings::ring_chart, cx),
            ],
            grid: Rc::default(),
            list: Rc::default(),
            circle: Rc::default(),
            bars: SoftValues::default(),
            fields: SoftValues::default(),
            rows: SoftValues::default(),
            lights: SoftValues::default(),
            start: Instant::now(),
        }
    }

    fn is_empty(&self) -> bool {
        self.past
            .as_ref()
            .is_none_or(|past| past.history.events.is_empty() && past.history.total == 0)
    }

    fn group(&self, key: Option<Key>) -> Option<&Group> {
        self.groups.iter().find(|group| Some(group.key) == key)
    }

    /// The parts of a count, in the order of the collections. What belongs to none of them comes last,
    /// without a collection.
    fn parts(&self, counts: &Counts) -> Vec<(Option<&Group>, u32)> {
        let count = |group: &Group| counts.get(&Some(group.key)).copied().unwrap_or(0);
        let mut parts: Vec<_> = self
            .groups
            .iter()
            .map(|group| (Some(group), count(group)))
            .collect();
        let known: u32 = parts.iter().map(|(_, count)| count).sum();
        parts.push((None, counts.values().sum::<u32>() - known));
        parts.retain(|(_, count)| *count > 0);
        parts
    }

    /// "64 times: Study 40, Work 24" or "64 times in Study".
    fn describe(&self, counts: &Counts) -> String {
        let parts = self.parts(counts);
        let total = words::times(parts.iter().map(|(_, count)| count).sum());
        match parts.as_slice() {
            [] | [(None, _)] => total,
            [(Some(group), _)] => format!("{total} in {}", group.name),
            parts => {
                let part = |(group, count): &(Option<&Group>, u32)| {
                    let name = group.map_or("others", |group| group.name.as_str());
                    format!("{name} {}", words::number(*count))
                };
                let parts: Vec<String> = parts.iter().map(part).collect();
                format!("{total}: {}", parts.join(", "))
            }
        }
    }

    fn summarize(&mut self) {
        let Some(past) = &self.past else {
            return;
        };
        self.summary = Summary::new(&past.history, &self.filter, self.today);
        let is_known = |way: &&summary::Way| way.places.iter().all(|place| place.app != Key::GONE);
        let ways: Vec<_> = self.summary.ways.iter().filter(is_known).copied().collect();
        let groups: Vec<Key> = self.groups.iter().map(|group| group.key).collect();
        self.ring = Ring::new(&ways, &groups);
        // Something that goes away does not say that the pointer has left it.
        let mut nodes = self.ring.nodes.iter();
        let mut apps = self.summary.apps.iter();
        self.pointed_app = self.pointed_app.filter(|pointed| match pointed.node {
            Some(place) => nodes.any(|node| node.place == place),
            None => apps.any(|app| app.key == pointed.app),
        });
    }

    fn choose(&mut self, change: impl FnOnce(&mut Filter)) {
        change(&mut self.filter);
        self.summarize();
    }
}

impl Settings {
    pub fn set_past(&mut self, past: Past, cx: &mut Context<Self>) {
        let me = &mut self.activity;
        me.today = hour_now() / 24;
        let places = past.history.events.iter();
        me.known = places.filter_map(|event| event.place.collection).collect();
        let first_day = past.history.events.iter().map(|event| event.day()).min();
        let has_older = past.history.total as usize > past.history.events.len();
        me.past = Some(past);
        if !me.is_empty() && !std::mem::replace(&mut me.has_chosen_span, true) {
            // Right after the update that brought the journal, only the plain counts have something to
            // show.
            let is_new = first_day.is_none_or(|day| day > me.today - 6);
            if is_new && has_older {
                me.filter.span = Span::All;
            }
        }
        if me.is_empty() {
            me.filter = Filter::default();
            me.has_chosen_span = false;
        }
        self.name_collections();
        self.activity.summarize();
        cx.notify();
    }

    /// Collections can get another name, order or color while the page is open, and one can go.
    pub(super) fn update_collections(&mut self) {
        let keys = |me: &Activity| me.groups.iter().map(|group| group.key).collect::<Vec<_>>();
        let before = keys(&self.activity);
        self.name_collections();
        if keys(&self.activity) != before {
            self.activity.summarize();
        }
    }

    fn name_collections(&mut self) {
        let me = &mut self.activity;
        let Some(past) = &me.past else {
            return;
        };
        let groups = self.data.collections.iter().filter_map(|collection| {
            let mut known = past.collections.iter();
            let (key, _) = known.find(|(_, id)| **id == collection.id)?;
            me.known.contains(key).then(|| Group {
                key: *key,
                name: collection.name.clone(),
                color: Color::of_collection(collection.color),
            })
        });
        me.groups = groups.collect();
        // Nobody could see or remove a filter for a collection that is gone.
        if me.filter.collection.is_some() && me.group(me.filter.collection).is_none() {
            me.filter.collection = None;
        }
    }

    /// An app in the charts, even if the settings do not list it.
    fn used_app(&self, key: Key) -> Application {
        let past = self.activity.past.as_ref();
        let id = past.and_then(|past| past.apps.get(&key));
        let app = id.and_then(|id| self.data.apps.iter().find(|app| app.id == *id));
        app.cloned().unwrap_or_else(|| Application {
            name: id
                .map_or("Removed apps", |id| id.trim_end_matches(".desktop"))
                .to_owned(),
            ..Application::default()
        })
    }

    pub fn activity_page(&mut self, window: &mut Window, cx: &mut Context<Self>) -> Div {
        let p = self.palette;
        if self.activity.past.is_none() {
            return div();
        }
        if self.activity.is_empty() {
            let nothing = "Nothing here yet. Open some apps with the switcher.";
            return column()
                .child(div().text_color(p.secondary).child(nothing))
                .child(self.recording(cx));
        }
        let width = page_width(window);
        let half = (width - GAP) / 2.0;
        let chart = |chart: Chart, width: f32, height: f32| {
            let chart = self.activity.charts[chart as usize].clone();
            embed_in_sight(chart, width, height)
        };
        let apps = div()
            .flex()
            .items_start()
            .gap(px(GAP))
            .child(chart(Chart::Apps, half, self.apps_height()))
            .child(chart(Chart::Ring, half, ring_chart::height(half)));
        column()
            .on_scroll(cx.listener(|me, _, window, cx| me.activity_scrolls(window, cx)))
            .child(chart(Chart::Days, width, charts::DAYS))
            .child(chart(Chart::Hours, width, charts::HOURS))
            .child(apps)
            .child(self.recording(cx))
            .child(self.clearing(cx))
    }

    fn recording(&self, cx: &Context<Self>) -> Div {
        let about = "With the hour, the collection and the app before. All of it stays on this \
                     computer, for a year at most, and decides which icons are larger.";
        let switch = option(
            "track",
            "Remember which apps you open",
            self.data.options.track,
            Help::None,
            self,
            cx,
        );
        section("Recording", about, self.palette)
            .child(group([switch.into_any_element()], self.palette))
    }

    fn clearing(&self, cx: &Context<Self>) -> Div {
        let p = self.palette;
        let clear = button(
            "usage-clear",
            "Clear Statistics...",
            Kind::Danger,
            true,
            Help::None,
            self,
            cx,
            |me, window, cx| {
                let question = Question::new("Clear the statistics?")
                    .loses(["All counts of the apps you have opened, and when you opened them"])
                    .keeps(["Your collections and settings"])
                    .answer("Clear Statistics", |me, _, _| me.send(UiCommand::ClearPast))
                    .or_cancel();
                me.ask(question, window, cx);
            },
        );
        let about = "Deletes all counts. Your collections and settings stay.";
        danger_zone([danger("Clear the statistics", about, clear, p)], p)
    }

    // Filters

    /// Which part of the past the page shows, as controls and as a sentence. It stays in place while the
    /// charts scroll.
    pub fn activity_filters(&self, cx: &Context<Self>) -> Option<Div> {
        let p = self.palette;
        let me = &self.activity;
        if me.is_empty() {
            return None;
        }
        let filter = me.filter;
        let spans = [
            ("7 Days", Span::Week),
            ("30 Days", Span::Month),
            ("All Time", Span::All),
        ];
        let time = segments("Time", spans, filter.span, self, cx, |me, span| {
            me.activity.choose(|filter| {
                filter.span = span;
                filter.days = None;
            });
        });
        let collections = me.groups.iter().filter(|_| me.groups.len() > 1);
        let collections = collections.map(|group| {
            let key = group.key;
            let on = filter.collection == Some(key);
            let id = ("activity-collection", key.0 as usize);
            let name = group.name.clone();
            place_chip(id, name, group.color, on, self, cx, move |me, _, _| {
                me.activity
                    .choose(|filter| filter.collection = (!on).then_some(key));
            })
        });
        let app = filter.app.map(|app| self.used_app(app).name);
        let days = filter.days.map(words::name_of);
        let hours = words::time(filter.weekday, filter.hour);
        let choices = [
            self.choice("app", app.clone(), cx, |filter| filter.app = None),
            self.choice("days", days, cx, |filter| filter.days = None),
            self.choice("time", hours, cx, |filter| {
                filter.weekday = None;
                filter.hour = None;
            }),
        ];
        let controls = flow(8.0)
            .child(time.mr(px(6.0)))
            .children(collections)
            .children(choices.into_iter().flatten());

        let collection = me.group(filter.collection);
        let sentence = words::sentence(
            me.summary.total,
            app.as_deref(),
            collection.map(|group| group.name.as_str()),
            &filter,
        );
        let mut text = String::new();
        let mut important = Vec::new();
        for (part, is_important) in &sentence {
            let start = text.len();
            text.push_str(part);
            if *is_important {
                let style = HighlightStyle {
                    color: Some(p.label.into()),
                    font_weight: Some(SEMIBOLD),
                    ..HighlightStyle::default()
                };
                important.push((start..text.len(), style));
            }
        }
        let sentence = div()
            .text_size(px(15.0))
            .line_height(px(19.0))
            .text_color(p.secondary)
            .child(StyledText::new(text).with_highlights(important));
        let limit = me.summary.details_start.map(|day| {
            let day = words::short_date(day);
            note(format!("Before {day}, only totals were counted."), p)
        });
        let filters = column()
            .flex_shrink_0()
            .gap(px(12.0))
            .pl(px(LEFT))
            .pr(px(INSET))
            .py(px(14.0))
            .border_b_1()
            .border_color(p.line)
            .child(controls)
            .child(column().gap(px(3.0)).child(sentence).children(limit));
        Some(filters)
    }

    /// Something that was chosen in a chart, with a cross to take it away.
    fn choice(
        &self,
        id: &'static str,
        name: Option<String>,
        cx: &Context<Self>,
        remove: fn(&mut Filter),
    ) -> Option<AnyElement> {
        let p = self.palette;
        let name = SharedString::from(words::capital(&name?));
        let help = "Remove this filter";
        let white = rgb(0xffffff);
        let chip = control(id, name.clone(), true, help, p, cx, move |me, _, _, _| {
            me.activity.choose(remove);
        });
        let chip = chip
            .h(px(27.0))
            .pl(px(11.0))
            .pr(px(9.0))
            .gap(px(5.0))
            .rounded(px(13.5))
            .bg(p.accent)
            .text_color(white);
        let chip = lively(chip, Id::new(("filter", id)), 13.5, white.alpha(PICTURE))
            .child(div().max_w(px(240.0)).truncate().child(name))
            .child(symbol(Symbol::Close, 10.0));
        Some(chip.into_any_element())
    }

    // The app under the pointer

    /// The list and the ring show the same app.
    fn point_at_app(&mut self, pointer: Option<Point<Pixels>>, cx: &mut Context<Self>) {
        let is_still = self.activity.scrolling.is_none();
        let pointed = pointer
            .filter(|_| is_still)
            .and_then(|pointer| self.app_at(pointer));
        if self.activity.pointed_app != pointed {
            self.activity.pointed_app = pointed;
            self.redraw(Chart::Apps, cx);
            self.redraw(Chart::Ring, cx);
        }
    }

    fn app_at(&self, pointer: Point<Pixels>) -> Option<Pointed> {
        if !self.scroll.bounds().contains(&pointer) {
            return None;
        }
        let me = &self.activity;
        let place = pointer - self.scroll.offset();
        let (list, circle) = (me.list.get(), me.circle.get());
        if list.contains(&place) {
            let row = f32::from(place.y - list.top()) / charts::ROW;
            let app = me.summary.apps.get(row as usize)?.key;
            return Some(Pointed { app, node: None });
        }
        let place = circle.contains(&place).then(|| place - circle.origin)?;
        let node = me.ring.nodes[ring_chart::node_at(&me.ring, circle, place)?].place;
        Some(Pointed {
            app: node.app,
            node: Some(node),
        })
    }

    /// Another app is below the pointer all the time then. Only the last one counts.
    pub(super) fn activity_scrolls(&mut self, window: &mut Window, cx: &mut Context<Self>) {
        self.point_at_app(None, cx);
        self.activity.scrolling = Some(cx.spawn_in(window, async move |me, cx| {
            cx.background_executor().timer(PAUSE).await;
            let _ = me.update_in(cx, |me, window, cx| {
                me.activity.scrolling = None;
                me.point_at_app(Some(window.mouse_position()), cx);
            });
        }));
    }

    /// Draws only this chart again.
    fn redraw(&self, chart: Chart, cx: &mut Context<Self>) {
        self.activity.charts[chart as usize].update(cx, |_, cx| cx.notify());
    }
}
