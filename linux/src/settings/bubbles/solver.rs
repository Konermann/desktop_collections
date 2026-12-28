//! Moves discs until none is where it should not be.
use super::geometry::{Point, Rect, Size};
use super::layout::{Disc, Scale};
use std::f64::consts::PI;

const STEPS: usize = 600;
/// How many places are tried for a disc.
const COLUMNS: usize = 32;
const ROWS: usize = 18;

#[derive(Clone, Default, PartialEq)]
pub struct Area {
    pub size: Size,
    /// Parts of it that are not free.
    pub obstacles: Vec<Rect>,
}

impl Area {
    /// The place for a disc that is closest to a point.
    pub fn nearest(&self, point: Point, radius: f64) -> Point {
        let mut center = self.inside(point, radius);
        for obstacle in &self.obstacles {
            let nearest = obstacle.nearest(center);
            let distance = center.distance(nearest);
            if distance >= radius {
                continue;
            }
            // Obstacles are at the lower edge. A disc fits above them or beside them.
            let above = (obstacle.y - center.y).clamp(0.0, radius);
            let beside = (radius * radius - above * above).sqrt();
            let way = (radius - distance) / distance.max(1e-6);
            let places = [
                center + (center - nearest) * way,
                Point::new(center.x, obstacle.y - radius),
                Point::new(obstacle.x - beside, center.y),
                Point::new(obstacle.x + obstacle.width + beside, center.y),
            ];
            let is_free = |place: &Point| {
                obstacle.nearest(*place).distance(*place) > radius - 0.01
                    && self.inside(*place, radius).distance(*place) < 0.01
            };
            let places = places.into_iter().filter(is_free);
            let closest = places.min_by(|first, second| {
                let way = |place: &Point| point.distance(*place);
                way(first).total_cmp(&way(second))
            });
            center = closest.unwrap_or(center);
        }
        center
    }

    fn inside(&self, point: Point, radius: f64) -> Point {
        let inside =
            |place: f64, length: f64| place.max(radius).min((length - radius).max(length / 2.0));
        Point::new(
            inside(point.x, self.size.width),
            inside(point.y, self.size.height),
        )
    }
}

/// Which homes stay exactly where they are.
#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Held {
    Nothing,
    One(usize),
    All,
}

struct Node {
    center: Point,
    radius: f64,
    bubbles: Vec<usize>,
    /// Where a home would like to be. Nothing for shared apps.
    start: Option<Point>,
    /// Nobody has chosen its place, so it makes way for the others.
    is_new: bool,
}

pub struct DiscSolver<'a> {
    area: &'a Area,
    scale: &'a Scale,
    /// Whether somebody has chosen the places. Then, homes only move to make room, and shared apps come to
    /// them. Otherwise, bubbles that share apps attract each other, and there is the same space on all
    /// sides.
    is_free: bool,
    held: Held,
    /// Whether a connection may cover other bubbles if there is no way past them.
    may_cross: bool,
    nodes: Vec<Node>,
    /// For every pair of discs, whether one is the home of a bubble that the other one is a part of.
    belong_together: Vec<bool>,
    /// How large the discs are at the moment, as a part of their real size.
    growth: f64,
    /// How much discs overlap that should not, or are outside of the area.
    pub strain: f64,
    /// The longest way from a home to apps that it shares.
    pub distance_to_shared: f64,
    /// How deep a connection covers a disc of another bubble.
    pub crossing: f64,
}

/// A home, a disc that it shares, and the discs of other bubbles. The way between the first two goes past
/// all others.
type Neighbors = (usize, usize, Vec<usize>);

impl<'a> DiscSolver<'a> {
    pub fn new(
        area: &'a Area,
        scale: &'a Scale,
        is_free: bool,
        held: Held,
        may_cross: bool,
    ) -> Self {
        Self {
            area,
            scale,
            is_free,
            held,
            may_cross,
            nodes: Vec::new(),
            belong_together: Vec::new(),
            growth: 1.0,
            strain: 0.0,
            distance_to_shared: 0.0,
            crossing: 0.0,
        }
    }

    /// Whether there is any hope for discs of these sizes. Discs never fill an area completely.
    pub fn can_hold(&self, radii: impl Iterator<Item = f64>) -> bool {
        let disc = |radius: f64| {
            let radius = radius + self.scale.gap / 2.0;
            PI * radius * radius
        };
        let border = self.scale.gap - 2.0 * self.scale.margin();
        let Size { width, height } = self.area.size;
        radii.map(disc).sum::<f64>() < 0.85 * (width + border).max(0.0) * (height + border).max(0.0)
    }

    pub fn centers(&self) -> Vec<Point> {
        self.nodes.iter().map(|node| node.center).collect()
    }

    /// Homes without a place come where most space is.
    pub fn add_homes(&mut self, radii: impl Iterator<Item = f64>, places: &[Option<Point>]) {
        let nowhere = Point::new(f64::INFINITY, f64::INFINITY);
        for (index, (radius, place)) in radii.zip(places).enumerate() {
            let center = place.unwrap_or(nowhere);
            self.nodes.push(Node {
                center,
                radius,
                bubbles: vec![index],
                start: Some(center),
                is_new: place.is_none(),
            });
        }
        for index in 0..self.nodes.len() {
            if self.nodes[index].is_new {
                let place = self.gap(self.nodes[index].radius, &[]);
                self.nodes[index].center = place;
                self.nodes[index].start = Some(place);
            }
        }
    }

    pub fn add_group(&mut self, radius: f64, bubbles: &[usize], order: usize) {
        let center = if self.is_free {
            self.gap(radius, bubbles)
        } else {
            let count = bubbles.len() as f64;
            let homes = bubbles.iter().map(|&bubble| self.nodes[bubble].center);
            let (x, y) = homes.fold((0.0, 0.0), |(x, y), home| (x + home.x, y + home.y));
            // Not exactly in the middle, so that it can leave another disc to one side.
            Point::new(
                x / count + if order.is_multiple_of(3) { 2.0 } else { -2.0 },
                y / count + if order.is_multiple_of(2) { 3.0 } else { -3.0 },
            )
        };
        self.nodes.push(Node {
            center,
            radius,
            bubbles: bubbles.to_vec(),
            start: None,
            is_new: false,
        });
    }

    /// Where a disc fits best between homes that should stay where they are. It has to touch the homes of
    /// these `bubbles`. Without any, it stays away from all of them.
    fn gap(&self, radius: f64, bubbles: &[usize]) -> Point {
        let (sink, gap) = (self.scale.sink(), self.scale.gap);
        let Size { width, height } = self.area.size;
        let homes = bubbles.iter().map(|&bubble| {
            let others = self.others(bubble).map(|other| self.disc(other));
            (self.disc(bubble), others.collect())
        });
        let homes: Vec<(Disc, Vec<Disc>)> = homes.collect();
        let mut best = (Point::default(), f64::INFINITY);
        for index in 0..COLUMNS * ROWS {
            let point = Point::new(
                width * ((index % COLUMNS) as f64 + 0.5) / COLUMNS as f64,
                height * ((index / COLUMNS) as f64 + 0.5) / ROWS as f64,
            );
            let place = self.area.nearest(point, radius + self.scale.margin());
            let mut space = f64::INFINITY;
            let costs = self.nodes.iter().enumerate().map(|(number, node)| {
                let free = node.center.distance(place) - node.radius - radius;
                space = space.min(free);
                // It has to touch its own homes, and may not cover the others.
                if bubbles.contains(&number) {
                    (free + sink).max(-2.0 * (free + sink))
                } else {
                    4.0 * (gap - free).max(0.0)
                }
            });
            let mut cost: f64 = costs.sum();
            if bubbles.is_empty() && cost == 0.0 {
                cost = -space;
            }
            for (home, others) in &homes {
                let shared = Disc {
                    center: place,
                    radius,
                };
                let connection = Connection::new(*home, shared).filter(|_| cost < best.1);
                if let Some(connection) = connection {
                    let depths = others.iter().map(|other| connection.crossing(other).depth);
                    cost = depths.fold(cost, |cost, depth| cost + 2.0 * (depth + gap).max(0.0));
                }
            }
            if cost < best.1 {
                best = (place, cost);
            }
        }
        best.0
    }

    /// If they are `growing`, the discs start small, so that they can still pass each other.
    pub fn solve(&mut self, growing: bool) {
        let pairs = self
            .nodes
            .iter()
            .flat_map(|first| self.nodes.iter().map(move |second| (first, second)));
        self.belong_together = pairs
            .map(|(first, second)| {
                let share = |bubble: &usize| second.bubbles.contains(bubble);
                first.start.is_some() != second.start.is_some() && first.bubbles.iter().any(share)
            })
            .collect();
        let connections = self.connections();
        if growing {
            // Slightly up and down, so that discs that do not fit next to each other leave the row.
            for (index, node) in self.nodes.iter_mut().enumerate() {
                if node.start.is_some() {
                    node.center.y += if index.is_multiple_of(2) { 2.0 } else { -2.0 };
                }
            }
        }
        // Between chosen places, shared apps do not push others aside on their way.
        let attraction = if self.is_free { 0.02 } else { 0.25 };
        for step in 0..STEPS {
            let progress = step as f64 / STEPS as f64;
            self.growth = if growing {
                (0.5 + progress * 1.2).min(1.0)
            } else {
                1.0
            };
            self.pull_to_start(0.05 * (1.0 - progress * 1.6).max(0.0));
            // In the end, only the distances count that keep apps out of the wrong bubble.
            let fading = ((1.0 - progress) * 5.0 - 0.4).clamp(0.0, 1.0);
            for first in 0..self.nodes.len() {
                for second in first + 1..self.nodes.len() {
                    self.correct(first, second, attraction * fading);
                }
            }
            let strength = if self.may_cross { fading } else { 1.0 };
            for (home, shared, others) in &connections {
                for &other in others {
                    self.keep_clear(*home, *shared, other, strength);
                }
            }
            if !self.is_free && progress < 0.9 {
                self.center(0.08);
            }
            self.keep_inside();
        }
        self.measure(&connections);
    }

    /// A disc as large as it is at the moment.
    fn disc(&self, index: usize) -> Disc {
        let Node { center, radius, .. } = self.nodes[index];
        Disc {
            center,
            radius: radius * self.growth,
        }
    }

    /// The discs that a bubble is not a part of.
    fn others(&self, bubble: usize) -> impl Iterator<Item = usize> {
        let nodes = self.nodes.iter().enumerate();
        let others = nodes.filter(move |(_, node)| !node.bubbles.contains(&bubble));
        others.map(|(index, _)| index)
    }

    /// If nobody has chosen the places, bubbles are always next to the apps that they share.
    fn connections(&self) -> Vec<Neighbors> {
        let shared = self.nodes.iter().enumerate();
        let shared = shared.filter(|(_, node)| self.is_free && node.start.is_none());
        let connections = shared.flat_map(|(index, node)| {
            let homes = node.bubbles.iter();
            homes.map(move |&home| (home, index, self.others(home).collect()))
        });
        connections.collect()
    }

    fn is_held(&self, index: usize) -> bool {
        match self.held {
            Held::Nothing => false,
            Held::One(home) => index == home,
            Held::All => self.nodes[index].start.is_some() && !self.nodes[index].is_new,
        }
    }

    fn pull_to_start(&mut self, strength: f64) {
        for index in 0..self.nodes.len() {
            let is_held = self.is_held(index);
            let node = &mut self.nodes[index];
            if let Some(start) = node.start.filter(|_| !is_held) {
                node.center.x += (start.x - node.center.x) * strength;
                node.center.y += (start.y - node.center.y) * strength;
            }
        }
    }

    /// How much two discs have to move apart. Less than 0 if they should come closer.
    fn shortage(&self, first: usize, second: usize) -> f64 {
        let (one, two) = (&self.nodes[first], &self.nodes[second]);
        let radii = (one.radius + two.radius) * self.growth;
        let distance = one.center.distance(two.center);
        if self.belong_together[first * self.nodes.len() + second] {
            radii - self.scale.sink() - distance
        } else {
            (radii + self.scale.gap - distance).max(0.0)
        }
    }

    fn correct(&mut self, first: usize, second: usize, pull: f64) {
        let shortage = self.shortage(first, second);
        if shortage == 0.0 {
            return;
        }
        let (one, two) = (&self.nodes[first], &self.nodes[second]);
        let (x, y) = (two.center.x - one.center.x, two.center.y - one.center.y);
        let length = (x * x + y * y).sqrt().max(1e-6);
        let way = shortage * if shortage > 0.0 { 0.5 } else { pull };
        let (x, y) = (x / length * way, y / length * way);
        // The smaller one moves more. Homes come before shared apps, so the first one is the home that
        // attracts the other.
        let share = if self.is_held(first) || self.is_free && shortage < 0.0 {
            0.0
        } else if self.is_held(second) {
            1.0
        } else {
            two.radius / (one.radius + two.radius)
        };
        let rest = if self.is_held(second) {
            0.0
        } else {
            1.0 - share
        };
        let mut shift = |index: usize, share: f64| {
            let center = &mut self.nodes[index].center;
            *center = center.moved(x * share, y * share);
        };
        shift(first, -share);
        shift(second, rest);
    }

    /// Moves another disc and the connection between a home and a shared disc apart. Each one stays on its
    /// side.
    fn keep_clear(&mut self, home: usize, shared: usize, other: usize, strength: f64) {
        let Some(connection) = Connection::new(self.disc(home), self.disc(shared)) else {
            return;
        };
        let Crossing { depth, part, way } = connection.crossing(&self.disc(other));
        let depth = depth + self.scale.gap;
        if depth <= 0.0 {
            return;
        }
        // The smaller ones move more, and an end of the connection only as far as the other disc is close
        // to it.
        let (to_home, to_shared) = (1.0 - part, part);
        let share = |index: usize, part: f64| {
            if self.is_held(index) {
                0.0
            } else {
                part / self.nodes[index].radius
            }
        };
        let of_home = share(home, to_home);
        let of_shared = share(shared, to_shared);
        let of_other = share(other, 1.0);
        let sum = of_home * to_home.max(0.25) + of_shared * to_shared.max(0.25) + of_other;
        if sum <= 0.0 {
            return;
        }
        let way = way * (depth * 0.5 * strength / sum);
        self.nodes[home].center -= way * of_home;
        self.nodes[shared].center -= way * of_shared;
        self.nodes[other].center += way * of_other;
    }

    fn keep_inside(&mut self) {
        for index in 0..self.nodes.len() {
            if !self.is_held(index) {
                let Node { center, radius, .. } = self.nodes[index];
                let radius = radius * self.growth + self.scale.margin();
                self.nodes[index].center = self.area.nearest(center, radius);
            }
        }
    }

    /// Goes a part of the way to the same space on all sides.
    fn center(&mut self, part: f64) {
        let growth = self.growth;
        let mut ends = [
            f64::INFINITY,
            f64::NEG_INFINITY,
            f64::INFINITY,
            f64::NEG_INFINITY,
        ];
        for Node { center, radius, .. } in &self.nodes {
            let radius = radius * growth;
            ends[0] = ends[0].min(center.x - radius);
            ends[1] = ends[1].max(center.x + radius);
            ends[2] = ends[2].min(center.y - radius);
            ends[3] = ends[3].max(center.y + radius);
        }
        let Size { width, height } = self.area.size;
        for node in &mut self.nodes {
            node.center.x += (width - ends[0] - ends[1]) / 2.0 * part;
            node.center.y += (height - ends[2] - ends[3]) / 2.0 * part;
        }
    }

    fn measure(&mut self, connections: &[Neighbors]) {
        let Size { width, height } = self.area.size;
        for (first, Node { center, radius, .. }) in self.nodes.iter().enumerate() {
            let radius = radius + self.scale.margin();
            let outside = [
                radius - center.x,
                radius - center.y,
                center.x + radius - width,
                center.y + radius - height,
            ];
            let obstacles = self.area.obstacles.iter();
            let covered =
                obstacles.map(|obstacle| radius - center.distance(obstacle.nearest(*center)));
            let strain = outside
                .into_iter()
                .chain(covered)
                .fold(self.strain, f64::max);
            self.strain = strain;
            for second in first + 1..self.nodes.len() {
                let shortage = self.shortage(first, second);
                self.strain = self.strain.max(shortage);
                self.distance_to_shared = self.distance_to_shared.max(-shortage);
            }
        }
        for (home, shared, others) in connections {
            if let Some(connection) = Connection::new(self.disc(*home), self.disc(*shared)) {
                let others = others.iter().map(|&other| self.disc(other));
                let depths = others.map(|other| connection.crossing(&other).depth);
                self.crossing = depths.fold(self.crossing, f64::max);
            }
        }
    }
}

/// The narrow part of a bubble between its home and apps that it shares, if both are too far apart to
/// touch.
struct Connection {
    start: Point,
    way: Point,
    length: f64,
    /// Half of its width. It is as narrow as `Cloud` draws it between discs that are far apart.
    thickness: f64,
}

struct Crossing {
    /// How deep the connection covers another disc. Less than 0 if there is space between them.
    depth: f64,
    /// Where that is, as a part of its way.
    part: f64,
    /// The direction from there to the other disc, with a length of 1.
    way: Point,
}

impl Connection {
    fn new(home: Disc, shared: Disc) -> Option<Self> {
        let way = shared.center - home.center;
        let length = way.length();
        (length > home.radius + shared.radius).then(|| Self {
            start: home.center,
            way,
            length,
            thickness: home.radius.min(shared.radius) / 2.0,
        })
    }

    fn crossing(&self, other: &Disc) -> Crossing {
        let to_other = other.center - self.start;
        let part = (to_other.dot(self.way) / (self.length * self.length)).clamp(0.0, 1.0);
        let way = to_other - self.way * part;
        let distance = way.length();
        Crossing {
            depth: other.radius + self.thickness - distance,
            part,
            // A disc exactly in the middle of the way goes to one side.
            way: if distance > 1e-6 {
                way * (1.0 / distance)
            } else {
                Point::new(-self.way.y, self.way.x) * (1.0 / self.length)
            },
        }
    }
}
