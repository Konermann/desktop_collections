//! The collections as soft bubbles that share their apps, always slightly in motion.
//!
//! The view only knows how to show a state. What somebody does with the bubbles goes to the settings
//! window as an event, and comes back as another state. It draws itself only if something else is there.
//! In between, the [`Stage`] moves everything, and the graphics card draws the glass.
mod arrangement;
mod cloud;
mod content;
mod drawing;
mod drop;
mod keyboard;
mod layout;
mod looks;
mod motion;
mod physics;
mod pointer;
mod rows;
mod scene;
mod slots;
mod solver;
mod stage;

use super::geometry::{self, Point, Rect, Size};
use super::lively::{Floating, Mark, lid, mark};
use super::navigation::SIDE;
use super::preview::{self, Preview};
use super::text_field::TextField;
use super::{HEADER, INSET, LEFT, Settings};
use crate::overlay::text_width;
use crate::style::Palette;
pub use arrangement::ChosenPlaces;
use arrangement::Space;
pub use content::{App, Bubble, Color, Content, Place, Places, listed};
use drawing::Drawing;
pub use drop::{Target, places};
use gpui::{
    AccessibleAction, Bounds, Context, CursorStyle, DispatchPhase, Div, Entity, EventEmitter,
    FocusHandle, FontWeight, KeyDownEvent, Modifiers, ModifiersChangedEvent, MouseButton,
    MouseDownEvent, MouseMoveEvent, MouseUpEvent, Pixels, Render, Role, SharedString, Stateful,
    Task, Window, canvas, div, point, prelude::*, px, size,
};
use motion::Part;
pub use pointer::Bar;
use pointer::{Act, Pointer};
pub use scene::Element;
use stage::Stage;
use std::cell::RefCell;
use std::collections::BTreeSet;
use std::rc::Rc;
use std::time::Duration;

/// Time between two pictures while only the outlines move.
const WAVE: Duration = Duration::from_millis(50);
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
    /// Where somebody wants the bubbles. Without any places, the app arranges them.
    pub places: ChosenPlaces,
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
    /// The menu of something, or of the free space beside all bubbles.
    Menu(Option<Element>, Bounds<Pixels>),
    /// Another name for a collection.
    Rename(String),
    Drop {
        app: String,
        target: Target,
        /// Whether it also stays where it was.
        keeps: bool,
    },
    /// From now on, all bubbles stay where they are.
    Arrange(ChosenPlaces),
}

/// What the page draws of the pointer and the keyboard. Everything else that they do only moves something.
#[derive(Clone, Default, PartialEq)]
struct Face {
    /// The collection that shows the dots for its menu.
    dots: Option<Place>,
    /// The bubble whose button is lit.
    button: Option<Place>,
    /// The dragged app, and what happens when somebody lets go of it.
    drop: Option<(String, Target, String)>,
    cursor: Option<CursorStyle>,
    /// Where the keyboard is.
    focused: Option<Element>,
}

pub struct Bubbles {
    state: State,
    palette: Palette,
    theme: String,
    preview: Entity<Preview>,
    stage: Rc<RefCell<Stage>>,
    /// The places that the bubbles have right now, apart from the ones that swing.
    shown_places: ChosenPlaces,
    /// What the page looks like since it has been drawn.
    face: Face,
    pub focus: FocusHandle,
    /// Where the keyboard is among the bubbles, and where it goes if that disappears because of a key.
    focused: Option<Element>,
    next_focused: Option<Element>,
    /// Somebody who uses the pointer does not need to see that.
    shows_focus: bool,
    /// Nothing has been on the screen yet, so everything is at its place at once.
    is_new: bool,
    /// Whether the next picture already calls [`Self::step`].
    is_scheduled: bool,
    /// Without a graphics card, the processor has better things to do than waves.
    has_waves: bool,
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
            stage: Rc::default(),
            shown_places: ChosenPlaces::default(),
            face: Face::default(),
            focus,
            focused: None,
            next_focused: None,
            shows_focus: false,
            is_new: true,
            is_scheduled: false,
            has_waves: false,
            wave: None,
        }
    }

    /// The parts of the page that move on their own.
    pub fn floating(&self) -> Rc<RefCell<dyn Floating>> {
        self.stage.clone()
    }

    /// The page opens again. Nobody knows what the pointer has done in the meantime.
    pub fn restart(&mut self) {
        self.is_new = true;
        let mut stage = self.stage.borrow_mut();
        stage.pointer = Pointer::default();
        stage.scene.put_back(None);
    }

    /// Now, or nothing if everything should be at its place at once.
    fn time(&self, cx: &Context<Self>) -> Option<f64> {
        (!cx.reduce_motion()).then(|| self.stage.borrow().now())
    }

    /// Takes over a new state.
    fn arrange(&mut self, window: &Window, cx: &Context<Self>) {
        let time = self.time(cx);
        let bar = bar(self.state.hidden.len(), window);
        let (size, _) = page(window);
        let area = Rect::new(EDGE, 0.0, size.width - 2.0 * EDGE, size.height);
        let mut stage = self.stage.borrow_mut();
        stage.is_dark = self.palette.dark;
        stage.size = size;
        stage.chosen.clone_from(&self.state.chosen);
        stage.open.clone_from(&self.state.open);
        // Nothing may move away from the pointer that holds it.
        if stage.pointer.is_dragging() || area.width <= 0.0 || area.height <= 0.0 {
            return;
        }
        let State {
            content,
            places,
            hidden,
            ..
        } = &self.state;
        let is_new = std::mem::take(&mut self.is_new);
        let is_same = stage.scene.content() == content
            && stage.scene.area() == area
            && stage.bar == bar
            && self.shown_places == *places;
        if is_same && !is_new {
            return;
        }
        stage.bar = bar;
        self.shown_places.clone_from(places);
        let old = stage.scene.content();
        let mut bubbles = content.bubbles.iter().map(|bubble| &bubble.place);
        let added = bubbles
            .rfind(|place| place.collection().is_some() && old.bubble(place).is_none())
            .cloned();
        // New collections come out of their button, and hidden apps go into theirs.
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
        let space = Space {
            area,
            obstacles: &[bar.new, bar.hidden],
            places,
        };
        let time = time.filter(|_| !is_new);
        stage
            .scene
            .show(content.clone(), &titles, &space, time, origin);
    }

    // Moments

    /// The next picture differs from the last one, even if nobody draws the page again.
    fn wake(&mut self, window: &mut Window, cx: &mut Context<Self>) {
        self.wave = None;
        self.stage.borrow_mut().is_awake = true;
        if !std::mem::replace(&mut self.is_scheduled, true) {
            cx.on_next_frame(window, |me, window, cx| me.step(window, cx));
        }
    }

    /// Moves everything on to the next picture, and asks for one more if there is a need for it.
    fn step(&mut self, window: &mut Window, cx: &mut Context<Self>) {
        self.is_scheduled = false;
        let is_animated = !cx.reduce_motion();
        // Nobody has to see waves in a window that is not in use.
        let has_waves = is_animated && self.has_waves && window.is_window_active();
        let next = {
            let mut stage = self.stage.borrow_mut();
            stage.is_awake = false;
            if !stage.is_visible {
                return;
            }
            let now = stage.now();
            stage.advance(now, is_animated, has_waves)
        };
        if next.points_elsewhere {
            self.explain_pointer(cx);
            self.refresh(window, cx);
        }
        if next.draws {
            cx.notify();
        }
        if next.goes_on {
            self.wake(window, cx);
        } else if has_waves {
            // It stops by itself if nobody sees the window, because then there is no next picture.
            self.wave = Some(cx.spawn_in(window, async move |this, cx| {
                cx.background_executor().timer(WAVE).await;
                let _ = this.update_in(cx, |me, window, cx| me.wake(window, cx));
            }));
        }
    }

    fn face(&self, window: &Window) -> Face {
        let stage = self.stage.borrow();
        let pointer = &stage.pointer;
        let (mut dots, mut button) = (None, None);
        match pointer.pointed_at() {
            Some(Element::Bubble(place) | Element::Title(place) | Element::Menu(place)) => {
                let renamed = self.state.renamed.as_ref().map(|(id, _)| id.as_str());
                let id = place.collection().filter(|id| Some(*id) != renamed);
                dots = id.map(|_| place.clone());
            }
            Some(Element::Add(place)) => button = Some(place.clone()),
            Some(Element::App(_)) | None => {}
        }
        let drop = pointer.drop();
        let is_copy = drop.as_ref().is_some_and(|drop| drop.is_copy());
        let cursor = pointer.is_dragging().then_some(if is_copy {
            CursorStyle::DragCopy
        } else {
            CursorStyle::ClosedHand
        });
        let content = stage.scene.content();
        let is_focused = self.shows_focus && self.focus.is_focused(window);
        Face {
            dots,
            button,
            drop: drop.map(|drop| {
                let label = drop.label(content);
                (drop.app.id.clone(), drop.target.clone(), label)
            }),
            cursor,
            focused: self.focused().filter(|_| is_focused),
        }
    }

    /// Draws the page again if that makes a difference.
    fn refresh(&mut self, window: &mut Window, cx: &mut Context<Self>) {
        if self.face != self.face(window) {
            cx.notify();
        }
    }

    // Places

    /// The icon of an app, a button or a name, in the window.
    pub fn place_of(&self, element: &Element, window: &Window) -> Option<Bounds<Pixels>> {
        let frame = self.stage.borrow().place_of(element)?;
        let (_, corner) = page(window);
        let frame = frame.moved(corner.x, corner.y);
        Some(Bounds::new(
            point(px(frame.x as f32), px(frame.y as f32)),
            size(px(frame.width as f32), px(frame.height as f32)),
        ))
    }

    /// What would take the dragged app.
    pub fn target(&self) -> Option<Target> {
        let stage = self.stage.borrow();
        stage.pointer.drop().map(|drop| drop.target.clone())
    }

    // Pointer

    fn point(position: gpui::Point<Pixels>, window: &Window) -> Point {
        let (_, corner) = page(window);
        let (x, y) = (f32::from(position.x), f32::from(position.y));
        Point::new(f64::from(x) - corner.x, f64::from(y) - corner.y)
    }

    /// Says what the pointer does, and shows it.
    fn pointer_changed(&mut self, window: &mut Window, cx: &mut Context<Self>) {
        self.explain_pointer(cx);
        self.refresh(window, cx);
        self.wake(window, cx);
    }

    fn explain_pointer(&self, cx: &mut Context<Self>) {
        let text = {
            let stage = self.stage.borrow();
            stage.pointer.explanation(stage.scene.content())
        };
        self.explain(text, cx);
    }

    fn explain(&self, text: Option<String>, cx: &mut Context<Self>) {
        self.preview
            .update(cx, |preview, cx| preview.explain(text.map(Into::into), cx));
    }

    fn is_dragging(&self) -> bool {
        self.stage.borrow().pointer.is_dragging()
    }

    fn is_pressed(&self) -> bool {
        self.stage.borrow().pointer.is_pressed()
    }

    fn press(&mut self, event: &MouseDownEvent, window: &mut Window, cx: &mut Context<Self>) {
        self.shows_focus = false;
        if self.is_dragging() {
            // Its end got lost.
            self.cancel(cx);
        }
        let point = Self::point(event.position, window);
        let clicks = event.click_count;
        let renamed = self
            .stage
            .borrow_mut()
            .point(|pointer, ground| pointer.press(point, clicks, ground));
        if let Some(id) = renamed {
            cx.emit(Event::Rename(id));
        }
        self.pointer_changed(window, cx);
    }

    fn move_to(&mut self, event: &MouseMoveEvent, window: &mut Window, cx: &mut Context<Self>) {
        let point = Self::point(event.position, window);
        if !self.is_pressed() {
            let mut stage = self.stage.borrow_mut();
            stage.point(|pointer, ground| pointer.move_to(point, ground));
        } else if event.pressed_button == Some(MouseButton::Left) {
            let keeps = event.modifiers.control;
            let time = self.time(cx);
            let mut stage = self.stage.borrow_mut();
            let moved = stage.point(|pointer, ground| pointer.drag_to(point, keeps, ground));
            if let Some((element, way)) = moved {
                stage.scene.carry(&element, way, time);
            }
        } else {
            // Somebody has let go where nobody has noticed it.
            self.cancel(cx);
        }
        self.pointer_changed(window, cx);
    }

    fn release(&mut self, event: &MouseUpEvent, window: &mut Window, cx: &mut Context<Self>) {
        let point = Self::point(event.position, window);
        let keeps = event.modifiers.control;
        let time = self.time(cx);
        let (act, places) = {
            let mut stage = self.stage.borrow_mut();
            let act = stage.point(|pointer, ground| pointer.release(point, keeps, ground));
            let leaves = act == Some(Act::Leave);
            let places = leaves.then(|| stage.scene.drop(time)).flatten();
            // An app goes back until the page knows its new place.
            stage.scene.put_back(time);
            (act, places)
        };
        match act {
            Some(Act::Click(element)) => self.activate(element, window, cx),
            Some(Act::Drop { app, target, keeps }) => cx.emit(Event::Drop { app, target, keeps }),
            Some(Act::Leave) | None => {}
        }
        if let Some(places) = places {
            self.keep(places, cx);
        }
        self.pointer_changed(window, cx);
    }

    /// Somebody has moved a bubble, and all of them are at their places already.
    fn keep(&mut self, places: ChosenPlaces, cx: &mut Context<Self>) {
        self.shown_places = places.saved();
        cx.emit(Event::Arrange(self.shown_places.clone()));
    }

    /// Whatever somebody has dragged goes back.
    fn cancel(&mut self, cx: &Context<Self>) {
        let time = self.time(cx);
        let mut stage = self.stage.borrow_mut();
        stage.pointer.cancel();
        stage.scene.put_back(time);
    }

    fn leave(&mut self, window: &mut Window, cx: &mut Context<Self>) {
        self.stage.borrow_mut().pointer.leave();
        self.pointer_changed(window, cx);
    }

    /// Opens the menu of whatever is under the pointer.
    fn open_menu(&mut self, event: &MouseDownEvent, window: &mut Window, cx: &mut Context<Self>) {
        if self.is_dragging() {
            return;
        }
        let point = Self::point(event.position, window);
        let element = {
            let mut stage = self.stage.borrow_mut();
            stage.point(|pointer, ground| {
                pointer.move_to(point, ground);
                pointer.pointed_at().cloned()
            })
        };
        let pointer = Bounds::new(event.position, size(px(0.0), px(0.0)));
        cx.emit(Event::Menu(element, pointer));
        self.pointer_changed(window, cx);
    }

    /// A click, or the key that stands for it.
    fn activate(&mut self, element: Option<Element>, window: &Window, cx: &mut Context<Self>) {
        let place = element.as_ref().and_then(|it| self.place_of(it, window));
        cx.emit(match element {
            Some(Element::App(id)) => Event::Options(id),
            Some(Element::Add(place)) => Event::Add(place),
            Some(Element::Title(place) | Element::Bubble(place)) => Event::Choose(Some(place)),
            None => Event::Choose(None),
            Some(Element::Menu(_)) => {
                let Some(place) = place else { return };
                Event::Menu(element, place)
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
        let stage = self.stage.borrow();
        let mut known = self.focused.iter().chain(&self.next_focused);
        let known = known.find(|focused| stage.scene.elements().any(|other| other == **focused));
        known.cloned().or_else(|| {
            let first = stage.scene.content().bubbles.first();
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
        let text = focused.and_then(|focused| {
            let stage = self.stage.borrow();
            drop::hint_for_keys(&focused, stage.scene.content())
        });
        self.explain(text, cx);
        cx.notify();
    }

    fn key(&mut self, event: &KeyDownEvent, window: &mut Window, cx: &mut Context<Self>) {
        let key = &event.keystroke;
        if self.is_dragging() {
            // Nothing else than Escape has a meaning now.
            if key.key == "escape" {
                self.cancel(cx);
                self.pointer_changed(window, cx);
            }
            return cx.stop_propagation();
        }
        // The field for a name is inside of this view, so its keys also arrive here.
        if !self.focus.is_focused(window) {
            return;
        }
        let focused = self.focused().filter(|_| self.shows_focus);
        // Many keyboards have no key for menus.
        let is_menu_key =
            key.key == "menu" || (key.key == "f10" && key.modifiers == Modifiers::shift());
        let direction = keyboard::arrow(&key.key);
        if key.modifiers == Modifiers::alt()
            && let (Some(direction), Some(Element::Title(place))) = (direction, &focused)
        {
            let time = self.time(cx);
            let places = self.stage.borrow_mut().scene.nudge(place, direction, time);
            if let Some(places) = places {
                self.keep(places, cx);
                self.wake(window, cx);
            }
            cx.stop_propagation();
            return;
        }
        if key.modifiers.modified() && !is_menu_key {
            return;
        }
        match (key.key.as_str(), focused) {
            // The first key only shows where the keyboard is.
            (_, None) if direction.is_some() => {}
            (_, Some(focused)) if direction.is_some() => {
                let direction = direction.unwrap_or_default();
                let next = keyboard::next(&self.stage.borrow().scene, &focused, direction);
                self.focused = Some(next.unwrap_or(focused));
                self.next_focused = None;
            }
            // Like in the file manager, a key changes a name.
            ("enter" | "f2", Some(Element::Title(Place::Collection(id)))) => {
                cx.emit(Event::Rename(id));
            }
            ("enter" | "space", Some(focused)) => self.activate(Some(focused), window, cx),
            ("delete" | "backspace", Some(Element::App(app))) => {
                let stage = self.stage.borrow();
                self.next_focused = keyboard::neighbor(stage.scene.content(), &app);
                self.focused = Some(Element::App(app.clone()));
                cx.emit(Event::Drop {
                    app,
                    target: Target::default(),
                    keeps: false,
                });
            }
            (_, Some(focused)) if is_menu_key => {
                if let Some(place) = self.place_of(&focused, window) {
                    cx.emit(Event::Menu(Some(focused), place));
                }
            }
            _ => return,
        }
        self.shows_focus = true;
        self.explain_focus(cx);
        cx.stop_propagation();
    }

    // Drawing

    /// Something that a screen reader can find and use.
    fn named(
        &self,
        element: Element,
        id: String,
        label: String,
        drawing: Div,
        cx: &Context<Self>,
    ) -> Stateful<Div> {
        let is_focused = self.face.focused.as_ref() == Some(&element);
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
    fn bubbles(&self, drawing: &mut Drawing, cx: &Context<Self>) -> Vec<Stateful<Div>> {
        let renamed = self.state.renamed.as_ref().map(|(id, _)| id.as_str());
        let scene = &drawing.stage.scene;
        let mut drawn = Vec::new();
        for shown in &scene.bubbles {
            let (place, name) = (&shown.bubble.place, &shown.bubble.name);
            let is_renamed = place.collection().is_some() && place.collection() == renamed;
            let has_dots = self.face.dots.as_ref() == Some(place);
            if let Some(title) = drawing.title(shown, !is_renamed, has_dots) {
                let here = if shown.bubble.is_visible {
                    ", you are here"
                } else {
                    ""
                };
                let label = format!("Show {name} in the switcher{here}");
                let element = Element::Title(place.clone());
                let id = format!("title-{place:?}");
                drawn.push(self.named(element, id, label, title, cx));
            }
            let menu = Element::Menu(place.clone());
            if let Some(frame) = scene.frame_with(&menu, &|part| scene.rest(&part)) {
                // The dots are part of the name, and only visible under the pointer.
                let label = format!("More for {name}");
                let id = format!("menu-{place:?}");
                drawn.push(self.named(menu, id, label, drawing::at(frame), cx));
            }
            let is_lit = self.face.button.as_ref() == Some(place);
            if let Some(button) = drawing.add_button(&shown.bubble, is_lit) {
                let element = Element::Add(place.clone());
                let label = format!("Add an app to {name}");
                let id = format!("add-{place:?}");
                drawn.push(self.named(element, id, label, button, cx));
            }
        }
        drawn
    }

    fn app(
        &self,
        app: &App,
        drawing: &mut Drawing,
        window: &Window,
        cx: &Context<Self>,
    ) -> Option<Stateful<Div>> {
        let names = drawing.stage.scene.content().names(&app.places);
        let label = format!("{}, in {}", app.name, listed(&names));
        let icon = drawing.app(app, &self.theme, window)?;
        let element = Element::App(app.id.clone());
        Some(self.named(element, format!("app-{}", app.id), label, icon, cx))
    }

    /// Everything on the page, from the lowest to the highest.
    fn draw(&self, drawing: &mut Drawing, window: &Window, cx: &Context<Self>) -> Div {
        let scene = &drawing.stage.scene;
        let dragged = self.face.drop.as_ref().map(|(app, _, label)| (app, label));
        let is_dragged = |app: &&App| dragged.is_some_and(|(id, _)| app.id == *id);
        let bubbles = self.bubbles(drawing, cx);
        let (dragged_app, others): (Vec<_>, Vec<_>) = scene.apps.values().partition(is_dragged);
        let draw = |apps: Vec<&App>, drawing: &mut Drawing| -> Vec<_> {
            let apps = apps.into_iter();
            apps.filter_map(|app| self.app(app, drawing, window, cx))
                .collect()
        };
        let others = draw(others, drawing);
        let dragged_app = draw(dragged_app, drawing);
        let focused = self.face.focused.as_ref();
        let ring = focused.and_then(|focused| drawing.ring(focused));
        let label = dragged.and_then(|(_, label)| drawing.label(label.clone(), window));
        let field = self.state.renamed.as_ref().and_then(|(id, field)| {
            let bubble = scene.content().bubble(&Place::Collection(id.clone()))?;
            drawing.name_field(bubble, field.clone())
        });
        div()
            .absolute()
            .inset_0()
            .child(mark(Mark::Glass))
            .children(bubbles)
            .children(others)
            .child(lid())
            .children(dragged_app)
            .children(ring)
            .children(label)
            .children(field)
            // The buttons of the page come next.
            .child(lid())
    }

    /// Follows the pointer everywhere, because it can leave the page without letting go.
    fn pointer_events(&self, cx: &Context<Self>) -> impl IntoElement {
        let cursor = self.face.cursor;
        let me = cx.entity();
        canvas(
            |_, _, _| (),
            move |_, (), window, _| {
                if let Some(cursor) = cursor {
                    window.set_window_cursor_style(cursor);
                }
                let moved = me.clone();
                window.on_mouse_event(move |event: &MouseMoveEvent, phase, window, cx| {
                    if phase == DispatchPhase::Capture && moved.read(cx).is_pressed() {
                        moved.update(cx, |me, cx| me.move_to(event, window, cx));
                    }
                });
                window.on_mouse_event(move |event: &MouseUpEvent, phase, window, cx| {
                    if phase == DispatchPhase::Capture
                        && event.button == MouseButton::Left
                        && me.read(cx).is_pressed()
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
        let specs = window.gpu_specs();
        self.has_waves = specs.is_none_or(|specs| !specs.is_software_emulated);
        self.arrange(window, cx);
        self.wake(window, cx);
        self.face = self.face(window);
        let (content, drawn) = {
            let stage = self.stage.borrow();
            let mut drawing = Drawing {
                stage: &stage,
                palette: self.palette,
                grid: window.scale_factor().into(),
                drawn: Vec::new(),
            };
            let content = self.draw(&mut drawing, window, cx);
            (content, drawing.drawn)
        };
        {
            let mut stage = self.stage.borrow_mut();
            stage.drawn = drawn;
            stage.is_visible = true;
        }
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
                if !me.is_pressed() {
                    me.move_to(event, window, cx);
                }
            }))
            .on_hover(cx.listener(|me, over: &bool, window, cx| {
                if !over {
                    me.leave(window, cx);
                }
            }))
            .on_modifiers_changed(
                cx.listener(|me, event: &ModifiersChangedEvent, window, cx| {
                    if me.is_dragging() {
                        let keeps = event.modifiers.control;
                        me.stage
                            .borrow_mut()
                            .point(|pointer, ground| pointer.keep(keeps, ground));
                        me.pointer_changed(window, cx);
                    }
                }),
            )
            .on_key_down(cx.listener(|me, event, window, cx| me.key(event, window, cx)))
            .child(self.pointer_events(cx))
            .child(content)
    }
}
