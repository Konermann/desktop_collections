//! The page Diagnostics: what the app gets to know from KWin, as text to copy into a bug report.
use super::Settings;
use super::widgets::{
    Help, button, choice, chooser, column, command, group, label, row, secondary,
};
use crate::platform::{Diagnostics, UiCommand};
use gpui::{AnyElement, App, ClipboardItem, Context, div, prelude::*, px};
use std::fmt::Write as _;

/// Common fonts with letters of the same width. GPUI does not know which one the system prefers.
const FONTS: [&str; 6] = [
    "Hack",
    "Noto Sans Mono",
    "Noto Mono",
    "DejaVu Sans Mono",
    "Liberation Mono",
    "Adwaita Mono",
];

impl Settings {
    /// Asks for new data. The page also needs a font whose letters have the same width.
    pub fn start_diagnostics(&mut self, cx: &App) {
        self.send(UiCommand::RequestDiagnostics);
        if self.fixed_width_font.is_empty() {
            let installed = cx.text_system().all_font_names();
            let is_installed = |font: &&str| installed.iter().any(|name| name == font);
            let font = FONTS.into_iter().find(is_installed);
            self.fixed_width_font = font.unwrap_or("monospace").into();
        }
    }

    pub fn diagnostics_page(&self, cx: &Context<Self>) -> AnyElement {
        let p = self.palette;
        let data = &self.diagnostics;
        let all = |name: &'static str| std::iter::once(choice("", name));
        let outputs = data.outputs.iter();
        let outputs = all("All Displays")
            .chain(outputs.map(|output| choice(output.id.clone(), output.name.clone())))
            .collect();
        let desktops = all("All Desktops")
            .chain(data.desktops.iter().cloned())
            .collect();
        let windows = data.windows.iter();
        let windows = all("All Windows")
            .chain(windows.map(|window| {
                let name = format!("{} · {}", window.title, window.app);
                choice(window.id.clone(), name)
            }))
            .collect();
        let text = report(
            data,
            &self.diagnostics_output,
            &self.diagnostics_desktop,
            &self.diagnostics_window,
        );
        let copied = text.clone();
        let filters = [
            chooser(
                "diagnostics-output",
                "Display",
                &self.diagnostics_output,
                outputs,
                Help::None,
                self,
                cx,
                |me, id| id.clone_into(&mut me.diagnostics_output),
            ),
            chooser(
                "diagnostics-desktop",
                "Desktop",
                &self.diagnostics_desktop,
                desktops,
                Help::None,
                self,
                cx,
                |me, id| id.clone_into(&mut me.diagnostics_desktop),
            ),
            chooser(
                "diagnostics-window",
                "Window",
                &self.diagnostics_window,
                windows,
                Help::None,
                self,
                cx,
                |me, id| id.clone_into(&mut me.diagnostics_window),
            ),
        ];
        let state = row()
            .flex_1()
            .child(
                div()
                    .size(px(8.0))
                    .flex_shrink_0()
                    .rounded(px(4.0))
                    .bg(if data.ready { p.green } else { p.red }),
            )
            .child(if data.ready {
                "Connected to Plasma"
            } else {
                "Waiting for Plasma"
            })
            .child(secondary(
                if data.independent {
                    "Each display has its own desktops."
                } else {
                    "All displays share their desktops."
                },
                p,
            ));
        column()
            .gap(px(24.0))
            .child(group(
                [row()
                    .flex_wrap()
                    .min_h(px(40.0))
                    .px(px(10.0))
                    .py(px(5.0))
                    .child(state)
                    .child(command(
                        "diagnostics-refresh",
                        "Refresh",
                        true,
                        Help::None,
                        UiCommand::RequestDiagnostics,
                        self,
                        cx,
                    ))
                    .child(button(
                        "diagnostics-copy",
                        "Copy Output",
                        true,
                        true,
                        "Look through the text before you share it. It contains the titles of your windows.",
                        self,
                        cx,
                        move |me, _, cx| {
                            cx.write_to_clipboard(ClipboardItem::new_string(copied.clone()));
                            me.set_notice("Output copied.".into(), cx);
                        },
                    ))
                    .into_any_element()],
                p,
            ))
            .child(
                column()
                    .gap(px(8.0))
                    .child(label("Output", p))
                    .child(row().children(filters.map(|filter| filter.flex_1())))
                    .child(
                        div()
                            .id("diagnostics-output-text")
                            .w_full()
                            .h(px(380.0))
                            .overflow_y_scroll()
                            .overflow_x_hidden()
                            .rounded(px(10.0))
                            .border_1()
                            .border_color(p.line)
                            .bg(p.well)
                            .p(px(12.0))
                            .font_family(self.fixed_width_font.clone())
                            .text_size(px(11.0))
                            .line_height(px(15.0))
                            .child(text),
                    ),
            )
            .child(
                row()
                    .flex_wrap()
                    .child(command(
                        "diagnostics-desktops",
                        "Open KDE Virtual Desktops",
                        true,
                        Help::None,
                        UiCommand::OpenKcm {
                            panel: "kcm_kwin_virtualdesktops".to_string(),
                        },
                        self,
                        cx,
                    ))
                    .child(command(
                        "diagnostics-folder",
                        "Open Settings Folder",
                        true,
                        "Opens the folder with your settings file.",
                        UiCommand::OpenConfig,
                        self,
                        cx,
                    )),
            )
            .into_any_element()
    }
}

fn report(data: &Diagnostics, output: &str, desktop: &str, window: &str) -> String {
    let mut text = format!(
        "KWin windows and virtual desktops: {}\n",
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
    let outputs = data.outputs.iter();
    for display in outputs.filter(|entry| output.is_empty() || output == entry.id) {
        let scale = if display.scale > 0.0 {
            format!("{}×", display.scale)
        } else {
            "scale unavailable".to_owned()
        };
        let _ = writeln!(
            text,
            "  {:<13} {} × {} logical at {}, {} · {}{} · {}",
            display.id,
            display.width,
            display.height,
            display.x,
            display.y,
            scale,
            if display.primary { " · primary" } else { "" },
            display.desktop
        );
    }
    text.push_str("\nVirtual desktops\n");
    let desktops = data.desktops.iter();
    for entry in desktops.filter(|entry| desktop.is_empty() || desktop == entry.id) {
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
                let mut desktops = data.desktops.iter();
                desktops
                    .find(|desktop| desktop.id == *id)
                    .map_or(id.as_str(), |desktop| desktop.name.as_str())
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
                "all desktops"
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
