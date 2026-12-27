//! Where everything is on the page, also on the way from one arrangement to the next.
use super::cloud::{Cloud, Waves};
use super::content::{App, Bubble, Content, Place, Places};
use super::geometry::{Point, Rect, Size};
use super::layout::{self, Disc, Layout};
use super::motion::{Motion, Part, Pose, Poses};
use super::solver::Area;
use std::collections::{BTreeMap, BTreeSet};

/// Shared apps get a bit more room than they need, so that the overlap is easy to see.
const SHARED_MARGIN: f64 = 6.0;
/// The name of an app takes this much of its cell. Without it, the icon is in the middle.
const NAME_SHIFT: f64 = 9.5;
const ADD_BUTTON: f64 = 26.0;

/// Something that reacts to the pointer and to the keyboard.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Element {
    App(String),
    Add(Place),
    Title(Place),
    /// The dots next to the name of a collection.
    Menu(Place),
    Bubble(Place),
}

/// How much space the name of a bubble takes, and the note below it.
#[derive(Clone, Copy, Debug, Default)]
pub struct Title {
    pub name: Size,
    pub note: Size,
}

impl Title {
    /// `notes` is how visible the note is.
    pub fn size(self, notes: f64) -> Size {
        Size::new(
            self.name.width + (self.note.width - self.name.width).max(0.0) * notes,
            self.name.height + self.note.height * notes,
        )
    }
}

/// A bubble that can be seen, maybe on its way out.
pub struct Shown {
    pub bubble: Bubble,
    pub title: Title,
}

#[derive(Default)]
pub struct Scene {
    pub content: Content,
    pub layout: Layout,
    pub area: Rect,
    pub motion: Motion,
    /// Bubbles in the order in which they appeared, and all apps, also those that are on their way out.
    pub bubbles: Vec<Shown>,
    pub apps: BTreeMap<String, App>,
    /// A bubble that comes back looks like before.
    seeds: BTreeMap<Place, f64>,
    groups: Vec<(u32, BTreeSet<String>)>,
    last_group: u32,
}

impl Scene {
    /// Takes over new contents, with one title for each bubble.
    ///
    /// - `obstacles`: parts of the area that are not free
    /// - `time`: when the change starts, without a time everything is there at once
    /// - `origin`: where a part comes from, and where it goes when it disappears
    pub fn show(
        &mut self,
        content: Content,
        titles: &[Title],
        area: Rect,
        obstacles: &[Rect],
        time: Option<f64>,
        origin: impl Fn(&Part) -> Option<Point>,
    ) {
        let stretch = if self.area.width > 0.0 && self.area.height > 0.0 {
            Size::new(area.width / self.area.width, area.height / self.area.height)
        } else {
            Size::new(1.0, 1.0)
        };
        let places = self.places(&content, stretch);
        let space = Area {
            size: Size::new(area.width, area.height),
            obstacles: obstacles
                .iter()
                .map(|obstacle| obstacle.moved(-area.x, -area.y))
                .collect(),
        };
        let bubbles = bubbles(&content, titles);
        self.layout = Layout::new(&bubbles, &space, &places);
        self.content = content;
        self.area = area;

        let new = self.poses();
        let mut motion = std::mem::take(&mut self.motion);
        motion.go(
            new.clone(),
            time,
            stretch,
            |part, end, starts| self.entrance(part, end, starts, &origin),
            |part, start| exit(part, start, &new, &origin),
        );
        self.motion = motion;
        self.remember(titles);
    }

    fn remember(&mut self, titles: &[Title]) {
        let motion = &self.motion;
        self.bubbles.retain(|shown| {
            motion
                .end(&Part::Home(shown.bubble.place.clone()))
                .is_some()
        });
        self.apps
            .retain(|id, _| motion.end(&Part::App(id.clone())).is_some());
        for (bubble, title) in self.content.bubbles.iter().zip(titles) {
            let place = |shown: &&mut Shown| shown.bubble.place == bubble.place;
            let new = Shown {
                bubble: bubble.clone(),
                title: *title,
            };
            match self.bubbles.iter_mut().find(place) {
                Some(shown) => *shown = new,
                None => self.bubbles.push(new),
            }
            let next = self.seeds.len() as f64;
            self.seeds.entry(bubble.place.clone()).or_insert(next);
        }
        for app in &self.content.apps {
            self.apps.insert(app.id.clone(), app.clone());
        }
    }

    /// Where the bubbles are now, seen from the corner of the area. If their order changes, they swap
    /// places.
    fn places(&self, new: &Content, stretch: Size) -> Vec<Option<Point>> {
        let old = self.content.bubbles.iter().map(|bubble| &bubble.place);
        let mut old = old.filter(|place| new.bubble(place).is_some());
        let place = |bubble: &Bubble| {
            self.content.bubble(&bubble.place)?;
            let home = self.motion.end(&Part::Home(old.next()?.clone()))?;
            Some(Point::new(
                (home.center.x - self.area.x) * stretch.width,
                (home.center.y - self.area.y) * stretch.height,
            ))
        };
        new.bubbles.iter().map(place).collect()
    }

    fn poses(&mut self) -> Poses {
        let groups = self.next_group_numbers();
        let scale = self.layout.scale();
        let names = f64::from(u8::from(scale.shows_names));
        let in_area = |point: Point| point.moved(self.area.x, self.area.y);
        let mut poses = Poses::new();
        for (index, bubble) in self.content.bubbles.iter().enumerate() {
            let place = &bubble.place;
            let home = self.layout.homes[index];
            let pose = Pose::new(in_area(home.center), home.radius);
            poses.insert(Part::Home(place.clone()), pose);
            let title = Pose {
                names: f64::from(u8::from(scale.shows_notes())),
                ..Pose::new(in_area(self.layout.titles[index]), 0.0)
            };
            poses.insert(Part::Title(place.clone()), title);
            if let Some(button) = self.layout.add_buttons[index] {
                let button = Pose {
                    names,
                    ..Pose::new(in_area(button), ADD_BUTTON)
                };
                poses.insert(Part::Add(place.clone()), button);
            }
        }
        for (&index, &center) in &self.layout.apps {
            let app = Pose {
                names,
                ..Pose::new(in_area(center), scale.icon)
            };
            poses.insert(Part::App(self.content.apps[index].id.clone()), app);
        }
        for (group, number) in self.layout.groups.iter().zip(groups) {
            let radius = group.disc.radius + SHARED_MARGIN;
            for &index in &group.bubbles {
                let place = self.content.bubbles[index].place.clone();
                let pose = Pose::new(in_area(group.disc.center), radius);
                poses.insert(Part::Branch(place, number), pose);
            }
        }
        poses
    }

    /// A group is still the same one if it has kept an app, so that its part of a cloud does not jump.
    fn next_group_numbers(&mut self) -> Vec<u32> {
        let mut free = std::mem::take(&mut self.groups);
        for group in &self.layout.groups {
            let apps = group
                .apps
                .iter()
                .map(|&app| self.content.apps[app].id.clone());
            let apps: BTreeSet<String> = apps.collect();
            let known = free.iter().position(|(_, old)| !old.is_disjoint(&apps));
            let number = known.map_or_else(
                || {
                    self.last_group += 1;
                    self.last_group
                },
                |index| free.remove(index).0,
            );
            self.groups.push((number, apps));
        }
        self.groups.iter().map(|(number, _)| *number).collect()
    }

    /// Bubbles grow, and apps come out of the button that has added them.
    fn entrance(
        &self,
        part: &Part,
        end: Pose,
        starts: &Poses,
        origin: &impl Fn(&Part) -> Option<Point>,
    ) -> Pose {
        let source = match part {
            Part::Home(_) | Part::Title(_) | Part::Add(_) => None,
            Part::Branch(place, _) => {
                let home = starts
                    .get(&Part::Home(place.clone()))
                    .copied()
                    .unwrap_or(end);
                return Pose::new(home.center, home.size * 0.6);
            }
            Part::App(id) => {
                let bubbles = self.content.bubbles.iter().map(|bubble| &bubble.place);
                let app = self.content.app(id);
                let bubble = bubbles
                    .into_iter()
                    .find(|place| app.is_some_and(|app| app.places.contains(place)));
                bubble.and_then(|place| {
                    let button = starts.get(&Part::Add(place.clone()));
                    button.or_else(|| starts.get(&Part::Home(place.clone())))
                })
            }
        };
        Pose {
            center: origin(part).unwrap_or_else(|| source.map_or(end.center, |pose| pose.center)),
            size: 0.0,
            opacity: 0.0,
            names: end.names,
        }
    }

    /// An app leaves its place alone. A bubble takes its own apps along, and stretches to those that it
    /// shares.
    pub fn drag(&mut self, element: &Element, way: Point) {
        let parts = match element {
            Element::App(id) => BTreeSet::from([Part::App(id.clone())]),
            Element::Add(place)
            | Element::Title(place)
            | Element::Menu(place)
            | Element::Bubble(place) => {
                let own = |app: &&App| app.places.len() == 1 && app.places.contains(place);
                let apps = self.content.apps.iter().filter(own);
                let apps = apps.map(|app| Part::App(app.id.clone()));
                [Part::Home, Part::Title, Part::Add]
                    .map(|part| part(place.clone()))
                    .into_iter()
                    .chain(apps)
                    .collect()
            }
        };
        self.motion.drag(parts, way);
    }

    /// The area that belongs to an element.
    pub fn frame(&self, element: &Element, time: f64) -> Option<Rect> {
        let pose = |part: Part| self.motion.pose(&part, time);
        match element {
            Element::App(id) => {
                let cell = self.layout.scale().cell();
                let pose = pose(Part::App(id.clone()))?;
                Some(Rect::around(pose.center, cell.width, cell.height))
            }
            Element::Add(place) => Some(icon_frame(pose(Part::Add(place.clone()))?).expanded(6.0)),
            Element::Title(place) => {
                let pose = pose(Part::Title(place.clone()))?;
                let shown = self
                    .bubbles
                    .iter()
                    .find(|shown| shown.bubble.place == *place)?;
                let size = shown.title.size(pose.names);
                Some(Rect::around(pose.center, size.width + 8.0, size.height))
            }
            Element::Menu(place) => {
                place.collection()?;
                let title = self.frame(&Element::Title(place.clone()), time)?;
                Some(Rect::new(title.right(), title.y, 22.0, 18.0))
            }
            Element::Bubble(place) => {
                let pose = pose(Part::Home(place.clone()))?;
                Some(Rect::around(pose.center, 2.0 * pose.size, 2.0 * pose.size))
            }
        }
    }

    /// Everything that is small, in the order in which the pointer finds it.
    pub fn elements(&self) -> impl Iterator<Item = Element> {
        let apps = self
            .content
            .apps
            .iter()
            .map(|app| Element::App(app.id.clone()));
        let of_bubbles = |element: fn(Place) -> Element| {
            let bubbles = self.content.bubbles.iter();
            bubbles.map(move |bubble| element(bubble.place.clone()))
        };
        apps.chain(of_bubbles(Element::Add))
            .chain(of_bubbles(Element::Title))
            .chain(of_bubbles(Element::Menu))
    }

    /// What is under a point.
    pub fn element(&self, point: Point, time: f64) -> Option<Element> {
        let is_hit = |element: &Element| {
            let frame = self.frame(element, time);
            frame.is_some_and(|frame| frame.contains(point))
        };
        self.elements().find(is_hit).or_else(|| {
            let bubbles = self.depths(point, time);
            let deepest = bubbles.max_by(|(_, first), (_, second)| first.total_cmp(second));
            deepest.map(|(place, _)| Element::Bubble(place.clone()))
        })
    }

    /// All bubbles that a point is in. More than one where they overlap.
    pub fn bubbles_at(&self, point: Point, time: f64) -> Places {
        let bubbles = self.depths(point, time);
        bubbles.map(|(place, _)| place.clone()).collect()
    }

    /// The bubbles around a point, and how deep it is inside.
    fn depths(&self, point: Point, time: f64) -> impl Iterator<Item = (&Place, f64)> {
        let bubbles = self.content.bubbles.iter().map(|bubble| &bubble.place);
        bubbles.filter_map(move |place| {
            let depth = self.cloud(place, time, 0.0, 0.0)?.depth(point);
            (depth > 0.0).then_some((place, depth))
        })
    }

    /// The shape of a bubble, without its colors. `wobble` is the time for the motion of its outline,
    /// `swelling` is how much larger it is than usual.
    pub fn cloud(&self, place: &Place, time: f64, wobble: f64, swelling: f64) -> Option<Cloud> {
        let home = self.motion.pose(&Part::Home(place.clone()), time)?;
        let seed = *self.seeds.get(place)?;
        if home.size <= 0.0 {
            return None;
        }
        let mut cloud = Cloud::default();
        let disc = Disc {
            center: home.center,
            radius: home.size + swelling,
        };
        cloud.add(disc, Waves::new(seed, wobble));
        for (group, branch) in self.motion.branches(place, time) {
            if branch.size > 0.0 {
                let shared = Disc {
                    center: branch.center,
                    radius: branch.size + swelling / 2.0,
                };
                let seed = seed * 7.0 + f64::from(group);
                cloud.add(shared, Waves::new(seed, wobble));
                cloud.connect(disc, shared);
            }
        }
        Some(cloud)
    }
}

/// The icon of an app or an add button, without its name.
pub fn icon_frame(pose: Pose) -> Rect {
    Rect::around(pose.center, pose.size, pose.size).moved(0.0, -NAME_SHIFT * pose.names)
}

fn bubbles(content: &Content, titles: &[Title]) -> Vec<layout::Bubble> {
    let bubbles = content.bubbles.iter().zip(titles);
    let bubble = |(bubble, title): (&Bubble, &Title)| {
        let apps = content.apps.iter().enumerate();
        layout::Bubble {
            title: title.name,
            note: title.note,
            apps: apps
                .filter(|(_, app)| app.places.contains(&bubble.place))
                .map(|(index, _)| index)
                .collect(),
            has_add_button: bubble.place != Place::Unsorted,
        }
    };
    bubbles.map(bubble).collect()
}

fn exit(part: &Part, start: Pose, new: &Poses, origin: &impl Fn(&Part) -> Option<Point>) -> Pose {
    let center = origin(part).unwrap_or(start.center);
    let (center, size) = match part {
        Part::Home(_) | Part::Title(_) | Part::Add(_) => (center, 0.0),
        Part::Branch(place, _) => {
            let home = new.get(&Part::Home(place.clone()));
            home.map_or((center, 0.0), |home| (home.center, home.size * 0.6))
        }
        Part::App(_) => (center, start.size * 0.3),
    };
    Pose {
        center,
        size,
        opacity: 0.0,
        names: start.names,
    }
}

#[cfg(test)]
pub mod tests {
    use super::super::content::Color;
    use super::*;

    pub fn work() -> Place {
        Place::Collection("work".to_owned())
    }

    pub fn study() -> Place {
        Place::Collection("study".to_owned())
    }

    /// Two collections that share an app, and Quick Access.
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
            ],
            apps: vec![
                app("Editor", &[work()]),
                app("Mail", &[work(), study()]),
                app("Notes", &[Place::Quick]),
                app("Reader", &[study()]),
            ],
        }
    }

    pub fn show(scene: &mut Scene, content: Content, time: Option<f64>) {
        let title = Title {
            name: Size::new(70.0, 25.0),
            note: Size::default(),
        };
        let titles = vec![title; content.bubbles.len()];
        let area = Rect::new(10.0, 0.0, 810.0, 440.0);
        scene.show(content, &titles, area, &[], time, |_| None);
    }

    #[test]
    fn the_pointer_finds_everything() {
        let mut scene = Scene::default();
        show(&mut scene, content(), None);
        let middle = |element: &Element| scene.frame(element, 0.0).unwrap().center();
        for element in scene
            .elements()
            .filter(|element| *element != Element::Menu(Place::Quick))
        {
            assert_eq!(
                scene.element(middle(&element), 0.0).as_ref(),
                Some(&element)
            );
        }
        assert_eq!(scene.frame(&Element::Menu(Place::Quick), 0.0), None);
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
    fn a_new_app_comes_out_of_the_button() {
        let mut scene = Scene::default();
        show(&mut scene, content(), None);
        let button = scene
            .frame(&Element::Add(Place::Quick), 0.0)
            .unwrap()
            .center();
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
        let start = scene.motion.pose(&part, 1.0).unwrap();
        assert!((start.center.x - button.x).abs() < 0.01 && start.opacity == 0.0);
        assert_eq!(scene.motion.pose(&part, 2.0).unwrap().opacity, 1.0);
        // The other one is still there while it fades away.
        assert!(scene.apps.contains_key("reader"));
        let next = scene.content.clone();
        show(&mut scene, next, Some(9.0));
        assert!(!scene.apps.contains_key("reader") && scene.apps.contains_key("todo"));
    }

    #[test]
    fn collections_swap_their_places() {
        let mut scene = Scene::default();
        show(&mut scene, content(), None);
        let home = |scene: &Scene, place: Place| {
            let home = scene.frame(&Element::Bubble(place), f64::INFINITY);
            home.unwrap().center()
        };
        let (first, second) = (home(&scene, work()), home(&scene, study()));
        let mut next = content();
        next.bubbles.swap(0, 1);
        show(&mut scene, next, Some(1.0));
        assert!(home(&scene, study()).distance(first) < 40.0);
        assert!(home(&scene, work()).distance(second) < 40.0);
    }

    #[test]
    fn a_bubble_takes_its_own_apps_along() {
        let mut scene = Scene::default();
        show(&mut scene, content(), None);
        let place = |scene: &Scene, app: &str| {
            let app = Element::App(app.to_owned());
            scene.frame(&app, 0.0).unwrap().center()
        };
        let (editor, mail) = (place(&scene, "editor"), place(&scene, "mail"));
        scene.drag(&Element::Title(work()), Point::new(30.0, 20.0));
        assert_eq!(place(&scene, "editor"), editor.moved(30.0, 20.0));
        assert_eq!(place(&scene, "mail"), mail);
        scene.motion.end_drag(None);
        assert_eq!(place(&scene, "editor"), editor);
    }
}
