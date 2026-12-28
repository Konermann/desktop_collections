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
use super::solver::{Area, DiscSolver, Held};
use std::collections::BTreeMap;

/// Two discs may overlap this much without anybody seeing it.
const TOLERANCE: f64 = 2.5;
/// From here on, it looks as if there was not enough room.
const CROWDING: f64 = 10.0;
/// A bubble may end up this far away from where somebody has let go of it. Otherwise, smaller icons are
/// better.
const LONGEST_WAY: f64 = 40.0;
/// Bubbles may move this far for larger icons, and as far as they grow by that.
const SHORT_WAY: f64 = 16.0;
/// Apps may be slightly larger than before if the window gets a bit smaller, but never as large as in
/// the next scale.
const SIZE_TOLERANCE: f64 = 1.06;

#[derive(Clone, Default, PartialEq)]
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

    /// How deep shared apps reach into the homes that they touch. The rest keeps the outline away from
    /// what is there.
    pub fn sink(&self) -> f64 {
        (self.padding.min(12.0) - 4.0).max(0.0)
    }

    /// How much space an app takes, with everything around it. The most honest number for how large a
    /// scale is.
    pub fn app_size(&self) -> f64 {
        self.cell().height + self.padding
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

/// How an arrangement comes about.
#[derive(Clone, Copy)]
struct Way {
    /// The discs start small, so that they can still pass each other.
    is_growing: bool,
    /// Whether somebody has chosen the places.
    is_free: bool,
    held: Held,
}

impl Way {
    /// Nobody has chosen any places.
    fn automatic(is_growing: bool) -> Self {
        Self {
            is_growing,
            is_free: false,
            held: Held::Nothing,
        }
    }

    fn chosen(is_growing: bool, held: Held) -> Self {
        Self {
            is_growing,
            is_free: true,
            held,
        }
    }
}

#[derive(Clone, Default)]
pub struct Layout {
    bubbles: Vec<Bubble>,
    area: Area,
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
    /// are not free. If somebody has chosen the places, `app_size` is how large apps were then. They only
    /// get smaller if it is too tight, and a home without a place comes into a gap between the others.
    pub fn new(
        bubbles: &[Bubble],
        area: &Area,
        places: &[Option<Point>],
        app_size: Option<f64>,
    ) -> Self {
        let groups = groups(bubbles);
        let sharing: Vec<&[usize]> = groups.iter().map(|group| &group.bubbles[..]).collect();
        let starts = starts(bubbles.len(), &sharing, area.size);
        let largest = |starts: &[Option<Point>], way, smallest, app_size| {
            Self::largest(bubbles, &groups, starts, way, area, smallest, app_size)
        };
        let is_known = places.len() == bubbles.len();
        if let Some(app_size) = app_size.filter(|_| is_known) {
            let arranged = |is_growing| {
                let way = Way::chosen(is_growing, Held::Nothing);
                largest(places, way, None, app_size)
            };
            // They push each other away. If icons get much smaller by that, they pass each other.
            let mut layout = arranged(false);
            if layout.strain >= TOLERANCE || layout.scale().app_size() < app_size * 0.72 {
                let mixed = arranged(true);
                if mixed.is_better(&layout) {
                    layout = mixed;
                }
            }
            if layout.strain < TOLERANCE {
                return layout;
            }
        }
        let mut best: Option<Self> = None;
        for start in &starts {
            let smallest = best.as_ref().map(|best| best.scale);
            let layout = largest(&known(start), Way::automatic(true), smallest, f64::INFINITY);
            if best.as_ref().is_none_or(|best| layout.is_better(best)) {
                best = Some(layout);
            }
        }
        let best = best.unwrap_or_default();
        if !is_known || places.iter().all(Option::is_none) {
            return best;
        }
        let start = filled(places, &starts[0]);
        let exchanged = exchanged(&start, &sharing, area.size);
        // They only push each other away. If that is not enough, they pass each other, and in the end
        // some change places.
        for (start, is_growing) in [(&start, false), (&start, true), (&exchanged, true)] {
            let way = Way::automatic(is_growing);
            let current = largest(&known(start), way, None, f64::INFINITY);
            if current.is_nearly_as_good(&best) {
                return current;
            }
        }
        best
    }

    pub fn scale(&self) -> &'static Scale {
        &SCALES[self.scale]
    }

    /// Whether nothing has changed that could need another arrangement.
    pub fn is_made_for(&self, bubbles: &[Bubble], area: &Area) -> bool {
        self.bubbles == bubbles && self.area == *area
    }

    /// The same apps with one bubble somewhere else, where it stays. The others start at their `places`,
    /// and make room.
    pub fn moving(&self, index: usize, place: Point, places: &[Point]) -> Self {
        let mut starts = places.to_vec();
        let radius = self.homes[index].radius + self.scale().margin();
        let place = self.area.nearest(place, radius);
        starts[index] = place;
        let arranged = |starts: &[Point], held| {
            let way = Way::chosen(false, held);
            Self::with_scale(
                &self.bubbles,
                &self.groups,
                &known(starts),
                way,
                self.scale,
                &self.area,
            )
        };
        let free = arranged(&starts, Held::All);
        if free.strain < TOLERANCE {
            return free;
        }
        let pushed = arranged(&starts, Held::One(index));
        if pushed.strain <= CROWDING {
            return pushed;
        }
        // If the one in the way has no room behind it, it goes to where the other one has come from.
        let depth = |other: usize| self.homes[other].radius - places[other].distance(place);
        let others = (0..self.homes.len()).filter(|other| *other != index);
        let deepest = others.reduce(|deepest, other| {
            if depth(other) > depth(deepest) {
                other
            } else {
                deepest
            }
        });
        let Some(closest) = deepest else {
            return pushed;
        };
        starts[closest] = places[index];
        let exchanged = arranged(&starts, Held::One(index));
        if exchanged.strain < pushed.strain / 2.0 {
            exchanged
        } else {
            pushed
        }
    }

    /// The final arrangement after somebody has let go of a bubble, which should stay where it is.
    pub fn settled(&self, index: usize) -> Self {
        let places: Vec<_> = self.homes.iter().map(|home| Some(home.center)).collect();
        let arranged = |scale, way| {
            Self::with_scale(&self.bubbles, &self.groups, &places, way, scale, &self.area)
        };
        let held = Held::One(index);
        // Whether bubbles only move because they need more room now.
        let is_close = |layout: &Self| {
            let mut homes = layout.homes.iter().zip(&self.homes);
            homes.all(|(new, old)| {
                let way = new.center.distance(old.center);
                way < SHORT_WAY + 2.0 * (new.radius - old.radius)
            })
        };
        let shows_names = self.scale().shows_names;
        // Icons grow again as soon as there is enough room. Their names are worth any way.
        for (larger, scale) in SCALES.iter().enumerate().take(self.scale) {
            let layout = arranged(larger, Way::chosen(false, held));
            let is_worth_it = scale.shows_names != shows_names || is_close(&layout);
            if layout.strain < TOLERANCE && is_worth_it {
                return layout.confirmed();
            }
        }
        if self.strain < TOLERANCE {
            return self.clone().confirmed();
        }
        // If it is too tight, the bubble gives way a bit, or all icons get smaller. Names should stay.
        let scales = self.scale..SCALES.len();
        let scales = scales.filter(|&scale| SCALES[scale].shows_names == shows_names);
        for smaller in scales.clone() {
            let layout = arranged(smaller, Way::chosen(false, held));
            if layout.strain < TOLERANCE {
                return layout.confirmed();
            }
            let relaxed = arranged(smaller, Way::chosen(false, Held::Nothing));
            let dropped = self.homes[index].center;
            let is_near = |home: &Disc| home.center.distance(dropped) < LONGEST_WAY;
            if relaxed.strain < TOLERANCE && relaxed.homes.get(index).is_some_and(is_near) {
                return relaxed.confirmed();
            }
        }
        // The others pass each other, and in the end this one too.
        for held in [held, Held::Nothing] {
            for smaller in scales.clone() {
                let mixed = arranged(smaller, Way::chosen(true, held));
                if mixed.strain < TOLERANCE {
                    return mixed.confirmed();
                }
            }
        }
        self.clone().confirmed()
    }

    /// What somebody sees who opens the page the next time, so that nothing has moved until then.
    fn confirmed(self) -> Self {
        let mut layout = self;
        for _ in 0..3 {
            let places: Vec<_> = layout.homes.iter().map(|home| Some(home.center)).collect();
            let app_size = Some(layout.scale().app_size());
            let next = Self::new(&layout.bubbles, &layout.area, &places, app_size);
            let is_final = next.homes == layout.homes;
            layout = next;
            if is_final {
                break;
            }
        }
        layout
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

    /// Nobody needs an arrangement with smaller icons than `smallest`, or with larger apps than
    /// `app_size`.
    fn largest(
        bubbles: &[Bubble],
        groups: &[Group],
        starts: &[Option<Point>],
        way: Way,
        area: &Area,
        smallest: Option<usize>,
        app_size: f64,
    ) -> Self {
        let with_scale = |way, scale| Self::with_scale(bubbles, groups, starts, way, scale, area);
        let mut layout = Self::default();
        for (number, scale) in SCALES.iter().enumerate() {
            if scale.app_size() >= app_size * SIZE_TOLERANCE && number + 1 < SCALES.len() {
                continue;
            }
            // Nobody has to move as long as there is a gap for all shared apps.
            let stays = way.is_free && !way.is_growing;
            let held = stays.then(|| with_scale(Way::chosen(false, Held::All), number));
            layout = match held {
                Some(held) if held.strain < TOLERANCE => held,
                _ => with_scale(way, number),
            };
            if layout.strain < TOLERANCE || smallest == Some(number) {
                break;
            }
        }
        layout
    }

    fn with_scale(
        bubbles: &[Bubble],
        groups: &[Group],
        starts: &[Option<Point>],
        way: Way,
        number: usize,
        area: &Area,
    ) -> Self {
        let scale = &SCALES[number];
        let mut layout = Self {
            bubbles: bubbles.to_vec(),
            area: area.clone(),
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

        let mut solver = DiscSolver::new(area, scale, way.is_free, way.held);
        let radii = homes.iter().chain(&shared).map(|rows| rows.radius);
        if number + 1 < SCALES.len() && !solver.can_hold(radii) {
            layout.strain = f64::INFINITY;
            return layout;
        }
        solver.add_homes(homes.iter().map(|rows| rows.radius), starts);
        for (index, rows) in shared.iter().enumerate() {
            solver.add_group(rows.radius, &groups[index].bubbles, index);
        }
        solver.solve(way.is_growing);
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

fn known(places: &[Point]) -> Vec<Option<Point>> {
    places.iter().copied().map(Some).collect()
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
pub mod tests {
    use super::super::geometry::Rect;
    use super::*;
    use serde::Deserialize;

    #[derive(Deserialize)]
    #[serde(rename_all = "camelCase")]
    pub struct Fixture {
        layout_cases: Vec<Case>,
        move_cases: Vec<Case>,
        pub key_cases: Vec<Case>,
    }

    #[derive(Clone, Deserialize)]
    #[serde(rename_all = "camelCase")]
    pub struct Case {
        pub name: String,
        pub size: [f64; 2],
        pub obstacles: Vec<[f64; 4]>,
        places: Option<Vec<Option<[f64; 2]>>>,
        app_size: Option<f64>,
        pub bubbles: Vec<Contents>,
        expected: Option<Expected>,
        /// For bubbles that somebody moves.
        pub moved: Option<usize>,
        to: Option<[f64; 2]>,
        while_held: Option<Expected>,
        pub afterwards: Option<Expected>,
        /// The arrow keys that move it.
        #[serde(default)]
        pub keys: Vec<String>,
    }

    #[derive(Clone, Deserialize)]
    #[serde(rename_all = "camelCase")]
    pub struct Contents {
        pub title: [f64; 2],
        #[serde(default)]
        note: [f64; 2],
        pub apps: Vec<usize>,
        has_add_button: Option<bool>,
    }

    #[derive(Clone, Deserialize)]
    #[serde(rename_all = "camelCase")]
    pub struct Expected {
        icon: f64,
        shows_names: bool,
        homes: Vec<[f64; 3]>,
        shared: Vec<[f64; 3]>,
    }

    pub fn fixture() -> Fixture {
        let text = include_str!(concat!(
            env!("CARGO_MANIFEST_DIR"),
            "/../shared/fixtures/bubble-cases.json"
        ));
        serde_json::from_str(text).unwrap()
    }

    impl Case {
        fn layout(&self) -> Layout {
            let size = |[width, height]: [f64; 2]| Size::new(width, height);
            let bubbles = self.bubbles.iter().map(|bubble| Bubble {
                title: size(bubble.title),
                note: size(bubble.note),
                apps: bubble.apps.clone(),
                has_add_button: bubble.has_add_button.unwrap_or(true),
            });
            let obstacles = self.obstacles.iter();
            let obstacles =
                obstacles.map(|[x, y, width, height]| Rect::new(*x, *y, *width, *height));
            let area = Area {
                size: size(self.size),
                obstacles: obstacles.collect(),
            };
            let places = self.places.iter().flatten();
            let places = places.map(|place| place.map(|[x, y]| Point::new(x, y)));
            let (bubbles, places) = (bubbles.collect::<Vec<_>>(), places.collect::<Vec<_>>());
            Layout::new(&bubbles, &area, &places, self.app_size)
        }

        /// Both apps should come to the same result.
        pub fn check(&self, layout: &Layout, expected: Option<&Expected>, moment: &str) {
            let name = format!("{}{moment}", self.name);
            let expected = expected.unwrap();
            let scale = layout.scale();
            assert_eq!(expected.icon, scale.icon, "{name}");
            assert_eq!(expected.shows_names, scale.shows_names, "{name}");
            let shared: Vec<Disc> = layout.groups.iter().map(|group| group.disc).collect();
            let discs = [
                ("homes", &layout.homes, &expected.homes),
                ("shared", &shared, &expected.shared),
            ];
            for (what, discs, expected) in discs {
                assert_eq!(expected.len(), discs.len(), "{name}: {what}");
                for (disc, expected) in discs.iter().zip(expected) {
                    let actual = [disc.center.x, disc.center.y, disc.radius];
                    let mut numbers = actual.iter().zip(expected);
                    let is_near =
                        numbers.all(|(actual, expected)| (actual - expected).abs() <= 0.2);
                    assert!(is_near, "{name}: {what} {actual:?} instead of {expected:?}");
                }
            }
        }

        /// Every app has to be in exactly the bubbles that it belongs to, and none may hide another one.
        fn check_apps(&self, layout: &Layout) {
            let name = &self.name;
            let half = layout.scale().icon / 2.0;
            for (index, bubble) in self.bubbles.iter().enumerate() {
                let shared = layout.groups.iter();
                let shared = shared.filter(|group| group.bubbles.contains(&index));
                let discs = shared.map(|group| group.disc).chain([layout.homes[index]]);
                let discs: Vec<Disc> = discs.collect();
                for (app, place) in &layout.apps {
                    let depths = discs
                        .iter()
                        .map(|disc| disc.radius - disc.center.distance(*place));
                    let depth = depths.fold(f64::NEG_INFINITY, f64::max);
                    let is_right = if bubble.apps.contains(app) {
                        depth >= half - 0.01
                    } else {
                        depth < -half
                    };
                    assert!(
                        is_right,
                        "{name}: app {app} is at {place:?}, which is {depth} deep in bubble {index}"
                    );
                }
            }
            let places = layout
                .apps
                .values()
                .chain(layout.add_buttons.iter().flatten());
            let places: Vec<Point> = places.copied().collect();
            for (index, place) in places.iter().enumerate() {
                let distances = places[..index].iter().map(|other| other.distance(*place));
                let nearest = distances.fold(f64::INFINITY, f64::min);
                assert!(
                    nearest > layout.scale().icon,
                    "{name}: two icons are only {nearest} apart"
                );
            }
        }
    }

    fn centers(discs: &[Disc]) -> Vec<Point> {
        discs.iter().map(|disc| disc.center).collect()
    }

    #[test]
    fn both_apps_arrange_bubbles_in_the_same_way() {
        let cases = fixture().layout_cases;
        for case in &cases {
            let layout = case.layout();
            case.check(&layout, case.expected.as_ref(), "");
            case.check_apps(&layout);
        }
        assert!(cases.iter().any(|case| case.places.is_some()));
        assert!(cases.iter().any(|case| case.app_size.is_some()));
    }

    #[test]
    fn both_apps_make_room_in_the_same_way() {
        let cases = fixture().move_cases;
        for case in &cases {
            let (before, index) = (case.layout(), case.moved.unwrap());
            let [x, y] = case.to.unwrap();
            let held = before.moving(index, Point::new(x, y), &centers(&before.homes));
            case.check(&held, case.while_held.as_ref(), ", while somebody holds it");
            let settled = held.settled(index);
            case.check(&settled, case.afterwards.as_ref(), ", afterwards");
            case.check_apps(&settled);
        }
        assert!(cases.len() >= 5);
    }

    /// Nobody should find anything somewhere else after opening the page again.
    #[test]
    fn chosen_places_never_change_by_themselves() {
        let case = fixture().move_cases.remove(0);
        let mut layout = case.layout();
        let mut random: i64 = 7;
        let mut next = |limit: f64| {
            random = (random * 1_103_515_245 + 12_345) % 2_147_483_648;
            random as f64 / 2_147_483_648.0 * limit
        };
        for drag in 0..60 {
            let moved = next(layout.homes.len() as f64) as usize;
            let goal = Point::new(next(case.size[0]), next(case.size[1]));
            let held = layout.moving(moved, goal, &centers(&layout.homes));
            layout = held.settled(moved);
            case.check_apps(&layout);
            let places = layout
                .homes
                .iter()
                .map(|home| Some([home.center.x, home.center.y]));
            let later = Case {
                places: Some(places.collect()),
                app_size: Some(layout.scale().app_size()),
                ..case.clone()
            };
            let again = later.layout();
            assert!(
                again.homes == layout.homes && again.apps == layout.apps,
                "after drag {drag}, bubbles are at {:?} instead of {:?}",
                again.homes,
                layout.homes
            );
        }
    }

    #[test]
    fn bubbles_stay_where_they_are() {
        let mut case = fixture().layout_cases.remove(0);
        let before = case.layout();
        // The second collection gets an app of the first one.
        case.bubbles[1].apps.push(1);
        let places = before
            .homes
            .iter()
            .map(|home| Some([home.center.x, home.center.y]));
        case.places = Some(places.collect());
        let after = case.layout();
        for (old, new) in before.homes.iter().zip(&after.homes) {
            let way = old.center.distance(new.center);
            assert!(way < 70.0, "a bubble moved by {way} because of one app");
        }
        case.check_apps(&after);
    }
}
