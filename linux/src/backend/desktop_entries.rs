use super::inotify::{self, Inotify};
use super::links::opens_like_chrome;
use super::model::{Application, Applications, DESKTOP_FILE_ID};
use std::collections::{BTreeMap, HashMap, HashSet};
use std::env;
use std::ffi::{OsStr, OsString};
use std::fs;
use std::os::unix::ffi::OsStrExt;
use std::os::unix::fs::PermissionsExt;
use std::os::unix::process::CommandExt;
use std::path::{Path, PathBuf};
use std::process::{Child, Command, Stdio};
use std::sync::Arc;
use std::thread;
use std::time::{Duration, Instant};
use uuid::Uuid;
use zbus::Variant;

/// Folders below an applications folder that are searched. Real ones are one or two levels deep.
const MAX_FOLDER_DEPTH: usize = 6;

#[derive(Clone, Debug)]
pub struct DesktopEntry {
    pub app: Arc<Application>,
    pub path: PathBuf,
    pub exec: String,
    pub working_dir: String,
    pub terminal: bool,
    pub action_execs: HashMap<String, String>,
}

impl DesktopEntry {
    /// The program with its arguments. Without an action, the app starts as usual.
    pub fn command_line(&self, action: &str, url: &str) -> Vec<String> {
        let action = self.action_execs.get(action);
        let exec = action.unwrap_or(&self.exec);
        let mut arguments = vec![url];
        if url.is_empty() {
            arguments.clear();
        } else if action.is_some_and(|exec| !exec_accepts_url(exec)) && opens_like_chrome(&self.app)
        {
            // Without this, a running Chrome opens the link as a tab of the window used last, which
            // can be on another desktop.
            arguments.insert(0, "--new-window");
        }
        let (icon, name) = (&self.app.icon, &self.app.name);
        expand_exec(exec, &arguments, icon, name, &self.path)
    }
}

#[derive(Clone, Debug, Default)]
pub struct DesktopCatalog {
    pub apps: Applications,
    entries: HashMap<String, DesktopEntry>,
}

impl DesktopCatalog {
    pub fn new(entries: impl IntoIterator<Item = DesktopEntry>) -> Self {
        let entries: HashMap<String, DesktopEntry> = entries
            .into_iter()
            .map(|entry| (entry.app.id.clone(), entry))
            .collect();
        Self {
            apps: Applications::new(entries.values().map(|entry| entry.app.clone())),
            entries,
        }
    }

    pub fn scan() -> Self {
        let mut entries = Vec::new();
        let mut seen = HashSet::new();
        let locales = preferred_locales();
        let desktops = current_desktops();
        let self_id = format!("{DESKTOP_FILE_ID}.desktop");
        let handler_id = format!("{DESKTOP_FILE_ID}.LinkHandler.desktop");

        for dir in application_dirs() {
            let mut listing = Listing::default();
            listing.add(&dir, &dir, 0);
            listing.files.sort();

            for (id, path) in listing.files {
                if !seen.insert(id.clone()) {
                    continue;
                }
                if id != self_id && id != handler_id {
                    entries.extend(parse_desktop_file(&id, &path, &locales, &desktops));
                }
            }
        }
        Self::new(entries)
    }

    pub fn new_window_action(&self, app_id: &str, preferred: &str) -> String {
        let Some(app) = self.apps.by_id.get(app_id) else {
            return String::new();
        };
        if !preferred.is_empty() {
            return if app.actions.contains_key(preferred) {
                preferred.to_string()
            } else {
                String::new()
            };
        }
        for key in app.actions.keys() {
            let normalized: String = key
                .chars()
                .filter(|&c| c != '-' && c != '_')
                .flat_map(|c| c.to_lowercase())
                .collect();
            if matches!(
                normalized.as_str(),
                "newwindow" | "newemptywindow" | "opennewwindow"
            ) {
                return key.clone();
            }
        }
        String::new()
    }

    pub fn new_window_action_accepts_url(&self, app_id: &str, action_id: &str) -> bool {
        if action_id.is_empty() {
            return false;
        }
        self.entries.get(app_id).is_some_and(|entry| {
            let exec = entry.action_execs.get(action_id);
            exec.is_some_and(|exec| exec_accepts_url(exec) || opens_like_chrome(&entry.app))
        })
    }

    pub fn launch(
        &self,
        app_id: &str,
        action_id: &str,
        url: &str,
        activation_token: &str,
    ) -> Result<Child, String> {
        let Some(entry) = self.entries.get(app_id) else {
            return Err("This application has no launchable desktop entry.".to_string());
        };
        if !entry.app.can_launch {
            return Err("This application has no launchable desktop entry.".to_string());
        }
        let argv = entry.command_line(action_id, url);
        if argv.is_empty() {
            return Err(format!("Could not launch {}.", entry.app.name));
        }

        let (program, args) = if entry.terminal {
            wrap_terminal(&argv)
        } else {
            (argv[0].clone(), argv[1..].to_vec())
        };

        let mut command = Command::new(&program);
        command
            .args(&args)
            .stdin(Stdio::null())
            .stdout(Stdio::null())
            .stderr(Stdio::null());

        if !entry.working_dir.is_empty() && Path::new(&entry.working_dir).is_dir() {
            command.current_dir(&entry.working_dir);
        }
        if !activation_token.is_empty() {
            command.env("XDG_ACTIVATION_TOKEN", activation_token);
            command.env("DESKTOP_STARTUP_ID", activation_token);
        } else {
            command.env_remove("XDG_ACTIVATION_TOKEN");
            command.env_remove("DESKTOP_STARTUP_ID");
        }

        // SAFETY: `setsid()` is async-signal-safe and detaches the launched
        // application into its own session so it outlives Desktop Collections.
        unsafe {
            command.pre_exec(|| {
                libc::setsid();
                Ok(())
            });
        }

        command
            .spawn()
            .map_err(|err| format!("Could not launch {}: {err}", entry.app.name))
    }
}

/// Move a launched application into a systemd scope of its own, like Plasma does. It then stays open
/// when Desktop Collections restarts, and system monitors count its memory separately.
pub fn move_to_own_scope(app_id: &str, pid: u32) {
    let name = scope_name(app_id, &Uuid::new_v4().simple().to_string());
    let _ = smol::block_on(async {
        let connection = zbus::Connection::session().await?;
        let properties: [(&str, Variant<'_>); 4] = [
            ("PIDs", Variant::from(vec![pid])),
            ("Slice", Variant::from("app.slice")),
            ("CollectMode", Variant::from("inactive-or-failed")),
            ("Description", Variant::from(app_id)),
        ];
        let related: Vec<(&str, Vec<(&str, Variant<'_>)>)> = Vec::new();
        connection
            .call_method(
                Some("org.freedesktop.systemd1"),
                "/org/freedesktop/systemd1",
                Some("org.freedesktop.systemd1.Manager"),
                "StartTransientUnit",
                &(name.as_str(), "fail", &properties[..], related),
            )
            .await
    });
}

/// A unit name in the form that <https://systemd.io/DESKTOP_ENVIRONMENTS> describes.
pub fn scope_name(app_id: &str, unique: &str) -> String {
    let id = app_id.strip_suffix(".desktop").unwrap_or(app_id);
    let mut escaped = String::with_capacity(id.len());
    for byte in id.bytes() {
        let start = escaped.len();
        if byte.is_ascii_alphanumeric() || matches!(byte, b'.' | b'_' | b':') {
            escaped.push(char::from(byte));
        } else {
            escaped.push_str(&format!("\\x{byte:02x}"));
        }
        // The whole name may have 255 characters.
        if escaped.len() > 200 {
            escaped.truncate(start);
            break;
        }
    }
    format!("app-{escaped}-{unique}.scope")
}

pub fn spawn_application_watcher(notify: async_channel::Sender<()>) {
    thread::Builder::new()
        .name("dc-app-watch".to_string())
        .spawn(move || watch_application_dirs(notify))
        .ok();
}

/// Report changes in the applications folders, once per burst of changes.
fn watch_application_dirs(notify: async_channel::Sender<()>) {
    const QUIET: Duration = Duration::from_millis(300);
    const LONGEST_WAIT: Duration = Duration::from_secs(3);

    let Some(watcher) = Inotify::new() else {
        return;
    };
    let mut watched = Watched::start(&watcher, &application_dirs());
    // Time of the first and the last change of the current burst.
    let mut burst: Option<(Instant, Instant)> = None;
    loop {
        let timeout = burst.map(|(first, last)| {
            (last + QUIET)
                .min(first + LONGEST_WAIT)
                .saturating_duration_since(Instant::now())
        });
        let changes = watcher.wait(timeout);
        if changes.iter().any(|change| watched.concerns(change)) {
            let now = Instant::now();
            burst = Some((burst.map_or(now, |(first, _)| first), now));
        }
        if let Some((first, last)) = burst
            && (last.elapsed() >= QUIET || first.elapsed() >= LONGEST_WAIT)
        {
            burst = None;
            // The change may have added folders.
            watched = Watched::start(&watcher, &application_dirs());
            if notify.try_send(()).is_err() && notify.is_closed() {
                return;
            }
        }
    }
}

/// The folders to watch for new and changed applications.
struct Watched {
    /// Applications folders with their subfolders.
    folders: HashSet<i32>,
    /// Folders above them, with the names that lead to an applications folder. It may not exist yet.
    above: HashMap<i32, HashSet<OsString>>,
}

impl Watched {
    fn start(watcher: &Inotify, dirs: &[PathBuf]) -> Self {
        let files = inotify::ENTRIES | libc::IN_CLOSE_WRITE | libc::IN_ATTRIB;
        let mut folders = HashSet::new();
        let mut above: HashMap<i32, HashSet<OsString>> = HashMap::new();
        for dir in dirs {
            let mut listing = Listing::default();
            listing.add(dir, dir, 0);
            folders.extend(
                listing
                    .folders
                    .iter()
                    .filter_map(|folder| watcher.watch(folder, files)),
            );
            let mut child = dir.as_path();
            while let (Some(parent), Some(name)) = (child.parent(), child.file_name()) {
                if let Some(id) = watcher.watch(parent, inotify::ENTRIES) {
                    above.entry(id).or_default().insert(name.to_os_string());
                    break;
                }
                child = parent;
            }
        }
        Self { folders, above }
    }

    fn concerns(&self, change: &inotify::Change) -> bool {
        change.overflow
            || self
                .above
                .get(&change.folder)
                .is_some_and(|names| names.contains(&change.name))
            || (self.folders.contains(&change.folder)
                && (change.is_folder || change.name.as_bytes().ends_with(b".desktop")))
    }
}

/// The desktop files below an applications folder, and the folders that were searched.
#[derive(Default)]
struct Listing {
    folders: Vec<PathBuf>,
    files: Vec<(String, PathBuf)>,
}

impl Listing {
    fn add(&mut self, root: &Path, folder: &Path, depth: usize) {
        let Ok(entries) = fs::read_dir(folder) else {
            return;
        };
        self.folders.push(folder.to_path_buf());
        for entry in entries.flatten() {
            let path = entry.path();
            let is_folder = entry
                .file_type()
                .is_ok_and(|kind| kind.is_dir() || (kind.is_symlink() && path.is_dir()));
            if is_folder {
                if depth < MAX_FOLDER_DEPTH {
                    self.add(root, &path, depth + 1);
                }
            } else if path.extension() == Some(OsStr::new("desktop"))
                && let Ok(relative) = path.strip_prefix(root)
            {
                let id = relative.to_string_lossy().replace('/', "-");
                self.files.push((id, path));
            }
        }
    }
}

pub fn application_dirs() -> Vec<PathBuf> {
    let mut dirs = Vec::new();
    let mut push_unique = |path: PathBuf| {
        if !dirs.contains(&path) {
            dirs.push(path);
        }
    };

    if let Ok(xdg_home) = env::var("XDG_DATA_HOME")
        && !xdg_home.is_empty()
    {
        push_unique(PathBuf::from(xdg_home).join("applications"));
    } else if let Ok(home) = env::var("HOME")
        && !home.is_empty()
    {
        push_unique(PathBuf::from(&home).join(".local/share/applications"));
    }

    let xdg_dirs = env::var("XDG_DATA_DIRS")
        .ok()
        .filter(|v| !v.is_empty())
        .unwrap_or_else(|| "/usr/local/share:/usr/share".to_string());
    for entry in xdg_dirs.split(':') {
        if !entry.is_empty() {
            push_unique(PathBuf::from(entry).join("applications"));
        }
    }

    if let Ok(home) = env::var("HOME")
        && !home.is_empty()
    {
        push_unique(PathBuf::from(home).join(".local/share/flatpak/exports/share/applications"));
    }
    push_unique(PathBuf::from("/var/lib/flatpak/exports/share/applications"));
    push_unique(PathBuf::from("/var/lib/snapd/desktop/applications"));
    dirs
}

fn preferred_locales() -> Vec<String> {
    let raw = env::var("LC_ALL")
        .ok()
        .filter(|v| !v.is_empty())
        .or_else(|| env::var("LC_MESSAGES").ok().filter(|v| !v.is_empty()))
        .or_else(|| env::var("LANG").ok().filter(|v| !v.is_empty()))
        .unwrap_or_default();
    let base = raw.split('.').next().unwrap_or("").trim();
    if base.is_empty() || base == "C" || base == "POSIX" {
        return Vec::new();
    }
    let mut locales = Vec::new();
    let (lang_country, modifier) = base
        .split_once('@')
        .map(|(a, b)| (a, Some(b)))
        .unwrap_or((base, None));
    let (lang, country) = lang_country
        .split_once('_')
        .map(|(a, b)| (a, Some(b)))
        .unwrap_or((lang_country, None));
    if let (Some(c), Some(m)) = (country, modifier) {
        locales.push(format!("{lang}_{c}@{m}"));
    }
    if let Some(c) = country {
        locales.push(format!("{lang}_{c}"));
    }
    if let Some(m) = modifier {
        locales.push(format!("{lang}@{m}"));
    }
    if !lang.is_empty() {
        locales.push(lang.to_string());
    }
    locales
}

fn current_desktops() -> Vec<String> {
    let raw = env::var("XDG_CURRENT_DESKTOP").unwrap_or_default();
    let list: Vec<String> = raw
        .split(':')
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(str::to_string)
        .collect();
    if list.is_empty() {
        vec!["KDE".to_string()]
    } else {
        list
    }
}

fn localized_value(group: &HashMap<String, String>, key: &str, locales: &[String]) -> String {
    for locale in locales {
        if let Some(value) = group.get(&format!("{key}[{locale}]"))
            && !value.is_empty()
        {
            return unescape_desktop_string(value);
        }
    }
    group
        .get(key)
        .map(|v| unescape_desktop_string(v))
        .unwrap_or_default()
}

fn unescape_desktop_string(input: &str) -> String {
    let mut out = String::with_capacity(input.len());
    let mut chars = input.chars();
    while let Some(ch) = chars.next() {
        if ch == '\\' {
            match chars.next() {
                Some('s') => out.push(' '),
                Some('n') => out.push('\n'),
                Some('t') => out.push('\t'),
                Some('r') => out.push('\r'),
                Some('\\') => out.push('\\'),
                Some(other) => {
                    out.push('\\');
                    out.push(other);
                }
                None => out.push('\\'),
            }
        } else {
            out.push(ch);
        }
    }
    out
}

fn parse_ini_groups(text: &str) -> HashMap<String, HashMap<String, String>> {
    let mut groups: HashMap<String, HashMap<String, String>> = HashMap::new();
    let mut current: Option<String> = None;
    for raw_line in text.lines() {
        let line = raw_line.trim();
        if line.is_empty() || line.starts_with('#') {
            continue;
        }
        if line.starts_with('[') && line.ends_with(']') {
            current = Some(line[1..line.len() - 1].to_string());
            continue;
        }
        if let Some(group_name) = &current
            && let Some((key, val)) = line.split_once('=')
        {
            groups
                .entry(group_name.clone())
                .or_default()
                .entry(key.trim().to_string())
                .or_insert_with(|| val.trim().to_string());
        }
    }
    groups
}

fn executable_exists(name: &str) -> bool {
    let trimmed = name.trim();
    if trimmed.is_empty() {
        return false;
    }
    let check = |p: &Path| {
        fs::metadata(p)
            .map(|m| m.is_file() && (m.permissions().mode() & 0o111) != 0)
            .unwrap_or(false)
    };
    let path = Path::new(trimmed);
    if path.is_absolute() || trimmed.contains('/') {
        return check(path);
    }
    if let Ok(path_var) = env::var("PATH") {
        for dir in path_var.split(':') {
            if !dir.is_empty() && check(&Path::new(dir).join(trimmed)) {
                return true;
            }
        }
    }
    false
}

pub fn parse_desktop_file(
    id: &str,
    path: &Path,
    locales: &[String],
    desktops: &[String],
) -> Option<DesktopEntry> {
    let text = fs::read_to_string(path).ok()?;
    parse_desktop_text(id, path, &text, locales, desktops)
}

pub fn parse_desktop_text(
    id: &str,
    path: &Path,
    text: &str,
    locales: &[String],
    desktops: &[String],
) -> Option<DesktopEntry> {
    let groups = parse_ini_groups(text);
    let main = groups.get("Desktop Entry")?;
    if main.get("Type").map(String::as_str) != Some("Application") {
        return None;
    }
    if main.get("Hidden").map(String::as_str) == Some("true") {
        return None;
    }
    if let Some(try_exec) = main.get("TryExec")
        && !try_exec.is_empty()
        && !executable_exists(try_exec)
    {
        return None;
    }
    let exec = main
        .get("Exec")
        .map(|v| unescape_desktop_string(v))
        .unwrap_or_default();
    let name = localized_value(main, "Name", locales);
    let name = if name.is_empty() {
        id.strip_suffix(".desktop").unwrap_or(id).to_string()
    } else {
        name
    };
    let icon = main.get("Icon").cloned().unwrap_or_default();
    let startup_class = main.get("StartupWMClass").cloned().unwrap_or_default();
    let working_dir = main.get("Path").cloned().unwrap_or_default();
    let terminal = main.get("Terminal").map(String::as_str) == Some("true");
    let no_display = main.get("NoDisplay").map(String::as_str) == Some("true");

    let show_in = show_in_desktops(main, desktops);
    let listed = !no_display && show_in;

    let mut schemes = Vec::new();
    if let Some(mime) = main.get("MimeType") {
        for item in mime.split(';') {
            let lower = item.trim().to_ascii_lowercase();
            if let Some(scheme) = lower.strip_prefix("x-scheme-handler/")
                && !scheme.is_empty()
                && !schemes.iter().any(|s| s == scheme)
            {
                schemes.push(scheme.to_string());
            }
        }
    }

    let categories = main.get("Categories").map_or("", String::as_str);
    let per_collection = categories
        .split(';')
        .any(|category| matches!(category.trim(), "WebBrowser" | "FileManager"));

    let mut actions = BTreeMap::new();
    let mut action_execs = HashMap::new();
    if let Some(action_list) = main.get("Actions") {
        for action_id in action_list
            .split(';')
            .map(str::trim)
            .filter(|s| !s.is_empty())
        {
            if let Some(group) = groups.get(&format!("Desktop Action {action_id}")) {
                let action_name = localized_value(group, "Name", locales);
                let action_exec = group
                    .get("Exec")
                    .map(|v| unescape_desktop_string(v))
                    .unwrap_or_default();
                if !action_name.is_empty() && !action_exec.is_empty() {
                    actions.insert(action_id.to_string(), action_name);
                    action_execs.insert(action_id.to_string(), action_exec);
                }
            }
        }
    }

    let can_launch = !exec.trim().is_empty();
    Some(DesktopEntry {
        app: Arc::new(Application {
            id: id.to_string(),
            name,
            icon,
            startup_class,
            schemes,
            actions,
            can_launch,
            listed,
            per_collection,
        }),
        path: path.to_path_buf(),
        exec,
        working_dir,
        terminal,
        action_execs,
    })
}

fn show_in_desktops(main: &HashMap<String, String>, desktops: &[String]) -> bool {
    if let Some(only) = main.get("OnlyShowIn") {
        let allowed: Vec<&str> = only
            .split(';')
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .collect();
        if !allowed.is_empty() && !desktops.iter().any(|d| allowed.contains(&d.as_str())) {
            return false;
        }
    }
    if let Some(not) = main.get("NotShowIn") {
        let denied: Vec<&str> = not
            .split(';')
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .collect();
        if desktops.iter().any(|d| denied.contains(&d.as_str())) {
            return false;
        }
    }
    true
}

fn exec_accepts_url(exec: &str) -> bool {
    let tokens = split_exec_tokens(exec);
    for token in &tokens {
        if matches!(token.as_str(), "%U" | "%u" | "%F" | "%f")
            || token.eq_ignore_ascii_case("--new-window")
            || token.eq_ignore_ascii_case("-new-window")
        {
            return true;
        }
        let mut chars = token.chars();
        while let Some(ch) = chars.next() {
            if ch == '%' {
                match chars.next() {
                    Some('%') => {}
                    Some('u' | 'f') => return true,
                    _ => {}
                }
            }
        }
    }
    false
}

pub fn expand_exec(
    exec: &str,
    urls: &[&str],
    icon: &str,
    name: &str,
    desktop_path: &Path,
) -> Vec<String> {
    let raw_tokens = split_exec_tokens(exec);
    let mut out = Vec::new();
    let mut used_url_placeholder = false;
    for token in raw_tokens {
        match token.as_str() {
            "%U" => {
                used_url_placeholder = true;
                for url in urls {
                    out.push((*url).to_string());
                }
            }
            "%u" => {
                used_url_placeholder = true;
                if let Some(first) = urls.first() {
                    out.push((*first).to_string());
                }
            }
            "%F" => {
                used_url_placeholder = true;
                for url in urls {
                    out.push(url_to_file_or_str(url));
                }
            }
            "%f" => {
                used_url_placeholder = true;
                if let Some(first) = urls.first() {
                    out.push(url_to_file_or_str(first));
                }
            }
            "%i" => {
                if !icon.is_empty() {
                    out.push("--icon".to_string());
                    out.push(icon.to_string());
                }
            }
            "%c" => out.push(name.to_string()),
            "%k" => out.push(desktop_path.to_string_lossy().into_owned()),
            "%d" | "%D" | "%n" | "%N" | "%v" | "%m" => {}
            _ => {
                let mut expanded = String::with_capacity(token.len());
                let mut chars = token.chars().peekable();
                let mut drop_token = false;
                while let Some(ch) = chars.next() {
                    if ch == '%' {
                        match chars.next() {
                            Some('%') => expanded.push('%'),
                            Some('u') => {
                                used_url_placeholder = true;
                                if let Some(first) = urls.first() {
                                    expanded.push_str(first);
                                } else if token == "%u" {
                                    drop_token = true;
                                }
                            }
                            Some('f') => {
                                used_url_placeholder = true;
                                if let Some(first) = urls.first() {
                                    expanded.push_str(&url_to_file_or_str(first));
                                } else if token == "%f" {
                                    drop_token = true;
                                }
                            }
                            Some('c') => expanded.push_str(name),
                            Some('k') => {
                                expanded.push_str(&desktop_path.to_string_lossy());
                            }
                            Some('U' | 'F' | 'i' | 'd' | 'D' | 'n' | 'N' | 'v' | 'm') => {}
                            Some(other) => {
                                expanded.push('%');
                                expanded.push(other);
                            }
                            None => expanded.push('%'),
                        }
                    } else {
                        expanded.push(ch);
                    }
                }
                if !drop_token {
                    out.push(expanded);
                }
            }
        }
    }
    if !urls.is_empty() && !used_url_placeholder && !out.is_empty() {
        for url in urls {
            out.push((*url).to_string());
        }
    }
    out
}

fn url_to_file_or_str(input: &str) -> String {
    if let Ok(parsed) = url::Url::parse(input)
        && parsed.scheme() == "file"
        && let Ok(path) = parsed.to_file_path()
    {
        return path.to_string_lossy().into_owned();
    }
    input.to_string()
}

/// Split a command line into arguments. Like Plasma, replace an unquoted `~/` at the start of an
/// argument with the home folder.
fn split_exec_tokens(input: &str) -> Vec<String> {
    let mut tokens = Vec::new();
    let mut current = String::new();
    let mut in_token = false;
    let mut in_quotes = false;
    let mut chars = input.chars().peekable();

    while let Some(ch) = chars.next() {
        if in_quotes {
            match ch {
                '"' => in_quotes = false,
                '\\' => {
                    if let Some(next) = chars.next() {
                        current.push(next);
                    }
                }
                _ => current.push(ch),
            }
        } else {
            match ch {
                '"' => {
                    in_quotes = true;
                    in_token = true;
                }
                '\\' => {
                    in_token = true;
                    if let Some(next) = chars.next() {
                        current.push(next);
                    }
                }
                c if c.is_ascii_whitespace() => {
                    if in_token {
                        tokens.push(std::mem::take(&mut current));
                        in_token = false;
                    }
                }
                '~' if !in_token && chars.peek() == Some(&'/') => {
                    in_token = true;
                    current.push_str(&env::var("HOME").unwrap_or_else(|_| "~".to_string()));
                }
                _ => {
                    in_token = true;
                    current.push(ch);
                }
            }
        }
    }
    if in_token {
        tokens.push(current);
    }
    tokens
}

fn wrap_terminal(argv: &[String]) -> (String, Vec<String>) {
    if let Ok(term) = env::var("TERMINAL")
        && !term.is_empty()
        && executable_exists(&term)
    {
        let mut args = vec!["-e".to_string()];
        args.extend(argv.iter().cloned());
        return (term, args);
    }
    for candidate in ["konsole", "xdg-terminal-exec", "xterm"] {
        if executable_exists(candidate) {
            let mut args = if candidate == "xdg-terminal-exec" {
                Vec::new()
            } else {
                vec!["-e".to_string()]
            };
            args.extend(argv.iter().cloned());
            return (candidate.to_string(), args);
        }
    }
    (argv[0].clone(), argv[1..].to_vec())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn notices_applications_in_folders_that_appear_later() {
        let root = env::temp_dir().join(format!("dc-watch-{}", Uuid::new_v4().simple()));
        fs::create_dir_all(&root).unwrap();
        let dirs = [root.join("share/applications")];
        let watcher = Inotify::new().unwrap();
        let noticed = |watched: &Watched| {
            watcher
                .changes()
                .iter()
                .any(|change| watched.concerns(change))
        };

        let watched = Watched::start(&watcher, &dirs);
        fs::write(root.join("unrelated"), "").unwrap();
        assert!(!noticed(&watched));
        fs::create_dir_all(dirs[0].join("vendor")).unwrap();
        assert!(noticed(&watched));

        let watched = Watched::start(&watcher, &dirs);
        fs::write(dirs[0].join("mimeinfo.cache"), "").unwrap();
        assert!(!noticed(&watched));
        fs::write(dirs[0].join("vendor/app.desktop"), "").unwrap();
        assert!(noticed(&watched));
        fs::remove_file(dirs[0].join("vendor/app.desktop")).unwrap();
        assert!(noticed(&watched));

        let mut listing = Listing::default();
        fs::write(dirs[0].join("vendor/app.desktop"), "").unwrap();
        listing.add(&dirs[0], &dirs[0], 0);
        assert_eq!(listing.files[0].0, "vendor-app.desktop");
        fs::remove_dir_all(&root).unwrap();
    }

    #[test]
    fn names_scopes_like_other_desktops_do() {
        assert_eq!(
            scope_name("org.example.My-App.desktop", "42"),
            "app-org.example.My\\x2dApp-42.scope"
        );
        let name = scope_name(&"\u{65e5}".repeat(60), &"0".repeat(32));
        assert!(name.len() <= 255, "{name}");
        assert!(
            name.ends_with(&format!("\\x97-{}.scope", "0".repeat(32))),
            "{name}"
        );
    }

    #[test]
    fn replaces_the_home_folder_only_where_a_shell_would() {
        let home = env::var("HOME").unwrap();
        assert_eq!(
            split_exec_tokens(r#"~/bin/app "~/literal" a~/b --file=~/c"#),
            [
                format!("{home}/bin/app"),
                "~/literal".to_string(),
                "a~/b".to_string(),
                "--file=~/c".to_string(),
            ]
        );
    }
}
