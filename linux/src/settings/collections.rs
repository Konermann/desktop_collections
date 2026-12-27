//! The page Collections: a card for each collection, and what belongs to the selected one.
use super::apps::Place;
use super::dialog::Answer;
use super::icons::{Symbol, dashed_edge, symbol};
use super::menu::MenuItem;
use super::text_field::{TextField, TextFieldOptions};
use super::widgets::{
    CORNER, Help, Kind, app_icon, button, choice, chooser, clear, column, control, flow, group,
    more_button, note, ring, row, section, setting,
};
use super::{FieldTarget, Open, Page, Settings};
use crate::platform::{Collection, OptionValue, UiCommand};
use crate::style::{BOLD, Palette, tooltip_view};
use gpui::{
    AnyElement, Bounds, Context, Div, Entity, MouseButton, MouseDownEvent, Pixels, Render, Role,
    SharedString, Window, div, prelude::*, px, size,
};

/// Space between two cards.
const GAP: f32 = 12.0;
const NARROWEST: f32 = 150.0;
const WIDEST: f32 = 220.0;
const HEIGHT: f32 = 74.0;
/// Space between the edge of a card and its content.
const EDGE: f32 = 12.0;
/// The border says which card is open, so there is always space for it.
const BORDER: f32 = 2.0;
/// How many icons a card shows.
const ICONS: usize = 6;

/// A card on its way to another place.
#[derive(Clone)]
struct DraggedCard {
    id: String,
    name: SharedString,
    width: f32,
    palette: Palette,
}

impl Render for DraggedCard {
    fn render(&mut self, _: &mut Window, _: &mut Context<Self>) -> impl IntoElement {
        let p = self.palette;
        div()
            .w(px(self.width))
            .h(px(HEIGHT))
            .p(px(EDGE))
            .rounded(px(CORNER))
            .bg(p.menu)
            .opacity(0.85)
            .text_color(p.label)
            .text_size(px(13.0))
            .font_weight(BOLD)
            .child(self.name.clone())
    }
}

impl Settings {
    pub fn collections_page(
        &mut self,
        width: f32,
        window: &mut Window,
        cx: &mut Context<Self>,
    ) -> Div {
        let p = self.palette;
        if !self.data.ready && self.data.collections.is_empty() {
            return column().child(note("Waiting for KWin and the list of apps.", p));
        }
        let page = column().child(self.cards(width, window, cx));
        let Some(collection) = self.selected_collection().cloned() else {
            return page;
        };
        let place = Place::Collection(collection.id.clone());
        let first = self.data.collections.first();
        let is_first = first.is_some_and(|first| first.id == collection.id);
        let desktops = self.desktops(&collection, window, cx);
        let apps = self.app_grid(&place, window, cx);
        let homeless = (is_first && self.has_apps(&Place::Unplaced)).then(|| {
            let about = format!(
                "The switcher shows them in {} while they run.",
                collection.name
            );
            let apps = self.app_grid(&Place::Unplaced, window, cx);
            section("Not in a collection yet", about, p).child(apps)
        });
        page.children(desktops)
            .child(section("Apps", "", p).child(apps))
            .children(homeless)
            .child(self.link_apps(&collection, cx))
    }

    pub fn selected_collection(&self) -> Option<&Collection> {
        let mut collections = self.data.collections.iter();
        collections.find(|entry| entry.id == self.collection)
    }

    fn cards(&mut self, width: f32, window: &mut Window, cx: &mut Context<Self>) -> Div {
        let p = self.palette;
        let columns = ((width + GAP) / (NARROWEST + GAP)).floor().max(1.0);
        let card = ((width - GAP * (columns - 1.0)) / columns)
            .floor()
            .min(WIDEST);
        let collections = self.data.collections.clone();
        let cards: Vec<_> = collections
            .iter()
            .enumerate()
            .map(|(index, entry)| self.card(index, entry, card, window, cx))
            .collect();
        let add = control(
            "collection-new",
            "Add a collection",
            self.data.ready,
            "Add a collection",
            p,
            cx,
            |me, _, window, cx| me.add_collection(window, cx),
        )
        .w(px(card))
        .h(px(HEIGHT))
        .justify_center()
        .rounded(px(CORNER))
        .text_color(p.secondary)
        .child(dashed_edge(CORNER, p.tertiary))
        .child(symbol(Symbol::Plus, 15.0));
        flow(GAP).children(cards).child(add)
    }

    fn card(
        &mut self,
        index: usize,
        entry: &Collection,
        width: f32,
        window: &mut Window,
        cx: &mut Context<Self>,
    ) -> AnyElement {
        let p = self.palette;
        let selected = entry.id == self.collection;
        let visible = entry.id == self.data.visible;
        let name = if self.renaming_collection.as_ref() == Some(&entry.id) {
            let field = self.collection_name_field(&entry.id, &entry.name, window, cx);
            div().flex_1().min_w_0().child(field)
        } else {
            div()
                .min_w_0()
                .truncate()
                .font_weight(BOLD)
                .child(entry.name.clone())
        };
        let here = visible.then(|| {
            div()
                .id("here")
                .size(px(7.0))
                .flex_shrink_0()
                .rounded(px(3.5))
                .bg(p.accent)
                .tooltip(tooltip_view("You are here", p))
        });
        let place = Place::Collection(entry.id.clone());
        let apps: Vec<_> = self
            .apps_in(&place)
            .map(|app| app_icon(self, app, 20.0))
            .collect();
        let more = apps.len().saturating_sub(ICONS);
        let icons = if apps.is_empty() {
            row().h(px(20.0)).child(note("No apps yet", p))
        } else {
            row()
                .gap(px(3.0))
                .children(apps.into_iter().take(ICONS))
                .when(more > 0, |icons| icons.child(note(format!("+{more}"), p)))
        };
        let menu = {
            let id = entry.id.clone();
            more_button(
                SharedString::from(format!("collection-menu-{id}")),
                format!("More for {}", entry.name),
                p,
                cx,
                move |me, place, window, cx| {
                    me.open_collection_menu(&id, index, place, window, cx);
                },
            )
            .absolute()
            .top(px(EDGE - 0.5 - BORDER))
            .right(px(EDGE - 0.5 - BORDER))
            .text_color(p.secondary)
        };
        let dragged = DraggedCard {
            id: entry.id.clone(),
            name: entry.name.clone().into(),
            width,
            palette: p,
        };
        let (shown, pressed, target) = (entry.id.clone(), entry.id.clone(), entry.id.clone());
        control(
            SharedString::from(format!("collection-{}", entry.id)),
            if visible {
                format!("{}, you are here", entry.name)
            } else {
                entry.name.clone()
            },
            true,
            Help::None,
            p,
            cx,
            move |me, _, _, cx| me.select_collection(&shown, cx),
        )
        .role(Role::ListBoxOption)
        .aria_selected(selected)
        .w(px(width))
        .h(px(HEIGHT))
        .flex_col()
        .items_start()
        .gap(px(10.0))
        .p(px(EDGE - BORDER))
        .rounded(px(CORNER))
        .border_2()
        .border_color(if selected { p.accent } else { clear() })
        .bg(p.card)
        .focus_visible(move |style| {
            // The border of the open card would hide a ring of the same width.
            style.shadow(ring(p.accent, if selected { 4.0 } else { 2.0 }))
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
                let pointer = Bounds::new(event.position, size(px(0.0), px(0.0)));
                me.open_collection_menu(&pressed, index, pointer, window, cx);
                window.prevent_default();
                cx.stop_propagation();
            }),
        )
        .on_drag(dragged, |dragged, _, _, cx| cx.new(|_| dragged.clone()))
        .drag_over::<DraggedCard>(move |style, _, _, _| style.border_color(p.accent))
        .on_drop(cx.listener(move |me, dragged: &DraggedCard, _, _| {
            me.move_collection_onto(&dragged.id, &target);
        }))
        .child(
            row()
                .w_full()
                .h(px(20.0))
                .pr(px(22.0))
                .gap(px(6.0))
                .children(here)
                .child(name),
        )
        .child(icons)
        .child(menu)
        .into_any_element()
    }

    /// Puts a collection at the place of another one.
    fn move_collection_onto(&mut self, id: &str, target: &str) {
        let index = |id: &str| {
            let mut collections = self.data.collections.iter();
            collections.position(|entry| entry.id == id)
        };
        if let (Some(from), Some(to)) = (index(id), index(target)) {
            self.move_collection(id, to as i32 - from as i32);
        }
    }

    /// `offset` counts the places, to the left below zero.
    fn move_collection(&mut self, id: &str, offset: i32) {
        self.message = None;
        self.send(UiCommand::CollectionReorder {
            id: id.to_owned(),
            offset,
        });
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
            MenuItem::new(name, move |me, _, _| me.move_collection(&id, offset)).enabled(enabled)
        };
        let (renamed, removed) = (id.to_owned(), id.to_owned());
        let items = vec![
            MenuItem::new("Rename", move |me, window, cx| {
                me.start_collection_rename(renamed.clone(), window, cx);
            }),
            step("Move Left", -1, index > 0).separated(),
            step("Move Right", 1, index + 1 < count),
            MenuItem::new("Remove", move |me, window, cx| {
                me.ask_to_remove(&removed, window, cx);
            })
            .enabled(count > 1)
            .separated(),
        ];
        let name = &self.data.collections[index].name;
        let title = format!("More for {name}");
        let menu = format!("collection-menu-{id}");
        self.open_menu(menu, title, place, items, window, cx);
    }

    /// The first new desktop needs the consent of the user, who may have a plan for the desktops.
    fn add_collection(&mut self, window: &mut Window, cx: &mut Context<Self>) {
        let add = |me: &mut Self| {
            me.adding_collection = true;
            me.send(UiCommand::CollectionAdd);
        };
        let decided = self.data.options.auto_manage_desktops.is_some();
        if decided || self.data.free_desktop {
            add(self);
            return;
        }
        let decide = |name: &'static str, on: bool| {
            Answer::new(name, move |me, _, _| {
                me.set_option("autoManageDesktops", OptionValue::Bool(on));
                add(me);
            })
        };
        self.ask(
            "Add a desktop for this collection?",
            "Every collection can have a desktop of its own. The app then adds one for each new \
             collection and removes it together with the collection. You can change this under \
             General.",
            vec![
                decide("Add Desktop", true),
                decide("I Manage Desktops Myself", false),
            ],
            window,
            cx,
        );
    }

    /// Asks first if apps are in the collection, because nobody can bring it back, and before its
    /// desktop goes for the first time.
    fn ask_to_remove(&mut self, id: &str, window: &mut Window, cx: &mut Context<Self>) {
        let Some(entry) = self.data.collections.iter().find(|entry| entry.id == id) else {
            return;
        };
        let (id, name) = (entry.id.clone(), entry.name.clone());
        let decided = self.data.options.auto_manage_desktops;
        let desktops = entry.own_desktops;
        let place = Place::Collection(id.clone());
        let has_apps = self.apps_in(&place).next().is_some();
        let remove = move |me: &mut Self| {
            me.message = None;
            me.send(UiCommand::CollectionRemove { id: id.clone() });
        };
        let title = format!("Remove {name}?");
        let stays = "Its apps stay on your computer and in the other collections.";
        if decided.is_none() && desktops > 0 {
            let decide = |name: String, on: bool| {
                let remove = remove.clone();
                Answer::new(name, move |me, _, _| {
                    me.set_option("autoManageDesktops", OptionValue::Bool(on));
                    remove(me);
                })
            };
            let (desktop, windows) = match desktops {
                1 => ("Desktop", "The windows on its desktop move to another one."),
                _ => (
                    "Desktops",
                    "The windows on its desktops move to other ones.",
                ),
            };
            let text =
                format!("{stays} {windows} The app remembers your choice for the next time.");
            let answers = vec![
                decide(format!("Remove with Its {desktop}"), true),
                decide(format!("Remove, Keep {desktop}"), false),
                Answer::cancel(),
            ];
            self.ask(title, text, answers, window, cx);
        } else if has_apps {
            let desktops = match desktops {
                1 if decided == Some(true) => {
                    " Its desktop goes too, and the windows on it move to another one."
                }
                2.. if decided == Some(true) => {
                    " Its desktops go too, and the windows on them move to other ones."
                }
                _ => "",
            };
            let text = format!("{stays}{desktops}");
            let answers = vec![
                Answer::new("Remove", move |me, _, _| remove(me)),
                Answer::cancel(),
            ];
            self.ask(title, text, answers, window, cx);
        } else {
            remove(self);
        }
    }

    pub fn select_collection(&mut self, id: &str, cx: &mut Context<Self>) {
        if self.collection != id {
            self.collection = id.to_owned();
            self.renaming_collection = None;
            self.renaming_app = None;
            // The desktops of several collections are quickly set for the same display.
            if !matches!(self.open, Open::Display(_)) {
                self.open = Open::Nothing;
            }
        }
        cx.notify();
    }

    fn collection_name_field(
        &mut self,
        id: &str,
        name: &str,
        window: &mut Window,
        cx: &mut Context<Self>,
    ) -> Entity<TextField> {
        self.field(
            format!("collection-name-{id}"),
            FieldTarget::CollectionName(id.to_owned()),
            name,
            "Name of the collection",
            "Name",
            TextFieldOptions {
                compact: true,
                ..TextFieldOptions::default()
            },
            window,
            cx,
        )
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
        let field = self.collection_name_field(&id, &name, window, cx);
        self.renaming_collection = Some(id);
        field.update(cx, |field, cx| {
            field.focus_and_select_all(&name, window, cx);
        });
        cx.notify();
    }

    pub fn edit_collection(&self, id: &str, field: &str, value: &str) {
        self.send(UiCommand::CollectionEdit {
            id: id.to_owned(),
            field: field.to_owned(),
            value: value.to_owned(),
        });
    }

    /// The browser and the editor that open the links of a collection.
    fn link_apps(&self, collection: &Collection, cx: &Context<Self>) -> Div {
        let p = self.palette;
        let app_chooser = |editor: bool| {
            let (field, name) = if editor {
                ("editor", "Editor")
            } else {
                ("browser", "Browser")
            };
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
                format!("{name} of {}", collection.name),
                current,
                choices.collect(),
                true,
                Help::None,
                self,
                cx,
                move |me, app| me.edit_collection(&id, field, app),
            )
            .into_any_element()
        };
        let line = |name: &'static str, editor: bool, on: bool| {
            let control = if on {
                app_chooser(editor)
            } else {
                row()
                    .gap(px(12.0))
                    .child(
                        div()
                            .text_color(p.secondary)
                            .child("Off, the default app of your computer opens them"),
                    )
                    .child(button(
                        SharedString::from(format!("links-of-{name}")),
                        "Links...",
                        Kind::Usual,
                        true,
                        Help::None,
                        self,
                        cx,
                        |me, window, cx| me.show_page(Page::Links, window, cx),
                    ))
                    .into_any_element()
            };
            setting(name, control).into_any_element()
        };
        let rows = [
            line("Browser", false, self.setup.web),
            line("Editor", true, self.setup.editor),
        ];
        section("Links open in", "", p).child(group(rows, p))
    }
}
