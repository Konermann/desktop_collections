//! Moves through the bubbles with the arrow keys.
use super::content::{Content, Place};
use super::geometry::Point;
use super::motion::Part;
use super::scene::{Element, Scene, icon_frame};

/// The direction of an arrow key.
pub fn arrow(key: &str) -> Option<Point> {
    let (x, y) = match key {
        "left" => (-1.0, 0.0),
        "right" => (1.0, 0.0),
        "up" => (0.0, -1.0),
        "down" => (0.0, 1.0),
        _ => return None,
    };
    Some(Point::new(x, y))
}

/// The nearest element in a direction. What is more beside the way than ahead only counts if there is
/// nothing else. Otherwise, some elements could never be reached.
pub fn next(scene: &Scene, focus: &Element, direction: Point) -> Option<Element> {
    let place = |element: &Element| {
        // An app and the button beside it are in one row, although only the app has a name below.
        let frame = match element {
            Element::App(id) => scene.rest(&Part::App(id.clone())).map(icon_frame),
            _ => scene.frame_with(element, &|part| scene.rest(&part)),
        };
        frame.map(|frame| frame.center())
    };
    let start = place(focus)?;
    let elements = scene.elements().filter(|element| {
        // The menu of a collection opens with a key of its own.
        element != focus && !matches!(element, Element::Menu(_) | Element::Add(Place::Unsorted))
    });
    let ways = elements.filter_map(|element| {
        let way = place(&element)? - start;
        let ahead = way.dot(direction);
        let aside = (way - direction * ahead).length();
        let detour = if aside > ahead { 10_000.0 } else { 0.0 };
        (ahead > 4.0).then_some((element, way.length() + 0.5 * aside + detour))
    });
    // Of an app and a button that are equally close, the app comes first.
    let nearest = ways.reduce(|best, way| if way.1 < best.1 - 0.01 { way } else { best });
    nearest.map(|(element, _)| element)
}

/// Where the keyboard goes on if this app disappears: to its neighbor in the same bubble, or to the name
/// of an empty one.
pub fn neighbor(content: &Content, id: &str) -> Option<Element> {
    let places = &content.app(id)?.places;
    let mut bubbles = content.bubbles.iter().map(|bubble| &bubble.place);
    let place = bubbles.find(|place| places.contains(place))?;
    let apps = content.apps.iter();
    let apps: Vec<_> = apps.filter(|app| app.places.contains(place)).collect();
    let index = apps.iter().position(|app| app.id == id)?;
    let neighbor = apps.get(index + 1).or(apps.get(index.wrapping_sub(1)));
    Some(neighbor.map_or_else(
        || Element::Title(place.clone()),
        |app| Element::App(app.id.clone()),
    ))
}

#[cfg(test)]
mod tests {
    use super::super::arrangement::{ChosenPlaces, Space, Title};
    use super::super::content::{App, Bubble, Color};
    use super::super::geometry::{Rect, Size};
    use super::super::layout::tests::{Case, fixture};
    use super::super::scene::tests::{content, show, work};
    use super::*;

    /// Everything that the arrow keys reach from a name.
    fn reached(scene: &Scene, start: &Place) -> Vec<Element> {
        let mut reached = vec![Element::Title(start.clone())];
        let mut index = 0;
        while index < reached.len() {
            for key in ["left", "right", "up", "down"] {
                let next = next(scene, &reached[index], arrow(key).unwrap());
                reached.extend(next.filter(|next| !reached.contains(next)));
            }
            index += 1;
        }
        reached
    }

    fn scene(case: &Case, place: impl Fn(usize) -> Place) -> Scene {
        let bubbles = (0..case.bubbles.len()).map(|index| Bubble {
            place: place(index),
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
                content.apps[known].places.insert(place(index));
            }
        }
        let titles = case.bubbles.iter().map(|bubble| Title {
            name: Size::new(bubble.title[0], bubble.title[1]),
            note: Size::default(),
        });
        let obstacles = case.obstacles.iter();
        let obstacles = obstacles.map(|[x, y, width, height]| Rect::new(*x, *y, *width, *height));
        let space = Space {
            area: Rect::new(0.0, 0.0, case.size[0], case.size[1]),
            obstacles: &obstacles.collect::<Vec<_>>(),
            places: &ChosenPlaces::default(),
        };
        let mut scene = Scene::default();
        let titles: Vec<_> = titles.collect();
        scene.show(content, &titles, &space, None, |_| None);
        scene
    }

    #[test]
    fn both_apps_do_the_same_with_keys() {
        let cases = fixture().key_cases;
        for case in &cases {
            let place = |index: usize| Place::Collection(index.to_string());
            let mut scene = scene(case, place);
            let count = 2 * case.bubbles.len() + scene.content().apps.len();
            assert_eq!(reached(&scene, &place(0)).len(), count, "{}", case.name);
            for key in &case.keys {
                let moved = place(case.moved.unwrap());
                scene.nudge(&moved, arrow(key).unwrap(), None);
            }
            case.check(scene.layout(), case.afterwards.as_ref(), "");
        }
        assert!(cases.len() >= 3);
    }

    #[test]
    fn the_arrow_keys_reach_everything() {
        let mut scene = Scene::default();
        show(&mut scene, content(), None);
        // Four names, four buttons and five apps.
        assert_eq!(reached(&scene, &work()).len(), 13);
        // Below a name are the things of the same bubble.
        let editor = Element::App("editor".to_owned());
        let next = |from: &Element, key: &str| next(&scene, from, arrow(key).unwrap()).unwrap();
        assert_eq!(next(&Element::Title(work()), "down"), editor);
        assert_eq!(next(&editor, "right"), Element::Add(work()));
    }

    #[test]
    fn the_keyboard_stays_in_the_bubble_of_an_app_that_disappears() {
        let content = content();
        let app = |id: &str| Some(Element::App(id.to_owned()));
        assert_eq!(neighbor(&content, "editor"), app("mail"));
        assert_eq!(neighbor(&content, "mail"), app("editor"));
        assert_eq!(neighbor(&content, "reader"), app("mail"));
        let name = Element::Title(Place::Quick);
        assert_eq!(neighbor(&content, "notes"), Some(name));
        assert_eq!(neighbor(&content, "unknown"), None);
    }
}
