mod navigation;
mod preferences;
mod text_field;
mod widgets;
mod workspace;

use crate::platform::{
    AppFieldValue, Connection, Diagnostics, Preferences, Setup, ShortcutResult, UiCommand,
};
use crate::style::{BOLD, Palette};
use gpui::{
    AnyElement, Bounds, Context, Entity, FocusHandle, Focusable, KeyDownEvent, Pixels, Render,
    ScrollHandle, SharedString, Window, div, point, prelude::*, px,
};
use std::collections::{BTreeMap, BTreeSet};

use text_field::{TextField, TextFieldEvent, TextFieldOptions};
use widgets::{SliderDrag, button, row, tooltip_view};

#[derive(Clone, Copy, PartialEq, Eq)]
enum Page {
    Collections,
    Apps,
    Links,
    Shortcuts,
    General,
    Activity,
    Diagnostics,
}

impl Page {
    fn title(self) -> &'static str {
        match self {
            Self::Collections => "Desktop Collections",
            Self::Apps => "App Switcher",
            Self::Activity => "Activity",
            Self::General => "General",
            Self::Shortcuts => "Shortcuts",
            Self::Links => "Links",
            Self::Diagnostics => "Diagnostics",
        }
    }

    fn help(self) -> &'static str {
        match self {
            Self::Collections => "Create, rename, reorder, assign, and apply desktop collections.",
            Self::Apps => "Choose which apps belong to each collection.",
            Self::Links => {
                "Open links in the browser and the editor of the collection that you are in."
            }
            Self::Shortcuts => "Change the keys for the switcher and your collections.",
            Self::General => {
                "Start at login, desktops, the look of the switcher, updates and reset."
            }
            Self::Activity => "See how often you use each app, or clear these numbers.",
            Self::Diagnostics => {
                "Find out why something does not work: displays, desktops and windows."
            }
        }
    }
}

#[derive(Clone)]
pub enum FieldTarget {
    CollectionName(String),
    InlineCollectionName(String),
    AppFilter,
    AppAlias(String),
    AppMatch(String),
    ShortcutText(String),
    LinkFilter,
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
    focus: FocusHandle,
    scroll: ScrollHandle,
    page: Page,
    notice: String,
    collection: String,
    renaming_collection: Option<String>,
    inspected_app: String,
    installed_apps: bool,
    app_filter: String,
    link_filter: String,
    highlights: BTreeSet<String>,
    targets: BTreeSet<String>,
    fields: BTreeMap<String, Entity<TextField>>,
    open_menu: String,
    recording: String,
    manual_shortcut: String,
    shortcut_feedback: Option<ShortcutResult>,
    confirmation: String,
    drag: Option<SliderDrag>,
    show_direct: bool,
}

impl Settings {
    pub fn new(
        bridge: Connection,
        palette: Palette,
        theme: String,
        setup_available: bool,
        window: &mut Window,
        cx: &mut Context<Self>,
    ) -> Self {
        let focus = cx.focus_handle();
        focus.focus(window, cx);
        Self {
            bridge,
            data: Preferences::default(),
            palette,
            theme,
            setup_available,
            focus,
            setup: Setup::default(),
            diagnostics: Diagnostics::default(),
            diagnostics_output: String::new(),
            diagnostics_window: String::new(),
            diagnostics_desktop: String::new(),
            scroll: ScrollHandle::new(),
            page: Page::Collections,
            notice: String::new(),
            collection: String::new(),
            renaming_collection: None,
            inspected_app: String::new(),
            installed_apps: false,
            app_filter: String::new(),
            link_filter: String::new(),
            highlights: BTreeSet::new(),
            targets: BTreeSet::new(),
            fields: BTreeMap::new(),
            open_menu: String::new(),
            recording: String::new(),
            manual_shortcut: String::new(),
            shortcut_feedback: None,
            confirmation: String::new(),
            drag: None,
            show_direct: false,
        }
    }

    pub fn update(&mut self, data: Preferences, cx: &mut Context<Self>) {
        if !data
            .collections
            .iter()
            .any(|entry| entry.id == self.collection)
        {
            self.collection = data.active.clone();
        }
        if let Some(renaming) = &self.renaming_collection
            && !data.collections.iter().any(|entry| entry.id == *renaming)
        {
            self.renaming_collection = None;
        }
        self.notice.clone_from(&data.notice);
        self.data = data;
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

    pub fn set_shortcut_result(
        &mut self,
        result: ShortcutResult,
        window: &mut Window,
        cx: &mut Context<Self>,
    ) {
        if result.ok {
            if self.manual_shortcut == result.id {
                self.manual_shortcut.clear();
                self.focus.focus(window, cx);
            }
            self.shortcut_feedback = None;
        } else {
            let keep_open = self.manual_shortcut == result.id;
            self.shortcut_feedback = Some(result);
            if keep_open
                && let Some(field) = self
                    .fields
                    .get(&format!("shortcut-text-{}", self.manual_shortcut))
            {
                field.update(cx, |field, cx| field.focus_only(window, cx));
            }
        }
        cx.notify();
    }

    fn send(&self, command: UiCommand) {
        self.bridge.send(command);
    }

    /// The key that opens the switcher, or words for it.
    fn switcher_key(&self) -> &str {
        let shortcuts = self.data.shortcuts.iter();
        shortcuts
            .filter(|shortcut| shortcut.id == "switcher" && !shortcut.key.is_empty())
            .map(|shortcut| shortcut.key.as_str())
            .next()
            .unwrap_or("a shortcut")
    }

    fn page(&mut self, next: Page, window: &mut Window, cx: &mut Context<Self>) {
        if self.page != next {
            self.page = next;
            self.scroll.set_offset(point(px(0.0), px(0.0)));
            self.open_menu.clear();
            self.recording.clear();
            self.manual_shortcut.clear();
            self.shortcut_feedback = None;
            self.confirmation.clear();
            self.renaming_collection = None;
            // A key press comes from the button in the header, which keeps the focus.
            if !window.last_input_was_keyboard() {
                self.focus.focus(window, cx);
            }
            if next == Page::Diagnostics {
                self.send(UiCommand::RequestDiagnostics);
            }
            cx.notify();
        }
    }

    #[allow(clippy::too_many_arguments)]
    fn text_input(
        &mut self,
        key: String,
        target: FieldTarget,
        initial: &str,
        caption: &'static str,
        placeholder: &'static str,
        tooltip: Option<SharedString>,
        live: bool,
        compact: bool,
        window: &mut Window,
        cx: &mut Context<Self>,
    ) -> AnyElement {
        let p = self.palette;
        let entity = if let Some(existing) = self.fields.get(&key) {
            existing.update(cx, |field, _| {
                field.sync(initial, caption, placeholder, tooltip, p, window);
            });
            existing.clone()
        } else {
            let created = cx.new(|cx| {
                let mut field = TextField::new(
                    initial,
                    caption,
                    placeholder,
                    TextFieldOptions { live, compact },
                    p,
                    window,
                    cx,
                );
                field.sync(initial, caption, placeholder, tooltip, p, window);
                field
            });
            let event_target = target.clone();
            cx.subscribe_in(&created, window, move |me, _, event, window, cx| {
                me.handle_field_event(event_target.clone(), event, window, cx);
            })
            .detach();
            self.fields.insert(key.clone(), created.clone());
            created
        };

        let show_save = !live && !compact && entity.read(cx).is_dirty();
        let save_entity = entity.clone();
        row()
            .flex_1()
            .min_w_0()
            .child(entity)
            .when(show_save, move |el| {
                let save_entity = save_entity.clone();
                el.child(
                    button(
                        format!("save-{key}"),
                        "Save",
                        false,
                        true,
                        p,
                        cx,
                        move |_, _, cx| {
                            save_entity.update(cx, |field, cx| field.submit_now(cx));
                        },
                    )
                    .tooltip(tooltip_view("Save this field.", p))
                    .child("Save"),
                )
            })
            .into_any_element()
    }

    pub(super) fn manual_shortcut_field(
        &mut self,
        id: &str,
        current: &str,
        window: &mut Window,
        cx: &mut Context<Self>,
    ) -> Entity<TextField> {
        let key = format!("shortcut-text-{id}");
        let p = self.palette;
        let tip: SharedString =
            "Type a KDE shortcut such as Meta+Tab or Meta+Ctrl+Up, then press Enter.".into();
        if let Some(existing) = self.fields.get(&key) {
            existing.update(cx, |field, _| {
                field.set_submit_on_blur(false);
                field.sync(
                    current,
                    "Type shortcut",
                    "Meta+Tab",
                    Some(tip.clone()),
                    p,
                    window,
                );
            });
            existing.clone()
        } else {
            let created = cx.new(|cx| {
                let mut field = TextField::new(
                    current,
                    "Type shortcut",
                    "Meta+Tab",
                    TextFieldOptions::default(),
                    p,
                    window,
                    cx,
                );
                field.set_submit_on_blur(false);
                field.sync(
                    current,
                    "Type shortcut",
                    "Meta+Tab",
                    Some(tip.clone()),
                    p,
                    window,
                );
                field
            });
            let event_target = FieldTarget::ShortcutText(id.to_owned());
            cx.subscribe_in(&created, window, move |me, _, event, window, cx| {
                me.handle_field_event(event_target.clone(), event, window, cx);
            })
            .detach();
            self.fields.insert(key, created.clone());
            created
        }
    }

    pub(super) fn toggle_manual_shortcut(
        &mut self,
        id: String,
        window: &mut Window,
        cx: &mut Context<Self>,
    ) {
        self.recording.clear();
        self.shortcut_feedback = None;
        if self.manual_shortcut == id {
            self.manual_shortcut.clear();
            self.focus.focus(window, cx);
            cx.notify();
            return;
        }
        let current = self
            .data
            .shortcuts
            .iter()
            .find(|entry| entry.id == id)
            .map(|entry| entry.key.clone())
            .unwrap_or_default();
        self.manual_shortcut.clone_from(&id);
        let entity = self.manual_shortcut_field(&id, &current, window, cx);
        entity.update(cx, |field, cx| {
            field.focus_and_select_all(&current, window, cx);
        });
        cx.notify();
    }

    fn select_collection(&mut self, id: &str, cx: &mut Context<Self>) {
        self.collection = id.to_owned();
        if self.renaming_collection.as_deref() != Some(id) {
            self.renaming_collection = None;
        }
        self.open_menu.clear();
        self.confirmation.clear();
        cx.notify();
    }

    fn end_collection_rename(&mut self, id: &str, window: &mut Window, cx: &mut Context<Self>) {
        self.renaming_collection = None;
        // The field also ends when the focus moves on. Then it has to stay where it went.
        if self
            .fields
            .get(&format!("inline-rename-{id}"))
            .is_some_and(|field| field.focus_handle(cx).is_focused(window))
        {
            self.focus.focus(window, cx);
        }
        cx.notify();
    }

    fn start_collection_rename(&mut self, id: String, window: &mut Window, cx: &mut Context<Self>) {
        let Some(name) = self
            .data
            .collections
            .iter()
            .find(|entry| entry.id == id)
            .map(|entry| entry.name.clone())
        else {
            return;
        };
        self.collection.clone_from(&id);
        self.renaming_collection = Some(id.clone());
        self.open_menu.clear();
        self.confirmation.clear();
        let key = format!("inline-rename-{id}");
        let p = self.palette;
        let entity = if let Some(existing) = self.fields.get(&key) {
            existing.clone()
        } else {
            let created = cx.new(|cx| {
                TextField::new(
                    &name,
                    "Rename collection",
                    "Collection name",
                    TextFieldOptions {
                        compact: true,
                        ..Default::default()
                    },
                    p,
                    window,
                    cx,
                )
            });
            let event_target = FieldTarget::InlineCollectionName(id.clone());
            cx.subscribe_in(&created, window, move |me, _, event, window, cx| {
                me.handle_field_event(event_target.clone(), event, window, cx);
            })
            .detach();
            self.fields.insert(key, created.clone());
            created
        };
        entity.update(cx, |field, cx| {
            field.focus_and_select_all(&name, window, cx);
        });
        cx.notify();
    }

    fn handle_field_event(
        &mut self,
        target: FieldTarget,
        event: &TextFieldEvent,
        window: &mut Window,
        cx: &mut Context<Self>,
    ) {
        match (target, event) {
            (FieldTarget::AppFilter, TextFieldEvent::Change(text)) => {
                self.app_filter.clone_from(text);
                cx.notify();
            }
            (FieldTarget::LinkFilter, TextFieldEvent::Change(text)) => {
                self.link_filter.clone_from(text);
                cx.notify();
            }
            (FieldTarget::CollectionName(id), TextFieldEvent::Submit(name)) => {
                let trimmed = name.trim();
                if trimmed.is_empty() {
                    self.notice = "Collection names cannot be empty.".into();
                } else {
                    self.send(UiCommand::CollectionEdit {
                        id,
                        field: "name".to_string(),
                        value: trimmed.to_string(),
                    });
                }
                cx.notify();
            }
            (FieldTarget::InlineCollectionName(id), TextFieldEvent::Submit(name)) => {
                self.end_collection_rename(&id, window, cx);
                let trimmed = name.trim();
                let current = self
                    .data
                    .collections
                    .iter()
                    .find(|entry| entry.id == id)
                    .map(|entry| entry.name.as_str())
                    .unwrap_or("");
                if trimmed.is_empty() {
                    self.notice = "Collection names cannot be empty.".into();
                } else if trimmed != current {
                    self.send(UiCommand::CollectionEdit {
                        id,
                        field: "name".to_string(),
                        value: trimmed.to_string(),
                    });
                    self.notice = "Renamed collection.".into();
                }
            }
            (FieldTarget::InlineCollectionName(id), TextFieldEvent::Cancel) => {
                self.end_collection_rename(&id, window, cx);
            }
            (FieldTarget::AppAlias(id), TextFieldEvent::Submit(value)) => {
                self.send(UiCommand::AppEdit {
                    id,
                    field: "name".to_string(),
                    value: AppFieldValue::Text(value.clone()),
                });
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
                cx.notify();
            }
            (FieldTarget::ShortcutText(_), TextFieldEvent::Cancel) => {
                self.manual_shortcut.clear();
                self.shortcut_feedback = None;
                self.focus.focus(window, cx);
                cx.notify();
            }
            _ => {}
        }
    }

    fn record_key(&mut self, event: &KeyDownEvent, cx: &mut Context<Self>) {
        if self.recording.is_empty() {
            return;
        }
        let key = &event.keystroke;
        if key.key == "escape" && key.modifiers == gpui::Modifiers::default() {
            self.recording.clear();
            self.shortcut_feedback = None;
        } else if let Some(binding) = preferences::portable_key(key) {
            let id = std::mem::take(&mut self.recording);
            self.shortcut_feedback = None;
            self.send(UiCommand::ChangeShortcut {
                id,
                key: binding,
                force: false,
            });
        } else {
            self.shortcut_feedback = Some(ShortcutResult {
                ok: false,
                id: self.recording.clone(),
                key: String::new(),
                error:
                    "Press a key together with Meta, Ctrl, Alt, or Shift. Press Escape to cancel."
                        .into(),
                conflict_owner: String::new(),
                can_reassign: false,
            });
        }
        cx.stop_propagation();
        cx.notify();
    }

    fn scroll_to(&self, control: Bounds<Pixels>, cx: &mut Context<Self>) {
        let page = self.scroll.bounds();
        let space = px(20.0);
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

    fn navigation(&self, cx: &Context<Self>) -> impl IntoElement {
        let palette = self.palette;
        // The most important pages come first.
        let groups: &[(&str, &[(Page, &str)])] = &[
            (
                "WORKSPACE",
                &[
                    (Page::Collections, "Collections"),
                    (Page::Apps, "App Switcher"),
                    (Page::Links, "Links"),
                ],
            ),
            (
                "PREFERENCES",
                &[(Page::Shortcuts, "Shortcuts"), (Page::General, "General")],
            ),
            (
                "ADVANCED",
                &[
                    (Page::Activity, "Activity"),
                    (Page::Diagnostics, "Diagnostics"),
                ],
            ),
        ];
        div()
            .flex()
            .flex_wrap()
            .gap(px(14.0))
            .items_end()
            .px(px(20.0))
            .pt(px(16.0))
            .pb(px(10.0))
            .children(groups.iter().enumerate().map(|(index, (heading, pages))| {
                div()
                    .flex()
                    .flex_col()
                    .gap(px(4.0))
                    .flex_shrink_0()
                    .when(index > 0, |group| {
                        group.border_l_1().border_color(palette.line).pl(px(14.0))
                    })
                    .child(
                        div()
                            .text_size(px(10.0))
                            .line_height(px(12.0))
                            .text_color(palette.quiet)
                            .font_weight(BOLD)
                            .child(*heading),
                    )
                    .child(
                        row()
                            .gap(px(3.0))
                            .children(pages.iter().map(|(page, label)| {
                                let page = *page;
                                let selected = self.page == page;
                                button(
                                    format!("nav-{label}"),
                                    *label,
                                    selected,
                                    true,
                                    palette,
                                    cx,
                                    move |me, window, cx| me.page(page, window, cx),
                                )
                                .bg(if selected {
                                    palette.accent
                                } else {
                                    palette.surface
                                })
                                .h(px(30.0))
                                .px(px(8.0))
                                .role(gpui::Role::Tab)
                                .aria_selected(selected)
                                .tooltip(tooltip_view(page.help(), palette))
                                .child(navigation::icon(
                                    page,
                                    if selected {
                                        gpui::rgb(0xffffff)
                                    } else {
                                        palette.dim
                                    },
                                ))
                                .child(*label)
                            })),
                    )
            }))
            .child(
                div().ml_auto().flex().items_center().child(
                    button(
                        "nav-quit",
                        "Quit Desktop Collections",
                        false,
                        true,
                        palette,
                        cx,
                        |me, _, cx| crate::quit_app(&me.bridge, cx),
                    )
                    .bg(palette.surface)
                    .border_color(palette.line)
                    .h(px(30.0))
                    .px(px(10.0))
                    .text_color(palette.dim)
                    .hover(move |style| {
                        style
                            .bg(palette.red.alpha(0.16))
                            .border_color(palette.red.alpha(0.6))
                            .text_color(palette.red)
                    })
                    .tooltip(tooltip_view(
                        "Quit Desktop Collections completely (Ctrl+Q). Closing the window only hides Settings while keeping the switcher running.",
                        palette,
                    ))
                    .child("⏻  Quit"),
                ),
            )
    }

    fn page_body(&mut self, width: f32, window: &mut Window, cx: &mut Context<Self>) -> AnyElement {
        match self.page {
            Page::Collections => self.collections(width, window, cx),
            Page::Apps => self.apps(window, cx),
            Page::Activity => self.activity(cx),
            Page::General => self.general(width, cx),
            Page::Shortcuts => self.shortcuts(window, cx),
            Page::Links => self.links(window, cx),
            Page::Diagnostics => self.diagnostics(cx),
        }
    }
}

impl Render for Settings {
    fn render(&mut self, window: &mut Window, cx: &mut Context<Self>) -> impl IntoElement {
        let palette = self.palette;
        let width = f32::from(window.viewport_size().width);
        let margin = if width > 820.0 { 38.0 } else { 23.0 };
        let body = self.page_body(width - 2.0 * margin, window, cx);
        div()
            .id("settings")
            .size_full()
            .flex()
            .flex_col()
            .track_focus(&self.focus)
            .bg(palette.surface)
            .text_color(palette.text)
            .font_family("Inter")
            .text_size(px(12.5))
            .line_height(px(17.0))
            .capture_key_down(
                cx.listener(|me, event: &KeyDownEvent, _, cx| me.record_key(event, cx)),
            )
            .on_key_down(cx.listener(|me, event: &KeyDownEvent, window, cx| {
                match event.keystroke.key.as_str() {
                    "q" if event.keystroke.modifiers.control => {
                        crate::quit_app(&me.bridge, cx);
                        cx.stop_propagation();
                    }
                    "tab" => {
                        if event.keystroke.modifiers.shift {
                            window.focus_prev(cx)
                        } else {
                            window.focus_next(cx)
                        }
                        cx.stop_propagation();
                    }
                    key @ ("pageup" | "pagedown" | "home" | "end") => {
                        let offset = me.scroll.offset();
                        let limit = me.scroll.max_offset().y;
                        let page = me.scroll.bounds().size.height * 0.76;
                        let y = match key {
                            "pageup" => offset.y + page,
                            "pagedown" => offset.y - page,
                            "home" => px(0.0),
                            _ => -limit,
                        };
                        me.scroll
                            .set_offset(point(offset.x, y.max(-limit).min(px(0.0))));
                        cx.stop_propagation();
                        cx.notify();
                    }
                    "escape" if !me.open_menu.is_empty() || !me.confirmation.is_empty() => {
                        me.open_menu.clear();
                        me.confirmation.clear();
                        cx.stop_propagation();
                        cx.notify();
                    }
                    _ => {}
                }
            }))
            .child(self.navigation(cx))
            .child(
                div()
                    .id("settings-page")
                    .flex_1()
                    .min_h(px(0.0))
                    .overflow_y_scroll()
                    .track_scroll(&self.scroll)
                    .child(
                        div()
                            .flex()
                            .flex_col()
                            .gap(px(11.0))
                            .px(px(margin))
                            .pt(px(16.0))
                            .pb(px(32.0))
                            .child(
                                div()
                                    .font_weight(BOLD)
                                    .text_size(px(15.0))
                                    .line_height(px(19.0))
                                    .child(self.page.title()),
                            )
                            .child(body),
                    ),
            )
            .when(!self.notice.is_empty(), |element| {
                element.child(
                    div()
                        .px(px(margin))
                        .py(px(8.0))
                        .border_t_1()
                        .border_color(palette.line)
                        .text_color(palette.dim)
                        .child(self.notice.clone()),
                )
            })
    }
}
