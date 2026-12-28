//! Numbers that never jump, for example how much something is lit.
use gpui::{App, Window};
use std::collections::{BTreeMap, BTreeSet};
use std::time::Instant;

/// Numbers that follow their goals softly.
pub struct SoftValues<Key> {
    values: BTreeMap<Key, f64>,
    /// What is not in here goes back to 0.
    pub goals: BTreeMap<Key, f64>,
    last_step: Option<Instant>,
}

impl<Key> Default for SoftValues<Key> {
    fn default() -> Self {
        Self {
            values: BTreeMap::new(),
            goals: BTreeMap::new(),
            last_step: None,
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

    /// Something that was not there before starts at its goal.
    pub fn place(&mut self, key: Key, goal: f64) {
        self.values.entry(key.clone()).or_insert(goal);
        self.goals.insert(key, goal);
    }

    /// Moves on to this moment. As long as something moves, the view that draws itself now gets another
    /// picture after this one.
    pub fn animate(&mut self, window: &Window, cx: &App) {
        let now = Instant::now();
        // After a rest, the first picture is only the beginning.
        let seconds = self
            .last_step
            .replace(now)
            .map_or(0.0, |last| (now - last).as_secs_f64().min(1.0 / 60.0));
        self.step((!cx.reduce_motion()).then_some(seconds));
        if self.is_moving() {
            window.request_animation_frame();
        }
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
        values.place("study", 3.0);
        assert!(!values.is_moving() && values.get(&"study") == 3.0);
    }
}
