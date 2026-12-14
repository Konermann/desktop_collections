use super::model::{
    Application, DESKTOP_FILE_ID, Inventory, Preferences, Workspace, find_collection, local_window,
};
use std::collections::{HashMap, HashSet};
use url::Url;
use uuid::Uuid;

const ROUTE_SCHEME: &str = "desktop-collections";
const EDITOR_SCHEMES: [&str; 3] = ["vscode", "vscodium", "cursor"];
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

fn percent_decode_lossy(input: &str) -> String {
    let bytes = input.as_bytes();
    let mut out = Vec::with_capacity(bytes.len());
    let mut i = 0;
    while i < bytes.len() {
        if bytes[i] == b'%'
            && i + 2 < bytes.len()
            && let (Some(h), Some(l)) = (from_hex(bytes[i + 1]), from_hex(bytes[i + 2]))
        {
            out.push((h << 4) | l);
            i += 3;
            continue;
        }
        out.push(bytes[i]);
        i += 1;
    }
    String::from_utf8_lossy(&out).into_owned()
}

fn from_hex(byte: u8) -> Option<u8> {
    match byte {
        b'0'..=b'9' => Some(byte - b'0'),
        b'a'..=b'f' => Some(byte - b'a' + 10),
        b'A'..=b'F' => Some(byte - b'A' + 10),
        _ => None,
    }
}

fn has_valid_percent_escapes(input: &str) -> bool {
    let bytes = input.as_bytes();
    let mut i = 0;
    while i < bytes.len() {
        if bytes[i] == b'%' {
            if i + 2 >= bytes.len()
                || from_hex(bytes[i + 1]).is_none()
                || from_hex(bytes[i + 2]).is_none()
            {
                return false;
            }
            i += 3;
        } else {
            i += 1;
        }
    }
    true
}

fn validate_url(value: &str) -> Option<Url> {
    if value.len() > 16384
        || !has_valid_percent_escapes(value)
        || has_control(value)
        || has_control(&percent_decode_lossy(value))
    {
        return None;
    }
    // Reject leading/trailing ASCII whitespace (QUrl::StrictMode rejects whitespace)
    if value.trim() != value || value.chars().any(|c| c.is_whitespace()) {
        return None;
    }
    let url = Url::parse(value).ok()?;
    if url.scheme().is_empty() {
        return None;
    }
    Some(url)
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
        let decoded = percent_decode_lossy(part);
        if decoded == "." || decoded == ".." || decoded.contains('/') || decoded.contains('\\') {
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
            let decoded_target = percent_decode_lossy(parts[0]);
            if let Some(rest) = decoded_target.strip_prefix("ssh-remote+") {
                !rest.is_empty()
                    && rest.len() <= 255
                    && rest.bytes().all(|b| {
                        b.is_ascii_alphanumeric()
                            || matches!(b, b'.' | b'_' | b'@' | b':' | b'[' | b']' | b'-')
                    })
            } else {
                false
            }
        }
        _ => false,
    }
}

fn browser_family(app: &Application) -> &'static str {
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

fn explicit_route(raw: &str, url: &Url, preferences: &Preferences, inventory: &Inventory) -> Link {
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
        fallback_app: String::new(),
        collection: preferences.active.clone(),
        payload: String::new(),
        error: String::new(),
    };
    let mut seen = HashSet::new();
    let mut payload_url: Option<Url> = None;

    if let Some(query) = url.query()
        && !query.is_empty()
    {
        for pair in query.split('&') {
            let (raw_k, raw_v) = pair.split_once('=').unwrap_or((pair, ""));
            let name = percent_decode_lossy(raw_k);
            let value = percent_decode_lossy(raw_v);
            if (name != "collection" && name != "url") || !seen.insert(name.clone()) {
                return Link {
                    error: "Invalid application link parameter.".to_string(),
                    ..Link::default()
                };
            }
            if name == "collection" {
                link.collection = value;
            } else {
                let Some(validated) = validate_url(&value) else {
                    return Link {
                        error: "Invalid application link payload.".to_string(),
                        ..Link::default()
                    };
                };
                if validated.scheme() == ROUTE_SCHEME {
                    return Link {
                        error: "Invalid application link payload.".to_string(),
                        ..Link::default()
                    };
                }
                link.payload = validated.to_string();
                payload_url = Some(validated);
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
    if let Some(payload) = &payload_url
        && preferences.sanitize
        && !app
            .schemes
            .iter()
            .any(|scheme| scheme.eq_ignore_ascii_case(payload.scheme()))
    {
        return Link {
            error: "The selected application does not declare this URL scheme.".to_string(),
            ..Link::default()
        };
    }
    link
}

pub fn editor_scheme(app: &Application) -> Option<&'static str> {
    EDITOR_SCHEMES.into_iter().find(|&scheme| {
        app.schemes
            .iter()
            .any(|declared| declared.eq_ignore_ascii_case(scheme))
    })
}

pub fn is_browser(app: &Application) -> bool {
    app.schemes.iter().any(|s| s.eq_ignore_ascii_case("http"))
        && app.schemes.iter().any(|s| s.eq_ignore_ascii_case("https"))
        && !app.id.starts_with("chrome-")
        && !app.id.starts_with("msedge-")
}

pub fn route_link(
    input: &str,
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
        return explicit_route(input, &url, preferences, inventory);
    }
    let web = url.scheme() == "http" || url.scheme() == "https";
    let editor = EDITOR_SCHEMES.contains(&url.scheme());
    if (!web && !editor)
        || (web
            && (url.host_str().is_none_or(str::is_empty)
                || !url.username().is_empty()
                || url.password().is_some()
                || raw_authority(input).is_some_and(|auth| auth.contains('@'))))
        || (editor && preferences.sanitize && !safe_editor_url(input, &url))
    {
        return Link {
            error: "This link format cannot be routed.".to_string(),
            ..Link::default()
        };
    }

    let collection = find_collection(preferences, &preferences.active);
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

    for app in inventory.apps.values() {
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
        if rank >= 0 {
            choices.push((rank, app));
        }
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
    let mut delivery = url.clone();
    if editor
        && !chosen
            .schemes
            .iter()
            .any(|s| s.eq_ignore_ascii_case(url.scheme()))
        && let Some(target_scheme) = editor_scheme(chosen)
    {
        let _ = delivery.set_scheme(target_scheme);
    }

    Link {
        app: chosen.id.clone(),
        fallback_app,
        collection: preferences.active.clone(),
        payload: delivery.to_string(),
        error: String::new(),
    }
}
