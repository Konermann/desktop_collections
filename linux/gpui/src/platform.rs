//! Private stdio connection to the per-user KDE service.
use async_channel::{Receiver, Sender};
use serde::Deserialize;
use serde_json::Value;
use std::collections::BTreeMap;
use std::io::{self, BufRead, BufReader, Write};
use std::path::PathBuf;
use std::process::{Child, Command, ExitStatus, Stdio};
use std::thread;

pub const APP_ID: &str = "io.github.Konermann.DesktopCollections";

pub struct Arguments {
    pub platform: PathBuf,
    pub setup: Option<PathBuf>,
    pub forward: Vec<String>,
    pub metrics: bool,
}

impl Arguments {
    pub fn parse() -> Result<Self, String> {
        let directory = std::env::current_exe()
            .map_err(|error| error.to_string())?
            .parent()
            .ok_or("Missing executable directory")?
            .to_path_buf();
        let mut platform = directory.join("desktop-collections-platform");
        let setup = directory.join("desktop-collections-setup");
        let mut setup = setup.is_file().then_some(setup);
        let mut forward = Vec::new();
        let mut args = std::env::args().skip(1);
        while let Some(arg) = args.next() {
            match arg.as_str() {
                "--platform" => platform = args.next().ok_or("Missing --platform path")?.into(),
                "--setup" => setup = Some(args.next().ok_or("Missing --setup path")?.into()),
                "--route" => {
                    forward.push(arg);
                    forward.push(args.next().ok_or("Missing --route URL")?);
                }
                "-d"
                | "--daemon"
                | "--quit"
                | "--settings"
                | "--switcher"
                | "--enable-shortcuts"
                | "--disable-shortcuts"
                | "--metrics" => forward.push(arg),
                _ => return Err(format!("Unknown option {arg}")),
            }
        }
        let metrics = forward.iter().any(|arg| arg == "--metrics");
        Ok(Self {
            platform: platform.canonicalize().map_err(|error| {
                format!(
                    "Could not find KDE companion {} ({error})",
                    platform.display()
                )
            })?,
            setup: setup
                .map(|path| path.canonicalize())
                .transpose()
                .map_err(|e| e.to_string())?,
            forward,
            metrics,
        })
    }

    pub fn one_shot(&self) -> bool {
        self.forward.iter().any(|arg| arg == "--quit")
            || (self.forward.iter().any(|arg| arg == "--disable-shortcuts")
                && !self.forward.iter().any(|arg| {
                    matches!(
                        arg.as_str(),
                        "-d" | "--daemon" | "--settings" | "--switcher" | "--route"
                    )
                }))
    }

    pub fn run_one_shot(&self) -> io::Result<ExitStatus> {
        Command::new(&self.platform).args(&self.forward).status()
    }

    pub fn relaunch(&self) -> io::Result<()> {
        let mut command = Command::new(std::env::current_exe()?);
        command
            .arg("--platform")
            .arg(&self.platform)
            .arg("--settings");
        if let Some(setup) = &self.setup {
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

#[derive(Clone)]
pub struct Connection(Sender<Value>);

impl Connection {
    pub fn close(&self) {
        self.0.close();
    }

    pub fn send(&self, command: Value) {
        if let Err(error) = self.0.try_send(command)
            && error.is_full()
        {
            eprintln!("Desktop Collections: the KDE request queue is full.");
        }
    }
}

pub struct Service(Child);

impl Service {
    pub fn wait(&mut self) -> io::Result<ExitStatus> {
        self.0.wait()
    }
}

pub type EventReceiver = Receiver<Result<Event, String>>;

pub fn connect(options: &Arguments) -> io::Result<(Service, Connection, EventReceiver)> {
    let mut command = Command::new(&options.platform);
    command.arg("--frontend-pipe").args(&options.forward);
    if let Some(setup) = &options.setup {
        command.arg("--setup-program").arg(setup);
    }
    let mut child = command
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .spawn()?;
    let mut child_input = child.stdin.take().expect("piped stdin");
    let child_output = child.stdout.take().expect("piped stdout");
    let (writer, pending) = async_channel::bounded::<Value>(256);
    let (events, receiver) = async_channel::bounded(32);
    thread::spawn(move || {
        while let Ok(command) = pending.recv_blocking() {
            if serde_json::to_writer(&mut child_input, &command).is_err()
                || child_input.write_all(b"\n").is_err()
            {
                return;
            }
        }
    });
    thread::spawn(move || {
        let mut output = BufReader::new(child_output);
        let mut line = Vec::new();
        loop {
            line.clear();
            if let Err(error) = read_frame(&mut output, &mut line) {
                let _ = events.send_blocking(Err(error.to_string()));
                break;
            }
            if line.is_empty() {
                break;
            }
            let event = serde_json::from_slice::<Event>(&line).map_err(|error| error.to_string());
            if events.send_blocking(event).is_err() {
                break;
            }
        }
    });
    Ok((Service(child), Connection(writer), receiver))
}

fn read_frame(input: &mut impl BufRead, line: &mut Vec<u8>) -> io::Result<()> {
    const LIMIT: usize = 8 * 1024 * 1024;
    loop {
        let chunk = input.fill_buf()?;
        if chunk.is_empty() {
            return Ok(());
        }
        let ending = chunk.iter().position(|byte| *byte == b'\n');
        let used = ending.map_or(chunk.len(), |index| index + 1);
        if line.len() + used > LIMIT {
            return Err(io::Error::other("Platform message exceeds its size limit"));
        }
        line.extend_from_slice(&chunk[..used]);
        input.consume(used);
        if ending.is_some() {
            return Ok(());
        }
    }
}

#[derive(Deserialize)]
#[serde(tag = "type", rename_all = "snake_case")]
pub enum Event {
    Hello {
        version: u16,
        theme: String,
        dark: bool,
        setup: bool,
    },
    Warmup {
        icons: Vec<String>,
        #[serde(default)]
        width: f32,
        #[serde(default)]
        height: f32,
        #[serde(default)]
        scale: f32,
    },
    Overlay(Box<OverlayUpdate>),
    OpenSettings {
        request: i64,
        toggle: bool,
    },
    Appearance {
        dark: bool,
        theme: String,
    },
    Settings(Box<Preferences>),
    Diagnostics(Diagnostics),
    Setup(Setup),
    Notice {
        text: String,
    },
    ShortcutResult(ShortcutResult),
}

#[derive(Default, Deserialize)]
#[serde(default, rename_all = "camelCase")]
pub struct OverlayUpdate {
    pub session: i64,
    pub visible: bool,
    pub screen: String,
    pub width: f32,
    pub height: f32,
    pub selection: Tile,
    pub selected_row: String,
    pub selected_index: i32,
    pub query: String,
    pub notice: String,
    pub highlight_at: i64,
    pub rows: Option<Vec<Row>>,
    pub options: Option<Options>,
}

#[derive(Clone, Default, Deserialize)]
#[serde(default)]
pub struct Row {
    pub id: String,
    pub label: String,
    pub position: String,
    pub quick: bool,
    pub items: Vec<Tile>,
}

#[derive(Clone, Default, Deserialize)]
#[serde(default, rename_all = "camelCase")]
pub struct Tile {
    pub token: String,
    pub app: String,
    pub name: String,
    pub title: String,
    pub icon: String,
    pub window: String,
    pub location: String,
    pub compact_location: String,
    pub collection: String,
    pub suggested: String,
    pub compact_suggested: String,
    pub destination: String,
    pub can_launch: bool,
    pub local: bool,
    pub running: bool,
    pub quick: bool,
    pub per_collection: bool,
    pub unexpected: bool,
    pub scale: f32,
}

#[derive(Clone, Default, Deserialize)]
#[serde(default, rename_all = "camelCase")]
pub struct Options {
    pub appearance: Appearance,
    pub fit: bool,
    pub adaptive: bool,
    pub usage_min: f32,
    pub usage_max: f32,
    pub icon_min: f32,
    pub icon_max: f32,
    pub track: bool,
    pub group_windows: bool,
    pub search_all: bool,
    pub apply_while_browsing: bool,
    pub reopen: bool,
    pub connect_duplicates: bool,
    pub quick_mode: i32,
    pub shortcuts_enabled: bool,
    pub browser_family: String,
    pub browser_fallback: bool,
    pub sanitize: bool,
    pub auto_manage_desktops: bool,
    pub keep_running_in_background: bool,
}

#[derive(Clone, Copy, Default, PartialEq, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum Appearance {
    #[default]
    System,
    Light,
    Dark,
}

#[derive(Clone, Default, Deserialize)]
#[serde(default, rename_all = "camelCase")]
pub struct Preferences {
    pub collections: Vec<Collection>,
    pub desktops: Vec<Choice>,
    pub outputs: Vec<Output>,
    pub apps: Vec<Application>,
    pub shortcuts: Vec<Shortcut>,
    pub links: Vec<Link>,
    pub options: Options,
    pub active: String,
    pub config_path: String,
    pub notice: String,
    pub ready: bool,
    pub independent: bool,
    pub out_of_sync: bool,
    pub usage: Usage,
}

#[derive(Clone, Default, Deserialize)]
#[serde(default)]
pub struct Choice {
    pub id: String,
    pub name: String,
}

#[derive(Clone, Default, Deserialize)]
#[serde(default)]
pub struct Collection {
    pub id: String,
    pub name: String,
    pub desktop: String,
    pub output: String,
    pub assignments: BTreeMap<String, String>,
    pub browser: String,
    pub editor: String,
}

#[derive(Clone, Default, Deserialize)]
#[serde(default)]
pub struct Output {
    pub id: String,
    pub name: String,
    pub desktop: String,
    pub scale: f32,
    pub width: u32,
    pub height: u32,
    pub primary: bool,
}

#[derive(Clone, Default, Deserialize)]
#[serde(default)]
pub struct Application {
    pub id: String,
    pub name: String,
    pub icon: String,
    pub running: bool,
    pub launchable: bool,
    pub configured: bool,
    pub browser: bool,
    pub editor: bool,
    pub rule: Rule,
}

#[derive(Clone, Default, Deserialize)]
#[serde(default, rename_all = "camelCase")]
pub struct Rule {
    pub name: String,
    #[serde(rename = "match")]
    pub identity_match: String,
    pub quick: bool,
    pub search_only: bool,
    pub blocked: bool,
    pub per_collection: bool,
    pub all_desktops: bool,
    pub new_window_action: String,
    pub actions: Vec<Choice>,
    pub collections: Vec<String>,
    pub editable: bool,
}

#[derive(Clone, Default, Deserialize)]
#[serde(default)]
pub struct Shortcut {
    pub id: String,
    pub label: String,
    pub key: String,
    pub default: String,
    pub assigned: bool,
    pub conflict: String,
}

#[derive(Clone, Default, Deserialize)]
#[serde(default, rename_all = "camelCase")]
pub struct ShortcutResult {
    pub ok: bool,
    pub id: String,
    pub key: String,
    pub error: String,
    pub conflict_owner: String,
    pub conflict_action: String,
    pub can_reassign: bool,
}

#[derive(Clone, Default, Deserialize)]
#[serde(default)]
pub struct Link {
    pub id: String,
    pub name: String,
}

#[derive(Clone, Default, Deserialize)]
#[serde(default)]
pub struct Usage {
    pub total: u32,
    pub tracked: u32,
    pub last: String,
    pub apps: Vec<Count>,
    pub recent: Vec<Count>,
}

#[derive(Clone, Default, Deserialize)]
#[serde(default)]
pub struct Count {
    pub id: String,
    pub name: String,
    pub count: u32,
    pub date: String,
}

#[derive(Clone, Default, Deserialize)]
#[serde(default)]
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

#[derive(Clone, Default, Deserialize)]
#[serde(default)]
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
    // CLOCK_MONOTONIC is shared with the Linux C++ steady_clock.
    if unsafe { libc::clock_gettime(libc::CLOCK_MONOTONIC, &mut time) } == 0 {
        time.tv_sec * 1_000_000 + time.tv_nsec / 1_000
    } else {
        0
    }
}
