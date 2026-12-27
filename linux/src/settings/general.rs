//! The page General: start, desktops, look, updates and reset.
use super::Settings;
use super::dialog::Answer;
use super::switcher::{PictureChoice, picture_choice};
use super::widgets::{
    Help, Kind, button, column, command, group, note, option, section, setting, switch,
};
use crate::platform::{Appearance, OptionValue, UiCommand};
use crate::style::Palette;
use gpui::{AnyElement, Context, Div, Rgba, SharedString, div, prelude::*, px};

/// Size of the pictures of a window.
const PICTURE: (f32, f32) = (96.0, 56.0);
const CORNER: f32 = 5.0;

/// A window with a side bar, drawn small.
fn window(palette: Palette) -> Div {
    let line = |width: f32, color: Rgba| div().w(px(width)).h(px(5.0)).rounded(px(2.5)).bg(color);
    let strong = palette.ink(0.5);
    let weak = palette.ink(0.18);
    div()
        .size_full()
        .flex()
        .rounded(px(CORNER))
        .bg(palette.window)
        .child(
            column()
                .w(px(26.0))
                .h_full()
                .rounded_l(px(CORNER))
                .gap(px(4.0))
                .pt(px(12.0))
                .pl(px(6.0))
                .bg(palette.side)
                .child(line(14.0, palette.accent))
                .child(line(14.0, weak))
                .child(line(14.0, weak)),
        )
        .child(
            column()
                .flex_1()
                .gap(px(5.0))
                .pt(px(12.0))
                .pl(px(7.0))
                .child(line(36.0, strong))
                .child(line(50.0, weak))
                .child(line(44.0, weak)),
        )
}

fn appearance_picture(choice: Appearance, p: Palette) -> AnyElement {
    let (width, height) = PICTURE;
    let frame = div()
        .relative()
        .w(px(width))
        .h(px(height))
        .rounded(px(CORNER + 1.0))
        .border_1()
        .border_color(p.ink(0.2));
    match choice {
        Appearance::Light => frame.child(window(Palette::new(false))),
        Appearance::Dark => frame.child(window(Palette::new(true))),
        // Half light, half dark.
        Appearance::System => {
            let half = |inside: Div| {
                div()
                    .absolute()
                    .top_0()
                    .bottom_0()
                    .right_0()
                    .w(px(width / 2.0 - 1.0))
                    .overflow_hidden()
                    .child(inside)
            };
            let dark = div()
                .absolute()
                .top_0()
                .bottom_0()
                .right_0()
                .w(px(width - 2.0))
                .child(window(Palette::new(true)));
            frame.child(window(Palette::new(false))).child(half(dark))
        }
    }
    .into_any_element()
}

impl Settings {
    pub fn general_page(&self, cx: &Context<Self>) -> Div {
        let p = self.palette;
        let installed = self.setup_available && self.setup.installed;
        let missing = (!installed).then(|| {
            let text = "This copy is not installed, so it cannot start at login or open links.";
            note(text, p)
        });
        let looks =
            "The switcher and this window can look different from the rest of your desktop.";
        column()
            .child(
                section(
                    "Start",
                    "The app has to run for its shortcuts and links to work.",
                    p,
                )
                .child(self.start_options(installed, cx))
                .children(missing),
            )
            .child(
                section("Desktops", "Each collection has a desktop of its own.", p)
                    .child(self.desktop_options(cx)),
            )
            .child(section("Appearance", looks, p).child(self.appearances(cx)))
            .child(
                section(
                    "Updates",
                    "The app contacts GitHub only if this is on or if you choose Check Now.",
                    p,
                )
                .child(self.updates(installed, cx)),
            )
            .child(section("Restart and reset", "", p).child(self.resets(cx)))
    }

    fn start_options(&self, installed: bool, cx: &Context<Self>) -> Div {
        let on = self.setup.autostart;
        let autostart = switch(
            "start-at-login",
            "Start at login",
            on,
            installed,
            Help::None,
            self,
            cx,
            move |me, _, _| {
                me.send(UiCommand::Setup {
                    feature: "autostart".to_owned(),
                    on: !on,
                });
            },
        );
        let background = option(
            "keepRunningInBackground",
            "Keep running when this window closes",
            self.data.options.keep_running_in_background,
            "Otherwise closing this window quits the app.",
            self,
            cx,
        );
        let rows = [autostart, background].map(IntoElement::into_any_element);
        group(rows, self.palette)
    }

    fn desktop_options(&self, cx: &Context<Self>) -> Div {
        // Nobody has decided anything as long as the app has not asked.
        let on = self.data.options.auto_manage_desktops == Some(true);
        let automatic = option(
            "autoManageDesktops",
            "Add and remove desktops automatically",
            on,
            "A new collection gets a desktop of its own, and a removed one takes it along. Other \
             desktops stay as they are.",
            self,
            cx,
        );
        let kde = command(
            "general-desktops",
            "Open KDE Virtual Desktops",
            true,
            Help::None,
            UiCommand::OpenKcm {
                panel: "kcm_kwin_virtualdesktops".to_owned(),
            },
            self,
            cx,
        );
        let rows = [
            automatic.into_any_element(),
            setting("Number and names of all desktops", kde).into_any_element(),
        ];
        group(rows, self.palette)
    }

    fn appearances(&self, cx: &Context<Self>) -> impl IntoElement {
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
            id: SharedString::from(format!("appearance-{value}")),
            name,
            selected: self.data.options.appearance == look,
            help: help.into(),
            drawing: appearance_picture(look, self.palette),
            action: UiCommand::SetOption {
                key: "appearance".to_owned(),
                value: OptionValue::Text(value.to_owned()),
            },
        });
        picture_choice("Appearance", looks, self, cx)
    }

    fn updates(&self, installed: bool, cx: &Context<Self>) -> Div {
        let on = self.setup.updates;
        let new = &self.setup.available;
        let automatic = switch(
            "updates",
            "Install updates automatically",
            on,
            installed,
            "Looks for a new version once a day, checks the download, and restarts the app with it.",
            self,
            cx,
            move |me, _, _| {
                me.send(UiCommand::Setup {
                    feature: "updates".to_owned(),
                    on: !on,
                });
            },
        );
        let (id, name, line, kind) = if new.is_empty() {
            let line = concat!("Version ", env!("CARGO_PKG_VERSION"));
            ("check-update", "Check Now", line.to_owned(), Kind::Usual)
        } else {
            let line = format!("Version {new} is available.");
            ("install-update", "Install Now", line, Kind::Main)
        };
        let install = !new.is_empty();
        let look = button(
            id,
            name,
            kind,
            installed,
            Help::None,
            self,
            cx,
            move |me, _, _| me.send(UiCommand::Update { install }),
        );
        let rows = [
            automatic.into_any_element(),
            setting(line, look).into_any_element(),
        ];
        group(rows, self.palette)
    }

    fn resets(&self, cx: &Context<Self>) -> Div {
        let restart = button(
            "restart",
            "Restart App",
            Kind::Usual,
            true,
            Help::None,
            self,
            cx,
            |_, _, cx| crate::Restart::request(cx),
        );
        let quit = button(
            "quit",
            "Quit",
            Kind::Usual,
            true,
            Help::None,
            self,
            cx,
            |me, _, cx| crate::quit_app(&me.bridge, cx),
        );
        let reset = button(
            "reset-options",
            "Reset Settings...",
            Kind::Usual,
            true,
            Help::None,
            self,
            cx,
            |me, window, cx| {
                let answers = vec![
                    Answer::new("Reset Settings", |me, _, _| {
                        me.send(UiCommand::ResetOptions)
                    }),
                    Answer::cancel(),
                ];
                me.ask(
                    "Reset Settings?",
                    "Sets shortcuts and options back. Your collections, apps, names and browsers \
                     stay.",
                    answers,
                    window,
                    cx,
                );
            },
        );
        let factory = button(
            "factory-reset",
            "Factory Reset...",
            Kind::Usual,
            true,
            Help::None,
            self,
            cx,
            |me, window, cx| {
                let answers = vec![
                    Answer::new("Factory Reset", |me, _, _| me.send(UiCommand::FactoryReset)),
                    Answer::cancel(),
                ];
                me.ask(
                    "Factory Reset Desktop Collections?",
                    "Deletes all collections, settings and statistics, then shows the welcome \
                     window again. Start at login and the default browser stay as they are.",
                    answers,
                    window,
                    cx,
                );
            },
        );
        let rows = [
            ("Quits the app and opens it again", restart),
            ("Quits the app until you open it again", quit),
            (
                "Sets shortcuts and options back, keeps your collections and apps",
                reset,
            ),
            ("Deletes collections, settings and statistics", factory),
        ];
        let rows = rows.map(|(name, button)| setting(name, button).into_any_element());
        group(rows, self.palette)
    }
}
