//! Where everything is on the page right now. It moves smoothly if the apps change, and gives way if
//! somebody touches it.
use super::arrangement::{Arrangement, ChosenPlaces, Space, Title};
use super::cloud::{Cloud, Waves, light_from};
use super::content::{App, Bubble, Content, Place, Places};
use super::geometry::{Point, Rect};
use super::layout::{Disc, Layout};
use super::motion::{Motion, Part, Pose, Poses};
use super::physics::{Body, DiscId, Physics, Room, Touch};
use crate::motion::Kind;
use std::collections::BTreeMap;

/// The name of an app takes this much of its cell. Without it, the icon is in the middle.
const NAME_SHIFT: f64 = 9.5;
/// How long a bubble goes on after somebody has let go of it, in seconds, and how far.
const THROW_TIME: f64 = 0.18;
const LONGEST_THROW: f64 = 260.0;
/// How far a key moves a bubble.
const NUDGE: f64 = 30.0;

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

/// A bubble that can be seen, maybe on its way out.
pub struct Shown {
    pub bubble: Bubble,
    pub title: Title,
}

#[derive(Clone, PartialEq)]
enum Load {
    App(String),
    Bubble(Place),
}

/// Something that follows the pointer.
struct Carried {
    load: Load,
    /// Where its middle was when the pointer took it, and where it is now.
    start: Point,
    middle: Point,
    /// Where all homes were before. They come back as soon as there is room again.
    homes: Vec<Point>,
    /// When the others have made room, and where the middle was then.
    last_arrangement: (f64, Point),
}

#[derive(Default)]
pub struct Scene {
    arrangement: Arrangement,
    motion: Motion,
    physics: Physics,
    /// Bubbles in the order in which they appeared, and all apps, also those that are on their way out.
    pub bubbles: Vec<Shown>,
    pub apps: BTreeMap<String, App>,
    /// A bubble that comes back looks like before.
    seeds: BTreeMap<Place, f64>,
    carried: Option<Carried>,
    /// Where the pointer was at the last picture.
    last_pointer: Option<Point>,
}

impl Scene {
    pub fn content(&self) -> &Content {
        &self.arrangement.content
    }

    pub fn layout(&self) -> &Layout {
        &self.arrangement.layout
    }

    pub fn area(&self) -> Rect {
        self.arrangement.area
    }

    // Changes

    /// Takes over new contents, with one title for each bubble.
    ///
    /// - `time`: when the change starts, without a time everything is there at once
    /// - `origin`: where a part comes from, and where it goes when it disappears
    pub fn show(
        &mut self,
        content: Content,
        titles: &[Title],
        space: &Space,
        time: Option<f64>,
        origin: impl Fn(&Part) -> Option<Point>,
    ) {
        let before = self.area();
        let visible = time.map(|time| self.visible_poses(time));
        let arrivals = visible.as_ref().map(|poses| self.arrivals(&content, poses));
        self.arrangement.show(content, titles, space);
        self.carried = None;
        if time.is_none() {
            self.physics.calm(None);
        } else {
            let discs = &self.arrangement.discs;
            let is_there = |disc: &DiscId| discs.iter().any(|other| other.id == *disc);
            self.physics.keep(is_there);
        }

        let starts = visible.map(|mut poses| {
            if before.width > 0.0 && before.height > 0.0 {
                let stretch = |pose: &mut Pose| *pose = pose.stretched(before, space.area);
                poses.values_mut().for_each(stretch);
            }
            self.resting(poses)
        });
        let mut motion = std::mem::take(&mut self.motion);
        motion.go(
            self.arrangement.poses.clone(),
            time.unwrap_or_default(),
            starts,
            |part, end, starts| self.entrance(part, end, starts, &origin),
            |part, start| self.exit(part, start, &origin),
        );
        self.motion = motion;
        self.remember(titles);
        self.physics.feel = Kind::Follow.feel();
        for (place, direction) in arrivals.unwrap_or_default() {
            self.physics.bump(&DiscId::Home(place), direction);
        }
    }

    fn remember(&mut self, titles: &[Title]) {
        let motion = &self.motion;
        let is_there = |part: Part| motion.end(&part).is_some();
        self.bubbles
            .retain(|shown| is_there(Part::Home(shown.bubble.place.clone())));
        self.apps.retain(|id, _| is_there(Part::App(id.clone())));
        let content = &self.arrangement.content;
        for (bubble, title) in content.bubbles.iter().zip(titles) {
            let new = Shown {
                bubble: bubble.clone(),
                title: *title,
            };
            let mut known = self.bubbles.iter_mut();
            match known.find(|shown| shown.bubble.place == bubble.place) {
                Some(shown) => *shown = new,
                None => self.bubbles.push(new),
            }
            let next = self.seeds.len() as f64;
            self.seeds.entry(bubble.place.clone()).or_insert(next);
        }
        for app in &content.apps {
            self.apps.insert(app.id.clone(), app.clone());
        }
    }

    /// The bubbles that get an app now, and the direction from which it comes.
    fn arrivals(&self, new: &Content, visible: &Poses) -> Vec<(Place, Point)> {
        let mut arrivals = Vec::new();
        for app in &new.apps {
            let known = self.content().app(&app.id);
            let from = visible.get(&Part::App(app.id.clone()));
            for place in &app.places {
                let was_there = known.is_some_and(|known| known.places.contains(place));
                if was_there || new.bubble(place).is_none() {
                    continue;
                }
                if let Some(home) = visible.get(&Part::Home(place.clone())) {
                    let way = home.center - from.unwrap_or(home).center;
                    arrivals.push((place.clone(), way * (1.0 / way.length().max(1.0))));
                }
            }
        }
        arrivals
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
                let home = starts.get(&Part::Home(place.clone())).unwrap_or(&end);
                return Pose::new(home.center, home.size * 0.6);
            }
            Part::App(id) => {
                let place = self.content().app(id).and_then(|app| app.places.first());
                place.and_then(|place| {
                    let button = starts.get(&Part::Add(place.clone()));
                    button.or_else(|| starts.get(&Part::Home(place.clone())))
                })
            }
        };
        let center = origin(part).unwrap_or_else(|| source.unwrap_or(&end).center);
        Pose {
            center,
            size: 0.0,
            ..end.gone()
        }
    }

    fn exit(&self, part: &Part, start: Pose, origin: &impl Fn(&Part) -> Option<Point>) -> Pose {
        let mut center = origin(part).unwrap_or(start.center);
        let size = match part {
            Part::Home(_) | Part::Title(_) | Part::Add(_) => 0.0,
            Part::Branch(place, _) => {
                let home = self.arrangement.poses.get(&Part::Home(place.clone()));
                center = home.map_or(center, |home| home.center);
                home.map_or(0.0, |home| home.size * 0.6)
            }
            Part::App(_) => start.size * 0.3,
        };
        Pose {
            center,
            size,
            ..start.gone()
        }
    }

    // Carrying

    /// Takes an app or a bubble along with the pointer. Without a time, only the bubble itself moves.
    ///
    /// - `way`: how far the pointer has come since it took it
    pub fn carry(&mut self, element: &Element, way: Point, time: Option<f64>) {
        let (load, part) = match element {
            Element::App(id) => (Load::App(id.clone()), Part::App(id.clone())),
            Element::Add(place)
            | Element::Title(place)
            | Element::Menu(place)
            | Element::Bubble(place) => (Load::Bubble(place.clone()), Part::Home(place.clone())),
        };
        let mut carried = self.carried.take().filter(|carried| carried.load == load);
        if carried.is_none() {
            let pose = match time {
                Some(time) => self.pose(&part, time),
                None => self.motion.end(&part),
            };
            let homes = self.layout().homes.iter().map(|home| home.center);
            carried = pose.map(|pose| Carried {
                load: load.clone(),
                start: pose.center,
                middle: pose.center,
                homes: homes.collect(),
                last_arrangement: (f64::NEG_INFINITY, pose.center),
            });
        }
        if let Some(carried) = &mut carried {
            carried.middle = carried.start + way;
            if let (None, Load::Bubble(place)) = (time, load)
                && let Some(rest) = self.motion.end(&part)
            {
                let way = carried.middle - rest.center;
                self.physics.calm(Some((DiscId::Home(place), way)));
            }
        }
        self.carried = carried;
    }

    /// The bubble that somebody carries, and its position in the list.
    fn carried_bubble(&self) -> Option<(&Carried, &Place, usize)> {
        let carried = self.carried.as_ref()?;
        let Load::Bubble(place) = &carried.load else {
            return None;
        };
        let mut bubbles = self.content().bubbles.iter();
        let index = bubbles.position(|bubble| bubble.place == *place)?;
        Some((carried, place, index))
    }

    /// The others make room while somebody carries a bubble around.
    fn make_room(&mut self, time: f64) {
        let Some((carried, _, index)) = self.carried_bubble() else {
            return;
        };
        let middle = carried.middle;
        let (last_time, last_middle) = carried.last_arrangement;
        if self.motion.is_moving(time)
            || time - last_time <= 0.05
            || middle.distance(last_middle) <= 4.0
        {
            return;
        }
        let place = middle - self.corner();
        let layout = self.layout().moving(index, place, &carried.homes);
        if let Some(carried) = &mut self.carried {
            carried.last_arrangement = (time, middle);
        }
        self.rearrange(layout, Some(time));
    }

    fn corner(&self) -> Point {
        let area = self.area();
        Point::new(area.x, area.y)
    }

    /// Somebody lets go of a bubble. It goes on a bit in its direction, and stays there. Returns where all
    /// bubbles are from now on.
    pub fn drop(&mut self, time: Option<f64>) -> Option<ChosenPlaces> {
        let (carried, place, index) = self.carried_bubble()?;
        let speed = self.physics.state(&DiscId::Home(place.clone())).speed;
        let way = (speed * THROW_TIME).limited(LONGEST_THROW);
        let place = carried.middle + way - self.corner();
        let layout = self.layout().moving(index, place, &carried.homes);
        self.rearrange(layout.settled(index), time);
        self.carried = None;
        Some(self.arrangement.places())
    }

    /// Moves a bubble without a pointer. If another one is in the way, it goes past that one. Returns where
    /// all bubbles are from now on, or nothing if this one cannot go any farther.
    pub fn nudge(
        &mut self,
        place: &Place,
        direction: Point,
        time: Option<f64>,
    ) -> Option<ChosenPlaces> {
        let mut bubbles = self.content().bubbles.iter();
        let index = bubbles.position(|bubble| bubble.place == *place)?;
        let now = self.layout();
        let homes: Vec<_> = now.homes.iter().map(|home| home.center).collect();
        let Rect { width, height, .. } = self.area();
        let steps = (1..).map(|step| homes[index] + direction * (NUDGE * f64::from(step)));
        let mut places = steps.take_while(|place| {
            (0.0..width).contains(&place.x) && (0.0..height).contains(&place.y)
        });
        let layout = places.find_map(|place| {
            let moved = now.moving(index, place, &homes);
            let layout = moved.settled(index);
            let way = (layout.homes[index].center - homes[index]).dot(direction);
            let keeps_size = layout.scale().app_size() >= now.scale().app_size();
            (way > NUDGE / 2.0 && (keeps_size || !moved.is_tight())).then_some(layout)
        })?;
        self.rearrange(layout, time);
        Some(self.arrangement.places())
    }

    /// Whatever somebody carries goes back to where it was.
    pub fn put_back(&mut self, time: Option<f64>) {
        if self.carried.is_none() {
            return;
        }
        let back = self.carried_bubble().map(|(carried, _, index)| {
            let homes = &carried.homes;
            self.layout().moving(index, homes[index], homes)
        });
        let layout = back.unwrap_or_else(|| self.layout().clone());
        self.rearrange(layout, time);
        self.carried = None;
    }

    /// Takes over other places for the same apps. The discs go there by themselves.
    fn rearrange(&mut self, layout: Layout, time: Option<f64>) {
        let visible = time.map(|time| self.visible_poses(time));
        self.arrangement.take(layout);
        if let Some(time) = time {
            for disc in &self.arrangement.discs {
                let new = self.arrangement.poses.get(&disc.part);
                if let (Some(old), Some(new)) = (self.motion.pose(&disc.part, time), new) {
                    self.physics.rests_at(&disc.id, new.center, old.center);
                }
            }
        } else {
            self.physics.calm(None);
        }
        let starts = visible.map(|poses| self.resting(poses));
        // Whatever was on its way out goes on with that.
        self.motion.go(
            self.arrangement.poses.clone(),
            time.unwrap_or_default(),
            starts,
            |_, pose, _| pose,
            |_, pose| pose.gone(),
        );
    }

    // Moments

    /// Whether apps or bubbles change their size, or appear and disappear.
    pub fn is_changing(&self, time: f64) -> bool {
        self.motion.is_moving(time)
    }

    pub fn is_moving(&self, time: f64) -> bool {
        self.is_changing(time) || self.physics.is_moving()
    }

    /// Everything goes on until the next picture. There is no pointer while it is somewhere else.
    pub fn advance(&mut self, time: f64, seconds: f64, pointer: Option<Point>) {
        self.make_room(time);
        let last = std::mem::replace(&mut self.last_pointer, pointer);
        let touch = match &self.carried {
            // It should not push away the bubble that somebody wants to drop it on.
            Some(carried) if matches!(carried.load, Load::App(_)) => None,
            Some(carried) => self.carried_bubble().map(|(_, place, _)| Touch {
                place: carried.middle,
                way: Point::default(),
                held: Some((DiscId::Home(place.clone()), carried.middle)),
            }),
            None => pointer.map(|place| Touch {
                place,
                way: place - last.unwrap_or(place),
                held: None,
            }),
        };
        let scale = self.layout().scale();
        let room = Room {
            area: self.area(),
            gap: scale.gap,
            margin: scale.margin(),
        };
        let bodies = self.arrangement.discs.iter().filter_map(|disc| {
            let pose = self.motion.pose(&disc.part, time)?;
            Some(Body {
                id: disc.id.clone(),
                rest: pose.center,
                radius: pose.size,
                homes: disc.homes.clone(),
            })
        });
        let bodies: Vec<Body> = bodies.collect();
        self.physics.feel = Kind::Follow.feel();
        self.physics.step(&bodies, &room, touch.as_ref(), seconds);
    }

    /// How far a part is away from the place where it rests, because its disc is on its way.
    fn disc_way(&self, part: &Part) -> Point {
        let state = self.arrangement.disc_of(part);
        let state = state.map(|disc| self.physics.state(&disc));
        let state = state.unwrap_or_default();
        match part {
            Part::Home(_) | Part::Branch(..) => state.way,
            Part::Title(_) | Part::Add(_) | Part::App(_) => state.way_inside(),
        }
    }

    fn resting(&self, mut visible: Poses) -> Poses {
        for (part, pose) in &mut visible {
            pose.center -= self.disc_way(part);
        }
        visible
    }

    fn visible_poses(&self, time: f64) -> Poses {
        let parts = self.motion.parts();
        let poses = parts.filter_map(|part| Some((part.clone(), self.pose(part, time)?)));
        poses.collect()
    }

    /// A bubble that can be seen, maybe on its way out.
    pub fn shown(&self, place: &Place) -> Option<&Shown> {
        let mut bubbles = self.bubbles.iter();
        bubbles.find(|shown| shown.bubble.place == *place)
    }

    /// Where a part comes to rest.
    pub fn rest(&self, part: &Part) -> Option<Pose> {
        self.motion.end(part)
    }

    /// Where a part would be now if nobody touched it.
    pub fn calm_pose(&self, part: &Part, time: f64) -> Option<Pose> {
        self.motion.pose(part, time)
    }

    /// How far a part is away from there, because its disc moves or somebody carries it.
    fn way(&self, part: &Part, time: f64) -> Point {
        if let (Part::App(id), Some(carried)) = (part, &self.carried)
            && carried.load == Load::App(id.clone())
            && let Some(pose) = self.calm_pose(part, time)
        {
            return carried.middle - pose.center;
        }
        self.disc_way(part)
    }

    pub fn pose(&self, part: &Part, time: f64) -> Option<Pose> {
        let pose = self.calm_pose(part, time)?;
        Some(pose.moved(self.way(part, time)))
    }

    /// The area that belongs to an element.
    pub fn frame(&self, element: &Element, time: f64) -> Option<Rect> {
        self.frame_with(element, &|part| self.pose(&part, time))
    }

    /// The same if all parts are where `pose` says.
    pub fn frame_with(
        &self,
        element: &Element,
        pose: &impl Fn(Part) -> Option<Pose>,
    ) -> Option<Rect> {
        match element {
            Element::App(id) => {
                let cell = self.layout().scale().cell();
                let pose = pose(Part::App(id.clone()))?;
                Some(Rect::around(pose.center, cell.width, cell.height))
            }
            Element::Add(place) => Some(icon_frame(pose(Part::Add(place.clone()))?).expanded(6.0)),
            Element::Title(place) => {
                let pose = pose(Part::Title(place.clone()))?;
                let size = self.shown(place)?.title.size(pose.names);
                Some(Rect::around(pose.center, size.width + 8.0, size.height))
            }
            Element::Menu(place) => {
                place.collection()?;
                let title = self.frame_with(&Element::Title(place.clone()), pose)?;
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
        let content = self.content();
        let apps = content.apps.iter().map(|app| Element::App(app.id.clone()));
        let of_bubbles = |element: fn(Place) -> Element| {
            let bubbles = content.bubbles.iter();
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
        let bubbles = self.content().bubbles.iter().map(|bubble| &bubble.place);
        bubbles.filter_map(move |place| {
            let depth = self.cloud(place, time, 0.0, 0.0)?.depth(point);
            (depth > 0.0).then_some((place, depth))
        })
    }

    /// The shape of a bubble, without its colors.
    ///
    /// - `wobble`: the time for the motion of its outline, whose waves are as high as the user wants them
    /// - `swelling`: how much larger it is than usual
    pub fn cloud(&self, place: &Place, time: f64, wobble: f64, swelling: f64) -> Option<Cloud> {
        let seed = *self.seeds.get(place)?;
        let mut cloud = Cloud::new(seed);
        let home = self.disc(&Part::Home(place.clone()), time, swelling)?;
        cloud.add(home, self.waves(place, None, wobble));
        for (part, group) in self.motion.branches(place) {
            if let Some(shared) = self.disc(part, time, swelling / 2.0) {
                cloud.add(shared, self.waves(place, Some(group), wobble));
                cloud.connect(home, shared);
            }
        }
        if !cloud.is_stretched() {
            return Some(cloud);
        }
        // The ways to shared apps go behind everything that is not in this bubble.
        let own: Vec<u32> = self
            .motion
            .branches(place)
            .map(|(_, group)| group)
            .collect();
        let others = self.bubbles.iter().map(|shown| &shown.bubble.place);
        for other in others.filter(|other| *other != place) {
            let home = Part::Home(other.clone());
            let shared = self.motion.branches(other);
            let shared = shared.filter(|(_, group)| !own.contains(group));
            let shared = shared.map(|(part, group)| (part, Some(group)));
            for (part, group) in [(&home, None)].into_iter().chain(shared) {
                if let Some(disc) = self.disc(part, time, 0.0) {
                    cloud.cover(disc, || self.waves(other, group, wobble));
                }
            }
        }
        Some(cloud)
    }

    /// The light that each bubble should have now.
    pub fn lights(
        &self,
        pointer: Option<Point>,
        time: f64,
    ) -> impl Iterator<Item = (Place, Point)> {
        let places = self.bubbles.iter().map(|shown| &shown.bubble.place);
        places.filter_map(move |place| {
            let home = self.disc(&Part::Home(place.clone()), time, 0.0)?;
            Some((place.clone(), light_from(pointer, home)))
        })
    }

    /// The home of a bubble, or the disc with apps that it shares.
    fn disc(&self, part: &Part, time: f64, swelling: f64) -> Option<Disc> {
        let pose = self.pose(part, time).filter(|pose| pose.size > 0.0)?;
        Some(Disc {
            center: pose.center,
            radius: pose.size + swelling,
        })
    }

    /// The waves around the home of a bubble, or around the apps of a group that it shares.
    fn waves(&self, place: &Place, group: Option<u32>, time: f64) -> Waves {
        let seed = self.seeds.get(place).copied().unwrap_or_default();
        let (seed, disc) = match group {
            Some(group) => (seed * 7.0 + f64::from(group), DiscId::Shared(group)),
            None => (seed, DiscId::Home(place.clone())),
        };
        let state = self.physics.state(&disc);
        Waves::new(seed, time, Kind::Wave.strength(), &state)
    }
}

/// The icon of an app or an add button, without its name.
pub fn icon_frame(pose: Pose) -> Rect {
    Rect::around(pose.center, pose.size, pose.size).moved(0.0, -NAME_SHIFT * pose.names)
}

#[cfg(test)]
#[path = "scene_tests.rs"]
pub mod tests;
