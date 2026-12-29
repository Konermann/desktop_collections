mod activity;
mod backend;
mod icons;
mod layout;
mod math;
mod motion;
mod overlay;
mod platform;
mod settings;
mod style;

use crate::backend::controller::{self, ControllerHandle};
use crate::backend::dbus_service::{self, Acquisition, ServiceGuard};
use crate::backend::delivery;
use crate::overlay::Overlay;
use crate::platform::{APP_ID, Arguments, Connection, Event, OverlayUpdate, UiCommand};
use crate::settings::{Page, Settings};
use crate::style::{BOLD, MEDIUM, Palette, SEMIBOLD};
use gpui::{
    App, AppContext, AsyncApp, Bounds, Context, FontWeight, Global, IntoElement, Pixels, QuitMode,
    Render, Size, Task, TitlebarOptions, Window, WindowBackgroundAppearance, WindowBounds,
    WindowDecorations, WindowHandle, WindowId, WindowKind, WindowOptions, layer_shell::*, point,
    px, size,
};
use std::cell::{Cell, RefCell};
use std::process::ExitCode;
use std::rc::Rc;
use std::thread;
use std::time::{Duration, Instant};
use uuid::Uuid;

/// How long a new process waits for the end of an app that is closing.
const TAKEOVER_TIMEOUT: Duration = Duration::from_secs(10);

/// People often use the switcher several times in a row.
const TIME_UNTIL_REST: Duration = Duration::from_secs(10);

struct Shell {
    bridge: Connection,
    overlay: Option<(i64, WindowHandle<Overlay>)>,
    settings: Option<(i64, WindowHandle<Settings>)>,
    colors: Palette,
    theme: String,
    setup: bool,
    /// The settings start with a few questions, and until then nothing works.
    first_start: bool,
    metrics: bool,
    keep_running_in_background: bool,
    settings_toggled_close: bool,
    /// The page that the settings show, also the next time they open.
    page: Rc<Cell<Page>>,
    /// Gives memory back to the system some time after the last window has closed.
    rest: Option<Task<()>>,
}

pub fn quit_app(bridge: &Connection, cx: &mut App) {
    bridge.send(UiCommand::Quit);
    cx.quit();
}

struct Restart {
    flag: Rc<Cell<bool>>,
    bridge: Connection,
}
impl Global for Restart {}

impl Restart {
    fn request(cx: &mut App) {
        let state = cx.global::<Self>();
        state.flag.set(true);
        state.bridge.send(UiCommand::Quit);
        cx.quit();
    }
}

#[cfg(target_env = "gnu")]
unsafe extern "C" {
    fn malloc_trim(pad: libc::size_t) -> libc::c_int;
}

fn trim_heap() {
    #[cfg(target_env = "gnu")]
    unsafe {
        malloc_trim(0);
    }
}

impl Shell {
    fn closed(&mut self, id: WindowId, cx: &mut App) {
        if let Some((session, surface)) = self.overlay
            && surface.window_id() == id
        {
            self.overlay = None;
            self.bridge.send(UiCommand::Closed { session });
        }
        if let Some((request, surface)) = self.settings
            && surface.window_id() == id
        {
            self.settings = None;
            let toggled = std::mem::take(&mut self.settings_toggled_close);
            self.bridge.send(UiCommand::SettingsClosed { request });
            if self.first_start || !toggled && !self.keep_running_in_background {
                quit_app(&self.bridge, cx);
                return;
            }
        }
        self.rest = Some(cx.spawn(async |cx| {
            cx.background_executor().timer(TIME_UNTIL_REST).await;
            trim_heap();
        }));
    }
}

const HELP: &str = "\
Desktop Collections, an app switcher for KDE Plasma on Wayland

  --settings            Open Settings (default)
  --switcher            Open the switcher or move to the next app
  --daemon              Start in the background
  --quit                Quit the running app
  --route URL           Open a link or a web page in the app of the visible collection
  --enable-shortcuts    Register the global shortcuts
  --disable-shortcuts   Remove the global shortcuts
  --version             Print the version

For development:
  --setup PATH          Use another setup helper
  --metrics             Print timings";

fn main() -> ExitCode {
    let asks_for = |long, short| {
        std::env::args_os()
            .skip(1)
            .any(|arg| arg == long || arg == short)
    };
    if asks_for("--help", "-h") {
        println!("{HELP}");
        return ExitCode::SUCCESS;
    }
    if asks_for("--version", "-V") {
        println!("desktop-collections {}", env!("CARGO_PKG_VERSION"));
        return ExitCode::SUCCESS;
    }
    match run() {
        Ok(()) => ExitCode::SUCCESS,
        Err(error) => {
            eprintln!("Desktop Collections: {error}");
            ExitCode::FAILURE
        }
    }
}

/// Take the place of the app on the session bus and start its backend. Returns nothing if a running app
/// does what the arguments ask for.
fn start(
    args: &Arguments,
    startup_token: &str,
    commands: async_channel::Receiver<UiCommand>,
    events: async_channel::Sender<Event>,
) -> Result<Option<(ServiceGuard, ControllerHandle)>, Box<dyn std::error::Error>> {
    let shortcuts = (args.enable_shortcuts || args.disable_shortcuts)
        .then_some(args.enable_shortcuts && !args.disable_shortcuts);
    let limit = Instant::now() + TAKEOVER_TIMEOUT;
    let (service_guard, service_events) = loop {
        let (sender, receiver) = async_channel::bounded(32);
        if let Acquisition::Primary(guard) = dbus_service::start_session_service(sender)? {
            break (guard, receiver);
        }
        match dbus_service::forward_to_existing_instance(
            args.switcher,
            args.settings,
            startup_token,
            shortcuts,
            args.route.as_deref(),
            false,
        ) {
            Ok(()) => return Ok(None),
            // That app is closing. Its place is free in a moment.
            Err(_) if Instant::now() < limit => thread::sleep(Duration::from_millis(100)),
            Err(error) => return Err(error.into()),
        }
    };

    if std::env::var_os("WAYLAND_DISPLAY").is_none() {
        return Err("Desktop Collections requires KDE Plasma Wayland".into());
    }

    env_logger::Builder::from_env(
        env_logger::Env::default().default_filter_or(if args.metrics {
            "gpui_renderer_wgpu=info"
        } else {
            "warn"
        }),
    )
    .init();

    let controller = controller::spawn_controller(
        args.clone(),
        startup_token.to_string(),
        commands,
        events,
        service_events,
    )?;
    Ok(Some((service_guard, controller)))
}

fn run() -> Result<(), Box<dyn std::error::Error>> {
    let args = Arguments::parse()?;
    let startup_token = std::env::var("XDG_ACTIVATION_TOKEN").unwrap_or_default();

    // Fast path for --quit: forward if running, otherwise succeed immediately.
    if args.quit {
        if dbus_service::has_existing_instance()? {
            let shortcuts_opt = (args.enable_shortcuts || args.disable_shortcuts)
                .then_some(args.enable_shortcuts && !args.disable_shortcuts);
            dbus_service::forward_to_existing_instance(
                false,
                false,
                "",
                shortcuts_opt,
                None,
                true,
            )?;
        }
        return Ok(());
    }

    // Fast path for standalone --disable-shortcuts without starting GPUI.
    if args.standalone_disable_shortcuts() {
        if dbus_service::has_existing_instance()? {
            dbus_service::forward_to_existing_instance(false, false, "", Some(false), None, false)?;
        } else {
            controller::run_standalone_disable_shortcuts()?;
        }
        return Ok(());
    }

    // Without a limit, because a lost message would leave a closed switcher on the screen.
    let (ui_cmd_tx, ui_cmd_rx) = async_channel::unbounded::<UiCommand>();
    let (events_tx, events_rx) = async_channel::unbounded::<Event>();
    let bridge = Connection::new(ui_cmd_tx);

    let (service_guard, ctrl) = match start(&args, &startup_token, ui_cmd_rx, events_tx) {
        Ok(Some(parts)) => parts,
        Ok(None) => return Ok(()),
        Err(error) => {
            // A click on a link must not end in nothing, even if this app cannot run.
            let Some(link) = &args.route else {
                return Err(error);
            };
            eprintln!("Desktop Collections: {error}");
            return delivery::open_alone(link, &startup_token).map_err(|problem| {
                dbus_service::show_last_message(&problem);
                problem.into()
            });
        }
    };

    let restart = Rc::new(Cell::new(false));
    let restart_request = Restart {
        flag: restart.clone(),
        bridge: bridge.clone(),
    };
    let shell = Rc::new(RefCell::new(Shell {
        bridge: bridge.clone(),
        overlay: None,
        settings: None,
        colors: Palette::new(true),
        theme: "breeze".to_string(),
        setup: args.setup.is_some(),
        first_start: false,
        metrics: args.metrics,
        keep_running_in_background: true,
        settings_toggled_close: false,
        page: Rc::default(),
        rest: None,
    }));

    gpui_platform::application()
        .with_quit_mode(QuitMode::Explicit)
        .run(move |cx: &mut App| {
            if let Err(error) = cx.text_system().add_fonts(style::fonts()) {
                eprintln!("Desktop Collections: {error}");
            }
            cx.set_global(restart_request);
            let state = shell.clone();
            cx.on_window_closed(move |cx, id| {
                let state = state.clone();
                // GPUI calls the observer before dropping the platform surface.
                cx.defer(move |cx| state.borrow_mut().closed(id, cx));
            })
            .detach();
            cx.spawn(async move |cx: &mut AsyncApp| {
                while let Ok(event) = events_rx.recv().await {
                    handle(&shell, event, cx).await;
                }
                cx.update(|app| app.quit());
            })
            .detach();
        });

    bridge.send(UiCommand::Quit);
    bridge.close();
    ctrl.join();
    drop(service_guard);

    if restart.get() {
        args.relaunch()?;
    }
    Ok(())
}

async fn handle(shell: &Rc<RefCell<Shell>>, event: Event, cx: &mut AsyncApp) {
    match event {
        Event::Hello {
            theme,
            dark,
            setup,
            first_start,
        } => {
            let mut shell = shell.borrow_mut();
            shell.colors = Palette::new(dark);
            shell.theme = theme;
            shell.setup = setup;
            shell.first_start = first_start;
        }
        Event::Overlay(update) => show_overlay(shell, *update, cx).await,
        Event::TakeKeyboard { session } => {
            if matches!(shell.borrow().overlay, Some((shown, _)) if shown == session) {
                cx.update(|_| gpui_platform_linux::wayland_take_keyboard());
            }
        }
        Event::RequestActivationToken { serial, app_id } => {
            let bridge = shell.borrow().bridge.clone();
            cx.update(|_| {
                gpui_platform_linux::wayland_request_activation_token(
                    app_id.as_deref(),
                    Box::new(move |token| {
                        bridge.send(UiCommand::ActivationToken { serial, token });
                    }),
                );
            });
        }
        Event::Warmup {
            icons,
            width,
            height,
            scale,
        } => {
            let theme = shell.borrow().theme.clone();
            // The icons of the other rows, and larger ones for the current row.
            let pixels = [37.0, 128.0].map(|points| points * scale.max(1.0));
            cx.update(|app| icons::warm_icons(app, &theme, &icons, &pixels));
            warm_renderer(cx, width, height, scale).await;
        }
        Event::OpenSettings {
            request,
            toggle,
            token,
            sorts,
            displays,
        } => show_settings(shell, cx, request, toggle, token, sorts, &displays).await,
        Event::Appearance { dark, theme } => {
            let (settings, overlay, colors, theme_changed) = {
                let mut shell = shell.borrow_mut();
                let theme_changed = shell.theme != theme;
                shell.colors = Palette::new(dark);
                shell.theme.clone_from(&theme);
                (shell.settings, shell.overlay, shell.colors, theme_changed)
            };
            if theme_changed {
                icons::forget_icons();
            }
            cx.update(|app| {
                if let Some((_, handle)) = settings {
                    let _ = handle.update(app, |settings, _, cx| {
                        settings.set_appearance(colors, theme.clone(), cx)
                    });
                }
                if let Some((_, handle)) = overlay {
                    let _ = handle.update(app, |overlay, _, cx| {
                        overlay.set_appearance(colors, theme, cx)
                    });
                }
            });
        }
        other => {
            let mut has_new_look = false;
            if let Event::Settings(ref state) = other {
                let mut shell = shell.borrow_mut();
                shell.keep_running_in_background = state.options.keep_running_in_background;
                let before = std::mem::replace(&mut shell.first_start, state.first_start);
                has_new_look = before != state.first_start;
            }
            let settings = shell.borrow().settings;
            if let Some((_, handle)) = settings {
                let _ = cx.update(move |app| {
                    handle.update(app, |settings, window, cx| match other {
                        Event::Settings(state) => {
                            if has_new_look {
                                let displays = state.outputs.iter();
                                let displays: Vec<_> = displays
                                    .map(|output| [output.width, output.height])
                                    .collect();
                                let look = settings_look(state.first_start, &displays, cx);
                                window.set_window_title(look.title);
                                if !window.is_maximized() && !window.is_fullscreen() {
                                    window.resize(look.size);
                                }
                            }
                            settings.update(*state, window, cx);
                        }
                        Event::Diagnostics(state) => settings.set_diagnostics(state, cx),
                        Event::Past(past) => settings.set_past(*past, cx),
                        Event::Setup(state) => settings.set_setup(state, cx),
                        Event::Notice(notice) => settings.take_notice(notice, cx),
                        Event::ShortcutResult(result) => {
                            settings.set_shortcut_result(result, window, cx)
                        }
                        _ => {}
                    })
                });
            }
        }
    }
}

struct Warmup;

impl Render for Warmup {
    fn render(&mut self, _: &mut Window, _: &mut Context<Self>) -> impl IntoElement {
        gpui::div()
    }
}

async fn warm_renderer(cx: &mut AsyncApp, width: f32, height: f32, scale: f32) {
    // Initialize the shared WGPU device and pre-configure the pooled layer surface
    // swapchain while idle, then drop before mapping so nothing is ever shown.
    let scale = if scale > 0.0 { scale } else { 1.0 };
    let warm_width = if width > 0.0 {
        (width * scale).round().max(1.0)
    } else {
        1.0
    };
    let warm_height = if height > 0.0 {
        (height * scale).round().max(1.0)
    } else {
        1.0
    };
    let task = cx.update(|cx| {
        cx.open_window(
            WindowOptions {
                titlebar: None,
                focus: false,
                show: false,
                window_bounds: Some(WindowBounds::Windowed(Bounds {
                    origin: point(px(0.0), px(0.0)),
                    size: size(px(warm_width), px(warm_height)),
                })),
                window_background: WindowBackgroundAppearance::Transparent,
                kind: WindowKind::LayerShell(LayerShellOptions {
                    namespace: "desktop-collections-warmup".into(),
                    layer: Layer::Background,
                    anchor: Anchor::BOTTOM | Anchor::RIGHT,
                    keyboard_interactivity: KeyboardInteractivity::None,
                    exclusive_zone: Some(px(-1.0)),
                    ..Default::default()
                }),
                ..Default::default()
            },
            |_, cx| cx.new(|_| Warmup),
        )
    });
    if let Ok(handle) = task.await {
        let _ = cx.update(|cx| {
            handle.update(cx, |_, window, _| {
                for weight in [FontWeight::NORMAL, MEDIUM, SEMIBOLD, BOLD] {
                    overlay::text_width(window, "A", 12.0, weight);
                }
                window.remove_window();
            })
        });
    }
}

async fn show_overlay(shell: &Rc<RefCell<Shell>>, update: OverlayUpdate, cx: &mut AsyncApp) {
    let session = update.session;
    let current = shell.borrow().overlay;
    if let Some((shown, handle)) = current {
        if shown == session {
            let _ = cx.update(|app| {
                handle.update(app, |overlay, window, cx| {
                    if update.visible {
                        overlay.update(update, cx);
                    } else {
                        window.remove_window();
                    }
                })
            });
        }
        return;
    }
    if !update.visible {
        shell.borrow().bridge.send(UiCommand::Closed { session });
        return;
    }
    let (bridge, palette, theme, metrics) = {
        let shell = shell.borrow();
        (
            shell.bridge.clone(),
            shell.colors,
            shell.theme.clone(),
            shell.metrics,
        )
    };
    let output = update.screen.clone();
    let output_id = Uuid::new_v5(&Uuid::NAMESPACE_DNS, output.as_bytes());
    let task = cx.update(move |cx| {
        let display = cx
            .displays()
            .into_iter()
            .find(|display| display.uuid().ok() == Some(output_id))?;
        // KWin's logical geometry is required here. wl_output's integer scale is not
        // the logical scale, and a zero-size GPUI viewport is a Wayland protocol error.
        let bounds = Bounds {
            origin: point(px(0.0), px(0.0)),
            size: size(px(update.width.max(1.0)), px(update.height.max(1.0))),
        };
        Some(cx.open_window(
            WindowOptions {
                titlebar: None,
                display_id: Some(display.id()),
                window_bounds: Some(WindowBounds::Windowed(bounds)),
                app_id: Some(APP_ID.into()),
                window_background: WindowBackgroundAppearance::Transparent,
                inactive_frame_interval: None,
                kind: WindowKind::LayerShell(LayerShellOptions {
                    // Same KWin window type as the click shields. The overlay
                    // appears at full opacity without the normal-window scale-in.
                    namespace: "utility".into(),
                    layer: Layer::Overlay,
                    anchor: Anchor::all(),
                    keyboard_interactivity: KeyboardInteractivity::Exclusive,
                    exclusive_zone: Some(px(-1.0)),
                    ..Default::default()
                }),
                ..Default::default()
            },
            move |window, cx| {
                cx.new(|cx| Overlay::new(update, bridge, palette, theme, metrics, window, cx))
            },
        ))
    });
    if let Some(task) = task {
        match task.await {
            Ok(handle) => {
                let mut shell = shell.borrow_mut();
                shell.overlay = Some((session, handle));
                shell.rest = None;
                return;
            }
            Err(error) => {
                eprintln!("Desktop Collections: could not open overlay on {output} ({error})")
            }
        }
    } else {
        eprintln!("Desktop Collections: KWin output {output} is unavailable to GPUI");
    }
    shell.borrow().bridge.send(UiCommand::Closed { session });
}

struct Look {
    title: &'static str,
    size: Size<Pixels>,
    smallest: Size<Pixels>,
}

/// The settings start as a small window with a few questions.
fn settings_look(first_start: bool, displays: &[[u32; 2]], cx: &App) -> Look {
    let (title, width, height, least_width) = if first_start {
        ("Welcome to Desktop Collections", 680.0, 640.0, 560.0)
    } else {
        ("Desktop Collections", 1060.0, 800.0, 840.0)
    };
    let smallest = size(px(least_width), px(560.0));
    let mut sizes: Vec<Size<Pixels>> = displays
        .iter()
        .map(|[width, height]| size(px(*width as f32), px(*height as f32)))
        .collect();
    if sizes.is_empty() {
        // KWin has not answered yet. These are too small if the scale is 125%, for example.
        let displays = cx.displays();
        sizes.extend(displays.iter().map(|display| display.bounds().size));
    }
    Look {
        title,
        size: fitting(size(px(width), px(height)), smallest, sizes),
        smallest,
    }
}

/// The size of a window that may open on any of the displays, next to a panel and with a title bar.
fn fitting(
    wanted: Size<Pixels>,
    smallest: Size<Pixels>,
    displays: impl IntoIterator<Item = Size<Pixels>>,
) -> Size<Pixels> {
    displays
        .into_iter()
        .fold(wanted, |size, display| {
            size.min(&gpui::size(
                display.width - px(60.0),
                display.height - px(120.0),
            ))
        })
        .max(&smallest)
}

async fn show_settings(
    shell: &Rc<RefCell<Shell>>,
    cx: &mut AsyncApp,
    request: i64,
    toggle: bool,
    token: Option<String>,
    sorts: bool,
    displays: &[[u32; 2]],
) {
    let existing = shell.borrow().settings;
    let (bridge, palette, theme, setup, page, first_start) = {
        let shell = shell.borrow();
        (
            shell.bridge.clone(),
            shell.colors,
            shell.theme.clone(),
            shell.setup,
            shell.page.clone(),
            shell.first_start,
        )
    };
    if let Some((_, handle)) = existing {
        {
            let mut shell = shell.borrow_mut();
            shell.settings = Some((request, handle));
            if toggle {
                shell.settings_toggled_close = true;
            }
        }
        if cx
            .update(|app| {
                handle.update(app, |settings, window, cx| {
                    if toggle {
                        window.remove_window();
                    } else {
                        if sorts {
                            settings.show_unsorted_apps(window, cx);
                        }
                        if let Some(ref activation_token) = token {
                            gpui_platform_linux::wayland_activate_toplevel_with_token(
                                activation_token,
                            );
                        }
                        window.activate_window();
                    }
                })
            })
            .is_ok()
        {
            if !toggle {
                bridge.send(UiCommand::SettingsReady { request });
            }
            return;
        }
        let mut shell = shell.borrow_mut();
        shell.settings = None;
        shell.settings_toggled_close = false;
    }
    let settings_bridge = bridge.clone();
    let task = cx.update(move |cx| {
        let look = settings_look(first_start, displays, cx);
        cx.open_window(
            WindowOptions {
                app_id: Some(APP_ID.into()),
                titlebar: Some(TitlebarOptions {
                    title: Some(look.title.into()),
                    ..Default::default()
                }),
                window_decorations: Some(WindowDecorations::Server),
                window_bounds: Some(WindowBounds::Windowed(Bounds::centered(
                    None, look.size, cx,
                ))),
                window_min_size: Some(look.smallest),
                ..Default::default()
            },
            move |window, cx| {
                cx.new(|cx| {
                    let mut settings =
                        Settings::new(settings_bridge, palette, theme, setup, page, window, cx);
                    if sorts {
                        settings.show_unsorted_apps(window, cx);
                    }
                    settings
                })
            },
        )
    });
    match task.await {
        Ok(handle) => {
            shell.borrow_mut().settings = Some((request, handle));
            if let Some(ref activation_token) = token {
                let token = activation_token.clone();
                cx.update(|_| {
                    gpui_platform_linux::wayland_activate_toplevel_with_token(&token);
                });
            }
        }
        Err(error) => {
            eprintln!("Desktop Collections: could not open Settings ({error})");
            bridge.send(UiCommand::SettingsClosed { request });
            return;
        }
    }
    bridge.send(UiCommand::SettingsReady { request });
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn settings_fit_every_display() {
        let found = |displays: &[(f32, f32)]| {
            let size = |(width, height): (f32, f32)| size(px(width), px(height));
            let displays = displays.iter().copied().map(size);
            let found = fitting(size((1060.0, 800.0)), size((840.0, 560.0)), displays);
            (f32::from(found.width), f32::from(found.height))
        };
        assert_eq!(found(&[]), (1060.0, 800.0));
        assert_eq!(found(&[(1920.0, 1080.0)]), (1060.0, 800.0));
        assert_eq!(found(&[(1366.0, 768.0)]), (1060.0, 648.0));
        assert_eq!(found(&[(1920.0, 1080.0), (1366.0, 768.0)]), (1060.0, 648.0));
        assert_eq!(found(&[(800.0, 600.0)]), (840.0, 560.0));
    }
}
