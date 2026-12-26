//! The page Collections: a card for each collection, and what belongs to the selected one.
use super::apps::Place;
use super::icons::{Symbol, symbol};
use super::menu::MenuItem;
use super::text_field::TextFieldOptions;
use super::widgets::{
    Help, SEMIBOLD, button, choice, chooser, column, command, control, group, icon_button, label,
    outline, row, secondary, setting,
};
use super::{FieldTarget, Open, Page, Settings};
use crate::platform::{Collection, UiCommand};
use crate::style::icon;
use gpui::{
    AnyElement, Bounds, Context, Div, MouseButton, MouseDownEvent, Pixels, Role, SharedString,
    Window, div, prelude::*, px, size,
};

const CARD: f32 = 164.0;
const CARD_HEIGHT: f32 = 72.0;
const GAP: f32 = 10.0;
/// How many icons a card shows.
const ICONS: usize = 6;

impl Settings {
    pub fn collections_page(
        &mut self,
        width: f32,
        window: &mut Window,
        cx: &mut Context<Self>,
    ) -> AnyElement {
        let p = self.palette;
        if !self.data.ready && self.data.collections.is_empty() {
            return secondary("Waiting for KWin and the list of apps.", p).into_any_element();
        }
        let page = column()
            .gap(px(24.0))
            .children(self.shortcuts_hint(cx))
            .child(self.cards(width, window, cx));
        let Some(collection) = self.selected_collection().cloned() else {
            return page.into_any_element();
        };
        let place = Place::Collection(collection.id.clone());
        let first = self.data.collections.first();
        let is_first = first.is_some_and(|first| first.id == collection.id);
        let homeless = is_first && self.has_apps(&Place::Unplaced);
        page.children(self.displays(&collection, width, cx))
            .child(
                column()
                    .gap(px(8.0))
                    .child(label("Apps", p))
                    .child(self.app_grid(place, width, window, cx)),
            )
            .when(homeless, |page| {
                page.child(
                    column()
                        .gap(px(8.0))
                        .child(
                            row()
                                .flex_wrap()
                                .child(label("Not in a collection yet", p))
                                .child(secondary(
                                    format!(
                                        "The switcher shows them in {} while they run.",
                                        collection.name
                                    ),
                                    p,
                                )),
                        )
                        .child(self.app_grid(Place::Unplaced, width, window, cx)),
                )
            })
            .child(self.link_apps(&collection, cx))
            .into_any_element()
    }

    pub fn selected_collection(&self) -> Option<&Collection> {
        let mut collections = self.data.collections.iter();
        collections.find(|entry| entry.id == self.collection)
    }

    /// A new user would otherwise press the key of the switcher in vain.
    fn shortcuts_hint(&self, cx: &Context<Self>) -> Option<Div> {
        if !self.data.ready || self.data.options.shortcuts_enabled {
            return None;
        }
        let p = self.palette;
        let mut shortcuts = self.data.shortcuts.iter();
        let switcher = shortcuts.find(|entry| entry.id == "switcher" && !entry.key.is_empty());
        let key = switcher.map_or("a shortcut", |entry| entry.key.as_str());
        let hint = setting(
            format!("The shortcuts are off. Turn them on to open the switcher with {key}."),
            button(
                "set-up-shortcuts",
                "Set Up Shortcuts",
                true,
                true,
                Help::None,
                self,
                cx,
                |me, window, cx| me.show_page(Page::Shortcuts, window, cx),
            ),
        );
        Some(group([hint.into_any_element()], p))
    }

    fn cards(&mut self, width: f32, window: &mut Window, cx: &mut Context<Self>) -> Div {
        let columns = ((width + GAP) / (CARD + GAP)).max(1.0) as u16;
        let collections = self.data.collections.clone();
        let cards: Vec<_> = collections
            .iter()
            .enumerate()
            .map(|(index, entry)| self.card(index, entry, window, cx))
            .collect();
        let p = self.palette;
        let add = control(
            "collection-new",
            "Add Collection",
            self.data.ready,
            "Adds a collection with a desktop of its own.",
            p,
            cx,
            |me, _, _, _| {
                me.adding_collection = true;
                me.send(UiCommand::CollectionAdd);
            },
        )
        .h(px(CARD_HEIGHT))
        .justify_center()
        .rounded(px(10.0))
        .border_dashed()
        .border_color(p.track)
        .text_color(p.dim)
        .when(self.data.ready, |add| {
            add.hover(move |style| style.bg(p.card).text_color(p.text))
        })
        .child(symbol(Symbol::Plus, 20.0));
        div()
            .grid()
            .grid_cols(columns)
            .gap(px(GAP))
            .children(cards)
            .child(add)
    }

    fn card(
        &mut self,
        index: usize,
        entry: &Collection,
        window: &mut Window,
        cx: &mut Context<Self>,
    ) -> AnyElement {
        let p = self.palette;
        let selected = entry.id == self.collection;
        let visible = entry.id == self.data.visible;
        let group = SharedString::from(format!("card-{}", entry.id));
        let name = if self.renaming_collection.as_ref() == Some(&entry.id) {
            let field = self.field(
                format!("collection-name-{}", entry.id),
                FieldTarget::CollectionName(entry.id.clone()),
                &entry.name,
                "Name of the collection",
                "Name",
                TextFieldOptions {
                    compact: true,
                    ..TextFieldOptions::default()
                },
                window,
                cx,
            );
            // The letters stay where they were.
            div()
                .flex_1()
                .min_w_0()
                .ml(px(-8.0))
                .child(field)
                .into_any_element()
        } else {
            row()
                .flex_1()
                .min_w_0()
                .gap(px(6.0))
                .h(px(23.0))
                .child(
                    div()
                        .min_w_0()
                        .truncate()
                        .font_weight(SEMIBOLD)
                        .child(entry.name.clone()),
                )
                .when(visible, |name| {
                    name.child(
                        div()
                            .size(px(7.0))
                            .flex_shrink_0()
                            .rounded(px(4.0))
                            .bg(p.green),
                    )
                })
                .into_any_element()
        };
        let apps: Vec<_> = self
            .apps_in(&Place::Collection(entry.id.clone()))
            .map(|app| icon(&self.theme, &app.icon, &app.name, 18.0, 1.0, p))
            .collect();
        let more = apps.len().saturating_sub(ICONS);
        let id = entry.id.clone();
        let pressed = entry.id.clone();
        let dots = icon_button(
            SharedString::from(format!("collection-menu-{}", entry.id)),
            format!("Options for {}", entry.name),
            Symbol::Dots,
            p,
            cx,
            {
                let id = entry.id.clone();
                move |me, place, window, cx| me.open_collection_menu(&id, index, place, window, cx)
            },
        )
        .when(!selected, |dots| {
            dots.opacity(0.0)
                .group_hover(group.clone(), |style| style.opacity(1.0))
                .focus_visible(move |style| style.opacity(1.0).border_color(p.blue))
        });
        control(
            SharedString::from(format!("collection-{}", entry.id)),
            if visible {
                format!("{}, visible now", entry.name)
            } else {
                entry.name.clone()
            },
            true,
            Help::None,
            p,
            cx,
            move |me, _, _, cx| me.select_collection(&id, cx),
        )
        .group(group)
        .role(Role::ListBoxOption)
        .aria_selected(selected)
        .min_w_0()
        .h(px(CARD_HEIGHT))
        .flex_col()
        .items_start()
        .justify_between()
        .pl(px(13.0))
        .pr(px(7.0))
        .pt(px(8.0))
        .pb(px(12.0))
        .rounded(px(10.0))
        .bg(p.card)
        .when(!selected, |card| {
            card.border_color(p.line)
                .hover(move |style| style.border_color(p.track))
        })
        .on_mouse_down(
            MouseButton::Left,
            cx.listener({
                let id = pressed.clone();
                move |me, event: &MouseDownEvent, window, cx| {
                    if event.click_count == 2 {
                        me.start_collection_rename(id.clone(), window, cx);
                        window.prevent_default();
                        cx.stop_propagation();
                    }
                }
            }),
        )
        .on_mouse_down(
            MouseButton::Right,
            cx.listener(move |me, event: &MouseDownEvent, window, cx| {
                me.select_collection(&pressed, cx);
                let pointer = Bounds::new(event.position, size(px(0.0), px(0.0)));
                me.open_collection_menu(&pressed, index, pointer, window, cx);
                window.prevent_default();
                cx.stop_propagation();
            }),
        )
        .when(selected, |card| card.child(outline(p)))
        .child(row().w_full().gap(px(4.0)).child(name).child(dots))
        .child(if apps.is_empty() {
            secondary("No apps yet", p).h(px(18.0))
        } else {
            row()
                .gap(px(4.0))
                .children(apps.into_iter().take(ICONS))
                .when(more > 0, |icons| {
                    icons.child(secondary(format!("+{more}"), p).pl(px(1.0)))
                })
        })
        .into_any_element()
    }

    fn open_collection_menu(
        &mut self,
        id: &str,
        index: usize,
        place: Bounds<Pixels>,
        window: &mut Window,
        cx: &mut Context<Self>,
    ) {
        let count = self.data.collections.len();
        let step = |name: &'static str, offset: i32, enabled: bool| {
            let id = id.to_owned();
            MenuItem::new(name, move |me, _, _| {
                me.send(UiCommand::CollectionReorder {
                    id: id.clone(),
                    offset,
                });
            })
            .enabled(enabled)
        };
        let renamed = id.to_owned();
        let removed = id.to_owned();
        let items = vec![
            MenuItem::new("Rename", move |me, window, cx| {
                me.start_collection_rename(renamed.clone(), window, cx);
            }),
            step("Move Left", -1, index > 0),
            step("Move Right", 1, index + 1 < count),
            MenuItem::new("Remove", move |me, _, _| {
                me.send(UiCommand::CollectionRemove {
                    id: removed.clone(),
                });
            })
            .asks("Confirm Removal")
            .enabled(count > 1)
            .separated(),
        ];
        let menu = format!("collection-menu-{id}");
        self.open_menu(menu, "Options for the collection", place, items, window, cx);
    }

    pub fn select_collection(&mut self, id: &str, cx: &mut Context<Self>) {
        if self.collection != id {
            self.collection = id.to_owned();
            self.renaming_collection = None;
            self.renaming_app = None;
            self.open = Open::Nothing;
        }
        self.confirmation.clear();
        cx.notify();
    }

    pub fn start_collection_rename(
        &mut self,
        id: String,
        window: &mut Window,
        cx: &mut Context<Self>,
    ) {
        self.select_collection(&id, cx);
        let Some(name) = self.selected_collection().map(|entry| entry.name.clone()) else {
            return;
        };
        let field = self.field(
            format!("collection-name-{id}"),
            FieldTarget::CollectionName(id.clone()),
            &name,
            "Name of the collection",
            "Name",
            TextFieldOptions {
                compact: true,
                ..TextFieldOptions::default()
            },
            window,
            cx,
        );
        self.renaming_collection = Some(id);
        field.update(cx, |field, cx| {
            field.focus_and_select_all(&name, window, cx);
        });
        cx.notify();
    }

    /// The browser and the editor that open the links of a collection.
    fn link_apps(&self, collection: &Collection, cx: &Context<Self>) -> Div {
        let p = self.palette;
        let app_chooser = |editor: bool| {
            let field = if editor { "editor" } else { "browser" };
            let (current, automatic) = if editor {
                (&collection.editor, &collection.automatic_editor)
            } else {
                (&collection.browser, &collection.automatic_browser)
            };
            let automatic = match automatic.as_str() {
                "" => "Automatic".to_owned(),
                app => format!("Automatic ({app})"),
            };
            let automatic = std::iter::once(choice("", automatic));
            let apps = self.data.apps.iter();
            let apps = apps.filter(|app| if editor { app.editor } else { app.browser });
            let choices = automatic.chain(apps.map(|app| choice(app.id.clone(), app.name.clone())));
            let id = collection.id.clone();
            chooser(
                format!("{field}-{id}"),
                if editor { "Editor" } else { "Browser" },
                current,
                choices.collect(),
                format!("Automatic takes the {field} of {}.", collection.name),
                self,
                cx,
                move |me, value| {
                    me.send(UiCommand::CollectionEdit {
                        id: id.clone(),
                        field: field.to_string(),
                        value: value.to_string(),
                    });
                },
            )
        };
        let mut rows = vec![
            setting("Browser", app_chooser(false)).into_any_element(),
            setting("Editor", app_chooser(true)).into_any_element(),
        ];
        let off = match (self.setup.web, self.setup.editor) {
            (true, true) => None,
            (false, false) => Some("Links do not come here yet."),
            (false, true) => Some("Web links do not come here yet."),
            (true, false) => Some("Links to an editor do not come here yet."),
        };
        if let Some(off) = off {
            rows.push(
                setting(
                    off,
                    button(
                        "set-up-links",
                        "Set Up Links",
                        false,
                        true,
                        Help::None,
                        self,
                        cx,
                        |me, window, cx| me.show_page(Page::Links, window, cx),
                    ),
                )
                .text_color(p.dim)
                .into_any_element(),
            );
        }
        column()
            .gap(px(8.0))
            .child(label("Links open in", p))
            .child(group(rows, p))
    }

    /// Switches all displays to a collection, also if somebody changed only one of them.
    pub fn switch_to(&self, collection: &Collection, cx: &Context<Self>) -> impl IntoElement {
        let done = collection.id == self.data.visible
            && collection.id == self.data.active
            && !self.data.out_of_sync;
        command(
            "collection-apply",
            format!("Switch to {}", collection.name),
            self.data.ready && !done,
            "Shows the desktops of this collection.",
            UiCommand::CollectionApply {
                id: collection.id.clone(),
            },
            self,
            cx,
        )
    }
}
