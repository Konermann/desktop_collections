use super::inotify::{self, Inotify};
use super::model::{DESKTOP_FILE_ID, Desktop, Rect, WindowInfo, Workspace};
use super::plasma_protocols::output_device_v2::{
    kde_output_device_mode_v2, kde_output_device_registry_v2, kde_output_device_v2,
};
use super::plasma_protocols::virtual_desktop::{
    org_kde_plasma_virtual_desktop, org_kde_plasma_virtual_desktop_management,
};
use super::plasma_protocols::window_management::{
    org_kde_plasma_stacking_order, org_kde_plasma_window, org_kde_plasma_window_management,
};
use super::plasma_protocols::{
    STATE_ACTIVE, STATE_MINIMIZED, STATE_ON_ALL_DESKTOPS, STATE_SKIPSWITCHER, STATE_SKIPTASKBAR,
    STATE_VIRTUAL_DESKTOP_CHANGEABLE,
};
use super::preferences::xdg_home;
use futures_lite::StreamExt;
use std::collections::{HashMap, HashSet};
use std::ffi::CString;
use std::fs;
use std::os::fd::{AsFd, AsRawFd, FromRawFd, OwnedFd, RawFd};
use std::sync::mpsc;
use std::thread;
use std::time::Duration;
use wayland_client::backend::ObjectId;
use wayland_client::protocol::{
    wl_buffer, wl_callback, wl_compositor, wl_output, wl_pointer, wl_registry, wl_seat, wl_shm,
    wl_shm_pool, wl_surface,
};
use wayland_client::{Connection, Dispatch, EventQueue, Proxy, QueueHandle, WEnum, delegate_noop};
use wayland_protocols::wp::viewporter::client::{wp_viewport, wp_viewporter};
use wayland_protocols::xdg::xdg_output::zv1::client::{zxdg_output_manager_v1, zxdg_output_v1};
use wayland_protocols_plasma::output_order::v1::client::kde_output_order_v1;
use wayland_protocols_plasma::primary_output::v1::client::kde_primary_output_v1;
use wayland_protocols_wlr::layer_shell::v1::client::{zwlr_layer_shell_v1, zwlr_layer_surface_v1};

/// KWin decides once per connection whether this app may see the windows. Right after an installation, it
/// may not have read the desktop file yet that asks for them.
const CONNECTION_ATTEMPTS: u32 = 3;
const CONNECTION_DELAY: Duration = Duration::from_secs(2);

/// First version of `kde_output_device_v2` in which KWin lists all screens in one place.
const OUTPUT_DEVICE_REGISTRY_SINCE: u32 = 21;

#[derive(Clone, Debug, Default, PartialEq)]
pub struct ScreenInfo {
    pub name: String,
    pub model: String,
    pub geometry: Rect,
    pub scale: f64,
}

impl ScreenInfo {
    /// Whether this is the display of a laptop.
    pub fn is_built_in(&self) -> bool {
        ["eDP", "LVDS", "DSI"]
            .iter()
            .any(|connector| self.name.starts_with(connector))
    }

    /// What people call this display. The connector tells two of the same model apart.
    pub fn label(&self, screens: &[Self]) -> String {
        let model = if self.is_built_in() {
            "Built-in Display"
        } else {
            self.model.trim()
        };
        if model.is_empty() || model.starts_with("0x") {
            return self.name.clone();
        }
        let same = |other: &&Self| {
            other.is_built_in() == self.is_built_in()
                && (self.is_built_in() || other.model == self.model)
        };
        if screens.iter().filter(same).count() > 1 {
            format!("{model} ({})", self.name)
        } else {
            model.to_string()
        }
    }
}

#[derive(Clone, Debug, Default)]
pub struct KWinSnapshot {
    pub connected: bool,
    pub ready: bool,
    pub locked: bool,
    pub workspace: Workspace,
    pub windows: HashMap<String, WindowInfo>,
    pub screens: Vec<ScreenInfo>,
    pub primary_screen: String,
    /// The screen of the window with the keyboard focus, even if the switcher leaves this window out.
    pub active_screen: String,
    pub settings_pids: Vec<u32>,
    pub desktop_protocol_version: u32,
}

impl KWinSnapshot {
    pub fn active_window(&self) -> Option<&WindowInfo> {
        self.windows.values().find(|w| w.active)
    }

    pub fn screen(&self, name: &str) -> Option<&ScreenInfo> {
        self.screens.iter().find(|s| s.name == name)
    }

    pub fn ordered_screen_names(&self) -> Vec<String> {
        self.screens.iter().map(|s| s.name.clone()).collect()
    }
}

/// The desktop that each connected screen shows. KWin reports this per screen since version 4 of its
/// protocol (Plasma 6.7). Before that, one desktop is active on all screens.
pub fn visible_desktops_by_screen(
    screens: &[ScreenInfo],
    reported: &HashMap<String, String>,
    shared_desktop: &str,
    protocol_version: u32,
) -> HashMap<String, String> {
    screens
        .iter()
        .filter_map(|screen| {
            let desktop = if protocol_version >= 4 {
                reported.get(&screen.name)?.as_str()
            } else {
                shared_desktop
            };
            (!desktop.is_empty()).then(|| (screen.name.clone(), desktop.to_string()))
        })
        .collect()
}

#[derive(Debug)]
enum KWinCommand {
    FocusWindow(String),
    FocusSettingsWindow(u32),
    MoveWindow {
        id: String,
        desktop: String,
    },
    PinWindow(String),
    ApplyDesktops(HashMap<String, String>),
    CreateDesktop {
        name: String,
        position: u32,
    },
    RemoveDesktop(String),
    SetClickShields(Vec<String>),
    ClearClickShields,
    RefreshConfig,
    ActivityChanged(String),
    /// `None` means that nobody could tell.
    LockChanged(Option<bool>),
    Shutdown,
}

#[derive(Clone)]
pub struct KWinHandle {
    tx: mpsc::Sender<KWinCommand>,
    wake_fd: RawFd,
}

impl KWinHandle {
    fn send(&self, cmd: KWinCommand) {
        let _ = self.tx.send(cmd);
        let byte = [1u8];
        unsafe {
            let _ = libc::write(self.wake_fd, byte.as_ptr().cast(), 1);
        }
    }

    pub fn focus_window(&self, id: String) {
        self.send(KWinCommand::FocusWindow(id));
    }

    pub fn focus_settings_window(&self, pid: u32) {
        self.send(KWinCommand::FocusSettingsWindow(pid));
    }

    pub fn move_window(&self, id: String, desktop: String) {
        self.send(KWinCommand::MoveWindow { id, desktop });
    }

    pub fn pin_window(&self, id: String) {
        self.send(KWinCommand::PinWindow(id));
    }

    pub fn apply_desktops(&self, targets: HashMap<String, String>) {
        self.send(KWinCommand::ApplyDesktops(targets));
    }

    pub fn create_desktop(&self, name: String, position: u32) {
        self.send(KWinCommand::CreateDesktop { name, position });
    }

    pub fn remove_desktop(&self, id: String) {
        self.send(KWinCommand::RemoveDesktop(id));
    }

    pub fn set_click_shields(&self, outputs: Vec<String>) {
        self.send(KWinCommand::SetClickShields(outputs));
    }

    pub fn clear_click_shields(&self) {
        self.send(KWinCommand::ClearClickShields);
    }

    pub fn refresh_config(&self) {
        self.send(KWinCommand::RefreshConfig);
    }

    pub fn shutdown(&self) {
        self.send(KWinCommand::Shutdown);
    }
}

/// Where the KWin thread reports. `snapshots` holds one entry, and a newer one replaces it.
#[derive(Clone)]
pub struct KWinReports {
    pub snapshots: async_channel::Sender<Box<KWinSnapshot>>,
    pub shield_clicks: async_channel::Sender<()>,
}

impl KWinReports {
    fn disconnected(&self) {
        let _ = self.snapshots.force_send(Box::new(KWinSnapshot::default()));
    }
}

pub fn spawn_kwin(reports: KWinReports) -> Result<KWinHandle, String> {
    let mut fds = [0i32; 2];
    if unsafe { libc::pipe2(fds.as_mut_ptr(), libc::O_NONBLOCK | libc::O_CLOEXEC) } != 0 {
        return Err("Failed to create KWin wakeup pipe.".to_string());
    }
    let wake_read = unsafe { OwnedFd::from_raw_fd(fds[0]) };
    let wake_write = unsafe { OwnedFd::from_raw_fd(fds[1]) };
    let wake_raw = wake_write.as_raw_fd();

    let (cmd_tx, cmd_rx) = mpsc::channel();
    let handle = KWinHandle {
        tx: cmd_tx,
        wake_fd: wake_raw,
    };

    // Spawn D-Bus monitors for KDE ActivityManager and ScreenSaver (fail-closed)
    let dbus_handle = handle.clone();
    thread::Builder::new()
        .name("dc-kwin-dbus".to_string())
        .spawn(move || {
            smol::block_on(run_kwin_dbus_monitors(dbus_handle));
        })
        .ok();

    let conn = Connection::connect_to_env()
        .map_err(|err| format!("Could not connect to Wayland display: {err}"))?;

    thread::Builder::new()
        .name("dc-kwin-wl".to_string())
        .spawn(move || {
            let _keep_write_fd = wake_write;
            run_wayland_loop(conn, wake_read, cmd_rx, reports);
        })
        .map_err(|err| format!("Could not spawn KWin Wayland thread: {err}"))?;

    Ok(handle)
}

async fn run_kwin_dbus_monitors(handle: KWinHandle) {
    let Ok(conn) = zbus::Connection::session().await else {
        return;
    };

    let report_lock = |locked| handle.send(KWinCommand::LockChanged(locked));
    let lock_task = async {
        let Ok(proxy) = zbus::Proxy::new(
            &conn,
            "org.freedesktop.ScreenSaver",
            "/ScreenSaver",
            "org.freedesktop.ScreenSaver",
        )
        .await
        else {
            return;
        };

        // Subscribe first, so that no change is missed while the first answer is pending.
        let changes = proxy.receive_signal("ActiveChanged").await;
        // Ask until somebody answers: a slow login must not block the switcher.
        loop {
            let locked = screen_locked(&proxy).await;
            report_lock(locked);
            if locked.is_some() {
                break;
            }
            smol::Timer::after(Duration::from_secs(2)).await;
        }
        if let Ok(mut changes) = changes {
            while let Some(message) = changes.next().await {
                if let Ok(locked) = message.body().deserialize::<bool>() {
                    report_lock(Some(locked));
                }
            }
        }
    };

    // Query initial KDE ActivityManager state
    let activity_task = async {
        let proxy = match zbus::Proxy::new(
            &conn,
            "org.kde.ActivityManager",
            "/ActivityManager/Activities",
            "org.kde.ActivityManager.Activities",
        )
        .await
        {
            Ok(p) => p,
            Err(_) => return,
        };
        let call = proxy.call::<_, _, String>("CurrentActivity", &());
        let timeout = async {
            smol::Timer::after(Duration::from_millis(1500)).await;
            Err(zbus::Error::Failure("timeout".to_string()))
        };
        if let Ok(activity) = futures_lite::future::or(call, timeout).await {
            handle.send(KWinCommand::ActivityChanged(activity));
        }
        if let Ok(mut stream) = proxy.receive_signal("CurrentActivityChanged").await {
            while let Some(msg) = stream.next().await {
                if let Ok(activity) = msg.body().deserialize::<String>() {
                    handle.send(KWinCommand::ActivityChanged(activity));
                }
            }
        }
    };

    futures_lite::future::zip(lock_task, activity_task).await;
}

/// Ask whether the screen is locked. `None` means there was no usable answer in time.
async fn screen_locked(proxy: &zbus::Proxy<'_>) -> Option<bool> {
    let call = proxy.call::<_, _, bool>("GetActive", &());
    let timeout = async {
        smol::Timer::after(Duration::from_millis(1500)).await;
        Err(zbus::Error::Failure("timeout".to_string()))
    };
    match futures_lite::future::or(call, timeout).await {
        Ok(locked) => Some(locked),
        // No screen locker is running, so nothing can be locked.
        Err(zbus::Error::FDO(error))
            if matches!(error.as_ref(), zbus::fdo::Error::ServiceUnknown(_)) =>
        {
            Some(false)
        }
        Err(zbus::Error::MethodError(name, _, _))
            if name.as_str() == "org.freedesktop.DBus.Error.ServiceUnknown" =>
        {
            Some(false)
        }
        Err(_) => None,
    }
}

struct TrackedWindow {
    proxy: org_kde_plasma_window::OrgKdePlasmaWindow,
    info: WindowInfo,
    skip: bool,
    initial: bool,
    mapped: bool,
    removed: bool,
}

impl TrackedWindow {
    fn ready(&self) -> bool {
        self.initial && self.mapped && !self.removed
    }
}

struct TrackedDesktop {
    proxy: org_kde_plasma_virtual_desktop::OrgKdePlasmaVirtualDesktop,
    info: Desktop,
    initial: bool,
    removed: bool,
}

struct TrackedWlOutput {
    global_name: u32,
    proxy: wl_output::WlOutput,
    xdg_output: Option<zxdg_output_v1::ZxdgOutputV1>,
    name: String,
    geometry: Rect,
    integer_scale: i32,
    pending_pos: Option<(i32, i32)>,
    pending_size: Option<(i32, i32)>,
}

struct TrackedOutputDevice {
    proxy: kde_output_device_v2::KdeOutputDeviceV2,
    /// Only for screens that KWin announces one by one.
    global_name: Option<u32>,
    name: String,
    model: String,
    scale: f64,
    removed: bool,
}

impl TrackedOutputDevice {
    fn new(proxy: kde_output_device_v2::KdeOutputDeviceV2, global_name: Option<u32>) -> Self {
        Self {
            proxy,
            global_name,
            name: String::new(),
            model: String::new(),
            scale: 1.0,
            removed: false,
        }
    }
}

struct ClickShield {
    surface: wl_surface::WlSurface,
    viewport: Option<wp_viewport::WpViewport>,
    layer_surface: zwlr_layer_surface_v1::ZwlrLayerSurfaceV1,
    configured: bool,
}

struct WaylandState {
    qh: QueueHandle<Self>,
    reports: KWinReports,

    // Globals
    window_manager: Option<org_kde_plasma_window_management::OrgKdePlasmaWindowManagement>,
    window_global: u32,
    desktop_manager:
        Option<org_kde_plasma_virtual_desktop_management::OrgKdePlasmaVirtualDesktopManagement>,
    desktop_global: u32,
    output_device_registry: Option<kde_output_device_registry_v2::KdeOutputDeviceRegistryV2>,
    output_device_registry_global: u32,
    xdg_output_manager: Option<zxdg_output_manager_v1::ZxdgOutputManagerV1>,
    output_order_global: Option<kde_output_order_v1::KdeOutputOrderV1>,
    primary_output_global: Option<kde_primary_output_v1::KdePrimaryOutputV1>,
    compositor: Option<wl_compositor::WlCompositor>,
    shm: Option<wl_shm::WlShm>,
    viewporter: Option<wp_viewporter::WpViewporter>,
    layer_shell: Option<zwlr_layer_shell_v1::ZwlrLayerShellV1>,
    seat: Option<wl_seat::WlSeat>,
    pointer: Option<wl_pointer::WlPointer>,

    // Tracked state
    windows: HashMap<String, TrackedWindow>,
    desktops: HashMap<String, TrackedDesktop>,
    wl_outputs: HashMap<ObjectId, TrackedWlOutput>,
    output_devices: HashMap<ObjectId, TrackedOutputDevice>,
    output_order: Vec<String>,
    pending_output_order: Vec<String>,
    primary_output: String,

    /// As last reported by KWin. Unplugged screens stay in here, in case they come back.
    reported_desktops: HashMap<String, String>,
    legacy_desktop: String,
    activity: String,
    /// `None` until somebody can tell. Then the app is not ready and counts as locked.
    locked: Option<bool>,
    independent_kwinrc: bool,
    connected: bool,
    focus_counter: u64,

    // Click shields
    shield_pool: Option<(wl_shm_pool::WlShmPool, wl_buffer::WlBuffer, OwnedFd)>,
    shields: Vec<ClickShield>,
    pointer_surface: Option<ObjectId>,

    dirty: bool,
}

impl WaylandState {
    fn new(qh: QueueHandle<Self>, reports: KWinReports) -> Self {
        Self {
            qh,
            reports,
            window_manager: None,
            window_global: 0,
            desktop_manager: None,
            desktop_global: 0,
            output_device_registry: None,
            output_device_registry_global: 0,
            xdg_output_manager: None,
            output_order_global: None,
            primary_output_global: None,
            compositor: None,
            shm: None,
            viewporter: None,
            layer_shell: None,
            seat: None,
            pointer: None,
            windows: HashMap::new(),
            desktops: HashMap::new(),
            wl_outputs: HashMap::new(),
            output_devices: HashMap::new(),
            output_order: Vec::new(),
            pending_output_order: Vec::new(),
            primary_output: String::new(),
            reported_desktops: HashMap::new(),
            legacy_desktop: String::new(),
            activity: String::new(),
            locked: None,
            independent_kwinrc: read_kwinrc_per_output_desktops(),
            connected: true,
            focus_counter: 0,
            shield_pool: None,
            shields: Vec::new(),
            pointer_surface: None,
            dirty: true,
        }
    }

    fn desktop_protocol_version(&self) -> u32 {
        self.desktop_manager
            .as_ref()
            .map(Proxy::version)
            .unwrap_or(0)
    }

    fn visible_desktops(&self, screens: &[ScreenInfo]) -> HashMap<String, String> {
        visible_desktops_by_screen(
            screens,
            &self.reported_desktops,
            &self.legacy_desktop,
            self.desktop_protocol_version(),
        )
    }

    fn ordered_screens(&self) -> Vec<ScreenInfo> {
        let mut by_name: HashMap<String, ScreenInfo> = HashMap::new();
        let devices: HashMap<&str, &TrackedOutputDevice> = self
            .output_devices
            .values()
            .filter(|device| !device.removed && !device.name.is_empty())
            .map(|device| (device.name.as_str(), device))
            .collect();
        for output in self.wl_outputs.values() {
            if output.name.is_empty() {
                continue;
            }
            let device = devices.get(output.name.as_str());
            let scale = device
                .map(|device| device.scale)
                .filter(|scale| *scale > 0.0)
                .unwrap_or_else(|| output.integer_scale.max(1) as f64);
            by_name.insert(
                output.name.clone(),
                ScreenInfo {
                    name: output.name.clone(),
                    model: device.map_or_else(String::new, |device| device.model.clone()),
                    geometry: output.geometry.clone(),
                    scale,
                },
            );
        }

        let mut ordered = Vec::new();
        let mut used = HashSet::new();
        for name in &self.output_order {
            if let Some(info) = by_name.get(name)
                && used.insert(name.clone())
            {
                ordered.push(info.clone());
            }
        }
        let mut remaining: Vec<ScreenInfo> = by_name
            .into_values()
            .filter(|s| !used.contains(&s.name))
            .collect();
        remaining.sort_by(|a, b| a.name.cmp(&b.name));
        ordered.extend(remaining);
        ordered
    }

    fn window_output(rect: &Rect, screens: &[ScreenInfo]) -> String {
        if rect.is_empty() {
            return String::new();
        }
        let (cx, cy) = rect.center();
        for screen in screens {
            if screen.geometry.contains_point(cx, cy) {
                return screen.name.clone();
            }
        }
        let mut best_name = String::new();
        let mut best_area = 0i64;
        for screen in screens {
            let area = rect.intersection_area(&screen.geometry);
            if area > best_area {
                best_area = area;
                best_name = screen.name.clone();
            }
        }
        best_name
    }

    fn cleanup_and_snapshot(&mut self) -> KWinSnapshot {
        // Reap removed windows, desktops, and output devices
        self.windows.retain(|_, win| {
            if win.removed {
                win.proxy.destroy();
                false
            } else {
                true
            }
        });
        let removed_desktops: Vec<String> = self
            .desktops
            .iter()
            .filter(|(_, d)| d.removed)
            .map(|(id, _)| id.clone())
            .collect();
        for id in removed_desktops {
            self.desktops.remove(&id);
            self.reported_desktops.retain(|_, v| v != &id);
            if self.legacy_desktop == id {
                self.legacy_desktop.clear();
            }
        }
        self.output_devices.retain(|_, dev| {
            if dev.removed {
                if dev.proxy.version() >= OUTPUT_DEVICE_REGISTRY_SINCE {
                    dev.proxy.release();
                }
                false
            } else {
                true
            }
        });

        let screens = self.ordered_screens();
        let primary_screen = if !self.primary_output.is_empty()
            && screens.iter().any(|s| s.name == self.primary_output)
        {
            self.primary_output.clone()
        } else {
            screens.first().map(|s| s.name.clone()).unwrap_or_default()
        };

        // Recompute window output mapping against latest screen geometries
        let mut windows = HashMap::new();
        let mut settings_pids = Vec::new();
        for (id, win) in &mut self.windows {
            if !win.info.geometry.is_empty() {
                win.info.output = Self::window_output(&win.info.geometry, &screens);
            }
            if win.ready() && !win.skip {
                if win.info.app_id == DESKTOP_FILE_ID {
                    if win.info.pid > 0 {
                        settings_pids.push(win.info.pid);
                    }
                } else {
                    windows.insert(id.clone(), win.info.clone());
                }
            }
        }

        let active_screen = self
            .windows
            .values()
            .find(|win| win.ready() && win.info.active)
            .map(|win| win.info.output.clone())
            .unwrap_or_default();

        let mut desktops: Vec<Desktop> = self
            .desktops
            .values()
            .filter(|d| d.initial && !d.removed)
            .map(|d| d.info.clone())
            .collect();
        desktops.sort_by(|a, b| a.position.cmp(&b.position).then_with(|| a.id.cmp(&b.id)));

        let mut output_scales = HashMap::new();
        for screen in &screens {
            output_scales.insert(screen.name.clone(), screen.scale);
        }

        let desktop_ver = self.desktop_protocol_version();
        let visible_desktops = self.visible_desktops(&screens);

        let all_desktops_initial =
            !self.desktops.is_empty() && self.desktops.values().all(|d| d.initial);
        let ready = self.connected
            && self.locked.is_some()
            && self.window_manager.is_some()
            && self.desktop_manager.is_some()
            && all_desktops_initial;

        let independent_outputs =
            self.independent_kwinrc && self.desktop_global != 0 && desktop_ver >= 4;

        let workspace = Workspace {
            desktops,
            visible_desktops,
            output_scales,
            legacy_desktop: self.legacy_desktop.clone(),
            activity: self.activity.clone(),
            independent_outputs,
        };

        KWinSnapshot {
            connected: self.connected,
            ready,
            locked: self.locked.unwrap_or(true),
            workspace,
            windows,
            screens,
            primary_screen,
            active_screen,
            settings_pids,
            desktop_protocol_version: desktop_ver,
        }
    }

    fn flush_snapshot_if_dirty(&mut self) {
        if !self.dirty {
            return;
        }
        self.dirty = false;
        let snapshot = self.cleanup_and_snapshot();
        let _ = self.reports.snapshots.force_send(Box::new(snapshot));
    }

    fn ensure_shield_buffer(&mut self) -> Option<wl_buffer::WlBuffer> {
        if let Some((_, ref buf, _)) = self.shield_pool {
            return Some(buf.clone());
        }
        let shm = self.shm.as_ref()?;
        let name = CString::new("dc-click-shield").ok()?;
        let raw_fd = unsafe { libc::memfd_create(name.as_ptr(), libc::MFD_CLOEXEC) };
        if raw_fd < 0 {
            return None;
        }
        let fd = unsafe { OwnedFd::from_raw_fd(raw_fd) };
        if unsafe { libc::ftruncate(fd.as_raw_fd(), 4) } != 0 {
            return None;
        }
        let pool = shm.create_pool(fd.as_fd(), 4, &self.qh, ());
        let buffer = pool.create_buffer(0, 1, 1, 4, wl_shm::Format::Argb8888, &self.qh, ());
        self.shield_pool = Some((pool, buffer.clone(), fd));
        Some(buffer)
    }

    fn clear_click_shields(&mut self) {
        for shield in self.shields.drain(..) {
            shield.layer_surface.destroy();
            if let Some(vp) = shield.viewport {
                vp.destroy();
            }
            shield.surface.destroy();
        }
    }

    fn set_click_shields(&mut self, output_names: &[String]) {
        self.clear_click_shields();
        let (Some(compositor), Some(layer_shell)) =
            (self.compositor.clone(), self.layer_shell.clone())
        else {
            return;
        };
        if self.ensure_shield_buffer().is_none() {
            return;
        }

        let target_outputs: Vec<wl_output::WlOutput> = self
            .wl_outputs
            .values()
            .filter(|o| output_names.iter().any(|name| name == &o.name))
            .map(|o| o.proxy.clone())
            .collect();

        for wl_out in target_outputs {
            let surface = compositor.create_surface(&self.qh, ());
            let viewport = self
                .viewporter
                .as_ref()
                .map(|vp| vp.get_viewport(&surface, &self.qh, ()));
            let layer_surface = layer_shell.get_layer_surface(
                &surface,
                Some(&wl_out),
                zwlr_layer_shell_v1::Layer::Overlay,
                "utility".to_string(),
                &self.qh,
                surface.id(),
            );
            layer_surface.set_anchor(
                zwlr_layer_surface_v1::Anchor::Top
                    | zwlr_layer_surface_v1::Anchor::Bottom
                    | zwlr_layer_surface_v1::Anchor::Left
                    | zwlr_layer_surface_v1::Anchor::Right,
            );
            layer_surface.set_exclusive_zone(-1);
            layer_surface
                .set_keyboard_interactivity(zwlr_layer_surface_v1::KeyboardInteractivity::None);
            layer_surface.set_size(0, 0);
            surface.commit();

            self.shields.push(ClickShield {
                surface,
                viewport,
                layer_surface,
                configured: false,
            });
        }
    }

    fn handle_command(&mut self, cmd: KWinCommand) -> bool {
        match cmd {
            KWinCommand::FocusWindow(id) => {
                if let Some(win) = self.windows.get(&id)
                    && win.ready()
                {
                    win.proxy.set_state(STATE_ACTIVE, STATE_ACTIVE);
                }
            }
            KWinCommand::FocusSettingsWindow(pid) => {
                for win in self.windows.values() {
                    if win.ready() && win.info.pid == pid && win.info.app_id == DESKTOP_FILE_ID {
                        win.proxy.set_state(STATE_ACTIVE, STATE_ACTIVE);
                        break;
                    }
                }
            }
            KWinCommand::MoveWindow { id, desktop } => {
                if let Some(win) = self.windows.get(&id)
                    && win.ready()
                    && win.info.movable
                    && self.desktops.contains_key(&desktop)
                {
                    if !win.info.desktops.iter().any(|d| d == &desktop) {
                        win.proxy.request_enter_virtual_desktop(desktop.clone());
                    }
                    for old in &win.info.desktops {
                        if old != &desktop {
                            win.proxy.request_leave_virtual_desktop(old.clone());
                        }
                    }
                }
            }
            KWinCommand::PinWindow(id) => {
                if let Some(win) = self.windows.get(&id)
                    && win.ready()
                    && win.info.movable
                {
                    for old in &win.info.desktops {
                        win.proxy.request_leave_virtual_desktop(old.clone());
                    }
                }
            }
            KWinCommand::ApplyDesktops(targets) => {
                if targets.is_empty() {
                    return true;
                }
                let desktop_ver = self.desktop_protocol_version();
                let visible = self.visible_desktops(&self.ordered_screens());
                // Validate all targets before applying
                for (output, desktop_id) in &targets {
                    if !self
                        .desktops
                        .get(desktop_id)
                        .is_some_and(|d| d.initial && !d.removed)
                    {
                        return true;
                    }
                    if !output.is_empty() && !visible.contains_key(output) {
                        return true;
                    }
                }
                let mut activated = HashSet::new();
                for (output, desktop_id) in targets {
                    if let Some(desktop) = self.desktops.get(&desktop_id) {
                        if output.is_empty() || desktop_ver < 4 {
                            if self.legacy_desktop != desktop_id
                                && activated.insert(desktop_id.clone())
                            {
                                desktop.proxy.request_activate();
                            }
                        } else if visible.get(&output) != Some(&desktop_id) {
                            desktop.proxy.request_enter_output(output);
                        }
                    }
                }
            }
            KWinCommand::CreateDesktop { name, position } => {
                if let Some(manager) = &self.desktop_manager
                    && self.desktops.len() < 20
                {
                    let trimmed: String = name.trim().chars().take(100).collect();
                    let label = if trimmed.is_empty() {
                        format!("Desktop {}", self.desktops.len() + 1)
                    } else {
                        trimmed
                    };
                    // Several requests in a row arrive before the first new desktop is known here, so
                    // a clamp to the known count would reverse their order. KWin clamps by itself.
                    manager.request_create_virtual_desktop(label, position);
                }
            }
            KWinCommand::RemoveDesktop(id) => {
                if let Some(manager) = &self.desktop_manager
                    && self.desktops.len() > 1
                    && self.desktops.contains_key(&id)
                {
                    manager.request_remove_virtual_desktop(id);
                }
            }
            KWinCommand::SetClickShields(outputs) => {
                self.set_click_shields(&outputs);
            }
            KWinCommand::ClearClickShields => {
                self.clear_click_shields();
            }
            KWinCommand::RefreshConfig => {
                self.independent_kwinrc = read_kwinrc_per_output_desktops();
                self.dirty = true;
            }
            KWinCommand::ActivityChanged(activity) => {
                if self.activity != activity {
                    self.activity = activity;
                    self.dirty = true;
                }
            }
            KWinCommand::LockChanged(locked) => {
                if self.locked != locked {
                    self.locked = locked;
                    self.dirty = true;
                }
            }
            KWinCommand::Shutdown => {
                self.clear_click_shields();
                return false;
            }
        }
        true
    }
}

/// Learn what KWin offers, and the first windows, desktops and screens.
fn greet_kwin(
    mut conn: Connection,
    reports: &KWinReports,
) -> Option<(Connection, EventQueue<WaylandState>, WaylandState)> {
    let mut attempt = 1;
    loop {
        let mut queue = conn.new_event_queue();
        let _registry = conn.display().get_registry(&queue.handle(), ());
        let mut state = WaylandState::new(queue.handle(), reports.clone());
        queue.roundtrip(&mut state).ok()?;
        queue.roundtrip(&mut state).ok()?;
        if state.window_manager.is_some() || attempt == CONNECTION_ATTEMPTS {
            return Some((conn, queue, state));
        }
        attempt += 1;
        thread::sleep(CONNECTION_DELAY);
        conn = Connection::connect_to_env().ok()?;
    }
}

fn run_wayland_loop(
    conn: Connection,
    wake_read: OwnedFd,
    cmd_rx: mpsc::Receiver<KWinCommand>,
    reports: KWinReports,
) {
    let Some((conn, mut queue, mut state)) = greet_kwin(conn, &reports) else {
        reports.disconnected();
        return;
    };
    state.flush_snapshot_if_dirty();

    // Notice changes of PerOutputVirtualDesktops in kwinrc.
    let config_changes = Inotify::new();
    if let Some(changes) = &config_changes {
        changes.watch(&xdg_home("XDG_CONFIG_HOME", ".config"), inotify::WRITTEN);
    }

    let mut wake_buf = [0u8; 64];

    'outer: loop {
        // Drain pending commands
        while let Ok(cmd) = cmd_rx.try_recv() {
            if !state.handle_command(cmd) {
                break 'outer;
            }
        }

        if queue.dispatch_pending(&mut state).is_err() {
            break;
        }
        state.flush_snapshot_if_dirty();

        if let Err(err) = conn.flush()
            && !is_would_block(&err)
        {
            break;
        }

        let read_guard = match conn.prepare_read() {
            Some(guard) => guard,
            None => continue,
        };

        let wl_fd = read_guard.connection_fd().as_raw_fd();
        let mut pfds = vec![
            libc::pollfd {
                fd: wl_fd,
                events: libc::POLLIN,
                revents: 0,
            },
            libc::pollfd {
                fd: wake_read.as_raw_fd(),
                events: libc::POLLIN,
                revents: 0,
            },
        ];
        if let Some(changes) = &config_changes {
            pfds.push(libc::pollfd {
                fd: changes.as_raw_fd(),
                events: libc::POLLIN,
                revents: 0,
            });
        }

        let rc = unsafe { libc::poll(pfds.as_mut_ptr(), pfds.len() as libc::nfds_t, -1) };
        if rc < 0 {
            let err = std::io::Error::last_os_error();
            if err.kind() == std::io::ErrorKind::Interrupted {
                continue;
            }
            break;
        }

        if (pfds[0].revents & (libc::POLLERR | libc::POLLHUP | libc::POLLNVAL)) != 0 {
            drop(read_guard);
            break;
        }

        if (pfds[0].revents & libc::POLLIN) != 0 {
            match read_guard.read() {
                Ok(_) => {}
                Err(wayland_client::backend::WaylandError::Io(ref io_err))
                    if io_err.kind() == std::io::ErrorKind::WouldBlock => {}
                Err(_) => break,
            }
        } else {
            drop(read_guard);
        }

        if (pfds[1].revents & libc::POLLIN) != 0 {
            loop {
                let n = unsafe {
                    libc::read(
                        wake_read.as_raw_fd(),
                        wake_buf.as_mut_ptr().cast(),
                        wake_buf.len(),
                    )
                };
                if n <= 0 {
                    break;
                }
            }
        }

        if let Some(changes) = &config_changes
            && pfds[2].revents & libc::POLLIN != 0
            && changes
                .changes()
                .iter()
                .any(|change| change.overflow || change.name == "kwinrc")
        {
            let updated = read_kwinrc_per_output_desktops();
            if updated != state.independent_kwinrc {
                state.independent_kwinrc = updated;
                state.dirty = true;
            }
        }
    }

    reports.disconnected();
    state.clear_click_shields();
    if let Some(reg) = state.output_device_registry.take() {
        reg.stop();
    }
    let _ = conn.flush();
}

fn is_would_block(err: &wayland_client::backend::WaylandError) -> bool {
    matches!(
        err,
        wayland_client::backend::WaylandError::Io(io_err)
            if io_err.kind() == std::io::ErrorKind::WouldBlock
    )
}

pub fn read_kwinrc_per_output_desktops() -> bool {
    let kwinrc = xdg_home("XDG_CONFIG_HOME", ".config").join("kwinrc");
    fs::read_to_string(kwinrc).is_ok_and(|text| parse_kwinrc_per_output_desktops(&text))
}

pub fn parse_kwinrc_per_output_desktops(text: &str) -> bool {
    let mut in_windows = false;
    for raw in text.lines() {
        let line = raw.trim();
        if line.is_empty() || line.starts_with('#') {
            continue;
        }
        if line.starts_with('[') && line.ends_with(']') {
            in_windows = &line[1..line.len() - 1] == "Windows";
            continue;
        }
        if in_windows
            && let Some((key, val)) = line.split_once('=')
            && key.trim() == "PerOutputVirtualDesktops"
        {
            return val.trim().eq_ignore_ascii_case("true");
        }
    }
    false
}

// --- Wayland Dispatch implementations ---

delegate_noop!(WaylandState: ignore wl_compositor::WlCompositor);
delegate_noop!(WaylandState: ignore wl_shm::WlShm);
delegate_noop!(WaylandState: ignore wl_shm_pool::WlShmPool);
delegate_noop!(WaylandState: ignore wl_buffer::WlBuffer);
delegate_noop!(WaylandState: ignore wl_surface::WlSurface);
delegate_noop!(WaylandState: ignore wp_viewporter::WpViewporter);
delegate_noop!(WaylandState: ignore wp_viewport::WpViewport);
delegate_noop!(WaylandState: ignore zwlr_layer_shell_v1::ZwlrLayerShellV1);
delegate_noop!(WaylandState: ignore zxdg_output_manager_v1::ZxdgOutputManagerV1);
delegate_noop!(WaylandState: ignore org_kde_plasma_stacking_order::OrgKdePlasmaStackingOrder);
delegate_noop!(WaylandState: ignore kde_output_device_mode_v2::KdeOutputDeviceModeV2);

impl Dispatch<wl_registry::WlRegistry, ()> for WaylandState {
    fn event(
        state: &mut Self,
        registry: &wl_registry::WlRegistry,
        event: wl_registry::Event,
        _: &(),
        _: &Connection,
        qh: &QueueHandle<Self>,
    ) {
        match event {
            wl_registry::Event::Global {
                name,
                interface,
                version,
            } => match interface.as_str() {
                "org_kde_plasma_window_management"
                    if version >= 17 && state.window_manager.is_none() =>
                {
                    let bind_ver = version.min(21);
                    let manager = registry.bind::<org_kde_plasma_window_management::OrgKdePlasmaWindowManagement, _, _>(name, bind_ver, qh, ());
                    state.window_manager = Some(manager);
                    state.window_global = name;
                    state.dirty = true;
                }
                "org_kde_plasma_virtual_desktop_management"
                    if version >= 2 && state.desktop_manager.is_none() =>
                {
                    let bind_ver = version.min(4);
                    let manager = registry.bind::<org_kde_plasma_virtual_desktop_management::OrgKdePlasmaVirtualDesktopManagement, _, _>(name, bind_ver, qh, ());
                    state.desktop_manager = Some(manager);
                    state.desktop_global = name;
                    state.dirty = true;
                }
                "kde_output_device_registry_v2"
                    if version >= OUTPUT_DEVICE_REGISTRY_SINCE
                        && state.output_device_registry.is_none() =>
                {
                    let reg = registry
                        .bind::<kde_output_device_registry_v2::KdeOutputDeviceRegistryV2, _, _>(
                            name,
                            OUTPUT_DEVICE_REGISTRY_SINCE,
                            qh,
                            (),
                        );
                    state.output_device_registry = Some(reg);
                    state.output_device_registry_global = name;
                    state.dirty = true;
                }
                // Older versions of Plasma announce every screen on its own.
                "kde_output_device_v2" if version < OUTPUT_DEVICE_REGISTRY_SINCE => {
                    let device = registry.bind::<kde_output_device_v2::KdeOutputDeviceV2, _, _>(
                        name,
                        version,
                        qh,
                        (),
                    );
                    state
                        .output_devices
                        .insert(device.id(), TrackedOutputDevice::new(device, Some(name)));
                }
                "wl_output" => {
                    let bind_ver = version.min(4);
                    let output = registry.bind::<wl_output::WlOutput, _, _>(name, bind_ver, qh, ());
                    let id = output.id();
                    let xdg_output = state
                        .xdg_output_manager
                        .as_ref()
                        .map(|mgr| mgr.get_xdg_output(&output, qh, id.clone()));
                    state.wl_outputs.insert(
                        id,
                        TrackedWlOutput {
                            global_name: name,
                            proxy: output,
                            xdg_output,
                            name: String::new(),
                            geometry: Rect::default(),
                            integer_scale: 1,
                            pending_pos: None,
                            pending_size: None,
                        },
                    );
                }
                "zxdg_output_manager_v1" if state.xdg_output_manager.is_none() => {
                    let mgr = registry.bind::<zxdg_output_manager_v1::ZxdgOutputManagerV1, _, _>(
                        name,
                        version.min(3),
                        qh,
                        (),
                    );
                    for (id, output) in &mut state.wl_outputs {
                        if output.xdg_output.is_none() {
                            output.xdg_output =
                                Some(mgr.get_xdg_output(&output.proxy, qh, id.clone()));
                        }
                    }
                    state.xdg_output_manager = Some(mgr);
                }
                "kde_output_order_v1" if state.output_order_global.is_none() => {
                    state.output_order_global = Some(registry.bind(name, version.min(1), qh, ()));
                }
                "kde_primary_output_v1" if state.primary_output_global.is_none() => {
                    state.primary_output_global = Some(registry.bind(name, version.min(1), qh, ()));
                }
                "wl_compositor" if state.compositor.is_none() => {
                    state.compositor = Some(registry.bind(name, version.min(6), qh, ()));
                }
                "wl_shm" if state.shm.is_none() => {
                    state.shm = Some(registry.bind(name, version.min(1), qh, ()));
                }
                "wp_viewporter" if state.viewporter.is_none() => {
                    state.viewporter = Some(registry.bind(name, version.min(1), qh, ()));
                }
                "zwlr_layer_shell_v1" if state.layer_shell.is_none() => {
                    state.layer_shell = Some(registry.bind(name, version.min(4), qh, ()));
                }
                "wl_seat" if state.seat.is_none() => {
                    state.seat = Some(registry.bind(name, version.min(7), qh, ()));
                }
                _ => {}
            },
            wl_registry::Event::GlobalRemove { name } => {
                if name == state.window_global || name == state.desktop_global {
                    state.connected = false;
                    state.dirty = true;
                } else {
                    for device in state.output_devices.values_mut() {
                        if device.global_name == Some(name) {
                            device.removed = true;
                            state.dirty = true;
                        }
                    }
                    state.wl_outputs.retain(|_, o| {
                        if o.global_name == name {
                            if let Some(xdg) = &o.xdg_output {
                                xdg.destroy();
                            }
                            if o.proxy.version() >= 3 {
                                o.proxy.release();
                            }
                            state.dirty = true;
                            false
                        } else {
                            true
                        }
                    });
                }
            }
            _ => {}
        }
    }
}

impl Dispatch<org_kde_plasma_window_management::OrgKdePlasmaWindowManagement, ()> for WaylandState {
    fn event(
        state: &mut Self,
        manager: &org_kde_plasma_window_management::OrgKdePlasmaWindowManagement,
        event: org_kde_plasma_window_management::Event,
        _: &(),
        _: &Connection,
        qh: &QueueHandle<Self>,
    ) {
        if let org_kde_plasma_window_management::Event::WindowWithUuid { uuid, .. } = event
            && !uuid.is_empty()
            && !state.windows.contains_key(&uuid)
        {
            let proxy = manager.get_window_by_uuid(uuid.clone(), qh, uuid.clone());
            state.windows.insert(
                uuid.clone(),
                TrackedWindow {
                    proxy,
                    info: WindowInfo {
                        id: uuid,
                        ..WindowInfo::default()
                    },
                    skip: false,
                    initial: false,
                    mapped: false,
                    removed: false,
                },
            );
        }
    }
}

impl Dispatch<org_kde_plasma_window::OrgKdePlasmaWindow, String> for WaylandState {
    fn event(
        state: &mut Self,
        proxy: &org_kde_plasma_window::OrgKdePlasmaWindow,
        event: org_kde_plasma_window::Event,
        uuid: &String,
        _: &Connection,
        _: &QueueHandle<Self>,
    ) {
        let Some(win) = state.windows.get_mut(uuid) else {
            return;
        };
        match event {
            org_kde_plasma_window::Event::TitleChanged { title } => {
                win.info.title = title.chars().take(512).collect();
                state.dirty = true;
            }
            org_kde_plasma_window::Event::AppIdChanged { app_id } => {
                win.info.app_id = app_id.chars().take(255).collect();
                state.dirty = true;
            }
            org_kde_plasma_window::Event::ResourceNameChanged { resource_name } => {
                win.info.resource_name = resource_name.chars().take(255).collect();
                state.dirty = true;
            }
            org_kde_plasma_window::Event::ThemedIconNameChanged { name } => {
                win.info.icon = if name.contains('/') {
                    String::new()
                } else {
                    name.chars().take(255).collect()
                };
                state.dirty = true;
            }
            org_kde_plasma_window::Event::PidChanged { pid } => {
                win.info.pid = pid;
                state.dirty = true;
            }
            org_kde_plasma_window::Event::Geometry {
                x,
                y,
                width,
                height,
            } => {
                win.info.geometry = Rect {
                    x,
                    y,
                    width: width as i32,
                    height: height as i32,
                };
                state.dirty = true;
            }
            org_kde_plasma_window::Event::StateChanged { flags } => {
                let was_active = win.info.active;
                win.info.active = (flags & STATE_ACTIVE) != 0;
                win.info.minimized = (flags & STATE_MINIMIZED) != 0;
                win.info.sticky = (flags & STATE_ON_ALL_DESKTOPS) != 0;
                win.info.movable = (flags & STATE_VIRTUAL_DESKTOP_CHANGEABLE) != 0;
                win.skip = (flags & (STATE_SKIPTASKBAR | STATE_SKIPSWITCHER)) != 0;
                if win.info.active && !was_active {
                    state.focus_counter += 1;
                    win.info.focus_order = state.focus_counter;
                }
                state.dirty = true;
            }
            org_kde_plasma_window::Event::VirtualDesktopEntered { id } => {
                if !win.info.desktops.iter().any(|d| d == &id) {
                    win.info.desktops.push(id);
                }
                state.dirty = true;
            }
            org_kde_plasma_window::Event::VirtualDesktopLeft { id } => {
                win.info.desktops.retain(|d| d != &id);
                state.dirty = true;
            }
            org_kde_plasma_window::Event::ActivityEntered { id } => {
                win.info.activities.insert(id);
                state.dirty = true;
            }
            org_kde_plasma_window::Event::ActivityLeft { id } => {
                win.info.activities.remove(&id);
                state.dirty = true;
            }
            org_kde_plasma_window::Event::InitialState => {
                win.initial = true;
                if proxy.version() < 21 {
                    win.mapped = true;
                }
                state.dirty = true;
            }
            org_kde_plasma_window::Event::Mapped => {
                win.mapped = true;
                state.dirty = true;
            }
            org_kde_plasma_window::Event::Unmapped => {
                win.removed = true;
                state.dirty = true;
            }
            _ => {}
        }
    }
}

impl Dispatch<org_kde_plasma_virtual_desktop_management::OrgKdePlasmaVirtualDesktopManagement, ()>
    for WaylandState
{
    fn event(
        state: &mut Self,
        manager: &org_kde_plasma_virtual_desktop_management::OrgKdePlasmaVirtualDesktopManagement,
        event: org_kde_plasma_virtual_desktop_management::Event,
        _: &(),
        connection: &Connection,
        qh: &QueueHandle<Self>,
    ) {
        match event {
            org_kde_plasma_virtual_desktop_management::Event::DesktopCreated {
                desktop_id,
                position,
            } => {
                if let Some(existing) = state.desktops.get_mut(&desktop_id) {
                    existing.info.position = position as i32;
                } else {
                    let proxy =
                        manager.get_virtual_desktop(desktop_id.clone(), qh, desktop_id.clone());
                    // Plasma 6.3 describes a desktop without a final event, so ask for an answer
                    // that can only arrive after the description.
                    connection.display().sync(qh, desktop_id.clone());
                    state.desktops.insert(
                        desktop_id.clone(),
                        TrackedDesktop {
                            proxy,
                            info: Desktop {
                                id: desktop_id,
                                name: String::new(),
                                position: position as i32,
                            },
                            initial: false,
                            removed: false,
                        },
                    );
                }
                state.dirty = true;
            }
            org_kde_plasma_virtual_desktop_management::Event::DesktopRemoved { desktop_id } => {
                if let Some(desktop) = state.desktops.get_mut(&desktop_id) {
                    desktop.removed = true;
                }
                state.dirty = true;
            }
            org_kde_plasma_virtual_desktop_management::Event::Done => {
                state.dirty = true;
            }
            _ => {}
        }
    }
}

impl Dispatch<wl_callback::WlCallback, String> for WaylandState {
    fn event(
        state: &mut Self,
        _: &wl_callback::WlCallback,
        _: wl_callback::Event,
        desktop_id: &String,
        _: &Connection,
        _: &QueueHandle<Self>,
    ) {
        if let Some(desktop) = state.desktops.get_mut(desktop_id) {
            desktop.initial = true;
            state.dirty = true;
        }
    }
}

impl Dispatch<org_kde_plasma_virtual_desktop::OrgKdePlasmaVirtualDesktop, String> for WaylandState {
    fn event(
        state: &mut Self,
        _: &org_kde_plasma_virtual_desktop::OrgKdePlasmaVirtualDesktop,
        event: org_kde_plasma_virtual_desktop::Event,
        desktop_id: &String,
        _: &Connection,
        _: &QueueHandle<Self>,
    ) {
        let Some(desktop) = state.desktops.get_mut(desktop_id) else {
            return;
        };
        match event {
            org_kde_plasma_virtual_desktop::Event::Name { name } => {
                desktop.info.name = name.chars().take(100).collect();
                state.dirty = true;
            }
            org_kde_plasma_virtual_desktop::Event::Position { index } => {
                desktop.info.position = index as i32;
                state.dirty = true;
            }
            org_kde_plasma_virtual_desktop::Event::Activated => {
                state.legacy_desktop = desktop_id.clone();
                state.dirty = true;
            }
            org_kde_plasma_virtual_desktop::Event::OutputEntered { output_name } => {
                state
                    .reported_desktops
                    .insert(output_name, desktop_id.clone());
                state.dirty = true;
            }
            org_kde_plasma_virtual_desktop::Event::Done => {
                desktop.initial = true;
                state.dirty = true;
            }
            org_kde_plasma_virtual_desktop::Event::Removed => {
                desktop.removed = true;
                state.dirty = true;
            }
            _ => {}
        }
    }
}

impl Dispatch<kde_output_device_registry_v2::KdeOutputDeviceRegistryV2, ()> for WaylandState {
    fn event(
        state: &mut Self,
        _: &kde_output_device_registry_v2::KdeOutputDeviceRegistryV2,
        event: kde_output_device_registry_v2::Event,
        _: &(),
        _: &Connection,
        _: &QueueHandle<Self>,
    ) {
        if let kde_output_device_registry_v2::Event::Output { output } = event {
            state
                .output_devices
                .insert(output.id(), TrackedOutputDevice::new(output, None));
        }
    }

    wayland_client::event_created_child!(WaylandState, kde_output_device_registry_v2::KdeOutputDeviceRegistryV2, [
        kde_output_device_registry_v2::EVT_OUTPUT_OPCODE => (kde_output_device_v2::KdeOutputDeviceV2, ()),
    ]);
}

impl Dispatch<kde_output_device_v2::KdeOutputDeviceV2, ()> for WaylandState {
    fn event(
        state: &mut Self,
        proxy: &kde_output_device_v2::KdeOutputDeviceV2,
        event: kde_output_device_v2::Event,
        _: &(),
        _: &Connection,
        _: &QueueHandle<Self>,
    ) {
        let Some(dev) = state.output_devices.get_mut(&proxy.id()) else {
            return;
        };
        match event {
            kde_output_device_v2::Event::Name { name } => {
                dev.name = name;
            }
            kde_output_device_v2::Event::Geometry { model, .. } => {
                dev.model = model.chars().take(100).collect();
            }
            kde_output_device_v2::Event::Scale { factor } => {
                dev.scale = factor;
            }
            kde_output_device_v2::Event::Done => {
                state.dirty = true;
            }
            kde_output_device_v2::Event::Removed => {
                dev.removed = true;
                state.dirty = true;
            }
            _ => {}
        }
    }

    wayland_client::event_created_child!(WaylandState, kde_output_device_v2::KdeOutputDeviceV2, [
        kde_output_device_v2::EVT_MODE_OPCODE => (kde_output_device_mode_v2::KdeOutputDeviceModeV2, ()),
    ]);
}

impl Dispatch<wl_output::WlOutput, ()> for WaylandState {
    fn event(
        state: &mut Self,
        proxy: &wl_output::WlOutput,
        event: wl_output::Event,
        _: &(),
        _: &Connection,
        _: &QueueHandle<Self>,
    ) {
        let Some(out) = state.wl_outputs.get_mut(&proxy.id()) else {
            return;
        };
        match event {
            wl_output::Event::Name { name } if out.name.is_empty() => {
                out.name = name;
            }
            wl_output::Event::Geometry { x, y, .. } if out.xdg_output.is_none() => {
                out.geometry.x = x;
                out.geometry.y = y;
            }
            wl_output::Event::Mode {
                flags,
                width,
                height,
                ..
            } if out.xdg_output.is_none() => {
                if let WEnum::Value(f) = flags
                    && f.contains(wl_output::Mode::Current)
                {
                    out.geometry.width = width;
                    out.geometry.height = height;
                }
            }
            wl_output::Event::Scale { factor } => {
                out.integer_scale = factor.max(1);
            }
            wl_output::Event::Done => {
                state.dirty = true;
            }
            _ => {}
        }
    }
}

impl Dispatch<zxdg_output_v1::ZxdgOutputV1, ObjectId> for WaylandState {
    fn event(
        state: &mut Self,
        _: &zxdg_output_v1::ZxdgOutputV1,
        event: zxdg_output_v1::Event,
        output_id: &ObjectId,
        _: &Connection,
        _: &QueueHandle<Self>,
    ) {
        let Some(out) = state.wl_outputs.get_mut(output_id) else {
            return;
        };
        match event {
            zxdg_output_v1::Event::LogicalPosition { x, y } => {
                out.pending_pos = Some((x, y));
                out.geometry.x = x;
                out.geometry.y = y;
            }
            zxdg_output_v1::Event::LogicalSize { width, height } => {
                out.pending_size = Some((width, height));
                out.geometry.width = width;
                out.geometry.height = height;
            }
            zxdg_output_v1::Event::Name { name } => {
                out.name = name;
            }
            zxdg_output_v1::Event::Done => {
                if let Some((x, y)) = out.pending_pos.take() {
                    out.geometry.x = x;
                    out.geometry.y = y;
                }
                if let Some((w, h)) = out.pending_size.take() {
                    out.geometry.width = w;
                    out.geometry.height = h;
                }
                state.dirty = true;
            }
            _ => {}
        }
    }
}

impl Dispatch<kde_output_order_v1::KdeOutputOrderV1, ()> for WaylandState {
    fn event(
        state: &mut Self,
        _: &kde_output_order_v1::KdeOutputOrderV1,
        event: kde_output_order_v1::Event,
        _: &(),
        _: &Connection,
        _: &QueueHandle<Self>,
    ) {
        match event {
            kde_output_order_v1::Event::Output { output_name } => {
                state.pending_output_order.push(output_name);
            }
            kde_output_order_v1::Event::Done => {
                state.output_order = std::mem::take(&mut state.pending_output_order);
                state.dirty = true;
            }
            _ => {}
        }
    }
}

impl Dispatch<kde_primary_output_v1::KdePrimaryOutputV1, ()> for WaylandState {
    fn event(
        state: &mut Self,
        _: &kde_primary_output_v1::KdePrimaryOutputV1,
        event: kde_primary_output_v1::Event,
        _: &(),
        _: &Connection,
        _: &QueueHandle<Self>,
    ) {
        if let kde_primary_output_v1::Event::PrimaryOutput { output_name } = event {
            state.primary_output = output_name;
            state.dirty = true;
        }
    }
}

impl Dispatch<wl_seat::WlSeat, ()> for WaylandState {
    fn event(
        state: &mut Self,
        seat: &wl_seat::WlSeat,
        event: wl_seat::Event,
        _: &(),
        _: &Connection,
        qh: &QueueHandle<Self>,
    ) {
        if let wl_seat::Event::Capabilities {
            capabilities: WEnum::Value(caps),
        } = event
        {
            if caps.contains(wl_seat::Capability::Pointer) {
                if state.pointer.is_none() {
                    state.pointer = Some(seat.get_pointer(qh, ()));
                }
            } else if let Some(ptr) = state.pointer.take() {
                ptr.release();
            }
        }
    }
}

impl Dispatch<wl_pointer::WlPointer, ()> for WaylandState {
    fn event(
        state: &mut Self,
        _: &wl_pointer::WlPointer,
        event: wl_pointer::Event,
        _: &(),
        _: &Connection,
        _: &QueueHandle<Self>,
    ) {
        match event {
            wl_pointer::Event::Enter { surface, .. } => {
                state.pointer_surface = Some(surface.id());
            }
            wl_pointer::Event::Leave { surface, .. } => {
                if state.pointer_surface.as_ref() == Some(&surface.id()) {
                    state.pointer_surface = None;
                }
            }
            wl_pointer::Event::Button {
                state: WEnum::Value(wl_pointer::ButtonState::Pressed),
                ..
            } => {
                if let Some(ref sid) = state.pointer_surface
                    && state.shields.iter().any(|s| s.surface.id() == *sid)
                {
                    let _ = state.reports.shield_clicks.try_send(());
                }
            }
            _ => {}
        }
    }
}

impl Dispatch<zwlr_layer_surface_v1::ZwlrLayerSurfaceV1, ObjectId> for WaylandState {
    fn event(
        state: &mut Self,
        layer_surface: &zwlr_layer_surface_v1::ZwlrLayerSurfaceV1,
        event: zwlr_layer_surface_v1::Event,
        surface_id: &ObjectId,
        _: &Connection,
        _: &QueueHandle<Self>,
    ) {
        match event {
            zwlr_layer_surface_v1::Event::Configure {
                serial,
                width,
                height,
            } => {
                layer_surface.ack_configure(serial);
                let buffer = state.shield_pool.as_ref().map(|(_, b, _)| b.clone());
                if let Some(shield) = state
                    .shields
                    .iter_mut()
                    .find(|s| s.surface.id() == *surface_id)
                {
                    if width > 0
                        && height > 0
                        && let Some(vp) = &shield.viewport
                    {
                        vp.set_destination(width as i32, height as i32);
                    }
                    if let Some(buf) = buffer {
                        shield.surface.attach(Some(&buf), 0, 0);
                        shield.surface.damage_buffer(0, 0, 1, 1);
                    }
                    shield.surface.commit();
                    shield.configured = true;
                }
            }
            zwlr_layer_surface_v1::Event::Closed => {
                state.shields.retain(|s| s.surface.id() != *surface_id);
            }
            _ => {}
        }
    }
}
