//! The page Switcher: what the switcher shows, and how it looks. The small switcher above the page
//! shows what each option does.
use super::Settings;
use super::apps::Place;
use super::preview::{EVERYWHERE, Effect, HIDDEN, OWN_ROW};
use super::slider::{Sizes, even_digits};
use super::widgets::{
    CORNER, Help, INSET, clear, column, control, divider, note, option, ring, row, section, switch,
};
use crate::icons::own_icon;
use crate::platform::{OptionValue, UiCommand};
use crate::style::Palette;
use gpui::{
    AnyElement, Context, Div, Role, SharedString, Stateful, Toggled, Window, div, prelude::*, px,
};

/// The largest icon in the example.
const LARGEST_ICON: f32 = 170.0;

/// Lights up the option that the small switcher shows right now.
fn lit(row: Stateful<Div>, first: bool, last: bool, p: Palette) -> AnyElement {
    row.rounded_none()
        .when(first, |row| row.rounded_t(px(CORNER)))
        .when(last, |row| row.rounded_b(px(CORNER)))
        .hover(move |style| style.bg(p.accent.alpha(0.14)))
        .into_any_element()
}

impl Settings {
    pub fn switcher_page(&mut self, window: &mut Window, cx: &mut Context<Self>) -> Div {
        let p = self.palette;
        let quick_apps = self.app_grid(&Place::Quick, window, cx);
        let search_apps = self.app_grid(&Place::Search, window, cx);
        let hidden_apps = self.app_grid(&Place::Hidden, window, cx);
        // The other ways have nothing to connect.
        let connect = (self.data.options.quick_mode == OWN_ROW).then(|| {
            let connect = option(
                "connectDuplicates",
                "Connect the same app with a line",
                self.data.options.connect_duplicates,
                Effect::Connect,
                self,
                cx,
            );
            boxed(p).child(lit(connect, true, true, p))
        });
        let quick = section("Quick Access", "Apps that you need in every collection.", p)
            .child(self.quick_modes(cx))
            .child(quick_apps)
            .children(connect);
        let search_only =
            "These apps show up when you type their name, or where they have a window.";
        column()
            .child(quick)
            .child(section("Icons", "", p).child(self.icon_options(window, cx)))
            .child(section("Search and windows", "", p).child(self.search_options(cx)))
            .child(section("Only in search", search_only, p).child(search_apps))
            .child(
                section("Hidden apps", "The switcher never shows these apps.", p)
                    .child(hidden_apps),
            )
    }

    /// The ways to show the apps of Quick Access, as small drawings of the switcher.
    fn quick_modes(&self, cx: &Context<Self>) -> Stateful<Div> {
        let p = self.palette;
        let drawing = |mode: i32| {
            // How many apps are in each row, with those of Quick Access at the start or at the end.
            let rows: &[(usize, usize, usize)] = match mode {
                OWN_ROW => &[(3, 0, 0), (0, 5, 0), (0, 3, 0)],
                EVERYWHERE => &[(0, 4, 3), (0, 2, 3)],
                _ => &[(0, 5, 0), (0, 3, 0)],
            };
            let apps = |count: usize, quick: bool| {
                let color = if quick { p.accent } else { p.ink(0.25) };
                (0..count).map(move |_| div().size(px(12.0)).rounded(px(3.0)).bg(color))
            };
            column()
                .w(px(96.0))
                .h(px(56.0))
                .items_center()
                .justify_center()
                .gap(px(7.0))
                .children(rows.iter().map(|&(first, others, last)| {
                    row()
                        .gap(px(4.0))
                        .children(apps(first, true))
                        .children(apps(others, false))
                        .children(apps(last, true))
                }))
        };
        let modes = [
            (OWN_ROW, "Own row"),
            (EVERYWHERE, "In every collection"),
            (HIDDEN, "Hidden"),
        ];
        let modes = modes.map(|(mode, name)| PictureChoice {
            id: SharedString::from(format!("quick-mode-{mode}")),
            name,
            selected: self.data.options.quick_mode == mode,
            help: Effect::Quick(mode).into(),
            drawing: drawing(mode).into_any_element(),
            action: UiCommand::SetOption {
                key: "quickMode".to_owned(),
                value: OptionValue::Int(mode),
            },
        });
        picture_choice("Quick Access", modes, self, cx)
    }

    fn icon_options(&self, window: &Window, cx: &Context<Self>) -> Div {
        let p = self.palette;
        let options = &self.data.options;
        let fit = option(
            "fit",
            "Fit icons to the available space",
            options.fit,
            Effect::Fit,
            self,
            cx,
        );
        let adaptive = option(
            "adaptive",
            "Larger icons for apps you use often",
            options.adaptive,
            Effect::Adaptive,
            self,
            cx,
        );
        boxed(p)
            .child(lit(fit, true, false, p))
            .child(self.size_slider(Sizes::Fit, options.fit_range, options.fit, cx))
            .child(divider(p))
            .child(lit(adaptive, false, false, p))
            .child(self.size_slider(Sizes::Usage, options.usage_range, options.adaptive, cx))
            .child(divider(p))
            .child(self.icon_sizes(window, cx))
    }

    /// Icons that are exactly as large as in the switcher.
    fn icon_sizes(&self, window: &Window, cx: &Context<Self>) -> Div {
        let p = self.palette;
        let sizes = self.preview.read(cx).icon_sizes(window, cx);
        let about = match &sizes.place {
            Some(place) => format!("As large as in the switcher for {place}."),
            None => "As large as in the switcher.".to_owned(),
        };
        let shown = if sizes.rare == sizes.often {
            vec![("All apps", sizes.usual)]
        } else {
            vec![
                ("Rarely used", sizes.rare),
                ("Sometimes used", sizes.usual),
                ("Often used", sizes.often),
            ]
        };
        let icons = shown.into_iter().map(|(name, size)| {
            let drawn = size.min(LARGEST_ICON);
            let smaller = if drawn < size { " (shown smaller)" } else { "" };
            column()
                .flex_1()
                .min_w_0()
                .items_center()
                .gap(px(6.0))
                .child(own_icon(drawn))
                .child(
                    note(format!("{name}, {size:.0} px{smaller}"), p)
                        .text_center()
                        .font_features(even_digits()),
                )
        });
        column()
            .p(px(INSET))
            .gap(px(10.0))
            .child(note(about, p))
            .child(row().items_end().children(icons))
    }

    fn search_options(&self, cx: &Context<Self>) -> Div {
        let p = self.palette;
        let options = &self.data.options;
        let browses = options.apply_while_browsing;
        let rows = [
            option(
                "searchAll",
                "Search in all collections",
                options.search_all,
                Effect::SearchAll,
                self,
                cx,
            ),
            switch(
                "applyWhileBrowsing",
                "Stay on this desktop until you choose an app",
                !browses,
                true,
                Effect::Stay,
                self,
                cx,
                move |me, _, _| {
                    me.set_option("applyWhileBrowsing", OptionValue::Bool(!browses));
                },
            ),
            option(
                "reopen",
                "Open a window if an app has none",
                options.reopen,
                Effect::Reopen,
                self,
                cx,
            ),
            option(
                "groupWindows",
                "Show each window of an app",
                options.group_windows,
                Effect::Windows,
                self,
                cx,
            ),
        ];
        let last = rows.len() - 1;
        let mut list = boxed(p);
        for (index, row) in rows.into_iter().enumerate() {
            list = list
                .when(index > 0, |list| list.child(divider(p)))
                .child(lit(row, index == 0, index == last, p));
        }
        list
    }
}

fn boxed(p: Palette) -> Div {
    column().rounded(px(CORNER)).bg(p.card)
}

pub struct PictureChoice {
    pub id: SharedString,
    pub name: &'static str,
    pub selected: bool,
    pub help: Help,
    pub drawing: AnyElement,
    pub action: UiCommand,
}

/// Three pictures next to each other. One of them is chosen.
pub fn picture_choice(
    name: &'static str,
    choices: [PictureChoice; 3],
    me: &Settings,
    cx: &Context<Settings>,
) -> Stateful<Div> {
    let p = me.palette;
    let pictures = choices.into_iter().map(|choice| {
        let selected = choice.selected;
        control(
            choice.id,
            choice.name,
            true,
            choice.help,
            p,
            cx,
            move |me, _, _, _| me.send(choice.action.clone()),
        )
        .role(Role::RadioButton)
        .aria_toggled(Toggled::from(selected))
        .flex_1()
        .min_w_0()
        .flex_col()
        .gap(px(8.0))
        .py(px(10.0))
        .rounded(px(CORNER))
        .bg(p.card)
        .border_2()
        .border_color(if selected { p.accent } else { clear() })
        .focus_visible(move |style| {
            // The border of the chosen picture would hide a ring of the same width.
            style.shadow(ring(p.accent, if selected { 4.0 } else { 2.0 }))
        })
        .child(choice.drawing)
        .child(choice.name)
    });
    row()
        .id(name)
        .role(Role::RadioGroup)
        .aria_label(name)
        .gap(px(12.0))
        .children(pictures)
}
