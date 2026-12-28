//! The page Diagnostics: what the app gets to know from KWin, as text to copy into a bug report.
use super::Settings;
use super::lively::light;
use super::widgets::{
    CORNER, Help, Kind, button, choice, chooser, column, command, group, row, section,
    section_with, setting,
};
use crate::platform::{Diagnostics, UiCommand};
use gpui::{App, ClipboardItem, Context, Div, div, prelude::*, px};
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

    pub fn diagnostics_page(&self, cx: &Context<Self>) -> Div {
        let p = self.palette;
        let folder = command(
            "diagnostics-folder",
            "Open Folder",
            true,
            Help::None,
            UiCommand::OpenConfig,
            self,
            cx,
        );
        let text = report(
            &self.diagnostics,
            &self.diagnostics_output,
            &self.diagnostics_desktop,
            &self.diagnostics_window,
        );
        let copied = text.clone();
        let copy = button(
            "diagnostics-copy",
            "Copy Output",
            Kind::Usual,
            true,
            Help::None,
            self,
            cx,
            move |me, _, cx| {
                cx.write_to_clipboard(ClipboardItem::new_string(copied.clone()));
                me.say("Copied the output.", cx);
            },
        );
        let output = div()
            .id("diagnostics-output-text")
            .w_full()
            .h(px(260.0))
            .overflow_y_scroll()
            .overflow_x_hidden()
            .px(px(14.0))
            .py(px(10.0))
            .font_family(self.fixed_width_font.clone())
            .text_size(px(11.0))
            .line_height(px(14.0))
            .child(text);
        // The light stays in place while the text scrolls.
        let output = div()
            .relative()
            .rounded(px(CORNER))
            .bg(p.card)
            .child(light(CORNER, p.accent, p))
            .child(output);
        let about = "Shows what KWin reports about windows and desktops. You need this only to track \
                     down a problem.";
        let private = "Read the text before you share it. It contains the titles of your windows.";
        column()
            .child(
                section("Files", "", p)
                    .child(group([setting("Settings", folder).into_any_element()], p)),
            )
            .child(section("KWin", about, p).child(self.diagnostics_filters(cx)))
            .child(section_with("Output", private, copy, p).child(output))
    }

    fn diagnostics_filters(&self, cx: &Context<Self>) -> Div {
        let p = self.palette;
        let data = &self.diagnostics;
        let state = row()
            .gap(px(7.0))
            .child(
                div()
                    .size(px(8.0))
                    .flex_shrink_0()
                    .rounded(px(4.0))
                    .bg(if data.ready { p.green } else { p.red }),
            )
            .child(match (data.ready, data.independent) {
                (false, _) => "Waiting for Plasma",
                (true, true) => "Connected. Each display has its own desktops.",
                (true, false) => "Connected. All displays share their desktops.",
            });
        let refresh = command(
            "diagnostics-refresh",
            "Refresh",
            true,
            Help::None,
            UiCommand::RequestDiagnostics,
            self,
            cx,
        );
        let connection = row()
            .justify_between()
            .min_h(px(40.0))
            .px(px(14.0))
            .child(state)
            .child(refresh);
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
        let display = chooser(
            "diagnostics-output",
            "Display",
            &self.diagnostics_output,
            outputs,
            true,
            Help::None,
            self,
            cx,
            |me, id| id.clone_into(&mut me.diagnostics_output),
        );
        let desktop = chooser(
            "diagnostics-desktop",
            "Desktop",
            &self.diagnostics_desktop,
            desktops,
            true,
            Help::None,
            self,
            cx,
            |me, id| id.clone_into(&mut me.diagnostics_desktop),
        );
        let window = chooser(
            "diagnostics-window",
            "Window",
            &self.diagnostics_window,
            windows,
            true,
            Help::None,
            self,
            cx,
            |me, id| id.clone_into(&mut me.diagnostics_window),
        );
        let rows = [
            connection.into_any_element(),
            setting("Display", display).into_any_element(),
            setting("Desktop", desktop).into_any_element(),
            setting("Window", window).into_any_element(),
        ];
        group(rows, p)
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
