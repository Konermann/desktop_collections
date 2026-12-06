mod overlay;
mod platform;
mod settings;
mod style;

use crate::overlay::Overlay;
use crate::platform::{APP_ID, Arguments, Connection, Event, OverlayUpdate};
use crate::settings::Settings;
use crate::style::{DesktopIcons, Palette};
use gpui::{
    App, AppContext, AsyncApp, Bounds, Context, Font, FontWeight, Global, IntoElement, QuitMode,
    Render, TextRun, TitlebarOptions, Window, WindowBackgroundAppearance, WindowBounds,
    WindowDecorations, WindowHandle, WindowId, WindowKind, WindowOptions, hsla, layer_shell::*,
    point, px, size,
};
use serde_json::json;
use std::cell::{Cell, RefCell};
use std::process::ExitCode;
use std::rc::Rc;
use uuid::Uuid;

struct Shell {
    bridge: Connection,
    overlay: Option<(i64, WindowHandle<Overlay>)>,
    settings: Option<(i64, WindowHandle<Settings>)>,
    colors: Palette,
    theme: String,
    setup: bool,
    metrics: bool,
    keep_running_in_background: bool,
    settings_toggled_close: bool,
}

pub fn quit_app(bridge: &Connection, cx: &mut App) {
    bridge.send(json!({"cmd":"quit"}));
    cx.quit();
}

struct Restart(Rc<Cell<bool>>);
impl Global for Restart {}

impl Restart {
    fn request(cx: &mut App) {
        cx.global::<Self>().0.set(true);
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
            self.bridge.send(json!({"cmd":"closed","session":session}));
        }
        if let Some((request, surface)) = self.settings
            && surface.window_id() == id
        {
            self.settings = None;
            let toggled = std::mem::take(&mut self.settings_toggled_close);
            self.bridge
                .send(json!({"cmd":"settings_closed","request":request}));
            if !toggled && !self.keep_running_in_background {
                quit_app(&self.bridge, cx);
                return;
            }
            if self.overlay.is_none() {
                trim_heap();
            }
        }
    }
}

fn main() -> ExitCode {
    if std::env::args()
        .skip(1)
        .any(|arg| arg == "--help" || arg == "-h")
    {
        println!(
            "Desktop Collections for KDE Plasma\n  desktop-collections-gpui [--settings | --switcher | --daemon | --quit]\n  Development: --platform PATH [--setup PATH] [--metrics]"
        );
        return ExitCode::SUCCESS;
    }
    let outcome = run();
    match outcome {
        Ok(true) => ExitCode::SUCCESS,
        Ok(false) => ExitCode::FAILURE,
        Err(error) => {
            eprintln!("Desktop Collections: {error}");
            ExitCode::FAILURE
        }
    }
}

fn run() -> Result<bool, Box<dyn std::error::Error>> {
    let args = Arguments::parse()?;
    if args.one_shot() {
        return Ok(args.run_one_shot()?.success());
    }
    if std::env::var_os("WAYLAND_DISPLAY").is_none() {
        return Err("The GPUI frontend requires KDE Plasma Wayland".into());
    }
    env_logger::Builder::from_env(
        env_logger::Env::default().default_filter_or(if args.metrics {
            "gpui_wgpu=info"
        } else {
            "warn"
        }),
    )
    .init();
    let (mut service, bridge, events) = platform::connect(&args)?;
    let restart = Rc::new(Cell::new(false));
    let restart_request = Restart(restart.clone());
    let shell = Rc::new(RefCell::new(Shell {
        bridge: bridge.clone(),
        overlay: None,
        settings: None,
        colors: Palette::new(true),
        theme: "breeze".to_string(),
        setup: false,
        metrics: args.metrics,
        keep_running_in_background: true,
        settings_toggled_close: false,
    }));
    gpui_platform::application()
        .with_assets(DesktopIcons)
        .with_quit_mode(QuitMode::Explicit)
        .run(move |cx: &mut App| {
            cx.set_global(restart_request);
            let state = shell.clone();
            cx.on_window_closed(move |cx, id| {
                let state = state.clone();
                // GPUI calls the observer before dropping the platform surface.
                cx.defer(move |cx| state.borrow_mut().closed(id, cx));
            })
            .detach();
            cx.spawn(async move |cx: &mut AsyncApp| {
                while let Ok(event) = events.recv().await {
                    match event {
                        Ok(event) => handle(&shell, event, cx).await,
                        Err(err) => {
                            eprintln!("Desktop Collections: {err}");
                            break;
                        }
                    }
                }
                let _ = cx.update(|app| app.quit());
            })
            .detach();
        });
    bridge.close();
    let stopped = service.wait()?.success();
    if stopped && restart.get() {
        args.relaunch()?;
    }
    Ok(stopped)
}

async fn handle(shell: &Rc<RefCell<Shell>>, event: Event, cx: &mut AsyncApp) {
    match event {
        Event::Hello {
            version,
            theme,
            dark,
            setup,
        } => {
            if version != 2 {
                eprintln!("Desktop Collections: incompatible platform protocol {version}");
                let _ = cx.update(|app| app.quit());
                return;
            }
            let mut shell = shell.borrow_mut();
            shell.colors = Palette::new(dark);
            shell.theme = theme;
            shell.setup = setup;
        }
        Event::Overlay(update) => show_overlay(shell, *update, cx).await,
        Event::Warmup {
            icons,
            width,
            height,
            scale,
        } => {
            let theme = shell.borrow().theme.clone();
            cx.update(|app| style::warm_icons(app, &theme, &icons));
            warm_renderer(cx, width, height, scale).await;
        }
        Event::OpenSettings { request, toggle } => show_settings(shell, cx, request, toggle).await,
        Event::Appearance { dark, theme } => {
            let (settings, overlay, colors) = {
                let mut shell = shell.borrow_mut();
                shell.colors = Palette::new(dark);
                shell.theme.clone_from(&theme);
                (shell.settings, shell.overlay, shell.colors)
            };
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
            if let Event::Settings(ref state) = other {
                shell.borrow_mut().keep_running_in_background =
                    state.options.keep_running_in_background;
            }
            let settings = shell.borrow().settings;
            if let Some((_, handle)) = settings {
                let _ = cx.update(move |app| {
                    handle.update(app, |settings, window, cx| match other {
                        Event::Settings(state) => settings.update(*state, cx),
                        Event::Diagnostics(state) => settings.set_diagnostics(state, cx),
                        Event::Setup(state) => settings.set_setup(state, cx),
                        Event::Notice { text } => settings.set_notice(text, cx),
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
    // At this pin Wayland initializes the shared WGPU device and pre-configures
    // the pooled layer surface swapchain while creating the platform window.
    // Drop the background role before presenting it so nothing is ever mapped.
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
                // Pre-resolve the UI font faces during daemon idle warmup so the
                // very first switcher open does not pay fontconfig discovery latency.
                let text_system = window.text_system();
                for weight in [FontWeight::NORMAL, FontWeight::MEDIUM, FontWeight::BOLD] {
                    let font = Font {
                        family: "Inter".into(),
                        weight,
                        ..Default::default()
                    };
                    let _ = text_system.resolve_font(&font);
                    let run = TextRun {
                        len: 1,
                        font,
                        color: hsla(0.0, 0.0, 1.0, 1.0),
                        background_color: None,
                        underline: None,
                        strikethrough: None,
                    };
                    let _ = text_system.shape_line("A".into(), px(12.0), &[run], None);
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
        shell
            .borrow()
            .bridge
            .send(json!({"cmd":"closed","session":session}));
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
                shell.borrow_mut().overlay = Some((session, handle));
                return;
            }
            Err(error) => {
                eprintln!("Desktop Collections: could not open overlay on {output} ({error})")
            }
        }
    } else {
        eprintln!("Desktop Collections: KWin output {output} is unavailable to GPUI");
    }
    shell
        .borrow()
        .bridge
        .send(json!({"cmd":"closed","session":session}));
}

async fn show_settings(shell: &Rc<RefCell<Shell>>, cx: &mut AsyncApp, request: i64, toggle: bool) {
    let existing = shell.borrow().settings;
    let (bridge, palette, theme, setup) = {
        let shell = shell.borrow();
        (
            shell.bridge.clone(),
            shell.colors,
            shell.theme.clone(),
            shell.setup,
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
                handle.update(app, |_, window, _| {
                    if toggle {
                        window.remove_window();
                    } else {
                        window.activate_window();
                    }
                })
            })
            .is_ok()
        {
            if !toggle {
                bridge.send(json!({"cmd":"settings_ready","request":request}));
            }
            return;
        }
        let mut shell = shell.borrow_mut();
        shell.settings = None;
        shell.settings_toggled_close = false;
    }
    let settings_bridge = bridge.clone();
    let task = cx.update(move |cx| {
        cx.open_window(
            WindowOptions {
                app_id: Some(APP_ID.into()),
                titlebar: Some(TitlebarOptions {
                    title: Some("Desktop Collections".into()),
                    ..Default::default()
                }),
                window_decorations: Some(WindowDecorations::Server),
                window_bounds: Some(WindowBounds::Windowed(Bounds::centered(
                    None,
                    size(px(980.0), px(720.0)),
                    cx,
                ))),
                window_min_size: Some(size(px(680.0), px(450.0))),
                ..Default::default()
            },
            move |window, cx| {
                cx.new(|cx| Settings::new(settings_bridge, palette, theme, setup, window, cx))
            },
        )
    });
    match task.await {
        Ok(handle) => shell.borrow_mut().settings = Some((request, handle)),
        Err(error) => {
            eprintln!("Desktop Collections: could not open Settings ({error})");
            bridge.send(json!({"cmd":"settings_closed","request":request}));
            return;
        }
    }
    bridge.send(json!({"cmd":"settings_ready","request":request}));
}
