//! The page Activity: how often each app was opened. The larger icons for these apps depend on it.
use super::Settings;
use super::dialog::Question;
use super::widgets::{
    Help, INSET, Kind, app_icon, button, column, danger, danger_zone, group, option, plate, row,
    section,
};
use crate::platform::{Application, Count, UiCommand};
use crate::style::{SEMIBOLD, tooltip_view};
use gpui::{AnyElement, Context, Div, SharedString, div, prelude::*, px, relative};

/// Height of the column of the busiest day.
const DAY: f32 = 90.0;
/// How many apps the list shows.
const APPS: usize = 15;
/// Space for the number behind the longest bar.
const NUMBER: f32 = 60.0;

impl Settings {
    pub fn activity_page(&self, cx: &Context<Self>) -> Div {
        let p = self.palette;
        let usage = &self.data.usage;
        let about = "The counts stay on this computer. They decide which icons are larger.";
        let page = column().child(section("Statistics", about, p).child(self.counting(cx)));
        if usage.apps.is_empty() {
            let nothing = "Nothing here yet. Open some apps with the switcher.";
            return page.child(div().text_color(p.secondary).child(nothing));
        }
        page.child(self.totals())
            .child(
                section("Last 7 days", "How many apps you opened on each day.", p)
                    .child(self.days()),
            )
            .child(
                section(
                    "Most used apps",
                    "How often you opened them, and when you last did.",
                    p,
                )
                .child(self.most_used()),
            )
            .child(self.clearing(cx))
    }

    fn counting(&self, cx: &Context<Self>) -> Div {
        let count = option(
            "track",
            "Count how often you open each app",
            self.data.options.track,
            Help::None,
            self,
            cx,
        );
        group([count.into_any_element()], self.palette)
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
                    .loses(["All counts of the apps you have opened"])
                    .keeps(["Your collections and settings"])
                    .answer("Clear Statistics", |me, _, _| {
                        me.send(UiCommand::ClearUsage)
                    })
                    .or_cancel();
                me.ask(question, window, cx);
            },
        );
        let about = "Deletes all counts. Your collections and settings stay.";
        danger_zone([danger("Clear the statistics", about, clear, p)], p)
    }

    fn totals(&self) -> Div {
        let p = self.palette;
        let usage = &self.data.usage;
        let total = |name: &'static str, value: String| {
            plate(p)
                .flex_1()
                .min_w_0()
                .child(div().text_color(p.secondary).child(name))
                .child(
                    div()
                        .truncate()
                        .text_size(px(17.0))
                        .line_height(px(22.0))
                        .font_weight(SEMIBOLD)
                        .child(value),
                )
        };
        let last = total("Last used", usage.last.clone())
            .id("last-used")
            .tooltip(tooltip_view(usage.last_date.clone(), p));
        row()
            .items_stretch()
            .gap(px(12.0))
            .child(total("Apps opened", usage.total.to_string()))
            .child(total("Different apps", usage.tracked.to_string()))
            .when(!usage.last.is_empty(), |totals| totals.child(last))
    }

    /// A column for each day with its number on top.
    fn days(&self) -> Div {
        let p = self.palette;
        let days = &self.data.usage.recent;
        let most = highest(days);
        let days = days.iter().enumerate().map(|(index, day)| {
            let number = div()
                .pb(px(4.0))
                .when(day.count == 0, |number| number.text_color(p.secondary))
                .child(day.count.to_string());
            column()
                .id(("day", index))
                .flex_1()
                .items_center()
                .justify_end()
                .tooltip(tooltip_view(day.date.clone(), p))
                .child(number)
                .child(
                    div()
                        .w(px(24.0))
                        .h(px((DAY * day.count as f32 / most).round()))
                        .rounded_t(px(4.0))
                        .bg(p.accent),
                )
                .child(div().w_full().h(px(1.0)).bg(p.ink(0.15)))
                .child(
                    div()
                        .pt(px(5.0))
                        .text_color(p.secondary)
                        .child(day.name.clone()),
                )
        });
        plate(p).child(row().items_end().children(days))
    }

    /// A bar for each app with its number at the end.
    fn most_used(&self) -> Div {
        let p = self.palette;
        let counts = &self.data.usage.apps;
        let most = highest(counts);
        let line = |entry: &Count| -> AnyElement {
            let app = self.data.apps.iter().find(|app| app.id == entry.id);
            let app = app.cloned().unwrap_or_else(|| Application {
                name: entry.name.clone(),
                ..Application::default()
            });
            // The number of the longest bar needs some space behind it.
            let bar = div().flex_1().min_w_0().pr(px(NUMBER)).child(
                row()
                    .gap(px(8.0))
                    .child(
                        div()
                            .flex_shrink_0()
                            .w(relative(entry.count as f32 / most))
                            .min_w(px(2.0))
                            .h(px(10.0))
                            .rounded_r(px(4.0))
                            .bg(p.accent),
                    )
                    .child(div().flex_shrink_0().child(entry.count.to_string())),
            );
            row()
                .id(SharedString::from(format!("usage-{}", entry.id)))
                .gap(px(10.0))
                .child(app_icon(self, &app, 22.0))
                .child(div().w(px(150.0)).truncate().child(entry.name.clone()))
                .child(bar)
                .child(
                    div()
                        .flex_shrink_0()
                        .text_color(p.secondary)
                        .child(entry.date.clone()),
                )
                .into_any_element()
        };
        plate(p)
            .p(px(INSET))
            .gap(px(8.0))
            .children(counts.iter().take(APPS).map(line))
    }
}

fn highest(counts: &[Count]) -> f32 {
    let most = counts.iter().map(|entry| entry.count).max();
    most.unwrap_or(0).max(1) as f32
}
