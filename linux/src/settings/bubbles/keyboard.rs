//! Moves through the bubbles with the arrow keys.
use super::content::{Content, Place};
use super::scene::{Element, Scene};

/// The nearest element in a direction. Something beside the way counts as farther away.
pub fn next(scene: &Scene, focus: &Element, (x, y): (f64, f64)) -> Option<Element> {
    let place = |element: &Element| {
        let frame = scene.frame_with(element, &|part| scene.rest(&part));
        frame.map(|frame| frame.center())
    };
    let start = place(focus)?;
    let elements = scene.elements().filter(|element| {
        // The menu of a collection opens with a key of its own.
        element != focus && !matches!(element, Element::Menu(_) | Element::Add(Place::Unsorted))
    });
    let ways = elements.filter_map(|element| {
        let way = place(&element)? - start;
        let ahead = way.x * x + way.y * y;
        let aside = (way.x * y).abs() + (way.y * x).abs();
        (ahead > 4.0).then_some((element, ahead + 2.2 * aside))
    });
    let nearest = ways.min_by(|(_, first), (_, second)| first.total_cmp(second));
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
    use super::super::scene::tests::{content, show, work};
    use super::*;

    #[test]
    fn the_arrow_keys_reach_everything() {
        let mut scene = Scene::default();
        show(&mut scene, content(), None);
        let mut reached = vec![Element::Title(work())];
        let mut index = 0;
        while index < reached.len() {
            for direction in [(-1.0, 0.0), (1.0, 0.0), (0.0, -1.0), (0.0, 1.0)] {
                let next = next(&scene, &reached[index], direction);
                reached.extend(next.filter(|next| !reached.contains(next)));
            }
            index += 1;
        }
        // Four names, four buttons and five apps.
        assert_eq!(reached.len(), 13, "{reached:?}");
        // Below a name are the things of the same bubble.
        let below = next(&scene, &Element::Title(work()), (0.0, 1.0));
        let own = [Element::App("editor".to_owned()), Element::Add(work())];
        assert!(own.contains(&below.unwrap()));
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
