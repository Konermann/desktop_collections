//! The keyboard of the user at the top of the page Shortcuts. It lights up the keys of a shortcut, and
//! follows the real keys.
mod actions;
mod keycap;
mod plan;

use super::lively::light;
use super::preview::{ABOVE, BELOW, LINE};
use super::soft_values::SoftValues;
use super::widgets::{column, note};
use super::{HEADER, INSET, LEFT};
use crate::backend::preferences::xdg_home;
use crate::style::Palette;
pub use actions::ActionId;
use actions::{Action, Board, Labels, Look};
use gpui::{
    Bounds, Context, EventEmitter, MouseMoveEvent, Pixels, Point, Render, Rgba, SharedString,
    Subscription, Window, canvas, div, point, prelude::*, px, rgb, size,
};
use keycap::Keycap;
use plan::{Key, Model, Plan, Shape, code};
use std::cell::Cell;
use std::collections::{BTreeMap, BTreeSet};
use std::rc::Rc;

const LARGEST_WIDTH: f32 = 660.0;
/// Space around the keys.
const EDGE: f32 = 9.0;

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
    /// The shortcuts whose keys are lit.
    shown: Vec<ActionId>,
    used: SoftValues<u32>,
    lit: SoftValues<u32>,
    down: SoftValues<u32>,
    /// Where the keys were in the last picture, and how wide a normal one was.
    origin: Rc<Cell<Point<Pixels>>>,
    unit: f32,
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
            shown: Vec::new(),
            used: SoftValues::default(),
            lit: SoftValues::default(),
            down: SoftValues::default(),
            origin: Rc::default(),
            unit: 0.0,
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

    fn point_at_key(&mut self, pointer: Option<Point<Pixels>>, cx: &mut Context<Self>) {
        let place = pointer.map(|pointer| pointer - self.origin.get());
        let key = place.and_then(|place| key_at(&self.plan, self.unit, place));
        if self.board.pointed_key != key {
            self.change(cx, |board| board.pointed_key = key);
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
        self.shown.iter().any(|id| ids.contains(id))
    }

    fn change(&mut self, cx: &mut Context<Self>, change: impl FnOnce(&mut Board)) {
        change(&mut self.board);
        let shown = self.board.shown().into_iter();
        let shown: Vec<_> = shown.map(|action| action.id.clone()).collect();
        if self.shown != shown {
            self.shown = shown;
            cx.emit(Changed);
        }
        let looks = self.board.looks();
        let goals = |wanted: &[Look]| -> BTreeMap<u32, f64> {
            let keys = looks.iter().filter(|(_, look)| wanted.contains(look));
            keys.map(|(key, _)| (*key, 1.0)).collect()
        };
        self.used.goals = goals(&[Look::Used]);
        self.lit.goals = goals(&[Look::Lit, Look::Pressed]);
        self.down.goals = goals(&[Look::Pressed]);
        cx.notify();
    }

    /// How a key looks at this moment.
    fn keycap(&self, key: &Key) -> Keycap {
        let (p, unit) = (self.palette, self.unit);
        let value = |values: &SoftValues<u32>| values.get(&key.code) as f32;
        let (used, lit) = (value(&self.used), value(&self.lit));
        let border = mix(p.ink(0.14), p.accent.alpha(0.55), used);
        let ink = mix(p.label, p.ink(p.label.a * 0.6), 1.0 - used.max(lit));
        let label = self.labels.0.get(&key.code).cloned().unwrap_or_default();
        let is_small = key.height < 1.0 || label.chars().count() > 1;
        let (side, padding) = match key.code {
            code::ESC | code::TAB | code::CAPS | code::SHIFT => (0.0, 0.17),
            code::RETURN | code::BACKSPACE | code::DELETE | code::RIGHT_SHIFT => (1.0, 0.17),
            _ => (0.5, 0.0),
        };
        Keycap {
            area: place(key, unit),
            notch: px(key.notch * unit),
            radius: px(unit * 0.14),
            down: value(&self.down),
            face: p.window.blend(p.accent.alpha(0.2 * used)),
            border: mix(border, p.accent.alpha(0.0), lit),
            below: p.ink(0.2 + 0.15 * lit),
            light: (p.accent.blend(rgb(0xffffff).alpha(0.2)), p.accent),
            lit,
            label,
            label_size: px(unit * if is_small { 0.24 } else { 0.32 }),
            line_height: px(unit * 0.4),
            side,
            padding: px(unit * padding),
            ink: mix(ink, rgb(0xffffff), lit),
        }
    }
}

/// Where a key is, from the upper left corner of the keyboard. All gaps are the same, because everything
/// is on whole points.
fn place(key: &Key, unit: f32) -> Bounds<Pixels> {
    let edge = |units: f32| px((EDGE + units * unit).round());
    let gap = px(if key.height == 0.5 { 1.0 } else { 2.0 });
    let (left, top) = (edge(key.x) + px(2.0), edge(key.y) + gap);
    let right = edge(key.x + key.width) - px(2.0);
    let bottom = edge(key.y + key.height) - gap;
    Bounds::new(point(left, top), size(right - left, bottom - top))
}

fn key_at(plan: &Plan, unit: f32, at: Point<Pixels>) -> Option<u32> {
    let is_there = |key: &&Key| {
        let area = place(key, unit);
        let is_in_notch = at.x < area.left() + px(key.notch * unit)
            && at.y > area.top() + keycap::step(area.size.height);
        area.contains(&at) && !is_in_notch
    };
    plan.keys.iter().find(is_there).map(|key| key.code)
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
            .map(|key| (key.code, label(key.code).into()))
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
        for values in [&mut self.used, &mut self.lit, &mut self.down] {
            values.animate(window, cx);
        }
        let width = super::page_width(window).min(LARGEST_WIDTH);
        self.unit = ((width - 2.0 * EDGE) / self.plan.width)
            .min((box_height(window) - 2.0 * EDGE) / plan::HEIGHT);
        let length = |units: f32| px((units * self.unit + 2.0 * EDGE).round());
        // An element for each part of a key would take several times as long.
        let keys: Vec<_> = self.plan.keys.iter().map(|key| self.keycap(key)).collect();
        let origin = self.origin.clone();
        let picture = canvas(
            move |area, _, _| origin.set(area.origin),
            move |area, (), window, cx| {
                for key in &keys {
                    key.paint(area.origin, p, window, cx);
                }
            },
        );
        let board = div()
            .id("keyboard")
            .relative()
            .w(length(self.plan.width))
            .h(length(plan::HEIGHT))
            .flex_shrink_0()
            .rounded(px(14.0))
            .bg(p.card)
            .on_mouse_move(cx.listener(|me, event: &MouseMoveEvent, _, cx| {
                me.point_at_key(Some(event.position), cx);
            }))
            .on_hover(cx.listener(|me, is_there: &bool, _, cx| {
                if !is_there {
                    me.point_at_key(None, cx);
                }
            }))
            .child(light(14.0, p.accent, p))
            .child(picture.size_full());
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

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_pointer_finds_each_key() {
        for shape in [Shape::Ansi, Shape::Iso, Shape::Jis] {
            let plan = Plan::new(Model {
                shape,
                is_apple: false,
            });
            for key in &plan.keys {
                let area = place(key, 40.0);
                // The middle of a key with a notch can be beside the lower part.
                let top = point(area.center().x, area.top() + px(4.0));
                assert_eq!(key_at(&plan, 40.0, top), Some(key.code));
                assert_eq!(
                    key_at(&plan, 40.0, area.origin - point(px(1.0), px(0.0))),
                    None
                );
                if key.notch > 0.0 {
                    let beside = point(area.left() + px(1.0), area.bottom() - px(4.0));
                    let other = key_at(&plan, 40.0, beside);
                    assert!(other.is_some() && other != Some(key.code));
                }
            }
        }
    }
}
