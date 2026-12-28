//! Days, hours and apps.
use super::summary::{App, Counts, Days, weekday};
use super::{Chart, Settings, words};
use crate::activity::Key;
use crate::icons::icon;
use crate::motion::Kind;
use crate::settings::lively::{Id, giving_way, highlight, ink, leaning, pointed_at, pointer_place};
use crate::settings::page_width;
use crate::settings::widgets::{
    CORNER, Help, LEAN, ROW as LIT, column, control, note, plate, row, title,
};
use crate::style::{Palette, SEMIBOLD};
use gpui::{
    AnyElement, App as Program, Bounds, ClickEvent, Context, Div, Pixels, Point, Rgba, Window,
    canvas, div, fill, outline, point, prelude::*, px, rgb, size,
};
use std::collections::BTreeMap;

/// Height of the title of a chart with the space below it.
pub const HEADING: f32 = 16.0 + 4.0 + 15.0 + 10.0;
/// Space around a chart.
const EDGE: f32 = 14.0;

/// Height of the highest column, and of everything around it.
const COLUMN: f32 = 96.0;
const DAY: f32 = COLUMN + 42.0;
pub const DAYS: f32 = HEADING + DAY + 2.0 * EDGE;
/// From this number on, there is not enough space for all numbers and names.
const CROWDED: usize = 14;

/// An hour of the week.
const HOUR: f32 = 21.0;
const WEEKDAYS: f32 = 38.0;
pub const HOURS: f32 = HEADING + 7.0 * HOUR + 4.0 + 14.0 + 2.0 * EDGE;

/// An app in the list.
pub const ROW: f32 = 30.0;
const FEW_APPS: usize = 8;
/// How many rows are ready above and below those in sight, for the Tab key and for fast scrolling.
const READY: f32 = 5.0;

/// The height of a part of a column, and how much its background is lit.
#[derive(Clone, Copy, PartialEq, Eq, PartialOrd, Ord)]
pub enum Bar {
    Part(i64, Option<Key>),
    Light(i64),
}

#[derive(Clone, Copy, PartialEq, Eq, PartialOrd, Ord)]
pub enum Field {
    Hour(usize, usize),
    /// How much the fields react to the pointer.
    Pull,
}

#[derive(Clone, Copy, PartialEq, Eq, PartialOrd, Ord)]
pub enum Row {
    Place(Key),
    Part(Key, Option<Key>),
    Light(Key),
}

/// A chart with one line that says the most important thing about it.
pub fn chart(name: &'static str, fact: String, content: Div, p: Palette) -> AnyElement {
    let heading = column()
        .gap(px(4.0))
        .child(title(name))
        .child(note(fact, p).truncate());
    column()
        .size_full()
        .gap(px(10.0))
        .child(heading)
        .child(content)
        .into_any_element()
}

/// Counts of apps that belong to no collection.
fn gray(p: Palette) -> Rgba {
    p.ink(0.24)
}

/// Enough space for a number and all smaller ones, so that the bars start at the same place.
fn width_of(number: &str) -> f32 {
    let widths = number
        .chars()
        .map(|sign| if sign == ',' { 4.0 } else { 9.0 });
    widths.sum::<f32>().max(26.0)
}

/// Text that is wider than its place, centered above or below it.
fn wide(text: String) -> Div {
    div()
        .w(px(0.0))
        .flex()
        .justify_center()
        .whitespace_nowrap()
        .child(text)
}

impl Settings {
    fn colored(&self, counts: &Counts) -> Vec<(Option<Key>, Rgba, u32)> {
        let parts = self.activity.parts(counts).into_iter();
        let color = |group: Option<&super::Group>| {
            group.map_or_else(|| gray(self.palette), |group| rgb(group.color.0))
        };
        parts
            .map(|(group, count)| (group.map(|group| group.key), color(group), count))
            .collect()
    }

    // Days

    pub(super) fn days_chart(&mut self, window: &mut Window, cx: &mut Context<Self>) -> AnyElement {
        let p = self.palette;
        let columns = std::mem::take(&mut self.activity.summary.columns);
        let sum = |counts: &Counts| counts.values().sum::<u32>();
        let highest = columns.iter().map(|column| sum(&column.counts)).max();
        let highest = highest.unwrap_or(0).max(1) as f32;
        let mut goals = BTreeMap::new();
        for column in &columns {
            let day = column.days.first;
            let parts = self.activity.parts(&column.counts);
            let gaps = parts.len().saturating_sub(1) as f32 * 2.0;
            let total = sum(&column.counts).max(1) as f32;
            for (group, count) in parts {
                let height = (COLUMN * total / highest - gaps) * count as f32 / total;
                let key = Bar::Part(day, group.map(|group| group.key));
                goals.insert(key, f64::from(height.max(1.0)));
            }
        }
        if let Some(days) = self.activity.filter.days {
            goals.insert(Bar::Light(days.first), 0.18);
        }
        if let Some(days) = self.activity.pointed_days {
            let light = goals.entry(Bar::Light(days.first)).or_insert(0.0);
            *light = light.max(f64::from(LIT) * Kind::Highlight.strength());
        }
        self.activity.bars.goals = goals;
        let kind = |bar: &Bar| match bar {
            Bar::Part(..) => Kind::Page,
            Bar::Light(_) => Kind::Highlight,
        };
        self.activity.bars.animate(kind, window, cx);

        let fact = self.fact_about_days(&columns);
        let kind = match columns.first().map_or(1, |column| column.days.count()) {
            1 => "Days",
            2..=7 => "Weeks",
            _ => "Months",
        };
        let bars = columns.iter().enumerate().map(|(index, column)| {
            let has_name = if columns.len() <= CROWDED {
                true
            } else if column.days.count() == 1 {
                weekday(column.days.first) == 0
            } else {
                (columns.len() - 1 - index).is_multiple_of(5)
            };
            self.column(column.days, &column.counts, has_name, columns.len(), cx)
        });
        let bars = plate(p).child(row().h(px(DAY)).items_stretch().children(bars));
        let chart = chart(kind, fact, bars, p);
        self.activity.summary.columns = columns;
        chart
    }

    fn fact_about_days(&self, columns: &[super::summary::Column]) -> String {
        let chosen = self.activity.pointed_days.or(self.activity.filter.days);
        if let Some(column) = columns.iter().find(|column| Some(column.days) == chosen) {
            let name = words::capital(&words::name_of(column.days));
            return format!("{name}, {}", self.activity.describe(&column.counts));
        }
        // Days before the first count say nothing about a usual day.
        let unused = columns
            .iter()
            .take_while(|column| column.counts.is_empty())
            .count();
        let used = &columns[unused % columns.len().max(1)..];
        let days = used.iter().map(|column| column.days.count()).sum();
        let total = used.iter().flat_map(|column| column.counts.values()).sum();
        words::per_day(total, days)
    }

    fn column(
        &self,
        days: Days,
        counts: &Counts,
        has_name: bool,
        among: usize,
        cx: &Context<Self>,
    ) -> AnyElement {
        let p = self.palette;
        let me = &self.activity;
        let is_pointed_at = me.pointed_days == Some(days);
        let is_chosen = me.filter.days == Some(days);
        let is_lit = is_pointed_at || is_chosen;
        let is_crowded = among > CROWDED;
        let total: u32 = counts.values().sum();
        let mut parts = Vec::new();
        for (key, color, _) in self.colored(counts).into_iter().rev() {
            let height = me.bars.get(&Bar::Part(days.first, key)) as f32;
            let part = div().w_full().h(px(height)).bg(color);
            parts.push(part.when(parts.is_empty(), |part| part.rounded_t(px(4.0))));
        }
        let bar = column()
            .w_full()
            .max_w(px(26.0))
            .gap(px(2.0))
            .children(parts);
        let number = wide(words::number(total))
            .pb(px(4.0))
            .when(total == 0, |number| number.text_color(p.secondary))
            .when(is_crowded && !is_lit, |number| number.invisible());
        let name = wide(words::short_name(days, among))
            .pt(px(5.0))
            .text_color(if is_lit { p.label } else { p.secondary })
            .when(!has_name, |name| name.invisible());
        let choose = move |me: &mut Self, _, _: &mut Window, _: &mut Context<Self>| {
            me.activity
                .choose(|filter| filter.days = (!is_chosen).then_some(days));
        };
        let id = ("activity-days", days.first as usize);
        let mark = Id::new(id);
        control(id, words::name_of(days), true, Help::None, p, cx, choose)
            .aria_value(me.describe(counts))
            .flex_1()
            .min_w_0()
            .flex_col()
            .justify_end()
            .rounded(px(7.0))
            .bg(p.accent.alpha(me.bars.get(&Bar::Light(days.first)) as f32))
            .when(me.filter.days.is_some() && !is_lit, |column| {
                column.opacity(0.45)
            })
            .child(giving_way(mark))
            .child(number)
            .child(
                row()
                    .w_full()
                    .justify_center()
                    .px(px(if is_crowded { 2.5 } else { 8.0 }))
                    .child(bar),
            )
            .child(div().w_full().h(px(1.0)).bg(p.ink(0.15)))
            .child(name)
            .child(pointed_at(cx.listener(
                move |me, is_there: &bool, _, cx| {
                    let pointed = &mut me.activity.pointed_days;
                    if *is_there {
                        *pointed = Some(days);
                    } else if *pointed == Some(days) {
                        *pointed = None;
                    }
                    me.redraw(Chart::Days, cx);
                },
            )))
            .into_any_element()
    }

    // Hours

    /// The usual week: a field for each hour, darker if more happens in it. The fields come closer to the
    /// pointer.
    pub(super) fn hours_chart(
        &mut self,
        window: &mut Window,
        cx: &mut Context<Self>,
    ) -> AnyElement {
        let p = self.palette;
        let me = &mut self.activity;
        let highest = me.summary.highest_hour().max(1) as f32;
        let mut goals = BTreeMap::new();
        for (weekday, hours) in me.summary.hours.iter().enumerate() {
            for (hour, count) in hours.iter().enumerate().filter(|(_, count)| **count > 0) {
                let is_shown = me.filter.weekday.is_none_or(|chosen| chosen == weekday)
                    && me.filter.hour.is_none_or(|chosen| chosen == hour);
                let strength = 0.2 + 0.8 * (*count as f32 / highest).sqrt();
                let strength = strength * if is_shown { 1.0 } else { 0.35 };
                goals.insert(Field::Hour(weekday, hour), f64::from(strength));
            }
        }
        if me.pointed_hour.is_some() {
            goals.insert(Field::Pull, 1.0);
        }
        me.fields.goals = goals;
        let kind = |field: &Field| match field {
            Field::Hour(..) => Kind::Page,
            Field::Pull => Kind::Lean,
        };
        me.fields.animate(kind, window, cx);

        let names = (0..7).map(|weekday| self.weekday(weekday, cx));
        let pointed = self.activity.pointed_hour.map(|(_, hour)| hour);
        let hours = (0..24).map(|hour| {
            let is_shown = pointed.map_or(hour % 3 == 0, |pointed| pointed == hour);
            let name = wide(hour.to_string()).when(!is_shown, |name| name.invisible());
            row().flex_1().justify_center().child(name)
        });
        let hours = row()
            .h(px(14.0))
            .text_size(px(10.0))
            .text_color(if pointed.is_some() {
                p.label
            } else {
                p.secondary
            })
            .children(hours);
        let week = column()
            .flex_1()
            .min_w_0()
            .gap(px(4.0))
            .child(self.fields(cx))
            .child(hours);
        let names = column().w(px(WEEKDAYS)).flex_shrink_0().children(names);
        let week = plate(p).child(row().items_start().child(names).child(week));
        chart("Hours", self.fact_about_hours(), week, p)
    }

    fn fact_about_hours(&self) -> String {
        let me = &self.activity;
        let hours = &me.summary.hours;
        let chosen = me.pointed_hour.map(|(weekday, hour)| (weekday, Some(hour)));
        let chosen = chosen.or(me.filter.weekday.map(|weekday| (weekday, me.filter.hour)));
        let name = words::weekday_name;
        match (chosen, me.summary.busiest()) {
            (Some((weekday, Some(hour))), _) => format!(
                "{}s from {}, {}",
                name(weekday),
                words::hours(hour),
                words::times(hours[weekday][hour])
            ),
            (Some((weekday, None)), _) => {
                let total = hours[weekday].iter().sum();
                format!("{}s, {}", name(weekday), words::times(total))
            }
            (None, Some((weekday, hour))) => {
                format!("Most on {}s from {}", name(weekday), words::hours(hour))
            }
            (None, None) => "No hours in this time".to_owned(),
        }
    }

    fn weekday(&self, weekday: usize, cx: &Context<Self>) -> AnyElement {
        let p = self.palette;
        let me = &self.activity;
        let is_chosen = me.filter.weekday == Some(weekday) && me.filter.hour.is_none();
        let is_part = me.filter.weekday == Some(weekday);
        let is_pointed_at = me.pointed_hour.is_some_and(|(day, _)| day == weekday);
        let name = words::weekday_name(weekday);
        let total = me.summary.hours[weekday].iter().sum();
        let id = ("activity-weekday", weekday);
        let mark = Id::new(id);
        control(id, name, true, Help::None, p, cx, move |me, _, _, _| {
            me.activity.choose(|filter| {
                filter.weekday = (!is_chosen).then_some(weekday);
                filter.hour = None;
            });
        })
        .aria_value(words::times(total))
        .h(px(HOUR))
        .rounded(px(4.0))
        .text_color(if is_part || is_pointed_at {
            p.label
        } else {
            p.secondary
        })
        .when(is_part, |name| name.font_weight(SEMIBOLD))
        // Only the text reacts to the pointer.
        .child(highlight(mark, 4.0, p.label.alpha(0.0)))
        .child(ink(mark, p.label))
        .child(&name[..3])
        .into_any_element()
    }

    fn fields(&self, cx: &Context<Self>) -> impl IntoElement {
        let p = self.palette;
        let me = &self.activity;
        let color = me
            .group(me.filter.collection)
            .map_or(p.accent, |group| rgb(group.color.0));
        let strength = |field: usize| me.fields.get(&Field::Hour(field / 24, field % 24)) as f32;
        let strengths: Vec<f32> = (0..7 * 24).map(strength).collect();
        let pull = me.fields.get(&Field::Pull) as f32;
        let (pointer, pointed) = (me.pointer, me.pointed_hour);
        let grid = me.grid.clone();
        let picture = canvas(
            move |area, _, _| grid.set(area),
            move |area, (), window, _| {
                for (index, strength) in strengths.iter().enumerate() {
                    let (place, nearness) = field_place(area, index, pointer, pull);
                    let empty = fill(place, p.ink(0.055 + 0.05 * nearness));
                    window.paint_quad(empty.corner_radii(px(4.0)));
                    if *strength > 0.0 {
                        let full = fill(place, color.alpha(*strength));
                        window.paint_quad(full.corner_radii(px(4.0)));
                    }
                    if pointed == Some((index / 24, index % 24)) {
                        let border = outline(place, p.accent.alpha(pull), Default::default());
                        window.paint_quad(border.corner_radii(px(4.0)).border_widths(px(2.0)));
                    }
                }
            },
        );
        div()
            .id("activity-hours")
            .w_full()
            .relative()
            .h(px(7.0 * HOUR))
            .on_click(cx.listener(|me, click: &ClickEvent, _, cx| {
                let Some((weekday, hour)) = me.hour_at(click.position()) else {
                    return;
                };
                me.activity.choose(|filter| {
                    let time = (Some(weekday), Some(hour));
                    let is_chosen = (filter.weekday, filter.hour) == time;
                    (filter.weekday, filter.hour) = if is_chosen { (None, None) } else { time };
                });
                cx.notify();
            }))
            .child(picture.size_full())
            .child(pointer_place(cx.listener(|me, place, _, cx| {
                me.point_at_hour(*place, cx);
            })))
    }

    /// The weekday and the hour of the field that is there.
    fn hour_at(&self, pointer: Point<Pixels>) -> Option<(usize, usize)> {
        let area = self.activity.grid.get();
        let place = pointer - area.origin;
        let row = (f32::from(place.y) / HOUR).floor();
        let hour = (place.x / area.size.width * 24.0).floor();
        let is_inside = (0.0..7.0).contains(&row) && (0.0..24.0).contains(&hour);
        is_inside.then_some((row as usize, hour as usize))
    }

    fn point_at_hour(&mut self, pointer: Option<Point<Pixels>>, cx: &mut Context<Self>) {
        self.activity.pointed_hour = pointer.and_then(|pointer| self.hour_at(pointer));
        // On the way out, the fields go back from where the pointer was.
        if let Some(pointer) = pointer {
            self.activity.pointer = pointer;
        }
        self.redraw(Chart::Hours, cx);
    }

    // Apps

    pub(super) fn apps_height(&self) -> f32 {
        let count = self.activity.summary.apps.len();
        let rows = self.shown_apps().max(1) + usize::from(count > FEW_APPS);
        HEADING + rows as f32 * ROW + 12.0
    }

    fn shown_apps(&self) -> usize {
        let count = self.activity.summary.apps.len();
        if self.activity.shows_all_apps {
            count
        } else {
            count.min(FEW_APPS)
        }
    }

    /// The most used apps. The bars have the colors of the collections.
    pub(super) fn apps_chart(&mut self, window: &mut Window, cx: &mut Context<Self>) -> AnyElement {
        let p = self.palette;
        let shown = self.shown_apps();
        let apps = std::mem::take(&mut self.activity.summary.apps);
        let width = ((page_width(window) - super::GAP) / 2.0 * 0.31).min(110.0);
        let highest = apps.first().map_or(1, |app| app.total()).max(1);
        let numbers = width_of(&words::number(highest));
        let highest = highest as f32;
        self.activity.rows.goals.clear();
        for (index, app) in apps.iter().take(shown).enumerate() {
            let place = Row::Place(app.key);
            self.activity.rows.place(place, index as f64);
            let parts = self.activity.parts(&app.counts);
            let gaps = parts.len().saturating_sub(1) as f32 * 2.0;
            let total = app.total().max(1) as f32;
            let length = (width * total / highest).max(3.0 + gaps) - gaps;
            let parts: Vec<_> = parts
                .into_iter()
                .map(|(group, count)| (group.map(|group| group.key), count))
                .collect();
            for (group, count) in parts {
                let length = (length * count as f32 / total).max(1.0);
                let part = Row::Part(app.key, group);
                self.activity.rows.goals.insert(part, f64::from(length));
            }
        }
        let pointed = self.activity.pointed_app.map(|pointed| pointed.app);
        if let Some(app) = pointed {
            self.activity.rows.goals.insert(Row::Light(app), 1.0);
        }
        let kind = |row: &Row| match row {
            Row::Light(_) => Kind::Highlight,
            _ => Kind::Page,
        };
        self.activity.rows.animate(kind, window, cx);

        let chosen = pointed.or(self.activity.filter.app);
        let fact = match apps.iter().find(|app| Some(app.key) == chosen) {
            Some(app) => self.activity.describe(&app.counts),
            None if apps.len() == 1 => "One app".to_owned(),
            None => format!("{} different ones", apps.len()),
        };
        let nothing = "No apps in this time.";
        let rows = div()
            .id("activity-apps")
            .relative()
            .h(px(shown.max(1) as f32 * ROW))
            .map(|rows| {
                if apps.is_empty() {
                    rows.p(px(7.0)).text_color(p.secondary).child(nothing)
                } else {
                    rows.child(self.app_rows(shown, [width, numbers], cx).size_full())
                }
            })
            .child(pointer_place(cx.listener(|me, place, _, cx| {
                me.point_at_app(*place, cx);
            })));
        let is_open = self.activity.shows_all_apps;
        let more = (apps.len() > FEW_APPS).then(|| {
            let name = if is_open {
                "Show Fewer".to_owned()
            } else {
                format!("Show All {} Apps", apps.len())
            };
            control(
                "activity-more",
                name.clone(),
                true,
                Help::None,
                p,
                cx,
                move |me, _, _, _| me.activity.shows_all_apps = !is_open,
            )
            .h(px(ROW))
            .px(px(8.0))
            .rounded(px(7.0))
            .text_color(p.link)
            .child(highlight(Id::new("more"), 7.0, p.accent.alpha(LIT)))
            .child(leaning(Id::new("more"), LEAN))
            .child(name)
        });
        self.activity.summary.apps = apps;
        let list = column()
            .relative()
            .p(px(6.0))
            .rounded(px(CORNER))
            .bg(p.card)
            .child(rows)
            .children(more);
        chart("Apps", fact, list, p)
    }

    /// Draws only the rows in sight, because there can be hundreds. The widths are the space for the bar
    /// and for the number.
    fn app_rows(
        &self,
        shown: usize,
        widths: [f32; 2],
        cx: &Context<Self>,
    ) -> gpui::Canvas<Vec<AnyElement>> {
        let me = cx.entity();
        let scroll = self.scroll.clone();
        let place = self.activity.list.clone();
        let draw = move |area: Bounds<Pixels>, window: &mut Window, cx: &mut Program| {
            place.set(Bounds::new(area.origin - scroll.offset(), area.size));
            let sight = window.content_mask().bounds;
            let above = (sight.top() - area.top()) / px(ROW) - READY;
            let below = (sight.bottom() - area.top()) / px(ROW) + READY;
            let mut rows = me.update(cx, |me, cx| {
                let apps = me.activity.summary.apps.iter().take(shown);
                // A row can be on its way to a new place.
                let places = apps.map(|app| {
                    let place = me.activity.rows.get(&Row::Place(app.key)) as f32;
                    (app, place)
                });
                let in_sight = places.filter(|(_, place)| (above - 1.0..below).contains(place));
                let rows = in_sight.map(|(app, place)| (me.app_row(app, widths, cx), place));
                rows.collect::<Vec<_>>()
            });
            let space = size(area.size.width, px(ROW)).into();
            for (row, place) in &mut rows {
                let corner = area.origin + point(px(0.0), px(*place * ROW));
                row.prepaint_as_root(corner, space, window, cx);
            }
            rows.into_iter().map(|(row, _)| row).collect()
        };
        canvas(draw, |_, rows: Vec<AnyElement>, window, cx| {
            for mut row in rows {
                row.paint(window, cx);
            }
        })
    }

    fn app_row(&self, used: &App, widths: [f32; 2], cx: &Context<Self>) -> AnyElement {
        let p = self.palette;
        let me = &self.activity;
        let (key, counts) = (used.key, &used.counts);
        let app = self.used_app(key);
        let light = me.rows.get(&Row::Light(key)) as f32;
        let is_chosen = me.filter.app == Some(key);
        let is_dimmed = me.filter.app.is_some() && !is_chosen;
        let strength = if is_chosen {
            0.22
        } else {
            light * LIT * Kind::Highlight.strength() as f32
        };
        let mut parts: Vec<Div> = self
            .colored(counts)
            .into_iter()
            .map(|(group, color, _)| {
                let length = me.rows.get(&Row::Part(key, group)) as f32;
                div().flex_shrink_0().w(px(length)).h_full().bg(color)
            })
            .collect();
        if let Some(last) = parts.pop() {
            parts.push(last.rounded_r(px(4.0)));
        }
        let icon = icon(&self.theme, &app.icon, &app.name, 20.0, 1.0, p);
        let icon = row()
            .size(px(22.0))
            .flex_shrink_0()
            .justify_center()
            .child(icon);
        let choose = move |me: &mut Self, _, _: &mut Window, _: &mut Context<Self>| {
            me.activity
                .choose(|filter| filter.app = (!is_chosen).then_some(key));
        };
        let id = ("activity-app", key.0 as usize);
        control(id, app.name.clone(), true, Help::None, p, cx, choose)
            .aria_value(me.describe(counts))
            .w_full()
            .h(px(ROW))
            .px(px(8.0))
            .gap(px(8.0))
            .rounded(px(7.0))
            .bg(p.accent.alpha(strength.min(1.0)))
            .opacity(if is_dimmed { 0.45 + 0.55 * light } else { 1.0 })
            .child(icon)
            .child(div().flex_1().min_w_0().truncate().child(app.name))
            .child(
                row()
                    .flex_shrink_0()
                    .w(px(widths[0]))
                    .h(px(10.0))
                    .gap(px(2.0))
                    .children(parts),
            )
            .child(
                div()
                    .flex_shrink_0()
                    .w(px(widths[1]))
                    .text_right()
                    .child(words::number(used.total())),
            )
            .into_any_element()
    }
}

/// Where the field of an hour is, and how near the pointer is to it, from 0 to 1.
fn field_place(
    area: Bounds<Pixels>,
    index: usize,
    pointer: Point<Pixels>,
    pull: f32,
) -> (Bounds<Pixels>, f32) {
    let width = area.size.width / 24.0;
    let center = area.origin
        + point(
            width * ((index % 24) as f32 + 0.5),
            px(HOUR) * ((index / 24) as f32 + 0.5),
        );
    let way = pointer - center;
    let distance = f32::from(way.x).hypot(way.y.into());
    let nearness = pull * (1.0 - distance / 70.0).max(0.0);
    let growth = px(nearness * nearness * 5.0 - 3.0);
    let field = size(width + growth, px(HOUR) + growth);
    let corner = center - point(field.width / 2.0, field.height / 2.0);
    (Bounds::new(corner, field), nearness)
}
