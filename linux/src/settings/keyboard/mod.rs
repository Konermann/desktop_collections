//! The keyboard of the user at the top of the page Shortcuts. It lights up the keys of a shortcut, and
//! follows the real keys.
mod actions;
mod plan;

use super::lively::{light, light_on};
use super::preview::{ABOVE, BELOW, LINE};
use super::soft_values::SoftValues;
use super::widgets::{column, note};
use super::{HEADER, INSET, LEFT};
use crate::backend::preferences::xdg_home;
use crate::style::{MEDIUM, Palette};
pub use actions::ActionId;
use actions::{Action, Board, Labels, Look};
use gpui::{
    AnyElement, BoxShadow, Canvas, Context, Div, Edges, EventEmitter, PathBuilder, Pixels, Point,
    Render, Rgba, SharedString, Stateful, Subscription, Window, canvas, div, linear_color_stop,
    linear_gradient, point, prelude::*, px, rgb,
};
use plan::{Key, Model, Plan, Shape, code};
use std::collections::{BTreeMap, BTreeSet};

const LARGEST_WIDTH: f32 = 660.0;
/// Space around the keys.
const EDGE: f32 = 9.0;
/// How far a key goes down.
const DEPTH: f32 = 1.5;

/// What a shortcut is called, and the names of the keys for each way to use it.
#[derive(Clone, PartialEq)]
pub struct Entry {
    pub id: ActionId,
    pub name: String,
    pub keys: Vec<Vec<String>>,
}

pub struct Keyboard {
    palette: Palette,
    model: Model,
    plan: Plan,
    labels: Labels,
    entries: Vec<Entry>,
    board: Board,
    used: SoftValues<u32>,
    lit: SoftValues<u32>,
    down: SoftValues<u32>,
    _layout: Subscription,
}

/// The lit keys belong to other shortcuts than before.
pub struct Changed;

impl EventEmitter<Changed> for Keyboard {}

impl Keyboard {
    pub fn new(palette: Palette, cx: &mut Context<Self>) -> Self {
        let model = Model::guess("", "", "");
        let me = cx.weak_entity();
        Self {
            palette,
            model,
            plan: Plan::new(model),
            labels: Labels::default(),
            entries: Vec::new(),
            board: Board::default(),
            used: SoftValues::default(),
            lit: SoftValues::default(),
            down: SoftValues::default(),
            _layout: cx.on_keyboard_layout_change(move |cx| {
                let _ = me.update(cx, |me, cx| me.look_at_keyboard(cx));
            }),
        }
    }

    pub fn set_palette(&mut self, palette: Palette, cx: &mut Context<Self>) {
        self.palette = palette;
        cx.notify();
    }

    /// The keyboard or its layout can be another one than last time.
    pub fn look_at_keyboard(&mut self, cx: &mut Context<Self>) {
        let read = |path| std::fs::read_to_string(path).unwrap_or_default();
        let settings = read(xdg_home("XDG_CONFIG_HOME", ".config").join("kxkbrc"));
        let chosen = settings
            .lines()
            .find_map(|line| line.strip_prefix("Model="));
        let devices = read("/proc/bus/input/devices".into());
        let layout = cx.keyboard_layout().name().to_owned();
        self.set_model(
            Model::guess(&layout, chosen.unwrap_or_default(), &devices),
            cx,
        );
    }

    fn set_model(&mut self, model: Model, cx: &mut Context<Self>) {
        self.model = model;
        self.plan = Plan::new(model);
        self.labels = labels(&self.plan, model);
        self.board.has_alt_gr = model.shape != Shape::Ansi;
        self.use_entries(cx);
    }

    fn use_entries(&mut self, cx: &mut Context<Self>) {
        let action =
            |entry: &Entry| Action::new(entry.id.clone(), &entry.name, &entry.keys, &self.labels);
        let actions = self.entries.iter().map(action).collect();
        self.change(cx, |board| board.actions = actions);
    }

    /// Follows the list of shortcuts, and whether somebody chooses new keys for one.
    pub fn set_entries(&mut self, entries: Vec<Entry>, is_recording: bool, cx: &mut Context<Self>) {
        if self.board.is_recording != is_recording {
            self.change(cx, |board| board.is_recording = is_recording);
        }
        if self.entries != entries {
            self.entries = entries;
            self.use_entries(cx);
        }
    }

    /// Lights up the keys of these shortcuts as long as the pointer is on their line.
    pub fn point_at(&mut self, ids: &[ActionId], is_there: bool, cx: &mut Context<Self>) {
        if is_there {
            self.change(cx, |board| board.pointed_actions = ids.to_vec());
        } else if self.board.pointed_actions == ids {
            self.change(cx, |board| board.pointed_actions.clear());
        }
    }

    fn point_at_key(&mut self, key: u32, is_there: bool, cx: &mut Context<Self>) {
        if is_there {
            self.change(cx, |board| board.pointed_key = Some(key));
        } else if self.board.pointed_key == Some(key) {
            self.change(cx, |board| board.pointed_key = None);
        }
    }

    /// Shows the keys that are down now.
    pub fn follow_keys(&mut self, cx: &mut Context<Self>) {
        let held = gpui_platform_linux::wayland_held_keys();
        let model = held
            .iter()
            .fold(self.model, |model, key| model.with_pressed(*key));
        if model != self.model {
            self.set_model(model, cx);
        }
        let held: BTreeSet<u32> = held.into_iter().collect();
        if held != self.board.pressed {
            self.change(cx, |board| board.pressed = held);
        }
    }

    pub fn forget_pointer(&mut self, cx: &mut Context<Self>) {
        self.change(cx, |board| {
            board.pointed_actions.clear();
            board.pointed_key = None;
        });
    }

    /// Whether one of these shortcuts has lit keys.
    pub fn shows(&self, ids: &[ActionId]) -> bool {
        self.board
            .shown()
            .iter()
            .any(|action| ids.contains(&action.id))
    }

    fn change(&mut self, cx: &mut Context<Self>, change: impl FnOnce(&mut Board)) {
        let ids = |board: &Board| -> Vec<ActionId> {
            board
                .shown()
                .iter()
                .map(|action| action.id.clone())
                .collect()
        };
        let before = ids(&self.board);
        change(&mut self.board);
        if before != ids(&self.board) {
            cx.emit(Changed);
        }
        cx.notify();
    }

    // Drawing

    /// Moves the lights on to this moment.
    fn animate(&mut self, window: &Window, cx: &Context<Self>) {
        let looks = self.board.looks();
        let goals = |wanted: &[Look]| -> BTreeMap<u32, f64> {
            let keys = looks.iter().filter(|(_, look)| wanted.contains(look));
            keys.map(|(key, _)| (*key, 1.0)).collect()
        };
        self.used.goals = goals(&[Look::Used]);
        self.lit.goals = goals(&[Look::Lit, Look::Pressed]);
        self.down.goals = goals(&[Look::Pressed]);
        for values in [&mut self.used, &mut self.lit, &mut self.down] {
            values.animate(window, cx);
        }
    }

    fn key(&self, key: &Key, unit: f32, cx: &Context<Self>) -> Stateful<Div> {
        let p = self.palette;
        let code = key.code;
        let value = |values: &SoftValues<u32>| values.get(&code) as f32;
        let (used, lit, down) = (value(&self.used), value(&self.lit), value(&self.down));
        // Whole points, so that all gaps are the same.
        let edge = |units: f32| (EDGE + units * unit).round();
        let gap = if key.height < plan::HEIGHT && key.height == 0.5 {
            1.0
        } else {
            2.0
        };
        let (left, top) = (edge(key.x) + 2.0, edge(key.y) + gap);
        let width = edge(key.x + key.width) - 2.0 - left;
        let height = edge(key.y + key.height) - gap - top;

        let border = mix(p.ink(0.14), p.accent.alpha(0.55), used);
        let look = KeyLook {
            face: p.window.blend(p.accent.alpha(0.2 * used)),
            border: mix(border, p.accent.alpha(0.0), lit),
            below: p.ink(0.2 + 0.15 * lit),
            light: (p.accent.blend(rgb(0xffffff).alpha(0.2)), p.accent),
            lit,
            notch: key.notch * unit,
            radius: unit * 0.14,
        };
        let ink = mix(p.label, p.ink(p.label.a * 0.6), 1.0 - used.max(lit));
        let text = self.labels.0.get(&code).cloned().unwrap_or_default();
        let is_word = text.chars().count() > 1;
        let legend = div()
            .size_full()
            .px(px(unit * 0.17))
            .flex()
            .items_center()
            .map(|legend| match code {
                code::ESC | code::TAB | code::CAPS | code::SHIFT => legend.justify_start(),
                code::RETURN | code::BACKSPACE | code::DELETE | code::RIGHT_SHIFT => {
                    legend.justify_end()
                }
                _ => legend.justify_center().px_0(),
            })
            .text_size(px(unit
                * if is_word || key.height < 1.0 {
                    0.24
                } else {
                    0.32
                }))
            .line_height(px(unit * 0.4))
            .font_weight(MEDIUM)
            .whitespace_nowrap()
            .text_color(mix(ink, rgb(0xffffff), lit))
            .child(text);
        div()
            .id(("key", code))
            .absolute()
            .left(px(left))
            .top(px(top))
            .w(px(width))
            .h(px(height))
            .on_hover(cx.listener(move |me, is_there: &bool, _, cx| {
                me.point_at_key(code, *is_there, cx);
            }))
            .child(look.edge())
            .child(
                div()
                    .absolute()
                    .left_0()
                    .top(px(DEPTH * down))
                    .size_full()
                    .child(look.face())
                    .children(look.lights(height, p))
                    .child(div().absolute().inset_0().child(legend)),
            )
    }
}

/// How a key looks in a moment.
struct KeyLook {
    face: Rgba,
    border: Rgba,
    /// The lower edge, which makes it look like a key.
    below: Rgba,
    /// The colors of a lit key, from the top to the bottom.
    light: (Rgba, Rgba),
    lit: f32,
    notch: f32,
    radius: f32,
}

impl KeyLook {
    fn edge(&self) -> AnyElement {
        let place = div().absolute().left_0().top(px(DEPTH)).size_full();
        if self.notch > 0.0 {
            let (notch, radius, color) = (px(self.notch), px(self.radius), self.below);
            let shape = canvas(
                |_, _, _| (),
                move |area, (), window, _| {
                    let mut path = PathBuilder::fill();
                    return_key(&mut path, area, notch, radius);
                    if let Ok(path) = path.build() {
                        window.paint_path(path, color);
                    }
                },
            );
            place.child(shape.size_full()).into_any_element()
        } else {
            place
                .rounded(px(self.radius))
                .bg(self.below)
                .into_any_element()
        }
    }

    /// Where the light of the pointer falls on the key. One with a notch consists of two parts.
    fn lights(&self, height: f32, p: Palette) -> Vec<Canvas<()>> {
        if self.notch == 0.0 {
            return vec![light(self.radius, p.accent, p)];
        }
        let step = step(px(height));
        let part = |top: bool| {
            let sides = Edges {
                top,
                bottom: !top,
                left: true,
                right: true,
            };
            light_on(sides, self.radius, p.accent, p)
        };
        vec![
            part(true).bottom(px(height) - step),
            part(false).top(step).left(px(self.notch)),
        ]
    }

    fn face(&self) -> AnyElement {
        let lit = self.lit;
        let (top, bottom) = (self.light.0.alpha(lit), self.light.1.alpha(lit));
        let light = linear_gradient(
            180.0,
            linear_color_stop(top, 0.0),
            linear_color_stop(bottom, 1.0),
        );
        let place = div().absolute().inset_0();
        if self.notch > 0.0 {
            let (notch, radius) = (px(self.notch), px(self.radius));
            let (face, border) = (self.face, self.border);
            let shape = canvas(
                |_, _, _| (),
                move |area, (), window, _| {
                    let mut draw = |mut path: PathBuilder, area, color: gpui::Background| {
                        return_key(&mut path, area, notch, radius);
                        if let Ok(path) = path.build() {
                            window.paint_path(path, color);
                        }
                    };
                    draw(PathBuilder::fill(), area, face.into());
                    if lit > 0.0 {
                        draw(PathBuilder::fill(), area, light);
                    }
                    // The line is inside, like the border of the other keys.
                    draw(
                        PathBuilder::stroke(px(1.0)),
                        area.inset(px(0.5)),
                        border.into(),
                    );
                },
            );
            return place.child(shape.size_full()).into_any_element();
        }
        let glow = BoxShadow::new(px(0.0), px(0.0), self.light.1.alpha(0.55 * lit).into());
        place
            .rounded(px(self.radius))
            .bg(self.face)
            .when(lit > 0.0, |face| {
                face.shadow(vec![glow.blur_radius(px(7.0))])
            })
            .child(
                div()
                    .absolute()
                    .inset_0()
                    .rounded(px(self.radius))
                    .when(lit > 0.0, |face| face.bg(light))
                    .border_1()
                    .border_color(self.border),
            )
            .into_any_element()
    }
}

/// How high the upper part of a Return key over two rows is.
fn step(height: Pixels) -> Pixels {
    (height - px(4.0)) / 2.0
}

/// The outline of such a key, whose lower part is less wide.
fn return_key(path: &mut PathBuilder, area: gpui::Bounds<Pixels>, notch: Pixels, radius: Pixels) {
    let step = area.top() + step(area.size.height);
    let corners = [
        point(area.left(), area.top()),
        point(area.right(), area.top()),
        point(area.right(), area.bottom()),
        point(area.left() + notch, area.bottom()),
        point(area.left() + notch, step),
        point(area.left(), step),
    ];
    for (index, corner) in corners.iter().enumerate() {
        let before = corners[(index + corners.len() - 1) % corners.len()];
        let after = corners[(index + 1) % corners.len()];
        let from = toward(*corner, before, radius);
        if index == 0 {
            path.move_to(from);
        } else {
            path.line_to(from);
        }
        path.curve_to(toward(*corner, after, radius), *corner);
    }
    path.close();
}

/// The point at this distance on the way to another one.
fn toward(from: Point<Pixels>, to: Point<Pixels>, distance: Pixels) -> Point<Pixels> {
    let way = to - from;
    let length = f32::from(way.x).hypot(way.y.into());
    let share = (f32::from(distance) / length).min(0.5);
    from + point(way.x * share, way.y * share)
}

fn mix(from: Rgba, to: Rgba, share: f32) -> Rgba {
    let between = |from: f32, to: f32| from + (to - from) * share;
    Rgba {
        r: between(from.r, to.r),
        g: between(from.g, to.g),
        b: between(from.b, to.b),
        a: between(from.a, to.a),
    }
}

/// What is written on the keys. Letters and signs depend on the layout.
fn labels(plan: &Plan, model: Model) -> Labels {
    let label = |key: u32| -> String {
        if let Some(number) = code::FUNCTIONS.iter().position(|other| *other == key) {
            return format!("F{}", number + 1);
        }
        let known = match key {
            code::ESC => "Esc",
            code::TAB => "Tab",
            code::CAPS => "Caps",
            code::SHIFT | code::RIGHT_SHIFT => "Shift",
            code::CTRL | code::RIGHT_CTRL => "Ctrl",
            code::META | code::RIGHT_META => "Meta",
            code::RIGHT_ALT if model.shape != Shape::Ansi => "AltGr",
            code::ALT | code::RIGHT_ALT => "Alt",
            code::FN => "Fn",
            code::DELETE => "Del",
            code::BACKSPACE => "⌫",
            code::RETURN => "↵",
            code::LEFT => "←",
            code::RIGHT => "→",
            code::UP => "↑",
            code::DOWN => "↓",
            code::SPACE | code::POWER => "",
            code::HENKAN => "変換",
            code::MUHENKAN => "無変換",
            code::KANA | code::APPLE_KANA => "かな",
            code::APPLE_EISU => "英数",
            _ => {
                let text = gpui_platform_linux::wayland_key_text(key);
                let large = text.to_uppercase();
                // A keyboard has "ß", not "SS".
                let is_same = large.chars().count() == text.chars().count();
                return if is_same { large } else { text };
            }
        };
        known.to_owned()
    };
    Labels(
        plan.keys
            .iter()
            .map(|key| (key.code, label(key.code)))
            .collect(),
    )
}

fn box_height(window: &Window) -> f32 {
    let page = f32::from(window.viewport_size().height) - HEADER;
    (page * 0.38).min(262.0).round()
}

/// How much of the page it takes, together with the line below.
pub fn height(window: &Window) -> f32 {
    ABOVE + box_height(window) + BELOW + LINE + BELOW
}

impl Render for Keyboard {
    fn render(&mut self, window: &mut Window, cx: &mut Context<Self>) -> impl IntoElement {
        let p = self.palette;
        self.animate(window, cx);
        let width = super::page_width(window).min(LARGEST_WIDTH);
        let unit = ((width - 2.0 * EDGE) / self.plan.width)
            .min((box_height(window) - 2.0 * EDGE) / plan::HEIGHT);
        let keys = self.plan.keys.iter().map(|key| self.key(key, unit, cx));
        let board = div()
            .relative()
            .w(px((self.plan.width * unit + 2.0 * EDGE).round()))
            .h(px((plan::HEIGHT * unit + 2.0 * EDGE).round()))
            .flex_shrink_0()
            .rounded(px(14.0))
            .bg(p.card)
            .child(light(14.0, p.accent, p))
            .children(keys);
        let about = SharedString::from(self.board.explanation());
        column()
            .size_full()
            .items_center()
            .gap(px(BELOW))
            .pl(px(LEFT))
            .pr(px(INSET))
            .pt(px(ABOVE))
            .pb(px(BELOW))
            .child(board)
            .child(note(about, p).w_full().h(px(LINE)).truncate().text_center())
    }
}
