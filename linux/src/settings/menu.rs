//! The menu that floats above the page: the choices of a button, or actions that are rarely needed.
use super::Settings;
use super::icons::{Symbol, symbol};
use super::lively::{Cover, Mark, mark};
use super::widgets::app_icon;
use crate::platform::Application;
use crate::style::shadow;
use gpui::{
    Anchor, AnyElement, Bounds, Context, FocusHandle, KeyDownEvent, Pixels, Role, ScrollHandle,
    SharedString, Size, Window, anchored, div, point, prelude::*, px, rgb,
};
use std::rc::Rc;

pub type Action = Rc<dyn Fn(&mut Settings, &mut Window, &mut Context<Settings>)>;

pub struct MenuItem {
    label: SharedString,
    /// Its picture stands before the label.
    app: Option<Application>,
    enabled: bool,
    /// Whether it is the current choice. Without a value the menu offers actions.
    checked: Option<bool>,
    /// A line above the item.
    separated: bool,
    /// Red like all buttons for something that cannot be undone.
    warning: bool,
    act: Action,
}

impl MenuItem {
    pub fn new(
        label: impl Into<SharedString>,
        act: impl Fn(&mut Settings, &mut Window, &mut Context<Settings>) + 'static,
    ) -> Self {
        Self {
            label: label.into(),
            app: None,
            enabled: true,
            checked: None,
            separated: false,
            warning: false,
            act: Rc::new(act),
        }
    }

    pub fn with_app(self, app: Option<Application>) -> Self {
        Self { app, ..self }
    }

    pub fn enabled(self, enabled: bool) -> Self {
        Self { enabled, ..self }
    }

    pub fn checked(self, on: bool) -> Self {
        Self {
            checked: Some(on),
            ..self
        }
    }

    pub fn separated(self) -> Self {
        Self {
            separated: true,
            ..self
        }
    }

    pub fn warning(self) -> Self {
        Self {
            warning: true,
            ..self
        }
    }
}

pub struct Menu {
    /// The control that opened it.
    pub id: String,
    label: SharedString,
    target: Bounds<Pixels>,
    items: Vec<MenuItem>,
    current: Option<usize>,
    focus: FocusHandle,
    /// What gets the focus back.
    opener: Option<FocusHandle>,
    scroll: ScrollHandle,
    viewport: Size<Pixels>,
}

impl Settings {
    /// Opens a menu below `target`, or closes it if this control has opened it.
    pub fn open_menu(
        &mut self,
        id: impl Into<String>,
        label: impl Into<SharedString>,
        target: Bounds<Pixels>,
        items: Vec<MenuItem>,
        window: &mut Window,
        cx: &mut Context<Self>,
    ) {
        self.tip = None;
        let focus = cx.focus_handle();
        let current = items
            .iter()
            .position(|item| item.checked == Some(true))
            .or_else(|| {
                window
                    .last_input_was_keyboard()
                    .then(|| items.iter().position(|item| item.enabled))
                    .flatten()
            });
        let scroll = ScrollHandle::new();
        if let Some(current) = current {
            scroll.scroll_to_item(current);
        }
        self.menu = Some(Menu {
            id: id.into(),
            label: label.into(),
            target,
            items,
            current,
            focus: focus.clone(),
            opener: window.focused(cx),
            scroll,
            viewport: window.viewport_size(),
        });
        focus.focus(window, cx);
        cx.notify();
    }

    pub fn close_menu(&mut self, window: &mut Window, cx: &mut Context<Self>) {
        if let Some(menu) = self.menu.take() {
            menu.opener
                .as_ref()
                .unwrap_or(&self.focus)
                .focus(window, cx);
            cx.notify();
        }
    }

    pub fn is_menu_open(&self, id: &str) -> bool {
        self.menu.as_ref().is_some_and(|menu| menu.id == id)
    }

    fn choose_item(&mut self, index: usize, window: &mut Window, cx: &mut Context<Self>) {
        let Some(menu) = &self.menu else { return };
        let Some(item) = menu.items.get(index).filter(|item| item.enabled) else {
            return;
        };
        let act = item.act.clone();
        self.close_menu(window, cx);
        act(self, window, cx);
        cx.notify();
    }

    fn menu_key(&mut self, event: &KeyDownEvent, window: &mut Window, cx: &mut Context<Self>) {
        let Some(menu) = &mut self.menu else { return };
        let key = &event.keystroke;
        let usable = |index: &usize| menu.items[*index].enabled;
        let count = menu.items.len();
        let next = match key.key.as_str() {
            "q" if key.modifiers.control => return,
            "escape" | "tab" => {
                self.close_menu(window, cx);
                cx.stop_propagation();
                return;
            }
            "enter" | "space" => {
                if let Some(current) = menu.current {
                    self.choose_item(current, window, cx);
                }
                cx.stop_propagation();
                return;
            }
            "down" => (menu.current.map_or(0, |current| current + 1)..count).find(usable),
            "up" => (0..menu.current.unwrap_or(count)).rev().find(usable),
            "home" => (0..count).find(usable),
            "end" => (0..count).rev().find(usable),
            _ => {
                // A letter goes to the next name that starts with it.
                let letter = key.key_char.as_deref().unwrap_or_default().to_lowercase();
                let start = menu.current.map_or(0, |current| current + 1);
                (start..count).chain(0..start).filter(usable).find(|index| {
                    let label = menu.items[*index].label.to_lowercase();
                    !letter.is_empty() && label.starts_with(&letter)
                })
            }
        };
        if let Some(next) = next {
            menu.current = Some(next);
            menu.scroll.scroll_to_item(next);
            cx.notify();
        }
        cx.stop_propagation();
    }

    /// Has to be the last part of the window, so that it covers everything else.
    pub fn menu(&mut self, window: &mut Window, cx: &mut Context<Self>) -> Option<AnyElement> {
        // The place of its button is not known anymore.
        if self.menu.as_ref()?.viewport != window.viewport_size() {
            self.menu = None;
            self.focus.focus(window, cx);
        }
        let menu = self.menu.as_ref()?;
        let p = self.palette;
        let choices = menu.items.iter().any(|item| item.checked.is_some());
        let height = (menu.viewport.height - px(24.0)).min(px(360.0));
        let list = div()
            .id("menu")
            .role(if choices { Role::ListBox } else { Role::Menu })
            .aria_label(menu.label.clone())
            .track_focus(&menu.focus)
            .on_key_down(cx.listener(|me, event, window, cx| me.menu_key(event, window, cx)))
            .occlude()
            .min_w(menu.target.size.width.max(px(140.0)))
            .max_w(px(380.0))
            .max_h(height)
            .overflow_y_scroll()
            .track_scroll(&menu.scroll)
            .flex()
            .flex_col()
            .p(px(5.0))
            .rounded(px(11.0))
            .bg(p.menu)
            .shadow(vec![shadow(8.0, 24.0), shadow(0.0, 1.5)])
            .children(menu.items.iter().enumerate().map(|(index, item)| {
                let current = menu.current == Some(index) && item.enabled;
                let label = item.label.clone();
                let row = div()
                    .id(("menu-item", index))
                    .role(if choices {
                        Role::ListBoxOption
                    } else {
                        Role::MenuItem
                    })
                    .aria_label(label.clone())
                    .when(choices, |row| row.aria_selected(item.checked == Some(true)))
                    .when(current, |row| row.aria_active_descendant())
                    .flex_shrink_0()
                    .flex()
                    .items_center()
                    .gap(px(6.0))
                    .h(px(24.0))
                    .px(px(if choices { 7.0 } else { 11.0 }))
                    .rounded(px(6.0))
                    .when(!item.enabled, |row| row.opacity(0.4))
                    .when(item.warning && item.enabled, |row| {
                        row.text_color(p.red_text)
                    })
                    .when(current, |row| row.bg(p.accent).text_color(rgb(0xffffff)))
                    .when(item.enabled, |row| {
                        row.cursor_pointer()
                            .on_mouse_move(cx.listener(move |me, _, _, cx| {
                                if let Some(menu) = &mut me.menu
                                    && menu.current != Some(index)
                                {
                                    menu.current = Some(index);
                                    cx.notify();
                                }
                            }))
                            .on_click(cx.listener(move |me, _, window, cx| {
                                me.choose_item(index, window, cx);
                            }))
                    })
                    .when(choices, |row| {
                        row.child(
                            div()
                                .w(px(12.0))
                                .flex_shrink_0()
                                .when(item.checked == Some(true), |place| {
                                    place.child(symbol(Symbol::Check, 11.0))
                                }),
                        )
                    })
                    .children(item.app.as_ref().map(|app| app_icon(self, app, 18.0)))
                    .children(item.warning.then(|| symbol(Symbol::Trash, 13.0)))
                    .child(div().min_w_0().truncate().child(label));
                div()
                    .flex()
                    .flex_col()
                    .flex_shrink_0()
                    .when(item.separated, |element| {
                        element.child(div().h(px(1.0)).mx(px(11.0)).my(px(5.0)).bg(p.line))
                    })
                    .child(row)
            }));
        // A menu of actions opens towards the middle of the window, a list of choices on its button.
        let right = !choices && menu.target.center().x > menu.viewport.width / 2.0;
        let (anchor, corner) = if right {
            (Anchor::TopRight, Anchor::BottomRight)
        } else {
            (Anchor::TopLeft, Anchor::BottomLeft)
        };
        Some(
            div()
                .id("menu-backdrop")
                .absolute()
                .inset_0()
                .occlude()
                .on_any_mouse_down(cx.listener(|me, _, window, cx| {
                    me.close_menu(window, cx);
                    cx.stop_propagation();
                }))
                .child(mark(Mark::Cover(Cover::Alone)))
                .child(
                    anchored()
                        .anchor(anchor)
                        .attach(menu.target, corner)
                        .offset(point(px(0.0), px(4.0)))
                        .child(list),
                )
                .into_any_element(),
        )
    }
}
