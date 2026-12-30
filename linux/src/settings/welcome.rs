//! The first thing that people see. Until they choose Continue, the app changes nothing.
use super::widgets::{Help, Kind, button, column, control, group, note, row, section, switch_row};
use super::{INSET, Settings};
use crate::icons::own_icon;
use crate::platform::{UiCommand, Welcome};
use crate::style::BOLD;
use gpui::{AnyElement, Context, Div, Window, div, prelude::*, px};

const PRIVACY: &str = concat!(env!("CARGO_PKG_REPOSITORY"), "/blob/main/PRIVACY.md");

impl Settings {
    pub fn welcome(&self, cx: &Context<Self>) -> Div {
        let p = self.palette;
        let ready = self.can_be_set_up();
        let missing = (!ready).then(|| {
            note(
                "This copy is not installed, so it cannot start at login, open links or update \
                 itself.",
                p,
            )
        });
        let choices = section(
            "What the app may do",
            "You can change all of this later in the settings.",
            p,
        )
        .child(self.welcome_choices(ready, cx))
        .children(missing);
        let good_to_know = section("Good to know", "", p).child(
            column()
                .gap(px(6.0))
                .child(note(
                    "Desktop Collections works on this computer only, without an account, analytics \
                     or ads. To do its job, it reads your displays, desktops, running apps and \
                     window titles.",
                    p,
                ))
                .child(note(
                    "Each desktop that you have now becomes a collection, and all windows stay where \
                     they are. If you uninstall the app, KDE works as before.",
                    p,
                )),
        );
        let page = div()
            .id("welcome")
            .flex_1()
            .min_h_0()
            .w_full()
            .overflow_y_scroll()
            .track_scroll(&self.scroll)
            .child(
                column()
                    .w_full()
                    .gap(px(26.0))
                    .p(px(INSET))
                    .child(self.welcome_header())
                    .child(choices)
                    .child(good_to_know),
            );
        column()
            .size_full()
            .child(page)
            .child(div().flex_shrink_0().h(px(1.0)).w_full().bg(p.line))
            .child(self.welcome_buttons(cx))
    }

    fn welcome_header(&self) -> Div {
        let names = column()
            .gap(px(6.0))
            .child(
                div()
                    .text_size(px(26.0))
                    .line_height(px(31.0))
                    .font_weight(BOLD)
                    .child("Desktop Collections"),
            )
            .child(
                div()
                    .text_size(px(15.0))
                    .line_height(px(18.0))
                    .text_color(self.palette.secondary)
                    .child("Group your desktops and switch all displays at once."),
            );
        row().gap(px(18.0)).child(own_icon(64.0)).child(names)
    }

    fn welcome_choices(&self, ready: bool, cx: &Context<Self>) -> Div {
        let choice = |id: &'static str,
                      name: &'static str,
                      about: &'static str,
                      possible: bool,
                      value: fn(&mut Welcome) -> &mut bool|
         -> AnyElement {
            let on = possible && *value(&mut self.welcome.clone());
            let text = column()
                .gap(px(2.0))
                .child(name)
                .child(note(about, self.palette));
            let act = move |me: &mut Self, _: &mut Window, _: &mut Context<Self>| {
                let value = value(&mut me.welcome);
                *value = !*value;
            };
            switch_row(id, name, text, on, possible, Help::None, self, cx, act)
                .aria_description(about)
                .py(px(9.0))
                .into_any_element()
        };
        let choices = [
            choice(
                "welcome-shortcuts",
                "Use shortcuts and the app switcher",
                "Takes over Meta+Tab and Meta+Ctrl+Up, which KDE uses itself. Alt+Tab stays as it is.",
                true,
                |welcome| &mut welcome.shortcuts,
            ),
            choice(
                "welcome-login",
                "Start at login",
                "The app has to run for its shortcuts and links to work.",
                ready,
                |welcome| &mut welcome.autostart,
            ),
            choice(
                "welcome-links",
                "Open links in the browser and editor of the collection",
                "Links then come here first, instead of to your default browser and editor, and go \
                 on to the right app.",
                ready,
                |welcome| &mut welcome.links,
            ),
            choice(
                "welcome-count",
                "Remember which apps you open",
                "Apps that you use often get larger icons, and the page Activity shows your habits. \
                 All of it stays on this computer.",
                true,
                |welcome| &mut welcome.track,
            ),
            choice(
                "welcome-updates",
                "Install updates automatically",
                "Looks for a new version on GitHub once a day. Without it, the app stays offline.",
                ready,
                |welcome| &mut welcome.updates,
            ),
        ];
        group(choices, self.palette)
    }

    fn welcome_buttons(&self, cx: &Context<Self>) -> Div {
        let p = self.palette;
        let privacy = control(
            "welcome-privacy",
            "Privacy Statement",
            true,
            Help::None,
            p,
            cx,
            |_, _, _, cx| cx.open_url(PRIVACY),
        )
        .rounded(px(4.0))
        .text_color(p.link)
        .child("Privacy Statement");
        let quit = button(
            "welcome-quit",
            "Quit",
            Kind::Usual,
            true,
            Help::None,
            self,
            cx,
            |me, _, cx| crate::quit_app(&me.bridge, cx),
        );
        let next = button(
            "welcome-continue",
            "Continue",
            Kind::Main,
            true,
            Help::None,
            self,
            cx,
            |me, _, _| me.finish_welcome(),
        );
        row()
            .flex_shrink_0()
            .gap(px(8.0))
            .px(px(INSET))
            .py(px(16.0))
            .child(privacy)
            .child(div().flex_1())
            .child(quit)
            .child(next)
    }

    pub fn finish_welcome(&mut self) {
        let mut choices = std::mem::take(&mut self.welcome);
        if !self.can_be_set_up() {
            choices.autostart = false;
            choices.links = false;
            choices.updates = false;
        }
        self.send(UiCommand::FinishWelcome(choices));
    }

    /// Whether this copy is installed, as far as the app knows by now.
    fn can_be_set_up(&self) -> bool {
        self.setup_available && (self.setup.installed || !self.setup_received)
    }
}
