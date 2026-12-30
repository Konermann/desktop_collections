//! What the page "Switcher" asks. Every question has two answers, which are pictures.
use crate::platform::{OptionValue, Options, QuickMode, UiCommand};

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Question {
    SearchesAllCollections,
    StaysOnDesktop,
    OpensMissingWindow,
    ShowsEachWindow,
    ConnectsSameApp,
    FitsIcons,
    EnlargesOftenUsedApps,
}

impl Question {
    #[cfg(test)]
    pub const ALL: [Self; 7] = [
        Self::SearchesAllCollections,
        Self::StaysOnDesktop,
        Self::OpensMissingWindow,
        Self::ShowsEachWindow,
        Self::ConnectsSameApp,
        Self::FitsIcons,
        Self::EnlargesOftenUsedApps,
    ];

    pub fn text(self) -> &'static str {
        match self {
            Self::SearchesAllCollections => "When you type",
            Self::StaysOnDesktop => "When you go up or down",
            Self::OpensMissingWindow => "If an app has no window",
            Self::ShowsEachWindow => "If an app has several windows",
            Self::ConnectsSameApp => "If Quick Access has the same app",
            Self::FitsIcons => "If there is room",
            Self::EnlargesOftenUsedApps => "If you use an app often",
        }
    }

    pub fn answer(self, on: bool) -> &'static str {
        match (self, on) {
            (Self::SearchesAllCollections, true) => "Find all apps",
            (Self::SearchesAllCollections, false) => "Only this collection",
            (Self::StaysOnDesktop, true) => "Desktops stay",
            (Self::StaysOnDesktop, false) => "Desktops follow",
            (Self::OpensMissingWindow, true) => "Open one",
            (Self::OpensMissingWindow, false) => "Open nothing",
            (Self::ShowsEachWindow, true) => "Icon for each",
            (Self::ShowsEachWindow, false) => "One icon",
            (Self::ConnectsSameApp, true) => "Line between them",
            (Self::ConnectsSameApp, false) => "No line",
            (Self::FitsIcons, true) => "Larger icons",
            (Self::FitsIcons, false) => "Normal icons",
            (Self::EnlargesOftenUsedApps, true) => "Larger icon",
            (Self::EnlargesOftenUsedApps, false) => "Same size",
        }
    }

    pub fn help(self, on: bool) -> &'static str {
        match (self, on) {
            (Self::SearchesAllCollections, true) => {
                "Typing also finds the apps of the other collections."
            }
            (Self::SearchesAllCollections, false) => {
                "Typing leaves out the apps of the other collections."
            }
            (Self::StaysOnDesktop, true) => "Your desktops only change when you choose an app.",
            (Self::StaysOnDesktop, false) => {
                "Your desktops change together with the collection in the switcher."
            }
            (Self::OpensMissingWindow, true) => "A running app without a window opens a new one.",
            (Self::OpensMissingWindow, false) => {
                "Nothing happens if you choose a running app without a window."
            }
            (Self::ShowsEachWindow, true) => {
                "Every window has its own icon, so that you can choose one."
            }
            (Self::ShowsEachWindow, false) => "An app has one icon, which opens its last window.",
            (Self::ConnectsSameApp, true) => {
                "A line leads from Quick Access to the same app in this collection."
            }
            (Self::ConnectsSameApp, false) => "Nothing connects the two.",
            (Self::FitsIcons, true) => {
                "Icons grow if a collection has few apps, and shrink if it has many."
            }
            (Self::FitsIcons, false) => "Icons always have their normal size.",
            (Self::EnlargesOftenUsedApps, true) => {
                "Apps that you open often get larger icons, and the others smaller ones."
            }
            (Self::EnlargesOftenUsedApps, false) => "All apps get icons of the same size.",
        }
    }

    pub fn is_on(self, options: &Options) -> bool {
        match self {
            Self::SearchesAllCollections => options.search_all,
            Self::StaysOnDesktop => !options.apply_while_browsing,
            Self::OpensMissingWindow => options.reopen,
            Self::ShowsEachWindow => options.group_windows,
            Self::ConnectsSameApp => options.connect_duplicates,
            Self::FitsIcons => options.fit,
            Self::EnlargesOftenUsedApps => options.adaptive,
        }
    }

    pub fn set(self, on: bool, options: &mut Options) {
        match self {
            Self::SearchesAllCollections => options.search_all = on,
            Self::StaysOnDesktop => options.apply_while_browsing = !on,
            Self::OpensMissingWindow => options.reopen = on,
            Self::ShowsEachWindow => options.group_windows = on,
            Self::ConnectsSameApp => options.connect_duplicates = on,
            Self::FitsIcons => options.fit = on,
            Self::EnlargesOftenUsedApps => options.adaptive = on,
        }
    }

    pub fn change(self, on: bool) -> UiCommand {
        let (key, on) = match self {
            Self::SearchesAllCollections => ("searchAll", on),
            Self::StaysOnDesktop => ("applyWhileBrowsing", !on),
            Self::OpensMissingWindow => ("reopen", on),
            Self::ShowsEachWindow => ("groupWindows", on),
            Self::ConnectsSameApp => ("connectDuplicates", on),
            Self::FitsIcons => ("fit", on),
            Self::EnlargesOftenUsedApps => ("adaptive", on),
        };
        UiCommand::SetOption {
            key: key.to_owned(),
            value: OptionValue::Bool(on),
        }
    }
}

impl QuickMode {
    pub fn name(self) -> &'static str {
        match self {
            Self::Separate => "Own row",
            Self::Merged => "In every collection",
            Self::Hidden => "Only in search",
        }
    }

    pub fn help(self) -> &'static str {
        match self {
            Self::Separate => "Quick Access has its own row at the top.",
            Self::Merged => "The apps of Quick Access are part of every collection.",
            Self::Hidden => "You find the apps of Quick Access only by searching.",
        }
    }

    pub fn change(self) -> UiCommand {
        UiCommand::SetOption {
            key: "quickMode".to_owned(),
            value: OptionValue::Text(self.as_str().to_owned()),
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn every_answer_changes_its_option() {
        for question in Question::ALL {
            for on in [true, false] {
                let mut options = Options::default();
                question.set(on, &mut options);
                assert_eq!(question.is_on(&options), on, "{question:?}");
                question.set(!on, &mut options);
                assert_ne!(question.is_on(&options), on, "{question:?}");
            }
            assert_ne!(question.answer(true), question.answer(false));
            assert_ne!(question.help(true), question.help(false));
        }
    }
}
