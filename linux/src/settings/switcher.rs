//! The page Switcher. A small switcher at the top shows what each option does.
use super::Settings;
use super::apps::Place;
use super::widgets::{
    Help, RangeValues, column, control, group, label, option, outline, range, row, secondary,
    switch,
};
use crate::overlay::{Picture, icon_size, tile_width};
use crate::platform::{OptionValue, Options, OverlayUpdate, Row, UiCommand};
use crate::style::icon;
use gpui::{
    AnyElement, Context, Div, Role, SharedString, Toggled, Window, div, linear_color_stop,
    linear_gradient, prelude::*, px,
};

const HIDDEN: i32 = 0;
const EVERYWHERE: i32 = 1;
const OWN_ROW: i32 = 2;

/// An option that explains itself while the pointer or the keyboard focus is on it.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Effect {
    Quick(i32),
    Connect,
    Fit,
    Adaptive,
    SearchAll,
    Stay,
    Reopen,
    Windows,
}

impl Effect {
    pub fn help(self) -> &'static str {
        match self {
            Self::Quick(HIDDEN) => "You find the apps of Quick Access only by searching.",
            Self::Quick(EVERYWHERE) => "The apps of Quick Access are part of every collection.",
            Self::Quick(_) => "Quick Access has its own row at the top.",
            Self::Connect => {
                "A line leads from the app in Quick Access to its window in this collection."
            }
            Self::Fit => "Icons get smaller if a collection has many apps.",
            Self::Adaptive => "Apps that you rarely use get smaller icons.",
            Self::SearchAll => "Typing also finds the apps of the other collections.",
            Self::Stay => {
                "Otherwise your desktops change as soon as you go up or down in the switcher."
            }
            Self::Reopen => "Otherwise nothing opens if you choose a running app without a window.",
            Self::Windows => "Otherwise an app with several windows has one icon.",
        }
    }
}

/// Which option the user looks at. After a click the picture shows how it is now.
#[derive(Default)]
pub struct Effects {
    /// The pointer can enter one option before it leaves the other.
    pointed: Vec<Effect>,
    focused: Option<Effect>,
    used: bool,
}

impl Effects {
    pub fn point(&mut self, effect: Effect, over: bool) {
        if over {
            self.pointed.push(effect);
        } else if let Some(index) = self.pointed.iter().position(|entry| *entry == effect) {
            self.pointed.remove(index);
        }
        self.used = false;
    }

    pub fn focus(&mut self, effect: Effect) {
        self.focused = Some(effect);
        self.used = false;
    }

    /// Whether the option with the keyboard focus was shown until now.
    pub fn leave_focus(&mut self) -> bool {
        self.focused.take().is_some()
    }

    pub fn used(&mut self) {
        self.used = true;
    }

    fn current(&self) -> Option<Effect> {
        self.pointed.last().copied().or(self.focused)
    }

    /// The option to show as if it were on.
    fn tried(&self) -> Option<Effect> {
        self.current().filter(|_| !self.used)
    }
}

/// If the app has not counted anything yet, all icons have the same size. Then an example shows what
/// the option does.
fn scale_by_usage(rows: &mut [Row], old: [f32; 2], new: [f32; 2], example: bool) {
    let ratio = |scale: f32| {
        if old[1] - old[0] < 0.001 {
            1.0
        } else {
            ((scale - old[0]) / (old[1] - old[0])).clamp(0.0, 1.0)
        }
    };
    let mut scales = rows
        .iter()
        .flat_map(|row| &row.items)
        .map(|tile| tile.scale);
    let first = scales.next().unwrap_or(1.0);
    let counted = scales.any(|scale| (scale - first).abs() > 0.001);
    for row in rows {
        let last = row.items.len().saturating_sub(1).max(1) as f32;
        for (index, tile) in row.items.iter_mut().enumerate() {
            let ratio = match (counted, example) {
                (true, _) => ratio(tile.scale),
                (false, true) => 1.0 - index as f32 / last,
                (false, false) => continue,
            };
            tile.scale = new[0] + (new[1] - new[0]) * ratio;
        }
    }
}

impl Settings {
    /// The options as they are shown, also while a slider moves.
    fn live_options(&self) -> Options {
        let options = &self.data.options;
        Options {
            icon_min: self.slider_value("iconMin", options.icon_min.max(20.0)),
            icon_max: self.slider_value("iconMax", options.icon_max.max(20.0)),
            usage_min: self.slider_value("usageMin", options.usage_min.max(0.55)),
            usage_max: self.slider_value("usageMax", options.usage_max.max(1.0)),
            ..options.clone()
        }
    }

    fn preview_rows(&self, mode: i32) -> Vec<Row> {
        let preview = &self.data.preview;
        match mode {
            EVERYWHERE => preview.merged.clone(),
            HIDDEN => {
                let rows = preview.rows.iter();
                rows.filter(|row| !row.quick).cloned().collect()
            }
            _ => preview.rows.clone(),
        }
    }

    /// The switcher of the current collection, drawn small by its own code, and a line below it.
    pub fn preview(&self, width: f32, window_height: f32) -> AnyElement {
        let p = self.palette;
        let height = (window_height * 0.41).clamp(160.0, 420.0).round();
        let mut options = self.live_options();
        let old = [self.data.options.usage_min, self.data.options.usage_max];
        let mut mode = options.quick_mode;
        let tried = self.effects.tried();
        match tried {
            Some(Effect::Quick(other)) => mode = other,
            Some(Effect::Connect) => options.connect_duplicates = true,
            Some(Effect::Fit) => options.fit = true,
            Some(Effect::Adaptive) => options.adaptive = true,
            _ => {}
        }
        let mut rows = self.preview_rows(mode);
        let mut state = OverlayUpdate {
            selected_row: self.data.active.clone(),
            ..OverlayUpdate::default()
        };
        let preview = &self.data.preview;
        if tried == Some(Effect::SearchAll)
            && let Some(row) = rows.iter_mut().find(|row| row.id == self.data.active)
            && !preview.found.is_empty()
        {
            row.items.clone_from(&preview.found);
            state.query.clone_from(&preview.query);
        }
        scale_by_usage(
            &mut rows,
            old,
            [options.usage_min, options.usage_max],
            tried == Some(Effect::Adaptive),
        );
        if let Some(row) = rows.iter().find(|row| row.id == self.data.active) {
            state.selection = row.items.first().cloned().unwrap_or_default();
        }
        let mut picture = Picture {
            rows: &rows,
            state: &state,
            options: &options,
            palette: p,
            theme: &self.theme,
            screen: self.data.switcher_width.max(640.0),
            scale: 1.0,
            mark_quick: matches!(tried, Some(Effect::Quick(OWN_ROW | EVERYWHERE))),
        };
        // Icons have the same size with each way to show Quick Access, so only the difference moves.
        let scale = [OWN_ROW, EVERYWHERE, HIDDEN].map(|mode| {
            let rows = self.preview_rows(mode);
            let needed = Picture {
                rows: &rows,
                ..picture
            }
            .geometry();
            ((width - 28.0) / needed.width).min((height - 24.0) / needed.height)
        });
        picture.scale = scale.into_iter().fold(1.0, f32::min);
        let content = if rows.is_empty() {
            secondary("The switcher has nothing to show yet.", p).into_any_element()
        } else {
            picture
                .panel(
                    &picture.geometry(),
                    |tile, _, _, _| tile.into_any_element(),
                    |title, _| title.into_any_element(),
                )
                .into_any_element()
        };
        let line = self
            .effects
            .current()
            .map_or("This is how it looks now.", Effect::help);
        column()
            .gap(px(8.0))
            .child(
                div()
                    .id("preview")
                    .role(Role::Image)
                    .aria_label("How the switcher looks now")
                    .w_full()
                    .h(px(height))
                    .flex()
                    .items_center()
                    .justify_center()
                    .overflow_hidden()
                    .rounded(px(12.0))
                    .bg(linear_gradient(
                        120.0,
                        linear_color_stop(p.wall[0], 0.0),
                        linear_color_stop(p.wall[1], 1.0),
                    ))
                    .child(content),
            )
            .child(
                div()
                    .id("preview-help")
                    .role(Role::Status)
                    .aria_label(line)
                    .h(px(if width > 620.0 { 18.0 } else { 36.0 }))
                    .text_center()
                    .text_color(p.dim)
                    .child(line),
            )
            .into_any_element()
    }

    pub fn switcher_page(
        &mut self,
        width: f32,
        window: &mut Window,
        cx: &mut Context<Self>,
    ) -> AnyElement {
        let p = self.palette;
        let quick_apps = self.app_grid(Place::Quick, width, window, cx);
        let search_apps = self.app_grid(Place::Search, width, window, cx);
        let hidden_apps = self.app_grid(Place::Hidden, width, window, cx);
        let options = self.live_options();
        let part = |name: &'static str| column().gap(px(8.0)).child(label(name, p));
        let stay = !options.apply_while_browsing;
        let connect = option(
            "connectDuplicates",
            "Connect the same app with a line",
            options.connect_duplicates,
            Effect::Connect,
            self,
            cx,
        );
        let search = vec![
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
                stay,
                true,
                Effect::Stay,
                self,
                cx,
                move |me| {
                    me.send(UiCommand::SetOption {
                        key: "applyWhileBrowsing".to_string(),
                        value: OptionValue::Bool(stay),
                    });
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
        column()
            .gap(px(24.0))
            .child(
                part("Quick Access")
                    .child(self.quick_modes(cx))
                    .child(div().pt(px(4.0)).child(quick_apps))
                    .child(group([connect], p)),
            )
            .child(part("Icons").child(self.icon_options(&options, cx)))
            .child(part("Search and windows").child(group(search, p)))
            .child(part("Only in search").child(search_apps))
            .child(part("Hidden apps").child(hidden_apps))
            .into_any_element()
    }

    /// Three small pictures of the switcher.
    fn quick_modes(&self, cx: &Context<Self>) -> Div {
        let p = self.palette;
        let bar = |x: f32, y: f32, width: f32, quick: bool| {
            div()
                .absolute()
                .left(px(x))
                .top(px(y))
                .w(px(width))
                .h(px(8.0))
                .rounded(px(2.0))
                .bg(if quick { p.accent } else { p.track })
        };
        let picture = |mode: i32| match mode {
            OWN_ROW => vec![
                bar(30.0, 6.0, 36.0, true),
                bar(22.0, 24.0, 52.0, false),
                bar(30.0, 42.0, 36.0, false),
            ],
            EVERYWHERE => vec![
                bar(12.0, 15.0, 42.0, false),
                bar(58.0, 15.0, 26.0, true),
                bar(12.0, 33.0, 42.0, false),
                bar(58.0, 33.0, 26.0, true),
            ],
            _ => vec![bar(22.0, 15.0, 52.0, false), bar(30.0, 33.0, 36.0, false)],
        };
        let modes = [
            (OWN_ROW, "Own row"),
            (EVERYWHERE, "In every collection"),
            (HIDDEN, "Hidden"),
        ];
        picture_choice(
            "Quick Access",
            modes.map(|(mode, name)| {
                let drawing = div()
                    .relative()
                    .w(px(96.0))
                    .h(px(56.0))
                    .children(picture(mode));
                let id = SharedString::from(format!("quick-mode-{mode}"));
                PictureChoice {
                    id,
                    name,
                    selected: self.data.options.quick_mode == mode,
                    help: Effect::Quick(mode).into(),
                    drawing: drawing.into_any_element(),
                    action: UiCommand::SetOption {
                        key: "quickMode".to_string(),
                        value: OptionValue::Int(mode),
                    },
                }
            }),
            self,
            cx,
        )
    }

    fn icon_options(&self, options: &Options, cx: &Context<Self>) -> Div {
        let p = self.palette;
        let fit = RangeValues {
            keys: ["iconMin", "iconMax"],
            names: ["Smallest icon", "Largest icon"],
            low: 20.0,
            high: 80.0,
            values: [options.icon_min, options.icon_max],
            step: 1.0,
            suffix: " px",
            pivot: None,
        };
        let usage = RangeValues {
            keys: ["usageMin", "usageMax"],
            names: ["Rarely used apps", "Often used apps"],
            low: 0.55,
            high: 1.5,
            values: [options.usage_min, options.usage_max],
            step: 0.01,
            suffix: " %",
            pivot: Some(1.0),
        };
        let mut rows = vec![
            column()
                .child(option(
                    "fit",
                    "Fit icons to the available space",
                    options.fit,
                    Effect::Fit,
                    self,
                    cx,
                ))
                .when(options.fit, |element| {
                    element.child(range(fit, Effect::Fit, self, cx))
                })
                .into_any_element(),
            column()
                .child(option(
                    "adaptive",
                    "Larger icons for apps you use often",
                    options.adaptive,
                    Effect::Adaptive,
                    self,
                    cx,
                ))
                .when(options.adaptive, |element| {
                    element.child(range(usage, Effect::Adaptive, self, cx))
                })
                .into_any_element(),
        ];
        rows.push(self.icon_sizes(options).into_any_element());
        group(rows, p)
    }

    /// Icons that are exactly as large as in the switcher.
    fn icon_sizes(&self, options: &Options) -> Div {
        let p = self.palette;
        let rows = self.preview_rows(options.quick_mode);
        let row_now = rows.iter().find(|row| row.id == self.data.active);
        let tiles = row_now.map_or(0, |row| row.items.len());
        let tile = tile_width(tiles, self.data.switcher_width);
        let size = |usage| icon_size(options, tile, usage, true);
        let first = row_now.and_then(|row| row.items.first());
        let (picture, name) = first.map_or(("utilities-terminal", "Terminal"), |tile| {
            (tile.icon.as_str(), tile.name.as_str())
        });
        let sizes = if options.adaptive {
            vec![
                ("Rarely used", size(options.usage_min)),
                ("Sometimes used", size(1.0)),
                ("Often used", size(options.usage_max)),
            ]
        } else {
            vec![("All apps", size(1.0))]
        };
        column()
            .items_center()
            .gap(px(10.0))
            .pt(px(12.0))
            .pb(px(10.0))
            .child(
                row()
                    .w_full()
                    .items_end()
                    .justify_center()
                    .gap(px(0.0))
                    .children(sizes.into_iter().map(|(label, size)| {
                        column()
                            .w(px(140.0))
                            .items_center()
                            .gap(px(6.0))
                            .child(icon(&self.theme, picture, name, size, 1.0, p))
                            .child(secondary(format!("{label}, {size:.0} px"), p))
                    })),
            )
            .child(secondary("As large as in the switcher on this display.", p))
    }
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
) -> Div {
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
        .min_w_0()
        .flex_col()
        .gap(px(4.0))
        .px(px(8.0))
        .pt(px(10.0))
        .pb(px(9.0))
        .rounded(px(10.0))
        .bg(p.card)
        .when(!selected, |picture| {
            picture
                .border_color(p.line)
                .hover(move |style| style.border_color(p.track))
        })
        .when(selected, |picture| picture.child(outline(p)))
        .child(choice.drawing)
        .child(div().text_center().child(choice.name))
    });
    let list = div()
        .id(name)
        .role(Role::RadioGroup)
        .aria_label(name)
        .w_full()
        .grid()
        .grid_cols(3)
        .gap(px(10.0))
        .children(pictures);
    column().child(list)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::platform::Tile;

    #[test]
    fn the_picture_follows_the_pointer_and_the_focus() {
        let mut effects = Effects::default();
        assert_eq!(effects.tried(), None);
        // The pointer enters the next option before it leaves the first.
        effects.point(Effect::Fit, true);
        effects.point(Effect::Adaptive, true);
        effects.point(Effect::Fit, false);
        assert_eq!(effects.tried(), Some(Effect::Adaptive));
        // After a click the picture shows what is set now, and the text stays.
        effects.used();
        assert_eq!(effects.tried(), None);
        assert_eq!(effects.current(), Some(Effect::Adaptive));
        effects.point(Effect::Adaptive, false);
        assert_eq!(effects.current(), None);
        effects.focus(Effect::Connect);
        assert_eq!(effects.tried(), Some(Effect::Connect));
        assert!(effects.leave_focus());
        assert!(!effects.leave_focus());
    }

    #[test]
    fn icons_in_the_picture_follow_the_slider() {
        let row = |scales: &[f32]| Row {
            items: scales
                .iter()
                .map(|scale| Tile {
                    scale: *scale,
                    ..Tile::default()
                })
                .collect(),
            ..Row::default()
        };
        let scales = |rows: &[Row]| -> Vec<f32> {
            let tiles = rows.iter().flat_map(|row| &row.items);
            tiles
                .map(|tile| (tile.scale * 100.0).round() / 100.0)
                .collect()
        };
        let mut rows = [row(&[0.8, 1.0, 1.2])];
        scale_by_usage(&mut rows, [0.8, 1.2], [0.6, 1.4], false);
        assert_eq!(scales(&rows), [0.6, 1.0, 1.4]);
        // Nothing was counted yet: only the example changes the icons.
        let mut rows = [row(&[1.0, 1.0, 1.0])];
        scale_by_usage(&mut rows, [0.8, 1.2], [0.6, 1.4], false);
        assert_eq!(scales(&rows), [1.0, 1.0, 1.0]);
        scale_by_usage(&mut rows, [0.8, 1.2], [0.6, 1.4], true);
        assert_eq!(scales(&rows), [1.4, 1.0, 0.6]);
    }
}
