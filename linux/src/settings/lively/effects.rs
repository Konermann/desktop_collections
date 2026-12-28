//! Changes finished pictures: where the light falls, and what leans, slides, glides or floats.
use super::floating::Floating;
use super::mark::{Cover, Id, Lean, Mark, opacity};
use super::moving::{Area, Group, Level, move_groups};
use super::spring::{Spring, Strength, approach};
use gpui::{
    Bounds, Canvas, Corners, DispatchPhase, MouseButton, MouseDownEvent, MouseExitEvent,
    MouseMoveEvent, MouseUpEvent, Pixels, Point, Quad, Rgba, ScaledPixels, Scene, Window, canvas,
    linear_color_stop, linear_gradient, point,
};
use gpui_platform_linux::{Changes, Drawing, SceneEffects, Shift};
use std::array;
use std::cell::RefCell;
use std::collections::BTreeMap;
use std::rc::Rc;
use std::time::Instant;

/// How far the light reaches, in points.
const REACH: f32 = 170.0;
/// How much of its color an edge gets below the pointer.
const BRIGHTNESS: f32 = 0.9;
/// The shader draws a linear gradient with an angle from here on as a light.
const FIRST_LIGHT: f32 = 1000.0;
/// How much something shrinks while it is pressed.
const SINKING: f32 = 0.05;
/// There is a line between two rows. The highlight waits that long for the next one.
const WAITING: f32 = 0.06;
/// How long something takes to appear.
const APPEARING: f32 = 0.18;

const LEAN: Strength = strength(260.0, 17.0);
const PRESS: Strength = strength(816.0, 31.0);
const SLIDE: Strength = strength(584.0, 40.0);
const GLIDE: Strength = strength(220.0, 22.0);

const fn strength(pull: f32, damping: f32) -> Strength {
    Strength { pull, damping }
}

/// A mark in a picture.
struct Found {
    level: Level,
    mark: Mark,
    area: Area,
    is_pointed_at: bool,
    /// What lies above it.
    covers: Vec<(Level, Area)>,
    /// Whether nothing but the cover should be used now.
    is_behind: bool,
}

#[derive(Default)]
struct Leaning {
    across: Spring,
    down: Spring,
    press: Spring,
}

/// The color behind the row or the control under the pointer.
struct Highlight {
    row: Id,
    opacity: f32,
    left_for: f32,
    /// How far its left, top, right and bottom edge still are from those of the row.
    edges: [Spring; 4],
}

struct Arrival {
    distance: Spring,
    opacity: f32,
}

struct Knob {
    /// Its edges in the track, in points.
    place: [f32; 4],
    /// How far they still are from there.
    edges: [Spring; 4],
}

#[derive(Default)]
pub struct Effects {
    /// If somebody does not want motion, only the light is left.
    is_still: bool,
    pointer: Option<Point<f32>>,
    is_pressed: bool,
    /// A bit behind the pointer.
    light: Point<f32>,
    brightness: f32,
    /// How much of the light is gone behind a question or a menu.
    dimmed: f32,
    /// For a moment after a click, the light reaches further. From 1 down to 0.
    flash: f32,
    leaning: BTreeMap<Id, Leaning>,
    highlights: Vec<Highlight>,
    /// Nothing before the first page. That one is there at once.
    arrivals: Option<BTreeMap<Id, Arrival>>,
    knobs: BTreeMap<Id, Knob>,
    floating: Option<Rc<RefCell<dyn Floating>>>,
    is_moving: bool,
    last_step: Option<Instant>,
}

/// Tells the effects where the pointer is. Belongs into the outermost element of a window.
pub fn follow_pointer(effects: &Rc<RefCell<Effects>>) -> Canvas<()> {
    let effects = effects.clone();
    canvas(
        |_, _, _| {},
        move |_, (), window, _| {
            let me = effects.clone();
            window.on_mouse_event(move |event: &MouseMoveEvent, phase, window, _| {
                if phase == DispatchPhase::Capture {
                    me.borrow_mut().point_at(Some(event.position), window);
                }
            });
            let me = effects.clone();
            window.on_mouse_event(move |_: &MouseExitEvent, phase, window, _| {
                if phase == DispatchPhase::Capture {
                    me.borrow_mut().point_at(None, window);
                }
            });
            let me = effects.clone();
            window.on_mouse_event(move |event: &MouseDownEvent, phase, window, _| {
                if phase == DispatchPhase::Capture && event.button == MouseButton::Left {
                    me.borrow_mut().press(true, window);
                }
            });
            window.on_mouse_event(move |event: &MouseUpEvent, phase, window, _| {
                if phase == DispatchPhase::Capture && event.button == MouseButton::Left {
                    effects.borrow_mut().press(false, window);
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

    fn point_at(&mut self, place: Option<Point<Pixels>>, window: &Window) {
        let place = place.map(|place| place.map(f32::from));
        if self.pointer != place {
            self.pointer = place;
            self.wake(window);
        }
    }

    fn press(&mut self, is_pressed: bool, window: &Window) {
        self.is_pressed = is_pressed;
        if is_pressed {
            self.flash = 1.0;
        }
        self.wake(window);
    }

    /// Asks for one more picture. As long as something moves, the next ones come by themselves.
    fn wake(&mut self, window: &Window) {
        if !std::mem::replace(&mut self.is_moving, true) {
            window.on_next_frame(|_, _| {});
        }
    }

    fn step(&mut self, scene: &mut Scene, scale: f32, seconds: f32) -> Changes {
        let marks = self.find_marks(scene, scale);
        self.is_moving = false;
        self.move_light(&marks, seconds);
        self.light_boxes(scene, &marks, scale);
        self.highlight(scene, &marks, scale, seconds);
        self.slide_knobs(scene, &marks, scale, seconds);
        let mut groups = self.float(&marks, scale);
        groups.extend(self.arrive(&marks, scale, seconds));
        groups.extend(self.lean(&marks, scale, seconds));
        groups.retain(|group| {
            let shift = &group.shift;
            shift.offset != Point::default() || shift.scale != 1.0 || shift.opacity != 1.0
        });
        Changes {
            shifts: move_groups(scene, groups),
            drawing: self.glass(scene, &marks, scale),
        }
    }

    /// From the lowest to the highest.
    fn find_marks(&self, scene: &Scene, scale: f32) -> Vec<Found> {
        let pointer = self
            .pointer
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
                is_behind: false,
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
                    found.is_behind |= *cover == Cover::Alone;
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

    fn move_light(&mut self, marks: &[Found], seconds: f32) {
        let is_alone = |found: &Found| found.mark == Mark::Cover(Cover::Alone);
        let dimmed = f32::from(marks.iter().any(is_alone));
        self.is_moving |= approach(&mut self.dimmed, dimmed, 12.0, seconds);
        if let Some(pointer) = self.pointer {
            if self.brightness == 0.0 || self.is_still {
                // It does not come from somewhere else.
                self.light = pointer;
            }
            self.is_moving |= approach(&mut self.light.x, pointer.x, 28.0, seconds);
            self.is_moving |= approach(&mut self.light.y, pointer.y, 28.0, seconds);
            self.is_moving |= approach(&mut self.brightness, 1.0, 14.0, seconds);
        } else {
            self.is_moving |= approach(&mut self.brightness, 0.0, 7.0, seconds);
        }
        self.is_moving |= approach(&mut self.flash, 0.0, 8.0, seconds);
    }

    /// Lets the light fall on all boxes around it.
    fn light_boxes(&self, scene: &mut Scene, marks: &[Found], scale: f32) {
        if self.brightness == 0.0 {
            return;
        }
        // Soon after a click, it reaches up to a third further.
        let reach = REACH * scale * (1.0 + 1.4 * self.flash * (1.0 - self.flash));
        let middle = self.light.map(|value| ScaledPixels(value * scale));
        // Whatever is in front of the others has all of the light. After that is gone, it comes back.
        let is_alone = marks.iter().any(|found| found.is_behind);
        for found in marks {
            let Mark::Lit {
                radius,
                color,
                sides,
            } = found.mark
            else {
                continue;
            };
            let is_in_front = is_alone && !found.is_behind;
            let dimmed = if is_in_front { 0.0 } else { self.dimmed };
            let share = BRIGHTNESS * self.brightness * (1.0 - dimmed);
            let near = found.area.dilate(ScaledPixels(reach));
            if share == 0.0 || !near.contains(&middle) {
                continue;
            }
            let area = color.alpha(color.a * share);
            let quad = &mut scene.quads[found.level.index];
            quad.background = linear_gradient(
                FIRST_LIGHT + reach,
                linear_color_stop(area, middle.x.0),
                linear_color_stop(area, middle.y.0),
            );
            let line = scale.round().max(1.0);
            quad.border_color = color.alpha(share).into();
            quad.border_widths = sides.map(|is_lit| ScaledPixels(if *is_lit { line } else { 0.0 }));
            let corner = |is_round: bool| ScaledPixels(if is_round { radius * scale } else { 0.0 });
            quad.corner_radii = Corners {
                top_left: corner(sides.top && sides.left),
                top_right: corner(sides.top && sides.right),
                bottom_right: corner(sides.bottom && sides.right),
                bottom_left: corner(sides.bottom && sides.left),
            };
        }
    }

    fn highlight(&mut self, scene: &mut Scene, marks: &[Found], scale: f32, seconds: f32) {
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
            highlight.left_for += seconds;
        }
        for found in marks.iter().filter(|found| found.is_pointed_at) {
            let Mark::Highlight { id, .. } = found.mark else {
                continue;
            };
            let mut others = self.highlights.iter_mut();
            if let Some(highlight) = others.find(|highlight| highlight.row.is_beside(id)) {
                let (old, new) = (edges(row(highlight.row).unwrap().0.area), edges(found.area));
                for (index, edge) in highlight.edges.iter_mut().enumerate() {
                    edge.at += old[index] - new[index];
                    if self.is_still {
                        *edge = Spring::default();
                    }
                }
                highlight.row = id;
                highlight.left_for = 0.0;
            } else {
                self.highlights.push(Highlight {
                    row: id,
                    opacity: 0.0,
                    left_for: 0.0,
                    edges: Default::default(),
                });
            }
        }
        for highlight in &mut self.highlights {
            let is_there = highlight.left_for < WAITING;
            // It still has to go if the pointer has left.
            self.is_moving |= is_there && highlight.left_for > 0.0;
            let goal = f32::from(is_there);
            self.is_moving |= approach(&mut highlight.opacity, goal, 20.0, seconds);
            for edge in &mut highlight.edges {
                self.is_moving |= edge.step(0.0, SLIDE, seconds);
            }
        }
        self.highlights.retain(|highlight| highlight.opacity > 0.0);
        for highlight in &self.highlights {
            let Some((found, color)) = row(highlight.row) else {
                continue;
            };
            let Mark::Highlight { radius, inset, .. } = found.mark else {
                continue;
            };
            let mut places = edges(found.area);
            for (place, edge) in places.iter_mut().zip(&highlight.edges) {
                *place = (*place + edge.at).round();
            }
            let quad = &mut scene.quads[found.level.index];
            quad.bounds = area(places).dilate(ScaledPixels(-(inset * scale).round()));
            quad.background = color.alpha(color.a * highlight.opacity).into();
            quad.border_color = Rgba::default().into();
            quad.corner_radii = Corners::all(ScaledPixels(radius * scale));
        }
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
            let mut covers = found.covers.clone();
            let touching = |(_, area): &&(Level, Area)| area.intersects(&found.area);
            covers.extend(above.iter().filter(touching));
            above.push((found.level, found.area));
            groups.push(Group {
                shift: Shift {
                    area: found.area,
                    first_path: 0,
                    covers: Vec::new(),
                    offset,
                    scale: way.scale,
                    opacity: way.opacity,
                },
                ground: Some(found.level),
                covers,
            });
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

    /// Whatever is new glides to its place.
    fn arrive(&mut self, marks: &[Found], scale: f32, seconds: f32) -> Vec<Group> {
        let is_first = self.arrivals.is_none();
        let mut known = self.arrivals.take().unwrap_or_default();
        let mut arrivals = BTreeMap::new();
        let mut groups = Vec::new();
        for found in marks {
            let Mark::Arriving { id, from } = found.mark else {
                continue;
            };
            let (distance, opacity) = if is_first || self.is_still {
                (0.0, 1.0)
            } else {
                (from, 0.0)
            };
            let mut arrival = known.remove(&id).unwrap_or(Arrival {
                distance: Spring::new(distance),
                opacity,
            });
            self.is_moving |= arrival.distance.step(0.0, GLIDE, seconds);
            self.is_moving |= arrival.opacity < 1.0;
            let shift = Shift {
                area: found.area,
                first_path: 0,
                covers: Vec::new(),
                offset: point(0.0, (arrival.distance.at * scale).round()),
                scale: 1.0,
                opacity: arrival.opacity,
            };
            groups.push(Group {
                shift,
                ground: Some(found.level),
                covers: found.covers.clone(),
            });
            arrival.opacity = (arrival.opacity + seconds / APPEARING).min(1.0);
            arrivals.insert(id, arrival);
        }
        // An empty window still waits for its first page.
        self.arrivals = (!is_first || !arrivals.is_empty()).then_some(arrivals);
        groups
    }

    fn lean(&mut self, marks: &[Found], scale: f32, seconds: f32) -> Vec<Group> {
        let mut known = std::mem::take(&mut self.leaning);
        let mut groups = Vec::new();
        for found in marks {
            let Mark::Leaning { id, reach, lean } = found.mark else {
                continue;
            };
            let old = known.remove(&id);
            if old.is_none() && !found.is_pointed_at {
                continue;
            }
            let mut state = old.unwrap_or_default();
            let mut goal = point(0.0, 0.0);
            let mut press = 0.0;
            if let Some(pointer) = self.pointer
                && found.is_pointed_at
                && !self.is_still
            {
                let part = |place: f32, start: ScaledPixels, length: ScaledPixels| {
                    (2.0 * (place * scale - start.0) / length.0.max(1.0) - 1.0).clamp(-1.0, 1.0)
                };
                let (origin, size) = (found.area.origin, found.area.size);
                goal.x = reach.0 * part(pointer.x, origin.x, size.width);
                goal.y = reach.1 * part(pointer.y, origin.y, size.height);
                press = f32::from(self.is_pressed && lean == Lean::Whole);
            }
            let mut moves = state.across.step(goal.x, LEAN, seconds);
            moves |= state.down.step(goal.y, LEAN, seconds);
            moves |= state.press.step(press, PRESS, seconds);
            self.is_moving |= moves;
            groups.push(Group {
                shift: Shift {
                    area: found.area,
                    first_path: 0,
                    covers: Vec::new(),
                    // Text stays sharp on whole pixels.
                    offset: point(state.across.at, state.down.at)
                        .map(|value| (value * scale).round()),
                    scale: 1.0 - SINKING * state.press.at,
                    opacity: 1.0,
                },
                ground: (lean == Lean::Content).then_some(found.level),
                covers: found.covers.clone(),
            });
            if moves || found.is_pointed_at {
                self.leaning.insert(id, state);
            }
        }
        groups
    }

    /// The rectangle of a knob goes to its new place, and its content is there already.
    fn slide_knobs(&mut self, scene: &mut Scene, marks: &[Found], scale: f32, seconds: f32) {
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
            let place = array::from_fn(|index| (ends[index] - start[index % 2]) / scale);
            let mut knob = known.remove(&id).unwrap_or(Knob {
                place,
                edges: Default::default(),
            });
            let before = std::mem::replace(&mut knob.place, place);
            for (index, edge) in knob.edges.iter_mut().enumerate() {
                edge.at += before[index] - place[index];
                if self.is_still {
                    *edge = Spring::default();
                }
                self.is_moving |= edge.step(0.0, SLIDE, seconds);
            }
            let distances = knob.edges.map(|edge| (edge.at * scale).round());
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
        let last = self.last_step.replace(now);
        // A long rest counts as one short step.
        let seconds = last.map_or(0.0, |last| (now - last).as_secs_f32().min(1.0 / 30.0));
        self.step(scene, scale_factor, seconds)
    }
}

/// Left, top, right and bottom.
fn edges(area: Area) -> [f32; 4] {
    [area.left(), area.top(), area.right(), area.bottom()].map(|edge| edge.0)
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
    use gpui::{Edges, Hsla, px, rgb, size};

    const FRAME: f32 = 1.0 / 60.0;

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
        let lit = Mark::Lit {
            radius: 10.0,
            color: rgb(0x007aff).alpha(0.17),
            sides: Edges::all(true),
        };
        let knob = if is_on { 574.0 } else { 552.0 };
        let white = |x, y, width, height, order| Quad {
            background: rgb(0xffffff).into(),
            ..mark(Mark::Knob(id), x, y, width, height, order)
        };
        let content = white(250.0, 10.0, 50.0, 20.0, 4);
        let thumb = white(knob, 53.0, 20.0, 16.0, 4);
        scene.quads = vec![mark(lit, 200.0, 0.0, 400.0, 81.0, 1)];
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

    #[test]
    fn light_falls_on_what_is_close() {
        let mut effects = Effects::default();
        let (scene, count) = rest(&mut effects, || page(0.0, false));
        assert!(count == 1 && alpha(&scene.quads[BOX]) < 0.001);
        assert_eq!(scene.quads[BOX].border_widths, Edges::default());

        effects.pointer = Some(point(400.0, 50.0));
        let (scene, _) = rest(&mut effects, || page(0.0, false));
        assert_eq!(scene.quads[BOX].border_widths.left, ScaledPixels(2.0));
        assert_eq!(scene.quads[BOX].corner_radii.top_left, ScaledPixels(20.0));
        assert!((scene.quads[BOX].border_color.a - BRIGHTNESS).abs() < 0.001);

        // The pointer is far away, and a dialog covers everything.
        effects.pointer = Some(point(400.0, 700.0));
        let (scene, _) = rest(&mut effects, || page(0.0, false));
        assert_eq!(scene.quads[BOX].border_widths, Edges::default());
        effects.pointer = Some(point(400.0, 120.0));
        let covered = || {
            let mut scene = page(0.0, false);
            let window = place(0.0, 0.0, 980.0, 720.0);
            let cover = Mark::Cover(Cover::Alone);
            scene.quads.push(painted(cover, window, 2.0, 9));
            scene
        };
        let (scene, _) = rest(&mut effects, covered);
        assert_eq!(scene.quads[BOX].border_widths, Edges::default());
        assert!(alpha(&scene.quads[FIRST]) < 0.001 && effects.leaning.is_empty());
    }

    #[test]
    fn highlight_slides_and_stays_with_its_row() {
        let mut effects = Effects {
            pointer: Some(point(400.0, 120.0)),
            ..Effects::default()
        };
        let (scene, _) = rest(&mut effects, || page(0.0, false));
        assert!((alpha(&scene.quads[FIRST]) - 0.1).abs() < 0.001);
        assert_eq!(
            scene.quads[FIRST].bounds,
            place(203.0, 103.0, 394.0, 34.0).scale(2.0)
        );

        effects.pointer = Some(point(400.0, 160.0));
        let mut scene = page(0.0, false);
        effects.step(&mut scene, 2.0, FRAME);
        assert!(
            alpha(&scene.quads[FIRST]) < 0.001,
            "there is one highlight, not two"
        );
        let top = scene.quads[SECOND].bounds.top().0;
        assert!(top > 206.0 && top < 288.0, "it should be on its way: {top}");

        // The page scrolls below the pointer.
        let (scene, _) = rest(&mut effects, || page(-20.0, false));
        assert_eq!(
            scene.quads[SECOND].bounds,
            place(203.0, 124.0, 394.0, 34.0).scale(2.0)
        );
        let mut scene = page(-25.0, false);
        effects.step(&mut scene, 2.0, FRAME);
        assert_eq!(
            scene.quads[SECOND].bounds,
            place(203.0, 119.0, 394.0, 34.0).scale(2.0)
        );

        effects.pointer = None;
        let (scene, _) = rest(&mut effects, || page(0.0, false));
        assert!(alpha(&scene.quads[SECOND]) < 0.001 && effects.highlights.is_empty());
    }

    #[test]
    fn content_leans_toward_the_pointer() {
        let start = page(0.0, false).quads[CONTENT].bounds;
        let mut effects = Effects {
            pointer: Some(point(598.0, 101.5)),
            ..Effects::default()
        };
        let (scene, _) = rest(&mut effects, || page(0.0, false));
        let moved = scene.quads[CONTENT].bounds.origin - start.origin;
        assert_eq!(moved, point(ScaledPixels(4.0), ScaledPixels(-2.0)));
        assert_eq!(scene.quads[BOX].bounds, page(0.0, false).quads[BOX].bounds);

        effects.pointer = None;
        let (scene, _) = rest(&mut effects, || page(0.0, false));
        assert_eq!(scene.quads[CONTENT].bounds, start);
        assert!(effects.leaning.is_empty());
    }

    #[test]
    fn knobs_slide_only_when_they_change() {
        let mut effects = Effects::default();
        rest(&mut effects, || page(0.0, false));
        let mut scene = page(-30.0, false);
        effects.step(&mut scene, 2.0, FRAME);
        assert!(!effects.is_moving, "scrolling should not move a knob");

        let mut scene = page(0.0, true);
        effects.step(&mut scene, 2.0, FRAME);
        let left = scene.quads[THUMB].bounds.left().0;
        assert!(
            left > 1104.0 && left < 1148.0,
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
                    from: 14.0,
                };
                let area = place(180.0, 50.0, 600.0, 600.0);
                scene.quads.insert(0, painted(mark, area, 2.0, 1));
                scene
            }
        };
        let mut effects = Effects::default();
        // An empty window comes first, for a moment.
        effects.step(&mut Scene::default(), 2.0, FRAME);
        let (_, count) = rest(&mut effects, arriving("first"));
        assert!(count == 1, "the first page should be there at once");

        let mut scene = arriving("second")();
        effects.step(&mut scene, 2.0, FRAME);
        let content = &scene.quads[CONTENT + 1];
        assert!(content.bounds.top().0 > 235.0 && alpha(content) < 0.01);
        let (scene, _) = rest(&mut effects, arriving("second"));
        let content = &scene.quads[CONTENT + 1];
        assert!(content.bounds.top().0 == 220.0 && alpha(content) == 1.0);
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
                from: 14.0,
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
        let mut scene = bubbles();
        effects.step(&mut scene, 2.0, FRAME);
        assert_eq!(
            bounds(&scene, 5),
            place(112.5, 150.0, 76.0, 14.0).scale(2.0)
        );
    }

    #[test]
    fn without_motion_only_the_light_is_left() {
        let start = page(0.0, true);
        let mut effects = Effects {
            is_still: true,
            pointer: Some(point(598.0, 101.5)),
            ..Effects::default()
        };
        effects.step(&mut page(0.0, false), 2.0, FRAME);
        effects.pointer = Some(point(598.0, 142.5));
        let mut scene = page(0.0, true);
        effects.step(&mut scene, 2.0, FRAME);
        assert_eq!(effects.light, point(598.0, 142.5));
        assert_eq!(scene.quads[THUMB].bounds, start.quads[THUMB].bounds);
        assert_eq!(
            scene.quads[SECOND].bounds,
            place(203.0, 144.0, 394.0, 34.0).scale(2.0)
        );
        assert_eq!(scene.quads[CONTENT].bounds, start.quads[CONTENT].bounds);
    }
}
