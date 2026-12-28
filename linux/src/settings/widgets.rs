//! The controls that all pages use. They look like those of macOS.
use super::bubbles::Color;
use super::icons::{Symbol, symbol};
use super::lively::{Cover, Id, Mark, giving_way, highlight, leaning, light, mark};
use super::menu::MenuItem;
use super::preview::Variant;
use super::{Settings, Tip};
use crate::platform::{Application, Choice, OptionValue, UiCommand};
use crate::style::{BOLD, MEDIUM, Palette, tooltip_view};
use gpui::{
    AccessibleAction, AnyElement, AnyView, Bounds, BoxShadow, Context, Div, ElementId, EmptyView,
    KeyUpEvent, Pixels, Render, Rgba, Role, SharedString, Stateful, StyleRefinement, Toggled,
    Window, canvas, div, prelude::*, px, rgb,
};
use std::cell::Cell;
use std::rc::Rc;

/// Space between the edge of a box and its content.
pub const INSET: f32 = 14.0;
/// Radius of the corners of a box.
pub const CORNER: f32 = 10.0;
/// Space between the parts of a section.
const PART_GAP: f32 = 10.0;
/// Space around the color of a row in its box.
pub const ROW_INSET: f32 = 3.0;
/// How far the content of a row leans toward the pointer.
pub const LEAN: (f32, f32) = (2.0, 1.0);

pub fn row() -> Div {
    div().flex().items_center()
}

pub fn column() -> Div {
    div().flex().flex_col()
}

pub fn clear() -> Rgba {
    rgb(0).alpha(0.0)
}

/// Small gray text that explains something.
pub fn note(text: impl Into<SharedString>, p: Palette) -> Div {
    div()
        .text_color(p.secondary)
        .text_size(px(12.0))
        .line_height(px(15.0))
        .child(text.into())
}

pub fn title(text: impl Into<SharedString>) -> Stateful<Div> {
    let text = text.into();
    div()
        .id(text.clone())
        .role(Role::Heading)
        .aria_label(text.clone())
        .font_weight(BOLD)
        .child(text)
}

/// A part of a page with its title.
pub fn section(name: impl Into<SharedString>, about: impl Into<SharedString>, p: Palette) -> Div {
    let about = about.into();
    column().gap(px(PART_GAP)).child(
        column()
            .gap(px(4.0))
            .child(title(name))
            .when(!about.is_empty(), |heading| heading.child(note(about, p))),
    )
}

/// The same with buttons at the right end of the title.
pub fn section_with(
    name: impl Into<SharedString>,
    about: impl Into<SharedString>,
    buttons: impl IntoElement,
    p: Palette,
) -> Div {
    let about = about.into();
    let line = row()
        .justify_between()
        .gap(px(12.0))
        .child(title(name))
        .child(buttons);
    column().gap(px(PART_GAP)).child(
        column()
            .gap(px(4.0))
            .child(line)
            .when(!about.is_empty(), |heading| heading.child(note(about, p))),
    )
}

/// A box for content that needs some space around it.
pub fn plate(p: Palette) -> Div {
    column()
        .relative()
        .p(px(INSET))
        .rounded(px(CORNER))
        .bg(p.card)
        .child(light(CORNER, p.accent, p))
}

pub fn divider(p: Palette) -> Div {
    div().h(px(1.0)).mx(px(INSET)).bg(p.line)
}

/// A box around rows that belong together, with thin lines between them.
#[track_caller]
pub fn group(rows: impl IntoIterator<Item = AnyElement>, p: Palette) -> Div {
    lines(rows, Id::of_caller(), p.accent.alpha(0.1), p)
        .bg(p.card)
        .child(light(CORNER, p.accent, p))
}

/// The one under the pointer turns into this color.
fn lines(rows: impl IntoIterator<Item = AnyElement>, id: Id, color: Rgba, p: Palette) -> Div {
    let mut list = column().relative().rounded(px(CORNER));
    for (index, row) in rows.into_iter().enumerate() {
        if index > 0 {
            list = list.child(divider(p));
        }
        let id = id.row(index);
        let behind = Mark::Highlight {
            id,
            radius: CORNER - ROW_INSET,
            inset: ROW_INSET,
            color,
        };
        let row = column()
            .relative()
            .child(mark(behind))
            .child(leaning(id, LEAN))
            .child(row);
        list = list.child(row);
    }
    list
}

/// A name with something at the right end.
pub fn setting(name: impl Into<SharedString>, control: impl IntoElement) -> Div {
    row()
        .justify_between()
        .gap(px(12.0))
        .min_h(px(40.0))
        .px(px(INSET))
        .py(px(8.0))
        .child(div().min_w_0().child(name.into()))
        .child(control)
}

/// Keeps everything that cannot be undone away from the other options of a page.
#[track_caller]
pub fn danger_zone(rows: impl IntoIterator<Item = AnyElement>, p: Palette) -> Div {
    let rows = lines(rows, Id::of_caller(), p.red_text.alpha(0.07), p)
        .border_1()
        .border_color(p.red_text.alpha(0.45))
        .child(light(CORNER, p.red_text, p).inset(px(-1.0)));
    section("Danger zone", "", p).child(rows)
}

/// What a dangerous button does, and the button.
pub fn danger(
    name: impl Into<SharedString>,
    about: impl Into<SharedString>,
    button: impl IntoElement,
    p: Palette,
) -> AnyElement {
    let text = column()
        .min_w_0()
        .gap(px(2.0))
        .child(div().font_weight(MEDIUM).child(name.into()))
        .child(note(about, p));
    row()
        .justify_between()
        .gap(px(12.0))
        .px(px(INSET))
        .py(px(11.0))
        .child(text)
        .child(button)
        .into_any_element()
}

/// Things next to each other that continue in the next line.
pub fn flow(gap: f32) -> Div {
    row().flex_wrap().gap(px(gap))
}

/// One sentence about a control. It shows up when the pointer or the keyboard is there.
#[derive(Clone, Default, PartialEq)]
pub enum Help {
    #[default]
    None,
    /// Next to the pointer, or below the control that has the keyboard focus.
    Tip(SharedString),
    /// The small switcher at the top of the page shows what the option does.
    Variant(Variant),
}

impl From<&'static str> for Help {
    fn from(text: &'static str) -> Self {
        Self::Tip(text.into())
    }
}

impl From<String> for Help {
    fn from(text: String) -> Self {
        Self::Tip(text.into())
    }
}

impl From<Variant> for Help {
    fn from(variant: Variant) -> Self {
        Self::Variant(variant)
    }
}

/// Shows where the keyboard focus is.
pub fn ring(color: Rgba, width: f32) -> Vec<BoxShadow> {
    vec![
        BoxShadow::new(px(0.0), px(0.0), color.into())
            .spread_radius(px(width))
            .inset(),
    ]
}

/// When the Tab key moves the focus to a control, the page scrolls to it and shows its help. The key
/// goes up when the focus is already there.
pub fn follow_focus(
    control: Stateful<Div>,
    help: Help,
    cx: &Context<Settings>,
) -> (Stateful<Div>, Rc<Cell<Bounds<Pixels>>>) {
    let place = Rc::new(Cell::new(Bounds::<Pixels>::default()));
    let (measured, focused) = (place.clone(), place.clone());
    let control = match &help {
        Help::None => control,
        Help::Tip(text) => control.aria_description(text.clone()),
        Help::Variant(variant) => control.aria_description(variant.help()),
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
                Help::None => {}
                Help::Tip(text) => {
                    me.tip = Some(Tip {
                        target: focused.get(),
                        text: text.clone(),
                    });
                    cx.notify();
                }
                Help::Variant(variant) => {
                    let variant = *variant;
                    me.preview
                        .update(cx, |preview, cx| preview.focus(variant, cx));
                }
            }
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
        Help::Tip(text) => {
            let me = cx.weak_entity();
            control.tooltip(move |window, cx| {
                if me.read_with(cx, |me, _| me.clicked).unwrap_or(true) {
                    return cx.new(|_| EmptyView).into();
                }
                let text = tooltip_view(text.clone(), p)(window, cx);
                cx.new(|_| HelpView(text)).into()
            })
        }
        Help::Variant(variant) => control.on_hover(cx.listener(move |me, over: &bool, _, cx| {
            let over = *over;
            me.preview
                .update(cx, |preview, cx| preview.point(variant, over, cx));
        })),
    }
}

struct HelpView(AnyView);

impl Render for HelpView {
    fn render(&mut self, _: &mut Window, _: &mut Context<Self>) -> impl IntoElement {
        help_above(self.0.clone())
    }
}

/// Help stays where it is while something below it leans.
pub fn help_above(text: impl IntoElement) -> Div {
    let cover = mark(Mark::Cover(Cover::Glass));
    div().relative().child(cover).child(text)
}

/// Something to click, also with Enter, Space or a screen reader. `act` gets to know its place.
pub fn control(
    id: impl Into<ElementId>,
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
        .items_center();
    let (control, place) = follow_focus(control, help.clone(), cx);
    let control = follow_pointer(control, help, p, cx);
    let act = cx.listener(move |me, _: &(), window, cx| {
        me.tip = None;
        me.clicked = true;
        me.preview.update(cx, |preview, cx| preview.used(cx));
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
                .focus_visible(move |style| style.shadow(ring(p.accent, 2.0)))
                // GPUI reports Enter and Space on the focused control as clicks.
                .on_click(move |_, window, cx| click(&(), window, cx))
                .on_a11y_action(AccessibleAction::Click, move |_, window, cx| {
                    act(&(), window, cx)
                })
        })
}

/// How a button looks.
#[derive(Clone, Copy, PartialEq, Eq)]
pub enum Kind {
    Usual,
    /// The one that most people want.
    Main,
    /// For something that cannot be undone: red text, and red all over under the pointer.
    Danger,
}

#[allow(clippy::too_many_arguments)]
pub fn button(
    id: impl Into<ElementId>,
    name: impl Into<SharedString>,
    kind: Kind,
    enabled: bool,
    help: impl Into<Help>,
    me: &Settings,
    cx: &Context<Settings>,
    act: impl Fn(&mut Settings, &mut Window, &mut Context<Settings>) + 'static,
) -> Stateful<Div> {
    let act = move |me: &mut Settings, _, window: &mut Window, cx: &mut Context<Settings>| {
        act(me, window, cx);
    };
    placed_button(id, name, kind, enabled, help, me, cx, act)
}

/// A button for something that points at it.
#[allow(clippy::too_many_arguments)]
pub fn placed_button(
    id: impl Into<ElementId>,
    name: impl Into<SharedString>,
    kind: Kind,
    enabled: bool,
    help: impl Into<Help>,
    me: &Settings,
    cx: &Context<Settings>,
    act: impl Fn(&mut Settings, Bounds<Pixels>, &mut Window, &mut Context<Settings>) + 'static,
) -> Stateful<Div> {
    let p = me.palette;
    let (id, name) = (id.into(), name.into());
    let mark = Id::new(&id);
    let button = control(id, name.clone(), enabled, help, p, cx, act)
        .flex_shrink_0()
        .h(px(24.0))
        .px(px(12.0))
        .justify_center()
        .rounded(px(6.0))
        .whitespace_nowrap();
    let button = match kind {
        Kind::Usual => button.bg(p.button).when(enabled, |button| {
            lively(button, mark, 6.0, p.accent.alpha(0.2), p)
        }),
        Kind::Main => filled(button, p).when(enabled, |button| {
            lively(button, mark, 6.0, rgb(0xffffff).alpha(0.14), p)
        }),
        Kind::Danger => button
            .px(px(10.0))
            .font_weight(MEDIUM)
            .bg(p.ink(0.05))
            .border_1()
            .border_color(p.red_text.alpha(0.35))
            .text_color(p.red_text)
            .when(enabled, |button| {
                let red = |strength: f32| {
                    move |style: StyleRefinement| {
                        style
                            .bg(rgb(0).blend(p.danger.alpha(strength)))
                            .border_color(p.danger.alpha(0.0))
                            .text_color(rgb(0xffffff))
                    }
                };
                let button = button.hover(red(1.0)).active(red(0.82));
                button.child(giving_way(mark).inset(px(-1.0)))
            }),
    };
    button.child(name)
}

/// White text on the accent color.
fn filled(control: Stateful<Div>, p: Palette) -> Stateful<Div> {
    control
        .bg(p.accent)
        .text_color(rgb(0xffffff))
        .focus_visible(|style| style.shadow(ring(rgb(0xffffff).alpha(0.75), 2.0)))
}

/// Lets a control with a background react to the pointer. It turns into this color, which also is the
/// color of the light on it.
pub fn lively(
    control: Stateful<Div>,
    id: Id,
    radius: f32,
    color: Rgba,
    p: Palette,
) -> Stateful<Div> {
    control
        .child(highlight(id, radius, color))
        .child(light(radius, color, p))
        .child(giving_way(id))
}

pub fn command(
    id: impl Into<ElementId>,
    name: impl Into<SharedString>,
    enabled: bool,
    help: impl Into<Help>,
    action: UiCommand,
    me: &Settings,
    cx: &Context<Settings>,
) -> Stateful<Div> {
    button(
        id,
        name,
        Kind::Usual,
        enabled,
        help,
        me,
        cx,
        move |me, _, _| me.send(action.clone()),
    )
}

/// A symbol without a button around it.
pub fn symbol_button(
    id: impl Into<ElementId>,
    name: impl Into<SharedString>,
    drawing: Symbol,
    p: Palette,
    cx: &Context<Settings>,
    act: impl Fn(&mut Settings, Bounds<Pixels>, &mut Window, &mut Context<Settings>) + 'static,
) -> Stateful<Div> {
    let (id, name) = (id.into(), name.into());
    let mark = Id::new(&id);
    let size = match drawing {
        Symbol::Pencil | Symbol::Close => 11.0,
        _ => 14.0,
    };
    control(id, name.clone(), true, Help::Tip(name), p, cx, act)
        .size(px(21.0))
        .flex_shrink_0()
        .justify_center()
        .rounded(px(6.0))
        .text_color(if drawing == Symbol::More {
            p.label
        } else {
            p.secondary
        })
        .hover(move |style| style.bg(p.accent.alpha(0.14)).text_color(p.accent))
        .child(giving_way(mark))
        .child(symbol(drawing, size))
}

/// Opens a menu with what is rarely needed.
pub fn more_button(
    id: impl Into<ElementId>,
    name: impl Into<SharedString>,
    p: Palette,
    cx: &Context<Settings>,
    act: impl Fn(&mut Settings, Bounds<Pixels>, &mut Window, &mut Context<Settings>) + 'static,
) -> Stateful<Div> {
    symbol_button(id, name, Symbol::More, p, cx, act)
}

/// A word to turn on or off.
pub fn chip(
    id: impl Into<ElementId>,
    name: impl Into<SharedString>,
    on: bool,
    help: impl Into<Help>,
    action: UiCommand,
    me: &Settings,
    cx: &Context<Settings>,
) -> Stateful<Div> {
    let p = me.palette;
    let (id, name) = (id.into(), name.into());
    let mark = Id::new(&id);
    let chip = control(id, name.clone(), true, help, p, cx, move |me, _, _, _| {
        me.send(action.clone())
    })
    .role(Role::Switch)
    .aria_toggled(Toggled::from(on))
    .h(px(26.0))
    .px(px(11.0))
    .rounded(px(13.0));
    let chip = if on {
        lively(filled(chip, p), mark, 13.0, rgb(0xffffff).alpha(0.14), p)
    } else {
        lively(chip.bg(p.ink(0.07)), mark, 13.0, p.accent.alpha(0.14), p)
    };
    chip.child(div().max_w(px(260.0)).truncate().child(name))
}

/// A few choices next to each other. One of them is always on.
pub fn segments<Value: Copy + PartialEq + 'static>(
    name: &'static str,
    choices: impl IntoIterator<Item = (&'static str, Value)>,
    current: Value,
    me: &Settings,
    cx: &Context<Settings>,
    choose: fn(&mut Settings, Value),
) -> Stateful<Div> {
    let p = me.palette;
    let id = Id::new(name);
    let segment = |(index, (title, value)): (usize, (&'static str, Value))| {
        let on = value == current;
        control(title, title, true, Help::None, p, cx, move |me, _, _, _| {
            choose(me, value);
        })
        .role(Role::RadioButton)
        .aria_toggled(Toggled::from(on))
        .h_full()
        .px(px(13.0))
        .rounded(px(6.0))
        .map(|segment| {
            if on {
                let segment = segment.bg(p.accent).text_color(rgb(0xffffff));
                segment.child(mark(Mark::Knob(id)))
            } else {
                segment.child(highlight(id.row(index), 6.0, p.accent.alpha(0.14)))
            }
        })
        .child(title)
    };
    row()
        .id(name)
        .role(Role::RadioGroup)
        .aria_label(name)
        .relative()
        .flex_shrink_0()
        .h(px(24.0))
        .rounded(px(6.0))
        .bg(p.button)
        .child(mark(Mark::Track(id)))
        .child(light(6.0, p.accent, p))
        .children(choices.into_iter().enumerate().map(segment))
}

/// Stands for a bubble outside of the page Collections.
pub fn dot(color: Color, filled: bool) -> Div {
    let color = rgb(color.0);
    div()
        .size(px(9.0))
        .flex_shrink_0()
        .rounded(px(4.5))
        .border(px(1.5))
        .border_color(color)
        .when(filled, |dot| dot.bg(color))
}

/// The name of a bubble, to turn it on or off.
pub fn place_chip(
    id: impl Into<ElementId>,
    name: impl Into<SharedString>,
    color: Color,
    on: bool,
    me: &Settings,
    cx: &Context<Settings>,
    act: impl Fn(&mut Settings, &mut Window, &mut Context<Settings>) + 'static,
) -> Stateful<Div> {
    let p = me.palette;
    let name = name.into();
    let background = if on {
        rgb(color.0).alpha(0.24)
    } else {
        p.ink(0.06)
    };
    let act = move |me: &mut Settings, _, window: &mut Window, cx: &mut Context<Settings>| {
        act(me, window, cx);
    };
    let id = id.into();
    let mark = Id::new(&id);
    let chip = control(id, name.clone(), true, Help::None, p, cx, act)
        .role(Role::Switch)
        .aria_toggled(Toggled::from(on))
        .h(px(27.0))
        .px(px(11.0))
        .gap(px(6.0))
        .rounded(px(13.5))
        .bg(background);
    lively(chip, mark, 13.5, rgb(color.0).alpha(0.1), p)
        .child(dot(color, on))
        .child(div().max_w(px(240.0)).truncate().child(name))
}

/// The switch of a row, which reacts as a whole.
fn toggle(id: Id, on: bool, p: Palette) -> Div {
    let knob = if on && p.dark {
        rgb(0xdaecff)
    } else if on {
        rgb(0xffffff)
    } else {
        p.knob
    };
    let knob = div()
        .relative()
        .w(px(26.5))
        .h(px(16.0))
        .rounded(px(8.0))
        .bg(knob)
        .child(mark(Mark::Knob(id)));
    row()
        .relative()
        .flex_shrink_0()
        .w(px(44.0))
        .h(px(20.0))
        .p(px(2.0))
        .rounded(px(10.0))
        .bg(if on { p.accent } else { p.track })
        .when(on, |track| track.justify_end())
        .child(mark(Mark::Track(id)))
        .child(knob)
}

/// A row with something at the left and a switch at the right.
#[allow(clippy::too_many_arguments)]
pub fn switch_row(
    id: impl Into<ElementId>,
    name: impl Into<SharedString>,
    content: impl IntoElement,
    on: bool,
    enabled: bool,
    help: impl Into<Help>,
    me: &Settings,
    cx: &Context<Settings>,
    act: impl Fn(&mut Settings, &mut Window, &mut Context<Settings>) + 'static,
) -> Stateful<Div> {
    let p = me.palette;
    let id = id.into();
    let mark = Id::new(&id);
    control(id, name, enabled, help, p, cx, move |me, _, window, cx| {
        act(me, window, cx)
    })
    .role(Role::Switch)
    .aria_toggled(Toggled::from(on))
    .w_full()
    .min_h(px(40.0))
    .px(px(INSET))
    .py(px(8.0))
    .gap(px(12.0))
    .justify_between()
    .rounded(px(CORNER))
    .child(div().min_w_0().child(content))
    .child(toggle(mark, on, p))
}

/// A name with a switch at the right end.
#[allow(clippy::too_many_arguments)]
pub fn switch(
    id: impl Into<ElementId>,
    name: impl Into<SharedString>,
    on: bool,
    enabled: bool,
    help: impl Into<Help>,
    me: &Settings,
    cx: &Context<Settings>,
    act: impl Fn(&mut Settings, &mut Window, &mut Context<Settings>) + 'static,
) -> Stateful<Div> {
    let name = name.into();
    switch_row(id, name.clone(), name, on, enabled, help, me, cx, act)
}

/// A switch for one of the options in the settings file.
pub fn option(
    key: &'static str,
    name: &'static str,
    on: bool,
    help: impl Into<Help>,
    me: &Settings,
    cx: &Context<Settings>,
) -> Stateful<Div> {
    switch(key, name, on, true, help, me, cx, move |me, _, _| {
        me.set_option(key, OptionValue::Bool(!on));
    })
}

pub fn choice(id: impl Into<String>, name: impl Into<String>) -> Choice {
    Choice {
        id: id.into(),
        name: name.into(),
    }
}

/// A button that shows the current choice and opens a menu with all of them. The first choice can stand
/// apart from the others. A choice with the identifier of an app gets its picture.
#[allow(clippy::too_many_arguments)]
pub fn chooser(
    id: impl Into<String>,
    name: impl Into<SharedString>,
    current: &str,
    choices: Vec<Choice>,
    first_apart: bool,
    help: impl Into<Help>,
    me: &Settings,
    cx: &Context<Settings>,
    choose: impl Fn(&mut Settings, &str) + 'static,
) -> Stateful<Div> {
    let p = me.palette;
    let id = id.into();
    let name = name.into();
    let app = |id: &str| me.data.apps.iter().find(|app| app.id == id).cloned();
    let picture = app(current).map(|app| app_icon(me, &app, 18.0));
    let shown = choices
        .iter()
        .find(|item| item.id == current)
        .map_or_else(|| current.to_owned(), |item| item.name.clone());
    let apps: Vec<_> = choices.iter().map(|item| app(&item.id)).collect();
    let current = current.to_owned();
    let menu_id = id.clone();
    let menu_name = name.clone();
    let choose = Rc::new(choose);
    let enabled = !choices.is_empty();
    let mark = Id::new(&id);
    let button = control(
        id.clone(),
        name,
        enabled,
        help,
        p,
        cx,
        move |me, place, window, cx| {
            let item = |(index, item): (usize, &Choice)| {
                let choose = choose.clone();
                let id = item.id.clone();
                let entry = MenuItem::new(item.name.clone(), move |me, _, _| choose(me, &id))
                    .with_app(apps[index].clone())
                    .checked(item.id == current);
                if first_apart && index == 1 {
                    entry.separated()
                } else {
                    entry
                }
            };
            let items = choices.iter().enumerate().map(item).collect();
            me.open_menu(menu_id.clone(), menu_name.clone(), place, items, window, cx);
        },
    )
    .role(Role::ComboBox)
    .aria_expanded(me.is_menu_open(&id))
    .aria_value(shown.clone())
    .h(px(24.0))
    .max_w(px(340.0))
    .min_w_0()
    .pl(px(if picture.is_some() { 7.0 } else { 12.0 }))
    .pr(px(8.0))
    .gap(px(16.0))
    .justify_between()
    .rounded(px(6.0))
    .bg(p.button);
    button
        .when(enabled, |button| {
            lively(button, mark, 6.0, p.accent.alpha(0.2), p)
        })
        .child(
            row()
                .min_w_0()
                .gap(px(5.0))
                .children(picture)
                .child(div().min_w_0().truncate().child(shown)),
        )
        .child(symbol(Symbol::Choose, 12.0))
}

/// The picture of an app. Those of Linux fill their space, so they get a bit less of it than on macOS.
pub fn app_icon(me: &Settings, app: &Application, space: f32) -> Div {
    let length = (space * 0.9 / 2.0).round() * 2.0;
    div()
        .size(px(space))
        .flex_shrink_0()
        .flex()
        .items_center()
        .justify_center()
        .child(crate::icons::icon(
            &me.theme, &app.icon, &app.name, length, 1.0, me.palette,
        ))
}
