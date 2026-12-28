//! How everything in the settings moves. Nothing starts or stops with a jerk.
//!
//! What somebody can interrupt follows a critically damped spring: it speeds up softly, slows down in
//! time and never goes too far. What goes from one place to another in a fixed time takes the curve with
//! the least jerk. Both apps have the same numbers, see `shared/fixtures/motion-cases.json`.
use std::cell::RefCell;
use std::collections::BTreeMap;
use std::f64::consts::TAU;
use std::ops::{Add, Mul, Sub};

/// A kind of movement that can be tuned on its own.
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub enum Kind {
    // The page
    Lean,
    Highlight,
    Click,
    Page,
    // The bubbles
    Follow,
    Place,
    Wave,
    Shine,
}

/// How a kind of movement feels.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Feel {
    /// How many seconds something needs until it is there.
    pub time: f64,
    /// How far it goes, or how much of it is visible. 1 is the standard.
    pub strength: f64,
}

/// What the user has changed. Everything else feels as usual.
pub type Feels = BTreeMap<Kind, Feel>;

/// How strong a movement can be, compared to the standard.
pub const STRENGTHS: [f64; 2] = [0.0, 2.0];
/// How often the slider for the strength stops from one to the next whole number.
pub const STRENGTH_STOPS: f64 = 20.0;

thread_local! {
    /// Only the thread of the windows moves anything.
    static CHANGES: RefCell<Feels> = const { RefCell::new(Feels::new()) };
}

pub fn set_changes(changes: &Feels) {
    CHANGES.with_borrow_mut(|now| now.clone_from(changes));
}

impl Kind {
    pub const ALL: [Self; 8] = [
        Self::Lean,
        Self::Highlight,
        Self::Click,
        Self::Page,
        Self::Follow,
        Self::Place,
        Self::Wave,
        Self::Shine,
    ];

    /// The name in the settings file.
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Lean => "lean",
            Self::Highlight => "highlight",
            Self::Click => "click",
            Self::Page => "page",
            Self::Follow => "follow",
            Self::Place => "place",
            Self::Wave => "wave",
            Self::Shine => "shine",
        }
    }

    pub fn standard(self) -> Feel {
        let time = match self {
            Self::Lean | Self::Shine => 0.6,
            Self::Highlight => 0.35,
            Self::Click => 0.3,
            Self::Page => 0.45,
            Self::Follow | Self::Place => 0.7,
            Self::Wave => 9.0,
        };
        Feel {
            time,
            strength: 1.0,
        }
    }

    /// How long a movement can take. A wave is slow, because it never ends.
    pub fn times(self) -> [f64; 2] {
        if self == Self::Wave {
            [2.0, 30.0]
        } else {
            [0.05, 1.5]
        }
    }

    /// Where its slider stops in each second, so that the standard is easy to find again.
    pub fn stops(self) -> f64 {
        if self == Self::Wave { 2.0 } else { 20.0 }
    }

    /// What goes to a new place goes all the way.
    pub fn has_strength(self) -> bool {
        self != Self::Place
    }

    /// How it feels now.
    pub fn feel(self) -> Feel {
        CHANGES.with_borrow(|changes| self.feel_in(changes))
    }

    pub fn feel_in(self, changes: &Feels) -> Feel {
        changes
            .get(&self)
            .copied()
            .unwrap_or_else(|| self.standard())
    }

    /// How many seconds it needs now.
    pub fn time(self) -> f64 {
        self.feel().time
    }

    /// How strong it is now, compared to the standard.
    pub fn strength(self) -> f64 {
        self.feel().strength
    }

    /// How much faster it goes than usual now.
    pub fn haste(self) -> f64 {
        self.feel().haste(self)
    }
}

impl Feel {
    /// How much faster a kind of movement goes than usual if it feels like this.
    pub fn haste(self, kind: Kind) -> f64 {
        kind.standard().time / self.time.max(0.001)
    }

    pub fn limited(self, kind: Kind) -> Self {
        let within = |value: f64, [least, most]: [f64; 2]| value.clamp(least, most);
        Self {
            time: within(self.time, kind.times()),
            strength: within(self.strength, STRENGTHS),
        }
    }

    /// At the closest stops of the sliders.
    pub fn at_stops(self, kind: Kind) -> Self {
        let stop = |value: f64, count: f64| (value * count).round() / count;
        let feel = Self {
            time: stop(self.time, kind.stops()),
            strength: stop(self.strength, STRENGTH_STOPS),
        };
        feel.limited(kind)
    }
}

/// How fast the spring is that needs so much time, in radians per second.
pub fn pace(time: f64) -> f64 {
    TAU / time.max(0.001)
}

/// Starts and ends without a jerk, from 0 to 1.
pub fn smootherstep(progress: f64) -> f64 {
    let t = progress.clamp(0.0, 1.0);
    t * t * t * (t * (t * 6.0 - 15.0) + 10.0)
}

/// How much something leans toward a pointer that is above it, from -1 to 1. The place goes from -1 at
/// one end to 1 at the other. It is nothing at both ends, so it neither jumps when the pointer comes nor
/// when it goes.
pub fn lean(place: f64) -> f64 {
    let place = place.clamp(-1.0, 1.0);
    let rest = 1.0 - place * place;
    place * rest * rest * 3.4939
}

/// A number, or a way.
pub trait Number:
    Copy + Default + PartialEq + Add<Output = Self> + Sub<Output = Self> + Mul<f64, Output = Self>
{
    fn length(self) -> f64;
}

impl Number for f64 {
    fn length(self) -> f64 {
        self.abs()
    }
}

/// Follows its goal like a critically damped spring.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Soft<N> {
    pub value: N,
    pub speed: N,
}

impl<N: Number> Soft<N> {
    pub fn new(value: N) -> Self {
        Self {
            value,
            speed: N::default(),
        }
    }

    /// `time` is how many seconds it needs until it is almost there.
    pub fn follow(&mut self, goal: N, time: f64, seconds: f64) {
        let pace = pace(time);
        let rest = (-pace * seconds).exp();
        let distance = self.value - goal;
        let pull = self.speed + distance * pace;
        self.value = goal + (distance + pull * seconds) * rest;
        self.speed = (self.speed - pull * (pace * seconds)) * rest;
    }

    /// The same, but it stops as soon as nobody would see the rest of the way, which is less than `near`.
    /// Returns whether it still moves.
    pub fn approach(&mut self, goal: N, time: f64, seconds: f64, near: f64) -> bool {
        self.follow(goal, time, seconds);
        let moves = (self.value - goal).length() >= near || self.speed.length() >= near * 10.0;
        if !moves {
            *self = Self::new(goal);
        }
        moves
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde::Deserialize;

    #[derive(Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Fixture {
        standard: BTreeMap<String, f64>,
        limits: Limits,
        follow_cases: Vec<Case>,
        travel: Vec<[f64; 2]>,
        leaning: Vec<[f64; 2]>,
    }

    #[derive(Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Limits {
        time: [f64; 2],
        wave_time: [f64; 2],
        strength: [f64; 2],
    }

    #[derive(Deserialize)]
    struct Case {
        name: String,
        time: f64,
        start: f64,
        speed: f64,
        goal: f64,
        /// Seconds, place and speed.
        expected: Vec<[f64; 3]>,
    }

    fn cases() -> Fixture {
        let text = include_str!("../../shared/fixtures/motion-cases.json");
        serde_json::from_str(text).unwrap()
    }

    #[test]
    fn everything_moves_like_on_the_mac() {
        let cases = cases();
        let standard = Kind::ALL.map(|kind| (kind.as_str().to_owned(), kind.standard().time));
        assert_eq!(cases.standard, BTreeMap::from(standard));
        for kind in Kind::ALL {
            let limits = &cases.limits;
            let times = if kind == Kind::Wave {
                limits.wave_time
            } else {
                limits.time
            };
            assert_eq!(kind.times(), times);
            assert_eq!(kind.standard().at_stops(kind), kind.standard());
        }
        assert_eq!(cases.limits.strength, STRENGTHS);
        for case in cases.follow_cases {
            for picture in [None, Some(60.0), Some(120.0)] {
                let mut soft = Soft {
                    value: case.start,
                    speed: case.speed,
                };
                let mut past = 0.0;
                for &[seconds, place, speed] in &case.expected {
                    // The way does not depend on the number of pictures.
                    let steps = picture.map_or(1.0, |count| (seconds - past) * count);
                    let steps = f64::max(steps, 1.0).ceil();
                    for _ in 0..steps as usize {
                        soft.follow(case.goal, case.time, (seconds - past) / steps);
                    }
                    past = seconds;
                    let is_near = |one: f64, other: f64| (one - other).abs() < 0.002;
                    assert!(
                        is_near(soft.value, place) && is_near(soft.speed, speed),
                        "{} after {seconds}: {soft:?}",
                        case.name
                    );
                }
            }
        }
        for [part, place] in cases.travel {
            assert!((smootherstep(part) - place).abs() < 0.0001, "{part}");
        }
        for [place, expected] in cases.leaning {
            assert!((lean(place) - expected).abs() < 0.0001, "{place}");
        }
    }

    #[test]
    fn nothing_swings_and_everything_stops() {
        for kind in Kind::ALL.into_iter().filter(|kind| *kind != Kind::Wave) {
            for frames in [30.0, 60.0, 120.0] {
                let mut soft = Soft::new(0.0);
                let (mut last, mut count) = (0.0, 0);
                while soft.approach(1.0, kind.time(), 1.0 / frames, 0.002) {
                    assert!(soft.value > last && soft.value < 1.0);
                    last = soft.value;
                    count += 1;
                }
                assert_eq!(soft, Soft::new(1.0));
                let seconds = f64::from(count) / frames;
                assert!(seconds < kind.time() * 1.6, "{kind:?}: {seconds}");
            }
        }
    }

    #[test]
    fn changes_only_count_for_their_kind() {
        let feel = Feel {
            time: 0.35,
            strength: 0.5,
        };
        set_changes(&Feels::from([(Kind::Follow, feel)]));
        assert_eq!(Kind::Follow.feel(), feel);
        assert_eq!(Kind::Follow.haste(), 2.0);
        assert_eq!(Kind::Place.feel(), Kind::Place.standard());
        set_changes(&Feels::new());
        assert_eq!(Kind::Follow.haste(), 1.0);
    }

    #[test]
    fn sliders_stop_at_round_numbers() {
        let at = |kind: Kind, time, strength| {
            let feel = Feel { time, strength }.at_stops(kind);
            (feel.time, feel.strength)
        };
        assert_eq!(at(Kind::Lean, 0.873, 0.512), (0.85, 0.5));
        assert_eq!(at(Kind::Lean, 0.0, -1.0), (0.05, 0.0));
        assert_eq!(at(Kind::Lean, 9.0, 9.0), (1.5, 2.0));
        assert_eq!(at(Kind::Wave, 6.7, 1.0), (6.5, 1.0));
        assert_eq!(at(Kind::Wave, 90.0, 1.0), (30.0, 1.0));
    }
}
