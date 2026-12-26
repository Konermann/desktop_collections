//! The list of pages at the left side.
use super::icons::{Symbol, symbol};
use super::widgets::{Help, clear, column, control, secondary};
use super::{Page, Settings};
use crate::style::MEDIUM;
use gpui::{Context, Div, Role, SharedString, prelude::*, px, rgb};

/// The most important pages come first.
const PAGES: [(Page, &str); 5] = [
    (Page::Collections, "Collections"),
    (Page::Switcher, "Switcher"),
    (Page::Shortcuts, "Shortcuts"),
    (Page::Links, "Links"),
    (Page::General, "General"),
];
const ADVANCED: [(Page, &str); 2] = [
    (Page::Activity, "Activity"),
    (Page::Diagnostics, "Diagnostics"),
];

/// A narrow window only has space for the icons.
pub fn width(window: f32) -> f32 {
    if window < 780.0 { 54.0 } else { 176.0 }
}

impl Page {
    pub fn name(self) -> &'static str {
        PAGES
            .iter()
            .chain(&ADVANCED)
            .find(|(page, _)| *page == self)
            .map_or("", |(_, name)| name)
    }
}

impl Settings {
    pub fn navigation(&self, width: f32, cx: &Context<Self>) -> impl IntoElement {
        let p = self.palette;
        let names = width > 100.0;
        let entry = |page: Page, name: &'static str| {
            let selected = self.page.get() == page;
            let help = if names {
                Help::None
            } else {
                Help::Text(name.into())
            };
            control(
                SharedString::from(format!("page-{name}")),
                name,
                true,
                help,
                p,
                cx,
                move |me, _, window, cx| me.show_page(page, window, cx),
            )
            .role(Role::Tab)
            .aria_selected(selected)
            .h(px(32.0))
            .px(px(9.0))
            .gap(px(9.0))
            .rounded(px(7.0))
            .font_weight(MEDIUM)
            .when(selected, |entry| {
                entry
                    .bg(p.accent)
                    .text_color(rgb(0xffffff))
                    .focus_visible(|style| style.border_color(rgb(0xffffff)))
            })
            .when(!selected, |entry| {
                entry.hover(move |style| style.bg(p.control_hover.alpha(0.6)))
            })
            .child(symbol(Symbol::Page(page), 16.0))
            .when(names, |entry| entry.child(name))
        };
        let quit = control(
            "quit",
            "Quit Desktop Collections",
            true,
            "Quits the app, also the switcher (Ctrl+Q).",
            p,
            cx,
            |me, _, _, cx| crate::quit_app(&me.bridge, cx),
        )
        .h(px(32.0))
        .px(px(9.0))
        .gap(px(9.0))
        .rounded(px(7.0))
        .text_color(p.dim)
        .hover(move |style| style.bg(p.red.alpha(0.14)).text_color(p.red))
        .child(symbol(Symbol::Power, 16.0))
        .when(names, |entry| entry.child("Quit"));
        let list = |pages: &[(Page, &'static str)]| -> Div {
            column()
                .gap(px(2.0))
                .children(pages.iter().map(|(page, name)| entry(*page, name)))
        };
        column()
            .id("pages")
            .role(Role::TabList)
            .aria_label("Pages")
            .w(px(width))
            .h_full()
            .flex_shrink_0()
            .overflow_y_scroll()
            .px(px(8.0))
            .py(px(12.0))
            .bg(p.side)
            .border_r_1()
            .border_color(p.line.alpha(0.6))
            .child(list(&PAGES))
            .child(if names {
                secondary("Advanced", p)
                    .px(px(10.0))
                    .pt(px(18.0))
                    .pb(px(5.0))
            } else {
                column().my(px(10.0)).mx(px(8.0)).h(px(1.0)).bg(p.line)
            })
            .child(list(&ADVANCED))
            .child(column().flex_1().min_h(px(12.0)).bg(clear()))
            .child(quit)
    }
}
