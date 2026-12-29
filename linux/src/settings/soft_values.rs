//! Numbers that never jump, for example how much something is lit.
use crate::motion::{Kind, Number, Soft};
use gpui::{App, Window};
use std::collections::BTreeMap;
use std::time::Instant;

/// After a break, nothing should jump.
const LONGEST_STEP: f64 = 1.0 / 30.0;

/// Numbers that follow their goals softly.
pub struct SoftValues<Key, N = f64> {
    values: BTreeMap<Key, Soft<N>>,
    /// What is not in here goes back to 0.
    pub goals: BTreeMap<Key, N>,
    /// As long as something moves.
    last_step: Option<Instant>,
}

impl<Key, N> Default for SoftValues<Key, N> {
    fn default() -> Self {
        Self {
            values: BTreeMap::new(),
            goals: BTreeMap::new(),
            last_step: None,
        }
    }
}

impl<Key: Ord + Clone, N: Number> SoftValues<Key, N> {
    pub fn get(&self, key: &Key) -> N {
        self.values.get(key).copied().unwrap_or_default().value
    }

    pub fn is_moving(&self) -> bool {
        let mut pairs = self.values.iter().zip(&self.goals);
        self.values.len() != self.goals.len()
            || pairs.any(|((key, soft), (other, goal))| key != other || *soft != Soft::new(*goal))
    }

    /// Something that was not there before starts at its goal.
    pub fn place(&mut self, key: Key, goal: N) {
        self.values
            .entry(key.clone())
            .or_insert_with(|| Soft::new(goal));
        self.goals.insert(key, goal);
    }

    /// Moves on to this moment. As long as something moves, the view that draws itself now gets another
    /// picture after this one.
    pub fn animate(&mut self, kind: impl Fn(&Key) -> Kind, window: &Window, cx: &App) {
        let now = Instant::now();
        // The first picture after a rest is only the beginning.
        let past = self
            .last_step
            .map_or(0.0, |last| (now - last).as_secs_f64());
        let seconds = (!cx.reduce_motion()).then_some(past.min(LONGEST_STEP));
        self.step(seconds, |key| kind(key).time());
        self.last_step = self.is_moving().then_some(now);
        if self.is_moving() {
            window.request_animation_frame();
        }
    }

    /// Without `seconds`, every number reaches its goal at once. Otherwise, it needs so much `time`.
    pub fn step(&mut self, seconds: Option<f64>, time: impl Fn(&Key) -> f64) {
        if !self.is_moving() {
            return;
        }
        for key in self.goals.keys() {
            if !self.values.contains_key(key) {
                self.values.insert(key.clone(), Soft::default());
            }
        }
        self.values.retain(|key, soft| {
            let goal = self.goals.get(key);
            let end = goal.copied().unwrap_or_default();
            let moves =
                seconds.is_some_and(|seconds| soft.approach(end, time(key), seconds, 0.002));
            if !moves {
                *soft = Soft::new(end);
            }
            goal.is_some() || moves
        });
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
        // It starts and ends slowly.
        let mut last = 0.0;
        let steps = [0; 6].map(|_| {
            values.step(Some(0.05), |_| 0.3);
            let way = values.get(&"work") - last;
            last = values.get(&"work");
            way
        });
        assert!(steps[0] < 0.3 && steps[1] > steps[0], "{steps:?}");
        assert!(steps[1..].is_sorted_by(|one, other| one > other) && last < 1.0);
        for _ in 0..6 {
            values.step(Some(0.05), |_| 0.3);
        }
        assert!(!values.is_moving() && values.get(&"work") == 1.0);
        values.goals.clear();
        values.step(None, |_| 0.3);
        assert!(!values.is_moving() && values.get(&"work") == 0.0);
        values.place("study", 3.0);
        assert!(!values.is_moving() && values.get(&"study") == 3.0);
    }
}
