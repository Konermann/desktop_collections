//! The page with the bubbles between two drawings of it.
//!
//! The page draws each piece once: in its full size, and at the place where it rests. The [`Stage`] knows
//! what each of them looks like right now, and the effects of the window bring it there. That way, nobody
//! has to draw the page again while bubbles move or follow the pointer.
use super::arrangement::ADD_BUTTON;
use super::cloud::{SHADER, numbers};
use super::content::Place;
use super::drawing::{LABEL_HEIGHT, NAME_HEIGHT, NOTE_HEIGHT};
use super::geometry::{Point, Rect, Size};
use super::looks::Looks;
use super::motion::{Part, Pose};
use super::pointer::{Bar, Ground, Pointer};
use super::scene::{Element, Scene, icon_frame};
use crate::motion::Kind;
use crate::settings::lively::{Floating, Way};
use std::time::Instant;

/// After a pause, nothing should jump.
const LONGEST_STEP: f64 = 0.1;
/// The first step after a rest is as long as one picture.
const FIRST_STEP: f64 = 1.0 / 60.0;

/// Something in the picture that goes its own way.
#[derive(Clone, Debug, PartialEq)]
pub enum Piece {
    Icon(String),
    /// The name of an app.
    Name(String),
    Title(Place),
    /// The line below a title.
    Note(Place),
    Add(Place),
    /// Something around an element, like the ring that shows where the keyboard is.
    Around(Element),
    /// What will happen to the dragged app, in words that need this much space.
    Label(Size),
}

/// What a piece looks like in a moment.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Look {
    pub middle: Point,
    /// How large it is. Only a comparison with another moment has a meaning.
    size: f64,
    opacity: f64,
}

/// All pieces of a page in the order of their marks, and where it has drawn them.
pub type Drawn = Vec<(Piece, Look)>;

impl Look {
    fn new(middle: Point) -> Self {
        Self {
            middle,
            size: 1.0,
            opacity: 1.0,
        }
    }
}

/// What has to happen after a step.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Next {
    /// Something still moves, apart from the outlines.
    pub goes_on: bool,
    /// The page has to draw itself again.
    pub draws: bool,
    /// Something else is under the pointer.
    pub points_elsewhere: bool,
}

pub struct Stage {
    pub scene: Scene,
    pub looks: Looks,
    pub pointer: Pointer,
    pub bar: Bar,
    /// The bubble that the small switcher shows, and the app whose options are open.
    pub chosen: Option<Place>,
    pub open: Option<String>,
    /// The size of the page.
    pub size: Size,
    pub is_dark: bool,
    pub drawn: Drawn,
    start: Instant,
    /// The moment that the next picture shows.
    time: f64,
    /// Whether the next picture differs from the last one.
    pub is_awake: bool,
    pub is_visible: bool,
    /// Whether something moved at the last step, apart from the outlines.
    goes_on: bool,
}

impl Default for Stage {
    fn default() -> Self {
        Self {
            scene: Scene::default(),
            looks: Looks::default(),
            pointer: Pointer::default(),
            bar: Bar::default(),
            chosen: None,
            open: None,
            size: Size::default(),
            is_dark: false,
            drawn: Vec::new(),
            start: Instant::now(),
            time: 0.0,
            is_awake: false,
            is_visible: false,
            goes_on: false,
        }
    }
}

impl Stage {
    pub fn now(&self) -> f64 {
        self.start.elapsed().as_secs_f64()
    }

    /// Lets the pointer do something with the page as the last picture shows it.
    pub fn point<T>(&mut self, act: impl FnOnce(&mut Pointer, &Ground) -> T) -> T {
        let ground = Ground {
            scene: &self.scene,
            bar: self.bar,
            size: self.size,
            time: self.time,
        };
        act(&mut self.pointer, &ground)
    }

    /// Everything goes on until this moment.
    ///
    /// - `is_animated`: if not, everything is at once as it should be
    /// - `has_waves`: whether the outlines move
    pub fn advance(&mut self, time: f64, is_animated: bool, has_waves: bool) -> Next {
        let was_changing = self.scene.is_changing(self.time);
        let was_moving = self.goes_on;
        let past = (time - self.time).clamp(0.0, LONGEST_STEP);
        self.time = time;
        if has_waves {
            self.looks.wobble += past * Kind::Wave.haste();
        }
        let (chosen, open) = (self.chosen.as_ref(), self.open.as_deref());
        self.looks.follow(&self.pointer, chosen, open);
        let place = self.pointer.position();
        if !is_animated {
            self.looks.shine(self.scene.lights(place, time));
            self.looks.step(None);
            return Next::default();
        }
        let seconds = if was_moving {
            past
        } else {
            past.min(FIRST_STEP)
        };
        self.scene.advance(time, seconds, place);
        self.looks.shine(self.scene.lights(place, time));
        self.looks.step(Some(seconds));
        let is_moving = self.scene.is_moving(time);
        let points_elsewhere = is_moving && self.point(Pointer::look_again);
        self.goes_on = is_moving || self.looks.is_moving() || self.pointer.is_dragging();
        let has_changed = was_changing && !self.scene.is_changing(time);
        let rests = was_moving && !self.goes_on;
        Next {
            goes_on: self.goes_on,
            draws: has_changed || rests && self.is_elsewhere(),
            points_elsewhere,
        }
    }

    /// Whether something rests at another place than on the page. A screen reader would look for it there.
    fn is_elsewhere(&self) -> bool {
        self.drawn.iter().any(|(piece, drawn)| {
            let rest = self.rest(piece);
            rest.is_none_or(|rest| rest.middle.distance(drawn.middle) > 0.1)
        })
    }

    // Pieces

    /// How the page draws a piece: as if nothing moved, and always in its full size. Nothing if nobody
    /// can see it, neither now nor later.
    pub fn rest(&self, piece: &Piece) -> Option<Look> {
        let look = self.look_with(piece, |part| self.scene.rest(&part))?;
        let is_visible = |look: Look| look.opacity > 0.0;
        if !is_visible(look) && !self.look(piece).is_some_and(is_visible) {
            return None;
        }
        let size = match piece {
            Piece::Icon(_) => self.scene.layout().scale().icon,
            Piece::Add(_) => ADD_BUTTON,
            _ => 1.0,
        };
        Some(Look { size, ..look })
    }

    /// What a piece looks like now.
    fn look(&self, piece: &Piece) -> Option<Look> {
        let look = self.look_with(piece, |part| self.scene.pose(&part, self.time))?;
        let dragged = self.pointer.dragged_app().map(|app| &app.id);
        Some(match piece {
            Piece::Icon(id) => Look {
                size: look.size * (1.0 + self.looks.growth(id)),
                ..look
            },
            // Only its icon follows the pointer, together with a label.
            Piece::Name(id) if dragged == Some(id) => Look {
                opacity: 0.0,
                ..look
            },
            _ => look,
        })
    }

    fn look_with(&self, piece: &Piece, pose: impl Fn(Part) -> Option<Pose>) -> Option<Look> {
        Some(match piece {
            Piece::Icon(id) => {
                let pose = pose(Part::App(id.clone()))?;
                Look {
                    middle: icon_frame(pose).center(),
                    size: pose.size,
                    opacity: pose.opacity,
                }
            }
            Piece::Name(id) => {
                let pose = pose(Part::App(id.clone()))?;
                let below = icon_frame(pose).bottom() + 2.0 + NOTE_HEIGHT / 2.0;
                Look {
                    middle: Point::new(pose.center.x, below),
                    size: 1.0,
                    opacity: pose.opacity * pose.names,
                }
            }
            Piece::Title(place) | Piece::Note(place) => {
                let pose = pose(Part::Title(place.clone()))?;
                let shown = self.scene.shown(place)?;
                let top = pose.center.y - shown.title.size(pose.names).height / 2.0;
                let (down, opacity) = if matches!(piece, Piece::Title(_)) {
                    (NAME_HEIGHT / 2.0, pose.opacity)
                } else {
                    let opacity = pose.opacity * pose.names;
                    (NAME_HEIGHT + NOTE_HEIGHT / 2.0, opacity)
                };
                Look {
                    middle: Point::new(pose.center.x, top + down),
                    size: 1.0,
                    opacity,
                }
            }
            Piece::Add(place) => {
                let pose = pose(Part::Add(place.clone()))?;
                Look {
                    middle: icon_frame(pose).center(),
                    size: pose.size,
                    opacity: pose.opacity,
                }
            }
            Piece::Around(element) => Look::new(self.scene.frame_with(element, &pose)?.center()),
            Piece::Label(size) => {
                let app = &self.pointer.dragged_app()?.id;
                let icon = icon_frame(pose(Part::App(app.clone()))?);
                // It stays on the page.
                let (width, height) = (size.width / 2.0, LABEL_HEIGHT / 2.0);
                let below = icon.bottom() + 5.0 + height;
                Look::new(Point::new(
                    icon.center().x.min(self.size.width - width).max(width),
                    below.min(self.size.height - height),
                ))
            }
        })
    }

    /// Where an element is as long as nobody touches it. That is where its options open.
    pub fn place_of(&self, element: &Element) -> Option<Rect> {
        let pose = |part: Part| self.scene.calm_pose(&part, self.time);
        match element {
            Element::App(id) => pose(Part::App(id.clone())).map(icon_frame),
            Element::Add(place) => pose(Part::Add(place.clone())).map(icon_frame),
            _ => self.scene.frame_with(element, &pose),
        }
    }
}

impl Floating for Stage {
    fn is_moving(&self) -> bool {
        self.is_awake
    }

    fn set_visible(&mut self, is_visible: bool) {
        self.is_visible = is_visible;
    }

    fn way(&self, part: usize) -> Way {
        let looks = self.drawn.get(part);
        let looks = looks.and_then(|(piece, drawn)| Some((drawn, self.look(piece)?)));
        // It has disappeared, and the page does not know that yet.
        let (offset, scale, opacity) =
            looks.map_or((Point::default(), 1.0, 0.0), |(drawn, now)| {
                let scale = now.size / drawn.size.max(0.001);
                (now.middle - drawn.middle, scale, now.opacity)
            });
        Way {
            offset: gpui::point(offset.x as f32, offset.y as f32),
            scale: scale as f32,
            opacity: opacity as f32,
        }
    }

    fn glass(&self, scale: f32) -> (&'static str, Vec<[f32; 4]>) {
        let clouds = self.looks.clouds(&self.scene, self.time);
        let light = self.looks.light(self.is_dark);
        (SHADER, numbers(&clouds, &light, self.size, scale.into()))
    }
}

#[cfg(test)]
mod tests {
    use super::super::scene::tests::{content, show, study, work};
    use super::*;

    /// A page that only draws itself if the stage says so.
    struct Page {
        stage: Stage,
        time: f64,
        drawings: usize,
    }

    impl Page {
        fn new() -> Self {
            let mut stage = Stage::default();
            show(&mut stage.scene, content(), None);
            stage.size = Size::new(832.0, 460.0);
            let mut page = Self {
                stage,
                time: 1.0,
                drawings: 0,
            };
            page.draw();
            page.play(0.1);
            page
        }

        fn draw(&mut self) {
            let scene = &self.stage.scene;
            let places = scene.bubbles.iter().map(|shown| &shown.bubble.place);
            let places = places.flat_map(|place| {
                let place = || place.clone();
                [Piece::Title(place()), Piece::Add(place())]
            });
            let apps = scene.apps.keys();
            let apps = apps.flat_map(|id| [Piece::Icon(id.clone()), Piece::Name(id.clone())]);
            let pieces = places.chain(apps);
            let drawn = pieces.filter_map(|piece| Some((piece.clone(), self.stage.rest(&piece)?)));
            self.stage.drawn = drawn.collect();
            self.drawings += 1;
        }

        /// Goes on until nothing moves anymore, or until the end.
        fn play(&mut self, seconds: f64) {
            for _ in 0..(seconds * 120.0) as usize {
                self.time += 1.0 / 120.0;
                let next = self.stage.advance(self.time, true, false);
                if next.draws {
                    self.draw();
                }
                if !next.goes_on {
                    break;
                }
            }
        }

        /// Presses the button on an element, and moves the pointer.
        fn drag(&mut self, element: &Element, way: Point) {
            let start = self.stage.scene.frame(element, self.time).unwrap().center();
            let stage = &mut self.stage;
            stage.point(|pointer, ground| pointer.press(start, 1, ground));
            for part in 1..=20 {
                let point = start + way * (f64::from(part) / 20.0);
                let stage = &mut self.stage;
                let moved = stage.point(|pointer, ground| pointer.drag_to(point, false, ground));
                if let Some((element, way)) = moved {
                    stage.scene.carry(&element, way, Some(self.time));
                }
                self.play(1.0 / 60.0);
            }
        }

        fn way(&self, piece: &Piece) -> Way {
            let mut drawn = self.stage.drawn.iter();
            self.stage
                .way(drawn.position(|(other, _)| other == piece).unwrap())
        }

        /// Everything that is not where the page has drawn it.
        fn moved(&self) -> Vec<(&Piece, Way)> {
            let drawn = self.stage.drawn.iter().enumerate();
            let drawn = drawn.map(|(part, (piece, _))| (piece, self.stage.way(part)));
            drawn
                .filter(|(_, way)| {
                    way.offset.x.hypot(way.offset.y) > 0.1
                        || (way.scale - 1.0).abs() > 0.01
                        || way.opacity != 1.0
                })
                .collect()
        }
    }

    #[test]
    fn a_page_at_rest_looks_as_it_is_drawn() {
        let mut page = Page::new();
        assert_eq!(page.moved(), []);
        assert_eq!(page.stage.drawn.len(), 4 * 2 + 5 * 2);
        for _ in 0..3 {
            page.time += 60.0;
            assert_eq!(page.stage.advance(page.time, true, true), Next::default());
        }
        assert_eq!(page.drawings, 1);
    }

    #[test]
    fn a_bubble_moves_without_its_page() {
        let mut page = Page::new();
        page.drag(&Element::Title(study()), Point::new(60.0, 90.0));
        assert_eq!(page.drawings, 1);
        let way = page.way(&Piece::Title(study())).offset;
        let way = Point::new(way.x.into(), way.y.into());
        assert!(way.distance(Point::new(60.0, 90.0)) < 12.0, "{way:?}");
        // The page only has to know where everything is in the end.
        page.stage
            .point(|pointer, ground| pointer.release(Point::new(400.0, 300.0), false, ground));
        assert!(page.stage.scene.drop(Some(page.time)).is_some());
        page.stage.scene.put_back(Some(page.time));
        page.stage.pointer.leave();
        page.play(5.0);
        assert_eq!(page.drawings, 2);
        assert_eq!(page.moved(), []);
    }

    #[test]
    fn a_dragged_app_leaves_its_name_behind() {
        let mut page = Page::new();
        let icon = Piece::Icon("editor".to_owned());
        page.drag(&Element::App("editor".to_owned()), Point::new(30.0, 40.0));
        page.play(0.3);
        let way = page.way(&icon);
        let far = way.offset.x.hypot(way.offset.y);
        assert!((far - 50.0).abs() < 3.0, "{way:?}");
        assert!(way.scale > 1.08);
        let name = Piece::Name("editor".to_owned());
        assert_eq!(page.way(&name).opacity, 0.0);
        assert_eq!(page.drawings, 1);
        // It goes back.
        page.stage.pointer.cancel();
        page.stage.scene.put_back(Some(page.time));
        page.stage.pointer.leave();
        page.play(5.0);
        assert_eq!(page.moved(), []);
    }

    #[test]
    fn whatever_is_gone_is_invisible() {
        let mut page = Page::new();
        let mut fewer = content();
        fewer.apps.retain(|app| app.id != "editor");
        fewer.bubbles.retain(|bubble| bubble.place != work());
        show(&mut page.stage.scene, fewer, Some(page.time));
        let gone = [Piece::Icon("editor".to_owned()), Piece::Title(work())];
        // The page does not know about it yet.
        assert!(gone.iter().all(|piece| page.way(piece).opacity > 0.9));
        for _ in 0..240 {
            page.time += 1.0 / 120.0;
            page.stage.advance(page.time, true, false);
        }
        assert!(gone.iter().all(|piece| page.way(piece).opacity == 0.0));
        page.draw();
        assert_eq!(page.moved(), []);
        let is_drawn = |piece| page.stage.drawn.iter().any(|(other, _)| other == piece);
        assert!(!gone.iter().any(is_drawn));
    }

    #[test]
    fn without_animations_everything_is_there_at_once() {
        let mut page = Page::new();
        let mut other = content();
        other.apps.remove(0);
        show(&mut page.stage.scene, other, None);
        let next = page.stage.advance(page.time + 0.01, false, false);
        assert_eq!(next, Next::default());
        page.draw();
        assert_eq!(page.moved(), []);
    }
}
