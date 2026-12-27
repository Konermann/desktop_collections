//! The switcher of the current collection, drawn small by its own code. It shows what an option does
//! while the pointer or the keyboard focus is there.
//!
//! The picture is a view of its own, because it is most of the work on the page Switcher. It is only
//! drawn again if it really changes.
use super::widgets::{column, note};
use super::{HEADER, INSET, LEFT, embed};
use crate::overlay::{Geometry, Picture, text_width};
use crate::platform::{Options, OverlayUpdate, Preferences, Preview as Content, Row};
use crate::style::Palette;
use gpui::{Context, Entity, Render, Role, Task, Window, div, prelude::*, px};
use std::cell::RefCell;
use std::time::Duration;

pub const HIDDEN: i32 = 0;
pub const EVERYWHERE: i32 = 1;
pub const OWN_ROW: i32 = 2;

/// How long the pointer has to stay on an option or away from all of them. Options that it only passes
/// do not draw the switcher again.
const REST: Duration = Duration::from_millis(80);
/// Space between the edge of the box and the picture.
const PADDING: f32 = 10.0;

/// An option that explains itself while the pointer or the keyboard focus is on it.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Effect {
    Quick(i32),
    Connect,
    Fit,
    Adaptive,
    SearchAll,
    Stay,
    Reopen,
    Windows,
}

impl Effect {
    pub fn help(self) -> &'static str {
        match self {
            Self::Quick(HIDDEN) => "You find the apps of Quick Access only by searching.",
            Self::Quick(EVERYWHERE) => "The apps of Quick Access are part of every collection.",
            Self::Quick(_) => "Quick Access has its own row at the top.",
            Self::Connect => {
                "A line leads from the app in Quick Access to its window in this collection."
            }
            Self::Fit => "Icons get smaller if a collection has many apps.",
            Self::Adaptive => "Apps that you rarely use get smaller icons.",
            Self::SearchAll => "Typing also finds the apps of the other collections.",
            Self::Stay => {
                "Otherwise your desktops change as soon as you go up or down in the switcher."
            }
            Self::Reopen => "Otherwise nothing opens if you choose a running app without a window.",
            Self::Windows => "Otherwise an app with several windows has one icon.",
        }
    }
}

/// Which option the user looks at.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
struct Shown {
    effect: Option<Effect>,
    /// Whether it is there because of the keyboard focus.
    by_focus: bool,
}

/// What the picture shows.
#[derive(Clone, Default, PartialEq)]
struct Look {
    options: Options,
    /// An example of a search in all collections.
    search: bool,
}

impl Look {
    /// The current options, with one of them turned on.
    fn new(options: &Options, effect: Option<Effect>) -> Self {
        let mut look = Self {
            options: options.clone(),
            search: false,
        };
        match effect {
            Some(Effect::Quick(mode)) => look.options.quick_mode = mode,
            Some(Effect::Connect) => look.options.connect_duplicates = true,
            Some(Effect::Fit) => look.options.fit = true,
            Some(Effect::Adaptive) => look.options.adaptive = true,
            Some(Effect::SearchAll) => look.search = true,
            Some(Effect::Stay | Effect::Reopen | Effect::Windows) | None => {}
        }
        look
    }
}

/// How large icons are in the switcher, in points.
#[derive(Clone, Debug, PartialEq)]
pub struct IconSizes {
    /// What else decides about the size, for example "Work with 7 apps on this display".
    pub place: Option<String>,
    pub rare: f32,
    pub usual: f32,
    pub often: f32,
}

pub struct Preview {
    options: Options,
    shown: Shown,
    /// The option under the pointer.
    pointed: Option<Effect>,
    /// Shows that option after a moment.
    rest: Option<Task<()>>,
    picture: Entity<SmallSwitcher>,
    palette: Palette,
    /// The sizes for the current options, once somebody asked for them.
    sizes: RefCell<Option<IconSizes>>,
}

impl Preview {
    pub fn new(palette: Palette, theme: String, cx: &mut Context<Self>) -> Self {
        Self {
            options: Options::default(),
            shown: Shown::default(),
            pointed: None,
            rest: None,
            picture: cx.new(|_| SmallSwitcher {
                content: Content::default(),
                active: String::new(),
                display: (0.0, 0.0),
                look: Look::default(),
                palette,
                theme,
                room: (0.0, 0.0),
            }),
            palette,
            sizes: RefCell::default(),
        }
    }

    pub fn set_appearance(&mut self, palette: Palette, theme: String, cx: &mut Context<Self>) {
        self.palette = palette;
        self.picture.update(cx, |picture, cx| {
            picture.palette = palette;
            picture.theme = theme;
            cx.notify();
        });
        cx.notify();
    }

    /// Takes over what the switcher would show now. Nobody else needs the rows.
    pub fn set_data(&mut self, data: &mut Preferences, cx: &mut Context<Self>) {
        self.sizes.take();
        self.options = data.options.clone();
        let look = Look::new(&self.options, self.shown.effect);
        self.picture.update(cx, |picture, cx| {
            let content = std::mem::take(&mut data.preview);
            let same = picture.content == content
                && picture.active == data.active
                && picture.display == data.switcher_size
                && picture.look == look;
            picture.content = content;
            picture.active.clone_from(&data.active);
            picture.display = data.switcher_size;
            picture.look = look;
            if !same {
                cx.notify();
            }
        });
        cx.notify();
    }

    /// For a slider that moves, before the controller knows about it.
    pub fn set_options(&mut self, options: &Options, cx: &mut Context<Self>) {
        self.sizes.take();
        self.options = options.clone();
        self.show(self.shown, cx);
    }

    fn show(&mut self, shown: Shown, cx: &mut Context<Self>) {
        if self.shown != shown {
            self.shown = shown;
            cx.notify();
        }
        let look = Look::new(&self.options, shown.effect);
        self.picture.update(cx, |picture, cx| {
            if picture.look != look {
                picture.look = look;
                cx.notify();
            }
        });
    }

    /// Called when the pointer comes to an option or leaves it.
    pub fn point(&mut self, effect: Effect, over: bool, cx: &mut Context<Self>) {
        if over {
            self.pointed = Some(effect);
        } else if self.pointed == Some(effect) {
            self.pointed = None;
        } else {
            return;
        }
        self.rest = Some(cx.spawn(async move |this, cx| {
            cx.background_executor().timer(REST).await;
            let _ = this.update(cx, |me, cx| {
                let shown = Shown {
                    effect: me.pointed,
                    by_focus: false,
                };
                me.show(shown, cx);
            });
        }));
    }

    pub fn focus(&mut self, effect: Effect, cx: &mut Context<Self>) {
        self.rest = None;
        let shown = Shown {
            effect: Some(effect),
            by_focus: true,
        };
        self.show(shown, cx);
    }

    pub fn leave_focus(&mut self, cx: &mut Context<Self>) {
        if self.shown.by_focus {
            self.show(Shown::default(), cx);
        }
    }

    /// Shows the result of a click, even if the pointer is still there.
    pub fn used(&mut self, cx: &mut Context<Self>) {
        self.rest = None;
        self.show(Shown::default(), cx);
    }

    pub fn icon_sizes(&self, window: &Window, cx: &gpui::App) -> IconSizes {
        let mut sizes = self.sizes.borrow_mut();
        let measure = || {
            let look = Look::new(&self.options, None);
            self.picture.read(cx).icon_sizes(&look, window)
        };
        sizes.get_or_insert_with(measure).clone()
    }
}

impl Render for Preview {
    fn render(&mut self, window: &mut Window, cx: &mut Context<Self>) -> impl IntoElement {
        let p = self.palette;
        let size = window.viewport_size();
        let page = f32::from(size.height) - HEADER;
        let height = (page * 0.44).min(290.0).round();
        let width = super::page_width(window);
        let room = (width - 2.0 * PADDING, height - 2.0 * PADDING);
        // Another size draws the picture again by itself.
        self.picture.update(cx, |picture, _| picture.room = room);
        let help = self
            .shown
            .effect
            .map_or("This is how it looks now.", Effect::help);
        let inside = room.0.max(0.0);
        column()
            .flex_shrink_0()
            .gap(px(8.0))
            .pl(px(LEFT))
            .pr(px(INSET))
            .py(px(12.0))
            .child(
                div()
                    .id("preview")
                    .role(Role::Image)
                    .aria_label("Live preview of the switcher")
                    .w_full()
                    .h(px(height))
                    .p(px(PADDING - 1.0))
                    .rounded(px(12.0))
                    .border_1()
                    .border_color(p.line)
                    .bg(p.wall)
                    .child(embed(self.picture.clone(), window, move |style| {
                        style.w(px(inside)).h(px(room.1))
                    })),
            )
            .child(
                note(help, p)
                    .id("preview-help")
                    .role(Role::Status)
                    .aria_label(help)
                    .text_center(),
            )
    }
}

/// The picture inside the box.
struct SmallSwitcher {
    content: Content,
    active: String,
    /// The display that the switcher would open on.
    display: (f32, f32),
    look: Look,
    palette: Palette,
    theme: String,
    /// The space for the picture.
    room: (f32, f32),
}

impl SmallSwitcher {
    fn rows(&self, look: &Look) -> Vec<Row> {
        let content = &self.content;
        let mut rows = match look.options.quick_mode {
            EVERYWHERE => content.merged.clone(),
            HIDDEN => {
                let rows = content.rows.iter();
                rows.filter(|row| !row.quick).cloned().collect()
            }
            _ => content.rows.clone(),
        };
        if look.search && !content.found.is_empty() {
            for row in rows.iter_mut().filter(|row| row.id == self.active) {
                row.items.clone_from(&content.found);
            }
        }
        rows
    }

    /// Calls `draw` with everything that the switcher needs to draw itself.
    fn with_picture<T>(
        &self,
        look: &Look,
        window: &Window,
        draw: impl FnOnce(Picture, Geometry) -> T,
    ) -> T {
        let rows = self.rows(look);
        let query = if look.search { &self.content.query } else { "" };
        let state = OverlayUpdate {
            selected_row: self.active.clone(),
            query: query.to_owned(),
            width: self.display.0.max(640.0),
            height: self.display.1.max(480.0),
            ..OverlayUpdate::default()
        };
        let mut picture = Picture {
            rows: &rows,
            state: &state,
            options: &look.options,
            palette: self.palette,
            theme: &self.theme,
            blurred: false,
            bare: true,
            scale: 1.0,
        };
        let measure = |text: &str, size, weight| text_width(window, text, size, weight);
        let geometry = picture.geometry(measure);
        let (width, height) = self.room;
        picture.scale = (width / geometry.width)
            .min(height / geometry.height)
            .clamp(0.05, 1.0);
        draw(picture, geometry)
    }

    fn icon_sizes(&self, look: &Look, window: &Window) -> IconSizes {
        let options = &look.options;
        let [low, high] = if options.adaptive {
            options.usage_range
        } else {
            [1.0, 1.0]
        };
        self.with_picture(look, window, |picture, geometry| {
            let row = picture.rows.iter().find(|row| row.id == self.active);
            let place = row.filter(|_| options.fit).map(|row| {
                let apps = match row.items.len() {
                    1 => "1 app".to_owned(),
                    count => format!("{count} apps"),
                };
                format!("{} with {apps} on this display", row.label)
            });
            IconSizes {
                place,
                rare: geometry.icon_of_size(low),
                usual: geometry.icon_of_size(1.0),
                often: geometry.icon_of_size(high),
            }
        })
    }
}

impl Render for SmallSwitcher {
    fn render(&mut self, window: &mut Window, _: &mut Context<Self>) -> impl IntoElement {
        let area = div().size_full().flex().items_center().justify_center();
        if self.content.rows.is_empty() && self.content.merged.is_empty() {
            return area.child(note("The switcher has nothing to show yet.", self.palette));
        }
        let panel = self.with_picture(&self.look, window, |picture, geometry| {
            picture.panel(
                &geometry,
                |tile, _, _| tile.into_any_element(),
                |title, _| title.into_any_element(),
            )
        });
        area.child(panel)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_picture_changes_only_for_options_that_it_shows() {
        let options = Options {
            fit: true,
            quick_mode: OWN_ROW,
            ..Options::default()
        };
        let now = Look::new(&options, None);
        for effect in [
            Effect::Fit,
            Effect::Quick(OWN_ROW),
            Effect::Stay,
            Effect::Reopen,
            Effect::Windows,
        ] {
            assert!(Look::new(&options, Some(effect)) == now, "{effect:?}");
        }
        for effect in [
            Effect::Adaptive,
            Effect::Connect,
            Effect::SearchAll,
            Effect::Quick(HIDDEN),
            Effect::Quick(EVERYWHERE),
        ] {
            assert!(Look::new(&options, Some(effect)) != now, "{effect:?}");
        }
    }
}
