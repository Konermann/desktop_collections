//! Changes finished pictures: what is lit, and what leans, slides, glides or floats.
use super::floating::Floating;
use super::mark::{Cover, Id, Lean, Mark, opacity};
use super::moving::{Area, Group, Level, move_groups};
use super::resting::{self, PAUSE};
use super::wheel::{self, Wheel};
use crate::motion::{Kind, Soft, lean};
use gpui::{
    Bounds, Canvas, Corners, DispatchPhase, MouseButton, MouseDownEvent, MouseExitEvent,
    MouseMoveEvent, MouseUpEvent, Pixels, Point, Quad, Rgba, ScaledPixels, Scene, ScrollEvent,
    Window, canvas, point,
};
use gpui_platform_linux::{Changes, Drawing, SceneEffects};
use std::array;
use std::cell::RefCell;
use std::collections::BTreeMap;
use std::rc::Rc;
use std::time::Instant;

/// How much something shrinks while it is pressed.
const SINKING: f64 = 0.025;
/// There is a line between two rows. The highlight waits that long for the next one.
const WAITING: f64 = 0.06;
/// After a break, nothing should jump.
const LONGEST_STEP: f64 = 1.0 / 30.0;
/// Nobody would see the rest of a way, in points, or of a color.
const SHORT: f64 = 0.02;
const FAINT: f64 = 0.004;

/// A mark in a picture.
struct Found {
    level: Level,
    mark: Mark,
    area: Area,
    is_pointed_at: bool,
    /// What lies above it.
    covers: Vec<(Level, Area)>,
}

#[derive(Default)]
struct Leaning {
    /// To the right and down, in points.
    way: [Soft<f64>; 2],
    press: Soft<f64>,
}

/// The color behind the row or the control under the pointer.
#[derive(Default)]
struct Highlight {
    row: Id,
    opacity: Soft<f64>,
    /// For so many seconds, the pointer is not at its row anymore.
    left_for: Option<f64>,
    /// How far its left, top, right and bottom edge still are from those of the row, in points.
    edges: [Soft<f64>; 4],
}

impl Highlight {
    /// Whether the pointer is there, or could still come to the row beside it.
    fn is_wanted(&self) -> bool {
        self.left_for.is_none_or(|seconds| seconds < WAITING)
    }
}

struct Knob {
    /// Its edges in the track, in points.
    place: [f64; 4],
    /// How far they still are from there.
    edges: [Soft<f64>; 4],
}

#[derive(Default)]
pub struct Effects {
    /// If somebody does not want motion, only the highlight is left.
    is_still: bool,
    pointer: Option<Point<f32>>,
    /// As long as the button of the mouse is held. Until then, only what is there reacts, like the slider that
    /// somebody drags.
    pressed_at: Option<Point<f32>>,
    /// For so many more seconds, nothing reacts to the pointer, because the page scrolls below it.
    scrolls_for: f64,
    leaning: BTreeMap<Id, Leaning>,
    highlights: Vec<Highlight>,
    /// How much of the way is left for everything that is new. Nothing before the first page. That one is
    /// there at once.
    arrivals: Option<BTreeMap<Id, Soft<f64>>>,
    knobs: BTreeMap<Id, Knob>,
    /// How much is left until a picture has turned into the one after it.
    fades: BTreeMap<Id, Soft<f64>>,
    floating: Option<Rc<RefCell<dyn Floating>>>,
    wheel: Rc<RefCell<Wheel>>,
    is_moving: bool,
    /// As long as something moves.
    last_step: Option<Instant>,
}

/// Tells the effects and all areas where the pointer is. Belongs into the outermost element of a window,
/// before everything else.
pub fn follow_pointer(effects: &Rc<RefCell<Effects>>) -> Canvas<()> {
    let effects = effects.clone();
    canvas(
        |_, _, _| {},
        move |_, (), window, _| {
            let me = effects.clone();
            window.on_mouse_event(move |event: &MouseMoveEvent, phase, window, cx| {
                if phase == DispatchPhase::Capture {
                    resting::enter(true, cx);
                    let is_pressed = event.pressed_button == Some(MouseButton::Left);
                    me.borrow_mut()
                        .point_at(Some(event.position), is_pressed, window);
                }
            });
            let me = effects.clone();
            window.on_mouse_event(move |_: &MouseExitEvent, phase, window, cx| {
                if phase == DispatchPhase::Capture {
                    resting::enter(false, cx);
                    me.borrow_mut().point_at(None, false, window);
                }
            });
            let me = effects.clone();
            window.on_mouse_event(move |event: &MouseDownEvent, phase, window, _| {
                if phase == DispatchPhase::Capture && event.button == MouseButton::Left {
                    me.borrow_mut().press(Some(event.position), window);
                }
            });
            let me = effects.clone();
            window.on_mouse_event(move |event: &MouseUpEvent, phase, window, _| {
                if phase == DispatchPhase::Capture && event.button == MouseButton::Left {
                    me.borrow_mut().press(None, window);
                }
            });
            let line = window.line_height();
            window.on_mouse_event(move |event: &ScrollEvent, phase, window, cx| {
                if phase == DispatchPhase::Capture {
                    resting::scroll(window, cx);
                    effects.borrow_mut().scroll(window);
                    wheel::turn(&effects.borrow().wheel, event, line, window, cx);
                }
            });
        },
    )
}

impl Effects {
    pub fn set_still(&mut self, is_still: bool) {
        self.is_still = is_still;
    }

    pub fn set_floating(&mut self, floating: Rc<RefCell<dyn Floating>>) {
        self.floating = Some(floating);
    }

    fn point_at(&mut self, place: Option<Point<Pixels>>, is_pressed: bool, window: &Window) {
        let place = place.map(|place| place.map(f32::from));
        // Nobody says when the button comes up after somebody has moved the window by its title.
        let was_released = !is_pressed && self.pressed_at.take().is_some();
        if self.pointer != place || was_released {
            self.pointer = place;
            self.wake(window);
        }
    }

    fn press(&mut self, place: Option<Point<Pixels>>, window: &Window) {
        self.pressed_at = place.map(|place| place.map(f32::from));
        self.wake(window);
    }

    /// The place that everything reacts to.
    fn place(&self) -> Option<Point<f32>> {
        self.pressed_at.or(self.pointer)
    }

    /// What is below the pointer then changes so fast that nothing should react to it.
    fn scroll(&mut self, window: &Window) {
        self.scrolls_for = PAUSE;
        self.wake(window);
    }

    /// Asks for one more picture. As long as something moves, the next ones come by themselves.
    fn wake(&mut self, window: &Window) {
        if !std::mem::replace(&mut self.is_moving, true) {
            window.on_next_frame(|_, _| {});
        }
    }

    fn step(&mut self, scene: &mut Scene, scale: f32, seconds: f64) -> Changes {
        self.scrolls_for = (self.scrolls_for - seconds).max(0.0);
        self.is_moving = self.scrolls_for > 0.0;
        let marks = self.find_marks(scene, scale);
        self.highlight(scene, &marks, scale, seconds);
        self.slide_knobs(scene, &marks, scale, seconds);
        let mut groups = self.float(&marks, scale);
        groups.extend(self.arrive(&marks, scale, seconds));
        groups.extend(self.fade(&marks, seconds));
        groups.extend(self.lean(&marks, scale, seconds));
        groups.extend(self.color(&marks));
        groups.retain(Group::changes_something);
        Changes {
            shifts: move_groups(scene, groups),
            drawing: self.glass(scene, &marks, scale),
        }
    }

    /// From the lowest to the highest.
    fn find_marks(&self, scene: &Scene, scale: f32) -> Vec<Found> {
        let pointer = self
            .place()
            .filter(|_| self.scrolls_for == 0.0)
            .map(|place| place.map(|value| ScaledPixels(value * scale)));
        let find = |(index, quad): (usize, &Quad)| {
            let visible = quad.bounds.intersect(&quad.content_mask.bounds);
            Some(Found {
                level: Level {
                    index,
                    order: quad.order,
                },
                mark: Mark::read(quad)?,
                area: quad.bounds,
                is_pointed_at: pointer.is_some_and(|place| visible.contains(&place)),
                covers: Vec::new(),
            })
        };
        let mut marks: Vec<_> = scene.quads.iter().enumerate().filter_map(find).collect();
        let covers = marks.iter().filter_map(|found| match found.mark {
            Mark::Cover(cover) => Some((found.level, found.area, cover, found.is_pointed_at)),
            _ => None,
        });
        let covers: Vec<_> = covers.collect();
        for found in &mut marks {
            for (level, area, cover, is_pointed_at) in &covers {
                if level.index > found.level.index && area.intersects(&found.area) {
                    found.covers.push((*level, *area));
                    found.is_pointed_at &= match cover {
                        Cover::Glass => true,
                        Cover::Solid => !is_pointed_at,
                        Cover::Alone => false,
                    };
                }
            }
        }
        marks
    }

    /// One highlight slides from row to row. While the page scrolls, it is gone. Then it comes back at the
    /// row below the pointer.
    fn highlight(&mut self, scene: &mut Scene, marks: &[Found], scale: f32, seconds: f64) {
        let feel = Kind::Highlight.feel();
        let row = |id: Id| {
            marks.iter().find_map(|found| match found.mark {
                Mark::Highlight {
                    id: other, color, ..
                } if other == id => Some((found, color)),
                _ => None,
            })
        };
        // They are in the place of a row that is gone.
        self.highlights
            .retain(|highlight| row(highlight.row).is_some());
        for highlight in &mut self.highlights {
            highlight.left_for = Some(highlight.left_for.unwrap_or_default() + seconds);
        }
        for found in marks.iter().filter(|found| found.is_pointed_at) {
            let Mark::Highlight { id, .. } = found.mark else {
                continue;
            };
            // One that is on its way out stays at its row.
            let mut others = self.highlights.iter();
            let known = others
                .position(|other| other.row.is_beside(id) && other.is_wanted())
                .or_else(|| self.highlights.iter().position(|other| other.row == id));
            let mut highlight = known.map_or_else(
                || Highlight {
                    row: id,
                    ..Highlight::default()
                },
                |index| self.highlights.swap_remove(index),
            );
            self.highlights.retain(|other| other.row != id);
            if let Some((old, _)) = row(highlight.row).filter(|_| !self.is_still) {
                let (old, new) = (edges(old.area), edges(found.area));
                for (index, edge) in highlight.edges.iter_mut().enumerate() {
                    edge.value += f64::from((old[index] - new[index]) / scale);
                }
            }
            highlight.row = id;
            highlight.left_for = None;
            self.highlights.push(highlight);
        }
        for highlight in &mut self.highlights {
            let is_wanted = highlight.is_wanted();
            // It still has to go if the pointer has left.
            self.is_moving |= is_wanted && highlight.left_for.is_some();
            let goal = f64::from(is_wanted);
            self.is_moving |= highlight.opacity.approach(goal, feel.time, seconds, FAINT);
            for edge in &mut highlight.edges {
                self.is_moving |= edge.approach(0.0, feel.time, seconds, SHORT);
            }
        }
        let is_visible = |highlight: &Highlight| highlight.opacity != Soft::default();
        self.highlights
            .retain(|highlight| highlight.is_wanted() || is_visible(highlight));
        for highlight in &self.highlights {
            let Some((found, color)) = row(highlight.row) else {
                continue;
            };
            let Mark::Highlight { radius, inset, .. } = found.mark else {
                continue;
            };
            let edges = with_edges(edges(found.area), highlight.edges, scale);
            // A button that gets another color gets all of it.
            let strength = if color.a > 0.9 { 1.0 } else { feel.strength };
            let share = (highlight.opacity.value * strength) as f32;
            let quad = &mut scene.quads[found.level.index];
            quad.bounds = area(edges).dilate(ScaledPixels(-(inset * scale).round()));
            quad.background = color.alpha((color.a * share).min(1.0)).into();
            quad.border_color = Rgba::default().into();
            quad.corner_radii = Corners::all(ScaledPixels(radius * scale));
        }
    }

    /// Text and symbols get their other color together with the highlight behind them.
    fn color(&self, marks: &[Found]) -> Vec<Group> {
        let colored = marks.iter().filter_map(|found| {
            let Mark::Ink { id, color } = found.mark else {
                return None;
            };
            let mut highlights = self.highlights.iter();
            let highlight = highlights.find(|highlight| highlight.row == id)?;
            let mut group = Group::new(Some(found.level), found.area, Point::default());
            group.ink = Some((color, highlight.opacity.value as f32));
            group.covers.clone_from(&found.covers);
            Some(group)
        });
        colored.collect()
    }

    /// Everything belongs to the highest part that it lies on, so nothing moves twice.
    fn float(&self, marks: &[Found], scale: f32) -> Vec<Group> {
        let Some(floating) = self.floating.as_ref().map(|floating| floating.borrow()) else {
            return Vec::new();
        };
        let moves = floating.is_moving();
        let mut groups = Vec::new();
        let mut above: Vec<(Level, Area)> = Vec::new();
        for found in marks.iter().rev() {
            let Mark::Floating(part) = found.mark else {
                continue;
            };
            let way = floating.way(part);
            let offset = way.offset.map(|value| {
                let pixels = value * scale;
                // At rest, text is on whole pixels again.
                if moves { pixels } else { pixels.round() }
            });
            let mut group = Group::new(Some(found.level), found.area, offset);
            group.shift.scale = way.scale;
            group.shift.opacity = way.opacity;
            if group.changes_something() {
                let touching = |(_, area): &&(Level, Area)| area.intersects(&found.area);
                group.covers.clone_from(&found.covers);
                group.covers.extend(above.iter().filter(touching));
                groups.push(group);
            }
            above.push((found.level, found.area));
        }
        groups
    }

    /// The glass moves and fades together with its page.
    fn glass(&self, scene: &Scene, marks: &[Found], scale: f32) -> Option<Drawing> {
        let mut floating = self.floating.as_ref()?.borrow_mut();
        let place = marks.iter().find(|found| found.mark == Mark::Glass);
        floating.set_visible(place.is_some());
        let quad = place?.level.index;
        let (shader, numbers) = floating.glass(scale);
        Some(Drawing {
            quad,
            opacity: opacity(&scene.quads[quad]),
            shader,
            numbers,
        })
    }

    /// Whatever is new glides to its place, and becomes visible on the way.
    fn arrive(&mut self, marks: &[Found], scale: f32, seconds: f64) -> Vec<Group> {
        let feel = Kind::Page.feel();
        let is_first = self.arrivals.is_none();
        let mut known = self.arrivals.take().unwrap_or_default();
        let mut arrivals = BTreeMap::new();
        let mut groups = Vec::new();
        for found in marks {
            let Mark::Arriving { id, from } = found.mark else {
                continue;
            };
            let left = match known.remove(&id) {
                Some(mut left) => {
                    self.is_moving |= left.approach(0.0, feel.time, seconds, FAINT);
                    left
                }
                None if is_first || self.is_still => Soft::default(),
                None => {
                    self.is_moving = true;
                    Soft::new(1.0)
                }
            };
            let way = from * scale * (left.value * feel.strength) as f32;
            let mut group = Group::new(Some(found.level), found.area, point(0.0, way));
            group.shift.opacity = 1.0 - left.value as f32;
            group.covers.clone_from(&found.covers);
            groups.push(group);
            arrivals.insert(id, left);
        }
        // An empty window still waits for its first page.
        self.arrivals = (!is_first || !arrivals.is_empty()).then_some(arrivals);
        groups
    }

    /// A picture turns into the one above it. What looks the same in both is nearly as visible as ever on
    /// the way.
    fn fade(&mut self, marks: &[Found], seconds: f64) -> Vec<Group> {
        let time = Kind::Highlight.time();
        let mut known = std::mem::take(&mut self.fades);
        let mut groups = Vec::new();
        for before in marks {
            let Mark::Before(id) = before.mark else {
                continue;
            };
            let mut others = marks.iter().filter(|other| other.mark == Mark::After(id));
            let Some(after) = others.next() else {
                continue;
            };
            let left = match known.remove(&id) {
                Some(mut left) => {
                    self.is_moving |= left.approach(0.0, time, seconds, FAINT);
                    left
                }
                None => {
                    self.is_moving = true;
                    Soft::new(1.0)
                }
            };
            let (gone, left_over) = (1.0 - left.value as f32, left.value as f32);
            let mut group = |found: &Found, opacity: f32| {
                let mut group = Group::new(Some(found.level), found.area, Point::default());
                group.shift.opacity = opacity;
                group.covers.clone_from(&found.covers);
                groups.push(group);
            };
            group(after, 1.0 - left_over * left_over);
            group(before, 1.0 - gone * gone);
            if let Some(group) = groups.last_mut() {
                group.covers.push((after.level, after.area));
            }
            self.fades.insert(id, left);
        }
        groups
    }

    fn lean(&mut self, marks: &[Found], scale: f32, seconds: f64) -> Vec<Group> {
        let (feel, click) = (Kind::Lean.feel(), Kind::Click.feel());
        let mut known = std::mem::take(&mut self.leaning);
        let mut groups = Vec::new();
        for found in marks {
            let Mark::Leaning {
                id,
                reach,
                lean: kind,
            } = found.mark
            else {
                continue;
            };
            let old = known.remove(&id);
            if old.is_none() && !found.is_pointed_at {
                continue;
            }
            let mut state = old.unwrap_or_default();
            let mut goals = [0.0; 2];
            let mut press = 0.0;
            if let Some(pointer) = self.place()
                && found.is_pointed_at
                && !self.is_still
            {
                let (origin, size) = (found.area.origin, found.area.size);
                let scale = f64::from(scale);
                let goal = |reach: f32, place: f32, start: ScaledPixels, length: ScaledPixels| {
                    let place = f64::from(place) * scale - f64::from(start.0);
                    let part = 2.0 * place / f64::from(length.0.max(1.0)) - 1.0;
                    // Text rests on whole pixels, where it is sharp.
                    let way = lean(part) * f64::from(reach) * feel.strength;
                    (way * scale).round() / scale
                };
                goals = [
                    goal(reach.0, pointer.x, origin.x, size.width),
                    goal(reach.1, pointer.y, origin.y, size.height),
                ];
                // A button comes up again if the pointer leaves it before that of the mouse does.
                let is_above = self.pointer.is_some_and(|place| {
                    let place = place.map(|value| ScaledPixels(value * scale as f32));
                    found.area.contains(&place)
                });
                press = f64::from(self.pressed_at.is_some() && is_above && kind == Lean::Whole);
            }
            let mut moves = state.press.approach(press, click.time, seconds, FAINT);
            for (way, goal) in state.way.iter_mut().zip(goals) {
                moves |= way.approach(goal, feel.time, seconds, SHORT);
            }
            self.is_moving |= moves;
            let ground = (kind == Lean::Content).then_some(found.level);
            let [across, down] = state.way.map(|way| {
                let pixels = way.value as f32 * scale;
                if moves { pixels } else { pixels.round() }
            });
            let mut group = Group::new(ground, found.area, point(across, down));
            group.shift.scale = 1.0 - (SINKING * click.strength * state.press.value) as f32;
            group.covers.clone_from(&found.covers);
            groups.push(group);
            if moves || found.is_pointed_at {
                self.leaning.insert(id, state);
            }
        }
        groups
    }

    /// The rectangle of a knob goes to its new place, and its content is there already.
    fn slide_knobs(&mut self, scene: &mut Scene, marks: &[Found], scale: f32, seconds: f64) {
        let time = Kind::Highlight.time();
        let mut known = std::mem::take(&mut self.knobs);
        for found in marks {
            let Mark::Knob(id) = found.mark else {
                continue;
            };
            let mut tracks = marks.iter().filter(|other| other.mark == Mark::Track(id));
            let Some(track) = tracks.next() else {
                continue;
            };
            let ends = edges(found.area);
            let start = edges(track.area);
            let place = array::from_fn(|index| f64::from((ends[index] - start[index % 2]) / scale));
            let mut knob = known.remove(&id).unwrap_or(Knob {
                place,
                edges: Default::default(),
            });
            let before = std::mem::replace(&mut knob.place, place);
            for (index, edge) in knob.edges.iter_mut().enumerate() {
                edge.value += before[index] - place[index];
                if self.is_still {
                    *edge = Soft::default();
                }
                self.is_moving |= edge.approach(0.0, time, seconds, SHORT);
            }
            let distances = knob.edges.map(|edge| edge.value as f32 * scale);
            self.knobs.insert(id, knob);
            if distances == [0.0; 4] {
                continue;
            }
            let below = scene.quads[..found.level.index].iter_mut();
            for quad in below.filter(|quad| quad.bounds == found.area) {
                // GPUI draws round corners apart from the rest, as parts of the same rectangle. Each edge
                // of a part goes along with the edge of the knob that is closer.
                let mask = &mut quad.content_mask.bounds;
                let part = edges(mask.intersect(&found.area));
                let far = |index: usize| (part[index] - ends[index]).abs();
                *mask = area(array::from_fn(|index| {
                    let other = (index + 2) % 4;
                    let way = (part[index] - ends[other]).abs();
                    part[index] + distances[if far(index) <= way { index } else { other }]
                }));
                quad.bounds = area(array::from_fn(|index| ends[index] + distances[index]));
            }
        }
    }
}

impl SceneEffects for Effects {
    fn is_moving(&self) -> bool {
        let floating = self.floating.as_ref();
        self.is_moving || floating.is_some_and(|floating| floating.borrow().is_moving())
    }

    fn apply(&mut self, scene: &mut Scene, scale_factor: f32) -> Changes {
        let now = Instant::now();
        // The first picture after a rest is only the beginning.
        let past = self
            .last_step
            .map_or(0.0, |last| (now - last).as_secs_f64());
        let changes = self.step(scene, scale_factor, past.min(LONGEST_STEP));
        self.last_step = self.is_moving.then_some(now);
        changes
    }
}

/// Left, top, right and bottom.
fn edges(area: Area) -> [f32; 4] {
    [area.left(), area.top(), area.right(), area.bottom()].map(|edge| edge.0)
}

/// The same with some way still to go. At rest, they are on whole pixels.
fn with_edges(mut edges: [f32; 4], ways: [Soft<f64>; 4], scale: f32) -> [f32; 4] {
    for (edge, way) in edges.iter_mut().zip(ways) {
        *edge = if way == Soft::default() {
            edge.round()
        } else {
            *edge + way.value as f32 * scale
        };
    }
    edges
}

fn area([left, top, right, bottom]: [f32; 4]) -> Area {
    let corner = |x, y| point(ScaledPixels(x), ScaledPixels(y));
    Bounds::from_corners(corner(left, top), corner(right, bottom))
}

#[cfg(test)]
mod tests {
    use super::super::floating::Way;
    use super::super::mark::tests::painted;
    use super::*;
    use crate::motion::{Feel, Feels, set_changes};
    use gpui::{Hsla, Underline, px, rgb, size};

    const FRAME: f64 = 1.0 / 60.0;

    fn place(x: f32, y: f32, width: f32, height: f32) -> Bounds<Pixels> {
        Bounds::new(point(px(x), px(y)), size(px(width), px(height)))
    }

    /// A box with two rows, 100 points below the upper edge of the window. The second row has a switch.
    fn page(down: f32, is_on: bool) -> Scene {
        let mut scene = Scene::default();
        let top = 100.0 + down;
        let mark = |mark, x, y, width, height, order| {
            painted(mark, place(x, top + y, width, height), 2.0, order)
        };
        let id = Id::new("box");
        let row = |index: usize| {
            let highlight = Mark::Highlight {
                id: id.row(index),
                radius: 7.0,
                inset: 3.0,
                color: rgb(0x007aff).alpha(0.1),
            };
            let leaning = Mark::Leaning {
                id: id.row(index),
                reach: (2.0, 1.0),
                lean: Lean::Content,
            };
            let y = 41.0 * index as f32;
            [
                mark(highlight, 200.0, y, 400.0, 40.0, 2),
                mark(leaning, 201.0, y + 1.0, 398.0, 38.0, 3),
            ]
        };
        let knob = if is_on { 574.0 } else { 552.0 };
        let white = |x, y, width, height, order| Quad {
            background: rgb(0xffffff).into(),
            ..mark(Mark::Knob(id), x, y, width, height, order)
        };
        let content = white(250.0, 10.0, 50.0, 20.0, 4);
        let thumb = white(knob, 53.0, 20.0, 16.0, 4);
        scene.quads = vec![white(200.0, 0.0, 400.0, 81.0, 1)];
        scene.quads.extend(row(0));
        scene.quads.extend(row(1));
        scene.quads.push(content);
        scene
            .quads
            .push(mark(Mark::Track(id), 550.0, 51.0, 46.0, 20.0, 4));
        scene.quads.push(thumb);
        scene
            .quads
            .push(mark(Mark::Knob(id), knob, 53.0, 20.0, 16.0, 4));
        scene
    }

    const BOX: usize = 0;
    const FIRST: usize = 1;
    const SECOND: usize = 3;
    const CONTENT: usize = 5;
    const THUMB: usize = 7;

    /// Where the first row leans as far as it can, to the right and up.
    const LEANING: Point<f32> = Point { x: 489.0, y: 111.5 };

    fn at(pointer: Point<f32>) -> Effects {
        Effects {
            pointer: Some(pointer),
            ..Effects::default()
        }
    }

    fn alpha(quad: &Quad) -> f32 {
        quad.background
            .as_solid()
            .map_or(1.0, |color: Hsla| color.a)
    }

    /// Draws the same page until everything rests. Returns the last picture and how many it took.
    fn rest(effects: &mut Effects, page: impl Fn() -> Scene) -> (Scene, usize) {
        for count in 1..400 {
            let mut scene = page();
            effects.step(&mut scene, 2.0, FRAME);
            if !effects.is_moving {
                return (scene, count);
            }
        }
        panic!("it should come to rest");
    }

    fn once(effects: &mut Effects, mut page: Scene) -> Scene {
        effects.step(&mut page, 2.0, FRAME);
        page
    }

    #[test]
    fn a_highlight_goes_if_the_pointer_leaves_the_window() {
        let mut effects = at(LEANING);
        rest(&mut effects, || page(0.0, false));
        effects.pointer = None;
        // The first picture after a rest is only the beginning. No other event follows it.
        effects.step(&mut page(0.0, false), 2.0, 0.0);
        assert!(effects.is_moving);
        let (scene, _) = rest(&mut effects, || page(0.0, false));
        assert!(alpha(&scene.quads[FIRST]) < 0.001);
    }

    #[test]
    fn nothing_reacts_behind_a_question() {
        let mut effects = at(LEANING);
        let covered = || {
            let mut scene = page(0.0, false);
            let window = place(0.0, 0.0, 980.0, 720.0);
            let cover = Mark::Cover(Cover::Alone);
            scene.quads.push(painted(cover, window, 2.0, 9));
            scene
        };
        let (scene, count) = rest(&mut effects, covered);
        assert!(count == 1 && effects.leaning.is_empty());
        assert!(alpha(&scene.quads[FIRST]) < 0.001);
    }

    #[test]
    fn highlight_slides_and_stays_with_its_row() {
        let mut effects = at(point(400.0, 120.0));
        // It becomes visible slowly at first.
        let scene = once(&mut effects, page(0.0, false));
        let start = alpha(&scene.quads[FIRST]);
        assert!(start > 0.0 && start < 0.01, "{start}");
        let (scene, _) = rest(&mut effects, || page(0.0, false));
        assert!((alpha(&scene.quads[FIRST]) - 0.1).abs() < 0.001);
        assert_eq!(
            scene.quads[FIRST].bounds,
            place(203.0, 103.0, 394.0, 34.0).scale(2.0)
        );

        effects.pointer = Some(point(400.0, 160.0));
        let scene = once(&mut effects, page(0.0, false));
        assert!(
            alpha(&scene.quads[FIRST]) < 0.001,
            "there is one highlight, not two"
        );
        let top = scene.quads[SECOND].bounds.top().0;
        assert!(top > 206.0 && top < 288.0, "it should be on its way: {top}");

        // The page is somewhere else.
        let (scene, _) = rest(&mut effects, || page(-20.0, false));
        assert_eq!(
            scene.quads[SECOND].bounds,
            place(203.0, 124.0, 394.0, 34.0).scale(2.0)
        );
        let scene = once(&mut effects, page(-25.0, false));
        assert_eq!(
            scene.quads[SECOND].bounds,
            place(203.0, 119.0, 394.0, 34.0).scale(2.0)
        );

        effects.pointer = None;
        let (scene, _) = rest(&mut effects, || page(0.0, false));
        assert!(alpha(&scene.quads[SECOND]) < 0.001 && effects.highlights.is_empty());
    }

    #[test]
    fn only_what_is_held_reacts() {
        let mut effects = at(point(400.0, 120.0));
        rest(&mut effects, || page(0.0, false));
        // Somebody drags from the first row to the second one.
        effects.pressed_at = effects.pointer;
        effects.pointer = Some(point(400.0, 160.0));
        let (scene, _) = rest(&mut effects, || page(0.0, false));
        assert!(alpha(&scene.quads[FIRST]) > 0.09 && alpha(&scene.quads[SECOND]) < 0.001);
        effects.pressed_at = None;
        let (scene, _) = rest(&mut effects, || page(0.0, false));
        assert!(alpha(&scene.quads[FIRST]) < 0.001 && alpha(&scene.quads[SECOND]) > 0.09);
    }

    #[test]
    fn button_comes_up_when_the_pointer_leaves_it() {
        let lean = Mark::Leaning {
            id: Id::new("open"),
            reach: (1.5, 1.0),
            lean: Lean::Whole,
        };
        let button = || {
            let area = place(200.0, 100.0, 90.0, 24.0);
            let label = Quad {
                background: rgb(0xffffff).into(),
                ..painted(lean, area, 2.0, 2)
            };
            let mut scene = Scene::default();
            scene.quads = vec![painted(lean, area, 2.0, 1), label];
            scene
        };
        let width = |scene: &Scene| f64::from(scene.quads[1].bounds.size.width.0);
        let mut effects = at(point(240.0, 110.0));
        effects.pressed_at = effects.pointer;
        let (scene, _) = rest(&mut effects, button);
        assert!((width(&scene) - 180.0 * (1.0 - SINKING)).abs() < 0.01);
        effects.pointer = Some(point(240.0, 150.0));
        let (scene, _) = rest(&mut effects, button);
        assert!((width(&scene) - 180.0).abs() < 0.001);
    }

    #[test]
    fn nothing_reacts_while_the_page_scrolls() {
        let mut effects = at(LEANING);
        rest(&mut effects, || page(0.0, false));
        let mut down = 0.0;
        for _ in 0..40 {
            effects.scrolls_for = PAUSE;
            down -= 1.0;
            let scene = once(&mut effects, page(down, false));
            assert!(effects.is_moving && alpha(&scene.quads[SECOND]) < 0.001);
        }
        assert!(effects.highlights.is_empty() && effects.leaning.is_empty());
        // The second row is below the pointer now. The highlight appears there, and does not come from the
        // first one.
        let mut shown = Vec::new();
        for _ in 0..12 {
            let scene = once(&mut effects, page(down, false));
            shown.push((
                alpha(&scene.quads[SECOND]) > 0.001,
                scene.quads[SECOND].bounds,
            ));
        }
        assert!(!shown[0].0 && shown[11].0);
        let row = place(203.0, 104.0, 394.0, 34.0).scale(2.0);
        let mut visible = shown.iter().filter(|(is_visible, _)| *is_visible);
        assert!(visible.all(|(_, bounds)| *bounds == row));
    }

    #[test]
    fn content_leans_toward_the_pointer() {
        let start = page(0.0, false).quads[CONTENT].bounds;
        let mut effects = at(LEANING);
        let moved = |scene: &Scene| {
            let way = scene.quads[CONTENT].bounds.origin - start.origin;
            way.map(|way| way.0)
        };
        // It never jumps, and ends on whole pixels.
        let first = moved(&once(&mut effects, page(0.0, false)));
        assert!(first.x > 0.0 && first.x < 0.2, "{first:?}");
        let (scene, _) = rest(&mut effects, || page(0.0, false));
        assert_eq!(moved(&scene), point(4.0, -2.0));
        assert_eq!(scene.quads[BOX].bounds, page(0.0, false).quads[BOX].bounds);
        // At the edge of the row, nothing jumps if the pointer goes on.
        effects.pointer = Some(point(598.5, 120.0));
        let (scene, _) = rest(&mut effects, || page(0.0, false));
        assert_eq!(moved(&scene), point(0.0, 0.0));

        effects.pointer = None;
        let (scene, _) = rest(&mut effects, || page(0.0, false));
        assert_eq!(scene.quads[CONTENT].bounds, start);
        assert!(effects.leaning.is_empty());
    }

    #[test]
    fn knobs_slide_only_when_they_change() {
        let mut effects = Effects::default();
        rest(&mut effects, || page(0.0, false));
        once(&mut effects, page(-30.0, false));
        assert!(!effects.is_moving, "scrolling should not move a knob");

        let scene = once(&mut effects, page(0.0, true));
        let left = scene.quads[THUMB].bounds.left().0;
        assert!(
            left > 1104.0 && left < 1110.0,
            "it should be on its way: {left}"
        );
        let (scene, _) = rest(&mut effects, || page(0.0, true));
        assert_eq!(scene.quads[THUMB].bounds.left().0, 1148.0);
    }

    #[test]
    fn new_pages_glide_in() {
        let arriving = |name: &'static str| {
            move || {
                let mut scene = page(0.0, false);
                let mark = Mark::Arriving {
                    id: Id::new(name),
                    from: 8.0,
                };
                let area = place(180.0, 50.0, 600.0, 600.0);
                scene.quads.insert(0, painted(mark, area, 2.0, 1));
                scene
            }
        };
        let mut effects = Effects::default();
        // An empty window comes first, for a moment.
        once(&mut effects, Scene::default());
        let (_, count) = rest(&mut effects, arriving("first"));
        assert!(count == 1, "the first page should be there at once");

        let look = |scene: &Scene| {
            let content = &scene.quads[CONTENT + 1];
            (content.bounds.top().0, alpha(content))
        };
        assert_eq!(
            look(&once(&mut effects, arriving("second")())),
            (236.0, 0.0)
        );
        let (top, visible) = look(&once(&mut effects, arriving("second")()));
        assert!(top > 235.0 && visible < 0.05, "{top}, {visible}");
        let (scene, _) = rest(&mut effects, arriving("second"));
        assert_eq!(look(&scene), (220.0, 1.0));
    }

    #[test]
    fn a_picture_turns_into_another_one() {
        let id = Id::new("switcher");
        let area = place(0.0, 0.0, 600.0, 200.0);
        let content = |x: f32, order| Quad {
            background: rgb(0xffffff).into(),
            ..painted(Mark::Glass, place(x, 40.0, 50.0, 50.0), 2.0, order)
        };
        let both = || {
            let mut scene = Scene::default();
            scene.quads = vec![
                painted(Mark::Before(id), area, 2.0, 1),
                content(100.0, 2),
                painted(Mark::After(id), area, 2.0, 3),
                content(120.0, 4),
            ];
            scene
        };
        let look = |scene: &Scene| [1, 3].map(|index| alpha(&scene.quads[index]));
        let mut effects = Effects::default();
        // At first, nothing has changed.
        assert_eq!(look(&once(&mut effects, both())), [1.0, 0.0]);
        let mut last = [1.0, 0.0];
        while effects.is_moving {
            let now = look(&once(&mut effects, both()));
            assert!(now[0] <= last[0] && now[1] >= last[1], "{last:?} {now:?}");
            // What is in both pictures never gets much darker.
            let visible = 1.0 - (1.0 - now[0]) * (1.0 - now[1]);
            assert!(visible > 0.93, "{visible}");
            last = now;
        }
        assert_eq!(last, [0.0, 1.0]);
        // Later, the old one is not there any more.
        let mut scene = both();
        scene.quads.drain(..2);
        effects.step(&mut scene, 2.0, FRAME);
        assert_eq!(alpha(&scene.quads[1]), 1.0);
        assert!(!effects.is_moving && effects.fades.is_empty());
    }

    /// An icon with a name, and a label above both.
    struct Parts {
        is_moving: bool,
        is_visible: bool,
    }

    impl Floating for Parts {
        fn is_moving(&self) -> bool {
            self.is_moving
        }

        fn set_visible(&mut self, is_visible: bool) {
            self.is_visible = is_visible;
        }

        fn way(&self, part: usize) -> Way {
            let (x, y, scale, opacity) = [
                (10.3, 0.0, 1.5, 1.0),
                (10.3, 0.0, 1.0, 0.5),
                (0.0, 20.0, 1.0, 1.0),
            ][part];
            Way {
                offset: point(x, y),
                scale,
                opacity,
            }
        }

        fn glass(&self, scale: f32) -> (&'static str, Vec<[f32; 4]>) {
            ("", vec![[scale; 4]])
        }
    }

    #[test]
    fn parts_float_above_the_glass() {
        let bubbles = || {
            let mut scene = Scene::default();
            let mut paint = |mark, x, y, width, height| {
                scene
                    .quads
                    .push(painted(mark, place(x, y, width, height), 2.0, 1));
            };
            let arriving = Mark::Arriving {
                id: Id::new("bubbles"),
                from: 8.0,
            };
            // Something that nobody has marked.
            let content = Mark::Track(Id::new("content"));
            paint(arriving, 0.0, 0.0, 600.0, 400.0);
            paint(Mark::Glass, 0.0, 0.0, 600.0, 400.0);
            paint(Mark::Floating(0), 116.0, 100.0, 48.0, 48.0);
            paint(content, 120.0, 104.0, 40.0, 40.0);
            paint(Mark::Floating(1), 98.0, 146.0, 84.0, 22.0);
            paint(content, 102.0, 150.0, 76.0, 14.0);
            paint(Mark::Floating(2), 90.0, 150.0, 100.0, 20.0);
            paint(content, 110.0, 152.0, 40.0, 16.0);
            scene
        };
        let parts = Rc::new(RefCell::new(Parts {
            is_moving: true,
            is_visible: false,
        }));
        let mut effects = Effects::default();
        effects.set_floating(parts.clone());
        assert!(SceneEffects::is_moving(&effects));
        // An empty window has no glass.
        assert!(
            effects
                .step(&mut Scene::default(), 2.0, FRAME)
                .drawing
                .is_none()
        );

        let mut scene = bubbles();
        let drawing = effects.step(&mut scene, 2.0, FRAME).drawing.unwrap();
        assert!(parts.borrow().is_visible && drawing.quad == 1);
        assert_eq!(drawing.numbers, [[2.0; 4]]);
        let bounds = |scene: &Scene, index: usize| scene.quads[index].bounds;
        // The icon also gets larger, around its middle. The name below only moves, and the label goes its
        // own way.
        let is_at = |index: usize, x: f32, y: f32, width: f32, height: f32| {
            let expected = edges(place(x, y, width, height).scale(2.0));
            let edges = edges(bounds(&scene, index)).into_iter().zip(expected);
            let is_same = edges
                .into_iter()
                .all(|(edge, other)| (edge - other).abs() < 0.001);
            assert!(is_same, "{:?}", bounds(&scene, index));
        };
        is_at(3, 120.3, 94.0, 60.0, 60.0);
        is_at(5, 112.3, 150.0, 76.0, 14.0);
        is_at(7, 110.0, 172.0, 40.0, 16.0);
        assert!((opacity(&scene.quads[5]) - 0.5).abs() < 0.001);

        // At rest, everything is on whole pixels.
        parts.borrow_mut().is_moving = false;
        let scene = once(&mut effects, bubbles());
        assert_eq!(
            bounds(&scene, 5),
            place(112.5, 150.0, 76.0, 14.0).scale(2.0)
        );
    }

    #[test]
    fn text_gets_the_color_of_its_button() {
        let id = Id::new("remove");
        let (red, white) = (rgb(0xd5363b), rgb(0xffffff));
        let button = || {
            let mut scene = Scene::default();
            let highlight = Mark::Highlight {
                id,
                radius: 6.0,
                inset: 0.0,
                color: red,
            };
            let area = place(200.0, 100.0, 90.0, 24.0);
            let marks = [highlight, Mark::Ink { id, color: white }];
            scene.quads = marks.map(|mark| painted(mark, area, 2.0, 1)).into();
            // One is on the button, and one beside it.
            let line = |x: f32| Underline {
                order: 2,
                pad: 0,
                bounds: place(x, 118.0, 40.0, 1.0).scale(2.0),
                content_mask: scene.quads[0].content_mask,
                color: red.into(),
                thickness: ScaledPixels(2.0),
                wavy: false.into(),
            };
            scene.underlines = vec![line(210.0), line(300.0)];
            scene
        };
        let colors = |scene: &Scene| {
            let lines = scene.underlines.iter();
            let colors: Vec<_> = lines.map(|line| Rgba::from(line.color).b).collect();
            [colors[0], colors[1], alpha(&scene.quads[0])]
        };
        let is_near = |colors: [f32; 3], expected: [f32; 3]| {
            let mut pairs = colors.into_iter().zip(expected);
            assert!(
                pairs.all(|(one, other)| (one - other).abs() < 0.01),
                "{colors:?}"
            );
        };
        // Weaker highlights are nothing for a button that turns red.
        let feel = |time, strength| Feel { time, strength };
        set_changes(&Feels::from([(Kind::Highlight, feel(0.35, 0.0))]));
        let mut effects = Effects::default();
        let (scene, _) = rest(&mut effects, button);
        is_near(colors(&scene), [red.b, red.b, 0.0]);
        effects.pointer = Some(point(240.0, 110.0));
        let scene = once(&mut effects, button());
        let [text, _, area] = colors(&scene);
        assert!(text > red.b && text < 0.4 && area > 0.0 && area < 0.1);
        let (scene, _) = rest(&mut effects, button);
        is_near(colors(&scene), [1.0, red.b, 1.0]);
        set_changes(&Feels::new());
    }

    #[test]
    fn everything_can_be_tuned() {
        let feel = |time, strength| Feel { time, strength };
        let mut effects = at(LEANING);
        let (_, usual) = rest(&mut effects, || page(0.0, false));
        set_changes(&Feels::from([
            (Kind::Lean, feel(0.3, 0.5)),
            (Kind::Highlight, feel(0.1, 2.0)),
        ]));
        let mut effects = at(LEANING);
        let (scene, count) = rest(&mut effects, || page(0.0, false));
        assert!(count < usual * 2 / 3, "{count} instead of {usual}");
        let start = page(0.0, false).quads[CONTENT].bounds.origin;
        let moved = scene.quads[CONTENT].bounds.origin - start;
        assert_eq!(moved, point(ScaledPixels(2.0), ScaledPixels(-1.0)));
        assert!((alpha(&scene.quads[FIRST]) - 0.2).abs() < 0.001);
        set_changes(&Feels::new());
    }

    #[test]
    fn without_motion_only_the_highlight_is_left() {
        let start = page(0.0, true);
        let mut effects = Effects {
            is_still: true,
            ..at(LEANING)
        };
        once(&mut effects, page(0.0, false));
        effects.pointer = Some(point(489.0, 152.5));
        let scene = once(&mut effects, page(0.0, true));
        assert_eq!(scene.quads[THUMB].bounds, start.quads[THUMB].bounds);
        assert_eq!(
            scene.quads[SECOND].bounds,
            place(203.0, 144.0, 394.0, 34.0).scale(2.0)
        );
        assert_eq!(scene.quads[CONTENT].bounds, start.quads[CONTENT].bounds);
    }
}
