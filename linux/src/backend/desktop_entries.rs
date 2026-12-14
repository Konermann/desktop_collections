use super::model::{Application, DESKTOP_FILE_ID};
use std::collections::{BTreeMap, HashMap, HashSet};
use std::env;
use std::ffi::CString;
use std::fs;
use std::os::unix::fs::PermissionsExt;
use std::os::unix::process::CommandExt;
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};
use std::thread;
use std::time::{Duration, Instant};

#[derive(Clone, Debug)]
pub struct DesktopEntry {
    pub app: Application,
    pub path: PathBuf,
    pub exec: String,
    pub working_dir: String,
    pub terminal: bool,
    pub action_execs: HashMap<String, String>,
}

#[derive(Clone, Debug, Default)]
pub struct DesktopCatalog {
    pub apps: HashMap<String, Application>,
    pub entries: HashMap<String, DesktopEntry>,
}

impl DesktopCatalog {
    pub fn scan() -> Self {
        let mut apps = HashMap::new();
        let mut entries = HashMap::new();
        let mut seen = HashSet::new();
        let locales = preferred_locales();
        let desktops = current_desktops();
        let self_id = format!("{DESKTOP_FILE_ID}.desktop");
        let handler_id = format!("{DESKTOP_FILE_ID}.LinkHandler.desktop");

        for dir in application_dirs() {
            if !dir.is_dir() {
                continue;
            }
            let mut files = Vec::new();
            collect_desktop_files(&dir, &dir, &mut files);
            files.sort_by(|a, b| a.0.cmp(&b.0));

            for (id, path) in files {
                if !seen.insert(id.clone()) {
                    continue;
                }
                if !id.ends_with(".desktop")
                    || id.contains('/')
                    || id == self_id
                    || id == handler_id
                {
                    continue;
                }
                if let Some(entry) = parse_desktop_file(&id, &path, &locales, &desktops) {
                    apps.insert(id.clone(), entry.app.clone());
                    entries.insert(id, entry);
                }
            }
        }
        Self { apps, entries }
    }

    pub fn new_window_action(&self, app_id: &str, preferred: &str) -> String {
        let Some(app) = self.apps.get(app_id) else {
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
        let Some(exec) = self
            .entries
            .get(app_id)
            .and_then(|entry| entry.action_execs.get(action_id))
        else {
            return false;
        };
        exec_accepts_url(exec)
    }

    pub fn launch(
        &self,
        app_id: &str,
        action_id: &str,
        url: &str,
        activation_token: &str,
    ) -> Result<u32, String> {
        let Some(entry) = self.entries.get(app_id) else {
            return Err("This application has no launchable desktop entry.".to_string());
        };
        if !entry.app.can_launch {
            return Err("This application has no launchable desktop entry.".to_string());
        }
        let exec_template = if !action_id.is_empty() {
            entry
                .action_execs
                .get(action_id)
                .map(String::as_str)
                .unwrap_or(&entry.exec)
        } else {
            &entry.exec
        };
        let urls: Vec<&str> = if url.is_empty() { vec![] } else { vec![url] };
        let argv = expand_exec(
            exec_template,
            &urls,
            &entry.app.icon,
            &entry.app.name,
            &entry.path,
        );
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
            .map(|child| child.id())
            .map_err(|err| format!("Could not launch {}: {err}", entry.app.name))
    }
}

pub fn spawn_application_watcher(notify: async_channel::Sender<()>) {
    thread::Builder::new()
        .name("dc-app-watch".to_string())
        .spawn(move || watch_application_dirs(notify))
        .ok();
}

fn watch_application_dirs(notify: async_channel::Sender<()>) {
    let fd = unsafe { libc::inotify_init1(libc::IN_NONBLOCK | libc::IN_CLOEXEC) };
    if fd < 0 {
        return;
    }
    let mask = libc::IN_CREATE
        | libc::IN_DELETE
        | libc::IN_MOVED_FROM
        | libc::IN_MOVED_TO
        | libc::IN_CLOSE_WRITE
        | libc::IN_ATTRIB;

    let mut watched = HashSet::new();
    for dir in application_dirs() {
        for candidate in [Some(dir.as_path()), dir.parent()] {
            if let Some(path) = candidate
                && path.is_dir()
                && watched.insert(path.to_path_buf())
                && let Ok(c_path) = CString::new(path.as_os_str().as_encoded_bytes())
            {
                unsafe {
                    libc::inotify_add_watch(fd, c_path.as_ptr(), mask);
                }
            }
        }
    }

    let mut buf = [0u8; 4096];
    let mut pending_since: Option<Instant> = None;
    loop {
        let timeout_ms = if pending_since.is_some() { 100 } else { 2000 };
        let mut pfd = libc::pollfd {
            fd,
            events: libc::POLLIN,
            revents: 0,
        };
        let rc = unsafe { libc::poll(&mut pfd, 1, timeout_ms) };
        if rc > 0 && (pfd.revents & libc::POLLIN) != 0 {
            loop {
                let n = unsafe { libc::read(fd, buf.as_mut_ptr().cast(), buf.len()) };
                if n <= 0 {
                    break;
                }
                pending_since.get_or_insert_with(Instant::now);
            }
        }
        if let Some(since) = pending_since
            && since.elapsed() >= Duration::from_millis(300)
        {
            pending_since = None;
            if notify.try_send(()).is_err() && notify.is_closed() {
                break;
            }
        }
        if notify.is_closed() {
            break;
        }
    }
    unsafe {
        libc::close(fd);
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

fn collect_desktop_files(root: &Path, current: &Path, out: &mut Vec<(String, PathBuf)>) {
    let Ok(read_dir) = fs::read_dir(current) else {
        return;
    };
    for entry in read_dir.flatten() {
        let path = entry.path();
        if path.is_dir() {
            collect_desktop_files(root, &path, out);
        } else if path.extension().and_then(|e| e.to_str()) == Some("desktop")
            && let Ok(rel) = path.strip_prefix(root)
        {
            let id = rel
                .components()
                .map(|c| c.as_os_str().to_string_lossy().into_owned())
                .collect::<Vec<_>>()
                .join("-");
            out.push((id, path));
        }
    }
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
        app: Application {
            id: id.to_string(),
            name,
            icon,
            startup_class,
            schemes,
            actions,
            can_launch,
            listed,
        },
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
