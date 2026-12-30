use super::model::{DESKTOP_FILE_ID, Preferences};
use super::preferences::{
    default_shortcuts, normalize_shortcut_text, read_json, state_dir, write_json_atomic,
};
use futures_lite::StreamExt;
use serde::{Deserialize, Serialize};
use std::collections::{HashMap, HashSet};
use std::path::PathBuf;
use std::sync::{Arc, Mutex};
use std::thread;
use zbus::OwnedObjectPath;

pub const COMPONENT_ID: &str = DESKTOP_FILE_ID;
pub const COMPONENT_NAME: &str = "Desktop Collections";

const FLAG_SET_PRESENT: u32 = 0x2;
const FLAG_NO_AUTOLOADING: u32 = 0x4;
const FLAG_IS_DEFAULT: u32 = 0x8;

pub const QT_SHIFT: i32 = 0x0200_0000;
pub const QT_CTRL: i32 = 0x0400_0000;
pub const QT_ALT: i32 = 0x0800_0000;
pub const QT_META: i32 = 0x1000_0000;
const QT_MOD_MASK: i32 = 0x7E00_0000;
const QT_KEY_MASK: i32 = 0x01FF_FFFF;

#[derive(Clone, Copy, Debug)]
pub struct ShortcutSpec {
    pub id: &'static str,
    pub label: &'static str,
}

pub const SHORTCUT_SPECS: [ShortcutSpec; 15] = [
    ShortcutSpec {
        id: "switcher",
        label: "Open the switcher",
    },
    ShortcutSpec {
        id: "previous",
        label: "Previous collection",
    },
    ShortcutSpec {
        id: "next",
        label: "Next collection",
    },
    ShortcutSpec {
        id: "restore",
        label: "Show the desktops of this collection again",
    },
    ShortcutSpec {
        id: "settings",
        label: "Open the settings",
    },
    ShortcutSpec {
        id: "collection-1",
        label: "Collection 1",
    },
    ShortcutSpec {
        id: "collection-2",
        label: "Collection 2",
    },
    ShortcutSpec {
        id: "collection-3",
        label: "Collection 3",
    },
    ShortcutSpec {
        id: "collection-4",
        label: "Collection 4",
    },
    ShortcutSpec {
        id: "collection-5",
        label: "Collection 5",
    },
    ShortcutSpec {
        id: "collection-6",
        label: "Collection 6",
    },
    ShortcutSpec {
        id: "collection-7",
        label: "Collection 7",
    },
    ShortcutSpec {
        id: "collection-8",
        label: "Collection 8",
    },
    ShortcutSpec {
        id: "collection-9",
        label: "Collection 9",
    },
    ShortcutSpec {
        id: "collection-10",
        label: "Collection 10",
    },
];

pub fn shortcut_spec(id: &str) -> Option<ShortcutSpec> {
    SHORTCUT_SPECS.into_iter().find(|spec| spec.id == id)
}

#[derive(Clone, Debug, Default)]
pub struct ShortcutChangeResult {
    pub ok: bool,
    pub id: String,
    pub key: String,
    pub error: String,
    pub conflict_owner: String,
    pub can_reassign: bool,
}

#[derive(Clone, Debug)]
pub struct ShortcutViewEntry {
    pub id: String,
    pub label: String,
    pub key: String,
    pub default_key: String,
    pub assigned: bool,
    pub conflict: String,
}

#[derive(Clone, Debug)]
pub enum ShortcutEvent {
    Triggered(String),
    /// These are the keys that KDE has for an action. KDE's settings can change them.
    ChangedElsewhere {
        id: String,
        keys: Vec<String>,
    },
    /// `view_entries` or `last_error` has something new.
    Changed,
}

type KeySeqWire = (Vec<i32>,);
type MatchTypeWire = (i32,);
/// One result of `globalShortcutsByKey`: action id and name, component id and name, context id and
/// name, keys, default keys.
pub type ShortcutInfoWire = (
    String,
    String,
    String,
    String,
    String,
    String,
    Vec<i32>,
    Vec<i32>,
);

fn to_wire_seq(combo: i32) -> KeySeqWire {
    (vec![combo, 0, 0, 0],)
}

fn from_wire_seq(seq: &KeySeqWire) -> Option<i32> {
    seq.0.first().copied().filter(|&v| v != 0)
}

/// Which keys the actions get when the shortcuts are turned on.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Keys {
    /// KDE remembers the keys of an application, and its settings can change them. These stay, and the
    /// preferences only count for actions without a key.
    Kept,
    /// Those from the preferences, unless another action has them.
    Free,
    /// Also those that KDE itself uses by default. The user agreed to that.
    TakenFromKde,
}

/// A key that another action had before. It gets it back when the shortcuts are turned off.
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct TakenKey {
    pub action: Vec<String>,
    pub key: i32,
    /// All keys that the action had.
    pub before: Vec<i32>,
}

impl TakenKey {
    /// The keys of the action once it has this one back. `held` are those that it has now.
    pub fn given_back(&self, held: &[i32]) -> Vec<i32> {
        let before = self.before.iter().copied();
        let mut keys: Vec<i32> = before
            .filter(|key| *key == self.key || held.contains(key))
            .collect();
        for key in held {
            if !keys.contains(key) {
                keys.push(*key);
            }
        }
        keys
    }
}

/// Whether an action belongs to the desktop itself and has a key only because that is the default.
pub fn is_default_of_kde(entry: &ShortcutInfoWire, combo: i32) -> bool {
    let (_, _, component, .., default_keys) = entry;
    let is_kde = component.starts_with("org.kde.")
        || component.starts_with("org_kde_")
        || matches!(
            component.as_str(),
            "kwin" | "plasmashell" | "ActivityManager" | "ksmserver" | "kaccess" | "kmix"
        );
    is_kde && default_keys.contains(&combo)
}

/// Who has a key.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum KeyOwner {
    Nobody,
    /// The action that asks for it.
    ThisAction,
    /// Another action, as readable text.
    Other(String),
}

/// Find the owner of a key in the results of `globalShortcutsByKey`.
pub fn key_owner(entries: Vec<ShortcutInfoWire>, action_id: &str) -> KeyOwner {
    let mut owner = KeyOwner::Nobody;
    for (id, name, component_id, component_name, ..) in entries {
        if component_id == COMPONENT_ID && id == action_id {
            owner = KeyOwner::ThisAction;
            continue;
        }
        let application = if component_name.is_empty() {
            component_id
        } else {
            component_name
        };
        let action = if name.is_empty() { id } else { name };
        return KeyOwner::Other(if action.is_empty() {
            application
        } else {
            format!("{application} ({action})")
        });
    }
    owner
}

/// Which of the keys that KDE has for an action to save and show. There is only room for one.
pub fn key_to_show(saved: &str, keys: Vec<String>) -> String {
    if keys.iter().any(|key| key == saved) {
        return saved.to_string();
    }
    keys.into_iter().next().unwrap_or_default()
}

fn action_id_vec(spec: ShortcutSpec) -> Vec<String> {
    vec![
        COMPONENT_ID.to_string(),
        spec.id.to_string(),
        COMPONENT_NAME.to_string(),
        spec.label.to_string(),
    ]
}

pub fn parse_qt_shortcut(raw: &str) -> Option<i32> {
    let normalized = normalize_shortcut_text(raw);
    if normalized.is_empty() {
        return None;
    }
    let mut mods = 0i32;
    let mut parts = Vec::new();
    let chars: Vec<char> = normalized.chars().collect();
    let mut current = String::new();
    for (i, &ch) in chars.iter().enumerate() {
        if ch == '+' {
            if !current.is_empty() {
                parts.push(std::mem::take(&mut current));
            } else if !parts.is_empty() && i == chars.len() - 1 {
                parts.push("+".to_string());
            } else {
                return None;
            }
        } else {
            current.push(ch);
        }
    }
    if !current.is_empty() {
        parts.push(current);
    }
    if parts.is_empty() {
        return None;
    }

    let mut key_token: Option<String> = None;
    for token in parts {
        match token.as_str() {
            "Meta" => mods |= QT_META,
            "Ctrl" => mods |= QT_CTRL,
            "Alt" => mods |= QT_ALT,
            "Shift" => mods |= QT_SHIFT,
            _ => {
                if key_token.is_some() {
                    return None;
                }
                key_token = Some(token);
            }
        }
    }
    let key_str = key_token?;
    let key_code = qt_key_from_name(&key_str)?;
    Some(mods | key_code)
}

pub fn format_qt_shortcut(combo: i32) -> String {
    if combo == 0 {
        return String::new();
    }
    let mods = combo & QT_MOD_MASK;
    let key = combo & QT_KEY_MASK;
    let Some(key_name) = qt_name_from_key(key) else {
        return String::new();
    };
    let mut parts = Vec::with_capacity(5);
    if (mods & QT_META) != 0 {
        parts.push("Meta".to_string());
    }
    if (mods & QT_CTRL) != 0 {
        parts.push("Ctrl".to_string());
    }
    if (mods & QT_ALT) != 0 {
        parts.push("Alt".to_string());
    }
    if (mods & QT_SHIFT) != 0 {
        parts.push("Shift".to_string());
    }
    parts.push(key_name);
    parts.join("+")
}

fn qt_key_from_name(name: &str) -> Option<i32> {
    match name {
        "Esc" => return Some(0x0100_0000),
        "Tab" => return Some(0x0100_0001),
        "Backtab" => return Some(0x0100_0002),
        "Backspace" => return Some(0x0100_0003),
        "Return" => return Some(0x0100_0004),
        "Enter" => return Some(0x0100_0005),
        "Insert" => return Some(0x0100_0006),
        "Delete" => return Some(0x0100_0007),
        "Pause" => return Some(0x0100_0008),
        "Print" => return Some(0x0100_0009),
        "Home" => return Some(0x0100_0010),
        "End" => return Some(0x0100_0011),
        "Left" => return Some(0x0100_0012),
        "Up" => return Some(0x0100_0013),
        "Right" => return Some(0x0100_0014),
        "Down" => return Some(0x0100_0015),
        "PgUp" => return Some(0x0100_0016),
        "PgDown" => return Some(0x0100_0017),
        "Space" => return Some(0x20),
        _ => {}
    }
    if let Some(rest) = name.strip_prefix('F')
        && let Ok(num) = rest.parse::<i32>()
        && (1..=24).contains(&num)
    {
        return Some(0x0100_0030 + (num - 1));
    }
    let mut chars = name.chars();
    if let (Some(ch), None) = (chars.next(), chars.next()) {
        if ch.is_ascii_graphic() {
            return Some(ch.to_ascii_uppercase() as i32);
        }
        let code = ch as u32;
        if (0x00A0..=0xFFFF).contains(&code) {
            return Some(code as i32);
        }
    }
    None
}

fn qt_name_from_key(code: i32) -> Option<String> {
    match code {
        0x0100_0000 => return Some("Esc".to_string()),
        0x0100_0001 => return Some("Tab".to_string()),
        0x0100_0002 => return Some("Backtab".to_string()),
        0x0100_0003 => return Some("Backspace".to_string()),
        0x0100_0004 => return Some("Return".to_string()),
        0x0100_0005 => return Some("Enter".to_string()),
        0x0100_0006 => return Some("Insert".to_string()),
        0x0100_0007 => return Some("Delete".to_string()),
        0x0100_0008 => return Some("Pause".to_string()),
        0x0100_0009 => return Some("Print".to_string()),
        0x0100_0010 => return Some("Home".to_string()),
        0x0100_0011 => return Some("End".to_string()),
        0x0100_0012 => return Some("Left".to_string()),
        0x0100_0013 => return Some("Up".to_string()),
        0x0100_0014 => return Some("Right".to_string()),
        0x0100_0015 => return Some("Down".to_string()),
        0x0100_0016 => return Some("PgUp".to_string()),
        0x0100_0017 => return Some("PgDown".to_string()),
        0x20 => return Some("Space".to_string()),
        0x0100_0030..=0x0100_0047 => return Some(format!("F{}", code - 0x0100_0030 + 1)),
        _ => {}
    }
    if (0x21..=0x7E).contains(&code) {
        return Some((code as u8 as char).to_string());
    }
    if (0x00A0..=0xFFFF).contains(&code)
        && let Some(ch) = char::from_u32(code as u32)
    {
        return Some(ch.to_string());
    }
    None
}

fn taken_keys_file() -> PathBuf {
    state_dir().join("shortcuts-state.json")
}

fn taken_keys() -> Vec<TakenKey> {
    let mut state = read_json(&taken_keys_file()).object;
    let taken = state.remove("taken").unwrap_or_default();
    serde_json::from_value(taken).unwrap_or_default()
}

fn save_taken_keys(taken: &[TakenKey]) {
    let path = taken_keys_file();
    if taken.is_empty() {
        let _ = std::fs::remove_file(path);
    } else if let Ok(taken) = serde_json::to_value(taken) {
        let state = serde_json::Map::from_iter([("taken".to_string(), taken)]);
        let _ = write_json_atomic(&path, &state);
    }
}

struct ShortcutsInner {
    enabled: bool,
    last_error: String,
    effective: HashMap<String, Vec<i32>>,
    conflicts: HashMap<String, String>,
    switcher_bindings: Vec<i32>,
    component_listening: bool,
}

#[derive(Clone)]
pub struct ShortcutsManager {
    inner: Arc<Mutex<ShortcutsInner>>,
    events_tx: async_channel::Sender<ShortcutEvent>,
    conn: Arc<Mutex<Option<zbus::Connection>>>,
    /// Held while shortcuts are registered or changed.
    turn: Arc<smol::lock::Mutex<()>>,
}

impl ShortcutsManager {
    pub fn new(events_tx: async_channel::Sender<ShortcutEvent>) -> Self {
        let mgr = Self {
            inner: Arc::new(Mutex::new(ShortcutsInner {
                enabled: false,
                last_error: String::new(),
                effective: HashMap::new(),
                conflicts: HashMap::new(),
                switcher_bindings: Vec::new(),
                component_listening: false,
            })),
            events_tx,
            conn: Arc::new(Mutex::new(None)),
            turn: Arc::default(),
        };

        // Connect to session bus & subscribe to yourShortcutsChanged asynchronously
        let init_mgr = mgr.clone();
        thread::Builder::new()
            .name("dc-shortcuts-dbus".to_string())
            .spawn(move || {
                smol::block_on(init_mgr.run_shortcuts_listener());
            })
            .ok();

        mgr
    }

    async fn ensure_connection(&self) -> Option<zbus::Connection> {
        if let Ok(guard) = self.conn.lock()
            && let Some(conn) = guard.as_ref()
        {
            return Some(conn.clone());
        }
        let conn = zbus::Connection::session().await.ok()?;
        if let Ok(mut guard) = self.conn.lock() {
            *guard = Some(conn.clone());
        }
        Some(conn)
    }

    async fn kglobalaccel_proxy<'a>(&self, conn: &'a zbus::Connection) -> Option<zbus::Proxy<'a>> {
        zbus::Proxy::new(
            conn,
            "org.kde.kglobalaccel",
            "/kglobalaccel",
            "org.kde.KGlobalAccel",
        )
        .await
        .ok()
    }

    async fn run_shortcuts_listener(self) {
        let Some(conn) = self.ensure_connection().await else {
            return;
        };
        let Some(proxy) = self.kglobalaccel_proxy(&conn).await else {
            return;
        };

        let mut changed_stream = match proxy.receive_signal("yourShortcutsChanged").await {
            Ok(s) => s,
            Err(_) => return,
        };

        while let Some(msg) = changed_stream.next().await {
            if let Ok((action_id, new_keys)) =
                msg.body().deserialize::<(Vec<String>, Vec<KeySeqWire>)>()
                && action_id.len() >= 2
                && action_id[0] == COMPONENT_ID
            {
                let id = action_id[1].clone();
                let combos: Vec<i32> = new_keys.iter().filter_map(from_wire_seq).collect();
                self.report_keys(&id, &combos);
                if let Ok(mut inner) = self.inner.lock() {
                    if id == "switcher" {
                        inner.switcher_bindings = combos.clone();
                    }
                    inner.conflicts.remove(&id);
                    inner.effective.insert(id, combos);
                }
            }
        }
    }

    fn report_keys(&self, id: &str, combos: &[i32]) {
        let keys: Vec<String> = combos
            .iter()
            .map(|&combo| format_qt_shortcut(combo))
            .filter(|key| !key.is_empty())
            .collect();
        // Keys without a name here work, but cannot be saved.
        let nameless = keys.is_empty() && !combos.is_empty();
        let _ = self.events_tx.try_send(if nameless {
            ShortcutEvent::Changed
        } else {
            ShortcutEvent::ChangedElsewhere {
                id: id.to_string(),
                keys,
            }
        });
    }

    fn ensure_component_listener(&self) {
        let should_spawn = {
            let Ok(mut inner) = self.inner.lock() else {
                return;
            };
            if inner.component_listening {
                false
            } else {
                inner.component_listening = true;
                true
            }
        };
        if !should_spawn {
            return;
        }
        let mgr = self.clone();
        thread::Builder::new()
            .name("dc-shortcuts-comp".to_string())
            .spawn(move || {
                let _ = smol::block_on(mgr.report_pressed_shortcuts());
                if let Ok(mut inner) = mgr.inner.lock() {
                    inner.component_listening = false;
                }
            })
            .ok();
    }

    /// Runs until the connection ends.
    async fn report_pressed_shortcuts(&self) -> Option<()> {
        let conn = self.ensure_connection().await?;
        let proxy = self.kglobalaccel_proxy(&conn).await?;
        let path: OwnedObjectPath = proxy.call("getComponent", &(COMPONENT_ID,)).await.ok()?;
        let component = zbus::Proxy::new(
            &conn,
            "org.kde.kglobalaccel",
            path,
            "org.kde.kglobalaccel.Component",
        )
        .await
        .ok()?;
        let mut pressed = component
            .receive_signal("globalShortcutPressed")
            .await
            .ok()?;
        while let Some(message) = pressed.next().await {
            if let Ok((component_id, id, _time)) =
                message.body().deserialize::<(String, String, i64)>()
                && component_id == COMPONENT_ID
            {
                let _ = self.events_tx.try_send(ShortcutEvent::Triggered(id));
            }
        }
        Some(())
    }

    pub fn is_enabled(&self) -> bool {
        self.inner.lock().map(|g| g.enabled).unwrap_or(false)
    }

    pub fn last_error(&self) -> String {
        self.inner
            .lock()
            .map(|g| g.last_error.clone())
            .unwrap_or_default()
    }

    pub fn matches_switcher(
        &self,
        key_str: &str,
        meta: bool,
        ctrl: bool,
        alt: bool,
        shift: bool,
    ) -> bool {
        let mut mods = 0i32;
        if meta {
            mods |= QT_META;
        }
        if ctrl {
            mods |= QT_CTRL;
        }
        if alt {
            mods |= QT_ALT;
        }
        if shift {
            mods |= QT_SHIFT;
        }
        let normalized_key = normalize_shortcut_text(key_str);
        let Some(code) = qt_key_from_name(&normalized_key) else {
            return false;
        };
        let combo = mods | code;
        self.inner
            .lock()
            .map(|g| g.switcher_bindings.contains(&combo))
            .unwrap_or(false)
    }

    /// Register the shortcuts. Afterwards `last_error` tells what is wrong.
    pub async fn enable_async(&self, preferences: &Preferences, keys: Keys) {
        let _turn = self.turn.lock().await;
        if let Err(problem) = self.register(preferences, keys).await
            && let Ok(mut inner) = self.inner.lock()
        {
            inner.last_error = problem.to_string();
        }
        let _ = self.events_tx.try_send(ShortcutEvent::Changed);
    }

    async fn register(&self, preferences: &Preferences, keys: Keys) -> Result<(), &'static str> {
        let conn = self
            .ensure_connection()
            .await
            .ok_or("Could not connect to the global shortcuts of KDE.")?;
        let proxy = self
            .kglobalaccel_proxy(&conn)
            .await
            .ok_or("The global shortcuts of KDE are unavailable.")?;

        let defaults = default_shortcuts();
        let requested = |id: &str| {
            preferences
                .shortcuts
                .get(id)
                .or_else(|| defaults.get(id))
                .and_then(|key| parse_qt_shortcut(key))
        };
        let mut kept: HashMap<&str, Vec<i32>> = HashMap::new();
        for spec in SHORTCUT_SPECS {
            let action_id = action_id_vec(spec);
            proxy
                .call::<_, _, ()>("doRegister", &(&action_id,))
                .await
                .map_err(|_| "Could not register the shortcuts with KDE.")?;
            let default_keys: Vec<KeySeqWire> = defaults
                .get(spec.id)
                .and_then(|key| parse_qt_shortcut(key))
                .map(to_wire_seq)
                .into_iter()
                .collect();
            let _ = proxy
                .call::<_, _, Vec<KeySeqWire>>(
                    "setShortcutKeys",
                    &(
                        &action_id,
                        &default_keys,
                        FLAG_SET_PRESENT | FLAG_NO_AUTOLOADING | FLAG_IS_DEFAULT,
                    ),
                )
                .await;
            let held: Vec<KeySeqWire> = proxy
                .call("shortcutKeys", &(&action_id,))
                .await
                .unwrap_or_default();
            let held: Vec<i32> = held.iter().filter_map(from_wire_seq).collect();
            if keys == Keys::Kept && !held.is_empty() {
                kept.insert(spec.id, held);
            } else if held.iter().any(|&combo| Some(combo) != requested(spec.id)) {
                // Another action may want these keys now.
                self.set_keys(&proxy, spec, None).await;
            }
        }

        let mut conflicts = Vec::new();
        let mut conflict_map: HashMap<String, String> = HashMap::new();
        let mut assigned: HashSet<i32> = kept.values().flatten().copied().collect();
        let mut effective_map: HashMap<String, Vec<i32>> = HashMap::new();
        for spec in SHORTCUT_SPECS {
            if let Some(combos) = kept.remove(spec.id) {
                // KDE knows this action and keeps its keys. This says that the application runs.
                let nothing: Vec<KeySeqWire> = Vec::new();
                let _ = proxy
                    .call::<_, _, Vec<KeySeqWire>>(
                        "setShortcutKeys",
                        &(&action_id_vec(spec), &nothing, FLAG_SET_PRESENT),
                    )
                    .await;
                self.report_keys(spec.id, &combos);
                effective_map.insert(spec.id.to_string(), combos);
                continue;
            }
            let mut wanted = requested(spec.id);
            if let Some(combo) = wanted {
                let key = format_qt_shortcut(combo);
                if keys == Keys::TakenFromKde {
                    let entries = self.entries(&proxy, combo).await;
                    let others = entries.iter().filter(|entry| entry.2 != COMPONENT_ID);
                    if others.clone().count() > 0
                        && others.clone().all(|entry| is_default_of_kde(entry, combo))
                    {
                        self.take_from_others(&proxy, entries, combo).await;
                    }
                }
                let problem = if assigned.contains(&combo) {
                    Some(format!("{key} is already assigned"))
                } else if let KeyOwner::Other(owner) = self.owner(&proxy, spec.id, combo).await {
                    Some(format!("{key} is used by {owner}"))
                } else {
                    assigned.insert(combo);
                    None
                };
                if let Some(problem) = problem {
                    conflicts.push(format!("{}: {problem}", spec.label));
                    conflict_map.insert(spec.id.to_string(), problem);
                    wanted = None;
                }
            }
            let combos = self.set_keys(&proxy, spec, wanted).await;
            effective_map.insert(spec.id.to_string(), combos);
        }

        if let Ok(mut inner) = self.inner.lock() {
            inner.enabled = true;
            inner.switcher_bindings = effective_map.get("switcher").cloned().unwrap_or_default();
            inner.effective = effective_map;
            inner.conflicts = conflict_map;
            inner.last_error = conflicts.join(" · ");
        }
        self.ensure_component_listener();
        Ok(())
    }

    /// Give an action a key, or none. Returns the keys that it has now.
    async fn set_keys(
        &self,
        proxy: &zbus::Proxy<'_>,
        spec: ShortcutSpec,
        combo: Option<i32>,
    ) -> Vec<i32> {
        let keys: Vec<KeySeqWire> = combo.map(to_wire_seq).into_iter().collect();
        let applied: Vec<KeySeqWire> = proxy
            .call(
                "setShortcutKeys",
                &(
                    &action_id_vec(spec),
                    &keys,
                    FLAG_SET_PRESENT | FLAG_NO_AUTOLOADING,
                ),
            )
            .await
            .unwrap_or_default();
        applied.iter().filter_map(from_wire_seq).collect()
    }

    pub fn disable(&self) {
        smol::block_on(self.disable_async());
    }

    pub async fn disable_async(&self) {
        let _turn = self.turn.lock().await;
        if let Some(conn) = self.ensure_connection().await
            && let Some(proxy) = self.kglobalaccel_proxy(&conn).await
        {
            for spec in SHORTCUT_SPECS {
                self.set_keys(&proxy, spec, None).await;
                let _ = proxy
                    .call::<_, _, bool>("unregister", &(COMPONENT_ID, spec.id))
                    .await;
            }
            self.give_back(&proxy).await;
        }
        if let Ok(mut inner) = self.inner.lock() {
            inner.enabled = false;
            inner.last_error.clear();
            inner.effective.clear();
            inner.conflicts.clear();
            inner.switcher_bindings.clear();
        }
        let _ = self.events_tx.try_send(ShortcutEvent::Changed);
    }

    pub async fn shutdown_inactive_async(&self) {
        if !self.is_enabled() {
            return;
        }
        if let Some(conn) = self.ensure_connection().await
            && let Some(proxy) = self.kglobalaccel_proxy(&conn).await
        {
            for spec in SHORTCUT_SPECS {
                let action_id = action_id_vec(spec);
                let _ = proxy.call::<_, _, ()>("setInactive", &(&action_id,)).await;
            }
        }
    }

    pub async fn change_async(
        &self,
        id: &str,
        raw_key: &str,
        force: bool,
        preferences: &mut Preferences,
    ) -> ShortcutChangeResult {
        let _turn = self.turn.lock().await;
        let Some(spec) = shortcut_spec(id) else {
            return ShortcutChangeResult {
                id: id.to_string(),
                error: "Unknown shortcut action.".to_string(),
                ..ShortcutChangeResult::default()
            };
        };

        let normalized = normalize_shortcut_text(raw_key);
        if normalized.is_empty() {
            preferences.shortcuts.insert(id.to_string(), String::new());
            if let Ok(mut inner) = self.inner.lock() {
                inner.conflicts.remove(id);
            }
            if self.is_enabled() {
                self.apply_single_binding(spec, None).await;
            }
            let _ = self.events_tx.try_send(ShortcutEvent::Changed);
            return ShortcutChangeResult {
                ok: true,
                id: id.to_string(),
                key: String::new(),
                ..ShortcutChangeResult::default()
            };
        }

        let combo = parse_qt_shortcut(&normalized).filter(|combo| combo & QT_MOD_MASK != 0);
        let Some(combo) = combo else {
            return ShortcutChangeResult {
                id: id.to_string(),
                key: normalized,
                error: "Include a modifier such as Meta, Ctrl, Alt, or Shift with a key."
                    .to_string(),
                ..ShortcutChangeResult::default()
            };
        };
        let canonical = format_qt_shortcut(combo);

        // 1. Check internal conflict against other Desktop Collections actions
        let mut displaced_id = String::new();
        let mut displaced_label = String::new();
        for other in SHORTCUT_SPECS {
            if other.id == id {
                continue;
            }
            if let Some(existing) = preferences.shortcuts.get(other.id)
                && parse_qt_shortcut(existing) == Some(combo)
            {
                displaced_id = other.id.to_string();
                displaced_label = other.label.to_string();
                break;
            }
        }
        if !displaced_id.is_empty() && !force {
            return ShortcutChangeResult {
                ok: false,
                id: id.to_string(),
                key: canonical.clone(),
                error: format!(
                    "{canonical} is already used by Desktop Collections ({displaced_label})."
                ),
                conflict_owner: format!("{COMPONENT_NAME} ({displaced_label})"),
                can_reassign: true,
            };
        }

        // 2. Check external KGlobalAccel conflict
        let conn_opt = self.ensure_connection().await;
        let proxy_opt = match &conn_opt {
            Some(c) => self.kglobalaccel_proxy(c).await,
            None => None,
        };
        if let Some(proxy) = &proxy_opt
            && let KeyOwner::Other(owner) = self.owner(proxy, id, combo).await
        {
            if !force {
                return ShortcutChangeResult {
                    ok: false,
                    id: id.to_string(),
                    key: canonical.clone(),
                    error: format!("{canonical} is used by {owner}"),
                    conflict_owner: owner,
                    can_reassign: true,
                };
            }
            if self.is_enabled() {
                let entries = self.entries(proxy, combo).await;
                self.take_from_others(proxy, entries, combo).await;
            }
        }

        // Clear displaced internal action if force-reassigning
        if !displaced_id.is_empty() {
            preferences
                .shortcuts
                .insert(displaced_id.clone(), String::new());
            if let Ok(mut inner) = self.inner.lock() {
                inner.conflicts.remove(&displaced_id);
            }
            if self.is_enabled()
                && let Some(displaced_spec) = shortcut_spec(&displaced_id)
            {
                self.apply_single_binding(displaced_spec, None).await;
            }
        }

        preferences
            .shortcuts
            .insert(id.to_string(), canonical.clone());
        if let Ok(mut inner) = self.inner.lock() {
            inner.conflicts.remove(id);
        }
        if self.is_enabled() {
            self.apply_single_binding(spec, Some(combo)).await;
        }
        let _ = self.events_tx.try_send(ShortcutEvent::Changed);
        ShortcutChangeResult {
            ok: true,
            id: id.to_string(),
            key: canonical,
            ..ShortcutChangeResult::default()
        }
    }

    async fn apply_single_binding(&self, spec: ShortcutSpec, combo: Option<i32>) {
        let Some(conn) = self.ensure_connection().await else {
            return;
        };
        let Some(proxy) = self.kglobalaccel_proxy(&conn).await else {
            return;
        };
        let _ = proxy
            .call::<_, _, ()>("doRegister", &(&action_id_vec(spec),))
            .await;
        let combos = self.set_keys(&proxy, spec, combo).await;
        if let Ok(mut inner) = self.inner.lock() {
            if spec.id == "switcher" {
                inner.switcher_bindings = combos.clone();
            }
            inner.effective.insert(spec.id.to_string(), combos);
            inner.last_error.clear();
        }
    }

    /// All actions that have a key.
    async fn entries(&self, proxy: &zbus::Proxy<'_>, combo: i32) -> Vec<ShortcutInfoWire> {
        let match_equal: MatchTypeWire = (0,);
        proxy
            .call("globalShortcutsByKey", &(&to_wire_seq(combo), &match_equal))
            .await
            .unwrap_or_default()
    }

    async fn is_free(&self, proxy: &zbus::Proxy<'_>, combo: i32) -> bool {
        proxy
            .call::<_, _, bool>(
                "globalShortcutAvailable",
                &(&to_wire_seq(combo), COMPONENT_ID),
            )
            .await
            .unwrap_or(true)
    }

    async fn owner(&self, proxy: &zbus::Proxy<'_>, action_id: &str, combo: i32) -> KeyOwner {
        let owner = key_owner(self.entries(proxy, combo).await, action_id);
        // KDE reserves some keys without an entry. It also calls a key taken that this action has.
        if owner == KeyOwner::Nobody && !self.is_free(proxy, combo).await {
            return KeyOwner::Other("KDE Plasma".to_string());
        }
        owner
    }

    /// Take a key away from all other actions and remember them.
    async fn take_from_others(
        &self,
        proxy: &zbus::Proxy<'_>,
        entries: Vec<ShortcutInfoWire>,
        combo: i32,
    ) {
        let mut taken = taken_keys();
        for (action, action_name, component, component_name, _, _, keys, _) in entries {
            if component == COMPONENT_ID {
                continue;
            }
            let new = TakenKey {
                action: vec![component, action, component_name, action_name],
                key: combo,
                before: keys.into_iter().filter(|&key| key != 0).collect(),
            };
            let remaining = new.before.iter().filter(|&&key| key != combo);
            let remaining: Vec<KeySeqWire> = remaining.copied().map(to_wire_seq).collect();
            let done = proxy
                .call::<_, _, ()>("setForeignShortcutKeys", &(&new.action, &remaining))
                .await;
            if done.is_ok() {
                taken.retain(|old| old.action != new.action || old.key != combo);
                taken.push(new);
            }
        }
        save_taken_keys(&taken);
    }

    /// Give the keys back that other actions had before, unless somebody else uses them now.
    async fn give_back(&self, proxy: &zbus::Proxy<'_>) {
        for taken in taken_keys().into_iter().rev() {
            if taken.action.len() != 4 || !self.is_free(proxy, taken.key).await {
                continue;
            }
            let held: Vec<KeySeqWire> = proxy
                .call("shortcutKeys", &(&taken.action,))
                .await
                .unwrap_or_default();
            let held: Vec<i32> = held.iter().filter_map(from_wire_seq).collect();
            let keys = taken.given_back(&held).into_iter();
            let keys: Vec<KeySeqWire> = keys.map(to_wire_seq).collect();
            let _ = proxy
                .call::<_, _, ()>("setForeignShortcutKeys", &(&taken.action, &keys))
                .await;
        }
        save_taken_keys(&[]);
    }

    pub fn view_entries(&self, preferences: &Preferences) -> Vec<ShortcutViewEntry> {
        let defaults = default_shortcuts();
        let inner = self.inner.lock().ok();
        SHORTCUT_SPECS
            .into_iter()
            .map(|spec| {
                let default_key = defaults.get(spec.id).cloned().unwrap_or_default();
                let key = preferences
                    .shortcuts
                    .get(spec.id)
                    .cloned()
                    .unwrap_or_else(|| default_key.clone());
                let assigned = inner
                    .as_ref()
                    .and_then(|g| g.effective.get(spec.id))
                    .is_some_and(|list| !list.is_empty());
                let conflict = inner
                    .as_ref()
                    .and_then(|g| g.conflicts.get(spec.id))
                    .cloned()
                    .unwrap_or_default();
                ShortcutViewEntry {
                    id: spec.id.to_string(),
                    label: spec.label.to_string(),
                    key,
                    default_key,
                    assigned,
                    conflict,
                }
            })
            .collect()
    }
}
