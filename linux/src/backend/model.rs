use crate::motion::Feels;
use crate::platform::{BubblePlaces, Mark, QuickMode, UNSORTED};
use std::cmp::Ordering;
use std::collections::{BTreeMap, BTreeSet, HashMap, HashSet};
use std::sync::Arc;
use unicode_normalization::UnicodeNormalization;

pub const QUICK_ROW: &str = "@quick";
/// The apps that are open but have no place. Their row is before the first collection.
pub const UNSORTED_ROW: &str = "@unsorted";
pub const DESKTOP_FILE_ID: &str = "io.github.Konermann.DesktopCollections";

#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct Rect {
    pub x: i32,
    pub y: i32,
    pub width: i32,
    pub height: i32,
}

impl Rect {
    pub fn is_empty(&self) -> bool {
        self.width <= 0 || self.height <= 0
    }

    pub fn contains_point(&self, px: i32, py: i32) -> bool {
        !self.is_empty()
            && px >= self.x
            && px < self.x.saturating_add(self.width)
            && py >= self.y
            && py < self.y.saturating_add(self.height)
    }

    pub fn center(&self) -> (i32, i32) {
        (self.x + self.width / 2, self.y + self.height / 2)
    }

    pub fn intersection_area(&self, other: &Rect) -> i64 {
        if self.is_empty() || other.is_empty() {
            return 0;
        }
        let x1 = i64::from(self.x).max(i64::from(other.x));
        let y1 = i64::from(self.y).max(i64::from(other.y));
        let x2 = (i64::from(self.x) + i64::from(self.width))
            .min(i64::from(other.x) + i64::from(other.width));
        let y2 = (i64::from(self.y) + i64::from(self.height))
            .min(i64::from(other.y) + i64::from(other.height));
        if x2 > x1 && y2 > y1 {
            (x2 - x1) * (y2 - y1)
        } else {
            0
        }
    }
}

#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct Desktop {
    pub id: String,
    pub name: String,
    pub position: i32,
}

#[derive(Clone, Debug, Default, PartialEq)]
pub struct Workspace {
    pub desktops: Vec<Desktop>,
    pub visible_desktops: HashMap<String, String>,
    pub output_scales: HashMap<String, f64>,
    pub legacy_desktop: String,
    pub activity: String,
    pub independent_outputs: bool,
}

impl Workspace {
    pub fn desktop_name(&self, id: &str) -> String {
        self.desktops
            .iter()
            .find(|desktop| desktop.id == id)
            .map(|desktop| desktop.name.clone())
            .unwrap_or_else(|| "Desktop unavailable".to_string())
    }

    pub fn has_desktop(&self, id: &str) -> bool {
        !id.is_empty() && self.desktops.iter().any(|desktop| desktop.id == id)
    }
}

#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct WindowInfo {
    pub id: String,
    pub app_id: String,
    pub resource_name: String,
    pub title: String,
    pub icon: String,
    pub output: String,
    pub geometry: Rect,
    pub desktops: Vec<String>,
    pub activities: HashSet<String>,
    pub pid: u32,
    pub focus_order: u64,
    pub active: bool,
    pub minimized: bool,
    pub sticky: bool,
    pub movable: bool,
}

impl WindowInfo {
    /// Whether one of these desktops has the window. They are given for each display.
    pub fn is_on(&self, desktops: &HashMap<String, String>) -> bool {
        self.sticky
            || desktops
                .values()
                .any(|desktop| self.desktops.contains(desktop))
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Application {
    pub id: String,
    pub name: String,
    pub icon: String,
    pub startup_class: String,
    pub schemes: Vec<String>,
    pub actions: BTreeMap<String, String>,
    pub can_launch: bool,
    pub listed: bool,
    /// Browsers and file managers open a window in each collection unless the user turns it off.
    pub per_collection: bool,
}

impl Default for Application {
    fn default() -> Self {
        Self {
            id: String::new(),
            name: String::new(),
            icon: String::new(),
            startup_class: String::new(),
            schemes: Vec::new(),
            actions: BTreeMap::new(),
            can_launch: false,
            listed: true,
            per_collection: false,
        }
    }
}

/// All known desktop entries, plus an index from window class names to entries. Building the index
/// once per scan keeps the work per window small.
#[derive(Clone, Debug, Default)]
pub struct Applications {
    pub by_id: HashMap<String, Arc<Application>>,
    by_class: HashMap<String, Vec<String>>,
}

impl Applications {
    pub fn new(apps: impl IntoIterator<Item = Arc<Application>>) -> Self {
        let mut result = Self::default();
        for app in apps {
            for class in BTreeSet::from([identity(&app.id), identity(&app.startup_class)]) {
                if !class.is_empty() {
                    result
                        .by_class
                        .entry(class)
                        .or_default()
                        .push(app.id.clone());
                }
            }
            result.by_id.insert(app.id.clone(), app);
        }
        result
    }

    /// The visible entry of the same program, if this one is hidden. Google Chrome and VS Code install
    /// both, and the name of a window can lead to the hidden one.
    fn visible_twin(&self, app: &Application) -> Option<&String> {
        if app.listed || app.startup_class.is_empty() {
            return None;
        }
        let same_class = self.by_class.get(&identity(&app.startup_class))?;
        let mut twins = same_class.iter().filter(|id| self.by_id[*id].listed);
        twins.next().filter(|_| twins.next().is_none())
    }
}

#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct Collection {
    pub id: String,
    pub name: String,
    /// Which color the settings give it. Stays the same when other collections come and go.
    pub color: usize,
    pub desktop: String,
    pub output: String,
    pub desktops_by_output: HashMap<String, String>,
    pub browser: String,
    pub editor: String,
}

#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct AppRule {
    pub collections: BTreeSet<String>,
    pub name: String,
    pub r#match: String,
    pub new_window_action: String,
    pub quick: bool,
    pub search_only: bool,
    pub blocked: bool,
    /// Nothing if the user has not decided. Then it depends on the app.
    pub per_collection: Option<bool>,
}

/// An app that is only found by searching is in no other place. Choosing a place also shows an app
/// again that was hidden.
impl AppRule {
    pub fn assign(&mut self, collection: &str, on: bool) {
        if on {
            self.collections.insert(collection.to_string());
            self.search_only = false;
            self.blocked = false;
        } else {
            self.collections.remove(collection);
        }
    }

    pub fn set_quick(&mut self, on: bool) {
        self.quick = on;
        if on {
            self.search_only = false;
            self.blocked = false;
        }
    }

    pub fn set_search_only(&mut self, on: bool) {
        self.search_only = on;
        if on {
            self.collections.clear();
            self.quick = false;
            self.blocked = false;
        }
    }

    /// Puts the app into exactly these places.
    pub fn set_places(&mut self, collections: BTreeSet<String>, quick: bool, search_only: bool) {
        self.collections = collections;
        self.quick = quick;
        self.search_only = false;
        self.blocked = false;
        if search_only {
            self.set_search_only(true);
        }
    }
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum Appearance {
    #[default]
    System,
    Light,
    Dark,
}

impl Appearance {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::System => "system",
            Self::Light => "light",
            Self::Dark => "dark",
        }
    }

    pub fn parse_str(value: &str) -> Self {
        match value {
            "light" => Self::Light,
            "dark" => Self::Dark,
            _ => Self::System,
        }
    }
}

#[derive(Clone, Debug, PartialEq)]
pub struct Preferences {
    pub collections: Vec<Collection>,
    pub apps: HashMap<String, AppRule>,
    pub shortcuts: HashMap<String, String>,
    pub routes: HashMap<String, String>,
    pub active: String,
    pub browser_family: String,
    pub quick_mode: QuickMode,
    pub appearance: Appearance,
    pub group_windows: bool,
    pub search_all: bool,
    pub apply_while_browsing: bool,
    pub reopen: bool,
    pub adaptive: bool,
    pub fit: bool,
    pub track: bool,
    pub connect_duplicates: bool,
    pub shortcuts_enabled: bool,
    pub browser_fallback: bool,
    pub sanitize: bool,
    /// Whether a new collection adds a desktop and a removed one takes its desktop along. Nothing if
    /// the user was not asked yet.
    pub auto_manage_desktops: Option<bool>,
    pub keep_running_in_background: bool,
    /// Size of rarely and often used icons compared to usual ones.
    pub usage_range: [f64; 2],
    /// How small and large icons get to fill the display.
    pub fit_range: [f64; 2],
    /// Where somebody has put the bubbles of the settings.
    pub bubble_places: BubblePlaces,
    /// How the animations of the settings differ from the standard.
    pub motion: Feels,
}

pub const USAGE_RANGE: [f64; 2] = [0.7, 1.3];
pub const FIT_RANGE: [f64; 2] = [1.0, 2.0];

impl Default for Preferences {
    fn default() -> Self {
        Self {
            collections: Vec::new(),
            apps: HashMap::new(),
            shortcuts: HashMap::new(),
            routes: HashMap::new(),
            active: String::new(),
            browser_family: "any".to_string(),
            quick_mode: QuickMode::Separate,
            appearance: Appearance::System,
            group_windows: false,
            search_all: true,
            apply_while_browsing: false,
            reopen: true,
            adaptive: true,
            fit: true,
            track: true,
            connect_duplicates: true,
            shortcuts_enabled: false,
            browser_fallback: true,
            sanitize: true,
            auto_manage_desktops: None,
            keep_running_in_background: true,
            usage_range: USAGE_RANGE,
            fit_range: FIT_RANGE,
            bubble_places: BubblePlaces::default(),
            motion: Feels::new(),
        }
    }
}

impl Preferences {
    /// Only for bubbles that there are.
    pub fn set_bubble_places(&mut self, mut chosen: BubblePlaces) {
        let is_known = |key: &String| {
            [
                BubblePlaces::QUICK,
                BubblePlaces::SEARCH,
                BubblePlaces::HIDDEN,
                BubblePlaces::UNSORTED,
            ]
            .contains(&key.as_str())
                || self.collections.iter().any(|entry| entry.id == *key)
        };
        chosen.places.retain(|key, _| is_known(key));
        if chosen.places.is_empty() {
            chosen = BubblePlaces::default();
        }
        self.bubble_places = chosen;
    }

    /// The first color that no collection has.
    pub fn unused_color(&self) -> usize {
        let used: HashSet<usize> = self.collections.iter().map(|other| other.color).collect();
        let mut colors = 0..;
        colors.find(|color| !used.contains(color)).unwrap_or(0)
    }

    /// Whether an app opens a window of its own in every collection.
    pub fn per_collection(&self, app: &Application) -> bool {
        let decision = self.apps.get(&app.id).and_then(|rule| rule.per_collection);
        decision.unwrap_or(app.per_collection)
    }

    /// Removes an app from all collections and links.
    pub fn forget(&mut self, app: &str) {
        self.apps.remove(app);
        self.routes.retain(|_, id| id != app);
        for collection in &mut self.collections {
            for choice in [&mut collection.browser, &mut collection.editor] {
                if choice == app {
                    choice.clear();
                }
            }
        }
    }
}

/// Why an app is in a row.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum Reason {
    /// It belongs to the collection.
    #[default]
    Member,
    /// It is in Quick Access.
    Quick,
    /// It only has a window here.
    Guest,
    /// It runs, but has no place.
    Unsorted,
}

#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct Item {
    pub key: String,
    pub app: String,
    pub name: String,
    pub icon: String,
    pub window: String,
    pub title: String,
    pub collection: String,
    /// Where the user can move the window, if that is not `collection`.
    pub move_collection: String,
    pub reason: Reason,
    pub running: bool,
    pub per_collection: bool,
    pub can_launch: bool,
    pub quick: bool,
}

impl Item {
    /// What somebody types first to find it, if its name starts with letters.
    pub fn letters(&self, count: usize) -> Option<String> {
        let letters = self.name.chars().take_while(|c| c.is_alphabetic());
        let letters = letters.take(count).collect::<String>().to_lowercase();
        (letters.chars().count() > 1).then_some(letters)
    }

    pub fn token(&self) -> String {
        format!("{}\x1e{}\x1e{}", self.key, self.window, self.collection)
    }
}

#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct ModelRow {
    pub id: String,
    pub name: String,
    pub items: Vec<Item>,
}

#[derive(Clone, Debug, Default)]
pub struct Inventory {
    pub apps: HashMap<String, Arc<Application>>,
    pub windows: HashMap<String, WindowInfo>,
    pub app_for_window: HashMap<String, String>,
    pub windows_for_app: HashMap<String, Vec<String>>,
    /// Hidden entries and the visible ones that stand for the same program.
    pub twins: HashMap<String, String>,
}

#[derive(Clone, Debug, Default)]
pub struct SwitcherModel {
    pub rows: Vec<ModelRow>,
    pub quick: HashMap<String, Vec<Item>>,
    pub search_only: HashMap<String, Vec<Item>>,
    /// Running apps without a place, as seen from every collection.
    pub unsorted: HashMap<String, Vec<Item>>,
    pub quick_mode: QuickMode,
    pub search_all: bool,
}

impl SwitcherModel {
    pub fn row(&self, id: &str) -> Option<&ModelRow> {
        self.rows.iter().find(|row| row.id == id)
    }

    /// The apps that belong into a row. `base` is the collection from which the user looks at them.
    pub fn own_items(&self, row_id: &str, base: &str) -> &[Item] {
        let items = match row_id {
            QUICK_ROW => self.quick.get(base),
            UNSORTED_ROW => self.unsorted.get(base),
            _ => self.row(row_id).map(|row| &row.items),
        };
        items.map_or(&[], Vec::as_slice)
    }

    /// Whether the user can select this row.
    pub fn has_row(&self, id: &str, base: &str) -> bool {
        match id {
            QUICK_ROW => {
                self.quick_mode == QuickMode::Separate && !self.own_items(id, base).is_empty()
            }
            UNSORTED_ROW => !self.own_items(id, base).is_empty(),
            _ => self.row(id).is_some(),
        }
    }

    /// All rows except for Quick Access, in their order.
    pub fn ring(&self, base: &str) -> Vec<&str> {
        let unsorted = self.has_row(UNSORTED_ROW, base).then_some(UNSORTED_ROW);
        let collections = self.rows.iter().map(|row| row.id.as_str());
        unsorted.into_iter().chain(collections).collect()
    }

    /// What the user can choose while a row is selected.
    pub fn items(&self, row_id: &str, base: &str, query: &str) -> Vec<Item> {
        self.search(row_id, base, query, self.search_all)
    }

    /// The apps of a row or, with letters, everything that they find.
    pub fn search(&self, row_id: &str, base: &str, query: &str, everywhere: bool) -> Vec<Item> {
        let own = self.own_items(row_id, base);
        if query.trim().is_empty() {
            return own.to_vec();
        }
        let others = self.rows.iter().filter(|row| everywhere && row.id != base);
        let candidates = own
            .iter()
            .chain(self.own_items(base, base))
            .chain(self.own_items(UNSORTED_ROW, base))
            .chain(self.own_items(QUICK_ROW, base))
            .chain(self.search_only.get(base).into_iter().flatten())
            .chain(others.flat_map(|row| &row.items));
        let prepared = PreparedQuery::new(query);
        let mut matches: Vec<(i32, &Item)> = Vec::new();
        let mut seen = HashSet::new();
        for item in candidates {
            if !seen.insert(&item.key) {
                continue;
            }
            let mut rank = prepared.rank(&item.name);
            if rank < 0 && !item.title.is_empty() {
                let title_rank = prepared.rank(&item.title);
                if title_rank >= 0 {
                    rank = 4 + title_rank;
                }
            }
            if rank >= 0 {
                matches.push((rank, item));
            }
        }
        matches.sort_by_key(|(rank, _)| *rank);
        matches.into_iter().map(|(_, item)| item.clone()).collect()
    }

    /// Quick Access, another row that is selected and the ones next to it.
    pub fn visible_rows(&self, row_id: &str, base: &str) -> Vec<String> {
        let mut ids = Vec::new();
        if self.has_row(QUICK_ROW, base) {
            ids.push(QUICK_ROW.to_string());
        }
        let ring = self.ring(base);
        let Some(index) = ring.iter().position(|id| *id == row_id) else {
            return ids;
        };
        let len = ring.len();
        if len > 1 {
            ids.push(ring[(index + len - 1) % len].to_string());
        }
        ids.push(row_id.to_string());
        if len > 2 {
            ids.push(ring[(index + 1) % len].to_string());
        }
        ids
    }

    /// Letters that find an app here and one in another collection. They show best what a wider search is
    /// good for. Without such apps, they only find one in another collection.
    pub fn search_example(&self, base: &str) -> Option<String> {
        let quick = self.quick.get(base).into_iter().flatten();
        let own: Vec<&Item> = self.row(base)?.items.iter().chain(quick).collect();
        let others = self.rows.iter().filter(|row| row.id != base);
        let others = others.flat_map(|row| &row.items);
        let others: Vec<&Item> = others
            .filter(|item| own.iter().all(|own| own.key != item.key))
            .collect();
        let own: HashSet<String> = own.iter().filter_map(|item| item.letters(2)).collect();
        let shared = others.iter().filter_map(|item| item.letters(2));
        shared
            .into_iter()
            .find(|letters| own.contains(letters))
            .or_else(|| others.iter().find_map(|item| item.letters(3)))
    }
}

#[derive(Clone, Debug, Default)]
pub struct Selection {
    pub row: String,
    /// The same, or the row from which the user went to Quick Access.
    pub last_row: String,
    /// The collection from which the user looks at the apps. Those without a place have none, so it is
    /// the one on the screen.
    pub base: String,
    pub query: String,
    pub items: Vec<Item>,
    pub selected: Option<Item>,
    pub remembered: HashMap<String, String>,
    pub index: i32,
}

impl Selection {
    pub fn open(&mut self, model: &SwitcherModel, collection: &str) {
        self.row = collection.to_string();
        self.last_row = collection.to_string();
        self.base = collection.to_string();
        self.query.clear();
        self.remembered.clear();
        self.restore(model);
    }

    /// Selects the app that was selected in this row before, and otherwise the first one.
    fn restore(&mut self, model: &SwitcherModel) {
        self.selected = None;
        self.refresh(model);
        let remembered = self.remembered.get(&self.row);
        let position = remembered
            .filter(|_| self.query.is_empty())
            .and_then(|key| self.items.iter().position(|item| item.key == *key));
        self.select(position.unwrap_or(0) as i32);
    }

    /// Keeps up with a changed model. If the row is gone, the collection on the screen takes its place.
    pub fn update(&mut self, model: &SwitcherModel, active: &str) {
        let has_moved = self.last_row == UNSORTED_ROW && self.base != active;
        if has_moved {
            self.base = active.to_string();
        }
        if !model.has_row(&self.last_row, &self.base) {
            self.last_row = active.to_string();
            self.base = active.to_string();
        }
        if !model.has_row(&self.row, &self.base) {
            self.row.clone_from(&self.last_row);
            self.restore(model);
            return;
        }
        self.refresh(model);
        if has_moved {
            // Seen from another collection, the same app may lead to another window.
            self.select(self.index);
        }
    }

    pub fn refresh(&mut self, model: &SwitcherModel) {
        self.items = model.items(&self.row, &self.base, &self.query);
        self.index = -1;
        if let Some(current) = self.selected.as_ref()
            && let Some(pos) = self.items.iter().position(|item| item.key == current.key)
        {
            self.index = pos as i32;
            if self.items[pos].token() == current.token() {
                self.selected = Some(self.items[pos].clone());
            }
        }
    }

    /// `active` is the collection on the screen.
    pub fn select_row(&mut self, model: &SwitcherModel, id: &str, active: &str) {
        let base = match id {
            QUICK_ROW => self.base.clone(),
            UNSORTED_ROW => active.to_string(),
            _ => id.to_string(),
        };
        if id == self.row || !model.has_row(id, &base) {
            return;
        }
        self.base = base;
        self.row = id.to_string();
        if id != QUICK_ROW {
            self.last_row.clone_from(&self.row);
        }
        self.restore(model);
    }

    /// The row before or after the selected one. Quick Access is not among them.
    pub fn next_row(&self, model: &SwitcherModel, is_before: bool) -> Option<String> {
        let ring = model.ring(&self.base);
        let index = ring.iter().position(|id| *id == self.last_row)?;
        let step = if is_before { ring.len() - 1 } else { 1 };
        Some(ring[(index + step) % ring.len()].to_string())
    }

    /// The rows on the screen.
    pub fn visible_rows(&self, model: &SwitcherModel) -> Vec<String> {
        if self.row == QUICK_ROW {
            return vec![self.row.clone(), self.last_row.clone()];
        }
        model.visible_rows(&self.row, &self.base)
    }

    pub fn search(&mut self, model: &SwitcherModel, text: &str) {
        self.query = text.to_string();
        self.restore(model);
    }

    pub fn select(&mut self, position: i32) -> bool {
        if position < 0 || (position as usize) >= self.items.len() {
            return false;
        }
        self.index = position;
        let item = self.items[position as usize].clone();
        if self.query.is_empty() {
            self.remembered.insert(self.row.clone(), item.key.clone());
        }
        self.selected = Some(item);
        true
    }

    pub fn advance(&mut self, offset: i32) -> bool {
        if self.items.is_empty() {
            return false;
        }
        let len = self.items.len() as i32;
        if self.index < 0 {
            return self.select(if offset < 0 { len - 1 } else { 0 });
        }
        self.select((self.index + offset).rem_euclid(len))
    }
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum ActivationKind {
    #[default]
    Unavailable,
    Focus,
    Launch,
    NewWindow,
}

#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct Activation {
    pub kind: ActivationKind,
    pub window: String,
    pub error: String,
}

fn take_chars(value: &str, max_chars: usize) -> String {
    value.chars().take(max_chars).collect()
}

fn identity(value: &str) -> String {
    let stripped = value.strip_suffix(".desktop").unwrap_or(value);
    let trimmed = stripped.trim().to_lowercase();
    take_chars(&trimmed, 255)
}

fn folded(text: &str) -> String {
    let mut out = String::with_capacity(text.len());
    for ch in text.nfd() {
        if unicode_normalization::char::is_combining_mark(ch) {
            continue;
        }
        if ch == 'ß' || ch == 'ẞ' {
            out.push_str("ss");
        } else {
            for lower in ch.to_lowercase() {
                out.push(lower);
            }
        }
    }
    out.trim().to_string()
}

pub fn natural_cmp(a: &str, b: &str) -> Ordering {
    let mut a_chars = a.chars().peekable();
    let mut b_chars = b.chars().peekable();
    loop {
        match (a_chars.peek().copied(), b_chars.peek().copied()) {
            (None, None) => return Ordering::Equal,
            (None, Some(_)) => return Ordering::Less,
            (Some(_), None) => return Ordering::Greater,
            (Some(ac), Some(bc)) if ac.is_ascii_digit() && bc.is_ascii_digit() => {
                let mut a_num = String::new();
                while let Some(&c) = a_chars.peek() {
                    if c.is_ascii_digit() {
                        a_num.push(c);
                        a_chars.next();
                    } else {
                        break;
                    }
                }
                let mut b_num = String::new();
                while let Some(&c) = b_chars.peek() {
                    if c.is_ascii_digit() {
                        b_num.push(c);
                        b_chars.next();
                    } else {
                        break;
                    }
                }
                let a_trimmed = a_num.trim_start_matches('0');
                let b_trimmed = b_num.trim_start_matches('0');
                let ord = a_trimmed
                    .len()
                    .cmp(&b_trimmed.len())
                    .then_with(|| a_trimmed.cmp(b_trimmed))
                    .then_with(|| a_num.len().cmp(&b_num.len()));
                if ord != Ordering::Equal {
                    return ord;
                }
            }
            (Some(ac), Some(bc)) => {
                a_chars.next();
                b_chars.next();
                let ord = ac.to_lowercase().cmp(bc.to_lowercase());
                if ord != Ordering::Equal {
                    return ord;
                }
            }
        }
    }
}

fn display_name(app: &Application, rule: &AppRule) -> String {
    if rule.name.is_empty() {
        app.name.clone()
    } else {
        rule.name.clone()
    }
}

fn on_activity(window: &WindowInfo, workspace: &Workspace) -> bool {
    workspace.activity.is_empty()
        || window.activities.is_empty()
        || window.activities.contains(&workspace.activity)
}

fn grouped_items(
    app: &Application,
    rule: &AppRule,
    collection: &Collection,
    workspace: &Workspace,
    inventory: &Inventory,
    reason: Reason,
    group_windows: bool,
) -> Vec<Item> {
    let only_local = reason == Reason::Guest;
    let per_collection = rule.per_collection.unwrap_or(app.per_collection);
    let ids = inventory
        .windows_for_app
        .get(&app.id)
        .map(Vec::as_slice)
        .unwrap_or(&[]);
    let mut local = Vec::new();
    let mut remote = Vec::new();
    for id in ids {
        if let Some(window) = inventory.windows.get(id) {
            if local_window(window, collection, workspace) {
                local.push(window);
            } else {
                remote.push(window);
            }
        }
    }

    let item = Item {
        key: app.id.clone(),
        app: app.id.clone(),
        name: display_name(app, rule),
        icon: app.icon.clone(),
        window: String::new(),
        title: String::new(),
        collection: collection.id.clone(),
        move_collection: String::new(),
        reason,
        running: !ids.is_empty(),
        per_collection,
        can_launch: app.can_launch,
        quick: rule.quick,
    };
    if only_local || per_collection {
        remote.clear();
    }
    local.extend(remote);
    if local.is_empty() {
        return if only_local { Vec::new() } else { vec![item] };
    }

    let mut items = Vec::new();
    for window in local {
        let mut result = item.clone();
        if group_windows {
            result.key.push('\x1f');
            result.key.push_str(&window.id);
        }
        result.window = window.id.clone();
        result.title = window.title.clone();
        if result.icon.is_empty() {
            result.icon = window.icon.clone();
        }
        items.push(result);
        if !group_windows {
            break;
        }
    }
    items
}

/// The window classes that the user assigned to an application by hand.
pub fn assigned_classes<'a>(
    entries: &Applications,
    rules: &'a HashMap<String, AppRule>,
) -> HashMap<String, Vec<&'a str>> {
    let mut result: HashMap<String, Vec<&str>> = HashMap::new();
    for (id, rule) in rules {
        let class = identity(&rule.r#match);
        if !class.is_empty() && entries.by_id.contains_key(id) {
            result.entry(class).or_default().push(id);
        }
    }
    result
}

/// The entry of a set that has exactly one.
fn only(ids: &BTreeSet<&str>) -> Option<String> {
    ids.first()
        .filter(|_| ids.len() == 1)
        .map(|id| (*id).to_string())
}

pub fn resolve_app(
    window: &WindowInfo,
    entries: &Applications,
    assigned: &HashMap<String, Vec<&str>>,
) -> String {
    let app = identity(&window.app_id);
    let resource = identity(&window.resource_name);
    let classes = BTreeSet::from([app.as_str(), resource.as_str()]);

    let overrides: BTreeSet<&str> = classes
        .iter()
        .filter_map(|class| assigned.get(*class))
        .flatten()
        .copied()
        .collect();
    if let Some(id) = only(&overrides) {
        return id;
    }

    let exact = if window.app_id.ends_with(".desktop") {
        window.app_id.clone()
    } else {
        format!("{}.desktop", window.app_id)
    };
    if entries.by_id.contains_key(&exact) {
        return exact;
    }

    let mut aliases: BTreeSet<&str> = classes
        .iter()
        .filter_map(|class| entries.by_class.get(*class))
        .flatten()
        .map(String::as_str)
        .collect();
    if aliases.iter().any(|id| entries.by_id[*id].listed) {
        aliases.retain(|id| entries.by_id[*id].listed);
    }
    if overrides.is_empty()
        && let Some(id) = only(&aliases)
    {
        return id;
    }
    if app.is_empty() && resource.is_empty() {
        return format!("window:{}", window.id);
    }
    format!("kwin:{}", if app.is_empty() { resource } else { app })
}

pub fn inventory(
    entries: &Applications,
    windows: &HashMap<String, WindowInfo>,
    preferences: &Preferences,
    workspace: &Workspace,
) -> Inventory {
    let mut result = Inventory {
        apps: entries.by_id.clone(),
        windows: windows.clone(),
        app_for_window: HashMap::new(),
        windows_for_app: HashMap::new(),
        twins: HashMap::new(),
    };
    for app in entries.by_id.values() {
        // Whoever has set up the hidden entry keeps it.
        if !preferences.apps.contains_key(&app.id)
            && let Some(twin) = entries.visible_twin(app)
        {
            result.twins.insert(app.id.clone(), twin.clone());
        }
    }
    let assigned = assigned_classes(entries, &preferences.apps);
    let mut ordered: Vec<&WindowInfo> = windows
        .values()
        .filter(|window| on_activity(window, workspace))
        .collect();
    ordered.sort_by(|a, b| {
        b.focus_order
            .cmp(&a.focus_order)
            .then_with(|| a.id.cmp(&b.id))
    });

    for window in ordered {
        let id = resolve_app(window, entries, &assigned);
        let id = result.twins.get(&id).cloned().unwrap_or(id);
        result.app_for_window.insert(window.id.clone(), id.clone());
        result
            .windows_for_app
            .entry(id.clone())
            .or_default()
            .push(window.id.clone());
        if !result.apps.contains_key(&id) {
            let mut name = if window.app_id.is_empty() {
                window.resource_name.clone()
            } else {
                window.app_id.clone()
            };
            if name.is_empty() {
                name = if window.title.is_empty() {
                    "Window".to_string()
                } else {
                    window.title.clone()
                };
            }
            result.apps.insert(
                id.clone(),
                Arc::new(Application {
                    id,
                    name,
                    icon: window.icon.clone(),
                    ..Application::default()
                }),
            );
        }
    }
    for key in preferences.apps.keys() {
        if !result.apps.contains_key(key) {
            result.apps.insert(
                key.clone(),
                Arc::new(Application {
                    id: key.clone(),
                    name: key.clone(),
                    ..Application::default()
                }),
            );
        }
    }
    result
}

pub fn find_collection<'a>(preferences: &'a Preferences, id: &str) -> Option<&'a Collection> {
    preferences
        .collections
        .iter()
        .find(|collection| collection.id == id)
}

pub fn collection_index(preferences: &Preferences, id: &str) -> Option<usize> {
    preferences
        .collections
        .iter()
        .position(|collection| collection.id == id)
}

pub fn target_desktop(collection: &Collection, workspace: &Workspace, output: &str) -> String {
    if workspace.independent_outputs {
        collection
            .desktops_by_output
            .get(output)
            .cloned()
            .unwrap_or_else(|| collection.desktop.clone())
    } else {
        collection.desktop.clone()
    }
}

pub fn local_window(window: &WindowInfo, collection: &Collection, workspace: &Workspace) -> bool {
    let target = target_desktop(collection, workspace, &window.output);
    window.sticky || (!target.is_empty() && window.desktops.iter().any(|id| id == &target))
}

pub fn desktop_targets(collection: &Collection, workspace: &Workspace) -> HashMap<String, String> {
    let mut targets = HashMap::new();
    for output in workspace.visible_desktops.keys() {
        targets.insert(
            output.clone(),
            target_desktop(collection, workspace, output),
        );
    }
    if targets.is_empty() && !workspace.legacy_desktop.is_empty() {
        targets.insert(String::new(), collection.desktop.clone());
    }
    targets
}

/// The collection that the user looks at on this screen. After a click in the overview, that is not the
/// one chosen last in this app.
pub fn visible_collection(
    preferences: &Preferences,
    workspace: &Workspace,
    screen: &str,
) -> String {
    let shows = |collection: &Collection, screen: &str, desktop: &str| {
        !desktop.is_empty() && target_desktop(collection, workspace, screen) == desktop
    };
    let desktop = workspace
        .visible_desktops
        .get(screen)
        .unwrap_or(&workspace.legacy_desktop);
    let active = find_collection(preferences, &preferences.active);
    if active.is_some_and(|collection| shows(collection, screen, desktop)) {
        return preferences.active.clone();
    }
    preferences
        .collections
        .iter()
        .rev()
        .filter(|collection| shows(collection, screen, desktop))
        .max_by_key(|collection| {
            workspace
                .visible_desktops
                .iter()
                .filter(|(screen, desktop)| shows(collection, screen, desktop))
                .count()
        })
        .map_or_else(|| preferences.active.clone(), |found| found.id.clone())
}

pub fn matching_collection(preferences: &Preferences, workspace: &Workspace) -> String {
    for collection in &preferences.collections {
        let targets = desktop_targets(collection, workspace);
        if (!workspace.visible_desktops.is_empty() && targets == workspace.visible_desktops)
            || (workspace.visible_desktops.is_empty()
                && collection.desktop == workspace.legacy_desktop)
        {
            return collection.id.clone();
        }
    }
    preferences
        .collections
        .first()
        .map(|collection| collection.id.clone())
        .unwrap_or_default()
}

pub fn build_model(
    preferences: &Preferences,
    workspace: &Workspace,
    inventory: &Inventory,
) -> SwitcherModel {
    build_model_with(preferences.quick_mode, preferences, workspace, inventory)
}

/// The same rows with another way to show Quick Access.
pub fn build_model_with(
    quick_mode: QuickMode,
    preferences: &Preferences,
    workspace: &Workspace,
    inventory: &Inventory,
) -> SwitcherModel {
    let mut model = SwitcherModel {
        rows: Vec::new(),
        quick: HashMap::new(),
        search_only: HashMap::new(),
        unsorted: HashMap::new(),
        quick_mode,
        search_all: preferences.search_all,
    };
    let collection_ids: BTreeSet<&str> = preferences
        .collections
        .iter()
        .map(|collection| collection.id.as_str())
        .collect();

    let sort_items = |items: &mut Vec<Item>| {
        items.sort_by(|a, b| {
            natural_cmp(&a.name, &b.name)
                .then_with(|| natural_cmp(&a.title, &b.title))
                .then_with(|| a.key.cmp(&b.key))
        });
    };

    // An application without a rule and without a window is in no row.
    let default_rule = AppRule::default();
    let relevant: BTreeSet<&String> = preferences
        .apps
        .keys()
        .chain(inventory.windows_for_app.keys())
        .collect();
    let apps: Vec<(&Application, &AppRule, bool)> = relevant
        .into_iter()
        .filter_map(|id| {
            let app = inventory.apps.get(id)?;
            let rule = preferences.apps.get(id).unwrap_or(&default_rule);
            let running = inventory.windows_for_app.contains_key(id);
            (!rule.blocked).then_some((app.as_ref(), rule, running))
        })
        .collect();

    for collection in &preferences.collections {
        let mut row = ModelRow {
            id: collection.id.clone(),
            name: collection.name.clone(),
            items: Vec::new(),
        };
        let mut quick = Vec::new();
        let mut search = Vec::new();
        let mut unsorted = Vec::new();

        for &(app, rule, running) in &apps {
            let assigned = rule.collections.contains(&collection.id);
            let mut own = rule.collections.iter();
            let has_place = rule.quick
                || rule.search_only
                || own.any(|id| collection_ids.contains(id.as_str()));
            let per_collection = rule.per_collection.unwrap_or(app.per_collection);
            let collect = |target: &Collection, reason: Reason| {
                grouped_items(
                    app,
                    rule,
                    target,
                    workspace,
                    inventory,
                    reason,
                    preferences.group_windows,
                )
            };

            // An app that belongs to no collection leads to the one with its window, first of all to this one.
            let free = |reason: Reason| {
                let all = || std::iter::once(collection).chain(&preferences.collections);
                let home = |id: &String| {
                    let window = inventory.windows.get(id)?;
                    all().find(|other| local_window(window, other, workspace))
                };
                let windows = || inventory.windows_for_app.get(&app.id).into_iter().flatten();
                let nearest =
                    all().find(|other| windows().filter_map(home).any(|home| home.id == other.id));
                let mut items = collect(nearest.unwrap_or(collection), reason);
                for item in &mut items {
                    let home = home(&item.window).unwrap_or(collection);
                    item.collection.clone_from(&home.id);
                }
                items
            };

            if !has_place {
                if running {
                    unsorted.extend(if per_collection {
                        collect(collection, Reason::Unsorted)
                    } else {
                        free(Reason::Unsorted)
                    });
                    // Its window is here. One on all desktops would bring it into every collection,
                    // although nobody has put it there.
                    let is_everywhere = |id: &String| {
                        let window = inventory.windows.get(id);
                        window.is_some_and(|window| window.sticky)
                    };
                    let mut windows = inventory.windows_for_app.get(&app.id).into_iter().flatten();
                    let mut guests = collect(collection, Reason::Guest);
                    if preferences.group_windows {
                        guests.retain(|guest| !is_everywhere(&guest.window));
                    } else if windows.any(is_everywhere) {
                        guests.clear();
                    }
                    row.items.extend(guests);
                }
                continue;
            }
            if rule.quick {
                quick.extend(collect(collection, Reason::Quick));
            }
            if rule.search_only {
                search.extend(free(Reason::Member));
            }
            if assigned {
                row.items.extend(collect(collection, Reason::Member));
            } else if rule.quick && quick_mode == QuickMode::Merged {
                row.items.extend(collect(collection, Reason::Quick));
            } else if running && (!rule.quick || per_collection || rule.search_only) {
                let mut items = collect(collection, Reason::Guest);
                for item in &mut items {
                    let Some(window) = inventory.windows.get(&item.window) else {
                        continue;
                    };
                    let home = preferences.collections.iter().find(|home| {
                        rule.collections.contains(&home.id)
                            && !local_window(window, home, workspace)
                            && workspace.has_desktop(&target_desktop(
                                home,
                                workspace,
                                &window.output,
                            ))
                    });
                    if rule.quick {
                        // Quick Access belongs to every collection.
                        item.reason = Reason::Member;
                    } else if let Some(home) = home {
                        item.move_collection = home.id.clone();
                    }
                }
                row.items.extend(items);
            }
        }
        sort_items(&mut row.items);
        sort_items(&mut quick);
        sort_items(&mut search);
        sort_items(&mut unsorted);
        model.quick.insert(collection.id.clone(), quick);
        model.search_only.insert(collection.id.clone(), search);
        model.unsorted.insert(collection.id.clone(), unsorted);
        model.rows.push(row);
    }
    model
}

/// What a tile says about its app.
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct Note {
    pub text: String,
    pub mark: Mark,
    /// The exact desktops, for the text that appears when the pointer rests on the app.
    pub detail: String,
}

/// Knows where windows are and which collection they belong to.
pub struct Places<'a> {
    pub preferences: &'a Preferences,
    pub workspace: &'a Workspace,
    pub inventory: &'a Inventory,
    /// Connector and name of every display.
    pub displays: &'a [(String, String)],
}

/// One or two names, or how many there are.
fn names(names: &[&str]) -> Option<String> {
    match names {
        [] => None,
        [name] => Some((*name).to_string()),
        [first, second] => Some(format!("{first}, {second}")),
        more => Some(format!("{} collections", more.len())),
    }
}

impl Places<'_> {
    /// The note of an app in a row. The table is in `shared/specs/switcher-and-search.md`.
    /// `searched` is the collection where the user searches, if the app was found there.
    pub fn note(&self, item: &Item, row: &str, searched: Option<&str>) -> Note {
        let note = |text: &str, mark: Mark, detail: String| Note {
            text: text.to_string(),
            mark,
            detail,
        };
        let one = [item.window.clone()];
        let ids: &[String] = if self.preferences.group_windows && !item.window.is_empty() {
            &one
        } else {
            self.inventory
                .windows_for_app
                .get(&item.app)
                .map_or(&[], Vec::as_slice)
        };
        let windows: Vec<&WindowInfo> = ids
            .iter()
            .filter_map(|id| self.inventory.windows.get(id))
            .collect();
        // Without a place, an app in its own row is seen from nowhere, so that it says where its window is.
        let is_unsorted = item.reason == Reason::Unsorted;
        let is_from_nowhere = is_unsorted && row == UNSORTED_ROW;
        let searched = searched.filter(|_| !is_from_nowhere);
        let on_screen = find_collection(self.preferences, &item.collection);
        let home = on_screen.filter(|_| !is_from_nowhere);
        if let Some(home) = home
            && searched.is_some_and(|base| base != home.id)
        {
            let mut detail = format!("In {}.", home.name);
            if !windows.is_empty() {
                detail.push_str(&format!(" On {}.", self.exact(&windows)));
            }
            return note(&format!("Switch to {}", home.name), Mark::Red, detail);
        }
        if windows.is_empty() {
            let text = match (item.can_launch, item.reason) {
                (false, _) => "Unavailable",
                (true, Reason::Quick) if row == QUICK_ROW => "Quick Access",
                (true, _) => "Not running",
            };
            return note(text, Mark::None, String::new());
        }

        let mut on = format!("On {}.", self.exact(&windows));
        let is_in = |window: &WindowInfo, collection: Option<&Collection>| {
            collection.map_or(window.sticky, |collection| self.is_in(window, collection))
        };
        let here: Vec<&WindowInfo> = windows
            .iter()
            .filter(|window| is_in(window, home))
            .copied()
            .collect();
        let opens_window =
            item.per_collection && !windows.iter().any(|window| is_in(window, on_screen));
        if opens_window {
            on.push_str(" Choosing it opens a window here.");
        }
        if item.reason == Reason::Quick {
            return note("Running", Mark::Blue, on);
        }
        if here.is_empty() {
            if opens_window {
                return note("Running", Mark::None, on);
            }
            let detail = self.with_move(on, item, home);
            // Without a place, no place is wrong.
            let mark = if is_unsorted { Mark::None } else { Mark::Red };
            return note(&self.elsewhere(&windows), mark, detail);
        }
        let at_home = |window: &&WindowInfo| {
            window.sticky || self.own(item).any(|home| self.is_in(window, home))
        };
        if item.reason == Reason::Guest && !here.iter().any(at_home) {
            let own: Vec<&str> = self.own(item).map(|home| home.name.as_str()).collect();
            let rule = self.preferences.apps.get(&item.app);
            let text = match names(&own) {
                Some(own) => format!("From {own}"),
                None if rule.is_some_and(|rule| rule.search_only) => "Only in search".to_string(),
                None => UNSORTED.to_string(),
            };
            let target = find_collection(self.preferences, &item.move_collection);
            return note(&text, Mark::Green, self.with_move(on, item, target));
        }
        note(&self.codes(&here, home), Mark::None, on)
    }

    fn is_in(&self, window: &WindowInfo, collection: &Collection) -> bool {
        local_window(window, collection, self.workspace)
    }

    /// The collections that an app belongs to.
    fn own(&self, item: &Item) -> impl Iterator<Item = &Collection> {
        let rule = self.preferences.apps.get(&item.app);
        self.preferences
            .collections
            .iter()
            .filter(move |home| rule.is_some_and(|rule| rule.collections.contains(&home.id)))
    }

    fn number(&self, desktop: &str) -> Option<usize> {
        let mut desktops = self.workspace.desktops.iter();
        Some(desktops.position(|other| other.id == desktop)? + 1)
    }

    /// The collections that have these windows, or only the desktops if no collection uses them.
    fn elsewhere(&self, windows: &[&WindowInfo]) -> String {
        let collections = self.preferences.collections.iter();
        let found: Vec<&str> = collections
            .filter(|other| windows.iter().any(|window| self.is_in(window, other)))
            .map(|other| other.name.as_str())
            .collect();
        if let Some(found) = names(&found) {
            return format!("In {found}");
        }
        let numbers: BTreeSet<usize> = windows
            .iter()
            .flat_map(|window| &window.desktops)
            .filter_map(|desktop| self.number(desktop))
            .collect();
        let list: Vec<String> = numbers.iter().map(ToString::to_string).collect();
        match list.len() {
            0 => "Desktop unknown".to_string(),
            1 => format!("On desktop {}", list[0]),
            _ => format!("On desktops {}", list.join(", ")),
        }
    }

    /// Display and desktop in short, for example "M1 D2".
    fn codes(&self, windows: &[&WindowInfo], home: Option<&Collection>) -> String {
        if windows.iter().any(|window| window.sticky) {
            return "All desktops".to_string();
        }
        let places: BTreeSet<(Option<usize>, Option<usize>)> = windows
            .iter()
            .map(|window| {
                let mut displays = self.displays.iter();
                let display = displays.position(|(name, _)| *name == window.output);
                let desktop = home
                    .map(|home| target_desktop(home, self.workspace, &window.output))
                    .and_then(|desktop| self.number(&desktop));
                (display, desktop)
            })
            .collect();
        let codes: Vec<String> = places
            .into_iter()
            .map(|(display, desktop)| {
                let display = display.map(|index| format!("M{}", index + 1));
                let desktop = desktop.map(|number| format!("D{number}"));
                let parts: Vec<String> = display.into_iter().chain(desktop).collect();
                parts.join(" ")
            })
            .collect();
        match codes.len() {
            0..=2 => codes.join(", "),
            count => format!("{} +{}", codes[..2].join(", "), count - 2),
        }
    }

    /// Desktops and displays with their names.
    fn exact(&self, windows: &[&WindowInfo]) -> String {
        let mut places: Vec<String> = Vec::new();
        for window in windows {
            let desktops = if window.sticky {
                "all desktops".to_string()
            } else {
                let desktops = window.desktops.iter();
                let names: Vec<_> = desktops
                    .map(|desktop| self.workspace.desktop_name(desktop))
                    .collect();
                names.join(", ")
            };
            let display = self
                .displays
                .iter()
                .find(|(name, _)| self.displays.len() > 1 && *name == window.output);
            let place =
                display.map_or(desktops.clone(), |(_, name)| format!("{desktops} · {name}"));
            if !places.contains(&place) {
                places.push(place);
            }
        }
        let more = places.len().saturating_sub(3);
        places.truncate(3);
        let list = places.join(", ");
        match more {
            0 => list,
            more => format!("{list} and {more} more"),
        }
    }

    /// Says that a window can move to the collection that it belongs to.
    fn with_move(&self, text: String, item: &Item, home: Option<&Collection>) -> String {
        let can_move = home.is_some_and(|home| {
            self.inventory
                .windows
                .get(&item.window)
                .is_some_and(|window| {
                    let desktop = target_desktop(home, self.workspace, &window.output);
                    window.movable && self.workspace.has_desktop(&desktop)
                })
        });
        match home {
            Some(home) if can_move => format!("{text} Ctrl+M moves it to {}.", home.name),
            _ => text,
        }
    }
}

struct PreparedQuery {
    folded: String,
    chars: Vec<char>,
    ascii: bool,
}

impl PreparedQuery {
    fn new(query: &str) -> Self {
        let folded = if query.is_ascii() {
            query.trim().to_ascii_lowercase()
        } else {
            folded(query)
        };
        let ascii = folded.is_ascii();
        let chars = if ascii {
            Vec::new()
        } else {
            folded.chars().collect()
        };
        Self {
            folded,
            chars,
            ascii,
        }
    }

    fn rank(&self, text: &str) -> i32 {
        if self.folded.is_empty() {
            return 0;
        }
        if self.ascii && text.is_ascii() {
            return ascii_search_rank(text.trim().as_bytes(), self.folded.as_bytes());
        }
        let name = folded(text);
        if name.starts_with(&self.folded) {
            return 0;
        }
        for word in name.split(|c: char| !c.is_alphanumeric()) {
            if !word.is_empty() && word.starts_with(&self.folded) {
                return 1;
            }
        }
        if name.contains(&self.folded) {
            return 2;
        }
        let term_chars: Vec<char>;
        let needle = if self.chars.is_empty() {
            term_chars = self.folded.chars().collect();
            &term_chars
        } else {
            &self.chars
        };
        let mut i = 0;
        for ch in name.chars() {
            if ch == needle[i] {
                i += 1;
                if i == needle.len() {
                    return 3;
                }
            }
        }
        -1
    }
}

fn ascii_search_rank(name: &[u8], query: &[u8]) -> i32 {
    if query.is_empty() {
        return 0;
    }
    if name.len() < query.len() {
        return -1;
    }
    // Rank 0: prefix
    if name[..query.len()]
        .iter()
        .zip(query)
        .all(|(&a, &b)| a.to_ascii_lowercase() == b)
    {
        return 0;
    }
    // Rank 1: word-boundary prefix & Rank 2: substring in one zero-allocation pass
    let mut found_substring = false;
    let first = query[0];
    let limit = name.len() - query.len();
    for pos in 0..=limit {
        if name[pos].to_ascii_lowercase() == first
            && name[pos + 1..pos + query.len()]
                .iter()
                .zip(&query[1..])
                .all(|(&a, &b)| a.to_ascii_lowercase() == b)
        {
            if (pos == 0 || !name[pos - 1].is_ascii_alphanumeric())
                && name[pos].is_ascii_alphanumeric()
            {
                return 1;
            }
            found_substring = true;
        }
    }
    if found_substring {
        return 2;
    }
    // Rank 3: ordered subsequence
    let mut qi = 0;
    for &b in name {
        if b.to_ascii_lowercase() == query[qi] {
            qi += 1;
            if qi == query.len() {
                return 3;
            }
        }
    }
    -1
}

#[cfg(test)]
pub fn search_rank(text: &str, query: &str) -> i32 {
    PreparedQuery::new(query).rank(text)
}

pub fn resolve_activation(
    item: &Item,
    preferences: &Preferences,
    workspace: &Workspace,
    inventory: &Inventory,
    allow_blocked: bool,
) -> Activation {
    if !allow_blocked && preferences.apps.get(&item.app).is_some_and(|r| r.blocked) {
        return Activation {
            error: "This application is hidden.".to_string(),
            ..Activation::default()
        };
    }
    if !item.window.is_empty() {
        if inventory
            .app_for_window
            .get(&item.window)
            .map(String::as_str)
            != Some(item.app.as_str())
        {
            return Activation {
                error: "That window is no longer available. Choose another item.".to_string(),
                ..Activation::default()
            };
        }
        return Activation {
            kind: ActivationKind::Focus,
            window: item.window.clone(),
            error: String::new(),
        };
    }
    let Some(collection) = find_collection(preferences, &item.collection) else {
        return Activation {
            error: "That collection is no longer available.".to_string(),
            ..Activation::default()
        };
    };
    let windows = inventory
        .windows_for_app
        .get(&item.app)
        .map(Vec::as_slice)
        .unwrap_or(&[]);
    for id in windows {
        if let Some(window) = inventory.windows.get(id)
            && local_window(window, collection, workspace)
        {
            return Activation {
                kind: ActivationKind::Focus,
                window: id.clone(),
                error: String::new(),
            };
        }
    }
    if !windows.is_empty() && !item.per_collection {
        return Activation {
            kind: ActivationKind::Focus,
            window: windows[0].clone(),
            error: String::new(),
        };
    }
    if !inventory
        .apps
        .get(&item.app)
        .is_some_and(|app| app.can_launch)
    {
        return Activation {
            error: "This application has no launchable desktop entry.".to_string(),
            ..Activation::default()
        };
    }
    Activation {
        kind: if item.per_collection && !windows.is_empty() {
            ActivationKind::NewWindow
        } else {
            ActivationKind::Launch
        },
        window: String::new(),
        error: String::new(),
    }
}

/// KWin has at most this many desktops.
pub const MAX_DESKTOPS: usize = 20;

/// The desktops that a collection uses.
fn used_desktops(collection: &Collection) -> impl Iterator<Item = &String> {
    std::iter::once(&collection.desktop)
        .chain(collection.desktops_by_output.values())
        .filter(|desktop| !desktop.is_empty())
}

/// The first desktop that no collection uses.
pub fn free_desktop(preferences: &Preferences, workspace: &Workspace) -> Option<String> {
    let collections = preferences.collections.iter();
    let used: HashSet<&String> = collections.flat_map(used_desktops).collect();
    let mut desktops = workspace.desktops.iter();
    let free = desktops.find(|desktop| !used.contains(&desktop.id))?;
    Some(free.id.clone())
}

/// The desktops that go together with a collection. Another collection keeps the ones that it uses,
/// and one desktop always stays.
pub fn own_desktops(
    preferences: &Preferences,
    workspace: &Workspace,
    collection: &str,
) -> Vec<String> {
    let (own, others): (Vec<_>, Vec<_>) = preferences
        .collections
        .iter()
        .partition(|other| other.id == collection);
    let others: HashSet<&String> = others.into_iter().flat_map(used_desktops).collect();
    let own: HashSet<&String> = own
        .into_iter()
        .flat_map(used_desktops)
        .filter(|desktop| !others.contains(desktop))
        .collect();
    let desktops = workspace.desktops.iter();
    let own: Vec<String> = desktops
        .map(|desktop| &desktop.id)
        .filter(|id| own.contains(id))
        .cloned()
        .collect();
    let most = workspace.desktops.len().saturating_sub(1);
    own.into_iter().take(most).collect()
}

/// The desktops that go so that there are as many as collections, always from the end. First come those
/// that no collection uses. If all displays switch together, the choices for single displays count for
/// nothing, so their desktops can go too.
pub fn extra_desktops(preferences: &Preferences, workspace: &Workspace) -> Vec<String> {
    let wanted = preferences.collections.len().clamp(1, MAX_DESKTOPS);
    let extra = workspace.desktops.len().saturating_sub(wanted);
    let mut kept: Vec<&String> = Vec::new();
    let collections = &preferences.collections;
    let main = collections.iter().map(|collection| &collection.desktop);
    let others = collections.iter().flat_map(used_desktops);
    let all = workspace.desktops.iter().map(|desktop| &desktop.id);
    for desktop in main.chain(others).chain(all) {
        if workspace.has_desktop(desktop) && !kept.contains(&desktop) {
            kept.push(desktop);
        }
    }
    let used: HashSet<&String> = if workspace.independent_outputs {
        collections.iter().flat_map(used_desktops).collect()
    } else {
        HashSet::new()
    };
    let gone = kept.into_iter().rev().take(extra);
    let gone: HashSet<&String> = gone.filter(|desktop| !used.contains(desktop)).collect();
    let desktops = workspace.desktops.iter().map(|desktop| &desktop.id);
    desktops.filter(|id| gone.contains(id)).cloned().collect()
}

/// Give every collection a desktop of its own, as far as there are enough. Collections keep what they
/// have.
pub fn spread_collections(preferences: &mut Preferences, workspace: &Workspace) {
    let mut taken: HashSet<String> = HashSet::new();
    for index in 0..preferences.collections.len() {
        let desktop = preferences.collections[index].desktop.clone();
        if workspace.has_desktop(&desktop) && taken.insert(desktop) {
            continue;
        }
        let later: HashSet<&String> = preferences.collections[index + 1..]
            .iter()
            .map(|collection| &collection.desktop)
            .collect();
        let free = workspace
            .desktops
            .iter()
            .map(|desktop| &desktop.id)
            .find(|id| !taken.contains(*id) && !later.contains(id));
        if let Some(free) = free.cloned() {
            taken.insert(free.clone());
            preferences.collections[index].desktop = free;
        }
    }
}

/// The names of the collections without a desktop of their own.
pub fn sharing_collections(preferences: &Preferences, workspace: &Workspace) -> Vec<String> {
    let mut taken: HashSet<&str> = HashSet::new();
    let mut sharing = Vec::new();
    for collection in &preferences.collections {
        if !workspace.has_desktop(&collection.desktop) || !taken.insert(&collection.desktop) {
            sharing.push(collection.name.clone());
        }
    }
    sharing
}

/// Gives another desktop to the collections that lost theirs, for example because somebody removed it in
/// the settings of KDE. Returns whether there were any.
pub fn replace_missing_desktops(preferences: &mut Preferences, workspace: &Workspace) -> bool {
    let count = workspace.desktops.len();
    if count == 0 {
        return false;
    }
    let mut changed = false;
    for index in 0..preferences.collections.len() {
        let collection = &mut preferences.collections[index];
        let chosen = &mut collection.desktops_by_output;
        let before = chosen.len();
        chosen.retain(|_, desktop| workspace.has_desktop(desktop));
        changed |= chosen.len() != before;
        if !workspace.has_desktop(&collection.desktop) {
            let shared = || workspace.desktops[index % count].id.clone();
            let next = free_desktop(preferences, workspace).unwrap_or_else(shared);
            preferences.collections[index].desktop = next;
            changed = true;
        }
    }
    changed
}
