//! What the keys do, and which of them are lit: those of the shortcut under the pointer, or those that
//! go with the keys that somebody holds.
use super::plan::code;
use gpui::SharedString;
use std::collections::{BTreeMap, BTreeSet};

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum ActionId {
    /// One that works everywhere, with its identifier.
    Everywhere(String),
    /// One that only works while the switcher is open, with its line in the list.
    InSwitcher(usize),
}

/// Something that the user can do with some keys.
#[derive(Clone, Debug, PartialEq)]
pub struct Action {
    pub id: ActionId,
    pub name: String,
    /// All of these keys are held.
    pub held: BTreeSet<u32>,
    /// One of these keys completes it.
    pub choices: BTreeSet<u32>,
}

impl Action {
    /// `keys` are the names of the keys for each way to do it. Those that are not on the keyboard are
    /// left out.
    pub fn new(id: ActionId, name: &str, keys: &[Vec<String>], labels: &Labels) -> Self {
        let mut action = Self {
            id,
            name: name.to_owned(),
            held: BTreeSet::new(),
            choices: BTreeSet::new(),
        };
        for keys in keys {
            if let Some((last, held)) = keys.split_last() {
                action
                    .held
                    .extend(held.iter().flat_map(|key| labels.codes(key)));
                action.choices.extend(labels.codes(last));
            }
        }
        action
    }

    fn is_in_switcher(&self) -> bool {
        matches!(self.id, ActionId::InSwitcher(_))
    }

    /// The number of the collection that it opens.
    fn collection(&self) -> Option<usize> {
        match &self.id {
            ActionId::Everywhere(id) => id.strip_prefix("collection-")?.parse().ok(),
            ActionId::InSwitcher(_) => None,
        }
    }

    /// All of its keys, or only those that are still possible after some of them.
    fn keys(&self, some: &BTreeSet<u32>) -> BTreeSet<u32> {
        let chosen = &self.choices & some;
        &self.held
            | if chosen.is_empty() {
                &self.choices
            } else {
                &chosen
            }
    }

    /// Whether these keys do it, or are the beginning of it.
    fn matches(&self, pressed: &BTreeSet<u32>) -> bool {
        let rest = pressed - &self.held;
        rest.is_empty() || self.held.is_subset(pressed) && rest.is_subset(&self.choices)
    }
}

/// What is written on the keys.
#[derive(Default, PartialEq)]
pub struct Labels(pub BTreeMap<u32, SharedString>);

impl Labels {
    /// The keys with a name as in a shortcut. An unknown one has none.
    fn codes(&self, name: &str) -> Vec<u32> {
        let known = match name {
            "Meta" => code::META,
            "Ctrl" => code::CTRL,
            "Alt" => code::ALT,
            "Shift" => code::SHIFT,
            "Tab" => code::TAB,
            "Return" | "Enter" => code::RETURN,
            "Space" => code::SPACE,
            "Backspace" => code::BACKSPACE,
            "Esc" => code::ESC,
            "Del" | "Delete" => code::DELETE,
            "↑" => code::UP,
            "↓" => code::DOWN,
            "←" => code::LEFT,
            "→" => code::RIGHT,
            "Any letter" => return [16..=25, 30..=38, 44..=50].into_iter().flatten().collect(),
            "Any digit" => return code::DIGITS.to_vec(),
            _ => {
                let same = |(_, label): &(&u32, &SharedString)| {
                    label.to_lowercase() == name.to_lowercase()
                };
                let written = self.0.iter().find(same).map(|(code, _)| *code);
                // Some layouts have the digits only together with Shift.
                let digit = || {
                    let digit: usize = name.parse().ok().filter(|digit| *digit < 10)?;
                    Some(code::DIGITS[(digit + 9) % 10])
                };
                return written.or_else(digit).into_iter().collect();
            }
        };
        vec![known]
    }
}

/// "Collection 3", "Collection 1 to 10" or "Collection 1, 4".
fn collections(numbers: &[usize]) -> String {
    match numbers {
        [first, .., last] if last - first + 1 == numbers.len() => {
            format!("Collection {first} to {last}")
        }
        _ => {
            let numbers: Vec<_> = numbers.iter().map(usize::to_string).collect();
            format!("Collection {}", numbers.join(", "))
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Look {
    /// Part of a shortcut that works everywhere.
    Used,
    /// Part of what the user looks at.
    Lit,
    /// Held on the real keyboard.
    Pressed,
}

#[derive(Default)]
pub struct Board {
    pub actions: Vec<Action>,
    pub pressed: BTreeSet<u32>,
    pub pointed_actions: Vec<ActionId>,
    pub pointed_key: Option<u32>,
    /// Somebody chooses new keys, so what they do now does not matter.
    pub is_recording: bool,
    /// Whether the right Alt key does something else.
    pub has_alt_gr: bool,
}

impl Board {
    /// The keys at the right side do the same.
    fn left_key(&self, key: u32) -> u32 {
        match key {
            code::RIGHT_SHIFT => code::SHIFT,
            code::RIGHT_CTRL => code::CTRL,
            code::RIGHT_META => code::META,
            code::RIGHT_ALT if !self.has_alt_gr => code::ALT,
            key => key,
        }
    }

    /// The keys that the user holds or points at. The pointer rests on something nearly always, so it
    /// comes second.
    fn chosen_keys(&self) -> BTreeSet<u32> {
        let keys = self.pressed.iter().map(|key| self.left_key(*key));
        let pointed = (self.pressed.is_empty() && self.pointed_actions.is_empty())
            .then_some(self.pointed_key)
            .flatten();
        keys.chain(pointed.map(|key| self.left_key(key))).collect()
    }

    /// What the user looks at right now.
    pub fn shown(&self) -> Vec<&Action> {
        let keys = self.chosen_keys();
        let is_shown = |action: &&Action| {
            if self.is_recording {
                false
            } else if !self.pressed.is_empty() {
                action.matches(&keys)
            } else if !self.pointed_actions.is_empty() {
                self.pointed_actions.contains(&action.id)
            } else {
                !action.held.is_disjoint(&keys) || !action.choices.is_disjoint(&keys)
            }
        };
        self.actions.iter().filter(is_shown).collect()
    }

    /// What the lit keys do, in one line.
    pub fn explanation(&self) -> String {
        if self.is_recording {
            return "Press the new keys. The blue ones are taken.".to_owned();
        }
        let shown = self.shown();
        if shown.is_empty() {
            let is_quiet = self.pointed_key.is_none() && self.pressed.is_empty();
            return if is_quiet {
                "Point at a shortcut, or hold some keys to see what they do."
            } else {
                "Free for a shortcut."
            }
            .to_owned();
        }
        let mut names = Vec::new();
        let numbers: Vec<usize> = shown
            .iter()
            .filter_map(|action| action.collection())
            .collect();
        for action in shown.iter().filter(|action| !action.is_in_switcher()) {
            match action.collection() {
                None => names.push(action.name.clone()),
                Some(number) if numbers.first() == Some(&number) => {
                    names.push(collections(&numbers))
                }
                Some(_) => {}
            }
        }
        let inside: Vec<_> = shown
            .iter()
            .filter(|action| action.is_in_switcher())
            .map(|action| action.name.as_str())
            .collect();
        if !inside.is_empty() {
            names.push(format!("In the switcher: {}", inside.join(" · ")));
        }
        names.join(" · ")
    }

    /// How each key looks that is not plain.
    pub fn looks(&self) -> BTreeMap<u32, Look> {
        let shown = self.shown();
        let chosen = self.chosen_keys();
        let mut looks = BTreeMap::new();
        if shown.is_empty() {
            for action in self
                .actions
                .iter()
                .filter(|action| !action.is_in_switcher())
            {
                looks.extend(
                    action
                        .keys(&BTreeSet::new())
                        .into_iter()
                        .map(|key| (key, Look::Used)),
                );
            }
        } else {
            for action in shown {
                looks.extend(action.keys(&chosen).into_iter().map(|key| (key, Look::Lit)));
            }
        }
        looks.extend(self.pressed.iter().map(|key| (*key, Look::Pressed)));
        looks
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn keys(names: &[&str]) -> Vec<String> {
        names.iter().map(|name| (*name).to_owned()).collect()
    }

    fn everywhere(id: &str) -> ActionId {
        ActionId::Everywhere(id.to_owned())
    }

    fn board() -> Board {
        let labels = Labels(BTreeMap::from([(2, "1".into()), (21, "Z".into())]));
        let action = |id: &str, name: &str, names: &[&str]| {
            Action::new(everywhere(id), name, &[keys(names)], &labels)
        };
        let mut actions = vec![
            action("switcher", "Open the switcher", &["Meta", "Tab"]),
            action("settings", "Open the settings", &["Meta", "Ctrl", "↑"]),
        ];
        for number in 1..=10 {
            let (id, name) = (
                format!("collection-{number}"),
                format!("Collection {number}"),
            );
            let digit = (number % 10).to_string();
            actions.push(action(&id, &name, &["Meta", "Ctrl", &digit]));
        }
        let browse = [keys(&["↑"]), keys(&["↓"])];
        let name = "Look into another collection";
        actions.push(Action::new(ActionId::InSwitcher(1), name, &browse, &labels));
        Board {
            actions,
            has_alt_gr: true,
            ..Board::default()
        }
    }

    fn lit(keys: &[u32]) -> BTreeMap<u32, Look> {
        keys.iter().map(|key| (*key, Look::Lit)).collect()
    }

    #[test]
    fn names_become_keys() {
        let labels = Labels(BTreeMap::from([(21, "Z".into()), (44, "Y".into())]));
        assert_eq!(labels.codes("Y"), [44]);
        assert_eq!(labels.codes("z"), [21]);
        assert_eq!(labels.codes("0"), [11]);
        assert_eq!(labels.codes("Any letter").len(), 26);
        assert!(labels.codes("Launch (1)").is_empty());
    }

    #[test]
    fn keys_and_shortcuts_show_each_other() {
        let mut board = board();
        assert_eq!(board.looks()[&code::TAB], Look::Used);
        assert!(!board.looks().contains_key(&code::DOWN));

        board.pointed_actions = vec![everywhere("switcher")];
        assert_eq!(board.looks(), lit(&[code::META, code::TAB]));
        board.pointed_actions.clear();

        // A key does not light up others that do something else.
        board.pointed_key = Some(4);
        assert_eq!(board.looks(), lit(&[code::META, code::CTRL, 4]));
        assert_eq!(board.explanation(), "Collection 3");
        board.pointed_key = Some(code::UP);
        assert_eq!(
            board.explanation(),
            "Open the settings · In the switcher: Look into another collection"
        );
        board.pointed_key = Some(code::CAPS);
        assert_eq!(board.explanation(), "Free for a shortcut.");
        assert_eq!(board.looks()[&code::TAB], Look::Used);
    }

    #[test]
    fn held_keys_show_what_they_do() {
        let mut board = board();
        // The pointer rests somewhere.
        board.pointed_actions = vec![ActionId::InSwitcher(1)];
        board.pressed = BTreeSet::from([code::RIGHT_META]);
        assert_eq!(board.looks()[&code::RIGHT_META], Look::Pressed);
        assert_eq!(board.looks()[&code::TAB], Look::Lit);
        board.pressed = BTreeSet::from([code::META, code::CTRL]);
        assert_eq!(
            board.explanation(),
            "Open the settings · Collection 1 to 10"
        );
        board.pressed.insert(11);
        assert_eq!(board.explanation(), "Collection 10");
        assert_eq!(collections(&[1, 4]), "Collection 1, 4");
        board.pressed = BTreeSet::from([code::RIGHT_ALT]);
        assert_eq!(board.explanation(), "Free for a shortcut.");

        board.is_recording = true;
        assert!(board.shown().is_empty());
        assert_eq!(board.looks()[&code::RIGHT_ALT], Look::Pressed);
        assert_eq!(board.looks()[&code::TAB], Look::Used);
    }
}
