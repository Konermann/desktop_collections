//! The settings window. Each page has its own file.
//!
//! The window itself is quickly drawn: the list of pages, a title, and whatever floats above the page.
//! The page and the small switcher are views of their own, so that a move of the pointer does not have
//! to draw everything again.
mod activity;
mod add_list;
mod apps;
mod collections;
mod diagnostics;
mod dialog;
mod displays;
mod general;
mod icons;
mod links;
mod menu;
mod navigation;
mod preview;
mod shortcuts;
mod slider;
mod switcher;
mod text_field;
mod welcome;
mod widgets;

use crate::platform::{
    AppFieldValue, Connection, Diagnostics, Notice, OptionValue, Preferences, Setup,
    ShortcutResult, UiCommand, Welcome,
};
use crate::style::{FONT, Palette, SEMIBOLD, tooltip_box};
use add_list::AddList;
use apps::Place;
use dialog::Dialog;
use gpui::{
    Anchor, AnyElement, Bounds, Context, Div, Entity, FocusHandle, KeyDownEvent, Pixels, Render,
    Role, ScrollHandle, SharedString, StyleRefinement, Task, WeakEntity, Window, anchored, canvas,
    div, point, prelude::*, px,
};
use menu::Menu;
use navigation::SIDE;
use preview::Preview;
use slider::SliderDrag;
use std::cell::Cell;
use std::collections::BTreeMap;
use std::rc::Rc;
use std::time::Duration;
use text_field::{TextField, TextFieldEvent, TextFieldOptions};
use widgets::{CORNER, HelpLine, column, note, ring};

/// Height of the title above every page.
const HEADER: f32 = 48.0;
/// Space around the content of a page.
const INSET: f32 = 24.0;
/// The same at the left side. The list of pages has some space around it already.
const LEFT: f32 = INSET - 8.0;

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum Page {
    #[default]
    Collections,
    Switcher,
    Shortcuts,
    Links,
    General,
    Activity,
    Diagnostics,
}

/// The picture whose options are open.
#[derive(Clone, Default, PartialEq, Eq)]
enum Open {
    #[default]
    Nothing,
    Display(String),
    App(Place, String),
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
struct Bubble {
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
    message: Option<Message>,
    /// The number of the last message from the controller.
    last_notice: u64,
    /// The card that is selected on the page Collections.
    collection: String,
    /// Whether the next new collection comes from the button here.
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
    fields: BTreeMap<String, Entity<TextField>>,
    add_list: Option<Entity<AddList>>,
    menu: Option<Menu>,
    dialog: Option<Dialog>,
    bubble: Option<Bubble>,
    help: HelpLine,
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
    body: Entity<Body>,
}

/// The page below the title.
struct Body {
    settings: WeakEntity<Settings>,
}

impl Render for Body {
    fn render(&mut self, window: &mut Window, cx: &mut Context<Self>) -> impl IntoElement {
        let page = self
            .settings
            .update(cx, |me, cx| me.scrolling_page(window, cx));
        page.unwrap_or_else(|_| div().into_any_element())
    }
}

/// Puts a view in its place. It is only drawn again if it has changed. A screen reader needs all of
/// them in every picture.
fn embed<V: Render>(
    view: Entity<V>,
    window: &Window,
    place: impl FnOnce(StyleRefinement) -> StyleRefinement,
) -> AnyElement {
    let style = place(StyleRefinement::default());
    if window.is_a11y_active() {
        let mut space = div();
        *space.style() = style;
        space.child(view).into_any_element()
    } else {
        view.cached(style).into_any_element()
    }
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
        let me = cx.entity();
        let body = cx.new(|cx| {
            cx.observe(&me, |_: &mut Body, _, cx| cx.notify()).detach();
            Body {
                settings: me.downgrade(),
            }
        });
        let mut settings = Self {
            bridge,
            data: Preferences::default(),
            received: false,
            palette,
            preview: cx.new(|cx| Preview::new(palette, theme.clone(), cx)),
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
            message: None,
            last_notice: 0,
            collection: String::new(),
            adding_collection: false,
            renaming_collection: None,
            renaming_app: None,
            open: Open::Nothing,
            reveal: Rc::default(),
            opener: None,
            options: cx.focus_handle(),
            more_app_options: false,
            fields: BTreeMap::new(),
            add_list: None,
            menu: None,
            dialog: None,
            bubble: None,
            help: HelpLine::default(),
            clicked: false,
            recording: String::new(),
            manual_shortcut: String::new(),
            shortcut_feedback: None,
            each_direct_shortcut: false,
            drag: None,
            handles: [(); 2].map(|()| [(); 2].map(|()| cx.focus_handle().tab_stop(true))),
            welcome: Welcome::default(),
            body,
        };
        if settings.page.get() == Page::Diagnostics {
            settings.start_diagnostics(cx);
        }
        settings
    }

    pub fn update(&mut self, data: Preferences, window: &mut Window, cx: &mut Context<Self>) {
        let old = std::mem::replace(&mut self.data, data);
        let had_pages = std::mem::replace(&mut self.received, true) && !old.first_start;
        if !had_pages && !self.data.first_start {
            self.list.focus(window, cx);
        }
        self.keep_drag();
        let data = &mut self.data;
        self.preview
            .update(cx, |preview, cx| preview.set_data(data, cx));
        self.take_notice(self.data.notice.clone(), cx);
        if self.data.first_start {
            // Also after a factory reset.
            self.page.set(Page::default());
        }
        let is_known = |id: &str| old.collections.iter().any(|entry| entry.id == id);
        let new = self.data.collections.iter().find(|new| !is_known(&new.id));
        if let Some(new) = new.filter(|_| self.adding_collection) {
            let id = new.id.clone();
            self.adding_collection = false;
            self.select_collection(&id, cx);
            self.start_collection_rename(id, window, cx);
        }
        if self.selected_collection().is_none() {
            let shown = [&self.data.visible, &self.data.active];
            let shown = shown.into_iter().find(|id| !id.is_empty());
            let id = shown.cloned().unwrap_or_default();
            self.select_collection(&id, cx);
        }
        let gone = match &self.open {
            Open::App(_, id) => !self.data.apps.iter().any(|app| app.id == *id),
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
        self.preview
            .update(cx, |preview, cx| preview.set_appearance(palette, theme, cx));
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
        if self.page.replace(next) == next {
            return;
        }
        self.scroll.set_offset(point(px(0.0), px(0.0)));
        self.open = Open::Nothing;
        self.help = HelpLine::default();
        self.recording.clear();
        self.manual_shortcut.clear();
        self.shortcut_feedback = None;
        self.each_direct_shortcut = false;
        self.renaming_collection = None;
        self.renaming_app = None;
        self.list.focus(window, cx);
        if next == Page::Diagnostics {
            self.start_diagnostics(cx);
        }
        cx.notify();
    }

    /// Opens the options of a picture, or closes them if they are open already.
    fn toggle_open(&mut self, next: Open, window: &mut Window, cx: &mut Context<Self>) {
        self.renaming_app = None;
        self.more_app_options = false;
        self.help = HelpLine::default();
        if self.open == next {
            self.open = Open::Nothing;
            return;
        }
        self.opener = window.focused(cx);
        self.reveal.set(true);
        self.open = next;
        self.options.focus(window, cx);
    }

    fn close_open(&mut self, window: &mut Window, cx: &mut Context<Self>) {
        self.open = Open::Nothing;
        self.renaming_app = None;
        self.help = HelpLine::default();
        let opener = self.opener.take();
        opener.as_ref().unwrap_or(&self.focus).focus(window, cx);
        cx.notify();
    }

    /// A box with the options of the picture above it. Its last line explains what the pointer or the
    /// keyboard is on.
    fn open_box(
        &self,
        name: String,
        options: Div,
        standard: Option<String>,
        cx: &Context<Self>,
    ) -> AnyElement {
        let p = self.palette;
        let reveal = self.reveal.clone();
        let me = cx.entity();
        let help = standard.map(|standard| self.help.text().unwrap_or(standard.into()));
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
            .children(help.map(|help| note(help, p)))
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
        cx.subscribe(&created, move |me, _, event, cx| {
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
                let mut collections = self.data.collections.iter();
                if name.is_empty() {
                    self.show_message("A collection needs a name.".to_owned(), true, cx);
                } else if collections.any(|entry| entry.id == id && entry.name != name) {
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
        let page = self.scroll.bounds();
        // The list of pages does not scroll.
        if control.left() < page.left() {
            return;
        }
        let space = px(18.0);
        let above = page.top() + space - control.top();
        let below = control.bottom() + space - page.bottom();
        let mut offset = self.scroll.offset();
        offset.y += above.max(px(0.0)) - below.max(px(0.0));
        offset.y = offset.y.clamp(-self.scroll.max_offset().y, px(0.0));
        if offset != self.scroll.offset() {
            self.scroll.set_offset(offset);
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
                cx.notify();
            }
            "escape" if self.open != Open::Nothing => self.close_open(window, cx),
            "enter" if self.data.first_start && self.focus.is_focused(window) => {
                self.finish_welcome();
            }
            _ => return,
        }
        cx.stop_propagation();
    }

    /// Hides the help for the keyboard focus, for example because the pointer is in use again.
    fn leave_focus(&mut self, cx: &mut Context<Self>) {
        if self.bubble.take().is_some() | self.help.focused.take().is_some() {
            cx.notify();
        }
        self.preview
            .update(cx, |preview, cx| preview.leave_focus(cx));
    }

    fn scrolling_page(&mut self, window: &mut Window, cx: &mut Context<Self>) -> AnyElement {
        let width = page_width(window);
        let content = match self.page.get() {
            Page::Collections => self.collections_page(width, window, cx),
            Page::Switcher => self.switcher_page(window, cx),
            Page::Shortcuts => self.shortcuts_page(window, cx),
            Page::Links => self.links_page(cx),
            Page::General => self.general_page(cx),
            Page::Activity => self.activity_page(cx),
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

    /// The last message floats above the end of the page.
    fn message(&self) -> Option<AnyElement> {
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
            .child(div().min_w_0().child(message.text.clone()));
        let place = div()
            .absolute()
            .left(px(SIDE + LEFT))
            .right(px(INSET))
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
        let area = column()
            .absolute()
            .left(px(SIDE))
            .right_0()
            .top_0()
            .bottom_0()
            .child(title)
            .when(page == Page::Switcher, |area| {
                // The picture stays in place while the options below it scroll.
                area.child(self.preview.clone())
            })
            .child(embed(self.body.clone(), window, |style| {
                style.w_full().flex_1().min_h_0()
            }));
        div()
            .size_full()
            .child(self.navigation(cx))
            .child(area)
            .children(self.message())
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
        let bubble = self.bubble.as_ref().map(|bubble| {
            anchored()
                .anchor(Anchor::TopLeft)
                .attach(bubble.target, Anchor::BottomLeft)
                .offset(point(px(0.0), px(6.0)))
                .child(tooltip_box(bubble.text.clone(), p))
        });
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
            .capture_key_down(cx.listener(|me, event: &KeyDownEvent, _, cx| {
                me.leave_focus(cx);
                me.record_key(event, cx);
            }))
            .on_key_down(cx.listener(|me, event, window, cx| me.page_key(event, window, cx)))
            .on_mouse_move(cx.listener(|me, _, _, cx| {
                me.clicked = false;
                me.leave_focus(cx);
            }))
            .child(content)
            .children(bubble)
            .children(self.add_list.clone())
            .children(menu)
            .children(dialog)
    }
}
