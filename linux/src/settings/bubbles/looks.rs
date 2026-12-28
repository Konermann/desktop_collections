//! What a moment looks like, apart from where everything is.
use super::cloud::{Cloud, Light};
use super::content::Place;
use super::geometry::Point;
use super::motion::Part;
use super::pointer::Pointer;
use super::scene::{Element, Scene};
use crate::motion::{Kind, Soft};
use crate::settings::soft_values::SoftValues;
use std::collections::BTreeMap;

/// What the pointer attracts.
#[derive(Clone, Copy, PartialEq, Eq, PartialOrd, Ord)]
enum Attraction {
    Light,
    Outlines,
}

pub struct Looks {
    /// The time for the motion of the outlines.
    pub wobble: f64,
    /// How much each bubble stands out.
    emphasis: SoftValues<Place>,
    /// How much each bubble makes room for a dragged app.
    swelling: SoftValues<Place>,
    /// How much larger each icon is than usual.
    growth: SoftValues<String>,
    attraction: SoftValues<Attraction>,
    /// Where the light and the outlines think that the pointer is. They come after it.
    pointer: Soft<Point>,
    pointer_goal: Point,
}

/// How much larger an icon is while somebody carries it, and below the pointer.
pub const LARGEST_GROWTH: f64 = 0.10;
const GROWTH: f64 = 0.05;
/// How far the outlines come closer to the pointer.
const PULL: f64 = 4.0;

impl Default for Looks {
    fn default() -> Self {
        Self {
            wobble: 3.0,
            emphasis: SoftValues::default(),
            swelling: SoftValues::default(),
            growth: SoftValues::default(),
            attraction: SoftValues::default(),
            pointer: Soft::default(),
            pointer_goal: Point::default(),
        }
    }
}

impl Looks {
    /// Follows what the pointer does. The chosen bubble stands out, and an app with open options is a bit
    /// larger.
    pub fn follow(&mut self, pointer: &Pointer, chosen: Option<&Place>, open: Option<&str>) {
        let receivers = pointer.receivers();
        let swelling = receivers.iter().map(|place| (place.clone(), 7.0));
        self.swelling.goals = swelling.collect();

        let mut emphasis = BTreeMap::new();
        emphasis.extend(chosen.map(|place| (place.clone(), 0.65)));
        let pointed_app = match pointer.pointed_at() {
            Some(
                Element::Bubble(place)
                | Element::Title(place)
                | Element::Menu(place)
                | Element::Add(place),
            ) => {
                *emphasis.entry(place.clone()).or_default() += 0.25;
                None
            }
            Some(Element::App(id)) => Some(id.as_str()),
            None => None,
        };
        let lit = receivers
            .into_iter()
            .chain(pointer.dragged_bubble().cloned());
        emphasis.extend(lit.map(|place| (place, 1.0)));
        self.emphasis.goals = emphasis;

        let dragged = pointer.dragged_app().map(|app| app.id.as_str());
        let grown = dragged.or(open).or(pointed_app);
        let growth = if pointer.is_dragging() {
            LARGEST_GROWTH
        } else {
            GROWTH
        };
        self.growth.goals = grown
            .map(|id| (id.to_owned(), growth))
            .into_iter()
            .collect();

        let attracted: &[Attraction] = match (pointer.position(), pointer.is_dragging()) {
            (None, _) => &[],
            (Some(_), true) => &[Attraction::Light],
            (Some(_), false) => &[Attraction::Light, Attraction::Outlines],
        };
        self.attraction.goals = attracted.iter().map(|what| (*what, 1.0)).collect();
        if let Some(place) = pointer.position() {
            // One that was gone starts at its new place.
            if self.attraction.get(&Attraction::Light) == 0.0 {
                self.pointer = Soft::new(place);
            }
            self.pointer_goal = place;
        }
    }

    /// Without `seconds`, everything looks at once like it should.
    pub fn step(&mut self, seconds: Option<f64>) {
        let time = Kind::Highlight.time();
        self.emphasis.step(seconds, |_| time);
        self.swelling.step(seconds, |_| time);
        self.growth.step(seconds, |_| time);
        let time = Kind::Shine.time();
        self.attraction.step(seconds, |_| time);
        if let Some(seconds) = seconds {
            self.pointer.approach(self.pointer_goal, time, seconds, 0.3);
        } else {
            self.pointer = Soft::new(self.pointer_goal);
        }
    }

    pub fn is_moving(&self) -> bool {
        self.emphasis.is_moving()
            || self.swelling.is_moving()
            || self.growth.is_moving()
            || self.attraction.is_moving()
            || self.pointer != Soft::new(self.pointer_goal)
    }

    pub fn growth(&self, app: &String) -> f64 {
        self.growth.get(app)
    }

    pub fn light(&self, is_dark: bool) -> Light {
        Light {
            is_dark,
            pointer: self.pointer.value,
            share: self.attraction.get(&Attraction::Light),
            pull: self.attraction.get(&Attraction::Outlines) * PULL * Kind::Follow.strength(),
            shine: Kind::Shine.strength(),
            time: self.wobble,
        }
    }

    /// The bubbles in their colors, also those that are on their way out.
    pub fn clouds(&self, scene: &Scene, time: f64) -> Vec<Cloud> {
        let bubbles = scene.bubbles.iter().map(|shown| &shown.bubble);
        let clouds = bubbles.filter_map(|bubble| {
            let place = &bubble.place;
            let opacity = scene.pose(&Part::Home(place.clone()), time)?.opacity;
            if opacity <= 0.0 {
                return None;
            }
            let mut cloud = scene.cloud(place, time, self.wobble, self.swelling.get(place))?;
            cloud.color = bubble.color;
            cloud.opacity = opacity;
            cloud.emphasis = self.emphasis.get(place);
            Some(cloud)
        });
        clouds.collect()
    }
}

#[cfg(test)]
mod tests {
    use super::super::geometry::Size;
    use super::super::pointer::{Bar, Ground};
    use super::super::scene::tests::{content, show, study, work};
    use super::*;

    #[test]
    fn what_matters_stands_out() {
        let mut scene = Scene::default();
        show(&mut scene, content(), None);
        let ground = Ground {
            scene: &scene,
            bar: Bar::default(),
            size: Size::new(840.0, 440.0),
            time: 0.0,
        };
        let middle = |element: Element| scene.frame(&element, 0.0).unwrap().center();
        let mut pointer = Pointer::default();
        let mut looks = Looks::default();
        let follow = |looks: &mut Looks, pointer: &Pointer| {
            looks.follow(pointer, Some(&work()), None);
            looks.step(None);
            [work(), study()].map(|place| looks.emphasis.get(&place))
        };
        assert_eq!(follow(&mut looks, &pointer), [0.65, 0.0]);
        assert_eq!(looks.light(true).share, 0.0);
        pointer.move_to(middle(Element::Title(study())), &ground);
        assert_eq!(follow(&mut looks, &pointer), [0.65, 0.25]);
        let light = looks.light(true);
        assert_eq!((light.share, light.pull), (1.0, PULL));

        // A bubble makes room for an app that somebody holds over it.
        pointer.press(middle(Element::App("notes".to_owned())), 1, &ground);
        pointer.drag_to(middle(Element::Title(study())), false, &ground);
        assert_eq!(follow(&mut looks, &pointer), [0.65, 1.0]);
        assert_eq!(looks.swelling.get(&study()), 7.0);
        assert_eq!(looks.growth(&"notes".to_owned()), LARGEST_GROWTH);
        // The outlines stay where they are, so that it is clear where the app goes.
        let light = looks.light(true);
        assert_eq!((light.share, light.pull), (1.0, 0.0));

        let clouds = looks.clouds(&scene, 0.0);
        let emphasis: Vec<f64> = clouds.iter().map(|cloud| cloud.emphasis).collect();
        assert_eq!(emphasis, [0.65, 1.0, 0.0, 0.0]);

        // A bubble stands out while somebody carries it, but nothing gets larger.
        pointer.cancel();
        pointer.press(middle(Element::Title(study())), 1, &ground);
        pointer.drag_to(middle(Element::Title(work())), false, &ground);
        assert_eq!(follow(&mut looks, &pointer), [0.65, 1.0]);
        assert_eq!(looks.swelling.get(&work()), 0.0);
    }

    #[test]
    fn the_light_comes_after_the_pointer() {
        let mut scene = Scene::default();
        show(&mut scene, content(), None);
        let ground = Ground {
            scene: &scene,
            bar: Bar::default(),
            size: Size::new(840.0, 440.0),
            time: 0.0,
        };
        let mut pointer = Pointer::default();
        let mut looks = Looks::default();
        let mut go = |x: f64, seconds: f64| {
            pointer.move_to(Point::new(x, 200.0), &ground);
            looks.follow(&pointer, None, None);
            looks.step(Some(seconds));
            (looks.light(true).pointer.x, looks.is_moving())
        };
        // It appears where the pointer is, and never flies there from somewhere else.
        assert_eq!(go(100.0, 0.1), (100.0, true));
        let (soon, _) = go(300.0, 0.1);
        assert!(soon > 100.0 && soon < 200.0, "{soon}");
        assert_eq!(go(300.0, 2.0), (300.0, false));
    }
}
