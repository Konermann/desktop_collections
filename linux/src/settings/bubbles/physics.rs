//! Makes the discs of the bubbles soft. They swing, push others aside, pull those that share apps with
//! them, and follow the pointer.
//!
//! It only knows how far a disc is away from the place where it rests. When everything has calmed down,
//! the page looks exactly as the layout wants it. Both apps calculate the same, see
//! `shared/fixtures/bubble-cases.json`.
use super::content::Place;
use super::geometry::{Point, Rect, smootherstep};
use std::collections::BTreeMap;

const LONGEST_STEP: f64 = 1.0 / 240.0;
/// How far what is inside can be late.
const LONGEST_DELAY: f64 = 7.0;
const LARGEST_STRETCH: f64 = 0.12;

/// A disc that moves as a whole.
#[derive(Clone, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub enum DiscId {
    /// The name, the own apps and the button of a bubble.
    Home(Place),
    /// Apps that several bubbles share.
    Shared(u32),
}

pub struct Body {
    pub id: DiscId,
    /// Where it rests, and how large it is.
    pub rest: Point,
    pub radius: f64,
    /// The homes that a shared disc touches, as positions in the same list.
    pub homes: Vec<usize>,
}

impl Body {
    /// Whether one is the home of a bubble that the other one is a part of. Both tell their positions.
    fn belongs_to(&self, own: usize, other: &Self, number: usize) -> bool {
        self.homes.contains(&number) || other.homes.contains(&own)
    }
}

/// Where the discs are.
pub struct Room {
    pub area: Rect,
    /// Between bubbles that share nothing, and between a bubble and the edge.
    pub gap: f64,
    pub margin: f64,
}

impl Room {
    /// Beyond the edge, a held disc follows less and less.
    fn softened(&self, place: Point, radius: f64) -> Point {
        let beyond = |way: f64| 50.0 * (1.0 - 1.0 / (way / 90.0 + 1.0));
        let soft = |value: f64, start: f64, end: f64| {
            let start = start.min((start + end) / 2.0);
            let end = end.max(start);
            if value < start {
                start - beyond(start - value)
            } else if value > end {
                end + beyond(value - end)
            } else {
                value
            }
        };
        let (area, reach) = (self.area, radius + self.margin);
        Point::new(
            soft(place.x, area.x + reach, area.right() - reach),
            soft(place.y, area.y + reach, area.bottom() - reach),
        )
    }
}

/// What the pointer does with the discs.
pub struct Touch {
    pub place: Point,
    /// How far it has come since the last step.
    pub way: Point,
    /// The disc that it holds, and where the middle of the disc should be now.
    pub held: Option<(DiscId, Point)>,
}

/// Follows a goal as if it hung on a spring.
#[derive(Clone, Copy, Debug, Default)]
pub struct Swing {
    pub value: Point,
    speed: Point,
}

impl Swing {
    fn follow(&mut self, goal: Point, stiffness: f64, friction: f64, seconds: f64) {
        self.speed += ((goal - self.value) * stiffness - self.speed * friction) * seconds;
        self.value += self.speed * seconds;
    }
}

/// How a disc moves at the moment.
#[derive(Clone, Copy, Debug, Default)]
pub struct State {
    /// The way from the place where it rests, in points and in points per second.
    pub way: Point,
    pub speed: Point,
    /// What is inside is a bit late, and swings when the disc stops.
    delay: Swing,
    /// How much longer the disc is in one direction, as the strength of two waves around it.
    pub stretch: Swing,
    /// How much its outline vibrates.
    pub unrest: f64,
}

impl State {
    /// The same way for what is inside.
    pub fn way_inside(&self) -> Point {
        self.way + self.delay.value
    }

    fn is_calm(&self) -> bool {
        let is_still = |swing: Swing, value: f64, speed: f64| {
            swing.value.length() < value && swing.speed.length() < speed
        };
        self.way.length() < 0.05
            && self.speed.length() < 1.0
            && is_still(self.delay, 0.05, 1.0)
            && is_still(self.stretch, 0.001, 0.02)
            && self.unrest < 0.01
    }

    fn advance(&mut self, push: Point, squeeze: Point, seconds: f64) {
        self.speed += push * seconds;
        self.way += self.speed * seconds;

        let pace = self.speed.length();
        let late = (self.speed * -0.012).limited(LONGEST_DELAY);
        self.delay.follow(late, 420.0, 20.0, seconds);
        self.delay.value = self.delay.value.limited(LONGEST_DELAY * 1.4);

        let along = if pace > 0.0 {
            doubled(self.speed * (1.0 / pace)) * (0.10 * pace / (pace + 900.0))
        } else {
            Point::default()
        };
        let goal = (along + squeeze).limited(LARGEST_STRETCH);
        self.stretch.follow(goal, 300.0, 9.0, seconds);
        self.stretch.value = self.stretch.value.limited(LARGEST_STRETCH * 1.3);

        let goal = (pace / 500.0 + squeeze.length() * 4.0).min(1.0);
        let quickness = if goal > self.unrest { 12.0 } else { 3.0 };
        self.unrest += (goal - self.unrest) * (quickness * seconds).min(1.0);
    }
}

/// A direction with twice its angle. Waves with two crests look the same after half a turn.
fn doubled(direction: Point) -> Point {
    let Point { x, y } = direction;
    Point::new(x * x - y * y, 2.0 * x * y)
}

#[derive(Default)]
pub struct Physics {
    /// Only discs that move are in here.
    states: BTreeMap<DiscId, State>,
    /// Where the held disc should have been after the last step.
    last_goal: Option<Point>,
}

impl Physics {
    pub fn is_moving(&self) -> bool {
        !self.states.is_empty()
    }

    pub fn state(&self, disc: &DiscId) -> State {
        self.states.get(disc).copied().unwrap_or_default()
    }

    /// A disc has a new place to rest, but stays where it is for now and goes there by itself.
    pub fn rests_at(&mut self, disc: &DiscId, new: Point, old: Point) {
        if new != old {
            self.states.entry(disc.clone()).or_default().way += old - new;
        }
    }

    /// Something lands on a disc, and gives it a speed in points per second.
    pub fn push(&mut self, disc: &DiscId, speed: Point) {
        let state = self.states.entry(disc.clone()).or_default();
        state.speed += speed;
        state.unrest = 1.0;
    }

    /// Forgets all other discs, because they are no longer there.
    pub fn keep(&mut self, is_there: impl Fn(&DiscId) -> bool) {
        self.states.retain(|disc, _| is_there(disc));
    }

    /// Everything is at its place at once, except a disc that the pointer holds.
    pub fn calm(&mut self, held: Option<(DiscId, Point)>) {
        self.last_goal = None;
        let state = |way: Point| State {
            way,
            ..State::default()
        };
        let held = held.map(|(disc, way)| (disc, state(way)));
        self.states = held.into_iter().collect();
    }

    pub fn step(&mut self, bodies: &[Body], room: &Room, touch: Option<&Touch>, seconds: f64) {
        if seconds <= 0.0 || touch.is_none() && !self.is_moving() {
            return;
        }
        let mut states: Vec<State> = bodies.iter().map(|body| self.state(&body.id)).collect();
        let held = touch.and_then(|touch| {
            let (disc, middle) = touch.held.as_ref()?;
            let index = bodies.iter().position(|body| body.id == *disc)?;
            let goal = room.softened(*middle, bodies[index].radius);
            Some((index, goal, self.last_goal.unwrap_or(goal)))
        });
        let count = (seconds / LONGEST_STEP).ceil().max(1.0);
        let mut forces = vec![Force::default(); bodies.len()];
        for number in 1..=count as usize {
            forces.fill(Force::default());
            add_forces(&mut forces, &states, bodies, room);
            if let Some((held, goal, start)) = held {
                let middle = start + (goal - start) * (number as f64 / count);
                let state = &states[held];
                let way = middle - bodies[held].rest - state.way;
                let speed = (goal - start) * (1.0 / seconds) - state.speed;
                forces[held].push = way * 1400.0 + speed * 56.0;
            } else if let Some(touch) = touch {
                add_touch(&mut forces, touch, &states, bodies, seconds);
            }
            for ((state, force), body) in states.iter_mut().zip(&forces).zip(bodies) {
                let squeeze = force.squeeze * (1.0 / body.radius);
                state.advance(force.push, squeeze, seconds / count);
            }
        }
        self.last_goal = held.map(|(_, goal, _)| goal);
        let held = held.map(|(index, ..)| index);
        let states = bodies.iter().zip(states).enumerate();
        self.states = states
            .filter(|(index, (_, state))| !state.is_calm() || held == Some(*index))
            .map(|(_, (body, state))| (body.id.clone(), state))
            .collect();
    }
}

/// What pushes and pulls a disc at one moment.
#[derive(Clone, Copy, Default)]
struct Force {
    /// In points per second, each second.
    push: Point,
    /// How far the disc is pressed together, in the direction of a stretch.
    squeeze: Point,
}

fn add_forces(forces: &mut [Force], states: &[State], bodies: &[Body], room: &Room) {
    for (index, body) in bodies.iter().enumerate() {
        let state = &states[index];
        if body.homes.is_empty() {
            // Every disc hangs on a spring that wants to have it back.
            forces[index].push -= state.way * 130.0 + state.speed * 11.0;
        } else {
            // Shared apps are always between their homes, and pull them a bit.
            let share = 1.0 / body.homes.len() as f64;
            let (mut way, mut speed) = (Point::default(), Point::default());
            for &home in &body.homes {
                way += states[home].way * share;
                speed += states[home].speed * share;
                forces[home].push += (state.way - states[home].way) * 60.0;
            }
            forces[index].push += (way - state.way) * 260.0 + (speed - state.speed) * 18.0;
        }
        add_walls(&mut forces[index], state, body, room);
        for other in index + 1..bodies.len() {
            if !body.belongs_to(index, &bodies[other], other) {
                add_contact(forces, (index, other), states, bodies, room.gap);
            }
        }
    }
}

/// Discs that share nothing push each other away as soon as they come closer than they are at rest. Those
/// that still have to pass each other would only block each other by that, so they go around each other.
fn add_contact(
    forces: &mut [Force],
    (first, second): (usize, usize),
    states: &[State],
    bodies: &[Body],
    gap: f64,
) {
    let (one, two) = (&bodies[first], &bodies[second]);
    let rest = two.rest - one.rest;
    let way = rest + states[second].way - states[first].way;
    let distance = way.length().max(0.001);
    let free = (one.radius + two.radius + gap * 0.5).min(rest.length() - 0.5);
    if distance >= free {
        return;
    }
    let direction = way * (1.0 / distance);
    let overlap = (free - distance).min(30.0);
    // They also slow each other down, so that nothing shoots away after a deep overlap.
    let separation = (states[second].speed - states[first].speed).dot(direction);
    // How far each of them is on the side of the other one where it belongs.
    let along = direction.dot(rest);
    let has_passed = smootherstep(2.0 * along / rest.length());
    let mut force = direction * ((overlap * 1000.0 - separation * 24.0).max(0.0) * has_passed);
    if has_passed < 1.0 {
        let side = rest - direction * along;
        let length = side.length();
        let turn = if length > 0.001 {
            side * (1.0 / length)
        } else {
            Point::new(-direction.y, direction.x)
        };
        force += turn * (overlap * 700.0 * (1.0 - has_passed));
    }
    // The smaller one moves more.
    let weights = [one.radius * one.radius, two.radius * two.radius];
    let share = weights[1] / (weights[0] + weights[1]);
    let squeeze = doubled(direction) * (overlap * 0.5);
    forces[first].push -= force * (share * 2.0);
    forces[second].push += force * ((1.0 - share) * 2.0);
    forces[first].squeeze -= squeeze;
    forces[second].squeeze -= squeeze;
}

fn add_walls(force: &mut Force, state: &State, body: &Body, room: &Room) {
    let (rest, area) = (body.rest, room.area);
    let sides = [
        (Point::new(1.0, 0.0), rest.x - area.x),
        (Point::new(-1.0, 0.0), area.right() - rest.x),
        (Point::new(0.0, 1.0), rest.y - area.y),
        (Point::new(0.0, -1.0), area.bottom() - rest.y),
    ];
    for (inward, rest) in sides {
        let reach = (body.radius + room.margin).min(rest);
        let overlap = reach - rest - state.way.dot(inward);
        if overlap > 0.0 {
            let push = overlap * 1800.0 - state.speed.dot(inward) * 40.0;
            force.push += inward * push.max(0.0);
            force.squeeze -= doubled(inward) * (overlap * 0.5);
        }
    }
}

/// A pointer that passes takes discs along a bit, as if it went through water. Slow ones hardly feel it.
fn add_touch(forces: &mut [Force], touch: &Touch, states: &[State], bodies: &[Body], seconds: f64) {
    if touch.way == Point::default() {
        return;
    }
    let speed = (touch.way * (1.0 / seconds)).limited(2500.0);
    for ((force, state), body) in forces.iter_mut().zip(states).zip(bodies) {
        let distance = (touch.place - body.rest - state.way).length();
        let half = body.radius * 0.5;
        let nearness = 1.0 - smootherstep((distance - half) / (half + 16.0));
        force.push += speed * (2.2 * nearness);
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde::Deserialize;

    #[derive(Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Fixture {
        motion_cases: Vec<Case>,
    }

    #[derive(Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Case {
        name: String,
        area: [f64; 4],
        gap: f64,
        margin: f64,
        discs: Vec<Disc>,
        #[serde(default)]
        start: Vec<Start>,
        pointer: Option<Pointer>,
        pictures_per_second: f64,
        expected: Vec<Moment>,
    }

    #[derive(Deserialize)]
    struct Disc {
        rest: [f64; 2],
        radius: f64,
        #[serde(default)]
        homes: Vec<usize>,
    }

    #[derive(Deserialize)]
    struct Start {
        disc: usize,
        push: Option<[f64; 2]>,
        way: Option<[f64; 2]>,
    }

    #[derive(Deserialize)]
    struct Pointer {
        from: [f64; 2],
        to: [f64; 2],
        pictures: usize,
        holds: Option<usize>,
    }

    #[derive(Deserialize)]
    struct Moment {
        picture: usize,
        ways: Vec<[f64; 2]>,
        delays: Vec<[f64; 2]>,
        stretches: Vec<[f64; 2]>,
        unrest: Vec<f64>,
    }

    fn point([x, y]: [f64; 2]) -> Point {
        Point::new(x, y)
    }

    /// The pointer in this picture, and where it was in the one before.
    fn touch(pointer: &Pointer, bodies: &[Body], picture: usize) -> Option<Touch> {
        let whole = point(pointer.to) - point(pointer.from);
        let way = |picture: usize| whole * (picture as f64 / pointer.pictures as f64);
        let held = |index: usize| {
            let body = &bodies[index];
            (body.id.clone(), body.rest + way(picture))
        };
        (picture <= pointer.pictures).then(|| Touch {
            place: point(pointer.from) + way(picture),
            way: way(picture) - way(picture - 1),
            held: pointer.holds.map(held),
        })
    }

    #[test]
    fn both_apps_swing_in_the_same_way() {
        let text = include_str!(concat!(
            env!("CARGO_MANIFEST_DIR"),
            "/../shared/fixtures/bubble-cases.json"
        ));
        let fixture: Fixture = serde_json::from_str(text).unwrap();
        for case in &fixture.motion_cases {
            let name = &case.name;
            let discs = case.discs.iter().enumerate();
            let bodies = discs.map(|(index, disc)| Body {
                id: DiscId::Shared(index as u32),
                rest: point(disc.rest),
                radius: disc.radius,
                homes: disc.homes.clone(),
            });
            let bodies: Vec<Body> = bodies.collect();
            let [x, y, width, height] = case.area;
            let room = Room {
                area: Rect::new(x, y, width, height),
                gap: case.gap,
                margin: case.margin,
            };
            let mut physics = Physics::default();
            for start in &case.start {
                let Body { id, rest, .. } = &bodies[start.disc];
                if let Some(way) = start.way {
                    physics.rests_at(id, *rest, *rest + point(way));
                }
                if let Some(push) = start.push {
                    physics.push(id, point(push));
                }
            }
            let last = case.expected.last().unwrap().picture;
            for picture in 1..=last {
                let pointer = case.pointer.as_ref();
                let touch = pointer.and_then(|pointer| touch(pointer, &bodies, picture));
                let seconds = 1.0 / case.pictures_per_second;
                physics.step(&bodies, &room, touch.as_ref(), seconds);
                let mut moments = case.expected.iter();
                let Some(moment) = moments.find(|moment| moment.picture == picture) else {
                    continue;
                };
                for (index, body) in bodies.iter().enumerate() {
                    let state = physics.state(&body.id);
                    for (what, actual, expected, tolerance) in [
                        ("way", state.way, moment.ways[index], 0.05),
                        ("delay", state.delay.value, moment.delays[index], 0.05),
                        (
                            "stretch",
                            state.stretch.value,
                            moment.stretches[index],
                            0.003,
                        ),
                    ] {
                        assert!(
                            actual.distance(point(expected)) < tolerance,
                            "{name}, picture {picture}: {what} of disc {index} is {actual:?} \
                             instead of {expected:?}"
                        );
                    }
                    let difference = (state.unrest - moment.unrest[index]).abs();
                    assert!(difference < 0.003, "{name}, picture {picture}: unrest");
                }
            }
        }
        assert!(fixture.motion_cases.len() > 5);
    }
}
