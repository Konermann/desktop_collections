use std::cmp::Ordering;
use std::collections::{BTreeMap, BTreeSet, HashMap, HashSet};
use std::sync::Arc;
use unicode_normalization::UnicodeNormalization;

pub const QUICK_ROW: &str = "@quick";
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
}

#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct Collection {
    pub id: String,
    pub name: String,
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
    pub per_collection: bool,
    pub all_desktops: bool,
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
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum QuickMode {
    Hidden,
    Merged,
    #[default]
    Separate,
}

impl QuickMode {
    pub fn as_i32(self) -> i32 {
        match self {
            Self::Hidden => 0,
            Self::Merged => 1,
            Self::Separate => 2,
        }
    }

    pub fn from_i32(value: i32) -> Self {
        match value {
            0 => Self::Hidden,
            1 => Self::Merged,
            _ => Self::Separate,
        }
    }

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
    pub auto_manage_desktops: bool,
    pub keep_running_in_background: bool,
    pub usage_min: f64,
    pub usage_max: f64,
    pub icon_min: i32,
    pub icon_max: i32,
}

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
            auto_manage_desktops: true,
            keep_running_in_background: true,
            usage_min: 0.8,
            usage_max: 1.25,
            icon_min: 32,
            icon_max: 56,
        }
    }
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
    pub location: String,
    pub suggested: String,
    pub move_collection: String,
    pub running: bool,
    pub local: bool,
    pub per_collection: bool,
    pub all_desktops: bool,
    pub can_launch: bool,
    pub quick: bool,
    pub can_move: bool,
}

impl Item {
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
}

#[derive(Clone, Debug, Default)]
pub struct SwitcherModel {
    pub rows: Vec<ModelRow>,
    pub quick: HashMap<String, Vec<Item>>,
    pub search_only: HashMap<String, Vec<Item>>,
    pub quick_mode: QuickMode,
    pub search_all: bool,
}

impl SwitcherModel {
    pub fn row(&self, id: &str) -> Option<&ModelRow> {
        self.rows.iter().find(|row| row.id == id)
    }

    pub fn items(&self, row_id: &str, base: &str, query: &str) -> Vec<Item> {
        let mut candidates = if row_id == QUICK_ROW {
            self.quick.get(base).cloned().unwrap_or_default()
        } else {
            self.row(row_id)
                .map(|row| row.items.clone())
                .unwrap_or_default()
        };
        if query.trim().is_empty() {
            return candidates;
        }
        if let Some(items) = self.quick.get(base) {
            candidates.extend(items.iter().cloned());
        }
        if let Some(items) = self.search_only.get(base) {
            candidates.extend(items.iter().cloned());
        }
        if self.search_all {
            for other in &self.rows {
                if other.id != base {
                    candidates.extend(other.items.iter().cloned());
                }
            }
        }
        let prepared = PreparedQuery::new(query);
        let mut matches: Vec<(i32, Item)> = Vec::new();
        let mut seen = HashSet::new();
        for item in candidates {
            if !seen.insert(item.key.clone()) {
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
        matches.into_iter().map(|(_, item)| item).collect()
    }

    pub fn visible_rows(&self, row_id: &str, base: &str) -> Vec<String> {
        let mut ids = Vec::new();
        if self.quick_mode == QuickMode::Separate
            && self.quick.get(base).is_some_and(|items| !items.is_empty())
        {
            ids.push(QUICK_ROW.to_string());
        }
        if row_id == QUICK_ROW {
            if !base.is_empty() {
                ids.push(base.to_string());
            }
            return ids;
        }
        let Some(index) = self.rows.iter().position(|row| row.id == row_id) else {
            return ids;
        };
        let len = self.rows.len();
        if len > 1 {
            ids.push(self.rows[(index + len - 1) % len].id.clone());
        }
        ids.push(row_id.to_string());
        if len > 2 {
            ids.push(self.rows[(index + 1) % len].id.clone());
        }
        ids
    }

    /// The first letters of an app in another collection, and everything that a search for them finds.
    /// They find nothing here, so the difference to a search in only this collection is easy to see.
    pub fn search_example(&self, base: &str) -> Option<(String, Vec<Item>)> {
        let position = self.rows.iter().position(|row| row.id == base)?;
        let (before, after) = self.rows.split_at(position);
        after
            .iter()
            .skip(1)
            .chain(before)
            .flat_map(|row| &row.items)
            .take(12)
            .find_map(|item| {
                let name = item.name.to_lowercase();
                (3..=name.chars().count().min(6)).find_map(|letters| {
                    let query: String = name.chars().take(letters).collect();
                    let found = self.items(base, base, &query);
                    let elsewhere = found.iter().all(|other| other.collection != base);
                    let first = found.first()?.key == item.key;
                    (first && elsewhere).then_some((query, found))
                })
            })
    }
}

#[derive(Clone, Debug, Default)]
pub struct Selection {
    pub row: String,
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
        self.base = collection.to_string();
        self.query.clear();
        self.remembered.clear();
        self.selected = None;
        self.refresh(model);
        self.select(0);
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

    pub fn select_row(&mut self, model: &SwitcherModel, id: &str) {
        if id == self.row || (id != QUICK_ROW && model.row(id).is_none()) {
            return;
        }
        if id == QUICK_ROW
            && (model.quick_mode != QuickMode::Separate
                || model
                    .quick
                    .get(&self.base)
                    .is_none_or(|items| items.is_empty()))
        {
            return;
        }
        self.row = id.to_string();
        if self.row != QUICK_ROW {
            self.base = self.row.clone();
        }
        self.selected = None;
        self.refresh(model);
        let remembered_pos = self
            .remembered
            .get(&self.row)
            .and_then(|key| self.items.iter().position(|item| item.key == *key));
        let pos = if self.query.is_empty() {
            remembered_pos.unwrap_or(0) as i32
        } else {
            0
        };
        self.select(pos);
    }

    pub fn search(&mut self, model: &SwitcherModel, text: &str) {
        self.query = text.to_string();
        self.selected = None;
        self.refresh(model);
        let remembered_pos = self
            .remembered
            .get(&self.row)
            .and_then(|key| self.items.iter().position(|item| item.key == *key));
        let pos = if self.query.is_empty() {
            remembered_pos.unwrap_or(0) as i32
        } else {
            0
        };
        self.select(pos);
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

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct DesktopReconciliationPlan {
    pub target_count: i32,
    pub additions: i32,
    pub removals: Vec<String>,
}

impl Default for DesktopReconciliationPlan {
    fn default() -> Self {
        Self {
            target_count: 1,
            additions: 0,
            removals: Vec::new(),
        }
    }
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

fn location_text(window: &WindowInfo, workspace: &Workspace) -> String {
    let mut locales = Vec::new();
    if window.sticky {
        locales.push("All Desktops".to_string());
    } else {
        for id in &window.desktops {
            locales.push(workspace.desktop_name(id));
        }
    }
    let desktop = if locales.is_empty() {
        "Desktop unknown".to_string()
    } else {
        locales.join(", ")
    };
    if window.output.is_empty() {
        desktop
    } else {
        format!("{desktop} · {}", window.output)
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
    only_local: bool,
    group_windows: bool,
) -> Vec<Item> {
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
        location: String::new(),
        suggested: String::new(),
        move_collection: String::new(),
        running: !ids.is_empty(),
        local: false,
        per_collection: rule.per_collection,
        all_desktops: rule.all_desktops,
        can_launch: app.can_launch,
        quick: rule.quick,
        can_move: false,
    };
    if only_local || rule.per_collection {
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
        result.location = location_text(window, workspace);
        result.local = local_window(window, collection, workspace);
        let desktop = target_desktop(collection, workspace, &window.output);
        result.can_move = window.movable && !result.local && workspace.has_desktop(&desktop);
        result.all_desktops = rule.all_desktops || window.sticky;
        if !result.local && workspace.has_desktop(&desktop) {
            result.suggested = workspace.desktop_name(&desktop);
        }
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

    let aliases: BTreeSet<&str> = classes
        .iter()
        .filter_map(|class| entries.by_class.get(*class))
        .flatten()
        .map(String::as_str)
        .collect();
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
    };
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
        quick_mode,
        search_all: preferences.search_all,
    };
    let collection_ids: BTreeSet<&str> = preferences
        .collections
        .iter()
        .map(|collection| collection.id.as_str())
        .collect();
    let self_desktop = format!("{DESKTOP_FILE_ID}.desktop");
    let first_collection_id = preferences
        .collections
        .first()
        .map(|c| c.id.as_str())
        .unwrap_or("");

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
            (!rule.blocked && app.id != self_desktop).then_some((app.as_ref(), rule, running))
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

        for &(app, rule, running) in &apps {
            let assigned = rule.collections.contains(&collection.id);
            let has_valid_membership = rule
                .collections
                .iter()
                .any(|id| collection_ids.contains(id.as_str()));
            let unknown = !rule.quick && !rule.search_only && !has_valid_membership;
            let keep_unknown = unknown && running && collection.id == first_collection_id;
            let collect = |target: &Collection, only_local: bool| {
                grouped_items(
                    app,
                    rule,
                    target,
                    workspace,
                    inventory,
                    only_local,
                    preferences.group_windows,
                )
            };

            if rule.quick {
                quick.extend(collect(collection, false));
            }
            if rule.search_only {
                let mut search_collection = collection;
                if collect(collection, true).is_empty()
                    && !rule.all_desktops
                    && let Some(remote) = preferences
                        .collections
                        .iter()
                        .find(|other| !collect(other, true).is_empty())
                {
                    search_collection = remote;
                }
                search.extend(collect(search_collection, false));
            }
            let merge = rule.quick && !rule.per_collection && quick_mode == QuickMode::Merged;
            if assigned || keep_unknown || merge || (rule.all_desktops && running) {
                row.items.extend(collect(collection, false));
            } else if running && (!rule.quick || rule.per_collection || rule.search_only) {
                let mut items = collect(collection, true);
                if !rule.quick {
                    for item in &mut items {
                        if let Some(window) = inventory.windows.get(&item.window) {
                            for assigned_collection in &preferences.collections {
                                if !rule.collections.contains(&assigned_collection.id)
                                    || local_window(window, assigned_collection, workspace)
                                {
                                    continue;
                                }
                                let desktop =
                                    target_desktop(assigned_collection, workspace, &window.output);
                                if !workspace.has_desktop(&desktop) {
                                    continue;
                                }
                                item.suggested = workspace.desktop_name(&desktop);
                                item.move_collection = assigned_collection.id.clone();
                                item.can_move = window.movable;
                                break;
                            }
                        }
                    }
                }
                row.items.extend(items);
            }
        }
        sort_items(&mut row.items);
        sort_items(&mut quick);
        sort_items(&mut search);
        model.quick.insert(collection.id.clone(), quick);
        model.search_only.insert(collection.id.clone(), search);
        model.rows.push(row);
    }
    model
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

pub fn plan_desktop_reconciliation(
    workspace: &Workspace,
    collection_count: i32,
    output_count: i32,
    preferred_removal_desktop: &str,
    referenced_desktops: &HashSet<String>,
) -> DesktopReconciliationPlan {
    let outputs = if workspace.independent_outputs {
        output_count.max(1)
    } else {
        1
    };
    let target = (collection_count.max(1) * outputs).clamp(1, 20);
    let mut plan = DesktopReconciliationPlan {
        target_count: target,
        additions: 0,
        removals: Vec::new(),
    };
    let current = workspace.desktops.len() as i32;
    if current < target {
        plan.additions = target - current;
        return plan;
    }
    let needed = current - target;
    if needed <= 0 || current <= 1 {
        return plan;
    }

    let mut active: HashSet<&str> = HashSet::new();
    for desktop_id in workspace.visible_desktops.values() {
        if !desktop_id.is_empty() {
            active.insert(desktop_id.as_str());
        }
    }
    if !workspace.legacy_desktop.is_empty() {
        active.insert(workspace.legacy_desktop.as_str());
    }

    let mut candidates: Vec<String> = Vec::new();
    let mut add_candidate = |id: &str| {
        if !id.is_empty()
            && workspace.has_desktop(id)
            && !candidates.iter().any(|existing| existing == id)
        {
            candidates.push(id.to_string());
        }
    };
    if !preferred_removal_desktop.is_empty()
        && !active.contains(preferred_removal_desktop)
        && !referenced_desktops.contains(preferred_removal_desktop)
    {
        add_candidate(preferred_removal_desktop);
    }
    for desktop in workspace.desktops.iter().rev() {
        if !active.contains(desktop.id.as_str()) && !referenced_desktops.contains(&desktop.id) {
            add_candidate(&desktop.id);
        }
    }
    for desktop in workspace.desktops.iter().rev() {
        if !active.contains(desktop.id.as_str()) {
            add_candidate(&desktop.id);
        }
    }
    for desktop in workspace.desktops.iter().rev() {
        add_candidate(&desktop.id);
    }

    let removable = needed.min(current - 1) as usize;
    plan.removals = candidates.into_iter().take(removable).collect();
    plan
}

pub fn reset_collection_desktop_assignments(
    preferences: &mut Preferences,
    workspace: &Workspace,
    ordered_outputs: &[String],
) {
    if workspace.desktops.is_empty() || preferences.collections.is_empty() {
        return;
    }
    let collections = preferences.collections.len();
    let desktops = workspace.desktops.len();
    for (i, collection) in preferences.collections.iter_mut().enumerate() {
        collection.desktop = workspace.desktops[i % desktops].id.clone();
        collection.desktops_by_output.clear();
        if workspace.independent_outputs && ordered_outputs.len() > 1 {
            for (m, output) in ordered_outputs.iter().enumerate() {
                let slot = (m * collections + i) % desktops;
                collection
                    .desktops_by_output
                    .insert(output.clone(), workspace.desktops[slot].id.clone());
            }
        }
    }
}

pub fn usage_scale(count: i32, maximum: i32, minimum_scale: f64, maximum_scale: f64) -> f64 {
    if maximum <= 0 {
        return 1.0;
    }
    let ratio = f64::from(count.max(0)).ln_1p() / f64::from(maximum.max(10)).ln_1p();
    (minimum_scale + (maximum_scale - minimum_scale) * ratio).min(maximum_scale)
}
