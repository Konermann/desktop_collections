use super::{Settings, widgets::*};
use crate::platform::{Appearance, Diagnostics, Shortcut};
use crate::style::{BOLD, icon};
use gpui::{AnyElement, ClipboardItem, Context, Keystroke, div, prelude::*, px};
use serde_json::json;
use std::fmt::Write;

impl Settings {
    pub fn general(&self, width: f32, cx: &Context<Self>) -> AnyElement {
        let p = self.palette;
        let options = &self.data.options;
        let fit = RangeValues {
            label: "Fit-to-space range",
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
        let active = self
            .data
            .shortcuts
            .iter()
            .find(|shortcut| shortcut.id == "switcher")
            .map(|shortcut| shortcut.key.as_str())
            .filter(|key| !key.is_empty())
            .unwrap_or("the switcher shortcut");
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
        column().gap(px(12.0))
            .child(section(p)
                .child(secondary("Controls how Desktop Collections participates in your Plasma session.", p))
                .child(toggle("start-at-login", "Start Desktop Collections at Login", self.setup.autostart, self.setup_available && self.setup.installed,
                    json!({"cmd":"setup","feature":"autostart","on":!self.setup.autostart}), self, cx))
                .child(row().flex_wrap().child(heading("Appearance")).children([
                    (Appearance::System, "system", "System"),
                    (Appearance::Light, "light", "Light"),
                    (Appearance::Dark, "dark", "Dark"),
                ].into_iter().map(|(choice, value, label)| {
                    let selected = options.appearance == choice;
                    button(format!("appearance-{value}"), label, selected, true, p, cx, move |me, _, _| {
                        me.send(json!({"cmd":"option","key":"appearance","value":value}));
                    }).aria_selected(selected).child(label)
                })))
                .when(!self.setup.installed, |element| element.child(secondary("Running from a build. Install per user to manage startup and KDE link defaults.", p)))
                .child(row().child(command("general-kcm", "⌨  Open Keyboard Settings", true,
                    json!({"cmd":"open_kcm","panel":"kcm_keys"}), self, cx))))
            .child(section(p)
                .child(secondary(if self.data.independent { "KWin uses a separate active desktop on each output. Assign them in Collections." }
                    else { "KWin shares the active desktop across its outputs. Collections use that shared desktop." }, p))
                .child(row().child(command("general-desktops", "Open Virtual Desktop Settings", true,
                    json!({"cmd":"open_kcm","panel":"kcm_kwin_virtualdesktops"}), self, cx))))
            .child(section(p)
                .child(secondary(format!("Configure the {} switcher.", active), p))
                .child(divider("Navigation & Selection", p))
                .child(option_toggle("searchAll", "Search All Collections", options.search_all, self, cx))
                .child(toggle("browse-desktops", "Change Collections Only After App Selection", !options.apply_while_browsing, true,
                    json!({"cmd":"option","key":"applyWhileBrowsing","value":!options.apply_while_browsing}), self, cx))
                .child(option_toggle("groupWindows", "Show Individual Windows for Multi-window Apps", options.group_windows, self, cx))
                .child(divider("Icon Sizing", p))
                .child(option_toggle("fit", "Resize Icons to Fit Available Space", options.fit, self, cx))
                .child(option_toggle("adaptive", "Adapt App Icon Size to Usage", options.adaptive, self, cx))
                .child(row().flex_wrap().gap(px(5.0)).pt(px(3.0))
                    .child(secondary("Preview", p))
                    .child(button("usage-preview", "Usage-based sizing", !self.preview_fit, true, p, cx,
                        |me, _, cx| { me.preview_fit = false; cx.notify(); }).child("Usage"))
                    .child(button("fit-preview", "Fit-to-space sizing", self.preview_fit, true, p, cx,
                        |me, _, cx| { me.preview_fit = true; cx.notify(); }).child("Fit to Space")))
                .child(row().w(px(preview_width)).gap(px(0.0)).h(px(131.0)).children(previews.into_iter().map(|(name, size, value)| {
                    column().flex_1().gap(px(3.0)).items_center().justify_center()
                        .child(div().h(px(91.0)).flex().items_center().justify_center()
                            .child(icon(&self.theme, "utilities-terminal", "Terminal", size, 1.0, p)))
                        .child(div().text_size(px(11.0)).font_weight(BOLD).text_color(p.dim).child(format!("{name} {value}")))
                })))
                .child(range(fit, preview_width, self, cx))
                .child(range(usage, preview_width, self, cx))
                .child(divider("Quick Access", p))
                .child(row().w_full().max_w(px(492.0)).items_start().child(div().w(px(144.0)).child("Quick Access Apps"))
                    .child(chooser("quick-mode", "Quick Access display", &options.quick_mode.to_string(),
                        mode.into_iter().map(|(id, name)| choice(id, name)).collect(), true, self, cx,
                        |me, mode, _| if let Ok(value) = mode.parse::<i32>() {
                            me.send(json!({"cmd":"option","key":"quickMode","value":value}));
                        })))
                .child(option_toggle("connectDuplicates", "Connect Quick Access Window Copies", options.connect_duplicates, self, cx))
                .child(divider("App Launching", p))
                .child(option_toggle("reopen", "Reopen Running Apps Without Visible Windows", options.reopen, self, cx)))
            .child(section(p)
                .child(heading("Maintenance"))
                .child(secondary(self.data.config_path.clone(), p))
                .child(row().flex_wrap()
                    .child(button("restart", "Restart Desktop Collections", false, true, p, cx,
                        |_, _, cx| crate::Restart::request(cx)).child("Restart Desktop Collections"))
                    .child(command("open-local-settings", "Open Settings Folder", true, json!({"cmd":"open_config"}), self, cx))
                    .child(button("reset-options", "Reset Switcher Settings", self.confirmation == "reset-options", true, p, cx,
                        |me, _, cx| {
                            if me.confirmation == "reset-options" {
                                me.send(json!({"cmd":"option_reset"}));
                                me.confirmation.clear();
                            } else {
                                me.confirmation = "reset-options".to_owned();
                            }
                            cx.notify();
                        }).child(if self.confirmation == "reset-options" { "Confirm Reset" } else { "Reset Switcher Settings" }))))
            .into_any_element()
    }

    pub fn shortcuts(&self, cx: &Context<Self>) -> AnyElement {
        let p = self.palette;
        let enabled = self.data.options.shortcuts_enabled;
        let find = |id: &str| self.data.shortcuts.iter().find(|entry| entry.id == id);
        let direct_prefix = find("collection-1")
            .map(|entry| entry.key.as_str())
            .unwrap_or("");
        column()
            .gap(px(10.0))
            .child(toggle(
                "shortcuts-enabled",
                "Enable Desktop Collections Shortcuts",
                enabled,
                self.data.ready,
                json!({"cmd":"shortcuts_enabled","on":!enabled}),
                self,
                cx,
            ))
            .child(heading("Collection Navigation"))
            .children(
                ["previous", "next", "restore"]
                    .into_iter()
                    .filter_map(find)
                    .map(|key| self.shortcut(key, cx)),
            )
            .child(
                row()
                    .gap(px(10.0))
                    .child(
                        div()
                            .w(px(220.0))
                            .font_weight(BOLD)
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
                        .child(if self.show_direct {
                            "Hide individual shortcuts".to_owned()
                        } else {
                            format!("{direct_prefix} … Edit")
                        }),
                    ),
            )
            .when(self.show_direct, |element| {
                element.children(
                    self.data
                        .shortcuts
                        .iter()
                        .filter(|entry| entry.id.starts_with("collection-"))
                        .map(|key| self.shortcut(key, cx)),
                )
            })
            .child(heading("Desktop Collections"))
            .children(
                ["settings", "switcher"]
                    .into_iter()
                    .filter_map(find)
                    .map(|key| self.shortcut(key, cx)),
            )
            .child(secondary(
                "Click a binding to record it. Use Type… for chords already intercepted by Plasma.",
                p,
            ))
            .into_any_element()
    }

    fn shortcut(&self, entry: &Shortcut, cx: &Context<Self>) -> impl IntoElement {
        let p = self.palette;
        let id = entry.id.clone();
        let recorder = id.clone();
        let typed = id.clone();
        let binding = if self.recording == id {
            "Press keys…".to_owned()
        } else if entry.key.is_empty() {
            "Unassigned".to_owned()
        } else {
            entry.key.clone()
        };
        let manual = self.manual_shortcut == id;
        row()
            .gap(px(10.0))
            .flex_wrap()
            .child(
                div()
                    .w(px(220.0))
                    .font_weight(BOLD)
                    .child(entry.label.clone()),
            )
            .child(
                button(
                    format!("record-{id}"),
                    format!("Record {}", entry.label),
                    self.recording == id,
                    true,
                    p,
                    cx,
                    move |me, _, cx| {
                        me.manual_shortcut.clear();
                        me.recording.clone_from(&recorder);
                        me.notice.clear();
                        cx.notify();
                    },
                )
                .w(px(210.0))
                .h(px(29.0))
                .border_color(p.line)
                .rounded(px(4.0))
                .font_family("monospace")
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
                    move |me, _, cx| {
                        me.recording.clear();
                        me.manual_shortcut = if me.manual_shortcut == typed {
                            String::new()
                        } else {
                            typed.clone()
                        };
                        cx.notify();
                    },
                )
                .child("Type…"),
            )
            .child(
                command(
                    format!("reset-{id}"),
                    "↺",
                    entry.key != entry.default,
                    json!({"cmd":"shortcut","id":id,"key":entry.default}),
                    self,
                    cx,
                )
                .aria_label(format!("Reset {}", entry.label)),
            )
            .child(
                command(
                    format!("clear-{id}"),
                    "×",
                    !entry.key.is_empty(),
                    json!({"cmd":"shortcut","id":id,"key":""}),
                    self,
                    cx,
                )
                .aria_label(format!("Clear {}", entry.label)),
            )
            .when(
                self.data.options.shortcuts_enabled && !entry.assigned && !entry.key.is_empty(),
                |element| element.child(secondary("Unavailable", p)),
            )
            .when(manual, |element| {
                element.child(div().w(px(210.0)).child(input(
                    format!("shortcut-text-{id}"),
                    &entry.key,
                    "Type shortcut",
                    "Ctrl+Meta+Tab",
                    false,
                    self,
                    cx,
                    move |me, value, cx| {
                        me.send(json!({"cmd":"shortcut","id":id,"key":value}));
                        me.manual_shortcut.clear();
                        cx.notify();
                    },
                )))
            })
    }

    pub fn links(&self, cx: &Context<Self>) -> AnyElement {
        let p = self.palette;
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
        let link_switch = |feature: &'static str, name: &'static str, enabled: bool| {
            toggle(
                format!("links-{feature}"),
                name,
                enabled,
                ready,
                json!({"cmd":"setup","feature":feature,"on":!enabled}),
                self,
                cx,
            )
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
            column().gap(px(5.0)).max_w(px(558.0)).children(self.data.collections.iter().map(|entry| {
                let id = entry.id.clone();
                row().items_start()
                    .child(div().w(px(171.0)).pt(px(3.0)).font_weight(BOLD).text_right().truncate().child(entry.name.clone()))
                    .child(chooser(format!("{field}-{id}"), format!("{} {}", entry.name, field),
                        if editor { &entry.editor } else { &entry.browser }, choices.clone(), true, self, cx,
                        move |me, value, _| me.send(json!({"cmd":"collection_edit","id":id,"field":field,"value":value}))))
            }))
        };
        column().gap(px(12.0))
            .when(!ready, |element| element.child(secondary("Install Desktop Collections per user to change default link handlers from this page.", p)))
            .child(section(p)
                .child(secondary("Route HTTP and HTTPS links to a browser selected for the active collection.", p))
                .child(link_switch("web", "Route Web Links by Collection", self.setup.web))
                .child(row().max_w(px(500.0)).items_start().child(div().w(px(171.0)).text_right().child("Default Browser Family"))
                    .child(chooser("browser-family", "Default Browser Family", &options.browser_family,
                        families.into_iter().map(|(id, name)| choice(id, name)).collect(), true, self, cx,
                        |me, value, _| me.send(json!({"cmd":"option","key":"browserFamily","value":value})))))
                .child(option_toggle("browserFallback", "Use Another Browser Assigned to the Collection", options.browser_fallback, self, cx))
                .child(secondary(handler_status(self.setup.web, &self.setup.browser), p))
                .child(row().child(heading("Collection Browsers")).child(command("refresh-browsers", "Refresh Browsers",
                    true, json!({"cmd":"refresh_apps"}), self, cx)))
                .child(links(false)))
            .child(section(p)
                .child(secondary("Route VS Code, VSCodium, and Cursor links to the editor selected for the active collection.", p))
                .child(link_switch("editor", "Route Editor Links by Collection", self.setup.editor))
                .child(secondary(handler_status(self.setup.editor, &self.setup.editor_handler), p))
                .child(row().child(heading("Collection Editors")).child(command("refresh-editors", "Refresh Editors",
                    true, json!({"cmd":"refresh_apps"}), self, cx)))
                .child(links(true)))
            .child(section(p)
                .child(heading("Application Links"))
                .child(link_switch("application", "Handle desktop-collections:// Links", self.setup.application))
                .child(row().w_full().max_w(px(595.0)).items_start().child(div().w(px(208.0)).child(input("link-filter",
                    &self.link_filter, "Find an application", "Find an application", true, self, cx,
                    |me, value, cx| { me.link_filter = value.to_owned(); cx.notify(); })))
                    .child(chooser("add-link", "Add application link", "", candidates, true, self, cx,
                        |me, app, _| me.send(json!({"cmd":"link_add","app":app})))))
                .children(self.data.links.iter().map(|link| {
                    let url = format!("desktop-collections://open/{}", link.id);
                    row().child(div().w(px(180.0)).truncate().child(link.name.clone()))
                        .child(button(format!("copy-link-{}", link.id), "Copy link", false, true, p, cx, move |me, _, cx| {
                            cx.write_to_clipboard(ClipboardItem::new_string(url.clone()));
                            me.set_notice("Application link copied.".into(), cx);
                        }).child("Copy Link"))
                        .child(command(format!("remove-link-{}", link.id), "Remove", true,
                            json!({"cmd":"link_remove","id":link.id}), self, cx))
                })))
            .child(section(p)
                .child(heading("Security"))
                .child(option_toggle("sanitize", "Validate Editor and Application Link Payloads", options.sanitize, self, cx))
                .child(secondary("Validates remote editor authorities and checks application link payloads against registered URL schemes.", p)))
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
                        .child(command(
                            "diagnostic-refresh",
                            "Refresh",
                            true,
                            json!({"cmd":"diagnostics"}),
                            self,
                            cx,
                        ))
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
                    .child(command(
                        "diagnostic-kcm",
                        "Open KDE Virtual Desktops",
                        true,
                        json!({"cmd":"open_kcm","panel":"kcm_kwin_virtualdesktops"}),
                        self,
                        cx,
                    ))
                    .child(command(
                        "diagnostic-local",
                        "Open Local Settings",
                        true,
                        json!({"cmd":"open_config"}),
                        self,
                        cx,
                    )),
            )
            .into_any_element()
    }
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
    if modifiers.control {
        parts.push("Ctrl");
    }
    if modifiers.alt {
        parts.push("Alt");
    }
    if modifiers.shift {
        parts.push("Shift");
    }
    if modifiers.platform {
        parts.push("Meta");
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
        "left" | "right" | "up" | "down" | "home" | "end" | "delete" => {
            let mut letters = key.key.chars();
            format!(
                "{}{}",
                letters.next()?.to_ascii_uppercase(),
                letters.as_str()
            )
        }
        code if code.len() == 1 && code.as_bytes()[0].is_ascii_alphanumeric() => {
            code.to_ascii_uppercase()
        }
        code if code
            .strip_prefix('f')
            .and_then(|code| code.parse::<u8>().ok())
            .is_some_and(|number| (1..=24).contains(&number)) =>
        {
            code.to_ascii_uppercase()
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
        let key = Keystroke::parse("ctrl-super-tab").expect("GPUI key");
        assert_eq!(portable_key(&key).as_deref(), Some("Ctrl+Meta+Tab"));
        assert_eq!(
            portable_key(&Keystroke::parse("ctrl-pageup").unwrap()).as_deref(),
            Some("Ctrl+PgUp")
        );
        assert_eq!(portable_key(&Keystroke::parse("tab").unwrap()), None);
    }
}
