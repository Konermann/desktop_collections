//! The page Shortcuts: each one as key caps. A click on them records new keys.
use super::icons::Symbol;
use super::text_field::{TextField, TextFieldOptions};
use super::widgets::{
    Help, button, clear, column, command, control, group, icon_button, label, row, secondary,
    setting, switch,
};
use super::{FieldTarget, Settings};
use crate::platform::{Shortcut, ShortcutResult, UiCommand};
use crate::style::{MEDIUM, Palette};
use gpui::{
    AnyElement, Context, Div, Entity, KeyDownEvent, Keystroke, SharedString, Window, div,
    prelude::*, px,
};

/// The keys while the switcher is open. They cannot be changed.
const FIXED: [(&str, &[&str]); 9] = [
    ("Select an app", &["Tab", "←", "→"]),
    ("Look into another collection", &["↑", "↓"]),
    ("Jump to Quick Access", &["Alt"]),
    ("Search", &["Any Letter"]),
    ("Open the app", &["Return"]),
    ("Select app 1 to 10", &["1", "…", "0"]),
    ("Move the window to its desktop", &["Ctrl", "M"]),
    ("Show the window on all desktops", &["Ctrl", "P"]),
    ("Close", &["Esc"]),
];

/// The names here are shorter than the ones that KDE shows in its own settings.
fn name(entry: &Shortcut) -> String {
    match entry.id.as_str() {
        "switcher" => "Open the switcher".to_owned(),
        "next" => "Next collection".to_owned(),
        "previous" => "Previous collection".to_owned(),
        "restore" => "Show the desktops of this collection again".to_owned(),
        "settings" => "Open the settings".to_owned(),
        id => match id.strip_prefix("collection-") {
            Some(number) => format!("Collection {number}"),
            None => entry.label.clone(),
        },
    }
}

/// Splits a shortcut such as Meta+Ctrl+Up into its keys.
fn caps(shortcut: &str) -> Vec<String> {
    let (names, plus) = match shortcut.strip_suffix("++") {
        Some(names) => (names, true),
        None => (shortcut, shortcut == "+"),
    };
    let names = names.split('+').filter(|name| !name.is_empty());
    names
        .map(|name| match name {
            "Up" => "↑",
            "Down" => "↓",
            "Left" => "←",
            "Right" => "→",
            name => name,
        })
        .chain(plus.then_some("+"))
        .map(ToOwned::to_owned)
        .collect()
}

fn cap(name: impl Into<SharedString>, p: Palette) -> Div {
    div()
        .min_w(px(30.0))
        .h(px(27.0))
        .px(px(8.0))
        .flex()
        .items_center()
        .justify_center()
        .flex_shrink_0()
        .rounded(px(6.0))
        .border_1()
        .border_b_3()
        .border_color(p.track.alpha(0.75))
        .bg(p.control)
        .text_size(px(12.0))
        .font_weight(MEDIUM)
        .child(name.into())
}

fn keys(names: impl IntoIterator<Item = String>, p: Palette) -> Div {
    row()
        .gap(px(4.0))
        .children(names.into_iter().map(|name| cap(name, p)))
}

impl Settings {
    pub fn set_shortcut_result(
        &mut self,
        result: ShortcutResult,
        window: &mut Window,
        cx: &mut Context<Self>,
    ) {
        let typed = self.manual_shortcut == result.id;
        if result.ok {
            if typed {
                self.manual_shortcut.clear();
            }
            self.shortcut_feedback = None;
        } else {
            if typed && let Some(field) = self.fields.get(&format!("shortcut-{}", result.id)) {
                field.update(cx, |field, cx| field.focus_only(window, cx));
            }
            self.shortcut_feedback = Some(result);
        }
        cx.notify();
    }

    /// Takes the next keys for the shortcut that is recorded.
    pub fn record_key(&mut self, event: &KeyDownEvent, cx: &mut Context<Self>) {
        if self.recording.is_empty() {
            return;
        }
        let key = &event.keystroke;
        if key.key == "escape" && key.modifiers == gpui::Modifiers::default() {
            self.recording.clear();
            self.shortcut_feedback = None;
        } else if let Some(binding) = portable_key(key) {
            let id = std::mem::take(&mut self.recording);
            self.shortcut_feedback = None;
            self.send(UiCommand::ChangeShortcut {
                id,
                key: binding,
                force: false,
            });
        } else {
            self.shortcut_feedback = Some(ShortcutResult {
                id: self.recording.clone(),
                error: "Press a key together with Meta, Ctrl, Alt or Shift. Esc cancels.".into(),
                ..ShortcutResult::default()
            });
        }
        cx.stop_propagation();
        cx.notify();
    }

    fn stop_editing_shortcuts(&mut self) {
        self.recording.clear();
        self.manual_shortcut.clear();
        self.shortcut_feedback = None;
    }

    fn shortcut_field(
        &mut self,
        entry: &Shortcut,
        window: &mut Window,
        cx: &mut Context<Self>,
    ) -> Entity<TextField> {
        self.field(
            format!("shortcut-{}", entry.id),
            FieldTarget::ShortcutText(entry.id.clone()),
            &entry.key,
            "Keys of the shortcut",
            "Meta+Tab",
            TextFieldOptions::default(),
            window,
            cx,
        )
    }

    pub fn shortcuts_page(&mut self, window: &mut Window, cx: &mut Context<Self>) -> AnyElement {
        let p = self.palette;
        let enabled = self.data.options.shortcuts_enabled;
        let shortcuts = self.data.shortcuts.clone();
        let find = |id: &str| shortcuts.iter().find(|entry| entry.id == id);
        let mut rows = Vec::new();
        for id in ["switcher", "next", "previous"] {
            if let Some(entry) = find(id) {
                rows.push(self.shortcut(entry, window, cx));
            }
        }
        if let Some(first) = find("collection-1") {
            rows.push(self.direct_shortcuts(first, cx));
        }
        if self.show_direct {
            let direct = shortcuts.iter();
            for entry in direct.filter(|entry| entry.id.starts_with("collection-")) {
                rows.push(self.shortcut(entry, window, cx));
            }
        }
        for id in ["restore", "settings"] {
            if let Some(entry) = find(id) {
                rows.push(self.shortcut(entry, window, cx));
            }
        }
        let power = switch(
            "shortcuts-enabled",
            "Enable shortcuts",
            enabled,
            self.data.ready,
            "Takes the keys of this page from KDE, or gives them back.",
            self,
            cx,
            move |me| me.send(UiCommand::EnableShortcuts { on: !enabled }),
        );
        let fixed = FIXED.into_iter().map(|(name, names)| {
            let names = names.iter().map(ToString::to_string);
            setting(name, keys(names, p)).into_any_element()
        });
        column()
            .gap(px(24.0))
            .child(group([power], p))
            .child(
                column()
                    .gap(px(8.0))
                    .child(
                        row()
                            .justify_between()
                            .child(label("Click the keys to change them", p))
                            .child(command(
                                "shortcuts-open-kcm",
                                "Open KDE Shortcuts",
                                true,
                                "Shows which keys KDE uses.",
                                UiCommand::OpenKcm {
                                    panel: "kcm_keys".to_string(),
                                },
                                self,
                                cx,
                            )),
                    )
                    .child(group(rows, p)),
            )
            .child(
                column()
                    .gap(px(8.0))
                    .child(label("In the switcher", p))
                    .child(group(fixed, p)),
            )
            .into_any_element()
    }

    /// Why a shortcut does not work, and what to do.
    fn shortcut_problem(&self, entry: &Shortcut, cx: &Context<Self>) -> Option<Div> {
        let p = self.palette;
        let enabled = self.data.options.shortcuts_enabled;
        let refused = self.shortcut_feedback.as_ref();
        let refused = refused.filter(|refused| refused.id == entry.id);
        let off = enabled && !entry.assigned && !entry.key.is_empty();
        let (problem, key, owner) = if let Some(refused) = refused {
            let key = refused.can_reassign.then_some(refused.key.as_str());
            (refused.error.as_str(), key, refused.conflict_owner.as_str())
        } else if !entry.conflict.is_empty() {
            (entry.conflict.as_str(), Some(entry.key.as_str()), "")
        } else if off {
            let problem = "KDE does not give this shortcut away. Choose other keys.";
            (problem, None, "")
        } else {
            return None;
        };
        let take = key.filter(|key| !key.is_empty()).map(|key| {
            let force = UiCommand::ChangeShortcut {
                id: entry.id.clone(),
                key: key.to_owned(),
                force: true,
            };
            let help = match owner {
                _ if !enabled => "KDE keeps the keys until you enable the shortcuts.".to_owned(),
                "" => format!("Uses {key} here and not for the other action."),
                owner => format!("Takes {key} away from {owner}."),
            };
            button(
                SharedString::from(format!("reassign-{}", entry.id)),
                if enabled { "Reassign" } else { "Save Anyway" },
                false,
                true,
                help,
                self,
                cx,
                move |me, _, _| {
                    me.stop_editing_shortcuts();
                    me.send(force.clone());
                },
            )
        });
        // Something else ends the recording and the text field.
        let editing = self.recording == entry.id || self.manual_shortcut == entry.id;
        let dismiss = (refused.is_some() && !editing).then(|| {
            button(
                "shortcut-dismiss",
                "Cancel",
                false,
                true,
                "Keeps the old keys.",
                self,
                cx,
                |me, _, _| {
                    me.stop_editing_shortcuts();
                    me.notice.clear();
                },
            )
        });
        Some(
            row()
                .flex_wrap()
                .px(px(10.0))
                .pb(px(8.0))
                .child(
                    div()
                        .flex_1()
                        .min_w(px(220.0))
                        .text_color(p.red)
                        .text_size(px(12.0))
                        .child(problem.to_owned()),
                )
                .children(take)
                .children(dismiss),
        )
    }

    /// One line for the ten shortcuts that go to a certain collection.
    fn direct_shortcuts(&self, first: &Shortcut, cx: &Context<Self>) -> AnyElement {
        let p = self.palette;
        let open = self.show_direct;
        let names = caps(&first.key);
        control(
            "show-direct",
            "Collection 1 to 10",
            true,
            Help::None,
            p,
            cx,
            |me, _, _, _| me.show_direct = !me.show_direct,
        )
        .aria_expanded(open)
        .w_full()
        .min_h(px(40.0))
        .px(px(9.0))
        .py(px(5.0))
        .gap(px(14.0))
        .justify_between()
        .rounded(px(7.0))
        .hover(move |style| style.bg(p.accent.alpha(0.10)))
        .child("Collection 1 to 10")
        .child(if open {
            secondary("Show Less", p)
        } else if names.is_empty() {
            secondary("Not set", p)
        } else {
            keys(names, p).child(secondary("to 0", p).pl(px(3.0)))
        })
        .into_any_element()
    }

    fn shortcut(
        &mut self,
        entry: &Shortcut,
        window: &mut Window,
        cx: &mut Context<Self>,
    ) -> AnyElement {
        let p = self.palette;
        let id = entry.id.clone();
        let name = name(entry);
        let recording = self.recording == id;
        let editor = (self.manual_shortcut == id).then(|| self.shortcut_editor(entry, window, cx));
        let area = SharedString::from(format!("shortcut-{id}"));
        let change = |id: String, key: String| {
            move |me: &mut Self| {
                me.stop_editing_shortcuts();
                me.send(UiCommand::ChangeShortcut {
                    id: id.clone(),
                    key: key.clone(),
                    force: false,
                });
            }
        };
        let reset = (entry.key != entry.default && !recording).then(|| {
            let default = if entry.default.is_empty() {
                "Reset".to_owned()
            } else {
                format!("Reset to {}", entry.default)
            };
            let act = change(id.clone(), entry.default.clone());
            icon_button(
                SharedString::from(format!("reset-{id}")),
                default,
                Symbol::Reset,
                p,
                cx,
                move |me, _, _, _| act(me),
            )
        });
        let remove = (!entry.key.is_empty() && !recording).then(|| {
            let act = change(id.clone(), String::new());
            icon_button(
                SharedString::from(format!("clear-{id}")),
                format!("Remove {}", entry.key),
                Symbol::Close,
                p,
                cx,
                move |me, _, _, _| act(me),
            )
            .opacity(0.0)
            .group_hover(area.clone(), |style| style.opacity(1.0))
            .focus_visible(move |style| style.opacity(1.0).border_color(p.blue))
        });
        let typed = recording.then(|| {
            let entry = entry.clone();
            button(
                SharedString::from(format!("type-{id}")),
                "Type Instead",
                false,
                true,
                "For keys that KDE does not let through.",
                self,
                cx,
                move |me, window, cx| {
                    me.stop_editing_shortcuts();
                    me.manual_shortcut.clone_from(&entry.id);
                    let field = me.shortcut_field(&entry, window, cx);
                    field.update(cx, |field, cx| {
                        field.focus_and_select_all(&entry.key, window, cx);
                    });
                },
            )
        });
        let recorder = id.clone();
        let record = control(
            SharedString::from(format!("record-{id}")),
            if entry.key.is_empty() {
                format!("{name}, not set")
            } else {
                format!("{name}, {}", entry.key)
            },
            true,
            Help::None,
            p,
            cx,
            move |me, _, _, _| {
                let again = me.recording == recorder;
                me.stop_editing_shortcuts();
                me.notice.clear();
                if !again {
                    me.recording.clone_from(&recorder);
                }
            },
        )
        .aria_description("Records new keys.")
        .px(px(4.0))
        .py(px(2.0))
        .rounded(px(9.0))
        .hover(move |style| style.bg(p.accent.alpha(0.16)))
        .when(recording, |caps| {
            caps.border_color(p.blue).px(px(10.0)).h(px(33.0))
        })
        .child(if recording {
            div().text_color(p.blue).child("Press the new keys…")
        } else if entry.key.is_empty() {
            secondary("Not set", p).px(px(6.0)).py(px(5.0))
        } else {
            keys(caps(&entry.key), p)
        });
        column()
            .id(area.clone())
            .group(area)
            .bg(clear())
            .child(
                setting(
                    name,
                    row()
                        .flex_shrink_0()
                        .gap(px(4.0))
                        .children(remove)
                        .children(reset)
                        .children(typed)
                        .child(record),
                )
                .py(px(3.0))
                .pr(px(5.0)),
            )
            .children(editor)
            .children(self.shortcut_problem(entry, cx))
            .into_any_element()
    }

    /// Lets the user write the keys, for example if KDE reacts to them itself.
    fn shortcut_editor(
        &mut self,
        entry: &Shortcut,
        window: &mut Window,
        cx: &mut Context<Self>,
    ) -> Div {
        let field = self.shortcut_field(entry, window, cx);
        let typed = field.clone();
        row()
            .justify_end()
            .px(px(10.0))
            .pb(px(8.0))
            .child(div().w(px(200.0)).child(field))
            .child(button(
                "shortcut-apply",
                "Apply",
                true,
                true,
                Help::None,
                self,
                cx,
                move |_, _, cx| typed.update(cx, |field, cx| field.submit_now(cx)),
            ))
            .child(button(
                "shortcut-cancel",
                "Cancel",
                false,
                true,
                Help::None,
                self,
                cx,
                |me, _, _| me.stop_editing_shortcuts(),
            ))
    }
}

/// How KDE writes these keys.
fn portable_key(key: &Keystroke) -> Option<String> {
    let modifiers = key.modifiers;
    let mut parts = Vec::new();
    if modifiers.platform {
        parts.push("Meta");
    }
    if modifiers.control {
        parts.push("Ctrl");
    }
    if modifiers.alt {
        parts.push("Alt");
    }
    if modifiers.shift {
        parts.push("Shift");
    }
    if parts.is_empty() {
        return None;
    }
    let normalized = match key.key.as_str() {
        "tab" => "Tab".to_owned(),
        "backspace" => "Backspace".to_owned(),
        "enter" => "Return".to_owned(),
        "space" => "Space".to_owned(),
        "pageup" => "PgUp".to_owned(),
        "pagedown" => "PgDown".to_owned(),
        "left" | "right" | "up" | "down" | "home" | "end" | "delete" | "insert" | "print"
        | "pause" => {
            let mut letters = key.key.chars();
            format!(
                "{}{}",
                letters.next()?.to_ascii_uppercase(),
                letters.as_str()
            )
        }
        code if code
            .strip_prefix('f')
            .and_then(|code| code.parse::<u8>().ok())
            .is_some_and(|number| (1..=24).contains(&number)) =>
        {
            code.to_ascii_uppercase()
        }
        code if code.chars().count() == 1 => {
            let ch = code.chars().next()?;
            if ch.is_control() || ch.is_whitespace() {
                return None;
            }
            if ch.is_ascii_alphabetic() {
                ch.to_ascii_uppercase().to_string()
            } else if ch.is_alphabetic() {
                let upper: String = ch.to_uppercase().collect();
                if upper.chars().count() == 1 {
                    upper
                } else {
                    ch.to_string()
                }
            } else {
                ch.to_string()
            }
        }
        _ => return None,
    };
    parts.push(&normalized);
    Some(parts.join("+"))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn shortcut_spelling_matches_kde() {
        let spelled = |keys: &'static str| portable_key(&Keystroke::parse(keys).unwrap());
        assert_eq!(spelled("super-tab").as_deref(), Some("Meta+Tab"));
        assert_eq!(spelled("ctrl-super-up").as_deref(), Some("Meta+Ctrl+Up"));
        assert_eq!(spelled("ctrl-pageup").as_deref(), Some("Ctrl+PgUp"));
        assert_eq!(spelled("super-!").as_deref(), Some("Meta+!"));
        assert_eq!(spelled("super-+").as_deref(), Some("Meta++"));
        assert_eq!(
            spelled("ctrl-alt-insert").as_deref(),
            Some("Ctrl+Alt+Insert")
        );
        assert_eq!(spelled("tab"), None);
    }

    #[test]
    fn shortcuts_become_key_caps() {
        assert_eq!(caps("Meta+Ctrl+Up"), ["Meta", "Ctrl", "↑"]);
        assert_eq!(caps("Meta+PgUp"), ["Meta", "PgUp"]);
        assert_eq!(caps("Meta++"), ["Meta", "+"]);
        assert_eq!(caps("Meta+1"), ["Meta", "1"]);
        assert!(caps("").is_empty());
    }
}
