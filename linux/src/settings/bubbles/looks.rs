//! What a moment looks like, apart from where everything is.
use super::cloud::Cloud;
use super::content::Place;
use super::geometry::Point;
use super::motion::Part;
use super::pointer::Pointer;
use super::scene::{Element, Scene};
use crate::settings::soft_values::SoftValues;

pub struct Looks {
    /// The time for the motion of the outlines.
    pub wobble: f64,
    /// How much each bubble stands out.
    emphasis: SoftValues<Place>,
    /// How much each bubble makes room for a dragged app.
    swelling: SoftValues<Place>,
    /// How much larger each icon is than usual.
    growth: SoftValues<String>,
    /// How much the outlines come closer to the pointer.
    pull: SoftValues<()>,
    pointer: Point,
}

/// How much larger an icon gets at most.
pub const LARGEST_GROWTH: f64 = 0.15;

impl Default for Looks {
    fn default() -> Self {
        Self {
            wobble: 3.0,
            emphasis: SoftValues::default(),
            swelling: SoftValues::default(),
            growth: SoftValues::default(),
            pull: SoftValues::default(),
            pointer: Point::default(),
        }
    }
}

impl Looks {
    /// Follows what the pointer does. The chosen bubble stands out, and an app with open options is a bit
    /// larger.
    pub fn follow(&mut self, pointer: &Pointer, chosen: Option<&Place>, open: Option<&str>) {
        let receivers = pointer.receivers();
        let dragged = pointer.dragged_app();
        let swelling = receivers.iter().filter(|_| dragged.is_some());
        self.swelling.goals = swelling.map(|place| (place.clone(), 7.0)).collect();

        let mut emphasis = std::collections::BTreeMap::new();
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
        emphasis.extend(receivers.into_iter().map(|place| (place, 1.0)));
        self.emphasis.goals = emphasis;

        let grown = dragged.map(|app| app.id.as_str()).or(open).or(pointed_app);
        let growth = if pointer.is_dragging() { 0.14 } else { 0.08 };
        self.growth.goals = grown
            .map(|id| (id.to_owned(), growth))
            .into_iter()
            .collect();
        let near = pointer.position().filter(|_| !pointer.is_dragging());
        self.pull.goals = near.map(|_| ((), 9.0)).into_iter().collect();
        self.pointer = pointer.position().unwrap_or(self.pointer);
    }

    /// Without `seconds`, everything looks at once like it should.
    pub fn step(&mut self, seconds: Option<f64>) {
        self.emphasis.step(seconds);
        self.swelling.step(seconds);
        self.growth.step(seconds);
        self.pull.step(seconds);
    }

    pub fn is_moving(&self) -> bool {
        self.emphasis.is_moving()
            || self.swelling.is_moving()
            || self.growth.is_moving()
            || self.pull.is_moving()
    }

    pub fn growth(&self, app: &String) -> f64 {
        self.growth.get(app)
    }

    /// The bubbles in their colors, also those that are on their way out.
    pub fn clouds(&self, scene: &Scene, time: f64, dark: bool) -> Vec<Cloud> {
        let bubbles = scene.bubbles.iter().map(|shown| &shown.bubble);
        let clouds = bubbles.filter_map(|bubble| {
            let place = &bubble.place;
            let opacity = scene.motion.pose(&Part::Home(place.clone()), time)?.opacity as f32;
            let mut cloud = scene.cloud(place, time, self.wobble, self.swelling.get(place))?;
            let (inside, rim) = strength(self.emphasis.get(place) as f32, dark);
            cloud.color = bubble.color.parts();
            cloud.strength = inside * opacity;
            cloud.rim = rim * opacity;
            cloud.pointer = self.pointer;
            cloud.pull = self.pull.get(&()) as f32;
            Some(cloud)
        });
        clouds.collect()
    }
}

/// How visible the inside and the outline of a bubble are.
fn strength(emphasis: f32, dark: bool) -> (f32, f32) {
    if dark {
        (0.20 + 0.13 * emphasis, 0.18 + 0.26 * emphasis)
    } else {
        (0.15 + 0.12 * emphasis, 0.16 + 0.28 * emphasis)
    }
}

#[cfg(test)]
mod tests {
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
        pointer.move_to(middle(Element::Title(study())), &ground);
        assert_eq!(follow(&mut looks, &pointer), [0.65, 0.25]);
        assert_eq!(looks.pull.get(&()), 9.0);

        // A bubble makes room for an app that somebody holds over it.
        pointer.press(middle(Element::App("notes".to_owned())), 1, &ground);
        pointer.drag_to(middle(Element::Title(study())), false, &ground);
        assert_eq!(follow(&mut looks, &pointer), [0.65, 1.0]);
        assert_eq!(looks.swelling.get(&study()), 7.0);
        assert!(looks.growth(&"notes".to_owned()) > 0.1);
        assert!(looks.growth(&"notes".to_owned()) < LARGEST_GROWTH);
        assert_eq!(looks.pull.get(&()), 0.0);

        let clouds = looks.clouds(&scene, 0.0, true);
        assert_eq!(clouds.len(), 3);
        assert!(clouds[1].strength > clouds[0].strength);
        assert!(clouds[0].strength > clouds[2].strength);
    }
}
