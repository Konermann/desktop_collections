//! What the bubbles contain.
use crate::platform::BubblePlaces;
use std::collections::BTreeSet;

/// Where an app can be. Every place is a bubble on the page "Collections".
#[derive(Clone, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub enum Place {
    Collection(String),
    Quick,
    Search,
    Hidden,
    /// For running apps that are nowhere else. The switcher has a row for them above the first collection.
    Unsorted,
}

impl Place {
    pub fn collection(&self) -> Option<&str> {
        match self {
            Self::Collection(id) => Some(id),
            _ => None,
        }
    }

    /// The name of its bubble in the settings. Without one, nobody has to know where it was.
    pub fn settings_key(&self) -> Option<&str> {
        match self {
            Self::Collection(id) => Some(id),
            Self::Quick => Some(BubblePlaces::QUICK),
            Self::Search => Some(BubblePlaces::SEARCH),
            Self::Hidden => Some(BubblePlaces::HIDDEN),
            Self::Unsorted => None,
        }
    }
}

pub type Places = BTreeSet<Place>;

#[derive(Clone, Debug, PartialEq)]
pub struct Bubble {
    pub place: Place,
    pub name: String,
    /// A few words that explain a bubble that is no collection.
    pub note: &'static str,
    pub color: Color,
    /// Whether the displays show the desktops of this collection right now.
    pub is_visible: bool,
}

#[derive(Clone, Debug, Default, PartialEq)]
pub struct App {
    pub id: String,
    pub name: String,
    /// The name of its picture.
    pub icon: String,
    pub places: Places,
}

#[derive(Clone, Debug, Default, PartialEq)]
pub struct Content {
    pub bubbles: Vec<Bubble>,
    pub apps: Vec<App>,
}

impl Content {
    pub fn bubble(&self, place: &Place) -> Option<&Bubble> {
        self.bubbles.iter().find(|bubble| bubble.place == *place)
    }

    pub fn app(&self, id: &str) -> Option<&App> {
        self.apps.iter().find(|app| app.id == id)
    }

    /// The names of some places, in the order of the bubbles.
    pub fn names(&self, places: &Places) -> Vec<&str> {
        let bubbles = self.bubbles.iter();
        bubbles
            .filter(|bubble| places.contains(&bubble.place))
            .map(|bubble| bubble.name.as_str())
            .collect()
    }
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct Color(pub u32);

impl Color {
    pub const QUICK: Self = Self(0x0a84ff);
    pub const SEARCH: Self = Self(0x8e8e93);
    pub const HIDDEN: Self = Self(0x6e6e74);
    pub const UNSORTED: Self = Self(0xb0b0b5);

    /// The number belongs to the collection for good, so that it keeps its color when others go. No
    /// color is red or green, because these have a meaning in the switcher. People with a color
    /// blindness can tell the first five apart, and all neighbors.
    pub fn of_collection(number: usize) -> Self {
        const COLORS: [u32; 8] = [
            0x8b5cf6, 0xf59e0b, 0x14b8a6, 0xdb2777, 0xa16207, 0x0891b2, 0x84cc16, 0xc026d3,
        ];
        Self(COLORS[number % COLORS.len()])
    }

    /// Red, green and blue.
    pub fn parts(self) -> [f32; 3] {
        let [_, red, green, blue] = self.0.to_be_bytes();
        [red, green, blue].map(|part| f32::from(part) / 255.0)
    }

    /// The same color with another hue. The angle is a part of the color circle, in radians.
    pub fn turned(self, angle: f32) -> [f32; 3] {
        let [red, green, blue] = self.parts();
        let gray = (red + green + blue) / 3.0;
        // At right angles to both the gray axis and the color.
        let side = [blue - green, red - blue, green - red].map(|part| part / 3.0_f32.sqrt());
        std::array::from_fn(|index| {
            let part = self.parts()[index] * angle.cos() + side[index] * angle.sin();
            (part + gray * (1.0 - angle.cos())).clamp(0.0, 1.0)
        })
    }
}

/// Some names as part of a sentence.
pub fn listed(names: &[&str]) -> String {
    match names {
        [] => String::new(),
        [name] => (*name).to_owned(),
        [names @ .., last] => format!("{} and {last}", names.join(", ")),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn names_form_a_sentence() {
        assert_eq!(listed(&["Work"]), "Work");
        assert_eq!(listed(&["Work", "Study"]), "Work and Study");
        assert_eq!(
            listed(&["Work", "Study", "Personal"]),
            "Work, Study and Personal"
        );
    }

    #[test]
    fn colors_repeat_after_the_last_one() {
        assert_eq!(Color::of_collection(0), Color::of_collection(8));
        assert_ne!(Color::of_collection(0), Color::of_collection(1));
        assert_eq!(Color(0xff0033).parts(), [1.0, 0.0, 0.2]);
        // A third of the circle turns red into green, and gray has no hue.
        let third = std::f32::consts::TAU / 3.0;
        let near = |color: Color, other: [f32; 3]| {
            let parts = color.turned(third).into_iter().zip(other);
            parts
                .into_iter()
                .all(|(part, other)| (part - other).abs() < 0.001)
        };
        assert!(near(Color(0xff0000), [0.0, 1.0, 0.0]));
        assert!(near(Color(0x666666), [0.4; 3]));
    }
}
