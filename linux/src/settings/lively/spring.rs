//! Movements that take time.

/// A number that swings to its goal.
#[derive(Clone, Copy, Debug, Default)]
pub struct Spring {
    pub at: f32,
    speed: f32,
}

/// How strongly a spring pulls, and how soon it calms down.
#[derive(Clone, Copy)]
pub struct Strength {
    pub pull: f32,
    pub damping: f32,
}

impl Spring {
    pub fn new(at: f32) -> Self {
        Self { at, speed: 0.0 }
    }

    /// Returns whether it still moves.
    pub fn step(&mut self, goal: f32, strength: Strength, seconds: f32) -> bool {
        // Long steps would make it swing more and more.
        let steps = (seconds * 480.0).ceil().max(1.0);
        let step = seconds / steps;
        for _ in 0..steps as usize {
            let pull = (goal - self.at) * strength.pull;
            self.speed += (pull - self.speed * strength.damping) * step;
            self.at += self.speed * step;
        }
        let moves = (goal - self.at).abs() > 0.02 || self.speed.abs() > 0.4;
        if !moves {
            *self = Self::new(goal);
        }
        moves
    }
}

/// Comes closer to a goal, by a part of the way that is left. Returns whether it still moves.
pub fn approach(value: &mut f32, goal: f32, speed: f32, seconds: f32) -> bool {
    *value += (goal - *value) * (1.0 - (-seconds * speed).exp());
    let moves = (goal - *value).abs() > 0.004;
    if !moves {
        *value = goal;
    }
    moves
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn springs_reach_their_goal_at_any_frame_rate() {
        for frames in [30.0, 60.0, 144.0] {
            let mut spring = Spring::default();
            let strength = Strength {
                pull: 260.0,
                damping: 17.0,
            };
            let mut highest = 0.0_f32;
            let mut count = 0;
            while spring.step(2.0, strength, 1.0 / frames) {
                highest = highest.max(spring.at);
                count += 1;
                assert!(count < 200, "it should come to rest");
            }
            assert!(spring.at == 2.0);
            assert!(
                highest > 2.05 && highest < 2.5,
                "it should swing a bit: {highest}"
            );
        }
    }

    #[test]
    fn numbers_come_closer_without_going_too_far() {
        let mut value = 0.0;
        while approach(&mut value, 1.0, 14.0, 1.0 / 60.0) {
            assert!(value < 1.0);
        }
        assert!(value == 1.0);
    }
}
