//! The settings window. Each page has its own file.
//!
//! The window itself is quickly drawn: the list of pages, a title, and whatever floats above the page.
//! The page, the small switcher and the bubbles are views of their own, so that a move of the pointer
//! does not have to draw everything again.
mod activity;
mod add_list;
mod animations;
mod apps;
mod bubbles;
mod collections;
mod desktops;
mod diagnostics;
mod dialog;
mod displays;
mod general;
mod geometry;
mod icons;
mod keyboard;
mod links;
mod lively;
mod menu;
mod navigation;
mod pictures;
mod popup;
mod preview;
mod questions;
mod shortcuts;
mod slider;
mod soft_values;
mod switcher;
mod text_field;
mod welcome;
mod widgets;

use crate::platform::{
    AppFieldValue, Connection, Diagnostics, Notice, OptionValue, Preferences, Setup,
    ShortcutResult, UiCommand, Welcome,
};
use crate::style::{FONT, Palette, SEMIBOLD, tooltip_box};
use activity::Activity;
use add_list::{AddList, Goal};
use animations::Animations;
use bubbles::{Bubbles, Place};
use dialog::Dialog;
use gpui::{
    Anchor, AnyElement, App, Bounds, Canvas, Context, Div, Entity, FocusHandle, Focusable,
    KeyDownEvent, Pixels, Render, Role, ScrollHandle, SharedString, StyleRefinement, Task,
    WeakEntity, Window, anchored, canvas, div, point, prelude::*, px,
};
use icons::Symbol;
use keyboard::Keyboard;
use lively::{Cover, Effects, Id, Mark, follow_pointer, mark};
use menu::Menu;
use navigation::SIDE;
use pictures::Picture;
use preview::Preview;
use slider::SliderDrag;
use std::cell::{Cell, RefCell};
use std::collections::BTreeMap;
use std::rc::Rc;
use std::time::Duration;
use text_field::{TextField, TextFieldEvent, TextFieldOptions};
use widgets::{CORNER, column, ring, symbol_button};

/// Height of the title above every page.
const HEADER: f32 = 48.0;
/// Space around the content of a page.
const INSET: f32 = 24.0;
/// The same at the left side. The list of pages has some space around it already.
const LEFT: f32 = INSET - 8.0;
/// How far a new page or message glides to its place.
const GLIDE: f32 = 8.0;

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Hash)]
pub enum Page {
    #[default]
    Collections,
    Switcher,
    Desktops,
    Shortcuts,
    Links,
    General,
    Activity,
    Diagnostics,
}

impl Page {
    /// Whether the small switcher stands above the page.
    fn has_preview(self) -> bool {
        matches!(self, Self::Collections | Self::Switcher)
    }
}

/// The picture whose options are open.
#[derive(Clone, Default, PartialEq, Eq)]
enum Open {
    #[default]
    Nothing,
    Display(String),
    App(String),
}

/// What floats above the page and points at something.
#[derive(Clone, PartialEq, Eq)]
enum Popup {
    App(String),
    Adding(Goal),
}

#[derive(Clone)]
enum FieldTarget {
    CollectionName(String),
    AppName(String),
    AppMatch(String),
    DesktopName(String),
    ShortcutText(String),
}

/// Help for the control that has the keyboard focus.
struct Tip {
    target: Bounds<Pixels>,
    text: SharedString,
}

/// The last thing that happened. Problems stay until the next message, everything else only as long as
/// it takes to read.
struct Message {
    text: SharedString,
    problem: bool,
    _vanish: Option<Task<()>>,
}

pub struct Settings {
    bridge: Connection,
    data: Preferences,
    /// Whether there was any data yet.
    received: bool,
    palette: Palette,
    theme: String,
    setup_available: bool,
    /// Whether the setup helper has answered yet.
    setup_received: bool,
    setup: Setup,
    diagnostics: Diagnostics,
    diagnostics_output: String,
    diagnostics_window: String,
    diagnostics_desktop: String,
    fixed_width_font: SharedString,
    focus: FocusHandle,
    /// The selected page in the list, which is one stop for the Tab key. The page comes next.
    list: FocusHandle,
    scroll: ScrollHandle,
    /// The next window starts with the same page.
    page: Rc<Cell<Page>>,
    /// The page comes from this many points further down, because it is further down in the list.
    comes_from: f32,
    /// Lets everything react to the pointer.
    effects: Rc<RefCell<Effects>>,
    message: Option<Message>,
    /// The number of the last message from the controller.
    last_notice: u64,
    bubbles: Entity<Bubbles>,
    /// The bubble that the small switcher shows. Choosing one never switches desktops.
    place: Option<Place>,
    shows_hidden: bool,
    /// The collection whose desktops the page Desktops shows. It never switches desktops either.
    desktops_of: String,
    /// Whether the next new collection comes from here.
    adding_collection: bool,
    renaming_collection: Option<String>,
    renaming_app: Option<String>,
    open: Open,
    /// Whether the options that were just opened still have to scroll into view.
    reveal: Rc<Cell<bool>>,
    /// What gets the focus back when the options close.
    opener: Option<FocusHandle>,
    /// The box with the options. It gets the focus first, so that Tab goes on with its content.
    options: FocusHandle,
    more_app_options: bool,
    /// The height of the options of an app, once they have been drawn.
    app_options_height: Rc<Cell<Option<f32>>>,
    fields: BTreeMap<String, Entity<TextField>>,
    /// The pictures of the questions, which remember how far they have played.
    pictures: BTreeMap<SharedString, Entity<Picture>>,
    /// The one that plays because the keyboard is on its card.
    focused_picture: Option<Entity<Picture>>,
    add_list: Option<Entity<AddList>>,
    /// What the last click has closed, so that the same click does not open it again.
    closed: Option<Popup>,
    menu: Option<Menu>,
    dialog: Option<Dialog>,
    tip: Option<Tip>,
    /// Whether the pointer still rests where it clicked. Then its help would only be in the way.
    clicked: bool,
    recording: String,
    manual_shortcut: String,
    shortcut_feedback: Option<ShortcutResult>,
    /// Whether the shortcuts of all collections have a line of their own.
    each_direct_shortcut: bool,
    drag: Option<SliderDrag>,
    /// The two handles of each slider.
    handles: [[FocusHandle; 2]; 2],
    welcome: Welcome,
    preview: Entity<Preview>,
    keyboard: Entity<Keyboard>,
    activity: Activity,
    animations: Animations,
    /// The list of pages, and the page below its title.
    sidebar: Entity<Part>,
    body: Entity<Part>,
}

/// A part of the window with a view of its own, so that it can be drawn again without the others.
struct Part {
    settings: WeakEntity<Settings>,
    draw: Draw,
}

type Draw = fn(&mut Settings, &mut Window, &mut Context<Settings>) -> AnyElement;

impl Part {
    fn new(settings: &Entity<Settings>, draw: Draw, cx: &mut Context<Settings>) -> Entity<Self> {
        cx.new(|cx| {
            cx.observe(settings, |_: &mut Self, _, cx| cx.notify())
                .detach();
            Self {
                settings: settings.downgrade(),
                draw,
            }
        })
    }
}

impl Render for Part {
    fn render(&mut self, window: &mut Window, cx: &mut Context<Self>) -> impl IntoElement {
        let draw = self.draw;
        let part = self.settings.update(cx, |me, cx| draw(me, window, cx));
        part.unwrap_or_else(|_| div().into_any_element())
    }
}

/// Puts a view in its place. It is only drawn again if it has changed, but then together with
/// everything that is embedded in it. A screen reader needs all of them in every picture.
fn embed<V: Render>(
    view: Entity<V>,
    window: &Window,
    place: impl FnOnce(StyleRefinement) -> StyleRefinement,
) -> AnyElement {
    if window.is_a11y_active() {
        put(view, place)
    } else {
        view.cached(place(StyleRefinement::default()))
            .into_any_element()
    }
}

/// The same for a view with embedded parts that change on their own. It belongs to every picture, so that
/// the parts that have not changed do not.
fn put<V: Render>(
    view: Entity<V>,
    place: impl FnOnce(StyleRefinement) -> StyleRefinement,
) -> AnyElement {
    let mut space = div();
    *space.style() = place(StyleRefinement::default());
    space.child(view).into_any_element()
}

/// The same for a part of a page that scrolls. It is only drawn while it is in sight or close to it, so
/// that the Tab key still finds its controls.
fn embed_in_sight<V: Render>(
    view: Entity<V>,
    width: f32,
    height: f32,
) -> Canvas<Option<AnyElement>> {
    const CLOSE: f32 = 300.0;
    let draw = move |area: Bounds<Pixels>, window: &mut Window, cx: &mut App| {
        let sight = window.content_mask().bounds.dilate(px(CLOSE));
        if !sight.intersects(&area) && !window.is_a11y_active() {
            return None;
        }
        let mut part = embed(view, window, |style| style.w(px(width)).h(px(height)));
        part.prepaint_as_root(area.origin, area.size.into(), window, cx);
        Some(part)
    };
    canvas(draw, |_, part, window, cx| {
        if let Some(mut part) = part {
            part.paint(window, cx);
        }
    })
    .w(px(width))
    .h(px(height))
    .flex_shrink_0()
}

/// Scrolls until a control is in sight. Returns whether it had to.
fn show(control: Bounds<Pixels>, scroll: &ScrollHandle) -> bool {
    let area = scroll.bounds();
    let space = px(18.0);
    let above = area.top() + space - control.top();
    let below = control.bottom() + space - area.bottom();
    let mut offset = scroll.offset();
    offset.y += above.max(px(0.0)) - below.max(px(0.0));
    offset.y = offset.y.clamp(-scroll.max_offset().y, px(0.0));
    let moves = offset != scroll.offset();
    if moves {
        scroll.set_offset(offset);
    }
    moves
}

/// The width of the content of a page.
fn page_width(window: &Window) -> f32 {
    f32::from(window.viewport_size().width) - SIDE - LEFT - INSET
}

impl Settings {
    pub fn new(
        bridge: Connection,
        palette: Palette,
        theme: String,
        setup_available: bool,
        page: Rc<Cell<Page>>,
        window: &mut Window,
        cx: &mut Context<Self>,
    ) -> Self {
        let focus = cx.focus_handle();
        focus.focus(window, cx);
        // A control can go away after it was used. The keys would then reach nothing.
        cx.on_focus_lost(window, |me, window, cx| {
            let around = window.focus_lost_restore_target(cx);
            around.as_ref().unwrap_or(&me.focus).focus(window, cx);
        })
        .detach();
        let effects = Rc::<RefCell<Effects>>::default();
        gpui_platform_linux::wayland_set_scene_effects(window, effects.clone());
        let me = cx.entity();
        let sidebar = Part::new(&me, Self::page_list, cx);
        let body = Part::new(&me, Self::scrolling_page, cx);
        let preview = cx.new(|cx| Preview::new(palette, theme.clone(), cx));
        let keyboard = cx.new(|cx| Keyboard::new(palette, cx));
        cx.subscribe(&keyboard, |me, _, _: &keyboard::Changed, cx| {
            // Only the list of shortcuts shows it as well.
            me.body.update(cx, |_, cx| cx.notify());
        })
        .detach();
        cx.observe_self(|me, cx| {
            if me.page.get() == Page::Shortcuts {
                me.update_keyboard(cx);
            }
        })
        .detach();
        cx.observe_window_activation(window, |me, window, cx| {
            me.follow_keys(cx);
            if window.is_window_active() && me.page.get() == Page::Activity {
                // Somebody was in other apps.
                me.send(UiCommand::RequestPast);
            }
        })
        .detach();
        let bubbles = cx.new(|cx| Bubbles::new(&me, preview.clone(), palette, window, cx));
        let floating = bubbles.read(cx).floating();
        effects.borrow_mut().set_floating(floating);
        cx.subscribe_in(&bubbles, window, |me, _, event, window, cx| {
            me.bubbles_event(event, window, cx);
        })
        .detach();
        let mut settings = Self {
            bridge,
            data: Preferences::default(),
            received: false,
            palette,
            preview,
            keyboard,
            theme,
            setup_available,
            setup_received: false,
            setup: Setup::default(),
            diagnostics: Diagnostics::default(),
            diagnostics_output: String::new(),
            diagnostics_window: String::new(),
            diagnostics_desktop: String::new(),
            fixed_width_font: SharedString::default(),
            focus,
            list: cx.focus_handle().tab_stop(true),
            scroll: ScrollHandle::new(),
            page,
            comes_from: GLIDE,
            effects,
            message: None,
            last_notice: 0,
            bubbles,
            place: None,
            shows_hidden: false,
            desktops_of: String::new(),
            adding_collection: false,
            renaming_collection: None,
            renaming_app: None,
            open: Open::Nothing,
            reveal: Rc::default(),
            opener: None,
            options: cx.focus_handle(),
            more_app_options: false,
            app_options_height: Rc::default(),
            fields: BTreeMap::new(),
            pictures: BTreeMap::new(),
            focused_picture: None,
            add_list: None,
            closed: None,
            menu: None,
            dialog: None,
            tip: None,
            clicked: false,
            recording: String::new(),
            manual_shortcut: String::new(),
            shortcut_feedback: None,
            each_direct_shortcut: false,
            drag: None,
            handles: [(); 2].map(|()| [(); 2].map(|()| cx.focus_handle().tab_stop(true))),
            welcome: Welcome::default(),
            activity: Activity::new(&me, cx),
            animations: Animations::new(&me, cx),
            sidebar,
            body,
        };
        settings.page_opened(cx);
        settings
    }

    pub fn update(&mut self, data: Preferences, window: &mut Window, cx: &mut Context<Self>) {
        let old = std::mem::replace(&mut self.data, data);
        let had_pages = std::mem::replace(&mut self.received, true) && !old.first_start;
        if !had_pages && !self.data.first_start {
            self.list.focus(window, cx);
        }
        self.keep_drag();
        self.take_animations();
        cx.set_reduce_motion(!self.data.is_animated);
        self.effects.borrow_mut().set_still(!self.data.is_animated);
        let data = &mut self.data;
        self.preview
            .update(cx, |preview, cx| preview.set_data(data, cx));
        self.take_notice(self.data.notice.clone(), cx);
        if self.page.get() == Page::Activity && !old.ready && self.data.ready {
            // Before, no app had a name.
            self.send(UiCommand::RequestPast);
        }
        self.update_collections();
        if self.data.first_start {
            // Also after a factory reset.
            self.page.set(Page::default());
            self.page_opened(cx);
        }
        self.follow_collections(&old, window, cx);
        let gone = match &self.open {
            // For example an app that has just been hidden.
            Open::App(id) => self.bubbles_state().content.app(id).is_none(),
            Open::Display(id) => !self.data.outputs.iter().any(|output| output.id == *id),
            Open::Nothing => false,
        };
        if gone {
            self.close_open(window, cx);
        }
        cx.notify();
    }

    pub fn set_appearance(&mut self, palette: Palette, theme: String, cx: &mut Context<Self>) {
        self.palette = palette;
        self.theme.clone_from(&theme);
        self.pictures.clear();
        self.preview
            .update(cx, |preview, cx| preview.set_appearance(palette, theme, cx));
        self.keyboard
            .update(cx, |keyboard, cx| keyboard.set_palette(palette, cx));
        cx.notify();
    }

    pub fn set_diagnostics(&mut self, data: Diagnostics, cx: &mut Context<Self>) {
        self.diagnostics = data;
        cx.notify();
    }

    pub fn set_setup(&mut self, setup: Setup, cx: &mut Context<Self>) {
        self.setup = setup;
        self.setup_received = true;
        cx.notify();
    }

    /// Every new state repeats the last message, so only a new number counts.
    pub fn take_notice(&mut self, notice: Notice, cx: &mut Context<Self>) {
        if std::mem::replace(&mut self.last_notice, notice.number) != notice.number {
            self.show_message(notice.text, notice.problem, cx);
        }
    }

    fn say(&mut self, text: impl Into<String>, cx: &mut Context<Self>) {
        self.show_message(text.into(), false, cx);
    }

    fn show_message(&mut self, text: String, problem: bool, cx: &mut Context<Self>) {
        let time = 4.0 + text.chars().count() as f32 / 15.0;
        let vanish = (!problem).then(|| {
            cx.spawn(async move |this, cx| {
                let time = Duration::from_secs_f32(time);
                cx.background_executor().timer(time).await;
                let _ = this.update(cx, |me: &mut Self, cx| {
                    me.message = None;
                    cx.notify();
                });
            })
        });
        self.message = (!text.is_empty()).then(|| Message {
            text: text.into(),
            problem,
            _vanish: vanish,
        });
        cx.notify();
    }

    fn send(&self, command: UiCommand) {
        self.bridge.send(command);
    }

    fn set_option(&self, key: &str, value: OptionValue) {
        self.send(UiCommand::SetOption {
            key: key.to_owned(),
            value,
        });
    }

    fn show_page(&mut self, next: Page, window: &mut Window, cx: &mut Context<Self>) {
        let last = self.page.replace(next);
        if last == next {
            return;
        }
        let is_below = next.position() > last.position();
        self.comes_from = if is_below { GLIDE } else { -GLIDE };
        self.scroll.set_offset(point(px(0.0), px(0.0)));
        self.open = Open::Nothing;
        // Nobody tells a picture that is gone that the pointer has left it.
        self.pictures.clear();
        self.focused_picture = None;
        self.recording.clear();
        self.manual_shortcut.clear();
        self.shortcut_feedback = None;
        self.each_direct_shortcut = false;
        self.renaming_collection = None;
        self.renaming_app = None;
        self.list.focus(window, cx);
        self.page_opened(cx);
        cx.notify();
    }

    fn page_opened(&mut self, cx: &mut Context<Self>) {
        let about = match self.page.get() {
            Page::Collections => {
                self.bubbles.update(cx, |bubbles, _| bubbles.restart());
                "Drag apps to where you need them. Hold Ctrl to keep an app in both places."
            }
            Page::Activity => {
                self.send(UiCommand::RequestPast);
                ""
            }
            Page::Diagnostics => {
                self.start_diagnostics(cx);
                ""
            }
            Page::Shortcuts => {
                self.keyboard.update(cx, |keyboard, cx| {
                    keyboard.forget_pointer(cx);
                    keyboard.look_at_keyboard(cx);
                });
                self.follow_keys(cx);
                ""
            }
            _ => "This is how it looks now. Point at a picture to see the difference.",
        };
        self.preview
            .update(cx, |preview, cx| preview.restart(about, cx));
        self.show_place(cx);
    }

    /// Opens the options of a picture, or closes them if they are open already.
    fn toggle_open(&mut self, next: Open, window: &mut Window, cx: &mut Context<Self>) {
        self.renaming_app = None;
        self.more_app_options = false;
        self.app_options_height.set(None);
        if self.open == next {
            self.open = Open::Nothing;
            return;
        }
        // One that lost its card under the pointer would still play.
        self.pictures.retain(|id, _| !id.starts_with("app-"));
        self.opener = window.focused(cx);
        self.reveal.set(true);
        self.open = next;
        self.options.focus(window, cx);
    }

    fn close_open(&mut self, window: &mut Window, cx: &mut Context<Self>) {
        self.open = Open::Nothing;
        self.renaming_app = None;
        let opener = self.opener.take();
        opener.as_ref().unwrap_or(&self.focus).focus(window, cx);
        cx.notify();
    }

    /// A box with the options of the picture above it.
    fn open_box(&self, name: String, options: Div, cx: &Context<Self>) -> AnyElement {
        let p = self.palette;
        let reveal = self.reveal.clone();
        let me = cx.entity();
        let place = canvas(
            move |bounds, _, cx| {
                if reveal.replace(false) {
                    let me = me.clone();
                    cx.defer(move |cx| me.update(cx, |me, cx| me.scroll_to(bounds, cx)));
                }
            },
            |_, _, _, _| {},
        );
        options
            .id("options")
            .role(Role::Group)
            .aria_label(name)
            .track_focus(&self.options)
            .focus_visible(move |style| style.shadow(ring(p.accent, 2.0)))
            .relative()
            .w_full()
            .p(px(widgets::INSET))
            .rounded(px(CORNER))
            .bg(p.card)
            .child(place.absolute().inset_0())
            .into_any_element()
    }

    /// The text field with this key. It stays the same as long as the window is open.
    #[allow(clippy::too_many_arguments)]
    fn field(
        &mut self,
        key: String,
        target: FieldTarget,
        text: &str,
        caption: impl Into<SharedString>,
        placeholder: impl Into<SharedString>,
        options: TextFieldOptions,
        window: &mut Window,
        cx: &mut Context<Self>,
    ) -> Entity<TextField> {
        let p = self.palette;
        let (caption, placeholder) = (caption.into(), placeholder.into());
        if let Some(existing) = self.fields.get(&key) {
            existing.update(cx, |field, _| {
                field.sync(text, caption, placeholder, p, window);
            });
            return existing.clone();
        }
        let is_shortcut = matches!(target, FieldTarget::ShortcutText(_));
        let created = cx.new(|cx| {
            let mut field = TextField::new(text, caption, placeholder, options, p, window, cx);
            field.set_submit_on_blur(!is_shortcut);
            field
        });
        cx.subscribe_in(&created, window, move |me, field, event, window, cx| {
            let is_done = field.read(cx).focus_handle(cx).is_focused(window);
            if is_done && matches!(target, FieldTarget::CollectionName(_)) {
                // The arrow keys go on from there.
                me.bubbles.read(cx).focus.clone().focus(window, cx);
            }
            me.handle_field_event(target.clone(), event, cx);
        })
        .detach();
        self.fields.insert(key, created.clone());
        created
    }

    fn handle_field_event(
        &mut self,
        target: FieldTarget,
        event: &TextFieldEvent,
        cx: &mut Context<Self>,
    ) {
        cx.notify();
        match (target, event) {
            (FieldTarget::CollectionName(id), event) => {
                self.renaming_collection = None;
                let TextFieldEvent::Submit(name) = event else {
                    return;
                };
                let name = name.trim();
                let mut collections = self.data.collections.iter_mut();
                let renamed = collections.find(|entry| entry.id == id && entry.name != name);
                if name.is_empty() {
                    self.show_message("A collection needs a name.".to_owned(), true, cx);
                } else if let Some(renamed) = renamed {
                    // The old name must not come back until the controller knows about it.
                    name.clone_into(&mut renamed.name);
                    self.edit_collection(&id, "name", name);
                    self.message = None;
                }
            }
            (FieldTarget::AppName(id), event) => {
                self.renaming_app = None;
                if let TextFieldEvent::Submit(name) = event {
                    self.edit_app(&id, "name", AppFieldValue::Text(name.trim().to_owned()));
                }
            }
            (FieldTarget::AppMatch(id), TextFieldEvent::Submit(value)) => {
                self.edit_app(&id, "match", AppFieldValue::Text(value.clone()));
            }
            (FieldTarget::DesktopName(id), TextFieldEvent::Submit(name)) => {
                self.send(UiCommand::RenameDesktop {
                    id,
                    name: name.trim().to_owned(),
                });
            }
            (FieldTarget::ShortcutText(id), TextFieldEvent::Submit(value)) => {
                self.shortcut_feedback = None;
                self.send(UiCommand::ChangeShortcut {
                    id,
                    key: value.clone(),
                    force: false,
                });
            }
            (FieldTarget::ShortcutText(_), TextFieldEvent::Cancel) => {
                self.manual_shortcut.clear();
                self.shortcut_feedback = None;
            }
            _ => {}
        }
    }

    fn scroll_to(&self, control: Bounds<Pixels>, cx: &mut Context<Self>) {
        // The list of pages does not scroll.
        if control.left() >= self.scroll.bounds().left() && show(control, &self.scroll) {
            cx.notify();
        }
    }

    /// Scrolls to the control that has just got the keyboard focus.
    fn scroll_to_focus(&self, control: Bounds<Pixels>, window: &Window, cx: &mut Context<Self>) {
        if !self.animations.has_focus(window, cx) {
            self.scroll_to(control, cx);
        } else if show(control, self.animations.scroll()) {
            cx.notify();
        }
    }

    fn page_key(&mut self, event: &KeyDownEvent, window: &mut Window, cx: &mut Context<Self>) {
        match event.keystroke.key.as_str() {
            "q" if event.keystroke.modifiers.control => crate::quit_app(&self.bridge, cx),
            "tab" => {
                if event.keystroke.modifiers.shift {
                    window.focus_prev(cx)
                } else {
                    window.focus_next(cx)
                }
            }
            key @ ("pageup" | "pagedown" | "home" | "end") => {
                let offset = self.scroll.offset();
                let limit = self.scroll.max_offset().y;
                let page = self.scroll.bounds().size.height * 0.76;
                let y = match key {
                    "pageup" => offset.y + page,
                    "pagedown" => offset.y - page,
                    "home" => px(0.0),
                    _ => -limit,
                };
                self.scroll
                    .set_offset(point(offset.x, y.max(-limit).min(px(0.0))));
                if self.page.get() == Page::Activity {
                    self.activity_scrolls(window, cx);
                }
                cx.notify();
            }
            // A text field takes these keys for itself.
            key @ ("z" | "y")
                if event.keystroke.modifiers.control && self.page.get() == Page::Collections =>
            {
                let again = key == "y" || event.keystroke.modifiers.shift;
                self.send(UiCommand::Undo { again });
            }
            "escape" if self.open != Open::Nothing => self.close_open(window, cx),
            "enter" if self.data.first_start && self.focus.is_focused(window) => {
                self.finish_welcome();
            }
            _ => return,
        }
        cx.stop_propagation();
    }

    /// The drawn keyboard shows the keys that are down.
    fn follow_keys(&mut self, cx: &mut Context<Self>) {
        if self.page.get() == Page::Shortcuts && self.dialog.is_none() {
            self.keyboard
                .update(cx, |keyboard, cx| keyboard.follow_keys(cx));
        }
    }

    /// Hides the help for the keyboard focus, for example because the pointer is in use again.
    fn leave_focus(&mut self, cx: &mut Context<Self>) {
        if self.tip.take().is_some() {
            cx.notify();
        }
        self.preview
            .update(cx, |preview, cx| preview.leave_focus(cx));
        if let Some(picture) = self.focused_picture.take() {
            picture.update(cx, |picture, cx| picture.focus(false, cx));
        }
    }

    fn scrolling_page(&mut self, window: &mut Window, cx: &mut Context<Self>) -> AnyElement {
        let content = match self.page.get() {
            // It has a view of its own.
            Page::Collections => div(),
            Page::Switcher => self.switcher_page(window, cx),
            Page::Desktops => self.desktops_page(window, cx),
            Page::Shortcuts => self.shortcuts_page(window, cx),
            Page::Links => self.links_page(cx),
            Page::General => self.general_page(cx),
            Page::Activity => self.activity_page(window, cx),
            Page::Diagnostics => self.diagnostics_page(cx),
        };
        div()
            .id("page")
            .role(Role::TabPanel)
            .aria_label(self.page.get().name())
            .size_full()
            .overflow_y_scroll()
            .track_scroll(&self.scroll)
            .child(content.w_full().gap(px(26.0)).p(px(INSET)).pl(px(LEFT)))
            .into_any_element()
    }

    /// The last message floats above the end of the page. A problem stays until somebody closes it.
    fn message(&self, window: &Window, cx: &Context<Self>) -> Option<AnyElement> {
        let p = self.palette;
        let message = self.message.as_ref()?;
        // The page Shortcuts shows a conflict next to its keys already.
        let shown = self.page.get() == Page::Shortcuts
            && self.data.shortcuts.iter().any(|entry| {
                !entry.conflict.is_empty() && message.text.ends_with(entry.conflict.as_str())
            });
        if shown {
            return None;
        }
        let symbol = if message.problem {
            icons::problem(p.red, 15.0).into_any_element()
        } else {
            icons::done(p.green, 15.0).into_any_element()
        };
        let line = div()
            .id("message")
            .role(Role::Status)
            .aria_label(message.text.clone())
            .occlude()
            .flex()
            .items_center()
            .gap(px(7.0))
            .px(px(14.0))
            .py(px(9.0))
            .rounded(px(17.0))
            .border_1()
            .border_color(p.line)
            .bg(p.menu)
            .text_size(px(12.0))
            .line_height(px(15.0))
            .child(symbol)
            .child(div().min_w_0().child(message.text.clone()))
            .when(message.problem, |line| {
                let close = |me: &mut Self, _, _: &mut Window, _: &mut Context<Self>| {
                    me.message = None;
                };
                let button = symbol_button("message-close", "Close", Symbol::Close, p, cx, close);
                line.child(button.my(px(-5.0)).mr(px(-8.0)))
            });
        // The page Collections has a button at each side.
        let (left, right) = if self.page.get() == Page::Collections {
            let bar = self.bubbles_bar(window);
            let (new, hidden) = (bar.new.right() as f32, bar.hidden.width as f32);
            (new + 8.0, INSET + hidden + 8.0)
        } else {
            (LEFT, INSET)
        };
        let arriving = Mark::Arriving {
            id: Id::new("message"),
            from: GLIDE,
        };
        let line = div()
            .relative()
            .min_w_0()
            .child(mark(Mark::Cover(Cover::Solid)))
            .child(mark(arriving))
            .child(line);
        let place = div()
            .absolute()
            .left(px(SIDE + left))
            .right(px(right))
            .bottom(px(16.0))
            .flex()
            .justify_center()
            .child(line);
        Some(place.into_any_element())
    }

    fn pages(&self, window: &Window, cx: &Context<Self>) -> Div {
        let p = self.palette;
        let page = self.page.get();
        let title = div()
            .id("page-title")
            .role(Role::Heading)
            .aria_label(page.name())
            .flex_shrink_0()
            .h(px(HEADER))
            .pl(px(INSET))
            .flex()
            .items_center()
            .border_b_1()
            .border_color(p.line)
            .text_size(px(15.0))
            .font_weight(SEMIBOLD)
            .child(page.name());
        let arriving = Mark::Arriving {
            id: Id::new(page.name()),
            from: self.comes_from,
        };
        let content = column()
            .relative()
            .w_full()
            .flex_1()
            .min_h_0()
            .child(mark(arriving))
            .when(page.has_preview(), |area| {
                // The picture stays in place while the options below it scroll.
                let height = preview::height(window);
                area.child(put(self.preview.clone(), |style| {
                    style.w_full().h(px(height)).flex_shrink_0()
                }))
            })
            .when(page == Page::Shortcuts, |area| {
                let height = keyboard::height(window);
                area.child(embed(self.keyboard.clone(), window, |style| {
                    style.w_full().h(px(height)).flex_shrink_0()
                }))
            })
            .when(page == Page::Activity, |area| {
                area.children(self.activity_filters(cx))
            })
            .child({
                let place = |style: StyleRefinement| style.w_full().flex_1().min_h_0();
                match page {
                    Page::Collections => self.collections_page(window, cx),
                    // Their pictures and charts move.
                    Page::Switcher | Page::Activity => put(self.body.clone(), place),
                    _ => embed(self.body.clone(), window, place),
                }
            });
        let area = column()
            .absolute()
            .left(px(SIDE))
            .right_0()
            .top_0()
            .bottom_0()
            .child(title)
            .child(content);
        div()
            .size_full()
            .child(self.navigation(window))
            .child(area)
            .children(self.message(window, cx))
    }
}

impl Render for Settings {
    fn render(&mut self, window: &mut Window, cx: &mut Context<Self>) -> impl IntoElement {
        let p = self.palette;
        let content = if !self.received {
            // For a moment only. The welcome window must not start with the pages.
            div()
        } else if self.data.first_start {
            self.welcome(cx)
        } else {
            self.pages(window, cx)
        };
        let tip = self.tip.as_ref().map(|tip| {
            anchored()
                .anchor(Anchor::TopLeft)
                .attach(tip.target, Anchor::BottomLeft)
                .offset(point(px(0.0), px(6.0)))
                .child(widgets::help_above(tooltip_box(tip.text.clone(), p)))
        });
        let animations = self.animations.view().map(|view| {
            let whole = |style: StyleRefinement| style.absolute().inset_0();
            put(view, whole)
        });
        let app_options = self.app_options(window, cx);
        let menu = self.menu(window, cx);
        let dialog = self.dialog(window, cx);
        div()
            .id("settings")
            .size_full()
            .relative()
            .track_focus(&self.focus)
            .bg(p.window)
            .text_color(p.label)
            .font_family(FONT)
            .text_size(px(13.0))
            .line_height(px(16.0))
            .capture_any_mouse_down(cx.listener(|me, _, _, _| me.closed = None))
            .capture_key_down(cx.listener(|me, event: &KeyDownEvent, _, cx| {
                me.closed = None;
                me.leave_focus(cx);
                me.follow_keys(cx);
                me.record_key(event, cx);
            }))
            .capture_key_up(cx.listener(|me, _, _, cx| me.follow_keys(cx)))
            .on_modifiers_changed(cx.listener(|me, _, _, cx| me.follow_keys(cx)))
            .on_key_down(cx.listener(|me, event, window, cx| me.page_key(event, window, cx)))
            .on_mouse_move(cx.listener(|me, _, _, cx| {
                me.clicked = false;
                me.leave_focus(cx);
            }))
            .child(follow_pointer(&self.effects))
            .child(content)
            .children(animations)
            .children(tip)
            .children(app_options)
            .children(self.add_list.clone())
            .children(menu)
            .children(dialog)
    }
}
