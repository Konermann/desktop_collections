//! The shape of a bubble: discs that flow into each other, with an outline that is always in motion.
//!
//! The graphics card draws it, see `bubbles.wgsl`. Here, it only answers what is under the pointer.
use super::content::Color;
use super::geometry::{Point, Size};
use super::layout::Disc;
use super::physics::State;
use crate::motion::smootherstep;

pub const SHADER: &str = include_str!("bubbles.wgsl");

/// How far two parts reach to flow into each other.
const JOINT: f64 = 30.0;
/// The glow goes this far beyond the outline.
const GLOW: f64 = 30.0;

/// What falls on all bubbles.
#[derive(Clone, Copy, Default)]
pub struct Light {
    pub is_dark: bool,
    pub pointer: Point,
    /// How far the outlines come closer to the pointer.
    pub pull: f64,
    /// How much light the bubbles reflect.
    pub shine: f64,
    /// The time for the streams of color inside the bubbles.
    pub time: f64,
}

/// The light on a bubble as long as there is no pointer: from the upper left.
///
/// It shows where the light comes from, and is as long as there is much of it, up to 1.
const LIGHT_AT_REST: Point = Point {
    x: -0.5524,
    y: -0.8336,
};

/// The light on a bubble. It comes from the pointer. Close to the middle it fades, because it has no
/// direction there. With the same strength everywhere, the reflection would jump to the other side.
pub fn light_from(pointer: Option<Point>, home: Disc) -> Point {
    pointer.map_or(LIGHT_AT_REST, |pointer| {
        let (way, half) = (pointer - home.center, home.radius / 2.0);
        way * (1.0 / (way.dot(way) + half * half).max(0.001).sqrt())
    })
}

#[derive(Default)]
pub struct Cloud {
    lobes: Vec<Lobe>,
    bridges: Vec<Bridge>,
    pub color: Color,
    pub opacity: f64,
    /// How much it stands out from the others.
    pub emphasis: f64,
    /// See [`light_from`].
    pub light: Point,
    /// Makes every bubble look different.
    seed: f64,
}

/// Four numbers for the shader.
type Four = [f32; 4];

fn four(numbers: [f64; 4]) -> Four {
    numbers.map(|number| number as f32)
}

/// Everything that the shader needs for a page of this size. `scale` is the number of pixels per point.
pub fn numbers(clouds: &[Cloud], light: &Light, size: Size, scale: f64) -> Vec<Four> {
    let Point { x, y } = light.pointer;
    let is_dark = f64::from(u8::from(light.is_dark));
    let mut numbers = vec![
        four([size.width, size.height, x, y]),
        four([scale, is_dark, light.pull, light.shine]),
        four([light.time, clouds.len() as f64, 0.0, 0.0]),
    ];
    for cloud in clouds {
        cloud.write(&mut numbers, light.pull);
    }
    numbers
}

impl Cloud {
    pub fn new(seed: f64) -> Self {
        Self {
            seed,
            ..Self::default()
        }
    }

    pub fn add(&mut self, disc: Disc, waves: Waves) {
        self.lobes.push(Lobe { disc, waves });
    }

    /// Goes around two discs in straight lines. The farther they are apart, the narrower it gets.
    pub fn connect(&mut self, first: Disc, second: Disc) {
        let free = first.center.distance(second.center) - first.radius - second.radius;
        let narrowness = smootherstep(free / 40.0);
        let neck = first.radius.min(second.radius) * 0.5;
        let thinned = |disc: Disc| {
            let radius = disc.radius * 0.94;
            Disc {
                center: disc.center,
                radius: radius + (neck - radius) * narrowness,
            }
        };
        let bridge = Bridge::new(thinned(first), thinned(second), narrowness);
        self.bridges.extend(bridge);
    }

    /// Whether some of its discs are so far apart that the bridge between them gets narrow.
    pub fn is_stretched(&self) -> bool {
        self.bridges.iter().any(|bridge| bridge.narrowness > 0.0)
    }

    /// Lets narrow bridges go behind a disc of another bubble, so that nothing there seems to belong to
    /// this one.
    pub fn cover(&mut self, disc: Disc, waves: impl Fn() -> Waves) {
        for bridge in self
            .bridges
            .iter_mut()
            .filter(|bridge| bridge.is_near(disc))
        {
            let waves = waves();
            bridge.covers.push(Lobe { disc, waves });
        }
    }

    /// How far a point is inside. Less than 0 for a point outside.
    pub fn depth(&self, point: Point) -> f64 {
        let lobes = self.lobes.iter().map(|lobe| lobe.depth(point));
        let bridges = self.bridges.iter();
        let bridges = bridges.filter(|bridge| !bridge.is_covered(point));
        let bridges = bridges.map(|bridge| bridge.depth(point));
        // The larger one of two depths, but without an edge where they meet.
        lobes.chain(bridges).fold(-1000.0, |first: f64, second| {
            let near = (JOINT - (first - second).abs()).max(0.0) / JOINT;
            first.max(second) + near * near * JOINT * 0.25
        })
    }

    /// The numbers that the shader reads, in the same order. `pull` is how far the outline comes closer to
    /// the pointer.
    fn write(&self, numbers: &mut Vec<Four>, pull: f64) {
        let [red, green, blue] = self.color.parts();
        numbers.push([red, green, blue, self.opacity as f32]);
        // The second color goes into both directions, so that neighbors do not become more similar.
        let is_even = self.seed as i64 % 2 == 0;
        let [red, green, blue] = self.color.turned(if is_even { 0.45 } else { -0.45 });
        numbers.push([red, green, blue, self.emphasis as f32]);
        numbers.push(four([self.light.x, self.light.y, self.seed, 0.0]));
        numbers.push(four(self.frame(GLOW + pull)));
        let covers = self.bridges.iter().map(|bridge| bridge.covers.len()).sum();
        let counts = [self.lobes.len(), self.bridges.len(), covers, 0];
        numbers.push(four(counts.map(|count| count as f64)));
        for lobe in &self.lobes {
            numbers.extend(lobe.numbers([0.0, 0.0]));
        }
        for bridge in &self.bridges {
            let (start, way, slope) = (bridge.start, bridge.way, bridge.slope);
            let radii = (bridge.start_radius, bridge.end_radius);
            numbers.push(four([start.x, start.y, way.x, way.y]));
            numbers.push(four([slope.x, slope.y, radii.0, radii.1]));
        }
        for (index, bridge) in self.bridges.iter().enumerate() {
            for cover in &bridge.covers {
                numbers.extend(cover.numbers([index as f64, bridge.narrowness]));
            }
        }
    }

    /// The left, top, right and bottom end of everything that is visible, with some space around it.
    fn frame(&self, space: f64) -> [f64; 4] {
        let nothing = [f64::MAX, f64::MAX, f64::MIN, f64::MIN];
        self.lobes.iter().fold(nothing, |frame, lobe| {
            // With its waves, and the soft corner between two parts.
            let (Point { x, y }, reach) = (lobe.disc.center, lobe.disc.radius * 1.25 + space);
            [
                frame[0].min(x - reach),
                frame[1].min(y - reach),
                frame[2].max(x + reach),
                frame[3].max(y + reach),
            ]
        })
    }
}

/// Two, three and five waves around an outline, each with its own strength and angle.
pub struct Waves {
    two: Point,
    three: Point,
    five: Point,
}

impl Waves {
    /// A disc gets longer in the direction in which it moves, and its waves get higher if something
    /// touches it.
    ///
    /// - `seed`: makes every outline look different
    /// - `strength`: how high the waves are
    pub fn new(seed: f64, time: f64, strength: f64, state: &State) -> Self {
        let wave = |height: f64, angle: f64| {
            let height = height * strength;
            Point::new(height * angle.cos(), height * angle.sin())
        };
        let State {
            stretch, unrest, ..
        } = state;
        Self {
            two: wave(0.014, seed * 1.7 + time * 0.50) + stretch.value,
            three: wave(0.011, seed * 2.9 - time * 0.62)
                + wave(0.009 * unrest * (time * 5.0).cos(), seed * 5.3),
            five: wave(0.005, seed * 4.1 + time * 0.80)
                + wave(0.003 * unrest * (time * 8.0).sin(), seed * 3.1),
        }
    }
}

/// A disc with waves around it.
struct Lobe {
    disc: Disc,
    waves: Waves,
}

impl Lobe {
    fn numbers(&self, more: [f64; 2]) -> [Four; 3] {
        let (Disc { center, radius }, Waves { two, three, five }) = (self.disc, &self.waves);
        [
            four([center.x, center.y, radius, 0.0]),
            four([two.x, two.y, three.x, three.y]),
            four([five.x, five.y, more[0], more[1]]),
        ]
    }

    fn depth(&self, point: Point) -> f64 {
        let way = point - self.disc.center;
        let length = way.length().max(0.001);
        // The angle of each wave follows from the one before, without any trigonometry.
        let turned = |first: Point, second: Point| {
            Point::new(
                first.x * second.x - first.y * second.y,
                first.y * second.x + first.x * second.y,
            )
        };
        let one = way * (1.0 / length);
        let two = turned(one, one);
        let three = turned(two, one);
        let five = turned(three, two);
        let waves = &self.waves;
        let wave = waves.two.dot(two) + waves.three.dot(three) + waves.five.dot(five);
        self.disc.radius * (1.0 + wave) - length
    }
}

/// The straight outline around two discs of different sizes.
struct Bridge {
    start: Point,
    way: Point,
    start_radius: f64,
    end_radius: f64,
    slope: Point,
    /// 0 between discs that touch, and 1 as soon as it is as narrow as it gets.
    narrowness: f64,
    /// Discs of other bubbles that are in front of it. The narrower it is, the less of it is visible
    /// there.
    covers: Vec<Lobe>,
}

impl Bridge {
    /// Nothing if one disc is inside the other one.
    fn new(first: Disc, second: Disc, narrowness: f64) -> Option<Self> {
        let way = second.center - first.center;
        let difference = first.radius - second.radius;
        let square = way.dot(way) - difference * difference;
        (square > 1.0).then(|| Self {
            start: first.center,
            way,
            start_radius: first.radius,
            end_radius: second.radius,
            slope: Point::new(square.sqrt(), difference),
            narrowness,
            covers: Vec::new(),
        })
    }

    /// Whether it is narrow, and goes across a disc with its waves.
    fn is_near(&self, disc: Disc) -> bool {
        self.narrowness > 0.0 && self.depth(disc.center) > -1.1 * disc.radius
    }

    fn is_covered(&self, point: Point) -> bool {
        self.narrowness > 0.5 && self.covers.iter().any(|cover| cover.depth(point) > 0.0)
    }

    fn depth(&self, point: Point) -> f64 {
        let (way, slope) = (self.way, self.slope);
        let from = point - self.start;
        let square = way.dot(way);
        let along = from.dot(way) / square;
        let side = (from.x * way.y - from.y * way.x).abs() / square;
        let position = slope.x * along - slope.y * side;
        if position < 0.0 {
            self.start_radius - from.length()
        } else if position > slope.x {
            self.end_radius - (from - way).length()
        } else {
            self.start_radius - slope.x * side - slope.y * along
        }
    }
}

#[cfg(test)]
mod tests {
    use super::super::super::soft_values::SoftValues;
    use super::*;
    use crate::motion::Kind;
    use serde::Deserialize;

    fn disc(x: f64, radius: f64) -> Disc {
        Disc {
            center: Point::new(x, 0.0),
            radius,
        }
    }

    fn calm(seed: f64) -> Waves {
        Waves::new(seed, 0.0, 1.0, &State::default())
    }

    #[test]
    fn parts_flow_into_each_other() {
        let mut cloud = Cloud::default();
        let (home, shared) = (disc(0.0, 60.0), disc(110.0, 30.0));
        cloud.add(home, calm(1.0));
        let above = |x: f64, y: f64| Point::new(x, -y);
        assert!((cloud.depth(Point::default()) - 60.0).abs() < 3.0);
        assert!(cloud.depth(above(0.0, 56.0)) > 0.0 && cloud.depth(above(0.0, 64.0)) < 0.0);
        // Between both, there is only the bridge.
        cloud.add(shared, calm(2.0));
        assert!(cloud.depth(above(72.0, 20.0)) < 0.0);
        cloud.connect(home, shared);
        assert!(cloud.depth(above(72.0, 20.0)) > 0.0);
        assert!(cloud.depth(above(72.0, 60.0)) < 0.0);

        // It gets narrower if both go apart.
        let mut apart = Cloud::default();
        let shared = disc(150.0, 30.0);
        apart.add(home, calm(1.0));
        apart.add(shared, calm(2.0));
        apart.connect(home, shared);
        assert!(apart.depth(above(90.0, 8.0)) > 0.0 && apart.depth(above(90.0, 25.0)) < 0.0);
        // There is none around a disc inside of another one.
        assert!(Bridge::new(disc(0.0, 60.0), disc(10.0, 20.0), 0.0).is_none());
    }

    #[test]
    fn narrow_bridges_go_behind_other_bubbles() {
        let connected = |shared: Disc| {
            let mut cloud = Cloud::default();
            let home = disc(0.0, 60.0);
            cloud.add(home, calm(1.0));
            cloud.add(shared, calm(2.0));
            cloud.connect(home, shared);
            cloud
        };
        let mut far = connected(disc(300.0, 30.0));
        let is_inside =
            |cloud: &Cloud| [90.0, 160.0, 230.0].map(|x| cloud.depth(Point::new(x, 0.0)) > 0.0);
        assert_eq!(is_inside(&far), [true; 3]);
        far.cover(disc(160.0, 40.0), || calm(3.0));
        assert_eq!(is_inside(&far), [true, false, true]);
        // Discs that touch belong together, no matter what is in front of them.
        let mut near = connected(disc(90.0, 30.0));
        let depth = near.depth(Point::new(60.0, 0.0));
        near.cover(disc(60.0, 40.0), || calm(3.0));
        assert!(!near.is_stretched() && near.depth(Point::new(60.0, 0.0)) == depth);
    }

    #[test]
    fn a_touched_outline_moves() {
        let depth = |state: State, x: f64, y: f64| {
            let mut cloud = Cloud::default();
            cloud.add(disc(0.0, 60.0), Waves::new(0.0, 0.0, 1.0, &state));
            cloud.depth(Point::new(x, y))
        };
        let calm = State::default();
        let mut unrest = calm;
        unrest.unrest = 1.0;
        assert!((depth(unrest, 60.0, 0.0) - depth(calm, 60.0, 0.0)).abs() > 0.3);
        // Wider, and therefore not as high.
        let mut stretched = calm;
        stretched.stretch.value = Point::new(0.1, 0.0);
        assert!(depth(stretched, 60.0, 0.0) > depth(calm, 60.0, 0.0) + 5.0);
        assert!(depth(stretched, 0.0, -60.0) < depth(calm, 0.0, -60.0) - 5.0);
    }

    #[test]
    fn the_graphics_card_understands_the_shader() {
        if let Err(problem) = gpui_platform_linux::check_shader(SHADER) {
            panic!("{problem}");
        }
    }

    #[test]
    fn the_shader_finds_all_numbers() {
        let mut cloud = Cloud {
            opacity: 0.5,
            light: Point::new(0.5, -0.25),
            seed: 1.0,
            ..Cloud::default()
        };
        let (home, shared) = (disc(100.0, 60.0), disc(210.0, 30.0));
        cloud.add(home, calm(1.0));
        cloud.add(shared, calm(8.0));
        cloud.connect(home, shared);
        cloud.cover(disc(155.0, 20.0), || calm(3.0));
        let light = Light {
            pointer: Point::new(100.0, 500.0),
            pull: 9.0,
            ..Light::default()
        };
        let clouds = [cloud, Cloud::default()];
        let numbers = numbers(&clouds, &light, Size::new(800.0, 500.0), 2.0);
        // Three for the page, five for each bubble, three for each disc, two for the bridge, and three for
        // the disc in front of it.
        assert_eq!(numbers.len(), 3 + 5 + 2 * 3 + 2 + 3 + 5);
        assert_eq!(numbers[0], [800.0, 500.0, 100.0, 500.0]);
        assert_eq!((numbers[2][1], numbers[3][3]), (2.0, 0.5));
        assert_eq!(numbers[5], [0.5, -0.25, 1.0, 0.0]);
        assert_eq!(numbers[6], [-14.0, -114.0, 286.5, 114.0]);
        assert_eq!(numbers[7], [2.0, 1.0, 1.0, 0.0]);
        assert_eq!(numbers[16], [155.0, 0.0, 20.0, 0.0]);
        // It belongs to the first bridge, which is halfway to its narrowest shape.
        assert_eq!(numbers[18][2..], [0.0, 0.5]);
    }

    #[derive(Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Cases {
        light_at_rest: [f64; 2],
        /// The place of the pointer, and the light.
        light: Vec<[f64; 4]>,
    }

    #[test]
    fn the_light_follows_the_pointer_across_a_bubble() {
        let cases = include_str!("../../../../shared/fixtures/motion-cases.json");
        let cases: Cases = serde_json::from_str(cases).unwrap();
        let home = disc(300.0, 80.0);
        let light = |x: f64, y: f64| light_from(Some(home.center + Point::new(x, y)), home);
        let [x, y] = cases.light_at_rest;
        assert_eq!(light_from(None, home), Point::new(x, y));
        for [x, y, right, down] in cases.light {
            let light = light(x * home.radius, y * home.radius);
            assert!(
                light.distance(Point::new(right, down)) < 0.0001,
                "{light:?}"
            );
        }

        // A fast pointer, once through the middle and once a bit below it.
        for height in [0.0, 12.0] {
            let mut lights = SoftValues::default();
            // A new bubble has its light at once.
            lights.place("work", light(-200.0, height));
            assert!(lights.get(&"work").x < -0.9 && !lights.is_moving());
            let mut weakest: f64 = 1.0;
            for picture in 0..240 {
                let last: Point = lights.get(&"work");
                let x = (f64::from(picture) * 80.0 - 200.0).min(200.0);
                lights.place("work", light(x, height));
                lights.step(Some(1.0 / 120.0), |_| Kind::Shine.standard().time);
                let now = lights.get(&"work");
                assert!(now.distance(last) < 0.07, "{picture}: {last:?}, {now:?}");
                weakest = weakest.min(now.length());
            }
            // It fades on its way to the other side, instead of turning around.
            assert!(weakest < 0.35, "{weakest}");
            assert!(lights.get(&"work").x > 0.9 && !lights.is_moving());
        }
    }
}
