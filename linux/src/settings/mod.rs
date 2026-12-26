//! The settings window. Each page has its own file.
//!
//! All pages follow one pattern: a click on a picture opens its options right below it, and another
//! click closes them.
mod activity;
mod apps;
mod collections;
mod diagnostics;
mod displays;
mod general;
mod icons;
mod links;
mod menu;
mod navigation;
mod shortcuts;
mod switcher;
mod text_field;
mod widgets;

use crate::platform::{
    AppFieldValue, Connection, Diagnostics, Preferences, Setup, ShortcutResult, UiCommand,
};
use crate::style::{Palette, tooltip_box};
use apps::Place;
use gpui::{
    Anchor, AnyElement, Bounds, Context, Div, Entity, FocusHandle, KeyDownEvent, Pixels, Render,
    Role, ScrollHandle, SharedString, UniformListScrollHandle, Window, anchored, canvas, div,
    point, prelude::*, px,
};
use menu::Menu;
use std::cell::Cell;
use std::collections::BTreeMap;
use std::rc::Rc;
use switcher::Effects;
use text_field::{TextField, TextFieldEvent, TextFieldOptions};
use widgets::{SliderDrag, column};

/// Wider lines are hard to read.
const PAGE_WIDTH: f32 = 780.0;

#[derive(Clone, Copy, Default, PartialEq, Eq)]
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
    /// The list of all apps.
    Add(Place),
}

#[derive(Clone)]
enum FieldTarget {
    CollectionName(String),
    AppSearch,
    AppName(String),
    AppMatch(String),
    ShortcutText(String),
}

/// Help for the control that has the keyboard focus.
struct Bubble {
    target: Bounds<Pixels>,
    text: SharedString,
}

pub struct Settings {
    bridge: Connection,
    data: Preferences,
    palette: Palette,
    theme: String,
    setup_available: bool,
    setup: Setup,
    diagnostics: Diagnostics,
    diagnostics_output: String,
    diagnostics_window: String,
    diagnostics_desktop: String,
    fixed_width_font: SharedString,
    focus: FocusHandle,
    scroll: ScrollHandle,
    /// The next window starts with the same page.
    page: Rc<Cell<Page>>,
    notice: String,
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
    app_search: String,
    /// The line in the list of all apps that Enter chooses.
    candidate: usize,
    candidates: UniformListScrollHandle,
    more_app_options: bool,
    fields: BTreeMap<String, Entity<TextField>>,
    menu: Option<Menu>,
    bubble: Option<Bubble>,
    /// Whether the pointer still rests where it clicked. Then its help would only be in the way.
    clicked: bool,
    effects: Effects,
    recording: String,
    manual_shortcut: String,
    shortcut_feedback: Option<ShortcutResult>,
    show_direct: bool,
    confirmation: String,
    drag: Option<SliderDrag>,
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
        let mut settings = Self {
            bridge,
            data: Preferences::default(),
            palette,
            theme,
            setup_available,
            setup: Setup::default(),
            diagnostics: Diagnostics::default(),
            diagnostics_output: String::new(),
            diagnostics_window: String::new(),
            diagnostics_desktop: String::new(),
            fixed_width_font: SharedString::default(),
            focus,
            scroll: ScrollHandle::new(),
            page,
            notice: String::new(),
            collection: String::new(),
            adding_collection: false,
            renaming_collection: None,
            renaming_app: None,
            open: Open::Nothing,
            reveal: Rc::default(),
            opener: None,
            options: cx.focus_handle(),
            app_search: String::new(),
            candidate: 0,
            candidates: UniformListScrollHandle::new(),
            more_app_options: false,
            fields: BTreeMap::new(),
            menu: None,
            bubble: None,
            clicked: false,
            effects: Effects::default(),
            recording: String::new(),
            manual_shortcut: String::new(),
            shortcut_feedback: None,
            show_direct: false,
            confirmation: String::new(),
            drag: None,
        };
        if settings.page.get() == Page::Diagnostics {
            settings.start_diagnostics(cx);
        }
        settings
    }

    pub fn update(&mut self, data: Preferences, window: &mut Window, cx: &mut Context<Self>) {
        let old = std::mem::replace(&mut self.data, data);
        self.notice.clone_from(&self.data.notice);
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
            Open::Nothing | Open::Add(_) => false,
        };
        if gone {
            self.close_open(window, cx);
        }
        cx.notify();
    }

    pub fn set_appearance(&mut self, palette: Palette, theme: String, cx: &mut Context<Self>) {
        self.palette = palette;
        self.theme = theme;
        cx.notify();
    }

    pub fn set_diagnostics(&mut self, data: Diagnostics, cx: &mut Context<Self>) {
        self.diagnostics = data;
        cx.notify();
    }

    pub fn set_setup(&mut self, setup: Setup, cx: &mut Context<Self>) {
        self.setup = setup;
        cx.notify();
    }

    pub fn set_notice(&mut self, notice: String, cx: &mut Context<Self>) {
        self.notice = notice;
        cx.notify();
    }

    /// The line at the bottom. The page Shortcuts shows a conflict next to its keys already.
    fn last_line(&self) -> Option<String> {
        let shown = self.page.get() == Page::Shortcuts
            && self.data.shortcuts.iter().any(|entry| {
                !entry.conflict.is_empty() && self.notice.ends_with(entry.conflict.as_str())
            });
        (!shown && !self.notice.is_empty()).then(|| self.notice.clone())
    }

    fn send(&self, command: UiCommand) {
        self.bridge.send(command);
    }

    fn show_page(&mut self, next: Page, window: &mut Window, cx: &mut Context<Self>) {
        if self.page.replace(next) == next {
            return;
        }
        self.scroll.set_offset(point(px(0.0), px(0.0)));
        self.open = Open::Nothing;
        self.effects = Effects::default();
        self.recording.clear();
        self.manual_shortcut.clear();
        self.shortcut_feedback = None;
        self.confirmation.clear();
        self.renaming_collection = None;
        self.renaming_app = None;
        // A key press comes from the list of pages, which keeps the focus.
        if !window.last_input_was_keyboard() {
            self.focus.focus(window, cx);
        }
        if next == Page::Diagnostics {
            self.start_diagnostics(cx);
        }
        cx.notify();
    }

    /// Opens the options of a picture, or closes them if they are open already.
    fn toggle_open(&mut self, next: Open, window: &mut Window, cx: &mut Context<Self>) {
        self.confirmation.clear();
        self.renaming_app = None;
        self.more_app_options = false;
        if self.open == next {
            self.open = Open::Nothing;
            return;
        }
        self.opener = window.focused(cx);
        self.reveal.set(true);
        let search = matches!(next, Open::Add(_));
        self.open = next;
        if search {
            self.start_app_search(window, cx);
        } else {
            self.options.focus(window, cx);
        }
    }

    fn close_open(&mut self, window: &mut Window, cx: &mut Context<Self>) {
        self.open = Open::Nothing;
        self.renaming_app = None;
        let opener = self.opener.take();
        opener.as_ref().unwrap_or(&self.focus).focus(window, cx);
        cx.notify();
    }

    /// A box around the options of a picture. `middle` is the place of the picture above it.
    fn open_box(&self, name: String, middle: f32, options: Div, cx: &Context<Self>) -> AnyElement {
        let p = self.palette;
        let reveal = self.reveal.clone();
        let me = cx.entity();
        div()
            .relative()
            .w_full()
            .child(
                options
                    .id("options")
                    .role(Role::Group)
                    .aria_label(name)
                    .track_focus(&self.options)
                    .w_full()
                    .rounded(px(10.0))
                    .border_1()
                    .border_color(p.line)
                    .focus_visible(move |style| style.border_color(p.blue))
                    .bg(p.card),
            )
            .child(
                canvas(
                    move |bounds, _, cx| {
                        if reveal.replace(false) {
                            let me = me.clone();
                            cx.defer(move |cx| me.update(cx, |me, cx| me.scroll_to(bounds, cx)));
                        }
                    },
                    |_, _, _, _| {},
                )
                .absolute()
                .inset_0(),
            )
            .child(widgets::notch(middle, p))
            .into_any_element()
    }

    /// The text field with this key. It stays the same as long as the window is open.
    #[allow(clippy::too_many_arguments)]
    fn field(
        &mut self,
        key: String,
        target: FieldTarget,
        text: &str,
        caption: &'static str,
        placeholder: &'static str,
        options: TextFieldOptions,
        window: &mut Window,
        cx: &mut Context<Self>,
    ) -> Entity<TextField> {
        let p = self.palette;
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
            (FieldTarget::AppSearch, TextFieldEvent::Change(text)) => {
                self.app_search.clone_from(text);
                self.candidate = 0;
                self.candidates.scroll_to_item(0, gpui::ScrollStrategy::Top);
            }
            (FieldTarget::CollectionName(id), event) => {
                self.renaming_collection = None;
                let TextFieldEvent::Submit(name) = event else {
                    return;
                };
                let name = name.trim();
                let mut collections = self.data.collections.iter();
                if name.is_empty() {
                    self.notice = "A collection needs a name.".into();
                } else if collections.any(|entry| entry.id == id && entry.name != name) {
                    self.send(UiCommand::CollectionEdit {
                        id,
                        field: "name".to_string(),
                        value: name.to_string(),
                    });
                }
            }
            (FieldTarget::AppName(id), event) => {
                self.renaming_app = None;
                if let TextFieldEvent::Submit(name) = event {
                    self.send(UiCommand::AppEdit {
                        id,
                        field: "name".to_string(),
                        value: AppFieldValue::Text(name.trim().to_string()),
                    });
                }
            }
            (FieldTarget::AppMatch(id), TextFieldEvent::Submit(value)) => {
                self.send(UiCommand::AppEdit {
                    id,
                    field: "match".to_string(),
                    value: AppFieldValue::Text(value.clone()),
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
        if control.right() <= page.left() {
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
            "escape" if !self.confirmation.is_empty() => {
                self.confirmation.clear();
                cx.notify();
            }
            "escape" if self.open != Open::Nothing => self.close_open(window, cx),
            _ => return,
        }
        cx.stop_propagation();
    }

    fn page_body(&mut self, width: f32, window: &mut Window, cx: &mut Context<Self>) -> AnyElement {
        match self.page.get() {
            Page::Collections => self.collections_page(width, window, cx),
            Page::Switcher => self.switcher_page(width, window, cx),
            Page::Shortcuts => self.shortcuts_page(window, cx),
            Page::Links => self.links_page(window, cx),
            Page::General => self.general_page(cx),
            Page::Activity => self.activity_page(cx),
            Page::Diagnostics => self.diagnostics_page(cx),
        }
    }
}

impl Render for Settings {
    fn render(&mut self, window: &mut Window, cx: &mut Context<Self>) -> impl IntoElement {
        let p = self.palette;
        let size = window.viewport_size();
        let side = navigation::width(f32::from(size.width));
        let page = f32::from(size.width) - side;
        let margin = if page > 640.0 { 28.0 } else { 20.0 };
        let width = (page - 2.0 * margin).min(PAGE_WIDTH).floor();
        let header = (self.page.get() == Page::Switcher).then(|| {
            // The picture stays in place while the options below it scroll.
            self.preview(width, f32::from(size.height))
        });
        let top = if header.is_some() { 10.0 } else { 20.0 };
        let body = self.page_body(width, window, cx);
        let menu = self.menu(window, cx);
        let bubble = self.bubble.as_ref().map(|bubble| {
            anchored()
                .anchor(Anchor::TopLeft)
                .attach(bubble.target, Anchor::BottomLeft)
                .offset(point(px(0.0), px(6.0)))
                .child(tooltip_box(bubble.text.clone(), p))
        });
        let centered = |content: AnyElement| {
            div()
                .w_full()
                .flex()
                .justify_center()
                .child(div().w(px(width)).child(content))
        };
        div()
            .id("settings")
            .size_full()
            .relative()
            .flex()
            .track_focus(&self.focus)
            .bg(p.surface)
            .text_color(p.text)
            .font_family("Inter")
            .text_size(px(13.0))
            .line_height(px(18.0))
            .capture_key_down(cx.listener(|me, event: &KeyDownEvent, _, cx| {
                if me.bubble.take().is_some() | me.effects.leave_focus() {
                    cx.notify();
                }
                me.record_key(event, cx);
            }))
            .on_key_down(cx.listener(|me, event, window, cx| me.page_key(event, window, cx)))
            .on_mouse_move(cx.listener(|me, _, _, cx| {
                me.clicked = false;
                if me.bubble.take().is_some() | me.effects.leave_focus() {
                    cx.notify();
                }
            }))
            .child(self.navigation(side, cx))
            .child(
                column()
                    .flex_1()
                    .min_w_0()
                    .h_full()
                    .when_some(header, |element, header| {
                        let scrolled = self.scroll.offset().y < px(0.0);
                        element.child(
                            centered(header)
                                .flex_shrink_0()
                                .pt(px(20.0))
                                .pb(px(9.0))
                                .border_b_1()
                                .border_color(if scrolled { p.line } else { widgets::clear() }),
                        )
                    })
                    .child(
                        div()
                            .id("page")
                            .role(Role::TabPanel)
                            .aria_label(self.page.get().name())
                            .flex_1()
                            .min_h(px(0.0))
                            .overflow_y_scroll()
                            .track_scroll(&self.scroll)
                            .child(centered(body).pt(px(top)).pb(px(32.0))),
                    )
                    .when_some(self.last_line(), |element, line| {
                        element.child(
                            div()
                                .id("notice")
                                .role(Role::Status)
                                .aria_label(line.clone())
                                .flex_shrink_0()
                                .px(px(margin))
                                .py(px(8.0))
                                .border_t_1()
                                .border_color(p.line)
                                .text_size(px(12.0))
                                .text_color(p.dim)
                                .child(line),
                        )
                    }),
            )
            .children(bubble)
            .children(menu)
    }
}
