//! The page Collections: all collections with their apps. This is the only page where apps get their
//! places.
use super::add_list::Goal;
use super::apps::{change_place, is_in, places};
use super::bubbles::{
    self, BUTTON_GAP, BUTTON_HEIGHT, BUTTON_PADDING, BUTTON_SYMBOL, Bar, Bubble, ChosenPlaces,
    Color, Content, Element, Event, Place, Places, State, Target,
};
use super::dialog::Question;
use super::geometry::{Point, Rect};
use super::icons::{Symbol, symbol};
use super::lively::Id;
use super::menu::MenuItem;
use super::text_field::{TextField, TextFieldOptions};
use super::widgets::{column, control, lively, note};
use super::{FieldTarget, INSET, LEFT, Open, Page, Popup, Settings, embed};
use crate::platform::{BubblePlaces, OptionValue, Preferences, QuickMode, UNSORTED, UiCommand};
use gpui::{
    AnyElement, Bounds, Context, Div, Entity, Pixels, Role, Stateful, Toggled, Window, div,
    prelude::*, px, rgb,
};

/// What the bubbles contain. The apps have the order of their names already.
///
/// - `shows_hidden`: whether the bubble with the hidden apps is there
/// - `open`: an app whose options are open. It stays, even if it has just lost its last place.
fn content(data: &Preferences, shows_hidden: bool, open: Option<&str>) -> Content {
    let bubble = |place: Place, name: &str, note: &'static str, color: Color| Bubble {
        place,
        name: name.to_owned(),
        note,
        color,
        is_visible: false,
    };
    let collections = data.collections.iter().map(|entry| {
        let place = Place::Collection(entry.id.clone());
        Bubble {
            is_visible: entry.id == data.visible,
            ..bubble(place, &entry.name, "", Color::of_collection(entry.color))
        }
    });
    let mut bubbles: Vec<Bubble> = collections.collect();
    let quick = match data.options.quick_mode {
        QuickMode::Hidden => "only found by search",
        _ => "in every collection",
    };
    bubbles.push(bubble(Place::Quick, "Quick Access", quick, Color::QUICK));
    let search = "when you type";
    bubbles.push(bubble(
        Place::Search,
        "Only in search",
        search,
        Color::SEARCH,
    ));
    if shows_hidden {
        let hidden = "never in the switcher";
        bubbles.push(bubble(Place::Hidden, "Hidden", hidden, Color::HIDDEN));
    }

    let all = places(data);
    let mut apps = Vec::new();
    for app in data.apps.iter().filter(|app| app.rule.editable) {
        let own = all.iter().filter(|(place, _)| is_in(app, place));
        let mut own: Places = own.map(|(place, _)| place.clone()).collect();
        if own.contains(&Place::Hidden) && !shows_hidden {
            continue;
        }
        if own.is_empty() {
            if !app.running && open != Some(app.id.as_str()) {
                continue;
            }
            own.insert(Place::Unsorted);
        }
        apps.push(bubbles::App {
            id: app.id.clone(),
            name: app.name.clone(),
            icon: app.icon.clone(),
            places: own,
        });
    }
    if apps.iter().any(|app| app.places.contains(&Place::Unsorted)) {
        bubbles.push(bubble(
            Place::Unsorted,
            UNSORTED,
            "running now",
            Color::UNSORTED,
        ));
    }
    Content { bubbles, apps }
}

/// Where somebody has put these bubbles.
fn chosen_places(saved: &BubblePlaces, bubbles: &[Bubble]) -> ChosenPlaces {
    let middles = bubbles.iter().filter_map(|bubble| {
        let [x, y] = *saved.places.get(bubble.place.settings_key())?;
        Some((bubble.place.clone(), Point::new(x, y)))
    });
    ChosenPlaces {
        middles: middles.collect(),
        app_size: saved.app_size,
    }
}

/// How the bubbles were arranged before each change, and what somebody has taken back.
#[derive(Default)]
pub struct Arrangements {
    before: Vec<BubblePlaces>,
    after: Vec<BubblePlaces>,
}

/// What has to change if somebody drops an app there. Nothing if it stays where it is.
fn drop_command(app: &bubbles::App, target: &Places, keeps: bool) -> Option<UiCommand> {
    let current = bubbles::places(&app.places, &Places::new(), true);
    let places = bubbles::places(&app.places, target, keeps);
    if places == current {
        return None;
    }
    let is_hidden = current.contains(&Place::Hidden);
    let hides = places.contains(&Place::Hidden);
    // An app that is visible again goes back to where it was before somebody has hidden it.
    if hides || is_hidden && places.is_empty() {
        return change_place(&app.id, &Place::Hidden, hides);
    }
    let collections = places.iter().filter_map(Place::collection);
    Some(UiCommand::AppPlaces {
        app: app.id.clone(),
        collections: collections.map(str::to_owned).collect(),
        quick: places.contains(&Place::Quick),
        search_only: places.contains(&Place::Search),
    })
}

/// What goes with a collection that has some apps.
fn lost_collection(apps: usize) -> String {
    match apps {
        0 => "The collection".to_owned(),
        1 => "The collection and its list with one app".to_owned(),
        _ => format!("The collection and its list of {apps} apps"),
    }
}

fn lost_desktops(start: &str, count: usize) -> String {
    match count {
        1 => format!("{start} desktop. The windows on it move to another one."),
        _ => format!("{start} {count} desktops. The windows on them move to other ones."),
    }
}

fn name_field_key(id: &str) -> String {
    format!("collection-name-{id}")
}

impl Settings {
    /// Everything that the bubbles have to show.
    pub fn bubbles_state(&self) -> State {
        let open = match &self.open {
            Open::App(id) => Some(id.clone()),
            _ => None,
        };
        let renamed = self.renaming_collection.as_ref();
        let content = content(&self.data, self.shows_hidden, open.as_deref());
        State {
            places: chosen_places(&self.data.bubble_places, &content.bubbles),
            content,
            hidden: self.hidden_apps().map(str::to_owned).collect(),
            chosen: self.place.clone(),
            open,
            renamed: renamed.and_then(|id| {
                let field = self.fields.get(&name_field_key(id))?;
                Some((id.clone(), field.clone()))
            }),
        }
    }

    fn hidden_apps(&self) -> impl Iterator<Item = &str> {
        let apps = self.data.apps.iter();
        let hidden = apps.filter(|app| app.rule.editable && is_in(app, &Place::Hidden));
        hidden.map(|app| app.id.as_str())
    }

    /// The places of the two buttons below the bubbles.
    pub fn bubbles_bar(&self, window: &Window) -> Bar {
        bubbles::bar(self.hidden_apps().count(), window)
    }

    pub fn collections_page(&self, window: &Window, cx: &Context<Self>) -> AnyElement {
        let p = self.palette;
        if !self.data.ready && self.data.collections.is_empty() {
            let text = "Waiting for KWin and the list of apps.";
            return column()
                .p(px(INSET))
                .pl(px(LEFT))
                .child(note(text, p))
                .into_any_element();
        }
        let bar = self.bubbles_bar(window);
        let target = self.bubbles.read(cx).target();
        let new = self.bar_button(
            "collection-new",
            "New Collection".to_owned(),
            "Adds a collection. You can also drop an app here.",
            Symbol::Plus,
            bar.new,
            target == Some(Target::NewCollection),
            cx,
            |me, window, cx| me.add_collection(None, window, cx),
        );
        let eye = if self.shows_hidden {
            Symbol::Eye
        } else {
            Symbol::CrossedEye
        };
        let hides = Target::Bubbles(Places::from([Place::Hidden]));
        let show = self
            .bar_button(
                "hidden-apps",
                bubbles::hidden_label(self.hidden_apps().count()),
                "Shows the hidden apps. Drop an app here to hide it.",
                eye,
                bar.hidden,
                self.shows_hidden || target == Some(hides),
                cx,
                |me, _, cx| {
                    me.shows_hidden = !me.shows_hidden;
                    me.choose_bubble(me.place.clone(), cx);
                },
            )
            .role(Role::Switch)
            .aria_toggled(Toggled::from(self.shows_hidden));
        div()
            .id("page")
            .role(Role::TabPanel)
            .aria_label(Page::Collections.name())
            .relative()
            .w_full()
            .flex_1()
            .min_h_0()
            .child(embed(self.bubbles.clone(), window, |style| {
                style.size_full()
            }))
            .child(new)
            .child(show)
            .into_any_element()
    }

    /// A button below the bubbles. It lights up while it would take an app.
    #[allow(clippy::too_many_arguments)]
    fn bar_button(
        &self,
        id: &'static str,
        name: String,
        help: &'static str,
        drawing: Symbol,
        place: Rect,
        is_lit: bool,
        cx: &Context<Self>,
        act: impl Fn(&mut Self, &mut Window, &mut Context<Self>) + 'static,
    ) -> Stateful<Div> {
        let p = self.palette;
        let enabled = self.data.ready;
        let button = control(
            id,
            name.clone(),
            enabled,
            help,
            p,
            cx,
            move |me, _, window, cx| act(me, window, cx),
        );
        // The bubbles behind it do not react to the pointer here.
        button
            .occlude()
            .absolute()
            .left(px(place.x as f32))
            .top(px(place.y as f32))
            .w(px(place.width as f32))
            .h(px(BUTTON_HEIGHT))
            .px(px(BUTTON_PADDING))
            .gap(px(BUTTON_GAP))
            .rounded(px(6.0))
            .whitespace_nowrap()
            .map(|button| {
                let (button, color) = if is_lit {
                    let white = rgb(0xffffff);
                    let button = button.bg(p.accent).text_color(white);
                    (button, white.alpha(0.14))
                } else {
                    (button.bg(p.button), p.accent.alpha(0.2))
                };
                if enabled {
                    lively(button, Id::new(id), 6.0, color, p)
                } else {
                    button
                }
            })
            .child(symbol(drawing, BUTTON_SYMBOL))
            .child(name)
    }

    /// Does what somebody wants who uses the bubbles.
    pub fn bubbles_event(&mut self, event: &Event, window: &mut Window, cx: &mut Context<Self>) {
        match event {
            Event::Choose(place) => self.choose_bubble(place.clone(), cx),
            Event::Options(app) => {
                if self.closed != Some(Popup::App(app.clone())) {
                    self.toggle_open(Open::App(app.clone()), window, cx);
                }
            }
            Event::Add(place) => {
                let button = Element::Add(place.clone());
                let target = self.bubbles.read(cx).place_of(&button, window);
                if let Some(target) = target {
                    self.open_add_list(Goal::Place(place.clone()), target, window, cx);
                }
            }
            Event::Menu(element, target) => {
                self.open_bubble_menu(element.as_ref(), *target, window, cx);
            }
            Event::Rename(id) => self.start_collection_rename(id.clone(), window, cx),
            Event::Drop { app, target, keeps } => {
                self.drop_app(app, target, *keeps, window, cx);
            }
            Event::Arrange(places) => self.keep_places(places),
        }
        cx.notify();
    }

    /// Shows a bubble in the small switcher. If there is no such bubble, this is the collection on the
    /// screen.
    pub fn choose_bubble(&mut self, place: Option<Place>, cx: &mut Context<Self>) {
        if !self.received {
            // Nobody knows the bubbles yet.
            self.place = place;
            return;
        }
        let bubbles = self.bubbles_state().content.bubbles;
        let exists = |place: &Place| bubbles.iter().any(|bubble| bubble.place == *place);
        let on_screen = || {
            let shown = [&self.data.visible, &self.data.active];
            let mut shown = shown.map(|id| Place::Collection(id.clone())).into_iter();
            let first = || bubbles.first().map(|bubble| bubble.place.clone());
            shown.find(exists).or_else(first)
        };
        self.place = place.filter(exists).or_else(on_screen);
        self.show_place(cx);
        cx.notify();
    }

    /// The other pages are not about a bubble. Above them, the switcher looks as it would open now.
    pub fn show_place(&self, cx: &mut Context<Self>) {
        let place = self.place.clone();
        let place = place.filter(|_| self.page.get() == Page::Collections);
        self.preview
            .update(cx, |preview, cx| preview.set_place(place, cx));
    }

    /// Goes to the bubble with the apps that have no place, for somebody who wants to sort them.
    pub fn show_unsorted_apps(&mut self, window: &mut Window, cx: &mut Context<Self>) {
        self.show_page(Page::Collections, window, cx);
        self.open = Open::Nothing;
        self.menu = None;
        self.add_list = None;
        self.choose_bubble(Some(Place::Unsorted), cx);
        self.bubbles
            .update(cx, |bubbles, _| bubbles.go_to(Place::Unsorted));
        cx.notify();
    }

    /// Keeps up with collections that come and go.
    pub fn follow_collections(
        &mut self,
        old: &Preferences,
        window: &mut Window,
        cx: &mut Context<Self>,
    ) {
        self.choose_bubble(self.place.clone(), cx);
        let is_known = |id: &str| old.collections.iter().any(|entry| entry.id == id);
        let mut collections = self.data.collections.iter();
        let new = collections.find(|new| !is_known(&new.id));
        if let Some(new) = new.filter(|_| self.adding_collection) {
            let id = new.id.clone();
            self.adding_collection = false;
            self.choose_bubble(Some(Place::Collection(id.clone())), cx);
            self.start_collection_rename(id, window, cx);
        }
        let collections = &self.data.collections;
        let exists = |id: &str| collections.iter().any(|entry| entry.id == id);
        if !exists(&self.desktops_of) {
            let first = collections.first().map(|entry| &entry.id);
            let shown = [&self.data.visible, &self.data.active].into_iter();
            let mut shown = shown.filter(|id| exists(id)).chain(first);
            self.desktops_of = shown.next().cloned().unwrap_or_default();
        }
    }

    fn drop_app(
        &mut self,
        id: &str,
        target: &Target,
        keeps: bool,
        window: &mut Window,
        cx: &mut Context<Self>,
    ) {
        let content = self.bubbles_state().content;
        let Some(app) = content.app(id) else { return };
        let Target::Bubbles(target) = target else {
            return self.add_collection(Some((id.to_owned(), keeps)), window, cx);
        };
        let Some(command) = drop_command(app, target, keeps) else {
            return;
        };
        self.message = None;
        self.send(command);
        let is_shown = self
            .place
            .as_ref()
            .is_some_and(|place| target.contains(place));
        let mut bubbles = content.bubbles.iter().map(|bubble| &bubble.place);
        let first = bubbles.find(|place| target.contains(place));
        if let Some(first) = first.filter(|_| !is_shown) {
            self.choose_bubble(Some(first.clone()), cx);
        }
    }

    // Arranging

    /// Somebody has moved a bubble. From now on, all of them stay where they are. One that is not there at
    /// the moment gets a new place later, because another one can be at its old one.
    fn keep_places(&mut self, chosen: &ChosenPlaces) {
        let middles = chosen.middles.iter();
        let places = middles.map(|(place, Point { x, y })| (place.settings_key().into(), [*x, *y]));
        self.change_places(BubblePlaces {
            places: places.collect(),
            app_size: chosen.app_size,
        });
    }

    fn change_places(&mut self, next: BubblePlaces) {
        if next != self.data.bubble_places {
            let last = self.replace_places(next);
            self.arrangements.before.push(last);
            self.arrangements.after.clear();
        }
    }

    fn replace_places(&mut self, next: BubblePlaces) -> BubblePlaces {
        self.send(UiCommand::ArrangeBubbles(next.clone()));
        std::mem::replace(&mut self.data.bubble_places, next)
    }

    /// Takes back how somebody has moved the bubbles, or does it `again`.
    pub fn undo_places(&mut self, again: bool, cx: &mut Context<Self>) {
        let Arrangements { before, after } = &mut self.arrangements;
        let Some(next) = if again { after } else { before }.pop() else {
            return;
        };
        let last = self.replace_places(next);
        let Arrangements { before, after } = &mut self.arrangements;
        if again { before } else { after }.push(last);
        cx.notify();
    }

    /// Only for somebody who has moved the bubbles.
    fn arranging(&self) -> Option<MenuItem> {
        let is_arranged = !self.data.bubble_places.places.is_empty();
        is_arranged.then(|| {
            MenuItem::new("Arrange Automatically", |me, _, cx| {
                me.change_places(BubblePlaces::default());
                cx.notify();
            })
        })
    }

    // Menus

    fn open_bubble_menu(
        &mut self,
        element: Option<&Element>,
        target: Bounds<Pixels>,
        window: &mut Window,
        cx: &mut Context<Self>,
    ) {
        let collection = match element {
            Some(Element::App(id)) => return self.open_app_menu(id, target, window, cx),
            Some(
                Element::Add(place)
                | Element::Title(place)
                | Element::Menu(place)
                | Element::Bubble(place),
            ) => place.collection(),
            None => None,
        };
        if let Some(id) = collection {
            self.open_collection_menu(id, target, window, cx);
        } else if let Some(arranging) = self.arranging() {
            let items = vec![arranging];
            self.open_menu("bubbles-menu", "Bubbles", target, items, window, cx);
        }
    }

    fn open_app_menu(
        &mut self,
        id: &str,
        target: Bounds<Pixels>,
        window: &mut Window,
        cx: &mut Context<Self>,
    ) {
        let Some(app) = self.data.apps.iter().find(|app| app.id == id) else {
            return;
        };
        let opened = id.to_owned();
        let options = MenuItem::new("Options...", move |me, window, cx| {
            me.toggle_open(Open::App(opened.clone()), window, cx);
        });
        let all = places(&self.data).into_iter().enumerate();
        let all = all.map(|(index, (place, name))| {
            let on = is_in(app, &place);
            let command = change_place(id, &place, !on);
            let item = MenuItem::new(name, move |me, _, _| {
                if let Some(command) = command.clone() {
                    me.send(command);
                }
            });
            let item = item.checked(on);
            if index == 0 { item.separated() } else { item }
        });
        let items = std::iter::once(options).chain(all).collect();
        let (menu, title) = (format!("app-menu-{id}"), format!("More for {}", app.name));
        self.open_menu(menu, title, target, items, window, cx);
    }

    /// Everything that people rarely do with a collection.
    fn open_collection_menu(
        &mut self,
        id: &str,
        target: Bounds<Pixels>,
        window: &mut Window,
        cx: &mut Context<Self>,
    ) {
        let collections = &self.data.collections;
        let Some(index) = collections.iter().position(|entry| entry.id == id) else {
            return;
        };
        let count = collections.len();
        let title = format!("More for {}", collections[index].name);
        let step = |name: &'static str, offset: i32, enabled: bool| {
            let id = id.to_owned();
            MenuItem::new(name, move |me, _, _| me.move_collection(&id, offset)).enabled(enabled)
        };
        let [renamed, applied, shown, removed] = [(); 4].map(|()| id.to_owned());
        let mut items = vec![
            MenuItem::new("Rename", move |me, window, cx| {
                me.start_collection_rename(renamed.clone(), window, cx);
            }),
            MenuItem::new("Switch to This Collection", move |me, _, _| {
                me.send(UiCommand::CollectionApply {
                    id: applied.clone(),
                });
            })
            .enabled(self.data.ready),
            MenuItem::new("Show Its Desktops", move |me, window, cx| {
                me.desktops_of.clone_from(&shown);
                me.show_page(Page::Desktops, window, cx);
            }),
            step("Move Up", -1, index > 0).separated(),
            step("Move Down", 1, index + 1 < count),
        ];
        items.extend(self.arranging());
        let remove = MenuItem::new("Remove...", move |me, window, cx| {
            me.ask_to_remove(&removed, window, cx);
        });
        items.push(remove.enabled(count > 1).separated().warning());
        let menu = format!("collection-menu-{id}");
        self.open_menu(menu, title, target, items, window, cx);
    }

    /// `offset` counts the rows of the switcher, up below zero.
    fn move_collection(&mut self, id: &str, offset: i32) {
        self.message = None;
        self.send(UiCommand::CollectionReorder {
            id: id.to_owned(),
            offset,
        });
    }

    /// The first new desktop needs the consent of the user, who may have a plan for the desktops.
    ///
    /// - `first`: an app for it, and whether that stays in its other places too
    fn add_collection(
        &mut self,
        first: Option<(String, bool)>,
        window: &mut Window,
        cx: &mut Context<Self>,
    ) {
        let (app, keeps) = first.map_or((None, false), |(app, keeps)| (Some(app), keeps));
        let add = move |me: &mut Self| {
            me.adding_collection = true;
            me.send(UiCommand::CollectionAdd {
                app: app.clone(),
                keeps,
            });
        };
        let decided = self.data.options.auto_manage_desktops.is_some();
        if decided || self.data.free_desktop {
            add(self);
            return;
        }
        let decide = |on: bool| {
            let add = add.clone();
            move |me: &mut Self, _: &mut Window, _: &mut Context<Self>| {
                me.set_option("autoManageDesktops", OptionValue::Bool(on));
                add(me);
            }
        };
        let question = Question::new("Add a desktop for this collection?")
            .text(
                "Every collection can have a desktop of its own. The app then adds one for each \
                 new collection and removes it together with the collection. You can change this \
                 under Desktops.",
            )
            .answer("Add Desktop", decide(true))
            .answer("I Manage Desktops Myself", decide(false));
        self.ask(question, window, cx);
    }

    /// Asks first, because nobody can bring back which apps were in the collection. An empty one goes
    /// at once.
    fn ask_to_remove(&mut self, id: &str, window: &mut Window, cx: &mut Context<Self>) {
        let Some(entry) = self.data.collections.iter().find(|entry| entry.id == id) else {
            return;
        };
        let (id, title) = (entry.id.clone(), format!("Remove {}?", entry.name));
        let decided = self.data.options.auto_manage_desktops;
        let desktops = entry.own_desktops;
        let place = Place::Collection(id.clone());
        let apps = self.data.apps.iter().filter(|app| is_in(app, &place));
        let apps = apps.count();
        let remove = move |me: &mut Self| {
            me.message = None;
            me.send(UiCommand::CollectionRemove { id: id.clone() });
        };
        let question = Question::new(title)
            .loses([lost_collection(apps)])
            .keeps(["The apps themselves, also in your other collections"]);
        let question = if decided.is_none() && desktops > 0 {
            let decide = |on: bool| {
                let remove = remove.clone();
                move |me: &mut Self, _: &mut Window, _: &mut Context<Self>| {
                    me.set_option("autoManageDesktops", OptionValue::Bool(on));
                    remove(me);
                }
            };
            let desktop = if desktops == 1 { "Desktop" } else { "Desktops" };
            question
                .loses([lost_desktops("If you want, its", desktops)])
                .text(
                    "The app remembers your choice for the next time. You can change it under \
                     Desktops.",
                )
                .answer(format!("Remove with Its {desktop}"), decide(true))
                .answer(format!("Remove, Keep {desktop}"), decide(false))
        } else {
            let lost = if decided == Some(true) { desktops } else { 0 };
            if apps == 0 && lost == 0 {
                return remove(self);
            }
            question
                .loses((lost > 0).then(|| lost_desktops("Its", lost)))
                .answer("Remove Collection", move |me, _, _| remove(me))
        };
        self.ask(question.or_cancel(), window, cx);
    }

    fn collection_name_field(
        &mut self,
        id: &str,
        name: &str,
        window: &mut Window,
        cx: &mut Context<Self>,
    ) -> Entity<TextField> {
        self.field(
            name_field_key(id),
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
        let mut collections = self.data.collections.iter();
        let Some(entry) = collections.find(|entry| entry.id == id) else {
            return;
        };
        let name = entry.name.clone();
        let field = self.collection_name_field(&id, &name, window, cx);
        self.bubbles.update(cx, |bubbles, _| {
            bubbles.go_to(Place::Collection(id.clone()));
        });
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
}

#[cfg(test)]
mod tests {
    use super::super::apps::tests::data;
    use super::*;
    use crate::platform::AppFieldValue;

    fn work() -> Place {
        Place::Collection("work".to_owned())
    }

    #[test]
    fn every_place_has_a_bubble() {
        let data = data();
        let names = |content: &Content| -> Vec<String> {
            let bubbles = content.bubbles.iter();
            bubbles.map(|bubble| bubble.name.clone()).collect()
        };
        let places = |content: &Content, id: &str| content.app(id).map(|app| app.places.clone());
        let shown = content(&data, false, None);
        assert_eq!(
            names(&shown),
            ["Work", "Quick Access", "Only in search", "Not sorted yet"]
        );
        let browser = Places::from([work(), Place::Quick]);
        assert_eq!(places(&shown, "browser"), Some(browser));
        // The chat runs, but its only collection does not exist anymore.
        let unsorted = Places::from([Place::Unsorted]);
        assert_eq!(places(&shown, "chat"), Some(unsorted));
        // The mail app is only visible together with the bubble of the hidden apps.
        assert_eq!(places(&shown, "mail"), None);
        let shown = content(&data, true, None);
        assert_eq!(names(&shown)[3], "Hidden");
        let hidden = Places::from([Place::Hidden]);
        assert_eq!(places(&shown, "mail"), Some(hidden));
    }

    #[test]
    fn only_visible_bubbles_have_a_place() {
        let mut data = data();
        let ids = [
            "work",
            BubblePlaces::QUICK,
            BubblePlaces::HIDDEN,
            BubblePlaces::UNSORTED,
            "gone",
        ];
        data.bubble_places = BubblePlaces {
            places: ids.map(|id| (id.to_owned(), [0.25, 0.5])).into(),
            app_size: 0.2,
        };
        let shown = |shows_hidden: bool| {
            let bubbles = content(&data, shows_hidden, None).bubbles;
            let chosen = chosen_places(&data.bubble_places, &bubbles);
            assert_eq!(chosen.app_size, 0.2);
            chosen.middles.into_keys().collect::<Places>()
        };
        let mut places = Places::from([work(), Place::Quick, Place::Unsorted]);
        assert_eq!(shown(false), places);
        places.insert(Place::Hidden);
        assert_eq!(shown(true), places);
    }

    #[test]
    fn questions_name_what_goes() {
        let apps = [0, 1, 6].map(lost_collection);
        let expected = [
            "The collection",
            "The collection and its list with one app",
            "The collection and its list of 6 apps",
        ];
        assert_eq!(apps, expected);
        let one = "Its desktop. The windows on it move to another one.";
        assert_eq!(lost_desktops("Its", 1), one);
        let two = "If you want, its 2 desktops. The windows on them move to other ones.";
        assert_eq!(lost_desktops("If you want, its", 2), two);
    }

    #[test]
    fn an_app_without_a_place_stays_while_its_options_are_open() {
        let mut data = data();
        data.apps[1].running = false;
        assert!(content(&data, false, None).app("chat").is_none());
        assert!(content(&data, false, Some("chat")).app("chat").is_some());
    }

    #[test]
    fn a_drop_changes_only_what_is_different() {
        let content = content(&data(), true, None);
        let app = |id: &str| content.app(id).unwrap();
        let places = |command: Option<UiCommand>| match command {
            Some(UiCommand::AppPlaces {
                collections,
                quick,
                search_only,
                ..
            }) => (collections, quick, search_only),
            _ => panic!("the app should get new places"),
        };
        let nowhere = Places::new();
        let [in_work, quick] = [work(), Place::Quick].map(|place| Places::from([place]));
        assert!(drop_command(app("browser"), &in_work, true).is_none());
        assert_eq!(
            places(drop_command(app("browser"), &in_work, false)),
            (vec!["work".to_owned()], false, false)
        );
        assert_eq!(
            places(drop_command(app("browser"), &nowhere, false)),
            (Vec::new(), false, false)
        );
        assert_eq!(
            places(drop_command(app("mail"), &quick, false)),
            (Vec::new(), true, false)
        );
        // It is nowhere already.
        assert!(drop_command(app("chat"), &nowhere, false).is_none());
        // A hidden app comes back to its old places, and another one keeps them for later.
        let hides = |command: Option<UiCommand>| match command {
            Some(UiCommand::AppEdit {
                field,
                value: AppFieldValue::Bool(on),
                ..
            }) if field == "blocked" => on,
            _ => panic!("the app should be hidden or visible again"),
        };
        assert!(!hides(drop_command(app("mail"), &nowhere, false)));
        let hidden = Places::from([Place::Hidden]);
        assert!(hides(drop_command(app("browser"), &hidden, true)));
    }
}
