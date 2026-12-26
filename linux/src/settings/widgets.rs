use super::Settings;
use crate::platform::{Choice, OptionValue, UiCommand};
pub use crate::style::tooltip_view;
use crate::style::{BOLD, MEDIUM, Palette};
use gpui::{
    AccessibleAction, AnyElement, App, Bounds, Context, Div, KeyDownEvent, KeyUpEvent, MouseButton,
    MouseDownEvent, MouseMoveEvent, Pixels, Role, SharedString, Stateful, Toggled, Window, canvas,
    div, prelude::*, px, rgb,
};
use std::cell::Cell;
use std::rc::Rc;

pub fn row() -> Div {
    div().flex().items_center().gap(px(8.0))
}

pub fn column() -> Div {
    div().flex().flex_col().gap(px(8.0))
}

pub fn section(p: Palette) -> Div {
    column()
        .rounded(px(6.0))
        .border_1()
        .border_color(p.line)
        .p(px(13.0))
}

pub fn heading(label: impl Into<SharedString>) -> Div {
    div()
        .font_weight(BOLD)
        .text_size(px(13.0))
        .child(label.into())
}

pub fn secondary(label: impl Into<SharedString>, p: Palette) -> Div {
    div()
        .text_color(p.dim)
        .text_size(px(12.0))
        .child(label.into())
}

pub fn divider(label: &'static str, p: Palette) -> Div {
    row()
        .text_size(px(11.0))
        .pt(px(6.0))
        .text_color(p.dim)
        .font_weight(BOLD)
        .child(label)
        .child(div().flex_1().h(px(1.0)).bg(p.line))
}

fn control(
    id: impl Into<gpui::ElementId>,
    label: impl Into<SharedString>,
    enabled: bool,
    p: Palette,
    act: impl Fn(&mut Window, &mut App) + 'static,
) -> Stateful<Div> {
    let action = Rc::new(act);
    let click = action.clone();
    div()
        .id(id)
        .role(Role::Button)
        .aria_label(label)
        .flex()
        .items_center()
        .gap(px(6.0))
        .border_1()
        .border_color(rgb(0).alpha(0.0))
        .when(!enabled, |control| control.opacity(0.5))
        .when(enabled, |control| {
            control
                .tab_index(0)
                .cursor_pointer()
                .focus_visible(move |style| style.border_color(p.blue))
                // GPUI reports Enter and Space on the focused control as clicks.
                .on_click(move |_, window, cx| click(window, cx))
                .on_a11y_action(AccessibleAction::Click, move |_, window, cx| {
                    action(window, cx)
                })
        })
}

/// Scrolls to a control when the Tab key moves the focus to it. The key goes up when the focus is
/// already there.
pub fn follow_focus(control: Stateful<Div>, cx: &Context<Settings>) -> Stateful<Div> {
    let bounds = Rc::new(Cell::new(Bounds::<Pixels>::default()));
    let measured = bounds.clone();
    control
        .child(
            canvas(move |rect, _, _| measured.set(rect), |_, _, _, _| {})
                .absolute()
                .inset_0(),
        )
        .on_key_up(cx.listener(move |me, event: &KeyUpEvent, _, cx| {
            if event.keystroke.key == "tab" {
                me.scroll_to(bounds.get(), cx);
            }
        }))
}

pub fn button(
    id: impl Into<gpui::ElementId>,
    label: impl Into<SharedString>,
    active: bool,
    enabled: bool,
    p: Palette,
    cx: &Context<Settings>,
    act: impl Fn(&mut Settings, &mut Window, &mut Context<Settings>) + 'static,
) -> Stateful<Div> {
    let act = cx.listener(move |me, _: &(), window, cx| act(me, window, cx));
    let control = control(id, label, enabled, p, move |window, cx| {
        act(&(), window, cx)
    });
    follow_focus(control, cx)
        .h(px(25.0))
        .px(px(9.0))
        .justify_center()
        .rounded(px(5.0))
        .font_weight(MEDIUM)
        .bg(if active { p.accent } else { p.raised })
        .text_color(if active { rgb(0xffffff) } else { p.text })
        .when(enabled && !active, move |control| {
            control.hover(move |style| style.bg(p.hover))
        })
        .when(enabled && active, move |control| {
            control.hover(move |style| style.bg(p.blue))
        })
}

pub fn command(
    id: impl Into<gpui::ElementId>,
    label: impl Into<SharedString>,
    enabled: bool,
    action: UiCommand,
    settings: &Settings,
    cx: &Context<Settings>,
) -> Stateful<Div> {
    let label = label.into();
    button(
        id,
        label.clone(),
        false,
        enabled,
        settings.palette,
        cx,
        move |me, _, _| me.send(action.clone()),
    )
    .child(label)
}

pub fn toggle(
    id: impl Into<gpui::ElementId>,
    label: impl Into<SharedString>,
    on: bool,
    enabled: bool,
    action: UiCommand,
    settings: &Settings,
    cx: &Context<Settings>,
) -> Stateful<Div> {
    let p = settings.palette;
    let label = label.into();
    let act = cx.listener(move |me, _: &(), _, _| me.send(action.clone()));
    let control = control(id, label.clone(), enabled, p, move |window, cx| {
        act(&(), window, cx)
    });
    follow_focus(control, cx)
        .rounded(px(5.0))
        .self_start()
        .px(px(4.0))
        .py(px(2.0))
        .ml(px(-4.0))
        .gap(px(8.0))
        .role(Role::Switch)
        .aria_toggled(if on { Toggled::True } else { Toggled::False })
        .font_weight(MEDIUM)
        .when(enabled, move |el| {
            el.hover(move |style| style.bg(p.hover.alpha(0.45)))
        })
        .child(
            div()
                .w(px(42.0))
                .h(px(21.0))
                .p(px(2.0))
                .relative()
                .rounded(px(11.0))
                .bg(if on { p.accent } else { p.raised })
                .border_color(p.line)
                .border_1()
                .child(
                    div()
                        .absolute()
                        .top(px(2.0))
                        .left(px(if on { 21.0 } else { 2.0 }))
                        .size(px(15.0))
                        .rounded(px(8.0))
                        .bg(rgb(0xf8f8fa)),
                ),
        )
        .child(label)
}

pub fn option_toggle(
    id: &'static str,
    label: &'static str,
    on: bool,
    me: &Settings,
    cx: &Context<Settings>,
) -> Stateful<Div> {
    toggle(
        id,
        label,
        on,
        true,
        UiCommand::SetOption {
            key: id.to_string(),
            value: OptionValue::Bool(!on),
        },
        me,
        cx,
    )
}

pub fn choice(id: impl Into<String>, name: impl Into<String>) -> Choice {
    Choice {
        id: id.into(),
        name: name.into(),
    }
}

#[allow(clippy::too_many_arguments)]
pub fn chooser(
    id: impl Into<String>,
    caption: impl Into<SharedString>,
    tooltip: impl Into<SharedString>,
    current: &str,
    choices: Vec<Choice>,
    enabled: bool,
    me: &Settings,
    cx: &Context<Settings>,
    choose: impl Fn(&mut Settings, &str, &mut Context<Settings>) + 'static,
) -> AnyElement {
    let p = me.palette;
    let id = id.into();
    let tip = tooltip.into();
    let open = me.open_menu == id;
    let shown = choices
        .iter()
        .find(|item| item.id == current)
        .map(|item| item.name.clone())
        .unwrap_or_else(|| {
            if current.is_empty() {
                "Choose…".to_string()
            } else {
                current.to_string()
            }
        });
    let field_id = id.clone();
    let choose = Rc::new(choose);
    column()
        .flex_1()
        .min_w_0()
        .gap(px(3.0))
        .child(
            button(
                id.clone(),
                caption,
                false,
                enabled && !choices.is_empty(),
                p,
                cx,
                move |me, _, cx| {
                    me.open_menu = if me.open_menu == field_id {
                        String::new()
                    } else {
                        field_id.clone()
                    };
                    cx.notify();
                },
            )
            .role(Role::ComboBox)
            .aria_expanded(open)
            .aria_value(shown.clone())
            .justify_between()
            .when(!tip.is_empty(), move |el| el.tooltip(tooltip_view(tip, p)))
            .child(div().min_w_0().truncate().child(shown))
            .child(if open { "⌃" } else { "⌄" }),
        )
        .when(open, |element| {
            element.child(
                column()
                    .id(format!("menu-{id}"))
                    .gap(px(1.0))
                    .max_h(px(174.0))
                    .overflow_y_scroll()
                    .p(px(3.0))
                    .bg(p.well)
                    .rounded(px(5.0))
                    .border_1()
                    .border_color(p.line)
                    .children(choices.into_iter().enumerate().map(|(index, item)| {
                        let choose = choose.clone();
                        let selected = current == item.id;
                        let content = item.name;
                        button(
                            format!("{id}-{index}"),
                            content.clone(),
                            selected,
                            true,
                            p,
                            cx,
                            move |me, _, cx| {
                                choose(me, &item.id, cx);
                                me.open_menu.clear();
                                cx.notify();
                            },
                        )
                        .justify_start()
                        .child(div().truncate().child(content))
                    })),
            )
        })
        .into_any_element()
}

#[derive(Clone, Copy)]
pub struct RangeValues {
    pub label: &'static str,
    pub tooltip: &'static str,
    pub keys: [&'static str; 2],
    pub names: [&'static str; 2],
    pub low: f32,
    pub high: f32,
    pub values: [f32; 2],
    pub step: f32,
    pub suffix: &'static str,
    pub pivot: Option<f32>,
}

pub struct SliderDrag {
    key: &'static str,
    pub value: f32,
}

impl RangeValues {
    pub fn format(self, value: f32) -> String {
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

pub fn range(values: RangeValues, width: f32, me: &Settings, cx: &Context<Settings>) -> AnyElement {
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
            me.send(UiCommand::SetOption {
                key: drag.key.to_string(),
                value: OptionValue::Float(drag.value),
            });
            cx.notify();
        }
    };
    column()
        .w(px(width))
        .gap(px(3.0))
        .child(
            row()
                .justify_between()
                .font_weight(BOLD)
                .text_size(px(11.0))
                .text_color(p.dim)
                .child(values.label)
                .child(format!(
                    "{} – {}",
                    values.format(values.values[0]),
                    values.format(values.values[1])
                )),
        )
        .child(
            div()
                .id(values.label)
                .relative()
                .w_full()
                .h(px(24.0))
                .cursor_pointer()
                .tooltip(tooltip_view(values.tooltip, p))
                .on_mouse_down(
                    MouseButton::Left,
                    cx.listener(move |me, event: &MouseDownEvent, _, cx| {
                        let at = fraction(down_bounds.get(), event.position.x);
                        let side = usize::from((right - at).abs() < (left - at).abs());
                        me.drag = Some(SliderDrag {
                            key: values.keys[side],
                            value: values
                                .constrain(side, values.low + at * (values.high - values.low)),
                        });
                        cx.notify();
                    }),
                )
                .on_mouse_move(cx.listener(move |me, event: &MouseMoveEvent, _, cx| {
                    if let Some(drag) = &mut me.drag
                        && let Some(side) = values.keys.iter().position(|key| *key == drag.key)
                    {
                        let at = fraction(drag_bounds.get(), event.position.x);
                        drag.value =
                            values.constrain(side, values.low + at * (values.high - values.low));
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
                        .bg(p.line)
                        .rounded(px(2.0)),
                )
                .child(
                    div()
                        .absolute()
                        .left(gpui::relative(left))
                        .w(gpui::relative(right - left))
                        .top(px(10.0))
                        .h(px(4.0))
                        .bg(p.accent),
                )
                .children(values.keys.into_iter().enumerate().map(|(side, key)| {
                    let current = values.values[side];
                    let name = values.names[side];
                    let thumb_tip = format!("{name}: {}", values.format(current));
                    follow_focus(div().id(key), cx)
                        .role(Role::Slider)
                        .aria_label(name)
                        .aria_numeric_value(f64::from(current))
                        .aria_min_numeric_value(f64::from(values.low))
                        .aria_max_numeric_value(f64::from(values.high))
                        .aria_value(values.format(current))
                        .tab_index(0)
                        .focus_visible(move |style| style.bg(p.blue))
                        .hover(move |style| style.bg(p.hover).border_color(p.accent))
                        .tooltip(tooltip_view(thumb_tip, p))
                        .absolute()
                        .left(gpui::relative(position(current)))
                        .ml(px(-7.0))
                        .top(px(5.0))
                        .size(px(14.0))
                        .rounded(px(7.0))
                        .border_1()
                        .border_color(p.blue)
                        .bg(p.well)
                        .on_key_down(cx.listener(move |me, event: &KeyDownEvent, _, cx| {
                            let offset = match event.keystroke.key.as_str() {
                                "left" | "down" => -values.step,
                                "right" | "up" => values.step,
                                _ => return,
                            };
                            me.send(UiCommand::SetOption {
                                key: key.to_string(),
                                value: OptionValue::Float(values.constrain(side, current + offset)),
                            });
                            cx.stop_propagation();
                        }))
                })),
        )
        .into_any_element()
}

impl Settings {
    pub fn slider_value(&self, field: &str, value: f32) -> f32 {
        self.drag
            .as_ref()
            .filter(|drag| drag.key == field)
            .map_or(value, |drag| drag.value)
    }
}
