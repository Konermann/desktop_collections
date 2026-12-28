//! What happens to an app that somebody lets go of, and how the page announces it.
use super::content::{App, Content, Place, Places, listed};
use super::scene::Element;

/// Where somebody lets go of an app.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Target {
    /// More than one where bubbles overlap, and none beside them.
    Bubbles(Places),
    NewCollection,
}

impl Default for Target {
    fn default() -> Self {
        Self::Bubbles(Places::new())
    }
}

pub struct Drop<'a> {
    pub app: &'a App,
    pub target: &'a Target,
    /// Whether the app also stays where it was.
    pub keeps: bool,
}

/// An app is exactly where it has been dropped. It cannot be only in search, or hidden, and somewhere
/// else. `shared/fixtures/bubble-cases.json` contains examples for both apps.
pub fn places(current: &Places, target: &Places, keeps: bool) -> Places {
    let without = |places: &Places, others: &[Place]| -> Places {
        let places = places.iter();
        places
            .filter(|place| !others.contains(place))
            .cloned()
            .collect()
    };
    let target = without(target, &[Place::Unsorted]);
    if target.is_empty() {
        return if keeps {
            without(current, &[Place::Unsorted])
        } else {
            target
        };
    }
    for alone in [Place::Hidden, Place::Search] {
        if target.contains(&alone) {
            return Places::from([alone]);
        }
    }
    if keeps {
        let current = without(current, &[Place::Unsorted, Place::Hidden, Place::Search]);
        &target | &current
    } else {
        target
    }
}

impl Drop<'_> {
    fn current(&self) -> Places {
        places(&self.app.places, &Places::new(), true)
    }

    pub fn places(&self) -> Places {
        match self.target {
            Target::Bubbles(target) => places(&self.app.places, target, self.keeps),
            Target::NewCollection => Places::new(),
        }
    }

    /// Whether the app gets a place without losing one.
    pub fn is_copy(&self) -> bool {
        let (current, next) = (self.current(), self.places());
        self.keeps
            && !current.is_empty()
            && (*self.target == Target::NewCollection
                || next.is_superset(&current) && next != current)
    }

    /// A few words next to the pointer.
    pub fn label(&self, content: &Content) -> String {
        let (current, next) = (self.current(), self.places());
        if *self.target == Target::NewCollection {
            return "New collection".to_owned();
        }
        if next.contains(&Place::Hidden) {
            return "Hide".to_owned();
        }
        if next.is_empty() && !current.is_empty() {
            let is_hidden = current.contains(&Place::Hidden);
            return if is_hidden { "Show again" } else { "Take out" }.to_owned();
        }
        let names = content.names(&next);
        if names.is_empty() {
            "Not sorted yet".to_owned()
        } else {
            names.join(" + ")
        }
    }

    /// A sentence about what happens, and how to do the other thing.
    pub fn explanation(&self, content: &Content) -> String {
        let name = &self.app.name;
        let (current, next) = (self.current(), self.places());
        let there = listed(&content.names(&next));
        if *self.target == Target::NewCollection {
            return format!("Makes a new collection with {name}.");
        }
        if next.contains(&Place::Hidden) {
            return format!("The switcher never shows {name}.");
        }
        if next.contains(&Place::Search) {
            return format!("{name} shows up when you type its name, or where it has a window.");
        }
        if next.is_empty() {
            return if current.contains(&Place::Hidden) {
                format!("The switcher shows {name} again.")
            } else if current.is_empty() {
                format!("Drop {name} into a collection.")
            } else {
                format!("Takes {name} out of {}.", listed(&content.names(&current)))
            };
        }
        if next == current {
            return format!("{name} stays in {there}.");
        }
        let lost: Places = current
            .difference(&next)
            .filter(|place| !matches!(place, Place::Hidden | Place::Search))
            .cloned()
            .collect();
        if lost.is_empty() {
            format!("{name} is then in {there}.")
        } else {
            let lost = listed(&content.names(&lost));
            format!("Moves {name} to {there}. Hold Ctrl to keep it in {lost} too.")
        }
    }
}

/// What the page says while somebody moves a bubble.
pub const WHILE_CARRIED: &str =
    "Let go wherever you like it. The order in the switcher stays the same.";

/// What the page says about the thing under the pointer.
pub fn hint(element: &Element, content: &Content) -> Option<String> {
    let name = |place: &Place| content.bubble(place).map(|bubble| &bubble.name);
    Some(match element {
        Element::App(id) => {
            let app = &content.app(id)?.name;
            format!("{app}: drag it where you need it, or click for its options.")
        }
        Element::Add(place) => format!("Add any app to {}.", name(place)?),
        Element::Menu(place) => format!("More for {}.", name(place)?),
        Element::Title(place @ Place::Collection(_)) => {
            let bubble = content.bubble(place)?;
            let rename = "Double click to rename it.";
            if bubble.is_visible {
                format!("Your displays show {} right now. {rename}", bubble.name)
            } else {
                rename.to_owned()
            }
        }
        Element::Title(place) | Element::Bubble(place) => match place {
            Place::Collection(_) => format!(
                "Click to see {} in the switcher. Drag or throw it wherever you like it.",
                name(place)?
            ),
            Place::Quick => {
                "Apps that you need everywhere. Give them a window in each collection, or \
                 one on all desktops."
                    .to_owned()
            }
            Place::Search => {
                "They show up when you type their name, or where they have a window.".to_owned()
            }
            Place::Hidden => "The switcher never shows these apps.".to_owned(),
            Place::Unsorted => {
                "Open, but in no collection. The switcher shows them above your first collection \
                 until you sort them."
                    .to_owned()
            }
        },
    })
}

/// The same for somebody who uses the keyboard.
pub fn hint_for_keys(element: &Element, content: &Content) -> Option<String> {
    match element {
        Element::Title(place) | Element::Menu(place) | Element::Bubble(place) => {
            let name = &content.bubble(place)?.name;
            let rename = place.collection().map_or("", |_| " Return renames it.");
            Some(format!(
                "Space shows {name} in the switcher. Alt with an arrow key moves it.{rename}"
            ))
        }
        Element::App(id) => {
            let app = content.app(id)?;
            let delete = if app.places.contains(&Place::Unsorted) {
                ""
            } else if app.places.contains(&Place::Hidden) {
                " Delete shows it again."
            } else {
                " Delete takes it out."
            };
            Some(format!("Space opens the options of {}.{delete}", app.name))
        }
        Element::Add(_) => hint(element, content),
    }
}

#[cfg(test)]
mod tests {
    use super::super::scene::tests::{content, study, work};
    use super::*;
    use serde_json::Value;

    #[test]
    fn both_apps_follow_the_same_rules() {
        let text = include_str!(concat!(
            env!("CARGO_MANIFEST_DIR"),
            "/../shared/fixtures/bubble-cases.json"
        ));
        let fixture: Value = serde_json::from_str(text).unwrap();
        let named = |names: &Value| -> Places {
            let names = names.as_array().unwrap().iter();
            names
                .map(|name| match name.as_str().unwrap() {
                    "quick access" => Place::Quick,
                    "only in search" => Place::Search,
                    "hidden" => Place::Hidden,
                    name => Place::Collection(name.to_owned()),
                })
                .collect()
        };
        let cases = fixture["dropCases"].as_array().unwrap();
        for case in cases {
            let keeps = case["keeps"].as_bool().unwrap();
            let places = places(&named(&case["from"]), &named(&case["target"]), keeps);
            assert_eq!(places, named(&case["expected"]), "{}", case["name"]);
        }
        assert!(cases.len() >= 10);
    }

    #[test]
    fn the_page_says_what_will_happen() {
        let content = content();
        let app = |id: &str| content.app(id).unwrap();
        let said = |app: &App, places: &[Place], keeps: bool| {
            let target = Target::Bubbles(places.iter().cloned().collect());
            let drop = Drop {
                app,
                target: &target,
                keeps,
            };
            let copies = if drop.is_copy() { "+ " } else { "" };
            format!(
                "{copies}{} | {}",
                drop.label(&content),
                drop.explanation(&content)
            )
        };
        assert_eq!(
            said(app("editor"), &[study()], false),
            "Study | Moves Editor to Study. Hold Ctrl to keep it in Work too."
        );
        assert_eq!(
            said(app("editor"), &[study()], true),
            "+ Work + Study | Editor is then in Work and Study."
        );
        assert_eq!(
            said(app("editor"), &[work()], false),
            "Work | Editor stays in Work."
        );
        assert_eq!(
            said(app("mail"), &[], false),
            "Take out | Takes Mail out of Work and Study."
        );
        assert_eq!(
            said(app("notes"), &[Place::Hidden], false),
            "Hide | The switcher never shows Notes."
        );
        let running = App {
            id: "chat".to_owned(),
            name: "Chat".to_owned(),
            places: Places::from([Place::Unsorted]),
            ..App::default()
        };
        assert_eq!(
            said(&running, &[], false),
            "Not sorted yet | Drop Chat into a collection."
        );
        assert_eq!(
            said(&running, &[work()], true),
            "Work | Chat is then in Work."
        );
        let hidden = App {
            places: Places::from([Place::Hidden]),
            ..running
        };
        assert_eq!(
            said(&hidden, &[Place::Unsorted], false),
            "Show again | The switcher shows Chat again."
        );
    }
}
