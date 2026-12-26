//! The page Activity: how often each app was used. The larger icons for these apps depend on it.
use super::Settings;
use super::icons::Symbol;
use super::widgets::{
    Help, SEMIBOLD, button, careful_button, column, command, group, icon_button, label, option,
    row, secondary,
};
use crate::platform::{Count, UiCommand};
use gpui::{AnyElement, Context, Div, SharedString, div, prelude::*, px, relative};

/// Lines in one chart.
const LINES: usize = 12;

impl Settings {
    pub fn activity_page(&self, cx: &Context<Self>) -> AnyElement {
        let p = self.palette;
        let usage = &self.data.usage;
        let part = |name: &'static str| column().gap(px(8.0)).child(label(name, p));
        let track = option(
            "track",
            "Count how often you open each app",
            self.data.options.track,
            "The numbers stay on this computer. They decide which icons are larger.",
            self,
            cx,
        );
        let last = if usage.last.is_empty() {
            "Never"
        } else {
            &usage.last
        };
        let totals = [
            ("Apps opened", usage.total.to_string()),
            ("Different apps", usage.tracked.to_string()),
            ("Last time", last.to_owned()),
        ];
        let totals = totals.into_iter().map(|(name, value)| {
            column()
                .flex_1()
                .px(px(14.0))
                .py(px(11.0))
                .gap(px(2.0))
                .rounded(px(10.0))
                .border_1()
                .border_color(p.line)
                .bg(p.card)
                .child(
                    div()
                        .text_size(px(20.0))
                        .line_height(px(26.0))
                        .font_weight(SEMIBOLD)
                        .child(value),
                )
                .child(secondary(name, p))
        });
        column()
            .gap(px(24.0))
            .child(group([track], p))
            .child(row().gap(px(10.0)).children(totals))
            .child(part("Most used apps").child(if usage.apps.is_empty() {
                secondary("Nothing here yet. Open some apps with the switcher.", p)
                    .into_any_element()
            } else {
                self.chart(&usage.apps, true, cx).into_any_element()
            }))
            .when(!usage.recent.is_empty(), |page| {
                page.child(part("Last 7 days").child(self.chart(&usage.recent, false, cx)))
            })
            .child(
                row()
                    .flex_wrap()
                    .child(command(
                        "usage-refresh",
                        "Refresh",
                        true,
                        Help::None,
                        UiCommand::RefreshUsage,
                        self,
                        cx,
                    ))
                    .child(careful_button(
                        "usage-clear",
                        "Clear Statistics",
                        "Confirm Clear",
                        usage.total > 0,
                        "Deletes all numbers on this page.",
                        self,
                        cx,
                        |me| me.send(UiCommand::ClearUsage { app: String::new() }),
                    )),
            )
            .into_any_element()
    }

    /// Bars with a name and a number. Apps can be cleared one by one.
    fn chart(&self, counts: &[Count], apps: bool, cx: &Context<Self>) -> Div {
        let p = self.palette;
        let most = counts.iter().map(|entry| entry.count).max();
        let most = most.unwrap_or(1).max(1) as f32;
        let rows = counts.iter().take(LINES).map(|entry| {
            let fraction = if entry.count == 0 {
                0.0
            } else {
                (entry.count as f32 / most).max(0.015)
            };
            let clear = format!("usage-{}", entry.id);
            let asking = apps && self.confirmation == clear;
            let area = SharedString::from(format!("{clear}-line"));
            // The question takes the place of the number.
            let remove = apps.then(|| {
                let id = entry.id.clone();
                if asking {
                    button(
                        SharedString::from(clear),
                        "Confirm",
                        false,
                        true,
                        Help::None,
                        self,
                        cx,
                        move |me, _, _| {
                            me.confirmation.clear();
                            me.send(UiCommand::ClearUsage { app: id.clone() });
                        },
                    )
                    .w(px(78.0))
                    .px(px(0.0))
                    .border_color(p.red)
                    .text_color(p.red)
                } else {
                    icon_button(
                        SharedString::from(clear.clone()),
                        format!("Clear the number of {}", entry.name),
                        Symbol::Close,
                        p,
                        cx,
                        move |me, _, _, _| me.confirmation.clone_from(&clear),
                    )
                    .opacity(0.0)
                    .group_hover(area.clone(), |style| style.opacity(1.0))
                    .focus_visible(move |style| style.opacity(1.0).border_color(p.blue))
                }
            });
            row()
                .group(area)
                .min_h(px(34.0))
                .pl(px(10.0))
                .pr(px(if apps { 4.0 } else { 10.0 }))
                .gap(px(12.0))
                .child(div().w(px(150.0)).truncate().child(entry.name.clone()))
                .child(
                    div()
                        .flex_1()
                        .min_w(px(40.0))
                        .h(px(8.0))
                        .rounded(px(4.0))
                        .bg(p.control)
                        .child(
                            div()
                                .h_full()
                                .rounded(px(4.0))
                                .w(relative(fraction))
                                .bg(p.accent),
                        ),
                )
                .when(!asking, |line| {
                    let number = entry.count.to_string();
                    line.child(div().w(px(40.0)).text_right().child(number))
                })
                .when(!entry.date.is_empty(), |line| {
                    line.child(secondary(entry.date.clone(), p).w(px(64.0)))
                })
                .children(remove)
                .into_any_element()
        });
        group(rows, p)
    }
}
