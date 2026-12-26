use super::controller::typed_text;
use super::dbus_service::without_markup;
use super::delivery::{Target, targets};
use super::kwin::ScreenInfo;
use super::links::{Link, automatic_app, route_link};
use super::model::{
    ActivationKind, AppRule, Appearance, Application, Applications, Collection, Desktop, Inventory,
    Preferences, QUICK_ROW, QuickMode, Selection, WindowInfo, Workspace, assigned_classes,
    build_model, desktop_targets, inventory, local_window, matching_collection,
    plan_desktop_reconciliation, reset_collection_desktop_assignments, resolve_activation,
    resolve_app, search_rank, usage_scale, visible_collection,
};
use super::preferences::{
    Usage, default_shortcuts, normalize_shortcut_text, parse_preferences, preferences_json,
    read_json, write_json_atomic,
};
use crate::platform::link_address;
use serde_json::{Map, Value, json};
use std::collections::{BTreeSet, HashMap, HashSet};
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
        per_collection: true,
        ..AppRule::default()
    };
    rule.assign("alpha", true);
    rule.set_quick(true);
    rule.set_search_only(true);
    assert!(rule.search_only && !rule.quick && rule.collections.is_empty());
    assert!(rule.per_collection);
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
fn the_example_search_finds_only_an_app_of_another_collection() {
    let mut prefs = sample_preferences();
    for (app, collection) in [(EDITOR_ID, "beta"), (NOTES_ID, "alpha")] {
        let mut rule = AppRule::default();
        rule.assign(collection, true);
        prefs.apps.insert(app.to_string(), rule);
    }
    let work = sample_workspace();
    // The first letters of the editor also find this window, so the example needs more of them.
    let mut window = sample_window("a", NOTES_ID, "one");
    window.title = "Cafe".to_string();
    let windows = HashMap::from([("a".to_string(), window)]);
    let state = inventory(&sample_entries(), &windows, &prefs, &work);
    let model = build_model(&prefs, &work, &state);
    assert_eq!(model.items("alpha", "alpha", "caf").len(), 2);
    let (query, found) = model.search_example("alpha").unwrap();
    assert_eq!(query, "café e");
    assert_eq!(found.len(), 1);
    assert_eq!(found[0].app, EDITOR_ID);
    let (_, found) = model.search_example("beta").unwrap();
    assert_eq!(found[0].app, NOTES_ID);

    prefs.apps.remove(EDITOR_ID);
    let model = build_model(&prefs, &work, &state);
    assert!(model.search_example("alpha").is_none());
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
            per_collection: true,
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

#[test]
fn suggests_assigned_placement_for_an_unexpected_window() {
    let mut prefs = sample_preferences();
    prefs.apps.insert(
        EDITOR_ID.to_string(),
        AppRule {
            collections: BTreeSet::from(["beta".to_string()]),
            ..AppRule::default()
        },
    );
    let work = sample_workspace();
    let misplaced = sample_window("misplaced", EDITOR_ID, "one");
    let state = inventory(
        &sample_entries(),
        &HashMap::from([(misplaced.id.clone(), misplaced)]),
        &prefs,
        &work,
    );
    let model = build_model(&prefs, &work, &state);
    let item = &model.row("alpha").unwrap().items[0];
    assert_eq!(item.collection, "alpha");
    assert_eq!(item.move_collection, "beta");
    assert_eq!(item.suggested, "Desktop 2");
    assert!(item.can_move);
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
    selection.select_row(&model, QUICK_ROW);
    assert_eq!(selection.selected.as_ref().unwrap().app, WEB_ID);
    assert_eq!(selection.base, "alpha");
    selection.select_row(&model, "alpha");
    assert_eq!(selection.selected.as_ref().unwrap().app, NOTES_ID);
    selection.search(&model, "cafe");
    assert_eq!(selection.selected.as_ref().unwrap().app, EDITOR_ID);
    selection.search(&model, "");
    assert_eq!(selection.selected.as_ref().unwrap().app, NOTES_ID);
}

#[test]
fn hides_blocked_apps_and_shows_unassigned_first() {
    let mut prefs = sample_preferences();
    prefs.apps.insert(
        EDITOR_ID.to_string(),
        AppRule {
            collections: BTreeSet::from(["beta".to_string()]),
            blocked: true,
            ..AppRule::default()
        },
    );
    let blocked = sample_window("blocked", EDITOR_ID, "one");
    let unknown = sample_window("unknown", "org.example.Unknown", "one");
    let work = sample_workspace();
    let model = build_model(
        &prefs,
        &work,
        &inventory(
            &sample_entries(),
            &HashMap::from([(blocked.id.clone(), blocked), (unknown.id.clone(), unknown)]),
            &prefs,
            &work,
        ),
    );
    assert_eq!(model.rows[0].items[0].window, "unknown");
    assert!(model.rows[1].items.is_empty());
    assert!(model.items("alpha", "alpha", "cafe").is_empty());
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
        automatic_app(editor, "alpha", prefs, &work, &state, previous)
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
    usage.remove(EDITOR_ID);
    assert_eq!(usage.count(EDITOR_ID), 0);
    assert_eq!(usage_scale(0, 0, 0.8, 1.25), 1.0);
}

#[test]
fn migrates_usage_without_inventing_dates() {
    let mut source = Usage::default();
    source.load(&Map::new());
    source.record(EDITOR_ID);
    let mut legacy = source.json();
    legacy.remove("lastUsed");
    legacy.remove("lastActivation");
    legacy.remove("days");
    legacy.remove("activations");
    let mut restored = Usage::default();
    restored.load(&legacy);
    assert_eq!(restored.count(EDITOR_ID), 1);
    assert_eq!(restored.total(), 1);
    assert_eq!(restored.last_used(EDITOR_ID), 0);
    assert_eq!(restored.activity_days_back(0).1, 0);

    restored.record(EDITOR_ID);
    source.load(&restored.json());
    assert_eq!(source.total(), 2);
    assert_eq!(source.activity_days_back(0).1, 1);
    assert!(source.last_used(EDITOR_ID) > 0);
    source.clear();
    assert_eq!(source.total(), 0);
    assert_eq!(source.activity_days_back(0).1, 0);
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
fn uses_updated_shortcut_defaults_and_auto_manage_options() {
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

    let empty = parse_preferences(&Map::new());
    assert!(empty.auto_manage_desktops);
    assert!(empty.keep_running_in_background);
    let mut modified = empty;
    modified.auto_manage_desktops = false;
    modified.keep_running_in_background = false;
    let restored = parse_preferences(&preferences_json(&modified));
    assert!(!restored.auto_manage_desktops);
    assert!(!restored.keep_running_in_background);

    let legacy_map = json!({ "shortcuts": { "settings": "Ctrl+Meta+Up" } })
        .as_object()
        .cloned()
        .unwrap();
    let legacy_order = parse_preferences(&legacy_map);
    assert_eq!(legacy_order.shortcuts["settings"], "Meta+Ctrl+Up");
}

#[test]
fn plans_desktop_reconciliation_and_resets_assignments() {
    let mut work = sample_workspace();
    let add_plan = plan_desktop_reconciliation(&work, 5, 2, "", &HashSet::new());
    assert_eq!(add_plan.target_count, 5);
    assert_eq!(add_plan.additions, 2);
    assert!(add_plan.removals.is_empty());

    let remove_plan = plan_desktop_reconciliation(
        &work,
        2,
        2,
        "two",
        &HashSet::from(["one".to_string(), "three".to_string()]),
    );
    assert_eq!(remove_plan.target_count, 2);
    assert_eq!(remove_plan.additions, 0);
    assert_eq!(remove_plan.removals, vec!["two".to_string()]);

    work.independent_outputs = true;
    work.desktops = (1..=6)
        .map(|i| Desktop {
            id: format!("d{i}"),
            name: format!("D{i}"),
            position: i - 1,
        })
        .collect();
    let indie_plan = plan_desktop_reconciliation(&work, 3, 2, "", &HashSet::new());
    assert_eq!(indie_plan.target_count, 6);
    assert_eq!(indie_plan.additions, 0);
    assert!(indie_plan.removals.is_empty());

    let mut prefs = sample_preferences();
    reset_collection_desktop_assignments(
        &mut prefs,
        &work,
        &["DP-1".to_string(), "DP-2".to_string()],
    );
    assert_eq!(prefs.collections[0].desktop, "d1");
    assert_eq!(prefs.collections[0].desktops_by_output["DP-1"], "d1");
    assert_eq!(prefs.collections[0].desktops_by_output["DP-2"], "d4");
    assert_eq!(prefs.collections[1].desktops_by_output["DP-1"], "d2");
    assert_eq!(prefs.collections[1].desktops_by_output["DP-2"], "d5");
    assert_eq!(prefs.collections[2].desktops_by_output["DP-1"], "d3");
    assert_eq!(prefs.collections[2].desktops_by_output["DP-2"], "d6");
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
        "Open or advance switcher",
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
        KeyOwner::Other("Desktop Collections (Open or advance switcher)".to_string())
    );
    assert_eq!(
        key_owner(vec![ours, foreign], "switcher"),
        KeyOwner::Other("KWin (Overview)".to_string())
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
fn quick_access_window_per_collection_is_not_flagged_unexpected() {
    let mut prefs = sample_preferences();
    prefs.apps.insert(
        WEB_ID.to_string(),
        AppRule {
            collections: BTreeSet::from(["alpha".to_string()]),
            quick: true,
            per_collection: true,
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
    assert!(beta_items[0].suggested.is_empty());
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
