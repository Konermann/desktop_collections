use super::model::{
    Application, DESKTOP_FILE_ID, Inventory, Preferences, Workspace, find_collection, local_window,
};
use super::preferences::read_json;
use serde_json::Value;
use std::collections::{HashMap, HashSet};
use std::path::Path;
use url::Url;
use uuid::Uuid;

/// Linux passes at most 128 KiB in one program argument. The rest is room for a prefix like `--url=`.
pub const MAX_WEB_LINK: usize = 127 * 1024;
/// Limit for application and editor links.
const MAX_LINK: usize = 16 * 1024;
const ROUTE_SCHEME: &str = "desktop-collections";
/// Editors that share links with each other.
const EDITOR_SCHEMES: [&str; 3] = ["vscode", "vscodium", "cursor"];
/// Hosts of links that mean the same in every editor: a file, a setting or a folder on a server.
const SHARED_EDITOR_HOSTS: [&str; 3] = ["file", "settings", "vscode-remote"];
/// Other editors based on VS Code. Their links can reach extensions in the same way.
const OTHER_EDITOR_SCHEMES: [&str; 7] = [
    "code-oss",
    "antigravity",
    "kiro",
    "positron",
    "trae",
    "void",
    "windsurf",
];
/// Schemes that read local files or run script, whatever the target application declares.
const BLOCKED_PAYLOAD_SCHEMES: [&str; 4] = ["file", "javascript", "data", "blob"];
const BROWSER_FAMILIES: [&str; 7] = [
    "firefox", "chromium", "chrome", "brave", "vivaldi", "opera", "edge",
];

#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct Link {
    pub app: String,
    pub fallback_app: String,
    pub collection: String,
    pub payload: String,
    pub error: String,
    /// The link asks an editor or one of its extensions to do something. Sign-ins arrive this way, so
    /// the user decides.
    pub needs_consent: bool,
}

fn is_control_or_format(ch: char) -> bool {
    if ch.is_control() {
        return true;
    }
    matches!(
        ch as u32,
        0x00AD
            | 0x0600..=0x0605
            | 0x061C
            | 0x06DD
            | 0x070F
            | 0x0890..=0x0891
            | 0x08E2
            | 0x180E
            | 0x200B..=0x200F
            | 0x202A..=0x202E
            | 0x2060..=0x2064
            | 0x2066..=0x206F
            | 0xFEFF
            | 0xFFF9..=0xFFFB
            | 0x110BD
            | 0x110CD
            | 0x13430..=0x1343F
            | 0x1BCA0..=0x1BCA3
            | 0x1D173..=0x1D17A
            | 0xE0001
            | 0xE0020..=0xE007F
    )
}

fn has_control(text: &str) -> bool {
    text.chars().any(is_control_or_format)
}

/// Decode percent escapes. `None` means that an escape is malformed or that the result is not text.
fn percent_decode(input: &str) -> Option<String> {
    let mut bytes = input.bytes();
    let mut out = Vec::with_capacity(input.len());
    while let Some(byte) = bytes.next() {
        out.push(if byte == b'%' {
            hex_digit(bytes.next()?)? << 4 | hex_digit(bytes.next()?)?
        } else {
            byte
        });
    }
    String::from_utf8(out).ok()
}

fn hex_digit(byte: u8) -> Option<u8> {
    char::from(byte).to_digit(16).map(|digit| digit as u8)
}

/// Whether a browser opens this: a website or a page on this computer.
fn is_web(url: &Url) -> bool {
    matches!(url.scheme(), "http" | "https" | "file")
}

/// Browsers check web links themselves. This app can be the default browser, so a link refused here
/// is a dead click: only refuse what is no web address or cannot be passed on.
fn valid_web_url(value: &str, url: &Url) -> bool {
    // Files have no host. `localhost` is gone after parsing, and another host is another computer.
    let has_host = url.host_str().is_some_and(|host| !host.is_empty());
    !value.chars().any(char::is_control)
        && has_host == (url.scheme() != "file")
        && url.as_str().len() <= MAX_WEB_LINK
}

fn validate_url(value: &str) -> Option<Url> {
    let url = Url::parse(value).ok()?;
    let valid = if is_web(&url) {
        valid_web_url(value, &url)
    } else {
        // KDE decodes `%20` before it passes a link on.
        value.len() <= MAX_LINK
            && !value.contains(|c: char| c.is_whitespace() && c != ' ')
            && !has_control(value)
            // An address that is no text once decoded could hide control characters. The parts of
            // an application link are decoded and checked one by one instead.
            && (url.scheme() == ROUTE_SCHEME
                || percent_decode(value).is_some_and(|decoded| !has_control(&decoded)))
    };
    valid.then_some(url)
}

fn raw_encoded_path(raw: &str) -> Option<&str> {
    let (_, rest) = raw.split_once("://")?;
    let before_qf = rest.split(['?', '#']).next().unwrap_or(rest);
    let slash_idx = before_qf.find('/')?;
    Some(&before_qf[slash_idx..])
}

fn raw_authority(raw: &str) -> Option<&str> {
    let (_, rest) = raw.split_once("://")?;
    let end = rest.find(['/', '?', '#']).unwrap_or(rest.len());
    Some(&rest[..end])
}

fn safe_editor_url(raw: &str, url: &Url) -> bool {
    if !url.username().is_empty()
        || url.password().is_some()
        || raw_authority(raw).is_some_and(|auth| auth.contains('@'))
        || url.port().is_some()
        || url.query().is_some()
        || url.fragment().is_some()
    {
        return false;
    }
    let Some(encoded_path) = raw_encoded_path(raw) else {
        return false;
    };
    let parts: Vec<&str> = encoded_path.split('/').filter(|p| !p.is_empty()).collect();
    if parts.is_empty() {
        return false;
    }
    for part in &parts {
        let safe = percent_decode(part)
            .is_some_and(|name| name != "." && name != ".." && !name.contains(['/', '\\']));
        if !safe {
            return false;
        }
    }
    let host = url.host_str().map(str::to_ascii_lowercase);
    match host.as_deref() {
        Some("file") => true,
        Some("settings") => {
            parts.len() == 1
                && !parts[0].is_empty()
                && parts[0].len() <= 256
                && parts[0]
                    .bytes()
                    .all(|b| b.is_ascii_alphanumeric() || matches!(b, b'.' | b'_' | b'-'))
        }
        Some("vscode-remote") => {
            let target = percent_decode(parts[0]).unwrap_or_default();
            target.strip_prefix("ssh-remote+").is_some_and(|server| {
                !server.is_empty()
                    && server.len() <= 255
                    && server.bytes().all(|b| {
                        b.is_ascii_alphanumeric()
                            || matches!(b, b'.' | b'_' | b'@' | b':' | b'[' | b']' | b'-')
                    })
            })
        }
        _ => false,
    }
}

/// Whether links with this scheme can reach extensions of an editor based on VS Code. This includes
/// variants such as `vscode-insiders`.
fn is_editor_scheme(scheme: &str) -> bool {
    EDITOR_SCHEMES
        .iter()
        .chain(&OTHER_EDITOR_SCHEMES)
        .filter_map(|editor| scheme.strip_prefix(editor))
        .any(|variant| variant.is_empty() || variant.starts_with('-'))
}

/// Whether an application link may hand this address to an application.
fn safe_payload(raw: &str, url: &Url, app: &Application) -> bool {
    let scheme = url.scheme();
    declares(app, scheme) && (!is_editor_scheme(scheme) || safe_editor_url(raw, url))
}

/// Whether this browser is based on Chrome. All of them understand the same options.
pub fn opens_like_chrome(app: &Application) -> bool {
    is_browser(app) && !matches!(browser_family(app), "firefox" | "other")
}

pub fn browser_family(app: &Application) -> &'static str {
    for candidate in [&app.id, &app.name, &app.startup_class] {
        if candidate.is_empty() {
            continue;
        }
        let lower = candidate.to_ascii_lowercase();
        for family in BROWSER_FAMILIES {
            if lower.contains(family) {
                return family;
            }
        }
    }
    "other"
}

fn fallback_target<'a>(
    fallbacks: &'a HashMap<String, String>,
    scheme: &str,
    web: bool,
) -> Option<&'a str> {
    if let Some(value) = fallbacks.get(scheme).filter(|v| !v.is_empty()) {
        return Some(value.as_str());
    }
    if web {
        let sibling = if scheme == "https" { "http" } else { "https" };
        fallbacks
            .get(sibling)
            .filter(|v| !v.is_empty())
            .map(String::as_str)
    } else {
        EDITOR_SCHEMES
            .into_iter()
            .filter(|&candidate| candidate != scheme)
            .find_map(|candidate| {
                fallbacks
                    .get(candidate)
                    .filter(|v| !v.is_empty())
                    .map(String::as_str)
            })
    }
}

fn explicit_route(
    raw: &str,
    url: &Url,
    collection: &str,
    preferences: &Preferences,
    inventory: &Inventory,
) -> Link {
    let encoded_path = raw_encoded_path(raw).unwrap_or("");
    let pieces: Vec<&str> = encoded_path.split('/').collect();
    let route_uuid = if pieces.len() == 2 {
        Uuid::parse_str(pieces[1]).ok().filter(|u| !u.is_nil())
    } else {
        None
    };
    let route_key = route_uuid.map(|u| u.hyphenated().to_string());
    let Some(app_id) = route_key
        .as_deref()
        .filter(|_| {
            raw_authority(raw).is_some_and(|authority| authority.eq_ignore_ascii_case("open"))
                && url.fragment().is_none()
        })
        .and_then(|key| preferences.routes.get(key))
    else {
        return Link {
            error: "Unknown application link.".to_string(),
            ..Link::default()
        };
    };

    let mut link = Link {
        app: app_id.clone(),
        collection: collection.to_string(),
        ..Link::default()
    };
    let mut seen = HashSet::new();
    let mut payload: Option<(String, Url)> = None;

    if let Some(query) = url.query()
        && !query.is_empty()
    {
        for pair in query.split('&') {
            let (raw_name, raw_value) = pair.split_once('=').unwrap_or((pair, ""));
            let name = percent_decode(raw_name).unwrap_or_default();
            let value = percent_decode(raw_value).unwrap_or_default();
            if (name != "collection" && name != "url") || !seen.insert(name.clone()) {
                return Link {
                    error: "Invalid application link parameter.".to_string(),
                    ..Link::default()
                };
            }
            if name == "collection" {
                link.collection = value;
            } else {
                let Some(target) =
                    validate_url(&value).filter(|target| target.scheme() != ROUTE_SCHEME)
                else {
                    return Link {
                        error: "Invalid application link payload.".to_string(),
                        ..Link::default()
                    };
                };
                link.payload = target.to_string();
                payload = Some((value, target));
            }
        }
    }

    let self_desktop = format!("{DESKTOP_FILE_ID}.desktop");
    let Some(app) = inventory.apps.get(&link.app) else {
        return Link {
            error: "The link target is unavailable.".to_string(),
            ..Link::default()
        };
    };
    if !app.can_launch
        || app.id == self_desktop
        || find_collection(preferences, &link.collection).is_none()
    {
        return Link {
            error: "The link target is unavailable.".to_string(),
            ..Link::default()
        };
    }
    if let Some((raw, target)) = &payload
        && (BLOCKED_PAYLOAD_SCHEMES.contains(&target.scheme())
            || (preferences.sanitize && !safe_payload(raw, target, app)))
    {
        return Link {
            error: "This application cannot open the address in the link.".to_string(),
            ..Link::default()
        };
    }
    link
}

fn declares(app: &Application, scheme: &str) -> bool {
    app.schemes
        .iter()
        .any(|declared| declared.eq_ignore_ascii_case(scheme))
}

pub fn editor_scheme(app: &Application) -> Option<&'static str> {
    EDITOR_SCHEMES
        .into_iter()
        .find(|&scheme| declares(app, scheme))
}

/// Whether only an editor with the scheme of this link understands it, for example the end of a
/// sign-in in one of its extensions.
fn is_for_one_editor(url: &Url) -> bool {
    EDITOR_SCHEMES.contains(&url.scheme())
        && !url.host_str().is_some_and(|host| {
            SHARED_EDITOR_HOSTS
                .iter()
                .any(|shared| host.eq_ignore_ascii_case(shared))
        })
}

/// The address of a link as this app knows it. Editors share their links except for the scheme.
pub fn address_for(app: &Application, address: &Url) -> String {
    let mut address = address.clone();
    let scheme = address.scheme();
    if EDITOR_SCHEMES.contains(&scheme)
        && !declares(app, scheme)
        && let Some(own) = editor_scheme(app)
    {
        let _ = address.set_scheme(own);
    }
    address.into()
}

/// The apps that opened links before this one, by scheme.
pub fn previous_apps(state_dir: &Path) -> HashMap<String, String> {
    let state = read_json(&state_dir.join("links-state.json"));
    let apps = state.object.get("fallbacks").and_then(Value::as_object);
    apps.into_iter()
        .flatten()
        .filter_map(|(scheme, app)| Some((scheme.clone(), app.as_str()?.to_string())))
        .collect()
}

pub fn is_browser(app: &Application) -> bool {
    declares(app, "http")
        && declares(app, "https")
        && !app.id.starts_with("chrome-")
        && !app.id.starts_with("msedge-")
}

/// The preferences as they would be if the user had not chosen a browser or an editor anywhere.
pub fn without_link_choices(preferences: &Preferences) -> Preferences {
    let mut undecided = preferences.clone();
    for entry in &mut undecided.collections {
        entry.browser.clear();
        entry.editor.clear();
    }
    undecided
}

/// The app that opens web links or editor links in a collection without a choice. Nothing if the kinds
/// of links go to different apps.
pub fn automatic_app(
    editor: bool,
    collection: &str,
    undecided: &Preferences,
    workspace: &Workspace,
    inventory: &Inventory,
    fallbacks: &HashMap<String, String>,
) -> Option<String> {
    let links = if editor {
        EDITOR_SCHEMES
            .map(|scheme| format!("{scheme}://file/a"))
            .to_vec()
    } else {
        vec!["https://localhost".to_string()]
    };
    let mut apps = links
        .iter()
        .map(|link| route_link(link, collection, undecided, workspace, inventory, fallbacks).app);
    let app = apps.next().filter(|app| !app.is_empty())?;
    apps.all(|other| other == app).then_some(app)
}

/// Choose the app for a link that was clicked in this collection.
pub fn route_link(
    input: &str,
    clicked_in: &str,
    preferences: &Preferences,
    workspace: &Workspace,
    inventory: &Inventory,
    fallbacks: &HashMap<String, String>,
) -> Link {
    let Some(url) = validate_url(input) else {
        return Link {
            error: "Invalid or oversized link.".to_string(),
            ..Link::default()
        };
    };
    if url.scheme() == ROUTE_SCHEME {
        return explicit_route(input, &url, clicked_in, preferences, inventory);
    }
    let web = is_web(&url);
    let editor = EDITOR_SCHEMES.contains(&url.scheme());
    let for_one_editor = is_for_one_editor(&url);
    if !web && !editor {
        return Link {
            error: "This link format cannot be routed.".to_string(),
            ..Link::default()
        };
    }

    let collection = find_collection(preferences, clicked_in);
    let preferred = collection
        .map(|c| {
            if web {
                c.browser.as_str()
            } else {
                c.editor.as_str()
            }
        })
        .unwrap_or("");
    let fallback_id = fallback_target(fallbacks, url.scheme(), web);
    let self_desktop = format!("{DESKTOP_FILE_ID}.desktop");
    let mut choices: Vec<(i32, &Application)> = Vec::new();
    let default_rule = super::model::AppRule::default();

    for app in inventory.apps.values().map(AsRef::as_ref) {
        if !app.can_launch
            || app.id == self_desktop
            || (if web {
                !is_browser(app)
            } else {
                editor_scheme(app).is_none()
            })
        {
            continue;
        }
        let rule = preferences.apps.get(&app.id).unwrap_or(&default_rule);
        let mut rank = -1;
        if app.id == preferred {
            rank = 0;
        } else if let Some(col) = collection
            && rule.collections.contains(&col.id)
        {
            if editor
                || preferences.browser_family == "any"
                || browser_family(app) == preferences.browser_family
            {
                rank = 1;
            } else if preferences.browser_fallback {
                rank = 2;
            }
        } else if editor && rule.quick {
            rank = 3;
        }
        if rank < 0 && fallback_id == Some(app.id.as_str()) {
            rank = 4;
        }
        if rank < 0 && for_one_editor && declares(app, url.scheme()) {
            rank = 5;
        }
        if rank >= 0 {
            choices.push((rank, app));
        }
    }
    let understands = |(_, app): &(i32, &Application)| declares(app, url.scheme());
    if for_one_editor && choices.iter().any(understands) {
        choices.retain(understands);
    }

    if choices.is_empty() {
        return Link {
            error: "Choose a compatible link target in Settings.".to_string(),
            ..Link::default()
        };
    }

    let has_local_window = |app_id: &str| {
        let Some(col) = collection else {
            return false;
        };
        inventory
            .windows_for_app
            .get(app_id)
            .is_some_and(|window_ids| {
                window_ids.iter().any(|window_id| {
                    inventory
                        .windows
                        .get(window_id)
                        .is_some_and(|window| local_window(window, col, workspace))
                })
            })
    };

    choices.sort_by(|(ra, a), (rb, b)| {
        ra.cmp(rb)
            .then_with(|| has_local_window(&b.id).cmp(&has_local_window(&a.id)))
            .then_with(|| {
                let a_running = inventory.windows_for_app.contains_key(&a.id);
                let b_running = inventory.windows_for_app.contains_key(&b.id);
                b_running.cmp(&a_running)
            })
            .then_with(|| a.id.cmp(&b.id))
    });

    let chosen = choices[0].1;
    let fallback_app = fallback_id
        .filter(|&id| {
            id != chosen.id
                && id != self_desktop
                && inventory.apps.get(id).is_some_and(|app| {
                    app.can_launch
                        && if web {
                            is_browser(app)
                        } else {
                            editor_scheme(app).is_some()
                        }
                })
        })
        .unwrap_or("")
        .to_string();

    Link {
        app: chosen.id.clone(),
        fallback_app,
        collection: clicked_in.to_string(),
        payload: address_for(chosen, &url),
        error: String::new(),
        needs_consent: editor && preferences.sanitize && !safe_editor_url(input, &url),
    }
}
