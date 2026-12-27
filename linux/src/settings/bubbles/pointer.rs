//! What the pointer does with the bubbles: it points at something, clicks it, or drags an app or a
//! bubble.
use super::content::{App, Content, Place, Places};
use super::drop::{Drop, Target, hint};
use super::geometry::{Point, Rect};
use super::scene::{Element, Scene};

/// A click may move this far.
const CLICK_WAY: f64 = 3.0;
/// A button takes an app that is this close.
const REACH: f64 = 8.0;

/// The buttons below the bubbles. Both also take an app that somebody drops on them.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Bar {
    pub new: Rect,
    pub hidden: Rect,
}

/// The page as the pointer finds it.
pub struct Ground<'a> {
    pub scene: &'a Scene,
    pub bar: Bar,
    pub time: f64,
}

impl Ground<'_> {
    fn target(&self, point: Point) -> Target {
        if self.bar.new.expanded(REACH).contains(point) {
            return Target::NewCollection;
        }
        let is_hidden = self.bar.hidden.expanded(REACH).contains(point);
        Target::Bubbles(if is_hidden {
            Places::from([Place::Hidden])
        } else {
            self.scene.bubbles_at(point, self.time)
        })
    }

    /// The other collection under the pointer. Only collections have an order.
    fn other_collection(&self, place: &Place, point: Point) -> Places {
        let mut others = self.scene.bubbles_at(point, self.time);
        others.retain(|other| other != place && other.collection().is_some());
        let others = others.into_iter().filter(|_| place.collection().is_some());
        others.take(1).collect()
    }
}

enum Drag {
    App(App),
    Bubble(Place),
}

/// What somebody wants who lets go.
#[derive(Debug, PartialEq)]
pub enum Act {
    Click(Option<Element>),
    Drop {
        app: String,
        target: Target,
        keeps: bool,
    },
    /// Puts a collection at the place of another one.
    Move {
        collection: String,
        onto: String,
    },
}

#[derive(Default)]
pub struct Pointer {
    /// Nothing while the pointer is somewhere else.
    position: Option<Point>,
    pointed_at: Option<Element>,
    pressed: Option<(Option<Element>, Point)>,
    drag: Option<Drag>,
    keeps: bool,
    target: Target,
}

impl Pointer {
    pub fn position(&self) -> Option<Point> {
        self.position
    }

    pub fn pointed_at(&self) -> Option<&Element> {
        self.pointed_at.as_ref()
    }

    pub fn is_pressed(&self) -> bool {
        self.pressed.is_some()
    }

    pub fn is_dragging(&self) -> bool {
        self.drag.is_some()
    }

    pub fn dragged_app(&self) -> Option<&App> {
        match &self.drag {
            Some(Drag::App(app)) => Some(app),
            _ => None,
        }
    }

    /// What would happen to the dragged app right now.
    pub fn drop(&self) -> Option<Drop<'_>> {
        self.dragged_app().map(|app| Drop {
            app,
            target: &self.target,
            keeps: self.keeps,
        })
    }

    /// The bubbles that would take what is being dragged.
    pub fn receivers(&self) -> Places {
        match &self.target {
            Target::Bubbles(places) if self.is_dragging() => places.clone(),
            _ => Places::new(),
        }
    }

    /// What the page says about all this.
    pub fn explanation(&self, content: &Content) -> Option<String> {
        match (&self.drag, &self.target) {
            (None, _) => hint(self.pointed_at.as_ref()?, content),
            (Some(Drag::App(_)), _) => Some(self.drop()?.explanation(content)),
            (Some(Drag::Bubble(_)), Target::Bubbles(places)) => {
                let bubble = content.bubble(places.first()?)?;
                Some(format!("Takes the place of {}.", bubble.name))
            }
            _ => None,
        }
    }

    pub fn move_to(&mut self, point: Point, ground: &Ground) {
        self.position = Some(point);
        self.pointed_at = ground.scene.element(point, ground.time);
    }

    pub fn leave(&mut self) {
        if !self.is_dragging() {
            self.position = None;
            self.pointed_at = None;
        }
    }

    /// The collection that gets a new name, because somebody has clicked its name twice.
    pub fn press(&mut self, point: Point, clicks: usize, ground: &Ground) -> Option<String> {
        self.move_to(point, ground);
        self.pressed = Some((self.pointed_at.clone(), point));
        match &self.pointed_at {
            Some(Element::Title(Place::Collection(id))) if clicks == 2 => {
                self.pressed = None;
                Some(id.clone())
            }
            _ => None,
        }
    }

    /// What follows the pointer now, and how far.
    pub fn drag_to(
        &mut self,
        point: Point,
        keeps: bool,
        ground: &Ground,
    ) -> Option<(Element, Point)> {
        let (element, start) = self.pressed.clone()?;
        if self.drag.is_none() {
            if point.distance(start) <= CLICK_WAY {
                return None;
            }
            self.pointed_at = None;
            self.drag = match &element {
                Some(Element::App(id)) => ground.scene.content.app(id).cloned().map(Drag::App),
                Some(Element::Title(place) | Element::Bubble(place)) => {
                    Some(Drag::Bubble(place.clone()))
                }
                Some(Element::Add(_) | Element::Menu(_)) | None => None,
            };
            if self.drag.is_none() {
                self.pressed = None;
                return None;
            }
        }
        self.position = Some(point);
        self.follow(point, keeps, ground);
        element.map(|element| (element, Point::new(point.x - start.x, point.y - start.y)))
    }

    /// Whether the app also stays where it was. A key can change that during a drag.
    pub fn keep(&mut self, keeps: bool, ground: &Ground) {
        if let Some(point) = self.position.filter(|_| self.is_dragging()) {
            self.follow(point, keeps, ground);
        }
    }

    fn follow(&mut self, point: Point, keeps: bool, ground: &Ground) {
        self.keeps = keeps;
        self.target = match &self.drag {
            Some(Drag::Bubble(place)) => Target::Bubbles(ground.other_collection(place, point)),
            _ => ground.target(point),
        };
    }

    pub fn release(&mut self, point: Point, keeps: bool, ground: &Ground) -> Option<Act> {
        self.keep(keeps, ground);
        let (drag, pressed) = (self.drag.take(), self.pressed.take());
        let target = std::mem::take(&mut self.target);
        self.move_to(point, ground);
        match drag {
            None => {
                let (element, _) = pressed?;
                (element == self.pointed_at).then_some(Act::Click(element))
            }
            Some(Drag::App(app)) => Some(Act::Drop {
                app: app.id,
                target,
                keeps,
            }),
            Some(Drag::Bubble(place)) => {
                let Target::Bubbles(places) = target else {
                    return None;
                };
                Some(Act::Move {
                    collection: place.collection()?.to_owned(),
                    onto: places.first()?.collection()?.to_owned(),
                })
            }
        }
    }

    /// Everything stays as it was before the drag.
    pub fn cancel(&mut self) {
        self.drag = None;
        self.pressed = None;
        self.target = Target::default();
    }
}

#[cfg(test)]
mod tests {
    use super::super::scene::tests::{content, show, study, work};
    use super::*;

    fn scene() -> Scene {
        let mut scene = Scene::default();
        show(&mut scene, content(), None);
        scene
    }

    fn ground(scene: &Scene) -> Ground<'_> {
        Ground {
            scene,
            bar: Bar {
                new: Rect::new(16.0, 400.0, 130.0, 24.0),
                hidden: Rect::new(700.0, 400.0, 90.0, 24.0),
            },
            time: 0.0,
        }
    }

    fn middle(scene: &Scene, element: &Element) -> Point {
        scene.frame(element, 0.0).unwrap().center()
    }

    fn app(id: &str) -> Element {
        Element::App(id.to_owned())
    }

    #[test]
    fn a_click_hardly_moves() {
        let scene = scene();
        let ground = ground(&scene);
        let mut pointer = Pointer::default();
        let notes = middle(&scene, &app("notes"));
        pointer.press(notes, 1, &ground);
        assert_eq!(pointer.drag_to(notes.moved(2.0, 0.0), false, &ground), None);
        let act = pointer.release(notes.moved(2.0, 0.0), false, &ground);
        assert_eq!(act, Some(Act::Click(Some(app("notes")))));
        // Two clicks on a name change it. The second one means nothing else.
        let title = middle(&scene, &Element::Title(work()));
        assert_eq!(pointer.press(title, 2, &ground).as_deref(), Some("work"));
        assert_eq!(pointer.release(title, false, &ground), None);
        // Quick Access keeps its name.
        let title = middle(&scene, &Element::Title(Place::Quick));
        assert_eq!(pointer.press(title, 2, &ground), None);
    }

    #[test]
    fn an_app_goes_where_somebody_drops_it() {
        let scene = scene();
        let ground = ground(&scene);
        let mut pointer = Pointer::default();
        let mut drag = |from: &str, to: Point, keeps: bool| {
            pointer.press(middle(&scene, &app(from)), 1, &ground);
            let moved = pointer.drag_to(to, false, &ground);
            assert!(moved.is_some() && pointer.dragged_app().is_some());
            pointer.keep(keeps, &ground);
            let said = pointer.explanation(&scene.content);
            let act = pointer.release(to, keeps, &ground);
            assert!(!pointer.is_dragging() && pointer.receivers().is_empty());
            (act.unwrap(), said.unwrap())
        };
        let drop = |app: &str, target: Target, keeps: bool| Act::Drop {
            app: app.to_owned(),
            target,
            keeps,
        };
        let quick = middle(&scene, &app("notes"));
        assert_eq!(
            drag("editor", quick, true),
            (
                drop(
                    "editor",
                    Target::Bubbles(Places::from([Place::Quick])),
                    true
                ),
                "Editor is then in Work and Quick Access.".to_owned()
            )
        );
        let shared = middle(&scene, &app("mail"));
        let both = Target::Bubbles(Places::from([work(), study()]));
        assert_eq!(drag("notes", shared, false).0, drop("notes", both, false));
        // The buttons take apps too.
        let (act, said) = drag("notes", Point::new(20.0, 396.0), false);
        assert_eq!(act, drop("notes", Target::NewCollection, false));
        assert_eq!(said, "Makes a new collection with Notes.");
        let hidden = Target::Bubbles(Places::from([Place::Hidden]));
        let (act, _) = drag("notes", Point::new(720.0, 410.0), false);
        assert_eq!(act, drop("notes", hidden, false));
    }

    #[test]
    fn a_collection_takes_the_place_of_another_one() {
        let scene = scene();
        let ground = ground(&scene);
        let mut pointer = Pointer::default();
        let title = |place: Place| middle(&scene, &Element::Title(place));
        pointer.press(title(work()), 1, &ground);
        pointer.drag_to(title(study()), false, &ground);
        assert_eq!(pointer.receivers(), Places::from([study()]));
        assert_eq!(
            pointer.explanation(&scene.content).as_deref(),
            Some("Takes the place of Study.")
        );
        let act = pointer.release(title(study()), false, &ground);
        let expected = Act::Move {
            collection: "work".to_owned(),
            onto: "study".to_owned(),
        };
        assert_eq!(act, Some(expected));
        // Quick Access has no place among them, and a key ends every drag.
        pointer.press(title(Place::Quick), 1, &ground);
        pointer.drag_to(title(work()), false, &ground);
        assert_eq!(pointer.release(title(work()), false, &ground), None);
        pointer.press(title(work()), 1, &ground);
        pointer.drag_to(title(study()), false, &ground);
        pointer.cancel();
        assert_eq!(pointer.release(title(study()), false, &ground), None);
    }
}
