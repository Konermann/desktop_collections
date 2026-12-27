//! The list of all apps, to add some of them to a place. It points at the control that opened it and
//! stays open, because people often add several apps.
use super::Settings;
use super::apps::Place;
use super::icons::{Symbol, done, symbol};
use super::text_field::{TextField, TextFieldEvent, TextFieldOptions};
use super::widgets::{app_icon, column, note, row};
use crate::platform::{Application, Preferences, UiCommand};
use crate::style::{Palette, SEMIBOLD, shadow};
use gpui::{
    AnyElement, App, Bounds, Context, Entity, FocusHandle, KeyDownEvent, PathBuilder, Pixels,
    Render, Role, ScrollHandle, SharedString, Size, WeakEntity, Window, canvas, div, point,
    prelude::*, px,
};

const WIDTH: f32 = 320.0;
const HEIGHT: f32 = 380.0;
/// Height of the search field with the space around it, and the line below.
const SEARCH: f32 = 47.0;
const LINE: f32 = 36.0;
const HEADING: f32 = 22.0;
/// Space around the lines.
const PADDING: f32 = 6.0;
const CORNER: f32 = 14.0;
/// The arrow that points at the control.
const TIP: (f32, f32) = (26.0, 12.0);
/// Space to the edge of the window.
const EDGE: f32 = 8.0;

pub struct AddList {
    settings: WeakEntity<Settings>,
    place: Place,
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

/// The other places of an app. A hidden app is in none of them, although it keeps them for later.
fn places(app: &Application, own: &Place, data: &Preferences) -> String {
    let rule = &app.rule;
    if rule.blocked {
        let name = if *own == Place::Hidden { "" } else { "Hidden" };
        return name.to_owned();
    }
    let collections = data.collections.iter();
    collections
        .map(|entry| (Place::Collection(entry.id.clone()), entry.name.as_str()))
        .chain([
            (Place::Quick, "Quick Access"),
            (Place::Search, "Only in search"),
        ])
        .filter(|(place, _)| place != own && place.has(app, data))
        .map(|(_, name)| name)
        .collect::<Vec<_>>()
        .join(", ")
}

/// The apps to choose from. Running apps come first, because these are the ones people look for.
fn candidates<'a>(place: &Place, search: &str, data: &'a Preferences) -> Vec<&'a Application> {
    let search = search.trim().to_lowercase();
    let has = |text: &str| text.to_lowercase().contains(&search);
    let apps = data.apps.iter();
    let mut apps: Vec<_> = apps
        .filter(|app| place.offers(app) && (has(&app.name) || has(&app.id)))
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

/// The corner and the height of the list, and whether it is above its target.
fn position(target: Bounds<Pixels>, window: Size<Pixels>) -> (f32, f32, f32, bool) {
    let (width, height) = (f32::from(window.width), f32::from(window.height));
    let left = f32::from(target.center().x) - WIDTH / 2.0;
    let left = left.min(width - WIDTH - EDGE).max(EDGE);
    let above = f32::from(target.top()) - TIP.1 - EDGE;
    let below = height - f32::from(target.bottom()) - TIP.1 - EDGE;
    if below < HEIGHT && above > below {
        let height = above.min(HEIGHT);
        (left, EDGE + above - height, height, true)
    } else {
        let height = below.clamp(160.0, HEIGHT);
        (left, f32::from(target.bottom()) + TIP.1, height, false)
    }
}

impl Settings {
    pub fn open_add_list(
        &mut self,
        place: Place,
        target: Bounds<Pixels>,
        window: &mut Window,
        cx: &mut Context<Self>,
    ) {
        self.bubble = None;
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
                place,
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

    pub fn is_adding(&self, place: &Place, cx: &App) -> bool {
        let list = self.add_list.as_ref();
        list.is_some_and(|list| list.read(cx).place == *place)
    }

    /// Belongs into the control that opens the list for this place. The list then follows it.
    pub fn list_target(&self, place: &Place, cx: &App) -> Option<AnyElement> {
        let list = self.add_list.clone()?;
        if list.read(cx).place != *place {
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
        let apps = candidates(&self.place, &self.search, &me.data);
        if let Some(app) = apps.get(index) {
            let on = self.place.has(app, &me.data);
            if let Some(change) = self.place.change(&app.id, !on, &me.data) {
                me.send(change);
            }
        }
    }

    fn key(&mut self, event: &KeyDownEvent, window: &mut Window, cx: &mut Context<Self>) {
        let step = match event.keystroke.key.as_str() {
            "down" => 1,
            "up" => -1,
            "enter" => {
                self.choose(self.current.unwrap_or(0), cx);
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
        let apps = candidates(&self.place, &self.search, &settings.read(cx).data);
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
        let added = self.place.has(app, &me.data);
        let current = self.current == Some(index);
        let places = places(app, &self.place, &me.data);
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
        let mark = if added {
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
                line.aria_active_descendant().bg(p.ink(0.07))
            })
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
            .child(mark)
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
        let (left, top, height, above) = position(self.target, window.viewport_size());
        let apps = candidates(&self.place, &self.search, &me.data);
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
            .child(div().relative().h(px(end + PADDING)).children(visible));
        let content = if apps.is_empty() {
            row()
                .h(px(space))
                .justify_center()
                .child(note("No app has this name.", p).text_size(px(13.0)))
                .into_any_element()
        } else {
            list.into_any_element()
        };
        let middle = f32::from(self.target.center().x) - left;
        let middle = middle.clamp(CORNER + TIP.0 / 2.0, WIDTH - CORNER - TIP.0 / 2.0);
        let panel = column()
            .id("add-apps")
            .role(Role::Dialog)
            .aria_label("Add apps")
            .absolute()
            .left(px(left))
            .top(px(top))
            .w(px(WIDTH))
            .h(px(height))
            .rounded(px(CORNER))
            .bg(p.menu)
            .shadow(vec![shadow(8.0, 24.0), shadow(0.0, 1.5)])
            .occlude()
            .on_key_down(cx.listener(|me, event, window, cx| me.key(event, window, cx)))
            .child(div().px(px(10.0)).py(px(10.0)).child(self.field.clone()))
            .child(div().h(px(1.0)).bg(p.line))
            .child(content)
            .child(tip(middle, above, p));
        div()
            .id("add-backdrop")
            .absolute()
            .inset_0()
            .occlude()
            .on_any_mouse_down(cx.listener(|me, _, window, cx| {
                me.close(window, cx);
                cx.stop_propagation();
            }))
            .child(panel)
            .into_any_element()
    }
}

/// The arrow of the list, drawn over its edge.
fn tip(middle: f32, below: bool, p: Palette) -> impl IntoElement {
    let (width, height) = TIP;
    let drawing = canvas(
        |_, _, _| (),
        move |bounds, (), window, _| {
            // Up and down are the other way round if the list is above its target.
            let at = |x: f32, y: f32| {
                let y = if below { height - y } else { y };
                bounds.origin + point(px(x), px(y))
            };
            let half = width / 2.0;
            let mut path = PathBuilder::fill();
            path.move_to(at(0.0, height));
            path.cubic_bezier_to(at(half - 1.5, 1.0), at(6.0, height), at(half - 5.0, 2.8));
            path.cubic_bezier_to(
                at(half + 1.5, 1.0),
                at(half - 0.8, 0.3),
                at(half + 0.8, 0.3),
            );
            path.cubic_bezier_to(
                at(width, height),
                at(half + 5.0, 2.8),
                at(width - 6.0, height),
            );
            path.close();
            if let Ok(path) = path.build() {
                window.paint_path(path, p.menu);
            }
        },
    );
    let drawing = drawing
        .absolute()
        .left(px(middle - width / 2.0))
        .w(px(width))
        .h(px(height));
    if below {
        drawing.bottom(px(-height))
    } else {
        drawing.top(px(-height))
    }
}

#[cfg(test)]
mod tests {
    use super::super::apps::tests::data;
    use super::*;
    use gpui::size;

    #[test]
    fn the_list_says_where_an_app_is_and_starts_with_running_apps() {
        let data = data();
        assert_eq!(
            places(&data.apps[0], &Place::Search, &data),
            "Work, Quick Access"
        );
        // Everybody can see that it is in the place of the list itself.
        assert_eq!(places(&data.apps[0], &Place::Quick, &data), "Work");
        assert_eq!(places(&data.apps[1], &Place::Quick, &data), "");
        assert_eq!(places(&data.apps[2], &Place::Quick, &data), "Hidden");
        assert_eq!(places(&data.apps[2], &Place::Hidden, &data), "");
        let names = |search: &str| -> Vec<&str> {
            let apps = candidates(&Place::Quick, search, &data);
            apps.into_iter().map(|app| app.id.as_str()).collect()
        };
        assert_eq!(names(""), ["chat", "mail", "browser"]);
        assert_eq!(names(" BROW"), ["browser"]);
    }

    #[test]
    fn running_apps_and_the_others_have_a_heading() {
        let data = data();
        let shown = |search: &str| -> Vec<String> {
            let apps = candidates(&Place::Quick, search, &data);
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

    #[test]
    fn the_list_stays_inside_the_window() {
        let window = size(px(980.0), px(740.0));
        let target = |x: f32, y: f32| Bounds::new(point(px(x), px(y)), size(px(76.0), px(78.0)));
        // Below its target, with its arrow in the middle.
        let (left, top, height, above) = position(target(400.0, 100.0), window);
        assert_eq!((left, top, height, above), (278.0, 190.0, HEIGHT, false));
        // At the right edge, and above a target at the bottom.
        let (left, top, height, above) = position(target(900.0, 600.0), window);
        assert_eq!((left, top, height, above), (652.0, 208.0, HEIGHT, true));
        // There is not enough space on any side of it.
        let small = size(px(840.0), px(560.0));
        let (_, top, height, above) = position(target(400.0, 220.0), small);
        assert!(!above);
        assert_eq!((top, height), (310.0, 242.0));
    }
}
