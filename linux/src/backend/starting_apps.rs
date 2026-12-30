//! The apps that already have a place when somebody starts for the first time. They also show what the
//! places are for.
use super::model::{Applications, DESKTOP_FILE_ID, Preferences};

/// Of each kind, the first app that is installed gets a place.
const FILE_MANAGERS: [&str; 4] = ["org.kde.dolphin", "org.gnome.Nautilus", "nemo", "thunar"];
/// For short tasks, so that nobody has to see them all the time.
const SEARCH_ONLY: [&[&str]; 4] = [
    &["org.kde.kcalc", "org.gnome.Calculator"],
    &[
        "org.kde.merkuro.calendar",
        "org.kde.korganizer",
        "org.gnome.Calendar",
    ],
    &[
        "org.kde.marknote",
        "org.kde.klevernotes",
        "org.kde.knotes",
        "org.gnome.Notes",
    ],
    &["systemsettings"],
];

pub fn add(preferences: &mut Preferences, apps: &Applications) {
    let installed = |names: &[&str]| {
        let mut ids = names.iter().map(|name| format!("{name}.desktop"));
        ids.find(|id| {
            let app = apps.by_id.get(id);
            app.is_some_and(|app| app.listed && app.can_launch)
        })
    };
    if let Some(app) = installed(&FILE_MANAGERS) {
        preferences.apps.entry(app).or_default().set_quick(true);
    }
    for app in SEARCH_ONLY.iter().filter_map(|names| installed(names)) {
        let rule = preferences.apps.entry(app).or_default();
        rule.set_search_only(true);
    }
    if let Some(app) = installed(&[DESKTOP_FILE_ID]) {
        preferences.apps.entry(app).or_default().blocked = true;
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::backend::model::Application;
    use std::sync::Arc;

    #[test]
    fn the_first_apps_are_the_installed_ones() {
        let installed = |names: &[&str]| {
            Applications::new(names.iter().map(|name| {
                Arc::new(Application {
                    id: format!("{name}.desktop"),
                    name: (*name).to_string(),
                    can_launch: true,
                    ..Application::default()
                })
            }))
        };
        let mut preferences = Preferences::default();
        let apps = [
            "thunar",
            "org.kde.dolphin",
            "org.kde.korganizer",
            "org.gnome.Calendar",
            "systemsettings",
            "org.example.Web",
            DESKTOP_FILE_ID,
        ];
        add(&mut preferences, &installed(&apps));
        let with = |matches: fn(&crate::backend::model::AppRule) -> bool| {
            let apps = preferences.apps.iter();
            let mut names: Vec<&str> = apps
                .filter(|(_, rule)| matches(rule))
                .filter_map(|(id, _)| id.strip_suffix(".desktop"))
                .collect();
            names.sort_unstable();
            names
        };
        assert_eq!(with(|rule| rule.quick), ["org.kde.dolphin"]);
        assert_eq!(
            with(|rule| rule.search_only),
            ["org.kde.korganizer", "systemsettings"]
        );
        assert_eq!(with(|rule| rule.blocked), [DESKTOP_FILE_ID]);
        assert_eq!(preferences.apps.len(), 4);

        let mut preferences = Preferences::default();
        add(&mut preferences, &installed(&[]));
        assert!(preferences.apps.is_empty());
    }
}
