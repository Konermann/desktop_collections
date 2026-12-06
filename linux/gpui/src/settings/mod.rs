mod navigation;
mod preferences;
mod widgets;
mod workspace;

use crate::platform::{Connection, Diagnostics, Preferences, Setup};
use crate::style::{BOLD, Palette};
use gpui::{
    AnyElement, Context, FocusHandle, KeyDownEvent, Render, ScrollHandle, Window, div, point,
    prelude::*, px,
};
use serde_json::{Value, json};
use std::collections::{BTreeMap, BTreeSet};

use widgets::{Edit, SliderDrag, button, row};

#[derive(Clone, Copy, PartialEq, Eq)]
enum Page {
    Collections,
    Apps,
    Activity,
    General,
    Shortcuts,
    Links,
    Diagnostics,
}

impl Page {
    fn title(self) -> &'static str {
        match self {
            Self::Collections => "Desktop Collections",
            Self::Apps => "App Switcher",
            Self::Activity => "Usage Statistics",
            Self::General => "General",
            Self::Shortcuts => "Keyboard Shortcuts",
            Self::Links => "Link Routing",
            Self::Diagnostics => "Space Diagnostics",
        }
    }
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
    inspected_app: String,
    installed_apps: bool,
    app_filter: String,
    link_filter: String,
    highlights: BTreeSet<String>,
    targets: BTreeSet<String>,
    edits: BTreeMap<String, Edit>,
    open_menu: String,
    recording: String,
    manual_shortcut: String,
    preview_fit: bool,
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
            inspected_app: String::new(),
            installed_apps: false,
            app_filter: String::new(),
            link_filter: String::new(),
            highlights: BTreeSet::new(),
            targets: BTreeSet::new(),
            edits: BTreeMap::new(),
            open_menu: String::new(),
            recording: String::new(),
            manual_shortcut: String::new(),
            preview_fit: false,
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

    fn send(&self, command: Value) {
        self.bridge.send(command);
    }

    fn page(&mut self, next: Page, cx: &mut Context<Self>) {
        if self.page != next {
            self.page = next;
            self.scroll.set_offset(point(px(0.0), px(0.0)));
            self.open_menu.clear();
            self.recording.clear();
            self.manual_shortcut.clear();
            self.confirmation.clear();
            if next == Page::Diagnostics {
                self.send(json!({"cmd":"diagnostics"}));
            }
            cx.notify();
        }
    }

    fn record_key(&mut self, event: &KeyDownEvent, cx: &mut Context<Self>) {
        if self.recording.is_empty() {
            return;
        }
        let key = &event.keystroke;
        if key.key == "escape" {
            self.recording.clear();
        } else if let Some(binding) = preferences::portable_key(key) {
            let id = std::mem::take(&mut self.recording);
            self.send(json!({"cmd":"shortcut","id":id,"key":binding}));
        } else {
            self.notice =
                "Press a key with Ctrl, Meta, Alt, or Shift. Escape cancels recording.".into();
        }
        cx.stop_propagation();
        cx.notify();
    }

    fn navigation(&self, cx: &Context<Self>) -> impl IntoElement {
        let palette = self.palette;
        let groups: &[(&str, &[(Page, &str)])] = &[
            (
                "WORKSPACE",
                &[
                    (Page::Collections, "Collections"),
                    (Page::Apps, "App Switcher"),
                    (Page::Activity, "Activity"),
                ],
            ),
            (
                "PREFERENCES",
                &[
                    (Page::General, "General"),
                    (Page::Shortcuts, "Shortcuts"),
                    (Page::Links, "Link Routing"),
                ],
            ),
            ("ADVANCED", &[(Page::Diagnostics, "Space Diagnostics")]),
        ];
        div()
            .flex()
            .flex_wrap()
            .gap(px(14.0))
            .items_start()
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
                                    move |me, _, cx| me.page(page, cx),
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
    }

    fn page_body(&self, width: f32, cx: &Context<Self>) -> AnyElement {
        match self.page {
            Page::Collections => self.collections(width, cx),
            Page::Apps => self.apps(cx),
            Page::Activity => self.activity(cx),
            Page::General => self.general(width, cx),
            Page::Shortcuts => self.shortcuts(cx),
            Page::Links => self.links(cx),
            Page::Diagnostics => self.diagnostics(cx),
        }
    }
}

impl Render for Settings {
    fn render(&mut self, window: &mut Window, cx: &mut Context<Self>) -> impl IntoElement {
        let palette = self.palette;
        let width = f32::from(window.viewport_size().width);
        let margin = if width > 820.0 { 38.0 } else { 23.0 };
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
                            .child(self.page_body(width - 2.0 * margin, cx)),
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
