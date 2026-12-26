use super::{FieldTarget, Settings, widgets::*};
use crate::overlay::{icon_size, tile_width};
use crate::platform::{Appearance, Diagnostics, OptionValue, Options, Shortcut, UiCommand};
use crate::style::{BOLD, icon};
use gpui::{AnyElement, ClipboardItem, Context, Div, Keystroke, Window, div, prelude::*, px};
use std::fmt::Write;

impl Settings {
    pub fn general(&self, width: f32, cx: &Context<Self>) -> AnyElement {
        let p = self.palette;
        let options = &self.data.options;
        let fit = RangeValues {
            label: "Smallest and largest icon",
            names: ["Smallest icon", "Largest icon"],
            tooltip: "Adjust the minimum and maximum app icon sizes when fitting icons to available space.",
            keys: ["iconMin", "iconMax"],
            low: 20.0,
            high: 80.0,
            values: [
                self.slider_value("iconMin", options.icon_min.max(20.0)),
                self.slider_value("iconMax", options.icon_max.max(20.0)),
            ],
            step: 1.0,
            suffix: " px",
            pivot: None,
        };
        let usage = RangeValues {
            label: "Rarely and often used apps",
            names: ["Rarely used apps", "Often used apps"],
            tooltip: "Adjust how much frequently used app icons grow and less-used icons shrink.",
            keys: ["usageMin", "usageMax"],
            low: 0.55,
            high: 1.5,
            values: [
                self.slider_value("usageMin", options.usage_min.max(0.55)),
                self.slider_value("usageMax", options.usage_max.max(1.0)),
            ],
            step: 0.01,
            suffix: "%",
            pivot: Some(1.0),
        };
        let mode = [
            ("0", "Hide"),
            ("1", "Show in Every Collection"),
            ("2", "Show as Own Row"),
        ];
        let preview_width = (width - 31.0).clamp(245.0, 620.0);
        // The same sizes as in the switcher, also while a slider moves.
        let live = Options {
            icon_min: fit.values[0],
            icon_max: fit.values[1],
            ..options.clone()
        };
        let tile = tile_width(self.data.tiles, self.data.switcher_width);
        let size = |usage| icon_size(&live, tile, usage, true);
        let previews = if options.adaptive {
            vec![
                ("Rarely used", size(usage.values[0])),
                ("Sometimes used", size(1.0)),
                ("Often used", size(usage.values[1])),
            ]
        } else {
            vec![("All apps", size(1.0))]
        };
        let place = self
            .data
            .collections
            .iter()
            .find(|collection| collection.id == self.data.active)
            .map(|collection| format!(" for {} on this display", collection.name))
            .unwrap_or_default();
        column()
            .gap(px(12.0))
            .child(
                section(p)
                    .child(heading("Start"))
                    .child(secondary(
                        "The app has to run for its shortcuts and links to work.",
                        p,
                    ))
                    .child(
                        toggle(
                            "start-at-login",
                            "Start Desktop Collections at Login",
                            self.setup.autostart,
                            self.setup_available && self.setup.installed,
                            UiCommand::Setup {
                                feature: "autostart".to_string(),
                                on: !self.setup.autostart,
                            },
                            self,
                            cx,
                        )
                        .tooltip(tooltip_view(
                            "Adds Desktop Collections to the autostart of KDE.",
                            p,
                        )),
                    )
                    .child(
                        option_toggle(
                            "keepRunningInBackground",
                            "Keep Running When This Window Closes",
                            options.keep_running_in_background,
                            self,
                            cx,
                        )
                        .tooltip(tooltip_view(
                            "On by default. Otherwise closing the settings quits the app.",
                            p,
                        )),
                    )
                    .when(!self.setup.installed, |element| {
                        element.child(secondary(
                            "This copy is not installed, so it cannot start at login or open links.",
                            p,
                        ))
                    }),
            )
            .child(
                section(p)
                    .child(
                        row().flex_wrap().child(heading("Appearance")).children(
                            [
                                (
                                    Appearance::System,
                                    "system",
                                    "System",
                                    "Like the rest of your desktop.",
                                ),
                                (
                                    Appearance::Light,
                                    "light",
                                    "Light",
                                    "Settings and switcher are always light.",
                                ),
                                (
                                    Appearance::Dark,
                                    "dark",
                                    "Dark",
                                    "Settings and switcher are always dark.",
                                ),
                            ]
                            .into_iter()
                            .map(|(choice, value, label, tip)| {
                                let selected = options.appearance == choice;
                                button(
                                    format!("appearance-{value}"),
                                    label,
                                    selected,
                                    true,
                                    p,
                                    cx,
                                    move |me, _, _| {
                                        me.send(UiCommand::SetOption {
                                            key: "appearance".to_string(),
                                            value: OptionValue::Text(value.to_string()),
                                        });
                                    },
                                )
                                .aria_selected(selected)
                                .tooltip(tooltip_view(tip, p))
                                .child(label)
                            }),
                        ),
                    ),
            )
            .child(
                section(p)
                    .child(heading("App Switcher"))
                    .child(secondary("What the switcher shows, and how large.", p))
                    .child(
                        option_toggle(
                            "searchAll",
                            "Search All Collections",
                            options.search_all,
                            self,
                            cx,
                        )
                        .tooltip(tooltip_view(
                            "On by default. Typing also finds apps of the other collections. Apps of this collection come first.",
                            p,
                        )),
                    )
                    .child(
                        toggle(
                            "browse-desktops",
                            "Stay on This Desktop Until You Choose an App",
                            !options.apply_while_browsing,
                            true,
                            UiCommand::SetOption {
                                key: "applyWhileBrowsing".to_string(),
                                value: OptionValue::Bool(!options.apply_while_browsing),
                            },
                            self,
                            cx,
                        )
                        .tooltip(tooltip_view(
                            "On by default. Otherwise your desktops change as soon as you go up or down in the switcher.",
                            p,
                        )),
                    )
                    .child(
                        option_toggle(
                            "groupWindows",
                            "Show Each Window of an App",
                            options.group_windows,
                            self,
                            cx,
                        )
                        .tooltip(tooltip_view(
                            "Otherwise an app with several windows has one icon.",
                            p,
                        )),
                    )
                    .child(
                        option_toggle(
                            "reopen",
                            "Open a Window If an App Has None",
                            options.reopen,
                            self,
                            cx,
                        )
                        .tooltip(tooltip_view(
                            "On by default. Otherwise nothing opens if you choose a running app without a window.",
                            p,
                        )),
                    )
                    .child(divider("Icon Size", p))
                    .child(
                        option_toggle(
                            "fit",
                            "Fit Icons to the Available Space",
                            options.fit,
                            self,
                            cx,
                        )
                        .tooltip(tooltip_view(
                            "On by default. Icons get smaller if a collection has many apps.",
                            p,
                        )),
                    )
                    .child(range(fit, preview_width, self, cx))
                    .child(
                        option_toggle(
                            "adaptive",
                            "Larger Icons for Apps You Use Often",
                            options.adaptive,
                            self,
                            cx,
                        )
                        .tooltip(tooltip_view(
                            "On by default. Apps that you rarely use get smaller icons.",
                            p,
                        )),
                    )
                    .child(range(usage, preview_width, self, cx))
                    .child(secondary(format!("As large as in the switcher{place}."), p))
                    .child(row().w(px(preview_width)).gap(px(0.0)).items_end().children(
                        previews.into_iter().map(|(name, size)| {
                            column()
                                .flex_1()
                                .gap(px(3.0))
                                .items_center()
                                .child(icon(
                                    &self.theme,
                                    "utilities-terminal",
                                    "Terminal",
                                    size,
                                    1.0,
                                    p,
                                ))
                                .child(
                                    div()
                                        .text_size(px(11.0))
                                        .font_weight(BOLD)
                                        .text_color(p.dim)
                                        .child(format!("{name}, {size:.0} px")),
                                )
                        }),
                    ))
                    .child(divider("Quick Access", p))
                    .child(
                        row()
                            .w_full()
                            .max_w(px(492.0))
                            .items_start()
                            .child(div().w(px(144.0)).pt(px(3.0)).child("Quick Access Apps"))
                            .child(chooser(
                                "quick-mode",
                                "Quick Access display",
                                "Quick Access holds the apps that you need in every collection.",
                                &options.quick_mode.to_string(),
                                mode.into_iter().map(|(id, name)| choice(id, name)).collect(),
                                true,
                                self,
                                cx,
                                |me, mode, _| {
                                    if let Ok(value) = mode.parse::<i32>() {
                                        me.send(UiCommand::SetOption {
                                            key: "quickMode".to_string(),
                                            value: OptionValue::Int(value),
                                        });
                                    }
                                },
                            )),
                    )
                    .child(
                        option_toggle(
                            "connectDuplicates",
                            "Connect the Same App With a Line",
                            options.connect_duplicates,
                            self,
                            cx,
                        )
                        .tooltip(tooltip_view(
                            "On by default. The line leads from the app in Quick Access to its window in this collection.",
                            p,
                        )),
                    ),
            )
            .child(
                section(p)
                    .child(heading("Desktops"))
                    .child(secondary(
                        if self.data.independent {
                            "Each collection has its own desktop on every display."
                        } else {
                            "Each collection has its own desktop."
                        },
                        p,
                    ))
                    .child(
                        option_toggle(
                            "autoManageDesktops",
                            "Add and Remove Desktops Automatically",
                            options.auto_manage_desktops,
                            self,
                            cx,
                        )
                        .tooltip(tooltip_view(
                            "On by default. A new collection gets a new desktop, which goes away together with the collection.",
                            p,
                        )),
                    )
                    .child(
                        row().child(
                            command(
                                "general-desktops",
                                "Open Virtual Desktop Settings",
                                true,
                                UiCommand::OpenKcm {
                                    panel: "kcm_kwin_virtualdesktops".to_string(),
                                },
                                self,
                                cx,
                            )
                            .tooltip(tooltip_view(
                                "Change the desktops yourself in the settings of KDE.",
                                p,
                            )),
                        ),
                    ),
            )
            .child(self.updates(cx))
            .child(
                section(p)
                    .child(heading("Reset"))
                    .child(secondary("Reset Settings keeps your collections, apps and shortcuts.", p))
                    .child(
                        row()
                            .flex_wrap()
                            .child(
                                button(
                                    "restart",
                                    "Restart App",
                                    false,
                                    true,
                                    p,
                                    cx,
                                    |_, _, cx| crate::Restart::request(cx),
                                )
                                .tooltip(tooltip_view("Quits Desktop Collections and opens it again.", p))
                                .child("Restart App"),
                            )
                            .child(
                                command(
                                    "open-local-settings",
                                    "Open Settings Folder",
                                    true,
                                    UiCommand::OpenConfig,
                                    self,
                                    cx,
                                )
                                .tooltip(tooltip_view(
                                    "Opens the folder with your settings file.",
                                    p,
                                )),
                            )
                            .child(
                                button(
                                    "reset-options",
                                    "Reset Settings",
                                    self.confirmation == "reset-options",
                                    true,
                                    p,
                                    cx,
                                    |me, _, cx| {
                                        if me.confirmation == "reset-options" {
                                            me.send(UiCommand::ResetOptions);
                                            me.confirmation.clear();
                                        } else {
                                            me.confirmation = "reset-options".to_owned();
                                        }
                                        cx.notify();
                                    },
                                )
                                .tooltip(tooltip_view(
                                    "Sets the options back. Your collections, apps and shortcuts stay.",
                                    p,
                                ))
                                .child(if self.confirmation == "reset-options" {
                                    "Confirm Reset"
                                } else {
                                    "Reset Settings"
                                }),
                            ),
                    ),
            )
            .into_any_element()
    }

    fn updates(&self, cx: &Context<Self>) -> Div {
        let p = self.palette;
        let installed = self.setup_available && self.setup.installed;
        let new = &self.setup.available;
        let (id, label) = if new.is_empty() {
            ("check-update", "Check Now".to_string())
        } else {
            ("install-update", format!("Install {new}"))
        };
        section(p)
            .child(heading("Updates"))
            .child(secondary(
                "The app contacts GitHub only if this is on or if you choose Check Now.",
                p,
            ))
            .child(toggle(
                "updates",
                "Install Updates Automatically",
                self.setup.updates,
                installed,
                UiCommand::Setup {
                    feature: "updates".to_string(),
                    on: !self.setup.updates,
                },
                self,
                cx,
            ))
            .child(row().child(command(
                id,
                label,
                installed,
                UiCommand::Update {
                    install: !new.is_empty(),
                },
                self,
                cx,
            )))
    }

    pub fn shortcuts(&mut self, window: &mut Window, cx: &mut Context<Self>) -> AnyElement {
        let p = self.palette;
        let enabled = self.data.options.shortcuts_enabled;
        let shortcuts = self.data.shortcuts.clone();
        let find = |id: &str| shortcuts.iter().find(|entry| entry.id == id).cloned();
        let direct_prefix = find("collection-1")
            .map(|entry| entry.key)
            .unwrap_or_default();

        let mut nav_rows = Vec::new();
        for id in ["previous", "next", "restore"] {
            if let Some(entry) = find(id) {
                nav_rows.push(self.shortcut(&entry, window, cx));
            }
        }
        let mut direct_rows = Vec::new();
        if self.show_direct {
            for entry in shortcuts.iter().filter(|e| e.id.starts_with("collection-")) {
                direct_rows.push(self.shortcut(entry, window, cx));
            }
        }
        let mut app_rows = Vec::new();
        for id in ["switcher", "settings"] {
            if let Some(entry) = find(id) {
                app_rows.push(self.shortcut(&entry, window, cx));
            }
        }

        let feedback_banner = self.shortcut_feedback.clone().map(|fb| {
            let target_label = shortcuts
                .iter()
                .find(|entry| entry.id == fb.id)
                .map(|entry| entry.label.clone())
                .unwrap_or_else(|| fb.id.clone());
            let reassign_id = fb.id.clone();
            let reassign_key = fb.key.clone();
            let reassign_text = if enabled {
                format!("Reassign to {target_label}")
            } else {
                format!("Save for {target_label}")
            };
            let reassign_tip = if enabled {
                format!(
                    "Remove {} from {} and assign it to {}.",
                    fb.key,
                    if fb.conflict_owner.is_empty() {
                        "its current KDE shortcut"
                    } else {
                        &fb.conflict_owner
                    },
                    target_label
                )
            } else {
                format!("Save {} for {} without modifying KDE shortcuts yet.", fb.key, target_label)
            };
            column()
                .id("shortcut-feedback-banner")
                .gap(px(8.0))
                .rounded(px(6.0))
                .border_1()
                .border_color(p.red.alpha(0.65))
                .bg(p.red.alpha(0.12))
                .px(px(12.0))
                .py(px(9.0))
                .child(
                    div()
                        .font_weight(BOLD)
                        .text_color(p.text)
                        .child(fb.error.clone()),
                )
                .child(
                    row()
                        .flex_wrap()
                        .gap(px(8.0))
                        .when(fb.can_reassign && !fb.key.is_empty(), |el| {
                            el.child(
                                button(
                                    "shortcut-reassign",
                                    reassign_text.clone(),
                                    true,
                                    true,
                                    p,
                                    cx,
                                    move |me, window, cx| {
                                        me.shortcut_feedback = None;
                                        me.focus.focus(window, cx);
                                        me.send(UiCommand::ChangeShortcut {
                                            id: reassign_id.clone(),
                                            key: reassign_key.clone(),
                                            force: true,
                                        });
                                        cx.notify();
                                    },
                                )
                                .tooltip(tooltip_view(reassign_tip, p))
                                .child(reassign_text),
                            )
                        })
                        .child(
                            command(
                                "shortcut-conflict-kcm",
                                "Open KDE Shortcuts…",
                                true,
                                UiCommand::OpenKcm {
                                    panel: "kcm_keys".to_string(),
                                },
                                self,
                                cx,
                            )
                            .tooltip(tooltip_view(
                                "Open Plasma's Shortcuts settings to inspect or free conflicting bindings.",
                                p,
                            )),
                        )
                        .child(
                            button(
                                "shortcut-feedback-dismiss",
                                "Dismiss",
                                false,
                                true,
                                p,
                                cx,
                                |me, _, cx| {
                                    me.shortcut_feedback = None;
                                    me.notice.clear();
                                    cx.notify();
                                },
                            )
                            .child("Dismiss"),
                        ),
                )
        });

        column()
            .gap(px(10.0))
            .child(
                row()
                    .justify_between()
                    .flex_wrap()
                    .gap(px(10.0))
                    .child(
                        toggle(
                            "shortcuts-enabled",
                            "Enable Desktop Collections Shortcuts",
                            enabled,
                            self.data.ready,
                            UiCommand::EnableShortcuts { on: !enabled },
                            self,
                            cx,
                        )
                        .tooltip(tooltip_view(
                            "Takes the keys of this page from KDE, or gives them back.",
                            p,
                        )),
                    )
                    .child(
                        command(
                            "shortcuts-open-kcm",
                            "Open KDE Shortcuts…",
                            true,
                            UiCommand::OpenKcm {
                                panel: "kcm_keys".to_string(),
                            },
                            self,
                            cx,
                        )
                        .tooltip(tooltip_view(
                            "Shows which keys KDE uses.",
                            p,
                        )),
                    ),
            )
            .when_some(feedback_banner, |el, banner| el.child(banner))
            .child(secondary(
                "Click a shortcut and press the new keys. If KDE reacts to the keys itself, choose Type… and write them, for example Meta+Tab.",
                p,
            ))
            .children(app_rows)
            .child(heading("Collections"))
            .children(nav_rows)
            .child(
                row()
                    .gap(px(10.0))
                    .child(
                        div()
                            .id("direct-collections-label")
                            .w(px(220.0))
                            .font_weight(BOLD)
                            .tooltip(tooltip_view(
                                "The number of the collection in your list. 0 stands for the tenth.",
                                p,
                            ))
                            .child("Collection 1 to 10"),
                    )
                    .child(
                        button(
                            "show-direct",
                            "Edit direct collection shortcuts",
                            self.show_direct,
                            true,
                            p,
                            cx,
                            |me, _, cx| {
                                me.show_direct = !me.show_direct;
                                cx.notify();
                            },
                        )
                        .tooltip(tooltip_view(
                            "The number of the collection in your list. 0 stands for the tenth.",
                            p,
                        ))
                        .child(if self.show_direct {
                            "Hide individual shortcuts".to_owned()
                        } else if direct_prefix.is_empty() {
                            "Unassigned … Edit".to_owned()
                        } else {
                            format!("{direct_prefix} … Edit")
                        }),
                    ),
            )
            .children(direct_rows)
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
        let recorder = id.clone();
        let typed = id.clone();
        let reset_id = id.clone();
        let reset_default = entry.default.clone();
        let clear_id = id.clone();
        let is_recording = self.recording == id;
        let binding = if is_recording {
            "Press keys… (Esc cancels)".to_owned()
        } else if entry.key.is_empty() {
            "Unassigned".to_owned()
        } else {
            entry.key.clone()
        };
        let manual = self.manual_shortcut == id;
        let manual_row = manual.then(|| {
            let entity = self.manual_shortcut_field(&id, &entry.key, window, cx);
            let apply_entity = entity.clone();
            row()
                .pl(px(230.0))
                .gap(px(8.0))
                .flex_wrap()
                .child(div().w(px(210.0)).child(entity))
                .child(
                    button(
                        format!("apply-shortcut-{id}"),
                        "Apply shortcut",
                        true,
                        true,
                        p,
                        cx,
                        move |_, _, cx| {
                            apply_entity.update(cx, |field, cx| field.submit_now(cx));
                        },
                    )
                    .tooltip(tooltip_view("Apply the typed shortcut (Enter).", p))
                    .child("Apply"),
                )
                .child(
                    button(
                        format!("cancel-shortcut-{id}"),
                        "Cancel typing shortcut",
                        false,
                        true,
                        p,
                        cx,
                        |me, window, cx| {
                            me.manual_shortcut.clear();
                            me.shortcut_feedback = None;
                            me.focus.focus(window, cx);
                            cx.notify();
                        },
                    )
                    .tooltip(tooltip_view(
                        "Cancel without changing this shortcut (Esc).",
                        p,
                    ))
                    .child("Cancel"),
                )
                .child(secondary("Enter to apply · Esc to cancel", p))
        });
        let tip = shortcut_tooltip(&id, &entry.default);
        let unavailable =
            (self.data.options.shortcuts_enabled && !entry.assigned && !entry.key.is_empty())
                || !entry.conflict.is_empty();
        let conflict_tip = if entry.conflict.is_empty() {
            format!(
                "{} is unavailable in KDE. Free it in KDE Shortcuts or choose another key.",
                entry.key
            )
        } else {
            format!(
                "{}. Reassign it here, free it in KDE Shortcuts, or choose another key.",
                entry.conflict
            )
        };
        column()
            .gap(px(6.0))
            .child(
                row()
                    .gap(px(10.0))
                    .flex_wrap()
                    .child(
                        div()
                            .id(format!("shortcut-label-{id}"))
                            .w(px(220.0))
                            .font_weight(BOLD)
                            .tooltip(tooltip_view(tip.clone(), p))
                            .child(entry.label.clone()),
                    )
                    .child(
                        button(
                            format!("record-{id}"),
                            format!("Record {}", entry.label),
                            is_recording,
                            true,
                            p,
                            cx,
                            move |me, window, cx| {
                                me.manual_shortcut.clear();
                                me.shortcut_feedback = None;
                                me.notice.clear();
                                if me.recording == recorder {
                                    me.recording.clear();
                                } else {
                                    me.recording.clone_from(&recorder);
                                }
                                me.focus.focus(window, cx);
                                cx.notify();
                            },
                        )
                        .w(px(210.0))
                        .h(px(29.0))
                        .border_color(if is_recording { p.blue } else { p.line })
                        .rounded(px(4.0))
                        .font_family("monospace")
                        .when(!is_recording, move |el| el.tooltip(tooltip_view(tip, p)))
                        .child(binding),
                    )
                    .child(
                        button(
                            format!("type-{id}"),
                            "Type shortcut",
                            manual,
                            true,
                            p,
                            cx,
                            move |me, window, cx| {
                                me.toggle_manual_shortcut(typed.clone(), window, cx);
                            },
                        )
                        .tooltip(tooltip_view(
                            "Type a shortcut manually if Plasma intercepts it before recording.",
                            p,
                        ))
                        .child("Type…"),
                    )
                    .child(
                        button(
                            format!("reset-{id}"),
                            format!("Reset {}", entry.label),
                            false,
                            entry.key != entry.default,
                            p,
                            cx,
                            move |me, window, cx| {
                                me.recording.clear();
                                me.manual_shortcut.clear();
                                me.shortcut_feedback = None;
                                me.focus.focus(window, cx);
                                me.send(UiCommand::ChangeShortcut {
                                    id: reset_id.clone(),
                                    key: reset_default.clone(),
                                    force: false,
                                });
                                cx.notify();
                            },
                        )
                        .tooltip(tooltip_view(
                            format!("Restore default shortcut ({}).", entry.default),
                            p,
                        ))
                        .child("↺"),
                    )
                    .child(
                        button(
                            format!("clear-{id}"),
                            format!("Clear {}", entry.label),
                            false,
                            !entry.key.is_empty(),
                            p,
                            cx,
                            move |me, window, cx| {
                                me.recording.clear();
                                me.manual_shortcut.clear();
                                me.shortcut_feedback = None;
                                me.focus.focus(window, cx);
                                me.send(UiCommand::ChangeShortcut {
                                    id: clear_id.clone(),
                                    key: String::new(),
                                    force: false,
                                });
                                cx.notify();
                            },
                        )
                        .tooltip(tooltip_view("Disable this shortcut.", p))
                        .child("×"),
                    )
                    .when(unavailable, |element| {
                        element.child(
                            div()
                                .id(format!("conflict-{id}"))
                                .text_color(p.red)
                                .text_size(px(12.0))
                                .tooltip(tooltip_view(conflict_tip, p))
                                .child(if entry.conflict.is_empty() {
                                    "Unavailable".to_owned()
                                } else {
                                    entry.conflict.clone()
                                }),
                        )
                    })
                    .when(!entry.conflict.is_empty(), |element| {
                        element.child(
                            command(
                                format!("reassign-{id}"),
                                "Reassign",
                                true,
                                UiCommand::ChangeShortcut {
                                    id: id.clone(),
                                    key: entry.key.clone(),
                                    force: true,
                                },
                                self,
                                cx,
                            )
                            .tooltip(tooltip_view(
                                format!(
                                    "Use {} here and remove it from the other action.",
                                    entry.key
                                ),
                                p,
                            )),
                        )
                    }),
            )
            .when_some(manual_row, |element, editor| element.child(editor))
            .into_any_element()
    }

    pub fn links(&mut self, window: &mut Window, cx: &mut Context<Self>) -> AnyElement {
        let p = self.palette;
        let link_filter_input = self.text_input(
            "link-filter".to_owned(),
            FieldTarget::LinkFilter,
            &self.link_filter.clone(),
            "Find an application",
            "Find an application",
            Some(
                "Filter installed applications to allow as Desktop Collections link targets."
                    .into(),
            ),
            true,
            false,
            window,
            cx,
        );
        let options = &self.data.options;
        let ready = self.setup_available && self.setup.installed;
        let families = [
            ("any", "Any Browser of the Collection"),
            ("firefox", "Firefox"),
            ("chromium", "Chromium"),
            ("chrome", "Chrome"),
            ("brave", "Brave"),
            ("vivaldi", "Vivaldi"),
            ("opera", "Opera"),
            ("edge", "Edge"),
            ("other", "Other"),
        ];
        let query = self.link_filter.to_lowercase();
        let candidates = self
            .data
            .apps
            .iter()
            .filter(|app| {
                app.launchable && (query.is_empty() || app.name.to_lowercase().contains(&query))
            })
            .take(60)
            .map(|app| choice(app.id.clone(), app.name.clone()))
            .collect();
        let link_switch =
            |feature: &'static str, name: &'static str, enabled: bool, tip: &'static str| {
                toggle(
                    format!("links-{feature}"),
                    name,
                    enabled,
                    ready,
                    UiCommand::Setup {
                        feature: feature.to_string(),
                        on: !enabled,
                    },
                    self,
                    cx,
                )
                .tooltip(tooltip_view(tip, p))
            };
        let links = |editor: bool| {
            let field = if editor { "editor" } else { "browser" };
            let choices: Vec<_> = std::iter::once(choice("", "Automatic"))
                .chain(
                    self.data
                        .apps
                        .iter()
                        .filter(|app| if editor { app.editor } else { app.browser })
                        .map(|app| choice(app.id.clone(), app.name.clone())),
                )
                .collect();
            column()
                .gap(px(5.0))
                .max_w(px(558.0))
                .children(self.data.collections.iter().map(|entry| {
                    let id = entry.id.clone();
                    let tip = if editor {
                        format!(
                            "Automatic uses an editor of {}. Choose one if there are several.",
                            entry.name
                        )
                    } else {
                        format!(
                            "Automatic uses a browser of {}. Choose one if there are several.",
                            entry.name
                        )
                    };
                    row()
                        .items_start()
                        .child(
                            div()
                                .w(px(171.0))
                                .pt(px(3.0))
                                .font_weight(BOLD)
                                .text_right()
                                .truncate()
                                .child(entry.name.clone()),
                        )
                        .child(chooser(
                            format!("{field}-{id}"),
                            format!("{} {}", entry.name, field),
                            tip,
                            if editor {
                                &entry.editor
                            } else {
                                &entry.browser
                            },
                            choices.clone(),
                            true,
                            self,
                            cx,
                            move |me, value, _| {
                                me.send(UiCommand::CollectionEdit {
                                    id: id.clone(),
                                    field: field.to_string(),
                                    value: value.to_string(),
                                });
                            },
                        ))
                }))
        };
        column()
            .gap(px(12.0))
            .when(!ready, |element| {
                element.child(secondary(
                    "This copy is not installed, so it cannot open links.",
                    p,
                ))
            })
            .child(
                section(p)
                    .child(heading("Web Links"))
                    .child(secondary(
                        "Links open in the browser of the collection that you are in.",
                        p,
                    ))
                    .child(link_switch(
                        "web",
                        "Open Web Links in the Browser of the Collection",
                        self.setup.web,
                        "Makes Desktop Collections the default browser. It passes each link on to a browser of your collection.",
                    ))
                    .child(
                        row()
                            .max_w(px(500.0))
                            .items_start()
                            .child(div().w(px(171.0)).pt(px(3.0)).text_right().child("Preferred Browser"))
                            .child(chooser(
                                "browser-family",
                                "Preferred Browser",
                                "The browser to look for first in every collection.",
                                &options.browser_family,
                                families
                                    .into_iter()
                                    .map(|(id, name)| choice(id, name))
                                    .collect(),
                                true,
                                self,
                                cx,
                                |me, value, _| {
                                    me.send(UiCommand::SetOption {
                                        key: "browserFamily".to_string(),
                                        value: OptionValue::Text(value.to_string()),
                                    });
                                },
                            )),
                    )
                    .child(
                        option_toggle(
                            "browserFallback",
                            "If It Is Missing, Use Another Browser of the Collection",
                            options.browser_fallback,
                            self,
                            cx,
                        )
                        .tooltip(tooltip_view(
                            "On by default. Otherwise the preferred browser opens the link, even if it belongs to another collection.",
                            p,
                        )),
                    )
                    .child(secondary(
                        self.link_status(self.setup.web, &self.setup.browser),
                        p,
                    ))
                    .child(heading("Browser of Each Collection"))
                    .child(links(false)),
            )
            .child(
                section(p)
                    .child(heading("Editor Links"))
                    .child(secondary(
                        "Links to files and folders open in VS Code, VSCodium or Cursor, depending on the collection that you are in.",
                        p,
                    ))
                    .child(link_switch(
                        "editor",
                        "Open Editor Links in the Editor of the Collection",
                        self.setup.editor,
                        "Makes Desktop Collections the app for vscode://, vscodium:// and cursor:// links. It passes each link on to an editor of your collection.",
                    ))
                    .child(secondary(
                        self.link_status(self.setup.editor, &self.setup.editor_handler),
                        p,
                    ))
                    .child(heading("Editor of Each Collection"))
                    .child(links(true)),
            )
            .child(
                section(p)
                    .child(heading("Links to Apps"))
                    .child(secondary(
                        "Copy a link to an app into your notes or scripts. It opens the app in the collection that you are in. Only apps in this list can be opened.",
                        p,
                    ))
                    .child(link_switch(
                        "application",
                        "Open Links to Apps",
                        self.setup.application,
                        "Makes Desktop Collections the app for desktop-collections:// links.",
                    ))
                    .child(
                        row()
                            .w_full()
                            .max_w(px(595.0))
                            .items_start()
                            .child(div().w(px(208.0)).child(link_filter_input))
                            .child(chooser(
                                "add-link",
                                "Add App",
                                "Let links open this app.",
                                "",
                                candidates,
                                true,
                                self,
                                cx,
                                |me, app, _| {
                                    me.send(UiCommand::AddLink {
                                        app: app.to_string(),
                                    })
                                },
                            )),
                    )
                    .children(self.data.links.iter().map(|link| {
                        let url = format!("desktop-collections://open/{}", link.id);
                        let copy_tip = format!("Copy the link to {}.", link.name);
                        let remove_tip = format!("Links can no longer open {}.", link.name);
                        row()
                            .child(div().w(px(180.0)).truncate().child(link.name.clone()))
                            .child(
                                button(
                                    format!("copy-link-{}", link.id),
                                    "Copy link",
                                    false,
                                    true,
                                    p,
                                    cx,
                                    move |me, _, cx| {
                                        cx.write_to_clipboard(ClipboardItem::new_string(
                                            url.clone(),
                                        ));
                                        me.set_notice("Link copied.".into(), cx);
                                    },
                                )
                                .tooltip(tooltip_view(copy_tip, p))
                                .child("Copy Link"),
                            )
                            .child(
                                command(
                                    format!("remove-link-{}", link.id),
                                    "Remove",
                                    true,
                                    UiCommand::RemoveLink {
                                        id: link.id.clone(),
                                    },
                                    self,
                                    cx,
                                )
                                .tooltip(tooltip_view(remove_tip, p)),
                            )
                    })),
            )
            .child(
                section(p)
                    .child(heading("Safety"))
                    .child(secondary("Links can never run commands.", p))
                    .child(
                        option_toggle(
                            "sanitize",
                            "Check Links to Editors and Apps",
                            options.sanitize,
                            self,
                            cx,
                        )
                        .tooltip(tooltip_view(
                            "On by default. Asks before a link reaches an extension of your editor, and refuses addresses that an app does not know.",
                            p,
                        )),
                    ),
            )
            .into_any_element()
    }

    /// Says which app opens a kind of link if this one does not. `previous` is a desktop file.
    fn link_status(&self, enabled: bool, previous: &str) -> String {
        let id = previous.trim_end_matches(".desktop");
        let app = self.data.apps.iter().find(|app| app.id == id);
        match (enabled, app) {
            (true, Some(app)) => {
                format!("Active. If you turn it off, {} opens them again.", app.name)
            }
            (true, None) => "Active.".to_owned(),
            (false, _) => "Inactive. The app that you chose in KDE opens them.".to_owned(),
        }
    }

    pub fn diagnostics(&self, cx: &Context<Self>) -> AnyElement {
        let d = &self.diagnostics;
        let p = self.palette;
        let outputs = std::iter::once(choice("", "All outputs"))
            .chain(
                d.outputs
                    .iter()
                    .map(|output| choice(output.id.clone(), output.name.clone())),
            )
            .collect();
        let desktops = std::iter::once(choice("", "All desktops"))
            .chain(d.desktops.iter().cloned())
            .collect();
        let windows = std::iter::once(choice("", "All windows"))
            .chain(d.windows.iter().map(|window| {
                choice(
                    window.id.clone(),
                    format!("{} · {}", window.title, window.app),
                )
            }))
            .collect();
        let text = diagnostic_text(
            d,
            &self.diagnostics_output,
            &self.diagnostics_desktop,
            &self.diagnostics_window,
        );
        let copy = text.clone();
        column()
            .gap(px(11.0))
            .child(
                row()
                    .max_w(px(625.0))
                    .items_start()
                    .child(div().w(px(95.0)).text_right().child("Display"))
                    .child(chooser(
                        "diag-output",
                        "Display",
                        "Filter diagnostic output by display.",
                        &self.diagnostics_output,
                        outputs,
                        true,
                        self,
                        cx,
                        |me, id, cx| {
                            me.diagnostics_output = id.to_owned();
                            cx.notify();
                        },
                    )),
            )
            .child(
                row()
                    .max_w(px(625.0))
                    .items_start()
                    .child(div().w(px(95.0)).text_right().child("Desktop"))
                    .child(chooser(
                        "diag-desktop",
                        "Desktop",
                        "Filter diagnostic output by virtual desktop.",
                        &self.diagnostics_desktop,
                        desktops,
                        true,
                        self,
                        cx,
                        |me, id, cx| {
                            me.diagnostics_desktop = id.to_owned();
                            cx.notify();
                        },
                    )),
            )
            .child(
                row()
                    .max_w(px(625.0))
                    .items_start()
                    .child(div().w(px(95.0)).text_right().child("Window"))
                    .child(chooser(
                        "diag-window",
                        "Window",
                        "Filter diagnostic output to a specific KWin window.",
                        &self.diagnostics_window,
                        windows,
                        true,
                        self,
                        cx,
                        |me, id, cx| {
                            me.diagnostics_window = id.to_owned();
                            cx.notify();
                        },
                    )),
            )
            .child(
                row()
                    .justify_between()
                    .child(
                        div()
                            .font_weight(BOLD)
                            .text_color(if d.ready { p.green } else { p.red })
                            .child(if d.ready {
                                "●  Plasma Wayland connected"
                            } else {
                                "●  Waiting for Plasma Wayland"
                            }),
                    )
                    .child(secondary(
                        if d.independent {
                            "Independent outputs"
                        } else {
                            "Shared desktops"
                        },
                        p,
                    )),
            )
            .child(
                row().justify_between().child(heading("Output")).child(
                    row()
                        .child(
                            command(
                                "diagnostic-refresh",
                                "Refresh",
                                true,
                                UiCommand::RequestDiagnostics,
                                self,
                                cx,
                            )
                            .tooltip(tooltip_view(
                                "Refresh live KWin display, virtual desktop, and window diagnostics.",
                                p,
                            )),
                        )
                        .child(
                            button(
                                "diagnostic-copy",
                                "Copy Output",
                                !text.is_empty(),
                                true,
                                p,
                                cx,
                                move |me, _, cx| {
                                    cx.write_to_clipboard(ClipboardItem::new_string(copy.clone()));
                                    me.set_notice("Diagnostic output copied.".into(), cx);
                                },
                            )
                            .tooltip(tooltip_view(
                                "Copy the current diagnostics output to the clipboard.",
                                p,
                            ))
                            .child("Copy Output"),
                        ),
                ),
            )
            .child(
                div()
                    .id("diagnostic-log")
                    .bg(p.well)
                    .border_1()
                    .border_color(p.line)
                    .min_h(px(252.0))
                    .max_h(px(330.0))
                    .overflow_y_scroll()
                    .overflow_x_hidden()
                    .p(px(12.0))
                    .font_family("monospace")
                    .text_size(px(11.0))
                    .line_height(px(15.0))
                    .child(text),
            )
            .child(heading("Inspect Desktops"))
            .child(
                row()
                    .flex_wrap()
                    .child(
                        command(
                            "diagnostic-kcm",
                            "Open KDE Virtual Desktops",
                            true,
                            UiCommand::OpenKcm {
                                panel: "kcm_kwin_virtualdesktops".to_string(),
                            },
                            self,
                            cx,
                        )
                        .tooltip(tooltip_view(
                            "Open KDE Plasma's Virtual Desktops settings.",
                            p,
                        )),
                    )
                    .child(
                        command(
                            "diagnostic-local",
                            "Open Settings Folder",
                            true,
                            UiCommand::OpenConfig,
                            self,
                            cx,
                        )
                        .tooltip(tooltip_view(
                            "Open the folder that contains settings.json.",
                            p,
                        )),
                    ),
            )
            .into_any_element()
    }
}

fn shortcut_tooltip(id: &str, default: &str) -> String {
    let base = match id {
        "previous" => "Set the shortcut that switches to the previous desktop collection.",
        "next" => "Set the shortcut that switches to the next desktop collection.",
        "restore" => "Set the shortcut that restores the active collection's desktop assignments.",
        "settings" => {
            "Set the shortcut that shows or hides the Desktop Collections settings window."
        }
        "switcher" => {
            "Set the shortcut that opens or advances the Desktop Collections app switcher."
        }
        _ => "Set the direct shortcut for this desktop collection.",
    };
    format!("{base} Default: {default}.")
}

fn diagnostic_text(data: &Diagnostics, output: &str, desktop: &str, window: &str) -> String {
    let mut text = format!(
        "KWin window and virtual-desktop management · {}\n",
        if data.ready {
            "available"
        } else {
            "unavailable"
        }
    );
    let _ = writeln!(
        text,
        "Active collection  {}\nActivity           {}\nFocused window     {}\n",
        data.collection, data.activity, data.active
    );
    text.push_str("Displays\n");
    for display in data
        .outputs
        .iter()
        .filter(|entry| output.is_empty() || output == entry.id)
    {
        let scale = if display.scale > 0.0 {
            format!("{}×", display.scale)
        } else {
            "scale unavailable".to_owned()
        };
        let _ = writeln!(
            text,
            "  {:<13} {} × {} logical · {}{} · {}",
            display.name,
            display.width,
            display.height,
            scale,
            if display.primary { " · primary" } else { "" },
            display.desktop
        );
    }
    text.push_str("\nVirtual Desktops\n");
    for entry in data
        .desktops
        .iter()
        .filter(|entry| desktop.is_empty() || desktop == entry.id)
    {
        let _ = writeln!(text, "  {:<20} {}", entry.name, entry.id);
    }
    text.push_str("\nWindows\n");
    for entry in data.windows.iter().filter(|entry| {
        (output.is_empty() || output == entry.output)
            && (window.is_empty() || window == entry.id)
            && (desktop.is_empty() || entry.sticky || entry.desktops.iter().any(|id| id == desktop))
    }) {
        let destinations = entry
            .desktops
            .iter()
            .map(|id| {
                data.desktops
                    .iter()
                    .find(|d| d.id == *id)
                    .map_or(id.as_str(), |d| d.name.as_str())
            })
            .collect::<Vec<_>>()
            .join(", ");
        let _ = writeln!(
            text,
            "  {} · {} · {}\n    {} · {}{}{}\n    Activities  {}",
            entry.title,
            entry.app,
            entry.id,
            entry.output,
            if entry.sticky {
                "All Desktops"
            } else {
                &destinations
            },
            if entry.minimized { " · minimized" } else { "" },
            if entry.movable { " · movable" } else { "" },
            if entry.activities.is_empty() {
                "all".to_owned()
            } else {
                entry.activities.join(", ")
            }
        );
    }
    text
}

pub fn portable_key(key: &Keystroke) -> Option<String> {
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
        assert_eq!(
            portable_key(&Keystroke::parse("super-tab").unwrap()).as_deref(),
            Some("Meta+Tab")
        );
        assert_eq!(
            portable_key(&Keystroke::parse("ctrl-super-up").unwrap()).as_deref(),
            Some("Meta+Ctrl+Up")
        );
        assert_eq!(
            portable_key(&Keystroke::parse("ctrl-pageup").unwrap()).as_deref(),
            Some("Ctrl+PgUp")
        );
        assert_eq!(
            portable_key(&Keystroke::parse("super-!").unwrap()).as_deref(),
            Some("Meta+!")
        );
        assert_eq!(
            portable_key(&Keystroke::parse("super-+").unwrap()).as_deref(),
            Some("Meta++")
        );
        assert_eq!(
            portable_key(&Keystroke::parse("ctrl-alt-insert").unwrap()).as_deref(),
            Some("Ctrl+Alt+Insert")
        );
        assert_eq!(portable_key(&Keystroke::parse("tab").unwrap()), None);
    }
}
