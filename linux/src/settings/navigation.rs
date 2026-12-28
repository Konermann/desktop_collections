//! The list of pages at the left side.
use super::icons::{Symbol, symbol};
use super::lively::{Id, highlight, leaning};
use super::widgets::{column, control, row};
use super::{Page, Settings, embed};
use crate::style::BOLD;
use gpui::{
    AnyElement, Context, Div, KeyDownEvent, Role, SharedString, Window, div, prelude::*, px,
};

/// The list floats above the page, with this much space around it.
const MARGIN: f32 = 8.0;
const WIDTH: f32 = 208.0;
/// Where the page starts.
pub const SIDE: f32 = MARGIN + WIDTH;

/// The most important pages come first.
const PAGES: [Page; 6] = [
    Page::Collections,
    Page::Switcher,
    Page::Desktops,
    Page::Shortcuts,
    Page::Links,
    Page::General,
];
const ADVANCED: [Page; 2] = [Page::Activity, Page::Diagnostics];

impl Page {
    /// In the list, from the top.
    pub fn position(self) -> usize {
        let mut all = PAGES.iter().chain(&ADVANCED);
        all.position(|page| *page == self).unwrap_or(0)
    }

    pub fn name(self) -> &'static str {
        match self {
            Self::Collections => "Collections",
            Self::Switcher => "Switcher",
            Self::Desktops => "Desktops",
            Self::Shortcuts => "Shortcuts",
            Self::Links => "Links",
            Self::General => "General",
            Self::Activity => "Activity",
            Self::Diagnostics => "Diagnostics",
        }
    }

    fn help(self) -> &'static str {
        match self {
            Self::Collections => "Which apps belong to which collection.",
            Self::Switcher => "How the switcher looks and what it does.",
            Self::Desktops => "Which desktops belong to which collection.",
            Self::Shortcuts => "The keys for the switcher and your collections.",
            Self::Links => "Which browser and editor open your links.",
            Self::General => "Start, updates and reset.",
            Self::Activity => "When you use which apps.",
            Self::Diagnostics => "Find out why something does not work.",
        }
    }
}

impl Settings {
    pub fn navigation(&self, window: &Window) -> AnyElement {
        embed(self.sidebar.clone(), window, |style| {
            let style = style.absolute().w(px(WIDTH));
            style.left(px(MARGIN)).top(px(MARGIN)).bottom(px(MARGIN))
        })
    }

    pub(super) fn page_list(&mut self, _: &mut Window, cx: &mut Context<Self>) -> AnyElement {
        let p = self.palette;
        let entry = |page: Page| {
            let selected = self.page.get() == page;
            let id = Id::new(("entry", page.name()));
            control(
                SharedString::from(format!("page-{}", page.name())),
                page.name(),
                true,
                page.help(),
                p,
                cx,
                move |me, _, window, cx| me.show_page(page, window, cx),
            )
            .role(Role::Tab)
            .aria_selected(selected)
            .tab_stop(selected)
            .when(selected, |entry| entry.track_focus(&self.list))
            .h(px(32.0))
            .px(px(8.0))
            .gap(px(8.0))
            .rounded(px(8.0))
            .when(selected, |entry| entry.bg(p.ink(0.1)))
            .child(highlight(id, 8.0, p.accent.alpha(0.12)))
            .child(leaning(id, (3.0, 1.0)))
            .child(
                row()
                    .w(px(22.0))
                    .flex_shrink_0()
                    .justify_center()
                    .text_color(p.accent)
                    .child(symbol(Symbol::Page(page), 16.0)),
            )
            .child(page.name())
        };
        let list = |pages: &[Page]| -> Div { column().children(pages.iter().copied().map(entry)) };
        let advanced = div()
            .px(px(4.0))
            .pt(px(14.0))
            .pb(px(4.0))
            .text_size(px(11.0))
            .line_height(px(14.0))
            .font_weight(BOLD)
            .text_color(p.secondary)
            .child("Advanced");
        column()
            .id("pages")
            .role(Role::TabList)
            .aria_label("Pages")
            .on_key_down(cx.listener(|me, event: &KeyDownEvent, window, cx| {
                let all = [&PAGES[..], &ADVANCED].concat();
                let shown = all.iter().position(|page| *page == me.page.get());
                let next = match (event.keystroke.key.as_str(), shown) {
                    ("up", Some(shown)) => shown.saturating_sub(1),
                    ("down", Some(shown)) => (shown + 1).min(all.len() - 1),
                    _ => return,
                };
                me.show_page(all[next], window, cx);
                cx.stop_propagation();
            }))
            .size_full()
            .overflow_y_scroll()
            .p(px(10.0))
            .rounded(px(18.0))
            .bg(p.side)
            .child(list(&PAGES))
            .child(advanced)
            .child(list(&ADVANCED))
            .into_any_element()
    }
}
