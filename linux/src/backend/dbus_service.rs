use super::model::DESKTOP_FILE_ID;
use futures_lite::StreamExt;
use std::collections::HashMap;
use std::env;
use std::ffi::CString;
use std::fs;
use std::os::fd::{AsRawFd, FromRawFd, OwnedFd};
use std::path::PathBuf;
use std::sync::{Arc, Mutex};
use std::thread;
use zbus::{ObjectPath, OwnedObjectPath, OwnedVariant, Variant, interface};

pub const BUS_NAME: &str = DESKTOP_FILE_ID;
pub const OBJECT_PATH: &str = "/DesktopCollections";

#[derive(Clone, Debug)]
pub enum ServiceEvent {
    OpenSwitcher,
    OpenSettings(String),
    EnableShortcuts(bool),
    RouteLink { url: String, token: String },
    RestoreCollection,
    Quit,
    SystemDarkChanged(bool),
    IconThemeChanged(String),
}

/// Forward CLI arguments to an already-running Desktop Collections session over D-Bus.
pub fn forward_to_existing_instance(
    open_switcher: bool,
    open_settings: bool,
    activation_token: &str,
    enable_shortcuts: Option<bool>,
    route_url: Option<&str>,
    quit: bool,
) -> Result<(), String> {
    smol::block_on(async {
        let conn = zbus::Connection::session()
            .await
            .map_err(|e| format!("Could not connect to session D-Bus: {e}"))?;
        let proxy = zbus::Proxy::new(&conn, BUS_NAME, OBJECT_PATH, BUS_NAME)
            .await
            .map_err(|e| format!("Could not reach running Desktop Collections instance: {e}"))?;

        if quit {
            proxy
                .call::<_, _, ()>("Quit", &())
                .await
                .map_err(|e| format!("Could not quit existing instance: {e}"))?;
            return Ok(());
        }
        if let Some(enabled) = enable_shortcuts {
            proxy
                .call::<_, _, ()>("EnableShortcuts", &(enabled,))
                .await
                .map_err(|e| format!("Could not update shortcuts: {e}"))?;
        }
        if let Some(url) = route_url {
            if !activation_token.is_empty() {
                let token: String = activation_token.chars().take(512).collect();
                if proxy
                    .call::<_, _, ()>("RouteLinkWithToken", &(url, token))
                    .await
                    .is_err()
                {
                    proxy
                        .call::<_, _, ()>("RouteLink", &(url,))
                        .await
                        .map_err(|e| format!("Could not forward link: {e}"))?;
                }
            } else {
                proxy
                    .call::<_, _, ()>("RouteLink", &(url,))
                    .await
                    .map_err(|e| format!("Could not forward link: {e}"))?;
            }
        }
        if open_switcher {
            proxy
                .call::<_, _, ()>("OpenSwitcher", &())
                .await
                .map_err(|e| format!("Could not open switcher: {e}"))?;
        }
        if open_settings {
            let token: String = activation_token.chars().take(512).collect();
            proxy
                .call::<_, _, ()>("OpenSettings", &(token,))
                .await
                .map_err(|e| format!("Could not open settings: {e}"))?;
        }
        Ok(())
    })
}

pub fn has_existing_instance() -> Result<bool, String> {
    smol::block_on(async {
        let conn = zbus::Connection::session()
            .await
            .map_err(|e| format!("Could not connect to session D-Bus: {e}"))?;
        let dbus = zbus::fdo::DBusProxy::new(&conn)
            .await
            .map_err(|e| format!("Could not query session D-Bus: {e}"))?;
        let name = zbus::names::BusName::try_from(BUS_NAME).map_err(|e| e.to_string())?;
        dbus.name_has_owner(name)
            .await
            .map_err(|e| format!("Could not check existing instance: {e}"))
    })
}

pub fn send_desktop_notification(body: &str) {
    let body = body.to_string();
    thread::Builder::new()
        .name("dc-notify".to_string())
        .spawn(move || {
            smol::block_on(async move {
                let Ok(conn) = zbus::Connection::session().await else {
                    return;
                };
                let Ok(proxy) = zbus::Proxy::new(
                    &conn,
                    "org.freedesktop.Notifications",
                    "/org/freedesktop/Notifications",
                    "org.freedesktop.Notifications",
                )
                .await
                else {
                    return;
                };
                let actions: Vec<String> = Vec::new();
                let hints: HashMap<String, Variant<'_>> = HashMap::new();
                let _ = proxy
                    .call::<_, _, u32>(
                        "Notify",
                        &(
                            "Desktop Collections",
                            0u32,
                            "preferences-desktop-virtual",
                            "Desktop Collections",
                            body.as_str(),
                            actions,
                            hints,
                            5000i32,
                        ),
                    )
                    .await;
            });
        })
        .ok();
}

struct DesktopCollectionsIface {
    tx: async_channel::Sender<ServiceEvent>,
}

#[interface(name = "io.github.Konermann.DesktopCollections")]
impl DesktopCollectionsIface {
    async fn open_switcher(&self) {
        let _ = self.tx.try_send(ServiceEvent::OpenSwitcher);
    }

    async fn open_settings(&self, token: String) {
        let trimmed: String = token.chars().take(512).collect();
        let _ = self.tx.try_send(ServiceEvent::OpenSettings(trimmed));
    }

    async fn enable_shortcuts(&self, enabled: bool) {
        let _ = self.tx.try_send(ServiceEvent::EnableShortcuts(enabled));
    }

    async fn route_link(&self, url: String) {
        let _ = self.tx.try_send(ServiceEvent::RouteLink {
            url,
            token: String::new(),
        });
    }

    async fn route_link_with_token(&self, url: String, token: String) {
        let trimmed: String = token.chars().take(512).collect();
        let _ = self.tx.try_send(ServiceEvent::RouteLink {
            url,
            token: trimmed,
        });
    }

    async fn quit(&self) {
        let _ = self.tx.try_send(ServiceEvent::Quit);
    }
}

struct StatusNotifierItemIface {
    tx: async_channel::Sender<ServiceEvent>,
    pending_token: Arc<Mutex<String>>,
}

#[interface(name = "org.kde.StatusNotifierItem")]
impl StatusNotifierItemIface {
    #[zbus(property)]
    fn category(&self) -> &'static str {
        "ApplicationStatus"
    }

    #[zbus(property)]
    fn id(&self) -> &'static str {
        "desktop-collections"
    }

    #[zbus(property)]
    fn title(&self) -> &'static str {
        "Desktop Collections"
    }

    #[zbus(property)]
    fn status(&self) -> &'static str {
        "Active"
    }

    #[zbus(property)]
    fn window_id(&self) -> i32 {
        0
    }

    #[zbus(property)]
    fn icon_name(&self) -> &'static str {
        "preferences-desktop-virtual"
    }

    #[zbus(property)]
    fn icon_theme_path(&self) -> &'static str {
        ""
    }

    #[zbus(property)]
    fn item_is_menu(&self) -> bool {
        false
    }

    #[zbus(property)]
    fn menu(&self) -> OwnedObjectPath {
        ObjectPath::try_from("/MenuBar").unwrap().into()
    }

    #[zbus(property)]
    fn tool_tip(&self) -> (String, Vec<(i32, i32, Vec<u8>)>, String, String) {
        (
            "preferences-desktop-virtual".to_string(),
            Vec::new(),
            "Desktop Collections".to_string(),
            String::new(),
        )
    }

    async fn activate(&self, _x: i32, _y: i32) {
        let token = self
            .pending_token
            .lock()
            .map(|mut t| std::mem::take(&mut *t))
            .unwrap_or_default();
        let _ = self.tx.try_send(ServiceEvent::OpenSettings(token));
    }

    async fn secondary_activate(&self, _x: i32, _y: i32) {}

    async fn context_menu(&self, _x: i32, _y: i32) {}

    async fn scroll(&self, _delta: i32, _orientation: String) {}

    async fn provide_xdg_activation_token(&self, token: String) {
        if let Ok(mut slot) = self.pending_token.lock() {
            *slot = token.chars().take(512).collect();
        }
    }
}

struct DBusMenuIface {
    tx: async_channel::Sender<ServiceEvent>,
}

type MenuItemTuple = (i32, HashMap<String, OwnedVariant>, Vec<OwnedVariant>);

fn menu_props(label: &str) -> HashMap<String, OwnedVariant> {
    let mut map = HashMap::new();
    if let Ok(v) = OwnedVariant::try_from(Variant::from(label.to_string())) {
        map.insert("label".to_string(), v);
    }
    if let Ok(v) = OwnedVariant::try_from(Variant::from(true)) {
        map.insert("enabled".to_string(), v);
    }
    if let Ok(v) = OwnedVariant::try_from(Variant::from(true)) {
        map.insert("visible".to_string(), v);
    }
    map
}

fn separator_props() -> HashMap<String, OwnedVariant> {
    let mut map = HashMap::new();
    if let Ok(v) = OwnedVariant::try_from(Variant::from("separator".to_string())) {
        map.insert("type".to_string(), v);
    }
    if let Ok(v) = OwnedVariant::try_from(Variant::from(true)) {
        map.insert("visible".to_string(), v);
    }
    map
}

fn child_menu_value(id: i32, props: HashMap<String, OwnedVariant>) -> Option<OwnedVariant> {
    let item: MenuItemTuple = (id, props, Vec::new());
    OwnedVariant::try_from(Variant::from(item)).ok()
}

#[interface(name = "com.canonical.dbusmenu")]
impl DBusMenuIface {
    #[zbus(property)]
    fn version(&self) -> u32 {
        3
    }

    #[zbus(property)]
    fn status(&self) -> &'static str {
        "normal"
    }

    #[zbus(property)]
    fn text_direction(&self) -> &'static str {
        "ltr"
    }

    async fn get_layout(
        &self,
        parent_id: i32,
        _recursion_depth: i32,
        _property_names: Vec<String>,
    ) -> (u32, MenuItemTuple) {
        if parent_id != 0 {
            return (1, (parent_id, HashMap::new(), Vec::new()));
        }
        let mut root_props = HashMap::new();
        if let Ok(v) = OwnedVariant::try_from(Variant::from("submenu".to_string())) {
            root_props.insert("children-display".to_string(), v);
        }
        let children: Vec<OwnedVariant> = [
            child_menu_value(1, menu_props("Open switcher")),
            child_menu_value(2, menu_props("Settings")),
            child_menu_value(3, menu_props("Restore collection")),
            child_menu_value(4, separator_props()),
            child_menu_value(5, menu_props("Quit")),
        ]
        .into_iter()
        .flatten()
        .collect();
        (1, (0, root_props, children))
    }

    async fn get_group_properties(
        &self,
        ids: Vec<i32>,
        _property_names: Vec<String>,
    ) -> Vec<(i32, HashMap<String, OwnedVariant>)> {
        ids.into_iter()
            .filter_map(|id| {
                let props = match id {
                    1 => menu_props("Open switcher"),
                    2 => menu_props("Settings"),
                    3 => menu_props("Restore collection"),
                    4 => separator_props(),
                    5 => menu_props("Quit"),
                    _ => return None,
                };
                Some((id, props))
            })
            .collect()
    }

    async fn get_property(&self, id: i32, name: String) -> OwnedVariant {
        let props = match id {
            1 => menu_props("Open switcher"),
            2 => menu_props("Settings"),
            3 => menu_props("Restore collection"),
            4 => separator_props(),
            5 => menu_props("Quit"),
            _ => HashMap::new(),
        };
        props
            .get(&name)
            .cloned()
            .unwrap_or_else(|| OwnedVariant::try_from(Variant::from(String::new())).unwrap())
    }

    async fn event(&self, id: i32, event_id: String, _data: Variant<'_>, _timestamp: u32) {
        if event_id != "clicked" {
            return;
        }
        match id {
            1 => {
                let _ = self.tx.try_send(ServiceEvent::OpenSwitcher);
            }
            2 => {
                let _ = self.tx.try_send(ServiceEvent::OpenSettings(String::new()));
            }
            3 => {
                let _ = self.tx.try_send(ServiceEvent::RestoreCollection);
            }
            5 => {
                let _ = self.tx.try_send(ServiceEvent::Quit);
            }
            _ => {}
        }
    }

    async fn about_to_show(&self, _id: i32) -> bool {
        false
    }
}

pub enum Acquisition {
    Primary(ServiceGuard),
    AlreadyRunning,
}

pub struct ServiceGuard {
    shutdown_tx: async_channel::Sender<()>,
    worker: Option<thread::JoinHandle<()>>,
}

impl ServiceGuard {
    pub fn stop(&self) {
        let _ = self.shutdown_tx.try_send(());
    }
}

impl Drop for ServiceGuard {
    fn drop(&mut self) {
        self.stop();
        if let Some(worker) = self.worker.take() {
            let _ = worker.join();
        }
    }
}

/// Claim single-instance D-Bus service name, start SNI tray + DBusMenu, and monitor live Plasma theme/icons.
pub fn start_session_service(
    tx: async_channel::Sender<ServiceEvent>,
) -> Result<Acquisition, String> {
    let (ready_tx, ready_rx) = std::sync::mpsc::channel::<Result<bool, String>>();
    let (shutdown_tx, shutdown_rx) = async_channel::bounded::<()>(1);

    let theme_tx = tx.clone();
    thread::Builder::new()
        .name("dc-kdeglobals".to_string())
        .spawn(move || watch_kdeglobals(theme_tx))
        .ok();

    let worker = thread::Builder::new()
        .name("dc-dbus-service".to_string())
        .spawn(move || {
            smol::block_on(async move {
                let conn = match zbus::Connection::session().await {
                    Ok(c) => c,
                    Err(err) => {
                        let _ = ready_tx.send(Err(format!(
                            "Desktop Collections requires a session D-Bus: {err}"
                        )));
                        return;
                    }
                };

                // Try claiming single-instance bus name without replacing existing owner
                let dbus = match zbus::fdo::DBusProxy::new(&conn).await {
                    Ok(p) => p,
                    Err(err) => {
                        let _ = ready_tx.send(Err(format!("D-Bus error: {err}")));
                        return;
                    }
                };
                let bus_name = match zbus::names::WellKnownName::try_from(BUS_NAME) {
                    Ok(n) => n,
                    Err(err) => {
                        let _ = ready_tx.send(Err(err.to_string()));
                        return;
                    }
                };
                let flags = zbus::fdo::RequestNameFlags::DO_NOT_QUEUE;
                match dbus.request_name(bus_name, flags).await {
                    Ok(zbus::fdo::RequestNameReply::PrimaryOwner) => {}
                    Ok(_) => {
                        let _ = ready_tx.send(Ok(false));
                        return;
                    }
                    Err(err) => {
                        let _ = ready_tx.send(Err(format!("Failed to claim D-Bus name: {err}")));
                        return;
                    }
                }

                let main_iface = DesktopCollectionsIface { tx: tx.clone() };
                let sni_iface = StatusNotifierItemIface {
                    tx: tx.clone(),
                    pending_token: Arc::new(Mutex::new(String::new())),
                };
                let menu_iface = DBusMenuIface { tx: tx.clone() };

                if let Err(err) = conn.object_server().at(OBJECT_PATH, main_iface).await {
                    let _ = ready_tx.send(Err(format!("Failed to register D-Bus object: {err}")));
                    return;
                }
                let _ = conn
                    .object_server()
                    .at("/StatusNotifierItem", sni_iface)
                    .await;
                let _ = conn.object_server().at("/MenuBar", menu_iface).await;

                // Register with KDE StatusNotifierWatcher (best effort; re-registers on plasmashell restart)
                register_sni(&conn).await;

                let _ = ready_tx.send(Ok(true));

                // Monitor StatusNotifierWatcher owner changes + portal color-scheme changes until shutdown
                let sni_watch = watch_sni_watcher(conn.clone());
                let portal_watch = watch_portal_color_scheme(conn.clone(), tx.clone());
                let wait_shutdown = async {
                    let _ = shutdown_rx.recv().await;
                };
                futures_lite::future::or(wait_shutdown, async {
                    futures_lite::future::zip(sni_watch, portal_watch).await;
                })
                .await;
            });
        })
        .map_err(|e| format!("Failed to spawn D-Bus service thread: {e}"))?;

    match ready_rx
        .recv()
        .map_err(|_| "D-Bus service thread exited unexpectedly.".to_string())??
    {
        true => Ok(Acquisition::Primary(ServiceGuard {
            shutdown_tx,
            worker: Some(worker),
        })),
        false => {
            let _ = worker.join();
            Ok(Acquisition::AlreadyRunning)
        }
    }
}

async fn register_sni(conn: &zbus::Connection) {
    if let Ok(watcher) = zbus::Proxy::new(
        conn,
        "org.kde.StatusNotifierWatcher",
        "/StatusNotifierWatcher",
        "org.kde.StatusNotifierWatcher",
    )
    .await
    {
        let _ = watcher
            .call::<_, _, ()>("RegisterStatusNotifierItem", &("/StatusNotifierItem",))
            .await;
    }
}

async fn watch_sni_watcher(conn: zbus::Connection) {
    let Ok(dbus) = zbus::fdo::DBusProxy::new(&conn).await else {
        return;
    };
    let Ok(mut stream) = dbus.receive_name_owner_changed().await else {
        return;
    };
    while let Some(signal) = stream.next().await {
        if let Ok(args) = signal.args()
            && args.name().as_str() == "org.kde.StatusNotifierWatcher"
            && args.new_owner().is_some()
        {
            register_sni(&conn).await;
        }
    }
}

async fn watch_portal_color_scheme(
    conn: zbus::Connection,
    tx: async_channel::Sender<ServiceEvent>,
) {
    let Ok(portal) = zbus::Proxy::new(
        &conn,
        "org.freedesktop.portal.Desktop",
        "/org/freedesktop/portal/desktop",
        "org.freedesktop.portal.Settings",
    )
    .await
    else {
        return;
    };

    if let Ok(val) = portal
        .call::<_, _, OwnedVariant>("ReadOne", &("org.freedesktop.appearance", "color-scheme"))
        .await
        && let Some(dark) = decode_portal_color_scheme(&val)
    {
        let _ = tx.try_send(ServiceEvent::SystemDarkChanged(dark));
    }

    let Ok(mut stream) = portal.receive_signal("SettingChanged").await else {
        return;
    };
    while let Some(msg) = stream.next().await {
        if let Ok((ns, key, val)) = msg.body().deserialize::<(String, String, OwnedVariant)>()
            && ns == "org.freedesktop.appearance"
            && key == "color-scheme"
            && let Some(dark) = decode_portal_color_scheme(&val)
        {
            let _ = tx.try_send(ServiceEvent::SystemDarkChanged(dark));
        }
    }
}

fn decode_portal_color_scheme(value: &OwnedVariant) -> Option<bool> {
    let v: &Variant<'_> = value;
    let raw = match v {
        Variant::U32(n) => Some(*n),
        Variant::Variant(inner) => match inner.as_ref() {
            Variant::U32(n) => Some(*n),
            _ => None,
        },
        _ => None,
    };
    match raw {
        Some(1) => Some(true),
        Some(2) => Some(false),
        _ => None,
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct KdeThemeInfo {
    pub icon_theme: String,
    pub dark: Option<bool>,
}

pub fn read_kdeglobals_theme() -> KdeThemeInfo {
    let mut paths = Vec::new();
    if let Ok(xdg) = env::var("XDG_CONFIG_HOME")
        && !xdg.is_empty()
    {
        paths.push(PathBuf::from(xdg).join("kdeglobals"));
    } else if let Ok(home) = env::var("HOME")
        && !home.is_empty()
    {
        paths.push(PathBuf::from(home).join(".config/kdeglobals"));
    }
    paths.push(PathBuf::from("/etc/xdg/kdeglobals"));

    let mut icon_theme = String::new();
    let mut dark = None;
    for path in paths {
        if let Ok(text) = fs::read_to_string(&path) {
            let parsed = parse_kdeglobals(&text);
            if icon_theme.is_empty() && !parsed.icon_theme.is_empty() {
                icon_theme = parsed.icon_theme;
            }
            if dark.is_none() {
                dark = parsed.dark;
            }
        }
    }
    if icon_theme.is_empty() {
        icon_theme = "breeze".to_string();
    }
    KdeThemeInfo { icon_theme, dark }
}

pub fn parse_kdeglobals(text: &str) -> KdeThemeInfo {
    let mut section = String::new();
    let mut icon_theme = String::new();
    let mut dark = None;
    for raw in text.lines() {
        let line = raw.trim();
        if line.is_empty() || line.starts_with('#') {
            continue;
        }
        if line.starts_with('[') && line.ends_with(']') {
            section = line[1..line.len() - 1].to_string();
            continue;
        }
        let Some((key, val)) = line.split_once('=') else {
            continue;
        };
        let key = key.trim();
        let val = val.trim();
        if section == "Icons" && key == "Theme" && !val.is_empty() {
            icon_theme = val.to_string();
        } else if section == "Colors:Window" && key == "BackgroundNormal" {
            let rgb: Vec<u8> = val
                .split(',')
                .filter_map(|p| p.trim().parse::<u8>().ok())
                .collect();
            if rgb.len() >= 3 {
                // Standard lightness check matching Qt QColor::lightness() < 128
                let max = rgb[0].max(rgb[1]).max(rgb[2]) as u16;
                let min = rgb[0].min(rgb[1]).min(rgb[2]) as u16;
                let lightness = (max + min) / 2;
                dark = Some(lightness < 128);
            }
        }
    }
    KdeThemeInfo { icon_theme, dark }
}

fn watch_kdeglobals(tx: async_channel::Sender<ServiceEvent>) {
    let mut last = read_kdeglobals_theme();
    let _ = tx.try_send(ServiceEvent::IconThemeChanged(last.icon_theme.clone()));
    if let Some(dark) = last.dark {
        let _ = tx.try_send(ServiceEvent::SystemDarkChanged(dark));
    }

    let raw_fd = unsafe { libc::inotify_init1(libc::IN_NONBLOCK | libc::IN_CLOEXEC) };
    if raw_fd < 0 {
        return;
    }
    let fd = unsafe { OwnedFd::from_raw_fd(raw_fd) };
    let config_root = env::var("XDG_CONFIG_HOME")
        .ok()
        .filter(|v| !v.is_empty())
        .map(PathBuf::from)
        .or_else(|| {
            env::var("HOME")
                .ok()
                .map(|h| PathBuf::from(h).join(".config"))
        });
    if let Some(dir) = config_root
        && let Ok(c_dir) = CString::new(dir.as_os_str().as_encoded_bytes())
    {
        unsafe {
            libc::inotify_add_watch(
                fd.as_raw_fd(),
                c_dir.as_ptr(),
                libc::IN_CLOSE_WRITE | libc::IN_MOVED_TO | libc::IN_CREATE | libc::IN_MODIFY,
            );
        }
    }

    let mut buf = [0u8; 2048];
    loop {
        let mut pfd = libc::pollfd {
            fd: fd.as_raw_fd(),
            events: libc::POLLIN,
            revents: 0,
        };
        let rc = unsafe { libc::poll(&mut pfd, 1, 2000) };
        if tx.is_closed() {
            break;
        }
        if rc > 0 && (pfd.revents & libc::POLLIN) != 0 {
            loop {
                let n = unsafe { libc::read(fd.as_raw_fd(), buf.as_mut_ptr().cast(), buf.len()) };
                if n <= 0 {
                    break;
                }
            }
            let current = read_kdeglobals_theme();
            if current.icon_theme != last.icon_theme {
                let _ = tx.try_send(ServiceEvent::IconThemeChanged(current.icon_theme.clone()));
            }
            if current.dark != last.dark
                && let Some(dark) = current.dark
            {
                let _ = tx.try_send(ServiceEvent::SystemDarkChanged(dark));
            }
            last = current;
        }
    }
}
