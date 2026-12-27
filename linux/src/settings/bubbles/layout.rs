//! Arranges bubbles so that every app is inside exactly the bubbles it belongs to.
//!
//! Each bubble has a home: a disc with its name, the apps that only it has, and the button that adds
//! more. Apps that several bubbles share get a disc of their own, which touches all of these homes. The
//! outline of a bubble goes around its home and all discs that it shares.
//!
//! Both apps arrange them in the same way, which `shared/fixtures/bubble-cases.json` makes sure of.
use super::geometry::{Point, Size};
use super::rows::DiscRows;
use super::slots::{exchanged, filled, starts};
use super::solver::{Area, DiscSolver};
use std::collections::BTreeMap;

/// Two discs may overlap this much without anybody seeing it.
const TOLERANCE: f64 = 2.5;

#[derive(Clone, Default)]
pub struct Bubble {
    /// The size of its name, with everything that stands next to it.
    pub title: Size,
    /// The size of the note below the name, which disappears when there is little space.
    pub note: Size,
    /// Bubbles with the same number share this app.
    pub apps: Vec<usize>,
    pub has_add_button: bool,
}

impl Bubble {
    /// The name with its note, if there is space for one, and a bit of space above the apps.
    fn full_title(&self, scale: &Scale) -> Size {
        if scale.shows_notes() && self.note.height > 0.0 {
            Size::new(
                self.title.width.max(self.note.width),
                self.title.height + self.note.height,
            )
        } else {
            self.title
        }
    }
}

#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Disc {
    pub center: Point,
    pub radius: f64,
}

/// Apps that are in the same bubbles.
#[derive(Clone)]
pub struct Group {
    pub bubbles: Vec<usize>,
    pub apps: Vec<usize>,
    pub disc: Disc,
}

/// How large icons are, and how much space is around them.
pub struct Scale {
    pub icon: f64,
    /// Between the apps and the outline of a disc.
    padding: f64,
    /// Between bubbles that share nothing.
    pub gap: f64,
    pub shows_names: bool,
}

impl Scale {
    const fn new(icon: f64, padding: f64, gap: f64, shows_names: bool) -> Self {
        Self {
            icon,
            padding,
            gap,
            shows_names,
        }
    }

    /// Between a disc and the edge, because the outline is soft and moves.
    pub fn margin(&self) -> f64 {
        self.gap * 0.78
    }

    /// How deep shared apps reach into the homes that they touch, without covering an app there.
    pub fn sink(&self) -> f64 {
        self.padding.min(12.0)
    }

    pub fn shows_notes(&self) -> bool {
        self.icon >= 30.0
    }

    pub fn cell(&self) -> Size {
        if self.shows_names {
            Size::new((self.icon * 1.5).max(58.0), self.icon + 21.0)
        } else {
            Size::new(self.icon * 1.24, self.icon * 1.24)
        }
    }
}

/// From generous to tight. The first one that fits is used.
static SCALES: [Scale; 13] = [
    Scale::new(48.0, 26.0, 18.0, true),
    Scale::new(48.0, 20.0, 18.0, true),
    Scale::new(45.0, 17.0, 18.0, true),
    Scale::new(42.0, 15.0, 18.0, true),
    Scale::new(39.0, 13.0, 17.0, true),
    Scale::new(36.0, 11.0, 16.0, true),
    Scale::new(33.0, 10.0, 16.0, true),
    Scale::new(34.0, 10.0, 16.0, false),
    Scale::new(30.0, 9.0, 15.0, false),
    Scale::new(26.0, 8.0, 14.0, false),
    Scale::new(22.0, 7.0, 12.0, false),
    Scale::new(18.0, 6.0, 10.0, false),
    Scale::new(16.0, 4.0, 8.0, false),
];

#[derive(Clone, Default)]
pub struct Layout {
    /// The position in the list of scales. The first one has the largest icons.
    scale: usize,
    pub homes: Vec<Disc>,
    pub groups: Vec<Group>,
    /// The middle of each name, add button and app.
    pub titles: Vec<Point>,
    pub add_buttons: Vec<Option<Point>>,
    pub apps: BTreeMap<usize, Point>,
    /// How much discs overlap that should not.
    strain: f64,
    /// The longest way from a home to apps that it shares.
    distance_to_shared: f64,
}

impl Layout {
    /// The homes stay close to their `places` if everything still fits there. The obstacles in the area
    /// are not free.
    pub fn new(bubbles: &[Bubble], area: &Area, places: &[Option<Point>]) -> Self {
        let groups = groups(bubbles);
        let sharing: Vec<&[usize]> = groups.iter().map(|group| &group.bubbles[..]).collect();
        let starts = starts(bubbles.len(), &sharing, area.size);
        let mut best: Option<Self> = None;
        for start in &starts {
            let smallest = best.as_ref().map(|best| best.scale);
            let layout = Self::largest(bubbles, &groups, start, true, area, smallest);
            if best.as_ref().is_none_or(|best| layout.is_better(best)) {
                best = Some(layout);
            }
        }
        let best = best.unwrap_or_default();
        if places.len() != bubbles.len() || places.iter().all(Option::is_none) {
            return best;
        }
        let start = filled(places, &starts[0]);
        let exchanged = exchanged(&start, &sharing, area.size);
        // They only push each other away. If that is not enough, they pass each other, and in the end
        // some change places.
        for (start, growing) in [(&start, false), (&start, true), (&exchanged, true)] {
            let current = Self::largest(bubbles, &groups, start, growing, area, None);
            if current.is_nearly_as_good(&best) {
                return current;
            }
        }
        best
    }

    pub fn scale(&self) -> &'static Scale {
        &SCALES[self.scale]
    }

    /// Only a clearly better arrangement is worth it that bubbles leave their places.
    fn is_nearly_as_good(&self, best: &Self) -> bool {
        self.strain < TOLERANCE
            && self.scale().icon >= best.scale().icon * 0.72
            && self.scale().shows_names >= best.scale().shows_names
            && self.distance_to_shared <= (best.distance_to_shared * 1.5).max(24.0)
    }

    fn is_better(&self, other: &Self) -> bool {
        if self.strain >= TOLERANCE || other.strain >= TOLERANCE {
            return self.strain < other.strain;
        }
        // Between equally large icons, the one counts whose shared apps are closer.
        if self.scale == other.scale {
            self.distance_to_shared < other.distance_to_shared - 12.0
        } else {
            self.scale < other.scale
        }
    }

    /// Nobody needs an arrangement with smaller icons than `smallest`.
    fn largest(
        bubbles: &[Bubble],
        groups: &[Group],
        starts: &[Point],
        growing: bool,
        area: &Area,
        smallest: Option<usize>,
    ) -> Self {
        let mut layout = Self::default();
        for scale in 0..SCALES.len() {
            layout = Self::with_scale(bubbles, groups, starts, growing, scale, area);
            if layout.strain < TOLERANCE || smallest == Some(scale) {
                break;
            }
        }
        layout
    }

    fn with_scale(
        bubbles: &[Bubble],
        groups: &[Group],
        starts: &[Point],
        growing: bool,
        number: usize,
        area: &Area,
    ) -> Self {
        let scale = &SCALES[number];
        let mut layout = Self {
            scale: number,
            groups: groups.to_vec(),
            ..Self::default()
        };
        let is_shared = |app: &usize| groups.iter().any(|group| group.apps.contains(app));
        let own_apps = |bubble: &Bubble| {
            let apps = bubble.apps.iter().copied();
            apps.filter(|app| !is_shared(app)).collect::<Vec<_>>()
        };
        let own: Vec<Vec<usize>> = bubbles.iter().map(own_apps).collect();
        let homes = bubbles.iter().zip(&own).map(|(bubble, own)| {
            let cells = own.len() + usize::from(bubble.has_add_button);
            DiscRows::new(cells, scale.cell(), bubble.full_title(scale), scale.padding)
        });
        let homes: Vec<DiscRows> = homes.collect();
        let shared = groups.iter().map(|group| {
            let padding = scale.padding * 0.7;
            DiscRows::new(group.apps.len(), scale.cell(), Size::default(), padding)
        });
        let shared: Vec<DiscRows> = shared.collect();

        let mut solver = DiscSolver::new(area, scale);
        let radii = homes.iter().chain(&shared).map(|rows| rows.radius);
        if number + 1 < SCALES.len() && !solver.can_hold(radii) {
            layout.strain = f64::INFINITY;
            return layout;
        }
        for (index, rows) in homes.iter().enumerate() {
            solver.add_home(rows.radius, starts[index], index);
        }
        for (index, rows) in shared.iter().enumerate() {
            solver.add_group(rows.radius, &groups[index].bubbles, index);
        }
        solver.solve(growing);
        layout.strain = solver.strain;
        layout.distance_to_shared = solver.distance_to_shared;

        let centers = solver.centers();
        let (of_homes, of_groups) = centers.split_at(homes.len());
        for (index, (rows, &center)) in homes.iter().zip(of_homes).enumerate() {
            let radius = rows.radius;
            layout.homes.push(Disc { center, radius });
            layout.titles.push(center.moved(0.0, rows.title_y));
            layout.place(&own[index], &rows.places, center);
            let last = rows.places.last();
            let add = last.filter(|_| bubbles[index].has_add_button);
            layout
                .add_buttons
                .push(add.map(|place| center.moved(place.x, place.y)));
        }
        for (index, (rows, &center)) in shared.iter().zip(of_groups).enumerate() {
            let radius = rows.radius;
            layout.groups[index].disc = Disc { center, radius };
            layout.place(&groups[index].apps, &rows.places, center);
        }
        layout
    }

    fn place(&mut self, apps: &[usize], places: &[Point], center: Point) {
        for (app, place) in apps.iter().zip(places) {
            self.apps.insert(*app, center.moved(place.x, place.y));
        }
    }
}

fn groups(bubbles: &[Bubble]) -> Vec<Group> {
    let mut bubbles_of_app: BTreeMap<usize, Vec<usize>> = BTreeMap::new();
    for (index, bubble) in bubbles.iter().enumerate() {
        for app in &bubble.apps {
            bubbles_of_app.entry(*app).or_default().push(index);
        }
    }
    let mut groups: Vec<Group> = Vec::new();
    for (app, bubbles) in bubbles_of_app {
        if bubbles.len() < 2 {
            continue;
        }
        match groups.iter_mut().find(|group| group.bubbles == bubbles) {
            Some(group) => group.apps.push(app),
            None => groups.push(Group {
                bubbles,
                apps: vec![app],
                disc: Disc::default(),
            }),
        }
    }
    groups
}

#[cfg(test)]
mod tests {
    use super::super::geometry::Rect;
    use super::*;
    use serde_json::Value;

    #[test]
    fn both_apps_arrange_bubbles_in_the_same_way() {
        let text = include_str!(concat!(
            env!("CARGO_MANIFEST_DIR"),
            "/../shared/fixtures/bubble-cases.json"
        ));
        let fixture: Value = serde_json::from_str(text).unwrap();
        let numbers = |value: &Value| -> Vec<f64> {
            let numbers = value.as_array().into_iter().flatten();
            numbers.map(|number| number.as_f64().unwrap()).collect()
        };
        let size = |value: &Value| match numbers(value)[..] {
            [width, height] => Size::new(width, height),
            _ => Size::default(),
        };
        let cases = fixture["layoutCases"].as_array().unwrap();
        for case in cases {
            let name = case["name"].as_str().unwrap();
            let bubble = |bubble: &Value| Bubble {
                title: size(&bubble["title"]),
                note: size(&bubble["note"]),
                apps: numbers(&bubble["apps"])
                    .iter()
                    .map(|app| *app as usize)
                    .collect(),
                has_add_button: bubble["hasAddButton"].as_bool().unwrap_or(true),
            };
            let bubbles = case["bubbles"].as_array().unwrap().iter().map(bubble);
            let bubbles: Vec<Bubble> = bubbles.collect();
            let obstacles = case["obstacles"].as_array().unwrap().iter();
            let area = Area {
                size: size(&case["size"]),
                obstacles: obstacles
                    .map(|frame| match numbers(frame)[..] {
                        [x, y, width, height] => Rect::new(x, y, width, height),
                        _ => panic!("{name}: an obstacle has four numbers"),
                    })
                    .collect(),
            };
            let places = case["places"].as_array().into_iter().flatten();
            let places = places.map(|place| match numbers(place)[..] {
                [x, y] => Some(Point::new(x, y)),
                _ => None,
            });
            let layout = Layout::new(&bubbles, &area, &places.collect::<Vec<_>>());

            let expected = &case["expected"];
            assert_eq!(
                expected["icon"].as_f64().unwrap(),
                layout.scale().icon,
                "{name}"
            );
            assert_eq!(expected["showsNames"], layout.scale().shows_names, "{name}");
            let shared = layout.groups.iter().map(|group| group.disc).collect();
            for (what, discs) in [("homes", layout.homes), ("shared", shared)] {
                let expected = expected[what].as_array().unwrap();
                assert_eq!(expected.len(), discs.len(), "{name}: {what}");
                for (disc, expected) in discs.iter().zip(expected) {
                    let expected = numbers(expected);
                    let actual = [disc.center.x, disc.center.y, disc.radius];
                    let is_near = actual
                        .iter()
                        .zip(&expected)
                        .all(|(actual, expected)| (actual - expected).abs() <= 0.2);
                    assert!(is_near, "{name}: {what} {actual:?} instead of {expected:?}");
                }
            }
        }
        assert!(cases.iter().any(|case| case["places"].is_array()));
    }
}
