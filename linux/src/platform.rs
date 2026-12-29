//! Typed in-process CLI arguments, UI commands, and controller events.
use crate::activity::Past;
use crate::motion::Feels;
use serde::Deserialize;
use std::collections::BTreeMap;
use std::ffi::OsStr;
use std::io;
use std::path::PathBuf;
use std::process::{Command, Stdio};

pub const APP_ID: &str = "io.github.Konermann.DesktopCollections";

#[derive(Clone, Debug)]
pub struct Arguments {
    /// This executable. An update may replace the file while the app runs, and then the system no
    /// longer knows the path.
    program: PathBuf,
    pub setup: Option<PathBuf>,
    pub explicit_setup: bool,
    pub daemon: bool,
    pub settings: bool,
    pub switcher: bool,
    pub quit: bool,
    pub enable_shortcuts: bool,
    pub disable_shortcuts: bool,
    pub route: Option<String>,
    pub metrics: bool,
}

/// KDE hands over files as paths and everything else as addresses.
pub fn link_address(link: &OsStr) -> String {
    url::Url::from_file_path(link)
        .map_or_else(|()| link.to_string_lossy().into_owned(), String::from)
}

impl Arguments {
    pub fn parse() -> Result<Self, String> {
        let program = std::env::current_exe().map_err(|error| error.to_string())?;
        let default_setup = program.with_file_name("desktop-collections-setup");
        let mut setup = default_setup.is_file().then_some(default_setup);
        let mut explicit_setup = false;
        let mut daemon = false;
        let mut settings_flag = false;
        let mut switcher = false;
        let mut quit = false;
        let mut enable_shortcuts = false;
        let mut disable_shortcuts = false;
        let mut route = None;
        let mut metrics = false;

        let mut args = std::env::args_os().skip(1);
        while let Some(arg) = args.next() {
            match arg.to_str().unwrap_or_default() {
                "--setup" | "--setup-program" => {
                    setup = Some(args.next().ok_or("Missing --setup path")?.into());
                    explicit_setup = true;
                }
                "--route" => {
                    route = Some(link_address(&args.next().ok_or("Missing --route URL")?));
                }
                "-d" | "--daemon" => daemon = true,
                "--settings" => settings_flag = true,
                "--switcher" => switcher = true,
                "--quit" => quit = true,
                "--enable-shortcuts" => enable_shortcuts = true,
                "--disable-shortcuts" => disable_shortcuts = true,
                "--metrics" => metrics = true,
                _ => return Err(format!("Unknown option {}", arg.display())),
            }
        }

        let settings = settings_flag
            || !(daemon
                || switcher
                || route.is_some()
                || enable_shortcuts
                || disable_shortcuts
                || quit);

        let setup = setup
            .map(|path| path.canonicalize())
            .transpose()
            .map_err(|e| format!("Invalid --setup path: {e}"))?;

        Ok(Self {
            program,
            setup,
            explicit_setup,
            daemon,
            settings,
            switcher,
            quit,
            enable_shortcuts,
            disable_shortcuts,
            route,
            metrics,
        })
    }

    pub fn standalone_disable_shortcuts(&self) -> bool {
        self.disable_shortcuts
            && !self.settings
            && !self.switcher
            && self.route.is_none()
            && !self.daemon
            && !self.quit
    }

    pub fn relaunch(&self) -> io::Result<()> {
        let mut command = Command::new(&self.program);
        command.arg("--settings");
        if self.explicit_setup
            && let Some(setup) = &self.setup
        {
            command.arg("--setup").arg(setup);
        }
        if self.metrics {
            command.arg("--metrics");
        }
        command
            .env_remove("XDG_ACTIVATION_TOKEN")
            .stdin(Stdio::null())
            .spawn()?;
        Ok(())
    }
}

#[derive(Clone, Debug)]
pub enum OptionValue {
    Bool(bool),
    Int(i32),
    Float(f32),
    Text(String),
}

#[derive(Clone, Debug)]
pub enum AppFieldValue {
    Bool(bool),
    Text(String),
}

#[derive(Clone, Debug)]
pub enum UiCommand {
    Focus {
        session: i64,
        active: bool,
    },
    Closed {
        session: i64,
    },
    Key {
        session: i64,
        key: String,
        mods: u8,
        text: Option<String>,
        received: i64,
        inhibited: bool,
    },
    Modifiers {
        session: i64,
        mods: u8,
    },
    Wheel {
        session: i64,
        delta: i32,
    },
    Cancel {
        session: i64,
    },
    Pick {
        session: i64,
        row: String,
        token: String,
        activate: bool,
    },
    ChooseRow {
        session: i64,
        row: String,
    },
    /// Show the apps without a place in the settings.
    SortApps {
        session: i64,
    },
    ActivationToken {
        serial: u64,
        token: Option<String>,
    },

    SettingsReady {
        request: i64,
    },
    SettingsClosed {
        request: i64,
    },
    Quit,

    CollectionAdd {
        /// Its first app.
        app: Option<String>,
        /// Whether this app also stays where it was.
        keeps: bool,
    },
    CollectionRemove {
        id: String,
    },
    CollectionReorder {
        id: String,
        offset: i32,
    },
    CollectionEdit {
        id: String,
        field: String,
        value: String,
    },
    CollectionOutput {
        id: String,
        output: String,
        desktop: String,
    },
    CollectionApply {
        id: String,
    },
    /// Make as many desktops as there are collections.
    CollectionEqualize,
    /// KDE keeps the names of the desktops.
    RenameDesktop {
        id: String,
        name: String,
    },

    RefreshApps,
    AppEdit {
        id: String,
        field: String,
        value: AppFieldValue,
    },
    AppAssign {
        app: String,
        collection: String,
        on: bool,
    },
    /// Put an app into exactly these places. This also shows a hidden app again.
    AppPlaces {
        app: String,
        collections: Vec<String>,
        quick: bool,
        search_only: bool,
    },

    SetOption {
        key: String,
        value: OptionValue,
    },
    ResetOptions,
    /// Keep the bubbles of the settings where they are. Without any places, the app arranges them.
    ArrangeBubbles(BubblePlaces),
    /// How the settings move from now on, as far as it differs from the standard.
    TuneMotion(Feels),
    /// Take back the last change of an app or of the bubbles, or do it again.
    Undo {
        again: bool,
    },
    ChangeShortcut {
        id: String,
        key: String,
        force: bool,
    },
    EnableShortcuts {
        on: bool,
    },
    /// Forget which apps were opened.
    ClearPast,
    /// Remove everything that is saved about an app.
    ForgetApp {
        app: String,
    },
    RequestPast,
    AddLink {
        app: String,
    },
    RemoveLink {
        id: String,
    },
    RequestDiagnostics,
    OpenConfig,
    OpenKcm {
        panel: String,
    },
    Setup {
        feature: String,
        on: bool,
    },
    Update {
        install: bool,
    },
    /// The end of the welcome window. Until then, the app changes nothing.
    FinishWelcome(Welcome),
    /// Forget everything and start with the welcome window again.
    FactoryReset,
}

impl UiCommand {
    /// Whether it only changes what Ctrl+Z can bring back.
    pub fn can_be_undone(&self) -> bool {
        matches!(
            self,
            Self::AppEdit { .. }
                | Self::AppAssign { .. }
                | Self::AppPlaces { .. }
                | Self::ArrangeBubbles(_)
                | Self::CollectionAdd { .. }
        )
    }
}

/// What the app may do, chosen on the first start.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Welcome {
    pub shortcuts: bool,
    pub autostart: bool,
    pub links: bool,
    pub track: bool,
    pub updates: bool,
}

impl Default for Welcome {
    fn default() -> Self {
        Self {
            shortcuts: true,
            autostart: true,
            links: true,
            track: true,
            updates: false,
        }
    }
}

#[derive(Clone)]
pub struct Connection(async_channel::Sender<UiCommand>);

impl Connection {
    pub fn new(sender: async_channel::Sender<UiCommand>) -> Self {
        Self(sender)
    }

    pub fn close(&self) {
        self.0.close();
    }

    pub fn send(&self, command: UiCommand) {
        let _ = self.0.try_send(command);
    }
}

pub enum Event {
    Hello {
        theme: String,
        dark: bool,
        setup: bool,
        first_start: bool,
    },
    Warmup {
        icons: Vec<String>,
        width: f32,
        height: f32,
        scale: f32,
    },
    Overlay(Box<OverlayUpdate>),
    /// KWin gave the keyboard to a window, but the switcher stays open.
    TakeKeyboard {
        session: i64,
    },
    RequestActivationToken {
        serial: u64,
        app_id: Option<String>,
    },
    OpenSettings {
        request: i64,
        toggle: bool,
        token: Option<String>,
        /// Whether the user wants to sort the apps without a place.
        sorts: bool,
        /// Width and height of all displays.
        displays: Vec<[u32; 2]>,
    },
    Appearance {
        dark: bool,
        theme: String,
    },
    Settings(Box<Preferences>),
    Diagnostics(Diagnostics),
    /// Everything for the page Activity.
    Past(Box<Past>),
    Setup(Setup),
    Notice(Notice),
    ShortcutResult(ShortcutResult),
}

/// The last thing that happened.
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct Notice {
    /// Every message has another number.
    pub number: u64,
    pub text: String,
    pub problem: bool,
}

#[derive(Default, PartialEq)]
pub struct OverlayUpdate {
    pub session: i64,
    pub visible: bool,
    pub screen: String,
    pub width: f32,
    pub height: f32,
    pub selected_row: String,
    pub selected_index: i32,
    pub query: String,
    pub notice: String,
    pub highlight_at: i64,
    pub rows: Option<Vec<Row>>,
    pub options: Option<Options>,
}

/// The name of the apps that are open but have no place, in the switcher and in the settings.
pub const UNSORTED: &str = "Not sorted yet";

/// What a row of the switcher stands for.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum RowKind {
    #[default]
    Collection,
    Quick,
    /// The apps that are open but have no place, before the first collection.
    Unsorted,
}

#[derive(Clone, Default, PartialEq)]
pub struct Row {
    pub id: String,
    pub kind: RowKind,
    pub label: String,
    /// The place among the collections, starting with 1.
    pub number: usize,
    /// The desktops of the collection, for example "Desktops 1 and 4".
    pub desktops: String,
    pub items: Vec<Tile>,
}

/// The color of a tile. `shared/specs/switcher-and-search.md` explains them.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum Mark {
    #[default]
    None,
    /// The app belongs here, but its window is in another collection.
    Red,
    /// The window is here, but the app belongs to another collection.
    Green,
    /// An app of Quick Access with an open window.
    Blue,
}

#[derive(Clone, Default, PartialEq)]
pub struct Tile {
    pub token: String,
    pub app: String,
    pub name: String,
    /// The title of the window that opens.
    pub title: String,
    pub icon: String,
    /// The text below the name.
    pub note: String,
    pub mark: Mark,
    /// Where exactly the windows are. Appears when the pointer rests on the tile.
    pub detail: String,
    pub running: bool,
    pub quick: bool,
    /// The app opens a window of its own in every collection.
    pub per_collection: bool,
    /// How often the user opened the app.
    pub uses: u32,
}

#[derive(Clone, Default, PartialEq)]
pub struct Options {
    pub appearance: Appearance,
    pub fit: bool,
    pub adaptive: bool,
    /// Size of rarely and often used icons compared to usual ones.
    pub usage_range: [f32; 2],
    /// How small and large icons get to fill the display.
    pub fit_range: [f32; 2],
    pub track: bool,
    pub group_windows: bool,
    pub search_all: bool,
    pub apply_while_browsing: bool,
    pub reopen: bool,
    pub connect_duplicates: bool,
    pub quick_mode: QuickMode,
    pub shortcuts_enabled: bool,
    pub browser_family: String,
    pub browser_fallback: bool,
    pub sanitize: bool,
    /// Nothing before the user has decided.
    pub auto_manage_desktops: Option<bool>,
    pub keep_running_in_background: bool,
}

#[derive(Clone, Copy, Default, PartialEq, Eq)]
pub enum Appearance {
    #[default]
    System,
    Light,
    Dark,
}

/// How somebody has arranged the bubbles in the settings. It looks the same in windows of other sizes.
#[derive(Clone, Debug, Default, PartialEq)]
pub struct BubblePlaces {
    /// The middle of each bubble, as parts of the area from its upper left corner. By collection, and by
    /// the names below.
    pub places: BTreeMap<String, [f64; 2]>,
    /// How large an app is with the space around it, compared with the side of a square that is as large
    /// as the area.
    pub app_size: f64,
}

impl BubblePlaces {
    pub const QUICK: &str = "quickAccess";
    pub const SEARCH: &str = "searchOnly";
    pub const HIDDEN: &str = "hidden";
    pub const UNSORTED: &str = "unsorted";
}

/// How the switcher shows Quick Access.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum QuickMode {
    /// Only a search finds its apps.
    Hidden,
    /// They are part of every collection.
    Merged,
    /// They have a row of their own.
    #[default]
    Separate,
}

impl QuickMode {
    /// The name in the settings file.
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Hidden => "hidden",
            Self::Merged => "merged",
            Self::Separate => "separate",
        }
    }

    pub fn parse_str(value: &str) -> Self {
        match value {
            "hidden" => Self::Hidden,
            "merged" => Self::Merged,
            _ => Self::Separate,
        }
    }
}

#[derive(Clone, Default)]
pub struct Preferences {
    pub collections: Vec<Collection>,
    pub desktops: Vec<Choice>,
    pub outputs: Vec<Output>,
    pub apps: Vec<Application>,
    pub shortcuts: Vec<Shortcut>,
    pub links: Vec<Link>,
    pub options: Options,
    pub bubble_places: BubblePlaces,
    /// How the animations of the settings differ from the standard.
    pub motion: Feels,
    pub active: String,
    /// The collection that is on the screen, even if the user got there without this app.
    pub visible: String,
    /// What the switcher would show now, and the size of the display that it would open on.
    pub preview: Preview,
    pub switcher_size: (f32, f32),
    pub notice: Notice,
    pub ready: bool,
    pub independent: bool,
    /// The user has not decided yet what the app may do.
    pub first_start: bool,
    /// Whether a new collection finds a desktop that no other one uses.
    pub free_desktop: bool,
    /// How many desktops go if there are only as many as collections.
    pub extra_desktops: usize,
    /// How many collections have no desktop of their own.
    pub sharing_collections: usize,
    /// Whether KDE shows animations.
    pub is_animated: bool,
}

/// Enough to draw the switcher for every collection, with each option and with a search.
#[derive(Clone, Default, PartialEq)]
pub struct Preview {
    /// In the order of the collections.
    pub collections: Vec<CollectionPreview>,
    /// The rows that the switcher shows while the apps without a place are selected.
    pub around_unsorted: Vec<String>,
}

#[derive(Clone, Default, PartialEq)]
pub struct CollectionPreview {
    /// Its row without and with the apps of Quick Access.
    pub plain: Row,
    pub merged: Row,
    /// The rows of Quick Access and of the apps without a place while this collection is on the screen.
    pub quick: Row,
    pub unsorted: Row,
    /// The rows that the switcher shows below Quick Access while this one is selected.
    pub around: Vec<String>,
    /// The same letters in all collections and only in this one.
    pub everywhere: Search,
    pub here: Search,
    /// A search for an app that is only found this way, and one for an app of Quick Access.
    pub search_only: Search,
    pub quick_access: Search,
}

/// The first letters of an app and everything that they find. No letters if there is no such app.
#[derive(Clone, Default, PartialEq)]
pub struct Search {
    pub query: String,
    pub found: Vec<Tile>,
}

#[derive(Clone, Default)]
pub struct Choice {
    pub id: String,
    pub name: String,
}

#[derive(Clone, Default)]
pub struct Collection {
    pub id: String,
    pub name: String,
    /// Which color the settings give it.
    pub color: usize,
    pub desktop: String,
    pub output: String,
    pub assignments: BTreeMap<String, String>,
    pub browser: String,
    pub editor: String,
    /// The names of the apps that open links without a choice, if there is one for all links.
    pub automatic_browser: String,
    pub automatic_editor: String,
    /// How many desktops would go together with it.
    pub own_desktops: usize,
}

#[derive(Clone, Default)]
pub struct Output {
    /// The name of the connector, for example DP-1.
    pub id: String,
    /// What people call it: the model, or that it is built in.
    pub name: String,
    pub desktop: String,
    pub scale: f32,
    pub x: i32,
    pub y: i32,
    pub width: u32,
    pub height: u32,
    pub primary: bool,
    pub built_in: bool,
}

#[derive(Clone, Default)]
pub struct Application {
    pub id: String,
    pub name: String,
    pub icon: String,
    pub running: bool,
    pub launchable: bool,
    pub browser: bool,
    /// The kind of browser, for example "firefox".
    pub family: &'static str,
    pub editor: bool,
    pub rule: Rule,
}

#[derive(Clone, Default)]
pub struct Rule {
    pub identity_match: String,
    pub quick: bool,
    pub search_only: bool,
    pub blocked: bool,
    pub per_collection: bool,
    pub new_window_action: String,
    pub actions: Vec<Choice>,
    pub collections: Vec<String>,
    pub editable: bool,
}

#[derive(Clone, Default)]
pub struct Shortcut {
    pub id: String,
    pub label: String,
    pub key: String,
    pub default: String,
    pub assigned: bool,
    pub conflict: String,
}

#[derive(Clone, Default)]
pub struct ShortcutResult {
    pub ok: bool,
    pub id: String,
    pub key: String,
    pub error: String,
    pub conflict_owner: String,
    pub can_reassign: bool,
}

#[derive(Clone, Default)]
pub struct Link {
    pub id: String,
    pub app: String,
    pub name: String,
}

#[derive(Clone, Default)]
pub struct Diagnostics {
    pub ready: bool,
    pub activity: String,
    pub independent: bool,
    pub active: String,
    pub collection: String,
    pub desktops: Vec<Choice>,
    pub outputs: Vec<Output>,
    pub windows: Vec<DiagnosticsWindow>,
}

#[derive(Clone, Default)]
pub struct DiagnosticsWindow {
    pub id: String,
    pub app: String,
    pub title: String,
    pub output: String,
    pub desktops: Vec<String>,
    pub activities: Vec<String>,
    pub movable: bool,
    pub sticky: bool,
    pub minimized: bool,
}

#[derive(Clone, Default, Deserialize)]
#[serde(default)]
pub struct Setup {
    pub installed: bool,
    pub autostart: bool,
    /// Whether the system looks for a new version every day.
    pub updates: bool,
    /// The new version that the last look found.
    pub available: String,
    pub web: bool,
    pub editor: bool,
    pub application: bool,
    pub browser: String,
    pub editor_handler: String,
}

pub fn monotonic_micros() -> i64 {
    let mut time = libc::timespec {
        tv_sec: 0,
        tv_nsec: 0,
    };
    if unsafe { libc::clock_gettime(libc::CLOCK_MONOTONIC, &mut time) } == 0 {
        time.tv_sec * 1_000_000 + time.tv_nsec / 1_000
    } else {
        0
    }
}
