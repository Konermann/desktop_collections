//! Which apps follow each other. The collections stand around the circle, and the lines between their
//! apps are wider the more often somebody goes there.
use super::charts::{HEADING, chart};
use super::ring::{Line, Ring};
use super::{Settings, words};
use crate::activity::{Key, Place};
use crate::icons::growing_icon;
use crate::motion::Kind;
use crate::settings::widgets::{CORNER, Help, control, row};
use gpui::{
    AnyElement, Bounds, Context, LineCap, MouseMoveEvent, PathBuilder, PathStyle, Pixels, Point,
    Rgba, SharedString, StrokeOptions, Window, canvas, div, linear_color_stop, linear_gradient,
    point, prelude::*, px, rgb, size,
};
use std::collections::BTreeMap;
use std::f64::consts::PI;

const LARGEST: f32 = 380.0;
/// Space around the picture.
const EDGE: f32 = 10.0;
const ICON: f32 = 26.0;
/// The space around an icon that belongs to it.
const PLACE: f32 = 36.0;
/// How much the icon under the pointer grows.
const GROWTH: f32 = 0.15;

/// How strong a line is, and how much an icon and its name stand out.
#[derive(Clone, Copy, PartialEq, Eq, PartialOrd, Ord)]
pub enum Light {
    Line([Place; 2]),
    /// An icon that is not part of what the pointer shows.
    Faded(Place),
    Large(Place),
}

fn side(width: f32) -> f32 {
    (width - 2.0 * EDGE).min(LARGEST)
}

pub fn height(width: f32) -> f32 {
    HEADING + side(width) + 2.0 * EDGE
}

/// The app at this place in the picture.
pub fn node_at(ring: &Ring, picture: Bounds<Pixels>, place: Point<Pixels>) -> Option<usize> {
    let circle = Circle::new(picture.size.width.into());
    let distance = |angle: f64| {
        let way = circle.point(angle, circle.radius) - place;
        f32::from(way.x.abs().max(way.y.abs()))
    };
    let nodes = ring.nodes.iter().map(|node| distance(node.angle));
    let nearest = nodes
        .enumerate()
        .min_by(|one, other| one.1.total_cmp(&other.1));
    nearest
        .filter(|(_, distance)| *distance < PLACE / 2.0)
        .map(|(index, _)| index)
}

impl Settings {
    pub(super) fn ring_chart(&mut self, window: &mut Window, cx: &mut Context<Self>) -> AnyElement {
        let p = self.palette;
        let side = side((super::page_width(window) - super::GAP) / 2.0);
        let shown = self.shown_nodes();
        let fact = self.fact_about_ring(&shown);
        let me = &mut self.activity;
        if me.ring.lines.is_empty() {
            let nothing = "No ways between apps in this time.";
            let nothing = div()
                .p(px(14.0))
                .rounded(px(CORNER))
                .bg(p.card)
                .text_color(p.secondary)
                .child(nothing);
            return chart("From app to app", fact, nothing, p);
        }

        let is_part = |node: usize| {
            shown.contains(&node)
                || me
                    .ring
                    .neighbors(node)
                    .any(|(other, _)| shown.contains(&other))
        };
        let mut goals = BTreeMap::new();
        let nodes = &me.ring.nodes;
        for line in &me.ring.lines {
            let is_shown = shown.contains(&line.start) || shown.contains(&line.end);
            let strength = match is_shown {
                _ if shown.is_empty() => 0.42,
                true => 0.85,
                false => 0.07,
            };
            let ends = [line.start, line.end].map(|node| nodes[node].place);
            goals.insert(Light::Line(ends), strength);
        }
        for (index, node) in nodes.iter().enumerate() {
            if shown.contains(&index) {
                goals.insert(Light::Large(node.place), 1.0);
            } else if !shown.is_empty() && !is_part(index) {
                goals.insert(Light::Faded(node.place), 1.0);
            }
        }
        me.lights.goals = goals;
        me.lights.animate(|_| Kind::Highlight, window, cx);
        // Without the pointer, the shown apps belong to the filter, and nothing moves.
        let is_travelling = me.pointed_app.is_some() && !shown.is_empty() && !cx.reduce_motion();
        if is_travelling {
            window.request_animation_frame();
        }

        let circle = Circle::new(side);
        let icons = 0..self.activity.ring.nodes.len();
        let icons: Vec<AnyElement> = icons.map(|node| self.node(node, circle, cx)).collect();
        let picture = div()
            .id("activity-ring")
            .relative()
            .size(px(side))
            .on_mouse_move(cx.listener(|me, event: &MouseMoveEvent, _, cx| {
                me.point_at_app(Some(event.position), cx);
            }))
            .on_hover(cx.listener(|me, is_there: &bool, _, cx| {
                if !is_there {
                    me.point_at_app(None, cx);
                }
            }))
            .child(
                self.lines(circle, &shown, is_travelling)
                    .absolute()
                    .inset_0(),
            )
            .children(icons);
        let picture = row()
            .justify_center()
            .p(px(EDGE))
            .rounded(px(CORNER))
            .bg(p.card)
            .child(picture);
        chart("From app to app", fact, picture, p)
    }

    /// Under the pointer, here or in the list of apps. Without any, the chosen app.
    fn shown_nodes(&self) -> Vec<usize> {
        let me = &self.activity;
        let pointed = me.pointed_app.and_then(|pointed| pointed.node);
        let mut nodes = me.ring.nodes.iter();
        if let Some(node) = nodes.position(|node| Some(node.place) == pointed) {
            return vec![node];
        }
        let app = me.pointed_app.map(|pointed| pointed.app).or(me.filter.app);
        let nodes = me.ring.nodes.iter().enumerate();
        nodes
            .filter(|(_, node)| Some(node.place.app) == app)
            .map(|(index, _)| index)
            .collect()
    }

    fn fact_about_ring(&self, shown: &[usize]) -> String {
        let me = &self.activity;
        let ring = &me.ring;
        let name = |node: usize| self.used_app(ring.nodes[node].place.app).name;
        if let [node] = shown {
            let neighbors: Vec<String> = ring
                .neighbors(*node)
                .take(2)
                .map(|(other, count)| format!("{} {}", name(other), words::times(count)))
                .collect();
            let group = me.group(ring.nodes[*node].place.collection);
            let place = group.map_or(String::new(), |group| format!(" in {}", group.name));
            return format!("{}{place}: {}", name(*node), neighbors.join(", "));
        }
        ring.lines.first().map_or_else(
            || "Nothing yet".to_owned(),
            |line| {
                let (start, end) = (name(line.start), name(line.end));
                format!("Most often between {start} and {end}")
            },
        )
    }

    fn node(&self, index: usize, circle: Circle, cx: &Context<Self>) -> AnyElement {
        let p = self.palette;
        let me = &self.activity;
        let node = me.ring.nodes[index];
        let place = node.place;
        let key = place.app;
        let app = self.used_app(key);
        let is_chosen = me.filter.app == Some(key);
        let large = me.lights.get(&Light::Large(place)) as f32;
        let faded = me.lights.get(&Light::Faded(place)) as f32;
        let growth = GROWTH * Kind::Lean.strength() as f32;
        let length = (ICON * 0.9) * (1.0 + growth * large);
        let icon = growing_icon(
            &self.theme,
            &app.icon,
            &app.name,
            length,
            ICON * (1.0 + growth),
            1.0 - 0.65 * faded,
            p,
        );
        let neighbors = me.ring.neighbors(index).take(3).map(|(other, count)| {
            let other = self.used_app(me.ring.nodes[other].place.app);
            format!("{} {count}", other.name)
        });
        let neighbors: Vec<String> = neighbors.collect();
        let center = circle.point(node.angle, circle.radius);
        let choose = move |me: &mut Self, _, _: &mut Window, _: &mut Context<Self>| {
            me.activity
                .choose(|filter| filter.app = (!is_chosen).then_some(key));
        };
        // After a click, there can be another app at this position.
        let collection = place.collection.map_or(0, |key| key.0);
        let id = SharedString::from(format!("activity-node-{:x}-{collection:x}", key.0));
        control(id, app.name.clone(), true, Help::None, p, cx, choose)
            .aria_value(neighbors.join(", "))
            .absolute()
            .left(center.x - px(PLACE / 2.0))
            .top(center.y - px(PLACE / 2.0))
            .size(px(PLACE))
            .justify_center()
            .rounded(px(9.0))
            .child(icon)
            .into_any_element()
    }

    /// The collections at the outside, the lines, and dots that go along the lines of the shown apps.
    fn lines(&self, circle: Circle, shown: &[usize], is_travelling: bool) -> gpui::Canvas<()> {
        let p = self.palette;
        let me = &self.activity;
        let color = |collection: Option<Key>| {
            me.group(collection)
                .map_or(p.ink(0.35), |group| rgb(group.color.0))
        };
        let arcs: Vec<(f64, f64, Rgba)> = me
            .ring
            .arcs
            .iter()
            .map(|arc| (arc.start, arc.end, color(arc.collection)))
            .collect();
        let highest = me.ring.lines.first().map_or(1, |line| line.count).max(1) as f32;
        let ends = |ring: &Ring, line: &Line| [line.start, line.end].map(|node| ring.nodes[node]);
        let seconds = me.start.elapsed().as_secs_f64();
        let lines: Vec<DrawnLine> = me
            .ring
            .lines
            .iter()
            .rev()
            .map(|line| {
                let nodes = ends(&me.ring, line);
                let is_shown = shown.contains(&line.start) || shown.contains(&line.end);
                DrawnLine {
                    curve: circle.curve(nodes.map(|node| node.angle)),
                    width: 1.0 + 6.0 * (line.count as f32 / highest).sqrt(),
                    colors: nodes.map(|node| color(node.place.collection)),
                    strength: me.lights.get(&Light::Line(nodes.map(|node| node.place))) as f32,
                    dots: (is_travelling && is_shown).then(|| {
                        let is_forward = shown.contains(&line.start);
                        [0.0, 0.5].map(|start| {
                            let progress = (seconds * 0.55 + start).fract();
                            let place = if is_forward { progress } else { 1.0 - progress };
                            (place, (progress * PI).sin() as f32)
                        })
                    }),
                }
            })
            .collect();
        let (scroll, place) = (self.scroll.clone(), me.circle.clone());
        canvas(
            move |area, _, _| place.set(Bounds::new(area.origin - scroll.offset(), area.size)),
            move |area, (), window, _| {
                for (start, end, color) in &arcs {
                    circle.paint_arc(area, *start, *end, *color, window);
                }
                for line in &lines {
                    line.paint(area, window);
                }
            },
        )
    }
}

struct DrawnLine {
    curve: [Point<Pixels>; 4],
    width: f32,
    colors: [Rgba; 2],
    strength: f32,
    /// The places on the line, from 0 to 1, and how visible they are.
    dots: Option<[(f64, f32); 2]>,
}

impl DrawnLine {
    fn paint(&self, area: Bounds<Pixels>, window: &mut Window) {
        let [start, first, second, end] = self.curve.map(|place| area.origin + place);
        let mut path = stroke(self.width);
        path.move_to(start);
        path.cubic_bezier_to(end, first, second);
        if let Ok(path) = path.build() {
            // The colors change on the way from one collection to the other.
            let way = end - start;
            let angle = f32::from(way.x).atan2(-f32::from(way.y)).to_degrees();
            let [from, to] = self
                .colors
                .map(|color| color.alpha(color.a * self.strength));
            let gradient = linear_gradient(
                angle.rem_euclid(360.0),
                linear_color_stop(from, 0.0),
                linear_color_stop(to, 1.0),
            );
            window.paint_path(path, gradient);
        }
        for (place, strength) in self.dots.into_iter().flatten() {
            let center = area.origin + point_on(self.curve, place);
            let radius = px(2.2);
            let dot = Bounds::new(
                center - point(radius, radius),
                size(radius * 2.0, radius * 2.0),
            );
            let color = rgb(0xffffff).alpha(0.95 * strength);
            window.paint_quad(gpui::fill(dot, color).corner_radii(radius));
        }
    }
}

fn point_on(curve: [Point<Pixels>; 4], t: f64) -> Point<Pixels> {
    let s = 1.0 - t;
    let weights = [s * s * s, 3.0 * s * s * t, 3.0 * s * t * t, t * t * t];
    let parts = curve.into_iter().zip(weights);
    parts.fold(Point::default(), |sum, (place, weight)| {
        sum + point(place.x * weight as f32, place.y * weight as f32)
    })
}

fn stroke(width: f32) -> PathBuilder {
    PathBuilder::default().with_style(PathStyle::Stroke(StrokeOptions {
        line_width: width,
        line_cap: LineCap::Round,
        ..StrokeOptions::default()
    }))
}

/// The circle that the icons stand on, with a thin one outside for the collections.
#[derive(Clone, Copy)]
struct Circle {
    center: f32,
    radius: f32,
    outside: f32,
}

impl Circle {
    fn new(side: f32) -> Self {
        let outside = side / 2.0 - 3.0;
        Self {
            center: side / 2.0,
            radius: outside - 26.0,
            outside,
        }
    }

    fn point(self, angle: f64, distance: f32) -> Point<Pixels> {
        let (sin, cos) = angle.sin_cos();
        point(
            px(self.center + distance * sin as f32),
            px(self.center - distance * cos as f32),
        )
    }

    /// Bends through the middle, so that lines with a similar way come together there.
    fn curve(self, [start, end]: [f64; 2]) -> [Point<Pixels>; 4] {
        let edge = self.radius - ICON / 2.0 - 2.0;
        [
            self.point(start, edge),
            self.point(start, edge * 0.3),
            self.point(end, edge * 0.3),
            self.point(end, edge),
        ]
    }

    fn paint_arc(
        self,
        area: Bounds<Pixels>,
        start: f64,
        end: f64,
        color: Rgba,
        window: &mut Window,
    ) {
        let mut path = stroke(4.0);
        // One piece must not be longer than half of the circle.
        let middle = (start + end) / 2.0;
        path.move_to(area.origin + self.point(start, self.outside));
        for angle in [middle, end] {
            let radius = px(self.outside);
            let to = area.origin + self.point(angle, self.outside);
            path.arc_to(point(radius, radius), px(0.0), false, true, to);
        }
        if let Ok(path) = path.build() {
            window.paint_path(path, color);
        }
    }
}
