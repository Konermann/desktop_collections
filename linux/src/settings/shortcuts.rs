//! The page Shortcuts: each one as the keys of a keyboard. A click on them records new keys.
use super::icons::Symbol;
use super::keyboard::{ActionId, Entry};
use super::lively::pointed_at;
use super::text_field::{TextField, TextFieldOptions};
use super::widgets::{
    CORNER, Help, INSET, Kind, ROW_INSET, button, column, command, control, group, row, section,
    section_with, setting, switch, symbol_button,
};
use super::{FieldTarget, Settings};
use crate::platform::{Shortcut, ShortcutResult, UiCommand};
use crate::style::{MEDIUM, Palette};
use gpui::{
    AnyElement, Context, Div, Entity, KeyDownEvent, Keystroke, Modifiers, SharedString, Stateful,
    Window, div, prelude::*, px,
};

/// Height of a line with keys.
const LINE: f32 = 50.0;

/// The shortcuts that work everywhere, before and after those of the collections.
const FIRST: [&str; 3] = ["switcher", "next", "previous"];
const LAST: [&str; 2] = ["restore", "settings"];

/// The keys while the switcher is open. They cannot be changed.
const FIXED: [(&str, &[&[&str]], &str); 9] = [
    ("Select an app", &[&["Tab"], &["←"], &["→"]], ""),
    ("Look into another collection", &[&["↑"], &["↓"]], ""),
    ("Jump to Quick Access", &[&["Alt"]], ""),
    ("Search", &[&["Any letter"]], ""),
    ("Open the app", &[&["Return"]], ""),
    ("Select app 1 to 10", &[&["1"], &["0"]], "to"),
    ("Move the window to its desktop", &[&["Ctrl", "M"]], ""),
    ("Show the window on all desktops", &[&["Ctrl", "P"]], ""),
    ("Close", &[&["Esc"]], ""),
];

fn is_direct(entry: &Shortcut) -> bool {
    entry.id.starts_with("collection-")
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

/// A key as on a keyboard. Its lower edge is a bit darker.
fn cap(name: impl Into<SharedString>, p: Palette) -> Div {
    let face = div()
        .min_w(px(34.0))
        .h(px(27.0))
        .px(px(8.0))
        .flex()
        .items_center()
        .justify_center()
        .rounded(px(7.0))
        .border_1()
        .border_color(p.ink(0.18))
        .bg(p.window)
        .text_color(p.label)
        .font_weight(MEDIUM)
        .child(name.into());
    div()
        .flex_shrink_0()
        .pb(px(2.5))
        .rounded(px(7.0))
        .bg(p.ink(0.22))
        .child(face)
}

fn keys<T: Into<SharedString>>(names: impl IntoIterator<Item = T>, p: Palette) -> Div {
    let caps = names.into_iter().map(|name| cap(name, p));
    row().gap(px(5.0)).children(caps)
}

/// Several keys next to each other, with a word between them if they are a range.
fn alternatives<T: Into<SharedString>>(
    shortcuts: impl IntoIterator<Item = Vec<T>>,
    word: &'static str,
    p: Palette,
) -> Div {
    let mut list = row().gap(px(12.0));
    for (index, names) in shortcuts.into_iter().enumerate() {
        if index > 0 && !word.is_empty() {
            list = list.child(div().text_color(p.secondary).child(word));
        }
        list = list.child(keys(names, p));
    }
    list
}

fn everywhere(entry: &Shortcut) -> ActionId {
    ActionId::Everywhere(entry.id.clone())
}

impl Settings {
    /// Tells the drawn keyboard what the keys do.
    pub fn update_keyboard(&self, cx: &mut Context<Self>) {
        let all = &self.data.shortcuts;
        let named = |ids: &'static [&'static str]| {
            let find = |id: &&str| all.iter().find(|entry| entry.id == *id);
            ids.iter().filter_map(find)
        };
        let direct = all.iter().filter(|entry| is_direct(entry));
        let own = named(&FIRST).chain(direct).chain(named(&LAST));
        let own = own.map(|entry| Entry {
            id: everywhere(entry),
            name: entry.label.clone(),
            keys: vec![caps(&entry.key)],
        });
        let fixed = FIXED.iter().enumerate().map(|(line, (name, keys, word))| {
            let names = |keys: &&[&str]| keys.iter().map(|&key| key.to_owned()).collect();
            Entry {
                id: ActionId::InSwitcher(line),
                name: (*name).to_owned(),
                keys: if word.is_empty() {
                    keys.iter().map(names).collect()
                } else {
                    vec![vec!["Any digit".to_owned()]]
                },
            }
        });
        let entries = own.chain(fixed).collect();
        let is_recording = !self.recording.is_empty();
        self.keyboard.update(cx, |keyboard, cx| {
            keyboard.set_entries(entries, is_recording, cx);
        });
    }

    /// A line that lights up its keys on the keyboard, and is lit while they are.
    fn linked(&self, ids: Vec<ActionId>, line: impl IntoElement, cx: &Context<Self>) -> AnyElement {
        let p = self.palette;
        // The line for all collections is another one than the line for the first of them.
        let count = ids.len();
        let name = match ids.first() {
            Some(ActionId::Everywhere(id)) => format!("line-{id}-{count}"),
            Some(ActionId::InSwitcher(line)) => format!("line-{line}"),
            None => return line.into_any_element(),
        };
        let light = self.keyboard.read(cx).shows(&ids).then(|| {
            div()
                .absolute()
                .inset(px(ROW_INSET))
                .rounded(px(CORNER - ROW_INSET))
                .bg(p.accent.alpha(0.12))
        });
        div()
            .id(SharedString::from(name))
            .relative()
            .children(light)
            .child(line)
            .child(pointed_at(cx.listener(move |me, is_there, _, cx| {
                me.keyboard
                    .update(cx, |keyboard, cx| keyboard.point_at(&ids, *is_there, cx));
            })))
            .into_any_element()
    }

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
        let alone = key.modifiers == Modifiers::default();
        let recorded = match key.key.as_str() {
            "escape" if alone => {
                self.stop_editing_shortcuts();
                None
            }
            "backspace" | "delete" if alone => Some(String::new()),
            _ => portable_key(key).or_else(|| {
                self.shortcut_feedback = Some(ShortcutResult {
                    id: self.recording.clone(),
                    error: "Press a key together with Meta, Ctrl, Alt or Shift.".to_owned(),
                    ..ShortcutResult::default()
                });
                None
            }),
        };
        if let Some(keys) = recorded {
            let id = std::mem::take(&mut self.recording);
            self.shortcut_feedback = None;
            self.change_shortcut(id, keys, false);
        }
        cx.stop_propagation();
        cx.notify();
    }

    /// Without keys the shortcut is off. `force` takes them away from another app.
    fn change_shortcut(&self, id: String, key: String, force: bool) {
        self.send(UiCommand::ChangeShortcut { id, key, force });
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

    pub fn shortcuts_page(&mut self, window: &mut Window, cx: &mut Context<Self>) -> Div {
        let p = self.palette;
        let enabled = self.data.options.shortcuts_enabled;
        let shortcuts = self.data.shortcuts.clone();
        let find = |id: &str| shortcuts.iter().find(|entry| entry.id == id);
        let mut rows = vec![
            switch(
                "shortcuts-enabled",
                "Use shortcuts and the app switcher",
                enabled,
                self.data.ready,
                "While this is off, KDE has its keys back.",
                self,
                cx,
                move |me, _, _| me.send(UiCommand::EnableShortcuts { on: !enabled }),
            )
            .into_any_element(),
        ];
        for id in FIRST {
            rows.extend(find(id).map(|entry| self.shortcut(entry, window, cx)));
        }
        let direct: Vec<_> = shortcuts.iter().filter(|entry| is_direct(entry)).collect();
        // One line is enough as long as all of them are as usual.
        let usual = direct.iter().all(|entry| {
            let feedback = self.shortcut_feedback.as_ref();
            entry.key == entry.default
                && entry.conflict.is_empty()
                && (entry.assigned || !enabled)
                && feedback.is_none_or(|refused| refused.id != entry.id)
        });
        if usual && !self.each_direct_shortcut {
            if let (Some(first), Some(last)) = (direct.first(), direct.last()) {
                let ids = direct.iter().map(|entry| everywhere(entry)).collect();
                rows.push(self.linked(ids, self.direct_shortcuts(first, last, cx), cx));
            }
        } else {
            for entry in direct {
                rows.push(self.shortcut(entry, window, cx));
            }
        }
        for id in LAST {
            rows.extend(find(id).map(|entry| self.shortcut(entry, window, cx)));
        }
        let all = command(
            "shortcuts-open-kcm",
            "Open KDE Shortcuts",
            true,
            "Shows which keys KDE and other apps use.",
            UiCommand::OpenKcm {
                panel: "kcm_keys".to_owned(),
            },
            self,
            cx,
        );
        let fixed = FIXED.into_iter().enumerate();
        let fixed: Vec<_> = fixed
            .map(|(line, (name, shortcuts, word))| {
                let shortcuts = shortcuts.iter().map(|names| names.to_vec());
                let setting = setting(name, alternatives(shortcuts, word, p)).min_h(px(LINE));
                self.linked(vec![ActionId::InSwitcher(line)], setting, cx)
            })
            .collect();
        let about = "Click a shortcut to change it.";
        column()
            .child(section_with("Everywhere", about, all, p).child(group(rows, p)))
            .child(
                section("In the switcher", "These keys are always the same.", p)
                    .child(group(fixed, p)),
            )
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
            let (id, taken) = (entry.id.clone(), key.to_owned());
            let help = match owner {
                _ if !enabled => "KDE keeps the keys until you turn on the shortcuts.".to_owned(),
                "" => format!("Uses {key} here and not for the other action."),
                owner => format!("Takes {key} away from {owner}."),
            };
            button(
                SharedString::from(format!("reassign-{}", entry.id)),
                if enabled { "Reassign" } else { "Save Anyway" },
                Kind::Usual,
                true,
                help,
                self,
                cx,
                move |me, _, _| {
                    me.stop_editing_shortcuts();
                    me.change_shortcut(id.clone(), taken.clone(), true);
                },
            )
        });
        // Something else ends the recording and the text field.
        let editing = self.recording == entry.id || self.manual_shortcut == entry.id;
        let dismiss = (refused.is_some() && !editing).then(|| {
            button(
                "shortcut-dismiss",
                "Cancel",
                Kind::Usual,
                true,
                "Keeps the old keys.",
                self,
                cx,
                |me, _, _| {
                    me.stop_editing_shortcuts();
                    me.message = None;
                },
            )
        });
        Some(
            row()
                .gap(px(8.0))
                .px(px(INSET))
                .pb(px(12.0))
                .child(
                    div()
                        .flex_1()
                        .min_w_0()
                        .text_color(p.red_text)
                        .text_size(px(12.0))
                        .line_height(px(15.0))
                        .child(problem.to_owned()),
                )
                .children(take)
                .children(dismiss),
        )
    }

    /// One line for the ten shortcuts that go to a certain collection. A click shows all of them.
    fn direct_shortcuts(
        &self,
        first: &Shortcut,
        last: &Shortcut,
        cx: &Context<Self>,
    ) -> AnyElement {
        let p = self.palette;
        let shortcuts = [&first.key, &last.key].map(|key| caps(key));
        let show = control(
            "each-direct-shortcut",
            "Collection 1 to 10",
            true,
            "Shows a line for each of them.",
            p,
            cx,
            |me, _, _, cx| {
                me.each_direct_shortcut = true;
                me.keyboard
                    .update(cx, |keyboard, cx| keyboard.forget_pointer(cx));
            },
        )
        .rounded(px(7.0))
        .child(alternatives(shortcuts, "to", p));
        setting("Collection 1 to 10", show)
            .min_h(px(LINE))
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
        let name = entry.label.clone();
        let recording = self.recording == id;
        let editor = (self.manual_shortcut == id).then(|| self.shortcut_editor(entry, window, cx));
        let change = |action: &str, title: String, drawing: Symbol, key: &str| {
            let (id, key) = (id.clone(), key.to_owned());
            symbol_button(
                SharedString::from(format!("{action}-{id}")),
                title,
                drawing,
                p,
                cx,
                move |me, _, _, _| {
                    me.stop_editing_shortcuts();
                    me.message = None;
                    me.change_shortcut(id.clone(), key.clone(), false);
                },
            )
        };
        let reset = (entry.key != entry.default && !recording).then(|| {
            let title = match entry.default.as_str() {
                "" => "Reset".to_owned(),
                keys => format!("Reset to {keys}"),
            };
            change("reset", title, Symbol::Reset, &entry.default)
        });
        let remove = (!entry.key.is_empty() && !recording).then(|| {
            change(
                "clear",
                "Remove the shortcut".to_owned(),
                Symbol::Remove,
                "",
            )
        });
        let typed = recording.then(|| {
            let entry = entry.clone();
            button(
                SharedString::from(format!("type-{id}")),
                "Type Instead",
                Kind::Usual,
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
        let symbols = row().gap(px(5.0)).children(reset).children(remove);
        let line = row()
            .flex_shrink_0()
            .gap(px(8.5))
            .child(symbols)
            .children(typed)
            .child(self.shortcut_keys(entry, &name, recording, cx));
        let line = column()
            .child(setting(name, line).min_h(px(LINE)))
            .children(editor)
            .children(self.shortcut_problem(entry, cx));
        self.linked(vec![everywhere(entry)], line, cx)
    }

    /// The keys. A click on them waits for new ones.
    fn shortcut_keys(
        &self,
        entry: &Shortcut,
        name: &str,
        recording: bool,
        cx: &Context<Self>,
    ) -> Stateful<Div> {
        let p = self.palette;
        let id = entry.id.clone();
        let shown = if recording {
            row()
                .h(px(30.0))
                .text_color(p.accent)
                .child("Press the new keys")
        } else if entry.key.is_empty() {
            cap("None", p).opacity(0.5)
        } else {
            keys(caps(&entry.key), p)
        };
        control(
            SharedString::from(format!("record-{id}")),
            match entry.key.as_str() {
                "" => format!("{name}, no shortcut"),
                keys => format!("{name}, {keys}"),
            },
            true,
            "Click, then press the new keys. Esc keeps the old ones.",
            p,
            cx,
            move |me, _, _, _| {
                let again = me.recording == id;
                me.stop_editing_shortcuts();
                me.message = None;
                if !again {
                    me.recording.clone_from(&id);
                }
            },
        )
        .rounded(px(7.0))
        .child(shown)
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
            .gap(px(8.0))
            .px(px(INSET))
            .pb(px(12.0))
            .child(div().w(px(200.0)).child(field))
            .child(button(
                "shortcut-apply",
                "Save",
                Kind::Main,
                true,
                Help::None,
                self,
                cx,
                move |_, _, cx| typed.update(cx, |field, cx| field.submit_now(cx)),
            ))
            .child(button(
                "shortcut-cancel",
                "Cancel",
                Kind::Usual,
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
