//! Apps as icons, and the options of one app. Used by several pages.
use super::dialog::Answer;
use super::icons::{Symbol, dashed_edge, symbol};
use super::menu::MenuItem;
use super::text_field::{TextField, TextFieldOptions};
use super::widgets::{
    CORNER, Help, Kind, app_icon, button, chip, chooser, column, control, divider, flow,
    more_button, note, row, symbol_button,
};
use super::{FieldTarget, Open, Settings};
use crate::overlay::text_width;
use crate::platform::{AppFieldValue, Application, Preferences, UiCommand};
use crate::style::BOLD;
use gpui::{
    AnyElement, Context, Div, Entity, FontWeight, SharedString, Stateful, Window, div, prelude::*,
    px,
};

const TILE: f32 = 76.0;
/// Space for the name of a tile.
const NAME: f32 = TILE - 8.0;
/// How strong an app is that is not here anymore.
const GONE: f32 = 0.4;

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

    pub fn has(&self, app: &Application, data: &Preferences) -> bool {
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
    pub fn change(&self, app: &str, on: bool, data: &Preferences) -> Option<UiCommand> {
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
    pub fn offers(&self, app: &Application) -> bool {
        match self {
            Self::Links => app.launchable,
            _ => app.rule.editable,
        }
    }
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

    pub fn edit_app(&self, id: &str, field: &str, value: AppFieldValue) {
        self.send(UiCommand::AppEdit {
            id: id.to_owned(),
            field: field.to_owned(),
            value,
        });
    }

    /// The apps of a place, and a last tile that adds one. The options of an app appear below.
    pub fn app_grid(&mut self, place: &Place, window: &mut Window, cx: &mut Context<Self>) -> Div {
        let is_open = |app: &Application| matches!(&self.open, Open::App(at, id) if at == place && *id == app.id);
        let shown = self.data.apps.iter();
        // An app that was just taken out stays until its options are closed, so that a wrong click can
        // be undone.
        let shown: Vec<_> = shown
            .filter(|app| place.has(app, &self.data) || is_open(app))
            .collect();
        let open = shown.iter().find(|app| is_open(app)).copied().cloned();
        let tiles: Vec<_> = shown
            .into_iter()
            .map(|app| self.app_tile(place, app, is_open(app), window, cx))
            .collect();
        let add = (*place != Place::Unplaced).then(|| self.add_tile(place, cx));
        let options = open.map(|app| self.app_options(&app, window, cx));
        column()
            .gap(px(10.0))
            .child(flow(4.0).children(tiles).children(add))
            .children(options)
    }

    fn app_tile(
        &self,
        place: &Place,
        app: &Application,
        open: bool,
        window: &Window,
        cx: &Context<Self>,
    ) -> Stateful<Div> {
        let p = self.palette;
        let next = Open::App(place.clone(), app.id.clone());
        // The pointer shows a name that does not fit.
        let help = if text_width(window, &app.name, 12.0, FontWeight::NORMAL) > NAME {
            Help::Tip(app.name.clone().into())
        } else {
            Help::None
        };
        let tile = control(
            SharedString::from(format!("{}-{}", place.key(), app.id)),
            app.name.clone(),
            true,
            help,
            p,
            cx,
            move |me, _, window, cx| me.toggle_open(next.clone(), window, cx),
        )
        .aria_expanded(open)
        .when(open, |tile| tile.bg(p.accent.alpha(0.22)));
        let content = tile_content(app_icon(self, app, 44.0), app.name.clone());
        let here = place.has(app, &self.data);
        filled_tile(tile, content.when(!here, |content| content.opacity(GONE)))
    }

    fn add_tile(&self, place: &Place, cx: &Context<Self>) -> Stateful<Div> {
        let p = self.palette;
        let target = place.clone();
        let picture = div()
            .relative()
            .size(px(44.0))
            .flex()
            .items_center()
            .justify_center()
            .text_color(p.secondary)
            .child(dashed_edge(10.0, p.tertiary))
            .child(symbol(Symbol::Plus, 15.0));
        let tile = control(
            SharedString::from(format!("{}-add", place.key())),
            "Add",
            true,
            Help::None,
            p,
            cx,
            move |me, bounds, window, cx| me.open_add_list(target.clone(), bounds, window, cx),
        )
        .aria_expanded(self.is_adding(place, cx));
        filled_tile(tile, tile_content(picture, "Add")).children(self.list_target(place, cx))
    }

    /// Everything that can be set for one app.
    fn app_options(
        &mut self,
        app: &Application,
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
        let flag = |field: &str, name: &'static str, on: bool, help: String| {
            let id = SharedString::from(format!("app-{field}"));
            chip(
                id,
                name,
                on,
                Help::Line(help.into()),
                edit(field, !on),
                self,
                cx,
            )
        };
        let shown = !rule.blocked;
        let collections = self.data.collections.iter().map(|entry| {
            let on = shown && rule.collections.contains(&entry.id);
            chip(
                SharedString::from(format!("app-collection-{}", entry.id)),
                entry.name.clone(),
                on,
                Help::Line(format!("Shows up in {}.", entry.name).into()),
                UiCommand::AppAssign {
                    app: app.id.clone(),
                    collection: entry.id.clone(),
                    on: !on,
                },
                self,
                cx,
            )
        });
        let appears = flow(8.0)
            .children(collections)
            .child(flag(
                "quick",
                "Quick Access",
                shown && rule.quick,
                "Always at hand, in every collection.".to_owned(),
            ))
            .child(flag(
                "searchOnly",
                "Only in search",
                shown && rule.search_only,
                "Shows up when you type its name, or where it has a window.".to_owned(),
            ));
        let windows = flow(8.0).child(flag(
            "perCollection",
            "Own window in each collection",
            rule.per_collection,
            format!(
                "If a collection has no window of {} yet, the app opens one.",
                app.name
            ),
        ));
        let line = |name: &'static str, chips: Div| {
            row()
                .items_start()
                .gap(px(10.0))
                .child(
                    div()
                        .w(px(76.0))
                        .flex_shrink_0()
                        .py(px(5.0))
                        .text_color(p.secondary)
                        .child(name),
                )
                .child(chips.flex_1().min_w_0())
        };
        let hidden = rule.blocked.then(|| {
            let show = edit("blocked", false);
            flow(10.0)
                .child(
                    div()
                        .text_color(p.secondary)
                        .child("The switcher never shows this app."),
                )
                .child(button(
                    "app-show",
                    "Show in Switcher",
                    Kind::Usual,
                    true,
                    Help::None,
                    self,
                    cx,
                    move |me, _, _| me.send(show.clone()),
                ))
        });
        let options = column()
            .gap(px(12.0))
            .child(title)
            .children(hidden)
            .child(line("Appears in", appears))
            .child(line("Windows", windows))
            .children(more);
        let standard = format!("Choose where {} appears.", app.name);
        self.open_box(app.name.clone(), options, Some(standard), cx)
    }

    fn app_title(&mut self, app: &Application, window: &mut Window, cx: &mut Context<Self>) -> Div {
        let p = self.palette;
        let name = if self.renaming_app.as_ref() == Some(&app.id) {
            let field = self.app_name_field(app, window, cx);
            div().w(px(220.0)).child(field)
        } else {
            let renamed = app.clone();
            let rename = symbol_button(
                "app-rename",
                "Rename",
                Symbol::Pencil,
                p,
                cx,
                move |me, _, window, cx| {
                    me.renaming_app = Some(renamed.id.clone());
                    let field = me.app_name_field(&renamed, window, cx);
                    field.update(cx, |field, cx| {
                        field.focus_and_select_all(&renamed.name, window, cx);
                    });
                },
            );
            row()
                .min_w_0()
                .gap(px(4.0))
                .child(
                    div()
                        .min_w_0()
                        .truncate()
                        .font_weight(BOLD)
                        .child(app.name.clone()),
                )
                .child(rename)
        };
        let (id, blocked) = (app.id.clone(), app.rule.blocked);
        let title = format!("More for {}", app.name);
        let menu_title = title.clone();
        let named = app.name.clone();
        let more = more_button("app-menu", title, p, cx, move |me, place, window, cx| {
            let (hidden, forgotten, name) = (id.clone(), id.clone(), named.clone());
            let hide = if blocked {
                "Show in Switcher"
            } else {
                "Hide from Switcher"
            };
            let more = if me.more_app_options {
                "Fewer Options"
            } else {
                "More Options"
            };
            let items = vec![
                MenuItem::new(hide, move |me, _, _| {
                    me.edit_app(&hidden, "blocked", AppFieldValue::Bool(!blocked));
                }),
                MenuItem::new(more, |me, _, _| {
                    me.more_app_options = !me.more_app_options;
                    me.reveal.set(true);
                }),
                MenuItem::new("Forget...", move |me, window, cx| {
                    me.ask_to_forget(&forgotten, &name, window, cx);
                })
                .separated(),
            ];
            me.open_menu("app-menu", menu_title.clone(), place, items, window, cx);
        });
        row()
            .h(px(24.0))
            .gap(px(8.0))
            .child(app_icon(self, app, 24.0))
            .child(name)
            .child(div().flex_1())
            .child(more)
    }

    fn ask_to_forget(&mut self, id: &str, name: &str, window: &mut Window, cx: &mut Context<Self>) {
        let app = id.to_owned();
        let forget = move |me: &mut Self, _: &mut Window, _: &mut Context<Self>| {
            me.open = Open::Nothing;
            me.send(UiCommand::ForgetApp { app: app.clone() });
        };
        self.ask(
            format!("Forget {name}?"),
            "Desktop Collections removes the app from all collections, from the links and from the \
             statistics. The app itself stays on your computer.",
            vec![Answer::new("Forget", forget), Answer::cancel()],
            window,
            cx,
        );
    }

    fn app_name_field(
        &mut self,
        app: &Application,
        window: &mut Window,
        cx: &mut Context<Self>,
    ) -> Entity<TextField> {
        self.field(
            format!("app-name-{}", app.id),
            FieldTarget::AppName(app.id.clone()),
            &app.name,
            "Name of the app",
            "The usual name",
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
        let options = column().gap(px(12.0)).child(divider(p).mx_0());
        if !app.launchable {
            return options.child(note(
                "This app is not in the application menu, so there is nothing else to set.",
                p,
            ));
        }
        let line = |name: &'static str, about: &'static str, control: AnyElement| {
            row()
                .justify_between()
                .gap(px(16.0))
                .child(
                    column()
                        .flex_1()
                        .min_w_0()
                        .gap(px(2.0))
                        .child(name)
                        .child(note(about, p)),
                )
                .child(control)
        };
        let identity = self.field(
            format!("app-match-{}", app.id),
            FieldTarget::AppMatch(app.id.clone()),
            &app.rule.identity_match,
            "Identifier of its windows",
            "Automatic",
            TextFieldOptions::default(),
            window,
            cx,
        );
        let id = app.id.clone();
        let action = chooser(
            "app-action",
            "New window",
            &app.rule.new_window_action,
            app.rule.actions.clone(),
            false,
            Help::None,
            self,
            cx,
            move |me, value| {
                me.edit_app(
                    &id,
                    "newWindowAction",
                    AppFieldValue::Text(value.to_owned()),
                );
            },
        );
        options
            .child(line(
                "New window",
                "How the app opens another window, for example in a collection that has none.",
                action.into_any_element(),
            ))
            .child(line(
                "Identifier of its windows",
                "Only if they count as another app. The page Diagnostics shows it for each window.",
                div().w(px(220.0)).child(identity).into_any_element(),
            ))
    }
}

fn tile_content(picture: Div, name: impl Into<SharedString>) -> Div {
    column()
        .w_full()
        .items_center()
        .gap(px(5.0))
        .child(picture)
        .child(
            div()
                .w_full()
                .truncate()
                .text_center()
                .text_size(px(12.0))
                .line_height(px(15.0))
                .child(name.into()),
        )
}

fn filled_tile(tile: Stateful<Div>, content: Div) -> Stateful<Div> {
    tile.w(px(TILE))
        .px(px(4.0))
        .py(px(7.0))
        .rounded(px(CORNER))
        .child(content)
}

#[cfg(test)]
pub mod tests {
    use super::*;
    use crate::platform::{Collection, Rule};

    /// A browser at work, a chat without a place and a hidden mail app, both running.
    pub fn data() -> Preferences {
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
}
