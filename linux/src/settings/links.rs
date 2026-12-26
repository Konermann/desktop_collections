//! The page Links: which kinds of links come to this app.
use super::apps::Place;
use super::icons::{Symbol, symbol};
use super::widgets::{
    Help, button, choice, chooser, column, control, group, icon_button, label, option, row,
    secondary, setting, switch,
};
use super::{Open, Settings};
use crate::platform::{OptionValue, UiCommand};
use crate::style::icon;
use gpui::{AnyElement, ClipboardItem, Context, Div, SharedString, Window, div, prelude::*, px};

const BROWSERS: [(&str, &str); 9] = [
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

impl Settings {
    pub fn links_page(&mut self, window: &mut Window, cx: &mut Context<Self>) -> AnyElement {
        let p = self.palette;
        let apps = self.linked_apps(window, cx);
        let options = &self.data.options;
        let ready = self.setup_available && self.setup.installed;
        let part = |name: &'static str| column().gap(px(8.0)).child(label(name, p));
        let kind = |feature: &'static str, name: &'static str, on: bool, help: &'static str| {
            let id = SharedString::from(format!("links-{feature}"));
            switch(id, name, on, ready, help, self, cx, move |me| {
                me.send(UiCommand::Setup {
                    feature: feature.to_string(),
                    on: !on,
                });
            })
        };
        let status = |switch: AnyElement, on: bool, previous: &str| {
            let line = self.link_status(on, previous);
            column()
                .child(switch)
                .children(line.map(|line| secondary(line, p).px(px(10.0)).pb(px(10.0))))
                .into_any_element()
        };
        let families = BROWSERS
            .into_iter()
            .map(|(id, name)| choice(id, name))
            .collect();
        let web = kind(
            "web",
            "Open web links in the browser of the collection",
            self.setup.web,
            "Makes Desktop Collections the default browser. It hands each link on to a browser.",
        );
        let web = vec![
            status(web, self.setup.web, &self.setup.browser),
            setting(
                "Preferred browser",
                chooser(
                    "browser-family",
                    "Preferred browser",
                    &options.browser_family,
                    families,
                    "The browser to look for first in every collection.",
                    self,
                    cx,
                    |me, value| {
                        me.send(UiCommand::SetOption {
                            key: "browserFamily".to_string(),
                            value: OptionValue::Text(value.to_string()),
                        });
                    },
                ),
            )
            .into_any_element(),
            option(
                "browserFallback",
                "If it is missing, use another browser of the collection",
                options.browser_fallback,
                "Otherwise the preferred browser opens the link, even if it belongs to another collection.",
                self,
                cx,
            ),
        ];
        let editor = kind(
            "editor",
            "Open editor links in the editor of the collection",
            self.setup.editor,
            "For links to files and folders in VS Code, VSCodium and Cursor.",
        );
        let editor = status(editor, self.setup.editor, &self.setup.editor_handler);
        let application = kind(
            "application",
            "Open links to apps",
            self.setup.application,
            "For notes and scripts. Only the apps below can be opened.",
        );
        let safety = option(
            "sanitize",
            "Check links to editors and apps",
            options.sanitize,
            "Asks before a link reaches an extension of your editor, and refuses addresses that an app does not know.",
            self,
            cx,
        );
        column()
            .gap(px(24.0))
            .child(secondary(
                if ready {
                    "Each collection can have its own browser and editor. Choose them on the page Collections."
                } else {
                    "This copy is not installed, so it cannot open links."
                },
                p,
            ))
            .child(part("Web links").child(group(web, p)))
            .child(part("Editor links").child(group([editor], p)))
            .child(
                part("Links to apps")
                    .child(group(std::iter::once(application).chain(apps.0), p))
                    .children(apps.1),
            )
            .child(
                part("Safety")
                    .child(group([safety], p))
                    .child(secondary("Links can never run commands.", p)),
            )
            .into_any_element()
    }

    /// Says which app opens a kind of link if this one does not. `previous` is a desktop file.
    fn link_status(&self, enabled: bool, previous: &str) -> Option<String> {
        if !enabled {
            return Some("Off. The app that you chose in KDE opens them.".to_owned());
        }
        let app = self.data.apps.iter().find(|app| app.id == previous)?;
        Some(format!(
            "On. If you turn it off, {} opens them again.",
            app.name
        ))
    }

    /// The apps that links may open, and the list to add more if it is open.
    fn linked_apps(
        &mut self,
        window: &mut Window,
        cx: &mut Context<Self>,
    ) -> (Vec<AnyElement>, Option<AnyElement>) {
        let p = self.palette;
        let open = self.open == Open::Add(Place::Links);
        let list = open.then(|| self.app_list(&Place::Links, 26.0, window, cx));
        let mut rows: Vec<_> = self
            .data
            .links
            .iter()
            .map(|link| {
                let url = format!("desktop-collections://open/{}", link.id);
                let copied = url.clone();
                let mut apps = self.data.apps.iter();
                let picture = apps
                    .find(|app| app.id == link.app)
                    .map(|app| app.icon.as_str());
                let name: Div = row()
                    .min_w_0()
                    .gap(px(10.0))
                    .child(icon(
                        &self.theme,
                        picture.unwrap_or("application-x-executable"),
                        &link.name,
                        22.0,
                        1.0,
                        p,
                    ))
                    .child(div().flex_shrink_0().child(link.name.clone()))
                    .child(secondary(url, p).min_w_0().truncate());
                row()
                    .justify_between()
                    .min_h(px(40.0))
                    .px(px(10.0))
                    .child(name)
                    .child(
                        row()
                            .gap(px(4.0))
                            .flex_shrink_0()
                            .child(button(
                                SharedString::from(format!("copy-link-{}", link.id)),
                                "Copy Link",
                                false,
                                true,
                                Help::None,
                                self,
                                cx,
                                move |me, _, cx| {
                                    let text = ClipboardItem::new_string(copied.clone());
                                    cx.write_to_clipboard(text);
                                    me.set_notice("Link copied.".into(), cx);
                                },
                            ))
                            .child({
                                let id = link.id.clone();
                                icon_button(
                                    SharedString::from(format!("remove-link-{}", link.id)),
                                    format!("Remove {}", link.name),
                                    Symbol::Close,
                                    p,
                                    cx,
                                    move |me, _, _, _| {
                                        me.send(UiCommand::RemoveLink { id: id.clone() });
                                    },
                                )
                            }),
                    )
                    .into_any_element()
            })
            .collect();
        rows.push(
            control(
                "add-link",
                "Add App",
                true,
                Help::None,
                p,
                cx,
                |me, _, window, cx| me.toggle_open(Open::Add(Place::Links), window, cx),
            )
            .aria_expanded(open)
            .w_full()
            .h(px(40.0))
            .px(px(9.0))
            .gap(px(10.0))
            .rounded(px(7.0))
            .hover(move |style| style.bg(p.accent.alpha(0.10)))
            .child(
                row()
                    .size(px(22.0))
                    .justify_center()
                    .child(symbol(Symbol::Plus, 16.0)),
            )
            .child("Add App")
            .into_any_element(),
        );
        (rows, list)
    }
}
