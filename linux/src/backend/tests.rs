use super::controller::{setup_steps, typed_text};
use super::dbus_service::without_markup;
use super::delivery::{Target, targets};
use super::kwin::ScreenInfo;
use super::links::{Link, automatic_app, route_link, without_link_choices};
use super::model::{
    ActivationKind, AppRule, Appearance, Application, Applications, Collection, DESKTOP_FILE_ID,
    Desktop, Inventory, Places, Preferences, QUICK_ROW, Selection, SwitcherModel, UNSORTED_ROW,
    WindowInfo, Workspace, assigned_classes, build_model, desktop_targets, extra_desktops,
    free_desktop, inventory, local_window, matching_collection, own_desktops,
    replace_missing_desktops, resolve_activation, resolve_app, search_rank, sharing_collections,
    spread_collections, visible_collection,
};
use super::preferences::{
    Usage, default_shortcuts, normalize_shortcut_text, parse_preferences, preferences_json,
    read_json, without_options, write_json_atomic,
};
use crate::activity::{History, hour_now};
use crate::motion::{Feel, Feels, Kind};
use crate::platform::{BubblePlaces, Mark, QuickMode, Setup, Welcome, link_address};
use serde_json::{Map, Value, json};
use std::collections::{BTreeSet, HashMap};
use std::ffi::OsStr;
use std::os::unix::ffi::OsStrExt;
use std::path::PathBuf;
use std::slice::from_ref;
use std::sync::Arc;

const EDITOR_ID: &str = "org.example.Editor.desktop";
const WEB_ID: &str = "org.example.Web.desktop";
const NOTES_ID: &str = "org.example.Notes.desktop";

fn first_collection() -> Collection {
    Collection {
        id: "alpha".to_string(),
        name: "Studio".to_string(),
        desktop: "one".to_string(),
        ..Collection::default()
    }
}

fn second_collection() -> Collection {
    Collection {
        id: "beta".to_string(),
        name: "Research".to_string(),
        desktop: "two".to_string(),
        ..Collection::default()
    }
}

fn third_collection() -> Collection {
    Collection {
        id: "gamma".to_string(),
        name: "Review".to_string(),
        desktop: "three".to_string(),
        ..Collection::default()
    }
}

fn sample_preferences() -> Preferences {
    let mut prefs = parse_preferences(&Map::new());
    prefs.collections = vec![first_collection(), second_collection(), third_collection()];
    prefs.active = first_collection().id;
    prefs
}

fn sample_workspace() -> Workspace {
    Workspace {
        desktops: vec![
            Desktop {
                id: "one".to_string(),
                name: "Desktop 1".to_string(),
                position: 0,
            },
            Desktop {
                id: "two".to_string(),
                name: "Desktop 2".to_string(),
                position: 1,
            },
            Desktop {
                id: "three".to_string(),
                name: "Desktop 3".to_string(),
                position: 2,
            },
        ],
        visible_desktops: HashMap::from([
            ("DP-1".to_string(), "one".to_string()),
            ("DP-2".to_string(), "one".to_string()),
        ]),
        output_scales: HashMap::new(),
        legacy_desktop: "one".to_string(),
        activity: "activity".to_string(),
        independent_outputs: false,
    }
}

/// Choose the app for a link that was clicked in the active collection.
fn route(
    url: &str,
    prefs: &Preferences,
    work: &Workspace,
    state: &Inventory,
    fallbacks: &HashMap<String, String>,
) -> Link {
    route_link(url, &prefs.active, prefs, work, state, fallbacks)
}

fn opens_without_question(link: &Link) -> bool {
    link.error.is_empty() && !link.needs_consent
}

fn sample_apps() -> Vec<Application> {
    vec![
        Application {
            id: EDITOR_ID.to_string(),
            name: "Café Editor".to_string(),
            schemes: vec!["vscodium".to_string()],
            can_launch: true,
            ..Application::default()
        },
        Application {
            id: WEB_ID.to_string(),
            name: "Web Browser".to_string(),
            schemes: vec!["http".to_string(), "https".to_string()],
            can_launch: true,
            ..Application::default()
        },
        Application {
            id: NOTES_ID.to_string(),
            name: "Notes".to_string(),
            can_launch: true,
            ..Application::default()
        },
    ]
}

fn applications(apps: Vec<Application>) -> Applications {
    Applications::new(apps.into_iter().map(Arc::new))
}

fn sample_entries() -> Applications {
    applications(sample_apps())
}

fn sample_window(id: &str, app: &str, desktop: &str) -> WindowInfo {
    WindowInfo {
        id: id.to_string(),
        app_id: app.to_string(),
        title: "Duplicate".to_string(),
        output: "DP-1".to_string(),
        desktops: vec![desktop.to_string()],
        pid: 100,
        movable: true,
        ..WindowInfo::default()
    }
}

fn temp_dir() -> PathBuf {
    let dir = std::env::temp_dir().join(format!("dc-rust-test-{}", uuid::Uuid::new_v4().simple()));
    std::fs::create_dir_all(&dir).unwrap();
    dir
}

fn shared_fixtures_dir() -> PathBuf {
    let manifest_dir = PathBuf::from(env!("CARGO_MANIFEST_DIR"));
    let candidate = manifest_dir.join("../shared/fixtures");
    assert!(
        candidate.is_dir(),
        "Could not locate shared/fixtures relative to {}",
        manifest_dir.display()
    );
    candidate
}

#[test]
fn ranks_folded_queries() {
    assert_eq!(search_rank("Café", "cafe"), 0);
    assert_eq!(search_rank("Test Editor", "edi"), 1);
    assert_eq!(search_rank("Code Writer", "iter"), 2);
    assert_eq!(search_rank("Visual Studio Code", "vsc"), 3);
    assert_eq!(search_rank("Editor", "cloud"), -1);
}

#[test]
fn matches_exact_variants_and_rejects_shared_aliases() {
    let mut apps = sample_apps();
    let prof = "org.example.Editor.Profile.desktop";
    apps[0].startup_class = "EditorShared".to_string();
    apps[2].startup_class = "NotesClass".to_string();
    apps.push(Application {
        id: prof.to_string(),
        name: "Editor Personal".to_string(),
        startup_class: "EditorShared".to_string(),
        can_launch: true,
        ..Application::default()
    });
    let apps = applications(apps);
    let resolve = |window: &WindowInfo, rules: &HashMap<String, AppRule>| {
        resolve_app(window, &apps, &assigned_classes(&apps, rules))
    };

    let unresolved = sample_window("window-1", "EditorShared", "one");
    assert_eq!(resolve(&unresolved, &HashMap::new()), "kwin:editorshared");

    let mut exact = sample_window("window-2", prof, "one");
    exact.resource_name = "EditorShared".to_string();
    assert_eq!(resolve(&exact, &HashMap::new()), prof);

    let mut by_class = sample_window("window-4", "notesclass", "one");
    assert_eq!(resolve(&by_class, &HashMap::new()), NOTES_ID);
    by_class.resource_name = "org.example.Notes".to_string();
    assert_eq!(resolve(&by_class, &HashMap::new()), NOTES_ID);
    let nameless = sample_window("window-5", "", "one");
    assert_eq!(resolve(&nameless, &HashMap::new()), "window:window-5");

    let rule = AppRule {
        r#match: "PersonalClass".to_string(),
        ..AppRule::default()
    };
    let mut rules = HashMap::from([
        (prof.to_string(), rule.clone()),
        ("org.example.Removed.desktop".to_string(), rule.clone()),
    ]);
    let mut variant = sample_window("window-3", EDITOR_ID, "one");
    variant.resource_name = "PersonalClass".to_string();
    assert_eq!(resolve(&variant, &rules), prof);

    // Two applications with the same class: neither may take the window.
    rules.insert(WEB_ID.to_string(), rule);
    variant.app_id = "PersonalClass".to_string();
    assert_eq!(resolve(&variant, &rules), "kwin:personalclass");
}

#[test]
fn quick_and_search_only_stay_independent_of_membership() {
    let mut prefs = sample_preferences();
    prefs.apps.insert(
        WEB_ID.to_string(),
        AppRule {
            quick: true,
            collections: BTreeSet::from(["alpha".to_string()]),
            ..AppRule::default()
        },
    );
    prefs.apps.insert(
        EDITOR_ID.to_string(),
        AppRule {
            search_only: true,
            ..AppRule::default()
        },
    );
    let work = sample_workspace();
    let state = inventory(&sample_entries(), &HashMap::new(), &prefs, &work);
    let mut model = build_model(&prefs, &work, &state);
    assert_eq!(model.row("alpha").unwrap().items.len(), 1);
    assert_eq!(model.quick["alpha"][0].app, WEB_ID);
    assert!(model.row("beta").unwrap().items.is_empty());
    assert_eq!(model.items("alpha", "alpha", "cafe")[0].app, EDITOR_ID);
    assert_eq!(
        model.visible_rows("alpha", "alpha"),
        vec![
            QUICK_ROW.to_string(),
            "gamma".to_string(),
            "alpha".to_string(),
            "beta".to_string()
        ]
    );

    prefs.quick_mode = QuickMode::Hidden;
    model = build_model(&prefs, &work, &state);
    assert!(
        !model
            .visible_rows("alpha", "alpha")
            .contains(&QUICK_ROW.to_string())
    );
    assert_eq!(model.items("beta", "beta", "web")[0].app, WEB_ID);

    prefs.quick_mode = QuickMode::Merged;
    model = build_model(&prefs, &work, &state);
    assert_eq!(model.row("beta").unwrap().items[0].app, WEB_ID);
}

#[test]
fn an_app_that_is_only_found_by_searching_is_in_no_other_place() {
    let mut rule = AppRule {
        per_collection: Some(true),
        ..AppRule::default()
    };
    rule.assign("alpha", true);
    rule.set_quick(true);
    rule.set_search_only(true);
    assert!(rule.search_only && !rule.quick && rule.collections.is_empty());
    assert_eq!(rule.per_collection, Some(true));
    rule.assign("beta", true);
    assert!(!rule.search_only);
    rule.set_search_only(true);
    rule.set_quick(true);
    assert!(rule.quick && !rule.search_only);

    // A hidden app keeps its places for later. A new place shows it again.
    rule.assign("alpha", true);
    rule.blocked = true;
    rule.assign("beta", false);
    assert!(rule.blocked && rule.collections.contains("alpha"));
    rule.assign("beta", true);
    assert!(!rule.blocked);
}

#[test]
fn an_app_gets_exactly_the_places_that_it_was_dropped_on() {
    let mut rule = AppRule {
        per_collection: Some(true),
        ..AppRule::default()
    };
    rule.assign("alpha", true);
    rule.blocked = true;
    rule.set_places(BTreeSet::from(["beta".to_string()]), true, false);
    assert!(rule.quick && !rule.blocked && !rule.search_only);
    assert_eq!(rule.collections, BTreeSet::from(["beta".to_string()]));
    assert_eq!(rule.per_collection, Some(true));

    // Whoever is only found by searching is in no other place.
    rule.set_places(BTreeSet::from(["beta".to_string()]), true, true);
    assert!(rule.search_only && !rule.quick && rule.collections.is_empty());
    rule.set_places(BTreeSet::new(), false, false);
    assert!(!rule.search_only && !rule.quick && rule.collections.is_empty());
}

#[test]
fn the_example_search_shows_what_a_wider_search_is_good_for() {
    let mut prefs = sample_preferences();
    for (app, collection) in [(EDITOR_ID, "beta"), (NOTES_ID, "alpha")] {
        let mut rule = AppRule::default();
        rule.assign(collection, true);
        prefs.apps.insert(app.to_string(), rule);
    }
    let work = sample_workspace();
    let state = inventory(&sample_entries(), &HashMap::new(), &prefs, &work);
    let model = build_model(&prefs, &work, &state);
    // No app here starts like the one in the other collection.
    assert_eq!(model.search_example("alpha").as_deref(), Some("caf"));
    assert_eq!(model.search("alpha", "alpha", "caf", true).len(), 1);
    assert!(model.search("alpha", "alpha", "caf", false).is_empty());
    assert_eq!(model.search_example("beta").as_deref(), Some("not"));

    // Two letters find one here and one there.
    let mut entries = sample_apps();
    entries[2].name = "Calendar".to_string();
    let state = inventory(&applications(entries), &HashMap::new(), &prefs, &work);
    let model = build_model(&prefs, &work, &state);
    assert_eq!(model.search_example("alpha").as_deref(), Some("ca"));
    let names = |everywhere: bool| -> Vec<String> {
        let found = model.search("alpha", "alpha", "ca", everywhere);
        found.into_iter().map(|item| item.name).collect()
    };
    assert_eq!(names(false), ["Calendar"]);
    assert_eq!(names(true), ["Calendar", "Café Editor"]);

    prefs.apps.remove(EDITOR_ID);
    let model = build_model(&prefs, &work, &state);
    assert_eq!(model.search_example("alpha"), None);
}

#[test]
fn a_search_in_quick_access_finds_the_apps_of_the_collection_too() {
    let mut prefs = sample_preferences();
    let quick = AppRule {
        quick: true,
        ..AppRule::default()
    };
    prefs.apps.insert(WEB_ID.to_string(), quick);
    for (app, collection) in [(EDITOR_ID, "alpha"), (NOTES_ID, "beta")] {
        let mut rule = AppRule::default();
        rule.assign(collection, true);
        prefs.apps.insert(app.to_string(), rule);
    }
    let work = sample_workspace();
    let state = inventory(&sample_entries(), &HashMap::new(), &prefs, &work);
    let mut model = build_model(&prefs, &work, &state);
    let find = |model: &SwitcherModel, name: &str| {
        let items = model.items(QUICK_ROW, "alpha", name);
        items.into_iter().map(|item| item.app).collect::<Vec<_>>()
    };
    let name = |app: &str| state.apps[app].name.clone();
    for app in [WEB_ID, EDITOR_ID, NOTES_ID] {
        assert_eq!(find(&model, &name(app)), [app]);
    }
    model.search_all = false;
    assert_eq!(find(&model, &name(EDITOR_ID)), [EDITOR_ID]);
    assert!(find(&model, &name(NOTES_ID)).is_empty());
}

#[test]
fn displays_have_names_that_people_know() {
    let screens = [
        ("eDP-1", "0x1234"),
        ("DP-1", "Example 27"),
        ("DP-2", "Example 27"),
        ("HDMI-A-1", "Example 24 "),
        ("Virtual-1", ""),
    ];
    let screens = screens.map(|(name, model)| ScreenInfo {
        name: name.to_string(),
        model: model.to_string(),
        ..ScreenInfo::default()
    });
    assert_eq!(
        screens.each_ref().map(|screen| screen.label(&screens)),
        [
            "Built-in Display",
            "Example 27 (DP-1)",
            "Example 27 (DP-2)",
            "Example 24",
            "Virtual-1"
        ]
    );
}

#[test]
fn resolves_remote_search_and_preserves_duplicate_titles() {
    let mut prefs = sample_preferences();
    prefs.group_windows = true;
    prefs.apps.insert(
        EDITOR_ID.to_string(),
        AppRule {
            collections: BTreeSet::from(["beta".to_string()]),
            ..AppRule::default()
        },
    );
    let work = sample_workspace();
    let windows = HashMap::from([
        ("a".to_string(), sample_window("a", EDITOR_ID, "two")),
        ("b".to_string(), sample_window("b", EDITOR_ID, "two")),
    ]);
    let state = inventory(&sample_entries(), &windows, &prefs, &work);
    let model = build_model(&prefs, &work, &state);
    let results = model.items("alpha", "alpha", "cafe");
    assert_eq!(results.len(), 2);
    assert_eq!(results[0].collection, "beta");
    assert_eq!(results[1].window, "b");
    assert_ne!(results[0].token(), results[1].token());
    assert_eq!(
        resolve_activation(&results[1], &prefs, &work, &state, false).window,
        "b"
    );
}

#[test]
fn keeps_stale_instead_of_retargeting() {
    let mut prefs = sample_preferences();
    prefs.apps.insert(
        EDITOR_ID.to_string(),
        AppRule {
            collections: BTreeSet::from(["alpha".to_string()]),
            ..AppRule::default()
        },
    );
    let work = sample_workspace();
    let mut selected = sample_window("selected", EDITOR_ID, "one");
    selected.focus_order = 5;
    let sibling = sample_window("sibling", EDITOR_ID, "one");
    let mut state = inventory(
        &sample_entries(),
        &HashMap::from([
            (selected.id.clone(), selected.clone()),
            (sibling.id.clone(), sibling.clone()),
        ]),
        &prefs,
        &work,
    );
    let mut selection = Selection::default();
    selection.open(&build_model(&prefs, &work, &state), "alpha");
    assert_eq!(selection.selected.as_ref().unwrap().window, "selected");

    state = inventory(
        &sample_entries(),
        &HashMap::from([(sibling.id.clone(), sibling)]),
        &prefs,
        &work,
    );
    selection.refresh(&build_model(&prefs, &work, &state));
    assert_eq!(selection.selected.as_ref().unwrap().window, "selected");
    assert_eq!(
        resolve_activation(
            selection.selected.as_ref().unwrap(),
            &prefs,
            &work,
            &state,
            false
        )
        .kind,
        ActivationKind::Unavailable
    );
    assert!(selection.advance(1));
    assert_eq!(selection.selected.as_ref().unwrap().window, "sibling");
}

#[test]
fn uses_newly_mapped_window_instead_of_launching_again() {
    let mut prefs = sample_preferences();
    prefs.apps.insert(
        NOTES_ID.to_string(),
        AppRule {
            collections: BTreeSet::from(["alpha".to_string()]),
            per_collection: Some(true),
            ..AppRule::default()
        },
    );
    let work = sample_workspace();
    let remote = sample_window("remote", NOTES_ID, "two");
    let mut state = inventory(
        &sample_entries(),
        &HashMap::from([(remote.id.clone(), remote.clone())]),
        &prefs,
        &work,
    );
    let item = build_model(&prefs, &work, &state).rows[0].items[0].clone();
    assert!(item.window.is_empty());
    assert_eq!(
        resolve_activation(&item, &prefs, &work, &state, false).kind,
        ActivationKind::NewWindow
    );

    let local = sample_window("local", NOTES_ID, "one");
    state = inventory(
        &sample_entries(),
        &HashMap::from([(remote.id.clone(), remote), (local.id.clone(), local)]),
        &prefs,
        &work,
    );
    assert_eq!(
        resolve_activation(&item, &prefs, &work, &state, false).window,
        "local"
    );
}

#[test]
fn detects_actual_desktop_and_activity_membership() {
    let mut prefs = sample_preferences();
    let mut work = sample_workspace();
    prefs.collections[0]
        .desktops_by_output
        .insert("DP-2".to_string(), "two".to_string());
    prefs.apps.insert(
        EDITOR_ID.to_string(),
        AppRule {
            search_only: true,
            ..AppRule::default()
        },
    );
    let mut local = sample_window("local", EDITOR_ID, "two");
    local.output = "DP-2".to_string();
    let mut hidden = sample_window("hidden", EDITOR_ID, "one");
    hidden.activities.insert("other".to_string());

    assert!(!local_window(&local, &prefs.collections[0], &work));
    work.independent_outputs = true;
    work.visible_desktops
        .insert("DP-2".to_string(), "two".to_string());
    assert!(local_window(&local, &prefs.collections[0], &work));
    assert_eq!(
        desktop_targets(&prefs.collections[0], &work),
        work.visible_desktops
    );
    assert_eq!(matching_collection(&prefs, &work), "alpha");

    let state = inventory(
        &sample_entries(),
        &HashMap::from([
            (local.id.clone(), local.clone()),
            (hidden.id.clone(), hidden),
        ]),
        &prefs,
        &work,
    );
    assert!(!state.app_for_window.contains_key("hidden"));
    assert_eq!(
        build_model(&prefs, &work, &state).rows[0].items[0].window,
        "local"
    );
    local.sticky = true;
    assert!(local_window(&local, &third_collection(), &work));
}

/// What the switcher shows below an app: its text, its color and the exact places.
struct Notes {
    prefs: Preferences,
    work: Workspace,
    windows: HashMap<String, WindowInfo>,
}

impl Notes {
    fn new() -> Self {
        let mut prefs = sample_preferences();
        for (id, name, desktop) in [("delta", "Travel", "four"), ("epsilon", "Music", "five")] {
            prefs.collections.push(Collection {
                id: id.to_string(),
                name: name.to_string(),
                desktop: desktop.to_string(),
                ..Collection::default()
            });
        }
        let mut work = sample_workspace();
        for (id, number) in [("four", 4), ("five", 5), ("six", 6), ("seven", 7)] {
            work.desktops.push(Desktop {
                id: id.to_string(),
                name: format!("Desktop {number}"),
                position: number - 1,
            });
        }
        Self {
            prefs,
            work,
            windows: HashMap::new(),
        }
    }

    fn assign(&mut self, app: &str, collections: &[&str]) -> &mut AppRule {
        let rule = self.prefs.apps.entry(app.to_string()).or_default();
        for collection in collections {
            rule.assign(collection, true);
        }
        rule
    }

    fn open(&mut self, app: &str, output: &str, desktops: &[&str]) -> &mut WindowInfo {
        let id = format!("w{}", self.windows.len());
        let mut window = sample_window(&id, app, "");
        window.output = output.to_string();
        window.desktops = desktops.iter().map(ToString::to_string).collect();
        self.windows.entry(id).or_insert(window)
    }

    fn model(&self) -> (SwitcherModel, Inventory) {
        let state = inventory(&sample_entries(), &self.windows, &self.prefs, &self.work);
        (build_model(&self.prefs, &self.work, &state), state)
    }

    /// The first app that a search finds in a row, or its first app at all.
    fn note(&self, row: &str, query: &str) -> (String, Mark, String) {
        let (model, state) = self.model();
        let base = if row.starts_with('@') { "alpha" } else { row };
        let displays = [("DP-1", "Example 27"), ("DP-2", "Built-in Display")];
        let displays = displays.map(|(id, name)| (id.to_string(), name.to_string()));
        let places = Places {
            preferences: &self.prefs,
            workspace: &self.work,
            inventory: &state,
            displays: &displays,
        };
        let item = &model.items(row, base, query)[0];
        let note = places.note(item, row, (!query.is_empty()).then_some(base));
        (note.text, note.mark, note.detail)
    }

    fn label(&self, row: &str) -> (String, Mark) {
        let (text, mark, _) = self.note(row, "");
        (text, mark)
    }
}

fn label(text: &str, mark: Mark) -> (String, Mark) {
    (text.to_string(), mark)
}

#[test]
fn an_app_says_where_its_window_is() {
    let mut notes = Notes::new();
    notes.assign(NOTES_ID, &["alpha"]);
    assert_eq!(notes.label("alpha"), label("Not running", Mark::None));
    notes.open(NOTES_ID, "DP-2", &["one"]);
    assert_eq!(notes.label("alpha"), label("M2 D1", Mark::None));
    let (_, _, detail) = notes.note("alpha", "");
    assert_eq!(detail, "On Desktop 1 · Built-in Display.");
    notes.open(NOTES_ID, "DP-1", &["one"]);
    notes.open(NOTES_ID, "DP-1", &["one"]);
    assert_eq!(notes.label("alpha"), label("M1 D1, M2 D1", Mark::None));
    notes.open(NOTES_ID, "", &["one"]);
    assert_eq!(notes.label("alpha"), label("D1, M1 D1 +1", Mark::None));

    // The window is here, so the one in another collection does not matter.
    notes.windows.clear();
    notes.open(NOTES_ID, "DP-1", &["one"]);
    notes.open(NOTES_ID, "DP-1", &["two"]);
    assert_eq!(notes.label("alpha"), label("M1 D1", Mark::None));
    assert_eq!(notes.label("beta"), label("From Studio", Mark::Green));

    // The system knows which windows are on all desktops. They are never in the wrong place.
    notes.windows.clear();
    notes.open(NOTES_ID, "DP-1", &[]).sticky = true;
    assert_eq!(notes.label("alpha"), label("All desktops", Mark::None));
    assert_eq!(notes.label("beta"), label("All desktops", Mark::None));
    let (_, _, detail) = notes.note("beta", "");
    assert_eq!(detail, "On all desktops · Example 27.");
}

#[test]
fn an_app_with_its_window_elsewhere_names_the_collection() {
    let mut notes = Notes::new();
    notes.assign(NOTES_ID, &["alpha"]);
    notes.open(NOTES_ID, "DP-1", &["two"]);
    assert_eq!(
        notes.note("alpha", ""),
        (
            "In Research".to_string(),
            Mark::Red,
            "On Desktop 2 · Example 27. Ctrl+M moves it to Studio.".to_string()
        )
    );
    notes.open(NOTES_ID, "DP-1", &["three"]).movable = false;
    assert_eq!(
        notes.label("alpha"),
        label("In Research, Review", Mark::Red)
    );
    notes.open(NOTES_ID, "DP-1", &["four"]);
    assert_eq!(notes.label("alpha"), label("In 3 collections", Mark::Red));

    // No collection uses these desktops.
    notes.windows.clear();
    notes.open(NOTES_ID, "DP-1", &["six"]);
    assert_eq!(notes.label("alpha"), label("On desktop 6", Mark::Red));
    notes.open(NOTES_ID, "DP-1", &["seven"]);
    assert_eq!(notes.label("alpha"), label("On desktops 6, 7", Mark::Red));
}

#[test]
fn a_window_that_belongs_elsewhere_names_its_collection() {
    let mut notes = Notes::new();
    notes.assign(NOTES_ID, &["beta"]);
    notes.open(NOTES_ID, "DP-1", &["one"]);
    assert_eq!(
        notes.note("alpha", ""),
        (
            "From Research".to_string(),
            Mark::Green,
            "On Desktop 1 · Example 27. Ctrl+M moves it to Research.".to_string()
        )
    );
    let (model, _) = notes.model();
    assert_eq!(model.row("alpha").unwrap().items[0].move_collection, "beta");

    notes.assign(NOTES_ID, &["gamma"]);
    let two = label("From Research, Review", Mark::Green);
    assert_eq!(notes.label("alpha"), two);
    notes.assign(NOTES_ID, &["delta"]);
    let three = label("From 3 collections", Mark::Green);
    assert_eq!(notes.label("alpha"), three);

    notes.assign(NOTES_ID, &[]).set_search_only(true);
    assert_eq!(notes.label("alpha"), label("Only in search", Mark::Green));
}

#[test]
fn apps_without_a_place_are_a_row_before_the_first_collection() {
    // Studio has the editor, and the notes are in Quick Access. Nobody has sorted the browser, which has
    // a window in Research.
    let mut notes = Notes::new();
    notes.assign(EDITOR_ID, &["alpha"]);
    notes.assign(NOTES_ID, &[]).set_quick(true);
    notes.open(WEB_ID, "DP-1", &["two"]);
    let (model, _) = notes.model();
    let apps = |row: &str| -> Vec<String> {
        let base = if row.starts_with('@') { "alpha" } else { row };
        let items = model.items(row, base, "").into_iter();
        items.map(|item| item.app).collect()
    };
    assert_eq!(apps(UNSORTED_ROW), [WEB_ID]);
    assert_eq!(apps("alpha"), [EDITOR_ID]);
    // Its window makes it a guest of Research.
    assert_eq!(apps("beta"), [WEB_ID]);
    assert_eq!(apps("gamma"), [""; 0]);
    assert_eq!(apps(QUICK_ROW), [NOTES_ID]);

    // It is next to the first and to the last collection, and nowhere else.
    let rows =
        |row: &str| model.visible_rows(row, if row.starts_with('@') { "alpha" } else { row });
    assert_eq!(rows("alpha"), [QUICK_ROW, UNSORTED_ROW, "alpha", "beta"]);
    assert_eq!(rows("gamma"), [QUICK_ROW, "beta", "gamma", "delta"]);
    assert_eq!(
        rows("epsilon"),
        [QUICK_ROW, "delta", "epsilon", UNSORTED_ROW]
    );
    assert_eq!(
        rows(UNSORTED_ROW),
        [QUICK_ROW, "epsilon", UNSORTED_ROW, "alpha"]
    );

    // Every search finds it, and knows where its window is. A search in a row that is no collection also
    // finds the apps of the one on the screen.
    for everywhere in [true, false] {
        for row in ["alpha", "beta", UNSORTED_ROW, QUICK_ROW] {
            let base = if row.starts_with('@') { "alpha" } else { row };
            let found = model.search(row, base, "web", everywhere);
            assert_eq!(found.len(), 1, "{row}");
            assert_eq!(found[0].collection, "beta");
            let found = model.search(row, base, "cafe", everywhere);
            assert_eq!(
                found.len(),
                usize::from(everywhere || base == "alpha"),
                "{row}"
            );
        }
    }

    // A collection that is gone is no place.
    let has_row = |notes: &Notes| notes.model().0.has_row(UNSORTED_ROW, "alpha");
    notes.assign(WEB_ID, &["removed"]);
    assert!(has_row(&notes));
    // Nobody has to sort a hidden app, or one that is closed.
    notes.assign(WEB_ID, &[]).blocked = true;
    assert!(!has_row(&notes));
    notes.assign(WEB_ID, &[]).blocked = false;
    assert!(has_row(&notes));
    notes.windows.clear();
    assert!(!has_row(&notes));
    assert_eq!(notes.model().0.visible_rows("alpha", "alpha")[1], "epsilon");
}

#[test]
fn a_window_on_all_desktops_is_a_guest_nowhere() {
    let mut notes = Notes::new();
    notes.open(WEB_ID, "DP-1", &["two"]);
    notes.open(WEB_ID, "DP-1", &[]).sticky = true;
    let guests = |notes: &Notes| {
        let (model, _) = notes.model();
        let rows = model.rows.iter();
        rows.map(|row| row.items.len()).collect::<Vec<_>>()
    };
    assert_eq!(guests(&notes), [0; 5]);
    assert_eq!(notes.label(UNSORTED_ROW), label("All desktops", Mark::None));
    // If every window has a tile of its own, the other one has its place.
    notes.prefs.group_windows = true;
    assert_eq!(guests(&notes), [0, 1, 0, 0, 0]);
    // Somebody has put the app into Studio, so it is no longer waiting for a place.
    notes.prefs.group_windows = false;
    notes.assign(WEB_ID, &["alpha"]);
    assert_eq!(guests(&notes), [1; 5]);
}

#[test]
fn an_app_without_a_place_is_never_in_the_wrong_one() {
    let mut notes = Notes::new();
    notes.open(NOTES_ID, "DP-1", &["two"]);
    // Its own row says where the window is, also after a search. There is no place to move it to.
    for query in ["", "notes"] {
        let (text, mark, detail) = notes.note(UNSORTED_ROW, query);
        assert_eq!((text.as_str(), mark), ("In Research", Mark::None));
        assert_eq!(detail, "On Desktop 2 · Example 27.");
    }
    for query in ["", "notes"] {
        let (text, mark, detail) = notes.note("beta", query);
        assert_eq!((text.as_str(), mark), ("Not sorted yet", Mark::Green));
        assert_eq!(detail, "On Desktop 2 · Example 27.");
    }
    let (text, mark, _) = notes.note("alpha", "notes");
    assert_eq!((text.as_str(), mark), ("Switch to Research", Mark::Red));

    // No collection uses this desktop.
    notes.windows.clear();
    notes.open(NOTES_ID, "DP-1", &["six"]);
    for (row, query) in [
        (UNSORTED_ROW, ""),
        (UNSORTED_ROW, "notes"),
        ("alpha", "notes"),
    ] {
        let (text, mark, _) = notes.note(row, query);
        assert_eq!((text.as_str(), mark), ("On desktop 6", Mark::None));
    }

    // It opens a window wherever it is needed.
    notes.assign(NOTES_ID, &[]).per_collection = Some(true);
    for (row, query) in [
        (UNSORTED_ROW, ""),
        (UNSORTED_ROW, "notes"),
        ("alpha", "notes"),
    ] {
        let (text, mark, detail) = notes.note(row, query);
        assert_eq!((text.as_str(), mark), ("Running", Mark::None));
        assert!(detail.ends_with(" Choosing it opens a window here."));
    }

    // It does not need another one in the collection on the screen.
    notes.open(NOTES_ID, "DP-1", &["one"]);
    for query in ["", "notes"] {
        let (text, mark, detail) = notes.note(UNSORTED_ROW, query);
        assert_eq!((text.as_str(), mark), ("In Studio", Mark::None));
        assert!(!detail.contains("Choosing"), "{detail}");
    }
    // In the collection itself, it is a guest.
    let (text, mark, _) = notes.note("alpha", "notes");
    assert_eq!((text.as_str(), mark), ("Not sorted yet", Mark::Green));
}

#[test]
fn an_app_without_a_place_leads_to_its_window() {
    let mut notes = Notes::new();
    notes.open(NOTES_ID, "DP-1", &["three"]);
    notes.open(NOTES_ID, "DP-1", &["two"]);
    notes.open(NOTES_ID, "DP-1", &["six"]);
    // Where its window is and what happens to it, if this collection is on the screen.
    let chosen = |notes: &Notes, active: &str| {
        let (model, state) = notes.model();
        let mut items = model.items(UNSORTED_ROW, active, "");
        items.sort_by(|first, second| first.window.cmp(&second.window));
        let results = items.into_iter().map(|item| {
            let found = resolve_activation(&item, &notes.prefs, &notes.work, &state, false);
            let kind = format!("{:?} {}", found.kind, found.window);
            [item.collection, kind].join("/")
        });
        results.collect::<Vec<_>>()
    };
    // The first collection with a window, unless there is one here.
    assert_eq!(chosen(&notes, "alpha"), ["beta/Focus w1"]);
    assert_eq!(chosen(&notes, "beta"), ["beta/Focus w1"]);
    assert_eq!(chosen(&notes, "gamma"), ["gamma/Focus w0"]);
    // Every window has a place of its own, except for the one that is in no collection.
    notes.prefs.group_windows = true;
    let all = ["gamma/Focus w0", "beta/Focus w1", "alpha/Focus w2"];
    assert_eq!(chosen(&notes, "alpha"), all);
    notes.prefs.group_windows = false;
    notes.windows.retain(|id, _| id == "w2");
    assert_eq!(chosen(&notes, "beta"), ["beta/Focus w2"]);
    notes.assign(NOTES_ID, &[]).per_collection = Some(true);
    assert_eq!(chosen(&notes, "beta"), ["beta/NewWindow "]);
}

#[test]
fn the_keys_go_through_the_row_of_the_apps_without_a_place() {
    let mut notes = Notes::new();
    notes.assign(NOTES_ID, &[]).set_quick(true);
    notes.open(WEB_ID, "DP-1", &["two"]);
    let (model, _) = notes.model();
    let mut selection = Selection::default();
    selection.open(&model, "alpha");
    let mut go = |is_before: bool, active: &str| {
        let next = selection.next_row(&model, is_before).unwrap();
        selection.select_row(&model, &next, active);
        (selection.row.clone(), selection.base.clone())
    };
    let row = |row: &str, base: &str| (row.to_string(), base.to_string());
    // Up from the first collection, around to the last one, and back. It is seen from the screen.
    assert_eq!(go(true, "alpha"), row(UNSORTED_ROW, "alpha"));
    assert_eq!(go(true, "alpha"), row("epsilon", "epsilon"));
    assert_eq!(go(false, "alpha"), row(UNSORTED_ROW, "alpha"));
    assert_eq!(go(false, "alpha"), row("alpha", "alpha"));
    assert_eq!(go(false, "alpha"), row("beta", "beta"));

    // From Quick Access, everything goes on from the row before it.
    selection.select_row(&model, UNSORTED_ROW, "gamma");
    selection.select_row(&model, QUICK_ROW, "gamma");
    assert_eq!(selection.visible_rows(&model), [QUICK_ROW, UNSORTED_ROW]);
    assert_eq!(
        (&*selection.last_row, &*selection.base),
        (UNSORTED_ROW, "gamma")
    );
    assert_eq!(selection.next_row(&model, false).unwrap(), "alpha");
    assert_eq!(selection.next_row(&model, true).unwrap(), "epsilon");
}

#[test]
fn the_selection_leaves_a_row_that_is_gone() {
    let mut notes = Notes::new();
    notes.assign(NOTES_ID, &["gamma"]).set_quick(true);
    notes.open(WEB_ID, "DP-1", &["two"]);
    notes.open(WEB_ID, "DP-1", &["three"]);
    let (model, _) = notes.model();
    let mut selection = Selection::default();
    selection.open(&model, "alpha");
    selection.select_row(&model, UNSORTED_ROW, "alpha");
    let window = |selection: &Selection| selection.selected.as_ref().unwrap().window.clone();
    assert_eq!(window(&selection), "w0");
    // The desktops followed only now, and there is a window on the new ones.
    selection.update(&model, "gamma");
    assert_eq!((&*selection.row, &*selection.base), (UNSORTED_ROW, "gamma"));
    assert_eq!(window(&selection), "w1");

    // The app got a place. Quick Access stays, but the row before it is gone.
    let mut quick = selection.clone();
    quick.select_row(&model, QUICK_ROW, "gamma");
    notes.assign(WEB_ID, &["alpha"]);
    let (model, _) = notes.model();
    selection.update(&model, "gamma");
    assert_eq!((&*selection.row, &*selection.base), ("gamma", "gamma"));
    assert_eq!(selection.index, 0);
    quick.update(&model, "gamma");
    assert_eq!((&*quick.row, &*quick.last_row), (QUICK_ROW, "gamma"));
    // Without Quick Access, that row is back.
    notes.prefs.quick_mode = QuickMode::Hidden;
    let (model, _) = notes.model();
    quick.update(&model, "gamma");
    assert_eq!((&*quick.row, &*quick.base), ("gamma", "gamma"));

    // A removed collection.
    selection.open(&model, "delta");
    notes
        .prefs
        .collections
        .retain(|collection| collection.id != "delta");
    let (model, _) = notes.model();
    selection.update(&model, "beta");
    assert_eq!((&*selection.row, &*selection.last_row), ("beta", "beta"));
}

#[test]
fn quick_access_and_search_results_have_their_own_labels() {
    let mut notes = Notes::new();
    notes.assign(WEB_ID, &[]).set_quick(true);
    let label = |text: &str, mark: Mark| (text.to_string(), mark);
    assert_eq!(notes.label(QUICK_ROW), label("Quick Access", Mark::None));
    notes.open(WEB_ID, "DP-1", &["two"]);
    assert_eq!(notes.label(QUICK_ROW), label("Running", Mark::Blue));
    notes.prefs.quick_mode = QuickMode::Merged;
    assert_eq!(notes.label("alpha"), label("Running", Mark::Blue));

    // With a window in each collection, the app is at home in all of them.
    notes.prefs.quick_mode = QuickMode::Separate;
    notes.assign(WEB_ID, &[]).per_collection = Some(true);
    let (text, mark, detail) = notes.note(QUICK_ROW, "");
    assert_eq!((text.as_str(), mark), ("Running", Mark::Blue));
    assert!(detail.ends_with(". Choosing it opens a window here."));
    assert_eq!(notes.label("beta"), label("M1 D2", Mark::None));

    notes.assign(EDITOR_ID, &["beta"]).per_collection = Some(true);
    notes.open(EDITOR_ID, "DP-1", &["three"]);
    assert_eq!(notes.label("beta"), label("Running", Mark::None));
    let (text, mark, detail) = notes.note("alpha", "cafe");
    assert_eq!((text.as_str(), mark), ("Switch to Research", Mark::Red));
    assert_eq!(detail, "In Research. On Desktop 3 · Example 27.");
}

#[test]
fn browsers_and_file_managers_open_a_window_in_each_collection() {
    use super::desktop_entries::parse_desktop_text;
    let read = |categories: &str| {
        let text = format!("[Desktop Entry]\nType=Application\nName=A\nExec=a\n{categories}\n");
        let path = PathBuf::from("/usr/share/applications/a.desktop");
        let entry = parse_desktop_text("a.desktop", &path, &text, &[], &[]).unwrap();
        entry.app
    };
    let browser = read("Categories=GNOME;GTK;Network;WebBrowser;");
    let files = read("Categories=Qt;KDE;System;FileTools;FileManager;");
    for app in [&browser, &files] {
        assert!(app.per_collection);
    }
    for categories in ["Categories=FileTools;Network;", "Comment=WebBrowser;", ""] {
        assert!(!read(categories).per_collection, "{categories}");
    }

    let mut prefs = sample_preferences();
    assert!(prefs.per_collection(&browser));
    let mut rule = AppRule::default();
    rule.assign("alpha", true);
    prefs.apps.insert(browser.id.clone(), rule.clone());
    assert!(prefs.per_collection(&browser));
    rule.per_collection = Some(false);
    prefs.apps.insert(browser.id.clone(), rule);
    assert!(!prefs.per_collection(&browser));
}

#[test]
fn remembers_stable_selection_across_rows_and_search() {
    let mut prefs = sample_preferences();
    prefs.apps.insert(
        EDITOR_ID.to_string(),
        AppRule {
            collections: BTreeSet::from(["alpha".to_string()]),
            ..AppRule::default()
        },
    );
    prefs.apps.insert(
        WEB_ID.to_string(),
        AppRule {
            quick: true,
            ..AppRule::default()
        },
    );
    prefs.apps.insert(
        NOTES_ID.to_string(),
        AppRule {
            collections: BTreeSet::from(["alpha".to_string(), "beta".to_string()]),
            ..AppRule::default()
        },
    );
    let work = sample_workspace();
    let model = build_model(
        &prefs,
        &work,
        &inventory(&sample_entries(), &HashMap::new(), &prefs, &work),
    );
    let mut selection = Selection::default();
    selection.open(&model, "alpha");
    assert_eq!(selection.selected.as_ref().unwrap().app, EDITOR_ID);
    assert!(selection.advance(-1));
    assert_eq!(selection.selected.as_ref().unwrap().app, NOTES_ID);
    selection.select_row(&model, QUICK_ROW, "alpha");
    assert_eq!(selection.selected.as_ref().unwrap().app, WEB_ID);
    assert_eq!(selection.base, "alpha");
    selection.select_row(&model, "alpha", "alpha");
    assert_eq!(selection.selected.as_ref().unwrap().app, NOTES_ID);
    selection.search(&model, "cafe");
    assert_eq!(selection.selected.as_ref().unwrap().app, EDITOR_ID);
    selection.search(&model, "");
    assert_eq!(selection.selected.as_ref().unwrap().app, NOTES_ID);
}

#[test]
fn hidden_apps_are_nowhere() {
    let mut notes = Notes::new();
    notes.assign(EDITOR_ID, &["beta"]).blocked = true;
    notes.open(EDITOR_ID, "DP-1", &["one"]);
    notes.open("org.example.Unknown", "DP-1", &["one"]);
    let (model, _) = notes.model();
    // The other app has a window here, but nobody knows more about it.
    for row in [UNSORTED_ROW, "alpha"] {
        let items = model.items(row, "alpha", "");
        assert_eq!(items.len(), 1, "{row}");
        assert_eq!(items[0].window, "w1");
    }
    assert!(model.items("beta", "beta", "").is_empty());
    for row in [UNSORTED_ROW, "alpha", "beta"] {
        assert!(model.items(row, "alpha", "cafe").is_empty());
    }
}

#[test]
fn validates_links_and_rewrites_editor_scheme() {
    let mut prefs = sample_preferences();
    prefs.collections[0].editor = EDITOR_ID.to_string();
    prefs.collections[0].browser = WEB_ID.to_string();
    let id = "11b44bc2-63e3-4996-a6b3-2bffaf3526c9";
    prefs.routes.insert(id.to_string(), WEB_ID.to_string());
    let work = sample_workspace();
    let state = inventory(&sample_entries(), &HashMap::new(), &prefs, &work);
    let open = |url: &str| route(url, &prefs, &work, &state, &HashMap::new());

    let file = open("vscode://file/project/test.cpp:5:3");
    assert!(opens_without_question(&file));
    assert!(file.payload.starts_with("vscodium://"));
    // KDE decodes `%20` before it passes a link on.
    let spaced = open("vscode://file/project/my notes.md:5");
    assert!(opens_without_question(&spaced));
    assert_eq!(spaced.payload, "vscodium://file/project/my%20notes.md:5");

    // Sign-ins of extensions arrive this way, so the user decides instead of a dead click.
    for url in [
        "vscode://publisher.extension/signed-in?code=1",
        "vscode://file/%2e%2e/test",
        "vscode://vscode-remote/dev-container+test/path",
    ] {
        let link = open(url);
        assert!(link.error.is_empty(), "{url}: {}", link.error);
        assert!(link.needs_consent, "{url}");
        assert_eq!(link.app, EDITOR_ID);
    }

    let base = format!("desktop-collections://open/{id}");
    let page = open(&format!("{base}?url=https%3A%2F%2Fexample.test"));
    assert!(opens_without_question(&page));
    assert_eq!(page.app, WEB_ID);
    for url in [
        "vscode://file/path%0a".to_string(),
        format!("{base}?url=file%3A%2F%2F%2Ftmp%2Ftest"),
        format!("{base}?collection=alpha&collection=beta"),
        format!("{base}?url=desktop-collections%3A%2F%2Fopen%2Ffoo"),
    ] {
        assert!(!open(&url).error.is_empty(), "{url}");
    }
}

#[test]
fn links_belong_to_the_collection_that_is_visible() {
    let mut prefs = sample_preferences();
    let mut work = sample_workspace();
    let show = |work: &mut Workspace, left: &str, right: &str| {
        work.visible_desktops = HashMap::from([
            ("DP-1".to_string(), left.to_string()),
            ("DP-2".to_string(), right.to_string()),
        ]);
    };
    assert_eq!(visible_collection(&prefs, &work, "DP-1"), "alpha");
    show(&mut work, "two", "two");
    assert_eq!(visible_collection(&prefs, &work, "DP-1"), "beta");
    // No collection has this desktop.
    show(&mut work, "four", "four");
    assert_eq!(visible_collection(&prefs, &work, "DP-1"), "alpha");

    // With a desktop for each screen, the screen with the keyboard focus counts.
    work.independent_outputs = true;
    show(&mut work, "three", "two");
    assert_eq!(visible_collection(&prefs, &work, "DP-1"), "gamma");
    assert_eq!(visible_collection(&prefs, &work, "DP-2"), "beta");

    // Two collections share this desktop: the active one wins, then the one that fits all screens.
    let desktops = |left: &str, right: &str| {
        HashMap::from([
            ("DP-1".to_string(), left.to_string()),
            ("DP-2".to_string(), right.to_string()),
        ])
    };
    prefs.collections[1].desktops_by_output = desktops("three", "one");
    prefs.collections[2].desktops_by_output = desktops("three", "two");
    assert_eq!(visible_collection(&prefs, &work, "DP-1"), "gamma");
    prefs.active = "beta".to_string();
    assert_eq!(visible_collection(&prefs, &work, "DP-1"), "beta");
}

#[test]
fn automatic_is_the_app_that_opens_all_links_without_a_choice() {
    let mut prefs = sample_preferences();
    prefs.collections[0].browser = "org.example.Other.desktop".to_string();
    let work = sample_workspace();
    let mut apps = sample_apps();
    apps[2].schemes = vec!["cursor".to_string()];
    let state = inventory(&applications(apps), &HashMap::new(), &prefs, &work);
    let mut previous = HashMap::new();
    let automatic = |editor: bool, prefs: &Preferences, previous: &HashMap<String, String>| {
        let undecided = without_link_choices(prefs);
        automatic_app(editor, "alpha", &undecided, &work, &state, previous)
    };
    assert_eq!(automatic(false, &prefs, &previous), None);
    previous.insert("https".to_string(), WEB_ID.to_string());
    assert_eq!(automatic(false, &prefs, &previous).as_deref(), Some(WEB_ID));

    // Every kind of link had its own editor, until one belongs to the collection.
    previous.insert("vscodium".to_string(), EDITOR_ID.to_string());
    previous.insert("cursor".to_string(), NOTES_ID.to_string());
    assert_eq!(automatic(true, &prefs, &previous), None);
    let mut rule = AppRule::default();
    rule.assign("alpha", true);
    prefs.apps.insert(NOTES_ID.to_string(), rule);
    assert_eq!(
        automatic(true, &prefs, &previous).as_deref(),
        Some(NOTES_ID)
    );
}

#[test]
fn a_link_opens_in_the_collection_where_it_was_clicked() {
    let mut prefs = sample_preferences();
    prefs.collections[1].browser = WEB_ID.to_string();
    let work = sample_workspace();
    let state = inventory(&sample_entries(), &HashMap::new(), &prefs, &work);
    for url in ["https://example.test/", "file:///srv/page.html"] {
        let link = route_link(url, "beta", &prefs, &work, &state, &HashMap::new());
        assert_eq!([link.app.as_str(), &link.collection], [WEB_ID, "beta"]);
        assert_eq!(link.payload, url);
    }
}

#[test]
fn a_link_has_the_previous_app_as_its_second_target() {
    let previous = "previous-editor.desktop";
    let mut prefs = sample_preferences();
    prefs.collections[0].editor = EDITOR_ID.to_string();
    let work = sample_workspace();
    let mut apps = sample_apps();
    apps.push(Application {
        id: previous.to_string(),
        name: "Previous Editor".to_string(),
        schemes: vec!["vscode".to_string()],
        can_launch: true,
        ..Application::default()
    });
    let windows = HashMap::from([("w".to_string(), sample_window("w", previous, "two"))]);
    let state = inventory(&applications(apps), &windows, &prefs, &work);
    let order = |fallbacks: &HashMap<String, String>| {
        let link = route("vscode://file/a.rs", &prefs, &work, &state, fallbacks);
        let describe = |target: Target| (target.app, target.address, target.running);
        let targets = targets(&link, &state).into_iter();
        targets.map(describe).collect::<Vec<_>>()
    };

    // Each one gets the address with the scheme that it knows.
    let chosen = (
        EDITOR_ID.to_string(),
        "vscodium://file/a.rs".to_string(),
        false,
    );
    let second = (previous.to_string(), "vscode://file/a.rs".to_string(), true);
    let fallbacks = |app: &str| HashMap::from([("vscode".to_string(), app.to_string())]);
    assert_eq!(order(&fallbacks(previous)), [chosen.clone(), second]);
    for useless in [EDITOR_ID, NOTES_ID, "removed.desktop", ""] {
        assert_eq!(order(&fallbacks(useless)), from_ref(&chosen), "{useless}");
    }
}

#[test]
fn turns_the_path_of_a_web_page_into_an_address() {
    let address = |bytes: &[u8]| link_address(OsStr::from_bytes(bytes));
    assert_eq!(
        address("/srv/Übung #1 100%.html".as_bytes()),
        "file:///srv/%C3%9Cbung%20%231%20100%25.html"
    );
    // Linux allows names that are no text.
    assert_eq!(address(b"/srv/\xFF.html"), "file:///srv/%FF.html");
    for link in [
        "https://example.test/a b",
        "file:///srv/a.html",
        "page.html",
    ] {
        assert_eq!(address(link.as_bytes()), link);
    }
}

#[test]
fn a_link_cannot_put_markup_into_a_notification() {
    assert_eq!(
        without_markup("vscode://x/?a=<b>1</b>&b"),
        "vscode://x/?a=&lt;b&gt;1&lt;/b&gt;&amp;b"
    );
}

#[test]
fn keeps_usage_local_and_bounded() {
    let mut usage = Usage::default();
    usage.load(&Map::new());
    for _ in 0..1040 {
        usage.record(EDITOR_ID);
    }
    assert!(usage.count(EDITOR_ID) < 1000);
    for i in 0..400 {
        usage.record(&i.to_string());
    }
    let serialized = usage.json();
    assert_eq!(serialized["counts"].as_object().unwrap().len(), 256);
    assert!(
        !serde_json::to_string(&Value::Object(serialized))
            .unwrap()
            .contains(EDITOR_ID)
    );
}

#[test]
fn resetting_the_settings_keeps_collections_apps_and_statistics() {
    let fresh = preferences_json(&parse_preferences(&Map::new()));
    // Everything is different from the beginning.
    let mut chosen = preferences_json(&sample_preferences());
    for (key, value) in &mut chosen {
        match value {
            Value::Bool(on) => *on = !*on,
            Value::Number(number) if key != "version" => {
                *value = json!(number.as_f64().unwrap() - 0.1);
            }
            _ => {}
        }
    }
    let shortcuts = chosen["shortcuts"].as_object_mut().unwrap();
    for (_, shortcut) in shortcuts.iter_mut() {
        *shortcut = json!("Meta+F9");
    }
    let places = json!({ "places": { "alpha": { "x": 0.5, "y": 0.5 } }, "appSize": 90.0 });
    let rules = json!({ EDITOR_ID: { "quick": true, "name": "Pen" } });
    for (key, value) in [
        ("quickMode", json!("merged")),
        ("appearance", json!("dark")),
        ("browserFamily", json!("firefox")),
        ("autoManageDesktops", json!(true)),
        ("bubblePlaces", places),
        (
            "motion",
            json!({ "lean": { "time": 0.9, "strength": 0.5 } }),
        ),
        ("apps", rules),
        ("routes", json!({ "notes": NOTES_ID })),
    ] {
        chosen.insert(key.to_owned(), value);
    }
    let chosen = preferences_json(&parse_preferences(&chosen));

    let reset = preferences_json(&without_options(&parse_preferences(&chosen)));
    let kept = [
        "version",
        "collections",
        "active",
        "apps",
        "routes",
        "bubblePlaces",
        "appearance",
        "track",
        "shortcutsEnabled",
        "keepRunningInBackground",
    ];
    for (key, value) in &chosen {
        let expected = if kept.contains(&key.as_str()) {
            Some(value)
        } else {
            assert_ne!(Some(value), fresh.get(key), "{key} is no test");
            fresh.get(key)
        };
        assert_eq!(reset.get(key), expected, "{key}");
    }
}

#[test]
fn a_forgotten_app_leaves_nothing_behind() {
    let mut preferences = sample_preferences();
    let before = preferences.clone();
    for app in [EDITOR_ID, WEB_ID] {
        preferences
            .apps
            .entry(app.into())
            .or_default()
            .set_quick(true);
        preferences.routes.insert(format!("link-{app}"), app.into());
    }
    preferences.collections[0].editor = EDITOR_ID.into();
    preferences.collections[0].browser = WEB_ID.into();

    preferences.forget(EDITOR_ID);
    assert!(!preferences.apps.contains_key(EDITOR_ID));
    assert!(!preferences.routes.values().any(|app| app == EDITOR_ID));
    assert_eq!(preferences.collections[0].editor, "");
    // Other apps keep everything.
    assert!(preferences.apps[WEB_ID].quick);
    assert!(preferences.routes.values().any(|app| app == WEB_ID));
    assert_eq!(preferences.collections[0].browser, WEB_ID);
    assert_eq!(preferences.collections.len(), before.collections.len());

    let mut usage = Usage::default();
    usage.load(&Map::new());
    for app in [EDITOR_ID, WEB_ID, EDITOR_ID, WEB_ID, WEB_ID] {
        usage.record(app);
    }
    let today = *usage.history().counts_by_day.keys().next().unwrap();
    // Something from before the journal stays in the day, because nobody knows which app that was.
    usage.remove(EDITOR_ID, &HashMap::from([(today, 1)]));
    assert_eq!((usage.count(EDITOR_ID), usage.count(WEB_ID)), (0, 3));
    let history = usage.history();
    assert_eq!((history.total, history.counts_by_day[&today]), (4, 4));
    usage.remove(WEB_ID, &HashMap::from([(today, 3)]));
    assert_eq!(usage.history().total, 1);
}

#[test]
fn the_welcome_window_sets_up_only_what_is_chosen() {
    let chosen = Welcome::default();
    let nothing = Welcome {
        shortcuts: false,
        autostart: false,
        links: false,
        track: false,
        updates: false,
    };
    let new = Setup::default();
    let links_on = &["links-enable", "web", "editor", "application"][..];
    assert_eq!(
        setup_steps(chosen, &new),
        [&["autostart", "on"][..], links_on]
    );
    assert!(setup_steps(nothing, &new).is_empty());

    // After a factory reset, all of it can still be on.
    let used = Setup {
        autostart: true,
        updates: true,
        web: true,
        editor: true,
        ..Setup::default()
    };
    assert_eq!(
        setup_steps(chosen, &used),
        [links_on, &["updates", "off"][..]]
    );
    assert_eq!(
        setup_steps(nothing, &used),
        [
            &["autostart", "off"][..],
            &["links-disable"][..],
            &["updates", "off"][..]
        ]
    );
}

#[test]
fn migrates_usage_without_inventing_dates() {
    let mut source = Usage::default();
    assert!(!source.load(&Map::new()));
    source.record(EDITOR_ID);
    let mut legacy = source.json();
    legacy.remove("days");
    legacy.remove("activations");
    let mut restored = Usage::default();
    assert!(restored.load(&legacy));
    assert_eq!(restored.count(EDITOR_ID), 1);
    assert_eq!(restored.history().total, 1);
    assert_eq!(restored.history().counts_by_day, HashMap::new());

    restored.record(EDITOR_ID);
    assert!(source.load(&restored.json()));
    let history = source.history();
    let editor = source.place(EDITOR_ID, "alpha").unwrap();
    assert_eq!(history.total, 2);
    assert_eq!(history.counts_by_app, [(editor.app, 2)].into());
    assert_eq!(history.counts_by_day, [(hour_now() / 24, 1)].into());
    assert_eq!(editor.collection, Some(source.key("alpha")));
    assert_eq!(source.place("window:5", "alpha"), None);
    source.clear();
    assert_eq!(source.history(), History::default());
    assert_ne!(source.key(EDITOR_ID), editor.app);
}

#[test]
fn preserves_appearance_and_defaults_older_settings_to_system() {
    assert_eq!(
        parse_preferences(&Map::new()).appearance,
        Appearance::System
    );
    let mut bad = Map::new();
    bad.insert("appearance".to_string(), json!("unexpected"));
    assert_eq!(parse_preferences(&bad).appearance, Appearance::System);
    for appearance in [Appearance::System, Appearance::Light, Appearance::Dark] {
        let settings = Preferences {
            appearance,
            ..Preferences::default()
        };
        assert_eq!(
            parse_preferences(&preferences_json(&settings)).appearance,
            appearance
        );
    }
}

#[test]
fn round_trips_collection_assignments_and_shortcuts() {
    let mut prefs = sample_preferences();
    prefs.collections[0]
        .desktops_by_output
        .insert("DP-2".to_string(), "two".to_string());
    prefs
        .shortcuts
        .insert("switcher".to_string(), String::new());
    prefs.apps.insert(
        EDITOR_ID.to_string(),
        AppRule {
            collections: BTreeSet::from(["beta".to_string()]),
            name: "Code Work".to_string(),
            quick: true,
            ..AppRule::default()
        },
    );
    prefs.track = false;
    let saved = parse_preferences(&preferences_json(&prefs));
    assert_eq!(saved.collections[0].desktops_by_output["DP-2"], "two");
    assert_eq!(saved.shortcuts["switcher"], "");
    assert_eq!(saved.apps[EDITOR_ID].name, "Code Work");
    assert!(saved.apps[EDITOR_ID].quick);
    assert!(!saved.track);
}

#[test]
fn uses_updated_shortcut_defaults() {
    let defaults = default_shortcuts();
    assert_eq!(defaults["switcher"], "Meta+Tab");
    assert_eq!(defaults["settings"], "Meta+Ctrl+Up");
    assert_eq!(defaults["previous"], "Meta+Ctrl+F5");
    assert_eq!(normalize_shortcut_text("Ctrl+Meta+Up"), "Meta+Ctrl+Up");
    assert_eq!(normalize_shortcut_text("  super + tab  "), "Meta+Tab");
    assert_eq!(
        normalize_shortcut_text("Control+Shift+pageup"),
        "Ctrl+Shift+PgUp"
    );
    assert_eq!(normalize_shortcut_text("Meta++"), "Meta++");
    assert_eq!(normalize_shortcut_text("Meta + +"), "Meta++");
    assert_eq!(normalize_shortcut_text("win+enter"), "Meta+Return");
    assert_eq!(normalize_shortcut_text(""), "");

    let mut settings = parse_preferences(&Map::new());
    assert!(settings.keep_running_in_background);
    settings.keep_running_in_background = false;
    let restored = parse_preferences(&preferences_json(&settings));
    assert!(!restored.keep_running_in_background);

    let legacy_map = json!({ "shortcuts": { "settings": "Ctrl+Meta+Up" } })
        .as_object()
        .cloned()
        .unwrap();
    let legacy_order = parse_preferences(&legacy_map);
    assert_eq!(legacy_order.shortcuts["settings"], "Meta+Ctrl+Up");
}

#[test]
fn the_app_itself_stays_hidden_after_an_update() {
    let own = format!("{DESKTOP_FILE_ID}.desktop");
    let old = read_settings(r#"{"version": 1, "apps": {}}"#);
    assert!(old.apps[&own].blocked);
    // From then on, it is up to the user.
    let mut chosen = old;
    chosen.apps.remove(&own);
    let saved = preferences_json(&chosen);
    assert!(!parse_preferences(&saved).apps.contains_key(&own));
}

fn read_settings(text: &str) -> Preferences {
    parse_preferences(
        serde_json::from_str::<Value>(text)
            .unwrap()
            .as_object()
            .unwrap(),
    )
}

#[test]
fn settings_contain_only_decisions_of_the_user() {
    // Version 1 wrote `false` for every app, although nobody had decided that.
    let old = read_settings(
        r#"{"version": 1, "apps": {
            "a.desktop": {"perCollection": false, "allDesktops": true},
            "b.desktop": {"perCollection": true}
        }}"#,
    );
    let decisions = |settings: &Preferences| {
        ["a.desktop", "b.desktop"].map(|app| settings.apps[app].per_collection)
    };
    assert_eq!(decisions(&old), [None, Some(true)]);
    assert_eq!(old.auto_manage_desktops, None);

    let saved = preferences_json(&old);
    assert_eq!(saved["version"], 2);
    assert!(saved["apps"]["a.desktop"].get("perCollection").is_none());
    assert!(saved["apps"]["a.desktop"].get("allDesktops").is_none());
    assert!(saved.get("autoManageDesktops").is_none());
    assert_eq!(decisions(&parse_preferences(&saved)), [None, Some(true)]);

    let new = read_settings(
        r#"{"version": 2, "apps": {
            "a.desktop": {"perCollection": false}, "b.desktop": {}
        }}"#,
    );
    assert_eq!(decisions(&new), [Some(false), None]);
    let saved = parse_preferences(&preferences_json(&new));
    assert_eq!(decisions(&saved), [Some(false), None]);

    // The user could see and change this option, so both values count.
    for decision in [true, false] {
        let text = format!(r#"{{"version": 1, "autoManageDesktops": {decision}}}"#);
        let settings = parse_preferences(&preferences_json(&read_settings(&text)));
        assert_eq!(settings.auto_manage_desktops, Some(decision));
    }
}

#[test]
fn old_sizes_become_relative() {
    let sizes = |text: &str| {
        let settings = read_settings(text);
        (settings.usage_range, settings.fit_range)
    };
    let usual = ([0.7, 1.3], [1.0, 2.0]);
    assert_eq!(sizes("{}"), usual);
    assert_eq!(
        sizes(r#"{"version": 1, "usageMin": 0.8, "usageMax": 1.25, "iconMin": 32, "iconMax": 56}"#),
        usual
    );
    assert_eq!(
        sizes(r#"{"version": 1, "usageMin": 0.6, "usageMax": 1.4, "iconMin": 45, "iconMax": 80}"#),
        ([0.6, 1.4], [0.7, 1.25])
    );
    assert_eq!(
        sizes(r#"{"version": 1, "iconMin": 20, "iconMax": 40}"#),
        ([0.7, 1.3], [0.5, 1.0])
    );
    assert_eq!(
        sizes(r#"{"version": 2, "usageMin": 0.8, "usageMax": 1.25, "fitMin": 0.62, "fitMax": 9}"#),
        ([0.8, 1.25], [0.6, 3.0])
    );
    let mut settings = parse_preferences(&Map::new());
    settings.usage_range = [0.15, 2.95];
    settings.fit_range = [0.55, 1.05];
    let saved = parse_preferences(&preferences_json(&settings));
    assert_eq!(saved.usage_range, settings.usage_range);
    assert_eq!(saved.fit_range, settings.fit_range);
}

#[test]
fn an_unused_desktop_comes_before_a_new_one() {
    let mut prefs = sample_preferences();
    let mut work = sample_workspace();
    assert_eq!(free_desktop(&prefs, &work), None);
    prefs.collections.pop();
    assert_eq!(free_desktop(&prefs, &work).as_deref(), Some("three"));
    // The user chose it for one display.
    let output = "DP-2".to_string();
    let chosen = &mut prefs.collections[0].desktops_by_output;
    chosen.insert(output.clone(), "three".to_string());
    assert_eq!(free_desktop(&prefs, &work), None);
    work.desktops.clear();
    assert_eq!(free_desktop(&prefs, &work), None);
}

#[test]
fn a_collection_takes_only_its_own_desktops_along() {
    let mut prefs = sample_preferences();
    let mut work = sample_workspace();
    work.desktops.push(Desktop {
        id: "spare".to_string(),
        name: "Mine".to_string(),
        position: 3,
    });
    assert_eq!(own_desktops(&prefs, &work, "beta"), ["two"]);
    assert_eq!(own_desktops(&prefs, &work, "unknown"), [""; 0]);

    // Another collection uses this desktop on one display.
    let output = "DP-2".to_string();
    let chosen = &mut prefs.collections[0].desktops_by_output;
    chosen.insert(output, "two".to_string());
    assert_eq!(own_desktops(&prefs, &work, "beta"), [""; 0]);
    assert_eq!(own_desktops(&prefs, &work, "alpha"), ["one"]);

    // One desktop always stays.
    work.desktops.truncate(1);
    assert_eq!(own_desktops(&prefs, &work, "alpha"), [""; 0]);
}

#[test]
fn matching_makes_as_many_desktops_as_collections() {
    let mut prefs = sample_preferences();
    let mut work = sample_workspace();
    let desktops = |prefs: &Preferences| -> Vec<String> {
        let collections = prefs.collections.iter();
        collections
            .map(|collection| collection.desktop.clone())
            .collect()
    };
    for (position, id) in [(3, "four"), (4, "five")] {
        work.desktops.push(Desktop {
            id: id.to_string(),
            name: format!("Desktop {}", position + 1),
            position,
        });
    }
    // Desktops that nobody uses go first, whatever their place.
    prefs.collections[1].desktop = "five".to_string();
    assert_eq!(extra_desktops(&prefs, &work), ["two", "four"]);
    spread_collections(&mut prefs, &work);
    assert_eq!(desktops(&prefs), ["one", "five", "three"]);
    assert_eq!(sharing_collections(&prefs, &work), [""; 0]);

    // Collections that share a desktop get one of their own, and the first one keeps it.
    prefs.collections[1].desktop = "one".to_string();
    prefs.collections[2].desktop = "gone".to_string();
    work.desktops.truncate(2);
    assert_eq!(extra_desktops(&prefs, &work), [""; 0]);
    spread_collections(&mut prefs, &work);
    assert_eq!(desktops(&prefs), ["one", "two", "gone"]);
    assert_eq!(sharing_collections(&prefs, &work), ["Review"]);
}

#[test]
fn as_many_desktops_as_collections_cost_no_display_its_own() {
    let mut work = sample_workspace();
    work.independent_outputs = true;
    work.desktops = (1..=7)
        .map(|i| Desktop {
            id: format!("d{i}"),
            name: format!("D{i}"),
            position: i - 1,
        })
        .collect();
    let mut prefs = sample_preferences();
    for (index, collection) in prefs.collections.iter_mut().enumerate() {
        collection.desktop = format!("d{}", index + 1);
        let second = format!("d{}", index + 4);
        collection.desktops_by_output = HashMap::from([("DP-2".to_string(), second)]);
    }
    assert_eq!(extra_desktops(&prefs, &work), ["d7"]);
    // Unless all displays show the same desktop.
    work.independent_outputs = false;
    assert_eq!(extra_desktops(&prefs, &work), ["d4", "d5", "d6", "d7"]);
}

#[test]
fn a_collection_gets_another_desktop_if_its_own_is_gone() {
    let mut prefs = sample_preferences();
    let mut work = sample_workspace();
    let desktops = |prefs: &Preferences| -> Vec<String> {
        let collections = prefs.collections.iter();
        collections.map(|other| other.desktop.clone()).collect()
    };
    assert!(!replace_missing_desktops(&mut prefs, &work));

    // One that nobody uses comes first. The choice for a display falls back to the desktop of the collection.
    work.desktops.remove(1);
    work.desktops.push(Desktop {
        id: "four".to_string(),
        name: "Mine".to_string(),
        position: 2,
    });
    let chosen = &mut prefs.collections[0].desktops_by_output;
    chosen.insert("DP-1".to_string(), "two".to_string());
    chosen.insert("DP-2".to_string(), "three".to_string());
    assert!(replace_missing_desktops(&mut prefs, &work));
    assert_eq!(desktops(&prefs), ["one", "four", "three"]);
    let chosen = &prefs.collections[0].desktops_by_output;
    assert_eq!(chosen.len(), 1);
    assert_eq!(chosen["DP-2"], "three");
    assert!(!replace_missing_desktops(&mut prefs, &work));

    // Without a free one, collections share a desktop.
    work.desktops.truncate(1);
    assert!(replace_missing_desktops(&mut prefs, &work));
    assert_eq!(desktops(&prefs), ["one", "one", "one"]);

    // Nothing changes while nobody knows the desktops.
    let before = prefs.clone();
    work.desktops.clear();
    assert!(!replace_missing_desktops(&mut prefs, &work));
    assert!(prefs == before);
}

#[test]
fn collections_keep_their_color() {
    // Older files have none.
    let old = read_settings(
        r#"{"collections": [
            {"id": "a", "name": "Work"}, {"id": "b", "name": "Private", "color": 0}, {"id": "c", "name": "Music"}
        ]}"#,
    );
    let colors = |settings: &Preferences| -> Vec<usize> {
        settings
            .collections
            .iter()
            .map(|other| other.color)
            .collect()
    };
    assert_eq!(colors(&old), [1, 0, 2]);
    let mut settings = parse_preferences(&preferences_json(&old));
    assert_eq!(colors(&settings), [1, 0, 2]);
    settings.collections.remove(0);
    assert_eq!(settings.unused_color(), 1);
    assert_eq!(colors(&settings), [0, 2]);
}

#[test]
fn animations_keep_their_numbers() {
    let read = |file: Value| read_settings(&file.to_string()).motion;
    let feel = |time, strength| Feel { time, strength };
    // Usually nobody has changed any.
    let mut settings = read_settings("{}");
    assert_eq!(settings.motion, Feels::new());
    assert!(preferences_json(&settings).get("motion").is_none());

    settings.motion = Feels::from([(Kind::Lean, feel(0.9, 0.5)), (Kind::Wave, feel(12.5, 0.0))]);
    let saved = preferences_json(&settings);
    assert_eq!(
        saved["motion"],
        json!({ "lean": { "time": 0.9, "strength": 0.5 }, "wave": { "time": 12.5, "strength": 0.0 } })
    );
    assert_eq!(parse_preferences(&saved).motion, settings.motion);

    // Whatever is wrong in the file does no harm.
    let damaged = json!({
        "lean": { "time": 99, "strength": -1 },
        "highlight": { "strength": 0.8 },
        "click": { "time": "fast" },
        "page": 7,
        "wave": { "time": 0 },
        "unknown": { "time": 1 },
    });
    let expected = Feels::from([
        (Kind::Lean, feel(1.5, 0.0)),
        (Kind::Highlight, feel(0.35, 0.8)),
        (Kind::Wave, feel(2.0, 1.0)),
    ]);
    assert_eq!(read(json!({ "motion": damaged })), expected);
    for nothing in [json!(7), json!([]), json!("fast"), Value::Null] {
        assert_eq!(read(json!({ "motion": nothing })), Feels::new());
    }
}

#[test]
fn bubbles_stay_where_somebody_has_put_them() {
    // Usually nobody has.
    let mut settings = read_settings(r#"{"collections": [{"id": "a", "name": "Work"}]}"#);
    assert_eq!(settings.bubble_places, BubblePlaces::default());
    assert!(preferences_json(&settings).get("bubblePlaces").is_none());

    let chosen = |places: &[(&str, [f64; 2])]| BubblePlaces {
        places: places
            .iter()
            .map(|(key, place)| (key.to_string(), *place))
            .collect(),
        app_size: 0.1,
    };
    // Only bubbles that there are have a place.
    let places = chosen(&[
        ("a", [0.25, 0.5]),
        (BubblePlaces::QUICK, [1.0, 0.0]),
        (BubblePlaces::HIDDEN, [0.125, 0.75]),
        (BubblePlaces::UNSORTED, [0.5, 0.875]),
    ]);
    let mut more = places.clone();
    more.places.insert("gone".to_string(), [0.5, 0.5]);
    settings.set_bubble_places(more);
    assert_eq!(settings.bubble_places, places);
    let saved = preferences_json(&settings);
    assert_eq!(
        saved["bubblePlaces"]["places"]["a"],
        json!({"x": 0.25, "y": 0.5})
    );
    assert_eq!(parse_preferences(&saved).bubble_places, places);

    // A collection takes its place along. Without any place, nothing is left.
    settings.set_bubble_places(chosen(&[("a", [0.25, 0.5])]));
    settings.collections.clear();
    settings.set_bubble_places(settings.bubble_places.clone());
    assert_eq!(settings.bubble_places, BubblePlaces::default());

    // Whatever is wrong in the file does no harm.
    let read = |places: &str| {
        let file = format!(r#"{{"bubblePlaces": {places}}}"#);
        read_settings(&file).bubble_places
    };
    let damaged = r#"{"places": {
        "quickAccess": {"x": 3, "y": -1}, "searchOnly": {"x": "left", "y": 0}, "hidden": [0, 0]
    }, "appSize": 0.1}"#;
    assert_eq!(read(damaged), chosen(&[(BubblePlaces::QUICK, [1.0, 0.0])]));
    for nothing in [
        "7",
        r#"{"places": {"quickAccess": {"x": 0, "y": 0}}}"#,
        r#"{"places": {"quickAccess": {"x": 0, "y": 0}}, "appSize": 0}"#,
        r#"{"places": [], "appSize": 0.1}"#,
    ] {
        assert_eq!(read(nothing), BubblePlaces::default(), "{nothing}");
    }
}

#[test]
fn matches_shared_link_and_search_fixtures() {
    let fixtures_dir = shared_fixtures_dir();

    let link_json = read_json(&fixtures_dir.join("link-routing-cases.json"));
    assert!(link_json.error.is_empty(), "{}", link_json.error);
    let mut prefs = sample_preferences();
    prefs.collections[0].editor = EDITOR_ID.to_string();
    prefs.collections[0].browser = WEB_ID.to_string();
    let work = sample_workspace();
    let state = inventory(&sample_entries(), &HashMap::new(), &prefs, &work);
    for item in link_json.object["webCases"].as_array().unwrap() {
        let routed = route(
            item["url"].as_str().unwrap(),
            &prefs,
            &work,
            &state,
            &HashMap::new(),
        );
        assert_eq!(
            routed.error.is_empty(),
            item["expectValid"].as_bool().unwrap(),
            "{}: {}",
            item["name"],
            routed.error
        );
    }
    for entry in link_json.object["editorCases"].as_array().unwrap() {
        let item = entry.as_object().unwrap();
        let name = item["name"].as_str().unwrap();
        prefs.sanitize = item
            .get("sanitize")
            .and_then(Value::as_bool)
            .unwrap_or(true);
        let routed = route(
            item["url"].as_str().unwrap(),
            &prefs,
            &work,
            &state,
            &HashMap::new(),
        );
        assert_eq!(
            opens_without_question(&routed),
            item["expectValid"].as_bool().unwrap(),
            "{name}: {}",
            routed.error
        );
        if opens_without_question(&routed) {
            let parsed = url::Url::parse(&routed.payload).unwrap();
            assert_eq!(parsed.scheme(), item["expectedScheme"].as_str().unwrap());
        }
    }
    for item in link_json.object["editorTargetCases"].as_array().unwrap() {
        let schemes = |editor: &str| serde_json::from_value(item[editor].clone()).unwrap();
        let mut apps = sample_apps();
        apps[0].schemes = schemes("collectionEditor");
        apps[2].schemes = schemes("otherEditor");
        let state = inventory(&applications(apps), &HashMap::new(), &prefs, &work);
        let url = item["url"].as_str().unwrap();
        let routed = route(url, &prefs, &work, &state, &HashMap::new());
        assert_eq!(
            routed.payload,
            item["expected"].as_str().unwrap(),
            "{}: {}",
            item["name"],
            routed.error
        );
    }
    for entry in link_json.object["appLinkCases"].as_array().unwrap() {
        let item = entry.as_object().unwrap();
        let name = item["name"].as_str().unwrap();
        let route_id = item["routeId"].as_str().unwrap();
        prefs
            .routes
            .insert(route_id.to_string(), WEB_ID.to_string());
        prefs.sanitize = item
            .get("sanitize")
            .and_then(Value::as_bool)
            .unwrap_or(true);
        let mut apps = sample_apps();
        if let Some(schemes) = item.get("declaredSchemes") {
            apps[1].schemes = serde_json::from_value(schemes.clone()).unwrap();
        }
        let state = inventory(&applications(apps), &HashMap::new(), &prefs, &work);
        let url = format!(
            "desktop-collections://open/{route_id}{}",
            item["query"].as_str().unwrap()
        );
        let routed = route(&url, &prefs, &work, &state, &HashMap::new());
        if item["expectValid"].as_bool().unwrap() {
            assert!(routed.error.is_empty(), "{name}: {}", routed.error);
            assert_eq!(routed.app, WEB_ID);
        } else {
            assert!(!routed.error.is_empty(), "Expected rejection for {name}");
        }
    }

    let search_json = read_json(&fixtures_dir.join("search-ranking-cases.json"));
    assert!(search_json.error.is_empty(), "{}", search_json.error);
    for entry in search_json.object["cases"].as_array().unwrap() {
        let item = entry.as_object().unwrap();
        let mut fixture_apps = Vec::new();
        let mut search_prefs = sample_preferences();
        for (idx, candidate) in item["candidates"].as_array().unwrap().iter().enumerate() {
            let id = format!("org.example.app{idx}.desktop");
            fixture_apps.push(Application {
                id: id.clone(),
                name: candidate.as_str().unwrap().to_string(),
                can_launch: true,
                listed: true,
                ..Application::default()
            });
            search_prefs.apps.insert(
                id,
                AppRule {
                    collections: BTreeSet::from(["alpha".to_string()]),
                    ..AppRule::default()
                },
            );
        }
        let work = sample_workspace();
        let model = build_model(
            &search_prefs,
            &work,
            &inventory(
                &applications(fixture_apps),
                &HashMap::new(),
                &search_prefs,
                &work,
            ),
        );
        let actual: Vec<String> = model
            .items("alpha", "alpha", item["query"].as_str().unwrap())
            .into_iter()
            .map(|result| result.name)
            .collect();
        let expected: Vec<String> = item["expectedOrder"]
            .as_array()
            .unwrap()
            .iter()
            .map(|v| v.as_str().unwrap().to_string())
            .collect();
        assert_eq!(actual, expected, "case {}", item["name"]);
    }
}

#[test]
fn atomic_write_sets_0600_and_read_preserves_corrupted_json() {
    use std::os::unix::fs::PermissionsExt;
    let dir = temp_dir();
    let prefs = sample_preferences();
    let path = dir.join("settings.json");
    write_json_atomic(&path, &preferences_json(&prefs)).unwrap();
    let mode = std::fs::metadata(&path).unwrap().permissions().mode() & 0o777;
    assert_eq!(mode, 0o600);
    let read_ok = read_json(&path);
    assert!(read_ok.error.is_empty());
    assert_eq!(parse_preferences(&read_ok.object).collections.len(), 3);

    let corrupt = dir.join("corrupt.json");
    std::fs::write(&corrupt, b"{not valid json").unwrap();
    let read_bad = read_json(&corrupt);
    assert!(
        read_bad
            .error
            .contains("is invalid. The existing file is preserved.")
    );
    assert_eq!(std::fs::read(&corrupt).unwrap(), b"{not valid json");

    // Settings may be a link into a dotfiles folder. It has to stay one.
    let linked = dir.join("linked.json");
    std::os::unix::fs::symlink("settings.json", &linked).unwrap();
    write_json_atomic(&linked, &Map::new()).unwrap();
    assert!(linked.is_symlink());
    assert!(read_json(&path).object.is_empty());
    assert_eq!(std::fs::read_dir(&dir).unwrap().count(), 3);

    // If the folder is not there yet, the app must not start over with a new file.
    std::fs::remove_file(&path).unwrap();
    assert_eq!(read_json(&linked).error, "Could not read linked.json.");
    assert_eq!(read_json(&path).error, "");
    std::fs::remove_dir_all(&dir).unwrap();
}

#[test]
fn moves_usage_data_once_and_without_loss() {
    use super::preferences::move_state_files;
    let dir = temp_dir();
    let (config, state) = (dir.join("config"), dir.join("state"));
    std::fs::create_dir(&config).unwrap();
    std::fs::write(config.join("settings.json"), "{}").unwrap();
    std::fs::write(config.join("usage.json"), "old").unwrap();

    move_state_files(&config, &state);
    assert_eq!(std::fs::read(state.join("usage.json")).unwrap(), b"old");
    assert!(!config.join("usage.json").exists());
    assert!(config.join("settings.json").exists());

    // An older version ran again. Its file must not replace the current one.
    std::fs::write(config.join("usage.json"), "older").unwrap();
    move_state_files(&config, &state);
    assert_eq!(std::fs::read(state.join("usage.json")).unwrap(), b"old");
    assert!(config.join("usage.json").exists());
    std::fs::remove_dir_all(&dir).unwrap();
}

#[test]
fn qt_shortcut_encoding_round_trips() {
    use super::shortcuts::{format_qt_shortcut, parse_qt_shortcut};
    for sample in [
        "Meta+Tab",
        "Meta+Ctrl+Up",
        "Meta+Ctrl+F5",
        "Meta+Ctrl+Home",
        "Meta+Ctrl+0",
        "Ctrl+Alt+Shift+PgUp",
        "Meta++",
        "Meta+Return",
        "Alt+Space",
        "Ctrl+Shift+A",
    ] {
        let code = parse_qt_shortcut(sample).unwrap_or_else(|| panic!("parse failed for {sample}"));
        assert_eq!(format_qt_shortcut(code), sample);
    }
    assert_eq!(parse_qt_shortcut("F12"), Some(0x0100_003b));
    assert_eq!(parse_qt_shortcut("Meta"), None);
    assert_eq!(parse_qt_shortcut(""), None);
    assert_eq!(
        parse_qt_shortcut("Ctrl+Meta+Up"),
        parse_qt_shortcut("Meta+Ctrl+Up")
    );
}

#[test]
fn recognizes_its_own_shortcuts() {
    use super::shortcuts::{COMPONENT_ID, COMPONENT_NAME, KeyOwner, ShortcutInfoWire, key_owner};
    let entry =
        |action: &str, action_name: &str, component: &str, name: &str| -> ShortcutInfoWire {
            (
                action.to_string(),
                action_name.to_string(),
                component.to_string(),
                name.to_string(),
                "default".to_string(),
                "Default Context".to_string(),
                vec![0x1100_0001],
                vec![0x1100_0001],
            )
        };
    let ours = entry(
        "switcher",
        "Open the switcher",
        COMPONENT_ID,
        COMPONENT_NAME,
    );
    let foreign = entry("Overview", "", "kwin", "KWin");
    assert_eq!(key_owner(vec![], "switcher"), KeyOwner::Nobody);
    // KDE still lists our keys from the last session. They are no conflict.
    assert_eq!(
        key_owner(vec![ours.clone()], "switcher"),
        KeyOwner::ThisAction
    );
    assert_eq!(
        key_owner(vec![ours.clone()], "settings"),
        KeyOwner::Other("Desktop Collections (Open the switcher)".to_string())
    );
    assert_eq!(
        key_owner(vec![ours, foreign], "switcher"),
        KeyOwner::Other("KWin (Overview)".to_string())
    );
}

#[test]
fn takes_only_keys_that_kde_has_by_default() {
    use super::shortcuts::{ShortcutInfoWire, TakenKey, is_default_of_kde};
    let entry = |component: &str, keys: &[i32], defaults: &[i32]| -> ShortcutInfoWire {
        let text = |text: &str| text.to_string();
        (
            text("Walk Through Windows"),
            text("Walk Through Windows"),
            text(component),
            text(component),
            text("default"),
            text("Default Context"),
            keys.to_vec(),
            defaults.to_vec(),
        )
    };
    let (meta_tab, alt_tab, other) = (0x1100_0001, 0x0900_0001, 0x1000_0020);
    let usual = [meta_tab, alt_tab];
    assert!(is_default_of_kde(&entry("kwin", &usual, &usual), meta_tab));
    let spectacle = "org.kde.spectacle.desktop";
    assert!(is_default_of_kde(
        &entry(spectacle, &usual, &usual),
        alt_tab
    ));
    // The user gave this key to KWin, or an app has it.
    assert!(!is_default_of_kde(&entry("kwin", &[other], &usual), other));
    let app = "org.example.Notes.desktop";
    assert!(!is_default_of_kde(&entry(app, &usual, &usual), meta_tab));

    let taken = TakenKey {
        action: Vec::new(),
        key: meta_tab,
        before: usual.to_vec(),
    };
    assert_eq!(taken.given_back(&[alt_tab]), usual);
    assert_eq!(taken.given_back(&[]), [meta_tab]);
    assert_eq!(
        taken.given_back(&[other, alt_tab]),
        [meta_tab, alt_tab, other]
    );
}

#[test]
fn searches_while_meta_is_still_held() {
    let (shift, ctrl, alt, meta) = (1, 2, 4, 8);
    assert_eq!(typed_text("f", 0, "f"), "f");
    assert_eq!(typed_text("f", meta, "f"), "f");
    assert_eq!(typed_text("f", meta, ""), "f");
    assert_eq!(typed_text("f", meta | shift, "F"), "F");
    assert_eq!(typed_text("space", meta, " "), " ");
    // The key of a Cyrillic layout has a Latin name.
    assert_eq!(typed_text("a", meta, "\u{444}"), "\u{444}");

    for mods in [ctrl, alt, meta | ctrl, meta | alt] {
        assert_eq!(typed_text("f", mods, "f"), "");
        assert_eq!(typed_text("f", mods, ""), "");
    }
    // Without Meta, a key without text is the first half of an accented letter.
    assert_eq!(typed_text("e", 0, ""), "");
    for key in ["dead_acute", "escape", "."] {
        assert_eq!(typed_text(key, meta, ""), "");
    }
}

#[test]
fn shows_a_key_that_kde_has() {
    use super::shortcuts::key_to_show;
    let show =
        |keys: &[&str]| key_to_show("Meta+Tab", keys.iter().map(ToString::to_string).collect());
    assert_eq!(show(&["F12", "Meta+Tab"]), "Meta+Tab");
    assert_eq!(show(&["F12", "Meta+Space"]), "F12");
    assert_eq!(show(&[]), "");
}

#[test]
fn maps_desktops_to_connected_screens_only() {
    use super::kwin::{ScreenInfo, visible_desktops_by_screen};
    let screen = |name: &str| ScreenInfo {
        name: name.to_string(),
        ..ScreenInfo::default()
    };
    let both = [screen("DP-1"), screen("DP-2")];
    let reported = HashMap::from([
        ("DP-1".to_string(), "one".to_string()),
        ("DP-2".to_string(), "two".to_string()),
    ]);
    assert_eq!(
        visible_desktops_by_screen(&both, &reported, "one", 4),
        reported
    );
    // KWin keeps the entry of an unplugged screen. It must not count.
    assert_eq!(
        visible_desktops_by_screen(&both[..1], &reported, "one", 4),
        HashMap::from([("DP-1".to_string(), "one".to_string())])
    );
    // Before Plasma 6.7 all screens share one desktop, and KWin reports only that one.
    assert_eq!(
        visible_desktops_by_screen(&both, &HashMap::new(), "three", 3),
        HashMap::from([
            ("DP-1".to_string(), "three".to_string()),
            ("DP-2".to_string(), "three".to_string()),
        ])
    );
    assert!(visible_desktops_by_screen(&both, &HashMap::new(), "", 3).is_empty());
}

#[test]
fn desktop_entry_parsing_and_exec_expansion() {
    use super::desktop_entries::{expand_exec, parse_desktop_text};
    let text = r#"
[Desktop Entry]
Type=Application
Name=Sample Editor
Icon=sample-editor
StartupWMClass=sample-ed
Exec=/usr/bin/sample-editor --flag "with space" %U %i %c %%
MimeType=text/plain;x-scheme-handler/vscode;x-scheme-handler/http;
Actions=new-empty-window;other;

[Desktop Action new-empty-window]
Name=New Empty Window
Exec=/usr/bin/sample-editor --new-window
"#;
    let entry = parse_desktop_text(
        "org.example.Sample.desktop",
        std::path::Path::new("/usr/share/applications/org.example.Sample.desktop"),
        text,
        &[],
        &["KDE".to_string()],
    )
    .expect("valid desktop entry");
    assert_eq!(entry.app.name, "Sample Editor");
    assert_eq!(entry.app.startup_class, "sample-ed");
    assert_eq!(entry.app.schemes, vec!["vscode", "http"]);
    assert_eq!(
        entry
            .app
            .actions
            .get("new-empty-window")
            .map(String::as_str),
        Some("New Empty Window")
    );
    assert!(entry.app.can_launch);
    assert!(entry.app.listed);

    let argv = expand_exec(
        &entry.exec,
        &["https://example.test"],
        &entry.app.icon,
        &entry.app.name,
        &entry.path,
    );
    assert_eq!(
        argv,
        vec![
            "/usr/bin/sample-editor",
            "--flag",
            "with space",
            "https://example.test",
            "--icon",
            "sample-editor",
            "Sample Editor",
            "%",
        ]
    );
}

#[test]
fn parses_kwinrc_and_kdeglobals() {
    use super::dbus_service::parse_kdeglobals;
    use super::kwin::parse_kwinrc_per_output_desktops;
    assert!(parse_kwinrc_per_output_desktops(
        "[General]\nFoo=1\n[Windows]\nPerOutputVirtualDesktops=true\n"
    ));
    assert!(!parse_kwinrc_per_output_desktops(
        "[Windows]\nPerOutputVirtualDesktops=false\n"
    ));
    let dark = parse_kdeglobals(
        "[Icons]\nTheme=breeze-dark\n[Colors:Window]\nBackgroundNormal=30,32,36\n",
    );
    assert_eq!(dark.icon_theme, "breeze-dark");
    assert_eq!(dark.dark, Some(true));
    let light = parse_kdeglobals("[Colors:Window]\nBackgroundNormal=239,240,241\n");
    assert_eq!(light.dark, Some(false));
    // The user can turn off all animations.
    assert!(light.is_animated());
    let time = |time: &str| parse_kdeglobals(&format!("[KDE]\nAnimationDurationFactor={time}\n"));
    assert!(time("0.5").is_animated());
    assert!(!time("0").is_animated());
}

#[test]
fn reads_icons_of_the_global_theme() {
    use super::dbus_service::kdeglobals_theme;
    let dir = temp_dir();
    let folders = [dir.join("user"), dir.join("theme"), dir.join("system")];
    for folder in &folders {
        std::fs::create_dir(folder).unwrap();
    }
    std::fs::write(folders[2].join("kdeglobals"), "[Icons]\nTheme=system\n").unwrap();
    std::fs::write(
        folders[0].join("kdeglobals"),
        "[Colors:Window]\nBackgroundNormal=30,32,36\n",
    )
    .unwrap();
    assert_eq!(kdeglobals_theme(&folders).icon_theme, "system");
    std::fs::write(folders[1].join("kdeglobals"), "[Icons]\nTheme=papirus\n").unwrap();
    let info = kdeglobals_theme(&folders);
    assert_eq!(info.icon_theme, "papirus");
    assert_eq!(info.dark, Some(true));
    std::fs::remove_dir_all(&dir).unwrap();
}

#[test]
fn link_routing_hardening_local_window_priority_and_fallbacks() {
    let mut prefs = sample_preferences();
    let work = sample_workspace();
    let id = "11b44bc2-63e3-4996-a6b3-2bffaf3526c9";
    let ff_work = "work-profile.desktop";
    let chrome = "com.google.Chrome.desktop";
    let mut apps = sample_apps();
    apps.push(Application {
        id: ff_work.to_string(),
        name: "Work Firefox".to_string(),
        schemes: vec!["HTTP".to_string(), "HTTPS".to_string()],
        can_launch: true,
        ..Application::default()
    });
    apps.push(Application {
        id: chrome.to_string(),
        name: "Google Chrome".to_string(),
        schemes: vec!["http".to_string(), "https".to_string()],
        can_launch: true,
        ..Application::default()
    });
    let apps = applications(apps);
    prefs.routes.insert(id.to_string(), ff_work.to_string());
    prefs.collections[0].editor = EDITOR_ID.to_string();
    prefs.apps.insert(
        ff_work.to_string(),
        AppRule {
            collections: BTreeSet::from(["alpha".to_string()]),
            ..AppRule::default()
        },
    );
    prefs.apps.insert(
        chrome.to_string(),
        AppRule {
            collections: BTreeSet::from(["alpha".to_string()]),
            ..AppRule::default()
        },
    );

    // Chrome runs on desktop 2 (beta), Work Firefox has a local window on desktop 1 (alpha).
    // Even though chrome sorts alphabetically before work-profile.desktop, Work Firefox must win.
    let windows = HashMap::from([
        (
            "w-chrome".to_string(),
            sample_window("w-chrome", chrome, "two"),
        ),
        ("w-ff".to_string(), sample_window("w-ff", ff_work, "one")),
    ]);
    let state = inventory(&apps, &windows, &prefs, &work);
    let fallbacks = HashMap::from([("https".to_string(), WEB_ID.to_string())]);

    let routed = route(
        "https://example.test/docs",
        &prefs,
        &work,
        &state,
        &fallbacks,
    );
    assert!(routed.error.is_empty(), "{}", routed.error);
    assert_eq!(routed.app, ff_work);
    assert_eq!(routed.fallback_app, WEB_ID);

    // Browser family matches custom wrapper name ("Work Firefox" -> "firefox")
    prefs.browser_family = "firefox".to_string();
    let empty_state = inventory(&apps, &HashMap::new(), &prefs, &work);
    let routed_family = route(
        "https://example.test/family",
        &prefs,
        &work,
        &empty_state,
        &fallbacks,
    );
    assert_eq!(routed_family.app, ff_work);

    // Sibling fallback: http:// uses saved https fallback when no browser is in active collection
    prefs.active = "gamma".to_string();
    let routed_http = route(
        "http://example.test/plain",
        &prefs,
        &work,
        &empty_state,
        &fallbacks,
    );
    assert!(routed_http.error.is_empty(), "{}", routed_http.error);
    assert_eq!(routed_http.app, WEB_ID);

    // The browser decides about odd web links. Only what cannot be passed on is refused.
    prefs.active = "alpha".to_string();
    let valid = |url: &str| {
        route(url, &prefs, &work, &state, &fallbacks)
            .error
            .is_empty()
    };
    let long = |length: usize| format!("https://example.test/{}", "a".repeat(length));
    for url in [
        "https://example.test/%ZZ",
        "https://example.test/%2",
        "https://example.test/100%25",
        "https://example.test/a b",
        &long(20_000),
    ] {
        assert!(valid(url), "{url:.60}");
    }
    for url in [
        "https://example.test/a\nb",
        "https://",
        "mailto:someone",
        "vscode://file/%ZZ",
        "vscode://file/a%FF",
        &long(200_000),
    ] {
        assert!(!valid(url), "{url:.60}");
    }

    // Case-insensitive OPEN authority and percent-encoded ssh-remote+
    let upper_route = route(
        &format!("desktop-collections://OPEN/{id}?url=HTTPS%3A%2F%2Fexample.test"),
        &prefs,
        &work,
        &state,
        &fallbacks,
    );
    assert!(upper_route.error.is_empty(), "{}", upper_route.error);
    assert_eq!(upper_route.app, ff_work);

    let encoded_ssh = route(
        "vscode://VSCODE-REMOTE/ssh-remote%2Bdev-box/srv/app",
        &prefs,
        &work,
        &state,
        &fallbacks,
    );
    assert!(encoded_ssh.error.is_empty(), "{}", encoded_ssh.error);
    assert!(encoded_ssh.payload.starts_with("vscodium://"));
}

#[test]
fn desktop_exec_appends_url_when_placeholder_omitted_and_detects_new_window_url_support() {
    use super::desktop_entries::{DesktopCatalog, expand_exec, parse_desktop_text};
    let text = r#"
[Desktop Entry]
Type=Application
Name=Browser Wrapper
Exec=/usr/bin/custom-browser
MimeType=X-Scheme-Handler/HTTP;x-scheme-handler/HTTPS;
Actions=new-window;profile-mgr;

[Desktop Action new-window]
Name=New Window
Exec=/usr/bin/custom-browser --new-window

[Desktop Action profile-mgr]
Name=Profile Manager
Exec=/usr/bin/custom-browser --ProfileManager
"#;
    let entry = parse_desktop_text(
        "org.example.Wrapper.desktop",
        std::path::Path::new("/usr/share/applications/org.example.Wrapper.desktop"),
        text,
        &[],
        &["KDE".to_string()],
    )
    .expect("valid desktop entry");
    assert_eq!(entry.app.schemes, vec!["http", "https"]);

    let argv_default = expand_exec(
        &entry.exec,
        &["https://example.test/a"],
        &entry.app.icon,
        &entry.app.name,
        &entry.path,
    );
    assert_eq!(
        argv_default,
        vec!["/usr/bin/custom-browser", "https://example.test/a"]
    );

    let argv_new_window = expand_exec(
        entry.action_execs.get("new-window").unwrap(),
        &["https://example.test/b"],
        &entry.app.icon,
        &entry.app.name,
        &entry.path,
    );
    assert_eq!(
        argv_new_window,
        vec![
            "/usr/bin/custom-browser",
            "--new-window",
            "https://example.test/b"
        ]
    );

    let catalog = DesktopCatalog::new([entry]);
    assert!(catalog.new_window_action_accepts_url("org.example.Wrapper.desktop", "new-window"));
    assert!(!catalog.new_window_action_accepts_url("org.example.Wrapper.desktop", "profile-mgr"));
}

#[test]
fn browsers_like_chrome_get_a_link_in_a_new_window() {
    use super::desktop_entries::{DesktopCatalog, parse_desktop_text};
    let entry = |id: &str, exec: &str, link: &str, action: &str, types: &str| {
        let text = format!(
            "[Desktop Entry]\nType=Application\nName=Browser\nExec={exec} {link}\n\
             MimeType={types}\nCategories=Network;WebBrowser;\nActions=new-window;private;\n\n\
             [Desktop Action new-window]\nName=New Window\nExec={exec}{action}\n\n\
             [Desktop Action private]\nName=New Incognito Window\nExec={exec} --incognito\n"
        );
        let path = PathBuf::from("/usr/share/applications").join(id);
        parse_desktop_text(id, &path, &text, &[], &[]).unwrap()
    };
    let web = "text/html;x-scheme-handler/http;x-scheme-handler/https;";
    let url = "https://example.test/a";
    let flatpak =
        "/usr/bin/flatpak run --command=/app/bin/chrome --file-forwarding com.google.Chrome";
    for (id, exec, link, action) in [
        (
            "google-chrome.desktop",
            "/usr/bin/google-chrome-stable",
            "%U",
            "",
        ),
        (
            "chromium-browser.desktop",
            "/usr/bin/chromium-browser",
            "%U",
            "",
        ),
        ("com.google.Chrome.desktop", flatpak, "@@u %U @@", ""),
        (
            "org.chromium.Chromium.desktop",
            "/usr/bin/chromium",
            "%U",
            "",
        ),
        (
            "vivaldi-stable.desktop",
            "/usr/bin/vivaldi-stable",
            "%U",
            " --new-window",
        ),
    ] {
        let entry = entry(id, exec, link, action, web);
        let line = |action: &str, url: &str| entry.command_line(action, url).join(" ");
        assert_eq!(
            line("new-window", url),
            format!("{exec} --new-window {url}")
        );
        assert_eq!(line("new-window", ""), format!("{exec}{action}"));
        let private = format!("{exec} --incognito --new-window {url}");
        assert_eq!(line("private", url), private);
        assert_eq!(line("", url), format!("{exec} {}", link.replace("%U", url)));
        let catalog = DesktopCatalog::new([entry]);
        assert_eq!(catalog.new_window_action(id, ""), "new-window");
        assert!(catalog.new_window_action_accepts_url(id, "new-window"));
    }

    // Other apps would not understand the option.
    let other = entry("org.example.Web.desktop", "/usr/bin/web", "%U", "", web);
    assert_eq!(other.command_line("new-window", url), ["/usr/bin/web", url]);
    let id = "chrome-abcdefgh-Default.desktop";
    let app = entry(
        id,
        "/opt/google/chrome/google-chrome",
        "",
        " --app-id=abcdefgh",
        "",
    );
    let catalog = DesktopCatalog::new([app]);
    assert!(!catalog.new_window_action_accepts_url(id, "new-window"));
}

#[test]
fn chrome_is_one_app_and_its_web_apps_are_others() {
    let entry = |id: &str, class: &str, listed: bool| Application {
        id: id.to_string(),
        name: "Google Chrome".to_string(),
        startup_class: class.to_string(),
        can_launch: true,
        listed,
        ..Application::default()
    };
    // The package of Google has a second, hidden entry for the dialogs of the desktop.
    let (chrome, hidden) = ("google-chrome.desktop", "com.google.Chrome.desktop");
    let web_app = "chrome-abcdefgh-Default.desktop";
    let entries = applications(vec![
        entry(chrome, "Google-chrome", true),
        entry(hidden, "Google-chrome", false),
        entry(web_app, "crx_abcdefgh", true),
    ]);
    let mut prefs = sample_preferences();
    let work = sample_workspace();
    let app = |prefs: &Preferences, name: &str| {
        let window = sample_window("w", name, "one");
        let windows = HashMap::from([("w".to_string(), window)]);
        inventory(&entries, &windows, prefs, &work).app_for_window["w"].clone()
    };
    for name in ["google-chrome", "Google-chrome", "com.google.Chrome"] {
        assert_eq!(app(&prefs, name), chrome, "{name}");
    }
    for name in ["chrome-abcdefgh-Default", "crx_abcdefgh"] {
        assert_eq!(app(&prefs, name), web_app, "{name}");
    }
    assert_eq!(
        app(&prefs, "chrome-other-Default"),
        "kwin:chrome-other-default"
    );

    // Whoever has set up the hidden entry before keeps it.
    prefs.apps.insert(hidden.to_string(), AppRule::default());
    assert_eq!(app(&prefs, "com.google.Chrome"), hidden);
}

#[test]
fn quick_access_window_per_collection_is_not_flagged_unexpected() {
    let mut prefs = sample_preferences();
    prefs.apps.insert(
        WEB_ID.to_string(),
        AppRule {
            collections: BTreeSet::from(["alpha".to_string()]),
            quick: true,
            per_collection: Some(true),
            ..AppRule::default()
        },
    );
    let work = sample_workspace();
    let beta_window = sample_window("w-beta", WEB_ID, "two");
    let state = inventory(
        &sample_entries(),
        &HashMap::from([(beta_window.id.clone(), beta_window)]),
        &prefs,
        &work,
    );
    let model = build_model(&prefs, &work, &state);
    let beta_items = &model.row("beta").unwrap().items;
    assert_eq!(beta_items.len(), 1);
    assert_eq!(beta_items[0].window, "w-beta");
    assert!(beta_items[0].move_collection.is_empty());
}

#[test]
fn ascii_and_unicode_search_ranking_match_rules() {
    assert_eq!(search_rank("Firefox", "fir"), 0);
    assert_eq!(search_rank("Work Firefox", "fire"), 1);
    assert_eq!(search_rank("My-Browser", "brow"), 1);
    assert_eq!(search_rank("Code Writer", "iter"), 2);
    assert_eq!(search_rank("Visual Studio Code", "vsc"), 3);
    assert_eq!(search_rank("Straße", "strasse"), 0);
    assert_eq!(search_rank("Café", "cafe"), 0);
    assert_eq!(search_rank("Firefox", "chrome"), -1);
}
