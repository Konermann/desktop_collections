//! The page General: start, look, desktops, updates and reset.
use super::Settings;
use super::switcher::{PictureChoice, picture_choice};
use super::widgets::{
    Help, button, careful_button, column, command, group, label, option, row, secondary, setting,
    switch,
};
use crate::platform::{Appearance, OptionValue, UiCommand};
use crate::style::Palette;
use gpui::{AnyElement, Context, Div, Rgba, div, prelude::*, px, rgb};

/// A window with a sidebar, drawn small.
fn window(palette: Palette) -> Div {
    let line = |width: f32, color: Rgba| div().w(px(width)).h(px(5.0)).rounded(px(2.5)).bg(color);
    div()
        .size_full()
        .flex()
        .rounded(px(5.0))
        .bg(palette.surface)
        .child(
            column()
                .w(px(24.0))
                .h_full()
                .rounded_l(px(5.0))
                .gap(px(4.0))
                .pt(px(12.0))
                .pl(px(5.0))
                .bg(palette.side)
                .child(line(13.0, palette.accent))
                .child(line(13.0, palette.track))
                .child(line(13.0, palette.track)),
        )
        .child(
            column()
                .flex_1()
                .gap(px(5.0))
                .pt(px(12.0))
                .pl(px(7.0))
                .child(line(38.0, palette.dim))
                .child(line(50.0, palette.track))
                .child(line(44.0, palette.track)),
        )
}

fn appearance_picture(choice: Appearance, p: Palette) -> AnyElement {
    let frame = div()
        .relative()
        .w(px(94.0))
        .h(px(56.0))
        .overflow_hidden()
        .rounded(px(6.0))
        .border_1()
        .border_color(p.track);
    match choice {
        Appearance::Light => frame.child(window(Palette::new(false))),
        Appearance::Dark => frame.child(window(Palette::new(true))),
        // Half light, half dark.
        Appearance::System => frame.child(window(Palette::new(false))).child(
            div()
                .absolute()
                .top_0()
                .bottom_0()
                .right_0()
                .w(px(46.0))
                .overflow_hidden()
                .child(
                    div()
                        .absolute()
                        .top_0()
                        .bottom_0()
                        .right_0()
                        .w(px(92.0))
                        .child(window(Palette::new(true))),
                ),
        ),
    }
    .into_any_element()
}

impl Settings {
    pub fn general_page(&self, cx: &Context<Self>) -> AnyElement {
        let p = self.palette;
        let options = &self.data.options;
        let installed = self.setup_available && self.setup.installed;
        let part = |name: &'static str| column().gap(px(8.0)).child(label(name, p));
        let autostart = self.setup.autostart;
        let start = vec![
            switch(
                "start-at-login",
                "Start at login",
                autostart,
                installed,
                "Shortcuts and links only work while the app runs.",
                self,
                cx,
                move |me| {
                    me.send(UiCommand::Setup {
                        feature: "autostart".to_string(),
                        on: !autostart,
                    });
                },
            ),
            option(
                "keepRunningInBackground",
                "Keep running when this window closes",
                options.keep_running_in_background,
                "Otherwise closing this window quits the app.",
                self,
                cx,
            ),
        ];
        let looks = [
            (
                Appearance::System,
                "system",
                "System",
                "Like the rest of your desktop.",
            ),
            (Appearance::Light, "light", "Light", "Always light."),
            (Appearance::Dark, "dark", "Dark", "Always dark."),
        ];
        let looks = looks.map(|(look, value, name, help)| PictureChoice {
            id: format!("appearance-{value}").into(),
            name,
            selected: options.appearance == look,
            help: help.into(),
            drawing: appearance_picture(look, p),
            action: UiCommand::SetOption {
                key: "appearance".to_string(),
                value: OptionValue::Text(value.to_string()),
            },
        });
        let desktops = vec![
            option(
                "autoManageDesktops",
                "Add and remove desktops automatically",
                options.auto_manage_desktops,
                "A new collection gets a new desktop, which goes away together with the collection.",
                self,
                cx,
            ),
            setting(
                "Number and names of the desktops",
                command(
                    "general-desktops",
                    "Open KDE Virtual Desktops",
                    true,
                    Help::None,
                    UiCommand::OpenKcm {
                        panel: "kcm_kwin_virtualdesktops".to_string(),
                    },
                    self,
                    cx,
                ),
            )
            .into_any_element(),
        ];
        column()
            .gap(px(24.0))
            .child(
                part("Start")
                    .child(group(start, p))
                    .when(!self.setup.installed, |part| {
                        part.child(secondary(
                            "This copy is not installed, so it cannot start at login or open links.",
                            p,
                        ))
                    }),
            )
            .child(part("Appearance").child(picture_choice("Appearance", looks, self, cx)))
            .child(part("Desktops").child(group(desktops, p)))
            .child(self.updates(installed, cx))
            .child(
                part("Reset")
                    .child(
                        row()
                            .flex_wrap()
                            .child(button(
                                "restart",
                                "Restart App",
                                false,
                                true,
                                "Quits Desktop Collections and opens it again.",
                                self,
                                cx,
                                |_, _, cx| crate::Restart::request(cx),
                            ))
                            .child(command(
                                "open-local-settings",
                                "Open Settings Folder",
                                true,
                                "Opens the folder with your settings file.",
                                UiCommand::OpenConfig,
                                self,
                                cx,
                            ))
                            .child(careful_button(
                                "reset-options",
                                "Reset Settings",
                                "Confirm Reset",
                                true,
                                Help::None,
                                self,
                                cx,
                                |me| me.send(UiCommand::ResetOptions),
                            )),
                    )
                    .child(secondary(
                        "Reset Settings keeps your collections, apps and shortcuts.",
                        p,
                    )),
            )
            .into_any_element()
    }

    fn updates(&self, installed: bool, cx: &Context<Self>) -> Div {
        let p = self.palette;
        let on = self.setup.updates;
        let new = &self.setup.available;
        let (id, name, line) = if new.is_empty() {
            (
                "check-update",
                "Check Now".to_owned(),
                "Look for a new version".to_owned(),
            )
        } else {
            (
                "install-update",
                format!("Install {new}"),
                "A new version is available".to_owned(),
            )
        };
        let rows = vec![
            switch(
                "updates",
                "Install updates automatically",
                on,
                installed,
                "The app contacts GitHub only if this is on or if you choose Check Now.",
                self,
                cx,
                move |me| {
                    me.send(UiCommand::Setup {
                        feature: "updates".to_string(),
                        on: !on,
                    });
                },
            ),
            setting(
                line,
                command(
                    id,
                    name,
                    installed,
                    Help::None,
                    UiCommand::Update {
                        install: !new.is_empty(),
                    },
                    self,
                    cx,
                )
                .when(!new.is_empty(), |button| {
                    button.bg(p.accent).text_color(rgb(0xffffff))
                }),
            )
            .into_any_element(),
        ];
        column()
            .gap(px(8.0))
            .child(label("Updates", p))
            .child(group(rows, p))
    }
}
