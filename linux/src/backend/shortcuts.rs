use super::model::{DESKTOP_FILE_ID, Preferences};
use super::preferences::{default_shortcuts, normalize_shortcut_text};
use futures_lite::StreamExt;
use std::collections::HashMap;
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
        label: "Open or advance switcher",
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
        label: "Restore collection",
    },
    ShortcutSpec {
        id: "settings",
        label: "Open settings",
    },
    ShortcutSpec {
        id: "collection-1",
        label: "Select collection 1",
    },
    ShortcutSpec {
        id: "collection-2",
        label: "Select collection 2",
    },
    ShortcutSpec {
        id: "collection-3",
        label: "Select collection 3",
    },
    ShortcutSpec {
        id: "collection-4",
        label: "Select collection 4",
    },
    ShortcutSpec {
        id: "collection-5",
        label: "Select collection 5",
    },
    ShortcutSpec {
        id: "collection-6",
        label: "Select collection 6",
    },
    ShortcutSpec {
        id: "collection-7",
        label: "Select collection 7",
    },
    ShortcutSpec {
        id: "collection-8",
        label: "Select collection 8",
    },
    ShortcutSpec {
        id: "collection-9",
        label: "Select collection 9",
    },
    ShortcutSpec {
        id: "collection-10",
        label: "Select collection 10",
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
    Changed,
}

type KeySeqWire = (Vec<i32>,);
type MatchTypeWire = (i32,);
type ShortcutInfoWire = (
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
    if mods == 0 {
        return None;
    }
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
                if let Ok(mut inner) = self.inner.lock() {
                    if id == "switcher" {
                        inner.switcher_bindings = combos.clone();
                    }
                    inner.effective.insert(id, combos);
                }
                let _ = self.events_tx.try_send(ShortcutEvent::Changed);
            }
        }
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
                smol::block_on(mgr.run_component_listener());
            })
            .ok();
    }

    async fn run_component_listener(self) {
        let Some(conn) = self.ensure_connection().await else {
            if let Ok(mut inner) = self.inner.lock() {
                inner.component_listening = false;
            }
            return;
        };
        let Some(proxy) = self.kglobalaccel_proxy(&conn).await else {
            if let Ok(mut inner) = self.inner.lock() {
                inner.component_listening = false;
            }
            return;
        };
        let comp_path: OwnedObjectPath = match proxy.call("getComponent", &(COMPONENT_ID,)).await {
            Ok(path) => path,
            Err(_) => {
                if let Ok(mut inner) = self.inner.lock() {
                    inner.component_listening = false;
                }
                return;
            }
        };
        let Ok(comp_proxy) = zbus::Proxy::new(
            &conn,
            "org.kde.kglobalaccel",
            comp_path,
            "org.kde.kglobalaccel.Component",
        )
        .await
        else {
            if let Ok(mut inner) = self.inner.lock() {
                inner.component_listening = false;
            }
            return;
        };

        let Ok(mut stream) = comp_proxy.receive_signal("globalShortcutPressed").await else {
            if let Ok(mut inner) = self.inner.lock() {
                inner.component_listening = false;
            }
            return;
        };

        while let Some(msg) = stream.next().await {
            if let Ok((comp, action_id, _timestamp)) =
                msg.body().deserialize::<(String, String, i64)>()
                && comp == COMPONENT_ID
            {
                let _ = self.events_tx.try_send(ShortcutEvent::Triggered(action_id));
            }
        }
        if let Ok(mut inner) = self.inner.lock() {
            inner.component_listening = false;
        }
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

    pub async fn enable_async(&self, preferences: &Preferences) -> bool {
        let Some(conn) = self.ensure_connection().await else {
            if let Ok(mut inner) = self.inner.lock() {
                inner.last_error = "Could not connect to KDE global shortcuts service.".to_string();
            }
            return false;
        };
        let Some(proxy) = self.kglobalaccel_proxy(&conn).await else {
            if let Ok(mut inner) = self.inner.lock() {
                inner.last_error = "KDE global shortcuts service is unavailable.".to_string();
            }
            return false;
        };

        let defaults = default_shortcuts();
        let mut conflicts = Vec::new();
        let mut conflict_map: HashMap<String, String> = HashMap::new();
        let mut seen_internal: HashMap<i32, &str> = HashMap::new();
        let mut effective_map: HashMap<String, Vec<i32>> = HashMap::new();
        let mut switcher_bindings = Vec::new();

        for spec in SHORTCUT_SPECS {
            let action_id = action_id_vec(spec);
            if proxy
                .call::<_, _, ()>("doRegister", &(&action_id,))
                .await
                .is_err()
            {
                if let Ok(mut inner) = self.inner.lock() {
                    inner.last_error =
                        "Could not register shortcuts with KGlobalAccel.".to_string();
                }
                return false;
            }

            let default_str = defaults.get(spec.id).map(String::as_str).unwrap_or("");
            let default_keys: Vec<KeySeqWire> = parse_qt_shortcut(default_str)
                .map(|c| vec![to_wire_seq(c)])
                .unwrap_or_default();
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

            let raw = preferences
                .shortcuts
                .get(spec.id)
                .map(String::as_str)
                .unwrap_or(default_str);
            let requested = parse_qt_shortcut(raw);
            let mut active_keys: Vec<KeySeqWire> = Vec::new();

            if let Some(combo) = requested {
                if seen_internal.contains_key(&combo) {
                    let msg = format!("{} is already assigned", format_qt_shortcut(combo));
                    conflicts.push(format!("{}: {msg}", spec.label));
                    conflict_map.insert(spec.id.to_string(), msg);
                } else if let Some((owner, act)) =
                    self.check_external_conflict(&proxy, spec.id, combo).await
                {
                    let who = if act.is_empty() {
                        owner
                    } else {
                        format!("{owner} ({act})")
                    };
                    let msg = format!("Used by {who}");
                    conflicts.push(format!(
                        "{}: {} is reserved by {who}",
                        spec.label,
                        format_qt_shortcut(combo)
                    ));
                    conflict_map.insert(spec.id.to_string(), msg);
                } else {
                    seen_internal.insert(combo, spec.id);
                    active_keys.push(to_wire_seq(combo));
                }
            }

            let applied = proxy
                .call::<_, _, Vec<KeySeqWire>>(
                    "setShortcutKeys",
                    &(
                        &action_id,
                        &active_keys,
                        FLAG_SET_PRESENT | FLAG_NO_AUTOLOADING,
                    ),
                )
                .await
                .unwrap_or_default();
            let combos: Vec<i32> = applied.iter().filter_map(from_wire_seq).collect();
            if spec.id == "switcher" {
                switcher_bindings = combos.clone();
            }
            effective_map.insert(spec.id.to_string(), combos);
        }

        if let Ok(mut inner) = self.inner.lock() {
            inner.enabled = true;
            inner.effective = effective_map;
            inner.conflicts = conflict_map;
            inner.switcher_bindings = switcher_bindings;
            inner.last_error = if conflicts.is_empty() {
                String::new()
            } else {
                conflicts.join(" · ")
            };
        }
        self.ensure_component_listener();
        let _ = self.events_tx.try_send(ShortcutEvent::Changed);
        true
    }

    pub fn disable(&self) {
        smol::block_on(self.disable_async());
    }

    pub async fn disable_async(&self) {
        if let Some(conn) = self.ensure_connection().await
            && let Some(proxy) = self.kglobalaccel_proxy(&conn).await
        {
            for spec in SHORTCUT_SPECS {
                let action_id = action_id_vec(spec);
                let empty: Vec<KeySeqWire> = Vec::new();
                let _ = proxy
                    .call::<_, _, Vec<KeySeqWire>>(
                        "setShortcutKeys",
                        &(&action_id, &empty, FLAG_SET_PRESENT | FLAG_NO_AUTOLOADING),
                    )
                    .await;
                let _ = proxy
                    .call::<_, _, bool>("unregister", &(COMPONENT_ID, spec.id))
                    .await;
            }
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

        let Some(combo) = parse_qt_shortcut(&normalized) else {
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
            && let Some((owner, act)) = self.check_external_conflict(proxy, id, combo).await
        {
            if !force {
                let detail = if act.is_empty() {
                    owner.clone()
                } else {
                    format!("{owner} ({act})")
                };
                return ShortcutChangeResult {
                    ok: false,
                    id: id.to_string(),
                    key: canonical.clone(),
                    error: format!("{canonical} is currently assigned to {detail}."),
                    conflict_owner: detail,
                    can_reassign: true,
                };
            }
            if self.is_enabled() {
                self.steal_shortcut_systemwide(proxy, combo).await;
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
        let action_id = action_id_vec(spec);
        let _ = proxy.call::<_, _, ()>("doRegister", &(&action_id,)).await;
        let keys: Vec<KeySeqWire> = combo.map(|c| vec![to_wire_seq(c)]).unwrap_or_default();
        let applied = proxy
            .call::<_, _, Vec<KeySeqWire>>(
                "setShortcutKeys",
                &(&action_id, &keys, FLAG_SET_PRESENT | FLAG_NO_AUTOLOADING),
            )
            .await
            .unwrap_or_default();
        let combos: Vec<i32> = applied.iter().filter_map(from_wire_seq).collect();
        if let Ok(mut inner) = self.inner.lock() {
            if spec.id == "switcher" {
                inner.switcher_bindings = combos.clone();
            }
            inner.effective.insert(spec.id.to_string(), combos);
            inner.last_error.clear();
        }
    }

    async fn check_external_conflict(
        &self,
        proxy: &zbus::Proxy<'_>,
        self_action_id: &str,
        combo: i32,
    ) -> Option<(String, String)> {
        let seq = to_wire_seq(combo);
        let match_eq: MatchTypeWire = (0,);
        if let Ok(infos) = proxy
            .call::<_, _, Vec<ShortcutInfoWire>>("globalShortcutsByKey", &(&seq, &match_eq))
            .await
        {
            for info in infos {
                let (unique_act, friendly_act, comp_unique, comp_friendly, _, _, _, _) = info;
                if comp_unique == COMPONENT_ID && unique_act == self_action_id {
                    continue;
                }
                let owner = if comp_friendly.is_empty() {
                    comp_unique
                } else {
                    comp_friendly
                };
                let act = if friendly_act.is_empty() {
                    unique_act
                } else {
                    friendly_act
                };
                return Some((owner, act));
            }
        }
        // Fallback availability check for KDE/KWin reserved bindings not returned by globalShortcutsByKey
        if let Ok(available) = proxy
            .call::<_, _, bool>("globalShortcutAvailable", &(&seq, COMPONENT_ID))
            .await
            && !available
        {
            return Some(("KDE Plasma / KWin".to_string(), String::new()));
        }
        None
    }

    async fn steal_shortcut_systemwide(&self, proxy: &zbus::Proxy<'_>, combo: i32) {
        let seq = to_wire_seq(combo);
        let match_eq: MatchTypeWire = (0,);
        let Ok(infos) = proxy
            .call::<_, _, Vec<ShortcutInfoWire>>("globalShortcutsByKey", &(&seq, &match_eq))
            .await
        else {
            return;
        };
        for (unique_act, friendly_act, comp_unique, comp_friendly, _, _, keys, _) in infos {
            if comp_unique == COMPONENT_ID {
                continue;
            }
            let foreign_id = vec![comp_unique, unique_act, comp_friendly, friendly_act];
            let remaining: Vec<KeySeqWire> = keys
                .into_iter()
                .filter(|&k| k != 0 && k != combo)
                .map(to_wire_seq)
                .collect();
            let _ = proxy
                .call::<_, _, ()>("setForeignShortcutKeys", &(&foreign_id, &remaining))
                .await;
        }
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
