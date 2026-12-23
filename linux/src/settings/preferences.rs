use super::{FieldTarget, Settings, widgets::*};
use crate::platform::{Appearance, Diagnostics, OptionValue, Shortcut, UiCommand};
use crate::style::{BOLD, icon};
use gpui::{AnyElement, ClipboardItem, Context, Div, Keystroke, Window, div, prelude::*, px};
use std::fmt::Write;

impl Settings {
    pub fn general(&self, width: f32, cx: &Context<Self>) -> AnyElement {
        let p = self.palette;
        let options = &self.data.options;
        let fit = RangeValues {
            label: "Fit-to-space range",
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
            label: "Usage-based range",
            tooltip: "Adjust how much frequently used app icons grow and less-used icons shrink.",
            keys: ["usageMin", "usageMax"],
            low: 0.55,
            high: 1.5,
            values: [
                self.slider_value("usageMin", options.usage_min.max(0.55)),
                self.slider_value("usageMax", options.usage_max.max(1.0)),
            ],
            step: 0.01,
            suffix: "×",
            pivot: Some(1.0),
        };
        let mode = [
            ("0", "Hide Quick Access"),
            ("1", "Merge into collection rows"),
            ("2", "Show Quick Access row"),
        ];
        let preview_width = (width - 31.0).clamp(245.0, 620.0);
        let previews = if self.preview_fit {
            [
                ("Minimum", fit.values[0], fit.format(fit.values[0])),
                ("Normal", 64.0, "64 px".to_owned()),
                ("Maximum", fit.values[1], fit.format(fit.values[1])),
            ]
        } else {
            [
                (
                    "Minimum",
                    56.0 * usage.values[0],
                    usage.format(usage.values[0]),
                ),
                ("Normal", 56.0, "1.00×".to_owned()),
                (
                    "Maximum",
                    56.0 * usage.values[1],
                    usage.format(usage.values[1]),
                ),
            ]
        };
        column()
            .gap(px(12.0))
            .child(
                section(p)
                    .child(secondary(
                        "Controls how Desktop Collections participates in your Plasma session.",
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
                            "Add or remove Desktop Collections from Plasma autostart.",
                            p,
                        )),
                    )
                    .child(
                        row().flex_wrap().child(heading("Appearance")).children(
                            [
                                (
                                    Appearance::System,
                                    "system",
                                    "System",
                                    "Follow the live Plasma color scheme.",
                                ),
                                (
                                    Appearance::Light,
                                    "light",
                                    "Light",
                                    "Always use the light appearance for Settings and the switcher.",
                                ),
                                (
                                    Appearance::Dark,
                                    "dark",
                                    "Dark",
                                    "Always use the dark appearance for Settings and the switcher.",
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
                    )
                    .when(!self.setup.installed, |element| {
                        element.child(secondary(
                            "Running from a build. Install per user to manage startup and KDE link defaults.",
                            p,
                        ))
                    })
                    .child(
                        row().child(
                            command(
                                "general-kcm",
                                "Open Keyboard Settings",
                                true,
                                UiCommand::OpenKcm {
                                    panel: "kcm_keys".to_string(),
                                },
                                self,
                                cx,
                            )
                            .tooltip(tooltip_view(
                                "Open KDE Plasma's Keyboard Shortcuts settings.",
                                p,
                            )),
                        ),
                    ),
            )
            .child(
                section(p)
                    .child(secondary(
                        if self.data.independent {
                            "Desktop Collections keeps KWin's virtual desktop count aligned with your collections across independent outputs by default."
                        } else {
                            "Desktop Collections keeps KWin's virtual desktop count aligned with your collection count by default."
                        },
                        p,
                    ))
                    .child(
                        option_toggle(
                            "autoManageDesktops",
                            "Automatically Manage Virtual Desktops",
                            options.auto_manage_desktops,
                            self,
                            cx,
                        )
                        .tooltip(tooltip_view(
                            "On by default. Automatically create or remove KWin virtual desktops when adding or removing collections.",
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
                                "Open KDE Plasma's Virtual Desktops settings.",
                                p,
                            )),
                        ),
                    ),
            )
            .child(
                section(p)
                    .child(secondary(format!("Configure the {} switcher.", self.switcher_key()), p))
                    .child(divider("Navigation & Selection", p))
                    .child(
                        option_toggle(
                            "searchAll",
                            "Search All Collections",
                            options.search_all,
                            self,
                            cx,
                        )
                        .tooltip(tooltip_view(
                            "On by default. Search every collection while typing in the switcher. Current-collection and Quick Access matches remain preferred.",
                            p,
                        )),
                    )
                    .child(
                        toggle(
                            "browse-desktops",
                            "Change Collections Only After App Selection",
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
                            "On by default. Turn this off to switch desktops immediately while browsing collections with Up and Down.",
                            p,
                        )),
                    )
                    .child(
                        option_toggle(
                            "groupWindows",
                            "Show Individual Windows for Multi-window Apps",
                            options.group_windows,
                            self,
                            cx,
                        )
                        .tooltip(tooltip_view(
                            "List each open window separately in the switcher instead of grouping windows by application.",
                            p,
                        )),
                    )
                    .child(divider("Icon Sizing", p))
                    .child(
                        option_toggle(
                            "fit",
                            "Resize Icons to Fit Available Space",
                            options.fit,
                            self,
                            cx,
                        )
                        .tooltip(tooltip_view(
                            "On by default. Grow the selected collection's icons when space is available, while preserving the number of icons that fit on each row.",
                            p,
                        )),
                    )
                    .child(
                        option_toggle(
                            "adaptive",
                            "Adapt App Icon Size to Usage",
                            options.adaptive,
                            self,
                            cx,
                        )
                        .tooltip(tooltip_view(
                            "On by default. Frequently used app icons grow and less-used icons shrink within the selected range.",
                            p,
                        )),
                    )
                    .child(
                        row()
                            .flex_wrap()
                            .gap(px(5.0))
                            .pt(px(3.0))
                            .child(secondary("Preview", p))
                            .child(
                                button(
                                    "usage-preview",
                                    "Usage-based sizing",
                                    !self.preview_fit,
                                    true,
                                    p,
                                    cx,
                                    |me, _, cx| {
                                        me.preview_fit = false;
                                        cx.notify();
                                    },
                                )
                                .tooltip(tooltip_view(
                                    "Preview minimum, normal, and maximum icon sizes from usage weighting.",
                                    p,
                                ))
                                .child("Usage"),
                            )
                            .child(
                                button(
                                    "fit-preview",
                                    "Fit-to-space sizing",
                                    self.preview_fit,
                                    true,
                                    p,
                                    cx,
                                    |me, _, cx| {
                                        me.preview_fit = true;
                                        cx.notify();
                                    },
                                )
                                .tooltip(tooltip_view(
                                    "Preview minimum, normal, and maximum icon sizes from fit-to-space scaling.",
                                    p,
                                ))
                                .child("Fit to Space"),
                            ),
                    )
                    .child(row().w(px(preview_width)).gap(px(0.0)).h(px(131.0)).children(
                        previews.into_iter().map(|(name, size, value)| {
                            column()
                                .flex_1()
                                .gap(px(3.0))
                                .items_center()
                                .justify_center()
                                .child(
                                    div()
                                        .h(px(91.0))
                                        .flex()
                                        .items_center()
                                        .justify_center()
                                        .child(icon(
                                            &self.theme,
                                            "utilities-terminal",
                                            "Terminal",
                                            size,
                                            1.0,
                                            p,
                                        )),
                                )
                                .child(
                                    div()
                                        .text_size(px(11.0))
                                        .font_weight(BOLD)
                                        .text_color(p.dim)
                                        .child(format!("{name} {value}")),
                                )
                        }),
                    ))
                    .child(range(fit, preview_width, self, cx))
                    .child(range(usage, preview_width, self, cx))
                    .child(divider("Quick Access", p))
                    .child(
                        row()
                            .w_full()
                            .max_w(px(492.0))
                            .items_start()
                            .child(div().w(px(144.0)).child("Quick Access Apps"))
                            .child(chooser(
                                "quick-mode",
                                "Quick Access display",
                                "Choose whether Quick Access is hidden, merged into collections, or shown as a separate row.",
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
                            "Connect Quick Access Window Copies",
                            options.connect_duplicates,
                            self,
                            cx,
                        )
                        .tooltip(tooltip_view(
                            "On by default. Draw a blue line between matching Quick Access and current-collection windows.",
                            p,
                        )),
                    )
                    .child(divider("App Launching", p))
                    .child(
                        option_toggle(
                            "reopen",
                            "Reopen Running Apps Without Visible Windows",
                            options.reopen,
                            self,
                            cx,
                        )
                        .tooltip(tooltip_view(
                            "On by default. Selecting a running app without a visible normal window sends a reopen request.",
                            p,
                        )),
                    ),
            )
            .child(self.updates(cx))
            .child(
                section(p)
                    .child(heading("Maintenance"))
                    .child(secondary(self.data.config_path.clone(), p))
                    .child(
                        option_toggle(
                            "keepRunningInBackground",
                            "Keep Running in Background When Closing Settings",
                            options.keep_running_in_background,
                            self,
                            cx,
                        )
                        .tooltip(tooltip_view(
                            "On by default. Turn off so closing the Settings window completely quits Desktop Collections and stops its background service.",
                            p,
                        )),
                    )
                    .child(
                        row()
                            .flex_wrap()
                            .child(
                                button(
                                    "restart",
                                    "Restart Desktop Collections",
                                    false,
                                    true,
                                    p,
                                    cx,
                                    |_, _, cx| crate::Restart::request(cx),
                                )
                                .tooltip(tooltip_view("Quit and reopen Desktop Collections.", p))
                                .child("Restart Desktop Collections"),
                            )
                            .child(
                                button(
                                    "quit-app",
                                    "Quit Desktop Collections",
                                    false,
                                    true,
                                    p,
                                    cx,
                                    |me, _, cx| crate::quit_app(&me.bridge, cx),
                                )
                                .text_color(p.red)
                                .hover(move |style| {
                                    style
                                        .bg(p.red.alpha(0.18))
                                        .border_color(p.red.alpha(0.6))
                                })
                                .tooltip(tooltip_view(
                                    "Completely close Desktop Collections and stop its background service and global shortcuts (Ctrl+Q).",
                                    p,
                                ))
                                .child("Quit Desktop Collections"),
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
                                    "Open the folder that contains settings.json.",
                                    p,
                                )),
                            )
                            .child(
                                button(
                                    "reset-options",
                                    "Reset Switcher Settings",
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
                                    "Restore behavior preferences to their defaults while preserving collections and apps.",
                                    p,
                                ))
                                .child(if self.confirmation == "reset-options" {
                                    "Confirm Reset"
                                } else {
                                    "Reset Switcher Settings"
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
            .child(toggle(
                "updates",
                "Automatic Updates",
                self.setup.updates,
                installed,
                UiCommand::Setup {
                    feature: "updates".to_string(),
                    on: !self.setup.updates,
                },
                self,
                cx,
            ))
            .child(secondary(
                "Looks for a new version on GitHub once a day and installs it. While this is off, only the button connects to the internet.",
                p,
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
        for id in ["settings", "switcher"] {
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
                            "Register or release Desktop Collections global shortcuts with KDE KGlobalAccel.",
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
                            "Open Plasma's global Shortcuts settings to inspect or change KDE bindings.",
                            p,
                        )),
                    ),
            )
            .when_some(feedback_banner, |el, banner| el.child(banner))
            .child(heading("Collection Navigation"))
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
                                "Open Collections 1 through 9 with the matching number. Use 0 for Collection 10.",
                                p,
                            ))
                            .child("Direct Collection 1…10"),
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
                            "Open Collections 1 through 9 with the matching number. Use 0 for Collection 10.",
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
            .child(heading("Desktop Collections"))
            .children(app_rows)
            .child(secondary(
                "Click a binding to record a shortcut, or click Type… to enter chords intercepted by Plasma (such as Meta+Tab or Meta+Ctrl+Up).",
                p,
            ))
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
            ("any", "Any collection browser"),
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
            column().gap(px(5.0)).max_w(px(558.0)).children(self.data.collections.iter().map(
                |entry| {
                    let id = entry.id.clone();
                    let tip = if editor {
                        format!(
                            "Choose an exact compatible editor for {}, or use automatic collection routing.",
                            entry.name
                        )
                    } else {
                        format!(
                            "Choose an exact browser app for {}, or use automatic collection routing.",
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
                            if editor { &entry.editor } else { &entry.browser },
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
                },
            ))
        };
        column()
            .gap(px(12.0))
            .when(!ready, |element| {
                element.child(secondary(
                    "Install Desktop Collections per user to change default link handlers from this page.",
                    p,
                ))
            })
            .child(
                section(p)
                    .child(secondary(
                        "Route HTTP and HTTPS links to a browser selected for the active collection.",
                        p,
                    ))
                    .child(link_switch(
                        "web",
                        "Route Web Links by Collection",
                        self.setup.web,
                        "Make Desktop Collections the HTTP and HTTPS handler and route links using the active collection.",
                    ))
                    .child(
                        row()
                            .max_w(px(500.0))
                            .items_start()
                            .child(div().w(px(171.0)).text_right().child("Default Browser Family"))
                            .child(chooser(
                                "browser-family",
                                "Default Browser Family",
                                "Choose the browser family Desktop Collections should look for in every collection before considering other assigned browsers.",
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
                            "Use Another Browser Assigned to the Collection",
                            options.browser_fallback,
                            self,
                            cx,
                        )
                        .tooltip(tooltip_view(
                            "When the preferred browser family is unavailable in a collection, use another browser assigned to that collection before falling back outside it.",
                            p,
                        )),
                    )
                    .child(secondary(
                        handler_status(self.setup.web, &self.setup.browser),
                        p,
                    ))
                    .child(
                        row().child(heading("Collection Browsers")).child(
                            command(
                                "refresh-browsers",
                                "Refresh Browsers",
                                true,
                                UiCommand::RefreshApps,
                                self,
                                cx,
                            )
                            .tooltip(tooltip_view("Rescan installed browsers.", p)),
                        ),
                    )
                    .child(links(false)),
            )
            .child(
                section(p)
                    .child(secondary(
                        "Route VS Code, VSCodium, and Cursor links to the editor selected for the active collection.",
                        p,
                    ))
                    .child(link_switch(
                        "editor",
                        "Route Editor Links by Collection",
                        self.setup.editor,
                        "Make Desktop Collections the vscode://, vscodium://, and cursor:// handler and select a compatible editor using the active collection.",
                    ))
                    .child(secondary(
                        handler_status(self.setup.editor, &self.setup.editor_handler),
                        p,
                    ))
                    .child(
                        row().child(heading("Collection Editors")).child(
                            command(
                                "refresh-editors",
                                "Refresh Editors",
                                true,
                                UiCommand::RefreshApps,
                                self,
                                cx,
                            )
                            .tooltip(tooltip_view(
                                "Rescan installed VS Code, VSCodium, and Cursor apps.",
                                p,
                            )),
                        ),
                    )
                    .child(links(true)),
            )
            .child(
                section(p)
                    .child(heading("Application Links"))
                    .child(link_switch(
                        "application",
                        "Handle desktop-collections:// Links",
                        self.setup.application,
                        "Register Desktop Collections as the desktop-collections:// link handler for allowlisted apps.",
                    ))
                    .child(
                        row()
                            .w_full()
                            .max_w(px(595.0))
                            .items_start()
                            .child(div().w(px(208.0)).child(link_filter_input))
                            .child(chooser(
                                "add-link",
                                "Add application link",
                                "Choose an application to permit as a Desktop Collections link target.",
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
                        let copy_tip = format!(
                            "Copy a link that opens {} in the active collection.",
                            link.name
                        );
                        let remove_tip =
                            format!("Stop allowing links to target {}.", link.name);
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
                                        me.set_notice("Application link copied.".into(), cx);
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
                    .child(heading("Security"))
                    .child(
                        option_toggle(
                            "sanitize",
                            "Validate Editor and Application Link Payloads",
                            options.sanitize,
                            self,
                            cx,
                        )
                        .tooltip(tooltip_view(
                            "On by default. Restrict editor links and generic payloads to URL forms declared safe for the selected application.",
                            p,
                        )),
                    )
                    .child(secondary(
                        "Validates remote editor authorities and checks application link payloads against registered URL schemes.",
                        p,
                    )),
            )
            .into_any_element()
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

fn handler_status(enabled: bool, previous: &str) -> String {
    match (enabled, previous.is_empty()) {
        (true, false) => format!("Active · previous KDE handler {previous}"),
        (true, true) => "Active · no previous KDE handler recorded".to_owned(),
        (false, _) => "Inactive · links use the current KDE handler".to_owned(),
    }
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
