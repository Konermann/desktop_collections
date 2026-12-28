//! The switcher, drawn small by its own code. It stands above the pages Collections and Switcher, and
//! shows the chosen bubble or what an option does while the pointer or the keyboard focus is there.
//!
//! The picture is a view of its own, because it is most of the work on these pages. It is only drawn
//! again if it really changes.
use super::bubbles::Place;
use super::lively::{Id, Mark, mark};
use super::questions::Question;
use super::widgets::{column, note};
use super::{HEADER, INSET, LEFT, embed};
use crate::motion::Kind;
use crate::overlay::{Geometry, Picture, text_width};
use crate::platform::{
    CollectionPreview, Options, OverlayUpdate, Preferences, Preview as Content, QuickMode, Row,
    Search,
};
use crate::style::Palette;
use gpui::{
    AnyElement, App, Context, Entity, Render, Role, SharedString, Task, Window, div, prelude::*, px,
};
use std::cell::RefCell;
use std::time::{Duration, Instant};

/// How long the pointer has to rest on an option or away from all of them. Options that it only passes
/// change nothing.
const REST: Duration = Duration::from_millis(80);
/// A pointer that moves less than this in that time rests, in points.
const STILL: f64 = 10.0;
/// Space between the edge of the box and the picture.
const PADDING: f32 = 10.0;
/// Space above and below the box, and the line that says what it shows.
pub const ABOVE: f32 = 12.0;
pub const BELOW: f32 = 8.0;
pub const LINE: f32 = 15.0;

/// What the small switcher shows differently from the settings.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Variant {
    Quick(QuickMode),
    Answer(Question, bool),
}

impl Variant {
    pub fn help(self) -> &'static str {
        match self {
            Self::Quick(mode) => mode.help(),
            Self::Answer(question, on) => question.help(on),
        }
    }
}

/// Which option the user looks at.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
struct Shown {
    variant: Option<Variant>,
    /// Whether it is there because of the keyboard focus.
    by_focus: bool,
}

/// What the picture shows.
#[derive(Clone, Default, PartialEq)]
struct Look {
    options: Options,
    /// The bubble whose apps it shows. Without one, it is as the switcher would open now.
    place: Option<Place>,
    /// Whether somebody types something that finds apps of other collections, or leaves them out.
    search: Option<bool>,
}

impl Look {
    /// The current options with another answer to one of the questions.
    fn new(options: &Options, place: Option<&Place>, variant: Option<Variant>) -> Self {
        let mut look = Self {
            options: options.clone(),
            place: place.cloned(),
            search: None,
        };
        match variant {
            None => return look,
            Some(Variant::Quick(mode)) => look.options.quick_mode = mode,
            Some(Variant::Answer(Question::SearchesAllCollections, on)) => look.search = Some(on),
            // Nothing of this is visible in the switcher itself.
            Some(Variant::Answer(
                Question::StaysOnDesktop | Question::OpensMissingWindow | Question::ShowsEachWindow,
                _,
            )) => {}
            Some(Variant::Answer(question, on)) => question.set(on, &mut look.options),
        }
        // The question is about the collection, not about the apps of one of the other bubbles.
        look.place = look
            .place
            .filter(|place| matches!(place, Place::Collection(_)));
        look
    }
}

/// How large icons are in the switcher, in points.
#[derive(Clone, Debug, PartialEq)]
pub struct IconSizes {
    /// What else decides about the size, for example "Work with 7 apps on this display".
    pub place: Option<String>,
    pub rare: f32,
    pub usual: f32,
    pub often: f32,
}

pub struct Preview {
    options: Options,
    place: Option<Place>,
    shown: Shown,
    /// The option under the pointer.
    pointed: Option<Variant>,
    /// Shows that option after a moment.
    rest: Option<Task<()>>,
    /// What the line below says about the thing under the pointer, and otherwise about the page.
    explanation: Option<SharedString>,
    about: &'static str,
    picture: Entity<SmallSwitcher>,
    palette: Palette,
    /// The sizes for the current options, once somebody asked for them.
    sizes: RefCell<Option<IconSizes>>,
}

impl Preview {
    pub fn new(palette: Palette, theme: String, cx: &mut Context<Self>) -> Self {
        Self {
            options: Options::default(),
            place: None,
            shown: Shown::default(),
            pointed: None,
            rest: None,
            explanation: None,
            about: "",
            picture: cx.new(|_| SmallSwitcher {
                content: Content::default(),
                active: String::new(),
                display: (0.0, 0.0),
                look: Look::default(),
                now: Scene::default(),
                before: None,
                last_change: None,
                changes: 0,
                palette,
                theme,
                room: (0.0, 0.0),
            }),
            palette,
            sizes: RefCell::default(),
        }
    }

    pub fn set_appearance(&mut self, palette: Palette, theme: String, cx: &mut Context<Self>) {
        self.palette = palette;
        self.picture.update(cx, |picture, cx| {
            picture.palette = palette;
            picture.theme = theme;
            cx.notify();
        });
        cx.notify();
    }

    fn look(&self) -> Look {
        Look::new(&self.options, self.place.as_ref(), self.shown.variant)
    }

    /// Takes over what the switcher would show now. Nobody else needs the rows.
    pub fn set_data(&mut self, data: &mut Preferences, cx: &mut Context<Self>) {
        self.sizes.take();
        self.options = data.options.clone();
        let look = self.look();
        self.picture.update(cx, |picture, cx| {
            picture.content = std::mem::take(&mut data.preview);
            picture.active.clone_from(&data.active);
            picture.display = data.switcher_size;
            picture.look = look;
            picture.changed(cx);
        });
        cx.notify();
    }

    /// For a slider that moves, before the controller knows about it.
    pub fn set_options(&mut self, options: &Options, cx: &mut Context<Self>) {
        self.sizes.take();
        self.options = options.clone();
        self.draw(cx);
    }

    /// Shows the apps of a bubble.
    pub fn set_place(&mut self, place: Option<Place>, cx: &mut Context<Self>) {
        if self.place != place {
            self.sizes.take();
            self.place = place;
            self.draw(cx);
        }
    }

    /// Another page opens, so nobody points at anything of the last one.
    pub fn restart(&mut self, about: &'static str, cx: &mut Context<Self>) {
        self.about = about;
        self.pointed = None;
        self.explanation = None;
        self.used(cx);
        cx.notify();
    }

    pub fn explain(&mut self, text: Option<SharedString>, cx: &mut Context<Self>) {
        if self.explanation != text {
            self.explanation = text;
            cx.notify();
        }
    }

    fn show(&mut self, shown: Shown, cx: &mut Context<Self>) {
        if self.shown != shown {
            self.shown = shown;
            cx.notify();
        }
        self.draw(cx);
    }

    fn draw(&self, cx: &mut Context<Self>) {
        let look = self.look();
        self.picture.update(cx, |picture, cx| {
            if picture.look != look {
                picture.look = look;
                picture.changed(cx);
            }
        });
    }

    /// Called when the pointer comes to an option or leaves it.
    pub fn point(&mut self, variant: Variant, over: bool, window: &Window, cx: &mut Context<Self>) {
        if over {
            self.pointed = Some(variant);
        } else if self.pointed == Some(variant) {
            self.pointed = None;
        } else {
            return;
        }
        let mut place = window.mouse_position();
        let mut wait = self.picture.read(cx).fades_for().max(REST);
        self.rest = Some(cx.spawn_in(window, async move |this, cx| {
            loop {
                cx.background_executor().timer(wait).await;
                let rests = this.update_in(cx, |me, window, cx| {
                    let last = std::mem::replace(&mut place, window.mouse_position());
                    let rests = (place - last).magnitude() < STILL;
                    if rests {
                        let shown = Shown {
                            variant: me.pointed,
                            by_focus: false,
                        };
                        me.show(shown, cx);
                    }
                    rests
                });
                if rests.unwrap_or(true) {
                    break;
                }
                wait = REST;
            }
        }));
    }

    pub fn focus(&mut self, variant: Variant, cx: &mut Context<Self>) {
        self.rest = None;
        let shown = Shown {
            variant: Some(variant),
            by_focus: true,
        };
        self.show(shown, cx);
    }

    pub fn leave_focus(&mut self, cx: &mut Context<Self>) {
        if self.shown.by_focus {
            self.show(Shown::default(), cx);
        }
    }

    /// Shows the result of a click, even if the pointer is still there.
    pub fn used(&mut self, cx: &mut Context<Self>) {
        self.rest = None;
        self.show(Shown::default(), cx);
    }

    pub fn icon_sizes(&self, window: &Window, cx: &App) -> IconSizes {
        let mut sizes = self.sizes.borrow_mut();
        let measure = || {
            let look = Look::new(&self.options, self.place.as_ref(), None);
            self.picture.read(cx).icon_sizes(&look, window)
        };
        sizes.get_or_insert_with(measure).clone()
    }
}

/// The height of the box with the picture.
fn box_height(window: &Window) -> f32 {
    let page = f32::from(window.viewport_size().height) - HEADER;
    (page * 0.36).min(250.0).round()
}

/// How much of the page it takes, together with the line below.
pub fn height(window: &Window) -> f32 {
    ABOVE + box_height(window) + BELOW + LINE + BELOW
}

impl Render for Preview {
    fn render(&mut self, window: &mut Window, cx: &mut Context<Self>) -> impl IntoElement {
        let p = self.palette;
        let height = box_height(window);
        let width = super::page_width(window);
        let room = (width - 2.0 * PADDING, height - 2.0 * PADDING);
        // Another size draws the picture again by itself.
        self.picture.update(cx, |picture, _| picture.room = room);
        let help = match (self.shown.variant, &self.explanation) {
            (Some(variant), _) => variant.help().into(),
            (None, Some(explanation)) => explanation.clone(),
            (None, None) => self.about.into(),
        };
        let inside = room.0.max(0.0);
        column()
            .size_full()
            .gap(px(BELOW))
            .pl(px(LEFT))
            .pr(px(INSET))
            .pt(px(ABOVE))
            .pb(px(BELOW))
            .child(
                div()
                    .id("preview")
                    .role(Role::Image)
                    .aria_label("Live preview of the switcher")
                    .w_full()
                    .h(px(height))
                    .flex_shrink_0()
                    .p(px(PADDING - 1.0))
                    .rounded(px(12.0))
                    .border_1()
                    .border_color(p.line)
                    .bg(p.wall)
                    .child(embed(self.picture.clone(), window, move |style| {
                        style.w(px(inside)).h(px(room.1))
                    })),
            )
            .child(
                note(help.clone(), p)
                    .id("preview-help")
                    .role(Role::Status)
                    .aria_label(help)
                    .w_full()
                    .h(px(LINE))
                    .truncate()
                    .text_center(),
            )
    }
}

/// The picture inside the box.
struct SmallSwitcher {
    content: Content,
    active: String,
    /// The display that the switcher would open on.
    display: (f32, f32),
    look: Look,
    /// What follows from that.
    now: Scene,
    /// What it showed before, as long as that fades out.
    before: Option<(Scene, Task<()>)>,
    last_change: Option<Instant>,
    changes: usize,
    palette: Palette,
    theme: String,
    /// The space for the picture.
    room: (f32, f32),
}

/// A switcher that can be drawn.
#[derive(Clone, Default, PartialEq)]
struct Scene {
    state: State,
    options: Options,
    display: (f32, f32),
}

/// Everything that decides what the switcher shows.
#[derive(Clone, Default, PartialEq)]
struct State {
    rows: Vec<Row>,
    selected: String,
    query: String,
}

/// The rows as they look with these options, and something typed if the look needs that.
fn state(content: &Content, active: &str, look: &Look) -> State {
    let collections = &content.collections;
    let position = |id: &str| collections.iter().position(|other| other.plain.id == id);
    let chosen = match &look.place {
        Some(Place::Collection(id)) => position(id),
        _ => None,
    };
    let base = chosen.or_else(|| position(active)).unwrap_or(0);
    let Some(own) = collections.get(base) else {
        return State::default();
    };
    let mode = look.options.quick_mode;
    let row = |collection: &CollectionPreview| match mode {
        QuickMode::Merged => collection.merged.clone(),
        QuickMode::Hidden | QuickMode::Separate => collection.plain.clone(),
    };
    let shows_quick = mode == QuickMode::Separate && !own.quick.items.is_empty();
    let quick = shows_quick.then(|| own.quick.clone());
    let typed: Option<&Search> = match (look.search, &look.place) {
        (Some(true), _) => Some(&own.everywhere),
        (Some(false), _) => Some(&own.here),
        (None, Some(Place::Search)) => Some(&own.search_only),
        (None, Some(Place::Quick)) if mode == QuickMode::Hidden => Some(&own.quick_access),
        _ => None,
    };
    if let Some(quick) = &quick
        && look.search.is_none()
        && look.place == Some(Place::Quick)
    {
        return State {
            selected: quick.id.clone(),
            rows: vec![quick.clone(), row(own)],
            ..State::default()
        };
    }
    let shows_unsorted = look.place == Some(Place::Unsorted) && !own.unsorted.items.is_empty();
    let (selected, around) = if shows_unsorted && look.search.is_none() {
        (&own.unsorted.id, &content.around_unsorted)
    } else {
        (&own.plain.id, &own.around)
    };
    let around = around.iter().filter_map(|id| {
        if *id == own.unsorted.id {
            return Some(own.unsorted.clone());
        }
        Some(row(&collections[position(id)?]))
    });
    let mut rows: Vec<Row> = quick.into_iter().chain(around).collect();
    let mut query = String::new();
    let typed = typed.filter(|search| !search.query.is_empty());
    if let Some(search) = typed
        && let Some(row) = rows.iter_mut().find(|row| row.id == *selected)
    {
        query.clone_from(&search.query);
        row.items.clone_from(&search.found);
    }
    State {
        selected: selected.clone(),
        rows,
        query,
    }
}

impl SmallSwitcher {
    fn scene(&self, look: &Look) -> Scene {
        Scene {
            state: state(&self.content, &self.active, look),
            options: look.options.clone(),
            display: self.display,
        }
    }

    /// Fades to what it shows now. If changes follow each other quickly, for example while somebody moves
    /// a slider, it follows at once.
    fn changed(&mut self, cx: &mut Context<Self>) {
        let now = self.scene(&self.look);
        if now == self.now {
            return;
        }
        let before = std::mem::replace(&mut self.now, now);
        let fades = self.fades_for().is_zero() && !before.state.rows.is_empty();
        self.last_change = Some(Instant::now());
        self.changes += 1;
        self.before = fades.then(|| {
            // Until then, nobody can see it any more.
            let time = Duration::from_secs_f64(Kind::Highlight.time() * 1.5);
            let gone = cx.spawn(async move |this, cx| {
                cx.background_executor().timer(time).await;
                let _ = this.update(cx, |me, cx| {
                    me.before = None;
                    cx.notify();
                });
            });
            (before, gone)
        });
        cx.notify();
    }

    /// How long the last change still takes.
    fn fades_for(&self) -> Duration {
        let time = Duration::from_secs_f64(Kind::Highlight.time());
        self.last_change
            .map_or(Duration::ZERO, |last| time.saturating_sub(last.elapsed()))
    }

    /// Calls `draw` with everything that the switcher needs to draw itself. Without `room`, it is as large
    /// as on the display.
    fn with_picture<T>(
        &self,
        scene: &Scene,
        room: Option<(f32, f32)>,
        window: &Window,
        draw: impl FnOnce(Picture, Geometry) -> T,
    ) -> T {
        let state = OverlayUpdate {
            selected_row: scene.state.selected.clone(),
            query: scene.state.query.clone(),
            width: scene.display.0.max(640.0),
            height: scene.display.1.max(480.0),
            ..OverlayUpdate::default()
        };
        let picture = Picture {
            rows: &scene.state.rows,
            state: &state,
            options: &scene.options,
            palette: self.palette,
            theme: &self.theme,
            blurred: false,
            room,
        };
        let measure = |text: &str, size, weight| text_width(window, text, size, weight);
        let geometry = picture.geometry(measure);
        draw(picture, geometry)
    }

    fn icon_sizes(&self, look: &Look, window: &Window) -> IconSizes {
        let options = &look.options;
        let [low, high] = if options.adaptive {
            options.usage_range
        } else {
            [1.0, 1.0]
        };
        self.with_picture(&self.scene(look), None, window, |picture, geometry| {
            let selected = &picture.state.selected_row;
            let row = picture.rows.iter().find(|row| row.id == *selected);
            let place = row.filter(|_| options.fit).map(|row| {
                let apps = match row.items.len() {
                    1 => "1 app".to_owned(),
                    count => format!("{count} apps"),
                };
                format!("{} with {apps} on this display", row.label)
            });
            IconSizes {
                place,
                rare: geometry.icon_of_size(low),
                usual: geometry.icon_of_size(1.0),
                often: geometry.icon_of_size(high),
            }
        })
    }

    /// The switcher in the middle of its room.
    fn draw(&self, scene: &Scene, window: &Window) -> AnyElement {
        self.with_picture(scene, Some(self.room), window, |picture, geometry| {
            let top = ((self.room.1 - geometry.height) / 2.0).floor().max(0.0);
            let panel = picture.panel(
                &geometry,
                |tile, _, _| tile.into_any_element(),
                |title, _| title.into_any_element(),
            );
            panel.absolute().left_0().top(px(top)).into_any_element()
        })
    }
}

impl Render for SmallSwitcher {
    fn render(&mut self, window: &mut Window, _: &mut Context<Self>) -> impl IntoElement {
        let area = div().size_full().relative();
        if self.now.state.rows.is_empty() {
            let empty = note("The switcher has nothing to show yet.", self.palette);
            return area.flex().items_center().justify_center().child(empty);
        }
        let id = Id::of_caller().row(self.changes);
        let layer = |name: &'static str, scene: &Scene| {
            div()
                .id(name)
                .absolute()
                .inset_0()
                .child(self.draw(scene, window))
        };
        area.when_some(self.before.as_ref(), |area, (before, _)| {
            area.child(mark(Mark::Before(id)))
                .child(layer("before", before))
        })
        .child(mark(Mark::After(id)))
        .child(layer("now", &self.now))
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::platform::Tile;

    #[test]
    fn the_picture_changes_only_for_options_that_it_shows() {
        let options = Options {
            fit: true,
            ..Options::default()
        };
        let place = Place::Collection("work".to_owned());
        let look = |variant| Look::new(&options, Some(&place), variant);
        let now = look(None);
        for variant in [
            Variant::Answer(Question::FitsIcons, true),
            Variant::Answer(Question::StaysOnDesktop, true),
            Variant::Answer(Question::OpensMissingWindow, true),
            Variant::Answer(Question::ShowsEachWindow, true),
            Variant::Quick(QuickMode::Separate),
        ] {
            assert!(look(Some(variant)) == now, "{variant:?}");
        }
        for variant in [
            Variant::Answer(Question::FitsIcons, false),
            Variant::Answer(Question::EnlargesOftenUsedApps, true),
            Variant::Answer(Question::ConnectsSameApp, true),
            Variant::Answer(Question::SearchesAllCollections, true),
            Variant::Answer(Question::SearchesAllCollections, false),
            Variant::Quick(QuickMode::Hidden),
            Variant::Quick(QuickMode::Merged),
        ] {
            assert!(look(Some(variant)) != now, "{variant:?}");
        }
    }

    fn row(id: &str, apps: &[&str]) -> Row {
        let items = apps.iter().map(|app| Tile {
            app: (*app).to_owned(),
            ..Tile::default()
        });
        Row {
            id: id.to_owned(),
            items: items.collect(),
            ..Row::default()
        }
    }

    fn search(query: &str, found: &[&str]) -> Search {
        Search {
            query: query.to_owned(),
            found: row("", found).items,
        }
    }

    #[test]
    fn it_shows_the_chosen_bubble() {
        let collection = |id: &str, around: &str| CollectionPreview {
            plain: row(id, &["mail"]),
            merged: row(id, &["files", "mail"]),
            quick: row("@quick", &["files"]),
            unsorted: row("@unsorted", &["chat"]),
            around: around.split(' ').map(str::to_owned).collect(),
            everywhere: search("ma", &["mail", "maps"]),
            here: search("ma", &["mail"]),
            search_only: search("cal", &["calculator"]),
            quick_access: search("fil", &["files"]),
        };
        let content = Content {
            collections: vec![
                collection("work", "@unsorted work study"),
                collection("study", "work study music"),
                collection("music", "study music @unsorted"),
            ],
            around_unsorted: ["music", "@unsorted", "work"].map(str::to_owned).into(),
        };
        let shown = |place: Option<Place>, mode: QuickMode, search: Option<bool>| {
            let look = Look {
                options: Options {
                    quick_mode: mode,
                    ..Options::default()
                },
                place,
                search,
            };
            let state = state(&content, "study", &look);
            let rows: Vec<String> = state.rows.iter().map(|row| row.id.clone()).collect();
            let selected = |row: &&Row| row.id == state.selected;
            let selected = state.rows.iter().find(selected).unwrap();
            let apps: Vec<&str> = selected.items.iter().map(|tile| &*tile.app).collect();
            (rows.join(" "), state.selected, state.query, apps.join(" "))
        };
        let expected = |rows: &str, selected: &str, query: &str, apps: &str| {
            [rows, selected, query, apps].map(str::to_owned).into()
        };
        let (separate, merged, hidden) =
            (QuickMode::Separate, QuickMode::Merged, QuickMode::Hidden);
        let music = || Some(Place::Collection("music".to_owned()));

        let all = "@quick work study music";
        assert_eq!(
            shown(None, separate, None),
            expected(all, "study", "", "mail")
        );
        // The apps without a place are before the first collection, and so after the last one.
        assert_eq!(
            shown(music(), separate, None),
            expected("@quick study music @unsorted", "music", "", "mail")
        );
        assert_eq!(
            shown(music(), merged, None),
            expected("study music @unsorted", "music", "", "files mail")
        );
        let unsorted = || Some(Place::Unsorted);
        assert_eq!(
            shown(unsorted(), separate, None),
            expected("@quick music @unsorted work", "@unsorted", "", "chat")
        );
        assert_eq!(
            shown(unsorted(), separate, Some(true)),
            expected(all, "study", "ma", "mail maps")
        );
        // Quick Access is a row, a part of each collection, or something to search for.
        let quick = || Some(Place::Quick);
        assert_eq!(
            shown(quick(), separate, None),
            expected("@quick study", "@quick", "", "files")
        );
        assert_eq!(
            shown(quick(), merged, None),
            expected("work study music", "study", "", "files mail")
        );
        assert_eq!(
            shown(quick(), hidden, None),
            expected("work study music", "study", "fil", "files")
        );
        let search = || Some(Place::Search);
        assert_eq!(
            shown(search(), separate, None),
            expected(all, "study", "cal", "calculator")
        );
        // Both answers type the same letters.
        assert_eq!(
            shown(None, separate, Some(true)),
            expected(all, "study", "ma", "mail maps")
        );
        assert_eq!(
            shown(None, separate, Some(false)),
            expected(all, "study", "ma", "mail")
        );
    }
}
