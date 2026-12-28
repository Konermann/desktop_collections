//! Takes every part smoothly from where it is to where it should be, if the apps or the page change.
use super::content::Place;
use super::geometry::{Point, Rect};
use crate::motion::{Kind, smootherstep};
use std::collections::BTreeMap;

/// A part of the bubbles that moves on its own. Those that depend on others come later.
#[derive(Clone, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub enum Part {
    Home(Place),
    /// The part of a bubble around apps that it shares with others.
    Branch(Place, u32),
    Title(Place),
    /// The button that adds an app.
    Add(Place),
    App(String),
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Pose {
    pub center: Point,
    /// A radius for discs, the length of a side for icons.
    pub size: f64,
    pub opacity: f64,
    /// How visible the name of an app is, or the note below the name of a bubble.
    pub names: f64,
}

impl Pose {
    pub fn new(center: Point, size: f64) -> Self {
        Self {
            center,
            size,
            opacity: 1.0,
            names: 1.0,
        }
    }

    pub fn moved(self, way: Point) -> Self {
        Self {
            center: self.center + way,
            ..self
        }
    }

    pub fn gone(self) -> Self {
        Self {
            opacity: 0.0,
            ..self
        }
    }

    /// The same place in an area of another size.
    pub fn stretched(self, from: Rect, to: Rect) -> Self {
        let Point { x, y } = self.center;
        Self {
            center: Point::new(x * to.width / from.width, y * to.height / from.height),
            ..self
        }
    }

    fn moved_toward(self, end: Self, progress: f64) -> Self {
        let between = |start: f64, end: f64| start + (end - start) * progress;
        Self {
            center: Point::new(
                between(self.center.x, end.center.x),
                between(self.center.y, end.center.y),
            ),
            size: between(self.size, end.size),
            opacity: between(self.opacity, end.opacity),
            names: between(self.names, end.names),
        }
    }

    /// Whether nobody would see a difference.
    fn is_nearly(self, other: Self) -> bool {
        self.center.distance(other.center) < 0.01
            && (self.size - other.size).abs() < 0.01
            && self.opacity == other.opacity
            && self.names == other.names
    }
}

pub type Poses = BTreeMap<Part, Pose>;

pub struct Motion {
    starts: Poses,
    ends: Poses,
    start_time: f64,
    /// How long everything is on its way, in seconds.
    duration: f64,
}

impl Default for Motion {
    fn default() -> Self {
        Self::resting(Poses::new())
    }
}

impl Motion {
    fn resting(ends: Poses) -> Self {
        Self {
            starts: Poses::new(),
            ends,
            start_time: f64::NEG_INFINITY,
            duration: 0.0,
        }
    }

    pub fn is_moving(&self, time: f64) -> bool {
        time - self.start_time < self.duration
    }

    /// All parts, also those that are on their way out.
    pub fn parts(&self) -> impl Iterator<Item = &Part> {
        self.ends.keys()
    }

    /// All parts of a bubble around apps that it shares.
    pub fn branches(&self, place: &Place) -> impl Iterator<Item = (&Part, u32)> {
        let branch = |group| Part::Branch(place.clone(), group);
        let branches = self.ends.range(branch(0)..=branch(u32::MAX));
        branches.filter_map(|(part, _)| match part {
            Part::Branch(_, group) => Some((part, *group)),
            _ => None,
        })
    }

    /// Where a part is in the end.
    pub fn end(&self, part: &Part) -> Option<Pose> {
        self.ends.get(part).copied()
    }

    pub fn pose(&self, part: &Part, time: f64) -> Option<Pose> {
        let end = self.end(part)?;
        let start = self.starts.get(part).filter(|_| self.is_moving(time));
        Some(start.map_or(end, |start| {
            let progress = (time - self.start_time) / self.duration;
            start.moved_toward(end, smootherstep(progress))
        }))
    }

    /// - `starts`: where everything is now, without them everything is at its new place at once
    /// - `entrance`: where a new part starts, if it knows where the parts before it start
    /// - `exit`: where a part goes that is no longer there
    pub fn go(
        &mut self,
        new: Poses,
        time: f64,
        starts: Option<Poses>,
        entrance: impl Fn(&Part, Pose, &Poses) -> Pose,
        exit: impl Fn(&Part, Pose) -> Pose,
    ) {
        let Some(mut starts) = starts else {
            *self = Self::resting(new);
            return;
        };
        let mut ends = new.clone();
        for (part, pose) in &starts {
            if !new.contains_key(part) && pose.opacity > 0.0 {
                ends.insert(part.clone(), exit(part, *pose));
            }
        }
        for (part, pose) in &new {
            if !starts.contains_key(part) {
                let start = entrance(part, *pose, &starts);
                starts.insert(part.clone(), start);
            }
        }
        let is_there = ends.iter().all(|(part, end)| {
            let start = starts.get(part);
            start.is_none_or(|start| end.is_nearly(*start))
        });
        let start_time = if is_there { f64::NEG_INFINITY } else { time };
        *self = Self {
            starts,
            ends,
            start_time,
            duration: Kind::Place.time(),
        };
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn at(x: f64) -> Pose {
        Pose::new(Point::new(x, 0.0), 10.0)
    }

    #[test]
    fn everything_moves_smoothly() {
        let part = Part::App("notes".to_owned());
        let go = |motion: &mut Motion, x: f64, time: f64, start: Option<f64>| {
            let poses = |x: f64| Poses::from([(part.clone(), at(x))]);
            let starts = start.map(poses);
            motion.go(poses(x), time, starts, |_, pose, _| pose, |_, pose| pose);
        };
        let place = |motion: &Motion, time: f64| motion.pose(&part, time).unwrap().center.x;
        let mut motion = Motion::default();
        go(&mut motion, 100.0, 0.0, None);
        assert!(place(&motion, 0.0) == 100.0 && !motion.is_moving(0.0));

        // An app goes straight to its new place.
        go(&mut motion, 200.0, 10.0, Some(100.0));
        let mut last = 100.0;
        for step in 0..=20 {
            let x = place(&motion, 10.0 + Kind::Place.time() * f64::from(step) / 20.0);
            assert!(x >= last && x <= 200.0, "from {last} to {x}");
            last = x;
        }
        assert!((last - 200.0).abs() < 0.001);

        // Something else happens when it is halfway there.
        go(&mut motion, 300.0, 20.0, Some(200.0));
        let halfway = 20.0 + Kind::Place.time() / 2.0;
        let there = place(&motion, halfway);
        go(&mut motion, 0.0, halfway, Some(there));
        assert!((place(&motion, halfway) - 250.0).abs() < 0.01);
        // Nobody has to wait for something that is there already.
        go(&mut motion, 0.0, 30.0, Some(0.001));
        assert!(!motion.is_moving(30.0));
    }

    #[test]
    fn parts_leave_and_new_ones_know_where_their_bubble_starts() {
        let home = Part::Home(Place::Quick);
        let app = Part::App("notes".to_owned());
        let mut motion = Motion::default();
        motion.go(
            Poses::from([(app.clone(), at(90.0))]),
            0.0,
            Some(Poses::from([(home.clone(), at(50.0))])),
            |_, _, starts| starts[&home],
            |_, pose| pose.gone(),
        );
        assert_eq!(motion.pose(&app, 0.0).unwrap().center.x, 50.0);
        let opacity = |part: &Part, time: f64| motion.pose(part, time).unwrap().opacity;
        assert!(opacity(&home, 0.1) > 0.5);
        assert_eq!([&home, &app].map(|part| opacity(part, 1.0)), [0.0, 1.0]);
        // An area that is twice as wide.
        let areas = [100.0, 200.0].map(|width| Rect::new(0.0, 0.0, width, 50.0));
        assert_eq!(at(50.0).stretched(areas[0], areas[1]), at(100.0));
    }
}
