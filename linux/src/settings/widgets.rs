//! The controls that all pages use.
use super::icons::{Symbol, symbol};
use super::menu::MenuItem;
use super::switcher::Effect;
use super::{Bubble, Settings};
use crate::platform::{Choice, OptionValue, UiCommand};
use crate::style::{MEDIUM, Palette, tooltip_view};
use gpui::{
    AccessibleAction, AnyElement, Bounds, Context, Div, EmptyView, FontWeight, KeyDownEvent,
    KeyUpEvent, MouseButton, MouseDownEvent, MouseMoveEvent, PathBuilder, Pixels, Rgba, Role,
    SharedString, Stateful, Toggled, Window, canvas, div, prelude::*, px, relative, rgb,
};
use std::cell::Cell;
use std::rc::Rc;

pub const SEMIBOLD: FontWeight = FontWeight::SEMIBOLD;

pub fn row() -> Div {
    div().flex().items_center().gap(px(8.0))
}

pub fn column() -> Div {
    div().flex().flex_col()
}

pub fn clear() -> Rgba {
    rgb(0).alpha(0.0)
}

/// The name of a part of a page.
pub fn label(text: impl Into<SharedString>, p: Palette) -> Stateful<Div> {
    let text = text.into();
    div()
        .id(text.clone())
        .role(Role::Heading)
        .aria_label(text.clone())
        .text_size(px(12.0))
        .line_height(px(16.0))
        .font_weight(MEDIUM)
        .text_color(p.dim)
        .child(text)
}

pub fn secondary(text: impl Into<SharedString>, p: Palette) -> Div {
    div()
        .text_color(p.dim)
        .text_size(px(12.0))
        .line_height(px(16.0))
        .child(text.into())
}

/// A box around rows that belong together, with thin lines between them.
pub fn group(rows: impl IntoIterator<Item = AnyElement>, p: Palette) -> Div {
    column()
        .p(px(4.0))
        .rounded(px(10.0))
        .border_1()
        .border_color(p.line)
        .bg(p.card)
        .children(rows.into_iter().enumerate().map(|(index, row)| {
            column()
                .when(index > 0, |element| {
                    element.child(div().h(px(1.0)).mx(px(10.0)).bg(p.line.alpha(0.55)))
                })
                .child(row)
        }))
}

/// A name with something at the right end.
pub fn setting(name: impl Into<SharedString>, control: impl IntoElement) -> Div {
    row()
        .justify_between()
        .gap(px(14.0))
        .min_h(px(40.0))
        .px(px(10.0))
        .py(px(5.0))
        .child(div().min_w_0().child(name.into()))
        .child(control)
}

/// One sentence about a control. It shows up when the pointer or the keyboard is there.
#[derive(Clone, Default)]
pub enum Help {
    #[default]
    None,
    Text(SharedString),
    /// The small switcher at the top of the page shows what the option does.
    Effect(Effect),
}

impl From<&'static str> for Help {
    fn from(text: &'static str) -> Self {
        Self::Text(text.into())
    }
}

impl From<String> for Help {
    fn from(text: String) -> Self {
        Self::Text(text.into())
    }
}

impl From<Effect> for Help {
    fn from(effect: Effect) -> Self {
        Self::Effect(effect)
    }
}

/// When the Tab key moves the focus to a control, the page scrolls to it and shows its help. The key
/// goes up when the focus is already there.
fn follow_focus(
    control: Stateful<Div>,
    help: Help,
    cx: &Context<Settings>,
) -> (Stateful<Div>, Rc<Cell<Bounds<Pixels>>>) {
    let place = Rc::new(Cell::new(Bounds::<Pixels>::default()));
    let (measured, focused) = (place.clone(), place.clone());
    let control = match &help {
        Help::None => control,
        Help::Text(text) => control.aria_description(text.clone()),
        Help::Effect(effect) => control.aria_description(effect.help()),
    };
    let control = control
        .child(
            canvas(move |rect, _, _| measured.set(rect), |_, _, _, _| {})
                .absolute()
                .inset_0(),
        )
        .on_key_up(cx.listener(move |me, event: &KeyUpEvent, _, cx| {
            if event.keystroke.key != "tab" {
                return;
            }
            me.scroll_to(focused.get(), cx);
            match &help {
                Help::None => return,
                Help::Text(text) => {
                    me.bubble = Some(Bubble {
                        target: focused.get(),
                        text: text.clone(),
                    });
                }
                Help::Effect(effect) => me.effects.focus(*effect),
            }
            cx.notify();
        }));
    (control, place)
}

/// Shows the help while the pointer is there.
fn follow_pointer(
    control: Stateful<Div>,
    help: Help,
    p: Palette,
    cx: &Context<Settings>,
) -> Stateful<Div> {
    match help {
        Help::None => control,
        Help::Text(text) => {
            let me = cx.weak_entity();
            control.tooltip(move |window, cx| {
                if me.read_with(cx, |me, _| me.clicked).unwrap_or(true) {
                    cx.new(|_| EmptyView).into()
                } else {
                    tooltip_view(text.clone(), p)(window, cx)
                }
            })
        }
        Help::Effect(effect) => control.on_hover(cx.listener(move |me, over: &bool, _, cx| {
            me.effects.point(effect, *over);
            cx.notify();
        })),
    }
}

/// Something to click, also with Enter, Space or a screen reader. `act` gets to know its place.
pub fn control(
    id: impl Into<gpui::ElementId>,
    name: impl Into<SharedString>,
    enabled: bool,
    help: impl Into<Help>,
    p: Palette,
    cx: &Context<Settings>,
    act: impl Fn(&mut Settings, Bounds<Pixels>, &mut Window, &mut Context<Settings>) + 'static,
) -> Stateful<Div> {
    let help = help.into();
    let control = div()
        .id(id)
        .role(Role::Button)
        .aria_label(name)
        .relative()
        .flex()
        .items_center()
        .border_1()
        .border_color(clear());
    let (control, place) = follow_focus(control, help.clone(), cx);
    let control = follow_pointer(control, help, p, cx);
    let act = cx.listener(move |me, _: &(), window, cx| {
        me.bubble = None;
        me.clicked = true;
        me.effects.used();
        act(me, place.get(), window, cx);
        cx.notify();
        cx.stop_propagation();
    });
    let act = Rc::new(act);
    let click = act.clone();
    control
        .when(!enabled, |control| control.opacity(0.45))
        .when(enabled, |control| {
            control
                .tab_index(0)
                .cursor_pointer()
                .focus_visible(move |style| style.border_color(p.blue))
                // GPUI reports Enter and Space on the focused control as clicks.
                .on_click(move |_, window, cx| click(&(), window, cx))
                .on_a11y_action(AccessibleAction::Click, move |_, window, cx| {
                    act(&(), window, cx)
                })
        })
}

#[allow(clippy::too_many_arguments)]
pub fn button(
    id: impl Into<gpui::ElementId>,
    name: impl Into<SharedString>,
    main: bool,
    enabled: bool,
    help: impl Into<Help>,
    me: &Settings,
    cx: &Context<Settings>,
    act: impl Fn(&mut Settings, &mut Window, &mut Context<Settings>) + 'static,
) -> Stateful<Div> {
    let p = me.palette;
    let name = name.into();
    control(
        id,
        name.clone(),
        enabled,
        help,
        p,
        cx,
        move |me, _, window, cx| act(me, window, cx),
    )
    .flex_shrink_0()
    .h(px(28.0))
    .px(px(12.0))
    .justify_center()
    .rounded(px(7.0))
    .font_weight(MEDIUM)
    .bg(if main { p.accent } else { p.control })
    .text_color(if main { rgb(0xffffff) } else { p.text })
    .when(enabled, move |button| {
        button.hover(move |style| style.bg(if main { p.blue } else { p.control_hover }))
    })
    .child(name)
}

pub fn command(
    id: impl Into<gpui::ElementId>,
    name: impl Into<SharedString>,
    enabled: bool,
    help: impl Into<Help>,
    action: UiCommand,
    me: &Settings,
    cx: &Context<Settings>,
) -> Stateful<Div> {
    button(id, name, false, enabled, help, me, cx, move |me, _, _| {
        me.send(action.clone());
    })
}

/// A button that asks once more before it does something that cannot be undone.
#[allow(clippy::too_many_arguments)]
pub fn careful_button(
    id: &'static str,
    name: &'static str,
    question: &'static str,
    enabled: bool,
    help: impl Into<Help>,
    me: &Settings,
    cx: &Context<Settings>,
    act: impl Fn(&mut Settings) + 'static,
) -> Stateful<Div> {
    let p = me.palette;
    let asking = me.confirmation == id;
    button(
        id,
        if asking { question } else { name },
        false,
        enabled,
        help,
        me,
        cx,
        move |me, _, _| {
            if me.confirmation == id {
                me.confirmation.clear();
                act(me);
            } else {
                me.confirmation = id.to_owned();
            }
        },
    )
    .when(asking, |button| {
        button.border_color(p.red).text_color(p.red)
    })
}

/// A small button with a drawing instead of a name.
pub fn icon_button(
    id: impl Into<gpui::ElementId>,
    name: impl Into<SharedString>,
    drawing: Symbol,
    p: Palette,
    cx: &Context<Settings>,
    act: impl Fn(&mut Settings, Bounds<Pixels>, &mut Window, &mut Context<Settings>) + 'static,
) -> Stateful<Div> {
    let name = name.into();
    control(id, name.clone(), true, Help::Text(name), p, cx, act)
        .size(px(26.0))
        .flex_shrink_0()
        .justify_center()
        .rounded(px(7.0))
        .text_color(p.dim)
        .hover(move |style| style.bg(p.control_hover).text_color(p.text))
        .child(symbol(drawing, 14.0))
}

/// A word to turn on or off.
pub fn chip(
    id: impl Into<gpui::ElementId>,
    name: impl Into<SharedString>,
    on: bool,
    help: impl Into<Help>,
    action: UiCommand,
    me: &Settings,
    cx: &Context<Settings>,
) -> Stateful<Div> {
    let p = me.palette;
    let name = name.into();
    control(id, name.clone(), true, help, p, cx, move |me, _, _, _| {
        me.send(action.clone())
    })
    .role(Role::Switch)
    .aria_toggled(Toggled::from(on))
    .h(px(28.0))
    .px(px(12.0))
    .rounded(px(14.0))
    .bg(if on { p.accent } else { p.control })
    .text_color(if on { rgb(0xffffff) } else { p.text })
    .hover(move |style| style.bg(if on { p.blue } else { p.control_hover }))
    .child(div().max_w(px(260.0)).truncate().child(name))
}

/// A name with a switch at the right end. The whole row reacts.
#[allow(clippy::too_many_arguments)]
pub fn switch(
    id: impl Into<gpui::ElementId>,
    name: impl Into<SharedString>,
    on: bool,
    enabled: bool,
    help: impl Into<Help>,
    me: &Settings,
    cx: &Context<Settings>,
    act: impl Fn(&mut Settings) + 'static,
) -> AnyElement {
    let p = me.palette;
    let name = name.into();
    control(
        id,
        name.clone(),
        enabled,
        help,
        p,
        cx,
        move |me, _, _, _| act(me),
    )
    .role(Role::Switch)
    .aria_toggled(Toggled::from(on))
    .w_full()
    .min_h(px(40.0))
    .px(px(9.0))
    .py(px(5.0))
    .gap(px(14.0))
    .justify_between()
    .rounded(px(7.0))
    .when(enabled, move |row| {
        row.hover(move |style| style.bg(p.accent.alpha(0.10)))
    })
    .child(div().min_w_0().child(name))
    .child(
        div()
            .w(px(36.0))
            .h(px(20.0))
            .flex_shrink_0()
            .flex()
            .items_center()
            .p(px(2.0))
            .rounded(px(10.0))
            .bg(if on { p.accent } else { p.track })
            .when(on, |track| track.justify_end())
            .child(div().size(px(16.0)).rounded(px(8.0)).bg(rgb(0xffffff))),
    )
    .into_any_element()
}

/// A switch for one of the options in the settings file.
pub fn option(
    key: &'static str,
    name: &'static str,
    on: bool,
    help: impl Into<Help>,
    me: &Settings,
    cx: &Context<Settings>,
) -> AnyElement {
    switch(key, name, on, true, help, me, cx, move |me| {
        me.send(UiCommand::SetOption {
            key: key.to_string(),
            value: OptionValue::Bool(!on),
        });
    })
}

pub fn choice(id: impl Into<String>, name: impl Into<String>) -> Choice {
    Choice {
        id: id.into(),
        name: name.into(),
    }
}

/// A button that shows the current choice and opens a menu with all of them.
#[allow(clippy::too_many_arguments)]
pub fn chooser(
    id: impl Into<String>,
    name: impl Into<SharedString>,
    current: &str,
    choices: Vec<Choice>,
    help: impl Into<Help>,
    me: &Settings,
    cx: &Context<Settings>,
    choose: impl Fn(&mut Settings, &str) + 'static,
) -> Stateful<Div> {
    let p = me.palette;
    let id = id.into();
    let name = name.into();
    let shown = choices
        .iter()
        .find(|item| item.id == current)
        .map_or_else(|| current.to_owned(), |item| item.name.clone());
    let current = current.to_owned();
    let menu_id = id.clone();
    let menu_name = name.clone();
    let choose = Rc::new(choose);
    control(
        id.clone(),
        name,
        !choices.is_empty(),
        help,
        p,
        cx,
        move |me, place, window, cx| {
            let items = choices
                .iter()
                .map(|item| {
                    let choose = choose.clone();
                    let id = item.id.clone();
                    MenuItem::new(item.name.clone(), move |me, _, _| choose(me, &id))
                        .checked(item.id == current)
                })
                .collect();
            me.open_menu(menu_id.clone(), menu_name.clone(), place, items, window, cx);
        },
    )
    .role(Role::ComboBox)
    .aria_expanded(me.is_menu_open(&id))
    .aria_value(shown.clone())
    .h(px(28.0))
    .w(px(240.0))
    .min_w_0()
    .pl(px(11.0))
    .pr(px(7.0))
    .gap(px(8.0))
    .justify_between()
    .rounded(px(7.0))
    .font_weight(MEDIUM)
    .bg(p.control)
    .hover(move |style| style.bg(p.control_hover))
    .child(div().min_w_0().truncate().child(shown))
    .child(div().text_color(p.dim).child(symbol(Symbol::Choose, 13.0)))
}

/// Two values on one line, the smaller and the larger.
#[derive(Clone, Copy)]
pub struct RangeValues {
    pub keys: [&'static str; 2],
    pub names: [&'static str; 2],
    pub low: f32,
    pub high: f32,
    pub values: [f32; 2],
    pub step: f32,
    pub suffix: &'static str,
    /// One value stays below it, the other above.
    pub pivot: Option<f32>,
}

pub struct SliderDrag {
    key: &'static str,
    value: f32,
}

impl RangeValues {
    fn format(self, value: f32) -> String {
        if self.step >= 1.0 {
            format!("{value:.0}{}", self.suffix)
        } else {
            format!("{:.0}{}", value * 100.0, self.suffix)
        }
    }

    fn constrain(self, side: usize, value: f32) -> f32 {
        let rounded = (value / self.step).round() * self.step;
        if side == 0 {
            rounded.clamp(
                self.low,
                self.pivot.unwrap_or(self.values[1]).min(self.values[1]),
            )
        } else {
            rounded.clamp(
                self.pivot.unwrap_or(self.values[0]).max(self.values[0]),
                self.high,
            )
        }
    }
}

/// Belongs to the switch above it and says the same help.
pub fn range(
    values: RangeValues,
    effect: Effect,
    me: &Settings,
    cx: &Context<Settings>,
) -> AnyElement {
    let p = me.palette;
    let bounds = Rc::new(Cell::new(Bounds::<Pixels>::default()));
    let down_bounds = bounds.clone();
    let drag_bounds = bounds.clone();
    let position = |value: f32| (value - values.low) / (values.high - values.low);
    let fraction = |bounds: Bounds<Pixels>, x| {
        f32::from(x - bounds.origin.x) / f32::from(bounds.size.width).max(1.0)
    };
    let left = position(values.values[0]);
    let right = position(values.values[1]);
    let set = move |me: &mut Settings, _: &_, _: &mut Window, cx: &mut Context<Settings>| {
        if let Some(drag) = me.drag.take() {
            me.set_locally(drag.key, drag.value);
            me.send(UiCommand::SetOption {
                key: drag.key.to_string(),
                value: OptionValue::Float(drag.value),
            });
            cx.notify();
        }
    };
    let number = |value: f32| {
        div()
            .w(px(44.0))
            .flex_shrink_0()
            .text_size(px(12.0))
            .text_color(p.dim)
            .child(values.format(value))
    };
    let slider = div()
        .id(values.keys[0])
        .relative()
        .flex_1()
        .h(px(24.0))
        .cursor_pointer()
        .on_mouse_down(
            MouseButton::Left,
            cx.listener(move |me, event: &MouseDownEvent, _, cx| {
                let at = fraction(down_bounds.get(), event.position.x);
                let side = usize::from((right - at).abs() < (left - at).abs());
                me.drag = Some(SliderDrag {
                    key: values.keys[side],
                    value: values.constrain(side, values.low + at * (values.high - values.low)),
                });
                cx.notify();
            }),
        )
        .on_mouse_move(cx.listener(move |me, event: &MouseMoveEvent, _, cx| {
            if let Some(drag) = &mut me.drag
                && let Some(side) = values.keys.iter().position(|key| *key == drag.key)
            {
                let at = fraction(drag_bounds.get(), event.position.x);
                drag.value = values.constrain(side, values.low + at * (values.high - values.low));
                cx.notify();
            }
        }))
        .on_mouse_up(MouseButton::Left, cx.listener(set))
        .on_mouse_up_out(MouseButton::Left, cx.listener(set))
        .child(
            canvas(move |rect, _, _| bounds.set(rect), |_, _, _, _| {})
                .absolute()
                .inset_0(),
        )
        .child(
            div()
                .absolute()
                .w_full()
                .top(px(10.0))
                .h(px(4.0))
                .bg(p.control)
                .rounded(px(2.0)),
        )
        .child(
            div()
                .absolute()
                .left(relative(left))
                .w(relative(right - left))
                .top(px(10.0))
                .h(px(4.0))
                .bg(p.accent),
        )
        .children(values.keys.into_iter().enumerate().map(|(side, key)| {
            let current = values.values[side];
            let name = values.names[side];
            let thumb = div()
                .id(SharedString::from(format!("{key}-thumb")))
                .role(Role::Slider)
                .aria_label(name)
                .aria_numeric_value(f64::from(current))
                .aria_min_numeric_value(f64::from(values.low))
                .aria_max_numeric_value(f64::from(values.high))
                .aria_value(values.format(current))
                .tab_index(0)
                .focus_visible(move |style| style.border_color(p.blue).bg(p.blue))
                .absolute()
                .left(relative(position(current)))
                .ml(px(-8.0))
                .top(px(4.0))
                .size(px(16.0))
                .rounded(px(8.0))
                .border_2()
                .border_color(p.accent)
                .bg(rgb(0xffffff))
                .on_key_down(cx.listener(move |me, event: &KeyDownEvent, _, cx| {
                    let offset = match event.keystroke.key.as_str() {
                        "left" | "down" => -values.step,
                        "right" | "up" => values.step,
                        _ => return,
                    };
                    let value = values.constrain(side, current + offset);
                    me.set_locally(key, value);
                    me.send(UiCommand::SetOption {
                        key: key.to_string(),
                        value: OptionValue::Float(value),
                    });
                    cx.stop_propagation();
                    cx.notify();
                }));
            follow_focus(thumb, effect.into(), cx).0
        }));
    let area = row().id(SharedString::from(format!("{}-range", values.keys[0])));
    follow_pointer(area, effect.into(), p, cx)
        .px(px(10.0))
        .pb(px(8.0))
        .gap(px(12.0))
        .child(number(values.values[0]).text_right())
        .child(slider)
        .child(number(values.values[1]))
        .into_any_element()
}

impl Settings {
    pub fn slider_value(&self, field: &str, value: f32) -> f32 {
        self.drag
            .as_ref()
            .filter(|drag| drag.key == field)
            .map_or(value, |drag| drag.value)
    }

    /// The controller sends the same value a moment later. Until then the thumb must not jump back.
    fn set_locally(&mut self, key: &str, value: f32) {
        let options = &mut self.data.options;
        match key {
            "iconMin" => options.icon_min = value,
            "iconMax" => options.icon_max = value,
            "usageMin" => options.usage_min = value,
            "usageMax" => options.usage_max = value,
            _ => {}
        }
    }
}

/// Marks the picture that is chosen. Its own border must be clear, so that the focus still shows.
pub fn outline(p: Palette) -> Div {
    div()
        .absolute()
        .inset(px(-2.0))
        .rounded(px(11.0))
        .border_2()
        .border_color(p.accent)
}

/// The tip of a box that points at the picture above it.
pub fn notch(middle: f32, p: Palette) -> Div {
    const WIDTH: f32 = 16.0;
    const HEIGHT: f32 = 8.0;
    let drawing = canvas(
        |_, _, _| (),
        move |bounds, (), window, _| {
            let corner =
                |x: f32, y: f32| gpui::point(bounds.origin.x + px(x), bounds.origin.y + px(y));
            let tip = |path: &mut PathBuilder| {
                path.move_to(corner(0.0, HEIGHT));
                path.line_to(corner(WIDTH / 2.0, 0.5));
                path.line_to(corner(WIDTH, HEIGHT));
            };
            // One pixel lower, to cover the border of the box.
            let mut inside = PathBuilder::fill();
            tip(&mut inside);
            inside.line_to(corner(WIDTH, HEIGHT + 1.5));
            inside.line_to(corner(0.0, HEIGHT + 1.5));
            inside.close();
            if let Ok(path) = inside.build() {
                window.paint_path(path, p.card);
            }
            let mut edge = PathBuilder::stroke(px(1.0));
            tip(&mut edge);
            if let Ok(path) = edge.build() {
                window.paint_path(path, p.line);
            }
        },
    )
    .size_full();
    div()
        .absolute()
        .top(px(-HEIGHT))
        .left(px((middle - WIDTH / 2.0).max(10.0)))
        .w(px(WIDTH))
        .h(px(HEIGHT))
        .child(drawing)
}
