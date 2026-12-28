//! The box "Animations": sliders for each kind of movement. It stays above all pages, so that somebody
//! can try every change where it matters.
use super::icons::Symbol;
use super::lively::{Cover, Id, Mark, mark};
use super::slider::even_digits;
use super::widgets::{
    self, Help, button, column, follow_focus, group, note, ring, row, section, setting,
    symbol_button,
};
use super::{GLIDE, HEADER, Part, Settings};
use crate::motion::{Feel, Feels, Kind, STRENGTH_STOPS, STRENGTHS, set_changes};
use crate::platform::UiCommand;
use crate::style::{BOLD, SEMIBOLD, shadow};
use gpui::{
    AnyElement, App, Bounds, ClipboardItem, Context, DispatchPhase, Div, Entity, FocusHandle,
    KeyDownEvent, MouseButton, MouseDownEvent, MouseMoveEvent, MouseUpEvent, Pixels, Point, Role,
    ScrollHandle, Size, Window, canvas, div, point, prelude::*, px, relative, rgb,
};
use std::cell::Cell;
use std::rc::Rc;

const WIDTH: f32 = 330.0;
const PADDING: f32 = 14.0;
/// Space to the edge of the window, and to the content of a row.
const EDGE: f32 = 16.0;
const INSET: f32 = 12.0;
/// Between the two sliders of a row.
const GAP: f32 = 14.0;
const NUMBER: f32 = 40.0;

const HANDLE: f32 = 13.0;
const TRACK: f32 = 3.0;

/// What a slider changes.
#[derive(Clone, Copy, PartialEq, Eq)]
enum Number {
    Time,
    Strength,
}

impl Number {
    const BOTH: [Self; 2] = [Self::Time, Self::Strength];

    fn name(self) -> &'static str {
        match self {
            Self::Time => "Time",
            Self::Strength => "Strength",
        }
    }

    fn of(self, feel: Feel) -> f64 {
        match self {
            Self::Time => feel.time,
            Self::Strength => feel.strength,
        }
    }

    fn set(self, feel: &mut Feel, value: f64) {
        match self {
            Self::Time => feel.time = value,
            Self::Strength => feel.strength = value,
        }
    }

    fn range(self, kind: Kind) -> [f64; 2] {
        match self {
            Self::Time => kind.times(),
            Self::Strength => STRENGTHS,
        }
    }

    /// How often its slider stops from one to the next whole number.
    fn stops(self, kind: Kind) -> f64 {
        match self {
            Self::Time => kind.stops(),
            Self::Strength => STRENGTH_STOPS,
        }
    }

    fn text(self, value: f64) -> String {
        match self {
            Self::Time if value < 3.0 => format!("{value:.2} s"),
            Self::Time => format!("{value:.1} s"),
            Self::Strength => format!("{:.0}%", value * 100.0),
        }
    }
}

/// What the pointer holds.
#[derive(Clone, Copy)]
enum Held {
    Slider(Kind, Number, Bounds<Pixels>),
    /// The box itself, so far from its upper left corner.
    Title(Point<Pixels>),
}

pub struct Animations {
    is_open: bool,
    /// Its upper left corner. Until somebody moves it, it is at the right edge.
    corner: Option<Point<Pixels>>,
    /// Where it was in the last picture.
    area: Rc<Cell<Bounds<Pixels>>>,
    /// In a small window, not everything has space.
    scroll: ScrollHandle,
    changes: Feels,
    /// The last numbers for the controller, until it has saved them.
    sent: Option<Feels>,
    held: Option<Held>,
    /// The box. It gets the focus first, so that Tab goes on with its content.
    focus: FocusHandle,
    /// What gets the focus back.
    opener: Option<FocusHandle>,
    handles: [[FocusHandle; 2]; Kind::ALL.len()],
    /// It is drawn on its own, because the page below does not change with it.
    view: Entity<Part>,
}

impl Animations {
    pub fn new(settings: &Entity<Settings>, cx: &mut Context<Settings>) -> Self {
        Self {
            is_open: false,
            corner: None,
            area: Rc::default(),
            scroll: ScrollHandle::new(),
            changes: Feels::new(),
            sent: None,
            held: None,
            focus: cx.focus_handle(),
            opener: None,
            handles: Kind::ALL.map(|_| [(); 2].map(|()| cx.focus_handle().tab_stop(true))),
            view: Part::new(settings, Settings::animations_box, cx),
        }
    }

    /// Nothing while the box is closed.
    pub fn view(&self) -> Option<Entity<Part>> {
        self.is_open.then(|| self.view.clone())
    }

    pub fn has_focus(&self, window: &Window, cx: &App) -> bool {
        self.is_open && self.focus.contains_focused(window, cx)
    }

    pub fn scroll(&self) -> &ScrollHandle {
        &self.scroll
    }
}

/// How the sliders call a kind of movement, and what it is.
fn words(kind: Kind) -> (&'static str, &'static str) {
    match kind {
        Kind::Lean => ("Leaning", "toward the pointer"),
        Kind::Highlight => ("Highlights", "below the pointer"),
        Kind::Click => ("Clicks", "how buttons give way"),
        Kind::Page => ("Appearing", "new pages and charts"),
        Kind::Follow => ("Following", "the pointer and each other"),
        Kind::Place => ("New places", "for apps and bubbles"),
        Kind::Wave => ("Waves", "around the bubbles"),
        Kind::Shine => ("Shine", "on their edges"),
    }
}

/// All numbers, to send them to somebody or to make them the standard.
fn report(changes: &Feels) -> String {
    let lines = Kind::ALL.map(|kind| {
        let feel = kind.feel_in(changes);
        let numbers = Number::BOTH.into_iter();
        let numbers = numbers.filter(|number| *number == Number::Time || kind.has_strength());
        let numbers: Vec<_> = numbers.map(|number| number.text(number.of(feel))).collect();
        format!("{}: {}", words(kind).0, numbers.join(", "))
    });
    lines.join("\n")
}

/// The upper left corner of the box, with all of it inside the window if there is enough space.
fn corner(chosen: Option<Point<Pixels>>, window: Size<Pixels>, height: Pixels) -> Point<Pixels> {
    let edge = px(EDGE);
    let right = (window.width - px(WIDTH) - edge).max(edge);
    let bottom = (window.height - height - edge).max(edge);
    let wanted = chosen.unwrap_or(point(right, px(HEADER) + edge));
    point(
        wanted.x.clamp(edge, right).round(),
        wanted.y.clamp(edge, bottom).round(),
    )
}

impl Settings {
    /// The part of the page Diagnostics that leads here.
    pub fn animations_section(&self, cx: &Context<Self>) -> Div {
        let open = button(
            "animations-open",
            "Fine-Tune...",
            widgets::Kind::Usual,
            true,
            Help::None,
            self,
            cx,
            |me, window, cx| {
                if !std::mem::replace(&mut me.animations.is_open, true) {
                    me.animations.opener = window.focused(cx);
                }
                me.animations.focus.focus(window, cx);
            },
        );
        let about =
            "Sliders for how fast and how strong the settings move. You see the effect at once.";
        let row = setting("Speed and strength", open).into_any_element();
        section("Animations", about, self.palette).child(group([row], self.palette))
    }

    fn close_animations(&mut self, window: &mut Window, cx: &mut Context<Self>) {
        self.animations.is_open = false;
        self.animations.held = None;
        let opener = self.animations.opener.take();
        self.animations.sent = None;
        if self.animations.focus.contains_focused(window, cx) {
            opener.as_ref().unwrap_or(&self.focus).focus(window, cx);
        }
        cx.notify();
    }

    /// Takes over what the controller has saved. Until it has got the last change, it only knows old
    /// numbers.
    pub fn take_animations(&mut self) {
        if self.data.first_start {
            self.animations.is_open = false;
        }
        let (saved, animations) = (&self.data.motion, &mut self.animations);
        let is_held = matches!(animations.held, Some(Held::Slider(..)));
        if is_held || animations.sent.as_ref().is_some_and(|sent| sent != saved) {
            return;
        }
        animations.sent = None;
        animations.changes.clone_from(saved);
        set_changes(saved);
    }

    /// Everything that moves from now on takes the new numbers.
    fn tune(&mut self, kind: Kind, feel: Feel, cx: &mut Context<Self>) {
        let animations = &mut self.animations;
        let feel = feel.at_stops(kind);
        if feel == kind.standard() {
            animations.changes.remove(&kind);
        } else {
            animations.changes.insert(kind, feel);
        }
        set_changes(&animations.changes);
        animations.view.update(cx, |_, cx| cx.notify());
    }

    fn save_animations(&mut self) {
        let changes = self.animations.changes.clone();
        self.animations.sent = Some(changes.clone());
        self.send(UiCommand::TuneMotion(changes));
    }

    fn hold(&mut self, held: Option<Held>, cx: &mut Context<Self>) {
        self.animations.held = held;
        self.animations.view.update(cx, |_, cx| cx.notify());
    }

    fn drag_animations(&mut self, place: Point<Pixels>, window: &Window, cx: &mut Context<Self>) {
        match self.animations.held {
            Some(Held::Slider(kind, number, track)) => {
                let width = f32::from(track.size.width).max(1.0);
                let part = f64::from(f32::from(place.x - track.left()) / width);
                let [low, high] = number.range(kind);
                let mut feel = kind.feel_in(&self.animations.changes);
                number.set(&mut feel, low + part.clamp(0.0, 1.0) * (high - low));
                self.tune(kind, feel, cx);
            }
            Some(Held::Title(grip)) => {
                let height = self.animations.area.get().size.height;
                let corner = corner(Some(place - grip), window.viewport_size(), height);
                self.animations.corner = Some(corner);
                self.animations.view.update(cx, |_, cx| cx.notify());
            }
            None => {}
        }
    }

    fn drop_animations(&mut self, cx: &mut Context<Self>) {
        if let Some(Held::Slider(..)) = self.animations.held {
            self.save_animations();
        }
        self.hold(None, cx);
    }

    fn animations_box(&mut self, window: &mut Window, cx: &mut Context<Self>) -> AnyElement {
        let p = self.palette;
        let size = window.viewport_size();
        let area = self.animations.area.clone();
        let corner = corner(self.animations.corner, size, area.get().size.height);
        let (measured, me) = (area.clone(), cx.entity());
        let view = self.animations.view.clone();
        let is_held = self.animations.held.is_some();
        // The pointer can leave the box without letting go.
        let follow = canvas(
            move |bounds, window, _| {
                if measured.replace(bounds).size.height != bounds.size.height {
                    // Its place depends on that.
                    window.on_next_frame(move |_, cx| view.update(cx, |_, cx| cx.notify()));
                }
            },
            move |_, (), window, _| {
                if !is_held {
                    return;
                }
                let moved = me.clone();
                window.on_mouse_event(move |event: &MouseMoveEvent, phase, window, cx| {
                    if phase == DispatchPhase::Capture {
                        moved.update(cx, |me, cx| me.drag_animations(event.position, window, cx));
                    }
                });
                window.on_mouse_event(move |event: &MouseUpEvent, phase, _, cx| {
                    if phase == DispatchPhase::Capture && event.button == MouseButton::Left {
                        me.update(cx, |me, cx| me.drop_animations(cx));
                    }
                });
            },
        );
        let title = row()
            .id("animations-title")
            .justify_between()
            .flex_shrink_0()
            .h(px(38.0))
            .pl(px(PADDING))
            .pr(px(PADDING - 5.0))
            .border_b_1()
            .border_color(p.line)
            .on_mouse_down(
                MouseButton::Left,
                cx.listener(move |me, event: &MouseDownEvent, _, cx| {
                    let grip = event.position - area.get().origin;
                    me.hold(Some(Held::Title(grip)), cx);
                }),
            )
            .child(div().font_weight(SEMIBOLD).child("Animations"))
            .child(symbol_button(
                "animations-close",
                "Close",
                Symbol::Close,
                p,
                cx,
                |me, _, window, cx| me.close_animations(window, cx),
            ));
        let copy = button(
            "animations-copy",
            "Copy Values",
            widgets::Kind::Usual,
            true,
            Help::None,
            self,
            cx,
            |me, _, cx| {
                let text = report(&me.animations.changes);
                cx.write_to_clipboard(ClipboardItem::new_string(text));
                me.say("Copied the numbers of all animations.", cx);
            },
        );
        let reset = button(
            "animations-reset",
            "Reset All",
            widgets::Kind::Usual,
            !self.animations.changes.is_empty(),
            Help::None,
            self,
            cx,
            |me, _, _| {
                me.animations.changes.clear();
                set_changes(&me.animations.changes);
                me.save_animations();
            },
        );
        let content = column()
            .id("animations-content")
            .min_h_0()
            .overflow_y_scroll()
            .track_scroll(&self.animations.scroll)
            .p(px(PADDING))
            .gap(px(10.0))
            .when(!self.data.is_animated, |content| {
                content.child(note("KDE shows no animations, so most of this rests.", p))
            })
            .child(self.animation_group("Pages", &Kind::ALL[..4], cx))
            .child(self.animation_group("Bubbles", &Kind::ALL[4..], cx))
            .child(row().justify_between().child(copy).child(reset));
        let panel = column()
            .id("animations")
            .role(Role::Group)
            .aria_label("Animations")
            .track_focus(&self.animations.focus)
            .on_key_down(cx.listener(|me, event: &KeyDownEvent, window, cx| {
                if event.keystroke.key == "escape" {
                    me.close_animations(window, cx);
                    cx.stop_propagation();
                }
            }))
            .relative()
            .w_full()
            .max_h((size.height - px(2.0 * EDGE)).max(px(160.0)))
            .rounded(px(12.0))
            .bg(p.menu)
            .shadow(vec![shadow(8.0, 24.0), shadow(0.0, 1.5)])
            .occlude()
            .child(follow.absolute().inset_0())
            .child(title)
            .child(content);
        let arriving = Mark::Arriving {
            id: Id::new("animations"),
            from: GLIDE,
        };
        let place = div()
            .absolute()
            .left(corner.x)
            .top(corner.y)
            .w(px(WIDTH))
            .child(mark(Mark::Cover(Cover::Solid)))
            .child(mark(arriving))
            .child(panel);
        div().size_full().relative().child(place).into_any_element()
    }

    fn animation_group(&self, name: &'static str, kinds: &[Kind], cx: &Context<Self>) -> Div {
        let p = self.palette;
        let column_name = |number: Number| {
            note(number.name(), p)
                .text_size(px(11.0))
                .flex_1()
                .text_right()
        };
        let heading = div()
            .id(name)
            .role(Role::Heading)
            .aria_label(name)
            .absolute()
            .left_0()
            .font_weight(BOLD)
            .child(name);
        let line = row()
            .relative()
            .h(px(16.0))
            .gap(px(GAP))
            .px(px(INSET))
            .children(Number::BOTH.map(column_name))
            .child(heading);
        let rows = kinds.iter().map(|kind| self.animation(*kind, cx));
        column().gap(px(6.0)).child(line).child(group(rows, p))
    }

    fn animation(&self, kind: Kind, cx: &Context<Self>) -> AnyElement {
        let p = self.palette;
        let (name, about) = words(kind);
        let back = self.animations.changes.contains_key(&kind).then(|| {
            symbol_button(
                format!("animations-back-{}", kind.as_str()),
                format!("Reset {name}"),
                Symbol::Reset,
                p,
                cx,
                move |me, _, _, cx| {
                    me.tune(kind, kind.standard(), cx);
                    me.save_animations();
                },
            )
        });
        let heading = row()
            .h(px(18.0))
            .gap(px(6.0))
            .child(name)
            .child(
                note(about, p)
                    .text_size(px(11.0))
                    .min_w_0()
                    .flex_1()
                    .truncate(),
            )
            .children(back);
        let sliders = Number::BOTH.map(|number| {
            if number == Number::Time || kind.has_strength() {
                self.animation_slider(kind, number, cx)
            } else {
                div().flex_1()
            }
        });
        column()
            .px(px(INSET))
            .py(px(6.0))
            .gap(px(1.0))
            .child(heading)
            .child(row().gap(px(GAP)).children(sliders))
            .into_any_element()
    }

    fn animation_slider(&self, kind: Kind, number: Number, cx: &Context<Self>) -> Div {
        const HEIGHT: f32 = 18.0;
        let p = self.palette;
        let value = number.of(kind.feel_in(&self.animations.changes));
        let [low, high] = number.range(kind);
        let part = ((value - low) / (high - low)) as f32;
        let focus = &self.animations.handles[kind as usize][number as usize];
        let line = |width: f32| {
            div()
                .absolute()
                .left_0()
                .top(px((HEIGHT - TRACK) / 2.0))
                .w(relative(width))
                .h(px(TRACK))
                .rounded(px(TRACK / 2.0))
        };
        let handle = div()
            .id((kind.as_str(), number as usize))
            .role(Role::Slider)
            .aria_label(format!("{}, {}", words(kind).0, number.name()))
            .aria_numeric_value(value)
            .aria_min_numeric_value(low)
            .aria_max_numeric_value(high)
            .aria_value(number.text(value))
            .absolute()
            .left(relative(part))
            .ml(px(-HANDLE / 2.0))
            .top(px((HEIGHT - HANDLE) / 2.0))
            .size(px(HANDLE))
            .rounded(px(HANDLE / 2.0))
            .border_1()
            .border_color(p.accent)
            .bg(rgb(0xffffff))
            .track_focus(focus)
            .tab_index(0)
            .focus_visible(move |style| style.shadow(ring(p.accent, 3.0)))
            .on_key_down(cx.listener(move |me, event: &KeyDownEvent, _, cx| {
                let step = match event.keystroke.key.as_str() {
                    "left" | "down" => -1.0,
                    "right" | "up" => 1.0,
                    _ => return,
                };
                let mut feel = kind.feel_in(&me.animations.changes);
                let next = number.of(feel) + step / number.stops(kind);
                number.set(&mut feel, next);
                me.tune(kind, feel, cx);
                me.save_animations();
                cx.stop_propagation();
            }));
        let handle = follow_focus(handle, Help::None, cx).0;
        let place = Rc::new(Cell::new(Bounds::<Pixels>::default()));
        let measured = place.clone();
        let track = div()
            .relative()
            .flex_1()
            .h(px(HEIGHT))
            .child(
                canvas(move |bounds, _, _| measured.set(bounds), |_, (), _, _| {})
                    .absolute()
                    .inset_0(),
            )
            .child(line(1.0).bg(p.track))
            .child(line(part).bg(p.accent.alpha(0.9)))
            .child(handle);
        let slider = div()
            .id(("animations-slider", kind as usize * 2 + number as usize))
            .flex()
            .flex_1()
            // The line starts where the name does. The handle can reach over both ends.
            .ml(px(-HANDLE / 2.0))
            .px(px(HANDLE / 2.0))
            .on_mouse_down(
                MouseButton::Left,
                cx.listener(move |me, event: &MouseDownEvent, window, cx| {
                    me.animations.handles[kind as usize][number as usize].focus(window, cx);
                    me.hold(Some(Held::Slider(kind, number, place.get())), cx);
                    me.drag_animations(event.position, window, cx);
                    window.prevent_default();
                    cx.stop_propagation();
                }),
            )
            .child(track);
        let text = note(number.text(value), p)
            .w(px(NUMBER))
            .flex_shrink_0()
            .text_size(px(11.0))
            .text_right()
            .font_features(even_digits());
        row().flex_1().min_w_0().child(slider).child(text)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use gpui::size;

    #[test]
    fn the_box_stays_inside_the_window() {
        let window = size(px(1060.0), px(800.0));
        let at = |x: f32, y: f32| corner(Some(point(px(x), px(y))), window, px(500.0));
        let start = corner(None, window, px(500.0));
        assert_eq!(start, point(px(714.0), px(64.0)));
        assert_eq!(at(200.4, 100.0), point(px(200.0), px(100.0)));
        assert_eq!(at(-50.0, -50.0), point(px(16.0), px(16.0)));
        assert_eq!(at(2000.0, 2000.0), point(px(714.0), px(284.0)));
        // One that is too high starts at the top.
        let small = corner(None, size(px(840.0), px(500.0)), px(600.0));
        assert_eq!(small, point(px(494.0), px(16.0)));
    }

    #[test]
    fn the_numbers_can_be_copied() {
        let feel = |time, strength| Feel { time, strength };
        let changes = Feels::from([
            (Kind::Lean, feel(0.9, 0.5)),
            (Kind::Place, feel(1.0, 1.0)),
            (Kind::Wave, feel(12.5, 0.0)),
        ]);
        let expected = "Leaning: 0.90 s, 50%\nHighlights: 0.35 s, 100%\nClicks: 0.30 s, 100%\n\
                        Appearing: 0.45 s, 100%\nFollowing: 0.70 s, 100%\nNew places: 1.00 s\n\
                        Waves: 12.5 s, 0%\nShine: 0.60 s, 100%";
        assert_eq!(report(&changes), expected);
    }
}
