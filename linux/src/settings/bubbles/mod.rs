//! The collections as soft bubbles that share their apps, always slightly in motion.
//!
//! The view only knows how to show a state. What somebody does with the bubbles goes to the settings
//! window as an event, and comes back as another state.
mod cloud;
mod content;
mod drawing;
mod drop;
mod keyboard;
mod layout;
mod looks;
mod motion;
mod painter;
mod pointer;
mod rows;
mod scene;
mod slots;
mod solver;

use super::geometry::{self, Point, Rect, Size};
use super::navigation::SIDE;
use super::preview::{self, Preview};
use super::text_field::TextField;
use super::{HEADER, INSET, LEFT, Settings};
use crate::overlay::text_width;
use crate::style::Palette;
pub use content::{App, Bubble, Color, Content, Place, Places, listed};
use drawing::AppLook;
pub use drop::{Target, places};
use gpui::{
    AccessibleAction, AnyElement, Bounds, Context, CursorStyle, DispatchPhase, Div, Entity,
    EventEmitter, FocusHandle, FontWeight, KeyDownEvent, Modifiers, ModifiersChangedEvent,
    MouseButton, MouseDownEvent, MouseMoveEvent, MouseUpEvent, Pixels, Render, RenderImage, Role,
    SharedString, Stateful, Task, Window, canvas, div, point, prelude::*, px, size,
};
use image::{Frame, RgbaImage};
use looks::Looks;
use motion::Part;
use painter::Painter;
pub use pointer::Bar;
use pointer::{Act, Ground, Pointer};
pub use scene::Element;
use scene::{Scene, icon_frame};
use std::collections::{BTreeMap, BTreeSet};
use std::sync::Arc;
use std::time::{Duration, Instant};

/// Time between two pictures while only the outlines move.
const WAVE: Duration = Duration::from_millis(50);
/// After a pause, nothing should jump.
const LONGEST_STEP: f64 = 0.1;
/// Space between the bubbles and the edge of the page.
const EDGE: f64 = 10.0;
/// The buttons below the bubbles, and their space to the lower edge.
pub const BUTTON_HEIGHT: f32 = 24.0;
const BUTTON_EDGE: f32 = 16.0;
/// Before, between and after the symbol and the text of a button.
pub const BUTTON_PADDING: f32 = 12.0;
pub const BUTTON_GAP: f32 = 6.0;
pub const BUTTON_SYMBOL: f32 = 12.0;

/// Everything that the page shows.
#[derive(Clone, Default, PartialEq)]
pub struct State {
    pub content: Content,
    /// All apps that the switcher never shows, even if their bubble is not there.
    pub hidden: BTreeSet<String>,
    /// The bubble that the small switcher shows.
    pub chosen: Option<Place>,
    /// The app whose options are open.
    pub open: Option<String>,
    /// The collection that gets a new name, and the field for it.
    pub renamed: Option<(String, Entity<TextField>)>,
}

/// What somebody wants.
pub enum Event {
    /// To see a bubble in the small switcher. Without one, the collection that is on the screen.
    Choose(Option<Place>),
    /// The options of an app.
    Options(String),
    /// The list of all apps, to add some to a bubble.
    Add(Place),
    Menu(Element, Bounds<Pixels>),
    /// Another name for a collection.
    Rename(String),
    Drop {
        app: String,
        target: Target,
        /// Whether it also stays where it was.
        keeps: bool,
    },
    /// Puts a collection at the place of another one.
    Move {
        collection: String,
        onto: String,
    },
}

pub struct Bubbles {
    state: State,
    palette: Palette,
    theme: String,
    preview: Entity<Preview>,
    scene: Scene,
    looks: Looks,
    pointer: Pointer,
    bar: Bar,
    /// The names of all apps, some of them shorter.
    names: BTreeMap<String, SharedString>,
    painter: Option<(Size, Painter)>,
    clouds: Option<Arc<RenderImage>>,
    pub focus: FocusHandle,
    /// Where the keyboard is among the bubbles, and where it goes if that disappears because of a key.
    focused: Option<Element>,
    next_focused: Option<Element>,
    /// Somebody who uses the pointer does not need to see that.
    shows_focus: bool,
    start: Instant,
    last_frame: f64,
    /// Nothing has been on the screen yet, so everything is at its place at once.
    is_new: bool,
    wave: Option<Task<()>>,
}

impl EventEmitter<Event> for Bubbles {}

/// The size of the page, and its corner in the window.
fn page(window: &Window) -> (Size, Point) {
    let window_size = window.viewport_size();
    let top = HEADER + preview::height(window);
    let size = Size::new(
        f64::from(f32::from(window_size.width) - SIDE),
        f64::from(f32::from(window_size.height) - top),
    );
    (size, Point::new(f64::from(SIDE), f64::from(top)))
}

pub fn hidden_label(count: usize) -> String {
    if count == 0 {
        "Hidden".to_owned()
    } else {
        format!("Hidden: {count}")
    }
}

/// The places of both buttons on the page.
pub fn bar(hidden: usize, window: &Window) -> Bar {
    let (size, _) = page(window);
    let button = |text: &str| {
        let text = text_width(window, text, 13.0, FontWeight::NORMAL).ceil();
        let width = 2.0 * BUTTON_PADDING + BUTTON_SYMBOL + BUTTON_GAP + text;
        let y = size.height - f64::from(BUTTON_EDGE + BUTTON_HEIGHT);
        Rect::new(f64::from(LEFT), y, width.into(), BUTTON_HEIGHT.into())
    };
    let hidden = button(&hidden_label(hidden));
    let x = size.width - f64::from(INSET) - hidden.width;
    Bar {
        new: button("New Collection"),
        hidden: Rect { x, ..hidden },
    }
}

impl Bubbles {
    pub fn new(
        settings: &Entity<Settings>,
        preview: Entity<Preview>,
        palette: Palette,
        window: &mut Window,
        cx: &mut Context<Self>,
    ) -> Self {
        cx.observe(settings, |me, settings, cx| {
            let settings = settings.read(cx);
            let state = settings.bubbles_state();
            let look = (settings.palette.dark, settings.theme.as_str());
            if me.state != state || (me.palette.dark, me.theme.as_str()) != look {
                me.palette = settings.palette;
                me.theme.clone_from(&settings.theme);
                me.state = state;
                cx.notify();
            }
        })
        .detach();
        let focus = cx.focus_handle().tab_stop(true);
        // The window notices a new focus while it draws itself. Whatever changes in this moment would wait
        // for the next key to be visible.
        cx.on_focus(&focus, window, |_, window, cx| {
            cx.defer_in(window, |me, window, cx| {
                me.show_focus(window.last_input_was_keyboard(), cx);
            });
        })
        .detach();
        cx.on_blur(&focus, window, |_, window, cx| {
            cx.defer_in(window, |me, _, cx| me.show_focus(false, cx));
        })
        .detach();
        Self {
            state: State::default(),
            palette,
            theme: String::new(),
            preview,
            scene: Scene::default(),
            looks: Looks::default(),
            pointer: Pointer::default(),
            bar: Bar::default(),
            names: BTreeMap::new(),
            painter: None,
            clouds: None,
            focus,
            focused: None,
            next_focused: None,
            shows_focus: false,
            start: Instant::now(),
            last_frame: 0.0,
            is_new: true,
            wave: None,
        }
    }

    /// The page opens again. Nobody knows what the pointer has done in the meantime.
    pub fn restart(&mut self) {
        self.is_new = true;
        self.pointer = Pointer::default();
        self.scene.motion.end_drag(None);
    }

    fn now(&self) -> f64 {
        self.start.elapsed().as_secs_f64()
    }

    /// Takes over a new state. Without a time, everything is at its place at once.
    fn arrange(&mut self, time: Option<f64>, window: &Window) {
        let (size, _) = page(window);
        let area = Rect::new(EDGE, 0.0, size.width - 2.0 * EDGE, size.height);
        // Nothing may move away from the pointer that holds it.
        if self.pointer.is_dragging() || area.width <= 0.0 || area.height <= 0.0 {
            return;
        }
        let bar = bar(self.state.hidden.len(), window);
        let content = &self.state.content;
        let is_new = std::mem::take(&mut self.is_new);
        if !is_new && self.scene.content == *content && self.scene.area == area && self.bar == bar {
            return;
        }
        self.bar = bar;
        let old = &self.scene.content;
        let mut bubbles = content.bubbles.iter().map(|bubble| &bubble.place);
        let added = bubbles
            .rfind(|place| place.collection().is_some() && old.bubble(place).is_none())
            .cloned();
        // New collections come out of their button, and hidden apps go into theirs.
        let hidden = &self.state.hidden;
        let origin = |part: &Part| match part {
            Part::Home(Place::Hidden) | Part::Title(Place::Hidden) | Part::Add(Place::Hidden) => {
                Some(bar.hidden.center())
            }
            Part::Home(place) | Part::Title(place) | Part::Add(place) => {
                (Some(place) == added.as_ref()).then(|| bar.new.center())
            }
            Part::App(id) => hidden.contains(id).then(|| bar.hidden.center()),
            Part::Branch(..) => None,
        };
        let titles = content.bubbles.iter();
        let titles: Vec<_> = titles
            .map(|bubble| drawing::title_size(bubble, window))
            .collect();
        self.scene.show(
            content.clone(),
            &titles,
            area,
            &[bar.new, bar.hidden],
            time.filter(|_| !is_new),
            origin,
        );
        let space = self.scene.layout.scale().cell().width - 4.0;
        let names = self.scene.apps.values().map(|app| {
            let name = drawing::short_name(&app.name, space, window);
            (app.id.clone(), name)
        });
        self.names = names.collect();
    }

    // Places

    /// The icon of an app, a button or a name, in the window.
    pub fn place_of(&self, element: &Element, window: &Window) -> Option<Bounds<Pixels>> {
        let time = self.now();
        let icon = |part: Part| self.scene.motion.pose(&part, time).map(icon_frame);
        let frame = match element {
            Element::App(id) => icon(Part::App(id.clone())),
            Element::Add(place) => icon(Part::Add(place.clone())),
            _ => self.scene.frame(element, time),
        }?;
        let (_, corner) = page(window);
        let frame = frame.moved(corner.x, corner.y);
        Some(Bounds::new(
            point(px(frame.x as f32), px(frame.y as f32)),
            size(px(frame.width as f32), px(frame.height as f32)),
        ))
    }

    /// The button that would take the dragged app.
    pub fn target(&self) -> Option<&Target> {
        self.pointer.drop().map(|drop| drop.target)
    }

    // Pointer

    fn point(position: gpui::Point<Pixels>, window: &Window) -> Point {
        let (_, corner) = page(window);
        let (x, y) = (f32::from(position.x), f32::from(position.y));
        Point::new(f64::from(x) - corner.x, f64::from(y) - corner.y)
    }

    fn with_ground<T>(&mut self, act: impl FnOnce(&mut Pointer, &Ground) -> T) -> T {
        let time = self.now();
        let ground = Ground {
            scene: &self.scene,
            bar: self.bar,
            time,
        };
        act(&mut self.pointer, &ground)
    }

    /// Says what the pointer does, and draws it.
    fn pointer_changed(&mut self, cx: &mut Context<Self>) {
        let text = self.pointer.explanation(&self.scene.content);
        self.explain(text, cx);
        cx.notify();
    }

    fn explain(&self, text: Option<String>, cx: &mut Context<Self>) {
        self.preview
            .update(cx, |preview, cx| preview.explain(text.map(Into::into), cx));
    }

    fn press(&mut self, event: &MouseDownEvent, window: &mut Window, cx: &mut Context<Self>) {
        self.shows_focus = false;
        if self.pointer.is_dragging() {
            // Its end got lost.
            self.cancel(cx);
        }
        let point = Self::point(event.position, window);
        let clicks = event.click_count;
        let renamed = self.with_ground(|pointer, ground| pointer.press(point, clicks, ground));
        if let Some(id) = renamed {
            cx.emit(Event::Rename(id));
        }
        self.pointer_changed(cx);
    }

    fn move_to(&mut self, event: &MouseMoveEvent, window: &Window, cx: &mut Context<Self>) {
        let point = Self::point(event.position, window);
        if !self.pointer.is_pressed() {
            self.with_ground(|pointer, ground| pointer.move_to(point, ground));
        } else if event.pressed_button == Some(MouseButton::Left) {
            let keeps = event.modifiers.control;
            let moved = self.with_ground(|pointer, ground| pointer.drag_to(point, keeps, ground));
            if let Some((element, way)) = moved {
                self.scene.drag(&element, way);
            }
        } else {
            // Somebody has let go where nobody has noticed it.
            self.cancel(cx);
        }
        self.pointer_changed(cx);
    }

    fn release(&mut self, event: &MouseUpEvent, window: &Window, cx: &mut Context<Self>) {
        let point = Self::point(event.position, window);
        let keeps = event.modifiers.control;
        let act = self.with_ground(|pointer, ground| pointer.release(point, keeps, ground));
        self.end_drag(cx);
        match act {
            Some(Act::Click(element)) => self.activate(element, window, cx),
            Some(Act::Drop { app, target, keeps }) => cx.emit(Event::Drop { app, target, keeps }),
            Some(Act::Move { collection, onto }) => cx.emit(Event::Move { collection, onto }),
            None => {}
        }
        self.pointer_changed(cx);
    }

    fn cancel(&mut self, cx: &mut Context<Self>) {
        self.pointer.cancel();
        self.end_drag(cx);
    }

    /// Whatever has been dragged goes back, until the page knows its new place.
    fn end_drag(&mut self, cx: &mut Context<Self>) {
        let time = (!cx.reduce_motion()).then(|| self.now());
        self.scene.motion.end_drag(time);
    }

    fn leave(&mut self, cx: &mut Context<Self>) {
        self.pointer.leave();
        self.pointer_changed(cx);
    }

    /// Opens the menu of whatever is under the pointer.
    fn open_menu(&mut self, event: &MouseDownEvent, window: &Window, cx: &mut Context<Self>) {
        if self.pointer.is_dragging() {
            return;
        }
        let point = Self::point(event.position, window);
        self.with_ground(|pointer, ground| pointer.move_to(point, ground));
        if let Some(element) = self.pointer.pointed_at() {
            let pointer = Bounds::new(event.position, size(px(0.0), px(0.0)));
            cx.emit(Event::Menu(element.clone(), pointer));
        }
        self.pointer_changed(cx);
    }

    /// A click, or the key that stands for it.
    fn activate(&mut self, element: Option<Element>, window: &Window, cx: &mut Context<Self>) {
        cx.emit(match element {
            Some(Element::App(id)) => Event::Options(id),
            Some(Element::Add(place)) => Event::Add(place),
            Some(Element::Title(place) | Element::Bubble(place)) => Event::Choose(Some(place)),
            None => Event::Choose(None),
            Some(Element::Menu(_)) => {
                let menu = element.filter(|menu| self.place_of(menu, window).is_some());
                let place = menu.as_ref().and_then(|menu| self.place_of(menu, window));
                let (Some(menu), Some(place)) = (menu, place) else {
                    return;
                };
                Event::Menu(menu, place)
            }
        });
    }

    // Keyboard

    /// The keyboard goes on from this name.
    pub fn go_to(&mut self, place: Place) {
        self.focused = Some(Element::Title(place));
        self.next_focused = None;
    }

    /// At first, the keyboard is at the chosen bubble.
    fn focused(&self) -> Option<Element> {
        let mut known = self.focused.iter().chain(&self.next_focused);
        let known = known.find(|focused| self.scene.elements().any(|other| other == **focused));
        known.cloned().or_else(|| {
            let first = self.scene.content.bubbles.first();
            let first = first.map(|bubble| &bubble.place);
            let chosen = self.state.chosen.as_ref().or(first)?;
            Some(Element::Title(chosen.clone()))
        })
    }

    fn show_focus(&mut self, on: bool, cx: &mut Context<Self>) {
        self.shows_focus = on;
        self.explain_focus(cx);
        cx.notify();
    }

    fn explain_focus(&self, cx: &mut Context<Self>) {
        let focused = self.focused().filter(|_| self.shows_focus);
        let text = focused.and_then(|focused| drop::hint(&focused, &self.scene.content));
        self.explain(text, cx);
        cx.notify();
    }

    fn key(&mut self, event: &KeyDownEvent, window: &mut Window, cx: &mut Context<Self>) {
        let key = &event.keystroke;
        if self.pointer.is_dragging() {
            if key.key == "escape" {
                self.cancel(cx);
                self.pointer_changed(cx);
                cx.stop_propagation();
            }
            return;
        }
        // The field for a name is inside of this view, so its keys also arrive here.
        if !self.focus.is_focused(window) {
            return;
        }
        let focused = self.focused().filter(|_| self.shows_focus);
        // Many keyboards have no key for menus.
        let is_menu_key =
            key.key == "menu" || (key.key == "f10" && key.modifiers == Modifiers::shift());
        if key.modifiers.modified() && !is_menu_key {
            return;
        }
        let way = match key.key.as_str() {
            "left" => Some((-1.0, 0.0)),
            "right" => Some((1.0, 0.0)),
            "up" => Some((0.0, -1.0)),
            "down" => Some((0.0, 1.0)),
            _ => None,
        };
        match (key.key.as_str(), focused) {
            // The first key only shows where the keyboard is.
            (_, None) if way.is_some() => {}
            (_, Some(focused)) if way.is_some() => {
                let way = way.unwrap_or_default();
                let next = keyboard::next(&self.scene, &focused, way, self.now());
                self.focused = Some(next.unwrap_or(focused));
                self.next_focused = None;
            }
            // Like in the file manager, a key changes a name.
            ("enter" | "f2", Some(Element::Title(Place::Collection(id)))) => {
                cx.emit(Event::Rename(id));
            }
            ("enter" | "space", Some(focused)) => self.activate(Some(focused), window, cx),
            ("delete" | "backspace", Some(Element::App(app))) => {
                self.next_focused = keyboard::neighbor(&self.scene.content, &app);
                self.focused = Some(Element::App(app.clone()));
                cx.emit(Event::Drop {
                    app,
                    target: Target::default(),
                    keeps: false,
                });
            }
            (_, Some(focused)) if is_menu_key => {
                if let Some(place) = self.place_of(&focused, window) {
                    cx.emit(Event::Menu(focused, place));
                }
            }
            _ => return,
        }
        self.shows_focus = true;
        self.explain_focus(cx);
        cx.stop_propagation();
    }

    // Drawing

    /// Moves everything on to this moment, and asks for the next picture if there is a need for one.
    fn step(&mut self, window: &Window, cx: &mut Context<Self>) -> f64 {
        let now = self.now();
        let is_animated = !cx.reduce_motion();
        self.arrange(is_animated.then_some(now), window);
        let seconds = (now - self.last_frame).min(LONGEST_STEP);
        self.last_frame = now;
        let open = self.state.open.as_deref();
        let chosen = self.state.chosen.as_ref();
        self.looks.follow(&self.pointer, chosen, open);
        self.looks.step(is_animated.then_some(seconds));
        self.wave = None;
        // Nobody has to see waves in a window that is not in use.
        let has_waves = is_animated && window.is_window_active();
        if has_waves {
            self.looks.wobble += seconds;
        }
        if is_animated && (self.scene.motion.is_moving(now) || self.looks.is_moving()) {
            window.request_animation_frame();
        } else if has_waves {
            // It stops by itself if nobody sees the window, because then nothing is drawn.
            self.wave = Some(cx.spawn(async move |this, cx| {
                cx.background_executor().timer(WAVE).await;
                let _ = this.update(cx, |_, cx| cx.notify());
            }));
        }
        now
    }

    fn clouds(&mut self, now: f64, size: Size, window: &mut Window) -> Option<AnyElement> {
        let clouds = self.looks.clouds(&self.scene, now, self.palette.dark);
        if self
            .painter
            .as_ref()
            .is_none_or(|(known, _)| *known != size)
        {
            self.painter = Some((size, Painter::new(size)));
        }
        let (_, painter) = self.painter.as_mut()?;
        let picture = painter.picture(&clouds);
        let (width, height) = (picture.width as u32, picture.height as u32);
        let picture = RgbaImage::from_raw(width, height, picture.bytes)?;
        let picture = Arc::new(RenderImage::new([Frame::new(picture)]));
        if let Some(old) = self.clouds.replace(picture.clone()) {
            let _ = window.drop_image(old);
        }
        Some(drawing::clouds(picture).into_any_element())
    }

    /// Something that a screen reader can find and use.
    fn named(
        &self,
        element: Element,
        id: String,
        label: String,
        drawing: Div,
        window: &Window,
        cx: &Context<Self>,
    ) -> Stateful<Div> {
        let is_focused = self.shows_focus
            && self.focus.is_focused(window)
            && self.focused().as_ref() == Some(&element);
        let act = cx.listener(move |me, _: &(), window, cx| {
            me.activate(Some(element.clone()), window, cx);
        });
        drawing
            .id(SharedString::from(id))
            .role(Role::Button)
            .aria_label(label)
            .when(is_focused, |drawing| drawing.aria_active_descendant())
            .on_a11y_action(AccessibleAction::Click, move |_, window, cx| {
                act(&(), window, cx);
            })
    }

    /// Names and buttons.
    fn bubbles(&self, now: f64, window: &Window, cx: &Context<Self>) -> Vec<Stateful<Div>> {
        let p = self.palette;
        let renamed = self.state.renamed.as_ref().map(|(id, _)| id.as_str());
        let mut drawn = Vec::new();
        for shown in &self.scene.bubbles {
            let (place, name) = (&shown.bubble.place, &shown.bubble.name);
            let pose = |part: Part| {
                let pose = self.scene.motion.pose(&part, now);
                pose.filter(|pose| pose.opacity > 0.0)
            };
            let pointed_at = self.pointer.pointed_at();
            let is_pointed_at = [Element::Bubble, Element::Title, Element::Menu]
                .iter()
                .any(|element| pointed_at == Some(&element(place.clone())));
            if let Some(pose) = pose(Part::Title(place.clone())) {
                let is_renamed = place.collection().is_some() && place.collection() == renamed;
                let has_menu = is_pointed_at && place.collection().is_some();
                let drawing = drawing::title(shown, pose, !is_renamed, has_menu && !is_renamed, p);
                let here = if shown.bubble.is_visible {
                    ", you are here"
                } else {
                    ""
                };
                let label = format!("Show {name} in the switcher{here}");
                let element = Element::Title(place.clone());
                let id = format!("title-{place:?}");
                drawn.push(self.named(element, id, label, drawing, window, cx));
            }
            let menu = Element::Menu(place.clone());
            if let Some(frame) = self.scene.frame(&menu, now) {
                // The dots are part of the name, and only visible under the pointer.
                let label = format!("More for {name}");
                let id = format!("menu-{place:?}");
                drawn.push(self.named(menu, id, label, drawing::at(frame), window, cx));
            }
            if let Some(pose) = pose(Part::Add(place.clone())) {
                let element = Element::Add(place.clone());
                let drawing = drawing::add_button(pose, pointed_at == Some(&element), p);
                let label = format!("Add an app to {name}");
                let id = format!("add-{place:?}");
                drawn.push(self.named(element, id, label, drawing, window, cx));
            }
        }
        drawn
    }

    /// The dragged app comes last, so that it is above everything else.
    fn apps(&self, now: f64, window: &Window, cx: &Context<Self>) -> Vec<Stateful<Div>> {
        let dragged = self.pointer.dragged_app().map(|app| app.id.as_str());
        let is_dragged = |app: &App| Some(app.id.as_str()) == dragged;
        let apps = self.scene.apps.values();
        let (last, others): (Vec<_>, Vec<_>) = apps.partition(|app| is_dragged(app));
        let rests = !self.scene.motion.is_moving(now);
        let drawn = others.into_iter().chain(last).filter_map(|app| {
            let pose = self.scene.motion.pose(&Part::App(app.id.clone()), now);
            let pose = pose.filter(|pose| pose.opacity > 0.0)?;
            let growth = self.looks.growth(&app.id);
            let look = AppLook {
                app,
                name: self.names.get(&app.id).cloned().unwrap_or_default(),
                pose,
                scale: self.scene.layout.scale(),
                growth,
                is_dragged: is_dragged(app),
                grid: (rests && growth == 0.0).then(|| f64::from(window.scale_factor())),
            };
            let names = self.scene.content.names(&app.places);
            let label = format!("{}, in {}", app.name, listed(&names));
            let element = Element::App(app.id.clone());
            let drawing = look.draw(&self.theme, self.palette);
            let id = format!("app-{}", app.id);
            Some(self.named(element, id, label, drawing, window, cx))
        });
        drawn.collect()
    }

    /// Stands in the place of a name until somebody leaves it.
    fn name_field(&self, now: f64) -> Option<Div> {
        let (id, field) = self.state.renamed.as_ref()?;
        let title = Element::Title(Place::Collection(id.clone()));
        let title = self.scene.frame(&title, now)?;
        let place = Rect::new(title.center().x - 75.0, title.y - 3.0, 150.0, 24.0);
        // The bubble behind it does not react to clicks into the field.
        Some(drawing::at(place).occlude().child(field.clone()))
    }

    /// Follows the pointer everywhere, because it can leave the page without letting go.
    fn pointer_events(&self, cx: &Context<Self>) -> impl IntoElement {
        let cursor = self.pointer.is_dragging().then(|| {
            let is_copy = self.pointer.drop().is_some_and(|drop| drop.is_copy());
            if is_copy {
                CursorStyle::DragCopy
            } else {
                CursorStyle::ClosedHand
            }
        });
        let me = cx.entity();
        canvas(
            |_, _, _| (),
            move |_, (), window, _| {
                if let Some(cursor) = cursor {
                    window.set_window_cursor_style(cursor);
                }
                let moved = me.clone();
                window.on_mouse_event(move |event: &MouseMoveEvent, phase, window, cx| {
                    if phase == DispatchPhase::Capture && moved.read(cx).pointer.is_pressed() {
                        moved.update(cx, |me, cx| me.move_to(event, window, cx));
                    }
                });
                window.on_mouse_event(move |event: &MouseUpEvent, phase, window, cx| {
                    if phase == DispatchPhase::Capture
                        && event.button == MouseButton::Left
                        && me.read(cx).pointer.is_pressed()
                    {
                        me.update(cx, |me, cx| me.release(event, window, cx));
                    }
                });
            },
        )
    }
}

impl Render for Bubbles {
    fn render(&mut self, window: &mut Window, cx: &mut Context<Self>) -> impl IntoElement {
        let now = self.step(window, cx);
        let (size, _) = page(window);
        let clouds = self.clouds(now, size, window);
        let p = self.palette;
        let is_focused = self.shows_focus && self.focus.is_focused(window);
        let ring = self.focused().filter(|_| is_focused);
        let ring = ring.and_then(|focused| self.scene.frame(&focused, now));
        let label = self.pointer.drop().and_then(|drop| {
            let app = Part::App(drop.app.id.clone());
            let icon = icon_frame(self.scene.motion.pose(&app, now)?);
            let text = drop.label(&self.scene.content);
            let area = Rect::new(0.0, 0.0, size.width, size.height);
            Some(drawing::drag_label(text, icon, area, p, window))
        });
        div()
            .id("bubbles")
            .role(Role::Group)
            .aria_label("Collections and their apps")
            .track_focus(&self.focus)
            .relative()
            .size_full()
            .overflow_hidden()
            .on_mouse_down(
                MouseButton::Left,
                cx.listener(|me, event, window, cx| me.press(event, window, cx)),
            )
            .on_mouse_down(
                MouseButton::Right,
                cx.listener(|me, event, window, cx| me.open_menu(event, window, cx)),
            )
            .on_mouse_move(cx.listener(|me, event, window, cx| {
                if !me.pointer.is_pressed() {
                    me.move_to(event, window, cx);
                }
            }))
            .on_hover(cx.listener(|me, over: &bool, _, cx| {
                if !over {
                    me.leave(cx);
                }
            }))
            .on_modifiers_changed(cx.listener(|me, event: &ModifiersChangedEvent, _, cx| {
                if me.pointer.is_dragging() {
                    let keeps = event.modifiers.control;
                    me.with_ground(|pointer, ground| pointer.keep(keeps, ground));
                    me.pointer_changed(cx);
                }
            }))
            .on_key_down(cx.listener(|me, event, window, cx| me.key(event, window, cx)))
            .child(self.pointer_events(cx))
            .children(clouds)
            .children(self.bubbles(now, window, cx))
            .children(self.apps(now, window, cx))
            .children(ring.map(|ring| drawing::ring(ring, p)))
            .children(label)
            .children(self.name_field(now))
    }
}
