//! The list of all apps, to add some of them to a place. It points at the control that opened it and
//! stays open, because people often add several apps.
use super::apps::{self, change_place, is_in};
use super::bubbles::{Element, Place};
use super::icons::{Symbol, done, symbol};
use super::lively::{Id, Mark, leaning, mark};
use super::popup::{self, panel};
use super::text_field::{TextField, TextFieldEvent, TextFieldOptions};
use super::widgets::{LEAN, app_icon, column, note, row};
use super::{Popup, Settings};
use crate::platform::{Application, Preferences, UiCommand};
use crate::style::SEMIBOLD;
use gpui::{
    AnyElement, App, Bounds, Context, Entity, FocusHandle, KeyDownEvent, Pixels, Render, Role,
    ScrollHandle, SharedString, WeakEntity, Window, canvas, div, point, prelude::*, px,
};

const WIDTH: f32 = 320.0;
const HEIGHT: f32 = 380.0;
/// Height of the search field with the space around it, and the line below.
const SEARCH: f32 = 47.0;
const LINE: f32 = 36.0;
const HEADING: f32 = 22.0;
/// Space around the lines.
const PADDING: f32 = 6.0;
/// The color of the current line slides from one to the next.
const LIST: &str = "add-list";

/// What gets the apps.
#[derive(Clone, PartialEq, Eq)]
pub enum Goal {
    Place(Place),
    /// Links can open them.
    Links,
}

impl Goal {
    fn has(&self, app: &Application, data: &Preferences) -> bool {
        match self {
            Self::Place(place) => is_in(app, place),
            Self::Links => data.links.iter().any(|link| link.app == app.id),
        }
    }

    fn change(&self, app: &Application, on: bool, data: &Preferences) -> Option<UiCommand> {
        match self {
            Self::Place(place) => change_place(&app.id, place, on),
            Self::Links if on => Some(UiCommand::AddLink {
                app: app.id.clone(),
            }),
            Self::Links => {
                let link = data.links.iter().find(|link| link.app == app.id)?;
                Some(UiCommand::RemoveLink {
                    id: link.id.clone(),
                })
            }
        }
    }

    fn offers(&self, app: &Application) -> bool {
        match self {
            Self::Place(_) => app.rule.editable,
            Self::Links => app.launchable,
        }
    }
}

pub struct AddList {
    settings: WeakEntity<Settings>,
    goal: Goal,
    /// The control that opened the list. It can move while apps are added.
    target: Bounds<Pixels>,
    search: String,
    field: Entity<TextField>,
    /// The line that the pointer or the arrow keys have chosen.
    current: Option<usize>,
    scroll: ScrollHandle,
    /// What gets the focus back.
    opener: Option<FocusHandle>,
}

/// The other places of an app.
fn places(app: &Application, goal: &Goal, data: &Preferences) -> String {
    let own = match goal {
        Goal::Place(place) => Some(place),
        Goal::Links => None,
    };
    let others = apps::places(data).into_iter();
    let others = others.filter(|(place, _)| Some(place) != own && is_in(app, place));
    let names: Vec<String> = others.map(|(_, name)| name).collect();
    names.join(", ")
}

/// The apps to choose from. Running apps come first, because these are the ones people look for.
fn candidates<'a>(goal: &Goal, search: &str, data: &'a Preferences) -> Vec<&'a Application> {
    let search = search.trim().to_lowercase();
    let has = |text: &str| text.to_lowercase().contains(&search);
    let apps = data.apps.iter();
    let mut apps: Vec<_> = apps
        .filter(|app| goal.offers(app) && (has(&app.name) || has(&app.id)))
        .collect();
    apps.sort_by_key(|app| !app.running);
    apps
}

enum Line<'a> {
    Heading(&'static str),
    /// With its number among all apps.
    App(usize, &'a Application),
}

impl Line<'_> {
    fn height(&self) -> f32 {
        match self {
            Self::Heading(_) => HEADING,
            Self::App(..) => LINE,
        }
    }
}

/// All lines with the place of their upper edge.
fn lines<'a>(apps: &[&'a Application]) -> Vec<(f32, Line<'a>)> {
    let mut lines = Vec::new();
    let mut top = PADDING;
    let mut push = |line: Line<'a>| {
        let height = line.height();
        lines.push((top, line));
        top += height;
    };
    for (index, app) in apps.iter().enumerate() {
        if index == 0 || app.running != apps[index - 1].running {
            push(Line::Heading(if app.running {
                "Running"
            } else {
                "Other apps"
            }));
        }
        push(Line::App(index, app));
    }
    lines
}

impl Settings {
    pub fn open_add_list(
        &mut self,
        goal: Goal,
        target: Bounds<Pixels>,
        window: &mut Window,
        cx: &mut Context<Self>,
    ) {
        if self.closed == Some(Popup::Adding(goal.clone())) {
            return;
        }
        self.tip = None;
        self.send(UiCommand::RefreshApps);
        let p = self.palette;
        let settings = cx.weak_entity();
        let opener = window.focused(cx);
        let list = cx.new(|cx| {
            let field = cx.new(|cx| {
                let options = TextFieldOptions {
                    live: true,
                    ..TextFieldOptions::default()
                };
                TextField::new("", "Search", "Search", options, p, window, cx)
            });
            cx.subscribe(&field, |me: &mut AddList, _, event, cx| {
                if let TextFieldEvent::Change(text) = event {
                    me.search_for(text, cx);
                }
            })
            .detach();
            field.update(cx, |field, cx| field.focus_and_select_all("", window, cx));
            AddList {
                settings,
                goal,
                target,
                search: String::new(),
                field,
                current: None,
                scroll: ScrollHandle::new(),
                opener,
            }
        });
        self.add_list = Some(list);
        cx.notify();
    }

    /// Belongs into the control that opens the list for this goal. The list then follows it.
    pub fn list_target(&self, goal: &Goal, cx: &App) -> Option<AnyElement> {
        let list = self.add_list.clone()?;
        if list.read(cx).goal != *goal {
            return None;
        }
        let measure = canvas(
            move |bounds, window, cx| {
                if list.read(cx).target != bounds {
                    let list = list.clone();
                    window.on_next_frame(move |_, cx| {
                        list.update(cx, |list, cx| {
                            list.target = bounds;
                            cx.notify();
                        });
                    });
                }
            },
            |_, (), _, _| {},
        );
        Some(measure.absolute().inset_0().into_any_element())
    }
}

impl AddList {
    fn search_for(&mut self, text: &str, cx: &mut Context<Self>) {
        text.clone_into(&mut self.search);
        // Shows what the Return key adds.
        self.current = (!text.trim().is_empty()).then_some(0);
        self.scroll.set_offset(point(px(0.0), px(0.0)));
        cx.notify();
    }

    fn close(&mut self, window: &mut Window, cx: &mut Context<Self>) {
        let opener = self.opener.take();
        let _ = self.settings.update(cx, |me, cx| {
            me.add_list = None;
            opener.as_ref().unwrap_or(&me.focus).focus(window, cx);
            cx.notify();
        });
    }

    /// Adds an app or takes it out again.
    fn choose(&mut self, index: usize, cx: &mut Context<Self>) {
        let Some(settings) = self.settings.upgrade() else {
            return;
        };
        let me = settings.read(cx);
        let apps = candidates(&self.goal, &self.search, &me.data);
        if let Some(app) = apps.get(index) {
            let on = self.goal.has(app, &me.data);
            if let Some(change) = self.goal.change(app, !on, &me.data) {
                me.send(change);
            }
        }
    }

    fn key(&mut self, event: &KeyDownEvent, window: &mut Window, cx: &mut Context<Self>) {
        let step = match event.keystroke.key.as_str() {
            "down" => 1,
            "up" => -1,
            "enter" => {
                if let Some(current) = self.current {
                    self.choose(current, cx);
                }
                return cx.stop_propagation();
            }
            "escape" | "tab" => {
                self.close(window, cx);
                return cx.stop_propagation();
            }
            _ => return,
        };
        cx.stop_propagation();
        let Some(settings) = self.settings.upgrade() else {
            return;
        };
        let apps = candidates(&self.goal, &self.search, &settings.read(cx).data);
        if apps.is_empty() {
            return;
        }
        let next = match self.current {
            Some(current) if step > 0 => (current + 1).min(apps.len() - 1),
            Some(current) => current.min(apps.len()).saturating_sub(1),
            None => 0,
        };
        self.current = Some(next);
        let lines = lines(&apps);
        let line = lines
            .iter()
            .position(|(_, line)| matches!(line, Line::App(index, _) if *index == next));
        if let Some((top, line)) = line.and_then(|line| lines.get(line)) {
            let height = f32::from(self.scroll.bounds().size.height);
            // The heading of the first line stays visible.
            let first = if next == 0 { 0.0 } else { top - PADDING };
            let last = top + line.height() + PADDING - height;
            let offset = -f32::from(self.scroll.offset().y);
            let offset = offset.max(last).min(first);
            self.scroll.set_offset(point(px(0.0), px(-offset)));
        }
        cx.notify();
    }

    fn line(&self, top: f32, line: &Line, me: &Settings, cx: &Context<Self>) -> AnyElement {
        let p = me.palette;
        let place = div()
            .absolute()
            .top(px(top))
            .left(px(PADDING))
            .right(px(PADDING))
            .h(px(line.height()))
            .px(px(8.0));
        let (index, app) = match line {
            Line::Heading(name) => {
                return place
                    .py(px(5.0))
                    .text_size(px(10.0))
                    .line_height(px(12.0))
                    .font_weight(SEMIBOLD)
                    .text_color(p.secondary)
                    .child(*name)
                    .into_any_element();
            }
            Line::App(index, app) => (*index, *app),
        };
        let added = self.goal.has(app, &me.data);
        let current = self.current == Some(index);
        let places = places(app, &self.goal, &me.data);
        let name = column()
            .flex_1()
            .min_w_0()
            .child(div().truncate().child(app.name.clone()))
            .when(!places.is_empty(), |name| {
                name.child(
                    div()
                        .truncate()
                        .text_size(px(10.0))
                        .line_height(px(12.0))
                        .text_color(p.secondary)
                        .child(places),
                )
            });
        let sign = if added {
            done(p.accent, 15.0).into_any_element()
        } else {
            row()
                .text_color(p.secondary)
                .child(symbol(Symbol::Add, 15.0))
                .into_any_element()
        };
        place
            .id(SharedString::from(format!("add-{}", app.id)))
            .role(Role::ListBoxOption)
            .aria_label(app.name.clone())
            .aria_selected(added)
            .when(current, |line| {
                let line = line.aria_active_descendant().bg(p.accent.alpha(0.1));
                line.child(mark(Mark::Knob(Id::new(LIST))))
            })
            .child(leaning(Id::new(LIST).row(index), LEAN))
            .flex()
            .items_center()
            .gap(px(8.0))
            .rounded(px(6.0))
            .on_mouse_move(cx.listener(move |me, _, _, cx| {
                if me.current != Some(index) {
                    me.current = Some(index);
                    cx.notify();
                }
            }))
            .on_click(cx.listener(move |me, _, _, cx| me.choose(index, cx)))
            .child(app_icon(me, app, 24.0))
            .child(name)
            .child(sign)
            .into_any_element()
    }
}

impl Render for AddList {
    fn render(&mut self, window: &mut Window, cx: &mut Context<Self>) -> impl IntoElement {
        let Some(settings) = self.settings.upgrade() else {
            return div().into_any_element();
        };
        let p = settings.read(cx).palette;
        self.field.update(cx, |field, _| {
            field.sync(&self.search, "Search", "Search", p, window);
        });
        let me = settings.read(cx);
        if let Goal::Place(place) = &self.goal {
            // The bubble can move while it gets apps.
            let button = Element::Add(place.clone());
            let target = me.bubbles.read(cx).place_of(&button, window);
            self.target = target.unwrap_or(self.target);
        }
        let place = popup::place(self.target, (WIDTH, HEIGHT), window);
        let height = place.height;
        let apps = candidates(&self.goal, &self.search, &me.data);
        let lines = lines(&apps);
        let end = lines.last().map_or(0.0, |(top, line)| top + line.height());
        let space = height - SEARCH;
        // Only what can be seen is drawn, because there can be hundreds of apps.
        let offset = -f32::from(self.scroll.offset().y);
        let visible = lines
            .iter()
            .filter(|(top, line)| top + line.height() > offset && *top < offset + space)
            .map(|(top, line)| self.line(*top, line, me, cx));
        let list = div()
            .id("add-list")
            .role(Role::ListBox)
            .aria_label("All apps")
            .h(px(space))
            .overflow_y_scroll()
            .track_scroll(&self.scroll)
            .child(
                div()
                    .relative()
                    .h(px(end + PADDING))
                    .child(mark(Mark::Track(Id::new(LIST))))
                    .children(visible),
            );
        let content = if apps.is_empty() {
            row()
                .h(px(space))
                .justify_center()
                .child(note("No app has this name.", p).text_size(px(13.0)))
                .into_any_element()
        } else {
            list.into_any_element()
        };
        let list = panel(place, p)
            .id("add-apps")
            .role(Role::Dialog)
            .aria_label("Add apps")
            .h(px(height))
            .on_key_down(cx.listener(|me, event, window, cx| me.key(event, window, cx)))
            .on_mouse_down_out(cx.listener(|me, _, window, cx| {
                let closed = Some(Popup::Adding(me.goal.clone()));
                let _ = me.settings.update(cx, |me, _| me.closed = closed);
                me.close(window, cx);
            }))
            .child(div().px(px(10.0)).py(px(10.0)).child(self.field.clone()))
            .child(div().h(px(1.0)).bg(p.line))
            .child(content);
        popup::float("add-apps", place, list).into_any_element()
    }
}

#[cfg(test)]
mod tests {
    use super::super::apps::tests::data;
    use super::*;

    #[test]
    fn the_list_says_where_an_app_is_and_starts_with_running_apps() {
        let data = data();
        let [quick, hidden] = [Place::Quick, Place::Hidden].map(Goal::Place);
        assert_eq!(
            places(&data.apps[0], &Goal::Links, &data),
            "Work, Quick Access"
        );
        // Everybody can see that it is in the place of the list itself.
        assert_eq!(places(&data.apps[0], &quick, &data), "Work");
        assert_eq!(places(&data.apps[1], &quick, &data), "");
        assert_eq!(places(&data.apps[2], &quick, &data), "Hidden");
        assert_eq!(places(&data.apps[2], &hidden, &data), "");
        let names = |search: &str| -> Vec<&str> {
            let apps = candidates(&quick, search, &data);
            apps.into_iter().map(|app| app.id.as_str()).collect()
        };
        assert_eq!(names(""), ["chat", "mail", "browser"]);
        assert_eq!(names(" BROW"), ["browser"]);
    }

    #[test]
    fn running_apps_and_the_others_have_a_heading() {
        let data = data();
        let shown = |search: &str| -> Vec<String> {
            let apps = candidates(&Goal::Place(Place::Quick), search, &data);
            let lines = lines(&apps);
            let text = lines.iter().map(|(top, line)| match line {
                Line::Heading(name) => format!("{top} {name}"),
                Line::App(index, app) => format!("{top} {index} {}", app.id),
            });
            text.collect()
        };
        assert_eq!(
            shown(""),
            [
                "6 Running",
                "28 0 chat",
                "64 1 mail",
                "100 Other apps",
                "122 2 browser",
            ]
        );
        assert_eq!(shown("mail"), ["6 Running", "28 0 mail"]);
        assert!(shown("nothing").is_empty());
    }
}
