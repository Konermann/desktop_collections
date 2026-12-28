use super::super::content::Color;
use super::super::geometry::Size;
use super::super::layout::tests::{Case, fixture};
use super::*;

pub fn work() -> Place {
    Place::Collection("work".to_owned())
}

pub fn study() -> Place {
    Place::Collection("study".to_owned())
}

/// Two collections that share an app, Quick Access, and the apps that only a search finds.
pub fn content() -> Content {
    let bubble = |place: Place, name: &str| Bubble {
        place,
        name: name.to_owned(),
        note: "",
        color: Color::QUICK,
        is_visible: false,
    };
    let app = |name: &str, places: &[Place]| App {
        id: name.to_lowercase(),
        name: name.to_owned(),
        places: places.iter().cloned().collect(),
        ..App::default()
    };
    Content {
        bubbles: vec![
            bubble(work(), "Work"),
            bubble(study(), "Study"),
            bubble(Place::Quick, "Quick Access"),
            bubble(Place::Search, "Only in search"),
        ],
        apps: vec![
            app("Editor", &[work()]),
            app("Mail", &[work(), study()]),
            app("Notes", &[Place::Quick]),
            app("Player", &[Place::Search]),
            app("Reader", &[study()]),
        ],
    }
}

const AREA: Rect = Rect {
    x: 10.0,
    y: 0.0,
    width: 812.0,
    height: 440.0,
};

pub fn show_at(scene: &mut Scene, content: Content, places: &ChosenPlaces, time: Option<f64>) {
    let title = Title {
        name: Size::new(70.0, 25.0),
        note: Size::default(),
    };
    let titles = vec![title; content.bubbles.len()];
    let space = Space {
        area: AREA,
        obstacles: &[],
        places,
    };
    scene.show(content, &titles, &space, time, |_| None);
}

pub fn show(scene: &mut Scene, content: Content, time: Option<f64>) {
    show_at(scene, content, &ChosenPlaces::default(), time);
}

/// The place of a bubble in one of the shared cases.
pub fn case_place(index: usize) -> Place {
    Place::Collection(index.to_string())
}

/// A shared case as the settings show it.
pub fn case_scene(case: &Case) -> Scene {
    let bubbles = (0..case.bubbles.len()).map(|index| Bubble {
        place: case_place(index),
        name: "Bubble".to_owned(),
        note: "",
        color: Color::QUICK,
        is_visible: false,
    });
    let mut content = Content {
        bubbles: bubbles.collect(),
        apps: Vec::new(),
    };
    for (index, bubble) in case.bubbles.iter().enumerate() {
        for app in &bubble.apps {
            let id = app.to_string();
            let known = content.apps.iter().position(|app| app.id == id);
            let known = known.unwrap_or_else(|| {
                content.apps.push(App {
                    id,
                    ..App::default()
                });
                content.apps.len() - 1
            });
            content.apps[known].places.insert(case_place(index));
        }
    }
    let titles = case.bubbles.iter().map(|bubble| Title {
        name: Size::new(bubble.title[0], bubble.title[1]),
        note: Size::default(),
    });
    let obstacles = case.obstacles.iter();
    let obstacles = obstacles.map(|[x, y, width, height]| Rect::new(*x, *y, *width, *height));
    let [width, height] = case.size;
    let chosen = case.app_size.map(|app_size| {
        let places = case.places.iter().flatten().enumerate();
        let middle = |[x, y]: [f64; 2]| Point::new(x / width, y / height);
        let middles =
            places.filter_map(|(index, place)| Some((case_place(index), middle((*place)?))));
        ChosenPlaces {
            middles: middles.collect(),
            app_size: app_size / (width * height).sqrt(),
        }
    });
    let space = Space {
        area: Rect::new(0.0, 0.0, width, height),
        obstacles: &obstacles.collect::<Vec<_>>(),
        places: &chosen.unwrap_or_default(),
    };
    let mut scene = Scene::default();
    let titles: Vec<_> = titles.collect();
    scene.show(content, &titles, &space, None, |_| None);
    scene
}

/// The bubbles as a display with 120 pictures per second shows them.
struct Film {
    scene: Scene,
    time: f64,
}

impl Film {
    fn new(places: &ChosenPlaces) -> Self {
        Self::of(content(), places)
    }

    fn of(content: Content, places: &ChosenPlaces) -> Self {
        let mut scene = Scene::default();
        show_at(&mut scene, content, places, None);
        Self { scene, time: 10.0 }
    }

    /// Where a bubble will be in the end.
    fn rest(&self, place: &Place) -> Point {
        self.scene
            .motion
            .end(&Part::Home(place.clone()))
            .unwrap()
            .center
    }

    /// Where a part is now.
    fn pose(&self, part: &Part) -> Pose {
        self.scene.pose(part, self.time).unwrap()
    }

    fn home(&self, place: &Place) -> Point {
        self.pose(&Part::Home(place.clone())).center
    }

    fn poses(&self) -> Poses {
        let is_branch = |part: &Part| matches!(part, Part::Branch(..));
        let mut poses = self.scene.visible_poses(self.time);
        poses.retain(|part, _| !is_branch(part));
        poses
    }

    /// Nothing may ever jump. `change` gets the share of the time that has passed.
    fn play_with(&mut self, seconds: f64, mut change: impl FnMut(&mut Self, f64)) {
        let count = (seconds * 120.0).round() as u32;
        for picture in 1..=count {
            let before = self.poses();
            self.time += 1.0 / 120.0;
            change(self, f64::from(picture) / f64::from(count));
            self.scene.advance(self.time, 1.0 / 120.0, None);
            for (part, pose) in self.poses() {
                let old = before.get(&part).unwrap_or(&pose);
                let way = old.center.distance(pose.center);
                assert!(way < 45.0, "{part:?} jumped by {way}");
            }
        }
    }

    fn play(&mut self, seconds: f64) {
        self.play_with(seconds, |_, _| {});
    }

    /// Without a pause afterwards, the bubble still has its speed when somebody lets go of it.
    fn carry(&mut self, place: &Place, way: Point, seconds: f64) {
        let element = Element::Title(place.clone());
        self.play_with(seconds, |film, share| {
            film.scene.carry(&element, way * share, Some(film.time));
        });
    }
}

fn places() -> [Place; 4] {
    [work(), study(), Place::Quick, Place::Search]
}

/// Four collections, and three apps in every bubble.
fn full_content() -> Content {
    let collections = ["one", "two", "three", "four"];
    let mut places: Vec<Place> = collections
        .iter()
        .map(|id| Place::Collection((*id).to_owned()))
        .collect();
    places.extend([Place::Quick, Place::Search]);
    let app = |index: usize| App {
        id: format!("app {index}"),
        places: Places::from([places[index / 3].clone()]),
        ..App::default()
    };
    let bubble = |place: &Place| Bubble {
        place: place.clone(),
        name: "Bubble".to_owned(),
        note: "",
        color: Color::QUICK,
        is_visible: false,
    };
    Content {
        bubbles: places.iter().map(bubble).collect(),
        apps: (0..18).map(app).collect(),
    }
}

#[test]
fn the_pointer_finds_everything() {
    let mut scene = Scene::default();
    show(&mut scene, content(), None);
    let middle = |element: &Element| scene.frame(element, 0.0).unwrap().center();
    let has_none = [Element::Menu(Place::Quick), Element::Menu(Place::Search)];
    for element in scene
        .elements()
        .filter(|element| !has_none.contains(element))
    {
        let found = scene.element(middle(&element), 0.0);
        assert_eq!(found.as_ref(), Some(&element));
    }
    assert_eq!(scene.frame(&has_none[0], 0.0), None);
    assert_eq!(scene.element(Point::new(11.0, 1.0), 0.0), None);
    // Two collections overlap at the app that they share.
    let mail = middle(&Element::App("mail".to_owned()));
    assert_eq!(scene.bubbles_at(mail, 0.0), Places::from([work(), study()]));
    let notes = middle(&Element::App("notes".to_owned()));
    assert_eq!(scene.bubbles_at(notes, 0.0), Places::from([Place::Quick]));
    // Next to everything small, there is the bubble itself.
    let home = scene.frame(&Element::Bubble(work()), 0.0).unwrap();
    let above = Point::new(home.center().x, home.y + 5.0);
    assert_eq!(scene.element(above, 0.0), Some(Element::Bubble(work())));
}

#[test]
fn ways_to_shared_apps_go_behind_other_bubbles() {
    let cases = fixture().layout_cases;
    let scene = case_scene(cases.iter().find(|case| case.crosses).unwrap());
    let home = |index: usize| scene.pose(&Part::Home(case_place(index)), 0.0).unwrap();
    let (first, between, shared) = (home(0), home(1), scene.layout().groups[0].disc);
    // Everything in the bubble between them only belongs to that one.
    let steps = || (0..40).map(|step| (f64::from(step) / 20.0 - 1.0) * between.size);
    for (x, y) in steps().flat_map(|x| steps().map(move |y| (x, y))) {
        if x.hypot(y) < between.size - 6.0 {
            let point = between.center + Point::new(x, y);
            let expected = Places::from([case_place(1)]);
            assert_eq!(scene.bubbles_at(point, 0.0), expected, "at {point:?}");
        }
    }
    // The way is still there on both sides of it.
    let both = Places::from([case_place(0), case_place(2)]);
    assert_eq!(scene.bubbles_at(shared.center, 0.0), both);
    let way = shared.center - first.center;
    let start = first.center + way * ((first.size + 30.0) / way.length());
    let only = Places::from([case_place(0)]);
    assert_eq!(scene.bubbles_at(start, 0.0), only, "at {start:?}");
}

#[test]
fn a_new_app_comes_out_of_the_button() {
    let mut scene = Scene::default();
    show(&mut scene, content(), None);
    let button = scene.frame(&Element::Add(Place::Quick), 0.0).unwrap();
    let mut next = content();
    next.apps.push(App {
        id: "todo".to_owned(),
        name: "Todo".to_owned(),
        places: Places::from([Place::Quick]),
        ..App::default()
    });
    next.apps.retain(|app| app.id != "reader");
    show(&mut scene, next, Some(1.0));
    let part = Part::App("todo".to_owned());
    let start = scene.pose(&part, 1.0).unwrap();
    assert!((start.center.x - button.center().x).abs() < 0.01 && start.opacity == 0.0);
    assert_eq!(scene.pose(&part, 2.0).unwrap().opacity, 1.0);
    // The other one is still there while it fades away.
    assert!(scene.apps.contains_key("reader"));
    let next = scene.content().clone();
    show(&mut scene, next, Some(9.0));
    assert!(!scene.apps.contains_key("reader") && scene.apps.contains_key("todo"));
}

#[test]
fn collections_swap_their_places() {
    let mut film = Film::new(&ChosenPlaces::default());
    let (first, second) = (film.rest(&work()), film.rest(&study()));
    let mut next = content();
    next.bubbles.swap(0, 1);
    show(&mut film.scene, next.clone(), Some(1.0));
    assert!(film.rest(&study()).distance(first) < 40.0);
    assert!(film.rest(&work()).distance(second) < 40.0);

    // Somebody has arranged them, so another order means nothing for their places.
    let places = film.scene.arrangement.places();
    let mut film = Film::new(&places);
    let first = film.rest(&work());
    show_at(&mut film.scene, next, &places, Some(1.0));
    assert!(film.rest(&work()).distance(first) < 1.0);
}

#[test]
fn carried_bubbles_stay_where_they_are_dropped() {
    let mut film = Film::new(&ChosenPlaces::default());
    let (start, other) = (film.rest(&work()), film.rest(&study()));
    film.carry(&work(), other - start, 0.5);
    film.play(0.6);
    let away = film.home(&work()).distance(other);
    assert!(
        away < 2.0,
        "it should be at the pointer, but it is {away} away"
    );
    let away = film.rest(&study()).distance(other);
    assert!(away > 100.0, "the other one should have made room: {away}");

    let chosen = film.scene.drop(Some(film.time)).unwrap();
    film.play(4.0);
    assert!(!film.scene.is_moving(film.time), "it should come to rest");
    for place in places() {
        let rest = film.rest(&place);
        assert!(film.home(&place).distance(rest) < 0.1);
        let middle = chosen.middles[&place];
        let x = AREA.x + middle.x * AREA.width;
        let same = Point::new(x, AREA.y + middle.y * AREA.height);
        assert!(same.distance(rest) < 0.01, "{same:?} is not {rest:?}");
    }
    let away = film.rest(&work()).distance(other);
    assert!(
        away < 3.0,
        "it should stay where it has been dropped: {away}"
    );

    // The next time, everything looks the same.
    let later = Film::new(&chosen);
    for place in places() {
        let way = later.rest(&place).distance(film.rest(&place));
        assert!(way < 0.01, "{place:?} is {way} away");
    }
    let size = |film: &Film| film.scene.layout().scale().app_size();
    assert_eq!(size(&later), size(&film));
}

/// Bubbles that only push each other away can never swap.
#[test]
fn swapped_bubbles_come_to_rest() {
    let content = full_content();
    for (first, second) in [(0, 2), (2, 0), (1, 4), (3, 5), (5, 0)] {
        for is_cancelled in [false, true] {
            let mut film = Film::of(content.clone(), &ChosenPlaces::default());
            let [first, second] = [first, second].map(|index: usize| &content.bubbles[index].place);
            film.carry(first, film.rest(second) - film.rest(first), 0.4);
            film.play(0.3);
            if is_cancelled {
                film.scene.put_back(Some(film.time));
            } else {
                film.scene.drop(Some(film.time));
            }
            film.play(3.5);
            assert!(!film.scene.is_moving(film.time), "{first:?}, {second:?}");
        }
    }
}

#[test]
fn bubbles_only_move_for_a_reason() {
    let automatic = ChosenPlaces::default();
    let mut content = full_content();
    let mut film = Film::of(content.clone(), &automatic);
    let rests = |film: &Film| film.scene.layout().homes.clone();
    let before = rests(&film);
    // The displays show another collection.
    content.bubbles[1].is_visible = true;
    show(&mut film.scene, content.clone(), Some(film.time));
    assert_eq!(rests(&film), before);
    // Somebody moves one, and takes that back.
    film.carry(&content.bubbles[0].place, Point::new(260.0, 120.0), 0.3);
    film.scene.drop(Some(film.time));
    assert_ne!(rests(&film), before);
    show(&mut film.scene, content, Some(film.time));
    assert_eq!(rests(&film), before);
}

#[test]
fn thrown_bubbles_go_on_a_bit() {
    let mut film = Film::new(&ChosenPlaces::default());
    let start = film.rest(&Place::Search).x;
    let direction = if start > AREA.center().x { -1.0 } else { 1.0 };
    film.carry(&Place::Search, Point::new(150.0 * direction, 0.0), 0.12);
    film.scene.drop(Some(film.time));
    film.play(3.0);
    let way = (film.rest(&Place::Search).x - start) * direction;
    assert!(way > 250.0 && way < 420.0, "it came to rest after {way}");
}

#[test]
fn a_cancelled_drag_puts_everything_back() {
    let mut film = Film::new(&ChosenPlaces::default());
    let before = places().map(|place| film.rest(&place));
    film.carry(&study(), Point::new(-200.0, 60.0), 0.3);
    film.scene.put_back(Some(film.time));
    film.play(3.0);
    for (place, before) in places().iter().zip(before) {
        assert!(film.rest(place).distance(before) < 6.0);
        assert_eq!(film.home(place), film.rest(place));
    }

    // Without motion, only the bubble itself follows the pointer.
    let (start, other) = (film.rest(&work()), film.rest(&Place::Quick));
    let way = Point::new(90.0, 30.0);
    film.scene.carry(&Element::Bubble(work()), way, None);
    assert!(film.home(&work()).distance(start + way) < 0.001);
    assert_eq!(film.home(&Place::Quick), other);
    film.scene.drop(None);
    assert!(!film.scene.is_moving(film.time));
}

#[test]
fn a_bubble_feels_the_app_that_it_gets() {
    let mut film = Film::new(&ChosenPlaces::default());
    film.play(0.1);
    let editor = Part::App("editor".to_owned());
    let element = Element::App("editor".to_owned());
    let way = Point::new(60.0, 40.0);
    film.scene.carry(&element, way, Some(film.time));
    let carried = film.pose(&editor).center;
    let mut next = content();
    next.apps[0].places = Places::from([Place::Quick]);
    show(&mut film.scene, next, Some(film.time));
    let dropped = film.pose(&editor).center;
    assert!(dropped.distance(carried) < 0.01, "it should start there");

    // Without a push, a bubble only goes straight from its old place to the new one.
    let start = film.home(&Place::Quick);
    let way = film.rest(&Place::Quick) - start;
    let push = start - dropped;
    let mut farthest = 0.0_f64;
    film.play_with(0.3, |film, _| {
        let gone = film.home(&Place::Quick) - start;
        let share = gone.dot(way) / way.dot(way).max(0.01);
        let beside = gone - way * share.clamp(0.0, 1.0);
        farthest = farthest.max(beside.dot(push) / push.length());
    });
    assert!(
        farthest > 1.0,
        "it should give way, but only went {farthest}"
    );
    film.play(4.0);
    assert!(!film.scene.is_moving(film.time));
}

#[test]
fn nothing_stays_behind_after_a_quick_drag() {
    let mut film = Film::new(&ChosenPlaces::default());
    let mut next = content();
    next.apps.remove(0);
    show(&mut film.scene, next, Some(film.time));
    film.carry(&study(), Point::new(40.0, 0.0), 0.1);
    let editor = Part::App("editor".to_owned());
    assert!(
        film.pose(&editor).opacity > 0.0,
        "it is still on its way out"
    );
    film.scene.drop(Some(film.time));
    film.play(2.0);
    assert_eq!(film.pose(&editor).opacity, 0.0);
}
