//! Where every part of the bubbles rests, and which parts move together.
use super::content::{Bubble, Content, Place};
use super::geometry::{Point, Rect, Size};
use super::layout::{self, Layout};
use super::motion::{Part, Pose, Poses};
use super::physics::DiscId;
use super::solver::Area;
use std::collections::{BTreeMap, BTreeSet};

/// Shared apps get a bit more room than they need, so that the overlap is easy to see.
const SHARED_MARGIN: f64 = 6.0;
pub const ADD_BUTTON: f64 = 26.0;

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

/// How somebody has arranged the bubbles, as parts of the area. It looks the same if the area has another
/// size.
#[derive(Clone, Debug, Default, PartialEq)]
pub struct ChosenPlaces {
    pub middles: BTreeMap<Place, Point>,
    /// How large an app is with the space around it.
    pub app_size: f64,
}

impl ChosenPlaces {
    pub fn is_empty(&self) -> bool {
        self.middles.is_empty()
    }

    /// As the settings keep them, so that nothing moves when they come back.
    pub fn saved(self) -> Self {
        let rounded = |part: f64| (part * 100_000.0).round() / 100_000.0;
        let middles = self.middles.into_iter();
        let middles =
            middles.map(|(place, Point { x, y })| (place, Point::new(rounded(x), rounded(y))));
        Self {
            middles: middles.collect(),
            app_size: rounded(self.app_size),
        }
    }
}

/// Where the bubbles have to fit in.
pub struct Space<'a> {
    pub area: Rect,
    /// Parts of the area that are not free.
    pub obstacles: &'a [Rect],
    pub places: &'a ChosenPlaces,
}

/// Something that moves on its own.
pub struct Disc {
    pub id: DiscId,
    /// The part whose place is also the place of the disc.
    pub part: Part,
    /// The homes that a shared disc touches, as positions in the list of all discs.
    pub homes: Vec<usize>,
}

/// How the app has arranged the bubbles itself.
#[derive(Default)]
struct Automatic {
    order: Vec<Place>,
    places: ChosenPlaces,
    layout: Layout,
}

#[derive(Default)]
pub struct Arrangement {
    pub content: Content,
    pub layout: Layout,
    pub area: Rect,
    pub poses: Poses,
    /// First all homes, then all shared discs.
    pub discs: Vec<Disc>,
    disc_of_app: BTreeMap<String, DiscId>,
    groups: Vec<(u32, BTreeSet<String>)>,
    last_group: u32,
    /// The bubbles go back there after somebody has moved them.
    automatic: Automatic,
}

impl Arrangement {
    /// Takes over new contents, with one title for each bubble.
    pub fn show(&mut self, new: Content, titles: &[Title], space: &Space) {
        let Space {
            area,
            obstacles,
            places,
        } = *space;
        let obstacles = obstacles.iter();
        let bubbles = bubbles(&new, titles);
        let free = Area {
            size: Size::new(area.width, area.height),
            obstacles: obstacles.map(|rect| rect.moved(-area.x, -area.y)).collect(),
        };
        let is_automatic = places.is_empty();
        let layout = if is_automatic && self.automatic.layout.is_made_for(&bubbles, &free) {
            self.automatic.layout.clone()
        } else {
            let app_size = (!is_automatic).then(|| places.app_size * side(area));
            let starts = self.starts(&new, places, area);
            Layout::new(&bubbles, &free, &starts, app_size)
        };
        self.content = new;
        self.area = area;
        self.take(layout);
        if is_automatic {
            let bubbles = self.content.bubbles.iter();
            self.automatic = Automatic {
                order: bubbles.map(|bubble| bubble.place.clone()).collect(),
                places: self.places(),
                layout: self.layout.clone(),
            };
        }
    }

    /// Where the bubbles start before they make room for each other, seen from the corner of the area.
    fn starts(&self, new: &Content, places: &ChosenPlaces, area: Rect) -> Vec<Option<Point>> {
        let in_area = |place: &Point| Point::new(place.x * area.width, place.y * area.height);
        let bubbles = new.bubbles.iter().map(|bubble| &bubble.place);
        if !places.is_empty() {
            let homes = self.places().middles;
            let start = |place: &Place| places.middles.get(place).or_else(|| homes.get(place));
            return bubbles.map(|place| start(place).map(in_area)).collect();
        }
        // As long as nobody has arranged them, they are in the order of the collections, and swap places
        // with it.
        let homes = &self.automatic.places.middles;
        let old = self.automatic.order.iter();
        let mut next = old.filter(|place| new.bubble(place).is_some());
        let start = |place: &Place| homes.contains_key(place).then(|| homes.get(next.next()?))?;
        bubbles.map(start).map(|start| start.map(in_area)).collect()
    }

    /// Where all bubbles are now.
    pub fn places(&self) -> ChosenPlaces {
        let homes = self.content.bubbles.iter().zip(&self.layout.homes);
        let middles = homes.map(|(bubble, home)| {
            let Point { x, y } = home.center;
            let middle = Point::new(x / self.area.width, y / self.area.height);
            (bubble.place.clone(), middle)
        });
        ChosenPlaces {
            middles: middles.collect(),
            app_size: self.layout.scale().app_size() / side(self.area).max(1.0),
        }
    }

    /// The same apps, but in other places.
    pub fn take(&mut self, layout: Layout) {
        self.layout = layout;
        let groups = self.next_group_numbers();
        let scale = self.layout.scale();
        let visible = |on: bool| f64::from(u8::from(on));
        let names = visible(scale.shows_names);
        let in_area = |point: Point| point.moved(self.area.x, self.area.y);
        let mut poses = Poses::new();
        let mut discs = Vec::new();
        for (index, Bubble { place, .. }) in self.content.bubbles.iter().enumerate() {
            let home = self.layout.homes[index];
            let part = Part::Home(place.clone());
            poses.insert(part.clone(), Pose::new(in_area(home.center), home.radius));
            discs.push(Disc {
                id: DiscId::Home(place.clone()),
                part,
                homes: Vec::new(),
            });
            let title = Pose {
                names: visible(scale.shows_notes()),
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
        let mut disc_of_app = BTreeMap::new();
        for (&index, &center) in &self.layout.apps {
            let app = &self.content.apps[index];
            let pose = Pose {
                names,
                ..Pose::new(in_area(center), scale.icon)
            };
            poses.insert(Part::App(app.id.clone()), pose);
            if let Some(place) = app.places.first() {
                disc_of_app.insert(app.id.clone(), DiscId::Home(place.clone()));
            }
        }
        for (group, number) in self.layout.groups.iter().zip(groups) {
            let place = |index: usize| self.content.bubbles[index].place.clone();
            let radius = group.disc.radius + SHARED_MARGIN;
            for &index in &group.bubbles {
                let pose = Pose::new(in_area(group.disc.center), radius);
                poses.insert(Part::Branch(place(index), number), pose);
            }
            discs.push(Disc {
                id: DiscId::Shared(number),
                part: Part::Branch(place(group.bubbles[0]), number),
                homes: group.bubbles.clone(),
            });
            for &index in &group.apps {
                let app = self.content.apps[index].id.clone();
                disc_of_app.insert(app, DiscId::Shared(number));
            }
        }
        self.poses = poses;
        self.discs = discs;
        self.disc_of_app = disc_of_app;
    }

    /// A group is still the same one if it has kept an app, so that its part of a cloud does not jump.
    fn next_group_numbers(&mut self) -> Vec<u32> {
        let mut free = std::mem::take(&mut self.groups);
        for group in &self.layout.groups {
            let apps = group.apps.iter();
            let apps = apps.map(|&app| self.content.apps[app].id.clone());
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

    /// The disc that a part moves along with.
    pub fn disc_of(&self, part: &Part) -> Option<DiscId> {
        match part {
            Part::Home(place) | Part::Title(place) | Part::Add(place) => {
                Some(DiscId::Home(place.clone()))
            }
            Part::Branch(_, group) => Some(DiscId::Shared(*group)),
            Part::App(id) => self.disc_of_app.get(id).cloned(),
        }
    }
}

/// The side of a square that is as large as an area.
fn side(area: Rect) -> f64 {
    (area.width * area.height).sqrt()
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
