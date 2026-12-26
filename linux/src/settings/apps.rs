//! Apps as icons, the options of one app, and the list of all apps. Used by several pages.
use super::icons::{Symbol, symbol};
use super::menu::MenuItem;
use super::text_field::TextFieldOptions;
use super::widgets::{
    Help, SEMIBOLD, button, chip, chooser, column, control, icon_button, row, secondary,
};
use super::{FieldTarget, Open, Settings};
use crate::platform::{AppFieldValue, Application, Preferences, UiCommand};
use crate::style::{MEDIUM, icon};
use gpui::{
    AnyElement, Context, Div, KeyDownEvent, Role, ScrollStrategy, SharedString, Window, div,
    prelude::*, px, uniform_list,
};
use std::ops::Range;

const TILE: f32 = 78.0;
const GAP: f32 = 6.0;
const LINE: f32 = 34.0;
/// Lines of the list of all apps that fit without scrolling.
const LINES: usize = 7;

/// Where an app can be.
#[derive(Clone, PartialEq, Eq)]
pub enum Place {
    Collection(String),
    Quick,
    Search,
    Hidden,
    /// Runs without a place, so the switcher shows it in the first collection.
    Unplaced,
    /// Links can open it.
    Links,
}

impl Place {
    pub fn key(&self) -> String {
        match self {
            Self::Collection(id) => format!("collection-{id}"),
            Self::Quick => "quick".to_owned(),
            Self::Search => "search".to_owned(),
            Self::Hidden => "hidden".to_owned(),
            Self::Unplaced => "unplaced".to_owned(),
            Self::Links => "links".to_owned(),
        }
    }

    fn has(&self, app: &Application, data: &Preferences) -> bool {
        let rule = &app.rule;
        match self {
            Self::Collection(id) => !rule.blocked && rule.collections.contains(id),
            Self::Quick => !rule.blocked && rule.quick,
            Self::Search => !rule.blocked && rule.search_only,
            Self::Hidden => rule.blocked,
            Self::Unplaced => {
                let mut collections = data.collections.iter();
                app.running
                    && rule.editable
                    && !rule.blocked
                    && !rule.quick
                    && !rule.search_only
                    && !collections.any(|entry| rule.collections.contains(&entry.id))
            }
            Self::Links => data.links.iter().any(|link| link.app == app.id),
        }
    }

    /// The change that adds an app here or takes it away.
    fn change(&self, app: &str, on: bool, data: &Preferences) -> Option<UiCommand> {
        let edit = |field: &str| UiCommand::AppEdit {
            id: app.to_owned(),
            field: field.to_owned(),
            value: AppFieldValue::Bool(on),
        };
        Some(match self {
            Self::Collection(id) => UiCommand::AppAssign {
                app: app.to_owned(),
                collection: id.clone(),
                on,
            },
            Self::Quick => edit("quick"),
            Self::Search => edit("searchOnly"),
            Self::Hidden => edit("blocked"),
            Self::Unplaced => return None,
            Self::Links if on => UiCommand::AddLink {
                app: app.to_owned(),
            },
            Self::Links => {
                let link = data.links.iter().find(|link| link.app == app)?;
                UiCommand::RemoveLink {
                    id: link.id.clone(),
                }
            }
        })
    }

    /// Whether the list of all apps offers this one.
    fn offers(&self, app: &Application) -> bool {
        match self {
            Self::Links => app.launchable,
            _ => app.rule.editable,
        }
    }
}

/// All places of an app, to read.
fn places(app: &Application, data: &Preferences) -> String {
    let rule = &app.rule;
    if rule.blocked {
        return "Hidden".to_owned();
    }
    let collections = data.collections.iter();
    collections
        .filter(|entry| rule.collections.contains(&entry.id))
        .map(|entry| entry.name.as_str())
        .chain(rule.quick.then_some("Quick Access"))
        .chain(rule.search_only.then_some("Only in search"))
        .collect::<Vec<_>>()
        .join(", ")
}

/// The apps to choose from. Running apps come first, because these are the ones people look for.
fn candidates<'a>(place: &Place, search: &str, data: &'a Preferences) -> Vec<&'a Application> {
    let search = search.trim().to_lowercase();
    let mut apps: Vec<_> = data
        .apps
        .iter()
        .filter(|app| {
            place.offers(app)
                && (search.is_empty()
                    || app.name.to_lowercase().contains(&search)
                    || app.id.to_lowercase().contains(&search))
        })
        .collect();
    apps.sort_by_key(|app| !app.running);
    apps
}

impl Settings {
    pub fn apps_in<'a>(&'a self, place: &'a Place) -> impl Iterator<Item = &'a Application> {
        let apps = self.data.apps.iter();
        apps.filter(move |app| place.has(app, &self.data))
    }

    pub fn has_apps(&self, place: &Place) -> bool {
        // An app that just got a place stays until its options are closed.
        self.apps_in(place).next().is_some()
            || matches!(&self.open, Open::App(open, _) if open == place)
    }

    /// The apps of a place, and a last tile that adds one. What is open appears below its row.
    pub fn app_grid(
        &mut self,
        place: Place,
        width: f32,
        window: &mut Window,
        cx: &mut Context<Self>,
    ) -> AnyElement {
        let is_open = |app: &Application| matches!(&self.open, Open::App(at, id) if *at == place && *id == app.id);
        let apps: Vec<Application> = self
            .data
            .apps
            .iter()
            .filter(|app| place.has(app, &self.data) || is_open(app))
            .cloned()
            .collect();
        let adds = place != Place::Unplaced;
        let open = apps.iter().position(is_open).or_else(|| {
            let list = Open::Add(place.clone());
            (adds && self.open == list).then_some(apps.len())
        });
        let columns = ((width + GAP) / (TILE + GAP)).floor().max(1.0) as usize;
        let count = apps.len() + usize::from(adds);
        let mut rows = Vec::new();
        for start in (0..count).step_by(columns) {
            let end = (start + columns).min(count);
            let tiles: Vec<_> = (start..end)
                .map(|index| match apps.get(index) {
                    Some(app) => self.app_tile(&place, app, open == Some(index), cx),
                    None => self.add_tile(&place, open == Some(index), cx),
                })
                .collect();
            rows.push(div().flex().gap(px(GAP)).children(tiles).into_any_element());
            if let Some(open) = open.filter(|open| (start..end).contains(open)) {
                let middle = (open - start) as f32 * (TILE + GAP) + TILE / 2.0;
                rows.push(match apps.get(open) {
                    Some(app) => self.app_options(app, middle, window, cx),
                    None => self.app_list(&place, middle, window, cx),
                });
            }
        }
        column().gap(px(8.0)).children(rows).into_any_element()
    }

    fn app_tile(
        &self,
        place: &Place,
        app: &Application,
        open: bool,
        cx: &Context<Self>,
    ) -> AnyElement {
        let p = self.palette;
        let here = place.has(app, &self.data);
        let next = Open::App(place.clone(), app.id.clone());
        let picture = icon(
            &self.theme,
            &app.icon,
            &app.name,
            46.0,
            if here { 1.0 } else { 0.35 },
            p,
        );
        tile(
            format!("{}-{}", place.key(), app.id),
            &app.name,
            open,
            picture,
            self,
            cx,
            move |me, window, cx| me.toggle_open(next.clone(), window, cx),
        )
    }

    fn add_tile(&self, place: &Place, open: bool, cx: &Context<Self>) -> AnyElement {
        let p = self.palette;
        let next = Open::Add(place.clone());
        let picture = div()
            .size(px(46.0))
            .flex()
            .items_center()
            .justify_center()
            .rounded(px(11.0))
            .border_1()
            .border_dashed()
            .border_color(p.track)
            .text_color(p.dim)
            .child(symbol(Symbol::Plus, 18.0))
            .into_any_element();
        tile(
            format!("{}-add", place.key()),
            "Add",
            open,
            picture,
            self,
            cx,
            move |me, window, cx| me.toggle_open(next.clone(), window, cx),
        )
    }

    /// Everything that can be set for one app.
    fn app_options(
        &mut self,
        app: &Application,
        middle: f32,
        window: &mut Window,
        cx: &mut Context<Self>,
    ) -> AnyElement {
        let p = self.palette;
        let rule = &app.rule;
        let edit = |field: &str, on: bool| UiCommand::AppEdit {
            id: app.id.clone(),
            field: field.to_owned(),
            value: AppFieldValue::Bool(on),
        };
        let title = self.app_title(app, window, cx);
        let more = self
            .more_app_options
            .then(|| self.more_app_options(app, window, cx));
        let chips = |name: &'static str, chips: Vec<AnyElement>| {
            column()
                .gap(px(6.0))
                .child(secondary(name, p))
                .child(row().flex_wrap().gap(px(6.0)).children(chips))
        };
        let flag = |field: &'static str, name: &'static str, on: bool, help: &'static str| {
            let id = SharedString::from(format!("app-{field}"));
            chip(id, name, on, help, edit(field, !on), self, cx).into_any_element()
        };
        let shown = !rule.blocked;
        let mut appears: Vec<_> = self
            .data
            .collections
            .iter()
            .map(|entry| {
                let on = shown && rule.collections.contains(&entry.id);
                chip(
                    SharedString::from(format!("app-collection-{}", entry.id)),
                    entry.name.clone(),
                    on,
                    Help::None,
                    UiCommand::AppAssign {
                        app: app.id.clone(),
                        collection: entry.id.clone(),
                        on: !on,
                    },
                    self,
                    cx,
                )
                .into_any_element()
            })
            .collect();
        appears.push(flag(
            "quick",
            "Quick Access",
            shown && rule.quick,
            "Always at hand, in every collection.",
        ));
        appears.push(flag(
            "searchOnly",
            "Only in search",
            shown && rule.search_only,
            "Shows up when you type its name, or where it has a window.",
        ));
        let windows = vec![
            flag(
                "perCollection",
                "Own window in each collection",
                rule.per_collection,
                "For a browser or a file manager. If a collection has no window yet, the app opens one.",
            ),
            flag(
                "allDesktops",
                "On all desktops",
                rule.all_desktops,
                "Its windows never count as misplaced.",
            ),
        ];
        let options = column()
            .p(px(14.0))
            .gap(px(12.0))
            .child(title)
            .when(rule.blocked, |element| {
                element.child(
                    row()
                        .flex_wrap()
                        .child(secondary("The switcher never shows this app.", p))
                        .child(button(
                            "app-show",
                            "Show in Switcher",
                            false,
                            true,
                            Help::None,
                            self,
                            cx,
                            {
                                let show = edit("blocked", false);
                                move |me, _, _| me.send(show.clone())
                            },
                        )),
                )
            })
            .child(chips("Appears in", appears))
            .child(chips("Windows", windows))
            .children(more);
        self.open_box(app.name.clone(), middle, options, cx)
    }

    fn app_title(&mut self, app: &Application, window: &mut Window, cx: &mut Context<Self>) -> Div {
        let p = self.palette;
        let id = app.id.clone();
        let name = if self.renaming_app.as_ref() == Some(&id) {
            let field = self.app_name_field(app, window, cx);
            div()
                .w(px(230.0))
                .ml(px(-8.0))
                .child(field)
                .into_any_element()
        } else {
            let app = app.clone();
            row()
                .min_w_0()
                .gap(px(4.0))
                .child(
                    div()
                        .min_w_0()
                        .truncate()
                        .text_size(px(14.0))
                        .font_weight(SEMIBOLD)
                        .child(app.name.clone()),
                )
                .child(icon_button(
                    "app-rename",
                    "Rename",
                    Symbol::Pencil,
                    p,
                    cx,
                    move |me, _, window, cx| {
                        me.renaming_app = Some(app.id.clone());
                        let field = me.app_name_field(&app, window, cx);
                        field.update(cx, |field, cx| {
                            field.focus_and_select_all(&app.rule.name, window, cx);
                        });
                    },
                ))
                .into_any_element()
        };
        let blocked = app.rule.blocked;
        let dots = icon_button(
            "app-menu",
            "More for this app",
            Symbol::Dots,
            p,
            cx,
            move |me, place, window, cx| {
                let hidden = id.clone();
                let items = vec![
                    MenuItem::new(
                        if blocked {
                            "Show in Switcher"
                        } else {
                            "Hide from Switcher"
                        },
                        move |me: &mut Self, _, _| {
                            me.send(UiCommand::AppEdit {
                                id: hidden.clone(),
                                field: "blocked".to_string(),
                                value: AppFieldValue::Bool(!blocked),
                            });
                        },
                    ),
                    MenuItem::new(
                        if me.more_app_options {
                            "Fewer Options"
                        } else {
                            "More Options"
                        },
                        |me: &mut Self, _, _| {
                            me.more_app_options = !me.more_app_options;
                            me.reveal.set(true);
                        },
                    ),
                ];
                me.open_menu("app-menu", "More for this app", place, items, window, cx);
            },
        );
        row()
            .h(px(32.0))
            .gap(px(10.0))
            .child(icon(&self.theme, &app.icon, &app.name, 32.0, 1.0, p))
            .child(name)
            .child(div().flex_1())
            .child(dots)
    }

    fn app_name_field(
        &mut self,
        app: &Application,
        window: &mut Window,
        cx: &mut Context<Self>,
    ) -> gpui::Entity<super::TextField> {
        self.field(
            format!("app-name-{}", app.id),
            FieldTarget::AppName(app.id.clone()),
            &app.rule.name,
            "Name of the app",
            "Own name, or empty for the usual one",
            TextFieldOptions {
                compact: true,
                ..TextFieldOptions::default()
            },
            window,
            cx,
        )
    }

    /// Needed only if the app does something unusual.
    fn more_app_options(
        &mut self,
        app: &Application,
        window: &mut Window,
        cx: &mut Context<Self>,
    ) -> Div {
        let p = self.palette;
        let line = |name: &'static str, help: &'static str, control: AnyElement| {
            row()
                .flex_wrap()
                .justify_between()
                .gap_x(px(14.0))
                .gap_y(px(6.0))
                .child(
                    column()
                        .flex_1()
                        .min_w(px(220.0))
                        .child(name)
                        .child(secondary(help, p)),
                )
                .child(control)
        };
        let options = column()
            .gap(px(10.0))
            .pt(px(12.0))
            .border_t_1()
            .border_color(p.line);
        if !app.launchable {
            return options.child(secondary(
                "This app is not in the application menu, so there is nothing else to set.",
                p,
            ));
        }
        let identity = self.field(
            format!("app-match-{}", app.id),
            FieldTarget::AppMatch(app.id.clone()),
            &app.rule.identity_match,
            "Window identity match",
            "Automatic",
            TextFieldOptions::default(),
            window,
            cx,
        );
        let id = app.id.clone();
        options
            .child(line(
                "Window identity match",
                "If its windows count as another app: the identifier that the page Diagnostics shows for them.",
                div().w(px(240.0)).child(identity).into_any_element(),
            ))
            .child(line(
                "New-window action",
                "How the app opens another window, for example in a collection that has none.",
                chooser(
                    "app-action",
                    "New-window action",
                    &app.rule.new_window_action,
                    app.rule.actions.clone(),
                    Help::None,
                    self,
                    cx,
                    move |me, value| {
                        me.send(UiCommand::AppEdit {
                            id: id.clone(),
                            field: "newWindowAction".to_string(),
                            value: AppFieldValue::Text(value.to_string()),
                        });
                    },
                )
                .into_any_element(),
            ))
    }

    fn app_search_field(
        &mut self,
        window: &mut Window,
        cx: &mut Context<Self>,
    ) -> gpui::Entity<super::TextField> {
        let search = self.app_search.clone();
        self.field(
            "app-search".to_owned(),
            FieldTarget::AppSearch,
            &search,
            "Find an app",
            "Find an app",
            TextFieldOptions {
                live: true,
                ..TextFieldOptions::default()
            },
            window,
            cx,
        )
    }

    /// The list of all apps opens empty and ready to type.
    pub fn start_app_search(&mut self, window: &mut Window, cx: &mut Context<Self>) {
        self.app_search.clear();
        self.candidate = 0;
        self.candidates.scroll_to_item(0, ScrollStrategy::Top);
        self.send(UiCommand::RefreshApps);
        let field = self.app_search_field(window, cx);
        field.update(cx, |field, cx| field.focus_and_select_all("", window, cx));
    }

    /// All apps. A click adds one or takes it away, and the list stays open.
    pub fn app_list(
        &mut self,
        place: &Place,
        middle: f32,
        window: &mut Window,
        cx: &mut Context<Self>,
    ) -> AnyElement {
        let p = self.palette;
        let field = self.app_search_field(window, cx);
        let count = candidates(place, &self.app_search, &self.data).len();
        let place = place.clone();
        let keys = place.clone();
        let list = column()
            .p(px(8.0))
            .gap(px(6.0))
            .on_key_down(cx.listener(move |me, event: &KeyDownEvent, _, cx| {
                me.app_list_key(&keys, event, cx);
            }))
            .child(
                row()
                    .gap(px(8.0))
                    .pl(px(6.0))
                    .text_color(p.dim)
                    .child(symbol(Symbol::Search, 14.0))
                    .child(div().flex_1().min_w_0().text_color(p.text).child(field)),
            )
            .child(if count == 0 {
                secondary("No app has this name.", p)
                    .p(px(8.0))
                    .into_any_element()
            } else {
                uniform_list(
                    "app-list",
                    count,
                    cx.processor(move |me, range: Range<usize>, _, cx| {
                        me.app_lines(&place, range, cx)
                    }),
                )
                .track_scroll(&self.candidates)
                .h(px(LINE * count.min(LINES) as f32))
                .into_any_element()
            });
        self.open_box("All apps".to_owned(), middle, list, cx)
    }

    fn app_lines(
        &self,
        place: &Place,
        range: Range<usize>,
        cx: &mut Context<Self>,
    ) -> Vec<AnyElement> {
        let p = self.palette;
        let apps = candidates(place, &self.app_search, &self.data);
        let apps = apps.into_iter().enumerate();
        apps.skip(range.start)
            .take(range.len())
            .map(|(index, app)| {
                let on = place.has(app, &self.data);
                let current = index == self.candidate;
                let change = place.change(&app.id, !on, &self.data);
                div()
                    .id(SharedString::from(format!("app-line-{}", app.id)))
                    .role(Role::ListBoxOption)
                    .aria_label(app.name.clone())
                    .aria_selected(on)
                    .when(current, |line| line.aria_active_descendant())
                    .w_full()
                    .h(px(LINE))
                    .px(px(6.0))
                    .flex()
                    .items_center()
                    .gap(px(10.0))
                    .rounded(px(7.0))
                    .cursor_pointer()
                    .when(current, |line| line.bg(p.accent.alpha(0.16)))
                    .on_mouse_move(cx.listener(move |me, _, _, cx| {
                        if me.candidate != index {
                            me.candidate = index;
                            cx.notify();
                        }
                    }))
                    .on_click(cx.listener(move |me, _, _, cx| {
                        me.candidate = index;
                        if let Some(change) = &change {
                            me.send(change.clone());
                        }
                        cx.notify();
                    }))
                    .child(icon(&self.theme, &app.icon, &app.name, 22.0, 1.0, p))
                    .child(
                        div()
                            .flex_shrink_0()
                            .max_w(px(300.0))
                            .truncate()
                            .font_weight(MEDIUM)
                            .child(app.name.clone()),
                    )
                    .child(
                        secondary(places(app, &self.data), p)
                            .flex_1()
                            .min_w_0()
                            .truncate(),
                    )
                    .child(if on {
                        div().text_color(p.blue).child(symbol(Symbol::Check, 15.0))
                    } else {
                        div()
                            .text_color(p.dim)
                            .opacity(if current { 1.0 } else { 0.0 })
                            .child(symbol(Symbol::Plus, 15.0))
                    })
                    .into_any_element()
            })
            .collect()
    }

    fn app_list_key(&mut self, place: &Place, event: &KeyDownEvent, cx: &mut Context<Self>) {
        let apps = candidates(place, &self.app_search, &self.data);
        let last = apps.len().saturating_sub(1);
        match event.keystroke.key.as_str() {
            "down" => self.candidate = (self.candidate + 1).min(last),
            "up" => self.candidate = self.candidate.min(last).saturating_sub(1),
            "enter" => {
                if let Some(app) = apps.get(self.candidate.min(last)) {
                    let on = place.has(app, &self.data);
                    if let Some(change) = place.change(&app.id, !on, &self.data) {
                        self.send(change);
                    }
                }
            }
            _ => return,
        }
        self.candidates
            .scroll_to_item(self.candidate, ScrollStrategy::Nearest);
        cx.stop_propagation();
        cx.notify();
    }
}

fn tile(
    id: String,
    name: &str,
    open: bool,
    picture: AnyElement,
    me: &Settings,
    cx: &Context<Settings>,
    act: impl Fn(&mut Settings, &mut Window, &mut Context<Settings>) + 'static,
) -> AnyElement {
    let p = me.palette;
    control(
        SharedString::from(id),
        name.to_owned(),
        true,
        Help::None,
        p,
        cx,
        move |me, _, window, cx| act(me, window, cx),
    )
    .aria_expanded(open)
    .w(px(TILE))
    .flex_col()
    .gap(px(5.0))
    .px(px(3.0))
    .pt(px(6.0))
    .pb(px(5.0))
    .rounded(px(10.0))
    .when(open, |tile| tile.bg(p.accent.alpha(0.20)))
    .when(!open, |tile| {
        tile.hover(move |style| style.bg(p.accent.alpha(0.10)))
    })
    .child(picture)
    .child(
        div()
            .w_full()
            .truncate()
            .text_center()
            .text_size(px(12.0))
            .line_height(px(15.0))
            .child(name.to_owned()),
    )
    .into_any_element()
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::platform::{Collection, Rule};

    fn data() -> Preferences {
        let app = |id: &str, running: bool, rule: Rule| Application {
            id: id.to_owned(),
            name: id.to_uppercase(),
            running,
            launchable: true,
            rule: Rule {
                editable: true,
                ..rule
            },
            ..Application::default()
        };
        let work = Rule {
            collections: vec!["work".to_owned()],
            quick: true,
            ..Rule::default()
        };
        let removed = Rule {
            collections: vec!["removed".to_owned()],
            ..Rule::default()
        };
        let blocked = Rule {
            blocked: true,
            ..work.clone()
        };
        Preferences {
            collections: vec![Collection {
                id: "work".to_owned(),
                name: "Work".to_owned(),
                ..Collection::default()
            }],
            apps: vec![
                app("browser", false, work),
                app("chat", true, removed),
                app("mail", true, blocked),
            ],
            ..Preferences::default()
        }
    }

    #[test]
    fn running_apps_without_a_place_are_found() {
        let data = data();
        let unplaced = |index: usize| Place::Unplaced.has(&data.apps[index], &data);
        assert!(!unplaced(0));
        // Its only collection does not exist anymore.
        assert!(unplaced(1));
        assert!(!unplaced(2));
        let work = Place::Collection("work".to_owned());
        assert!(work.has(&data.apps[0], &data));
        assert!(!work.has(&data.apps[2], &data));
    }

    #[test]
    fn the_list_says_where_an_app_is_and_starts_with_running_apps() {
        let data = data();
        assert_eq!(places(&data.apps[0], &data), "Work, Quick Access");
        assert_eq!(places(&data.apps[1], &data), "");
        assert_eq!(places(&data.apps[2], &data), "Hidden");
        let names = |search: &str| -> Vec<&str> {
            let apps = candidates(&Place::Quick, search, &data);
            apps.into_iter().map(|app| app.id.as_str()).collect()
        };
        assert_eq!(names(""), ["chat", "mail", "browser"]);
        assert_eq!(names(" BROW"), ["browser"]);
    }
}
