//! Takes everything smoothly from where it is to where it should be.
use super::content::Place;
use super::geometry::{Point, Size, smootherstep};
use std::collections::{BTreeMap, BTreeSet};

/// Numbers that follow their goals softly.
pub struct SoftValues<Key> {
    values: BTreeMap<Key, f64>,
    /// What is not in here goes back to 0.
    pub goals: BTreeMap<Key, f64>,
}

impl<Key> Default for SoftValues<Key> {
    fn default() -> Self {
        Self {
            values: BTreeMap::new(),
            goals: BTreeMap::new(),
        }
    }
}

impl<Key: Ord + Clone> SoftValues<Key> {
    pub fn get(&self, key: &Key) -> f64 {
        self.values.get(key).copied().unwrap_or(0.0)
    }

    pub fn is_moving(&self) -> bool {
        self.values != self.goals
    }

    /// Without `seconds`, every number reaches its goal at once.
    pub fn step(&mut self, seconds: Option<f64>) {
        let share = seconds.map_or(1.0, |seconds| 1.0 - (-seconds * 14.0).exp());
        let keys: BTreeSet<Key> = self
            .values
            .keys()
            .chain(self.goals.keys())
            .cloned()
            .collect();
        for key in keys {
            let goal = self.goals.get(&key).copied();
            let end = goal.unwrap_or(0.0);
            let value = self.get(&key);
            let value = value + (end - value) * share;
            if (end - value).abs() > 0.003 {
                self.values.insert(key, value);
            } else if let Some(goal) = goal {
                self.values.insert(key, goal);
            } else {
                self.values.remove(&key);
            }
        }
    }
}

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
}

pub type Poses = BTreeMap<Part, Pose>;

pub struct Motion {
    starts: Poses,
    ends: Poses,
    start_time: f64,
    /// Parts that follow the pointer, and how far.
    dragged: Option<(BTreeSet<Part>, Point)>,
}

impl Default for Motion {
    fn default() -> Self {
        Self::resting(Poses::new())
    }
}

impl Motion {
    pub const DURATION: f64 = 0.55;

    fn resting(ends: Poses) -> Self {
        Self {
            starts: Poses::new(),
            ends,
            start_time: f64::NEG_INFINITY,
            dragged: None,
        }
    }

    pub fn is_moving(&self, time: f64) -> bool {
        time - self.start_time < Self::DURATION
    }

    /// Where a part is in the end.
    pub fn end(&self, part: &Part) -> Option<Pose> {
        self.ends.get(part).copied()
    }

    pub fn pose(&self, part: &Part, time: f64) -> Option<Pose> {
        self.end(part).map(|end| self.on_the_way(part, end, time))
    }

    /// All parts of a bubble around apps that it shares.
    pub fn branches(&self, place: &Place, time: f64) -> impl Iterator<Item = (u32, Pose)> {
        let branch = |group| Part::Branch(place.clone(), group);
        let branches = self.ends.range(branch(0)..=branch(u32::MAX));
        branches.filter_map(move |(part, end)| match part {
            Part::Branch(_, group) => Some((*group, self.on_the_way(part, *end, time))),
            _ => None,
        })
    }

    fn on_the_way(&self, part: &Part, end: Pose, time: f64) -> Pose {
        let start = self.starts.get(part).filter(|_| self.is_moving(time));
        let mut pose = start.map_or(end, |start| {
            let progress = (time - self.start_time) / Self::DURATION;
            start.moved_toward(end, smootherstep(progress))
        });
        if let Some((parts, way)) = &self.dragged
            && parts.contains(part)
        {
            pose.center = pose.center.moved(way.x, way.y);
        }
        pose
    }

    /// Without a time, everything is there at once.
    ///
    /// - `stretch`: how much the area has grown, which everything follows at once
    /// - `entrance`: where a new part starts, if it knows where the parts before it start
    /// - `exit`: where a part goes that is no longer there
    pub fn go(
        &mut self,
        new: Poses,
        time: Option<f64>,
        stretch: Size,
        entrance: impl Fn(&Part, Pose, &Poses) -> Pose,
        exit: impl Fn(&Part, Pose) -> Pose,
    ) {
        let Some(time) = time else {
            *self = Self::resting(new);
            return;
        };
        let mut starts = self.current(time);
        for pose in starts.values_mut() {
            pose.center.x *= stretch.width;
            pose.center.y *= stretch.height;
        }
        let mut ends = new;
        for (part, pose) in &ends {
            if !starts.contains_key(part) {
                let start = entrance(part, *pose, &starts);
                starts.insert(part.clone(), start);
            }
        }
        for (part, pose) in &starts {
            if !ends.contains_key(part) && pose.opacity > 0.0 {
                ends.insert(part.clone(), exit(part, *pose));
            }
        }
        *self = Self {
            starts,
            ends,
            start_time: time,
            dragged: None,
        };
    }

    /// Lets parts follow the pointer.
    pub fn drag(&mut self, parts: BTreeSet<Part>, way: Point) {
        self.dragged = Some((parts, way));
    }

    /// The dragged parts go back from where they are.
    pub fn end_drag(&mut self, time: Option<f64>) {
        if self.dragged.is_none() {
            return;
        }
        self.starts = time.map(|time| self.current(time)).unwrap_or_default();
        self.start_time = time.unwrap_or(f64::NEG_INFINITY);
        self.dragged = None;
    }

    fn current(&self, time: f64) -> Poses {
        let ends = self.ends.iter();
        ends.map(|(part, end)| (part.clone(), self.on_the_way(part, *end, time)))
            .collect()
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn soft_values_reach_their_goals() {
        let mut values = SoftValues::default();
        values.goals.insert("work", 1.0);
        assert!(values.is_moving() && values.get(&"work") == 0.0);
        values.step(Some(1.0 / 60.0));
        let first = values.get(&"work");
        assert!(first > 0.1 && first < 0.3, "{first}");
        for _ in 0..60 {
            values.step(Some(1.0 / 60.0));
        }
        assert!(!values.is_moving() && values.get(&"work") == 1.0);
        values.goals.clear();
        values.step(None);
        assert!(!values.is_moving() && values.get(&"work") == 0.0);
    }

    #[test]
    fn everything_moves_smoothly() {
        let part = Part::App("notes".to_owned());
        let go = |motion: &mut Motion, x: f64, time: Option<f64>| {
            let pose = Pose::new(Point::new(x, 0.0), 10.0);
            let new = Poses::from([(part.clone(), pose)]);
            let stretch = Size::new(1.0, 1.0);
            motion.go(new, time, stretch, |_, pose, _| pose, |_, pose| pose);
        };
        let center = |motion: &Motion, time: f64| motion.pose(&part, time).unwrap().center;
        let mut motion = Motion::default();
        go(&mut motion, 100.0, None);
        assert!(center(&motion, 0.0).x == 100.0 && !motion.is_moving(0.0));

        // An app goes straight to its new place.
        go(&mut motion, 200.0, Some(10.0));
        let mut last = 100.0;
        for step in 0..=20 {
            let x = center(&motion, 10.0 + Motion::DURATION * f64::from(step) / 20.0).x;
            assert!(x >= last && x <= 200.0, "from {last} to {x}");
            last = x;
        }
        assert_eq!(last, 200.0);

        // Something else happens when it is halfway there.
        go(&mut motion, 300.0, Some(20.0));
        let halfway = 20.0 + Motion::DURATION / 2.0;
        go(&mut motion, 0.0, Some(halfway));
        assert!((center(&motion, halfway).x - 250.0).abs() < 0.01);

        // It follows the pointer, and goes back from there.
        motion.drag(BTreeSet::from([part.clone()]), Point::new(0.0, 40.0));
        assert_eq!(center(&motion, halfway + 5.0), Point::new(0.0, 40.0));
        motion.end_drag(Some(halfway + 5.0));
        assert_eq!(center(&motion, halfway + 5.0).y, 40.0);
        assert_eq!(center(&motion, halfway + 6.0).y, 0.0);
    }

    #[test]
    fn parts_leave_and_new_ones_know_where_their_bubble_starts() {
        let home = Part::Home(Place::Quick);
        let app = Part::App("notes".to_owned());
        let at = |x: f64| Pose::new(Point::new(x, 0.0), 10.0);
        let mut motion = Motion::default();
        motion.go(
            Poses::from([(home.clone(), at(50.0))]),
            None,
            Size::new(1.0, 1.0),
            |_, pose, _| pose,
            |_, pose| pose,
        );
        motion.go(
            Poses::from([(app.clone(), at(90.0))]),
            Some(0.0),
            Size::new(2.0, 1.0),
            |_, _, starts| starts[&home],
            |_, pose| Pose {
                opacity: 0.0,
                ..pose
            },
        );
        // The area is twice as wide now.
        assert_eq!(motion.pose(&app, 0.0).unwrap().center.x, 100.0);
        let opacity = |part: &Part, time: f64| motion.pose(part, time).unwrap().opacity;
        assert!(opacity(&home, 0.1) > 0.5);
        assert_eq!([&home, &app].map(|part| opacity(part, 1.0)), [0.0, 1.0]);
    }
}
