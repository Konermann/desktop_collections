//! The page Links: which kinds of links come to this app, and where they go.
use super::apps::Place;
use super::dialog::Answer;
use super::icons::Symbol;
use super::widgets::{
    Help, INSET, Kind, app_icon, button, choice, chooser, column, group, note, option,
    placed_button, row, section, section_with, setting, switch, symbol_button,
};
use super::{Page, Settings};
use crate::platform::{Application, Link, OptionValue, UiCommand};
use gpui::{AnyElement, ClipboardItem, Context, Div, SharedString, Window, div, prelude::*, px};

/// All kinds of browsers that the settings file knows.
const FAMILIES: [(&str, &str); 8] = [
    ("brave", "Brave"),
    ("chrome", "Chrome"),
    ("chromium", "Chromium"),
    ("edge", "Edge"),
    ("firefox", "Firefox"),
    ("opera", "Opera"),
    ("vivaldi", "Vivaldi"),
    ("other", "Another One"),
];

impl Settings {
    pub fn links_page(&self, cx: &Context<Self>) -> Div {
        let p = self.palette;
        let ready = self.setup_available && self.setup.installed;
        let missing =
            (!ready).then(|| note("This copy is not installed, so it cannot open links.", p));
        let web = "Links open in the browser of the collection that you are in.";
        let editor = "Links to files and folders open in VS Code, VSCodium or Cursor, depending on \
                      the collection that you are in.";
        let choose = row()
            .gap(px(12.0))
            .child(
                div()
                    .text_color(p.secondary)
                    .child("Each collection can have its own browser and editor."),
            )
            .child(button(
                "links-to-collections",
                "Choose Them in Collections",
                Kind::Usual,
                true,
                Help::None,
                self,
                cx,
                |me, window, cx| me.show_page(Page::Collections, window, cx),
            ));
        column()
            .children(missing)
            .child(section("Web links", web, p).child(self.web_links(ready, cx)))
            .child(section("Editor links", editor, p).child(group(
                [self.kind_of_links(
                    "editor",
                    "Open editor links in the editor of the collection",
                    "Makes Desktop Collections the app for these links. It passes each link on \
                         to an editor of your collection.",
                    self.setup.editor,
                    ready,
                    cx,
                )],
                p,
            )))
            .child(choose)
            .child(self.links_to_apps(cx))
            .child(
                section("Safety", "Links can never run commands.", p)
                    .child(group([self.link_checks(cx)], p)),
            )
    }

    /// A switch for one kind of links. Below it stands who gets them while it is off.
    fn kind_of_links(
        &self,
        feature: &'static str,
        name: &'static str,
        help: &'static str,
        on: bool,
        ready: bool,
        cx: &Context<Self>,
    ) -> AnyElement {
        let line = switch(
            SharedString::from(format!("links-{feature}")),
            name,
            on,
            ready,
            help,
            self,
            cx,
            move |me, _, _| {
                me.send(UiCommand::Setup {
                    feature: feature.to_owned(),
                    on: !on,
                });
            },
        );
        let others = "They open in the app that you chose in KDE at the moment.";
        column()
            .child(line)
            .when(!on && ready, |line| {
                line.child(note(others, self.palette).px(px(INSET)).pb(px(10.0)))
            })
            .into_any_element()
    }

    fn web_links(&self, ready: bool, cx: &Context<Self>) -> Div {
        let options = &self.data.options;
        let installed = |family: &str| {
            let mut browsers = self.data.apps.iter().filter(|app| app.browser);
            browsers.any(|app| app.family == family)
        };
        let families = FAMILIES
            .into_iter()
            .filter(|(id, _)| installed(id) || *id == options.browser_family)
            .map(|(id, name)| choice(id, name));
        let any = choice("any", "Any Browser of the Collection");
        let families = std::iter::once(any).chain(families).collect();
        let preferred = chooser(
            "browser-family",
            "Preferred browser",
            &options.browser_family,
            families,
            true,
            "The browser to look for first in every collection.",
            self,
            cx,
            |me, value| me.set_option("browserFamily", OptionValue::Text(value.to_owned())),
        );
        let rows = [
            self.kind_of_links(
                "web",
                "Open web links in the browser of the collection",
                "Makes Desktop Collections the default browser. It passes each link on to a browser \
                 of your collection.",
                self.setup.web,
                ready,
                cx,
            ),
            setting("Preferred browser", preferred).into_any_element(),
            option(
                "browserFallback",
                "If it is missing, use another browser of the collection",
                options.browser_fallback,
                "Otherwise the preferred browser opens the link, even if it belongs to another \
                 collection.",
                self,
                cx,
            )
            .into_any_element(),
        ];
        group(rows, self.palette)
    }

    /// The apps that links may open.
    fn links_to_apps(&self, cx: &Context<Self>) -> Div {
        let p = self.palette;
        let add = placed_button(
            "add-link",
            "Add App...",
            Kind::Usual,
            true,
            Help::None,
            self,
            cx,
            |me, place, window: &mut Window, cx| {
                me.open_add_list(Place::Links, place, window, cx);
            },
        )
        .children(self.list_target(&Place::Links, cx));
        let mut rows: Vec<_> = self
            .data
            .links
            .iter()
            .map(|link| self.link_to_app(link, cx))
            .collect();
        if rows.is_empty() {
            let empty = setting("No apps yet", div()).text_color(p.secondary);
            rows.push(empty.into_any_element());
        }
        let about = "Copy a link to an app into your notes or scripts. It opens the app in the \
                     collection that you are in. Only apps in this list can be opened.";
        section_with("Links to apps", about, add, p).child(group(rows, p))
    }

    fn link_to_app(&self, link: &Link, cx: &Context<Self>) -> AnyElement {
        let p = self.palette;
        let url = format!("desktop-collections://open/{}", link.id);
        let app = self.data.apps.iter().find(|app| app.id == link.app);
        // It may not be installed anymore.
        let app = app.cloned().unwrap_or_else(|| Application {
            name: link.name.clone(),
            icon: "application-x-executable".to_owned(),
            ..Application::default()
        });
        let name = link.name.clone();
        let copy = button(
            SharedString::from(format!("copy-link-{}", link.id)),
            "Copy Link",
            Kind::Usual,
            true,
            Help::None,
            self,
            cx,
            move |me, _, cx| {
                cx.write_to_clipboard(ClipboardItem::new_string(url.clone()));
                me.say(format!("Copied the link to {name}."), cx);
            },
        );
        let id = link.id.clone();
        let remove = symbol_button(
            SharedString::from(format!("remove-link-{}", link.id)),
            format!("Remove {}", link.name),
            Symbol::Remove,
            p,
            cx,
            move |me, _, _, _| me.send(UiCommand::RemoveLink { id: id.clone() }),
        );
        row()
            .gap(px(10.0))
            .min_h(px(44.0))
            .px(px(INSET))
            .child(app_icon(self, &app, 24.0))
            .child(div().flex_1().min_w_0().truncate().child(link.name.clone()))
            .child(copy)
            .child(remove)
            .into_any_element()
    }

    /// Asks before it turns the check off.
    fn link_checks(&self, cx: &Context<Self>) -> AnyElement {
        let on = self.data.options.sanitize;
        let check = |me: &mut Self, on: bool| me.set_option("sanitize", OptionValue::Bool(on));
        switch(
            "sanitize",
            "Check links to editors and apps",
            on,
            true,
            "Asks before a link reaches an extension of your editor, and refuses addresses that an \
             app does not know.",
            self,
            cx,
            move |me, window, cx| {
                if !on {
                    return check(me, true);
                }
                let answers = vec![
                    Answer::new("Stop Checking", move |me, _, _| check(me, false)),
                    Answer::cancel(),
                ];
                me.ask(
                    "Stop checking links?",
                    "Links from websites and messages could then start actions in your editor and \
                     in the apps of this list, without asking you. Commands and other apps stay \
                     blocked.",
                    answers,
                    window,
                    cx,
                );
            },
        )
        .into_any_element()
    }
}
