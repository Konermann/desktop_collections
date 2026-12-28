//! Takes back what somebody has changed about apps and bubbles in the settings, step by step.
use super::model::{AppRule, Preferences};
use crate::platform::BubblePlaces;
use std::collections::HashMap;

/// Nobody goes back further, and it needs little memory.
const MAXIMUM: usize = 100;

/// Everything that a step can change.
#[derive(Clone, PartialEq)]
pub struct Choices {
    apps: HashMap<String, AppRule>,
    bubbles: BubblePlaces,
}

impl Choices {
    pub fn of(preferences: &Preferences) -> Self {
        Self {
            apps: preferences.apps.clone(),
            bubbles: preferences.bubble_places.clone(),
        }
    }
}

#[derive(Default)]
pub struct Steps {
    before: Vec<Choices>,
    /// What somebody has taken back.
    after: Vec<Choices>,
}

impl Steps {
    /// Remembers a change, if it was one.
    pub fn add(&mut self, before: Choices, now: &Preferences) {
        if before == Choices::of(now) {
            return;
        }
        if self.before.len() == MAXIMUM {
            self.before.remove(0);
        }
        self.before.push(before);
        self.after.clear();
    }

    /// Goes one step back, or does it `again`. Returns whether there was one.
    pub fn take(&mut self, again: bool, preferences: &mut Preferences) -> bool {
        let (from, to) = if again {
            (&mut self.after, &mut self.before)
        } else {
            (&mut self.before, &mut self.after)
        };
        let Some(Choices { apps, bubbles }) = from.pop() else {
            return false;
        };
        to.push(Choices::of(preferences));
        preferences.apps = apps;
        preferences.bubble_places = bubbles;
        true
    }

    /// After a change that no step can take back.
    pub fn clear(&mut self) {
        *self = Self::default();
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn steps_go_back_in_their_order() {
        let mut preferences = Preferences::default();
        let mut steps = Steps::default();
        let mut change = |steps: &mut Steps, change: &dyn Fn(&mut Preferences)| {
            let before = Choices::of(&preferences);
            change(&mut preferences);
            steps.add(before, &preferences);
        };
        let place = |preferences: &mut Preferences, x: f64| {
            let places = [("work".to_owned(), [x, 0.5])].into();
            preferences.bubble_places = BubblePlaces {
                places,
                app_size: 0.1,
            };
        };
        change(&mut steps, &|preferences| {
            let rule = preferences.apps.entry("mail".to_owned()).or_default();
            rule.assign("work", true);
        });
        change(&mut steps, &|preferences| place(preferences, 0.2));
        change(&mut steps, &|_| {});
        change(&mut steps, &|preferences| {
            preferences.apps.get_mut("mail").unwrap().set_quick(true);
        });

        let state = |preferences: &Preferences| {
            let mail = preferences.apps.get("mail");
            let places = &preferences.bubble_places.places;
            (
                mail.map(|rule| (rule.quick, rule.collections.len())),
                places.get("work").map(|place| place[0]),
            )
        };
        let states = [
            (None, None),
            (Some((false, 1)), None),
            (Some((false, 1)), Some(0.2)),
            (Some((true, 1)), Some(0.2)),
        ];
        assert_eq!(state(&preferences), states[3]);
        for expected in [states[2], states[1], states[0]] {
            assert!(steps.take(false, &mut preferences));
            assert_eq!(state(&preferences), expected);
        }
        assert!(!steps.take(false, &mut preferences));
        for expected in &states[1..] {
            assert!(steps.take(true, &mut preferences));
            assert_eq!(state(&preferences), *expected);
        }
        assert!(!steps.take(true, &mut preferences));

        // A new change ends what somebody could do again.
        steps.take(false, &mut preferences);
        let before = Choices::of(&preferences);
        place(&mut preferences, 0.8);
        steps.add(before, &preferences);
        assert!(!steps.take(true, &mut preferences));
        steps.clear();
        assert!(!steps.take(false, &mut preferences));
    }

    #[test]
    fn steps_need_little_memory() {
        let mut preferences = Preferences::default();
        let mut steps = Steps::default();
        for step in 0..2 * MAXIMUM {
            let before = Choices::of(&preferences);
            preferences.bubble_places.app_size = step as f64 + 1.0;
            steps.add(before, &preferences);
        }
        let mut count = 0;
        while steps.take(false, &mut preferences) {
            count += 1;
        }
        assert_eq!(count, MAXIMUM);
        assert_eq!(preferences.bubble_places.app_size, MAXIMUM as f64);
    }
}
