//! The state of the app and everything it does. Runs on its own thread, next to the UI.
use super::dbus_service::{self, ServiceEvent};
use super::delivery::{self, Report, Target};
use super::desktop_entries::{self, DesktopCatalog};
use super::journal::Journal;
use super::kwin::{self, KWinHandle, KWinReports, KWinSnapshot, ScreenInfo};
use super::links::{
    self, MAX_WEB_LINK, automatic_app, browser_family, editor_scheme, is_browser, previous_apps,
    route_link, without_link_choices,
};
use super::model::{
    self, ActivationKind, Appearance as ModelAppearance, Collection as ModelCollection,
    DESKTOP_FILE_ID, Inventory, Item, MAX_DESKTOPS, Places, Preferences as ModelPreferences,
    QUICK_ROW, Reason, Selection, SwitcherModel, UNSORTED_ROW, Workspace, build_model,
    build_model_with, collection_index, desktop_targets, desktops_in_words, extra_desktops,
    find_collection, free_desktop, inventory, local_window, matching_collection, own_desktops,
    replace_missing_desktops, resolve_activation, sharing_collections, spread_collections,
    target_desktop, visible_collection,
};
use super::preferences::{
    self, LocalFiles, Usage as ModelUsage, parse_preferences, preferences_json, read_json,
    without_options,
};
use super::shortcuts::{Keys, ShortcutEvent, ShortcutsManager, key_to_show};
use super::starting_apps;
use super::steps::{Choices, Steps};
use crate::activity::{Opened, Past, Place, hour_now};
use crate::platform::{
    self, AppFieldValue, Appearance as UiAppearance, Arguments, Choice, Collection as UiCollection,
    CollectionPreview, Diagnostics, DiagnosticsWindow, Event, Link, Notice, OptionValue, Options,
    Output, OverlayUpdate, Preferences as UiPreferences, Preview, QuickMode, Row, RowKind, Rule,
    Search, Setup, Shortcut, ShortcutResult, Tile, UNSORTED, UiCommand, Welcome, monotonic_micros,
};
use futures_lite::FutureExt;
use serde_json::{Map, Value};
use std::collections::{BTreeMap, BTreeSet, HashMap, HashSet, VecDeque};
use std::os::unix::process::CommandExt;
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};
use std::sync::Arc;
use std::thread;
use std::time::{Duration, Instant};
use uuid::Uuid;

const SWITCH_TIMEOUT: Duration = Duration::from_millis(900);
const FOCUS_TIMEOUT: Duration = Duration::from_millis(280);
const LAUNCH_TIMEOUT: Duration = Duration::from_millis(8000);
const LINK_WINDOW_TIMEOUT: Duration = Duration::from_millis(2500);
const TOKEN_TIMEOUT: Duration = Duration::from_millis(180);
const DESKTOPS_TIMEOUT: Duration = Duration::from_millis(2500);
const OVERLAY_WATCHDOG_TIMEOUT: Duration = Duration::from_millis(750);
/// The first picture takes about a second without a graphics card, for example in a virtual machine.
const FIRST_OVERLAY_TIMEOUT: Duration = Duration::from_millis(4000);
/// How long a change of the desktops can still take the keyboard away from the open switcher.
const FOLLOW_TIMEOUT: Duration = Duration::from_millis(1000);
const WANT_SWITCHER_TIMEOUT: Duration = Duration::from_millis(2000);
/// How long links wait for KWin and the list of apps.
const LINK_TIMEOUT: Duration = Duration::from_secs(5);
const SHORTCUTS_SHUTDOWN_TIMEOUT: Duration = Duration::from_secs(2);
const PREFS_SAVE_DEBOUNCE: Duration = Duration::from_millis(200);
const USAGE_SAVE_DEBOUNCE: Duration = Duration::from_millis(500);
const CATCH_UP_DELAY: Duration = Duration::from_millis(250);
const SETTINGS_EMIT_DEBOUNCE: Duration = Duration::from_millis(24);
const MAX_WAITING_LINKS: usize = 32;

/// Standalone `--disable-shortcuts` when no primary daemon is running.
pub fn run_standalone_disable_shortcuts() -> Result<(), String> {
    let path = preferences::config_dir().join("settings.json");
    let settings = read_json(&path);
    let mut prefs = parse_preferences(&settings.object);
    prefs.shortcuts_enabled = false;
    let (tx, _rx) = async_channel::bounded(8);
    let shortcuts = ShortcutsManager::new(tx);
    shortcuts.disable();
    if settings.error.is_empty() && !settings.missing {
        preferences::write_json_atomic(&path, &preferences_json(&prefs))?;
    }
    Ok(())
}

pub struct ControllerHandle {
    thread: Option<thread::JoinHandle<()>>,
}

impl ControllerHandle {
    pub fn join(mut self) {
        if let Some(handle) = self.thread.take() {
            let _ = handle.join();
        }
    }
}

pub fn spawn_controller(
    args: Arguments,
    startup_token: String,
    ui_cmd_rx: async_channel::Receiver<UiCommand>,
    ui_events_tx: async_channel::Sender<Event>,
    dbus_events_rx: async_channel::Receiver<ServiceEvent>,
) -> Result<ControllerHandle, String> {
    // Only the newest state of the desktop matters.
    let (snapshot_tx, snapshots) = async_channel::bounded(1);
    let (shield_tx, shield_clicks) = async_channel::bounded(4);
    let kwin = kwin::spawn_kwin(KWinReports {
        snapshots: snapshot_tx,
        shield_clicks: shield_tx,
    })?;

    let (shortcut_tx, shortcut_events) = async_channel::bounded::<ShortcutEvent>(32);
    let shortcuts = ShortcutsManager::new(shortcut_tx);

    let (app_watch_tx, apps_changed) = async_channel::bounded::<()>(4);
    desktop_entries::spawn_application_watcher(app_watch_tx);

    let (file_err_tx, file_errors) = async_channel::bounded::<String>(8);
    let journal = Journal::new(preferences::state_dir().join("activity.tsv"));
    let files = LocalFiles::new(journal, file_err_tx);

    let handle = thread::Builder::new()
        .name("dc-controller".to_string())
        .spawn(move || {
            smol::block_on(async move {
                let (catalog_tx, catalogs) = async_channel::bounded(4);
                let (launch_tx, launches) = async_channel::bounded(16);
                let (setup_tx, setup_outcomes) = async_channel::bounded(4);
                let (link_answers_tx, link_answers) = async_channel::bounded(4);
                let sources = Sources {
                    ui: ui_cmd_rx,
                    shortcuts: shortcut_events,
                    services: dbus_events_rx,
                    link_answers,
                    shield_clicks,
                    snapshots,
                    launches,
                    catalogs,
                    setup_outcomes,
                    apps_changed,
                    file_errors,
                };
                let mut ctrl = Controller::new(
                    files,
                    kwin,
                    shortcuts,
                    args,
                    startup_token,
                    ui_events_tx,
                    catalog_tx,
                    launch_tx,
                    setup_tx,
                    link_answers_tx,
                );
                ctrl.run(sources).await;
            });
        })
        .map_err(|e| format!("Could not spawn controller thread: {e}"))?;

    Ok(ControllerHandle {
        thread: Some(handle),
    })
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
enum Phase {
    #[default]
    Token = 0,
    Preparing = 1,
    Desktops = 2,
    Focus = 3,
    Launch = 4,
    MoveNew = 5,
    Move = 6,
    Pin = 7,
}

#[derive(Default)]
struct Operation {
    serial: u64,
    phase: Phase,
    item: Item,
    kind: ActivationKind,
    collection: String,
    target_window: String,
    target_desktop: String,
    label: String,
    launch_action: String,
    token: String,
    desktops: HashMap<String, String>,
    /// Where the user was before.
    origin: Option<Place>,
    before_launch: HashSet<String>,
    launch_origin: String,
    launch_pid: u32,
    job_finished: bool,
    follow_focus: bool,
    browsing: bool,
    /// Where the link goes. Empty without a link.
    route: links::Link,
    /// The link itself until an app was started with it. Until then, it must not get lost.
    link: Option<WaitingLink>,
    deliver_url_after_focus: bool,
    url_handed_off: bool,
    adjusted: bool,
    focus_retried: bool,
    started: i64,
    focus_started: i64,
}

/// Desktops that KWin adds or removes at the moment.
struct DesktopChange {
    /// How many there are afterwards.
    count: usize,
    added: usize,
    before: HashSet<String>,
    then: AfterDesktops,
}

const DESKTOPS_MATCH: &str = "Every collection has a desktop of its own.";

/// What happens to the collections once the desktops are there.
enum AfterDesktops {
    /// They keep what they have.
    Keep,
    /// This one gets the new desktop.
    Give(String),
    /// Each one gets a desktop of its own.
    Spread,
}

enum AfterClose {
    Restore {
        /// The window that had the focus before the switcher opened.
        window: Option<String>,
        desktops: HashMap<String, String>,
        collection: String,
        activity: String,
    },
    ProcessLinks,
    SendDesktops(u64),
}

enum SetupOutcome {
    Status(Setup),
    Error(String),
    /// The helper changed something. Its answer is for the user and can be empty.
    Done(String),
}

enum CtrlMsg {
    Ui(UiCommand),
    UiClosed,
    Snapshot(Box<KWinSnapshot>),
    ShieldClicked,
    Service(ServiceEvent),
    Shortcut(ShortcutEvent),
    AppsDirty,
    CatalogScanned(DesktopCatalog),
    Launched(Report),
    SetupFinished(SetupOutcome),
    FileError(String),
    Tick,
}

/// Everything the controller listens to.
struct Sources {
    ui: async_channel::Receiver<UiCommand>,
    shortcuts: async_channel::Receiver<ShortcutEvent>,
    services: async_channel::Receiver<ServiceEvent>,
    link_answers: async_channel::Receiver<ServiceEvent>,
    shield_clicks: async_channel::Receiver<()>,
    snapshots: async_channel::Receiver<Box<KWinSnapshot>>,
    launches: async_channel::Receiver<Report>,
    catalogs: async_channel::Receiver<DesktopCatalog>,
    setup_outcomes: async_channel::Receiver<SetupOutcome>,
    apps_changed: async_channel::Receiver<()>,
    file_errors: async_channel::Receiver<String>,
}

impl Sources {
    /// The next message. User input comes first when several are waiting.
    async fn next(&self, deadline: Option<Instant>) -> CtrlMsg {
        async fn from<T>(source: &async_channel::Receiver<T>, wrap: fn(T) -> CtrlMsg) -> CtrlMsg {
            match source.recv().await {
                Ok(message) => wrap(message),
                Err(_) => std::future::pending().await,
            }
        }
        let ui = async {
            match self.ui.recv().await {
                Ok(command) => CtrlMsg::Ui(command),
                Err(_) => CtrlMsg::UiClosed,
            }
        };
        let timer = async {
            match deadline {
                Some(at) => {
                    smol::Timer::at(at).await;
                    CtrlMsg::Tick
                }
                None => std::future::pending().await,
            }
        };
        // `or` prefers its first argument when both are ready. A link belongs to the desktop that was
        // visible when it came, so the desktops come before the links.
        ui.or(from(&self.shortcuts, CtrlMsg::Shortcut))
            .or(from(&self.shield_clicks, |()| CtrlMsg::ShieldClicked))
            .or(from(&self.snapshots, CtrlMsg::Snapshot))
            .or(from(&self.services, CtrlMsg::Service))
            .or(from(&self.link_answers, CtrlMsg::Service))
            .or(from(&self.launches, CtrlMsg::Launched))
            .or(from(&self.catalogs, CtrlMsg::CatalogScanned))
            .or(from(&self.setup_outcomes, CtrlMsg::SetupFinished))
            .or(from(&self.apps_changed, |()| CtrlMsg::AppsDirty))
            .or(from(&self.file_errors, CtrlMsg::FileError))
            .or(timer)
            .await
    }
}

/// A link that was clicked in another app. It waits while the screen is locked or another link opens.
struct WaitingLink {
    url: String,
    token: String,
    /// The collection that was visible when the link arrived, if the desktops were known. A link
    /// before it may lead to another one.
    collection: Option<String>,
    /// The user agreed to open it.
    confirmed: bool,
}

struct Controller {
    config_dir: PathBuf,
    state_dir: PathBuf,
    files: LocalFiles,
    prefs: ModelPreferences,
    /// There were no settings, and the user has not decided yet what the app may do. Until then, it
    /// changes nothing.
    first_start: bool,
    /// No app has a place yet, because nobody knows which ones are installed.
    needs_first_apps: bool,
    usage: ModelUsage,
    kwin: KWinHandle,
    kwin_snapshot: KWinSnapshot,
    catalog: Arc<DesktopCatalog>,
    apps_ready: bool,
    shortcuts: ShortcutsManager,
    work: Workspace,
    running: Inventory,
    model: SwitcherModel,
    selected: Selection,

    ui_tx: async_channel::Sender<Event>,
    catalog_tx: async_channel::Sender<DesktopCatalog>,
    launch_tx: async_channel::Sender<Report>,
    setup_tx: async_channel::Sender<SetupOutcome>,

    args: Arguments,
    startup_token: String,
    setup_path: Option<PathBuf>,
    setup_running: bool,
    setup_queue: VecDeque<Vec<String>>,
    /// What the setup helper said last.
    setup: Setup,
    /// What Ctrl+Z takes back.
    steps: Steps,
    metrics: bool,

    // Appearance state
    system_dark: bool,
    icon_theme: String,
    is_animated: bool,
    last_dark: bool,
    last_theme: String,

    // Presentation / overlay state
    overlay_output: Option<ScreenInfo>,
    visible: bool,
    focused: bool,
    awaiting_close: bool,
    after_close: Vec<AfterClose>,
    want_switcher: bool,
    /// Follows as soon as the current link has reached its app.
    want_collection: Option<String>,
    warmup_pending: bool,
    ready_observed: bool,
    /// Whether the switcher had the keyboard since the start.
    had_focus: bool,
    settings_open: bool,
    settings_ready: bool,
    settings_request: i64,
    settings_focus_until: i64,
    alt: bool,
    control: bool,
    wheel: i32,
    last_opened: i64,
    input_started: i64,
    highlight_started: i64,

    // Operations & queues
    operation: Option<Operation>,
    operation_serial: u64,
    desktop_change: Option<DesktopChange>,
    previous: Option<model::WindowInfo>,
    previous_desktops: HashMap<String, String>,
    previous_collection: String,
    previous_activity: String,
    message: Notice,
    settings_error: String,
    usage_error: String,
    waiting_links: VecDeque<WaitingLink>,
    link_answers_tx: async_channel::Sender<ServiceEvent>,
    shutting_down: bool,

    // Deadlines (all zero-polling via smol::Timer)
    operation_deadline: Option<Instant>,
    desktop_change_deadline: Option<Instant>,
    prefs_save_deadline: Option<Instant>,
    usage_save_deadline: Option<Instant>,
    settings_emit_deadline: Option<Instant>,
    focus_watchdog_deadline: Option<(Instant, i64)>,
    /// Until then, a lost focus only means that KWin has changed the desktop for the open switcher.
    follows_until: Option<Instant>,
    close_barrier_deadline: Option<(Instant, i64)>,
    want_switcher_deadline: Option<Instant>,
    /// Set when the first link arrives before the app is ready.
    link_deadline: Option<Instant>,
    /// Set when the windows changed since `running` and `model` were built.
    catch_up_deadline: Option<Instant>,
}

impl Controller {
    #[allow(clippy::too_many_arguments)]
    fn new(
        files: LocalFiles,
        kwin: KWinHandle,
        shortcuts: ShortcutsManager,
        args: Arguments,
        startup_token: String,
        ui_tx: async_channel::Sender<Event>,
        catalog_tx: async_channel::Sender<DesktopCatalog>,
        launch_tx: async_channel::Sender<Report>,
        setup_tx: async_channel::Sender<SetupOutcome>,
        link_answers_tx: async_channel::Sender<ServiceEvent>,
    ) -> Self {
        let config_dir = preferences::config_dir();
        let state_dir = preferences::state_dir();
        preferences::move_state_files(&config_dir, &state_dir);
        let settings = read_json(&config_dir.join("settings.json"));
        let statistics = read_json(&state_dir.join("usage.json"));
        let prefs = parse_preferences(&settings.object);
        let first_start = settings.missing;
        let mut usage = ModelUsage::default();
        if !usage.load(&statistics.object) && statistics.error.is_empty() {
            files.journal(Journal::clear);
        }
        let settings_error = settings.error;
        let usage_error = statistics.error;
        let problem = [&settings_error, &usage_error];
        let problem = problem.into_iter().find(|problem| !problem.is_empty());
        let message = Notice {
            number: 1,
            text: problem.cloned().unwrap_or_default(),
            problem: true,
        };

        let theme_info = dbus_service::read_kdeglobals_theme();
        let system_dark = theme_info.dark.unwrap_or(true);
        let is_animated = theme_info.is_animated();
        let icon_theme = theme_info.icon_theme;
        let last_dark = effective_dark(prefs.appearance, system_dark);
        let last_theme = icon_theme.clone();
        let setup_path = args.setup.clone();
        let metrics = args.metrics;
        let warmup_pending =
            args.daemon && !args.switcher && !args.settings && args.route.is_none();

        Self {
            config_dir,
            state_dir,
            files,
            prefs,
            first_start,
            needs_first_apps: first_start,
            usage,
            kwin,
            kwin_snapshot: KWinSnapshot::default(),
            catalog: Arc::default(),
            apps_ready: false,
            shortcuts,
            work: Workspace::default(),
            running: Inventory::default(),
            model: SwitcherModel::default(),
            selected: Selection::default(),
            ui_tx,
            catalog_tx,
            launch_tx,
            setup_tx,
            args,
            startup_token,
            setup_path,
            setup_running: false,
            setup_queue: VecDeque::new(),
            setup: Setup::default(),
            steps: Steps::default(),
            metrics,
            system_dark,
            icon_theme,
            is_animated,
            last_dark,
            last_theme,
            overlay_output: None,
            visible: false,
            focused: false,
            awaiting_close: false,
            after_close: Vec::new(),
            want_switcher: false,
            want_collection: None,
            warmup_pending,
            ready_observed: false,
            had_focus: false,
            settings_open: false,
            settings_ready: false,
            settings_request: 0,
            settings_focus_until: 0,
            alt: false,
            control: false,
            wheel: 0,
            last_opened: 0,
            input_started: 0,
            highlight_started: 0,
            operation: None,
            operation_serial: 0,
            desktop_change: None,
            previous: None,
            previous_desktops: HashMap::new(),
            previous_collection: String::new(),
            previous_activity: String::new(),
            message,
            settings_error,
            usage_error,
            waiting_links: VecDeque::new(),
            link_answers_tx,
            shutting_down: false,
            operation_deadline: None,
            desktop_change_deadline: None,
            prefs_save_deadline: None,
            usage_save_deadline: None,
            settings_emit_deadline: None,
            focus_watchdog_deadline: None,
            follows_until: None,
            close_barrier_deadline: None,
            want_switcher_deadline: None,
            link_deadline: None,
            catch_up_deadline: None,
        }
    }

    async fn run(&mut self, sources: Sources) {
        // The UI needs the palette and the icon theme before anything else.
        self.emit(Event::Hello {
            theme: self.last_theme.clone(),
            dark: self.last_dark,
            setup: self.setup_path.is_some(),
            first_start: self.first_start,
        });
        self.spawn_catalog_scan();

        let startup_token = std::mem::take(&mut self.startup_token);
        let asks_first = self.first_start && !self.args.enable_shortcuts && self.args.daemon;
        if self.args.settings || asks_first {
            self.show_settings_with_token(&startup_token);
        }
        if self.args.switcher {
            self.show_switcher();
        }
        if let Some(url) = self.args.route.clone() {
            self.receive_link(url, startup_token, false);
        }

        if self.args.enable_shortcuts || self.args.disable_shortcuts {
            let enable = self.args.enable_shortcuts && !self.args.disable_shortcuts;
            self.enable_shortcuts(enable).await;
        } else if self.prefs.shortcuts_enabled {
            // This takes a while, and the switcher may already be wanted.
            let (shortcuts, preferences) = (self.shortcuts.clone(), self.prefs.clone());
            thread::Builder::new()
                .name("dc-shortcuts".to_string())
                .spawn(move || smol::block_on(shortcuts.enable_async(&preferences, Keys::Kept)))
                .ok();
        }

        while !self.shutting_down {
            self.process_due_timers();
            let message = sources.next(self.earliest_deadline()).await;
            if !matches!(message, CtrlMsg::Snapshot(_)) {
                self.catch_up();
            }
            match message {
                CtrlMsg::Ui(command) => self.handle_ui_command(command).await,
                CtrlMsg::UiClosed => self.shutting_down = true,
                CtrlMsg::Snapshot(snapshot) => self.handle_snapshot(*snapshot),
                CtrlMsg::ShieldClicked => self.cancel(true),
                CtrlMsg::Service(event) => self.handle_service_event(event).await,
                CtrlMsg::Shortcut(event) => self.handle_shortcut_event(event),
                CtrlMsg::AppsDirty => self.spawn_catalog_scan(),
                CtrlMsg::CatalogScanned(catalog) => {
                    self.catalog = Arc::new(catalog);
                    self.apps_ready = true;
                    self.add_first_apps();
                    self.rebuild();
                }
                CtrlMsg::Launched(report) => self.handle_launch_report(report),
                CtrlMsg::SetupFinished(outcome) => self.handle_setup_outcome(outcome),
                CtrlMsg::FileError(error) => self.report_problem(error),
                CtrlMsg::Tick => {}
            }
        }

        self.shutdown(sources).await;
    }

    async fn shutdown(&mut self, sources: Sources) {
        self.open_last_links(&sources);
        if self.visible {
            self.visible = false;
            self.kwin.clear_click_shields();
        }
        // `LocalFiles` finishes its queue before the app ends.
        if self.prefs_save_deadline.take().is_some() {
            self.save_preferences();
        }
        if self.usage_save_deadline.take().is_some() {
            self.save_usage();
        }
        let limit = async {
            smol::Timer::after(SHORTCUTS_SHUTDOWN_TIMEOUT).await;
        };
        self.shortcuts.shutdown_inactive_async().or(limit).await;
        self.kwin.shutdown();
    }

    fn emit(&self, event: Event) {
        let _ = self.ui_tx.try_send(event);
    }

    fn ready(&self) -> bool {
        self.kwin_snapshot.ready && self.apps_ready && !self.work.visible_desktops.is_empty()
    }

    fn can_present(&self) -> bool {
        self.ready() && !self.kwin_snapshot.locked
    }

    fn spawn_catalog_scan(&self) {
        let tx = self.catalog_tx.clone();
        thread::Builder::new()
            .name("dc-app-scan".to_string())
            .spawn(move || {
                let catalog = DesktopCatalog::scan();
                let _ = tx.send_blocking(catalog);
            })
            .ok();
    }

    fn earliest_deadline(&self) -> Option<Instant> {
        let mut earliest: Option<Instant> = None;
        let mut consider = |d: Option<Instant>| {
            if let Some(t) = d {
                earliest = Some(match earliest {
                    Some(prev) => prev.min(t),
                    None => t,
                });
            }
        };
        consider(self.operation_deadline);
        consider(self.desktop_change_deadline);
        consider(self.prefs_save_deadline);
        consider(self.usage_save_deadline);
        consider(self.settings_emit_deadline);
        consider(self.focus_watchdog_deadline.map(|(t, _)| t));
        consider(self.close_barrier_deadline.map(|(t, _)| t));
        consider(self.want_switcher_deadline);
        if !self.waiting_links.is_empty() {
            consider(self.link_deadline);
        }
        consider(self.catch_up_deadline);
        earliest
    }

    fn process_due_timers(&mut self) {
        let now = Instant::now();

        if self.prefs_save_deadline.is_some_and(|d| d <= now) {
            self.prefs_save_deadline = None;
            self.save_preferences();
        }
        if self.usage_save_deadline.is_some_and(|d| d <= now) {
            self.usage_save_deadline = None;
            self.save_usage();
        }
        if self.settings_emit_deadline.is_some_and(|d| d <= now) {
            self.settings_emit_deadline = None;
            if self.settings_open {
                let state = self.settings_state();
                self.emit(Event::Settings(Box::new(state)));
            }
        }
        if let Some((d, opened)) = self.focus_watchdog_deadline
            && d <= now
        {
            self.focus_watchdog_deadline = None;
            if self.visible && self.last_opened == opened && !self.focused {
                self.cancel(false);
                self.report_problem("KWin did not give the switcher keyboard focus.");
            }
        }
        if let Some((d, session)) = self.close_barrier_deadline
            && d <= now
        {
            self.close_barrier_deadline = None;
            if self.awaiting_close && session == self.last_opened {
                self.after_close.clear();
                self.awaiting_close = false;
                self.report_problem("The switcher did not confirm that its surface closed.");
            }
        }
        if self.want_switcher_deadline.is_some_and(|d| d <= now) {
            self.want_switcher_deadline = None;
            if self.want_switcher {
                self.want_switcher = false;
                self.report_problem("Waiting for KWin Wayland and an active output.");
                self.show_settings_with_token("");
            }
        }
        if self.link_deadline.is_some_and(|d| d <= now) {
            self.open_links_without_kwin();
        }
        if self.operation_deadline.is_some_and(|d| d <= now) {
            self.operation_deadline = None;
            self.timed_out();
        }
        if self.desktop_change_deadline.is_some_and(|d| d <= now) {
            self.finish_desktop_change(true);
        }
    }

    fn handle_snapshot(&mut self, snapshot: KWinSnapshot) {
        let before = std::mem::replace(&mut self.kwin_snapshot, snapshot);
        self.work = self.kwin_snapshot.workspace.clone();
        let now = &self.kwin_snapshot;
        let screen_lost = before
            .screens
            .iter()
            .any(|screen| now.screen(&screen.name).is_none());
        let only_windows_changed = (before.connected, before.ready, before.locked)
            == (now.connected, now.ready, now.locked)
            && before.workspace == now.workspace
            && before.screens == now.screens
            && before.primary_screen == now.primary_screen;
        if self.visible && screen_lost {
            self.cancel(false);
        }
        if only_windows_changed && self.is_idle() {
            // Window titles change all the time. Collect changes unless somebody looks.
            self.catch_up_deadline
                .get_or_insert_with(|| Instant::now() + CATCH_UP_DELAY);
        } else {
            self.rebuild();
        }
    }

    fn add_first_apps(&mut self) {
        if self.apps_ready && std::mem::take(&mut self.needs_first_apps) {
            starting_apps::add(&mut self.prefs, &self.catalog.apps);
            self.schedule_prefs_save();
        }
    }

    /// Whether nobody sees or waits for the state of the windows.
    fn is_idle(&self) -> bool {
        self.ready_observed
            && !self.visible
            && !self.settings_open
            && !self.want_switcher
            && !self.warmup_pending
            && self.operation.is_none()
            && self.desktop_change.is_none()
            && self.waiting_links.is_empty()
            && self.settings_focus_until <= monotonic_micros()
    }

    fn catch_up(&mut self) {
        if self.catch_up_deadline.is_some() {
            self.rebuild();
        }
    }

    async fn handle_service_event(&mut self, event: ServiceEvent) {
        match event {
            ServiceEvent::OpenSwitcher => self.show_switcher(),
            ServiceEvent::OpenSettings(token) => self.show_settings_with_token(&token),
            ServiceEvent::EnableShortcuts(enabled) => self.enable_shortcuts(enabled).await,
            ServiceEvent::RouteLink {
                url,
                token,
                confirmed,
            } => self.receive_link(url, token, confirmed),
            ServiceEvent::RestoreCollection => self.restore_collection(),
            ServiceEvent::Quit => self.request_quit(),
            ServiceEvent::SystemDarkChanged(dark) => {
                self.system_dark = dark;
                self.refresh_appearance();
            }
            ServiceEvent::IconThemeChanged(theme) => {
                if !theme.is_empty() {
                    self.icon_theme = theme;
                    self.refresh_appearance();
                }
            }
            ServiceEvent::AnimationsChanged(is_animated) => {
                if self.is_animated != is_animated {
                    self.is_animated = is_animated;
                    self.schedule_settings();
                }
            }
        }
    }

    fn handle_shortcut_event(&mut self, event: ShortcutEvent) {
        match event {
            ShortcutEvent::Triggered(id) => self.trigger_shortcut(&id),
            ShortcutEvent::ChangedElsewhere { id, keys } => {
                let saved = self.prefs.shortcuts.get(&id).cloned().unwrap_or_default();
                let key = key_to_show(&saved, keys);
                if key != saved {
                    self.prefs.shortcuts.insert(id, key);
                    self.schedule_prefs_save();
                }
                self.schedule_settings();
            }
            ShortcutEvent::Changed => {
                let err = self.shortcuts.last_error();
                if !err.is_empty() {
                    self.report_problem(err);
                }
                self.schedule_settings();
            }
        }
    }

    async fn handle_ui_command(&mut self, command: UiCommand) {
        let before = command.can_be_undone().then(|| Choices::of(&self.prefs));
        self.do_ui_command(command).await;
        if let Some(before) = before {
            self.steps.add(before, &self.prefs);
        }
    }

    async fn do_ui_command(&mut self, command: UiCommand) {
        match command {
            UiCommand::Closed { session } => self.presentation_closed(session),
            UiCommand::Focus { session, active } => self.presentation_focus(session, active),
            UiCommand::Key {
                session,
                key,
                mods,
                text,
                received,
                inhibited,
            } => {
                if self.visible && session == self.last_opened {
                    let now = monotonic_micros();
                    self.input_started = if received <= now && received > now - 2_000_000 {
                        received
                    } else {
                        now
                    };
                    self.key_press(&key, mods, text.as_deref().unwrap_or(""), inhibited);
                    self.input_started = 0;
                }
            }
            UiCommand::Modifiers { session, mods } => {
                if self.visible && session == self.last_opened {
                    self.modifiers_changed(mods);
                }
            }
            UiCommand::Wheel { session, delta } => {
                if self.visible && session == self.last_opened {
                    self.wheel_scroll(delta);
                }
            }
            UiCommand::Cancel { session } => {
                if self.visible && session == self.last_opened {
                    self.cancel(true);
                }
            }
            UiCommand::Pick {
                session,
                row,
                token,
                activate,
            } => {
                if self.visible && session == self.last_opened {
                    self.pick(&row, &token, activate);
                }
            }
            UiCommand::ChooseRow { session, row } => {
                if self.visible && session == self.last_opened {
                    self.choose_row(&row);
                }
            }
            UiCommand::SortApps { session } => {
                if self.visible && session == self.last_opened {
                    self.open_settings("", true);
                }
            }
            UiCommand::ActivationToken { serial, token } => {
                if let Some(op) = &mut self.operation
                    && op.serial == serial
                    && op.phase == Phase::Token
                {
                    op.token = token.unwrap_or_default();
                    self.send_desktops();
                }
            }
            UiCommand::SettingsReady { request } => {
                if self.settings_request != 0 && request == self.settings_request {
                    self.settings_open = true;
                    if !self.settings_ready {
                        self.settings_ready = true;
                        if !self.message.problem {
                            // The window before this one has shown it.
                            self.message.text.clear();
                        }
                        self.focus_settings_window();
                        self.schedule_settings();
                        self.run_setup(&[]);
                    }
                }
            }
            UiCommand::SettingsClosed { request } => {
                if self.settings_request != 0 && request == self.settings_request {
                    self.settings_open = false;
                }
            }
            UiCommand::Quit => self.request_quit(),
            UiCommand::RequestDiagnostics => {
                let diag = self.diagnostics();
                self.emit(Event::Diagnostics(diag));
            }
            UiCommand::RefreshApps => self.spawn_catalog_scan(),
            UiCommand::CollectionAdd { app, keeps } => self.add_collection(app, keeps),
            UiCommand::CollectionRemove { id } => self.remove_collection(&id),
            UiCommand::CollectionReorder { id, offset } => self.reorder_collection(&id, offset),
            UiCommand::CollectionEdit { id, field, value } => {
                self.edit_collection(&id, &field, &value)
            }
            UiCommand::CollectionOutput {
                id,
                output,
                desktop,
            } => self.set_output_desktop(&id, &output, &desktop),
            UiCommand::CollectionApply { id } => self.start_collection(&id, false),
            UiCommand::CollectionEqualize => self.match_desktops(),
            UiCommand::RenameDesktop { id, name } => self.rename_desktop(&id, name),
            UiCommand::AppEdit { id, field, value } => self.edit_app(&id, &field, value),
            UiCommand::AppAssign {
                app,
                collection,
                on,
            } => self.assign_app(&app, &collection, on),
            UiCommand::AppPlaces {
                app,
                collections,
                quick,
                search_only,
            } => self.place_app(&app, collections, quick, search_only),
            UiCommand::SetOption { key, value } => self.set_option(&key, value),
            UiCommand::ResetOptions => self.reset_options().await,
            UiCommand::ArrangeBubbles(places) => {
                self.prefs.set_bubble_places(places);
                self.changed_preferences();
            }
            UiCommand::TuneMotion(feels) => {
                self.prefs.motion = feels;
                self.changed_preferences();
            }
            UiCommand::Undo { again } => {
                if self.steps.take(again, &mut self.prefs) {
                    self.changed_preferences();
                }
            }
            UiCommand::FactoryReset => self.factory_reset().await,
            UiCommand::ChangeShortcut { id, key, force } => {
                self.change_shortcut(&id, &key, force).await;
            }
            UiCommand::EnableShortcuts { on } => self.enable_shortcuts(on).await,
            UiCommand::ClearPast => self.clear_past(),
            UiCommand::ForgetApp { app } => self.forget_app(&app).await,
            UiCommand::RequestPast => self.send_past(),
            UiCommand::AddLink { app } => self.add_link(&app),
            UiCommand::RemoveLink { id } => self.remove_link(&id),
            UiCommand::OpenConfig => self.open_config_dir(),
            UiCommand::OpenKcm { panel } => self.open_kcm(&panel),
            UiCommand::Setup { feature, on } => self.handle_setup_command(&feature, on),
            UiCommand::Update { install } => self.update_app(install),
            UiCommand::FinishWelcome(choices) => self.finish_welcome(choices).await,
        }
    }

    fn request_quit(&mut self) {
        if !self.shutting_down {
            self.shutting_down = true;
            self.cancel(false);
        }
    }

    fn refresh_appearance(&mut self) {
        let dark = effective_dark(self.prefs.appearance, self.system_dark);
        let theme = self.icon_theme.clone();
        if dark != self.last_dark || theme != self.last_theme {
            self.last_dark = dark;
            self.last_theme.clone_from(&theme);
            self.emit(Event::Appearance { dark, theme });
        }
    }

    fn maybe_warmup(&mut self) {
        if self.warmup_pending && self.can_present() && !self.visible && !self.settings_open {
            self.warmup_pending = false;
            let (width, height, scale) = self.warmup_screen_metrics();
            let icons = self.warmup_icons();
            self.emit(Event::Warmup {
                icons,
                width,
                height,
                scale,
            });
        }
    }

    fn warmup_screen_metrics(&self) -> (f32, f32, f32) {
        let screen = self
            .kwin_snapshot
            .screen(&self.kwin_snapshot.primary_screen)
            .or_else(|| self.kwin_snapshot.screens.first());
        let Some(screen) = screen else {
            return (0.0, 0.0, 1.0);
        };
        let scale = self
            .work
            .output_scales
            .get(&screen.name)
            .copied()
            .unwrap_or(screen.scale);
        let scale = if scale > 0.0 { scale as f32 } else { 1.0 };
        (
            screen.geometry.width as f32,
            screen.geometry.height as f32,
            scale,
        )
    }

    fn warmup_icons(&self) -> Vec<String> {
        let mut rows = self
            .model
            .visible_rows(&self.prefs.active, &self.prefs.active);
        rows.retain(|r| r != &self.prefs.active);
        rows.insert(0, self.prefs.active.clone());
        let mut icons = Vec::new();
        for row in rows {
            for item in self.model.items(&row, &self.prefs.active, "") {
                if !item.icon.is_empty() && !icons.contains(&item.icon) {
                    icons.push(item.icon);
                    if icons.len() == 32 {
                        return icons;
                    }
                }
            }
        }
        icons
    }

    fn rebuild(&mut self) {
        self.catch_up_deadline = None;
        if self.kwin_snapshot.locked {
            if self.visible {
                self.cancel(false);
            }
            self.interrupt_operation();
        }

        if self.prefs.collections.is_empty() && !self.work.desktops.is_empty() {
            for (color, desktop) in self.work.desktops.iter().enumerate() {
                self.prefs.collections.push(ModelCollection {
                    id: new_id(),
                    name: desktop.name.clone(),
                    color,
                    desktop: desktop.id.clone(),
                    ..ModelCollection::default()
                });
            }
            self.prefs.active = matching_collection(&self.prefs, &self.work);
            self.schedule_prefs_save();
        }
        if find_collection(&self.prefs, &self.prefs.active).is_none() {
            self.prefs.active = matching_collection(&self.prefs, &self.work);
        }

        self.continue_desktop_change();
        self.follow_desktops();

        let started = monotonic_micros();
        self.running = inventory(
            &self.catalog.apps,
            &self.kwin_snapshot.windows,
            &self.prefs,
            &self.work,
        );
        self.model = build_model(&self.prefs, &self.work, &self.running);
        if self.metrics {
            eprintln!("dc rebuild_us {}", monotonic_micros() - started);
        }

        if self.visible {
            self.selected.update(&self.model, &self.prefs.active);
            self.send_overlay(true);
        }

        self.schedule_settings();
        self.maybe_warmup();
        self.refresh_appearance();
        self.continue_operation();

        if self.settings_focus_until > monotonic_micros() {
            self.focus_settings_window();
        }

        if self.ready() {
            self.link_deadline = None;
        }
        if self.ready() && !self.ready_observed {
            self.ready_observed = true;
            if self.metrics {
                eprintln!(
                    "dc ready windows {} outputs {}",
                    self.running.windows.len(),
                    self.work.visible_desktops.len()
                );
            }
        }

        if self.ready() && self.want_switcher {
            self.want_switcher = false;
            self.want_switcher_deadline = None;
            self.show_switcher();
        }
        self.process_links();
    }

    fn focus_settings_window(&mut self) {
        if self.kwin_snapshot.locked {
            return;
        }
        let pid = std::process::id();
        let now = monotonic_micros();
        if self.settings_focus_until <= now {
            self.settings_focus_until = now + 1_500_000;
        }
        if self.kwin_snapshot.settings_pids.contains(&pid) {
            self.kwin.focus_settings_window(pid);
            self.settings_focus_until = 0;
        }
    }

    fn show_settings_with_token(&mut self, token: &str) {
        self.open_settings(token, false);
    }

    fn open_settings(&mut self, token: &str, sorts: bool) {
        if self.visible {
            self.cancel(false);
        }
        self.settings_ready = false;
        self.settings_request += 1;
        let token = if token.is_empty() {
            None
        } else {
            Some(token.chars().take(512).collect())
        };
        self.emit(Event::OpenSettings {
            request: self.settings_request,
            toggle: false,
            token,
            sorts,
            displays: self.display_sizes(),
        });
    }

    fn toggle_settings(&mut self) {
        if self.visible {
            self.cancel(false);
        }
        self.settings_ready = false;
        self.settings_request += 1;
        self.emit(Event::OpenSettings {
            request: self.settings_request,
            toggle: true,
            token: None,
            sorts: false,
            displays: self.display_sizes(),
        });
    }

    fn show_switcher(&mut self) {
        if self.first_start {
            self.show_settings_with_token("");
            return;
        }
        if self.kwin_snapshot.locked && self.ready() {
            return;
        }
        if self.visible {
            if self.selected.advance(1) {
                self.mark_highlight();
                self.send_overlay(false);
            }
            return;
        }
        if self.awaiting_close {
            self.want_switcher = true;
            return;
        }
        if !self.ready() || self.prefs.active.is_empty() {
            self.want_switcher = true;
            self.want_switcher_deadline = Some(Instant::now() + WANT_SWITCHER_TIMEOUT);
            return;
        }
        if self.holds_link() {
            self.want_switcher = true;
            return;
        }
        self.operation_deadline = None;
        if let Some(op) = self.operation.take()
            && op.url_handed_off
        {
            self.mark_used(&op);
        }

        self.last_opened = monotonic_micros();
        self.highlight_started = 0;
        self.previous = self.kwin_snapshot.active_window().cloned();
        self.previous_desktops = self.work.visible_desktops.clone();
        self.previous_collection = self.prefs.active.clone();
        self.previous_activity = self.work.activity.clone();
        self.selected.open(&self.model, &self.prefs.active);

        let Some(screen) = self.switcher_screen(self.previous.as_ref()).cloned() else {
            return;
        };

        self.wheel = 0;
        self.alt = false;
        self.control = false;
        self.focused = false;
        self.message.text.clear();
        self.overlay_output = Some(screen.clone());
        self.visible = true;

        // Secondary-monitor transparent click shields
        let shields: Vec<String> = self
            .kwin_snapshot
            .screens
            .iter()
            .filter(|s| s.name != screen.name && self.work.visible_desktops.contains_key(&s.name))
            .map(|s| s.name.clone())
            .collect();
        if !shields.is_empty() {
            self.kwin.set_click_shields(shields);
        }

        self.send_overlay(true);
        let patience = if self.had_focus {
            OVERLAY_WATCHDOG_TIMEOUT
        } else {
            FIRST_OVERLAY_TIMEOUT
        };
        self.focus_watchdog_deadline = Some((Instant::now() + patience, self.last_opened));
    }

    /// The display that the switcher opens on, if this window is active.
    fn switcher_screen(&self, window: Option<&model::WindowInfo>) -> Option<&ScreenInfo> {
        let screens = &self.kwin_snapshot;
        find_collection(&self.prefs, &self.prefs.active)
            .and_then(|collection| screens.screen(&collection.output))
            .or_else(|| window.and_then(|window| screens.screen(&window.output)))
            .or_else(|| screens.screen(&screens.primary_screen))
            .or_else(|| screens.screens.first())
    }

    fn cancel(&mut self, restore: bool) {
        if !self.visible {
            return;
        }
        if self
            .operation
            .as_ref()
            .is_some_and(|op| op.phase == Phase::Token || op.browsing)
        {
            self.operation = None;
            self.operation_deadline = None;
        }
        self.awaiting_close = true;
        self.visible = false;
        self.focus_watchdog_deadline = None;
        self.kwin.clear_click_shields();
        self.send_overlay(false);
        self.close_barrier_deadline =
            Some((Instant::now() + OVERLAY_WATCHDOG_TIMEOUT, self.last_opened));

        if restore
            && self.kwin_snapshot.ready
            && !self.kwin_snapshot.locked
            && self.work.activity == self.previous_activity
        {
            let action = AfterClose::Restore {
                window: self.previous.as_ref().map(|window| window.id.clone()),
                desktops: self.previous_desktops.clone(),
                collection: self.previous_collection.clone(),
                activity: self.previous_activity.clone(),
            };
            self.after_presentation(action);
        }
        self.after_presentation(AfterClose::ProcessLinks);
    }

    fn after_presentation(&mut self, action: AfterClose) {
        if self.awaiting_close {
            self.after_close.push(action);
        } else {
            self.run_after_close(action);
        }
    }

    fn run_after_close(&mut self, action: AfterClose) {
        match action {
            AfterClose::Restore {
                window,
                desktops,
                collection,
                activity,
            } => {
                if !self.visible && self.work.activity == activity {
                    if self.prefs.apply_while_browsing && !desktops.is_empty() {
                        if !self.desktops_reached(&desktops) {
                            self.kwin.apply_desktops(desktops.clone());
                        }
                        self.set_collection_active(&collection);
                    }
                    // A window that has moved away in the meantime would take the screen with it.
                    let info = |id| self.kwin_snapshot.windows.get(id);
                    if let Some(window) = window
                        && info(&window).is_some_and(|info| info.is_on(&desktops))
                        && !self.moves_away(&window, &desktops)
                    {
                        self.kwin.focus_window(window);
                    }
                }
            }
            AfterClose::ProcessLinks => self.process_links(),
            AfterClose::SendDesktops(serial) => {
                let can_apply = {
                    let Some(op) = &self.operation else {
                        return;
                    };
                    if op.serial != serial || op.phase != Phase::Preparing {
                        return;
                    }
                    self.validate_desktop_targets(&op.desktops)
                };
                if !can_apply {
                    self.finish("KWin could not apply the collection's desktops.", false);
                    return;
                }
                let (targets, collection) = {
                    let op = self.operation.as_mut().expect("operation checked");
                    op.phase = Phase::Desktops;
                    (op.desktops.clone(), op.collection.clone())
                };
                if !self.desktops_reached(&targets) {
                    self.follows_until = self.visible.then(|| Instant::now() + FOLLOW_TIMEOUT);
                    self.kwin.apply_desktops(targets);
                }
                self.set_collection_active(&collection);
                self.continue_operation();
            }
        }
    }

    /// Whether KWin still has to confirm that this window goes to another desktop than these.
    fn moves_away(&self, window: &str, desktops: &HashMap<String, String>) -> bool {
        self.operation.as_ref().is_some_and(|op| {
            op.phase == Phase::Move
                && op.target_window == window
                && !desktops
                    .values()
                    .any(|desktop| *desktop == op.target_desktop)
        })
    }

    fn presentation_closed(&mut self, session: i64) {
        if session != self.last_opened {
            return;
        }
        if self.visible {
            self.cancel(false);
        }
        self.awaiting_close = false;
        self.close_barrier_deadline = None;
        let pending = std::mem::take(&mut self.after_close);
        for action in pending {
            self.run_after_close(action);
        }
        if self.want_switcher {
            self.want_switcher = false;
            self.want_switcher_deadline = None;
            self.show_switcher();
        }
    }

    fn presentation_focus(&mut self, session: i64, active: bool) {
        if session != self.last_opened || !self.visible {
            return;
        }
        if active {
            self.focused = true;
            self.had_focus = true;
            self.focus_watchdog_deadline = None;
        } else if self.follows_until.is_some_and(|end| Instant::now() < end) {
            // With every change of the desktop, KWin gives the keyboard to a window there.
            self.focused = false;
            self.focus_watchdog_deadline =
                Some((Instant::now() + OVERLAY_WATCHDOG_TIMEOUT, self.last_opened));
            self.emit(Event::TakeKeyboard { session });
        } else if self.focused
            && !self
                .operation
                .as_ref()
                .is_some_and(|op| op.phase == Phase::Token)
        {
            self.cancel(false);
        }
    }

    fn mark_highlight(&mut self) {
        self.highlight_started = if self.input_started > 0 {
            self.input_started
        } else {
            monotonic_micros()
        };
    }

    fn choose_row(&mut self, id: &str) {
        let prev = self.selected.row.clone();
        self.selected
            .select_row(&self.model, id, &self.prefs.active);
        if self.selected.row != prev {
            self.mark_highlight();
            self.send_overlay(true);
            // The other rows are no collections, so they have no desktops.
            if self.prefs.apply_while_browsing && self.model.row(id).is_some() {
                self.start_collection(id, true);
            }
        }
    }

    fn pick(&mut self, row: &str, token: &str, activate: bool) {
        let rows = self.selected.visible_rows(&self.model);
        if !self.visible || !rows.iter().any(|shown| shown == row) {
            return;
        }
        let candidates = if row == self.selected.row {
            self.selected.items.clone()
        } else {
            self.model.own_items(row, &self.selected.base).to_vec()
        };
        let Some(item) = candidates.into_iter().find(|v| v.token() == token) else {
            return;
        };
        if activate {
            self.start_activation(item, None);
            return;
        }
        if row == self.selected.row
            && let Some(pos) = self.selected.items.iter().position(|v| v.token() == token)
            && self.selected.index != pos as i32
            && self.selected.select(pos as i32)
        {
            self.mark_highlight();
            self.send_overlay(false);
        }
    }

    fn key_press(&mut self, key: &str, mods: u8, text: &str, inhibited: bool) {
        let shift = (mods & 1) != 0;
        let ctrl = (mods & 2) != 0;
        let alt = (mods & 4) != 0;
        let meta = (mods & 8) != 0;

        if mods == 2 && key.eq_ignore_ascii_case("m") {
            self.move_selection();
            return;
        }
        if mods == 2 && key.eq_ignore_ascii_case("p") {
            self.pin_selection();
            return;
        }
        if self.shortcuts.matches_switcher(key, meta, ctrl, alt, shift) {
            if inhibited && self.selected.advance(1) {
                self.mark_highlight();
                self.send_overlay(false);
            }
            return;
        }

        if key.len() == 1
            && let Some(ch) = key.chars().next()
            && ch.is_ascii_digit()
            && !ctrl
        {
            if alt {
                self.choose_row(QUICK_ROW);
                if self.selected.row != QUICK_ROW {
                    return;
                }
            }
            let digit = (ch as u8 - b'0') as i32;
            if self.selected.select((digit + 9) % 10) {
                self.mark_highlight();
                self.send_overlay(false);
            }
            return;
        }

        match key {
            "escape" => self.cancel(true),
            "enter" | "return" => self.activate_selection(),
            "tab" | "backtab" | "left" | "right" => {
                let dir = if key == "left" || key == "backtab" || (key == "tab" && shift) {
                    -1
                } else {
                    1
                };
                if self.selected.advance(dir) {
                    self.mark_highlight();
                    self.send_overlay(false);
                }
            }
            "up" | "down" => {
                if let Some(next) = self.selected.next_row(&self.model, key == "up") {
                    self.choose_row(&next);
                }
            }
            "backspace" => {
                if !self.selected.query.is_empty() {
                    let mut query = self.selected.query.clone();
                    query.pop();
                    self.selected.search(&self.model, &query);
                    self.mark_highlight();
                    self.send_overlay(true);
                }
            }
            _ => {
                let typed = typed_text(key, mods, text);
                if !typed.is_empty()
                    && self.selected.query.chars().count() + typed.chars().count() <= 32
                {
                    let next = format!("{}{typed}", self.selected.query);
                    self.selected.search(&self.model, &next);
                    self.mark_highlight();
                    self.send_overlay(true);
                }
            }
        }
    }

    fn modifiers_changed(&mut self, mods: u8) {
        let new_alt = (mods & 4) != 0;
        let new_control = (mods & 2) != 0;
        if new_alt && !self.alt {
            self.choose_row(QUICK_ROW);
        }
        let returns = new_control && (!self.control || self.alt && !new_alt);
        if returns && self.selected.row == QUICK_ROW {
            let last = self.selected.last_row.clone();
            self.choose_row(&last);
        }
        self.alt = new_alt;
        self.control = new_control;
    }

    fn wheel_scroll(&mut self, delta: i32) {
        self.wheel += delta.clamp(-120, 120);
        if self.wheel.abs() >= 120 {
            let dir = if self.wheel > 0 { -1 } else { 1 };
            self.wheel %= 120;
            if self.selected.advance(dir) {
                self.mark_highlight();
                self.send_overlay(false);
            }
        }
    }

    fn activate_selection(&mut self) {
        if let Some(item) = self.selected.selected.clone() {
            self.start_activation(item, None);
        } else {
            self.cancel(true);
        }
    }

    /// Whether the current operation has a link that no app got yet. Everything else waits for it.
    fn holds_link(&self) -> bool {
        self.operation
            .as_ref()
            .is_some_and(|operation| operation.link.is_some())
    }

    /// Forget the current operation. If it holds a link, this link waits again.
    fn interrupt_operation(&mut self) {
        self.operation_deadline = None;
        if let Some(link) = self.operation.take().and_then(|operation| operation.link) {
            self.waiting_links.push_front(link);
        }
    }

    fn start_activation(&mut self, item: Item, link: Option<(WaitingLink, links::Link)>) {
        if !self.ready() || self.kwin_snapshot.locked {
            return;
        }
        let (link, route) = link.unzip();
        let route = route.unwrap_or_default();
        let report = |me: &mut Self, problem: &str| {
            if link.is_some() {
                me.report_link_problem(problem);
            } else {
                me.report_problem(problem);
            }
        };
        let Some(collection) = find_collection(&self.prefs, &item.collection).cloned() else {
            report(self, "Choose an available collection.");
            return;
        };
        let mut activation = resolve_activation(
            &item,
            &self.prefs,
            &self.work,
            &self.running,
            link.is_some(),
        );
        if activation.kind == ActivationKind::Unavailable {
            report(self, &activation.error);
            return;
        }

        self.operation_serial += 1;
        let serial = self.operation_serial;
        let mut desktops = desktop_targets(&collection, &self.work);
        let mut adjusted = false;

        if activation.kind == ActivationKind::Focus
            && let Some(window) = self.running.windows.get(&activation.window)
        {
            let target = target_desktop(&collection, &self.work, &window.output);
            if !window.sticky && !window.desktops.is_empty() && !window.desktops.contains(&target) {
                let displayed = self
                    .work
                    .visible_desktops
                    .get(&window.output)
                    .cloned()
                    .unwrap_or_else(|| self.work.legacy_desktop.clone());
                let destination = if window.desktops.contains(&displayed) {
                    displayed
                } else {
                    window.desktops.last().cloned().unwrap_or_default()
                };
                adjusted = true;
                if self.work.independent_outputs
                    && self.work.visible_desktops.contains_key(&window.output)
                {
                    desktops.insert(window.output.clone(), destination);
                } else if !self.work.independent_outputs {
                    for id in desktops.values_mut() {
                        id.clone_from(&destination);
                    }
                }
            }
        }

        let mut launch_action = String::new();
        let mut deliver_url_after_focus =
            activation.kind == ActivationKind::Focus && !route.payload.is_empty();
        if activation.kind == ActivationKind::NewWindow {
            let preferred = self
                .prefs
                .apps
                .get(&item.app)
                .map(|r| r.new_window_action.as_str())
                .unwrap_or("");
            launch_action = self.catalog.new_window_action(&item.app, preferred);
            if !route.payload.is_empty() {
                if launch_action.is_empty() {
                    activation.kind = ActivationKind::Launch;
                } else if !self
                    .catalog
                    .new_window_action_accepts_url(&item.app, &launch_action)
                {
                    deliver_url_after_focus = true;
                }
            } else if launch_action.is_empty() && !self.prefs.reopen {
                report(
                    self,
                    "Choose a New Window action or enable reopen in Settings.",
                );
                return;
            }
        }

        let label = item.name.clone();
        let app_for_token = item
            .app
            .strip_suffix(".desktop")
            .unwrap_or(&item.app)
            .to_string();

        let origin = self.origin();
        self.operation = Some(Operation {
            serial,
            phase: Phase::Desktops,
            origin,
            collection: item.collection.clone(),
            item,
            kind: activation.kind,
            target_window: activation.window,
            label,
            launch_action,
            token: link.as_ref().map(|l| l.token.clone()).unwrap_or_default(),
            desktops,
            follow_focus: true,
            route,
            link,
            deliver_url_after_focus,
            adjusted,
            started: monotonic_micros(),
            ..Operation::default()
        });

        if activation.kind != ActivationKind::Focus && self.visible && self.focused {
            if let Some(op) = &mut self.operation {
                op.phase = Phase::Token;
            }
            self.operation_deadline = Some(Instant::now() + TOKEN_TIMEOUT);
            self.emit(Event::RequestActivationToken {
                serial,
                app_id: (!app_for_token.is_empty()).then_some(app_for_token),
            });
            return;
        }
        self.send_desktops();
    }

    /// Where the user is before the switcher or a link brings them somewhere else. Hidden apps appear
    /// nowhere.
    fn origin(&self) -> Option<Place> {
        let (window, collection) = if self.visible {
            (self.previous.as_ref()?, &self.previous_collection)
        } else {
            (self.kwin_snapshot.active_window()?, &self.prefs.active)
        };
        let app = self.running.app_for_window.get(&window.id)?;
        let is_hidden = self.prefs.apps.get(app).is_some_and(|rule| rule.blocked);
        if is_hidden || app == DESKTOP_FILE_ID {
            return None;
        }
        self.usage.place(app, collection)
    }

    fn start_collection(&mut self, id: &str, browsing: bool) {
        if !self.ready() || self.kwin_snapshot.locked {
            return;
        }
        let Some(collection) = find_collection(&self.prefs, id).cloned() else {
            return;
        };
        if self.holds_link() {
            self.want_collection = Some(collection.id);
            return;
        }
        self.operation_serial += 1;
        let desktops = desktop_targets(&collection, &self.work);
        self.operation = Some(Operation {
            serial: self.operation_serial,
            phase: Phase::Desktops,
            collection: collection.id,
            label: collection.name,
            desktops,
            follow_focus: true,
            browsing,
            started: monotonic_micros(),
            ..Operation::default()
        });
        self.send_desktops();
    }

    fn send_desktops(&mut self) {
        let (serial, browsing, missing_desktop) = {
            let Some(op) = &mut self.operation else {
                return;
            };
            op.phase = Phase::Preparing;
            let missing = op.desktops.values().any(|id| !self.work.has_desktop(id));
            (op.serial, op.browsing, missing)
        };
        if missing_desktop {
            self.finish(
                "A desktop in this collection is unavailable. Edit its assignment in Settings.",
                false,
            );
            return;
        }
        if !browsing && self.visible {
            self.cancel(false);
        }
        self.operation_deadline = Some(Instant::now() + SWITCH_TIMEOUT);
        self.after_presentation(AfterClose::SendDesktops(serial));
    }

    fn validate_desktop_targets(&self, targets: &HashMap<String, String>) -> bool {
        if targets.is_empty() || !self.kwin_snapshot.ready {
            return false;
        }
        for (output, desktop) in targets {
            if !self.work.has_desktop(desktop) {
                return false;
            }
            if !output.is_empty() && !self.work.visible_desktops.contains_key(output) {
                return false;
            }
        }
        true
    }

    fn desktops_reached(&self, targets: &HashMap<String, String>) -> bool {
        if targets.is_empty() {
            return false;
        }
        for (output, expected) in targets {
            let actual = if output.is_empty() {
                self.work.legacy_desktop.as_str()
            } else {
                self.work
                    .visible_desktops
                    .get(output)
                    .map(String::as_str)
                    .unwrap_or("")
            };
            if actual != expected {
                return false;
            }
        }
        true
    }

    fn continue_operation(&mut self) {
        let Some(phase) = self.operation.as_ref().map(|op| op.phase) else {
            return;
        };
        match phase {
            Phase::Token | Phase::Preparing => {}
            Phase::Desktops => {
                let reached = self
                    .operation
                    .as_ref()
                    .is_some_and(|op| self.desktops_reached(&op.desktops));
                if !reached {
                    return;
                }
                let (kind, label) = {
                    let op = self.operation.as_ref().expect("op present");
                    (op.kind, op.label.clone())
                };
                match kind {
                    ActivationKind::Focus => self.focus_operation(),
                    ActivationKind::Launch | ActivationKind::NewWindow => self.launch_operation(),
                    ActivationKind::Unavailable => {
                        // The switcher shows it anyway.
                        let text = if self.visible {
                            String::new()
                        } else {
                            format!("{label} is active.")
                        };
                        self.finish(&text, true);
                    }
                }
            }
            Phase::Focus => {
                let (
                    target_window,
                    adjusted,
                    label,
                    focus_started,
                    deliver_after_focus,
                    url_handed_off,
                ) = {
                    let op = self.operation.as_ref().expect("op present");
                    (
                        op.target_window.clone(),
                        op.adjusted,
                        op.label.clone(),
                        op.focus_started,
                        op.deliver_url_after_focus,
                        op.url_handed_off,
                    )
                };
                let active_id = self
                    .kwin_snapshot
                    .active_window()
                    .map(|w| w.id.as_str())
                    .unwrap_or("");
                if active_id == target_window {
                    if self.metrics {
                        eprintln!("dc focus_ack_us {}", monotonic_micros() - focus_started);
                    }
                    if deliver_after_focus {
                        self.deliver_link();
                        return;
                    }
                    let msg = if url_handed_off {
                        format!("Handed the link to {label}.")
                    } else if adjusted {
                        format!(
                            "Focused {label} on its actual desktop. Restore reapplies the collection."
                        )
                    } else {
                        format!("Focused {label}.")
                    };
                    self.finish(&msg, true);
                } else if !self.running.windows.contains_key(&target_window) {
                    if deliver_after_focus {
                        self.deliver_link();
                    } else if url_handed_off {
                        self.finish(&format!("Handed the link to {label}."), true);
                    } else {
                        self.finish("That window closed before it could be focused.", false);
                    }
                }
            }
            Phase::Launch => {
                let active = self
                    .kwin_snapshot
                    .active_window()
                    .map(|w| w.id.clone())
                    .unwrap_or_default();
                let (
                    app_id,
                    job_finished,
                    launch_pid,
                    before_launch,
                    collection_id,
                    label,
                    url_handed_off,
                ) = {
                    let op = self.operation.as_mut().expect("op present");
                    let window_ids = self
                        .running
                        .windows_for_app
                        .get(&op.item.app)
                        .cloned()
                        .unwrap_or_default();
                    if !active.is_empty()
                        && active != op.launch_origin
                        && !window_ids.contains(&active)
                    {
                        op.follow_focus = false;
                    }
                    (
                        op.item.app.clone(),
                        op.job_finished,
                        op.launch_pid,
                        op.before_launch.clone(),
                        op.collection.clone(),
                        op.label.clone(),
                        op.url_handed_off,
                    )
                };
                if !job_finished {
                    return;
                }
                let Some(collection) = find_collection(&self.prefs, &collection_id).cloned() else {
                    if url_handed_off {
                        self.finish(&format!("Handed the link to {label}."), true);
                    } else {
                        self.finish("The launch collection is unavailable.", false);
                    }
                    return;
                };
                let window_ids = self
                    .running
                    .windows_for_app
                    .get(&app_id)
                    .cloned()
                    .unwrap_or_default();
                let mut fresh = Vec::new();
                let mut by_pid = Vec::new();
                for id in window_ids {
                    if !before_launch.contains(&id) {
                        if launch_pid > 0
                            && self
                                .running
                                .windows
                                .get(&id)
                                .is_some_and(|w| w.pid == launch_pid)
                        {
                            by_pid.push(id.clone());
                        }
                        fresh.push(id);
                    }
                }
                if fresh.is_empty() {
                    return;
                }
                // A browser can open all windows of the last time again. The first one in this list
                // had the focus last.
                let candidates = if by_pid.is_empty() { fresh } else { by_pid };
                let target_id = candidates
                    .iter()
                    .find(|id| **id == active)
                    .unwrap_or(&candidates[0])
                    .clone();
                let Some(window) = self.running.windows.get(&target_id).cloned() else {
                    return;
                };
                let (follow_focus, desktops_map, deliver_after_focus) = {
                    let op = self.operation.as_mut().expect("op present");
                    op.target_window.clone_from(&target_id);
                    (
                        op.follow_focus,
                        op.desktops.clone(),
                        op.deliver_url_after_focus,
                    )
                };
                let desktops_ok = self.desktops_reached(&desktops_map);
                if (!follow_focus || !desktops_ok) && !deliver_after_focus {
                    let msg = if url_handed_off {
                        format!("Handed the link to {label}.")
                    } else {
                        let where_text = if window.sticky {
                            "All Desktops".to_string()
                        } else {
                            self.work.desktop_name(
                                window.desktops.first().map(String::as_str).unwrap_or(""),
                            )
                        };
                        format!("{label} opened. Its window is on {where_text}.")
                    };
                    self.finish(&msg, true);
                    return;
                }
                if local_window(&window, &collection, &self.work) {
                    self.focus_operation();
                    return;
                }
                let target_desktop = target_desktop(&collection, &self.work, &window.output);
                if window.movable && self.work.has_desktop(&target_desktop) {
                    self.kwin
                        .move_window(window.id.clone(), target_desktop.clone());
                    if let Some(op) = &mut self.operation {
                        op.target_desktop = target_desktop;
                        op.phase = Phase::MoveNew;
                    }
                    self.operation_deadline = Some(Instant::now() + SWITCH_TIMEOUT);
                } else if deliver_after_focus {
                    self.focus_operation();
                } else if url_handed_off {
                    self.finish(&format!("Handed the link to {label}."), true);
                } else {
                    self.finish(
                        &format!(
                            "{label} opened, but KWin could not place it in {}.",
                            collection.name
                        ),
                        false,
                    );
                }
            }
            Phase::Move | Phase::MoveNew | Phase::Pin => {
                let (target_window, target_desktop) = {
                    let op = self.operation.as_ref().expect("op present");
                    (op.target_window.clone(), op.target_desktop.clone())
                };
                let Some(window) = self.running.windows.get(&target_window) else {
                    self.finish(
                        "The window closed before its placement could be confirmed.",
                        false,
                    );
                    return;
                };
                if phase == Phase::Pin && window.sticky {
                    self.finish("Window pinned to All Desktops.", true);
                } else if phase != Phase::Pin
                    && !window.sticky
                    && window.desktops.len() == 1
                    && window.desktops[0] == target_desktop
                {
                    if phase == Phase::MoveNew {
                        self.focus_operation();
                    } else {
                        let name = self.work.desktop_name(&target_desktop);
                        self.finish(&format!("Moved window to {name}."), true);
                    }
                }
            }
        }
    }

    fn focus_operation(&mut self) {
        let (target_window, expected_app) = {
            let Some(op) = &self.operation else {
                return;
            };
            (op.target_window.clone(), op.item.app.clone())
        };
        let valid = self.running.windows.contains_key(&target_window)
            && self
                .running
                .app_for_window
                .get(&target_window)
                .map(String::as_str)
                == Some(expected_app.as_str());
        if !valid {
            self.finish("The selected window is no longer available.", false);
            return;
        }
        if let Some(op) = &mut self.operation {
            op.phase = Phase::Focus;
            op.focus_started = monotonic_micros();
        }
        self.kwin.focus_window(target_window);
        self.operation_deadline = Some(Instant::now() + FOCUS_TIMEOUT);
        self.continue_operation();
    }

    fn launch_operation(&mut self) {
        let (item, has_address, link, deliver_after_focus) = {
            let Some(op) = &self.operation else {
                return;
            };
            (
                op.item.clone(),
                !op.route.payload.is_empty(),
                op.link.is_some(),
                op.deliver_url_after_focus,
            )
        };
        let mut launch_action = self
            .operation
            .as_ref()
            .map(|op| op.launch_action.clone())
            .unwrap_or_default();

        if !has_address {
            let checked = resolve_activation(&item, &self.prefs, &self.work, &self.running, link);
            if checked.kind == ActivationKind::Focus {
                if let Some(op) = &mut self.operation {
                    op.target_window = checked.window;
                }
                self.focus_operation();
                return;
            }
            if checked.kind == ActivationKind::Unavailable {
                self.finish(&checked.error, false);
                return;
            }
            launch_action = if checked.kind == ActivationKind::NewWindow {
                let preferred = self
                    .prefs
                    .apps
                    .get(&item.app)
                    .map(|r| r.new_window_action.as_str())
                    .unwrap_or("");
                self.catalog.new_window_action(&item.app, preferred)
            } else {
                String::new()
            };
            if checked.kind == ActivationKind::NewWindow
                && launch_action.is_empty()
                && !self.prefs.reopen
            {
                self.finish(
                    "This desktop entry has no available New Window action.",
                    false,
                );
                return;
            }
        }

        let before: HashSet<String> = self
            .running
            .windows_for_app
            .get(&item.app)
            .cloned()
            .unwrap_or_default()
            .into_iter()
            .collect();
        let origin = self
            .kwin_snapshot
            .active_window()
            .map(|w| w.id.clone())
            .unwrap_or_default();

        if let Some(op) = &mut self.operation {
            op.launch_action.clone_from(&launch_action);
            op.before_launch = before;
            op.launch_origin = origin;
            op.job_finished = false;
            op.phase = Phase::Launch;
        }
        self.operation_deadline = Some(Instant::now() + LAUNCH_TIMEOUT);
        self.start_app(launch_action, !deliver_after_focus);
    }

    /// Start the app of the current operation, with its link if it has one.
    fn start_app(&mut self, action: String, with_link: bool) {
        let Some(op) = &mut self.operation else {
            return;
        };
        let mut targets = if with_link && !op.route.payload.is_empty() {
            delivery::targets(&op.route, &self.running)
        } else {
            vec![Target::new(&op.item.app, String::new(), &self.running)]
        };
        targets[0].action = action;
        if with_link {
            op.link = None;
        }
        delivery::start(
            op.serial,
            targets,
            op.token.clone(),
            self.catalog.clone(),
            self.launch_tx.clone(),
        );
    }

    /// Give the link to the app without waiting for a new window.
    fn deliver_link(&mut self) {
        let Some(op) = &mut self.operation else {
            return;
        };
        op.deliver_url_after_focus = false;
        op.kind = ActivationKind::Focus;
        op.launch_action.clear();
        op.url_handed_off = false;
        op.job_finished = false;
        op.phase = Phase::Launch;
        self.operation_deadline = Some(Instant::now() + LAUNCH_TIMEOUT);
        self.start_app(String::new(), true);
    }

    fn app_name(&self, id: &str) -> String {
        let rule = self.prefs.apps.get(id).map(|rule| &rule.name);
        rule.filter(|name| !name.is_empty())
            .or_else(|| self.running.apps.get(id).map(|app| &app.name))
            .cloned()
            .unwrap_or_default()
    }

    fn handle_launch_report(&mut self, report: Report) {
        let current = self
            .operation
            .as_ref()
            .is_some_and(|op| op.serial == report.serial && op.phase == Phase::Launch);
        match report.result {
            Err(problem) if current => self.finish(&format!("Launch failed. {problem}"), false),
            Err(problem) if report.link => {
                self.report_link_problem(&format!("Launch failed. {problem}"));
            }
            Ok((app, pid)) if current => {
                let name = self.app_name(&app);
                let (finish_label, track_link_window) = {
                    let op = self.operation.as_mut().expect("operation checked");
                    if op.item.app != app {
                        // The first app failed.
                        op.item.app = app;
                        op.label = name;
                        op.kind = ActivationKind::Focus;
                    }
                    if !op.route.payload.is_empty() && !op.deliver_url_after_focus {
                        if op.kind == ActivationKind::Focus {
                            (Some(op.label.clone()), false)
                        } else {
                            op.url_handed_off = true;
                            op.launch_pid = pid;
                            op.job_finished = true;
                            (None, true)
                        }
                    } else {
                        op.launch_pid = pid;
                        op.job_finished = true;
                        (None, false)
                    }
                };
                if let Some(label) = finish_label {
                    self.finish(&format!("Handed the link to {label}."), true);
                } else {
                    if track_link_window {
                        self.operation_deadline = Some(Instant::now() + LINK_WINDOW_TIMEOUT);
                    }
                    self.continue_operation();
                }
            }
            _ => {}
        }
    }

    fn timed_out(&mut self) {
        let Some((phase, label, deliver_after_focus, url_handed_off)) =
            self.operation.as_ref().map(|op| {
                (
                    op.phase,
                    op.label.clone(),
                    op.deliver_url_after_focus,
                    op.url_handed_off,
                )
            })
        else {
            return;
        };
        match phase {
            Phase::Token => self.send_desktops(),
            Phase::Preparing | Phase::Desktops => {
                self.finish("KWin did not confirm the requested desktops.", false);
            }
            Phase::Focus => {
                if deliver_after_focus {
                    self.deliver_link();
                    return;
                }
                if url_handed_off {
                    self.finish(&format!("Handed the link to {label}."), true);
                    return;
                }
                let can_retry = self.operation.as_ref().is_some_and(|op| {
                    !op.focus_retried
                        && self.desktops_reached(&op.desktops)
                        && self.kwin_snapshot.active_window().is_none()
                });
                if can_retry {
                    if let Some(op) = &mut self.operation {
                        op.focus_retried = true;
                    }
                    self.focus_operation();
                } else {
                    self.finish("KWin did not confirm focus on the selected window.", false);
                }
            }
            Phase::Launch => {
                if url_handed_off {
                    self.finish(&format!("Handed the link to {label}."), true);
                } else if deliver_after_focus {
                    self.deliver_link();
                } else {
                    self.finish(
                        &format!(
                            "{label} did not announce a new matching window. Check its desktop entry or New Window action."
                        ),
                        false,
                    );
                }
            }
            Phase::MoveNew | Phase::Move | Phase::Pin => {
                if phase == Phase::MoveNew && url_handed_off {
                    self.finish(&format!("Handed the link to {label}."), true);
                } else if phase == Phase::MoveNew && deliver_after_focus {
                    self.deliver_link();
                } else {
                    self.finish(
                        "KWin did not confirm the requested window placement.",
                        false,
                    );
                }
            }
        }
    }

    fn finish(&mut self, status: &str, succeeded: bool) {
        let has_address = |op: &Operation| !op.route.payload.is_empty();
        if !succeeded && self.holds_link() && self.operation.as_ref().is_some_and(has_address) {
            // A desktop or a window failed, but an app can still open the link.
            self.deliver_link();
            return;
        }
        let Some(op) = self.operation.take() else {
            return;
        };
        self.operation_deadline = None;
        self.set_notice(status.to_owned(), !succeeded);
        if succeeded {
            self.mark_used(&op);
        }
        if self.metrics {
            eprintln!(
                "dc operation_us {} phase {} ok {}",
                monotonic_micros() - op.started,
                op.phase as u8,
                succeeded
            );
        }
        if !succeeded && !self.visible {
            dbus_service::send_desktop_notification(status);
        }
        if let Some(id) = self.want_collection.take() {
            self.start_collection(&id, false);
        }
        if self.want_switcher {
            self.want_switcher = false;
            self.want_switcher_deadline = None;
            self.show_switcher();
        }
        self.process_links();
    }

    fn move_selection(&mut self) {
        let (Some(item), true) = (self.selected.selected.clone(), self.visible) else {
            return;
        };
        if item.reason == Reason::Unsorted {
            self.say("This app is in no collection yet, so there is no place to move it to.");
            return;
        }
        let collection_id = if item.move_collection.is_empty() {
            &item.collection
        } else {
            &item.move_collection
        };
        let Some(collection) = find_collection(&self.prefs, collection_id).cloned() else {
            self.report_problem("The selected window or collection is no longer available.");
            return;
        };
        let Some(window) = self.running.windows.get(&item.window).cloned() else {
            self.report_problem("The selected window or collection is no longer available.");
            return;
        };
        if self
            .running
            .app_for_window
            .get(&item.window)
            .map(String::as_str)
            != Some(item.app.as_str())
        {
            self.report_problem("The selected window or collection is no longer available.");
            return;
        }
        let desktop = target_desktop(&collection, &self.work, &window.output);
        if !window.movable || !self.work.has_desktop(&desktop) {
            self.report_problem("KWin could not move the selected window.");
            return;
        }
        self.kwin.move_window(window.id, desktop.clone());
        self.operation_serial += 1;
        self.operation = Some(Operation {
            serial: self.operation_serial,
            phase: Phase::Move,
            target_window: item.window,
            target_desktop: desktop,
            started: monotonic_micros(),
            ..Operation::default()
        });
        self.operation_deadline = Some(Instant::now() + SWITCH_TIMEOUT);
        self.continue_operation();
    }

    fn pin_selection(&mut self) {
        let (Some(item), true) = (self.selected.selected.clone(), self.visible) else {
            return;
        };
        let Some(window) = self.running.windows.get(&item.window) else {
            self.report_problem("KWin could not pin the selected window.");
            return;
        };
        if self
            .running
            .app_for_window
            .get(&item.window)
            .map(String::as_str)
            != Some(item.app.as_str())
            || !window.movable
        {
            self.report_problem("KWin could not pin the selected window.");
            return;
        }
        self.kwin.pin_window(item.window.clone());
        self.operation_serial += 1;
        self.operation = Some(Operation {
            serial: self.operation_serial,
            phase: Phase::Pin,
            target_window: item.window,
            started: monotonic_micros(),
            ..Operation::default()
        });
        self.operation_deadline = Some(Instant::now() + SWITCH_TIMEOUT);
        self.continue_operation();
    }

    fn step_collection(&mut self, delta: i32) {
        let len = self.prefs.collections.len();
        if len > 0
            && let Some(idx) = collection_index(&self.prefs, &self.prefs.active)
        {
            let step = if delta < 0 { len - 1 } else { 1 };
            let target = self.prefs.collections[(idx + step) % len].id.clone();
            self.start_collection(&target, false);
        }
    }

    fn restore_collection(&mut self) {
        let active = self.prefs.active.clone();
        self.start_collection(&active, false);
    }

    fn trigger_shortcut(&mut self, id: &str) {
        if self.kwin_snapshot.locked {
            return;
        }
        match id {
            "switcher" => self.show_switcher(),
            "settings" => self.toggle_settings(),
            "restore" => self.restore_collection(),
            "next" => self.step_collection(1),
            "previous" => self.step_collection(-1),
            other => {
                if let Some(num_str) = other.strip_prefix("collection-")
                    && let Ok(num) = num_str.parse::<usize>()
                    && num >= 1
                    && num <= self.prefs.collections.len()
                {
                    let target = self.prefs.collections[num - 1].id.clone();
                    self.start_collection(&target, false);
                }
            }
        }
    }

    // -----------------------------------------------------------------------
    // Overlay / Settings projection
    // -----------------------------------------------------------------------

    fn send_overlay(&self, include_rows: bool) {
        let update = if self.visible {
            self.build_overlay_update(include_rows)
        } else {
            self.build_closed_overlay()
        };
        self.emit(Event::Overlay(Box::new(update)));
    }

    fn build_closed_overlay(&self) -> OverlayUpdate {
        let (screen, width, height) = self
            .overlay_output
            .as_ref()
            .map(|s| {
                (
                    s.name.clone(),
                    s.geometry.width as f32,
                    s.geometry.height as f32,
                )
            })
            .unwrap_or_default();
        OverlayUpdate {
            session: self.last_opened,
            visible: false,
            screen,
            width,
            height,
            ..OverlayUpdate::default()
        }
    }

    fn build_overlay_update(&self, include_rows: bool) -> OverlayUpdate {
        let (screen, width, height) = self
            .overlay_output
            .as_ref()
            .map(|s| {
                (
                    s.name.clone(),
                    s.geometry.width as f32,
                    s.geometry.height as f32,
                )
            })
            .unwrap_or_default();
        let base = &self.selected.base;
        let rows = include_rows.then(|| {
            let displays = self.displays();
            let rows = self.selected.visible_rows(&self.model);
            rows.into_iter()
                .map(|row| {
                    if row == self.selected.row {
                        let is_search = !self.selected.query.trim().is_empty();
                        let searched = is_search.then_some(base.as_str());
                        self.build_row(row, &self.selected.items, searched, &displays)
                    } else {
                        let items = self.model.own_items(&row, base);
                        self.build_row(row, items, None, &displays)
                    }
                })
                .collect()
        });
        OverlayUpdate {
            session: self.last_opened,
            visible: true,
            screen,
            width,
            height,
            selected_row: self.selected.row.clone(),
            selected_index: self.selected.index,
            query: self.selected.query.clone(),
            notice: self.message.text.clone(),
            highlight_at: self.highlight_started,
            options: rows.is_some().then(|| self.ui_options()),
            rows,
        }
    }

    /// Connector and name of every display, in their order.
    fn displays(&self) -> Vec<(String, String)> {
        let screens = &self.kwin_snapshot.screens;
        screens
            .iter()
            .map(|screen| (screen.name.clone(), screen.label(screens)))
            .collect()
    }

    /// `searched` is the collection where the user searches, if these items are results.
    fn build_row(
        &self,
        id: String,
        items: &[Item],
        searched: Option<&str>,
        displays: &[(String, String)],
    ) -> Row {
        let collection = find_collection(&self.prefs, &id);
        // The same desktop can be on several displays.
        let desktops: BTreeSet<usize> = displays
            .iter()
            .filter_map(|(output, _)| {
                let desktop = target_desktop(collection?, &self.work, output);
                let mut all = self.work.desktops.iter();
                Some(all.position(|other| other.id == desktop)? + 1)
            })
            .collect();
        let (kind, label) = match id.as_str() {
            QUICK_ROW => (RowKind::Quick, "Quick Access"),
            UNSORTED_ROW => (RowKind::Unsorted, UNSORTED),
            _ => (RowKind::Collection, collection.map_or("", |own| &own.name)),
        };
        Row {
            kind,
            label: label.to_string(),
            number: collection_index(&self.prefs, &id).map_or(0, |index| index + 1),
            desktops: desktops_in_words(&Vec::from_iter(desktops)),
            items: self.build_tiles(items, &id, searched, displays),
            id,
        }
    }

    fn build_tiles(
        &self,
        items: &[Item],
        row: &str,
        searched: Option<&str>,
        displays: &[(String, String)],
    ) -> Vec<Tile> {
        let places = Places {
            preferences: &self.prefs,
            workspace: &self.work,
            inventory: &self.running,
            displays,
        };
        items
            .iter()
            .map(|item| {
                let note = places.note(item, row, searched);
                let icon = match item.icon.as_str() {
                    "" => "application-x-executable",
                    icon => icon,
                };
                Tile {
                    token: item.token(),
                    app: item.app.clone(),
                    name: item.name.clone(),
                    title: item.title.clone(),
                    icon: icon.to_string(),
                    note: note.text,
                    mark: note.mark,
                    detail: note.detail,
                    running: item.running,
                    quick: item.quick,
                    per_collection: item.per_collection,
                    // The option for larger icons is not checked here, so that the settings can show
                    // its effect.
                    uses: if self.prefs.track {
                        self.usage.count(&item.app)
                    } else {
                        0
                    },
                }
            })
            .collect()
    }

    /// What the switcher would show for every collection, for the small picture in the settings.
    fn preview(&self) -> Preview {
        let displays = self.displays();
        // Only merging changes the rows of the collections, so one more model is enough.
        let is_merged = self.prefs.quick_mode == QuickMode::Merged;
        let other = build_model_with(
            if is_merged {
                QuickMode::Separate
            } else {
                QuickMode::Merged
            },
            &self.prefs,
            &self.work,
            &self.running,
        );
        let (merged, plain) = if is_merged {
            (&self.model, &other)
        } else {
            (&other, &self.model)
        };
        let row = |model: &SwitcherModel, id: &str, base: &str| {
            self.build_row(id.to_string(), model.own_items(id, base), None, &displays)
        };
        let search = |base: &str, letters: Option<String>, everywhere: bool| {
            let query = letters.unwrap_or_default();
            let found = if query.is_empty() {
                Vec::new()
            } else {
                self.model.search(base, base, &query, everywhere)
            };
            Search {
                found: self.build_tiles(&found, base, Some(base), &displays),
                query,
            }
        };
        let first_letters = |apps: &HashMap<String, Vec<Item>>, base: &str| {
            let mut apps = apps.get(base).into_iter().flatten();
            apps.find_map(|app| app.letters(3))
        };
        let around = |id: &str, base: &str| {
            let mut rows = self.model.visible_rows(id, base);
            rows.retain(|id| id != QUICK_ROW);
            rows
        };
        let preview = |collection: &ModelCollection| {
            let base = collection.id.as_str();
            let example = self.model.search_example(base);
            let search_all = self.prefs.search_all;
            CollectionPreview {
                plain: row(plain, base, base),
                merged: row(merged, base, base),
                quick: row(plain, QUICK_ROW, base),
                unsorted: row(plain, UNSORTED_ROW, base),
                around: around(base, base),
                here: search(base, example.clone(), false),
                everywhere: search(base, example, true),
                search_only: search(
                    base,
                    first_letters(&self.model.search_only, base),
                    search_all,
                ),
                quick_access: search(base, first_letters(&self.model.quick, base), search_all),
            }
        };
        Preview {
            collections: self.prefs.collections.iter().map(preview).collect(),
            around_unsorted: around(UNSORTED_ROW, &self.prefs.active),
        }
    }

    fn ui_options(&self) -> Options {
        Options {
            appearance: match self.prefs.appearance {
                ModelAppearance::System => UiAppearance::System,
                ModelAppearance::Light => UiAppearance::Light,
                ModelAppearance::Dark => UiAppearance::Dark,
            },
            fit: self.prefs.fit,
            adaptive: self.prefs.adaptive,
            usage_range: self.prefs.usage_range.map(|size| size as f32),
            fit_range: self.prefs.fit_range.map(|size| size as f32),
            track: self.prefs.track,
            group_windows: self.prefs.group_windows,
            search_all: self.prefs.search_all,
            apply_while_browsing: self.prefs.apply_while_browsing,
            reopen: self.prefs.reopen,
            connect_duplicates: self.prefs.connect_duplicates,
            quick_mode: self.prefs.quick_mode,
            shortcuts_enabled: self.prefs.shortcuts_enabled,
            browser_family: self.prefs.browser_family.clone(),
            browser_fallback: self.prefs.browser_fallback,
            sanitize: self.prefs.sanitize,
            auto_manage_desktops: self.prefs.auto_manage_desktops,
            keep_running_in_background: self.prefs.keep_running_in_background,
        }
    }

    fn ui_desktops(&self) -> Vec<Choice> {
        self.work
            .desktops
            .iter()
            .map(|d| Choice {
                id: d.id.clone(),
                name: d.name.clone(),
            })
            .collect()
    }

    /// GPUI rounds the scale of a display, so it does not know them exactly.
    fn display_sizes(&self) -> Vec<[u32; 2]> {
        let screens = self.kwin_snapshot.screens.iter();
        let length = |length: i32| length.max(0) as u32;
        screens
            .map(|screen| [screen.geometry.width, screen.geometry.height].map(length))
            .collect()
    }

    fn ui_outputs(&self) -> Vec<Output> {
        let screens = &self.kwin_snapshot.screens;
        screens
            .iter()
            .filter_map(|screen| {
                let desktop_id = self.work.visible_desktops.get(&screen.name)?;
                if desktop_id.is_empty() {
                    return None;
                }
                let scale = self
                    .work
                    .output_scales
                    .get(&screen.name)
                    .copied()
                    .unwrap_or(screen.scale) as f32;
                Some(Output {
                    id: screen.name.clone(),
                    name: screen.label(screens),
                    desktop: self.work.desktop_name(desktop_id),
                    scale,
                    x: screen.geometry.x,
                    y: screen.geometry.y,
                    width: screen.geometry.width.max(0) as u32,
                    height: screen.geometry.height.max(0) as u32,
                    primary: screen.name == self.kwin_snapshot.primary_screen,
                    built_in: screen.is_built_in(),
                })
            })
            .collect()
    }

    fn active_name(&self) -> String {
        find_collection(&self.prefs, &self.prefs.active)
            .map(|c| c.name.clone())
            .unwrap_or_else(|| "No collection".to_string())
    }

    fn settings_state(&self) -> UiPreferences {
        let app_name = |id: &String| {
            let own = self.prefs.apps.get(id).map(|rule| &rule.name);
            own.filter(|name| !name.is_empty())
                .or_else(|| self.running.apps.get(id).map(|app| &app.name))
                .cloned()
                .unwrap_or_default()
        };
        let previous = self.previous_apps();
        let undecided = without_link_choices(&self.prefs);
        let automatic = |editor: bool, collection: &str| {
            let app = automatic_app(
                editor,
                collection,
                &undecided,
                &self.work,
                &self.running,
                &previous,
            );
            app.as_ref().map(app_name).unwrap_or_default()
        };
        let collections: Vec<UiCollection> = self
            .prefs
            .collections
            .iter()
            .map(|c| UiCollection {
                id: c.id.clone(),
                name: c.name.clone(),
                color: c.color,
                desktop: c.desktop.clone(),
                output: c.output.clone(),
                assignments: c
                    .desktops_by_output
                    .iter()
                    .map(|(k, v)| (k.clone(), v.clone()))
                    .collect::<BTreeMap<_, _>>(),
                browser: c.browser.clone(),
                editor: c.editor.clone(),
                automatic_browser: automatic(false, &c.id),
                automatic_editor: automatic(true, &c.id),
                own_desktops: own_desktops(&self.prefs, &self.work, &c.id).len(),
            })
            .collect();

        let mut apps: Vec<platform::Application> = Vec::new();

        for (id, app) in &self.running.apps {
            let is_running = self.running.windows_for_app.contains_key(id);
            let configured = self.prefs.apps.contains_key(id);
            if !app.listed && !configured && !is_running {
                continue;
            }
            let rule_model = self.prefs.apps.get(id).cloned().unwrap_or_default();
            let display_name = if rule_model.name.is_empty() {
                app.name.clone()
            } else {
                rule_model.name.clone()
            };
            let mut actions = vec![Choice {
                id: String::new(),
                name: "Automatic".to_string(),
            }];
            for (action_id, action_name) in &app.actions {
                actions.push(Choice {
                    id: action_id.clone(),
                    name: action_name.clone(),
                });
            }
            let mut cols: Vec<String> = rule_model.collections.iter().cloned().collect();
            cols.sort();
            apps.push(platform::Application {
                id: id.clone(),
                name: display_name,
                icon: app.icon.clone(),
                running: is_running,
                launchable: app.can_launch,
                browser: is_browser(app),
                family: browser_family(app),
                editor: editor_scheme(app).is_some(),
                rule: Rule {
                    identity_match: rule_model.r#match,
                    quick: rule_model.quick,
                    search_only: rule_model.search_only,
                    blocked: rule_model.blocked,
                    per_collection: self.prefs.per_collection(app),
                    new_window_action: rule_model.new_window_action,
                    actions,
                    collections: cols,
                    editable: self.can_edit_app(id),
                },
            });
        }
        apps.sort_by(|a, b| model::natural_cmp(&a.name, &b.name));

        let shortcuts: Vec<Shortcut> = self
            .shortcuts
            .view_entries(&self.prefs)
            .into_iter()
            .map(|e| Shortcut {
                id: e.id,
                label: e.label,
                key: e.key,
                default: e.default_key,
                assigned: e.assigned,
                conflict: e.conflict,
            })
            .collect();

        let mut links: Vec<Link> = self
            .prefs
            .routes
            .iter()
            .map(|(id, app_id)| {
                let name = self
                    .running
                    .apps
                    .get(app_id)
                    .map(|a| a.name.clone())
                    .filter(|n| !n.is_empty())
                    .unwrap_or_else(|| app_id.clone());
                Link {
                    id: id.clone(),
                    app: app_id.clone(),
                    name,
                }
            })
            .collect();
        links.sort_by(|a, b| a.name.cmp(&b.name).then_with(|| a.id.cmp(&b.id)));

        UiPreferences {
            collections,
            desktops: self.ui_desktops(),
            outputs: self.ui_outputs(),
            apps,
            shortcuts,
            links,
            options: self.ui_options(),
            bubble_places: self.prefs.bubble_places.clone(),
            motion: self.prefs.motion.clone(),
            active: self.prefs.active.clone(),
            visible: self.visible_collection(),
            preview: self.preview(),
            switcher_size: self
                .switcher_screen(self.kwin_snapshot.active_window())
                .map_or((0.0, 0.0), |screen| {
                    (screen.geometry.width as f32, screen.geometry.height as f32)
                }),
            notice: self.message.clone(),
            ready: self.ready(),
            independent: self.work.independent_outputs,
            first_start: self.first_start,
            free_desktop: free_desktop(&self.prefs, &self.work).is_some(),
            extra_desktops: extra_desktops(&self.prefs, &self.work).len(),
            sharing_collections: sharing_collections(&self.prefs, &self.work).len(),
            is_animated: self.is_animated,
        }
    }

    fn diagnostics(&self) -> Diagnostics {
        let active_id = self
            .kwin_snapshot
            .active_window()
            .map(|w| w.id.clone())
            .unwrap_or_default();
        let mut windows: Vec<DiagnosticsWindow> = self
            .running
            .windows
            .values()
            .map(|w| {
                let mut activities: Vec<String> = w.activities.iter().cloned().collect();
                activities.sort();
                DiagnosticsWindow {
                    id: w.id.clone(),
                    app: self
                        .running
                        .app_for_window
                        .get(&w.id)
                        .cloned()
                        .unwrap_or_default(),
                    title: w.title.clone(),
                    output: w.output.clone(),
                    desktops: w.desktops.clone(),
                    activities,
                    movable: w.movable,
                    sticky: w.sticky,
                    minimized: w.minimized,
                }
            })
            .collect();
        windows.sort_by(|a, b| a.title.cmp(&b.title).then_with(|| a.id.cmp(&b.id)));

        Diagnostics {
            ready: self.kwin_snapshot.ready,
            activity: self.work.activity.clone(),
            independent: self.work.independent_outputs,
            active: active_id,
            collection: self.active_name(),
            desktops: self.ui_desktops(),
            outputs: self.ui_outputs(),
            windows,
        }
    }

    // -----------------------------------------------------------------------
    // Settings mutations & desktop management
    // -----------------------------------------------------------------------

    fn schedule_settings(&mut self) {
        if self.settings_open && self.settings_emit_deadline.is_none() {
            self.settings_emit_deadline = Some(Instant::now() + SETTINGS_EMIT_DEBOUNCE);
        }
    }

    fn schedule_prefs_save(&mut self) {
        self.prefs_save_deadline = Some(Instant::now() + PREFS_SAVE_DEBOUNCE);
    }

    fn changed_preferences(&mut self) {
        self.schedule_prefs_save();
        self.rebuild();
    }

    fn save_preferences(&mut self) {
        if self.first_start {
            return;
        }
        if self.settings_error.is_empty() {
            self.files.save(
                self.config_dir.join("settings.json"),
                preferences_json(&self.prefs),
            );
        } else {
            let err = self.settings_error.clone();
            self.report_problem(err);
        }
    }

    fn save_usage(&mut self) {
        if self.usage_error.is_empty() {
            self.files
                .save(self.state_dir.join("usage.json"), self.usage.json());
        }
    }

    fn mark_used(&mut self, operation: &Operation) {
        let app = &operation.item.app;
        let Some(place) = self.usage.place(app, &operation.collection) else {
            return;
        };
        if !self.prefs.track || self.first_start {
            return;
        }
        self.usage.record(app);
        self.usage_save_deadline = Some(Instant::now() + USAGE_SAVE_DEBOUNCE);
        // The counts and the journal only have a meaning together.
        if self.usage_error.is_empty() {
            let opened = Opened {
                hour: hour_now(),
                place,
                origin: operation.origin,
            };
            self.files.journal(move |journal| journal.append(&opened));
        }
    }

    /// Everything for the page Activity. Reading a year takes a moment, so the thread for files does it.
    fn send_past(&self) {
        let mut history = self.usage.history();
        let name = |id: &String| (self.usage.key(id), id.clone());
        let apps = self.running.apps.keys().map(name).collect();
        let collections = self.prefs.collections.iter();
        let collections = collections.map(|collection| name(&collection.id)).collect();
        let ui = self.ui_tx.clone();
        self.files.journal(move |journal| {
            let events = journal.events(hour_now());
            let result = events.map(|events| history.events = events);
            let past = Past::new(history, apps, collections);
            let _ = ui.try_send(Event::Past(Box::new(past)));
            result
        });
    }

    fn clear_past(&mut self) {
        self.usage.clear();
        self.usage_error.clear();
        self.usage_save_deadline = None;
        self.files.journal(Journal::clear);
        self.save_usage();
        self.send_past();
    }

    fn set_collection_active(&mut self, id: &str) {
        if find_collection(&self.prefs, id).is_some() && self.prefs.active != id {
            self.prefs.active = id.to_string();
            self.schedule_prefs_save();
            self.schedule_settings();
        }
    }

    fn report_problem(&mut self, problem: impl Into<String>) {
        self.set_notice(problem.into(), true);
    }

    fn say(&mut self, text: impl Into<String>) {
        self.set_notice(text.into(), false);
    }

    fn set_notice(&mut self, text: String, problem: bool) {
        if text.is_empty() && self.message.text.is_empty() {
            return;
        }
        self.message = Notice {
            number: self.message.number + 1,
            text,
            problem,
        };
        if self.visible {
            self.send_overlay(false);
        }
        if self.settings_open {
            self.emit(Event::Notice(self.message.clone()));
        }
    }

    /// Add desktops with these names and remove those with these identifiers.
    fn change_desktops(&mut self, names: Vec<String>, gone: Vec<String>, then: AfterDesktops) {
        if self.desktop_change.is_some() {
            self.report_problem("The desktops are still changing. Try again in a moment.");
            return;
        }
        let kwin = &self.kwin_snapshot;
        if !kwin.ready || kwin.locked || kwin.desktop_protocol_version < 2 {
            self.report_problem("KDE does not let the app change the desktops at the moment.");
            return;
        }
        let before: HashSet<String> = self.work.desktops.iter().map(|d| d.id.clone()).collect();
        let count = before.len();
        let added = names.len().min(MAX_DESKTOPS.saturating_sub(count));
        if added == 0 && gone.is_empty() {
            self.tell_whether_desktops_match();
            return;
        }
        for (index, name) in names.into_iter().take(added).enumerate() {
            self.kwin.create_desktop(name, (count + index) as u32);
        }
        self.desktop_change = Some(DesktopChange {
            count: count + added - gone.len(),
            added,
            before,
            then,
        });
        for id in gone {
            self.kwin.remove_desktop(id);
        }
        self.desktop_change_deadline = Some(Instant::now() + DESKTOPS_TIMEOUT);
    }

    fn continue_desktop_change(&mut self) {
        let changed = |change: &DesktopChange| {
            let desktops = &self.work.desktops;
            let is_new = |desktop: &&model::Desktop| !change.before.contains(&desktop.id);
            desktops.len() == change.count && desktops.iter().filter(is_new).count() == change.added
        };
        if self.kwin_snapshot.ready && self.desktop_change.as_ref().is_some_and(changed) {
            self.finish_desktop_change(false);
        }
    }

    fn finish_desktop_change(&mut self, timed_out: bool) {
        self.desktop_change_deadline = None;
        let Some(change) = self.desktop_change.take() else {
            return;
        };
        match &change.then {
            AfterDesktops::Keep => {}
            AfterDesktops::Give(id) => {
                let mut desktops = self.work.desktops.iter();
                let created = desktops.find(|desktop| !change.before.contains(&desktop.id));
                if let Some(index) = collection_index(&self.prefs, id)
                    && let Some(created) = created
                {
                    self.prefs.collections[index].desktop = created.id.clone();
                }
            }
            AfterDesktops::Spread => spread_collections(&mut self.prefs, &self.work),
        }
        self.schedule_prefs_save();

        if timed_out {
            self.report_problem(format!(
                "Not all desktops could be changed. KDE has {} of them now, but {} are necessary.",
                self.work.desktops.len(),
                change.count
            ));
        } else if matches!(change.then, AfterDesktops::Spread) {
            self.tell_whether_desktops_match();
        } else {
            // The page shows a new desktop or the end of one by itself.
            self.say("");
        }
        self.rebuild();
    }

    /// People can also remove desktops in the settings of KDE.
    fn follow_desktops(&mut self) {
        if self.kwin_snapshot.ready
            && self.desktop_change.is_none()
            && replace_missing_desktops(&mut self.prefs, &self.work)
        {
            self.schedule_prefs_save();
        }
    }

    fn tell_whether_desktops_match(&mut self) {
        if sharing_collections(&self.prefs, &self.work).is_empty() {
            self.say(DESKTOPS_MATCH);
        } else {
            self.report_problem(format!(
                "KDE has at most {MAX_DESKTOPS} desktops, so some collections share one."
            ));
        }
    }

    /// Make as many desktops as there are collections. The settings ask before any go.
    fn match_desktops(&mut self) {
        spread_collections(&mut self.prefs, &self.work);
        let gone = extra_desktops(&self.prefs, &self.work);
        let names = sharing_collections(&self.prefs, &self.work);
        self.changed_preferences();
        if gone.is_empty() && names.is_empty() {
            self.say(DESKTOPS_MATCH);
        } else {
            self.change_desktops(names, gone, AfterDesktops::Spread);
        }
    }

    fn rename_desktop(&mut self, id: &str, name: String) {
        let mut desktops = self.work.desktops.iter();
        if !name.is_empty() && desktops.any(|desktop| desktop.id == id && desktop.name != name) {
            dbus_service::rename_desktop(id.to_owned(), name.chars().take(100).collect());
        }
    }

    /// - `app`: its first app, which only `keeps` its other places if the user wants that.
    fn add_collection(&mut self, app: Option<String>, keeps: bool) {
        let count = self.prefs.collections.len();
        if count >= 64 {
            return;
        }
        let id = new_id();
        let name = format!("Collection {}", count + 1);
        let free = free_desktop(&self.prefs, &self.work);
        let adds_desktop = free.is_none() && self.prefs.auto_manage_desktops == Some(true);
        let shared = || {
            let shown = &self.work.legacy_desktop;
            let first = self.work.desktops.first();
            if shown.is_empty() {
                first.map(|desktop| desktop.id.clone()).unwrap_or_default()
            } else {
                shown.clone()
            }
        };
        self.prefs.collections.push(ModelCollection {
            id: id.clone(),
            name: name.clone(),
            color: self.prefs.unused_color(),
            desktop: free.unwrap_or_else(shared),
            ..ModelCollection::default()
        });
        if let Some(app) = app.filter(|app| self.can_edit_app(app)) {
            let rule = self.prefs.apps.entry(app).or_default();
            if !keeps || rule.blocked {
                rule.set_places(BTreeSet::new(), false, false);
            }
            rule.assign(&id, true);
        }
        self.changed_preferences();
        if adds_desktop {
            self.change_desktops(vec![name], Vec::new(), AfterDesktops::Give(id));
        }
    }

    fn remove_collection(&mut self, id: &str) {
        if self.prefs.collections.len() <= 1 {
            return;
        }
        let Some(idx) = collection_index(&self.prefs, id) else {
            return;
        };
        let gone = if self.prefs.auto_manage_desktops == Some(true) {
            own_desktops(&self.prefs, &self.work, id)
        } else {
            Vec::new()
        };
        self.prefs.collections.remove(idx);
        for rule in self.prefs.apps.values_mut() {
            rule.collections.remove(id);
        }
        let places = std::mem::take(&mut self.prefs.bubble_places);
        self.prefs.set_bubble_places(places);
        self.steps.clear();
        self.changed_preferences();
        if !gone.is_empty() {
            self.change_desktops(Vec::new(), gone, AfterDesktops::Keep);
        }
    }

    fn reorder_collection(&mut self, id: &str, offset: i32) {
        let Some(idx) = collection_index(&self.prefs, id) else {
            return;
        };
        let last = self.prefs.collections.len() - 1;
        let next = idx.saturating_add_signed(offset as isize).min(last);
        if next != idx {
            let item = self.prefs.collections.remove(idx);
            self.prefs.collections.insert(next, item);
            self.changed_preferences();
        }
    }

    fn edit_collection(&mut self, id: &str, field: &str, value: &str) {
        let Some(idx) = collection_index(&self.prefs, id) else {
            return;
        };
        match field {
            "name" => {
                let trimmed = value.trim();
                if trimmed.is_empty() {
                    return;
                }
                self.prefs.collections[idx].name = trimmed.chars().take(80).collect();
            }
            "desktop" => {
                if !self.work.has_desktop(value) {
                    return;
                }
                self.prefs.collections[idx].desktop = value.to_string();
            }
            "output" => {
                if !value.is_empty() && !self.work.visible_desktops.contains_key(value) {
                    return;
                }
                self.prefs.collections[idx].output = value.to_string();
            }
            "browser" => {
                if !value.is_empty()
                    && !self
                        .running
                        .apps
                        .get(value)
                        .is_some_and(|app| is_browser(app))
                {
                    return;
                }
                self.prefs.collections[idx].browser = value.to_string();
            }
            "editor" => {
                if !value.is_empty()
                    && !self
                        .running
                        .apps
                        .get(value)
                        .is_some_and(|a| editor_scheme(a).is_some())
                {
                    return;
                }
                self.prefs.collections[idx].editor = value.to_string();
            }
            _ => return,
        }
        self.changed_preferences();
    }

    fn set_output_desktop(&mut self, id: &str, output: &str, desktop: &str) {
        let Some(idx) = collection_index(&self.prefs, id) else {
            return;
        };
        if !self.work.visible_desktops.contains_key(output)
            || (!desktop.is_empty() && !self.work.has_desktop(desktop))
        {
            return;
        }
        let map = &mut self.prefs.collections[idx].desktops_by_output;
        if desktop.is_empty() {
            map.remove(output);
        } else {
            map.insert(output.to_string(), desktop.to_string());
        }
        self.changed_preferences();
    }

    fn can_edit_app(&self, id: &str) -> bool {
        self.running.apps.contains_key(id)
            && !id.is_empty()
            && id.chars().count() <= 255
            && !id.starts_with("window:")
            && (self.prefs.apps.contains_key(id) || self.prefs.apps.len() < 2048)
    }

    fn edit_app(&mut self, id: &str, field: &str, value: AppFieldValue) {
        if !self.can_edit_app(id) {
            return;
        }
        let app_info = self.running.apps.get(id).cloned();
        let mut rule = self.prefs.apps.get(id).cloned().unwrap_or_default();
        match (field, value) {
            ("name", AppFieldValue::Text(v)) => {
                rule.name = v.trim().chars().take(100).collect();
            }
            ("match", AppFieldValue::Text(v)) => {
                if !app_info.as_ref().is_some_and(|a| a.can_launch) {
                    return;
                }
                rule.r#match = v.trim().chars().take(255).collect();
            }
            ("newWindowAction", AppFieldValue::Text(v)) => {
                if !v.is_empty()
                    && !app_info
                        .as_ref()
                        .is_some_and(|a| a.actions.contains_key(&v))
                {
                    return;
                }
                rule.new_window_action = v;
            }
            ("quick", AppFieldValue::Bool(v)) => rule.set_quick(v),
            ("searchOnly", AppFieldValue::Bool(v)) => rule.set_search_only(v),
            ("blocked", AppFieldValue::Bool(v)) => rule.blocked = v,
            ("perCollection", AppFieldValue::Bool(v)) => rule.per_collection = Some(v),
            _ => return,
        }
        self.prefs.apps.insert(id.to_string(), rule);
        self.changed_preferences();
    }

    async fn forget_app(&mut self, app: &str) {
        self.prefs.forget(app);
        self.steps.clear();
        let key = self.usage.key(app);
        let (sender, forgotten) = async_channel::bounded(1);
        self.files.journal(move |journal| {
            journal.forget(key).map(|by_day| {
                let _ = sender.try_send(by_day);
            })
        });
        let by_day = forgotten.recv().await.unwrap_or_default();
        self.usage.remove(app, &by_day);
        self.save_usage();
        self.changed_preferences();
    }

    fn assign_app(&mut self, app: &str, collection: &str, assigned: bool) {
        if !self.can_edit_app(app) || find_collection(&self.prefs, collection).is_none() {
            return;
        }
        let rule = self.prefs.apps.entry(app.to_string()).or_default();
        rule.assign(collection, assigned);
        self.changed_preferences();
    }

    /// Puts an app into exactly these places.
    fn place_app(&mut self, app: &str, collections: Vec<String>, quick: bool, search_only: bool) {
        if !self.can_edit_app(app) {
            return;
        }
        let known = |id: &String| find_collection(&self.prefs, id).is_some();
        let collections = collections.into_iter().filter(known).collect();
        let rule = self.prefs.apps.entry(app.to_string()).or_default();
        rule.set_places(collections, quick, search_only);
        self.changed_preferences();
    }

    fn set_option(&mut self, key: &str, value: OptionValue) {
        const VALID_KEYS: &[&str] = &[
            "quickMode",
            "groupWindows",
            "searchAll",
            "applyWhileBrowsing",
            "reopen",
            "adaptive",
            "fit",
            "track",
            "connectDuplicates",
            "browserFamily",
            "browserFallback",
            "sanitize",
            "autoManageDesktops",
            "keepRunningInBackground",
            "usageMin",
            "usageMax",
            "fitMin",
            "fitMax",
            "appearance",
        ];
        if !VALID_KEYS.contains(&key) {
            return;
        }
        let json_val = match value {
            OptionValue::Bool(b) => Value::Bool(b),
            OptionValue::Int(n) => Value::from(n),
            OptionValue::Float(f) => Value::from(f64::from(f)),
            OptionValue::Text(s) => Value::String(s),
        };
        let mut obj: Map<String, Value> = preferences_json(&self.prefs);
        obj.insert(key.to_string(), json_val);
        self.prefs = parse_preferences(&obj);
        self.changed_preferences();
    }

    async fn reset_options(&mut self) {
        self.prefs = without_options(&self.prefs);
        self.steps.clear();
        if self.prefs.shortcuts_enabled {
            self.shortcuts.enable_async(&self.prefs, Keys::Free).await;
        }
        self.changed_preferences();
        self.say("Shortcuts and options are as they were in the beginning.");
        if self.setup.updates {
            self.run_setup(&["updates", "off"]);
        }
    }

    /// Start again like on the first day. Only what the system knows about the app stays: whether it
    /// starts at login, looks for updates and opens links.
    async fn factory_reset(&mut self) {
        self.shortcuts.disable_async().await;
        self.prefs = parse_preferences(&Map::new());
        self.steps.clear();
        self.usage.clear();
        self.settings_error.clear();
        self.usage_error.clear();
        self.usage_save_deadline = None;
        self.files.remove(self.config_dir.join("settings.json"));
        self.files.remove(self.state_dir.join("usage.json"));
        self.files.journal(Journal::clear);
        self.first_start = true;
        self.needs_first_apps = true;
        self.add_first_apps();
        self.changed_preferences();
        self.say("Everything is as it was in the beginning.");
    }

    async fn change_shortcut(&mut self, id: &str, key: &str, force: bool) {
        let result = self
            .shortcuts
            .change_async(id, key.trim(), force, &mut self.prefs)
            .await;
        if result.ok {
            self.schedule_prefs_save();
            self.say("");
            self.schedule_settings();
        }
        if self.settings_open {
            self.emit(Event::ShortcutResult(ShortcutResult {
                ok: result.ok,
                id: result.id,
                key: result.key,
                error: result.error,
                conflict_owner: result.conflict_owner,
                can_reassign: result.can_reassign,
            }));
        }
    }

    async fn enable_shortcuts(&mut self, enabled: bool) {
        if self.prefs.shortcuts_enabled && enabled && self.shortcuts.is_enabled() {
            return;
        }
        if enabled {
            // Whoever asks for this in a terminal needs no welcome.
            self.first_start = false;
        }
        self.prefs.shortcuts_enabled = enabled;
        if enabled {
            self.shortcuts.enable_async(&self.prefs, Keys::Free).await;
        } else {
            self.shortcuts.disable_async().await;
        }
        self.prefs_save_deadline = None;
        self.save_preferences();
        self.schedule_settings();
    }

    /// The user decided what the app may do. The settings can change all of it later.
    async fn finish_welcome(&mut self, choices: Welcome) {
        if !std::mem::take(&mut self.first_start) {
            return;
        }
        self.prefs.track = choices.track;
        self.prefs.shortcuts_enabled = choices.shortcuts;
        self.save_preferences();
        if choices.shortcuts {
            self.shortcuts
                .enable_async(&self.prefs, Keys::TakenFromKde)
                .await;
        }
        for step in setup_steps(choices, &self.setup) {
            self.run_setup(step);
        }
        self.changed_preferences();
    }

    fn add_link(&mut self, app: &str) {
        if self.running.apps.get(app).is_some_and(|a| a.can_launch)
            && !self.prefs.routes.values().any(|v| v == app)
            && self.prefs.routes.len() < 256
        {
            self.prefs.routes.insert(new_id(), app.to_string());
            self.changed_preferences();
            // Nobody else opens these links, so this takes nothing away.
            self.run_setup(&["links-enable", "application"]);
        }
    }

    fn remove_link(&mut self, id: &str) {
        if self.prefs.routes.remove(id).is_some() {
            self.changed_preferences();
        }
    }

    fn receive_link(&mut self, url: String, token: String, confirmed: bool) {
        if url.len() > MAX_WEB_LINK {
            self.report_link_problem("This link is too long to open.");
        } else if self.waiting_links.len() >= MAX_WAITING_LINKS {
            self.report_link_problem("Too many links are waiting. Open this one again later.");
        } else {
            let collection = self.ready().then(|| self.visible_collection());
            if collection.is_none() {
                self.link_deadline
                    .get_or_insert_with(|| Instant::now() + LINK_TIMEOUT);
            }
            self.waiting_links.push_back(WaitingLink {
                url,
                token: token.chars().take(512).collect(),
                collection,
                confirmed,
            });
            self.process_links();
        }
    }

    /// The collection on the screen with the keyboard focus.
    fn visible_collection(&self) -> String {
        let mut screen = &self.kwin_snapshot.active_screen;
        if !self.work.visible_desktops.contains_key(screen) {
            screen = &self.kwin_snapshot.primary_screen;
        }
        visible_collection(&self.prefs, &self.work, screen)
    }

    /// Links are clicked in other applications, so a notice in this one may stay unseen.
    fn report_link_problem(&mut self, problem: &str) {
        self.report_problem(problem);
        if !self.visible {
            dbus_service::send_desktop_notification(problem);
        }
    }

    /// Choose the app for a link that waits.
    fn route(&self, waiting: &WaitingLink) -> links::Link {
        let collection = waiting
            .collection
            .clone()
            .filter(|id| find_collection(&self.prefs, id).is_some())
            .unwrap_or_else(|| self.visible_collection());
        route_link(
            &waiting.url,
            &collection,
            &self.prefs,
            &self.work,
            &self.running,
            &self.previous_apps(),
        )
    }

    /// The apps that opened links before this one, by scheme.
    fn previous_apps(&self) -> HashMap<String, String> {
        let mut apps = previous_apps(&self.state_dir);
        for app in apps.values_mut() {
            if let Some(twin) = self.running.twins.get(app) {
                app.clone_from(twin);
            }
        }
        apps
    }

    /// The next link that can open and where it goes. Asks or tells the user about the others.
    fn next_link(&mut self) -> Option<(WaitingLink, links::Link)> {
        while let Some(mut waiting) = self.waiting_links.pop_front() {
            let route = self.route(&waiting);
            if !route.error.is_empty() {
                self.report_link_problem(&route.error);
            } else if route.needs_consent && !waiting.confirmed {
                dbus_service::ask_about_link(waiting.url, self.link_answers_tx.clone());
            } else {
                waiting.confirmed = true;
                waiting.collection = Some(route.collection.clone());
                return Some((waiting, route));
            }
        }
        None
    }

    fn process_links(&mut self) {
        while self.ready()
            && !self.kwin_snapshot.locked
            && !self.visible
            && self.operation.is_none()
            && let Some((waiting, route)) = self.next_link()
        {
            let app = self.running.apps.get(&route.app);
            let item = Item {
                app: route.app.clone(),
                name: self.app_name(&route.app),
                collection: route.collection.clone(),
                per_collection: app.is_some_and(|app| self.prefs.per_collection(app)),
                ..Item::default()
            };
            self.start_activation(item, Some((waiting, route)));
        }
    }

    /// Open the links that wait without a look at desktops and windows, because nobody knows them.
    fn open_links_without_kwin(&mut self) {
        while let Some((waiting, route)) = self.next_link() {
            self.operation_serial += 1;
            delivery::start(
                self.operation_serial,
                delivery::targets(&route, &self.running),
                waiting.token,
                self.catalog.clone(),
                self.launch_tx.clone(),
            );
        }
    }

    /// Open all links that this app has accepted, because nobody would do it after its end.
    fn open_last_links(&mut self, sources: &Sources) {
        // From now on, the sender of a link learns that it has to look for another app.
        sources.services.close();
        self.interrupt_operation();
        for source in [&sources.services, &sources.link_answers] {
            while let Ok(event) = source.try_recv() {
                if let ServiceEvent::RouteLink {
                    url,
                    token,
                    confirmed,
                } = event
                {
                    self.waiting_links.push_back(WaitingLink {
                        url,
                        token,
                        collection: None,
                        confirmed,
                    });
                }
            }
        }
        if !self.waiting_links.is_empty() && !self.apps_ready {
            self.catalog = Arc::new(DesktopCatalog::scan());
            self.running = inventory(
                &self.catalog.apps,
                &self.kwin_snapshot.windows,
                &self.prefs,
                &self.work,
            );
        }
        for waiting in std::mem::take(&mut self.waiting_links) {
            let route = self.route(&waiting);
            let result = if !route.error.is_empty() {
                Err(route.error)
            } else if route.needs_consent && !waiting.confirmed {
                Err("The app closed before it could ask about a link. Click it again.".to_string())
            } else {
                let targets = delivery::targets(&route, &self.running);
                delivery::start_before_exit(&targets, &waiting.token, &self.catalog)
            };
            if let Err(problem) = result {
                dbus_service::show_last_message(&problem);
            }
        }
    }

    // -----------------------------------------------------------------------
    // External desktop helpers (config folder, KCM, setup helper)
    // -----------------------------------------------------------------------

    fn open_config_dir(&mut self) {
        if self.config_dir.is_dir() {
            spawn_detached("xdg-open", &[self.config_dir.to_string_lossy().as_ref()]);
        } else {
            self.say("Local data will appear after the first settings change.");
        }
    }

    fn open_kcm(&self, panel: &str) {
        if matches!(panel, "kcm_kwin_virtualdesktops" | "kcm_keys") {
            spawn_detached("kcmshell6", &[panel]);
        }
    }

    fn handle_setup_command(&mut self, feature: &str, on: bool) {
        match feature {
            "autostart" | "updates" => self.run_setup(&[feature, if on { "on" } else { "off" }]),
            "web" | "editor" | "application" => {
                self.run_setup(&[if on { "links-enable" } else { "links-disable" }, feature]);
            }
            _ => {}
        }
    }

    fn update_app(&mut self, install: bool) {
        if self.setup_path.is_some() {
            self.say(if install {
                "Installing the new version…"
            } else {
                "Looking for a new version…"
            });
            self.run_setup(&["update", if install { "--settings" } else { "--check" }]);
        }
    }

    /// Run the setup helper. Without arguments, it reports the current state.
    fn run_setup(&mut self, arguments: &[&str]) {
        self.queue_setup(arguments.iter().map(ToString::to_string).collect());
    }

    fn queue_setup(&mut self, arguments: Vec<String>) {
        let Some(setup_path) = self.setup_path.clone() else {
            return;
        };
        if self.setup_running {
            // One after the other, because they change the same files.
            if !self.setup_queue.contains(&arguments) {
                self.setup_queue.push_back(arguments);
            }
            return;
        }
        self.setup_running = true;
        let outcomes = self.setup_tx.clone();
        thread::Builder::new()
            .name("dc-setup".to_string())
            .spawn(move || {
                let _ = outcomes.send_blocking(call_setup(&setup_path, &arguments));
            })
            .ok();
    }

    fn handle_setup_outcome(&mut self, outcome: SetupOutcome) {
        self.setup_running = false;
        match outcome {
            SetupOutcome::Status(setup) => {
                self.setup.clone_from(&setup);
                if self.settings_open {
                    self.emit(Event::Setup(setup));
                }
            }
            SetupOutcome::Error(message) => self.report_problem(message),
            SetupOutcome::Done(message) => {
                // Without anything to say, only an old problem goes.
                if !message.is_empty() || self.message.problem {
                    self.say(message);
                }
                self.run_setup(&[]);
            }
        }
        if !self.setup_running
            && let Some(next) = self.setup_queue.pop_front()
        {
            self.queue_setup(next);
        }
    }
}

/// What the setup helper has to do for these choices. After a factory reset, some parts are on.
pub(super) fn setup_steps(choices: Welcome, now: &Setup) -> Vec<&'static [&'static str]> {
    let links = [now.web, now.editor, now.application];
    let mut steps: Vec<&'static [&'static str]> = Vec::new();
    match (choices.autostart, now.autostart) {
        (true, false) => steps.push(&["autostart", "on"]),
        (false, true) => steps.push(&["autostart", "off"]),
        _ => {}
    }
    if choices.links && links.contains(&false) {
        steps.push(&["links-enable", "web", "editor", "application"]);
    } else if !choices.links && links.contains(&true) {
        steps.push(&["links-disable"]);
    }
    match (choices.updates, now.updates) {
        (true, false) => steps.push(&["updates", "on"]),
        (false, true) => steps.push(&["updates", "off"]),
        _ => {}
    }
    steps
}

/// Run the setup helper and wait for it. Without arguments, ask for the current state.
fn call_setup(program: &Path, arguments: &[String]) -> SetupOutcome {
    let mut command = Command::new(program);
    if arguments.is_empty() {
        command.arg("status");
    } else {
        command.args(arguments);
    }
    let output = match command.stdin(Stdio::null()).output() {
        Ok(output) => output,
        Err(error) => return SetupOutcome::Error(error.to_string()),
    };
    let text = |bytes: &[u8]| -> String {
        String::from_utf8_lossy(bytes)
            .trim()
            .chars()
            .take(300)
            .collect()
    };
    if !output.status.success() {
        let message = text(&output.stderr);
        SetupOutcome::Error(if message.is_empty() {
            "The setup helper failed.".to_string()
        } else {
            message
        })
    } else if arguments.is_empty() {
        match serde_json::from_slice(&output.stdout) {
            Ok(setup) => SetupOutcome::Status(setup),
            Err(error) => SetupOutcome::Error(error.to_string()),
        }
    } else {
        SetupOutcome::Done(text(&output.stdout))
    }
}

/// The letters that a key press adds to the search. Meta may still be held after Meta+Tab.
pub(super) fn typed_text<'a>(key: &'a str, mods: u8, text: &'a str) -> &'a str {
    let (ctrl, alt, meta) = (mods & 2 != 0, mods & 4 != 0, mods & 8 != 0);
    // A held modifier can take the text away from the key.
    let typed = if text.is_empty() && meta && key.chars().count() == 1 {
        key
    } else {
        text
    };
    let is_letter = |c: char| {
        c.is_alphabetic() || unicode_normalization::char::is_combining_mark(c) || c == ' '
    };
    if ctrl || alt || !typed.chars().all(is_letter) {
        return "";
    }
    typed
}

fn effective_dark(appearance: ModelAppearance, system_dark: bool) -> bool {
    match appearance {
        ModelAppearance::System => system_dark,
        ModelAppearance::Light => false,
        ModelAppearance::Dark => true,
    }
}

fn new_id() -> String {
    Uuid::new_v4().to_string()
}

fn spawn_detached(program: &str, args: &[&str]) {
    let mut cmd = Command::new(program);
    cmd.args(args)
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null());
    // SAFETY: setsid() is async-signal-safe and detaches the spawned helper.
    unsafe {
        cmd.pre_exec(|| {
            libc::setsid();
            Ok(())
        });
    }
    if let Ok(mut child) = cmd.spawn() {
        // Without this, the ended process would stay in the process list.
        thread::spawn(move || child.wait());
    }
}
