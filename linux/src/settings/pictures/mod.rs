//! Questions whose answers are pictures. A picture that shows a scene plays while the pointer or the
//! keyboard is on its card.
mod scene;

use super::Settings;
use super::bubbles::Color;
use super::geometry::{Point, Rect};
use super::lively::{Id, giving_way, leaning, light};
use super::preview::Variant;
use super::questions::Question;
use super::widgets::{CORNER, Help, LEAN, clear, column, control, ring, row};
use crate::overlay::text_run;
use crate::platform::{QuickMode, UiCommand};
use crate::style::{MEDIUM, Palette};
use gpui::{
    AnyElement, App, BorderStyle, Bounds, Context, Div, Entity, KeyUpEvent, LineCap, LineJoin,
    PathBuilder, PathStyle, Pixels, Render, Rgba, Role, SharedString, Stateful, StrokeOptions,
    StyleRefinement, Task, TextAlign, Toggled, Window, canvas, div, fill, point, prelude::*, px,
    quad, rgb, size,
};
pub use scene::Scene;
use scene::{Ink, Kind, SIZE, Shape};
use std::time::{Duration, Instant};

/// One of the answers.
pub struct Card {
    pub id: SharedString,
    pub name: &'static str,
    pub chosen: bool,
    pub help: Help,
    pub picture: AnyElement,
    /// What makes the picture play.
    pub scene: Option<Entity<Picture>>,
    pub action: UiCommand,
}

/// Pictures next to each other. One of them is chosen.
pub fn picture_choice(
    name: &'static str,
    cards: impl IntoIterator<Item = Card>,
    gap: f32,
    me: &Settings,
    cx: &Context<Settings>,
) -> Stateful<Div> {
    let p = me.palette;
    let cards = cards.into_iter().map(|card| {
        let chosen = card.chosen;
        let id = card.id.clone();
        let mark = Id::new(&id);
        let played = card.scene.clone();
        // The picture is smaller than its card, but the pointer counts everywhere on it.
        let around = card.scene.map(|scene| {
            div()
                .id(SharedString::from(format!("{id}-scene")))
                .absolute()
                .inset_0()
                .on_hover(move |over, _, cx| {
                    let over = *over;
                    scene.update(cx, |scene, cx| scene.point(over, cx));
                })
        });
        control(
            card.id,
            card.name,
            true,
            card.help,
            p,
            cx,
            move |me, _, _, _| me.send(card.action.clone()),
        )
        // The key goes up when the focus is already here.
        .on_key_up(cx.listener(move |me, event: &KeyUpEvent, _, cx| {
            if event.keystroke.key == "tab"
                && let Some(scene) = &played
            {
                scene.update(cx, |scene, cx| scene.focus(true, cx));
                me.focused_picture = Some(scene.clone());
            }
        }))
        .role(Role::RadioButton)
        .aria_toggled(Toggled::from(chosen))
        .flex_1()
        .min_w_0()
        .flex_col()
        .gap(px(7.0))
        // The border takes 2 of them.
        .px(px(4.0))
        .py(px(9.0))
        .rounded(px(CORNER))
        .bg(p.card)
        .border_2()
        .border_color(if chosen { p.accent } else { clear() })
        .focus_visible(move |style| {
            // The border of the chosen picture would hide a ring of the same width.
            style.shadow(ring(p.accent, if chosen { 4.0 } else { 2.0 }))
        })
        // Up to the outside of the border. The content leans further than the card, as if it was closer.
        .child(light(CORNER, p.accent, p).inset(px(-2.0)))
        .child(giving_way(mark).inset(px(-2.0)))
        .child(leaning(mark.row(1), LEAN))
        .child(card.picture)
        .child(
            div()
                .max_w_full()
                .truncate()
                .text_size(px(12.0))
                .child(card.name),
        )
        .children(around)
    });
    row()
        .id(name)
        .role(Role::RadioGroup)
        .aria_label(name)
        .gap(px(gap))
        .children(cards)
}

impl Settings {
    /// The picture of a scene. It stays the same as long as the window is open, so that it can play.
    fn picture(
        &mut self,
        id: &SharedString,
        scene: Scene,
        cx: &mut Context<Self>,
    ) -> Entity<Picture> {
        let palette = self.palette;
        let new = || {
            cx.new(|_| Picture {
                scene,
                palette,
                pointed: false,
                focused: false,
                start: None,
                end: None,
                rest: None,
            })
        };
        self.pictures.entry(id.clone()).or_insert_with(new).clone()
    }

    /// A question with its two answers. The small switcher shows what the one under the pointer does.
    pub fn question(&mut self, question: Question, cx: &mut Context<Self>) -> Div {
        let is_on = question.is_on(&self.data.options);
        let cards = [true, false].map(|on| {
            self.scene_card(
                format!("{question:?}-{on}"),
                question.answer(on),
                Scene::Answer(question, on),
                on == is_on,
                Variant::Answer(question, on).into(),
                question.change(on),
                cx,
            )
        });
        column()
            .gap(px(7.0))
            .child(question.text())
            .child(picture_choice(question.text(), cards, 10.0, self, cx))
    }

    pub fn quick_modes(&mut self, cx: &mut Context<Self>) -> Stateful<Div> {
        let modes = [QuickMode::Separate, QuickMode::Merged, QuickMode::Hidden];
        let cards = modes.map(|mode| {
            self.scene_card(
                format!("quick-mode-{}", mode.as_str()),
                mode.name(),
                Scene::Quick(mode),
                self.data.options.quick_mode == mode,
                Variant::Quick(mode).into(),
                mode.change(),
                cx,
            )
        });
        picture_choice("Quick Access", cards, 12.0, self, cx)
    }

    /// An answer with a picture that can play.
    #[allow(clippy::too_many_arguments)]
    pub fn scene_card(
        &mut self,
        id: String,
        name: &'static str,
        scene: Scene,
        chosen: bool,
        help: Help,
        action: UiCommand,
        cx: &mut Context<Self>,
    ) -> Card {
        let id = SharedString::from(id);
        let picture = self.picture(&id, scene, cx);
        // Only this one is drawn again while it plays.
        let place = StyleRefinement::default().w_full();
        let place = place.max_w(px(SIZE.0 as f32)).h(px(SIZE.1 as f32));
        Card {
            id,
            name,
            chosen,
            help,
            picture: picture.clone().cached(place).into_any_element(),
            scene: Some(picture),
            action,
        }
    }
}

/// A scene. It goes on after the pointer and the keyboard have left, until it shows the result again.
pub struct Picture {
    scene: Scene,
    palette: Palette,
    /// Whether the pointer and the keyboard are on its card.
    pointed: bool,
    focused: bool,
    /// When it has started to play.
    start: Option<Instant>,
    /// How long it still plays after everybody has left, in seconds since the start.
    end: Option<f64>,
    /// Waits until something in it moves again.
    rest: Option<Task<()>>,
}

impl Picture {
    fn point(&mut self, over: bool, cx: &mut Context<Self>) {
        self.pointed = over;
        self.follow(cx);
    }

    pub fn focus(&mut self, on: bool, cx: &mut Context<Self>) {
        self.focused = on;
        self.follow(cx);
    }

    fn follow(&mut self, cx: &mut Context<Self>) {
        let played = self.start.map(|start| start.elapsed().as_secs_f64());
        if self.pointed || self.focused {
            self.end = None;
            if played.is_none() && !cx.reduce_motion() {
                self.start = Some(Instant::now());
                cx.notify();
            }
        } else if let Some(played) = played {
            let length = self.scene.length();
            self.end = Some((played / length).ceil() * length);
        }
    }
}

impl Render for Picture {
    fn render(&mut self, window: &mut Window, cx: &mut Context<Self>) -> impl IntoElement {
        let mut seconds = 0.0;
        self.rest = None;
        if let Some(start) = self.start {
            let played = start.elapsed().as_secs_f64();
            if self.end.is_some_and(|end| played >= end) {
                self.start = None;
                self.end = None;
            } else {
                seconds = played % self.scene.length();
                let rest = self.scene.rest(seconds);
                let rest = self.end.map_or(rest, |end| rest.min(end - played));
                if rest > 0.0 {
                    self.rest = Some(cx.spawn(async move |this, cx| {
                        let timer = cx
                            .background_executor()
                            .timer(Duration::from_secs_f64(rest));
                        timer.await;
                        let _ = this.update(cx, |_, cx| cx.notify());
                    }));
                } else {
                    window.request_animation_frame();
                }
            }
        }
        let shapes = self.scene.shapes(seconds);
        let p = self.palette;
        canvas(
            |_, _, _| (),
            move |area, (), window, cx| draw(&shapes, area, p, window, cx),
        )
        .size_full()
    }
}

fn color(ink: Ink, p: Palette) -> Rgba {
    match ink {
        Ink::Special => rgb(Color::QUICK.0),
        Ink::FirstCollection => rgb(Color::of_collection(0).0),
        Ink::SecondCollection => rgb(Color::of_collection(1).0),
        Ink::Panel => p.window,
        Ink::Text => p.label,
    }
}

/// Draws the scene in the middle of the area, and smaller if there is not enough space.
fn draw(shapes: &[Shape], area: Bounds<Pixels>, p: Palette, window: &mut Window, cx: &mut App) {
    let (width, height) = (SIZE.0 as f32, SIZE.1 as f32);
    let scale = (f32::from(area.size.width) / width).min(1.0);
    let middle = area.center();
    let at = |place: Point| {
        point(
            middle.x + px((place.x as f32 - width / 2.0) * scale),
            middle.y + px((place.y as f32 - height / 2.0) * scale),
        )
    };
    let length = |value: f64| px(value as f32 * scale);
    let place = |frame: Rect| {
        let origin = at(Point::new(frame.x, frame.y));
        Bounds::new(origin, size(length(frame.width), length(frame.height)))
    };
    for shape in shapes.iter().filter(|shape| shape.opacity > 0.0) {
        let color = color(shape.color, p);
        let color = color.alpha(color.a * shape.opacity as f32);
        match &shape.kind {
            Kind::Plate { frame, radius } => {
                let plate = fill(place(*frame), color);
                window.paint_quad(plate.corner_radii(length(*radius)));
            }
            Kind::Outline {
                frame,
                radius,
                dashed: false,
            } => {
                let half = length(0.6);
                let line = quad(
                    place(*frame).dilate(half),
                    length(*radius) + half,
                    clear(),
                    length(1.2),
                    color,
                    BorderStyle::Solid,
                );
                window.paint_quad(line);
            }
            Kind::Outline { frame, radius, .. } => {
                let path = PathBuilder::stroke(length(1.2));
                let mut path = path.dash_array(&[length(4.0), length(3.0)]);
                round_plate(&mut path, place(*frame), length(*radius));
                if let Ok(path) = path.build() {
                    window.paint_path(path, color);
                }
            }
            Kind::Line {
                start,
                end,
                progress,
            } => {
                let mut path =
                    PathBuilder::default().with_style(PathStyle::Stroke(StrokeOptions {
                        line_width: 1.6 * scale,
                        line_cap: LineCap::Round,
                        line_join: LineJoin::Round,
                        ..StrokeOptions::default()
                    }));
                path.move_to(at(*start));
                let steps = (24.0 * progress).ceil().max(1.0);
                for step in 1..=steps as u32 {
                    let time = progress * f64::from(step) / steps;
                    path.line_to(at(on_line(*start, *end, time)));
                }
                if let Ok(path) = path.build() {
                    window.paint_path(path, color);
                }
            }
            Kind::Text(text, center) => {
                let run = text_run(text.len(), MEDIUM, color);
                let text = SharedString::from(text.clone());
                let system = window.text_system().clone();
                let line = system.shape_line(text, px(10.0 * scale), &[run], None);
                let height = px(14.0 * scale);
                let center = at(*center);
                let origin = point(center.x - line.width() / 2.0, center.y - height / 2.0);
                let _ = line.paint(origin, height, TextAlign::Left, None, window, cx);
            }
        }
    }
}

/// A point on the curve that leaves the first point downwards and arrives at the second one from above.
fn on_line(start: Point, end: Point, time: f64) -> Point {
    let middle = (start.y + end.y) / 2.0;
    let rest = 1.0 - time;
    let [first, second, third, last] = [
        rest.powi(3),
        3.0 * rest * rest * time,
        3.0 * rest * time * time,
        time.powi(3),
    ];
    Point::new(
        (first + second) * start.x + (third + last) * end.x,
        first * start.y + (second + third) * middle + last * end.y,
    )
}

/// A rectangle with round corners, clockwise from its left upper corner.
fn round_plate(path: &mut PathBuilder, area: Bounds<Pixels>, radius: Pixels) {
    let (left, top, right, bottom) = (area.left(), area.top(), area.right(), area.bottom());
    path.move_to(point(left + radius, top));
    for (from, to) in [
        (point(right - radius, top), point(right, top + radius)),
        (point(right, bottom - radius), point(right - radius, bottom)),
        (point(left + radius, bottom), point(left, bottom - radius)),
        (point(left, top + radius), point(left + radius, top)),
    ] {
        path.line_to(from);
        path.arc_to(point(radius, radius), px(0.0), false, true, to);
    }
    path.close();
}
