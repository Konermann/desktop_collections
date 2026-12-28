use super::journal::Journal;
use super::model::{
    AppRule, Appearance, Collection, DESKTOP_FILE_ID, FIT_RANGE, Preferences, USAGE_RANGE,
};
use crate::activity::{History, Key, Place, day_of};
use crate::motion::{Feel, Feels, Kind};
use crate::platform::{BubblePlaces, QuickMode};
use jiff::civil::Date;
use jiff::{Span, Zoned};
use serde_json::{Map, Value, json};
use sha2::{Digest, Sha256};
use std::collections::{BTreeMap, HashMap};
use std::fs::{self, OpenOptions};
use std::io::{self, Write};
use std::os::unix::fs::OpenOptionsExt;
use std::path::{Path, PathBuf};
use std::sync::mpsc::{self, Sender};
use std::thread::{self, JoinHandle};
use uuid::Uuid;

pub const FILE_LIMIT: usize = 1024 * 1024;
const MAX_USAGE: usize = 256;
/// More than anybody opens in a day, so that a damaged file cannot lead to sums that are too large.
const MAX_DAY: i64 = 1_000_000;
/// Since version 2, the settings contain only real decisions about windows in every collection and
/// about desktops that come and go with the collections. Sizes are relative since then.
const SETTINGS_VERSION: i32 = 2;

#[derive(Clone, Debug, Default)]
pub struct ReadJson {
    pub object: Map<String, Value>,
    pub error: String,
    /// There is no such file yet.
    pub missing: bool,
}

fn take_chars(value: &str, max_chars: usize) -> String {
    value.chars().take(max_chars).collect()
}

fn text_field(object: &Map<String, Value>, name: &str, size: usize) -> String {
    object
        .get(name)
        .and_then(Value::as_str)
        .map(|s| take_chars(s, size))
        .unwrap_or_default()
}

fn bool_field(object: &Map<String, Value>, name: &str, default: bool) -> bool {
    object.get(name).and_then(Value::as_bool).unwrap_or(default)
}

/// The smallest and the largest size of icons, compared to usual ones.
fn range(
    object: &Map<String, Value>,
    [low, high]: [&str; 2],
    default: [f64; 2],
    limits: [f64; 2],
) -> [f64; 2] {
    let number = |name: &str| object.get(name).and_then(Value::as_f64);
    let step = |value: f64| (value * 20.0).round() / 20.0;
    [
        number(low).map_or(default[0], |value| step(value).clamp(limits[0], 1.0)),
        number(high).map_or(default[1], |value| step(value).clamp(1.0, limits[1])),
    ]
}

/// Smallest and largest size that the user can choose.
pub const USAGE_LIMITS: [f64; 2] = [0.1, 3.0];
pub const FIT_LIMITS: [f64; 2] = [0.5, 3.0];

fn i32_field(object: &Map<String, Value>, name: &str, default: i32) -> i32 {
    object
        .get(name)
        .and_then(|v| v.as_i64().or_else(|| v.as_f64().map(|f| f as i64)))
        .and_then(|v| i32::try_from(v).ok())
        .unwrap_or(default)
}

fn strings_map(value: Option<&Value>, limit: usize) -> HashMap<String, String> {
    let mut result = HashMap::new();
    let Some(object) = value.and_then(Value::as_object) else {
        return result;
    };
    for (key, val) in object {
        if result.len() >= limit {
            break;
        }
        if key.chars().count() <= 255
            && let Some(s) = val.as_str()
        {
            result.insert(key.clone(), take_chars(s, 255));
        }
    }
    result
}

fn map_to_json(map: &HashMap<String, String>) -> Value {
    let ordered: BTreeMap<&String, &String> = map.iter().collect();
    let mut obj = Map::new();
    for (k, v) in ordered {
        obj.insert(k.clone(), Value::String(v.clone()));
    }
    Value::Object(obj)
}

pub fn normalize_shortcut_text(raw: &str) -> String {
    let trimmed = raw.trim();
    if trimmed.is_empty() {
        return String::new();
    }
    let chars: Vec<char> = trimmed.chars().collect();
    let mut tokens: Vec<String> = Vec::new();
    let mut current = String::new();
    for (i, &ch) in chars.iter().enumerate() {
        if ch == '+' {
            let part = current.trim();
            if !part.is_empty() {
                tokens.push(part.to_string());
                current.clear();
            } else if !tokens.is_empty() && i == chars.len() - 1 {
                tokens.push("+".to_string());
                current.clear();
            } else {
                return trimmed.to_string();
            }
        } else {
            current.push(ch);
        }
    }
    if !current.trim().is_empty() {
        tokens.push(current.trim().to_string());
    }
    if tokens.is_empty() {
        return String::new();
    }

    let mut meta = false;
    let mut ctrl = false;
    let mut alt = false;
    let mut shift = false;
    let mut keys: Vec<String> = Vec::new();

    for token in tokens {
        let lower = token.to_lowercase();
        match lower.as_str() {
            "meta" | "super" | "win" | "windows" | "mod4" | "cmd" | "command" => meta = true,
            "ctrl" | "control" | "ctl" => ctrl = true,
            "alt" | "option" | "opt" => alt = true,
            "shift" => shift = true,
            _ => {
                let key = match lower.as_str() {
                    "plus" => "+".to_string(),
                    "minus" => "-".to_string(),
                    "enter" | "return" => "Return".to_string(),
                    "tab" => "Tab".to_string(),
                    "backtab" => "Backtab".to_string(),
                    "space" | "spacebar" => "Space".to_string(),
                    "backspace" | "bs" => "Backspace".to_string(),
                    "del" | "delete" => "Delete".to_string(),
                    "ins" | "insert" => "Insert".to_string(),
                    "esc" | "escape" => "Esc".to_string(),
                    "pgup" | "pageup" | "prior" => "PgUp".to_string(),
                    "pgdown" | "pagedown" | "next" => "PgDown".to_string(),
                    "home" => "Home".to_string(),
                    "end" => "End".to_string(),
                    "left" => "Left".to_string(),
                    "right" => "Right".to_string(),
                    "up" => "Up".to_string(),
                    "down" => "Down".to_string(),
                    "print" | "prtsc" | "printscreen" => "Print".to_string(),
                    "pause" => "Pause".to_string(),
                    _ if lower.starts_with('f') && lower.len() <= 3 => {
                        if let Ok(num) = lower[1..].parse::<u32>()
                            && (1..=24).contains(&num)
                        {
                            format!("F{num}")
                        } else {
                            token
                        }
                    }
                    _ => {
                        let mut chars = token.chars();
                        if let (Some(ch), None) = (chars.next(), chars.next())
                            && ch.is_alphabetic()
                        {
                            let upper: String = ch.to_uppercase().collect();
                            if upper.chars().count() == 1 {
                                upper
                            } else {
                                token
                            }
                        } else {
                            token
                        }
                    }
                };
                keys.push(key);
            }
        }
    }
    if keys.len() != 1 {
        return trimmed.to_string();
    }
    let mut result = Vec::with_capacity(5);
    if meta {
        result.push("Meta");
    }
    if ctrl {
        result.push("Ctrl");
    }
    if alt {
        result.push("Alt");
    }
    if shift {
        result.push("Shift");
    }
    result.push(&keys[0]);
    result.join("+")
}

pub fn default_shortcuts() -> HashMap<String, String> {
    let mut result = HashMap::from([
        ("switcher".to_string(), "Meta+Tab".to_string()),
        ("previous".to_string(), "Meta+Ctrl+F5".to_string()),
        ("next".to_string(), "Meta+Ctrl+F6".to_string()),
        ("restore".to_string(), "Meta+Ctrl+Home".to_string()),
        ("settings".to_string(), "Meta+Ctrl+Up".to_string()),
    ]);
    for i in 1..=10 {
        result.insert(format!("collection-{i}"), format!("Meta+Ctrl+{}", i % 10));
    }
    result
}

pub fn read_json(path: &Path) -> ReadJson {
    // A link whose folder is missing is a problem. No file at all is just the first start.
    if !path.exists() && !path.is_symlink() {
        return ReadJson {
            missing: true,
            ..ReadJson::default()
        };
    }
    let file_name = path
        .file_name()
        .map(|name| name.to_string_lossy().into_owned())
        .unwrap_or_else(|| path.display().to_string());
    let failed = |error: String| ReadJson {
        error,
        ..ReadJson::default()
    };
    let Ok(meta) = fs::metadata(path) else {
        return failed(format!("Could not read {file_name}."));
    };
    if meta.len() as usize > FILE_LIMIT {
        return failed(format!("Could not read {file_name}."));
    }
    let Ok(bytes) = fs::read(path) else {
        return failed(format!("Could not read {file_name}."));
    };
    if bytes.len() > FILE_LIMIT {
        return failed(format!("Could not read {file_name}."));
    }
    match serde_json::from_slice::<Value>(&bytes) {
        Ok(Value::Object(object)) => ReadJson {
            object,
            ..ReadJson::default()
        },
        _ => failed(format!(
            "{file_name} is invalid. The existing file is preserved."
        )),
    }
}

pub fn parse_preferences(object: &Map<String, Value>) -> Preferences {
    let is_old = i32_field(object, "version", 1) < SETTINGS_VERSION;
    let mut result = Preferences {
        shortcuts: default_shortcuts(),
        ..Preferences::default()
    };
    let saved_shortcuts = strings_map(object.get("shortcuts"), 512);
    for (key, value) in &mut result.shortcuts {
        let raw = saved_shortcuts
            .get(key)
            .map(String::as_str)
            .unwrap_or(value.as_str());
        *value = normalize_shortcut_text(raw);
    }
    result.active = text_field(object, "active", 255);
    result.quick_mode = QuickMode::parse_str(&text_field(object, "quickMode", 255));
    result.appearance = object
        .get("appearance")
        .and_then(Value::as_str)
        .map(Appearance::parse_str)
        .unwrap_or(Appearance::System);
    result.browser_family = object
        .get("browserFamily")
        .and_then(Value::as_str)
        .map(|s| take_chars(s, 32))
        .unwrap_or_else(|| "any".to_string());
    result.group_windows = bool_field(object, "groupWindows", false);
    result.search_all = bool_field(object, "searchAll", true);
    result.apply_while_browsing = bool_field(object, "applyWhileBrowsing", false);
    result.reopen = bool_field(object, "reopen", true);
    result.adaptive = bool_field(object, "adaptive", true);
    result.fit = bool_field(object, "fit", true);
    result.track = bool_field(object, "track", true);
    result.connect_duplicates = bool_field(object, "connectDuplicates", true);
    result.shortcuts_enabled = bool_field(object, "shortcutsEnabled", false);
    result.browser_fallback = bool_field(object, "browserFallback", true);
    result.sanitize = bool_field(object, "sanitize", true);
    result.auto_manage_desktops = object.get("autoManageDesktops").and_then(Value::as_bool);
    result.keep_running_in_background = bool_field(object, "keepRunningInBackground", true);
    let usage = ["usageMin", "usageMax"];
    result.usage_range = range(object, usage, USAGE_RANGE, USAGE_LIMITS);
    result.fit_range = range(object, ["fitMin", "fitMax"], FIT_RANGE, FIT_LIMITS);
    if is_old {
        // The sizes that nobody changed become the new usual ones.
        if range(object, usage, [0.8, 1.25], USAGE_LIMITS) == [0.8, 1.25] {
            result.usage_range = USAGE_RANGE;
        }
        let points = [("iconMin", 32), ("iconMax", 56)];
        let points = points.map(|(name, default)| i32_field(object, name, default));
        if points != [32, 56] {
            let [low, high] = points.map(|points| f64::from(points) / 64.0);
            let sizes = json!({ "low": low, "high": high });
            let sizes = sizes.as_object().cloned().unwrap_or_default();
            result.fit_range = range(&sizes, ["low", "high"], FIT_RANGE, FIT_LIMITS);
        }
    }

    let mut ids = std::collections::HashSet::new();
    let mut without_color = Vec::new();
    if let Some(collections) = object.get("collections").and_then(Value::as_array) {
        for value in collections {
            if result.collections.len() >= 64 {
                break;
            }
            let Some(item) = value.as_object() else {
                continue;
            };
            let id = text_field(item, "id", 255);
            if id.is_empty() || id.starts_with('@') || !ids.insert(id.clone()) {
                continue;
            }
            let name = text_field(item, "name", 80).trim().to_string();
            let color = item.get("color").and_then(Value::as_u64);
            let color = color.and_then(|color| u16::try_from(color).ok());
            if color.is_none() {
                without_color.push(result.collections.len());
            }
            result.collections.push(Collection {
                id,
                name: if name.is_empty() {
                    "Collection".to_string()
                } else {
                    name
                },
                color: color.map_or(usize::MAX, usize::from),
                desktop: text_field(item, "desktop", 255),
                output: text_field(item, "output", 255),
                desktops_by_output: strings_map(item.get("outputs"), 64),
                browser: text_field(item, "browser", 255),
                editor: text_field(item, "editor", 255),
            });
        }
    }

    // Files of older versions have no colors.
    for index in without_color {
        result.collections[index].color = result.unused_color();
    }
    result.set_bubble_places(bubble_places(object.get("bubblePlaces")));
    result.motion = feels(object.get("motion"));

    if let Some(apps) = object.get("apps").and_then(Value::as_object) {
        for (key, value) in apps {
            if result.apps.len() >= 2048 {
                break;
            }
            if key.is_empty() || key.chars().count() > 255 || key.starts_with("window:") {
                continue;
            }
            let Some(item) = value.as_object() else {
                continue;
            };
            let mut rule = AppRule {
                collections: Default::default(),
                name: text_field(item, "name", 100),
                r#match: text_field(item, "match", 255),
                new_window_action: text_field(item, "newWindowAction", 255),
                quick: bool_field(item, "quick", false),
                search_only: bool_field(item, "searchOnly", false),
                blocked: bool_field(item, "blocked", false),
                // Old files contain `false` for every app, also if nobody chose that.
                per_collection: item
                    .get("perCollection")
                    .and_then(Value::as_bool)
                    .filter(|&on| on || !is_old),
            };
            if let Some(cols) = item.get("collections").and_then(Value::as_array) {
                for id in cols {
                    if let Some(id_str) = id.as_str()
                        && ids.contains(id_str)
                    {
                        rule.collections.insert(id_str.to_string());
                    }
                }
            }
            result.apps.insert(key.clone(), rule);
        }
    }
    if is_old {
        // Older versions never showed themselves in the switcher, whatever the file said.
        let own = format!("{DESKTOP_FILE_ID}.desktop");
        result.apps.entry(own).or_default().blocked = true;
    }

    let routes = strings_map(object.get("routes"), 256);
    for (key, value) in routes {
        if let Ok(uuid) = Uuid::parse_str(&key)
            && !uuid.is_nil()
            && value.ends_with(".desktop")
        {
            result.routes.insert(uuid.hyphenated().to_string(), value);
        }
    }
    result
}

fn bubble_places(saved: Option<&Value>) -> BubblePlaces {
    let read = || {
        let app_size = saved?.get("appSize")?.as_f64()?;
        let places = saved?.get("places")?.as_object()?.iter();
        let place = |(key, place): (&String, &Value)| {
            let part = |name| Some(place.get(name)?.as_f64()?.clamp(0.0, 1.0));
            Some((key.clone(), [part("x")?, part("y")?]))
        };
        (app_size > 0.0).then(|| BubblePlaces {
            places: places.filter_map(place).collect(),
            app_size,
        })
    };
    read().unwrap_or_default()
}

/// Unknown kinds of movement are left out. A number that is missing or that makes no sense is the
/// standard, and one that is too small or too large the closest possible one.
fn feels(saved: Option<&Value>) -> Feels {
    let feel = |kind: Kind| {
        let saved = saved?.get(kind.as_str())?.as_object()?;
        let number = |name, usual| saved.get(name).and_then(Value::as_f64).unwrap_or(usual);
        let standard = kind.standard();
        let feel = Feel {
            time: number("time", standard.time),
            strength: number("strength", standard.strength),
        };
        let feel = feel.limited(kind);
        (feel != standard).then_some((kind, feel))
    };
    Kind::ALL.into_iter().filter_map(feel).collect()
}

/// After "Reset Settings". Collections and apps stay as they are, and so does the answer whether
/// anything is counted.
pub fn without_options(settings: &Preferences) -> Preferences {
    let mut saved = preferences_json(settings);
    for option in [
        "shortcuts",
        "quickMode",
        "groupWindows",
        "searchAll",
        "applyWhileBrowsing",
        "reopen",
        "adaptive",
        "fit",
        "connectDuplicates",
        "autoManageDesktops",
        "browserFamily",
        "browserFallback",
        "sanitize",
        "usageMin",
        "usageMax",
        "fitMin",
        "fitMax",
        "motion",
    ] {
        saved.remove(option);
    }
    parse_preferences(&saved)
}

pub fn preferences_json(settings: &Preferences) -> Map<String, Value> {
    let collections: Vec<Value> = settings
        .collections
        .iter()
        .map(|collection| {
            json!({
                "id": collection.id,
                "name": collection.name,
                "color": collection.color,
                "desktop": collection.desktop,
                "output": collection.output,
                "outputs": map_to_json(&collection.desktops_by_output),
                "browser": collection.browser,
                "editor": collection.editor,
            })
        })
        .collect();

    let mut apps = Map::new();
    let ordered_apps: BTreeMap<&String, &AppRule> = settings.apps.iter().collect();
    for (key, rule) in ordered_apps {
        let ids: Vec<Value> = rule
            .collections
            .iter()
            .map(|id| Value::String(id.clone()))
            .collect();
        let mut saved = json!({
            "collections": ids,
            "name": rule.name,
            "match": rule.r#match,
            "newWindowAction": rule.new_window_action,
            "quick": rule.quick,
            "searchOnly": rule.search_only,
            "blocked": rule.blocked,
        });
        if let Some(on) = rule.per_collection {
            saved["perCollection"] = Value::Bool(on);
        }
        apps.insert(key.clone(), saved);
    }

    let mut value = json!({
        "version": SETTINGS_VERSION,
        "collections": collections,
        "active": settings.active,
        "apps": apps,
        "quickMode": settings.quick_mode.as_str(),
        "appearance": settings.appearance.as_str(),
        "groupWindows": settings.group_windows,
        "searchAll": settings.search_all,
        "applyWhileBrowsing": settings.apply_while_browsing,
        "reopen": settings.reopen,
        "adaptive": settings.adaptive,
        "fit": settings.fit,
        "track": settings.track,
        "connectDuplicates": settings.connect_duplicates,
        "shortcutsEnabled": settings.shortcuts_enabled,
        "browserFamily": settings.browser_family,
        "browserFallback": settings.browser_fallback,
        "sanitize": settings.sanitize,
        "keepRunningInBackground": settings.keep_running_in_background,
        "usageMin": settings.usage_range[0],
        "usageMax": settings.usage_range[1],
        "fitMin": settings.fit_range[0],
        "fitMax": settings.fit_range[1],
        "shortcuts": map_to_json(&settings.shortcuts),
        "routes": map_to_json(&settings.routes),
    });
    if let Some(on) = settings.auto_manage_desktops {
        value["autoManageDesktops"] = Value::Bool(on);
    }
    let BubblePlaces { places, app_size } = &settings.bubble_places;
    if !places.is_empty() {
        let places = places.iter();
        let places = places.map(|(key, [x, y])| (key.clone(), json!({ "x": x, "y": y })));
        value["bubblePlaces"] = json!({
            "places": places.collect::<Map<_, _>>(),
            "appSize": app_size,
        });
    }
    if !settings.motion.is_empty() {
        let feels = settings.motion.iter();
        let feels = feels.map(|(kind, feel)| {
            let numbers = json!({ "time": feel.time, "strength": feel.strength });
            (kind.as_str().to_owned(), numbers)
        });
        value["motion"] = Value::Object(feels.collect());
    }
    value.as_object().cloned().unwrap_or_default()
}

/// Write a file that only the user can read. Readers see the old or the new content, never a part.
pub fn write_private(target: &Path, bytes: &[u8]) -> io::Result<()> {
    let name = target.file_name().unwrap_or_default().to_string_lossy();
    let temp = target.with_file_name(format!(".{name}.{}.tmp", Uuid::new_v4().simple()));
    let result = (|| {
        let mut file = OpenOptions::new()
            .write(true)
            .create_new(true)
            .mode(0o600)
            .open(&temp)?;
        file.write_all(bytes)?;
        file.sync_all()?;
        fs::rename(&temp, target)
    })();
    if result.is_err() {
        let _ = fs::remove_file(&temp);
    }
    result
}

pub fn write_json_atomic(path: &Path, object: &Map<String, Value>) -> Result<(), String> {
    let name = path.file_name().unwrap_or_default().to_string_lossy();
    let failed = || format!("Could not save {name}.");
    let bytes = serde_json::to_vec_pretty(&Value::Object(object.clone())).map_err(|_| failed())?;
    if bytes.len() > FILE_LIMIT {
        return Err(failed());
    }
    if let Some(folder) = path.parent() {
        fs::create_dir_all(folder).map_err(|_| failed())?;
    }
    // Follow a link, so that settings kept in a dotfiles folder stay there.
    let target = path.canonicalize().unwrap_or_else(|_| path.to_path_buf());
    write_private(&target, &bytes).map_err(|_| failed())
}

fn remove_file(path: &Path) -> Result<(), String> {
    match fs::remove_file(path) {
        Err(error) if error.kind() != io::ErrorKind::NotFound => {
            let name = path.file_name().unwrap_or_default().to_string_lossy();
            Err(format!("Could not delete {name}."))
        }
        _ => Ok(()),
    }
}

type JournalWork = Box<dyn FnOnce(&mut Journal) -> io::Result<()> + Send>;

enum Request {
    Save(PathBuf, Map<String, Value>),
    Remove(PathBuf),
    Journal(JournalWork),
}

/// Saves files on a thread of its own, in the order of the requests.
pub struct LocalFiles {
    sender: Option<Sender<Request>>,
    worker: Option<JoinHandle<()>>,
}

impl LocalFiles {
    pub fn new(mut journal: Journal, on_error: async_channel::Sender<String>) -> Self {
        let (sender, requests) = mpsc::channel::<Request>();
        let worker = thread::spawn(move || {
            while let Ok(request) = requests.recv() {
                let result = match request {
                    Request::Save(path, object) => write_json_atomic(&path, &object),
                    Request::Remove(path) => remove_file(&path),
                    Request::Journal(work) => work(&mut journal)
                        .map_err(|error| format!("Could not use the activity journal: {error}.")),
                };
                if let Err(message) = result {
                    let _ = on_error.try_send(message);
                }
            }
        });
        Self {
            sender: Some(sender),
            worker: Some(worker),
        }
    }

    pub fn save(&self, path: PathBuf, object: Map<String, Value>) {
        self.request(Request::Save(path, object));
    }

    pub fn remove(&self, path: PathBuf) {
        self.request(Request::Remove(path));
    }

    pub fn journal(&self, work: impl FnOnce(&mut Journal) -> io::Result<()> + Send + 'static) {
        self.request(Request::Journal(Box::new(work)));
    }

    fn request(&self, request: Request) {
        if let Some(sender) = &self.sender {
            let _ = sender.send(request);
        }
    }
}

impl Drop for LocalFiles {
    fn drop(&mut self) {
        self.sender.take();
        if let Some(worker) = self.worker.take() {
            let _ = worker.join();
        }
    }
}

fn local_today() -> Date {
    Zoned::now().date()
}

fn date_minus_days(date: Date, days: i64) -> Date {
    date.checked_sub(Span::new().days(days)).unwrap_or(date)
}

/// How often each app was opened. Without the salt, nobody can find out which apps they are.
#[derive(Clone, Debug)]
pub struct Usage {
    salt: String,
    counts: HashMap<String, i32>,
    days: HashMap<Date, i32>,
    activations: i32,
}

impl Default for Usage {
    fn default() -> Self {
        let mut usage = Self {
            salt: String::new(),
            counts: HashMap::new(),
            days: HashMap::new(),
            activations: 0,
        };
        usage.clear();
        usage
    }
}

impl Usage {
    /// Returns whether there is something to go on with. Otherwise, the journal has no meaning anymore.
    pub fn load(&mut self, object: &Map<String, Value>) -> bool {
        let salt = text_field(object, "salt", 40);
        if !Uuid::parse_str(&salt).is_ok_and(|u| !u.is_nil()) {
            self.clear();
            return false;
        }
        self.salt = salt;
        self.counts.clear();
        self.days.clear();
        self.activations = 0;

        if let Some(saved) = object.get("counts").and_then(Value::as_object) {
            for (k, v) in saved {
                if self.counts.len() >= MAX_USAGE {
                    break;
                }
                let val = v.as_i64().unwrap_or(0).clamp(0, 999) as i32;
                if k.len() == 64 && val > 0 {
                    self.counts.insert(k.clone(), val);
                    self.activations = self.activations.saturating_add(val);
                }
            }
        }
        self.activations = i32_field(object, "activations", self.activations).max(0);

        let today = local_today();
        let cutoff = date_minus_days(today, 30);
        if let Some(history) = object.get("days").and_then(Value::as_object) {
            for (day_str, v) in history {
                if let Ok(day) = day_str.parse::<Date>()
                    && day >= cutoff
                    && day <= today
                {
                    let val = v.as_i64().unwrap_or(0).clamp(0, MAX_DAY) as i32;
                    if val > 0 {
                        self.days.insert(day, val);
                    }
                }
            }
        }
        true
    }

    pub fn json(&self) -> Map<String, Value> {
        let mut saved = Map::new();
        let mut history = Map::new();
        let ordered_counts: BTreeMap<&String, &i32> = self.counts.iter().collect();
        for (k, &v) in ordered_counts {
            saved.insert(k.clone(), json!(v));
        }
        let ordered_days: BTreeMap<&Date, &i32> = self.days.iter().collect();
        for (day, &v) in ordered_days {
            history.insert(day.to_string(), json!(v));
        }
        let value = json!({
            "salt": self.salt,
            "counts": saved,
            "days": history,
            "activations": self.activations,
        });
        value.as_object().cloned().unwrap_or_default()
    }

    fn fingerprint(&self, id: &str) -> String {
        let mut hasher = Sha256::new();
        hasher.update(self.salt.as_bytes());
        hasher.update(id.as_bytes());
        let digest = hasher.finalize();
        let mut hex = String::with_capacity(64);
        for byte in digest {
            use std::fmt::Write as _;
            let _ = write!(&mut hex, "{byte:02x}");
        }
        hex
    }

    /// What the journal calls an app or a collection.
    pub fn key(&self, id: &str) -> Key {
        Key::new(&self.fingerprint(id))
    }

    /// The place of an app in the journal. A window without an app has none.
    pub fn place(&self, app: &str, collection: &str) -> Option<Place> {
        let is_app = !app.is_empty() && !app.starts_with("window:");
        is_app.then(|| Place {
            app: self.key(app),
            collection: Some(self.key(collection)),
        })
    }

    pub fn count(&self, app: &str) -> u32 {
        let count = self.counts.get(&self.fingerprint(app)).copied();
        count.unwrap_or(0).unsigned_abs()
    }

    /// The plain counts, for the page Activity.
    pub fn history(&self) -> History {
        let count = |count: i32| count.unsigned_abs();
        let apps = self.counts.iter();
        let days = self.days.iter();
        History {
            events: Vec::new(),
            counts_by_app: apps.map(|(app, &n)| (Key::new(app), count(n))).collect(),
            counts_by_day: days.map(|(&day, &n)| (day_of(day), count(n))).collect(),
            total: count(self.activations),
        }
    }

    pub fn record(&mut self, app: &str) {
        let identifier = self.fingerprint(app);
        let date = local_today();
        let cutoff = date_minus_days(date, 30);
        self.activations = self.activations.saturating_add(1);
        let entry = self.days.entry(date).or_insert(0);
        *entry = entry.saturating_add(1);
        self.days.retain(|&day, _| day >= cutoff && day <= date);

        let new_count = {
            let entry = self.counts.entry(identifier).or_insert(0);
            *entry += 1;
            *entry
        };
        if new_count >= 1000 {
            for count in self.counts.values_mut() {
                *count = (*count / 2).max(1);
            }
        }
        if self.counts.len() > MAX_USAGE
            && let Some(weakest_key) = self
                .counts
                .iter()
                .min_by(|(ka, va), (kb, vb)| va.cmp(vb).then_with(|| kb.cmp(ka)))
                .map(|(k, _)| k.clone())
        {
            self.counts.remove(&weakest_key);
        }
    }

    pub fn clear(&mut self) {
        self.salt = Uuid::new_v4().hyphenated().to_string();
        self.counts.clear();
        self.days.clear();
        self.activations = 0;
    }

    /// Takes an app out, also from the total and from the days on which it was opened. The journal knows
    /// how often that was.
    pub fn remove(&mut self, app: &str, by_day: &HashMap<i64, u32>) {
        let counted = self.counts.remove(&self.fingerprint(app)).unwrap_or(0);
        let number = |count: u32| i32::try_from(count).unwrap_or(i32::MAX);
        for (&day, count) in &mut self.days {
            *count -= by_day.get(&day_of(day)).copied().map_or(0, number);
        }
        self.days.retain(|_, count| *count > 0);
        let known = number(by_day.values().sum());
        // Days from before the journal do not say which apps they are about, so they stay as they are.
        let days = self.days.values().sum();
        self.activations = (self.activations - counted.max(known)).max(days);
    }
}

/// A base folder of the user, such as `xdg_home("XDG_CONFIG_HOME", ".config")`.
pub fn xdg_home(variable: &str, fallback: &str) -> PathBuf {
    let absolute = |name: &str| {
        std::env::var_os(name)
            .map(PathBuf::from)
            .filter(|path| path.is_absolute())
    };
    absolute(variable)
        .or_else(|| absolute("HOME").map(|home| home.join(fallback)))
        .unwrap_or_else(|| PathBuf::from(fallback))
}

/// Settings, which users may back up or share between computers.
pub fn config_dir() -> PathBuf {
    xdg_home("XDG_CONFIG_HOME", ".config").join("desktop-collections")
}

/// Data that belongs to this computer: which apps were opened, and the previous link handlers.
pub fn state_dir() -> PathBuf {
    xdg_home("XDG_STATE_HOME", ".local/state").join("desktop-collections")
}

/// Files that version 0.1 kept next to the settings.
const MOVED_TO_STATE: [&str; 2] = ["usage.json", "links-state.json"];

/// Move the files that belong in the state folder. Never replaces a file that is already there.
pub fn move_state_files(config: &Path, state: &Path) {
    for name in MOVED_TO_STATE {
        let (old, new) = (config.join(name), state.join(name));
        if !old.is_file() || new.exists() || fs::create_dir_all(state).is_err() {
            continue;
        }
        // A rename fails between file systems, and it would break a relative link.
        let copied = fs::read(&old)
            .ok()
            .and_then(|bytes| write_private(&new, &bytes).ok());
        if copied.is_some() {
            let _ = fs::remove_file(&old);
        }
    }
}
