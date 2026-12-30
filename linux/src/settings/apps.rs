//! The places of an app, and the options that open next to its icon.
use super::bubbles::{Color, Element, Place};
use super::dialog::Question;
use super::icons::Symbol;
use super::menu::MenuItem;
use super::pictures::{Scene, picture_choice};
use super::popup::{self, panel};
use super::text_field::{TextField, TextFieldOptions};
use super::widgets::{
    Help, app_icon, chooser, column, divider, flow, more_button, note, place_chip, row,
    symbol_button, title,
};
use super::{FieldTarget, Open, Popup, Settings};
use crate::platform::{AppFieldValue, Application, Preferences, UiCommand};
use crate::style::SEMIBOLD;
use gpui::{
    AnyElement, Context, Div, Entity, KeyDownEvent, Role, SharedString, Window, canvas, div,
    prelude::*, px,
};

const WIDTH: f32 = 332.0;
const PADDING: f32 = 16.0;

/// All places in the order of the settings, with their names.
pub fn places(data: &Preferences) -> Vec<(Place, String)> {
    let collections = data.collections.iter();
    let collections =
        collections.map(|entry| (Place::Collection(entry.id.clone()), entry.name.clone()));
    let others = [
        (Place::Quick, "Quick Access"),
        (Place::Search, "Only in search"),
        (Place::Hidden, "Hidden"),
    ];
    let others = others.map(|(place, name)| (place, name.to_owned()));
    collections.chain(others).collect()
}

/// A hidden app is in no other place, although the settings keep them for later.
pub fn is_in(app: &Application, place: &Place) -> bool {
    let rule = &app.rule;
    match place {
        Place::Hidden => rule.blocked,
        _ if rule.blocked => false,
        Place::Collection(id) => rule.collections.contains(id),
        Place::Quick => rule.quick,
        Place::Search => rule.search_only,
        // This is no place that anybody can choose.
        Place::Unsorted => false,
    }
}

/// The change that puts an app into a place or takes it out.
pub fn change_place(app: &str, place: &Place, on: bool) -> Option<UiCommand> {
    let edit = |field: &str| UiCommand::AppEdit {
        id: app.to_owned(),
        field: field.to_owned(),
        value: AppFieldValue::Bool(on),
    };
    match place {
        Place::Collection(id) => Some(UiCommand::AppAssign {
            app: app.to_owned(),
            collection: id.clone(),
            on,
        }),
        Place::Quick => Some(edit("quick")),
        Place::Search => Some(edit("searchOnly")),
        Place::Hidden => Some(edit("blocked")),
        Place::Unsorted => None,
    }
}

fn group(name: &'static str, content: impl IntoElement) -> Div {
    column().gap(px(8.0)).child(title(name)).child(content)
}

impl Settings {
    pub fn edit_app(&self, id: &str, field: &str, value: AppFieldValue) {
        self.send(UiCommand::AppEdit {
            id: id.to_owned(),
            field: field.to_owned(),
            value,
        });
    }

    /// The options of an app next to its icon, which they follow. They float above the page.
    pub fn app_options(
        &mut self,
        window: &mut Window,
        cx: &mut Context<Self>,
    ) -> Option<AnyElement> {
        let Open::App(id) = &self.open else {
            return None;
        };
        let icon = Element::App(id.clone());
        let target = self.bubbles.read(cx).place_of(&icon, window)?;
        let app = self.data.apps.iter().find(|app| app.id == *id)?.clone();
        // Its height is only known after it has been drawn once.
        let height = self.app_options_height.get();
        let place = popup::place(target, (WIDTH, height.unwrap_or(0.0)), window);
        let measured = self.app_options_height.clone();
        let me = cx.weak_entity();
        let measure = canvas(
            move |bounds, window, _| {
                let height = Some(f32::from(bounds.size.height));
                if measured.replace(height) != height {
                    window.on_next_frame(move |_, cx| {
                        let _ = me.update(cx, |_, cx| cx.notify());
                    });
                }
            },
            |_, _, _, _| {},
        );
        let content = column()
            .relative()
            .p(px(PADDING))
            .gap(px(PADDING))
            .child(self.app_title(&app, window, cx))
            .child(group("Appears in", self.app_places(&app, cx)))
            .child(self.app_windows(&app, cx))
            .children(self.more_options(&app, window, cx))
            .child(measure.absolute().inset_0());
        let box_ = panel(place, self.palette)
            .id("app-options")
            .role(Role::Dialog)
            .aria_label(app.name.clone())
            .track_focus(&self.options)
            .when(height.is_none(), |panel| panel.opacity(0.0))
            .on_key_down(cx.listener(|me, event, window, cx| me.app_options_key(event, window, cx)))
            .on_mouse_down_out(cx.listener(move |me, _, window, cx| {
                // Its own menus and questions float above everything.
                if me.menu.is_none() && me.dialog.is_none() {
                    me.closed = Some(Popup::App(app.id.clone()));
                    me.close_open(window, cx);
                }
            }))
            .child(
                div()
                    .id("app-options-content")
                    .when(height.is_some(), |content| content.max_h(px(place.height)))
                    .overflow_y_scroll()
                    .child(content),
            );
        Some(popup::float("app-options", place, box_).into_any_element())
    }

    /// The Tab key stays inside.
    fn app_options_key(
        &mut self,
        event: &KeyDownEvent,
        window: &mut Window,
        cx: &mut Context<Self>,
    ) {
        if event.keystroke.key != "tab" {
            return;
        }
        for _ in 0..500 {
            if event.keystroke.modifiers.shift {
                window.focus_prev(cx);
            } else {
                window.focus_next(cx);
            }
            if self.options.contains_focused(window, cx) {
                break;
            }
        }
        cx.stop_propagation();
    }

    fn app_places(&self, app: &Application, cx: &Context<Self>) -> Div {
        let color = |place: &Place| match place {
            Place::Collection(id) => {
                let mut collections = self.data.collections.iter();
                let entry = collections.find(|entry| entry.id == *id);
                Color::of_collection(entry.map_or(0, |entry| entry.color))
            }
            Place::Quick => Color::QUICK,
            Place::Search => Color::SEARCH,
            Place::Hidden => Color::HIDDEN,
            Place::Unsorted => Color::UNSORTED,
        };
        let chips = places(&self.data).into_iter().map(|(place, name)| {
            let on = is_in(app, &place);
            let command = change_place(&app.id, &place, !on);
            place_chip(
                SharedString::from(format!("app-place-{place:?}")),
                name,
                color(&place),
                on,
                self,
                cx,
                move |me, _, _| {
                    if let Some(command) = command.clone() {
                        me.send(command);
                    }
                },
            )
        });
        flow(7.0).children(chips)
    }

    fn app_windows(&mut self, app: &Application, cx: &mut Context<Self>) -> Div {
        let own = app.rule.per_collection;
        let answers = [
            (true, "One in each collection"),
            (false, "The same everywhere"),
        ];
        let cards = answers.map(|(per_collection, name)| {
            let change = UiCommand::AppEdit {
                id: app.id.clone(),
                field: "perCollection".to_owned(),
                value: AppFieldValue::Bool(per_collection),
            };
            self.scene_card(
                format!("app-windows-{per_collection}"),
                name,
                Scene::Windows { per_collection },
                own == per_collection,
                Help::None,
                change,
                cx,
            )
        });
        let name = &app.name;
        let about = if own {
            format!("If a collection has no window of {name} yet, the app opens one.")
        } else if is_in(app, &Place::Quick) {
            "To see this window on every desktop, click its title bar with the right button, then \
             choose Desktops > All Desktops."
                .to_owned()
        } else {
            format!("Choosing {name} always leads to the same window.")
        };
        let cards = picture_choice("Windows", cards, 10.0, self, cx);
        group("Windows", cards).child(note(about, self.palette))
    }

    fn app_title(&mut self, app: &Application, window: &mut Window, cx: &mut Context<Self>) -> Div {
        let p = self.palette;
        let line = row()
            .h(px(36.0))
            .gap(px(10.0))
            .child(app_icon(self, app, 36.0));
        let line = if self.renaming_app.as_ref() == Some(&app.id) {
            let field = self.app_name_field(app, window, cx);
            line.child(div().flex_1().min_w_0().child(field))
        } else {
            let renamed = app.clone();
            let rename = symbol_button(
                "app-rename",
                "Rename",
                Symbol::Pencil,
                p,
                cx,
                move |me, _, window, cx| {
                    me.renaming_app = Some(renamed.id.clone());
                    let field = me.app_name_field(&renamed, window, cx);
                    field.update(cx, |field, cx| {
                        field.focus_and_select_all(&renamed.name, window, cx);
                    });
                },
            );
            let name = div()
                .min_w_0()
                .truncate()
                .text_size(px(15.0))
                .line_height(px(19.0))
                .font_weight(SEMIBOLD)
                .child(app.name.clone());
            line.child(
                row()
                    .flex_1()
                    .min_w_0()
                    .gap(px(4.0))
                    .child(name)
                    .child(rename),
            )
        };
        let (id, name) = (app.id.clone(), app.name.clone());
        let title = format!("More for {name}");
        let menu_title = title.clone();
        let more = more_button("app-menu", title, p, cx, move |me, place, window, cx| {
            let (id, name) = (id.clone(), name.clone());
            let more = if me.more_app_options {
                "Fewer Options"
            } else {
                "More Options"
            };
            let items = vec![
                MenuItem::new(more, |me, _, _| me.more_app_options = !me.more_app_options),
                MenuItem::new("Forget...", move |me, window, cx| {
                    me.ask_to_forget(&id, &name, window, cx);
                })
                .separated()
                .warning(),
            ];
            me.open_menu("app-menu", menu_title.clone(), place, items, window, cx);
        });
        line.child(more)
    }

    fn ask_to_forget(&mut self, id: &str, name: &str, window: &mut Window, cx: &mut Context<Self>) {
        let app = id.to_owned();
        let forget = move |me: &mut Self, _: &mut Window, _: &mut Context<Self>| {
            me.open = Open::Nothing;
            me.send(UiCommand::ForgetApp { app: app.clone() });
        };
        let question = Question::new(format!("Forget {name}?"))
            .loses([
                "Its places in your collections",
                "Its name here, its links and its statistics",
            ])
            .keeps(["The app itself, with everything in it"])
            .answer("Forget App", forget)
            .or_cancel();
        self.ask(question, window, cx);
    }

    fn app_name_field(
        &mut self,
        app: &Application,
        window: &mut Window,
        cx: &mut Context<Self>,
    ) -> Entity<TextField> {
        self.field(
            format!("app-name-{}", app.id),
            FieldTarget::AppName(app.id.clone()),
            &app.name,
            "Name of the app",
            "The usual name",
            TextFieldOptions {
                compact: true,
                ..TextFieldOptions::default()
            },
            window,
            cx,
        )
    }

    /// Needed only if the app does something unusual.
    fn more_options(
        &mut self,
        app: &Application,
        window: &mut Window,
        cx: &mut Context<Self>,
    ) -> Option<Div> {
        if !self.more_app_options {
            return None;
        }
        let p = self.palette;
        let options = column().gap(px(12.0)).child(divider(p).mx_0());
        if !app.launchable {
            let about = "This app is not in the application menu, so there is nothing else to set.";
            return Some(options.child(note(about, p)));
        }
        let identity = self.field(
            format!("app-match-{}", app.id),
            FieldTarget::AppMatch(app.id.clone()),
            &app.rule.identity_match,
            "Identifier of its windows",
            "Automatic",
            TextFieldOptions::default(),
            window,
            cx,
        );
        let id = app.id.clone();
        let action = chooser(
            "app-action",
            "New window",
            &app.rule.new_window_action,
            app.rule.actions.clone(),
            false,
            Help::None,
            self,
            cx,
            move |me, value| {
                let value = AppFieldValue::Text(value.to_owned());
                me.edit_app(&id, "newWindowAction", value);
            },
        );
        let line = row()
            .justify_between()
            .gap(px(12.0))
            .child(div().flex_shrink_0().child("New window"))
            .child(action);
        let part = |control: Div, about: &'static str| {
            let about = note(about, p);
            column().gap(px(6.0)).child(control).child(about)
        };
        let field = column()
            .gap(px(6.0))
            .child("Identifier of its windows")
            .child(identity);
        Some(
            options
                .child(part(
                    line,
                    "How the app opens another window, for example in a collection that has none.",
                ))
                .child(part(
                    field,
                    "Only if they count as another app. The page Diagnostics shows it for each \
                     window.",
                )),
        )
    }
}

#[cfg(test)]
pub mod tests {
    use super::*;
    use crate::platform::{Collection, Rule};

    /// A browser at work, a chat without a place and a hidden mail app, both running.
    pub fn data() -> Preferences {
        let app = |id: &str, running: bool, rule: Rule| Application {
            id: id.to_owned(),
            name: id.to_uppercase(),
            running,
            launchable: true,
            rule: Rule {
                editable: true,
                ..rule
            },
            ..Application::default()
        };
        let work = Rule {
            collections: vec!["work".to_owned()],
            quick: true,
            ..Rule::default()
        };
        let removed = Rule {
            collections: vec!["removed".to_owned()],
            ..Rule::default()
        };
        let blocked = Rule {
            blocked: true,
            ..work.clone()
        };
        Preferences {
            collections: vec![Collection {
                id: "work".to_owned(),
                name: "Work".to_owned(),
                ..Collection::default()
            }],
            apps: vec![
                app("browser", false, work),
                app("chat", true, removed),
                app("mail", true, blocked),
            ],
            ..Preferences::default()
        }
    }

    #[test]
    fn a_hidden_app_is_nowhere_else() {
        let data = data();
        let found = |index: usize| -> Vec<String> {
            let all = places(&data).into_iter();
            let own = all.filter(|(place, _)| is_in(&data.apps[index], place));
            own.map(|(_, name)| name).collect()
        };
        assert_eq!(found(0), ["Work", "Quick Access"]);
        assert!(found(1).is_empty());
        assert_eq!(found(2), ["Hidden"]);
    }
}
