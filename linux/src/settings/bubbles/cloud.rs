//! A soft shape: discs that flow into each other, with an outline that is always in motion.
use super::geometry::{Point, Rect, smootherstep};
use super::layout::Disc;

/// The outline fades over this distance to both sides.
pub const EDGE: f32 = 9.0;
/// How far two parts reach to flow into each other.
const JOINT: f32 = 30.0;
/// How far the pointer attracts the outline.
const PULL_WIDTH: f32 = 52.0;

#[derive(Default)]
pub struct Cloud {
    lobes: Vec<Lobe>,
    bridges: Vec<Bridge>,
    pub color: [f32; 3],
    /// How visible the inside and the outline are.
    pub strength: f32,
    pub rim: f32,
    pub pointer: Point,
    /// How much the outline comes closer to the pointer.
    pub pull: f32,
}

impl Cloud {
    pub fn add(&mut self, disc: Disc, waves: Waves) {
        self.lobes.push(Lobe {
            x: disc.center.x as f32,
            y: disc.center.y as f32,
            radius: disc.radius as f32,
            waves,
        });
    }

    /// Goes around two discs in straight lines. The farther they are apart, the thinner it gets.
    pub fn connect(&mut self, first: Disc, second: Disc) {
        let free = first.center.distance(second.center) - first.radius - second.radius;
        let thinness = smootherstep(free / 40.0);
        let neck = first.radius.min(second.radius) * 0.5;
        let thinned = |disc: Disc| {
            let radius = disc.radius * 0.94;
            Disc {
                center: disc.center,
                radius: radius + (neck - radius) * thinness,
            }
        };
        self.bridges
            .extend(Bridge::new(thinned(first), thinned(second)));
    }

    /// How far a point is inside. Less than 0 for a point outside.
    pub fn depth(&self, point: Point) -> f64 {
        let mut depth = [0.0];
        self.measure(&mut depth, point.x as f32, 0.0, point.y as f32);
        f64::from(depth[0])
    }

    /// The same for a row of points at once.
    pub fn measure(&self, depths: &mut [f32], x: f32, step: f32, y: f32) {
        depths.fill(-1000.0);
        for lobe in &self.lobes {
            lobe.join(depths, x, step, y);
        }
        for bridge in &self.bridges {
            bridge.join(depths, x, step, y);
        }
        if self.pull <= 0.0 {
            return;
        }
        let left = x - self.pointer.x as f32;
        let dy = (y - self.pointer.y as f32) / PULL_WIDTH;
        for (index, depth) in depths.iter_mut().enumerate() {
            let dx = (left + index as f32 * step) / PULL_WIDTH;
            let near = 1.0 / (1.0 + dx * dx + dy * dy);
            *depth += self.pull * near * near;
        }
    }

    /// Everything that is visible of it.
    pub fn frame(&self) -> Rect {
        let reach = f64::from(EDGE + JOINT / 4.0 + self.pull);
        let mut ends = [
            f64::INFINITY,
            f64::INFINITY,
            f64::NEG_INFINITY,
            f64::NEG_INFINITY,
        ];
        for lobe in &self.lobes {
            let radius = f64::from(lobe.radius) * 1.08 + reach;
            let (x, y) = (f64::from(lobe.x), f64::from(lobe.y));
            ends[0] = ends[0].min(x - radius);
            ends[1] = ends[1].min(y - radius);
            ends[2] = ends[2].max(x + radius);
            ends[3] = ends[3].max(y + radius);
        }
        if self.lobes.is_empty() {
            return Rect::default();
        }
        Rect::new(ends[0], ends[1], ends[2] - ends[0], ends[3] - ends[1])
    }
}

/// Two, three and five waves around an outline, each with its own strength and angle.
pub struct Waves {
    two: (f32, f32),
    three: (f32, f32),
    five: (f32, f32),
}

impl Waves {
    /// The seed makes every outline look different.
    pub fn new(seed: f64, time: f64) -> Self {
        let wave = |strength: f64, angle: f64| {
            let (sine, cosine) = angle.sin_cos();
            ((strength * cosine) as f32, (strength * sine) as f32)
        };
        Self {
            two: wave(0.030, seed * 1.7 + time * 0.50),
            three: wave(0.026, seed * 2.9 - time * 0.62),
            five: wave(0.016, seed * 4.1 + time * 0.80),
        }
    }
}

/// A disc with waves around it.
struct Lobe {
    x: f32,
    y: f32,
    radius: f32,
    waves: Waves,
}

impl Lobe {
    fn join(&self, depths: &mut [f32], x: f32, step: f32, y: f32) {
        let Waves { two, three, five } = self.waves;
        let (radius, left, dy) = (self.radius, x - self.x, y - self.y);
        for (index, depth) in depths.iter_mut().enumerate() {
            let dx = left + index as f32 * step;
            let length = (dx * dx + dy * dy).sqrt();
            let inverse = 1.0 / larger(length, 0.001);
            // The angle of each wave follows from the one before, without any trigonometry.
            let (c, s) = (dx * inverse, dy * inverse);
            let (c2, s2) = (c * c - s * s, 2.0 * c * s);
            let (c3, s3) = (c2 * c - s2 * s, s2 * c + c2 * s);
            let (c5, s5) = (c3 * c2 - s3 * s2, s3 * c2 + c3 * s2);
            let wave =
                two.0 * c2 + two.1 * s2 + three.0 * c3 + three.1 * s3 + five.0 * c5 + five.1 * s5;
            *depth = joined(*depth, radius * (1.0 + wave) - length);
        }
    }
}

/// The straight outline around two discs of different sizes.
struct Bridge {
    start: (f32, f32),
    way: (f32, f32),
    square: f32,
    start_radius: f32,
    end_radius: f32,
    slope: (f32, f32),
}

impl Bridge {
    /// Nothing if one disc is inside the other one.
    fn new(first: Disc, second: Disc) -> Option<Self> {
        let start = (first.center.x as f32, first.center.y as f32);
        let end = (second.center.x as f32, second.center.y as f32);
        let way = (end.0 - start.0, end.1 - start.1);
        let square = way.0 * way.0 + way.1 * way.1;
        let (start_radius, end_radius) = (first.radius as f32, second.radius as f32);
        let difference = start_radius - end_radius;
        (square > difference * difference + 1.0).then(|| Self {
            start,
            way,
            square,
            start_radius,
            end_radius,
            slope: ((square - difference * difference).sqrt(), difference),
        })
    }

    fn join(&self, depths: &mut [f32], x: f32, step: f32, y: f32) {
        let Self {
            start,
            way,
            square,
            start_radius,
            end_radius,
            slope,
        } = *self;
        let (inverse, left, dy) = (1.0 / square, x - start.0, y - start.1);
        for (index, depth) in depths.iter_mut().enumerate() {
            let dx = left + index as f32 * step;
            let along = (dx * way.0 + dy * way.1) * inverse;
            let side = (dx * way.1 - dy * way.0).abs() * inverse;
            let position = slope.0 * along - slope.1 * side;
            let far = side * side + along * along;
            let from_start = (square * far).sqrt() - start_radius;
            let from_end = (square * larger(far + 1.0 - 2.0 * along, 0.0)).sqrt() - end_radius;
            let from_side = slope.0 * side + slope.1 * along - start_radius;
            let distance = if position < 0.0 {
                from_start
            } else if position > slope.0 {
                from_end
            } else {
                from_side
            };
            *depth = joined(*depth, -distance);
        }
    }
}

/// The larger one of two depths, but without an edge where they meet.
fn joined(first: f32, second: f32) -> f32 {
    let near = larger(JOINT - (first - second).abs(), 0.0) / JOINT;
    larger(first, second) + near * near * JOINT * 0.25
}

/// `f32::max` also takes care of numbers that are none, which would make this twice as slow.
#[inline]
fn larger(first: f32, second: f32) -> f32 {
    if first > second { first } else { second }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn clouds_go_around_their_discs() {
        let disc = |x: f64, radius: f64| Disc {
            center: Point::new(x, 100.0),
            radius,
        };
        let (home, shared) = (disc(100.0, 50.0), disc(260.0, 30.0));
        let mut cloud = Cloud::default();
        assert_eq!(cloud.frame(), Rect::default());
        cloud.add(home, Waves::new(1.0, 2.0));
        cloud.add(shared, Waves::new(2.0, 2.0));
        cloud.connect(home, shared);
        for (x, y) in [(100.0, 100.0), (260.0, 100.0), (190.0, 100.0)] {
            assert!(
                cloud.depth(Point::new(x, y)) > 0.0,
                "{x}, {y} should be inside"
            );
        }
        for (x, y) in [(100.0, 180.0), (190.0, 160.0), (320.0, 100.0)] {
            assert!(
                cloud.depth(Point::new(x, y)) < 0.0,
                "{x}, {y} should be outside"
            );
        }
        let frame = cloud.frame();
        assert!(
            frame.contains(Point::new(40.0, 100.0)) && frame.contains(Point::new(300.0, 100.0))
        );
        // The outline comes closer to the pointer.
        let point = Point::new(100.0, 156.0);
        let depth = cloud.depth(point);
        cloud.pointer = point;
        cloud.pull = 9.0;
        assert!((cloud.depth(point) - depth - 9.0).abs() < 0.01);
    }
}
